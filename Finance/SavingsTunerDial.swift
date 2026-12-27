import SwiftUI

#if DEBUG
extension SavingsTunerView {
    struct DialOrigin {
        var cost: String
        var withdraw: String
        var rate: String
        var pmt: String
        var years: String
        var horizon: Double?
        var plan: SavingsPlan?
        var targetTotal: Decimal?
        var wrote: Bool
    }

    func ledgerValue(_ field: Field) -> Double {
        switch field {
        case .cost: NSDecimalNumber(decimal: NumberParse.decimal(costText) ?? 0).doubleValue
        case .withdraw: NumberParse.double(withdrawText) ?? 0
        case .rate: NumberParse.double(rateText) ?? 0
        case .pmt: NSDecimalNumber(decimal: NumberParse.decimal(pmtText) ?? 0).doubleValue
        case .years: 0
        }
    }

    /// Same width as the longest adjustable label, so every track starts on one vertical line.
    func ledgerLabel(_ title: String) -> some View {
        ZStack(alignment: .leading) {
            Text("月投資額").hidden().accessibilityHidden(true)
            Text(title)
        }
    }

    /// Shared trailing column. A longer amount can still grow and shorten that row's track.
    func ledgerValue<Value: View>(@ViewBuilder _ value: () -> Value) -> some View {
        value()
            .frame(minWidth: 120, alignment: .trailing)
    }

    func ledgerTrack(_ field: Field) -> some View {
        LedgerTrack(
            field: ledgerField(field),
            expanded: dialOpen == field,
            value: ledgerValue(field),
            sand: palette.cash,
            onOpen: { openDial(field) },
            onPreview: { previewDial(field, $0) },
            onCommit: { commitDial(field, $0) },
            onClose: { closeDial(keepValue: true) },
            onUndo: undoDial
        )
    }

    func openDial(_ field: Field) {
        if dialOpen != nil, dialOpen != field {
            closeDial(keepValue: true)
        }
        self.field = nil
        dialOrigin = DialOrigin(
            cost: costText,
            withdraw: withdrawText,
            rate: rateText,
            pmt: pmtText,
            years: yearsText,
            horizon: horizon,
            plan: portfolio.savings,
            targetTotal: portfolio.targetTotal,
            wrote: false
        )
        dialHolding = true
        dialOpen = field
    }

    func previewDial(_ field: Field, _ value: Double) {
        writeDial(field, value)
        dialHolding = true
    }

    func commitDial(_ field: Field, _ value: Double) {
        writeDial(field, value)
        dialHolding = false
        persist()
        dialOrigin?.wrote = true
    }

    func closeDial(keepValue: Bool) {
        guard dialOpen != nil else { return }
        if keepValue {
            dialHolding = false
            persist()
        }
        dialOpen = nil
        dialHolding = false
    }

    func undoDial() {
        guard let origin = dialOrigin else {
            dialOpen = nil
            return
        }
        dialHolding = true
        costText = origin.cost
        withdrawText = origin.withdraw
        rateText = origin.rate
        pmtText = origin.pmt
        yearsText = origin.years
        horizon = origin.horizon
        portfolio.restoreSavingsPreview(origin.plan, targetTotal: origin.targetTotal)
        baseline = origin.plan
        dialOpen = nil
        if origin.wrote, let plan = origin.plan {
            portfolio.setSavings(plan)
            baseline = plan
        } else if origin.wrote, origin.plan == nil {
            portfolio.restoreSavingsPreview(nil, targetTotal: origin.targetTotal)
        }
        dialHolding = false
        publishGoal()
        if horizon != nil { applyHorizon() } else { syncYears() }
    }

    private func writeDial(_ field: Field, _ value: Double) {
        switch field {
        case .cost:
            costText = NumberParse.grouped(Decimal(value))
        case .withdraw:
            withdrawText = percentText(value)
        case .rate:
            rateText = percentText(value)
        case .pmt:
            horizon = nil
            pmtText = contributionText(Decimal(value))
            syncYears()
        case .years:
            break
        }
    }

    private func ledgerField(_ field: Field) -> LedgerField {
        switch field {
        case .cost: .cost
        case .withdraw: .withdraw
        case .rate: .rate
        case .pmt: .pmt
        case .years: .cost
        }
    }
}
#endif
