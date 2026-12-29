//
//  KeyCombinationTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Testing
import ThawUI

/// What ThawUI's own tests leave out, and the labels that hold Floe's word for the space bar.
struct KeyCombinationTests {
    private static nonisolated let flags: [(Modifiers, NSEvent.ModifierFlags, CGEventFlags)] = [
        (.control, .control, .maskControl),
        (.option, .option, .maskAlternate),
        (.shift, .shift, .maskShift),
        (.command, .command, .maskCommand),
    ]

    @Test(arguments: flags)
    func eachModifierIsItsOwnSystemFlag(modifier: Modifiers, appKit: NSEvent.ModifierFlags, coreGraphics: CGEventFlags) {
        #expect(modifier.nsEventFlags == appKit)
        #expect(modifier.cgEventFlags == coreGraphics)
    }

    @Test func theKeypadFlagIsNoModifier() {
        #expect(Modifiers(nsEventFlags: [.numericPad]).isEmpty)
    }

    @Test(arguments: [(KeyCode.space, "Space"), (.upArrow, "↑"), (.keypad0, "0\u{20E3}")])
    func aKeyIsNamedWithFloesWords(key: KeyCode, label: String) {
        #expect(key.stringValue == label)
    }

    @Test func displayValueShowsModifiersThenTheKey() {
        #expect(KeyCombination(key: .space, modifiers: [.control, .option]).displayValue == "⌃⌥ Space")
    }
}
