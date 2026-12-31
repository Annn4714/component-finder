import Foundation
import SwiftUI

@MainActor
final class PartStore: ObservableObject {
    @Published var parts: [Part] = []
    @Published var query: String = "" { didSet { scheduleAutoLight() } }
    @Published var isOnline: Bool = false
    @Published var isLoading: Bool = false
    @Published var lastError: String?
    @Published var litSlots: Set<Int> = []
    @Published var deviceState: DeviceState?
    @Published var slotsTotal: Int = 132

    @Published var host: String {
        didSet {
            UserDefaults.standard.set(host, forKey: Self.hostKey)
            client.host = host
        }
    }

    @Published var autoLight: Bool {
        didSet { UserDefaults.standard.set(autoLight, forKey: Self.autoKey) }
    }

    /// 每行格位数，4...16
    @Published var columns: Int {
        didSet { UserDefaults.standard.set(columns, forKey: Self.columnsKey) }
    }

    /// BOM 表里表示元件名称的列名
    @Published var bomHeader: String {
        didSet { UserDefaults.standard.set(bomHeader, forKey: Self.bomHeaderKey) }
    }

    private static let hostKey = "device.host"
    private static let autoKey = "device.autoLight"
    private static let columnsKey = "ui.columns"
    private static let bomHeaderKey = "bom.header"
    private static let defaultHost = "192.168.1.100"

    private var client: DeviceClient
    private var autoLightTask: Task<Void, Never>?
    private var clearTask: Task<Void, Never>?

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.hostKey) ?? Self.defaultHost
        host = saved
        client = DeviceClient(host: saved)
        autoLight = UserDefaults.standard.object(forKey: Self.autoKey) as? Bool ?? true

        let cols = UserDefaults.standard.integer(forKey: Self.columnsKey)
        columns = (4...16).contains(cols) ? cols : 8

        let header = UserDefaults.standard.string(forKey: Self.bomHeaderKey)
        bomHeader = (header?.isEmpty == false) ? header! : "Comment"
    }

    // MARK: - 搜索打分

    static func normalize(_ raw: String) -> String {
        let folded = raw.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "zh_CN"))
        var out = ""
        for ch in folded {
            switch ch {
            case "-", "_", "/", "·", ".", ",", "，", "、", " ", "\t", "(", ")", "（", "）":
                out.append(" ")
            default:
                out.append(ch)
            }
        }
        return out.split(separator: " ").joined(separator: " ")
    }

    static func compact(_ raw: String) -> String {
        normalize(raw).replacingOccurrences(of: " ", with: "")
    }

    /// 与网页后台一致的打分规则
    static func score(_ part: Part, query rawQuery: String) -> Int {
        let qn = compact(rawQuery)
        guard !qn.isEmpty else { return 0 }

        let name = compact(part.name)
        let spec = compact(part.spec)
        let note = compact(part.note)

        var best = 0
        if !name.isEmpty {
            if name == qn {
                best = 1000
            } else if name.hasPrefix(qn) {
                best = max(best, 900 - min(90, name.count - qn.count))
            } else if name.contains(qn) {
                best = max(best, 800)
            }
            if qn.contains(name) {
                best = max(best, 780 - min(79, qn.count - name.count))
            }
        }
        if !spec.isEmpty {
            if spec == qn {
                best = max(best, 960)
            } else if spec.contains(qn) {
                best = max(best, 740)
            } else if qn.contains(spec) {
                best = max(best, 720 - min(79, qn.count - spec.count))
            }
        }
        if !note.isEmpty && note.contains(qn) {
            best = max(best, 500)
        }
        if best > 0 { return best }

        let tokens = normalize(rawQuery).split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard tokens.count > 1 else { return 0 }

        let hay = name + " " + spec + " " + note
        var hit = 0
        for t in tokens where hay.contains(t) { hit += 1 }
        guard hit > 0 else { return 0 }
        let ratio = Double(hit) / Double(tokens.count)
        guard ratio >= 0.6 else { return 0 }
        return 600 + Int(ratio * 100)
    }

    private var scored: [(part: Part, score: Int)] {
        let raw = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return [] }
        return parts.compactMap { part -> (part: Part, score: Int)? in
            let s = Self.score(part, query: raw)
            return s > 0 ? (part: part, score: s) : nil
        }
        .sorted { lhs, rhs in
            lhs.score != rhs.score ? lhs.score > rhs.score : lhs.part.slotNumber < rhs.part.slotNumber
        }
    }

    /// 搜索结果：最高分明显领先时只保留最优项
    var filtered: [Part] {
        let list = scored
        guard let top = list.first else { return [] }
        if top.score >= 780 && (list.count == 1 || top.score - list[1].score >= 100) {
            return [top.part]
        }
        return list.map { $0.part }
    }

    /// 按名称字母（中文按拼音）排序的全部元件
    var sortedAll: [Part] {
        parts.sorted { lhs, rhs in
            let r = lhs.name.localizedStandardCompare(rhs.name)
            return r == .orderedSame ? lhs.slotNumber < rhs.slotNumber : r == .orderedAscending
        }
    }

    // MARK: - 自动亮灯

    private func scheduleAutoLight() {
        autoLightTask?.cancel()
        guard autoLight else { return }

        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        autoLightTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 260_000_000)
            guard !Task.isCancelled, let self else { return }

            if keyword.isEmpty {
                await self.allOff()
                return
            }
            let results = self.filtered
            if results.count >= 1 && results.count <= 2 {
                await self.lightSlots(results.map(\.slot))
            } else {
                await self.allOff()
            }
        }
    }

    // MARK: - 网络

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            parts = try await client.parts()
            if let state = try? await client.state() {
                deviceState = state
                if let total = state.slots, total > 0 { slotsTotal = total }
            }
            isOnline = true
            lastError = nil
        } catch {
            isOnline = false
            lastError = error.localizedDescription
        }
    }

    func lightSlots(_ slots: [Int], milliseconds: Int = 5000) async {
        guard !slots.isEmpty else { return }
        do {
            try await client.light(slots: slots, milliseconds: milliseconds)
            litSlots = Set(slots)
            lastError = nil
            clearTask?.cancel()
            clearTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(milliseconds) * 1_000_000)
                guard !Task.isCancelled else { return }
                self?.litSlots = []
            }
        } catch {
            lastError = error.localizedDescription
            isOnline = false
        }
    }

    func allOff() async {
        try? await client.lightOff()
        litSlot = nil
    }

    /// 扫码：二维码内容为格子号，兼容 "12" 与 "CF:12"
    func handleScannedCode(_ code: String) async {
        let digits = code.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
        guard let number = Int(digits), number >= 1 else {
            lastError = "二维码内容无法识别：\(code)"
            return
        }
        await lightSlot(number - 1)
    }

    func save(_ part: Part) async {
        do {
            try await client.upsert(part)
            await refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func delete(_ part: Part) async {
        do {
            try await client.delete(id: part.id)
            await refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func testConnection() async {
        do {
            deviceState = try await client.state()
            isOnline = true
            lastError = nil
        } catch {
            isOnline = false
            lastError = error.localizedDescription
        }
    }
}
