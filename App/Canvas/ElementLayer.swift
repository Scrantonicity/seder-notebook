import PencilKit
import SwiftUI
import UIKit

/// The text, the pictures and the notes of the pages, as a hand works on them. It lies over the
/// canvas and takes no touch from it but those on the text being typed and on the bar of the
/// chosen element: the pencil writes and a finger scrolls as if it were not there.
///
/// An element lies in its page's picture (`PageUnderlay`) with the paper, so a page full of
/// pictures costs a stroke nothing. Only the one held, cropped or typed in is a view, and only
/// for as long. Every change is a step in the canvas' own undo history, among the strokes.
/// ponytail: when a pinch past the zoom limit springs back, the line around the chosen element
/// is where the page ends up a fifth of a second before the page is; put this view inside the
/// one the canvas zooms if that is seen.
final class ElementLayer: UIView, UIGestureRecognizerDelegate, UITextViewDelegate {
    /// A place on a page.
    struct Spot: Equatable {
        let page: UUID
        var at: CGPoint
    }

    struct Chosen {
        let page: UUID
        /// As it is shown now: under a finger that is not yet what the page's file has.
        var element: PageElement
    }

    private struct Drag {
        let grip: ElementGeometry.Grip
        /// Where on the page the finger came down.
        let start: CGPoint
        /// The element as it was then, and the part of it a crop kept.
        let element: PageElement
        let part: CGRect
        /// Where two fingers hold it, on the page, since the second one came or `element` was as it is.
        var pair: (CGPoint, CGPoint)?
        /// The element before any finger held it.
        var before: PageElement?
    }

    private struct Typing {
        let view: ElementTextView
        /// What lay on the page before the typing: the step back leads there.
        var before: [PageElement]
        /// Where the student tapped for a new text: its first letter stands there.
        let from: CGPoint?
        /// A note is never lower than it was.
        let least: CGFloat
        /// What the page's file has by now.
        var written: [PageElement]
        /// The cell, in a table.
        var cell: TableBody.Place?
        /// The student drew the box, so it stays as wide as it was drawn.
        var drawn = false
        /// In a page's own text: what the other pages this typing came to had on them before it.
        var others: [UUID: [PageElement]] = [:]
        /// It is the page's own text, and what passes the page's end goes on in the next one's.
        var flows: Bool { view.body.flow != nil }
    }

    private struct Crop {
        /// The picture as it was, and the whole of it as it would lie on the page.
        let before: PageElement
        let whole: PageElement
        /// What was left of it when the crop began.
        let start: CGRect
        /// What stays of it, in the whole one's own space.
        var part: CGRect
    }

    let store: NotebookStore
    let notebookID: UUID
    let settings: UserDefaults
    let canvas: PKCanvasView
    let underlay: PageUnderlay
    /// The undo history of the canvas.
    var history: () -> UndoManager? = { nil }
    /// Told of a page whose things were just written, with what was on it before and what is now.
    var onWrite: (UUID, [PageElement], [PageElement]) -> Void = { _, _, _ in }
    /// Text went on over the end of the last page, and the notebook has pages the canvas does not show yet.
    var pagesCame: () -> Void = {}
    /// Scrolls the pages by so many points of the screen.
    var scroll: (CGFloat) -> Void = { _ in }
    /// The caret goes to another page: where one page is shown at a time, that one is.
    var turnTo: (UUID) -> Void = { _ in }
    /// While the writing window is open a tap on the page moves it there, whatever lies under it.
    var windowIsOpen: () -> Bool = { false }
    /// A stroke is under way, or a tool has ink in its hand.
    var isBusy: () -> Bool = { false }
    /// The lasso or the eraser has part of the ink off the canvas.
    var inkIsOut: () -> Bool = { false }
    /// A value, so that a test never reads or fills the clipboard of the Mac it runs on. Asked for when
    /// something is copied or pasted: the first answer of the system takes a while, and a notebook would open after it.
    lazy var pasteboard: UIPasteboard = .general
    /// Where the letters that lead somewhere are opened; a test only listens.
    var openLink: (URL) -> Void = { UIApplication.shared.open($0) }
    /// What the screen around the canvas knows of the elements.
    weak var objects: PageObjects? {
        didSet {
            guard objects !== oldValue else { return }
            objects?.layer = self
            makeBar()
            modeChanged()
        }
    }
    /// How much of the bottom of the screen the keyboard takes, with the bar over it. The canvas
    /// makes that room, so what is typed can be scrolled clear of them.
    private(set) var covered: CGFloat = 0

    private(set) var layout = NotebookLayout(pages: [])
    private(set) var offset: CGPoint = .zero
    private(set) var zoom: CGFloat = 1

    /// The tool in hand is one the canvas itself draws or erases with; no other tool leaves ink.
    var toolWrites = true { didSet { if toolWrites != oldValue { gate() } } }
    /// Another view writes in the canvas' place.
    var isLent = false { didSet { gate() } }
    /// The hand is the tool: a touch scrolls, and chooses nothing.
    var isHand = false { didSet { if isHand, !oldValue { letGo() } } }
    /// The light pages are shown on dark paper (`Page.shown`): what is in hand is let go, and the
    /// strips are drawn again.
    var isNight = false {
        didSet {
            guard isNight != oldValue else { return }
            letGo()
            tapes.show([])
            tapesSeen = []
        }
    }
    /// The notebook is only read: nothing is pasted or dropped on its pages.
    var isReading = false
    /// The notebook is closed: ink that comes to its canvas from now on is kept by no one.
    var isClosed = false
    /// Whether the tool in hand takes this touch and draws with it itself (`PageDrawing`).
    var toolTakes: (UITouch) -> Bool = { _ in false }
    /// A finger that is none of the page's: it holds the ruler.
    var isTaken: (UITouch) -> Bool = { _ in false }
    /// The student asked to change the look of the chosen figure.
    var onStyle: (PageElement) -> Void = { _ in }
    /// What is felt when a thing the finger holds comes to lie on a line; the place is in this view.
    var onSnap: (AnyHashable?, CGPoint) -> Void = { _, _ in }

    /// The strips of tape, over the ink and under all that is chosen.
    let tapes = TapeLayer()
    var tapesSeen: [PageSeen] = []
    /// What the eraser went over since it came down: gone from the screen, and from the page once it lifts.
    var erased: [UUID: Set<UUID>] = [:]
    /// What the lasso has in the hand: a picture of it goes with the hand.
    var inHand: Set<UUID> = [] { didSet { if inHand != oldValue { showTapes(on: tapesSeen); arrangeTapes() } } }
    /// Asked before anything is pasted: true when it was all that the lasso copied, and is on the page.
    var pasteFirst: () -> Bool = { false }
    /// Where what is pasted lands, when the student pointed at a place.
    var aim: Spot?
    /// The strokes that were asked to be read as letters, until the screen that reads them takes them.
    var reads: [PKStroke]?
    /// The places a line can hold on to, while one is drawn or an end of it is dragged.
    let holds = CAShapeLayer()
    /// The lines that hold on to what a finger moves, drawn anew at each of its steps.
    private var followers: [LiftedElement] = []
    /// The figure that last took a choice of its tool, and when: many choices in a row are one step back.
    var restyled: (id: UUID, at: TimeInterval)?

    /// The picture another one was asked for in the place of.
    var replacing: (page: UUID, id: UUID)?
    var chosen: Chosen? {
        // On the page only while there is a thing to drag: a touch that writes waits for nothing.
        didSet { if (chosen == nil) != (oldValue == nil) { chosen == nil ? canvas.removeInteraction(carrying) : canvas.addInteraction(carrying) } }
    }
    private lazy var carrying: UIDragInteraction = {
        let carrying = UIDragInteraction(delegate: self)
        carrying.isEnabled = true
        return carrying
    }()
    private var drag: Drag?
    /// A thing is being moved, for the other files of this layer.
    var isDragging: Bool { drag != nil }
    var riding: Riding?
    private var typing: Typing?
    /// The text that is open, for the pencil that writes into it.
    var openText: ElementTextView? { typing?.view }
    private var crop: Crop?
    /// The one that is not drawn with its page now, because a view shows it.
    private var outOfPage: Spot?
    private var hiddenIDs: Set<UUID> = []
    /// The mode came with one text to put: after it the pen is back in hand.
    private var onlyOne = false
    /// The next tap puts a box for a text, and does not type on the page itself.
    private var asksBox = false

    private let stage = UIView()
    private let textStage = TextStage()
    private var lifted: LiftedElement?
    private var liftedPage: UUID?
    private let guides = CAShapeLayer()
    let around = ElementFrame()
    private var bar: UIView?
    private var kept: [UUID: (revision: Int?, elements: [PageElement])] = [:]
    /// The page as it is with the lines a loop took out of its text, until something is done with them.
    private var loose: (page: UUID, id: UUID, elements: [PageElement])?
    private var saving: Task<Void, Never>?

    private let tap = UITapGestureRecognizer()
    private let pan = HoldPan()
    /// The chosen figure is changed by its points, until something else is chosen.
    private(set) var pointing = false
    /// What the finger that just came down holds.
    private var held: (grip: ElementGeometry.Grip, at: CGPoint)?
    /// The line of the chosen table it holds, and not the table.
    private var rule: TableBody.Rule?
    /// The row or the column of the table that a finger moves to another place.
    var tableMove: TableMove?
    private(set) lazy var tableGrips = [false, true].map { isRow in TableGrip(isRow: isRow) { [weak self] in self?.dragTable(isRow, $0) } }
    /// The box the pencil draws for a new text: where it came down, and the box so far.
    private var boxing: (from: Spot, box: CGRect)?
    private(set) var penDown = false
    var penIsDown: Bool { penDown }
    /// The pencil came down on a strip that covers the page.
    private var opensTape = false
    /// The pencil that writes came down on a handle of the chosen thing.
    private var pencilHolds = false
    private var chosenAt: TimeInterval = -.infinity
    private var penLiftedAt: TimeInterval = -.infinity
    private var coverAfterPen: CGFloat?
    private var startedHistory = false

