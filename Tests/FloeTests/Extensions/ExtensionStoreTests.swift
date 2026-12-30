//
//  ExtensionStoreTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import ImageIO
import Testing

struct ExtensionStoreTests {
    @Test func aManifestBecomesTheStoreDetails() {
        let details = ExtensionStore.parseDetails(name: "weather-test", manifest: [
            "title": "Weather",
            "description": "Forecasts",
            "author": ["name": "someone"],
            "icon": "assets/weather icon.png",
            "commands": [["name": "forecast", "title": "Forecast"], ["name": "refresh", "mode": "no-view"], ["title": "Nameless"]],
        ])
        #expect(details.title == "Weather")
        #expect(details.author == "someone")
        #expect(details.commands.map(\.name) == ["forecast", "refresh"])
        #expect(details.commands.map(\.mode) == ["view", "no-view"])
    }

    @Test func remoteIconNamesAreEncoded() {
        let url = ExtensionStore.iconURL(for: "weather-test-not-installed", icon: "assets/weather icon.png")
        #expect(url?.absoluteString.hasSuffix("/weather-test-not-installed/assets/weather%20icon.png") == true)
    }

    @Test(arguments: ["icon:Star", "https://example.com/i.png", "data:image/png;base64,AA", ""])
    func iconsThatAreNotFilesInTheRepositoryHaveNoURL(icon: String) {
        #expect(ExtensionStore.iconURL(for: "weather-test", icon: icon) == nil)
    }

    @Test func aToolThatSucceedsHandsBackWhatItPrinted() async throws {
        let output = try await ExtensionStore.runTool(executable: "/bin/sh", arguments: ["-c", "pwd; echo note >&2"], workingDirectory: URL(fileURLWithPath: "/usr"), context: "Listing failed")
        #expect(output.stdout == "/usr\n")
        #expect(output.stderr == "note\n")
    }

