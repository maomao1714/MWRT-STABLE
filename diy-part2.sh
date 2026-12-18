#!/bin/bash

DEVICE="${DEVICE:-wh3000pro}"

echo "========================================"
echo " DONGZAI 固件工厂 - DIY Part 2"
echo " 当前设备：$DEVICE"
echo "========================================"

mkdir -p files/etc/uci-defaults files/etc/config files/etc/init.d


# ════════════════════════════════════════════════════════════
# QModem Next
#
# 使用最新 QModem + luci-app-qmodem-next
#
# 不再使用旧版：
#   luci-app-qmodem
#   luci-app-qmodem-sms
#   luci-app-qmodem-ttl
#
# sms-forwarder-next 如果依赖 qmodem-sipd，
# 由 make defconfig 自动解决依赖。
# ════════════════════════════════════════════════════════════

echo ">>> [QModem] 配置最新 QModem Next..."

sed -i \
  -e '/^CONFIG_PACKAGE_qmodem=/d' \
  -e '/^CONFIG_PACKAGE_luci-app-qmodem=/d' \
  -e '/^CONFIG_PACKAGE_luci-app-qmodem-next=/d' \
  -e '/^CONFIG_PACKAGE_qmodem-sipd=/d' \
  -e '/^CONFIG_PACKAGE_qmodem-voip=/d' \
  -e '/^CONFIG_PACKAGE_luci-app-qmodem-sms=/d' \
  -e '/^CONFIG_PACKAGE_luci-app-qmodem-ttl=/d' \
  -e '/^CONFIG_PACKAGE_sms-forwarder-next=/d' \
  -e '/^CONFIG_PACKAGE_quectel-CM-5G-M=/d' \
  .config

cat >> .config << 'EOF'

# ============================================================
# QModem
# ============================================================

# QModem 核心
CONFIG_PACKAGE_qmodem=y

# 最新 QModem Next LuCI
CONFIG_PACKAGE_luci-app-qmodem-next=y

# SMS 转发
CONFIG_PACKAGE_sms-forwarder-next=y

# Quectel 5G/4G 拨号组件
CONFIG_PACKAGE_quectel-CM-5G-M=y

# 明确关闭旧版 QModem LuCI
# CONFIG_PACKAGE_luci-app-qmodem is not set

# 明确关闭旧版 SMS / TTL
# CONFIG_PACKAGE_luci-app-qmodem-sms is not set
# CONFIG_PACKAGE_luci-app-qmodem-ttl is not set

# 不主动强制 sipd
# 如果 sms-forwarder-next 需要，由依赖自动选入
# CONFIG_PACKAGE_qmodem-sipd is not set

# 暂不启用 VOIP
# CONFIG_PACKAGE_qmodem-voip is not set

EOF

echo ">>> [QModem] 配置完成"

echo ">>> [QModem] 当前配置："

grep -E \
  '^CONFIG_PACKAGE_(qmodem|luci-app-qmodem|sms-forwarder-next|quectel-CM-5G-M)' \
  .config || true


# ════════════════════════════════════════════════════════════
# QModem APN 自动检测补丁
# 修复 Fibocom + MediaTek 平台空 APN 无法自动拨号问题
# 支持：移动 cmnet / 联通 3gnet / 电信 ctnet / 广电 cbnet
# ════════════════════════════════════════════════════════════

echo ">>> [QModem] 修补 modem_dial.sh APN 自动检测..."

if [ ! -d feeds ] && [ ! -d package ]; then
    echo ">>> [WARN] feeds 和 package 目录均不存在，跳过 APN 补丁"
    _MODEM_DIAL=""
else
    _MODEM_DIAL=$(find feeds package \
      -path "*/qmodem/files/usr/share/qmodem/modem_dial.sh" \
      2>/dev/null | head -1)
fi

if [ -z "$_MODEM_DIAL" ]; then
    echo ">>> [WARN] 未找到 modem_dial.sh，跳过 APN 补丁"
else
    echo ">>> 目标: $_MODEM_DIAL"

    if ! command -v python3 >/dev/null 2>&1; then
        echo ">>> [WARN] python3 不可用，跳过 APN 补丁"
    elif grep -q "auto_detect_apn" "$_MODEM_DIAL"; then
        echo ">>> [SKIP] 已包含 APN 补丁"
    else
        cat > /tmp/patch_modem_dial.py << 'PYEOF'
import sys
path = sys.argv[1]

FUNC = r'''
# ── APN 自动检测：读 IMSI 识别中国运营商 ──────────────────────
auto_detect_apn() {
    local at_port="$1"
    local imsi mcc_mnc apn
    imsi=$(cmd_dial_command "$at_port" "AT+CIMI" \
        | grep -oE '[0-9]{14,15}' | head -1)
    if [ -z "$imsi" ]; then
        m_debug "auto_apn: IMSI读取失败，fallback cmnet"
        echo "cmnet"; return
    fi
    mcc_mnc=$(echo "$imsi" | cut -c1-5)
    case "$mcc_mnc" in
        46000|46002|46007|46008) apn="cmnet" ;;
        46001|46006|46009) apn="3gnet" ;;
        46003|46005|46011) apn="ctnet" ;;
        46015) apn="cbnet" ;;
        *) m_debug "auto_apn: 未知MCC-MNC=$mcc_mnc，fallback cmnet"; apn="cmnet" ;;
    esac
    m_debug "auto_apn: imsi=$imsi mcc_mnc=$mcc_mnc => apn=$apn"
    echo "$apn"
}
# ─────────────────────────────────────────────────────────────
'''

APN_CHECK = r'''if [ "$apn" = "auto" ] || [ -z "$apn" ]; then
    apn=$(auto_detect_apn "$at_port")
fi
'''

with open(path, 'r') as f:
    content = f.read()

