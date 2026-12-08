import PencilKit
import SwiftUI

/// The whole notebook as one sheet to scroll: Apple's PencilKit canvas over the pages' paper,
/// with the system tool picker (pen, pencil, marker, eraser, lasso, ruler, colours, undo and redo).
struct NotebookCanvas: UIViewRepresentable {
    let store: NotebookStore
    let notebookID: UUID
    /// The notebook's live pages. The canvas reads them from the store; they are here so that
    /// a change to them is what makes SwiftUI call `updateUIView`.
    let pages: [Page]
    let handle: CanvasHandle
    /// Only the page: the pen tools are put away, as the bars around the canvas are.
    var focused = false
    /// A tap with four fingers asks for the bars and the pen tools to go, or to come back.
    var onFocusTap: () -> Void = {}
    let onCurrentPageChange: (UUID) -> Void

    func makeUIView(context: Context) -> NotebookCanvasView {
        let view = NotebookCanvasView(store: store, notebookID: notebookID)
        handle.view = view
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: NotebookCanvasView, context: Context) {
        view.onCurrentPageChange = onCurrentPageChange
        view.onFocusTap = onFocusTap
        view.toolsAway = focused
        view.reload()
    }

    static func dismantleUIView(_ view: NotebookCanvasView, coordinator: ()) {
        view.leave()
    }
}

/// When ink that changed is written. A pause in the writing is the moment for it, so a change
/// waits `pause` for the next one. Someone who writes without a pause would then have nothing
/// on disk, so no change waits more than `longest` from the first one not yet written.
enum SaveTiming {
    static let pause: Duration = .milliseconds(400)
    static let longest: Duration = .milliseconds(600)

    /// How long the save waits from now, when the oldest unwritten change was made `waited` ago.
    static func wait(alreadyWaited waited: Duration) -> Duration {
        max(.zero, min(pause, longest - waited))
    }
}

/// How the screen around the canvas reaches it: `flush()` before a store call that reads ink
/// from disk or changes the pages, `scroll(to:animated:)` for a jump.
final class CanvasHandle {
    weak var view: NotebookCanvasView?
}

/// Owns the one canvas of a notebook, the pages behind it and the save cycle.
/// In the canvas the pages are stacked in one space (`NotebookLayout`); on disk each page
/// keeps its own ink (`StrokeSplitter`, `InkLedger`).
/// ponytail: opening reads the ink of every page, a file each, on the main thread; if a long
/// notebook is slow to open, read the pages around `lastPage` first and the rest after.
final class NotebookCanvasView: UIView, PKCanvasViewDelegate {
    /// Called with the page the student is on, each time it changes.
    var onCurrentPageChange: ((UUID) -> Void)?
    /// Called when four fingers tap the page.
    var onFocusTap: (() -> Void)?
    /// Only the page: the pen tools stay away until this is false again.
    var toolsAway = false {
        didSet { if toolsAway != oldValue { showTools() } }
    }

    private let store: NotebookStore
    private let notebookID: UUID
    private let canvas = PKCanvasView()
    private let underlay = PageUnderlay()
    private let toolPicker = PKToolPicker()
    private let zoomPill = UILabel()
    private var pages: [Page] = []
    private var ledger = InkLedger(layout: NotebookLayout(pages: []))
    private var current: UUID?
    /// The page to show once the view has a size.
    private var openAt: UUID?
    private var fitScale: CGFloat = 0
    /// True while a change of width sets the zoom and then the scroll offset: the positions
    /// in between are not where the student is.
    private var settling = false
    private var dirty = false
    /// The save that waits for a pause in the writing, when there is one.
    private(set) var saveTask: Task<Void, Never>?
    /// When that save's wait is over. Nil when no save waits.
    private var saveDue: ContinuousClock.Instant?
    /// How the canvas waits before it saves, and what time it is. Values, so that a test can
    /// let the time pass without waiting for it; the app leaves them as they are.
    var wait: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    var now: @MainActor () -> ContinuousClock.Instant = { .now }
    /// When the oldest change that has not been handed to the store was made.
    private var unsavedSince: ContinuousClock.Instant?

