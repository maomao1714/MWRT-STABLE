#!/bin/bash

# DIY 脚本第一部分：添加自定义软件源
# 运行时机：在 MWRT 源码目录内，feeds update 执行之前

set -euo pipefail

echo "========================================"
echo " DONGZAI 固件工厂 - DIY Part 1"
echo " 添加自定义软件源 / 自定义软件包"
echo "========================================"

# ─────────────────────────────────────────────
# 自定义 Feeds
# ─────────────────────────────────────────────

echo ">>> 配置自定义 Feeds..."

# helloworld 已由 LEDE feeds.conf.default 提供
# 不重复添加

echo "src-git lucky https://github.com/gdy666/luci-app-lucky.git" \
    >> feeds.conf.default

# 最新 QModem
echo "src-git qmodem https://github.com/FUjr/QModem.git;main" \
    >> feeds.conf.default

# RTP2HTTPD
echo "src-git rtp2httpd https://github.com/stackia/rtp2httpd.git" \
    >> feeds.conf.default

echo ">>> 自定义 Feeds 添加完成"

# ─────────────────────────────────────────────
# msd_lite
# ─────────────────────────────────────────────

echo ">>> 加入 msd_lite..."

git clone --depth=1 \
    https://github.com/ximiTech/msd_lite \
    package/msd_lite

echo ">>> msd_lite 已加入"

# ─────────────────────────────────────────────
# IPTV 管理插件
# ─────────────────────────────────────────────

echo ">>> 加入 luci-app-iptv-manager..."

if [ -d "${GITHUB_WORKSPACE}/custom-packages/luci-app-iptv-manager" ]; then

    cp -r \
        "${GITHUB_WORKSPACE}/custom-packages/luci-app-iptv-manager" \
        package/luci-app-iptv-manager

    echo ">>> luci-app-iptv-manager 已加入"

else

    echo "[WARN] custom-packages/luci-app-iptv-manager 不存在"
    echo "[WARN] 跳过 IPTV Manager"

fi

# ─────────────────────────────────────────────
# OpenClash
# ─────────────────────────────────────────────

echo ">>> 加入 OpenClash..."

git clone --depth=1 \
    https://github.com/vernesong/OpenClash.git \
    /tmp/OpenClash

if [ -d "/tmp/OpenClash/luci-app-openclash" ]; then

    cp -r \
        /tmp/OpenClash/luci-app-openclash \
        package/

    echo ">>> OpenClash 已加入"

else

    echo "[WARN] OpenClash LuCI 目录不存在"

fi

rm -rf /tmp/OpenClash

# ─────────────────────────────────────────────
# SongLoft
#
# 新方案：
#
# 不再编译：
#   songloft-org/songloft.git
#
# 不再使用：
#   songloft-2.11.3.tar.xz
#   cf3e19842080...
#
# 改为：
#   1. 从作者仓库只获取 luci-app-songloft
#   2. 官方 Releases 获取最新 ARM64 完整版二进制
#   3. 官方 checksums.txt 校验
#   4. 创建 package/songloft
#   5. 保留原来的 songloft.init / songloft.config
#
# WH3000 / WH3000 Pro：
#   MT7981 ARM64
#   使用 songloft-linux-arm64
#
# RE-SP-01B：
#   MT7621 MIPS
#   不安装 SongLoft
# ─────────────────────────────────────────────

echo ""
echo "========================================"
echo " SongLoft 官方最新二进制版"
echo "========================================"

SONGLOFT_ROUTER_DIR="/tmp/songloft-for-router"
SONGLOFT_PKG_DIR="package/songloft"

