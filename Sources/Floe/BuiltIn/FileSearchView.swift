//
//  FileSearchView.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import QuickLook
import QuickLookThumbnailing
import SwiftUI
import ThawUI

/// The file search: a query field above a list of files beside a preview of
/// the selected file, and the file's actions below.
struct FileSearchView: View {
    @ObservedObject var search: FileSearchModel
    @ObservedObject var spotlight: FileSearch
    /// For the gear and the Actions menu. Not observed: nothing here is drawn from it.
    let launcher: LauncherModel
    let focusToken: Int
    /// The quick-pick keys of the first nine rows.
    var hints: [KeyCombination?] = []

    var body: some View {
        PanelSections {
            SearchBar(placeholder: String(localized: "Search files…", bundle: .floe), text: $search.query, focusToken: focusToken, isLoading: spotlight.isSearching) { EmptyView() }
        } content: {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .actionPanel(launcher.actionPanel)
            bottomBar
        }
    }

    /// Either the matching files or the state that explains why there are none.
    @ViewBuilder
    private var content: some View {
        let results = spotlight.results
        if spotlight.isSearching, results.isEmpty {
            ThawEmptyState(systemImage: "doc", title: "Searching files…", isLoading: true)
        } else if results.isEmpty, search.query.isEmpty {
            ThawEmptyState(
                systemImage: "doc",
                title: "No recent files",
                caption: "Files you open will show up here."
            )
        } else if results.isEmpty {
            ThawEmptyState(
                systemImage: "magnifyingglass",
                title: "No files match",
                caption: "Try part of a file's name."
            )
        } else {
            HStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, file in
                                FileSearchRow(file: file, selected: index == search.selection, hint: hints.hint(at: index))
                                    .id(file.id)
                                    .onTapGesture(count: 2) { search.openSelectedFile() }
                                    .onTapGesture { search.selection = index }
                                    .accessibilityAction {
                                        search.selection = index
                                        search.openSelectedFile()
                                    }
                            }
                        }
                    }
                    .scrollEdgeEffectStyle(.soft, for: .vertical)
                    .contentMargins(.all, ThawSpacing.base, for: .scrollContent)
                    .onChange(of: search.selection) {
                        if results.indices.contains(search.selection) {
                            proxy.scrollTo(results[search.selection].id)
                        }
                    }
                }
                Divider()
                if let file = search.selectedFile {
                    FilePreview(file: file, rowKeys: search.rowKeys(for: file), askedArea: search.askedArea)
                        .frame(width: 250)
                } else {
                    Color.clear.frame(width: 250)
                }
            }
        }
    }

    private var bottomBar: some View {
        PanelBottomBar {
            OpenSettingsButton(model: launcher)

            Spacer(minLength: 0)

            ShortcutHintButton(title: search.returnTitle) { search.openSelectedFile() } hint: {
                KeyCapView(systemImage: "return")
            }
            ShortcutHintButton(title: String(localized: "Show in Finder", bundle: .floe)) { search.run(.showInFinder) } hint: {
                if let keys = search.rowKeys(for: search.selectedFile).key(for: .showInFinder) {
                    KeyCaps(keys: keys)
                }
            }
            // The rest of what a file can do is in the menu, with its keys.
            ActionsButton(model: launcher) { $0.fileSearch.selectedFile.map($0.fileSearch.actions) ?? [] }
        }
    }
}

struct FileSearchRow: View {
    let file: FileResult
    let selected: Bool
    var hint: KeyCombination?

