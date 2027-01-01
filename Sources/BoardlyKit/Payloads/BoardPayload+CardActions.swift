import Foundation

/// Local side of the card menu: where a card goes, and what changes on the board.
public extension BoardPayload {
    /// PLANKA archives a card by moving it to this list, which every board has.
    var archiveList: PlankaList? { lists.first { $0.type == "archive" } }

    /// Whether `card` is already the first of its list.
    func isFirst(_ card: Card) -> Bool { siblings(of: card).first?.id == card.id }

    /// A position ahead of every other card of the list. PLANKA has no pinned state: the top
    /// of the list is the pin. The server spaces positions out again when they get tight.
    func topPosition(for card: Card) -> Double {
        guard let first = siblings(of: card).first(where: { $0.id != card.id }) else { return 65536 }
        return (first.position ?? 0) / 2
    }

    /// The position right below `card`, ahead of the next one.
    func positionBelow(_ card: Card) -> Double {
        let position = card.position ?? 0
        let next = siblings(of: card).first { ($0.position ?? 0) > position }?.position
        return next.map { (position + $0) / 2 } ?? position + 65536
    }

    private func siblings(of card: Card) -> [Card] {
        cards.filter { $0.listId == card.listId }.sorted { ($0.position ?? 0) < ($1.position ?? 0) }
    }

    /// Add a duplicated card. The matching real-time event may have come first, so anything
    /// already here is replaced.
    mutating func insert(_ copy: DuplicatedCard) {
        cards = cards.upserting([copy.card])
        cardMemberships = cardMemberships.upserting(copy.included.cardMemberships)
        cardLabels = cardLabels.upserting(copy.included.cardLabels)
        taskLists = taskLists.upserting(copy.included.taskLists)
        tasks = tasks.upserting(copy.included.tasks)
        attachments = attachments.upserting(copy.included.attachments)
        customFieldGroups = customFieldGroups.upserting(copy.included.customFieldGroups)
        customFields = customFields.upserting(copy.included.customFields)
        customFieldValues = customFieldValues.upserting(copy.included.customFieldValues)
    }

    /// The card as a Markdown document: title, link, description and task lists.
    func markdown(for card: Card, url: URL?) -> String {
        var blocks = ["# \(card.name)"]
        if let url { blocks.append("<\(url.absoluteString)>") }
        if let description = card.description, !description.isEmpty { blocks.append(description) }
        for taskList in taskLists(for: card) {
            blocks.append("## \(taskList.name)")
            let items = tasks(for: taskList).map { "- [\($0.isCompleted ? "x" : " ")] \($0.name)" }
            if !items.isEmpty { blocks.append(items.joined(separator: "\n")) }
        }
        return blocks.joined(separator: "\n\n")
    }
}

private extension Array where Element: Identifiable {
    func upserting(_ new: [Element]?) -> [Element] {
        guard let new, !new.isEmpty else { return self }
        let ids = Set(new.map(\.id))
        return filter { !ids.contains($0.id) } + new
    }
}
