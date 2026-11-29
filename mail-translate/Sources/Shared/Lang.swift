import Foundation
import NaturalLanguage

enum Lang {
    static func base(_ id: String) -> String {
        String(id.split(separator: "-").first ?? Substring(id)).lowercased()
    }

    struct Scripts {
        var han = 0, kana = 0, hangul = 0, letters = 0
    }

    static func scripts(_ s: String) -> Scripts {
        var r = Scripts()
        for u in s.unicodeScalars where u.properties.isAlphabetic {
            r.letters += 1
            switch u.value {
            case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x20000...0x2A6DF, 0xF900...0xFAFF: r.han += 1
            case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: r.kana += 1
            case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F: r.hangul += 1
            default: break
            }
        }
        return r
    }

    /// NaturalLanguage 的判断结果，转成 BCP-47（zh-Hans / zh-Hant / en …）。
    static func detect(_ text: String, minConfidence: Double = 0) -> String? {
        let rec = NLLanguageRecognizer()
        rec.processString(text)
        guard let lang = rec.dominantLanguage, lang != .undetermined else { return nil }
        if minConfidence > 0 {
            let p = rec.languageHypotheses(withMaximum: 1)[lang] ?? 0
            if p < minConfidence { return nil }
        }
        switch lang {
        case .simplifiedChinese: return "zh-Hans"
        case .traditionalChinese: return "zh-Hant"
        default: return lang.rawValue
        }
    }

    /// 这段文字是不是已经是目标语言（是的话不用翻译）。
    /// `long` 为 true 时用于整封邮件的判断，会更严格地区分简繁体。
    static func isTarget(_ text: String, target: String, long: Bool = false) -> Bool {
        let s = scripts(text)
        guard s.letters > 0 else { return true }
        let letters = Double(s.letters)

        switch base(target) {
        case "zh":
            guard Double(s.han) / letters >= 0.5, s.kana * 8 < s.han else { return false }
            if long, s.letters >= 40, let d = detect(text, minConfidence: 0.7), base(d) == "zh" {
                return d == target || !(target == "zh-Hans" || target == "zh-Hant")
            }
            return true
        case "ja":
            return s.kana > 0 && Double(s.han + s.kana) / letters >= 0.5
        case "ko":
            return Double(s.hangul) / letters >= 0.5
        default:
            if Double(s.han + s.kana + s.hangul) / letters >= 0.3 { return false }
            guard text.count >= 15, let d = detect(text, minConfidence: 0.6) else { return false }
            return base(d) == base(target)
        }
    }
}
