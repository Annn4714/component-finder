import Foundation

/// 一个元件条目。
/// 注意：`slot` 是设备端编号，从 0 开始；界面上统一显示 `slotNumber`（从 1 开始）。
struct Part: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var spec: String
    var note: String
    var slot: Int
    var qty: Int

    /// 给用户看的格子号（1 起）
    var slotNumber: Int { slot + 1 }

    init(id: String = "", name: String, spec: String = "", note: String = "", slot: Int = 0, qty: Int = 0) {
        self.id = id
        self.name = name
        self.spec = spec
        self.note = note
        self.slot = slot
        self.qty = qty
    }

    enum CodingKeys: String, CodingKey {
        case id, name, spec, note, slot, qty
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        spec = (try? c.decode(String.self, forKey: .spec)) ?? ""
        note = (try? c.decode(String.self, forKey: .note)) ?? ""
        slot = (try? c.decode(Int.self, forKey: .slot)) ?? 0
        qty = (try? c.decode(Int.self, forKey: .qty)) ?? 0
    }
}

struct DeviceState: Decodable {
    let ip: String?
    let ssid: String?
    let rssi: Int?
    let uptime: Int?
    let slots: Int?
    let parts: Int?
    let lit: Int?
}
