import PencilKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// What is done with all that the lasso holds, and how it is copied and pasted.
extension LassoLayer {
    /// What the bar says of the choice.
    func tell(_ strokes: [PKStroke], _ elements: [PageElement]) {
        guard let selection else { return }
        let lines = Set(selection.ink.map { strokes[$0].path.creationDate }).count
        menu.isGroup = things.elements(on: selection.page).compactMap(PageGroup.init).contains { group in
            selection.things.isSubset(of: group.things) && selection.ink.allSatisfy { group.holds(PageGroup.moment(of: strokes[$0])) }
        }
        menu.groups = lines + elements.count > 1
        (menu.hasThings, menu.hasInk) = (!elements.isEmpty, !selection.ink.isEmpty)
        menu.hasTape = elements.contains { if case .tape = $0.kind { true } else { false } }
        let ink = selection.ink.first.map { strokes[$0] }.map { first in
            // All the pieces of a line of dashes, as `InkChange.remake` takes them.
            let line = first.mask != nil ? [first] : selection.ink.map { strokes[$0] }.filter { $0.mask == nil && $0.path.creationDate == first.path.creationDate }
            return ToolKind(inkType: first.ink.inkType.rawValue).share(of: Nib.width(of: line))
        }
        menu.width = ink ?? elements.lazy.compactMap(\.widthShare).first ?? 0
        menu.seen = { [weak tools] in tools?.shown($0) ?? $0 }
    }

    func perform(_ action: LassoAction) {
        guard let selection, whole == nil else { return }
        let page = selection.page, strokes = canvas.drawing.strokes, all = things.elements(on: page), ink = selection.ink
        let isChosen = { (element: PageElement) in selection.things.contains(element.id) }
        /// Chosen things made other ones.
        func changed(_ make: (inout PageElement) -> Void) -> [PageElement] {
            all.map { element in
                guard isChosen(element) else { return element }
                var element = element
                make(&element)
                return element
            }
        }
        switch action {
        case .colour(let colour):
            apply(.remake(ink, of: strokes) { $0.map { InkRestyle.coloured($0, colour) } }, changed { $0.colour(colour) }, box: selection.box)
        case .otherColour: pickColour()
        case .width(let share):
            var isOther = false
            let change = InkChange.remake(ink, of: strokes) { line in
                let width = ToolKind(inkType: line[0].ink.inkType.rawValue).width(at: share)
                guard width != Nib.width(of: line) else { return line }
                isOther = true
                return Nib.wide(line, width)
            }
            apply(isOther ? change : InkChange(), changed { $0.widen(share) }) // the width it has already is no step
        case .steady: apply(.remake(ink, of: strokes) { $0.map { StrokeProcessor.smoothed($0, level: .high, zoom: 1) ?? $0 } }, all)
        case .pattern(let pattern):
            apply(InkChange(), changed { element in
                guard case .tape(var tape) = element.kind else { return }
                tape.pattern = pattern
                element.kind = .tape(tape)
            })
        case .line(let line):
            apply(.remake(ink, of: strokes) { InkRestyle.lined($0, line) }, changed { element in
                guard case .shape(var shape) = element.kind else { return }
                shape.line = line
                element.kind = .shape(shape)
            })
        case .front, .back:
            let up = action == .front, left = strokes.count - ink.count
            var pile = PageElements.pile(all)
            pile = up ? pile.filter { !isChosen($0) } + pile.filter(isChosen) : pile.filter(isChosen) + pile.filter { !isChosen($0) }
            for i in pile.indices { pile[i].z = i }
            let there = ink == (up ? Array(left..<strokes.count) : Array(0..<ink.count))
            let change = there ? InkChange() : InkChange(out: ink.map { ($0, strokes[$0]) }, put: ink.enumerated().map { ((up ? left : 0) + $0, strokes[$1]) })
            apply(change, selection.things.isEmpty ? all : pile, box: selection.box)
        case .forwards, .backwards:
            apply(InkChange(), PageElements.moved(selection.things, up: action == .forwards, in: all) ?? all, box: selection.box)
        case .flipAcross, .flipDown:
            // It stands upright again: a mirror of a leaning frame would lean the other way.
            let box = PageSelection.frame(ElementGeometry.bounds(of: selection.box))
            move(FrameMove(mirroring: box, across: action == .flipAcross), to: box)
        case .lock:
            apply(InkChange(), changed { $0.locked = true })
            letGo()
        case .group:
            let group = PageGroup(things: selection.things.sorted { $0.uuidString < $1.uuidString }, ink: Set(ink.map { PageGroup.moment(of: strokes[$0]) }).sorted())
            guard let element = group.element() else { return }
            apply(InkChange(), without(groupsOf: selection, strokes, in: all) + [element], box: selection.box)
        case .ungroup: apply(InkChange(), without(groupsOf: selection, strokes, in: all), box: selection.box)
        case .duplicate:
            let copies = copies(of: selection, strokes, all)
            put(copies.ink, copies.things, from: selection.box, aside: CGPoint(x: ElementLayer.aside, y: ElementLayer.aside), on: page)
        case .copy: _ = copy() as Bool // not the copy every object has
        case .cut: if copy() { perform(.delete) }
        case .picture:
            things.pasteboard.image = look(of: selection, strokes, scale: 3).image()
            UIAccessibility.post(notification: .announcement, argument: "התמונה הועתקה")
        case .words:
            letGo() // the writing goes from under it when it is replaced
            things.reads = ink.map { strokes[$0] }
            things.objects?.ask(.handwriting)
        case .sticker:
            let look = look(of: selection, strokes)
            things.makeSticker(of: look.things, ink: look.ink)
        case .delete:
            let left = without(groupsOf: selection, strokes, in: all).filter { !isChosen($0) }
            letGo()
            change(InkChange(out: ink.map { ($0, strokes[$0]) }), left, on: page)
        }
    }