anchor1 = 'at_dial()\n'
if anchor1 not in content:
    print('WARN: at_dial() not found, skipping function insertion', file=sys.stderr)
else:
    content = content.replace(anchor1, FUNC + anchor1, 1)

anchor2 = 'if [ "$pdp_index" = "3" ];then\n'
if anchor2 not in content:
    print('WARN: pdp_index=3 pattern not found, skipping APN check insertion', file=sys.stderr)
else:
    content = content.replace(anchor2, APN_CHECK + anchor2, 1)

with open(path, 'w') as f:
    f.write(content)
print(f'Patch OK: {path}')
PYEOF
        if python3 /tmp/patch_modem_dial.py "$_MODEM_DIAL"; then
            echo ">>> [OK] APN 补丁成功"
            echo ">>> 补丁内容验证："
            grep -n "auto_detect_apn" "$_MODEM_DIAL" | head -5
        else
            echo ">>> [WARN] APN 补丁未完全应用，但脚本继续执行"
        fi
        rm -f /tmp/patch_modem_dial.py
    fi
fi

echo ">>> [QModem] APN 补丁段完成"
# ════════════════════════════════════════════════════════════
# OpenVPN
#
# 不再修改 OpenVPN 源码。
#
# 当前 LEDE 使用什么 OpenVPN / DCO 组合，
# 交给当前源码和 make defconfig 自动处理。
#
# 原来的 Linux 6.18.49 专用 DCO 修复已经删除。
# ════════════════════════════════════════════════════════════

echo ">>> [OpenVPN] 保持 LEDE 当前 OpenVPN 配置"
echo ">>> [OpenVPN] 不再修改 feeds/packages/net/openvpn"


# ════════════════════════════════════════════════════════════
# 通用设置
# ════════════════════════════════════════════════════════════

case "$DEVICE" in
  wh3000)
    HOSTNAME="WH3000"
    ;;
  wh3000pro)
    HOSTNAME="WH3000-Pro"
    ;;
  re-sp-01b)
    HOSTNAME="RE-SP-01B"
    ;;
  *)
    HOSTNAME="MWRT"
    ;;
esac


cat > files/etc/uci-defaults/01-system << EOF
#!/bin/sh

uci set system.@system[0].hostname='${HOSTNAME}'
uci set system.@system[0].timezone='CST-8'
uci set system.@system[0].zonename='Asia/Shanghai'

uci commit system

exit 0
EOF

chmod +x files/etc/uci-defaults/01-system

echo ">>> [1] 主机名：${HOSTNAME}"


# ════════════════════════════════════════════════════════════
# LuCI Design 主题
# ════════════════════════════════════════════════════════════

if [ -f package/lean/default-settings/files/zzz-default-settings ]; then

    sed -i \
      's/luci-theme-bootstrap/luci-theme-design/g' \
      package/lean/default-settings/files/zzz-default-settings

fi

echo ">>> [2] 默认主题修改完成"


# ════════════════════════════════════════════════════════════
# Lucky 权限修复
# ════════════════════════════════════════════════════════════

find . -type f -name "lucky*" \
  -exec chmod +x {} \; \
  2>/dev/null || true

echo ">>> [3] Lucky 权限修复完成"


# ════════════════════════════════════════════════════════════
# SongLoft init 脚本
# （上游 luci-app-songloft 已在 root/etc/init.d/songloft 内置，
#   此处不再覆盖以避免文件冲突）
# ════════════════════════════════════════════════════════════

echo ">>> [3.5] SongLoft init 由 luci-app-songloft 提供，跳过自定义覆盖"


# ════════════════════════════════════════════════════════════
# SongLoft 默认数据目录
# 新版 init 用 db_path 作工作目录，音乐目录固定为 $db_path/music
# 设置 db_path=/mnt/sda1 → 音乐目录=/mnt/sda1/music（与旧版一致）
# ════════════════════════════════════════════════════════════

echo ">>> [3.5b] 写入 SongLoft 默认数据目录..."

SONGLOFT_UCI="package/luci-app-songloft/root/etc/config/songloft"

if [ -f "$SONGLOFT_UCI" ]; then

    # 将 db_path 默认值改为 /mnt/sda1
    sed -i \
        "s|option db_path ''|option db_path '/mnt/sda1'|g" \
        "$SONGLOFT_UCI"

    # 移除旧版 web_path 残留（如有）
    sed -i \
        "/option web_path/d" \
        "$SONGLOFT_UCI"

    # 写入 music_dir 默认值（供 LuCI 界面读取）
    if ! grep -q 'option music_dir' "$SONGLOFT_UCI"; then
        printf "\toption music_dir '/mnt/sda1/music'\n" \
            >> "$SONGLOFT_UCI"
    fi

    echo "  ✓ db_path 默认值已设为 /mnt/sda1"
    echo "  ✓ music_dir 默认值已设为 /mnt/sda1/music"
    echo "  内容："
    cat "$SONGLOFT_UCI"

else

    echo "[WARN] 找不到 $SONGLOFT_UCI，跳过默认 db_path 写入"

fi

echo ">>> [3.5b] 完成"



# ════════════════════════════════════════════════════════════
# SongLoft LuCI 增强
# ════════════════════════════════════════════════════════════

echo ">>> [3.6] 修改 luci-app-songloft..."

LUCI_SONGLOFT_DIR="package/luci-app-songloft"

if [ -d "$LUCI_SONGLOFT_DIR" ]; then

    FOUND=0

    for file in $(grep -rl \
        --include="*.lua" \
        'Map("songloft"' \
        "$LUCI_SONGLOFT_DIR" \
        2>/dev/null); do

        echo "  ✓ 找到并覆盖: $file"

        cat > "$file" << 'EOF'
local m, s, o

