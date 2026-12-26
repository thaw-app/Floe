//
//  CalculatorUnitKind.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// What a unit measures, for the error that says why two units do not convert.
nonisolated enum CalculatorUnitKind: CaseIterable {
    case power, energy, mass, length, area, volume, time, temperature, speed, pressure, digitalStorage, voltage, current, resistance, frequency

    /// The kind of the unit a text ends with. Nil when its last word is no unit Floe has a name for.
    init?(ofUnitIn text: String) {
        // The Greek letter mu is typed for the micro sign, which is the one the units are listed with.
        let written = text.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "\u{3BC}", with: "\u{B5}")
        // A match starts only where a word does, or a long word is scanned again from each of its letters.
        let unit = written.range(of: #"(?<![a-z°µω])[a-z°µω]+(\s*[/⁄]\s*[a-z°µω]+)*$"#, options: .regularExpression).map { written[$0].filter { !$0.isWhitespace } } ?? written
        guard let kind = Self.byUnit[unit] else { return nil }
        self = kind
    }

    private static let byUnit = Dictionary(uniqueKeysWithValues: allCases.flatMap { kind in kind.units.map { ($0, kind) } })

    /// The units of this kind, in lowercase, as they are typed.
    var units: [String] {
        switch self {
        case .power: ["w", "kw", "mw", "gw", "hp"]
        case .energy: ["j", "kj", "mj", "gj", "cal", "kcal", "wh", "kwh", "mwh", "ev", "btu"]
        case .mass: ["g", "kg", "mg", "ug", "µg", "lb", "lbs", "oz", "t", "ton", "tons", "tonne", "tonnes", "st", "stone"]
        case .length: ["m", "km", "cm", "mm", "um", "µm", "nm", "pm", "mi", "mile", "miles", "yd", "yard", "yards", "ft", "foot", "feet", "in", "inch", "inches"]
        case .area: ["sqm", "sqft", "acre", "acres", "ha", "hectare", "hectares"]
        case .volume: ["l", "ml", "cl", "dl", "gal", "gallon", "gallons", "qt", "pt", "cup", "cups", "tbsp", "tsp", "floz"]
        case .time: ["s", "sec", "second", "seconds", "min", "minute", "minutes", "h", "hr", "hour", "hours", "d", "day", "days", "wk", "week", "weeks", "yr", "year", "years", "ms", "us", "ns"]
        case .temperature: ["c", "f", "k", "celsius", "fahrenheit", "kelvin", "°c", "°f"]
        case .speed: ["kph", "kmh", "mph", "mps", "knot", "knots", "km/h", "km⁄h", "m/s", "m⁄s", "mi/h", "mi⁄h", "ft/s", "ft⁄s"]
        case .pressure: ["pa", "kpa", "mpa", "bar", "mbar", "psi", "atm", "torr"]
        case .digitalStorage: ["b", "kb", "mb", "gb", "tb", "pb", "kib", "mib", "gib", "tib", "bit", "kbit", "mbit", "gbit", "byte", "bytes"]
        case .voltage: ["v", "kv", "mv"]
        case .current: ["a", "ma", "ka"]
        case .resistance: ["ohm", "ohms", "ω", "kω", "mω"]
        case .frequency: ["hz", "khz", "mhz", "ghz"]
        }
    }

    var name: String {
        switch self {
        case .power: String(localized: "Power", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .energy: String(localized: "Energy", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .mass: String(localized: "Mass", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .length: String(localized: "Length", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .area: String(localized: "Area", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .volume: String(localized: "Volume", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .time: String(localized: "Time", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .temperature: String(localized: "Temperature", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .speed: String(localized: "Speed", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .pressure: String(localized: "Pressure", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .digitalStorage: String(localized: "Digital Storage", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .voltage: String(localized: "Voltage", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .current: String(localized: "Current", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .resistance: String(localized: "Resistance", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        case .frequency: String(localized: "Frequency", bundle: .floe, comment: "A kind of unit, named in a calculator error.")
        }
    }
}