    init(store: NotebookStore, notebookID: UUID, canvas: PKCanvasView, underlay: PageUnderlay, settings: UserDefaults = .standard) {
        (self.store, self.notebookID, self.canvas, self.underlay, self.settings) = (store, notebookID, canvas, underlay, settings)
        super.init(frame: .zero)
        clipsToBounds = true
        stage.clipsToBounds = true
        stage.isUserInteractionEnabled = false
        stage.layer.zPosition = 1 // over the pages' pictures, whenever they are made
        guides.lineWidth = Size.hair
        guides.fillColor = nil
        addSubview(tapes)
        layer.addSublayer(guides)
        holds.lineWidth = Thing.line
        layer.addSublayer(holds)
        around.isHidden = true
        addSubview(around)
        tap.addTarget(self, action: #selector(tapped))
        pan.addTarget(self, action: #selector(panned))
        pan.maximumNumberOfTouches = 2 // the second one sizes and turns what the first one holds
        for gesture in [tap, pan] {
            gesture.delegate = self
            canvas.addGestureRecognizer(gesture)
        }
        canvas.addInteraction(UIDropInteraction(delegate: self))
        canvas.addInteraction(UIIndirectScribbleInteraction(delegate: self))
        underlay.onPicture = { [weak self] in self?.settle($0) }
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoves),
                                               name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        for name in [Notification.Name.NSUndoManagerWillUndoChange, .NSUndoManagerWillRedoChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(willStep), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    var doing: PageObjects.Doing {
        if typing != nil { return .typing }
        if crop != nil { return .cropping }
        return chosen == nil ? .nothing : .chosen
    }

    var mode: PageMode { objects?.mode ?? .ink }

    // MARK: The pages

    /// The canvas scrolled, zoomed, or has other pages.
    func follow(_ layout: NotebookLayout, offset: CGPoint, zoom: CGFloat) {
        (self.layout, self.offset, self.zoom) = (layout, offset, zoom)
        if let chosen {
            if layout.frame(of: chosen.page) == nil {
                forget() // its page is gone, and it with the page
            } else if doing == .chosen, drag == nil {
                // Undone, or changed from outside: it is chosen as it is now.
                if let now = elements(on: chosen.page).first(where: { $0.id == chosen.element.id }) { self.chosen?.element = now } else { forget() }
            }
        }
        arrange()
    }

    /// What lies on a page, the lines a loop holds as a text of their own.
    func elements(on page: UUID) -> [PageElement] {
        if let loose, loose.page == page { return loose.elements }
        return stored(on: page)
    }

    /// The file is read once for each change of it.
    private func stored(on page: UUID) -> [PageElement] {
        let revision = self.page(page)?.elementsRevision
        if let kept = kept[page], kept.revision == revision { return kept.elements }
        let read = store.elements(notebook: notebookID, page: page)
        kept[page] = (revision, read)
        return read
    }

    /// What of it is drawn with the page.
    func shown(on page: UUID) -> [PageElement] {
        let gone = (outOfPage?.page == page ? hiddenIDs : []).union(erased[page] ?? []).union(inHand)
        return gone.isEmpty ? elements(on: page) : elements(on: page).filter { !gone.contains($0.id) }
    }

    /// As it is on the screen, which at night is not as it is in the store.
    func page(_ id: UUID) -> Page? { store.notebook(notebookID)?.pages.first { $0.id == id }?.shown(night: isNight) }

    /// The room its things have: on a board there is no end to it.
    func size(of page: UUID) -> CGSize { layout.isBoard ? .endless : layout.frame(of: page)?.size ?? .zero }

    func isDark(_ page: UUID) -> Bool { self.page(page)?.paperColor.isDark ?? false }

    func write(_ elements: [PageElement], on page: UUID) {
        let old = stored(on: page)
        if loose?.page == page { loose = nil }
        store.save(elements, notebook: notebookID, page: page, later: true)
        kept[page] = (self.page(page)?.elementsRevision, elements)
        onWrite(page, old, elements)
    }

    /// The notebook is open in another place too, and the things on this page changed there.
    /// The text that is typed here goes on, over the page as it is now.
    func changedElsewhere(on page: UUID, from old: [PageElement], to new: [PageElement]) {
        if loose?.page == page { loose = nil }
        if let before = typing?.others[page] { typing?.others[page] = PageElements.changed(before, from: old, to: new) }
        guard layout.frame(of: page) != nil else { return }
        if chosen?.page == page, let typing {
            self.typing?.before = PageElements.changed(typing.before, from: old, to: new)
            self.typing?.written = PageElements.changed(typing.written, from: old, to: new)
        }
        underlay.refresh()
        follow(layout, offset: offset, zoom: zoom)
    }

    /// What lies on a page becomes `new`: written, drawn, and a step that can be taken back.
    /// `before`: what the step leads back to, when that is not what the page has now.
    /// A line that holds on to something goes where that now is, in the same step.
    func set(_ new: [PageElement], on page: UUID, from before: [PageElement]? = nil) {
        let old = before ?? stored(on: page), new = PageElements.flowed(PageElements.followed(new))
        if let now = new.first(where: { $0.id == chosen?.element.id }), now.text?.around != chosen?.element.text?.around { chosen?.element = now }
        // Lines that were only held, and are where they were, are the page's text still.
        if before == nil, let loose, loose.page == page, new == loose.elements { return underlay.refresh() }
        if new != stored(on: page) { write(new, on: page) }
        if new != old { registerWayBack(to: old, from: new, on: page) }
        underlay.refresh()
    }

    /// The store is what the history holds on to: it is there for as long as the app is, and
    /// this view, which the history does not keep, may be gone when the step is taken back.
    private func registerWayBack(to old: [PageElement], from new: [PageElement], on page: UUID) {
        history()?.registerUndo(withTarget: store) { [weak self] _ in self?.goBack(to: old, from: new, on: page) }
    }

    /// Only what the step changed, from `new` to `old`: what came to the page in another place
    /// since then stays.
    private func goBack(to old: [PageElement], from new: [PageElement], on page: UUID) {
        // Text that went on over a page's end goes back whole, also where that page is not in sight.
        let isThere = store.notebook(notebookID)?.livePages.contains { $0.id == page } ?? false
        guard layout.frame(of: page) != nil || isThere && TextStream.text(in: old) != TextStream.text(in: new) else { return }
        flush()
        loose = nil
        if doing != .chosen { forget() }
        let now = elements(on: page)
        // A strip is as open as it was a moment ago: showing what is under it is no step.
        let back = PageElements.opened(PageElements.changed(now, from: new, to: old), as: now)
        write(back, on: page)
        registerWayBack(to: now, from: back, on: page)
        underlay.refresh()
        follow(layout, offset: offset, zoom: zoom)
        tell()
    }

    // MARK: From the screen to the page and back

    func point(_ point: CGPoint, on page: UUID) -> CGPoint {
        let origin = layout.origin(of: page) ?? .zero
        return CGPoint(x: (point.x + offset.x) / zoom - origin.x, y: (point.y + offset.y) / zoom - origin.y)
    }

    func onScreen(_ point: CGPoint, of page: UUID) -> CGPoint {
        let origin = layout.origin(of: page) ?? .zero
        return CGPoint(x: (point.x + origin.x) * zoom - offset.x, y: (point.y + origin.y) * zoom - offset.y)
    }

    private func onScreen(_ box: CGRect, of page: UUID) -> CGRect {
        CGRect(origin: onScreen(box.origin, of: page), size: CGSize(width: box.width * zoom, height: box.height * zoom))
    }

    /// The place on a page under `point`; nil on the desk.
    func spot(_ point: CGPoint) -> Spot? {
        let at = CGPoint(x: (point.x + offset.x) / zoom, y: (point.y + offset.y) / zoom)
        guard let slot = layout.slots.first(where: { $0.frame.contains(at) }) else { return nil }
        return Spot(page: slot.id, at: CGPoint(x: at.x - slot.origin.x, y: at.y - slot.origin.y))
    }

    /// Where a thing lands that was not put by hand: the middle of what the student sees.
    func landing() -> Spot? {
        if let aim { return aim }
        let inset = canvas.contentInset
        let seen = CGPoint(x: bounds.midX, y: (inset.top + bounds.height - inset.bottom) / 2)
        guard zoom > 0, let page = layout.nearestPage(to: (seen.y + offset.y) / zoom), let frame = layout.frame(of: page) else { return nil }
        let at = point(seen, on: page)
        if layout.isBoard { return Spot(page: page, at: at) }
        return Spot(page: page, at: CGPoint(x: min(max(0, at.x), frame.width), y: min(max(0, at.y), frame.height)))
    }

    /// Around `centre`, or a step aside from each thing that is there already.
    func free(_ centre: CGPoint, among elements: [PageElement]) -> CGPoint {
        var centre = centre
        while elements.contains(where: { abs($0.frame.midX - centre.x) < 1 && abs($0.frame.midY - centre.y) < 1 }) {
            (centre.x, centre.y) = (centre.x + Self.aside, centre.y + Self.aside)
        }
        return centre
    }

    static let aside: CGFloat = 24

    // MARK: Chosen

    func choose(_ element: PageElement, on page: UUID) {
        let held = loose
        letGo()
        if let held, held.id == element.id {
            loose = held
            underlay.refresh()
        }
        chosen = Chosen(page: page, element: element)
        chosenAt = ProcessInfo.processInfo.systemUptime
        // The corners and the sides of its box size it, with every tool; its points when asked for.
        pointing = false
        arrange()
        tell()
        UIAccessibility.post(notification: .layoutChanged, argument: bar)
    }

    /// Nothing is chosen any more; what was typed or cropped stays.
    func letGo() {
        finish()
        guard let id = chosen?.element.id else { return }
        chosen = nil
        tighten([id])
        arrange()
        tell()
    }

    // MARK: Lines of the page's own text in a loop

    /// Takes the lines of the page's own text that `loop` goes through out of it, as a text of their
    /// own to move, copy or delete. The file keeps them where they are until something is done.
    func loosen(_ loop: [CGPoint], on page: UUID) -> UUID? {
        guard let own = ownText(on: page), !own.isHidden, let text = own.text, let size = self.page(page)?.size,
              let taken = TextStream.taking(from: text, width: own.frame.width, where: { row in
                  let row = row.offsetBy(dx: own.frame.minX, dy: own.frame.minY)
                  let middle = [CGPoint(x: row.minX, y: row.midY), CGPoint(x: row.maxX, y: row.midY)]
                  return Track.dense(middle, spacing: 6).contains { Track.contains($0, in: loop) }
              }) else { return nil }
        let all = elements(on: page)
        var lines = taken.lines, rest = own
        (lines.flow, lines.around) = (nil, nil)
        let height = TextLayout(lines, width: own.frame.width).height
        var box = PageElement(frame: CGRect(x: own.frame.minX, y: own.frame.minY + taken.top, width: own.frame.width, height: height), kind: .text(lines))
        // A line to the left among lines to the right stays where it is only in the whole width.
        if lines.lines.values.allSatisfy({ $0.rightToLeft == nil && $0.alignment == nil }) { box = trimmed(box) }
        rest.kind = .text(taken.rest)
        let without = Self.isBlank(taken.rest.string) ? TextStream.put(nil, in: all) : TextStream.put(laid(rest, among: all, on: size), in: all)
        loose = (page, box.id, PageElements.flowed(PageElements.adding([box], to: without)))
        underlay.refresh()
        return box.id
    }

    /// Lines that were taken out of the page's text and not touched are in it again.
    func tighten(_ ids: Set<UUID>) {
        guard let loose, ids.contains(loose.id) else { return }
        self.loose = nil
        underlay.refresh()
    }

    /// Ends the typing or the crop. The page has it from here.
    func finish() {
        if drag != nil { drop(keeps: false) }
        if typing != nil { endTyping() }
        if crop != nil { endCrop() }
    }

    /// What was chosen is no longer there.
    private func forget() {
        let page = outOfPage?.page
        if let typing { close(typing) }
        if drag != nil {
            showGuides(ElementGeometry.Guides(), on: nil)
            showHolds(nil)
            onSnap(nil, .zero)
        }
        (chosen, drag, typing, crop, outOfPage, hiddenIDs, held) = (nil, nil, nil, nil, nil, [], nil)
        putDown()
        putInkBack()
        if page != nil { underlay.refresh() }
        arrange()
        tell()
    }

    func modeChanged() {
        onlyOne = false
        letGo()
        gate()
        if mode != .text { asksBox = false } else if !asksBox { startOnPage() }
        onMode()
    }

    /// The pencil writes again, or no longer does.
    var onMode: () -> Void = {}

    /// With the objects or the text in hand the pencil chooses, moves and types, and nothing writes; nor
    /// does it with a tool that leaves no ink. PencilKit writes only what the app does not (`appWrites`),
    /// and what it chooses ink with is off while nothing writes.
    func gate() {
        let writes = !isLent && mode == .ink && toolWrites
        canvas.drawingGestureRecognizer.isEnabled = writes && !appWrites()
        quiet.forEach { $0.isEnabled = true }
        quiet = writes ? [] : canvas.ownGestures
        quiet.forEach { $0.isEnabled = false }
    }

    private var quiet: [UIGestureRecognizer] = []

    /// The app writes the pen's strokes itself.
    var appWrites: () -> Bool = { false }

    /// What a pencil that comes down with a tool that writes is for.
    enum PencilUse { case ink, tape, handle, nothing }

    func pencilUse(at point: CGPoint) -> PencilUse {
        guard !isLent, mode == .ink, toolWrites else { return .nothing }
        if windowIsOpen() { return .ink }
        return covers(at: point) ? .tape : pencilMayHold(at: point) ? .handle : .ink
    }

    /// The next tap on the page puts a box for a text there.
    func askForText() {
        letGo()
        asksBox = true
        guard mode != .text else { return }
        objects?.mode = .text
        onlyOne = true
    }

    private func backToThePen() {
        if onlyOne { objects?.mode = .ink }
    }

    /// Tells the screen around the canvas. Only what changed: each of these draws a bar again.
    private func tell() {
        guard let objects else { return }
        if objects.doing != doing { objects.doing = doing }
        if objects.chosen != chosen?.element { objects.chosen = chosen?.element }
        if objects.pointing != pointing { objects.pointing = pointing }
        if let caret = typing?.view.caret, objects.caret != caret { objects.caret = caret }
        let cell = typing.flatMap { typing in typing.cell.map { PageObjects.Cell(place: $0, text: typing.view.body) } }
        if objects.cell != cell { objects.cell = cell }
        var (rises, sinks) = (false, false)
        if let chosen, doing == .chosen {
            let all = elements(on: chosen.page)
            rises = PageElements.ordered(chosen.element.id, up: true, far: false, in: all) != nil
            sinks = PageElements.moved(chosen.element.id, up: false, in: all) != nil || leavesInk(chosen)
        }
        if objects.rises != rises { objects.rises = rises }
        if objects.sinks != sinks { objects.sinks = sinks }
    }

    func perform(_ action: ElementAction) {
        guard let chosen else { return }
        let id = chosen.element.id, all = elements(on: chosen.page)
        switch action {
        case .edit, .write: type()
        case .crop: startCrop()
        case .style where chosen.element.pictureFile != nil: objects?.media = .look
        case .points, .box:
            pointing = action == .points
            arrange()
            tell()
        case .style: onStyle(chosen.element)
        case .more, .fit, .mirror, .flip, .front, .back, .replace, .open, .relink, .sticker, .toInk: performMedia(action, on: chosen)
        case .whole:
            guard let whole = crop?.whole.frame else { return }
            crop?.part = whole
            arrange()
        case .done: if crop != nil { finish() } else { letGo() }
        case .copy: copy(chosen.element)
        case .cut: if copy(chosen.element) { perform(.delete) }
        case .delete:
            letGo()
            set(all.filter { $0.id != id }, on: chosen.page)
        case .duplicate:
            let new = PageElement(frame: chosen.element.frame, kind: chosen.element.kind, angle: chosen.element.angle)
            put([ElementGeometry.moved(new, by: CGPoint(x: Self.aside, y: Self.aside), page: size(of: chosen.page), reach: 0).element], on: chosen.page)
        case .forwards, .backwards:
            guard let piled = PageElements.ordered(id, up: action == .forwards, far: false, in: all) else { return }
            set(piled, on: chosen.page)
            refreshChosen()
        case .lock, .unlock:
            self.chosen?.element.locked = action == .lock
            keepChosen()
        }
    }

    /// The chosen element as it is shown now becomes what the page has.
    func keepChosen() {
        guard let chosen else { return }
        set(elements(on: chosen.page).map { $0.id == chosen.element.id ? chosen.element : $0 }, on: chosen.page)
        refreshChosen()
    }

    /// The chosen figure looks as its tool now does. Choices that follow one another closely, as
    /// those of a slider do, are taken back together.
    func restyle(_ element: PageElement) {
        guard chosen?.element.id == element.id, doing == .chosen, drag == nil else { return }
        chosen?.element = element
        let now = ProcessInfo.processInfo.systemUptime
        defer { restyled = (element.id, now) }
        guard let page = chosen?.page, let last = restyled, last.id == element.id, now - last.at < 0.6 else { return keepChosen() }
        write(PageElements.followed(elements(on: page).map { $0.id == element.id ? element : $0 }), on: page)
        underlay.refresh()
        refreshChosen()
    }

    func refreshChosen() {
        follow(layout, offset: offset, zoom: zoom)
        tell()
    }

    /// New elements over all that lies on the page, and the last of them chosen.
    func put(_ new: [PageElement], on page: UUID, choosing: Bool = true) {
        letGo()
        let all = PageElements.adding(new, to: elements(on: page))
        guard !new.isEmpty, let last = all.last else { return }
        set(all, on: page)
        // What arrives while the pencil writes does not take the student's hand from it.
        if choosing, !penDown { choose(last, on: page) }
    }

    // MARK: A new text, a note, pictures

    /// A text at `spot`: empty and waiting for the first letter, or one that was copied.
    /// `box`: the place that was drawn for it.
    func addText(at spot: Spot, _ string: String = "", dressed: TextBody? = nil, in box: CGRect? = nil) {
        let style = TextStyle(settings)
        var body = TextBody(string: string, size: style.size, colour: style.colour)
        body.font = style.font
        if let dressed {
            body.take(dressed.runs)
            body.lines = dressed.lines
        }
        let line = UIFont.systemFont(ofSize: body.size).lineHeight.rounded(.up)
        let page = size(of: spot.page)
        var element = PageElement(frame: ElementGeometry.textBox(from: spot.at, rightToLeft: body.rightToLeft, lineHeight: line, page: page), kind: .text(body))
        guard !string.isEmpty else {
            letGo()
            if let box { element.frame = CGRect(x: box.minX, y: box.minY, width: box.width, height: line) }
            chosen = Chosen(page: spot.page, element: element)
            return type(from: spot.at, drawn: box != nil)
        }
        element.frame.size.height = TextLayout(body, width: element.frame.width).height
        element = trimmed(element)
        element.frame = ElementGeometry.onPage(element.frame, page: page)
        put([element], on: spot.page)
    }

    /// A note where the student looks, ready to be typed in; the pencil writes on it as well.
    func addNote(_ colour: TextBody.Note, _ pattern: TextBody.Ground.Pattern? = nil) {
        guard let spot = landing() else { return }
        letGo()
        let side = min(TextBody.noteSide, size(of: spot.page).width)
        let centre = free(spot.at, among: elements(on: spot.page))
        let frame = ElementGeometry.onPage(CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side), page: size(of: spot.page))
        var text = TextBody(string: "", size: TextStyle(settings).size, note: colour)
        if let pattern { text.ground = TextBody.Ground(pattern: pattern) }
        put([PageElement(frame: frame, kind: .text(text))], on: spot.page)
        type()
    }

    /// A formula in a text of its own, where the student looks.
    func addFormula(_ latex: String) {
        let text = ElementTextView.formula(latex)
        addText(text.string, dressed: text)
    }

    /// Text that was copied, where the student looks.
    func addText(_ string: String, dressed: TextBody? = nil) {
        guard let spot = landing() else { return }
        addText(at: Spot(page: spot.page, at: free(spot.at, among: elements(on: spot.page))), string, dressed: dressed)
    }

    /// Pictures around `spot`, one a step aside from the other, as one step to take back. One
    /// whose file could not be written is not added.
    func add(_ pictures: [PictureFile], at spot: Spot? = nil) {
        guard let spot = spot.flatMap({ layout.frame(of: $0.page) == nil ? nil : $0 }) ?? landing() else { return }
        var new: [PageElement] = [], centre = spot.at
        for picture in pictures {
            guard let file = try? store.addPicture(picture, notebook: notebookID) else {
                // Said here, where the student is, and not when they are back among the notebooks.
                objects?.trouble = store.lastError
                store.lastError = nil
                break
            }
            centre = free(centre, among: elements(on: spot.page))
            new.append(PageElement(frame: PageElement.landing(pictureOf: picture.size, centre: centre, page: size(of: spot.page)), kind: .picture(PictureBody(file: file, look: .ofNew(settings)))))
            // A step aside from the last, also where the page's edge moved that one.
            (centre.x, centre.y) = (centre.x + Self.aside, centre.y + Self.aside)
        }
        put(new, on: spot.page)
    }

    // MARK: Touches

    /// Taps, for the tests too: `point` is in this view.
    func tap(at point: CGPoint) {
        if typing?.flows == true {
            // On the same page the caret goes where the finger is, and the keyboard stays.
            if let spot = spot(point), spot.page == chosen?.page, element(at: spot) == nil { return reach(spot.at) }
            letGo()
        }
        if let typing, let chosen {
            // Beside the letters but on the note or the figure: the student goes on typing.
            let at = self.point(point, on: chosen.page)
            if typing.cell != nil, ElementGeometry.element(at: at, in: [chosen.element]) != nil { return go(to: cell(at: point), at: point) }
            guard chosen.element.hasGround, ElementGeometry.element(at: at, in: [chosen.element]) != nil else { return letGo() }
            typing.view.selectedRange = NSRange(location: typing.view.textStorage.length, length: 0)
            return
        }
        if crop != nil { return finish() }
        guard let spot = spot(point) else { return letGo() }
        if toggleTape(at: spot) || isHand || addJoined(at: spot) { return }
        let hit = element(at: spot)
        if let touched = hit ?? ownText(at: spot), tick(touched, at: spot) || follow(touched, at: spot) { return }
        if mode == .text {
            let box = asksBox || layout.isBoard
            asksBox = false
            guard let hit, hit.letters != nil, !hit.locked else { return box ? addText(at: spot) : typeOnPage(spot.page, at: spot.at) }
            choose(hit, on: spot.page)
            return type(at: point)
        }
        guard let hit else { return letGo() }
        if chosen?.element.id == hit.id {
            if hit.takesLetters, !hit.locked { type(at: point) }
        } else {
            choose(hit, on: spot.page)
        }
    }

    /// On a board, a tap on the handle at a chosen thing's side puts one like it beside it, and a
    /// line that joins the two. The new one is then the chosen one, and the next tap goes on from it.
    func addJoined(at spot: Spot) -> Bool {
        guard size(of: spot.page).isEndless, typing == nil, crop == nil, let chosen, chosen.page == spot.page,
              !chosen.element.locked, chosen.element.canBeHeld else { return false }
        let centre = ElementGeometry.centre(of: chosen.element.frame)
        let reach = Thing.handleReach / 2 / zoom
        guard let held = PageElements.hold(at: spot.at, in: [chosen.element], reach: reach) else { return false }
        let far = hypot(held.at.x - spot.at.x, held.at.y - spot.at.y)
        // In the middle of a small thing its letters are meant, and no handle.
        guard far <= reach, far < hypot(centre.x - spot.at.x, centre.y - spot.at.y) else { return false }
        var style = ToolStyle()
        style.figure = .connector
        var line = PageDrawing.body(style)
        if let shape = chosen.element.shape { (line.colour, line.width) = (shape.colour, shape.width) }
        let new = PageElements.joined(chosen.element, by: held.hold, line: line, page: size(of: spot.page))
        put(new, on: spot.page)
        return !new.isEmpty
    }

    /// Chooses what lies at `point`; false when nothing does.
    func chooses(at point: CGPoint) -> Bool {
        guard !isHand, mode == .ink, let spot = spot(point), let hit = element(at: spot) else { return false }
        choose(hit, on: spot.page)
        return true
    }

    /// The text typed straight on the page is no thing on it: it is not chosen, moved or sized.
    func element(at spot: Spot) -> PageElement? {
        let own = ownText(on: spot.page)?.id
        return ElementGeometry.element(at: spot.at, in: elements(on: spot.page).filter { $0.id != own }, slack: Thing.handle / 2 / zoom)
    }

    /// The text typed straight on `page`. A board has none.
    private func ownText(on page: UUID) -> PageElement? { layout.isBoard ? nil : TextStream.text(in: elements(on: page)) }

    private func ownText(at spot: Spot) -> PageElement? { ownText(on: spot.page).flatMap { $0.frame.contains(spot.at) ? $0 : nil } }

    /// The box of a list's line under the finger is ticked, or its tick taken off.
    private func tick(_ element: PageElement, at spot: Spot) -> Bool {
        guard element.text?.block == nil, var text = element.letters, let lines = element.laidLetters() else { return false }
        let own = ElementGeometry.local(spot.at, in: element)
        let at = CGPoint(x: own.x - lines.at.x, y: own.y - lines.at.y)
        guard let box = lines.layout.check(at: at, reach: Space.s2 / zoom),
              let edit = TextList.tick(text.string, at: box) else { return false }
        text.string = (text.string as NSString).replacingCharacters(in: edit.range, with: edit.text)
        var ticked = element
        ticked.letters = text
        set(elements(on: spot.page).map { $0.id == ticked.id ? ticked : $0 }, on: spot.page)
        if chosen?.element.id == ticked.id { refreshChosen() }
        return true
    }

    /// While the pen is in hand a finger on letters that lead somewhere goes there; with the text
    /// or the objects in hand the text itself is what is touched.
    private func follow(_ element: PageElement, at spot: Spot) -> Bool {
        guard mode == .ink, let text = element.letters, text.looks.contains(where: { $0.look.link != nil }), let lines = element.laidLetters() else { return false }
        let own = ElementGeometry.local(spot.at, in: element)
        guard let letter = lines.layout.letter(at: CGPoint(x: own.x - lines.at.x, y: own.y - lines.at.y)), let link = text.link(at: letter) else { return false }
        letGo()
        open(link)
        return true
    }

    /// Where letters or a picture lead: a notebook here, or a place out of the app.
    func open(_ link: URL) {
        guard let place = NotebookLink(link), let objects else { return openLink(link) }
        letGo() // what was typed is kept before its page is left
        objects.goTo(place)
    }

    /// What a finger at `point` of this view holds of the chosen element. The reach of a handle
    /// is a finger's, at every zoom.
    private func grip(at point: CGPoint, reach: CGFloat = Thing.handleReach / 2) -> ElementGeometry.Grip? {
        guard let chosen, typing == nil, !chosen.element.locked else { return nil }
        let at = self.point(point, on: chosen.page)
        let grips = crop == nil ? handles(of: chosen.element) : ElementGeometry.corners + ElementGeometry.sides
        return ElementGeometry.grip(at: ElementGeometry.local(at, in: crop?.whole ?? chosen.element), of: crop?.part ?? chosen.element.frame,
                                    among: grips, reach: reach / zoom, stem: Thing.turnStem / zoom)
    }

    /// The handles of the chosen element: of its box, or one for each of its points.
    private func handles(of element: PageElement) -> [ElementGeometry.Grip] {
        pointing ? element.pointGrips ?? ElementGeometry.grips(of: element) : ElementGeometry.grips(of: element)
    }

    /// Whether a touch at `point` of this view would move or size the chosen element.
    func holdsChosen(at point: CGPoint) -> Bool { grip(at: point) != nil }

    /// Whether it would move it: a handle is for sizing alone.
    func holdsBody(at point: CGPoint) -> Bool { grip(at: point) == .body }

    /// A finger came down at `point`: whether it holds the chosen element. The pencil also
    /// `draws` a box for a new text, with the text in hand; a finger there scrolls the page.
    func take(at point: CGPoint, draws: Bool = false) -> Bool {
        held = grip(at: point).map { ($0, point) }
        boxing = nil
        if held == nil, draws, mode == .text, typing?.flows ?? true, let spot = spot(point) {
            boxing = (spot, .zero)
            return true
        }
        rule = held?.grip == .body ? chosen?.element.text?.table.flatMap { table in
            TableLayout(table).rule(at: inBox(point), reach: Space.s3 / zoom)
        } : nil
        return held != nil
    }

    /// The finger that holds the element is at `point`. The element is under it at every moment:
    /// where it is, and not on its way there.
    /// `pair`: where both fingers are, while two hold it.
    func drag(to point: CGPoint, pair: (CGPoint, CGPoint)? = nil) {
        if let from = boxing?.from {
            let at = self.point(point, on: from.page), page = layout.isBoard ? .infinite : CGRect(origin: .zero, size: size(of: from.page))
            let box = CGRect(x: min(from.at.x, at.x), y: min(from.at.y, at.y), width: abs(at.x - from.at.x), height: abs(at.y - from.at.y)).intersection(page)
            boxing?.box = box.isNull ? .zero : box
            return showGuides(.init(), on: from.page, box: box)
        }
        guard var chosen, let held else { return }
        if drag == nil {
            // It would go without the ink that is out, and the ink it took would be put back a second time. It waits for all of it.
            guard !inkIsOut() else { return }
            drag = Drag(grip: held.grip, start: self.point(held.at, on: chosen.page), element: chosen.element, part: crop?.part ?? .zero)
            lift()
            if crop == nil, rule == nil { takeInk(held.grip) }
        }
        let two = pair.map { (self.point($0, on: chosen.page), self.point($1, on: chosen.page)) }
        if let now = drag, (now.pair == nil) != (two == nil) {
            // A finger came or left: from here it goes on from how it is now.
            drag = Drag(grip: .body, start: self.point(point, on: chosen.page), element: chosen.element, part: now.part, pair: two, before: now.before ?? now.element)
        }
        guard let drag else { return }
        let at = self.point(point, on: chosen.page), page = size(of: chosen.page)
        let by = CGPoint(x: at.x - drag.start.x, y: at.y - drag.start.y)
        var lines = ElementGeometry.Guides()
        if let crop {
            let own = ElementGeometry.turned(by, by: -crop.whole.angle), whole = crop.whole.frame
            if case .edge(let x, let y) = drag.grip {
                self.crop?.part = ElementGeometry.part(drag.part, edge: x, y, by: own, in: whole)
            } else {
                self.crop?.part.origin = CGPoint(x: min(max(whole.minX, drag.part.minX + own.x), whole.maxX - drag.part.width),
                                                 y: min(max(whole.minY, drag.part.minY + own.y), whole.maxY - drag.part.height))
            }
        } else {
            switch drag.grip {
            case .body where rule != nil: chosen.element = ruled(drag.element, by: ElementGeometry.turned(by, by: -drag.element.angle), rule: rule!)
            case .body where two != nil:
                guard let two, let from = drag.pair else { return }
                chosen.element = ElementGeometry.moved(drag.element.lettingGo.pinched(from: from, to: two), by: .zero, page: page, reach: 0).element
            case .point(let corner, _, _): chosen.element = drag.element.moving(corner, by: by)
            case .body:
                let others = elements(on: chosen.page).filter { $0.id != chosen.element.id && $0.canBeHeld }.map(ElementGeometry.bounds)
                (chosen.element, lines) = ElementGeometry.moved(drag.element, by: by, page: page, reach: Space.s2 / zoom, others: others,
                                                                ruling: self.page(chosen.page)?.ruling ?? ([], []))
                chosen.element = chosen.element.lettingGo // a line taken by its middle leaves what it held
                onSnap(lines == ElementGeometry.Guides() ? nil : lines, point)
            case .end(let first, _, _): chosen.element = self.drag(first, end: at, of: drag.element, on: chosen.page, at: point)
            case .turn:
                chosen.element = ElementGeometry.turned(drag.element, from: drag.start, to: at)
                let straight = chosen.element.angle != drag.element.angle && chosen.element.angle.truncatingRemainder(dividingBy: 45) == 0
                onSnap(straight ? AnyHashable(chosen.element.angle) : nil, point)
            case .edge(let x, let y):
                let isFigure = drag.element.shape != nil
                chosen.element = ElementGeometry.sized(drag.element, edge: x, y, by: by, proportional: drag.element.text == nil && !isFigure && x != 0 && y != 0)
                if isFigure, x != 0, y != 0 {
                    // A corner goes both ways; nearly as high as it is wide, the figure is exactly so.
                    let size = chosen.element.frame.size, side = max(size.width, size.height), isEven = abs(size.width - size.height) < Space.s2 / zoom
                    if isEven { chosen.element = ElementGeometry.resized(chosen.element, to: CGSize(width: side, height: side), holding: -x, -y) }
                    onSnap(isEven ? "even" : nil, point)
                }
                if var text = drag.element.text {
                    var size = chosen.element.frame.size
                    if var table = text.table {
                        table.fit(size.width)
                        text.set(.table(table))
                        chosen.element.kind = .text(text)
                        size.width = table.width
                    }
                    size.height = text.height(in: size.width, now: size.height)
                    chosen.element = ElementGeometry.resized(chosen.element, to: size, holding: -x, text.isFree ? -y : -1)
                } else if let lines = chosen.element.laidLetters() {
                    let frame = chosen.element.frame, height = chosen.element.height(ofLines: lines.layout.height, least: frame.height)
                    chosen.element = ElementGeometry.resized(chosen.element, to: CGSize(width: frame.width, height: height), holding: -x, -y)
                }
            }
            self.chosen = chosen
        }
        arrange()
        showGuides(lines, on: chosen.page)
    }

    /// A step back is made on the whole of the ink: a thing that is in the hand with some of it is let go of first. Not when
    /// the eraser has its own step taken back: PencilKit does nothing for that once the drawing is set.
    @objc private func willStep(_ note: Notification) {
        guard let steps = history(), note.object as AnyObject? === steps, (steps as? InkSteps)?.isSwapping != true else { return }
        gatherInk()
    }

    /// The finger lifted, or (`keeps` false) something took the touch from it.
    func drop(keeps: Bool = true) {
        (held, rule) = (nil, nil)
        if let boxing {
            self.boxing = nil
            showGuides(.init(), on: nil)
            // Less than a letter and its margins across was a tap that slid.
            if keeps { boxing.box.width < ElementGeometry.least ? tap(at: onScreen(boxing.from.at, of: boxing.from.page)) : addText(at: boxing.from, in: boxing.box) }
            return
        }
        guard let drag else { return }
        self.drag = nil
        showGuides(ElementGeometry.Guides(), on: nil)
        showHolds(nil)
        onSnap(nil, .zero)
        if crop != nil {
            if !keeps { crop?.part = drag.part }
            return arrange()
        }
        if !keeps { chosen?.element = drag.before ?? drag.element }
        if !landInk() {
            // A line of a table that moved, or a table made wider: its ink goes with the cells. Not when nothing is kept: the
            // ink was not taken along, and what is dropped is no longer where the finger found it.
            let now = chosen
            if keeps, let now, withCells(drag.element, to: now.element, on: now.page, and: { [self] in keepChosen() }) {} else { keepChosen() }
        }
        settleDown()
    }

    @objc private func tapped() { tap(at: tap.location(in: self)) }

    @objc private func panned() {
        switch pan.state {
        case .began, .changed:
            let pair = pan.numberOfTouches == 2 ? (pan.location(ofTouch: 0, in: self), pan.location(ofTouch: 1, in: self)) : nil
            drag(to: pair?.0 ?? pan.location(in: self), pair: pair)
        case .ended: drop()
        default: drop(keeps: false)
        }
    }

    /// Only the text being typed and the bar take a touch; any other goes on to the canvas.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event), hit !== self else { return nil }
        // What lies over the page's own text is touched there, and not the letters under it.
        if let typing, typing.flows, hit.isDescendant(of: typing.view), let spot = spot(point), element(at: spot) != nil { return nil }
        return hit
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard !windowIsOpen(), !(touch.view is TableGrip) else { return false }
        let point = touch.location(in: self)
        if touch.type == .pencil {
            // It writes, whatever lies under it; but where a strip covers the page its tap opens it.
            opensTape = gesture === tap && covers(at: point)
            pencilHolds = gesture === pan && mode == .ink && toolWrites && pencilMayHold(at: point) && take(at: point)
            if mode == .ink, toolWrites { return opensTape || pencilHolds }
        } else if isPalm(touch) {
            return false
        }
        if toolTakes(touch) { return false }
        guard gesture === pan else { return wantsTap(at: point) }
        if let first = holding, first !== touch, [.began, .moved, .stationary].contains(first.phase) {
            if pan.numberOfTouches < 2, crop == nil, held?.grip == .body, isNear(point) { return true }
            stopPan() // these two scroll and zoom the page
            return false
        }
        guard drag == nil else { return false }
        holding = touch
        return take(at: point, draws: touch.type == .pencil && !pencilWrites)
    }

    /// The finger that came down first, while it is there.
    private weak var holding: UITouch?

    /// Whether a second finger at `point` means the thing the first one holds.
    private func isNear(_ point: CGPoint) -> Bool {
        guard let chosen else { return false }
        return onScreen(ElementGeometry.bounds(of: chosen.element), of: chosen.page).insetBy(dx: -Self.nearby, dy: -Self.nearby).contains(point)
    }

    private static let nearby: CGFloat = 120

    /// Takes the touch from the finger.
    private func stopPan() {
        pan.isEnabled = false
        pan.isEnabled = true
    }

    /// Where a finger writes, a tap in the pen's mode is a dot, unless something is chosen.
    func wantsTap(at point: CGPoint) -> Bool {
        if mode != .ink || doing != .nothing || spot(point).flatMap(tape) != nil { return true }
        guard !isHand, canvas.drawingPolicy != .anyInput, let spot = spot(point) else { return false }
        return (element(at: spot) ?? ownText(at: spot)) != nil
    }

    /// A pencil that writes takes hold of a handle only, never of the thing itself. Just after a
    /// figure was made it holds what it touches and no more: who writes on fast beside it writes.
    /// An end of a line is held a moment later, since the next stroke often starts at it.
    func pencilMayHold(at point: CGPoint) -> Bool {
        let isNew = ProcessInfo.processInfo.systemUptime - chosenAt < Self.settled
        return switch grip(at: point, reach: isNew ? Thing.handle : Thing.handleReach / 2) {
        case nil, .body: false
        case .end: !isNew
        default: true
        }
    }

    /// How long a thing is new: the next stroke may be meant for the page beside it.
    static let settled: TimeInterval = 0.8

    /// A hand that rests on the page while its pencil writes, or has just written, chooses and
    /// moves nothing.
    /// ponytail: the radius is read off a finger's and a palm's usual size; set it from a real iPad.
    func isPalm(_ touch: UITouch) -> Bool { rests(touch) || isTaken(touch) }

    func rests(_ touch: UITouch) -> Bool {
        penDown || ProcessInfo.processInfo.systemUptime - penLiftedAt < Self.afterPen || touch.majorRadius > Self.palm
    }

    private static let afterPen: TimeInterval = 0.5
    private static let palm: CGFloat = 55

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool { !penDown }

    /// A finger on the chosen element moves it and does not scroll; where a finger or the pencil
    /// could write, it writes only once it is no tap and no drag of an element.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        if other === canvas.drawingGestureRecognizer { return mode != .ink || canvas.drawingPolicy == .anyInput || opensTape || pencilHolds }
        if canvas.isOwn(other) { return !toolWrites || pencilHolds }
        return gesture === pan && (other === canvas.panGestureRecognizer || other === canvas.pinchGestureRecognizer)
    }

