import Foundation

/// The languages a block of code can be in, and which of its letters each of them colours.
nonisolated enum CodeLanguage: String, CaseIterable, Sendable {
    case plain, bash, c, csharp, cpp, css, go, haskell, html, java, javascript, json, kotlin, lua, markdown, matlab, objectivec, ocaml, php, python, r, racket, ruby,
         rust, sql, swift, typescript

    var title: String {
        switch self {
        case .plain: "טקסט פשוט"
        case .bash: "Bash"
        case .c: "C"
        case .csharp: "C#"
        case .cpp: "C++"
        case .css: "CSS"
        case .go: "Go"
        case .haskell: "Haskell"
        case .html: "HTML"
        case .java: "Java"
        case .javascript: "JavaScript"
        case .json: "JSON"
        case .kotlin: "Kotlin"
        case .lua: "Lua"
        case .markdown: "Markdown"
        case .matlab: "MATLAB"
        case .objectivec: "Objective-C"
        case .ocaml: "OCaml"
        case .php: "PHP"
        case .python: "Python"
        case .r: "R"
        case .racket: "Racket"
        case .ruby: "Ruby"
        case .rust: "Rust"
        case .sql: "SQL"
        case .swift: "Swift"
        case .typescript: "TypeScript"
        }
    }

    /// As it is written after the three signs that start a block: its name, or the end of its files' names.
    init?(written name: String) {
        let name = name.lowercased()
        let short: [String: Self] = ["sh": .bash, "shell": .bash, "zsh": .bash, "cs": .csharp, "c++": .cpp, "hs": .haskell, "js": .javascript, "kt": .kotlin, "md": .markdown,
                                     "m": .matlab, "objc": .objectivec, "ml": .ocaml, "py": .python, "rkt": .racket, "rb": .ruby, "rs": .rust, "ts": .typescript]
        guard let found = short[name] ?? Self(rawValue: name) ?? Self.allCases.first(where: { $0 != .plain && $0.title.lowercased() == name }) else { return nil }
        self = found
    }

    enum Mark: Sendable { case keyword, type, name, string, number, comment }

    /// What to colour, from the first letter to the last; places are in UTF-16.
    func marks(in text: String) -> [(range: NSRange, mark: Mark)] {
        switch self {
        case .plain: []
        case .markdown: Self.markdown(text)
        case .html: Self.html(text)
        default:
            if let grammar = Self.grammars[self] { Self.scan(Array(text.utf16), grammar) } else { [] }
        }
    }

    // MARK: Most languages

    /// ponytail: one reader for all of them, that knows words, strings, numbers and comments and no
    /// structure. A string inside a string's own `${…}` is coloured as one string.
    private struct Grammar: Sendable {
        var words: Set<String>
        var line: [String] = []
        var blocks: [(open: String, close: String)] = []
        /// What opens a string and closes it; the longer ones first.
        var strings = ["\""]
        /// The strings that go on over lines.
        var long: Set<String> = []
        /// Quotes around one letter, that alone are no string: `'a'` and not `'a`.
        var letter = false
        /// Whether a quote after a word turns a matrix over.
        var turns = false
        /// Signs that are of a word, beside letters and digits.
        var inWords = ""
        /// A sign that starts a name: `$x`, `@x`.
        var names = ""
        /// Whether a word with a large first letter is a type.
        var types = true
        var anyCase = false
        /// Whether what comes before a colon is a name.
        var keys = false
        /// Whether a line that starts with # speaks to the compiler.
        var hashes = false
    }

    private static func scan(_ text: [UInt16], _ grammar: Grammar) -> [(range: NSRange, mark: Mark)] {
        var marks: [(range: NSRange, mark: Mark)] = [], at = 0
        let line = grammar.line.map { Array($0.utf16) }, blocks = grammar.blocks.map { (Array($0.open.utf16), Array($0.close.utf16)) }
        let strings = grammar.strings.map { (Array($0.utf16), grammar.long.contains($0)) }
        let (inWords, names) = (Set(grammar.inWords.utf16), Set(grammar.names.utf16))
        let newLine: UInt16 = 10, quote: UInt16 = 39, slash: UInt16 = 92

        func has(_ sign: [UInt16], _ at: Int) -> Bool { at + sign.count <= text.count && text[at..<at + sign.count].elementsEqual(sign) }
        func isLetter(_ code: UInt16) -> Bool { code == 95 || (65...90).contains(code) || (97...122).contains(code) || code > 127 }
        func isDigit(_ code: UInt16) -> Bool { (48...57).contains(code) }
        func isWord(_ code: UInt16) -> Bool { isLetter(code) || isDigit(code) || inWords.contains(code) }
        func add(to end: Int, _ mark: Mark) {
            marks.append((NSRange(location: at, length: end - at), mark))
            at = end
        }
        func next(after end: Int) -> UInt16? { text[end...].first { $0 != 32 } }
        var startsLine: Bool { text[..<at].last { $0 != 32 && $0 != 9 }.map { $0 == newLine } ?? true }

        while at < text.count {
            let code = text[at]
            if let block = blocks.first(where: { has($0.0, at) }) {
                var end = at + block.0.count
                while end < text.count, !has(block.1, end) { end += 1 }
                add(to: min(text.count, end + block.1.count), .comment)
            } else if line.contains(where: { has($0, at) }) {
                add(to: text[at...].firstIndex(of: newLine) ?? text.count, .comment)
            } else if grammar.hashes, code == 35, startsLine {
                add(to: text[(at + 1)...].firstIndex { !isLetter($0) && $0 != 32 } ?? text.count, .keyword)
            } else if grammar.turns, code == quote, at > 0, isWord(text[at - 1]) || [41, 93, 125, 46, quote].contains(text[at - 1]) {
                at += 1
            } else if grammar.letter, code == quote {
                let end = at + 1 < text.count && text[at + 1] == slash ? text[min(at + 3, text.count)...].prefix(9).firstIndex(of: quote) : has([quote], at + 2) ? at + 2 : nil
                if let end { add(to: end + 1, .string) } else { at += 1 }
            } else if let (sign, long) = strings.first(where: { has($0.0, at) }) {
                var end = at + sign.count
                while end < text.count, !has(sign, end), long || text[end] != newLine { end += text[end] == slash ? 2 : 1 }
                end = min(text.count, end < text.count && has(sign, end) ? end + sign.count : end)
                add(to: end, grammar.keys && next(after: end) == 58 ? .name : .string)
            } else if isDigit(code) {
                var end = at + 1
                while end < text.count, isDigit(text[end]) || isLetter(text[end]) || text[end] == 46 && !has([46, 46], end)
                    || [43, 45].contains(text[end]) && [69, 101].contains(text[end - 1]) && !has([48, 120], at) { end += 1 }
                add(to: end, .number)
            } else if names.contains(code), at + 1 < text.count, isLetter(text[at + 1]) {
                add(to: text[(at + 1)...].firstIndex { !isWord($0) } ?? text.count, .name)
            } else if isLetter(code) {
                let end = text[at...].firstIndex { !isWord($0) } ?? text.count
                let word = String(decoding: text[at..<end], as: UTF16.self)
                if grammar.words.contains(grammar.anyCase ? word.lowercased() : word) { add(to: end, .keyword) }
                else if grammar.keys, next(after: end) == 58 { add(to: end, .name) }
                else if grammar.types, (65...90).contains(code) { add(to: end, .type) }
                else if end < text.count, text[end] == 40 { add(to: end, .name) }
                else { at = end }
            } else {
                at += 1
            }
        }
        return marks
    }

    private static func words(_ more: String, _ base: String = "") -> Set<String> { Set((base + " " + more).split(separator: " ").map(String.init)) }

    private static let grammars: [Self: Grammar] = {
        let inC = "auto break case char const continue default do double else enum extern float for goto if inline int long register return short signed sizeof static struct switch typedef union unsigned void volatile while NULL"
        let inScript = "async await break case catch class const continue debugger default delete do else export extends false finally for from function get if import in instanceof let new null of return set static super switch this throw true try typeof undefined var void while with yield"
        let slashes = [(open: "/*", close: "*/")]
        func like(_ words: Set<String>, strings: [String] = ["\""], long: Set<String> = [], letter: Bool = true, names: String = "", hashes: Bool = false) -> Grammar {
            Grammar(words: words, line: ["//"], blocks: slashes, strings: strings, long: long, letter: letter, names: names, hashes: hashes)
        }
        return [
            .c: like(words("bool true false restrict _Bool", inC), hashes: true),
            .cpp: like(words("bool true false class namespace template typename public private protected virtual override final new delete this operator friend using try catch throw constexpr nullptr noexcept explicit mutable static_cast dynamic_cast concept requires co_await co_return co_yield", inC), hashes: true),
            .objectivec: like(words("BOOL YES NO nil id self super instancetype in weak strong nonatomic atomic copy assign readonly readwrite", inC), names: "@", hashes: true),
            .csharp: like(words("abstract as async await base bool break byte case catch char checked class const continue decimal default delegate do double else enum event explicit extern false finally fixed float for foreach get goto if implicit in int interface internal is lock long namespace new null object operator out override params private protected public readonly record ref return sbyte sealed set short sizeof static string struct switch this throw true try typeof uint ulong using var virtual void volatile when where while yield"), hashes: true),
            .java: like(words("abstract assert boolean break byte case catch char class const continue default do double else enum extends false final finally float for goto if implements import instanceof int interface long native new null package private protected public record return sealed short static strictfp super switch synchronized this throw throws transient true try var void volatile while yield"), strings: ["\"\"\"", "\""], long: ["\"\"\""], names: "@"),
            .kotlin: like(words("abstract as break by catch class companion const constructor continue data do else enum false final finally for fun if import in init inline interface internal is it lateinit null object open operator out override package private protected public return sealed super suspend this throw true try typealias val var vararg when where while"), strings: ["\"\"\"", "\""], long: ["\"\"\""], names: "@"),
            .swift: like(words("actor any as associatedtype async await break case catch class continue convenience default defer deinit do else enum extension fallthrough false fileprivate final for func get guard if import in indirect init inout internal is isolated lazy let mutating nil nonisolated open operator override precedencegroup private protocol public repeat required rethrows return self Self set some static struct subscript super switch throw throws true try typealias unowned var weak where while"), strings: ["\"\"\"", "\""], long: ["\"\"\""], letter: false, names: "@#."),
            .go: like(words("break case chan const continue default defer else fallthrough false for func go goto if import interface iota map nil package range return select struct switch true type var bool byte error float32 float64 int int8 int16 int32 int64 rune string uint uint8 uint16 uint32 uint64 any append cap close copy len make new panic print println recover"), strings: ["`", "\""], long: ["`"]),
            .rust: like(words("as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type unsafe use where while bool char f32 f64 i8 i16 i32 i64 i128 isize str u8 u16 u32 u64 u128 usize"), long: ["\""]),
            .javascript: like(words(inScript), strings: ["`", "\"", "'"], long: ["`"], letter: false, names: "@"),
            .typescript: like(words("abstract any as asserts bigint boolean declare enum implements infer interface is keyof module namespace never number object override private protected public readonly satisfies string symbol type unknown", inScript), strings: ["`", "\"", "'"], long: ["`"], letter: false, names: "@"),
            .php: Grammar(words: words("abstract and array as break callable case catch class clone const continue declare default do echo else elseif empty enum extends false final finally fn for foreach function global if implements include include_once instanceof insteadof interface isset list match namespace new null or parent print private protected public readonly require require_once return self static switch this throw trait true try unset use var while xor yield int float bool string void mixed"),
                          line: ["//", "#"], blocks: slashes, strings: ["\"", "'"], long: ["\"", "'"], names: "$"),
            .python: Grammar(words: words("False None True and as assert async await break case class continue def del elif else except finally for from global if import in is lambda match nonlocal not or pass raise return self try while with yield"),
                             line: ["#"], strings: ["\"\"\"", "'''", "\"", "'"], long: ["\"\"\"", "'''"], names: "@"),
            .ruby: Grammar(words: words("BEGIN END alias and attr_accessor attr_reader attr_writer begin break case class def defined? do else elsif end ensure extend false for if in include module next nil not or private protected public raise redo require require_relative rescue retry return self super then true undef unless until when while yield"),
                           line: ["#"], blocks: [("=begin", "=end")], strings: ["\"", "'", "`"], inWords: "?!", names: "@$:"),
            .r: Grammar(words: words("if else repeat while function for in next break TRUE FALSE NULL Inf NaN NA NA_integer_ NA_real_ NA_character_ library require return"), line: ["#"], strings: ["\"", "'", "`"], inWords: ".", types: false),
            .matlab: Grammar(words: words("break case catch classdef continue else elseif end events enumeration for function global if methods otherwise parfor persistent properties return spmd switch try while true false pi inf nan"),
                             line: ["%"], blocks: [("%{", "%}")], strings: ["\"", "'"], turns: true, types: false),
            .lua: Grammar(words: words("and break do else elseif end false for function goto if in local nil not or repeat return then true until while self"),
                          line: ["--"], blocks: [("--[[", "]]"), ("[[", "]]")], strings: ["\"", "'"], types: false),
            .haskell: Grammar(words: words("as case class data default deriving do else family forall foreign hiding if import in infix infixl infixr instance let mdo module newtype of proc qualified rec then type where"),
                              line: ["--"], blocks: [("{-", "-}")], letter: true, inWords: "'"),
            .ocaml: Grammar(words: words("and as assert begin class constraint do done downto else end exception external false for fun function functor if in include inherit initializer lazy let match method module mutable new nonrec object of open or private rec sig struct then to true try type val virtual when while with int float string bool char unit list array option"),
                            blocks: [("(*", "*)")], letter: true, inWords: "'"),
            .racket: Grammar(words: words("define define-struct define-syntax define-values lambda let let* letrec if cond else case when unless begin set! and or not quote quasiquote unquote struct for for/list for/fold for/sum match require provide module null empty cons car cdr first rest list map filter foldl foldr apply true false"),
                             line: [";", "#lang"], blocks: [("#|", "|#")], long: ["\""], inWords: "-?!*/<>=+", types: false),
            .sql: Grammar(words: words("add all alter and any as asc avg begin between bigint boolean by case cast char check coalesce column commit constraint count create cross current_date database date decimal default delete desc distinct double drop else end except exists false float foreign from full function group having if in index inner insert int integer intersect into is join key left like limit max min natural not null numeric offset on or order outer over partition primary procedure real references replace returns right rollback rows select set smallint sum table text then time timestamp top trigger true truncate union unique update using values varchar view when where with"),
                          line: ["--"], blocks: slashes, strings: ["'", "\""], types: false, anyCase: true),
            .bash: Grammar(words: words("alias break case cd continue declare do done echo elif else esac eval exec exit export false fi for function if in local printf pwd read readonly return select set shift source test then trap true type unset until while"),
                           line: ["#"], strings: ["\"", "'", "`"], long: ["\"", "'"], names: "$", types: false),
            .css: Grammar(words: words("important inherit initial unset auto none block inline flex grid absolute relative fixed sticky solid dashed dotted bold normal center"),
                          blocks: slashes, strings: ["\"", "'"], inWords: "-", names: ".#@", types: false, keys: true),
            .json: Grammar(words: words("true false null"), types: false, keys: true),
        ]
    }()

    // MARK: The two that are read by lines and by tags

    private static func markdown(_ text: String) -> [(range: NSRange, mark: Mark)] {
        var marks: [(range: NSRange, mark: Mark)] = [], inCode = false
        for line in TextList.lines(of: text) {
            let all = NSRange(location: line.start, length: line.text.utf16.count), start = line.text.trimmingCharacters(in: .whitespaces)
            if start.hasPrefix("```") {
                inCode.toggle()
                marks.append((all, .keyword))
            } else if inCode {
                marks.append((all, .string))
            } else if start.wholeMatch(of: /#{1,6} .*/) != nil {
                marks.append((all, .keyword))
            } else if start.hasPrefix(">") {
                marks.append((all, .comment))
            } else {
                for part in line.text.matches(of: /(?<list>^\s*(?:[-*+]|\d+\.) )|(?<code>`[^`]+`)|(?<strong>\*\*[^*]+\*\*|__[^_]+__)|(?<link>\[[^\]]*\]\([^)]*\))/) {
                    marks.append((shifted(part.range, in: line.text, by: line.start), part.output.list != nil ? .keyword : part.output.code != nil ? .string : part.output.strong != nil ? .type : .name))
                }
            }
        }
        return marks.filter { $0.range.length > 0 }
    }

    private static func html(_ text: String) -> [(range: NSRange, mark: Mark)] {
        var marks: [(range: NSRange, mark: Mark)] = []
        for part in text.matches(of: /(?<comment><!--(?s:.)*?(?:-->|$))|(?<tag><[\/!]?[A-Za-z][A-Za-z0-9-]*)(?<rest>[^>]*)/) {
            if part.output.comment != nil {
                marks.append((NSRange(part.range, in: text), .comment))
                continue
            }
            guard let tag = part.output.tag, let rest = part.output.rest else { continue }
            marks.append((NSRange(tag.startIndex..<tag.endIndex, in: text), .keyword))
            for own in rest.matches(of: /(?<value>"[^"]*"|'[^']*')|(?<name>[A-Za-z_:@][A-Za-z0-9_:.-]*)/) {
                marks.append((NSRange(own.range, in: text), own.output.value != nil ? .string : .name))
            }
        }
        return marks
    }

    private static func shifted(_ range: Range<String.Index>, in line: String, by start: Int) -> NSRange {
        var range = NSRange(range, in: line)
        range.location += start
        return range
    }
}

nonisolated extension CodeLanguage {
    /// The one chosen last, which the next block starts in.
    static var last: CodeLanguage {
        get { UserDefaults.standard.string(forKey: "text.code").flatMap { CodeLanguage(rawValue: $0) } ?? .plain }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "text.code") }
    }
}

nonisolated extension TextBody {
    /// A block of code in a language, on a quiet ground.
    init(code: CodeLanguage, like text: TextBody) {
        self = TextBody(string: "", size: text.size, colour: text.colour)
        makeCode(code)
    }

    /// The letters stay, and what a line or a letter had beyond them is no part of code.
    mutating func makeCode(_ language: CodeLanguage) {
        if code == nil {
            string = plain
            take([])
            (lines, font, alignment, rightToLeft) = ([:], nil, nil, false)
            if note == nil, ground == nil { ground = Ground(colour: Self.codeGround) }
        }
        block = .code(language.rawValue)
    }

    /// Lines of letters again.
    mutating func makePlain() {
        block = nil
        if ground == Ground(colour: Self.codeGround) { ground = nil }
    }

    private static let codeGround: [CGFloat] = [0.945, 0.945, 0.945, 1]

    /// Nil: no code. A language this build does not know is shown as plain text.
    var code: CodeLanguage? {
        guard case .code(let name) = block else { return nil }
        return CodeLanguage(rawValue: name) ?? .plain
    }

    static let codeStep = "    "

    /// What Return types in code: a new line that starts as deep as the one before it, and one
    /// step more after what opens a block.
    func newCodeLine(at place: Int) -> String {
        let before = (string as NSString).substring(to: place).split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
        let deep = before.prefix { $0 == " " || $0 == "\t" }
        return "\n" + deep + (before.last(where: { $0 != " " }).map { "{([:".contains($0) } ?? false ? Self.codeStep : "")
    }
}
