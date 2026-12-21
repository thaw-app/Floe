//
//  EmojiTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

struct EmojiTests {
    @Test func aWordTheUserGaveAnEmojiFindsItFirstInAnySkinTone() {
        let words = EmojiCatalog.ownWords(in: ["emoji:👍": "Ship, lgtm", "app:/Applications/Safari.app": "web"])
        #expect(words == ["emoji:👍": ["ship", "lgtm"]], "only an emoji's alias, one word for each")
        #expect(EmojiCatalog.search(term: "ship", frecency: { _ in 0 }).first?.character == "🚢")
        #expect(EmojiCatalog.search(term: "ship", frecency: { _ in 0 }, words: words).first?.character == "👍")
        #expect(EmojiCatalog.search(term: "lg", frecency: { _ in 0 }, words: words).first?.character == "👍", "from its start too")
        let thumb = EmojiResult(character: "👍", name: "Thumbs Up")
        #expect(RootItem.emoji(thumb).settingsKey == "emoji:👍")
        #expect(RootItem.emoji(thumb.toned(.dark)).settingsKey == "emoji:👍")
    }

    @Test func aReleasedTableIsBuiltAgainByTheNextSearch() {
        let before = EmojiCatalog.search(term: "fire", frecency: { _ in 0 }).map(\.character)
        let builds = EmojiCatalog.buildCount
        EmojiCatalog.release()
        #expect(EmojiCatalog.search(term: "fire", frecency: { _ in 0 }).map(\.character) == before)
        #expect(EmojiCatalog.buildCount > builds)
    }

    @Test func anEmptyTermListsRecentsByUseThenTheStandbys() {
        // The heart is used most. The star and the fire are used equally; the star comes first in the table.
        let usage = ["❤️": 5.0, "🔥": 1.0, "⭐": 1.0]
        let results = EmojiCatalog.search(term: "", frecency: { usage[$0] ?? 0 })
        #expect(results.map(\.character) == ["❤️", "⭐", "🔥", "😀", "👍", "🎉", "✅", "❌"])
    }

    @Test func anEmptyTermKeepsToTheLimit() {
        let usage = ["❤️": 5.0, "🔥": 1.0, "⭐": 1.0]
        #expect(EmojiCatalog.search(term: "", frecency: { usage[$0] ?? 0 }, limit: 2).map(\.character) == ["❤️", "⭐"])
        #expect(EmojiCatalog.search(term: "", frecency: { _ in 0 }, limit: 3).map(\.character) == ["🔥", "❤️", "😀"])
    }

    @Test func equalMatchesKeepTheTablesOrder() {
        // All three answer to the word "lol" outright, so only their place in the table orders them.
        let laughs = EmojiCatalog.search(term: "lol", frecency: { _ in 0 }, limit: 3)
        #expect(laughs.map(\.character) == ["😄", "😆", "😂"])
    }

    @Test func useLiftsAnEqualMatch() {
        let laughs = EmojiCatalog.search(term: "lol", frecency: { $0 == "😂" ? 3 : 0 }, limit: 3)
        #expect(laughs.map(\.character) == ["😂", "😄", "😆"])
    }

    @Test(arguments: [
        ("fire", "🔥"), ("red heart", "❤️"), ("+1", "👍"), ("<3", "❤️"), ("spain", "🇪🇸"), ("summation", "∑"),
    ])
    func aNameAWordOrAnEmoticonFindsItsEmojiFirst(term: String, emoji: String) {
        #expect(EmojiCatalog.search(term: term, frecency: { _ in 0 }).first?.character == emoji)
    }

    @Test func aWordFromTheTableFindsAnEmojiItsNameLacks() {
        #expect(EmojiCatalog.search(term: "rofl", frecency: { _ in 0 }).map(\.character).contains("😂"))
        #expect(EmojiCatalog.entries().first { $0.character == "😂" }?.name == "Face With Tears Of Joy")
    }

