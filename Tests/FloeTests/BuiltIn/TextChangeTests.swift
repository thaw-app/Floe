//
//  TextChangeTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

struct TextChangeTests {
    @Test func aTextIsChangedAndWhatCannotBeReadGivesNothing() {
        #expect(TextChange.base64.applied(to: "hello") == "aGVsbG8=")
        #expect(TextChange.unbase64.applied(to: "aGVsbG8=\n") == "hello")
        #expect(TextChange.unbase64.row(for: "not base64!") == nil)
        #expect(TextChange.urlencode.applied(to: "a b&c/d") == "a%20b%26c%2Fd")
        #expect(TextChange.urldecode.applied(to: "a%20b%26c") == "a b&c")
        #expect(TextChange.uppercase.applied(to: "Floe") == "FLOE")
        #expect(TextChange.lowercase.applied(to: "Floe") == "floe")
        #expect(TextChange.titlecase.applied(to: "the tide rises") == "The Tide Rises")
        #expect(TextChange.sha256.applied(to: "abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(TextChange.base64.row(for: "") == nil)
    }

    // MARK: Names

    @Test(arguments: [
        ("hello world", "helloWorld", "HelloWorld", "hello_world", "hello-world", "HELLO_WORLD"),
        ("parseHTTPResponse", "parseHttpResponse", "ParseHttpResponse", "parse_http_response", "parse-http-response", "PARSE_HTTP_RESPONSE"),
        ("  MAX_retry-count (ms)", "maxRetryCountMs", "MaxRetryCountMs", "max_retry_count_ms", "max-retry-count-ms", "MAX_RETRY_COUNT_MS"),
        ("mp3Player 2D utf8String", "mp3Player2dUtf8String", "Mp3Player2dUtf8String", "mp3_player_2d_utf8_string", "mp3-player-2d-utf8-string", "MP3_PLAYER_2D_UTF8_STRING"),
        ("don't stop", "dontStop", "DontStop", "dont_stop", "dont-stop", "DONT_STOP"),
        ("große ßtraße", "großeSstraße", "GroßeSstraße", "große_ßtraße", "große-ßtraße", "GROSSE_SSTRASSE"),
        ("café\u{301} été", "cafe\u{301}\u{301}Été", "Cafe\u{301}\u{301}Été", "cafe\u{301}\u{301}_été", "cafe\u{301}\u{301}-été", "CAFE\u{301}\u{301}_ÉTÉ"),
        ("ılık su", "ılıkSu", "IlıkSu", "ılık_su", "ılık-su", "ILIK_SU"),
        ("привет мир", "приветМир", "ПриветМир", "привет_мир", "привет-мир", "ПРИВЕТ_МИР"),
        ("你好 世界", "你好世界", "你好世界", "你好_世界", "你好-世界", "你好_世界"),
        ("हिन्दी भाषा", "हिन्दीभाषा", "हिन्दीभाषा", "हिन्दी_भाषा", "हिन्दी-भाषा", "हिन्दी_भाषा"),
        ("tide 🌊 1️⃣ rises", "tideRises", "TideRises", "tide_rises", "tide-rises", "TIDE_RISES"),
        ("first name\nlast name", "firstName\nlastName", "FirstName\nLastName", "first_name\nlast_name", "first-name\nlast-name", "FIRST_NAME\nLAST_NAME"),
    ])
    func wordsBecomeOneName(text: String, camel: String, pascal: String, snake: String, kebab: String, constant: String) {
        #expect(TextChange.camelcase.applied(to: text) == camel)
        #expect(TextChange.pascalcase.applied(to: text) == pascal)
        #expect(TextChange.snakecase.applied(to: text) == snake)
        #expect(TextChange.kebabcase.applied(to: text) == kebab)
        #expect(TextChange.constantcase.applied(to: text) == constant)
    }

    @Test func aTextWithNoWordsHasNoName() {
        #expect(TextChange.camelcase.row(for: "🌊 --- \n") == nil)
        #expect(TextChange.slug.row(for: "?!") == nil)
    }

    @Test(arguments: [
        ("The New iPhone: What’s Inside?", "the-new-iphone-whats-inside"),
        ("  Crème brûlée -- à la carte  ", "creme-brulee-a-la-carte"),
        ("Cafe\u{301} Straße Øre Łódź", "cafe-strasse-ore-lodz"),
        ("İstanbul ılık", "istanbul-ilik"),
        ("Новый йогурт", "новый-йогурт"),
        ("東京 ガイド 2026", "東京-ガイド-2026"),
        ("Surf 🌊 report", "surf-report"),
    ])
    func aSlugHasNoAccentsAndKeepsOtherScripts(text: String, slug: String) {
        #expect(TextChange.slug.applied(to: text) == slug)
    }

    // MARK: Lines and accents

    @Test(arguments: [
        ("file 10\nFile 2\nfile 1", "file 1\nFile 2\nfile 10"),
        ("b\na\n", "a\nb\n"),
        ("b\r\na", "a\r\nb"),
        ("zebra\nécole\neau", "eau\nécole\nzebra"),
        ("one", "one"),
    ])
    func linesAreSorted(text: String, sorted: String) {
        #expect(TextChange.sortlines.applied(to: text) == sorted)
    }

