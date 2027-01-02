//
//  SetupFormModelTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Synchronization
import Testing

/// Argument forms only: a preferences form reads what is stored for the extension.
@MainActor
struct SetupFormModelTests {
    private func command(_ arguments: [FieldSpec]) -> ExtensionCommand {
        ExtensionCommand(
            extensionDir: URL(fileURLWithPath: "/tmp/floe-setup-form-tests"), extensionName: "floe-setup-form-tests",
            extensionTitle: "Tests", source: .local, name: "greet", title: "Greet",
            mode: "view", interval: nil, icon: nil, arguments: arguments, extensionPreferences: [], commandPreferences: []
        )
    }

    private func request(_ fields: [FieldSpec]) -> SetupRequest {
        SetupRequest(command: command(fields), kind: .arguments, fields: fields)
    }

    private func key(_ code: UInt16) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code
        ))
    }

    @Test func aFormStartsOnItsFieldsDefaultsWithNoError() {
        let form = SetupFormModel()
        let fields = [Fixture.field("name", required: true), Fixture.field("greeting", defaultValue: "Hello"), Fixture.field("loud", type: "checkbox")]
        form.values = ["left": "over"]
        form.begin(request(fields))
        #expect(form.values == ["name": "", "greeting": "Hello", "loud": ""], "a checkbox with no default starts unset")
        #expect(form.error == nil)
    }

    @Test func aCommandRunWithoutARequiredArgumentAsksForItWithTheOthersFilledIn() throws {
        let settings = AppSettings(defaults: MemoryDefaults())
        let echo = command([Fixture.field("text", required: true), Fixture.field("tone")])
        let launcher = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: [echo]), scopes: [], sources: [])
        launcher.runner.run(echo, arguments: ["tone": "loud"])
        #expect(launcher.setup?.kind == .arguments)
        #expect(launcher.setupForm.values == ["text": "", "tone": "loud"])
        #expect(launcher.runner.session == nil, "the command waits for the form")

        launcher.runner.startsHost = { _ in }
        launcher.setupForm.values["text"] = "hi"
        launcher.submitSetup()
        let session = try #require(launcher.runner.session)
        #expect(session.arguments["text"] as? String == "hi")
        #expect(session.arguments["tone"] as? String == "loud")
    }

    @Test func aCommandRunWithItsRequiredArgumentsAsksNothing() {
        let settings = AppSettings(defaults: MemoryDefaults())
        let echo = command([Fixture.field("text", required: true), Fixture.field("tone")])
        let launcher = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: [echo]), scopes: [], sources: [])
        launcher.runner.startsHost = { _ in }
        launcher.runner.run(echo, arguments: ["text": "hi"])
        #expect(launcher.setup == nil)
        #expect(launcher.runner.session?.arguments["text"] as? String == "hi")
    }

    @Test func aMissingRequiredFieldIsNamedAndFillingItInGivesTheTypedValues() throws {
        let form = SetupFormModel()
        let request = request([Fixture.field("name", required: true), Fixture.field("loud", type: "checkbox")])
        form.begin(request)
        #expect(form.validated(for: request) == nil)
        #expect(form.error == "Fill in name.")

        form.values["name"] = "Ada"
        form.values["loud"] = "true"
        let values = try #require(form.validated(for: request))
        #expect(values["name"] as? String == "Ada")
        #expect(values["loud"] as? Bool == true)

        form.begin(request)
        #expect(form.error == nil, "a form that is opened again starts clean")
    }

    @Test func theLauncherShowsTheFormAndTypingInItDoesNotRepublishTheLauncher() throws {
        let settings = AppSettings(defaults: MemoryDefaults())
        let greet = command([Fixture.field("name", required: true)])
        let launcher = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: [greet]), scopes: [], sources: [])
        launcher.runner.run(greet)
        #expect(launcher.setup?.kind == .arguments)
        #expect(launcher.setupForm.values == ["name": ""])
        #expect(launcher.panelState.isRootSearch == false)

        var changes = 0
        let subscription = launcher.objectWillChange.sink { changes += 1 }
        defer { subscription.cancel() }
        launcher.setupForm.values["name"] = ""
        #expect(try launcher.handleKey(key(36)), "Return with the field still empty")
        #expect(launcher.setupForm.error == "Fill in name.")
        #expect(launcher.setup != nil, "the form stays")
        #expect(changes == 0)

        #expect(try launcher.handleKey(key(53)))
        #expect(launcher.setup == nil)
        #expect(launcher.runner.session == nil, "the command did not run")
    }

    private func notion(_ fields: [FieldSpec]) -> ExtensionCommand {
        ExtensionCommand(
            extensionDir: URL(fileURLWithPath: "/tmp/floe-setup-form-tests"), extensionName: "floe-setup-form-tests",
            extensionTitle: "Notion", source: .local, name: "search", title: "Search Notion",
            mode: "view", interval: nil, icon: nil, arguments: [], extensionPreferences: fields, commandPreferences: []
        )
    }

    @Test func aFormThatStandsInForASignInNeedsItsFieldThoughTheExtensionDoesNot() {
        let token = Fixture.field("token", type: "password")
        let ordinary = SetupRequest(command: notion([token]), kind: .preferences, fields: [token])
        #expect(ordinary.missing(in: ["token": ""]).isEmpty)
        let signIn = SetupRequest(command: notion([token]), kind: .preferences, fields: [token], provider: "Notion")
        #expect(signIn.missing(in: ["token": ""]).map(\.name) == ["token"])
        #expect(signIn.missing(in: ["token": "secret_abc"]).isEmpty)
    }

    @Test func savingAFormTouchesOnlyTheFieldsItAskedFor() {
        let declared = [Fixture.field("token", type: "password"), Fixture.field("open_in"), Fixture.field("other", type: "password")]
        let request = SetupRequest(command: notion(declared), kind: .preferences, fields: [declared[0]], provider: "Notion")
        #expect(request.asked(of: declared).map(\.name) == ["token"])
        #expect(request.asked(of: [declared[1]]).isEmpty)
        let whole = SetupRequest(command: notion(declared), kind: .preferences, fields: declared)
        #expect(whole.asked(of: declared).map(\.name) == ["token", "open_in", "other"])
    }

    @Test func aCommandThatAsksToSignInGetsAFormForItsTokenAndIsEnded() throws {
        let settings = AppSettings(defaults: MemoryDefaults())
        let search = notion([Fixture.field("token", type: "password"), Fixture.field("open_in")])
        let launcher = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: [search]), scopes: [], sources: [])
        launcher.runner.startsHost = { _ in /* the test plays the host */ }
        launcher.runner.run(search, arguments: ["query": "notes"])
        let session = try #require(launcher.runner.session, "only the command on screen may ask")

        launcher.runner.handle(["type": "signIn", "preference": "nothing-by-this-name", "provider": "Notion"], from: session)
        #expect(launcher.setup == nil, "a preference the command does not declare asks for nothing")

        launcher.runner.handle(["type": "signIn", "preference": "token", "provider": "Notion"], from: session)
        let setup = try #require(launcher.setup)
        #expect(setup.kind == .preferences)
        #expect(setup.fields.map(\.name) == ["token"])
        #expect(setup.provider == "Notion")
        #expect(setup.arguments?["query"] as? String == "notes")
        #expect(launcher.runner.session == nil)

        #expect(try launcher.handleKey(key(36)), "Return with the token still empty")
        #expect(launcher.setupForm.error == "Fill in token.")
        #expect(launcher.setupForm.missingField == "token")
        #expect(launcher.setupForm.validationFailure == 1)
        #expect(launcher.setup != nil, "the form stays")
        #expect(try launcher.handleKey(key(53)))
        #expect(launcher.setup == nil)
    }

    private func script(_ arguments: [ScriptArgument], title: String = "Deploy", file: String = "deploy.sh") -> ScriptCommand {
        ScriptCommand(
            file: URL(fileURLWithPath: "/tmp/\(file)"), title: title, packageName: "Ops", mode: .compact,
            needsConfirmation: false, icon: "🚀", arguments: arguments
        )
    }

    @Test func aScriptSetupFormValidatesRequiredArgumentsAndPreservesPositionalIndices() async throws {
        let deploy = script([
            ScriptArgument(placeholder: "Tag", optional: true),
            ScriptArgument(placeholder: "Environment", optional: false),
            ScriptArgument(placeholder: "Note", optional: true),
        ])
        let settings = AppSettings(defaults: MemoryDefaults())
        let launcher = LauncherModel(settings: settings, usage: UsageStore(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: [], scripts: [deploy]), scopes: [], sources: [])
        let received = Mutex<[[String]]>([])
        launcher.features.scripts.runScript = { _, arguments, _ in
            received.withLock { $0.append(arguments) }
            return ShellResult(status: 0, stdout: Data("ok".utf8), stderr: Data(), timedOut: false)
        }

        launcher.query = "dep"
        #expect(try launcher.handleKey(key(48)), "Tab opens the arguments form for the selected script")
        let setup = try #require(launcher.setup)
        #expect(setup.id == deploy.id)
        #expect(setup.kind == .arguments)
        #expect(setup.title == "Deploy")
        #expect(setup.icon == "🚀")
        #expect(setup.assetsPath.isEmpty)
        #expect(setup.fields.map(\.name) == ["argument1", "argument2", "argument3"])

        #expect(try launcher.handleKey(key(36)), "Return with the required argument empty stays in the form")
        #expect(launcher.setupForm.error == "Fill in Environment.")
        #expect(launcher.setupForm.missingField == "argument2")
        #expect(launcher.setupForm.validationFailure == 1)
        #expect(launcher.setup != nil)
        #expect(received.withLock { $0 }.isEmpty)

        launcher.setupForm.values["argument2"] = "prod"
        #expect(try launcher.handleKey(key(36)))
        #expect(launcher.setup == nil)
        #expect(launcher.setupForm.missingField == nil)
        for _ in 0 ..< 200 {
            if !received.withLock({ $0.isEmpty }) {
                break
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(received.withLock { $0 } == [["", "prod"]])
    }

    @Test func aScriptAliasFollowedByASpaceOpensItsArgumentsFormUnlessShadowed() throws {
        let deploy = script([ScriptArgument(placeholder: "Environment", optional: true)])
        let other = script([], title: "dep check", file: "dep-check.sh")
        let settings = AppSettings(defaults: MemoryDefaults())
        settings.aliases[deploy.id] = "dep"
        let launcher = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: [], scripts: [deploy]), scopes: [], sources: [])
        launcher.panelWillShow()

        launcher.query = "dep"
        #expect(launcher.setup == nil, "the alias alone stays in root search")

        launcher.query = "dep staging"
        let setup = try #require(launcher.setup)
        #expect(setup.title == "Deploy")
        #expect(launcher.setupForm.values["argument1"] == "staging")
        #expect(launcher.query.isEmpty, "clearing the root search lets Escape return cleanly")
        launcher.cancelSetup()

        launcher.query = "dep "
        let previousSession = launcher.setupForm.session
        #expect(launcher.setup?.title == "Deploy")
        #expect(launcher.setupForm.values["argument1"] == "")
        launcher.features.scripts.runFromHotkey(deploy)
        #expect(launcher.setupForm.session == previousSession + 1, "starting another form bumps the session so focus resets")
        launcher.cancelSetup()

        var shadowedByPrefix = SearchContext(query: "dep ")
        shadowedByPrefix.aliases[deploy.id] = "dep"
        shadowedByPrefix.scripts = [deploy, other]
        #expect(shadowedByPrefix.scriptArgumentAlias() == nil, "another script whose title starts with the alias keeps the query")

        let exactOther = script([], title: "dep", file: "dep.sh")
        var shadowedByTitle = SearchContext(query: "dep ")
        shadowedByTitle.aliases[deploy.id] = "dep"
        shadowedByTitle.scripts = [deploy, exactOther]
        #expect(shadowedByTitle.scriptArgumentAlias() == nil, "another script with the alias as its exact title keeps the query")

        let selfPrefixed = script([ScriptArgument(placeholder: "Mode", optional: true)], title: "Run Build", file: "run-build.sh")
        var ownPrefix = SearchContext(query: "run ")
        ownPrefix.aliases[selfPrefixed.id] = "run"
        ownPrefix.scripts = [selfPrefixed]
        #expect(ownPrefix.scriptArgumentAlias()?.script.id == selfPrefixed.id, "a script's own title does not shadow its alias")

        var ownFullTitle = SearchContext(query: "Run Build release")
        ownFullTitle.aliases[selfPrefixed.id] = "run"
        ownFullTitle.scripts = [selfPrefixed]
        #expect(ownFullTitle.scriptArgumentAlias() == nil, "a full title followed by arguments keeps title-based execution")

        var hidden = SearchContext(query: "dep ")
        hidden.aliases[deploy.id] = "dep"
        hidden.scripts = [deploy]
        hidden.hidden = [RootItem.script(deploy).id]
        #expect(hidden.scriptArgumentAlias() == nil)

        var quicklinked = SearchContext(query: "dep ")
        quicklinked.aliases[deploy.id] = "dep"
        quicklinked.scripts = [deploy]
        quicklinked.quicklinks = [Quicklink(name: "Deploy", keyword: "dep", url: "https://example.com/?q={query}")]
        #expect(quicklinked.scriptArgumentAlias() == nil, "a quicklink keyword followed by a space keeps the query")
    }

    @Test func aScriptFormSupportsDropdownPasswordAndPercentEncodedArguments() async throws {
        let deploy = script([
            ScriptArgument(
                placeholder: "Environment",
                optional: false,
                type: .dropdown,
                data: [
                    ScriptArgumentOption(title: "Staging", value: "stg"),
                    ScriptArgumentOption(title: "Production", value: "prod"),
                ]
            ),
            ScriptArgument(placeholder: "Token", optional: false, type: .password),
            ScriptArgument(placeholder: "Query", optional: true, type: .text, percentEncoded: true),
        ])
        let settings = AppSettings(defaults: MemoryDefaults())
        let launcher = LauncherModel(settings: settings, usage: UsageStore(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: [], scripts: [deploy]), scopes: [], sources: [])
        let received = Mutex<[[String]]>([])
        launcher.features.scripts.runScript = { _, arguments, _ in
            received.withLock { $0.append(arguments) }
            return ShellResult(status: 0, stdout: Data("ok".utf8), stderr: Data(), timedOut: false)
        }

        launcher.features.scripts.runFromHotkey(deploy)
        let setup = try #require(launcher.setup)
        #expect(setup.fields.map(\.type) == ["dropdown", "password", "text"])
        #expect(launcher.setupForm.values["argument1"] == "stg", "a required dropdown starts on its first option")

        launcher.setupForm.values["argument1"] = "prod"
        launcher.setupForm.values["argument2"] = "s3cr3t!"
        launcher.setupForm.values["argument3"] = "hello world"
        #expect(try launcher.handleKey(key(36)))
        #expect(launcher.setup == nil)
        for _ in 0 ..< 200 {
            if !received.withLock({ $0.isEmpty }) {
                break
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(received.withLock { $0 } == [["prod", "s3cr3t!", "hello%20world"]])

        let optionalDropdown = script([
            ScriptArgument(
                placeholder: "Region",
                optional: true,
                type: .dropdown,
                data: [
                    ScriptArgumentOption(title: "US", value: "us"),
                    ScriptArgumentOption(title: "Default", value: ""),
                ]
            ),
            ScriptArgument(placeholder: "Target", optional: false),
        ])
        launcher.features.scripts.runFromHotkey(optionalDropdown)
        #expect(launcher.setupForm.values["argument1"] == "", "an optional dropdown starts unset even when the empty choice is last")
        launcher.setupForm.values["argument2"] = "api"
        #expect(try launcher.handleKey(key(36)))
        for _ in 0 ..< 200 {
            if received.withLock({ $0.count }) >= 2 {
                break
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(received.withLock { $0.last } == ["", "api"])
    }

    @Test func inlinePasswordArgumentsStayOutOfSearchHistory() async throws {
        let login = script([ScriptArgument(placeholder: "Token", optional: false, type: .password)], title: "Login", file: "login.sh")
        let settings = AppSettings(defaults: MemoryDefaults())
        let usage = UsageStore(defaults: MemoryDefaults())
        let launcher = LauncherModel(settings: settings, usage: usage, snapshot: CatalogSnapshot(apps: [], commands: [], scripts: [login]), scopes: [], sources: [])
        let received = Mutex<[[String]]>([])
        launcher.features.scripts.runScript = { _, arguments, _ in
            received.withLock { $0.append(arguments) }
            return ShellResult(status: 0, stdout: Data("ok".utf8), stderr: Data(), timedOut: false)
        }

        launcher.query = "Login secret123"
        #expect(try launcher.handleKey(key(36)))
        for _ in 0 ..< 200 {
            if !received.withLock({ $0.isEmpty }) {
                break
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(received.withLock { $0 } == [["secret123"]])
        #expect(usage.records[RootItem.script(login).id] != nil, "the run still counts as a use")
        #expect(usage.queries.isEmpty, "the inline password query is not kept in search history")
        #expect(usage.picks(for: "Login secret123").isEmpty)
    }
}
