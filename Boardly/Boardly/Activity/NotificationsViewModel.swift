import BoardlyKit
import Foundation
import SwiftUI

@Observable
@MainActor
final class NotificationsViewModel {
    private let client: PlankaClient
    private(set) var payload: NotificationsPayload?
    private(set) var isLoading = false
    var error: String?

    init(client: PlankaClient) {
        self.client = client
    }

    var notifications: [PlankaNotification] {
        (payload?.notifications ?? []).sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
    }

    /// `GET /notifications` returns only *unread* notifications, so every item
    /// here is unread — the count doubles as the tab badge.
    var unreadCount: Int { payload?.notifications.count ?? 0 }

    func load() async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            payload = try await client.getNotifications()
        } catch {
            self.error = String(localized: "Couldn’t load notifications.")
        }
    }

    /// Mark one notification read — optimistically remove it (the list is
    /// unread-only), rolling back with a reload if the request fails.
    func markRead(_ notification: PlankaNotification) async {
        guard let current = payload else { return }
        payload = NotificationsPayload(
            notifications: current.notifications.filter { $0.id != notification.id },
            users: current.users)
        do {
            _ = try await client.setNotificationRead(id: notification.id, isRead: true)
        } catch {
            await load()
        }
    }

    /// Where a tapped notification leads: its card, opened on its board. Every PLANKA
    /// notification is about a card; when that card is gone, `BoardView` stays on the
    /// board. The payload carries no board name, so the header fills in once it loads.
    func route(for notification: PlankaNotification) -> AppRoute {
        .board(id: notification.boardId, name: "", focusCardId: notification.cardId)
    }

    func markAllRead() async {
        let previous = payload
        if let current = payload {
            payload = NotificationsPayload(notifications: [], users: current.users)
        }
        do {
            try await client.markAllNotificationsRead()
        } catch {
            payload = previous
            self.error = String(localized: "Couldn’t mark all as read.")
        }
    }

    // MARK: - Presentation helpers

    func creatorName(_ notification: PlankaNotification) -> String {
        payload?.creator(of: notification)?.name ?? String(localized: "Someone")
    }

    /// The card name carried in the notification's free-form `data` payload.
    func cardName(_ notification: PlankaNotification) -> String? {
        guard let dict = notification.data.value as? [String: AnyCodable] else { return nil }
        if let card = dict["card"]?.value as? [String: AnyCodable],
           let name = card["name"]?.value as? String { return name }
        return nil
    }

    /// A short excerpt of a comment, when the notification carries one.
    func excerpt(_ notification: PlankaNotification) -> String? {
        (notification.data.value as? [String: AnyCodable])?["text"]?.value as? String
    }

    /// The list a moved card landed in, when the notification names it.
    func destinationListName(_ notification: PlankaNotification) -> String? {
        let data = notification.data.value as? [String: AnyCodable]
        return (data?["toList"]?.value as? [String: AnyCodable])?["name"]?.value as? String
    }

    /// A rendered line — actor + action + subject — with the names emphasized (bold),
    /// matching the Activity design. One localized format per phrase, so translators
    /// own the word order; the names are then found back in the result.
    func line(for notification: PlankaNotification) -> AttributedString {
        let actor = creatorName(notification)
        let card = cardName(notification) ?? String(localized: "a card")
        let list = notification.type == "moveCard" ? destinationListName(notification) : nil

        let phrase = switch notification.type {
        case "mentionInComment": String(localized: "\(actor) mentioned you in \(card)")
        case "commentCard": String(localized: "\(actor) commented on \(card)")
        case "addMemberToCard": String(localized: "\(actor) assigned you to \(card)")
        case "moveCard":
            if let list {
                String(localized: "\(actor) moved \(card) to \(list)")
            } else {
                String(localized: "\(actor) moved \(card)")
            }
        default: String(localized: "\(actor) updated \(card)")
        }

        var result = AttributedString(phrase)
        result.font = .sans(13.5, relativeTo: .subheadline)
        var searchStart = result.startIndex
        for name in [actor, card, list].compactMap(\.self) {
            guard let range = result[searchStart...].range(of: name) else { continue }
            result[range].font = .sans(13.5, .bold, relativeTo: .subheadline)
            searchStart = range.upperBound
        }
        return result
    }

    func relativeTime(_ notification: PlankaNotification) -> String {
        guard let date = notification.createdAt else { return "" }
        return date.formatted(.relative(presentation: .named))
    }

    /// Recency bucket for section grouping: 0 today, 1 this week, 2 earlier.
    func bucket(_ notification: PlankaNotification) -> Int {
        guard let date = notification.createdAt else { return 2 }
        if Calendar.current.isDateInToday(date) { return 0 }
        if date > Date().addingTimeInterval(-7 * 86400) { return 1 }
        return 2
    }
}