m = Map("songloft",
        translate("SongLoft 音乐服务"),
        translate("SongLoft 是一款轻量级自建音乐服务，支持本地音乐管理、网络歌曲、电台及歌单等功能。"))

local is_running =
    (luci.sys.call("pidof songloft >/dev/null 2>&1") == 0)

s = m:section(
    TypedSection,
    "songloft",
    translate("基础设置")
)

s.anonymous = true


o = s:option(
    DummyValue,
    "_status",
    translate("服务状态")
)

o.rawhtml = true

if is_running then

    o.value =
        '<span style="color: green; font-weight: bold;">SongLoft 运行中</span> ' ..
        '<a href="http://192.168.1.1:58091" target="_blank" ' ..
        'class="btn cbi-button cbi-button-apply" ' ..
        'style="padding: 5px 15px;">打开管理界面</a>'

else

    o.value =
        '<span style="color: red; font-weight: bold;">SongLoft 未运行</span>'

end


o = s:option(
    Flag,
    "enabled",
    translate("启用")
)

o.rmempty = false


o = s:option(
    Value,
    "listen_port",
    translate("监听端口")
)

o.datatype = "port"
o.default = "58091"


-- ── 音乐库目录（主要用户入口）────────────────────────
-- 用户填写此项；on_write 自动把上级目录写入 db_path。
o = s:option(
    Value,
    "music_dir",
    translate("音乐库目录")
)

o.default = "/mnt/sda1/music"
o.rmempty = false

o.description = translate(
    "音乐文件所在目录，例如 /mnt/sda1/music。" ..
    "保存后自动推导数据目录，无需手动填写。"
)

function o.cfgvalue(self, section)
    local v = m.uci:get("songloft", section, "music_dir")
    if not v or v == "" then
        local db = m.uci:get("songloft", section, "db_path") or "/mnt/sda1"
        v = db .. "/music"
    end
    return v
end

function o.write(self, section, value)
    value = value:gsub("/$", "")
    m.uci:set("songloft", section, "music_dir", value)
    local db_path = value:match("^(.+)/[^/]+$") or "/mnt/sda1"
    m.uci:set("songloft", section, "db_path", db_path)
end


-- ── 数据目录（只读，自动推导）─────────────────────────
o = s:option(
    DummyValue,
    "_db_path_display",
    translate("数据目录")
)

o.rawhtml = true

function o.cfgvalue(self, section)
    local db = m.uci:get("songloft", section, "db_path") or ""
    if db ~= "" then
        return "<code>" .. db .. "</code>"
    else
        return "<em>" .. translate("将在保存后自动推导") .. "</em>"
    end
end

o.description = translate(
    "由音乐库目录自动推导（取其上级目录），无需手动修改。"
)


o = s:option(
    Value,
    "base_path",
    translate("URL 基础路径")
)

o.rmempty = true


o = s:option(
    Value,
    "admin_username",
    translate("管理员用户名")
)

o.rmempty = true


o = s:option(
    Value,
    "admin_password",
    translate("管理员密码")
)

o.password = true
o.rmempty = true


o = s:option(
    Value,
    "bin_path",
    translate("程序路径")
)

o.default = "/usr/bin/songloft"
o.rmempty = true


function m.on_after_commit(self)

    luci.sys.call(
        "/etc/init.d/songloft restart >/dev/null 2>&1"
    )

    luci.sys.exec("sleep 1")

end


return m

EOF

        FOUND=1

    done


    if [ "$FOUND" -eq 0 ]; then

        echo "  ⚠️ 未找到原始 config.lua，在 root/ 中创建..."

        mkdir -p \
          "$LUCI_SONGLOFT_DIR/root/usr/lib/lua/luci/model/cbi/songloft"

        cat > \
          "$LUCI_SONGLOFT_DIR/root/usr/lib/lua/luci/model/cbi/songloft/config.lua" \
          << 'EOF'

local m, s, o

m = Map(
    "songloft",
    translate("SongLoft 音乐服务"),
    translate("SongLoft 是一款轻量级自建音乐服务，支持本地音乐管理、网络歌曲、电台及歌单等功能。")
)

local is_running =
    (luci.sys.call("pidof songloft >/dev/null 2>&1") == 0)

s = m:section(
    TypedSection,
    "songloft",
    translate("基础设置")
)

s.anonymous = true


o = s:option(
    DummyValue,
    "_status",
    translate("服务状态")
)

o.rawhtml = true

if is_running then

    o.value =
        '<span style="color: green; font-weight: bold;">SongLoft 运行中</span> ' ..
        '<a href="http://192.168.1.1:58091" target="_blank" ' ..
        'class="btn cbi-button cbi-button-apply" ' ..
        'style="padding: 5px 15px;">打开管理界面</a>'

else

    o.value =
        '<span style="color: red; font-weight: bold;">SongLoft 未运行</span>'

end


o = s:option(
    Flag,
    "enabled",
    translate("启用")
)

o.rmempty = false


o = s:option(
    Value,
    "listen_port",
    translate("监听端口")
)

o.datatype = "port"
o.default = "58091"


-- ── 音乐库目录（主要用户入口）────────────────────────
-- 用户填写此项；on_write 自动把上级目录写入 db_path。
o = s:option(
    Value,
    "music_dir",
    translate("音乐库目录")
)

o.default = "/mnt/sda1/music"
o.rmempty = false

o.description = translate(
    "音乐文件所在目录，例如 /mnt/sda1/music。" ..
    "保存后自动推导数据目录，无需手动填写。"
)

function o.cfgvalue(self, section)
    local v = m.uci:get("songloft", section, "music_dir")
    if not v or v == "" then
        local db = m.uci:get("songloft", section, "db_path") or "/mnt/sda1"
        v = db .. "/music"
    end
    return v
end

