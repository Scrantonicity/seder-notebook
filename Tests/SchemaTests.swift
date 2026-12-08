import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// A change to stored files reads the old format: a tester keeps every page and stroke across builds.
@MainActor
struct SchemaTests {
    let dir = tempDirectory()
    var indexURL: URL { dir.appending(path: "notebooks.json") }
    /// A whole second: ISO dates in the index drop fractions, and the tests compare after a reload.
    /// 9.12.2026 12:00 UTC, a day after the fixtures' trash dates, so the launch purge keeps them.
    let now = Date(timeIntervalSince1970: 1_796_817_600)

    /// The index exactly as build 0.1.0 writes it (output of that build's `persistIndex`, taken 7.12):
    /// a bare array, sorted keys, ISO dates, the paper on the notebook and the pages as ids.
    static let v1Index = """
    [
      {
        "created" : "2026-12-07T21:41:03Z",
        "id" : "70ED8696-E879-48A3-AD17-60A4CB811FE2",
        "modified" : "2026-12-07T21:41:03Z",
        "pages" : [
          "D95EE000-5D55-42B7-93CE-ED7C7FF2EFF3",
          "50FC771B-868E-44A8-9E76-A79B9D90C7DF"
        ],
        "paper" : "grid",
        "paperColor" : "dark",
        "title" : "מבוא לכלכלה"
      },
      {
        "created" : "2026-12-07T21:41:03Z",
        "id" : "8FE840AB-64E4-42DD-AC1F-487D3A49C879",
        "modified" : "2026-12-07T21:41:03Z",
        "pages" : [
          "02DFBBAD-7CE1-42F6-932F-359491AFFF41"
        ],
        "paper" : "lined",
        "paperColor" : "white",
        "title" : "סטטיסטיקה א"
      }
    ]
    """

