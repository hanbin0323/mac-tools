import Foundation
import Translation

/// 系统自带的翻译（Translation 框架）：在本机完成，不联网。
/// `deliver` 每翻完一批就回调一次（原文 → 译文），返回值是出错信息（空数组表示全部成功）。
enum Translator {
    typealias Deliver = @Sendable ([String: String]) -> Void

    static func run(texts: [String], cfg: Config, deliver: @escaping Deliver) async -> [String] {
        guard !texts.isEmpty else { return [] }

        let target = Locale.Language(identifier: cfg.targetLanguage)
        let sample = String(texts.joined(separator: "\n").prefix(4000))
        let docLang = Lang.detect(sample) ?? "en"

        // 按来源语言分组；短句的语言判断不可靠，跟随整封邮件的主要语言。
        var groups: [String: [String]] = [:]
        for t in texts {
            let lang = (t.count >= 40 ? Lang.detect(t, minConfidence: 0.8) : nil) ?? docLang
            groups[lang, default: []].append(t)
        }

        let availability = LanguageAvailability()
        var usable: [String: Bool] = [:]
        var errors: [String] = []

        func check(_ lang: String) async -> Bool {
            if let known = usable[lang] { return known }
            let status = await availability.status(from: Locale.Language(identifier: lang), to: target)
            usable[lang] = status == .installed
            if status != .installed && lang == docLang {
                let pair = "\(LangNames.chinese(lang)) → \(LangNames.chinese(cfg.targetLanguage))"
                errors.append(status == .supported
                    ? "还没下载「\(pair)」语言包，请打开“邮件翻译”App 下载"
                    : "系统翻译不支持「\(pair)」")
            }
            return status == .installed
        }

        // 语言包没装的小语种段落，并到主要语言里一起试。
        var merged: [String: [String]] = [:]
        for (lang, items) in groups {
            let ok = await check(lang)
            merged[ok ? lang : docLang, default: []].append(contentsOf: items)
        }

        for (lang, items) in merged.sorted(by: { $0.value.count > $1.value.count }) {
            guard await check(lang) else { continue }
            let session = TranslationSession(installedSource: Locale.Language(identifier: lang), target: target)
            var start = 0
            while start < items.count {
                if Task.isCancelled { return errors }
                let batch = Array(items[start..<min(start + 40, items.count)])
                start += 40
                do {
                    let requests = batch.enumerated().map {
                        TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset))
                    }
                    let responses = try await session.translations(from: requests)
                    var out: [String: String] = [:]
                    for r in responses {
                        if let id = r.clientIdentifier, let n = Int(id), n < batch.count {
                            out[batch[n]] = r.targetText
                        }
                    }
                    deliver(out)
                } catch {
                    errors.append("系统翻译出错：\(error.localizedDescription)")
                    break
                }
            }
        }
        return errors
    }
}
