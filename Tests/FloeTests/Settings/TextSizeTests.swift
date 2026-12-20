//
//  TextSizeTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Foundation
import SwiftUI
import Testing
import ThawUI

@MainActor
struct TextSizeTests {
    @Test(arguments: [
        (ThawTextSize.small, NSSize(width: 750, height: 474), CGFloat(67)),
        (.default, NSSize(width: 750, height: 474), 67),
        (.large, NSSize(width: 865, height: 547), 77),
        (.extraLarge, NSSize(width: 981, height: 620), 88),
    ])
    func thePanelGrowsWithLargerTextAndKeepsItsSizeWithSmaller(textSize: ThawTextSize, full: NSSize, field: CGFloat) {
        let state = LauncherPanelState(textSize: textSize)
        #expect(state.contentSize(in: .extended) == full)
        #expect(state.contentSize(in: .compact) == NSSize(width: full.width, height: field), "collapsed, it is the search field alone")
        #expect(state.windowSize(in: .extended) == NSSize(width: full.width + 80, height: full.height + 80))
        let heights = state.pieceHeights(in: .extended)
        #expect(heights.field == field)
        #expect(heights.total == full.height, "two pieces are as tall as one")
    }

    @Test func aGrownPanelKeepsItsSearchBarOnASmallScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1280, height: 700)
        let grown = LauncherPanelState(textSize: .extraLarge)
        let size = grown.windowSize(in: .extended)
        let origin = grown.origin(in: screen, panelSize: size)
        #expect(origin.y + size.height - 40 == screen.maxY, "the glass starts at the top of the screen, inside the window's clear margin")
        let usual = LauncherPanelState()
        #expect(usual.origin(in: screen, panelSize: usual.windowSize(in: .extended)).y == 157, "at the default size the panel is where it was")
    }

    @Test func aNewTextSizeResizesThePanel() {
        let settings = AppSettings(defaults: MemoryDefaults())
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []))
        var sizes: [NSSize] = []
        let subscription = model.panelWindowSizes(settings: settings).sink { sizes.append($0) }
        defer { subscription.cancel() }
        settings.textSize = .extraLarge
        settings.textSize = .small
        #expect(sizes == [NSSize(width: 830, height: 554), NSSize(width: 1061, height: 700), NSSize(width: 830, height: 554)])
        #expect(model.panelState.textSize == .small)
    }

    @Test func theChoiceComesBackAfterASaveAndIsKeptWhereToastsReadIt() {
        let defaults = MemoryDefaults()
        let settings = AppSettings(defaults: defaults, savesAfterEdits: false)
        #expect(settings.textSize == .default)
        settings.textSize = .large
        #expect(defaults.string(forKey: ThawTextSize.defaultsKey) == "large")
        settings.save()
        let reloaded = AppSettings(defaults: defaults, savesAfterEdits: false)
        #expect(reloaded.textSize == .large)
    }

    @Test func theChoiceStaysOnThisMacAndAnImportedFileSetsIt() throws {
        let rule = try #require(SettingsSync.thisMacOnly["textSize"])
        #expect(rule.onImport == .takesFile)
        #expect(SettingsSync.synced.contains { $0.name == "textSize" } == false)
    }

    @Test func anExponentGrowsWithTheText() throws {
        let power = CalculatorFormatter.format("2^10")
        #expect(CalculatorFormatter.exponents(in: power, at: .default) == power)
        let grown = CalculatorFormatter.exponents(in: power, at: .extraLarge)
        let exponent = try #require(grown.range(of: "10"))
        #expect(grown[exponent].baselineOffset == ThawTextSize.extraLarge.scaled(8))
        #expect(grown[exponent].font == .system(size: ThawTextSize.extraLarge.scaled(16), weight: .bold))
        let base = try #require(grown.range(of: "2"))
        #expect(grown[base].font == nil, "the base takes the font of the view")
    }

    @Test func eachSizeHasItsOwnName() {
        #expect(Set(ThawTextSize.allCases.map(\.title)).count == ThawTextSize.allCases.count)
    }

    @Test func aWindowHeldToTheTextSizeTakesEachNewChoice() async {
        let settings = AppSettings(defaults: MemoryDefaults(), savesAfterEdits: false)
        settings.textSize = .large
        let seen = Seen()
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 200, height: 100), styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = NSHostingView(rootView: Probe(seen: seen).heldToTextSize(settings))
        func size(becomes wanted: ThawTextSize) async -> Bool {
            for _ in 0 ..< 100 where seen.size != wanted {
                window.contentView?.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(10))
            }
            return seen.size == wanted
        }
        #expect(await size(becomes: .large))
        settings.textSize = .extraLarge
        #expect(await size(becomes: .extraLarge))
    }
}

@MainActor
private final class Seen {
    var size: ThawTextSize?
}

private struct Probe: View {
    let seen: Seen
    @Environment(\.thawTextSize) private var size

    var body: some View {
        seen.size = size
        return Color.clear
    }
}
