//
//  ExtensionListViews.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import SwiftUI
import ThawUI

// MARK: List

struct ListBody: View {
    @ObservedObject var session: ExtensionSession
    let view: Node
    /// The quick-pick keys the first rows show, by place; empty when they show none.
    var hints: [KeyCombination?] = []

    var body: some View {
        let rows = session.rows
        let selected = session.selectedRow
        if rows.isEmpty {
            let empty = view.content.first { $0.type == "EmptyView" }
            if view.bool("isLoading") {
                Color.clear
            } else {
                Placeholder(title: empty?.string("title") ?? String(localized: "No Results", bundle: .floe), detail: empty?.string("description"))
            }
        } else {
            HStack(spacing: 0) {
                if let grid = session.gridLayout {
                    GridRows(session: session, rows: rows, version: session.rowsVersion, selectedID: selected?.id, layout: grid, hints: hints)
                        .equatable()
                } else {
                    ListRows(session: session, rows: rows, version: session.rowsVersion, selectedID: selected?.id, compact: view.bool("isShowingDetail"), hints: hints)
                        .equatable()
                }
                if view.bool("isShowingDetail"), let detail = selected?.node.slot("detail") {
                    Divider()
                    DetailBody(node: detail, assetsPath: session.command.assetsPath)
                        .equatable()
                        .frame(width: 430)
                }
            }
        }
    }
}

/// The rows. Equatable on what they show, so a render that left them alone, or a toast, does not walk the list.
struct ListRows: View, Equatable {
    let session: ExtensionSession
    let rows: [Row]
    /// Stands for `rows` in the comparison: SwiftUI asks once for every row on show.
    let version: Int
    let selectedID: Int?
    let compact: Bool
    var hints: [KeyCombination?] = []

    static func == (lhs: ListRows, rhs: ListRows) -> Bool {
        lhs.session === rhs.session && lhs.version == rhs.version && lhs.selectedID == rhs.selectedID && lhs.compact == rhs.compact
            && lhs.hints == rhs.hints
    }

    var body: some View {
        let hasIconColumn = rows.contains { ListRow.icon(of: $0.node) != nil }
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        // One view per row, title included: a lazy stack walks the whole list when rows vary in count.
                        VStack(alignment: .leading, spacing: 0) {
                            if let section = ViewState.sectionHeading(at: index, in: rows) {
                                ListSectionHeading(title: section.title, isFirst: index == 0, detail: section.detail)
                            }
                            ListRow(node: row.node, assetsPath: session.command.assetsPath, selected: row.id == selectedID, compact: compact, hasIconColumn: hasIconColumn, hint: hints.hint(at: index))
                                .equatable()
                                .onTapGesture(count: 2) { session.runFirstAction(at: index) }
                                .onTapGesture { session.selection = index }
                                .accessibilityAction { session.runFirstAction(at: index) }
                        }
                        .id(row.id)
                        .onAppear {
                            if index >= rows.count - 3 {
                                session.loadMore()
                            }
                        }
                    }
                }
                .padding(ThawSpacing.base)
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .onChange(of: selectedID) {
                if let selectedID {
                    proxy.scrollTo(selectedID)
                }
            }
        }
    }
}

/// One row, drawn again only when the host sent its item anew or its selection changed.
struct ListRow: View, Equatable {
    let node: Node
    let assetsPath: String
    let selected: Bool
    let compact: Bool
    /// Whether any row of the list has an icon: then a row without one keeps the room, so the titles line up.
    var hasIconColumn = true
    /// The quick-pick keys that run the row, when they are shown.
    var hint: KeyCombination?
    @ThawScaledMetric private var iconBox = ListStyle.iconBox

    static func == (lhs: ListRow, rhs: ListRow) -> Bool {
        lhs.node.revision == rhs.node.revision && lhs.selected == rhs.selected && lhs.compact == rhs.compact && lhs.assetsPath == rhs.assetsPath
            && lhs.hasIconColumn == rhs.hasIconColumn && lhs.hint == rhs.hint
    }

    static func icon(of node: Node) -> Any? {
        node.props["icon"] ?? node.props["content"]
    }

