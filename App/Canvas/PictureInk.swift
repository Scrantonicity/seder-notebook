import AVFoundation
import PencilKit
import UIKit

/// A picture of writing that becomes ink: a page of paper, a board, a drawing. Found on the iPad.
nonisolated enum PictureInk {
    /// A line of the picture, in the points of its page.
    typealias Line = InkTracing.Line

    /// Enough to tell a thin pencil line from its paper, and no more than a moment's work.
    private static let longestSide: CGFloat = 1600
    /// Thinner than this is hard to see on a page, whatever the picture had.
    private static let thinnest: CGFloat = 1.2

    /// The lines of a picture on its page, as it looks there: cut, turned over, in its colours.
    @concurrent static func lines(of element: PageElement, media: URL) async -> [Line] {
        guard var picture = element.picture else { return [] }
        // The words under it and the line around it are not writing.
        picture.look?.caption = nil
        picture.look?.border = nil
        let shown = picture
        return trace(element.frame.size) { shown.draw(in: $0, media: media, paper: .white, on: $1) }.map { line in
            var line = line
            line.points = line.points.map { ElementGeometry.place(x: $0.x * 2 - 1, y: $0.y * 2 - 1, of: element) }
            return line
        }
    }

    /// The lines of a scanned page, laid over a page of the notebook.
    @concurrent static func lines(of image: UIImage, on page: CGSize) async -> [Line] {
        let frame = AVMakeRect(aspectRatio: image.size, insideRect: CGRect(origin: .zero, size: page))
        return trace(frame.size) { place, _ in image.draw(in: place) }.map { line in
            var line = line
            line.points = line.points.map { CGPoint(x: frame.minX + $0.x * frame.width, y: frame.minY + $0.y * frame.height) }
            return line
        }
    }

    /// What `draw` draws, as lines: their places are parts of the whole (0 to 1), their width in points.
    private static func trace(_ size: CGSize, _ draw: (CGRect, CGContext) -> Void) -> [Line] {
        guard size.width >= 1, size.height >= 1 else { return [] }
        let scale = longestSide / max(size.width, size.height)
        let (width, height) = (max(8, Int(size.width * scale)), max(8, Int(size.height * scale)))
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(whole)
        // Upright, as everything of the page is drawn.
        ctx.translateBy(x: 0, y: whole.height)
        ctx.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(ctx)
        draw(whole, ctx)
        UIGraphicsPopContext()
        guard let data = ctx.data else { return [] }
        let pixels = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
        return InkTracing.lines(in: pixels, width: width, height: height).map { line in
            Line(points: line.points.map { CGPoint(x: $0.x / whole.width, y: $0.y / whole.height) }, width: max(thinnest, line.width / scale), colour: line.colour)
        }
    }

    /// The lines as strokes of the pen, `origin` being where their page lies on the canvas. Each has a
    /// moment of its own, as strokes that were written: strokes of one moment are the dashes of one line.
    static func strokes(_ lines: [Line], from origin: CGPoint) -> [PKStroke] {
        let began = Date.now.addingTimeInterval(Double(-lines.count) * 0.002)
        return lines.enumerated().compactMap { order, line in
            guard let first = line.points.first else { return nil }
            // A dot is a stroke that hardly moves.
            let places = line.points.count > 1 ? line.points : [first, CGPoint(x: first.x + 0.1, y: first.y)]
            let points = places.enumerated().map { i, place in
                PKStrokePoint(location: CGPoint(x: place.x + origin.x, y: place.y + origin.y), timeOffset: Double(i) / 60,
                              size: CGSize(width: line.width, height: line.width), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            let colour = line.colour.map { UIColor(red: $0[0], green: $0[1], blue: $0[2], alpha: 1) } ?? .black
            return PKStroke(ink: PKInk(.pen, color: colour), path: PKStrokePath(controlPoints: points, creationDate: began.addingTimeInterval(Double(order) * 0.002)))
        }
    }
}

extension ElementLayer {
    /// The picture's lines in its place, as ink to go on with: one step to take back. A picture
    /// with no lines in it stays as it was, and so does one whose notebook was closed meanwhile.
    func trace(_ element: PageElement, on page: UUID) {
        guard let media = underlay.media else { return }
        objects?.arriving += 1
        Task {
            defer { objects?.arriving -= 1 }
            let lines = await PictureInk.lines(of: element, media: media)
            await freeHand()
            guard !isClosed, elements(on: page).contains(element), let origin = layout.origin(of: page) else { return }
            guard !lines.isEmpty else {
                objects?.trouble = "לא נמצאו קווים בתמונה, ולכן היא נשארה כמו שהייתה."
                return
            }
            letGo()
            putInk(PictureInk.strokes(lines, from: origin)) {
                set(elements(on: page).filter { $0.id != element.id }, on: page)
            }
        }
    }

    /// Scanned pages as ink: the first on the page the student looks at, as a step to take back,
    /// and each of the others on a new page after it. A board has no pages: there they lie one under
    /// the other, each a step, and the first where the student looks. `flush` gives the store what is
    /// written, as it has to have it before a page is added.
    /// ponytail: scans on a board that is closed before their lines are found are not kept. It takes
    /// a second, and the paper is still in the student's hand.
    func trace(_ scans: [UIImage], flush: @escaping () -> Void) {
        guard let first = landing() else { return }
        let onBoard = layout.isBoard
        objects?.arriving += scans.count
        Task {
            var last = first.page, missing = 0
            for (i, scan) in scans.enumerated() {
                // Asked of the notebook: the canvas may not have the page that was just added, and a
                // closed one never will. A board has no end, and a scan is laid on something that has one.
                let sheet = onBoard ? PageGeometry.size : page(last)?.size ?? .zero
                let lines = await PictureInk.lines(of: scan, on: sheet)
                await freeHand()
                objects?.arriving -= 1
                if lines.isEmpty {
                    missing += 1
                } else if i == 0 || onBoard, !isClosed, var origin = layout.origin(of: first.page) {
                    if onBoard {
                        origin.x += first.at.x - sheet.width / 2
                        origin.y += first.at.y - sheet.height / 2 + CGFloat(i) * sheet.height
                    }
                    letGo()
                    putInk(PictureInk.strokes(lines, from: origin))
                } else {
                    flush()
                    guard let new = store.addPage(to: notebookID, after: last) else { continue }
                    store.save(PKDrawing(strokes: PictureInk.strokes(lines, from: .zero)), notebook: notebookID, page: new)
                    last = new
                }
            }
            if missing > 0 { objects?.trouble = missing == 1 ? "בדף סרוק אחד לא נמצאו קווים, ולכן הוא לא נוסף." : "ב־\(missing) דפים סרוקים לא נמצאו קווים, ולכן הם לא נוספו." }
        }
    }

    /// Waits until no stroke is under way, which PencilKit loses when ink is put on the canvas, and
    /// no tool has ink in its hand, which would come back without it.
    private func freeHand() async {
        while isBusy(), !isClosed { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// Ink added to what is written, and whatever else belongs to the same step.
    func putInk(_ strokes: [PKStroke], with change: () -> Void = {}) {
        let steps = history(), written = canvas.drawing.strokes.count
        steps?.beginUndoGrouping()
        change()
        canvas.putBack(strokes.enumerated().map { (written + $0.offset, $0.element) }, manager: steps)
        steps?.endUndoGrouping()
    }
}
