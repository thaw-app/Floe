//
//  ExtensionAISource.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import SwiftUI
import ThawUI

nonisolated extension AIAnswer {
    /// The extension whose `AI.ask` is being answered; nil for Ask AI, which uses the choice on the AI page.
    @TaskLocal static var askingExtension: String?

    /// The source for one extension: the one it is pinned to, else the one chosen on the AI page.
    static func source(for extensionName: String?, pinned: [String: AISource], general: AISource) -> AISource {
        extensionName.flatMap { pinned[$0] } ?? general
    }

    /// The choice for one extension. A pinned API is the one set up on the AI page: there is one address and one key.
    @MainActor
    static func configured(for extensionName: String?, _ settings: AppSettings = .shared) -> Choice {
        let source = source(for: extensionName, pinned: settings.aiSourceByExtension, general: settings.aiSource)
        return choice(source: source, baseURL: settings.aiBaseURL, model: settings.aiModel) {
            AIKeys.keychain.key(for: settings.aiBaseURL)
        }
    }

    /// Whether one extension, or Ask AI for nil, should be told AI is there: AI is on, the source it would use can
    /// answer, and the "only on this Mac" switch allows that source.
    @MainActor
    static func isAvailable(for extensionName: String?, _ settings: AppSettings = .shared) -> Bool {
        settings.aiEnabled && isAvailable(
            choice: configured(for: extensionName, settings),
            localOnly: settings.aiOnThisMacOnly,
            toolInstalled: { AIEngine.isAvailable },
            appleIntelligenceReady: { AppleIntelligence.problem == nil }
        )
    }

    /// What a request is answered with, read from the settings when it is asked: the source for the extension, or
    /// Ask AI's for nil, whether only this Mac's AI may answer, and whether AI is on.
    struct RequestSettings: Sendable {
        let choice: Choice
        let localOnly: Bool
        let isOn: Bool
    }

    @MainActor
    static func requestSettings(for extensionName: String?, _ settings: AppSettings = .shared) -> RequestSettings {
        RequestSettings(choice: configured(for: extensionName, settings), localOnly: settings.aiOnThisMacOnly, isOn: settings.aiEnabled)
    }
}

/// On an extension's settings page: the AI source its questions go to, when it is not the one on the AI page.
struct ExtensionAISourcePicker: View {
    @ObservedObject var settings: AppSettings
    let extensionName: String

    var body: some View {
        ThawPicker(selection: Binding(
            get: { settings.aiSourceByExtension[extensionName] },
            set: { settings.aiSourceByExtension[extensionName] = $0 }
        )) {
            Text("The source chosen on the AI page").tag(AISource?.none)
            Divider()
            Text("The command line tool set up on the AI page").tag(AISource?.some(.tools))
            Text("The API set up on the AI page").tag(AISource?.some(.api))
            Text("Apple Intelligence, on this Mac").tag(AISource?.some(.appleIntelligence))
        } label: {
            Text("Answer its AI requests with")
            Text("For an extension that handles private text, a source on this Mac keeps its questions here.")
        }
    }
}
