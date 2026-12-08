//
//  Selection.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics

/// Errors with the message the extension sees.
enum SelectionError: LocalizedError {
    case accessibilityOff
    case noSelectedText
    case finderNotFrontmost
    case finderEmpty
    case finderAutomation(String)
    /// macOS refused the script (error -1743): Floe may not control Finder.
    case automationRefused

    var errorDescription: String? {
        switch self {
        case .accessibilityOff:
            String(localized: "Getting the selected text needs Accessibility access. Turn it on under System Settings › Privacy & Security › Accessibility.", bundle: .floe)
        case .noSelectedText:
            // The sentence Raycast's API fails with, which an extension may look for. It stays as written.
            "Unable to get selected text from frontmost application"
        case .finderNotFrontmost:
            String(localized: "The Finder isn't frontmost, so there is no Finder selection to read.", bundle: .floe)
        case .finderEmpty:
            String(localized: "No files are selected in the Finder.", bundle: .floe)
        case let .finderAutomation(details):
            details
        case .automationRefused:
            String(localized: "Floe needs Automation access to read the Finder selection. Turn it on under System Settings › Privacy & Security › Automation, then try again. (-1743)", bundle: .floe)
        }
    }
}

/// The selected text of the frontmost app: what Accessibility reports, else a borrowed Command-C.
nonisolated enum SelectedText {
    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    @concurrent
    static func current() async throws -> String {
        guard isTrusted else { throw SelectionError.accessibilityOff }
        if let text = accessibilitySelectedText(), !text.isEmpty {
            return text
        }
        return try await copiedSelectedText()
    }

    /// Whatever the focused element reports as selected. Each element is asked with the same 0.25 s
    /// limit the menu bar scan uses, so a hung app costs a quarter second, not the system default.
    static func accessibilitySelectedText() -> String? {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.25)
        // On the system-wide element the limit is the whole process's, so it is given back.
        defer { AXUIElementSetMessagingTimeout(systemWide, 0) }
        var app: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedApplicationAttribute as CFString, &app) == .success, let app, CFGetTypeID(app) == AXUIElementGetTypeID()
        else { return nil }
        // swiftlint:disable:next force_cast
        let appElement = app as! AXUIElement
        AXUIElementSetMessagingTimeout(appElement, 0.25)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focused) == .success, let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        // swiftlint:disable:next force_cast
        let element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.25)
        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXSelectedText" as CFString, &selected) == .success else { return nil }
        if let text = selected as? String, !text.isEmpty {
            return text
        }
        return nil
    }

    /// Borrows the pasteboard with Command-C, then restores it only when nothing else changed it. Only text the
    /// copy put there counts: what was on the clipboard before may be a password, and is no selection.
    static func copiedSelectedText(from pasteboard: NSPasteboard = .general, copy: () -> Void = simulateCommandC) async throws -> String {
        let saved = SavedPasteboard.capture(pasteboard)
        let before = pasteboard.changeCount
        copy()
        for _ in 0 ..< 10 where pasteboard.changeCount == before {
            try? await Task.sleep(for: .milliseconds(50))
        }
        let afterCopy = pasteboard.changeCount
        let copied = afterCopy == before ? nil : pasteboard.string(forType: .string)
        // Only restore when the pasteboard still holds what Command-C put there.
        if afterCopy != before, pasteboard.changeCount == afterCopy {
            saved.restore(to: pasteboard)
        }
        let text = (copied ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw SelectionError.noSelectedText }
        return text
    }

    static func simulateCommandC() {
        KeySimulation.command(keyCode: 8)
    }
}

/// The Finder's selection, as POSIX paths.
enum FinderSelection {
    /// Each path goes out as the numbers of its characters, since a file's name may hold a line break and
    /// so no character can stand between two paths. `id of` counts by Unicode scalars, as Swift reads them back.
    static nonisolated let codesHandler = """
    on codes(pathText)
      set AppleScript's text item delimiters to ","
      return (id of pathText) as text
    end codes
    """

    private static nonisolated let selectionScript = codesHandler + """

    tell application "Finder"
      set out to ""
      repeat with itemRef in (get selection)
        set out to out & my codes(POSIX path of (itemRef as alias)) & linefeed
      end repeat
      return out
    end tell
    """

    /// Where a new folder would land: the front window's folder, or the desktop without a window.
    private static nonisolated let folderScript = codesHandler + """

    tell application "Finder" to return my codes(POSIX path of (insertion location as alias))
    """

    static func current() async throws -> [[String: String]] {
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else {
            throw SelectionError.finderNotFrontmost
        }
        let paths = try await paths(from: selectionScript)
        guard !paths.isEmpty else { throw SelectionError.finderEmpty }
        return paths.map { ["path": $0] }
    }

