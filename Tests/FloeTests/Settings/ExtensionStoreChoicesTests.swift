//
//  ExtensionStoreChoicesTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

struct ExtensionStoreChoicesTests {
    @Test func theArrowsMoveByTheTilesARowHolds() {
        #expect(ExtensionStoreLayout.icons.perRow(width: 160, tileWidth: 160, spacing: 12) == 1)
        #expect(ExtensionStoreLayout.icons.perRow(width: 332, tileWidth: 160, spacing: 12) == 2, "two tiles and the space between")
        #expect(ExtensionStoreLayout.icons.perRow(width: 331, tileWidth: 160, spacing: 12) == 1)
        #expect(ExtensionStoreLayout.icons.perRow(width: 0, tileWidth: 160, spacing: 12) == 1, "before the grid is measured")
    }

    @Test func aListMovesOneExtensionAtATime() {
        #expect(ExtensionStoreLayout.list.perRow(width: 900, tileWidth: 160, spacing: 12) == 1)
    }

    @Test func theChoiceIsKeptByName() {
        #expect(ExtensionStoreLayout(rawValue: "list") == .list)
        #expect(ExtensionStoreLayout(rawValue: "icons") == .icons)
        #expect(ExtensionStoreLayout.allCases.map(\.rawValue) == ["list", "icons"], "the order of the toolbar's buttons")
    }

    private let listings = ["alpha", "beta", "gamma"].map(StoreListing.init(name:))

    @Test func everyFilterKeepsTheOrderItWasGiven() {
        let installed: Set = ["gamma", "alpha"]
        #expect(ExtensionStoreFilter.all.apply(to: listings, installed: installed, updates: []).map(\.name) == ["alpha", "beta", "gamma"])
        #expect(ExtensionStoreFilter.installed.apply(to: listings, installed: installed, updates: []).map(\.name) == ["alpha", "gamma"])
    }

    @Test func anUpdateForAnExtensionNoLongerInstalledIsNotListed() {
        let shown = ExtensionStoreFilter.updates.apply(to: listings, installed: ["alpha"], updates: ["alpha", "beta"])
        #expect(shown.map(\.name) == ["alpha"], "beta was removed after its update was found")
    }

    @Test func eachFilterHasATitleOfItsOwn() {
        let titles = ExtensionStoreFilter.allCases.map(\.title)
        #expect(titles.allSatisfy { !$0.isEmpty })
        #expect(Set(titles).count == titles.count)
    }
}
