#!/bin/bash
# 测量当前功耗（GPU / CPU / 电池放电率），用于评估动态壁纸的耗电。
# 依赖: powermetrics（macOS 自带，需 root）。
#
# 用法:
#   sudo tools/measure_power.sh [采样秒数]     # 默认 30 秒
#
# 对比「动态壁纸」与「静态壁纸」的净耗电：
#   1. 动态壁纸时跑一次（本脚本）
#   2. 切回静态壁纸（scripts/wallpaper.py disable 或卸载）后再跑一次
#   3. 两次 GPU Power 之差 ≈ 动态壁纸的直接 GPU 开销
set -euo pipefail
cd "$(dirname "$0")"

SECS="${1:-30}"
SAMPLES=$SECS
LOG=$(mktemp /tmp/power_measure_XXXXXX.txt)
trap 'rm -f "$LOG"' EXIT

if [ "$(id -u)" -ne 0 ]; then
    echo "需要 root 权限：请用  sudo tools/measure_power.sh"
    exit 1
fi

echo "采样 ${SECS} 秒（每秒一次，powermetrics）…"
powermetrics -s gpu_power,cpu_power,battery -i 1000 -n "$SAMPLES" -f text > "$LOG" 2>/dev/null

echo ""
echo "============== 功耗统计（${SECS}s 平均）=============="

# 新版 powermetrics 字段形如 "GPU Power: 80 mW" 或 "Combined Power (CPU + GPU + ANE): 3868 mW"，
# 值都取倒数第二列（$(NF-1)）。grep 无匹配时管道返回非零，加 || true 防 set -e 退出。
avg() {
    grep "$1" "$LOG" | awk '{s+=$(NF-1); n++} END{if(n>0) printf "%.0f", s/n; else print "0"}' || true
}
maxv() {
    grep "$1" "$LOG" | awk 'BEGIN{m=0} {if($(NF-1)>m)m=$(NF-1)} END{print m}' || true
}

GPU=$(avg "GPU Power:")
GPUMAX=$(maxv "GPU Power:")
CPU=$(avg "CPU Power:")
COMBO=$(avg "Combined Power")

echo "GPU Power 平均 : ${GPU} mW   （峰值 ${GPUMAX} mW）"
echo "CPU Power 平均 : ${CPU} mW"
if [ "${COMBO}" != "0" ]; then
    echo "CPU+GPU+ANE 合计: ${COMBO} mW"
fi
echo "----------------------------------------------"
echo "参考: 静态壁纸时 GPU Power 通常 ≈ 0 mW，"
echo "      所以上面的 GPU 平均值基本就是动态壁纸的直接开销。"

echo ""
echo "============== 电池 / 屏幕 =============="
grep -iE "discharge|drain|backlight" "$LOG" | head -5 || echo "（battery 采样器未输出放电率）"
pmset -g batt | head -1
