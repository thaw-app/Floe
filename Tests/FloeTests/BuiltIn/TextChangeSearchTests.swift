//
//  TextChangeSearchTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

@MainActor
struct TextChangeSearchTests {
    private let long = String(repeating: "tide ", count: 5000)

    private func pinned(_ query: String, clipboard: String? = nil, quicklinks: [Quicklink] = []) -> [RootItem] {
        var context = SearchContext(query: query)
        context.quicklinks = quicklinks
        let search = TextChangeSearch(clipboard: { clipboard })
        search.start(context) { /* a short text is there at once */ }
        search.answer(into: &context)
        return TextChangeSearchProvider().contribution(for: context).pinned.map(\.item)
    }

    @Test func aTypedTextIsChangedAndABareWordWorksOnTheClipboard() {
        #expect(pinned("base64 hello").map(\.title) == ["aGVsbG8="])
        #expect(pinned("Base64 hello").first?.kind == "Base64")
        #expect(pinned("uppercase", clipboard: "from the clipboard").map(\.title) == ["FROM THE CLIPBOARD"])
        #expect(pinned("uppercase", clipboard: nil).isEmpty)
        #expect(pinned("uppercased text").isEmpty, "a longer word is not the keyword")
        #expect(pinned("tide").isEmpty)
        #expect(pinned("snakecase Hello World").map(\.title) == ["hello_world"])
        #expect(pinned("unixtime 2023-11-14T22:13:20Z").map(\.title) == ["1700000000"])
    }

    @Test(arguments: TextChange.allCases)
    func everyChangeAnswersToItsWord(change: TextChange) throws {
        let text = switch change {
        case .unbase64: "aGVsbG8="
        case .formatjson, .minifyjson: "[1]"
        case .unixtime, .unixms: "0"
        default: "Hello World"
        }
        let item = try #require(pinned(change.rawValue, clipboard: text).first)
        #expect(item.kind == change.kind)
    }

    @Test func aQuicklinkWithTheSameKeywordKeepsIt() {
        let link = Quicklink(name: "Slugs", keyword: "slug", url: "https://example.com/{query}")
        #expect(pinned("slug hello world", quicklinks: [link]).isEmpty)
    }

    @Test func aLongTextArrivesLaterAndIsAskedForOnce() async {
        var changes = 0
        let search = TextChangeSearch(clipboard: { [long] in long })
        var context = SearchContext(query: "uppercase")
        search.start(context) { changes += 1 }
        #expect(search.showsProgress)
        search.answer(into: &context)
        #expect(context.changedText == nil)

        await search.settled()
        #expect(!search.showsProgress)
        search.answer(into: &context)
        #expect(context.changedText?.text == long.uppercased())
        #expect(changes == 1)

        search.start(context) { changes += 1 }
        #expect(!search.showsProgress, "the same text again keeps its row")
        search.answer(into: &context)
        #expect(context.changedText != nil)
        #expect(changes == 1)
    }

    @Test func theTitleOfALongTextStartsAtItsFirstWord() {
        #expect(pinned("uppercase", clipboard: String(repeating: " ", count: 1000) + "hello").map(\.title) == ["HELLO"])
    }

    @Test func aLongTextTypedPastIsDropped() async {
        var changes = 0
        let (gate, open) = AsyncStream.makeStream(of: Void.self)
        let search = TextChangeSearch(clipboard: { [long] in long }, change: { change, text in
            // Held until the query has moved on. The wait is a task of its own, as a cancelled one would not wait.
            await Task.detached { for await _ in gate { break } }.value
            return change.row(for: text)
        })
        search.start(SearchContext(query: "uppercase")) { changes += 1 }
        let first = search.task
        var context = SearchContext(query: "lowercase tide")
        search.start(context) { changes += 1 }
        open.yield()
        await first?.value
        search.answer(into: &context)
        #expect(context.changedText?.text == "tide")
        #expect(!search.showsProgress)

        search.start(SearchContext(query: "")) { changes += 1 }
        search.answer(into: &context)
        #expect(context.changedText == nil)
        #expect(changes == 0)
    }
}