    /// The pencil touched the page with a tool in hand. From here only it matters.
    func penCameDown() {
        penDown = true
        if drag != nil { stopPan() }
        letGo()
    }

    func penLifted() {
        (penDown, penLiftedAt) = (false, ProcessInfo.processInfo.systemUptime)
        if let coverAfterPen { cover(coverAfterPen) }
    }

    // MARK: Typing

    func type(at point: CGPoint? = nil, from: CGPoint? = nil, drawn: Bool = false) {
        guard let chosen, typing == nil, chosen.element.takesLetters, !chosen.element.locked else { return }
        if let graph = chosen.element.text?.graph {
            objects?.sheet = .graph(graph) // it is changed on a screen of its own
            return
        }
        if chosen.element.text?.table != nil { return type(in: point.map(cell) ?? TableBody.Place(row: 0, column: 0), at: point) }
        if loose?.id == chosen.element.id {
            let all = elements(on: chosen.page)
            loose = nil
            set(all, on: chosen.page)
        }
        let drawn = drawn || from == nil && isDrawn(chosen.element, page: size(of: chosen.page))
        let before = elements(on: chosen.page)
        var element = from == nil && !drawn ? roomy(chosen.element, page: size(of: chosen.page)) : chosen.element
        if element.text != nil { element = element.flowing(round: before) }
        if element.letters == nil {
            // The first letters in a figure stand in its middle.
            let style = TextStyle(settings)
            var text = TextBody(string: "", size: style.size, colour: style.colour)
            text.alignment = .middle
            element.letters = text
        }
        guard let text = element.letters else { return }
        let view = ElementTextView(text, width: element.room.width, dark: isDark(chosen.page))
        view.delegate = self
        view.board = pasteboard
        view.onChange = { [weak self] in self?.textChanged() }
        view.overEdge = { [weak self] in self?.goOver($0) }
        self.chosen?.element = element
        let least = element.isNote || element.shape != nil ? element.frame.height : 0
        typing = Typing(view: view, before: before, from: from, least: least, written: before, drawn: drawn)
        textStage.addSubview(view)
        addSubview(textStage)
        fitText()
        if element.hasGround { lift() } else { hide() }
        arrange()
        start(view, at: point)
    }

