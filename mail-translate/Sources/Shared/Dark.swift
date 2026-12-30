import Foundation

/// 深色模式：把邮件里写死的颜色换成适合深色背景的颜色。
///
/// Mail 的邮件页面不运行脚本，所以不能像浏览器插件那样在页面里动态分析，
/// 只能在改写邮件时静态处理：
/// - 样式里每个颜色 `#333` 改写成 `var(--mt-N, #333)`，再在页首的样式块里给 `--mt-N` 定义深色值。
///   浅色外观下变量没有定义，用的还是原来的颜色；层叠顺序和优先级完全不变。
/// - `bgcolor`、`<font color>` 这类老式属性不能用变量，给元素加一个 data 属性，
///   用零优先级的 `:where()` 规则覆盖。
/// - “跟随系统”时这些规则都包在 `@media (prefers-color-scheme: dark)` 里，
///   系统切换外观时 Mail 自己就会切换，不需要重新处理邮件。

// MARK: - 颜色

struct RGBA: Equatable {
    var r, g, b, a: Double      // 0...1

    init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    init(hex: UInt32, a: Double = 1) {
        self.init(r: Double((hex >> 16) & 0xFF) / 255, g: Double((hex >> 8) & 0xFF) / 255,
                  b: Double(hex & 0xFF) / 255, a: a)
    }

    /// h: 0..<360，s、l: 0...1
    var hsl: (h: Double, s: Double, l: Double) {
        let mx = max(r, g, b), mn = min(r, g, b)
        let l = (mx + mn) / 2
        guard mx > mn else { return (0, 0, l) }
        let d = mx - mn
        let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        var h: Double
        if mx == r { h = (g - b) / d + (g < b ? 6 : 0) }
        else if mx == g { h = (b - r) / d + 2 }
        else { h = (r - g) / d + 4 }
        h *= 60
        return (h, s, l)
    }

