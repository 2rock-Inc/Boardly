import Foundation
import Security
import Testing
@testable import BoardlyKit

/// Two throwaway self-signed certificates, both for `localhost`, made with
/// `openssl req -x509`. The fingerprints are the ones `openssl x509 -fingerprint -sha256`
/// prints, i.e. what a user would compare against.
private enum TestCertificate {
    static let accepted = make("""
    MIIDKTCCAhGgAwIBAgIUSlF8oYkfaGMz/Ka9gbJ+lh9uyH8wDQYJKoZIhvcNAQELBQAwGTEXMBUGA1UEAwwOQm9hcmRseSB0ZXN0IGEwHhcNMj
    YxMjMxMTAxNTM3WhcNMzYxMjI4MTAxNTM3WjAZMRcwFQYDVQQDDA5Cb2FyZGx5IHRlc3QgYTCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoC
    ggEBALMniJiImUlSTfA87mqH/2GVZm7ePT4XGHiGPuj8CbWrRRo9KVS0/Q7tIGMuE9CblpaFpA2ZbuC3AtVI8ijttFIxuPvpTvV2PTVwF4jzyv
    swFjoPNnWdFiBMbn7fo4Oqq6PaqSU3muLe4BoWcc8RKVF1qxLtNULI/blSkNs1Uaf11MzkSWLUeO8+ZAWIDFm4tz6Vyu7Sm6Vf+xpaVbWACrYu
    NEAJCS9r0dpMI2A+kZOxnamcI9tGHL9PqaW8fo5pSrxkUgpcLv+9tx4/drZy2OVDlRfVyu0BW8UgrHPz6QW0GNThZrQuX5gcM9eTnLbb6fuyxn
    cOW/SuqAAhZcoyUSECAwEAAaNpMGcwHQYDVR0OBBYEFOfRl5bynR78ht6dbeNnResaNJxxMB8GA1UdIwQYMBaAFOfRl5bynR78ht6dbeNnResa
    NJxxMA8GA1UdEwEB/wQFMAMBAf8wFAYDVR0RBA0wC4IJbG9jYWxob3N0MA0GCSqGSIb3DQEBCwUAA4IBAQCSgl25GYPJAteVXzlicHKvX1QN62
    uhKtodHTetcgqGjSrOltlfDXiXhoNFeDVgPWtIuVaPq1/2fgbIK638iGvLAltzLoq51PtR/bu1AAip72dMZ69iw8xFdINlNBXcARUMnsKq0zzB
    FCvEWIFlaFYK2RIAKrlZoOyFbkXh8x7Mp/Eto5hBZzHT8x03GGjCwHsFOy+AkzDtCoyVCpMaI4xggdr5HeENBGl9tn1hGD8cgoIYRf7Vt7TOlN
    16ret0n+5PeDRS5ojp/gYlO2vxNK8RobLSrdCtDBTeSewptDJp1VoAy7e1RLsEFENbFoYyWJ9JGzF0klvolGf3MwZEesOj
    """)
    static let other = make("""
    MIIDKTCCAhGgAwIBAgIUK+TSYn5IdV1wolIuxoJClHOQOOkwDQYJKoZIhvcNAQELBQAwGTEXMBUGA1UEAwwOQm9hcmRseSB0ZXN0IGIwHhcNMj
    YxMjMxMTAxNTM3WhcNMzYxMjI4MTAxNTM3WjAZMRcwFQYDVQQDDA5Cb2FyZGx5IHRlc3QgYjCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoC
    ggEBAMfPIShN6gTI0JLhNrDL5tG2yQ/Oe3/68UC8/fizutcZlBn+iUEDAnTTtKjx/6D4TtnfdLksLtdQMmn7Eiex3HPNFrPWH27ru8/Fc5SQrC
    7pR0ds4zUHZUmeHjMu5yugp6YliR2ouTzkuFnciflLpeUT7Z8Ayju/SFems1u4sjQWu7mBSPkcHTXdBUDeh0YXyfaVqf/NFNbfi3OS0TC62AdW
    u4IF1zokzq6Qg4/slPXhll9CX9PasXtdJ+o/zrgKZO2tOxnL6DjZGC0wepq1Qm+XAl4XPAlpIJ2TOyIgCPb2hUvR9XK3nXzXB9LNuYiAndroIO
    fK7BjZyTHStzZCOvkCAwEAAaNpMGcwHQYDVR0OBBYEFIFWyYxPejYeJmgdbfSL62SAESZ7MB8GA1UdIwQYMBaAFIFWyYxPejYeJmgdbfSL62SA
    ESZ7MA8GA1UdEwEB/wQFMAMBAf8wFAYDVR0RBA0wC4IJbG9jYWxob3N0MA0GCSqGSIb3DQEBCwUAA4IBAQB7U/Qb7GkGl+/g9FmBiz8VDy79QU
    Kn7R0qpBPn4dKwxrqmS5UHm+D2qNragb9JQtPgwezdPywMmjxcC+/LJu4eiO6yA8bpcqcNOJqLefAMPVjEj6zIjZ23RvPHdLaiIr+dBWsZNLL/
    QPcUk8V7CWptCTEJNlm9Nd1RHacXkolLYUw/w74CLIP2LUUvEyMrkt0rZa3m0Z8GsKyNK7SRLfTG6aAvZBHz3kHgJT4T56QThFedAiTXLwr1rY
    c/Uf5kEC/YHvunw4y3ZPvMDPvdCOOXpo/ZyfgCOrAcg7rKcJlLvPFmbc/II6E7LktPYhPgf53chaAe51v/sUSfCrqY98/s
    """)
    static let acceptedFingerprint = "9B:0F:19:04:D9:99:22:F3:7C:7D:AC:80:58:A6:31:42:3E:C5:EC:5F:D4:52:D8:D3:06:1C:E3:8C:51:D8:88:1C"
    static let otherFingerprint = "FD:AA:D8:5E:89:AE:36:D2:36:F3:9E:1A:63:B7:28:7B:6D:32:BB:9B:C9:21:89:C3:10:AA:0B:E7:8D:46:BA:7A"

