import SwiftUI
import UIKit

/// Segmented choices. A locked control keeps a quieter knob so the current choice stays visible.
struct PaletteSegments: UIViewRepresentable {
    var titles: [String]
    var index: Int
    var enabled: Bool
    var off: Set<Int> = []
    var tint: UIColor?
    var titleInk: UIColor?
    var select: (Int) -> Void

    func makeUIView(context: Context) -> KindSegments {
        let control = KindSegments(items: titles)
        control.apportionsSegmentWidthsByContent = false
        control.setTitleTextAttributes([.foregroundColor: UIColor.secondaryLabel], for: .disabled)
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return control
    }

    func updateUIView(_ control: KindSegments, context: Context) {
        context.coordinator.select = select
        if control.numberOfSegments != titles.count {
            control.removeAllSegments()
            for (offset, title) in titles.enumerated() {
                control.insertSegment(withTitle: title, at: offset, animated: false)
            }
        }
        for (offset, title) in titles.enumerated() where control.titleForSegment(at: offset) != title {
            control.setTitle(title, forSegmentAt: offset)
        }
        let selected = titles.indices.contains(index) ? index : UISegmentedControl.noSegment
        context.coordinator.index = selected
        if control.selectedSegmentIndex != selected {
            control.selectedSegmentIndex = selected
        }
        // Keep the control enabled so the selected knob still draws. Interaction is what locks it.
        control.isEnabled = true
        for segment in 0..<control.numberOfSegments {
            let segmentOn = !enabled || !off.contains(segment)
            control.setEnabled(segmentOn, forSegmentAt: segment)
        }
        control.isUserInteractionEnabled = enabled
        control.selectedSegmentTintColor = enabled ? tint : tint?.withAlphaComponent(0.45)
        control.restingInk = titleInk
        control.applyTitle()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: KindSegments, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.intrinsicContentSize.width, height: uiView.intrinsicContentSize.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(select: select) }

    final class Coordinator: NSObject {
        var select: (Int) -> Void
        var index = 0
        init(select: @escaping (Int) -> Void) { self.select = select }
        @objc func changed(_ sender: UISegmentedControl) {
            let chosen = sender.selectedSegmentIndex
            guard sender.isUserInteractionEnabled, chosen >= 0, sender.isEnabledForSegment(at: chosen) else {
                if sender.selectedSegmentIndex != index {
                    sender.selectedSegmentIndex = index
                }
                (sender as? KindSegments)?.applyTitle()
                return
            }
            (sender as? KindSegments)?.beginTravel()
            select(chosen)
        }
    }
}

