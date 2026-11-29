import Foundation

/// 右键菜单背后的文件操作。不依赖访达，命令行测试工具也用这一份。
enum Actions {
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    // MARK: 新建文件

    /// “新建文件”菜单里的模板，按文件名排序。
    static func templates() -> [URL] {
        Paths.ensure()
        let items = (try? FileManager.default.contentsOfDirectory(
            at: Paths.templates, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return items.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// 文件夹里没被占用的名字：未命名.txt → 未命名 2.txt → 未命名 3.txt …
    static func freeURL(in folder: URL, name: String) -> URL {
        let fm = FileManager.default
        let first = folder.appendingPathComponent(name)
        if !fm.fileExists(atPath: first.path) { return first }
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var n = 2
        while true {
            let candidate = folder.appendingPathComponent(ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)")
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }

    /// 用模板在 `folder` 里新建一个“未命名”文件，返回新文件的位置。
    @discardableResult
    static func newFile(from template: URL, in folder: URL) throws -> URL {
        let ext = template.pathExtension
        let dest = freeURL(in: folder, name: ext.isEmpty ? "未命名" : "未命名.\(ext)")
        do {
            try FileManager.default.copyItem(at: template, to: dest)
            // 新文件的修改时间用现在，而不是模板的。
            try? FileManager.default.setAttributes([.creationDate: Date(), .modificationDate: Date()], ofItemAtPath: dest.path)
            return dest
        } catch {
            throw Failure(description: "新建文件失败：\(error.localizedDescription)")
        }
    }

    // MARK: 拷贝路径

    enum PathStyle: Int {
        case full = 1       // /Users/me/Documents/a.txt
        case tilde = 2      // ~/Documents/a.txt
        case name = 3       // a.txt
        case shell = 4      // 带转义，可以直接贴进终端
    }

    static func pathText(_ urls: [URL], style: PathStyle) -> String {
        let home = Paths.realHome
        return urls.map { url -> String in
            let path = url.path
            switch style {
            case .full: return path
            case .name: return url.lastPathComponent
            case .tilde:
                if path == home { return "~" }
                return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
            case .shell:
                return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
            }
        }.joined(separator: style == .shell ? " " : "\n")
    }

    // MARK: 剪切 / 粘贴

    static func setCut(_ urls: [URL]) {
        try? FileManager.default.createDirectory(at: Paths.root, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(urls.map(\.path)) {
            try? data.write(to: Paths.cut, options: .atomic)
        }
    }

    /// 已剪切、而且现在还存在的文件。
    static func cutItems() -> [URL] {
        guard let data = try? Data(contentsOf: Paths.cut),
              let paths = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    static func clearCut() {
        try? FileManager.default.removeItem(at: Paths.cut)
    }

    /// 把已剪切的文件移到 `folder`。重名时自动改名，不覆盖。返回移动后的位置。
    @discardableResult
    static func paste(into folder: URL) throws -> [URL] {
        let fm = FileManager.default
        var moved: [URL] = []
        var problems: [String] = []
        for src in cutItems() {
            let srcFolder = src.deletingLastPathComponent().standardizedFileURL
            if srcFolder == folder.standardizedFileURL { moved.append(src); continue }     // 已经在这里了
            // 不能把文件夹移进它自己里面。
            if folder.standardizedFileURL.path.hasPrefix(src.standardizedFileURL.path + "/")
                || folder.standardizedFileURL == src.standardizedFileURL {
                problems.append("“\(src.lastPathComponent)”不能移进它自己里面")
                continue
            }
            let dest = freeURL(in: folder, name: src.lastPathComponent)
            do {
                try fm.moveItem(at: src, to: dest)
                moved.append(dest)
            } catch {
                problems.append("“\(src.lastPathComponent)”：\(error.localizedDescription)")
            }
        }
        clearCut()
        if !problems.isEmpty { throw Failure(description: "有文件没移过去：" + problems.joined(separator: "；")) }
        return moved
    }
}
