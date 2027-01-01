import BoardlyKit
import SwiftUI

/// Bottom-sheet to create a board in a project.
struct NewBoardSheet: View {
    /// Creates the board; returns whether the sheet can close.
    let onCreate: (_ name: String, _ withLists: Bool) async -> Bool
    let error: String?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var withLists = true
    @State private var isSaving = false
    @FocusState private var nameFocused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "New Board", doneLabel: "Create", onCancel: { dismiss() }, onDone: {
                guard !trimmed.isEmpty else { return }
                Task {
                    isSaving = true
                    defer { isSaving = false }
                    if await onCreate(trimmed, withLists) { dismiss() }
                }
            })
            .disabled(isSaving)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let error {
                        Text(verbatim: error).font(.boardlyCallout).foregroundStyle(Color.boardlyDestructive)
                    }

                    BoardlyFieldLabel("Board name")
                    TextField("Board name", text: $name)
                        .focused($nameFocused)
                        .boardlyField()
                        .padding(.bottom, 10)

                    Toggle(isOn: $withLists) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Add Starter Lists")
                                .font(.sans(15, .bold))
                                .foregroundStyle(Color.boardlyInk)
                            Text(verbatim: BoardStarter.listNames.joined(separator: " · "))
                                .font(.sans(12, relativeTo: .caption))
                                .foregroundStyle(Color.boardlyTextTertiary)
                        }
                    }
                    .tint(.accentColor)
                    .boardlyCard()
                }
                .padding(20)
            }
        }
        .background(Color.boardlyBackground)
        .overlay {
            if isSaving { ProgressView().tint(.accentColor) }
        }
        .interactiveDismissDisabled(isSaving)
        .presentationDetents([.medium])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(26)
        .onAppear { nameFocused = true }
    }
}
