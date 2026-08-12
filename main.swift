import AppKit
import SceneKit
import CoreGraphics
import Darwin

// MARK: - 偏好设置

enum Prefs {
    private static let speedKey = "pano.speedDegPerSec"
    private static let enabledKey = "pano.enabled"

    static let speeds: [(title: String, value: Double)] = [
        ("慢 (2°/s)", 2),
        ("标准 (6°/s)", 6),
        ("快 (15°/s)", 15),
    ]

    static var speed: Double {
        get {
            let v = UserDefaults.standard.double(forKey: speedKey)
            return v > 0 ? v : 6
        }
        set { UserDefaults.standard.set(newValue, forKey: speedKey) }
    }

    static var enabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: enabledKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    // MARK: 扩展配置（菜单栏可调）

    private static let directionKey = "pano.direction"   // 1 顺时针 / -1 逆时针
    private static let pitchKey = "pano.pitch"           // 俯仰角（度，负=下俯）
    private static let fovKey = "pano.fov"               // 视野（度）
    private static let darkDimKey = "pano.darkDim"       // 深色模式自动变暗

    static let pitchOptions: [(title: String, value: Double)] = [
        ("平视 (0°)", 0), ("微俯 (-6°)", -6), ("俯视 (-15°)", -15),
    ]
    static let fovOptions: [(title: String, value: Double)] = [
        ("标准 (85°)", 85), ("广角 (100°)", 100), ("超广 (115°)", 115),
    ]

    static var direction: Int {
        get { UserDefaults.standard.object(forKey: directionKey) as? Int ?? 1 }
        set { UserDefaults.standard.set(newValue, forKey: directionKey) }
    }
    static var pitchDeg: Double {
        get { UserDefaults.standard.object(forKey: pitchKey) as? Double ?? -6 }
        set { UserDefaults.standard.set(newValue, forKey: pitchKey) }
    }
    static var fov: Double {
        get { UserDefaults.standard.object(forKey: fovKey) as? Double ?? 85 }
        set { UserDefaults.standard.set(newValue, forKey: fovKey) }
    }
    static var darkDim: Bool {
        get { UserDefaults.standard.object(forKey: darkDimKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: darkDimKey) }
    }

    /// 系统当前是否深色模式（用于深色模式自动变暗）。
    static var isDarkMode: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// 台前调度（Stage Manager）是否开启。开启时系统在桌面层压一层全屏 Event Shield Window 挡住壁纸，
    /// 需要把壁纸窗口提到更高层级才能显示（见 WallpaperManager.applyStageManagerMode）。
    static var isStageManagerOn: Bool {
        CFPreferencesGetAppBooleanValue("GloballyEnabled" as CFString,
                                        "com.apple.WindowManager" as CFString, nil)
    }
}

// MARK: - 壁纸窗口

/// 无边框、不可激活、忽略鼠标事件的窗口，层级在桌面图标之下、静态壁纸之上。
final class WallpaperWindow: NSWindow {
    let pano: PanoScene
    let scnView: SCNView
    let dimView: NSView

