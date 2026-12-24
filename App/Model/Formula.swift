import CoreGraphics
import Foundation

/// A formula as it is written in LaTeX, read into the parts it is drawn from. What is not known
/// here is said, with its name, and never drawn as something else.
nonisolated struct Formula: Hashable, Sendable {
    /// What a sign is to the signs beside it: the room between two of them follows from it.
    enum Kind: Sendable { case letter, function, operation, relation, opening, closing, comma }

    /// The letters a name in the source asks for.
    enum Alphabet: Sendable { case italic, upright, bold, double, script, fraktur }

    indirect enum Node: Hashable, Sendable {
        case sign(String, Kind)
        /// Words, or the name of a function.
        case words(String)
        case row([Node])
        case fraction(Node, Node, line: Bool, size: Size)
        case root(Node, of: Node?)
        /// `limits`: over and under it where there is room, and not beside it.
        case scripts(Node, below: Node?, above: Node?, limits: Bool)
        /// A sum, an integral and the like, larger than a letter.
        case large(String, limits: Bool)
        case fenced(String, Node, String)
        case table([[Node]], Table)
        case accent(String, Node)
        case line(Node, above: Bool)
        /// In parts of the letters' size.
        case space(CGFloat)
    }

    enum Size: Sendable { case asAround, large, small }
    enum Table: Sendable { case middle, left, pairs }

    /// Why a formula cannot be drawn.
    enum Problem: Error, Hashable, Sendable {
        case nothing
        case unknown(String)
        case missing(String)
        case spare(String)
        case nothingAfter(String)
        case twice(String)
        case deep
    }

    let source: String
    let root: Node

    init(_ source: String) throws(Problem) {
        self.source = source
        var reader = Reader(source)
        root = try reader.all()
    }

    /// The character that stands for a formula among the letters of a text.
    static let mark = "\u{FFFC}"
}

extension Formula.Problem {
    /// In the words the student sees; what is in the source is in the source's own signs.
    nonisolated var words: String {
        switch self {
        case .nothing: "עוד אין כאן נוסחה"
        case .unknown(let name): "לא מכירים את \u{2068}\(name)\u{2069}"
        case .missing(let sign): "חסר \u{2068}\(sign)\u{2069}"
        case .spare(let sign): "\u{2068}\(sign)\u{2069} מיותר"
        case .nothingAfter(let name): "חסר מה שבא אחרי \u{2068}\(name)\u{2069}"
        case .twice(let sign): "פעמיים \u{2068}\(sign)\u{2069} ברצף: צריך סוגריים מסולסלים"
        case .deep: "יותר מדי חלקים זה בתוך זה"
        }
    }
}

// MARK: - Reading

