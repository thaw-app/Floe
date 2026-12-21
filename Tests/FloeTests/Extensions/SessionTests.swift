//
//  SessionTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Foundation
import Testing
import ThawUI

/// Drives a session with the messages a host would send, without starting a process.
@MainActor
struct ExtensionSessionTests {
    /// What the session sent to the host and handed back to the model.
    private final class Recorder {
        var sent: [[String: Any]] = []
        var forwarded: [[String: Any]] = []
        /// What the decoder of a running host would hold between renders.
        var kept = KeptRender()

        func sentEvents(_ prop: String) -> [[String: Any]] {
            sent.filter { $0["type"] as? String == "event" && $0["prop"] as? String == prop }
        }
    }

    private let session = ExtensionSession(command: Fixture.command("planets"), arguments: ["text": "hi"])
    private let recorder = Recorder()

    init() {
        session.transport = { [recorder] in recorder.sent.append($0) }
        session.onMessage = { [recorder] in recorder.forwarded.append($0) }
    }

    private func render(_ view: [String: Any], screenID: Int = 50) {
        apply(["type": "render", "tree": Fixture.node("root", id: 0, children: [Fixture.node("_screen", id: screenID, children: [view])])])
    }

    /// Serializes a message the way the host sends it and applies it through the production parser.
    private func apply(_ json: [String: Any]) {
        guard let encoded = try? JSONSerialization.data(withJSONObject: json),
              let message = DecodedHostMessage.decode(encoded, kept: &recorder.kept)
        else {
            Issue.record("the test message \(json["type"] as? String ?? "") is not representable")
            return
        }
        session.apply(message)
    }

    @Test func whatTheExtensionReachedIsRecordedUnderItsNameAndNotHandedOn() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("floe-session-access-\(UUID().uuidString)/ExtensionAccess.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        session.accessStore = ExtensionAccessStore(file: file)
        session.recordsAccess = { true }
        apply(["type": "access", "hosts": ["hnrss.org"], "programs": ["git"]])
        let recorded = session.accessStore.access(of: session.command.extensionName)
        #expect(recorded.hosts == ["hnrss.org"])
        #expect(recorded.programs == ["git"])
        #expect(recorder.forwarded.isEmpty, "the record is the session's, not the launcher's to act on")
    }

    @Test func withTheRecordSwitchedOffAReportIsDroppedAndStillNotHandedOn() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("floe-session-access-\(UUID().uuidString)/ExtensionAccess.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        session.accessStore = ExtensionAccessStore(file: file)
        var records = false
        session.recordsAccess = { records }
        apply(["type": "access", "hosts": ["hnrss.org"]])
        #expect(session.accessStore.access(of: session.command.extensionName).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path), "nothing is written")
        #expect(recorder.forwarded.isEmpty)
        records = true
        apply(["type": "access", "hosts": ["hnrss.org"]])
        #expect(session.accessStore.access(of: session.command.extensionName).hosts == ["hnrss.org"], "the switch is read at each report")
    }

    private var planets: [String: Any] {
        Fixture.node("List", id: 60, children: [
            Fixture.item("Mercury", id: 1, actions: [Fixture.action("Show", id: 11), Fixture.action("Copy", id: 12)]),
            Fixture.item("Venus", id: 2, actions: [
                Fixture.action("Show", id: 21),
                Fixture.node("ActionPanel.Submenu", id: 22, props: ["title": "More"], handlers: ["onOpen"], children: [Fixture.action("Inner", id: 23)]),
            ]),
            Fixture.item("Mars", id: 3),
        ])
    }

    // MARK: Rendering

    @Test func keepsItsCommandAndArguments() {
        #expect(session.command.id == "sample/planets")
        #expect(session.arguments["text"] as? String == "hi")
        #expect(session.view == nil)
        #expect(session.rows.isEmpty)
    }

    @Test func aRenderShowsTheViewAndItsRows() {
        render(planets)
        #expect(session.view?.id == 60)
        #expect(session.isList)
        #expect(session.rows.map(\.id) == [1, 2, 3])
        #expect(session.selectedRow?.id == 1)
        #expect(session.actions.map(\.id) == [11, 12])
    }

    @Test func typingFiltersRowsAndResetsTheSelection() {
        render(planets)
        session.selection = 2
        session.searchText = "ma"
        #expect(session.rows.map(\.id) == [3])
        #expect(session.selection == 0)
        #expect(recorder.sent.isEmpty, "a list that filters itself does not ask the extension")
    }

    @Test func typingIsSentToAListThatHandlesSearchItself() {
        render(Fixture.node("List", id: 61, handlers: ["onSearchTextChange"], children: [Fixture.item("Mercury", id: 1)]))
        session.searchText = "swift"
        session.searchText = "swift"
        let events = recorder.sentEvents("onSearchTextChange")
        #expect(events.count == 1, "the same text is not sent twice")
        #expect(events.first?["id"] as? Int == 61)
        #expect(events.first?["args"] as? [String] == ["swift"])
    }

    @Test func aNewScreenClearsTheSearchSelectionAndFormWithoutTellingTheExtension() {
        render(Fixture.node("List", id: 61, handlers: ["onSearchTextChange"], children: [Fixture.item("A", id: 1), Fixture.item("B", id: 2)]))
        session.searchText = "b"
        session.selection = 1
        session.formValues = ["subject": "typed"]
        session.actionMenuOpen = true
        recorder.sent.removeAll()

        render(Fixture.node("Detail", id: 70), screenID: 51)
        #expect(session.searchText.isEmpty)
        #expect(session.selection == 0)
        #expect(session.formValues.isEmpty)
        #expect(session.actionMenuOpen == false)
        #expect(recorder.sent.isEmpty, "clearing the field for a new screen is not a search")
    }

    @Test func aRerenderOfTheSameScreenKeepsWhatTheUserTyped() {
        render(planets)
        session.searchText = "m"
        session.selection = 1
        render(planets)
        #expect(session.searchText == "m")
        #expect(session.selection == 1)
    }

    /// The renderer transmits only the visible screen: root A, pushed B, then A again with fresh rows.
    @Test func singleScreenSnapshotsKeepIdentityAndDropTheHiddenScreen() {
        render(Fixture.node("List", id: 60, children: [Fixture.item("Mercury", id: 1)]), screenID: 50)
        session.searchText = "mer"
        session.selection = 1

        render(Fixture.node("Detail", id: 70, children: [Fixture.slot("actions", Fixture.node("Action", id: 11, props: ["title": "Pushed"]))]), screenID: 51)
        #expect(session.searchText.isEmpty, "a pushed screen resets the search like any screen change")
        #expect(session.actions.map(\.id) == [11])

        render(Fixture.node("List", id: 60, children: [Fixture.item("Mercury", id: 1), Fixture.item("Venus", id: 2)]), screenID: 50)
        #expect(session.screen?.id == 50, "the restored screen keeps its original id")
        #expect(session.view?.id == 60)
        #expect(session.rows.map(\.id) == [1, 2], "the restored screen's latest rows")
        #expect(session.root?.descendants(ofType: "Detail").contains(where: { $0.id == 70 }) != true, "the hidden screen's nodes are gone")
        #expect(session.actions.isEmpty, "the hidden screen's actions are gone")
    }