case "${DEVICE:-}" in

    wh3000|wh3000pro)

        echo ">>> 当前设备：${DEVICE}"
        echo ">>> 架构：ARM64"
        echo ">>> 使用官方最新完整版：songloft-linux-arm64"

        # ─────────────────────────────────────
        # 拉取官方 router 仓库
        #
        # 这里只获取 LuCI 插件和官方 init/config。
        # 不再复制作者的 package/songloft，
        # 避免进入旧的 2.11.3 Git 编译流程。
        # ─────────────────────────────────────

        rm -rf "$SONGLOFT_ROUTER_DIR"

        git clone --depth=1 \
            https://github.com/songloft-org/songloft-for-router.git \
            "$SONGLOFT_ROUTER_DIR"

        # ─────────────────────────────────────
        # 加入 LuCI 插件
        # ─────────────────────────────────────

        if [ -d "$SONGLOFT_ROUTER_DIR/openwrt/luci-app-songloft" ]; then

            cp -r \
                "$SONGLOFT_ROUTER_DIR/openwrt/luci-app-songloft" \
                package/luci-app-songloft

            echo ">>> luci-app-songloft 已加入"

        else

            echo "[ERROR] 找不到 luci-app-songloft"
            exit 1

        fi

        # ─────────────────────────────────────
        # 创建新的二进制 SongLoft package
        # ─────────────────────────────────────

        rm -rf "$SONGLOFT_PKG_DIR"

        mkdir -p \
            "$SONGLOFT_PKG_DIR/files" \
            "$SONGLOFT_PKG_DIR/files/usr/bin"

        # ─────────────────────────────────────
        # init/config 由 luci-app-songloft 的
        # root/etc/ 目录自动安装，
        # package/songloft 只负责安装二进制。
        # ─────────────────────────────────────


        # ─────────────────────────────────────
        # 下载官方最新 ARM64 完整版
        #
        # 官方：
        # https://github.com/songloft-org/songloft
        #
        # latest/download 会自动指向最新 Release。
        # ─────────────────────────────────────

        SONGLOFT_BIN_URL="https://github.com/songloft-org/songloft/releases/latest/download/songloft-linux-arm64"
        SONGLOFT_CHECKSUM_URL="https://github.com/songloft-org/songloft/releases/latest/download/checksums.txt"

        SONGLOFT_BIN="$SONGLOFT_PKG_DIR/files/usr/bin/songloft"
        SONGLOFT_CHECKSUMS="/tmp/songloft-checksums.txt"

        echo ">>> 下载官方最新 SongLoft ARM64..."

        # ─────────────────────────────────────
        # 带多轮重试的下载器
        #
        # 背景：
        #   GitHub Releases 资产会 302 跳转到
        #   objects.githubusercontent.com，
        #   在大文件刚下载完成后，紧接着的第二个
        #   连接偶发被重置，curl 报：
        #     (56) Connection died, tried 5 times
        #
        #   旧实现的 --retry 默认不覆盖 exit 56，
        #   因此小文件（checksums.txt）一旦断连
        #   就直接判死，整个 DIY1 失败。
        #
        # 现在的策略：
        #   1. --retry-all-errors 让 curl 也重试 56
        #   2. --http1.1 规避 HTTP/2 连接复用崩溃
        #   3. bash 层再套 5 轮，每轮间隔 10 秒
        #   4. curl 不可用时自动回退 wget
        # ─────────────────────────────────────
        songloft_fetch() {

            local url="$1"
            local out="$2"
            local max_time="${3:-300}"
            local round

            for round in 1 2 3 4 5; do

                rm -f "$out"

                if command -v curl >/dev/null 2>&1; then

                    if curl -fL \
                        --http1.1 \
                        --retry 3 \
                        --retry-all-errors \
                        --retry-delay 2 \
                        --connect-timeout 20 \
                        --max-time "$max_time" \
                        "$url" \
                        -o "$out"; then

                        echo ">>> 下载成功（第 ${round} 轮）：$url"
                        return 0

                    fi

                elif command -v wget >/dev/null 2>&1; then

                    if wget \
                        --tries=5 \
                        --timeout=30 \
                        -O "$out" \
                        "$url"; then

                        echo ">>> 下载成功（第 ${round} 轮）：$url"
                        return 0

                    fi

                else

                    echo "[ERROR] 系统没有 curl 或 wget"
                    return 1

                fi

                echo "[WARN] 第 ${round} 轮下载失败，10 秒后重试：$url"
                sleep 10

            done

            echo "[ERROR] 已重试 5 轮仍失败：$url"
            return 1

        }

        if ! songloft_fetch "$SONGLOFT_BIN_URL" "$SONGLOFT_BIN" 300; then

            echo "[ERROR] SongLoft ARM64 二进制下载失败"
            exit 1

        fi

        # ─────────────────────────────────────
        # checksums.txt 拿不到时的兜底
        #
        # GitHub Releases API 会返回每个资产的
        # sha256 digest，可当作官方校验值使用。
        # ─────────────────────────────────────
        if ! songloft_fetch "$SONGLOFT_CHECKSUM_URL" "$SONGLOFT_CHECKSUMS" 120; then

            echo "[WARN] checksums.txt 下载失败，改用 GitHub API digest 兜底..."

            SONGLOFT_API_DIGEST="$(
                curl -fsSL \
                    --http1.1 \
                    --retry 3 \
                    --retry-all-errors \
                    --retry-delay 2 \
                    --connect-timeout 20 \
                    --max-time 60 \
                    "https://api.github.com/repos/songloft-org/songloft/releases/latest" \
                | python3 -c '
import json, sys
data = json.load(sys.stdin)
for asset in data.get("assets", []):
    if asset.get("name") == "songloft-linux-arm64":
        print((asset.get("digest") or "").replace("sha256:", ""))
        break
