//
//  ExtensionStore+Updates.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import Foundation

/// Which installed extensions have a newer version, and updating them all.
extension ExtensionStore {
    /// The extensions installed from the store, by name. The folder is read off the main actor.
    @concurrent
    nonisolated static func installedNames(in root: URL = Paths.extensions) async -> Set<String> {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return Set(folders.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("package.json").path) }.map(\.lastPathComponent))
    }

    /// The installed extensions, or nil when one was installed, updated or removed during the read, whose answer
    /// may be from before.
    func installedNamesUnlessChanged(in root: URL = Paths.extensions) async -> Set<String>? {
        let changes = installChanges
        let names = await Self.installedNames(in: root)
        return installChanges == changes ? names : nil
    }

    /// The extensions Raycast has installed, by the names in their manifests: Raycast names its folders by an ID.
    @concurrent
    nonisolated static func raycastNames(in root: URL = Paths.raycastExtensions) async -> Set<String> {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return Set(folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("package.json")),
                  let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            return manifest["name"] as? String
        })
    }

    /// Reads Raycast's installed extensions again, or forgets them while Floe leaves Raycast's folder alone.
    func readRaycastInstalls(including: Bool) async {
        let names = including ? await Self.raycastNames() : []
        // A read the switch overtook leaves the write to the one that replaced it.
        guard !Task.isCancelled else { return }
        inRaycast = names
    }

    /// Asks whether one extension has a newer version, and keeps the answer in updates. An answer about an older
    /// copy, or one a later check overtook, is dropped; one GitHub didn't answer for goes in unchecked.
    @discardableResult
    func checkForUpdate(_ name: String, refreshing: Bool = false) async -> Bool {
        let changes = installChanges[name, default: 0]
        let check = latestChecks[name, default: 0] + 1
        latestChecks[name] = check
        let answer = if let updateCheck { await updateCheck(name) } else { await hasUpdate(name, refreshing: refreshing) }
        guard installChanges[name, default: 0] == changes, latestChecks[name] == check else { return updates.contains(name) }
        guard let hasOne = answer else {
            unchecked.insert(name)
            return updates.contains(name)
        }
        unchecked.remove(name)
        if hasOne {
            updates.insert(name)
        } else {
            updates.remove(name)
        }
        return hasOne
    }

    /// Checks each of these extensions, a few at a time: without a token GitHub answers 60 requests an hour. Asked
    /// for, so GitHub is asked again rather than trusted from earlier in the session.
    /// Names asked for while a run is under way join it, and one the run already checked is not asked again.
    func checkForUpdates(of names: some Collection<String>, atOnce: Int = 4) async {
        queuedChecks.formUnion(names)
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        defer {
            isCheckingUpdates = false
            queuedChecks = []
        }
        var checked: Set<String> = []
        while case let next = queuedChecks.subtracting(checked), !next.isEmpty {
            checked.formUnion(next)
            for batch in next.sorted().chunks(ofCount: atOnce) {
                await withTaskGroup { group in
                    for name in batch {
                        group.addTask { await self.checkForUpdate(name, refreshing: true) }
                    }
                }
            }
        }
    }

    /// Updates every extension known to have a newer version, one after another. One removed in the meantime is
    /// left out, and each failure is kept, so the last update cannot hide an earlier one.
    func updateAll() async {
        guard !isUpdatingAll else { return }
        isUpdatingAll = true
        defer { isUpdatingAll = false }
        var failures: [String] = []
        for name in updates.sorted() {
            guard isInstalled(name) else {
                updates.remove(name)
                continue
            }
            // Being updated already, from its own button, which reports its own failure.
            guard !busy.contains(name) else { continue }
            if let failure = await update(name) {
                failures.append("\(name): \(failure)")
            }
        }
        if !failures.isEmpty {
            error = failures.joined(separator: "\n")
        }
    }
}
