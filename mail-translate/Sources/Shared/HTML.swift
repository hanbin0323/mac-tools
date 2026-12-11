import Foundation

/// 可翻译文档：给出要翻译的段落，拿到译文后渲染成 HTML。
protocol TranslatableDoc {
    var segmentTexts: [String] { get }
    /// `tr`：原文 → 译文。没有译文的段落保持原样。
    func render(_ tr: [String: String], cfg: Config) -> String
    /// 即使没有译文，按当前设置也要改写这封邮件（做深色处理）。
    func willDarken(_ cfg: Config) -> Bool
}

// MARK: - 样式

enum Style {
    static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count + 8)
        for ch in s {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            default: out.append(ch)
            }
        }
        return out
    }

    /// 译文里的换行转成 <br>；翻译服务有时会把一个换行变成两个，这里顺手压掉空行。
    static func escapeWithBreaks(_ s: String) -> String {
        escape(TextUtil.tidy(s)).replacingOccurrences(of: "\n", with: "<br>")
    }

    static func safeColor(_ c: String) -> String {
        let t = c.trimmingCharacters(in: .whitespaces)
        if t.range(of: #"^#[0-9a-fA-F]{6}$"#, options: .regularExpression) != nil { return t }
        return "#34A77A"
    }

    /// 插在原文段落后面的译文块。用 span + display:block，放进 <p>、<td>、<li> 里都合法。
    static func translationBlock(_ text: String, cfg: Config) -> String {
        let color = safeColor(cfg.accentColor)
        var css = "display:block;margin:6px 0 8px 0;line-height:1.62;font-weight:normal;font-style:normal;letter-spacing:normal;text-transform:none;"
        switch cfg.style {
        case "plain": break
        case "highlight": css += "padding:5px 10px;background:\(color)20;border-radius:6px;"
        default: css += "padding:1px 0 1px 10px;border-left:3px solid \(color);border-radius:1.5px;"
        }
        if cfg.fontScale != 100 { css += "font-size:\(max(50, min(200, cfg.fontScale)))%;" }
        if cfg.opacity < 100 { css += "opacity:\(Double(max(20, cfg.opacity)) / 100);" }
        return "<span class=\"mt-tr\" style=\"\(css)\">\(escapeWithBreaks(text))</span>"
    }

    /// 译文和原文实质相同（品牌名、数字等）就不显示。
    static func worthShowing(_ translation: String, original: String) -> Bool {
        let a = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.isEmpty { return false }
        return a.caseInsensitiveCompare(original.trimmingCharacters(in: .whitespacesAndNewlines)) != .orderedSame
    }
}

// MARK: - HTML 分词

struct HTok {
    enum Kind { case text, open, close, other }
    var kind: Kind
    var name: String    // 标签名，小写
    var raw: String
}

enum HTMLTokenizer {
    private static let rawTextElements: Set<String> = ["script", "style", "textarea", "title", "xmp"]