' 2>/dev/null || true
            )"

            if printf '%s' "$SONGLOFT_API_DIGEST" | grep -Eq '^[0-9a-f]{64}$'; then

                echo ">>> 使用 API digest 作为校验值：$SONGLOFT_API_DIGEST"
                printf '%s  songloft-linux-arm64\n' "$SONGLOFT_API_DIGEST" > "$SONGLOFT_CHECKSUMS"

            else

                echo "[ERROR] checksums.txt 与 GitHub API digest 均不可用，无法校验"
                exit 1

            fi

        fi

        # ─────────────────────────────────────
        # 检查二进制文件
        # ─────────────────────────────────────

        if [ ! -s "$SONGLOFT_BIN" ]; then

            echo "[ERROR] SongLoft ARM64 二进制下载失败"
            exit 1

        fi

        echo ">>> SongLoft ARM64 下载成功"

        # ─────────────────────────────────────
        # 官方 SHA256 校验
        # ─────────────────────────────────────

        echo ">>> 校验官方 SongLoft SHA256..."

        SONGLOFT_EXPECTED_SHA256="$(
            grep 'songloft-linux-arm64$' "$SONGLOFT_CHECKSUMS" \
                | awk '{print $1}' \
                | head -n 1
        )"

        if [ -z "$SONGLOFT_EXPECTED_SHA256" ]; then

            echo "[ERROR] checksums.txt 中找不到 songloft-linux-arm64"
            echo ">>> checksums.txt 内容："
            cat "$SONGLOFT_CHECKSUMS"
            exit 1

        fi

        SONGLOFT_ACTUAL_SHA256="$(
            sha256sum "$SONGLOFT_BIN" \
                | awk '{print $1}'
        )"

        echo ">>> 官方 SHA256：$SONGLOFT_EXPECTED_SHA256"
        echo ">>> 实际 SHA256：$SONGLOFT_ACTUAL_SHA256"

        if [ "$SONGLOFT_EXPECTED_SHA256" != "$SONGLOFT_ACTUAL_SHA256" ]; then

            echo "[ERROR] SongLoft SHA256 校验失败"
            exit 1

        fi

        echo ">>> SongLoft SHA256 校验通过"

        # ─────────────────────────────────────
        # 设置可执行权限
        # ─────────────────────────────────────

        chmod 0755 "$SONGLOFT_BIN"

        # ─────────────────────────────────────
        # 创建二进制版 package/songloft/Makefile
        #
        # 注意：
        # 包名仍然叫 songloft。
        #
        # 这样现有：
        #   luci-app-songloft
        #
        # 中的：
        #   LUCI_DEPENDS:=+songloft
        #
        # 无需修改。
        # ─────────────────────────────────────

                cat > "$SONGLOFT_PKG_DIR/Makefile" << 'EOF'
include $(TOPDIR)/rules.mk

PKG_NAME:=songloft
PKG_VERSION:=9999
PKG_RELEASE:=1

PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=songloft-for-router contributors

include $(INCLUDE_DIR)/package.mk

define Package/songloft
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Songloft official ARM64 binary
  URL:=https://github.com/songloft-org/songloft
  DEPENDS:=+ca-bundle
endef

define Package/songloft/description
  Songloft official prebuilt ARM64 binary.
endef

define Build/Prepare
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/songloft/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/usr/bin/songloft $(1)/usr/bin/songloft
endef

$(eval $(call BuildPackage,songloft))
EOF

        # ─────────────────────────────────────
        # 删除临时源码仓库
        # ─────────────────────────────────────

        rm -rf "$SONGLOFT_ROUTER_DIR"
        rm -f "$SONGLOFT_CHECKSUMS"

        echo ">>> SongLoft 官方最新 ARM64 二进制 package 已准备完成"

        ;;

    re-sp-01b)

        echo ">>> 当前设备：RE-SP-01B"
        echo ">>> 架构：MT7621 / MIPS"
        echo ">>> 官方 SongLoft 当前没有对应 MIPS 二进制"
        echo ">>> 跳过 SongLoft"

        rm -rf \
            package/songloft \
            package/luci-app-songloft

        ;;

    *)

        echo ">>> 当前 DEVICE=${DEVICE:-未设置}"
        echo ">>> 未启用 SongLoft ARM64 二进制"

        rm -rf \
            package/songloft \
            package/luci-app-songloft

        ;;

esac

# ─────────────────────────────────────────────
# SongLoft 最终检查
# ─────────────────────────────────────────────

if [ "${DEVICE:-}" = "wh3000" ] || \
   [ "${DEVICE:-}" = "wh3000pro" ]; then

    echo ""
    echo "========================================"
    echo " SongLoft 最终检查"
    echo "========================================"

    if [ ! -f "package/songloft/Makefile" ]; then
        echo "[ERROR] package/songloft/Makefile 不存在"
        exit 1
    fi

    if [ ! -x "package/songloft/files/usr/bin/songloft" ]; then
        echo "[ERROR] 官方 SongLoft ARM64 二进制不存在或不可执行"
        exit 1
    fi

    if [ ! -d "package/luci-app-songloft" ]; then
        echo "[ERROR] luci-app-songloft 不存在"
        exit 1
    fi

    echo "  ✓ songloft Makefile"
    echo "  ✓ 官方 ARM64 二进制"
    echo "  ✓ luci-app-songloft（含 init/config）"

    echo ""
    echo ">>> SongLoft 已切换为官方最新 ARM64 二进制模式"
    echo ">>> 不再编译 songloft 2.11.3 Git 源码"

