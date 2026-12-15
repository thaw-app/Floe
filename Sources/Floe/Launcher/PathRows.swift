//
//  PathRows.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// What path completion reaches outside the launcher through. `LauncherWindow` hands it Floe's permissions; a launcher
/// made anywhere else, a test's among them, has asked for no area and asks for none.
struct PathEnvironment {
    /// Whether the user asked for the area from Floe: until then nothing in it is listed.
    var asked: (ProtectedArea) -> Bool = { _ in false }
    /// Asks for the area. Listing a folder in it afterwards is what makes macOS ask, for an area with no permission of
    /// its own.
    var request: (ProtectedArea) -> Void = { _ in
        // Asks for nothing.
    }

    /// Opens the page of System Settings where the user allows an area they refused.
    var openSettings: (ProtectedArea) -> Void = { _ in
        // Opens nothing.
    }

    /// Desktop, Documents and Downloads go through `folders`, the permission the welcome and Settings show, which keeps
    /// its own flag. Every other area keeps its flag in `defaults`, and its page is opened with `open`.
    static func live(folders: Permission?, defaults: UserDefaults, open: @escaping (URL) -> Void) -> Self {
        Self(
            asked: { defaults.bool(forKey: $0.askedKey) },
            request: { area in
                if area == .homeFolders {
                    folders?.performRequest()
                } else {
                    defaults.set(true, forKey: area.askedKey)
                }
            },
            openSettings: { area in
                if area == .homeFolders {
                    folders?.openSettingsPane()
                } else if let url = area.settingsURL {
                    open(url)
                }
            }
        )
    }
}

/// Path completion's own rows: the row that asks for a protected area, and Tab on a completion.
final class PathRows {
    var environment = PathEnvironment()
    /// Lists the typed folder again and shows what it holds.
    var relist: () -> Void = { /* set by LauncherFeatures */ }
    /// The text in the search field.
    var query: () -> String = { "" }
    /// Puts a completed path in the search field.
    var complete: (String) -> Void = { _ in
        // Set by LauncherFeatures.
    }

    /// Counts a row as used.
    var recordUse: (String) -> Void = { _ in
        // Set by LauncherFeatures.
    }

    /// Asks for the area a typed path is in, or, once the user refused it, opens its page in System Settings. Asking
    /// lists the folder again right away: macOS holds that listing until the user answers its prompt.
    func ask(for area: ProtectedArea, refused: Bool) {
        if refused {
            environment.openSettings(area)
            return
        }
        environment.request(area)
        relist()
    }

    /// A completion of the typed path, opened, counts as used, so it ranks higher next time. Other file rows, the
    /// typed path's own among them, are found once and gone next time, and count nothing.
    func opened(_ item: RootItem, home: String = FileManager.default.homeDirectoryForCurrentUser.path) {
        guard case let .file(file) = item else { return }
        let text = query()
        guard PathCompletion.completion(of: text, with: file, home: home) != nil,
              file.url.path != TypedPath.standardized(text, home: home)
        else { return }
        recordUse(item.id)
    }

    /// Tab on a completion fills its name into the typed path. A folder gone into by Tab was chosen as surely as one
    /// opened, so it ranks the same way.
    func tab(on file: FileResult) -> Bool {
        guard let completed = PathCompletion.completion(of: query(), with: file) else { return false }
        complete(completed)
        if file.url.hasDirectoryPath {
            recordUse(RootItem.file(file).id)
        }
        return true
    }
}

extension PathRows: RowOwner {
    func open(_ item: RootItem, flags _: NSEvent.ModifierFlags) -> Bool {
        guard case let .pathAccess(area, refused) = item else { return false }
        ask(for: area, refused: refused)
        return true
    }

    func handleKey(_ keyCode: UInt16, flags: NSEvent.ModifierFlags, on item: RootItem) -> Bool {
        guard keyCode == 48, flags.isEmpty, case let .file(file) = item else { return false }
        return tab(on: file)
    }
}
