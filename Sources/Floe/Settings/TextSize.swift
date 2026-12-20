//
//  TextSize.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import SwiftUI
import ThawUI

extension ThawTextSize {
    var title: String {
        switch self {
        case .small: String(localized: "Small", bundle: .floe, comment: "A text size for the whole app: one point under the default.")
        case .default: String(localized: "Default", bundle: .floe, comment: "A text size for the whole app: the size macOS draws text at.")
        case .large: String(localized: "Large", bundle: .floe, comment: "A text size for the whole app: two points over the default.")
        case .extraLarge: String(localized: "Extra Large", bundle: .floe, comment: "A text size for the whole app: the largest.")
        }
    }
}

extension View {
    /// Draws a hosted window's text at the size chosen in Settings, and at each new choice. AppKit hosting gives a
    /// window a new environment, so it goes on each hosting root.
    func heldToTextSize(_ settings: AppSettings = .shared) -> some View {
        modifier(HeldToTextSize(settings: settings))
    }
}

private struct HeldToTextSize: ViewModifier {
    @ObservedObject var settings: AppSettings

    func body(content: Content) -> some View {
        content.thawTextSize(settings.textSize)
    }
}