else

    echo ">>> 当前设备不启用 SongLoft ARM64"

fi

# ─────────────────────────────────────────────
# luci-app-webdav
# ─────────────────────────────────────────────

echo ">>> 加入 luci-app-webdav..."

git clone --depth=1 \
    -b openwrt-24.10 \
    https://github.com/sbwml/luci-app-webdav.git \
    package/luci-app-webdav

echo ">>> luci-app-webdav 已加入"

# ─────────────────────────────────────────────
# RE-SP-01B：
# 扩展原厂 32MB SPI-NOR 可用固件空间
#
# 注意：
# 这个修改与 Linux 内核版本无关。
# 因此继续保留。
# ─────────────────────────────────────────────

echo ""
echo "========================================"
echo " RE-SP-01B 分区检查"
echo "========================================"

DTS="target/linux/ramips/dts/mt7621_jdcloud_re-sp-01b.dts"
MK="target/linux/ramips/image/mt7621.mk"

if [ "${DEVICE:-}" = "re-sp-01b" ]; then

    if [ ! -f "$DTS" ]; then

        echo "[WARN] DTS 不存在：$DTS"
        echo "[WARN] 跳过 RE-SP-01B 分区修改"

    elif [ ! -f "$MK" ]; then

        echo "[WARN] MK 不存在：$MK"
        echo "[WARN] 跳过 RE-SP-01B 分区修改"

    else

        python3 << 'PYEOF'

import re
import os

DTS = 'target/linux/ramips/dts/mt7621_jdcloud_re-sp-01b.dts'
MK  = 'target/linux/ramips/image/mt7621.mk'

# ─────────────────────────────────────────────
# DTS
# ─────────────────────────────────────────────

print(">>> 检查 RE-SP-01B DTS...")

with open(DTS, 'r', encoding='utf-8') as f:
    src = f.read()

orig = src

# firmware 分区扩大到完整 32MB 可用空间

src = src.replace(
    'reg = <0x50000 0x1ab0000>',
    'reg = <0x50000 0x1fb0000>'
)

# 删除 mini 分区

src = re.sub(
    r'\n\s*partition@1b00000\s*\{[^}]*\}\s*;',
    '',
    src,
    flags=re.DOTALL
)

# 删除 OEM 分区

src = re.sub(
    r'\n\s*partition@1f00000\s*\{[^}]*\}\s*;',
    '',
    src,
    flags=re.DOTALL
)

if src != orig:

    with open(DTS, 'w', encoding='utf-8') as f:
        f.write(src)

    print("  ✓ DTS 分区已经扩展")

else:

    print("  [OK] DTS 无需修改")

# ─────────────────────────────────────────────
# mt7621.mk
# ─────────────────────────────────────────────

print(">>> 检查 RE-SP-01B IMAGE_SIZE...")

with open(MK, 'r', encoding='utf-8') as f:
    src = f.read()

orig = src

new = re.sub(
    r'(define Device/jdcloud_re-sp-01b.*?^endef)',
    lambda m:
        m.group(0).replace(
            'IMAGE_SIZE := 27328k',
            'IMAGE_SIZE := 32448k'
        ),
    src,
    flags=re.DOTALL | re.MULTILINE
)

if new != orig:

    with open(MK, 'w', encoding='utf-8') as f:
        f.write(new)

    print("  ✓ IMAGE_SIZE：27328k → 32448k")

else:

    print("  [OK] IMAGE_SIZE 无需修改")


print(">>> RE-SP-01B 分区处理完成")

PYEOF

    fi

else

    echo ">>> 当前设备不是 RE-SP-01B"
    echo ">>> 跳过 RE-SP-01B 分区修改"

fi

# ─────────────────────────────────────────────
# 不再进行 Linux 6.18 WED patch 暴力删除
#
# 原来的 Fix-1 已取消。
#
# 原因：
# 当前使用 LEDE master，
# 内核版本应该由 LEDE target 自己决定。
#
# 不应该再删除：
# target/linux/mediatek/patches-6.18/
# 中的 941~949 patch。
# ─────────────────────────────────────────────

echo ""
echo ">>> 跳过历史 Linux 6.18 WED patch 清理"
echo ">>> 使用 LEDE 当前 target/kernel 组合"

# ─────────────────────────────────────────────
# QMI WWAN 驱动 6.18 兼容修复（定向，最小改动）
#
# 背景：
#   LEDE 自带的 package/wwan/driver/quectel_QMI_WWAN
#   （qmi_wwan_q 1.2.9）仍在调用 hrtimer_init()。
#   Linux 6.18 已移除该 API，编译报：
#     error: implicit declaration of function 'hrtimer_init'
#
#   QModem feed 里虽然有已修好的新版，但 feeds install
#   会提示 "Not overriding core package"，实际编译的仍是
#   LEDE 内置这份，所以必须在源码上定点修复。
#
# 修法与上游 QModem 一致：
#   6.17+ 用 hrtimer_setup()，更老内核保留原写法。
#   已打过补丁则跳过；找不到目标行会明确报错。
# ─────────────────────────────────────────────

