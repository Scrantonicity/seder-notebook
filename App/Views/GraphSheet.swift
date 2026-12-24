import SwiftUI
import UIKit

/// A graph: its functions typed one under the other, and seen as they will be on the page.
struct GraphSheet: View {
    @State var graph: GraphBody
    let isNew: Bool
    let done: (GraphBody) -> Void

    @State private var ends = Ends()
    @State private var playing: String?
    @FocusState private var row: Int?

    /// The ends of the axes as they are typed.
    private struct Ends: Equatable { var x = ["", ""], y = ["", ""] }

    private struct Sign: Identifiable {
        let id: String, typed: String, name: String
    }

    private static let signs = [
        Sign(id: "x²", typed: "^2", name: "בריבוע"), Sign(id: "xⁿ", typed: "^(", name: "בחזקת"), Sign(id: "√", typed: "sqrt(", name: "שורש"),
        Sign(id: "( )", typed: "(", name: "סוגר פותח"), Sign(id: ")", typed: ")", name: "סוגר סוגר"), Sign(id: "|x|", typed: "|", name: "ערך מוחלט"),
        Sign(id: "π", typed: "pi", name: "פאי"), Sign(id: "e", typed: "e", name: "המספר e"), Sign(id: "sin", typed: "sin(", name: "סינוס"),
        Sign(id: "cos", typed: "cos(", name: "קוסינוס"), Sign(id: "tan", typed: "tan(", name: "טנגנס"), Sign(id: "ln", typed: "ln(", name: "לוג טבעי"),
        Sign(id: "log", typed: "log(", name: "לוג"),
    ]

    /// What is wrong in a row; nothing for one that is empty beside others.
    private func problem(_ source: String) -> GraphExpression.Problem? {
        do throws(GraphExpression.Problem) {
            _ = try GraphBody.read(source)
            return nil
        } catch { return error == .nothing && !graph.string.isEmpty ? nil : error }
    }

    private var isReady: Bool {
        !graph.string.isEmpty && graph.functions.allSatisfy { problem($0.source) == nil } && wrong(ends.x) == nil && wrong(ends.y) == nil
    }

