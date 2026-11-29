import Foundation

/// 主程序（不在沙盒里）和 Mail 扩展（在沙盒里）共用同一个文件夹：
/// ~/Library/Application Support/MailTranslator/
/// 扩展通过 entitlements 里的 home-relative-path 例外获得这个文件夹的读写权限。
enum Paths {
    static let appName = "MailTranslator"
    static let appBundleID = "com.hanbin.MailTranslator"

    static let root: URL = {
        if let o = ProcessInfo.processInfo.environment["MT_HOME"], !o.isEmpty {
            return URL(fileURLWithPath: o, isDirectory: true)
        }
        // 沙盒里 NSHomeDirectory() 是容器路径，这里要真实的用户主目录。
        var home = NSHomeDirectory()
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            home = String(cString: dir)
        }
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library/Application Support/\(appName)", isDirectory: true)
    }()

    static var config: URL { root.appendingPathComponent("config.json") }
    static var log: URL { root.appendingPathComponent("mt.log") }
    static var cache: URL { root.appendingPathComponent("cache", isDirectory: true) }

    static func ensure() {
        try? FileManager.default.createDirectory(
            at: cache, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
    }
}

struct Config: Codable, Equatable {
    /// off 关闭 | bilingual 双语对照 | replace 仅译文
    var mode = "bilingual"
    /// auto 打开邮件自动翻译 | manual 点横幅按钮才翻译
    var trigger = "auto"
    /// BCP-47，例如 zh-Hans、en、ja
    var targetLanguage = "zh-Hans"
    /// sidebar 左侧色条 | highlight 浅色底 | plain 无装饰
    var style = "sidebar"
    var accentColor = "#34A77A"
    /// 译文字号，百分比
    var fontScale = 100
    /// 译文不透明度，百分比
    var opacity = 100

    /// 深色模式：off 关闭 | auto 跟随系统外观 | on 始终深色
    var darkMode = "auto"
    /// 深色模式的底色
    var darkBackground = "#1E1E1E"

    /// 打开邮件时最多等多久再显示（没翻完的部分随后自动补上）
    var firstPaintSeconds = 2.5
    /// 单封邮件最多翻译多少字符
    var maxChars = 60000
    /// 翻译完成后自动让 Mail 刷新
    var autoReload = true
    /// 改这个数字会让旧缓存全部失效
    var cacheEpoch = 0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? def
        }
        mode = v(.mode, d.mode)
        trigger = v(.trigger, d.trigger)
        targetLanguage = v(.targetLanguage, d.targetLanguage)
        style = v(.style, d.style)
        accentColor = v(.accentColor, d.accentColor)
        fontScale = v(.fontScale, d.fontScale)
        opacity = v(.opacity, d.opacity)
        darkMode = v(.darkMode, d.darkMode)
        darkBackground = v(.darkBackground, d.darkBackground)
        firstPaintSeconds = v(.firstPaintSeconds, d.firstPaintSeconds)
        maxChars = v(.maxChars, d.maxChars)
        autoReload = v(.autoReload, d.autoReload)
        cacheEpoch = v(.cacheEpoch, d.cacheEpoch)
    }

    /// 决定译文是否可以复用的那部分设置。
    /// （"apple"、"system" 两项是固定值，留着是为了让以前的缓存继续有效。）
    var translationSignature: String {
        [targetLanguage, "apple", "system", String(cacheEpoch), mode == "replace" ? "r" : "b"]
            .joined(separator: "\u{1}")
    }
}

enum ConfigStore {
    private static let lock = NSLock()
    private static var cached: Config?
    private static var cachedStamp: Date?

    static func load() -> Config {
        lock.lock(); defer { lock.unlock() }
        let stamp = (try? FileManager.default.attributesOfItem(atPath: Paths.config.path))?[.modificationDate] as? Date
        if let c = cached, stamp == cachedStamp { return c }
        var cfg = Config()
        if let data = try? Data(contentsOf: Paths.config),
           let decoded = try? JSONDecoder().decode(Config.self, from: data) {
            cfg = decoded
        }
        cached = cfg
        cachedStamp = stamp
        return cfg
    }

    @discardableResult
    static func save(_ cfg: Config) -> Bool {
        lock.lock(); defer { lock.unlock() }
        Paths.ensure()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(cfg) else { return false }
        do {
            try data.write(to: Paths.config, options: .atomic)
            // 只允许本人读写。
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Paths.config.path)
            cached = nil
            cachedStamp = nil
            return true
        } catch {
            return false
        }
    }
}

enum Log {
    private static let queue = DispatchQueue(label: "mt.log")
    private static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func write(_ message: String) {
        let line = "\(formatter.string(from: Date())) \(message)\n"
        queue.async {
            Paths.ensure()
            let url = Paths.log
            let fm = FileManager.default
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 2_000_000 {
                let old = url.deletingLastPathComponent().appendingPathComponent("mt.old.log")
                try? fm.removeItem(at: old)
                try? fm.moveItem(at: url, to: old)
            }
            if !fm.fileExists(atPath: url.path) {
                fm.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
            }
            if let h = try? FileHandle(forWritingTo: url) {
                defer { try? h.close() }
                _ = try? h.seekToEnd()
                try? h.write(contentsOf: Data(line.utf8))
            }
        }
    }

    /// 命令行工具退出前调用，确保日志写完。
    static func flush() { queue.sync {} }
}

enum LangNames {
    /// 设置界面里提供的目标语言。
    static let common: [(id: String, name: String)] = [
        ("zh-Hans", "简体中文"), ("zh-Hant", "繁體中文"), ("en", "English"), ("ja", "日本語"),
        ("ko", "한국어"), ("fr", "Français"), ("de", "Deutsch"), ("es", "Español"),
        ("pt", "Português"), ("it", "Italiano"), ("ru", "Русский"), ("ar", "العربية"),
    ]

    /// 用中文显示的语言名，例如 en → 英语。
    static func chinese(_ id: String) -> String {
        Locale(identifier: "zh-Hans").localizedString(forIdentifier: id) ?? id
    }
}