echo ""
echo ">>> 检查 QMI WWAN 驱动与 6.18 内核的兼容性"

QMI_SRC="package/wwan/driver/quectel_QMI_WWAN/src/qmi_wwan_q.c"

if [ ! -f "$QMI_SRC" ]; then

    echo ">>> [WARN] 未找到 $QMI_SRC，跳过 QMI 驱动兼容修复"

elif grep -q "hrtimer_setup(&priv->agg_hrtimer" "$QMI_SRC"; then

    echo ">>> QMI 驱动已兼容 6.18，无需修改"

else

    python3 - "$QMI_SRC" <<'PYEOF'
import re
import sys

path = sys.argv[1]

with open(path, "r", encoding="utf-8", newline="") as f:
    src = f.read()

if "hrtimer_setup(&priv->agg_hrtimer" in src:
    print(">>> QMI 驱动已兼容 6.18，无需修改")
    sys.exit(0)

pattern = re.compile(
    r"([ \t]*)hrtimer_init\(&priv->agg_hrtimer, CLOCK_MONOTONIC, HRTIMER_MODE_REL\);\n"
    r"[ \t]*priv->agg_hrtimer\.function = rmnet_usb_tx_agg_timer_cb;"
)

replacement = (
    "#if LINUX_VERSION_CODE >= KERNEL_VERSION(6,17,0)\n"
    "{indent}hrtimer_setup(&priv->agg_hrtimer, rmnet_usb_tx_agg_timer_cb, CLOCK_MONOTONIC, HRTIMER_MODE_REL);\n"
    "#else\n"
    "{indent}hrtimer_init(&priv->agg_hrtimer, CLOCK_MONOTONIC, HRTIMER_MODE_REL);\n"
    "{indent}priv->agg_hrtimer.function = rmnet_usb_tx_agg_timer_cb;\n"
    "#endif"
)

def _patch(match):
    return replacement.format(indent=match.group(1))

src, n = pattern.subn(_patch, src, count=1)

if n != 1:
    sys.stderr.write("QMI: 未找到 hrtimer_init 目标语句，源码可能已变化\n")
    sys.exit(1)

with open(path, "w", encoding="utf-8", newline="") as f:
    f.write(src)

print(">>> QMI 驱动已按 6.17+ 规则修复 hrtimer 初始化")
PYEOF

fi

# ─────────────────────────────────────────────
# mac80211 backports 与 Linux 6.18.66 内核 API 适配
#
# 背景（2026-12-03 wh3000 #71 / wh3000pro #72）：
#   两台设备都在「编译固件」步骤失败，同一个根因：
#     package/kernel/mac80211/compile
#     backports-6.18.39 net/wireless/core.c:1674
#     error: too few arguments to function 'wireless_nlevent_flush'
#   内核已升到 6.18.66，其 include/net/iw_handler.h 把
#     wireless_nlevent_flush(void) 改成了
#     wireless_nlevent_flush(struct net *net)（6.18.66 引入，
#     6.18.65 及之前仍是无参版），而 backports 6.18.39 的
#     cfg80211_netdev_notifier_call 还按旧签名无参调用。
#   上游主线内核 6.18.66 的同一位置已改为
#     wireless_nlevent_flush(dev_net(dev))，照此修复。
#
# 修法：
#   给 LEDE 的 mac80211 包加一个 patches/build 补丁
#   （与上游 503-backports-adapt-stable-wireless-apis.patch
#   同一机制，Build/Prepare 时由 patch-kernel.sh 打上）：
#   6.18.66+ 传 dev_net(dev)，更老内核保留无参调用，
#   不改变任何功能，只适配内核头文件的新签名。
#   幂等：补丁文件已存在则跳过；上游已修（patches/build 或
#   patches-common 里已有 wireless_nlevent_flush 相关补丁）则跳过；
#   backports 版本不是 6.18.39 时只警告不写补丁，避免
#   上下文对不上导致 Build/Prepare 失败（届时按实际日志复查）。
#   注意（2026-12-05 wh3000pro #76）：上游 LEDE 在 cd2addbf
#   （mac80211: fix cfg80211 build with netns-scoped WEXT flush）
#   把同款修复放进了 patches-common/100-*.patch；若只检查
#   patches/build 会漏检，本补丁先打上会改掉同一行，导致上游
#   补丁 Hunk #1 FAILED（net/wireless/core.c:1661 上下文对不上）
#   而整个 mac80211 编译失败，故两个目录都要检查。
# ─────────────────────────────────────────────

echo ""
echo ">>> 检查 mac80211 backports 与内核 6.18.66 的兼容性"

MAC80211_PATCH_DIR="package/kernel/mac80211/patches/build"
MAC80211_FIX_PATCH="$MAC80211_PATCH_DIR/999-fix-wireless-nlevent-flush-6.18.66.patch"
# 上游的同款修复可能放在 patches/build 或 patches-common（LEDE cd2addbf
# 放在 patches-common/100-cfg80211-handle-netns-scoped-wext-flush.patch），
# 两个目录都要查，否则本补丁会先改掉同一行、导致上游补丁打不上。
MAC80211_PATCH_COMMON_DIR="package/kernel/mac80211/patches-common"

