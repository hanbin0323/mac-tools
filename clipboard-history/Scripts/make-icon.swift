import AppKit

// 画 App 图标：紫色圆角方块 + 白色剪贴板 + 三行"历史记录"。
// 用法: make-icon 输出.png 边长

let out = CommandLine.arguments[1]
let size = CGFloat(Double(CommandLine.arguments[2])!)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let s = size / 1024
func rr(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x * s, y: y * s, width: w * s, height: h * s), xRadius: r * s, yRadius: r * s)
}

let top = NSColor(srgbRed: 0.56, green: 0.47, blue: 0.98, alpha: 1)
let bottom = NSColor(srgbRed: 0.33, green: 0.24, blue: 0.82, alpha: 1)
NSGradient(colors: [top, bottom])!.draw(in: rr(100, 100, 824, 824, 186), angle: -90)

// 剪贴板的板子
NSColor.white.setFill()
rr(272, 212, 480, 580, 60).fill()
// 夹子
bottom.setFill()
rr(392, 716, 240, 120, 44).fill()
NSColor.white.setFill()
rr(422, 746, 180, 60, 28).fill()
bottom.setFill()
rr(472, 762, 80, 28, 14).fill()

// 三行记录，第一行高亮
NSColor(srgbRed: 1.0, green: 0.76, blue: 0.24, alpha: 1).setFill()
rr(332, 572, 360, 64, 24).fill()
NSColor(srgbRed: 0.80, green: 0.78, blue: 0.93, alpha: 1).setFill()
rr(332, 462, 360, 64, 24).fill()
rr(332, 352, 250, 64, 24).fill()

NSGraphicsContext.current?.flushGraphics()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
