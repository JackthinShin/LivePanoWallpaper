import Foundation

/// 共享内存传感器数据帧 —— 与屏保 SensorReader 布局严格一致（64 字节）。
struct SensorFrame {
    var magic: UInt32 = 0
    var seq: UInt32 = 0
    var pitchDeg: Double = 0
    var yawDeg: Double = 0
    var pad: (UInt64, UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0, 0)
    static let magicValue: UInt32 = 0x504E4F53   // "SONP"
}

/// 把倾斜数据写入共享内存（屏保沙箱容器 Data/tmp/pano_sensors.bin），屏保每渲染帧读取。
/// 用 mmap 共享文件，写入即时对读端可见；屏保按 60fps 渲染读，无需任何轮询。
final class SensorWriter {
    private let size = MemoryLayout<SensorFrame>.size
    private let path: String
    private var ptr: UnsafeMutableRawPointer?

    /// - Parameter tmpDir: 屏保沙箱容器 Data/tmp 的绝对路径。
    init(tmpDir: String) {
        path = (tmpDir as NSString).appendingPathComponent("pano_sensors.bin")
    }

    /// 创建共享内存文件并映射（启动时预创建，保证屏保随时可读）。
    func ensure() {
        guard ptr == nil else { return }
        let fd = open(path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { return }
        defer { close(fd) }
        ftruncate(fd, off_t(size))
        guard let m = mmap(nil, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0),
              m != MAP_FAILED else { return }
        ptr = m
        var f = SensorFrame()
        f.magic = SensorFrame.magicValue
        m.storeBytes(of: f, as: SensorFrame.self)
        OSMemoryBarrier()
    }

    /// 写入最新姿态（度）。pitch：前后倾斜，抬起 = 正；yaw：水平偏航，左转 = 正。
    func write(pitch: Double, yaw: Double) {
        guard let p = ptr else { return }
        var f = p.load(as: SensorFrame.self)
        f.seq &+= 1
        f.pitchDeg = pitch
        f.yawDeg = yaw
        p.storeBytes(of: f, as: SensorFrame.self)
        OSMemoryBarrier()
    }

    /// 关闭倾斜跟随时的复位。
    func reset() {
        write(pitch: 0, yaw: 0)
    }
}
