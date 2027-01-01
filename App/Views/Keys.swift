import SwiftUI
import UIKit

/// What a key of a keyboard asks for.
nonisolated enum KeyAsk: Hashable, Sendable {
    case newNotebook, choosePage, newWindow, settings
    /// The order of the notebooks in the library.
    case sort(Library.Sort)
    case find, findNext, findPrevious
    case newPage, nextPage, previousPage, firstPage, lastPage, manager
    case zoomIn, zoomOut, fit, focus
    case tool(Int), lastTool, eraser, colour(Int), nextColour, previousColour, width(Int)
    case share, print, library, switcher
    case insertText, insertPicture, insertFormula, insertGraph, largerLetters, smallerLetters
}

/// One key: its name in the menu and in the list that holding ⌘ shows.
struct AppKey: Identifiable {
    let ask: KeyAsk
    let title: String
    let keys: KeyboardShortcut?
    var id: KeyAsk { ask }

    init(_ ask: KeyAsk, _ title: String, _ key: KeyEquivalent? = nil, _ modifiers: EventModifiers = .command) {
        self.ask = ask
        self.title = title
        keys = key.map { KeyboardShortcut($0, modifiers: modifiers) }
    }

    static let newNotebook = AppKey(.newNotebook, "מחברת חדשה", "n")
    /// The sheet that asks for a name and a page first.
    static let choosePage = AppKey(.choosePage, "מחברת חדשה, עם בחירת דף", "n", [.command, .option])
    static let newWindow = AppKey(.newWindow, "חלון חדש", "n", [.command, .shift])
    static let settings = AppKey(.settings, "הגדרות", ",")
    static let sorts = Library.Sort.allCases.enumerated().map { AppKey(.sort($1), "סידור: \($1.title)", digit($0 + 1), [.control, .command]) }

    static let search = [AppKey(.find, "חיפוש במחברת", "f"), AppKey(.findNext, "התוצאה הבאה", "g"),
                         AppKey(.findPrevious, "התוצאה הקודמת", "g", [.command, .shift])]
    static let pages = [AppKey(.newPage, "עמוד חדש", .return),
                        AppKey(.nextPage, "העמוד הבא", .downArrow, .option), AppKey(.previousPage, "העמוד הקודם", .upArrow, .option),
                        AppKey(.firstPage, "תחילת המחברת", .upArrow), AppKey(.lastPage, "סוף המחברת", .downArrow),
                        AppKey(.manager, "כל הדפים", "p", [.command, .option])]
    static let view = [AppKey(.zoomIn, "הגדלה", "+"), AppKey(.zoomOut, "הקטנה", "-"), AppKey(.fit, "לרוחב המסך", "0", .control),
                       AppKey(.focus, "רק הדף", "f", [.command, .shift])]
    static let notebook = [AppKey(.switcher, "מעבר למחברת אחרת", "s", [.command, .shift]), AppKey(.share, "שיתוף", "e", [.command, .option]), AppKey(.print, "הדפסה", "p"), AppKey(.library, "חזרה לספרייה", "l", [.command, .option])]
    static let insert = [AppKey(.insertText, "תיבת טקסט", "t", [.command, .shift]), AppKey(.insertPicture, "תמונה", "i", [.command, .shift]),
                         AppKey(.insertFormula, "נוסחה", "m", [.command, .shift]), AppKey(.insertGraph, "גרף")]
    static let letters = [AppKey(.largerLetters, "אותיות גדולות יותר"), AppKey(.smallerLetters, "אותיות קטנות יותר")]
    /// The tools as they stand in the bar, and after them the pens the student saved.
    static var tools: [AppKey] { tools(ToolState.keptBar()) }
    static func tools(_ kinds: [ToolSlot]) -> [AppKey] { (0..<9).map { place in
         AppKey(.tool(place), place < kinds.count ? kinds[place].name : "עט שמור \(place - kinds.count + 1)", digit(place + 1))
    } }
    static let otherTools = [AppKey(.lastTool, "הכלי הקודם"), AppKey(.eraser, "למחק")]
    static let widths = [AppKey(.width(0), "קו דק", "1", [.control, .option]), AppKey(.width(1), "קו רגיל", "2", [.control, .option]),
                         AppKey(.width(2), "קו עבה", "3", [.control, .option])]
    static let colours = (0..<8).map { AppKey(.colour($0), "צבע \($0 + 1)", digit($0 + 1), [.command, .option]) }
    static let nextColours = [AppKey(.previousColour, "הצבע הקודם", "9", [.command, .option]),
                              AppKey(.nextColour, "הצבע הבא", "0", [.command, .option])]
    static var all: [AppKey] { [newNotebook, choosePage, newWindow, settings] + sorts + search + pages + view + notebook + insert + letters + tools + otherTools + widths + colours + nextColours }

