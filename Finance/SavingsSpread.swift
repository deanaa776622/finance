import Charts
import SwiftUI

/// Sand between the invested curve and the cash dash, then a 0.02 mist down to the zero line.
struct SavingsSpread: View, Animatable {
    var upper: [CGPoint]
    var lower: [CGPoint]
    /// Cash swatch: the sand color.
    var sand: Color
    /// Screen y of amount 0. Nil hides the axis and the mist.
    var zeroY: CGFloat?
    var plot: CGRect
    var canvas: CGSize
    var lineReveal: CGFloat
    var fillReveal: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(lineReveal, fillReveal) }
        set {
            lineReveal = newValue.first
            fillReveal = newValue.second
        }
    }

    var body: some View {
        let paired = canvas.width > 1 && canvas.height > 1 && upper.count >= 2 && upper.count == lower.count
        ZStack {
            if paired, zeroY != nil {
                mist
            }
            if paired {
                fill.clipShape(Band(upper: upper, lower: lower))
            }
            strokes
        }
        .frame(width: canvas.width, height: canvas.height)
        .allowsHitTesting(false)
    }

    /// Samples in the chart overlay, while the proxy is valid.
    static func placed(_ series: [SavingsPoint], plot: CGRect, proxy: ChartProxy) -> [CGPoint] {
        var pts: [CGPoint] = []
        let dense = Monotone.samples(series.map { ($0.year, $0.amount) })
        pts.reserveCapacity(dense.count)
        for sample in dense {
            guard let x = proxy.position(forX: sample.0), let y = proxy.position(forY: sample.1) else { return [] }
            pts.append(CGPoint(x: plot.minX + x, y: plot.minY + y))
        }
        return pts
    }

    /// Flat sand under the dash, down to zero. The wedge above it stays the bright part.
    private var mist: some View {
        let haze = sand.opacity(0.02)
        return Canvas { context, size in
            guard let zeroY, let first = lower.first, let last = lower.last else { return }
            context.clip(to: reveal(fillReveal, in: size))
            context.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: max(0, zeroY))))
            var path = Path()
            path.move(to: CGPoint(x: first.x, y: first.y - 0.5))
            for point in lower.dropFirst() {
                path.addLine(to: CGPoint(x: point.x, y: point.y - 0.5))
            }
            path.addLine(to: CGPoint(x: last.x, y: zeroY))
            path.addLine(to: CGPoint(x: first.x, y: zeroY))
            path.closeSubpath()
            context.fill(path, with: .color(haze))
        }
    }

    /// Each slice fades from the curve to the dash. Copy avoids a darker seam where slices meet.
    private var fill: some View {
        let hi = sand.opacity(0.32)
        let lo = sand.opacity(0.02)
        let fade = Gradient(colors: [hi, lo])
        return Canvas { context, size in
            guard upper.count == lower.count, upper.count >= 2 else { return }
            context.clip(to: reveal(fillReveal, in: size))
            context.blendMode = .copy
            for i in 0..<upper.count - 1 {
                var rightTop = upper[i + 1]
                var rightLow = lower[i + 1]
                if i < upper.count - 2 {
                    rightTop.x += 0.5
                    rightLow.x += 0.5
                }
                var quad = Path()
                quad.move(to: upper[i])
                quad.addLine(to: rightTop)
                quad.addLine(to: rightLow)
                quad.addLine(to: lower[i])
                quad.closeSubpath()
                let from = CGPoint(x: (upper[i].x + upper[i + 1].x) / 2, y: (upper[i].y + upper[i + 1].y) / 2)
                let to = CGPoint(x: (lower[i].x + lower[i + 1].x) / 2, y: (lower[i].y + lower[i + 1].y) / 2)
                guard hypot(from.x - to.x, from.y - to.y) > 0.5 else { continue }
                context.fill(quad, with: .linearGradient(fade, startPoint: from, endPoint: to))
            }
        }
    }

    private var strokes: some View {
        Canvas { context, size in
            context.clip(to: reveal(lineReveal, in: size))
            zeroLine(&context)
            ink(&context, lower, .white.opacity(0.35), StrokeStyle(lineWidth: 1, lineCap: .butt, dash: [4, 4]))
            ink(&context, upper, .white.opacity(0.9), StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }

    private func reveal(_ amount: CGFloat, in size: CGSize) -> Path {
        let width = amount >= 1 ? size.width : max(0, plot.minX + plot.width * amount)
        return Path(CGRect(x: 0, y: 0, width: width, height: size.height))
    }

    /// Quieter than the dash, so zero stays a third layer.
    private func zeroLine(_ context: inout GraphicsContext) {
        guard let zeroY else { return }
        let y = min(max(zeroY, plot.minY), plot.maxY - 0.5)
        var axis = Path()
        axis.move(to: CGPoint(x: plot.minX, y: y))
        axis.addLine(to: CGPoint(x: plot.maxX, y: y))
        context.stroke(axis, with: .color(.white.opacity(0.22)), lineWidth: 1)
    }

    private func ink(_ context: inout GraphicsContext, _ pts: [CGPoint], _ color: Color, _ style: StrokeStyle) {
        guard let first = pts.first, pts.count >= 2 else { return }
        var path = Path()
        path.move(to: first)
        for point in pts.dropFirst() { path.addLine(to: point) }
        context.stroke(path, with: .color(color), style: style)
    }
}

/// Closed band. Clips the fill so paint cannot cross either line.
private struct Band: Shape {
    var upper: [CGPoint]
    var lower: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard let first = upper.first, upper.count == lower.count, upper.count >= 2 else { return path }
        path.move(to: first)
        for point in upper.dropFirst() { path.addLine(to: point) }
        for point in lower.reversed() { path.addLine(to: point) }
        path.closeSubpath()
        return path
    }
}

