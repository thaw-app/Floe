//
//  Session+Process.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import Subprocess
import System

/// The half of a session that needs a real Bun process: spawning it, wiring its pipes, and stopping it.
/// What the session does with the messages lives in Session.swift.
extension ExtensionSession {
    /// How long a command with no view runs unattended before it is stopped.
    static let unattendedLimit: TimeInterval = 60

    func start() {
        guard let bun = Paths.bun else {
            toast = ToastState(id: 0, style: "failure", title: String(localized: "Bun isn't installed", bundle: .floe, comment: "Bun is the name of a tool."), message: "brew install bun")
            return
        }
        let environment = hostEnvironment()
        // Cancelling the task sends SIGTERM, then SIGKILL: a host stuck in synchronous code ignores SIGTERM.
        var options = PlatformOptions()
        options.teardownSequence = [.gracefulShutDown(allowedDurationToNextStep: .seconds(1))]
        // Messages sent before the host is up wait here until its stdin opens.
        let (outgoing, messages) = AsyncStream<[UInt8]>.makeStream()
        let secrets = secretsWhenReady()
        transport = { message in
            guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
            messages.yield(Array(data) + [0x0A])
        }
        // --smol trades some GC headroom for a smaller footprint: extension trees stay mounted for
        // Back and resume, so the allocator's retention is the host's biggest memory cost.
        // --no-install: an import left for run time must never make Bun fetch a package.
        // The command's arguments go with its secrets on the host's input: a password argument must not be on its command line.
        let hostArguments = Arguments(["--smol", "--no-install", Paths.host.path, command.extensionDir.path, command.name])
        // One decoder per host: it owns the partial bytes between chunks and keeps decoding off the main actor.
        let decoder = HostMessageDecoder()
        let started: @Sendable (pid_t) async -> Void = { [weak self] identifier in
            await MainActor.run { [weak self] in self?.hostStarted(identifier) }
        }
        let deliver: @Sendable (DecodedHostMessage) async -> Void = { [weak self] message in
            await MainActor.run { [weak self] in self?.apply(message) }
        }
        let output: @Sendable (Data) async -> Void = { data in
            await decoder.deliver(data, applying: deliver)
        }
        let errors: @Sendable (Data) async -> Void = { [weak self] data in
            await MainActor.run { [weak self] in self?.appendLog(data) }
        }
        hostTask = Task { @concurrent [weak self] in
            do {
                let result = try await Subprocess.run(
                    .path(FilePath(bun)),
                    arguments: hostArguments,
                    environment: environment,
                    platformOptions: options,
                    input: .inputWriter,
                    output: .sequence,
                    error: .sequence
                ) { execution in
                    await started(execution.processIdentifier.value)
                    try await Self.relay(execution, secrets: secrets, outgoing: outgoing, output: output, errors: errors)
                    // The host closed its output, so nothing more will be read from its input.
                    messages.finish()
                }
                await MainActor.run { [weak self] in self?.hostEnded(result.terminationStatus) }
            } catch {
                messages.finish()
                await MainActor.run { [weak self] in self?.hostFailed(error) }
            }
        }
    }

    /// The host reads its secrets before anything else. Its own key is ready once its storage has moved off the old
    /// shared key, which the host waits for while it reads.
    private func secretsWhenReady() -> @Sendable () async -> [UInt8] {
        let preferences = try? JSONSerialization.data(withJSONObject: PreferenceStore.resolvedValues(for: command))
        let arguments = try? JSONSerialization.data(withJSONObject: arguments)
        let extensionName = command.extensionName
        return {
            await StorageMigration.shared.settled(within: .seconds(10))
            return Self.secretsLine(preferences: preferences, arguments: arguments, storage: StorageKey.forExtension(extensionName))
        }
    }