/// Selected title follows the kind color once the glass has landed on it. Until then it follows the track.
final class KindSegments: UISegmentedControl {
    var restingInk: UIColor?
    private var holding = false
    private var traveling = false
    private var sawFlight = false
    private var travelStarted: CFTimeInterval = 0
    private var link: CADisplayLink?
    private var watch: FlightWatch?

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        isEnabled && isUserInteractionEnabled && super.point(inside: point, with: event)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isEnabled, isUserInteractionEnabled else { return }
        holding = true
        applyTitle()
        super.touchesBegan(touches, with: event)
        applyTitle()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.holding else { return }
            self.applyTitle()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isEnabled, isUserInteractionEnabled else { return }
        holding = false
        if let point = touches.first?.location(in: self),
           let index = segmentIndex(at: point),
           index != selectedSegmentIndex,
           isEnabledForSegment(at: index) {
            beginTravel()
        }
        super.touchesEnded(touches, with: event)
        applyTitle()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isEnabled, isUserInteractionEnabled else { return }
        holding = false
        super.touchesCancelled(touches, with: event)
        applyTitle()
    }

    deinit { link?.invalidate() }

    /// The chosen word sits on the gray track until the glass knob is actually over it.
    func beginTravel() {
        traveling = true
        sawFlight = false
        travelStarted = CACurrentMediaTime()
        applyTitle()
        guard link == nil else { return }
        let watch = FlightWatch()
        watch.control = self
        self.watch = watch
        let link = CADisplayLink(target: watch, selector: #selector(FlightWatch.tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    fileprivate func watchFlight() {
        guard traveling else { stopWatch(); return }
        if glassHasLanded() {
            traveling = false
            stopWatch()
            applyTitle()
            return
        }
        // ponytail: if the glass view can't be seen, don't leave the word on the track forever
        if CACurrentMediaTime() - travelStarted > 1 {
            traveling = false
            stopWatch()
            applyTitle()
        }
    }

    func applyTitle() {
        if isUserInteractionEnabled {
            setTitleTextAttributes(nil, for: .normal)
        } else {
            setTitleTextAttributes([.foregroundColor: UIColor.tertiaryLabel], for: .normal)
        }
        guard let restingInk else {
            setTitleTextAttributes(nil, for: .selected)
            setTitleTextAttributes(nil, for: [.selected, .highlighted])
            return
        }
        let track: UIColor = traitCollection.userInterfaceStyle == .dark ? .white : .black
        let onTrack = holding || traveling
        setTitleTextAttributes([.foregroundColor: onTrack ? track : restingInk], for: .selected)
        setTitleTextAttributes([.foregroundColor: track], for: [.selected, .highlighted])
        for segment in 0..<numberOfSegments {
            guard let title = titleForSegment(at: segment) else { continue }
            setTitle(title, forSegmentAt: segment)
        }
    }

    private func stopWatch() {
        link?.invalidate()
        link = nil
        watch = nil
    }

    /// True once the moving glass sits on the selected option, which is when its color is showing.
    private func glassHasLanded() -> Bool {
        guard !holding, selectedSegmentIndex >= 0, numberOfSegments > 0 else { return false }
        let pills = glassPills()
        let segmentWidth = bounds.width / CGFloat(numberOfSegments)
        let target = (CGFloat(selectedSegmentIndex) + 0.5) * segmentWidth
        if let moving = pills.first(where: isMoving) {
            sawFlight = true
            guard let frame = presentedFrame(of: moving) else { return false }
            return abs(frame.midX - target) < segmentWidth * 0.28
        }
        return sawFlight
    }

    private func glassPills() -> [UIView] {
        guard numberOfSegments > 0, bounds.width > 0 else { return [] }
        let segmentWidth = bounds.width / CGFloat(numberOfSegments)
        var candidates: [UIView] = []
        func walk(_ view: UIView) {
            if view !== self, !(view is UILabel) {
                let frame = view.convert(view.bounds, to: self)
                if frame.width > segmentWidth * 0.5,
                   frame.width < segmentWidth * 2.5,
                   frame.width < bounds.width * 0.8,
                   frame.height > bounds.height * 0.45 {
                    candidates.append(view)
                }
            }
            view.subviews.forEach(walk)
        }
        walk(self)
        return candidates
    }

    private func isMoving(_ view: UIView) -> Bool {
        guard let presentation = view.layer.presentation() else { return false }
        return abs(presentation.frame.midX - view.layer.frame.midX) > 0.5
            || abs(presentation.frame.width - view.bounds.width) > 0.5
    }

    private func presentedFrame(of view: UIView) -> CGRect? {
        guard let presentation = view.layer.presentation(), let superview = view.superview else { return nil }
        return superview.convert(presentation.frame, to: self)
    }

    private func segmentIndex(at point: CGPoint) -> Int? {
        guard numberOfSegments > 0, bounds.width > 0 else { return nil }
        let index = Int(point.x / (bounds.width / CGFloat(numberOfSegments)))
        guard (0..<numberOfSegments).contains(index) else { return nil }
        return index
    }

    private final class FlightWatch: NSObject {
        weak var control: KindSegments?
        @objc func tick() { control?.watchFlight() }
    }
}
