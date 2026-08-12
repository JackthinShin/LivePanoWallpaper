import AppKit
import SceneKit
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

    /// 普通桌面层级：桌面图标层（静态壁纸之上）。
    static let desktopIconLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)))
    /// 台前调度开启时的层级：比桌面图标高 1 层，压在台前调度的 Event Shield Window 之上，
    /// 让应用窗口周围露出的桌面区域显示全景而非原壁纸（代价：台前调度下桌面图标被壁纸盖住）。
    static let stageManagerLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

    init?(screen: NSScreen, image: NSImage) {
        pano = PanoScene(image: image)
        let frame = screen.frame
        scnView = SCNView(frame: NSRect(origin: .zero, size: frame.size))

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
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func setPaused(_ paused: Bool) {
        scnView.isPlaying = !paused
    }

    /// 台前调度开关切换窗口层级（见 WallpaperManager.applyStageManagerMode）。
    func setStageManagerMode(_ enabled: Bool) {
        level = enabled ? WallpaperWindow.stageManagerLevel : WallpaperWindow.desktopIconLevel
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
            w.setStageManagerMode(stageManagerOn)
            if Prefs.enabled { w.orderFrontRegardless() }
            return w
        }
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

    /// 台前调度开关变化时调整所有窗口层级（开启时压到 Event Shield 之上，关闭时恢复）。
    func applyStageManagerMode(_ enabled: Bool) {
        stageManagerOn = enabled
        for w in windows {
            w.setStageManagerMode(enabled)
            if Prefs.enabled { w.orderFrontRegardless() }
        }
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
        checkStageManager()
        startStageManagerTimer()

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

        let login = NSMenuItem(title: "开机自启", action: #selector(toggleLoginItem(_:)), keyEquivalent: "")
        login.target = self
        menu.addItem(login)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出", action: #selector(quitApp(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
        refreshMenu()
    }

    private func refreshMenu() {
        toggleItem?.title = Prefs.enabled ? "暂停壁纸" : "启用壁纸"
        toggleItem?.state = Prefs.enabled ? .off : .on

        if let speedMenu = statusItem.menu?.items.first(where: { $0.submenu != nil })?.submenu {
            for it in speedMenu.items {
                if let v = it.representedObject as? Double {
                    it.state = (abs(Prefs.speed - v) < 0.001) ? .on : .off
                }
            }
        }

        if let loginItem = statusItem.menu?.items.first(where: { $0.title == "开机自启" }) {
            loginItem.state = loginItemEnabled() ? .on : .off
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

    /// 每 2 秒轮询台前调度开关，开启时把壁纸提到 Event Shield 之上（见 WallpaperManager.applyStageManagerMode）。
    private func startStageManagerTimer() {
        let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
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
            // 台前调度保持开启时，Event Shield 可能不断置前，周期性把壁纸压回同层最前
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