    private static func digit(_ number: Int) -> KeyEquivalent { KeyEquivalent(Character("\(number)")) }
}

extension ToolState {
    /// What a key asks of the tools.
    func answer(_ key: KeyAsk) {
        let colours = style.colours(of: tool).count
        switch key {
        case .tool(let place):
            if bar.indices.contains(place) {
                tap(bar[place])
            } else if savedPens.indices.contains(place - bar.count) {
                take(savedPens[place - bar.count])
            }
        case .lastTool: doubleTapForLastTool()
        case .eraser: tap(.eraser)
        case .colour(let place): chooseColour(place)
        case .nextColour: if colours > 0 { chooseColour((style.colour + 1) % colours) }
        case .previousColour: if colours > 0 { chooseColour((style.colour + colours - 1) % colours) }
        case .width(let place):
            let keys = style.widthKeys(of: tool)
            if keys.indices.contains(place) { chooseWidth(keys[place]) }
        default: break
        }
    }
}

extension PageObjects {
    /// What a key puts on the page, and what it does to the letters being typed.
    func answer(_ key: KeyAsk) {
        switch key {
        case .insertText: if let layer, let spot = layer.landing() { layer.addText(at: spot) }
        case .insertPicture: insert(.photos)
        case .insertFormula: ask(.formula(""))
        case .insertGraph: ask(.graph(GraphBody()))
        case .largerLetters, .smallerLetters:
            guard doing == .typing, let size = TextBody.size(caret.size, key == .largerLetters ? 1 : -1) else { return }
            write { $0.setSize(size) }
        default: break
        }
    }
}

/// What the screen in front does with a key. Nil while a sheet covers it: the keys are the sheet's.
/// Two answers of one screen are the same one, so that the menus are not built again whenever it is drawn.
nonisolated struct KeyAnswer: Equatable {
    /// The notebook on screen, or nil for the library.
    let notebook: UUID?
    /// The half of the window it is in: the same notebook may be in both.
    var side: UUID?
    let answer: @MainActor (KeyAsk) -> Void

    static func == (one: KeyAnswer, other: KeyAnswer) -> Bool { one.notebook == other.notebook && one.side == other.side }
}

extension FocusedValues {
    private struct Notebook: FocusedValueKey { typealias Value = KeyAnswer }
    private struct Library: FocusedValueKey { typealias Value = KeyAnswer }

    var notebookKeys: KeyAnswer? {
        get { self[Notebook.self] }
        set { self[Notebook.self] = newValue }
    }

    var libraryKeys: KeyAnswer? {
        get { self[Library.self] }
        set { self[Library.self] = newValue }
    }
}

