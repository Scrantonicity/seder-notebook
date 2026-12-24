import CoreGraphics
import Vision

/// Handwriting read as letters, by the system's own reader and on the device alone. The system
/// reads no handwriting in Hebrew, so only English is asked for, and the screen says so.
nonisolated enum Handwriting {
    /// Letters the reader found together, and where: in parts of the picture, from its top left.
    struct Piece: Equatable, Sendable {
        var words: String
        var frame: CGRect
        /// From 0 to 1, as the reader says it.
        var sure: Float = 1
    }

    struct Reading: Equatable, Sendable {
        var words = ""
        /// False when some of it was a guess.
        var isSure = true
    }

    /// `prose`: words are corrected by a dictionary, which would spoil what is not words.
    @concurrent static func read(_ picture: CGImage, prose: Bool) async -> Reading {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = prose
        guard (try? VNImageRequestHandler(cgImage: picture).perform([request])) != nil else { return Reading() }
        return reading(of: (request.results ?? []).compactMap { found in
            guard let best = found.topCandidates(1).first else { return nil }
            let box = found.boundingBox // from the bottom left
            return Piece(words: best.string, frame: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height), sure: best.confidence)
        })
    }

    /// The pieces in the order they are read: line under line, and each line from the left.
    /// ponytail: two columns side by side are read as one. Mark one of them at a time.
    static func reading(of pieces: [Piece]) -> Reading {
        var lines: [[Piece]] = []
        for piece in pieces.sorted(by: { $0.frame.midY < $1.frame.midY }) {
            // Beside the piece before it: its middle is within that one's height.
            if let last = lines.last?.last, piece.frame.midY - last.frame.midY < min(piece.frame.height, last.frame.height) / 2 {
                lines[lines.count - 1].append(piece)
            } else {
                lines.append([piece])
            }
        }
        let words = lines.map { $0.sorted { $0.frame.minX < $1.frame.minX }.map(\.words).joined(separator: " ") }
        return Reading(words: words.joined(separator: "\n"), isSure: pieces.allSatisfy { $0.sure >= 0.5 })
    }
}
