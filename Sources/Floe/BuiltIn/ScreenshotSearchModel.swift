//
//  ScreenshotSearchModel.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import ThawUI

/// Putting a screenshot into the app the user came from, for Search Screenshots and Paste Latest Screenshot.
struct ScreenshotPasting {
    var png: @concurrent @Sendable (URL) async -> Data? = ScreenshotLibrary.png(of:)
    var write: (URL, Data?) -> Bool = { ScreenshotLibrary.copy($0, png: $1) }
    var canPasteDirectly: () -> Bool = { KeySimulation.canPress }
    var pressPaste: () -> Void = { KeySimulation.pasteWhenClear() }
    var frontApp: () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    /// False when the pasteboard did not take it.
    func copy(_ url: URL) async -> Bool {
        write(url, await png(url))
    }

    /// The panel goes first, so the app the user came from is the one that gets Command-V. Without Accessibility
    /// the screenshot stays on the clipboard and the HUD says so. A paste cancelled while the picture was made writes
    /// nothing. A target is the app in front when a paste was asked for without the panel: should another app be in
    /// front by now, or the launcher be open, the screenshot is only copied.
    func paste(_ url: URL, host: ModeHost, into target: pid_t? = nil) async {
        let png = await png(url)
        guard !Task.isCancelled, write(url, png) else { return }
        let copied = String(localized: "Copied. Press ⌘V to paste.", bundle: .floe)
        if let target, host.isPanelShown() || frontApp() != target {
            host.showHUD(copied)
            return
        }
        host.dismiss()
        if canPasteDirectly() {
            pressPaste()
        } else {
            host.showHUD(copied)
        }
    }
}

/// Search Screenshots in the panel: finding them, matching their names and the text read in them, and what Return,
/// the Actions menu and keys do on the selected one. A new model is made each time the view opens.
final class ScreenshotSearchModel: ObservableObject {
    /// What the search asks of the system. Tests pass their own: no Spotlight, no Vision, no pasteboard.
    struct Environment {
        var find: @concurrent @Sendable ([URL]) async -> [Screenshot] = { await ScreenshotLibrary.find(in: $0) }
        var readText: @concurrent @Sendable (URL) async -> String = ScreenshotLibrary.text(in:)
        var pasting = ScreenshotPasting()
        var copyText: (String) -> Void = { NSPasteboard.general.copy($0) }
        var preview: (URL) -> Void = { QuickLookPresenter.shared.show($0) }
        var defaults = UserDefaults.standard
    }

    @Published var query = "" {
        didSet {
            selection = 0
            isBrowsing = false
            refilter()
        }
    }

    @Published private(set) var results: [Screenshot] = []
    @Published var selection = 0
    @Published private(set) var isLoading = false
    /// How many screenshots are still to be read for their text, while they are read.
    @Published private(set) var unread = 0
    @Published var layout: ScreenshotLayout {
        didSet { environment.defaults.set(layout.rawValue, forKey: ScreenshotLayout.storageKey) }
    }

    /// How many thumbnails a row of the grid holds, which the view measures. One in the list.
    var perRow = 1
    var host = ModeHost()
    /// The roles a file can be opened in, read each time the Actions menu is built.
    var preferredApps: () -> [RoleApp] = { [] }
    /// The user's keys and scripts on files, which act on a screenshot as on any file.
    var alternatives = AlternativeActions()

    /// The finding, the reading and the paste under way, which a test waits for.
    private(set) var loading: Task<Void, Never>?
    private(set) var reading: Task<Void, Never>?
    private(set) var pasting: Task<Void, Never>?
    /// Another view is in front: the reading waits until this one is on screen again.
    private(set) var isCovered = false
    /// Whether the arrows moved the selection since the text last changed: Space then previews the screenshot.
    private var isBrowsing = false
    private var all: [Screenshot] = []
    private var texts: [String: String] = [:]
    /// Each screenshot's name and text folded for matching, made once rather than at every key typed.
    private var haystacks: [String: String] = [:]
    private let folders: [URL]
    /// Nil when the user turned reading off: then only names are searched.
    private var store: ScreenshotTextStore?
    private let environment: Environment

    init(folders: [URL], store: ScreenshotTextStore?, environment: Environment = Environment()) {
        self.folders = folders
        self.store = store
        self.environment = environment
        layout = environment.defaults.string(forKey: ScreenshotLayout.storageKey).flatMap(ScreenshotLayout.init) ?? .grid
    }

    var selectedScreenshot: Screenshot? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    /// Why no screenshot is shown, which the view says in its place. Nil while there are some.
    enum Emptiness: Equatable {
        case finding, noScreenshots, stillReading, noMatch
    }

    var emptiness: Emptiness? {
        guard results.isEmpty else { return nil }
        if isLoading {
            return .finding
        }
        if query.isEmpty {
            return .noScreenshots
        }
        return unread > 0 ? .stillReading : .noMatch
    }

