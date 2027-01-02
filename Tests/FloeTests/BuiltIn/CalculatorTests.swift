//
//  CalculatorTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU GPLv3

import AppKit
@testable import Floe
import FloeRust
import Foundation
import SwiftUI
import Testing

@MainActor
struct CalculatorTests {
    private let calculator = Calculator()

    @Test func aFileAddressIsAPlaceAndNotASum() {
        #expect(calculator.evaluatePreview("file:///Users/me/x%20y.txt") == nil)
        #expect(calculator.evaluatePreview("file://localhost/Users/me/Downloads/") == nil)
    }

    @Test(arguments: ["https://youtube.com", "http://example.com/a/b", "youtube.com/watch", "localhost:3000/api"])
    func aWebAddressIsAPlaceAndNotASum(address: String) {
        #expect(calculator.evaluatePreview(address) == nil)
    }

    @Test func everyOperatorIsSpacedWhenOneReplacementChangesTheLength() {
        // A pass that makes the string longer must not hide the operators after it from the passes behind:
        // the range each pass reads is the string as the pass before it left it.
        #expect(CalculatorFormatter.formatString("1*2+3") == "1 × 2 + 3")
        #expect(CalculatorFormatter.formatString("10*20+30") == "10 × 20 + 30")
        #expect(CalculatorFormatter.formatString("2*3*4") == "2 × 3 × 4")
        #expect(CalculatorFormatter.formatString("1-2-3") == "1 − 2 − 3")
        #expect(CalculatorFormatter.formatString("1 +2") == "1 + 2", "a spacing pass that shortens also reads what it is given now")
    }

    @Test func unitFractionRendering() {
        // Plain string format keeps units rendering normally with slash / instead of division symbol ÷
        #expect(CalculatorFormatter.formatString("km/h") == "km/h")
        #expect(CalculatorFormatter.formatString("km / h") == "km/h")
        #expect(CalculatorFormatter.formatString("100 km/h") == "100 km/h")
        #expect(CalculatorFormatter.formatString("100 km / h") == "100 km/h")
        #expect(CalculatorFormatter.formatString("10 m/s") == "10 m/s")
        #expect(CalculatorFormatter.formatString("10 m / s") == "10 m/s")
        #expect(CalculatorFormatter.formatString("100 W / m^2") == "100 W/m²")
        #expect(CalculatorFormatter.formatString("1 kg / m^3") == "1 kg/m³")
        #expect(CalculatorFormatter.formatString("60 mph to km/h") == "60 mph to km/h")
        #expect(CalculatorFormatter.formatString("60 mph to km / h") == "60 mph to km/h")
        #expect(CalculatorFormatter.formatString("ft / s") == "ft/s")
        #expect(CalculatorFormatter.formatString("cal / g") == "cal/g")

        // Arithmetic quantity divisions retain math division symbol ÷
        #expect(CalculatorFormatter.formatString("100 m / 10 s") == "100 m ÷ 10 s")
        #expect(CalculatorFormatter.formatString("10 / 2") == "10 ÷ 2")

        // Queries and conversions evaluate properly in fend
        if let preview = calculator.evaluatePreview("60 mph to km/h") {
            #expect(!preview.result.isEmpty)
            #expect(CalculatorFormatter.formatString(preview.result).contains("km/h"))
        } else {
            Issue.record("Expected non-nil preview for 60 mph to km/h")
        }

        if let reversePreview = calculator.evaluatePreview("100 km/h to mph") {
            #expect(!reversePreview.result.isEmpty)
        } else {
            Issue.record("Expected non-nil reversePreview for 100 km/h to mph")
        }
    }

    @Test func eagerRadicalRendering() {
        // sqrt(x eagerly renders like sqrt(x)
        #expect(CalculatorFormatter.formatString("sqrt(x") == "√x")
        #expect(CalculatorFormatter.formatString("sqrt(16") == "√16")
        #expect(CalculatorFormatter.formatString("sqrt(2") == "√2")
        #expect(CalculatorFormatter.formatString("sqrt(x + 1") == "√(x + 1)")
        #expect(CalculatorFormatter.formatString("sqrt(16 + 9") == "√(16 + 9)")
        #expect(CalculatorFormatter.formatString("sqrt(") == "√")
        #expect(CalculatorFormatter.formatString("10 + sqrt(x") == "10 + √x")

        // cbrt(x eagerly renders like cbrt(x)
        #expect(CalculatorFormatter.formatString("cbrt(x") == "∛x")
        #expect(CalculatorFormatter.formatString("cbrt(8") == "∛8")
        #expect(CalculatorFormatter.formatString("cbrt(x + 1") == "∛(x + 1)")
        #expect(CalculatorFormatter.formatString("cbrt(") == "∛")

        // Fractional powers eagerly render before closing parenthesis
        #expect(CalculatorFormatter.formatString("x^(1/2") == "√x")
        #expect(CalculatorFormatter.formatString("16^(1/2") == "√16")
        #expect(CalculatorFormatter.formatString("x^(1/3") == "∛x")
        #expect(CalculatorFormatter.formatString("8^(1/3") == "∛8")
        #expect(CalculatorFormatter.formatString("x^(1/4") == "∜x")
        #expect(CalculatorFormatter.formatString("32^(1/5") == "⁵√32")
        #expect(CalculatorFormatter.formatString("2.5^0.5") == "√2.5")
        #expect(CalculatorFormatter.formatString("2 + 2.5^(1/3)") == "2 + ∛2.5")
        #expect(CalculatorFormatter.formatString("x^(1/n") == "ⁿ√x")
        #expect(CalculatorFormatter.formatString("(x + 1)^(1/2") == "√(x + 1)")

        // Eager evaluation of unclosed radical expressions
        #expect(calculator.evaluatePreview("sqrt(16")?.result == "4")
        #expect(calculator.evaluatePreview("cbrt(8")?.result == "2")
        #expect(calculator.evaluatePreview("√(16")?.result == "4")
        #expect(calculator.evaluatePreview("∛(8")?.result == "2")
        #expect(calculator.evaluatePreview("16^(1/2")?.result == "4")
    }

