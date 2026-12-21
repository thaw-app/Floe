//
//  PathListing.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Lists the folder a typed path is in, off the main thread, for the Paths section to complete from. A folder is listed
/// once for a few seconds, so typing the rest of a name in it asks the disk nothing.
final class PathListing {
    /// What is known for one query: the folder it names, the start of a name in it, and what the folder holds.
    struct Answer: Equatable {
        let query: String
        let folder: String
        let rest: String
        let state: State
        var caseSensitive = true
    }

    enum State: Equatable {
        case entries([PathCompletion.Entry])
        /// The folder is in an area the user has not allowed, or has not been asked about yet.
        case needsAccess(ProtectedArea, refused: Bool)
    }

    typealias List = @Sendable (String) -> [PathCompletion.Entry]?

    /// How long a folder's listing is used before it is listed again.
    static let cacheLifetime: TimeInterval = 5

    private let home: () -> String
    private let asked: (ProtectedArea) -> Bool
    private let list: List
    /// Whether the folder's names differ by case alone, as on a case-sensitive volume.
    private let caseSensitive: @Sendable (String) -> Bool
    private let lastUsed: @Sendable (String, [PathCompletion.Entry]) -> [String: Date]
    /// Puts a folder's entries in an order. A test answers for the disk's dates.
    private let order: @Sendable (PathSort, [PathCompletion.Entry], String) -> [PathCompletion.Entry]
    /// The order the folders are listed in, taken from each search.
    private var sort = PathSort.used
    private let area: @Sendable (String, String, Set<ProtectedArea>) -> ProtectedArea?
    private let now: () -> Date
    private(set) var answer: Answer?
    /// The query whose answer is wanted, and the folder and start of a name it names. Nil when none is.
    private var wanted: (query: String, folder: String, rest: String)?
    /// What each folder listed lately holds, or that it is in an area the user was not asked about yet, and whether
    /// Spotlight's ranking of it is done, or not wanted.
    private struct Listing {
        let taken: Date
        var state: State
        let serial: Int
        var ranked: Bool
        let resolved: String?
        let caseSensitive: Bool
    }

    private var listings: [String: Listing] = [:]
    /// Counts the listings, so Spotlight's answer for one that was since listed again is dropped.
    private var serial = 0
    /// Set while the user has moved the selection: Spotlight's answer then waits for the next key, so the row they
    /// picked stays where it is.
    var holdsOrder = false
    /// One listing per folder: a share that stopped answering holds up only its own folder.
    private var tasks: [String: Task<Void, Never>] = [:]
    /// Listings under way when the listings were forgotten, by folder. Their answers are dropped, but a read of a share
    /// that stopped answering still holds a thread: the folder's next listing waits for it rather than reading beside it.
    private var forgotten: [String: (generation: Int, task: Task<Void, Never>)] = [:]
    /// Spotlight reading when one listing's entries were last opened, stopped once the path moves to another folder.
    private var ranking: (folder: String, serial: Int, task: Task<Void, Never>)?
    /// Bumped when the listings are forgotten, so one that was under way then is not kept.
    private var generation = 0
    private var onChange: () -> Void = {
        // Nothing on screen yet.
    }

    init(
        home: @escaping () -> String = { FileManager.default.homeDirectoryForCurrentUser.path },
        asked: @escaping (ProtectedArea) -> Bool = { _ in false },
        list: @escaping List = { PathCompletion.list($0) },
        caseSensitive: @escaping @Sendable (String) -> Bool = { pathconf($0, _PC_CASE_SENSITIVE) != 0 },
        lastUsed: @escaping @Sendable (String, [PathCompletion.Entry]) -> [String: Date] = { folder, entries in
            PathCompletion.lastUsed(in: folder, of: entries, read: PathCompletion.spotlightLastUsed)
        },
        area: @escaping @Sendable (String, String, Set<ProtectedArea>) -> ProtectedArea? = { path, home, allowed in ProtectedArea.area(resolving: path, home: home, allows: allowed.contains) },
        now: @escaping () -> Date = Date.init,
        order: @escaping @Sendable (PathSort, [PathCompletion.Entry], String) -> [PathCompletion.Entry] = { $0.ordered($1, in: $2) }
    ) {
        self.home = home
        self.asked = asked
        self.list = list
        self.caseSensitive = caseSensitive
        self.lastUsed = lastUsed
        self.area = area
        self.now = now
        self.order = order
    }

    deinit {
        tasks.values.forEach { $0.cancel() }
        ranking?.task.cancel()
    }

    /// True while the folder of the wanted query is being listed.
    var isListing: Bool {
        wanted.map { tasks[$0.folder] != nil } ?? false
    }

