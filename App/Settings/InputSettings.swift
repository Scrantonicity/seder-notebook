import Foundation

/// How the student writes and what a tap with fingers does. The choices are kept on the iPad
/// under these keys.
enum InputSettings {
    /// Off: only the pencil writes, and a finger scrolls and zooms. On: a finger writes too.
    static let fingerDraws = "input.fingerDraws"
    /// An Apple Pencil, or one like it, wrote here at least once.
    static let pencilSeen = "input.pencilSeen"
    /// The pencil that wrote last tells how hard it is pressed.
    static let pencilPresses = "input.pencilPresses"
    /// Going back and forth over what is written with a pen takes it off the page.
    static let scribbleErases = "input.scribbleErases"
    /// A pen that rests in a closed place fills it.
    static let inkFills = "input.inkFills"
    /// A line written on a board begins and ends on the dots of its ground.
    static let inkToDots = "input.inkToDots"
    /// A tap with two fingers takes back the last stroke.
    static let twoFingerUndo = "input.twoFingerUndo"
    /// A tap with three fingers puts back what was taken back.
    static let threeFingerRedo = "input.threeFingerRedo"
    /// Taking back and putting back ask for two taps, one after the other, and not for one.
    static let tapsTwice = "input.tapsTwice"
    /// A finger that rests on the page opens the writing window there, and not the menu.
    static let restOpensWindow = "input.restOpensWindow"
    /// On: Apple's own tray of tools in the place of the app's bar, with everything as the
    /// tray does it.
    static let systemTools = "input.systemTools"
    /// Two fingers that spread or close zoom the page.
    static let pinchZoom = "input.pinchZoom"
    /// A tap with four fingers leaves only the page, and brings the bars back.
    static let fourFingerFocus = "input.fourFingerFocus"
    /// Notebooks show one page at a time, unless a notebook has a choice of its own.
    static let onePage = "view.onePage"
    /// A page that is turned moves aside.
    static let turnAnimation = "view.turnAnimation"
    /// The iPad does not dim or lock while a notebook is open.
    static let stayAwake = "view.stayAwake"

    /// The time and the battery at the top of an open notebook.
    static let statusBar = "view.statusBar"

    /// A finger drawn in from the edge opens the list of notebooks. Off: it goes back to the library.
    static let switcher = "input.switcher"
    /// The notebooks that are open, as tabs over the page.
    static let tabs = "view.tabs"

    /// The number of the page over the page, with arrows.
    static let pageCounter = "view.pageCounter"
    /// In focus, a small key that tells what the fingers do.
    static let focusHelp = "view.focusHelp"

    /// While the app is dark, light pages are shown dark too, unless a notebook has a choice of its own.
    static let pageNight = "view.pageNight"

    /// What is off until the student turns it on: everything else is on.
    static let offAtFirst: Set<String> = [scribbleErases, inkToDots, fingerDraws, systemTools, onePage, stayAwake, statusBar, tapsTwice, restOpensWindow, tabs]

    /// A choice as it stands. Before the student chose, a finger does not write, the tools
    /// are the app's own, the pages are one scroll and the iPad locks as it is set to.
    static func isOn(_ key: String, in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: key) as? Bool ?? !offAtFirst.contains(key)
    }

    /// A plain stylus is a finger to the iPad. So the first finger that is drawn over the page with a
    /// pen in hand is asked about, once: until a pencil was here, or the student chose.
    static func asksWhatWrites(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: fingerDraws) == nil && !defaults.bool(forKey: pencilSeen)
    }
}

#if canImport(UIKit)
import PencilKit
import UIKit

extension InputSettings {
    /// What the canvas takes ink from. Off means the pencil alone, stated outright: the system's
    /// `.default` follows the iPad's own finger-drawing preference, so a finger could still write.
    static func drawingPolicy(fingerDraws: Bool) -> PKCanvasViewDrawingPolicy {
        fingerDraws ? .anyInput : .pencilOnly
    }

    /// What a double tap on the pencil does, as the student chose in the iPad's settings.
    /// The app reads the choice to show it, and never changes or overrides it.
    static var doubleTap: String { words(for: UIPencilInteraction.preferredTapAction) }

    /// What a squeeze of the pencil does, as chosen in the iPad's settings.
    static var squeeze: String {
        if #available(iOS 17.5, *) { words(for: UIPencilInteraction.preferredSqueezeAction) } else { asOnTheIPad }
    }

    private static let asOnTheIPad = "לפי הגדרות האייפד"

    /// What a gesture of the pencil asks of the app's tools when the iPad's settings give it
    /// `action`. A shortcut is the iPad's own to run, and a choice a later system adds is not
    /// guessed at: both ask nothing.
    static func ask(for action: UIPencilPreferredAction) -> PencilAsk {
        if #available(iOS 17.5, *), action == .showContextualPalette { return .palette }
        return switch action {
        case .switchEraser: .eraser
        case .switchPrevious: .lastTool
        case .showColorPalette, .showInkAttributes: .options
        default: .nothing
        }
    }

    /// What a double tap asks, and a squeeze, as the iPad is set now.
    static var tapAsk: PencilAsk { ask(for: UIPencilInteraction.preferredTapAction) }
    static var squeezeAsk: PencilAsk {
        if #available(iOS 17.5, *) { ask(for: UIPencilInteraction.preferredSqueezeAction) } else { .nothing }
    }

    static func words(for action: UIPencilPreferredAction) -> String {
        if #available(iOS 17.5, *) {
            if action == .showContextualPalette { return "לוח הכלים" }
            if action == .runSystemShortcut { return "קיצור דרך" }
        }
        return switch action {
        case .ignore: "כבוי"
        case .switchEraser: "מעבר למחק"
        case .switchPrevious: "מעבר לכלי הקודם"
        case .showColorPalette: "לוח הצבעים"
        case .showInkAttributes: "עובי הקו"
        default: asOnTheIPad // a choice a later system adds
        }
    }
}
#endif