    /// The change is made, and what came of it is chosen. `box`: the frame, when it stays.
    private func apply(_ ink: InkChange, _ elements: [PageElement], box: PageElement? = nil) {
        guard let selection, change(ink, elements, on: selection.page) else { return }
        choose(ink: ink.isEmpty ? selection.ink : ink.put.map(\.at).sorted(), things: selection.things, on: selection.page, box: box)
    }

    private func without(groupsOf selection: PageSelection, _ strokes: [PKStroke], in all: [PageElement]) -> [PageElement] {
        all.filter { element in
            guard let group = PageGroup(element) else { return true }
            return selection.things.isDisjoint(with: group.things) && !selection.ink.contains { group.holds(PageGroup.moment(of: strokes[$0])) }
        }
    }

    private func pickColour() {
        guard let screen = sequence(first: self as UIResponder, next: \.next).lazy.compactMap({ $0 as? UIViewController }).first, screen.presentedViewController == nil else { return }
        let picker = UIHostingController(rootView: ColourPicker(colour: menu.seen(ToolKind.penColours[0])) { [weak self] picked in
            guard let self else { return }
            perform(.colour(tools?.kept(picked) ?? picked))
        })
        picker.sheetPresentationController?.detents = [.medium(), .large()]
        screen.present(picker, animated: true)
    }

    // MARK: Copies

    private func copies(of selection: PageSelection, _ strokes: [PKStroke], _ all: [PageElement]) -> (ink: [PKStroke], things: [PageElement]) {
        PageGroup.copies(ink: selection.ink.map { strokes[$0] }, things: PageElements.pile(all.filter { selection.things.contains($0.id) }),
                         groups: all.compactMap(PageGroup.init), now: .now)
    }

    /// New strokes and things, which lie in `box` on the page, are put on it and chosen: `aside` of
    /// there, whole on the page, and made smaller when they are larger than it.
    func put(_ ink: [PKStroke], _ elements: [PageElement], from box: PageElement, aside: CGPoint, on page: UUID) {
        let size = things.size(of: page), origin = origin(of: page), count = canvas.drawing.strokes.count
        var to = box
        to.frame = to.frame.offsetBy(dx: aside.x, dy: aside.y)
        to = PageSelection.kept(to, was: PageSelection.frame(CGRect(origin: .zero, size: size)), page: size)
        let way = FrameMove(from: box, to: to)
        let new = ink.map { way.stroke($0, page: origin) }, put = elements.map(way.element)
        letGo()
        things.letGo()
        guard change(InkChange(put: new.enumerated().map { (count + $0, $1) }), PageElements.adding(put, to: things.elements(on: page)), on: page) else { return }
        // With a pen in hand the pen goes on writing.
        if isOn || new.isEmpty && put.count == 1 { choose(ink: Array(count..<count + new.count), things: Set(put.filter(\.isKnown).map(\.id)), on: page, box: to) }
    }

