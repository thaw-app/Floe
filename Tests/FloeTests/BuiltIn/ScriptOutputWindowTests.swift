//
//  ScriptOutputWindowTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing

@MainActor
struct ScriptOutputWindowTests {
    /// The launcher opens it without making Floe the active app, so it has to show and take the keyboard while
    /// another app is active.
    @Test func theWindowShowsAndTakesTheKeyboardWhileAnotherAppIsActive() {
        let panel = ScriptOutputWindow.makePanel()
        #expect(!panel.hidesOnDeactivate)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.canBecomeKey)
    }
}
