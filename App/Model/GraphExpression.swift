import Foundation

/// What is typed for a line of a graph: `2x^2 - 1`, `sin(x)/x`, `a·e^(-x)`. What cannot be read is
/// said, with its name, and nothing is drawn for it.
nonisolated struct GraphExpression: Hashable, Sendable {
    indirect enum Node: Hashable, Sendable {
        case number(Double)
        case x
        case parameter(String)
        case minus(Node)
        case sum(Node, Node), difference(Node, Node), product(Node, Node), quotient(Node, Node), power(Node, Node)
        case call(Function, [Node])
    }

    enum Function: String, CaseIterable, Sendable {
        case sin, cos, tan, cot, sec, csc, arcsin, arccos, arctan, sinh, cosh, tanh, ln, log, exp, sqrt, cbrt, abs, sign, floor, ceil, round, min, max, mod

        init?(written name: String) {
            let other: [String: Self] = ["asin": .arcsin, "acos": .arccos, "atan": .arctan, "tg": .tan, "ctg": .cot, "sgn": .sign]
            guard let found = Self(rawValue: name) ?? other[name] else { return nil }
            self = found
        }

        /// How many values it takes.
        var takes: ClosedRange<Int> {
            switch self {
            case .log: 1...2 // the second one is the base
            case .min, .max, .mod: 2...2
            default: 1...1
            }
        }

        var isTurning: Bool { [.sin, .cos, .tan, .cot, .sec, .csc].contains(self) }
    }

    enum Problem: Error, Hashable, Sendable {
        case nothing
        case missingBracket, spareBracket
        case unknownVariable(String), unknownFunction(String)
        case count(Function, given: Int)
        /// A sign with nothing after it, or the end of what was typed.
        case missingAfter(String)
        case unreadable(String)
    }

    let root: Node

    init(_ source: String) throws(Problem) { root = try Self.read(Self.right(of: source)) }
    private init(root: Node) { self.root = root }

    /// Two values in brackets are a point: `(2, 3)`. Nil when it is no pair.
    static func point(_ source: String) throws(Problem) -> (x: GraphExpression, y: GraphExpression)? {
        var reader = Reader(try Reader.parts(of: right(of: source)))
        guard reader.take(.open), let x = try? reader.sum(), reader.take(.comma) else { return nil }
        let y = try reader.sum()
        guard reader.take(.close) else { throw .missingBracket }
        guard reader.isAtEnd else { return nil }
        return (Self(root: x), Self(root: y))
    }

    private static func read(_ source: String) throws(Problem) -> Node {
        var reader = Reader(try Reader.parts(of: source))
        guard !reader.isAtEnd else { throw .nothing }
        let root = try reader.sum()
        if let left = reader.next { throw left == .close ? .spareBracket : .unreadable(left.written) }
        return root
    }

    /// `y = …` and `f(x) = …` say the same as what is after them.
    private static func right(of source: String) -> String {
        guard let sign = source.firstIndex(of: "=") else { return source }
        let left = source[..<sign].filter { !$0.isWhitespace }
        return left == "y" || left.hasSuffix("(x)") && left.count == 4 ? String(source[source.index(after: sign)...]) : source
    }

    // MARK: What is in it

    /// The letters that are no variable, in the order of the alphabet: each has a value of its own.
    var parameters: [String] {
        var found: Set<String> = []
        visit { if case .parameter(let name) = $0 { found.insert(name) } }
        return found.sorted()
    }

    /// It has a sine or the like, whose places are told in parts of π.
    var isTurning: Bool {
        var found = false
        visit { if case .call(let function, _) = $0, function.isTurning { found = true } }
        return found
    }

    private func visit(_ see: (Node) -> Void) {
        func go(_ node: Node) {
            see(node)
            switch node {
            case .number, .x, .parameter: break
            case .minus(let of): go(of)
            case .sum(let a, let b), .difference(let a, let b), .product(let a, let b), .quotient(let a, let b), .power(let a, let b):
                go(a)
                go(b)
            case .call(_, let values): values.forEach { go($0) }
            }
        }
        go(root)
    }

    /// Not a number where the function has no value.
    func value(x: Double = .nan, _ parameters: [String: Double] = [:]) -> Double {
        func of(_ node: Node) -> Double {
            switch node {
            case .number(let number): number
            case .x: x
            case .parameter(let name): parameters[name] ?? 1
            case .minus(let node): -of(node)
            case .sum(let a, let b): of(a) + of(b)
            case .difference(let a, let b): of(a) - of(b)
            case .product(let a, let b): of(a) * of(b)
            case .quotient(let a, let b): of(a) / of(b)
            case .power(let a, let b): Self.power(of(a), of(b))
            case .call(let function, let values): Self.value(function, values.map { of($0) })
            }
        }
        return of(root)
    }

    /// An odd root is there for what is below zero as well: `x^(1/3)`.
    private static func power(_ base: Double, _ exponent: Double) -> Double {
        guard base < 0, exponent != exponent.rounded() else { return pow(base, exponent) }
        for root in [3.0, 5, 7, 9] {
            let over = exponent * root
            if Swift.abs(over - over.rounded()) < 1e-9 { return pow(-base, exponent) * (over.rounded().truncatingRemainder(dividingBy: 2) == 0 ? 1 : -1) }
        }
        return .nan
    }

    private static func value(_ function: Function, _ values: [Double]) -> Double {
        let x = values[0]
        return switch function {
        case .sin: Foundation.sin(x)
        case .cos: Foundation.cos(x)
        case .tan: Foundation.tan(x)
        case .cot: 1 / Foundation.tan(x)
        case .sec: 1 / Foundation.cos(x)
        case .csc: 1 / Foundation.sin(x)
        case .arcsin: Foundation.asin(x)
        case .arccos: Foundation.acos(x)
        case .arctan: Foundation.atan(x)
        case .sinh: Foundation.sinh(x)
        case .cosh: Foundation.cosh(x)
        case .tanh: Foundation.tanh(x)
        case .ln: x > 0 ? Foundation.log(x) : .nan
        case .log: x > 0 ? (values.count == 2 ? Foundation.log(x) / Foundation.log(values[1]) : Foundation.log10(x)) : .nan
        case .exp: Foundation.exp(x)
        case .sqrt: x.squareRoot()
        case .cbrt: Foundation.cbrt(x)
        case .abs: Swift.abs(x)
        case .sign: x > 0 ? 1 : x < 0 ? -1 : x
        case .floor: x.rounded(.down)
        case .ceil: x.rounded(.up)
        case .round: x.rounded()
        case .min: Swift.min(x, values[1])
        case .max: Swift.max(x, values[1])
        case .mod: x - values[1] * (x / values[1]).rounded(.down)
        }
    }

    // MARK: Reading

    private enum Part: Hashable {
        case number(Double), name(String), sign(Character), open, close, bar, comma

        var written: String {
            switch self {
            case .number(let number): GraphBody.said(number)
            case .name(let name): name
            case .sign(let sign): String(sign)
            case .open: "("
            case .close: ")"
            case .bar: "|"
            case .comma: ","
            }
        }
    }

    private struct Reader {
        private let parts: [Part]
        private var at = 0
        /// How many `|` are open: the next one closes.
        private var bars = 0

        init(_ parts: [Part]) { self.parts = parts }

        var next: Part? { at < parts.count ? parts[at] : nil }
        var isAtEnd: Bool { next == nil }

        mutating func take(_ part: Part) -> Bool {
            guard next == part else { return false }
            at += 1
            return true
        }

        static func parts(of source: String) throws(Problem) -> [Part] {
            // Nobody types so much; in a file from outside it may be brackets in brackets without end.
            guard source.utf8.count <= 1000 else { throw .unreadable(source.prefix(8) + "…") }
            let alike: [Character: Character] = ["−": "-", "–": "-", "·": "*", "×": "*", "÷": "/", "∙": "*", "[": "(", "]": ")", "{": "(", "}": ")"]
            var parts: [Part] = [], letters = source.map { alike[$0] ?? $0 }[...]
            while let letter = letters.first {
                switch letter {
                case "0"..."9", ".":
                    let digits = letters.prefix { $0.isASCII && $0.isNumber || $0 == "." }
                    guard let number = Double(String(digits)) else { throw .unreadable(String(digits)) }
                    parts.append(.number(number))
                    letters = letters.dropFirst(digits.count)
                    continue
                case "²": parts += [.sign("^"), .number(2)]
                case "³": parts += [.sign("^"), .number(3)]
                case "√": parts.append(.name("sqrt"))
                case "π": parts.append(.name("pi"))
                case "(": parts.append(.open)
                case ")": parts.append(.close)
                case "|": parts.append(.bar)
                case ",", ";": parts.append(.comma)
                case "+", "-", "*", "/", "^": parts.append(.sign(letter))
                case "\\": break // a name as a formula writes it: \sin
                default:
                    if letter.isWhitespace { break }
                    let name = letters.prefix { $0.isASCII && $0.isLetter }
                    guard !name.isEmpty else { throw letter.isLetter ? .unknownVariable(String(letter)) : .unreadable(String(letter)) }
                    letters = letters.dropFirst(name.count)
                    parts += try split(String(name), called: letters.first { !$0.isWhitespace } == "(")
                    continue
                }
                letters = letters.dropFirst()
            }
            return parts
        }

        /// Letters that stand together: one name, or several with a product between them.
        /// ponytail: up to three different letters that say nothing else are a product (`abx`);
        /// more are a name that is not known.
        private static func split(_ name: String, called: Bool) throws(Problem) -> [Part] {
            if name.lowercased() == "pi" || name.count > 1 && Function(written: name.lowercased()) != nil { return [.name(name.lowercased())] }
            var names: [String] = [], left = name[...], single = ""
            while let first = left.first {
                let known = (2...6).reversed().lazy.map { String(left.prefix($0)) }.first { $0 == "pi" || Function(written: $0) != nil }
                if known == nil { single.append(first) }
                names.append(known ?? String(first))
                left = left.dropFirst(names[names.count - 1].count)
            }
            let last = names[names.count - 1]
            if called, last != "x", last != "pi", Function(written: last) == nil, name.count > 1 || "fgh".contains(name) { throw .unknownFunction(name) }
            if single.count > 3 || Set(single).count < single.count { throw called ? .unknownFunction(name) : .unknownVariable(name) }
            if single.contains("y") { throw .unknownVariable("y") }
            return names.map { .name($0) }
        }

        mutating func sum() throws(Problem) -> Node {
            var node = try product()
            while case .sign(let sign) = next, sign == "+" || sign == "-" {
                at += 1
                let other = try product()
                node = sign == "+" ? .sum(node, other) : .difference(node, other)
            }
            return node
        }

        private mutating func product() throws(Problem) -> Node {
            var node = try signed()
            while let part = next {
                if case .sign(let sign) = part, sign == "*" || sign == "/" {
                    at += 1
                    let other = try signed()
                    node = sign == "*" ? .product(node, other) : .quotient(node, other)
                } else if begins(part) {
                    node = .product(node, try power())
                } else { break }
            }
            return node
        }

        /// Whether `part` begins a value: beside another one with no sign, the two are a product.
        private func begins(_ part: Part) -> Bool {
            switch part {
            case .number, .name, .open: true
            case .bar: bars == 0
            case .sign, .close, .comma: false
            }
        }

        private mutating func signed() throws(Problem) -> Node {
            if take(.sign("-")) { return .minus(try signed()) }
            if take(.sign("+")) { return try signed() }
            return try power()
        }

        private mutating func power() throws(Problem) -> Node {
            let base = try value()
            return take(.sign("^")) ? .power(base, try signed()) : base
        }

        private mutating func value() throws(Problem) -> Node {
            guard let part = next else { throw .missingAfter(at > 0 ? parts[at - 1].written : "") }
            at += 1
            switch part {
            case .number(let number): return .number(number)
            case .name("x"): return .x
            case .name("pi"): return .number(.pi)
            case .name("e"): return .number(M_E)
            case .name(let name):
                guard let function = Function(written: name) else { return .parameter(name) }
                return try call(function)
            case .open:
                let node = try inBrackets()
                guard take(.close) else { throw next == .comma ? .unreadable(",") : .missingBracket }
                return node
            case .bar:
                bars += 1
                let node = try sum()
                guard take(.bar) else { throw .missingBracket }
                bars -= 1
                return .call(.abs, [node])
            case .close where at == 1: throw .spareBracket
            case .close, .sign, .comma: throw at > 1 ? .missingAfter(parts[at - 2].written) : .unreadable(part.written)
            }
        }

        /// Inside brackets a `|` opens one of its own.
        private mutating func inBrackets() throws(Problem) -> Node {
            let around = bars
            bars = 0
            let node = try sum()
            bars = around
            return node
        }

        /// `sin(x)`, `sin x`, `sin 2x` and `sin^2(x)`.
        private mutating func call(_ function: Function) throws(Problem) -> Node {
            var raised: Node?
            if take(.sign("^")) { raised = try value() }
            var values: [Node] = []
            if take(.open) {
                if next == .close { throw .count(function, given: 0) }
                repeat { values.append(try inBrackets()) } while take(.comma)
                guard take(.close) else { throw .missingBracket }
            } else {
                guard next != nil else { throw .missingAfter(function.rawValue) }
                var node = try power()
                while let part = next, begins(part), part != .open, !isFunction(part) { node = .product(node, try power()) }
                values = [node]
            }
            guard function.takes.contains(values.count) else { throw .count(function, given: values.count) }
            let call = Node.call(function, values)
            return raised.map { .power(call, $0) } ?? call
        }

        private func isFunction(_ part: Part) -> Bool { if case .name(let name) = part { Function(written: name) != nil } else { false } }
    }
}

