import UIKit

/// Measuring to scale, as its panel shows it and asks for it. What is being measured is the tool's
/// (`ToolState.measuring`), and the measurements themselves are figures on the pages.
@Observable
final class Measures {
    /// What a new measurement is told by. Nil until a known length was set in this notebook.
    private(set) var scale: Measure?
    /// How long the line along a known length is on the page, while its true length is asked for.
    fileprivate(set) var known: CGFloat?
    /// Every measurement of the notebook is hidden.
    private(set) var hidden = false
    @ObservationIgnored private weak var things: ElementLayer?
    @ObservationIgnored private weak var drawing: PageDrawing?

    func follow(_ things: ElementLayer, _ drawing: PageDrawing) {
        (self.things, self.drawing) = (things, drawing)
        drawing.scale = { [weak things] in things?.scale }
        drawing.onKnown = { [weak self] in if self?.known != $0 { self?.known = $0 } }
        look()
    }

    /// As the notebook is now: a step that was taken back may have changed it.
    func look() {
        guard let things else { return }
        let (scale, hidden) = (things.scale, things.measuresHidden)
        if self.scale != scale { self.scale = scale }
        if self.hidden != hidden { self.hidden = hidden }
    }

    /// Measuring begins, or changes to `what`: first of all comes the scale. What is measured
    /// from now on is seen, so the hidden ones are too.
    func begin(_ what: Measuring? = nil, with tools: ToolState) {
        look()
        let what = scale == nil ? .scale : what ?? .length
        if what != .scale { hide(false) }
        tools.measure(what)
    }

    /// The line along the known length is so long. False when that is no length.
    func know(_ length: Double, _ unit: MeasureUnit, with tools: ToolState) -> Bool {
        guard let known, let scale = Measure(points: known, are: length, unit) else { return false }
        things?.rescale(scale)
        drawing?.forgetKnown()
        begin(.length, with: tools)
        return true
    }

    /// The line was drawn along the wrong thing: another one is drawn in its place.
    func again() { drawing?.forgetKnown() }

    /// The unit of the chosen measurement, and of those to come.
    func tell(in unit: MeasureUnit) {
        guard let things else { return }
        if var scale = things.scale {
            scale.unit = unit
            things.store.setScale(scale, in: things.notebookID)
        }
        if var element = things.chosen?.element, var shape = element.shape, shape.measure != nil {
            shape.measure?.unit = unit
            element.kind = .shape(shape)
            things.restyle(element)
        }
        look()
    }

    func hide(_ hidden: Bool) {
        if hidden != self.hidden { things?.hideMeasures(hidden) }
        look()
    }

    /// The number of the chosen one, without its unit, for a calculation elsewhere.
    func copy() {
        guard let things, let element = things.chosen?.element, let number = element.shape?.number(in: element.frame) else { return }
        things.pasteboard.string = number
    }
}

extension ElementLayer {
    var scale: Measure? { store.notebook(notebookID)?.scale }

    /// There are measurements, and none is seen.
    var measuresHidden: Bool {
        let all = measuredPages.flatMap { elements(on: $0) }.compactMap(\.shape?.measure)
        return !all.isEmpty && all.allSatisfy { $0.hidden == true }
    }

    private var measuredPages: [UUID] { store.notebook(notebookID)?.pages.filter { $0.elementsRevision != nil }.map(\.id) ?? [] }

    /// Every measurement of the notebook, a page in the trash included, as `change` leaves it.
    private func changeMeasures(_ change: (UUID, inout Measure) -> Void) {
        letGo()
        for page in measuredPages {
            let old = elements(on: page), new = old.map { element in
                guard var shape = element.shape, var measure = shape.measure else { return element }
                change(element.id, &measure)
                shape.measure = measure
                var element = element
                element.kind = .shape(shape)
                return element
            }
            if new != old { write(new, on: page) }
        }
        underlay.refresh()
    }

    /// The scale of the notebook is set, and all that was measured in it is told by it: one step
    /// to take back, whatever pages they are on. `metres`: what each had, on the way back.
    func rescale(_ scale: Measure?, to metres: [UUID: Double]? = nil) {
        let was = self.scale
        var old: [UUID: Double] = [:]
        changeMeasures { id, measure in
            old[id] = measure.metres
            measure.metres = (metres == nil ? scale?.metres : metres?[id]) ?? measure.metres
        }
        store.setScale(scale, in: notebookID)
        history()?.registerUndo(withTarget: store) { [weak self] _ in self?.rescale(was, to: old) }
    }

    /// Kept with the notebook, and no step to take back: nothing that was measured changed.
    func hideMeasures(_ hidden: Bool) {
        changeMeasures { $1.hidden = hidden ? true : nil }
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }
}