    /// The typed row and Tab must use the same parent as the listing. While the disk is working it out, a path guessed
    /// by removing the component before .. could open a different file. A parent the disk could not resolve, as after a
    /// folder that is not there, names nothing to open: removing the component from the text would open another place.
    func pathQuery(_ query: String) -> String {
        guard let wanted, wanted.query == query, wanted.folder.split(separator: "/").contains("..") else { return query }
        guard let folder = listings[wanted.folder]?.resolved else { return "" }
        let path = (folder == "/" ? "" : folder) + "/" + wanted.rest
        return query.lowercased().hasPrefix("file://") ? "file://" + (path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path) : path
    }

    func search(_ context: SearchContext, onChange: @escaping () -> Void) {
        let query = context.trimmed
        guard let (folder, rest) = PathCompletion.split(query, home: home(), keepingParents: true).map({ ($0.folder, $0.rest) }) else {
            cancel()
            return
        }
        if context.pathSort != sort {
            // What was listed is in the order before, so every folder is listed again.
            sort = context.pathSort
            forget()
        }
        listings = listings.filter { now().timeIntervalSince($0.value.taken) < Self.cacheLifetime }
        if query == wanted?.query, listings[folder] != nil || tasks[folder] != nil {
            // An edit that leaves the same query, such as a space typed, lets go of the order the user held: a ranking
            // that came meanwhile shows now.
            if !holdsOrder, let kept = listings[folder] {
                settle(kept.state)
            }
            return
        }
        self.onChange = onChange
        wanted = (query, folder, rest)
        if let ranking, ranking.folder != folder {
            ranking.task.cancel()
            self.ranking = nil
        }
        if let kept = listings[folder] {
            settle(kept.state)
            // A ranking stopped when the path moved away starts again on coming back.
            if !kept.ranked, ranking?.serial != kept.serial, case let .entries(entries) = kept.state {
                rank(folder, entries: entries, serial: kept.serial)
            }
        } else {
            // Nothing listed before is acted on while the folder is read: an answer for it is too old by now.
            answer = nil
            if tasks[folder] == nil {
                start(folder)
            }
        }
    }

    private func start(_ folder: String) {
        let list = list
        let caseSensitive = caseSensitive
        let area = area
        let asked = asked
        let home = home()
        let sort = sort
        let order = order
        let generation = generation
        let before = forgotten[folder]?.task
        tasks[folder] = Task { [weak self] in
            defer { self?.ended(folder, generation: generation) }
            // The folder's forgotten listing ends first. A listing forgotten meanwhile starts no other read: its answer
            // would be dropped.
            await before?.value
            guard !Task.isCancelled else { return }
            // A link in the path is followed: a path through one into a protected area is in that area. Following
            // it reads the disk, as listing does, so neither is done on the main thread. An area the user allowed is
            // followed through to the next, which may not be.
            var allowed: Set<ProtectedArea> = []
            var found = await Task.detached(executorPreference: DiskReads.shared) { [allowed] in area(folder, home, allowed) }.value
            while let next = found, !allowed.contains(next), !next.asksMacOS || asked(next), !Task.isCancelled {
                allowed.insert(next)
                found = await Task.detached(executorPreference: DiskReads.shared) { [allowed] in area(folder, home, allowed) }.value
            }
            guard !Task.isCancelled else { return }
            // Full Disk Access has no prompt: its folders are listed, and refused unless it was switched on.
            if let found, found.asksMacOS, !asked(found) {
                // Nothing in the area is read until the user asks for it.
                self?.finish(folder, state: .needsAccess(found, refused: false), generation: generation)
                return
            }
            // Put in the chosen order once here: the search on each key keeps that order for a tie.
            let (resolved, entries, caseSensitive) = await Task.detached(executorPreference: DiskReads.shared) {
                let resolved = Self.resolveParent(in: folder)
                let path = resolved ?? folder
                let entries = list(path).map { order(sort, $0, path) }
                return (resolved, entries, entries?.isEmpty != false || caseSensitive(path))
            }.value
            self?.finish(folder, state: Self.state(for: entries, area: found), generation: generation, resolved: resolved, caseSensitive: caseSensitive)
        }
    }

    /// A listing ended: one forgotten while under way no longer holds up the folder's next.
    private func ended(_ folder: String, generation: Int) {
        if forgotten[folder]?.generation == generation {
            forgotten[folder] = nil
        }
    }

    /// Only a parent component needs the disk to decide which folder it means. Keep ordinary aliases as typed.
    private nonisolated static func resolveParent(in folder: String) -> String? {
        guard folder.split(separator: "/").contains(".."), let path = realpath(folder, nil) else { return nil }
        defer { free(path) }
        return String(validatingCString: path)
    }

