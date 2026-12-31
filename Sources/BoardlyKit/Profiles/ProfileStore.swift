import Foundation
import Observation

@MainActor
@Observable
public final class ProfileStore {
    public private(set) var profiles: [ServerProfile] = []
    public private(set) var activeProfileID: UUID?
    /// The profile whose session the server just ended, so the app can route to *its*
    /// login screen and say why. Reset as soon as a profile is activated.
    public private(set) var expiredProfileID: UUID?

    /// A certificate the active flow ran into and the user has yet to judge.
    public private(set) var certificateChallenge: CertificateChallenge?
    /// Changes whenever a certificate gets trusted, so screens that failed can reload.
    public private(set) var trustRevision = 0

    /// Certificates turned down since launch, not to be asked about on every request.
    private var declinedCertificates: Set<CertificateChallenge> = []
    private let keychainStore: any KeychainStoring
    private let userDefaults: UserDefaults
    private let profilesKey = "boardly.profiles"
    private let activeProfileKey = "boardly.activeProfileID"

    public init(userDefaults: UserDefaults = .standard, keychainStore: any KeychainStoring = KeychainStore()) {
        self.userDefaults = userDefaults
        self.keychainStore = keychainStore
        loadFromUserDefaults()
    }

    public var activeProfile: ServerProfile? {
        guard let id = activeProfileID else { return nil }
        return profiles.first { $0.id == id }
    }

    /// Adds a profile without activating it.
    ///
    /// An active profile stands for an *authenticated* session: `RootView` swaps to
    /// `MainView` as soon as `activeProfile` is non-nil. Activating a server the moment it
    /// is added would put the app in a session it holds no token for — and, because the
    /// swap is a full-screen cover, would bury the login screen the caller just pushed.
    /// Activation belongs to the login flow, which calls `setActiveProfile` once a token
    /// is stored.
    public func addProfile(_ profile: ServerProfile) {
        BoardlyLog.tag(.profile).icon("➕").info("Profile added", metadata: ["name": profile.name])
        profiles.append(profile)
        saveToUserDefaults()
    }

    public func removeProfile(id: UUID) {
        BoardlyLog.tag(.profile).icon("🗑️").info("Profile removed", metadata: ["id": id.uuidString])
        // Clear the profile's Keychain token here so every removal path is covered
        // (swipe-to-delete bypasses logout) — a deleted server must leave no
        // stranded, still-valid credential behind.
        try? TokenStore(profileID: id).clearToken()
        try? certificateTrustStore(for: id).clear()
        if certificateChallenge?.profileID == id { certificateChallenge = nil }
        profiles.removeAll { $0.id == id }
        if activeProfileID == id {
            activeProfileID = profiles.first?.id
            userDefaults.set(activeProfileID?.uuidString, forKey: activeProfileKey)
        }
        saveToUserDefaults()
    }

    public func setActiveProfile(id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        BoardlyLog.tag(.profile).icon("🔄").info("Active profile set", metadata: ["id": id.uuidString])
        if certificateChallenge?.profileID != id { certificateChallenge = nil }
        expiredProfileID = nil
        activeProfileID = id
        userDefaults.set(id.uuidString, forKey: activeProfileKey)
    }

    /// The server refused this profile's token: leave the session. Ignored when another
    /// profile is active by now — a late response must not close someone else's session.
    func sessionDidExpire(profileID: UUID) {
        guard activeProfileID == profileID else { return }
        expiredProfileID = profileID
        clearActiveProfile()
    }

    /// Read the profiles again if none were found at launch. iOS can start the app before
    /// the device is first unlocked, when `UserDefaults` silently reads as empty; without
    /// this the app would show the welcome screen as if every server were gone.
    public func reloadIfEmpty() {
        guard profiles.isEmpty else { return }
        loadFromUserDefaults()
    }

