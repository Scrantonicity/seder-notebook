import Observation
import PDFKit
import PencilKit
import SwiftUI
import UIKit

/// Small pictures of pages, for wherever a page is shown small. A picture is asked for by page
/// and width; until it is drawn the answer is nil, and the view that asked is redrawn when it
/// arrives. A save (of ink, text or pictures) or a change of paper gives the page a new revision,
/// and with it a new picture.
///
/// Pictures are kept by page and width: in memory as many as there is room for, and on disk under
/// `NotebookStore.thumbnailURL`. A newer revision replaces the older.
/// They are drawn from the page's files, so a canvas that shows the page saves first.
@Observable
final class Thumbnails {
    private let store: NotebookStore
    @ObservationIgnored private var places: [Place: Kept] = [:]
    /// Some hundred and fifty pages: more than are on the screen at any time.
    @ObservationIgnored private let pictures = NSCache<Kept, UIImage>()
    @ObservationIgnored private var asked: Set<Key> = []
    @ObservationIgnored private let renderer = Renderer()
    /// Pixels per point: every iPad screen is 2x.
    private static let scale: CGFloat = 2

    private struct Place: Hashable {
        let page: UUID
        let width: CGFloat
    }

    private struct Key: Hashable {
        let place: Place
        let revision: Int
    }

    /// What is known of one picture. It stays when the picture itself is let go, so that a view
    /// that showed it is still told of the next one.
    @Observable
    fileprivate final class Kept {
        /// Read by whoever shows the picture, and counts up when one comes.
        var came = 0
        @ObservationIgnored var revision = -1
        /// A picture on the screen is held by the screen, and is not asked for again.
        @ObservationIgnored weak var picture: UIImage?
    }

    init(store: NotebookStore) {
        self.store = store
        pictures.totalCostLimit = 128 << 20
    }

    private func kept(_ place: Place) -> Kept {
        if let kept = places[place] { return kept }
        let new = Kept()
        places[place] = new
        return new
    }

    private func picture(_ kept: Kept) -> UIImage? { pictures.object(forKey: kept) ?? kept.picture }

    /// The picture of the page as it is now, `width` points wide, or nil while it is being drawn.
    func image(notebook: UUID, page id: UUID, width: CGFloat) -> UIImage? {
        guard let page = store.notebook(notebook)?.pages.first(where: { $0.id == id }), !store.isLocked(notebook) else { return nil }
        let key = Key(place: Place(page: id, width: width), revision: page.revision), kept = kept(key.place)
        _ = kept.came
        if kept.revision == page.revision, let image = picture(kept) { return image }
        guard asked.insert(key).inserted else { return nil }
        let job = Renderer.Job(page: page, width: width, scale: Self.scale,
                               files: store.files(notebook: notebook, page: id), media: store.mediaFolder(notebook),
                               source: page.background.map { store.sourceURL(notebook: notebook, source: $0.source) },
                               file: store.thumbnailURL(notebook: notebook, page: page))
        Task {
            let image = await renderer.picture(job)
            asked.remove(key)
            guard kept.revision <= page.revision else { return } // the page as it was is of no more use
            (kept.revision, kept.picture) = (page.revision, image)
            pictures.setObject(image, forKey: kept, cost: Int(image.size.width * image.size.height * image.scale * image.scale) * 4)
            kept.came += 1
        }
        return nil
    }

    /// A notebook that is locked shows no picture of any of its pages.
    func isLocked(_ notebook: UUID) -> Bool { store.isLocked(notebook) }

    /// The newest picture there is of the page: the current one, or until that is drawn the
    /// one from before the last change. For a view that would otherwise blink at every stroke.
    func shown(notebook: UUID, page id: UUID, width: CGFloat) -> UIImage? {
        guard !isLocked(notebook) else { return nil }
        return image(notebook: notebook, page: id, width: width)
            ?? picture(kept(Place(page: id, width: width)))
    }
}

/// A page's small picture at the page's own proportions; its paper's colour until it is drawn.
struct PageThumbnail: View {
    @Environment(Thumbnails.self) private var thumbnails
    let notebook: UUID
    let page: Page
    /// One width wherever a page is shown small, so that one picture per page serves them all.
    static let width: CGFloat = 200

    var body: some View {
        Group {
            if let image = thumbnails.shown(notebook: notebook, page: page.id, width: Self.width) {
                Image(uiImage: image).resizable()
            } else {
                Color(page.ground).overlay {
                    if thumbnails.isLocked(notebook) { Image(icon: "lock.fill").font(.iconRow).foregroundStyle(Color(.darkGray)) }
                }
            }
        }
        .aspectRatio(page.size.width / page.size.height, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Draws one picture at a time, off the main actor, from the files alone.
private actor Renderer {
    struct Job: Sendable {
        let page: Page
        let width: CGFloat
        let scale: CGFloat
        let files: PageFiles
        let media: URL
        let source: URL?
        let file: URL
    }

    func picture(_ job: Job) -> UIImage {
        // The picture on disk serves if it is at least as large as the one asked for.
        if let data = try? Data(contentsOf: job.file), let kept = UIImage(data: data, scale: job.scale),
           kept.size.width >= job.width - 0.5 {
            return kept
        }
        let written = try? Data(contentsOf: job.files.url(.ink)), elements = PageElements.read(job.files.url(.elements))
        let ink = written.flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
        let image = PageImage.image(job.page, ink: ink, source: job.source.flatMap { PDFDocument(url: $0) },
                                    elements: elements, media: job.media,
                                    width: job.width, scale: job.scale)
        // A diary has hundreds of pages: the ones with nothing on them are drawn when they are looked at.
        if job.page.isDiary, written == nil, elements.isEmpty { return image }
        // One with a file that did not open now is drawn again, and not kept as it looks without it.
        do { for part in [PageFiles.Part.ink, .elements] { _ = try Data.opened(at: job.files.url(part)) } } catch { return image }
        let folder = job.file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let png = image.pngData(),
           (try? png.write(to: job.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil {
            NotebookStore.removeThumbnails(in: folder, page: job.page.id, except: job.file.lastPathComponent)
        }
        return image
    }
}
