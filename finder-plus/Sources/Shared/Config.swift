import Foundation

/// 主程序和访达扩展共用的文件夹：~/Library/Application Support/FinderPlus/
enum Paths {
    static let appBundleID = "com.hanbin.FinderPlus"
    static let extBundleID = "com.hanbin.FinderPlus.Ext"

    static let root: URL = {
        if let o = ProcessInfo.processInfo.environment["FP_HOME"], !o.isEmpty {
            return URL(fileURLWithPath: o, isDirectory: true)
        }
        // 扩展在沙盒里，NSHomeDirectory() 是容器路径，这里要真实的用户主目录。
        var home = NSHomeDirectory()
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { home = String(cString: dir) }
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library/Application Support/FinderPlus", isDirectory: true)
    }()

    static var realHome: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
        return NSHomeDirectory()
    }

    static var config: URL { root.appendingPathComponent("config.json") }
    static var cut: URL { root.appendingPathComponent("cut.json") }
    static var log: URL { root.appendingPathComponent("fp.log") }
    /// 这个文件夹里的每个文件都会出现在“新建文件”菜单里。
    static var templates: URL { root.appendingPathComponent("Templates", isDirectory: true) }

    static func ensure() {
        let fm = FileManager.default
        try? fm.createDirectory(at: templates, withIntermediateDirectories: true)
        // 第一次用时放两个空模板。
        if ((try? fm.contentsOfDirectory(atPath: templates.path)) ?? []).filter({ !$0.hasPrefix(".") }).isEmpty {
            for name in ["文本文件.txt", "Markdown.md"] {
                fm.createFile(atPath: templates.appendingPathComponent(name).path, contents: Data())
            }
        }
    }
}

struct Config: Codable, Equatable {
    var showNewFile = true
    var showTerminal = true
    var showOpenWith = true
    var showCopyPath = true
    var showCutPaste = true
    var showImageTools = true
    var showSooty = true

    /// “在这里打开终端”用哪个 app（.app 的完整路径）。
    var terminal = "/Applications/Ghostty.app"
    /// “用…打开”子菜单里的 app（.app 的完整路径）。
    var editors = ["/Applications/Sublime Text.app", "/Applications/Xcode.app"]

    init() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: terminal) { terminal = "/System/Applications/Utilities/Terminal.app" }
        editors = editors.filter { fm.fileExists(atPath: $0) }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        func v<T: Decodable>(_ k: CodingKeys, _ def: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? def
        }
        showNewFile = v(.showNewFile, d.showNewFile)
        showTerminal = v(.showTerminal, d.showTerminal)
        showOpenWith = v(.showOpenWith, d.showOpenWith)
        showCopyPath = v(.showCopyPath, d.showCopyPath)
        showCutPaste = v(.showCutPaste, d.showCutPaste)
        showImageTools = v(.showImageTools, d.showImageTools)
        showSooty = v(.showSooty, d.showSooty)
        terminal = v(.terminal, d.terminal)
        editors = v(.editors, d.editors)
    }
}

enum ConfigStore {
    private static let lock = NSLock()
    private static var cached: Config?
    private static var stamp: Date?

    static func load() -> Config {
        lock.lock(); defer { lock.unlock() }
        let now = (try? FileManager.default.attributesOfItem(atPath: Paths.config.path))?[.modificationDate] as? Date
        if let c = cached, now == stamp { return c }
        var cfg = Config()
        if let data = try? Data(contentsOf: Paths.config), let d = try? JSONDecoder().decode(Config.self, from: data) {
            cfg = d
        }
        cached = cfg
        stamp = now
        return cfg
    }

    @discardableResult
    static func save(_ cfg: Config) -> Bool {
        lock.lock(); defer { lock.unlock() }
        Paths.ensure()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(cfg), (try? data.write(to: Paths.config, options: .atomic)) != nil else { return false }
        cached = nil
        stamp = nil
        return true
    }
}

enum Log {
    private static let queue = DispatchQueue(label: "fp.log")

    static func write(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        queue.async {
            let url = Paths.log
            let fm = FileManager.default
            try? fm.createDirectory(at: Paths.root, withIntermediateDirectories: true)
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 500_000 {
                try? fm.removeItem(at: url)
            }
            if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
            if let h = try? FileHandle(forWritingTo: url) {
                defer { try? h.close() }
                _ = try? h.seekToEnd()
                try? h.write(contentsOf: Data(line.utf8))
            }
        }
    }

    static func flush() { queue.sync {} }
}
