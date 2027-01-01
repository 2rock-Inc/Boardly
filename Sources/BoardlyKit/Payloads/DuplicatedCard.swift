import Foundation

/// Result of `POST /cards/{id}/duplicate`: the copy, and the copies of what the original
/// carried. Real-time events only announce the card itself, so these must be kept.
public struct DuplicatedCard: Decodable, Sendable {
    public let card: Card
    let included: Included

    struct Included: Decodable {
        let cardMemberships: [CardMembership]?
        let cardLabels: [CardLabel]?
        let taskLists: [TaskList]?
        let tasks: [PlankaTask]?
        let attachments: [Attachment]?
        let customFieldGroups: [CustomFieldGroup]?
        let customFields: [CustomField]?
        let customFieldValues: [CustomFieldValue]?
    }

    private enum CodingKeys: String, CodingKey {
        case card = "item", included
    }
}
