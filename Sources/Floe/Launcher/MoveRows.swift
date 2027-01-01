//
//  MoveRows.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// Move to Folder: the file that waits for a folder, the folders offered for it and the move.
final class MoveRows {
    var host = RowHost()
    /// Types a search into the launcher.
    var search: (String) -> Void = { _ in
        // Set by LauncherFeatures.
    }

    var destinations = MoveDestinations()
    /// Whether the folders files went to are kept. Off, none is kept and none is offered, also where an imported
    /// file switched it off and nothing was forgotten yet.
    var remembers: () -> Bool = {
        // Set by LauncherFeatures. Until then none is kept.
        false
    }

    /// Moves the file. A test answers in its place.
    var mover: (URL, URL) async throws -> FileMoveResult = { try await FileMove.move($0, to: $1) }
    /// The file that waits for its folder, from the action until the launcher goes back to the root.
    private(set) var moving: URL?

    private(set) lazy var scope = MoveToFolderScope(
        moving: { [weak self] in self?.moving },
        recent: { [weak self] in self?.remembered(for: $0) ?? [] }
    )

    static var returnTitle: String {
        String(localized: "Move Here", bundle: .floe, comment: "A button that moves a file into the selected folder.")
    }

    /// Move to Folder on a file: the search lists folders for it.
    func begin(_ file: URL) {
        moving = file
        search(MoveToFolderScope.word + " ")
    }

    func end() {
        moving = nil
    }

    /// The folders files of a kind went to before, none while they are not kept.
    func remembered(for kind: String) -> [String] {
        remembers() ? destinations.folders(for: kind) : []
    }

    /// Return on a folder: the panel goes, and the HUD says where the file went or why it stayed.
    @discardableResult
    func move(to target: MoveTarget) -> Task<Void, Never> {
        let name = target.file.lastPathComponent
        let folder = target.folder
        host.leave()
        return Task {
            do {
                let result = try await mover(target.file, folder.url)
                // Asked once the move is made, so switching it off meanwhile counts.
                if remembers() {
                    destinations.record(folder.url, for: FileMove.kind(of: target.file))
                }
                host.record(.moved(result))
                host.showHUD(Self.moved(name, to: folder.name, as: result.moved.lastPathComponent))
            } catch {
                let reason = error as? FileMoveError ?? .failed
                if reason == .noFolder {
                    destinations.forget(folder.url)
                }
                host.showHUD(reason.message(for: name, folder: folder.name))
            }
        }
    }

    /// What the HUD says of a move, with the name the file has now when its own was taken.
    static func moved(_ name: String, to folder: String, as placed: String) -> String {
        guard placed != name else {
            return String(localized: "Moved \(name) to \(folder)", bundle: .floe, comment: "The first placeholder is a file name, the second the name of the folder it went into.")
        }
        return String(localized: "Moved \(name) to \(folder) as \(placed)", bundle: .floe, comment: "The first placeholder is a file name, the second a folder's name, the third the name the file has there, as its own was taken.")
    }
}

extension MoveRows: RowOwner {
    func returnTitle(for item: RootItem) -> String? {
        guard case .moveTarget = item else { return nil }
        return Self.returnTitle
    }

    func open(_ item: RootItem, flags _: NSEvent.ModifierFlags) -> Bool {
        guard case let .moveTarget(target) = item else { return false }
        move(to: target)
        return true
    }
}
