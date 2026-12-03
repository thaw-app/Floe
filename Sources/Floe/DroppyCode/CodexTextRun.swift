//
//  CodexTextRun.swift
//  Project: Droppy Code
//
//  Copyright (Droppy Code) © 2026 Jordy Spruit
//  Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
//  Licensed under the GNU AGPLv3
//
//  Floe changes © 2026 René Jiménez, under the same license.
//
//  Ported to Floe from Droppy Code's Services/Providers/TextGeneration.swift, and modified: the
//  codex part of TextGeneration.swift, kept in a file of its own, runs with its tools, web search,
//  memories, MCP servers and approval escalations turned off, and an optional model.

import Foundation

/// One prompt, answered by the codex command line tool with no tools. Its standard output carries the
/// whole session, so it writes its last message to a file, which is the answer.
nonisolated enum CodexTextRun {
    static let timeout: TimeInterval = 180

    /// The file codex writes its last message to, in the folder it runs in.
    static func answerFile(in folder: URL) -> URL {
        folder.appendingPathComponent("answer.txt")
    }

    /// The answer it wrote, without the space around it; empty when it wrote none.
    static func answer(in folder: URL) -> String {
        ((try? String(contentsOf: answerFile(in: folder), encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The prompt comes from standard input. mcpServers are the user's own servers, each turned off by name.
    static func arguments(model: String?, output: URL, mcpServers: [String] = []) -> [String] {
        ["exec", "--ephemeral", "--skip-git-repo-check", "-s", "read-only"]
            + (model.map { ["--model", $0] } ?? [])
            + ["--config", "model_reasoning_effort=\"low\""] + toolsOff
            + mcpServers.flatMap { ["--config", "mcp_servers.\($0).enabled=false"] }
            + ["--output-last-message", output.path, "-"]
    }

    static func launch(executable: URL, model: String?, in folder: URL, environment: [String: String], mcpServers: [String]) -> ToolTextStream.Launch {
        ToolTextStream.Launch(
            executable: executable,
            arguments: arguments(model: model, output: answerFile(in: folder), mcpServers: mcpServers),
            directory: folder,
            environment: environment,
            timeout: timeout
        )
    }

    /// Codex has no switch for no tools: these turn off its commands, its plugins, what drives the Mac, the image
    /// viewer that reads a file by path, web search, other agents and the saved memories. With approvals never asked,
    /// a command the user once allowed outside the sandbox cannot be escalated to either.
    /// The user's own MCP servers are turned off by name, from servers(in:).
    static let toolsOff = [
        "features.shell_tool=false", "features.unified_exec=false", "features.plugins=false",
        "features.apps=false", "features.browser_use=false", "features.computer_use=false",
        "features.view_image=false", "features.multi_agent=false", "features.multi_agent_v2=false", "agents.enabled=false",
        "features.image_generation=false",
        "web_search=\"disabled\"", "memories.use_memories=false", "approval_policy=\"never\"",
    ].flatMap { ["--config", $0] }

    /// The MCP servers in codex mcp list --json, or nil when a name cannot be written as a bare key in --config:
    /// a server Floe cannot turn off would stay on for the answer.
    static func servers(in listing: Data) -> [String]? {
        guard let servers = try? JSONSerialization.jsonObject(with: listing) as? [[String: Any]] else { return nil }
        let names = servers.compactMap { $0["name"] as? String }
        let bare = names.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") } }
        return names.count == servers.count && bare ? names : nil
    }

    /// The oldest Codex seen to keep a server turned off in codex exec, checked with a server that marks its start.
    /// An older one may list a server as off and start it anyway.
    static let keepsServersOffSince = [0, 157, 1]

    /// Whether codex --version, as "codex-cli 0.157.1", is at least keepsServersOffSince. False for what does not read.
    static func keepsServersOff(version: String) -> Bool {
        guard let number = version.split(separator: " ").last else { return false }
        let parts = number.split(separator: ".").map { Int($0) }
        guard parts.count == 3, parts.allSatisfy({ $0 != nil }) else { return false }
        return parts.compactMap(\.self).lexicographicallyPrecedes(keepsServersOffSince) == false
    }

    /// The MCP servers this Codex would start, read from it before the answer so each can be turned off.
    /// Throws when they cannot be read, or when this Codex is too old to keep them off, rather than answer with them on.
    static func servers(of executable: URL, in directory: URL, environment: [String: String]) async throws -> [String] {
        let version = try await Shell.run(executable, ["--version"], in: directory, environment: environment, timeout: 30)
        guard version.succeeded, keepsServersOff(version: version.trimmedOutput) else {
            throw ShellError(String(localized: "Codex can't answer: update it to 0.157.1 or later, which keeps its MCP servers off.", bundle: .floe))
        }
        let listing = try await Shell.run(executable, ["mcp", "list", "--json"] + toolsOff, in: directory, environment: environment, timeout: 30)
        guard listing.succeeded, let names = servers(in: Data(listing.trimmedOutput.utf8)) else {
            throw ShellError(String(localized: "Codex can't answer: Floe couldn't turn off its MCP servers.", bundle: .floe))
        }
        return names
    }
}
