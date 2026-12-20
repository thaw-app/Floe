//
//  ExtensionRunnerTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing

/// The runner on its own, with a host that records what it was asked: no launcher and no Bun process.
@MainActor
struct ExtensionRunnerTests {
    private final class Asked {
        var calls: [String] = []
    }

    private let asked = Asked()

    private func runner(panelShown: Bool = false) -> ExtensionRunner {
        let runner = ExtensionRunner()
        let asked = asked
        runner.host = ExtensionRunner.Host(
            showPanel: { asked.calls.append("show") },
            hidePanel: { asked.calls.append("hide") },
            popToRootOnHide: { asked.calls.append("pop to root \($0.rawValue)") },
            showHUD: { asked.calls.append("hud \($0)") },
            refocus: { asked.calls.append("refocus") },
            isPanelShown: { panelShown },
            beginSetup: { asked.calls.append("setup \($0.kind)") },
            toggleMenuBar: { asked.calls.append("menu bar \($0.name)") },
            open: { target, application in asked.calls.append("open \(target) \(application ?? "-")") },
            showPreferences: { message, _ in asked.calls.append("preferences \(message["type"] as? String ?? "")") }
        )
        return runner
    }

    private func command(mode: String = "view", arguments: [FieldSpec] = [], preferences: [FieldSpec] = []) -> ExtensionCommand {
        ExtensionCommand(
            extensionDir: URL(fileURLWithPath: "/tmp/floe-runner-tests"), extensionName: "floe-runner-tests",
            extensionTitle: "Tests", source: .local, name: "greet", title: "Greet",
            mode: mode, interval: nil, icon: nil, arguments: arguments, extensionPreferences: [], commandPreferences: preferences
        )
    }