    private static func make(_ base64: String) -> Data {
        Data(base64Encoded: base64, options: .ignoreUnknownCharacters)!
    }

    static func trust(_ der: Data) throws -> SecTrust {
        let certificate = try #require(SecCertificateCreateWithData(nil, der as CFData))
        var trust: SecTrust?
        SecTrustCreateWithCertificates(certificate, SecPolicyCreateSSL(true, "localhost" as CFString), &trust)
        return try #require(trust)
    }
}

@Suite("Server certificate trust")
struct ServerTrustPolicyTests {
    @Test("A self-signed certificate is refused by default, and reported as openssl shows it")
    func refusedByDefault() throws {
        let verdict = try ServerTrustPolicy(trustedFingerprint: nil)
            .evaluate(TestCertificate.trust(TestCertificate.accepted), host: "localhost")
        #expect(verdict == .untrusted(ServerCertificate(
            fingerprint: TestCertificate.acceptedFingerprint,
            subject: "Boardly test a")))
    }

    @Test("The accepted certificate passes, even under another host name")
    func acceptedCertificate() throws {
        let policy = ServerTrustPolicy(trustedFingerprint: TestCertificate.acceptedFingerprint)
        #expect(try policy.evaluate(TestCertificate.trust(TestCertificate.accepted), host: "localhost") == .trusted)
        #expect(try policy.evaluate(TestCertificate.trust(TestCertificate.accepted), host: "192.168.1.20") == .trusted)
    }

    @Test("Accepting one certificate doesn't let another one through")
    func otherCertificateRefused() throws {
        let verdict = try ServerTrustPolicy(trustedFingerprint: TestCertificate.acceptedFingerprint)
            .evaluate(TestCertificate.trust(TestCertificate.other), host: "localhost")
        #expect(verdict == .untrusted(ServerCertificate(
            fingerprint: TestCertificate.otherFingerprint,
            subject: "Boardly test b")))
    }

    @Test("The WebSocket applies the same rule", arguments: [
        (nil, false),
        (TestCertificate.acceptedFingerprint, true),
        (TestCertificate.otherFingerprint, false),
    ] as [(String?, Bool)])
    func socketValidator(fingerprint: String?, accepted: Bool) throws {
        var passed: Bool?
        try SocketCertificateValidator(policy: ServerTrustPolicy(trustedFingerprint: fingerprint))
            .evaluateTrust(trust: TestCertificate.trust(TestCertificate.accepted), domain: "localhost") { state in
                if case .success = state { passed = true } else { passed = false }
            }
        #expect(passed == accepted)
    }

    @Test("The WebSocket always validates certificates, and skips URLSession polling only for an accepted one")
    func socketConfiguration() {
        let standard = SocketIOTransport.configuration(basePath: "", trustedFingerprint: nil).map(\.description)
        #expect(standard.contains("security"))
        #expect(!standard.contains("forceWebsockets"))
        let accepted = SocketIOTransport.configuration(basePath: "", trustedFingerprint: "AA").map(\.description)
        #expect(accepted.contains("security"))
        #expect(accepted.contains("forceWebsockets"))
    }
}

@Suite("Certificate trust store")
struct CertificateTrustStoreTests {
    @Test("Trust is scoped to one profile and can be cleared")
    func scoped() throws {
        let keychain = MockKeychainStore()
        let mine = CertificateTrustStore(profileID: UUID(), keychainStore: keychain)
        let other = CertificateTrustStore(profileID: UUID(), keychainStore: keychain)

        try mine.trust(ServerCertificate(fingerprint: "AA:BB", subject: nil))
        #expect(mine.trustedFingerprint() == "AA:BB")
        #expect(other.trustedFingerprint() == nil)

        try mine.clear()
        #expect(mine.trustedFingerprint() == nil)
    }
}

@Suite("ProfileHTTPClient — routing")
struct ProfileHTTPClientTests {
    private let keychain = MockKeychainStore()
    private let system = MockHTTPClient()

