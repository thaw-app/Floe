//
//  HyperKeyTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Carbon.HIToolbox
@testable import Floe
import Foundation
import Testing

private final class KeyboardsStub {
    var remaps: [UInt64: [KeyRemap]]

    init(_ remaps: [UInt64: [KeyRemap]]) {
        self.remaps = remaps
    }

    var keyboards: HyperKeyRemapper.Keyboards {
        .init(all: { self.remaps.map { ($0.key, $0.value) } }, set: { self.remaps[$0] = $1 })
    }
}

private let capsLock = KeyRemap(source: HyperKey.capsLock.usage, destination: HyperKey.standIn)
private let mute = KeyRemap(source: 0x7_0000_007F, destination: 0x7_0000_006B)

struct HyperKeyStateTests {
    private let letter = CGKeyCode(kVK_ANSI_K)

    @Test func keysPressedWhileItIsHeldGetTheModifiers() {
        var state = HyperKeyState()
        #expect(state.take(.keyDown, keyCode: letter, isSynthetic: false) == .pass)
        #expect(state.take(.keyDown, keyCode: HyperKey.standInKeyCode, isSynthetic: false) == .swallow)
        #expect(state.take(.keyDown, keyCode: letter, isSynthetic: false) == .addModifiers)
        #expect(state.take(.keyUp, keyCode: letter, isSynthetic: false) == .addModifiers)
        #expect(state.take(.keyUp, keyCode: HyperKey.standInKeyCode, isSynthetic: false) == .swallow)
        #expect(state.take(.keyDown, keyCode: letter, isSynthetic: false) == .pass)
    }

    @Test func aPasteSentWhileItIsHeldStaysAPaste() {
        var state = HyperKeyState()
        _ = state.take(.keyDown, keyCode: HyperKey.standInKeyCode, isSynthetic: false)
        #expect(state.take(.keyDown, keyCode: CGKeyCode(kVK_ANSI_V), isSynthetic: true) == .pass)
        #expect(state.isHeld)
    }

    @Test func aMissedReleaseCanBeCleared() {
        var state = HyperKeyState()
        _ = state.take(.keyDown, keyCode: HyperKey.standInKeyCode, isSynthetic: false)
        state.release()
        #expect(state.take(.keyDown, keyCode: letter, isSynthetic: false) == .pass)
    }

    @Test func everyKeyHasItsOwnUsageAndTitle() {
        #expect(Set(HyperKey.allCases.map(\.usage)).count == HyperKey.allCases.count)
        #expect(Set(HyperKey.allCases.map(\.title)).count == HyperKey.allCases.count)
    }
}

struct HyperKeyRemapperTests {
    private let defaults = MemoryDefaults()

    @Test func otherRemapsOnAKeyboardAreKept() {
        let stub = KeyboardsStub([1: [mute], 2: []])
        let remapper = HyperKeyRemapper(keyboards: stub.keyboards, defaults: defaults)
        remapper.apply(.capsLock)
        #expect(stub.remaps == [1: [mute, capsLock], 2: [capsLock]])
        remapper.restore()
        #expect(stub.remaps == [1: [mute], 2: []])
    }

    @Test func whatTheKeyWasBeforeComesBackEvenAfterACrash() {
        let escape = KeyRemap(source: HyperKey.capsLock.usage, destination: 0x7_0000_0029)
        let stub = KeyboardsStub([1: [escape]])
        HyperKeyRemapper(keyboards: stub.keyboards, defaults: defaults).apply(.capsLock)
        #expect(stub.remaps == [1: [capsLock]])

        HyperKeyRemapper(keyboards: stub.keyboards, defaults: defaults).restore()
        #expect(stub.remaps == [1: [escape]])
        #expect(defaults.data(forKey: HyperKeyRemapper.defaultsKey) == nil)
    }

    @Test func aRemapTheUserMadeIsNotTakenAway() {
        let stub = KeyboardsStub([1: [capsLock]])
        let remapper = HyperKeyRemapper(keyboards: stub.keyboards, defaults: defaults)
        remapper.apply(.capsLock)
        remapper.restore()
        #expect(stub.remaps == [1: [capsLock]])
    }

