import AppKit

// 命令行自测工具：不看屏幕也能验证记录、去重、搜索、固定、删除、恢复、隐私过滤。
//   ch-cli selftest <一个空的临时文件夹>   跑全部自测（用临时文件夹和私有剪贴板，不碰真实数据）
//   ch-cli list [条数]                      只读地列出真实历史（内容只显示前 40 个字）
//   ch-cli demo [目录]                      生成截图用的精选演示数据（默认 /tmp/clipboard-history-demo）

let args = Array(CommandLine.arguments.dropFirst())

func makeDemoCardPNG(width w: Int, height h: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let rect = NSRect(x: 0, y: 0, width: w, height: h)
    NSGradient(colors: [
        NSColor(srgbRed: 0.24, green: 0.56, blue: 0.96, alpha: 1),
        NSColor(srgbRed: 0.45, green: 0.32, blue: 0.88, alpha: 1),
        NSColor(srgbRed: 0.92, green: 0.44, blue: 0.56, alpha: 1),
    ])!.draw(in: rect, angle: -35)
    NSColor(white: 1, alpha: 0.20).setFill()
    NSBezierPath(ovalIn: NSRect(x: Double(w) * 0.58, y: Double(h) * 0.44, width: Double(w) * 0.46, height: Double(w) * 0.46)).fill()
    NSColor(white: 1, alpha: 0.92).setFill()
    NSBezierPath(roundedRect: NSRect(x: Double(w) * 0.14, y: Double(h) * 0.22, width: Double(w) * 0.72, height: Double(h) * 0.56),
                 xRadius: 42, yRadius: 42).fill()
    NSColor(srgbRed: 0.22, green: 0.72, blue: 0.56, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: Double(w) * 0.22, y: Double(h) * 0.56, width: Double(w) * 0.34, height: Double(h) * 0.09),
                 xRadius: 22, yRadius: 22).fill()
    NSColor(srgbRed: 0.84, green: 0.86, blue: 0.92, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: Double(w) * 0.22, y: Double(h) * 0.42, width: Double(w) * 0.54, height: Double(h) * 0.06),
                 xRadius: 16, yRadius: 16).fill()
    NSBezierPath(roundedRect: NSRect(x: Double(w) * 0.22, y: Double(h) * 0.32, width: Double(w) * 0.40, height: Double(h) * 0.06),
                 xRadius: 16, yRadius: 16).fill()
    NSGraphicsContext.current?.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

if args.first == "demo" {
    let dirPath = args.count > 1 ? args[1] : "/tmp/clipboard-history-demo"
    let dir = URL(fileURLWithPath: dirPath, isDirectory: true)
    let fm = FileManager.default
    try? fm.removeItem(at: dir)
    Paths.ensure(dir)
    var prefs = Prefs()
    prefs.welcomed = true
    PrefsStore.save(prefs, to: dir)

    let store = HistoryStore(dir: dir, maxItems: prefs.maxItems)
    let now = Date()
    let swiftCode = """
    let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .popUpMenu
    """
    store.add(.text(swiftCode), app: "com.apple.dt.Xcode", appName: "Xcode", now: now.addingTimeInterval(-3600))
    let sampleDir = dir.appendingPathComponent("sample-files", isDirectory: true)
    try? fm.createDirectory(at: sampleDir, withIntermediateDirectories: true)
    let f1 = sampleDir.appendingPathComponent("少数派封面图.png")
    let f2 = sampleDir.appendingPathComponent("文章初稿.md")
    try? makeDemoCardPNG(width: 640, height: 400).write(to: f1)
    try? Data("# macOS 原生小工具\n".utf8).write(to: f2)
    store.add(.files([f1.path, f2.path]), app: "com.apple.finder", appName: "访达", now: now.addingTimeInterval(-1500))
    store.add(.text("纯 Swift 编写的三个轻量 macOS 原生小工具，无第三方依赖，所有数据只保存在本机，不联网。"),
              app: "com.apple.Notes", appName: "备忘录", now: now.addingTimeInterval(-720))
    store.add(.image(png: makeDemoCardPNG(width: 1280, height: 800), width: 1280, height: 800),
              app: "com.apple.Preview", appName: "预览", now: now.addingTimeInterval(-300))
    store.add(.text("#34A77A"), app: "com.figma.Desktop", appName: "Figma", now: now.addingTimeInterval(-90))
    let pinnedCmd = store.add(.text("xcrun notarytool submit build/App.zip --keychain-profile notary --wait"),
                              app: "com.mitchellh.ghostty", appName: "Ghostty", now: now.addingTimeInterval(-2400))
    store.togglePin(pinnedCmd.id)
    let pinnedLink = store.add(.text("https://sspai.com/post/mac-native-tools"),
                               app: "com.apple.Safari", appName: "Safari", now: now.addingTimeInterval(-20))
    store.togglePin(pinnedLink.id)

    print("✓ 已生成 \(store.items.count) 条截图演示数据：\(dir.path)")
    print("启动演示面板（不影响日常剪贴板记录）：")
    print("  CH_HOME=\(dir.path) CH_SHOW_PANEL=1 ./clipboard-history/build/ClipboardHistory.app/Contents/MacOS/ClipboardHistory")
    exit(0)
}

