//
//  ExtensionStoreCatalogTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import HTTPTypesFoundation
import Testing

@MainActor
struct ExtensionStoreCatalogTests {
    private static let day: TimeInterval = 24 * 3600
    private static let listing = Data(#"{"tree":[{"path":"weather","type":"tree"},{"path":"README.md","type":"blob"},{"path":"Arc","type":"tree"}]}"#.utf8)

    private actor GitHub {
        private(set) var asked: [URL] = []
        private let answer: Result<Data, any Error>

        init(_ answer: Result<Data, any Error>) {
            self.answer = answer
        }

        func read(_ url: URL) throws -> Data {
            asked.append(url)
            return try answer.get()
        }
    }

    /// Runs the test with a list saved that long ago, or with none, and takes the file away again.
    private func withStore(
        savedAgo age: TimeInterval?,
        github: GitHub,
        _ test: (ExtensionStore, URL) async throws -> Void
    ) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-store-catalog-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("store-catalog.json")
        if let age {
            JSONFile.write(ExtensionStore.SavedCatalog(fetchedAt: Date().timeIntervalSince1970 - age, names: ["saved"]), to: file)
        }
        try await test(ExtensionStore(catalogFile: file) { try await github.read($0) }, file)
    }

    @Test func aListSavedTodayIsShownWithoutAskingGitHub() async throws {
        let github = GitHub(.success(Self.listing))
        try await withStore(savedAgo: 60, github: github) { store, _ in
            await store.loadCatalog()
            #expect(store.catalog.map(\.name) == ["saved"])
            #expect(await github.asked.isEmpty)
        }
    }

    @Test func anOldListIsReplacedByGitHubsAndSaved() async throws {
        let github = GitHub(.success(Self.listing))
        try await withStore(savedAgo: 2 * Self.day, github: github) { store, file in
            await store.loadCatalog()
            #expect(store.catalog.map(\.name) == ["Arc", "weather"], "only the folders, in order")
            #expect(await github.asked.count == 1)
            let saved = try #require(JSONFile.read(ExtensionStore.SavedCatalog.self, from: file))
            #expect(saved.names == ["Arc", "weather"])
            #expect(saved.isFresh)
        }
    }

    @Test func anOldListStaysWhenGitHubDoesNotAnswer() async throws {
        try await withStore(savedAgo: 30 * Self.day, github: GitHub(.failure(URLError(.notConnectedToInternet)))) { store, file in
            await store.loadCatalog()
            #expect(store.catalog.map(\.name) == ["saved"])
            #expect(store.error == nil, "the list is there, so nothing is wrong on the page")
            #expect(JSONFile.read(ExtensionStore.SavedCatalog.self, from: file)?.isFresh == false, "it is asked for again next time")
        }
    }

    @Test func withoutAListTheReasonIsShown() async throws {
        let failure = ExtensionStore.StoreFailure(message: "GitHub is limiting")
        try await withStore(savedAgo: nil, github: GitHub(.failure(failure))) { store, _ in
            await store.loadCatalog()
            #expect(store.catalog.isEmpty)
            #expect(store.error?.contains("GitHub is limiting") == true)
            #expect(!store.isLoading)
        }
    }

    @Test(arguments: [#"{"message":"API rate limit exceeded"}"#, #"{"tree":[]}"#, #"{"tree":[{"path":"README.md","type":"blob"}]}"#])
    func anAnswerWithoutExtensionsIsNotAList(answer: String) {
        #expect(throws: ExtensionStore.StoreFailure.self) { try ExtensionStore.names(in: Data(answer.utf8)) }
    }

    @Test func aRefusalForAskingTooOftenSaysWhenToTryAgain() throws {
        let reset = Date(timeIntervalSince1970: 1_798_501_926)
        let limited = try response(403, ["x-ratelimit-remaining": "0", "x-ratelimit-reset": "1798501926"])
        let message = try #require(ExtensionStore.failure(in: limited) as? ExtensionStore.StoreFailure).message
        #expect(message.contains(reset.formatted(date: .omitted, time: .shortened)))
        #expect(try ExtensionStore.failure(in: response(429)) is ExtensionStore.StoreFailure)
    }

    @Test func otherAnswersAreNotTakenForTheLimit() throws {
        #expect(try ExtensionStore.failure(in: response(200)) == nil)
        #expect(try ExtensionStore.failure(in: response(404)) is URLError)
        #expect(try ExtensionStore.failure(in: response(403, ["x-ratelimit-remaining": "12"])) is URLError)
    }

    private func response(_ status: Int, _ headers: [String: String] = [:]) throws -> HTTPResponse {
        var response = HTTPResponse(status: .init(code: status))
        for (name, value) in headers {
            try response.headerFields[#require(HTTPField.Name(name))] = value
        }
        return response
    }
}
