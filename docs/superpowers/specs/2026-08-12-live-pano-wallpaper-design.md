# 实时全景动效壁纸 — 设计文档

日期：2026-08-12
状态：已确认（用户要求直接执行，不再逐节评审）

## 目标

macOS 桌面实时动效壁纸：把一张 14400×7200 等距柱状全景图（DJI 无人机航拍）渲染成 360° 球面场景，
在桌面后台缓慢自动旋转。菜单栏小工具控制，无 Dock 图标。

## 已确认需求

- 实时动效：全景图在桌面持续缓慢水平旋转
- 内容：先只打包这一张图（`Assets/pano.jpg`）
- 交互：纯被动，无鼠标交互（鼠标事件穿透）
- 控制：菜单栏 App（开/关、旋转速度、开机自启、退出）

## 技术选型

- 原生 Swift 6 + AppKit + SceneKit，`swiftc` 直接编译，无需 Xcode 工程
- 渲染原理与 Photo Sphere Viewer（网页版）一致：等距图贴球内壁，相机在球心
- 目标系统：macOS 14+（实际运行 macOS 26.5，Apple Silicon arm64）

## 架构

```
LivePanoWallpaper.app/
├── Contents/MacOS/LivePanoWallpaper   ← swiftc 编译产物
├── Contents/Info.plist                ← LSUIElement=true（无 Dock 图标）
├── Contents/Resources/pano.jpg        ← 打包的全景图
└── build.sh                           ← 一键编译打包（项目根目录）
```

### 四个独立组件

1. **应用入口 / AppDelegate**
   - `NSApplication` + `setActivationPolicy(.accessory)`（菜单栏应用）
   - 创建 NSStatusItem 菜单栏
   - 启动渲染循环与通知监听

2. **壁纸窗口管理器 WallpaperManager**
   - 每块屏幕一个无边框 NSWindow
   - 层级 `kCGDesktopIconWindowLevel`（图标之上、壁纸图片之上）
   - `ignoresMouseEvents = true`（点击穿透）、`canBecomeKey/Main = false`（不抢焦点）
   - `collectionBehavior = [.canJoinAllSpaces, .stationary]`（所有空间显示、不随空间移动）
   - 监听 `didChangeScreenParametersNotification`，屏幕增删自动重建窗口

3. **SceneKit 场景 PanoScene**
   - `SCNSphere`（半径 50），材质 `isDoubleSided = true`，贴图 `pano.jpg`
   - 相机在球心朝外看；初始视角 FOV≈85°，俯角 ≈ -6°
   - 贴图方向修正（等距图经典上下翻转问题），用 `contentsTransform`
   - 渲染：CADisplayLink @ 30fps，每帧 `cameraNode.eulerAngles.y += speed × Δt`

4. **菜单栏控制器**
   - 「启用壁纸 / 暂停壁纸」开关（隐藏/显示壁纸窗口）
   - 「旋转速度」三档：慢 2°/s / 标准 6°/s / 快 15°/s（UserDefaults 持久化）
   - 「开机自启」开关（`SMAppService.mainApp.register/unregister`）
   - 「退出」

## 数据流

启动 → 加载 pano.jpg（**降采样到最长边 8192**，避免 14400px 直接进 GPU 纹理）→ 建窗口/场景 →
CADisplayLink 驱动旋转 → 菜单栏改速度/可见性 → 息屏/锁屏暂停 → 唤醒恢复 → 退出清理。

## 省电策略

- 30fps（慢速旋转无需 60fps）
- `NSWorkspace.screensDidSleep` / `screensDidWake` 暂停/恢复（macOS 默认屏幕保护结束后显示器进入睡眠，即覆盖屏幕保护场景）
- 锁屏 `NSWorkspace.isScreenLocked` 时暂停

## 错误处理

- 图片加载/降采样失败：日志 stderr + 回退到纯黑背景（壁纸继续显示，不崩溃）
- 单窗口创建失败：跳过该屏幕，其余继续
- 非关键路径失败只记录，不影响主体运行

## 构建与验证

- `build.sh`：`swiftc -O` 编译 → 组 .app 包 → `codesign --force -s -` 临时签名
- 开发调试：`swiftc -o /tmp/test main.swift && /tmp/test`
- 验证清单（手动）：
  1. 启动后桌面出现全景画面，图标/窗口在顶层不受影响
  2. 缓慢水平旋转
  3. 菜单栏开关、三档速度、开机自启、退出均生效
  4. 息屏后渲染暂停、唤醒恢复
  5. 多屏各显示一份画面，拔插显示器自适应
  6. 退出后桌面恢复原静态壁纸

## 范围外（YAGNI）

- 多图文件夹轮播、拖拽交互、垂直漂移、自定义贴图、动态桌面 HEIC

## 实现记录（2026-08-12）

- **贴图方向校准**：用 `tools/make_synthetic.py` 合成带方向标识的等距图（天=红/地=蓝/经度0=白条/±90=绿黄条），
  `tools/orient_test` 对 flipU×flipV 四种组合离屏渲染，`tools/analyze.py` 判定。
  结论：`flipU=true, flipV=false`（等距图贴球内壁水平镜像，需翻转 U 轴；垂直方向天然正确）。
  方位偏移约 +42.5°（相机 yaw=0 时画面中心对应纹理经度 ≈42.5°），为无害的起始视角偏置，未处理。
- **锁屏检测移除**：`NSWorkspace.isScreenLocked` 在当前 Swift 6.2 SDK 不可用，且锁屏只是省电优化，
  移除后靠 `screensDidSleep/Wake` 覆盖休眠场景。
- **离屏验证无法用视觉**：本环境读取图片返回 Unsupported，改用程序化像素分析（顶/底/中心颜色 + 方向标识条定位）。
- **运行验证**：窗口已确认创建于 `desktopIconWindow` 层（-2147483603）；真实全景图渲染帧顶部为天空色、底部为地面色，
  不同经度帧内容不同；进程 CPU 2.5%、RSS 304MB；系统日志无报错。
- **截图验证未做**：`screencapture -l<windowID>` 需屏幕录制权限，终端未授权，返回 "could not create image from window"。
