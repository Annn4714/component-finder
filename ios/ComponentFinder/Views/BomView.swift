import SwiftUI
import UniformTypeIdentifiers

/// BOM 找料：粘贴或导入 BOM，逐条定位并亮灯。
struct BomView: View {
    @EnvironmentObject private var store: PartStore
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var items: [BomItem] = []
    @State private var errorText: String?
    @State private var showFile = false

    @State private var candidates: [Part] = []
    @State private var candidateItem: BomItem?
    @State private var toast: String?

    private var doneCount: Int {
        items.filter { $0.state == .done }.count
    }

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    editor
                } else {
                    results
                }
            }
            .navigationTitle("BOM 找料")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if items.isEmpty {
                        Button("解析") { parse() }
                            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } else {
                        Button("重新导入") {
                            items = []
                            text = ""
                            errorText = nil
                        }
                    }
                }
            }
            .sheet(item: $candidateItem) { item in
                candidateSheet(for: item)
            }
            .fileImporter(
                isPresented: $showFile,
                allowedContentTypes: [.commaSeparatedText, .plainText, .text]
            ) { result in
                loadFile(result)
            }
            .overlay(alignment: .bottom) {
                if let toast {
                    Text(toast)
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 28)
                }
            }
        }
    }

    // MARK: - 输入

    private var editor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("把 BOM 表格内容粘贴进来（逗号或 Tab 分隔都行），也可以从文件导入。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                TextEditor(text: $text)
                    .font(.system(.footnote, design: .monospaced))
                    .frame(minHeight: 240)
                    .padding(6)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                    )

                Text("按「\(store.bomHeader)」这一列识别元件名称，可在设置里修改列名。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Button {
                    showFile = true
                } label: {
                    Label("从文件导入 CSV", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.bordered)

                if let errorText {
                    Text(errorText)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(16)
        }
    }

    // MARK: - 结果

    private var results: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: Double(doneCount), total: Double(max(1, items.count)))
                    Text("已完成 \(doneCount) / \(items.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    Button {
                        locate(item)
                    } label: {
                        row(index: index, item: item)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func row(index: Int, item: BomItem) -> some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 24, alignment: .trailing)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                HStack(spacing: 8) {
                    if !item.qty.isEmpty { Text("×\(item.qty)") }
                    if !item.designator.isEmpty {
                        Text(item.designator).lineLimit(1)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            Spacer()

            switch item.state {
            case .todo:
                Image(systemName: "circle")
                    .foregroundStyle(.tertiary)
            case .done:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .missing:
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
            }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }

    private func candidateSheet(for item: BomItem) -> some View {
        NavigationStack {
            List(candidates) { part in
                Button {
                    if let idx = items.firstIndex(where: { $0.id == item.id }) {
                        items[idx].state = .done
                    }
                    let slot = part.slot
                    candidateItem = nil
                    Task { await store.lightSlots([slot]) }
                } label: {
                    HStack(spacing: 12) {
                        Text("第 \(part.slotNumber) 格")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.cyan)
                            .frame(width: 64, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(part.name).font(.subheadline.weight(.medium))
                            if !part.spec.isEmpty {
                                Text(part.spec).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: "lightbulb")
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("匹配到 \(candidates.count) 个")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { candidateItem = nil }
                }
            }
        }
    }

    // MARK: - 动作

    private func parse() {
        switch store.parseBom(text) {
        case .success(let parsed):
            items = parsed
            errorText = nil
        case .failure(let reason):
            errorText = reason.message
        }
    }

    private func locate(_ item: BomItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        let hits = store.locate(item)

        if hits.isEmpty {
            items[idx].state = .missing
            showToast("库里没有：\(item.name)")
        } else if hits.count <= 2 {
            items[idx].state = .done
            let slots = hits.map(\.slot)
            Task { await store.lightSlots(slots) }
        } else {
            candidates = hits
            candidateItem = item
        }
    }

    private func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            toast = nil
        }
    }

    private func loadFile(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let needsScope = url.startAccessingSecurityScopedResource()
        defer { if needsScope { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else {
            errorText = "读取文件失败"
            return
        }
        if let utf8 = String(data: data, encoding: .utf8) {
            text = utf8
        } else if let gbk = String(data: data, encoding: String.Encoding(rawValue: 0x80000632)) {
            text = gbk
        } else {
            errorText = "文件编码无法识别，请另存为 UTF-8 后再试"
            return
        }
        parse()
    }
}
