//
//  SystemRowsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing

/// System commands and SSH hosts as a row owner, with music and connections that only write down what was asked.
@MainActor
struct SystemRowsTests {
    private let asked = CallLog()
    private let rows = SystemRows()

    init() {
        let asked = asked
        rows.host = RowHost(showHUD: { asked.note("hud: \($0)") }, leave: { asked.note("leave") })
        rows.controlMusic = { asked.note("music: \($0)") }
        rows.sshConnector = SSHConnector(
            bundleIdentifier: { _ in nil },
            takesSSHLinks: { _ in false },
            systemTerminal: { nil },
            open: { _ in asked.note("open") },
            runScript: { _ in
                asked.note("script")
                return .text("")
            }
        )
    }

    @Test func aMusicCommandLeavesTheLauncherAndControlsTheMusic() {
        #expect(rows.open(.system(.playPause), flags: []))
        #expect(rows.open(.system(.nextTrack), flags: []))
        #expect(asked.all == ["leave", "music: \(MusicCommand.playPause)", "leave", "music: \(MusicCommand.nextTrack)"])
    }

    @Test func pasteLatestScreenshotLeavesTheLauncherAndAsksTheScreenshots() {
        rows.pasteLatestScreenshot = { [asked] in asked.note("paste latest") }
        #expect(rows.open(.system(.pasteLatestScreenshot), flags: []))
        #expect(asked.all == ["leave", "paste latest"])
    }

    @Test func pasteSequentiallyLeavesTheLauncherAndAsksForTheNextCopy() {
        rows.pasteSequentially = { [asked] in asked.note("paste next") }
        #expect(rows.open(.system(.pasteSequentially), flags: []))
        #expect(asked.all == ["leave", "paste next"])
        #expect(LauncherModel.hotkeyItems.map(\.id).contains(RootItem.system(.pasteSequentially).id), "a hotkey runs it from any app")
    }

    @Test func translateSelectionLeavesTheLauncherSoTheAppInFrontIsTheOneRead() {
        rows.translateSelection = { [asked] in asked.note("translate") }
        #expect(rows.open(.system(.translateSelection), flags: []))
        #expect(asked.all == ["leave", "translate"])
        #expect(SystemCommand.translateSelection.confirmation == nil)
        #expect(LauncherModel.hotkeyItems.map(\.id).contains(RootItem.system(.translateSelection).id), "a hotkey runs it from any app")
    }

    @Test func goingBackToThePreviousOutputLeavesTheLauncherAndSaysWhereSoundGoes() {
        rows.switchOutput = { [asked] in
            asked.note("switch")
            return "Sound plays through Kitchen"
        }
        #expect(rows.open(.system(.previousSoundOutput), flags: []))
        #expect(asked.all == ["leave", "switch", "hud: Sound plays through Kitchen"])
        #expect(LauncherModel.hotkeyItems.map(\.id).contains(RootItem.system(.previousSoundOutput).id), "a hotkey runs it from any app")
    }

    @Test func keepAwakeIsFlippedOrGivenAnEndAndSaysSo() {
        rows.awake.environment = KeepAwakeEnvironment(
            hold: { [asked] _ in
                asked.note("hold")
                return { asked.note("let go") }
            },
            wait: { [asked] seconds, _ in
                asked.note("wait \(Int(seconds))")
                return { asked.note("wait off") }
            }
        )
        let item = RootItem.awake(.start(.after(7200)))
        #expect(rows.returnTitle(for: item) == "Keep Awake")
        #expect(rows.open(item, flags: []))
        #expect(asked.all.dropLast() == ["leave", "wait 7200", "hold"])
        #expect(asked.all.last?.hasPrefix("hud: Keeping your Mac awake until ") == true)
        #expect(rows.open(.system(.toggleKeepAwake), flags: []))
        #expect(asked.all.suffix(4) == ["leave", "wait off", "let go", "hud: Your Mac can sleep again"])
        #expect(rows.open(item, flags: []))
        let stop = RootItem.awake(.stop(.never))
        #expect(rows.returnTitle(for: stop) == "Stop Keeping Awake")
        #expect(rows.open(stop, flags: []))
        #expect(asked.all.suffix(4) == ["leave", "wait off", "let go", "hud: Your Mac can sleep again"])
    }

    @Test func copyTextUnderPointerLeavesTheLauncherBeforeItReads() async {
        let asked = asked
        rows.pointerText = PointerText.Environment(
            isTrusted: { true },
            pointer: { .zero },
            read: { _ in .found("Disk not ejected") },
            copy: { asked.note("copy: \($0)") }
        )
        #expect(rows.open(.system(.copyPointerText), flags: []))
        for _ in 0 ..< 1000 where asked.all.count < 3 {
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(asked.all == ["leave", "copy: Disk not ejected", "hud: Copied the text"])
        #expect(LauncherModel.hotkeyItems.map(\.id).contains(RootItem.system(.copyPointerText).id), "a hotkey runs it from any app")
    }

    @Test func connectingToAHostWithNoTerminalSaysToChooseOne() async {
        let host = SSHHost(alias: "box")
        #expect(rows.returnTitle(for: .sshHost(host, terminal: nil)) == "Connect")
        #expect(rows.open(.sshHost(host, terminal: nil), flags: []))
        for _ in 0 ..< 1000 where asked.all.count < 2 {
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(asked.all == ["leave", "hud: \(SSHConnection.noTerminalNotice)"])
    }

    @Test func aHostsMenuOffersItsCopies() {
        let host = SSHHost(alias: "box")
        #expect(rows.actions(for: .sshHost(host, terminal: nil))?.compactMap { $0?.title } == ["Copy Host Name", "Copy SSH Command"])
    }

    @Test func aPunktoRowLeavesTheLauncherAndSaysWhenPunktoIsGone() {
        rows.performPunkto = { action in
            asked.note("punkto: \(action.rawValue)")
            return switch action {
            case .show: .opened
            case .hide: .notInstalled
            case .toggle: .notOpened
            }
        }
        #expect(rows.open(.punkto(.show), flags: []))
        #expect(rows.open(.punkto(.hide), flags: []))
        #expect(rows.open(.punkto(.toggle), flags: []))
        #expect(asked.all == [
            "leave", "punkto: show",
            "leave", "punkto: hide", "hud: Punkto isn't installed",
            "leave", "punkto: toggle", "hud: Punkto didn't open",
        ])
    }

    @Test func aRowThatIsNotTheSystemsIsLeftToOthers() {
        #expect(!rows.open(.emojiSearch, flags: []))
        #expect(rows.returnTitle(for: .system(.playPause)) == nil)
        #expect(rows.actions(for: .system(.playPause)) == nil)
        #expect(asked.all.isEmpty)
    }
}
