//
//  BrowserProfiles.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// One of several profiles of a browser that opens a link in the profile it is told.
nonisolated struct BrowserProfile: Hashable, Sendable {
    /// The browser, as its bundle identifier.
    let browser: String
    /// The profile's folder, which is what the browser is told.
    let directory: String
    /// The name the user gave it.
    let name: String

    /// What the browser is started with to open the link in this profile.
    func arguments(for url: URL) -> [String] {
        ["--profile-directory=\(directory)", url.absoluteString]
    }

    /// Opens the link in the profile. Arguments reach only an app that is starting, so a second instance is asked
    /// for: when the browser already runs, Chromium's second instance hands its arguments to the first and ends.
    static let open: @Sendable (URL, URL, BrowserProfile) -> Void = { url, application, profile in
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = profile.arguments(for: url)
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: application, configuration: configuration) { _, error in
            // The browser did not start, so the link goes where any other would.
            if error != nil {
                NSWorkspace.shared.open(url)
            }
        }
    }
}

/// What a Chromium browser says about its profiles, in the Local State file beside their folders.
nonisolated struct BrowserProfiles: Equatable, Sendable {
    /// Each profile's name, by its folder.
    private(set) var names: [String: String] = [:]
    /// The folder of the profile used last.
    private(set) var lastUsed: String?

    /// Nothing for a file that is missing, or is not what a Chromium browser writes.
    init(_ data: Data?) {
        guard let data, let listing = (try? JSONDecoder().decode(LocalState.self, from: data))?.profile else { return }
        names = (listing.entries ?? [:]).reduce(into: [:]) { names, entry in
            names[entry.key] = entry.value.name.flatMap { $0.isEmpty ? nil : $0 } ?? entry.key
        }
        lastUsed = listing.lastUsed
    }

    /// The profile in a folder, when the browser lists it and has another: with one there is nothing to tell apart.
    /// A folder the browser no longer lists is one it is removing, and naming it would bring it back.
    func profile(in directory: String, of browser: String) -> BrowserProfile? {
        guard names.count > 1, let name = names[directory] else { return nil }
        return BrowserProfile(browser: browser, directory: directory, name: name)
    }
}

/// The part of a Local State file that Floe reads.
private nonisolated struct LocalState: Decodable {
    let profile: ProfileList?
}

private nonisolated struct ProfileList: Decodable {
    struct Entry: Decodable {
        let name: String?
    }

    let entries: [String: Entry]?
    let lastUsed: String?

    private enum CodingKeys: String, CodingKey {
        case entries = "info_cache"
        case lastUsed = "last_used"
    }
}
