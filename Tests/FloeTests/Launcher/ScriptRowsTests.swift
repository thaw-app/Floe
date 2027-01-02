//
//  ScriptRowsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Synchronization
import Testing

/// Script commands as a row owner, with a runner that answers at once: no script is run.
@MainActor
struct ScriptRowsTests {
    private final class Asked {
        var left = 0
        var used: [String] = []
        var huds: [String] = []
        var windows: [String] = []
        var confirmed = 0
    }

    private struct Failure: LocalizedError {
        var errorDescription: String? {
            "no"
        }
    }

    private let asked = Asked()

    private func script(_ mode: ScriptMode, confirming: Bool = false, arguments: [ScriptArgument] = []) -> ScriptCommand {
        ScriptCommand(
            file: URL(fileURLWithPath: "/tmp/deploy.sh"), title: "Deploy", packageName: nil, mode: mode,
            needsConfirmation: confirming, icon: nil, arguments: arguments
        )
    }

    private func rows(status: Int32 = 0, stdout: String = "", stderr: String = "") -> ScriptRows {
        answering(status: status, stdout: stdout, stderr: stderr, on: ScriptRows())
    }

    /// Makes the rows' runner answer as a script that printed this and ended with this status.
    @discardableResult
    private func answering(status: Int32 = 0, stdout: String = "", stderr: String = "", timedOut: Bool = false, on rows: ScriptRows) -> ScriptRows {
        let asked = asked
        rows.host = RowHost(showHUD: { asked.huds.append($0) }, leave: { asked.left += 1 })
        rows.recordUse = { asked.used.append($0) }
        rows.showOutput = { title, output in asked.windows.append("\(title): \(output)") }
        rows.confirms = { _ in
            asked.confirmed += 1
            return false
        }
        rows.runScript = { _, arguments, _ in
            ShellResult(status: status, stdout: Data((stdout + arguments.joined(separator: ",")).utf8), stderr: Data(stderr.utf8), timedOut: timedOut)
        }
        return rows
    }

