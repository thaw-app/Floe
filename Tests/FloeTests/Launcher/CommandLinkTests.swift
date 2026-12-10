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

    /// Opens a link from a browser or another app with Raycast not installed, answers the question with `agrees`, and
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

    @Test func theQuestionNamesTheCommandAndEveryValueTheLinkFillsIn() {
        let question = LauncherModel.question(beforeRunning: Self.planets, arguments: ["name": "Mars", "count": 2])
        #expect(question.messageText.contains(Self.planets.title))
        #expect(question.messageText.contains(Self.planets.extensionTitle))
        #expect(question.informativeText.hasSuffix("count: 2\nname: Mars"))
        #expect(question.buttons.count == 2)
        let plain = LauncherModel.question(beforeRunning: Self.planets, arguments: nil)
        #expect(!plain.informativeText.contains(":"))
    }

    @Test func aLinkToACommandInTheMenuBarLeavesItThere() {
        settings.menuBarCommands = [status.id]
        #expect(ran(opening: "raycast://extensions/someone/sample/status") == nil)
        #expect(settings.menuBarCommands == [status.id])
        #expect(opened.urls.isEmpty, "the link is ours, so Raycast is not opened for it")
    }
}
