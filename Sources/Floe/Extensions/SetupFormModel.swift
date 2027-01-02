//
//  SetupFormModel.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation

/// Fields to fill in before a command or script can run: required preferences, or arguments.
struct SetupRequest {
    enum Kind { case preferences, arguments }

    enum Target {
        case command(ExtensionCommand)
        case script(ScriptCommand)
    }

    let target: Target
    let kind: Kind
    let fields: [FieldSpec]
    /// Set when the form stands in for a sign-in Floe cannot do: every field is then needed, required or not.
    var provider: String?
    /// What the command was run with: kept for running it again once the preferences are filled in, and where an
    /// arguments form starts.
    var arguments: [String: Any]?

    init(command: ExtensionCommand, kind: Kind, fields: [FieldSpec], provider: String? = nil, arguments: [String: Any]? = nil) {
        target = .command(command)
        self.kind = kind
        self.fields = fields
        self.provider = provider
        self.arguments = arguments
    }

    init(script: ScriptCommand, arguments: [String: Any]? = nil) {
        target = .script(script)
        kind = .arguments
        fields = script.argumentFields
        self.arguments = arguments
    }

    var id: String {
        switch target {
        case let .command(command): command.id
        case let .script(script): script.id
        }
    }

    var title: String {
        switch target {
        case let .command(command): command.title
        case let .script(script): script.title
        }
    }

    var icon: String? {
        switch target {
        case let .command(command): command.icon
        case let .script(script): script.icon
        }
    }

    var assetsPath: String {
        switch target {
        case let .command(command): command.assetsPath
        case .script: ""
        }
    }

    /// The fields left empty that the command cannot run without.
    func missing(in texts: [String: String]) -> [FieldSpec] {
        provider == nil ? FieldValues.missing(fields, texts: texts) : fields.filter { (texts[$0.name] ?? "").isEmpty }
    }

    /// The fields among `declared` that this form asked for, so saving leaves every other stored value alone.
    func asked(of declared: [FieldSpec]) -> [FieldSpec] {
        declared.filter { field in fields.contains { $0.name == field.name } }
    }
}

/// What is typed into a setup form, and what is wrong with it. Which form is showing is the launcher model's.
final class SetupFormModel: ObservableObject {
    /// Field values for the form on screen, as text; checkboxes are "true" or "false".
    @Published var values: [String: String] = [:]
    @Published private(set) var error: String?
    /// Incremented each time a form starts so the view re-focuses the first field when one form replaces another.
    @Published private(set) var session = 0
    /// The first required field left empty on the last submit attempt, so the view can focus it.
    @Published private(set) var missingField: String?
    /// Incremented on each failed validation so repeated submits re-focus `missingField`.
    @Published private(set) var validationFailure = 0

    /// Starts a form on what is stored for its fields or what the command was run with, or on their defaults.
    func begin(_ request: SetupRequest) {
        var values: [String: String] = [:]
        for field in request.fields {
            let stored: Any?
            if case let .command(command) = request.target, request.kind == .preferences {
                let scope = command.commandPreferences.contains { $0.name == field.name } ? command : nil
                stored = PreferenceStore.value(field, extensionName: command.extensionName, command: scope)
            } else {
                stored = request.arguments?[field.name]
            }
            values[field.name] = FieldValues.initialText(for: field, stored: stored)
        }
        self.values = values
        error = nil
        missingField = nil
        session += 1
    }

    /// The typed values once every required field is filled in. Otherwise nil, and `error` names what is missing.
    func validated(for request: SetupRequest) -> [String: Any]? {
        let missing = request.missing(in: values)
        guard missing.isEmpty else {
            error = String(localized: "Fill in \(missing.map(\.displayTitle).joined(separator: ", ")).", bundle: .floe, comment: "The placeholder is a list of the names of the fields left empty.")
            missingField = missing.first?.name
            validationFailure += 1
            return nil
        }
        missingField = nil
        return FieldValues.typed(values, fields: request.fields)
    }
}