    private func settle(until done: () -> Bool) async {
        for _ in 0 ..< 200 where !done() {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func aScriptIsOpenedWithTheArgumentsTypedAfterItsTitle() async {
        let rows = rows(stdout: "args: ")
        rows.typed = { "Deploy staging \"two words\"" }
        let script = script(.fullOutput)
        #expect(rows.returnTitle(for: .script(script)) == nil)
        #expect(!rows.open(.emojiSearch, flags: []))
        #expect(rows.open(.script(script), flags: []))
        await settle { !asked.windows.isEmpty }
        #expect(asked.windows == ["Deploy: args: staging,two words"])
        #expect(asked.used == [RootItem.script(script).id])
        #expect(asked.left == 1)
    }

    @Test func aCompactScriptShowsItsLastLineOrDoneAndASilentOneNothing() async {
        let rows = rows(stdout: "one\ntwo\n")
        rows.run(script(.compact))
        await settle { asked.huds.count == 1 }
        answering(on: rows).run(script(.inline))
        await settle { asked.huds.count == 2 }
        #expect(asked.huds.first == "two")
        answering(stdout: "quiet", on: rows).run(script(.silent))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(asked.huds.count == 2)
        #expect(asked.windows.isEmpty)
    }

    @Test func aFailedScriptSaysWhyFromItsLastErrorLineOrItsExitCode() async {
        let rows = rows(status: 1, stdout: "fine", stderr: "first\nbroke\n")
        rows.run(script(.fullOutput))
        await settle { asked.huds.count == 1 }
        answering(status: 3, on: rows).run(script(.silent))
        await settle { asked.huds.count == 2 }
        #expect(asked.huds.first?.hasSuffix("broke") == true)
        #expect(asked.huds.last?.contains("3") == true)
        #expect(asked.windows.isEmpty)
    }

    @Test func aScriptStoppedAtItsDeadlineSaysItTookTooLong() async {
        let rows = answering(status: 15, stderr: "partly\n", timedOut: true, on: ScriptRows())
        rows.run(script(.compact))
        await settle { asked.huds.count == 1 }
        #expect(asked.huds == ["Deploy failed: \(ShellResult.tookTooLong)"])
    }

    /// Started from a hotkey or a link, a script that acts on results would be told nothing of what to act on.
    @Test func aScriptThatActsOnResultsRunsOnlyOnOne() async {
        let rows = rows(stdout: "ran")
        var action = script(.compact)
        action.subjects = [.file]
        rows.run(action)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(asked.left == 0)
        #expect(asked.huds == ["Deploy runs on a result, from its Actions menu"], "it says why nothing ran")
        rows.run(action) { ["FLOE_PATH": "/tmp/notes.txt"] }
        await settle { asked.huds.count == 2 }
        #expect(asked.huds.last == "ran")
        #expect(asked.used.isEmpty, "a script never searched for ranks nothing")
    }

    @Test func aScriptThatCouldNotStartSaysWhy() async {
        let rows = rows()
        rows.runScript = { _, _, _ in throw Failure() }
        rows.run(script(.compact))
        await settle { !asked.huds.isEmpty }
        #expect(asked.huds.count == 1)
        #expect(asked.huds.first?.hasSuffix("no") == true)
    }

    @Test func aScriptThatAsksFirstRunsOnlyOnceConfirmed() async {
        let rows = rows(stdout: "done")
        rows.run(script(.compact, confirming: true))
        #expect(asked.confirmed == 1)
        #expect(asked.used.isEmpty)
        #expect(asked.left == 0)
        rows.confirms = { _ in true }
        rows.run(script(.compact, confirming: true))
        await settle { !asked.huds.isEmpty }
        #expect(asked.huds == ["done"])
    }

    /// What a script is told is read once it is confirmed, so an app that quit while the question was open is
    /// told as not running.
    @Test func aResultIsReadOnlyOnceTheScriptIsConfirmed() async {
        let rows = rows(stdout: "ran")
        var action = script(.compact, confirming: true)
        action.subjects = [.app]
        let reads = Mutex(0)
        rows.run(action) {
            reads.withLock { $0 += 1 }
            return [:]
        }
        #expect(asked.confirmed == 1)
        rows.confirms = { _ in reads.withLock { $0 } == 0 }
        rows.run(action) {
            reads.withLock { $0 += 1 }
            return [:]
        }
        await settle { !asked.huds.isEmpty }
        #expect(asked.huds == ["ran"], "it was confirmed before anything was read")
        #expect(reads.withLock { $0 } == 1)
    }

    @Test func aScriptWithRequiredArgumentsOpensSetupUnlessAllRequiredAreTyped() async throws {
        let rows = rows(stdout: "args: ")
        var requested: [SetupRequest] = []
        rows.beginSetup = { requested.append($0) }
        let deploy = script(.fullOutput, arguments: [
            ScriptArgument(placeholder: "Environment", optional: false),
            ScriptArgument(placeholder: "Region", optional: false),
        ])

        rows.typed = { "Deploy" }
        #expect(rows.open(.script(deploy), flags: []))
        #expect(requested.count == 1)
        #expect(requested.last?.arguments == nil)
        #expect(asked.windows.isEmpty)

        rows.typed = { "Deploy staging" }
        #expect(rows.open(.script(deploy), flags: []))
        #expect(requested.count == 2)
        #expect(requested.last?.arguments?["argument1"] as? String == "staging")
        #expect(asked.windows.isEmpty)

        rows.typed = { "Deploy staging us-east" }
        #expect(rows.open(.script(deploy), flags: []))
        await settle { !asked.windows.isEmpty }
        #expect(asked.windows == ["Deploy: args: staging,us-east"])
        #expect(requested.count == 2)
    }

    @Test func aScriptWithOnlyOptionalArgumentsRunsOnReturnAndOpensSetupOnTabOrHotkey() async throws {
        let rows = rows(stdout: "args: ")
        var requested: [SetupRequest] = []
        rows.beginSetup = { requested.append($0) }
        let optionalScript = script(.fullOutput, arguments: [
            ScriptArgument(placeholder: "Mode", optional: true),
        ])
        let plainScript = script(.compact)

        rows.typed = { "Deploy" }
        #expect(rows.open(.script(optionalScript), flags: []))
        await settle { !asked.windows.isEmpty }
        #expect(asked.windows == ["Deploy: args:"])
        #expect(requested.isEmpty)

        #expect(rows.handleKey(48, flags: [], on: .script(optionalScript)))
        #expect(requested.count == 1)
        #expect(!rows.handleKey(48, flags: [.shift], on: .script(optionalScript)))
        #expect(!rows.handleKey(48, flags: [], on: .script(plainScript)))
        #expect(!rows.handleKey(48, flags: [], on: .emojiSearch))

        rows.runFromHotkey(optionalScript)
        #expect(requested.count == 2)

        rows.runFromHotkey(plainScript)
        await settle { !asked.huds.isEmpty }
        #expect(asked.huds == ["args:"])
    }

    @Test func percentEncodedArgumentsAreEncodedOnceOnRunAndKeptRawWhenPreFillingSetup() async {
        let rows = rows(stdout: "args: ")
        var requested: [SetupRequest] = []
        rows.beginSetup = { requested.append($0) }
        let search = script(.fullOutput, arguments: [
            ScriptArgument(placeholder: "Query", optional: false, type: .text, percentEncoded: true),
            ScriptArgument(placeholder: "Filter", optional: false, type: .text, percentEncoded: false),
        ])

        rows.typed = { "Deploy \"hello world\"" }
        #expect(rows.open(.script(search), flags: []))
        #expect(requested.count == 1)
        #expect(requested.last?.arguments?["argument1"] as? String == "hello world", "setup prefill stays raw so submitting does not encode twice")
        #expect(asked.windows.isEmpty)

        rows.typed = { "Deploy \"hello world\" \"a&b\"" }
        #expect(rows.open(.script(search), flags: []))
        await settle { !asked.windows.isEmpty }
        #expect(asked.windows == ["Deploy: args: hello%20world,a&b"])
    }

    @Test func directExecutionResolvesDropdownTitlesAndOpensSetupForUnmatchedChoices() async {
        let rows = rows(stdout: "args: ")
        var requested: [SetupRequest] = []
        rows.beginSetup = { requested.append($0) }
        let deploy = script(.fullOutput, arguments: [
            ScriptArgument(
                placeholder: "Environment",
                optional: false,
                type: .dropdown,
                data: [
                    ScriptArgumentOption(title: "Staging", value: "stg"),
                    ScriptArgumentOption(title: "Production", value: "prod"),
                ]
            ),
            ScriptArgument(placeholder: "Target", optional: false),
        ])

        rows.typed = { "Deploy bogus api" }
        #expect(rows.open(.script(deploy), flags: []))
        #expect(requested.count == 1)
        #expect(requested.last?.arguments?["argument1"] == nil)
        #expect(requested.last?.arguments?["argument2"] as? String == "api")
        #expect(asked.windows.isEmpty)

        rows.typed = { "Deploy Production api" }
        #expect(rows.open(.script(deploy), flags: []))
        await settle { !asked.windows.isEmpty }
        #expect(asked.windows == ["Deploy: args: prod,api"])
        #expect(requested.count == 1)
    }
}