    /// What was read in a screenshot, nil until it has been.
    func text(of shot: Screenshot) -> String? {
        texts[shot.id]
    }

    /// The line of its text that a screenshot matched the query by, when its name did not.
    func excerpt(of shot: Screenshot) -> String? {
        texts[shot.id].flatMap { Screenshots.excerpt(of: $0, name: shot.name, words: Screenshots.words(of: query)) }
    }

    /// Finds the screenshots, then reads the text of those not read yet, newest first.
    func load() {
        isLoading = true
        let find = environment.find
        let folders = folders
        loading = Task { [weak self] in
            let found = await find(folders)
            guard let self, !Task.isCancelled else { return }
            all = found
            if let store {
                texts = await store.texts(for: found)
                guard !Task.isCancelled else { return }
            }
            isLoading = false
            refilter()
            read()
        }
    }

    /// Stops the finding, the reading and a paste not made yet, and keeps what was read, for when the view leaves
    /// the screen.
    func cancel() {
        loading?.cancel()
        reading?.cancel()
        pasting?.cancel()
    }

    /// Another view came in front of this one: the reading stops, keeping what was read.
    func pauseReading() {
        isCovered = true
        reading?.cancel()
    }

    /// This view is on screen again: the reading goes on where it stopped.
    func resumeReading() {
        guard isCovered else { return }
        isCovered = false
        if !isLoading {
            read()
        }
    }

    /// The user turned reading off while the view was open: the reading stops, what was read is let go, and names
    /// are still searched.
    func stopReading() {
        reading?.cancel()
        store = nil
        texts = [:]
        haystacks = [:]
        unread = 0
        refilter()
    }

    private func read() {
        guard let store, !isCovered else { return }
        let readText = environment.readText
        let shots = all
        reading = Task { [weak self] in
            let queue = await store.unread(shots)
            self?.unread = queue.count
            for (index, shot) in queue.enumerated() {
                if Task.isCancelled {
                    break
                }
                let text = await readText(shot.url)
                await store.record(text, for: shot)
                // Reading may have been turned off while this one was read.
                guard let self, self.store === store else { break }
                texts[shot.id] = text
                haystacks[shot.id] = nil
                unread = queue.count - index - 1
                // Only this screenshot can have come to match, so the rest are matched again only when it did.
                if !query.isEmpty, Screenshots.matches(haystack: haystack(of: shot), words: Screenshots.words(of: query)) {
                    refilter()
                }
            }
            await store.save(keeping: shots)
            self?.unread = 0
        }
    }

    private func haystack(of shot: Screenshot) -> String {
        if let haystack = haystacks[shot.id] {
            return haystack
        }
        let haystack = Screenshots.haystack(name: shot.name, text: texts[shot.id])
        haystacks[shot.id] = haystack
        return haystack
    }

    /// Matches the query again, keeping the same screenshot selected when it still matches.
    private func refilter() {
        let selected = selectedScreenshot?.id
        let words = Screenshots.words(of: query)
        results = words.isEmpty ? all : all.filter { Screenshots.matches(haystack: haystack(of: $0), words: words) }
        if let selected, let index = results.firstIndex(where: { $0.id == selected }) {
            selection = index
        } else {
            selection = max(0, min(selection, results.count - 1))
        }
    }

    // MARK: Acting

    static var pasteTitle: String {
        String(localized: "Paste", bundle: .floe, comment: "A button that pastes the selected screenshot into the app in front.")
    }

    func paste(_ shot: Screenshot) {
        pasting?.cancel()
        let pasting = environment.pasting
        let host = host
        self.pasting = Task { await pasting.paste(shot.url, host: host) }
    }

    func copy(_ shot: Screenshot) {
        Task {
            guard await environment.pasting.copy(shot.url) else { return }
            host.showHUD(String(localized: "Copied", bundle: .floe, comment: "Said after something was copied."))
        }
    }

    func copyText(of shot: Screenshot) {
        guard let text = texts[shot.id], !text.isEmpty else {
            let line = texts[shot.id] == nil
                ? String(localized: "The text in this screenshot hasn't been read yet", bundle: .floe)
                : String(localized: "No text was found in this screenshot", bundle: .floe)
            host.showHUD(line)
            return
        }
        environment.copyText(text)
        host.showHUD(HUDText.copied(text))
    }

    /// The keys of a screenshot's own rows. Return pastes, as the bottom bar says.
    static let copyKeys = KeyCombination(key: .returnKey, modifiers: .option)
    static var copyTextKeys: KeyCombination {
        KeyCombination(key: KeyLayout.current.key(typing: "t"), modifiers: [.command, .shift])
    }

