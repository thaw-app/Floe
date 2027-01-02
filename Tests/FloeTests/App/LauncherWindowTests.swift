//
//  LauncherWindowTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing

@MainActor struct LauncherWindowTests {
    private func launcher(
        idleTrimDelay: Duration = .seconds(300),
        outsideClicks: OutsideClickWatch = OutsideClickWatch(),
        inputSource: InputSourceSwitch = InputSourceSwitch(system: .init(current: { nil }, ascii: { nil }, select: { _ in })),
        place: LauncherPlace = LauncherPlace(defaults: MemoryDefaults()),
        present: @escaping @MainActor (NSPanel) -> Void = { panel in
            panel.setFrameOrigin(NSPoint(x: -4000, y: -4000))
            panel.orderFrontRegardless()
        }
    ) -> (LauncherWindow, LauncherModel) {
        let settings = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []), scopes: [], sources: [])
        _ = NSApplication.shared
        let window = LauncherWindow(
            model: model, settings: settings, idleTrimDelay: idleTrimDelay, outsideClicks: outsideClicks,
            present: present, inputSource: inputSource, place: place
        ) { _ in }
        return (window, model)
    }

    @Test func aClickInAnotherAppClosesTheLauncher() {
        let monitors = MonitorStub()
        let watch = monitors.watch()
        let (launcher, _) = launcher(outsideClicks: watch)
        launcher.show()
        #expect(launcher.isVisible)
        #expect(watch.isWatching, "showing the launcher watches other apps' clicks")
        monitors.click()
        #expect(!launcher.isVisible)
        #expect(!watch.isWatching, "a closed launcher watches nothing")
    }

    @Test func aClickWhileAChooserIsOpenLeavesTheLauncherOpen() {
        let monitors = MonitorStub()
        let watch = monitors.watch()
        let (launcher, _) = launcher(outsideClicks: watch)
        launcher.show()
        ModalGuard.run { monitors.click() }
        #expect(launcher.isVisible, "a click in a file or app chooser is not a click away from the launcher")
        #expect(watch.isWatching)
        launcher.hide()
        #expect(!watch.isWatching)
    }

    @Test func aLauncherLeftClosedTrimsItselfOnceTheDelayHasPassed() async throws {
        let (launcher, model) = launcher(idleTrimDelay: .milliseconds(50))
        model.query = "half typed"
        launcher.scheduleIdleTrim()
        #expect(model.query == "half typed", "nothing goes before the delay")
        for _ in 0 ..< 100 where !model.query.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.query.isEmpty)
    }

    @Test func aTrimWhileClosedLetsGoOfTheSearchToo() {
        let (launcher, model) = launcher()
        model.query = "half typed"
        #expect(!launcher.isVisible)
        launcher.trim()
        #expect(model.query.isEmpty, "the next show starts from the root search, as a new window would")
    }

    @Test func aTrimLeavesACommandThatIsAskingForItsSetupAlone() {
        let (launcher, model) = launcher()
        model.query = "half typed"
        model.setup = SetupRequest(command: Fixture.command("planets"), kind: .arguments, fields: [])
        launcher.trim()
        #expect(model.query == "half typed", "a form being filled in is not taken away")
        #expect(model.setup != nil)
    }

    @Test func aTrimThatHadToWaitIsTriedAgain() async throws {
        let (launcher, model) = launcher(idleTrimDelay: .milliseconds(50))
        model.query = "half typed"
        model.setup = SetupRequest(command: Fixture.command("planets"), kind: .arguments, fields: [])
        launcher.trim()
        #expect(model.query == "half typed")
        model.setup = nil
        for _ in 0 ..< 100 where !model.query.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.query.isEmpty, "once the form is gone, the next try lets go")
    }

    /// ⌘ let go while a modal window such as a file chooser had the keys never reached the panel. Becoming key again,
    /// the panel reads what is held, so While Held's hints go.
    @Test func becomingKeyAgainReadsTheModifiersStillHeld() {
        let (launcher, model) = launcher()
        model.settings.quickPickHints = .whileHeld
        model.heldModifiers = .command
        launcher.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification))
        #expect(model.heldModifiers == NSEvent.modifierFlags.intersection([.command, .shift, .option, .control]))
    }

    /// A screen of the tests' own: the real one's Dock and menu bar come and go while they run.
    private static let screen = NSRect(x: 0, y: 0, width: 1600, height: 1000)

    /// Shown where it is placed, and see-through so nothing is drawn on the screen the tests run on.
    @Test func aDraggedLauncherOpensWhereItWasLeftUntilItIsDraggedBack() throws {
        final class Seen {
            var panel: NSPanel?
        }
        let seen = Seen()
        let place = LauncherPlace(defaults: MemoryDefaults(), opening: { _ in Self.screen }, holding: { _ in Self.screen })
        let (launcher, _) = launcher(place: place) { panel in
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            seen.panel = panel
        }
        launcher.show()
        let panel = try #require(seen.panel)
        #expect(panel.isMovableByWindowBackground)
        let usual = panel.frame.origin
        launcher.hide()
        #expect(place.moved == .zero, "a launcher nobody dragged is not said to be moved")

        launcher.show()
        panel.setFrameOrigin(NSPoint(x: usual.x + 20, y: usual.y - 40))
        launcher.hide()
        launcher.show()
        #expect(abs(panel.frame.minX - usual.x - 20) < 1 && abs(panel.frame.minY - usual.y + 40) < 1, "it opens where it was left")

        panel.setFrameOrigin(NSPoint(x: usual.x + 6, y: usual.y - 4))
        launcher.hide()
        #expect(place.moved == .zero)
        launcher.show()
        #expect(panel.frame.origin == usual, "left near its usual place, it opens there again")
        launcher.hide()
    }

    @Test func whatMovesTheLauncherIsKeptOnlyWhenItIsADrag() throws {
        final class Seen {
            var panel: NSPanel?
        }
        let seen = Seen()
        let place = LauncherPlace(defaults: MemoryDefaults(), opening: { _ in Self.screen }, holding: { _ in Self.screen })
        let (launcher, _) = launcher(place: place) { panel in
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            seen.panel = panel
        }
        launcher.show()
        let panel = try #require(seen.panel)
        let usual = panel.frame.origin
        panel.setFrameOrigin(NSPoint(x: usual.x + 20, y: usual.y - 40))
        launcher.screensChanged()
        launcher.hide()
        #expect(place.moved == .zero, "macOS moved it when the screens changed")

        launcher.show()
        #expect(panel.frame.origin == usual)
        panel.setFrameOrigin(NSPoint(x: usual.x + 20, y: usual.y - 40))
        launcher.finish {}
        #expect(place.moved != .zero, "a launcher open as Floe quits was dragged all the same")
        launcher.hide()
    }

    @Test func aLauncherThatGrowsPastTheFootOfTheScreenMovesUp() throws {
        final class Seen {
            var panel: NSPanel?
        }
        let seen = Seen()
        let place = LauncherPlace(defaults: MemoryDefaults(), opening: { _ in Self.screen }, holding: { _ in Self.screen })
        let (launcher, _) = launcher(place: place) { panel in
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            seen.panel = panel
        }
        launcher.show()
        let panel = try #require(seen.panel)
        let screen = Self.screen
        let full = panel.frame.size
        launcher.resize(to: NSSize(width: full.width, height: 147))
        panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: screen.minY))
        launcher.resize(to: full)
        #expect(panel.frame.minY == screen.minY - LauncherView.margin, "the glass stands on the foot of the screen")
        #expect(panel.frame.size == full)
        launcher.hide()
    }

    @Test func theLauncherTypesInASCIIWhileOpenOnlyWhenEnabled() {
        let sources = InputSourcesStub(current: "kana")
        let (launcher, model) = launcher(inputSource: InputSourceSwitch(system: sources.system))
        #expect(!model.settings.switchesToASCIIInput)
        launcher.show()
        #expect(sources.current == "kana", "off by default so users who type in an IME keep it")
        launcher.hide()

        model.settings.switchesToASCIIInput = true
        launcher.show()
        #expect(sources.current == "abc")
        launcher.hide()
        #expect(sources.current == "kana")
    }

    private func launchEvent(_ id: AEEventID, property: OSType? = nil) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor.appleEvent(
            withEventClass: AEEventClass(kCoreEventClass),
            eventID: id,
            targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        if let property {
            event.setParam(NSAppleEventDescriptor(enumCode: property), forKeyword: AEKeyword(keyAEPropData))
        }
        return event
    }

    @Test func aLoginItemLaunchEventIsDetected() {
        #expect(!LauncherWindow.wasLaunchedAsLoginItem(event: nil))
        #expect(!LauncherWindow.wasLaunchedAsLoginItem(event: launchEvent(AEEventID(kAEOpenApplication))))
        #expect(!LauncherWindow.wasLaunchedAsLoginItem(event: launchEvent(AEEventID(kAEOpenApplication), property: OSType(keyAELaunchedAsServiceItem))))
        #expect(!LauncherWindow.wasLaunchedAsLoginItem(event: launchEvent(AEEventID(kAEGetURL), property: OSType(keyAELaunchedAsLogInItem))))
        #expect(LauncherWindow.wasLaunchedAsLoginItem(event: launchEvent(AEEventID(kAEOpenApplication), property: OSType(keyAELaunchedAsLogInItem))))
    }

    @Test func launchingAsALoginItemKeepsTheLauncherHidden() async {
        let (loginLauncher, _) = launcher()
        await loginLauncher.completeLaunch(asLoginItem: true) { false }
        #expect(!loginLauncher.isVisible, "opening at login keeps the search panel hidden")

        let (onboardingLauncher, _) = launcher()
        await onboardingLauncher.completeLaunch(asLoginItem: false) { true }
        #expect(!onboardingLauncher.isVisible, "showing onboarding leaves the search panel hidden")

        let (manualLauncher, _) = launcher()
        await manualLauncher.completeLaunch(asLoginItem: false) { false }
        #expect(manualLauncher.isVisible, "opening the app directly still shows the search panel")
        manualLauncher.hide()
    }
}
