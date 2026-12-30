import Foundation
import SwiftUI

@MainActor
final class PartStore: ObservableObject {
    @Published var parts: [Part] = []
    @Published var query: String = "" { didSet { scheduleAutoLight() } }
    @Published var isOnline: Bool = false
    @Published var isLoading: Bool = false
    @Published var lastError: String?
    @Published var litSlot: Int?
    @Published var deviceState: DeviceState?

    @Published var host: String {
        didSet {
            UserDefaults.standard.set(host, forKey: Self.hostKey)
            client.host = host
        }
    }

    @Published var autoLight: Bool {
        didSet { UserDefaults.standard.set(autoLight, forKey: Self.autoKey) }
    }

    private static let hostKey = "device.host"
    private static let autoKey = "device.autoLight"
    private static let defaultHost = "192.168.1.100"

    private var client: DeviceClient
    private var autoLightTask: Task<Void, Never>?
    private var clearTask: Task<Void, Never>?

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.hostKey) ?? Self.defaultHost
        host = saved
        client = DeviceClient(host: saved)
        autoLight = UserDefaults.standard.object(forKey: Self.autoKey) as? Bool ?? true
    }

    // MARK: - 列表与搜索

    /// 按首字母（中文按拼音）排序后的结果
    var filtered: [Part] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matched: [Part]

        if keyword.isEmpty {
            matched = parts
        } else {
            matched = parts.filter { part in
                part.name.lowercased().contains(keyword)
                    || part.spec.lowercased().contains(keyword)
                    || part.note.lowercased().contains(keyword)
                    || Self.pinyin(part.name).contains(keyword)
            }
        }

        return matched.sorted { lhs, rhs in
            let result = lhs.name.localizedStandardCompare(rhs.name)
            if result == .orderedSame {
                return lhs.slotNumber < rhs.slotNumber
            }
            return result == .orderedAscending
        }
    }

    private static func pinyin(_ text: String) -> String {
        let mutable = NSMutableString(string: text) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)
        return (mutable as String).lowercased()
    }

    // MARK: - 自动亮灯

    /// 搜索命中唯一结果时自动点亮；多个结果则等用户手动点
    private func scheduleAutoLight() {
        autoLightTask?.cancel()
        guard autoLight else { return }

        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }

        autoLightTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard !Task.isCancelled, let self else { return }
            let results = self.filtered
            if results.count == 1, let only = results.first {
                await self.light(only)
            }
        }
    }

    // MARK: - 网络

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            parts = try await client.parts()
            deviceState = try? await client.state()
            isOnline = true
            lastError = nil
        } catch {
            isOnline = false
            lastError = error.localizedDescription
        }
    }

    func light(_ part: Part) async {
        await lightSlot(part.slot)
    }

    func lightSlot(_ slot: Int) async {
        do {
            try await client.light(slot: slot)
            litSlot = slot
            lastError = nil

            clearTask?.cancel()
            clearTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard !Task.isCancelled else { return }
                self?.litSlot = nil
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
