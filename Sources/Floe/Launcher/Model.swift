//
//  Model.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import ApplicationServices
import Combine
import ThawUI

final class LauncherModel: ObservableObject {
    @Published var query = "" {
        didSet { queryChanged() }
    }

    /// What the search field holds while an input method composes in it, when query has the composed letters too.
    var heldWhileComposing: String?

    let typing = TypingSettle()
    /// The text the results on screen answer. While typing is paced it trails `query`, and rows mark their matches by it.
    private(set) var searchedQuery = ""

    @Published private(set) var results: [RootResult] = [] {
        didSet {
            resultsVersion += 1
            rowSelection.reset()
            tellTheSelectedRow()
        }
    }

    @Published var selection = 0 {
        didSet { selectionMoved() }
    }

    /// The modifiers held while the panel is key, for quick-pick keys shown only while theirs are down.
    @Published var heldModifiers: NSEvent.ModifierFlags = []

    /// Counts every new list of results, so the list view knows one from the next without comparing rows.
    private(set) var resultsVersion = 0
    let rowSelection = RowSelection()
    let pointerRest = PointerRest()
    let refusal = ReturnRefusal()
    /// The alert sound, for a key that has nothing to act on. Tests count it instead.
    var beep: () -> Void = { NSSound.beep() }

    /// Runs extension commands and keeps the one on screen.
    let runner = ExtensionRunner()
    /// The setup form on screen, if any. What is typed into it is `setupForm`'s.
    @Published var setup: SetupRequest?
    /// Not published: typing in the form redraws the form only.
    let setupForm = SetupFormModel()
    /// Bumped whenever the panel is shown so the search field can take focus again.
    @Published var focusToken = 0
    /// The apps, commands, scripts, panes and hosts the search finds; the model refreshes when a part changes.
    let catalog: CatalogStore

    /// The views open instead of the root search, the one on screen last. Changed through enter and leave only.
    @Published var modes = ModeStack()
    /// The file search's own state. Not published: its changes redraw its view only.
    var fileSearch: FileSearchModel {
        if let madeFileSearch {
            return madeFileSearch
        }
        let search = makeFileSearch()
        madeFileSearch = search
        return search
    }

    /// Nil until the file search is first used, so a reset does not make one only to cancel it.
    private var madeFileSearch: FileSearchModel?

    /// The clipboard history view's own state. Not published: its changes redraw its view only.
    lazy var clipboardHistory = makeClipboardHistory()
    /// The clipboard history the panel shows, recorded since Floe started.
    let clipboard: ClipboardHistoryStore
    /// The last save of the notes view closed last: true once it is written.
    var noteDeskSave: Task<Bool, Never>?
    /// A question asked before something that cannot be taken back, over whatever the panel shows.
    @Published var question: PanelQuestion?
    /// Answers the question. A test replaces it: the real thing reaches the chosen AI source.
    var askAIRequest: AskAIModel.Request = AskAIModel.live
    /// Whether an AI source can answer. The app delegate sets it; without one no Ask AI row is offered.
    var canAskAI: () -> Bool = { false }
    /// The menu bar item search's own state. Not published: its changes redraw its view only.
    lazy var menuBarSearch = makeMenuBarSearch()
    /// What that search asks of the system. A test replaces it: the real thing reads another app's menus.
    var menuItemEnvironment = MenuItemSearchModel.Environment()

    /// What the model asks of the process around it.
    var panelHost = PanelHost()

    /// The scope whose rows are on screen, when the query names one.
    var activeScope: ScopeMatch?
    /// True while a scope's rows are still on their way.
    @Published private(set) var isAwaitingResults = false
    /// Stands in for opening a scope's row. Tests set it: the real thing pastes and clicks outside the launcher.
    var scopeResultOpener: ((RootItem) -> Void)?
    private let scopes: [any SearchScope]
    private let scopeUpdates = SearchUpdates()
    /// The optional sources, and the rows they found for the ordinary search on screen.
    private let sources: [any SearchSource]
    private let sourceSearch = SourceSearch()
    /// What the providers answered for the ordinary search on screen, which rows found later join.
    var rootAnswer: RootSearchAnswer?
    lazy var definitionSearch = DefinitionSearch()
    lazy var calculatorSearch = CalculatorSearch()
    lazy var textChangeSearch = TextChangeSearch()
    lazy var pathListing = PathListing(asked: { [weak self] in self?.features.paths.environment.asked($0) ?? false })
    /// The work each ordinary search starts that answers after the list is shown.
    var lateAnswers: [any LateAnswer] {
        [definitionSearch, calculatorSearch, textChangeSearch, pathListing]
    }