if args.first == "list" {
    let store = HistoryStore(dir: Paths.dataDir, maxItems: Int.max)
    let n = args.count > 1 ? Int(args[1]) ?? 20 : 20
    print("共 \(store.items.count) 条，数据目录 \(Paths.dataDir.path)")
    for (i, it) in store.ordered().prefix(n).enumerated() {
        print("\(i + 1). [\(it.kind.rawValue)]\(it.pinned ? " 📌" : "") \(String(it.title.prefix(40)))  — \(it.appName ?? "?")")
    }
    exit(0)
}

guard args.count == 2, args[0] == "selftest" else {
    print("用法: ch-cli selftest <临时文件夹> | ch-cli list [条数] | ch-cli demo [目录]")
    exit(2)
}

let root = URL(fileURLWithPath: args[1], isDirectory: true)
let fm = FileManager.default
var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "✓ " : "✗ ") + name)
    if !ok { failures += 1 }
}
func freshDir(_ name: String) -> URL {
    let u = root.appendingPathComponent(name, isDirectory: true)
    try? fm.removeItem(at: u)
    return u
}
func makePNG(_ w: Int, _ h: Int, gray: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(white: gray, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: w, height: h).fill()
    NSGraphicsContext.current?.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}
let t0 = Date(timeIntervalSince1970: 1_800_000_000)
func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

// ── 记录与去重 ──
do {
    let s = HistoryStore(dir: freshDir("dedupe"), maxItems: 50)
    s.add(.text("苹果"), now: at(1))
    s.add(.text("香蕉"), now: at(2))
    s.add(.text("樱桃"), now: at(3))
    check("记录：最近的在最上", s.ordered().map(\.text) == ["樱桃", "香蕉", "苹果"])
    let again = s.add(.text("苹果"), now: at(4))
    check("去重：重复内容不新增", s.items.count == 3)
    check("去重：重复的那条挪到最上", s.ordered().first?.id == again.id && s.ordered().map(\.text) == ["苹果", "樱桃", "香蕉"])
    s.add(.text("苹果 "), now: at(5))
    check("去重：内容不同（多一个空格）算新的一条", s.items.count == 4)
    s.add(.files(["/tmp/a.txt"]), now: at(6))
    s.add(.text("/tmp/a.txt"), now: at(7))
    check("去重：同样字面的文件和文字不混为一条", s.items.count == 6)
}

// ── 条数上限 ──
do {
    let s = HistoryStore(dir: freshDir("limit"), maxItems: 5)
    for i in 1...8 { s.add(.text("第\(i)条"), now: at(Double(i))) }
    check("上限：只保留最新 5 条", s.items.count == 5 && s.ordered().map(\.text) == ["第8条", "第7条", "第6条", "第5条", "第4条"])
    let oldest = s.ordered().last!
    s.togglePin(oldest.id)
    for i in 9...14 { s.add(.text("第\(i)条"), now: at(Double(i))) }
    check("上限：固定的条目不会被挤掉", s.items.contains { $0.id == oldest.id })
    check("上限：未固定的仍是 5 条", s.items.filter { !$0.pinned }.count == 5)
    s.maxItems = 2
    check("上限：调小后立刻裁剪", s.items.filter { !$0.pinned }.count == 2 && s.items.count == 3)
    let img = s.add(.image(png: makePNG(4, 4, gray: 0.1), width: 4, height: 4), now: at(20))
    let imgPath = s.imageURL(for: img)!.path
    s.add(.text("x"), now: at(21)); s.add(.text("y"), now: at(22))
    check("上限：被挤掉的图片文件一并删除", !fm.fileExists(atPath: imgPath))
}

