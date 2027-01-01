//
//  FileEditActions.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit

/// The quick edits as rows of a file's Actions menu.
enum FileEditActions {
    static var makeSmallerTitle: String {
        String(localized: "Make Smaller", bundle: .floe, comment: "An action on a file: writes a copy that takes less space.")
    }

    static var convertTitle: String {
        String(localized: "Convert To", bundle: .floe, comment: "The title of a submenu that lists file formats, such as PNG and JPEG.")
    }

    static var resizeTitle: String {
        String(localized: "Resize", bundle: .floe, comment: "The title of a submenu that lists sizes to make a picture.")
    }

    static var removeBackgroundTitle: String {
        String(localized: "Remove Background", bundle: .floe, comment: "An action on a picture: writes a copy with only its subject.")
    }

    static var extractSoundTitle: String {
        String(localized: "Extract Sound", bundle: .floe, comment: "An action on a video: writes its sound as a file of its own.")
    }

    static var makeGIFTitle: String {
        String(localized: "Make GIF", bundle: .floe, comment: "An action on a video: writes it as an animated GIF.")
    }

    static var copyTextTitle: String {
        String(localized: "Copy Text", bundle: .floe, comment: "A button that copies the text read from a copied image.")
    }

    /// The edits of a file of this kind, the one used last first. None for a kind Floe edits nothing of. The kind
    /// is what the file's name says, so nothing is read from the disk.
    static func actions(for file: URL, host: ActionHost) -> [ItemAction] {
        if ImageEdits.type(of: file) != nil {
            return lastUsedFirst(imageActions(for: file, host: host), host: host)
        }
        if PDFEdits.isPDF(file) {
            return lastUsedFirst(pdfActions(for: file, host: host), host: host)
        }
        return VideoEdits.isVideo(file) ? lastUsedFirst(videoActions(for: file, host: host), host: host) : []
    }

    private static func videoActions(for file: URL, host: ActionHost) -> [ItemAction] {
        [
            makeSmaller(file, host: host),
            ItemAction(title: extractSoundTitle, symbol: "waveform", id: .extractSound) { start(.extractSound, as: .extractSound, on: file, host: host) },
            ItemAction(title: makeGIFTitle, symbol: "photo.stack", id: .makeGIF) { start(.makeGIF, as: .makeGIF, on: file, host: host) },
        ]
    }

    private static func makeSmaller(_ file: URL, host: ActionHost) -> ItemAction {
        ItemAction(title: makeSmallerTitle, symbol: "arrow.down.right.and.arrow.up.left", id: .makeSmaller) { start(.smaller, as: .makeSmaller, on: file, host: host) }
    }

    private static func copyText(_ file: URL, host: ActionHost) -> ItemAction {
        ItemAction(title: copyTextTitle, symbol: "text.viewfinder", id: .copyText) { copyText(in: file, host: host) }
    }

    private static func pdfActions(for file: URL, host: ActionHost) -> [ItemAction] {
        [makeSmaller(file, host: host), copyText(file, host: host)]
    }

    private static func imageActions(for file: URL, host: ActionHost) -> [ItemAction] {
        let formats = ImageEdits.conversions(for: file).map { format in
            ItemAction(title: format.title, symbol: "photo") { start(.convert(format), as: .convert, on: file, host: host) }
        }
        let sizes = ImageEdits.Size.offered.map { size in
            ItemAction(title: title(of: size), symbol: "photo") { start(.resize(size), as: .resize, on: file, host: host) }
        }
        return [
            makeSmaller(file, host: host),
            ItemAction(title: convertTitle, symbol: "arrow.triangle.2.circlepath", children: formats, id: .convert),
            ItemAction(title: resizeTitle, symbol: "arrow.up.left.and.arrow.down.right", children: sizes, id: .resize),
            ItemAction(title: removeBackgroundTitle, symbol: "person.and.background.dotted", id: .removeBackground) { start(.removeBackground, as: .removeBackground, on: file, host: host) },
            copyText(file, host: host),
        ]
    }

