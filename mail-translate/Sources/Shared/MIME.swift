import Foundation

/// 邮件原文（RFC 822 / MIME）的最小解析器。
/// 只记录每一部分在原始字节里的位置，这样改写时可以只替换正文那一段，
/// 附件、内嵌图片和其他头部保持原样。

struct MIMEField {
    let name: String        // 小写
    var value: String       // 已展开折行
    var raw: Range<Int>     // 含行尾
}

final class MIMEPart {
    let headerRange: Range<Int>
    let bodyRange: Range<Int>
    let fields: [MIMEField]
    var children: [MIMEPart] = []

    let type: String                 // 例如 text/html，小写
    let params: [String: String]     // Content-Type 的参数
    let encoding: String             // Content-Transfer-Encoding，小写
    let disposition: String          // inline / attachment / 空

    init(headerRange: Range<Int>, bodyRange: Range<Int>, fields: [MIMEField]) {
        self.headerRange = headerRange
        self.bodyRange = bodyRange
        self.fields = fields
        let ct = fields.first { $0.name == "content-type" }?.value ?? "text/plain"
        let (main, params) = MIME.parseParams(ct)
        self.type = main.isEmpty ? "text/plain" : main
        self.params = params
        self.encoding = (fields.first { $0.name == "content-transfer-encoding" }?.value ?? "7bit")
            .trimmingCharacters(in: .whitespaces).lowercased()
        self.disposition = MIME.parseParams(fields.first { $0.name == "content-disposition" }?.value ?? "").0
    }

    func field(_ name: String) -> String? { fields.first { $0.name == name }?.value }

    /// Mail 存草稿时加的标记，发出去的邮件里没有。
    var isMailDraft: Bool {
        field("x-uniform-type-identifier")?.trimmingCharacters(in: .whitespaces).lowercased() == "com.apple.mail-draft"
    }
}

enum MIME {
    // MARK: 解析

    static func parse(_ b: [UInt8]) -> MIMEPart {
        parsePart(b, 0..<b.count, depth: 0)
    }

    private static func parsePart(_ b: [UInt8], _ range: Range<Int>, depth: Int) -> MIMEPart {
        let end = range.upperBound
        var i = range.lowerBound
        var fields: [MIMEField] = []
        var headerEnd = end
        var bodyStart = end

        while i < end {
            var j = i
            while j < end && b[j] != 10 { j += 1 }
            let next = min(j + 1, end)
            var contentEnd = j
            if contentEnd > i && b[contentEnd - 1] == 13 { contentEnd -= 1 }

            if contentEnd == i {            // 空行：头部结束
                headerEnd = i
                bodyStart = next
                break
            }
            let line = String(decoding: b[i..<contentEnd], as: UTF8.self)
            if (b[i] == 32 || b[i] == 9), !fields.isEmpty {
                fields[fields.count - 1].value += " " + line.trimmingCharacters(in: .whitespaces)
                fields[fields.count - 1].raw = fields[fields.count - 1].raw.lowerBound..<next
            } else if let colon = line.firstIndex(of: ":"),
                      !line[..<colon].contains(" "), colon != line.startIndex {
                fields.append(MIMEField(
                    name: line[..<colon].lowercased(),
                    value: line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces),
                    raw: i..<next))
            } else {                        // 不是头部行：正文从这里开始
                headerEnd = i
                bodyStart = i
                break
            }
            i = next
        }

        let part = MIMEPart(headerRange: range.lowerBound..<headerEnd, bodyRange: bodyStart..<end, fields: fields)