    /// The keyboard comes up with the caret where the finger was; a formula under it is opened.
    private func start(_ view: ElementTextView, at point: CGPoint?) {
        view.onFormula = { [weak self] in self?.objects?.ask(.formula($0)) }
        view.onLink = { [weak self] in self?.open($0) }
        let at = point.map { convert($0, to: view) }
        if let at { view.selectedTextRange = view.closestPosition(to: at).flatMap { view.textRange(from: $0, to: $0) } }
        view.becomeFirstResponder()
        tell()
        if let at { view.askFormula(at: at) }
    }

    /// Changes how the text being typed looks; the bar over the keyboard calls it.
    func write(_ change: (ElementTextView) -> Void) {
        if let typing { change(typing.view) }
    }

    /// A text whose lines all end in their box is typed in a box with room to go on; one the
    /// student made narrow keeps its width.
    private func roomy(_ element: PageElement, page: CGSize) -> PageElement {
        guard let text = element.text, text.block == nil, text.padding == 0, TextLayout(text, width: element.frame.width).widthOnOneLineEach != nil else { return element }
        return ElementGeometry.roomy(element, page: page)
    }

    /// The box ends where its text does, so that a tap beside the text is beside it.
    private func trimmed(_ element: PageElement) -> PageElement {
        guard let text = element.text, element.angle == 0, let width = letters(of: element) else { return element }
        return ElementGeometry.resized(element, to: CGSize(width: max(ElementGeometry.least, width) + 2 * text.padding, height: element.frame.height),
                                       holding: ElementGeometry.anchor(of: text), -1)
    }

