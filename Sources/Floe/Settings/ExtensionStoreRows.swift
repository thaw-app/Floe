//
//  ExtensionStoreRows.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import SwiftUI
import ThawUI

/// One extension the store offers: a tile in the grid, or a line in the list.
struct StoreRow: View {
    @ObservedObject var store: ExtensionStore
    let name: String
    let layout: ExtensionStoreLayout
    @State private var loaded: StoreDetails?

    private var updateAvailable: Bool {
        store.updates.contains(name)
    }

    var body: some View {
        // What an earlier row already learned shows at once, so typing does not blank the rows it keeps.
        let details = store.cachedDetails(for: name) ?? loaded
        Group {
            switch layout {
            case .icons: tile(details)
            case .list: line(details)
            }
        }
        .task(id: name) {
            loaded = await store.details(for: name, after: ExtensionStore.settleDelay)
            guard !Task.isCancelled else { return }
            // A fresh check of every installed extension under way covers this one, and an answer from earlier
            // in the session must not overtake it.
            if store.isInstalled(name), !store.isCheckingUpdates {
                await store.checkForUpdate(name)
            }
        }
    }

    private func tile(_ details: StoreDetails?) -> some View {
        VStack(spacing: ThawSpacing.base) {
            StoreIcon(store: store, url: details?.iconURL, size: 40)
            VStack(spacing: ThawSpacing.hairline) {
                Text(details?.title ?? name)
                    .lineLimit(1)
                Text(details?.description ?? " ")
                    .font(ThawType.footnote)
                    .foregroundStyle(ThawInk.supporting)
                    .lineLimit(2, reservesSpace: true)
            }
            .multilineTextAlignment(.center)
            StoreActionButton(store: store, name: name, details: details, updateAvailable: updateAvailable)
        }
        .padding(ThawSpacing.row)
        .frame(maxWidth: .infinity)
    }

    /// A line has room a tile doesn't: who made the extension, how many commands it has, and whether it needs setup.
    private func line(_ details: StoreDetails?) -> some View {
        HStack(spacing: ThawSpacing.row) {
            StoreIcon(store: store, url: details?.iconURL, size: 32)
            VStack(alignment: .leading, spacing: ThawSpacing.hairline) {
                HStack(alignment: .firstTextBaseline, spacing: ThawSpacing.compact) {
                    Text(details?.title ?? name)
                        .lineLimit(1)
                    if let author = details?.author, !author.isEmpty {
                        Text(author)
                            .font(ThawType.footnote)
                            .foregroundStyle(ThawInk.supporting)
                            .lineLimit(1)
                    }
                }
                Text(details?.description ?? " ")
                    .font(ThawType.footnote)
                    .foregroundStyle(ThawInk.supporting)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let details {
                if details.needsSetup {
                    StoreTag(text: String(localized: "Needs setup", bundle: .floe, comment: "A tag on an extension with a setting that must be filled in before it runs."), tint: .orange)
                }
                Text(String(localized: "\(details.commands.count) commands", bundle: .floe, comment: "The placeholder is how many commands an extension has."))
                    .font(ThawType.caption)
                    .foregroundStyle(ThawInk.supporting)
                    .fixedSize()
            }
            StoreActionButton(store: store, name: name, details: details, updateAvailable: updateAvailable)
        }
        .padding(.vertical, ThawSpacing.compact)
        .padding(.horizontal, ThawSpacing.base)
        .contentShape(Rectangle())
    }
}

struct StoreActionButton: View {
    @ObservedObject var store: ExtensionStore
    let name: String
    var details: StoreDetails?
    var updateAvailable: Bool

    var body: some View {
        Group {
            if store.busy.contains(name) {
                ProgressView()
                    .controlSize(.small)
            } else if !store.isInstalled(name), store.inRaycast.contains(name) {
                Text("In Raycast", comment: "Said in the Extension Store of an extension installed in Raycast, which Floe runs too.")
                    .foregroundStyle(ThawInk.supporting)
            } else if !store.isInstalled(name) {
                Button("Install") {
                    Task { await store.install(name) }
                }
                .buttonStyle(.settingsGlass)
            } else if updateAvailable {
                Button("Update") {
                    Task { await store.update(name) }
                }
                .buttonStyle(.settingsGlass)
                // Update All takes them one at a time.
                .disabled(store.isUpdatingAll)
            } else {
                Text("Installed")
                    .foregroundStyle(ThawInk.supporting)
            }
        }
        .font(ThawType.footnote)
        .controlSize(.small)
    }
}

/// An extension's icon, or a puzzle piece until it is here.
struct StoreIcon: View {
    let store: ExtensionStore
    let url: URL?
    let size: CGFloat
    @State private var file: String?

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: size / 5, style: .continuous)
            .fill(Color.secondary.opacity(0.15))
            .overlay(Image(systemName: "puzzlepiece.extension").font(.system(size: size * 0.45)).foregroundStyle(.secondary))
    }

    var body: some View {
        Group {
            if let file = url.flatMap(store.knownIconFile(for:)) ?? file {
                IconThumbnailView(source: .file(path: file), size: size) { $0.resizable().scaledToFit() }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size / 5, style: .continuous))
        .task(id: url) {
            file = nil
            if let url {
                file = await store.iconFile(for: url)
            }
        }
    }
}
