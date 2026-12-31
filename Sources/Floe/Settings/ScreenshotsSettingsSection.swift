//
//  ScreenshotsSettingsSection.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import AppKit
import SwiftUI
import ThawUI

/// Where screenshots are saved and found: macOS's own folder for them, the folders other apps save to, whether
/// the text in them is read, and when old ones go to the Trash.
struct ScreenshotsSettingsSection: View {
    @ObservedObject var settings: AppSettings
    /// Read from macOS when the section is shown, after it is changed here, and when Settings comes to the front
    /// again: the Screenshot app's Options menu may have changed it.
    @State private var location = ScreenshotLocation.current()

    var body: some View {
        ThawSection("Screenshots") {
            LabeledContent {
                Button("Choose…") {
                    if let folder = Self.chooseFolder() {
                        ScreenshotLocation.set(folder)
                        location = ScreenshotLocation.current()
                    }
                }
                .buttonStyle(.settingsGlass)
            } label: {
                Text("Save screenshots to")
                Text(verbatim: (location.path as NSString).abbreviatingWithTildeInPath).font(ThawType.body.monospaced())
                Text("Where macOS saves the screenshots you take. The Screenshot app's Options menu sets the same folder.")
            }
            Toggle(isOn: $settings.readsScreenshotText) {
                Text("Search the text in screenshots")
                Text("Floe reads the text in your screenshots and keeps it on this Mac, so a search can find it. Turning this off deletes what was read.")
            }
            ThawPicker(selection: $settings.screenshotRetention) {
                ForEach(ScreenshotRetention.allCases, id: \.self) { Text($0.title).tag($0) }
            } label: {
                Text("Move old screenshots to the Trash")
                Text(ScreenshotRetention.explanation)
            }
            ForEach(settings.screenshotFolders, id: \.self) { path in
                LabeledContent {
                    Button("Remove") { settings.screenshotFolders.removeAll { $0 == path } }
                        .buttonStyle(.settingsGlass)
                } label: {
                    Text(verbatim: (path as NSString).abbreviatingWithTildeInPath).font(ThawType.body.monospaced())
                }
            }
            LabeledContent {
                Button("Add Folder…") {
                    if let folder = Self.chooseFolder(), !settings.screenshotFolders.contains(folder.path) {
                        settings.screenshotFolders.append(folder.path)
                    }
                }
                .buttonStyle(.settingsGlass)
            } label: {
                Text("Other screenshot folders")
                Text("Search Screenshots finds the screenshots macOS takes anywhere in your home folder, except in Library and hidden folders. Add those, and the folders other apps such as CleanShot or Shottr save to.")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            location = ScreenshotLocation.current()
        }
    }

    private static func chooseFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Choose", bundle: .floe)
        return panel.runModal() == .OK ? panel.url : nil
    }
}
