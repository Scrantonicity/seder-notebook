import SwiftUI

/// Measuring to scale: a line along something whose length is known, how long it truly is, and
/// from then on the length of each line and the area of each box. At the top of the page, where
/// the keyboard does not cover it; the page is measured under it.
struct MeasurePanel: View {
    let tools: ToolState
    let canvas: CanvasHandle
    /// What lies over the top of the page already.
    let top: CGFloat
    @State private var typed = ""
    @State private var unit: MeasureUnit = .centimetre
    @FocusState private var typing: Bool

    private var measures: Measures { canvas.measures }
    /// The chosen thing, when it is a measurement.
    private var chosen: PageElement? { canvas.objects.chosen.flatMap { $0.shape?.measure == nil ? nil : $0 } }

    var body: some View {
        Group {
            if let what = tools.measuring {
                VStack(alignment: .leading, spacing: Space.s3) {
                    head(what)
                    if what != .scale { measuring(what) } else if measures.known == nil {
                        words(MeasureWords.drawKnown)
                    } else { askLength }
                }
                .padding(.horizontal, Space.s2)
                .frame(width: ToolOptions.width - 2 * Space.s2)
                .modifier(ActionBar())
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("measure.panel")
                .padding(.top, top + Space.s2)
                .transition(Motion.opens(from: .topLeading)) // towards the key that has it
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(Motion.move, value: tools.measuring)
        // A measurement that is tapped opens the panel, and brings the tool that measures.
        .onChange(of: chosen?.id) { _, id in
            measures.look()
            guard id != nil, tools.measuring != .scale, let shape = chosen?.shape else { return }
            tools.measure(shape.isLine ? .length : .area)
        }
        .onChange(of: measures.known) { _, known in
            typed = ""
            typing = known != nil
            if known == nil { canvas.view?.showTools() } // the keyboard was the field's
        }
    }

    private func head(_ what: Measuring) -> some View {
        HStack(spacing: 0) {
            Text(what == .scale ? MeasureWords.setScale : MeasureWords.title)
                .font(.app(.label, .medium))
                .foregroundStyle(Color.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.s2)
            if what != .scale {
                key(measures.hidden ? MeasureWords.show : MeasureWords.hide, measures.hidden ? "eye.slash" : "eye") { measures.hide(!measures.hidden) }
                    .accessibilityIdentifier("measure.eye")
            }
            key(MeasureWords.close, "xmark") { tools.stopMeasuring() }
                .accessibilityIdentifier("measure.close")
        }
    }

    /// The true length of the line that was drawn.
    private var askLength: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            words(MeasureWords.howLong)
            HStack(spacing: Space.s2) {
                TextField(MeasureWords.length, text: $typed)
                    .font(.app(.body))
                    .keyboardType(.decimalPad)
                    .focused($typing)
                    .onSubmit(go)
                    .padding(.horizontal, Space.s3)
                    .frame(height: Size.control)
                    .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
                    .accessibilityIdentifier("measure.length")
                units($unit)
            }
            HStack(spacing: Space.s2) {
                Button(MeasureWords.back) { measures.again() }.buttonStyle(KeyStyle())
                Spacer(minLength: 0)
                Button(MeasureWords.go, action: go).buttonStyle(KeyStyle(filled: true)).disabled(length == nil)
                    .accessibilityIdentifier("measure.continue")
            }
        }
        .padding(.bottom, Space.s1)
    }

    private var length: Double? { MeasureUnit.read(typed).flatMap { $0 > 0 ? $0 : nil } }

    private func go() {
        guard let length else { return }
        _ = measures.know(length, unit, with: tools)
    }

    private func measuring(_ what: Measuring) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Choice(values: [Measuring.length, .area], name: MeasureWords.name, selection: Binding { what } set: { new in
                canvas.view?.things.letGo()
                measures.begin(new, with: tools)
            })
            HStack(spacing: Space.s2) {
                if let chosen, let told = chosen.letters?.string {
                    Text(told).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityIdentifier("measure.told")
                    Spacer(minLength: 0)
                    key(MeasureWords.copy, "doc.on.doc") { measures.copy() }
                } else {
                    words(what == .area ? MeasureWords.drawBox : MeasureWords.drawLine)
                    Spacer(minLength: 0)
                }
                units(Binding { chosen?.shape?.measure?.unit ?? measures.scale?.unit ?? .metre } set: { measures.tell(in: $0) })
            }
            Button(MeasureWords.newScale) {
                canvas.view?.things.letGo()
                unit = measures.scale?.unit ?? unit
                tools.measure(.scale)
            }
            .buttonStyle(KeyStyle(wide: true))
            .accessibilityIdentifier("measure.newScale")
        }
        .padding(.bottom, Space.s1)
    }

    private func words(_ words: String) -> some View {
        Text(words).font(.app(.label)).foregroundStyle(Color.text2).fixedSize(horizontal: false, vertical: true)
    }

    private func units(_ unit: Binding<MeasureUnit>) -> some View {
        Menu {
            Picker(RulerWords.units, selection: unit) {
                ForEach(MeasureUnit.allCases, id: \.self) { Text($0.name).tag($0) }
            }
        } label: {
            KeyWords(title: unit.wrappedValue.name, icon: "chevron.down").modifier(KeyLook())
        }
        .accessibilityLabel(RulerWords.units)
        .accessibilityValue(unit.wrappedValue.name)
        .accessibilityIdentifier("measure.unit")
    }

    private func key(_ name: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(icon: icon).font(.iconRow).foregroundStyle(Color.text2)
                .frame(width: Size.control, height: Size.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(name)
    }
}
