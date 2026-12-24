import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Vision

/// The words seen in a picture, each with its place. The system's own reader finds them, on the
/// device alone. It reads no Hebrew; from the day it does, Hebrew is asked for too.
nonisolated struct PictureWords: Codable, Equatable, Sendable {
    struct Word: Codable, Equatable, Sendable {
        var string: String
        /// In parts of the picture's width and height, from its top left.
        var frame: CGRect
    }

    var words: [Word] = []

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

    static func read(_ picture: CGImage) -> PictureWords? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        let known = (try? request.supportedRecognitionLanguages()) ?? []
        request.recognitionLanguages = known.filter { $0.hasPrefix("he") } + ["en-US"]
        guard (try? VNImageRequestHandler(cgImage: picture).perform([request])) != nil else { return nil }
        return PictureWords(words: (request.results ?? []).flatMap { line -> [Word] in
            guard let best = line.topCandidates(1).first else { return [] }
            return best.string.split(whereSeparator: \.isWhitespace).map { word in
                let box = (try? best.boundingBox(for: word.startIndex..<word.endIndex))?.boundingBox ?? line.boundingBox // from the bottom left
                return Word(string: String(word), frame: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
            }
        })
    }
}
