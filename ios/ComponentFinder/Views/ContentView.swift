import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var store: PartStore

    @State private var showSettings = false
    @State private var showScanner = false
    @State private var showEditor = false
    @State private var editingPart: Part?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar

                if let error = store.lastError {
                    errorBar(error)
                }

                content
            }
            .background(Color(red: 0.04, green: 0.06, blue: 0.08))
            .navigationTitle("元件定位")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .task { await store.refresh() }
            .refreshable { await store.refresh() }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(isPresented: $showScanner) {
                ScannerView { code in
                    showScanner = false
                    Task { await store.handleScannedCode(code) }
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showEditor) {
                PartEditorView(part: editingPart) { part in
                    Task { await store.save(part) }
                }
            }
        }
    }

    // MARK: - 搜索框

    private var searchBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)

                TextField("搜元件名称，如 电阻 / 10k / ESP32", text: $store.query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)

                if !store.query.isEmpty {
                    Button {
                        store.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 8) {
                Circle()
                    .fill(store.isOnline ? Color.green : Color.red)
                    .frame(width: 7, height: 7)
                Text(store.isOnline ? "设备在线 \(store.deviceState?.ip ?? "")" : "设备离线")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Spacer()

                Text(resultSummary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private var resultSummary: String {
        let count = store.filtered.count
        if store.query.isEmpty {
            return "共 \(store.parts.count) 个元件"
        }
        return count == 1 ? "命中 1 个，已自动亮灯" : "命中 \(count) 个"
    }

    private func errorBar(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text).font(.caption)
            Spacer()
            Button("重试") {
                Task { await store.refresh() }
            }
            .font(.caption.bold())
        }
        .foregroundStyle(Color.orange)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    // MARK: - 列表

    @ViewBuilder
    private var content: some View {
        if store.filtered.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: store.query.isEmpty ? "shippingbox" : "magnifyingglass")
                    .font(.system(size: 44))
                    .foregroundStyle(.tertiary)
                Text(store.query.isEmpty ? "还没有元件，去网页后台添加" : "没有匹配的元件")
                    .foregroundStyle(.secondary)
                if store.query.isEmpty {
                    Button("打开网页后台说明") {
                        showSettings = true
                    }
                    .font(.footnote)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(store.filtered) { part in
                    PartRowView(part: part, isLit: store.litSlot == part.slot)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            Task { await store.light(part) }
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
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button {
                        Task { await store.allOff() }
                    } label: {
                        Label("全部熄灭", systemImage: "lightbulb.slash")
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
                .padding(.vertical, 8)
                .background(.ultraThinMaterial)
            }
        }
    }

    // MARK: - 工具栏

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showScanner = true
            } label: {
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
