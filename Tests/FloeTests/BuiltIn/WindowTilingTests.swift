//
//  WindowTilingTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import CoreGraphics
@testable import Floe
import Testing

/// Stands in for a window: it records what it was told, and never grows smaller than its minimum size.
private final nonisolated class FakeWindow: TilableWindow {
    var frame: CGRect?
    var isFullScreen = false
    var minimumSize = CGSize.zero
    var refusesResize = false
    var refusesMove = false
    var calls: [String] = []

    init(frame: CGRect?) {
        self.frame = frame
    }

    func move(to origin: CGPoint) -> Bool {
        calls.append("move")
        guard !refusesMove else { return false }
        frame?.origin = origin
        return true
    }

    func resize(to size: CGSize) -> Bool {
        calls.append("resize")
        guard !refusesResize else { return false }
        frame?.size = CGSize(width: max(size.width, minimumSize.width), height: max(size.height, minimumSize.height))
        return true
    }
}

struct WindowTilingTests {
    private static nonisolated let area = CGRect(x: 0, y: 25, width: 1000, height: 800)
    private static nonisolated let screens = [area, CGRect(x: 1000, y: 0, width: 1920, height: 1080)]
    private static nonisolated let onFirstScreen = CGRect(x: 100, y: 100, width: 300, height: 300)

    @Test(arguments: [
        (WindowTile.left, CGRect(x: 0, y: 25, width: 500, height: 800)),
        (WindowTile.right, CGRect(x: 500, y: 25, width: 500, height: 800)),
        (WindowTile.top, CGRect(x: 0, y: 25, width: 1000, height: 400)),
        (WindowTile.bottom, CGRect(x: 0, y: 425, width: 1000, height: 400)),
        (WindowTile.maximized, area),
        (WindowTile.centered, CGRect(x: 350, y: 275, width: 300, height: 300)),
    ])
    func aTileCoversItsPartOfTheScreen(tile: WindowTile, expected: CGRect) {
        #expect(tile.frame(in: Self.area, for: Self.onFirstScreen.size) == expected)
    }

    @Test func tilesOnAnOddSizedScreenMeetWithNoGap() {
        let area = CGRect(x: 10, y: 20, width: 1001, height: 801)
        #expect(WindowTile.left.frame(in: area, for: .zero).maxX == WindowTile.right.frame(in: area, for: .zero).minX)
        #expect(WindowTile.right.frame(in: area, for: .zero).maxX == area.maxX)
        #expect(WindowTile.top.frame(in: area, for: .zero).maxY == WindowTile.bottom.frame(in: area, for: .zero).minY)
        #expect(WindowTile.bottom.frame(in: area, for: .zero).maxY == area.maxY)
    }

    @Test func aWindowEndsUpOnItsTile() {
        let window = FakeWindow(frame: Self.onFirstScreen)
        #expect(WindowTiling.tile(window, to: .right, screens: Self.screens) == .tiled)
        #expect(window.frame == WindowTile.right.frame(in: Self.area, for: Self.onFirstScreen.size))
    }

    @Test func aCenteredWindowLargerThanTheScreenIsShrunkToFit() {
        let frame = WindowTile.centered.frame(in: Self.area, for: CGSize(width: 1200, height: 300))
        #expect(frame == CGRect(x: 0, y: 275, width: 1000, height: 300))
    }

    @Test func aWindowIsSizedAgainAfterItMovesSoABiggerScreenIsFilled() {
        let window = FakeWindow(frame: Self.onFirstScreen)
        _ = WindowTiling.tile(window, to: .maximized, screens: Self.screens)
        #expect(window.calls == ["resize", "move", "resize"])
    }

    @Test func aWindowStaysOnTheScreenThatHoldsMostOfIt() {
        let window = FakeWindow(frame: CGRect(x: 900, y: 100, width: 400, height: 300))
        _ = WindowTiling.tile(window, to: .left, screens: Self.screens)
        #expect(window.frame == CGRect(x: 1000, y: 0, width: 960, height: 1080))
    }

    @Test func aWindowLargerThanItsTileSlidesBackOntoTheScreen() {
        let window = FakeWindow(frame: Self.onFirstScreen)
        window.minimumSize = CGSize(width: 700, height: 500)
        #expect(WindowTiling.tile(window, to: .right, screens: Self.screens) == .tiled)
        #expect(window.frame == CGRect(x: 300, y: 25, width: 700, height: 800))
    }