    static func tokenize(_ html: String) -> [HTok] {
        let b = Array(html.utf8)
        let n = b.count
        var toks: [HTok] = []
        var i = 0
        var textStart = 0

        func str(_ a: Int, _ z: Int) -> String { String(decoding: b[a..<z], as: UTF8.self) }
        func flushText(_ upTo: Int) {
            if upTo > textStart { toks.append(HTok(kind: .text, name: "", raw: str(textStart, upTo))) }
        }
        func isAlpha(_ c: UInt8) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) }
        func find(_ byte: UInt8, from: Int) -> Int? {
            var k = from
            while k < n { if b[k] == byte { return k }; k += 1 }
            return nil
        }

        while i < n {
            guard b[i] == 60, i + 1 < n else { i += 1; continue }
            let c = b[i + 1]

            if c == 33 || c == 63 {     // <!-- -->、<!DOCTYPE>、<?xml ?>
                var end = n
                if c == 33, i + 3 < n, b[i + 2] == 45, b[i + 3] == 45 {
                    var k = i + 4
                    while k + 2 < n {
                        if b[k] == 45 && b[k + 1] == 45 && b[k + 2] == 62 { end = k + 3; break }
                        k += 1
                    }
                } else if let gt = find(62, from: i + 2) {
                    end = gt + 1
                }
                flushText(i)
                toks.append(HTok(kind: .other, name: "", raw: str(i, end)))
                i = end
                textStart = i
                continue
            }

            let closing = c == 47
            guard isAlpha(c) || (closing && i + 2 < n && isAlpha(b[i + 2])) else { i += 1; continue }

            // 找标签结尾，属性引号里的 > 不算。
            var j = i + 1
            var quote: UInt8 = 0
            while j < n {
                let ch = b[j]
                if quote != 0 { if ch == quote { quote = 0 } }
                else if ch == 34 || ch == 39 { quote = ch }
                else if ch == 62 { break }
                j += 1
            }
            if j >= n {     // 引号没闭合：退回到最近的 >
                j = find(62, from: i + 1) ?? (n - 1)
            }
            let end = min(j + 1, n)

            var k = closing ? i + 2 : i + 1
            let nameStart = k
            while k < end, isAlpha(b[k]) || (b[k] >= 48 && b[k] <= 57) || b[k] == 45 || b[k] == 58 { k += 1 }
            let name = str(nameStart, k).lowercased()

            flushText(i)
            toks.append(HTok(kind: closing ? .close : .open, name: name, raw: str(i, end)))
            i = end
            textStart = i

            if !closing && rawTextElements.contains(name) {
                // 内容原样跳过，直到对应的结束标签。
                let pat = Array(("</" + name).utf8)
                var m = i
                var found = n
                while m + pat.count <= n {
                    if b[m] == 60 && b[m + 1] == 47 {
                        var ok = true
                        for x in 2..<pat.count where (b[m + x] | 0x20) != pat[x] { ok = false; break }
                        if ok { found = m; break }
                    }
                    m += 1
                }
                if found > i { toks.append(HTok(kind: .other, name: "", raw: str(i, found))) }
                i = found
                textStart = i
            }
        }
        flushText(n)
        return toks
    }
}

// MARK: - HTML 实体

enum Entities {
    static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "copy": "©", "reg": "®", "trade": "™", "mdash": "—", "ndash": "–", "hellip": "…",
        "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "sbquo": "‚", "bdquo": "„",
        "bull": "•", "middot": "·", "laquo": "«", "raquo": "»", "lsaquo": "‹", "rsaquo": "›",
        "euro": "€", "pound": "£", "yen": "¥", "cent": "¢", "deg": "°", "times": "×",
        "divide": "÷", "plusmn": "±", "frac12": "½", "para": "¶", "sect": "§",
        "rarr": "→", "larr": "←", "uarr": "↑", "darr": "↓", "check": "✓", "star": "☆",
        "zwnj": "", "zwj": "", "shy": "", "lrm": "", "rlm": "",
        "ensp": " ", "emsp": " ", "thinsp": " ", "hairsp": " ",
        "eacute": "é", "egrave": "è", "agrave": "à", "aacute": "á", "uuml": "ü", "ouml": "ö",
        "auml": "ä", "szlig": "ß", "ccedil": "ç", "ntilde": "ñ", "iacute": "í", "oacute": "ó",
        "uacute": "ú", "ecirc": "ê", "ocirc": "ô", "acirc": "â", "icirc": "î", "ucirc": "û",
    ]

    static func decode(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        out.reserveCapacity(s.count)
        var rest = Substring(s)
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            if let semi = after.prefix(12).firstIndex(of: ";") {
                let name = after[..<semi]
                var rep: String? = nil
                if name.hasPrefix("#x") || name.hasPrefix("#X") {
                    if let v = UInt32(name.dropFirst(2), radix: 16), let u = Unicode.Scalar(v) { rep = String(Character(u)) }
                } else if name.hasPrefix("#") {
                    if let v = UInt32(name.dropFirst()), let u = Unicode.Scalar(v) { rep = String(Character(u)) }
                } else {
                    rep = named[String(name)]
                }
                if let rep {
                    out += rep
                    rest = after[after.index(after: semi)...]
                    continue
                }
            }
            out += "&"
            rest = after
        }
        out += rest
        return out
    }
}

// MARK: - 文本整理

enum TextUtil {
    private static let invisible: Set<Unicode.Scalar> = [
        "\u{200B}", "\u{200C}", "\u{200D}", "\u{2060}", "\u{FEFF}", "\u{00AD}", "\u{034F}",
        "\u{200E}", "\u{200F}", "\u{061C}", "\u{180E}",
    ]