function o.write(self, section, value)
    value = value:gsub("/$", "")
    m.uci:set("songloft", section, "music_dir", value)
    local db_path = value:match("^(.+)/[^/]+$") or "/mnt/sda1"
    m.uci:set("songloft", section, "db_path", db_path)
end


-- ── 数据目录（只读，自动推导）─────────────────────────
o = s:option(
    DummyValue,
    "_db_path_display",
    translate("数据目录")
)

o.rawhtml = true

function o.cfgvalue(self, section)
    local db = m.uci:get("songloft", section, "db_path") or ""
    if db ~= "" then
        return "<code>" .. db .. "</code>"
    else
        return "<em>" .. translate("将在保存后自动推导") .. "</em>"
    end
end

o.description = translate(
    "由音乐库目录自动推导（取其上级目录），无需手动修改。"
)


o = s:option(
    Value,
    "base_path",
    translate("URL 基础路径")
)

o.rmempty = true


o = s:option(
    Value,
    "admin_username",
    translate("管理员用户名")
)

o.rmempty = true


o = s:option(
    Value,
    "admin_password",
    translate("管理员密码")
)

o.password = true
o.rmempty = true


o = s:option(
    Value,
    "bin_path",
    translate("程序路径")
)

o.default = "/usr/bin/songloft"
o.rmempty = true


function m.on_after_commit(self)

    luci.sys.call(
        "/etc/init.d/songloft restart >/dev/null 2>&1"
    )

    luci.sys.exec("sleep 1")

end


return m

EOF

    fi

    echo ">>> [3.6] SongLoft LuCI 增强完成"

else

    echo "  ⚠️ 找不到 $LUCI_SONGLOFT_DIR"
    echo "  跳过 SongLoft LuCI 修改"

fi


# ════════════════════════════════════════════════════════════
# SongLoft 编译缓存清理
# ════════════════════════════════════════════════════════════

echo ">>> [3.7] 清理 SongLoft 编译缓存..."

find build_dir \
    -maxdepth 3 \
    -name "luci-app-songloft*" \
    -exec rm -rf {} + \
    2>/dev/null || true

find staging_dir \
    -maxdepth 3 \
    -name "luci-app-songloft*" \
    -exec rm -rf {} + \
    2>/dev/null || true

find tmp \
    -maxdepth 2 \
    -name "luci-app-songloft*" \
    -exec rm -rf {} + \
    2>/dev/null || true

echo ">>> [3.7] SongLoft 缓存清理完成"


# ════════════════════════════════════════════════════════════
# BBR / fq_codel
# ════════════════════════════════════════════════════════════

cat > files/etc/sysctl.conf << 'EOF'
net.core.default_qdisc=fq_codel
net.ipv4.tcp_congestion_control=bbr
EOF

echo ">>> [8] BBR / fq_codel 优化完成"


# ════════════════════════════════════════════════════════════
# MSD Lite / RTP2HTTPD
#
# type=0：
#   msd_lite
#
# type=1：
#   rtp2httpd
#
# 保留原来的双后端设计。
# ════════════════════════════════════════════════════════════

cat > files/etc/config/msd_lite << 'EOF'
config msd_lite 'config'
	option enable '0'
	option type '0'
	option source 'eth0'
	option port '7088'
	option threads '0'
	option buffer '16384'
	option rejointime '0'
EOF

echo ">>> [9-1] msd_lite UCI 配置写入完成"


cat > files/etc/init.d/msd_lite << 'INITEOF'
#!/bin/sh /etc/rc.common

START=99
USE_PROCD=1


start_service() {

    local enable
    local type
    local port
    local source
    local threads
    local buffer
    local rejointime
    local PROG

    config_load "msd_lite"

    config_get_bool \
        enable \
        "config" \
        "enable" \
        "0"

    [ "$enable" -eq 1 ] || return 0

    config_get \
        type \
        "config" \
        "type" \
        "0"

    config_get \
        port \
        "config" \
        "port" \
        "7088"

    config_get \
        source \
        "config" \
        "source" \
        "eth0"

    config_get \
        threads \
        "config" \
        "threads" \
        "0"

    config_get \
        buffer \
        "config" \
        "buffer" \
        "16384"

    config_get \
        rejointime \
        "config" \
        "rejointime" \
        "0"


    mkdir -p /var/etc


    if [ "$type" = "0" ]; then

        PROG="/usr/bin/msd_lite"

        cat > /var/etc/msd_lite.conf << XMLEOF
<?xml version="1.0" encoding="utf-8"?>

<msd>

  <log>
    <file>/var/log/msd_lite.log</file>
  </log>

  <threadPool>
    <threadsCountMax>${threads}</threadsCountMax>
    <fBindToCPU>yes</fBindToCPU>
  </threadPool>

  <HTTP>

    <bindList>
      <bind>
        <address>0.0.0.0:${port}</address>
      </bind>

      <bind>
        <address>[::]:${port}</address>
      </bind>
    </bindList>

    <hostnameList>
      <hostname>*</hostname>
    </hostnameList>

  </HTTP>

  <hubProfileList>

    <hubProfile>

      <fDropSlowClients>no</fDropSlowClients>

      <fSocketTCPNoDelay>yes</fSocketTCPNoDelay>

      <precache>${buffer}</precache>

      <ringBufSize>1024</ringBufSize>

      <headersList>

        <header>Pragma: no-cache</header>

        <header>Content-Type: video/mpeg</header>

      </headersList>

    </hubProfile>

  </hubProfileList>

  <sourceProfileList>

    <sourceProfile>

      <skt>
        <rcvBuf>512</rcvBuf>
        <rcvTimeout>2</rcvTimeout>
      </skt>

      <multicast>

        <ifName>${source}</ifName>

        <rejoinTime>${rejointime}</rejoinTime>

      </multicast>

    </sourceProfile>

  </sourceProfileList>

</msd>

XMLEOF

    else

        PROG="/usr/bin/rtp2httpd"

        cat > /var/etc/msd_lite.conf << RTPEOF

[global]

verbosity = 3

upstream-interface = ${source}

workers = ${threads}

buffer-pool-max-size = ${buffer}

mcast-rejoin-interval = ${rejointime}

zerocopy-on-send = yes


[bind]

* ${port}

RTPEOF

    fi


    procd_open_instance

    procd_set_param \
        command \
        "$PROG" \
        -c \
        /var/etc/msd_lite.conf

    procd_set_param respawn

    procd_set_param stderr 1

    procd_close_instance

}


