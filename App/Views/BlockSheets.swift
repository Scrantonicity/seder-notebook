import SwiftUI

/// The screens that make a table and the like, over the page.
struct BlockSheets: ViewModifier {
    @Bindable var objects: PageObjects

    func body(content: Content) -> some View {
        content.sheet(item: $objects.sheet, onDismiss: goOn) { sheet in
            switch sheet {
            case .table: TableSheet { objects.insert(.table(rows: $0, columns: $1, header: $2)) }
            case .graph(let graph): GraphSheet(graph: graph, isNew: graph.string.isEmpty) { objects.insert(.graph($0)) }
            case .handwriting: HandwritingSheet(layer: objects.layer)
            case .formula(let latex): FormulaSheet(latex: latex) { objects.insert(.formula($0)) }
            }
        }
    }

    /// A text that was open under the screen goes on where it was.
    private func goOn() {
        objects.layer?.aim = nil
        objects.write {
            $0.asksNoMore()
            $0.becomeFirstResponder()
        }
        objects.asksOfText = false
    }
}

/// The frame all of these screens have: a name, a way out, and the one thing to do.
struct BlockScreen<Content: View>: View {
    let title: String
    let action: String
    var ready = true
    let done: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("ביטול") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(action) {
                            dismiss()
                            done()
                        }
                        .disabled(!ready)
                        .accessibilityIdentifier("block.done")
                    }
                }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}

/// How many rows and columns a new table has.
struct TableSheet: View {
    let add: (Int, Int, Bool) -> Void
    @State private var rows = 3
    @State private var columns = 3
    @State private var header = true

    var body: some View {
        BlockScreen(title: "טבלה חדשה", action: "הוספה", done: { add(rows, columns, header) }) {
            Form {
                Stepper("שורות: \(rows)", value: $rows, in: 1...TableBody.most.row)
                Stepper("עמודות: \(columns)", value: $columns, in: 1...TableBody.most.column)
                Toggle("שורת כותרת", isOn: $header)
            }
        }
        .presentationDetents([.height(300)])
    }
}
