//
//  CalculatorSearchTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Synchronization
import Testing

/// An evaluation that answers each query with itself, and holds the first one until the test lets it go.
private final nonisolated class HeldCalculator: Sendable {
    let asked = Mutex<[String]>([])
    let began: AsyncStream<Void>
    private let beginning: AsyncStream<Void>.Continuation
    private let released: AsyncStream<Void>
    private let release: AsyncStream<Void>.Continuation

    init() {
        (began, beginning) = AsyncStream.makeStream(of: Void.self)
        (released, release) = AsyncStream.makeStream(of: Void.self)
    }

    /// Held by suspending, not on a semaphore: a waiting thread would be one of the few the tests share.
    func evaluate(_ query: String) async -> CalculationPreview? {
        let isFirst = asked.withLock {
            $0.append(query)
            return $0.count == 1
        }
        if isFirst {
            beginning.yield()
            var released = released.makeAsyncIterator()
            await released.next()
        }
        return query.hasPrefix("1") ? CalculationPreview(result: "= \(query)") : nil
    }

    func letGo() {
        release.yield()
    }
}

@MainActor struct CalculatorSearchTests {
    @Test func onlyTheQueryTypedLastWaitsForTheOneBeingWorkedOut() async {
        let held = HeldCalculator()
        let search = CalculatorSearch { await held.evaluate($0) }
        var changes = 0
        search.search(SearchContext(query: "1")) { changes += 1 }
        var began = held.began.makeAsyncIterator()
        await began.next()
        search.search(SearchContext(query: "12")) { changes += 1 }
        search.search(SearchContext(query: "123")) { changes += 1 }
        #expect(search.row == nil, "no answer yet")
        held.letGo()
        await search.settled()
        #expect(held.asked.withLock { $0 } == ["1", "123"], "the query typed past is never asked")
        #expect(search.row?.expression == "123")
        #expect(search.row?.preview.result == "= 123")
        #expect(changes == 1, "the answer for a query typed past is not shown")
    }

    @Test func aQueryWithNoAnswerAfterOneWithNoAnswerChangesNothing() async {
        let search = CalculatorSearch { $0.hasPrefix("1") ? CalculationPreview(result: "= \($0)") : nil }
        var changes = 0
        search.search(SearchContext(query: "saf")) { changes += 1 }
        await search.settled()
        search.search(SearchContext(query: "safa")) { changes += 1 }
        await search.settled()
        #expect(changes == 0, "no row before and none now: nothing to draw again")
        search.search(SearchContext(query: "1+1")) { changes += 1 }
        await search.settled()
        #expect(changes == 1, "a row that appears is shown")
        search.search(SearchContext(query: "1+12")) { changes += 1 }
        await search.settled()
        #expect(changes == 2, "a row that changes is shown")
        search.search(SearchContext(query: "safari")) { changes += 1 }
        await search.settled()
        #expect(changes == 3, "a row that goes away is taken off")
    }

    @Test func theRowStaysWhileTheNextQueryIsWorkedOutAndGoesWhenItHasNoAnswer() async {
        let search = CalculatorSearch { $0.hasPrefix("1") ? CalculationPreview(result: "= \($0)") : nil }
        search.search(SearchContext(query: "1+1")) {}
        await search.settled()
        #expect(search.row?.expression == "1+1")
        search.search(SearchContext(query: "1+1 apples")) {}
        #expect(search.row?.expression == "1+1", "the row before it, until the answer comes")
        await search.settled()
        #expect(search.row?.expression == "1+1 apples")
        search.search(SearchContext(query: "safari")) {}
        await search.settled()
        #expect(search.row == nil)
        search.search(SearchContext(query: "")) {}
        #expect(search.row == nil)
    }

    @Test func theLauncherShowsTheAnswerWhenItArrives() async {
        let model = LauncherModel(settings: AppSettings(defaults: MemoryDefaults()), snapshot: CatalogSnapshot(apps: [], commands: []), scopes: [], sources: [])
        model.query = "6*7"
        await model.calculatorSearch.settled()
        #expect(model.results.first?.id == "calculator")
        #expect(model.results.first?.item.title.contains("42") == true)
        #expect(model.selection == 0)
    }
}