    static func hsl(_ h: Double, _ s: Double, _ l: Double, a: Double = 1) -> RGBA {
        let s = max(0, min(1, s)), l = max(0, min(1, l))
        guard s > 0 else { return RGBA(r: l, g: l, b: l, a: a) }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func channel(_ t: Double) -> Double {
            var t = t
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1 / 6 { return p + (q - p) * 6 * t }
            if t < 1 / 2 { return q }
            if t < 2 / 3 { return p + (q - p) * (2 / 3 - t) * 6 }
            return p
        }
        let hk = (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 360
        return RGBA(r: channel(hk + 1 / 3), g: channel(hk), b: channel(hk - 1 / 3), a: a)
    }

    var css: String {
        let R = Int((r * 255).rounded()), G = Int((g * 255).rounded()), B = Int((b * 255).rounded())
        if a >= 0.999 { return String(format: "#%02x%02x%02x", R, G, B) }
        return "rgba(\(R),\(G),\(B),\(String(format: "%.3g", a)))"
    }
}

enum CSSColor {
    static let named: [String: UInt32] = {
        let table = """
        aliceblue f0f8ff antiquewhite faebd7 aqua 00ffff aquamarine 7fffd4 azure f0ffff beige f5f5dc \
        bisque ffe4c4 black 000000 blanchedalmond ffebcd blue 0000ff blueviolet 8a2be2 brown a52a2a \
        burlywood deb887 cadetblue 5f9ea0 chartreuse 7fff00 chocolate d2691e coral ff7f50 \
        cornflowerblue 6495ed cornsilk fff8dc crimson dc143c cyan 00ffff darkblue 00008b darkcyan 008b8b \
        darkgoldenrod b8860b darkgray a9a9a9 darkgreen 006400 darkgrey a9a9a9 darkkhaki bdb76b \
        darkmagenta 8b008b darkolivegreen 556b2f darkorange ff8c00 darkorchid 9932cc darkred 8b0000 \
        darksalmon e9967a darkseagreen 8fbc8f darkslateblue 483d8b darkslategray 2f4f4f \
        darkslategrey 2f4f4f darkturquoise 00ced1 darkviolet 9400d3 deeppink ff1493 deepskyblue 00bfff \
        dimgray 696969 dimgrey 696969 dodgerblue 1e90ff firebrick b22222 floralwhite fffaf0 \
        forestgreen 228b22 fuchsia ff00ff gainsboro dcdcdc ghostwhite f8f8ff gold ffd700 goldenrod daa520 \
        gray 808080 green 008000 greenyellow adff2f grey 808080 honeydew f0fff0 hotpink ff69b4 \
        indianred cd5c5c indigo 4b0082 ivory fffff0 khaki f0e68c lavender e6e6fa lavenderblush fff0f5 \
        lawngreen 7cfc00 lemonchiffon fffacd lightblue add8e6 lightcoral f08080 lightcyan e0ffff \
        lightgoldenrodyellow fafad2 lightgray d3d3d3 lightgreen 90ee90 lightgrey d3d3d3 lightpink ffb6c1 \
        lightsalmon ffa07a lightseagreen 20b2aa lightskyblue 87cefa lightslategray 778899 \
        lightslategrey 778899 lightsteelblue b0c4de lightyellow ffffe0 lime 00ff00 limegreen 32cd32 \
        linen faf0e6 magenta ff00ff maroon 800000 mediumaquamarine 66cdaa mediumblue 0000cd \
        mediumorchid ba55d3 mediumpurple 9370db mediumseagreen 3cb371 mediumslateblue 7b68ee \
        mediumspringgreen 00fa9a mediumturquoise 48d1cc mediumvioletred c71585 midnightblue 191970 \
        mintcream f5fffa mistyrose ffe4e1 moccasin ffe4b5 navajowhite ffdead navy 000080 oldlace fdf5e6 \
        olive 808000 olivedrab 6b8e23 orange ffa500 orangered ff4500 orchid da70d6 palegoldenrod eee8aa \
        palegreen 98fb98 paleturquoise afeeee palevioletred db7093 papayawhip ffefd5 peachpuff ffdab9 \
        peru cd853f pink ffc0cb plum dda0dd powderblue b0e0e6 purple 800080 rebeccapurple 663399 \
        red ff0000 rosybrown bc8f8f royalblue 4169e1 saddlebrown 8b4513 salmon fa8072 sandybrown f4a460 \
        seagreen 2e8b57 seashell fff5ee sienna a0522d silver c0c0c0 skyblue 87ceeb slateblue 6a5acd \
        slategray 708090 slategrey 708090 snow fffafa springgreen 00ff7f steelblue 4682b4 tan d2b48c \
        teal 008080 thistle d8bfd8 tomato ff6347 turquoise 40e0d0 violet ee82ee wheat f5deb3 \
        white ffffff whitesmoke f5f5f5 yellow ffff00 yellowgreen 9acd32
        """
        var out: [String: UInt32] = [:]
        let words = table.split(separator: " ")
        var i = 0
        while i + 1 < words.count {
            out[String(words[i])] = UInt32(words[i + 1], radix: 16)
            i += 2
        }
        return out
    }()

    /// 不带 # 的十六进制：3、4、6、8 位。
    static func hex(_ s: Substring) -> RGBA? {
        guard s.allSatisfy(\.isHexDigit) else { return nil }
        func v(_ sub: Substring) -> Double { Double(UInt32(sub, radix: 16) ?? 0) / 255 }
        let c = Array(s)
        switch c.count {
        case 3, 4:
            let d = c.map { Double(UInt32(String($0), radix: 16) ?? 0) * 17 / 255 }
            return RGBA(r: d[0], g: d[1], b: d[2], a: c.count == 4 ? d[3] : 1)
        case 6, 8:
            let str = String(c)
            let i2 = str.index(str.startIndex, offsetBy: 2), i4 = str.index(str.startIndex, offsetBy: 4)
            let i6 = str.index(str.startIndex, offsetBy: 6)
            return RGBA(r: v(str[..<i2]), g: v(str[i2..<i4]), b: v(str[i4..<i6]),
                        a: c.count == 8 ? v(str[i6...]) : 1)
        default:
            return nil
        }
    }

