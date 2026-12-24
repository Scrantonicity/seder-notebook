import SwiftUI

/// Which tools are in the bar and in what order. A row is dragged by its handle; a tool that is
/// hidden goes behind the bar's last key and comes back with one tap. One tool always stays.
struct ToolOrderSheet: View {
    let tools: ToolState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: ToolWords.arrange) {
                Button { change { tools.barAsItCame } } label: { Text(ToolWords.ownOrder).modifier(LinkLook()) }
                    .padding(.leading, -Space.s2)
                    .disabled(tools.bar == tools.barAsItCame)
                    .accessibilityIdentifier("order.reset")
            } trailing: {
                Button { dismiss() } label: { Text("סיום").modifier(LinkLook()) }
                    .padding(.trailing, -Space.s2)
                    .accessibilityIdentifier("order.done")
            }
            List {
                Section {
                    ForEach(tools.bar, id: \.self) { kind in
                        row(kind, "minus.circle", ToolWords.hide(kind), enabled: tools.bar.count > 1) { tools.bar.filter { $0 != kind } }
                    }
                    .onMove { from, to in
                        var bar = tools.bar
                        bar.move(fromOffsets: from, toOffset: to)
                        tools.setBar(bar)
                    }
                } footer: {
                    Text(ToolWords.arrangeHint)
                }
                if !tools.folded.isEmpty {
                    Section(ToolWords.hiddenTools) {
                        ForEach(tools.folded, id: \.self) { kind in
                            row(kind, "plus.circle", ToolWords.show(kind)) { tools.bar + [kind] }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            // The handles show at once.
            .environment(\.editMode, .constant(.active))
        }
        .frame(idealWidth: 480)
        .presentationDetents([.large])
        .fittedSheet(vertical: false)
    }

    private func row(_ kind: ToolKind, _ icon: String, _ title: String, enabled: Bool = true, _ bar: @escaping () -> [ToolKind]) -> some View {
        HStack(spacing: Space.s4) {
            Image(systemName: kind.icon).font(.iconRow).foregroundStyle(Color.text2).frame(width: Size.iconColumn).accessibilityHidden(true)
            Text(kind.name).font(.app(.body)).foregroundStyle(Color.text)
            Spacer(minLength: Space.s3)
            Button { change(bar) } label: {
                Image(systemName: icon).font(.iconRow).foregroundStyle(Color.text2).modifier(TapTarget())
            }
            .buttonStyle(.borderless) // the button alone answers, not the row
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.35)
            .accessibilityLabel(title)
            .accessibilityIdentifier("order.\(kind.rawValue)")
        }
        .frame(minHeight: Size.control)
    }

    private func change(_ bar: () -> [ToolKind]) {
        let new = bar()
        withAnimation(Motion.calm) { tools.setBar(new) }
    }
}
