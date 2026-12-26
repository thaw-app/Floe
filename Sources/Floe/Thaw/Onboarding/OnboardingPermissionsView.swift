//
//  OnboardingPermissionsView.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3
//
//  Floe changes © 2026 René Jiménez, under the same license.
//
//  Ported to Floe from Thaw 3: its button never waits for a grant, because Floe works without any, and both
//  onboarding and recovery list every permission, the one menu bar search needs apart from the others.

import AppKit
import SwiftUI
import ThawUI

/// The permissions as one list, for onboarding and for the recovery screen shown when a grant went missing.
/// Each row grants its own permission; the page's button moves on whatever has been granted.
struct ThawPermissionsView: View {
    private let permissions: AppPermissions
    private let isReplay: Bool
    /// The button's title when this is the last page: recovery, which shows this page alone.
    private let finishTitle: String?
    private let trustURL: URL?
    private let onContinue: () -> Void
    private let onClose: () -> Void

    /// - Parameters:
    ///   - permissions: What is asked for, and what has been granted.
    ///   - isReplay: The welcome was opened again from Settings.
    ///   - finishTitle: The button's title when this page ends the flow; nil when a page follows.
    ///   - trustURL: The page that says what Floe can reach; nil leaves its link out.
    ///   - onContinue: Called once the user has finished with the step.
    ///   - onClose: Closes the window, for a welcome opened from Settings.
    init(permissions: AppPermissions, isReplay: Bool = false, finishTitle: String? = nil, trustURL: URL? = AppInfo.trustURL, onContinue: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.permissions = permissions
        self.isReplay = isReplay
        self.finishTitle = finishTitle
        self.trustURL = trustURL
        self.onContinue = onContinue
        self.onClose = onClose
    }

    /// The step's button. Without Accessibility Floe still works, so it moves on and says what is left out.
    static func continueTitle(state: AppPermissions.PermissionsState, finishTitle: String?) -> String {
        switch state {
        case .hasAll: finishTitle ?? String(localized: "Continue", bundle: .floe, comment: "The button that goes to the next page of the welcome window.")
        case .missing: String(localized: "Continue Without Accessibility", bundle: .floe, comment: "The button that leaves the permission step while Accessibility is not granted.")
        }
    }

    var body: some View {
        OnboardingPage(layout: .floe) {
            VStack(spacing: ThawSpacing.gutter) {
                OnboardingHeader(
                    title: Text("Allow access", bundle: .floe),
                    message: Text(
                        "The launcher and your extensions work without any of these. Nothing is asked until you click Grant Access, and the checks stay on your Mac.",
                        bundle: .floe
                    )
                )

                VStack(alignment: .leading, spacing: ThawSpacing.compact) {
                    groupTitle(Text("For menu bar search", bundle: .floe, comment: "Above the permission that menu bar search needs, in the welcome window."))
                    PermissionList(permissions: permissions.allPermissions.filter(\.isRequired), strings: .floe)
                    groupTitle(Text("For other features", bundle: .floe, comment: "Above the optional permissions in the welcome window."))
                        .padding(.top, ThawSpacing.base)
                    PermissionList(permissions: permissions.allPermissions.filter { !$0.isRequired }, strings: .floe)
                }

                if let trustURL {
                    Link(destination: trustURL) {
                        Text("See what Floe can reach", bundle: .floe, comment: "A link to the web page that lists what the app can reach on the Mac and over the network.")
                    }
                    .buttonStyle(.thawLink)
                    .font(ThawType.sublabel)
                    .foregroundStyle(.tint)
                }
            }
        } footer: {
            OnboardingLeaveButton(
                isReplay: isReplay,
                quitHelp: Text("Quit \(AppInfo.displayName) without granting access", bundle: .floe, comment: "The placeholder is the name of this app."),
                close: onClose
            )
            Spacer(minLength: ThawSpacing.base)
            OnboardingContinueButton(title: Text(verbatim: Self.continueTitle(state: permissions.permissionsState, finishTitle: finishTitle))) {
                // Preflight only: continuing must never raise a prompt.
                permissions.refreshPermissionsState()
                onContinue()
            }
        }
        .onAppear {
            // Preflight only: appearing must never raise a prompt.
            permissions.refreshPermissionsState()
        }
    }

    private func groupTitle(_ title: Text) -> some View {
        title
            .font(ThawType.sublabel.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.leading, ThawSpacing.inset)
            .accessibilityAddTraits(.isHeader)
    }
}
