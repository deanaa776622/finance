import SwiftUI

/// Bottom bar on a phone. On an unfolded Duo the same controls follow the status column: the side when wide, the top safe area when tall.
struct PortfolioMenu: ViewModifier {
    var showsChrome: Bool
    var sideColumn: Bool
    var topColumn: Bool
    var bottomBar: Bool
    var showsSort: Bool
    var groups: AssetGroups

    @Environment(Portfolio.self) private var portfolio
    @AppStorage("hideAmounts") private var hideAmounts = false
    @AppStorage(ProPreview.key) private var isPro = false
    #if DEBUG
    @AppStorage(ProPreview.freshKey) private var isFresh = false
    @AppStorage(AppLook.key) private var look = AppLook.glow
    #endif
    @AppStorage("assetSortKey") private var sortKey = "stored"
    @AppStorage("assetSortAscending") private var sortAscending = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.standDisplay) private var standDisplay
    @Environment(\.openURL) private var openURL
    @State private var showAdd = false
    @State private var showAssetLimit = false
    @State private var showQuoteLocked = false
    @State private var showBackfillLocked = false
    #if DEBUG
    @State private var showColors = false
    #endif
    @State private var showBackup = false
    @State private var showPaywall = false
    @State private var showBackfill = false
    @State private var isRefreshing = false
    @State private var refreshConfirmed = false
    @State private var showQuoteError = false
    @State private var showMailError = false

    func body(content: Content) -> some View {
        content
            .onChange(of: standDisplay) { _, on in
                guard on else { return }
                showAdd = false
                #if DEBUG
                showColors = false
                #endif
                showBackup = false
                showPaywall = false
                showBackfill = false
                showQuoteError = false
                showAssetLimit = false
                showQuoteLocked = false
                showBackfillLocked = false
                showMailError = false
            }
            .toolbar {
                if showsChrome, sideColumn || topColumn {
                    ToolbarItem(placement: .topBarTrailing) { hideControl }.preferStatusColumn(vertical: sideColumn)
                    if #available(iOS 26.0, *) {
                        ToolbarSpacer(.fixed, placement: .topBarTrailing).preferStatusColumn(vertical: sideColumn)
                    }
                    if showsSort {
                        ToolbarItem(placement: .topBarTrailing) { sortControl }.preferStatusColumn(vertical: sideColumn)
                    }
                    ToolbarItem(placement: .topBarTrailing) { refreshControl }.preferStatusColumn(vertical: sideColumn)
                    ToolbarItem(placement: .topBarTrailing) { addControl }.preferStatusColumn(vertical: sideColumn)
                    ToolbarItem(placement: .topBarTrailing) { settingsMenu }.preferStatusColumn(vertical: sideColumn)
                }
            }
            .modifier(AssetMenuBar(isShown: showsChrome && bottomBar && !sideColumn && !topColumn) { menuBar })
            .sheet(isPresented: $showAdd) {
                AssetEditor(item: nil, defaultKind: .original, onSave: save)
            }
            #if DEBUG
            .sheet(isPresented: $showColors) { ColorSettingsView() }
            #endif
            .sheet(isPresented: $showBackup) { BackupSettingsView() }
            .sheet(isPresented: $showPaywall) { PaywallView() }
            .sheet(isPresented: $showBackfill) { MonthBackfillView() }
            .alert("無法更新現值", isPresented: $showQuoteError) {
                Button("好", role: .cancel) {}
            } message: {
                Text("報價暫時取不到，請稍後再試。")
            }
            .alert("已記滿 \(ProPreview.freeAssetLimit) 筆", isPresented: $showAssetLimit) {
                Button("解鎖") { showPaywall = true }
                Button("好", role: .cancel) {}
            } message: {
                Text("免費版最多記 \(ProPreview.freeAssetLimit) 筆。")
            }
            .alert("不支援股價自動更新", isPresented: $showQuoteLocked) {
                Button("解鎖") { showPaywall = true }
                Button("好", role: .cancel) {}
            } message: {
                Text("免費版請手動填價格。")
            }
            .alert("不支援補登過去月份", isPresented: $showBackfillLocked) {
                Button("解鎖") { showPaywall = true }
                Button("好", role: .cancel) {}
            } message: {
                Text("免費版不能補上過去的月份。")
            }
            .alert("無法開啟郵件", isPresented: $showMailError) {
                Button("好", role: .cancel) {}
            } message: {
                Text("這台裝置目前無法開啟郵件。")
            }
    }

    private var menuBar: some View {
        HStack {
            hideControl.modifier(CircleGlass())
            Spacer(minLength: 16)
            trailingCluster
        }
    }

    private var trailingCluster: some View {
        HStack(spacing: 0) {
            if showsSort {
                sortControl.frame(width: 44, height: 44)
            }
            refreshControl.frame(width: 44, height: 44)
            addControl.frame(width: 44, height: 44)
            settingsMenu.frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .modifier(CapsuleGlass())
    }

    private var hideControl: some View {
        Button {
            hideAmounts.toggle()
        } label: {
            Image(systemName: hideAmounts ? "eye.slash" : "eye")
        }
        .accessibilityLabel(hideAmounts ? "顯示金額" : "隱藏金額")
    }

    private var refreshControl: some View {
        Button {
            guard isPro else {
                showQuoteLocked = true
                return
            }
            Task { await refreshQuotes() }
        } label: {
            Image(systemName: isRefreshing || !refreshConfirmed ? "arrow.clockwise" : "checkmark")
                .foregroundStyle(isPro ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .symbolEffect(.rotate, options: .repeating, isActive: isRefreshing && !reduceMotion)
        }
        .disabled(isPro && (isRefreshing || refreshConfirmed))
        .accessibilityLabel(isPro ? (isRefreshing ? "更新中" : refreshConfirmed ? "已更新" : "更新現值") : "不支援股價自動更新")
    }

    private var addControl: some View {
        Button {
            if ProPreview.canAddAsset(count: portfolio.items.count, isPro: isPro) {
                showAdd = true
            } else {
                showAssetLimit = true
            }
        } label: {
            Image(systemName: "plus")
                .foregroundStyle(canAdd ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
        }
        .accessibilityLabel(canAdd ? "新增資產與負債" : "已記滿 \(ProPreview.freeAssetLimit) 筆")
    }

    private var canAdd: Bool {
        ProPreview.canAddAsset(count: portfolio.items.count, isPro: isPro)
    }

    private var settingsMenu: some View {
        Menu {
            #if DEBUG
            previewChoice("付費版", chosen: !isFresh && isPro) { selectStored(pro: true) }
            previewChoice("免費版", chosen: !isFresh && !isPro) { selectStored(pro: false) }
            previewChoice("第一次使用", chosen: isFresh) { selectFirstUse() }
            #endif
            Button("升級完整版") { showPaywall = true }
            #if DEBUG
            Menu("主題") {
                previewChoice("光暈", chosen: look == .glow) { look = .glow }
                previewChoice("純色", chosen: look == .flat) { look = .flat }
                previewChoice("柔光", chosen: look == .soft) { look = .soft }
                previewChoice("淺色", chosen: look == .light) { look = .light }
            }
            Button("顏色設定") { showColors = true }
            #endif
            Button("iCloud 備份") { showBackup = true }
            Button("補登過去月份") {
                guard ProPreview.unlocked else {
                    showBackfillLocked = true
                    return
                }
                showBackfill = true
            }
            Button("建議與反饋") { openFeedback() }
        } label: {
            Image(systemName: "gearshape")
        }
        .accessibilityLabel("設定")
    }

    private var sortControl: some View {
        Menu {
            Picker("依據", selection: $sortKey) {
                Text("佔比").tag("share")
                Text("幣別").tag("currency")
                Text("名稱").tag("name")
                Text("預設").tag("stored")
            }
            Picker("方向", selection: $sortAscending) {
                Text("順序").tag(true)
                Text("逆序").tag(false)
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .accessibilityLabel("排序")
    }

    #if DEBUG
    private func previewChoice(_ title: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if chosen {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    private func selectStored(pro: Bool) {
        if !isFresh, isPro == pro { return }
        if isFresh {
            portfolio.endFirstUse()
            isFresh = false
        }
        isPro = pro
    }

    private func selectFirstUse() {
        guard !isFresh else { return }
        portfolio.beginFirstUse()
        isFresh = true
    }
    #endif

    private func openFeedback() {
        guard let url = FeedbackMail.url else {
            showMailError = true
            return
        }
        openURL(url) { accepted in
            if !accepted { showMailError = true }
        }
    }

    private func save(_ item: AssetItem) {
        saveAsset(item, portfolio: portfolio, groups: groups, isPro: isPro)
    }

    private func refreshQuotes() async {
        guard isPro else { return }
        let targets = portfolio.items.filter(\.canRefreshQuote)
        let hasUsd = portfolio.items.contains { $0.currency == .usd }
        guard !targets.isEmpty || hasUsd else { return }
        isRefreshing = true
        let symbolMap = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, $0.symbol) })
        async let fetchedQuotes = QuoteClient.fetchAll(symbols: symbolMap)
        async let fetchedRate: Decimal? = hasUsd ? try? await QuoteClient.fetchUsdTwd() : nil
        let quotes = await fetchedQuotes
        let rate = await fetchedRate
        portfolio.applyQuotes(quotes)
        if let rate { portfolio.applyUsdTwd(rate) }
        isRefreshing = false
        let quotesOk = targets.isEmpty || quotes.count == targets.count
        let rateOk = !hasUsd || rate != nil
        guard quotesOk && rateOk else {
            showQuoteError = true
            return
        }
        refreshConfirmed = true
        try? await Task.sleep(for: .seconds(3))
        refreshConfirmed = false
    }
}

func saveAsset(
    _ item: AssetItem,
    portfolio: Portfolio,
    groups: AssetGroups,
    isPro: Bool
) {
    let isNew = !portfolio.items.contains { $0.id == item.id }
    if isNew, !ProPreview.canAddAsset(count: portfolio.items.count, isPro: isPro) { return }
    portfolio.upsert(item)
    withAnimation {
        groups.openGroupIDs.insert(assetGroupID(item.kind, groups: groups))
    }
}

/// Bucket id the list is showing this kind under, including a merged header.
private func assetGroupID(_ kind: AssetKind, groups: AssetGroups) -> String {
    if groups.netMerged { return AssetKind.original.rawValue }
    if groups.assetMerged, kind != .debt { return AssetKind.original.rawValue }
    let pooled = kind == .original || kind == .leverage || kind == .cash
    if groups.liquidMerged, pooled { return AssetKind.original.rawValue }
    if groups.stocksMerged, kind == .original || kind == .leverage { return AssetKind.original.rawValue }
    return kind.rawValue
}

private struct CircleGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass).buttonBorderShape(.circle)
        } else {
            content
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
        }
    }
}

private struct CapsuleGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content.background(.ultraThinMaterial, in: Capsule())
        }
    }
}

extension ToolbarContent {
    @ToolbarContentBuilder
    func preferSideColumn() -> some ToolbarContent {
        preferStatusColumn(vertical: true)
    }

    /// Side column is vertical. The portrait status column is the top safe area, so stay horizontal.
    @ToolbarContentBuilder
    func preferStatusColumn(vertical: Bool) -> some ToolbarContent {
        if #available(iOS 27.1, *) {
            self.axisBehavior(vertical ? .verticalPreferred : .horizontalOnly)
        } else {
            self
        }
    }
}

private struct AssetMenuBar<Bar: View>: ViewModifier {
    var isShown: Bool
    @ViewBuilder var bar: () -> Bar

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if isShown {
                bar()
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
    }
}
