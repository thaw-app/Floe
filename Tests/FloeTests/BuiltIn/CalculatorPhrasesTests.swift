//
//  CalculatorPhrasesTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Testing

struct CalculatorPhrasesTests {
    private let calculator = Calculator(locale: Locale(identifier: "en_US"))

    @Test(arguments: [
        ("2 plus 2", "4"), ("5 times 3", "15"), ("10 divided by 4", "2.5"), ("10 minus 4", "6"), ("4 power 6", "4096"),
        ("2 to the power of 10", "1024"), ("square root of 625", "25"), ("cube root of 27", "3"), ("half of 80", "40"),
        ("square root of (9) + (16)", "19"), ("square root of (9 + 16)", "5"), ("2 plus square root of 9", "5"), ("10 minus cube root of 27", "7"),
        ("2 times sqrt(16)", "8"), ("half of 80 to nearest integer", "40"), ("half of 81 to nearest ten", "40"),
    ])
    func aSumInWordsIsReadAsItsSigns(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: ["new york times 2", "apple plus 2", "half of the team", "times 3", "5 plus"])
    func wordsThatAreNoSumStayASearch(typed: String) {
        #expect(calculator.evaluatePreview(typed) == nil)
    }

    @Test(arguments: [
        ("20% off 80", "64"), ("15% tip on 80", "92"), ("15% decrease from 813", "691.05"), ("10% increase from 200", "220"),
        ("5 as % of 20", "25%"), ("750 m as % of 3 km", "25%"), ("1/8 is what %", "12.5%"), ("5 is what percent of 20", "25%"),
    ])
    func aPercentageIsAskedForInWords(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: [
        ("round(123.456, -1)", "120"), ("round(23.456, 1)", "23.5"), ("round(round(2.344, 2), 1)", "2.3"), ("round(2.5)", "3"), ("round(round(2.345, 2))", "2"),
        ("cot(round(1.234, 1))", "≈ 0.3887795694"), ("round(1.23456, round(3.14, 0))", "1.235"),
        ("sum(1, 2, 3)", "6"), ("sec(0)", "1"), ("square root of 1e6", "1000"), ("cube root of 2.7e1", "3"), ("3.14159 to nearest hundredth", "3.14"), ("3.3 to nearest quarter", "3.25"),
        ("1234 to the nearest hundred", "1200"), ("47 to nearest tens", "50"), ("3.14159 to nearest hundredths", "3.14"), ("10 min", "10 mins"),
    ])
    func aCallFendLacksIsWrittenAsOneItHas(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    /// The places are written twice: nested twenty deep and each one rewritten, they are thirty million characters.
    @Test func placesNestedManyTimesAreLeftAsTyped() {
        let nested = (0 ..< 20).reduce("0") { places, _ in "round(1, \(places))" }
        #expect(Calculator.withPhrasesRewritten(nested).count < 1000)
    }

    @Test(arguments: [("round(100 + 10%, 2)", "110"), ("round(200 - 10%, 1)", "180"), ("sum(100 + 10%, 50)", "160"), ("sum(10, 50 * 10%)", "15"), ("sum(1e-1%, 2)", "200.1%"), ("round(1e-1%, 4)", "0.1%")])
    func aPercentageInsideACallIsOfWhatStandsBesideIt(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test func aCallWithNothingInItIsLeftAsItIs() {
        #expect(Calculator.withPhrasesRewritten("cot()") == "cot()")
        #expect(Calculator.withPhrasesRewritten("cot(1)") == "(1 / tan(1))")
    }

    @Test(arguments: [("max(1,5; 2,5)", "2.5"), ("min(1,5; 2,5; 0,5)", "0.5"), ("max(3; 5)", "5"), ("max(3, 5)", "5"), ("gcd(48; 18)", "6")])
    func aDecimalCommaInsideACallIsOneNumber(typed: String, answer: String) {
        #expect(Calculator(locale: Locale(identifier: "de_DE")).evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: [("1,5 rem in px", "24 px"), ("1.5 rem in px", "24 px"), ("0,5em to px", "8 px"), ("24 px in rem", "1.5 rem")])
    func aRemTakesADecimalCommaWhereTheRegionWritesOne(typed: String, answer: String) {
        #expect(Calculator(locale: Locale(identifier: "de_DE")).evaluatePreview(typed)?.result == answer)
    }

    @Test func aCallStillBeingTypedIsLeftAsItIs() {
        #expect(Calculator.rewritingCalls(of: "round", in: "round(1, 2") { _ in "x" } == "round(1, 2")
        #expect(Calculator.rewritingCalls(of: "round", in: "1 + round(2; 3) + round(4)") { $0.joined(separator: "|") } == "1 + 2|3 + 4")
        #expect(Calculator.arguments(in: "a, (b, c))", from: "a".startIndex)?.arguments == ["a", "(b, c)"])
    }

    @Test(arguments: [
        ("min(3, 5)", "3"), ("max(3, 5)", "5"), ("max(2 hours 30 min, 200 min)", "200 mins"), ("min(1 km, 500 m)", "500 m"),
        ("gcd(48, 18)", "6"), ("lcm(4, 6)", "12"), ("GCD(12, 18, 24) =", "6"), ("gcd(16 to base 2, 20)", "4"), ("max(0x10, 12)", "10₁₆"),
        ("gcd(100 + 100%, 50)", "50"), ("max(100 + 100%, 150)", "200"), ("min(200 - 10%, 185)", "180"),
    ])
    func theLeastTheGreatestAndWhatDividesThemAreWorkedOutHere(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: ["gcd(1.5, 3)", "max(a, b)", "max(3)", "min(3, 5) + 1", "gcd(0, 4)", "lcm(100000000, 100000001, 100000003)"])
    func aCallThatCannotBeWorkedOutAnswersNothing(typed: String) {
        #expect(calculator.evaluatePreview(typed) == nil)
    }

    @Test func aSumInsideACallSetsNoVariableForTheSumsAfterIt() {
        #expect(calculator.evaluatePreview("max(y = 5, 3)")?.result == "5")
        #expect(calculator.spans(of: "y").isEmpty)
        #expect(calculator.spans(of: "y = 5").map(\.string) == ["5"], "the preview answers and keeps nothing")
        #expect(calculator.spans(of: "y").isEmpty)
    }

    @Test(arguments: [
        ("13:24 min/mile in mph", "≈ 4.4776119403 mph"), ("5:00 min/km in km/h", "12 km/h"), ("2rem in px", "32 px"), ("32px in rem", "2 rem"),
        ("1.5 em to px", "24 px"), ("100 months in years and months", "8 years 4 months"), ("90 seconds to mixed", "1 minute 30 seconds"),
        ("145 mins to timespan", "2 hours 25 minutes"), ("70 inches in feet and inches", "5 feet 10 inches"),
        ("3661 seconds in hours and minutes and seconds", "1 hour 1 minute 1 second"), ("1.5 GiB in GiB and MiB", "1 GiB 512 MiB"),
        ("100 Months in Years AND Months", "8 years 4 months"),
    ])
    func aPaceARemAndAnAnswerInSeveralUnits(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test func moneyTakesATipAndIsNotPartedIntoTwoCurrencies() {
        calculator.setExchangeRates(["EUR": 1, "USD": 1.08, "GBP": 0.85], date: "2026-12-18")
        #expect(calculator.evaluatePreview("15% tip on $80")?.result == "$92")
        #expect(calculator.evaluatePreview("half of $80")?.result == "$40")
        #expect(calculator.evaluatePreview("100 usd in gbp and eur")?.result.isEmpty != false)
        #expect(calculator.evaluatePreview("16 px in px") == nil)
    }
}
