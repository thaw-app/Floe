//
//  SpokenTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Testing

/// What VoiceOver would be told while body runs. Nothing may wait inside it, or another test's words are heard too.
@MainActor
func heard(_ body: () -> Void) -> [String] {
    var said: [String] = []
    let post = Spoken.post
    Spoken.post = { text, _ in said.append(text) }
    defer { Spoken.post = post }
    body()
    return said
}

@MainActor
struct SpokenTests {
    @Test func aRowWithNothingToReadIsNotSaid() {
        #expect(heard { Spoken.row(nil, "  ") } == [])
        #expect(heard { Spoken.row("Safari", "Application") } == ["Safari, Application"])
    }

    @Test func aToastIsSaidWhenItIsNewsAndItsProgressOnce() {
        func toast(_ id: Int, _ style: String, _ title: String) -> ToastState {
            ToastState(id: id, style: style, title: title, message: nil)
        }
        let done = toast(1, "success", "Done")
        #expect(done.isSaid(after: nil))
        #expect(!done.isSaid(after: done), "sent again with the same words")
        #expect(done.isSaid(after: toast(2, "success", "Done")), "another toast")
        #expect(toast(1, "success", "Saved").isSaid(after: done))
        #expect(!toast(1, "animated", "20%").isSaid(after: toast(1, "animated", "10%")))
        #expect(done.isSaid(after: toast(1, "animated", "10%")))
        #expect(toast(1, "animated", "10%").isSaid(after: done))
        #expect(toast(1, "animated", "Loading").isSaid(after: toast(1, "animated", "")), "its first words")
        #expect(done.isSaid(after: toast(1, "animated", "Done")), "progress that ended, in the words it had")
        #expect(!toast(1, "animated", "").isSaid(after: toast(1, "animated", "")), "still no words")
        #expect(toast(1, "animated", "Loading").isSaid(after: toast(1, "animated", "   ")), "spaces are no words")
        #expect(!toast(1, "animated", "   ").isSaid(after: nil), "a toast that opens with spaces alone has nothing to say")
        #expect(!toast(1, "success", " ").isSaid(after: done))
        #expect(!ToastState(id: 1, style: "success", title: " ", message: " ").isSaid(after: nil), "the colon between them is no word")
    }

    @Test(arguments: [
        (["Safari", "Application"], "Safari, Application"),
        (["Safari", nil], "Safari"),
        (["  Notes ", "", "  "], "Notes"),
        ([nil, nil], ""),
    ] as [([String?], String)])
    func theMissingAndEmptyPartsOfARowAreNotRead(parts: [String?], said: String) {
        #expect(Spoken.text(parts) == said)
    }
}
