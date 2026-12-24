/// The six colours a subject can have, by number. This list is the one place that says which
/// they are; the hue each is drawn in is `UIColor.hue(_:)`, so hues are swapped there alone.
nonisolated enum SubjectColour: Int, CaseIterable, Identifiable, Sendable {
    case red = 1, orange, yellow, green, blue, purple

    var id: Self { self }

    /// The name kept on disk, one every build can read.
    var stored: String { Self.names[rawValue - 1] }

    /// The colour of a stored name. Two names of older builds are drawn as the nearest of the
    /// six and stay on disk as they are. Nil: no colour, or a name this build does not know.
    init?(stored name: String?) {
        switch name {
        case "teal": self = .green
        case "pink": self = .red
        default:
            guard let name, let at = Self.names.firstIndex(of: name) else { return nil }
            self.init(rawValue: at + 1)
        }
    }

    private static let names = ["red", "orange", "yellow", "green", "blue", "purple"]

    /// The colour as it is said.
    var title: String {
        switch self {
        case .red: "אדום"
        case .orange: "כתום"
        case .yellow: "צהוב"
        case .green: "ירוק"
        case .blue: "כחול"
        case .purple: "סגול"
        }
    }
}

/// The seventy shades a subject can have beyond the six colours: ten hues, each in seven steps from
/// light to deep. What is stored is the place in this list (`Subject.shade`).
nonisolated enum Shade {
    /// A hue as it is said, the colour earlier builds show in its place, and where it is on the
    /// wheel. The last has no hue.
    static let hues: [(title: String, stored: String?, hue: Double?)] = [
        ("אדום", "red", 0.01), ("כתום", "orange", 0.075), ("צהוב", "yellow", 0.125), ("ירוק", "green", 0.33), ("טורקיז", "teal", 0.47),
        ("תכלת", "blue", 0.54), ("כחול", "blue", 0.61), ("סגול", "purple", 0.73), ("ורוד", "pink", 0.92), ("אפור", nil, nil),
    ]
    static let steps = 7
    static let all = 0..<(hues.count * steps)

    /// The lively ones, after all the steps: nine hues, the first a new subject is offered.
    static let vivid = all.upperBound..<(all.upperBound + lively.count)
    private static let lively: [(hue: Int, saturation: Double, brightness: Double)] = [
        (0, 0.68, 0.95), (1, 0.75, 0.98), (2, 0.75, 0.97), (3, 0.55, 0.76), (5, 0.62, 0.92), (6, 0.68, 0.96), (7, 0.55, 0.9), (8, 0.5, 0.95), (4, 0.8, 0.61),
    ]
    /// The patches of the small sheet, a row after a row: the lively, the deep and the pale, each
    /// hue under itself.
    static let patches: [Int] = Array(vivid) + lively.map { $0.hue * steps + 3 } + lively.map { $0.hue * steps }

    /// Whether this build has it. A later one may have more.
    static func has(_ shade: Int) -> Bool { all.contains(shade) || vivid.contains(shade) }

    private static func hue(_ shade: Int) -> Int { vivid.contains(shade) ? lively[shade - vivid.lowerBound].hue : shade / steps }
    static func title(_ shade: Int) -> String {
        vivid.contains(shade) ? hues[hue(shade)].title : "\(hues[hue(shade)].title) \(shade % steps + 1)"
    }
    static func stored(_ shade: Int) -> String? { hues[hue(shade)].stored }
    /// The name of the tones it is drawn in (`CourseTones.named`): the sky blue has its own.
    static func tone(_ shade: Int) -> String? { hue(shade) == 5 ? "sky" : stored(shade) }

    /// Hue, saturation and brightness.
    static func parts(_ shade: Int) -> (Double, Double, Double) {
        if vivid.contains(shade) {
            let one = lively[shade - vivid.lowerBound]
            return (hues[one.hue].hue ?? 0, one.saturation, one.brightness)
        }
        let step = Double(shade % steps) / Double(steps - 1)
        guard let hue = hues[shade / steps].hue else { return (0, 0, 0.82 - 0.6 * step) }
        return (hue, 0.35 + 0.5 * step, 0.96 - 0.5 * step)
    }
}