    /// Deactivate the current profile (return to the server picker) without
    /// removing it. Used by "switch server" / logout.
    public func clearActiveProfile() {
        BoardlyLog.tag(.profile).icon("🔄").info("Active profile cleared")
        activeProfileID = nil
        userDefaults.removeObject(forKey: activeProfileKey)
    }

    /// `httpClient` replaces the profile's own client, which handles its certificate.
    public func makeClient(for profile: ServerProfile, httpClient: (any HTTPClient)? = nil) -> PlankaClient {
        let tokenStore = TokenStore(profileID: profile.id)
        let profileID = profile.id
        return PlankaClient(
            profile: profile,
            tokenStore: tokenStore,
            httpClient: httpClient ?? makeHTTPClient(for: profile))
        { [weak self] in
            Task { @MainActor in self?.sessionDidExpire(profileID: profileID) }
        }
    }

    public func makeClientForActive(httpClient: (any HTTPClient)? = nil) -> PlankaClient? {
        guard let profile = activeProfile else { return nil }
        return makeClient(for: profile, httpClient: httpClient)
    }

    public func tokenStore(for profile: ServerProfile) -> TokenStore {
        TokenStore(profileID: profile.id)
    }

    // MARK: - Server certificates

    public func certificateTrustStore(for profileID: UUID) -> CertificateTrustStore {
        CertificateTrustStore(profileID: profileID, keychainStore: keychainStore)
    }

    private func makeHTTPClient(for profile: ServerProfile) -> ProfileHTTPClient {
        let profileID = profile.id
        return ProfileHTTPClient(profile: profile, trustStore: certificateTrustStore(for: profileID)) { [weak self] certificate in
            Task { @MainActor in self?.didMeetUntrustedCertificate(certificate, profileID: profileID) }
        }
    }

    func didMeetUntrustedCertificate(_ certificate: ServerCertificate, profileID: UUID) {
        guard profiles.contains(where: { $0.id == profileID }) else { return }
        // A late answer from another server must not interrupt the active session.
        guard activeProfileID == nil || activeProfileID == profileID else { return }
        let trusted = certificateTrustStore(for: profileID).trustedFingerprint()
        // A late answer to a request sent before the user accepted this very certificate.
        guard trusted != certificate.fingerprint else { return }
        let challenge = CertificateChallenge(profileID: profileID, certificate: certificate, replacesTrusted: trusted != nil)
        guard certificateChallenge == nil, !declinedCertificates.contains(challenge) else { return }
        certificateChallenge = challenge
    }

    /// The user accepted the certificate of `certificateChallenge`.
    public func trust(_ challenge: CertificateChallenge) throws {
        try certificateTrustStore(for: challenge.profileID).trust(challenge.certificate)
        certificateChallenge = nil
        trustRevision += 1
    }

    /// The user turned it down: connections keep failing, without asking again for this
    /// certificate until the app restarts or `reconsiderCertificates` is called.
    public func decline(_ challenge: CertificateChallenge) {
        declinedCertificates.insert(challenge)
        certificateChallenge = nil
    }

    /// The user is opening this server again, so a refused certificate may be asked about.
    public func reconsiderCertificates(for profileID: UUID) {
        declinedCertificates = declinedCertificates.filter { $0.profileID != profileID }
    }

    // MARK: - Persistence

    private func loadFromUserDefaults() {
        guard let data = userDefaults.data(forKey: profilesKey),
              let decoded = try? JSONDecoder().decode([ServerProfile].self, from: data)
        else { return }
        profiles = decoded
        // Restore only an explicitly stored active profile. Falling back to the first
        // one would re-enter a session nobody asked for: after "switch server" or logout
        // the stored key is deliberately absent, and a freshly added server has never had
        // one — in both cases the app must come back to the server picker.
        if let idString = userDefaults.string(forKey: activeProfileKey),
           let id = UUID(uuidString: idString),
           profiles.contains(where: { $0.id == id })
        {
            activeProfileID = id
        }
    }

    private func saveToUserDefaults() {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        userDefaults.set(data, forKey: profilesKey)
    }
}
