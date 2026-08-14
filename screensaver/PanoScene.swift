import SceneKit
import AppKit

/// 360° 球面场景：等距全景图贴球内壁，相机在球心，按设定速度缓慢水平旋转。
///
/// 渲染原理与网页版 Photo Sphere Viewer 一致，只是用原生 SceneKit 实现：
/// 相机不动，旋转的是相机自身的朝向（经度递增），画面即表现为视角水平平移。
final class PanoScene: NSObject, SCNSceneRendererDelegate {

    let scene: SCNScene
    let cameraNode: SCNNode

    /// 旋转速度，单位：度/秒。
    var speedDegPerSec: Double = 6

    /// 旋转方向：1 = 顺时针（默认），-1 = 逆时针。
    var direction: Double = 1

    private var lastFrameTime: TimeInterval?

    /// 贴图方向修正开关。等距图贴球内壁常出现水平镜像/上下颠倒，
    /// 用 tools/orient_test + 合成等距图程序化校准（此环境无法用视觉核对）。
    static var flipU: Bool = true
    static var flipV: Bool = false

    /// 由配置/菜单设定的基准俯仰角（度，负 = 微俯）。
    var basePitchDeg: Double = -6

    /// 目标视野（度，由 setFov 设定；渲染端平滑逼近）。
    private var targetFov: CGFloat = 85

    /// 参数切换（视角/视野）的平滑过渡状态——每帧指数逼近目标，切换丝滑不跳变。
    private var displayPitchDeg: Double = -6
    private var displayFov: CGFloat = 85
    private let uiSmoothAlpha: Double = 0.25   // 约 4-5 帧（~80ms）完成过渡

    /// 自动旋转累计经度（弧度）。
    private var baseLongitudeRad: Double = 0

    /// 每帧读 PanoControl 的共享内存倾斜数据（60Hz）。
    private let sensor = SensorReader()

    /// 指数低通滤波状态：抑制加速度计噪声与手部晃动，保证画面丝滑。
    private var smoothPitch: Double = 0
    private var smoothYaw: Double = 0
    private var hasSmooth = false
    private let smoothAlpha = 0.15

    init(image: NSImage, fov: CGFloat = 85, pitchDeg: Double = -6) {
        scene = SCNScene()

        // 球体：半径取大，相机在球心，看到的是球内壁
        let sphere = SCNSphere(radius: 50)
        sphere.segmentCount = 96
        let mat = SCNMaterial()
        mat.isDoubleSided = true
        mat.diffuse.contents = image
        var t = SCNMatrix4Identity
        t = SCNMatrix4Mult(t, SCNMatrix4MakeScale(PanoScene.flipU ? -1 : 1, 1, 1))
        t = SCNMatrix4Mult(t, SCNMatrix4MakeScale(1, PanoScene.flipV ? -1 : 1, 1))
        mat.diffuse.contentsTransform = t
        mat.diffuse.wrapS = .repeat
        mat.diffuse.wrapT = .repeat
        sphere.materials = [mat]
        scene.rootNode.addChildNode(SCNNode(geometry: sphere))

        let cam = SCNCamera()
        cam.fieldOfView = fov
        cameraNode = SCNNode()
        cameraNode.camera = cam
        cameraNode.position = SCNVector3Zero
        cameraNode.eulerAngles.x = CGFloat(pitchDeg) * .pi / 180   // 略向下俯，增加临场感
        scene.rootNode.addChildNode(cameraNode)

        // 初始化平滑状态，避免首帧跳变
        basePitchDeg = pitchDeg
        displayPitchDeg = pitchDeg
        targetFov = fov
        displayFov = fov
    }

    // MARK: - SCNSceneRendererDelegate

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        guard let last = lastFrameTime else {
            lastFrameTime = time
            return
        }
        lastFrameTime = time

        let dt = time - last
        // 暂停后恢复时 dt 会很大，跳过这一帧避免视角跳变
        if dt > 0.5 { return }
        if dt <= 0 { return }

        // 自动旋转：累计经度
        let rad = speedDegPerSec * direction * dt * .pi / 180
        baseLongitudeRad += rad

        // 每帧叠加设备姿态（60Hz 天然同步）：
        //   pitch：抬起一侧 = 正 → 相机俯视（x 更负）
        //   yaw：水平左转 = 正 → 相机向左偏航
        // 先过指数低通，滤掉传感器噪声/手抖。
        let (sp, sy) = sensor.read()
        if !hasSmooth {
            smoothPitch = sp
            smoothYaw = sy
            hasSmooth = true
        } else {
            smoothPitch += smoothAlpha * (sp - smoothPitch)
            smoothYaw += smoothAlpha * (sy - smoothYaw)
        }
        // 参数过渡：菜单改「垂直视角/视野」时平滑逼近目标（约 80ms），不跳变
        displayPitchDeg += uiSmoothAlpha * (basePitchDeg - displayPitchDeg)
        displayFov += CGFloat(uiSmoothAlpha) * (targetFov - displayFov)

        cameraNode.eulerAngles.x = CGFloat(displayPitchDeg - smoothPitch) * .pi / 180
        cameraNode.eulerAngles.y = CGFloat(baseLongitudeRad) + CGFloat(smoothYaw) * .pi / 180
        cameraNode.camera?.fieldOfView = displayFov
    }

    /// 把相机经度设为固定值（供离屏预览测试用）。
    func setLongitude(_ degrees: Double) {
        baseLongitudeRad = degrees * .pi / 180
    }

    /// 垂直视角（俯仰角，负值向下俯视）。只改基准值，渲染回调里再叠加设备倾斜。
    func setPitchDeg(_ degrees: Double) {
        basePitchDeg = degrees
    }

    /// 视野（FOV，值越大越广角）。只设目标值，渲染回调里平滑过渡。
    func setFov(_ fov: CGFloat) {
        targetFov = fov
    }

    /// 运行时替换全景图纹理（「选择壁纸」热切换，无需重建屏保）。
    func updateTexture(_ image: NSImage) {
        guard let sphereNode = scene.rootNode.childNodes.first,
              let sphere = sphereNode.geometry as? SCNSphere,
              let mat = sphere.materials.first else { return }
        mat.diffuse.contents = image
    }
}
