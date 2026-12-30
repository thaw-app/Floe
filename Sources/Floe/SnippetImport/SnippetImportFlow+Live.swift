//
//  SnippetImportFlow+Live.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import UniformTypeIdentifiers

extension SnippetImportFlow.Environment {
    /// Panels and alerts of the settings process, and this Mac's own text replacements.
    static var live: Self {
        Self(
            chooseFile: chooseFile,
            read: SnippetImportFlow.read,
            textReplacements: {
                // They are in the global domain, which any app reads without asking for access.
                SnippetExport.replacements(in: UserDefaults.standard.array(forKey: SnippetExport.replacementsKey) as? [[String: Any]] ?? [])
            },
            tell: RaycastImportFlow.Environment.showAlert
        )
    }

    private static func chooseFile() -> URL? {
        ModalGuard.run {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [UTType(filenameExtension: "alfredsnippets") ?? .data, .propertyList]
            panel.allowsMultipleSelection = false
            panel.message = SnippetImportFlow.fileHint
            return panel.runModal() == .OK ? panel.url : nil
        }
    }
}
