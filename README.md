# LivePanoWallpaper · 全景动态壁纸

把一张 **360° 等距全景图** 变成 macOS 桌面的动态壁纸：球面投影、缓慢旋转、60fps 流畅。
原生 Swift + SceneKit，无第三方依赖，纯本地运行。

> ⚙️ 通过系统「屏保作为壁纸」机制渲染到**真实壁纸层**——台前调度的 Event Shield 也盖不住，桌面始终可见。
> 配套菜单栏小工具，点一下即可调整速度 / 方向 / 视角 / 视野，实时生效。

[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

---

## 目录

- [系统要求](#系统要求)
- [快速开始](#快速开始)
- [使用说明](#使用说明)
- [更换自己的全景图](#更换自己的全景图)
- [卸载](#卸载)
- [常见问题 FAQ](#常见问题-faq)
- [工作原理](#工作原理)
- [项目结构](#项目结构)
- [开发](#开发)
- [许可证](#许可证)

---

## 系统要求

| 项目 | 要求 |
|---|---|
| 操作系统 | macOS 14+（macOS 26 Tahoe 上开发与验证） |
| 编译工具 | Xcode 命令行工具（提供 `swiftc`，`xcode-select --install`） |
| 硬件 | 任意支持 Metal 的 Mac（2012 年后基本都支持） |
| 素材 | 一张 360° 等距圆柱投影全景图（2:1 比例，如 8192×4096） |

---

## 快速开始

**方式一：下载 Release 包（推荐）**

1. 在 [Releases](../../releases) 页下载最新的 `LivePanoWallpaper-<版本>-macOS.zip` 并解压；
2. 在解压目录里打开终端，运行：

   ```bash
   ./install.sh
   ```

   脚本会自动完成：编译并安装屏保 → 编译并安装菜单栏工具 → 启用「屏保作为壁纸」→ 写入默认参数并启动。

3. 完成 🎉 桌面壁纸已切换为全景旋转壁纸。点菜单栏的「全景壁纸」图标即可调整。

**方式二：从源码安装**

```bash
git clone https://github.com/JackthinShin/LivePanoWallpaper.git
cd LivePanoWallpaper
./install.sh
```

> Release 包自带了示例全景图；从源码安装时若没有 `screensaver/Assets/pano.jpg`，
> 会使用仓库内置的**演示全景图**（程序化生成的 360° 无缝黄昏山景），同样开箱即用。

---

## 使用说明

点击菜单栏的「全景壁纸」图标，弹出控制菜单：

| 菜单项 | 选项 | 说明 |
|---|---|---|
| **旋转速度** | 不动 0°/s · 慢 2°/s · 标准 6°/s · 快 15°/s | 默认 6°/s |
| **旋转方向** | 顺时针 · 逆时针 | 默认顺时针 |
| **垂直视角** | 平视 0° · 微俯 -6° · 俯视 -15° | 默认 -6°，略俯增加临场感 |
| **视野** | 标准 85° · 广角 100° · 超广 115° | 默认 85° |
| **倾斜跟随** | 开关 + 实时姿态 | 用内置传感器让壁纸跟随笔记本姿态（见下） |
| **选择壁纸图片…** | 打开图库窗口 | 网格预览本地图库，点击即时切换（热加载） |

- **改动实时生效**，无需重启壁纸；设置自动保存，重启后保持。
- 参数保存在屏保沙箱容器内的配置文件
  `~/Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver/Data/tmp/pano_config.plist`，
  也可以直接改这个文件（plist 格式，键名为 `speed` / `direction` / `pitchDeg` / `fov`）。
- 菜单栏工具开机自启：在「系统设置 → 通用 → 登录项」里把 `PanoControl` 加入「登录时打开」即可。

### 选择壁纸（图库）

安装时已附带 4 张 8K 高清风景（黄昏草原/黄昏山地/森林阳光/雪原森林，CC0 免费），
自动导入图库目录 `~/Pictures/PanoWallpaper/` 并设为默认壁纸。

- 点菜单栏 **「选择壁纸图片…」**（⌘G）打开图库窗口，网格卡片预览、点击即切——热加载，无需重启屏保
- **添加自己的全景图**：把 2:1 等距柱状 jpg 放进 `~/Pictures/PanoWallpaper/`，窗口里立即出现
- 点选后图复制到屏保容器 `Data/tmp/pano_active.jpg`，屏保 0.1s 内检测并替换纹理

### 倾斜跟随（屏幕倾角驱动视角）

部分 Apple Silicon MacBook（M 系列）内置了一颗加速度计 + 陀螺仪（Bosch BMI286，未文档化）。
「倾斜跟随」读取它，让壁纸的视角跟随笔记本的姿态，像透过屏幕看全景：

- **前后倾斜**（抬起笔记本前缘）→ 壁纸俯仰（抬起看地面，回正看远方）
- **水平左右转**（整个底座平转）→ 壁纸视角左右转
- **旋转速度设为「不动 0°/s」**时效果最纯粹，只响应姿态

开启方法：菜单栏 →「倾斜跟随」→ 开启。**开启后先保持静止约 1 秒**（校准偏航零偏，菜单显示
「偏航校准中…」），随后即可倾斜/转动笔记本，壁纸 60Hz 实时跟随、自动抗抖滤波。

> 说明：
> - 前后俯仰来自加速度计（重力参考，绝对角度、稳定）；左右偏航来自陀螺仪 Z 轴积分
>   （加速度计测不了水平旋转），短时准确、长时间会有缓慢漂移，属该类方案的固有特性。
> - 数据通过共享内存（`Data/tmp/pano_sensors.bin`）60Hz 直达屏保渲染帧，零文件 IO。
> - 仅 M 系列部分机型有该传感器；无传感器时开启会提示失败。

---

## 更换自己的全景图

**推荐方式（热加载，无需重装）：**

1. 准备一张 **360° 等距圆柱投影** 的全景图（2:1 比例，如 8192×4096），文件格式 jpg；
2. 放进图库目录 `~/Pictures/PanoWallpaper/`；
3. 菜单栏「选择壁纸图片…」→ 点它即可切换。

**或者**（编译为默认壁纸，适合设为首选图）：

1. 覆盖 `screensaver/Assets/pano.jpg`；
2. 重新运行 `./install.sh`（或 `./screensaver/build_screensaver.sh --install`）。

说明：

- 图片最长边超过 **8192px** 会自动降采样到 8192，保证清晰度与性能的平衡；
- 球面贴图方向已校准（`flipU=true, flipV=false`），普通等距图直接可用；
- 贴图方向不正确的图会水平镜像或上下颠倒，见[开发](#开发)一节如何重新校准；
- 没有全景图时，Release 自带 4 张 CC0 高清风景可直接用。

---

## 卸载

```bash
./uninstall.sh
```

脚本会：停止菜单栏工具 → 删除屏保 → 删除菜单栏工具 → **把壁纸还原为安装前的状态** → 重启壁纸进程。

> 卸载会还原安装时自动备份的壁纸配置（`Index.plist.pre-livepano`）。
> 如果安装后你又手动换过壁纸，这里会回到安装那一刻的样子。

---

## 常见问题 FAQ

**Q1. 装了之后壁纸没变？**
先确认 `install.sh` 第三步输出了「已把桌面与待机壁纸切换为屏保」。若输出过，手动触发一次刷新：

```bash
killall WallpaperAgent legacyScreenSaver
```

几秒后桌面应变成全景壁纸。

**Q2. 菜单栏工具调设置没反应？**
参数通道依赖屏保沙箱容器。**先让全景壁纸出现过一次**（保证容器已创建），再点菜单调整。
可以检查配置文件是否已生成：

```bash
ls -la ~/Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver/Data/tmp/pano_config.plist
```

若文件存在且内容正确，但壁纸没变，试试 Q1 的刷新命令。

**Q3. 壁纸卡顿 / 转得不流畅？**
确认你的 Mac 支持 Metal（软件渲染会卡）。清晰度 8192 时较老机型可能吃力，可换一张更小的全景图。

**Q4. 台前调度（Stage Manager）打开时壁纸会被盖住吗？**
不会。屏保方案渲染在**真实壁纸层**，是系统自己的壁纸内容，Event Shield 只挡第三方窗口、不挡壁纸层。

**Q5. 系统设置里的屏幕保护程序列表怎么没有它？**
屏保安装在 `~/Library/Screen Savers/PanoScreenSaver.saver`。若列表没刷新，重启一下
「系统设置 → 屏幕保护程序」窗口即可看到「全景壁纸」。它同时出现在
「系统设置 → 锁定屏幕」的屏保选项里，可用来做锁屏屏保。

**Q6. 支持暂停吗？**
v1.0 起不提供暂停功能。屏保被系统当作壁纸持续渲染，暂停无法可靠实现（此前尝试过并已移除）。

**Q7. 支持视频 / Live 图 / 动态素材吗？**
当前只支持**静态 360° 全景图**。动态素材属于未来的扩展方向。

**Q8. 会联网 / 上传数据吗？**
不会。全部代码本地运行，无任何网络请求。

---

## 工作原理

### 1. 「屏保作为壁纸」：为什么用屏保而不是窗口

早期的窗口方案（普通 NSWindow 浮在桌面层）在 macOS 26 台前调度开启后会失效——
系统会在桌面层创建一个全屏 **Event Shield 窗口** 盖住第三方自定义壁纸，桌面区域又回到静态壁纸。

而 macOS 26 的壁纸系统允许把壁纸指向一个屏幕保护程序，系统把它渲染进**真实壁纸层**，
事件护栏只挡交互窗口、不挡壁纸层。这就是本方案的核心。

具体来说，系统设置里的开关在 macOS 26 已被移除，需要直接改壁纸库
`~/Library/Application Support/com.apple.wallpaper/Store/Index.plist`：
把桌面的壁纸条目设为

```
Provider     = com.apple.wallpaper.choice.screen-saver
Configuration = {"module": {"relative": "file://…/PanoScreenSaver.saver"}}   # 二进制 plist
```

`install.sh` 里的 `scripts/wallpaper.py` 负责安全地做这件事（自动备份、可还原）。

### 2. 参数通道：为什么不用 UserDefaults

屏保被 `legacyScreenSaver` 以**沙箱**方式加载，沙箱内的进程**读不到全局偏好设置**
（`CFPreferencesCopyAppValue` 一律返回 nil）——这也是早期版本「改 defaults 没反应」的根因。

验证过的可靠通道是屏保**自己的沙箱容器**：

- **低频参数**（速度/方向/视角/视野）：菜单栏工具写 `pano_config.plist`，屏保每 0.1s 轮询读取。
- **高频倾斜数据**（俯仰/偏航）：菜单栏工具写共享内存 `Data/tmp/pano_sensors.bin`，
  屏保**每渲染帧直接读**（60Hz、零文件 IO），保证倾斜跟随丝滑。

菜单栏工具会自动探测容器路径，所以「点一下立即生效」。

### 3. 球面渲染

`PanoScene.swift` 用 SceneKit 建一个半径 50 的球体，全景图贴**球内壁**，相机置于球心；
渲染回调里按 `速度 × 方向 × Δt` 推进相机朝向（经度），画面表现为水平平移。
相机不动、旋转的是朝向，等效于标准 Photo Sphere Viewer 的实现。

---

## 项目结构

```
LivePanoWallpaper/
├── install.sh                 # 一键安装（壁纸包导入 + 编译组件 + 启用壁纸 + 启动）
├── uninstall.sh               # 一键卸载（含壁纸配置还原）
├── wallpapers/                # 壁纸包（8K CC0 风景图，随 Release 分发，不进仓库）
├── scripts/
│   └── wallpaper.py           # 安全读写壁纸库 Index.plist（带备份/还原）
├── screensaver/               # 屏保方案（当前推荐）
│   ├── PanoScreenSaverView.swift   # ScreenSaverView 子类：加载图、渲染、轮询参数、热加载
│   ├── PanoScene.swift             # SceneKit 球面场景 + 自动旋转 + 倾斜叠加 + 换纹理
│   ├── SensorReader.swift          # 读共享内存（PanoControl 写入的倾斜数据，每帧 60Hz）
│   ├── build_screensaver.sh        # 编译 .saver → 安装到 ~/Library/Screen Savers/
│   └── Assets/
│       ├── pano.jpg                # 你的全景图（.gitignore 忽略，不提交）
│       └── demo_pano.jpg           # 内置演示全景图（程序生成，克隆即可用）
├── menubar/                   # 菜单栏控制工具 PanoControl
│   ├── main.swift                  # 状态栏菜单：速度/方向/视角/视野/倾斜跟随/选择壁纸
│   ├── TiltSensor.swift            # 读取内置 IMU（加速度计 + 陀螺仪，未文档化 IOKit HID）
│   ├── SensorWriter.swift          # 写共享内存（俯仰 + 偏航，60Hz）
│   ├── GalleryWindow.swift         # 「选择壁纸」图库窗口（网格卡片缩略图）
│   ├── Info.plist
│   └── build.sh                    # 编译 .app → 安装到 ~/Applications/
├── legacy/
│   └── window/                # 【已归档】窗口方案（台前调度下会被 Event Shield 挡住）
│       ├── main.swift / Support.swift / Info.plist / build.sh
│       └── README.md               # 弃用说明
└── tools/                     # 开发调试工具
    ├── gyro_monitor/               # 实时姿态监控（加速度计 + 陀螺仪可视化）
    ├── measure_power.sh            # powermetrics 功耗测量（评估动态壁纸耗电）
    ├── hdr2jpg.py                  # HDR 全景 → 等距 jpg（Reinhard 色调映射 + 方向修正）
    ├── make_demo_pano.py           # 生成内置演示全景图
    ├── make_synthetic.py           # 生成贴图方向校准用的合成等距图
    ├── analyze.py                  # 分析合成图的方位标识
    └── orient_test/                # 离屏渲染测试屏保方向
```

---

## 开发

### 构建命令

```bash
./screensaver/build_screensaver.sh --install   # 只编译安装屏保
./menubar/build.sh --install                   # 只编译安装菜单栏工具
./install.sh                                   # 全部 + 启用壁纸
```

编译只需 `swiftc`（Xcode 命令行工具），无包管理器依赖。

### 贴图方向校准

等距图贴球内壁会产生水平镜像 / 上下颠倒。`PanoScene.swift` 里有两个开关
`PanoScene.flipU / flipV`，默认 `flipU=true, flipV=false`（已校准）。

重新校准流程：用 `tools/make_synthetic.py` 生成带方位标识的合成等距图 →
`tools/orient_test` 离屏渲染并截图 → 用 `tools/analyze.py` 判断方向 → 调整开关。

### 诊断

- 屏保进程的 NSLog 输出（Metal 可用性、图片加载、参数读取）可配合
  `log stream --predicate 'process == "legacyScreenSaver"'` 查看。

---

## 许可证

[MIT](LICENSE)