    @Test func aWindowIsPlacedOnAFrameItWasGiven() {
        let window = FakeWindow(frame: Self.onFirstScreen)
        let target = CGRect(x: 1100, y: 50, width: 640, height: 480)
        #expect(WindowTiling.place(window, at: target, from: Self.onFirstScreen, in: Self.screens[1]) == .tiled)
        #expect(window.frame == target)
    }

    @Test func aFullScreenWindowIsLeftAlone() {
        let window = FakeWindow(frame: Self.onFirstScreen)
        window.isFullScreen = true
        #expect(WindowTiling.tile(window, to: .left, screens: Self.screens) == .fullScreen)
        #expect(window.calls.isEmpty)
    }

    @Test func aWindowWithNoFrameOrNoScreenIsNotTiled() {
        #expect(WindowTiling.tile(FakeWindow(frame: nil), to: .left, screens: Self.screens) == .noWindow)
        #expect(WindowTiling.tile(FakeWindow(frame: Self.onFirstScreen), to: .left, screens: []) == .noWindow)
    }

    @Test func aWindowThatRefusesIsReported() {
        let unresizable = FakeWindow(frame: Self.onFirstScreen)
        unresizable.refusesResize = true
        #expect(WindowTiling.tile(unresizable, to: .left, screens: Self.screens) == .refused)
        let unmovable = FakeWindow(frame: Self.onFirstScreen)
        unmovable.refusesMove = true
        #expect(WindowTiling.tile(unmovable, to: .left, screens: Self.screens) == .refused)
        #expect(unmovable.frame == Self.onFirstScreen, "a window that won't move keeps its size")
    }

    @Test func aWindowThatWontMoveCanStillBeResizedInPlace() {
        let pinned = FakeWindow(frame: Self.onFirstScreen)
        pinned.refusesMove = true
        let target = CGRect(origin: Self.onFirstScreen.origin, size: CGSize(width: 200, height: 200))
        #expect(WindowTiling.place(pinned, at: target, from: Self.onFirstScreen, in: Self.screens[0]) == .tiled)
        #expect(pinned.calls == ["resize"])
        #expect(pinned.frame == target)
    }

    @Test func aWindowOfFixedSizeIsCenteredWithoutAResize() {
        let fixed = FakeWindow(frame: Self.onFirstScreen)
        fixed.refusesResize = true
        #expect(WindowTiling.tile(fixed, to: .centered, screens: Self.screens) == .tiled)
        #expect(fixed.calls == ["move"])
        #expect(fixed.frame?.size == Self.onFirstScreen.size)
        #expect(fixed.frame?.origin != Self.onFirstScreen.origin)
    }

    @Test func aWindowOffEveryScreenGoesToTheFirst() {
        let lost = CGRect(x: -5000, y: -5000, width: 100, height: 100)
        #expect(WindowTiling.area(for: lost, among: Self.screens) == Self.area)
    }

    @Test func aScreenBelowTheMainDisplayHasItsAreaMeasuredFromTheTop() {
        let below = CGRect(x: 0, y: -800, width: 1200, height: 775)
        #expect(WindowTiling.accessibilityArea(visibleFrame: below, mainDisplayHeight: 1000) == CGRect(x: 0, y: 1025, width: 1200, height: 775))
    }

    @Test func onlyAFailureHasALineForTheHUD() {
        #expect(WindowTiling.Outcome.tiled.message == nil)
        for outcome in [WindowTiling.Outcome.noWindow, .fullScreen, .refused, .oneDisplay, .notMoved] {
            #expect(outcome.message?.isEmpty == false)
        }
    }

    @Test func onlyTheWindowCommandsTile() {
        let tiling = SystemCommand.allCases.filter { $0.tile != nil }
        #expect(Set(tiling) == [.tileWindowLeft, .tileWindowRight, .tileWindowTop, .tileWindowBottom, .maximizeWindow, .centerWindow])
        #expect(tiling.allSatisfy { $0.confirmation == nil }, "a tile is undone by choosing another")
    }

    // MARK: Restoring