reload_service() {

    stop
    start

}


service_triggers() {

    procd_add_reload_trigger "msd_lite"

}

INITEOF

chmod +x files/etc/init.d/msd_lite

echo ">>> [9-2] msd_lite 双后端 init.d 写入完成"
# ════════════════════════════════════════════════════════════

# ════════════════════════════════════════════════════════════
# ddns-go 终极修复版：绕过 UCI 连字符问题
# 注入配置文件和启动脚本（feed 包可能未包含这些文件）
# ════════════════════════════════════════════════════════════

echo ">>> [ddns-go] 注入编译配置和系统文件..."

# 1. 确保核心包被编译
sed -i "/^CONFIG_PACKAGE_ddns-go=/d" .config
echo "CONFIG_PACKAGE_ddns-go=y" >> .config
echo ">>> [ddns-go] CONFIG_PACKAGE_ddns-go=y 已写入"

# 强制编译 luci-app-ddns-go LuCI 界面及其官方中文语言包
# 解决编译时 luci-app-ddns-go 因依赖不满足被跳过、导致 LuCI 界面 RPC 报错的问题
sed -i "/^CONFIG_PACKAGE_luci-app-ddns-go=/d" .config
echo "CONFIG_PACKAGE_luci-app-ddns-go=y" >> .config
echo ">>> [ddns-go] CONFIG_PACKAGE_luci-app-ddns-go=y 已写入"
sed -i "/^CONFIG_PACKAGE_luci-i18n-ddns-go-zh-cn=/d" .config
echo "CONFIG_PACKAGE_luci-i18n-ddns-go-zh-cn=y" >> .config
echo ">>> [ddns-go] CONFIG_PACKAGE_luci-i18n-ddns-go-zh-cn=y 已写入"

# 2. 为 LuCI 提供一个占位配置，防止界面报错（使用下划线命名绕过连字符问题）
mkdir -p files/etc/config

cat > files/etc/config/ddns_go << 'DDNSEOF'
config ddns_go 'ddns_go'
	option enabled '1'
	option listen_port '9876'
DDNSEOF

echo ">>> [ddns-go] /etc/config/ddns_go 占位配置已创建"

# 3. 强力启动脚本，彻底舍弃 UCI 检查逻辑
mkdir -p files/etc/init.d

cat > files/etc/init.d/ddns_go << 'DDNSEOF'
#!/bin/sh /etc/rc.common
# SPDX-License-Identifier: GPL-2.0-only
# ddns-go init script (ultimate fix - bypass UCI)

START=99
STOP=10
USE_PROCD=1

PROG=/usr/bin/ddns-go

start_service() {
    procd_open_instance
    # 直接监听 9876 端口，不读 UCI 配置
    procd_set_param command "$PROG" -l "0.0.0.0:9876"
    procd_set_param respawn
    procd_set_param stdout 1
    procd_set_param stderr 1
    procd_close_instance
}

stop_service() {
    procd_kill "ddns-go"
}

reload_service() {
    stop
    start
}
DDNSEOF

chmod +x files/etc/init.d/ddns_go
echo ">>> [ddns-go] /etc/init.d/ddns_go 启动脚本已创建并设置可执行权限"

# 4. 开机自启脚本（首次刷机生效）
mkdir -p files/etc/uci-defaults

cat > files/etc/uci-defaults/40-ddns-go << 'DDNSEOF'
#!/bin/sh
if [ -x /etc/init.d/ddns_go ]; then
    /etc/init.d/ddns_go enable
    /etc/init.d/ddns_go start
fi
exit 0
DDNSEOF

chmod +x files/etc/uci-defaults/40-ddns-go
echo ">>> [ddns-go] uci-defaults 开机自启脚本已创建"

echo ">>> [ddns-go] 终极注入完成，将编译 luci-app-ddns-go 并强制 procd 启动"


# ════════════════════════════════════════════════════════════
# 设备专属设置
# ════════════════════════════════════════════════════════════

case "$DEVICE" in

    # ════════════════════════════════════════════════════════
    # WH3000
    # ════════════════════════════════════════════════════════

    wh3000)

        echo ">>> [10] 应用 WH3000 专属配置..."

        # ----------------------------------------------------
        # MT7981 WiFi
        #
        # 不再下载旧版 OpenWrt v24.10.5
        # netifd-wireless.sh
        #
        # 直接使用当前 LEDE 自带的 wifi-scripts。
        # ----------------------------------------------------



        # ----------------------------------------------------
        # eMMC Docker 数据目录
        # ----------------------------------------------------

        cat > files/etc/uci-defaults/30-docker << 'EOF'
#!/bin/sh

mkdir -p /mnt/mmcblk0p7
mkdir -p /mnt/mmcblk0p7/docker

# 如果 dockerd 已安装，则设置数据目录
if uci -q get dockerd.globals >/dev/null 2>&1; then

    uci -q set dockerd.globals.data_root='/mnt/mmcblk0p7/docker'
    uci commit dockerd

fi

if [ -x /etc/init.d/dockerd ]; then

    /etc/init.d/dockerd enable

fi

exit 0

