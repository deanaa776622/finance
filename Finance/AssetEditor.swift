import SwiftUI

struct AssetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
    @State private var confirmDelete = false
    /// "medium" or "large". Missing key stays full height.
    @AppStorage("assetSheetDetent") private var detentID = "large"
    @AppStorage(ProPreview.key) private var isPro = false
    private let existingID: UUID?
    var onSave: (AssetItem) -> Void
    var onDelete: (() -> Void)?

    enum Field: Hashable { case symbol, name, shares, price, amount, rate }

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
    static func clampedLeverage(kind: AssetKind, value: Double?) -> Double {
        if kind == .leverage {
            let multiple = value ?? 2
            return multiple == 1 ? 2 : multiple
        }
        return 1
    }

    /// The selected kind's own color, with no drift mixed in.
    private var kindTint: Color { palette.glow(for: kind, factor: 0) }

    /// Kind color lifted just enough to read as button text on the sheet.
    fileprivate var actionTint: Color {
        kindTint.readable(on: palette.panel, scheme: palette.colorScheme, contrast: 7)
    }

    /// Black or white, so the title stays readable on the selected knob.
    private var knobInk: Color {
        kindTint.relativeLuminance(scheme: palette.colorScheme) > 0.179 ? .black : .white
    }

    private var fieldMotion: Animation? {
        reduceMotion ? .easeInOut(duration: 0.2) : .easeInOut(duration: 0.28)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    fields(part: .fields)
                }
                .listRowBackground(palette.panel)

                if existingID != nil, onDelete != nil {
                    Button("刪除", role: .destructive) { confirmDelete = true }
                        .listRowBackground(palette.panel)
                }
            }
            .defaultScrollAnchor(.top)
            .safeAreaInset(edge: .top, spacing: 0) {
                fields(part: .menus)
                    .padding(.horizontal, 16)
                    .padding(.top, 24)
                    .padding(.bottom, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.panel)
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

    private func fields(part: AssetEditorPart) -> AssetEditorFields {
        AssetEditorFields(
            name: $name,
            symbol: $symbol,
            kind: $kind,
            currency: $currency,
            rateText: $rateText,
            usesSharePrice: $usesSharePrice,
            sharesText: $sharesText,
            priceText: $priceText,
            amountText: $amountText,
            leverage: $leverage,
            quoteState: $quoteState,
            rateState: $rateState,
            lumpShowsTwd: $lumpShowsTwd,
            fullRate: $fullRate,
            fullPrice: $fullPrice,
            focus: $focus,
            isRefreshingTotal: isRefreshingTotal,
            isPro: isPro,
            kindTint: kindTint,
            actionTint: actionTint,
            knobInk: knobInk,
            fieldMotion: fieldMotion,
            part: part,
            onLookup: { Task { await lookup() } },
            onLookupRate: { Task { await lookupRate() } },
            onRefreshTotal: { Task { await refreshTotal() } }
        )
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

enum QuoteState {
    case idle, quoting, found, missing
}

#Preview("新增") {
    AssetEditor(item: nil, onSave: { _ in })
        .environment(Palette())
}

#Preview("編輯") {
    AssetEditor(
        item: AssetItem(name: "全球股票 ETF", symbol: "VT", kind: .original, amount: 0, usesSharePrice: true, shares: 10, price: 120),
        onSave: { _ in },
        onDelete: {}
    )
    .environment(Palette())
}
