//
//  Settings+Stored.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import ThawUI

extension AppSettings {
    /// The settings as they are written to the defaults. Every field is optional, so a file from an
    /// earlier version, or one missing a setting, still reads.
    struct Stored: Codable {
        var toggleHotkey: KeyCombination?
        var commandHotkeys: [String: KeyCombination]?
        var aliases: [String: String]?
        var disabledExtensions: Set<String>?
        var disabledCommands: Set<String>?
        var enabledCommands: Set<String>?
        var includeRaycastExtensions: Bool?
        var popToRootDelay: Int?
        var favorites: [String]?
        var fallbacks: [String]?
        var hiddenResults: [String: String]?
        var actionChoices: [String: KindActions]?
        var panelKeys: PanelKeyChoices?
        var quickPickHints: QuickPickHints?
        var switchesToASCIIInput: Bool?
        var hyperKey: HyperKey?
        var emojiSkinTone: EmojiSkinTone?
        var menuBarApp: MenuBarApp?
        var rememberMenuBarQuery: Bool?
        var clipboardHistoryEnabled: Bool?
        var diagnosticLogging: Bool?
        var searchSources: Set<String>?
        var indexesFileNames: Bool?
        var menuBarCommands: Set<String>?
        var notesApp: NotesApp?
        var notesURLTemplate: String?
        var notesFolder: String?
        var appSearchFolders: [String]?
        var terminalApp: AppChoice?
        var editorApp: AppChoice?
        var browserApp: AppChoice?
        var clipboardHandler: ClipboardHandler?
        var clipboardApp: AppChoice?
        var clipboardURL: String?
        var clipboardExcludedApps: [String]?
        var autoQuitApps: [String: AutoQuitDelay]?
        var menuBarItemNames: [String: String]?
        var showInDock: Bool?
        var showInMenuBar: Bool?
        var settingsTheme: SettingsTheme?
        /// A ThawTextSize by its raw value, which is not Codable.
        var textSize: String?
        var hasSeenOnboarding: Bool?
        var launcherTintIsDynamic: Bool?
        var launcherTintLight: LauncherTint?
        var launcherTintDark: LauncherTint?
        var launcherBorder: LauncherBorder?
        var launcherShowsBorder: Bool?
        var launcherShowsShadow: Bool?
        var launcherGlass: LauncherGlass?
        var followsThawAppearance: Bool?
        var launcherLayout: LauncherLayout?
        var searchFieldShape: SearchFieldShape?
        var searchFieldCorners: SearchFieldCorners?
        var searchFieldBeam: SearchFieldBeam?
        var searchFieldBeamFrameRate: Double?
        var separatesSearchField: Bool?
        var launcherScreen: String?
        var aiSource: AISource?
        var aiBaseURL: String?
        var aiModel: String?
        var aiTool: AITool?
        var aiToolModels: [String: String]?
        var aiOnThisMacOnly: Bool?
        var aiEnabled: Bool?
        var disabledBuiltIns: Set<String>?
        var remembersSearches: Bool?
        var keepsReceipts: Bool?
        var recordsExtensionAccess: Bool?
        var lentSignIns: Set<String>?
        var shellEnvironmentExtensions: Set<String>?
        var shell: ShellSettings?
        var fetchesExchangeRates: Bool?
        var focusShortcut: String?
        var awakeLetsDisplaySleep: Bool?
        var definitionKeyword: String?
        var pathSort: PathSort?
        var screenshotFolders: [String]?
        var readsScreenshotText: Bool?
        var screenshotRetention: ScreenshotRetention?
        var aiSourceByExtension: [String: AISource]?
        var syncsWithICloud: Bool?
        var syncsExtensionSettings: Bool?
        var backups: BackupSchedule?
    }
}