    private func makeClient(trusting fingerprint: String? = nil) throws -> ProfileHTTPClient {
        // Port 1 refuses connections: reaching it would fail the test, not leave the machine.
        let profile = makeProfile(baseURL: URL(string: "https://localhost:1")!)
        let store = CertificateTrustStore(profileID: profile.id, keychainStore: keychain)
        if let fingerprint { try store.trust(ServerCertificate(fingerprint: fingerprint, subject: nil)) }
        system.stub(json: "{}")
        return ProfileHTTPClient(profile: profile, trustStore: store, systemClient: system)
    }

    @Test("Without an accepted certificate, the profile's server goes through URLSession")
    func systemByDefault() async throws {
        _ = try await makeClient().data(for: URLRequest(url: #require(URL(string: "https://localhost:1/api"))))
        #expect(system.lastRequest != nil)
    }

    @Test("With one, any other origin still goes through URLSession", arguments: [
        "https://example.com/a.png", "https://localhost:2/a.png", "http://localhost:1/a.png",
    ])
    func otherOrigins(url: String) async throws {
        _ = try await makeClient(trusting: "AA").data(for: URLRequest(url: #require(URL(string: url))))
        #expect(system.lastRequest?.url?.absoluteString == url)
    }

    @Test("With one, the profile's own server never falls back to URLSession")
    func noFallback() async throws {
        let client = try makeClient(trusting: "AA")
        await #expect(throws: URLError.self) {
            _ = try await client.data(for: URLRequest(url: #require(URL(string: "https://localhost:1/api"))))
        }
        #expect(system.lastRequest == nil)
    }

    @Test("PlankaClient lets an untrusted certificate through as such, not as a network error")
    func typedError() async {
        let certificate = ServerCertificate(fingerprint: "AA", subject: nil)
        system.stubbedError = PlankaAPIError.untrustedCertificate(certificate)
        let client = PlankaClient(
            profile: makeProfile(),
            tokenStore: TokenStore(profileID: UUID(), keychainStore: keychain),
            httpClient: system)
        await #expect(throws: PlankaAPIError.untrustedCertificate(certificate)) { try await client.validateInstance() }
    }
}

@Suite("ProfileStore — certificate decisions")
@MainActor
struct ProfileStoreCertificateTests {
    private let store = ProfileStore(
        userDefaults: UserDefaults(suiteName: UUID().uuidString)!,
        keychainStore: MockKeychainStore())
    private let profile = makeProfile()
    private let certificate = ServerCertificate(fingerprint: "AA", subject: nil)

    init() { store.addProfile(profile) }

    @Test("Trusting stores the certificate and signals a reload")
    func trust() throws {
        store.didMeetUntrustedCertificate(certificate, profileID: profile.id)
        let challenge = try #require(store.certificateChallenge)
        #expect(!challenge.replacesTrusted)

        try store.trust(challenge)
        #expect(store.certificateChallenge == nil)
        #expect(store.trustRevision == 1)
        #expect(store.certificateTrustStore(for: profile.id).trustedFingerprint() == "AA")

        // A request sent before the decision fails after it.
        store.didMeetUntrustedCertificate(certificate, profileID: profile.id)
        #expect(store.certificateChallenge == nil)
    }

    @Test("A different certificate afterwards is flagged as a replacement")
    func replacement() throws {
        try store.certificateTrustStore(for: profile.id).trust(certificate)
        store.didMeetUntrustedCertificate(ServerCertificate(fingerprint: "BB", subject: nil), profileID: profile.id)
        #expect(store.certificateChallenge?.replacesTrusted == true)
    }

    @Test("A declined certificate isn't asked about again until the server is reopened")
    func decline() throws {
        store.didMeetUntrustedCertificate(certificate, profileID: profile.id)
        try store.decline(#require(store.certificateChallenge))
        store.didMeetUntrustedCertificate(certificate, profileID: profile.id)
        #expect(store.certificateChallenge == nil)
        #expect(store.certificateTrustStore(for: profile.id).trustedFingerprint() == nil)

        store.reconsiderCertificates(for: profile.id)
        store.didMeetUntrustedCertificate(certificate, profileID: profile.id)
        #expect(store.certificateChallenge != nil)
    }

    @Test("Another server's certificate never interrupts the active session")
    func otherProfile() {
        let active = makeProfile()
        store.addProfile(active)
        store.didMeetUntrustedCertificate(certificate, profileID: profile.id)
        store.setActiveProfile(id: active.id)
        #expect(store.certificateChallenge == nil)

        store.didMeetUntrustedCertificate(certificate, profileID: profile.id)
        #expect(store.certificateChallenge == nil)
    }

    @Test("Removing the server forgets its certificate")
    func removal() throws {
        try store.certificateTrustStore(for: profile.id).trust(certificate)
        store.removeProfile(id: profile.id)
        #expect(store.certificateTrustStore(for: profile.id).trustedFingerprint() == nil)
    }
}
