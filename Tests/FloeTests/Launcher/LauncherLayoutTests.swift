//
//  LauncherLayoutTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
@testable import Floe
import Foundation
import Testing

@MainActor
struct LauncherLayoutTests {
    private let full = NSSize(width: 750, height: 474)
    private let collapsed = NSSize(width: 750, height: LauncherPanelState.collapsedHeight)

    private func makeSettings() -> AppSettings {
        AppSettings(defaults: MemoryDefaults())
    }

    @Test func theExtendedLayoutIsFullSizeWhateverIsOnScreen() {
        #expect(LauncherPanelState().contentSize(in: .extended) == full)
        #expect(LauncherPanelState(queryIsEmpty: false).contentSize(in: .extended) == full)
        #expect(LauncherPanelState(isRootSearch: false).contentSize(in: .extended) == full)
    }

    @Test func theCompactLayoutIsOnlyTheSearchBarUntilThereIsAQuery() {
        #expect(LauncherPanelState().contentSize(in: .compact) == collapsed)
        #expect(LauncherPanelState().isCollapsed(in: .compact))
        #expect(LauncherPanelState(queryIsEmpty: false).contentSize(in: .compact) == full)
        #expect(LauncherPanelState(queryIsEmpty: false).isCollapsed(in: .compact) == false)
        #expect(LauncherPanelState.collapsedHeight < full.height)
    }

    @Test func anythingButTheRootSearchIsFullSizeInTheCompactLayout() {
        let state = LauncherPanelState(isRootSearch: false)
        #expect(state.contentSize(in: .compact) == full, "a command with an empty search still needs its list")
        #expect(state.isCollapsed(in: .compact) == false)
    }

    @Test func theMenuBarSearchIsTheSizeOfEveryOtherModeInBothLayouts() {
        let state = LauncherPanelState(menuBarSearch: true, isRootSearch: false)
        #expect(state.contentSize(in: .extended) == LauncherPanelState.fullSize)
        #expect(state.contentSize(in: .compact) == LauncherPanelState.fullSize, "the panel does not change size on the way in")
        #expect(LauncherPanelState(menuBarSearch: true).isCollapsed(in: .compact) == false)
    }

    @Test func theWindowIsTheContentPlusTheMarginOnEverySide() {
        #expect(LauncherPanelState().windowSize(in: .extended) == NSSize(width: 830, height: 554))
        #expect(LauncherPanelState().windowSize(in: .compact) == NSSize(width: 830, height: LauncherPanelState.collapsedHeight + 80))
    }

    @Test func everyViewOtherThanTheRootSearchCountsAsNotTheRootSearch() {
        func state(setup: Bool = false, command: Bool = false, menuBar: Bool = false, clipboard: Bool = false, files: Bool = false) -> LauncherPanelState {
            LauncherPanelState(showingSetup: setup, showingCommand: command, menuBarSearch: menuBar, clipboardHistory: clipboard, fileSearch: files, queryIsEmpty: true)
        }
        #expect(state().isRootSearch)
        #expect(state(setup: true).isRootSearch == false)
        #expect(state(command: true).isRootSearch == false)
        #expect(state(menuBar: true).isRootSearch == false)
        #expect(state(clipboard: true).isRootSearch == false)
        #expect(state(files: true).isRootSearch == false)
    }

    @Test func aCollapsedPanelIsShownWithItsTopWhereTheFullPanelsTopWouldBe() {
        let screen = NSRect(x: 100, y: 50, width: 1600, height: 1000)
        let state = LauncherPanelState()
        let fullOrigin = state.origin(in: screen, panelSize: state.windowSize(in: .extended))
        let collapsedSize = state.windowSize(in: .compact)
        let collapsedOrigin = state.origin(in: screen, panelSize: collapsedSize)
        #expect(fullOrigin == NSPoint(x: 485, y: 393), "centered on 62% of the screen's height, as before")
        #expect(collapsedOrigin.y + collapsedSize.height == fullOrigin.y + 554)
        #expect(collapsedOrigin.x == fullOrigin.x)
    }

    @Test func aDraggedPanelOpensThatFarFromItsUsualPlace() {
        let screen = NSRect(x: 100, y: 50, width: 1600, height: 1000)
        let state = LauncherPanelState()
        let size = state.windowSize(in: .compact)
        let usual = state.origin(in: screen, panelSize: size)
        let moved = state.origin(in: screen, panelSize: size, moved: CGSize(width: 200, height: -100))
        #expect(moved == NSPoint(x: usual.x + 200, y: usual.y - 100))
        #expect(state.moved(toTop: state.top(in: screen, moved: CGSize(width: 200, height: -100)), in: screen) == CGSize(width: 200, height: -100))
    }

