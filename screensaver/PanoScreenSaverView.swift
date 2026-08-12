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
// 参数从 UserDefaults(com.livepano.screensaver) 读取（speed/direction/pitchDeg/fov），
// 运行时轮询 defaults 变化实时生效（`defaults write com.livepano.screensaver speed 15` 立即变快，无需重启）。
// 全景图从本 bundle 的 Resources/pano.jpg 加载（沙箱内可读）。

@objc(PanoScreenSaverView)
final class PanoScreenSaverView: ScreenSaverView {

    private static let defaultsKey = "com.livepano.screensaver"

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

        // 读参数（UserDefaults：本屏保自己的 domain）
        let d = UserDefaults(suiteName: PanoScreenSaverView.defaultsKey) ?? .standard
        applyParams(from: d)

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

        startParamsPolling(d)
    }

    /// 从 UserDefaults 读取参数并应用到 PanoScene。
    private func applyParams(from d: UserDefaults) {
        pano.speedDegPerSec = d.object(forKey: "speed") as? Double ?? 6.0
        pano.direction = (d.object(forKey: "direction") as? Double ?? 1.0) >= 0 ? 1 : -1
        pano.setPitchDeg(d.object(forKey: "pitchDeg") as? Double ?? -6.0)
        pano.setFov(d.object(forKey: "fov") as? CGFloat ?? 85)
    }

    /// 轮询 defaults 变化并实时应用（跨进程 `defaults write` 不会自动通知 UserDefaults 实例，轮询最可靠）。
    /// 0.5s 一次，开销可忽略；这样改参数立即生效，无需重启屏保。
    private func startParamsPolling(_ d: UserDefaults) {
        paramsTimer?.invalidate()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            d.synchronize()
            self.applyParams(from: d)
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