    // MARK: Toasts and errors

    @Test func aToastIsShownAndHiddenByItsIdentifier() {
        apply(["type": "toast", "id": 4, "style": "animated", "title": "Loading", "message": "planets"])
        #expect(session.toast == ToastState(id: 4, style: "animated", title: "Loading", message: "planets"))
        apply(["type": "toast", "id": 9, "hidden": true])
        #expect(session.toast?.id == 4, "hiding another toast leaves this one")
        apply(["type": "toast", "id": 4, "hidden": true])
        #expect(session.toast == nil)
    }

    @Test func aToastThatIsShownIsHandedToTheModelAndOneThatIsHiddenIsNot() {
        apply(["type": "toast", "id": 4, "style": "failure", "title": "Failed to connect", "message": "no daemon"])
        #expect(recorder.forwarded.count == 1, "a command without a view has no footer: the model says it")
        #expect(recorder.forwarded.first?["type"] as? String == "toast")
        #expect(session.toast?.line == "Failed to connect: no daemon")
        apply(["type": "toast", "id": 4, "hidden": true])
        #expect(recorder.forwarded.count == 1)
        apply(["type": "error", "message": "Request failed", "fatal": false])
        #expect(recorder.forwarded.count == 2, "an error nobody handled is a toast as well")
        #expect(ToastState(id: 1, style: "success", title: "Connected", message: "").line == "Connected")
        #expect(ToastState(id: 1, style: "success", title: "", message: nil).line.isEmpty)
    }

    @Test func aToastWithoutDetailsGetsDefaults() {
        apply(["type": "toast"])
        #expect(session.toast == ToastState(id: 0, style: "success", title: "", message: nil))
    }

    @Test func aToastWithActionsKeepsTheirTitles() {
        apply(["type": "toast", "id": 5, "style": "success", "title": "Saved", "primaryTitle": "Undo", "secondaryTitle": "Dismiss"])
        #expect(session.toast == ToastState(id: 5, style: "success", title: "Saved", message: nil, primaryTitle: "Undo", secondaryTitle: "Dismiss"))
    }

    @Test func runningAToastActionTellsTheHostAndDismissesTheToast() {
        apply(["type": "toast", "id": 5, "title": "Saved", "primaryTitle": "Undo", "secondaryTitle": "Dismiss"])
        session.runToastAction(primary: true)
        #expect(session.toast == nil)
        #expect(recorder.sent.count == 1)
        #expect(recorder.sent.first?["type"] as? String == "toastAction")
        #expect(recorder.sent.first?["id"] as? Int == 5)
        #expect(recorder.sent.first?["which"] as? String == "primary")
    }

    @Test func aToastActionWithoutThatButtonSendsNothing() {
        apply(["type": "toast", "id": 6, "title": "Plain"])
        session.runToastAction(primary: true)
        #expect(recorder.sent.isEmpty)
        #expect(session.toast?.id == 6)
    }

    // MARK: Confirmation dialogs

    @Test func aConfirmRequestShowsAnInPanelDialog() {
        apply(["type": "request", "id": 20, "method": "alert.confirm", "params": ["title": "Delete?", "message": "Sure?", "primaryTitle": "Delete", "primaryStyle": "destructive", "dismissTitle": "Keep"]])
        #expect(session.alert == AlertState(id: 20, title: "Delete?", message: "Sure?", primaryTitle: "Delete", isDestructive: true, dismissTitle: "Keep"))
        #expect(recorder.forwarded.isEmpty)
        session.resolveAlert(true)
        #expect(session.alert == nil)
        #expect(recorder.sent.count == 1)
        #expect(recorder.sent.first?["type"] as? String == "reply")
        #expect(recorder.sent.first?["id"] as? Int == 20)
        #expect(recorder.sent.first?["result"] as? Bool == true)
    }

    @Test func aConfirmRequestKeepsItsIcon() {
        apply(["type": "request", "id": 21, "method": "alert.confirm", "params": ["title": "Delete?", "icon": ["source": "icon:Trash", "tintColor": "color:Red"]]])
        let icon = session.alert?.icon as? [String: Any]
        #expect(icon?["source"] as? String == "icon:Trash")
        #expect(icon?["tintColor"] as? String == "color:Red")
        apply(["type": "request", "id": 22, "method": "alert.confirm", "params": ["title": "Plain"]])
        #expect(session.alert?.icon == nil)
    }

    @Test func aNewAlertReplacesTheOldOneAnsweringItFalse() {
        apply(["type": "request", "id": 21, "method": "alert.confirm", "params": ["title": "First"]])
        apply(["type": "request", "id": 22, "method": "alert.confirm", "params": ["title": "Second"]])
        #expect(session.alert?.id == 22)
        #expect(session.alert?.primaryTitle == "OK")
        let replies = recorder.sent.filter { $0["type"] as? String == "reply" }
        #expect(replies.count == 1)
        #expect(replies.first?["id"] as? Int == 21)
        #expect(replies.first?["result"] as? Bool == false)
        session.resolveAlert(false)
        #expect(recorder.sent.filter { $0["type"] as? String == "reply" }.count == 2)
    }

    @Test func answeringTwiceAnswersOnce() {
        apply(["type": "request", "id": 23, "method": "alert.confirm", "params": ["title": "Sure?"]])
        session.resolveAlert(true)
        session.resolveAlert(false)
        #expect(recorder.sent.count == 1)
    }

    @Test func cancellingOrStoppingAnAlertAnswersItFalse() {
        apply(["type": "request", "id": 24, "method": "alert.confirm", "params": ["title": "Sure?"]])
        apply(["type": "cancelRequest", "id": 24])
        #expect(session.alert == nil)
        #expect(recorder.sent.first?["result"] as? Bool == false)

        apply(["type": "request", "id": 25, "method": "alert.confirm", "params": ["title": "Sure?"]])
        session.stop()
        #expect(session.alert == nil)
        let replies = recorder.sent.filter { $0["type"] as? String == "reply" }
        #expect(replies.count == 2)
        #expect(replies.last?["id"] as? Int == 25)
        #expect(replies.last?["result"] as? Bool == false)
    }

    @Test func aNonFatalErrorIsAFailureToastAndTheViewStays() {
        render(planets)
        apply(["type": "error", "message": "Request failed", "fatal": false])
        #expect(session.toast == ToastState(id: -1, style: "failure", title: "Extension error", message: "Request failed"))
        #expect(session.failure == nil)
        #expect(session.rows.count == 3)
    }

    @Test func aFatalErrorBecomesAFailureWithTheStackAndTheLog() {
        session.appendLog(Data("stderr line\n".utf8))
        apply(["type": "error", "message": "Render failed", "stack": "Error: Render failed\n  at Command", "fatal": true])
        #expect(session.failure?.kind == .error)
        #expect(session.failure?.message == "Render failed")
        #expect(session.failure?.details == "Error: Render failed\n  at Command\n\nstderr line\n")
    }

    @Test func anErrorWithoutAMessageStillSaysSomething() {
        apply(["type": "error", "fatal": true])
        #expect(session.failure?.message == "Unknown error")
        #expect(session.failure?.details.isEmpty == true)
    }

