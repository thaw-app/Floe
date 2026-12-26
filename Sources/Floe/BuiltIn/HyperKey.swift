//
//  HyperKey.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// A key that holds Control, Option, Shift and Command at once, for hotkeys no other app uses.
nonisolated enum HyperKey: String, Codable, CaseIterable, Sendable {
    case capsLock, rightCommand, rightOption, rightControl, rightShift

    /// What the keyboard sends in the key's place: F20, which no Apple keyboard has. Caps Lock itself reports only that
    /// it was switched, not how long it is held.
    static let standIn: UInt64 = 0x7_0000_006F
    static let standInKeyCode = CGKeyCode(kVK_F20)
    static let modifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]

    /// The key's HID usage, with the keyboard page in the upper half.
    var usage: UInt64 {
        switch self {
        case .capsLock: 0x7_0000_0039
        case .rightControl: 0x7_0000_00E4
        case .rightShift: 0x7_0000_00E5
        case .rightOption: 0x7_0000_00E6
        case .rightCommand: 0x7_0000_00E7
        }
    }

    var title: String {
        switch self {
        case .capsLock: String(localized: "Caps Lock", bundle: .floe, comment: "The name of a key on the keyboard.")
        case .rightCommand: String(localized: "Right Command", bundle: .floe, comment: "The name of a key on the keyboard.")
        case .rightOption: String(localized: "Right Option", bundle: .floe, comment: "The name of a key on the keyboard.")
        case .rightControl: String(localized: "Right Control", bundle: .floe, comment: "The name of a key on the keyboard.")
        case .rightShift: String(localized: "Right Shift", bundle: .floe, comment: "The name of a key on the keyboard.")
        }
    }
}

/// Whether the hyper key is held, and what that makes of each key event.
nonisolated struct HyperKeyState {
    enum Outcome: Equatable {
        case pass, swallow, addModifiers
    }

    private(set) var isHeld = false

    /// Events another program made pass as they are: a paste Floe sends while the hyper key is still down must stay ⌘V.
    mutating func take(_ type: CGEventType, keyCode: CGKeyCode, isSynthetic: Bool) -> Outcome {
        guard !isSynthetic, type == .keyDown || type == .keyUp else { return .pass }
        if keyCode == HyperKey.standInKeyCode {
            isHeld = type == .keyDown
            return .swallow
        }
        return isHeld ? .addModifiers : .pass
    }

    mutating func release() {
        isHeld = false
    }
}

/// One key a keyboard sends as another, both as HID usages.
nonisolated struct KeyRemap: Equatable, Sendable {
    var source: UInt64
    var destination: UInt64
}

/// Puts the hyper key's remap on each keyboard beside the remaps already there, and takes only its own away again.
/// What it placed is kept in the defaults, because a remap outlives Floe when it crashes.
final class HyperKeyRemapper {
    struct Keyboards {
        var all: () -> [(id: UInt64, remaps: [KeyRemap])]
        var set: (UInt64, [KeyRemap]) -> Void
    }

    private struct Placed: Codable {
        var source: UInt64
        /// What the key was sent as before.
        var displaced: UInt64?
    }

    static let defaultsKey = "hyperKeyRemaps"

    private let keyboards: Keyboards
    private let defaults: UserDefaults
    private var placed: [UInt64: Placed] {
        didSet {
            defaults.set(placed.isEmpty ? nil : try? JSONEncoder().encode(placed), forKey: Self.defaultsKey)
        }
    }

    init(keyboards: Keyboards, defaults: UserDefaults) {
        self.keyboards = keyboards
        self.defaults = defaults
        placed = defaults.data(forKey: Self.defaultsKey).flatMap { try? JSONDecoder().decode([UInt64: Placed].self, from: $0) } ?? [:]
    }

    /// Leaves a keyboard that has the remap alone, so this can run again whenever one is connected.
    func apply(_ key: HyperKey) {
        let remap = KeyRemap(source: key.usage, destination: HyperKey.standIn)
        for keyboard in keyboards.all() where !keyboard.remaps.contains(remap) {
            placed[keyboard.id] = Placed(source: key.usage, displaced: keyboard.remaps.first { $0.source == key.usage }?.destination)
            keyboards.set(keyboard.id, keyboard.remaps.filter { $0.source != key.usage } + [remap])
        }
    }

    func restore() {
        guard !placed.isEmpty else { return }
        for keyboard in keyboards.all() {
            guard let own = placed[keyboard.id] else { continue }
            let remap = KeyRemap(source: own.source, destination: HyperKey.standIn)
            guard keyboard.remaps.contains(remap) else { continue }
            let earlier = own.displaced.map { [KeyRemap(source: own.source, destination: $0)] } ?? []
            keyboards.set(keyboard.id, keyboard.remaps.filter { $0 != remap } + earlier)
        }
        placed = [:]
    }
}

/// Runs the hyper key chosen in Settings. The key is remapped only while Floe is listening for it, or it would do nothing.
final class HyperKeyController {
    struct System {
        /// Starts listening to the keyboard, and says when macOS ends it. False without Accessibility.
        var listen: (_ onLost: @escaping @MainActor @Sendable () -> Void) -> Bool
        var stopListening: () -> Void
        /// Caps Lock left on could not be switched off once the key is remapped.
        var turnOffCapsLock: () -> Void
        /// Calls back after a keyboard is connected.
        var watchKeyboards: (@escaping () -> Void) -> Void
    }

    private let system: System
    private let remapper: HyperKeyRemapper
    private let retryDelay: Duration
    private var key: HyperKey?
    private var isListening = false
    private var watchesKeyboards = false
    private var retry: Task<Void, Never>?

    init(system: System, remapper: HyperKeyRemapper, retryDelay: Duration = .seconds(10)) {
        self.system = system
        self.remapper = remapper
        self.retryDelay = retryDelay
    }

    /// Nil switches it off, which also clears what a crash left behind.
    func use(_ key: HyperKey?) {
        stop()
        self.key = key
        start()
    }

    func stop() {
        retry?.cancel()
        retry = nil
        key = nil
        endListening()
    }

    private func start() {
        guard let key, !isListening else { return }
        guard system.listen({ [weak self] in self?.lost() }) else {
            startLater()
            return
        }
        isListening = true
        if key == .capsLock {
            system.turnOffCapsLock()
        }
        remapper.apply(key)
        if !watchesKeyboards {
            watchesKeyboards = true
            system.watchKeyboards { [weak self] in self?.keyboardConnected() }
        }
    }

    /// Accessibility may be granted at any time, and macOS doesn't say when.
    private func startLater() {
        retry = Task { [weak self, retryDelay] in
            try? await Task.sleep(for: retryDelay, tolerance: retryDelay / 5)
            guard !Task.isCancelled else { return }
            self?.start()
        }
    }

    private func lost() {
        guard isListening else { return }
        endListening()
        startLater()
    }

    private func endListening() {
        if isListening {
            isListening = false
            system.stopListening()
        }
        remapper.restore()
    }

    private func keyboardConnected() {
        if isListening, let key {
            remapper.apply(key)
        }
    }
}