    /// 普通桌面层级：桌面图标层（静态壁纸之上）。
    static let desktopIconLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)))
    /// 台前调度开启时的层级：比桌面图标高 1 层，压在台前调度的 Event Shield Window 之上，
    /// 让应用窗口周围露出的桌面区域显示全景而非原壁纸（代价：同层会盖住桌面图标，见 desktopWindowLevel）。
    static let stageManagerLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    /// 静态壁纸层（桌面图标之下、静态壁纸图片之上）。台前调度开启且当前为纯桌面空间时使用，让图标可见。
    static let desktopWindowLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))

    init?(screen: NSScreen, image: NSImage) {
        pano = PanoScene(image: image)
        let frame = screen.frame
        scnView = SCNView(frame: NSRect(origin: .zero, size: frame.size))

        // 深色模式变暗遮罩：深色系统下盖一层半透明黑，壁纸不刺眼（窗口本身鼠标穿透，遮罩不挡操作）
        dimView = NSView(frame: NSRect(origin: .zero, size: frame.size))
        dimView.wantsLayer = true
        dimView.autoresizingMask = [.width, .height]
        dimView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.25).cgColor
        dimView.isHidden = true

        super.init(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)

        level = WallpaperWindow.desktopIconLevel
        // 不用 canJoinAllSpaces：它会被 orderFrontRegardless 破坏「全空间关联」，导致窗口漂移到别的空间。
        // 改用「空间切换时重建窗口」来跟随当前空间（见 AppController.activeSpaceChanged）。
        collectionBehavior = [.stationary]
        ignoresMouseEvents = true      // 点击穿透，不挡图标和窗口
        hidesOnDeactivate = false
        isMovable = false
        isOpaque = true
        backgroundColor = .black
        isReleasedWhenClosed = false
        hasShadow = false
        setFrame(frame, display: true)

        guard let content = contentView else { return nil }
        scnView.autoresizingMask = [.width, .height]
        scnView.frame = content.bounds
        scnView.scene = pano.scene
        scnView.delegate = pano
        scnView.allowsCameraControl = false
        scnView.antialiasingMode = .none
        scnView.preferredFramesPerSecond = 30   // 慢速旋转 30fps 足够，省 GPU
        scnView.backgroundColor = .black
        scnView.isPlaying = true
        scnView.loops = true
        content.addSubview(scnView)
        content.addSubview(dimView, positioned: .above, relativeTo: scnView)

        // 应用用户扩展配置（启动/重建后恢复）
        pano.direction = Double(Prefs.direction)
        pano.setPitchDeg(Prefs.pitchDeg)
        pano.setFov(CGFloat(Prefs.fov))
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func setPaused(_ paused: Bool) {
        scnView.isPlaying = !paused
    }

    /// 深色模式自动变暗：系统为深色且启用时显示遮罩。
    func applyDarkMode(_ dark: Bool, dimEnabled: Bool) {
        dimView.isHidden = !(dimEnabled && dark)
    }
}

// MARK: - 壁纸窗口管理器

final class WallpaperManager {
    private let image: NSImage
    private var windows: [WallpaperWindow] = []
    private var stageManagerOn = false

    init(image: NSImage) {
        self.image = image
    }

    /// 按当前屏幕列表重建窗口（启动时、屏幕增删/分辨率变化时调用）。
    func rebuild() {
        NSLog("LivePanoWallpaper: rebuild 触发，现有窗口 WID=\(windows.map { $0.windowNumber })")
        for w in windows {
            let n = w.windowNumber
            w.orderOut(nil)
            w.close()
            NSLog("LivePanoWallpaper:   已关闭 WID=\(n)")
        }
        windows = NSScreen.screens.compactMap { screen in
            guard let w = WallpaperWindow(screen: screen, image: image) else {
                NSLog("LivePanoWallpaper: 屏幕 %@ 建窗失败，跳过", screen.localizedName)
                return nil
            }
            w.applyDarkMode(Prefs.isDarkMode, dimEnabled: Prefs.darkDim)
            return w
        }
        applyWallpaperLevel()
        NSLog("LivePanoWallpaper: rebuild 完成，新窗口 WID=\(windows.map { $0.windowNumber }) 屏幕数=\(NSScreen.screens.count)")
    }

    func setEnabled(_ on: Bool) {
        for w in windows {
            if on { w.orderFrontRegardless() } else { w.orderOut(nil) }
        }
    }

    func setPaused(_ paused: Bool) {
        for w in windows { w.setPaused(paused) }
    }

    func applySpeed() {
        for w in windows { w.pano.speedDegPerSec = Prefs.speed }
    }

    func applyDirection() {
        for w in windows { w.pano.direction = Double(Prefs.direction) }
    }

    func applyPitch() {
        for w in windows { w.pano.setPitchDeg(Prefs.pitchDeg) }
    }

    func applyFov() {
        for w in windows { w.pano.setFov(CGFloat(Prefs.fov)) }
    }

    /// 深色模式自动变暗：按当前系统深浅色 + 用户开关更新所有窗口遮罩。
    func applyDarkDim() {
        let dark = Prefs.isDarkMode
        for w in windows { w.applyDarkMode(dark, dimEnabled: Prefs.darkDim) }
    }

