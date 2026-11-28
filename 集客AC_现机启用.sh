#!/bin/sh
# 集客AC_现机启用.sh —— 已刷了含 gecoosac 固件的 040G-MD 上 SSH 整段粘贴
# 用于「跨版本升级勾了保留配置」导致 uci-defaults 没重跑的场景。
[ -x /usr/bin/gecoosac ] || { echo "❌ 本机没有 /usr/bin/gecoosac，这不是 040G-MD 新固件"; exit 1; }
uci -q set gecoosac.config.enabled='1'
uci -q set gecoosac.config.port="${GECOOSAC_PORT:-60650}"
uci -q set gecoosac.config.isonlyoneprot='1'
uci -q commit gecoosac
mkdir -p /tmp/gecoosac/upload /etc/gecoosac
/etc/init.d/gecoosac enable
/etc/init.d/gecoosac restart
sleep 2
echo "--- pidof ---";    pidof gecoosac || echo "（未运行，看 logread -e gecoosac）"
echo "--- 监听 ---";      netstat -lnp 2>/dev/null | grep 60650 || true
echo "--- 端口 ---";      uci -q get gecoosac.config.port
# 中文版：锁 LuCI 界面语言（中文包只注册 luci.languages.zh_cn，不改 main.lang）
uci -q set luci.main.lang='zh_cn' 2>/dev/null || uci -q set luci.@core[0].lang='zh_cn' 2>/dev/null || :
uci -q commit luci 2>/dev/null || :
rm -rf /tmp/luci-* 2>/dev/null || :
echo "--- 界面语言 ---"; uci -q get luci.main.lang 2>/dev/null || echo "（auto）"
echo "浏览器开 http://192.168.1.1:60650  密码 admin；LuCI 在「管控 → Gecoos AC 控制器」"
