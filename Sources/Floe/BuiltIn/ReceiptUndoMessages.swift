//
//  ReceiptUndoMessages.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// What the HUD says of taking a receipt back.
nonisolated extension ReceiptUndo {
    static func message(for outcome: Outcome, subject: String, kind: Receipt.Kind = .trash) -> String {
        switch outcome {
        case .putBack, .inTheWay, .gone, .folderChanged: putBackMessage(for: outcome, subject: subject, kind: kind)
        case .deleted: deleted(subject, kind: kind)
        case .alreadyDeleted: alreadyDeleted(subject, kind: kind)
        case .trashed: String(localized: "Moved \(subject) to the Trash", bundle: .floe, comment: "A receipt. The placeholder is a file name.")
        case .changed: String(localized: "\(subject) was changed after Floe wrote it, so it stays where it is", bundle: .floe, comment: "The placeholder is the name of a note's file.")
        case .missing: String(localized: "\(subject) is no longer where Floe wrote it", bundle: .floe, comment: "The placeholder is the name of a note's file.")
        case let .failed(reason): reason
        case .notUndoable: String(localized: "This cannot be undone.", bundle: .floe)
        }
    }

    private static func putBackMessage(for outcome: Outcome, subject: String, kind: Receipt.Kind) -> String {
        guard kind != .fileMove else { return movedBackMessage(for: outcome, subject: subject) }
        return switch outcome {
        case .inTheWay: String(localized: "Something else is where \(subject) was, so it stays in the Trash", bundle: .floe, comment: "The placeholder is a file name.")
        case .gone: String(localized: "\(subject) is no longer in the Trash", bundle: .floe, comment: "The placeholder is a file name.")
        case .folderChanged: String(localized: "The folder \(subject) was in is not as it was, so it stays in the Trash", bundle: .floe, comment: "The placeholder is a file name.")
        default: String(localized: "Put \(subject) back", bundle: .floe, comment: "The placeholder is a file name.")
        }
    }

    /// The same for a file Floe moved into another folder, which is not in the Trash.
    private static func movedBackMessage(for outcome: Outcome, subject: String) -> String {
        switch outcome {
        case .inTheWay: String(localized: "Something else is where \(subject) was, so it stays where it is", bundle: .floe, comment: "Shown when a moved file cannot be put back. The placeholder is a file name.")
        case .gone: String(localized: "\(subject) is no longer where Floe moved it", bundle: .floe, comment: "The placeholder is a file name.")
        case .folderChanged: String(localized: "The folder \(subject) was in is not as it was, so it stays where it is", bundle: .floe, comment: "Shown when a moved file cannot be put back. The placeholder is a file name.")
        default: String(localized: "Put \(subject) back", bundle: .floe, comment: "The placeholder is a file name.")
        }
    }

    private static func deleted(_ subject: String, kind: Receipt.Kind) -> String {
        switch kind {
        case .event: String(localized: "Deleted the event \(subject)", bundle: .floe, comment: "The placeholder is what the event is called, such as lunch with Ana.")
        case .checkpoint: String(localized: "Deleted the checkpoint \(subject)", bundle: .floe, comment: "The placeholder is the name the user gave a checkpoint.")
        case .timer: String(localized: "Stopped the timer \(subject)", bundle: .floe, comment: "The placeholder is a timer's label, or how long it runs, such as 10 min.")
        default: String(localized: "Deleted the reminder \(subject)", bundle: .floe, comment: "The placeholder is what the reminder is about, such as call mom.")
        }
    }

    private static func alreadyDeleted(_ subject: String, kind: Receipt.Kind) -> String {
        switch kind {
        case .event: String(localized: "The event \(subject) was already deleted", bundle: .floe, comment: "The placeholder is what the event is called, such as lunch with Ana.")
        case .checkpoint: String(localized: "The checkpoint \(subject) was already deleted", bundle: .floe, comment: "The placeholder is the name the user gave a checkpoint.")
        case .timer: String(localized: "The timer \(subject) is no longer running", bundle: .floe, comment: "The placeholder is a timer's label, or how long it ran, such as 10 min.")
        default: String(localized: "The reminder \(subject) was already deleted", bundle: .floe, comment: "The placeholder is what the reminder is about, such as call mom.")
        }
    }
}