    /// 台前调度开关变化时调整所有窗口层级（开启/关闭都统一走 applyWallpaperLevel）。
    func applyStageManagerMode(_ enabled: Bool) {
        stageManagerOn = enabled
        applyWallpaperLevel()
    }

    /// 按当前状态计算并应用窗口层级：
    /// - 台前调度关闭：桌面图标层（图标之上、静态壁纸之上）
    /// - 台前调度开启且当前空间有应用窗口：桌面图标层 +1（压过 Event Shield，窗口周围显示全景）
    /// - 台前调度开启且当前为纯桌面空间：静态壁纸层（图标之下，让桌面图标可见）
    func applyWallpaperLevel() {
        let lvl: NSWindow.Level
        if stageManagerOn {
            lvl = currentSpaceHasAppWindow()
                ? WallpaperWindow.stageManagerLevel
                : WallpaperWindow.desktopWindowLevel
        } else {
            lvl = WallpaperWindow.desktopIconLevel
        }
        for w in windows {
            w.level = lvl
            if Prefs.enabled { w.orderFrontRegardless() }
        }
    }

    /// 当前空间是否有「内容级」应用窗口。
    /// 台前调度下侧栏的应用缩略图（~130x150）也是 layer 0 且 onscreen，不能用「有无 layer 0 窗口」判断；
    /// 用「存在尺寸足够大的窗口」区分：缩略图都小于 250px，当前空间的内容窗口远大于此。
    /// 无大窗口 = 纯桌面空间（此时降层让桌面图标可见）。
    private func currentSpaceHasAppWindow() -> Bool {
        guard let wl = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for w in wl where (w["kCGWindowLayer"] as? Int ?? 0) == 0 {
            if let b = w["kCGWindowBounds"] as? [String: Any],
               (b["Width"] as? Double ?? 0) > 250,
               (b["Height"] as? Double ?? 0) > 250 {
                return true
            }
        }
        return false
    }

    /// 调试钩子：用命令行 `defaults write com.livepano.wallpaper pano.debugLevel -int N` 覆盖窗口层级。
    func applyDebugLevel(_ lvl: Int) {
        for w in windows {
            w.level = NSWindow.Level(rawValue: lvl)
            if Prefs.enabled { w.orderFrontRegardless() }
        }
    }

    /// 切换 App / 桌面空间后，macOS 可能把我们的窗口压到静态壁纸后面，
    /// 需要在可见窗口上重新 orderFrontRegardless 置前。
    func reassert() {
        for w in windows where w.isVisible {
            w.orderFrontRegardless()
        }
    }

    /// 导出每个窗口当前渲染帧到 /tmp（SIGUSR1 诊断用）。
    func exportSnapshots() {
        for (i, w) in windows.enumerated() {
            let img = w.scnView.snapshot()
            guard let tiff = img.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let pngData = rep.representation(using: NSBitmapImageRep.FileType.png,
                                                   properties: [:]) else {
                NSLog("LivePanoWallpaper: 快照 \(i) 编码失败")
                continue
            }
            let url = URL(fileURLWithPath: "/tmp/wallpaper_snapshot_\(i).png")
            try? pngData.write(to: url)
            NSLog("LivePanoWallpaper: 快照已存 \(url.path)")
        }
    }
}

// MARK: - 应用控制器

final class AppController: NSObject, NSApplicationDelegate {
    private var manager: WallpaperManager!
    private var statusItem: NSStatusItem!
    private weak var toggleItem: NSMenuItem?
    private weak var darkDimItem: NSMenuItem?
    private var settingsWindow: SettingsWindowController!
    private var lastStageManagerOn = false
    private var stageManagerTimer: Timer?

