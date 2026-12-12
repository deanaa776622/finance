import SwiftUI
import UniformTypeIdentifiers

/// Daily iCloud copy of the asset records, backup now, and restore from a chosen file.
struct BackupSettingsView: View {
    @Environment(Portfolio.self) private var portfolio
    @Environment(Palette.self) private var palette
    @Environment(\.dismiss) private var dismiss
    @AppStorage(ICloudBackup.enabledKey) private var enabled = false
    @AppStorage(ICloudBackup.minutesKey) private var minutes = ICloudBackup.defaultMinutes
    @State private var note = ""
    @State private var restoreNote = ""
    @State private var working = false
    @State private var picking = false
    @State private var pickingFile = false
    @State private var pendingBackup = false
    @State private var pendingRestore: Data?
    @State private var restoreName = ""
    @State private var confirming = false
    @State private var detent: PresentationDetent = .large
    @State private var folderLabel = ICloudBackup.folderName

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("每天備份", isOn: $enabled)
                        .tint(Color("AccentColor"))
                    DatePicker("時間", selection: clock, displayedComponents: .hourAndMinute)
                        .disabled(!enabled)
                    Button { chooseFolder() } label: {
                        LabeledContent("備份位置", value: folderLabel)
                    }
                } footer: {
                    Text("選 iCloud 雲碟裡的一個資料夾。到了時間就把資產紀錄存進去。App 開著會準時備份；沒開著時，系統會在之後找時間補上。")
                }
                .listRowBackground(palette.panel)
                Section {
                    Button("立刻備份") { Task { await backup() } }
                        .disabled(working)
                } footer: {
                    Text(note)
                }
                .listRowBackground(palette.panel)
                Section {
                    Button("從備份檔還原") { chooseFile() }
                        .disabled(working)
                } footer: {
                    Text(restoreNote.isEmpty
                        ? "選一份先前的備份檔。還原後，這台裝置上的資產紀錄會換成那一份。"
                        : restoreNote)
                }
                .listRowBackground(palette.panel)
            }
            .tint(palette.ink)
            .palettePanel(palette)
            .navigationTitle("iCloud 備份")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", systemImage: "checkmark") { dismiss() }
                        .labelStyle(.iconOnly)
                }
                .preferSideColumn()
            }
        }
        .presentationBackground(palette.panel)
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .onAppear { note = lastLine }
        .onChange(of: enabled) { _, on in
            if on, !ICloudBackup.hasFolder { chooseFolder() }
            ICloudBackup.refreshSchedule()
        }
        .onChange(of: minutes) { _, _ in ICloudBackup.refreshSchedule() }
        .fileImporter(
            isPresented: $picking,
            allowedContentTypes: pickingFile ? [.json] : [.folder]
        ) { result in
            let file = pickingFile
            pickingFile = false
            if file {
                openBackup(result)
                return
            }
            guard case .success(let url) = result, ICloudBackup.remember(url) else {
                if !ICloudBackup.hasFolder { enabled = false }
                pendingBackup = false
                return
            }
            folderLabel = ICloudBackup.folderName
            ICloudBackup.refreshSchedule()
            if pendingBackup {
                pendingBackup = false
                Task { await backup() }
            }
        }
        .confirmationDialog(
            "還原這份備份？",
            isPresented: $confirming,
            titleVisibility: .visible
        ) {
            Button("還原", role: .destructive) { restore() }
            Button("取消", role: .cancel) { pendingRestore = nil }
        } message: {
            Text("會用「\(restoreName)」取代目前的資產紀錄。")
        }
    }

    /// Present on the next turn so the importer sees the updated file type.
    private func chooseFolder() {
        pickingFile = false
        DispatchQueue.main.async { picking = true }
    }

    private func chooseFile() {
        pickingFile = true
        DispatchQueue.main.async { picking = true }
    }

    private func openBackup(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        switch ICloudBackup.readBackup(url) {
        case .success(let data):
            pendingRestore = data
            restoreName = url.lastPathComponent
            DispatchQueue.main.async { confirming = true }
        case .failure:
            restoreNote = "這份檔案讀不到，或不是資產備份"
        }
    }

    private func restore() {
        guard let data = pendingRestore else { return }
        pendingRestore = nil
        switch portfolio.replace(with: data) {
        case .success:
            dismiss()
        case .failure(.busy):
            restoreNote = "正在備份"
        case .failure:
            restoreNote = "這次沒有還原成功"
        }
    }

    private var clock: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(
                    bySettingHour: minutes / 60,
                    minute: minutes % 60,
                    second: 0,
                    of: Date()
                ) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }

    private var lastLine: String {
        guard let date = ICloudBackup.lastBackup else { return "尚未備份" }
        return "上次備份 \(date.formatted(date: .abbreviated, time: .shortened))"
    }

    private func backup() async {
        guard ICloudBackup.hasFolder else {
            pendingBackup = true
            chooseFolder()
            return
        }
        working = true
        defer { working = false }
        switch await ICloudBackup.backupNow() {
        case .success:
            note = lastLine
        case .failure(.noFolder):
            note = "先選一個 iCloud 雲碟資料夾"
        case .failure(.empty):
            note = "還沒有可備份的紀錄"
        case .failure(.busy):
            note = "正在備份"
        case .failure(.failed):
            note = "這次沒有備份成功"
        }
    }
}
