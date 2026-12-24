import UIKit

/// A graph as it lies in its box: lines and letters, so it is as sharp in a PDF as on the page.
nonisolated struct GraphLayout {
    private let graph: GraphBody
    private let plot: GraphPlot
    private let size: CGSize

    init(_ graph: GraphBody, size: CGSize) {
        (self.graph, self.size) = (graph, size)
        plot = GraphPlot(graph, width: size.width)
    }

    /// Where a place of the graph is in the box. The heights of a graph grow upwards.
    func point(_ place: CGPoint) -> CGPoint {
        CGPoint(x: plot.x.part(place.x) * size.width, y: (1 - plot.y.part(place.y)) * size.height)
    }

    /// The lines x = 0 and y = 0, or the sides of the box nearest to them.
    private var zero: CGPoint {
        let at = point(.zero)
        return CGPoint(x: min(max(0, at.x), size.width), y: min(max(0, at.y), size.height))
    }

    func draw(at origin: CGPoint, dark: Bool, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: origin.x, y: origin.y)
        let box = CGRect(origin: .zero, size: size)
        context.setFillColor(TextLook.graphPaper(dark: dark).cgColor)
        context.fill(box)
        context.clip(to: box)

        let grid = CGMutablePath(), across = plot.ticksX.map { point(CGPoint(x: $0.value, y: 0)).x }, down = plot.ticksY.map { point(CGPoint(x: 0, y: $0.value)).y }
        if graph.grid {
            for x in across { grid.addLines(between: [CGPoint(x: x, y: 0), CGPoint(x: x, y: size.height)]) }
            for y in down { grid.addLines(between: [CGPoint(x: 0, y: y), CGPoint(x: size.width, y: y)]) }
        }
        grid.addRect(box)
        stroke(grid, TextLook.quiet(dark: dark, 0.14), TextLook.rule, in: context)
        if graph.axes {
            let axes = CGMutablePath()
            axes.addLines(between: [CGPoint(x: 0, y: zero.y), CGPoint(x: size.width, y: zero.y)])
            axes.addLines(between: [CGPoint(x: zero.x, y: 0), CGPoint(x: zero.x, y: size.height)])
            stroke(axes, TextLook.quiet(dark: dark, 0.6), TextLook.graphAxis, in: context)
            words(across: across, down: down, dark: dark)
        }

        context.setLineJoin(.round)
        context.setLineCap(.round)
        for series in plot.series {
            let colour = PageImage.colour(series.colour, dark: dark)
            let path = CGMutablePath()
            for line in series.lines { path.addLines(between: line.map(point)) }
            stroke(path, colour, TextLook.graphLine, in: context)
        }
        for series in plot.series {
            if let place = series.point { mark(place, PageImage.colour(series.colour, dark: dark), dark: dark, in: context) }
        }
        for place in plot.special { mark(place, TextLook.quiet(dark: dark, 0.8), dark: dark, in: context) }
    }

    private func stroke(_ path: CGPath, _ colour: UIColor, _ width: CGFloat, in context: CGContext) {
        context.addPath(path)
        context.setStrokeColor(colour.cgColor)
        context.setLineWidth(width)
        context.strokePath()
    }

    // MARK: Letters

    /// As large as the box has room for.
    private var letter: CGFloat { min(12, max(7, size.width * 0.024)) }

    private func words(_ string: String, dark: Bool, ground: Bool = false) -> NSAttributedString {
        var look: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: letter), .foregroundColor: TextLook.quiet(dark: dark, 0.7)]
        if ground { look[.backgroundColor] = TextLook.graphPaper(dark: dark).withAlphaComponent(0.8) }
        return NSAttributedString(string: string, attributes: look)
    }

    /// The numbers under the axis of x and beside that of y, and the names at their ends.
    private func words(across: [CGFloat], down: [CGFloat], dark: Bool) {
        let gap = letter / 3
        if graph.numbers {
            let said = plot.ticksX.map { words($0.words, dark: dark, ground: true) }, widest = said.map { $0.size().width }.max() ?? 0
            let between = across.count > 1 ? across[1] - across[0] : size.width, each = max(1, Int(((widest + 2 * gap) / between).rounded(.up)))
            // Counted from 0, so the ones that stay are round.
            let first = plot.ticksX.firstIndex { $0.value == 0 } ?? 0
            for (i, words) in said.enumerated() where (i - first) % each == 0 && plot.ticksX[i].value != 0 {
                let room = words.size(), x = across[i] - room.width / 2
                guard x >= 0, x + room.width <= size.width else { continue }
                words.draw(at: CGPoint(x: x, y: min(zero.y + gap, size.height - room.height)))
            }
            for (i, tick) in plot.ticksY.enumerated() {
                let words = words(tick.words, dark: dark, ground: true), room = words.size(), y = down[i] - room.height / 2
                guard y >= 0, y + room.height <= size.height, tick.value != 0 || zero.x == 0 else { continue }
                words.draw(at: CGPoint(x: zero.x - gap - room.width < 0 ? zero.x + gap : zero.x - gap - room.width, y: y))
            }
        }
        if !graph.nameX.isEmpty {
            let name = words(graph.nameX, dark: dark, ground: true), room = name.size()
            name.draw(at: CGPoint(x: size.width - room.width - gap, y: max(0, zero.y - room.height - gap)))
        }
        if !graph.nameY.isEmpty {
            let name = words(graph.nameY, dark: dark, ground: true), room = name.size()
            name.draw(at: CGPoint(x: min(zero.x + gap, size.width - room.width), y: gap))
        }
    }

    /// A dot, and where it is.
    private func mark(_ place: CGPoint, _ colour: UIColor, dark: Bool, in context: CGContext) {
        let at = point(place), dot = TextLook.graphDot
        guard CGRect(origin: .zero, size: size).insetBy(dx: -dot, dy: -dot).contains(at) else { return }
        context.setFillColor(colour.cgColor)
        context.fillEllipse(in: CGRect(x: at.x - dot, y: at.y - dot, width: 2 * dot, height: 2 * dot))
        let words = words("(\(GraphBody.said(place.x)), \(GraphBody.said(place.y)))", dark: dark, ground: true), room = words.size()
        words.draw(at: CGPoint(x: min(at.x + dot, size.width - room.width), y: at.y - dot - room.height < 0 ? at.y + dot : at.y - dot - room.height))
    }
}