    /// What is selected, or the front window's folder when nothing is. Finder need not be frontmost.
    static nonisolated func selectionOrFolder() async throws -> [URL] {
        let selected = try await paths(from: selectionScript)
        return try await (selected.isEmpty ? paths(from: folderScript) : selected).map { URL(fileURLWithPath: $0) }
    }

    /// The front window's folder, or the desktop without a window. Finder need not be frontmost.
    static func folder() async throws -> URL {
        guard let path = try await paths(from: folderScript).first else { throw SelectionError.finderEmpty }
        return URL(fileURLWithPath: path)
    }

    /// The paths a script answers with, one per line, each as its characters' numbers with commas between.
    /// A line that is not such numbers is left out, so no answer is taken for a path it does not name.
    static nonisolated func paths(inAnswer answer: String) -> [String] {
        answer.split(separator: "\n").compactMap { line in
            var path = String.UnicodeScalarView()
            for code in line.split(separator: ",") {
                guard let value = UInt32(code), let scalar = Unicode.Scalar(value) else { return nil }
                path.append(scalar)
            }
            return path.isEmpty ? nil : String(path)
        }
    }

    private static nonisolated func paths(from script: String) async throws -> [String] {
        let execution = await AppleScript.execute(script)
        if execution.hasError {
            if execution.isRefused {
                throw SelectionError.automationRefused
            }
            throw SelectionError.finderAutomation(execution.errorMessage ?? String(localized: "The Finder selection couldn't be read.", bundle: .floe))
        }
        return paths(inAnswer: execution.text ?? "")
    }
}

/// One snapshot of the general pasteboard, restored only when asked.
nonisolated enum SavedPasteboard {
    struct Snapshot {
        let items: [(types: [NSPasteboard.PasteboardType], dataByType: [NSPasteboard.PasteboardType: Data])]
    }

    static func capture(_ pasteboard: NSPasteboard) -> Snapshot {
        var items: [(types: [NSPasteboard.PasteboardType], dataByType: [NSPasteboard.PasteboardType: Data])] = []
        for item in pasteboard.pasteboardItems ?? [] {
            var dataByType: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dataByType[type] = data
                }
            }
            items.append((types: item.types, dataByType: dataByType))
        }
        return Snapshot(items: items)
    }
}

nonisolated extension SavedPasteboard.Snapshot {
    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        for entry in items {
            let item = NSPasteboardItem()
            for type in entry.types {
                if let data = entry.dataByType[type] {
                    item.setData(data, forType: type)
                }
            }
            pasteboard.writeObjects([item])
        }
    }
}

/// The markers of nspasteboard.org, which clipboard managers agree on.
nonisolated extension NSPasteboard.PasteboardType {
    /// For what no clipboard history should keep, such as a password.
    static let concealed = Self("org.nspasteboard.ConcealedType")
    /// For content a program put back, which clipboard managers already hold.
    static let transient = Self("org.nspasteboard.TransientType")
    /// For content a program made rather than the user copied.
    static let autoGenerated = Self("org.nspasteboard.AutoGeneratedType")
}

/// Clipboard content with text, HTML and file, as Raycast's API takes it.
enum PasteboardContent {
    @discardableResult
    static func write(text: String, html: String?, file: String?, concealed: Bool = false, to pasteboard: NSPasteboard = .general) -> Bool {
        pasteboard.clearContents()
        var wrote = false
        if let file, !file.isEmpty {
            let url = URL(fileURLWithPath: (file as NSString).expandingTildeInPath)
            wrote = pasteboard.writeObjects([url as NSURL]) || wrote
        }
        if let html, !html.isEmpty {
            wrote = pasteboard.setString(html, forType: .html) || wrote
        }
        if !text.isEmpty || !wrote {
            wrote = pasteboard.setString(text, forType: .string) || wrote
        }
        if concealed {
            // The marker clipboard managers agreed on for what they should not keep, Floe's own history among them.
            pasteboard.setString("", forType: .concealed)
        }
        return wrote
    }

    static func read(from pasteboard: NSPasteboard = .general) -> [String: String] {
        var result: [String: String] = ["text": pasteboard.string(forType: .string) ?? ""]
        if let html = pasteboard.string(forType: .html), !html.isEmpty {
            result["html"] = html
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], let first = urls.first, first.isFileURL {
            result["file"] = first.path
        } else if let fileString = pasteboard.string(forType: .fileURL), !fileString.isEmpty {
            result["file"] = URL(string: fileString)?.path ?? fileString
        }
        return result
    }

