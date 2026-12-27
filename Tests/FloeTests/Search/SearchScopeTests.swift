//
//  SearchScopeTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import ApplicationServices
@testable import Floe
import Foundation
import Testing

/// A scope whose later rows arrive only when the test sends them.
private final class SlowScope: SearchScope {
    let keyword: String
    let title = "Slow"
    let emptyTitle = "Nothing slow"
    var builtIn: RootItem?
    var immediate: [RootItem] = []
    /// The texts searched for, in order.
    private(set) var started: [String] = []
    private(set) var cancelled: Set<String> = []
    private var continuations: [String: AsyncStream<[RootItem]>.Continuation] = [:]

    init(keyword: String = "slow") {
        self.keyword = keyword
    }

    func results(for _: String, context _: SearchContext) -> [RootItem] {
        immediate
    }

    func updates(for text: String, context _: SearchContext) -> AsyncStream<[RootItem]>? {
        started.append(text)
        let (stream, continuation) = AsyncStream.makeStream(of: [RootItem].self)
        continuation.onTermination = { [weak self] reason in
            guard case .cancelled = reason else { return }
            Task { @MainActor in self?.cancelled.insert(text) }
        }
        continuations[text] = continuation
        return stream
    }

    func send(_ rows: [RootItem], for text: String) {
        continuations[text]?.yield(rows)
    }

    func finish(_ text: String) {
        continuations[text]?.finish()
    }
}

/// Counts scans from any thread.
private final nonisolated class ScanCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.withLock { count }
    }

    func increment() {
        lock.withLock { count += 1 }
    }
}

private func file(_ name: String) -> FileResult {
    FileResult(url: URL(fileURLWithPath: "/floe-tests-no-such-folder/\(name)"), name: name, displayPath: "/floe-tests-no-such-folder", contentType: nil, lastUsed: nil)
}

private func clip(_ text: String, pinned: Bool = false, age: TimeInterval = 0, app: String? = nil) -> ClipboardEntry {
    ClipboardEntry(id: UUID(), kind: .text, text: text, date: Date(timeIntervalSince1970: 1_000_000 - age), pinned: pinned, sourceApp: app)
}

private nonisolated func extra(_ name: String, owner: String = "") -> MenuBarExtra {
    MenuBarExtra(id: "test|\(name)", name: name, ownerName: owner, ownerURL: nil, frame: .zero, element: AXUIElementCreateSystemWide())
}

@MainActor
struct SearchScopeTests {
    private let files = SlowScope(keyword: "files")
    private let github = Quicklink(name: "GitHub", keyword: "gh", url: "https://github.com/search?q={query}")

    private func waitFor(_ label: String, _ condition: () -> Bool) async {
        for _ in 0 ..< 1000 {
            if condition() {
                return
            }
            try? await Task.sleep(for: .milliseconds(1))
        }
        Issue.record("the expected state never arrived: \(label)")
    }

    private func makeModel(scopes: [any SearchScope], apps: [AppEntry] = [], usage: UsageStore = .shared) -> LauncherModel {
        let settings = AppSettings(defaults: MemoryDefaults())
        return LauncherModel(settings: settings, usage: usage, snapshot: CatalogSnapshot(apps: apps, commands: []), scopes: scopes)
    }

    private func scope(_ query: String, _ configure: (inout SearchContext) -> Void = { _ in }) -> ScopeMatch? {
        var context = SearchContext(query: query)
        configure(&context)
        return RootSearch.scope(in: context, scopes: [files, SlowScope(keyword: "menu")])
    }

    // MARK: Parsing

    @Test func aKeywordASpaceAndSomeTextNameAScope() {
        let match = scope("files invoice 2026")
        #expect(match?.scope.keyword == "files")
        #expect(match?.text == "invoice 2026")
        #expect(scope("menu wifi")?.scope.keyword == "menu")
        #expect(scope("  files   invoice  ")?.text == "invoice", "the space around the text is not part of it")
    }

