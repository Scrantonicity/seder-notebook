import LinkPresentation
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// A site as it is seen inside the app.
@Observable
final class Site: NSObject, WKNavigationDelegate {
    @ObservationIgnored let view: WKWebView
    private(set) var isLoading = false
    private(set) var failed = false

    override init() {
        let settings = WKWebViewConfiguration()
        settings.allowsInlineMediaPlayback = true
        view = WKWebView(frame: .zero, configuration: settings)
        super.init()
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = true
    }

    func open(_ url: URL) {
        (isLoading, failed) = (true, false)
        view.load(URLRequest(url: url))
    }

    /// Nothing is heard once its screen has gone.
    func close() {
        view.stopLoading()
        view.loadHTMLString("", baseURL: nil)
    }

    /// The part of it that is on screen.
    func picture() async throws -> Data {
        guard let data = try await view.takeSnapshot(configuration: nil).pngData() else { throw PictureError.unreadable }
        return data
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { isLoading = false }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { stopped(by: error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { stopped(by: error) }

    private func stopped(by error: any Error) {
        // Another address was opened meanwhile: that is no failure.
        if (error as NSError).code == NSURLErrorCancelled { return }
        (isLoading, failed) = (false, true)
    }
}

struct SiteView: UIViewRepresentable {
    let site: Site
    func makeUIView(context: Context) -> WKWebView { site.view }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// What a link says of itself.
nonisolated struct LinkCard: Sendable {
    var title: String?
    var picture: Data?
    var isVideo = false

    /// Nothing is said when there is no network, or the site says nothing.
    static func about(_ url: URL) async -> LinkCard {
        await withCheckedContinuation { done in
            let provider = LPMetadataProvider()
            provider.timeout = 15
            provider.startFetchingMetadata(for: url) { about, _ in
                withExtendedLifetime(provider) {}
                let title = about?.title, isVideo = about?.remoteVideoURL != nil || WebLink.isVideo(url)
                guard let picture = about?.imageProvider else { return done.resume(returning: LinkCard(title: title, isVideo: isVideo)) }
                _ = picture.loadDataRepresentation(for: .image) { data, _ in
                    done.resume(returning: LinkCard(title: title, picture: data, isVideo: isVideo))
                }
            }
        }
    }

    /// The card as a picture of the page: the link's own picture, with the sign of a video on one
    /// that plays, and a plain ground where it has none.
    func drawn() -> Data? {
        let own = picture.flatMap(UIImage.init(data:))
        let most: CGFloat = 1200
        let size = own.map { image in
            let part = min(1, most / max(image.size.width, image.size.height, 1))
            return CGSize(width: max(1, image.size.width * part), height: max(1, image.size.height * part))
        } ?? CGSize(width: most, height: most * 9 / 16)
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, true)
        let box = CGRect(origin: .zero, size: size)
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.88) { ctx in
            (own == nil ? UIColor(white: 0.9, alpha: 1) : .white).setFill()
            ctx.fill(box)
            own?.draw(in: box)
            let side = min(size.width, size.height) * 0.26
            let middle = CGRect(x: box.midX - side / 2, y: box.midY - side / 2, width: side, height: side)
            if isVideo {
                UIColor.black.withAlphaComponent(0.62).setFill()
                UIBezierPath(ovalIn: middle).fill()
                let mark = UIBezierPath()
                mark.move(to: CGPoint(x: middle.minX + side * 0.38, y: middle.minY + side * 0.28))
                mark.addLine(to: CGPoint(x: middle.minX + side * 0.38, y: middle.minY + side * 0.72))
                mark.addLine(to: CGPoint(x: middle.minX + side * 0.74, y: middle.midY))
                mark.close()
                UIColor.white.setFill()
                mark.fill()
            } else if own == nil, let sign = UIImage(systemName: "link", withConfiguration: UIImage.SymbolConfiguration(pointSize: side)) {
                let sign = sign.withTintColor(UIColor(white: 0.45, alpha: 1), renderingMode: .alwaysOriginal)
                sign.draw(at: CGPoint(x: box.midX - sign.size.width / 2, y: box.midY - sign.size.height / 2))
            }
        }
    }
}

/// An address, and what of it goes to the page: the part of the site that is seen here, or a
/// card with its picture and its name. Either opens the link from the page.
struct LinkSheet: View {
    enum Part { case site, card }

    let ask: LinkAsk
    let add: (Data, URL, String) async -> Void

    @State private var typed: String
    @State private var url: URL?
    @State private var isWrong = false
    @State private var part = Part.site
    @State private var site = Site()
    @State private var card: LinkCard?
    @State private var drawn: Data?
    @State private var title: String
    /// The name the link gave itself: one the student wrote is not written over.
    @State private var given: String?
    @State private var adding = false
    @Environment(\.dismiss) private var dismiss

    init(ask: LinkAsk, add: @escaping (Data, URL, String) async -> Void) {
        (self.ask, self.add) = (ask, add)
        _typed = State(initialValue: ask.url?.absoluteString ?? "")
        _title = State(initialValue: ask.changing?.element.picture?.look?.caption ?? "")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: Space.s3) {
                address
                if url != nil {
                    Picker("מה נכנס לדף", selection: $part) {
                        Text("קטע מהאתר").tag(Part.site)
                        Text("כרטיס עם קישור").tag(Part.card)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("link.part")
                    preview
                    TextField("שם שיופיע מתחת", text: $title)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("link.title")
                } else {
                    ContentUnavailableView("קישור לאתר או לסרטון", systemImage: "link", description: Text("כותבים או מדביקים כתובת, ובוחרים מה ייכנס לדף."))
                }
            }
            .padding(Space.s4)
            .navigationTitle(ask.changing == nil ? "קישור" : "שינוי הקישור")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("ביטול") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(ask.changing == nil ? "הוספה" : "שמירה", action: put)
                        .disabled(url == nil || adding || !isReady)
                        .accessibilityIdentifier("link.done")
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .pageSheet()
        .onAppear { if ask.url != nil { go() } }
        .onDisappear { site.close() }
        .task(id: url) {
            guard let url else { return }
            (card, drawn) = (nil, nil)
            let about = await LinkCard.about(url)
            guard !Task.isCancelled else { return }
            card = about
            if about.isVideo { part = .card }
            if title.isEmpty || title == given { title = about.title ?? url.host() ?? "" }
            given = title
            drawn = await Self.draw(about)
        }
    }

    private var isReady: Bool { part == .card ? drawn != nil : !site.isLoading && !site.failed }

    private var address: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s2) {
                TextField("כתובת", text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit(go)
                    .accessibilityIdentifier("link.address")
                Button("הצגה", action: go).frame(minHeight: Size.control).disabled(typed.isEmpty)
            }
            if isWrong { Text("זו לא כתובת של אתר.").font(.app(.note)).foregroundStyle(Color.danger) }
        }
    }

