//
//  MarkdownView.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import SwiftUI
import ThawUI

/// Draws Markdown that was parsed already. Nothing is parsed here: `content` is made when the text changes.
struct MarkdownView: View {
    let content: MarkdownContent
    /// Detail views keep the compact size; an answer that is read at length passes a larger one.
    var font = Font.system(size: 13)
    var lineSpacing: CGFloat = 0
    /// Off for text a model wrote: its picture addresses could carry the conversation away, so they show as links.
    var loadsImages = true
    /// Selectable text does not draw off screen, so `--panel-snapshot` turns this off.
    static var isSelectable = true

    var body: some View {
        MarkdownBlocks(pieces: content.pieces, lineSpacing: lineSpacing, loadsImages: loadsImages)
            .font(font)
            .modifier(Selectable(isOn: Self.isSelectable))
    }
}

extension EnvironmentValues {
    /// How tall an image can be and still be seen whole without scrolling, where the text sits in a pane that scrolls.
    /// Raycast extensions size their charts to fit Raycast's pane, so one drawn taller is shrunk to this.
    @Entry var markdownVisibleHeight: CGFloat = .infinity
}

/// Markdown that arrives as text and seldom changes, parsed once per text and not once per evaluation.
struct MarkdownTextView: View {
    let text: String
    @State private var memo = MarkdownMemo()

    var body: some View {
        MarkdownView(content: memo.content(for: text))
    }
}

private struct Selectable: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.textSelection(.enabled)
        } else {
            content.textSelection(.disabled)
        }
    }
}

/// A run of blocks, drawn again inside a quote for the blocks it holds.
private struct MarkdownBlocks: View {
    let pieces: [MarkdownContent.Piece]
    let lineSpacing: CGFloat
    let loadsImages: Bool

    private func paragraph(_ string: AttributedString) -> some View {
        Text(string).lineSpacing(lineSpacing).fixedSize(horizontal: false, vertical: true)
    }

    private func listRow(_ marker: String, _ string: AttributedString) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: ThawSpacing.base) {
            Text(marker).foregroundStyle(.secondary).monospacedDigit()
            paragraph(string)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ThawSpacing.row) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                switch piece {
                case let .heading(level, text):
                    Text(text).font(.system([.title, .title2, .title3][min(level, 3) - 1], weight: .semibold))
                case let .paragraph(text):
                    paragraph(text)
                case let .bullet(text):
                    listRow("•", text)
                case let .numbered(number, text):
                    listRow("\(number).", text)
                case let .quote(quoted):
                    // Type-erased: a view cannot hold itself in its own body's type.
                    AnyView(MarkdownBlocks(pieces: quoted, lineSpacing: lineSpacing, loadsImages: loadsImages))
                        .foregroundStyle(.secondary)
                        .padding(.leading, ThawSpacing.inset)
                        .overlay(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 1.5).fill(.tertiary).frame(width: 3)
                        }
                case let .code(text):
                    Text(text)
                        .font(ThawType.detail.monospaced())
                        .padding(ThawSpacing.row)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: ThawRadius.row))
                case let .image(url):
                    if loadsImages {
                        // Centered in the pane, as Raycast draws an image.
                        MarkdownImage(url: url).frame(maxWidth: .infinity)
                    } else {
                        paragraph(MarkdownContent.link(to: url))
                    }
                case .rule:
                    Divider()
                }
            }
        }
    }
}

/// An image in the text, decoded no larger than it can be drawn. It is drawn at the size the extension asks for
/// with `raycast-width` and `raycast-height`, else across the panel and 260 pt high at most; never wider than the panel.
private struct MarkdownImage: View {
    let url: URL
    @Environment(\.displayScale) private var displayScale
    @Environment(\.markdownVisibleHeight) private var visibleHeight
    @State private var image: CGImage?

    private static let maxHeight: CGFloat = 260
    /// Wider than the launcher's panel, so a wide image is still sharp across it.
    private static let maxWidth: CGFloat = 900

    private var size: RaycastImageSize {
        RaycastImageSize(url)
    }

    /// The room the image may fill, in points. A size asked for lifts the 260 pt limit.
    private var room: (width: CGFloat, height: CGFloat) {
        let size = size
        if size.isEmpty {
            return (Self.maxWidth, Self.maxHeight)
        }
        return (min(size.width ?? Self.maxWidth, Self.maxWidth), min(size.height ?? Self.maxWidth, Self.maxWidth))
    }

    var body: some View {
        let size = size
        Group {
            if let image {
                Image(decorative: image, scale: displayScale).resizable().scaledToFit()
            } else {
                // Until the first image is ready its height is not known, unless the extension gave it.
                Color.primary.opacity(0.05).frame(height: size.isEmpty ? nil : min(size.height ?? Self.maxHeight, Self.maxHeight))
            }
        }
        // A size asked for is kept within the height that shows without scrolling, as it would be in Raycast.
        .frame(maxWidth: size.width ?? .infinity, maxHeight: size.isEmpty ? Self.maxHeight : min(size.height ?? .infinity, visibleHeight))
        .task(id: url) {
            // The image shown stays until the next one is ready, so a chart an extension redraws does not flash.
            let room = room
            let maxWidth = Int(room.width * displayScale)
            let maxHeight = Int(room.height * displayScale)
            // An image written into the text is decoded here; only one on the web is fetched.
            let decoded = url.scheme?.lowercased() == "data"
                ? await InlineImage.image(at: url, maxWidth: maxWidth, maxHeight: maxHeight)
                : await RemoteImage.image(at: url, maxWidth: maxWidth, maxHeight: maxHeight)
            // A fetch for an address no longer shown must not replace the image of the one that is.
            guard !Task.isCancelled else { return }
            image = decoded
        }
    }
}
