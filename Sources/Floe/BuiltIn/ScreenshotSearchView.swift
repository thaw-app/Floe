//
//  ScreenshotSearchView.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import SwiftUI
import ThawUI

/// Search Screenshots: a query field above the screenshots, as a grid of thumbnails or as a list beside a preview,
/// and what can be done with the selected one below.
struct ScreenshotSearchView: View {
    @ObservedObject var search: ScreenshotSearchModel
    /// For the gear and the Actions menu. Not observed: nothing here is drawn from it.
    let launcher: LauncherModel
    let focusToken: Int

    var body: some View {
        PanelSections {
            SearchBar(placeholder: String(localized: "Search screenshots…", bundle: .floe), text: $search.query, focusToken: focusToken, isLoading: search.isLoading) {
                layoutButton
            }
        } content: {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .actionPanel(launcher.actionPanel)
            bottomBar
        }
    }

    private var layoutButton: some View {
        let showsGrid = search.layout == .grid
        return Button { search.toggleLayout() } label: {
            Image(systemName: showsGrid ? "list.bullet" : "square.grid.2x2")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(showsGrid ? Text("Show as List", comment: "A button that shows the screenshots one a row.") : Text("Show as Grid", comment: "A button that shows the screenshots as thumbnails in a grid."))
        .accessibilityLabel(showsGrid ? Text("Show as List") : Text("Show as Grid"))
    }

    @ViewBuilder
    private var content: some View {
        if let emptiness = search.emptiness {
            emptyState(emptiness)
        } else {
            switch search.layout {
            case .grid: ScreenshotGrid(search: search)
            case .list: list
            }
        }
    }

    @ViewBuilder
    private func emptyState(_ emptiness: ScreenshotSearchModel.Emptiness) -> some View {
        switch emptiness {
        case .finding:
            ThawEmptyState(systemImage: "photo.on.rectangle", title: "Finding screenshots…", isLoading: true)
        case .noScreenshots:
            ThawEmptyState(
                systemImage: "photo.on.rectangle",
                title: "No screenshots",
                caption: "Screenshots you take with ⇧⌘3, ⇧⌘4 or ⇧⌘5 show up here. Add the folders other screenshot apps save to in Settings › Commands."
            )
        case .stillReading:
            ThawEmptyState(
                systemImage: "magnifyingglass",
                title: "No screenshots match",
                caption: "Floe is still reading the text in some screenshots."
            )
        case .noMatch:
            ThawEmptyState(
                systemImage: "magnifyingglass",
                title: "No screenshots match",
                caption: "Try a word from a screenshot's name or from the text in it."
            )
        }
    }

    private var list: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(search.results.enumerated()), id: \.element.id) { index, shot in
                            ScreenshotRow(shot: shot, excerpt: search.excerpt(of: shot), pinned: search.isPinned(shot), selected: index == search.selection)
                                .id(shot.id)
                                .onTapGesture(count: 2) { search.paste(shot) }
                                .onTapGesture { search.selection = index }
                                .accessibilityAction { search.paste(shot) }
                        }
                    }
                }
                .scrollEdgeEffectStyle(.soft, for: .vertical)
                .contentMargins(.all, ThawSpacing.base, for: .scrollContent)
                // A layout opened on a selection far down shows it, as does each move after.
                .onAppear { scroll(proxy) }
                .onChange(of: search.selection) { scroll(proxy) }
            }
            Divider()
            if let shot = search.selectedScreenshot {
                ScreenshotPreview(shot: shot, text: search.text(of: shot))
                    .frame(width: 250)
            } else {
                Color.clear.frame(width: 250)
            }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy) {
        if let shot = search.selectedScreenshot {
            proxy.scrollTo(shot.id)
        }
    }

    private var bottomBar: some View {
        PanelBottomBar {
            OpenSettingsButton(model: launcher)
            if search.unread > 0 {
                Text("Reading the text in screenshots, \(search.unread) left", comment: "Said while Floe reads the text in screenshots so they can be searched by it. The placeholder is how many are left to read.")
                    .font(ThawType.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            ShortcutHintButton(title: ScreenshotSearchModel.pasteTitle) {
                if let shot = search.selectedScreenshot {
                    search.paste(shot)
                }
            } hint: {
                KeyCapView(systemImage: "return")
            }
            ActionsButton(model: launcher) { model in
                model.screenshotSearch.flatMap { search in search.selectedScreenshot.map(search.actions) } ?? []
            }
        }
    }
}

/// The screenshots as thumbnails, as many to a row as fit. The model is told how many, for Up and Down.
private struct ScreenshotGrid: View {
    @ObservedObject var search: ScreenshotSearchModel
    @State private var perRow = 1
    @State private var width: CGFloat = 0

    private static let spacing = ThawSpacing.base

    private var tile: CGFloat {
        search.tileSize
    }

    /// Counts the thumbnails a row holds now, for the grid and for the model's Up and Down.
    private func fit() {
        perRow = Screenshots.perRow(width: width, tile: tile, spacing: Self.spacing)
        search.perRow = perRow
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(tile), spacing: Self.spacing), count: perRow), spacing: Self.spacing) {
                    ForEach(Array(search.results.enumerated()), id: \.element.id) { index, shot in
                        ScreenshotTile(shot: shot, side: tile, pinned: search.isPinned(shot), selected: index == search.selection)
                            .id(shot.id)
                            .onTapGesture(count: 2) { search.paste(shot) }
                            .onTapGesture { search.selection = index }
                            .accessibilityAction { search.paste(shot) }
                    }
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .contentMargins(.all, ThawSpacing.base, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width - 2 * ThawSpacing.base } action: { width in
                self.width = width
                fit()
            }
            .onChange(of: search.tileSize) { fit() }
            .onChange(of: search.selection, initial: true) {
                if let shot = search.selectedScreenshot {
                    proxy.scrollTo(shot.id)
                }
            }
        }
    }
}