    /// 把连续空白（含换行）压成一个空格，去掉零宽字符。
    static func collapse(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        var pendingSpace = false
        for u in s.unicodeScalars {
            if invisible.contains(u) { continue }
            if u == " " || u == "\t" || u == "\n" || u == "\r" || u == "\u{0C}" || u == "\u{A0}" || u == "\u{2007}" {
                pendingSpace = true
                continue
            }
            if pendingSpace { out.append(" "); pendingSpace = false }
            out.append(u)
        }
        if pendingSpace { out.append(" ") }
        return String(out)
    }

    /// 合并后的段落文本：硬换行两侧不留空格，首尾去空白。
    static func tidy(_ s: String) -> String {
        let lines = s.split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    static func letterCount(_ s: String) -> Int {
        var n = 0
        for u in s.unicodeScalars where u.properties.isAlphabetic { n += 1 }
        return n
    }

    /// 值得送去翻译：至少有两个字母，并且不是单独的网址或邮箱。
    static func translatable(_ s: String) -> Bool {
        guard letterCount(s) >= 2 else { return false }
        if !s.contains(" ") && !s.contains("\n") {
            if s.contains("://") || s.hasPrefix("www.") { return false }
            if s.contains("@") && s.contains(".") { return false }
        }
        return true
    }

    static func isBlank(_ s: String) -> Bool {
        collapse(Entities.decode(s)).trimmingCharacters(in: .whitespaces).isEmpty
    }
}

// MARK: - HTML 文档

final class HTMLDoc: TranslatableDoc {
    struct Segment {
        var text: String
        var textToks: [Int]     // 有内容的文本节点
        var brToks: [Int]       // 段内的 <br>
        var lastTok: Int        // 译文插在这个节点后面
    }

    private let toks: [HTok]
    private(set) var segments: [Segment] = []
    /// 邮件自己已经适配了深色外观（带 prefers-color-scheme 规则或 color-scheme 声明）。
    private(set) var supportsDark = false

    private static let inline: Set<String> = [
        "a", "abbr", "acronym", "b", "bdi", "bdo", "big", "cite", "code", "del", "dfn", "em", "font",
        "i", "img", "ins", "kbd", "label", "mark", "nobr", "q", "s", "samp", "small", "span",
        "strike", "strong", "sub", "sup", "time", "tt", "u", "var", "wbr",
    ]
    private static let void: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param",
        "source", "track", "wbr",
    ]
    /// 这些元素里的内容不翻译。
    private static let skipped: Set<String> = [
        "head", "script", "style", "title", "textarea", "select", "option", "pre", "svg",
        "math", "object", "noscript", "template", "xmp",
    ]
    private static let hiddenPattern = try! NSRegularExpression(
        pattern: #"display\s*:\s*none|visibility\s*:\s*hidden|mso-hide\s*:\s*all|max-height\s*:\s*0(px)?\s*(;|"|'|$)|opacity\s*:\s*0\s*(;|"|'|$)"#,
        options: [.caseInsensitive])

