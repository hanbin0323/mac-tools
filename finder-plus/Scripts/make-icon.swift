import AppKit

// 画 App 图标：蓝色圆角方块 + 白色文件夹 + 右下角加号徽标。
// 用法: make-icon 输出.png 边长

let out = CommandLine.arguments[1]
let size = CGFloat(Double(CommandLine.arguments[2])!)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let s = size / 1024

let plate = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s),
                         xRadius: 186 * s, yRadius: 186 * s)
NSGradient(colors: [NSColor(srgbRed: 0.36, green: 0.66, blue: 0.98, alpha: 1),
                    NSColor(srgbRed: 0.13, green: 0.40, blue: 0.86, alpha: 1)])!.draw(in: plate, angle: -90)

// 文件夹：后面的标签页 + 前面的主体
NSColor(white: 1, alpha: 0.78).setFill()
NSBezierPath(roundedRect: NSRect(x: 236 * s, y: 560 * s, width: 250 * s, height: 150 * s),
             xRadius: 40 * s, yRadius: 40 * s).fill()
NSBezierPath(roundedRect: NSRect(x: 236 * s, y: 520 * s, width: 552 * s, height: 130 * s),
             xRadius: 40 * s, yRadius: 40 * s).fill()
NSColor.white.setFill()
NSBezierPath(roundedRect: NSRect(x: 236 * s, y: 318 * s, width: 552 * s, height: 300 * s),
             xRadius: 46 * s, yRadius: 46 * s).fill()

// 徽标
let badge = NSRect(x: 596 * s, y: 196 * s, width: 264 * s, height: 264 * s)
NSColor(srgbRed: 0.13, green: 0.40, blue: 0.86, alpha: 1).setFill()
NSBezierPath(ovalIn: badge.insetBy(dx: -16 * s, dy: -16 * s)).fill()
NSColor(srgbRed: 1.0, green: 0.76, blue: 0.24, alpha: 1).setFill()
NSBezierPath(ovalIn: badge).fill()
NSColor(srgbRed: 0.24, green: 0.17, blue: 0.02, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: badge.midX - 76 * s, y: badge.midY - 17 * s, width: 152 * s, height: 34 * s),
             xRadius: 17 * s, yRadius: 17 * s).fill()
NSBezierPath(roundedRect: NSRect(x: badge.midX - 17 * s, y: badge.midY - 76 * s, width: 34 * s, height: 152 * s),
             xRadius: 17 * s, yRadius: 17 * s).fill()

NSGraphicsContext.current?.flushGraphics()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