    @Test func rootSymbolRenderingForSqrtAndCbrt() {
        #expect(CalculatorFormatter.formatString("sqrt(16)") == "√16")
        #expect(CalculatorFormatter.formatString("sqrt(x)") == "√x")
        #expect(CalculatorFormatter.formatString("sqrt(2)") == "√2")
        #expect(CalculatorFormatter.formatString("sqrt(x + 1)") == "√(x + 1)")
        #expect(CalculatorFormatter.formatString("sqrt(16 + 9)") == "√(16 + 9)")
        #expect(CalculatorFormatter.formatString("sqrt 16") == "√16")
        #expect(CalculatorFormatter.formatString("cbrt(8)") == "∛8")
        #expect(CalculatorFormatter.formatString("cbrt(x)") == "∛x")
        #expect(CalculatorFormatter.formatString("cbrt(x + 1)") == "∛(x + 1)")
        #expect(CalculatorFormatter.formatString("cbrt 8") == "∛8")
        #expect(CalculatorFormatter.formatString("sqrt + sqrt(4)") == "sqrt + √4", "a name with nothing after it is passed over")
    }

    @Test func rootSymbolRenderingForFractionalPowers() {
        #expect(CalculatorFormatter.formatString("x^(1/2)") == "√x")
        #expect(CalculatorFormatter.formatString("16^(1/2)") == "√16")
        #expect(CalculatorFormatter.formatString("(x + 1)^(1/2)") == "√(x + 1)")
        #expect(CalculatorFormatter.formatString("x^(1/3)") == "∛x")
        #expect(CalculatorFormatter.formatString("8^(1/3)") == "∛8")
        #expect(CalculatorFormatter.formatString("(x + 1)^(1/3)") == "∛(x + 1)")
        #expect(CalculatorFormatter.formatString("x^(1/4)") == "∜x")
        #expect(CalculatorFormatter.formatString("16^(1/4)") == "∜16")
        #expect(CalculatorFormatter.formatString("x^(1/5)") == "⁵√x")
        #expect(CalculatorFormatter.formatString("32^(1/5)") == "⁵√32")
        #expect(CalculatorFormatter.formatString("x^(1/n)") == "ⁿ√x")
    }

    @Test func rootSymbolRenderingForDecimalPowers() {
        #expect(CalculatorFormatter.formatString("x^0.5") == "√x")
        #expect(CalculatorFormatter.formatString("16^0.5") == "√16")
        #expect(CalculatorFormatter.formatString("(x + 1)^0.5") == "√(x + 1)")
        #expect(CalculatorFormatter.formatString("(16)^0.5") == "√16")
        #expect(CalculatorFormatter.formatString("x^0.25") == "∜x")
        #expect(CalculatorFormatter.formatString("16^0.25") == "∜16")
        #expect(CalculatorFormatter.formatString("x^0.2") == "⁵√x")
        #expect(CalculatorFormatter.formatString("32^0.2") == "⁵√32")
        #expect(CalculatorFormatter.formatString("x^0.125") == "⁸√x")
        #expect(CalculatorFormatter.formatString("x^0.1") == "¹⁰√x")
        #expect(CalculatorFormatter.formatString("8^0.3333333333333333") == "∛8")
    }

    @Test func decimalAndFractionalPowersBugFix() {
        #expect(CalculatorFormatter.formatString("x^0.75") == "x⁰˙⁷⁵")
        #expect(CalculatorFormatter.formatString("x^1.5") == "x¹˙⁵")
        #expect(CalculatorFormatter.formatString("x^(2/3)") == "x⁽²ᐟ³⁾")
    }

    @Test func rootEvaluationAndPreview() {
        #expect(calculator.evaluatePreview("√16")?.result == "4")
        #expect(calculator.evaluatePreview("√(16)")?.result == "4")
        #expect(calculator.evaluatePreview("∛8")?.result == "2")
        #expect(calculator.evaluatePreview("∜16")?.result == "2")
        #expect(calculator.evaluatePreview("⁵√32")?.result == "2")
        #expect(calculator.evaluatePreview("16^0.5")?.result == "4")
        #expect(calculator.evaluatePreview("16^(1/2)")?.result == "4")
        #expect(calculator.evaluatePreview("sqrt(16)")?.result == "4")
        #expect(calculator.evaluatePreview("cbrt(8)")?.result == "2")
    }

    @Test func approximationSymbolReplacement() {
        #expect(calculator.evaluatePreview("pi") == "≈ 3.1415926536")
        #expect(calculator.evaluatePreview("1/3") == "≈ 0.3333333333")
        #expect(calculator.evaluatePreview("sqrt(2)") == "≈ 1.4142135624")
    }

    @Test func precisionLimitingAndScientificNotation() {
        // Numbers up to 16 digits remain in standard decimal notation
        #expect(calculator.evaluatePreview("1234567890123456 + 0") == "1234567890123456")

        // The result is the text Return copies, so it keeps every digit however long. The view shortens what it draws.
        #expect(calculator.evaluatePreview("2^100") == "1267650600228229401496703205376")
        #expect(calculator.evaluatePreview("10^50") == "100000000000000000000000000000000000000000000000000")
        #expect(calculator.evaluatePreview("2^1000") == "10715086071862673209484250490600018105614048117055336074437503883703510511249361224931983788156958581275946729175531468251871452856923140435984577574698574803934567774824230985421074605062371141877954182153046474983581941267398767559165543946077062914571196477686542167660429831652624386837205668069376")

        #expect(calculator.evaluatePreview("12345678901234567 + 0") == "12345678901234567")

        #expect(calculator.evaluatePreview("12345678901234567890 m to km") == "12345678901234567.89 km")

        #expect(calculator.evaluatePreview("10^-20") == "0.00000000000000000001")
    }

    @Test func mathEvaluationsWork() {
        #expect(calculator.evaluatePreview("2 + 2") == "4")
        #expect(calculator.evaluatePreview("100 * 5") == "500")
        #expect(calculator.evaluatePreview("sqrt(16)") == "4")
        #expect(calculator.evaluatePreview("100 - 30") == "70")
    }

    @Test func incompleteCalculationsActivateWithEmptyResult() {
        #expect(calculator.evaluatePreview("100 + ") == "")
        #expect(calculator.evaluatePreview("5 *") == "")
        #expect(calculator.evaluatePreview("1 W to ") == "")
        #expect(calculator.evaluatePreview("10W to ") == "")
        #expect(calculator.evaluatePreview("10 W to ") == "")
        #expect(calculator.evaluatePreview("10W to") == "")
        #expect(calculator.evaluatePreview("10 W to") == "")
    }

    @Test func bareQuantitiesDoNotActivate() {
        #expect(calculator.evaluatePreview("10W") == nil)
        #expect(calculator.evaluatePreview("10 W") == nil)
        #expect(calculator.evaluatePreview("5m") == nil)
        #expect(calculator.evaluatePreview("5 m") == nil)
    }

