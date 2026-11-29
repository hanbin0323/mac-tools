import Foundation

/// 把文件导入 Sooty 素材库。
///
/// Sooty 运行时会在本机开一个只监听 127.0.0.1 的接口，端口和令牌写在
/// ~/Library/Application Support/SOOTY/api.json 里（这是它留给脚本用的）。
enum Sooty {
    static let appPath = "/Applications/Sooty.app"

    static var installed: Bool { FileManager.default.fileExists(atPath: appPath) }

    struct Outcome {
        var added = 0, duplicates = 0, failed = 0
        var errors: [String] = []

        var summary: String {
            var parts: [String] = []
            if added > 0 { parts.append("导入 \(added) 项") }
            if duplicates > 0 { parts.append("\(duplicates) 项库里已有") }
            if failed > 0 { parts.append("\(failed) 项失败") }
            return parts.isEmpty ? "没有可导入的内容" : parts.joined(separator: "，")
        }
    }

    enum Problem: Error {
        case notRunning
        case failed(String)
    }

    private static func endpoint() -> (port: Int, token: String)? {
        let file = URL(fileURLWithPath: Paths.realHome).appendingPathComponent("Library/Application Support/SOOTY/api.json")
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let port = json["port"] as? Int, let token = json["token"] as? String else { return nil }
        return (port, token)
    }

    static func importFiles(_ urls: [URL]) async throws -> Outcome {
        guard let (port, token) = endpoint(), let url = URL(string: "http://127.0.0.1:\(port)/api/v1/import") else {
            throw Problem.notRunning
        }
        var req = URLRequest(url: url, timeoutInterval: 120)
        req.httpMethod = "POST"
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue("FinderPlus", forHTTPHeaderField: "X-Sooty-Client")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["items": urls.map { ["path": $0.path] }])

        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch let e as URLError where e.code == .cannotConnectToHost || e.code == .networkConnectionLost {
            throw Problem.notRunning       // api.json 是上次运行留下的，Sooty 现在没开
        } catch {
            throw Problem.failed(error.localizedDescription)
        }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Problem.failed(json["error"] as? String ?? "Sooty 拒绝了请求")
        }
        var out = Outcome()
        out.added = json["added"] as? Int ?? 0
        out.duplicates = json["duplicates"] as? Int ?? 0
        out.failed = json["failed"] as? Int ?? 0
        out.errors = (json["items"] as? [[String: Any]] ?? []).compactMap { $0["error"] as? String }
        return out
    }
}