    @ViewBuilder private var preview: some View {
        switch part {
        case .site:
            VStack(spacing: Space.s2) {
                ZStack {
                    SiteView(site: site)
                    if site.isLoading { ProgressView() }
                    if site.failed { ContentUnavailableView("האתר לא נפתח", systemImage: "wifi.slash", description: Text("אפשר להוסיף כרטיס עם הקישור.")).background(Color.desk) }
                }
                .clipShape(.rect(cornerRadius: Radius.small))
                Text("גוללים ומגדילים. מה שרואים כאן הוא מה שייכנס לדף.").font(.app(.note)).foregroundStyle(Color.text2)
            }
        case .card:
            ZStack {
                Color.desk
                if let image = drawn.flatMap(UIImage.init(data:)) {
                    Image(uiImage: image).resizable().scaledToFit().padding(Space.s4).accessibilityLabel(title)
                } else {
                    ProgressView()
                }
            }
            .clipShape(.rect(cornerRadius: Radius.small))
        }
    }

    private func go() {
        guard let new = WebLink.url(typed: typed) else {
            isWrong = true
            return
        }
        isWrong = false
        site.open(new)
        url = new
        if WebLink.isVideo(new) { part = .card }
    }

    private func put() {
        guard let url else { return }
        adding = true
        Task {
            defer { adding = false }
            // Where the student went from there is what they see, and what it opens.
            let seen = part == .site ? site.view.url.flatMap { WebLink.url(typed: $0.absoluteString) } ?? url : url
            guard let data = part == .card ? drawn : try? await site.picture() else { return }
            await add(data, seen, title)
            dismiss()
        }
    }

    @concurrent private static func draw(_ card: LinkCard) async -> Data? { card.drawn() }
}

/// A video beside the page: it plays while the student writes, and is dragged out of the way.
struct WatchPanel: View {
    let url: URL
    let close: () -> Void
    @State private var site = Site()
    @State private var isLarge = false
    @State private var moved = CGSize.zero
    @GestureState private var moving = CGSize.zero
    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { room in
            let most = CGSize(width: room.size.width - 2 * Space.s4, height: room.size.height - 2 * Space.s4)
            let wanted = isLarge ? Size.watchLarge : Size.watch
            let size = CGSize(width: min(wanted.width, most.width), height: min(wanted.height, most.height))
            VStack(spacing: 0) {
                head.gesture(DragGesture(coordinateSpace: .global).updating($moving) { drag, now, _ in now = drag.translation }.onEnded {
                    moved = within(CGSize(width: moved.width + $0.translation.width, height: moved.height + $0.translation.height), size, most)
                })
                ZStack {
                    SiteView(site: site)
                    if site.failed { Text("הסרטון לא נפתח. צריך חיבור לאינטרנט.").font(.app(.label)).foregroundStyle(Color.text2).padding(Space.s4) }
                }
            }
            .frame(width: size.width, height: size.height)
            .background(Color(.systemBackground))
            .clipShape(.rect(cornerRadius: Radius.surface))
            .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
            .modifier(Lifted())
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(Space.s4)
            .offset(within(CGSize(width: moved.width + moving.width, height: moved.height + moving.height), size, most))
        }
        .environment(\.layoutDirection, .rightToLeft)
        .task(id: url) { site.open(url) }
        .onDisappear { site.close() }
        .accessibilityIdentifier("watch")
    }

    private var head: some View {
        HStack(spacing: 0) {
            key("סגירת הסרטון", "xmark", close)
            Image(systemName: "line.3.horizontal").foregroundStyle(Color.text3).frame(maxWidth: .infinity).accessibilityHidden(true)
            key(isLarge ? "הקטנה" : "הגדלה", isLarge ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") { isLarge.toggle() }
            key("פתיחה בדפדפן", "safari") { openURL(url) }
        }
        .contentShape(Rectangle())
    }

    private func key(_ title: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).frame(width: Size.control, height: Size.control).contentShape(Rectangle()) }
            .buttonStyle(PressStyle())
            .foregroundStyle(Color.text)
            .accessibilityLabel(title)
    }

    /// All of it stays on the screen. It starts in the bottom corner that ends a Hebrew line, the left.
    private func within(_ offset: CGSize, _ size: CGSize, _ most: CGSize) -> CGSize {
        CGSize(width: min(max(offset.width, 0), max(0, most.width - size.width)), height: max(min(offset.height, 0), min(0, size.height - most.height)))
    }
}
