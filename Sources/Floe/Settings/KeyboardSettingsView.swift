//
//  KeyboardSettingsView.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import SwiftUI
import ThawUI

/// Keyboard settings pane, allows users to select keyboard shortcuts for certain actions.
struct KeyboardSettingsView: View {
    @ObservedObject var settings: AppSettings
    var scripts: [ScriptCommand] = []
    var installed = AppLookup.system
    var accessibility: Permission?
    /// Keys with a collision, shown under the row they were recorded for.
    @State private var collision: (command: PanelCommand, text: String)?

    private static let directions: [PanelCommand] = [.selectNext, .selectPrevious]
    private static let picks: [PanelCommand] = PanelCommand.quickPickSlots.map { .quickPick($0) }

    var body: some View {
        let givenAway = settings.quickPicksGivenAway(actionKeys: actionKeysInForce)
        Form {
            ThawSection("Navigation") {
                Text("Keys that move the selection up or down.")
                    .foregroundStyle(ThawInk.supporting)
                ForEach(Self.directions, id: \.self) { row($0) }
                Toggle(isOn: usesArrows) {
                    Text("Also use arrow keys")
                    Text("To switch them off, give both directions keys of their own.")
                }
                .disabled(!settings.panelKeyMap.canTurnOffArrows)
                restore(Self.directions)
            }
            ThawSection("Quick Pick") {
                Text("Keys that run one of the first nine results in the search, Clipboard History, Search Files and the menu bar search.")
                    .foregroundStyle(ThawInk.supporting)
                ForEach(Self.picks, id: \.self) { row($0, givenAway: givenAway[$0]) }
                LabeledContent {
                    ThawPillPicker(selection: $settings.quickPickHints, values: QuickPickHints.allCases, title: \.title)
                        .accessibilityLabel(Text("Show keys beside results"))
                } label: {
                    Text("Show keys beside results")
                    Text("While Held shows them while their modifier keys are down.")
                }
                Toggle(isOn: $settings.panelKeys.quickPickInExtensions) {
                    Text("Also use in extensions")
                    Text("Run a row's main action in an extension's list or grid. An extension's own shortcuts come first. Extensions are made for Raycast, which doesn't do this, so some may not behave as expected.")
                }
                restore(Self.picks)
            }
            HyperKeySection(settings: settings, accessibility: accessibility)
            ThawSection("Input Source") {
                Toggle(isOn: $settings.switchesToASCIIInput) {
                    Text("Switch to ASCII when opening Floe")
                    Text("Select an ASCII-capable keyboard input source each time the launcher opens, instead of keeping the active input method.")
                }
            }
        }
        .formStyle(.grouped)
    }

    /// givenAway says why a quick pick left as it was has no keys: Floe's went to another command or an action.
    private func row(_ command: PanelCommand, givenAway: PanelKeyCollisionCheck? = nil) -> some View {
        LabeledContent {
            HotkeyRecorder(
                keyCombination: keys(for: command),
                onRecordingChange: { settings.isRecordingHotkey = $0 },
                label: { Text(command.title) }
            )
            .labelsHidden()
            .fixedSize()
        } label: {
            Text(command.title)
            if let collision, collision.command == command {
                Text(collision.text)
                    .foregroundStyle(.red)
            } else if let lost = settings.panelKeyLostToHotkey(command) {
                // A hotkey set on another page took the keys after they were recorded here.
                Text(lost.message)
                    .foregroundStyle(.red)
            } else if let givenAway {
                Text(givenAway.message)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func restore(_ commands: [PanelCommand]) -> some View {
        Button("Restore Defaults") {
            settings.panelKeys.restoreDefaults(commands)
            collision = nil
        }
        .buttonStyle(.settingsGlass)
        .disabled(settings.panelKeys.isDefault(commands))
    }

    /// Shows the arrows as they work: on again while one of Floe's hotkeys took a direction's keys.
    private var usesArrows: Binding<Bool> {
        Binding { settings.panelKeyMap.usesArrows } set: { settings.panelKeys.setUsesArrows($0) }
    }

    /// The keys in force for the command. Keys with a collision are not saved, and the row shows
    /// what the recorded hotkey collides with under the row.
    private func keys(for command: PanelCommand) -> Binding<KeyCombination?> {
        Binding {
            settings.panelKeyMap.keys(for: command)
        } set: { keys in
            var choices = settings.panelKeys
            if let refused = choices.trySet(keys, for: command, actionKeys: actionKeysInForce(), hotkeys: settings.floeHotkeys) {
                collision = (command, refused.message)
            } else {
                collision = nil
                settings.panelKeys = choices
            }
        }
    }

    /// The keys in force on the rows of every kind of result, by the title of the row that has them.
    private func actionKeysInForce() -> [KeyCombination: String] {
        settings.actionKeysInForce { kind in
            ActionOption.rows(for: kind, roleApps: PreferredApps.apps(choice: settings.appChoice, installed: installed), scripts: scripts)
        }
    }
}

private struct HyperKeySection: View {
    @ObservedObject var settings: AppSettings
    let accessibility: Permission?

    var body: some View {
        ThawSection("Hyper Key") {
            ThawPicker(selection: $settings.hyperKey) {
                Text("Off").tag(HyperKey?.none)
                ForEach(HyperKey.allCases, id: \.self) { Text($0.title).tag(HyperKey?.some($0)) }
            } label: {
                Text("Hyper Key")
                Text("Holding this key counts as holding ⌃⌥⇧⌘, for hotkeys no other app uses. It stops doing what it did before.")
            }
            if settings.hyperKey != nil, let accessibility, !accessibility.hasPermission {
                LabeledContent {
                    Button("Grant Access") { accessibility.performRequest() }
                        .buttonStyle(.settingsGlass)
                } label: {
                    Text("Accessibility is off")
                    Text("Floe needs Accessibility to change what the key does.")
                }
            }
        }
    }
}
