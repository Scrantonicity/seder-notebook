import PhotosUI
import SwiftUI

/// The screens about pictures and what is like them, over the page.
struct MediaSheets: ViewModifier {
    let canvas: CanvasHandle
    @State private var other: PhotosPickerItem?
    private var objects: PageObjects { canvas.objects }

    func body(content: Content) -> some View {
        content
            .sheet(item: Binding(get: { objects.media?.isSheet == true ? objects.media : nil }, set: { objects.media = $0 })) { sheet in
                switch sheet {
                case .look:
                    if let layer = objects.layer, let chosen = layer.chosen {
                        LookSheet(element: chosen.element, paper: layer.page(chosen.page)?.paperColor ?? .white, media: layer.underlay.media, settings: layer.settings) {
                            layer.change($0, on: chosen.page)
                        }
                    }
                case .order(let tray): TraySheet(tray: tray) { objects.layer?.bring($0) }
                case .link(let ask): LinkSheet(ask: ask) { await objects.layer?.add($0, leadingTo: $1, title: $2, for: ask) }
                case .sticker(let draft):
                    if let layer = objects.layer { StickerMaker(draft: draft, shelf: layer.store.stickers) { layer.keep($0) } }
                case .replace, .scan, .draw: EmptyView()
                }
            }
            .modifier(PageScan(canvas: canvas))
            .modifier(PictureMaker(isPresented: showing(.draw)) { url in
                // The file is the system's, and is gone soon after.
                let read = Result { try Data(contentsOf: url) }
                objects.layer?.bring([{ try read.get() }])
            })
            .overlay {
                if let url = objects.watching { WatchPanel(url: url) { objects.watching = nil } }
            }
            .overlay(alignment: .bottomLeading) {
                ZStack {
                    if let place = objects.stickers, let layer = objects.layer {
                        StickerPanel(shelf: layer.store.stickers, objects: objects, place: Binding(get: { place }, set: { objects.stickers = $0 })).padding(Space.s4)
                            .transition(Motion.opens(from: .bottomTrailing))
                    }
                }
                .animation(Motion.move, value: objects.stickers == nil)
            }
            .onChange(of: objects.media) { _, now in
                if now == nil { canvas.view?.showTools() }
            }
            .photosPicker(isPresented: showing(.replace), selection: $other, matching: .images)
            .onChange(of: other) { _, chosen in
                guard let chosen else { return }
                other = nil
                objects.layer?.replace {
                    guard let data = try await chosen.loadTransferable(type: Data.self) else { throw PictureError.unreadable }
                    return data
                }
            }
    }

    private func showing(_ screen: MediaSheet) -> Binding<Bool> {
        Binding(get: { objects.media == screen }, set: { if !$0, objects.media == screen { objects.media = nil } })
    }
}

private extension MediaSheet {
    /// The others are screens of the system.
    var isSheet: Bool { self != .replace && self != .scan && self != .draw }
}

/// How a picture looks: its words, its corners, the line on its edge and its colours. The file
/// is never changed, so there is always a way back to it.
struct LookSheet: View {
    let paper: PaperColor
    let media: URL?
    let settings: UserDefaults
    let keep: (PageElement) -> Void

    @State private var element: PageElement
    @State private var preview: UIImage?
    /// The corners every new picture has.
    @State private var usual: CGFloat

    init(element: PageElement, paper: PaperColor, media: URL?, settings: UserDefaults, keep: @escaping (PageElement) -> Void) {
        (self.paper, self.media, self.settings, self.keep) = (paper, media, settings, keep)
        _element = State(initialValue: element)
        _usual = State(initialValue: CGFloat(settings.double(forKey: PictureLook.cornerKey)))
    }

    var body: some View {
        BlockScreen(title: "עיצוב תמונה", action: "סיום", done: { keep(element) }) {
            VStack(spacing: 0) {
                ZStack {
                    Color.desk
                    if let preview { Image(uiImage: preview).resizable().scaledToFit().padding(Space.s4) }
                }
                .frame(height: Size.pictureLook)
                .accessibilityHidden(true)
                Form {
                    Section {
                        TextField("כיתוב מתחת לתמונה", text: caption).accessibilityIdentifier("look.caption")
                        Toggle("טקסט מוקלד עוקף את התמונה", isOn: part(\.wraps)).accessibilityIdentifier("look.wraps")
                    }
                    Section { corners }
                    Section { border }
                    Section { colours }
                    Section {
                        Button("חזרה לתמונה כמו שהייתה", icon: "arrow.uturn.backward") { element = element.asItCame }
                            .disabled(element.picture?.look == nil && element.picture?.crop == nil)
                            .accessibilityIdentifier("look.reset")
                    }
                }
            }
        }
        .task(id: element) {
            let made = await Self.picture(of: element, on: paper, media: media)
            if !Task.isCancelled { preview = made }
        }
    }

