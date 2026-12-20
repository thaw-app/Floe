//
//  CalculatorDatesTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Synchronization
import Testing

/// Every question is asked at noon on Saturday 19 December 2026.
struct CalculatorDatesTests {
    private let calculator: Calculator = {
        let noon = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 12)) ?? Date()
        return Calculator(now: { noon }, locale: Locale(identifier: "en_US"))
    }()

    @Test(arguments: [
        ("days until 25 Dec", "6 days"), ("days until december", "347 days"), ("days since march", "293 days"), ("weeks until 25 dec", "6 days"),
        ("weeks until 20 jan", "4 weeks 4 days"), ("workdays until 25 dec", "5 days"), ("days left in this month", "12 days"),
        ("workdays left in this month", "9 days"), ("days left in the year", "12 days"), ("days left in the week", "1 day"),
        ("how many days until friday", "6 days"), ("days until 29 feb", "437 days"), ("days until today", "0 days"),
        ("workdays until 2126-12-19", "26089 days"), ("1 march 2099 to 29 feb", "1825 days"),
    ])
    func daysAreCountedToAndFromADay(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: [
        ("35 days ago", "Saturday, 14 November 2026"), ("in 2 weeks", "Saturday, 2 January 2027"), ("3 days from now", "Tuesday, 22 December 2026"),
        ("3 days before 25 dec", "Tuesday, 22 December 2026"), ("2 weeks after 2026-12-25", "Friday, 8 January 2027"),
        ("1 month ago", "Thursday, 19 November 2026"), ("August 5 + 5", "Tuesday, 10 August 2027"), ("today + 2 weeks", "Saturday, 2 January 2027"),
        ("25 dec - 10", "Tuesday, 15 December 2026"), ("2026-12-25 - 5 days", "Sunday, 20 December 2026"), ("1 year after tomorrow", "Monday, 20 December 2027"),
    ])
    func aDayIsMovedByALengthOfTime(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: [
        ("monday in 3 weeks", "Monday, 4 January 2027"), ("sat in 1 week", "Saturday, 26 December 2026"), ("next friday", "Friday, 25 December 2026"),
        ("last friday", "Friday, 18 December 2026"), ("week 44 2026", "Monday, 26 October 2026"), ("week 53 2026", "Monday, 28 December 2026"), ("week 1", "Monday, 29 December 2025"),
    ])
    func aWeekdayOrANumberedWeekIsADay(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: [
        ("today - 2026-11-04", "45 days"), ("2026-12-25 - today", "6 days"), ("25 dec to 3 jan", "9 days"), ("days between 1 mar and 1 jan", "306 days"),
        ("from yesterday to tomorrow", "2 days"), ("december 25th, 2026 until 1st of january 2027", "7 days"),
        ("10pm to 2am", "4 hours"), ("9:00 to 17:30", "8 hours 30 minutes"), ("from 9am to 5:15pm", "8 hours 15 minutes"), ("5pm - 6pm", "1 hour"),
    ])
    func twoDaysOrTwoTimesOfDayAreSetApart(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: [
        ("today - tomorrow", "-1 days"), ("today − 2026-12-25", "-6 days"), ("tomorrow - today", "1 day"), ("today - today", "0 days"), ("25 dec - 24 dec", "1 day"), ("3 jan - 25 dec", "9 days"),
        ("today to yesterday", "1 day"), ("days between tomorrow and today", "1 day"),
    ])
    func aMinusSignTakesTheSecondDayFromTheFirstAndTheOtherWordsCountTheDaysBetween(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: ["10 to 2", "next level", "in 3 words", "week", "week 60", "week 53 2027", "3 days", "1 day ago today", "3 days before", "days until nothing", "30 feb 2027 + 1", "monday in 3 months", "monday in 2000000000000000000 weeks", "in 99999999 days"])
    func whatNamesNoDayAnswersNothing(typed: String) {
        #expect(calculator.evaluatePreview(typed) == nil)
    }

    @Test func theSameQuestionOnTheNextDayIsWorkedOutAgain() {
        let clock = Mutex(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 12)) ?? Date())
        let calculator = Calculator(now: { clock.withLock { $0 } }, locale: Locale(identifier: "en_US"))
        #expect(calculator.evaluatePreview("days until 25 dec")?.result == "6 days")
        clock.withLock { $0 += 86400 }
        #expect(calculator.evaluatePreview("days until 25 dec")?.result == "5 days")
    }

    @Test(arguments: [("5 - 3", "2"), ("5 km to miles", "≈ 3.1068559612 miles"), ("today + 3 days", "Tuesday, 22 December 2026")])
    func aSumThatLooksLikeADateQuestionIsStillASum(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }
}
