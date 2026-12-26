//
//  InputSourceSwitch.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Carbon.HIToolbox
import Foundation

/// Types in an ASCII-capable input source while the launcher is open, and goes back to the one before when it closes.
final class InputSourceSwitch {
    /// The system's input sources, by identifier.
    struct System {
        var current: () -> String?
        var ascii: () -> String?
        var select: (String) -> Void
    }

    private let system: System
    private var switched: (from: String, to: String)?

    init(system: System = .live) {
        self.system = system
    }

    /// The launcher can be shown again while it is open, so the source to go back to is only noted once.
    func switchToASCII() {
        guard let current = system.current(), let ascii = system.ascii(), current != ascii else { return }
        switched = (switched?.from ?? current, ascii)
        system.select(ascii)
    }

    /// Leaves the input source alone when it was changed by hand while the launcher was open.
    func restore() {
        guard let switched else { return }
        self.switched = nil
        if system.current() == switched.to {
            system.select(switched.from)
        }
    }
}

extension InputSourceSwitch.System {
    static let live = Self(
        current: { identifier(of: TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()) },
        ascii: { identifier(of: TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue()) },
        select: { id in
            let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
            guard let found = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource], let source = found.first else { return }
            _ = TISSelectInputSource(source)
        }
    )

    private static func identifier(of source: TISInputSource?) -> String? {
        guard let source, let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String
    }
}