    /// How wide the letters of a text are that lie in a box of their own making; nil when a line
    /// goes on in the next one.
    private func letters(of element: PageElement) -> CGFloat? {
        guard let text = element.text, text.block == nil, text.note == nil else { return nil }
        let layout = TextLayout(text, width: element.room.width)
        return text.ground == nil ? layout.widthOnOneLineEach : layout.widestLine
    }

    /// Whether the student gave the box its width: every other one ends where its letters do, and
    /// breaks a line only where the page has no more room.
    private func isDrawn(_ element: PageElement, page: CGSize) -> Bool {
        guard let text = element.text, text.block == nil, text.note == nil else { return false }
        let own = letters(of: element) == nil ? ElementGeometry.roomy(element, page: page).frame.width : trimmed(element).frame.width
        return abs(element.frame.width - own) > 1
    }

    private func textChanged() {
        guard let typing, var element = chosen?.element, let page = chosen?.page, let old = element.letters else { return }
        let new = typing.view.body
        if typing.flows { return flow(new) }
        guard typing.cell == nil else {
            fill(new)
            return changed(new)
        }
        if element.shape != nil {
            // Its letters stand in its middle, wherever they start.
        } else if new.padding != old.padding {
            // The box grows around the letters, or closes in on them: they stay where they are.
            let by = old.padding - new.padding
            element.frame = element.frame.insetBy(dx: by, dy: by)
            element.kind = .text(new)
            if new.padding == 0, !typing.drawn { element = roomy(element, page: size(of: page)) }
            chosen?.element = element
            if new.padding > 0 { lift() } else { hide() }
        } else if new.padding == 0, !typing.drawn, ElementGeometry.anchor(of: new) != ElementGeometry.anchor(of: old) {
            if let from = typing.from, new.alignment == nil, old.alignment == nil {
                // The first letter says which side: the text goes on from the tap to the other one.
                element.frame = ElementGeometry.textBox(from: from, rightToLeft: new.rightToLeft, lineHeight: element.frame.height, page: size(of: page))
                element.kind = .text(new)
            } else {
                // The letters stay where they are, and the room for more is on their other side.
                element = trimmed(element)
                element.kind = .text(new)
                element = roomy(element, page: size(of: page))
            }
        }
        element.letters = new
        chosen?.element = element
        fitText()
        changed(new)
    }

    /// The letters are written in a moment, and shown at once.
    private func changed(_ text: TextBody) {
        if text.block == nil { TextStyle(text).keep(settings) }
        if saving == nil {
            saving = Task { [weak self] in
                try? await Task.sleep(for: Self.pause)
                guard !Task.isCancelled else { return }
                self?.flush()
            }
        }
        arrange()
        tell()
        showCaret()
    }

    // MARK: Typing in a table

    private func type(in cell: TableBody.Place, at point: CGPoint? = nil) {
        guard let chosen, typing == nil, let table = chosen.element.text?.table, table.has(cell) else { return }
        let before = elements(on: chosen.page), box = TableLayout(table).inside(cell)
        let view = ElementTextView(table[cell], width: box.width, dark: isDark(chosen.page))
        view.delegate = self
        view.board = pasteboard
        view.onChange = { [weak self] in self?.textChanged() }
        view.leave = { [weak self] in self?.go(by: $0) }
        view.bounds.size = box.size
        typing = Typing(view: view, before: before, from: nil, least: 0, written: before, cell: cell)
        textStage.addSubview(view)
        addSubview(textStage)
        lift()
        arrange()
        start(view, at: point)
        showCaret()
    }

    /// The cell has `new`, and the table is as high as that makes it.
    private func fill(_ new: TextBody) {
        guard let typing, let cell = typing.cell, var element = chosen?.element, var text = element.text, var table = text.table else { return }
        table[cell] = new
        text.set(.table(table))
        element.kind = .text(text)
        let layout = TableLayout(table)
        chosen?.element = ElementGeometry.resized(element, to: layout.size, holding: 0, -1)
        typing.view.bounds.size = layout.inside(cell).size
    }

    /// The cell is done, as a step to take back, and the typing goes on in another one.
    /// `changing`: what else the table becomes on the way.
    func go(to cell: TableBody.Place, at point: CGPoint? = nil, changing change: ((inout TableBody) -> Void)? = nil) {
        guard let typing, var element = chosen?.element, let page = chosen?.page else { return }
        saving?.cancel()
        saving = nil
        element = linked(element, typing)
        var places: [TableBody.Place: TableBody.Place]?
        if let change, var text = element.text, var table = text.table {
            places = table.places(after: change)
            change(&table)
            text.set(.table(table))
            element.kind = .text(text)
            element = ElementGeometry.resized(element, to: TableLayout(table).size, holding: table.rightToLeft ? 1 : -1, -1)
        }
        chosen?.element = element
        let new = typed(typing, element)
        typing.view.delegate = nil
        typing.view.onChange = {}
        self.typing = nil
        keep(new, of: typing, places, on: page)
        // The next cell takes the keyboard before this one gives it up, so it stays where it is.
        type(in: cell, at: point)
        typing.view.removeFromSuperview()
    }

    /// What was typed is the page's, as one step to take back. The rows of a table may be higher
    /// by it, or lie elsewhere: what was written in them goes along.
    private func keep(_ new: [PageElement], of typing: Typing, _ places: [TableBody.Place: TableBody.Place]? = nil, on page: UUID) {
        let id = chosen?.element.id
        if typing.cell != nil, let old = typing.before.first(where: { $0.id == id }), let now = new.first(where: { $0.id == id }),
           withCells(old, to: now, places, on: page, and: { [self] in set(new, on: page, from: typing.before) }) { return }
        set(new, on: page, from: typing.before)
    }

    /// The cell that is typed in.
    var typedCell: TableBody.Place? { typing?.cell }

