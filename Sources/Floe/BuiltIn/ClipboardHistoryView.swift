//
//  ClipboardHistoryView.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import SwiftUI
import ThawUI

/// Saved copies: a searchable list with Pinned and day sections, and a preview
/// with metadata. Return pastes (Command-V when Accessibility allows it),
/// Escape goes back to the root search.
struct ClipboardHistoryView: View {
    @ObservedObject var clipboard: ClipboardHistoryModel
    /// For the gear. Not observed: nothing here is drawn from it.
    let launcher: LauncherModel
    let focusToken: Int
    @ObservedObject var history: ClipboardHistoryStore
    /// The quick-pick keys of the first nine rows.
    var hints: [KeyCombination?] = []
    @ObservedObject var settings = AppSettings.shared
    @Environment(\.displayScale) private var displayScale
    /// The selected image's preview, loaded off the main actor, with the copy it is for.
    @State private var imagePreview: (id: UUID, preview: ClipboardImagePreview)?

    var body: some View {
        PanelSections {
            SearchBar(placeholder: String(localized: "Search clipboard history…", bundle: .floe), text: $clipboard.query, focusToken: focusToken) { kindFilter }
        } content: {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            bottomBar()
        }
    }

    private var kindFilter: some View {
        Button {
            DropdownMenu.open(ClipboardHistoryModel.kindEntries, current: clipboard.kind?.rawValue ?? "") { clipboard.kind = ClipboardEntry.Kind(rawValue: $0) }
        } label: {
            HStack(spacing: ThawSpacing.tight) {
                Text(ClipboardHistoryModel.title(of: clipboard.kind))
                Image(systemName: "chevron.up.chevron.down").font(ThawType.caption).foregroundStyle(.secondary)
            }
        }
        .fixedSize()
        .help(Text("Show one kind of copy (⌘P)", bundle: .floe, comment: "The tooltip of the clipboard history's filter, with the keys that go through its choices."))
    }

    @ViewBuilder
    private var content: some View {
        if !settings.clipboardHistoryEnabled {
            ThawEmptyState(
                systemImage: "doc.on.clipboard",
                title: "Clipboard history is off",
                caption: "Choose Floe for Clipboard in Settings › Applications to keep copies here.",
                actionTitle: "Open Settings",
                action: { launcher.panelHost.openSettings(.applications) }
            )
        } else {
            let entries = clipboard.filteredEntries()
            if history.entries.isEmpty {
                ThawEmptyState(
                    systemImage: "doc.on.clipboard",
                    title: "Nothing copied yet",
                    caption: "Copies you make show up here."
                )
            } else if entries.isEmpty {
                ThawEmptyState(
                    systemImage: "magnifyingglass",
                    title: "No copies match",
                    caption: "Try part of the copied text, link or app name."
                )
            } else {
                HStack(spacing: 0) {
                    list(entries: entries)
                    Divider()
                    preview
                        .frame(width: 250)
                }
            }
        }
    }

