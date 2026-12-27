//
//  AccessibilitySettingsPane.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3
//
//  Floe changes © 2026 René Jiménez, under the same license.
//
//  Ported to Floe from Thaw 3: the system calls are made directly instead of through ThawAX, and the words
//  before macOS 27.3 are the ones Floe already had. AccessibilityNotice is Floe's.

import ApplicationServices
import Foundation

// MARK: - AccessibilitySettingsPane

/// The System Settings list that holds the Accessibility grant: System & App Protection Override from macOS 27.3,
/// where the grant can be limited to chosen apps.
nonisolated enum AccessibilitySettingsPane {
    case accessibility
    case protectionOverride

    /// Opens whichever list holds the grant: macOS 27.3 kept the anchor and gave the assistive apps' list a new one.
    static let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

    static func current(on version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> Self {
        (version.majorVersion, version.minorVersion) >= (27, 3) ? .protectionOverride : .accessibility
    }

    /// Whether asking for the grant shows a prompt. From macOS 27.3 the person adds the app to the list by hand.
    var showsPrompt: Bool {
        self == .accessibility
    }

    /// What the permission is called wherever Floe names it.
    var name: String {
        switch self {
        case .accessibility: String(localized: "Accessibility", bundle: .floe, comment: "The macOS permission named Accessibility.")
        case .protectionOverride: SettingsText.protectionOverride.systemSettings
        }
    }

    /// The permission in the settings search, which keeps finding it by the name it had before.
    var searchTitle: String {
        self == .protectionOverride ? "\(name) (\(Self.accessibility.name))" : name
    }

    /// Words that find the Privacy & Security pane by the name of its list. Accessibility is a pane of its own.
    var privacyKeywords: [String] {
        self == .protectionOverride ? [name.lowercased()] : []
    }

    /// Trusted for every app. The searches read every app's menus and windows, so a grant limited to chosen apps
    /// doesn't count.
    static var isGranted: Bool {
        AXIsProcessTrusted() && grantsAllApps
    }

    /// In the list, but limited to chosen apps: macOS still reports it as trusted.
    static var isLimited: Bool {
        AXIsProcessTrusted() && !grantsAllApps
    }

    /// The 27.3 check that passes only with Control Your Entire Mac and All Apps. The key isn't in the SDK yet.
    private static var grantsAllApps: Bool {
        guard current() == .protectionOverride else { return true }
        return AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionTargetBundleIdentifier": "*"] as CFDictionary)
    }

    /// What the permissions list says after a decline, naming what System Settings shows.
    func declinedHint(appName: String = AppInfo.displayName, text: (SettingsText) -> String = { $0.systemSettings }) -> String {
        switch self {
        case .accessibility:
            String(
                localized: "Turn on \(appName) in Privacy & Security › Accessibility.",
                bundle: .floe,
                comment: "Shown after the Accessibility request went unanswered. The placeholder is the name of this app; Privacy & Security and Accessibility are names in System Settings."
            )
        case .protectionOverride:
            String(
                localized: "In \(Self.overrideList(text)), click +, choose \(appName), then \(text(.overrideProtections)). In macOS's warning, click OK on each item, then \(text(.allowOverride)).",
                bundle: .floe,
                comment: "Shown while System Settings is open to add the app. The placeholders are a list in System Settings, the name of this app, a button in System Settings, and a button in macOS's warning."
            )
        }
    }

    /// What the permissions list says while the grant is limited to chosen apps.
    static func limitedHint(appName: String = AppInfo.displayName, text: (SettingsText) -> String = { $0.systemSettings }) -> String {
        String(
            localized: "\(appName) can control only some apps. In \(overrideList(text)), click ⓘ next to \(appName) and turn on \(text(.controlEntireMac)).",
            bundle: .floe,
            comment: "The placeholders are the name of this app, a list in System Settings, the name of this app again, and a switch in System Settings."
        )
    }

    private static func overrideList(_ text: (SettingsText) -> String) -> String {
        "\(text(.privacyAndSecurity)) › \(text(.protectionOverride))"
    }
}

// MARK: - SettingsText

/// Words System Settings shows from macOS 27.3, read from its Privacy & Security section in the person's language,
/// so what Floe says matches the screen.
nonisolated enum SettingsText: CaseIterable {
    case privacyAndSecurity
    case protectionOverride
    case overrideProtections
    case allowOverride
    case controlEntireMac

    private static let privacySection = Bundle(path: "/System/Library/ExtensionKit/Extensions/SecurityPrivacyExtension.appex")

    var systemSettings: String {
        let found = Self.privacySection?.localizedString(forKey: key, value: "", table: table)
        guard let found, !found.isEmpty, found != key else { return fallback }
        return found
    }

    private var key: String {
        switch self {
        case .privacyAndSecurity: "CFBundleDisplayName"
        case .protectionOverride: "ACCESSIBILITY"
        case .overrideProtections: "ACCESSIBILITY_ADD_BYPASS"
        case .allowOverride: "ACCESSIBILITY_BYPASS_ALLOW"
        case .controlEntireMac: "ACCESSIBILITY_DESTINATIONS_GLOBAL_SWITCH"
        }
    }

    private var table: String {
        self == .privacyAndSecurity ? "InfoPlist" : "Localizable"
    }

    /// Used when this macOS doesn't have the key.
    private var fallback: String {
        switch self {
        case .privacyAndSecurity: String(localized: "Privacy & Security (System Settings)", defaultValue: "Privacy & Security", bundle: .floe, comment: "The name of a pane of System Settings.")
        case .protectionOverride: String(localized: "System & App Protection Override", bundle: .floe, comment: "The name of a list in Privacy & Security in System Settings, from macOS 27.3.")
        case .overrideProtections: String(localized: "Override System Protections", bundle: .floe, comment: "A button in System Settings, from macOS 27.3.")
        case .allowOverride: String(localized: "Allow System & App Protection Override", bundle: .floe, comment: "A button in a warning macOS shows, from macOS 27.3.")
        case .controlEntireMac: String(localized: "Control Your Entire Mac and All Apps", bundle: .floe, comment: "A switch in System Settings, from macOS 27.3.")
        }
    }
}

// MARK: - AccessibilityNotice

/// What Floe says where a feature needs the permission, by the name this version of macOS gives it.
nonisolated enum AccessibilityNotice: CaseIterable {
    case off
    case menuBarRow
    case menuBarCaption
    case menusRow
    case menusCaption
    case windowsRow
    case manageWindows
    case moveWindows
    case selectedText
    case pointerText
    case snippets
    case continueWithout

    func text(on pane: AccessibilitySettingsPane = .current()) -> String {
        switch pane {
        case .accessibility: accessibilityText
        case .protectionOverride: overrideText
        }
    }

    private var accessibilityText: String {
        switch self {
        case .off: String(localized: "Accessibility is off", bundle: .floe)
        case .menuBarRow: String(localized: "Floe needs Accessibility to list your menu bar items", bundle: .floe, comment: "Accessibility is the name of a permission in System Settings.")
        case .menuBarCaption: String(localized: "Floe needs Accessibility to list your menu bar items.", bundle: .floe)
        case .menusRow: String(localized: "Floe needs Accessibility to read the menus of the app in front", bundle: .floe, comment: "Accessibility is the name of a permission in System Settings.")
        case .menusCaption: String(localized: "Floe needs Accessibility to read the menus of the app in front.", bundle: .floe)
        case .windowsRow: String(localized: "Floe needs Accessibility to list your windows", bundle: .floe, comment: "Accessibility is the name of a permission in System Settings.")
        case .manageWindows: String(localized: "Floe needs Accessibility access to manage windows. Turn it on in System Settings.", bundle: .floe)
        case .moveWindows: String(localized: "Moving windows needs Accessibility access. Turn it on in System Settings.", bundle: .floe)
        case .selectedText: String(localized: "Getting the selected text needs Accessibility access. Turn it on under System Settings › Privacy & Security › Accessibility.", bundle: .floe)
        case .pointerText: String(localized: "Copying the text under the pointer needs Accessibility access. Turn it on in System Settings.", bundle: .floe, comment: "Accessibility is the name of a permission in System Settings.")
        case .snippets: String(localized: "Type a snippet's keyword in any app and Floe replaces it with the snippet. Needs Accessibility. Password fields are skipped.", bundle: .floe)
        case .continueWithout: String(localized: "Continue Without Accessibility", bundle: .floe, comment: "The button that leaves the permission step while Accessibility is not granted.")
        }
    }

    /// The person adds Floe to the list with its + button, so these say add where the others say turn on.
    private var overrideText: String {
        let name = AccessibilitySettingsPane.protectionOverride.name
        return switch self {
        case .off: String(localized: "\(name) is off", bundle: .floe, comment: "The placeholder is the name of a permission, such as System & App Protection Override.")
        case .menuBarRow: String(localized: "Floe needs \(name) to list your menu bar items", bundle: .floe, comment: "The placeholder is the name of a permission, such as System & App Protection Override.")
        case .menuBarCaption: String(localized: "Floe needs \(name) to list your menu bar items.", bundle: .floe, comment: "The placeholder is the name of a permission, such as System & App Protection Override.")
        case .menusRow: String(localized: "Floe needs \(name) to read the menus of the app in front", bundle: .floe, comment: "The placeholder is the name of a permission, such as System & App Protection Override.")
        case .menusCaption: String(localized: "Floe needs \(name) to read the menus of the app in front.", bundle: .floe, comment: "The placeholder is the name of a permission, such as System & App Protection Override.")
        case .windowsRow: String(localized: "Floe needs \(name) to list your windows", bundle: .floe, comment: "The placeholder is the name of a permission, such as System & App Protection Override.")
        case .manageWindows: String(localized: "Floe needs \(name) to manage windows. Add Floe to it in System Settings › Privacy & Security.", bundle: .floe, comment: "The placeholder is the name of a permission, such as System & App Protection Override.")
        case .moveWindows: String(localized: "Moving windows needs \(name). Add Floe to it in System Settings › Privacy & Security.", bundle: .floe, comment: "The placeholder is the name of a permission, such as System & App Protection Override.")
        case .selectedText: String(localized: "Getting the selected text needs \(name). Add Floe to it in System Settings › Privacy & Security.", bundle: .floe, comment: "The placeholder is the name of a permission, such as System & App Protection Override.")
        case .pointerText: String(localized: "Copying the text under the pointer needs \(name). Add Floe to it in System Settings › Privacy & Security.", bundle: .floe, comment: "The placeholder is the name of a permission, such as System & App Protection Override.")
        case .snippets: String(localized: "Type a snippet's keyword in any app and Floe replaces it with the snippet. Needs \(name). Password fields are skipped.", bundle: .floe, comment: "The placeholder is the name of a permission, such as System & App Protection Override.")
        // The name is too long for a button.
        case .continueWithout: String(localized: "Continue Without Access", bundle: .floe, comment: "The button that leaves the permission step while System & App Protection Override is not granted.")
        }
    }
}
