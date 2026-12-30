import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: PartStore
    @Environment(\.dismiss) private var dismiss

    @State private var hostDraft: String = ""
    @State private var testing = false

    var body: some View {
        NavigationStack {
            Form {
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

                Section("状态") {
                    LabeledContent("连接") {
                        Text(store.isOnline ? "在线" : "离线")
                            .foregroundStyle(store.isOnline ? .green : .red)
                    }
                    if let state = store.deviceState {
                        LabeledContent("IP", value: state.ip ?? "—")
                        LabeledContent("Wi-Fi", value: state.ssid ?? "—")
                        LabeledContent("信号", value: state.rssi.map { "\($0) dBm" } ?? "—")
                        LabeledContent("格位总数", value: state.slots.map(String.init) ?? "—")
                        LabeledContent("元件数", value: state.parts.map(String.init) ?? "—")
                    }
                    if let error = store.lastError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                Section("搜索行为") {
                    Toggle("命中唯一结果时自动亮灯", isOn: $store.autoLight)
                }

                Section {
                    Text("手机和设备必须连同一个 Wi-Fi。如果一直显示离线，检查路由器是否开启了「AP 隔离」，并确认设备 IP 确实是 192.168.1.100。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                hostDraft = store.host
            }
        }
    }
}