    /// Ink and things on the clipboard. The ink lies where it lay on its page.
    nonisolated struct Copied: Codable {
        var ink: Data
        var things: Data
        /// The pictures' files, by name.
        var media: [String: Data]
        static let type = "study.seder.notebook.selection"
        /// Ink alone, as every app that writes with the system's pens knows it.
        static let drawing = PKAppleDrawingTypeIdentifier as String
    }

    /// False when it could not be copied: a cut then deletes nothing.
    @discardableResult
    func copy() -> Bool {
        guard let selection else { return false }
        let strokes = canvas.drawing.strokes, all = things.elements(on: selection.page), look = look(of: selection, strokes, scale: 2)
        let groups = all.filter { element in !without(groupsOf: selection, strokes, in: [element]).contains(element) }
        var media: [String: Data] = [:]
        for file in Set(look.things.compactMap(\.pictureFile)) {
            guard let data = try? Data(contentsOf: things.store.mediaURL(notebook: things.notebookID, file: file)) else {
                things.objects?.trouble = "קובץ התמונה לא נמצא, ולכן הבחירה לא הועתקה"
                return false
            }
            media[file] = data
        }
        guard let elements = try? PageElements.encode(look.things + groups),
              let data = try? PropertyListEncoder().encode(Copied(ink: look.ink.dataRepresentation(), things: elements, media: media)) else { return false }
        var item: [String: Any] = [Copied.type: data]
        // For another app that writes: there it is ink still, to be written on and erased.
        if !look.ink.strokes.isEmpty { item[Copied.drawing] = look.ink.dataRepresentation() }
        if let png = look.image().pngData() { item[UTType.png.identifier] = png }
        let words = PageElements.pile(look.things).compactMap { $0.letters?.string }.filter { !ElementLayer.isBlank($0) }
        if !words.isEmpty { item[UTType.utf8PlainText.identifier] = words.joined(separator: "\n") }
        things.pasteboard.setItems([item])
        return true
    }

    /// Puts what the lasso copied on the page, where the student looks or pointed. False when the
    /// clipboard holds something else.
    func paste() -> Bool {
        let board = things.pasteboard
        let copied = board.data(forPasteboardType: Copied.type).flatMap { try? PropertyListDecoder().decode(Copied.self, from: $0) }
            // Ink that comes from another app.
            ?? board.data(forPasteboardType: Copied.drawing).map { Copied(ink: $0, things: Data(), media: [:]) }
        guard let copied, let ink = try? PKDrawing(data: copied.ink), !ink.strokes.isEmpty || !copied.things.isEmpty, let spot = things.landing() else { return false }
        var elements = PageElements.decode(copied.things) ?? []
        do {
            // The other notebook's files become this one's.
            var names: [String: String] = [:]
            for (name, data) in copied.media { names[name] = try things.store.addPicture(data, notebook: things.notebookID) }
            for i in elements.indices {
                guard case .picture(var picture) = elements[i].kind, let name = names[picture.file] else { continue }
                picture.file = name
                elements[i].kind = .picture(picture)
            }
        } catch {
            things.objects?.trouble = things.store.lastError ?? PictureError.unreadable.localizedDescription
            things.store.lastError = nil
            return true
        }
        let origin = origin(of: spot.page)
        let new = PageGroup.copies(ink: ink.strokes, things: PageElements.pile(elements.filter(\.isKnown)), groups: elements.compactMap(PageGroup.init), now: .now)
        guard let box = PageSelection.frame(around: new.ink.map(\.renderBounds) + new.things.filter(\.isKnown).map(ElementGeometry.bounds)) else { return true }
        let lie = CGAffineTransform(translationX: origin.x, y: origin.y)
        let strokes = new.ink.map { stroke in
            var stroke = stroke
            stroke.transform = stroke.transform.concatenating(lie)
            return stroke
        }
        let middle = ElementGeometry.centre(of: box.frame)
        put(strokes, new.things, from: box, aside: CGPoint(x: spot.at.x - middle.x, y: spot.at.y - middle.y), on: spot.page)
        return true
    }
}

