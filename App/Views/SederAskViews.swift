import SwiftUI

/// Over the notebooks: the newest question that waits to be solved by hand, and the key that makes
/// its page. The next one takes its place when it was opened.
struct AskRow: View {
    let desk: SederDesk
    let open: (NotebookLink) -> Void
    @Environment(\.dynamicTypeSize) private var letters

    var body: some View {
        let waiting = desk.waiting
        VStack(spacing: 0) {
            if let ask = waiting.first {
                let file = desk.file(of: ask)
                let comes = file.map { desk.coming[$0] != nil } ?? false, failed = file.map { desk.failed[$0] != nil } ?? false
                let row = letters.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s1)) : AnyLayout(HStackLayout(spacing: Space.s3))
                row {
                    VStack(alignment: .leading, spacing: Space.s1) {
                        Text(waiting.count == 1 ? "מחכה לך מסדר" : "מחכה לך מסדר, ועוד \(waiting.count - 1)")
                            .font(.app(.note)).foregroundStyle(Color.text2)
                        Text(ask.title).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(2)
                        if failed {
                            Text("עמוד המקור לא הגיע. אפשר לפתוח את השאלה בלעדיו.").font(.app(.note)).foregroundStyle(Color.caution)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: Space.s2)
                    Button { Task { if let place = await desk.open(ask) { open(place) } } } label: {
                        Text(comes ? "רגע, מביא…" : "לפתור").modifier(LinkLook())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(comes ? "השאלה בדרך" : "לפתור: \(ask.title)")
                    .accessibilityIdentifier("library.ask")
                }
                .padding(.vertical, Space.s2)
                .padding(.leading, Space.s4)
                .padding(.trailing, Space.s2)
                .frame(maxWidth: .infinity, minHeight: Size.control, alignment: .leading)
                .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color.edge) }
                .padding(.horizontal, LibraryView.margin)
                .padding(.bottom, Space.s5)
                .transition(.opacity)
            }
        }
        .animation(Motion.calm, value: waiting)
    }
}

/// In a notebook: that a question waits in the library, and no more. It takes no touch. It also
/// tells the desk when the pencil of this notebook is down. A view of its own, so that a question
/// that comes draws nothing else again.
struct AskMark: View {
    let desk: SederDesk
    let canvas: CanvasHandle
    let isHidden: Bool

    var body: some View {
        VStack(spacing: 0) {
            if !isHidden, !desk.waiting.isEmpty {
                Label("מחכה לך מסדר", systemImage: "tray")
                    .font(.app(.note))
                    .foregroundStyle(Color.text2)
                    .padding(.horizontal, Space.s3)
                    .padding(.vertical, Space.s1)
                    .background(Color.box, in: Capsule())
                    .overlay { Capsule().strokeBorder(Color.edge) }
                    .accessibilityLabel("מחכה לך שאלה מסדר, בספרייה")
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(Motion.calm, value: desk.waiting.isEmpty)
        .onAppear {
            desk.pens[ObjectIdentifier(canvas)] = { [weak canvas] in
                canvas.map { $0.view?.pencilDown == true || $0.writing.isOpen && $0.writing.strip.writing } ?? false
            }
        }
        .onDisappear { desk.pens[ObjectIdentifier(canvas)] = nil }
    }
}
