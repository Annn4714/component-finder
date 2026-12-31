import Foundation
import SwiftUI

/// 一次扫码的结果
struct ScanHit: Identifiable {
    let id = UUID()
    let code: String
    let matches: [Part]
    let message: String
    var slot: Int? = nil
}

/// BOM 里的一行
struct BomItem: Identifiable {
    enum State { case todo, done, missing }

    let id = UUID()
    var name: String
    var qty: String
    var designator: String
    var state: State = .todo
}

/// BOM 解析失败的原因
struct BomParseError: LocalizedError {
    let message: String

    var errorDescription: String? { message }
}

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

    /// 搜索结果：没输入关键词时按名称排序显示全部；最高分明显领先时只保留最优项
    var filtered: [Part] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return sortedAll }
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
        litSlots = []
    }

    // MARK: - 扫码

    /// 二维码内容形如 `CF:单片机|stc89c52rc`，也兼容纯数字格位号
    func scan(_ code: String) async -> ScanHit {
        let raw = code.trimmingCharacters(in: .whitespacesAndNewlines)

        var name = ""
        var spec = ""
        var slotNumber: Int?

        if raw.uppercased().hasPrefix("CF:") {
            let body = String(raw.dropFirst(3))
            let comps = body.components(separatedBy: "|")
            name = comps.first?.trimmingCharacters(in: .whitespaces) ?? ""
            if comps.count > 1 {
                spec = comps[1].trimmingCharacters(in: .whitespaces)
            }
            if comps.count == 1, let n = Int(name) {
                slotNumber = n
                name = ""
            }
        } else if let n = Int(raw) {
            slotNumber = n
        }

        if let n = slotNumber, n >= 1 {
            let slot = n - 1
            let here = parts.filter { $0.slot == slot }
            if here.isEmpty {
                return ScanHit(code: raw, matches: [], message: "第 \(n) 格是空的", slot: slot)
            }
            await lightSlots([slot])
            return ScanHit(code: raw, matches: here, message: "", slot: slot)
        }

        let hits = matchParts(name: name, spec: spec)
        guard !hits.isEmpty else {
            return ScanHit(code: raw, matches: [], message: "库里没有匹配的元件", slot: nil)
        }
        if hits.count <= 2 {
            await lightSlots(hits.map(\.slot))
        }
        let msg = hits.count > 2 ? "匹配到 \(hits.count) 个，点一个亮灯" : ""
        return ScanHit(code: raw, matches: hits, message: msg, slot: nil)
    }

    private func matchParts(name: String, spec: String) -> [Part] {
        let n = Self.compact(name)
        let s = Self.compact(spec)
        guard !n.isEmpty || !s.isEmpty else { return [] }

        var result: [(Part, Int)] = []
        for part in parts {
            let pn = Self.compact(part.name)
            let ps = Self.compact(part.spec)
            var score = 0
            if !n.isEmpty {
                if pn == n {
                    score += 500
                } else if !pn.isEmpty && (pn.contains(n) || n.contains(pn)) {
                    score += 350
                }
            }
            if !s.isEmpty {
                if ps == s {
                    score += 500
                } else if !ps.isEmpty && (ps.contains(s) || s.contains(ps)) {
                    score += 350
                }
            }
            if score >= 350 {
                result.append((part, score))
            }
        }
        return result.sorted { $0.1 > $1.1 }.map { $0.0 }
    }

    /// 把整盒元件（同码命中的多条）移动到新的格位
    func move(_ items: [Part], toSlot slot: Int) async {
        guard !items.isEmpty, slot >= 0 else { return }
        for var part in items {
            part.slot = slot
            try? await client.upsert(part)
        }
        await refresh()
        await lightSlots([slot])
    }

    // MARK: - 增删改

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

    /// 修改设备 Wi-Fi（设备会重启）
    func applyWiFi(ssid: String, password: String) async -> Bool {
        do {
            try await client.setWiFi(ssid: ssid, password: password)
            isOnline = false
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func reboot() async {
        try? await client.reboot()
        isOnline = false
        litSlots = []
    }

    // MARK: - BOM

    func parseBom(_ text: String) -> Result<[BomItem], BomParseError> {
        let lines = text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count >= 2 else { return .failure(BomParseError(message: "内容太少，至少需要表头 + 一行数据")) }

        let delimiter: Character = lines[0].contains("\t") ? "\t" : ","
        let rows = lines.map { Self.splitRow($0, delimiter: delimiter) }
        let header = rows[0].map { $0.trimmingCharacters(in: .whitespaces).lowercased() }

        let want = bomHeader.trimmingCharacters(in: .whitespaces).lowercased()
        guard let nameIndex = header.firstIndex(of: want) else {
            return .failure(BomParseError(message: "找不到「\(bomHeader)」这一列。当前表头：\(rows[0].joined(separator: " | "))"))
        }
        let qtyIndex = header.firstIndex(of: "quantity") ?? header.firstIndex(of: "数量")
        let designatorIndex = header.firstIndex(of: "designator") ?? header.firstIndex(of: "位号")

        var items: [BomItem] = []
        for row in rows.dropFirst() {
            guard nameIndex < row.count else { continue }
            let name = row[nameIndex].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            let qty = qtyIndex.flatMap { $0 < row.count ? row[$0] : nil } ?? ""
            let des = designatorIndex.flatMap { $0 < row.count ? row[$0] : nil } ?? ""
            items.append(BomItem(name: name, qty: qty, designator: des))
        }
        guard !items.isEmpty else { return .failure(BomParseError(message: "表里没有读到有效数据行")) }
        return .success(items)
    }

    static func splitRow(_ line: String, delimiter: Character) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        var iterator = line.makeIterator()
        var pending: Character?

        while let ch = pending ?? iterator.next() {
            pending = nil
            if ch == "\"" {
                if inQuotes {
                    if let next = iterator.next() {
                        if next == "\"" {
                            current.append("\"")
                        } else {
                            inQuotes = false
                            pending = next
                        }
                    } else {
                        inQuotes = false
                    }
                } else {
                    inQuotes = true
                }
                continue
            }
            if ch == delimiter && !inQuotes {
                fields.append(current)
                current = ""
                continue
            }
            current.append(ch)
        }
        fields.append(current)
        return fields
    }

    /// BOM 里某一行去库里找
    func locate(_ item: BomItem) -> [Part] {
        let raw = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return [] }
        let list = parts.compactMap { part -> (Part, Int)? in
            let s = Self.score(part, query: raw)
            return s > 0 ? (part, s) : nil
        }
        .sorted { $0.1 > $1.1 }
        return list.map { $0.0 }
    }

    // MARK: - 备份

    func exportData() -> Data? {
        try? JSONEncoder().encode(parts)
    }

    /// 导入备份：逐条写入设备
    func importData(_ data: Data) async throws {
        let incoming = try JSONDecoder().decode([Part].self, from: data)
        for part in incoming {
            try await client.upsert(part)
        }
        await refresh()
    }
}
