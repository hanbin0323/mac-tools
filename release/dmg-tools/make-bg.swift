import AppKit

// 画安装盘窗口的背景图（600×460 点）：深色渐变 + 一句提示 + 中间的箭头。
// 用法: make-bg 输出.png 倍数(1 或 2)

let out = CommandLine.arguments[1]
let scale = CGFloat(Double(CommandLine.arguments[2])!)
let W: CGFloat = 600, H: CGFloat = 460
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// 中等偏深的底色：访达在浅色和深色外观下的图标文字都看得清
NSGradient(colors: [NSColor(srgbRed: 0.36, green: 0.40, blue: 0.56, alpha: 1),
                    NSColor(srgbRed: 0.22, green: 0.24, blue: 0.38, alpha: 1)])!
    .draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -90)

func text(_ s: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat, top: CGFloat) {
    let p = NSMutableParagraphStyle()
    p.alignment = .center
    let a: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor(white: 1, alpha: alpha),
        .paragraphStyle: p,
    ]
    let h = size * 1.5
    (s as NSString).draw(in: NSRect(x: 0, y: H - top - h, width: W, height: h), withAttributes: a)
}
text("把左边的图标拖到右边的“应用程序”文件夹", size: 17, weight: .semibold, alpha: 0.95, top: 34)
text("装好后请先看一眼下面的“安装说明”", size: 12, weight: .regular, alpha: 0.7, top: 268)

// 箭头：图标中心在距顶 170 点的位置
let y = H - 170
NSColor(white: 1, alpha: 0.85).setStroke()
NSColor(white: 1, alpha: 0.85).setFill()
let shaft = NSBezierPath()
shaft.lineWidth = 6
shaft.lineCapStyle = .round
shaft.move(to: NSPoint(x: 258, y: y))
shaft.line(to: NSPoint(x: 330, y: y))
shaft.stroke()
let head = NSBezierPath()
head.move(to: NSPoint(x: 348, y: y))
head.line(to: NSPoint(x: 322, y: y + 16))
head.line(to: NSPoint(x: 322, y: y - 16))
head.close()
head.fill()

NSGraphicsContext.current?.flushGraphics()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
