//
//  OpencodeTextStream.swift
//  Project: Droppy Code
//
//  Copyright (Droppy Code) © 2026 Jordy Spruit
//  Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
//  Licensed under the GNU AGPLv3
//
//  Floe changes © 2026 René Jiménez, under the same license.
//
//  Ported to Floe from Droppy Code's Services/MCP/MCPSessionOverrides.swift, and modified: what is
//  kept is handing opencode its configuration through OPENCODE_CONFIG_CONTENT. Droppy Code passes
//  MCP servers that way for a whole agent session over ACP; Floe passes an agent that may use no
//  tool, for one prompt and one answer from `opencode run`, and reads that command's JSON lines.

import Foundation

/// One prompt, answered by the `opencode` command line tool with no tools and no project.
nonisolated enum OpencodeTextStream {
    typealias Event = ToolTextStream.Event

    /// The agent Floe defines for the run. opencode's own default agent may edit files and run commands.
    static let agent = "floe-answer"

    static let timeout: TimeInterval = 180

    /// The major version Floe runs when opencode does not say which it is: the one Homebrew installs.
    static let currentVersion = 2

    static func launch(executable: URL, model: String?, in folder: URL, environment base: [String: String], version: Int) -> ToolTextStream.Launch {
        ToolTextStream.Launch(
            executable: executable,
            arguments: arguments(model: model, directory: folder, version: version),
            directory: folder,
            environment: environment(base, in: folder),
            timeout: timeout
        )
    }

    /// One message from standard input, as JSON lines. The folder is an empty one, so there is no project to read.
    /// opencode 2 no longer takes --pure and --dir, and sends a run to a background server it keeps, which never reads
    /// the configuration Floe passes; the run gets a server of its own, and takes its folder from PWD.
    static func arguments(model: String?, directory: URL, version: Int = currentVersion) -> [String] {
        let run = if version < 2 {
            ["run", "--pure", "--agent", agent, "--format", "json", "--title", "Floe", "--dir", directory.path]
        } else {
            ["run", "--standalone", "--agent", agent, "--format", "json", "--title", "Floe"]
        }
        return run + (model.map { ["--model", $0] } ?? [])
    }

    /// The major version in what opencode --version prints, as "opencode v2.4.2" or "1.18.34". Nil for what does not read.
    static func majorVersion(in output: String) -> Int? {
        guard let last = output.split(whereSeparator: \.isWhitespace).last else { return nil }
        let number = last.hasPrefix("v") ? last.dropFirst() : last
        return number.split(separator: ".").first.flatMap { Int($0) }
    }

    /// The major version of the opencode at executable, or currentVersion when it does not answer.
    static func majorVersion(of executable: URL, in directory: URL, environment: [String: String]) async -> Int {
        let result = try? await Shell.run(executable, ["--version"], in: directory, environment: environment, timeout: 30)
        return result.flatMap { $0.succeeded ? majorVersion(in: $0.trimmedOutput) : nil } ?? currentVersion
    }

    /// The agent, as opencode's configuration: a short prompt in place of its coding one, and every permission denied.
    static var configuration: String {
        let agent: [String: Any] = [
            "mode": "primary",
            "description": "Answers one question for Floe, with no tools",
            "prompt": TextGeneration.instructions,
            "permission": ["*": "deny"],
        ]
        let root: [String: Any] = ["$schema": "https://opencode.ai/config.json", "agent": [Self.agent: agent]]
        let data = (try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])) ?? Data()
        // swiftlint:disable:next optional_data_string_conversion
        return String(decoding: data, as: UTF8.self)
    }

    /// The tool's environment for the run, on top of the login shell's.
    static func environment(_ base: [String: String], in directory: URL) -> [String: String] {
        var environment = base
        environment["OPENCODE_CONFIG_CONTENT"] = configuration
        // opencode 2 runs in the folder PWD names, not the one it is started in.
        environment["PWD"] = directory.path
        // Denied for every agent too: opencode 1 falls back to its default agent when it cannot find the one named.
        // opencode 2 stops with an error instead, and does not read this.
        environment["OPENCODE_PERMISSION"] = #"{"*":"deny"}"#
        // opencode run has no option to leave a session unsaved; a database in memory is gone when it exits.
        environment["OPENCODE_DB"] = ":memory:"
        // Without these it loads the instructions and skills written for Claude Code and for other agents.
        environment["OPENCODE_DISABLE_CLAUDE_CODE"] = "1"
        environment["OPENCODE_DISABLE_EXTERNAL_SKILLS"] = "1"
        environment["OPENCODE_DISABLE_AUTOUPDATE"] = "1"
        return environment
    }

    /// Nil for a line that carries nothing to show: a step's start or finish, or anything that is not JSON.
    static func event(in line: String) -> Event? {
        guard let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { return nil }
        let part = message["part"] as? [String: Any]
        if part?["type"] as? String == "tool" {
            return .stop(String(localized: "opencode tried to use a tool, which Floe does not allow, so it was stopped. Choose another tool under Settings › AI.", bundle: .floe, comment: "The word opencode is the name of a command and stays as written."))
        }
        switch message["type"] as? String {
        case "text":
            // opencode prints a text part once it is complete, so an answer arrives in one piece.
            guard let text = part?["text"] as? String, !text.isEmpty else { return nil }
            return .text(text)
        case "error":
            let error = message["error"] as? [String: Any]
            // opencode 1 puts the message under data, opencode 2 beside the error's type.
            let text = (error?["data"] as? [String: Any])?["message"] as? String ?? error?["message"] as? String ?? error?["name"] as? String
            return .failure(text.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "opencode stopped before finishing.", bundle: .floe, comment: "The word opencode is the name of a command and stays as written."))
        default:
            return nil
        }
    }
}
