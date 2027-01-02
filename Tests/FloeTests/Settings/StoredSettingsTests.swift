//
//  StoredSettingsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing
import ThawUI

/// A setting has to be written in one place and read in another, and one left out of either is forgotten at the next launch.
struct StoredSettingsTests {
    private static let app = AppChoice(bundleIdentifier: "com.example.app", path: "/Applications/Example.app")
    private static let key = KeyCombination(key: .j, modifiers: .control)

    private static func changeCommands(_ stored: inout AppSettings.Stored) {
        var actions = KindActions()
        actions.hidden = [ActionID(rawValue: "copy-path")]
        var panelKeys = PanelKeyChoices()
        panelKeys.set(key, for: .selectNext)
        var shell = ShellSettings()
        shell.runs = false
        stored.toggleHotkey = key
        stored.commandHotkeys = ["hello/planets": key]
        stored.aliases = ["hello/planets": "pl"]
        stored.disabledExtensions = ["coffee"]
        stored.disabledCommands = ["hello/greet"]
        stored.enabledCommands = ["hello/extra"]
        stored.includeRaycastExtensions = false
        stored.popToRootDelay = 30
        stored.favorites = ["settings"]
        stored.fallbacks = ["files"]
        stored.hiddenResults = ["app:/Applications/Chess.app": "Chess"]
        stored.actionChoices = ["file": actions]
        stored.panelKeys = panelKeys
        stored.quickPickHints = .never
        stored.switchesToASCIIInput = true
        stored.hyperKey = .capsLock
        stored.emojiSkinTone = .dark
        stored.rememberMenuBarQuery = true
        stored.searchSources = ["tabs"]
        stored.indexesFileNames = true
        stored.menuBarCommands = ["github/unread"]
        stored.disabledBuiltIns = ["emoji"]
        stored.lentSignIns = ["github"]
        stored.shellEnvironmentExtensions = ["brew"]
        stored.shell = shell
        stored.focusShortcut = "Focus"
        stored.awakeLetsDisplaySleep = true
        stored.definitionKeyword = "meaning"
        stored.pathSort = .created
    }

    private static func changeApps(_ stored: inout AppSettings.Stored) {
        stored.menuBarApp = .punkto
        stored.clipboardHistoryEnabled = false
        stored.diagnosticLogging = true
        stored.notesApp = .folder
        stored.notesURLTemplate = "example://new?text={text}"
        stored.notesFolder = "/tmp/Notes"
        stored.appSearchFolders = ["/opt/Example Apps"]
        stored.terminalApp = app
        stored.editorApp = app
        stored.browserApp = app
        stored.clipboardHandler = .link
        stored.clipboardApp = app
        stored.clipboardURL = "example://clipboard"
        stored.clipboardExcludedApps = ["com.example.secret"]
        stored.autoQuitApps = ["com.example.app": .five]
        stored.menuBarItemNames = ["com.a|status": "Renamed"]
        stored.showInDock = true
        stored.showInMenuBar = false
        stored.hasSeenOnboarding = true
        stored.remembersSearches = false
        stored.keepsReceipts = false
        stored.recordsExtensionAccess = false
        stored.fetchesExchangeRates = true
        stored.screenshotFolders = ["/tmp/Screenshots"]
        stored.readsScreenshotText = false
        stored.screenshotRetention = .month
        stored.aiSource = .api
        stored.aiBaseURL = "http://localhost:11434/v1"
        stored.aiModel = "small"
        stored.aiTool = .codex
        stored.aiToolModels = ["codex": "small"]
        stored.aiOnThisMacOnly = true
        stored.aiEnabled = false
        stored.aiSourceByExtension = ["journal": .appleIntelligence]
        stored.syncsWithICloud = true
        stored.syncsExtensionSettings = false
        stored.backups = BackupSchedule(isOn: true, frequency: .weekly)
    }

    private static func changeLook(_ stored: inout AppSettings.Stored) {
        stored.settingsTheme = .black
        stored.textSize = ThawTextSize.large.rawValue
        stored.launcherTintIsDynamic = true
        stored.launcherTintLight = LauncherTint(kind: .solid, opacity: 0.4)
        stored.launcherTintDark = LauncherTint(kind: .gradient, opacity: 0.5)
        stored.launcherBorder = LauncherBorder(width: 2)
        stored.launcherShowsBorder = true
        stored.launcherShowsShadow = true
        stored.launcherGlass = LauncherGlass(style: .clear)
        stored.followsThawAppearance = true
        stored.launcherLayout = .compact
        stored.searchFieldShape = .square
        stored.searchFieldCorners = .square
        stored.searchFieldBeam = .ocean
        stored.searchFieldBeamFrameRate = 30
        stored.separatesSearchField = true
        stored.launcherScreen = "Built-in Display"
    }

    private static func object(_ data: Data) throws -> [String: NSObject] {
        try #require(try JSONSerialization.jsonObject(with: data) as? [String: NSObject])
    }

    @Test func everyStoredSettingComesBackAfterASave() throws {
        var stored = AppSettings.Stored()
        Self.changeCommands(&stored)
        Self.changeApps(&stored)
        Self.changeLook(&stored)
        let data = try JSONEncoder().encode(stored)
        let changed = try Self.object(data)
        let fresh = try Self.object(AppSettings.freshStoredJSON())
        for name in AppSettings.storedFields {
            #expect(changed[name] != nil && changed[name] != fresh[name], "give \(name) a value here that is not its default")
        }

        let scratch = ScratchDefaults()
        scratch.defaults.set(data, forKey: "settings")
        let settings = AppSettings(defaults: scratch.defaults, savesAfterEdits: false)
        let saved = try Self.object(JSONEncoder().encode(settings.makeStored()))
        for name in AppSettings.storedFields {
            #expect(saved[name] == changed[name], "\(name) is not read by apply or not written by makeStored")
        }
    }
}
