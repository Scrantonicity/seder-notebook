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
