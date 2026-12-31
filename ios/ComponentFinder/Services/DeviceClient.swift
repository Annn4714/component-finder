import Foundation

enum DeviceError: LocalizedError {
    case badHost
    case offline
    case server(Int, String)

    var errorDescription: String? {
        switch self {
        case .badHost:
            return "设备地址无效，请在设置里填写正确的 IP"
        case .offline:
            return "连不上设备，确认手机和主板在同一个 Wi-Fi"
        case let .server(code, msg):
            return "设备返回错误 \(code)\(msg.isEmpty ? "" : "：\(msg)")"
        }
    }
}

/// 与 ESP32-S3 通信的客户端，全部走局域网 HTTP。
final class DeviceClient {
    var host: String

    private let session: URLSession

    init(host: String) {
        self.host = host
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 6
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    // MARK: - 基础请求

    private func makeURL(_ path: String) throws -> URL {
        var base = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { throw DeviceError.badHost }
        if !base.lowercased().hasPrefix("http") {
            base = "http://" + base
        }
        guard let url = URL(string: base + path) else { throw DeviceError.badHost }
        return url
    }

    private func request(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        var req = URLRequest(url: try makeURL(path))
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw DeviceError.offline }
            guard (200..<300).contains(http.statusCode) else {
                let msg = String(data: data, encoding: .utf8) ?? ""
                throw DeviceError.server(http.statusCode, msg)
            }
            return data
        } catch let error as DeviceError {
            throw error
        } catch {
            throw DeviceError.offline
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw DeviceError.server(0, "数据格式异常")
        }
    }

    // MARK: - 接口

    func state() async throws -> DeviceState {
        let data = try await request("/api/state")
        return try decode(DeviceState.self, from: data)
    }

    func parts() async throws -> [Part] {
        let data = try await request("/api/parts")
        return try decode([Part].self, from: data)
    }

    /// 点亮单个格位
    func light(slot: Int, milliseconds: Int = 5000) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["slot": slot, "ms": milliseconds])
        _ = try await request("/api/light", method: "POST", body: body)
    }

    /// 一次点亮多个格位
    func light(slots: [Int], milliseconds: Int = 5000) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["slots": slots, "ms": milliseconds])
        _ = try await request("/api/light", method: "POST", body: body)
    }

    func lightOff() async throws {
        let body = try JSONSerialization.data(withJSONObject: [String: Any]())
        _ = try await request("/api/light/off", method: "POST", body: body)
    }

    func upsert(_ part: Part) async throws {
        let body = try JSONEncoder().encode(part)
        _ = try await request("/api/parts", method: "POST", body: body)
    }

    func delete(id: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["id": id])
        _ = try await request("/api/parts/delete", method: "POST", body: body)
    }

    /// 保存 Wi-Fi 配置（设备会重启），需要固件支持
    func setWiFi(ssid: String, password: String) async throws {
        var payload: [String: Any] = ["ssid": ssid]
        if !password.isEmpty { payload["password"] = password }
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await request("/api/wifi", method: "POST", body: body)
    }

    /// 重启设备，需要固件支持
    func reboot() async throws {
        let body = try JSONSerialization.data(withJSONObject: [String: Any]())
        _ = try await request("/api/reboot", method: "POST", body: body)
    }
}