    private func list(entries: [ClipboardEntry]) -> some View {
        let rows = Self.rows(for: entries, hints: hints)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    // One list keeps a row's identity and shortcut together when a copy moves between days.
                    ForEach(rows) { item in
                        VStack(alignment: .leading, spacing: 0) {
                            if let heading = item.heading {
                                ListSectionHeading(title: heading, isFirst: item.index == 0)
                            }
                            row(item)
                        }
                        .id(item.id)
                    }
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .contentMargins(.all, ThawSpacing.base, for: .scrollContent)
            .onChange(of: history.entries) { clipboard.entriesChanged() }
            .onChange(of: clipboard.selection) {
                if entries.indices.contains(clipboard.selection) {
                    proxy.scrollTo(entries[clipboard.selection].id)
                }
            }
        }
    }

    private func row(_ row: Row) -> some View {
        let entry = row.entry
        return ClipboardRow(
            entry: entry,
            title: entry.shownTitle,
            subtitle: rowSubtitle(for: entry),
            selected: row.index == clipboard.selection,
            hint: row.hint,
            clipboard: clipboard
        )
        .onTapGesture(count: 2) { clipboard.paste(entry) }
        .onTapGesture { clipboard.selection = row.index }
        .accessibilityAction { clipboard.paste(entry) }
    }

    @ViewBuilder
    private var preview: some View {
        if let entry = clipboard.selectedEntry {
            ScrollView {
                VStack(alignment: .leading, spacing: ThawSpacing.row) {
                    if entry.kind == .image {
                        if let image = imagePreview(for: entry)?.image {
                            Image(decorative: image, scale: displayScale)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 160)
                        }
                    } else if let text = entry.text {
                        Text(text)
                            .textSelection(.enabled)
                            .font(entry.kind == .link ? ThawType.detail.monospaced() : ThawType.detail)
                    }
                    if entry.kind == .file {
                        ForEach(entry.filePaths ?? [], id: \.self) { path in
                            Text(URL(fileURLWithPath: path).lastPathComponent)
                                .font(ThawType.detail)
                                .lineLimit(1)
                        }
                    }
                    Divider()
                    metadata(title: "Kind", value: entry.kind.name)
                    metadata(title: "Copied", value: Self.dateFormatter.string(from: entry.date))
                    if let app = entry.sourceApp {
                        metadata(title: "App", value: app)
                    }
                    metadata(title: "Detail", value: detail(for: entry))
                    if let text = entry.recognizedText, !text.isEmpty {
                        ClipboardRecognizedText(text: text) { clipboard.copyText(of: entry) }
                    }
                }
                .padding(ThawSpacing.inset)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .task(id: entry.id) {
                guard let file = history.imageURL(for: entry) else { return }
                let preview = await ClipboardHistoryStore.preview(of: file, maxPixels: Int(250 * displayScale))
                // A task for a copy no longer selected must not overwrite the preview of the one that is.
                guard !Task.isCancelled else { return }
                imagePreview = (entry.id, preview)
            }
        } else {
            ThawEmptyState(systemImage: "doc.on.clipboard", title: "Select a copy to preview it")
        }
    }

    private func imagePreview(for entry: ClipboardEntry) -> ClipboardImagePreview? {
        imagePreview?.id == entry.id ? imagePreview?.preview : nil
    }

    private func metadata(title: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: ThawSpacing.capsuleInset) {
            Text(title).font(ThawType.caption).foregroundStyle(.secondary)
            Text(value).font(ThawType.detail).textSelection(.enabled)
        }
    }

    private func bottomBar() -> some View {
        PanelBottomBar {
            OpenSettingsButton(model: launcher)
            Spacer(minLength: 0)
            if let entry = clipboard.selectedEntry {
                ShortcutHintButton(title: ClipboardRow.pinTitle(for: entry)) { clipboard.togglePin(entry) } hint: {
                    KeyCapView(systemImage: "pin")
                }
                ShortcutHintButton(title: ClipboardRow.deleteTitle) { clipboard.delete(entry) } hint: {
                    KeyCapView(text: "⇧")
                    KeyCapView(text: "⌫")
                }
                if entry.namesQuickLookFiles {
                    ShortcutHintButton(title: String(localized: "Quick Look", bundle: .floe, comment: "A button that previews the copied files.")) { clipboard.preview(entry) } hint: {
                        KeyCapView(text: "⌘")
                        KeyCapView(text: "Y")
                    }
                }
                ShortcutHintButton(title: String(localized: "Copy", bundle: .floe, comment: "A button that copies the selected entry.")) { clipboard.copy(entry) } hint: {
                    KeyCapView(text: "⌘")
                    KeyCapView(text: "C")
                }
                if entry.hasFormatting {
                    ShortcutHintButton(title: ClipboardEntry.pastePlainTitle) { clipboard.paste(entry, plain: true) } hint: {
                        KeyCapView(text: "⇧")
                        KeyCapView(systemImage: "return")
                    }
                }
                ShortcutHintButton(title: String(localized: "Paste", bundle: .floe, comment: "A button that pastes the selected entry.")) { clipboard.paste(entry) } hint: {
                    KeyCapView(systemImage: "return")
                }
            }
        }
    }

    private func rowSubtitle(for entry: ClipboardEntry) -> String {
        var parts: [String] = [Self.timeFormatter.string(from: entry.date)]
        if let app = entry.sourceApp {
            parts.append(app)
        }
        if entry.kind == .link, let text = entry.text, let host = URL(string: text)?.host {
            parts.append(host)
        }
        return parts.joined(separator: " · ")
    }

    private func detail(for entry: ClipboardEntry) -> String {
        switch entry.kind {
        case .text, .link:
            let count = (entry.text ?? "").count
            return String(localized: "\(count) characters", bundle: .floe, comment: "How long a copied text is.")
        case .file:
            let count = entry.filePaths?.count ?? 0
            return String(localized: "\(count) files", bundle: .floe, comment: "How many files were copied together.")
        case .image:
            if let bytes = imagePreview(for: entry)?.bytes {
                return Self.byteFormatter.string(fromByteCount: Int64(bytes))
            }
            return String(localized: "Image", bundle: .floe, comment: "A copied picture.")
        }
    }
}