    @Test func aWindowGoesBackToTheFrameItHadBeforeItWasTiled() {
        let window = FakeWindow(frame: Self.onFirstScreen)
        #expect(WindowTiling.tile(window, to: .left, screens: Self.screens) == .tiled)
        #expect(WindowTiling.restore(window, to: Self.onFirstScreen, screens: Self.screens) == .tiled)
        #expect(window.frame == Self.onFirstScreen)
    }

    @Test func aWindowFloeNeverMovedOrThatIsFullScreenIsNotRestored() {
        let window = FakeWindow(frame: Self.onFirstScreen)
        #expect(WindowTiling.restore(window, to: nil, screens: Self.screens) == .notMoved)
        #expect(window.calls.isEmpty)
        window.isFullScreen = true
        #expect(WindowTiling.restore(window, to: Self.onFirstScreen, screens: Self.screens) == .fullScreen)
        #expect(WindowTiling.restore(FakeWindow(frame: nil), to: Self.onFirstScreen, screens: Self.screens) == .noWindow)
        #expect(SystemCommand.restoreWindow.tile == nil && SystemCommand.restoreWindow.displayStep == nil)
        #expect(SystemCommand.restoreWindow.confirmation == nil)
    }

    @Test func theFrameKeptIsTheOneBeforeTheFirstOfSeveralMoves() {
        var frames = WindowFrames<Int>()
        let left = CGRect(x: 0, y: 25, width: 500, height: 800)
        let right = CGRect(x: 500, y: 25, width: 500, height: 800)
        frames.moved(1, from: Self.onFirstScreen, to: left)
        frames.moved(1, from: left, to: right)
        #expect(frames.before(1) == Self.onFirstScreen, "tiled twice, the window goes back to where it started")
        let dragged = CGRect(x: 40, y: 60, width: 500, height: 800)
        frames.moved(1, from: dragged, to: left)
        #expect(frames.before(1) == dragged, "the user moved it in between, so that is where it was")
        #expect(frames.before(2) == nil)
        frames.forget(1)
        #expect(frames.before(1) == nil)
    }

    @Test func onlyTheWindowsMovedLastAreRemembered() {
        var frames = WindowFrames<Int>()
        for window in 0 ... WindowFrames<Int>.limit {
            frames.moved(window, from: Self.onFirstScreen, to: Self.area)
        }
        #expect(frames.before(0) == nil)
        #expect(frames.before(1) == Self.onFirstScreen)
        #expect(frames.before(WindowFrames<Int>.limit) == Self.onFirstScreen)
    }

    // MARK: Moving between displays

    @Test func onlyTheDisplayCommandsMoveBetweenDisplays() {
        let moving = SystemCommand.allCases.filter { $0.displayStep != nil }
        #expect(Set(moving) == [.moveWindowToNextDisplay, .moveWindowToPreviousDisplay])
        #expect(SystemCommand.moveWindowToNextDisplay.displayStep == .next)
        #expect(SystemCommand.moveWindowToPreviousDisplay.displayStep == .previous)
    }

    @Test func aWindowKeepsItsShareOfTheScreenOnTheNextDisplay() {
        let window = FakeWindow(frame: Self.onFirstScreen)
        #expect(WindowTiling.move(window, by: .next, screens: Self.screens) == .tiled)
        #expect(window.frame == CGRect(x: 1192, y: 101, width: 576, height: 405))
    }

    @Test func aTiledWindowStaysTiledOnTheOtherDisplay() {
        let leftHalf = WindowTile.left.frame(in: Self.area, for: .zero)
        let window = FakeWindow(frame: leftHalf)
        _ = WindowTiling.move(window, by: .next, screens: Self.screens)
        #expect(window.frame == WindowTile.left.frame(in: Self.screens[1], for: .zero))
    }

    @Test(arguments: [WindowTile.left, .right, .top, .bottom])
    func aTileIsTheSameTileOnADisplayOfOddSize(tile: WindowTile) {
        let odd = CGRect(x: 0, y: 0, width: 1001, height: 801)
        let other = CGRect(x: 1001, y: 0, width: 1920, height: 1080)
        let window = FakeWindow(frame: tile.frame(in: odd, for: .zero))
        _ = WindowTiling.move(window, by: .next, screens: [odd, other])
        #expect(window.frame == tile.frame(in: other, for: .zero))
        _ = WindowTiling.move(window, by: .next, screens: [odd, other])
        #expect(window.frame == tile.frame(in: odd, for: .zero))
    }

