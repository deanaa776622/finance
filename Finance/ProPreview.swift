import SwiftUI

/// Free-tier limits. A purchase writes the same key StoreKit checks.
enum ProPreview {
    static let key = "previewPro"
    #if DEBUG
    static let freshKey = "previewFresh"
    #endif
    static let freeAssetLimit = 10

    /// Live value. A menu action can outlive the view that built it.
    static var unlocked: Bool {
        UserDefaults.standard.bool(forKey: key)
    }

    static func canAddAsset(count: Int, isPro: Bool) -> Bool {
        isPro || count < freeAssetLimit
    }

    /// Target pile and how much of it is already held. Does not need a contribution plan.
    static func coverageLine(portfolio: Portfolio) -> (amount: Decimal, detail: String)? {
        guard let target = portfolio.goalAmount, target > 0 else { return nil }
        let present = NSDecimalNumber(decimal: portfolio.allocableTotal).doubleValue
        let future = NSDecimalNumber(decimal: target).doubleValue
        guard future > 0 else { return nil }
        let percent = Int((min(1, present / future) * 100).rounded())
        let detail = percent >= 100 ? "已達成目標" : "已達成 \(percent)%"
        return (target, detail)
    }
}

struct GoalDistanceCopy: View {
    let portfolio: Portfolio
    @AppStorage("hideAmounts") private var hideAmounts = false
    @AppStorage(ProPreview.key) private var isPro = false

    var body: some View {
        VStack(spacing: 6) {
            Text("距離目標")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .tracking(2)
            if isPro, let outlook = portfolio.outlook {
                years(outlook)
            } else if let line = ProPreview.coverageLine(portfolio: portfolio) {
                amount(line)
            } else {
                unset
            }
        }
    }

    private func years(_ outlook: SavingsOutlook) -> some View {
        VStack(spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(outlook.yearsText)
                    .font(.largeTitle.weight(.bold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                Text("年")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Text(outlook.detailText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
    }

    private func amount(_ line: (amount: Decimal, detail: String)) -> some View {
        VStack(spacing: 6) {
            Text(MoneyFormat.string(line.amount, hidden: hideAmounts))
                .font(.title.weight(.bold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 24)
            Text(line.detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var unset: some View {
        Text("尚未設定")
            .font(.title3.weight(.medium))
            .foregroundStyle(.secondary)
    }
}

/// Free plan stays on the title. It does not open into the years and monthly amount.
struct SavingsPlanLocked: View {
    var titleFrame: ((CGRect) -> Void)? = nil
    @Environment(Palette.self) private var palette
    @Environment(\.standDisplay) private var standDisplay
    @State private var showPaywall = false
    @ScaledMetric(relativeTo: .title3) private var titleSize: CGFloat = 20

    var body: some View {
        Section {
            Button { showPaywall = true } label: {
                HStack {
                    Text("計畫")
                        .font(.system(size: titleSize, weight: .light))
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { titleFrame?($0) }
                    Spacer()
                    Text("未解鎖")
                        .font(.system(size: titleSize, weight: .light))
                        .foregroundStyle(palette.quietInk)
                }
            }
            .buttonStyle(.plain)
            .groupHeaderChrome()
            .accessibilityHint("未解鎖")
        }
        .foregroundStyle(palette.ink)
        .onChange(of: standDisplay) { _, on in
            if on { showPaywall = false }
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
    }
}
