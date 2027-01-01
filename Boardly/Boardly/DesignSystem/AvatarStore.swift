import BoardlyKit
import Observation
import UIKit

/// User photos of one server profile, kept in memory for the session. A photo's address
/// changes whenever the user changes it, so an entry never goes stale.
@Observable
@MainActor
final class AvatarStore {
    private(set) var images: [String: UIImage] = [:]
    private var requested: Set<String> = []
    private let client: PlankaClient

    init(client: PlankaClient) {
        self.client = client
    }

    /// Load the photo at `rawURL` (`User.avatarURL`) once, however many avatars show it.
    func load(_ rawURL: String) async {
        guard requested.insert(rawURL).inserted else { return }
        // Its own task: the avatar that asked may scroll away while others still wait.
        let data = await Task { [client] in await client.avatarData(rawURL: rawURL) }.value
        if let image = data.flatMap(UIImage.init(data:)) {
            images[rawURL] = image
        } else {
            requested.remove(rawURL)
        }
    }
}
