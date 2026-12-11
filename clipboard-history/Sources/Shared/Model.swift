import Foundation

/// 历史里的一条记录。
struct ClipItem: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case text, image, files }

    /// 文字条目的语义分类，用于面板左侧细分图标。
    enum TextBadge: Equatable {
        case color(String)   // 规范化后的 6 位大写十六进制，如 "34A77A"
        case link
        case code
        case path
        case plain
    }

    var id: String
    var kind: Kind
    var text: String?          // kind == .text
    var files: [String]?       // kind == .files，完整路径
    var imageFile: String?     // kind == .image，images/ 目录下的文件名
    var width: Int?
    var height: Int?
    var hash: String           // 内容指纹，用来去重
    var app: String?           // 来源 app 的 bundle id
    var appName: String?
    var date: Date
    var pinned: Bool = false

    /// 列表里显示的一行标题（长文字截断、换行压成空格）。
    var title: String {
        switch kind {
        case .text:
            let s = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let head = String(s.prefix(300))
            return head.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        case .image:
            return "图片 \(width ?? 0)×\(height ?? 0)"
        case .files:
            let names = (files ?? []).map { ($0 as NSString).lastPathComponent }
            guard let first = names.first else { return "文件" }
            return names.count == 1 ? first : "\(first) 等 \(names.count) 个文件"
        }
    }

    /// 搜索时用来匹配的文字。
    var searchText: String {
        var parts: [String] = []
        switch kind {
        case .text: parts.append(text ?? "")
        case .image: parts.append("图片 image \(width ?? 0)x\(height ?? 0)")
        case .files: parts.append(contentsOf: files ?? [])
        }
        if let appName { parts.append(appName) }
        return parts.joined(separator: "\n")
    }

    var textBadge: TextBadge {
        guard kind == .text else { return .plain }
        let raw = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return .plain }

        if raw.hasPrefix("#") && !raw.contains("\n") {
            let hex = String(raw.dropFirst())
            if (hex.count == 6 || hex.count == 3), hex.allSatisfy(\.isHexDigit) {
                let full = hex.count == 3 ? hex.map { "\($0)\($0)" }.joined() : hex
                return .color(full.uppercased())
            }
        }
        if !raw.contains("\n") && !raw.contains(" ") {
            let lower = raw.lowercased()
            if lower.hasPrefix("https://") || lower.hasPrefix("http://") {
                return .link
            }
            if (raw.hasPrefix("~/") || raw.hasPrefix("/")), raw.count > 2 {
                return .path
            }
        }
        let codePrefixes = [
            "git ", "xcrun ", "brew ", "curl ", "cd ", "sudo ", "npm ", "pnpm ", "python", "swift ",
            "let ", "var ", "func ", "import ", "struct ", "class ", "enum ", "const ", "export ", "def ", "return ",
        ]
        let firstLine = raw.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? raw
        if codePrefixes.contains(where: { firstLine.hasPrefix($0) }) {
            return .code
        }
        if raw.contains("\n"),
           raw.contains("{") || raw.contains("}") || raw.contains("->") || raw.contains("==") || raw.contains("    ") {
            return .code
        }
        return .plain
    }
}

struct ExcludedApp: Codable, Equatable, Identifiable {
    var bundleID: String
    var name: String
    var id: String { bundleID }
}

/// 全局快捷键。modifiers 用 Carbon 的数值：⌘=0x100 ⇧=0x200 ⌥=0x800 ⌃=0x1000。
struct HotKeySpec: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var display: String

    static let cmd: UInt32 = 0x100, shift: UInt32 = 0x200, option: UInt32 = 0x800, control: UInt32 = 0x1000
    static let `default` = HotKeySpec(keyCode: 8, modifiers: cmd | option, display: "⌥⌘C")
}

/// 用户设置。
struct Prefs: Codable, Equatable {
    var maxItems = 200
    var excluded: [ExcludedApp] = Prefs.defaultExcluded
    var hotKey = HotKeySpec.default
    var welcomed = false

    static let defaultExcluded = [
        ExcludedApp(bundleID: "com.1password.1password", name: "1Password"),
        ExcludedApp(bundleID: "com.agilebits.onepassword7", name: "1Password 7"),
    ]

    init() {}

    // 旧版本的设置文件里缺字段时用默认值，不报错。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        maxItems = max(1, try c.decodeIfPresent(Int.self, forKey: .maxItems) ?? 200)
        excluded = try c.decodeIfPresent([ExcludedApp].self, forKey: .excluded) ?? Prefs.defaultExcluded
        hotKey = try c.decodeIfPresent(HotKeySpec.self, forKey: .hotKey) ?? .default
        welcomed = try c.decodeIfPresent(Bool.self, forKey: .welcomed) ?? false
    }

    func isExcluded(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return excluded.contains { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
    }
}

enum Paths {
    /// 数据目录：默认 ~/Library/Application Support/ClipboardHistory，设 CH_HOME 可切换独立目录（如截图演示）。
    static var dataDir: URL {
        if let o = ProcessInfo.processInfo.environment["CH_HOME"], !o.isEmpty {
            return URL(fileURLWithPath: o, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClipboardHistory", isDirectory: true)
    }

    /// 建目录并收紧权限（只有本人能读）。
    static func ensure(_ dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
    }

    static func writePrivate(_ data: Data, to url: URL) {
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

enum PrefsStore {
    static func url(in dir: URL) -> URL { dir.appendingPathComponent("settings.json") }

    static func load(from dir: URL) -> Prefs {
        guard let data = try? Data(contentsOf: url(in: dir)),
              let p = try? JSONDecoder().decode(Prefs.self, from: data) else { return Prefs() }
        return p
    }

    static func save(_ p: Prefs, to dir: URL) {
        Paths.ensure(dir)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(p) { Paths.writePrivate(data, to: url(in: dir)) }
    }
}