    /// rgb() / rgba() / hsl() / hsla()，逗号或空格分隔都认。
    static func function(_ s: String) -> RGBA? {
        guard let open = s.firstIndex(of: "("), let close = s.lastIndex(of: ")"), open < close else { return nil }
        let name = s[..<open].lowercased()
        let parts = s[s.index(after: open)..<close]
            .split(whereSeparator: { $0 == "," || $0 == "/" || $0.isWhitespace })
            .map(String.init)
        guard parts.count == 3 || parts.count == 4 else { return nil }

        func number(_ p: String, percentOf: Double) -> Double? {
            if p.hasSuffix("%") { return Double(p.dropLast()).map { $0 / 100 * percentOf } }
            return Double(p)
        }
        var alpha = 1.0
        if parts.count == 4 {
            guard let a = number(parts[3], percentOf: 1) else { return nil }
            alpha = max(0, min(1, a))
        }
        if name.hasPrefix("rgb") {
            guard let r = number(parts[0], percentOf: 255), let g = number(parts[1], percentOf: 255),
                  let b = number(parts[2], percentOf: 255) else { return nil }
            func clamp(_ x: Double) -> Double { max(0, min(1, x / 255)) }
            return RGBA(r: clamp(r), g: clamp(g), b: clamp(b), a: alpha)
        }
        if name.hasPrefix("hsl") {
            var hs = parts[0].lowercased()
            if hs.hasSuffix("deg") { hs.removeLast(3) }
            guard let h = Double(hs), parts[1].hasSuffix("%"), parts[2].hasSuffix("%"),
                  let sat = Double(parts[1].dropLast()), let lig = Double(parts[2].dropLast()) else { return nil }
            return RGBA.hsl(h, sat / 100, lig / 100, a: alpha)
        }
        return nil
    }

    /// HTML 属性里的颜色（bgcolor="#fff"、color="red"、bgcolor="FFFFFF"）。
    static func legacy(_ s: String) -> RGBA? {
        let t = s.trimmingCharacters(in: .whitespaces).lowercased()
        if t.isEmpty || t == "transparent" { return nil }
        if let n = named[t] { return RGBA(hex: n) }
        if t.hasPrefix("#") { return hex(t.dropFirst()) }
        if t.hasPrefix("rgb") || t.hasPrefix("hsl") { return function(t) }
        if t.count == 6 { return hex(Substring(t)) }
        return nil
    }
}

// MARK: - 颜色转换

enum DarkTone {
    case background, text, border

    /// `base` 是深色模式的底色。
    func convert(_ c: RGBA, base: RGBA) -> RGBA {
        let (h, s, l) = c.hsl
        let (bh, bs, bl) = base.hsl
        // 接近灰色的颜色没有色相可保留，跟着底色的色调走。
        let neutral = s < 0.12

        switch self {
        case .background:
            // 亮底 → 暗底：纯白落在底色上，中等亮度落在 0.36；本来就暗的再压一点，保留层次。
            let nl = l >= 0.5 ? 0.36 + (bl - 0.36) * ((l - 0.5) / 0.5) : l * 0.72
            if neutral { return RGBA.hsl(bh, bs, nl, a: c.a) }
            return RGBA.hsl(h, l >= 0.5 ? s * 0.8 : s, nl, a: c.a)

        case .text:
            // 浅色文字本来就能在深色底上看清，只保证别太暗。
            if l >= 0.5 { return RGBA.hsl(h, s, max(l, 0.62), a: c.a) }
            // 深色文字 → 浅色：纯黑到 0.88，中等亮度到 0.62。
            let nl = 0.88 - (l / 0.5) * 0.26
            if neutral { return RGBA.hsl(bh, min(bs, 0.1), nl, a: c.a) }
            // 蓝紫色在深色底上显得暗，多提亮一点。
            let boost = (h > 205 && h < 290) ? 0.08 : 0
            return RGBA.hsl(h, min(s, 0.9), min(0.9, nl + boost), a: c.a)

        case .border:
            // 边框落在中间偏暗的范围：亮的变暗，暗的变亮。
            let nl = l >= 0.5 ? 0.42 - ((l - 0.5) / 0.5) * 0.2 : 0.42 + ((0.5 - l) / 0.5) * 0.13
            if neutral { return RGBA.hsl(bh, bs, nl, a: c.a) }
            return RGBA.hsl(h, min(s, 0.8), nl, a: c.a)
        }
    }
}

// MARK: - 改写

final class DarkContext {
    /// true：始终深色；false：跟随系统外观。
    let always: Bool
    let base: RGBA
    private let page: PageMark

    private var variables: [String: Int] = [:]      // "色调|原颜色" → 变量序号
    private var variableValues: [String] = []
    // 原颜色 → 序号和深色值，对应 data-mtb / data-mtc
    private var bgAttrs: [String: (n: Int, dark: String)] = [:]
    private var fgAttrs: [String: (n: Int, dark: String)] = [:]