/// The mark on a pinned screenshot, which upkeep leaves where it is.
private struct PinMark: View {
    var body: some View {
        Image(systemName: "pin.fill").font(ThawType.caption).foregroundStyle(.secondary)
            .accessibilityLabel("Pinned")
    }
}

/// One screenshot in the grid: its thumbnail and its name, with a mark when it is pinned.
private struct ScreenshotTile: View {
    let shot: Screenshot
    let side: CGFloat
    let pinned: Bool
    let selected: Bool

    var body: some View {
        VStack(spacing: ThawSpacing.compact) {
            ScreenshotThumbnail(url: shot.url, side: side)
                .frame(width: side - 2 * ThawSpacing.compact, height: (side - 2 * ThawSpacing.compact) * 0.62)
            HStack(spacing: ThawSpacing.compact) {
                if pinned {
                    PinMark()
                }
                Text(shot.name)
                    .font(ThawType.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(selected ? .primary : .secondary)
            }
        }
        .padding(ThawSpacing.compact)
        .modifier(SearchRowBackground(selected: selected))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(shot.name), \(shot.taken.formatted(date: .abbreviated, time: .shortened))")
        .accessibilityValue(pinned ? Text("Pinned") : Text(verbatim: ""))
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}

/// A screenshot's Quick Look thumbnail, fitted into the space it is given, with a placeholder while it loads.
private struct ScreenshotThumbnail: View {
    let url: URL
    let side: CGFloat
    @State private var thumbnail: NSImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: ThawRadius.small, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: ThawRadius.small, style: .continuous)
                    .fill(.quaternary)
            }
        }
        .task(id: ThumbnailRequest(url: url, side: side)) { thumbnail = await FileThumbnail.thumbnail(of: url, side: side) }
    }

    /// A thumbnail is made again for another file and for another size.
    private struct ThumbnailRequest: Hashable {
        let url: URL
        let side: CGFloat
    }
}

/// One screenshot in the list: its name, and the line of its text the query matched, or when it was taken.
private struct ScreenshotRow: View {
    let shot: Screenshot
    let excerpt: String?
    let pinned: Bool
    let selected: Bool

    var body: some View {
        PaletteRow(title: shot.name, subtitle: excerpt, selected: selected) {
            ScreenshotThumbnail(url: shot.url, side: 32)
                .frame(width: 32, height: 24)
        } trailing: {
            if pinned {
                PinMark()
            }
            Text(shot.taken.formatted(date: .abbreviated, time: .omitted))
                .font(ThawType.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The selected screenshot beside the list: larger, with when it was taken, where it is and the text read in it.
private struct ScreenshotPreview: View {
    let shot: Screenshot
    let text: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ThawSpacing.inset) {
                FileThumbnail(url: shot.url, maxHeight: 180)
                Text(shot.name)
                    .font(ThawFont(.system(.title3, weight: .semibold)))
                    .lineLimit(2)
                FileMetaRow(label: "Taken") {
                    Text(shot.taken.formatted(date: .abbreviated, time: .shortened))
                }
                FileMetaRow(label: "Where") {
                    Text(FileResult.displayPath(of: shot.url.deletingLastPathComponent().path, home: NSHomeDirectory()))
                        .font(ThawType.detail.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let text, !text.isEmpty {
                    FileMetaRow(label: "Text") {
                        Text(text).textSelection(.enabled)
                    }
                }
            }
            .padding(ThawSpacing.gutter)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}