    /// The copy `offset` places back in the history, newest first, as `read` answers. Raycast goes back
    /// at most five; past that, or past the history's end, the text is empty, as Raycast's empty slot is.
    static func copy(offset: Int, in entries: [ClipboardEntry], directory: URL, seal: ClipboardSeal = .app) -> [String: String] {
        guard offset <= 5, entries.indices.contains(offset) else { return ["text": ""] }
        let entry = entries[offset]
        switch entry.kind {
        case .text, .link:
            return ["text": entry.text ?? ""]
        case .file:
            guard let first = entry.filePaths?.first else { return ["text": ""] }
            return ["text": first, "file": first]
        case .image:
            guard let name = entry.imageFile, let file = readableCopy(of: name, in: directory, seal: seal) else { return ["text": ""] }
            return ["text": "", "file": file.path]
        }
    }
}

extension PasteboardContent {
    private static var readableFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Floe Clipboard")
    }

    /// The image as a plain file an extension can open: the stored one is sealed. The six latest are kept, as many
    /// as Raycast reads back, in a folder of the user's own in the temporary directory, which Time Machine skips.
    static func readableCopy(of name: String, in directory: URL, seal: ClipboardSeal) -> URL? {
        guard let data = ClipboardHistoryStore.storedFile(name, in: directory, seal: seal) else { return nil }
        keepLatestReadableCopies(5)
        let folder = readableFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // The folder may be left from before with wider permissions, which creating it again would not change.
        PrivateStorage.restrict(folder, to: 0o700)
        let file = folder.appendingPathComponent(name)
        guard (try? data.write(to: file, options: .atomic)) != nil else { return nil }
        PrivateStorage.restrict(file, to: 0o600)
        return file
    }

    private static func keepLatestReadableCopies(_ count: Int) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let copies = (try? FileManager.default.contentsOfDirectory(at: readableFolder, includingPropertiesForKeys: Array(keys))) ?? []
        let newestFirst = copies.sorted {
            let first = (try? $0.resourceValues(forKeys: keys).contentModificationDate) ?? .distantPast
            let second = (try? $1.resourceValues(forKeys: keys).contentModificationDate) ?? .distantPast
            return first > second
        }
        for copy in newestFirst.dropFirst(count) {
            try? FileManager.default.removeItem(at: copy)
        }
    }

    /// An image leaving the history, deleted or past its limits, takes its readable copy with it.
    static func removeReadableCopy(of name: String) {
        try? FileManager.default.removeItem(at: readableFolder.appendingPathComponent(name))
    }

    /// Clearing the history takes the readable copies with it.
    static func removeReadableCopies() {
        try? FileManager.default.removeItem(at: readableFolder)
    }
}

/// Command keystrokes posted to the frontmost app. Needs Accessibility access to land.
nonisolated enum KeySimulation {
    /// Where the keys go: the system's event stream, as if typed. Tests pass their own, so no key reaches the Mac.
    typealias Post = (CGEvent) -> Void
    static func system(_ event: CGEvent) {
        event.post(tap: .cghidEventTap)
    }

    static func command(keyCode: CGKeyCode, post: Post = system) {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true), let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false)
        else { return }
        down.flags = .maskCommand
        up.flags = .maskCommand
        post(down)
        post(up)
    }

    /// Pastes (Command-V) into whatever is frontmost.
    static func paste() {
        command(keyCode: 9)
    }

    /// Whether keys can be posted to other apps: Accessibility has to be granted.
    static var canPress: Bool {
        AXIsProcessTrusted()
    }

    /// Pastes, as paste(movingLeft:) does, once Floe is out of the way: the app in front, not Floe, has to be the one
    /// that reads the keys. Never sooner than 0.15 s, the pause Floe used before, and no later than a second.
    @MainActor
    static func pasteWhenClear(
        movingLeft count: Int = 0,
        isClear: @escaping () -> Bool = { NSApp.keyWindow == nil && NSWorkspace.shared.frontmostApplication?.processIdentifier != ProcessInfo.processInfo.processIdentifier },
        press: @escaping (Int) -> Void = { paste(movingLeft: $0) }
    ) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            var waits = 0
            while !isClear(), waits < 17 {
                try? await Task.sleep(for: .milliseconds(50))
                waits += 1
            }
            press(count)
        }
    }

    /// The most Left arrows a paste is followed by. Past it the cursor stays at the end of what was pasted.
    static let maxMoveLeft = 2000

    /// Pastes, then moves the text cursor left over the last characters pasted, one Left arrow each, down and up.
    /// Posted together, so the arrows go where the paste went, and each as it is made, so none are held. Past
    /// maxMoveLeft the cursor stays at the end.
    static func paste(movingLeft count: Int, post: Post = system) {
        command(keyCode: 9, post: post)
        guard count <= maxMoveLeft else { return }
        for _ in 0 ..< max(0, count) {
            for keyDown in [true, false] {
                guard let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_LeftArrow), keyDown: keyDown) else { continue }
                // A keyboard's own arrow keys carry these flags, Fn among them: Fn-Left is a key of its own, Home.
                event.flags = CGEventFlags([.maskNumericPad, .maskSecondaryFn])
                post(event)
            }
        }
    }
}
