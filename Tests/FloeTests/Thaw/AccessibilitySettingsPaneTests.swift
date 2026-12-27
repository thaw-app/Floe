//
//  AccessibilitySettingsPaneTests.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3
//
//  Floe changes © 2026 René Jiménez, under the same license.
//
//  The version, hint and system word cases come from Thaw 3; the notices and names are Floe's.

@testable import Floe
import Foundation
import Testing

struct AccessibilitySettingsPaneTests {
    private static func pane(_ major: Int, _ minor: Int) -> AccessibilitySettingsPane {
        .current(on: OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0))
    }

    private static func label(_ text: SettingsText) -> String {
        switch text {
        case .privacyAndSecurity: "P"
        case .protectionOverride: "O"
        case .overrideProtections: "B"
        case .allowOverride: "W"
        case .controlEntireMac: "E"
        }
    }

    @Test func macOS273MovesTheGrantToProtectionOverride() {
        #expect(Self.pane(26, 5) == .accessibility)
        #expect(Self.pane(27, 2) == .accessibility)
        #expect(Self.pane(27, 3) == .protectionOverride)
        #expect(Self.pane(28, 0) == .protectionOverride)
    }

    @Test func askingShowsAPromptOnlyBeforeMacOS273() {
        #expect(Self.pane(27, 2).showsPrompt)
        #expect(!Self.pane(27, 3).showsPrompt)
    }

    @Test func thePermissionIsNamedAsSystemSettingsNamesIt() {
        #expect(AccessibilitySettingsPane.accessibility.name == "Accessibility")
        #expect(AccessibilitySettingsPane.protectionOverride.name == SettingsText.protectionOverride.systemSettings)
        #expect(AccessibilitySettingsPane.accessibility.searchTitle == "Accessibility")
        #expect(AccessibilitySettingsPane.protectionOverride.searchTitle == "\(AccessibilitySettingsPane.protectionOverride.name) (Accessibility)")
        #expect(AccessibilitySettingsPane.accessibility.privacyKeywords.isEmpty)
        #expect(AccessibilitySettingsPane.protectionOverride.privacyKeywords == [AccessibilitySettingsPane.protectionOverride.name.lowercased()])
    }

    @Test func theHintsUseTheWordsOfSystemSettings() {
        #expect(AccessibilitySettingsPane.accessibility.declinedHint(appName: "Floe", text: Self.label) == "Turn on Floe in Privacy & Security › Accessibility.")
        #expect(AccessibilitySettingsPane.protectionOverride.declinedHint(appName: "Floe", text: Self.label)
            == "In P › O, click +, choose Floe, then B. In macOS's warning, click OK on each item, then W.")
        #expect(AccessibilitySettingsPane.limitedHint(appName: "Floe", text: Self.label)
            == "Floe can control only some apps. In P › O, click ⓘ next to Floe and turn on E.")
    }

    @Test(arguments: SettingsText.allCases)
    func aWordOfSystemSettingsIsNeverEmptyOrALookupKey(text: SettingsText) {
        let word = text.systemSettings
        #expect(!word.isEmpty)
        #expect(word.uppercased() != word, "\(word) looks like a lookup key")
    }

    /// Word for word: these are the keys their translations are found by.
    @Test func beforeMacOS273TheNoticesReadAsTheyDid() {
        #expect(AccessibilityNotice.allCases.map { $0.text(on: .accessibility) } == [
            "Accessibility is off",
            "Floe needs Accessibility to list your menu bar items",
            "Floe needs Accessibility to list your menu bar items.",
            "Floe needs Accessibility to read the menus of the app in front",
            "Floe needs Accessibility to read the menus of the app in front.",
            "Floe needs Accessibility to list your windows",
            "Floe needs Accessibility access to manage windows. Turn it on in System Settings.",
            "Moving windows needs Accessibility access. Turn it on in System Settings.",
            "Getting the selected text needs Accessibility access. Turn it on under System Settings › Privacy & Security › Accessibility.",
            "Copying the text under the pointer needs Accessibility access. Turn it on in System Settings.",
            "Type a snippet's keyword in any app and Floe replaces it with the snippet. Needs Accessibility. Password fields are skipped.",
            "Continue Without Accessibility",
        ])
    }

    @Test(arguments: AccessibilityNotice.allCases)
    func fromMacOS273NoNoticeSaysAccessibility(notice: AccessibilityNotice) {
        let text = notice.text(on: .protectionOverride)
        #expect(!text.contains("Accessibility"))
        #expect(notice == .continueWithout ? text == "Continue Without Access" : text.contains(AccessibilitySettingsPane.protectionOverride.name))
    }
}
