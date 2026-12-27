import SwiftUI

struct SavingsTunerView: View {
    var showsChrome = false
    var sideColumn = false
    var topColumn = false
    var assetGroups = AssetGroups()
    @Environment(Portfolio.self) var portfolio
    @Environment(Palette.self) var palette
    @AppStorage("hideAmounts") private var hideAmounts = false
    @AppStorage(ProPreview.key) private var isPro = false
    #if DEBUG
    @AppStorage(ProPreview.freshKey) private var isFresh = false
    #endif
    @FocusState var field: Field?
    @State var costText = ""
    @State var withdrawText = ""
    @State var rateText = ""
    @State var pmtText = ""
    @State var yearsText = ""
    /// Nil asks “given this monthly amount, how many years?” A number asks the other way.
    @State var horizon: Double?
    @State var baseline: SavingsPlan?
    @State private var goalOpen = false
    @State private var planOpen = false
    @State private var statusOpen = false
    @State private var listOrigin: CGPoint = .zero
    @State private var goalRail = Rail()
    @State private var planRail = Rail()
    @State private var statusRail = Rail()
    /// Bumped after a group finishes opening, so the rail reads the settled row bottom.
    @State private var railEpoch = 0
    #if DEBUG
    @State var dialOpen: Field?
    @State var dialHolding = false
    @State var dialOrigin: DialOrigin?
    #endif

    enum Field: Hashable { case cost, withdraw, rate, pmt, years }

    var body: some View {
        groups
            .modifier(PortfolioMenu(
                showsChrome: showsChrome,
                sideColumn: sideColumn,
                topColumn: topColumn,
                bottomBar: false,
                showsSort: false,
                groups: assetGroups
            ))
            .onAppear(perform: load)
            #if DEBUG
            .onChange(of: isFresh) { _, _ in load() }
            #endif
            .onChange(of: costText) { _, _ in followInputs() }
            .onChange(of: withdrawText) { _, _ in followInputs() }
            .onChange(of: rateText) { _, _ in followInputs() }
            .onChange(of: pmtText, notePayment)
            .onChange(of: yearsText) { _, _ in
                guard field == .years else { return }
                applyHorizon()
            }
            .onChange(of: portfolio.allocableTotal) { _, _ in
                if horizon != nil { applyHorizon() } else { syncYears() }
            }
            .onChange(of: field) { old, now in
                finishPercent(old)
                #if DEBUG
                if now != nil { closeDial(keepValue: true) }
                #endif
            }
            .onChange(of: horizonNote) { _, _ in
                railEpoch += 1
            }
    }