    /// `<body>` 的颜色。Mail 转发时会把选中内容外层“算出来的颜色”写死在引用里，
    /// 所以 `<body>` 上必须保持原色，深色底和默认文字颜色另外想办法画，见 headBlock。
    private var bodyText: (color: RGBA, rank: Int) = (RGBA(hex: 0x000000), 0)
    private var bodyBackground: (color: RGBA, rank: Int)?

    /// 深色模式关闭、或者邮件自己已经适配了深色（跟随系统时尊重它）时返回 nil。
    init?(cfg: Config, emailSupportsDark: Bool, page: PageMark) {
        self.page = page
        switch cfg.darkMode {
        case "on": always = true
        case "auto":
            if emailSupportsDark { return nil }
            always = false
        default: return nil
        }
        base = CSSColor.legacy(cfg.darkBackground) ?? RGBA(hex: 0x1E1E1E)
    }

    // 会带颜色的属性。前面不能紧挨着字母或连字符，避免匹配到 scrollbar-color 之类。
    private static let declaration = try! NSRegularExpression(
        pattern: #"(?<![\w-])((?:-webkit-text-fill-|text-decoration-|caret-|background-|border-(?:top-|right-|bottom-|left-)?|outline-)?color|background(?:-image)?|border(?:-top|-right|-bottom|-left)?|outline)\s*:\s*([^;{}]+)"#,
        options: [.caseInsensitive])

    // 值里的颜色：url(...) 整段跳过；然后是 #十六进制、rgb()/hsl()、颜色名。
    private static let colorToken = try! NSRegularExpression(
        pattern: #"url\([^)]*\)|#[0-9a-fA-F]{3,8}(?![\w-])|\b(?:rgb|hsl)a?\([^()]*\)|(?<![\w#.-])[a-zA-Z]+(?![\w(-])"#,
        options: [.caseInsensitive])