    private static func isHidden(_ raw: String) -> Bool {
        guard raw.range(of: "style", options: .caseInsensitive) != nil else { return false }
        return hiddenPattern.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)) != nil
    }

    /// `splitLinked`：仅译文模式下，带链接的段落按文本节点分别翻译，这样链接不会丢。
    init(html: String, splitLinked: Bool) {
        toks = HTMLTokenizer.tokenize(html)

        var inStyle = false
        for t in toks {
            if inStyle, t.kind == .other, t.raw.range(of: "prefers-color-scheme", options: .caseInsensitive) != nil {
                supportsDark = true
            }
            if t.kind == .open, t.name == "meta" {
                let l = t.raw.lowercased()
                if l.contains("color-scheme") && l.contains("dark") { supportsDark = true }
            }
            inStyle = t.kind == .open && t.name == "style"
        }

        var run: [Int] = []
        var stack: [(name: String, skip: Bool)] = []
        var skipDepth = 0

        func nextSignificant(after idx: Int) -> Int? {
            var k = idx + 1
            while k < toks.count {
                let t = toks[k]
                if t.kind == .other || (t.kind == .text && TextUtil.isBlank(t.raw)) { k += 1; continue }
                return k
            }
            return nil
        }
        func prevSignificant(before idx: Int) -> Int? {
            var k = idx - 1
            while k >= 0 {
                let t = toks[k]
                if t.kind == .other || (t.kind == .text && TextUtil.isBlank(t.raw)) { k -= 1; continue }
                return k
            }
            return nil
        }
        func isBR(_ idx: Int?) -> Bool {
            guard let idx else { return false }
            return toks[idx].kind == .open && toks[idx].name == "br"
        }

        func flush() {
            defer { run.removeAll(keepingCapacity: true) }
            guard !run.isEmpty else { return }
            var pieces = ""
            var textToks: [Int] = []
            var brToks: [Int] = []
            var hasLink = false
            var last = -1
            for idx in run {
                let t = toks[idx]
                switch t.kind {
                case .text:
                    let s = TextUtil.collapse(Entities.decode(t.raw))
                    pieces += s
                    if !s.trimmingCharacters(in: .whitespaces).isEmpty {
                        textToks.append(idx)
                        last = idx
                    }
                case .open:
                    if t.name == "br" { pieces += "\n"; brToks.append(idx) }
                    else {
                        if t.name == "a" { hasLink = true }
                        if t.name == "img" { last = idx }
                    }
                case .close:
                    if last >= 0 { last = idx }
                case .other:
                    break
                }
            }
            guard !textToks.isEmpty else { return }

            if splitLinked && hasLink && textToks.count > 1 {
                for idx in textToks {
                    let s = TextUtil.tidy(TextUtil.collapse(Entities.decode(toks[idx].raw)))
                    if TextUtil.translatable(s) {
                        segments.append(Segment(text: s, textToks: [idx], brToks: [], lastTok: idx))
                    }
                }
                return
            }
            let text = TextUtil.tidy(pieces)
            guard TextUtil.translatable(text) else { return }
            segments.append(Segment(text: text, textToks: textToks, brToks: brToks, lastTok: last))
        }

        func pop(_ name: String) {
            guard let at = stack.lastIndex(where: { $0.name == name }) else { return }
            for e in stack[at...] where e.skip { skipDepth -= 1 }
            stack.removeSubrange(at...)
        }

        for (idx, t) in toks.enumerated() {
            switch t.kind {
            case .other:
                continue
            case .text:
                if skipDepth == 0 { run.append(idx) }
            case .open:
                if t.name == "br" {
                    guard skipDepth == 0 else { continue }
                    // 连续两个 <br> 当作分段，单个 <br> 当作段内换行。
                    if isBR(nextSignificant(after: idx)) || isBR(prevSignificant(before: idx)) { flush() }
                    else { run.append(idx) }
                    continue
                }
                let isInline = Self.inline.contains(t.name)
                let hide = Self.skipped.contains(t.name) || Self.isHidden(t.raw)
                if !isInline || hide { flush() }
                else if skipDepth == 0 { run.append(idx) }
                if !Self.void.contains(t.name) {
                    stack.append((t.name, hide))
                    if hide { skipDepth += 1 }
                }
            case .close:
                if Self.inline.contains(t.name) {
                    if skipDepth == 0 { run.append(idx) }
                } else {
                    flush()
                }
                pop(t.name)
            }
        }
        flush()
    }

    var segmentTexts: [String] { segments.map(\.text) }

    func render(_ tr: [String: String], cfg: Config) -> String {
        var insertAfter: [Int: String] = [:]
        var replace: [Int: String] = [:]

        for seg in segments {
            guard let t = tr[seg.text], Style.worthShowing(t, original: seg.text) else { continue }
            if cfg.mode == "replace" {
                // 译文放进第一个文本节点，保留它两端原有的空白；其余文本节点清空。
                for (n, idx) in seg.textToks.enumerated() {
                    let raw = toks[idx].raw
                    let lead = raw.first.map { $0.isWhitespace } ?? false
                    let trail = raw.last.map { $0.isWhitespace } ?? false
                    if n == 0 {
                        replace[idx] = (lead ? " " : "") + Style.escapeWithBreaks(t) + (trail ? " " : "")
                    } else {
                        replace[idx] = (lead || trail) ? " " : ""
                    }
                }
                for idx in seg.brToks { replace[idx] = "" }
            } else {
                insertAfter[seg.lastTok] = Style.translationBlock(t, cfg: cfg)
            }
        }

        let dark = DarkContext(cfg: cfg, emailSupportsDark: supportsDark)
        // 深色样式块的位置：<head> 后面；没有就 <html> 后面；再没有就 <!DOCTYPE> 后面；都没有才放最前面。
        // （不能放在 <!DOCTYPE> 前面，那样页面会掉进怪异模式。）
        let anchor = toks.firstIndex { $0.kind == .open && $0.name == "head" }
            ?? toks.firstIndex { $0.kind == .open && $0.name == "html" }
            ?? toks.firstIndex { $0.kind == .other && $0.raw.lowercased().hasPrefix("<!doctype") }

        var parts: [String] = []
        parts.reserveCapacity(toks.count + insertAfter.count + 2)
        var slot: Int? = nil
        if dark != nil && anchor == nil { parts.append(""); slot = 0 }

        var inStyle = false
        for (idx, t) in toks.enumerated() {
            var piece: String
            if let r = replace[idx] {
                piece = r
            } else if t.kind == .open {
                piece = t.name == "meta" ? Self.fixCharset(t.raw) : t.raw
                if let dark { piece = dark.rewriteTag(piece, name: t.name) }
            } else if t.kind == .other, inStyle, let dark {
                piece = dark.rewriteStylesheet(t.raw)
            } else {
                piece = t.raw
            }
            parts.append(piece)
            if let extra = insertAfter[idx] { parts.append(extra) }
            if dark != nil && idx == anchor { parts.append(""); slot = parts.count - 1 }
            inStyle = t.kind == .open && t.name == "style"
        }
        // 变量要等整封邮件扫完才齐，所以样式块最后才填进去。
        if let dark, let slot { parts[slot] = dark.headBlock() }
        return parts.joined()
    }

    func willDarken(_ cfg: Config) -> Bool {
        DarkContext(cfg: cfg, emailSupportsDark: supportsDark) != nil
    }

    /// 输出统一是 UTF-8，<meta> 里声明的其他字符集要改掉。
    private static func fixCharset(_ raw: String) -> String {
        raw.replacingOccurrences(
            of: #"(charset\s*=\s*["']?)[\w\-]+"#, with: "$1utf-8",
            options: [.regularExpression, .caseInsensitive])
    }
}