// ── 搜索 ──
do {
    let s = HistoryStore(dir: freshDir("search"), maxItems: 50)
    s.add(.text("Hello World，你好世界"), appName: "Safari", now: at(1))
    s.add(.text("git commit -m 'fix'"), appName: "Ghostty", now: at(2))
    s.add(.files(["/Users/x/Documents/报告 2026.pdf", "/Users/x/Documents/b.png"]), appName: "访达", now: at(3))
    s.add(.image(png: makePNG(8, 6, gray: 0.5), width: 8, height: 6), appName: "预览", now: at(4))
    check("搜索：空关键词返回全部", s.search("  ").count == 4)
    check("搜索：不分大小写", s.search("hello").count == 1 && s.search("WORLD").count == 1)
    check("搜索：中文", s.search("你好").first?.text?.hasPrefix("Hello") == true)
    check("搜索：多个词都要出现", s.search("git fix").count == 1 && s.search("git 你好").isEmpty)
    check("搜索：文件名", s.search("报告").first?.kind == .files)
    check("搜索：按来源 app", s.search("ghostty").count == 1)
    check("搜索：“图片”能找到图片", s.search("图片").first?.kind == .image)
    check("搜索：全角半角不分", s.search("ｇｉｔ").count == 1)
    check("搜索：找不到返回空", s.search("不存在的词zzz").isEmpty)
}

// ── 固定、删除、清空 ──
do {
    let s = HistoryStore(dir: freshDir("pin"), maxItems: 50)
    let a = s.add(.text("A"), now: at(1))
    let b = s.add(.text("B"), now: at(2))
    let c = s.add(.text("C"), now: at(3))
    s.togglePin(a.id)
    check("固定：固定的排到最上", s.ordered().map(\.text) == ["A", "C", "B"])
    s.togglePin(a.id)
    check("固定：取消后回到时间顺序", s.ordered().map(\.text) == ["C", "B", "A"])
    s.touch(a.id, now: at(4))
    check("使用过的条目挪到最上", s.ordered().map(\.text) == ["A", "C", "B"])
    s.delete(b.id)
    check("删除：单条", s.ordered().map(\.text) == ["A", "C"])
    let img = s.add(.image(png: makePNG(4, 4, gray: 0.9), width: 4, height: 4), now: at(5))
    let p = s.imageURL(for: img)!.path
    check("图片：存成文件", fm.fileExists(atPath: p))
    s.delete(img.id)
    check("删除：图片文件一并删除", !fm.fileExists(atPath: p))
    s.togglePin(c.id)
    s.clear()
    check("清空：默认保留固定的", s.items.map(\.text) == ["C"])
    s.clear(includePinned: true)
    check("清空：连固定的一起", s.items.isEmpty)
}

// ── 重启后恢复 ──
do {
    let dir = freshDir("restart")
    var pinnedID = "", imgID = ""
    do {
        let s = HistoryStore(dir: dir, maxItems: 50)
        s.add(.text("第一条\n带换行"), app: "com.apple.Safari", appName: "Safari", now: at(1))
        pinnedID = s.add(.text("常用地址"), now: at(2)).id
        s.togglePin(pinnedID)
        s.add(.files(["/tmp/a.txt", "/tmp/b.txt"]), now: at(3))
        imgID = s.add(.image(png: makePNG(8, 6, gray: 0.3), width: 8, height: 6), now: at(4)).id
    }
    let s2 = HistoryStore(dir: dir, maxItems: 50)
    check("恢复：条数一致", s2.items.count == 4)
    check("恢复：顺序一致", s2.ordered().map(\.kind) == [.text, .image, .files, .text])
    check("恢复：固定状态还在", s2.items.first { $0.id == pinnedID }?.pinned == true)
    check("恢复：文字原样（含换行）", s2.items.last?.text == "第一条\n带换行" && s2.items.last?.appName == "Safari")
    check("恢复：文件列表还在", s2.items.first { $0.kind == .files }?.files == ["/tmp/a.txt", "/tmp/b.txt"])
    let img = s2.items.first { $0.id == imgID }
    check("恢复：图片还在", img.flatMap { s2.imageURL(for: $0) }.map { fm.fileExists(atPath: $0.path) } == true && img?.width == 8)
    let perm = (try? fm.attributesOfItem(atPath: s2.file.path)[.posixPermissions] as? Int) ?? 0
    check("数据文件只有本人可读（600）", perm == 0o600)
    // 图片文件被外部删掉时，对应条目在下次启动时丢弃，不会崩
    try? fm.removeItem(at: s2.imageURL(for: img!)!)
    check("恢复：图片丢失的条目被丢弃", HistoryStore(dir: dir, maxItems: 50).items.count == 3)
    // 历史文件损坏时当作空历史
    try? Data("not json".utf8).write(to: s2.file)
    check("恢复：历史文件损坏时不崩", HistoryStore(dir: dir, maxItems: 50).items.isEmpty)
}

