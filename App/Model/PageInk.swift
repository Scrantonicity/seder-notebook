import CryptoKit
import Foundation
import PencilKit
#if SWIFT_PACKAGE
import DrawingReader
#endif

nonisolated extension PKDrawing {
    /// The ink in these bytes; nil when they are no ink this build can read. The one way in the app that
    /// bytes become ink: `PKDrawing(data:)` itself closes the app on some damaged ones.
    static func read(_ data: Data) -> PKDrawing? { SNReadDrawing(data) }
}

/// What a page's file of ink was when it was written, kept on the file itself (an extended attribute),
/// so the two go together wherever the file is copied or moved. By it a file that was damaged since is
/// known before PencilKit is given it: from one wrong bit PencilKit may close the app in a way that
/// nothing catches, or read the page with some of its strokes missing and say nothing.
nonisolated enum InkSum {
    private static let name = "study.seder.notebook.sum"

    /// Writes the bytes, and then the mark. A file without one is read as it is: every file of an
    /// earlier version, and one that was cut off between the two.
    static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        _ = Data(SHA256.hash(data: data)).withUnsafeBytes { setxattr(url.path(percentEncoded: false), name, $0.baseAddress, $0.count, 0, 0) }
    }

    /// Whether the bytes that an open file gave are not those that were written to it.
    static func denies(_ data: Data, of file: FileHandle) -> Bool {
        var sum = Data(count: SHA256.byteCount)
        let size = sum.withUnsafeMutableBytes { fgetxattr(file.fileDescriptor, name, $0.baseAddress, $0.count, 0, 0) }
        return size == SHA256.byteCount && sum != Data(SHA256.hash(data: data))
    }
}
