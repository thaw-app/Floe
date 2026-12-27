//
//  SearchScope.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import Foundation

/// A search of its own inside the root search: `files invoice` shows only the files scope's rows.
protocol SearchScope {
    /// The word that, followed by a space and some text, narrows the search to this scope.
    var keyword: String { get }
    /// The section title the rows show under.
    var title: String { get }
    /// What the empty list says when nothing matches.
    var emptyTitle: String { get }
    /// The text a query hands the scope; nil when the query is not one for it.
    func text(in context: SearchContext) -> String?
    /// The rows that are known at once.
    func results(for text: String, context: SearchContext) -> [RootItem]
    /// Rows that take time to find. Each batch replaces the rows shown; nil when `results` is all there is.
    func updates(for text: String, context: SearchContext) -> AsyncStream<[RootItem]>?
    /// The built-in command the scope belongs to, which takes it along when it is switched off.
    var builtIn: RootItem? { get }
}

extension SearchScope {
    var builtIn: RootItem? {
        nil
    }

    func text(in context: SearchContext) -> String? {
        context.text(after: keyword)
    }

    /// For a scope whose rows all take time to find.
    func results(for _: String, context _: SearchContext) -> [RootItem] {
        []
    }

    func updates(for _: String, context _: SearchContext) -> AsyncStream<[RootItem]>? {
        nil
    }
}

/// A query that names a scope, split into the scope and the text to search it for.
struct ScopeMatch {
    let scope: any SearchScope
    let text: String
    /// The built-in commands switched off when it matched: a change asks the scope again, as Keywords lists theirs.
    var off: Set<String> = []

    /// The same for two queries that ask a scope the same thing.
    var query: String {
        scope.keyword + " " + text
    }

    func rows(_ items: [RootItem]) -> [RootResult] {
        items.map { RootResult(item: $0, section: scope.title) }
    }
}

extension RootSearch {
    /// Each model gets its own: a scope may hold the search it is running.
    static func standardScopes(clipboard: @escaping () -> [ClipboardEntry]) -> [any SearchScope] {
        [FileSearchScope(), ClipboardSearchScope(entries: clipboard), MenuBarSearchScope(), SSHSearchScope(), ProcessSearchScope(), PortSearchScope(), PortListSearchScope(), OpenFilesScope(), AwakeSearchScope(), AwakeSearchScope(keyword: AwakeEnd.toolKeyword), ReceiptsSearchScope(), CalculatorHistoryScope(), AppleShortcutSearchScope(), TimersSearchScope(), ContactSearchScope(), WindowSearchScope(), MenuItemSearchScope(), BookmarkSearchScope(), BrewSearchScope(), SoundDeviceScope(role: .output), SoundDeviceScope(role: .input), TranslateSearchScope(), PlaceSearchScope(), RecentDocumentsScope(), KeywordSearchScope(), KeywordSearchScope(keyword: KeywordSearchScope.mark)]
    }

    /// The scope a query names with its keyword (see `SearchContext.text(after:)`). The scopes
    /// that answer to the word decide, whether or not there is text for one of them.
    static func scope(in context: SearchContext, scopes: [any SearchScope]) -> ScopeMatch? {
        // The space is added back, so a scope that lists everything for its keyword alone is asked too.
        let query = context.trimmed.lowercased() + " "
        let named = scopes.filter { query.hasPrefix($0.keyword.lowercased() + " ") && !context.isOff($0.builtIn) }
        if !named.isEmpty {
            return named.firstNonNil { scope in
                scope.text(in: context).map { ScopeMatch(scope: scope, text: $0, off: context.disabledBuiltIns) }
            }
        }

        guard !context.aliases.isEmpty else { return nil }
        for scope in scopes {
            if let item = scope.builtIn, let text = context.text(afterAliasOf: item) {
                return ScopeMatch(scope: scope, text: text, off: context.disabledBuiltIns)
            }
        }
        return nil
    }
}

/// Follows the rows a search delivers later. Each search supersedes the one before it, so rows that
/// arrive for an older query are dropped.
final class SearchUpdates {
    /// Bumped per search: a batch is delivered only while its search is still the newest.
    private var generation = 0
    private var task: Task<Void, Never>?

    /// Returns whether there is anything to wait for. `finish` runs once the last batch is in.
    func follow(_ updates: AsyncStream<[RootItem]>?, deliver: @escaping ([RootItem]) -> Void, finish: @escaping () -> Void) -> Bool {
        cancel()
        guard let updates else { return false }
        let started = generation
        task = Task { @MainActor [weak self] in
            for await rows in updates {
                guard let self, started == generation else { return }
                deliver(rows)
            }
            guard let self, started == generation else { return }
            finish()
        }
        return true
    }

    func cancel() {
        generation += 1
        task?.cancel()
        task = nil
    }

    deinit {
        task?.cancel()
    }
}

extension AsyncStream where Element == [RootItem] {
    /// One batch of rows that takes a while to find, made off the main actor. Nil sends nothing, and a search
    /// that moves on cancels the work. With a pause, nothing is asked until the typing has rested that long.
    static func once(after pause: Duration = .zero, _ rows: @escaping @Sendable () async -> [RootItem]?) -> AsyncStream<[RootItem]> {
        let (stream, continuation) = makeStream(of: [RootItem].self)
        let work = Task { @concurrent in
            try? await Task.sleep(for: pause)
            if !Task.isCancelled, let rows = await rows(), !Task.isCancelled {
                continuation.yield(rows)
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in work.cancel() }
        return stream
    }
}