if grep -rq "wireless_nlevent_flush" "$MAC80211_PATCH_DIR" "$MAC80211_PATCH_COMMON_DIR" 2>/dev/null; then

    echo ">>> 上游 mac80211 已处理 wireless_nlevent_flush，无需补丁"

elif ! grep -q '^PKG_VERSION:=6.18.39$' package/kernel/mac80211/Makefile; then

    echo ">>> [WARN] backports 版本不是 6.18.39，跳过 wireless_nlevent_flush 补丁"
    echo ">>> [WARN] 请按实际编译日志复查该版本是否仍需适配"

else

    mkdir -p "$MAC80211_PATCH_DIR"

    cat > "$MAC80211_FIX_PATCH" << 'PATCHEOF'
--- a/net/wireless/core.c
+++ b/net/wireless/core.c
@@ -1661,7 +1661,11 @@
 		return NOTIFY_DONE;
 	}
 
-	wireless_nlevent_flush();
+#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 18, 66)
+	wireless_nlevent_flush(dev_net(dev));
+#else
+	wireless_nlevent_flush();
+#endif
 
 	return NOTIFY_OK;
 }
PATCHEOF

    echo ">>> mac80211 wireless_nlevent_flush 补丁已写入：$MAC80211_FIX_PATCH"

fi

# ─────────────────────────────────────────────
# 不再修改 crypto.mk
#
# 原来的 Fix-4 针对 Linux 6.18.49+
# libpoly1305.ko 打包问题。
#
# 当前不预先修改 LEDE crypto.mk。
# 如果当前稳定内核真实出现该问题，
# 再根据实际日志进行精确修复。
# ─────────────────────────────────────────────

echo ">>> 跳过历史 libpoly1305.ko 补丁"

# ─────────────────────────────────────────────
# APK 依赖版本归一化（2026-12-11 wh3000 #83 / wh3000pro #84）
#
# 现象：
#   两台都在打包 wpad-openssl 时失败：
#     ERROR: info field 'depends' has invalid value:
#       dependency format is invalid
#   apk mkpkg 的 depends 里是
#     hostapd-common=2024-09-15-5ace39b0-r1
#   而 hostapd-common 包本身的版本经 scripts/apk-version.sh
#   归一化后是 2024.09.15~5ace39b0-r1。
#
# 根因：
#   上游 include/package-ipkg.mk 的 ApkDepends 只给依赖约束
#   补 -r 后缀，没有像 apk-version.sh 那样把日期型版本
#   （YYYY-MM-DD-<hash>）归一化成 apk 合法格式
#   （YYYY.MM.DD~<hash>），新版 apk 直接拒绝打包。
#   hostapd 的 EXTRA_DEPENDS 正是这种日期型钉版，
#   其他同类钉版也会撞上，所以修在 ApkDepends 这一处。
#
# 修法：
#   给 ApkDepends 的 sed 加两条与 apk-version.sh 对齐的
#   归一化：日期 YYYY-MM-DD -> YYYY.MM.DD；
#   -<7位以上十六进制>-rN -> ~<hash>-rN。
#   已是合法格式的约束（kernel=6.18.67~<hash>-r1、
#   ucode>=2022.03.22 等）不受影响，不改变任何功能。
#   幂等：已含归一化表达式则跳过；上游改了 ApkDepends
#   原文导致对不上时只警告不硬改，按实际日志复查。
# ─────────────────────────────────────────────

echo ">>> 检查 APK 依赖版本归一化"

python3 - << 'PYEOF'
import pathlib
path = pathlib.Path("include/package-ipkg.mk")
text = path.read_text()
old = r"s/([<>=][^ ]*)-([0-9]+)( |$$)/\1-r\2\3/g"
new = (r"s/([<>=][0-9]{4})-([0-9]{2})-([0-9]{2})/\1.\2.\3/g; "
       + old
       + r"; s/-([0-9a-f]{7,})(-r[0-9]+)( |$$)/~\1\2\3/g")
if "[0-9]{4}" in text:
    print(">>> 上游 ApkDepends 已含日期归一化，无需补丁")
elif text.count(old) == 1:
    path.write_text(text.replace(old, new))
    print(">>> APK 依赖版本归一化补丁已写入 include/package-ipkg.mk")
else:
    print(">>> [WARN] ApkDepends 原文与预期不符，跳过归一化补丁")
    print(">>> [WARN] 请按实际编译日志复查上游是否已改此逻辑")
PYEOF