    @Test func theLogKeepsOnlyItsTail() {
        session.appendLog(Data(String(repeating: "a", count: 19000).utf8))
        session.appendLog(Data(String(repeating: "b", count: 2000).utf8))
        #expect(session.log.count == 16000)
        #expect(session.log.hasSuffix("bbbb"))
    }

    // MARK: Process outcome and watchdog

    @Test func aCleanExitIsForwardedAsExit() {
        session.processEnded(status: 0, wasSignalled: false)
        #expect(recorder.forwarded.compactMap { $0["type"] as? String } == ["exit"])
        #expect(session.failure == nil)
    }

    @Test(arguments: [(3, false, "exited with status 3"), (9, true, "was killed by signal 9")] as [(Int32, Bool, String)])
    func anythingElseIsACrash(status: Int32, wasSignalled: Bool, how: String) {
        session.appendLog(Data("last words".utf8))
        session.processEnded(status: status, wasSignalled: wasSignalled)
        #expect(session.failure?.kind == .crashed)
        #expect(session.failure?.message == "The extension stopped unexpectedly. It \(how).")
        #expect(session.failure?.details == "last words")
        #expect(recorder.forwarded.compactMap { $0["type"] as? String } == ["crashed"])
    }

    @Test func aHostThatEndsHasEnded() {
        #expect(!session.hasEnded, "a host still starting counts as running")
        session.processEnded(status: 0, wasSignalled: false)
        #expect(session.hasEnded)
    }

    @Test func forceStopCancelsTheHostTaskBeforeTheProcessIsKnown() {
        session.hostTask = Task { try? await Task.sleep(for: .seconds(30)) }
        session.forceStop()
        #expect(session.hostTask?.isCancelled == true)
    }

    @Test func aHostThatFinishesStartingAfterAStopIsKilled() async throws {
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["30"]
        try sleeper.run()
        defer {
            if sleeper.isRunning {
                sleeper.terminate()
            }
        }
        session.forceStop()
        session.hostStarted(sleeper.processIdentifier)
        for _ in 0 ..< 40 where sleeper.isRunning {
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(!sleeper.isRunning)
        #expect(session.processID == nil)
        #expect(session.watchdog == nil)
    }

    @Test func aProcessWeStoppedIsNotACrash() {
        session.isStopping = true
        session.processEnded(status: 15, wasSignalled: true)
        #expect(session.failure == nil)
        #expect(recorder.forwarded.isEmpty)
    }

    @Test func aCrashAfterAnErrorKeepsTheErrorAndIsStillReported() {
        apply(["type": "error", "message": "Render failed", "fatal": true])
        session.processEnded(status: 1, wasSignalled: false)
        #expect(session.failure?.kind == .error)
        #expect(session.failure?.message == "Render failed")
        #expect(recorder.forwarded.compactMap { $0["type"] as? String } == ["crashed"])
    }

    @Test func theWatchdogPingsThenReportsAHostThatStopsAnswering() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        session.heartbeat(now: start)
        #expect(recorder.sent.compactMap { $0["type"] as? String } == ["ping"])

        session.heartbeat(now: start + 6)
        #expect(session.failure == nil, "still within the 8 seconds a ping may take")
        #expect(recorder.sent.count == 1, "no second ping while one is outstanding")

        session.heartbeat(now: start + 9)
        #expect(session.failure?.kind == .unresponsive)
    }

    @Test func aHostOverTheMemoryCeilingIsStoppedAndSaysWhy() {
        #expect(!session.stopsOverCeiling(holding: ExtensionSession.memoryCeiling), "at the ceiling is still allowed")
        #expect(session.failure == nil)
        #expect(session.stopsOverCeiling(holding: ExtensionSession.memoryCeiling + 5 * 1_048_576))
        #expect(session.failure?.kind == .crashed)
        #expect(session.failure?.message == "The extension used too much memory and was stopped.")
        #expect(session.failure?.details == "It held 1,029 MB.")
        #expect(session.isStopping)
    }

    @Test func aMessageTooLargeToReadStopsTheHostAndSaysWhy() {
        var crashes = 0
        session.onMessage = {
            if $0["type"] as? String == "crashed" {
                crashes += 1
            }
        }
        session.apply(.oversized(bytes: 300 * 1_048_576))
        #expect(session.failure?.kind == .crashed)
        #expect(session.failure?.message == "The extension sent a message too large to read and was stopped.")
        #expect(session.failure?.details == "One message ran past 300 MB.")
        #expect(session.isStopping)
        session.apply(.oversized(bytes: 300 * 1_048_576))
        #expect(crashes == 1)
    }

