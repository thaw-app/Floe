//
//  CalculatorHistoryTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

final class CalculatorHistoryTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-calculations-\(UUID().uuidString)")
    private let clock = Clock()

    /// A day the tests move forward, as the store reads it.
    private final nonisolated class Clock: @unchecked Sendable {
        nonisolated(unsafe) var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private var file: URL {
        folder.appendingPathComponent("Calculations.json")
    }

    private var history: CalculatorHistory {
        CalculatorHistory(file: file, now: { [clock] in clock.now })
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func aCalculationIsKeptNewestFirstAndOnlyOnce() {
        #expect(history.all.isEmpty)
        history.add("2 + 2", result: "4")
        history.add("5 km to miles", result: "≈ 3.1068559612 miles")
        history.add("2 + 2", result: "4")
        history.add("", result: "4")
        history.add("2 +", result: "")
        #expect(history.all.map(\.expression) == ["2 + 2", "5 km to miles"])
        #expect(history.all.first?.date == clock.now)
    }

    @Test func aCalculationAMonthOldIsLeftOut() {
        history.add("2 + 2", result: "4")
        clock.now += 20 * 86400
        history.add("3 + 3", result: "6")
        clock.now += 15 * 86400
        #expect(history.all.map(\.expression) == ["3 + 3"])
        history.add("4 + 4", result: "8")
        #expect(JSONFile.read([PastCalculation].self, from: file)?.count == 2, "the next write drops it from the file too")
    }

    @Test func noMoreThanTheLimitAreKept() {
        for number in 0 ... CalculatorHistory.limit {
            history.add("\(number) + 1", result: "\(number + 1)")
        }
        #expect(history.all.count == CalculatorHistory.limit)
        #expect(history.all.last?.expression == "1 + 1")
    }

    @Test func oneIsRemovedAndAllAreForgotten() throws {
        history.add("2 + 2", result: "4")
        history.add("3 + 3", result: "6")
        let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
        history.remove(try #require(history.all.first).id)
        #expect(history.all.map(\.expression) == ["2 + 2"])
        history.forget()
        #expect(history.all.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func theKeywordAndASpaceListThemAndTextNarrowsThem() {
        let past = [
            PastCalculation(expression: "5 km to miles", result: "≈ 3.1068559612 miles", date: clock.now),
            PastCalculation(expression: "2 + 2", result: "4", date: clock.now),
        ]
        var scope = CalculatorHistoryScope()
        scope.calculations = { past }
        #expect(scope.text(in: SearchContext(query: "calc")) == nil, "the word alone still finds the Calculator app")
        #expect(scope.text(in: SearchContext(query: "calc ")) == "")
        #expect(scope.text(in: SearchContext(query: "Calc km")) == "km")
        #expect(scope.text(in: SearchContext(query: "calculator")) == nil)
        let context = SearchContext(query: "calc ")
        #expect(scope.results(for: "", context: context).map(\.id) == past.map { "answer:calculation:" + $0.id.uuidString })
        #expect(scope.results(for: "miles km", context: context).map(\.title) == ["5 km to miles ≈ 3.1068559612 miles"])
        #expect(scope.results(for: "4", context: context).map(\.title) == ["2 + 2 = 4"])
        #expect(scope.results(for: "yards", context: context).isEmpty)
        #expect(RootSearch.standardScopes { [] }.contains { $0.keyword == CalculatorHistoryScope.word })
    }
}