/// The keys of the app, in the menus of the iPad and in the list that holding ⌘ shows. Undo and
/// redo are the system's own: they reach the page, or the text that is being typed.
struct AppKeys: Commands {
    @FocusedValue(\.notebookKeys) private var notebook
    @FocusedValue(\.libraryKeys) private var library
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            button(AppKey.newNotebook, notebook ?? library)
            button(AppKey.choosePage, library)
            Button(AppKey.newWindow.title) { openWindow(value: WindowStart()) }.keyboardShortcut(AppKey.newWindow.keys)
        }
        CommandGroup(replacing: .appSettings) { button(AppKey.settings, notebook ?? library) }
        CommandMenu("ספרייה") { ForEach(AppKey.sorts) { button($0, library) } }
        CommandMenu("מחברת") {
            buttons(AppKey.search)
            Divider()
            buttons(AppKey.view)
            Divider()
            buttons(AppKey.notebook)
        }
        CommandMenu("דפים") { buttons(AppKey.pages) }
        CommandMenu("הוספה") {
            buttons(AppKey.insert)
            Divider()
            buttons(AppKey.letters)
        }
        CommandMenu("כלים") {
            buttons(AppKey.tools)
            buttons(AppKey.otherTools)
            Divider()
            buttons(AppKey.widths)
            Divider()
            buttons(AppKey.colours)
            buttons(AppKey.nextColours)
        }
    }

    private func buttons(_ keys: [AppKey]) -> some View {
        ForEach(keys) { button($0, notebook) }
    }

    private func button(_ key: AppKey, _ screen: KeyAnswer?) -> some View {
        Button(key.title) { screen?.answer(key.ask) }
            .keyboardShortcut(key.keys)
            .disabled(screen == nil)
    }
}

extension NotebookCanvasView {
    /// The keys with no ⌘, which are the page's only while nothing is typed: Space and the arrows
    /// move through it. ⌘ with the key of + zooms in with no need of Shift.
    static let pageKeys = [key("מסך קדימה", " "), key("מסך אחורה", " ", .shift),
                           key("למעלה בדף", UIKeyCommand.inputUpArrow), key("למטה בדף", UIKeyCommand.inputDownArrow), key("", "=", .command),
                           key("מצב לילה", "i", .command), // while a text is typed it is that text's own key, for slanted letters
                           key("הדבקה", "v", .command)]
    /// The keys of what is chosen on the page, there only while something is.
    static let chosenKeys = [key(LassoAction.copy.title, "c", .command), key(LassoAction.cut.title, "x", .command),
                             key(LassoAction.duplicate.title, "d", .command), key(LassoAction.delete.title, "\u{8}"),
                             key("", "\u{7F}")]

    private static func key(_ title: String, _ input: String, _ modifiers: UIKeyModifierFlags = []) -> UIKeyCommand {
        let key = UIKeyCommand(title: title, action: #selector(pageKey), input: input, modifierFlags: modifiers)
        key.wantsPriorityOverSystemBehavior = true
        return key
    }

    /// Whether a key has something on the page to do its work with.
    var hasChosen: Bool { lasso.selection != nil || things.doing == .chosen }

    /// What the bar over the choice does: with all that the lasso holds, or with the one thing. A
    /// locked thing is copied, and nothing else is done with it.
    private func onChosen(_ all: LassoAction, _ one: ElementAction) {
        if lasso.selection != nil { return lasso.perform(all) }
        guard things.doing == .chosen, let element = things.chosen?.element, one == .copy || !element.locked else { return }
        things.perform(one)
    }

    @objc func pageKey(_ key: UIKeyCommand) {
        switch key.input {
        case " ": screen(key.modifierFlags.contains(.shift) ? -1 : 1)
        case UIKeyCommand.inputUpArrow: move(by: -Size.head)
        case UIKeyCommand.inputDownArrow: move(by: Size.head)
        case "i": onNight?()
        case "c": onChosen(.copy, .copy)
        case "x": onChosen(.cut, .cut)
        case "d": onChosen(.duplicate, .duplicate)
        case "v": things.paste()
        case "=": zoom(up: true)
        default: onChosen(.delete, .delete)
        }
    }
}
