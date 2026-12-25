import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import PencilKit
import Vision
#if canImport(UIKit)
import UIKit
#endif

/// The words seen in a picture, each with its place. The system's own reader finds them, on the
/// device alone. It reads no Hebrew; from the day it does, Hebrew is asked for too.
nonisolated struct PictureWords: Codable, Equatable, Sendable {
    struct Word: Codable, Equatable, Sendable {
        var string: String
        /// In parts of the picture's width and height, from its top left.
        var frame: CGRect
    }

    var words: [Word] = []
    /// The page's `revision` when its writing was read. Nil for the words of a picture.
    var revision: Int?

    /// All of them as one text, in the order they are read.
    var text: String { words.map(\.string).joined(separator: " ") }

    /// Only the words that are seen when no more than `part` of the picture is.
    func inside(_ part: CGRect?) -> PictureWords {
        guard let part else { return self }
        return PictureWords(words: words.filter { part.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) })
    }

    /// Where the letters in `range` of the text are: the whole of each word they are in.
    func frames(of range: NSRange) -> [CGRect] {
        var at = 0
        return words.compactMap { word in
            let own = NSRange(location: at, length: word.string.utf16.count)
            at += own.length + 1
            return NSIntersectionRange(own, range).length > 0 ? word.frame : nil
        }
    }

    // MARK: Reading

    /// Finds the words in a picture. Nil: it could not be read now, and is worth another try.
    typealias Reader = @Sendable (CGImage) -> PictureWords?

    /// What there is to read: a picture's file, or a page of a PDF that is a picture itself.
    enum Place: Sendable {
        case file(URL), page(URL, Int)

        /// Its longer side in pixels: enough for the small letters of a scanned page.
        private static let side: CGFloat = 2400

        var picture: CGImage? {
            switch self {
            case .file(let url):
                let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                kCGImageSourceCreateThumbnailWithTransform: true,
                                                kCGImageSourceThumbnailMaxPixelSize: Self.side]
                return CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }
            case .page(let url, let number):
                guard let page = PDFDocument(url: url)?.page(at: number) else { return nil }
                let size = PictureWords.upright(page), scale = Self.side / max(size.width, size.height, 1)
                guard size.width > 0, size.height > 0,
                      let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                          bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
                ctx.setFillColor(gray: 1, alpha: 1)
                ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
                ctx.scaleBy(x: scale, y: scale)
                page.draw(with: .cropBox, to: ctx)
                return ctx.makeImage()
            }
        }
    }

    /// A page's size as it is seen: one that its file turns a quarter is as wide as it was tall.
    static func upright(_ page: PDFPage) -> CGSize {
        let box = page.bounds(for: .cropBox)
        return page.rotation % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
    }

    @concurrent static func look(at place: Place, with reader: Reader) async -> PictureWords? {
        place.picture.flatMap(reader)
    }

    /// The words written by hand on a page, from the file of its ink. Their frames are in the
    /// page's own points and not in parts of a picture, because a board has no edges.
    /// ponytail: a board is read as one picture, so on one wider than a few pages small writing
    /// is too small to read. Read it a page's part at a time if boards are searched much.
    @concurrent static func look(atInk file: URL, with reader: Reader) async -> PictureWords? {
        guard let data = try? Data(contentsOf: file), let drawing = try? PKDrawing(data: data) else { return nil }
        // What is only marked with a highlighter is no writing. In black, whatever it was written in.
        let ink = PKDrawing(strokes: drawing.strokes.filter { $0.ink.inkType != .marker }.map { stroke in
            var stroke = stroke
            stroke.ink = PKInk(stroke.ink.inkType, color: .black)
            return stroke
        })
        guard !ink.strokes.isEmpty else { return PictureWords() }
        let part = ink.bounds.insetBy(dx: -20, dy: -20), scale = min(2, 2400 / max(part.width, part.height))
        guard let picture = picture(of: ink, part, scale), let read = reader(picture) else { return nil }
        return PictureWords(words: read.words.map { word in
            Word(string: word.string, frame: CGRect(x: part.minX + word.frame.minX * part.width, y: part.minY + word.frame.minY * part.height,
                                                    width: word.frame.width * part.width, height: word.frame.height * part.height))
        })
    }

    /// Ink on white: with nothing behind it the reader would see black on black.
    private static func picture(of ink: PKDrawing, _ part: CGRect, _ scale: CGFloat) -> CGImage? {
        #if canImport(UIKit)
        var made: CGImage?
        // In the dark the system turns black ink white.
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent { made = ink.image(from: part, scale: scale).cgImage }
        guard let drawn = made, let ctx = CGContext(data: nil, width: drawn.width, height: drawn.height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        let all = CGRect(x: 0, y: 0, width: drawn.width, height: drawn.height)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(all)
        ctx.draw(drawn, in: all)
        return ctx.makeImage()
        #else
        return nil
        #endif
    }

    static func read(_ picture: CGImage) -> PictureWords? { read(picture, sure: 0) }

    /// Without the words the reader only guessed at: writing in Hebrew looks to it like letters it
    /// knows, and would be found by words that are not on the page.
    static func readHand(_ picture: CGImage) -> PictureWords? { read(picture, sure: 0.5) }

    private static func read(_ picture: CGImage, sure: Float) -> PictureWords? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        let known = (try? request.supportedRecognitionLanguages()) ?? []
        request.recognitionLanguages = known.filter { $0.hasPrefix("he") } + ["en-US"]
        guard (try? VNImageRequestHandler(cgImage: picture).perform([request])) != nil else { return nil }
        return PictureWords(words: (request.results ?? []).flatMap { line -> [Word] in
            guard let best = line.topCandidates(1).first, best.confidence >= sure else { return [] }
            return best.string.split(whereSeparator: \.isWhitespace).map { word in
                let box = (try? best.boundingBox(for: word.startIndex..<word.endIndex))?.boundingBox ?? line.boundingBox // from the bottom left
                return Word(string: String(word), frame: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
            }
        })
    }
}