    @Test(arguments: [
        ("1,5 + 2", "3.5"), ("2,5 * 2", "5"), ("10,5 cm to mm", "105 mm"), ("1.000,5 + 1", "1001.5"), ("1.000.002 + 1", "1000003"),
        ("1.5 + 2", "3.5"), ("1,000.5 + 1", "1001.5"), ("1,000,000 + 1", "1000001"),
    ])
    func aCommaIsTheDecimalMarkWhereTheRegionWritesOne(typed: String, answer: String) {
        let german = Calculator(locale: Locale(identifier: "de_DE"))
        #expect(german.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: [("1,5 + 2", "17"), ("1,000 + 1", "1001"), ("1.5 + 2", "3.5")])
    func aCommaGroupsDigitsWhereTheRegionWritesAPoint(typed: String, answer: String) {
        let american = Calculator(locale: Locale(identifier: "en_US"))
        #expect(american.evaluatePreview(typed)?.result == answer)
    }

    @Test func nonBaseTenPrefixedNumbers() throws {
        // Lone prefixes without digits must not activate
        #expect(calculator.evaluatePreview("0x") == nil)
        #expect(calculator.evaluatePreview("0b") == nil)
        #expect(calculator.evaluatePreview("0o") == nil)

        // Numbers with digits convert automatically to decimal
        #expect(calculator.evaluatePreview("0x20") == "32")
        #expect(calculator.evaluatePreview("0xFF") == "255")
        #expect(calculator.evaluatePreview("0b1010") == "10")
        #expect(calculator.evaluatePreview("0o77") == "63")

        // Large numbers exceeding 64-bit bounds convert without overflow or fallthrough
        #expect(calculator.evaluatePreview("0x1000000000000000") == "1152921504606846976")
        #expect(calculator.evaluatePreview("0x10000000000000000") == "18446744073709551616")
        #expect(calculator.evaluatePreview("0b10000000000000000000000000000000000000000000000000000000000000000") == "18446744073709551616")
        #expect(calculator.evaluatePreview("0o2000000000000000000000") == "18446744073709551616")

        // Formatter displays scientific notation with base subscripts or powers
        let preview16 = try #require(calculator.evaluatePreview("0x1000000000000000"))
        #expect(CalculatorFormatter.formatString(preview16.result) == "≈ 1.152921505 × 10¹⁸")
        let preview17 = try #require(calculator.evaluatePreview("0x10000000000000000"))
        #expect(CalculatorFormatter.formatString(preview17.result) == "≈ 1.844674407 × 10¹⁹")
    }

    @Test func validUnitConversions() {
        let result = calculator.evaluatePreview("10W to kW")
        #expect(result?.result == "0.01 kW")
        #expect(result?.error == nil)
    }

    @Test func invalidUnitConversionsShowDescriptiveError() {
        // Incompatible units (e.g. Power to Temperature, Power to Energy, Power to Length)
        let powerToTemp = calculator.evaluatePreview("10W to k")
        #expect(powerToTemp != nil)
        #expect(powerToTemp?.result == "")
        #expect(powerToTemp?.error == "Cannot convert Power to Temperature.")

        let powerToEnergy = calculator.evaluatePreview("10W to kj")
        #expect(powerToEnergy != nil)
        #expect(powerToEnergy?.result == "")
        #expect(powerToEnergy?.error == "Cannot convert Power to Energy.")

        let powerToLength = calculator.evaluatePreview("10W to m")
        #expect(powerToLength != nil)
        #expect(powerToLength?.result == "")
        #expect(powerToLength?.error == "Cannot convert Power to Length.")

        // Half-typed or unknown target unit
        let powerToUnknown = calculator.evaluatePreview("10W to foo")
        #expect(powerToUnknown != nil)
        #expect(powerToUnknown?.result == "")
        #expect(powerToUnknown?.error == "Cannot convert Power to 'foo'.")

        #expect(calculator.evaluatePreview("60 km/h to kg")?.error == "Cannot convert Speed to Mass.")
    }

    @Test(arguments: CalculatorUnitKind.allCases)
    func everyUnitIsKnownByOneKind(kind: CalculatorUnitKind) {
        for unit in kind.units {
            #expect(CalculatorUnitKind.allCases.filter { $0.units.contains(unit) } == [kind], "\(unit)")
        }
    }

    @Test(arguments: [("10 KG", CalculatorUnitKind.mass as CalculatorUnitKind?), ("5 µm ", .length), ("20 °c", .temperature), ("60 km/h", .speed), ("5m⁄s", .speed), ("10 km / h", .speed), ("10 Ω", .resistance), ("5 kΩ", .resistance), ("5 \u{3BC}m", .length), ("5 \u{3BC}F", nil), ("100/s", .time), ("3 w/m", nil), ("10 foo", nil), ("", nil)])
    func aTextIsOfTheKindOfItsLastUnit(text: String, kind: CalculatorUnitKind?) {
        #expect(CalculatorUnitKind(ofUnitIn: text) == kind)
    }

    /// The reading is timed by itself: a time limit on the test also counts its wait for the main thread.
    @Test func aLongWordThatEndsInNoUnitIsReadOnce() {
        let word = String(repeating: "a", count: 100_000) + "!"
        var kind: CalculatorUnitKind?
        let taken = ContinuousClock().measure { kind = CalculatorUnitKind(ofUnitIn: word) }
        #expect(kind == nil)
        #expect(taken < .seconds(10), "scanned again from each letter, a fifth of this word takes over a minute")
    }

    @Test(arguments: ["how to code in rust", "how to", "sign in to github", "log in", "a to z", "2 ways to code in rust", "10 foo to bar", "all in one", "all in"])
    func aSentenceWithAConversionWordIsNotAConversion(typed: String) {
        #expect(calculator.evaluatePreview(typed) == nil)
    }

    @Test func aConversionStillAnswersOrSaysWhyNot() {
        #expect(calculator.evaluatePreview("km to miles")?.result.hasSuffix("miles") == true)
        #expect(calculator.evaluatePreview("5 km in miles")?.result.hasSuffix("miles") == true)
        #expect(calculator.evaluatePreview("10 W to")?.error == nil, "a conversion half typed keeps its place")
        #expect(calculator.evaluatePreview("10 parsec to kg")?.error == "Incompatible unit conversion.")
        #expect(calculator.evaluatePreview("km to kg")?.error == "Cannot convert Length to Mass.")
        #expect(calculator.evaluatePreview("kilopond to N")?.result == "9.80665 N")
    }

    @Test func nonCalculationQueriesDoNotActivate() {
        #expect(calculator.evaluatePreview("Safari") == nil)
        #expect(calculator.evaluatePreview("Terminal") == nil)
        #expect(calculator.evaluatePreview("hello world") == nil)
    }

    @Test func variablesAreNotSupported() {
        #expect(calculator.evaluatePreview("a = 123") == nil)
        #expect(calculator.evaluatePreview("a=123") == nil)
        #expect(calculator.evaluatePreview("x = 5") == nil)
        #expect(calculator.evaluatePreview("foo = 42") == nil)
        #expect(calculator.evaluatePreview("speed = 60 mph") == nil)
    }

    @Test func trailingEqualsForcesCalculator() {
        #expect(calculator.evaluatePreview("2 + 2 =")?.result == "4")
        #expect(calculator.evaluatePreview("123 =")?.result == "123")
        #expect(calculator.evaluatePreview("0xff =")?.result == "255")
        #expect(calculator.evaluatePreview("10W =")?.result == "10 W")
        #expect(calculator.evaluatePreview("sqrt(16) =")?.result == "4")
        #expect(calculator.evaluatePreview("60 mph to km/h =")?.result != nil)

        // Incomplete expression with trailing equals
        let incomplete = calculator.evaluatePreview("1 + =")
        #expect(incomplete != nil)
        #expect(incomplete?.result == "")
        #expect(incomplete?.error == nil)

        // Lone '=' or '==' should not activate
        #expect(calculator.evaluatePreview("=") == nil)
        #expect(calculator.evaluatePreview("==") == nil)
        #expect(calculator.evaluatePreview("   =   ") == nil)
    }

    @Test func calculationTimeout() {
        // Calculation timeout with a very long calculation
        let preview = calculator.evaluatePreview("10000000!")
        #expect(preview != nil)
        #expect(preview?.result == "")
        #expect(preview?.error == "Calculation timed out")
        // Not a factorial: this one runs into fend's own limit, and is told apart from an expression that is merely wrong.
        #expect(calculator.evaluatePreview("3^3^3^3^3")?.error == "Calculation timed out")
        #expect(calculator.evaluatePreview("3^^3")?.error != "Calculation timed out")
    }

    @Test func userInputScientificNotationFormatting() {
        let sep = Locale.current.groupingSeparator ?? " "
        // Numbers up to 16 digits remain in standard decimal notation (with grouping separators)
        #expect(CalculatorFormatter.formatString("1234567890123456") == "1\(sep)234\(sep)567\(sep)890\(sep)123\(sep)456")

        // Exceeding 16 digits switches user input to scientific notation (at most 10 digits, ≈ prefix if rounded)
        #expect(CalculatorFormatter.formatString("12345678901234567") == "≈ 1.23456789 × 10¹⁶")
        #expect(CalculatorFormatter.formatString("12345678901234567 =") == "≈ 1.23456789 × 10¹⁶ =")
        #expect(CalculatorFormatter.formatString("12345678901234567 + 1") == "≈ 1.23456789 × 10¹⁶ + 1")
        #expect(CalculatorFormatter.formatString("100000000000000000000000000000000000000000000000000") == "10⁵⁰")

        // Exceeding 16 digits in non-decimal base user inputs switches to scientific notation in the same base
        #expect(CalculatorFormatter.formatString("0b1000000000000000000000000") == "1₂ × 2²⁴")
        #expect(CalculatorFormatter.formatString("0x1000000000000000000000000") == "1₁₆ × 16²⁴")
        #expect(CalculatorFormatter.formatString("0o1000000000000000000000000") == "1₈ × 8²⁴")
    }

    @Test func diceAndCustomFunctionsAreRejected() {
        #expect(calculator.evaluatePreview("d6") == nil)
        #expect(calculator.evaluatePreview("2d20") == nil)
        #expect(calculator.evaluatePreview("roll d6") == nil)
        #expect(calculator.evaluatePreview("x: x + 1") == nil)
        #expect(calculator.evaluatePreview("f = x: x^2") == nil)
    }

    @Test func blockHeightsMatch() {
        let normalView = CalculatorBlockView(expression: "10W to kW", result: "0.01 kW", selected: true)
        let errorView = CalculatorBlockView(expression: "10W to k", result: "", error: "Cannot convert Power to Temperature.", selected: true)
        let hostNormal = NSHostingView(rootView: normalView)
        let hostError = NSHostingView(rootView: errorView)
        hostNormal.frame = NSRect(x: 0, y: 0, width: 750, height: 200)
        hostError.frame = NSRect(x: 0, y: 0, width: 750, height: 200)
        let normalHeight = hostNormal.fittingSize.height
        let errorHeight = hostError.fittingSize.height
        #expect(normalHeight == errorHeight, Comment(rawValue: "Normal height \(normalHeight) vs Error height \(errorHeight)"))
    }

    @Test func normalizationOfSpacesAndUnits() {
        #expect(CalculatorFormatter.formatString("1*2") == "1 × 2")
        #expect(CalculatorFormatter.formatString("1 * 2") == "1 × 2")
        #expect(CalculatorFormatter.formatString("1*2") == CalculatorFormatter.formatString("1 * 2"))

        #expect(CalculatorFormatter.formatString("1W") == "1 W")
        #expect(CalculatorFormatter.formatString("1 w") == "1 W")
        #expect(CalculatorFormatter.formatString("1W") == CalculatorFormatter.formatString("1 w"))

        #expect(CalculatorFormatter.formatString("10W to kW") == CalculatorFormatter.formatString("10 W to kw"))
    }

    @Test func systemNumberingStyle() {
        let sep = Locale.current.groupingSeparator ?? " "
        let dec = Locale.current.decimalSeparator ?? "."
        #expect(CalculatorFormatter.formatString("1000000") == "1\(sep)000\(sep)000")
        #expect(CalculatorFormatter.formatString("1234567.89") == "1\(sep)234\(sep)567\(dec)89")
        #expect(CalculatorFormatter.formatString("500 + 1000") == "500 + 1\(sep)000")
    }

    @Test func operatorsInGrayAndUnicode() {
        #expect(CalculatorFormatter.formatString("10*2") == "10 × 2")
        #expect(CalculatorFormatter.formatString("10/2") == "10 ÷ 2")
        #expect(CalculatorFormatter.formatString("10-2") == "10 − 2")
        #expect(CalculatorFormatter.formatString("10+2") == "10 + 2")
        #expect(CalculatorFormatter.formatString("100 km/h") == "100 km/h")
        #expect(CalculatorFormatter.formatString("100 km / h") == "100 km/h")

        let attr = CalculatorFormatter.format("1 * 2")
        if let multRange = attr.range(of: "×") {
            #expect(attr[multRange].foregroundColor == .secondary)
        }
        if let numRange = attr.range(of: "1") {
            #expect(attr[numRange].foregroundColor == .primary)
        }

        let convAttr = CalculatorFormatter.format("10 W to kW")
        if let toRange = convAttr.range(of: "to") {
            #expect(convAttr[toRange].foregroundColor == .secondary)
        }
    }

    @Test func actualSuperscriptFormatting() {
        // 1. Complex exponent with operators: e^(i * pi)
        let eAttr = CalculatorFormatter.format("e^(i * pi)")
        #expect(String(eAttr.characters) == "ei × π")
        if let eRange = eAttr.range(of: "e") {
            #expect(eAttr[eRange].baselineOffset == nil || eAttr[eRange].baselineOffset == 0)
            #expect(eAttr[eRange].foregroundColor == .primary)
        }
        if let iRange = eAttr.range(of: "i") {
            #expect(eAttr[iRange].baselineOffset == 8)
            #expect(eAttr[iRange].font == .system(size: 16, weight: .bold))
            #expect(eAttr[iRange].foregroundColor == .primary)
        }
        if let multRange = eAttr.range(of: "×") {
            #expect(eAttr[multRange].baselineOffset == 8)
            #expect(eAttr[multRange].font == .system(size: 16, weight: .bold))
            #expect(eAttr[multRange].foregroundColor == .secondary)
        }
        if let piRange = eAttr.range(of: "π") {
            #expect(eAttr[piRange].baselineOffset == 8)
            #expect(eAttr[piRange].font == .system(size: 16, weight: .bold))
            #expect(eAttr[piRange].foregroundColor == .primary)
        }

        // 2. Simple exponent: 2^10
        let pAttr = CalculatorFormatter.format("2^10")
        #expect(String(pAttr.characters) == "210")
        if let baseRange = pAttr.range(of: "2") {
            #expect(pAttr[baseRange].baselineOffset == nil || pAttr[baseRange].baselineOffset == 0)
        }
        if let expRange = pAttr.range(of: "10") {
            #expect(pAttr[expRange].baselineOffset == 8)
            #expect(pAttr[expRange].font == .system(size: 16, weight: .bold))
        }

        // 3. Parenthesized exponent with addition: 2^(x + 1)
        let sumAttr = CalculatorFormatter.format("2^(x + 1)")
        #expect(String(sumAttr.characters) == "2x + 1")
        if let plusRange = sumAttr.range(of: "+") {
            #expect(sumAttr[plusRange].baselineOffset == 8)
            #expect(sumAttr[plusRange].foregroundColor == .secondary)
        }

        // 4. Negative exponent: 2^-5
        let negAttr = CalculatorFormatter.format("2^-5")
        #expect(String(negAttr.characters) == "2−5")
        if let minusRange = negAttr.range(of: "−") {
            #expect(negAttr[minusRange].baselineOffset == 8)
            #expect(negAttr[minusRange].foregroundColor == .secondary)
        }

        // 5. Existing unicode superscripts converted to actual superscripts: x²
        let uniAttr = CalculatorFormatter.format("x²")
        #expect(String(uniAttr.characters) == "x2")
        if let exp2Range = uniAttr.range(of: "2") {
            #expect(uniAttr[exp2Range].baselineOffset == 8)
            #expect(uniAttr[exp2Range].font == .system(size: 16, weight: .bold))
        }
    }

    @Test @MainActor func superscriptSwiftUIRendering() {
        let attr = CalculatorFormatter.format("e^(i * pi)")
        let renderer = ImageRenderer(content: Text(attr).font(.system(size: 26, weight: .bold)))
        #expect(renderer.nsImage != nil)
    }

    @Test func piSymbolFormatting() {
        #expect(CalculatorFormatter.formatString("pi") == "π")
        #expect(CalculatorFormatter.formatString("Pi") == "π")
        #expect(CalculatorFormatter.formatString("PI") == "π")
        #expect(CalculatorFormatter.formatString("2 * pi") == "2 × π")
        #expect(CalculatorFormatter.formatString("2pi") == "2 π")
        #expect(CalculatorFormatter.formatString("pi / 2") == "π ÷ 2")
        #expect(CalculatorFormatter.formatString("pi^2") == "π²")
        #expect(CalculatorFormatter.formatString("sin(pi)") == "sin(π)")
        #expect(CalculatorFormatter.formatString("cos(pi / 3)") == "cos(π ÷ 3)")
        #expect(CalculatorFormatter.formatString("sqrt(pi)") == "√π")

        // Words containing "pi" must not be affected
        #expect(CalculatorFormatter.formatString("spin") == "spin")
        #expect(CalculatorFormatter.formatString("rapid") == "rapid")
        #expect(CalculatorFormatter.formatString("piece") == "piece")
        #expect(CalculatorFormatter.formatString("pilot") == "pilot")
        #expect(CalculatorFormatter.formatString("pin") == "pin")
        #expect(CalculatorFormatter.formatString("pie") == "pie")

        // Query check and evaluation with pi and π
        #expect(calculator.looksLikeCalculatorQuery("π"))
        #expect(calculator.looksLikeCalculatorQuery("π * 2"))
        #expect(calculator.looksLikeCalculatorQuery("π / 2"))
        #expect(calculator.evaluatePreview("pi") == "≈ 3.1415926536")
        #expect(calculator.evaluatePreview("π") == "≈ 3.1415926536")
        #expect(calculator.evaluatePreview("2 * π") == "≈ 6.2831853072")
        #expect(calculator.evaluatePreview("2π") == "≈ 6.2831853072")
    }

    @Test func exponentsInSuperscript() {
        #expect(CalculatorFormatter.formatString("2^10") == "2¹⁰")
        #expect(CalculatorFormatter.formatString("10^50") == "10⁵⁰")
        #expect(CalculatorFormatter.formatString("x^2") == "x²")
        #expect(CalculatorFormatter.formatString("m^2") == "m²")
        #expect(CalculatorFormatter.formatString("ft^3") == "ft³")
        #expect(CalculatorFormatter.formatString("2^-5") == "2⁻⁵")

        #expect(CalculatorFormatter.formatString("1.267650600228229e+30") == "1.267650600228229 × 10³⁰")
        #expect(CalculatorFormatter.formatString("1e+50") == "10⁵⁰")
        #expect(CalculatorFormatter.formatString("1e-20") == "10⁻²⁰")
    }

    @Test func subscriptsFormatting() {
        #expect(CalculatorFormatter.formatString("log2(8)") == "log₂(8)")
        #expect(CalculatorFormatter.formatString("log10(100)") == "log₁₀(100)")
        #expect(CalculatorFormatter.formatString("log_2(8)") == "log₂(8)")
        #expect(CalculatorFormatter.formatString("x_1 + x_2") == "x₁ + x₂")
    }

    @Test func nonDecimalBasesFormatting() {
        #expect(CalculatorFormatter.formatString("0xFF") == "FF₁₆")
        #expect(CalculatorFormatter.formatString("0b1010") == "1010₂")
        #expect(CalculatorFormatter.formatString("0o755") == "755₈")
        #expect(CalculatorFormatter.formatString("0d42") == "42₁₀")
        // Digits <= 4 do not have grouping separators inserted
        #expect(!CalculatorFormatter.formatString("0b1010").contains(" "))

        let sep = Locale.current.groupingSeparator ?? " "
        // Binary and hex are grouped in 4s
        #expect(CalculatorFormatter.formatString("0b100000000") == "1\(sep)0000\(sep)0000₂")
        #expect(CalculatorFormatter.formatString("0x12345678") == "1234\(sep)5678₁₆")
        #expect(CalculatorFormatter.formatString("100000000₂") == "1\(sep)0000\(sep)0000₂")
        #expect(CalculatorFormatter.formatString("12345678₁₆") == "1234\(sep)5678₁₆")

        // Octal is grouped in 3s
        #expect(CalculatorFormatter.formatString("0o123456") == "123\(sep)456₈")
        #expect(CalculatorFormatter.formatString("123456₈") == "123\(sep)456₈")
    }

    @Test func baseConversionsAppendBaseSubscript() {
        let sep = Locale.current.groupingSeparator ?? " "
        let binResult = calculator.evaluatePreview("0x100 to binary")
        #expect(binResult?.result == "100000000₂")
        #expect(CalculatorFormatter.formatString(binResult?.result ?? "") == "1\(sep)0000\(sep)0000₂")

        let hexResult = calculator.evaluatePreview("0x100 to hex")
        #expect(hexResult?.result == "100₁₆")

        let octResult = calculator.evaluatePreview("256 to octal")
        #expect(octResult?.result == "400₈")

        let base16Result = calculator.evaluatePreview("256 to base 16")
        #expect(base16Result?.result == "100₁₆")

        let base2Result = calculator.evaluatePreview("256 to base 2")
        #expect(base2Result?.result == "100000000₂")
        #expect(CalculatorFormatter.formatString(base2Result?.result ?? "") == "1\(sep)0000\(sep)0000₂")

        // Decimal target base has no subscript
        let decResult = calculator.evaluatePreview("0b100 to decimal")
        #expect(decResult?.result == "4")

        // Large base conversions exceeding 16 digits switch to scientific notation in the same base
        let largeBin = calculator.evaluatePreview("2^100 to binary")
        #expect(largeBin?.result == "1₂ × 2¹⁰⁰")
        #expect(CalculatorFormatter.formatString(largeBin?.result ?? "") == "1₂ × 2¹⁰⁰")

        let largeHex = calculator.evaluatePreview("2^100 to hex")
        #expect(largeHex?.result == "1₁₆ × 16²⁵")
        #expect(CalculatorFormatter.formatString(largeHex?.result ?? "") == "1₁₆ × 16²⁵")

        let largeOct = calculator.evaluatePreview("2^100 to octal")
        #expect(largeOct?.result == "2₈ × 8³³")
        #expect(CalculatorFormatter.formatString(largeOct?.result ?? "") == "2₈ × 8³³")

        // Hexadecimal alphabetical digits are capitalized in canonical display
        let hexLetterResult = calculator.evaluatePreview("255 to hex")
        #expect(hexLetterResult?.result == "FF₁₆")
        #expect(CalculatorFormatter.formatString(hexLetterResult?.result ?? "") == "FF₁₆")

        let hexMultiByteResult = calculator.evaluatePreview("0x1a2b to hex")
        #expect(hexMultiByteResult?.result == "1A2B₁₆")
        #expect(CalculatorFormatter.formatString(hexMultiByteResult?.result ?? "") == "1A2B₁₆")

        let hexBeefResult = calculator.evaluatePreview("48879 to hex")
        #expect(hexBeefResult?.result == "BEEF₁₆")

        let hexLargeAlpha = calculator.evaluatePreview("15 * 16^20 to hex")
        #expect(hexLargeAlpha?.result == "F₁₆ × 16²⁰")
        #expect(CalculatorFormatter.formatString(hexLargeAlpha?.result ?? "") == "F₁₆ × 16²⁰")

        // Hex input formatting capitalizes alphabetical digits in expression display
        #expect(CalculatorFormatter.formatString("0xff") == "FF₁₆")
        #expect(CalculatorFormatter.formatString("0x1a2b") == "1A2B₁₆")
        #expect(CalculatorFormatter.formatString("0x1a + 0x2b") == "1A₁₆ + 2B₁₆")
        #expect(CalculatorFormatter.formatString("0xabcdef0123") == "AB\(sep)CDEF\(sep)0123₁₆")
        #expect(CalculatorFormatter.formatString("0xabcdef01234567890") == "≈ A.BCDEF0123₁₆ × 16¹⁶")
    }

    @Test func outputDisplayUsesSyntacticSpans() throws {
        // CalculationPreview preserves fend's spans
        let preview = try #require(calculator.evaluatePreview("5 ft in meters"))
        #expect(!preview.spans.isEmpty)
        #expect(preview.spans.contains { $0.kind == .number && $0.string == "1.524" })
        #expect(preview.spans.contains { $0.kind == .identifier && $0.string.contains("meters") })
        #expect(preview.result == "1.524 meters")

        // Attributed result uses spans directly
        let attr = preview.attributedResult
        let attrString = String(attr.characters)
        #expect(attrString == "1.524 meters")
        if let numRange = attr.range(of: "1.524") {
            #expect(attr[numRange].foregroundColor == .primary)
        }
        if let unitRange = attr.range(of: "meters") {
            #expect(attr[unitRange].foregroundColor == .primary)
        }

        // Approximation span styling
        let approxPreview = try #require(calculator.evaluatePreview("1/3"))
        #expect(approxPreview.spans.contains { $0.string.hasPrefix("approx.") })
        #expect(approxPreview.result == "≈ 0.3333333333")
        let approxAttr = approxPreview.attributedResult
        if let approxRange = approxAttr.range(of: "≈") {
            #expect(approxAttr[approxRange].foregroundColor == .secondary)
        }
        if let numRange = approxAttr.range(of: "0.3333333333") {
            #expect(approxAttr[numRange].foregroundColor == .primary)
        }

        // Direct formatting from spans without string re-parsing
        let customSpans = [
            FendSpan(string: "approx. ", kind: .identifier),
            FendSpan(string: "42", kind: .number),
            FendSpan(string: " km / h", kind: .identifier),
        ]
        let formatted = Calculator.formatResult(spans: customSpans)
        #expect(formatted == "≈ 42 km/h")

        let customAttr = CalculatorFormatter.formatResult(spans: customSpans)
        #expect(String(customAttr.characters) == "≈ 42 km/h")
        if let approxRange = customAttr.range(of: "≈") {
            #expect(customAttr[approxRange].foregroundColor == .secondary)
        }
        if let numRange = customAttr.range(of: "42") {
            #expect(customAttr[numRange].foregroundColor == .primary)
        }
        if let unitRange = customAttr.range(of: "km/h") {
            #expect(customAttr[unitRange].foregroundColor == .primary)
        }
    }

    @Test func nonDecimalOutputsPreserveUnitsAndDrawSubscriptsInNumberStyle() throws {
        let sep = Locale.current.groupingSeparator ?? " "

        // 1. Non-decimal outputs preserve units in canonical result
        let hexMeterPreview = calculator.evaluatePreview("100 meters to hex")
        #expect(hexMeterPreview?.result == "64₁₆ meters")

        let binMeterPreview = calculator.evaluatePreview("100 meters to binary")
        #expect(binMeterPreview?.result == "1100100₂ meters")

        let hexBytesPreview = calculator.evaluatePreview("255 bytes to hex")
        #expect(hexBytesPreview?.result == "FF₁₆ bytes")

        // 2. Subscript is drawn in number style (.primary), NOT operator style (.secondary)
        let hexPreview = try #require(calculator.evaluatePreview("255 to hex"))
        #expect(hexPreview.result == "FF₁₆")
        let hexAttr = hexPreview.attributedResult
        if let numRange = hexAttr.range(of: "FF") {
            #expect(hexAttr[numRange].foregroundColor == .primary)
        }
        if let subRange = hexAttr.range(of: "₁₆") {
            #expect(hexAttr[subRange].foregroundColor == .primary)
        }

        // 3. Subscripts with units in attributedResult are drawn in number style and units in primary
        let hexMeterAttr = try #require(hexMeterPreview?.attributedResult)
        #expect(String(hexMeterAttr.characters) == "64₁₆ meters")
        if let numRange = hexMeterAttr.range(of: "64") {
            #expect(hexMeterAttr[numRange].foregroundColor == .primary)
        }
        if let subRange = hexMeterAttr.range(of: "₁₆") {
            #expect(hexMeterAttr[subRange].foregroundColor == .primary)
        }
        if let unitRange = hexMeterAttr.range(of: "meters") {
            #expect(hexMeterAttr[unitRange].foregroundColor == .primary)
        }

        // 4. Binary with units and grouping
        let largeBinUnitPreview = calculator.evaluatePreview("256 meters to binary")
        #expect(largeBinUnitPreview?.result == "100000000₂ meters")
        let largeBinAttr = try #require(largeBinUnitPreview?.attributedResult)
        #expect(String(largeBinAttr.characters) == "1\(sep)0000\(sep)0000₂ meters")
        if let subRange = largeBinAttr.range(of: "₂") {
            #expect(largeBinAttr[subRange].foregroundColor == .primary)
        }
        if let unitRange = largeBinAttr.range(of: "meters") {
            #expect(largeBinAttr[unitRange].foregroundColor == .primary)
        }
    }

    @Test func bibitUnitsAreDistinguishedFromBibyteUnits() {
        // String formatting preserves Mib/s and does not convert to MiB/s
        #expect(CalculatorFormatter.formatString("1 Mib/s") == "1 Mib/s")
        #expect(CalculatorFormatter.formatString("1 MiB/s") == "1 MiB/s")
        #expect(CalculatorFormatter.formatString("1 mib/s") == "1 Mib/s")

        // Other -bibit units
        #expect(CalculatorFormatter.formatString("1 Kib") == "1 Kib")
        #expect(CalculatorFormatter.formatString("1 KiB") == "1 KiB")
        #expect(CalculatorFormatter.formatString("1 kib") == "1 Kib")

        #expect(CalculatorFormatter.formatString("1 Gib") == "1 Gib")
        #expect(CalculatorFormatter.formatString("1 GiB") == "1 GiB")
        #expect(CalculatorFormatter.formatString("1 gib") == "1 Gib")

        #expect(CalculatorFormatter.formatString("1 Tib") == "1 Tib")
        #expect(CalculatorFormatter.formatString("1 TiB") == "1 TiB")
        #expect(CalculatorFormatter.formatString("1 tib") == "1 Tib")

        #expect(CalculatorFormatter.formatString("1 Pib") == "1 Pib")
        #expect(CalculatorFormatter.formatString("1 PiB") == "1 PiB")

        // Calculator evaluation
        let mibPerSecPreview = calculator.evaluatePreview("1 Mib/s")
        #expect(mibPerSecPreview?.result == "1 Mib/s")
        #expect(mibPerSecPreview.map { String($0.attributedResult.characters) } == "1 Mib/s")

        let mibBytePerSecPreview = calculator.evaluatePreview("1 MiB/s")
        #expect(mibBytePerSecPreview?.result == "1 MiB/s")
        #expect(mibBytePerSecPreview.map { String($0.attributedResult.characters) } == "1 MiB/s")

        let kibPreview = calculator.evaluatePreview("1 Kib to bits")
        #expect(kibPreview?.result == "1024 bits")

        let kibBytePreview = calculator.evaluatePreview("1 KiB to bits")
        #expect(kibBytePreview?.result == "8192 bits")

        let kibEquals = calculator.evaluatePreview("1 Kib =")
        #expect(kibEquals?.result == "1 Kib")

        let kibByteEquals = calculator.evaluatePreview("1 KiB =")
        #expect(kibByteEquals?.result == "1 KiB")

        let mibEquals = calculator.evaluatePreview("1 Mib =")
        #expect(mibEquals?.result == "1 Mib")

        let mibByteEquals = calculator.evaluatePreview("1 MiB =")
        #expect(mibByteEquals?.result == "1 MiB")
    }

    @Test(arguments: [
        ("arcsin(0.5)", "asin(0.5)"),
        ("arccos(0.9)", "acos(0.9)"),
        ("ArcTan(1)", "atan(1)"),
        ("arcsinh(1)", "asinh(1)"),
        ("arcsin ( arccos ( arctan ( tan ( cos ( sin ( 9 ) ) ) ) ) )", "asin(acos(atan(tan(cos(sin(9))))))"),
    ])
    func anInverseFunctionAnswersToItsWrittenOutName(written: String, short: String) throws {
        let answer = try #require(calculator.evaluatePreview(short)?.result)
        #expect(!answer.isEmpty)
        #expect(calculator.evaluatePreview(written)?.result == answer)
    }

    @Test(arguments: [
        ("2 pi", "≈ 6.2831853072"), ("1E3", "1000"), ("5 mod 3", "2"), ("exp(1)", "≈ 2.7182818285"), ("13¹³", "302875106592253"),
    ])
    func whatFendAnswersIsACalculationWhenItHasANumberInIt(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: [
        "3d", "1password", "7zip", "2fa", "mp3", "h264", "x86", "win 11", "ps5", "s3", "k8s", "i18n", "web 3", "v2",
        "localhost:3000", "192.168.1.1", "10.0.0.1:8080", "github.com/foo", "report 2024", "iphone 15", "macos 27", "top 10",
        "24h", "1080p", "5g", "wifi 6", "covid 19", "3m", "1 on 1", "v1.2.3", "12:30", "5pm", "ticket #123", "9to5mac",
        "google chrome", "day one", "a b", "hour minute", "c", "m", "notes",
    ])
    func anOrdinarySearchIsNotACalculation(typed: String) {
        #expect(calculator.evaluatePreview(typed) == nil)
    }

    @Test(arguments: [
        ("asin(2)", "≈ 1.5707963268 - 1.3169578969i", "1.3169578969"),
        ("sqrt(-2i)", "≈ 1.0000000000 - 1.0000000000i", "1.0000000000i"),
        ("4^i", "≈ 0.1834569747 + 0.9830277404i", "0.9830277404"),
    ])
    func aComplexAnswerKeepsItsImaginaryPart(typed: String, copied: String, drawn: String) throws {
        let preview = try #require(calculator.evaluatePreview(typed))
        #expect(preview.result == copied)
        #expect(String(preview.attributedResult.characters).contains(drawn), "drawn as \(String(preview.attributedResult.characters))")
    }

    @Test func theCopiedResultKeepsEveryDigitAndTheDrawnOneIsShortened() throws {
        let preview = try #require(calculator.evaluatePreview("123456789 * 987654321"))
        #expect(preview.result == "121932631112635269")
        let drawn = String(preview.attributedResult.characters)
        #expect(drawn.hasPrefix("≈"), "drawn as \(drawn)")
        #expect(!drawn.contains("121932631112635269"))
    }

    @Test(arguments: [("1 second second", "1 second^2"), ("1 lightyear / second", "1 lightyear/second"), ("90 minutes in hours", "1.5 hours")])
    func aUnitWrittenOutStaysAWord(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: [
        ("200 + 10%", "220"), ("200 - 10%", "180"), ("200 * 15%", "30"), ("15% * 200", "30"), ("100 + 50 + 10%", "165"),
        ("50 kg + 10%", "55 kg"), ("15% of 200", "30"),
        ("50% + 50%", "100%"), ("10%", "10%"),
        ("100 + 5 * 10%", "100.5"), ("100 - 50 * 10%", "95"), ("(100 + 5) * 10%", "10.5"), ("2 * (3 + 1) * 50%", "4"), ("1e-1 * 50%", "0.05"),
        ("5 km + 2 km * 10%", "5.2 km"), ("cos -0 * 10%", "0.1"),
    ])
    func aPercentageIsOfWhatStandsBesideIt(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: [
        ("100 f to c", "≈ 37.7777777778 °C"), ("37 c to f", "98.6 °F"), ("0 C in K", "273.15 K"), ("300 k to c", "26.85 °C"),
        ("5 ft 10 in to cm", "177.8 cm"), ("5 feet 10 inches to cm", "177.8 cm"), ("6ft 0in to m", "1.8288 m"), ("6 foot 4 in cm", "193.04 cm"),
        ("5 ft 10 in", "≈ 5.8333333333 ft"),
    ])
    func aTemperatureByItsLetterAndAHeightInFeetAndInchesConvert(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test(arguments: [
        ("today + 3 days", "Friday, 9 October 2026"), ("tomorrow + 1 day", "Thursday, 8 October 2026"),
        ("yesterday - 1 week", "Monday, 28 September 2026"), ("Today + 30 days", "Thursday, 5 November 2026"),
        ("today", "Tuesday, 6 October 2026"), ("Tomorrow ", "Wednesday, 7 October 2026"), ("yesterday", "Monday, 5 October 2026"),
    ])
    func todayIsTheDayItIs(typed: String, answer: String) throws {
        let noon = try #require(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 10, day: 6, hour: 12)))
        #expect(Calculator(now: { noon }).evaluatePreview(typed)?.result == answer)
    }

    @Test func moneyIsRefusedInSoManyWords() {
        let preview = calculator.evaluatePreview("10 usd to eur")
        #expect(preview?.result == "")
        #expect(preview?.error == "To convert money, switch on exchange rates in Settings, Privacy.")
    }

    @Test(arguments: ["4k", "4 K", "8k", "7 eleven", "20 twenty", "9 nine nine"])
    func aNumberWithALetterOrSpelledOutNumbersIsAName(typed: String) {
        #expect(calculator.evaluatePreview(typed) == nil)
    }

    @Test(arguments: [("5 million", "5000000"), ("2 dozen", "24"), ("3 hundred", "300")])
    func aNumberWithAMultiplierIsStillASum(typed: String, answer: String) {
        #expect(calculator.evaluatePreview(typed)?.result == answer)
    }

    @Test func indiaGroupsTheFirstThreeDigitsThenPairs() throws {
        let india = Locale(identifier: "en_IN")
        #expect(CalculatorFormatter.formatString("475000 + 525002", locale: india) == "4,75,000 + 5,25,002")
        #expect(CalculatorFormatter.grouped("1234567.89", locale: india) == "12,34,567.89")
        #expect(CalculatorFormatter.grouped("1000", locale: india) == "1,000")
        #expect(CalculatorFormatter.grouped("1000002", locale: Locale(identifier: "en_US")) == "1,000,002")
        #expect(CalculatorFormatter.grouped("-12345", locale: india) == "-12,345")
        #expect(CalculatorFormatter.grouped("−1234567.5", locale: india) == "−12,34,567.5")
        let sum = try #require(calculator.evaluatePreview("475000 + 525002"))
        #expect(String(CalculatorFormatter.formatResult(spans: sum.spans, locale: india).characters) == "10,00,002")
        let negative = try #require(calculator.evaluatePreview("525002 - 1525004"))
        let drawn = String(CalculatorFormatter.formatResult(spans: negative.spans, locale: india).characters)
        #expect(drawn.hasSuffix("10,00,002") && drawn.count == "-10,00,002".count, "\(drawn)")
    }
}
