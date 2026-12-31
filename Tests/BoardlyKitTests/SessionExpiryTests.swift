import Foundation
import Testing
@testable import BoardlyKit

/// When a 401 ends the session — and, above all, when it must not.
@Suite("Session expiry")
struct SessionExpiryTests {
    private static let refusal = #"{"code":"E_UNAUTHORIZED","message":"Access token is missing, invalid or expired"}"#

    private final class Counter: @unchecked Sendable {
        var value = 0
    }

    /// Runs `beforeResponse` while the request is in flight.
    private struct InterceptingHTTPClient: HTTPClient {
        let json: String
        let beforeResponse: @Sendable () throws -> Void

        func data(for request: URLRequest) async throws -> (Data, URLResponse) {
            try beforeResponse()
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (Data(json.utf8), response)
        }
    }

    private let http = MockHTTPClient()
    private let keychain = MockKeychainStore()
    private let expiries = Counter()
    private let tokenStore: TokenStore
    private let client: PlankaClient

    init() throws {
        let profile = makeProfile()
        let expiries = expiries
        tokenStore = TokenStore(profileID: profile.id, keychainStore: keychain)
        client = PlankaClient(profile: profile, tokenStore: tokenStore, httpClient: http) { expiries.value += 1 }
        try tokenStore.saveToken("current")
    }

    @Test("PLANKA refusing the stored token clears it and reports the expiry")
    func refusedTokenEndsSession() async throws {
        http.stub(json: Self.refusal, statusCode: 401)
        await #expect(throws: PlankaAPIError.unauthorized) { try await client.getProjects() }
        #expect(try tokenStore.loadToken() == nil)
        #expect(expiries.value == 1)
    }

    @Test("a session with no token at all is reported too")
    func missingTokenEndsSession() async throws {
        // A profile restored from a backup: UserDefaults came back, the Keychain item didn't.
        try tokenStore.clearToken()
        http.stub(json: Self.refusal, statusCode: 401)
        _ = try? await client.getProjects()
        #expect(expiries.value == 1)
    }

    @Test("a 401 from something in front of PLANKA keeps the token")
    func proxy401KeepsToken() async throws {
        http.stub(json: "<html>401 Authorization Required</html>", statusCode: 401)
        await #expect(throws: PlankaAPIError.unauthorized) { try await client.getProjects() }
        #expect(try tokenStore.loadToken() == "current")
        #expect(expiries.value == 0)
    }

    @Test("wrong credentials on a sign-in keep the stored token")
    func failedLoginKeepsToken() async throws {
        http.stub(json: Self.refusal, statusCode: 401)
        await #expect(throws: PlankaAPIError.unauthorized) {
            try await client.login(emailOrUsername: "alice", password: "typo")
        }
        await #expect(throws: PlankaAPIError.unauthorized) {
            try await client.exchangeOIDC(code: "stale", nonce: "n")
        }
        #expect(try tokenStore.loadToken() == "current")
        #expect(expiries.value == 0)
    }

    @Test("a late 401 for an old token does not delete the new one")
    func supersededTokenIsIgnored() async throws {
        let store = tokenStore
        let expiries = expiries
        let slow = InterceptingHTTPClient(json: Self.refusal) { try store.saveToken("renewed") }
        let client = PlankaClient(profile: makeProfile(), tokenStore: store, httpClient: slow) { expiries.value += 1 }
        _ = try? await client.getProjects()
        #expect(try store.loadToken() == "renewed")
        #expect(expiries.value == 0)
    }

    @Test("an unreadable Keychain fails the request without sending it or losing the token")
    func unreadableKeychain() async throws {
        let locked = PlankaAPIError.keychainFailure(-25308) // errSecInteractionNotAllowed
        http.stub(json: Self.refusal, statusCode: 401)
        keychain.loadError = locked
        await #expect(throws: locked) { try await client.getProjects() }
        await #expect(throws: locked) { try await client.getCurrentUser() }
        #expect(http.lastRequest == nil)
        #expect(tokenStore.hasToken())

        keychain.loadError = nil
        #expect(try tokenStore.loadToken() == "current")
        #expect(expiries.value == 0)
    }

    @Test("logging out with a dead token is a logout, not an expiry")
    func logoutIsNotAnExpiry() async throws {
        http.stub(json: Self.refusal, statusCode: 401)
        try await client.logout()
        #expect(try tokenStore.loadToken() == nil)
        #expect(expiries.value == 0)
    }

    @Test("the expiry date is read from the token")
    func expirationDate() {
        let payload = Data(#"{"exp":1800000000,"sub":"1"}"#.utf8).base64EncodedString()
        #expect(PlankaJWT.expirationDate(from: "h.\(payload).s") == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(PlankaJWT.expirationDate(from: "opaque") == nil)
    }
}

@Suite("ProfileStore — session expiry")
@MainActor
struct ProfileStoreExpiryTests {
    @Test("the expired profile is deactivated and remembered until the next sign-in")
    func expiryDeactivates() throws {
        let sut = try ProfileStore(userDefaults: #require(UserDefaults(suiteName: UUID().uuidString)))
        let profile = makeProfile()
        sut.addProfile(profile)
        sut.setActiveProfile(id: profile.id)

        sut.sessionDidExpire(profileID: profile.id)
        #expect(sut.activeProfileID == nil)
        #expect(sut.expiredProfileID == profile.id)

        sut.setActiveProfile(id: profile.id)
        #expect(sut.expiredProfileID == nil)
    }

    @Test("a late expiry of another profile leaves the active one alone")
    func otherProfileIgnored() throws {
        let sut = try ProfileStore(userDefaults: #require(UserDefaults(suiteName: UUID().uuidString)))
        let old = makeProfile(name: "Old")
        let current = makeProfile(name: "Current")
        sut.addProfile(old)
        sut.addProfile(current)
        sut.setActiveProfile(id: current.id)

        sut.sessionDidExpire(profileID: old.id)
        #expect(sut.activeProfileID == current.id)
        #expect(sut.expiredProfileID == nil)
    }

    @Test("profiles unreadable at launch are picked up later")
    func reloadIfEmpty() throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let sut = ProfileStore(userDefaults: defaults)
        #expect(sut.profiles.isEmpty)

        let writer = ProfileStore(userDefaults: defaults)
        let profile = makeProfile()
        writer.addProfile(profile)
        writer.setActiveProfile(id: profile.id)

        sut.reloadIfEmpty()
        #expect(sut.activeProfileID == profile.id)
    }
}
