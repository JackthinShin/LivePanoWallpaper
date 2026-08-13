import Foundation
import IOKit
import IOKit.hid

/// 读取 Apple Silicon MacBook 内置 IMU（Bosch BMI286）——加速度计 + 陀螺仪。
///
/// 通过 IOKit HID 访问未文档化的传感器接口（社区验证方案 olvvier/apple-silicon-accelerometer）：
/// 1. 对每个 `AppleSPUHIDDriver` 服务写三个 IORegistry 属性唤醒传感器：
///    `SensorPropertyReportingState=1` / `SensorPropertyPowerState=1` / `ReportInterval=1000`(µs)
/// 2. 打开 `AppleSPUHIDDevice` 下的传感器 HID 设备：
///    usage 3 = 加速度计，usage 9 = 陀螺仪（vendor usage page 0xFF00）
/// 3. 报告 22 字节：x/y/z 为 int32 小端、偏移 6/10/14，除以 65536 得 g（加速度）或 °/s（角速度）
///
/// 加速度计静止时读数即重力矢量，用它计算屏幕倾斜角；陀螺仪给出实时角速度。
/// 轴约定（实测本机静止 z≈-1g）：z 沿屏幕长轴向下、x/y 为屏幕面内水平轴，
/// 前倾（屏幕朝下翻）= pitch 正，左倾 = roll 正。
///
/// 无官方 API（macOS 无 CoreMotion），属未文档化接口；社区多款上架 App（Haptyk/Knock/SlapMac）
/// 在用，但苹果更新驱动后可能失效。
final class TiltSensor {

    struct Sample {
        var x: Double = 0, y: Double = 0, z: Double = 0
    }

    /// 单个传感器通道（一个 HID 设备）。
    private final class Channel {
        let service: io_object_t
        var device: IOHIDDevice?
        var buffer = [UInt8](repeating: 0, count: 4096)
        private var latest = Sample()
        private let lock = NSLock()

        init(_ service: io_object_t) { self.service = service }

        var current: Sample {
            lock.lock(); defer { lock.unlock() }
            return latest
        }

        func set(_ s: Sample) {
            lock.lock(); latest = s; lock.unlock()
        }

        /// 22 字节报告：x/y/z 为 int32 小端，偏移 6/10/14，除以 65536。
        func handle(_ report: UnsafeMutablePointer<UInt8>, _ length: Int) {
            guard length >= 18 else { return }
            func i32(_ off: Int) -> Double {
                let p = report + off
                let v = Int32(p[0]) | Int32(p[1]) << 8 | Int32(p[2]) << 16 | Int32(p[3]) << 24
                return Double(v) / 65536.0
            }
            set(Sample(x: i32(6), y: i32(10), z: i32(14)))
        }
    }

    private var accelChan: Channel?
    private var gyroChan: Channel?

    private(set) var isRunning = false

    /// 打开失败原因（便于诊断）。
    private(set) var lastError = ""

    func stop() {
        for ch in [accelChan, gyroChan].compactMap({ $0 }) {
            if let d = ch.device {
                IOHIDDeviceClose(d, IOOptionBits(kIOHIDOptionsTypeNone))
            }
            ch.device = nil
        }
        accelChan = nil
        gyroChan = nil
        isRunning = false
    }

    /// 唤醒 SPU 驱动并打开加速度计 + 陀螺仪。回调跑在主线程 run loop。
    @discardableResult
    func start() -> Bool {
        guard !isRunning else { return true }
        wakeDriver()
        accelChan = openChannel(usage: 3)
        gyroChan = openChannel(usage: 9)
        guard accelChan != nil || gyroChan != nil else {
            lastError = "找不到可打开的加速度计/陀螺仪设备"
            return false
        }
        if accelChan == nil { lastError = "注意：加速度计未打开" }
        if gyroChan == nil { lastError = "注意：陀螺仪未打开" }
        isRunning = true
        return true
    }

    // MARK: - 读数

    /// 最新加速度（g）。静止时即重力矢量（竖直 ≈ 1）。
    var accelSample: Sample { accelChan?.current ?? Sample() }

    /// 最新角速度（°/s）。
    var gyroSample: Sample { gyroChan?.current ?? Sample() }

    /// 前后倾斜角（度）。**前端抬起 = 正**（屏幕朝上仰），后部抬起 = 负。
    ///
    /// 轴映射（实测：笔记本前端抬起 → accY 增大，故 Y = 底座前后方向）：
    /// Y = 底座前后、X = 底座左右、Z = 垂直底座。
    var pitchDeg: Double {
        let a = accelSample
        let g = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
        guard g > 0.05 else { return 0 }
        return atan2(a.y, -a.z) * 180 / .pi
    }

    /// 侧倾角（度）。右侧抬起 = 正，左侧抬起 = 负（基于 X = 左右轴的约定）。
    var rollDeg: Double {
        let a = accelSample
        let g = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
        guard g > 0.05 else { return 0 }
        return atan2(a.x, -a.z) * 180 / .pi
    }

    // MARK: - IOKit

    private func wakeDriver() {
        guard let match = IOServiceMatching("AppleSPUHIDDriver") else { return }
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, match, &it) == kIOReturnSuccess else { return }
        defer { IOObjectRelease(it) }
        let pairs: [(CFString, Int)] = [
            ("SensorPropertyReportingState" as CFString, 1),
            ("SensorPropertyPowerState" as CFString, 1),
            ("ReportInterval" as CFString, 1000),
        ]
        while true {
            let svc = IOIteratorNext(it)
            if svc == 0 { break }
            for (key, value) in pairs {
                _ = IORegistryEntrySetCFProperty(svc, key, NSNumber(value: value) as CFTypeRef)
            }
            IOObjectRelease(svc)
        }
    }

    /// 按 usage 打开对应传感器设备（3=加速度计，9=陀螺仪）。
    private func openChannel(usage: Int) -> Channel? {
        guard let match = IOServiceMatching("AppleSPUHIDDevice") else { return nil }
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, match, &it) == kIOReturnSuccess else { return nil }
        defer { IOObjectRelease(it) }
        while true {
            let svc = IOIteratorNext(it)
            if svc == 0 { break }
            defer { IOObjectRelease(svc) }
            guard let dev = IOHIDDeviceCreate(kCFAllocatorDefault, svc) else { continue }
            let up = IOHIDDeviceGetProperty(dev, kIOHIDPrimaryUsagePageKey as CFString) as? Int ?? 0
            let u = IOHIDDeviceGetProperty(dev, kIOHIDPrimaryUsageKey as CFString) as? Int ?? 0
            guard up == 0xFF00, u == usage else { continue }
            guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
                continue
            }
            let ch = Channel(svc)
            ch.device = dev
            let ctx = Unmanaged.passUnretained(ch).toOpaque()
            IOHIDDeviceRegisterInputReportCallback(dev, &ch.buffer, 4096, { ctx, _, _, _, _, report, len in
                let ch = Unmanaged<Channel>.fromOpaque(ctx!).takeUnretainedValue()
                ch.handle(report, len)
            }, ctx)
            IOHIDDeviceScheduleWithRunLoop(dev, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            return ch
        }
        return nil
    }
}