extension ClipboardEntry {
    /// What its row is titled: an entry with no text of its own, such as a picture, goes by its kind.
    var shownTitle: String {
        title.allSatisfy(\.isWhitespace) ? kind.name : title
    }
}

extension ClipboardHistoryView {
    struct Row: Identifiable {
        let entry: ClipboardEntry
        let index: Int
        let hint: KeyCombination?
        let heading: String?
        var id: UUID { entry.id }
    }

    /// The entries are already in shortcut order, with pins first and the newest copies first within each group.
    static func rows(for entries: [ClipboardEntry], hints: [KeyCombination?], calendar: Calendar = .current) -> [Row] {
        entries.enumerated().map { index, entry in
            let previous = index > 0 ? entries[index - 1] : nil
            return Row(entry: entry, index: index, hint: hints.hint(at: index), heading: heading(for: entry, after: previous, calendar: calendar))
        }
    }

    private static func heading(for entry: ClipboardEntry, after previous: ClipboardEntry?, calendar: Calendar) -> String? {
        if entry.pinned {
            return previous == nil ? String(localized: "Pinned", bundle: .floe, comment: "The heading over the copies the user pinned.") : nil
        }
        if let previous, !previous.pinned, calendar.isDate(entry.date, inSameDayAs: previous.date) {
            return nil
        }
        let day = calendar.startOfDay(for: entry.date)
        if calendar.isDateInToday(day) {
            return String(localized: "Today", bundle: .floe, comment: "The heading over what was copied today.")
        }
        if calendar.isDateInYesterday(day) {
            return String(localized: "Yesterday", bundle: .floe, comment: "The heading over what was copied yesterday.")
        }
        return dateFormatter.string(from: day)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()
}

/// One copy. While the pointer is over it, Pin and Delete buttons take the place of its pin mark.
private struct ClipboardRow: View {
    let entry: ClipboardEntry
    let title: String
    let subtitle: String
    let selected: Bool
    let hint: KeyCombination?
    let clipboard: ClipboardHistoryModel
    @State private var isHovering = false

    static func pinTitle(for entry: ClipboardEntry) -> String {
        entry.pinned
            ? String(localized: "Unpin", bundle: .floe, comment: "A button that takes a copy off the pinned list.")
            : String(localized: "Pin", bundle: .floe, comment: "A button that keeps a copy at the top of the list.")
    }

    static let deleteTitle = String(localized: "Delete", bundle: .floe, comment: "A button that removes a copy from the history.")

    var body: some View {
        HStack(spacing: ThawSpacing.row) {
            ListRowIcon(source: .symbol(entry.kind.symbol))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(1)
                Text(subtitle)
                    .font(ThawType.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: ThawSpacing.base)
            if isHovering {
                if entry.asSnippet != nil {
                    button(ClipboardEntry.saveAsSnippetTitle, symbol: "text.badge.plus") { clipboard.saveAsSnippet(entry) }
                }
                button(Self.pinTitle(for: entry), symbol: entry.pinned ? "pin.slash" : "pin") { clipboard.togglePin(entry) }
                button(Self.deleteTitle, symbol: "trash") { clipboard.delete(entry) }
            } else if entry.pinned {
                Image(systemName: "pin.fill").font(ThawType.caption).foregroundStyle(.secondary)
                    .accessibilityLabel("Pinned")
            }
            QuickPickCap(keys: hint)
        }
        .font(ThawType.body)
        .modifier(RowBackground(selected: selected))
        .modifier(PointerHover(isHovering: $isHovering))
        .accessibilityAction(named: Self.pinTitle(for: entry)) { clipboard.togglePin(entry) }
        .accessibilityAction(named: Self.deleteTitle) { clipboard.delete(entry) }
    }

    private func button(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(ThawType.caption)
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
                .thawRowHover(in: Circle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// The text read from a copied image, under its preview, with a button that copies it.
private struct ClipboardRecognizedText: View {
    let text: String
    let copy: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: ThawSpacing.capsuleInset) {
            HStack {
                Text("Text in Image", bundle: .floe, comment: "The heading over the text read from a copied image.")
                    .font(ThawType.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button(String(localized: "Copy Text", bundle: .floe, comment: "A button that copies the text read from a copied image."), action: copy)
                    .buttonStyle(.link)
                    .font(ThawType.caption)
            }
            Text(text).font(ThawType.detail).textSelection(.enabled)
        }
    }
}
