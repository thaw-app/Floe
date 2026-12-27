//
//  DiskReadsTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Dispatch
@testable import Floe
import Testing

struct DiskQuestionsTests {
    @Test func anAnswerThatDoesNotComeIsWaitedForUntilTheDeadlineAndNotAskedForTwice() async {
        let questions = DiskQuestions()
        let subject = "floe-tests-stuck"
        let disk = DispatchSemaphore(value: 0)
        let asked = CallLog()
        let ask: @Sendable () -> Int = {
            asked.note("asked")
            disk.wait()
            return 1
        }
        #expect(await questions.answer(about: subject, until: .now + .milliseconds(20), ask) == nil)
        #expect(await questions.answer(about: subject, until: .now + .milliseconds(20), ask) == nil)
        #expect(asked.all == ["asked"], "the second waited its turn")
        let left = Task { await questions.answer(about: subject, ask) }
        left.cancel()
        #expect(await left.value == nil)
        #expect(await questions.waiting(for: subject) == 0, "nobody is left behind")
        #expect(await questions.answer(about: "floe-tests-other", until: .now + .seconds(60)) { 2 } == 2)

        let last = Task { await questions.answer(about: subject, ask) }
        disk.signal()
        disk.signal()
        #expect(await last.value == 1)
        #expect(await questions.waiting(for: subject) == nil)
    }
}
