import Foundation

/// 共享内存传感器数据帧 —— 与 PanoControl 的 SensorWriter 布局严格一致（64 字节）。
struct SensorFrame {
    var magic: UInt32 = 0
    var seq: UInt32 = 0
    var pitchDeg: Double = 0       // 前后倾斜（俯仰）：抬起一侧 = 正
    var yawDeg: Double = 0         // 水平偏航（左右转向）：左转 = 正（陀螺仪 Z 轴积分）
    var pad: (UInt64, UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0, 0)
    static let magicValue: UInt32 = 0x504E4F53   // "SONP"
}

/// 读 PanoControl 写入的传感器共享内存（屏保沙箱容器 Data/tmp/pano_sensors.bin）。
/// 每渲染帧调用 read()，PanoControl 以 ~60Hz 更新，端到端即 60Hz、无文件 IO。
final class SensorReader {
    private let size = MemoryLayout<SensorFrame>.size
    private let path: String
    private var ptr: UnsafeMutableRawPointer?

    init() {
        path = FileManager.default.temporaryDirectory
            .appendingPathComponent("pano_sensors.bin").path
    }

    /// 读最新倾斜数据。共享内存未就绪（PanoControl 未启动/文件未创建）时返回 0，不崩溃。
    func read() -> (pitch: Double, yaw: Double) {
        if ptr == nil { tryMap() }
        guard let p = ptr else { return (0, 0) }
        let f = p.load(as: SensorFrame.self)
        guard f.magic == SensorFrame.magicValue else { return (0, 0) }
        return (f.pitchDeg, f.yawDeg)
    }

    private func tryMap() {
        // 仅当文件已存在且大小足够才 mmap（避免 mmap 短文件触发 SIGBUS）
        var st = stat()
        guard stat(path, &st) == 0, st.st_size >= size else { return }
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else { return }
        defer { close(fd) }
        let m = mmap(nil, size, PROT_READ, MAP_SHARED, fd, 0)
        if m != MAP_FAILED {
            ptr = m
        }
    }
}