    init(store: NotebookStore, notebookID: UUID) {
        self.store = store
        self.notebookID = notebookID
        super.init(frame: .zero)
        underlay.source = { [store, notebookID] in store.sourceDocument(notebook: notebookID, source: $0) }
        underlay.sourceURL = { [store, notebookID] in store.sourceURL(notebook: notebookID, source: $0) }
        underlay.elements = { [store, notebookID] in store.elements(notebook: notebookID, page: $0) }
        underlay.media = store.mediaFolder(notebookID)
        addSubview(underlay)
        addSubview(canvas)
        // The desk, where the paper is not for a moment: see `hostUnderlay`.
        backgroundColor = .desk
        // The underlay is put inside the canvas, whose look follows the paper (`applyStyle`); its own stays the screen's.
        underlay.overrideUserInterfaceStyle = traitCollection.userInterfaceStyle
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _: UITraitCollection) in
            self.underlay.overrideUserInterfaceStyle = self.traitCollection.userInterfaceStyle
        }
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        applyInputSettings()
        if Launch.isUITest {
            // A UI test reads the number of strokes from outside.
            canvas.isAccessibilityElement = true
            canvas.accessibilityIdentifier = "canvas"
        }
        canvas.alwaysBounceVertical = true
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.delegate = self
        toolPicker.showsDrawingPolicyControls = false // one switch for finger writing: the app's own
        toolPicker.addObserver(canvas)
        // Ink that carries the angle of a pencil rolled between the fingers. A later system may
        // know newer inks: raise this only with a build that was tried with them.
        if #available(iOS 17.5, *) {
            canvas.maximumSupportedContentVersion = .version3
            toolPicker.maximumSupportedContentVersion = .version3
        }
        // Taps of fingers only, so a pencil resting on the page is never one of them:
        // two take back a stroke, three put it back, four leave only the page.
        for (fingers, action) in [(2, #selector(twoFingerTap)), (3, #selector(threeFingerTap)), (4, #selector(fourFingerTap))] {
            let tap = UITapGestureRecognizer(target: self, action: action)
            tap.numberOfTouchesRequired = fingers
            tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            canvas.addGestureRecognizer(tap)
        }
        zoomPill.font = .app(.label, .medium)
        zoomPill.textColor = .text
        zoomPill.textAlignment = .center
        zoomPill.backgroundColor = .systemBackground
        zoomPill.layer.cornerRadius = Radius.surface
        zoomPill.layer.masksToBounds = true
        zoomPill.layer.borderWidth = 1
        zoomPill.layer.borderColor = UIColor.edge.cgColor
        zoomPill.alpha = 0
        zoomPill.isAccessibilityElement = false
        addSubview(zoomPill)
        NotificationCenter.default.addObserver(self, selector: #selector(leave),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(leave),
                                               name: UIScene.didEnterBackgroundNotification, object: nil)
        // Opens on the page the student left.
        let live = store.notebook(notebookID)?.livePages ?? []
        let last = store.notebook(notebookID)?.lastPage
        current = live.first { $0.id == last }?.id ?? live.first?.id
        openAt = current
        reload()
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    /// Brings the canvas up to date with the notebook's live pages. When their order, number
    /// or sizes changed, the ink is first written with the layout it was drawn in, then laid
    /// out again in the new one.
    func reload() {
        let pages = store.notebook(notebookID)?.livePages ?? []
        let layout = NotebookLayout(pages: pages)
        if layout != ledger.layout {
            flush()
            let old = ledger.layout
            // Ink of this notebook is not on disk yet. Keep the canvas as it is; the save that
            // goes through changes the notebook, and that brings us back here.
            guard old.slots.isEmpty || !store.hasUnsaved(in: notebookID) else { return }
            var added: [UUID: PKDrawing] = [:]
            for id in layout.ids where old.frame(of: id) == nil {
                added[id] = store.drawing(notebook: notebookID, page: id)
            }
            // Where the student is, measured from the top of the page they are on.
            let zoom = canvas.zoomScale
            let top = canvas.contentOffset.y / zoom
            let pageTop = current.flatMap { old.frame(of: $0) }?.minY
            if ledger.fits(layout), added.values.allSatisfy({ $0.strokes.isEmpty }) {
                // No page with ink moved (pages added at the end, say): the drawing stays,
                // and with it the undo history and a stroke in mid-air.
                ledger.move(to: layout)
            } else {
                let drawings = ledger.split(canvas.drawing).merging(added) { _, fromDisk in fromDisk }
                canvas.drawing = StrokeSplitter.merge(drawings, layout: layout)
                ledger = InkLedger(drawings, layout: layout, canvas: canvas.drawing)
                // Undo would put strokes back where their pages no longer are.
                canvas.undoManager?.removeAllActions()
            }
            updateContentSize()
            if fitScale > 0 {
                var newTop = top
                if let pageTop, let frame = current.flatMap({ layout.frame(of: $0) }) {
                    newTop = frame.minY + top - pageTop
                }
                canvas.contentOffset.y = layout.clampedY(newTop, zoom: zoom, viewportHeight: canvas.bounds.height)
            }
        }
        self.pages = pages
        canvas.isUserInteractionEnabled = !pages.isEmpty // no page, nothing to write on
        underlay.show(pages, layout: layout)
        syncUnderlay()
        updateCurrentPage()
        applyStyle()
        reportStrokes()
    }

    private func reportStrokes() {
        if Launch.isUITest { canvas.accessibilityValue = "strokes: \(canvas.drawing.strokes.count)" }
    }

    /// Brings the pen tools back after a screen that covered the canvas took them away.
    /// In focus they stay away, and the canvas still takes the pencil. What the student chose
    /// in the settings meanwhile holds from here.
    func showTools() {
        applyInputSettings()
        toolPicker.setVisible(!toolsAway, forFirstResponder: canvas)
        canvas.becomeFirstResponder()
    }

    /// The colour the pen writes in now; nil for a tool that has none (the eraser, the lasso).
    var inkColor: UIColor? {
        (toolPicker.selectedTool as? PKInkingTool)?.color
    }

    /// A UI test has no pencil: there a finger always writes.
    private func applyInputSettings() {
        canvas.drawingPolicy = InputSettings.drawingPolicy(
            fingerDraws: Launch.isUITest || InputSettings.isOn(InputSettings.fingerDraws))
    }

    @objc private func twoFingerTap() {
        if InputSettings.isOn(InputSettings.twoFingerUndo) { canvas.undoManager?.undo() }
    }

    @objc private func threeFingerTap() {
        if InputSettings.isOn(InputSettings.threeFingerRedo) { canvas.undoManager?.redo() }
    }

    @objc private func fourFingerTap() {
        onFocusTap?()
    }

    /// Gives the store the pages whose ink changed since it last had them. The store writes
    /// them; a page it cannot write it keeps, shows as not saved, and tries again every few
    /// seconds, also after this view is gone.
    func flush() {
        saveTask?.cancel()
        saveDue = nil
        unsavedSince = nil
        let changes = dirty ? ledger.changed(in: canvas.drawing) : []
        dirty = false
        for change in changes {
            store.save(change.drawing, notebook: notebookID, page: change.page)
            ledger.didSave(change) // the store has it from here, on disk or on its way
        }
        // Nothing new, but the student is leaving or asked: one more try for what still waits.
        if changes.isEmpty { store.retryFailedSaves() }
        store.inkSettled()
    }

    private func save(after delay: Duration) {
        // A save whose wait is over is on its way and takes this change with it. Put off for a
        // new wait, it could be held back for as long as changes keep coming before its turn.
        if let saveDue, saveDue <= now() { return }
        saveTask?.cancel()
        saveDue = now() + delay
        saveTask = Task { [weak self, wait] in
            // A wait that was cut short is not over: the next change, or a save, came first.
            guard (try? await wait(delay)) != nil, !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Scrolls to `page`, so that it becomes the current page.
    func scroll(to page: UUID, animated: Bool) {
        reload()
        guard fitScale > 0 else {
            openAt = page
            return
        }
        guard let y = ledger.layout.scrollY(for: page, zoom: canvas.zoomScale, viewportHeight: canvas.bounds.height) else { return }
        canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: y), animated: animated)
    }

    /// The student is going away (another app, the home screen, back to the library):
    /// everything is written now, with the page to open on next time.
    @objc func leave() {
        flush()
        rememberPage()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            toolPicker.setVisible(false, forFirstResponder: canvas)
            return
        }
        showTools()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let grown = bounds.height - canvas.frame.height
        canvas.frame = bounds
        zoomPill.center = CGPoint(x: bounds.midX, y: 42)
        guard bounds.width > 0 else { return }
        // At the smallest zoom the page is whole, with the desk showing at both its sides;
        // zoom in up to 8x for small writing. The desk is the canvas' own margin, so it also
        // stays at the page's edges when the page is larger than the screen.
        let layout = ledger.layout
        let side = PageLayout.margin(in: bounds.width)
        let scale = (bounds.width - 2 * side) / layout.contentSize.width
        if canvas.contentInset.left != side {
            canvas.contentInset = UIEdgeInsets(top: 0, left: side, bottom: 0, right: side)
        }
        if scale != fitScale {
            let top = canvas.contentOffset.y / canvas.zoomScale
            fitScale = scale
            settling = true
            canvas.minimumZoomScale = scale
            canvas.maximumZoomScale = scale * 8
            canvas.zoomScale = scale
            updateContentSize()
            canvas.contentOffset.x = -side
            if let page = openAt {
                openAt = nil
                scroll(to: page, animated: false)
            } else {
                // The screen turned or the window changed width: stay at the same place in the notebook.
                canvas.contentOffset = CGPoint(x: -side, y: layout.clampedY(top, zoom: scale, viewportHeight: bounds.height))
            }
            settling = false
        } else if grown != 0 {
            // Same width, another height: the bar above the canvas went away or came back, so
            // the canvas' top edge moved. The page stays where it is on the screen.
            let zoom = canvas.zoomScale
            canvas.contentOffset.y = layout.clampedY((canvas.contentOffset.y - grown) / zoom, zoom: zoom, viewportHeight: bounds.height)
        }
        syncUnderlay()
        updateCurrentPage()
    }

    private func updateContentSize() {
        let size = ledger.layout.contentSize
        canvas.contentSize = CGSize(width: size.width * canvas.zoomScale, height: size.height * canvas.zoomScale)
    }

    private func syncUnderlay() {
        hostUnderlay()
        underlay.sync(contentOffset: canvas.contentOffset, zoomScale: canvas.zoomScale, fit: fitScale)
    }

    /// Keeps the paper inside the view the canvas zooms, under the ink, the size of the screen
    /// and over the part of the notebook that is on screen.
    ///
    /// The scroll view moves that view by itself when a pinch is let go past a zoom limit or
    /// past the page's edge: it animates the spring back and reports only where it ends. Paper
    /// moved from those reports alone was at the end at once, and the ink arrived a fifth of a
    /// second later. Inside the view, the paper is carried by the same animation as the ink.
    /// PencilKit does not name that view: it is the canvas' subview as large as the notebook.
    /// Where none is found the paper stays behind the canvas, as it was.
    /// ponytail: through the spring back from below the smallest zoom the paper covers what
    /// it will cover at the end, so pages at the rim of the screen show as desk for that
    /// moment; make the underlay larger than the screen if that is seen.
    private func hostUnderlay() {
        let zoom = canvas.zoomScale
        if underlay.superview?.superview !== canvas {
            let content = canvas.contentSize
            let zooming = zoom > 0 && content.width > 0 && content.height > 0 ? canvas.subviews.first {
                $0.frame.origin == .zero && abs($0.frame.width - content.width) < 1 && abs($0.frame.height - content.height) < 1
                    && abs($0.transform.a - zoom) < 0.001
            } : nil
            if let zooming {
                zooming.insertSubview(underlay, at: 0)
            } else if underlay.superview !== self {
                insertSubview(underlay, at: 0)
            }
        }
        // Not as part of the scroll view's animation, when this is called from inside one: the
        // view the paper is in already makes that move.
        UIView.performWithoutAnimation {
            guard let zooming = underlay.superview, zooming !== self, zoom > 0 else {
                underlay.transform = .identity
                underlay.frame = bounds
                return
            }
            if zooming.subviews.first !== underlay { zooming.sendSubviewToBack(underlay) } // paper over ink would hide it
            let screen = canvas.bounds
            underlay.bounds.size = screen.size
            underlay.transform = CGAffineTransform(scaleX: 1 / zoom, y: 1 / zoom)
            underlay.center = CGPoint(x: screen.midX / zoom, y: screen.midY / zoom)
        }
    }

    private func updateCurrentPage() {
        let zoom = canvas.zoomScale
        guard fitScale > 0, zoom > 0, !settling else { return }
        let visible = CGRect(x: canvas.contentOffset.x / zoom, y: canvas.contentOffset.y / zoom,
                             width: canvas.bounds.width / zoom, height: canvas.bounds.height / zoom)
        guard let page = ledger.layout.currentPage(visible: visible), page != current else { return }
        current = page
        applyStyle()
        // Not from inside a layout pass: the listener changes SwiftUI state.
        Task { [weak self] in
            self?.onCurrentPageChange?(page)
        }
    }

    /// PencilKit has one appearance for the whole canvas, so it follows the page the student
    /// is on: on dark paper black ink reads as white. A notebook is dark or light as a whole
    /// (`NotebookStore.setPaper`), so every page's ink reads on its own paper.
    private func applyStyle() {
        let dark = pages.first { $0.id == current }?.paperColor.isDark ?? false
        let style: UIUserInterfaceStyle = dark ? .dark : .light
        guard canvas.overrideUserInterfaceStyle != style else { return }
        canvas.overrideUserInterfaceStyle = style
        toolPicker.colorUserInterfaceStyle = style
    }

    private func rememberPage() {
        if let current { store.setLastPage(current, in: notebookID) }
    }

    // MARK: PKCanvasViewDelegate

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        dirty = true
        reportStrokes()
        store.inkChanged()
        let now = now()
        let since = unsavedSince ?? now
        unsavedSince = since
        save(after: SaveTiming.wait(alreadyWaited: now - since))
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateContentSize()
        syncUnderlay()
        updateCurrentPage()
        // The zoom is said only while the student pinches.
        guard scrollView.isZooming else { return }
        let words = Words.zoom(scrollView.zoomScale, fit: fitScale)
        if zoomPill.text != words {
            zoomPill.text = words
            zoomPill.bounds.size = CGSize(width: zoomPill.intrinsicContentSize.width + 32, height: Size.control)
        }
        zoomPill.layer.removeAllAnimations()
        zoomPill.alpha = 1
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        UIView.animate(withDuration: 0.25, delay: 0.6, options: .beginFromCurrentState) { self.zoomPill.alpha = 0 }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        syncUnderlay()
        updateCurrentPage()
    }

    // The page to open on next time is written when scrolling comes to rest, not on every
    // page that passes by: each write is the whole index.
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        rememberPage()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { rememberPage() }
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        rememberPage()
    }
}
