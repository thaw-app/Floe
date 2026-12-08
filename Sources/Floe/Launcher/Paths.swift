//
//  Paths.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Where Floe's own files are: the app bundle, the runtime, Bun and the support folder.
nonisolated enum Paths {
    /// The checkout this binary was built from, or `FLOE_ROOT`. Only used when running unbundled (`swift run`)
    /// or when the override is set, so an installed app never depends on it.
    private static let checkout: URL = {
        if let override = ProcessInfo.processInfo.environment["FLOE_ROOT"] {
            return URL(fileURLWithPath: override)
        }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }()

    /// The runtime copied into the app at build time, when there is one.
    private static let bundledRuntime: URL? = Bundle.main.resourceURL
        .map { $0.appendingPathComponent("runtime") }
        .flatMap { FileManager.default.fileExists(atPath: $0.appendingPathComponent("host.ts").path) ? $0 : nil }

    static let isDevelopment = ProcessInfo.processInfo.environment["FLOE_ROOT"] != nil || bundledRuntime == nil

    /// The bundled runtime, or the checkout's in development and when the bundle has none.
    static let runtime: URL = {
        if !isDevelopment, let bundledRuntime {
            return bundledRuntime
        }
        return checkout.appendingPathComponent("runtime")
    }()

    static let host = runtime.appendingPathComponent("host.ts")

    static let support = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Floe")
    /// Where builds from before the rename to Floe kept everything.
    private static let legacySupport = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/LauncherProto")
    /// Extensions the user added.
    static let extensions = support.appendingPathComponent("Extensions")
    /// Per-extension storage, preferences and build cache, by extension name.
    static let data = support.appendingPathComponent("Data")
    /// Raycast-compatible script commands.
    static let scripts = support.appendingPathComponent("Scripts")
    /// The floating note's one note, for a notes app Floe can only send text to.
    static let scratchNote = support.appendingPathComponent("Scratch Note.md")

    /// Creates the support folders. Earlier builds kept per-extension data in "extensions", which on a
    /// case-insensitive volume is the same folder as "Extensions", so that data moves to "Data" first.
    static func prepareSupportFolders() {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: support.path), fileManager.fileExists(atPath: legacySupport.path) {
            try? fileManager.moveItem(at: legacySupport, to: support)
        }
        let names = (try? fileManager.contentsOfDirectory(atPath: support.path)) ?? []
        if !names.contains("Data"), names.contains("extensions") {
            try? fileManager.moveItem(at: support.appendingPathComponent("extensions"), to: data)
        }
        try? fileManager.createDirectory(at: data, withIntermediateDirectories: true)
        // Extensions may keep tokens here. The folder stays in backups so their data comes back with a restore.
        PrivateStorage.restrict(data, to: 0o700)
        try? fileManager.createDirectory(at: extensions, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: scripts, withIntermediateDirectories: true)
    }

    /// The checkout's sample extensions, listed only while developing.
    static let developmentExtensions: URL? = isDevelopment ? checkout.appendingPathComponent("extensions") : nil
    /// Extensions the Raycast app has installed. Read-only: builds and storage go to our own support folder.
    static let raycastExtensions = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/raycast/extensions")

    /// The Bun shipped inside the app, else `FLOE_BUN`, else the first one on PATH (for `swift run`).
    static let bun: String? = {
        let environment = ProcessInfo.processInfo.environment
        let onPath = (environment["PATH"] ?? "").split(separator: ":").map { URL(fileURLWithPath: String($0)).appendingPathComponent("bun").path }
        return ([runtime.appendingPathComponent("bin/bun").path, environment["FLOE_BUN"]].compactMap(\.self) + onPath)
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    static var isBunBundled: Bool {
        bun == runtime.appendingPathComponent("bin/bun").path
    }
}