    var body: some View {
        PaletteRow(title: file.name, subtitle: nil, selected: selected, matched: file.matched) {
            AppIconView(path: file.url.path, size: 24)
        } trailing: {
            HStack(spacing: ThawSpacing.compact) {
                Text(file.folderName())
                    .font(ThawType.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                QuickPickCap(keys: hint)
            }
        }
        .accessibilityElement(children: .combine)
        // The label stands for the row's text, so it names the quick-pick keys the row shows too.
        .accessibilityLabel(hint.map { keys in Text("\(file.name), \(file.folderName()), \(keys.displayValue)") } ?? Text("\(file.name), \(file.folderName())"))
    }
}

struct FilePreview: View {
    let file: FileResult
    /// What Return does on the file, as the bottom bar says it.
    let rowKeys: ActionKeys
    var askedArea: (ProtectedArea) -> Bool = { _ in false }

    private var values: URLResourceValues {
        let keys: Set<URLResourceKey> = [.localizedTypeDescriptionKey, .fileSizeKey, .isDirectoryKey, .isPackageKey, .contentModificationDateKey]
        return (try? file.url.resourceValues(forKeys: keys)) ?? URLResourceValues()
    }

    var body: some View {
        let values = values
        VStack(alignment: .leading, spacing: ThawSpacing.inset) {
            if showsContents(values) {
                FolderPreview(url: file.url, name: file.name, kind: values.localizedTypeDescription, askedArea: askedArea)
            } else {
                FileThumbnail(url: file.url, maxHeight: 180)
                Text(file.name)
                    .font(ThawFont(.system(.title3, weight: .semibold)))
                    .lineLimit(2)
            }
            VStack(alignment: .leading, spacing: ThawSpacing.compact) {
                if !showsContents(values), let kind = values.localizedTypeDescription {
                    FileMetaRow(label: "Kind") { Text(kind).lineLimit(1) }
                }
                if values.isDirectory != true, let size = values.fileSize {
                    FileMetaRow(label: "Size") {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                    }
                }
                if let modified = values.contentModificationDate {
                    FileMetaRow(label: "Modified") {
                        Text(modified.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                if let lastUsed = file.lastUsed {
                    FileMetaRow(label: "Last opened") {
                        Text(lastUsed.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                FileMetaRow(label: "Where") {
                    Text(file.displayPath).font(ThawType.detail.monospaced()).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
            }
            Spacer(minLength: 0)
            // The bottom bar shows Return's action but not these keys; one per line, so each wraps in the full width.
            VStack(alignment: .leading, spacing: ThawSpacing.compact) {
                if let quickLook = rowKeys.key(for: .quickLook) {
                    Text("\(quickLook.displayValue) Quick Look", comment: "A hint under a file's preview: keys, then what they do.").foregroundStyle(.secondary)
                }
                if let copyPath = rowKeys.key(for: .copyPath) {
                    Text("\(copyPath.displayValue) Copy Path", comment: "A hint under a file's preview: keys, then what they do.").foregroundStyle(.secondary)
                }
            }
            .font(ThawType.sublabel)
        }
        .padding(ThawSpacing.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// A folder to look into, other than a package or one in an area the user has not asked for, which shows as a file does.
    private func showsContents(_ values: URLResourceValues) -> Bool {
        guard values.isDirectory == true, values.isPackage != true else { return false }
        return ProtectedArea.area(containing: file.url.path, home: NSHomeDirectory()).map(askedArea) ?? true
    }
}

/// A folder's name with how much it holds, and its first entries. The entries show at once and the size once it is known.
struct FolderPreview: View {
    let url: URL
    let name: String
    let kind: String?
    let askedArea: (ProtectedArea) -> Bool
    /// What was read, with the folder it was read from: the selection may have moved on.
    @State private var read: (url: URL, contents: FolderContents, size: Int64?)?

    var body: some View {
        let read = read?.url == url ? read : nil
        VStack(alignment: .leading, spacing: ThawSpacing.inset) {
            HStack(spacing: ThawSpacing.base) {
                QuickLookButton(url: url) { AppIconView(path: url.path, size: 40) }
                VStack(alignment: .leading, spacing: ThawSpacing.capsuleInset) {
                    Text(name)
                        .font(ThawFont(.system(.title3, weight: .semibold)))
                        .lineLimit(2)
                    Text(summary(read?.contents, size: read?.size))
                        .font(ThawType.sublabel)
                        .foregroundStyle(.secondary)
                }
            }
            if let first = read?.contents.first, !first.isEmpty {
                // As many as there is room for: the text size and what else is known of the folder change it.
                ViewThatFits(in: .vertical) {
                    ForEach((1 ... first.count).reversed(), id: \.self) { rows in
                        entries(first.prefix(rows))
                    }
                }
            }
        }
        .task(id: url) { await load() }
    }

    private func entries(_ entries: ArraySlice<PathCompletion.Entry>) -> some View {
        VStack(alignment: .leading, spacing: ThawSpacing.compact) {
            ForEach(entries, id: \.name) { entry in
                HStack(spacing: ThawSpacing.compact) {
                    Image(nsImage: NSWorkspace.shared.icon(for: entry.iconType)).resizable().frame(width: 16, height: 16).accessibilityHidden(true)
                    Text(entry.name).font(ThawType.detail).lineLimit(1).truncationMode(.middle)
                }
            }
        }
    }

    private func summary(_ contents: FolderContents?, size: Int64?) -> String {
        [
            kind,
            contents.map(count),
            size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) },
        ].compactMap(\.self).joined(separator: " · ")
    }

    private func count(_ contents: FolderContents) -> String {
        contents.isWhole
            ? String(localized: "\(contents.count) items", bundle: .floe, comment: "How many files and folders a folder holds.")
            : String(localized: "At least \(contents.count) items", bundle: .floe, comment: "How many files and folders a folder holds, when there are too many to read them all, such as At least 100,000 items.")
    }

    private func load() async {
        // Holding an arrow key goes past folders without reading them.
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled, let areas = await FolderContents.areas(of: url.path, asked: askedArea),
              let contents = await FolderContents.read(url.path), !Task.isCancelled
        else { return }
        read = (url, contents, nil)
        let size = await FolderContents.size(of: url.path, in: areas)
        if !Task.isCancelled {
            read = (url, contents, size)
        }
    }
}

struct FileMetaRow<Content: View>: View {
    let label: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: ThawSpacing.capsuleInset) {
            Text(label).font(ThawType.sublabel).foregroundStyle(.secondary)
            content.font(ThawType.detail)
        }
    }
}

/// Opens the full Quick Look panel for a file or a folder when its picture is clicked, as the Quick Look row's keys do.
private struct QuickLookButton<Label: View>: View {
    let url: URL
    @ViewBuilder let label: Label
    @State private var quickLook: URL?

    var body: some View {
        Button { quickLook = url } label: { label }
            .buttonStyle(.thawLink)
            .help(Text("Quick Look", comment: "The name of the macOS feature that previews a file."))
            .accessibilityLabel("Quick Look \(url.lastPathComponent)")
            .quickLookPreview($quickLook)
    }
}

/// A file's Quick Look thumbnail, or its Finder icon while that loads. Clicking it opens Quick Look.
struct FileThumbnail: View {
    let url: URL
    var maxHeight: CGFloat = 180
    @State private var thumbnail: NSImage?

    var body: some View {
        QuickLookButton(url: url) {
            Group {
                if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: ThawRadius.row, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                } else {
                    AppIconView(path: url.path, size: 96)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: maxHeight, alignment: .center)
            .contentShape(.rect)
        }
        .task(id: url) { await load() }
    }

    private func load() async {
        thumbnail = nil
        thumbnail = await Self.thumbnail(of: url, side: 512)
    }

    /// Quick Look's thumbnail of a file at most this many points a side, at the screen's scale. Nil while it has none.
    static func thumbnail(of url: URL, side: CGFloat) async -> NSImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: side, height: side),
            scale: NSScreen.main?.backingScaleFactor ?? 2,
            representationTypes: .thumbnail
        )
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }
}
