import PencilKit
import SwiftUI

/// A new diary: its year, the day its weeks begin on and its cover. Everything is already
/// chosen, so "צור" works at once.
struct DiarySheet: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(\.dismiss) private var dismiss
    let years: [Diary]
    /// Called with the new notebook.
    let onCreate: (UUID) -> Void

    @State private var year: Diary
    @State private var fromMonday = false
    @State private var cover: CoverChoice? = .design(.label, tint: Cover.colours[0].name)
    @State private var covering = false
    @State private var height: CGFloat = 400

    init(today: Day = Day(of: .now), onCreate: @escaping (UUID) -> Void) {
        years = Diary.offered(on: today)
        // Late in a year a diary is bought for the next.
        _year = State(initialValue: years[today.parts.month >= 10 ? 1 : 0])
        self.onCreate = onCreate
    }

    private var diary: Diary { Diary(year: year.start.parts.year, month: year.start.parts.month, fromMonday: fromMonday) }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "יומן חדש") {
                Button { dismiss() } label: { Text("ביטול").modifier(LinkLook()) }
                    .padding(.leading, -Space.s2)
            } trailing: {
                Button("צור") { create() }
                    .buttonStyle(KeyStyle(filled: true))
                    .accessibilityIdentifier("diary.create")
            }
            ScrollView {
                form.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
        }
        .frame(idealWidth: 680, idealHeight: height + Size.head + Size.hair)
        .fittedSheet()
        .sheet(isPresented: $covering) {
            CoverPicker(design: cover?.shown.design, tint: cover?.shown.tint) { cover = $0 }.presented(with: store, thumbnails)
        }
    }

    var form: some View {
        HStack(alignment: .top, spacing: Space.s7) {
            Image(uiImage: PageImage.image(diary.page(.month, diary.month(0)).sheet(), ink: PKDrawing(), source: nil, width: 200, scale: 2))
                .clipShape(RoundedRectangle(cornerRadius: Radius.key))
                .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color(UIColor.pageEdge)) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s2) {
                Text("שנה").font(.app(.note, .medium)).foregroundStyle(Color.text2)
                ChoiceRow(options: years.map { ($0, $0.title) }, choice: $year)
                Text("השבוע מתחיל ביום").font(.app(.note, .medium)).foregroundStyle(Color.text2).padding(.top, Space.s3)
                ChoiceRow(options: [(false, "ראשון"), (true, "שני")], choice: $fromMonday)
                Text("כריכה").font(.app(.note, .medium)).foregroundStyle(Color.text2).padding(.top, Space.s3)
                Button { covering = true } label: { KeyWords(title: cover.title, icon: "book.closed") }
                    .buttonStyle(KeyStyle())
                    .accessibilityLabel("כריכה: \(cover.title)")
                Text("שנה, חודשים, שבועות וימים, עם חגים ותאריך עברי. נוגעים באצבע בתאריך כדי לעבור אליו, וכותבים בעיפרון בכל מקום.")
                    .font(.app(.note)).foregroundStyle(Color.text2).padding(.top, Space.s3)
            }
        }
        .padding(.horizontal, Space.s7)
        .padding(.top, Space.s6)
        .padding(.bottom, Space.s7)
    }

    private func create() {
        let notebook = store.create(title: "יומן \(diary.title)", pages: diary.sheets())
        if let cover {
            store.setCover(cover, in: notebook.id)
            store.lastTrashed = nil // the cover is a part of the new diary, not a change to take back
        }
        dismiss()
        onCreate(notebook.id)
    }
}