EOF

        chmod +x files/etc/uci-defaults/30-docker


        # ----------------------------------------------------
        # fstab
        # ----------------------------------------------------

        cat > files/etc/config/fstab << 'EOF'
config global automount
	option from_fstab '1'
	option anon_mount '1'

config global autoswap
	option from_fstab '1'
	option anon_swap '0'

config mount
	option target '/mnt/mmcblk0p7'
	option device '/dev/mmcblk0p7'
	option fstype 'ext4'
	option options 'rw,sync'
	option enabled '1'
	option enabled_fsck '0'

EOF


        # ----------------------------------------------------
        # Banner
        # ----------------------------------------------------

        cat > files/etc/banner << 'EOF'
====================================================
        DONGZAI 固件工厂 · WH3000
====================================================
Platform : MediaTek MT7981
Arch     : ARM64
Firmware : LEDE
====================================================
EOF


        echo ">>> [10] WH3000 专属配置完成"

        ;;


    # ════════════════════════════════════════════════════════
    # WH3000 PRO
    # ════════════════════════════════════════════════════════

    wh3000pro)

        echo ">>> [11] 应用 WH3000 Pro 专属配置..."

        # ----------------------------------------------------
        # MT7981 WiFi
        # ----------------------------------------------------



        # ----------------------------------------------------
        # eMMC Docker 数据目录
        # ----------------------------------------------------

        cat > files/etc/uci-defaults/30-docker << 'EOF'
#!/bin/sh

mkdir -p /mnt/mmcblk0p7
mkdir -p /mnt/mmcblk0p7/docker

if uci -q get dockerd.globals >/dev/null 2>&1; then

    uci -q set dockerd.globals.data_root='/mnt/mmcblk0p7/docker'

    uci commit dockerd

fi

if [ -x /etc/init.d/dockerd ]; then

    /etc/init.d/dockerd enable

fi

exit 0

EOF

        chmod +x files/etc/uci-defaults/30-docker


        # ----------------------------------------------------
        # fstab
        # ----------------------------------------------------

        cat > files/etc/config/fstab << 'EOF'
config global automount
	option from_fstab '1'
	option anon_mount '1'

config global autoswap
	option from_fstab '1'
	option anon_swap '0'

config mount
	option target '/mnt/mmcblk0p7'
	option device '/dev/mmcblk0p7'
	option fstype 'ext4'
	option options 'rw,sync'
	option enabled '1'
	option enabled_fsck '0'

EOF


        # ----------------------------------------------------
        # Banner
        # ----------------------------------------------------

        cat > files/etc/banner << 'EOF'
====================================================
      DONGZAI 固件工厂 · Huasifei WH3000 Pro
====================================================
Platform : MediaTek MT7981
Arch     : ARM64
Firmware : LEDE
====================================================
EOF


        echo ">>> [11] WH3000 Pro 专属配置完成"

        ;;


    # ════════════════════════════════════════════════════════
    # RE-SP-01B
    # ════════════════════════════════════════════════════════

    re-sp-01b)

        echo ">>> [12] 应用 RE-SP-01B 专属配置..."


        # ----------------------------------------------------
        # WiFi
        # ----------------------------------------------------

        mkdir -p files/etc/uci-defaults

        cat > files/etc/uci-defaults/20-wifi-resp01b << 'EOF'
#!/bin/sh

# 等待无线驱动初始化
count=0

while [ "$count" -lt 20 ]; do

    if [ -d /sys/class/ieee80211/phy0 ]; then
        break
    fi

    sleep 1

    count=$((count + 1))

done


# 如果无线配置不存在，则自动生成
if [ ! -s /etc/config/wireless ]; then

    wifi config

fi


# 2.4G
if uci -q get wireless.radio0 >/dev/null 2>&1; then

    uci -q set wireless.radio0.disabled='0'

    uci -q set wireless.default_radio0.ssid='RE-SP-01B'

    uci -q set wireless.default_radio0.encryption='psk2'

fi


# 5G
if uci -q get wireless.radio1 >/dev/null 2>&1; then

    uci -q set wireless.radio1.disabled='0'

    uci -q set wireless.default_radio1.ssid='RE-SP-01B_5G'

    uci -q set wireless.default_radio1.encryption='psk2'

fi


uci commit wireless

exit 0

EOF

        chmod +x files/etc/uci-defaults/20-wifi-resp01b


        # ----------------------------------------------------
        # Banner
        # ----------------------------------------------------

        cat > files/etc/banner << 'EOF'
====================================================
       DONGZAI 固件工厂 · JDCloud RE-SP-01B
====================================================
Platform : MediaTek MT7621
Arch     : MIPS
Firmware : LEDE
====================================================
EOF


        echo ">>> [12] RE-SP-01B 专属配置完成"

        ;;


    *)
        echo "[WARN] 未识别设备：$DEVICE"
        ;;

esac


# ════════════════════════════════════════════════════════════
# 最终配置检查
# ════════════════════════════════════════════════════════════

echo ""
echo "========================================"
echo " DONGZAI DIY Part 2 最终检查"
echo "========================================"


# ------------------------------------------------------------
# QModem 检查
# ------------------------------------------------------------

echo ""
echo ">>> QModem 配置检查..."

grep -E \
    '^CONFIG_PACKAGE_(qmodem|luci-app-qmodem|sms-forwarder-next|quectel-CM-5G-M)' \
    .config || true


# ------------------------------------------------------------
# 确认旧版 QModem 没有被主动启用
# ------------------------------------------------------------

if grep -q '^CONFIG_PACKAGE_luci-app-qmodem=y' .config; then

    echo "❌ ERROR：检测到旧版 luci-app-qmodem"

    exit 1

fi


if grep -q '^CONFIG_PACKAGE_luci-app-qmodem-sms=y' .config; then

    echo "❌ ERROR：检测到旧版 luci-app-qmodem-sms"

    exit 1

