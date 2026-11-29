import Foundation

// 命令行测试工具：不经过访达，直接测文件操作。
//   fp-cli selftest <一个空的临时文件夹>

let args = Array(CommandLine.arguments.dropFirst())
// fp-cli sooty-probe：用一个不存在的路径试 Sooty 的接口，不会往素材库里加东西。
if args.first == "sooty-probe" {
    let done = DispatchSemaphore(value: 0)
    Task {
        do {
            let o = try await Sooty.importFiles([URL(fileURLWithPath: "/nonexistent/finderplus-probe.png")])
            print("接口可用：added=\(o.added) failed=\(o.failed) \(o.errors.first ?? "")")
        } catch Sooty.Problem.notRunning {
            print("Sooty 没有在运行")
        } catch {
            print("失败：\(error)")
        }
        done.signal()
    }
    done.wait()
    exit(0)
}
guard args.count == 2, args[0] == "selftest" else {
    print("用法: fp-cli selftest <临时文件夹> | fp-cli sooty-probe")
    exit(2)
}
let root = URL(fileURLWithPath: args[1], isDirectory: true)
let fm = FileManager.default
var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "✓ " : "✗ ") + name)
    if !ok { failures += 1 }
}
func ls(_ u: URL) -> [String] { ((try? fm.contentsOfDirectory(atPath: u.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted() }

let a = root.appendingPathComponent("A", isDirectory: true)
let b = root.appendingPathComponent("B", isDirectory: true)
try? fm.createDirectory(at: a, withIntermediateDirectories: true)
try? fm.createDirectory(at: b, withIntermediateDirectories: true)

// 新建文件
let templates = Actions.templates()
check("有默认模板", templates.map(\.lastPathComponent).contains("文本文件.txt"))
if let txt = templates.first(where: { $0.pathExtension == "txt" }) {
    let f1 = try? Actions.newFile(from: txt, in: a)
    let f2 = try? Actions.newFile(from: txt, in: a)
    check("新建 未命名.txt", f1?.lastPathComponent == "未命名.txt")
    check("重名时变成 未命名 2.txt", f2?.lastPathComponent == "未命名 2.txt")
}

// 拷贝路径
let home = Paths.realHome
let sample = [URL(fileURLWithPath: home + "/Documents/it's a.txt")]
check("完整路径", Actions.pathText(sample, style: .full) == home + "/Documents/it's a.txt")
check("~ 路径", Actions.pathText(sample, style: .tilde) == "~/Documents/it's a.txt")
check("名称", Actions.pathText(sample, style: .name) == "it's a.txt")
check("终端路径带转义", Actions.pathText(sample, style: .shell) == "'" + home + "/Documents/it'\\''s a.txt'")

// 剪切 / 粘贴
let src = a.appendingPathComponent("未命名.txt")
fm.createFile(atPath: b.appendingPathComponent("未命名.txt").path, contents: Data("已有".utf8))
Actions.setCut([src])
check("记住了剪切的文件", Actions.cutItems().count == 1)
let moved = try? Actions.paste(into: b)
check("移过去且不覆盖同名文件", moved?.first?.lastPathComponent == "未命名 2.txt" && ls(b) == ["未命名 2.txt", "未命名.txt"])
check("原来的同名文件内容没变", (try? String(contentsOf: b.appendingPathComponent("未命名.txt"), encoding: .utf8)) == "已有")
check("源文件夹里已经没有了", !ls(a).contains("未命名.txt"))
check("粘贴后清空剪切记录", Actions.cutItems().isEmpty)

// 不能把文件夹移进自己里面
let inner = a.appendingPathComponent("inner", isDirectory: true)
try? fm.createDirectory(at: inner, withIntermediateDirectories: true)
Actions.setCut([a])
var refused = false
do { _ = try Actions.paste(into: inner) } catch { refused = true }
check("拒绝把文件夹移进它自己里面", refused && fm.fileExists(atPath: a.path))

// 图片
import CoreGraphics
import ImageIO
func makePNG(_ url: URL, _ w: Int, _ h: Int) {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: 0, y: 0, width: w, height: h))
    try? Images.write(ctx.makeImage()!, to: url, format: .png)
}
let img = root.appendingPathComponent("图 标.png")
makePNG(img, 1200, 900)
func size(_ u: URL?) -> String { u.flatMap { Images.pixelSize($0) }.map { "\($0.width)x\($0.height)" } ?? "-" }
check("读尺寸", Images.sizeText([img]) == "1200×900")
for f in Images.Format.allCases where f != .png {
    let out = try? Images.convert(img, to: f)
    check("转为 \(f.name)", out?.pathExtension == f.ext && size(out) == "1200x900")
}
check("缩小到 50%", size(try? Images.resize(img, .percent(50))) == "600x450")
check("长边缩到 512", size(try? Images.resize(img, .maxSide(512))) == "512x384")
var tooSmall = false
do { _ = try Images.resize(img, .maxSide(2048)) } catch { tooSmall = true }
check("比目标小的图不放大", tooSmall)
let scales = (try? Images.exportScales(img)) ?? []
check("导出 @1x @2x @3x", scales.map { $0.lastPathComponent } == ["图 标@1x.png", "图 标@2x.png", "图 标@3x.png"]
      && scales.map { size($0) } == ["400x300", "800x600", "1200x900"])
let icns = try? Images.makeICNS(img)
let icnsCount = icns.flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }.map { CGImageSourceGetCount($0) } ?? 0
check("生成 icns（\(icnsCount) 个尺寸）", icnsCount >= 5)
let b64 = try? Images.base64(img, dataURI: true)
check("Data URI", b64?.hasPrefix("data:image/png;base64,iVBOR") == true)
check("转换不覆盖已有文件", ((try? Images.convert(img, to: .jpg))?.lastPathComponent) == "图 标 2.jpg")

print(failures == 0 ? "全部通过" : "\(failures) 项失败")
exit(failures == 0 ? 0 : 1)