    @Test func anUnresponsiveHostStillHasAMemoryCeiling() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        session.heartbeat(now: start)
        session.heartbeat(now: start.addingTimeInterval(9))
        #expect(session.failure?.kind == .unresponsive)
        #expect(session.stopsOverCeiling(holding: ExtensionSession.memoryCeiling + 1))
        #expect(session.isStopping)
        #expect(session.failure?.kind == .crashed)
    }

    @Test func anErroredHostIsStoppedOnlyOnceWhenItExceedsTheCeiling() {
        session.failure = SessionFailure(kind: .error, message: "Failed", details: "")
        var crashes = 0
        session.onMessage = {
            if $0["type"] as? String == "crashed" {
                crashes += 1
            }
        }
        #expect(session.stopsOverCeiling(holding: ExtensionSession.memoryCeiling + 1))
        #expect(session.stopsOverCeiling(holding: ExtensionSession.memoryCeiling + 1) == false)
        #expect(crashes == 1)
    }

    @Test func aPongClearsTheWaitAndAnUnresponsiveFailure() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        session.heartbeat(now: start)
        session.heartbeat(now: start + 9)
        apply(["type": "pong"])
        #expect(session.failure == nil)
        #expect(session.pingSentAt == nil)

        session.heartbeat(now: start + 12)
        #expect(recorder.sent.count == 2, "pinging resumes")
    }

    @Test func aPongDoesNotClearAnErrorOrCrash() {
        apply(["type": "error", "message": "Render failed", "fatal": true])
        apply(["type": "pong"])
        #expect(session.failure?.kind == .error)
    }

    // MARK: Other messages

    @Test func clearSearchBarEmptiesTheField() {
        render(planets)
        session.searchText = "ma"
        apply(["type": "clearSearchBar"])
        #expect(session.searchText.isEmpty)
    }

    @Test(arguments: ["close", "exit", "popToRoot", "hud", "open", "copy", "paste", "openPreferences"])
    func messagesTheSessionDoesNotOwnGoToTheModel(type: String) {
        apply(["type": type, "title": "payload"])
        #expect(recorder.forwarded.count == 1)
        #expect(recorder.forwarded.first?["type"] as? String == type)
        #expect(recorder.forwarded.first?["title"] as? String == "payload")
    }

    // MARK: Requests

    /// The reply the session sent to the host, once the answer is in.
    private func reply() async -> [String: Any]? {
        for _ in 0 ..< 400 {
            if let reply = recorder.sent.first(where: { $0["type"] as? String == "reply" }) {
                return reply
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return nil
    }

    @Test func aRequestIsAnsweredWithAReplyCarryingItsIdentifier() async {
        session.answer = { request, _ in
            guard case let .askAI(prompt, model) = request else { return "" }
            return "\(prompt) on \(model ?? "default")"
        }
        apply(["type": "request", "id": 7, "method": "ai.ask", "params": ["prompt": "why?", "model": "Sonnet"]])
        let reply = await reply()
        #expect(reply?["id"] as? Int == 7)
        #expect(reply?["result"] as? String == "why? on Sonnet")
        #expect(reply?["error"] == nil)
        #expect(recorder.forwarded.isEmpty)
    }

    @Test func aRequestIsAnsweredOffTheMainThread() async {
        let threads = ThreadLog()
        session.answer = { _, _ in
            threads.note("answer")
            return "because"
        }
        apply(["type": "request", "id": 8, "method": "ai.ask", "params": ["prompt": "why?"]])
        #expect(await reply()?["result"] as? String == "because")
        #expect(threads.onMain == ["answer": false])
    }

    @Test func textThatArrivesEarlyIsSentInOrderBeforeTheReply() async {
        session.answer = { _, emit in
            await emit("be")
            await emit("cause")
            return "because"
        }
        apply(["type": "request", "id": 12, "method": "ai.ask", "params": ["prompt": "why?"]])
        _ = await reply()
        #expect(recorder.sent.map { $0["type"] as? String } == ["replyChunk", "replyChunk", "reply"])
        #expect(recorder.sent.compactMap { $0["chunk"] as? String } == ["be", "cause"])
        #expect(recorder.sent.allSatisfy { $0["id"] as? Int == 12 })
    }

    @Test func aRequestThatFailsRepliesWithTheError() async {
        session.answer = { _, _ in throw ShellError("not signed in") }
        apply(["type": "request", "id": 8, "method": "ai.ask", "params": ["prompt": "why?"]])
        let reply = await reply()
        #expect(reply?["id"] as? Int == 8)
        #expect(reply?["error"] as? String == "not signed in")
        #expect(reply?["result"] == nil)
    }

    @Test func anExtensionsQuestionIsRefusedWhileOnlyAIOnThisMacIsAllowed() async {
        let fake = FakeAISources()
        session.answer = { request, emit in
            guard case let .askAI(prompt, model) = request else { return "" }
            return try await AIAnswer.answer(prompt, model: model, choice: .tools, localOnly: true, sources: fake.sources, emit: emit)
        }
        apply(["type": "request", "id": 21, "method": "ai.ask", "params": ["prompt": "why?"]])
        let reply = await reply()
        #expect(reply?["error"] as? String == AIAnswer.localOnlyMessage)
        #expect(reply?["result"] == nil)
        #expect(fake.askedSources.isEmpty, "the question went to no source")
    }

    @Test func anExtensionsQuestionIsAnsweredOnThisMacWhileOnlyThatIsAllowed() async {
        let fake = FakeAISources()
        session.answer = { request, emit in
            guard case let .askAI(prompt, model) = request else { return "" }
            return try await AIAnswer.answer(prompt, model: model, choice: .appleIntelligence, localOnly: true, sources: fake.sources, emit: emit)
        }
        apply(["type": "request", "id": 22, "method": "ai.ask", "params": ["prompt": "why?"]])
        let reply = await reply()
        #expect(reply?["result"] as? String == "appleIntelligence")
        #expect(fake.askedSources == [.appleIntelligence])
    }

    @Test func aRequestCarriesTheNameOfTheExtensionThatAsked() async {
        session.answer = { _, _ in AIAnswer.askingExtension ?? "nobody" }
        apply(["type": "request", "id": 23, "method": "ai.ask", "params": ["prompt": "why?"]])
        let reply = await reply()
        #expect(reply?["result"] as? String == session.command.extensionName)
        #expect(AIAnswer.askingExtension == nil, "outside the request there is no extension asking")
    }

    @Test func aRequestTheAppDoesNotKnowIsRefusedAtOnce() {
        session.answer = { _, _ in "unused" }
        apply(["type": "request", "id": 9, "method": "teleport", "params": [:]])
        #expect(recorder.sent.first?["id"] as? Int == 9)
        #expect(recorder.sent.first?["error"] as? String == "Floe can't answer \"teleport\" yet, or the request is missing something it needs.")
        apply(["type": "request", "method": "ai.ask", "params": ["prompt": "no id"]])
        #expect(recorder.sent.count == 1)
    }

    @Test func aCancelledRequestGetsNoReply() async {
        session.answer = { _, _ in
            try await Task.sleep(for: .seconds(30))
            return "too late"
        }
        apply(["type": "request", "id": 10, "method": "ai.ask", "params": ["prompt": "why?"]])
        apply(["type": "cancelRequest", "id": 10])
        apply(["type": "cancelRequest", "id": 99])
        try? await Task.sleep(for: .milliseconds(100))
        #expect(recorder.sent.isEmpty)
    }

    @Test func aHostThatEndsLeavesItsRequestsUnanswered() async {
        session.answer = { _, _ in
            try await Task.sleep(for: .seconds(30))
            return "too late"
        }
        apply(["type": "request", "id": 11, "method": "ai.ask", "params": ["prompt": "why?"]])
        session.processEnded(status: 0, wasSignalled: false)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(recorder.sent.isEmpty)
    }

    // MARK: A session that is stopping

    @Test func aStoppingSessionShowsNoAlertAndRefusesIt() {
        session.isStopping = true
        apply(["type": "request", "id": 30, "method": "alert.confirm", "params": ["title": "Sure?"]])
        #expect(session.alert == nil)
        #expect(recorder.sent.count == 1)
        #expect(recorder.sent.first?["type"] as? String == "reply")
        #expect(recorder.sent.first?["id"] as? Int == 30)
        #expect(recorder.sent.first?["error"] as? String == "The command is ending.")
    }

    @Test func aStoppingSessionLaunchesNothing() {
        session.isStopping = true
        apply(["type": "request", "id": 31, "method": "command.launch", "params": ["name": "other"]])
        #expect(recorder.sent.count == 1)
        #expect(recorder.sent.first?["id"] as? Int == 31)
        #expect(recorder.sent.first?["error"] as? String == "The command is ending.", "not the refusal of a launch from here")
    }

    @Test func aStoppingSessionStartsNoRequest() async {
        session.isStopping = true
        let asked = ThreadLog()
        session.answer = { _, _ in
            asked.note("answer")
            return "unused"
        }
        apply(["type": "request", "id": 32, "method": "selectedText", "params": [:]])
        // An address that cannot be read fails at once if the guard ever goes: no notice, no browser.
        apply(["type": "request", "id": 33, "method": "oauth.authorize", "params": ["url": "", "state": "s-33", "providerName": "Example"]])
        try? await Task.sleep(for: .milliseconds(50))
        #expect(asked.onMain.isEmpty)
        #expect(session.pendingRequests.isEmpty)
        #expect(recorder.sent.compactMap { $0["id"] as? Int } == [32, 33])
        #expect(recorder.sent.allSatisfy { $0["error"] as? String == "The command is ending." })
    }

    @Test func stoppingCancelsTheSessionsOwnRequestsWithoutAnswering() async {
        session.answer = { _, _ in
            try await Task.sleep(for: .seconds(30))
            return "too late"
        }
        apply(["type": "request", "id": 34, "method": "selectedText", "params": [:]])
        #expect(session.pendingRequests.count == 1)
        session.stop()
        #expect(session.pendingRequests.isEmpty)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(!recorder.sent.contains { $0["type"] as? String == "reply" })
    }

    @Test func aRenderThatNamesWhatTheAppDoesNotHoldAsksForAWholeOneAndLeavesTheListAsItWas() {
        render(Fixture.node("List", id: 3, children: [Fixture.item("Mercury", id: 10), Fixture.item("Venus", id: 11)]))
        session.selection = 1
        let missed = Fixture.node("root", id: 0, children: [Fixture.node("_screen", id: 50, children: [
            Fixture.node("List", id: 3, children: [["ref": 10], ["ref": 99]]),
        ])])
        apply(["type": "render", "sequence": 2, "base": 1, "references": KeptRender.referenceVersion, "tree": missed])
        #expect(recorder.sent.map { $0["type"] as? String } == ["fullRender"])
        #expect(session.rows.map(\.id) == [10, 11], "no hole is drawn where the reference was")
        #expect(session.selection == 1)
    }

    @Test func theHostStartsWithTheShellsVariablesAndWhetherAIIsThere() {
        let base = ["PATH": "/opt/homebrew/bin", "FLOE_AI": "stale"]
        let with = ExtensionSession.hostVariables(base, grants: [.ai])
        #expect(with == [
            "PATH": "/opt/homebrew/bin", "FLOE_SECRETS": "input", "FLOE_AI": "1", "FLOE_LAUNCH_TYPE": "userInitiated",
            "FLOE_RENDER_REFERENCES": "1", "FLOE_OAUTH": "1", "NODE_ENV": "production",
        ])
        let background = ExtensionSession.hostVariables(base, grants: [], launch: ("background", nil, nil))
        #expect(background == ["PATH": "/opt/homebrew/bin", "FLOE_SECRETS": "input", "FLOE_LAUNCH_TYPE": "background", "FLOE_RENDER_REFERENCES": "1", "FLOE_OAUTH": "1", "NODE_ENV": "production"])
        let fallback = ExtensionSession.hostVariables(base, grants: [], launch: ("userInitiated", nil, "tide"))
        #expect(fallback["FLOE_FALLBACK_TEXT"] == "tide", "a command run as a fallback reads what was typed")
    }

    @Test func theHostIsToldTheSignInServicesAddressWhenThereIsOne() throws {
        let stale = ["FLOE_OAUTH_BROKER": "https://stale.example"]
        #expect(ExtensionSession.hostVariables(stale, grants: [])["FLOE_OAUTH_BROKER"] == nil, "what the shell held is not passed on")
        let service = try #require(SignInService.address(named: "http://localhost:3000"))
        #expect(SignInService.hostValue(service, isParked: false) == "http://localhost:3000")
        #expect(SignInService.hostValue(service, isParked: true) == nil, "a parked sign-in names no service")
        #expect(SignInService.hostValue(nil, isParked: false) == nil)
    }

    @Test func installedExtensionsRunOnReactsProductionBuildAndOnesInDevelopmentDoNot() {
        #expect(ExtensionSession.hostVariables([:], grants: [])["NODE_ENV"] == "production")
        #expect(ExtensionSession.hostVariables([:], grants: [], isDevelopment: true)["NODE_ENV"] == nil)
        #expect(ExtensionSession.hostVariables(["NODE_ENV": "development"], grants: [])["NODE_ENV"] == "development")
    }

    @Test func theHostIsToldNotToWatchWhileTheRecordIsOff() {
        let stale = ["PATH": "/opt/homebrew/bin", "FLOE_ACCESS": "off"]
        let off = ExtensionSession.hostVariables(stale, grants: [], recordsAccess: false)
        #expect(off == ["PATH": "/opt/homebrew/bin", "FLOE_SECRETS": "input", "FLOE_LAUNCH_TYPE": "userInitiated", "FLOE_ACCESS": "off", "FLOE_RENDER_REFERENCES": "1", "FLOE_OAUTH": "1", "NODE_ENV": "production"])
        let recording = ExtensionSession.hostVariables(stale, grants: [], recordsAccess: true)
        #expect(recording[ExtensionSession.accessVariable] == nil, "what the shell held is not passed on")
        #expect(ExtensionSession.hostVariables(stale, grants: [])[ExtensionSession.accessVariable] == nil, "recorded unless said otherwise")

        let installed = ExtensionSession.hostVariables(["FLOE_DEVELOPMENT": "1"], grants: [])
        #expect(installed["FLOE_DEVELOPMENT"] == nil, "an installed extension is not in development, whatever the app inherited")
        #expect(ExtensionSession.hostVariables([:], grants: [], isDevelopment: true)["FLOE_DEVELOPMENT"] == "1")
        let checkout = URL(fileURLWithPath: "/Users/someone/floe/extensions")
        #expect(ExtensionSession.isUnderDevelopment(checkout.appendingPathComponent("hello"), developmentFolder: checkout))
        #expect(!ExtensionSession.isUnderDevelopment(URL(fileURLWithPath: "/Users/someone/Library/Application Support/Floe/Extensions/proton-pass"), developmentFolder: checkout))
        #expect(!ExtensionSession.isUnderDevelopment(URL(fileURLWithPath: "/Users/someone/floe/extensions-old/hello"), developmentFolder: checkout))
        #expect(!ExtensionSession.isUnderDevelopment(checkout.appendingPathComponent("hello"), developmentFolder: nil), "a release has no checkout")
    }

    // MARK: Actions

    @Test func runningAnActionSendsItsHandlerAndClosesTheMenu() {
        render(planets)
        session.actionMenuOpen = true
        session.run(session.actions[1])
        #expect(session.actionMenuOpen == false)
        #expect(recorder.sentEvents("onAction").first?["id"] as? Int == 12)
    }

    @Test func anActionWithoutAHandlerSendsNothing() {
        session.run(Fixture.tree(Fixture.node("Action", props: ["title": "Inert"])))
        #expect(recorder.sent.isEmpty)
    }

    @Test func submittingSendsTheFormsValues() throws {
        render(Fixture.node("Form", id: 80, children: [
            Fixture.slot("actions", Fixture.node("ActionPanel", children: [
                Fixture.node("Action", id: 81, props: ["title": "Send", "isSubmit": true], handlers: ["onSubmit"]),
            ])),
            Fixture.node("Form.TextField", id: 82, props: ["id": "subject"], handlers: ["onChange"]),
            Fixture.node("Form.DatePicker", id: 83, props: ["id": "due"], handlers: ["onChange"]),
            Fixture.node("Form.Checkbox", id: 84, props: ["id": "urgent"]),
        ]))
        let fields = try #require(session.view?.content)
        session.setFormValue(fields[0], "Crash")
        session.setFormValue(fields[1], "2026-10-09T00:00:00Z")
        session.setFormValue(fields[2], true)

        #expect(session.formValue(fields[0]) as? String == "Crash")
        let changes = recorder.sentEvents("onChange")
        #expect(changes.count == 2, "a field without onChange is not reported")
        #expect((changes[1]["args"] as? [[String: String]])?.first == ["$date": "2026-10-09T00:00:00Z"])

        session.run(session.actions[0])
        let submitted = try #require((recorder.sentEvents("onSubmit").first?["args"] as? [[String: Any]])?.first)
        #expect(submitted["subject"] as? String == "Crash")
        #expect(submitted["urgent"] as? Bool == true)
        #expect(submitted["due"] as? [String: String] == ["$date": "2026-10-09T00:00:00Z"])
    }

    @Test func aSubmitActionWithoutAHandlerOrAValueWithoutAFieldIdDoesNothing() {
        session.run(Fixture.tree(Fixture.node("Action", props: ["isSubmit": true])))
        session.setFormValue(Fixture.tree(Fixture.node("Form.Separator")), "x")
        #expect(recorder.sent.isEmpty)
        #expect(session.formValues.isEmpty)
    }

    // MARK: Selection and the action menu

    @Test func arrowKeysMoveTheListSelectionAndStopAtTheEnds() {
        render(planets)
        session.moveSelection(by: 1)
        #expect(session.selectedRow?.id == 2)
        session.moveSelection(by: 50)
        #expect(session.selection == 2)
        session.moveSelection(by: -50)
        #expect(session.selection == 0)
    }

    @Test func whileTheMenuIsOpenArrowsMoveWithinIt() {
        render(planets)
        session.selection = 1
        session.actionMenuOpen = true
        session.moveSelection(by: 5)
        #expect(session.actionSelection == 1)
        #expect(session.selection == 1, "the list selection does not move")
        #expect(session.menuEntries.map(\.id) == [21, 22])
    }

    @Test func enteringASubmenuTellsTheExtensionAndListsItsActions() {
        render(planets)
        session.selection = 1
        session.actionMenuOpen = true
        session.actionQuery = "mo"
        session.activateMenuEntry(at: 0)
        #expect(recorder.sentEvents("onAction").first?["id"] as? Int == nil, "the query matched no action, only the submenu's title")

        session.actionQuery = ""
        session.activateMenuEntry(at: 1)
        #expect(recorder.sentEvents("onOpen").first?["id"] as? Int == 22)
        #expect(session.actionPath.map(\.id) == [22])
        #expect(session.menuEntries.map(\.id) == [23])
        #expect(session.actionSelection == 0)

        session.activateMenuEntry(at: 0)
        #expect(recorder.sentEvents("onAction").first?["id"] as? Int == 23)
        #expect(session.actionMenuOpen == false)
        #expect(session.actionPath.isEmpty, "closing the menu leaves the submenu")
    }

    @Test func escapeClearsTheQueryThenLeavesTheSubmenuThenClosesTheMenu() throws {
        render(planets)
        session.selection = 1
        session.actionMenuOpen = true
        let submenu = try #require(session.menuEntries.first { $0.isSubmenu })
        session.openSubmenu(submenu.node)
        session.actionQuery = "inn"

        session.closeSubmenuOrMenu()
        #expect(session.actionQuery.isEmpty)
        #expect(session.actionPath.count == 1)
        session.closeSubmenuOrMenu()
        #expect(session.actionPath.isEmpty)
        #expect(session.actionMenuOpen)
        session.closeSubmenuOrMenu()
        #expect(session.actionMenuOpen == false)
    }

    @Test func anOpenSubmenuThatDisappearsFromTheTreeIsLeft() throws {
        render(planets)
        session.selection = 1
        session.actionMenuOpen = true
        let submenu = try #require(session.menuEntries.first { $0.isSubmenu })
        session.openSubmenu(submenu.node)

        render(planets)
        #expect(session.actionPath.count == 1, "still in the tree, so it stays open")

        render(Fixture.node("List", id: 60, children: [Fixture.item("Mercury", id: 1), Fixture.item("Venus", id: 2, actions: [Fixture.action("Show", id: 21)])]))
        #expect(session.actionPath.isEmpty)
    }

    @Test func anOpenSubmenuListsItsActionsAsTheLatestRenderHasThem() throws {
        render(planets)
        session.selection = 1
        session.actionMenuOpen = true
        let submenu = try #require(session.menuEntries.first { $0.isSubmenu })
        session.openSubmenu(submenu.node)
        #expect(session.menuEntries.map { $0.node.string("title") } == ["Inner"])

        render(Fixture.node("List", id: 60, children: [
            Fixture.item("Mercury", id: 1),
            Fixture.item("Venus", id: 2, actions: [
                Fixture.node("ActionPanel.Submenu", id: 22, props: ["title": "More"], children: [Fixture.action("Inner", id: 23), Fixture.action("Loaded later", id: 24)]),
            ]),
        ]))
        #expect(session.actionPath.map(\.id) == [22])
        #expect(session.menuEntries.map { $0.node.string("title") } == ["Inner", "Loaded later"])
    }

    /// A list of three items with a detail each, and the render that follows when only Venus's detail arrives.
    private func renderPlanetsThenVenusDetail() {
        func item(_ title: String, id: Int, detail: String) -> [String: Any] {
            Fixture.node("List.Item", id: id, props: ["title": title], children: [
                Fixture.node("_slot", id: id + 5, props: ["name": "actions"], children: [Fixture.node("ActionPanel", id: id + 1, children: [Fixture.action("Open \(title)", id: id + 2)])]),
                Fixture.node("_slot", id: id + 3, props: ["name": "detail"], children: [Fixture.node("List.Item.Detail", id: id + 4, props: ["markdown": detail])]),
            ])
        }
        func root(_ items: [[String: Any]], loading: Bool) -> [String: Any] {
            Fixture.node("root", id: 0, children: [Fixture.node("_screen", id: 50, children: [
                Fixture.node("List", id: 60, props: ["isShowingDetail": true, "isLoading": loading], children: items),
            ])])
        }
        let items = [item("Mercury", id: 100, detail: "…"), item("Venus", id: 200, detail: "…"), item("Mars", id: 300, detail: "…")]
        apply(["type": "render", "sequence": 1, "tree": root(items, loading: true)])
        session.selection = 1
        apply(["type": "render", "sequence": 2, "base": 1, "references": KeptRender.referenceVersion, "tree": root([["ref": 100], ["ref": 200], ["ref": 300]], loading: false)])
        let venus = Fixture.node("List.Item", id: 200, props: ["title": "Venus"], children: [
            ["ref": 205],
            Fixture.node("_slot", id: 203, props: ["name": "detail"], children: [Fixture.node("List.Item.Detail", id: 204, props: ["markdown": "# Venus"])]),
        ])
        apply(["type": "render", "sequence": 3, "base": 2, "references": KeptRender.referenceVersion, "tree": root([["ref": 100], venus, ["ref": 300]], loading: false)])
    }

    @Test func aRenderByReferenceLeavesTheSelectionAndShowsTheSelectedItemsNewDetail() {
        renderPlanetsThenVenusDetail()
        #expect(recorder.sent.isEmpty, "every reference was placed")
        #expect(session.selection == 1)
        #expect(session.selectedRow?.node.string("title") == "Venus")
        #expect(session.selectedRow?.node.slot("detail")?.string("markdown") == "# Venus")
        #expect(session.actions.map { $0.string("title") } == ["Open Venus"], "the action panel that was kept is still the selected item's")
        #expect(session.rows.map { $0.node.slot("detail")?.string("markdown") } == ["…", "# Venus", "…"])
    }

    @Test func theRowsOnlyCountAsChangedWhenARenderSentOneOfThemAnew() {
        func list(_ titles: [String], loading: Bool) -> [String: Any] {
            Fixture.node("root", id: 0, children: [Fixture.node("_screen", id: 50, children: [
                Fixture.node("List", id: 60, props: ["isLoading": loading], children: titles.enumerated().map { Fixture.item($1, id: 100 + $0) }),
            ])])
        }
        func kept(_ ids: [Int], loading: Bool) -> [String: Any] {
            Fixture.node("root", id: 0, children: [Fixture.node("_screen", id: 50, children: [
                Fixture.node("List", id: 60, props: ["isLoading": loading], children: ids.map { ["ref": $0] }),
            ])])
        }
        apply(["type": "render", "sequence": 1, "tree": list(["Mercury", "Venus"], loading: true)])
        let first = session.rowsVersion
        let revisions = session.rows.map(\.node.revision)

        apply(["type": "render", "sequence": 2, "base": 1, "references": KeptRender.referenceVersion, "tree": kept([100, 101], loading: false)])
        #expect(session.view?.bool("isLoading") == false)
        #expect(session.rowsVersion == first, "the list changed, its rows did not")
        #expect(session.rows.map(\.node.revision) == revisions)

        apply(["type": "render", "sequence": 3, "base": 2, "references": KeptRender.referenceVersion, "tree": kept([101, 100], loading: false)])
        #expect(session.rowsVersion == first + 1, "the same rows in another order are other rows")
        #expect(session.rows.map(\.id) == [101, 100])

        apply(["type": "render", "sequence": 4, "tree": list(["Mercury", "Venus"], loading: false)])
        #expect(session.rowsVersion == first + 2, "sent whole, every row is new to the app even when nothing in it differs")
        let afterWhole = session.rowsVersion
        session.searchText = "ven"
        #expect(session.rows.map(\.id) == [101])
        #expect(session.rowsVersion == afterWhole + 1)
    }

    @Test func activatingAnEntryThatIsNotThereDoesNothing() {
        render(planets)
        session.activateMenuEntry(at: 9)
        #expect(recorder.sent.isEmpty)
    }

    // MARK: Keys

    private let model = LauncherModel(snapshot: CatalogSnapshot(apps: [], commands: []))

    /// A Return keyDown with the given modifiers, the way the key monitor hands one to the model.
    private func returnKey(_ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
            context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
        ))
    }

    /// Actions as KeePassXC's are: the main one with no shortcut, and two that declared ⇧↵ and ⌃↵.
    private func renderPasswordActions() {
        render(Fixture.node("Detail", id: 5, children: [
            Fixture.node("Detail.Metadata", id: 6),
            Fixture.slot("actions", Fixture.node("ActionPanel", children: [
                Fixture.action("Open Website", id: 11),
                Fixture.action("Copy Password", id: 12, shortcut: ["modifiers": ["ctrl"], "key": "enter"]),
                Fixture.action("Fill Password", id: 13, shortcut: ["modifiers": ["shift"], "key": "enter"]),
            ])),
        ]))
    }

    /// An extension's own shortcut comes before a key recorded to move the selection.
    @Test func anExtensionsOwnShortcutBeatsARecordedNavigationKey() throws {
        let settings = AppSettings(defaults: MemoryDefaults())
        settings.panelKeys.set(KeyCombination(key: .j, modifiers: .control), for: .selectNext)
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []))
        render(Fixture.node("List", id: 60, children: [
            Fixture.item("Mercury", id: 1, actions: [Fixture.action("Jump", id: 11, shortcut: ["modifiers": ["ctrl"], "key": "j"])]),
            Fixture.item("Venus", id: 2),
        ]))
        session.selection = 0
        let controlJ = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0, windowNumber: 0,
            context: nil, characters: "\n", charactersIgnoringModifiers: "j", isARepeat: false, keyCode: 38
        ))
        #expect(model.handleSessionKey(controlJ, .control, session))
        #expect(recorder.sentEvents("onAction").map { $0["id"] as? Int } == [11])
        #expect(session.selection == 0)
    }

    /// Without an action of its own on the key, the recorded key moves the extension's selection.
    @Test func aRecordedNavigationKeyMovesAnExtensionsList() throws {
        let settings = AppSettings(defaults: MemoryDefaults())
        settings.panelKeys.set(KeyCombination(key: .j, modifiers: .control), for: .selectNext)
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []))
        render(planets)
        session.selection = 0
        let controlJ = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0, windowNumber: 0,
            context: nil, characters: "\n", charactersIgnoringModifiers: "j", isARepeat: false, keyCode: 38
        ))
        #expect(model.handleSessionKey(controlJ, .control, session))
        #expect(session.selection == 1)
    }

    /// An extension can take a recorded key for one of its actions, so its lists keep the arrows.
    @Test func theArrowsMoveAnExtensionsListWhenSwitchedOff() throws {
        let settings = AppSettings(defaults: MemoryDefaults())
        settings.panelKeys.set(KeyCombination(key: .j, modifiers: .control), for: .selectNext)
        settings.panelKeys.set(KeyCombination(key: .k, modifiers: .control), for: .selectPrevious)
        settings.panelKeys.arrowsOff = true
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []))
        render(planets)
        session.selection = 0
        let down = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "\u{F701}", charactersIgnoringModifiers: "\u{F701}", isARepeat: false, keyCode: 125
        ))
        #expect(model.handleSessionKey(down, [], session))
        #expect(session.selection == 1)
    }

    // MARK: Quick pick in extensions

    private func commandDigit(_ digit: Int) throws -> NSEvent {
        let codes: [Int: UInt16] = [1: 18, 2: 19, 9: 25]
        return try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0,
            context: nil, characters: "\(digit)", charactersIgnoringModifiers: "\(digit)", isARepeat: false, keyCode: codes[digit] ?? 0
        ))
    }

    private func quickPickModel(inExtensions: Bool) -> LauncherModel {
        let settings = AppSettings(defaults: MemoryDefaults())
        settings.panelKeys.quickPickInExtensions = inExtensions
        return LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []))
    }

    /// Extensions are made for Raycast, which has no quick picks, so they keep ⌘1 to ⌘9 unless the user opts in.
    @Test func quickPickLeavesExtensionsAloneByDefault() throws {
        let model = quickPickModel(inExtensions: false)
        render(planets)
        #expect(!(try model.handleSessionKey(commandDigit(2), .command, session)))
        #expect(recorder.sentEvents("onAction").isEmpty)
        #expect(model.extensionQuickPickHints(for: session).isEmpty, "and shows no keys beside the rows")
    }

    @Test func quickPickRunsTheMainActionOfTheRowAtItsPlace() throws {
        let model = quickPickModel(inExtensions: true)
        render(planets)
        session.selection = 0
        #expect(try model.handleSessionKey(commandDigit(2), .command, session))
        #expect(session.selection == 1)
        #expect(recorder.sentEvents("onAction").map { $0["id"] as? Int } == [21], "Venus's main action, as Return runs")
        #expect(model.extensionQuickPickHints(for: session).hint(at: 1) == KeyCombination(key: KeyLayout.current.key(typing: "2"), modifiers: .command))
    }

    /// An action the extension gave the same keys comes first, as with the keys that move.
    @Test func anExtensionsOwnShortcutBeatsAQuickPick() throws {
        let model = quickPickModel(inExtensions: true)
        render(Fixture.node("List", id: 60, children: [
            Fixture.item("Mercury", id: 1, actions: [Fixture.action("Show", id: 11), Fixture.action("Second", id: 12, shortcut: ["modifiers": ["cmd"], "key": "2"])]),
            Fixture.item("Venus", id: 2, actions: [Fixture.action("Show", id: 21)]),
        ]))
        session.selection = 0
        #expect(try model.handleSessionKey(commandDigit(2), .command, session))
        #expect(recorder.sentEvents("onAction").map { $0["id"] as? Int } == [12])
        #expect(session.selection == 0)
    }

    /// A key the selected row's action has runs that action, so no row shows it as its quick pick while it is selected.
    @Test func aQuickPickTheSelectedRowsActionHasShowsNoHint() {
        let model = quickPickModel(inExtensions: true)
        // The key Floe gives the second quick pick, declared by what it types: on AZERTY that is é, not 2.
        let commandTwo = KeyCombination(key: KeyLayout.current.key(typing: "2"), modifiers: .command)
        let typed = KeyLayout.current.text(commandTwo.key).lowercased()
        render(Fixture.node("List", id: 60, children: [
            Fixture.item("Mercury", id: 1, actions: [Fixture.action("Show", id: 11), Fixture.action("Second", id: 12, shortcut: ["modifiers": ["cmd"], "key": typed])]),
            Fixture.item("Venus", id: 2, actions: [Fixture.action("Show", id: 21)]),
        ]))
        session.selection = 0
        #expect(model.extensionQuickPickHints(for: session).hint(at: 1) == nil)
        #expect(model.extensionQuickPickHints(for: session).hint(at: 0) != nil, "the other keys still show")
        session.selection = 1
        #expect(model.extensionQuickPickHints(for: session).hint(at: 1) == commandTwo, "back once the row is no longer selected")
    }

    /// With Shift, a key press reads as what the key types shifted, ! for ⌘⇧1 on a US keyboard. The hint reads the
    /// keys the same way, so the action that runs and the hint that hides agree.
    @Test func aShiftedQuickPickTheSelectedRowsActionHasRunsItAndShowsNoHint() throws {
        let settings = AppSettings(defaults: MemoryDefaults())
        settings.panelKeys.quickPickInExtensions = true
        let one = KeyLayout.current.key(typing: "1")
        let shiftCommandOne = KeyCombination(key: one, modifiers: [.command, .shift])
        settings.panelKeys.set(shiftCommandOne, for: .quickPick(0))
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []))
        let shifted = KeyLayout.current.shifted(one)
        render(Fixture.node("List", id: 60, children: [
            Fixture.item("Mercury", id: 1, actions: [Fixture.action("Show", id: 11), Fixture.action("Bang", id: 12, shortcut: ["modifiers": ["cmd", "shift"], "key": shifted])]),
            Fixture.item("Venus", id: 2, actions: [Fixture.action("Show", id: 21)]),
        ]))
        session.selection = 1
        #expect(model.extensionQuickPickHints(for: session).hint(at: 0) == shiftCommandOne, "Venus has no action on the keys")
        session.selection = 0
        #expect(model.extensionQuickPickHints(for: session).hint(at: 0) == nil)
        let press = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0, windowNumber: 0,
            context: nil, characters: shifted, charactersIgnoringModifiers: shifted, isARepeat: false, keyCode: UInt16(one.rawValue)
        ))
        #expect(model.handleSessionKey(press, [.command, .shift], session))
        #expect(recorder.sentEvents("onAction").map { $0["id"] as? Int } == [12], "the row's own action, not the quick pick")
    }

    @Test func aQuickPickPastAnExtensionsRowsBeeps() throws {
        let model = quickPickModel(inExtensions: true)
        var beeps = 0
        model.beep = { beeps += 1 }
        render(planets)
        #expect(try model.handleSessionKey(commandDigit(9), .command, session))
        #expect(beeps == 1)
        #expect(recorder.sentEvents("onAction").isEmpty)
    }

    /// A detail or a form has no rows to pick.
    @Test func quickPickLeavesAnExtensionsDetailAlone() throws {
        let model = quickPickModel(inExtensions: true)
        render(Fixture.node("Detail", id: 60, props: ["markdown": "# Mercury"]))
        #expect(!(try model.handleSessionKey(commandDigit(1), .command, session)))
        #expect(model.extensionQuickPickHints(for: session).isEmpty)
    }

    @Test func returnWithAModifierRunsTheActionThatDeclaredIt() throws {
        renderPasswordActions()
        _ = model.handleSessionKey(try returnKey(.shift), .shift, session)
        #expect(recorder.sentEvents("onAction").map { $0["id"] as? Int } == [13], "⇧↵ is Fill Password's own shortcut")
        _ = model.handleSessionKey(try returnKey(.control), .control, session)
        #expect(recorder.sentEvents("onAction").map { $0["id"] as? Int } == [13, 12], "⌃↵ is Copy Password's")
        _ = model.handleSessionKey(try returnKey(), [], session)
        #expect(recorder.sentEvents("onAction").map { $0["id"] as? Int } == [13, 12, 11], "a bare ↵ is still the main action")
    }

    /// The action panel's keys, as an extension's menu takes them: the arrows, → into a submenu and not into an
    /// action, typing to search, and ⌘K to close.
    @Test func theActionPanelsKeysDriveTheMenu() throws {
        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [], _ characters: String = "") throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
            ))
        }
        render(planets)
        session.selection = 1
        session.actionMenuOpen = true
        #expect(model.handleSessionKey(try key(124), [], session))
        #expect(session.actionPath.isEmpty, "Show is an action, so → opens nothing")
        #expect(session.panelSubmenuTitle == nil)
        #expect(model.handleSessionKey(try key(125), [], session))
        #expect(session.actionSelection == 1)
        #expect(model.handleSessionKey(try key(124), [], session))
        #expect(session.panelSubmenuTitle == "More")
        #expect(model.handleSessionKey(try key(34, [], "i"), [], session))
        #expect(session.actionQuery == "i" && session.panelQuery == "i")
        #expect(session.panelEntries.map(\.title) == ["Inner"])
        #expect(model.handleSessionKey(try key(40, .command, "k"), .command, session))
        #expect(session.actionMenuOpen == false)
    }

    @Test func returnWithAModifierRunsItsActionEvenWithTheMenuOpen() throws {
        renderPasswordActions()
        session.actionMenuOpen = true
        session.actionSelection = 0
        _ = model.handleSessionKey(try returnKey(.shift), .shift, session)
        #expect(recorder.sentEvents("onAction").map { $0["id"] as? Int } == [13], "the menu highlights Open Website, and ⇧↵ still runs Fill Password")
        #expect(session.actionMenuOpen == false, "a run from the open menu closes it")
        // With nothing declared for the modifiers, the menu keeps its Return: the highlighted entry runs.
        session.actionMenuOpen = true
        _ = model.handleSessionKey(try returnKey(.option), .option, session)
        #expect(recorder.sentEvents("onAction").map { $0["id"] as? Int } == [13, 11], "⌥↵ stays the highlighted entry, the first one")
    }
}