    @Test(arguments: [
        ("b\na\nb\na\n", "b\na\n"),
        ("Tide\ntide", "Tide\ntide"),
        ("é\ne\u{301}", "é"),
        ("a\r\na\r\nb", "a\r\nb"),
    ])
    func aLineThatRepeatsStaysOnce(text: String, unique: String) {
        #expect(TextChange.uniquelines.applied(to: text) == unique)
    }

    @Test(arguments: [
        ("  one\ntwo  \n\n three\n", "one two three"),
        ("今日は\n晴れです", "今日は晴れです"),
        ("안녕\n세계", "안녕 세계"),
        ("使用\nSwift", "使用 Swift"),
    ])
    func linesAreJoined(text: String, joined: String) {
        #expect(TextChange.joinlines.applied(to: text) == joined)
    }

    @Test(arguments: [
        ("Crème brûlée, Ångström", "Creme brulee, Angstrom"),
        ("cafe\u{301} Việt", "cafe Viet"),
        ("Straße İzmir ılık Øre", "Straße Izmir ılık Øre"),
        ("й ё ガ ά हिन्दी 한국어 👍🏽 👩‍👩‍👧 1️⃣", "й ё ガ ά हिन्दी 한국어 👍🏽 👩‍👩‍👧 1️⃣"),
    ])
    func onlyLatinLettersLoseTheirAccents(text: String, plain: String) throws {
        let changed = try #require(TextChange.removeaccents.applied(to: text))
        #expect(Array(changed.unicodeScalars) == Array(plain.unicodeScalars))
    }

    // MARK: Text from a PDF

    @Test(arguments: [
        ("The tide rises\nand falls twice\na day.", "The tide rises and falls twice a day."),
        ("A long expla-\nnation of the inter\u{AD}\nesting tide", "A long explanation of the interesting tide"),
        ("A well-known fact is well-\nknown, and state-of-the-\nart too", "A well-known fact is well-known, and state-of-the-art too"),
        ("The Anglo-\nSaxon and COVID-\n19", "The Anglo-Saxon and COVID-19"),
        ("Odd \u{A0}\u{2003} spaces\t here,\u{200B} soft\u{AD}ened", "Odd spaces here, softened"),
        ("First paragraph\nends here.\n\n \nSecond one\nends here.", "First paragraph ends here.\n\nSecond one ends here."),
        ("Bring these:\n• apples from\nthe market\n• pears", "Bring these:\n• apples from the market\n• pears"),
        ("Steps\n1. Open the lid and look\ninside\n2. Close it", "Steps\n1. Open the lid and look inside\n2. Close it"),
        ("It was shipped in the version of July\n12. Then it was withdrawn from the shops", "It was shipped in the version of July 12. Then it was withdrawn from the shops"),
        ("The sea was calm that morning and nobody\nspoke.\nThen the wind came up from the south and\nthe boats left.", "The sea was calm that morning and nobody spoke.\nThen the wind came up from the south and the boats left."),
        ("The sea was calm that morning. Nobody spoke.\nThen the wind came up from the south.", "The sea was calm that morning. Nobody spoke. Then the wind came up from the south."),
        ("Introduction\nThe tide is the rise and fall of the sea\nlevel", "Introduction\nThe tide is the rise and fall of the sea level"),
        ("潮の満ち引きは月の\n引力による", "潮の満ち引きは月の引力による"),
        ("می\u{200C}خواهم 👩‍👩‍👧\nhere", "می\u{200C}خواهم 👩‍👩‍👧 here"),
    ])
    func textFromAPDFIsMended(text: String, cleaned: String) throws {
        let changed = try #require(TextChange.cleanpdf.applied(to: text))
        #expect(Array(changed.unicodeScalars) == Array(cleaned.unicodeScalars))
    }

    // MARK: The row

    @Test func aLongTextIsCopiedWholeAndItsTitleIsCutShort() throws {
        let text = String(repeating: "tide ", count: 50000)
        let row = try #require(TextChange.uppercase.row(for: text))
        #expect(row.text.count == text.count)
        #expect(row.title.count <= 1000)
        #expect(TextChange.uppercase.row(for: String(repeating: "a", count: TextChange.longest + 1)) == nil)
    }

    @Test func textThatIsNotJSONGetsARowThatSaysWhere() throws {
        let row = try #require(TextChange.formatjson.row(for: "{\n  \"a\": 1,\n}"))
        #expect(row.title == "This is not valid JSON")
        #expect(row.subtitle == "Check line 3, column 1.")
        #expect(row.text.isEmpty)
        #expect(TextChange.minifyjson.row(for: "[1, 2")?.subtitle == "The text ends too early. A bracket or a quote may be missing.")
        #expect(TextChange.formatjson.row(for: " \n") == nil)
        #expect(TextChange.formatjson.row(for: "[1]")?.text == "[\n  1\n]")
    }
}
