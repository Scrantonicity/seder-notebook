import SwiftUI
import UIKit

/// A formula, typed as LaTeX and seen as it will be on the page with every letter.
struct FormulaSheet: View {
    @State var latex: String
    let done: (String) -> Void
    @State private var keys = SourceKeys()

    /// What a key says, what it types, and how far back into it the caret then goes.
    private static let signs: [(shown: String, typed: String, back: Int, name: String)] = [
        ("\\frac{a}{b}", "\\frac{}{}", 3, "שבר"), ("x^2", "^{}", 1, "חזקה"), ("x_1", "_{}", 1, "אינדקס"), ("\\sqrt{x}", "\\sqrt{}", 1, "שורש"),
        ("\\sqrt[3]{x}", "\\sqrt[]{}", 3, "שורש מסדר גבוה"), ("\\sum", "\\sum_{}^{}", 4, "סכום"), ("\\int", "\\int_{}^{}", 4, "אינטגרל"),
        ("\\lim", "\\lim_{x \\to }", 1, "גבול"), ("\\left(x\\right)", "\\left(\\right)", 7, "סוגריים שגדלים"),
        ("\\begin{pmatrix}a&b\\\\c&d\\end{pmatrix}", "\\begin{pmatrix}  &  \\\\  &  \\end{pmatrix}", 22, "מטריצה"),
        ("\\begin{cases}a\\\\b\\end{cases}", "\\begin{cases}  &  \\\\  &  \\end{cases}", 20, "פונקציה לפי מקרים"),
        ("\\vec{v}", "\\vec{}", 1, "וקטור"), ("\\pi", "\\pi ", 0, "פאי"), ("\\theta", "\\theta ", 0, "תטא"), ("\\alpha", "\\alpha ", 0, "אלפא"),
        ("\\lambda", "\\lambda ", 0, "למבדא"), ("\\Delta", "\\Delta ", 0, "דלתא"), ("\\infty", "\\infty ", 0, "אינסוף"), ("\\pm", "\\pm ", 0, "פלוס מינוס"),
        ("\\cdot", "\\cdot ", 0, "כפול"), ("\\leq", "\\leq ", 0, "קטן או שווה"), ("\\geq", "\\geq ", 0, "גדול או שווה"), ("\\neq", "\\neq ", 0, "לא שווה"),
        ("\\approx", "\\approx ", 0, "בערך שווה"), ("\\to", "\\to ", 0, "חץ"), ("\\Rightarrow", "\\Rightarrow ", 0, "גורר"), ("\\in", "\\in ", 0, "שייך ל"),
        ("\\subseteq", "\\subseteq ", 0, "מוכל ב"), ("\\cup", "\\cup ", 0, "איחוד"), ("\\cap", "\\cap ", 0, "חיתוך"), ("\\forall", "\\forall ", 0, "לכל"),
        ("\\exists", "\\exists ", 0, "קיים"), ("\\mathbb{R}", "\\mathbb{R}", 0, "המספרים הממשיים"), ("\\partial", "\\partial ", 0, "נגזרת חלקית"),
    ]

    private var problem: Formula.Problem? {
        do throws(Formula.Problem) {
            _ = try Formula(latex)
            return nil
        } catch { return error }
    }

    var body: some View {
        let problem = problem
        BlockScreen(title: "נוסחה", action: "הוספה", ready: problem == nil, done: { done(latex) }) {
            VStack(spacing: Space.s3) {
                ScrollView([.horizontal, .vertical]) {
                    if problem == nil, let layout = FormulaLayout.of(latex, size: Size.formula, alone: true) { FormulaView(layout: layout) }
                }
                .defaultScrollAnchor(.center)
                .frame(maxWidth: .infinity, minHeight: Size.formulaPreview, maxHeight: .infinity)
                Text(problem?.words ?? "כך הנוסחה תיראה")
                    .font(.app(.label))
                    .foregroundStyle(problem == nil || problem == .nothing ? Color.text2 : Color.danger)
                    .accessibilityIdentifier("formula.problem")
                SourceField(text: $latex, keys: keys, label: "הנוסחה ב-LaTeX")
                    .frame(height: Size.formulaPreview)
                    .modifier(FieldLook())
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Size.control + Space.s2), spacing: Space.s1)], spacing: Space.s1) {
                        ForEach(Self.signs, id: \.typed) { sign in
                            Button { keys.type(sign.typed, back: sign.back) } label: {
                                Group {
                                    if let layout = FormulaLayout.of(sign.shown, size: Size.formulaKey, alone: false) { FormulaView(layout: layout) }
                                }
                                .frame(maxWidth: .infinity, minHeight: Size.control)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())
                            .accessibilityLabel(sign.name)
                        }
                    }
                }
                .frame(maxHeight: Size.control * 4)
                Button("להעתיק את ה-LaTeX", systemImage: "doc.on.doc") { UIPasteboard.general.string = latex }
                    .font(.app(.label))
                    .disabled(latex.isEmpty)
            }
            .padding(Space.s4)
        }
    }
}

/// A formula by itself on a screen, in the colour of its words.
struct FormulaView: View {
    let layout: FormulaLayout

    var body: some View {
        Path(layout.path)
            .applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: layout.ascent))
            .fill(Color.text)
            .frame(width: layout.width, height: layout.ascent + layout.descent)
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityHidden(true)
    }
}

/// What the keys of a screen type into its field, where the caret stands.
final class SourceKeys {
    fileprivate weak var field: UITextView?

    func type(_ text: String, back: Int = 0) {
        guard let field else { return }
        field.insertText(text)
        guard back > 0, let end = field.selectedTextRange?.end, let to = field.position(from: end, offset: -back) else { return }
        field.selectedTextRange = field.textRange(from: to, to: to)
    }
}

/// A field for what is read from the left and letter by letter: nothing in it is corrected, and
/// every quote stays as it was typed.
struct SourceField: UIViewRepresentable {
    @Binding var text: String
    var keys = SourceKeys()
    let label: String

    func makeUIView(context: Context) -> UITextView {
        let field = UITextView()
        field.delegate = context.coordinator
        field.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .monospacedSystemFont(ofSize: Size.source, weight: .regular))
        field.adjustsFontForContentSizeCategory = true
        field.textColor = UIColor(Color.text)
        field.backgroundColor = .clear
        (field.autocapitalizationType, field.autocorrectionType, field.spellCheckingType) = (.none, .no, .no)
        (field.smartQuotesType, field.smartDashesType, field.smartInsertDeleteType) = (.no, .no, .no)
        field.keyboardType = .asciiCapable
        field.semanticContentAttribute = .forceLeftToRight
        field.textAlignment = .left
        field.accessibilityLabel = label
        field.accessibilityIdentifier = "block.source"
        field.text = text
        keys.field = field
        Task { field.becomeFirstResponder() }
        return field
    }

    func updateUIView(_ field: UITextView, context: Context) {
        context.coordinator.text = $text
        keys.field = field
        if field.text != text { field.text = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func textViewDidChange(_ field: UITextView) { text.wrappedValue = field.text }
    }
}

/// The ground and the edge of a field.
struct FieldLook: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(Space.s2)
            .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
    }
}
