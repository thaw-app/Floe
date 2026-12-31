//
//  QuicklinkURLTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

struct QuicklinkURLTests {
    private func link(_ template: String, _ query: String) -> String? {
        url(for: Quicklink(name: "Link", keyword: "l", url: template), query: query)?.absoluteString
    }

    @Test func textInTheQueryIsOneValueAndCannotAddAField() {
        #expect(link("mailto:me@example.com?subject={query}", "hi&cc=x@y.z&bcc=w@y.z") == "mailto:me@example.com?subject=hi%26cc%3Dx%40y.z%26bcc%3Dw%40y.z")
        #expect(link("https://www.google.com/search?q={query}", "a+b c#d?e=f") == "https://www.google.com/search?q=a%2Bb%20c%23d%3Fe%3Df")
        #expect(link("https://example.com/#{query}", "a&b/c") == "https://example.com/#a%26b%2Fc")
    }

    @Test func textInThePathKeepsItsSlashesAndNothingElseThatEndsThePath() {
        #expect(link("https://github.com/{query}", "apple/swift") == "https://github.com/apple/swift")
        #expect(link("https://time.is/{query}", "New York?x=1#y") == "https://time.is/New%20York%3Fx%3D1%23y")
        #expect(link("https://{query}.example.com/", "evil.com@") == "https://evil.com%40.example.com/", "the text cannot name another host")
        #expect(link("https://{query}.example.com/", "evil.com/") == "https://evil.com%2F.example.com/", "nor end the host with a slash of its own")
        #expect(link("https://{query}", "evil.com/x") == "https://evil.com%2Fx", "a host the whole text makes up keeps no slash either")
        #expect(link("https://example.com/{query}?q={query}", "a/b") == "https://example.com/a/b?q=a%2Fb", "each place is encoded for where it is")
    }

    @Test func theSelectionAndTheClipboardAreFilledAsTheQueryIs() {
        let template = Quicklink(name: "Link", keyword: "l", url: "https://example.com/{selection}?q={query}&c={clipboard}")
        let filled = url(for: template, query: "a b", fills: QuicklinkFills(selection: "x/y", clipboard: "1&2"))
        #expect(filled?.absoluteString == "https://example.com/x/y?q=a%20b&c=1%262")
        #expect(template.fillsOnOpening)
        #expect(!Quicklink(name: "Link", keyword: "l", url: "https://example.com/?q={query}").fillsOnOpening)
    }

    @Test func modifiersChangeWhatIsTypedAndTheLinkIsStillASearch() {
        let shout = Quicklink(name: "Ticket", keyword: "t", url: "https://t.example/{query | trim | uppercase}")
        #expect(shout.takesQuery)
        #expect(url(for: shout, query: " ab-1 ")?.absoluteString == "https://t.example/AB-1")
        #expect(!Quicklink(name: "Other", keyword: "o", url: "https://t.example/{queryish}").takesQuery)
        #expect(link("https://t.example/{query | shout}", "a") == URL(string: "https://t.example/{query | shout}")?.absoluteString, "left as it is written")
    }

    @Test func aChangedValueStillCannotAddAFieldOrNameAHost() {
        #expect(link("https://s.example/?q={query | json-stringify}", "a&b=c") == "https://s.example/?q=%22a%26b%3Dc%22")
        #expect(link("https://{query | lowercase}.example.com/", "EVIL.com/") == "https://evil.com%2F.example.com/")
    }

    @Test func rawKeepsTheTextAndPercentEncodeEncodesItOnce() {
        #expect(link("https://s.example/?{query | raw}", "a=1&b=2") == "https://s.example/?a=1&b=2")
        #expect(link("https://s.example/?q={query | percent-encode}", "a b&c") == "https://s.example/?q=a%20b%26c")
        #expect(link("https://s.example/{query | raw}/{query}", "a?b/c") == "https://s.example/a?b/c/a%3Fb%2Fc", "raw text that starts the query is seen by what follows")
    }

    @Test func datesSnippetsAndEarlierCopiesAreEncodedAsTheRest() {
        let lookups = PlaceholderLookups(earlierCopy: { "copy \($0)" }, snippet: { $0 == "Thanks" ? "Thanks & bye {clipboard}{selection}" : nil })
        let day = Quicklink(name: "Day", keyword: "d", url: "https://d.example/{date format=\"yyyy/MM\"}?on={date format=\"yyyy/MM\"}")
        #expect(url(for: day, query: "", now: Date(timeIntervalSince1970: 1_655_300_679))?.absoluteString == "https://d.example/2022/06?on=2022%2F06")
        #expect(!day.fillsOnOpening)
        let mail = Quicklink(name: "Mail", keyword: "m", url: "mailto:a@b.c?subject={clipboard offset=2}&body={snippet name=\"Thanks\"}")
        #expect(mail.fillsClipboard && !mail.fillsSelection)
        #expect(url(for: mail, query: "", fills: QuicklinkFills(selection: "no", clipboard: "you"), lookups: lookups)?.absoluteString
            == "mailto:a@b.c?subject=copy%202&body=Thanks%20%26%20bye%20you%7Bselection%7D")
    }

    @Test func aPlaceholderWithAnAttributeItDoesNotTakeReadsNothingAndStaysAsWritten() {
        let odd = Quicklink(name: "Odd", keyword: "o", url: "https://o.example/?s={selection offset=1}&q={query offset=1}&c={clipboard format=x}&n={snippet}")
        #expect(!odd.takesQuery, "no search: what is typed after its keyword would go nowhere")
        #expect(!odd.fillsSelection && !odd.fillsClipboard && !odd.fillsOnOpening)
        let filled = url(for: odd, query: "typed", fills: QuicklinkFills(selection: "selected", clipboard: "copied"))
        #expect(filled?.absoluteString == URL(string: odd.url)?.absoluteString)
        let both = Quicklink(name: "Both", keyword: "b", url: "https://o.example/{selection offset=1}/{selection | trim}?q={query offset=1}{query | trim}")
        #expect(both.fillsSelection && both.takesQuery, "one written right beside it still counts")
        let quoted = Quicklink(name: "Quoted", keyword: "q", url: "https://o.example/{snippet name=\"{query}\"}")
        #expect(!quoted.takesQuery && quoted.fillsClipboard, "a snippet's name in quotes is no placeholder of its own")
        #expect(Quicklink(name: "Beside", keyword: "s", url: quoted.url + "?q={query}").takesQuery)
        let earlier = Quicklink(name: "Earlier", keyword: "e", url: "https://o.example/{clipboard offset=2}")
        #expect(earlier.fillsClipboard && Quicklink(name: "Named", keyword: "n", url: "https://o.example/{snippet name=\"Bye\"}").fillsClipboard)
    }

    @Test func aDuplicateIsANewLinkWithNoKeywordThatIsNoFallback() {
        let link = Quicklink(name: "Search GitHub", keyword: "gh", url: "https://github.com/search?q={query}", isFallback: true, symbol: "magnifyingglass")
        let copy = link.duplicate()
        #expect(copy.id != link.id)
        #expect(copy.name == "Search GitHub copy")
        #expect(copy.url == link.url && copy.symbol == link.symbol && copy.openWith == link.openWith)
        #expect(copy.keyword.isEmpty, "two links cannot share a keyword")
        #expect(!copy.isFallback)
    }

    @Test func aLinkWithoutThePlaceholderOpensAsItIs() {
        #expect(link("https://example.com/?a=1&b=2", "ignored") == "https://example.com/?a=1&b=2")
    }
}
