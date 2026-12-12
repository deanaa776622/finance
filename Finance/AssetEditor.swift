import SwiftUI
import UIKit

struct AssetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Palette.self) private var palette
    @FocusState private var focus: Field?
    @State private var name: String
    @State private var symbol: String
    @State private var kind: AssetKind
    @State private var currency: AssetCurrency
    @State private var rateText: String
    /// Full rate and price. The fields show a shorter number; the total keeps these until edited.
    @State private var fullRate: Decimal
    @State private var fullPrice: Decimal
    @State private var usesSharePrice: Bool
    @State private var sharesText: String
    @State private var priceText: String
    @State private var amountText: String
    @State private var leverage: Double
    @State private var quoteState: QuoteState = .idle
    @State private var rateState: QuoteState = .idle
    @State private var isRefreshingTotal = false
    @State private var lumpShowsTwd = false
    @State private var labelWidth: CGFloat = 0
    @State private var confirmDelete = false
    /// "medium" or "large". Missing key stays full height.
    @AppStorage("assetSheetDetent") private var detentID = "large"
    @AppStorage(ProPreview.key) private var isPro = false
    private let existingID: UUID?
    var onSave: (AssetItem) -> Void
    var onDelete: (() -> Void)?

    private enum Field: Hashable { case symbol, name, shares, price, amount, rate }

    init(
        item: AssetItem?,
        defaultKind: AssetKind = .original,
        onSave: @escaping (AssetItem) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        existingID = item?.id
        let kind = item?.kind ?? defaultKind
        _name = State(initialValue: item?.name ?? "")
        _symbol = State(initialValue: item?.symbol ?? "")
        _kind = State(initialValue: kind)
        _currency = State(initialValue: item?.currency ?? .twd)
        let storedRate = item?.usdTwdRate ?? 32
        _rateText = State(initialValue: NumberParse.fx(storedRate))
        _fullRate = State(initialValue: storedRate)
        _usesSharePrice = State(initialValue: item?.usesSharePrice ?? kind.prefersSharePrice)
        _sharesText = State(initialValue: item?.shares.map { NumberParse.grouped(NumberParse.display($0), fractionDigits: 8) } ?? "")
        _fullPrice = State(initialValue: item?.price ?? 0)
        _priceText = State(initialValue: item?.price.map(NumberParse.price) ?? "")
        _amountText = State(initialValue: item.map { NumberParse.grouped(NumberParse.display($0.amount), fractionDigits: 2) } ?? "")
        _leverage = State(initialValue: Self.clampedLeverage(kind: kind, value: item?.leverageMultiple))
        self.onSave = onSave
        self.onDelete = onDelete
    }

    /// Non-leverage is always 1×; leverage cannot be 1× (default 2×).
    private static func clampedLeverage(kind: AssetKind, value: Double?) -> Double {
        if kind == .leverage {
            let multiple = value ?? 2
            return multiple == 1 ? 2 : multiple
        }
        return 1
    }

    private static let leverageSteps: [(title: String, value: Double)] = [
        ("1×", 1), ("1.5×", 1.5), ("2×", 2), ("3×", 3)
    ]

    /// The selected kind's own color, with no drift mixed in.
    private var kindTint: Color { palette.glow(for: kind, factor: 0) }

    /// Kind color lifted just enough to read as button text on the sheet.
    private var actionTint: Color {
        kindTint.readable(on: palette.panel, scheme: palette.colorScheme, contrast: 7)
    }

    /// Black or white, so the title stays readable on the selected knob.
    private var knobInk: Color {
        kindTint.relativeLuminance(scheme: palette.colorScheme) > 0.179 ? .black : .white
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PaletteSegments(
                        titles: AssetKind.allCases.map(\.compactTitle),
                        index: AssetKind.allCases.firstIndex(of: kind) ?? 0,
                        enabled: true,
                        tint: UIColor(kindTint),
                        titleInk: UIColor(knobInk)
                    ) { index in
                        let new = AssetKind.allCases[index]
                        kind = new
                        if new.prefersSharePrice { usesSharePrice = true }
                        leverage = Self.clampedLeverage(kind: new, value: leverage)
                    }
                    .listRowSeparator(.hidden)
                    PaletteSegments(
                        titles: ["總金額", "股數與單價"],
                        index: usesSharePrice ? 1 : 0,
                        enabled: !kind.prefersSharePrice,
                        tint: UIColor(kindTint),
                        titleInk: UIColor(knobInk)
                    ) { index in
                        usesSharePrice = index == 1
                        lumpShowsTwd = false
                    }
                    .listRowSeparator(.hidden, edges: .top)
                    .listRowSeparator(.visible, edges: .bottom)
                    LabeledContent {
                        TextField("", text: $symbol)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: .symbol)
                            .onChange(of: symbol) { old, new in
                                if old.trimmingCharacters(in: .whitespacesAndNewlines)
                                    != new.trimmingCharacters(in: .whitespacesAndNewlines) {
                                    quoteState = .idle
                                }
                            }
                    } label: {
                        alignedTitle("股票代號")
                    }
                    .editable(usesSharePrice)
                    .listRowSeparator(.hidden)
                    LabeledContent {
                        TextField("", text: NumberParse.money($sharesText, fractionDigits: 8))
                            .keyboardType(.decimalPad)
                            .focused($focus, equals: .shares)
                    } label: {
                        alignedTitle(isPledge ? "質押股數" : "股數")
                    }
                    .editable(usesSharePrice)
                    .listRowSeparator(.hidden)
                    LabeledContent {
                        HStack {
                            TextField("", text: NumberParse.money($priceText))
                                .keyboardType(.decimalPad)
                                .focused($focus, equals: .price)
                                .editable(usesSharePrice)
                            Button { Task { await lookup() } } label: {
                                if quoteState == .quoting {
                                    ProgressView()
                                } else {
                                    Text(quoteButtonTitle)
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(canQuote ? actionTint : .primary)
                            .accessibilityLabel(quoteButtonTitle)
                            .disabled(!canQuote)
                        }
                    } label: {
                        alignedTitle("單價")
                            .foregroundStyle(usesSharePrice ? Color.primary : Color.secondary)
                    }
                    .listRowSeparator(.hidden)
                    LabeledContent {
                        PaletteSegments(
                            titles: Self.leverageSteps.map(\.title),
                            index: Self.leverageSteps.firstIndex { $0.value == leverage } ?? 2,
                            enabled: kind == .leverage,
                            off: kind == .leverage ? [0] : [],
                            tint: UIColor(kindTint),
                            titleInk: UIColor(knobInk)
                        ) { leverage = Self.leverageSteps[$0].value }
                    } label: {
                        alignedTitle("槓桿倍數")
                    }
                    .editable(kind == .leverage)
                    .listRowSeparator(.hidden, edges: .top)
                    LabeledContent {
                        HStack {
                            TextField("", text: $name)
                                .focused($focus, equals: .name)
                            Button("使用股票代號") {
                                name = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
                            }
                            .buttonStyle(.bordered)
                            .tint(canCopySymbol ? actionTint : .primary)
                            .disabled(!canCopySymbol)
                        }
                    } label: {
                        alignedTitle("資產名稱")
                    }
                    LabeledContent {
                        Menu {
                            ForEach(AssetCurrency.allCases) { option in
                                Button {
                                    currency = option
                                } label: {
                                    if option == currency {
                                        Label(option.title, systemImage: "checkmark")
                                    } else {
                                        Text(option.title)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(currency.rawValue)
                                Image(systemName: "chevron.up.chevron.down")
                                    .imageScale(.small)
                            }
                        }
                        .tint(actionTint)
                    } label: {
                        alignedTitle("幣別")
                    }
                    .onChange(of: currency) { _, new in
                        rateState = .idle
                        lumpShowsTwd = false
                        guard new != .twd, let rate = RateBook.rate(for: new) else { return }
                        fullRate = rate
                        rateText = NumberParse.fx(rate)
                    }
                    .listRowSeparator(.hidden)
                    LabeledContent {
                        HStack {
                            if currency == .twd {
                                Text("1")
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                TextField("匯率", text: NumberParse.money($rateText, fractionDigits: 4))
                                    .keyboardType(.decimalPad)
                                    .focused($focus, equals: .rate)
                            }
                            Button { Task { await lookupRate() } } label: {
                                if rateState == .quoting || isRefreshingTotal {
                                    ProgressView()
                                } else {
                                    Text(rateButtonTitle)
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(canLookupRate && !isRefreshingTotal ? actionTint : .primary)
                            .accessibilityLabel(rateButtonTitle)
                            .disabled(!canLookupRate || isRefreshingTotal)
                        }
                    } label: {
                        alignedTitle("幣值")
                    }
                }
                .listRowBackground(palette.panel)

                LabeledContent {
                    HStack {
                        if valueFollowsShares || lumpShowsTwd {
                            Text(MoneyFormat.string(valueFollowsShares ? liveTotal : lumpTwd))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            TextField("", text: NumberParse.money($amountText))
                                .keyboardType(.decimalPad)
                                .focused($focus, equals: .amount)
                        }
                        Button { Task { await refreshTotal() } } label: {
                            if isRefreshingTotal {
                                ProgressView()
                            } else {
                                Text("更新總金額")
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(canRefreshTotal ? actionTint : .primary)
                        .accessibilityLabel("更新總金額")
                        .disabled(!canRefreshTotal)
                    }
                } label: {
                    alignedTitle(isPledge ? "借款金額" : "總金額")
                }
                .listRowBackground(palette.panel)

                if existingID != nil, onDelete != nil {
                    Button("刪除", role: .destructive) { confirmDelete = true }
                        .listRowBackground(palette.panel)
                }
            }
            .palettePanel(palette)
            .alert(deleteTitle, isPresented: $confirmDelete) {
                Button("刪除", role: .destructive) {
                    onDelete?()
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("刪除後會從清單移除。")
            }
            .onPreferenceChange(LabelWidthKey.self) { width in
                if width != labelWidth { labelWidth = width }
            }
            .scrollEdgeFade()
            .navigationTitle(existingID == nil ? "新增資產與負債" : "編輯資產")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                }
                .preferSideColumn()
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存", systemImage: "checkmark") { save() }
                        .labelStyle(.iconOnly)
                        .disabled(!canSave)
                }
                .preferSideColumn()
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focus = nil }
                }
            }
        }
        .presentationBackground(palette.panel)
        .presentationDetents([.medium, .large], selection: sheetDetent)
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }

    private var deleteTitle: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "刪除這筆資產？" : "刪除「\(trimmed)」？"
    }

    private var sheetDetent: Binding<PresentationDetent> {
        Binding {
            detentID == "medium" ? .medium : .large
        } set: { detentID = $0 == .medium ? "medium" : "large" }
    }

    /// Debt entered as shares records a pledge. The loan is typed; shares and price are collateral.
    private var isPledge: Bool { kind == .debt && usesSharePrice }

    /// Share-priced holdings. A pledge keeps the typed loan instead.
    private var valueFollowsShares: Bool { kind.valueFollowsShares(usesSharePrice) }

    /// TWD total from shares, price, and the currency rate. Pledged loans use `lumpTwd`.
    private var liveTotal: Decimal {
        let shares = NumberParse.decimal(sharesText) ?? 0
        return shares * priceValue * rateValue
    }

    /// TWD value of the hand-entered amount. The typed amount itself stays put.
    private var lumpTwd: Decimal {
        (NumberParse.decimal(amountText) ?? 0) * rateValue
    }

    /// Shown rate is rounded. Keep the stored rate while the field still shows that rounding.
    private var rateValue: Decimal {
        if currency == .twd { return 1 }
        if rateText == NumberParse.fx(fullRate) { return fullRate }
        return NumberParse.decimal(rateText) ?? 0
    }

    /// Shown price is rounded to two places. Keep the stored price while the field still shows that rounding.
    private var priceValue: Decimal {
        if priceText == NumberParse.price(fullPrice) { return fullPrice }
        return NumberParse.decimal(priceText) ?? 0
    }

    /// Disabled while a refresh is running, or when there is nothing to reprice.
    /// The rate is fetched by the button itself. A share price can also be fetched when a ticker is present.
    private var canRefreshTotal: Bool {
        if isRefreshingTotal { return false }
        if valueFollowsShares {
            guard NumberParse.decimal(sharesText) != nil else { return false }
            if NumberParse.decimal(priceText) != nil { return true }
            return isPro && !symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if isPledge, isPro, !symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        return NumberParse.decimal(amountText) != nil
    }

    private func refreshTotal() async {
        guard !isRefreshingTotal else { return }
        isRefreshingTotal = true
        defer { isRefreshingTotal = false }
        if isPro, usesSharePrice {
            let ticker = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ticker.isEmpty { await lookup(force: true) }
        }
        let rateUpdated = await lookupRate(force: true)
        if !valueFollowsShares, rateUpdated, NumberParse.decimal(amountText) != nil {
            lumpShowsTwd = true
        }
    }

    private var canSave: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if currency != .twd, NumberParse.decimal(rateText) == nil { return false }
        let quoted = NumberParse.decimal(sharesText) != nil && NumberParse.decimal(priceText) != nil
        if isPledge { return quoted && NumberParse.decimal(amountText) != nil }
        if usesSharePrice { return quoted }
        return NumberParse.decimal(amountText) != nil
    }

    private func save() {
        let rate = currency == .twd ? 1 : rateValue
        let shares = NumberParse.decimal(sharesText)
        let price = priceValue
        let amount = valueFollowsShares ? 0 : (NumberParse.decimal(amountText) ?? 0)
        guard amount >= 0, (shares ?? 0) >= 0, price >= 0 else { return }
        onSave(AssetItem(
            id: existingID ?? UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            symbol: symbol.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: kind,
            amount: amount,
            currency: currency,
            usdTwdRate: rate,
            usesSharePrice: usesSharePrice,
            shares: usesSharePrice ? shares : nil,
            price: usesSharePrice ? price : nil,
            leverageMultiple: kind == .leverage ? leverage : nil
        ))
        dismiss()
    }

    private var quoteButtonTitle: String {
        switch quoteState {
        case .idle, .quoting: "查詢單價"
        case .found: "已查得價格"
        case .missing: "查無價格"
        }
    }

    private func alignedTitle(_ title: String) -> some View {
        Text(title)
            .fixedSize(horizontal: true, vertical: false)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: LabelWidthKey.self, value: proxy.size.width)
                }
            }
            .frame(width: labelWidth > 0 ? labelWidth : nil, alignment: .leading)
    }

    private var canCopySymbol: Bool {
        let ticker = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        return !ticker.isEmpty && name.trimmingCharacters(in: .whitespacesAndNewlines) != ticker
    }

    private var canQuote: Bool {
        isPro && usesSharePrice && quoteState == .idle && !symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func lookup(force: Bool = false) async {
        let ticker = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ticker.isEmpty, force || canQuote else { return }
        quoteState = .quoting
        let quote = try? await QuoteClient.fetch(symbol: ticker)
        guard symbol.trimmingCharacters(in: .whitespacesAndNewlines) == ticker else { return }
        guard let quote else {
            quoteState = .missing
            return
        }
        fullPrice = quote.price
        priceText = NumberParse.price(quote.price)
        if let currency = quote.currency { self.currency = currency }
        quoteState = .found
    }

    private var rateButtonTitle: String {
        switch rateState {
        case .idle, .quoting: "查詢幣值"
        case .found: "已查得幣值"
        case .missing: "查無幣值"
        }
    }

    private var canLookupRate: Bool {
        currency != .twd && rateState == .idle
    }

    private func lookupRate(force: Bool = false) async -> Bool {
        let code = currency
        guard force || (code != .twd && rateState == .idle) else { return false }
        rateState = .quoting
        let rates = try? await QuoteClient.fetchTwdRates()
        guard currency == code else { return false }
        guard let rates else {
            rateState = .missing
            return false
        }
        RateBook.merge(rates)
        if code == .twd {
            rateState = .found
            return true
        }
        guard let rate = rates[code] else {
            rateState = .missing
            return false
        }
        fullRate = rate
        rateText = NumberParse.fx(rate)
        rateState = .found
        return true
    }
}

private struct LabelWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private enum QuoteState {
    case idle, quoting, found, missing
}

private extension View {
    /// Gray text when the row cannot be edited.
    func editable(_ isEditable: Bool) -> some View {
        foregroundStyle(isEditable ? Color.primary : Color.secondary)
            .disabled(!isEditable)
    }
}

/// Segmented choices. A locked control keeps a quieter knob so the current choice stays visible.
private struct PaletteSegments: UIViewRepresentable {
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
private final class KindSegments: UISegmentedControl {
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
