//
//  LauncherWindow.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import Combine
import SwiftUI
import ThawUI

/// What the launcher can be asked to show or do from outside its window: the hotkeys, the menu bar icon, App Intents
/// and links.
nonisolated enum PanelRequest: Codable, Equatable, Sendable {
    case show, toggle, hide, onboarding
    case command(String, arguments: Data?, context: Data? = nil)
    case script(String)
    case builtIn(String)
    case hud(String)
    case url(URL)
}

/// The launcher's window, with onboarding and the floating note beside it, kept for as long as Floe runs so the hotkey
/// shows a window already made. Closed a while, or under memory pressure, it lets go of what it can draw again.
final class LauncherWindow: NSObject, NSWindowDelegate {
    private let model: LauncherModel
    private let settings: AppSettings
    private let openSettings: (SettingsPage?) -> Void
    private lazy var onboarding = OnboardingWindowController(settings: settings, permissions: .shared)
    private lazy var floatingNote = FloatingNoteWindowController(settings: settings) { [weak self] in self?.model.record($0) }
    private var panel: LauncherPanel?
    private var keyMonitor: Any?
    private var fieldObserver: NSObjectProtocol?
    /// Follows the modifiers held, for quick-pick keys shown only while theirs are down.
    private var modifierMonitor: Any?
    private let outsideClicks: OutsideClickWatch
    /// Puts the panel on screen and makes it key. Tests keep it off screen instead.
    private let present: @MainActor (NSPanel) -> Void
    /// Tests replace it to leave the system input source alone.
    private let inputSource: InputSourceSwitch
    private var pressureWatch: DispatchSourceMemoryPressure?
    /// Memory ran short while the launcher was on screen: it lets go of what it can once it closes.
    private var trimsWhenHidden = false
    /// How long the launcher stays closed before it lets go of what it can draw again.
    private let idleTrimDelay: Duration
    private var idleTrim: Task<Void, Never>?
    private let place: LauncherPlace
    /// Where the panel's top was when it was last shown, and the screen it was shown on.
    private var shown: (top: NSPoint, screen: NSRect)?
    private var cancellables = Set<AnyCancellable>()

    var isVisible: Bool {
        panel?.isVisible == true
    }

    init(
        model: LauncherModel,
        settings: AppSettings,
        idleTrimDelay: Duration = .seconds(300),
        outsideClicks: OutsideClickWatch = OutsideClickWatch(),
        present: @escaping @MainActor (NSPanel) -> Void = LauncherWindow.present,
        inputSource: InputSourceSwitch = InputSourceSwitch(),
        place: LauncherPlace = LauncherPlace(),
        openSettings: @escaping (SettingsPage?) -> Void
    ) {
        self.model = model
        self.settings = settings
        self.place = place
        self.idleTrimDelay = idleTrimDelay
        self.outsideClicks = outsideClicks
        self.present = present
        self.inputSource = inputSource
        self.openSettings = openSettings
    }

