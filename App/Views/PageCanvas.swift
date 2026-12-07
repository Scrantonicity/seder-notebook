import PencilKit
import SwiftUI

/// One page: Apple's PencilKit canvas over our paper, with the system tool picker
/// (pen, pencil, marker, eraser, lasso, ruler, colours, undo and redo).
struct PageCanvas: UIViewRepresentable {
    let notebookID: UUID
    let page: Page
    let store: NotebookStore

    func makeUIView(context: Context) -> PageHostView {
        let host = PageHostView(store: store)
        host.show(notebook: notebookID, page: page)
        return host
    }

    func updateUIView(_ host: PageHostView, context: Context) {
        host.show(notebook: notebookID, page: page)
    }

    static func dismantleUIView(_ host: PageHostView, coordinator: ()) {
        host.flush()
    }
}

/// Owns the canvas, the paper behind it and the save cycle for the page on screen.
final class PageHostView: UIView, PKCanvasViewDelegate {
    private let store: NotebookStore
    private let canvas = PKCanvasView()
    private let paperView = PaperView()
    private let toolPicker = PKToolPicker()
    private var notebookID: UUID?
    private var pageID: UUID?
    private var fitScale: CGFloat = 0
    private var dirty = false
    private var saveTask: Task<Void, Never>?

    init(store: NotebookStore) {
        self.store = store
        super.init(frame: .zero)
        addSubview(paperView)
        addSubview(canvas)
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .default // the tool picker offers "draw with finger"
        canvas.alwaysBounceVertical = true
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.delegate = self
        toolPicker.addObserver(canvas)
        NotificationCenter.default.addObserver(self, selector: #selector(appWillResignActive),
                                               name: UIApplication.willResignActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    /// Shows `page`; saves the page that was on screen first.
    func show(notebook: UUID, page: Page) {
        paperView.paper = page.paper
        paperView.color = page.paperColor
        let style: UIUserInterfaceStyle = page.paperColor.isDark ? .dark : .light
        canvas.overrideUserInterfaceStyle = style // black ink reads as white on dark paper
        toolPicker.colorUserInterfaceStyle = style
        guard notebook != notebookID || page.id != pageID else { return }
        flush()
        notebookID = notebook
        pageID = page.id
        canvas.drawing = store.drawing(notebook: notebook, page: page.id)
        dirty = false
        canvas.contentOffset = .zero
    }

    /// Writes the page now if it changed since the last save.
    func flush() {
        saveTask?.cancel()
        guard dirty, let notebookID, let pageID else { return }
        store.save(canvas.drawing, notebook: notebookID, page: pageID)
        dirty = false
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            toolPicker.setVisible(false, forFirstResponder: canvas)
            return
        }
        toolPicker.setVisible(true, forFirstResponder: canvas)
        canvas.becomeFirstResponder()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        canvas.frame = bounds
        paperView.frame = bounds
        guard bounds.width > 0 else { return }
        // The page fills the width at the smallest zoom; zoom in up to 8x for small writing.
        let scale = bounds.width / PageGeometry.size.width
        if scale != fitScale {
            fitScale = scale
            canvas.minimumZoomScale = scale
            canvas.maximumZoomScale = scale * 8
            canvas.zoomScale = scale
            updateContentSize()
        }
        syncPaper()
    }

    private func updateContentSize() {
        canvas.contentSize = CGSize(width: PageGeometry.size.width * canvas.zoomScale,
                                    height: PageGeometry.size.height * canvas.zoomScale)
    }

    private func syncPaper() {
        paperView.zoomScale = canvas.zoomScale
        paperView.contentOffset = canvas.contentOffset
    }

    // MARK: PKCanvasViewDelegate

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        dirty = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateContentSize()
        syncPaper()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        syncPaper()
    }

    @objc private func appWillResignActive() {
        flush()
    }
}