    private static let innermostBlock = try! NSRegularExpression(pattern: #"\{[^{}]*\}"#)

    /// 改写一段声明（行内 style 的内容，或样式表里一对花括号之间的内容）。
    func rewriteDeclarations(_ css: String) -> String {
        let ns = css as NSString
        let matches = Self.declaration.matches(in: css, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return css }
        var out = ""
        var last = 0
        for m in matches {
            let prop = ns.substring(with: m.range(at: 1)).lowercased()
            let tone: DarkTone = prop.hasPrefix("background") ? .background
                : (prop.hasPrefix("border") || prop.hasPrefix("outline")) ? .border : .text
            let valueRange = m.range(at: 2)
            out += ns.substring(with: NSRange(location: last, length: valueRange.location - last))
            out += rewriteValue(ns.substring(with: valueRange), tone)
            last = valueRange.location + valueRange.length
        }
        out += ns.substring(from: last)
        return out
    }

    /// 记下 `<body>` / `<html>` 的颜色。rank：1 老式属性，2 样式表，3 行内样式。
    private func noteBody(declarations css: String, rank: Int) {
        let ns = css as NSString
        for m in Self.declaration.matches(in: css, range: NSRange(location: 0, length: ns.length)) {
            let prop = ns.substring(with: m.range(at: 1)).lowercased()
            guard prop == "color" || prop == "background" || prop == "background-color" else { continue }
            let value = ns.substring(with: m.range(at: 2)) as NSString
            let color = Self.colorToken.matches(in: value as String, range: NSRange(location: 0, length: value.length))
                .lazy.compactMap { CSSColor.legacy(value.substring(with: $0.range)) }.first
            if let color { noteBody(color, isText: prop == "color", rank: rank) }
        }
    }

    private func noteBody(_ color: RGBA, isText: Bool, rank: Int) {
        if isText {
            if rank >= bodyText.rank { bodyText = (color, rank) }
        } else if rank >= bodyBackground?.rank ?? 0 {
            bodyBackground = (color, rank)
        }
    }

    private static func selectsBody(_ selector: String) -> Bool {
        selector.lowercased().split(separator: ",").contains {
            ["body", "html", "html body", "html>body", "html > body"].contains($0.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func rewriteValue(_ value: String, _ tone: DarkTone) -> String {
        let ns = value as NSString
        var out = ""
        var last = 0
        for m in Self.colorToken.matches(in: value, range: NSRange(location: 0, length: ns.length)) {
            let token = ns.substring(with: m.range)
            let lower = token.lowercased()
            let color: RGBA?
            if lower.hasPrefix("url(") { color = nil }
            else if lower.hasPrefix("#") { color = CSSColor.hex(lower.dropFirst()) }
            else if lower.contains("(") { color = CSSColor.function(lower) }
            else { color = CSSColor.named[lower].map { RGBA(hex: $0) } }

            guard let color, let replacement = variable(for: token, color, tone) else { continue }
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += replacement
            last = m.range.location + m.range.length
        }
        guard last > 0 else { return value }
        out += ns.substring(from: last)
        return out
    }

    /// 返回 `var(--mt-N, 原颜色)`；转换后颜色没变就返回 nil。
    private func variable(for token: String, _ color: RGBA, _ tone: DarkTone) -> String? {
        let dark = tone.convert(color, base: base)
        if dark.css == color.css { return nil }
        let key = "\(tone)|\(token.lowercased())"
        let n: Int
        if let existing = variables[key] { n = existing }
        else {
            variableValues.append(dark.css)
            n = variableValues.count
            variables[key] = n
        }
        return "var(--mt-\(page.id)-\(n), \(token))"
    }

    /// 改写 <style> 里的样式表：只动最内层花括号里的声明，选择器不碰。
    func rewriteStylesheet(_ css: String) -> String {
        let ns = css as NSString
        let matches = Self.innermostBlock.matches(in: css, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return css }
        var out = ""
        var last = 0
        for m in matches {
            let before = ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let block = ns.substring(with: m.range)
            let selector = before.split(whereSeparator: { "{};".contains($0) }).last.map(String.init) ?? ""
            if Self.selectsBody(selector) { noteBody(declarations: block, rank: 2) }
            out += before
            out += rewriteDeclarations(block)
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }

    /// 改写一个开始标签：行内 style 里的颜色，以及 bgcolor / color / text 属性。
    func rewriteTag(_ raw: String, name: String) -> String {
        let lower = raw.lowercased()
        guard lower.contains("style") || lower.contains("color") || (name == "body" && lower.contains("text")) else {
            return raw
        }
        let b = Array(raw.utf8)
        let n = b.count
        func space(_ c: UInt8) -> Bool { c == 32 || c == 9 || c == 10 || c == 13 || c == 12 }

        var i = min(1 + name.utf8.count, n)
        let insertAt = i
        var edits: [(range: Range<Int>, text: String)] = []
        var extra = ""

        while i < n {
            while i < n, space(b[i]) || b[i] == 47 { i += 1 }
            if i >= n || b[i] == 62 { break }
            let nameStart = i
            while i < n, !space(b[i]), b[i] != 61, b[i] != 62 { i += 1 }
            if i == nameStart { i += 1; continue }
            let attr = String(decoding: b[nameStart..<i], as: UTF8.self).lowercased()
            while i < n, space(b[i]) { i += 1 }
            guard i < n, b[i] == 61 else { continue }
            i += 1
            while i < n, space(b[i]) { i += 1 }
            guard i < n else { break }

            var valueStart = i, valueEnd = i
            var quoted = false
            if b[i] == 34 || b[i] == 39 {
                let q = b[i]
                valueStart = i + 1
                var j = valueStart
                while j < n, b[j] != q { j += 1 }
                valueEnd = j
                i = min(j + 1, n)
                quoted = true
            } else {
                var j = i
                while j < n, !space(b[j]), b[j] != 62 { j += 1 }
                valueEnd = j
                i = j
            }
            let value = String(decoding: b[valueStart..<valueEnd], as: UTF8.self)

            switch attr {
            case "style":
                if name == "body" { noteBody(declarations: value, rank: 3) }
                let rewritten = rewriteDeclarations(value)
                if rewritten != value {
                    edits.append((valueStart..<valueEnd, quoted ? rewritten : "\"\(rewritten)\""))
                }
            case "bgcolor":
                if let c = CSSColor.legacy(value) {
                    if name == "body" { noteBody(c, isText: false, rank: 1); break }
                    let dark = DarkTone.background.convert(c, base: base).css
                    if dark != c.css { extra += " data-mtb=\"\(page.id)-\(index(of: c.css, dark, in: &bgAttrs))\"" }
                }
            case "color" where name == "font", "text" where name == "body":
                if let c = CSSColor.legacy(value) {
                    if name == "body" { noteBody(c, isText: true, rank: 1); break }
                    let dark = DarkTone.text.convert(c, base: base).css
                    if dark != c.css { extra += " data-mtc=\"\(page.id)-\(index(of: c.css, dark, in: &fgAttrs))\"" }
                }
            default:
                break
            }
        }
        guard !edits.isEmpty || !extra.isEmpty else { return raw }

        var out = [UInt8]()
        out.reserveCapacity(n + 64)
        var pos = 0
        func copy(upTo end: Int) {
            if end > pos { out.append(contentsOf: b[pos..<end]); pos = end }
        }
        copy(upTo: insertAt)
        out.append(contentsOf: Array(extra.utf8))
        for e in edits {
            copy(upTo: e.range.lowerBound)
            out.append(contentsOf: Array(e.text.utf8))
            pos = e.range.upperBound
        }
        copy(upTo: n)
        return String(decoding: out, as: UTF8.self)
    }

    private func index(of original: String, _ dark: String, in table: inout [String: (n: Int, dark: String)]) -> Int {
        if let k = table[original] { return k.n }
        let k = table.count + 1
        table[original] = (k, dark)
        return k
    }

    /// 放在邮件最前面的声明和样式块。要在整封邮件处理完之后再调用。
    func headBlock() -> String {
        let foreground = DarkTone.text.convert(bodyText.color, base: base).css
        let canvas = bodyBackground.map { DarkTone.background.convert($0.color, base: base).css } ?? base.css
        let link = DarkTone.text.convert(RGBA(hex: 0x0A60D0), base: base).css
        let visited = DarkTone.text.convert(RGBA(hex: 0x6A3FB5), base: base).css

        // 所有规则都限定在本页，见 PageMark。转发时 Mail 会把命中的规则抄成行内样式，
        // 所以每个颜色都写成“变量，原颜色”：离开本页后变量没有定义，显示原颜色。
        let html = page.selector
        let v = "--mt-\(page.id)-"
        let attrs = bgAttrs.map { (original: $0.key, n: $0.value.n, dark: $0.value.dark, tag: "b", prop: "background-color") }
            .sorted { $0.n < $1.n }
            + fgAttrs.map { (original: $0.key, n: $0.value.n, dark: $0.value.dark, tag: "c", prop: "color") }
            .sorted { $0.n < $1.n }

        var values = variableValues.enumerated().map { "\(v)\($0.offset + 1):\($0.element)" }
        values += ["\(v)f:\(foreground)", "\(v)l:\(link)", "\(v)v:\(visited)"]
        values += attrs.map { "\(v)\($0.tag)\($0.n):\($0.dark)" }

        var rules = "\(html){" + values.joined(separator: ";") + "}"
        // 底色用渐变画，不算进“背景色”，转发时就不会被写死；<body> 的文字保持原色，
        // 默认的浅色文字加在它的下一层上（直接写在 <body> 里的文字由 HTMLDoc 包一层 <span>）。
        rules += "\(html){background-image:linear-gradient(\(canvas),\(canvas)) !important}"
        rules += "\(html),\(html) body{background-color:transparent !important;color:\(bodyText.color.css) !important}"
        // :where() 的优先级是零：邮件自己写的任何规则都能盖过这些默认值。
        rules += ":where(\(html) body > *){color:var(\(v)f, inherit)}"
        rules += ":where(\(html) a:link){color:var(\(v)l, LinkText)}:where(\(html) a:visited){color:var(\(v)v, VisitedText)}"
        for x in attrs {
            rules += ":where(\(html) [data-mt\(x.tag)=\"\(page.id)-\(x.n)\"]){\(x.prop):var(\(v)\(x.tag)\(x.n), \(x.original))}"
        }

        let scheme = always ? "dark" : "light dark"
        let body = always ? rules : "@media (prefers-color-scheme:dark){\(rules)}"
        // 不用 <meta name="color-scheme">：它会跟着转发带出去，而且没法限定在本页。
        return "<style data-mt-dark>\(html){color-scheme:\(scheme) !important}\(body)</style>"
    }
}