    static func title(of size: ImageEdits.Size) -> String {
        switch size {
        case let .scale(share): share.formatted(.percent)
        // The number is written as it is, with nothing between its digits: 1920, as a screen's size is.
        case let .longerSide(pixels): String(localized: "\(String(pixels)) px", bundle: .floe, comment: "A size to make a picture: the placeholder is how many pixels its longer side gets, such as 1920.")
        }
    }

    /// Floe's order, with the row used most recently moved to the front.
    static func lastUsedFirst(_ rows: [ItemAction], host: ActionHost) -> [ItemAction] {
        let used = rows.enumerated().compactMap { index, row in
            row.id.flatMap(host.lastUsed).map { (index: index, date: $0) }
        }
        guard let last = used.max(by: { $0.date < $1.date })?.index else { return rows }
        var rows = rows
        rows.insert(rows.remove(at: last), at: 0)
        return rows
    }

    /// Runs an edit once the panel is gone and says what came of it. The new file gets a receipt, which is how the
    /// edit is undone. The task is for tests to wait on.
    @discardableResult
    static func start(_ edit: FileEdit, as id: ActionID, on file: URL, host: ActionHost) -> Task<Void, Never> {
        let name = file.lastPathComponent
        host.used(id)
        host.dismiss()
        if VideoEdits.isVideo(file) {
            // A video takes a while, so the wait is said to be one.
            host.showHUD(String(localized: "Working on \(name)…", bundle: .floe, comment: "Shown when an edit of a video starts, which can take a minute. The placeholder is a file name."))
        }
        return Task {
            do {
                let result = try await host.edit(edit, file)
                host.record(.edited(result, from: name))
                host.showHUD(String(localized: "Made \(result.output.lastPathComponent), \(result.sizes)", bundle: .floe, comment: "Shown after Floe wrote an edited copy of a file. The first placeholder is the new file's name, the second the sizes before and after, such as 4.2 MB → 1.1 MB."))
            } catch {
                host.showHUD(message(for: error, name: name, otherwise: .failed))
            }
        }
    }

    /// Copies what is read in a picture or a PDF. `copy` puts it on the clipboard; a test takes it instead.
    @discardableResult
    static func copyText(in file: URL, host: ActionHost, copy: @escaping (String) -> Void = { NSPasteboard.general.copy($0) }) -> Task<Void, Never> {
        let name = file.lastPathComponent
        host.used(.copyText)
        host.dismiss()
        return Task {
            do {
                guard let found = try await ScreenTools.copied(from: host.read(file)) else {
                    host.showHUD(String(localized: "No text was found there", bundle: .floe))
                    return
                }
                copy(found.text)
                host.showHUD(found.line)
            } catch {
                host.showHUD(message(for: error, name: name, otherwise: .unreadable))
            }
        }
    }

    /// What the HUD says of an error. One that is not Floe's own is said as `otherwise`, which fits what was
    /// being done: it may have come of reading, of writing or of the work between them.
    private static func message(for error: Error, name: String, otherwise: FileEditError) -> String {
        guard let error = error as? FileEditError else {
            // The system's own description would name the file.
            Log.app.error("A file was not edited: \((error as NSError).domain) \((error as NSError).code)")
            return otherwise.message(for: name)
        }
        return error.message(for: name)
    }
}

extension Receipt {
    /// The receipt of a file an edit wrote, with the size and date that say later whether it was changed, as the
    /// edit measured them: the file is not read here. `source` is the name of the file that was edited.
    nonisolated static func edited(_ result: FileEditResult, from source: String, now: Date = Date()) -> Receipt {
        let place = (result.output.path as NSString).abbreviatingWithTildeInPath
        var receipt = Receipt(date: now, kind: .fileEdit, subject: result.output.lastPathComponent, detail: place, original: result.output.path)
        receipt.size = result.after
        receipt.modified = result.modified
        receipt.detail += "\n" + String(localized: "From \(source), \(result.sizes)", bundle: .floe, comment: "A line of a receipt for a file Floe wrote by editing another. The first placeholder is the name of the file that was edited, the second the sizes before and after, such as 4.2 MB → 1.1 MB.")
        return receipt
    }
}
