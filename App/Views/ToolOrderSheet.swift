import SwiftUI

/// Which tools are in the bar and in what order. A row is dragged by its handle; a tool that is
/// hidden goes behind the bar's arrow and comes back with one tap. One tool always stays. A pen or
/// an eraser can stand in it more than once, each with choices of its own.
struct ToolOrderSheet: View {
    let tools: ToolState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: ToolWords.arrange) {
                Button { change { ToolState.ownBar } } label: { Text(ToolWords.ownOrder).modifier(LinkLook()) }
                    .padding(.leading, -Space.s2)
                    .disabled(tools.bar == ToolState.ownBar)
                    .accessibilityIdentifier("order.reset")
            } trailing: {
                Button { dismiss() } label: { Text("סיום").modifier(LinkLook()) }
                    .padding(.trailing, -Space.s2)
                    .accessibilityIdentifier("order.done")
            }
            List {
                Section {
                    ForEach(tools.bar, id: \.self) { slot in
                        row(slot, "minus.circle", ToolWords.hide(slot), enabled: tools.bar.count > 1) { tools.bar.filter { $0 != slot } }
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
                        ForEach(tools.folded, id: \.self) { slot in
                            row(slot, "plus.circle", ToolWords.show(slot)) { tools.bar + [slot] }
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

    private func row(_ slot: ToolSlot, _ icon: String, _ title: String, enabled: Bool = true, _ bar: @escaping () -> [ToolSlot]) -> some View {
        HStack(spacing: Space.s4) {
            // One of several of its kind is known by its colour.
            Image(systemName: slot.kind.icon).font(.iconRow)
                .foregroundStyle(slot.copy > 0 && !slot.kind.colours.isEmpty ? Color(ink: tools.style(of: slot).ink(of: slot.kind)) : Color.text2)
                .frame(width: Size.iconColumn).accessibilityHidden(true)
            Text(slot.name).font(.app(.body)).foregroundStyle(Color.text)
            Spacer(minLength: Space.s3)
            if slot.copy > 0 {
                key("trash", ToolWords.delete(slot), "order.delete.\(slot.rawValue)") { tools.remove(slot) }
            } else if slot.kind.canBeCopied {
                key("plus.square.on.square", ToolWords.copy(slot), "order.copy.\(slot.rawValue)", enabled: tools.canCopy(slot)) { tools.copy(slot) }
            }
            key(icon, title, "order.\(slot.rawValue)", enabled: enabled) { tools.setBar(bar()) }
        }
        .frame(minHeight: Size.control)
    }

    private func key(_ icon: String, _ title: String, _ id: String, enabled: Bool = true, _ action: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.calm) { action() } } label: {
            Image(systemName: icon).font(.iconRow).foregroundStyle(Color.text2).modifier(TapTarget())
        }
        .buttonStyle(.borderless) // the button alone answers, not the row
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }

    private func change(_ bar: () -> [ToolSlot]) {
        let new = bar()
        withAnimation(Motion.calm) { tools.setBar(new) }
    }
}
