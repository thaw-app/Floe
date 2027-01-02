//
//  ActionHost.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// What an action needs from the launcher around it.
struct ActionHost {
    let showHUD: (String) -> Void
    /// Hides the panel and returns it to the root, as opening a result does.
    let dismiss: () -> Void
    /// The roles a file can be opened in, each with its app: "Open in Ghostty".
    var preferredApps: [RoleApp] = []
    /// Keeps a receipt of something that changed the Mac.
    var record: (Receipt) -> Void = { _ in
        // A host that keeps none.
    }

    /// Types a search into the launcher and shows what it finds. Nil where there is no search to type into.
    var search: ((String) -> Void)?
    /// Lists the folders a file can be moved into. Nil where there is no search to list them in.
    var moveToFolder: ((URL) -> Void)?
    var quickLook: (URL) -> Void = { QuickLookPresenter.shared.show($0) }
    /// Runs a script that asks Finder for something. A test answers in its place.
    var runScript: AppleScriptRunner = AppleScript.run
    var askForAutomation: (_ app: String) -> Void = { SystemCommand.askForAutomation(toControl: $0) }
    /// Notes that a row was run.
    var used: (ActionID) -> Void = { _ in
        // A host that remembers none.
    }

    /// When a row was last run, so the edit used last can lead the others.
    var lastUsed: (ActionID) -> Date? = { _ in nil }
    /// Makes an edited copy of a file. A test answers in its place.
    var edit: (FileEdit, URL) async throws -> FileEditResult = { try await $0.run(on: $1) }
    /// Reads the text and the codes in a picture file, or the text of a PDF.
    var read: (URL) async throws -> ScreenReading = { try await FileEdit.reading(of: $0) }
}