# ─────────────────────────────────────────────
# 条件依赖取反逻辑（2026-12-17 wh3000 #92 / wh3000pro #93）
#
# 现象：
#   两台都在最后 package/install 阶段失败：
#     ERROR: unable to select packages:
#       kmod-ovpn-backports (no such package):
#         required by: openvpn-openssl-2.7.4-r6[kmod-ovpn-backports]
#   固件本身已编完。配置里 DCO 是关的
#   （# CONFIG_OPENVPN_openssl_ENABLE_DCO is not set，
#   openvpn 实际也是 --disable-dco 编译），
#   内核 6.18 又自带 ovpn，kmod-ovpn-backports 因
#   @!OVPN_IN_TREE 不可用，本就不该出现在依赖里。
#
# 根因：
#   上游 packages feed 的 openvpn 依赖写的是
#     +(OPENVPN_$(1)_ENABLE_DCO&&OVPN_IN_TREE):kmod-ovpn
#     +(OPENVPN_$(1)_ENABLE_DCO&&!OVPN_IN_TREE):kmod-ovpn-backports
#   而 include/package-ipkg.mk 的 filter_deps 处理取反有 bug：
#   dep_rem 先把条件里的 ! 全部删掉，dep_if 再看原条件里
#   有没有 !，有就把整个条件取反。于是
#   (ENABLE_DCO && !OVPN_IN_TREE) 被算成
#   NOT(ENABLE_DCO && OVPN_IN_TREE)，DCO 关闭时反而为真，
#   kmod-ovpn-backports 被硬塞进 openvpn 的 apk 依赖，
#   但这个包在 6.18 下根本不存在，安装阶段直接失败。
#   同类复合条件（&& 里带 !）都会中招，所以修在
#   filter_deps 这一处，不去改 openvpn 的依赖写法。
#
# 修法：
#   dep_rem 不再删 !；新增 dep_term 逐项求值，
#   !COND 在 COND 未启用时为真、否则为假；
#   dep_and 改用 dep_term；dep_if 统一走 dep_pos，
#   不再对整个条件取反。原来的 +!COND:pkg 写法
#   行为不变，复合条件恢复本意：
#   DCO 关时两个 ovpn 包都不进依赖，DCO 开时按
#   内核是否自带 ovpn 二选一。不改变任何软件包功能。
#   幂等：已含 dep_term 则跳过；上游改了这几行
#   原文导致对不上时只警告不硬改，按实际日志复查。
#
# 第二版（2026-12-17 wh3000 #94）：
#   第一版 dep_and 沿用上游的 subst 空格转逗号拼
#   $(and ...) 的写法，但 $$(call dep_term,...)
#   里 call 后面的空格也被 subst 换成了逗号，
#   变成 $(call,dep_term,...)，求值恒为空，
#   结果所有条件依赖全被丢弃：runc 的
#   +KERNEL_SECCOMP_FILTER:libseccomp 没进依赖，
#   打包时报 missing libseccomp.so.2。
#   改法：dep_term 恒返回 y/n（不返回空，避免
#   foreach 把空项吞掉），dep_and 直接看结果里
#   有没有 n，不再拼 $(and ...)。本地 make 实测
#   runc、ovpn 两种 DCO 状态、+!COND、||、多依赖
#   真值表均正确。
# ─────────────────────────────────────────────

echo ">>> 检查条件依赖取反逻辑"

python3 - << 'PYEOF'
import pathlib
path = pathlib.Path("include/package-ipkg.mk")
text = path.read_text()
replacements = [
    (
        "dep_rem=$(subst !,,$(subst $(strip $(PARENL)),,"
        "$(subst $(strip $(PARENR)),,$(word 1,$(call dep_split,$(1))))))",
        "dep_rem=$(subst $(strip $(PARENL)),,"
        "$(subst $(strip $(PARENR)),,$(word 1,$(call dep_split,$(1)))))",
    ),
    (
        "dep_and=dep_and_res:=$$(and $(subst $(space),$(comma),"
        "$(foreach cond,$(subst &&, ,$(1)),$$(CONFIG_$(cond)))))",
        "dep_term=$(if $(filter !%,$(1)),"
        "$(if $(CONFIG_$(patsubst !%,%,$(1))),n,y),"
        "$(if $(CONFIG_$(1)),y,n))\n"
        "dep_and=dep_and_res:=$(if $(filter n,"
        "$(foreach cond,$(subst &&, ,$(1)),"
        "$(call dep_term,$(cond)))),,y)",
    ),
    (
        "dep_if=$(if $(findstring !,$(1)),"
        "$(call dep_neg,$(1)),$(call dep_pos,$(1)))",
        "dep_if=$(call dep_pos,$(1))",
    ),
]
if "dep_term" in text:
    print(">>> 上游 filter_deps 已含 dep_term，无需补丁")
elif all(text.count(old) == 1 for old, _ in replacements):
    for old, new in replacements:
        text = text.replace(old, new)
    path.write_text(text)
    print(">>> 条件依赖取反补丁已写入 include/package-ipkg.mk")
else:
    print(">>> [WARN] filter_deps 原文与预期不符，跳过取反补丁")
    print(">>> [WARN] 请按实际编译日志复查上游是否已改此逻辑")