/// Pure rules for the extra folders searched for applications: standardized paths, no duplicates, and no defaults.
nonisolated enum AppSearchFolders {
    static func standardize(_ path: String) -> String {
        guard !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        let expanded = (path as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    static func normalized(_ folders: [String], defaults: [String] = AppEntry.roots + AppEntry.systemFolders) -> [String] {
        let excluded = Set(defaults.map(standardize))
        var seen = Set<String>()
        var result: [String] = []
        for folder in folders {
            let clean = standardize(folder)
            guard !clean.isEmpty, !excluded.contains(clean), seen.insert(clean).inserted else { continue }
            result.append(clean)
        }
        return result
    }

    static func adding(_ path: String, to folders: [String], defaults: [String] = AppEntry.roots + AppEntry.systemFolders) -> [String] {
        normalized(folders + [path], defaults: defaults)
    }

    static func removing(_ path: String, from folders: [String]) -> [String] {
        let target = standardize(path)
        return folders.filter { standardize($0) != target }
    }
}

extension AppSettings {
    /// How the launcher looks, taken in apart from the rest so neither list grows past reading.
    func applyAppearance(_ stored: Stored) {
        launcherTintLight = stored.launcherTintLight ?? launcherTintLight
        launcherTintDark = stored.launcherTintDark ?? launcherTintDark
        launcherTintIsDynamic = stored.launcherTintIsDynamic ?? launcherTintIsDynamic
        launcherBorder = stored.launcherBorder ?? launcherBorder
        launcherShowsBorder = stored.launcherShowsBorder ?? launcherShowsBorder
        launcherShowsShadow = stored.launcherShowsShadow ?? launcherShowsShadow
        launcherGlass = stored.launcherGlass ?? launcherGlass
        followsThawAppearance = stored.followsThawAppearance ?? followsThawAppearance
        launcherLayout = stored.launcherLayout ?? launcherLayout
        searchFieldCorners = stored.searchFieldCorners ?? stored.searchFieldShape.map(SearchFieldCorners.init) ?? .rounded
        searchFieldBeam = stored.searchFieldBeam ?? .colorful
        searchFieldBeamFrameRate = stored.searchFieldBeamFrameRate ?? 60
        separatesSearchField = stored.separatesSearchField ?? false
        launcherScreen = stored.launcherScreen ?? ""
    }

    /// The options a few built-in commands take.
    func applyCommandOptions(_ stored: Stored) {
        focusShortcut = stored.focusShortcut ?? ""
        definitionKeyword = stored.definitionKeyword ?? WordDefinition.keyword
        awakeLetsDisplaySleep = stored.awakeLetsDisplaySleep ?? false
        pathSort = stored.pathSort ?? .used
        screenshotFolders = stored.screenshotFolders ?? []
        readsScreenshotText = stored.readsScreenshotText ?? true
        screenshotRetention = stored.screenshotRetention ?? .forever
    }

    func makeStored() -> Stored {
        var stored = Stored()
        storeCommandsAndBehavior(into: &stored)
        storeAppsAndAppearance(into: &stored)
        storeAIAndSync(into: &stored)
        return stored
    }

    private func storeCommandsAndBehavior(into stored: inout Stored) {
        stored.toggleHotkey = toggleHotkey
        stored.commandHotkeys = commandHotkeys
        stored.aliases = aliases
        stored.disabledExtensions = disabledExtensions
        stored.disabledCommands = disabledCommands
        stored.enabledCommands = enabledCommands
        stored.includeRaycastExtensions = includeRaycastExtensions
        stored.popToRootDelay = popToRootDelay
        stored.favorites = favorites
        stored.fallbacks = fallbacks
        stored.hiddenResults = hiddenResults
        stored.actionChoices = actionChoices
        stored.panelKeys = panelKeys
        stored.quickPickHints = quickPickHints
        stored.switchesToASCIIInput = switchesToASCIIInput
        stored.hyperKey = hyperKey
        stored.emojiSkinTone = emojiSkinTone
        stored.menuBarApp = menuBarApp
        stored.rememberMenuBarQuery = rememberMenuBarQuery
        stored.clipboardHistoryEnabled = clipboardHistoryEnabled
        stored.diagnosticLogging = diagnosticLogging
        stored.searchSources = searchSources
        stored.indexesFileNames = indexesFileNames
        stored.menuBarCommands = menuBarCommands
        stored.menuBarItemNames = menuBarItemNames
        stored.showInDock = showInDock
        stored.showInMenuBar = showInMenuBar
        stored.settingsTheme = settingsTheme
        stored.textSize = textSize.rawValue
        stored.hasSeenOnboarding = hasSeenOnboarding
    }

    private func storeAppsAndAppearance(into stored: inout Stored) {
        stored.notesApp = notesApp
        stored.notesURLTemplate = notesURLTemplate
        stored.notesFolder = notesFolder
        stored.appSearchFolders = appSearchFolders
        stored.terminalApp = terminalApp
        stored.editorApp = editorApp
        stored.browserApp = browserApp
        stored.clipboardHandler = clipboardHandler
        stored.clipboardApp = clipboardApp
        stored.clipboardURL = clipboardURL
        stored.clipboardExcludedApps = clipboardExcludedApps
        stored.autoQuitApps = autoQuitApps
        stored.launcherTintIsDynamic = launcherTintIsDynamic
        stored.launcherTintLight = launcherTintLight
        stored.launcherTintDark = launcherTintDark
        stored.launcherBorder = launcherBorder
        stored.launcherShowsBorder = launcherShowsBorder
        stored.launcherShowsShadow = launcherShowsShadow
        stored.launcherGlass = launcherGlass
        stored.followsThawAppearance = followsThawAppearance
        stored.launcherLayout = launcherLayout
        stored.searchFieldShape = searchFieldCorners.nearestShape
        stored.searchFieldCorners = searchFieldCorners
        stored.searchFieldBeam = searchFieldBeam
        stored.searchFieldBeamFrameRate = searchFieldBeamFrameRate
        stored.separatesSearchField = separatesSearchField
        stored.launcherScreen = launcherScreen
    }

    private func storeAIAndSync(into stored: inout Stored) {
        stored.aiSource = aiSource
        stored.aiBaseURL = aiBaseURL
        stored.aiModel = aiModel
        stored.aiTool = aiTool
        stored.aiToolModels = aiToolModels
        stored.aiOnThisMacOnly = aiOnThisMacOnly
        stored.aiEnabled = aiEnabled
        stored.disabledBuiltIns = disabledBuiltIns
        stored.remembersSearches = remembersSearches
        stored.keepsReceipts = keepsReceipts
        stored.recordsExtensionAccess = recordsExtensionAccess
        stored.lentSignIns = lentSignIns
        stored.shellEnvironmentExtensions = shellEnvironmentExtensions
        stored.shell = shell
        stored.fetchesExchangeRates = fetchesExchangeRates
        stored.focusShortcut = focusShortcut
        stored.awakeLetsDisplaySleep = awakeLetsDisplaySleep
        stored.definitionKeyword = definitionKeyword
        stored.pathSort = pathSort
        stored.screenshotFolders = screenshotFolders
        stored.readsScreenshotText = readsScreenshotText
        stored.screenshotRetention = screenshotRetention
        stored.aiSourceByExtension = aiSourceByExtension
        stored.syncsWithICloud = syncsWithICloud
        stored.syncsExtensionSettings = syncsExtensionSettings
        stored.backups = backups
    }

    func addAppSearchFolder(_ path: String) {
        appSearchFolders = AppSearchFolders.adding(path, to: appSearchFolders)
    }

    func removeAppSearchFolder(_ path: String) {
        appSearchFolders = AppSearchFolders.removing(path, from: appSearchFolders)
    }

    /// The name of every stored setting, for the test that each one is classified for sync.
    static var storedFields: [String] {
        Mirror(reflecting: Stored()).children.compactMap(\.label)
    }
}
