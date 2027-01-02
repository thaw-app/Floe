//
//  ScriptArguments.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// The input control for a script argument, as `@raycast.argument1` … `@raycast.argument3` declare `type`.
nonisolated enum ScriptArgumentType: String, Sendable, Hashable {
    case text
    case password
    case dropdown
}

/// One choice in a dropdown script argument (`data: [{"title": ..., "value": ...}]`).
nonisolated struct ScriptArgumentOption: Sendable, Hashable {
    let title: String
    let value: String
}

/// One declared argument (`@raycast.argument1` … `@raycast.argument3`), as JSON.
nonisolated struct ScriptArgument: Sendable, Hashable {
    let placeholder: String
    let optional: Bool
    var type: ScriptArgumentType = .text
    var percentEncoded = false
    var data: [ScriptArgumentOption] = []
}

nonisolated extension ScriptCommand {
    /// Whether any declared argument is a password field.
    var hasPasswordArgument: Bool {
        arguments.contains { $0.type == .password }
    }

    /// Declared arguments mapped to setup form fields (`argument1` … `argument3`).
    var argumentFields: [FieldSpec] {
        arguments.enumerated().map { index, argument in
            FieldSpec(
                name: Self.argumentFieldName(at: index),
                title: argument.placeholder,
                type: argument.type.rawValue,
                required: !argument.optional,
                placeholder: argument.placeholder,
                options: Self.dropdownOptions(for: argument)
            )
        }
    }

    /// Whether any declared required argument is missing or empty in `provided`.
    func isMissingRequiredArguments(in provided: [String]) -> Bool {
        arguments.enumerated().contains { index, argument in
            !argument.optional && (index >= provided.count || provided[index].isEmpty)
        }
    }

    /// Positional strings keyed by form field name (`argument1` …) for pre-filling the setup form.
    func argumentValues(from provided: [String]) -> [String: Any] {
        var values: [String: Any] = [:]
        for index in arguments.indices where index < provided.count {
            if let value = Self.initialValue(provided[index], for: arguments[index]) {
                values[Self.argumentFieldName(at: index)] = value
            }
        }
        return values
    }

    /// Positional `argv` from setup form values, keeping empty strings for skipped earlier optional
    /// arguments so later values keep their declared positions, and dropping trailing empties.
    func argv(from values: [String: Any]) -> [String] {
        var positional = arguments.indices.map { index in
            values[Self.argumentFieldName(at: index)] as? String ?? ""
        }
        while positional.last?.isEmpty == true {
            positional.removeLast()
        }
        return positional
    }

    /// Resolves typed dropdown values (matching by `value` or case-insensitive `title`). Returns `nil` when any
    /// non-empty dropdown argument matches no declared option, so the launcher opens the setup form instead.
    func resolvedArguments(_ provided: [String]) -> [String]? {
        var resolved = provided
        for index in arguments.indices where index < provided.count {
            let argument = arguments[index]
            guard argument.type == .dropdown, !provided[index].isEmpty else { continue }
            guard let matched = Self.initialValue(provided[index], for: argument) else { return nil }
            resolved[index] = matched
        }
        return resolved
    }

    /// Percent-encodes each argument whose declaration sets `percentEncoded: true`.
    func encodedArguments(_ provided: [String]) -> [String] {
        provided.enumerated().map { index, value in
            guard arguments.indices.contains(index), arguments[index].percentEncoded, !value.isEmpty else {
                return value
            }
            return LinkText.escaped(value)
        }
    }

    /// Parses one `@raycast.argument1` … `@raycast.argument3` JSON string.
    static func parseArgument(_ raw: String) -> ScriptArgument? {
        guard let json = parseArgumentJSON(raw),
              let placeholder = json["placeholder"] as? String, !placeholder.isEmpty,
              let type = parseArgumentType(in: json),
              let options = parseArgumentOptions(for: type, raw: json["data"])
        else {
            return nil
        }
        return ScriptArgument(
            placeholder: placeholder,
            optional: (json["optional"] as? Bool) ?? false,
            type: type,
            percentEncoded: (json["percentEncoded"] as? Bool) ?? false,
            data: options
        )
    }

    private static func parseArgumentJSON(_ raw: String) -> [String: Any]? {
        guard let data = raw.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// Reads `type` (`text`, `password`, `dropdown`), defaulting to `text`, and maps deprecated `secure: true` to `password`.
    private static func parseArgumentType(in json: [String: Any]) -> ScriptArgumentType? {
        let base: ScriptArgumentType
        if let rawType = json["type"] {
            guard let name = rawType as? String, let parsed = ScriptArgumentType(rawValue: name) else { return nil }
            base = parsed
        } else {
            base = .text
        }
        if base == .text, (json["secure"] as? Bool) == true {
            return .password
        }
        return base
    }

    /// Parses dropdown `data` entries, requiring non-empty titles and string values and keeping the first entry per value.
    private static func parseArgumentOptions(for type: ScriptArgumentType, raw: Any?) -> [ScriptArgumentOption]? {
        guard type == .dropdown else { return [] }
        guard let items = raw as? [[String: Any]], !items.isEmpty else { return nil }
        var seen: Set<String> = []
        var options: [ScriptArgumentOption] = []
        for item in items {
            guard let title = item["title"] as? String, !title.isEmpty,
                  let value = item["value"] as? String
            else {
                return nil
            }
            if seen.insert(value).inserted {
                options.append(ScriptArgumentOption(title: title, value: value))
            }
        }
        return options
    }

    private static func dropdownOptions(for argument: ScriptArgument) -> [(title: String, value: String)] {
        guard argument.type == .dropdown else { return [] }
        var options: [(title: String, value: String)] = argument.data.map { ($0.title, $0.value) }
        guard argument.optional else { return options }
        if let emptyIndex = argument.data.firstIndex(where: \.value.isEmpty) {
            let empty = options.remove(at: emptyIndex)
            options.insert(empty, at: 0)
        } else {
            options.insert((String(localized: "None", bundle: .floe), ""), at: 0)
        }
        return options
    }

    /// Keeps a pre-filled value for a dropdown only when it matches one of its options by value or title.
    private static func initialValue(_ text: String, for argument: ScriptArgument) -> String? {
        guard argument.type == .dropdown else { return text }
        if let byValue = argument.data.first(where: { $0.value == text }) {
            return byValue.value
        }
        if let byTitle = argument.data.first(where: { $0.title.caseInsensitiveCompare(text) == .orderedSame }) {
            return byTitle.value
        }
        return nil
    }

    private static func argumentFieldName(at index: Int) -> String {
        "argument\(index + 1)"
    }
}
