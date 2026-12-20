//
//  ExtensionStoreSettingsPage.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import SwiftUI
import ThawUI

struct ExtensionStoreSettingsPage: View {
    @ObservedObject var store: ExtensionStore
    let settings: AppSettings
    @State private var query = ""
    /// The catalog against the query, as it was last worked out. The ranking runs when one of the two
    /// changes, not on every pass of the view, where a row's own state would ask for it again.
    @State private var matched: [StoreListing] = []
    @State private var selection: String?
    @AppStorage(ExtensionStoreLayout.storageKey) private var layout = ExtensionStoreLayout.icons
    @State private var filter = ExtensionStoreFilter.all
    /// The extensions installed from the store, read again as one is installed, updated or removed.
    @State private var installed: Set<String> = []
    /// How wide the grid is, for how many tiles a row of it holds: the arrows move by rows.
    @State private var gridWidth: CGFloat = 0
    /// The field and the grid line up; a row's text, inside its highlight, then lines up with the page's title.
    private static let inset = SettingsPageHeading.leadingMargin - ThawSpacing.base
    private static let tileWidth: CGFloat = 160
    private let columns = [GridItem(.adaptive(minimum: tileWidth, maximum: 220), spacing: ThawSpacing.inset, alignment: .top)]

    var body: some View {
        VStack(spacing: 0) {
            content
            Divider()
            Text("Extensions come from Raycast's open source repository. Some need Raycast features Floe doesn't have yet.")
                .font(ThawType.footnote)
                .foregroundStyle(ThawInk.supporting)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(ThawSpacing.inset)
        }
        // Not a form, so nothing scrolls under the toolbar, which would show the system's grey.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .task {
            // The catalog may be here already, and when a load brings it, the change asks again below.
            search()
            await store.loadCatalog()
        }
        .onChange(of: query) { _, _ in search() }
        .onChange(of: store.catalog) { _, _ in search() }
        .task(id: InstallScan(changes: store.installChanges, raycast: settings.includeRaycastExtensions)) {
            if let names = await store.installedNamesUnlessChanged() { installed = names }
            await store.readRaycastInstalls(including: settings.includeRaycastExtensions)
        }
        // Again once the catalog is in: the installed extensions are checked against it.
        .task(id: "\(filter.rawValue) \(store.catalog.count)") {
            if let names = await store.installedNamesUnlessChanged() { installed = names }
            // Checked only when asked for: each extension is a request to GitHub.
            if filter == .updates {
                await store.checkForUpdates(of: installed.intersection(store.catalog.map(\.name)))
            }
        }
        .alert(store.menuBarOffer?.title ?? "", isPresented: offerIsShown, presenting: store.menuBarOffer) { offer in
            if offer.ready.isEmpty {
                Button("OK", role: .cancel) { store.menuBarOffer = nil }
            } else {
                Button("Add to Menu Bar") {
                    settings.menuBarCommands.formUnion(offer.ready.map(\.id))
                }
                Button("Not Now", role: .cancel) { store.menuBarOffer = nil }
            }
        } message: { offer in
            Text(offer.message)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ControlGroup {
                    layoutToggle(.list, systemImage: "list.bullet") {
                        Text("List", comment: "A toolbar button in the Extension Store that shows the extensions one a line.")
                    }
                    layoutToggle(.icons, systemImage: "square.grid.2x2") {
                        Text("Icons", comment: "A toolbar button in the Extension Store that shows the extensions as tiles in a grid.")
                    }
                }
                .help(Text("Show extensions as a list or as icons", comment: "The tooltip of the Extension Store's List and Icons buttons."))
            }
        }
    }

    private func layoutToggle(_ value: ExtensionStoreLayout, systemImage: String, title: () -> Text) -> some View {
        Toggle(isOn: Binding(get: { layout == value }, set: { if $0 { layout = value } })) {
            Label { title() } icon: { Image(systemName: systemImage) }
        }
        .toggleStyle(.button)
        .labelStyle(.iconOnly)
    }

    private var offerIsShown: Binding<Bool> {
        Binding(get: { store.menuBarOffer != nil }, set: {
            if !$0 {
                store.menuBarOffer = nil
            }
        })
    }

    private func toggle(_ name: String) {
        selection = selection == name ? nil : name
    }

    /// Left and right step a tile, up and down a row of them. With none selected, any arrow selects the first.
    private func move(_ direction: MoveCommandDirection, in listings: [StoreListing]) {
        let perRow = layout.perRow(width: gridWidth, tileWidth: Self.tileWidth, spacing: ThawSpacing.inset)
        let offset = switch direction {
        case .left: -1
        case .right: 1
        case .up: -perRow
        case .down: perRow
        @unknown default: 0
        }
        if let next = listings.item(stepping: offset, from: { $0.name == selection }) {
            selection = next.name
            Spoken.row(store.detailsCache[next.name]?.title ?? next.name)
        }
    }

    private func search() {
        matched = StoreSearch.results(store.catalog, query: query)
    }

    private var filterPicker: some View {
        ThawPillPicker(selection: $filter, values: ExtensionStoreFilter.allCases, title: \.title)
            .fixedSize()
    }

    /// The installed extensions GitHub didn't answer for.
    private var unchecked: Set<String> {
        store.unchecked.intersection(installed)
    }

    private func checkAgain() {
        Task { await store.checkForUpdates(of: unchecked) }
    }

    /// What the page says when the filter leaves nothing to list.
    @ViewBuilder
    private var emptyFilter: some View {
        switch filter {
        case .all:
            EmptyView()
        case .installed:
            ThawEmptyState(systemImage: "puzzlepiece.extension", title: "No extensions installed from the store yet.")
        case .updates:
            if store.isCheckingUpdates {
                ThawEmptyState(systemImage: "arrow.triangle.2.circlepath", title: "Checking for updates…", isLoading: true)
            } else if !unchecked.isEmpty {
                ThawEmptyState(
                    systemImage: "exclamationmark.triangle",
                    title: "Couldn't check for updates.",
                    caption: LocalizedStringResource(
                        "GitHub didn't answer for \(unchecked.count) extensions. It may be offline, or limiting how often Floe asks.",
                        comment: "Under Couldn't check for updates in the Extension Store. The placeholder is how many extensions."
                    ),
                    actionTitle: "Try Again",
                    action: checkAgain
                )
            } else {
                ThawEmptyState(systemImage: "checkmark.circle", title: "Your extensions are up to date.")
            }
        }
    }

    private func rows(_ listings: [StoreListing]) -> some View {
        ForEach(listings, id: \.name) { listing in
            // A tap and not a Button: the row holds the Install button of its own.
            StoreRow(store: store, name: listing.name, layout: layout)
                .padding(.horizontal, ThawSpacing.base)
                .thawRowHover(in: ListStyle.rowShape)
                .selectedRowBackground(selection == listing.name)
                .onTapGesture { toggle(listing.name) }
                .accessibilityAction { toggle(listing.name) }
                .id(listing.name)
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.isLoading, store.catalog.isEmpty {
            ThawEmptyState(systemImage: "bag", title: "Loading extensions…", isLoading: true)
        } else if let error = store.error, store.catalog.isEmpty {
            ThawEmptyState(
                systemImage: "exclamationmark.triangle",
                title: "Could not load the extension store.",
                caption: .verbatim(error),
                actionTitle: "Try Again"
            ) {
                Task { await store.loadCatalog(force: true) }
            }
        } else {
            // A plain list beside the details: a split view inside Settings' own split view collapses
            // its list and pushes the window wider.
            // Matched once for each pass: the list and its empty state read the same rows.
            let filtered = filter.apply(to: matched, installed: installed.union(store.inRaycast), updates: store.updates)
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    HStack(spacing: ThawSpacing.base) {
                        // Named for the store, so it is not taken for the settings search in the sidebar.
                        SettingsFilterField(prompt: "Search Raycast extensions", text: $query)
                        filterPicker
                        if filter == .updates, !filtered.isEmpty {
                            Button("Update All") {
                                Task { await store.updateAll() }
                            }
                            .buttonStyle(.settingsGlass)
                            .disabled(store.isUpdatingAll || !store.busy.isEmpty || store.isCheckingUpdates)
                        }
                    }
                    .padding(.horizontal, Self.inset)
                    .padding(.vertical, ThawSpacing.row)
                    if filter == .updates, !filtered.isEmpty, !store.isCheckingUpdates, !unchecked.isEmpty {
                        HStack(spacing: ThawSpacing.base) {
                            Text(
                                "GitHub didn't answer for \(unchecked.count) extensions, so they may have updates too.",
                                comment: "Above the Extension Store's list of updates. The placeholder is how many extensions."
                            )
                            .font(ThawType.footnote)
                            .foregroundStyle(ThawInk.supporting)
                            Button("Try Again", action: checkAgain)
                                .buttonStyle(.settingsGlass)
                                .controlSize(.small)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Self.inset)
                        .padding(.bottom, ThawSpacing.base)
                    }
                    if filter == .updates, store.busy.isEmpty, let error = store.error {
                        Text(error)
                            .font(ThawType.footnote)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Self.inset)
                            .padding(.bottom, ThawSpacing.base)
                    }
                    ScrollViewReader { proxy in
                        ScrollView {
                            Group {
                                switch layout {
                                case .icons:
                                    LazyVGrid(columns: columns, spacing: ThawSpacing.inset) { rows(filtered) }
                                case .list:
                                    LazyVStack(spacing: 0) { rows(filtered) }
                                }
                            }
                            .padding(.horizontal, Self.inset)
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
                        }
                        .scrollEdgeEffectStyle(.soft, for: .top)
                        // A tile chosen by the arrow keys stays in sight.
                        .onChange(of: selection) {
                            if let selection {
                                withThawAnimation(ThawMotion.settle) { proxy.scrollTo(selection) }
                            }
                        }
                        .focusable()
                        .focusEffectDisabled()
                        .onMoveCommand { move($0, in: filtered) }
                    }
                    .overlay {
                        if filtered.isEmpty, !query.isEmpty {
                            NoMatchesState(query: query)
                        } else if filtered.isEmpty {
                            emptyFilter
                        }
                    }
                }
                if !(selection?.isEmpty ?? true) {
                    Divider()
                    Group {
                        if let name = selection {
                            StoreDetail(store: store, name: name)
                                .id(name)
                        } else {
                            Text("Select an extension to see its details.")
                                .foregroundStyle(ThawInk.supporting)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
    }
}

/// What the installed extensions are read again for: an install, update or removal, or Raycast's switch.
private struct InstallScan: Equatable {
    let changes: [String: Int]
    let raycast: Bool
}
