import PencilKit
import SwiftUI
import UIKit

/// What an audience sees on an outside screen, by a cable or through the air: the student's page
/// and nothing around it. One for the whole app, as there is one audience.
@Observable
final class Showing {
    static let shared = Showing()

    /// An outside screen is there.
    private(set) var isConnected = false
    /// The notebook whose page is shown, by its canvas.
    private(set) var shown: ObjectIdentifier?
    /// The picture stays as it is while the student goes on.
    var holds = false {
        didSet { if !holds { stage?.showAll() } }
    }
    /// The iPad's whole screen instead, bars and all.
    var isWhole = UserDefaults.standard.bool(forKey: Showing.key) {
        didSet {
            UserDefaults.standard.set(isWhole, forKey: Self.key)
            window?.isHidden = isWhole
            if !isWhole { stage?.showAll() }
        }
    }

    static let key = "view.showsWhole"

    @ObservationIgnored private(set) weak var canvas: NotebookCanvasView?
    /// Those that are open, the one in use last.
    @ObservationIgnored private var open: [Weak] = []
    @ObservationIgnored private var stage: AudienceView?
    @ObservationIgnored private weak var window: UIWindow?

    private struct Weak { weak var view: NotebookCanvasView? }

    /// An outside screen came, with a place to draw on.
    func begin(on stage: AudienceView, in window: UIWindow? = nil) {
        (self.stage, self.window, holds) = (stage, window, false)
        window?.isHidden = isWhole
        isConnected = true
        show(canvas ?? open.last?.view)
    }

    func end() {
        canvas?.audience = nil
        (stage, window, holds, isConnected) = (nil, nil, false, false)
    }

    /// A notebook is in use. It is shown when none is: beside one that is shown it stays the
    /// student's own, until they choose to show it.
    func offer(_ view: NotebookCanvasView) {
        open.removeAll { $0.view == nil || $0.view === view }
        open.append(Weak(view: view))
        if canvas == nil { show(view) }
    }

    /// A notebook was closed. Another that is open takes its place, or an empty screen.
    func closed(_ view: NotebookCanvasView) {
        open.removeAll { $0.view == nil || $0.view === view }
        if canvas === view || canvas == nil { show(open.last?.view) }
    }

    func show(_ view: NotebookCanvasView?) {
        canvas?.audience = nil
        canvas = view
        shown = view.map(ObjectIdentifier.init)
        // Until there is a screen the canvas has nobody to tell, and writing costs what it did.
        guard let stage else { return }
        view?.audience = stage
        holds = false
        stage.page = view
        stage.showAll()
    }
}

/// The page as the audience sees it: the same part of the notebook that the student sees, as
/// large as the screen lets it be. A picture of the student's canvas, never one to write on.
/// The ruler, the lines that things snap to and the frame of what is chosen are not in it.
final class AudienceView: UIView, PKCanvasViewDelegate {
    let canvas = WritingWindowCanvas()
    /// The part of the notebook, in the middle of the screen.
    let sheet = UIView()
    private let underlay = PageUnderlay()
    private let tapes = TapeLayer()
    private let light = CALayer()
    weak var page: NotebookCanvasView?
    private var due: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .desk
        isUserInteractionEnabled = false
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.delegate = self
        canvas.isScrollEnabled = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        if #available(iOS 17.5, *) { canvas.maximumSupportedContentVersion = .ours }
        sheet.clipsToBounds = true
        for view in [underlay, canvas, tapes] { sheet.addSubview(view) }
        sheet.layer.addSublayer(light)
        addSubview(sheet)
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    override func layoutSubviews() {
        super.layoutSubviews()
        follow()
    }

    private var isStill: Bool { Showing.shared.holds || page == nil }

    /// Everything anew: another notebook, or the picture moves again.
    func showAll() {
        due?.cancel()
        sheet.isHidden = page == nil
        guard let page else {
            canvas.drawing = PKDrawing()
            underlay.show([], layout: NotebookLayout(pages: []))
            return tapes.show([])
        }
        let behind = page.behind
        (underlay.source, underlay.sourceURL, underlay.elements, underlay.media) = (behind.source, behind.sourceURL, behind.elements, behind.media)
        pagesChanged()
        canvas.drawing = page.paper.drawing
    }

    /// The student scrolled, zoomed or turned the iPad.
    func follow() {
        guard !isStill, let page, bounds.width > 0 else { return }
        let seen = page.visible
        guard seen.width > 0, seen.height > 0 else { return }
        let zoom = min(bounds.width / seen.width, bounds.height / seen.height)
        let size = CGSize(width: seen.width * zoom, height: seen.height * zoom)
        sheet.frame = CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        for view in [underlay, canvas, tapes] where view.frame != sheet.bounds { view.frame = sheet.bounds }
        if canvas.zoomScale != zoom {
            canvas.minimumZoomScale = min(canvas.minimumZoomScale, zoom)
            canvas.maximumZoomScale = max(canvas.maximumZoomScale, zoom)
            canvas.zoomScale = zoom
            (canvas.minimumZoomScale, canvas.maximumZoomScale) = (zoom, zoom)
        }
        let whole = page.layout.contentSize
        let content = CGSize(width: whole.width * zoom, height: whole.height * zoom)
        if canvas.contentSize != content { canvas.contentSize = content }
        let offset = CGPoint(x: seen.minX * zoom, y: seen.minY * zoom)
        canvas.contentOffset = offset
        // The paper's pictures are as sharp here as on the iPad, for the size they have here.
        underlay.sync(contentOffset: offset, zoomScale: zoom, fit: page.fit * zoom / page.paper.zoomScale)
        let layout = page.layout
        tapes.place(zoom: zoom) { point, id in
            let origin = layout.origin(of: id) ?? .zero
            return CGPoint(x: (origin.x + point.x) * zoom - offset.x, y: (origin.y + point.y) * zoom - offset.y)
        }
    }

