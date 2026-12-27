//
//  ProcessSearchScopes.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// `kill thaw`: the running processes that match, to quit one by looking at it.
struct ProcessSearchScope: SearchScope {
    let keyword = Processes.keyword
    let title = String(localized: "Running Processes", bundle: .floe)
    let emptyTitle = String(localized: "No running process matches", bundle: .floe)
    var running: @Sendable () -> [RunningProcess] = { Processes.running() }

    func results(for text: String, context _: SearchContext) -> [RootItem] {
        Processes.matching(text, in: running()).map(RootItem.process)
    }
}

/// `port 3000`: the processes listening there. The answer comes from a program, so it is asked for off the main thread.
struct PortSearchScope: SearchScope {
    let keyword = Processes.portKeyword
    let title = String(localized: "Listening on the Port", bundle: .floe)
    let emptyTitle = String(localized: "Nothing is listening on that port", bundle: .floe)
    var running: @Sendable () -> [RunningProcess] = { Processes.running() }
    var listening: @Sendable (Int) async -> [Int32] = { await Processes.listening(on: $0) }

    /// Without a port after it the word is not a scope, so "port authority" stays an ordinary search.
    func text(in context: SearchContext) -> String? {
        Processes.port(in: context.trimmed).map(String.init)
    }

    func updates(for text: String, context _: SearchContext) -> AsyncStream<[RootItem]>? {
        guard let port = Int(text) else { return nil }
        return .once { [running, listening] in
            let pids = await Set(listening(port))
            return running().filter { pids.contains($0.pid) }.map(RootItem.process)
        }
    }
}

/// `port` alone: every port the user's processes listen on, the lowest first.
struct PortListSearchScope: SearchScope {
    let keyword = Processes.portKeyword
    let title = String(localized: "Listening Ports", bundle: .floe, comment: "A section title. The processes that wait for connections on a network port.")
    let emptyTitle = String(localized: "Nothing is listening on a port", bundle: .floe)
    var running: @Sendable () -> [RunningProcess] = { Processes.running() }
    var listening: @Sendable () async -> [PortListener] = { await Processes.listening() }
    var folder: @Sendable (Int32) -> String? = { Processes.folder(of: $0) }

    /// Only the word alone: with anything after it, it is a port or an ordinary search.
    func text(in context: SearchContext) -> String? {
        context.trimmed.lowercased() == keyword ? "" : nil
    }

    func updates(for _: String, context _: SearchContext) -> AsyncStream<[RootItem]>? {
        .once { [running, listening, folder] in
            let listeners = await listening()
            let processes = Dictionary(running().map { ($0.pid, $0) }) { first, _ in first }
            return listeners.compactMap { listener in
                guard var process = processes[listener.pid] else { return nil }
                process.port = listener.port
                process.folder = folder(listener.pid)
                return .process(process)
            }
        }
    }
}

/// `using ~/Documents/report.pdf`: the processes that have the file, or something in the folder, open.
struct OpenFilesScope: SearchScope {
    let keyword = OpenFiles.keyword
    let title = String(localized: "Using It Now", bundle: .floe, comment: "A section title. The processes that have a file, or something in a folder, open.")
    let emptyTitle = String(localized: "None of your apps has it open. Floe can't see what macOS or other users have open", bundle: .floe, comment: "Shown in place of the list of processes that have a file or folder open.")
    var running: @Sendable () -> [RunningProcess] = { Processes.running() }
    var users: @Sendable (String) async -> OpenFiles.Answer = { await OpenFiles.users(of: [$0]) }

    func text(in context: SearchContext) -> String? {
        context.text(after: keyword).flatMap { OpenFiles.path(typed: $0) == nil ? nil : $0 }
    }

    func updates(for text: String, context _: SearchContext) -> AsyncStream<[RootItem]>? {
        guard let path = OpenFiles.path(typed: text) else { return nil }
        // The path may still be typed, and each question asks every process.
        return .once(after: .milliseconds(200)) { [running, users] in
            let answer = await users(path)
            let rows = running()
                .filter { answer.pids.contains($0.pid) && $0.pid != getpid() }
                .sorted { ($0.name.lowercased(), $0.pid) < ($1.name.lowercased(), $1.pid) }
                .prefix(OpenFiles.rowLimit)
                .map(RootItem.process)
            // Last, so Return stays on an app when some were found.
            return answer.isComplete ? rows : rows + [.answer(Self.cutShort(foundSome: !rows.isEmpty))]
        }
    }

    /// Not every app was asked, so it is not said that no other has it open.
    private nonisolated static func cutShort(foundSome: Bool) -> AnswerRow {
        AnswerRow(
            id: OpenFiles.keyword,
            message: String(localized: "Floe ran out of time before it had asked every app", bundle: .floe, comment: "Shown in the list of apps that have a file open, when looking for them took too long."),
            subtitle: foundSome
                ? String(localized: "Other apps may have it open too.", bundle: .floe, comment: "Under Floe ran out of time before it had asked every app, below the apps that were found.")
                : String(localized: "None of the apps asked has it open.", bundle: .floe, comment: "Under Floe ran out of time before it had asked every app."),
            kind: String(localized: "Using It Now", bundle: .floe, comment: "A section title. The processes that have a file, or something in a folder, open."),
            symbol: "clock.badge.exclamationmark"
        )
    }
}