    private func fileAlias(_ query: String, alias: String = "f", configure: (inout SearchContext) -> Void = { _ in }) -> ScopeMatch? {
        var context = SearchContext(query: query)
        context.aliases[RootItem.fileSearchKey] = alias
        configure(&context)
        return RootSearch.scope(in: context, scopes: [FileSearchScope(), SlowScope(keyword: "menu")])
    }

    @Test func aSymbolAliasTakesAFileNameWithOrWithoutASpace() {
        #expect(fileAlias("'", alias: "'")?.text == "", "the alias alone asks for recent files")
        #expect(fileAlias("'fire", alias: "'")?.text == "fire")
        #expect(fileAlias("'  Fire 2026  ", alias: "'")?.text == "Fire 2026")
        #expect(fileAlias("‘Sam’s Notes", alias: "'")?.text == "Sam’s Notes")
        #expect(fileAlias("'fire", alias: "’")?.text == "fire")
        #expect(fileAlias("#fire", alias: "#")?.text == "fire")
        #expect(fileAlias("fire'", alias: "'") == nil)
        #expect(fileAlias("'fire", alias: "'") { $0.disabledBuiltIns = [RootItem.fileSearchKey] } == nil)
        #expect(fileAlias(":fire", alias: ":") == nil)
    }

    @Test func anExactApostropheAliasWinsOverAnEarlierVariant() {
        var context = SearchContext(query: "’fire")
        context.aliases[RootItem.fileSearchKey] = "'"
        context.aliases[RootItem.menuItemSearchKey] = "’"
        let scopes: [any SearchScope] = [FileSearchScope(), MenuItemSearchScope()]
        #expect(RootSearch.scope(in: context, scopes: scopes)?.scope.builtIn?.id == RootItem.menuItemSearchKey)
        context.disabledBuiltIns = [RootItem.menuItemSearchKey]
        #expect(RootSearch.scope(in: context, scopes: scopes)?.scope.builtIn?.id == RootItem.fileSearchKey)
        context.aliases[RootItem.noteDeskKey] = "’"
        #expect(RootSearch.scope(in: context, scopes: scopes) == nil)
        #expect(context.text(afterAliasOf: .noteDesk) == "fire")
    }

    @Test func aHostAShortcutOrToggleFocusWithTheExactApostropheKeepsIt() {
        var context = SearchContext(query: "’fire")
        context.sshHosts = [SSHHost(alias: "web")]
        context.shortcuts = [AppleShortcut(name: "Resize Image", identifier: "7E1D2C3B-4A5F-4E6D-8C7B-9A0F1E2D3C4B")]
        context.aliases[RootItem.noteDeskKey] = "'"
        #expect(context.text(afterAliasOf: .noteDesk) == "fire")
        for owner in context.sshHostRows + context.shortcutRows + [.focus(.toggle, shortcut: "")] {
            var taken = context
            taken.aliases[owner.id] = "’"
            #expect(taken.text(afterAliasOf: .noteDesk) == nil, "\(owner.id) has the exact alias")
            taken.hidden = [owner.id]
            #expect(taken.text(afterAliasOf: .noteDesk) == "fire", "\(owner.id) is hidden")
        }
    }

