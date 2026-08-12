# 全景壁纸 (LivePanoWallpaper)

macOS 实时动效壁纸：把 360° 等距柱状全景图渲染成球面场景，在桌面后台缓慢自动旋转。

- 原生 Swift + AppKit + SceneKit，无第三方依赖
- 菜单栏小工具控制（无 Dock 图标）
- 窗口位于桌面图标之下、静态壁纸之上；鼠标事件穿透，不影响任何操作
- 台前调度（Stage Manager）开启时自动把窗口提到桌面图标之上，让应用窗口周围露出全景

## 使用

```bash
./build.sh          # 编译打包 build/LivePanoWallpaper.app
open build/LivePanoWallpaper.app   # 启动
```

启动后顶部菜单栏出现 📷 图标，提供：

- **暂停壁纸 / 启用壁纸** —— 开关
- **旋转速度** —— 慢 2°/s / 标准 6°/s / 快 15°/s
- **旋转方向** —— 顺时针 / 逆时针
- **垂直视角** —— 平视 0° / 微俯 -6°（默认）/ 俯视 -15°
- **视野** —— 标准 85° / 广角 100° / 超广 115°
- **深色模式变暗** —— 深色系统下壁纸叠 25% 黑遮罩，不刺眼
- **开机自启** —— 写入 `~/Library/LaunchAgents/com.livepano.wallpaper.plist`
- **退出**

以上配置都持久化在 UserDefaults，重启后保持。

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

## 台前调度（Stage Manager）

开启台前调度后，系统（WindowManager）会在桌面层创建全屏 **Event Shield Window** 盖住自定义壁纸，
导致应用窗口周围露出的桌面区域显示原壁纸。程序每秒轮询台前调度开关 + 当前空间状态自动适配：

- **关闭**：壁纸窗口在桌面图标层（-2147483603），图标正常
- **开启 + 应用空间**（当前空间有内容级窗口）：壁纸提到 `desktopIcon+1` 层（-2147483602）
  并周期性置前，压在 Event Shield 之上，窗口周围显示全景（代价：桌面图标被壁纸盖住，但能点击穿透）
- **开启 + 纯桌面空间**（无应用窗口）：壁纸降到静态壁纸层（-2147483623，图标之下），桌面图标可见

「当前空间是否有应用窗口」用窗口尺寸判断：台前调度侧栏的缩略图（~130x150）不算，内容窗口（>250px）才算。

## 诊断工具

- `kill -USR1 <pid>`：把当前渲染帧导出到 `/tmp/wallpaper_snapshot_*.png`（验证渲染内容）
- `defaults write com.livepano.wallpaper pano.debugLevel -int -2147483600`：临时覆盖窗口层级
  （探测台前调度 Event Shield 跟随范围用；`defaults delete com.livepano.wallpaper pano.debugLevel` 恢复）

## 换图

把新全景图放到 `Assets/pano.jpg`（等距柱状、2:1 比例），重新 `./build.sh` 即可。
