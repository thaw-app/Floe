//
//  ThawUIWords+Permissions.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import SwiftUI
import ThawUI

nonisolated extension PermissionStrings {
    static let floe = PermissionStrings(
        optional: "Optional",
        granted: "Granted",
        grantAccess: "Grant Access",
        openSettings: "Open System Settings"
    )
}

nonisolated extension PermissionListStrings {
    static let floe = PermissionListStrings(
        status: .floe,
        waitingForAccess: "Waiting for access",
        // Never shown: no permission of Floe's asks for a file.
        chooseFile: "Choose…",
        waiting: LocalizedStringResource("Waiting…", bundle: .floe, comment: "Beside a permission while macOS asks for it.")
    )
}

extension Permission: PermissionRowPresentable {
    /// Already localized when the permission was made.
    var titleText: Text {
        Text(title)
    }

    var waitsAfterDecline: Bool {
        isWaitingForGrant && !awaitingPromptAnswer
    }

    var offersChoosingFileAgain: Bool {
        false
    }

    func rowSubtitle(grantedWhileShown _: Bool) -> Text {
        Text((try? AttributedString(markdown: rowSubtitle)) ?? AttributedString(rowSubtitle))
    }
}

extension PermissionLabel {
    init(permission: any PermissionPresentable, titleFont: ThawFont? = nil, badgePlacement: BadgePlacement = .adjacent) {
        self.init(permission: permission, strings: .floe, titleFont: titleFont, badgePlacement: badgePlacement)
    }
}

extension PermissionStatusControl {
    init(permission: any PermissionPresentable, layout: Layout = .inline) {
        self.init(permission: permission, strings: .floe, layout: layout)
    }
}

// MARK: - Onboarding

extension OnboardingPageLayout {
    static let floe = OnboardingPageLayout.fitted(width: ThawOnboardingWindowMetrics.width)
}

extension OnboardingLeaveButton {
    init(isReplay: Bool, quitHelp: Text, close: @escaping () -> Void) {
        self.init(
            isReplay: isReplay,
            closeTitle: Text("Close", bundle: .floe, comment: "The button that closes the welcome window when it was opened again from Settings."),
            quitTitle: Text("Quit \(AppInfo.displayName)", bundle: .floe, comment: "The placeholder is the name of this app."),
            quitHelp: quitHelp,
            close: close
        )
    }
}
