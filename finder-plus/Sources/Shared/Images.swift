import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers

/// 图片处理：转格式、缩小、导出多倍图、生成 icns、读尺寸、转 Base64。
/// 全部用系统自带的 ImageIO，结果写在原文件旁边，不覆盖已有文件。
enum Images {
    /// 能输出的格式。系统的 ImageIO 能读 WebP 但不能写，所以这里没有 WebP。
    enum Format: Int, CaseIterable {
        case png = 1, jpg = 2, heic = 3, avif = 4

        var ext: String {
            switch self {
            case .png: return "png"
            case .jpg: return "jpg"
            case .heic: return "heic"
            case .avif: return "avif"
            }
        }
        var uti: String {
            switch self {
            case .png: return "public.png"
            case .jpg: return "public.jpeg"
            case .heic: return "public.heic"
            case .avif: return "public.avif"
            }
        }
        var name: String { ext.uppercased() }
        /// 不支持透明的格式要先铺白底。
        var opaque: Bool { self == .jpg }

        static func of(_ url: URL) -> Format? {
            switch url.pathExtension.lowercased() {
            case "png": return .png
            case "jpg", "jpeg": return .jpg
            case "heic", "heif": return .heic
            case "avif": return .avif
            default: return nil
            }
        }
    }

    enum Resize {
        case percent(Int)       // 按比例
        case maxSide(Int)       // 长边不超过多少像素

        var label: String {
            switch self {
            case .percent(let p): return "\(p)%"
            case .maxSide(let s): return "\(s)"
            }
        }
    }

    private static let readable: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "webp", "tif", "tiff", "gif", "bmp", "avif", "icns", "ico", "jp2",
    ]

    static func isImage(_ url: URL) -> Bool { readable.contains(url.pathExtension.lowercased()) }

    static func fail(_ url: URL, _ why: String) -> Actions.Failure {
        Actions.Failure(description: "“\(url.lastPathComponent)”\(why)")
    }

    // MARK: 读

    /// 像素尺寸（已按拍摄方向摆正）。
    static func pixelSize(_ url: URL) -> (width: Int, height: Int)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        return orientation >= 5 ? (h, w) : (w, h)
    }

    /// 读出图片并摆正方向；`maxSide` 不为空时顺便缩小到长边不超过这个值。
    static func load(_ url: URL, maxSide: Int? = nil) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let size = pixelSize(url) else {
            throw fail(url, "不是能读的图片")
        }
        let longest = max(size.width, size.height)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxSide ?? longest, longest),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else {
            throw fail(url, "读取失败")
        }
        return image
    }

    // MARK: 写

    private static func flattened(_ image: CGImage) -> CGImage {
        guard let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(rect)
        ctx.draw(image, in: rect)
        return ctx.makeImage() ?? image
    }

    static func write(_ image: CGImage, to url: URL, format: Format) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, format.uti as CFString, 1, nil) else {
            throw fail(url, "不能输出为 \(format.name)")
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
        CGImageDestinationAddImage(dest, format.opaque ? flattened(image) : image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw fail(url, "写入失败") }
    }

    private static func stem(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent }
    private static func folder(_ url: URL) -> URL { url.deletingLastPathComponent() }

    // MARK: 操作

    /// 转成另一种格式：a.png → a.jpg
    @discardableResult
    static func convert(_ url: URL, to format: Format) throws -> URL {
        let image = try load(url)
        let out = Actions.freeURL(in: folder(url), name: "\(stem(url)).\(format.ext)")
        try write(image, to: out, format: format)
        return out
    }

    /// 缩小：a.png → a 50%.png / a 1024.png。格式不变（不能写的格式改存 PNG）。
    @discardableResult
    static func resize(_ url: URL, _ mode: Resize) throws -> URL {
        guard let size = pixelSize(url) else { throw fail(url, "不是能读的图片") }
        let longest = max(size.width, size.height)
        let target: Int
        switch mode {
        case .percent(let p): target = max(1, longest * p / 100)
        case .maxSide(let s): target = s
        }
        if target >= longest { throw fail(url, "已经不大于 \(mode.label)，不用缩小") }
        let image = try load(url, maxSide: target)
        let format = Format.of(url) ?? .png
        let out = Actions.freeURL(in: folder(url), name: "\(stem(url)) \(mode.label).\(format.ext)")
        try write(image, to: out, format: format)
        return out
    }

    /// 把原图当作 @3x，导出 @1x / @2x / @3x 三张。
    @discardableResult
    static func exportScales(_ url: URL) throws -> [URL] {
        guard let size = pixelSize(url) else { throw fail(url, "不是能读的图片") }
        let longest = max(size.width, size.height)
        var base = stem(url)
        if let r = base.range(of: #"@[123]x$"#, options: .regularExpression) { base.removeSubrange(r) }
        let format: Format = Format.of(url) == .jpg ? .jpg : .png
        var outs: [URL] = []
        for scale in 1...3 {
            let target = max(1, Int((Double(longest) * Double(scale) / 3).rounded()))
            let image = try load(url, maxSide: target)
            let out = Actions.freeURL(in: folder(url), name: "\(base)@\(scale)x.\(format.ext)")
            try write(image, to: out, format: format)
            outs.append(out)
        }
        return outs
    }

    /// 生成 macOS 图标文件。不是正方形的图会居中放进透明的正方形里。
    @discardableResult
    static func makeICNS(_ url: URL) throws -> URL {
        let source = try load(url, maxSide: 1024)
        let sizes = [16, 32, 64, 128, 256, 512, 1024]
        let out = Actions.freeURL(in: folder(url), name: "\(stem(url)).icns")
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, "com.apple.icns" as CFString, sizes.count, nil) else {
            throw fail(url, "不能输出为 icns")
        }
        for side in sizes {
            guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.interpolationQuality = .high
            let scale = Double(side) / Double(max(source.width, source.height))
            let w = Double(source.width) * scale, h = Double(source.height) * scale
            ctx.draw(source, in: CGRect(x: (Double(side) - w) / 2, y: (Double(side) - h) / 2, width: w, height: h))
            if let img = ctx.makeImage() { CGImageDestinationAddImage(dest, img, nil) }
        }
        guard CGImageDestinationFinalize(dest) else { throw fail(url, "生成 icns 失败") }
        return out
    }

    // MARK: 拷贝用的文字

    /// 一张图："1024×768"；多张："a.png 1024×768" 每行一张。
    static func sizeText(_ urls: [URL]) -> String {
        let lines = urls.compactMap { url -> String? in
            guard let s = pixelSize(url) else { return nil }
            return urls.count == 1 ? "\(s.width)×\(s.height)" : "\(url.lastPathComponent) \(s.width)×\(s.height)"
        }
        return lines.joined(separator: "\n")
    }

    /// `dataURI` 为 true 时带上 data:image/png;base64, 前缀，可以直接用在网页里。
    static func base64(_ url: URL, dataURI: Bool) throws -> String {
        let limit = 10_000_000
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > limit {
            throw fail(url, "超过 10 MB，转成 Base64 太长了")
        }
        guard let data = try? Data(contentsOf: url) else { throw fail(url, "读取失败") }
        let text = data.base64EncodedString()
        guard dataURI else { return text }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        return "data:\(mime);base64,\(text)"
    }
}
