import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var store: PartStore

    @State private var showSettings = false
    @State private var showScanner = false
    @State private var showBom = false
    @State private var showEditor = false
    @State private var editingPart: Part?
    @State private var mode: Mode = .list

    private enum Mode: String, CaseIterable {
        case list = "列表"
        case grid = "格位图"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header

                if let error = store.lastError {
                    errorBar(error)
                }

                content

                bottomBar
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("元件定位")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .task { await store.refresh() }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showBom) { BomView() }
            .fullScreenCover(isPresented: $showScanner) {
                ScannerView()
            }
            .sheet(isPresented: $showEditor) {
                PartEditorView(part: editingPart) { part in
                    Task { await store.save(part) }
                }
            }
        }
    }

    // MARK: - 顶部

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                TextField("搜名称 / 规格 / 备注，如 电阻、10k", text: $store.query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)

                if !store.query.isEmpty {
                    Button {
                        store.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 8) {
                Circle()
                    .fill(store.isOnline ? Color.green : Color.red)
                    .frame(width: 7, height: 7)
                Text(store.isOnline ? "在线 \(store.deviceState?.ip ?? store.host)" : "离线")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Text(store.deviceState?.rssi.map { "\($0) dBm" } ?? "")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                Spacer()

                Text(summary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Picker("显示方式", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private var summary: String {
        if store.query.trimmingCharacters(in: .whitespaces).isEmpty {
            return "共 \(store.parts.count) 个元件"
        }
        let n = store.filtered.count
        switch n {
        case 0: return "没有匹配"
        case 1, 2: return "命中 \(n) 个，已亮灯"
        default: return "命中 \(n) 个"
        }
    }

    private func errorBar(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text).font(.caption).lineLimit(2)
            Spacer()
            Button("重试") { Task { await store.refresh() } }
                .font(.caption.bold())
        }
        .foregroundStyle(Color.orange)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    // MARK: - 主体

    @ViewBuilder
    private var content: some View {
        if mode == .grid {
            GridBoardView()
        } else if store.filtered.isEmpty {
            emptyState
        } else {
            list
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: store.query.isEmpty ? "shippingbox" : "magnifyingglass")
                .font(.system(size: 44))
                .foregroundStyle(.tertiary)
            Text(store.query.isEmpty ? "还没有元件，去网页后台添加" : "没有匹配的元件")
                .foregroundStyle(.secondary)
            if store.query.isEmpty {
                Button("打不开网页？看设置里的地址") { showSettings = true }
                    .font(.footnote)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        List {
            ForEach(store.filtered) { part in
                PartRowView(part: part, isLit: store.litSlots.contains(part.slot))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        Task { await store.lightSlots([part.slot]) }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            Task { await store.delete(part) }
                        } label: {
                            Label("删除", systemImage: "trash")
                        }

                        Button {
                            editingPart = part
                            showEditor = true
                        } label: {
                            Label("编辑", systemImage: "pencil")
                        }
                        .tint(.blue)
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button {
                Task { await store.allOff() }
            } label: {
                Label("全灭", systemImage: "lightbulb.slash")
            }
            .buttonStyle(.bordered)

            Button {
                showBom = true
            } label: {
                Label("BOM 找料", systemImage: "doc.text.magnifyingglass")
            }
            .buttonStyle(.bordered)

            Spacer()

            Button {
                editingPart = nil
                showEditor = true
            } label: {
                Label("新增", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    // MARK: - 工具栏

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { showSettings = true } label: {
                Image(systemName: "gearshape")
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button { showScanner = true } label: {
                Image(systemName: "qrcode.viewfinder")
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button {
                Task { await store.refresh() }
            } label: {
                if store.isLoading {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(PartStore())
}
