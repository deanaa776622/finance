import SwiftUI

#if DEBUG
/// Resting dots, or the tick tape that replaces them. No numbers on the ticks.
struct LedgerTape: View {
    var unfold: CGFloat
    var value: Double
    var field: LedgerField
    var pitch: CGFloat

    var body: some View {
        Canvas { context, size in
            let midY = size.height / 2
            if unfold < 0.98 {
                dots(in: &context, size: size, midY: midY)
            }
            if unfold > 0.02 {
                ticks(in: &context, size: size, midY: midY)
            }
        }
        .mask(fade)
        .allowsHitTesting(false)
    }

    private var fade: some View {
        LinearGradient(stops: Self.fadeStops, startPoint: .leading, endPoint: .trailing)
    }

    /// Center 40% stays solid. Both sides ease out to zero.
    private static let fadeStops: [Gradient.Stop] = {
        var stops: [Gradient.Stop] = []
        for i in 0...8 {
            let t = Double(i) / 8
            stops.append(.init(color: .white.opacity(ease(t)), location: t * 0.30))
        }
        stops.append(.init(color: .white, location: 0.30))
        stops.append(.init(color: .white, location: 0.70))
        for i in 0...8 {
            let t = Double(i) / 8
            stops.append(.init(color: .white.opacity(ease(1 - t)), location: 0.70 + t * 0.30))
        }
        return stops
    }()

    private static func ease(_ t: Double) -> Double {
        let x = min(1, max(0, t))
        return x * x * (3 - 2 * x)
    }

    private func dots(in context: inout GraphicsContext, size: CGSize, midY: CGFloat) {
        let spacing: CGFloat = 7
        let diameter: CGFloat = 1.2
        let fade = 1 - unfold
        guard fade > 0.01, size.width > diameter else { return }
        var x = diameter / 2
        while x <= size.width - diameter / 2 {
            let rect = CGRect(x: x - diameter / 2, y: midY - diameter / 2, width: diameter, height: diameter)
            context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.14 * fade)))
            x += spacing
        }
    }

    private func ticks(in context: inout GraphicsContext, size: CGSize, midY: CGFloat) {
        let appear = unfold
        let center = size.width / 2
        let originTick = value / field.step
        let first = Int(floor(originTick - Double(center / pitch) - 2))
        let last = Int(ceil(originTick + Double(center / pitch) + 2))
        for tick in first...last {
            let x = center + CGFloat(Double(tick) - originTick) * pitch
            guard x >= -2, x <= size.width + 2 else { continue }
            let major = field.isMajor(tick: tick)
            let height = (major ? 18 : 10) * appear + 1.2 * (1 - appear)
            let width = (major ? 1.5 : 1) * appear + 1.2 * (1 - appear)
            let rect = CGRect(x: x - width / 2, y: midY - height / 2, width: width, height: height)
            context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(.white.opacity(appear)))
        }
    }
}

/// Fixed sand needle. The tape slides under it.
struct LedgerNeedle: View {
    var sand: Color
    var unfold: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            Triangle()
                .fill(sand)
                .frame(width: 7, height: 4)
            Rectangle()
                .fill(sand)
                .frame(width: 1.5, height: 18)
        }
        .opacity(unfold)
        .allowsHitTesting(false)
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
#endif
