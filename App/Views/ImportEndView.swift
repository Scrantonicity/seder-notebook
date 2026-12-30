import SwiftUI

/// The end of an import in which each file is a notebook: what came in, what was here already, and
/// what stayed out and why. It says only what has happened, and has no row for what did not.
struct ImportEndView: View {
    let end: ImportEnd
    /// What the key says: where it leads.
    let way: String
    let go: () -> Void
    /// Whether every name is listed, when there are many.
    @State private var listsAll = false
    /// Names shown before that.
    private static let few = 5

    private struct Row {
        var icon: String
        var tint: Color
        var ground: Color
        var title: String
        var note: String?
        var names: [ImportNote] = []
    }

    private var rows: [Row] {
        let (caution, pale) = (Color.caution, Color.pale(Color.caution))
        var rows: [Row] = []
        if !end.made.isEmpty {
            rows.append(Row(icon: "checkmark", tint: .accent, ground: .pale(.accent), title: Words.cameIn(end.made.count),
                            note: end.subjects.isEmpty ? nil : Words.inSubjects(end.subjects.count)))
        }
        if !end.here.isEmpty {
            rows.append(Row(icon: "doc.on.doc", tint: .text2, ground: .field, title: Words.wereHere(end.here.count), note: Words.notAgain(end.here.count), names: end.here))
        }
        if !end.partly.isEmpty {
            rows.append(Row(icon: "exclamationmark.circle", tint: caution, ground: pale, title: Words.cameInPartly(end.partly.count), names: end.partly))
        }
        if !end.out.isEmpty {
            rows.append(Row(icon: "exclamationmark.circle", tint: caution, ground: pale, title: Words.stayedOut(end.out.count), names: end.out))
        }
        return rows
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.title) { at, row in
                if at > 0 { Color.hair.frame(height: Size.hair) }
                line(row).padding(.vertical, Space.s5)
            }
            Button(action: go) { Text(way) }
                .buttonStyle(KeyStyle(filled: true, wide: true))
                .padding(.top, Space.s3)
                .accessibilityIdentifier("import.done")
        }
        .padding(.horizontal, Space.s7)
        .padding(.top, Space.s2)
        .padding(.bottom, Space.s6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("import.end")
    }

    private func line(_ row: Row) -> some View {
        HStack(alignment: .top, spacing: Space.s4) {
            Image(icon: row.icon)
                .font(.iconLarge)
                .foregroundStyle(row.tint)
                .frame(width: Size.control, height: Size.control)
                .background(row.ground, in: RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s2) {
                VStack(alignment: .leading, spacing: Space.nudge) {
                    Text(row.title).font(.appTitle(.heading)).foregroundStyle(Color.text)
                    if let note = row.note { Text(note).font(.app(.label)).foregroundStyle(Color.text2) }
                }
                .frame(minHeight: row.note == nil ? Size.control : 0)
                .accessibilityElement(children: .combine)
                let shown = listsAll || row.names.count <= Self.few + 1 ? row.names : Array(row.names.prefix(Self.few))
                ForEach(Array(shown.enumerated()), id: \.offset) { _, file in
                    // The name by itself, so that one in Latin letters does not turn the line around.
                    Text("\(Text(verbatim: "\u{2068}\(file.name)\u{2069}").font(.app(.label, .medium)).foregroundStyle(Color.text))\(Text(verbatim: file.why.isEmpty ? "" : ": \(file.why)"))")
                        .font(.app(.label)).foregroundStyle(Color.text2)
                }
                if shown.count < row.names.count {
                    Button { listsAll = true } label: { Text("עוד \(row.names.count - shown.count) קבצים").modifier(LinkLook()) }
                        .buttonStyle(PressStyle())
                        .accessibilityIdentifier("import.allNames")
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}