// MARK: - 纯文本文档

final class PlainDoc: TranslatableDoc {
    private struct Para {
        var raw: String         // 原样显示
        var text: String?       // 送去翻译的文本
    }
    private var paras: [Para] = []

    init(text: String) {
        var cur: [String] = []
        func flush() {
            guard !cur.isEmpty else { return }
            let raw = cur.joined(separator: "\n")
            // 去掉引用前缀 "> " 再翻译。
            let stripped = cur.map { line -> String in
                var s = Substring(line)
                while s.hasPrefix(">") { s = s.dropFirst(); if s.hasPrefix(" ") { s = s.dropFirst() } }
                return TextUtil.collapse(String(s)).trimmingCharacters(in: .whitespaces)
            }.filter { !$0.isEmpty }
            // 每行都差不多长，多半是硬折行的段落，合成一段。
            let wrapped = stripped.count >= 2 && stripped.dropLast().allSatisfy { $0.count >= 50 && $0.count <= 90 }
            let joined = stripped.joined(separator: wrapped ? " " : "\n")
            paras.append(Para(raw: raw, text: TextUtil.translatable(joined) ? joined : nil))
            cur.removeAll()
        }
        for line in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { flush() } else { cur.append(line) }
        }
        flush()
    }

    var segmentTexts: [String] { paras.compactMap(\.text) }

    func render(_ tr: [String: String], cfg: Config) -> String {
        var body = ""
        for p in paras {
            var shown = Style.escape(p.raw)
            var extra = ""
            if let text = p.text, let t = tr[text], Style.worthShowing(t, original: text) {
                if cfg.mode == "replace" { shown = Style.escape(t) }
                else { extra = Style.translationBlock(t, cfg: cfg) }
            }
            body += "<div style=\"white-space:pre-wrap;margin:0 0 1em 0\">\(shown)\(extra)</div>\n"
        }
        let dark = DarkContext(cfg: cfg, emailSupportsDark: false)?.headBlock() ?? ""
        return """
        <html><head><meta charset="utf-8">\(dark)</head>\
        <body style="font-family:-apple-system,'PingFang SC','Helvetica Neue',sans-serif;font-size:14.5px;line-height:1.65;max-width:700px;padding:4px 2px">
        \(body)</body></html>
        """
    }

    /// 没有译文的纯文本邮件不改写，Mail 自己会按系统外观显示。
    func willDarken(_ cfg: Config) -> Bool { false }
}