    @Test func aToolThatFailsReportsItsLastErrorLine() async {
        let failure = await #expect(throws: ExtensionStore.StoreFailure.self) {
            try await ExtensionStore.runTool(executable: "/bin/sh", arguments: ["-c", "echo out; echo first >&2; echo last >&2; echo >&2; exit 3"], context: "Clone failed")
        }
        #expect(failure?.message == "Clone failed: last")
    }

    @Test func aToolThatFailsQuietlyOnStderrReportsItsOutput() async {
        let failure = await #expect(throws: ExtensionStore.StoreFailure.self) {
            try await ExtensionStore.runTool(executable: "/bin/sh", arguments: ["-c", "echo said; exit 1"], context: "Clone failed")
        }
        #expect(failure?.message == "Clone failed: said")
    }

    @Test func aToolThatCannotStartFailsWithItsContext() async {
        let failure = await #expect(throws: ExtensionStore.StoreFailure.self) {
            try await ExtensionStore.runTool(executable: "/nonexistent/floe-tool", arguments: [], context: "Bun install failed")
        }
        #expect(failure?.message.hasPrefix("Bun install failed: ") == true)
        #expect(failure?.message.contains("/nonexistent/floe-tool") == true, "it says what could not start")
    }

    @Test func aManifestWithOnlyCommandNamesFallsBackToThem() {
        let details = ExtensionStore.parseDetails(name: "bare-test", manifest: ["commands": [["name": "run", "description": "Runs it"]]])
        #expect(details.name == "bare-test")
        #expect(details.title == "bare-test")
        #expect(details.description == nil)
        #expect(details.author == nil)
        #expect(details.iconURL == nil)
        #expect(details.commands == [StoreCommand(name: "run", title: "run", description: "Runs it", mode: "view")])
    }

    @Test func aManifestWithoutCommandsListsNone() {
        #expect(ExtensionStore.parseDetails(name: "bare-test", manifest: [:]).commands.isEmpty)
        #expect(ExtensionStore.parseDetails(name: "bare-test", manifest: ["commands": "forecast"]).commands.isEmpty)
    }

    @Test func theAuthorIsReadFromWhicheverShapeTheManifestUses() {
        #expect(ExtensionStore.parseDetails(name: "a", manifest: ["author": "someone", "owner": "a-team"]).author == "someone")
        #expect(ExtensionStore.parseDetails(name: "a", manifest: ["author": ["name": "someone"], "owner": "a-team"]).author == "someone")
        #expect(ExtensionStore.parseDetails(name: "a", manifest: ["owner": "a-team"]).author == "a-team")
        #expect(ExtensionStore.parseDetails(name: "a", manifest: ["author": ["email": "someone@example.com"], "owner": "a-team"]).author == nil, "an author without a name hides the owner")
        #expect(ExtensionStore.parseDetails(name: "a", manifest: ["author": 7]).author == nil)
    }

    @Test func theDetailsCarryTheIconsRemoteAddress() {
        let details = ExtensionStore.parseDetails(name: "weather-test-not-installed", manifest: ["description": "Forecasts", "icon": "icon.png"])
        #expect(details.description == "Forecasts")
        #expect(details.iconURL?.absoluteString == "https://raw.githubusercontent.com/raycast/extensions/main/extensions/weather-test-not-installed/assets/icon.png")
    }

    @Test func anIconInASubfolderIsFetchedByItsFileName() {
        let url = ExtensionStore.iconURL(for: "weather-test-not-installed", icon: "assets/dark/icon@2x.png")
        #expect(url?.absoluteString == "https://raw.githubusercontent.com/raycast/extensions/main/extensions/weather-test-not-installed/assets/icon@2x.png")
    }

    @Test func anIconThatIsNotTextHasNoURL() {
        #expect(ExtensionStore.iconURL(for: "weather-test", icon: nil) == nil)
        #expect(ExtensionStore.iconURL(for: "weather-test", icon: ["light": "a.png", "dark": "b.png"]) == nil)
    }

    @Test func listingsAndCommandsAreIdentifiedByName() {
        #expect(StoreListing(name: "weather").id == "weather")
        #expect(StoreCommand(name: "forecast", title: "Forecast", description: nil, mode: "view").id == "forecast")
    }

    @Test func aToolThatOnlyPrintsLeavesStderrEmpty() async throws {
        let output = try await ExtensionStore.runTool(executable: "/bin/echo", arguments: ["abc123"], context: "Could not read the repository commit")
        #expect(output.stdout == "abc123\n")
        #expect(output.stderr.isEmpty)
    }

    @Test(arguments: ["exit 1", "echo ' ' >&2; echo; exit 1"])
    func aToolThatFailsWithoutSayingWhyReportsAnUnknownError(script: String) async {
        let failure = await #expect(throws: ExtensionStore.StoreFailure.self) {
            try await ExtensionStore.runTool(executable: "/bin/sh", arguments: ["-c", script], context: "Checkout failed")
        }
        #expect(failure?.message == "Checkout failed: Unknown error")
    }

    @Test func aToolThatFailsReportsOnlyTheLastOfSeveralOutputLines() async {
        let failure = await #expect(throws: ExtensionStore.StoreFailure.self) {
            try await ExtensionStore.runTool(executable: "/bin/sh", arguments: ["-c", "printf 'one\\ntwo\\n\\n'; exit 2"], context: "Bun install failed")
        }
        #expect(failure?.message == "Bun install failed: two")
    }

    @Test func aToolThatPrintsMoreThanIsKeptFailsWithItsContext() async {
        let failure = await #expect(throws: ExtensionStore.StoreFailure.self) {
            try await ExtensionStore.runTool(executable: "/usr/bin/head", arguments: ["-c", "5000000", "/dev/zero"], context: "Clone failed")
        }
        #expect(failure?.message.hasPrefix("Clone failed: ") == true)
        #expect(failure?.message != "Clone failed: Unknown error")
    }

    @Test func whatIsRecordedAtInstallIsWhatAnUpdateCheckCompares() {
        let answer = Data(#"[{"sha":"folder-newest","commit":{}},{"sha":"folder-older"}]"#.utf8)
        #expect(ExtensionStore.newestCommit(in: answer) == "folder-newest")
        #expect(ExtensionStore.newestCommit(in: Data("[]".utf8)) == nil)
        #expect(ExtensionStore.newestCommit(in: Data(#"{"message":"API rate limit exceeded"}"#.utf8)) == nil)
        #expect(ExtensionStore.newestCommit(in: Data("not json".utf8)) == nil)

        #expect(ExtensionStore.revisionToRecord(folderCommit: "folder-newest", repositoryCommit: "repo-head") == "folder-newest", "the folder's commit, which is what the check asks GitHub for")
        #expect(ExtensionStore.revisionToRecord(folderCommit: nil, repositoryCommit: "repo-head") == "repo-head", "GitHub could not say: an update is offered once too often, never missed")
    }

    @MainActor @Test func anInstallRecordedTheOldWayIsRecognizedAsUpToDate() throws {
        #expect(ExtensionStore.isAtOrPast(in: Data(#"{"status":"ahead","ahead_by":412}"#.utf8)) == true, "the recorded commit came after the folder's newest change")
        #expect(ExtensionStore.isAtOrPast(in: Data(#"{"status":"identical"}"#.utf8)) == true)
        #expect(ExtensionStore.isAtOrPast(in: Data(#"{"status":"behind","behind_by":3}"#.utf8)) == false, "the folder changed since: a real update")
        #expect(ExtensionStore.isAtOrPast(in: Data(#"{"status":"diverged"}"#.utf8)) == false)
        #expect(ExtensionStore.isAtOrPast(in: Data(#"{"message":"Not Found"}"#.utf8)) == nil, "GitHub could not say, so no update is offered")

        let extensions = FileManager.default.temporaryDirectory.appendingPathComponent("floe-store-records-\(UUID().uuidString)")
        let folder = extensions.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: extensions) }
        let file = folder.appendingPathComponent(".floe-store.json")
        try Data(#"{"name":"notes","commit":"repo-head","installedAt":700000000}"#.utf8).write(to: file)
        ExtensionStore.record(commit: "folder-newest", for: "notes", in: extensions)
        let written = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        #expect(written["commit"] as? String == "folder-newest")
        #expect(written["installedAt"] as? Double == 700_000_000, "the day it was installed is kept")
        ExtensionStore.record(commit: "x", for: "not-installed", in: extensions)
        #expect(!FileManager.default.fileExists(atPath: extensions.appendingPathComponent("not-installed").path))
    }

    @MainActor @Test func aComparisonGitHubRefusesIsNotAnAnswer() async {
        let refusing = ExtensionStore { _ in throw URLError(.badServerResponse) }
        #expect(await refusing.holds("recorded", the: "latest") == nil)
        let answering = ExtensionStore { _ in Data(#"{"status":"behind"}"#.utf8) }
        #expect(await answering.holds("recorded", the: "latest") == false)
    }

    @MainActor @Test func aComparisonGitHubRefusesOffersNoUpdate() async throws {
        let extensions = FileManager.default.temporaryDirectory.appendingPathComponent("floe-store-refused-\(UUID().uuidString)")
        let folder = extensions.appendingPathComponent("notes")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: extensions) }
        try Data("{}".utf8).write(to: folder.appendingPathComponent("package.json"))
        try Data(#"{"name":"notes","commit":"repo-head","installedAt":700000000}"#.utf8).write(to: folder.appendingPathComponent(".floe-store.json"))
        let newest = Data(#"[{"sha":"folder-newest"}]"#.utf8)

        // GitHub names the folder's newest commit, and refuses to compare it with the recorded one.
        let refused = ExtensionStore { url in
            guard url.path.hasSuffix("/commits") else { throw URLError(.badServerResponse) }
            return newest
        }
        #expect(await refused.hasUpdate("notes", in: extensions) == nil)
        refused.updateCheck = { [refused] name in await refused.hasUpdate(name, in: extensions) }
        #expect(await refused.checkForUpdate("notes") == false)
        #expect(refused.updates.isEmpty)
        #expect(refused.unchecked == ["notes"], "whether it has one is not known")
        #expect(ExtensionStore.recordedCommit(for: "notes", in: extensions) == "repo-head", "and the record is left as it was")

        let answered = ExtensionStore { url in url.path.hasSuffix("/commits") ? newest : Data(#"{"status":"behind"}"#.utf8) }
        #expect(await answered.hasUpdate("notes", in: extensions) == true, "the same install with a comparison that says the folder changed")
    }

    @MainActor @Test func anExtensionThatWasNeverInstalledIsNotInstalledAndHasNoUpdate() async {
        let store = ExtensionStore()
        let name = "floe-tests-\(UUID().uuidString)"
        #expect(!store.isInstalled(name))
        #expect(await store.hasUpdate(name) == false, "nothing is asked of GitHub about an extension that is not installed")
        #expect(store.cachedDetails(for: name) == nil)
    }

    @MainActor @Test func removingAnExtensionThatIsNotThereChangesNothing() {
        let store = ExtensionStore()
        var reloads = 0
        store.onInstalled = { reloads += 1 }
        store.remove("floe-tests-\(UUID().uuidString)")
        #expect(reloads == 0)
        #expect(store.error == nil)
    }

    @MainActor @Test func aNewStoreHasNothingToShowAndNothingGoing() {
        let store = ExtensionStore()
        #expect(store.catalog.isEmpty)
        #expect(!store.isLoading)
        #expect(store.busy.isEmpty)
        #expect(store.error == nil)
    }

    /// Stands in for GitHub: counts what is asked for and answers a manifest, a screenshot listing or an icon's bytes.
    private actor Repository {
        private(set) var asked: [URL] = []

        func read(_ url: URL) -> Data {
            asked.append(url)
            if url.host == "api.github.com" {
                return Data(#"[{"name":"pass-1.png","type":"file"}]"#.utf8)
            }
            return url.lastPathComponent == "package.json" ? Data(#"{"title":"Proton Pass","icon":"icon.png"}"#.utf8) : Data("icon".utf8)
        }
    }

    @MainActor @Test func detailsAreAskedForOnceHoweverManyViewsWantThem() async {
        let repository = Repository()
        let store = ExtensionStore { await repository.read($0) }
        async let row = store.details(for: "proton-pass")
        async let pane = store.details(for: "proton-pass")
        let titles = await [row?.title, pane?.title]
        #expect(titles == ["Proton Pass", "Proton Pass"])
        #expect(await store.details(for: "proton-pass", after: .seconds(60))?.title == "Proton Pass", "what is known is not waited for")
        #expect(await repository.asked.count == 1)
        #expect(store.cachedDetails(for: "proton-pass")?.title == "Proton Pass")
    }

    @MainActor @Test func aRowThatLeavesBeforeItSettlesAsksForNothing() async {
        let repository = Repository()
        let store = ExtensionStore { await repository.read($0) }
        let row = Task { await store.details(for: "proton-pass", after: .seconds(60)) }
        await Task.yield()
        row.cancel()
        #expect(await row.value == nil)
        let asked = await repository.asked
        #expect(asked == [], "typing past a row costs no request")
        #expect(await store.details(for: "proton-pass", after: .zero)?.title == "Proton Pass", "a row that stays is answered")
    }

    @MainActor @Test func anExtensionForAnotherPlatformLeavesTheListOnceItsManifestIsRead() async {
        let store = ExtensionStore(catalog: ["everything-search", "proton-pass"]) { url in
            Data((url.path.contains("everything-search") ? #"{"title":"Everything","platforms":["Windows"]}"# : #"{"platforms":["macOS","Windows"]}"#).utf8)
        }
        #expect(await store.details(for: "proton-pass")?.runsOnMac == true)
        #expect(await store.details(for: "everything-search")?.runsOnMac == false)
        #expect(store.catalog.map(\.name) == ["proton-pass"])
    }

    @Test func theStoreListsOnlyTheCommandsForTheMac() {
        let details = ExtensionStore.parseDetails(name: "bare-test", manifest: [
            "commands": [["name": "run"], ["name": "registry", "platforms": ["Windows"]], ["name": "both", "platforms": ["macOS", "Windows"]]],
        ])
        #expect(details.runsOnMac, "a manifest without platforms is for every platform")
        #expect(details.commands.map(\.name) == ["run", "both"])
    }

    @MainActor @Test func anIconIsFetchedOnceAndKeptAsAFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("floe-store-icons-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let repository = Repository()
        let store = ExtensionStore(iconFolder: folder) { await repository.read($0) }
        let url = try #require(URL(string: "https://raw.githubusercontent.com/raycast/extensions/main/extensions/proton-pass/assets/my%20icon.png"))
        #expect(store.knownIconFile(for: url) == nil)
        async let first = store.iconFile(for: url)
        async let second = store.iconFile(for: url)
        let files = await [first, second]
        let expected = folder.appendingPathComponent("proton-pass-my icon.png").path
        #expect(files == [expected, expected])
        #expect(try Data(contentsOf: URL(fileURLWithPath: expected)) == Data("icon".utf8))
        #expect(store.knownIconFile(for: url) == expected, "a row that comes back draws it without waiting")
        #expect(await repository.asked.count == 1)
        let again = ExtensionStore(iconFolder: folder) { await repository.read($0) }
        #expect(await again.iconFile(for: url) == expected)
        #expect(await repository.asked.count == 1, "the file is found, not fetched again")
        let installed = URL(fileURLWithPath: "/tmp/floe-installed/assets/icon.png")
        #expect(store.knownIconFile(for: installed) == installed.path, "an installed copy's icon is its own file")
    }

    @Test func theDetailsCarryCategoriesAndWhetherSetupIsNeeded() {
        let details = ExtensionStore.parseDetails(name: "weather-test-not-installed", manifest: [
            "categories": ["Productivity", "Web"],
            "preferences": [["name": "units", "required": false]],
            "commands": [["name": "forecast"]],
        ])
        #expect(details.categories == ["Productivity", "Web"])
        #expect(!details.needsSetup, "a preference that is not required asks for nothing")
        #expect(ExtensionStore.parseDetails(name: "a", manifest: ["preferences": [["name": "key", "required": true]]]).needsSetup)
        #expect(ExtensionStore.parseDetails(name: "a", manifest: ["commands": [["name": "run", "preferences": [["name": "key", "required": true]]]]]).needsSetup, "a command's own preference counts")
        #expect(!ExtensionStore.parseDetails(name: "a", manifest: ["preferences": [["name": "units", "required": true, "default": "metric"]]]).needsSetup, "a default fills it in")
        #expect(!ExtensionStore.parseDetails(name: "a", manifest: ["preferences": [["name": "on", "required": true, "type": "checkbox"]]]).needsSetup, "a checkbox always has a value")
        #expect(ExtensionStore.parseDetails(name: "a", manifest: ["preferences": [["name": "key", "required": true, "default": ""]]]).needsSetup, "an empty default fills in nothing")
        #expect(ExtensionStore.parseDetails(name: "a", manifest: ["categories": "Web"]).categories.isEmpty)
    }

    @Test func aCommandCarriesItsOwnIconAndItsArguments() {
        let details = ExtensionStore.parseDetails(name: "weather-test-not-installed", manifest: [
            "icon": "icon.png",
            "commands": [
                ["name": "forecast", "icon": "forecast.png", "arguments": [["name": "city", "placeholder": "City"], ["name": "days"], ["placeholder": "Nameless"]]],
                ["name": "refresh"],
            ],
        ])
        let forecast = details.commands[0]
        #expect(forecast.iconURL?.absoluteString == "https://raw.githubusercontent.com/raycast/extensions/main/extensions/weather-test-not-installed/assets/forecast.png")
        #expect(forecast.arguments == [StoreArgument(name: "city", placeholder: "City"), StoreArgument(name: "days", placeholder: nil)])
        #expect(details.commands[1].iconURL == nil, "a command without an icon shows the extension's")
        #expect(details.commands[1].arguments.isEmpty)
    }

    @Test func theScreenshotsAreTheListingsImagesByName() {
        let listing = Data(#"""
        [{"name":"weather-10.png","type":"file"},{"name":"weather-2.PNG","type":"file"},{"name":"notes.md","type":"file"},
         {"name":"raw","type":"dir"},{"name":"weather 1.jpg","type":"file"}]
        """#.utf8)
        let base = "https://raw.githubusercontent.com/raycast/extensions/main/extensions/weather/metadata/"
        #expect(ExtensionStore.screenshotURLs(name: "weather", listing: listing).map(\.absoluteString) == [
            base + "weather%201.jpg", base + "weather-2.PNG", base + "weather-10.png",
        ])
        #expect(ExtensionStore.screenshotURLs(name: "weather", listing: Data(#"{"message":"Not Found"}"#.utf8)).isEmpty)
        #expect(ExtensionStore.screenshotURLs(name: "weather", listing: Data("not json".utf8)).isEmpty)
    }

    @MainActor @Test func theScreenshotsAreListedOnceASession() async {
        let repository = Repository()
        let store = ExtensionStore { await repository.read($0) }
        async let first = store.screenshots(for: "proton-pass")
        async let second = store.screenshots(for: "proton-pass")
        let found = await [first, second]
        #expect(found.map { $0.map(\.lastPathComponent) } == [["pass-1.png"], ["pass-1.png"]])
        #expect(await store.screenshots(for: "proton-pass").count == 1)
        #expect(await repository.asked.map(\.absoluteString) == ["https://api.github.com/repos/raycast/extensions/contents/extensions/proton-pass/metadata"])
    }

    @MainActor @Test func aListingThatFailsShowsNoScreenshots() async {
        let store = ExtensionStore { _ in throw URLError(.notConnectedToInternet) }
        #expect(await store.screenshots(for: "proton-pass").isEmpty)
    }

    private func found(_ query: String, in names: [String] = ["1password", "pass", "proton-mail", "proton-pass", "spotify-player"]) -> [String] {
        StoreSearch.results(names.map(StoreListing.init(name:)), query: query).map(\.name)
    }

    @Test(arguments: ["proton pass", "Proton Pass", "protonpass"])
    func aTitleFindsItsExtensionWithSpacesHyphensAndCaseAlike(query: String) {
        #expect(found(query) == ["proton-pass"], "the folder's name answers, with no details fetched")
    }

    @Test func theStoreMatchesAsTheLauncherDoesBestFirst() {
        #expect(found("pass") == ["pass", "proton-pass", "1password"], "a whole name, then a word's start, then letters inside a word")
        #expect(found("proton") == ["proton-mail", "proton-pass"], "equal matches keep the catalog's order")
        #expect(found("spp") == ["spotify-player"], "scattered letters match, as they do in the launcher")
        #expect(found("ppl") == ["spotify-player"])
        #expect(found("zzz").isEmpty)
        #expect(StoreSearch.score("pass", name: "proton-pass") == Fuzzy.score("pass", "proton pass"), "the launcher's own scores")
    }

    @Test(arguments: ["", "   ", "-", " - "])
    func aSearchWithNothingToMatchOnListsEverything(query: String) {
        #expect(found(query) == ["1password", "pass", "proton-mail", "proton-pass", "spotify-player"])
    }
}

/// The store's screenshots, which Raycast takes 2000 pixels wide.
struct StoreScreenshotTests {
    @Test func aScreenshotIsDecodedAtTheSizeItIsDrawnNotAtTheSizeItWasTaken() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("floe-screenshot-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        try Self.writePicture(width: 2000, height: 1250, to: file)

        let screenshot = try #require(await StoreScreenshot.load(file.path))
        #expect(screenshot.image.width == StoreScreenshot.stripPixels)
        #expect(screenshot.image.height == 360, "the shape is kept")
        let large = try #require(await StoreScreenshot.decoded(file.path, pixels: StoreScreenshot.sheetPixels))
        #expect(large.width == StoreScreenshot.sheetPixels)
        #expect(await StoreScreenshot.load("/nonexistent.png") == nil)
    }

    private static func writePicture(width: Int, height: Int, to file: URL) throws {
        let space = CGColorSpaceCreateDeviceRGB()
        let alpha = CGImageAlphaInfo.premultipliedLast.rawValue
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: alpha))
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
    }

    @MainActor @Test func checkingForUpdatesKeepsTheExtensionsThatHaveOne() async {
        let store = ExtensionStore()
        var asked: [String] = []
        store.updateCheck = { name in
            asked.append(name)
            return name != "beta"
        }
        store.updates = ["beta"]
        await store.checkForUpdates(of: ["gamma", "beta", "alpha"], atOnce: 2)
        #expect(store.updates == ["alpha", "gamma"], "beta is up to date now")
        #expect(Set(asked) == ["alpha", "beta", "gamma"] && asked.count == 3, "each asked once")
        #expect(!store.isCheckingUpdates)
    }

    @MainActor @Test func aCheckAlreadyUnderWayIsNotStartedAgain() async {
        let store = ExtensionStore()
        var asked = 0
        store.updateCheck = { _ in
            asked += 1
            return true
        }
        store.isCheckingUpdates = true
        await store.checkForUpdates(of: ["alpha"])
        #expect(asked == 0)
        #expect(store.updates.isEmpty)
    }

    @Test func theInstalledExtensionsAreTheFoldersWithAManifest() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("floe-installed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["weather", "notes", "half-installed"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        for name in ["weather", "notes"] {
            try Data("{}".utf8).write(to: root.appendingPathComponent(name).appendingPathComponent("package.json"))
        }
        #expect(await ExtensionStore.installedNames(in: root) == ["weather", "notes"])
        #expect(await ExtensionStore.installedNames(in: root.appendingPathComponent("missing")).isEmpty)
    }

    @MainActor @Test func anAnswerThatComesBackAfterTheExtensionWasRemovedIsDropped() async {
        let store = ExtensionStore()
        let name = "floe-test-never-installed-\(UUID().uuidString)"
        store.updateCheck = { asked in
            // Removed while GitHub was being asked.
            store.remove(asked)
            return true
        }
        await store.checkForUpdate(name)
        #expect(!store.updates.contains(name))
    }

    @MainActor @Test func updateAllLeavesOutAnExtensionNoLongerInstalled() async {
        let store = ExtensionStore()
        let name = "floe-test-never-installed-\(UUID().uuidString)"
        store.updates = [name]
        await store.updateAll()
        #expect(store.updates.isEmpty)
        #expect(store.error == nil, "nothing was updated, so nothing failed")
        #expect(store.busy.isEmpty)
    }

    @MainActor @Test func onlyTheCheckStartedLastIsKept() async {
        let store = ExtensionStore()
        // Taken in the order the checks answer: the second check first, then the first one, which a failed request makes false.
        var answers = [true, false]
        var started = 0
        store.updateCheck = { _ in
            started += 1
            if started == 1 {
                // The first check is overtaken by a second one, which finds the update.
                await store.checkForUpdate("alpha")
            }
            return answers.removeFirst()
        }
        await store.checkForUpdate("alpha")
        #expect(store.updates == ["alpha"], "the first check, answered last, is stale")
    }

    @MainActor @Test func anExtensionGitHubDidNotAnswerForKeepsWhatWasKnown() async {
        let store = ExtensionStore()
        var answer: Bool?
        store.updateCheck = { _ in answer }
        store.updates = ["alpha"]
        await store.checkForUpdate("alpha")
        #expect(store.updates == ["alpha"], "an update found before is not taken back")
        #expect(store.unchecked == ["alpha"])

        answer = false
        await store.checkForUpdate("alpha")
        #expect(store.updates.isEmpty)
        #expect(store.unchecked.isEmpty, "answered this time")
    }

    @MainActor @Test func updateAllDoesNotStartWhileARunIsUnderWay() async {
        let store = ExtensionStore()
        let name = "floe-test-never-installed-\(UUID().uuidString)"
        store.updates = [name]
        store.isUpdatingAll = true
        await store.updateAll()
        #expect(store.updates == [name], "the run under way handles it")
    }

    @Test func raycastsExtensionsAreKnownByTheirManifestsNames() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("floe-raycast-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = ["0e53a65e-aa2c-420c-b440-7e5f1911152b": #"{"name": "thaw"}"#, "thaw": #"{"name": "thaw"}"#, "broken": "not json", "node_modules": nil]
        for (folder, manifest) in folders {
            let url = root.appendingPathComponent(folder)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            if let manifest {
                try Data(manifest.utf8).write(to: url.appendingPathComponent("package.json"))
            }
        }
        #expect(await ExtensionStore.raycastNames(in: root) == ["thaw"], "named by an ID or by its name, it is one extension")
    }

    @MainActor @Test func raycastsExtensionsAreForgottenWhileFloeLeavesThemAlone() async {
        let store = ExtensionStore()
        store.inRaycast = ["thaw"]
        await store.readRaycastInstalls(including: false)
        #expect(store.inRaycast.isEmpty)
    }
}
