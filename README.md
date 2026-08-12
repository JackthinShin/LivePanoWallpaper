# 全景壁纸 (LivePanoWallpaper)

macOS 实时动效壁纸：把 360° 等距柱状全景图渲染成球面场景，在桌面后台缓慢自动旋转。

- 原生 Swift + AppKit + SceneKit，无第三方依赖
- 菜单栏小工具控制（无 Dock 图标）
- 窗口位于桌面图标之下、静态壁纸之上；鼠标事件穿透，不影响任何操作

## 使用

```bash
./build.sh          # 编译打包 build/LivePanoWallpaper.app
open build/LivePanoWallpaper.app   # 启动
```

启动后顶部菜单栏出现 📷 图标，提供：

- **暂停壁纸 / 启用壁纸** —— 开关
- **旋转速度** —— 慢 2°/s / 标准 6°/s / 快 15°/s
- **开机自启** —— 写入 `~/Library/LaunchAgents/com.livepano.wallpaper.plist`
- **退出**

## 源码结构

| 文件 | 职责 |
|---|---|
| `main.swift` | App 入口、壁纸窗口、菜单栏、省电逻辑 |
| `PanoScene.swift` | SceneKit 球面场景 + 自动旋转（`SCNSceneRendererDelegate`） |
| `Support.swift` | 全景图定位与降采样（ImageIO，最长边 8192） |
| `Info.plist` | `LSUIElement=true`（菜单栏应用） |
| `build.sh` | 一键编译打包 + 临时签名 |
| `tools/` | 离屏预览、贴图方向校准（合成图 + 分析器） |

## 贴图方向说明

等距图贴球内壁会水平镜像/上下颠倒，已用 `tools/orient_test` + 合成标识图程序化校准：
正确组合为 **flipU=true, flipV=false**（`PanoScene.swift` 中 `PanoScene.flipU/flipV`）。

## 省电

- 30fps 渲染（慢速旋转无需 60fps）
- 显示器休眠（`screensDidSleep`）暂停渲染，唤醒自动恢复
- 屏幕增删/分辨率变化自动重建窗口（多屏支持）

## 换图

把新全景图放到 `Assets/pano.jpg`（等距柱状、2:1 比例），重新 `./build.sh` 即可。
