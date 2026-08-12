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

        let rad = CGFloat(speedDegPerSec * direction * dt) * .pi / 180
        cameraNode.eulerAngles.y += rad
    }

    /// 把相机经度设为固定值（供离屏预览测试用）。
    func setLongitude(_ degrees: Double) {
        cameraNode.eulerAngles.y = CGFloat(degrees) * .pi / 180
    }

    /// 垂直视角（俯仰角，负值向下俯视）。只改 x 分量，不影响水平旋转的 y 分量。
    func setPitchDeg(_ degrees: Double) {
        cameraNode.eulerAngles.x = CGFloat(degrees) * .pi / 180
    }

    /// 视野（FOV，值越大越广角）。
    func setFov(_ fov: CGFloat) {
        cameraNode.camera?.fieldOfView = fov
    }
}
