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
    @State private var bars: CGFloat = 61

    /// "מחברת 6 בדצמ׳"
    static func defaultTitle(_ date: Date = .now) -> String {
        "מחברת " + date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "he")))
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "מחברת חדשה") {
                Button { dismiss() } label: { Text("ביטול").modifier(LinkLook()) }
                    .padding(.leading, -8)
            } trailing: {
                Button("צור") { create() }
                    .buttonStyle(KeyStyle(filled: true))
                    .accessibilityIdentifier("newNotebook.create")
            }
            ScrollView {
                form.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { formHeight = $0 }
            }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top + $0.safeAreaInsets.bottom } action: { bars = $0 + 61 }
        }
        // What the sheet is sized by. In a window too low for it, the form scrolls.
        .frame(idealWidth: 680, idealHeight: formHeight + bars)
        .fittedSheet()
    }

    /// The first page as it will look, beside the name and the paper.
    var form: some View {
        HStack(alignment: .top, spacing: 28) {
            Image(uiImage: PageImage.image(Page(id: UUID(), paper: paper, paperColor: color), ink: PKDrawing(),
                                           source: nil, width: 200, scale: 2))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color(UIColor.pageEdge)) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text("שם").font(.app(14, .medium)).foregroundStyle(Color.text2)
                TextField("שם", text: $title)
                    .font(.app(16.5))
                    .foregroundStyle(Color.text)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .background(Color.field, in: RoundedRectangle(cornerRadius: 5))
                    .submitLabel(.done)
                    .onSubmit(create)
                    .accessibilityIdentifier("newNotebook.name")
                Text("נייר").font(.app(14, .medium)).foregroundStyle(Color.text2).padding(.top, 12)
                PaperPicker(paper: $paper, color: $color)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 24)
        .padding(.bottom, 28)
    }

    private func create() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let notebook = store.create(title: name.isEmpty ? Self.defaultTitle() : name, paper: paper, paperColor: color)
        dismiss()
        onCreate(notebook.id)
    }
}