    let settings: AppSettings
    /// The apps the roles resolve to, kept until something they depend on changes.
    let resolvedApps: ResolvedApps
    private var cancellables: Set<AnyCancellable> = []
    var clipboardOpener = ClipboardOpener.system
    var linkOpener = LinkOpener.system
    /// Asks before a link from a browser or another app runs a command; a test answers in its place.
    var confirmsCommandLink: @MainActor (ExtensionCommand, [String: Any]?) -> Bool = LauncherModel.askToRun
    var quicklinkFills = QuicklinkFillReader.system
    let usage: UsageStore
    /// How much each app was used anywhere, for search to rank by.
    let appUse: RecentAppUse
    /// The launcher's features, each handed what it asks of the launcher.
    lazy var features = LauncherFeatures(model: self)
    /// Where in the remembered searches the field stands, while the Up arrow walks back through them.
    var recalledQuery: Int?
    /// Whether a typed path lists hidden files too, as Command-Shift-Period switches it. Kept until Floe quits.
    var showsHiddenFiles = false
    private var didAutorun = false
    private var pendingReset: DispatchWorkItem?
    /// What the command that closed the panel asked for the open command; read by the hide that follows.
    private var closingPopToRoot = PopToRoot.followsSetting
    /// The reset is held for a suspended command, with no timer to end it.
    private var isHeldUntilShown = false
    private(set) var isPanelShown = false
    /// Floe's own Actions menu, when ⌘K opened it on a view's rows.
    let actionPanel = ActionPanelPresenter()
    /// True while an app's hotkey runs the Primary Action for apps, and while a question it asked goes ahead. The
    /// panel holds what the user left in it, so a row that leaves only hides it, and closing keeps a held command as
    /// it always does.
    var isRunningAppHotkey = false
    /// Construction never scans: `startCatalogLoading()` fills the catalog after subscribers are wired.
    init(
        scanner: any CatalogScanning = CatalogLoader(),
        settings: AppSettings = .shared,
        usage: UsageStore = .shared,
        appUse: RecentAppUse = .shared,
        snapshot: CatalogSnapshot? = nil,
        scopes: [any SearchScope]? = nil,
        sources: [any SearchSource]? = nil,
        clipboard: ClipboardHistoryStore? = nil
    ) {
        let clipboard = clipboard ?? .detached()
        self.clipboard = clipboard
        self.scopes = scopes ?? RootSearch.standardScopes { clipboard.entries }
        self.sources = sources ?? RootSearch.standardSources()
        self.settings = settings
        self.usage = usage
        self.appUse = appUse
        catalog = CatalogStore(scanner: scanner, settings: settings, snapshot: snapshot)
        resolvedApps = ResolvedApps(settings: settings)
        catalog.onChange = { [weak self] in self?.catalogChanged($0) }
        connectRunner()
        // Views read the catalog's loading state and the open command through the model, so their changes redraw it.
        catalog.$isLoading.removeDuplicates().dropFirst().map { _ in () }
            .merge(with: runner.$session.dropFirst().map { _ in () })
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &cancellables)
        CalendarAgenda.shared.onChange = { [weak self] in self?.refreshKeepingChoice() }
        resolvedApps.followChoices()
        refresh()
    }

    /// Recomputes the search's results. An alias is tried for a new query, and again once an input method let go of it.
    func refresh(retryingAlias: Bool = false) {
        let started = Date()
        let isNewQuery = searchedQuery != query
        searchedQuery = query
        defer {
            if Date().timeIntervalSince(started) >= Log.slowSearch {
                Log.search.warning("Slow search: \(Log.milliseconds(since: started)) ms for \(query.count) characters, \(results.count) rows")
            }
        }
        var context = searchContext()
        // A source that is switched on also answers to its keyword, after the scopes that are always there.
        let enabled = RootSearch.enabled(sources, in: settings.searchSources).filter { !context.isOff($0.builtIn) }
        guard let match = RootSearch.scope(in: context, scopes: ClipboardApps.scopes(scopes, handler: settings.clipboardHandler, parked: settings.clipboardHistoryIsParked) + enabled) else {
            if isNewQuery || retryingAlias, openSearchAlias(in: context) { return }
            activeScope = nil
            scopeUpdates.cancel()
            selection = 0
            // The list is shown at once; a source's rows join it when they arrive.
            sourceSearch.search(context, sources: enabled) { [weak self] in self?.showSourceRows() }
            for late in lateAnswers {
                late.start(context) { [weak self] in self?.showLateAnswers() }
                late.answer(into: &context)
            }
            isAwaitingResults = isWaitingOnAnswers
            let answer = RootSearchAnswer(for: context)
            rootAnswer = answer
            results = answer.results(sources: sourceSearch.rows)
            return
        }
        // A refresh that is not a new query, such as a rescan or a favorite, leaves a running scope alone, unless a
        // built-in command was switched on or off.
        guard match.query != activeScope?.query || match.off != activeScope?.off else { return }
        sourceSearch.cancel()
        lateAnswers.forEach { $0.cancel() }
        rootAnswer = nil
        activeScope = match
        selection = 0
        results = match.rows(match.scope.results(for: match.text, context: context))
        isAwaitingResults = scopeUpdates.follow(match.scope.updates(for: match.text, context: context)) { [weak self] items in
            self?.showScoped(match.rows(items))
        } finish: { [weak self] in
            self?.isAwaitingResults = false
        }
    }

    /// Whether a source or a late answer that shows a spinner is still working on the ordinary search.
    private var isWaitingOnAnswers: Bool {
        sourceSearch.isSearching || lateAnswers.contains { $0.showsProgress }
    }

    /// Rows that arrived after the query was typed. A selection the user moved stays on its row.
    private func showScoped(_ rows: [RootResult]) {
        let selected = selection == 0 ? nil : selectedRootItem?.id
        results = rows
        selection = selected.flatMap { id in rows.firstIndex { $0.id == id } } ?? min(selection, max(rows.count - 1, 0))
    }

    /// A source's rows arrived below the ranked ones, or a late answer above them. The providers are not asked
    /// again, and the selection stays on the row it was on.
    func showSourceRows() {
        guard let rootAnswer else { return }
        let selected = selectedRootItem?.id
        isAwaitingResults = isWaitingOnAnswers
        results = rootAnswer.results(sources: sourceSearch.rows)
        selection = selected.flatMap { id in results.firstIndex { $0.id == id } } ?? min(selection, max(results.count - 1, 0))
    }

    /// `FLOE_AUTORUN=extension/command` opens a command at startup, for screenshots and debugging.
    /// It waits for the command load that is current when it runs and attempts the command once;
    /// later rescans never rerun it.
    func autorun(
        target: String? = ProcessInfo.processInfo.environment["FLOE_AUTORUN"],
        launch: ((ExtensionCommand) -> Void)? = nil
    ) {
        Task { @MainActor [weak self] in
            await self?.catalog.waitForCommands()
            guard let self, !didAutorun else { return }
            didAutorun = true
            guard let target, let command = commands.first(where: { $0.id == target }) else { return }
            if let launch {
                launch(command)
            } else {
                runner.run(command)
            }
        }
    }

    /// The panel closed. The open command survives for the configured delay, so reopening resumes it.
    func panelDidHide() {
        heldModifiers = []
        isPanelShown = false
        // Closing the panel is no answer to go ahead on, and closes its Actions menu as a click outside a menu does.
        question = nil
        actionPanel.close()
        pendingReset?.cancel()
        let asked = closingPopToRoot
        closingPopToRoot = .followsSetting
        let delay = asked == .immediate ? 0 : settings.popToRootDelay
        guard delay > 0 || asked == .suspended, runner.session != nil || setup != nil else {
            reset()
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.reset() }
        pendingReset = work
        isHeldUntilShown = asked == .suspended
        // Suspended waits as long as the prompt takes: the reset is held, not scheduled, until the panel shows.
        if !isHeldUntilShown {
            DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(delay), execute: work)
        }
    }

    /// What closeMainWindow asked for the open command. A panel already hidden has had its hide, so its timer changes here.
    func popToRoot(_ asked: PopToRoot) {
        guard !isPanelShown else {
            closingPopToRoot = asked
            return
        }
        switch asked {
        case .followsSetting:
            break
        case .immediate:
            reset()
        case .suspended where pendingReset != nil:
            pendingReset?.cancel()
            pendingReset = DispatchWorkItem { [weak self] in self?.reset() }
            isHeldUntilShown = true
        case .suspended:
            break
        }
    }

    /// A held command that ends while hidden has nothing to come back to, so the held reset runs now.
    func commandEnded() {
        if isHeldUntilShown, !isPanelShown {
            reset()
        }
    }

    /// Whether the panel is hidden with its command kept for the user to come back to.
    var isWaitingToResume: Bool {
        pendingReset != nil
    }

    /// Cancels the deferred reset. What is read again for the search waits for panelDidShow.
    /// held are the modifier keys already down as the panel opens, such as ⌘ still held after ⌘Space: their press
    /// came before the panel could see it.
    func panelWillShow(held: NSEvent.ModifierFlags = []) {
        isPanelShown = true
        pendingReset?.cancel()
        pendingReset = nil
        isHeldUntilShown = false
        hold(held)
    }

    /// Back to the root search, ending any open command.
    func reset() {
        pendingReset?.cancel()
        pendingReset = nil
        isHeldUntilShown = false
        runner.endOpenCommand()
        setup = nil
        leaveAllModes()
        madeFileSearch?.cancel()
        clearRootSearch()
    }

    /// An empty root search with its Actions menu closed. The views open over it stay.
    func clearRootSearch() {
        recalledQuery = nil
        actionPanel.close()
        heldWhileComposing = nil
        query = ""
    }
}
