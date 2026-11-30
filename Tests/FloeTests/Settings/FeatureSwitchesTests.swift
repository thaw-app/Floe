//
//  FeatureSwitchesTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

/// A built-in command switched off leaves the search with its keyword and hotkey, and AI switched off asks nothing.
@MainActor
struct FeatureSwitchesTests {
    private let settings = AppSettings(defaults: MemoryDefaults())

    private func context(_ query: String, off: Set<String>) -> SearchContext {
        var context = SearchContext(query: query)
        context.disabledBuiltIns = off
        return context
    }

    @Test func aBuiltInCommandIsOnUntilItIsSwitchedOff() {
        #expect(settings.isOn(.fileSearch))
        settings.setOn(false, .fileSearch)
        #expect(!settings.isOn(.fileSearch))
        #expect(settings.disabledBuiltIns == [RootItem.fileSearchKey])
        settings.setOn(true, .fileSearch)
        #expect(settings.isOn(.fileSearch))
        #expect(settings.isOn(.app(AppEntry(name: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app")))), "only built-in commands have this switch")
    }

    @Test func clipboardHistorysSwitchStopsTheRecordingWhileFloeKeepsTheHistory() {
        settings.clipboardHandler = .floe
        settings.setOn(false, .clipboardHistory)
        #expect(!settings.clipboardHistoryEnabled)
        settings.setOn(true, .clipboardHistory)
        #expect(settings.clipboardHistoryEnabled)

        settings.clipboardHandler = .app
        settings.setOn(false, .clipboardHistory)
        #expect(settings.clipboardHistoryEnabled, "another app keeps the history, and Floe's switch on recording is left alone")
        #expect(!settings.isOn(.clipboardApp(.floe)), "the row that opens the other app goes with it")
    }

    @Test func aCommandSwitchedOffIsLeftOutOfTheSearch() {
        let shown = CatalogSearchProvider().contribution(for: context("", off: [RootItem.fileSearchKey, RootItem.clipboardHistoryKey])).ranked.map(\.id)
        #expect(!shown.contains(RootItem.fileSearch.id))
        #expect(!shown.contains(RootItem.clipboardHistory.id))
        #expect(shown.contains(RootItem.noteDesk.id))
    }

    @Test func itsKeywordGoesWithIt() {
        let scopes: [any SearchScope] = [FileSearchScope()]
        #expect(RootSearch.scope(in: context("files invoice", off: []), scopes: scopes) != nil)
        #expect(RootSearch.scope(in: context("files invoice", off: [RootItem.fileSearchKey]), scopes: scopes) == nil)

        var hints = context("", off: [RootItem.clipboardHistoryKey])
        hints.searchSources = [SearchSourceInfo.files.id]
        let offered = KeywordHint.offered(in: hints).map(\.keyword)
        #expect(offered.contains(FileSearchScope.word))
        #expect(!offered.contains(ClipboardSearchScope.word))
    }

    @Test func emojiSwitchedOffNoLongerAnswersTheColon() {
        #expect(!EmojiSearchProvider().contribution(for: context(":smile", off: [])).sectioned.isEmpty)
        #expect(EmojiSearchProvider().contribution(for: context(":smile", off: [RootItem.emojiSearchKey])).sectioned.isEmpty)
    }

    @Test func itsHotkeyDoesNothing() {
        let model = LauncherModel(settings: settings, snapshot: CatalogSnapshot(apps: [], commands: []), scopes: [], sources: [])
        var shown = 0
        model.panelHost.showPanel = { shown += 1 }
        settings.setOn(false, .emojiSearch)
        model.runFromHotkey(.emojiSearch)
        #expect(shown == 0)
        #expect(model.query.isEmpty)
    }

    @Test func aiSwitchedOffAsksNothingAndSaysWhere() {
        #expect(throws: Never.self) { try AIAnswer.requireOn(true) }
        #expect(throws: ProviderError.failed(AIAnswer.offMessage)) { try AIAnswer.requireOn(false) }
        #expect(AIAnswer.offMessage.contains("Settings › AI"))
    }

    @Test func bothSwitchesAreKeptAndStayOnThisMac() throws {
        let defaults = MemoryDefaults()
        let first = AppSettings(defaults: defaults)
        first.aiEnabled = false
        first.setOn(false, .noteDesk)
        first.save()
        let second = AppSettings(defaults: defaults)
        #expect(!second.aiEnabled)
        #expect(!second.isOn(.noteDesk))
        #expect(AppSettings.storedFields.contains("aiEnabled") && AppSettings.storedFields.contains("disabledBuiltIns"))
        for name in ["aiEnabled", "disabledBuiltIns"] {
            #expect(SettingsSync.thisMacOnly[name] != nil, "decided on each Mac")
            #expect(!SettingsSync.synced.map(\.name).contains(name))
        }
    }

    @Test func clipboardHistorysSwitchStopsTheRecordingWhateverOffSays() {
        settings.clipboardHandler = .floe
        settings.clipboardHistoryEnabled = true
        #expect(settings.recordsClipboardHistory)
        // As an imported settings file leaves it: the command off, and Off in the clipboard picker not chosen.
        settings.disabledBuiltIns = [RootItem.clipboardHistoryKey]
        #expect(!settings.recordsClipboardHistory)
    }

    @Test func theMenuScopesGoWithTheirCommands() {
        #expect(MenuBarSearchScope().builtIn?.id == RootItem.menuBarSearch.id)
        #expect(MenuItemSearchScope().builtIn?.id == RootItem.menuItemSearch.id)
    }

    @Test func aSwitchChangeAsksAnOpenScopeAgain() throws {
        let scopes: [any SearchScope] = [KeywordSearchScope()]
        let word = KeywordSearchScope().keyword
        let before = try #require(RootSearch.scope(in: context(word, off: []), scopes: scopes))
        let after = try #require(RootSearch.scope(in: context(word, off: [RootItem.emojiSearchKey]), scopes: scopes))
        #expect(before.query == after.query)
        #expect(before.off != after.off, "the Keywords list drops the emoji hint")
    }

    @Test func fileSearchSwitchedOffTakesTheIndexAndTheFallbackAlong() {
        var followed: [Bool] = []
        let watching = settings.keepsFileIndexChanges.sink { followed.append($0) }
        defer { watching.cancel() }
        settings.indexesFileNames = true
        settings.setOn(false, .fileSearch)
        #expect(!settings.keepsFileIndex)
        #expect(settings.indexesFileNames, "the Privacy switch keeps its value")
        settings.setOn(true, .fileSearch)
        #expect(followed == [false, true, false, true], "off at first, on, off with File Search, on again")

        let searchFiles = RootItem.searchFiles("invoice").id
        #expect(FallbackSearchProvider().contribution(for: context("invoice", off: [])).appended.map(\.item.id).contains(searchFiles))
        #expect(!FallbackSearchProvider().contribution(for: context("invoice", off: [RootItem.fileSearchKey])).appended.map(\.item.id).contains(searchFiles))
    }
}
