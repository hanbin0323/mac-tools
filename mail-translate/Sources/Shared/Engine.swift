import Foundation
import CryptoKit

/// 同时运行的翻译任务数上限。
actor Gate {
    private var free: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []
    init(_ n: Int) { free = n }
    func enter() async {
        if free > 0 { free -= 1; return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func leave() {
        if waiters.isEmpty { free += 1 } else { waiters.removeFirst().resume() }
    }
}

/// 整条流水线：邮件原文 → 找正文 → 分段 → 翻译（带缓存）→ 写回邮件。
///
/// Mail 调用扩展是同步的，而且同一封邮件会被反复调用很多次，所以：
/// - 翻译在后台任务里跑，同一封邮件只开一个任务；
/// - 调用方最多等 `firstPaintSeconds`，先把已翻完的部分显示出来；
/// - 任务结束后让 Mail 刷新一次，第二次调用直接命中缓存。
final class Engine {
    static let shared = Engine()

    /// 让 Mail 重新加载当前显示的邮件。由扩展设置；命令行工具里为空。
    var reloadHook: (() -> Void)?

    struct Result {
        /// 改写后的邮件。nil 表示用原文。
        var data: Data?
        /// 横幅文字。nil 表示不显示横幅（没翻译；`data` 也是 nil 时表示这封邮件完全不处理）。
        var banner: String?
        var action = "设置"
        /// 交回给扩展的上下文：邮件指纹、缓存键、状态。
        var context: [String: String] = [:]
        var note = ""
    }

    private final class Job {
        var tr: [String: String] = [:]
        var finished = false
        var errors: [String] = []
    }

    private let cond = NSCondition()
    private var jobs: [String: Job] = [:]
    private var mem: [String: [String: String]] = [:]
    private var memOrder: [String] = []
    private var failed: [String: (at: Date, errors: [String])] = [:]
    private var attempts: [String: Int] = [:]
    private var requested = Set<String>()
    private var wantsReload = Set<String>()
    private var reloadTimes: [Date] = []
    private let gate = Gate(2)

    private init() {
        Paths.ensure()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) { Self.pruneCache() }
    }

    // MARK: 入口

    func process(_ data: Data, wait: Double? = nil) -> Result {
        let started = Date()
        let cfg = ConfigStore.load()
        func skip(_ why: String) -> Result {
            Log.write("decode \(data.count)B -> skipped (\(why))")
            return Result(note: why)
        }

        let translating = cfg.mode != "off"
        guard translating || cfg.darkMode != "off" else { return Result(note: "off") }
        guard data.count <= 30_000_000 else { return skip("邮件太大") }

        let bytes = [UInt8](data)
        let root = MIME.parse(bytes)
        // 草稿完全不碰：Mail 会把改写后的正文当成草稿内容存回去，译文和深色样式就会跟着发出去。
        if root.isMailDraft { return skip("草稿") }
        if root.type == "multipart/signed" || root.type == "multipart/encrypted" || root.type.contains("pkcs7") {
            return skip("签名或加密邮件")
        }
        guard let part = MIME.findTextPart(root) else { return skip("没有文字正文") }
        let isHTML = part.type == "text/html"
        let body = MIME.decodeBody(bytes, part)
        guard !body.isEmpty else { return skip("正文为空") }
        let source = MIME.decodeString(body, charset: part.params["charset"], isHTML: isHTML)

        let doc: TranslatableDoc = isHTML
            ? HTMLDoc(html: source, splitLinked: cfg.mode == "replace")
            : PlainDoc(text: source)

        let darken = doc.willDarken(cfg)
        func rewrite(_ translations: [String: String]) -> Data {
            MIME.replacing(part, in: bytes, isRoot: part === root, html: doc.render(translations, cfg: cfg))
        }
        /// 不用翻译的邮件：开了深色模式就只做深色处理（不显示横幅），否则保持原样。
        func untranslated(_ why: String) -> Result {
            guard darken else { return skip(why) }
            Log.write("decode \(data.count)B -> dark only (\(why))")
            return Result(data: rewrite([:]), note: "dark")
        }
        guard translating else { return untranslated("翻译已关闭") }

        var seen = Set<String>()
        var texts = doc.segmentTexts.filter { seen.insert($0).inserted }
        guard !texts.isEmpty else { return untranslated("没有可翻译的文字") }

        let sample = String(texts.joined(separator: "\n").prefix(6000))
        if Lang.isTarget(sample, target: cfg.targetLanguage, long: true) { return untranslated("已是目标语言") }
        texts = texts.filter { !Lang.isTarget($0, target: cfg.targetLanguage) }
        guard !texts.isEmpty else { return untranslated("已是目标语言") }

        var budget = cfg.maxChars
        var truncated = false
        texts = texts.filter { t in
            if budget <= 0 { truncated = true; return false }
            budget -= t.count
            return true
        }

        let fingerprint = Self.hash(data)
        let key = fingerprint + "-" + String(Self.hash(Data(cfg.translationSignature.utf8)).prefix(10))
        var ctx = ["h": fingerprint, "k": key, "s": "done"]

        // 手动模式：先只显示横幅，点了按钮再翻。
        cond.lock()
        let wasRequested = requested.contains(fingerprint)
        cond.unlock()
        if !wasRequested && cfg.trigger == "manual" {
            ctx["s"] = "offer"
            let lang = Lang.detect(sample).map { LangNames.chinese($0) } ?? "外文"
            return Result(data: darken ? rewrite([:]) : nil, banner: "这封邮件是\(lang)", action: "翻译",
                          context: ctx, note: "offer")
        }

        var have = cached(key)
        let missing = texts.filter { have[$0] == nil }
        var pending = false
        var errors: [String] = []

        if !missing.isEmpty {
            cond.lock()
            let recentFailure = failed[key].map { Date().timeIntervalSince($0.at) < 60 } ?? false
            if jobs[key] == nil, recentFailure || (attempts[key] ?? 0) >= 3 {
                errors = failed[key]?.errors ?? ["翻译多次失败，已暂停重试"]
                cond.unlock()
            } else {
                let job = jobs[key] ?? startJob(key: key, texts: missing, cfg: cfg)
                let deadline = Date().addingTimeInterval(wait ?? cfg.firstPaintSeconds)
                while !job.finished {
                    if !cond.wait(until: deadline) { break }
                }
                have.merge(job.tr) { _, new in new }
                if job.finished { errors = job.errors } else { pending = true; wantsReload.insert(key) }
                cond.unlock()
            }
        }

        let done = texts.filter { have[$0] != nil }.count
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        let target = LangNames.chinese(cfg.targetLanguage)

        var result = Result(context: ctx)
        if done > 0 || darken { result.data = rewrite(have) }
        if pending {
            result.banner = "正在翻译为\(target)… \(done)/\(texts.count)"
            result.context["s"] = "pending"
        } else if !errors.isEmpty {
            result.banner = "翻译未完成（\(done)/\(texts.count)）：\(errors[0])"
            result.action = "重试"
            result.context["s"] = "error"
        } else {
            result.banner = "已翻译为\(target)" + (truncated ? "（邮件太长，只翻了前面一部分）" : "")
        }
        result.note = pending ? "partial" : (errors.isEmpty ? "translated" : "error")
        Log.write("decode \(data.count)B -> \(result.note) \(done)/\(texts.count) segments mode=\(cfg.mode) "
            + "dark=\(darken) truncated=\(truncated) \(ms)ms errors=\(errors)")
        return result
    }

    // MARK: 后台任务

    /// 调用前必须已持有 `cond`。
    private func startJob(key: String, texts: [String], cfg: Config) -> Job {
        let job = Job()
        jobs[key] = job
        attempts[key, default: 0] += 1
        Task.detached(priority: .userInitiated) { [self] in
            await gate.enter()
            let errors = await Translator.run(texts: texts, cfg: cfg) { partial in
                self.cond.lock()
                job.tr.merge(partial) { _, new in new }
                self.cond.broadcast()
                self.cond.unlock()
            }
            await gate.leave()
            finish(key: key, job: job, texts: texts, errors: errors, cfg: cfg)
        }
        return job
    }

    private func finish(key: String, job: Job, texts: [String], errors: [String], cfg: Config) {
        cond.lock()
        job.errors = errors
        if errors.isEmpty {
            // 服务没给译文的段落记成空串，免得每次打开都重新请求。
            for t in texts where job.tr[t] == nil { job.tr[t] = "" }
            failed[key] = nil
        } else {
            failed[key] = (Date(), errors)
        }
        job.finished = true
        jobs[key] = nil
        let translated = job.tr
        let reload = wantsReload.remove(key) != nil
        cond.broadcast()
        cond.unlock()

        if !translated.isEmpty {
            var all = cached(key)
            all.merge(translated) { _, new in new }
            store(key, all)
        }
        Log.write("job \(key.prefix(8)) finished: \(translated.count)/\(texts.count) segments, errors=\(errors)")
        if reload && cfg.autoReload { requestReload("translation finished") }
    }

    // MARK: 来自横幅按钮的操作

    /// 手动模式：用户点了“翻译”。
    func request(fingerprint: String) {
        cond.lock()
        requested.insert(fingerprint)
        cond.unlock()
    }

    func retry(key: String) {
        cond.lock()
        failed[key] = nil
        attempts[key] = 0
        cond.unlock()
    }

    /// 丢掉这封邮件的缓存，下次打开重新翻译。
    func forget(key: String) {
        cond.lock()
        mem[key] = nil
        memOrder.removeAll { $0 == key }
        failed[key] = nil
        attempts[key] = 0
        cond.unlock()
        try? FileManager.default.removeItem(at: cacheFile(key))
    }

    func requestReload(_ why: String) {
        cond.lock()
        let now = Date()
        reloadTimes.removeAll { now.timeIntervalSince($0) > 60 }
        // 防止“刷新 → 重新解码 → 再刷新”的死循环。
        if reloadTimes.count >= 12 {
            cond.unlock()
            Log.write("reload suppressed (too many in the last minute): \(why)")
            return
        }
        reloadTimes.append(now)
        cond.unlock()
        Log.write("asking Mail to reload: \(why)")
        reloadHook?()
    }

    // MARK: 缓存

    private func cacheFile(_ key: String) -> URL {
        Paths.cache.appendingPathComponent(key + ".json")
    }

    private func cached(_ key: String) -> [String: String] {
        cond.lock()
        if let m = mem[key] { cond.unlock(); return m }
        cond.unlock()
        guard let data = try? Data(contentsOf: cacheFile(key)),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        remember(key, dict)
        return dict
    }

    private func remember(_ key: String, _ dict: [String: String]) {
        cond.lock()
        mem[key] = dict
        memOrder.removeAll { $0 == key }
        memOrder.append(key)
        while memOrder.count > 60 { mem[memOrder.removeFirst()] = nil }
        cond.unlock()
    }

    private func store(_ key: String, _ dict: [String: String]) {
        remember(key, dict)
        Paths.ensure()
        if let data = try? JSONEncoder().encode(dict) {
            try? data.write(to: cacheFile(key), options: .atomic)
        }
    }

    static func clearCache() {
        try? FileManager.default.removeItem(at: Paths.cache)
        Paths.ensure()
    }

    static func cacheSize() -> (files: Int, bytes: Int) {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: Paths.cache, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        let bytes = items.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        return (items.count, bytes)
    }

    /// 删掉 30 天没用过的缓存。
    private static func pruneCache() {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: Paths.cache, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let cutoff = Date().addingTimeInterval(-30 * 86400)
        for url in items {
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let date, date < cutoff { try? fm.removeItem(at: url) }
        }
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}
