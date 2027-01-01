import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// What a pencil shows while it hovers over the page.
struct HoverTests {
    @Test func theStudentsChoiceGoesBeforeTheIPads() {
        #expect(HoverChoice.system.isOn(asOnTheIPad: true) && !HoverChoice.system.isOn(asOnTheIPad: false))
        #expect(HoverChoice.on.isOn(asOnTheIPad: false) && !HoverChoice.off.isOn(asOnTheIPad: true))
    }

    @Test func eachToolShowsWhatItWillDo() {
        var style = ToolStyle()
        #expect(HoverMark.of(.fountainPen, style, canvasShows: false) == .tip(style.width(of: .fountainPen), broad: true))
        #expect(HoverMark.of(.shapes, style, canvasShows: false) == .tip(style.width(of: .shapes), broad: false))
        style.eraser = .part
        #expect(HoverMark.of(.eraser, style, canvasShows: false) == .ring(style.width(of: .eraser)))
        style.eraser = .whole
        #expect(HoverMark.of(.eraser, style, canvasShows: false) == .taken && HoverMark.of(.lasso, style, canvasShows: false) == .taken)
        #expect(HoverMark.of(.hand, style, canvasShows: false) == nil)
    }

    /// The tip is as wide as the line that would land, which is not the number on the slider. The figures, the tape and the
    /// laser are drawn by the app, as wide as they are set.
    @Test(arguments: [(ToolKind.ballPen, 5, 3.74), (.pencil, 10, 3.95), (.fountainPen, 8, 8), (.highlighter, 20, 17), (.shapes, 5, 5), (.tape, 20, 20), (.laser, 5, 5)] as [(kind: ToolKind, width: CGFloat, thick: CGFloat)])
    func theTipIsAsWideAsTheLine(_ tool: (kind: ToolKind, width: CGFloat, thick: CGFloat)) throws {
        var style = ToolStyle()
        style.customWidth = tool.width
        guard case .tip(let width, _) = HoverMark.of(tool.kind, style, canvasShows: false) else { Issue.record("no tip"); return }
        #expect(abs(width - tool.thick) < 0.01, "\(width)")
    }