    @Test func aTileAndTheWindowBesideItStillMeetOnTheOtherDisplay() {
        let odd = CGRect(x: 0, y: 0, width: 1001, height: 800)
        let other = CGRect(x: 1001, y: 0, width: 1920, height: 800)
        let left = FakeWindow(frame: WindowTile.left.frame(in: odd, for: .zero))
        let right = FakeWindow(frame: CGRect(x: 500, y: 0, width: 501, height: 400))
        _ = WindowTiling.move(left, by: .next, screens: [odd, other])
        _ = WindowTiling.move(right, by: .next, screens: [odd, other])
        #expect(left.frame?.maxX == right.frame?.minX)
        #expect(right.frame?.maxX == other.maxX)
    }

    @Test(arguments: [DisplayStep.next, .previous])
    func displaysWrapAroundAtTheEnds(step: DisplayStep) {
        let window = FakeWindow(frame: Self.screens[1])
        _ = WindowTiling.move(window, by: step, screens: Self.screens)
        #expect(window.frame == Self.area)
    }

    @Test func displaysAreOrderedLeftToRightWhateverTheMainOne() {
        let left = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        let screens = [Self.area, Self.screens[1], left]
        let window = FakeWindow(frame: left)
        _ = WindowTiling.move(window, by: .next, screens: screens)
        #expect(window.frame == Self.area)
        _ = WindowTiling.move(window, by: .previous, screens: screens)
        #expect(window.frame == left)
    }

    @Test func aWindowLargerThanTheNextDisplayIsShrunkToFit() {
        let window = FakeWindow(frame: CGRect(x: 1000, y: 0, width: 1920, height: 1080))
        _ = WindowTiling.move(window, by: .next, screens: [Self.screens[1], CGRect(x: 2920, y: 0, width: 1000, height: 800)])
        #expect(window.frame == CGRect(x: 2920, y: 0, width: 1000, height: 800))
    }

    @Test func aWindowOfFixedSizeMovesToTheOtherDisplayAtItsSize() {
        let fixed = FakeWindow(frame: Self.onFirstScreen)
        fixed.refusesResize = true
        #expect(WindowTiling.move(fixed, by: .next, screens: Self.screens) == .tiled)
        #expect(fixed.frame == CGRect(x: 1192, y: 101, width: 300, height: 300))
    }

    @Test func aWindowThatWontMoveStaysOnItsDisplay() {
        let pinned = FakeWindow(frame: Self.onFirstScreen)
        pinned.refusesMove = true
        #expect(WindowTiling.move(pinned, by: .next, screens: Self.screens) == .refused)
        #expect(pinned.frame == Self.onFirstScreen)
    }

    @Test func withOneDisplayTheWindowStays() {
        let window = FakeWindow(frame: Self.onFirstScreen)
        #expect(WindowTiling.move(window, by: .next, screens: [Self.area]) == .oneDisplay)
        #expect(window.calls.isEmpty)
    }

    @Test func aFullScreenOrMissingWindowIsNotMoved() {
        let fullScreen = FakeWindow(frame: Self.onFirstScreen)
        fullScreen.isFullScreen = true
        #expect(WindowTiling.move(fullScreen, by: .next, screens: Self.screens) == .fullScreen)
        #expect(WindowTiling.move(FakeWindow(frame: nil), by: .next, screens: Self.screens) == .noWindow)
    }

    @Test(arguments: [
        ("left half", "system:tileWindowLeft"), ("snap right", "system:tileWindowRight"), ("top half", "system:tileWindowTop"),
        ("bottom half", "system:tileWindowBottom"), ("fullscreen", "system:maximizeWindow"), ("center", "system:centerWindow"),
        ("undo tile", "system:restoreWindow"), ("put back", "system:restoreWindow"),
    ])
    func aWindowCommandIsFoundByWhatPeopleCallIt(query: String, id: String) {
        let results = Ranking.search(
            SystemCommand.allCases.map(RootItem.system), query: query, favorites: [], alias: { _ in nil }, frecency: { _ in 0 }
        )
        #expect(results.first?.id == id)
    }
}
