import BoardlyKit
import SwiftUI
import UIKit

struct CardDetailView: View {
    let cardId: String
    @Bindable var boardVM: BoardViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var isEditingName = false
    @State private var editedName = ""
    @State private var isEditingDescription = false
    @State private var editedDescription = ""
    @State private var newTaskName = ""
    @State private var addingTaskInListId: String?
    @FocusState private var taskFieldFocused: Bool
    @FocusState private var descriptionFocused: Bool
    @State private var showLabelsSheet = false
    @State private var showMembersSheet = false
    @State private var showDueDateSheet = false
    @State private var showAttachmentsSheet = false
    @State private var showCustomFieldsSheet = false
    @State private var comments: [Comment] = []
    @State private var commentsLoaded = false
    @State private var newComment = ""
    @State private var actions: [Action] = []
    @State private var topInset: CGFloat = 0
    /// Past the cover, or past the big title when there is none.
    @State private var isScrolled = false
    @State private var showDeleteConfirm = false
    @State private var showArchiveConfirm = false
    @State private var showShareSheet = false
    /// Short confirmation of an action that leaves no other trace on this screen.
    @State private var notice: LocalizedStringKey?

    private var card: Card? { boardVM.payload?.card(id: cardId) }

    /// A board viewer reads this card; every mutating affordance below is gated on
    /// these rather than left to fail with `E_FORBIDDEN` on tap.
    private var canEdit: Bool { boardVM.permissions.canEdit }
    private var canComment: Bool { boardVM.permissions.canComment }

