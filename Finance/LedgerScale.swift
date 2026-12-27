import Foundation

#if DEBUG
/// Tick size and real bounds for one adjustable savings field.
enum LedgerField: Hashable {
    case cost, withdraw, rate, pmt

    var step: Double {
        switch self {
        case .cost: 10_000
        case .withdraw: 0.05
        case .rate: 0.1
        case .pmt: 1_000
        }
    }

    var lower: Double { 0 }

    /// Percents stop at 100. Amounts have no ceiling.
    var upper: Double? {
        switch self {
        case .withdraw, .rate: 100
        case .cost, .pmt: nil
        }
    }

    var isPercent: Bool {
        switch self {
        case .withdraw, .rate: true
        case .cost, .pmt: false
        }
    }

    func clamp(_ value: Double) -> Double {
        var next = max(lower, value)
        if let upper { next = min(upper, next) }
        return next
    }

    func snap(_ value: Double) -> Double {
        clamp((value / step).rounded() * step)
    }

    /// Soft pull only past a real bound. Amounts stay free above zero.
    func resisted(_ value: Double) -> Double {
        if value < lower { return lower + (value - lower) * 0.35 }
        if let upper, value > upper { return upper + (value - upper) * 0.35 }
        return value
    }

    func tickIndex(_ value: Double) -> Int {
        Int((value / step).rounded())
    }

    func isMajor(tick: Int) -> Bool { tick.isMultiple(of: 10) }
}

enum LedgerScaleCheck {
    static func run() {
        assert(LedgerField.cost.snap(14_000) == 10_000)
        assert(LedgerField.cost.snap(-3) == 0)
        assert(LedgerField.cost.clamp(9_000_000) == 9_000_000)
        assert(LedgerField.withdraw.snap(4.02) == 4.00)
        assert(LedgerField.withdraw.clamp(140) == 100)
        assert(LedgerField.rate.snap(7.04) == 7.0)
        assert(LedgerField.pmt.snap(13_500) == 14_000)
        assert(LedgerField.pmt.resisted(-2_000) > -2_000)
        assert(LedgerField.cost.isMajor(tick: 10))
        assert(!LedgerField.cost.isMajor(tick: 11))
    }
}
#endif
