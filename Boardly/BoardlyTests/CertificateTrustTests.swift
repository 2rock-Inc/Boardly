//
//  CertificateTrustTests.swift
//  BoardlyTests
//
//  The self-signed certificate flow, end to end, against a TLS server on this device's
//  loopback interface. It has to run inside the app: App Transport Security, which refuses
//  such a certificate whatever a URLSession delegate says, only applies there.
//

import BoardlyKit
import Foundation
import Network
import Security
import Testing
@testable import Boardly

private final class MemoryKeychain: KeychainStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]
    func save(_ value: String, for key: String) throws { lock.withLock { values[key] = value } }
    func load(for key: String) throws -> String? { lock.withLock { values[key] } }
    func delete(for key: String) throws { lock.withLock { values[key] = nil } }
    var isEmpty: Bool { lock.withLock { values.isEmpty } }
}

/// Answers every request with the same PLANKA bootstrap, over TLS with a throwaway
/// self-signed certificate. The key below protects nothing: it exists for these tests.
private final nonisolated class LoopbackTLSServer: @unchecked Sendable {
    static let fingerprint = "9B:0F:19:04:D9:99:22:F3:7C:7D:AC:80:58:A6:31:42:3E:C5:EC:5F:D4:52:D8:D3:06:1C:E3:8C:51:D8:88:1C"

    private let listener: NWListener
    private let queue = DispatchQueue(label: "loopback-tls-server")

    init() throws {
        var items: CFArray?
        let archive = try #require(Data(base64Encoded: Self.identity, options: .ignoreUnknownCharacters))
        let options = [kSecImportExportPassphrase as String: "boardly-test"]
        try #require(SecPKCS12Import(archive as CFData, options as CFDictionary, &items) == errSecSuccess)
        let item = try #require((items as? [[String: Any]])?.first)
        let identity = item[kSecImportItemIdentity as String] as! SecIdentity

        let tls = NWProtocolTLS.Options()
        try sec_protocol_options_set_local_identity(tls.securityProtocolOptions, #require(sec_identity_create(identity)))
        listener = try NWListener(using: NWParameters(tls: tls), on: .any)
    }

    func start() async throws -> URL {
        listener.newConnectionHandler = { [queue] connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                guard data != nil else { return connection.cancel() }
                let body = #"{"item":{"version":"2.0","oidc":null}}"#
                let response = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
                connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    continuation.resume(returning: listener.port?.rawValue ?? 0)
                case let .failed(error):
                    listener.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
        return try #require(URL(string: "https://localhost:\(port)"))
    }

    func stop() { listener.cancel() }

    private static let identity = """
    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
    9WEBH2WF4ECOr7q2kPwe7iAgIIAA==
    """
}

@MainActor
@Suite("Self-signed certificates — adding a server")
struct CertificateTrustTests {
    private let keychain = MemoryKeychain()
    private let profileStore: ProfileStore

    init() throws {
        profileStore = try ProfileStore(
            userDefaults: #require(UserDefaults(suiteName: UUID().uuidString)),
            keychainStore: keychain)
    }

    @Test("The server is only added once its certificate is trusted")
    func trustThenAdd() async throws {
        let server = try LoopbackTLSServer()
        defer { server.stop() }
        let viewModel = AddServerViewModel(keychainStore: keychain)
        viewModel.urlText = try await server.start().absoluteString

        #expect(await viewModel.validateAndAdd(profileStore: profileStore) == nil)
        let challenge = try #require(viewModel.certificateChallenge)
        #expect(challenge.certificate.fingerprint == LoopbackTLSServer.fingerprint)
        #expect(!challenge.replacesTrusted)
        #expect(profileStore.profiles.isEmpty)
        #expect(keychain.isEmpty)

        try viewModel.trustCertificate()
        let added = await viewModel.retryPending(profileStore: profileStore)
        #expect(added?.id == challenge.profileID)
        #expect(profileStore.profiles.map(\.id) == [challenge.profileID])
        #expect(viewModel.error == nil)
    }

    @Test("Declining adds nothing and remembers nothing")
    func decline() async throws {
        let server = try LoopbackTLSServer()
        defer { server.stop() }
        let viewModel = AddServerViewModel(keychainStore: keychain)
        viewModel.urlText = try await server.start().absoluteString

        _ = await viewModel.validateAndAdd(profileStore: profileStore)
        viewModel.declineCertificate()

        #expect(viewModel.error != nil)
        #expect(await viewModel.retryPending(profileStore: profileStore) == nil)
        #expect(profileStore.profiles.isEmpty)
        #expect(keychain.isEmpty)
    }

    @Test("A certificate other than the trusted one is refused")
    func changedCertificate() async throws {
        let server = try LoopbackTLSServer()
        defer { server.stop() }
        let profile = try await ServerProfile(name: "Test", baseURL: server.start())
        let trustStore = CertificateTrustStore(profileID: profile.id, keychainStore: keychain)
        try trustStore.trust(ServerCertificate(
            fingerprint: "FD:AA:D8:5E:89:AE:36:D2:36:F3:9E:1A:63:B7:28:7B:6D:32:BB:9B:C9:21:89:C3:10:AA:0B:E7:8D:46:BA:7A",
            subject: nil))

        let client = PlankaClient(
            profile: profile,
            tokenStore: TokenStore(profileID: profile.id, keychainStore: keychain),
            httpClient: ProfileHTTPClient(profile: profile, trustStore: trustStore))
        await #expect { _ = try await client.validateInstance() } throws: { error in
            guard case let PlankaAPIError.untrustedCertificate(certificate) = error else { return false }
            return certificate.fingerprint == LoopbackTLSServer.fingerprint
        }
    }
}