// ── 设置 ──
do {
    let dir = freshDir("prefs")
    var p = PrefsStore.load(from: dir)
    check("设置：默认上限 200、快捷键 ⌥⌘C", p.maxItems == 200 && p.hotKey == .default && p.hotKey.keyCode == 8 && p.hotKey.modifiers == (HotKeySpec.cmd | HotKeySpec.option))
    check("设置：默认排除 1Password", p.isExcluded("com.1password.1password") && p.isExcluded("com.agilebits.onepassword7"))
    check("设置：普通 app 不排除", !p.isExcluded("com.apple.Safari") && !p.isExcluded(nil))
    p.maxItems = 500
    p.excluded.append(ExcludedApp(bundleID: "com.example.Bank", name: "银行"))
    p.hotKey = HotKeySpec(keyCode: 8, modifiers: HotKeySpec.control | HotKeySpec.option, display: "⌃⌥C")
    PrefsStore.save(p, to: dir)
    check("设置：保存后能读回", PrefsStore.load(from: dir) == p)
    try? Data(#"{"maxItems": 30}"#.utf8).write(to: PrefsStore.url(in: dir))
    let old = PrefsStore.load(from: dir)
    check("设置：缺字段时用默认值", old.maxItems == 30 && old.hotKey == .default && old.isExcluded("com.1password.1password"))
}

// ── 真的走一遍剪贴板（用私有的命名剪贴板，不动你正在用的那个）──
do {
    let pb = NSPasteboard(name: NSPasteboard.Name("ch-selftest-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    let s = HistoryStore(dir: freshDir("pasteboard"), maxItems: 50)
    var prefs = Prefs()
    prefs.excluded.append(ExcludedApp(bundleID: "com.example.Secret", name: "机密"))
    let m = ClipboardMonitor(pasteboard: pb, store: s, prefs: prefs)

    check("监听：没变化时不记录", m.poll(app: nil, appName: nil) == .unchanged)

    pb.clearContents(); pb.setString("普通文字", forType: .string)
    if case .stored = m.poll(app: "com.apple.Safari", appName: "Safari") { check("监听：记录文字", s.items.first?.text == "普通文字") }
    else { check("监听：记录文字", false) }
    check("监听：同一次拷贝不重复记", m.poll(app: nil, appName: nil) == .unchanged && s.items.count == 1)

    pb.clearContents(); pb.setString("普通文字", forType: .string)
    _ = m.poll(app: "com.apple.Notes", appName: "备忘录")
    check("监听：再拷一次同样内容不新增", s.items.count == 1 && s.items.first?.appName == "备忘录")

    pb.clearContents()
    pb.declareTypes([.string, NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")], owner: nil)
    pb.setString("hunter2-密码", forType: .string)
    check("隐私：跳过 ConcealedType（密码）", m.poll(app: "com.apple.Safari", appName: "Safari") == .skipped(.hidden))

    pb.clearContents()
    pb.declareTypes([.string, NSPasteboard.PasteboardType("org.nspasteboard.TransientType")], owner: nil)
    pb.setString("临时内容", forType: .string)
    check("隐私：跳过 TransientType（临时）", m.poll(app: "com.apple.Safari", appName: "Safari") == .skipped(.hidden))

    pb.clearContents(); pb.setString("来自 1Password", forType: .string)
    check("隐私：跳过默认排除的 1Password", m.poll(app: "com.1password.1password", appName: "1Password") == .skipped(.excludedApp))

    pb.clearContents(); pb.setString("来自机密 app", forType: .string)
    check("隐私：跳过自己添加的排除 app", m.poll(app: "com.example.Secret", appName: "机密") == .skipped(.excludedApp))
    check("隐私：以上内容都没进历史", s.items.count == 1 && !s.items.contains { ($0.text ?? "").contains("密码") || ($0.text ?? "").contains("1Password") })

    m.paused = true
    pb.clearContents(); pb.setString("暂停期间", forType: .string)
    check("暂停记录时不记", m.poll(app: nil, appName: nil) == .skipped(.paused) && s.items.count == 1)
    m.paused = false
    check("恢复记录后不会补记暂停期间的内容", m.poll(app: nil, appName: nil) == .unchanged)

    pb.clearContents(); pb.setString("   \n  ", forType: .string)
    check("监听：纯空白不记", m.poll(app: nil, appName: nil) == .skipped(.empty))

    // 图片
    let png = makePNG(12, 9, gray: 0.6)
    pb.clearContents(); pb.setData(png, forType: .png)
    _ = m.poll(app: "com.apple.Preview", appName: "预览")
    let img = s.items.first
    check("监听：记录图片（含尺寸）", img?.kind == .image && img?.width == 12 && img?.height == 9)

    // 只有 TIFF 的图片（很多 app 这样拷图）
    let tiff = NSBitmapImageRep(data: makePNG(5, 7, gray: 0.2))!.tiffRepresentation!
    pb.clearContents(); pb.setData(tiff, forType: .tiff)
    _ = m.poll(app: nil, appName: nil)
    check("监听：TIFF 图片也能记", s.items.first?.kind == .image && s.items.first?.width == 5)

    // 文件
    let f1 = root.appendingPathComponent("样例 文件.txt"), f2 = root.appendingPathComponent("b.txt")
    try? Data("1".utf8).write(to: f1); try? Data("2".utf8).write(to: f2)
    pb.clearContents(); pb.writeObjects([f1 as NSURL, f2 as NSURL])
    _ = m.poll(app: "com.apple.finder", appName: "访达")
    let fileItem = s.items.first
    check("监听：记录文件", fileItem?.kind == .files && fileItem?.files?.map { ($0 as NSString).lastPathComponent } == ["样例 文件.txt", "b.txt"])
    check("文件条目标题显示文件名", fileItem?.title == "样例 文件.txt 等 2 个文件")

    // 放回剪贴板
    let textItem = s.items.first { $0.kind == .text }!
    check("取用：文字放回剪贴板", Capture.write(textItem, store: s, to: pb) && pb.string(forType: .string) == "普通文字")
    m.sync()
    check("取用：自己写回的内容不会被再记一遍", m.poll(app: nil, appName: nil) == .unchanged)

    let before = s.items.count
    check("取用：图片放回剪贴板", Capture.write(img!, store: s, to: pb) && pb.data(forType: .png) == png && pb.data(forType: .tiff) != nil)
    _ = m.poll(app: nil, appName: nil)
    check("取用：放回的图片即使被再读到也不会多出一条", s.items.count == before)

    check("取用：文件放回剪贴板", Capture.write(fileItem!, store: s, to: pb)
          && (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.map(\.lastPathComponent) == ["样例 文件.txt", "b.txt"])

    // 长文字
    let long = String(repeating: "很长的文字 ", count: 2000)
    pb.clearContents(); pb.setString(long, forType: .string)
    _ = m.poll(app: nil, appName: nil)
    check("长文字：完整保存，显示时截断", s.items.first?.text == long && (s.items.first?.title.count ?? 9999) <= 300)

    // 语义徽标分类
    let badgeStore = HistoryStore(dir: freshDir("badges"), maxItems: 20)
    check("语义识别：#HEX 色值", badgeStore.add(.text("#34a77a")).textBadge == .color("34A77A"))
    check("语义识别：短 #RGB 色值", badgeStore.add(.text("#f80")).textBadge == .color("FF8800"))
    check("语义识别：网址链接", badgeStore.add(.text("https://sspai.com/")).textBadge == .link)
    check("语义识别：代码与命令", badgeStore.add(.text("git status -s")).textBadge == .code)
    check("语义识别：普通文字", badgeStore.add(.text("今天天气不错")).textBadge == .plain)
}

print(failures == 0 ? "\n全部通过" : "\n有 \(failures) 项没通过")
exit(failures == 0 ? 0 : 1)
