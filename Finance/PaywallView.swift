import SwiftUI

/// One-time purchase: unlimited assets, quotes, the savings plan, and backfill.
struct PaywallView: View {
    @Environment(Palette.self) private var palette
    @Environment(ProStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ProPreview.key) private var isPro = false
    @State private var selectedDetent: PresentationDetent = .medium
    @State private var shortHeight: CGFloat?
    @State private var chrome: CGFloat = 0
    @State private var laidOut: CGFloat = 0
    @State private var pendingContent: CGFloat = 0
    @State private var pendingOverflow: CGFloat = 0

    private var shortDetent: PresentationDetent {
        shortHeight.map { .height($0) } ?? .medium
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    labeled("不限筆數", "免費版最多 \(ProPreview.freeAssetLimit) 筆")
                    labeled("自動更新股價", "不用每次手動填價格")
                    labeled("距離目標", "看還要幾年、每月該存多少")
                    labeled("補登過去月份", "把更早的資產補進趨勢")
                }
                .listRowBackground(palette.panel)
                Section {
                    Button(buyTitle) { Task { await buy() } }
                        .disabled(store.buying || isPro)
                    Button("恢復購買") { Task { await restore() } }
                        .disabled(store.buying)
                } footer: {
                    if !store.note.isEmpty {
                        Text(store.note)
                    }
                }
                .listRowBackground(palette.panel)
            }
            .tint(palette.ink)
            .listStyle(.insetGrouped)
            .listSectionSpacing(.default)
            .contentMargins(.all, nil, for: .scrollContent)
            .environment(\.defaultMinListHeaderHeight, 0)
            .palettePanel(palette)
            .navigationTitle("完整版功能")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", systemImage: "checkmark") { dismiss() }
                        .labelStyle(.iconOnly)
                }
                .preferSideColumn()
            }
            .onScrollGeometryChange(for: CGSize.self) { geo in
                let content = geo.contentSize.height
                let overflow = content + geo.contentInsets.top + geo.contentInsets.bottom - geo.containerSize.height
                return CGSize(width: content, height: overflow)
            } action: { _, size in
                pendingContent = size.width
                pendingOverflow = size.height
                growShortDetent()
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            guard height > 1 else { return }
            chrome = height
            growShortDetent()
        }
        .presentationBackground(palette.panel)
        .presentationDetents([shortDetent, .large], selection: $selectedDetent)
        .presentationDragIndicator(.visible)
        .task { await store.load() }
    }

    /// The half-height sheet clips the price and any status under restore.
    private func growShortDetent() {
        guard pendingContent > laidOut + 0.5 || shortHeight == nil else { return }
        guard chrome > 1, pendingContent > 1, pendingOverflow > 8 else { return }
        let height = (chrome + pendingOverflow).rounded()
        guard shortHeight != height else { return }
        laidOut = pendingContent
        shortHeight = height
        if selectedDetent != .large { selectedDetent = .height(height) }
    }

    private var buyTitle: String {
        if isPro { return "已解鎖" }
        if let product = store.product { return "以 \(product.displayPrice) 升級完整版" }
        return "讀取價格"
    }

    private func labeled(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(palette.quietInk)
        }
    }

    private func buy() async {
        if store.product == nil { await store.load() }
        if await store.buy() { dismiss() }
    }

    private func restore() async {
        if await store.restore() { dismiss() }
    }
}
