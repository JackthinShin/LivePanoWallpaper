// 方向校准工具：对 flipU×flipV 的 4 种组合，各渲染 lon=0 与 lon=90 两帧。
// 用合成等距图检验：正确的组合应满足
//   帧顶部≈天(红)、底部≈地(蓝)、lon0 帧中心≈白条、lon90 帧中心≈黄条。
import Metal
import AppKit
import SceneKit

let imgPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/synth_pano.png"
let outRoot = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "/tmp/orient_out"
try? FileManager.default.createDirectory(atPath: outRoot, withIntermediateDirectories: true)

guard let image = loadDownscaledImage(url: URL(fileURLWithPath: imgPath), maxPixel: 2048) else {
    print("图片加载失败"); exit(1)
}
guard let device = MTLCreateSystemDefaultDevice() else {
    print("无 Metal 设备"); exit(1)
}

let combos: [(Bool, Bool)] = [(false, false), (true, false), (false, true), (true, true)]
for (fu, fv) in combos {
    PanoScene.flipU = fu
    PanoScene.flipV = fv
    let pano = PanoScene(image: image)
    let renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = pano.scene

    let dir = "\(outRoot)/u\(fu ? 1 : 0)v\(fv ? 1 : 0)"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

    for (lon, name) in [(0.0, "lon0"), (90.0, "lon90")] {
        pano.setLongitude(lon)
        let img = renderer.snapshot(atTime: 0, with: CGSize(width: 640, height: 320),
                                    antialiasingMode: .none)
        guard let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            print("u\(fu ? 1 : 0)v\(fv ? 1 : 0) \(name) 渲染失败")
            continue
        }
        try? png.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
    print("done u\(fu ? 1 : 0)v\(fv ? 1 : 0)")
}