// MARK: - A long press where nothing is

extension LassoLayer: UIEditMenuInteractionDelegate {
    var canPaste: Bool {
        let board = things.pasteboard
        return board.contains(pasteboardTypes: [Copied.type, Copied.drawing]) || board.holdsPicture || board.hasStrings
    }

    /// The place is in the canvas's content.
    func offer(at place: CGPoint) {
        guard let spot = things.spot(here(place)) else { return }
        feeler.made(at: place)
        if restOpensWindow, tools?.tool.inkType != nil { return onWindow(spot) }
        pastesAt = spot
        pasting.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: place))
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? {
        if let words, words.isOn {
            return UIMenu(children: [
                UIAction(title: "העתקה") { [weak self] _ in self?.things.pasteboard.string = words.string },
                UIAction(title: "סימון במרקר") { _ in words.mark() },
            ])
        }
        guard let spot = pastesAt else { return nil }
        // Pasting first: it is what a finger rests here for.
        var actions: [UIAction] = []
        if canPaste { actions.append(UIAction(title: "הדבקה") { [weak self] _ in self?.things.paste(at: spot) }) }
        if things.pasteboard.hasStrings {
            actions.append(UIAction(title: "הדבקה כטקסט רגיל") { [weak self] _ in
                guard let string = self?.things.pasteboard.string, !ElementLayer.isBlank(string) else { return }
                self?.things.addText(at: spot, string)
            })
        }
        // The two that are wanted at a place. The rest of what can be added is behind the "+" of the tools.
        actions += [
            UIAction(title: "טקסט") { [weak self] _ in self?.things.addText(at: spot) },
            UIAction(title: "פתק") { [weak self] _ in
                guard let things = self?.things else { return }
                things.aim = spot
                things.addNote(.yellow)
                things.aim = nil
            },
            // Pencils with no squeeze and no double tap, and fingers, open the tools here.
            UIAction(title: "כלי הכתיבה") { [weak self] _ in self?.onTools(configuration.sourcePoint) },
        ]
        return UIMenu(children: actions)
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, willDismissMenuFor configuration: UIEditMenuConfiguration, animator: any UIEditMenuInteractionAnimating) {
        // The words stay marked until the choice was made with them.
        animator.addCompletion { [weak self] in self?.words?.letGo() }
    }
}

// MARK: - A thing in another colour and width

private extension PageElement {
    mutating func colour(_ colour: [CGFloat]) {
        switch kind {
        case .text(var text):
            text = text.coloured(colour)
            kind = .text(text)
        case .shape(var shape):
            // The colour inside stays as clear as it was.
            if !shape.outlined, let fill = shape.fill { shape.fill = Array(colour.prefix(3)) + fill.dropFirst(3) }
            shape.colour = colour
            shape.text = shape.text?.coloured(colour)
            kind = .shape(shape)
        case .tape(var tape):
            tape.colour = colour
            kind = .tape(tape)
        case .picture, .unknown: break
        }
    }

    /// How wide its line is among the widths of the tool that made it; nil for what has no line.
    var widthShare: Double? {
        switch kind {
        case .shape(let shape): ToolKind.shapes.share(of: shape.width)
        case .tape(let tape): ToolKind.tape.share(of: tape.width)
        case .text, .picture, .unknown: nil
        }
    }

    mutating func widen(_ share: Double) {
        switch kind {
        case .shape(var shape):
            shape.width = ToolKind.shapes.width(at: share)
            kind = .shape(shape)
        case .tape(var tape):
            tape.width = ToolKind.tape.width(at: share)
            kind = .tape(tape)
        case .text, .picture, .unknown: break
        }
    }
}