    func start() {
        model.panelHost = PanelHost(
            hidePanel: { [weak self] in self?.hide() },
            showPanel: { [weak self] in self?.show() },
            showHUD: { ThawHUD.show(text: $0) },
            openSettings: { [weak self] page in
                self?.hide()
                self?.openSettings(page)
            }
        )
        model.panelHost.showFloatingNote = { [weak self] in self?.floatingNote.show() }
        model.canAskAI = AskAI.availabilityCheck { AIAnswer.isAvailable(for: nil) }
        model.typing.window = 0.03
        // A shell suggestion's snapshot arrived: rows read again, so they are there without another key.
        ShellSnapshots.shared.whenChanged { [weak self] in self?.model.refresh() }
        model.panelWindowSizes(settings: settings)
            .sink { [weak self] size in self?.resize(to: size) }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.screensChanged() }
            .store(in: &cancellables)
        followSearchSettings()
        model.features.paths.environment = .live(
            folders: AppPermissions.shared.others.first { $0.key == FeaturePermissions.foldersKey },
            defaults: .standard,
            open: { NSWorkspace.shared.open($0) }
        )
        AppPermissions.shared.onPermissionTransition = { [weak self] permission, granted in
            guard permission === AppPermissions.shared.accessibility, granted || MenuBarExtras.isTrusted else { return }
            self?.model.accessibilityWasGranted()
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isKeyWindow else { return event }
            // While an input method is composing, keys belong to it.
            if (panel.firstResponder as? NSTextInputClient)?.hasMarkedText() == true {
                return event
            }
            return self.model.handlePanelKey(event, layout: self.settings.launcherLayout) ? nil : event
        }
        fieldObserver = fieldTextObserver()
        modifierMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            if let self, self.panel?.isKeyWindow == true {
                self.model.hold(event.modifierFlags)
            }
            return event
        }
        onboarding.openLauncher = { [weak self] in self?.show() }
        onboarding.importFromRaycast = { [weak self] in self?.openSettings(.raycastImport) }
        Confirm.inPanel = { [weak self] in self?.model.ask($0) }
        IntentHandler.current = .serving(model) { [weak self] in self?.perform($0) }
        OAuthBroker.shared.say { ThawHUD.show(text: $0) }
        watchMemoryPressure()
    }

    /// Spotlight's recency and the exchange rates are the search's, and follow their switches.
    private func followSearchSettings() {
        model.followClipboardRole().store(in: &cancellables)
        settings.keepsFileIndexChanges
            .sink { RecentFileUse.shared.follow($0) }
            .store(in: &cancellables)
        settings.$fetchesExchangeRates.removeDuplicates()
            .sink { ExchangeRateUpdater.shared.set(on: $0) }
            .store(in: &cancellables)
    }

    func perform(_ request: PanelRequest) {
        switch request {
        case .show: show()
        case .toggle: toggle()
        case .hide: hide()
        case .onboarding: finishLaunching()
        case let .hud(text): ThawHUD.show(text: text)
        case let .url(url): IncomingURLRouter.shared.route(url)
        case .builtIn, .command, .script: run(request)
        }
    }

    /// A built-in, a command or a script, once the catalog that has it is loaded.
    private func run(_ request: PanelRequest) {
        switch request {
        case let .builtIn(key):
            if let item = LauncherModel.hotkeyItems.first(where: { $0.settingsKey == key }) {
                model.runFromHotkey(item)
            }
        case let .command(id, data, context):
            Task { [model] in
                await model.catalog.waitForCommands()
                guard let command = model.commands.first(where: { $0.id == id }) else { return }
                model.runner.run(command, arguments: CommandLauncher.object(data), context: CommandLauncher.object(context))
            }
        case let .script(id):
            Task { [model] in
                await model.catalog.waitForScripts()
                if let script = model.catalog.allScripts.first(where: { $0.id == id }) {
                    model.features.scripts.runFromHotkey(script)
                }
            }
        default: break
        }
    }

    func toggle() {
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    /// Made on the first show, and again after memory pressure let it go; the benchmark draws it offscreen.
    func show() {
        idleTrim?.cancel()
        idleTrim = nil
        if panel == nil {
            panel = makePanel()
        }
        guard let panel, !panel.isVisible || !panel.isKeyWindow else { return }
        keepPlace()
        let screen = LauncherScreen.screen(chosen: settings.launcherScreen)?.visibleFrame
        if let screen {
            panel.setFrameOrigin(model.panelState.origin(in: screen, panelSize: panel.frame.size, moved: place.moved))
        }
        model.panelWillShow(held: NSEvent.modifierFlags)
        if ProcessInfo.processInfo.environment["FLOE_RESIDENT_BENCH"] != nil {
            panel.setFrameOrigin(NSPoint(x: -4000, y: -4000))
            panel.orderFrontRegardless()
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
        } else {
            present(panel)
            if settings.switchesToASCIIInput {
                inputSource.switchToASCII()
            }
            outsideClicks.start { [weak self] in self?.clickedOutside() }
        }
        shown = screen.map { (panel.topMiddle, $0) }
        model.focusToken += 1
        model.panelDidShow()
    }

    private static func present(_ panel: NSPanel) {
        panel.makeKeyAndOrderFront(nil)
        // Drawn and sent to the screen now, before the reloads in show take their turn on the main thread.
        panel.displayIfNeeded()
        CATransaction.flush()
    }

    func hide() {
        outsideClicks.stop()
        guard let panel, panel.isVisible else { return }
        // Before the panel goes, while the keyboard is still Floe's to change.
        inputSource.restore()
        keepPlace()
        panel.orderOut(nil)
        model.panelDidHide()
        if trimsWhenHidden {
            trim()
        }
        scheduleIdleTrim()
    }

    /// Trims once the launcher has stayed closed for the delay. A show before then calls it off.
    func scheduleIdleTrim() {
        idleTrim?.cancel()
        idleTrim = Task { [weak self, delay = idleTrimDelay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.trim()
        }
    }

    /// A click in another app closes the launcher, as losing focus does, unless a file or app chooser is open.
    func clickedOutside() {
        guard !ModalGuard.isActive else { return }
        hide()
    }

    /// Back from a modal window such as an extension's file chooser, the modifier keys are read again: one let go
    /// while the other window had the keys never reached the panel, and would keep While Held's hints on screen.
    func windowDidBecomeKey(_: Notification) {
        model.hold(NSEvent.modifierFlags)
    }

    /// Defers dismissal so AppKit can finish transferring focus to any modal surface.
    func windowDidResignKey(_: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !ModalGuard.isActive, self.panel?.isKeyWindow == false else { return }
            self.hide()
        }
    }

    // MARK: Memory

    /// Each warning from macOS trims once, now or when the launcher next closes, without the idle wait.
    /// Nothing stays switched: once memory is back, the launcher keeps what it makes as before.
    private func watchMemoryPressure() {
        let watch = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        watch.setEventHandler { [weak self, weak watch] in
            guard let self, let event = watch?.data else { return }
            guard event.contains(.warning) || event.contains(.critical) else {
                trimsWhenHidden = false
                return
            }
            if isVisible {
                trimsWhenHidden = true
            } else {
                trim()
            }
        }
        watch.resume()
        pressureWatch = watch
    }

    /// Lets go of the window's drawing, the icons, the results and the emoji table, all of which are made again when needed.
    func trim() {
        trimsWhenHidden = false
        guard !isVisible else { return }
        guard !ModalGuard.isActive, model.runner.session == nil, model.setup == nil else {
            // Tried again later, or a command or dialog open now would keep the window until the next close.
            scheduleIdleTrim()
            return
        }
        panel?.contentView = nil
        panel = nil
        model.reset()
        IconThumbnailCache.shared.removeAll()
        EmojiCatalog.release()
        URLCache.shared.removeAllCachedResponses()
        // The allocator keeps freed pages for later; this hands them back to macOS.
        malloc_zone_pressure_relief(nil, 0)
    }
}

