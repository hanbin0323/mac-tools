import Foundation

// 命令行测试工具：不经过 Mail，直接对一个 .eml 文件跑完整流程。
//
//   mt-cli 邮件.eml                     翻译并打印结果摘要
//   mt-cli 邮件.eml -o 输出.eml         把改写后的邮件存下来
//   mt-cli 邮件.eml --html 输出.html    把改写后的正文存成网页，方便用浏览器看
//   mt-cli 邮件.eml --segments          只列出会送去翻译的段落，不翻译
//
// 设置读的是和 App 同一份 config.json；设环境变量 MT_HOME 可以换一个目录。

var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...i + 1)
    return v
}
func flag(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}

let outPath = option("-o")
let htmlPath = option("--html")
let wait = Double(option("--wait") ?? "") ?? 180
let segmentsOnly = flag("--segments")

guard let input = args.first else {
    print("用法: mt-cli 邮件.eml [-o 输出.eml] [--html 输出.html] [--segments] [--wait 秒]")
    exit(2)
}
guard let data = try? Data(contentsOf: URL(fileURLWithPath: input)) else {
    print("读不了文件: \(input)")
    exit(1)
}

func htmlBody(of message: Data) -> String? {
    let bytes = [UInt8](message)
    let root = MIME.parse(bytes)
    guard let part = MIME.findTextPart(root) else { return nil }
    return MIME.decodeString(MIME.decodeBody(bytes, part), charset: part.params["charset"], isHTML: part.type == "text/html")
}

if segmentsOnly {
    let bytes = [UInt8](data)
    let root = MIME.parse(bytes)
    guard let part = MIME.findTextPart(root) else { print("没有文字正文"); exit(0) }
    let isHTML = part.type == "text/html"
    let source = MIME.decodeString(MIME.decodeBody(bytes, part), charset: part.params["charset"], isHTML: isHTML)
    let doc: TranslatableDoc = isHTML ? HTMLDoc(html: source, splitLinked: false) : PlainDoc(text: source)
    print("正文类型: \(part.type)  编码: \(part.encoding)  字符集: \(part.params["charset"] ?? "-")")
    for (i, s) in doc.segmentTexts.enumerated() {
        print("[\(i + 1)] \(s.replacingOccurrences(of: "\n", with: " ⏎ "))")
    }
    exit(0)
}

// 系统翻译框架要用主线程，所以实际工作放到后台线程，主线程留给系统。
DispatchQueue.global(qos: .userInitiated).async {
    let cfg = ConfigStore.load()
    print("设置: mode=\(cfg.mode) target=\(cfg.targetLanguage) dark=\(cfg.darkMode)")
    let result = Engine.shared.process(data, wait: wait)
    print("结果: \(result.note)")
    print("横幅: \(result.banner ?? "（无，邮件保持原样）")  [\(result.action)]")
    if let out = result.data {
        print("大小: \(data.count)B -> \(out.count)B")
        if let outPath {
            try? out.write(to: URL(fileURLWithPath: outPath))
            print("已写入 \(outPath)")
        }
        if let htmlPath, let html = htmlBody(of: out) {
            try? html.write(toFile: htmlPath, atomically: true, encoding: .utf8)
            print("已写入 \(htmlPath)")
        }
    }
    Log.flush()
    exit(0)
}
dispatchMain()
