//
//  SettingsMode.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import Combine
import CryptoKit
import FloeSync

/// `Floe --settings`: the settings window in a process of its own, which ends when the window closes.
/// It is the same executable, so the defaults, the Keychain items and the permissions are the app's own.
enum SettingsMode {
    static func run(_ options: DebugOptions) -> Never {
        let app = NSApplication.shared
        let delegate = SettingsAppDelegate(page: options.settingsPage)
        app.delegate = delegate
        // The AI section names the tool found on the login shell's PATH.
        Task { await LoginEnvironment.load() }
        withExtendedLifetime(delegate) { app.run() }
        exit(0)
    }
}

/// When the settings process may end: its window is closed and nothing it started is still going.
enum SettingsExit {
    static func isDue(windowOpen: Bool, otherWindowOpen: Bool, installing: Bool) -> Bool {
        !windowOpen && !otherWindowOpen && !installing
    }

    /// How long a quit waits for the launcher to end this process, so a launcher that never answers cannot keep it open.
    static let quitWait: TimeInterval = 2

    /// A launcher told to quit ends this process as it goes. Leaving before it does can lose the message.
    static func quitReply(launcherTold: Bool) -> NSApplication.TerminateReply {
        launcherTold ? .terminateLater : .terminateNow
    }
}

final class SettingsAppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings.shared
    private let catalog = CatalogStore()
    private lazy var onboarding = OnboardingWindowController(settings: settings, permissions: .shared)
    private lazy var stores = SettingsStores.live { [weak self] in self?.onboarding.showIfNeeded(replayRequested: true) }
    private lazy var window = SettingsWindowController(catalog: catalog, stores: stores)
    private let launcherPid = getppid()
    /// The launcher writes the key to standard input as it starts this process.
    private let linkKey = LinkKey.fromStandardInput()
    private lazy var link = ProcessLink(role: .settings, gate: LinkGate(ownPid: getpid(), key: { [linkKey] in linkKey }, peerPid: { [launcherPid] in launcherPid }))
    private let startPage: SettingsPage?
    /// When the launch scanned everything, so the activation that follows it at once does not scan again. An
    /// activation that comes later, because the first was refused, scans as any other.
    private var launchScan: ContinuousClock.Instant? = .now
    private var appWatcher: AppFolderWatcher?
    private var launcherWatch: DispatchSourceProcess?
    private var terminationWatch: DispatchSourceSignal?
    private var cancellables = Set<AnyCancellable>()

    init(page: SettingsPage?) {
        startPage = page
    }

    func applicationDidFinishLaunching(_: Notification) {
        // A regular app while its window is open: a Dock icon, and a menu bar with the Edit menu.
        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = MainMenu.make(target: self, about: #selector(openAbout), settings: #selector(openSettings))
        endWithLauncher()
        connect()
        catalog.reloadAll()
        appWatcher = AppFolderWatcher(
            roots: { [weak self] in AppEntry.roots(including: self?.settings.appSearchFolders ?? []) },
            onChange: { [weak self] in self?.catalog.reloadApps() }
        )
        window.onClose = { [weak self] in self?.endIfDue() }
        window.show(page: startPage)
        link.send(.ready)
        // FLOE_SETTINGS_CLOSE_AFTER=<seconds> closes the window by itself, to check that the process ends with it.
        if let delay = ProcessInfo.processInfo.environment["FLOE_SETTINGS_CLOSE_AFTER"].flatMap(Double.init) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.window.close() }
        }
    }

    /// Everything that crosses to the launcher, and everything taken from it.
    private func connect() {
        let link = link
        ProcessLink.current = link
        link.handler = { [weak self] in self?.handle($0) }
        link.start()

        SharedStores.announceSaves(settings: settings, send: link.send)
        settings.$isRecordingHotkey.removeDuplicates().dropFirst()
            .sink { link.send(.recording($0)) }
            .store(in: &cancellables)
        settings.$includeRaycastExtensions.removeDuplicates().dropFirst()
            // After the publisher's willSet, so the scan reads the new value.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.catalog.reloadCommands() }
            .store(in: &cancellables)
        settings.$appSearchFolders.removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.appWatcher?.refresh()
                self?.catalog.reloadApps()
            }
            .store(in: &cancellables)
        window.selection.$page.removeDuplicates().dropFirst()
            .sink { link.send(LinkMessage(.pageChanged, $0.id)) }
            .store(in: &cancellables)

        // No updater here: Sparkle runs in the launcher, which is asked instead.
        stores.updates.sendToLauncher = { [launcherPid] request in
            if request == .check, let launcher = NSRunningApplication(processIdentifier: launcherPid) {
                // Sparkle's window belongs to the launcher, which may only come forward if this app lets it.
                NSApp.yieldActivation(to: launcher)
            }
            link.send(LinkMessage(.updates, request.text))
        }
        stores.extensions.onInstalled = { [weak self] in
            self?.catalog.reloadCommands()
            link.send(.rescan(.commands))
        }
        // Settings stays open through Update All, which has no extension busy between two updates.
        stores.extensions.$busy.map { _ in () }.merge(with: stores.extensions.$isUpdatingAll.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.endIfDue() }
            .store(in: &cancellables)
        onboarding.onClose = { [weak self] in self?.endIfDue() }
        onboarding.importFromRaycast = { [weak self] in self?.window.show(page: .raycastImport) }
        ReadingWindow.onClose = { [weak self] in self?.endIfDue() }
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:_:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    private func handle(_ message: LinkMessage) {
        switch message.kind {
        case .settingsChanged:
            settings.reload()
        case .storeChanged:
            SharedStores.reload(message.store)
        case .showPage:
            window.show(page: SettingsPage(id: message.payload))
        case .updatesState:
            if let state = UpdatesState(text: message.payload) {
                stores.updates.show(state)
            }
        case .thawStatus:
            if let status = ThawAppearanceFollower.Status(rawValue: message.payload) {
                stores.appearance.mirror(status)
            }
        case .fileIndexState:
            stores.fileIndex.state = FileIndexService.State(text: message.payload)
        case .syncState:
            stores.sync.status = SyncStatus(text: message.payload) ?? SyncStatus()
        default:
            break
        }
    }

    /// The launcher ends this process when it quits. If the launcher dies instead, this notices.
    private func endWithLauncher() {
        let watch = DispatchSource.makeProcessSource(identifier: launcherPid, eventMask: .exit, queue: .main)
        watch.setEventHandler { [weak self] in self?.end() }
        watch.resume()
        launcherWatch = watch
        // SIGTERM is how the launcher ends it: taken here so an edit made a moment ago is still saved.
        // An empty handler and not SIG_IGN, which the tools the Extension Store runs would inherit.
        signal(SIGTERM) { _ in
            // The signal source below acts on it.
        }
        let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termination.setEventHandler { [weak self] in self?.end() }
        termination.resume()
        terminationWatch = termination
    }

    /// Ends the process once the window is closed, unless a window opened from it (the welcome,
    /// the release notes, the acknowledgements) is still up or an install it started is still going.
    private func endIfDue() {
        let otherWindowOpen = onboarding.isOpen || ReadingWindow.isAnyOpen
        let installing = !stores.extensions.busy.isEmpty || stores.extensions.isUpdatingAll
        if SettingsExit.isDue(windowOpen: window.isOpen, otherWindowOpen: otherWindowOpen, installing: installing) {
            end()
        }
    }

    private func end() -> Never {
        // The debounced save may still be waiting.
        if settings.hasUnsavedChanges {
            settings.save()
        }
        exit(0)
    }

    @objc private func openAbout() {
        window.show(page: .about)
    }

    @objc private func openSettings() {
        window.show()
    }

    /// A click on the Dock icon brings the window back, also while only an install keeps the process alive.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        window.show()
        return false
    }

    /// Scripts and extensions are added in Finder too, so coming back to Settings looks again.
    func applicationDidBecomeActive(_: Notification) {
        let sinceLaunchScan = launchScan.map { $0.duration(to: .now) }
        launchScan = nil
        if let sinceLaunchScan, sinceLaunchScan < .seconds(2) {
            return
        }
        catalog.reloadCommands()
        catalog.reloadScripts()
    }

    /// Quit in this process quits Floe, as it did when Settings was one of the launcher's windows.
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        link.send(.quit)
        // Without the key nothing was sent, as when this process was started from a terminal.
        let reply = SettingsExit.quitReply(launcherTold: linkKey != nil)
        if reply == .terminateLater {
            DispatchQueue.main.asyncAfter(deadline: .now() + SettingsExit.quitWait) { NSApp.reply(toApplicationShouldTerminate: true) }
        }
        return reply
    }

    func applicationWillTerminate(_: Notification) {
        if settings.hasUnsavedChanges {
            settings.save()
        }
    }

    /// The launcher handles `floe://` links. If the system hands Thaw's answer to this process, it is passed on.
    @objc private func handleGetURLEvent(_ event: NSAppleEventDescriptor?, _: NSAppleEventDescriptor?) {
        guard let text = event?.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: text),
              url.scheme?.lowercased() == "floe", url.host?.lowercased() == ThawAppearanceFollower.callbackHost
        else { return }
        link.send(LinkMessage(.forwardURL, text))
    }
}

extension SettingsStores {
    /// The stores of this process, with the way to open the welcome window again.
    static func live(showWelcome: @escaping () -> Void = { /* no welcome window */ }) -> SettingsStores {
        SettingsStores(
            settings: .shared,
            usage: .shared,
            receipts: .shared,
            calculations: .shared,
            quicklinks: .shared,
            snippets: .shared,
            extensions: .shared,
            extensionAccess: .shared,
            permissions: .shared,
            fileIndex: .shared,
            sync: .shared,
            appearance: .shared,
            updates: .shared,
            showWelcome: showWelcome
        )
    }
}