    /// The index as this build writes it (taken 7.12). A later schema must still read this text.
    static let v2Index = """
    {
      "notebooks" : [
        {
          "created" : "2026-12-07T21:41:03Z",
          "deletedAt" : "2026-12-08T09:00:00Z",
          "id" : "70ED8696-E879-48A3-AD17-60A4CB811FE2",
          "isSample" : true,
          "lastPage" : "50FC771B-868E-44A8-9E76-A79B9D90C7DF",
          "modified" : "2026-12-07T22:00:00Z",
          "pages" : [
            {
              "id" : "D95EE000-5D55-42B7-93CE-ED7C7FF2EFF3",
              "paper" : "grid",
              "paperColor" : "dark",
              "revision" : 3,
              "size" : [
                768,
                1086
              ]
            },
            {
              "background" : {
                "pageIndex" : 4,
                "slideRect" : [
                  [
                    291.84,
                    0
                  ],
                  [
                    476.16,
                    267.84
                  ]
                ],
                "source" : "ab12.pdf"
              },
              "deletedAt" : "2026-12-08T08:00:00Z",
              "id" : "50FC771B-868E-44A8-9E76-A79B9D90C7DF",
              "paper" : "lined",
              "paperColor" : "white",
              "revision" : 0,
              "size" : [
                768,
                432
              ]
            }
          ],
          "title" : "מבוא לכלכלה"
        }
      ],
      "schemaVersion" : 2
    }
    """

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: indexURL)
    }

    private func date(_ iso: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: iso))
    }

    @Test func aV1IndexLoadsAsV2WithEveryPageAndPaper() throws {
        try write(Self.v1Index)
        let first = try #require(UUID(uuidString: "70ED8696-E879-48A3-AD17-60A4CB811FE2"))
        let second = try #require(UUID(uuidString: "8FE840AB-64E4-42DD-AC1F-487D3A49C879"))
        let inked = try #require(UUID(uuidString: "50FC771B-868E-44A8-9E76-A79B9D90C7DF"))
        // The ink file sits where build 0.1.0 put it: <notebook>/<page>.drawing.
        let folder = dir.appending(path: first.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try testInk().dataRepresentation().write(to: folder.appending(path: "\(inked.uuidString).drawing"))

        let store = NotebookStore(directory: dir, now: { now })
        #expect(store.lastError == nil)
        #expect(store.notebooks.map(\.id) == [first, second])
        #expect(store.liveNotebooks.map(\.title) == ["מבוא לכלכלה", "סטטיסטיקה א"])
        #expect(store.notebooks.map { $0.pages.map(\.id.uuidString) } == [
            ["D95EE000-5D55-42B7-93CE-ED7C7FF2EFF3", "50FC771B-868E-44A8-9E76-A79B9D90C7DF"],
            ["02DFBBAD-7CE1-42F6-932F-359491AFFF41"],
        ])
        let papers: [(Paper, PaperColor)] = [(.grid, .dark), (.lined, .white)]
        for (notebook, (paper, color)) in zip(store.notebooks, papers) {
            #expect(notebook.created == (try date("2026-12-07T21:41:03Z")))
            #expect(notebook.modified == (try date("2026-12-07T21:41:03Z")))
            #expect(notebook.deletedAt == nil)
            #expect(!notebook.isSample)
            #expect(notebook.livePages == notebook.pages)
            for page in notebook.pages {
                #expect(page.paper == paper)
                #expect(page.paperColor == color)
                #expect(page.size == CGSize(width: 768, height: 1086))
                #expect(page.background == nil)
                #expect(page.deletedAt == nil)
            }
        }
        #expect(store.drawing(notebook: first, page: inked).strokes.count == 1)
        // Opening changes nothing on disk; the first change writes schema v2.
        #expect(try Data(contentsOf: indexURL) == Data(Self.v1Index.utf8))

        var renamed = try #require(store.notebook(second))
        renamed.title = "סטטיסטיקה ב"
        store.update(renamed)

        let onDisk = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: indexURL)) as? [String: Any])
        #expect(onDisk["schemaVersion"] as? Int == 2)
        #expect((onDisk["notebooks"] as? [Any])?.count == 2)
        // What build 0.1.0 wrote is kept beside the new index.
        #expect(try Data(contentsOf: dir.appending(path: "notebooks.v1.json")) == Data(Self.v1Index.utf8))

        let reopened = NotebookStore(directory: dir, now: { now })
        #expect(reopened.lastError == nil)
        #expect(reopened.notebooks == store.notebooks)
        #expect(reopened.notebook(second)?.title == "סטטיסטיקה ב")
        #expect(reopened.drawing(notebook: first, page: inked).strokes.count == 1)
    }

    @Test func aV2IndexRoundTrips() throws {
        try write(Self.v2Index)
        let store = NotebookStore(directory: dir, now: { now })
        #expect(store.lastError == nil)
        let notebook = try #require(store.notebooks.first)
        #expect(notebook.title == "מבוא לכלכלה")
        #expect(notebook.isSample)
        #expect(notebook.deletedAt == (try date("2026-12-08T09:00:00Z")))
        #expect(notebook.lastPage == notebook.pages[1].id)
        #expect(store.liveNotebooks.isEmpty)
        #expect(notebook.livePages.map(\.id) == [notebook.pages[0].id])
        #expect(notebook.pages[0] == Page(id: try #require(UUID(uuidString: "D95EE000-5D55-42B7-93CE-ED7C7FF2EFF3")),
                                          paper: .grid, paperColor: .dark, revision: 3))
        #expect(notebook.pages[1].size == CGSize(width: 768, height: 432))
        #expect(notebook.pages[1].deletedAt == (try date("2026-12-08T08:00:00Z")))
        #expect(notebook.pages[1].background == PageBackground(
            source: "ab12.pdf", pageIndex: 4, slideRect: CGRect(x: 291.84, y: 0, width: 476.16, height: 267.84)))

        // A second notebook, a page and ink through the store; all of it comes back.
        let fresh = store.create(title: "סטטיסטיקה א", paper: .dotted, paperColor: .cream)
        let added = try #require(store.addPage(to: fresh.id))
        store.save(testInk(), notebook: fresh.id, page: added)
        #expect(store.notebook(fresh.id)?.pages.map(\.revision) == [0, 1])

        let onDisk = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: indexURL)) as? [String: Any])
        #expect(Set(onDisk.keys) == ["schemaVersion", "notebooks"])
        #expect(onDisk["schemaVersion"] as? Int == 2)

        let reopened = NotebookStore(directory: dir, now: { now })
        #expect(reopened.lastError == nil)
        #expect(reopened.notebooks == store.notebooks)
        #expect(reopened.liveNotebooks.map(\.id) == [fresh.id])
        #expect(reopened.drawing(notebook: fresh.id, page: added).strokes.count == 1)
    }

    /// An older build must not rewrite, and so strip, an index a newer build wrote.
    @Test func anIndexFromANewerSchemaIsSetAsideNotRewritten() throws {
        let newer = Self.v2Index.replacingOccurrences(of: "\"schemaVersion\" : 2", with: "\"schemaVersion\" : 3")
        try write(newer)
        let store = NotebookStore(directory: dir, now: { now })
        #expect(store.notebooks.isEmpty)
        #expect(store.lastError != nil)
        let aside = try #require(try FileManager.default.contentsOfDirectory(atPath: dir.path(percentEncoded: false))
            .first { $0.hasPrefix("notebooks.json.corrupt") })
        #expect(try Data(contentsOf: dir.appending(path: aside)) == Data(newer.utf8))
    }
}