/// Fritsch–Carlson. Yearly samples stay on the curve; the segments in between stay monotone.
private enum Monotone {
    static func samples(_ series: [(Double, Double)], pieces: Int = 8) -> [(Double, Double)] {
        let n = series.count
        guard n >= 2, pieces > 0 else { return series }
        let xs = series.map(\.0)
        let ys = series.map(\.1)
        var delta = [Double](repeating: 0, count: n - 1)
        for i in 0..<n - 1 {
            let dx = xs[i + 1] - xs[i]
            delta[i] = dx == 0 ? 0 : (ys[i + 1] - ys[i]) / dx
        }
        var slope = [Double](repeating: 0, count: n)
        slope[0] = delta[0]
        slope[n - 1] = delta[n - 2]
        for i in 1..<n - 1 {
            slope[i] = delta[i - 1] * delta[i] > 0 ? (delta[i - 1] + delta[i]) / 2 : 0
        }
        for i in 0..<n - 1 where delta[i] != 0 {
            let a = slope[i] / delta[i]
            let b = slope[i + 1] / delta[i]
            let h = hypot(a, b)
            guard h > 3 else { continue }
            let t = 3 / h
            slope[i] = t * a * delta[i]
            slope[i + 1] = t * b * delta[i]
        }
        for i in 0..<n - 1 where delta[i] == 0 {
            slope[i] = 0
            slope[i + 1] = 0
        }
        var out: [(Double, Double)] = []
        out.reserveCapacity((n - 1) * pieces + 1)
        for i in 0..<n - 1 {
            let dx = xs[i + 1] - xs[i]
            let last = i == n - 2 ? pieces : pieces - 1
            for step in 0...last {
                let t = Double(step) / Double(pieces)
                let t2 = t * t
                let t3 = t2 * t
                let y = (2 * t3 - 3 * t2 + 1) * ys[i]
                    + (t3 - 2 * t2 + t) * dx * slope[i]
                    + (-2 * t3 + 3 * t2) * ys[i + 1]
                    + (t3 - t2) * dx * slope[i + 1]
                out.append((xs[i] + t * dx, y))
            }
        }
        return out
    }
}
