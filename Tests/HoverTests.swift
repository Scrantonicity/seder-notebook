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
        #expect(HoverMark.of(.fountainPen, style) == .tip(style.width(of: .fountainPen), broad: true))
        #expect(HoverMark.of(.shapes, style) == .tip(style.width(of: .shapes), broad: false))
        style.eraser = .part
        #expect(HoverMark.of(.eraser, style) == .ring(style.width(of: .eraser)))
        style.eraser = .whole
        #expect(HoverMark.of(.eraser, style) == .taken && HoverMark.of(.lasso, style) == .taken)
        #expect(HoverMark.of(.hand, style) == nil)
    }

    /// The tip is as wide as the line that would land, which is not the number on the slider. The figures, the tape and the
    /// laser are drawn by the app, as wide as they are set.
    @Test(arguments: [(ToolKind.ballPen, 5, 3.74), (.pencil, 10, 3.95), (.fountainPen, 8, 8), (.highlighter, 20, 17), (.shapes, 5, 5), (.tape, 20, 20), (.laser, 5, 5)] as [(kind: ToolKind, width: CGFloat, thick: CGFloat)])
    func theTipIsAsWideAsTheLine(_ tool: (kind: ToolKind, width: CGFloat, thick: CGFloat)) throws {
        var style = ToolStyle()
        style.customWidth = tool.width
        guard case .tip(let width, _) = HoverMark.of(tool.kind, style) else { Issue.record("no tip"); return }
        #expect(abs(width - tool.thick) < 0.01, "\(width)")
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

    /// PencilKit has a tip of its own under a hovering pencil, as wide as its own pen. The app's pen has other widths, so
    /// with its bar only the app's tip is shown, as thick as the line that would land; with Apple's tray PencilKit's stays.
    @Test func aPenShowsItsOwnWidthAndNoOther() throws {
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
        for kind in [ToolKind.ballPen, .pencil, .highlighter] {
            if tools.tool != kind { tools.tap(kind) }
            // A tool that leaves no ink holds the canvas' own gestures, and gives them back after it.
            for writes in [false, true] {
                view.things.toolWrites = writes
                view.things.gate()
            }
            #expect(!theirs.isEnabled, "\(kind)")
            for width in [0.5, 3, 8] as [CGFloat] {
                tools.style.customWidth = width
                view.hover.show(at: at, angle: 0, asOnTheIPad: true)
                let thick = max(tools.style.drawn(of: kind) * view.things.zoom, 1)
                #expect(abs((view.hover.shown?.boundingBoxOfPath.width ?? 0) - thick) < 0.01, "\(kind), \(width)")
            }
        }
        // With the objects in hand the pencil writes nothing.
        objects.mode = .objects
        view.hover.show(at: at, angle: 0, asOnTheIPad: true)
        #expect(view.hover.shown == nil && !theirs.isEnabled)
        objects.mode = .ink
        defaults.set(true, forKey: InputSettings.systemTools)
        view.showTools()
        #expect(theirs.isEnabled)
        view.hover.show(at: at, angle: 0, asOnTheIPad: true)
        #expect(view.hover.shown == nil)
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
