import AppKit
import SceneKit
import ScreenSaver
import ImageIO
import Metal

// 全景壁纸屏保（SceneKit 球面渲染版）
//
// 通过系统「屏保作为壁纸」机制渲染到桌面壁纸层，系统信任、不会被台前调度 Event Shield 挡住。
// 球面渲染保持正确的全景投影（地平线弧度等）。
//
// 参数从沙箱容器内的配置文件读取（Data/tmp/pano_config.plist，speed/direction/pitchDeg/fov），
// 运行时轮询该文件变化实时生效。菜单栏工具（PanoControl）写同一文件。
//
// 为什么不用 UserDefaults/CFPreferences：本屏保被 legacyScreenSaver 以沙箱方式加载，
// 读不到 ~/Library/Preferences 里的全局偏好域（CFPreferencesCopyAppValue 一律返回 nil），
// 而沙箱容器内自己的临时目录可读写——这是验证过的唯一可靠参数通道。
//
// 全景图从本 bundle 的 Resources/pano.jpg 加载（沙箱内可读）。

@objc(PanoScreenSaverView)
final class PanoScreenSaverView: ScreenSaverView {

    /// 参数配置文件名（位于沙箱容器 Data/tmp/，NSTemporaryDirectory()）。
    private static let configFileName = "pano_config.plist"

    private let pano: PanoScene
    private let scnView: SCNView
    private var paramsTimer: Timer?

    override init?(frame frameRect: NSRect, isPreview: Bool) {
        let image = PanoScreenSaverView.loadImage()
        pano = PanoScene(image: image)
        scnView = SCNView(frame: NSRect(origin: .zero, size: frameRect.size))
        super.init(frame: frameRect, isPreview: isPreview)
        commonSetup()
    }

    required init?(coder: NSCoder) {
        let image = PanoScreenSaverView.loadImage()
        pano = PanoScene(image: image)
        scnView = SCNView(frame: .zero)
        super.init(coder: coder)
        commonSetup()
    }

    private func commonSetup() {
        // 诊断：屏保沙箱里 Metal（GPU 加速）是否可用——不可用则 SceneKit 走软件渲染，就是卡顿根因
        NSLog("PanoScreenSaver: Metal device available = \(MTLCreateSystemDefaultDevice() != nil)")

        // 读参数（CFPreferences 直读 cfprefsd，无进程缓存）
        applyParams()

        scnView.scene = pano.scene
        scnView.delegate = pano
        scnView.allowsCameraControl = false
        scnView.antialiasingMode = .none
        scnView.preferredFramesPerSecond = 60
        scnView.backgroundColor = .black
        scnView.isPlaying = true
        scnView.loops = true
        scnView.autoresizingMask = [.width, .height]
        scnView.frame = bounds
        addSubview(scnView)

        startParamsPolling()
    }

    /// 从沙箱容器配置文件读取参数并应用到 PanoScene。文件不存在/损坏时回落到默认值。
    /// 注：设备倾斜（tilt）不走这里——PanoScene 每帧直接从共享内存读，60Hz 实时。
    private func applyParams() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(PanoScreenSaverView.configFileName)
        var speed = 6.0, dir = 1.0, pitch = -6.0, fov = 85.0
        if let d = NSDictionary(contentsOf: url) {
            if let v = d["speed"] as? NSNumber { speed = v.doubleValue }
            if let v = d["direction"] as? NSNumber { dir = v.doubleValue }
            if let v = d["pitchDeg"] as? NSNumber { pitch = v.doubleValue }
            if let v = d["fov"] as? NSNumber { fov = v.doubleValue }
        }
        pano.speedDegPerSec = speed
        pano.direction = dir >= 0 ? 1 : -1
        pano.setPitchDeg(pitch)
        pano.setFov(CGFloat(fov))
    }

    /// 轮询配置文件变化并实时应用（0.1s 一次；倾斜跟随走共享内存，不受此频率限制）。
    private func startParamsPolling() {
        paramsTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.applyParams()
        }
        RunLoop.main.add(timer, forMode: .common)
        paramsTimer = timer
    }

    override func startAnimation() {
        super.startAnimation()
        scnView.isPlaying = true
    }

    override func stopAnimation() {
        super.stopAnimation()
        scnView.isPlaying = false
    }

    override func draw(_ rect: NSRect) {
        // 实际画面由子视图 SCNView 渲染，这里不画任何内容
    }

    // MARK: 图片加载

    private static func loadImage() -> NSImage {
        // 注意：.saver 被宿主加载时 Bundle.main 是宿主，必须用 Bundle(for:) 拿屏保 bundle
        if let url = Bundle(for: PanoScreenSaverView.self).url(forResource: "pano", withExtension: "jpg") {
            return loadDownscaledImage(from: url)
        }
        NSLog("PanoScreenSaver: 未找到 Resources/pano.jpg")
        return makeFallbackImage()
    }

    private static func loadDownscaledImage(from url: URL, maxDim: CGFloat = 8192) -> NSImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceThumbnailMaxPixelSize: NSNumber(value: Double(maxDim)),
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary) else {
            return makeFallbackImage()
        }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    /// 兜底：深红渐变（诊断用，能看出是兜底图）
    private static func makeFallbackImage() -> NSImage {
        let size = NSSize(width: 1024, height: 512)
        let img = NSImage(size: size)
        img.lockFocus()
        let grad = NSGradient(colors: [
            NSColor(calibratedRed: 0.55, green: 0.08, blue: 0.08, alpha: 1),
            NSColor(calibratedRed: 0.85, green: 0.25, blue: 0.10, alpha: 1),
        ])!
        grad.draw(in: NSRect(origin: .zero, size: size), angle: 90)
        img.unlockFocus()
        return img
    }
}
