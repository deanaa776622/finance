import SwiftUI
import UIKit

enum AssetEditorPart { case menus, fields }

/// Add and edit share this form. Each kind only shows the rows that kind can edit.
struct AssetEditorFields: View {
    @Binding var name: String
    @Binding var symbol: String
    @Binding var kind: AssetKind
    @Binding var currency: AssetCurrency
    @Binding var rateText: String
    @Binding var usesSharePrice: Bool
    @Binding var sharesText: String
    @Binding var priceText: String
    @Binding var amountText: String
    @Binding var leverage: Double
    @Binding var quoteState: QuoteState
    @Binding var rateState: QuoteState
    @Binding var lumpShowsTwd: Bool
    @Binding var fullRate: Decimal
    @Binding var fullPrice: Decimal
    @State private var labelWidth: CGFloat = 0
    var focus: FocusState<AssetEditor.Field?>.Binding
    var isRefreshingTotal: Bool
    var isPro: Bool
    var kindTint: Color
    var actionTint: Color
    var knobInk: Color
    var fieldMotion: Animation?
    var part: AssetEditorPart
    var onLookup: () -> Void
    var onLookupRate: () -> Void
    var onRefreshTotal: () -> Void

    private static let leverageSteps: [(title: String, value: Double)] = [
        ("1.5×", 1.5), ("2×", 2), ("3×", 3)
    ]

    var body: some View {
        switch part {
        case .menus:
            VStack(alignment: .leading, spacing: 0) {
                kindPicker
                if showsEntryMode { entryPicker }
            }
            .geometryGroup()
            .animation(nil, value: usesSharePrice)
        case .fields:
            VStack(alignment: .leading, spacing: 0) {
                revealed(usesSharePrice) { shareFields }
                revealed(kind == .leverage) { leverageRow }
                nameRow
                Divider()
                currencyRow
                revealed(currency != .twd) { rateRow }
                Divider()
                totalRow
            }
            .animation(fieldMotion, value: kind)
            .animation(fieldMotion, value: usesSharePrice)
            .animation(fieldMotion, value: currency)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
            .listRowSeparator(.hidden)
            .onPreferenceChange(LabelWidthKey.self) { width in
                if width != labelWidth { labelWidth = width }
            }
        }
    }

    /// Cash, property, and debt can switch between a lump sum and shares. Stocks cannot.
    private var showsEntryMode: Bool { !kind.prefersSharePrice }

    private var kindPicker: some View {
        PaletteSegments(
            titles: AssetKind.allCases.map(\.compactTitle),
            index: AssetKind.allCases.firstIndex(of: kind) ?? 0,
            enabled: true,
            tint: UIColor(kindTint),
            titleInk: UIColor(knobInk)
        ) { index in
            selectKind(AssetKind.allCases[index])
        }
        .padding(.vertical, 6)
    }

    private var entryPicker: some View {
        PaletteSegments(
            titles: ["總金額", "股數與單價"],
            index: usesSharePrice ? 1 : 0,
            enabled: true,
            tint: UIColor(kindTint),
            titleInk: UIColor(knobInk)
        ) { index in
            selectEntry(shares: index == 1)
        }
        .padding(.vertical, 6)
    }

    private var shareFields: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            labeled("股票代號") {
                TextField("", text: $symbol)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused(focus, equals: .symbol)
                    .onChange(of: symbol) { old, new in
                        if old.trimmingCharacters(in: .whitespacesAndNewlines)
                            != new.trimmingCharacters(in: .whitespacesAndNewlines) {
                            quoteState = .idle
                        }
                    }
            }
            Divider()
            labeled(isPledge ? "質押股數" : "股數") {
                TextField("", text: NumberParse.money($sharesText, fractionDigits: 8))
                    .keyboardType(.decimalPad)
                    .focused(focus, equals: .shares)
            }
            Divider()
            labeled("單價") {
                HStack {
                    TextField("", text: NumberParse.money($priceText))
                        .keyboardType(.decimalPad)
                        .focused(focus, equals: .price)
                    Button(action: onLookup) {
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
            }
        }
    }