    @Test func aKeyboardThatLostTheRemapIsLeftAsItIs() {
        let stub = KeyboardsStub([1: []])
        let remapper = HyperKeyRemapper(keyboards: stub.keyboards, defaults: defaults)
        remapper.apply(.capsLock)
        stub.remaps = [1: [mute]]
        remapper.restore()
        #expect(stub.remaps == [1: [mute]])
    }
}

struct HyperKeyControllerTests {
    private final class SystemStub {
        var allowed = true
        var listening = false
        var capsLockCleared = 0
        var watches = 0
        var onLost: (@MainActor @Sendable () -> Void)?
        var onConnect: (() -> Void)?

        var system: HyperKeyController.System {
            .init(
                listen: { onLost in
                    self.onLost = onLost
                    self.listening = self.allowed
                    return self.allowed
                },
                stopListening: { self.listening = false },
                turnOffCapsLock: { self.capsLockCleared += 1 },
                watchKeyboards: {
                    self.onConnect = $0
                    self.watches += 1
                },
                stopWatchingKeyboards: {
                    self.onConnect = nil
                    self.watches -= 1
                }
            )
        }
    }

    private static let retryTries = 5000

    private let system = SystemStub()
    private let stub = KeyboardsStub([1: []])

    private func controller(retryDelay: Duration = .seconds(60)) -> HyperKeyController {
        HyperKeyController(
            system: system.system,
            remapper: HyperKeyRemapper(keyboards: stub.keyboards, defaults: MemoryDefaults()),
            retryDelay: retryDelay
        )
    }

    @Test func theKeyIsRemappedWhileItIsChosen() {
        let controller = controller()
        controller.use(.capsLock)
        #expect(system.listening && stub.remaps == [1: [capsLock]] && system.capsLockCleared == 1)

        controller.use(.rightOption)
        #expect(stub.remaps == [1: [KeyRemap(source: HyperKey.rightOption.usage, destination: HyperKey.standIn)]])
        #expect(system.capsLockCleared == 1)

        controller.use(nil)
        #expect(!system.listening && stub.remaps == [1: []])
    }

    @Test func withoutAccessibilityTheKeyKeepsWorkingUntilItIsGranted() async throws {
        system.allowed = false
        let controller = controller(retryDelay: .milliseconds(5))
        controller.use(.capsLock)
        #expect(stub.remaps == [1: []])

        system.allowed = true
        // Counted in tries, not seconds: a full run can keep the main actor busy for longer than any short deadline.
        var tries = 0
        while !system.listening, tries < Self.retryTries {
            try await Task.sleep(for: .milliseconds(1))
            tries += 1
        }
        #expect(stub.remaps == [1: [capsLock]])
        controller.stop()
    }

    @Test func losingAccessibilityGivesTheKeyBack() {
        let controller = controller()
        controller.use(.capsLock)
        system.allowed = false
        system.onLost?()
        #expect(!system.listening && stub.remaps == [1: []])
        controller.stop()
    }

    @Test func aKeyboardConnectedLaterGetsTheKeyToo() {
        let controller = controller()
        controller.use(.capsLock)
        stub.remaps[2] = []
        system.onConnect?()
        #expect(stub.remaps[2] == [capsLock])

        let late = system.onConnect
        controller.use(nil)
        stub.remaps[3] = []
        late?()
        #expect(stub.remaps[3] == [])
    }

    @Test func keyboardsAreWatchedOnlyWhileTheKeyIsListenedFor() {
        let controller = controller()
        controller.use(.capsLock)
        controller.use(.rightOption)
        #expect(system.watches == 1, "choosing another key stops the watch before it starts one")

        system.allowed = false
        system.onLost?()
        #expect(system.watches == 0 && system.onConnect == nil)

        controller.use(nil)
        #expect(system.watches == 0, "a watch is stopped once")
    }
}