    func applicationDidFinishLaunching(_ note: Notification) {
        guard let url = resolveImageURL(), let image = loadDownscaledImage(url: url) else {
            NSLog("LivePanoWallpaper: 无法加载全景图，退出")
            NSApp.terminate(nil)
            return
        }

        manager = WallpaperManager(image: image)
        _signalManager = manager
        manager.rebuild()
        manager.applySpeed()
        manager.applyDarkDim()   // 应用深色模式遮罩初始状态
        checkStageManager()
        startStageManagerTimer()

        settingsWindow = SettingsWindowController(app: self)
        setupMenu()
        setupNotifications()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: 菜单栏

    private func setupMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "photo.artframe",
                                accessibilityDescription: "全景壁纸")
        }

        let menu = NSMenu()
        let title = NSMenuItem(title: "全景壁纸", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())

        let toggle = NSMenuItem(title: "", action: #selector(toggleEnabled(_:)), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        toggleItem = toggle

        let speedTitle = NSMenuItem(title: "旋转速度", action: nil, keyEquivalent: "")
        let speedMenu = NSMenu()
        for (t, v) in Prefs.speeds {
            let it = NSMenuItem(title: t, action: #selector(chooseSpeed(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = v
            speedMenu.addItem(it)
        }
        speedTitle.submenu = speedMenu
        menu.addItem(speedTitle)

        let dirTitle = NSMenuItem(title: "旋转方向", action: nil, keyEquivalent: "")
        let dirMenu = NSMenu()
        for (t, v) in [("顺时针", 1), ("逆时针", -1)] {
            let it = NSMenuItem(title: t, action: #selector(chooseDirection(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = v
            dirMenu.addItem(it)
        }
        dirTitle.submenu = dirMenu
        menu.addItem(dirTitle)

        let pitchTitle = NSMenuItem(title: "垂直视角", action: nil, keyEquivalent: "")
        let pitchMenu = NSMenu()
        for (t, v) in Prefs.pitchOptions {
            let it = NSMenuItem(title: t, action: #selector(choosePitch(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = v
            pitchMenu.addItem(it)
        }
        pitchTitle.submenu = pitchMenu
        menu.addItem(pitchTitle)

        let fovTitle = NSMenuItem(title: "视野", action: nil, keyEquivalent: "")
        let fovMenu = NSMenu()
        for (t, v) in Prefs.fovOptions {
            let it = NSMenuItem(title: t, action: #selector(chooseFov(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = v
            fovMenu.addItem(it)
        }
        fovTitle.submenu = fovMenu
        menu.addItem(fovTitle)

        let darkDim = NSMenuItem(title: "深色模式变暗", action: #selector(toggleDarkDim(_:)), keyEquivalent: "")
        darkDim.target = self
        menu.addItem(darkDim)
        darkDimItem = darkDim

        let login = NSMenuItem(title: "开机自启", action: #selector(toggleLoginItem(_:)), keyEquivalent: "")
        login.target = self
        menu.addItem(login)

        let settings = NSMenuItem(title: "设置…", action: #selector(openSettings(_:)), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出", action: #selector(quitApp(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
        refreshMenu()
    }

    private func refreshMenu() {
        toggleItem?.title = Prefs.enabled ? "暂停壁纸" : "启用壁纸"
        // 不用勾选：文字标题本身就是当前动作/状态，勾选反而造成「点击后反而打勾」的困惑
        darkDimItem?.state = Prefs.darkDim ? .on : .off

        guard let menu = statusItem.menu else { return }
        for item in menu.items {
            // 单选子菜单统一按 representedObject 匹配勾选
            if let sub = item.submenu {
                for it in sub.items {
                    guard let v = it.representedObject else { continue }
                    if let d = v as? Double {
                        let matches: Bool
                        switch item.title {
                        case "旋转速度": matches = abs(Prefs.speed - d) < 0.001
                        case "垂直视角": matches = Prefs.pitchDeg == d
                        case "视野":     matches = abs(Prefs.fov - d) < 0.001
                        default:         continue
                        }
                        it.state = matches ? .on : .off
                    } else if let i = v as? Int, item.title == "旋转方向" {
                        it.state = (Prefs.direction == i) ? .on : .off
                    }
                }
            }
            if item.title == "开机自启" {
                item.state = loginItemEnabled() ? .on : .off
            }
        }
    }

    // MARK: 菜单动作

    @objc private func toggleEnabled(_ sender: Any?) {
        Prefs.enabled.toggle()
        manager.setEnabled(Prefs.enabled)
        refreshMenu()
    }

    @objc private func chooseSpeed(_ sender: NSMenuItem) {
        if let v = sender.representedObject as? Double {
            Prefs.speed = v
            manager.applySpeed()
            refreshMenu()
        }
    }

    @objc private func chooseDirection(_ sender: NSMenuItem) {
        if let v = sender.representedObject as? Int {
            Prefs.direction = v
            manager.applyDirection()
            refreshMenu()
        }
    }

    @objc private func choosePitch(_ sender: NSMenuItem) {
        if let v = sender.representedObject as? Double {
            Prefs.pitchDeg = v
            manager.applyPitch()
            refreshMenu()
        }
    }

    @objc private func chooseFov(_ sender: NSMenuItem) {
        if let v = sender.representedObject as? Double {
            Prefs.fov = v
            manager.applyFov()
            refreshMenu()
        }
    }

    @objc private func toggleDarkDim(_ sender: Any?) {
        Prefs.darkDim.toggle()
        manager.applyDarkDim()
        refreshMenu()
    }

    @objc private func openSettings(_ sender: Any?) {
        settingsWindow.show()
    }

    // MARK: 设置窗口桥接（SettingsWindowController 调用）

    func settingsApplyEnabled(_ on: Bool) { Prefs.enabled = on; manager.setEnabled(on); refreshMenu() }
    func settingsApplySpeed(_ v: Double) { Prefs.speed = v; manager.applySpeed(); refreshMenu() }
    func settingsApplyDirection(_ d: Int) { Prefs.direction = d; manager.applyDirection(); refreshMenu() }
    func settingsApplyPitch(_ v: Double) { Prefs.pitchDeg = v; manager.applyPitch(); refreshMenu() }
    func settingsApplyFov(_ v: Double) { Prefs.fov = v; manager.applyFov(); refreshMenu() }
    func settingsApplyDarkDim(_ on: Bool) { Prefs.darkDim = on; manager.applyDarkDim(); refreshMenu() }
    func settingsLoginItemEnabled() -> Bool { loginItemEnabled() }
    func settingsSetLoginItem(_ on: Bool) { on ? enableLoginItem() : disableLoginItem(); refreshMenu() }

    @objc private func toggleLoginItem(_ sender: Any?) {
        if loginItemEnabled() { disableLoginItem() } else { enableLoginItem() }
        refreshMenu()
    }

    @objc private func quitApp(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    // MARK: 开机自启（LaunchAgent）

    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.livepano.wallpaper.plist")
    }

    private func loginItemEnabled() -> Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    private func enableLoginItem() {
        let execPath = Bundle.main.executablePath ?? CommandLine.arguments[0]
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
            <key>Label</key><string>com.livepano.wallpaper</string>
            <key>ProgramArguments</key><array><string>\(execPath)</string></array>
            <key>RunAtLoad</key><true/>
        </dict></plist>
        """
        do {
            let dir = launchAgentURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try plist.write(to: launchAgentURL, atomically: true, encoding: .utf8)
        } catch {
            NSLog("LivePanoWallpaper: 启用开机自启失败: \(error)")
        }
    }

    private func disableLoginItem() {
        try? FileManager.default.removeItem(at: launchAgentURL)
    }

    // MARK: 台前调度适配

    /// 每秒轮询台前调度开关 + 当前空间状态，动态调整壁纸层级（见 WallpaperManager.applyWallpaperLevel）。
    private func startStageManagerTimer() {
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.checkStageManager()
        }
        RunLoop.main.add(t, forMode: .common)
        stageManagerTimer = t
    }

    private func checkStageManager() {
        // 调试钩子：pano.debugLevel 存在时用它覆盖层级（用于探测台前调度 Event Shield 不跟随的层级）
        if let lvl = UserDefaults.standard.object(forKey: "pano.debugLevel") as? Int {
            manager.applyDebugLevel(lvl)
            return
        }
        let on = Prefs.isStageManagerOn
        if on != lastStageManagerOn {
            lastStageManagerOn = on
            NSLog("LivePanoWallpaper: 台前调度状态变化 → \(on)")
            manager.applyStageManagerMode(on)
        } else if on {
            // 台前调度保持开启时：每秒按「当前空间是否有内容级应用窗口」调整层级
            //（有窗口 → 提升盖 Event Shield，窗口周围显示全景；纯桌面 → 降到图标之下让图标可见）
            // 并周期性置前（Event Shield 可能不断置前，把壁纸压回同层最前）
            manager.applyWallpaperLevel()
            manager.reassert()
        }
    }

    // MARK: 通知与省电

    private func setupNotifications() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(screensDidSleep),
                       name: NSWorkspace.screensDidSleepNotification, object: nil)
        nc.addObserver(self, selector: #selector(screensDidWake),
                       name: NSWorkspace.screensDidWakeNotification, object: nil)
        nc.addObserver(self, selector: #selector(activeAppChanged),
                       name: NSWorkspace.didActivateApplicationNotification, object: nil)
        nc.addObserver(self, selector: #selector(activeSpaceChanged),
                       name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self,
            selector: #selector(screenParamsChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // 系统深浅色切换（深色模式变暗用）
        DistributedNotificationCenter.default().addObserver(self,
            selector: #selector(appearanceChanged(_:)),
            name: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
    }

    @objc private func screensDidSleep() { manager.setPaused(true) }
    @objc private func screensDidWake() { manager.setPaused(false) }
    @objc private func activeAppChanged(_ note: Notification) { manager.reassert() }
    /// 切换空间时重建窗口，让它跟随到当前空间（窗口不设 canJoinAllSpaces，只能这样跟随）。
    @objc private func activeSpaceChanged(_ note: Notification) {
        NSLog("LivePanoWallpaper: activeSpaceChanged")
        manager.rebuild()
        manager.applySpeed()
    }
    @objc private func screenParamsChanged() {
        NSLog("LivePanoWallpaper: screenParamsChanged")
        manager.rebuild()
        manager.applySpeed()
    }

    /// 系统深浅色切换：深色模式变暗开关开启时更新遮罩。
    @objc private func appearanceChanged(_ note: Notification) {
        manager.applyDarkDim()
    }
}

// MARK: - 设置窗口

/// 设置窗口：把所有可调参数集中到可视化界面（滑块/下拉/开关），实时生效。
final class SettingsWindowController: NSObject {
    private weak var app: AppController?
    private var window: NSWindow!
    private var enabledCheck: NSButton!
    private var speedSlider: NSSlider!
    private var speedValue: NSTextField!
    private var directionPopup: NSPopUpButton!
    private var pitchSlider: NSSlider!
    private var pitchValue: NSTextField!
    private var fovSlider: NSSlider!
    private var fovValue: NSTextField!
    private var darkDimCheck: NSButton!
    private var loginCheck: NSButton!

    init(app: AppController) {
        self.app = app
        super.init()
        buildWindow()
    }

    func show() {
        syncFromPrefs()
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 430, height: 280),
                          styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
        window.title = "全景壁纸设置"
        window.isReleasedWhenClosed = false

        enabledCheck = makeCheckbox(#selector(enabledChanged))
        speedSlider = makeSlider(min: 0.5, max: 30, action: #selector(speedChanged))
        speedValue = valueLabel("")
        directionPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        directionPopup.addItems(withTitles: ["顺时针", "逆时针"])
        directionPopup.target = self
        directionPopup.action = #selector(directionChanged)
        pitchSlider = makeSlider(min: -30, max: 20, action: #selector(pitchChanged))
        pitchValue = valueLabel("")
        fovSlider = makeSlider(min: 60, max: 120, action: #selector(fovChanged))
        fovValue = valueLabel("")
        darkDimCheck = makeCheckbox(#selector(darkDimChanged))
        loginCheck = makeCheckbox(#selector(loginChanged))

        let speedRow = NSStackView(views: [speedSlider, speedValue])
        speedRow.orientation = .horizontal
        speedRow.spacing = 8
        let pitchRow = NSStackView(views: [pitchSlider, pitchValue])
        pitchRow.orientation = .horizontal
        pitchRow.spacing = 8
        let fovRow = NSStackView(views: [fovSlider, fovValue])
        fovRow.orientation = .horizontal
        fovRow.spacing = 8

        let grid = NSGridView(views: [
            [makeLabel("壁纸"), enabledCheck],
            [makeLabel("旋转速度"), speedRow],
            [makeLabel("旋转方向"), directionPopup],
            [makeLabel("垂直视角"), pitchRow],
            [makeLabel("视野"), fovRow],
            [makeLabel("深色模式变暗"), darkDimCheck],
            [makeLabel("开机自启"), loginCheck],
        ])
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 10
        grid.columnSpacing = 14

        let content = window.contentView!
        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -16),
            grid.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -16),
        ])
    }

    // MARK: 控件构建辅助

    private func makeLabel(_ s: String) -> NSTextField { NSTextField(labelWithString: s) }

    private func valueLabel(_ s: String) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.alignment = .right
        l.widthAnchor.constraint(greaterThanOrEqualToConstant: 56).isActive = true
        return l
    }

    private func makeCheckbox(_ action: Selector) -> NSButton {
        let b = NSButton(checkboxWithTitle: "", target: self, action: action)
        return b
    }

    private func makeSlider(min: Double, max: Double, action: Selector) -> NSSlider {
        let s = NSSlider(value: (min + max) / 2, minValue: min, maxValue: max, target: self, action: action)
        s.isContinuous = true
        s.widthAnchor.constraint(greaterThanOrEqualToConstant: 210).isActive = true
        return s
    }

    // MARK: 从 Prefs 同步当前值

    private func syncFromPrefs() {
        enabledCheck.state = Prefs.enabled ? .on : .off
        speedSlider.doubleValue = Prefs.speed
        speedValue.stringValue = String(format: "%.1f°/s", Prefs.speed)
        directionPopup.selectItem(at: Prefs.direction == 1 ? 0 : 1)
        pitchSlider.doubleValue = Prefs.pitchDeg
        pitchValue.stringValue = String(format: "%.0f°", Prefs.pitchDeg)
        fovSlider.doubleValue = Prefs.fov
        fovValue.stringValue = String(format: "%.0f°", Prefs.fov)
        darkDimCheck.state = Prefs.darkDim ? .on : .off
        loginCheck.state = (app?.settingsLoginItemEnabled() ?? false) ? .on : .off
    }

    // MARK: 动作（实时生效 + 更新菜单勾选）

    @objc private func enabledChanged() { app?.settingsApplyEnabled(enabledCheck.state == .on) }
    @objc private func speedChanged() {
        app?.settingsApplySpeed(speedSlider.doubleValue)
        speedValue.stringValue = String(format: "%.1f°/s", speedSlider.doubleValue)
    }
    @objc private func directionChanged() {
        app?.settingsApplyDirection(directionPopup.indexOfSelectedItem == 0 ? 1 : -1)
    }
    @objc private func pitchChanged() {
        app?.settingsApplyPitch(pitchSlider.doubleValue)
        pitchValue.stringValue = String(format: "%.0f°", pitchSlider.doubleValue)
    }
    @objc private func fovChanged() {
        app?.settingsApplyFov(fovSlider.doubleValue)
        fovValue.stringValue = String(format: "%.0f°", fovSlider.doubleValue)
    }
    @objc private func darkDimChanged() { app?.settingsApplyDarkDim(darkDimCheck.state == .on) }
    @objc private func loginChanged() { app?.settingsSetLoginItem(loginCheck.state == .on) }
}

// MARK: - 诊断：SIGUSR1 触发快照导出（kill -USR1 <pid> 后查看 /tmp/wallpaper_snapshot_*.png）

var _signalManager: WallpaperManager?

func dumpSnapshotsToDisk() {
    guard let mgr = _signalManager else { NSLog("LivePanoWallpaper: 无 manager，跳过快照"); return }
    mgr.exportSnapshots()
}

func handleSIGUSR1(_ sig: Int32) {
    signal(SIGUSR1, SIG_IGN)
    DispatchQueue.main.async {
        dumpSnapshotsToDisk()
        signal(SIGUSR1, handleSIGUSR1)
    }
}

// MARK: - 入口

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)   // 无 Dock 图标
signal(SIGUSR1, handleSIGUSR1)
app.run()