fi


if grep -q '^CONFIG_PACKAGE_luci-app-qmodem-ttl=y' .config; then

    echo "❌ ERROR：检测到旧版 luci-app-qmodem-ttl"

    exit 1

fi


echo ">>> [OK] QModem Next 架构检查通过"


# ------------------------------------------------------------
# 检查历史 6.18 WED 强制删除是否存在
# ------------------------------------------------------------

if grep -R \
    -E \
    'patches-6\.18.*(941|942|943|944|945|946|947|948|949)' \
    diy-part1.sh \
    diy-part2.sh \
    2>/dev/null; then

    echo "❌ ERROR：检测到旧版 6.18 WED 修复逻辑"

    exit 1

fi

echo ">>> [OK] 未发现历史 WED 强制删除逻辑"


# ------------------------------------------------------------
# 检查旧 OpenWrt 24.10.5 wifi-scripts 下载
# ------------------------------------------------------------

if grep -R \
    -F \
    'openwrt/openwrt/v24.10.5/package/network/config/wifi-scripts' \
    diy-part1.sh \
    diy-part2.sh \
    2>/dev/null; then

    echo "❌ ERROR：检测到旧版 v24.10.5 wifi-scripts 下载逻辑"

    exit 1

fi

echo ">>> [OK] 未发现旧版 v24.10.5 wifi-scripts 下载"


# ------------------------------------------------------------
# 检查 OpenVPN DCO 强制源码修改
# ------------------------------------------------------------

if grep -E \
    -n \
    'ovpn-dco|ENABLE_DCO|disable.*DCO' \
    diy-part1.sh \
    diy-part2.sh \
    2>/dev/null; then

    echo "⚠️ 检测到 OpenVPN DCO 相关文字。"
    echo "⚠️ 如果只是注释/检查信息则继续。"

fi


# ------------------------------------------------------------
# WH3000 / WH3000 Pro
# ------------------------------------------------------------

if [ "$DEVICE" = "wh3000" ] || [ "$DEVICE" = "wh3000pro" ]; then

    echo ""
    echo ">>> MT7981 WiFi 检查..."

    grep -E \
        '^CONFIG_PACKAGE_(kmod-mac80211|kmod-cfg80211|kmod-mt76-core|kmod-mt76-connac|kmod-mt7915e|kmod-mt7981-firmware|mt7981-wo-firmware|wireless-regdb|iwinfo|rpcd-mod-iwinfo)=' \
        .config || true

    echo ""
    echo ">>> 检查 LEDE 当前 wifi-scripts..."

    if [ -f \
        package/network/config/wifi-scripts/files/lib/netifd/netifd-wireless.sh \
    ]; then

        echo ">>> [OK] 当前 LEDE wifi-scripts 存在"

    else

        echo "⚠️ 当前源码中未找到 netifd-wireless.sh"

    fi

fi


# ------------------------------------------------------------
# RE-SP-01B
# ------------------------------------------------------------

if [ "$DEVICE" = "re-sp-01b" ]; then

    echo ""
    echo ">>> RE-SP-01B 配置检查..."

    grep -E \
        '^CONFIG_TARGET_ramips_mt7621_DEVICE_jdcloud_re-sp-01b=y' \
        .config || true

    echo ">>> [OK] RE-SP-01B 检查完成"

fi


# ------------------------------------------------------------
# IPTV
# ------------------------------------------------------------

echo ""
echo ">>> IPTV / MSD / RTP2HTTPD 检查..."

[ -d package/msd_lite ] && \
    echo "  ✓ msd_lite"

[ -d package/luci-app-iptv-manager ] && \
    echo "  ✓ luci-app-iptv-manager"

[ -d feeds/rtp2httpd ] && \
    echo "  ✓ rtp2httpd feed"


# ------------------------------------------------------------
# Docker
# ------------------------------------------------------------

if [ "$DEVICE" = "wh3000" ] || [ "$DEVICE" = "wh3000pro" ]; then

    echo ""
    echo ">>> Docker 配置检查..."

    grep -E \
        '^CONFIG_PACKAGE_(dockerd|docker|docker-compose|luci-app-dockerman)=' \
        .config || true

fi


# ------------------------------------------------------------
# 自定义软件包
# ------------------------------------------------------------

echo ""
echo ">>> 自定义软件包检查..."

[ -d package/msd_lite ] && \
    echo "  ✓ msd_lite"

[ -d package/luci-app-iptv-manager ] && \
    echo "  ✓ luci-app-iptv-manager"

[ -d package/luci-app-openclash ] && \
    echo "  ✓ OpenClash"

[ -d package/songloft ] && \
    echo "  ✓ SongLoft"

[ -d package/luci-app-songloft ] && \
    echo "  ✓ luci-app-songloft"

[ -d package/luci-app-webdav ] && \
    echo "  ✓ WebDAV"


# ════════════════════════════════════════════════════════════
# 完成
# ════════════════════════════════════════════════════════════

echo ""
echo "========================================"
echo " ✅ DIY Part 2 全部完成"
echo "========================================"
echo " 当前设备 : $DEVICE"
echo " QModem   : qmodem + luci-app-qmodem-next"
echo " SMS      : sms-forwarder-next"
echo " 拨号工具 : quectel-CM-5G-M"
echo " APN补丁  : 移动/联通/电信/广电 自动识别"
echo " IPTV     : msd_lite + rtp2httpd"
echo " WiFi     : 当前 LEDE"
echo " OpenVPN  : 当前 LEDE 原生配置"
echo " ddns-go  : 配置文件 + 启动脚本 + 自动启用 + LuCI界面(强制编译)"
echo "========================================"


