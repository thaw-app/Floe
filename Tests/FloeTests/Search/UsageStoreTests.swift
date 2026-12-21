//
//  UsageStoreTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

struct UsageStoreSaveTests {
    private let scratch: ScratchDefaults

    init() throws {
        scratch = ScratchDefaults()
    }

    /// Holds the work items the store hands its timer, so a test can run them by hand.
    private final class Timer {
        var waiting: [DispatchWorkItem] = []

        func schedule(delay _: TimeInterval, work: DispatchWorkItem) {
            waiting.append(work)
        }

        func fire() {
            let due = waiting
            waiting = []
            due.forEach { $0.perform() }
        }
    }

    private func savedRecords() -> [String: UsageStore.Record] {
        scratch.defaults.data(forKey: "usage")
            .flatMap { try? JSONDecoder().decode([String: UsageStore.Record].self, from: $0) } ?? [:]
    }

    @Test func usesAreCountedAtOnceAndWrittenDownOncePerBurst() {
        let timer = Timer()
        let store = UsageStore(defaults: scratch.defaults, now: { Date(timeIntervalSince1970: 100) }, later: timer.schedule)

        store.recordUse(of: "app:safari")
        store.recordUse(of: "command:hello/planets")
        store.recordUse(of: "app:safari")

        // Counted in memory at once, so ranking sees them; nothing is written until the timer runs.
        #expect(store.frecency(of: "app:safari") > 0)
        #expect(savedRecords().isEmpty)
        #expect(timer.waiting.count == 3, "each use schedules a timer that cancels the one before it")

        timer.fire()
        let saved = savedRecords()
        #expect(saved["app:safari"]?.count == 2)
        #expect(saved["command:hello/planets"]?.count == 1)
    }

    @Test func flushWritesWhatIsWaitingWithoutItsTimer() {
        let timer = Timer()
        let store = UsageStore(defaults: scratch.defaults, now: { Date(timeIntervalSince1970: 100) }, later: timer.schedule)

        store.recordUse(of: "emoji:🔥")
        store.flush()
        #expect(savedRecords()["emoji:🔥"]?.count == 1)

        // A cancelled timer's work item does nothing once it runs.
        timer.fire()
        #expect(savedRecords()["emoji:🔥"]?.count == 1)
    }

    @Test func whatWasWrittenIsReadBackByTheNextStore() {
        let timer = Timer()
        let first = UsageStore(defaults: scratch.defaults, now: { Date(timeIntervalSince1970: 100) }, later: timer.schedule)
        first.recordUse(of: "app:safari")
        first.flush()

        let second = UsageStore(defaults: scratch.defaults, now: { Date(timeIntervalSince1970: 400) }, later: timer.schedule)
        #expect(second.frecency(of: "app:safari") > 0)
    }
}

struct UsageStorePickTests {
    private let scratch = ScratchDefaults()

    private func store(at time: TimeInterval = 100) -> UsageStore {
        UsageStore(defaults: scratch.defaults, now: { Date(timeIntervalSince1970: time) }, later: { _, _ in })
    }

    @Test func aPickIsKeptUnderTheSearchAsTypedWhateverItsCaseOrTheSpacesAroundIt() {
        let store = store()
        store.recordPick(of: "app:safari", for: " S ")
        store.recordPick(of: "app:safari", for: "s")

        #expect(store.picks(for: "s") == ["app:safari": 2])
        #expect(store.picks(for: "S  ") == ["app:safari": 2])
        #expect(store.picks(for: "sa").isEmpty, "another search has its own picks")
    }

    @Test func picksAreReadBackByAnotherStoreOnTheSameDefaults() throws {
        store().recordPick(of: "app:safari", for: "s")
        #expect(store().picks(for: "s") == ["app:safari": 1])
        // The real defaults refuse anything that is not a property list, which the ones in memory would let by.
        let stored = try #require(scratch.defaults.object(forKey: "picks"))
        #expect(PropertyListSerialization.propertyList(stored, isValidFor: .binary))
    }

