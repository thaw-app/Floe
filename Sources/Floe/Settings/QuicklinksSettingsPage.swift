//
//  QuicklinksSettingsPage.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3
//

import SwiftUI
import ThawUI

struct QuicklinksSettingsPage: View {
    @ObservedObject var store: QuicklinkStore
    /// Set from outside, as the welcome window does, to start Import from Raycast.
    @Binding var importsFromRaycast: Bool
    @State private var draft = Quicklink(name: "", keyword: "", url: "https://")
    @State private var editingID: UUID?
    @State private var showingEditor = false
    @State private var pendingDelete: Quicklink?

    var body: some View {
        Form {
            ThawSection(header: { Text("Quicklinks") }, content: {
                if store.links.isEmpty {
                    Text("No quicklinks yet.").foregroundStyle(ThawInk.supporting)
                }
                ForEach(store.links) { link in
                    HStack(spacing: ThawSpacing.row) {
                        QuicklinkTile(symbol: link.symbol)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(link.name)
                            Text(link.keyword)
                                .font(ThawType.footnote)
                                .foregroundStyle(ThawInk.supporting)
                            Text(link.url)
                                .font(ThawType.footnote)
                                .foregroundStyle(ThawInk.supporting)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        Button("Edit") { edit(link) }
                            .buttonStyle(.settingsGlass)
                    }
                }
                HStack {
                    Button("New Quicklink") { add() }
                    Button("Import from Raycast…") { importsFromRaycast = true }
                }
                .buttonStyle(.settingsGlass)
            })
        }
        .formStyle(.grouped)
        .task(id: importsFromRaycast) {
            guard importsFromRaycast else { return }
            await RaycastImportFlow.run(into: store, environment: .live)
            // A run cancelled because its page went away leaves the request: a page made since may be running it.
            if !Task.isCancelled {
                importsFromRaycast = false
            }
        }
        .sheet(isPresented: $showingEditor) {
            editor
        }
        .alert("Delete this quicklink?", isPresented: Binding(
            get: { pendingDelete != nil },
            set: {
                if !$0 {
                    pendingDelete = nil
                }
            }
        )) {
            Button("Delete", role: .destructive) {
                if let link = pendingDelete {
                    store.remove(link)
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
    }

    private var editor: some View {
        Form {
            ThawSection {
                TextField("Name", text: $draft.name)
                TextField("Keyword", text: $draft.keyword)
                TextField("URL", text: $draft.url)
                TextField("Symbol", text: $draft.symbol, prompt: Text("SF Symbol name"))
                LabeledContent("Open with") {
                    HStack {
                        Text(verbatim: draft.openWith.map { ResolvedApp(url: URL(fileURLWithPath: $0.path)).name }
                            ?? String(localized: "Default App", bundle: .floe, comment: "Beside Open with: the quicklink opens as any link of its kind does."))
                            .foregroundStyle(ThawInk.supporting)
                        Button("Choose…") { chooseApp() }
                        if draft.openWith != nil {
                            Button("Use Default") { draft.openWith = nil }
                        }
                    }
                    .buttonStyle(.settingsGlass)
                }
            } footer: {
                VStack(alignment: .leading, spacing: ThawSpacing.tight) {
                    Text("Use {query} where the search text goes, {selection} for the selected text and {clipboard} for the copied text.")
                    if let problem = shownProblem {
                        Text(problem).foregroundStyle(.red)
                    }
                }
            }
            if editingID != nil {
                ThawSection {
                    // The copy takes the editor over as a new link, and the one it was made from stays as saved.
                    Button("Duplicate") {
                        draft = draft.duplicate()
                        editingID = nil
                    }
                    .buttonStyle(.settingsGlass)
                    Button("Delete Quicklink…", role: .destructive) {
                        if let id = editingID,
                           let link = store.links.first(where: { $0.id == id })
                        {
                            showingEditor = false
                            pendingDelete = link
                        }
                    }
                    .buttonStyle(.settingsGlass)
                }
            }
        }
        .formStyle(.grouped)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { showingEditor = false }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(!isValid)
            }
        }
        .frame(minWidth: 380, minHeight: 320)
        .padding()
    }

    private var isValid: Bool {
        validationError == nil
    }

    private var validationError: String? {
        store.problem(with: draft, ignoring: editingID)
    }

    /// Why Save is off, once there is a name or keyword: a new link's empty fields are not a mistake yet.
    private var shownProblem: String? {
        draft.name.isEmpty && draft.keyword.isEmpty ? nil : validationError
    }

    private func add() {
        draft = Quicklink(name: "", keyword: "", url: "https://")
        editingID = nil
        showingEditor = true
    }

    private func edit(_ link: Quicklink) {
        draft = link
        editingID = link.id
        showingEditor = true
    }

    private func chooseApp() {
        guard let path = ModalGuard.chooseApp() else { return }
        draft.openWith = PreferredApps.choice(forAppAt: URL(fileURLWithPath: path), installed: .system)
    }

    private func save() {
        guard validationError == nil else { return }
        draft.keyword = draft.keyword.trimmingCharacters(in: .whitespaces)
        draft.name = draft.name.trimmingCharacters(in: .whitespaces)
        if editingID != nil {
            store.update(draft)
        } else {
            store.add(draft)
        }
        showingEditor = false
    }
}

private struct QuicklinkTile: View {
    let symbol: String
    @ThawScaledMetric private var side: CGFloat = 24

    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(LinearGradient(
                colors: [Color.orange.mix(with: .white, by: 0.18), .orange],
                startPoint: .top,
                endPoint: .bottom
            ))
            .overlay {
                Image(systemName: symbol)
                    .font(ThawFont(.system(size: 12, weight: .medium)))
                    .foregroundStyle(.white)
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