        if part.type.hasPrefix("multipart/"), let boundary = part.params["boundary"], !boundary.isEmpty, depth < 12 {
            let delim = Array(("--" + boundary).utf8)
            var partStart: Int? = nil
            var p = bodyStart
            while p < end {
                var q = p
                while q < end && b[q] != 10 { q += 1 }
                if q - p >= delim.count, b[p] == 45, matches(b, at: p, delim) {
                    var after = p + delim.count
                    var closing = false
                    if after + 1 < q, b[after] == 45, b[after + 1] == 45 {
                        closing = true
                        after += 2
                    }
                    var onlySpace = true
                    var k = after
                    while k < q {
                        if b[k] != 32 && b[k] != 9 && b[k] != 13 { onlySpace = false; break }
                        k += 1
                    }
                    if onlySpace {
                        if let s = partStart {
                            // 分隔行前面的换行属于分隔符，不属于上一部分。
                            var e = p
                            if e > s && b[e - 1] == 10 {
                                e -= 1
                                if e > s && b[e - 1] == 13 { e -= 1 }
                            }
                            part.children.append(parsePart(b, s..<max(s, e), depth: depth + 1))
                        }
                        partStart = closing ? nil : min(q + 1, end)
                        if closing { break }
                    }
                }
                p = q + 1
            }
            if let s = partStart, s < end {     // 没有结束分隔行
                part.children.append(parsePart(b, s..<end, depth: depth + 1))
            }
        }
        return part
    }

    private static func matches(_ b: [UInt8], at p: Int, _ pat: [UInt8]) -> Bool {
        guard p + pat.count <= b.count else { return false }
        for k in 0..<pat.count where b[p + k] != pat[k] { return false }
        return true
    }

    /// "text/html; charset=\"utf-8\"" → ("text/html", ["charset": "utf-8"])
    static func parseParams(_ value: String) -> (String, [String: String]) {
        var pieces: [String] = []
        var cur = ""
        var inQuote = false
        for ch in value {
            if ch == "\"" { inQuote.toggle(); cur.append(ch) }
            else if ch == ";" && !inQuote { pieces.append(cur); cur = "" }
            else { cur.append(ch) }
        }
        pieces.append(cur)
        let main = (pieces.first ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        var params: [String: String] = [:]
        for piece in pieces.dropFirst() {
            guard let eq = piece.firstIndex(of: "=") else { continue }
            var key = piece[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            if key.hasSuffix("*") { key.removeLast() }
            var val = piece[piece.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if val.hasPrefix("\"") && val.hasSuffix("\"") && val.count >= 2 {
                val = String(val.dropFirst().dropLast())
            }
            if params[key] == nil { params[key] = val }
        }
        return (main, params)
    }

    // MARK: 找正文

    /// 优先 HTML 正文，没有再用纯文本正文；附件和转发的整封邮件不碰。
    static func findTextPart(_ root: MIMEPart) -> MIMEPart? {
        find(root, "text/html") ?? find(root, "text/plain")
    }

    private static func find(_ p: MIMEPart, _ type: String) -> MIMEPart? {
        if p.type == type && p.disposition != "attachment" && p.children.isEmpty && !p.bodyRange.isEmpty {
            return p
        }
        if p.type == "message/rfc822" { return nil }
        for c in p.children {
            if let hit = find(c, type) { return hit }
        }
        return nil
    }

    // MARK: 解码

    static func decodeBody(_ b: [UInt8], _ part: MIMEPart) -> Data {
        let slice = b[part.bodyRange]
        switch part.encoding {
        case "base64":
            return Data(base64Encoded: Data(slice), options: .ignoreUnknownCharacters) ?? Data()
        case "quoted-printable":
            return decodeQuotedPrintable(slice)
        default:
            return Data(slice)
        }
    }

    static func decodeQuotedPrintable(_ s: ArraySlice<UInt8>) -> Data {
        var out = [UInt8]()
        out.reserveCapacity(s.count)
        var i = s.startIndex
        let end = s.endIndex
        func hex(_ c: UInt8) -> UInt8? {
            switch c {
            case 48...57: return c - 48
            case 65...70: return c - 55
            case 97...102: return c - 87
            default: return nil
            }
        }
        while i < end {
            let c = s[i]
            if c == 61 {    // '='
                if i + 1 < end, s[i + 1] == 10 { i += 2; continue }
                if i + 2 < end, s[i + 1] == 13, s[i + 2] == 10 { i += 3; continue }
                if i + 2 < end, let h = hex(s[i + 1]), let l = hex(s[i + 2]) {
                    out.append(h << 4 | l)
                    i += 3
                    continue
                }
            }
            out.append(c)
            i += 1
        }
        return Data(out)
    }

    static func stringEncoding(_ charset: String?) -> String.Encoding? {
        guard var c = charset?.trimmingCharacters(in: .whitespaces).lowercased(), !c.isEmpty else { return nil }
        if c == "gb2312" || c == "gbk" || c == "gb_2312-80" || c == "x-gbk" { c = "gb18030" }
        let cf = CFStringConvertIANACharSetNameToEncoding(c as CFString)
        if cf == kCFStringEncodingInvalidId { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }

    static func decodeString(_ data: Data, charset: String?, isHTML: Bool) -> String {
        var enc = stringEncoding(charset)
        if enc == nil && isHTML {
            // 头部没写字符集时，看 HTML 里的 <meta charset>。
            let head = String(decoding: data.prefix(4096), as: UTF8.self)
            if let r = head.range(of: #"charset\s*=\s*["']?([\w\-]+)"#, options: [.regularExpression, .caseInsensitive]) {
                let name = head[r].split(whereSeparator: { "=\"' ".contains($0) }).last.map(String.init)
                enc = stringEncoding(name)
            }
        }
        if let enc, let s = String(data: data, encoding: enc) { return s }
        if let s = String(data: data, encoding: .utf8) { return s }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: 改写

    /// 把 `part` 的正文换成新的 HTML（UTF-8 + base64），其余字节原样保留。
    static func replacing(_ part: MIMEPart, in b: [UInt8], isRoot: Bool, html: String) -> Data {
        let eol = b.prefix(4000).contains(13) ? "\r\n" : "\n"

        var header = [UInt8]()
        var hasMIMEVersion = false
        for f in part.fields {
            if f.name == "content-type" || f.name == "content-transfer-encoding" { continue }
            if f.name == "mime-version" { hasMIMEVersion = true }
            header.append(contentsOf: b[f.raw])
        }
        if let last = header.last, last != 10 { header.append(contentsOf: Array(eol.utf8)) }
        var extra = ""
        if isRoot && !hasMIMEVersion { extra += "MIME-Version: 1.0" + eol }
        extra += "Content-Type: text/html; charset=utf-8" + eol
        extra += "Content-Transfer-Encoding: base64" + eol
        header.append(contentsOf: Array(extra.utf8))

        let opts: Data.Base64EncodingOptions = eol == "\r\n"
            ? [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed]
            : [.lineLength76Characters, .endLineWithLineFeed]
        let body = Data(html.utf8).base64EncodedString(options: opts)

        var out = Data()
        out.reserveCapacity(b.count + body.utf8.count)
        out.append(contentsOf: b[0..<part.headerRange.lowerBound])
        out.append(contentsOf: header)
        out.append(contentsOf: Array(eol.utf8))
        out.append(contentsOf: Array(body.utf8))
        if part.bodyRange.upperBound < b.count {
            out.append(contentsOf: b[part.bodyRange.upperBound...])
        } else {
            out.append(contentsOf: Array(eol.utf8))
        }
        return out
    }
}
