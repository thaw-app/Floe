//
//  CommandLinkTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Synchronization
import Testing

/// The links that were handed to the system.
private final nonisolated class Opened: Sendable {
    private let state = Mutex<[URL]>([])

    var urls: [URL] {
        state.withLock { $0 }
    }

    var opener: LinkOpener {
        LinkOpener { [self] url, _ in state.withLock { $0.append(url) } }
    }
}

@MainActor
struct CommandLinkTests {
    private let status = ExtensionCommand(
        extensionDir: URL(fileURLWithPath: "/tmp/sample"),
        extensionName: "sample",
        extensionTitle: "Sample",
        source: .local,
        name: "status",
        title: "Status",
        mode: "menu-bar",
        interval: nil,
        icon: nil,
        arguments: [],
        extensionPreferences: [],
        commandPreferences: []
    )
    private let settings: AppSettings
    private let model: LauncherModel
    private let opened = Opened()

    /// Planets needs a preference set before it runs, so running it opens its form: what a test can see of a run,
    /// without starting the extension.
    private static let planets = Fixture.command("planets", commandPreferences: [Fixture.field("token", required: true)])

    init() throws {
        settings = AppSettings(defaults: MemoryDefaults())
        model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: [Self.planets, status]))
    }

    /// Opens a link as a menu-bar command does, and answers the command it ran, by its id.
    private func ran(opening target: String, in model: LauncherModel? = nil) -> String? {
        let model = model ?? self.model
        model.linkOpener = opened.opener
        model.runner.handleBackgroundMessage(["type": "open", "target": target])
        return model.setup?.command.id
    }

    @Test func aLinkToAnInstalledCommandRunsItInFloe() {
        #expect(ran(opening: "raycast://extensions/someone/sample/planets") == "sample/planets")
        #expect(model.setup?.arguments == nil, "without arguments, so the command asks for the ones it takes")
        #expect(opened.urls.isEmpty)
    }

    @Test func theArgumentsOfALinkReachTheCommand() throws {
        #expect(ran(opening: "raycast://extensions/someone/sample/planets?arguments=%7B%22name%22%3A%22Mars%20%26%20moons%22%7D&launchType=background") == "sample/planets")
        #expect(model.setup?.arguments?["name"] as? String == "Mars & moons", "kept while the form asks for the preference")
    }

    @Test(arguments: [
        "raycast://extensions/someone/sample/moons",
        "raycast://extensions/someone/other/planets",
        "raycast://extensions/raycast/raycast-ai/ai-chat",
        "raycast://extensions/sample/planets",
        "raycast://confetti",
        "raycast://focus/start?goal=Write",
    ])
    func anyOtherRaycastLinkGoesToTheSystem(target: String) throws {
        #expect(ran(opening: target) == nil)
        #expect(try opened.urls == [#require(URL(string: target))])
    }

    /// 1Password closes the window for its approval prompt and then opens raycast:// to come back.
    @Test(arguments: ["raycast://", "raycast:", "RAYCAST://"])
    func raycastsOwnAddressBringsTheLauncherBack(target: String) {
        var shown = 0
        model.panelHost.showPanel = { shown += 1 }
        #expect(ran(opening: target) == nil)
        #expect(shown == 1)
        #expect(opened.urls.isEmpty, "Raycast, if it is installed, stays closed")
    }

    /// 1Password's command outlives the pop-to-root delay, even an immediate one, while its prompt waits.
    @Test func aSuspendedCommandWaitsForTheLauncherHoweverLong() {
        settings.popToRootDelay = 0
        _ = ran(opening: "raycast://extensions/someone/sample/planets")
        model.panelWillShow()
        model.popToRoot(.suspended)
        model.panelDidHide()
        #expect(model.setup != nil && model.isWaitingToResume)
        model.panelWillShow()
        model.panelDidHide()
        #expect(model.setup == nil, "the next close follows the setting again")
    }

    @Test func aKeptCommandThatEndsWhileHiddenLeavesAFreshSearch() throws {
        model.runner.startsHost = { _ in }
        model.runner.run(Fixture.command("hello"))
        let session = try #require(model.runner.session)
        model.query = "pass"
        model.panelWillShow()
        model.popToRoot(.suspended)
        model.panelDidHide()
        model.runner.handle(["type": "exit"], from: session)
        #expect(!model.isWaitingToResume)
        #expect(model.query.isEmpty, "nothing is left to come back to")
    }

    @Test func aNoViewCommandOutlivesPopToRoot() throws {
        settings.popToRootDelay = 0
        model.runner.startsHost = { _ in }
        model.runner.run(Fixture.command("hello", mode: "no-view"))
        let session = try #require(model.runner.session)
        model.panelWillShow()
        model.panelDidHide()
        #expect(model.runner.session == nil)
        #expect(!session.isStopping)
        model.runner.stopAll()
    }

    @Test func anImmediateCloseEndsTheCommandWhateverTheSetting() {
        _ = ran(opening: "raycast://extensions/someone/sample/planets")
        model.panelWillShow()
        model.popToRoot(.immediate)
        model.panelDidHide()
        #expect(model.setup == nil)
    }

    @Test func aCommandAlreadyHiddenIsKeptWhenItAsksAfterwards() async throws {
        settings.popToRootDelay = 1
        _ = ran(opening: "raycast://extensions/someone/sample/planets")
        model.panelWillShow()
        model.panelDidHide()
        model.popToRoot(.suspended)
        try await Task.sleep(for: .seconds(1.5))
        #expect(model.setup != nil && model.isWaitingToResume, "the timer the click elsewhere started no longer ends it")
    }

    @Test func aLinkRunsACommandOnlyForTheOwnerItsExtensionNames() {
        var owned = Self.planets
        owned.owner = "someone"
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: [owned]))
        #expect(ran(opening: "raycast://extensions/someone-else/sample/planets", in: model) == nil)
        #expect(opened.urls.count == 1, "another owner's extension of the same name is not this one")
        #expect(ran(opening: "raycast://extensions/Someone/sample/planets", in: model) == "sample/planets")
    }

    @Test func aLinkToADisabledCommandGoesToTheSystem() {
        settings.disabledCommands = ["sample/planets"]
        #expect(ran(opening: "raycast://extensions/someone/sample/planets") == nil)
        #expect(opened.urls.count == 1)
    }

    /// Opens a link from a browser or another app with Raycast not installed, answers the question with agrees, and
    /// gives back what was asked and the command that ran.
    private func ranFromOutside(_ target: String, agrees: Bool = true) async throws -> (asked: [String], ran: String?) {
        var asked: [String] = []
        model.confirmsCommandLink = { command, _ in
            asked.append(command.id)
            return agrees
        }
        try await model.runCommandLinkFromOutside(#require(URL(string: target)))
        return (asked, model.setup?.command.id)
    }

    @Test func aLinkFromOutsideRunsItsCommandOnceTheUserAgrees() async throws {
        let (asked, ran) = try await ranFromOutside("raycast://extensions/someone/sample/planets")
        #expect(asked == ["sample/planets"])
        #expect(ran == "sample/planets")
    }

    @Test func aLinkFromOutsideRunsNothingWhenTheUserSaysNo() async throws {
        let (asked, ran) = try await ranFromOutside("raycast://extensions/someone/sample/planets", agrees: false)
        #expect(asked == ["sample/planets"])
        #expect(ran == nil)
    }

    @Test(arguments: ["raycast://extensions/someone/sample/moons", "raycast://confetti"])
    func aLinkFromOutsideToNoCommandHereAsksNothing(target: String) async throws {
        let (asked, ran) = try await ranFromOutside(target)
        #expect(asked.isEmpty)
        #expect(ran == nil)
    }

    @Test func raycastsOwnAddressFromOutsideBringsTheLauncherWithoutAsking() async throws {
        var shown = 0
        model.panelHost.showPanel = { shown += 1 }
        let (asked, _) = try await ranFromOutside("raycast://")
        #expect(shown == 1)
        #expect(asked.isEmpty)
    }

    /// Search takes a name and a count, and needs a token before it runs: its form keeps the arguments it ran with.
    private static let search = Fixture.command(
        "search",
        arguments: [Fixture.field("name"), Fixture.field("count")],
        commandPreferences: [Fixture.field("token", required: true)]
    )

    @Test func theQuestionNamesTheCommandAndEachValueUnderItsArgument() throws {
        let question = LauncherModel.question(beforeRunning: Self.search, arguments: ["count": 2, "name": "Mars"])
        #expect(question.messageText.contains(Self.search.title))
        #expect(question.messageText.contains(Self.search.extensionTitle))
        let fields = Self.search.arguments
        #expect(question.informativeText.hasSuffix("\(fields[0].title): Mars\n\(fields[1].title): 2"), "in the order the command declares them")
        let plain = LauncherModel.question(beforeRunning: Self.search, arguments: nil)
        #expect(!plain.informativeText.contains(":"))
    }

    @Test func returnDoesNotRunTheCommandAndEscapeCancels() throws {
        let question = LauncherModel.question(beforeRunning: Self.search, arguments: nil)
        let run = try #require(question.buttons.first)
        let cancel = try #require(question.buttons.last)
        #expect(run.keyEquivalent.isEmpty)
        #expect(cancel.keyEquivalent == "\u{1b}")
        #expect(question.window.initialFirstResponder === cancel, "Space presses Cancel, not Run")
    }

    @Test(arguments: [
        ("Mars", "Mars"),
        ("Mars\nRun anyway", "Mars\\u{A}Run anyway"),
        ("safe\u{202E}exe.txt", "safe\\u{202E}exe.txt"),
        ("in\u{200B}visible", "in\\u{200B}visible"),
    ])
    func aValueShowsEveryCharacterThatCouldHideWhatRuns(value: String, shown: String) {
        #expect(LauncherModel.shown(value) == shown)
    }

    @Test func aLongValueIsCutShort() {
        let shown = LauncherModel.shown(String(repeating: "a", count: 500))
        #expect(shown.count == 201)
        #expect(shown.hasSuffix("…"))
    }

    @Test func aLinkFromOutsideKeepsOnlyTheArgumentsTheCommandTakes() async throws {
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: [Self.search]))
        var asked: [String: Any]?
        model.confirmsCommandLink = { _, arguments in
            asked = arguments
            return true
        }
        try await model.runCommandLinkFromOutside(#require(URL(string: "raycast://extensions/someone/sample/search?arguments=%7B%22name%22%3A%22Mars%22%2C%22hidden%22%3A%22x%22%7D")))
        #expect(asked?.keys.sorted() == ["name"])
        #expect(model.setup?.arguments?.keys.sorted() == ["name"], "what runs is what was asked about")
    }

    @Test func aLinkThatFillsInNoArgumentLetsTheCommandAskForThem() {
        #expect(LauncherModel.taken(from: ["hidden": "x"], by: Self.search) == nil)
        #expect(LauncherModel.taken(from: nil, by: Self.search) == nil)
    }

    @Test func theQuestionKeepsTheLauncherOpenBehindIt() async throws {
        var guarded = false
        model.confirmsCommandLink = { _, _ in
            guarded = ModalGuard.isActive
            return false
        }
        try await model.runCommandLinkFromOutside(#require(URL(string: "raycast://extensions/someone/sample/planets")))
        #expect(guarded)
    }

    @Test func aLinkThatComesWhileAQuestionIsOpenIsDropped() throws {
        var asked = 0
        model.confirmsCommandLink = { _, _ in
            asked += 1
            return true
        }
        let url = try #require(URL(string: "raycast://extensions/someone/sample/planets"))
        let link = try #require(CommandLink(url))
        ModalGuard.run { model.askToRun(link) }
        #expect(asked == 0)
        #expect(model.setup == nil)
    }

    @Test func aLinkToACommandInTheMenuBarLeavesItThere() {
        settings.menuBarCommands = [status.id]
        #expect(ran(opening: "raycast://extensions/someone/sample/status") == nil)
        #expect(settings.menuBarCommands == [status.id])
        #expect(opened.urls.isEmpty, "the link is ours, so Raycast is not opened for it")
    }
}
