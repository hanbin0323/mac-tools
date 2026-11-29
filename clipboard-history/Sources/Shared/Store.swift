import Foundation
import CryptoKit

/// 从剪贴板读到的一份内容。
enum ClipContent: Equatable {
    case text(String)
    case image(png: Data, width: Int, height: Int)
    case files([String])

    var hash: String {
        var h = SHA256()
        switch self {
        case .text(let s): h.update(data: Data("T".utf8)); h.update(data: Data(s.utf8))
        case .image(let png, _, _): h.update(data: Data("I".utf8)); h.update(data: png)
        case .files(let paths): h.update(data: Data("F".utf8)); h.update(data: Data(paths.joined(separator: "\n").utf8))
        }
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// 剪贴板历史：内存里一份，每次改动都写回磁盘（history.json + images/）。
final class HistoryStore {
    let dir: URL
    /// 按时间排，最近的在最前。
    private(set) var items: [ClipItem] = []
    var maxItems: Int { didSet { if maxItems != oldValue { trim(); save(); onChange?() } } }
    var onChange: (() -> Void)?

    var file: URL { dir.appendingPathComponent("history.json") }
    var imagesDir: URL { dir.appendingPathComponent("images", isDirectory: true) }

    init(dir: URL, maxItems: Int) {
        self.dir = dir
        self.maxItems = max(1, maxItems)
        Paths.ensure(dir)
        Paths.ensure(imagesDir)
        load()
    }

    // MARK: 读写磁盘

    private func load() {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        if let data = try? Data(contentsOf: file), let list = try? dec.decode([ClipItem].self, from: data) {
            // 图片文件丢了的条目直接丢掉
            items = list.filter { $0.kind != .image || imageURL(for: $0).map { FileManager.default.fileExists(atPath: $0.path) } == true }
            items.sort { $0.date > $1.date }
        }
        // 清掉没有条目引用的图片
        let used = Set(items.compactMap(\.imageFile))
        for name in (try? FileManager.default.contentsOfDirectory(atPath: imagesDir.path)) ?? [] where !used.contains(name) {
            try? FileManager.default.removeItem(at: imagesDir.appendingPathComponent(name))
        }
    }

    func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        if let data = try? enc.encode(items) { Paths.writePrivate(data, to: file) }
    }

    func imageURL(for item: ClipItem) -> URL? {
        item.imageFile.map { imagesDir.appendingPathComponent($0) }
    }

    // MARK: 增删改

    /// 记一条。内容和已有的某条相同时不新增，只把那条挪到最上面。
    @discardableResult
    func add(_ content: ClipContent, app: String? = nil, appName: String? = nil, now: Date = Date()) -> ClipItem {
        let hash = content.hash
        if let i = items.firstIndex(where: { $0.hash == hash }) {
            var it = items.remove(at: i)
            it.date = now
            if let app { it.app = app; it.appName = appName }
            items.insert(it, at: 0)
            save(); onChange?()
            return it
        }
        var it = ClipItem(id: UUID().uuidString, kind: .text, hash: hash, app: app, appName: appName, date: now)
        switch content {
        case .text(let s):
            it.kind = .text; it.text = s
        case .files(let paths):
            it.kind = .files; it.files = paths
        case .image(let png, let w, let h):
            it.kind = .image; it.width = w; it.height = h
            it.imageFile = it.id + ".png"
            Paths.writePrivate(png, to: imagesDir.appendingPathComponent(it.imageFile!))
        }
        items.insert(it, at: 0)
        trim()
        save(); onChange?()
        return it
    }

    /// 超出上限时删掉最旧的。固定的条目不算在上限里，也不会被挤掉。
    private func trim() {
        var kept = 0
        var out: [ClipItem] = []
        for it in items {
            if it.pinned { out.append(it); continue }
            if kept < maxItems { out.append(it); kept += 1 } else { removeImage(of: it) }
        }
        items = out
    }

    private func removeImage(of item: ClipItem) {
        if let u = imageURL(for: item) { try? FileManager.default.removeItem(at: u) }
    }

    func delete(_ id: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        removeImage(of: items.remove(at: i))
        save(); onChange?()
    }

    func togglePin(_ id: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].pinned.toggle()
        trim()
        save(); onChange?()
    }

    /// 把一条挪到最上面（刚被用过）。
    func touch(_ id: String, now: Date = Date()) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var it = items.remove(at: i)
        it.date = now
        items.insert(it, at: 0)
        save(); onChange?()
    }

    /// 清空。默认保留固定的条目。
    func clear(includePinned: Bool = false) {
        for it in items where includePinned || !it.pinned { removeImage(of: it) }
        items = includePinned ? [] : items.filter(\.pinned)
        save(); onChange?()
    }

    // MARK: 查询

    /// 面板里的显示顺序：固定的在最上，其余按时间从新到旧。
    func ordered() -> [ClipItem] {
        items.filter(\.pinned) + items.filter { !$0.pinned }
    }

    /// 搜索：不分大小写、全半角；空格隔开的每个词都要出现。
    func search(_ query: String) -> [ClipItem] {
        let terms = Self.fold(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !terms.isEmpty else { return ordered() }
        return ordered().filter { it in
            let hay = Self.fold(it.searchText)
            return terms.allSatisfy { hay.contains($0) }
        }
    }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}
