//
//  Spoken.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import ThawUI

/// What VoiceOver is told because it cannot see it. Nothing is said while VoiceOver is off.
@MainActor
enum Spoken {
    /// The row the arrows reach. They move a highlight and not VoiceOver's cursor, as typing stays with the search
    /// field, so the row is said as a menu says its items.
    static func row(_ parts: String?...) {
        ThawAnnouncement.post(text(parts), priority: .high)
    }

    /// Something that is only drawn, such as a toast. An urgent one interrupts what VoiceOver is saying.
    static func change(_ parts: String?..., urgent: Bool = false) {
        ThawAnnouncement.post(text(parts), priority: urgent ? .high : .medium)
    }

    /// The parts in the order they are read, without the ones that are missing or empty.
    nonisolated static func text(_ parts: [String?]) -> String {
        parts.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