    var body: some View {
        HStack(spacing: ThawSpacing.row) {
            if let icon = Self.icon(of: node) {
                ListRowIcon(source: .icon(icon, assetsPath: assetsPath))
            } else if hasIconColumn {
                Color.clear.frame(width: iconBox, height: iconBox)
            }
            Text(node.string("title") ?? "").lineLimit(1)
            if !compact, let subtitle = node.string("subtitle") {
                Text(subtitle).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if !compact {
                ForEach(Array((node.props["accessories"] as? [[String: Any]] ?? []).enumerated()), id: \.offset) { _, accessory in
                    AccessoryView(accessory: accessory, assetsPath: assetsPath)
                }
            }
            QuickPickCap(keys: hint)
        }
        .font(ThawType.body)
        .modifier(RowBackground(selected: selected))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct AccessoryView: View {
    let accessory: [String: Any]
    let assetsPath: String

    var body: some View {
        HStack(spacing: ThawSpacing.tight) {
            if let icon = accessory["icon"] {
                if let name = PropFormat.iconName(of: accessory) {
                    IconView(value: icon, assetsPath: assetsPath, size: 13, isRead: true).accessibilityLabel(name)
                } else {
                    IconView(value: icon, assetsPath: assetsPath, size: 13)
                }
            }
            if let text = PropFormat.text(accessory["text"]) {
                Text(text).foregroundStyle(Palette.color(PropFormat.color(accessory["text"])) ?? .secondary)
            }
            if let tag = PropFormat.text(accessory["tag"]) {
                let color = Palette.color(PropFormat.color(accessory["tag"])) ?? .secondary
                Text(tag)
                    .foregroundStyle(color)
                    .padding(.horizontal, ThawSpacing.compact)
                    .padding(.vertical, ThawSpacing.hairline)
                    .background(color.opacity(0.15), in: .rect(cornerRadius: ThawRadius.small))
            }
            if let date = PropFormat.date(accessory["date"]) {
                Text(date, format: .relative(presentation: .numeric, unitsStyle: .narrow)).foregroundStyle(.secondary)
            }
        }
        .font(ThawType.detail)
        .lineLimit(1)
    }
}

// MARK: Detail

/// A detail pane, drawn again only when the host sent it anew.
struct DetailBody: View, Equatable {
    let node: Node
    let assetsPath: String

    static func == (lhs: DetailBody, rhs: DetailBody) -> Bool {
        lhs.node.revision == rhs.node.revision && lhs.assetsPath == rhs.assetsPath
    }

    /// The text's height that shows without scrolling, inside its padding.
    @State private var visibleHeight = CGFloat.infinity
    private static let markdownPadding: CGFloat = 18

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                MarkdownTextView(text: node.string("markdown") ?? "")
                    // Another item's detail, or a view pushed in, starts afresh: an image from the one before must not
                    // show beside its text. The same detail drawn again keeps its images while new ones load.
                    .id(node.id)
                    .padding(Self.markdownPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .environment(\.markdownVisibleHeight, visibleHeight)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                let inside = height - Self.markdownPadding * 2
                visibleHeight = inside > 0 ? inside : .infinity
            }
            if let metadata = node.slot("metadata") {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: ThawSpacing.row) {
                        ForEach(metadata.content) { MetadataRow(node: $0, assetsPath: assetsPath) }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollEdgeEffectStyle(.soft, for: .vertical)
                .frame(width: 210)
            }
        }
    }
}

struct MetadataRow: View {
    let node: Node
    let assetsPath: String

    var body: some View {
        if node.type == "Metadata.Separator" {
            Divider()
        } else {
            VStack(alignment: .leading, spacing: ThawSpacing.capsuleInset) {
                Text(node.string("title") ?? "").font(ThawType.sublabel).foregroundStyle(.secondary)
                switch node.type {
                case "Metadata.Link":
                    if let target = node.string("target"), let url = URL(string: target) {
                        Link(node.string("text") ?? target, destination: url)
                    }
                case "Metadata.TagList":
                    HStack(spacing: ThawSpacing.tight) {
                        ForEach(node.content) { tag in
                            let color = Palette.color(tag.props["color"]) ?? .secondary
                            Text(tag.string("text") ?? "")
                                .foregroundStyle(color)
                                .padding(.horizontal, ThawSpacing.compact)
                                .padding(.vertical, ThawSpacing.hairline)
                                .background(color.opacity(0.15), in: .rect(cornerRadius: ThawRadius.small))
                        }
                    }
                default:
                    HStack(spacing: 5) {
                        if let icon = node.props["icon"] {
                            IconView(value: icon, assetsPath: assetsPath, size: 13)
                        }
                        Text(PropFormat.text(node.props["text"]) ?? "").textSelection(.enabled)
                    }
                }
            }
            .font(ThawType.detail)
        }
    }
}
