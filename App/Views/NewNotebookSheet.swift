import SwiftUI

/// A new notebook: its name and the paper of its first page. Everything is already chosen
/// (today's date as the name, the paper used last), so "צור" works at once.
struct NewNotebookSheet: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(\.dismiss) private var dismiss
    /// Called with the new notebook.
    let onCreate: (UUID) -> Void

    /// The name when the student leaves none.
    private let given: String
    @State private var title: String
    @State private var style: PageStyle
    @State private var cover: CoverChoice?
    @State private var covering = false
    /// The form's height as laid out; until then, about what it comes to.
    @State private var formHeight: CGFloat = 400
    /// The room the sheet's own bar takes above the form, and whatever the system keeps under it.
    @State private var bars: CGFloat = Size.head
    @FocusState private var isTyping: Bool

    init(title: String, style: PageStyle, onCreate: @escaping (UUID) -> Void) {
        given = title
        _title = State(initialValue: title)
        _style = State(initialValue: style)
        self.onCreate = onCreate
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "מחברת חדשה") {
                RoundKey("ביטול", "xmark") { dismiss() }
            } trailing: {
                RoundKey("יצירת המחברת", "checkmark", filled: true, action: create)
                    .accessibilityIdentifier("newNotebook.create")
            }
            ScrollView {
                form.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { formHeight = $0 }
            }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top + $0.safeAreaInsets.bottom } action: { bars = $0 + Size.head }
        }
        // What the sheet is sized by. In a window too low for it, the form scrolls.
        .frame(idealWidth: 680, idealHeight: formHeight + bars)
        .background(Color.box)
        .fittedSheet()
        .sheet(isPresented: $covering) {
            CoverPicker(design: cover?.shown.design, tint: cover?.shown.tint) { cover = $0 }.presented(with: store, thumbnails)
        }
    }

    /// The first page as it will look, beside the name and the paper.
    var form: some View {
        HStack(alignment: .top, spacing: Space.s7) {
            Image(uiImage: store.templates.picture(style, width: 200))
                .clipShape(RoundedRectangle(cornerRadius: Radius.key))
                .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color(UIColor.pageEdge)) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s2) {
                TextField("שם המחברת", text: $title)
                    .focused($isTyping)
                    .font(.app(.body))
                    .foregroundStyle(Color.text)
                    .multilineTextAlignment(.leading)
                    .submitLabel(.done)
                    .onSubmit(create)
                    .outlined(isTyping: isTyping)
                    .onTapGesture { isTyping = true }
                    .accessibilityIdentifier("newNotebook.name")
                FormLabel("נייר").padding(.top, Space.s4)
                PaperPicker(style: $style)
                FormLabel("גודל").padding(.top, Space.s4)
                SheetPicker(size: $style.size, sideways: $style.sideways)
                Button { covering = true } label: {
                    HStack(spacing: Space.s2) {
                        FormLabel("כריכה")
                        Spacer()
                        Text(cover.title).font(.app(.body)).foregroundStyle(Color.text)
                        Image(systemName: "chevron.forward").font(.iconSmall).foregroundStyle(Color.text3)
                    }
                    .frame(minHeight: Size.field)
                    .contentShape(Rectangle())
                }
                    .buttonStyle(PressStyle())
                    .padding(.top, Space.s2)
                    .accessibilityLabel("כריכה: \(cover.title)")
                    .accessibilityIdentifier("newNotebook.cover")
            }
        }
        .padding(.horizontal, Space.s7)
        .padding(.top, Space.s6)
        .padding(.bottom, Space.s7)
    }

    private func create() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let notebook = store.create(title: name.isEmpty ? given : name, style: style)
        if let cover {
            store.setCover(cover, in: notebook.id)
            store.lastTrashed = nil // the cover is a part of the new notebook, not a change to take back
        }
        dismiss()
        onCreate(notebook.id)
    }
}