    /// A toast from the host, as the session receives it: it keeps the toast, then hands the message on.
    private func toast(_ session: ExtensionSession, style: String = "success", title: String = "Done", hidden: Bool = false) {
        var kept = KeptRender()
        let line = Data(#"{"type":"toast","id":1,"style":"\#(style)","title":"\#(title)","hidden":\#(hidden)}"#.utf8)
        if let message = DecodedHostMessage.decode(line, kept: &kept) {
            session.apply(message)
        }
    }

    /// A pasteboard of the test's own, so the user's clipboard is never written.
    private func withPasteboard(_ body: (NSPasteboard) throws -> Void) rethrows {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try body(pasteboard)
    }

    /// A runner whose sessions start no host, handed out as they are made: the test plays the host.
    private func reloadingRunner(panelShown: Bool = false) -> (ExtensionRunner, () -> [ExtensionSession]) {
        let runner = runner(panelShown: panelShown)
        var started: [ExtensionSession] = []
        runner.startsHost = { started.append($0) }
        runner.run(command())
        return (runner, { started })
    }

    private func render(_ session: ExtensionSession) {
        var kept = KeptRender()
        let line = Data(#"{"type":"render","sequence":1,"tree":{"id":1,"type":"List","props":{},"handlers":[],"children":[]}}"#.utf8)
        if let message = DecodedHostMessage.decode(line, kept: &kept) {
            session.apply(message)
        }
    }

    @Test func aPasteHidesThePanelThenPressesCommandVAndTheArrows() async throws {
        let runner = runner()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        var pressed: [Int] = []
        runner.pasteboard = pasteboard
        runner.canPressKeys = { true }
        runner.pressPaste = { pressed.append($0) }
        runner.paste(text: "Hi there", cursorBack: 5)
        #expect(pasteboard.string(forType: .string) == "Hi there")
        #expect(asked.calls == ["hide"])
        for _ in 0 ..< 100 where pressed.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(pressed == [5], "after the panel is gone, so the keys reach the app behind it")
    }

    @Test func withoutAccessibilityAPasteIsLeftOnTheClipboard() {
        let runner = runner()
        withPasteboard { pasteboard in
            var pressed: [Int] = []
            runner.pasteboard = pasteboard
            runner.canPressKeys = { false }
            runner.pressPaste = { pressed.append($0) }
            runner.paste(text: "Hi", cursorBack: 1)
            #expect(pasteboard.string(forType: .string) == "Hi")
            #expect(asked.calls == ["hud Copied. Press ⌘V to paste.", "hide"])
            #expect(pressed.isEmpty)
        }
    }

    @Test func aSavedChangeTakesOverOnceItShowsSomething() throws {
        let (runner, started) = reloadingRunner()
        let first = try #require(runner.session)
        render(first)
        runner.reload(first, changed: ["src/index.tsx"])
        #expect(started().count == 2)
        #expect(runner.session === first, "the view on screen stays while the change starts")
        render(started()[1])
        #expect(runner.session === started()[1])
    }

    @Test func quittingStopsAChangeThatIsStillStarting() throws {
        let (runner, started) = reloadingRunner()
        let first = try #require(runner.session)
        render(first)
        runner.reload(first, changed: ["src/index.tsx"])
        runner.stopAll()
        #expect(started()[1].isStopping)
    }

    @Test func aSavedChangeThatFailsLeavesTheLastViewUpAndSaysWhy() throws {
        let (runner, started) = reloadingRunner()
        let first = try #require(runner.session)
        render(first)
        runner.reload(first, changed: ["src/index.tsx"])
        started()[1].failure = SessionFailure(kind: .error, message: "Expected \";\" but found \"}\"", details: "")
        #expect(runner.session === first)
        #expect(first.toast?.title == "The change didn't load")
        #expect(first.toast?.message == "Expected \";\" but found \"}\"")
        render(started()[1])
        #expect(runner.session === first, "the failed change is gone")
    }

    @Test func aViewThatFailedGivesWayToTheNextFailure() throws {
        let (runner, started) = reloadingRunner()
        let first = try #require(runner.session)
        first.failure = SessionFailure(kind: .error, message: "first", details: "")
        runner.reload(first, changed: ["src/index.tsx"])
        started()[1].failure = SessionFailure(kind: .error, message: "second", details: "")
        #expect(runner.session === started()[1])
    }

    @Test func aMenuBarCommandIsPutInTheMenuBarInsteadOfRun() {
        let runner = runner()
        runner.run(command(mode: "menu-bar"))
        #expect(asked.calls == ["menu bar greet"])
        #expect(runner.session == nil)
    }

    @Test func aCommandThatTakesArgumentsAsksForThemFirst() throws {
        let runner = runner()
        let name = try JSONDecoder().decode(FieldSpec.self, from: Data(#"{"name":"name","type":"text","required":true}"#.utf8))
        runner.run(command(arguments: [name]))
        #expect(asked.calls == ["setup arguments"])
        #expect(runner.session == nil)
    }

    @Test func whatABackgroundRunAsksForIsSaidOrOpenedAndNeverShowsThePanel() {
        let runner = runner()
        runner.handleBackgroundMessage(["type": "hud", "title": "Done"])
        runner.handleBackgroundMessage(["type": "open", "target": "https://example.com", "application": "Safari"])
        runner.handleBackgroundMessage(["type": "unknown"])
        #expect(asked.calls == ["hud Done", "open https://example.com Safari"])
    }

    @Test func aSessionThatIsNotTheOpenOneEndsWithoutTakingTheKeysBack() {
        let runner = runner()
        let other = ExtensionSession(command: command())
        runner.end(other)
        runner.endOpenCommand()
        #expect(asked.calls.isEmpty)
    }

    @Test func aCommandMissingARequiredPreferenceAsksForItFirst() throws {
        let runner = runner()
        let token = try JSONDecoder().decode(FieldSpec.self, from: Data(#"{"name":"floeRunnerTestsToken","type":"textfield","required":true}"#.utf8))
        runner.run(command(preferences: [token]))
        #expect(asked.calls == ["setup preferences"])
        #expect(runner.session == nil)
    }

    @Test func withNoOpenCommandRetryingOrCopyingTheFailureDoesNothing() {
        let runner = runner()
        runner.retry()
        runner.copyFailure()
        #expect(asked.calls.isEmpty)
    }

    @Test func aCommandThatIsNotTheOpenOneExitsWithoutHidingThePanelAndSaysWhenItCrashes() {
        let runner = runner()
        runner.handle(["type": "exit"], from: ExtensionSession(command: command(mode: "no-view")))
        runner.handle(["type": "exit"], from: ExtensionSession(command: command()))
        runner.handle(["type": "crashed"], from: ExtensionSession(command: command(mode: "no-view")))
        #expect(asked.calls == ["hud Greet failed"], "one launched in the background by another leaves the panel to the command on screen")
    }

    @Test func anOpenNoViewCommandThatThrowsSaysItFailed() throws {
        let runner = runner()
        runner.startsHost = { _ in /* the test plays the host */ }
        runner.run(command(mode: "no-view"))
        let session = try #require(runner.session)
        var kept = KeptRender()
        let line = Data(#"{"type":"error","message":"boom","fatal":true}"#.utf8)
        let message = try #require(DecodedHostMessage.decode(line, kept: &kept))
        session.apply(message)
        session.processEnded(status: 1, wasSignalled: false)
        #expect(asked.calls.contains("hud Greet failed"))
        #expect(runner.session == nil)
    }

    // MARK: A no-view command that leaves the panel

    /// A runner whose open command is a no-view one, with no host started.
    private func noViewRunner() throws -> (ExtensionRunner, ExtensionSession) {
        let runner = runner()
        runner.startsHost = { _ in /* the test plays the host */ }
        runner.run(command(mode: "no-view"))
        return try (runner, #require(runner.session))
    }

    @Test func endingTheOpenNoViewCommandLeavesItRunning() throws {
        let (runner, session) = try noViewRunner()
        runner.endOpenCommand()
        #expect(runner.session == nil)
        #expect(!session.isStopping)
        #expect(runner.unattended.count == 1)
        #expect(runner.unattended.first === session)
        #expect(asked.calls.last == "refocus")
        runner.stopAll()
    }

    @Test func endingTheOpenViewCommandStillStopsIt() throws {
        let runner = runner()
        runner.startsHost = { _ in /* the test plays the host */ }
        runner.run(command())
        let session = try #require(runner.session)
        runner.endOpenCommand()
        #expect(runner.session == nil)
        #expect(session.isStopping)
        #expect(runner.unattended.isEmpty)
    }

    @Test func anUnattendedCommandThatExitsIsLetGo() throws {
        let (runner, session) = try noViewRunner()
        runner.endOpenCommand()
        asked.calls = []
        runner.handle(["type": "exit"], from: session)
        #expect(session.isStopping)
        #expect(runner.unattended.isEmpty)
        #expect(!asked.calls.contains("hide"), "the panel may be showing something else by now")
    }

    @Test func anUnattendedCommandThatCrashesSaysSo() throws {
        let (runner, session) = try noViewRunner()
        runner.endOpenCommand()
        runner.handle(["type": "crashed"], from: session)
        #expect(asked.calls.contains("hud Greet failed"))
        #expect(runner.unattended.isEmpty)
    }

    @Test func anUnattendedCommandHasNoSayOverThePanel() throws {
        try withPasteboard { pasteboard in
            let (runner, session) = try noViewRunner()
            runner.pasteboard = pasteboard
            runner.endOpenCommand()
            runner.run(command())
            asked.calls = []
            runner.handle(["type": "hud", "title": "Done"], from: session)
            runner.handle(["type": "close"], from: session)
            runner.handle(["type": "paste", "text": "hello"], from: session)
            runner.handle(["type": "open", "target": "https://example.com"], from: session)
            runner.handle(["type": "openPreferences"], from: session)
            runner.handle(["type": "signIn", "preference": "token"], from: session)
            #expect(asked.calls == ["hud Done", "hud Copied. Press ⌘V to paste.", "open https://example.com -"], "the view on screen stays")
            #expect(pasteboard.string(forType: .string) == "hello")
            runner.stopAll()
        }
    }

    @Test func runningAnotherCommandLeavesTheNoViewOneRunning() throws {
        let (runner, first) = try noViewRunner()
        runner.run(command())
        #expect(runner.session !== first)
        #expect(runner.unattended.first === first)
        #expect(!first.isStopping)
        runner.stopAll()
    }

    @Test func anUnattendedCommandIsStoppedAtTheLimit() async throws {
        let (runner, session) = try noViewRunner()
        runner.unattendedLimit = 0.1
        runner.detach(session)
        try await Task.sleep(for: .milliseconds(400))
        #expect(session.isStopping)
        #expect(runner.unattended.isEmpty)
    }

    @Test func popToRootFromANoViewCommandLeavesItRunning() throws {
        let (runner, session) = try noViewRunner()
        runner.handle(["type": "popToRoot"], from: session)
        #expect(!session.isStopping)
        #expect(runner.unattended.first === session)
        #expect(runner.session == nil)
        #expect(asked.calls.contains("hide"))
        runner.stopAll()
    }

    @Test func stopAllStopsTheOpenAndTheUnattended() throws {
        let (runner, unattended) = try noViewRunner()
        runner.endOpenCommand()
        runner.run(command())
        let open = try #require(runner.session)
        runner.stopAll()
        #expect(open.isStopping)
        #expect(unattended.isStopping)
        #expect(runner.unattended.isEmpty)
    }

    @Test func whatTheCommandOnScreenAsksForReachesTheHost() throws {
        let (runner, _) = reloadingRunner()
        let session = try #require(runner.session)
        asked.calls = []
        runner.handle(["type": "close"], from: session)
        runner.handle(["type": "hud", "title": "Saved"], from: session)
        runner.handle(["type": "open", "target": "/tmp/file.txt"], from: session)
        runner.handle(["type": "signIn"], from: session)
        #expect(asked.calls == ["pop to root default", "hide", "hud Saved", "hide", "open /tmp/file.txt -", "preferences signIn"])
    }

    @Test func aCommandThatIsNotTheOneOnScreenHasNoSayOverThePanel() {
        let runner = runner()
        let session = ExtensionSession(command: command())
        runner.handle(["type": "close", "popToRootType": "immediate"], from: session)
        runner.handle(["type": "hud", "title": "Saved"], from: session)
        runner.handle(["type": "signIn"], from: session)
        #expect(asked.calls == ["hud Saved"])
    }

    @Test func aCommandThatExitedHasNoSayOverThePanelInWhatItSendsAfter() throws {
        try withPasteboard { pasteboard in
            let (runner, session) = try noViewRunner()
            runner.pasteboard = pasteboard
            runner.handle(["type": "exit"], from: session)
            asked.calls = []
            runner.handle(["type": "paste", "text": "hello"], from: session)
            runner.handle(["type": "close"], from: session)
            runner.handle(["type": "openPreferences"], from: session)
            #expect(asked.calls == ["hud Copied. Press ⌘V to paste."])
        }
    }

    @Test func theCommandOnScreenSaysHowItIsKeptBeforeThePanelHides() throws {
        let (runner, _) = reloadingRunner()
        let session = try #require(runner.session)
        asked.calls = []
        runner.handle(["type": "close", "popToRootType": "suspended"], from: session)
        #expect(asked.calls == ["pop to root suspended", "hide"])
    }

    @Test func aCopyIsWrittenConcealedWhenAskedAndABackgroundCopyToo() {
        withPasteboard { pasteboard in
            let runner = runner()
            runner.pasteboard = pasteboard
            runner.handle(["type": "copy", "text": "hunter2", "concealed": true], from: ExtensionSession(command: command()))
            #expect(pasteboard.string(forType: .string) == "hunter2")
            guard case .skipped = ClipboardCapture.reading(pasteboard) else {
                Issue.record("the copy asked to be concealed was not")
                return
            }

            runner.handleBackgroundMessage(["type": "copy", "text": "from the background"])
            #expect(pasteboard.string(forType: .string) == "from the background")
            #expect(asked.calls.isEmpty)
        }
    }

    @Test func aToastFromACommandWithoutAViewIsSaidOnceAsAHUD() {
        let runner = runner()
        let session = ExtensionSession(command: command(mode: "no-view"))
        session.onMessage = { runner.handle($0, from: session) }
        toast(session)
        toast(session)
        #expect(asked.calls == ["hud Done"])
    }

    @Test func aToastInAFooterIsSaidAndItsProgressOnlyOnce() {
        let runner = runner(panelShown: true)
        let session = ExtensionSession(command: command())
        session.onMessage = { runner.handle($0, from: session) }
        let said = heard {
            toast(session, style: "animated", title: "Loading 10%")
            toast(session, style: "animated", title: "Loading 20%")
            toast(session)
            toast(session)
        }
        #expect(said == ["Loading 10%", "Done"])
        #expect(asked.calls.isEmpty, "no HUD while the footer shows it")
    }

    @Test func aToastShownAgainAfterItWentAwayIsSaidAgain() {
        let runner = runner(panelShown: true)
        let session = ExtensionSession(command: command())
        session.onMessage = { runner.handle($0, from: session) }
        let said = heard {
            toast(session)
            toast(session, hidden: true)
            toast(session)
        }
        #expect(said == ["Done", "Done"])
    }

    @Test func aSavedChangeThatFailsIsSaidWhileThePanelIsUp() throws {
        let (runner, started) = reloadingRunner(panelShown: true)
        let first = try #require(runner.session)
        render(first)
        runner.reload(first, changed: ["src/index.tsx"])
        let said = heard { started()[1].failure = SessionFailure(kind: .error, message: "Expected \";\"", details: "") }
        #expect(said == ["The change didn't load: Expected \";\""])
    }

    @Test func aToastFromAViewOnScreenStaysInItsFooter() {
        let runner = runner(panelShown: true)
        let session = ExtensionSession(command: command())
        session.onMessage = { runner.handle($0, from: session) }
        toast(session)
        #expect(asked.calls.isEmpty)
    }
}