    /// The Actions menu: pasting and copying the screenshot, then what can be done with any file.
    func actions(for shot: Screenshot) -> [ItemAction?] {
        var rows: [ItemAction?] = [
            ItemAction(title: Self.pasteTitle, symbol: "return", id: .primary) { [weak self] in self?.paste(shot) },
            ItemAction(title: String(localized: "Copy Screenshot", bundle: .floe), symbol: "doc.on.doc", shortcut: Self.copyKeys) { [weak self] in self?.copy(shot) },
        ]
        if store != nil {
            rows.append(ItemAction(title: String(localized: "Copy Text in Screenshot", bundle: .floe), symbol: "text.viewfinder", shortcut: copyTextKeys(for: shot)) { [weak self] in self?.copyText(of: shot) })
        }
        rows.append(ItemAction(title: layout == .grid ? String(localized: "Show as List", bundle: .floe) : String(localized: "Show as Grid", bundle: .floe), symbol: layout == .grid ? "list.bullet" : "square.grid.2x2") { [weak self] in
            self?.toggleLayout()
        })
        return rows + [nil] + fileRows(for: shot)
    }

    /// Copy Text's key, unless the user gave it to one of a file's rows, which then keeps it.
    func copyTextKeys(for shot: Screenshot) -> KeyCombination? {
        rowKeys(for: shot).keys.values.contains(Self.copyTextKeys) ? nil : Self.copyTextKeys
    }

    func toggleLayout() {
        layout = layout.other
        perRow = 1
        host.refocus()
    }

    /// The keys on a screenshot's file rows: a file's, with the user's laid over them.
    func rowKeys(for shot: Screenshot?) -> ActionKeys {
        shot.map { alternatives.keys(for: .file(Self.file($0))) } ?? alternatives.keys(of: .file)
    }

    /// Runs one of the selected screenshot's file rows, as a button in the bottom bar does.
    func run(_ id: ActionID) {
        guard let shot = selectedScreenshot else { return }
        fileRows(for: shot).compactMap(\.self).first { $0.id == id }?.run()
    }

    private func fileRows(for shot: Screenshot) -> [ItemAction?] {
        let actionHost = ActionHost(showHUD: host.showHUD, dismiss: host.dismiss, preferredApps: preferredApps())
        return alternatives.rows(FileActions.actions(for: shot.url, host: actionHost), for: .file(Self.file(shot)))
    }

    static func file(_ shot: Screenshot) -> FileResult {
        let folder = shot.url.deletingLastPathComponent().path
        return FileResult(url: shot.url, name: shot.url.lastPathComponent, displayPath: FileResult.displayPath(of: folder, home: NSHomeDirectory()), contentType: nil, lastUsed: nil)
    }
}

// MARK: Keys

extension ScreenshotSearchModel {
    /// The panel's keys while the screenshots are on screen. Returns true when the key was consumed.
    func handleKey(_ event: NSEvent, _ flags: NSEvent.ModifierFlags) -> Bool {
        let pressed = ActionKeys.pressed(event.keyCode, flags)
        // Settings synced from two Macs can give a row the keys recorded to move. The row wins, as in the search.
        if ActionKeys.handle(pressed, keys: { rowKeys(for: selectedScreenshot) }, rows: { selectedScreenshot.map { fileRows(for: $0) } ?? [] }) {
            return true
        }
        if let move = Screenshots.move(event.keyCode, flags, keys: host.panelKeys()) {
            return moveSelection(move)
        }
        if pressed == Self.copyTextKeys {
            if let shot = selectedScreenshot, store != nil, copyTextKeys(for: shot) != nil {
                copyText(of: shot)
            }
            return true
        }
        switch event.keyCode {
        case 49 where flags.isEmpty && isBrowsing:
            return quickLook()
        case 36, 76:
            pressReturn(pressed)
        case 51 where host.openedByAlias && flags.isEmpty && query.isEmpty, 53:
            pressEscape()
        case 40 where flags == .command:
            host.showActions()
        default:
            return false
        }
        return true
    }

    /// In the list, Left and Right stay with the search field.
    private func moveSelection(_ move: Screenshots.Move) -> Bool {
        guard layout == .grid || (move != .left && move != .right) else { return false }
        let before = selection
        selection = Screenshots.moved(selection, move, count: results.count, perRow: layout == .grid ? perRow : 1)
        isBrowsing = true
        if selection != before {
            Spoken.row(selectedScreenshot?.name)
        }
        return true
    }

    private func quickLook() -> Bool {
        guard let shot = selectedScreenshot else { return false }
        environment.preview(shot.url)
        return true
    }

    private func pressReturn(_ pressed: KeyCombination) {
        guard let shot = selectedScreenshot else { return }
        if pressed == Self.copyKeys {
            copy(shot)
        } else {
            paste(shot)
        }
    }

    private func pressEscape() {
        if query.isEmpty {
            host.close()
        } else {
            query = ""
        }
    }
}