    @Test(arguments: ["🇪🇸", "👨\u{200D}👩\u{200D}👧", "🏳️\u{200D}🌈", "1️⃣", "❤️\u{200D}🔥"])
    func anEmojiOfSeveralCharactersIsInTheCatalog(emoji: String) {
        #expect(EmojiCatalog.entries().contains { $0.character == emoji })
    }

    @Test func aSymbolTheTableLacksIsStillFoundByItsUnicodeName() {
        #expect(EmojiCatalog.search(term: "box drawings light horizontal", frecency: { _ in 0 }).first?.character == "\u{2500}")
    }

    @Test func eachCharacterIsListedOnce() {
        let plain = EmojiCatalog.entries().map { EmojiTable.plain($0.character) }
        #expect(Set(plain).count == plain.count)
    }

    @Test func bothFormsOfASymbolCountAsOne() {
        #expect(EmojiResult.id(for: "❤️") == EmojiResult.id(for: "❤"))
        #expect(EmojiResult.id(for: "😀") != EmojiResult.id(for: "😃"))
    }

    @Test func aRowIsReadAndAnEmojiNewerThanThisMacIsLeftOut() {
        let text = "# a comment\n😀\tgrinning face\tsmile\t:D\n\u{0378}\tunassigned\n→\tright arrow\n"
        #expect(EmojiTable.rows(in: text) == [
            EmojiTable.Row(character: "😀", name: "grinning face", keywords: ["smile", ":D"]),
            EmojiTable.Row(character: "→", name: "right arrow", keywords: []),
        ])
    }

    @Test func aNameIsTitledWithoutLoweringItsCapitals() {
        #expect(EmojiTable.titled("OK hand") == "OK Hand")
        #expect(EmojiTable.titled("flag: Spain") == "Flag: Spain")
    }

    @Test(arguments: [
        ("\u{1F44B}", EmojiSkinTone.medium, "\u{1F44B}\u{1F3FD}"),
        ("\u{1F44D}", .dark, "\u{1F44D}\u{1F3FF}"),
        ("\u{261D}\u{FE0F}", .light, "\u{261D}\u{1F3FB}"),
        ("\u{1F469}\u{200D}\u{1F4BB}", .mediumDark, "\u{1F469}\u{1F3FE}\u{200D}\u{1F4BB}"),
    ])
    func aHandOrAPersonTakesTheTone(emoji: String, tone: EmojiSkinTone, toned: String) {
        #expect(tone.applied(to: emoji) == toned)
        #expect(toned.count == 1, "still one picture")
    }

    @Test(arguments: [
        "\u{1F600}", "\u{2764}\u{FE0F}", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", "\u{1F44B}\u{1F3FB}", "A", "",
    ])
    func whatTakesNoToneOrMoreThanOneIsLeftAsItIs(emoji: String) {
        #expect(EmojiSkinTone.medium.applied(to: emoji) == emoji)
    }

    @Test func everyToneHasANameForThePicker() {
        #expect(EmojiSkinTone.allCases.map(\.label) == ["Default", "Light", "Medium-Light", "Medium", "Medium-Dark", "Dark"])
    }

    @Test func noToneChangesNothing() {
        #expect(EmojiSkinTone.none.applied(to: "\u{1F44B}") == "\u{1F44B}")
        #expect(EmojiSkinTone.allCases.map(\.rawValue) == ["none", "light", "mediumLight", "medium", "mediumDark", "dark"])
    }

    @Test func aTonedEmojiIsCountedAsTheSameEmoji() {
        let wave = EmojiResult(character: "\u{1F44B}", name: "waving hand")
        let toned = wave.toned(.medium)
        #expect(toned.character == "\u{1F44B}\u{1F3FD}")
        #expect(toned.id == wave.id)
        #expect(EmojiResult(character: "\u{1F600}", name: "grinning face").toned(.medium).untoned == nil)
    }
}