    /// Tab, and Shift-Tab: past the last cell there is a new row.
    private func go(by step: Int) {
        guard let cell = typing?.cell, let table = chosen?.element.text?.table else { return }
        if let next = table.step(from: cell, by: step) { return go(to: next) }
        guard step > 0, table.allows(.rowBelow, at: cell) else { return }
        go(to: TableBody.Place(row: cell.row + 1, column: 0)) { $0.addRow(at: cell.row + 1) }
    }

    func perform(_ action: TableAction) {
        guard let cell = typing?.cell, let table = chosen?.element.text?.table, table.allows(action, at: cell) else { return }
        let after = table.after(action, at: cell)
        go(to: after.place) { $0 = $0.after(action, at: cell).table }
    }

    var textStyle: TextStyle { TextStyle(settings) }

    /// How long letters wait to be written to the page's file.
    private static let pause: Duration = .milliseconds(400)

    /// The box is as high as its lines, from its top; a figure grows when they need more room.
    private func fitText() {
        guard let typing, var element = chosen?.element, let page = chosen?.page else { return }
        // A ground is seen, so its box grows with every letter; without one, the room is there from the start.
        if !typing.drawn, let text = element.text, text.ground != nil, text.block == nil { element = trimmed(ElementGeometry.roomy(element, page: size(of: page))) }
        typing.view.bounds.size.width = element.room.width
        let lines = typing.view.linesHeight, height = element.height(ofLines: lines, least: typing.least)
        element = ElementGeometry.resized(element, to: CGSize(width: element.frame.width, height: height), holding: 0, -1)
        typing.view.bounds.size.height = element.shape == nil ? element.room.height : lines
        chosen?.element = element
        lifted?.show(ground(element))
    }

    /// A note or a figure without its letters: what lies under them while they are typed.
    private func ground(_ element: PageElement) -> PageElement {
        guard let typing else { return element }
        var element = element
        if let cell = typing.cell, var text = element.text, var table = text.table {
            // Its row stays as high as its letters need, though another view shows them.
            table.setHeight(TableLayout(table).heights[cell.row], of: cell.row)
            table[cell] = table[cell].withoutLetters
            text.set(.table(table))
            element.kind = .text(text)
            return element
        }
        // On a line they are only not seen, so that the line still stops where they are.
        element.letters = element.shape?.isLine == true ? element.letters?.unseen : element.letters?.withoutLetters
        return element
    }

    /// What the page has with the text as it is typed now: an empty one is not on it, and a figure
    /// with nothing in it is there without letters, as large as it was.
    private func typed(_ typing: Typing, _ element: PageElement) -> [PageElement] {
        if typing.flows, let page = chosen?.page {
            let isGone = Self.isBlank(element.text?.string ?? "") && goesOn(from: element.id, on: page) == nil
            return isGone ? typing.before.filter { $0.id != element.id } : TextStream.put(element, in: typing.before)
        }
        if element.text?.staysEmpty != true, let letters = element.letters, Self.isBlank(letters.string) {
            guard element.shape != nil, var bare = typing.before.first(where: { $0.id == element.id }) else { return typing.before.filter { $0.id != element.id } }
            bare.letters = nil
            return typing.before.map { $0.id == bare.id ? bare : $0 }
        }
        guard typing.before.contains(where: { $0.id == element.id }) else { return PageElements.adding([element], to: typing.before) }
        return typing.before.map { $0.id == element.id ? element : $0 }
    }

    /// Nothing in it, or nothing but the marks of a list.
    static func isBlank(_ string: String) -> Bool {
        TextList.lines(of: string).allSatisfy { line in
            line.text.dropFirst(TextList.mark(of: line.text)?.length ?? 0).allSatisfy(\.isWhitespace)
        }
    }

    /// Writes the letters typed so far. Not a step to take back: that is all of the typing.
    func flush() {
        saving?.cancel()
        saving = nil
        guard let typing, let chosen else { return }
        let now = typed(typing, chosen.element)
        guard now != typing.written else { return }
        write(now, on: chosen.page)
        self.typing?.written = now
    }

    private func endTyping() {
        if typing?.flows == true { return endFlow() }
        guard let typing, var chosen else { return }
        saving?.cancel()
        saving = nil
        chosen.element = linked(chosen.element, typing)
        if !typing.drawn { chosen.element = trimmed(chosen.element) }
        let new = typed(typing, chosen.element)
        close(typing)
        self.typing = nil
        self.chosen = chosen
        keep(new, of: typing, on: chosen.page)
        let stays = new.first { $0.id == chosen.element.id }
        if let stays { self.chosen?.element = stays } else { self.chosen = nil }
        // The page's picture has the letters in a moment; until then they are held here.
        if stays != nil { lift() }
        settleDown()
        arrange()
        tell()
        backToThePen()
        if window != nil { canvas.becomeFirstResponder() }
    }

    /// Only in a text that was typed in: opened and closed, a text is as it was.
    private func linked(_ element: PageElement, _ typing: Typing) -> PageElement {
        guard var letters = element.letters, typing.before.first(where: { $0.id == element.id })?.letters != letters else { return element }
        if let cell = typing.cell, var table = letters.table {
            table[cell].findLinks()
            letters.set(.table(table))
        } else {
            letters.findLinks()
        }
        var element = element
        element.letters = letters
        return element
    }

    private func close(_ typing: Typing) {
        typing.view.delegate = nil // it is told of nothing more: the end of typing ends once
        typing.view.onChange = {}
        typing.view.removeFromSuperview()
        if typing.flows { scrollThrough(false) }
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        typing?.view.takes(text, in: range) ?? true
    }

