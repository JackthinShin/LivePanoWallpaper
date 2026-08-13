import Foundation

// Apple Silicon MacBook 内置 IMU 实时监控工具（TiltSensor）
//
// 用法: gyro_monitor [采样秒数]    默认 10 秒
// 展示: 时间 / 前后倾斜角 pitch / 侧倾角 roll / 加速度计 3 轴(g) / 陀螺仪 3 轴(°/s)
// 静止时 pitch/roll 应 ≈ 0，加速度 z ≈ 1g；倾斜笔记本数字会实时变化。

let sensor = TiltSensor()

print("初始化 Apple Silicon IMU（唤醒 SPU 驱动）…")
guard sensor.start() else {
    print("❌ 打开失败: \(sensor.lastError)")
    exit(1)
}
print("✓ 加速度计 + 陀螺仪 已连接\n")

let secs = CommandLine.arguments.count > 1 ? (Double(CommandLine.arguments[1]) ?? 10) : 10
print("  t(s)     pitch°    roll°  |   accX(g)   accY(g)   accZ(g) |  gyrX°/s   gyrY°/s   gyrZ°/s")
print(String(repeating: "-", count: 96))

let start = Date()
var pitches: [Double] = []
var rolls: [Double] = []

Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
    let t = Date().timeIntervalSince(start)
    let a = sensor.accelSample
    let g = sensor.gyroSample
    let p = sensor.pitchDeg
    let r = sensor.rollDeg
    pitches.append(p)
    rolls.append(r)
    print(String(format: "%6.1f %8.1f %8.1f | %9.4f %9.4f %9.4f | %9.2f %9.2f %9.2f",
                 t, p, r, a.x, a.y, a.z, g.x, g.y, g.z))
    if t >= secs {
        sensor.stop()
        print(String(repeating: "-", count: 96))
        let pm = pitches.reduce(0, +) / Double(pitches.count)
        let rm = rolls.reduce(0, +) / Double(rolls.count)
        print(String(format: "静止均值 pitch=%.2f° roll=%.2f°  （接近 0 说明读取稳定正常）", pm, rm))
        exit(0)
    }
}
RunLoop.main.run()
