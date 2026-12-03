//
//  TextGeneration.swift
//  Project: Droppy Code
//
//  Copyright (Droppy Code) © 2026 Jordy Spruit
//  Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
//  Licensed under the GNU AGPLv3
//
//  Floe changes © 2026 René Jiménez, under the same license.
//
//  Ported to Floe from Droppy Code's Services/Providers/TextGeneration.swift, and modified: the
//  thread title and commit message prompts are left out, the prompt is the caller's, every engine
//  takes an optional model, a failure is thrown with the tool's own words, claude's answer can be
//  streamed (ClaudeTextStream.swift), opencode and pi are engines too (OpencodeTextStream.swift,
//  PiTextStream.swift), and each tool builds its own run in its own file, codex's in CodexTextRun.swift.

import Foundation

/// One-shot text generation through a provider's command line tool with no tools of its own,
/// on the account the user is already signed in to.
nonisolated enum TextGeneration {
    enum Engine: Sendable, Equatable {
        case claude(executable: URL, model: String?)
        case codex(executable: URL, model: String?)
        /// The model is "provider/model", as opencode's `--model` takes it; nil is its own default.
        case opencode(executable: URL, model: String?)
        /// The model is what pi's `--model` takes, such as "provider/model"; nil is its own default.
        case pi(executable: URL, model: String?)

        var executable: URL {
            switch self {
            case let .claude(executable, _), let .codex(executable, _), let .opencode(executable, _), let .pi(executable, _): executable
            }
        }

        var timeout: TimeInterval {
            switch self {
            case .claude: ClaudeTextStream.timeout
            case .codex: CodexTextRun.timeout
            case .opencode: OpencodeTextStream.timeout
            case .pi: PiTextStream.timeout
            }
        }
    }

    /// What opencode and pi are told in place of their coding prompts, which run to thousands of words.
    static let instructions = "Answer the question directly. You have no tools."

    /// Answers a prompt, with text handed to onText as it arrives. Claude and pi stream. Codex's one-shot run
    /// prints its session, not its answer, and opencode prints its text once it is complete, so theirs come whole.
    @concurrent
    static func run(
        _ prompt: String,
        engine: Engine,
        environment: [String: String] = LoginEnvironment.current,
        onText: @Sendable (String) async -> Void
    ) async throws -> String {
        switch engine {
        case let .claude(executable, model):
            return try await ClaudeTextStream.run(prompt, executable: executable, model: model, environment: environment, onText: onText)
        case .codex:
            return try await run(prompt, engine: engine, environment: environment)
        case .opencode, .pi:
            return try await inAnswerFolder { folder in
                let launch = try await launch(engine, in: folder, environment: environment)
                let read = if case .pi = engine {
                    PiTextStream.event(in:)
                } else {
                    OpencodeTextStream.event(in:)
                }
                return try await ToolTextStream.run(prompt, launch: launch, read: read, onText: onText)
            }
        }
    }

    /// Runs work in an empty folder of its own: there is no project for the tool to read, and nothing is left behind.
    private static func inAnswerFolder<T>(_ work: (URL) async throws -> T) async throws -> T {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-answer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try await work(folder)
    }

    /// How the tool is started in folder for one prompt. Each tool builds its own launch; what one has to be asked
    /// first is asked here: codex for the MCP servers to turn off, opencode for its version.
    static func launch(_ engine: Engine, in folder: URL, environment: [String: String]) async throws -> ToolTextStream.Launch {
        switch engine {
        case let .claude(executable, model):
            return ClaudeTextStream.oneShotLaunch(executable: executable, model: model, in: folder, environment: environment)
        case let .codex(executable, model):
            let servers = try await CodexTextRun.servers(of: executable, in: folder, environment: environment)
            return CodexTextRun.launch(executable: executable, model: model, in: folder, environment: environment, mcpServers: servers)
        case let .opencode(executable, model):
            let version = await OpencodeTextStream.majorVersion(of: executable, in: folder, environment: environment)
            return OpencodeTextStream.launch(executable: executable, model: model, in: folder, environment: environment, version: version)
        case let .pi(executable, model):
            return PiTextStream.launch(executable: executable, model: model, in: folder, environment: environment)
        }
    }

    /// The answer whole, with nothing handed on before it. For claude and codex, which print it or write it to a file.
    @concurrent
    static func run(_ prompt: String, engine: Engine, environment: [String: String] = LoginEnvironment.current) async throws -> String {
        switch engine {
        case .opencode, .pi:
            return try await run(prompt, engine: engine, environment: environment) { _ in
                // Only the whole answer is wanted.
            }
        case .claude, .codex:
            break
        }
        return try await inAnswerFolder { folder in
            let launch = try await launch(engine, in: folder, environment: environment)
            let result = try await Shell.run(
                launch.executable,
                launch.arguments,
                in: launch.directory,
                environment: launch.environment,
                input: Data(prompt.utf8),
                timeout: launch.timeout
            )
            guard result.succeeded else {
                throw ShellError(result.failureMessage)
            }
            let text = if case .codex = engine {
                CodexTextRun.answer(in: folder)
            } else {
                result.trimmedOutput
            }
            guard !text.isEmpty else {
                throw ShellError(String(localized: "The model gave no answer.", bundle: .floe))
            }
            return text
        }
    }
}
