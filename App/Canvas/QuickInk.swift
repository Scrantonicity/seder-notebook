import UIKit

/// On trial, and off until it is chosen in the settings: the pencil's touches are handed over later in the frame, and what
/// they draw is shown a frame sooner (`UIUpdateLink`). A page has one of these, and runs it while it is on the screen.
/// Should the app end while it runs, it is off at the next launch (`afterLaunch`).
/// `requiresContinuousUpdates` is not for here: on a link without an action it ends the app at once.
final class QuickInk {
    static let key = "input.quickInk"
    /// What is kept under the key. `ended`: it was on, and turned off by itself.
    static let on = "on", ended = "ended"

    /// A build on trial, on an iPad that has the link. A build that goes outside the team is given no address
    /// of the platform, and has no trials in it either.
    nonisolated static let isAsked: Bool = {
        #if !targetEnvironment(macCatalyst)
        if #available(iOS 18, *) {
            #if DEBUG || targetEnvironment(simulator)
            return true
            #else
            return isTrial(receipt: Bundle.main.appStoreReceiptURL?.lastPathComponent, address: Bundle.main.object(forInfoDictionaryKey: "SederAddress") as? String)
            #endif
        }
        #endif
        return false
    }()

    nonisolated static func isTrial(receipt: String?, address: String?) -> Bool { receipt == "sandboxReceipt" && address?.isEmpty == false }

    static func isChosen(in defaults: UserDefaults, isAsked: Bool = isAsked) -> Bool { isAsked && defaults.string(forKey: key) == on }

    // MARK: The guard

    /// Holds a file for each one that runs: a file is there also after an app that ended in the middle.
    static let folder = URL.applicationSupportDirectory.appending(path: "quick-ink", directoryHint: .isDirectory)

    /// Before any page is on the screen: a file that is still there is of one that ran when the app ended.
    static func afterLaunch(in defaults: UserDefaults = .standard, folder: URL = folder) {
        guard let left = try? FileManager.default.contentsOfDirectory(atPath: folder.path), !left.isEmpty else { return }
        defaults.set(ended, forKey: key)
        try? FileManager.default.removeItem(at: folder)
    }

    private let mark: URL
    private var stop: (() -> Void)?

    init(folder: URL = QuickInk.folder) { mark = folder.appending(path: UUID().uuidString) }

    var isOn: Bool { stop != nil }

    /// Without a file to tell of it, it does not run.
    func run(_ on: Bool, for view: UIView) {
        guard on != isOn else { return }
        guard on else {
            stop?()
            stop = nil
            try? FileManager.default.removeItem(at: mark)
            return
        }
        #if !targetEnvironment(macCatalyst)
        guard #available(iOS 18, *) else { return }
        do {
            try FileManager.default.createDirectory(at: mark.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: mark)
        } catch { return }
        let link = UIUpdateLink(view: view)
        link.wantsLowLatencyEventDispatch = true
        link.wantsImmediatePresentation = true
        link.isEnabled = true
        stop = { link.isEnabled = false }
        #endif
    }

    // MARK: What the iPad gave

    /// The pencil's steps since the app began, those that were handed over late in the frame, and those shown a frame sooner.
    /// The iPad may say no to either, and the hand alone cannot tell.
    private(set) static var steps = (all: 0, handed: 0, shown: 0)

    func count(in view: UIView) {
        #if !targetEnvironment(macCatalyst)
        guard isOn, #available(iOS 18, *), let now = UIUpdateInfo.current(for: view) else { return }
        Self.steps.all += 1
        if now.isPerformingLowLatencyPhases { Self.steps.handed += 1 }
        if now.isImmediatePresentationExpected { Self.steps.shown += 1 }
        #endif
    }
}

enum QuickInkWords {
    static let title = "דיו מהיר (ניסיון)"

    static func text(_ choice: String, steps: (all: Int, handed: Int, shown: Int)) -> String {
        switch choice {
        case QuickInk.ended: "נכבה לבד, כי האפליקציה נסגרה כשהוא פעל. אפשר להדליק שוב."
        case QuickInk.on where steps.all > 0: "פועל. מתוך \(steps.all) צעדים של העט, \(steps.handed) נמסרו מהר ו-\(steps.shown) הוצגו מהר."
        default: "הדיו אמור להופיע מעט מוקדם יותר אחרי העט. אם האפליקציה נסגרת כשהוא פועל, הוא נכבה לבד."
        }
    }
}
