import SwiftUI

/// Paper by its look, the distance between its lines, then its colour. A choice takes effect at once.
struct PaperPicker: View {
    @Environment(NotebookStore.self) private var store: NotebookStore?
    @Environment(Thumbnails.self) private var thumbnails: Thumbnails?
    @Binding var style: PageStyle
    /// All the templates are open.
    @State private var choosing = false
    /// The samples are a few small drawings; each is made once.
    /// ponytail: kept for as long as the app runs, some 50 KB each; bound it if own colours pile up.
    private static var samples: [PageStyle: UIImage] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            // As wide as drawn where four fit; the five there are share the row.
            HStack(alignment: .top, spacing: Space.s2) {
                ForEach(Paper.allCases) { tile($0) }
            }
            .padding(.horizontal, -Space.s1)
            if let store, let thumbnails {
                Button { choosing = true } label: {
                    HStack(spacing: Space.s3) {
                        Image(systemName: "square.grid.2x2").font(.iconRow).foregroundStyle(Color.text2)
                        Text(style.form == nil ? "עוד תבניות" : store.templates.template(style.template)?.title ?? "תבנית שלך")
                            .font(.app(.body, style.form == nil ? .regular : .medium))
                            .foregroundStyle(Color.text)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.iconSmall).foregroundStyle(Color.text3)
                    }
                    .padding(.horizontal, Space.s4)
                    .frame(minHeight: Size.control)
                    .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(style.form == nil ? Color.edge : Color.keyFill) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(style.form == nil ? "עוד תבניות" : "תבנית: \(store.templates.template(style.template)?.title ?? "שלך")")
                .accessibilityIdentifier("paper.templates")
                .sheet(isPresented: $choosing) {
                    TemplatePicker(style: style) { style = $0 }.presented(with: store, thumbnails)
                }
            }
            // A page with no lines has nothing between them.
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("מרווח בין השורות: \(style.spacing.title)")
                    .font(.app(.note, .medium))
                    .foregroundStyle(Color.text2)
                Slider(value: step, in: 0...Double(LineSpacing.allCases.count - 1), step: 1)
                    .frame(minHeight: Size.control)
                    .accessibilityLabel("מרווח בין השורות")
                    .accessibilityValue(style.spacing.title)
                    .accessibilityIdentifier("paper.spacing")
            }
            .disabled(!style.hasSpacing)
            Toggle("שוליים צרים", isOn: Binding(get: { style.narrow == true }, set: { style.narrow = $0 ? true : nil }))
                .font(.app(.note, .medium))
                .foregroundStyle(Color.text2)
                .frame(minHeight: Size.control)
                .accessibilityIdentifier("paper.narrow")
            PaperColors(style: $style)
        }
    }

    /// The spacing by its place from close to far.
    private var step: Binding<Double> {
        Binding(get: { Double(LineSpacing.allCases.firstIndex(of: style.spacing) ?? 0) }, set: { value in
            let chosen = LineSpacing.allCases[Int(value.rounded())]
            if chosen != style.spacing { style.spacing = chosen }
        })
    }

    /// A small picture of a style, whatever the sheet.
    static func sample(_ style: PageStyle) -> UIImage {
        var style = style
        (style.size, style.sideways) = (.a4, false)
        if let image = samples[style] { return image }
        let image = PaperRenderer.sample(style, width: 96)
        samples[style] = image
        return image
    }

    private func tile(_ option: Paper) -> some View {
        let chosen = style.form == nil && style.paper == option
        var shown = style
        shown.choose(option)
        return Button { style.choose(option) } label: {
            PaperTile(image: Self.sample(shown), title: option.title, chosen: chosen)
                .frame(maxWidth: Space.steps(24))
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("paper.\(option.rawValue)")
    }
}

