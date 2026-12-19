//
//  AppIconView.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import SwiftUI
import ThawUI

/// The icon Finder shows for an app, a file or a bundle.
struct AppIconView: View {
    let path: String
    /// The side at the default text size: an icon beside text grows with it.
    let size: CGFloat
    @Environment(\.thawTextSize) private var textSize

    var body: some View {
        let side = textSize.scaled(size)
        IconThumbnailView(source: .workspace(path: path), size: side) { $0.resizable() }
            .frame(width: side, height: side)
    }
}

/// Draws a cached thumbnail in the same pass; one that is not cached is made off the main thread and shown when ready.
struct IconThumbnailView<Content: View>: View {
    let source: IconSource
    let size: CGFloat
    /// For a view drawn once by an `ImageRenderer`, where nothing loaded later would ever show.
    var waitsForImage = false
    @ViewBuilder let content: (Image) -> Content

    @Environment(\.displayScale) private var displayScale
    @State private var loaded: LoadedIcon?

    private struct Wanted: Hashable {
        let key: IconKey
        let isMissing: Bool
    }

    var body: some View {
        let cache = IconThumbnailCache.shared
        let key = IconKey(source: source, points: size, scale: displayScale)
        let current = cache.image(for: key) ?? loaded?.image(for: key) ?? (waitsForImage ? cache.imageRenderingNow(for: key) : nil)
        let image = current ?? loaded?.standIn(for: key)
        Group {
            if let image {
                content(Image(decorative: image, scale: displayScale))
            } else {
                Color.clear
            }
        }
        // Missing is part of the identity, so an icon the cache dropped while its row was showing loads again.
        .task(id: Wanted(key: key, isMissing: current == nil)) {
            if let current {
                // Kept as the icon to show while a later one loads, even when it came from the cache.
                loaded = LoadedIcon(key: key, image: current)
                return
            }
            let made = await cache.load(key)
            guard !Task.isCancelled else { return }
            // An icon that fails to load clears the one kept from before.
            loaded = made.map { LoadedIcon(key: key, image: $0) }
        }
    }
}

extension LoadedIcon {
    /// The image to keep showing while `wanted` loads, so an icon an extension redraws, such as a progress ring,
    /// does not flash. Only one data: image stands in for another at the same size: an app, a file or an image
    /// from the web never shows in place of another's.
    func standIn(for wanted: IconKey) -> CGImage? {
        guard case .data = key.source, case .data = wanted.source, key.points == wanted.points, key.scale == wanted.scale else { return nil }
        return image
    }
}
