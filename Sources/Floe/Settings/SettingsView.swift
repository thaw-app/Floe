//
//  SettingsView.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Algorithms
import AppKit
import SwiftUI
import ThawUI

struct SettingsView: View {
    @ObservedObject var catalog: CatalogStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var selection: SettingsSelection
    @State private var search: SearchModel
    private let stores: SettingsStores

    /// The search is passed in only by the benchmark, which types into it.
    init(catalog: CatalogStore, stores: SettingsStores, selection: SettingsSelection, search: SearchModel? = nil) {
        self.catalog = catalog
        self.stores = stores
        settings = stores.settings
        self.selection = selection
        _search = State(initialValue: search ?? SearchModel())
    }

    var body: some View {
        ThawSettingsShell(title: Text(title)) {
            SettingsSidebarPaneList(catalog: catalog, settings: settings, selection: selection)
        } detail: {
            detail.scrollContentBackground(settings.settingsTheme.formBackground)
        }
        .settingsSearchField(search, selection: selection)
        .updateConsentSheet(stores.updates)
        .settingsWindowBackground(settings.settingsTheme.windowBackground, appearance: settings.settingsTheme.windowAppearance)
        // Glass buttons are capsules, as in macOS's own glass windows.
        .buttonBorderShape(.capsule)
    }

    /// The pane's name in the toolbar, the one its sidebar row has.
    private var title: String {
        guard !search.isSearching else { return String(localized: "Search", bundle: .floe) }
        return switch selection.page {
        case .general: SearchPaneLabel.general.title
        case .commands: SearchPaneLabel.commands.title
        case .actions: SearchPaneLabel.actions.title
        case .applications: SearchPaneLabel.applications.title
        case .ai: SearchPaneLabel.ai.title
        case .sync: SearchPaneLabel.sync.title
        case .quicklinks, .raycastImport: SearchPaneLabel.quicklinks.title
        case .fallbacks: SearchPaneLabel.fallbacks.title
        case .snippets: SearchPaneLabel.snippets.title
        case .extensionStore: SearchPaneLabel.extensionStore.title
        case .appearance: SearchPaneLabel.appearance.title
        case .keyboard: SearchPaneLabel.keyboard.title
        case .privacy: SearchPaneLabel.privacy.title
        case .about: SearchPaneLabel.about.title
        case let .extensionPage(name): catalog.allCommands.first { $0.extensionName == name }?.extensionTitle ?? name
        }
    }

    @ViewBuilder
    private var detail: some View {
        if search.isSearching {
            // Results take over the detail column until one is chosen or the query is cleared.
            SettingsSearchResults(selection: selection) { SearchIndex.entries(commands: catalog.allCommands) }
        } else {
            pane
        }
    }

    @ViewBuilder
    private var pane: some View {
        switch selection.page {
        case .general:
            GeneralSettingsView(settings: settings, updates: stores.updates, showWelcome: stores.showWelcome)
        case .commands:
            CommandsSettingsView(catalog: catalog, settings: settings)
        case .actions:
            Form {
                ActionsSettingsSection(settings: settings, scripts: catalog.allScripts)
            }
            .formStyle(.grouped)
        case .applications:
            ApplicationSettingsView(catalog: catalog, settings: settings)
        case .ai:
            Form {
                AISettingsSection(settings: settings)
                    .disabled(!settings.aiEnabled)
            }
            .formStyle(.grouped)
            .thawAnimation(ThawMotion.settle, value: settings.aiSource)
            // The page's switch beside its name, as an extension's page has.
            .settingsPageControls {
                Toggle("Use AI", isOn: $settings.aiEnabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .help(Text("Off, Ask AI leaves the search and extensions that ask AI are told it's off. Nothing is asked of any AI.", comment: "The tooltip of the switch beside the AI page's name."))
            }
        case .sync:
            SyncSettingsView(catalog: catalog, settings: settings, sync: stores.sync)
        case .quicklinks, .raycastImport:
            QuicklinksSettingsPage(store: stores.quicklinks, importsFromRaycast: $selection.importsFromRaycast)
        case .fallbacks:
            FallbacksSettingsPage(catalog: catalog, settings: settings, quicklinks: stores.quicklinks)
        case .snippets:
            SnippetsSettingsPage(store: stores.snippets)
        case .extensionStore:
            ExtensionStoreSettingsPage(store: stores.extensions, settings: settings)
        case .appearance:
            AppearanceSettingsPane(settings: settings, follower: stores.appearance)
        case .keyboard:
            KeyboardSettingsView(settings: settings, scripts: catalog.allScripts, accessibility: AppPermissions.shared.accessibility)
        case .privacy:
            PrivacySettingsPane(settings: settings, stores: stores)
        case .about:
            FloeAboutPane(updatesManager: stores.updates)
        case let .extensionPage(name):
            ExtensionSettingsView(
                catalog: catalog,
                settings: settings,
                commands: catalog.allCommands.filter { $0.extensionName == name },
                extensions: stores.extensions,
                access: stores.extensionAccess,
                onRemoved: { selection.page = .extensionStore }
            )
            .id(name)
        }
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var settings: AppSettings
    let updates: UpdatesManager
    let showWelcome: () -> Void

    var body: some View {
        Form {
            ThawSection("Floe") {
                HotkeyRecorder(
                    keyCombination: $settings.toggleHotkey,
                    onRecordingChange: { settings.isRecordingHotkey = $0 },
                    label: {
                        Text("Open Floe")
                    }
                )
                LaunchAtLoginToggle(settings: settings)
                Toggle("Show in Dock", isOn: $settings.showInDock)
                Toggle("Show in Menu Bar", isOn: $settings.showInMenuBar)
                AutomaticUpdateCheckToggle(updatesManager: updates)
                ThawPicker(selection: $settings.popToRootDelay) {
                    Text("Immediately").tag(0)
                    Text("After 30 seconds").tag(30)
                    Text("After 90 seconds").tag(90)
                    Text("After 5 minutes").tag(300)
                } label: {
                    Text("Return to root search")
                    Text("How long a closed launcher keeps the command you had open.")
                }
                LabeledContent {
                    ThawPillPicker(selection: $settings.settingsTheme, values: SettingsTheme.allCases, title: \.title)
                        .accessibilityLabel(Text("Theme"))
                } label: {
                    Text("Theme")
                    Text("Applies to Settings and the welcome window. Black suits OLED displays.")
                }
                LabeledContent {
                    ThawPillPicker(selection: $settings.textSize, values: ThawTextSize.allCases, title: \.title)
                        .accessibilityLabel(Text("Text size"))
                } label: {
                    Text("Text size", comment: "A setting: how large the whole app draws its text.")
                    Text("Applies to the launcher and every window. The launcher grows with larger text.", comment: "Under the Text size setting.")
                }
            }
            WelcomeSettingsSection(showWelcome: showWelcome)
        }
        .formStyle(.grouped)
    }
}