    private var groups: some View {
        List {
            goalSection
            planSection
            statusSection
            if isPro, let outlook = draftOutlook {
                Section {
                    SavingsCurve(outlook: outlook, shown: showsChrome)
                        .groupPlainRow()
                        #if DEBUG
                        .onTapGesture { closeDial(keepValue: true) }
                        #endif
                }
            }
        }
        .listStyle(.plain)
        .listSectionSeparator(.hidden)
        .listSectionSpacing(0)
        .environment(\.defaultMinListHeaderHeight, 0)
        .scrollContentBackground(.hidden)
        .background(palette.ground)
        .contentMargins(.top, ScrollFade.depth - 18, for: .scrollContent)
        .contentMargins(.bottom, ScrollFade.depth + 8, for: .scrollContent)
        .onGeometryChange(for: CGPoint.self) {
            let frame = $0.frame(in: .global)
            return CGPoint(x: frame.minX, y: frame.minY)
        } action: { listOrigin = $0 }
        .overlay(alignment: .topLeading) { groupRails }
        .scrollEdgeFade()
        .scrollDismissesKeyboard(.interactively)
        #if DEBUG
        .background {
            palette.ground
                .contentShape(Rectangle())
                .onTapGesture { closeDial(keepValue: true) }
        }
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") {
                    if field == .pmt, horizon != nil { applyHorizon() }
                    field = nil
                }
            }
        }
    }

    private var goalSection: some View {
        Section {
            GroupTitle(title: "目標", value: targetAmountText, open: goalOpen, valueMuted: true, titleFrame: { goalRail.title = $0 }) {
                #if DEBUG
                closeDial(keepValue: true)
                #endif
                toggle($goalOpen, $goalRail)
            }
            .groupHeaderChrome()
            if goalOpen {
                moneyRow("年花費", text: $costText, field: .cost)
                    .groupCardRow(isFirst: true, isLast: false)
                percentRow("提領率", text: $withdrawText, focus: .withdraw)
                    .groupCardRow(isFirst: false, isLast: true, measureID: railEpoch) { goalRail.bottom = $0 }
            }
        }
        .foregroundStyle(palette.ink)
    }

    private var planSection: some View {
        Group {
            if isPro {
                Section {
                    GroupTitle(title: "計畫", value: planTimeText, open: planOpen, valueMuted: true, titleFrame: { planRail.title = $0 }) {
                        #if DEBUG
                        closeDial(keepValue: true)
                        #endif
                        toggle($planOpen, $planRail)
                    }
                    .groupHeaderChrome()
                    if planOpen {
                        percentRow("年報酬率", text: $rateText, focus: .rate)
                            .groupCardRow(isFirst: true, isLast: false)
                        moneyRow("月投資額", text: $pmtText, field: .pmt, keepSign: true)
                            .groupCardRow(isFirst: false, isLast: false)
                        yearsRow
                            .groupCardRow(isFirst: false, isLast: horizonNote == nil, measureID: railEpoch) {
                                if horizonNote == nil { planRail.bottom = $0 }
                            }
                            #if DEBUG
                            .simultaneousGesture(TapGesture().onEnded { closeDial(keepValue: true) })
                            #endif
                        if let note = horizonNote {
                            Text(note)
                                .font(.footnote)
                                .foregroundStyle(palette.quietInk)
                                .groupCardRow(isFirst: false, isLast: true, measureID: railEpoch) { planRail.bottom = $0 }
                                #if DEBUG
                                .onTapGesture { closeDial(keepValue: true) }
                                #endif
                        }
                    }
                }
                .foregroundStyle(palette.ink)
            } else {
                SavingsPlanLocked(titleFrame: { planRail.title = $0 })
            }
        }
    }

    private var statusSection: some View {
        Section {
            GroupTitle(title: "現狀", value: currentAssetsText, open: statusOpen, valueMuted: true, titleFrame: { statusRail.title = $0 }) {
                #if DEBUG
                closeDial(keepValue: true)
                #endif
                toggle($statusOpen, $statusRail)
            }
            .groupHeaderChrome()
            if statusOpen {
                #if DEBUG
                liquidAssetsRow(isLast: false)
                LabeledContent("額外收入") {
                    Text(incomeShortfallText)
                        .monospacedDigit()
                        .foregroundStyle(palette.quietInk)
                }
                .groupCardRow(isFirst: false, isLast: true, measureID: railEpoch) { statusRail.bottom = $0 }
                .onTapGesture { closeDial(keepValue: true) }
                #else
                liquidAssetsRow(isLast: true)
                #endif
            }
        }
        .foregroundStyle(palette.ink)
    }

    private func liquidAssetsRow(isLast: Bool) -> some View {
        LabeledContent("目前流動資產") {
            Text(currentAssetsText)
                .monospacedDigit()
                .foregroundStyle(palette.quietInk)
        }
        .groupCardRow(isFirst: true, isLast: isLast, measureID: isLast ? railEpoch : 0) { y in
            if isLast { statusRail.bottom = y }
        }
        #if DEBUG
        .onTapGesture { closeDial(keepValue: true) }
        #endif
    }

    private func notePayment(_ old: String, _ new: String) {
        #if DEBUG
        let dialing = dialOpen == .pmt
        #else
        let dialing = false
        #endif
        guard field == .pmt || dialing else { return }
        if let solved = solvedPayment(),
           let shown = NumberParse.decimal(new),
           shown == solved || shown == -solved {
            let text = contributionText(solved)
            if pmtText != text { pmtText = text }
            return
        }
        if NumberParse.decimal(old) == NumberParse.decimal(new) { return }
        horizon = nil
        persist()
        syncYears()
    }

    private var groupRails: some View {
        ZStack(alignment: .topLeading) {
            GroupRail(title: goalRail.title, bottom: goalOpen ? goalRail.bottom : nil, origin: listOrigin)
            GroupRail(title: planRail.title, bottom: planRowsOpen ? planRail.bottom : nil, origin: listOrigin)
            GroupRail(title: statusRail.title, bottom: statusOpen ? statusRail.bottom : nil, origin: listOrigin)
        }
        .allowsHitTesting(false)
    }

    /// Free plan stays shut. A collapsed group keeps only the title-height rail.
    private var planRowsOpen: Bool { isPro && planOpen }

    private func toggle(_ open: Binding<Bool>, _ rail: Binding<Rail>) {
        let opening = !open.wrappedValue
        withAnimation {
            open.wrappedValue.toggle()
        } completion: {
            guard opening else { return }
            railEpoch += 1
            // List keeps the inserted row's global frame until the next layout.
            DispatchQueue.main.async { railEpoch += 1 }
        }
        guard opening else {
            var next = rail.wrappedValue
            next.bottom = nil
            rail.wrappedValue = next
            return
        }
    }

    private var horizonNote: String? {
        guard let payment = draft?.monthlyContribution else { return nil }
        if horizon == 0 {
            if payment > 0 { return "要現在補上，距離目標才是 0" }
            if payment < 0 { return "現在可提領，距離目標仍是 0" }
            return nil
        }
        return payment < 0 ? "不必再投入，每月可從目前資產提領" : nil
    }

    private var draft: SavingsPlan? {
        guard let cost = NumberParse.decimal(costText), cost >= 0,
              let withdrawal = NumberParse.double(withdrawText), withdrawal >= 0, withdrawal <= 100,
              let rate = NumberParse.double(rateText), rate >= 0, rate <= 100,
              let pmt = NumberParse.decimal(pmtText)
        else { return nil }
        return SavingsPlan(
            annualCost: cost,
            annualRatePercent: rate,
            withdrawalRatePercent: withdrawal,
            monthlyContribution: pmt,
            retirementYears: horizon
        )
    }

    private var targetAmountText: String {
        guard let cost = NumberParse.decimal(costText), cost >= 0,
              let withdrawal = NumberParse.double(withdrawText), withdrawal > 0, withdrawal <= 100,
              let amount = SavingsMath.targetAmount(cost: cost, withdrawalRatePercent: withdrawal)
        else { return costText.isEmpty && withdrawText.isEmpty ? "尚未設定" : "提領率需大於 0" }
        return MoneyFormat.string(amount, hidden: hideAmounts)
    }

    private var currentAssetsText: String {
        MoneyFormat.string(portfolio.allocableTotal, hidden: hideAmounts)
    }

    private var planTimeText: String {
        if portfolio.savings == nil, yearsText.isEmpty { return "尚未設定" }
        return yearsText.isEmpty ? "--" : "\(yearsText) 年"
    }

    #if DEBUG
    /// Spending not covered by withdrawing from today's assets at the set rate.
    private var incomeShortfallText: String {
        guard let cost = NumberParse.decimal(costText), cost >= 0,
              let withdrawal = NumberParse.double(withdrawText), withdrawal >= 0, withdrawal <= 100
        else { return "—" }
        let gap = SavingsMath.incomeShortfall(
            cost: cost,
            presentValue: portfolio.allocableTotal,
            withdrawalRatePercent: withdrawal
        )
        return MoneyFormat.string(gap, hidden: hideAmounts)
    }
    #endif

    private var draftOutlook: SavingsOutlook? {
        draft.map { SavingsMath.outlook(plan: $0, presentValue: portfolio.allocableTotal) }
    }

    private var yearsRow: some View {
        HStack {
            Text("達標時間")
            Spacer()
            TextField("0", text: $yearsText)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .focused($field, equals: .years)
                .frame(width: 72)
            Text("年").foregroundStyle(palette.quietInk)
        }
        .foregroundStyle(palette.ink)
    }

    private func percentRow(_ title: String, text: Binding<String>, focus: Field) -> some View {
        HStack {
            #if DEBUG
            ledgerLabel(title)
            ledgerTrack(focus)
            ledgerValue {
                HStack(spacing: 0) {
                    TextField("0", text: text)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .focused($field, equals: focus)
                        .frame(width: 72)
                    Text("%").foregroundStyle(palette.quietInk)
                }
            }
            #else
            Text(title)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .focused($field, equals: focus)
                .frame(width: 72)
            Text("%").foregroundStyle(palette.quietInk)
            #endif
        }
        .foregroundStyle(palette.ink)
        #if DEBUG
        .simultaneousGesture(TapGesture().onEnded {
            if dialOpen != nil, dialOpen != focus { closeDial(keepValue: true) }
        })
        #endif
    }

    private func moneyRow(
        _ title: String,
        text: Binding<String>,
        field: Field,
        keepSign: Bool = false
    ) -> some View {
        HStack {
            #if DEBUG
            ledgerLabel(title)
            ledgerTrack(field)
            ledgerValue { moneyValue(text, field: field, keepSign: keepSign) }
            #else
            Text(title)
            Spacer()
            moneyValue(text, field: field, keepSign: keepSign)
            #endif
        }
        .foregroundStyle(palette.ink)
        .accessibilityElement(children: .combine)
    }

    private func moneyValue(_ text: Binding<String>, field: Field, keepSign: Bool) -> some View {
        HStack(spacing: 0) {
            if keepSign, text.wrappedValue.hasPrefix("-") {
                Text("−")
                    .accessibilityHidden(true)
            }
            TextField("0", text: keepSign ? magnitude(text) : grouped(text))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .focused($field, equals: field)
                .fixedSize(horizontal: keepSign && text.wrappedValue.hasPrefix("-"), vertical: false)
                .frame(
                    minWidth: keepSign && text.wrappedValue.hasPrefix("-") ? 0 : 120,
                    alignment: .trailing
                )
        }
    }

    private func grouped(_ text: Binding<String>) -> Binding<String> {
        Binding(
            get: { text.wrappedValue },
            set: { text.wrappedValue = NumberParse.grouped($0) }
        )
    }

    /// The number pad drops a minus typed into the field. Keep it beside the digits.
    private func magnitude(_ text: Binding<String>) -> Binding<String> {
        Binding(
            get: {
                let raw = text.wrappedValue
                return raw.hasPrefix("-") ? String(raw.dropFirst()) : raw
            },
            set: { raw in
                let body = NumberParse.grouped(raw)
                let negative = text.wrappedValue.hasPrefix("-")
                let next = negative && !body.isEmpty ? "-\(body)" : body
                if text.wrappedValue != next { text.wrappedValue = next }
            }
        )
    }

    private func load() {
        guard let plan = portfolio.savings else {
            horizon = nil
            costText = ""
            withdrawText = ""
            rateText = ""
            pmtText = ""
            yearsText = ""
            baseline = nil
            portfolio.noteGoal(cost: nil, withdrawalRatePercent: nil)
            return
        }
        horizon = plan.retirementYears
        costText = NumberParse.grouped(plan.annualCost)
        withdrawText = percentText(plan.withdrawalRatePercent)
        rateText = percentText(plan.annualRatePercent)
        pmtText = contributionText(plan.monthlyContribution)
        if let years = plan.retirementYears {
            yearsText = yearsLabel(years)
        }
        baseline = plan
        if horizon != nil { applyHorizon() } else { syncYears() }
    }

    /// Two decimals once the field is no longer being edited. A trailing dot still counts.
    private func finishPercent(_ focus: Field?) {
        switch focus {
        case .withdraw:
            let shown = percentText(withdrawText)
            if withdrawText != shown { withdrawText = shown }
        case .rate:
            let shown = percentText(rateText)
            if rateText != shown { rateText = shown }
        default:
            break
        }
    }

    private func percentText(_ text: String) -> String {
        var raw = text
        if raw.hasSuffix(".") { raw.removeLast() }
        guard let value = NumberParse.double(raw) else { return text }
        return percentText(value)
    }

    func percentText(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    /// Cost and rate keep whichever question was asked last.
    private func followInputs() {
        publishGoal()
        if horizon != nil { applyHorizon() } else { persist(); syncYears() }
    }

    /// The docked card reads the portfolio, not these fields. A goal alone is enough to leave 尚未設定.
    func publishGoal() {
        guard portfolio.savings == nil else { return }
        if costText.isEmpty || withdrawText.isEmpty {
            portfolio.noteGoal(cost: nil, withdrawalRatePercent: nil)
            return
        }
        guard let cost = NumberParse.decimal(costText),
              let withdrawal = NumberParse.double(withdrawText) else { return }
        portfolio.noteGoal(cost: cost, withdrawalRatePercent: withdrawal)
    }

    private func solvedPayment() -> Decimal? {
        guard let years = horizon, years >= 0,
              let cost = NumberParse.decimal(costText),
              let withdrawal = NumberParse.double(withdrawText), withdrawal > 0, withdrawal <= 100,
              let rate = NumberParse.double(rateText), rate >= 0, rate <= 100,
              let future = SavingsMath.targetAmount(cost: cost, withdrawalRatePercent: withdrawal)
        else { return nil }
        return SavingsMath.monthlyContribution(
            years: years,
            annualRatePercent: rate,
            presentValue: portfolio.allocableTotal,
            futureValue: future
        )
    }

    func applyHorizon() {
        guard let years = NumberParse.double(yearsText), years >= 0,
              let cost = NumberParse.decimal(costText),
              let withdrawal = NumberParse.double(withdrawText), withdrawal > 0, withdrawal <= 100,
              let rate = NumberParse.double(rateText), rate >= 0, rate <= 100,
              let future = SavingsMath.targetAmount(cost: cost, withdrawalRatePercent: withdrawal),
              let payment = SavingsMath.monthlyContribution(
                years: years,
                annualRatePercent: rate,
                presentValue: portfolio.allocableTotal,
                futureValue: future
              )
        else { return }
        horizon = years
        let text = contributionText(payment)
        if pmtText != text { pmtText = text }
        persist()
    }

    func syncYears() {
        guard field != .years, horizon == nil else { return }
        guard let years = draftOutlook?.years else {
            yearsText = ""
            return
        }
        let text = yearsLabel(years)
        if yearsText != text { yearsText = text }
    }

    /// Keeps a leading minus. The shared grouped parser drops every non-digit.
    func contributionText(_ value: Decimal) -> String {
        let magnitude = NumberParse.grouped(value < 0 ? -value : value)
        return value < 0 ? "-\(magnitude)" : magnitude
    }

    private func yearsLabel(_ value: Double) -> String {
        let text = String(format: "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }

    func persist() {
        guard let draft else { return }
        #if DEBUG
        if dialHolding {
            portfolio.previewSavings(draft)
            return
        }
        #endif
        guard baseline != draft else { return }
        baseline = draft
        portfolio.setSavings(draft)
    }
}

private struct Rail {
    var title: CGRect?
    var bottom: CGFloat?
}

#Preview {
    let _ = {
        #if DEBUG
        LedgerScaleCheck.run()
        #endif
        let egg = SavingsMath.targetAmount(cost: 1_440_000, withdrawalRatePercent: 4)
        assert(egg == .some(36_000_000))
        let gap = SavingsMath.incomeShortfall(cost: 1_440_000, presentValue: 10_000_000, withdrawalRatePercent: 4)
        assert(gap == 1_040_000)
        assert(SavingsMath.incomeShortfall(cost: 1_440_000, presentValue: 40_000_000, withdrawalRatePercent: 4) == 0)
        let path = SavingsMath.path(pv: 0, monthlyPmt: 1_000, annualRate: 0, years: 2, endAmount: 24_000)
        assert(path.last?.year == 2)
        assert(path.last?.amount == 24_000)
        let cash = SavingsMath.path(pv: 0, monthlyPmt: 1_000, annualRate: 0, years: 2.5)
        assert(cash.last?.amount == 30_000)
        return egg
    }()
    NavigationStack {
        SavingsTunerView()
            .environment(Portfolio(items: [
                AssetItem(name: "全球股票 ETF", kind: .original, amount: 1_000_000),
                AssetItem(name: "2x 槓桿 ETF", kind: .leverage, amount: 600_000),
                AssetItem(name: "活存", kind: .cash, amount: 400_000),
            ]))
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
