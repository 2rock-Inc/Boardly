import BoardlyKit
import SwiftUI

/// Bottom-sheet to create a project (design 03bis).
struct NewProjectSheet: View {
    let client: PlankaClient
    let onCreated: (Project) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel = NewProjectViewModel()
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "New Project", doneLabel: "Create", onCancel: { dismiss() }, onDone: {
                Task {
                    await viewModel.create(using: client)
                    if !viewModel.isIncomplete { finish() }
                }
            })
            .disabled(viewModel.isSaving)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    preview.padding(.bottom, 10)

                    if let error = viewModel.error {
                        Text(verbatim: error).font(.boardlyCallout).foregroundStyle(Color.boardlyDestructive)
                    }

                    BoardlyFieldLabel("Project Name")
                    TextField("Ex. Website 2026", text: $viewModel.name)
                        .focused($nameFocused)
                        .boardlyField()
                        .padding(.bottom, 10)

                    BoardlyFieldLabel("Description · optional")
                    TextField("What is this project for?", text: $viewModel.description, axis: .vertical)
                        .lineLimit(2 ... 5)
                        .boardlyField()
                        .padding(.bottom, 10)

                    BoardlyFieldLabel("Background")
                    gradients.padding(.bottom, 10)

                    Toggle(isOn: $viewModel.createsFirstBoard) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Create a First Board")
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
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color.boardlyBackground)
        .overlay {
            if viewModel.isSaving { ProgressView().tint(.accentColor) }
        }
        .interactiveDismissDisabled(viewModel.isSaving)
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(26)
        .onAppear { nameFocused = true }
        .alert("Project Created", isPresented: $viewModel.isIncomplete) {
            Button("OK") { finish() }
        } message: {
            Text("Its background or first board couldn’t be set up. You can do it from the project.")
        }
    }

    private func finish() {
        guard let project = viewModel.project else { return }
        onCreated(project)
        dismiss()
    }

    private var preview: some View {
        PlankaGradient.linear(viewModel.gradient)
            .frame(height: 104)
            .overlay(alignment: .bottomLeading) {
                Group {
                    if viewModel.name.isEmpty { Text("Project Name") } else { Text(verbatim: viewModel.name) }
                }
                .font(.sans(18, .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(15)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var gradients: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 11) {
                ForEach(PlankaGradient.names, id: \.self) { name in
                    let isSelected = viewModel.gradient == name
                    Button { viewModel.gradient = name } label: {
                        PlankaGradient.linear(name)
                            .frame(width: 52, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .padding(4)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.accentColor, lineWidth: isSelected ? 2 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: name))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.horizontal, -20)
    }
}
