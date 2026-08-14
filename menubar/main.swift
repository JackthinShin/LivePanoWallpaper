import AppKit

// 全景壁纸菜单栏控制工具（PanoControl）
//
// 读写屏保的参数配置文件（speed/direction/pitchDeg/fov），文件位于屏保沙箱容器的
// Data/tmp/pano_config.plist。屏保每 0.5s 轮询该文件，所以菜单里点一下立即生效，无需重启屏保。
//
// 为什么不用 UserDefaults/CFPreferences：屏保以沙箱方式加载，读不到全局偏好域，
// 只能读自己沙箱容器内的文件（这是验证过的唯一可靠参数通道）。本工具启动时自动
// 检测屏保沙箱容器（~/Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver）。

private let configFileName = "pano_config.plist"

// MARK: - 屏保沙箱容器定位

/// 返回屏保沙箱容器目录的绝对路径（如 ~/Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver）。
/// 找不到（屏保从未运行）返回 nil。
private func screensaverContainerPath() -> String? {
    let base = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Containers")
    guard let entries = try? FileManager.default.contentsOfDirectory(atPath: base) else { return nil }
    // 精确匹配 legacyScreenSaver 容器（不能只按 "ScreenSaver" 匹配，会撞上 Computer-Name/Drift 等系统容器）；
    // 排除 x86-64 变体（Rosetta 容器）。
    return entries
        .filter { $0.contains("legacyScreenSaver") && !$0.contains("x86-64") }
        .map { (base as NSString).appendingPathComponent($0) }
        .sorted { $0 < $1 }
        .first
}

/// 配置文件完整 URL；目录不存在时返回 nil（写入前会创建目录）。
private func configURL() -> URL? {
    guard let container = screensaverContainerPath() else { return nil }
    let tmp = URL(fileURLWithPath: container).appendingPathComponent("Data/tmp")
    return tmp.appendingPathComponent(configFileName)
}

// MARK: - 参数存取（键名与屏保 PanoScreenSaverView 读取逻辑一致）

private enum Prefs {
    private static var dict: NSMutableDictionary {
        if let url = configURL(), let d = NSMutableDictionary(contentsOf: url) { return d }
        return NSMutableDictionary()
    }

    private static func save(_ d: NSMutableDictionary) {
        guard let url = configURL() else {
            NSLog("PanoControl: 找不到屏保沙箱容器，无法保存配置（请先让屏保运行起来）")
            return
        }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            if !d.write(to: url, atomically: true) {
                NSLog("PanoControl: 写入配置失败: \(url.path)")
            }
        } catch {
            NSLog("PanoControl: 保存配置失败: \(error.localizedDescription)")
        }
    }

    static func speed() -> Double { (dict["speed"] as? NSNumber)?.doubleValue ?? 6 }
    static func setSpeed(_ v: Double) { let d = dict; d["speed"] = v; save(d) }

    static func direction() -> Double { (dict["direction"] as? NSNumber)?.doubleValue ?? 1 }
    static func setDirection(_ v: Double) { let d = dict; d["direction"] = v; save(d) }

    static func pitchDeg() -> Double { (dict["pitchDeg"] as? NSNumber)?.doubleValue ?? -6 }
    static func setPitchDeg(_ v: Double) { let d = dict; d["pitchDeg"] = v; save(d) }

    static func fov() -> Double { (dict["fov"] as? NSNumber)?.doubleValue ?? 85 }
    static func setFov(_ v: Double) { let d = dict; d["fov"] = v; save(d) }

    /// 设备倾斜补偿角（度，前倾为正）。由 TiltSensor 写入，屏保叠加到相机俯仰角。
    static func tiltDeg() -> Double { (dict["tiltDeg"] as? NSNumber)?.doubleValue ?? 0 }
    static func setTiltDeg(_ v: Double) { let d = dict; d["tiltDeg"] = v; save(d) }

    /// 确保配置文件存在（写入默认参数），屏保立即可读。
    static func ensureConfig() {
        guard let url = configURL(),
              !FileManager.default.fileExists(atPath: url.path) else { return }
        let d = NSMutableDictionary()
        d["speed"] = 6.0
        d["direction"] = 1.0
        d["pitchDeg"] = -6.0
        d["fov"] = 85.0
        save(d)
    }
}

