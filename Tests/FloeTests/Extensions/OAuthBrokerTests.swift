//
//  OAuthBrokerTests.swift
//  Project: Floe
//
//  Copyright (Floe) © 2026 René Jiménez
//  Licensed under the GNU AGPLv3

@testable import Floe
import Foundation
import Synchronization
import Testing

/// A sign-in waiting on the shared broker, registered without opening the browser.
private final nonisolated class Waiter: Sendable {
    private let answers = Mutex<[Result<String, any Error>]>([])

    init(_ extensionName: String, state: String) {
        OAuthBroker.shared.register(extensionName: extensionName, state: state) { [self] answer in
            answers.withLock { $0.append(answer) }
        }
    }

    /// Every answer so far: the callback address, or the name of the `OAuthError` case.
    var outcomes: [String] {
        answers.withLock { answers in
            answers.map { answer in
                switch answer {
                case let .success(callback): callback
                case let .failure(error): (error as? OAuthError).map { String(describing: $0) } ?? "\(error)"
                }
            }
        }
    }
}

/// A page of Floe's own service that ends the way the test says as soon as it starts, or stays open.
private final class ScriptedPage: SignInPage {
    private let onStart: () -> Void
    private(set) var isClosed = false

    init(onStart: @escaping () -> Void) {
        self.onStart = onStart
    }

    func start() {
        onStart()
    }

    func close() {
        isClosed = true
    }
}

/// Sign-ins with Floe's own service, which open in a session and return to it.
struct SignInSessionTests {
    private let page = "https://example.com/v1/floe/oauth/notion/authorize?state=s1"

    private func signIn(returning callback: String?) async throws -> (outcome: String, opened: [String], page: ScriptedPage?) {
        var opened: [String] = []
        var shown: ScriptedPage?
        let broker = OAuthBroker(
            notice: RaycastSignInNotice(seen: { false }, markSeen: {}, asks: { _ in false }),
            service: URL(string: "https://example.com"),
            signInPage: { url, ended in
                opened.append(url.absoluteString)
                let page = ScriptedPage { ended(callback.flatMap { URL(string: $0) }) }
                shown = page
                return page
            }
        )
        let outcome: String
        do {
            let answer = try await broker.perform(.oauthAuthorize(url: page, state: "s1", providerName: "Notion"), extensionName: "notion", installation: URL(fileURLWithPath: "/tmp/notion"))
            outcome = try #require((answer as? [String: String])?["url"])
        } catch let error as OAuthError {
            outcome = String(describing: error)
        }
        return (outcome, opened, shown)
    }

    @Test func aReturnToTheSessionAnswersTheSignInAndClosesThePage() async throws {
        let callback = "floe://oauth/callback?code=abc&state=s1"
        let result = try await signIn(returning: callback)
        #expect(result.outcome == callback)
        #expect(result.opened == [page])
        let shown = try #require(result.page)
        while !shown.isClosed {
            await Task.yield()
        }
    }

    @Test(arguments: [nil, "floe://oauth/callback?code=abc&state=other", "floe://oauth/callback?code=abc"])
    func aPageClosedOrReturningWithoutTheStateCancelsTheSignIn(callback: String?) async throws {
        #expect(try await signIn(returning: callback).outcome == "cancelled")
    }

    @Test func aReturnWithAnotherSignInsStateLeavesThatOneWaiting() async throws {
        var endOther: (@Sendable (URL?) -> Void)?
        let broker = OAuthBroker(service: URL(string: "https://example.com"), signInPage: { url, ended in
            ScriptedPage {
                if url.absoluteString.hasSuffix("state=s2") {
                    endOther = ended
                } else {
                    ended(URL(string: "floe://oauth/callback?code=wrong&state=s2"))
                }
            }
        })
        let otherPage = try #require(URL(string: "https://example.com/v1/floe/oauth/linear/authorize?state=s2"))
        let other = Task { try await broker.authorize(extensionName: "linear", url: otherPage, state: "s2") }
        while endOther == nil {
            await Task.yield()
        }
        let first = try #require(URL(string: page))
        await #expect(throws: OAuthError.self) { try await broker.authorize(extensionName: "notion", url: first, state: "s1") }
        endOther?(URL(string: "floe://oauth/callback?code=right&state=s2"))
        #expect(try await other.value == "floe://oauth/callback?code=right&state=s2")
    }

