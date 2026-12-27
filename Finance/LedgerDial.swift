import SwiftUI
import UIKit

#if DEBUG
/// Dotted leader that becomes an in-row dial only while the finger is down.
struct LedgerTrack: View {
    var field: LedgerField
    var expanded: Bool
    var value: Double
    var sand: Color
    var onOpen: () -> Void
    var onPreview: (Double) -> Void
    var onCommit: (Double) -> Void
    var onClose: () -> Void
    var onUndo: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var unfold: CGFloat = 0
    @State private var live: Double = 0
    @State private var dragOrigin: Double = 0
    @State private var lastTick: Int?
    @State private var axis: Axis?
    @State private var pressing = false
    @State private var lightHaptic = UIImpactFeedbackGenerator(style: .light)
    @State private var mediumHaptic = UIImpactFeedbackGenerator(style: .medium)

    private let pitch: CGFloat = 8

    var body: some View {
        ZStack {
            LedgerTape(unfold: unfold, value: live, field: field, pitch: pitch)
            LedgerNeedle(sand: sand, unfold: unfold)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .highPriorityGesture(hold)
        .onAppear { live = value }
        .onChange(of: value) { _, next in
            guard !pressing else { return }
            live = next
        }
        .onChange(of: expanded) { _, open in
            if open {
                live = value
                lastTick = field.tickIndex(value)
                lightHaptic.prepare()
                mediumHaptic.prepare()
            }
            let animation: Animation = reduceMotion ? .linear(duration: 0) : .easeOut(duration: 0.28)
            withAnimation(animation) { unfold = open ? 1 : 0 }
        }
        .accessibilityHidden(true)
    }

    private var hold: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesture in
                if !pressing {
                    pressing = true
                    dragOrigin = value
                    live = value
                    lastTick = field.tickIndex(value)
                    onOpen()
                }
                if axis == nil {
                    let dx = abs(gesture.translation.width)
                    let dy = abs(gesture.translation.height)
                    guard dx + dy >= 2 else { return }
                    axis = dy > dx && gesture.translation.height > 0 ? .vertical : .horizontal
                }
                guard axis == .horizontal else { return }
                let raw = dragOrigin - Double(gesture.translation.width / pitch) * field.step
                apply(field.resisted(raw), haptic: true)
            }
            .onEnded { gesture in
                defer {
                    pressing = false
                    axis = nil
                }
                if axis == .vertical, gesture.translation.height > 24 {
                    onUndo()
                    return
                }
                let snapped = field.snap(field.clamp(live))
                live = snapped
                onCommit(snapped)
                onClose()
            }
    }

    private func apply(_ next: Double, haptic: Bool) {
        live = next
        onPreview(field.clamp(next))
        guard haptic else { return }
        let tick = field.tickIndex(field.clamp(next))
        guard tick != lastTick else { return }
        lastTick = tick
        if field.isMajor(tick: tick) { mediumHaptic.impactOccurred() }
        else { lightHaptic.impactOccurred() }
    }
}
#endif