    @Test func aRowPickedAFewTimesRunningTakesTheSearchOver() {
        let store = store()
        (0 ..< 5).forEach { _ in store.recordPick(of: "app:slack", for: "s") }
        #expect(store.picks(for: "s") == ["app:slack": 3])

        store.recordPick(of: "app:safari", for: "s")
        #expect(store.picks(for: "s") == ["app:slack": 2, "app:safari": 1])
        store.recordPick(of: "app:safari", for: "s")
        store.recordPick(of: "app:safari", for: "s")
        #expect(store.picks(for: "s") == ["app:safari": 3])
    }

    @Test(arguments: ["", "   ", String(repeating: "a", count: UsageStore.longestPickedSearch + 1)])
    func noPickIsKeptForNoSearchOrATextTooLongToTypeTwice(query: String) {
        let store = store()
        store.recordPick(of: "app:safari", for: query)
        #expect(store.picks(for: query).isEmpty)
        #expect(scratch.defaults.object(forKey: "picks") == nil)
    }

    @Test func forgettingTheSearchesForgetsWhatWasPickedFromThem() {
        let store = store()
        store.recordPick(of: "app:safari", for: "s")
        store.forgetQueries()
        #expect(store.picks(for: "s").isEmpty)
    }

    @Test func forgettingARowForgetsItsUsesAndItsPicksAndLeavesTheOthers() throws {
        let store = store()
        store.recordUse(of: "app:safari")
        store.recordUse(of: "app:slack")
        store.recordPick(of: "app:safari", for: "s")
        store.recordPick(of: "app:slack", for: "s")
        store.recordPick(of: "app:safari", for: "saf")

        store.forget("app:safari")
        #expect(store.frecency(of: "app:safari") == 0)
        #expect(store.frecency(of: "app:slack") > 0)
        #expect(store.picks(for: "s") == ["app:slack": 1])
        #expect(store.picks(for: "saf").isEmpty)
        #expect((scratch.defaults.object(forKey: "picks") as? [String: Any])?.keys.sorted() == ["s"], "a search with no pick left is dropped")
        // Written at once, so another store on the same defaults, as Settings is, reads it gone.
        #expect(self.store().records.keys.sorted() == ["app:slack"])
        let stored = try #require(scratch.defaults.object(forKey: "picks"))
        #expect(PropertyListSerialization.propertyList(stored, isValidFor: .binary))
    }

    @Test func forgettingARowForgetsItsUseAsATypedPathsCompletion() {
        let store = store()
        store.recordPathUse(of: "file:/Users/me/Notes")
        store.recordPathUse(of: "file:/Users/me/Plans")
        store.forget("file:/Users/me/Notes")
        #expect(store.frecency(of: "file:/Users/me/Notes", pathUses: store.pathUses) == 0)
        #expect(store.pathUses.keys.sorted() == ["file:/Users/me/Plans"])
    }

    @Test func forgettingARowThatWasNeverPickedWritesNoPicks() {
        let store = store()
        store.recordUse(of: "app:safari")
        store.forget("app:safari")
        #expect(scratch.defaults.object(forKey: "picks") == nil)
    }

    @Test func theSearchesUsedLongestAgoGiveWayPastTheLimit() {
        var time: TimeInterval = 0
        let store = UsageStore(defaults: scratch.defaults, now: { Date(timeIntervalSince1970: time) }, later: { _, _ in })
        for number in 0 ... UsageStore.pickedSearchLimit {
            time = TimeInterval(number)
            store.recordPick(of: "app:safari", for: "search \(number)")
        }
        #expect(store.picks(for: "search 0").isEmpty)
        #expect(store.picks(for: "search 1") == ["app:safari": 1])
        #expect(store.picks(for: "search \(UsageStore.pickedSearchLimit)") == ["app:safari": 1])
    }
}
