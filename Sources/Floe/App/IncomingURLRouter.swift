//
//  IncomingURLRouter.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// Owns the app's one handler for `floe://` links and hands each to what waits on it, by host.
/// Any app can open such a link, so a receiver checks it against a request of its own.
final class IncomingURLRouter: NSObject {
    static let shared = IncomingURLRouter(
        appearance: { ThawAppearanceFollower.shared.receive($0) },
        oauth: { OAuthBroker.shared.complete(url: $0) }
    )

    /// Where a Raycast link goes when Raycast is not installed to take it: the launcher, which runs the command it
    /// names. Set by install, once the launcher is up.
    var runInFloe: (URL) -> Void = { _ in /* A link that comes before the launcher is up is dropped. */ }

    private let oauthIsParked: Bool
    private let appearance: (URL) -> Void
    private let oauth: (URL) -> Void
    private let openInRaycast: (URL) -> Bool

    /// Injects URL consumers without registering a system handler or beginning appearance tracking.
    init(
        oauthIsParked: Bool = OAuthBroker.isParked,
        appearance: @escaping (URL) -> Void,
        oauth: @escaping (URL) -> Void,
        openInRaycast: @escaping (URL) -> Bool = IncomingURLRouter.openInRaycast
    ) {
        self.oauthIsParked = oauthIsParked
        self.appearance = appearance
        self.oauth = oauth
        self.openInRaycast = openInRaycast
    }

    /// Registers URL delivery, and starts following Thaw's appearance. runInFloe takes the Raycast links Raycast
    /// is not installed to take.
    func install(runInFloe: @escaping (URL) -> Void) {
        self.runInFloe = runInFloe
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:_:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
        // Thaw's answer comes back through the handler, so the follower asks only once it is in place.
        ThawAppearanceFollower.shared.start()
        // Floe starting: a sign-in cut short by a crash may still hold Raycast's return addresses.
        Task { await RedirectSchemeClaim.shared.restoreAfterCrash() }
    }

    /// Ignores malformed Apple events before applying the scheme and host routing checks.
    @objc private func handleGetURLEvent(_ event: NSAppleEventDescriptor?, _: NSAppleEventDescriptor?) {
        guard let urlString = event?.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: urlString)
        else { return }
        route(url)
    }

    /// Thaw's appearance answer and, unless sign-in is parked, the browser's return. A Raycast link that is not a
    /// sign-in's return goes on to Raycast, or to the launcher when Raycast is not installed. Any other link does nothing.
    func route(_ url: URL) {
        switch IncomingLink(url: url, oauthIsParked: oauthIsParked) {
        case .oauth:
            oauth(url)
        case .thawAppearance:
            appearance(url)
        case .raycast:
            if !openInRaycast(url) {
                runInFloe(url)
            }
        case .ignored:
            break
        }
    }

    /// Hands the link to Raycast. False when Raycast is not installed.
    nonisolated static func openInRaycast(_ url: URL) -> Bool {
        guard let raycast = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.raycast.macos") else { return false }
        NSWorkspace.shared.open([url], withApplicationAt: raycast, configuration: NSWorkspace.OpenConfiguration())
        return true
    }
}