    var body: some View {
        BlockScreen(title: "גרף", action: isNew ? "הוספה" : "שמירה", ready: isReady, done: { done(whole) }) {
            VStack(spacing: 0) {
                GraphView(graph: graph)
                    .frame(height: Size.graphPreview)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.key))
                    .padding(Space.s4)
                Form {
                    functions
                    parameters
                    looks
                    range
                }
            }
        }
        .onAppear {
            ends = Ends(x: Self.typed(graph.x), y: Self.typed(graph.y))
            if isNew { row = 0 }
        }
        .onChange(of: ends) { _, ends in (graph.x, graph.y) = (Self.span(ends.x), Self.span(ends.y)) }
        .task(id: playing) { await play() }
    }

    /// Only the rows that have something, and only the letters they have.
    private var whole: GraphBody {
        var graph = graph
        graph.functions.removeAll { $0.source.allSatisfy(\.isWhitespace) }
        let letters = Set(graph.letters)
        graph.parameters = graph.parameters.filter { letters.contains($0.key) }
        return graph
    }

    // MARK: Functions

    private var functions: some View {
        Section("פונקציות ונקודות") {
            ForEach(graph.functions.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: Space.s1) {
                    HStack(spacing: Space.s2) {
                        colour(i)
                        TextField("", text: source(i), prompt: Text(verbatim: i == 0 ? "x^2" : "(2, 3)"))
                            .sourceLetters()
                            .focused($row, equals: i)
                            .accessibilityLabel("פונקציה \(i + 1)")
                            .accessibilityIdentifier("graph.function.\(i)")
                        if graph.functions.count > 1 {
                            Button { remove(i) } label: { Image(systemName: "minus.circle").frame(width: Size.control, height: Size.control) }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("להסיר את פונקציה \(i + 1)")
                        }
                    }
                    if let problem = problem(graph.functions[i].source) {
                        Text(problem.words)
                            .font(.app(.label))
                            .foregroundStyle(problem == .nothing ? Color.text2 : Color.danger)
                            .accessibilityIdentifier("graph.problem")
                    }
                }
            }
            ScrollView(.horizontal) {
                HStack(spacing: Space.s1) {
                    ForEach(Self.signs) { sign in
                        Button { type(sign.typed) } label: {
                            Text(verbatim: sign.id).font(.app(.body)).frame(minWidth: Size.control, minHeight: Size.control)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(sign.name)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .environment(\.layoutDirection, .leftToRight)
            Button("עוד פונקציה", systemImage: "plus") {
                graph.functions.append(.init(source: "", colour: GraphBody.colours[graph.functions.count % GraphBody.colours.count]))
                row = graph.functions.count - 1
            }
            .disabled(graph.functions.count >= GraphBody.most)
        }
    }

    private func source(_ i: Int) -> Binding<String> {
        Binding(get: { graph.functions.indices.contains(i) ? graph.functions[i].source : "" },
                set: { if graph.functions.indices.contains(i) { graph.functions[i].source = $0 } })
    }

    private func remove(_ i: Int) {
        row = nil
        graph.functions.remove(at: i)
    }

    /// ponytail: a sign goes to the end of the row; at the caret needs iPadOS 18's selection of a field.
    private func type(_ sign: String) {
        let i = row ?? graph.functions.count - 1
        guard graph.functions.indices.contains(i) else { return }
        graph.functions[i].source += sign
        row = i
    }

    private static let names = ["כחול", "אדום", "ירוק", "סגול", "כתום", "שחור"]

    private func colour(_ i: Int) -> some View {
        Menu {
            ForEach(Array(zip(GraphBody.colours, Self.names)), id: \.1) { parts, name in
                Button { if graph.functions.indices.contains(i) { graph.functions[i].colour = parts } } label: { Label { Text(name) } icon: { Self.dot(parts) } }
            }
        } label: {
            Self.dot(graph.functions[i].colour).frame(width: Size.control, height: Size.control)
        }
        .accessibilityLabel("הצבע של פונקציה \(i + 1)")
    }

    /// In a menu only a picture keeps its colour.
    private static func dot(_ parts: [CGFloat]) -> Image {
        Image(uiImage: (UIImage(systemName: "circle.fill") ?? UIImage()).withTintColor(PageImage.colour(parts, dark: false), renderingMode: .alwaysOriginal))
    }

    // MARK: Letters with a value

    @ViewBuilder private var parameters: some View {
        let letters = graph.letters
        if !letters.isEmpty {
            Section("ערכים") {
                ForEach(letters, id: \.self) { letter in
                    HStack(spacing: Space.s3) {
                        Text(verbatim: "\(letter) = \(GraphBody.said(graph.parameters[letter] ?? 1))")
                            .font(.app(.body))
                            .frame(minWidth: Size.control * 2, alignment: .leading)
                        Slider(value: value(letter), in: -Self.far...Self.far, step: 0.1) { Text("הערך של \(letter)") }
                        Button { playing = playing == letter ? nil : letter } label: {
                            Image(systemName: playing == letter ? "pause.fill" : "play.fill").frame(width: Size.control, height: Size.control)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(playing == letter ? "עצירה" : "הפעלה של \(letter)")
                    }
                    .environment(\.layoutDirection, .leftToRight)
                }
            }
        }
    }

    private static let far = 10.0

    private func value(_ letter: String) -> Binding<Double> {
        Binding(get: { graph.parameters[letter] ?? 1 }, set: { graph.parameters[letter] = ($0 * 10).rounded() / 10 })
    }

    /// From one end to the other and back, until it is stopped.
    private func play() async {
        guard let playing else { return }
        var step = 0.1
        while graph.letters.contains(playing), (try? await Task.sleep(for: .milliseconds(40))) != nil {
            let now = graph.parameters[playing] ?? 1
            if abs(now + step) > Self.far { step = -step }
            graph.parameters[playing] = ((now + step) * 10).rounded() / 10
        }
    }

    // MARK: How it looks

    private var looks: some View {
        Section("מראה") {
            Toggle("רשת", isOn: $graph.grid)
            Toggle("צירים", isOn: $graph.axes)
            if graph.axes {
                Toggle("מספרים על הצירים", isOn: $graph.numbers)
                Toggle("צעדים של π בציר x", isOn: Binding(get: { graph.piSteps ?? graph.turns }, set: { graph.piSteps = $0 }))
                TextField("השם של ציר x", text: $graph.nameX)
                TextField("השם של ציר y", text: $graph.nameY)
            }
            Toggle("נקודות מיוחדות", isOn: $graph.special)
            Text("בפונקציה אחת: מינימום ומקסימום. בכמה פונקציות: נקודות חיתוך.").font(.app(.label)).foregroundStyle(Color.text2)
        }
    }

    // MARK: From where to where

    private var range: some View {
        Section("טווח") {
            axis("ציר x", $ends.x)
            axis("ציר y", $ends.y)
        }
    }

    private func axis(_ name: String, _ typed: Binding<[String]>) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s3) {
                Text(name)
                TextField("", text: typed[0], prompt: Text("אוטומטי")).sourceLetters().accessibilityLabel("\(name), התחלה")
                Text("עד")
                TextField("", text: typed[1], prompt: Text("אוטומטי")).sourceLetters().accessibilityLabel("\(name), סוף")
            }
            if let wrong = wrong(typed.wrappedValue) { Text(wrong).font(.app(.label)).foregroundStyle(Color.danger) }
        }
    }

    private static func typed(_ span: GraphBody.Span?) -> [String] { span.map { [GraphBody.said($0.from), GraphBody.said($0.to)] } ?? ["", ""] }

    private static func span(_ typed: [String]) -> GraphBody.Span? {
        guard let from = GraphBody.end(typed[0]), let to = GraphBody.end(typed[1]) else { return nil }
        return GraphBody.Span(from, to)
    }

    private func wrong(_ typed: [String]) -> String? {
        if typed.allSatisfy({ $0.allSatisfy(\.isWhitespace) }) || Self.span(typed) != nil { return nil }
        return typed.contains { GraphBody.end($0) == nil } ? "כאן כותבים שני מספרים, למשל \u{2066}-5\u{2069} ו-\u{2066}2pi\u{2069}" : "הסוף צריך להיות גדול מההתחלה"
    }
}

private extension View {
    /// A field for what is read from the left and letter by letter.
    func sourceLetters() -> some View {
        font(.system(.body, design: .monospaced))
            .keyboardType(.asciiCapable)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .multilineTextAlignment(.leading)
            .environment(\.layoutDirection, .leftToRight)
            .frame(minHeight: Size.control)
    }
}

/// A graph by itself on a screen.
struct GraphView: View {
    let graph: GraphBody
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            context.withCGContext { page in
                UIGraphicsPushContext(page)
                GraphLayout(graph, size: size).draw(at: .zero, dark: scheme == .dark, in: page)
                UIGraphicsPopContext()
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel("הגרף")
        .accessibilityValue(graph.string)
    }
}