// MARK: Quitting

extension LauncherWindow {
    /// Saves what the notes views hold, then calls back: Floe waits for it before it quits.
    func finish(then done: @escaping () -> Void) {
        // A launcher still open as Floe quits was never closed, so where it was dragged is kept here.
        keepPlace()
        if settings.hasUnsavedChanges {
            settings.save()
        }
        let deskSave = model.noteDeskSave
        // A notes app that never answers must not keep Floe from quitting: the desk's save gets five seconds,
        // then the floating note saves with five of its own.
        waitAtMost(.seconds(5), for: { _ = await deskSave?.value }, then: { [floatingNote] in floatingNote.finish(then: done) })
    }
}

extension LauncherWindow {
    /// Whether macOS opened the app as a login item (`kAEOpenApplication` with `keyAELaunchedAsLogInItem`).
    /// Must be read synchronously during `applicationDidFinishLaunching`, while the launch Apple Event is current.
    static func wasLaunchedAsLoginItem(event: NSAppleEventDescriptor? = NSAppleEventManager.shared().currentAppleEvent) -> Bool {
        guard let event, event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }

    /// Runs onboarding if needed, then shows the launcher unless the app opened at login.
    func finishLaunching(asLoginItem: Bool = false) {
        Task {
            await completeLaunch(asLoginItem: asLoginItem) {
                // Until macOS answers, granted notifications read as unanswered and would bring the access step back.
                await TimerAlerts.readStatus()
                return onboarding.showIfNeeded()
            }
        }
    }

    /// Shows the launcher after launch checks finish, unless onboarding opened or macOS opened the app at login.
    func completeLaunch(asLoginItem: Bool, showOnboarding: () async -> Bool) async {
        let showedOnboarding = await showOnboarding()
        if !showedOnboarding, !asLoginItem {
            show()
        }
    }

    private func makePanel() -> LauncherPanel {
        let panel = LauncherPanel(size: model.panelState.windowSize(in: settings.launcherLayout))
        panel.delegate = self
        // Dragged by any part of it that takes no click of its own.
        panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(rootView: LauncherView(model: model).openingLinksInTheChosenBrowser().heldToTextSize().thawTheme(.floe))
        return panel
    }

    /// A launcher dragged since it was shown opens that far from its usual place from now on, on any screen.
    private func keepPlace() {
        guard let panel, panel.isVisible, let shown else { return }
        let top = panel.topMiddle
        // Growing and shrinking keep the top where it is, so only a drag moves it.
        guard abs(top.x - shown.top.x) >= 1 || abs(top.y - shown.top.y) >= 1 else { return }
        place.moved = model.panelState.moved(toTop: top, in: panel.screen?.visibleFrame ?? shown.screen)
    }

    /// macOS moves the panel itself when the screens change. That is no drag, so nothing is kept from that showing.
    func screensChanged() {
        shown = nil
    }

    /// Grown past the foot of the screen after a drag as a search bar alone, the panel moves up until the rows fit.
    func resize(to size: NSSize) {
        guard let panel else { return }
        panel.resizeKeepingTop(to: size)
        guard panel.isVisible, let screen = panel.screen?.visibleFrame else { return }
        let lift = LauncherPanelState.lift(for: panel.frame, in: screen)
        if lift > 0 {
            panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: panel.frame.minY + lift))
        }
    }

    /// Follows the text of the panel's fields, for the search to answer what an input method is composing.
    private func fieldTextObserver() -> NSObjectProtocol {
        NotificationCenter.default.addMainObserver(forName: NSControl.textDidChangeNotification, object: nil) { [weak self] in
            // The field marks what is composed only after it tells of the change, so it is read a turn later.
            Task { @MainActor in self?.followField() }
        }
    }

    private func followField() {
        guard let panel, panel.isKeyWindow, let editor = panel.firstResponder as? NSTextView else { return }
        model.fieldChanged(to: editor.string, marked: editor.hasMarkedText() ? editor.markedRange() : nil)
    }
}