    func textViewDidChange(_ textView: UITextView) { typing?.view.typed() }

    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        typing?.view.menu(over: range, suggestedActions)
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        typing?.view.caretMoved()
        tell()
        showCaret()
    }

    /// The keyboard was put away.
    func textViewDidEndEditing(_ textView: UITextView) {
        if objects?.asksOfText != true { letGo() }
    }

    /// Takes back what was typed last, while a text is open; false when none is.
    func undoTyping() -> Bool { step(\.canUndo) { $0.undo() } }
    func redoTyping() -> Bool { step(\.canRedo) { $0.redo() } }

    private func step(_ can: KeyPath<UndoManager, Bool>, _ take: (UndoManager) -> Void) -> Bool {
        guard let typing else { return false }
        if let steps = typing.view.undoManager, steps[keyPath: can] {
            take(steps)
            return true
        }
        // The caret on the page came with the tool: the step the student means is the one before it,
        // or the typing that went on from page to page.
        let flows = typing.flows
        letGo()
        return !flows
    }

    // MARK: Typing straight on the page

    /// With the text in hand the student types at once: where the page's text ends, or at the first
    /// line in sight.
    private func startOnPage() {
        guard !isHand, !penDown, !layout.isBoard, let spot = landing() else { return }
        guard ownText(on: spot.page) == nil else { return typeOnPage(spot.page, caret: .max) }
        let top = point(CGPoint(x: 0, y: canvas.contentInset.top), on: spot.page).y
        typeOnPage(spot.page, at: CGPoint(x: spot.at.x, y: top > 0 ? top + 2 * TextBody.size : 0))
    }

    /// Opens the page's own text: with the caret at the height of `point`, in the page's space, or
    /// at the letter `caret`. `others` is what the pages this typing came from had before it.
    /// `after`: the text on the page before that this one goes on from.
    private func typeOnPage(_ page: UUID, at point: CGPoint? = nil, caret: Int? = nil, others: [UUID: [PageElement]] = [:], after: UUID? = nil) {
        letGo()
        loose = nil
        guard !layout.isBoard, layout.frame(of: page) != nil, let size = self.page(page)?.size else { return }
        let now = elements(on: page), room = TextStream.room(on: size)
        var element = TextStream.text(in: now) ?? newOwnText()
        guard var text = element.text else { return }
        if let after, text.flow?.after != after {
            var empty = text
            (empty.string, empty.bold, empty.underlined, empty.looks, empty.lines) = ("", [], [], [], [:])
            text = TextStream.inFront(empty, of: text)
            text.flow = TextBody.Flow(after: after)
        }
        element.kind = .text(text)
        element = laid(element, among: now, on: size)
        if let point, let text = element.text, goesOn(from: element.id, on: page) == nil {
            element.kind = .text(TextStream.reaching(point.y - room.minY, text, in: room.size))
        }
        guard let text = element.text else { return }
        if lifted?.element.id == element.id { putDown() }
        let view = ElementTextView(text, width: room.width, dark: isDark(page))
        view.delegate = self
        view.board = pasteboard
        view.onChange = { [weak self] in self?.textChanged() }
        view.stepBack = { [weak self] in self?.goToPageBefore() ?? false }
        view.overEdge = { [weak self] in self?.goOver($0) }
        var others = others
        let before = others.removeValue(forKey: page) ?? now
        chosen = Chosen(page: page, element: element)
        typing = Typing(view: view, before: before, from: nil, least: 0, written: now, drawn: true, others: others)
        textStage.addSubview(view)
        addSubview(textStage)
        fitText()
        hide()
        scrollThrough(true)
        arrange()
        if let caret { view.selectedRange = NSRange(location: min(caret, view.textStorage.length), length: 0) }
        start(view, at: point.map { onScreen($0, of: page) })
        showCaret()
    }

    private func newOwnText() -> PageElement {
        let style = TextStyle(settings)
        var text = TextBody(string: "", size: style.size, colour: style.colour)
        text.font = style.font
        text.flow = TextBody.Flow()
        return PageElement(frame: .zero, kind: .text(text))
    }

    /// `element` where a page's own text lies: inside the margins, from the top, as high as its
    /// lines, and round the pictures that are there.
    private func laid(_ element: PageElement, among others: [PageElement], on size: CGSize) -> PageElement {
        var element = element
        element.frame = TextStream.room(on: size)
        element = element.flowing(round: others)
        guard let text = element.text else { return element }
        element.frame.size.height = max(TextLayout.font(text).lineHeight.rounded(.up), TextLayout(text, width: element.frame.width).height)
        return element
    }

    /// The caret goes to the height of `at` in the text that is open, with empty lines down to there.
    private func reach(_ at: CGPoint) {
        guard let typing, var element = chosen?.element, let page = chosen?.page, let size = self.page(page)?.size else { return }
        let room = TextStream.room(on: size), view = typing.view, old = view.body
        let text = goesOn(from: element.id, on: page) == nil ? TextStream.reaching(at.y - room.minY, old, in: room.size) : old
        if text != old {
            view.pour(text)
            element.kind = .text(text)
            chosen?.element = element
            fitText()
            arrange()
        }
        view.selectedTextRange = view.closestPosition(to: convert(onScreen(at, of: page), to: view)).flatMap { view.textRange(from: $0, to: $0) }
        view.becomeFirstResponder()
        showCaret()
    }

    /// The live page `step` pages on from `page`.
    private func pageID(_ step: Int, from page: UUID) -> UUID? {
        guard let live = store.notebook(notebookID)?.livePages, let at = live.firstIndex(where: { $0.id == page }),
              live.indices.contains(at + step) else { return nil }
        return live[at + step].id
    }

    /// After the last page there is a new one; the canvas has it once `flow` is done.
    private func pageAfter(_ page: UUID) -> UUID? {
        if let next = pageID(1, from: page) { return next }
        store.addWaitingPage(to: notebookID)
        return pageID(1, from: page)
    }

    /// The text of the page after `page`, when it goes on from the text `id` of this one.
    private func goesOn(from id: UUID, on page: UUID) -> TextBody? {
        guard let next = pageID(1, from: page), let text = TextStream.text(in: elements(on: next))?.text, text.flow?.after == id else { return nil }
        return text
    }

    /// The letters of the page's own text changed. What passes the page's end goes on at the top of
    /// the next page, the caret with it, and what has room again comes back.
    private func flow(_ new: TextBody) {
        guard let view = typing?.view, var element = chosen?.element, let page = chosen?.page, let size = self.page(page)?.size else { return }
        let room = TextStream.room(on: size).size, id = element.id
        let caret = view.selectedRange.location, length = new.string.utf16.count
        // However many pages a long text needs, the canvas takes them all at once.
        let pages = store.notebook(notebookID)?.livePages.count
        func layOut() { if store.notebook(notebookID)?.livePages.count != pages { pagesCame() } }
        guard let poured = TextStream.pour(new, next: goesOn(from: id, on: page), in: room), let next = pageAfter(page) else {
            element.kind = .text(new)
            chosen?.element = element
            fitText()
            if caret == length, new.string.hasSuffix("\n"), TextStream.cut(new, in: room) == length, let next = pageAfter(page) {
                layOut()
                return goOn(to: next, caret: 0, after: id) // the line that begins has no room here
            }
            return changed(new)
        }
        if typedMuch { closeStep() }
        element.kind = .text(poured.here)
        chosen?.element = element
        view.pour(poured.here)
        // Its own steps speak of letters that are on another page now.
        if view.undoManager !== history() { view.undoManager?.removeAllActions() }
        fitText()
        let stays = poured.here.string.utf16.count
        // The page that gets the letters is written first: at no moment are they on none.
        store.together {
            if stays < length {
                hand(poured.rest, to: next, after: id)
                flush()
            } else {
                flush()
                hand(poured.rest, to: next, after: id)
            }
        }
        layOut()
        underlay.refresh()
        guard stays < length, caret >= stays else { return changed(poured.here) }
        var (target, at) = (next, caret - stays)
        while let text = TextStream.text(in: elements(on: target)), let long = text.text?.string.utf16.count, at > long,
              goesOn(from: text.id, on: target) != nil, let further = pageID(1, from: target) {
            (target, at) = (further, at - long)
        }
        goOn(to: target, caret: at)
    }

    /// `rest` becomes the text of `page`, which goes on from the text `id`; what has no room there
    /// goes on from it in turn. A text the page had by itself stays, under what came.
    private func hand(_ rest: TextBody, to page: UUID, after id: UUID) {
        guard let size = self.page(page)?.size else { return }
        let now = elements(on: page), old = TextStream.text(in: now), room = TextStream.room(on: size).size
        var element = old ?? newOwnText(), text = rest
        if let own = old?.text, own.flow?.after != id { text = TextStream.inFront(rest, of: own) }
        text.flow = TextBody.Flow(after: id)
        // What it goes round is asked without letters: all that is left of a long text would be laid out for that.
        text.around = laid(newOwnText(), among: now, on: size).text?.around
        let follows = goesOn(from: element.id, on: page)
        var further: (text: TextBody, page: UUID)?
        if let poured = TextStream.pour(text, next: follows, in: room), let next = pageAfter(page) {
            (text, further) = (poured.here, (poured.rest, next))
        }
        element.kind = .text(text)
        element = laid(element, among: now, on: size)
        let new = TextStream.put(element.text?.string.isEmpty == false ? element : nil, in: now)
        let grows = further.map { $0.text.string.utf16.count > follows?.string.utf16.count ?? 0 } ?? false
        if grows, let further { hand(further.text, to: further.page, after: element.id) }
        if new != now {
            if typing?.others[page] == nil { typing?.others[page] = now }
            write(new, on: page)
        }
        if !grows, let further { hand(further.text, to: further.page, after: element.id) }
    }

    /// The typing goes on at the letter `caret` of another page's text. It is one typing: its step
    /// takes back all of it.
    private func goOn(to page: UUID, caret: Int, after: UUID? = nil) {
        if typedMuch { closeStep() }
        flush()
        guard let typing, let old = chosen?.page else { return }
        var others = typing.others
        others[old] = typing.before
        typing.view.delegate = nil
        typing.view.onChange = {}
        self.typing = nil
        lift() // until the page's picture has the letters
        chosen = nil
        settleDown()
        turnTo(page)
        if let liftedPage, layout.frame(of: liftedPage) == nil { putDown() }
        typeOnPage(page, caret: caret, others: others, after: after)
        // The page is not here yet. Nothing is lost: what went on is on it.
        if self.typing == nil { typeOnPage(old, caret: .max, others: others) }
        typing.view.removeFromSuperview() // after the new one took the keyboard, so it stays up
        guard self.typing == nil else { return }
        scrollThrough(false)
        registerSteps(others)
        arrange()
        tell()
    }

    /// Before the first letter the key that deletes takes the last one of the page before.
    private func goToPageBefore() -> Bool {
        guard let after = chosen?.element.text?.flow?.after, let page = chosen?.page, let before = pageID(-1, from: page),
              TextStream.text(in: elements(on: before))?.id == after else { return false }
        goOn(to: before, caret: .max)
        typing?.view.deleteBackward()
        return true
    }

    /// An arrow over the first line or the last one: the text of the page before or after, when it
    /// is one text with this one; otherwise the page scrolls.
    private func goOver(_ step: Int) {
        if let typing, typing.flows, let id = chosen?.element.id, let page = chosen?.page, let next = pageID(step, from: page) {
            if step > 0, goesOn(from: id, on: page) != nil { return goOn(to: next, caret: 0) }
            if step < 0, let after = chosen?.element.text?.flow?.after, TextStream.text(in: elements(on: next))?.id == after { return goOn(to: next, caret: .max) }
        }
        scroll(CGFloat(step) * Size.head)
    }

    /// So many letters are typed in one go before the page's end parts them into two steps: who
    /// takes a step back after an hour of writing does not lose the hour.
    private static let much = 200

    private var typedMuch: Bool {
        guard let typing, let chosen else { return false }
        func letters(_ elements: [PageElement]) -> Int { TextStream.text(in: elements)?.text?.string.utf16.count ?? 0 }
        let others = typing.others.reduce(0) { $0 + letters(elements(on: $1.key)) - letters($1.value) }
        return abs(others + (chosen.element.text?.string.utf16.count ?? 0) - letters(typing.before)) > Self.much
    }

    /// What was typed so far is a step of its own, and another one begins.
    private func closeStep() {
        flush()
        guard let typing, let page = chosen?.page else { return }
        registerSteps(typing.others.merging([page: typing.before]) { $1 })
        self.typing?.before = elements(on: page)
        self.typing?.others = [:]
    }

    /// One step back for all the pages a typing changed; `before` is what they had.
    private func registerSteps(_ before: [UUID: [PageElement]]) {
        for (page, old) in before where old != elements(on: page) { registerWayBack(to: old, from: elements(on: page), on: page) }
    }

    private func endFlow() {
        guard let typing, var chosen else { return }
        guard let size = page(chosen.page)?.size else { return forget() }
        saving?.cancel()
        saving = nil
        chosen.element = linked(chosen.element, typing)
        if let text = chosen.element.text, goesOn(from: chosen.element.id, on: chosen.page) == nil {
            chosen.element.kind = .text(TextStream.trimmed(text))
            chosen.element = laid(chosen.element, among: elements(on: chosen.page), on: size)
        }
        var new = typed(typing, chosen.element)
        // Opened and closed, a page is as it was.
        if let old = TextStream.text(in: typing.before), let was = old.text, var now = chosen.element.text {
            (now.flow, now.around) = (was.flow, was.around)
            if now == was || now == TextStream.trimmed(was) { new = typing.before }
        }
        close(typing)
        self.typing = nil
        self.chosen = chosen
        if new != elements(on: chosen.page) { write(new, on: chosen.page) }
        registerSteps(typing.others.merging([chosen.page: typing.before]) { $1 })
        if TextStream.text(in: new) != nil { lift() }
        self.chosen = nil
        settleDown()
        arrange()
        tell()
        if window != nil { canvas.becomeFirstResponder() }
    }

    /// The page's own text may be as large as the page, and lies over the canvas while it is typed:
    /// a finger that starts on it still scrolls and zooms.
    private func scrollThrough(_ on: Bool) {
        guard let view = on ? superview : canvas else { return }
        for gesture in [canvas.panGestureRecognizer, canvas.pinchGestureRecognizer] as [UIGestureRecognizer?] {
            if let gesture, gesture.view !== view { view.addGestureRecognizer(gesture) }
        }
    }

    // MARK: The keyboard

    @objc private func keyboardMoves(_ notification: Notification) {
        guard let window, let end = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let keyboard = convert(end, from: window.screen.coordinateSpace)
        // One that floats over the page, or is split, is the student's to move.
        let docked = keyboard.maxY >= bounds.maxY - 1 && keyboard.minY < bounds.maxY
        let cover = typing != nil && docked ? bounds.maxY - keyboard.minY + TextBar.height + 2 * TextBar.margin : 0
        // The page does not move under a pencil that writes.
        if penDown { coverAfterPen = cover } else { self.cover(cover) }
    }

    private func cover(_ height: CGFloat) {
        coverAfterPen = nil
        guard height != covered else { return }
        covered = height
        superview?.setNeedsLayout()
        superview?.layoutIfNeeded()
        showCaret()
        // Without the room for the keyboard the last page may be scrolled past its end.
        let end = max(-canvas.contentInset.top, canvas.contentSize.height + canvas.contentInset.bottom - canvas.bounds.height)
        if height == 0, canvas.contentOffset.y > end { canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: end), animated: true) }
    }

    /// Scrolls by as much as brings the line being typed out from under the keyboard, and only then.
    private func showCaret() {
        // With keys that are not on the screen a page's own text still runs on under its end.
        guard let typing, covered > 0 || typing.flows, let end = typing.view.selectedTextRange?.end else { return }
        let view = typing.view, below = covered > 0 ? covered : canvas.contentInset.bottom
        let caret = view.convert(view.caretRect(for: end), to: self)
        guard caret.minY.isFinite, caret.maxY.isFinite else { return }
        let (top, bottom) = (canvas.contentInset.top + Space.s2, bounds.height - below - Space.s4)
        let by = caret.maxY > bottom ? caret.maxY - bottom : min(0, caret.minY - top)
        if by != 0 { canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: canvas.contentOffset.y + by), animated: true) }
    }

    // MARK: A crop

    private func startCrop() {
        guard let element = chosen?.element, !element.locked, case .picture(let picture) = element.kind else { return }
        let all = ElementGeometry.whole(element.frame, crop: picture.shown)
        let whole = ElementGeometry.cropped(element, to: all, of: all)
        // The same part, in the space of the whole one.
        let shown = picture.shown ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let part = CGRect(x: whole.frame.minX + shown.minX * whole.frame.width, y: whole.frame.minY + shown.minY * whole.frame.height,
                          width: shown.width * whole.frame.width, height: shown.height * whole.frame.height)
        crop = Crop(before: element, whole: whole, start: part, part: part)
        lift()
        arrange()
        tell()
    }

    private func endCrop() {
        guard let crop else { return }
        self.crop = nil
        chosen?.element = crop.part == crop.start ? crop.before : ElementGeometry.cropped(crop.whole, to: crop.part, of: crop.whole.frame)
        if let element = chosen?.element { lifted?.show(element) }
        keepChosen()
        settleDown()
    }

    // MARK: What is shown here

    /// The page is drawn without the chosen element from now.
    private func hide() {
        guard let chosen else { return }
        (outOfPage, hiddenIDs) = (Spot(page: chosen.page, at: .zero), Set([chosen.element.id] + followers.map(\.element.id)))
        underlay.refresh()
    }

    /// The chosen element is shown here, under the ink, and not with its page.
    private func lift() {
        guard let chosen else { return }
        let element = crop?.whole ?? ground(chosen.element)
        if let lifted, liftedPage == chosen.page, lifted.element.id == element.id {
            lifted.show(element)
        } else {
            putDown()
            let view = LiftedElement(element, paper: page(chosen.page)?.paperColor ?? .white, media: store.mediaFolder(notebookID))
            (lifted, liftedPage) = (view, chosen.page)
            stage.addSubview(view)
            underlay.addSubview(stage)
        }
        if drag != nil, crop == nil, followers.isEmpty {
            followers = following().map { LiftedElement($0, paper: page(chosen.page)?.paperColor ?? .white, media: nil) }
            followers.forEach(stage.addSubview)
        }
        hide()
    }

    /// The element lies on its page again. It is shown here until the page's picture has it.
    private func settleDown() {
        guard let page = outOfPage?.page else { return }
        (outOfPage, hiddenIDs) = (nil, [])
        underlay.refresh()
        settle(page)
    }

    private func settle(_ page: UUID) {
        guard liftedPage == page, let id = lifted?.element.id, underlay.isCurrent(page) else { return }
        if outOfPage?.page != page || !hiddenIDs.contains(id) { putDown() }
    }

    private func putDown() {
        lifted?.removeFromSuperview()
        followers.forEach { $0.removeFromSuperview() }
        followers = []
        stage.removeFromSuperview()
        (lifted, liftedPage) = (nil, nil)
    }

    /// The lines that hold on to the chosen thing, as they are with it where it is now.
    private func following() -> [PageElement] {
        guard let chosen else { return [] }
        let id = chosen.element.id
        return PageElements.followed(elements(on: chosen.page).map { $0.id == id ? chosen.element : $0 })
            .filter { $0.id != id && ($0.shape?.start.hold?.id == id || $0.shape?.end.hold?.id == id) }
    }

    /// Everything here where the page now is. A step of a scroll costs this and no more.
    func arrange() {
        arrangeTapes()
        showInk()
        if let lifted, let liftedPage, let frame = layout.frame(of: liftedPage) {
            // Cut at the page's edge. A board has none, so there it is the screen.
            stage.frame = layout.isBoard ? bounds : onScreen(CGRect(origin: .zero, size: frame.size), of: liftedPage)
            let zero = onScreen(CGPoint.zero, of: liftedPage)
            func place(_ view: LiftedElement) {
                let middle = ElementGeometry.centre(of: view.element.frame)
                view.place(at: CGPoint(x: zero.x - stage.frame.minX + middle.x * zoom, y: zero.y - stage.frame.minY + middle.y * zoom),
                           zoom: zoom, scale: max(1, traitCollection.displayScale))
            }
            if chosen?.element.id == lifted.element.id, let element = chosen?.element { lifted.show(crop?.whole ?? ground(element)) }
            place(lifted)
            if drag != nil, !followers.isEmpty { for (view, now) in zip(followers, following()) { view.show(now) } }
            followers.forEach(place)
        }
        guard let chosen else {
            around.isHidden = true
            bar?.isHidden = true
            hideTableGrips()
            return
        }
        let shown = crop?.whole ?? chosen.element, page = chosen.page
        let middle = ElementGeometry.centre(of: shown.frame)
        let centre = onScreen(middle, of: page)
        let turn = CGAffineTransform(rotationAngle: shown.angle * .pi / 180)
        if let view = typing?.view {
            // The middle of a cell, or of a figure's letters, is not always its own.
            let cell = typing?.cell.flatMap { cell in shown.text?.table.map { TableLayout($0).inside(cell).offsetBy(dx: shown.frame.minX, dy: shown.frame.minY) } }
            let room = cell ?? shown.room, aside = ElementGeometry.turned(CGPoint(x: room.midX - middle.x, y: room.midY - middle.y), by: shown.angle)
            textStage.show(view, at: CGPoint(x: centre.x + aside.x * zoom, y: centre.y + aside.y * zoom), turn.scaledBy(x: zoom, y: zoom))
            let screen = max(1, traitCollection.displayScale)
            view.sharpen(max(screen, min(zoom * screen, LiftedElement.longestSide / max(view.bounds.width, view.bounds.height, 1))))
        }
        /// A box of the element's own space around the point it turns by, on the screen.
        func own(_ box: CGRect) -> CGRect {
            CGRect(x: (box.minX - middle.x) * zoom, y: (box.minY - middle.y) * zoom, width: box.width * zoom, height: box.height * zoom)
        }
        around.isHidden = typing?.flows == true // what is typed on the page itself has no box
        around.center = centre
        around.transform = turn
        let grips: [ElementGeometry.Grip] = typing != nil || shown.locked ? []
            : crop != nil ? ElementGeometry.corners + ElementGeometry.sides : handles(of: shown)
        // Around letters that are typed the line stands a little away, so it is not taken for one.
        let line = typing != nil && !shown.hasGround ? own(shown.frame).insetBy(dx: -Space.s1, dy: -Space.s1) : own(crop?.part ?? shown.frame)
        around.show(line, whole: crop.map { own($0.whole.frame) }, grips: grips, locked: shown.locked, dark: isDark(page))
        placeTableGrips(on: shown, centre: centre, turn: turn, dark: isDark(page))
        placeBar(around: shown, on: page)
    }

    func showGuides(_ lines: ElementGeometry.Guides, on page: UUID?, box drawn: CGRect? = nil) {
        let path = UIBezierPath()
        if let page, let frame = layout.frame(of: page) {
            let zero = onScreen(CGPoint.zero, of: page)
            // Across the page; on a board, across the screen.
            let box = layout.isBoard ? bounds : onScreen(CGRect(origin: .zero, size: frame.size), of: page)
            if let x = lines.x {
                path.move(to: CGPoint(x: zero.x + x * zoom, y: box.minY))
                path.addLine(to: CGPoint(x: zero.x + x * zoom, y: box.maxY))
            }
            if let y = lines.y {
                path.move(to: CGPoint(x: box.minX, y: zero.y + y * zoom))
                path.addLine(to: CGPoint(x: box.maxX, y: zero.y + y * zoom))
            }
            if let drawn, !drawn.isNull { path.append(UIBezierPath(rect: onScreen(drawn, of: page))) }
            guides.strokeColor = UIColor(Color.link).cgColor
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        guides.path = path.cgPath
        CATransaction.commit()
    }

    // MARK: The bar of the chosen element

    private func makeBar() {
        bar?.removeFromSuperview()
        bar = nil
        guard let objects else { return }
        let made = UIHostingConfiguration { ElementBar(objects: objects) }.margins(.all, 0).makeContentView()
        made.backgroundColor = .clear
        made.isHidden = true
        addSubview(made)
        bar = made
    }

    /// Over the element, or under it where there is no room, and always on the screen whole.
    /// It is away while a finger holds the element, and while its text is typed.
    private func placeBar(around element: PageElement, on page: UUID) {
        guard let bar else { return }
        var box = onScreen(ElementGeometry.bounds(of: element), of: page)
        bar.isHidden = drag != nil || typing != nil || !box.intersects(bounds)
        guard !bar.isHidden else { return }
        if !element.locked, crop == nil {
            // The handle that turns it is in the way, wherever it is turned to.
            let middle = ElementGeometry.centre(of: element.frame)
            let handle = ElementGeometry.turned(CGPoint(x: 0, y: element.frame.height / 2 * zoom + Thing.turnStem), by: element.angle)
            let at = onScreen(middle, of: page)
            box = box.union(CGRect(x: at.x + handle.x, y: at.y + handle.y, width: 0, height: 0).insetBy(dx: -Thing.handle, dy: -Thing.handle))
        }
        let room = barRoom
        bar.frame = Self.barFrame(around: box, size: ElementBar.size(ElementAction.keys(for: element, cropping: crop != nil, pointing: pointing), room: room.width, traits: traitCollection), in: room)
        bringSubviewToFront(bar)
    }

    /// The part of the screen a bar can stand in.
    var barRoom: CGRect {
        bounds.inset(by: UIEdgeInsets(top: canvas.contentInset.top, left: 0, bottom: canvas.contentInset.bottom, right: 0)).insetBy(dx: Space.s2, dy: Space.s2)
    }

    static func barFrame(around box: CGRect, size: CGSize, in room: CGRect) -> CGRect {
        let (over, under) = (box.minY - Thing.barGap - size.height, box.maxY + Thing.barGap)
        let y = over >= room.minY ? over : under + size.height <= room.maxY ? under : room.minY
        return CGRect(x: min(max(room.minX, box.midX - size.width / 2), max(room.minX, room.maxX - size.width)), y: y, width: size.width, height: size.height)
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { letGo() } // what was typed is written, and its box ends where it does
    }

    /// The window keeps one history for all it shows. A notebook starts with none of the steps
    /// of the one that was open before it: they lead to a canvas that is gone.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !startedHistory else { return }
        startedHistory = true
        history()?.removeAllActions()
    }

    // MARK: Read aloud

    /// The elements of the pages on screen, one after the other; choosing one is a double tap.
    override var accessibilityElements: [Any]? {
        get {
            var read: [Any] = [typing?.view, bar?.isHidden == false ? bar : nil].compactMap(\.self)
            // By the page's frame on the canvas: where a page's own space begins is not its corner on a board,
            // and finding it by the page walks them all, for every page.
            let seen = CGRect(x: offset.x / zoom, y: offset.y / zoom, width: bounds.width / zoom, height: bounds.height / zoom)
            for slot in layout.slots where slot.frame.intersects(seen) {
                for element in elements(on: slot.id) where element.isKnown && !element.isHidden && (typing == nil || element.id != chosen?.element.id) {
                    let spoken = SpokenElement(accessibilityContainer: self)
                    spoken.accessibilityLabel = Self.words(element)
                    spoken.accessibilityTraits = chosen?.element.id == element.id ? [.button, .selected] : .button
                    spoken.accessibilityFrameInContainerSpace = onScreen(ElementGeometry.bounds(of: element), of: slot.id)
                    let isOwn = element.id == ownText(on: slot.id)?.id
                    spoken.onActivate = { [weak self] in
                        if isOwn { return self?.typeOnPage(slot.id, caret: .max) ?? () }
                        element.tape == nil ? self?.choose(element, on: slot.id) : self?.setTapes(open: element.tape?.open == false, only: element.id, on: slot.id)
                    }
                    read.append(spoken)
                }
            }
            return read
        }
        set {}
    }

    static func words(_ element: PageElement) -> String {
        let name = switch element.kind {
        case .picture: "תמונה"
        case .text(let text): (text.table != nil ? "טבלה" : text.code != nil ? "קוד" : text.graph != nil ? "גרף" : text.note == nil ? "טקסט" : "פתק") + (isBlank(text.string) ? " ריק" : ": \(text.plain)")
        case .shape(let shape): shape.words + (element.letters.map { ": \($0.plain)" } ?? "")
        case .tape(let tape): tape.open ? "סרט פתוח" : "סרט שמכסה"
        case .unknown: "פריט מגרסה חדשה יותר"
        }
        return element.locked ? name + ", נעול במקום" : name
    }
}

