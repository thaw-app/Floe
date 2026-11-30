//
//  SettingsPageHeader.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import SwiftUI
import ThawUI

/// Where a grouped form puts its first content, from the column's leading edge and from the bottom of
/// the titlebar; the pages that are not forms place theirs the same.
enum SettingsPageHeading {
    static let leadingMargin: CGFloat = 30
    static let topMargin: CGFloat = 20
}

extension View {
    /// A page's own controls, such as its switch, in the window's toolbar beside the page's name. Small and
    /// without the toolbar's glass, so a switch stands no taller than the name.
    func settingsPageControls(@ViewBuilder _ controls: () -> some View) -> some View {
        toolbar {
            ToolbarItem(placement: .primaryAction) {
                HStack(spacing: ThawSpacing.inset) {
                    controls()
                }
                .controlSize(.small)
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }
}