    var body: some View {
        ZStack(alignment: .top) {
            Color.boardlyBackground.ignoresSafeArea()

            if let card, let payload = boardVM.payload {
                if card.coverAttachmentId != nil {
                    // The cover bleeds under the status bar with round buttons floating
                    // on it; once it scrolls away the compact header takes over.
                    content(card: card, payload: payload)
                    coverButtons(card: card, payload: payload)
                        .opacity(isScrolled ? 0 : 1)
                        .allowsHitTesting(!isScrolled)
                        .accessibilityHidden(isScrolled)
                    compactHeader(card: card, payload: payload, showsTitle: true)
                        .opacity(isScrolled ? 1 : 0)
                        .allowsHitTesting(isScrolled)
                        .accessibilityHidden(!isScrolled)
                        .animation(.easeInOut(duration: 0.2), value: isScrolled)
                } else {
                    // No cover: the header is always there, so nothing ever scrolls
                    // underneath a floating button. Its title appears once the big
                    // one is gone.
                    VStack(spacing: 0) {
                        compactHeader(card: card, payload: payload, showsTitle: isScrolled)
                            .animation(.easeInOut(duration: 0.2), value: isScrolled)
                        content(card: card, payload: payload)
                    }
                }
            } else {
                ProgressView().tint(.accentColor)
            }
        }
        .overlay(alignment: .bottom) {
            if let notice { noticeBanner(notice) }
        }
        .animation(.easeInOut(duration: 0.2), value: notice)
        .toolbar(.hidden, for: .navigationBar)
        // The comment bar owns the bottom edge here; the tab bar would stack on it.
        .toolbar(.hidden, for: .tabBar)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { topInset = proxy.safeAreaInsets.top }
                    .onChange(of: proxy.safeAreaInsets.top) { _, new in topInset = new }
            }
        }
        .safeAreaInset(edge: .bottom) {
            // Commenting is the one write a viewer may be granted — but only if the
            // membership says so, which is a separate permission from editing.
            if card != nil, canComment { commentInputBar }
        }
        .task {
            if let loaded = await boardVM.loadComments(cardId: cardId) {
                comments = loaded
                commentsLoaded = true
            }
            actions = await boardVM.loadActions(cardId: cardId)
        }
        .sheet(isPresented: $showLabelsSheet) {
            CardLabelsSheet(cardId: cardId, boardVM: boardVM)
        }
        .sheet(isPresented: $showMembersSheet) {
            CardMembersSheet(cardId: cardId, boardVM: boardVM)
        }
        .sheet(isPresented: $showDueDateSheet) {
            CardDueDateSheet(cardId: cardId, boardVM: boardVM)
        }
        .sheet(isPresented: $showAttachmentsSheet) {
            CardAttachmentsSheet(cardId: cardId, boardVM: boardVM)
        }
        .sheet(isPresented: $showCustomFieldsSheet) {
            CardCustomFieldsSheet(cardId: cardId, boardVM: boardVM)
        }
        .sheet(isPresented: $showShareSheet) {
            if let card, let payload = boardVM.payload {
                ShareCardSheet(
                    card: card,
                    payload: payload,
                    url: boardVM.webURL(for: card),
                    onCopied: { notice = "Copied" })
            }
        }
        .alert("Archive card?", isPresented: $showArchiveConfirm) {
            Button("Archive") { archiveCard() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The card leaves the board. You can restore it from the board’s archive in PLANKA’s web app.")
        }
        .alert("Delete card?", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) { deleteCard() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the card and its content.")
        }
        .alert("Couldn’t save card", isPresented: Binding(
            get: { boardVM.error != nil },
            set: { if !$0 { boardVM.error = nil } }))
        {
            Button("OK", role: .cancel) {}
        } message: {
            Text(boardVM.error ?? "")
        }
    }

    // MARK: - Header

    private static let coverHeight: CGFloat = 180

    /// Back + "…" as round translucent buttons over the cover.
    private func coverButtons(card: Card, payload: BoardPayload) -> some View {
        HStack(spacing: 0) {
            Button { dismiss() } label: { coverButtonLabel("chevron.left") }
                .boardlyTapTarget("Back")
            Spacer(minLength: 0)
            Button { showShareSheet = true } label: { coverButtonLabel("square.and.arrow.up") }
                .boardlyTapTarget("Share card")
            if canEdit {
                cardMenu(card: card, payload: payload) { coverButtonLabel("ellipsis") }
            }
        }
        .padding(.horizontal, 12)
    }

    /// Always dark on white, in both color schemes: it sits on a photo.
    private func coverButtonLabel(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.black.opacity(0.88))
            .frame(width: 36, height: 36)
            .background(.white.opacity(0.92), in: Circle())
            .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
    }

    private func compactHeader(card: Card, payload: BoardPayload, showsTitle: Bool) -> some View {
        HStack(spacing: 0) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
            }
            .boardlyTapTarget("Back")
            Text(verbatim: card.name)
                .font(.sans(15, .bold, relativeTo: .headline))
                .lineLimit(1)
                .opacity(showsTitle ? 1 : 0)
                .accessibilityHidden(!showsTitle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { showShareSheet = true } label: {
                Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .semibold))
            }
            .boardlyTapTarget("Share card")
            if canEdit {
                cardMenu(card: card, payload: payload) {
                    Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold))
                }
            }
        }
        .foregroundStyle(Color.boardlyInk)
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
        .background(Color.boardlyBackground.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.boardlySeparator).frame(height: 1).opacity(showsTitle ? 1 : 0)
        }
    }

    private func cardMenu(
        card: Card,
        payload: BoardPayload,
        @ViewBuilder label: () -> some View) -> some View
    {
        Menu {
            Button { startEditingName(card) } label: {
                SwiftUI.Label("Edit title", systemImage: "pencil")
            }
            Menu {
                ForEach(payload.sortedLists().filter { $0.id != card.listId }) { list in
                    Button { Task { await boardVM.moveCard(card, to: list) } } label: {
                        Text(verbatim: list.name ?? String(localized: "Untitled"))
                    }
                }
            } label: {
                SwiftUI.Label("Move to", systemImage: "arrow.right")
            }
            Button { duplicateCard(card) } label: {
                SwiftUI.Label("Duplicate", systemImage: "plus.square.on.square")
            }
            Button { pinCard(card) } label: {
                SwiftUI.Label("Pin to Top", systemImage: "pin")
            }
            .disabled(payload.isFirst(card))
            if payload.archiveList != nil {
                Button { showArchiveConfirm = true } label: {
                    SwiftUI.Label("Archive", systemImage: "archivebox")
                }
            }
            Divider()
            Button(role: .destructive) { showDeleteConfirm = true } label: {
                SwiftUI.Label("Delete Card", systemImage: "trash")
            }
        } label: {
            label()
        }
        .boardlyTapTarget("Card menu")
    }

    // MARK: - Content

    private func content(card: Card, payload: BoardPayload) -> some View {
        let hasCover = card.coverAttachmentId != nil
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if hasCover {
                    coverHero(url: payload.coverURL(for: card))
                }

                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 0) {
                        labelRow(payload.labels(for: card)).padding(.bottom, 13)
                        titleField(card: card).padding(.bottom, 7)
                        metaSubtitle(card: card, payload: payload)
                    }
                    .padding(.bottom, 4)

                    if canEdit { quickActions.padding(.bottom, 4) }

                    if let due = card.dueDate { dueDateSection(due, card: card) }

                    descriptionSection(card: card)

                    ForEach(payload.taskLists(for: card)) { taskList in
                        taskListSection(taskList: taskList, payload: payload)
                    }

                    customFieldsSection(card: card, payload: payload)

                    let cardAttachments = payload.attachments(for: card)
                    if !cardAttachments.isEmpty {
                        attachmentsSection(cardAttachments)
                    }

                    // The stopwatch writes to the card, so it's an editor affordance.
                    if canEdit { chronoSection(card: card) }

                    commentsSection(card: card).padding(.top, 6)
                    if !actions.isEmpty { activitySection(payload: payload).padding(.top, 6) }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.boardlyBackground)
                .clipShape(.rect(
                    topLeadingRadius: hasCover ? 22 : 0,
                    topTrailingRadius: hasCover ? 22 : 0,
                    style: .continuous))
                .padding(.top, hasCover ? -18 : 0)
            }
        }
        .ignoresSafeArea(edges: hasCover ? .top : [])
        .scrollDismissesKeyboard(.immediately)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > (hasCover ? Self.coverHeight - 62 : 76)
        } action: { _, scrolled in
            isScrolled = scrolled
        }
    }

    // MARK: - Cover (shown only when the card has a cover attachment)

    private func coverHero(url: URL?) -> some View {
        CoverImageView(url: url, height: Self.coverHeight + topInset) { await boardVM.loadImage(url: $0) }
    }

    // MARK: - Labels

    private func labelRow(_ labels: [BoardlyKit.Label]) -> some View {
        WrappingHStack(spacing: 6) {
            ForEach(labels) { label in
                Button { showLabelsSheet = true } label: {
                    LabelPill(label: label, size: 11, horizontalPadding: 10, verticalPadding: 3, cornerRadius: 7)
                }
                .buttonStyle(.plain)
                .allowsHitTesting(canEdit)
            }
            if canEdit {
                Button { showLabelsSheet = true } label: {
                    Text("+ Label")
                        .font(.sans(11, .bold, relativeTo: .caption))
                        .foregroundStyle(Color.boardlyTextSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.boardlyEmptyRing, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                        .contentShape(Rectangle().inset(by: -10))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Title

    @ViewBuilder
    private func titleField(card: Card) -> some View {
        if isEditingName {
            TextField("Card title", text: $editedName, axis: .vertical)
                .font(.boardlyDetailTitle)
                .tracking(-0.46)
                .foregroundStyle(Color.boardlyInk)
                .onSubmit { saveCardName(card: card) }
                .submitLabel(.done)
        } else {
            Text(card.name)
                .font(.boardlyDetailTitle)
                .tracking(-0.46)
                .foregroundStyle(Color.boardlyInk)
                .onTapGesture {
                    guard canEdit else { return }
                    startEditingName(card)
                }
        }
    }

    /// "in To Do · created by Alice · 3 days ago" — one catalog phrase per shape, so
    /// each locale owns its word order. Names are interpolated as verbatim `Text`:
    /// server data is never parsed as markdown.
    private func metaSubtitle(card: Card, payload: BoardPayload) -> some View {
        let listName = payload.sortedLists().first { $0.id == card.listId }?.name ?? "—"
        let list = Text(verbatim: listName).fontWeight(.bold)
        let creator = card.creatorUserId.flatMap { id in payload.users.first { $0.id == id } }
        let created = card.createdAt?.formatted(.relative(presentation: .named))

        let phrase = switch (creator?.name, created) {
        case let (name?, created?): Text("in \(list) · created by \(name) · \(created)")
        case let (name?, nil): Text("in \(list) · created by \(name)")
        case let (nil, created?): Text("in \(list) · \(created)")
        case (nil, nil): Text("in \(list)")
        }
        return phrase
            .font(.sans(12.5, relativeTo: .subheadline))
            .foregroundStyle(Color.boardlyTextSecondary)
    }

    // MARK: - Quick actions

    private var quickActions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                quickAction("Members", systemImage: "person.2") { showMembersSheet = true }
                quickAction("Due date", systemImage: "calendar") { showDueDateSheet = true }
                quickAction("Attach", systemImage: "paperclip") { showAttachmentsSheet = true }
            }
            .padding(.horizontal, 20)
        }
        // Bleed to the screen edges so a chip scrolls off rather than being cut.
        .padding(.horizontal, -20)
    }

    private func quickAction(
        _ title: LocalizedStringKey,
        systemImage: String,
        action: @escaping () -> Void) -> some View
    {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                Text(title)
                    .font(.sans(13, .semibold, relativeTo: .subheadline))
                    .foregroundStyle(Color.boardlyInk)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(Color.boardlySurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.boardlySeparator, lineWidth: 1))
            .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
    }

    private func dueDateSection(_ due: Date, card: Card) -> some View {
        Button { showDueDateSheet = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "calendar")
                Text(due.formatted(.dateTime.weekday().day().month().hour().minute()))
                    .font(.sans(14, .semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(DueStatus(due: due, isCompleted: card.isDueCompleted == true).color)
            .boardlyCard(padding: 13)
        }
        .buttonStyle(.plain)
        // Not `.disabled`: the due date is information a viewer still needs to read, and
        // dimming it would hide it to say "you may not edit this". It just stops being
        // tappable.
        .allowsHitTesting(canEdit)
    }

    /// Icon + bold title above or inside a section.
    private func sectionHeader(_ title: LocalizedStringKey, systemImage: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.boardlyMuted)
            Text(title)
                .font(.boardlySectionTitle)
                .foregroundStyle(Color.boardlyTextSecondary)
            Spacer(minLength: 0)
        }
    }

    // MARK: - Description

    /// Reads as rendered Markdown at its full height; tapping it (editors only) swaps in the
    /// field. A viewer without a description sees no section at all — a placeholder
    /// would invite them to do something the server will refuse.
    @ViewBuilder
    private func descriptionSection(card: Card) -> some View {
        let description = card.description ?? ""
        if isEditingDescription, canEdit {
            VStack(alignment: .leading, spacing: 9) {
                sectionHeader("Description", systemImage: "text.alignleft")
                // A vertical TextField grows with its content; a TextEditor would clip
                // long text in a second scroll view nested in the page.
                TextField("Add a description…", text: $editedDescription, axis: .vertical)
                    .font(.sans(14))
                    .lineSpacing(5)
                    .foregroundStyle(Color.boardlyInk)
                    .focused($descriptionFocused)
                    .onAppear { descriptionFocused = true }
                HStack(spacing: 20) {
                    Spacer(minLength: 0)
                    Button("Cancel") { isEditingDescription = false }
                        .foregroundStyle(Color.boardlyTextSecondary)
                    Button("Save") { saveDescription(card: card) }
                        .foregroundStyle(Color.accentColor)
                }
                .font(.sans(14, .bold))
            }
            .boardlyCard()
        } else if canEdit || !description.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                sectionHeader("Description", systemImage: "text.alignleft")
                if description.isEmpty {
                    Text("Add a description…")
                        .font(.sans(14))
                        .foregroundStyle(Color.boardlyTextTertiary)
                } else {
                    MarkdownText(description)
                        .foregroundStyle(Color.boardlyInk)
                }
            }
            .boardlyCard()
            .contentShape(Rectangle())
            // A tap gesture rather than a Button, which would swallow taps on links.
            .onTapGesture { if canEdit { startEditingDescription(description) } }
            .accessibilityActions {
                if canEdit {
                    Button("Edit description") { startEditingDescription(description) }
                }
            }
        }
    }

    private func startEditingDescription(_ description: String) {
        editedDescription = description
        isEditingDescription = true
    }

    // MARK: - Tasks

    private func attachmentsSection(_ attachments: [Attachment]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Attachments", systemImage: "paperclip")
            VStack(spacing: 0) {
                ForEach(Array(attachments.enumerated()), id: \.element.id) { index, attachment in
                    HStack(spacing: 12) {
                        Image(systemName: attachment.type == "link" ? "link" : "paperclip")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 32, height: 32)
                            .background(Color.boardlySurfaceSecondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Text(attachment.name)
                            .font(.boardlyCallout)
                            .foregroundStyle(Color.boardlyInk)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                    if index < attachments.count - 1 { Divider() }
                }
            }
        }
        .boardlyCard()
    }

    // MARK: - Custom fields (Phase 7)

    @ViewBuilder
    private func customFieldsSection(card: Card, payload: BoardPayload) -> some View {
        let groups = payload.customFieldGroups(for: card).filter { !payload.fields(in: $0).isEmpty }
        if !groups.isEmpty {
            Button { showCustomFieldsSheet = true } label: {
                VStack(alignment: .leading, spacing: 16) {
                    sectionHeader("Custom Fields", systemImage: "square.grid.2x2")
                    ForEach(groups) { group in
                        let fields = payload.fields(in: group)
                        VStack(alignment: .leading, spacing: 0) {
                            if let name = group.name, !name.isEmpty {
                                Text(name)
                                    .font(.boardlyCaption)
                                    .foregroundStyle(Color.boardlyTextSecondary)
                                    .padding(.bottom, 8)
                            }
                            ForEach(Array(fields.enumerated()), id: \.element.id) { index, field in
                                HStack(spacing: 12) {
                                    Text(field.name)
                                        .font(.sans(14, .semibold))
                                        .foregroundStyle(Color.boardlyInk)
                                    Spacer(minLength: 8)
                                    fieldValue(card: card, group: group, field: field, payload: payload)
                                }
                                .padding(.vertical, 9)
                                if index < fields.count - 1 { Divider() }
                            }
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            // Same reasoning as the due date: the values stay legible, only the tap
            // into the editing sheet goes away.
            .allowsHitTesting(canEdit)
            .boardlyCard()
        }
    }

    @ViewBuilder
    private func fieldValue(card: Card, group: CustomFieldGroup, field: CustomField, payload: BoardPayload) -> some View {
        if let content = payload.value(on: card, group: group, field: field)?.content,
           !content.isEmpty
        {
            Text(content)
                .font(.sans(14, .semibold))
                .foregroundStyle(Color.boardlyInk)
                .lineLimit(1)
                .multilineTextAlignment(.trailing)
        } else {
            Text("Empty")
                .font(.boardlyCallout)
                .italic()
                .foregroundStyle(Color.boardlyTextTertiary)
        }
    }

    private func taskListSection(taskList: TaskList, payload: BoardPayload) -> some View {
        let tasks = payload.tasks(for: taskList)
        let completed = tasks.filter(\.isCompleted).count
        let progress = tasks.isEmpty ? 0 : Double(completed) / Double(tasks.count)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(taskList.name)
                    .font(.boardlySectionTitle)
                    .foregroundStyle(Color.boardlyTextSecondary)
                Spacer()
                Text(verbatim: "\(completed)/\(tasks.count)")
                    .font(.sans(12, .bold, relativeTo: .caption))
                    .foregroundStyle(Color.accentColor)
            }

            if !tasks.isEmpty {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.boardlyNeutralFill)
                        Capsule().fill(Color.accentColor)
                            .frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 6)
            }

            ForEach(tasks) { task in
                HStack(spacing: 10) {
                    Button { Task { await boardVM.toggleTask(task) } } label: {
                        ZStack {
                            if task.isCompleted {
                                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.accentColor)
                                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(Color.boardlyOnAccent)
                            } else {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Color.boardlyEmptyRing, lineWidth: 2)
                            }
                        }
                        .frame(width: 21, height: 21)
                        .contentShape(Rectangle().inset(by: -11))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canEdit)
                    .accessibilityLabel(task.isCompleted ? "Mark task incomplete" : "Mark task complete")

                    Text(verbatim: task.name)
                        .font(.sans(14))
                        .strikethrough(task.isCompleted)
                        .foregroundStyle(task.isCompleted ? Color.boardlyMuted : Color.boardlyInk)

                    Spacer(minLength: 0)

                    if let assignee = payload.users.first(where: { $0.id == task.assigneeUserId }) {
                        AvatarView(name: assignee.name, photo: assignee.avatarURL, size: 22, bordered: false)
                    }
                }
                .swipeActions(edge: .trailing) {
                    if canEdit {
                        Button(role: .destructive) {
                            Task { await boardVM.deleteTask(task) }
                        } label: { SwiftUI.Label("Delete", systemImage: "trash") }
                    }
                }
            }

            if addingTaskInListId == taskList.id, canEdit {
                HStack(spacing: 12) {
                    Image(systemName: "circle").foregroundStyle(Color.boardlyTextTertiary).font(.system(size: 20))
                    TextField("New task", text: $newTaskName)
                        .font(.boardlyBody)
                        .focused($taskFieldFocused)
                        .onSubmit { submitTask(taskList: taskList) }
                }
            }

            if canEdit {
                Button {
                    addingTaskInListId = taskList.id
                    newTaskName = ""
                    taskFieldFocused = true
                } label: {
                    SwiftUI.Label("Add a task", systemImage: "plus")
                        .font(.sans(13.5, .semibold))
                        .foregroundStyle(Color.boardlyTextSecondary)
                }
            }
        }
        .boardlyCard()
    }

    // MARK: - Timer, activity, comments

    private func chronoSection(card: Card) -> some View {
        let sw = card.stopwatchValue
        let running = sw?.isRunning ?? false
        return HStack(spacing: 12) {
            Image(systemName: "stopwatch")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.accentColor)
            Text("Timer")
                .font(.boardlySectionTitle)
                .foregroundStyle(Color.boardlyInk)
            Spacer(minLength: 0)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(formatDuration(sw?.elapsed(now: context.date) ?? 0))
                    .font(.mono(16, .medium))
                    .foregroundStyle(running ? Color.accentColor : Color.boardlyTextSecondary)
            }
            Button { Task { await boardVM.toggleStopwatch(card) } } label: {
                Image(systemName: running ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .boardlyCard()
    }

    private func formatDuration(_ seconds: Int) -> String {
        String(format: "%02d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
    }

    private func activitySection(payload: BoardPayload) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Activity", systemImage: "clock.arrow.circlepath")
            ForEach(actions) { action in
                let author = payload.users.first { $0.id == action.userId }
                HStack(alignment: .top, spacing: 10) {
                    AvatarView(name: author?.name ?? "?", photo: author?.avatarURL, size: 28, bordered: false)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(actionText(action, author: author))
                            .font(.boardlyCallout)
                            .foregroundStyle(Color.boardlyInk)
                        if let date = action.createdAt {
                            Text(date.formatted(.relative(presentation: .named)))
                                .font(.boardlyMonoCaption)
                                .foregroundStyle(Color.boardlyTextTertiary)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func actionText(_ action: Action, author: User?) -> String {
        let who = author?.name ?? String(localized: "Someone")
        switch action.type {
        case "createCard": return String(localized: "\(who) created the card")
        case "moveCard": return String(localized: "\(who) moved the card")
        case "addMemberToCard": return String(localized: "\(who) added a member")
        case "removeMemberFromCard": return String(localized: "\(who) removed a member")
        case "completeTask": return String(localized: "\(who) completed a task")
        case "uncompleteTask": return String(localized: "\(who) reopened a task")
        default: return String(localized: "\(who) updated the card")
        }
    }

    private func commentsSection(card: Card) -> some View {
        let count = commentsLoaded ? comments.count : (card.commentsTotal ?? 0)
        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Comments · \(count)", systemImage: "bubble.left")

            if commentsLoaded, comments.isEmpty {
                Text("No comments yet.")
                    .font(.boardlyCallout)
                    .foregroundStyle(Color.boardlyTextTertiary)
            } else {
                ForEach(comments) { comment in
                    CommentBubble(
                        comment: comment,
                        author: boardVM.payload?.users.first { $0.id == comment.userId },
                        canDelete: comment.userId == boardVM.currentUser?.id || canEdit,
                        onDelete: {
                            Task {
                                if await boardVM.deleteComment(id: comment.id, cardId: cardId) {
                                    comments.removeAll { $0.id == comment.id }
                                }
                            }
                        })
                }
            }
        }
    }

    private var commentInputBar: some View {
        HStack(spacing: 10) {
            if let user = boardVM.currentUser {
                AvatarView(name: user.name, photo: user.avatarURL, size: 30, bordered: false)
            }
            TextField("Add a comment…", text: $newComment, axis: .vertical)
                .font(.sans(14))
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .background(Color.boardlyNeutralFill, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            Button { sendComment() } label: {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.boardlyOnAccent)
                    .frame(width: 38, height: 38)
                    .background(Color.accentColor, in: Circle())
            }
            .accessibilityLabel("Send comment")
            .disabled(newComment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.boardlyHeaderSurface)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.boardlySeparator).frame(height: 1)
        }
    }

    private func sendComment() {
        let text = newComment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        Task {
            if let comment = await boardVM.postComment(cardId: cardId, text: text) {
                comments.append(comment)
                newComment = "" // clear only once the post succeeds — keep the text on failure
            }
        }
    }

    // MARK: - Helpers & actions

    private func startEditingName(_ card: Card) {
        editedName = card.name
        isEditingName = true
    }

    private func noticeBanner(_ text: LocalizedStringKey) -> some View {
        SwiftUI.Label(text, systemImage: "checkmark")
            .font(.sans(14, .semibold))
            .foregroundStyle(Color.boardlyInk)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .boardlySurfaceCard(cornerRadius: 20)
            .padding(.bottom, 14)
            .transition(.opacity)
            .task {
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled { notice = nil }
            }
    }

    private func duplicateCard(_ card: Card) {
        Task { if await boardVM.duplicateCard(card) { notice = "Copy added below this card" } }
    }

    private func pinCard(_ card: Card) {
        Task { if await boardVM.pinCard(card) { notice = "Moved to the top of the list" } }
    }

    private func archiveCard() {
        guard let card else { return }
        Task { if await boardVM.archiveCard(card) { dismiss() } }
    }

    private func deleteCard() {
        guard let card else { return }
        Task {
            await boardVM.deleteCard(card)
            dismiss()
        }
    }

    private func saveCardName(card: Card) {
        let name = editedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != card.name else { isEditingName = false; return }
        Task {
            await boardVM.updateCard(card, patch: CardPatch(name: name))
            isEditingName = false
        }
    }

    private func saveDescription(card: Card) {
        guard editedDescription != (card.description ?? "") else { isEditingDescription = false; return }
        Task {
            await boardVM.updateCard(card, patch: CardPatch(description: editedDescription))
            // Keep the draft on screen if the save failed, rather than discarding it.
            if boardVM.error == nil { isEditingDescription = false }
        }
    }

    private func submitTask(taskList: TaskList) {
        let name = newTaskName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            Task { await boardVM.createTask(in: taskList, name: name) }
        }
        newTaskName = ""
        addingTaskInListId = nil
    }
}

private struct CoverImageView: View {
    let url: URL?
    let height: CGFloat
    let load: (URL) async -> Data?
    @State private var image: UIImage?

    var body: some View {
        // As an overlay the filled image can't widen its container: laid out directly,
        // a landscape photo pushes the whole screen past the display edges.
        Color.clear
            .frame(height: height)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    LinearGradient(
                        colors: [Color.accentColor, Color.accentColor.opacity(0.7)],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .clipped()
            .task(id: url) {
                guard let url else { return }
                image = await load(url).flatMap(UIImage.init(data:))
            }
    }
}

private struct CommentBubble: View {
    let comment: Comment
    let author: User?
    /// Delete was previously offered on every comment, including other people's —
    /// the server refuses those. Own comments, or a board editor moderating.
    let canDelete: Bool
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AvatarView(name: author?.name ?? "?", photo: author?.avatarURL, size: 30, bordered: false)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(verbatim: author?.name ?? String(localized: "User"))
                        .font(.sans(12.5, .bold, relativeTo: .subheadline))
                        .foregroundStyle(Color.boardlyInk)
                    if let date = comment.createdAt {
                        Text(verbatim: "· \(date.formatted(.relative(presentation: .named)))")
                            .font(.sans(11, .medium, relativeTo: .caption))
                            .foregroundStyle(Color.boardlyTextSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .lineLimit(1)
                MarkdownText(comment.text, size: 13.5)
                    .foregroundStyle(Color.boardlyInk)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .boardlySurfaceCard(cornerRadius: 13)
        }
        .contextMenu {
            if canDelete {
                Button(role: .destructive, action: onDelete) {
                    SwiftUI.Label("Delete", systemImage: "trash")
                }
            }
        }
    }
}