    /// Built from the login shell's environment, not the app's own: launched from Finder, the app has a PATH
    /// without brew, git or node, and extensions run those.
    private func hostEnvironment() -> Environment {
        var grants: HostGrants = []
        if AIAnswer.isAvailable(for: command.extensionName) {
            grants.insert(.ai)
        }
        if AXIsProcessTrusted() {
            grants.insert(.windows)
        }
        let variables = Self.hostVariables(
            LoginEnvironment.current,
            passesShellEnvironment: passesShellEnvironment(command.extensionName),
            grants: grants,
            launch: (launchType, launchContext, fallbackText),
            recordsAccess: recordsAccess(),
            isDevelopment: Self.isUnderDevelopment(command.extensionDir),
            app: (NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua, SignInService.address)
        )
        return Environment.custom(Dictionary(uniqueKeysWithValues: variables.map { (Environment.Key(stringLiteral: $0.key), $0.value) }))
    }

    /// Feeds the host's stdin and hands on what it prints, until it closes its output.
    /// It holds no session, so a session nobody keeps can go away while its host still runs.
    @concurrent
    private static nonisolated func relay(
        _ execution: Execution<CustomWriteInput, SequenceOutput, SequenceOutput>,
        secrets: @escaping @Sendable () async -> [UInt8],
        outgoing: AsyncStream<[UInt8]>,
        output: @escaping @Sendable (Data) async -> Void,
        errors: @escaping @Sendable (Data) async -> Void
    ) async throws {
        let writing = Task {
            // Written before any message, so the secrets line always comes first.
            _ = try? await execution.standardInputWriter.write(await secrets())
            for await bytes in outgoing {
                _ = try? await execution.standardInputWriter.write(bytes)
            }
        }
        defer { writing.cancel() }
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                for try await buffer in execution.standardError {
                    let data = buffer.withUnsafeBytes { Data($0) }
                    FileHandle.standardError.write(data)
                    await errors(data)
                }
            }
            for try await buffer in execution.standardOutput {
                await output(buffer.withUnsafeBytes { Data($0) })
            }
            try await group.waitForAll()
        }
    }

    /// Every three seconds from here on, the host's memory is checked against its ceiling and the host is pinged.
    func hostStarted(_ identifier: pid_t) {
        // A stop asked for while the host was starting had no process to signal.
        guard !isStopping else {
            kill(identifier, SIGKILL)
            return
        }
        processID = identifier
        watchdog = Timer.scheduledOnMain(withTimeInterval: 3, repeats: true) { [weak self] in
            guard let self, let processID, !stopsOverCeiling(holding: Processes.memory(of: processID)) else { return }
            heartbeat()
        }
        // Lets the system fire this with its other timers.
        watchdog?.tolerance = 0.6
    }

    private func hostEnded(_ status: TerminationStatus) {
        processID = nil
        switch status {
        case let .exited(code): processEnded(status: code, wasSignalled: false)
        case let .signaled(signal): processEnded(status: signal, wasSignalled: true)
        }
    }

    /// The host couldn't be launched, or reading from it broke off; stopping it on purpose also ends up here.
    private func hostFailed(_ error: Error) {
        hasEnded = true
        let hadStarted = processID != nil
        processID = nil
        watchdog?.invalidate()
        cancelRequests()
        guard !isStopping, failure == nil else { return }
        Log.extensions.error("\(command.extensionName)/\(command.name) lost its host: \(error.localizedDescription)")
        let message = hadStarted ? String(localized: "The extension stopped unexpectedly.", bundle: .floe) : String(localized: "The extension couldn't start.", bundle: .floe)
        failure = SessionFailure(kind: hadStarted ? .crashed : .error, message: message, details: error.localizedDescription)
    }

    /// Stops the process, optionally after a grace period so trailing messages still arrive.
    func stop(after delay: TimeInterval = 0) {
        isStopping = true
        resolveAlert(false)
        watchdog?.invalidate()
        cancelRequests()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            hostTask?.cancel()
        }
    }

    /// Kills the process now, for app quit and the self-test, where nothing waits for a grace period.
    func forceStop() {
        isStopping = true
        resolveAlert(false)
        watchdog?.invalidate()
        cancelRequests()
        // Cancelling the task also ends a host whose process id has not reached the main actor yet.
        hostTask?.cancel()
        if let processID {
            kill(processID, SIGKILL)
        }
    }
}
