//
//  InstalledApps.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Applications in the usual folders, for app pickers.
enum InstalledApps {
    static func list() -> [AppPickerValue.App] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", "\(home)/Applications"]
        return folders.flatMap { folder -> [AppPickerValue.App] in
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            return names.filter { $0.hasSuffix(".app") }.map { name in
                let path = "\(folder)/\(name)"
                return AppPickerValue.App(name: (name as NSString).deletingPathExtension, path: path, bundleId: Bundle(path: path)?.bundleIdentifier)
            }
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The app Raycast names for a quicklink: a path to an app, an app's name in the usual folders, or its bundle
    /// identifier. Nil when it is not on this Mac.
    static func choice(named name: String, among apps: @autoclosure () -> [AppPickerValue.App] = list()) -> AppChoice? {
        let path = name.hasPrefix("/")
            ? name
            : apps().first { $0.name == name || $0.bundleId == name }?.path ?? AppLookup.system.url(name)?.path
        guard let path, FileManager.default.fileExists(atPath: path) else { return nil }
        return PreferredApps.choice(forAppAt: URL(fileURLWithPath: path), installed: .system)
    }
}
