import PencilKit
import SwiftUI

/// A new notebook: its name and the paper of its first page. Everything is already chosen
/// (today's date as the name, the paper used last), so "צור" works at once.
struct NewNotebookSheet: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Called with the new notebook.
    let onCreate: (UUID) -> Void

    /// The name when the student leaves none.
    private let given: String
    @State private var title: String
    @State private var paper: Paper
    @State private var color: PaperColor
    /// The form's height as laid out; until then, about what it comes to.
    @State private var formHeight: CGFloat = 400
    /// The room the sheet's own bar takes above the form, and whatever the system keeps under it.
    @State private var bars: CGFloat = Size.head + Size.hair

    init(title: String, paper: Paper, color: PaperColor, onCreate: @escaping (UUID) -> Void) {
        given = title
        _title = State(initialValue: title)
        _paper = State(initialValue: paper)
        _color = State(initialValue: color)
        self.onCreate = onCreate
    }

    /// "מחברת 6 בדצמ׳"
    static func defaultTitle(_ date: Date = .now) -> String {
        "מחברת " + date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "he")))
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "מחברת חדשה") {
                Button { dismiss() } label: { Text("ביטול").modifier(LinkLook()) }
                    .padding(.leading, -Space.s2)
            } trailing: {
                Button("צור") { create() }
                    .buttonStyle(KeyStyle(filled: true))
                    .accessibilityIdentifier("newNotebook.create")
            }
            ScrollView {
                form.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { formHeight = $0 }
            }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top + $0.safeAreaInsets.bottom } action: { bars = $0 + Size.head + Size.hair }
        }
        // What the sheet is sized by. In a window too low for it, the form scrolls.
        .frame(idealWidth: 680, idealHeight: formHeight + bars)
        .fittedSheet()
    }

    /// The first page as it will look, beside the name and the paper.
    var form: some View {
        HStack(alignment: .top, spacing: Space.s7) {
            Image(uiImage: PageImage.image(Page(id: UUID(), paper: paper, paperColor: color), ink: PKDrawing(),
                                           source: nil, width: 200, scale: 2))
                .clipShape(RoundedRectangle(cornerRadius: Radius.key))
                .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color(UIColor.pageEdge)) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s2) {
                Text("שם").font(.app(.note, .medium)).foregroundStyle(Color.text2)
                TextField("שם", text: $title)
                    .font(.app(.body))
                    .foregroundStyle(Color.text)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, Space.s4)
                    .frame(minHeight: Size.field)
                    .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
                    .submitLabel(.done)
                    .onSubmit(create)
                    .accessibilityIdentifier("newNotebook.name")
                Text("נייר").font(.app(.note, .medium)).foregroundStyle(Color.text2).padding(.top, Space.s3)
                PaperPicker(paper: $paper, color: $color)
            }
        }
        .padding(.horizontal, Space.s7)
        .padding(.top, Space.s6)
        .padding(.bottom, Space.s7)
    }

    private func create() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let notebook = store.create(title: name.isEmpty ? given : name, paper: paper, paperColor: color)
        dismiss()
        onCreate(notebook.id)
    }
}
