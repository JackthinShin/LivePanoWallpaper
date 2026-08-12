import AppKit
import ImageIO

/// 定位全景图文件：先找 .app 包内资源，再回退到开发目录。
func resolveImageURL() -> URL? {
    let candidates: [URL] = [
        Bundle.main.url(forResource: "pano", withExtension: "jpg"),
        Bundle.main.url(forResource: "pano", withExtension: "jpeg"),
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("LivePanoWallpaper/Assets/pano.jpg"),
    ].compactMap { $0 }

    for url in candidates where FileManager.default.fileExists(atPath: url.path) {
        return url
    }
    return nil
}

/// 加载等距全景图并降采样到最长边 maxPixel。
/// 原图 14400×7200 直接进 GPU 纹理约需 415MB，降采样到 8192 后可接受且质量足够。
func loadDownscaledImage(url: URL, maxPixel: Int = 8192) -> NSImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
        NSLog("LivePanoWallpaper: 无法打开图片 \(url.path)")
        return nil
    }
    let opts: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixel,
    ]
    guard let cgImage = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
        NSLog("LivePanoWallpaper: 图片降采样失败")
        return nil
    }
    return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
}