    @Test func aPanelDraggedPastTheScreensEdgeOpensWithItsGlassOnTheScreen() {
        let screen = NSRect(x: 100, y: 50, width: 1600, height: 1000)
        let state = LauncherPanelState()
        let size = state.windowSize(in: .extended)
        let far = CGSize(width: 5000, height: 5000)
        #expect(state.origin(in: screen, panelSize: size, moved: far) == NSPoint(x: 1700 - size.width + 40, y: 1050 + 40 - size.height))
        #expect(state.origin(in: screen, panelSize: size, moved: CGSize(width: -far.width, height: -far.height)) == NSPoint(x: 100 - 40, y: 50 - 40))
        let collapsed = state.windowSize(in: .compact)
        #expect(
            state.origin(in: screen, panelSize: collapsed, moved: CGSize(width: 0, height: -far.height)).y + collapsed.height == 50 - 40 + size.height,
            "a collapsed panel stops where the full one fits under it"
        )
    }

    @Test func aPanelDraggedBackNearItsUsualPlaceCountsAsThere() {
        let screen = NSRect(x: 0, y: 0, width: 1600, height: 1000)
        let state = LauncherPanelState()
        let usual = state.top(in: screen)
        #expect(state.moved(toTop: NSPoint(x: usual.x + 10, y: usual.y - 8), in: screen) == .zero)
        #expect(state.moved(toTop: NSPoint(x: usual.x + 10, y: usual.y - 20), in: screen) == CGSize(width: 10, height: -20))
    }

    @Test func aPanelMovesUpOnlyAsFarAsItsGlassIsCutOff() {
        let screen = NSRect(x: 0, y: 50, width: 1600, height: 1000)
        #expect(LauncherPanelState.lift(for: NSRect(x: 400, y: 10, width: 830, height: 554), in: screen) == 0, "only the clear margin hangs off")
        #expect(LauncherPanelState.lift(for: NSRect(x: 400, y: -290, width: 830, height: 554), in: screen) == 300)
        #expect(LauncherPanelState.lift(for: NSRect(x: 400, y: -100, width: 830, height: 1150), in: screen) == 40, "a panel taller than the screen stops at its top")
        #expect(LauncherPanelState.lift(for: NSRect(x: 400, y: -200, width: 830, height: 1400), in: screen) == 0)
    }

    @Test func whereTheLauncherWasDraggedIsKeptUntilItIsBack() {
        let defaults = MemoryDefaults()
        #expect(LauncherPlace(defaults: defaults).moved == .zero)
        LauncherPlace(defaults: defaults).moved = CGSize(width: 120.5, height: -80)
        #expect(LauncherPlace(defaults: defaults).moved == CGSize(width: 120.5, height: -80), "read again by a Floe started later")
        LauncherPlace(defaults: defaults).moved = .zero
        #expect(defaults.dictionaryRepresentation().isEmpty)
    }

    @Test func theMenuBarSearchOpensWhereTheRootSearchIs() {
        let screen = NSRect(x: 0, y: 0, width: 1600, height: 1000)
        let state = LauncherPanelState(menuBarSearch: true, isRootSearch: false)
        let root = LauncherPanelState(queryIsEmpty: false)
        #expect(state.origin(in: screen, panelSize: state.windowSize(in: .compact)) == root.origin(in: screen, panelSize: root.windowSize(in: .compact)))
    }

    @Test func resizingAWindowKeepsItsTopEdgeAndCenter() {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 830, height: 554), styleMask: [.borderless], backing: .buffered, defer: true)
        window.resizeKeepingTop(to: NSSize(width: 830, height: 147))
        #expect(window.frame == NSRect(x: -4000, y: -3593, width: 830, height: 147))
        window.resizeKeepingTop(to: NSSize(width: 680, height: 480))
        #expect(window.frame == NSRect(x: -3925, y: -3926, width: 680, height: 480))
    }

    @Test func onlyTheKeysThatActOnARowAreHeldBackWhileCollapsed() {
        #expect(LauncherPanelState.isRowKey(36, flags: [], keys: .standard), "Return")
        #expect(LauncherPanelState.isRowKey(125, flags: [], keys: .standard), "Down")
        #expect(LauncherPanelState.isRowKey(40, flags: .command, keys: .standard), "Command-K")
        #expect(LauncherPanelState.isRowKey(3, flags: [.command, .shift], keys: .standard) == false, "a row's own keys are held back where they are looked up")
        #expect(LauncherPanelState.isRowKey(40, flags: [], keys: .standard) == false, "a typed k still reaches the search field")
        #expect(LauncherPanelState.isRowKey(3, flags: [], keys: .standard) == false, "and so does a typed f")
        #expect(LauncherPanelState.isRowKey(53, flags: [], keys: .standard) == false, "Escape still closes the panel")
        #expect(LauncherPanelState.isRowKey(43, flags: .command, keys: .standard) == false, "Command-Comma still opens Settings")
    }

    @Test func thePanelSizeFollowsTheQueryTheViewAndTheSetting() {
        let settings = makeSettings()
        settings.clipboardHistoryIsParked = false
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []))
        var sizes: [NSSize] = []
        let subscription = model.panelWindowSizes(settings: settings).sink { sizes.append($0) }
        defer { subscription.cancel() }
        let fullWindow = NSSize(width: 830, height: 554)
        let collapsedWindow = NSSize(width: 830, height: LauncherPanelState.collapsedHeight + 80)

        settings.launcherLayout = .compact
        model.query = "co"
        model.query = "con"
        model.query = ""
        model.openClipboardHistory()
        model.closeClipboardHistory()
        settings.launcherLayout = .extended

        #expect(sizes == [fullWindow, collapsedWindow, fullWindow, collapsedWindow, fullWindow, collapsedWindow, fullWindow])
        #expect(model.panelState == LauncherPanelState())
    }
}