    // MARK: Its parts

    private var look: PictureLook { element.picture?.look ?? PictureLook() }

    private func part<Value>(_ path: WritableKeyPath<PictureLook, Value>) -> Binding<Value> {
        Binding(get: { look[keyPath: path] }, set: { new in element = element.dressed { $0[keyPath: path] = new } })
    }

    private var caption: Binding<String> {
        Binding(get: { look.caption ?? "" }, set: { new in element = element.dressed { $0.caption = new.isEmpty ? nil : new } })
    }

    @ViewBuilder private var corners: some View {
        Toggle("פינות מעוגלות", isOn: Binding(get: { look.corner > 0 }, set: { part(\.corner).wrappedValue = $0 ? Thing.pictureCorner : 0 }))
        if look.corner > 0 { dial("עיגול", part(\.corner), Thing.pictureCorners) }
        Button("כך גם בתמונות הבאות", icon: usual == look.corner ? "checkmark" : "square.on.square") {
            usual = look.corner
            settings.set(Double(usual), forKey: PictureLook.cornerKey)
        }
        .disabled(usual == look.corner)
    }

    @ViewBuilder private var border: some View {
        Toggle("מסגרת", isOn: Binding(get: { look.border != nil }, set: {
            part(\.border).wrappedValue = $0 ? PictureLook.Border(colour: TextBody.black, width: Thing.pictureBorder) : nil
        }))
        if let border = look.border {
            ColorPicker("צבע המסגרת", selection: Binding(get: { Color(ink: border.colour) }, set: { new in
                var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
                guard UIColor(new).getRed(&red, green: &green, blue: &blue, alpha: nil) else { return }
                part(\.border).wrappedValue = PictureLook.Border(colour: [red, green, blue, 1], width: border.width)
            }), supportsOpacity: false)
            dial("עובי", Binding(get: { border.width }, set: { part(\.border).wrappedValue = PictureLook.Border(colour: border.colour, width: $0) }), Thing.pictureBorders)
        }
    }

    @ViewBuilder private var colours: some View {
        Picker("מסנן", selection: part(\.filter)) {
            Text("בלי").tag(PictureLook.Filter?.none)
            ForEach(PictureLook.Filter.allCases, id: \.self) { Text($0.title).tag(PictureLook.Filter?.some($0)) }
        }
        dial("בהירות", part(\.brightness), -1...1)
        dial("ניגודיות", part(\.contrast), -1...1)
        dial("עוצמת הצבע", part(\.saturation), -1...1)
        dial("אטימות", part(\.opacity), 0.1...1)
    }

    private func dial(_ title: String, _ value: Binding<CGFloat>, _ range: ClosedRange<CGFloat>) -> some View {
        LabeledContent(title) {
            Slider(value: value, in: range) { Text(title) }.frame(minHeight: Size.control)
        }
    }

    /// Drawn as the page draws it, away from the main thread: a large photo's colours take a while.
    @concurrent private static func picture(of element: PageElement, on paper: PaperColor, media: URL?) async -> UIImage {
        var upright = element
        upright.angle = 0
        let format = UIGraphicsImageRendererFormat()
        var frame = element.frame
        frame.size.height += element.picture?.reach(in: frame) ?? 0
        format.scale = min(2, 2 * Size.pictureLook / max(frame.height, 1))
        return UIGraphicsImageRenderer(bounds: frame, format: format).image {
            PageImage.draw(upright, on: paper, media: media, in: $0.cgContext)
        }
    }
}

extension PictureLook.Filter {
    var title: String {
        switch self {
        case .vivid: "צבעים חזקים"
        case .warm: "חם"
        case .cool: "קר"
        case .faded: "דהוי"
        case .mono: "אפור"
        case .noir: "שחור לבן"
        case .document: "דף סרוק"
        }
    }
}