private nonisolated struct Reader {
    typealias Node = Formula.Node
    typealias Problem = Formula.Problem

    enum Token: Equatable {
        case command(String), sign(Character), open, close, above, below, cell, row, prime, blank
        case end
    }

    private var tokens: [Token] = []
    private var at = 0
    private var alphabet = Formula.Alphabet.italic
    /// How many parts stand one inside the other where it reads. A file from outside may hold thousands.
    private var depth = 0

    init(_ source: String) {
        let letters = Array(source)
        var place = 0
        while place < letters.count {
            let letter = letters[place]
            place += 1
            switch letter {
            case "\\":
                guard place < letters.count else { tokens.append(.command("")); break }
                if letters[place] == "\\" { tokens.append(.row); place += 1; break }
                var name = String(letters[place])
                place += 1
                if name.first!.isASCII, name.first!.isLetter {
                    while place < letters.count, letters[place].isASCII, letters[place].isLetter { name.append(letters[place]); place += 1 }
                }
                tokens.append(.command(name))
            case "{": tokens.append(.open)
            case "}": tokens.append(.close)
            case "^": tokens.append(.above)
            case "_": tokens.append(.below)
            case "&": tokens.append(.cell)
            case "'", "’", "′": tokens.append(.prime)
            case _ where letter.isWhitespace: tokens.append(.blank)
            default: tokens.append(.sign(letter))
            }
        }
    }

    private var token: Token {
        mutating get {
            while at < tokens.count, tokens[at] == .blank { at += 1 }
            return at < tokens.count ? tokens[at] : .end
        }
    }

    private mutating func next() -> Token {
        let token = token
        at += 1
        return token
    }

    mutating func all() throws(Problem) -> Node {
        let rows = try table()
        switch token {
        case .end: break
        case .close: throw .spare("}")
        case .command(let name): throw .spare("\\" + name)
        default: throw .spare("&")
        }
        if rows.count == 1, rows[0].count == 1 {
            guard rows[0][0] != .row([]) else { throw .nothing }
            return rows[0][0]
        }
        return .table(rows, .pairs)
    }

    /// Rows of cells, up to what ends them.
    private mutating func table() throws(Problem) -> [[Node]] {
        var rows: [[Node]] = [[try row()]]
        while true {
            switch token {
            case .cell:
                at += 1
                rows[rows.count - 1].append(try row())
            case .row:
                at += 1
                rows.append([try row()])
            default:
                // An end of a row after the last one adds none.
                if rows.count > 1, rows.last == [.row([])] { rows.removeLast() }
                return rows
            }
        }
    }

    private mutating func row() throws(Problem) -> Node {
        var parts: [Node] = []
        while true {
            switch token {
            case .end, .close, .cell, .row: return parts.count == 1 ? parts[0] : .row(parts)
            case .command("right"), .command("end"): return parts.count == 1 ? parts[0] : .row(parts)
            case .command("displaystyle"), .command("textstyle"), .command("nonumber"): at += 1
            default: parts.append(try scripted())
            }
        }
    }

    /// One part with what stands above and below it.
    private mutating func scripted() throws(Problem) -> Node {
        // Above or below nothing: `{}^2`, as many write it.
        let base: Node = token == .above || token == .below || token == .prime ? .row([]) : try atom()
        var (below, above): (Node?, Node?) = (nil, nil), primes = "", limits: Bool?
        while true {
            switch token {
            case .prime:
                at += 1
                primes += "′"
            case .above:
                at += 1
                guard above == nil else { throw .twice("^") }
                above = try argument(of: "^")
            case .below:
                at += 1
                guard below == nil else { throw .twice("_") }
                below = try argument(of: "_")
            case .command("limits"), .command("nolimits"):
                limits = token == .command("limits")
                at += 1
            default:
                if !primes.isEmpty {
                    let marks = Node.sign(primes, .letter)
                    above = above.map { .row([marks, $0]) } ?? marks
                }
                guard below != nil || above != nil else { return base }
                let own = switch base {
                case .large(_, let limits): limits
                case .words(let name): Signs.withLimits.contains(name)
                default: false
                }
                return .scripts(base, below: below, above: above, limits: limits ?? own)
            }
        }
    }

    /// What a command takes: all between braces, or the next part.
    private mutating func argument(of name: String) throws(Problem) -> Node {
        switch token {
        case .end, .close, .cell, .row, .above, .below, .prime: throw .nothingAfter(name)
        case .open: return try braced()
        default: return try atom(single: true)
        }
    }

    /// What stands between square brackets after a command; nil when they are not there.
    private mutating func option() throws(Problem) -> Node? {
        guard token == .sign("[") else { return nil }
        at += 1
        var parts: [Node] = []
        while token != .sign("]") {
            guard token != .end, token != .close else { throw .missing("]") }
            parts.append(try scripted())
        }
        at += 1
        return .row(parts)
    }

    private mutating func braced() throws(Problem) -> Node {
        at += 1
        let inside = try row()
        guard next() == .close else { throw .missing("}") }
        return inside
    }

    private mutating func set<Value>(in new: Formula.Alphabet, _ read: (inout Reader) throws(Problem) -> Value) throws(Problem) -> Value {
        let old = alphabet
        alphabet = new
        defer { alphabet = old }
        return try read(&self)
    }

    /// The letters between braces as they are, spaces too.
    private mutating func letters(of name: String) throws(Problem) -> String {
        guard token == .open else { throw .nothingAfter(name) }
        at += 1
        var made = "", deep = 0
        while at < tokens.count {
            let token = tokens[at]
            at += 1
            switch token {
            case .close where deep == 0: return made
            case .close: deep -= 1
            case .open: deep += 1
            case .sign(let sign): made.append(sign)
            case .blank: made.append(" ")
            case .command(let name) where name.count == 1: made += name
            case .command(let name): throw .unknown("\\" + name)
            case .above: made.append("^")
            case .below: made.append("_")
            case .cell: made.append("&")
            case .prime: made.append("'")
            case .row, .end: made.append(" ")
            }
        }
        throw .missing("}")
    }

    /// `single`: one sign only, as `x^23` raises the 2 alone.
    private mutating func atom(single: Bool = false) throws(Problem) -> Node {
        guard depth < 100 else { throw .deep }
        depth += 1
        defer { depth -= 1 }
        switch next() {
        case .open:
            at -= 1
            return try braced()
        case .sign(let sign):
            if sign.isNumber, !single {
                var number = String(sign)
                while at < tokens.count, case .sign(let more) = tokens[at], more.isNumber || more == "." && at + 1 < tokens.count && Self.isDigit(tokens[at + 1]) {
                    number.append(more)
                    at += 1
                }
                return .sign(Signs.dress(number, alphabet == .italic ? .upright : alphabet), .letter)
            }
            if Self.isHebrew(sign) {
                // Words in Hebrew need no name: a run of them is read from its own side.
                var words = String(sign), ahead = at
                while ahead < tokens.count {
                    if case .sign(let more) = tokens[ahead], Self.isHebrew(more) || more == "\"" { ahead += 1 }
                    else if tokens[ahead] == .blank, ahead + 1 < tokens.count, case .sign(let more) = tokens[ahead + 1], Self.isHebrew(more) { ahead += 1 }
                    else { break }
                }
                for token in tokens[at..<ahead] {
                    if case .sign(let more) = token { words.append(more) } else { words.append(" ") }
                }
                at = ahead
                return .words(words)
            }
            if sign == "~" { return .space(0.25) }
            if sign == "$" || sign == "%" || sign == "#" { throw .spare(String(sign)) }
            return Signs.sign(sign, alphabet)
        case .command(let name): return try command(name)
        default: throw .nothing
        }
    }

    private static func isDigit(_ token: Token) -> Bool { if case .sign(let sign) = token { sign.isNumber } else { false } }
    private static func isHebrew(_ sign: Character) -> Bool { sign.unicodeScalars.first.map { (0x0590...0x05FF).contains($0.value) } ?? false }

    private mutating func command(_ name: String) throws(Problem) -> Node {
        let written = "\\" + name
        if let sign = Signs.named[name] { return .sign(sign.0, sign.1) }
        if let letter = Signs.greek[name] { return .sign(Signs.dress(letter, alphabet), .letter) }
        if let large = Signs.large[name] { return .large(large.0, limits: large.1) }
        if Signs.functions.contains(name) { return .words(Signs.spelled[name] ?? name) }
        if let space = Signs.spaces[name] { return .space(space) }
        if let accent = Signs.accents[name] { return .accent(accent, try argument(of: written)) }
        if let alphabet = Signs.alphabets[name] {
            return try set(in: alphabet) { reader throws(Problem) in try reader.argument(of: written) }
        }
        switch name {
        case "frac", "dfrac", "tfrac", "cfrac":
            let over = try argument(of: written)
            return .fraction(over, try argument(of: written), line: true, size: name == "tfrac" ? .small : name == "frac" ? .asAround : .large)
        case "binom", "dbinom", "tbinom":
            let over = try argument(of: written)
            return .fenced("(", .fraction(over, try argument(of: written), line: false, size: .asAround), ")")
        case "sqrt":
            let index = try option()
            return .root(try argument(of: written), of: index)
        case "xrightarrow", "xleftarrow":
            let below = try option()
            return .scripts(.sign(name == "xrightarrow" ? "⟶" : "⟵", .relation), below: below, above: try argument(of: written), limits: true)
        case "text", "textrm", "mbox": return .words(try letters(of: written))
        case "operatorname": return .words(try letters(of: written))
        case "overline": return .line(try argument(of: written), above: true)
        case "underline": return .line(try argument(of: written), above: false)
        case "overset", "stackrel":
            let above = try argument(of: written)
            return .scripts(try argument(of: written), below: nil, above: above, limits: true)
        case "underset":
            let below = try argument(of: written)
            return .scripts(try argument(of: written), below: below, above: nil, limits: true)
        case "left":
            let opening = try fence()
            let inside = try table()
            guard next() == .command("right") else { throw .missing("\\right") }
            let closing = try fence()
            return .fenced(opening, inside.count == 1 && inside[0].count == 1 ? inside[0][0] : .table(inside, .middle), closing)
        case "big", "Big", "bigg", "Bigg", "bigl", "bigr", "Bigl", "Bigr", "middle":
            // As large as the letters: only what `\left` and `\right` stand around grows.
            let sign = try fence()
            return .sign(sign, .letter)
        case "begin": return try environment()
        case "": throw .nothingAfter("\\")
        default: throw .unknown(written)
        }
    }

    /// The sign after `\left` and `\right`; empty for a dot.
    private mutating func fence() throws(Problem) -> String {
        switch next() {
        case .sign("."): return ""
        case .sign(let sign) where "()[]|/<>".contains(sign): return ["<": "⟨", ">": "⟩"][sign] ?? String(sign)
        case .command(let name):
            guard let sign = Signs.fences[name] else { throw .unknown("\\" + name) }
            return sign
        default: throw .nothingAfter("\\left")
        }
    }

    private mutating func environment() throws(Problem) -> Node {
        let name = try letters(of: "\\begin")
        guard let kind = Signs.tables[name] else { throw .unknown("\\begin{\(name)}") }
        if name == "array" { _ = try letters(of: "\\begin{array}") }
        let rows = try table()
        guard next() == .command("end") else { throw .missing("\\end{\(name)}") }
        guard try letters(of: "\\end") == name else { throw .missing("\\end{\(name)}") }
        let table = Node.table(rows, kind.2)
        return kind.0.isEmpty && kind.1.isEmpty ? table : .fenced(kind.0, table, kind.1)
    }
}