    /// What PencilKit writes it shows by itself, where the iPad lets it. Where it does not, a marker's tip is round: its line
    /// is as thick in every direction, and a slanted nib would promise another one.
    @Test func whoWritesTheLineShowsItsTip() {
        for kind in [ToolKind.pencil, .fountainPen, .calligraphy, .highlighter] { #expect(HoverMark.of(kind, ToolStyle(), canvasShows: true) == nil, "\(kind)") }
        #expect(HoverMark.of(.ballPen, ToolStyle(), canvasShows: true) == .tip(ToolStyle().drawn(of: .ballPen), broad: false))
        #expect(HoverMark.of(.highlighter, ToolStyle(), canvasShows: false) == .tip(ToolStyle().drawn(of: .highlighter), broad: false))
    }

    @Test func aBroadNibTurnsWithThePencil() {
        #expect(HoverMark.angle(roll: 0, azimuth: 1) == 1 && HoverMark.angle(roll: 0.5, azimuth: 1) == 0.5)
        let flat = HoverMark.nib(20, at: CGPoint(x: 50, y: 50), angle: 0).boundingBoxOfPath
        #expect(abs(flat.width - 20) < 0.01 && abs(flat.height - 5) < 0.01)
        let upright = HoverMark.nib(20, at: CGPoint(x: 50, y: 50), angle: .pi / 2).boundingBoxOfPath
        #expect(abs(upright.width - 5) < 0.01 && abs(upright.height - 20) < 0.01 && abs(upright.midX - 50) < 0.01)
    }
}

#if canImport(UIKit)
import PencilKit
import UIKit

/// What hovers over a real page.
struct HoverLayerTests {
    @Test func theStrokeThatWouldBeTakenIsShown() throws {
        let store = NotebookStore(directory: tempDirectory()), id = store.create(title: "סטטיסטיקה א").id, name = "hover-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let view = NotebookCanvasView(store: store, notebookID: id, settings: defaults), tools = ToolState(defaults: defaults), handle = CanvasHandle()
        (view.handle, view.tools) = (handle, tools)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        let zoom = view.things.zoom, offset = view.things.offset
        func screen(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * zoom - offset.x, y: y * zoom - offset.y) }
        let points = stride(from: CGFloat(100), through: 300, by: 10).map {
            PKStrokePoint(location: CGPoint(x: $0, y: 200), timeOffset: 0, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        let canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        canvas.drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))])
        view.hover.inkChanged()
        tools.tap(.eraser)
        view.showTools()
        tools.style.eraser = .whole
        view.hover.show(at: screen(200, 201), angle: 0, asOnTheIPad: true)
        let path = try #require(view.hover.shown).boundingBoxOfPath
        #expect(abs(path.minX - screen(100, 200).x) < 6 && abs(path.maxX - screen(300, 200).x) < 6)
        // Beside it nothing would be taken, and an eraser of parts shows its size.
        view.hover.show(at: screen(200, 400), angle: 0, asOnTheIPad: true)
        #expect(view.hover.shown == nil)
        tools.style.eraser = .part
        view.hover.show(at: screen(200, 400), angle: 0, asOnTheIPad: true)
        #expect(abs((view.hover.shown?.boundingBoxOfPath.width ?? 0) - tools.style.width(of: .eraser)) < 0.5)
        // Off is off, whatever the iPad has.
        defaults.set(HoverChoice.off.rawValue, forKey: HoverChoice.key)
        view.hover.show(at: screen(200, 400), angle: 0, asOnTheIPad: true)
        #expect(view.hover.shown == nil)
    }

    /// PencilKit has a tip of its own under a hovering pencil, as wide as its own pen. The app's ballpoint has other widths, so
    /// only the app's tip is shown for it, as thick as the line that would land. The marker and the others that PencilKit
    /// writes have PencilKit's alone, and so has everything with Apple's tray.
    @Test func aPenShowsItsOwnWidthAndNoOther() async throws {
        let store = NotebookStore(directory: tempDirectory()), id = store.create(title: "סטטיסטיקה א").id, name = "hover-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let view = NotebookCanvasView(store: store, notebookID: id, settings: defaults), tools = ToolState(defaults: defaults), handle = CanvasHandle(), objects = handle.objects
        view.handle = handle
        let canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        // PencilKit makes its own only where a pencil can hover; this one stands where it lies.
        let inside = UIView(), theirs = UIHoverGestureRecognizer()
        inside.addGestureRecognizer(theirs)
        canvas.addSubview(inside)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.tools = tools
        view.layoutIfNeeded()
        let at = CGPoint(x: 300, y: 300)
        /// Another tool reaches the canvas a moment later.
        func until(theirs shows: Bool) async throws {
            for _ in 0..<100 where theirs.isEnabled != shows { try await Task.sleep(for: .milliseconds(20)) }
            #expect(theirs.isEnabled == shows, "\(tools.tool)")
        }
        for kind in [ToolKind.ballPen, .pencil, .fountainPen, .calligraphy, .highlighter] {
            let isOurs = kind == .ballPen
            if tools.tool != kind { tools.tap(kind) }
            try await until(theirs: !isOurs)
            // A tool that leaves no ink holds the canvas' own gestures, and gives them back after it.
            for writes in [false, true] {
                view.things.toolWrites = writes
                view.things.gate()
            }
            #expect(theirs.isEnabled == !isOurs, "\(kind)")
            for width in [0.5, 3, 8] as [CGFloat] {
                tools.style.customWidth = width
                view.hover.show(at: at, angle: 1, asOnTheIPad: true)
                guard isOurs else { #expect(view.hover.shown == nil, "\(kind), \(width)"); continue }
                let thick = max(tools.style.drawn(of: kind) * view.things.zoom, 1)
                #expect(abs((view.hover.shown?.boundingBoxOfPath.width ?? 0) - thick) < 0.01, "\(kind), \(width)")
            }
        }
        // Without an iPad that shows them, the marker's is the app's, and not slanted however the pencil is held.
        view.hover.show(at: at, angle: 1, asOnTheIPad: false)
        #expect(view.hover.shown == nil)
        defaults.set(HoverChoice.on.rawValue, forKey: HoverChoice.key)
        view.hover.show(at: at, angle: 1, asOnTheIPad: false)
        let round = view.hover.shown?.boundingBoxOfPath ?? .zero
        #expect(round.width > 1 && abs(round.width - round.height) < 0.01)
        defaults.removeObject(forKey: HoverChoice.key)
        // With the objects in hand the pencil writes nothing.
        objects.mode = .objects
        try await until(theirs: false)
        view.hover.show(at: at, angle: 0, asOnTheIPad: true)
        #expect(view.hover.shown == nil)
        objects.mode = .ink
        try await until(theirs: true)
        tools.tap(.ballPen)
        try await until(theirs: false)
        defaults.set(true, forKey: InputSettings.systemTools)
        view.showTools()
        #expect(theirs.isEnabled)
        view.hover.show(at: at, angle: 0, asOnTheIPad: true)
        #expect(view.hover.shown == nil)
    }

    /// The app's own tip, where the iPad shows none, beside the line that PencilKit draws across the page and down it: the
    /// marker's and the pencil's are as thick both ways, however the pencil is turned, and so is the tip.
    @Test(arguments: [ToolKind.highlighter, .pencil], [0, 0.7, 1.57] as [CGFloat]) func theTipIsAsThickAsTheLineEitherWay(_ kind: ToolKind, _ turned: CGFloat) throws {
        let store = NotebookStore(directory: tempDirectory()), id = store.create(title: "סטטיסטיקה א").id, name = "hover-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(HoverChoice.on.rawValue, forKey: HoverChoice.key)
        let view = NotebookCanvasView(store: store, notebookID: id, settings: defaults), tools = ToolState(defaults: defaults)
        tools.tap(kind)
        tools.style.customWidth = 16
        view.tools = tools
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        view.hover.show(at: CGPoint(x: 300, y: 300), angle: turned, asOnTheIPad: false)
        let tip = try #require(view.hover.shown).boundingBoxOfPath, zoom = view.things.zoom
        let pen = try #require(tools.canvasTool as? PKInkingTool)
        for isDown in [false, true] {
            let steps = (0...40).map { HeldFigure.Step(place: isDown ? CGPoint(x: 100, y: 20 + 4 * CGFloat($0)) : CGPoint(x: 20 + 4 * CGFloat($0), y: 100), time: Double($0) / 120, azimuth: turned) }
            // The grain is new in every line: the middle of eight.
            let thick = try (0..<8).map { _ in try across(#require(HeldFigure.stroke(steps, tool: pen)), isDown: isDown) }.reduce(0, +) / 8
            let shown = (isDown ? tip.width : tip.height) / zoom
            #expect(abs(shown - thick) < max(1, thick / 8), "\(kind), turned \(turned), \(isDown ? "down" : "across"): \(shown) is shown, \(thick) is written")
        }
    }

    /// How thick PencilKit draws a line through (100, 100): all its ink over a good part of its length, as deep as it is at
    /// its deepest, as `WidthSampleTests` measures a grain. The widest pencil's is 5.8 across the page and 5.3 down it.
    private func across(_ line: PKStroke, isDown: Bool) throws -> CGFloat {
        let scale: CGFloat = 4, part = isDown ? CGRect(x: 70, y: 60, width: 60, height: 80) : CGRect(x: 60, y: 70, width: 80, height: 60)
        let image = try #require(PKDrawing(strokes: [line]).image(from: part, scale: scale).cgImage), w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let context = try #require(CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let depths = (0..<(isDown ? w : h)).map { place in
            (0..<(isDown ? h : w)).reduce(0) { $0 + Int(pixels[(isDown ? $1 * w + place : place * w + $1) * 4 + 3]) }
        }
        return try CGFloat(depths.reduce(0, +)) / CGFloat(max(#require(depths.max()), 1)) / scale
    }

    /// Whatever the tool shows over the page is gone the moment the page is touched: it does not
    /// stay behind while the pencil goes on.
    @Test(arguments: ToolKind.allCases.filter { $0 != .hand && $0.isHere }) func nothingStaysWhereThePencilCameDown(_ kind: ToolKind) throws {
        let store = NotebookStore(directory: tempDirectory()), id = store.create(title: "סטטיסטיקה א").id, name = "hover-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(HoverChoice.on.rawValue, forKey: HoverChoice.key)
        let view = NotebookCanvasView(store: store, notebookID: id, settings: defaults), tools = ToolState(defaults: defaults)
        view.tools = tools
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        let canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first), at = CGPoint(x: 300, y: 300), zoom = view.things.zoom
        let place = CGPoint(x: (at.x + view.things.offset.x) / zoom, y: (at.y + view.things.offset.y) / zoom)
        let points = [-40, 0, 40].map { PKStrokePoint(location: CGPoint(x: place.x + $0, y: place.y), timeOffset: 0, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1) }
        canvas.drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))])
        if tools.tool != kind { tools.tap(kind) }
        view.showTools()
        for mode in kind == .eraser ? EraserMode.allCases : [.whole] {
            if kind == .eraser { tools.style.eraser = mode }
            view.hover.show(at: at, angle: 0, asOnTheIPad: false)
            #expect(view.hover.shown != nil)
            let watcher = try #require(canvas.gestureRecognizers?.compactMap { $0 as? RestWatcher }.first)
            watcher.touchesBegan([UITouch()], with: UIEvent())
            #expect(view.hover.shown == nil)
            watcher.reset()
        }
    }
}
#endif
