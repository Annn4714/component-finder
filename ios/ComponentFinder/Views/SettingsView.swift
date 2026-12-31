import SwiftUI
import UniformTypeIdentifiers

struct JSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    static var writableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: PartStore
    @Environment(\.dismiss) private var dismiss

    @State private var hostDraft = ""
    @State private var testing = false

    @State private var wifiSSID = ""
    @State private var wifiPassword = ""
    @State private var applyingWiFi = false
    @State private var confirmReboot = false

    @State private var exportDocument: JSONDocument?
    @State private var showExport = false
    @State private var showImport = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                hostSection
                statusSection
                uiSection
                searchSection
                bomSection
                wifiSection
                backupSection
                maintenanceSection
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear { hostDraft = store.host }
            .alert("提示", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("好", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
            .fileExporter(
                isPresented: $showExport,
                document: exportDocument,
                contentType: .json,
                defaultFilename: backupName
            ) { _ in }
            .fileImporter(isPresented: $showImport, allowedContentTypes: [.json]) { result in
                handleImport(result)
            }
            .confirmationDialog("确定重启设备？", isPresented: $confirmReboot, titleVisibility: .visible) {
                Button("重启", role: .destructive) {
                    Task {
                        await store.reboot()
                        message = "已下发重启指令，设备大约 5 秒后恢复"
                    }
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private var backupName: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return "parts-\(formatter.string(from: Date()))"
    }

    // MARK: - 分区

    private var hostSection: some View {
        Section("设备地址") {
            TextField("192.168.1.100", text: $hostDraft)
                .keyboardType(.numbersAndPunctuation)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            Button {
                store.host = hostDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                Task {
                    testing = true
                    await store.testConnection()
                    testing = false
                }
            } label: {
                HStack {
                    Text("保存并测试连接")
                    Spacer()
                    if testing { ProgressView() }
                }
            }
            .disabled(testing)
        }
    }

    private var statusSection: some View {
        Section("设备状态") {
            LabeledContent("连接") {
                Text(store.isOnline ? "在线" : "离线")
                    .foregroundStyle(store.isOnline ? .green : .red)
            }
            if let state = store.deviceState {
                LabeledContent("IP", value: state.ip ?? "—")
                LabeledContent("Wi-Fi", value: state.ssid ?? "—")
                LabeledContent("信号", value: state.rssi.map { "\($0) dBm" } ?? "—")
                LabeledContent("格位总数", value: state.slots.map(String.init) ?? "\(store.slotsTotal)")
                LabeledContent("元件数", value: state.parts.map(String.init) ?? "\(store.parts.count)")
            }
            if let error = store.lastError {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private var uiSection: some View {
        Section("界面") {
            Stepper("每行 \(store.columns) 格", value: $store.columns, in: 4...16)
            Text("格位图按这里设定的列数排列，格子大小与字号随屏幕自动缩放。界面颜色跟随系统的浅色 / 深色设置。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var searchSection: some View {
        Section("搜索") {
            Toggle("命中 1–2 个时自动亮灯", isOn: $store.autoLight)
            Text("命中 0 个或多于 2 个会自动熄灭；无新操作时 5 秒后自动熄灭。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var bomSection: some View {
        Section("BOM") {
            TextField("Comment", text: $store.bomHeader)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Text("填 BOM 表里表示元件名称的列名，如 Comment、型号、名称。表头改名后同步改这里即可。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var wifiSection: some View {
        Section("设备 Wi-Fi") {
            LabeledContent("当前网络", value: store.deviceState?.ssid ?? "—")

            TextField("新 Wi-Fi 名称", text: $wifiSSID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            SecureField("新密码（留空表示不修改）", text: $wifiPassword)

            Button {
                Task {
                    applyingWiFi = true
                    let ok = await store.applyWiFi(ssid: wifiSSID.trimmingCharacters(in: .whitespaces),
                                                    password: wifiPassword)
                    applyingWiFi = false
                    message = ok
                        ? "已下发新配置，设备将重启并连接「\(wifiSSID)」"
                        : "下发失败，确认设备在线后重试"
                }
            } label: {
                HStack {
                    Text("保存并重启")
                    Spacer()
                    if applyingWiFi { ProgressView() }
                }
            }
            .disabled(wifiSSID.trimmingCharacters(in: .whitespaces).isEmpty || applyingWiFi)

            Text("换到新网络后设备改用 DHCP 获取地址，新 IP 需要看串口日志确认，之后回到这里更新设备地址。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var backupSection: some View {
        Section("数据备份") {
            Button("导出备份文件") {
                guard let data = store.exportData() else {
                    message = "导出失败，数据为空"
                    return
                }
                exportDocument = JSONDocument(data: data)
                showExport = true
            }

            Button("从备份文件恢复") {
                showImport = true
            }

            Text("备份文件是元件清单的 JSON，恢复时会逐条写入设备。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var maintenanceSection: some View {
        Section("维护") {
            Button("全部熄灭") {
                Task { await store.allOff() }
            }

            Button("重启设备", role: .destructive) {
                confirmReboot = true
            }
        }
    }

    // MARK: - 导入

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let needsScope = url.startAccessingSecurityScopedResource()
            defer { if needsScope { url.stopAccessingSecurityScopedResource() } }

            guard let data = try? Data(contentsOf: url) else {
                message = "读取文件失败"
                return
            }
            Task {
                do {
                    try await store.importData(data)
                    message = "已恢复，当前共 \(store.parts.count) 个元件"
                } catch {
                    message = "恢复失败：\(error.localizedDescription)"
                }
            }
        case .failure:
            message = "选择文件失败"
        }
    }
}