    private func finish(_ folder: String, state: State, generation: Int, resolved: String? = nil, caseSensitive: Bool = true) {
        guard generation == self.generation else { return }
        tasks[folder] = nil
        serial += 1
        // Spotlight is asked about the entries of a folder that has some, and not too many.
        let entries: [PathCompletion.Entry]? = if case let .entries(found) = state, !found.isEmpty, found.count <= PathCompletion.spotlightLimit { found } else { nil }
        // A listing that ends once no path is typed, as when the launcher has closed, is not kept.
        if wanted != nil {
            listings = listings.filter { $0.key == wanted?.folder || now().timeIntervalSince($0.value.taken) < Self.cacheLifetime }
            listings[folder] = Listing(taken: now(), state: state, serial: serial, ranked: entries == nil, resolved: resolved, caseSensitive: caseSensitive)
        }
        let settledWanted = wanted?.folder == folder && settle(state)
        // A listing that ends tells the launcher even when nothing on screen changes, so the spinner can stop.
        if !settledWanted {
            onChange()
        }
        if wanted?.folder == folder, let entries {
            rank(folder, entries: entries, serial: serial)
        }
    }

    /// Asks Spotlight when the folder's entries were last opened, after they are shown: its answer only changes their order.
    private func rank(_ folder: String, entries: [PathCompletion.Entry], serial: Int) {
        ranking?.task.cancel()
        let lastUsed = lastUsed
        let path = listings[folder]?.resolved ?? folder
        let task = Task.detached(executorPreference: DiskReads.shared) { [weak self] in
            let used = lastUsed(path, entries)
            await self?.ranked(folder, used: used, serial: serial)
        }
        ranking = (folder, serial, task)
    }

    /// Spotlight's answer for one listing. Internal for a test to answer for an older listing late.
    func ranked(_ folder: String, used: [String: Date], serial: Int) {
        // While this answer waited for the main actor, ranking may have restarted for the same cached listing.
        guard !Task.isCancelled else { return }
        // Only the ranking that answers is let go: a newer one for the folder can still be stopped.
        if ranking?.folder == folder, ranking?.serial == serial {
            ranking = nil
        }
        // Only for the listing that asked: one forgotten or listed again since has its own answer coming.
        guard let kept = listings[folder], kept.serial == serial, case let .entries(entries) = kept.state else { return }
        guard !used.isEmpty else {
            listings[folder]?.ranked = true
            return
        }
        let dated = State.entries(entries.map { entry in
            var entry = entry
            entry.lastUsed = used[entry.name] ?? entry.lastUsed
            return entry
        })
        listings[folder]?.state = dated
        listings[folder]?.ranked = true
        if wanted?.folder == folder, !holdsOrder {
            settle(dated)
        }
    }

    private static func state(for entries: [PathCompletion.Entry]?, area: ProtectedArea?) -> State {
        if let entries {
            return .entries(entries)
        }
        // A folder that cannot be read in an area the user was asked about was refused; elsewhere there is nothing to list.
        return area.map { .needsAccess($0, refused: true) } ?? .entries([])
    }

    /// Puts the state in the answer for the wanted query; true when the answer changed and the launcher was told.
    @discardableResult
    private func settle(_ state: State) -> Bool {
        guard let wanted, let listing = listings[wanted.folder] else { return false }
        let next = Answer(query: wanted.query, folder: listing.resolved ?? wanted.folder, rest: wanted.rest, state: state, caseSensitive: listing.caseSensitive)
        guard next != answer else { return false }
        answer = next
        onChange()
        return true
    }

    /// No path is typed. The launcher stays running, so what was listed is let go too: closing it clears the search.
    /// A listing under way goes on, so a share that stopped answering is not read a second time.
    func cancel() {
        wanted = nil
        answer = nil
        listings = [:]
        ranking?.task.cancel()
        ranking = nil
    }

    /// Drops every listing kept or under way, so the next query reads the disk: access to an area was just given. A
    /// read under way is let end first, so a share that stopped answering is not read a second time beside it.
    func forget() {
        for (folder, task) in tasks {
            forgotten[folder] = (generation, task)
        }
        generation += 1
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        listings = [:]
        ranking?.task.cancel()
        ranking = nil
        wanted = nil
        // What was shown for the folder goes too, until it is listed again: the search right after lists it.
        answer = nil
    }

    /// Waits for the listing of the wanted query's folder, for a test or the terminal search to read its answer.
    func settled() async {
        guard let wanted else { return }
        await settled(in: wanted.folder)
    }

    func settled(in folder: String) async {
        await tasks[folder]?.value
    }
}

/// Where the listing reads the disk and asks Spotlight: on Dispatch's threads, which it adds to while one waits, not on
/// the few that Swift's tasks share. A read of a share that stopped answering never ends, and a few stuck on the shared
/// threads would hold up every task in the process. Work run here is still a task, so it sees its cancellation.
nonisolated final class DiskReads: TaskExecutor {
    static let shared = DiskReads()

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        let executor = asUnownedTaskExecutor()
        DispatchQueue.global(qos: .userInitiated).async {
            job.runSynchronously(on: executor)
        }
    }
}
