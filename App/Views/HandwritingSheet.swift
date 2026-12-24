import SwiftUI
import UIKit

/// The writing on the page, read: as text, as a formula or as a graph. What was read can be
/// corrected before it takes the place of the writing, or copied and the writing left as it is.
struct HandwritingSheet: View {
    let layer: ElementLayer?

    @State private var ink: PageInk?
    @State private var picture: UIImage?
    /// What of the writing is read, in parts of the picture; nil: all of it.
    @State private var part: CGRect?
    @State private var dragged: CGRect?
    @State private var use = Use.text
    @State private var words = ""
    @State private var isSure = true
    @State private var isReading = true
    @State private var copied = false

    enum Use: CaseIterable {
        case text, formula, graph

        var title: String {
            switch self {
            case .text: "טקסט"
            case .formula: "נוסחה"
            case .graph: "גרף"
            }
        }
    }

    private struct Question: Equatable { var part: CGRect?, prose: Bool }

    var body: some View {
        BlockScreen(title: "כתב יד לטקסט", action: "החלפה", ready: ink != nil && !isReading && made != nil, done: replace) {
            if let ink, let picture {
                VStack(spacing: Space.s3) {
                    page(picture, of: ink)
                        .frame(maxWidth: .infinity, minHeight: Size.formulaPreview, maxHeight: Size.handwriting)
                        .modifier(FieldLook())
                    Text("נקרא רק כתב יד באנגלית, לא בעברית. כדי לקרוא חלק מהדף מסמנים אותו כאן.")
                        .font(.app(.label))
                        .foregroundStyle(Color.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Picker("להפוך ל", selection: $use) {
                        ForEach(Use.allCases, id: \.self) { Text($0.title) }
                    }
                    .pickerStyle(.segmented)
                    result
                    Spacer(minLength: 0)
                }
                .padding(Space.s4)
                .task(id: Question(part: part, prose: use == .text)) { await read(ink) }
            } else {
                ContentUnavailableView("אין כתב יד בדף הזה", systemImage: "pencil.slash")
            }
        }
        .onAppear {
            guard ink == nil else { return }
            ink = layer?.writing()
            picture = ink.map { $0.picture(of: $0.strokes, onWhite: false) }
        }
    }

    // MARK: The writing

    /// The writing of the page, and the part of it that is marked with a finger or the pencil.
    private func page(_ picture: UIImage, of ink: PageInk) -> some View {
        GeometryReader { space in
            let scale = min(space.size.width / ink.box.width, space.size.height / ink.box.height)
            let size = CGSize(width: ink.box.width * scale, height: ink.box.height * scale)
            Image(uiImage: picture)
                .renderingMode(.template)
                .resizable()
                .foregroundStyle(Color.text)
                .frame(width: size.width, height: size.height)
                .contentShape(Rectangle())
                .overlay(alignment: .topLeading) {
                    if let marked = dragged ?? part {
                        Rectangle()
                            .strokeBorder(Color.link, lineWidth: Size.ring)
                            .frame(width: marked.width * size.width, height: marked.height * size.height)
                            .offset(x: marked.minX * size.width, y: marked.minY * size.height)
                    }
                }
                .gesture(DragGesture(minimumDistance: Space.s2)
                    .onChanged { dragged = Self.part(from: $0.startLocation, to: $0.location, of: size) }
                    .onEnded {
                        let marked = Self.part(from: $0.startLocation, to: $0.location, of: size)
                        (part, dragged) = (ink.strokes(in: marked).isEmpty ? nil : marked, nil)
                    })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement()
                .accessibilityLabel(part == nil ? "כל כתב היד שבדף" : "חלק מכתב היד שבדף")
                .accessibilityAddTraits(.isImage)
        }
        .environment(\.layoutDirection, .leftToRight)
        .overlay(alignment: .topTrailing) {
            if part != nil {
                Button("כל הדף") { part = nil }
                    .font(.app(.label, .medium))
                    .frame(minWidth: Size.control, minHeight: Size.control)
            }
        }
    }

    static func part(from: CGPoint, to: CGPoint, of size: CGSize) -> CGRect {
        func inside(_ point: CGPoint) -> CGPoint { CGPoint(x: min(max(0, point.x / size.width), 1), y: min(max(0, point.y / size.height), 1)) }
        let (a, b) = (inside(from), inside(to))
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    // MARK: What was read

    @ViewBuilder private var result: some View {
        if isReading {
            ProgressView("קורא את כתב היד").frame(maxWidth: .infinity, minHeight: Size.formulaPreview)
        } else {
            TextField("מה שנקרא", text: $words, prompt: Text("לא נקרא כאן כלום. אפשר להקליד."), axis: .vertical)
                .lineLimit(1...6)
                .sourceLetters()
                .modifier(FieldLook())
                .accessibilityIdentifier("handwriting.words")
            if let note {
                Text(note)
                    .font(.app(.label))
                    .foregroundStyle(Color.text2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("handwriting.note")
            }
            if use == .formula, let layout = FormulaLayout.of(line, size: Size.formula, alone: true) {
                ScrollView(.horizontal) { FormulaView(layout: layout) }.frame(maxWidth: .infinity)
            }
            if use == .graph, let graph = made?.graph {
                GraphView(graph: graph)
                    .frame(maxHeight: Size.graphPreview)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.key))
            }
            Button(copied ? "הועתק" : "להעתיק בלי להחליף", systemImage: copied ? "checkmark" : "doc.on.doc") {
                layer?.pasteboard.string = words
                copied = true
            }
            .font(.app(.label))
            .frame(minHeight: Size.control)
            .disabled(words.isEmpty)
            .onChange(of: words) { copied = false }
        }
    }

    /// What was read, in one line.
    private var line: String { words.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) }

    /// What will be on the page; nil as long as it cannot be read as what is asked for.
    private var made: TextBody? {
        guard !line.isEmpty else { return nil }
        switch use {
        case .text:
            guard let style = layer?.textStyle else { return nil }
            var text = TextBody(string: words, size: style.size, colour: style.colour)
            text.font = style.font
            return text
        case .formula: return (try? Formula(line)) == nil ? nil : ElementTextView.formula(line)
        case .graph:
            let sources = words.split(whereSeparator: \.isNewline).prefix(GraphBody.most).map { $0.trimmingCharacters(in: .whitespaces) }
            guard sources.allSatisfy({ (try? GraphBody.read($0)) != nil }) else { return nil }
            var graph = GraphBody()
            graph.functions = sources.enumerated().map { GraphBody.Function(source: $1, colour: GraphBody.colours[$0 % GraphBody.colours.count]) }
            return TextBody(.graph(graph))
        }
    }

    private var note: String? {
        guard !line.isEmpty else { return nil }
        switch use {
        case .text: return isSure ? nil : "חלק מהמילים לא היו ברורות. כדאי לבדוק."
        case .formula, .graph:
            let read = "חזקות, שברים ושורשים נקראים כשורה אחת. אפשר לתקן כאן."
            return made == nil ? "זה עוד לא נקרא כ\(use.title). " + read : read
        }
    }

    private func read(_ ink: PageInk) async {
        isReading = true
        let strokes = ink.strokes(in: part)
        if let picture = ink.picture(of: strokes, onWhite: true).cgImage {
            let found = await Handwriting.read(picture, prose: use == .text)
            guard !Task.isCancelled else { return }
            (words, isSure) = (found.words, found.isSure)
        }
        isReading = false
    }

    private func replace() {
        guard let ink, let made else { return }
        layer?.put(made, for: ink.strokes(in: part), on: ink.page)
    }
}
