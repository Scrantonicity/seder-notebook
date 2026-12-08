import PencilKit
import SwiftUI

/// A new notebook: its name and the paper of its first page. Everything is already chosen
/// (today's date as the name, white lined paper), so "צור" works at once.
struct NewNotebookSheet: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Called with the new notebook.
    let onCreate: (UUID) -> Void

    @State private var title = NewNotebookSheet.defaultTitle()
    @State private var paper = Paper.lined
    @State private var color = PaperColor.white
    /// The form's height as laid out; until then, about what it comes to.
    @State private var formHeight: CGFloat = 400
    /// The room the sheet's own bar takes above the form, and whatever the system keeps under it.
    @State private var bars: CGFloat = 56

    /// "מחברת 6 בדצמ׳"
    static func defaultTitle(_ date: Date = .now) -> String {
        "מחברת " + date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "he")))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                form.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { formHeight = $0 }
            }
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top + $0.safeAreaInsets.bottom } action: { bars = $0 }
                .navigationTitle("מחברת חדשה")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("ביטול") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("צור") { create() }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.keyFill)
                            .accessibilityIdentifier("newNotebook.create")
                    }
                }
        }
        // What the sheet is sized by. In a window too low for it, the form scrolls.
        .frame(idealHeight: formHeight + bars)
        .fittedSheet()
    }

    /// The first page as it will look, beside the name and the paper.
    var form: some View {
        HStack(alignment: .top, spacing: 24) {
            Image(uiImage: PageImage.image(Page(id: UUID(), paper: paper, paperColor: color), ink: PKDrawing(),
                                           source: nil, width: 180, scale: 2))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.13)) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text("שם").font(.subheadline.weight(.medium))
                TextField("שם", text: $title)
                    .font(.title3)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                    .submitLabel(.done)
                    .onSubmit(create)
                    .accessibilityIdentifier("newNotebook.name")
                Text("נייר").font(.subheadline.weight(.medium)).padding(.top, 18)
                PaperPicker(paper: $paper, color: $color)
            }
        }
        .padding(24)
    }

    private func create() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let notebook = store.create(title: name.isEmpty ? Self.defaultTitle() : name, paper: paper, paperColor: color)
        dismiss()
        onCreate(notebook.id)
    }
}

private extension View {
    /// A sheet as tall as what it shows, and no taller.
    @ViewBuilder func fittedSheet() -> some View {
        if #available(iOS 18.0, *) {
            presentationSizing(.form.fitted(horizontal: false, vertical: true))
        } else {
            self
        }
    }
}
