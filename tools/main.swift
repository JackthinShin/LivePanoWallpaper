// 离屏预览工具：把全景场景渲染成 PNG，用于验证贴图方向与画面效果。
// 用法: swiftc -O tools/preview.swift PanoScene.swift Support.swift -o /tmp/preview && /tmp/preview [输出目录]
import Metal
import AppKit
import SceneKit

guard let url = resolveImageURL() else {
    print("找不到全景图"); exit(1)
}
guard let image = loadDownscaledImage(url: url, maxPixel: 4096) else {
    print("图片加载失败"); exit(1)
}
print("图片尺寸: \(Int(image.size.width))x\(Int(image.size.height))")

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/pano_preview"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

guard let device = MTLCreateSystemDefaultDevice() else {
    print("无 Metal 设备"); exit(1)
}
let renderer = SCNRenderer(device: device, options: nil)
let pano = PanoScene(image: image)
renderer.scene = pano.scene

// 渲染若干经度，检查画面方向与内容
for (_, lon) in [0.0, 90.0, 180.0, 270.0, 45.0].enumerated() {
    pano.setLongitude(lon)
    let size = CGSize(width: 1024, height: 512)
    let img = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .none)
    guard let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        print("lon=\(lon) 渲染失败"); continue
    }
    let path = "\(outDir)/lon_\(Int(lon)).png"
    try? png.write(to: URL(fileURLWithPath: path))
    print("已输出 \(path)")
}
