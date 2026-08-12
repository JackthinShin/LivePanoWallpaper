#!/usr/bin/env python3
"""启用/关闭「屏保作为壁纸」——安全修改 macOS 壁纸库 Index.plist。

用法:
    wallpaper.py enable  <屏保 bundle 路径>
    wallpaper.py disable

背景:
    macOS 26 移除了系统设置里的「使用屏幕保护程序作为壁纸」开关，改为直接操作壁纸库
    ~/Library/Application Support/com.apple.wallpaper/Store/Index.plist：
    把 AllSpacesAndDisplays.Desktop/Idle 的壁纸条目指向我们的 .saver
    （Provider = com.apple.wallpaper.choice.screen-saver，
     Configuration 为一个二进制 plist：{'module': {'relative': 'file://…saver'}}）。

安全性:
    * enable 只在第一次创建备份 Index.plist.pre-livepano（安装前快照）。
    * disable 优先整体还原该备份；没有备份则把条目改回系统默认
      （com.apple.wallpaper.choice.macintosh，空配置）。
    * 只改动 Desktop/Idle 的 Choices[0]，其余字段（EncodedOptionValues/Shuffle/日期等）原样保留。
"""
import os
import plistlib
import shutil
import sys
import tempfile
from urllib.parse import quote

INDEX = os.path.expanduser("~/Library/Application Support/com.apple.wallpaper/Store/Index.plist")
BACKUP = INDEX + ".pre-livepano"
PROVIDER_SAVER = "com.apple.wallpaper.choice.screen-saver"
PROVIDER_DEFAULT = "com.apple.wallpaper.choice.macintosh"


def log(msg):
    print(msg, flush=True)


def load_index():
    if not os.path.exists(INDEX):
        sys.exit(f"错误: 找不到壁纸库 {INDEX}\n请先在「系统设置 → 壁纸」里随意设置一次壁纸，再重试。")
    with open(INDEX, "rb") as f:
        return plistlib.load(f)


def save_index(plist):
    os.makedirs(os.path.dirname(INDEX), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(INDEX), prefix=".index.", suffix=".plist")
    with os.fdopen(fd, "wb") as f:
        plistlib.dump(plist, f, fmt=plistlib.FMT_BINARY)
    shutil.copymode(INDEX, tmp)
    os.replace(tmp, INDEX)


def make_saver_choice(saver_path):
    """构造指向 .saver 的壁纸条目。"""
    url = "file://" + quote(os.path.abspath(saver_path), safe="/")
    cfg = plistlib.dumps({"module": {"relative": url}}, fmt=plistlib.FMT_BINARY)
    # Python 3 里 <data> 直接就是 bytes：写入时会被序列化为 <data>，读回也是 bytes
    return {
        "Configuration": cfg,
        "Files": [],
        "Provider": PROVIDER_SAVER,
    }


def make_default_choice():
    return {
        "Configuration": b"",
        "Files": [],
        "Provider": PROVIDER_DEFAULT,
    }


def enable(saver_path):
    if not os.path.isdir(saver_path) and not os.path.exists(saver_path):
        log(f"警告: 找不到屏保 bundle: {saver_path}")
    if not os.path.exists(BACKUP):
        shutil.copy2(INDEX, BACKUP)
        log(f"已备份原壁纸配置 → {BACKUP}")

    plist = load_index()
    try:
        section = plist["AllSpacesAndDisplays"]
    except KeyError:
        sys.exit("错误: Index.plist 结构不符合预期（没有 AllSpacesAndDisplays）。")
    choice = make_saver_choice(saver_path)

    changed = 0
    for key in ("Desktop", "Idle"):
        if key not in section:
            continue
        content = section[key].get("Content", {})
        choices = content.setdefault("Choices", [])
        if choices:
            choices[0] = choice
        else:
            choices.append(choice)
        changed += 1

    if changed == 0:
        log("警告: 未在 AllSpacesAndDisplays 里找到 Desktop/Idle 条目，请先在系统设置里设置一次壁纸。")
    else:
        save_index(plist)
        log(f"已把桌面与待机壁纸切换为屏保: {saver_path}")
        log("重启壁纸进程生效: killall WallpaperAgent legacyScreenSaver")


def disable():
    if os.path.exists(BACKUP):
        os.replace(BACKUP, INDEX)
        log("已整体还原安装前的壁纸配置（Index.plist.pre-livepano）。")
        log("注意: 若安装后你又手动换过壁纸，这里会回到安装那一刻的状态。")
        return

    if not os.path.exists(INDEX):
        log("未发现壁纸库，无需处理。")
        return
    plist = load_index()
    section = plist.get("AllSpacesAndDisplays", {})
    default_choice = make_default_choice()
    for key in ("Desktop", "Idle"):
        content = section.get(key, {}).get("Content", {})
        choices = content.get("Choices", [])
        if choices:
            choices[0] = default_choice
    save_index(plist)
    log("已把桌面壁纸改回系统默认。")
    log("重启壁纸进程生效: killall WallpaperAgent legacyScreenSaver")


def main():
    if len(sys.argv) < 2 or sys.argv[1] not in ("enable", "disable"):
        sys.exit(__doc__)
    cmd = sys.argv[1]
    if cmd == "enable":
        if len(sys.argv) < 3:
            sys.exit("用法: wallpaper.py enable <屏保 bundle 路径>")
        enable(sys.argv[2])
    else:
        disable()


if __name__ == "__main__":
    main()