    private var leverageRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            labeled("槓桿倍數") {
                PaletteSegments(
                    titles: Self.leverageSteps.map(\.title),
                    index: Self.leverageSteps.firstIndex { $0.value == leverage } ?? 1,
                    enabled: true,
                    tint: UIColor(kindTint),
                    titleInk: UIColor(knobInk)
                ) { leverage = Self.leverageSteps[$0].value }
            }
        }
    }

    private var nameRow: some View {
        labeled("資產名稱") {
            HStack {
                TextField("", text: $name)
                    .focused(focus, equals: .name)
                if usesSharePrice {
                    Button("使用股票代號") {
                        name = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    .buttonStyle(.bordered)
                    .tint(canCopySymbol ? actionTint : .primary)
                    .disabled(!canCopySymbol)
                    .transition(.opacity)
                }
            }
        }
    }

    private var currencyRow: some View {
        labeled("幣別") {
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
        }
        .onChange(of: currency) { _, new in
            rateState = .idle
            lumpShowsTwd = false
            guard new != .twd, let rate = RateBook.rate(for: new) else { return }
            fullRate = rate
            rateText = NumberParse.fx(rate)
        }
    }

    private var rateRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            labeled("幣值") {
                HStack {
                    TextField("匯率", text: NumberParse.money($rateText, fractionDigits: 4))
                        .keyboardType(.decimalPad)
                        .focused(focus, equals: .rate)
                    Button(action: onLookupRate) {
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
            }
        }
    }

    private var totalRow: some View {
        labeled(isPledge ? "借款金額" : "總金額") {
            HStack {
                let typed = !valueFollowsShares && !lumpShowsTwd
                ZStack(alignment: .leading) {
                    Text(MoneyFormat.string(valueFollowsShares ? liveTotal : lumpTwd))
                        .foregroundStyle(.secondary)
                        .opacity(typed ? 0 : 1)
                    TextField("", text: NumberParse.money($amountText))
                        .keyboardType(.decimalPad)
                        .focused(focus, equals: .amount)
                        .opacity(typed ? 1 : 0)
                        .allowsHitTesting(typed)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onRefreshTotal) {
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
        }
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        LabeledContent {
            content()
        } label: {
            alignedTitle(title)
        }
        .padding(.vertical, 10)
    }

    private func revealed<Content: View>(_ open: Bool, @ViewBuilder content: @escaping () -> Content) -> some View {
        Fold(open: open, motion: fieldMotion, content: content)
    }

    private func selectKind(_ new: AssetKind) {
        guard new != kind else { return }
        withAnimation(fieldMotion) {
            kind = new
            if new.prefersSharePrice { usesSharePrice = true }
            leverage = AssetEditor.clampedLeverage(kind: new, value: leverage)
            dropHiddenFocus()
        }
    }

    private func selectEntry(shares: Bool) {
        guard shares != usesSharePrice else { return }
        withAnimation(fieldMotion) {
            usesSharePrice = shares
            lumpShowsTwd = false
            dropHiddenFocus()
        }
    }

    /// A field that just left the form should not keep the keyboard.
    private func dropHiddenFocus() {
        switch focus.wrappedValue {
        case .symbol, .shares, .price:
            if !usesSharePrice { focus.wrappedValue = nil }
        case .rate:
            if currency == .twd { focus.wrappedValue = nil }
        default:
            break
        }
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
}

/// Rows stay put and the space under them closes. A slide made the text and the rows below move apart.
private struct Fold<Content: View>: View {
    var open: Bool
    var motion: Animation?
    @ViewBuilder var content: () -> Content
    @State private var full: CGFloat = 0

    var body: some View {
        content()
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: RowHeightKey.self, value: proxy.size.height)
                }
            }
            .onPreferenceChange(RowHeightKey.self) { height in
                guard height > 1, abs(height - full) > 0.5 else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { full = height }
            }
            .opacity(open ? 1 : 0)
            .frame(height: open ? (full > 1 ? full : nil) : 0, alignment: .top)
            .clipped()
            .allowsHitTesting(open)
            .accessibilityHidden(!open)
            .animation(motion, value: open)
    }
}

private struct RowHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct LabelWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