PYEOF

# ─────────────────────────────────────────────
# kmod-lib-xor 新模块名（2026-12-21 wh3000 #101 / wh3000pro #102）
#
# 现象：
#   两台都在「编译固件」步骤打包 kmod-lib-xor 时失败：
#     Package kmod-lib-xor is missing dependencies
#       for the following libraries:
#     xor-neon-arm64.ko
#
# 根因：
#   内核 6.18.69 把 arm64 的 NEON XOR 模块改名为
#   arch/arm64/lib/xor-neon-arm64.ko（日志中
#   LD [M] arch/arm64/lib/xor-neon-arm64.o），
#   crypto/xor.ko 依赖它。而上游
#   package/kernel/linux/modules/lib.mk 的 lib-xor
#   只检查旧名 xor-neon.ko，查不到就走 else 分支、
#   只打包 crypto/xor.ko，依赖检查发现缺
#   xor-neon-arm64.ko 直接报错。
#
# 修法：
#   给 lib-xor 加一个 xor-neon-arm64.ko 分支，
#   把新模块一并打包并加入 AUTOLOAD；旧名分支和
#   无 NEON 分支保持原样，不改变任何软件包功能，
#   只是把本该进包的模块收进来。
#   幂等：已含 xor-neon-arm64 则跳过；上游改了
#   lib-xor 原文导致对不上时只警告不硬改，
#   按实际日志复查。
# ─────────────────────────────────────────────

echo ">>> 检查 kmod-lib-xor 模块名适配"

python3 - << 'PYEOF'
import pathlib
path = pathlib.Path("package/kernel/linux/modules/lib.mk")
text = path.read_text()
old = (
    "ifneq ($(wildcard $(LINUX_DIR)/arch/$(LINUX_KARCH)/lib/xor-neon.ko),)\n"
    "  FILES:= \\\n"
    "    $(LINUX_DIR)/crypto/xor.ko \\\n"
    "    $(LINUX_DIR)/arch/$(LINUX_KARCH)/lib/xor-neon.ko\n"
    "  AUTOLOAD:=$(call AutoProbe,xor-neon xor)\n"
    "else\n"
)
new = (
    "ifneq ($(wildcard $(LINUX_DIR)/arch/$(LINUX_KARCH)/lib/xor-neon.ko),)\n"
    "  FILES:= \\\n"
    "    $(LINUX_DIR)/crypto/xor.ko \\\n"
    "    $(LINUX_DIR)/arch/$(LINUX_KARCH)/lib/xor-neon.ko\n"
    "  AUTOLOAD:=$(call AutoProbe,xor-neon xor)\n"
    "else ifneq ($(wildcard $(LINUX_DIR)/arch/$(LINUX_KARCH)/lib/xor-neon-arm64.ko),)\n"
    "  FILES:= \\\n"
    "    $(LINUX_DIR)/crypto/xor.ko \\\n"
    "    $(LINUX_DIR)/arch/$(LINUX_KARCH)/lib/xor-neon-arm64.ko\n"
    "  AUTOLOAD:=$(call AutoProbe,xor-neon-arm64 xor)\n"
    "else\n"
)
if "xor-neon-arm64" in text:
    print(">>> 上游 lib-xor 已含 xor-neon-arm64，无需补丁")
elif text.count(old) == 1:
    path.write_text(text.replace(old, new))
    print(">>> kmod-lib-xor 模块名补丁已写入 package/kernel/linux/modules/lib.mk")
else:
    print(">>> [WARN] lib-xor 原文与预期不符，跳过模块名补丁")
    print(">>> [WARN] 请按实际编译日志复查上游是否已改此逻辑")
PYEOF

# ─────────────────────────────────────────────
# 完成
# ─────────────────────────────────────────────

echo ""
echo "========================================"
echo " ✅ DIY Part 1 完成"
echo "========================================"

echo ""
echo "=== 当前 feeds.conf.default ==="
echo ""

cat feeds.conf.default

echo ""
echo "========================================"
echo " 自定义软件包检查"
echo "========================================"

[ -d package/msd_lite ] && \
    echo "  ✓ msd_lite"

[ -d package/luci-app-iptv-manager ] && \
    echo "  ✓ luci-app-iptv-manager"

[ -d package/luci-app-openclash ] && \
    echo "  ✓ luci-app-openclash"

if [ "${DEVICE:-}" = "wh3000" ] || \
   [ "${DEVICE:-}" = "wh3000pro" ]; then

    [ -d package/songloft ] && \
        echo "  ✓ songloft（官方最新 ARM64 二进制）"

    [ -d package/luci-app-songloft ] && \
        echo "  ✓ luci-app-songloft"

else

    echo "  - songloft（当前设备不支持，已跳过）"
    echo "  - luci-app-songloft（当前设备不支持，已跳过）"

fi

[ -d package/luci-app-webdav ] && \
    echo "  ✓ luci-app-webdav"

echo ""
echo "========================================"
echo " DIY Part 1 全部完成"
echo "========================================"