/// The colours of paper: the first in sight, the rest and one of the student's own under the
/// three dots.
struct PaperColors: View {
    @Binding var style: PageStyle
    /// The colours beyond the first are shown.
    @State private var all = false
    /// A colour of the student's own, while the system's palette is open.
    @State private var own: Color?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text("צבע הנייר: \(style.colorTitle)")
                .font(.app(.note, .medium))
                .foregroundStyle(Color.text2)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Size.control + 2 * Space.s1), spacing: Space.nudge)], alignment: .leading, spacing: Space.nudge) {
                ForEach(PaperColor.allCases) { dot($0) }
                ForEach(PaperTint.first) { dot($0) }
                Button { withAnimation(Motion.quick) { all.toggle() } } label: {
                    Image(systemName: "ellipsis")
                        .font(.iconSmall)
                        .foregroundStyle(Color.text2)
                        .frame(width: Size.control, height: Size.control)
                        .background(Color.field, in: Circle())
                        .padding(Space.s1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("עוד צבעים")
                .accessibilityAddTraits(showsAll ? .isSelected : [])
                .accessibilityIdentifier("paperColor.more")
                if showsAll {
                    ForEach(PaperTint.more) { dot($0) }
                    ColorPicker("צבע משלך", selection: Binding(get: { own ?? Color(style.page().ground) }, set: { own = $0 }), supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: Size.control + 2 * Space.s1, height: Size.control + 2 * Space.s1)
                        .accessibilityLabel("צבע משלך")
                        .accessibilityIdentifier("paperColor.own")
                }
            }
            .padding(.horizontal, -Space.s1)
        }
        // The palette reports every point the finger passes: the pages change when it rests.
        .task(id: own) {
            guard let own, (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
            var part: (r: CGFloat, g: CGFloat, b: CGFloat) = (0, 0, 0)
            guard UIColor(own).getRed(&part.r, green: &part.g, blue: &part.b, alpha: nil) else { return }
            style.choose(tint: PaperTint.name(red: part.r, green: part.g, blue: part.b))
        }
    }

    /// Open also when the colour in use is one of them.
    private var showsAll: Bool { all || style.tint.map { name in !PaperTint.first.contains { $0.rawValue == name } } ?? false }

    private func dot(_ option: PaperColor) -> some View {
        dot(option.fill, option.title, chosen: style.tint == nil && style.color == option) { style.choose(option) }
            .accessibilityIdentifier("paperColor.\(option.rawValue)")
    }

    private func dot(_ option: PaperTint) -> some View {
        dot(UIColor(rgb: option.rgb), option.title, chosen: style.tint == option.rawValue, texture: option.texture) { style.choose(tint: option.rawValue) }
            .accessibilityIdentifier("paperColor.\(option.rawValue)")
    }

    private func dot(_ fill: UIColor, _ title: String, chosen: Bool, texture: PaperTint.Texture? = nil, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            Circle()
                .fill(Color(fill))
                .overlay {
                    if let tile = texture.flatMap(PaperTexture.tile) {
                        Image(decorative: tile, scale: 2).resizable(resizingMode: .tile).clipShape(Circle())
                    }
                }
                .overlay { Circle().strokeBorder(Color.edge) }
                .frame(width: Size.control, height: Size.control)
                .padding(Space.s1)
                .overlay { if chosen { Circle().strokeBorder(Color.keyFill, lineWidth: Size.ring) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A paper by a small picture of it, with its name under it.
struct PaperTile: View {
    let image: UIImage
    let title: String
    var chosen = false

    var body: some View {
        VStack(spacing: Space.s1) {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Radius.key))
                .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color(UIColor.pageEdge)) }
                // The frame of the chosen paper stands clear of it, so it shows on any colour.
                .padding(Space.s1)
                .overlay { if chosen { RoundedRectangle(cornerRadius: Radius.key + Space.s1).strokeBorder(Color.keyFill, lineWidth: Size.ring) } }
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .font(.app(.label, chosen ? .medium : .regular))
                .foregroundStyle(chosen ? Color.text : Color.text2)
        }
        .contentShape(Rectangle())
    }
}

/// The sheet of a new page, and which way it lies.
struct SheetPicker: View {
    @Binding var size: PaperSize
    @Binding var sideways: Bool

    var body: some View {
        HStack(spacing: Space.s2) {
            Text("גודל הדף").font(.app(.note, .medium)).foregroundStyle(Color.text2)
            Picker("גודל הדף", selection: $size) {
                ForEach(PaperSize.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .frame(minHeight: Size.control)
            .accessibilityIdentifier("paper.size")
            Spacer(minLength: 0)
            Picker("כיוון הדף", selection: $sideways) {
                Text("לאורך").tag(false)
                Text("לרוחב").tag(true)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .accessibilityIdentifier("paper.sideways")
        }
    }
}
