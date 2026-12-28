//
//  ExtensionStore+Catalog.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

import Foundation
import HTTPTypesFoundation

/// Where the store's list of names comes from: the copy kept on this Mac, and GitHub.
extension ExtensionStore {
    /// The names as they were last fetched, kept however old they are: an old list is better than none.
    nonisolated struct SavedCatalog: Codable {
        private static let lifetime: TimeInterval = 24 * 3600

        /// Seconds since 1970.
        let fetchedAt: Double
        let names: [String]

        var isFresh: Bool {
            Date().timeIntervalSince1970 - fetchedAt < Self.lifetime
        }
    }

    /// Reads one address, with GitHub's API headers when it is the API. An answer that is not a success
    /// is an error, so a missing file is never taken for its contents.
    @concurrent
    static nonisolated func download(_ url: URL) async throws -> Data {
        let request = url.host == "api.github.com" ? apiRequest(url: url) : HTTPRequest(url: url)
        let (data, response) = try await URLSession.shared.data(for: request)
        if let failure = failure(in: response) {
            throw failure
        }
        return data
    }

    static nonisolated func apiRequest(url: URL) -> HTTPRequest {
        HTTPRequest(url: url, headerFields: [.userAgent: "Floe", .accept: "application/vnd.github+json"])
    }

    /// Why an answer holds nothing to read, or nil when it is a success. GitHub answers 60 requests an hour for
    /// each address on the internet, and says in the answer that refuses when it starts again.
    static nonisolated func failure(in response: HTTPResponse) -> (any Error)? {
        guard response.status.kind != .successful else { return nil }
        let isLimited = response.status == .tooManyRequests
            || (response.status == .forbidden && header("x-ratelimit-remaining", in: response) == "0")
        guard isLimited else { return URLError(.badServerResponse) }
        guard let reset = header("x-ratelimit-reset", in: response).flatMap(TimeInterval.init) else {
            return StoreFailure(message: String(localized: "GitHub is limiting how often Floe asks. Try again in an hour.", bundle: .floe))
        }
        let time = Date(timeIntervalSince1970: reset).formatted(date: .omitted, time: .shortened)
        return StoreFailure(message: String(localized: "GitHub is limiting how often Floe asks. Try again after \(time).", bundle: .floe, comment: "The placeholder is a time of day, such as 3:40 PM."))
    }

    private static nonisolated func header(_ name: String, in response: HTTPResponse) -> String? {
        HTTPField.Name(name).flatMap { response.headerFields[$0] }
    }

    /// The extensions' names, asked for in one request.
    static nonisolated func fetchNames(_ fetch: @Sendable (URL) async throws -> Data) async throws -> [String] {
        guard let url = URL(string: "\(repoAPI)/git/trees/main:extensions") else { throw URLError(.badURL) }
        return try await names(in: fetch(url))
    }

    /// The folders in GitHub's answer to "what is in this folder".
    static nonisolated func names(in data: Data) throws -> [String] {
        guard let list = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = list["tree"] as? [[String: Any]], !entries.isEmpty
        else {
            throw StoreFailure(message: String(localized: "Could not list the extensions in the Raycast repository.", bundle: .floe))
        }
        return entries
            .filter { ($0["type"] as? String) == "tree" }
            .compactMap { $0["path"] as? String }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}