    /// Pages came, went or changed, or something that lies on one did.
    func pagesChanged() {
        guard !isStill, let page else { return }
        overrideUserInterfaceStyle = page.traitCollection.userInterfaceStyle
        canvas.overrideUserInterfaceStyle = page.paper.overrideUserInterfaceStyle
        underlay.show(page.livePages, layout: page.layout)
        tapes.show(page.livePages.flatMap { sheet in
            page.things.shown(on: sheet.id).filter { $0.tape != nil }.map { (sheet.id, sheet.paperColor, $0) }
        })
        follow()
        inkChanged()
    }

    /// Strokes changed. They are taken a moment later, so that the pencil never waits for the
    /// audience.
    /// ponytail: the whole drawing is taken each time, as the writing window does; and a stroke
    /// is seen when the pencil lifts from it. Strokes of the page alone, if a long notebook lags.
    func inkChanged() {
        guard !isStill else { return }
        due?.cancel()
        due = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(60))) != nil, let self, !isStill, let page else { return }
            canvas.drawing = page.paper.drawing
        }
    }

    func canvasViewDidFinishRendering(_ canvasView: PKCanvasView) { canvas.rendered() }

    /// The light of the laser, as it is on the student's page.
    func shine(_ lights: [CALayer]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        light.sublayers = nil
        guard !isStill, let page, bounds.width > 0, page.paper.zoomScale > 0 else { return }
        // From the student's screen to this one.
        let zoom = canvas.zoomScale / page.paper.zoomScale
        let offset = page.paper.contentOffset
        let move = CGAffineTransform(translationX: offset.x * zoom - canvas.contentOffset.x, y: offset.y * zoom - canvas.contentOffset.y).scaledBy(x: zoom, y: zoom)
        light.setAffineTransform(.identity)
        light.anchorPoint = .zero
        light.frame = .zero
        light.setAffineTransform(move)
        for lit in lights where !lit.isHidden {
            let copy: CALayer
            if let lit = lit as? CAShapeLayer {
                let line = CAShapeLayer()
                (line.path, line.fillColor, line.strokeColor, line.lineWidth, line.lineCap, line.lineJoin)
                    = (lit.path, nil, lit.strokeColor, lit.lineWidth, .round, .round)
                copy = line
            } else {
                copy = CALayer()
                (copy.frame, copy.cornerRadius, copy.backgroundColor) = (lit.frame, lit.cornerRadius, lit.backgroundColor)
            }
            (copy.shadowColor, copy.shadowOpacity, copy.shadowRadius, copy.shadowOffset) = (lit.shadowColor, lit.shadowOpacity, lit.shadowRadius, .zero)
            light.addSublayer(copy)
        }
    }
}

/// The outside screen's own scene. Without it the system shows the iPad's screen there.
final class AudienceScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene), stage = AudienceView()
        let root = UIViewController()
        root.view = stage
        window.rootViewController = root
        self.window = window
        Showing.shared.begin(on: stage, in: window)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        Showing.shared.end()
        window = nil
    }
}

/// Gives an outside screen its scene, and every other window what SwiftUI gives it.
final class SceneChooser: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let made = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowExternalDisplayNonInteractive { made.delegateClass = AudienceScene.self }
        return made
    }
}

/// Over the page while an outside screen is there: what the audience sees, and the choices.
struct ShowingKey: View {
    let canvas: CanvasHandle
    @State private var showing = Showing.shared

    var body: some View {
        if showing.isConnected, let view = canvas.view {
            let isShown = showing.shown == ObjectIdentifier(view)
            let title = !isShown && !showing.isWhole ? "לא מוצג לקהל" : showing.holds ? "הקהל רואה תמונה קבועה" : "מוצג לקהל"
            Menu {
                Picker("מה רואים במסך הנוסף", selection: $showing.isWhole) {
                    Label("רק הדף", icon: "doc").tag(false)
                    Label("כל המסך", icon: "ipad.landscape").tag(true)
                }
                .pickerStyle(.inline)
                if !showing.isWhole {
                    if isShown {
                        Toggle("השארת התמונה כמו שהיא", icon: "pause", isOn: $showing.holds)
                    } else {
                        Button("הצגת המחברת הזו לקהל", icon: "rectangle.on.rectangle") { showing.show(view) }
                    }
                }
            } label: {
                Label(title, icon: isShown || showing.isWhole ? "tv" : "eye.slash")
                    .font(.app(.label, .medium))
                    .foregroundStyle(Color.text)
                    .padding(.horizontal, Space.s3)
                    .frame(minHeight: Size.control)
            }
            .modifier(BarBox())
            .fixedSize()
            .accessibilityIdentifier("notebook.showing")
        }
    }
}