/// An element as VoiceOver reads it.
private final class SpokenElement: UIAccessibilityElement {
    var onActivate: () -> Void = {}

    override func accessibilityActivate() -> Bool {
        onActivate()
        return true
    }
}

/// How the student last had a text look: the next one starts so.
struct TextStyle {
    var size = TextBody.size
    var colour = TextBody.black
    var font: String?

    init(_ text: TextBody) { (size, colour, font) = (text.size, text.colour, text.font) }

    init(_ settings: UserDefaults) {
        font = settings.string(forKey: "text.font")
        if let size = settings.object(forKey: "text.size") as? Double, TextBody.sizes.contains(size) { self.size = size }
        if let colour = settings.array(forKey: "text.colour") as? [Double], colour.count == 4 { self.colour = colour.map { CGFloat($0) } }
    }

    func keep(_ settings: UserDefaults) {
        settings.set(Double(size), forKey: "text.size")
        settings.set(colour.map(Double.init), forKey: "text.colour")
        settings.set(font, forKey: "text.font")
    }

    /// Whether the pencil's writing, with the text tool in hand or in a text that is open, becomes
    /// letters. Off, the pencil draws a box for a text.
    static var pencilTypes: Bool {
        get { UserDefaults.standard.object(forKey: "text.pencil") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "text.pencil") }
    }

    /// The iPad reads no Hebrew by hand. So the pencil types where the letters of the line are of
    /// another language, or, while there are none to say so, the keyboard is.
    static func readsPencil(in line: String, keyboard: String?) -> Bool {
        guard keyboard?.hasPrefix("he") ?? true else { return true }
        guard let letter = line.first(where: \.isLetter)?.unicodeScalars.first?.value else { return false }
        return !(0x0590...0x05FF).contains(letter) && !(0xFB1D...0xFB4F).contains(letter)
    }
}