// MARK: - What is known

private nonisolated enum Signs {
    static let greek: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ϵ", "varepsilon": "ε", "zeta": "ζ", "eta": "η", "theta": "θ",
        "vartheta": "ϑ", "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "omicron": "ο", "pi": "π", "varpi": "ϖ",
        "rho": "ρ", "varrho": "ϱ", "sigma": "σ", "varsigma": "ς", "tau": "τ", "upsilon": "υ", "phi": "ϕ", "varphi": "φ", "chi": "χ", "psi": "ψ",
        "omega": "ω", "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ", "Upsilon": "Υ", "Phi": "Φ",
        "Psi": "Ψ", "Omega": "Ω",
    ]

    static let named: [String: (String, Formula.Kind)] = {
        let kinds: [(Formula.Kind, String)] = [
            (.operation, """
            times × div ÷ cdot ⋅ pm ± mp ∓ ast ∗ star ⋆ circ ∘ bullet ∙ oplus ⊕ ominus ⊖ otimes ⊗ oslash ⊘ odot ⊙ cap ∩ cup ∪ sqcap ⊓ sqcup ⊔ \
            vee ∨ lor ∨ wedge ∧ land ∧ setminus ∖ wr ≀ amalg ⨿ dagger † ddagger ‡ triangleleft ◁ triangleright ▷ uplus ⊎ diamond ⋄
            """),
            (.relation, """
            leq ≤ le ≤ geq ≥ ge ≥ neq ≠ ne ≠ equiv ≡ approx ≈ cong ≅ sim ∼ simeq ≃ propto ∝ ll ≪ gg ≫ prec ≺ succ ≻ preceq ⪯ succeq ⪰ \
            subset ⊂ supset ⊃ subseteq ⊆ supseteq ⊇ subsetneq ⊊ supsetneq ⊋ nsubseteq ⊈ in ∈ notin ∉ ni ∋ mid ∣ nmid ∤ parallel ∥ nparallel ∦ perp ⊥ \
            vdash ⊢ dashv ⊣ models ⊨ asymp ≍ doteq ≐ triangleq ≜ coloneqq ≔ lt < gt > leqslant ⩽ geqslant ⩾ lesssim ≲ gtrsim ≳ \
            to → rightarrow → gets ← leftarrow ← leftrightarrow ↔ Rightarrow ⇒ implies ⟹ Leftarrow ⇐ impliedby ⟸ Leftrightarrow ⇔ iff ⟺ \
            longrightarrow ⟶ longleftarrow ⟵ longleftrightarrow ⟷ Longrightarrow ⟹ Longleftarrow ⟸ Longleftrightarrow ⟺ mapsto ↦ longmapsto ⟼ \
            hookrightarrow ↪ hookleftarrow ↩ uparrow ↑ downarrow ↓ updownarrow ↕ Uparrow ⇑ Downarrow ⇓ nearrow ↗ searrow ↘ swarrow ↙ nwarrow ↖ \
            rightharpoonup ⇀ rightharpoondown ⇁ leftharpoonup ↼ leftharpoondown ↽ rightleftharpoons ⇌ rightleftarrows ⇄ nrightarrow ↛ nleftarrow ↚ nRightarrow ⇏ leadsto ⇝
            """),
            (.letter, """
            infty ∞ partial ∂ nabla ∇ forall ∀ exists ∃ nexists ∄ emptyset ∅ varnothing ∅ neg ¬ lnot ¬ hbar ℏ ell ℓ Re ℜ Im ℑ aleph ℵ beth ℶ wp ℘ \
            angle ∠ measuredangle ∡ triangle △ square □ Box □ blacksquare ■ top ⊤ bot ⊥ degree ° prime ′ dots … ldots … cdots ⋯ vdots ⋮ ddots ⋱ \
            therefore ∴ because ∵ surd √ checkmark ✓ imath ı jmath ȷ clubsuit ♣ diamondsuit ♢ heartsuit ♡ spadesuit ♠ sharp ♯ flat ♭ natural ♮ pounds £ S § P ¶ backslash \\
            """),
            (.opening, "langle ⟨ lfloor ⌊ lceil ⌈ lbrace { lbrack [ lvert | lVert ‖"),
            (.closing, "rangle ⟩ rfloor ⌋ rceil ⌉ rbrace } rbrack ] rvert | rVert ‖"),
            (.comma, "colon :"),
        ]
        var all: [String: (String, Formula.Kind)] = [
            "{": ("{", .opening), "}": ("}", .closing), "%": ("%", .letter), "$": ("$", .letter), "#": ("#", .letter), "&": ("&", .letter), "_": ("_", .letter),
            "|": ("‖", .letter), "Vert": ("‖", .letter), "vert": ("|", .letter),
        ]
        for (kind, list) in kinds {
            let parts = list.split(whereSeparator: \.isWhitespace).map(String.init)
            for at in stride(from: 0, to: parts.count - 1, by: 2) { all[parts[at]] = (parts[at + 1], kind) }
        }
        return all
    }()

    static let large: [String: (String, Bool)] = [
        "sum": ("∑", true), "prod": ("∏", true), "coprod": ("∐", true), "bigcup": ("⋃", true), "bigcap": ("⋂", true), "bigvee": ("⋁", true),
        "bigwedge": ("⋀", true), "bigoplus": ("⨁", true), "bigotimes": ("⨂", true), "bigsqcup": ("⨆", true),
        "int": ("∫", false), "iint": ("∬", false), "iiint": ("∭", false), "oint": ("∮", false), "oiint": ("∯", false),
    ]

    static let functions: Set<String> = [
        "sin", "cos", "tan", "cot", "sec", "csc", "arcsin", "arccos", "arctan", "arccot", "sinh", "cosh", "tanh", "coth", "ln", "log", "lg", "exp",
        "lim", "limsup", "liminf", "max", "min", "sup", "inf", "arg", "det", "dim", "gcd", "hom", "ker", "deg", "Pr", "bmod",
    ]
    static let spelled = ["limsup": "lim sup", "liminf": "lim inf", "bmod": "mod"]
    static let withLimits: Set<String> = ["lim", "lim sup", "lim inf", "max", "min", "sup", "inf", "det", "gcd", "Pr"]

    static let spaces: [String: CGFloat] = [",": 3 / 18, ":": 4 / 18, ">": 4 / 18, ";": 5 / 18, "!": -3 / 18, " ": 0.25, "quad": 1, "qquad": 2, "enspace": 0.5, "thinspace": 3 / 18]

    static let accents = ["hat": "ˆ", "widehat": "ˆ", "tilde": "˜", "widetilde": "˜", "dot": "˙", "ddot": "¨", "vec": "→", "overrightarrow": "→", "overleftarrow": "←",
                          "bar": "¯", "check": "ˇ", "breve": "˘", "acute": "´", "grave": "`", "mathring": "˚"]

    static let alphabets: [String: Formula.Alphabet] = ["mathrm": .upright, "rm": .upright, "mathbf": .bold, "boldsymbol": .bold, "bm": .bold, "mathbb": .double, "Bbb": .double,
                                                       "mathcal": .script, "mathscr": .script, "mathfrak": .fraktur, "mathit": .italic, "mathnormal": .italic]

    static let fences: [String: String] = ["{": "{", "}": "}", "|": "‖", "langle": "⟨", "rangle": "⟩", "lfloor": "⌊", "rfloor": "⌋", "lceil": "⌈", "rceil": "⌉",
                                           "lbrace": "{", "rbrace": "}", "lbrack": "[", "rbrack": "]", "vert": "|", "Vert": "‖", "lvert": "|", "rvert": "|", "lVert": "‖", "rVert": "‖"]

    static let tables: [String: (String, String, Formula.Table)] = [
        "matrix": ("", "", .middle), "pmatrix": ("(", ")", .middle), "bmatrix": ("[", "]", .middle), "Bmatrix": ("{", "}", .middle),
        "vmatrix": ("|", "|", .middle), "Vmatrix": ("‖", "‖", .middle), "smallmatrix": ("", "", .middle), "array": ("", "", .middle),
        "cases": ("{", "", .left), "aligned": ("", "", .pairs), "align": ("", "", .pairs), "align*": ("", "", .pairs), "split": ("", "", .pairs),
        "gathered": ("", "", .middle), "gather": ("", "", .middle),
    ]

    /// The kinds of the signs that are typed as they are.
    private static let kinds: [Character: Formula.Kind] = {
        var kinds = Dictionary(named.values.compactMap { $0.0.count == 1 ? ($0.0.first!, $0.1) : nil }) { first, _ in first }
        for (sign, kind) in [("+", Formula.Kind.operation), ("-", .operation), ("*", .operation), ("=", .relation), ("<", .relation), (">", .relation), (":", .relation),
                             ("(", .opening), ("[", .opening), (")", .closing), ("]", .closing), ("!", .closing), ("?", .closing), (",", .comma), (";", .comma),
                             ("|", .letter), ("‖", .letter), ("{", .opening), ("}", .closing), ("⊥", .relation)] { kinds[Character(sign)] = kind }
        return kinds
    }()

    static func sign(_ sign: Character, _ alphabet: Formula.Alphabet) -> Formula.Node {
        if let large = large.values.first(where: { $0.0 == String(sign) }) { return .large(large.0, limits: large.1) }
        // A hyphen in a formula is a minus, and a star is one of the middle of the line.
        let shown = ["-": "−", "*": "∗"][sign] ?? String(sign)
        return .sign(dress(shown, alphabet), kinds[sign] ?? .letter)
    }

    /// The letters of `alphabet`: each has a character of its own.
    static func dress(_ string: String, _ alphabet: Formula.Alphabet) -> String {
        String(String.UnicodeScalarView(string.unicodeScalars.map { letter in
            let value = letter.value
            if let odd = odd[alphabet]?[Character(letter)] { return odd.unicodeScalars.first! }
            func from(_ capital: UInt32?, _ small: UInt32?, _ digit: UInt32?, _ greek: UInt32?) -> Unicode.Scalar? {
                switch value {
                case 0x41...0x5A: capital.map { $0 + value - 0x41 }.flatMap(Unicode.Scalar.init)
                case 0x61...0x7A: small.map { $0 + value - 0x61 }.flatMap(Unicode.Scalar.init)
                case 0x30...0x39: digit.map { $0 + value - 0x30 }.flatMap(Unicode.Scalar.init)
                case 0x3B1...0x3C9: greek.map { $0 + value - 0x3B1 }.flatMap(Unicode.Scalar.init)
                default: nil
                }
            }
            return switch alphabet {
            case .upright: letter
            case .italic: from(0x1D434, 0x1D44E, nil, 0x1D6FC) ?? letter
            case .bold: from(0x1D400, 0x1D41A, 0x1D7CE, 0x1D6C2) ?? letter
            case .double: from(0x1D538, 0x1D552, 0x1D7D8, nil) ?? letter
            case .script: from(0x1D49C, 0x1D4B6, nil, nil) ?? letter
            case .fraktur: from(0x1D504, 0x1D51E, nil, nil) ?? letter
            }
        }))
    }

    /// Letters that had their character before the others of their alphabet did.
    private static let odd: [Formula.Alphabet: [Character: Character]] = [
        .italic: ["h": "ℎ", "ϵ": "𝜖", "ϑ": "𝜗", "ϕ": "𝜙", "ϱ": "𝜚", "ϖ": "𝜛"],
        .double: ["C": "ℂ", "H": "ℍ", "N": "ℕ", "P": "ℙ", "Q": "ℚ", "R": "ℝ", "Z": "ℤ"],
        .script: ["B": "ℬ", "E": "ℰ", "F": "ℱ", "H": "ℋ", "I": "ℐ", "L": "ℒ", "M": "ℳ", "R": "ℛ", "e": "ℯ", "g": "ℊ", "o": "ℴ"],
        .fraktur: ["C": "ℭ", "H": "ℌ", "I": "ℑ", "R": "ℜ", "Z": "ℨ"],
    ]
}