    @Test func aScopeNamedLikeAnAliasKeepsTheTextAnInputMethodCommits() {
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []), scopes: [files], sources: [])
        model.settings.aliases[RootItem.screenshotSearchKey] = "files"
        model.panelWillShow()
        model.fieldChanged(to: "files ni", marked: NSRange(location: 6, length: 2))
        model.fieldChanged(to: "files ni", marked: nil)
        #expect(model.screenshotSearch == nil)
        #expect(model.activeScope?.text == "ni")
    }

    @Test func aDisabledCommandDoesNotBlockAnApostropheAlias() {
        let command = Fixture.command("planets")
        let settings = AppSettings(defaults: MemoryDefaults())
        settings.aliases[RootItem.fileSearchKey] = "'"
        settings.aliases[command.id] = "’"
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: [command]), scopes: [files], sources: [])
        files.builtIn = .fileSearch
        model.query = "’fire"
        #expect(model.activeScope == nil, "the enabled command has the exact alias")
        settings.setEnabled(false, for: command)
        model.refresh()
        #expect(model.activeScope?.text == "fire")
        settings.setEnabled(true, for: command)
        model.refresh()
        #expect(model.activeScope == nil)
    }

    @Test func onlyTheActiveShellPrefixIsReserved() {
        for prefix in CommandPrefix.allCases {
            let alias = prefix.rawValue
            var context = SearchContext(query: alias + "fire")
            context.aliases[RootItem.screenshotSearchKey] = alias
            context.shell = ShellSettings()
            context.shell.prefix = prefix
            #expect(context.text(afterAliasOf: .screenshotSearch) == nil)
            context.shell.runs = false
            #expect(context.text(afterAliasOf: .screenshotSearch) == "fire")
            context.shell.runs = true
            context.shell.prefix = prefix == .greaterThan ? .dollar : .greaterThan
            #expect(context.text(afterAliasOf: .screenshotSearch) == "fire")
        }
    }

    @Test func pathAliasesNeedASpaceBeforeTheFileName() {
        for path in ["/", "/Us", "/Users/", "/Users/My Documents", "/unmatched"] {
            #expect(fileAlias(path, alias: "/") == nil)
        }
        #expect(fileAlias("/ fire", alias: "/")?.text == "fire")
        #expect(fileAlias("~", alias: "~") == nil)
        #expect(fileAlias("~/Desktop", alias: "~") == nil)
        #expect(fileAlias("~ fire", alias: "~")?.text == "fire")
    }

    @Test func theFileSearchAliasTakesAQueryWithoutReturn() {
        #expect(fileAlias("  F   Invoice 2026  ")?.query == "files Invoice 2026")
        #expect(fileAlias("files invoice")?.text == "invoice")
        #expect(fileAlias("f") == nil)
        #expect(fileAlias("f ") == nil)
        #expect(fileAlias("find invoice") == nil)
        #expect(fileAlias("f invoice") { $0.disabledBuiltIns = [RootItem.fileSearchKey] } == nil)
        #expect(fileAlias("menu wifi", alias: "menu")?.scope.keyword == "menu")
        #expect(fileAlias("d invoice", alias: "d") { $0.definitionKeyword = "d" } == nil)
        #expect(fileAlias(": smile", alias: ":") == nil)
        #expect(fileAlias("gh invoice", alias: "gh") { $0.quicklinks = [github] } == nil)
    }

    @Test func menuAndClipboardAliasesUseTheirExistingScopes() throws {
        let scopes: [any SearchScope] = [MenuItemSearchScope(), MenuBarSearchScope(), ClipboardSearchScope()]
        for scope in scopes {
            let key = try #require(scope.builtIn?.id)
            for query in ["'Export", "' Export", "m Export"] {
                var context = SearchContext(query: query)
                context.aliases[key] = query.hasPrefix("'") ? "'" : "m"
                let match = RootSearch.scope(in: context, scopes: scopes)
                #expect(match?.scope.keyword == scope.keyword)
                #expect(match?.text == "Export")
                context.disabledBuiltIns = [key]
                #expect(RootSearch.scope(in: context, scopes: scopes) == nil)
            }
        }
    }

    @Test func theEmojiAliasAndTheColonFindTheSameEmoji() {
        var context = SearchContext(query: "#fire")
        context.aliases[RootItem.emojiSearchKey] = "#"
        let provider = EmojiSearchProvider()
        let usual = provider.contribution(for: SearchContext(query: ":fire")).sectioned.map(\.id)
        #expect(!usual.isEmpty)
        #expect(provider.contribution(for: context).sectioned.map(\.id) == usual)
        context.disabledBuiltIns = [RootItem.emojiSearchKey]
        #expect(provider.contribution(for: context).sectioned.isEmpty)
    }

    @Test func theKeywordAloneIsAnOrdinarySearch() {
        #expect(scope("files") == nil)
        #expect(scope("files ") == nil, "a space with nothing after it asks for nothing yet")
        #expect(scope("") == nil)
    }

    @Test func theKeywordInsideOrdinaryTextIsAnOrdinarySearch() {
        #expect(scope("my files invoice") == nil)
        #expect(scope("filesystem check") == nil)
        #expect(scope("file invoice") == nil)
    }

    @Test func theKeywordMatchesInAnyCase() {
        #expect(scope("FILES Invoice")?.text == "Invoice")
        #expect(scope("Menu wifi")?.scope.keyword == "menu")
    }

    @Test func anUnknownKeywordIsAnOrdinarySearch() {
        #expect(scope("photos beach") == nil)
        #expect(scope("gh floe") == nil)
    }

    @Test func aQuicklinkOrAScriptThatAnswersToTheWordKeepsIt() {
        let link = Quicklink(name: "File Server", keyword: "files", url: "https://example.com/?q={query}")
        #expect(scope("files invoice") { $0.quicklinks = [link] } == nil)
        #expect(scope("files invoice") { $0.quicklinks = [github] } != nil, "another keyword takes nothing away")
        let script = ScriptCommand(
            file: URL(fileURLWithPath: "/tmp/menu.sh"), title: "Menu", packageName: nil, mode: .silent,
            needsConfirmation: false, icon: nil, arguments: []
        )
        #expect(scope("menu wifi") { $0.scripts = [script] } == nil)
    }

    @Test func aQuicklinkOrAScriptIsBeingTypedOnlyOnceSomethingIs() {
        let script = ScriptCommand(
            file: URL(fileURLWithPath: "/tmp/menu.sh"), title: "Menu", packageName: nil, mode: .silent,
            needsConfirmation: false, icon: nil, arguments: []
        )
        func typing(_ query: String) -> Bool {
            var context = SearchContext(query: query)
            context.quicklinks = [github]
            context.scripts = [script]
            return context.isTypingQuicklinkOrScript
        }
        #expect(!typing(""), "nothing typed starts no keyword")
        #expect(!typing("  "))
        #expect(typing("g"))
        #expect(typing("GH"), "a keyword answers in any case, as a script's title does")
        #expect(typing("me"))
        #expect(!typing("x"))
    }

    // MARK: In the root search

    @Test func typingAnApostropheAliasShowsFilesWithoutFallbacks() {
        files.builtIn = .fileSearch
        files.immediate = [.file(file("invoice.pdf"))]
        let model = makeModel(scopes: [files])
        model.settings.aliases[RootItem.fileSearchKey] = "'"
        model.query = "'"
        #expect(model.activeScope?.text == "")
        model.query = "'inv"
        #expect(files.started == ["", "inv"])
        #expect(model.results.map(\.id) == ["file:/floe-tests-no-such-folder/invoice.pdf"])
        model.query = ""
        #expect(model.activeScope == nil)
    }

    @Test func aFileFoundWithTheSlashAliasDoesNotCompleteAPath() throws {
        files.builtIn = .fileSearch
        let folder = FileResult(url: URL(fileURLWithPath: "/Applications", isDirectory: true), name: "Applications", displayPath: "/", contentType: nil, lastUsed: nil)
        files.immediate = [.file(folder)]
        let model = makeModel(scopes: [files], usage: UsageStore(defaults: MemoryDefaults()))
        model.settings.aliases[RootItem.fileSearchKey] = "/"
        model.query = "/ app"
        try #require(model.activeScope?.text == "app")
        #expect(!model.features.paths.tab(on: folder))
        #expect(model.query == "/ app")
    }

    @Test func aScopeShowsOnlyItsOwnRowsUnderItsTitle() {
        files.immediate = [.file(file("invoice.pdf"))]
        let model = makeModel(scopes: [files], apps: [AppEntry(name: "Invoices", url: URL(fileURLWithPath: "/Applications/Invoices.app"))])
        model.query = "files invoice"
        #expect(model.results.map(\.id) == ["file:/floe-tests-no-such-folder/invoice.pdf"])
        #expect(model.results.map(\.section) == ["Slow"])
        #expect(model.activeScope?.text == "invoice")
        #expect(model.panelState.isCollapsed(in: .compact) == false, "a scope has a query, so the compact panel is open")
    }

    @Test func anAppNamedLikeAScopeIsStillFoundByItsName() {
        let app = AppEntry(name: "Files", url: URL(fileURLWithPath: "/Applications/Files.app"))
        let model = makeModel(scopes: [files], apps: [app])
        model.query = "files"
        #expect(model.results.first?.id == "app:/Applications/Files.app")
        // With a space and nothing after it the search is still the ordinary one.
        for query in ["files", "files "] {
            model.query = query
            #expect(model.results.last?.id == "files-for:\(query.trimmingCharacters(in: .whitespaces))", "Search Files takes the text without the space")
            #expect(model.activeScope == nil)
        }
        #expect(files.started.isEmpty, "the scope was never asked")
    }

    @Test func leavingAScopeBringsTheOrdinarySearchBack() {
        let model = makeModel(scopes: [files], apps: [AppEntry(name: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"))])
        model.query = "files invoice"
        #expect(model.isAwaitingResults)
        model.query = "saf"
        #expect(model.results.first?.id == "app:/Applications/Safari.app")
        #expect(model.activeScope == nil)
        #expect(model.isAwaitingResults == false)
        model.query = ""
        #expect(model.results.contains { $0.section == "Applications" })
    }

    // MARK: Rows that arrive later

    @Test func laterRowsArriveInBatchesThatReplaceTheOnesShown() async {
        let model = makeModel(scopes: [files])
        model.query = "files inv"
        #expect(model.results.isEmpty)
        #expect(model.isAwaitingResults, "the stream is still open")

        files.send([.file(file("invoice.pdf"))], for: "inv")
        await waitFor("the first batch") { model.results.count == 1 }
        #expect(model.isAwaitingResults)

        files.send([.file(file("invoice.pdf")), .file(file("inventory.txt"))], for: "inv")
        await waitFor("the second batch") { model.results.count == 2 }
        #expect(model.results.map(\.item.title) == ["invoice.pdf", "inventory.txt"])
        #expect(model.results.allSatisfy { $0.section == "Slow" })

        files.finish("inv")
        await waitFor("the end of the stream") { !model.isAwaitingResults }
        #expect(model.results.count == 2, "the rows stay once the search is done")
    }

    @Test func aScopeReadAgainKeepsItsRowsUntilTheNewOnesArrive() async {
        let model = makeModel(scopes: [files])
        model.rereadScope()
        #expect(files.started.isEmpty, "an ordinary search has no scope to ask")
        model.query = "files inv"
        files.send([.file(file("invoice.pdf")), .file(file("inventory.txt"))], for: "inv")
        files.finish("inv")
        await waitFor("the first reading") { model.results.count == 2 && !model.isAwaitingResults }

        model.rereadScope()
        #expect(files.started == ["inv", "inv"])
        #expect(model.results.count == 2)
        files.send([.file(file("inventory.txt"))], for: "inv")
        files.finish("inv")
        await waitFor("the second reading") { !model.isAwaitingResults }
        #expect(model.results.map(\.item.title) == ["inventory.txt"])
    }

    @Test func aGrantReadsTheScopeOnScreenAgain() {
        let model = makeModel(scopes: [files])
        model.query = "files inv"
        model.accessibilityWasGranted()
        #expect(files.started == ["inv", "inv"])
    }

    @Test func rowsForASupersededQueryAreDropped() async {
        let model = makeModel(scopes: [files])
        model.query = "files inv"
        // Sent and superseded in one turn of the main actor: the batch is in flight when the query changes.
        files.send([.file(file("stale-in-flight.pdf"))], for: "inv")
        model.query = "files invoice"
        #expect(files.started == ["inv", "invoice"])

        files.send([.file(file("stale.pdf"))], for: "inv")
        files.send([.file(file("fresh.pdf"))], for: "invoice")
        await waitFor("the fresh batch") { !model.results.isEmpty }
        #expect(model.results.map(\.item.title) == ["fresh.pdf"])

        files.finish("inv")
        try? await Task.sleep(for: .milliseconds(20))
        #expect(model.isAwaitingResults, "the old search ending does not end the new one")
        #expect(model.results.map(\.item.title) == ["fresh.pdf"])
    }

    @Test(arguments: ["#meeting", "%meeting"])
    func openingAViewAliasStopsThePreviousScopeBeforeTheNextTypingWindow(_ input: String) async {
        let model = makeModel(scopes: [files])
        model.settings.notesApp = .antinote
        model.features.screenshots.environment.search.find = { _ in [] }
        model.settings.aliases[RootItem.noteDeskKey] = "#"
        model.settings.aliases[RootItem.screenshotSearchKey] = "%"
        model.panelWillShow()
        defer { model.leaveAllModes() }
        model.query = "files inv"
        files.send([.file(file("invoice.pdf"))], for: "inv")
        await waitFor("the first batch") { model.results.first?.item.title == "invoice.pdf" }
        #expect(model.isAwaitingResults)
        model.typing.window = 60
        model.query = input
        #expect((model.noteDesk?.query ?? model.screenshotSearch?.query) == "meeting")
        #expect(model.activeScope == nil)
        #expect(!model.isAwaitingResults)
        files.send([.file(file("late.pdf"))], for: "inv")
        await waitFor("the file search to stop") { files.cancelled.contains("inv") }
        #expect(!model.results.contains { $0.item.title == "late.pdf" })
    }

    @Test func rowsThatArriveAfterTheScopeWasLeftAreDropped() async {
        let model = makeModel(scopes: [files])
        model.query = "files inv"
        files.send([.file(file("late.pdf"))], for: "inv")
        model.query = "inv"
        let ordinary = model.results.map(\.id)
        try? await Task.sleep(for: .milliseconds(20))
        #expect(model.results.map(\.id) == ordinary)
        #expect(!ordinary.contains("file:/floe-tests-no-such-folder/late.pdf"))
    }

    @Test func aRefreshThatIsNotANewQueryLeavesARunningScopeAlone() async {
        let model = makeModel(scopes: [files])
        model.query = "files inv"
        files.send([.file(file("invoice.pdf"))], for: "inv")
        await waitFor("the batch") { model.results.count == 1 }

        model.toggleFavorite(.settings)
        model.query = "files inv "
        #expect(files.started == ["inv"], "the search was not started again")
        #expect(model.results.count == 1)
    }

    @Test func aSelectionTheUserMovedStaysOnItsRowWhenABatchArrives() async {
        let model = makeModel(scopes: [files])
        model.query = "files inv"
        files.send([.file(file("a.pdf")), .file(file("b.pdf"))], for: "inv")
        await waitFor("the first batch") { model.results.count == 2 }
        model.selection = 1

        files.send([.file(file("new.pdf")), .file(file("a.pdf")), .file(file("b.pdf"))], for: "inv")
        await waitFor("the second batch") { model.results.count == 3 }
        #expect(model.selectedRootItem?.title == "b.pdf")

        files.send([.file(file("new.pdf"))], for: "inv")
        await waitFor("the third batch") { model.results.count == 1 }
        #expect(model.selection == 0, "a row that is gone leaves the selection inside the list")
    }

    @Test func updatesForAnOlderSearchAreNeverDelivered() async {
        let updates = SearchUpdates()
        var delivered: [String] = []
        var finished = 0
        let old = AsyncStream.makeStream(of: [RootItem].self)
        let new = AsyncStream.makeStream(of: [RootItem].self)
        #expect(updates.follow(old.stream) { delivered += $0.map(\.title) } finish: { finished += 1 })
        old.continuation.yield([.file(file("old.pdf"))])
        #expect(updates.follow(new.stream) { delivered += $0.map(\.title) } finish: { finished += 1 })
        old.continuation.yield([.file(file("older.pdf"))])
        old.continuation.finish()
        new.continuation.yield([.file(file("new.pdf"))])
        new.continuation.finish()
        await waitFor("the newest search to finish") { finished == 1 }
        #expect(delivered == ["new.pdf"])
        #expect(updates.follow(nil) { _ in } finish: {} == false, "a search with nothing more to come is not waited for")
    }

    // MARK: Each scope

    @Test func theClipboardScopeListsMatchingEntriesPinsFirstThenNewest() {
        let entries = [
            clip("meeting notes", age: 30),
            clip("lunch order", age: 20),
            clip("Meeting agenda", pinned: true, age: 90),
            clip("link", age: 10, app: "Meeting Bar"),
        ]
        let scope = ClipboardSearchScope { entries }
        let rows = scope.results(for: "meeting", context: SearchContext(query: "clipboard meeting"))
        #expect(rows.map(\.title) == ["Meeting agenda", "link", "meeting notes"])
        #expect(rows.map(\.rowLabel) == ["Text", "Meeting Bar", "Text"])
        #expect(scope.results(for: "meeting notes", context: SearchContext(query: "")).map(\.title) == ["meeting notes"], "every word has to match")
        #expect(scope.keyword == "clipboard")
        #expect(scope.updates(for: "meeting", context: SearchContext(query: "")) == nil, "the history is already in memory")
    }

    @Test func theSearchTextFollowsTheCopies() {
        let memo = ClipboardSearchText()
        let first = [clip("One"), clip("Two")]
        #expect(memo.texts(for: first) == first.map(ClipboardSearchText.text(of:)))
        #expect(memo.texts(for: first)[0].contains("one"))
        let second = first + [clip("Three")]
        let texts = memo.texts(for: second)
        #expect(texts.count == 3)
        #expect(texts[2].contains("three"))
    }

    @Test func searchingIgnoresCaseOnceLowercased() {
        let entries = [clip("Meeting AGENDA")]
        let found = ClipboardSearchScope.matching(entries, query: "agenda meeting", searchText: ClipboardSearchText())
        #expect(found.map(\.text) == ["Meeting AGENDA"])
    }

    @Test func theClipboardScopeStopsAtItsLimit() {
        let entries = (0 ..< ClipboardSearchScope.limit + 10).map { clip("copy \($0)", age: TimeInterval($0)) }
        let scope = ClipboardSearchScope { entries }
        #expect(scope.results(for: "copy", context: SearchContext(query: "")).count == ClipboardSearchScope.limit)
    }

    @Test func withoutAccessibilityTheMenuScopeIsOneRowThatSaysSo() {
        let scans = ScanCount()
        let scope = MenuBarSearchScope(isTrusted: { false }, scan: {
            scans.increment()
            return []
        })
        let context = SearchContext(query: "menu wifi")
        let rows = scope.results(for: "wifi", context: context)
        #expect(rows.map(\.id) == ["menubar-access"])
        #expect(rows.first?.title == AccessibilityNotice.menuBarRow.text())
        #expect(scope.updates(for: "wifi", context: context) == nil)
        #expect(scans.value == 0, "nothing is scanned without the permission")
    }

    @Test func theMenuScopeScansOnceAndRanksItemsByTheNameTheyAreShownBy() async {
        let scans = ScanCount()
        // The scope's own clock: a slow machine cannot make the scan look old.
        var now = Date(timeIntervalSinceReferenceDate: 0)
        let scope = MenuBarSearchScope(isTrusted: { true }, scan: {
            scans.increment()
            return [extra("Clock"), extra("AirPort", owner: "Control Center"), extra("Battery")]
        }, now: { now })
        var context = SearchContext(query: "menu wifi")
        context.menuBarItemNames = ["test|AirPort": "Wifi"]
        #expect(scope.results(for: "wifi", context: context).isEmpty, "nothing is known before the first scan")

        var batches: [[RootItem]] = []
        if let updates = scope.updates(for: "wifi", context: context) {
            for await batch in updates {
                batches.append(batch)
            }
        }
        #expect(batches.map { $0.map(\.title) } == [["Wifi"]])
        #expect(batches.first?.first?.id == "menubar-item:test|AirPort")
        #expect(batches.first?.first?.rowLabel == "Control Center")

        #expect(scope.updates(for: "clock", context: context) == nil, "a fresh scan is reused while typing")
        #expect(scope.results(for: "clock", context: context).map(\.title) == ["Clock"])
        #expect(scans.value == 1)

        now += MenuBarSearchScope.scanLifetime
        #expect(scope.updates(for: "clock", context: context) != nil, "a scan as old as its lifetime is made again")
    }

    @Test func theStandardScopesAreFilesClipboardMenuSSHProcessesPortsShortcutsTimersContactsWindowsMenusBookmarksHomebrewSoundTranslationPlacesRecentFilesAndKeywords() {
        #expect(RootSearch.standardScopes { [] }.map(\.keyword) == ["files", "clipboard", "menu", "ssh", "kill", "port", "port", "using", "awake", "caffeinate", "receipts", "calc", "shortcuts", "timers", "contact", "windows", "menus", "bookmarks", "brew", "output", "input", "translate", "maps", "recent", "keywords", "?"])
        #expect(RootSearch.standardScopes { [] }.map(\.title) == ["Files", "Clipboard History", "Menu Bar Items", "SSH Hosts", "Running Processes", "Listening on the Port", "Listening Ports", "Using It Now", "Keep Awake", "Keep Awake", "Receipts", "Calculator History", "Shortcuts", "Timers", "Contacts", "Open Windows", "Menu Items", "Bookmarks", "Homebrew", "Sound Output", "Sound Input", "Translation", "Places", "Recently Used Files", "Keywords", "Keywords"])
    }

    // MARK: The new rows

    private var scopeRows: [RootItem] {
        [.file(file("invoice.pdf")), .clipboardEntry(clip("meeting notes")), .menuBarItem(extra("Clock"), name: "Clock"), .menuBarAccess]
    }

    @Test func aScopeRowOpensAsItsOwnViewWouldAndIsNotRecordedAsUsed() {
        let usage = UsageStore(defaults: MemoryDefaults())
        let model = makeModel(scopes: [], usage: usage)
        var opened: [String] = []
        model.scopeResultOpener = { opened.append($0.id) }
        let rows = scopeRows
        for row in rows {
            model.activate(row)
        }
        #expect(opened == rows.map(\.id))
        #expect(usage.records.isEmpty, "a row found just now leaves no usage record under its id")

        model.activate(.settings)
        #expect(usage.records.keys.sorted() == ["settings"], "an ordinary row is still recorded")
    }

    @Test func openingAFileRowClosesThePanelAndGoesBackToTheRoot() {
        let model = makeModel(scopes: [files])
        var hidden = 0
        var opened: [String] = []
        model.panelHost.hidePanel = { hidden += 1 }
        model.fileSearch.spotlight.opener = { opened.append($0.lastPathComponent) }
        files.immediate = [.file(file("invoice.pdf"))]
        model.query = "files invoice"
        model.activate(model.results[0].item)
        #expect(opened == ["invoice.pdf"])
        #expect(hidden == 1)
        #expect(model.query.isEmpty)
        #expect(model.activeScope == nil)
    }

    @Test func scopeRowsCannotBeFavorites() {
        let model = makeModel(scopes: [])
        for row in scopeRows {
            #expect(LauncherModel.keepsItsPlace(row) == false)
            model.toggleFavorite(row)
            #expect(model.isFavorite(row) == false)
            #expect(!model.rootActions(for: row).contains { $0?.title == "Add to Favorites" })
        }
        #expect(RootItem.settings.isScopeResult == false)
    }

    @Test func scopeRowsNameWhatReturnDoesAndAFileOffersItsFileActions() {
        let model = makeModel(scopes: [])
        let rows = scopeRows
        #expect(rows.map(model.primaryActionTitle) == ["Open", "Paste", "Click Item", "Open"])
        let fileTitles = model.rootActions(for: rows[0]).map { $0?.title ?? "-" }
        #expect(fileTitles.first == "Open")
        #expect(fileTitles.contains("Show in Finder") && fileTitles.contains("Copy Path"))
        #expect(model.rootActions(for: rows[1]).map { $0?.title ?? "-" } == ["Paste", "Copy", "Save as Snippet"])
        #expect(model.rootActions(for: rows[2]).map { $0?.title ?? "-" } == ["Click Item"])
    }

    @Test func scopeRowsHaveNoAliasAndSayWhatKindTheyAre() {
        #expect(scopeRows.map(\.kind) == ["File", "Clipboard", "Menu Bar", "Menu Bar"])
        #expect(scopeRows.allSatisfy { $0.settingsKey == nil })
        #expect(scopeRows[0].rowLabel == "floe-tests-no-such-folder")
        #expect(RootItem.settings.rowLabel == "Floe", "an ordinary row still shows its kind")
    }
}
