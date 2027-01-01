import CoreGraphics
import PencilKit
import SwiftUI

/// The pictures of how notebooks are shown: two in one window, their tabs and their list.
extension Launch {
    /// "showing": the screen of an audience, drawn over the notebook's own.
    static let audience = AudienceView()

    /// What is open in the window for a picture; nil when the screen is not one of these.
    /// "split" two notebooks beside each other, "split-same" one notebook on two of its pages,
    /// "split-column" one above the other, "tabs" one notebook with the tabs of two over it, and
    /// "switcher" the list of notebooks over the page; "beside" the same list as it asks what to open
    /// beside the notebook, and "beside-half" that in a window half an iPad wide.
    static func openNotebooks(_ screen: String, _ store: NotebookStore, lecture: UUID) -> OpenNotebooks? {
        guard let deck = store.liveNotebooks.first(where: { $0.title == "מבוא לכלכלה · הרצאה 4" })?.id else { return nil }
        var open = OpenNotebooks()
        open.open(lecture)
        switch screen {
        case "split": open.open(deck, on: .left)
        case "split-same": open.open(lecture, at: store.notebook(lecture)?.livePages.last?.id, on: .left)
        case "split-column": open.open(deck, on: .bottom)
        case "tabs": open.open(deck)
        case "switcher", "beside", "beside-half": break
        default: return nil
        }
        return open
    }
}

struct AudienceSample: UIViewRepresentable {
    func makeUIView(context: Context) -> AudienceView { Launch.audience }
    func updateUIView(_ view: AudienceView, context: Context) {}
}