final class AppController: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!

    // MARK: 倾斜跟随（读内置加速度计 → 写共享内存，屏保每帧 60Hz 读取）
    private let tiltSensor = TiltSensor()
    private var tiltTimer: Timer?
    private var tiltFollowEnabled = false
    private var tiltStatusItem: NSMenuItem?

    /// 共享内存写入器（屏保容器 Data/tmp/pano_sensors.bin）
    private lazy var sensorWriter: SensorWriter = {
        let tmp = (screensaverContainerPath() ?? "").appending("/Data/tmp")
        return SensorWriter(tmpDir: tmp)
    }()

    func applicationDidFinishLaunching(_ note: Notification) {
        // 保证配置文件存在，屏保即可读取
        Prefs.ensureConfig()
        // 预创建共享内存文件（tilt=0），屏保随时可读、无倾斜时回正
        sensorWriter.ensure()
        sensorWriter.reset()   // 启动归零：清掉上次残留偏航，画面回正

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "photo.artframe",
                                accessibilityDescription: "全景壁纸")
        }
        statusItem.menu = buildMenu()
        refreshMenu()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        let title = NSMenuItem(title: "全景壁纸", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())

        menu.addItem(optionMenu(title: "旋转速度",
                                options: [("不动 0°/s", 0.0), ("慢 2°/s", 2.0), ("标准 6°/s", 6.0), ("快 15°/s", 15.0)],
                                action: #selector(chooseSpeed(_:))))
        menu.addItem(optionMenu(title: "旋转方向",
                                options: [("顺时针", 1.0), ("逆时针", -1.0)],
                                action: #selector(chooseDirection(_:))))
        menu.addItem(optionMenu(title: "垂直视角",
                                options: [("平视 0°", 0.0), ("微俯 -6°", -6.0), ("俯视 -15°", -15.0)],
                                action: #selector(choosePitch(_:))))
        menu.addItem(optionMenu(title: "视野",
                                options: [("标准 85°", 85.0), ("广角 100°", 100.0), ("超广 115°", 115.0)],
                                action: #selector(chooseFov(_:))))

        menu.addItem(.separator())

        let tiltStatus = NSMenuItem(title: "倾斜 0°（跟随关）", action: nil, keyEquivalent: "")
        tiltStatus.isEnabled = false
        tiltStatusItem = tiltStatus
        menu.addItem(tiltStatus)

        let tilt = NSMenuItem(title: "开启倾斜跟随：屏幕倾角驱动视角", action: #selector(toggleTilt(_:)), keyEquivalent: "")
        tilt.target = self
        menu.addItem(tilt)

        menu.addItem(.separator())

        let gallery = NSMenuItem(title: "选择壁纸图片…", action: #selector(openGallery(_:)), keyEquivalent: "g")
        gallery.target = self
        menu.addItem(gallery)

        menu.addItem(.separator())

        let update = NSMenuItem(title: "检查更新…", action: #selector(checkUpdate(_:)), keyEquivalent: "u")
        update.target = self
        menu.addItem(update)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出", action: #selector(quit(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        return menu
    }

    private func optionMenu(title t: String, options: [(String, Double)], action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: t, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (label, value) in options {
            let it = NSMenuItem(title: label, action: action, keyEquivalent: "")
            it.target = self
            it.representedObject = value
            sub.addItem(it)
        }
        item.submenu = sub
        return item
    }

    private func refreshMenu() {
        guard let menu = statusItem.menu else { return }
        for item in menu.items {
            guard let sub = item.submenu else { continue }
            for it in sub.items {
                guard let v = it.representedObject as? Double else { continue }
                let matches: Bool
                switch item.title {
                case "旋转速度": matches = abs(Prefs.speed() - v) < 0.001
                case "旋转方向": matches = Prefs.direction() == v
                case "垂直视角": matches = Prefs.pitchDeg() == v
                case "视野":     matches = abs(Prefs.fov() - v) < 0.001
                default:         continue
                }
                it.state = matches ? .on : .off
            }
        }
    }

    // MARK: 菜单动作

    @objc private func chooseSpeed(_ sender: NSMenuItem) {
        if let v = sender.representedObject as? Double { Prefs.setSpeed(v); refreshMenu() }
    }

    @objc private func chooseDirection(_ sender: NSMenuItem) {
        if let v = sender.representedObject as? Double { Prefs.setDirection(v); refreshMenu() }
    }

    @objc private func choosePitch(_ sender: NSMenuItem) {
        if let v = sender.representedObject as? Double { Prefs.setPitchDeg(v); refreshMenu() }
    }

    @objc private func chooseFov(_ sender: NSMenuItem) {
        if let v = sender.representedObject as? Double { Prefs.setFov(v); refreshMenu() }
    }

    // MARK: 倾斜跟随

    @objc private func toggleTilt(_ sender: NSMenuItem) {
        if tiltFollowEnabled {
            // 关闭：复位共享内存（壁纸回正），停止传感器，清空偏航状态
            tiltFollowEnabled = false
            sender.state = .off
            tiltTimer?.invalidate()
            tiltTimer = nil
            sensorWriter.reset()
            tiltSensor.stop()
            yawAngle = 0; yawBias = nil; yawCalib = []; lastYawTime = nil; lastYaw = 0
            pitchHist = []; lastP = 0
            tiltStatusItem?.title = "倾斜跟随（关）"
        } else {
            // 开启
            sensorWriter.ensure()
            guard tiltSensor.start() else {
                NSLog("PanoControl: 无法打开加速度计")
                NSSound.beep()
                return
            }
            tiltFollowEnabled = true
            sender.state = .on
            // 60Hz 写共享内存（屏保每渲染帧读，端到端 60Hz）
            let timer = Timer(timeInterval: 0.016, repeats: true) { [weak self] _ in
                self?.applyTilt()
            }
            RunLoop.main.add(timer, forMode: .common)
            tiltTimer = timer
            applyTilt()
        }
    }

    /// 把最新设备姿态写入共享内存：pitch（加速度计俯仰）+ yaw（陀螺仪 Z 轴积分偏航）。
    /// 说明：加速度计测不了水平旋转（绕重力轴），左右转向只能靠 gyrZ 积分；
    /// 开启后先采集约 1 秒静止零偏，再开始积分，静止/慢转时不积分以防漂移。
    private var pitchHist: [Double] = []
    private var lastP: Double = 0
    private var yawAngle: Double = 0
    private var yawBias: Double?
    private var yawCalib: [Double] = []
    private var lastYawTime: TimeInterval?
    private var lastYaw: Double = 0

    private func applyTilt() {
        let p = tiltSensor.pitchDeg

        // 偏航：gyrZ 积分（先校准零偏）
        let gz = tiltSensor.gyroSample.z
        let now = ProcessInfo.processInfo.systemUptime
        if let bias = yawBias {
            // 运行时零偏微调：低速（近似静止）时把 bias 拉向 gz，抑制长期漂移
            if abs(gz) < 1.0 {
                yawBias = bias + 0.003 * (gz - bias)
            }
            if let t = lastYawTime {
                let dt = now - t
                if dt > 0 && dt < 0.5 {
                    let rate = gz - (yawBias ?? 0)
                    if abs(rate) > 0.3 { yawAngle += rate * dt }   // 低速不积分，防漂移
                }
            }
            lastYawTime = now
        } else {
            // 校准：检测到运动（|gz|>1.5）则重新开始，确保校准时笔记本静止
            yawCalib.append(gz)
            if abs(gz) > 1.5 { yawCalib.removeAll() }
            if yawCalib.count >= 60 {   // 连续静止约 1 秒（60Hz）才算校准完成
                yawBias = yawCalib.reduce(0, +) / Double(yawCalib.count)
                lastYawTime = now
            }
        }

        // 俯仰：滑动平均（200ms）+ 死区
        pitchHist.append(p); if pitchHist.count > 12 { pitchHist.removeFirst() }
        let sp = pitchHist.reduce(0, +) / Double(pitchHist.count)
        guard abs(sp - lastP) >= 0.2 || abs(yawAngle - lastYaw) >= 0.5 else { return }
        lastP = sp; lastYaw = yawAngle
        sensorWriter.write(pitch: sp, yaw: yawAngle)
        tiltStatusItem?.title = yawBias == nil
            ? "偏航校准中…（保持静止 1 秒）"
            : String(format: "俯仰 %.0f° 偏航 %.0f°", sp, yawAngle)
    }

    // MARK: 选择壁纸

    private var galleryWindow: GalleryWindowController?
    private var prevActiveData: Data?   // 打开窗口前的活动壁纸备份（取消时恢复）

    @objc private func openGallery(_ sender: Any?) {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Pictures/PanoWallpaper")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // 备份当前活动壁纸，供「取消」时恢复
        if let active = activeURL(), let d = try? Data(contentsOf: active) {
            prevActiveData = d
        } else {
            prevActiveData = nil
        }
        // 每次打开都重建窗口 → 重新扫描图库
        galleryWindow = GalleryWindowController(galleryDir: dir,
            onPreview: { [weak self] url in self?.applyActive(url) },
            onConfirm: { [weak self] url in self?.applyActive(url) },
            onCancel: { [weak self] in self?.restoreActive() })
        galleryWindow?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        galleryWindow?.window?.makeKeyAndOrderFront(nil)
    }

    /// 活动壁纸路径（屏保容器 Data/tmp/pano_active.jpg，屏保 0.1s 内热加载）。
    private func activeURL() -> URL? {
        guard let container = screensaverContainerPath() else { return nil }
        return URL(fileURLWithPath: container).appendingPathComponent("Data/tmp/pano_active.jpg")
    }

    /// 把选中图设为活动壁纸（热加载，桌面立即预览）。
    private func applyActive(_ url: URL) {
        guard let dest = activeURL() else {
            NSLog("PanoControl: 找不到屏保容器，无法设置壁纸")
            return
        }
        do {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: url, to: dest)
        } catch {
            NSLog("PanoControl: 设置壁纸失败 %@", error.localizedDescription)
        }
    }

    /// 取消选壁纸：恢复预览前的壁纸。
    private func restoreActive() {
        guard let dest = activeURL() else { return }
        if let data = prevActiveData {
            try? data.write(to: dest)
        } else {
            try? FileManager.default.removeItem(at: dest)   // 之前无活动壁纸 → 恢复默认图
        }
    }

    // MARK: 检查更新

    private var updater: Updater?

    @objc private func checkUpdate(_ sender: Any?) {
        Updater.checkForUpdates { [weak self] info in
            guard let self else { return }
            if let info, Updater.compareVersion(info.version, Updater.currentVersion) > 0 {
                self.promptUpdate(info)
            } else {
                let a = NSAlert()
                a.messageText = "已是最新版本"
                a.informativeText = "当前版本 \(Updater.currentVersion)"
                a.icon = NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: nil)
                a.runModal()
            }
        }
    }

    private func promptUpdate(_ info: UpdateInfo) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "发现新版本 \(info.version)"
        a.informativeText = "当前版本：\(Updater.currentVersion)\n\n\(String(info.body.prefix(300)))"
        a.icon = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
        a.addButton(withTitle: "更新")
        a.addButton(withTitle: "稍后")
        if a.runModal() == .alertFirstButtonReturn {
            performUpdate(info)
        }
    }

    private func performUpdate(_ info: UpdateInfo) {
        let u = Updater()
        updater = u
        statusItem.button?.title = "⬇ 更新中…"
        u.downloadAndInstall(info, progress: { [weak self] p in
            DispatchQueue.main.async {
                self?.statusItem.button?.title = String(format: "⬇ %.0f%%", p * 100)
            }
        }, completion: { [weak self] ok, msg in
            DispatchQueue.main.async {
                self?.statusItem.button?.title = ""
                let a = NSAlert()
                a.messageText = ok ? "更新完成" : "更新失败"
                a.informativeText = msg
                a.icon = NSImage(systemSymbolName: ok ? "checkmark.circle" : "xmark.octagon", accessibilityDescription: nil)
                a.runModal()
            }
        })
    }

    @objc private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)   // 无 Dock 图标
app.run()