# ════════════════════════════════════════════════════════════
# json_overview_image_info.py 容错补丁
#
# 上游 LEDE 脚本 scripts/json_overview_image_info.py 把 make 查询
# DEFAULT_PACKAGES / ARCH_PACKAGES 的标准输出严格解包为 2 行，
# 完整构建时输出多于 2 行会报 ValueError，导致最后一步生成
# profiles.json 失败（固件本体其实已经编完）。
# 补丁改为取最后两行非空行，不改变任何软件包/插件功能。
# ════════════════════════════════════════════════════════════

echo ">>> [json_overview] 给 json_overview_image_info.py 打容错补丁..."

_JSON_OVERVIEW="scripts/json_overview_image_info.py"

if [ ! -f "$_JSON_OVERVIEW" ]; then
    echo ">>> [WARN] 未找到 $_JSON_OVERVIEW，跳过容错补丁"
elif ! command -v python3 >/dev/null 2>&1; then
    echo ">>> [WARN] python3 不可用，跳过容错补丁"
elif grep -q "MWRT容错" "$_JSON_OVERVIEW"; then
    echo ">>> [SKIP] 已包含容错补丁"
else
    cat > /tmp/patch_json_overview.py << 'PYEOF'
import re
import sys

path = sys.argv[1] if len(sys.argv) > 1 else "scripts/json_overview_image_info.py"

try:
    with open(path, "r") as f:
        content = f.read()
except FileNotFoundError:
    print("WARN: not found: %s, skip patch" % path)
    sys.exit(0)

if "MWRT容错" in content:
    print("SKIP: patch already applied")
    sys.exit(0)

pattern = re.compile(
    r'    default_packages, output\["arch_packages"\] = run\((?P<args>.*?)\)\.stdout\.splitlines\(\)',
    re.DOTALL,
)

m = pattern.search(content)
if not m:
    print("WARN: target code not matched in %s, upstream may have changed, skip patch" % path)
    sys.exit(0)

new_block = (
    "    _val_stdout = run(" + m.group("args") + ").stdout\n"
    "    # MWRT容错：make 输出可能多于 2 行，取最后两行非空行，避免 ValueError\n"
    "    _val_lines = [line for line in _val_stdout.splitlines() if line.strip()]\n"
    "    default_packages, output[\"arch_packages\"] = _val_lines[-2:]"
)

content = pattern.sub(lambda _: new_block, content, count=1)

with open(path, "w") as f:
    f.write(content)

print("Patch OK: %s" % path)
PYEOF
    if python3 /tmp/patch_json_overview.py "$_JSON_OVERVIEW"; then
        echo ">>> [OK] json_overview 容错补丁成功"
    else
        echo ">>> [WARN] json_overview 容错补丁未应用，脚本继续执行"
    fi
    rm -f /tmp/patch_json_overview.py
fi

echo ">>> [json_overview] 容错补丁段完成"


# ════════════════════════════════════════════════════════════
# dockerd / docker 的 PKG_GIT_SHORT_COMMIT 校验容错补丁
#
# 上游 packages feed 的 dockerd、docker 在 Build/Prepare 里会
# 联网 git fetch github.com/moby/moby（docker 为 docker/cli）
# 取 tag 的短提交号，与 Makefile 里的 PKG_GIT_SHORT_COMMIT
# 比对。编译机当时连不上 github.com（Connection refused）时
# 取到的期望值为空，比对必然失败，整个编译中断
# （2026-12-19 wh3000 #98 即因此失败）。
# 源码包本身下载时已按 PKG_HASH 校验完整性，这个联网比对
# 只是额外确认。补丁改为：期望值为空（联网失败）时跳过
# 比对；取到值但不一致时仍按上游逻辑报错退出。
# 不改变任何软件包/插件功能。
# ════════════════════════════════════════════════════════════

echo ">>> [docker-git-commit] 给 dockerd/docker 校验打容错补丁..."

cat > /tmp/patch_docker_git_commit.py << 'PYEOF'
import sys

path = sys.argv[1]

try:
    with open(path, "r") as f:
        content = f.read()
except FileNotFoundError:
    print("WARN: not found: %s, skip patch" % path)
    sys.exit(0)

# MWRT容错：期望值为空（联网取不到）时跳过比对
if '-n "$$$${EXPECTED_PKG_GIT_SHORT_COMMIT}"' in content:
    print("SKIP: patch already applied: %s" % path)
    sys.exit(0)

old = '\tif [ "$$$${EXPECTED_PKG_GIT_SHORT_COMMIT}" != "$(strip $(PKG_GIT_SHORT_COMMIT))" ]; then \\'
new = '\tif [ -n "$$$${EXPECTED_PKG_GIT_SHORT_COMMIT}" ] && [ "$$$${EXPECTED_PKG_GIT_SHORT_COMMIT}" != "$(strip $(PKG_GIT_SHORT_COMMIT))" ]; then \\'

if old not in content:
    print("WARN: target code not matched in %s, upstream may have changed, skip patch" % path)
    sys.exit(0)

content = content.replace(old, new, 1)

with open(path, "w") as f:
    f.write(content)

print("Patch OK: %s" % path)
PYEOF

for _DOCKER_MK in \
    feeds/packages/utils/dockerd/Makefile \
    feeds/packages/utils/docker/Makefile
do
    if [ ! -f "$_DOCKER_MK" ]; then
        echo ">>> [WARN] 未找到 $_DOCKER_MK，跳过容错补丁"
    elif python3 /tmp/patch_docker_git_commit.py "$_DOCKER_MK"; then
        echo ">>> [OK] $_DOCKER_MK 容错补丁处理完成"
    else
        echo ">>> [WARN] $_DOCKER_MK 容错补丁未应用，脚本继续执行"
    fi
done

rm -f /tmp/patch_docker_git_commit.py

echo ">>> [docker-git-commit] 容错补丁段完成"