    @Test func aSessionClosedBeforeItStartsOpensNothing() throws {
        let ended = Mutex(false)
        let session = try SignInSession(page: #require(URL(string: page))) { _ in ended.withLock { $0 = true } }
        session.close()
        session.start()
        #expect(!ended.withLock { $0 })
    }
}

/// The broker is shared, so every test signs in as an extension of its own and leaves nothing waiting.
nonisolated struct OAuthBrokerTests {
    private let broker = OAuthBroker.shared
    private let name = "floe-oauth-tests-\(UUID().uuidString)"
    /// The state alone says whose sign-in a redirect is, so each test has one of its own.
    private let state = "state-\(UUID().uuidString)"

    private func redirect(_ query: String, to address: String = "floe://oauth") throws -> URL {
        try #require(URL(string: "\(address)?\(query)"))
    }

    private func failure(of request: HostRequest) async -> String? {
        do {
            _ = try await broker.perform(request, extensionName: name, installation: URL(fileURLWithPath: "/tmp/\(name)"))
            return nil
        } catch {
            return (error as? OAuthError).map { String(describing: $0) }
        }
    }

    @Test func aRedirectWithTheMatchingStateAnswersTheSignInWithTheWholeAddress() throws {
        let waiter = Waiter(name, state: state)
        let callback = try redirect("code=abc&state=\(state)&package_name=\(name)")
        broker.complete(url: callback)
        #expect(waiter.outcomes == [callback.absoluteString])

        broker.complete(url: callback)
        #expect(waiter.outcomes.count == 1, "a sign-in is answered once")
    }

    /// Google's installed-app clients return to com.raycast:/oauth; Sourcegraph's OAuth app to raycast://oauth.
    @Test(arguments: ["raycast://oauth", "com.raycast:/oauth"])
    func aRedirectToRaycastsAppAddressesAnswersTheSignIn(address: String) throws {
        let waiter = Waiter(name, state: state)
        let callback = try redirect("package_name=Extension&code=abc&state=\(state)", to: address)
        broker.complete(url: callback)
        #expect(waiter.outcomes == [callback.absoluteString])
    }

    @Test func aRedirectThroughRaycastsPageIsMatchedByItsStateAlone() throws {
        let waiter = Waiter(name, state: state)
        let callback = try redirect("code=abc&package_name=Extension&state=\(state)")
        broker.complete(url: callback)
        #expect(waiter.outcomes == [callback.absoluteString], "Raycast's page names every extension Extension")
    }

    @Test func theNoticeAboutRaycastIsAskedUntilItIsAgreedToAndNeverAfter() async {
        let seen = Mutex(false)
        let answers = Mutex([false, true])
        let asked = Mutex<[String]>([])
        let notice = RaycastSignInNotice(
            seen: { seen.withLock { $0 } },
            markSeen: { seen.withLock { $0 = true } },
            asks: { provider in
                asked.withLock { $0.append(provider) }
                return answers.withLock { $0.removeFirst() }
            }
        )
        #expect(await notice.allows(provider: "Notion") == false)
        #expect(seen.withLock { $0 } == false, "a no is not remembered")
        #expect(await notice.allows(provider: "Notion"))
        #expect(await notice.allows(provider: "Linear"))
        #expect(asked.withLock { $0 } == ["Notion", "Notion"])
    }

    @Test func aSignInTheNoticeIsRefusedForNeverOpensTheBrowser() async {
        let refusing = OAuthBroker(notice: RaycastSignInNotice(seen: { false }, markSeen: {}, asks: { _ in false }))
        do {
            _ = try await refusing.perform(.oauthAuthorize(url: "https://example.com/auth", state: "s1", providerName: "Notion"), extensionName: name, installation: URL(fileURLWithPath: "/tmp/\(name)"))
            Issue.record("the sign-in went ahead")
        } catch {
            #expect((error as? OAuthError).map { String(describing: $0) } == "cancelled")
        }
    }

    @Test func aSignInMadeWithFloesOwnServiceIsNotAskedAboutRaycast() throws {
        let service = try #require(SignInService.address(named: "http://localhost:3000/"))
        let page = try #require(URL(string: "http://localhost:3000/v1/floe/oauth/linear/authorize?state=s1&code_challenge=c1"))
        #expect(!OAuthBroker.passesThroughRaycast(page, service: service))
        #expect(OAuthBroker.passesThroughRaycast(page, service: nil), "with no service named it is a page like any other")
        for other in ["http://localhost:3001/v1/floe/oauth/linear/authorize?state=s1", "https://localhost:3000/v1/floe/oauth/linear/authorize?state=s1", "http://localhost:3000/floe/oauth/linear/authorize?state=s1", "http://localhost:3000/elsewhere?state=s1", "https://linear.oauth.raycast.com/authorize?state=s1"] {
            #expect(try OAuthBroker.passesThroughRaycast(#require(URL(string: other)), service: service), "\(other)")
        }
        let toAnApp = try #require(URL(string: "https://accounts.google.com/o/oauth2/v2/auth?redirect_uri=com.raycast%3A%2Foauth%3Fpackage_name%3DExtension"))
        #expect(!OAuthBroker.passesThroughRaycast(toAnApp, service: nil), "as before")
    }

    @Test func aServiceUnderAPathServesThePagesUnderIt() throws {
        let service = try #require(SignInService.address(named: "https://example.com/api"))
        #expect(try SignInService.serves(#require(URL(string: "https://EXAMPLE.com/api/v1/floe/oauth/github/authorize?state=s1")), address: service))
        #expect(try !SignInService.serves(#require(URL(string: "https://example.com/v1/floe/oauth/github/authorize?state=s1")), address: service))
        let withSlashes = try #require(SignInService.address(named: "http://localhost:3000//"))
        #expect(try SignInService.serves(#require(URL(string: "http://localhost:3000/v1/floe/oauth/github/authorize?state=s1")), address: withSlashes))
        let withItsPort = try #require(SignInService.address(named: "HTTPS://example.com:443"))
        #expect(try SignInService.serves(#require(URL(string: "https://example.com/v1/floe/oauth/github/authorize?state=s1")), address: withItsPort))
    }

    @Test(arguments: [
        ("https://example.com", true), (" https://example.com/api ", true), ("http://localhost:3000", true), ("http://127.0.0.1:3000", true),
        ("http://[::1]:3000", true), ("HTTP://LOCALHOST:3000", true),
        ("http://example.com", false), ("ftp://localhost", false), ("https://user@example.com", false), ("https://example.com/?a=1", false),
        ("https://example.com/#x", false),
        ("localhost:3000", false), ("", false),
    ])
    func theServicesAddressIsOneOverHTTPSOrOnThisMac(text: String, taken: Bool) {
        #expect((SignInService.address(named: text) != nil) == taken)
        #expect(SignInService.address(named: nil) == nil)
    }

    @Test func aRedirectCarryingAnErrorIsHandedOnForTheHostToRead() throws {
        let waiter = Waiter(name, state: state)
        let callback = try redirect("error=access_denied&state=\(state)&package_name=\(name)")
        broker.complete(url: callback)
        #expect(waiter.outcomes == [callback.absoluteString])
    }

    @Test(arguments: [
        ("https://oauth", "code=abc&state=STATE&package_name=NAME"),
        ("floe://open", "code=abc&state=STATE&package_name=NAME"),
        ("raycast://extensions/x", "code=abc&state=STATE&package_name=NAME"),
        ("com.raycast:/other", "code=abc&state=STATE&package_name=NAME"),
        ("floe://oauth", "code=abc&package_name=NAME"),
        ("floe://oauth", "code=abc&state=other&package_name=NAME"),
    ])
    func aRedirectThatIsNotThisSignInsLeavesItWaiting(address: String, query: String) throws {
        let waiter = Waiter(name, state: state)
        try broker.complete(url: redirect(query.replacingOccurrences(of: "NAME", with: name).replacingOccurrences(of: "STATE", with: state), to: address))
        #expect(waiter.outcomes.isEmpty)

        broker.cancel(extensionName: name, state: state)
        #expect(waiter.outcomes == ["cancelled"], "it was still waiting")
    }

    @Test func aRedirectWithNoQueryLeavesTheSignInWaiting() throws {
        let waiter = Waiter(name, state: state)
        try broker.complete(url: #require(URL(string: "floe://oauth")))
        #expect(waiter.outcomes.isEmpty)
        broker.cancel(extensionName: name, state: state)
    }

    @Test(arguments: ["s1", "s2"])
    func aNewerSignInFromTheSameExtensionReplacesTheOneWaiting(newerState: String) throws {
        let newerState = newerState == "s1" ? state : state + "-newer"
        let older = Waiter(name, state: state)
        let newer = Waiter(name, state: newerState)
        #expect(older.outcomes == ["replaced"])
        #expect(newer.outcomes.isEmpty)

        let callback = try redirect("code=abc&state=\(newerState)&package_name=\(name)")
        broker.complete(url: callback)
        #expect(older.outcomes == ["replaced"])
        #expect(newer.outcomes == [callback.absoluteString])
    }

    @Test func cancellingASignInFailsThatOneOnly() {
        let waiter = Waiter(name, state: state)
        broker.cancel(extensionName: name, state: "unknown")
        #expect(waiter.outcomes.isEmpty)

        broker.cancel(extensionName: name, state: state)
        broker.cancel(extensionName: name, state: state)
        #expect(waiter.outcomes == ["cancelled"])
    }

    @MainActor @Test func aSessionThatStopsLeavesAnotherSessionsSignInWaiting() throws {
        let waiter = Waiter(name, state: state)
        let session = ExtensionSession(command: Fixture.command("other", extension: name, mode: "menu-bar"))
        session.forceStop()
        session.processEnded(status: 0, wasSignalled: false)
        #expect(waiter.outcomes.isEmpty)

        let callback = try redirect("code=abc&state=\(state)&package_name=\(name)")
        broker.complete(url: callback)
        #expect(waiter.outcomes == [callback.absoluteString])
        broker.cancel(extensionName: name, state: state)
    }

    @Test(arguments: zip(
        [OAuthError.timedOut, .cancelled, .replaced, .unknownRequest, .invalidRedirect("The provider said no.")],
        [
            "Sign-in timed out.", "Sign-in was cancelled.", "Sign-in was replaced by a newer request.",
            "Floe can't answer that request.", "The provider said no.",
        ]
    ))
    func everySignInFailureSaysWhatHappened(error: OAuthError, message: String) {
        #expect(error.errorDescription == message)
        #expect(error.localizedDescription == message)
    }

    @Test(arguments: [HostRequest.askAI(prompt: "hello", model: nil), .selectedText, .selectedFinderItems, .clipboardRead(offset: 0)])
    func aRequestThatIsNotASignInIsRefused(request: HostRequest) async {
        #expect(await failure(of: request) == "unknownRequest")
    }

    @Test func aSignInWithNoUsableAddressFailsBeforeTheBrowserOpens() async {
        let request = HostRequest.oauthAuthorize(url: "", state: "s1", providerName: "Provider")
        #expect(await failure(of: request) == #"invalidRedirect("Missing or invalid param: url")"#)
    }
}

/// Token storage over a keychain in memory: an extension's tokens belong to the folder it was installed in.
struct OAuthTokenStorageTests {
    private let keychain = MemoryKeychain()
    private let broker: OAuthBroker
    private let installed = URL(fileURLWithPath: "/Users/someone/Library/Application Support/Floe/Extensions/github")
    private let elsewhere = URL(fileURLWithPath: "/Users/someone/Library/Application Support/Floe/Extensions/aaa-other")
    private let tokens = #"{"accessToken":"secret","updatedAt":"2026-10-29T00:00:00Z"}"#

    init() {
        broker = OAuthBroker(vault: SecretVault(keychain: keychain, defaults: ScratchDefaults().defaults, isEntitled: { false }))
    }

    private func read(from installation: URL) async throws -> String? {
        let answer = try await broker.perform(.oauthGetTokens(providerId: "github"), extensionName: "github", installation: installation)
        return (answer as? [String: Any])?["accessToken"] as? String
    }

    @Test func anExtensionThatNeverSignedInHasNoTokens() async throws {
        let answer = try await broker.perform(.oauthGetTokens(providerId: "none"), extensionName: "github", installation: installed)
        #expect(answer is NSNull)
        #expect(broker.tokens(extensionName: "github", providerId: "none", installation: installed) == nil)
    }

    @Test func anotherPackageWithTheSameNameCannotReadTheTokens() async throws {
        _ = try await broker.perform(.oauthSetTokens(providerId: "github", tokens: tokens), extensionName: "github", installation: installed)
        #expect(try await read(from: elsewhere) == nil)
        #expect(try await read(from: installed) == "secret")
    }

    @Test func anotherPackageWithTheSameNameCannotRemoveTheTokens() async throws {
        _ = try await broker.perform(.oauthSetTokens(providerId: "github", tokens: tokens), extensionName: "github", installation: installed)
        _ = try await broker.perform(.oauthRemoveTokens(providerId: "github"), extensionName: "github", installation: elsewhere)
        #expect(try await read(from: installed) == "secret")

        _ = try await broker.perform(.oauthRemoveTokens(providerId: "github"), extensionName: "github", installation: installed)
        #expect(try await read(from: installed) == nil)
    }

    @Test func anUpdateInTheSameFolderKeepsTheTokens() async throws {
        _ = try await broker.perform(.oauthSetTokens(providerId: "github", tokens: tokens), extensionName: "github", installation: installed)
        let sameFolder = installed.appendingPathComponent("assets").appendingPathComponent("..")
        #expect(try await read(from: sameFolder) == "secret")
    }

    @Test func aSignInInTheOtherFolderStartsItsOwnTokensAndHandsNothingOver() async throws {
        _ = try await broker.perform(.oauthSetTokens(providerId: "github", tokens: tokens), extensionName: "github", installation: installed)
        _ = try await broker.perform(
            .oauthSetTokens(providerId: "github", tokens: #"{"accessToken":"theirs"}"#), extensionName: "github", installation: elsewhere
        )
        #expect(try await read(from: elsewhere) == "theirs")
        #expect(try await read(from: installed) == nil, "tokens another folder saved are not handed to this one either")
    }

    @Test func tokensSavedBeforeTheyHadAFolderGoToTheFirstThatAsks() async throws {
        keychain.write(tokens, service: SecretVault.service, account: "github/oauth/github", synchronizable: false)
        #expect(try await read(from: installed) == "secret")
        #expect(try await read(from: elsewhere) == nil)
        #expect(try await read(from: installed) == "secret")
    }
}