nonisolated extension GraphExpression.Problem {
    /// In the words the student sees.
    var words: String {
        switch self {
        case .nothing: "כאן כותבים פונקציה, למשל x^2"
        case .missingBracket: "חסר סוגר סוגריים"
        case .spareBracket: "יש סוגר סוגריים מיותר"
        case .unknownVariable(let name): "המשתנה \(Self.apart(name)) לא מוכר. המשתנה בגרף הוא \(Self.apart("x"))"
        case .unknownFunction(let name): "הפונקציה \(Self.apart(name)) לא מוכרת"
        case .count(let function, let given): "הפונקציה \(Self.apart(function.rawValue)) מקבלת \(Self.values(function.takes)), וכאן יש \(given)"
        case .missingAfter(let sign): sign.isEmpty ? "חסר כאן ערך" : "חסר ערך אחרי \(Self.apart(sign))"
        case .unreadable(let sign): "אי אפשר לקרוא את \(Self.apart(sign))"
        }
    }

    /// Signs read from the left inside a Hebrew line.
    private static func apart(_ signs: String) -> String { "\u{2066}\(signs)\u{2069}" }

    private static func values(_ count: ClosedRange<Int>) -> String {
        count == 1...1 ? "ערך אחד" : count.count == 1 ? "\(count.lowerBound) ערכים" : "\(count.lowerBound) או \(count.upperBound) ערכים"
    }
}
