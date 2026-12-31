//
//  SnippetsSettingsPage.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import SwiftUI
import ThawUI

/// Snippets: whether keywords expand as you type, and the list of snippets with their editor.
struct SnippetsSettingsPage: View {
    @ObservedObject var store: SnippetStore
    @State private var editing: Snippet?
    /// The import started last, which the next one or leaving the page ends if it is still running.
    @State private var importing: Task<Void, Never>?

    var body: some View {
        Form {
            ThawSection(
                header: { Text("Expansion") },
                content: { Toggle("Expand keywords as you type", isOn: $store.expansionEnabled) },
                footer: {
                    Text(AccessibilityNotice.snippets.text())
                }
            )
            ThawSection("Snippets") {
                if store.snippets.isEmpty {
                    Text("No snippets yet.").foregroundStyle(ThawInk.supporting)
                }
                ForEach(store.snippets) { snippet in
                    Button {
                        editing = snippet
                    } label: {
                        LabeledContent {
                            Text(snippet.keyword).font(ThawType.body.monospaced()).foregroundStyle(ThawInk.supporting)
                        } label: {
                            Text(snippet.name)
                            Text(snippet.firstLine).lineLimit(1)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                HStack {
                    Button("New Snippet") { editing = Snippet(name: "", keyword: "", text: "") }
                    Button("Import…") { startImport(.file) }
                    Button("Import Text Replacements") { startImport(.textReplacements) }
                }
                .buttonStyle(.settingsGlass)
            }
        }
        .formStyle(.grouped)
        .onDisappear { importing?.cancel() }
        .sheet(item: $editing) { snippet in
            SnippetEditor(snippet: snippet, others: store.snippets, isNew: !store.snippets.contains { $0.id == snippet.id }) { result in
                if let result {
                    store.upsert(result)
                }
                editing = nil
            } onDelete: {
                store.remove(snippet)
                editing = nil
            } onDuplicate: {
                editing = $0.duplicate()
            }
        }
    }

    private func startImport(_ source: SnippetImportFlow.Source) {
        importing = SnippetImportFlow.start(source, inPlaceOf: importing, into: store, environment: .live)
    }
}

private struct SnippetEditor: View {
    @State var snippet: Snippet
    /// The snippets already saved, whose keywords this one may not take.
    let others: [Snippet]
    let isNew: Bool
    let onDone: (Snippet?) -> Void
    let onDelete: () -> Void
    /// Opens a copy of what is in the editor as a new snippet, and leaves this one as it was saved.
    let onDuplicate: (Snippet) -> Void
    @State private var confirmingDelete = false

    private var problem: String? {
        Snippet.keywordProblem(snippet.keyword, id: snippet.id, among: others)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                ThawSection {
                    TextField("Name", text: $snippet.name)
                    TextField("Keyword", text: $snippet.keyword, prompt: Text(";sig"))
                    if let problem, !snippet.keyword.isEmpty {
                        Text(problem).foregroundStyle(.red)
                    }
                } footer: {
                    Text("Placeholders: {clipboard} {date} {time} {datetime} {uuid} {day} {cursor}")
                }
                ThawSection("Text") {
                    TextEditor(text: $snippet.text)
                        .font(ThawType.body.monospaced())
                        .frame(minHeight: 140)
                }
            }
            .formStyle(.grouped)
            HStack {
                if !isNew {
                    Button("Delete…", role: .destructive) { confirmingDelete = true }
                        .buttonStyle(.settingsGlass)
                    Button("Duplicate") { onDuplicate(snippet) }
                        .buttonStyle(.settingsGlass)
                }
                Spacer()
                Button("Cancel") { onDone(nil) }
                    .buttonStyle(.settingsGlass)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    snippet.keyword = snippet.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                    onDone(snippet)
                }
                .buttonStyle(.thawProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(snippet.name.trimmingCharacters(in: .whitespaces).isEmpty || problem != nil)
            }
            .padding()
        }
        .frame(width: 460, height: 440)
        .alert("Delete \u{201C}\(snippet.name)\u{201D}?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive, action: onDelete)
            Button("Cancel", role: .cancel) { /* the alert closes itself */ }
        }
    }
}
