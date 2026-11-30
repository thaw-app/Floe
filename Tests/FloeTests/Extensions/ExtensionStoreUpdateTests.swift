//
//  ExtensionStoreUpdateTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

/// An update fetches a fresh copy, says why it failed, and asks again whether a newer version is out.
@MainActor
struct ExtensionStoreUpdateTests {
    private let store = ExtensionStore()

    @Test func anUpdateThatFailsSaysWhyAndKeepsItsPlace() async {
        store.freshCopy = { _ in throw ExtensionStore.StoreFailure(message: "GitHub is down") }
        store.updateCheck = { _ in true }
        let failure = await store.update("alpha")
        #expect(failure == "GitHub is down")
        #expect(store.error == "GitHub is down")
        #expect(store.updates == ["alpha"], "still out of date")
        #expect(store.busy.isEmpty)
        #expect(store.installChanges["alpha"] == 1, "a check begun before the attempt is not kept")
    }

    @Test func anyOtherErrorIsShownByItsDescription() async {
        let error = CocoaError(.fileWriteNoPermission)
        store.freshCopy = { _ in throw error }
        store.updateCheck = { _ in true }
        #expect(await store.update("alpha") == error.localizedDescription)
    }

    @Test func anUpdateThatWorksClearsTheUpdateAndTellsTheCatalog() async {
        var reloads = 0
        store.onInstalled = { reloads += 1 }
        store.freshCopy = { _ in }
        store.updateCheck = { _ in false }
        store.updates = ["alpha"]
        store.error = "an earlier failure"
        #expect(await store.update("alpha") == nil)
        #expect(store.updates.isEmpty)
        #expect(store.error == nil)
        #expect(reloads == 1)
    }

    @Test func anExtensionAlreadyBeingInstalledIsNotFetchedTwice() async {
        var fetched = 0
        store.updateCheck = { _ in false }
        store.freshCopy = { [store] name in
            fetched += 1
            if fetched == 1 {
                await store.update(name)
            }
        }
        // Read from the real extensions folder, under a name nothing has.
        await store.install("floe-test-never-installed-\(UUID().uuidString)")
        #expect(fetched == 1)
        #expect(store.menuBarOffer == nil, "nothing is in the extensions folder under that name")
    }

    @Test func extensionsAskedForDuringARunJoinIt() async {
        var asked: [String] = []
        store.updateCheck = { [store] name in
            asked.append(name)
            if asked.count == 1 {
                // As Try Again leaves it: alpha is being checked when the page asks for alpha and beta.
                await store.checkForUpdates(of: ["alpha", "beta"])
            }
            return true
        }
        await store.checkForUpdates(of: ["alpha"])
        #expect(asked == ["alpha", "beta"], "beta joins the run, and alpha is not asked twice")
        #expect(store.updates == ["alpha", "beta"])
        #expect(store.queuedChecks.isEmpty && !store.isCheckingUpdates)
    }

    @Test func theInstalledExtensionsAreReadUnlessOneChangedMeanwhile() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("floe-installed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["alpha", "half-removed"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try Data("{}".utf8).write(to: root.appendingPathComponent("alpha/package.json"))
        #expect(await store.installedNamesUnlessChanged(in: root) == ["alpha"], "a folder without a manifest is not an extension")
    }
}
