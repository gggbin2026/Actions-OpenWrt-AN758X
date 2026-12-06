#!/bin/sh
# ============================================================================
# 组播_现机一键.sh —— v33 / 2026-12-05 · 已刷固件不用重编，SSH 整段粘贴
#
# 本版两件事（用户要求）：
#   ①「把 IGMP（协议 2）+ 目的 224.0.0.0/4 的 UDP 在防火墙那放行」
#   ②「删除 igmpproxy 或关闭它，现在它和 rtp2httpd 有冲突」
#
# 冲突机理：igmpproxy 会向上游发 IGMP Report 把组播流拉进 LAN，
# rtp2httpd(:4022) 自己也 IP_ADD_MEMBERSHIP 加组，两者在同一上行抢同一个
# 组播组 → 重复加入 / 流被抢走 / 换台与播放异常。v33 编译期已把
# igmpproxy + luci-app-igmpproxy 整组移除；这里处理旧固件 / 保留配置残留。
#
# 保留：所有桥 IGMP Snooping + Querier、逐端口 mrouter/fast_leave、
#       无线 to_unicast、STP=0、omcproxy（luci-app-onu 硬依赖，默认不启用）。
#
# 自包含、幂等、不断网：不 reload network，只 fw4 reload + wifi 参数写 sysfs。
# ============================================================================
ROOT="/sys/class/net"
MROUTER="${ALL_PORTS_MROUTER:-1}"     # 想每口都收全量组播就 export ALL_PORTS_MROUTER=2

setw() { [ -w "$1" ] || return 0; [ "$(cat "$1" 2>/dev/null)" = "$2" ] && return 0; echo "$2" > "$1" 2>/dev/null || true; }

echo "==================== 1) 逐桥 / 逐端口组播参数 ===================="
NB=0; NP=0
for b in "$ROOT"/*/bridge; do
  [ -d "$b" ] || continue
  br="$(basename "$(dirname "$b")")"; NB=$((NB+1))
  setw "$b/multicast_snooping" 1
  setw "$b/multicast_querier"  1
  setw "$b/multicast_query_interval" 6000
  setw "$b/multicast_router" 2
  setw "$b/stp_state" 0                 # v28：STP 明确关闭
  echo -n "  桥 $br : snooping=$(cat "$b/multicast_snooping" 2>/dev/null) "
  echo    "querier=$(cat "$b/multicast_querier" 2>/dev/null) stp=$(cat "$b/stp_state" 2>/dev/null || echo n/a)"
  for p in "$ROOT/$br/brif"/*; do
    [ -d "$p" ] || continue
    pn="$(basename "$p")"; NP=$((NP+1))
    setw "$p/multicast_router" "$MROUTER"
    setw "$p/multicast_fast_leave" 1
    case "$pn" in
      phy*-ap*|wlan*|ra[0-9]*|rai[0-9]*|wl*) setw "$p/multicast_to_unicast" 1 ;;
    esac
    echo "    端口 $pn : mrouter=$(cat "$p/multicast_router" 2>/dev/null) fast_leave=$(cat "$p/multicast_fast_leave" 2>/dev/null || echo n/a)"
  done
done
echo "  合计：$NB 个桥 / $NP 个端口（MROUTER=$MROUTER）"
echo

echo "==================== 2) 防火墙放行 IGMP(2) + 224.0.0.0/4 UDP ===================="
if command -v nft >/dev/null 2>&1; then
  nft -f - <<'EOF' 2>/dev/null && echo "  ✅ 已加载 inet multicast_allow（input 链）" || echo "  ⚠ nft 加载失败（policy 默认 accept，不阻断）"
table inet multicast_allow
flush table inet multicast_allow
table inet multicast_allow {
    chain input {
        type filter hook input priority -10; policy accept;
        ip protocol 2 accept comment "Allow IGMP (IP protocol 2)"
        ip daddr 224.0.0.0/4 meta l4proto udp accept comment "Allow IPv4 multicast UDP (rtp2httpd)"
        ip daddr 224.0.0.0/4 accept comment "Allow remaining IPv4 multicast"
    }
}
EOF
  nft list table inet multicast_allow 2>/dev/null | grep -E 'ip protocol 2|224.0.0.0/4' | sed 's/^/    /' || true
else
  echo "  本机无 nft 命令，跳过 include 表（下面 UCI 规则仍会生效）"
fi
echo

# fw4 原生 UCI rule：覆盖 forward 路径。
# ⚠ 不用独立 table 的 forward hook —— 那条 chain 若 policy accept，
#   未匹配规则的包会按 policy 被 accept 并终止 hook，等于绕过 fw4 防火墙。
if command -v uci >/dev/null 2>&1; then
  uci -q delete firewall.mcast_allow_udp_fwd 2>/dev/null || true
  uci -q batch <<'UCI'
set firewall.mcast_allow_udp_fwd=rule
set firewall.mcast_allow_udp_fwd.name='Allow-Multicast-UDP'
set firewall.mcast_allow_udp_fwd.family='ipv4'
set firewall.mcast_allow_udp_fwd.proto='udp'
set firewall.mcast_allow_udp_fwd.src='*'
set firewall.mcast_allow_udp_fwd.dest='*'
set firewall.mcast_allow_udp_fwd.dest_ip='224.0.0.0/4'
set firewall.mcast_allow_udp_fwd.target='ACCEPT'
commit firewall
UCI
  echo "  ✅ 已注册 fw4 原生规则 mcast_allow_udp_fwd（含 forward 链）"
  if command -v fw4 >/dev/null 2>&1; then
    fw4 reload >/dev/null 2>&1 && echo "  ✅ fw4 reload 完成" || echo "  ⚠ fw4 reload 未成功（下次防火墙启动自动生效）"
  fi
else
  echo "  ⚠ 无 uci 命令，跳过 UCI 规则"
fi
echo

echo "==================== 3) 关闭 / 删除 igmpproxy（v33）===================="
IGP_FOUND=0
if [ -x /etc/init.d/igmpproxy ]; then
  IGP_FOUND=1
  /etc/init.d/igmpproxy stop    >/dev/null 2>&1 || true
  /etc/init.d/igmpproxy disable >/dev/null 2>&1 || true
  echo "  ✅ 已 stop + disable 残留的 igmpproxy 服务"
else
  echo "  ✅ 无 igmpproxy init.d（新固件预期状态）"
fi
if [ -f /etc/config/igmpproxy ]; then
  IGP_FOUND=1
  rm -f /etc/config/igmpproxy && echo "  ✅ 已删除 /etc/config/igmpproxy"
fi
rm -f /etc/rc.d/S*igmpproxy /etc/rc.d/K*igmpproxy 2>/dev/null || true
if command -v apk >/dev/null 2>&1; then
  if apk info -e igmpproxy >/dev/null 2>&1 || apk info -e luci-app-igmpproxy >/dev/null 2>&1; then
    echo "  ℹ 包管理器里仍有 igmpproxy / luci-app-igmpproxy，可选彻底卸载："
    echo "      apk del igmpproxy luci-app-igmpproxy luci-i18n-igmpproxy-zh-cn"
    echo "    （服务已停、配置已删，不卸载也不会再和 rtp2httpd 抢组播）"
  fi
fi
echo "  omcproxy : $(command -v omcproxy >/dev/null 2>&1 && echo '在位（ONU 硬依赖，保留）' || echo '未找到')"
echo "  rtp2httpd: $(command -v rtp2httpd >/dev/null 2>&1 && echo '在位（:4022，填 upstream_interface 后自己订阅组播）' || echo '未找到')"
[ "$IGP_FOUND" = "1" ] && echo "  ⚠ 检测到旧固件残留，已清理；重编 v33 固件后包本身也不会再编入"
echo

echo "==================== 4) 核对 ===================="
echo "  bridge mdb    : bridge -d mdb show 2>/dev/null || bridge mdb show"
echo "  IGMP 组成员   : cat /proc/net/igmp"
echo "  组播代理日志  : logread -e omcproxy; logread -e rtp2httpd"
echo "  放行表        : nft list table inet multicast_allow"
echo "  fw4 原生规则  : uci show firewall.mcast_allow_udp_fwd"
echo "  igmpproxy 自启: $([ -x /etc/init.d/igmpproxy ] && (/etc/init.d/igmpproxy enabled >/dev/null 2>&1 && echo '⚠ 仍启用' || echo '✅ 已关闭') || echo '✅ 包不存在')"
echo "  组播转发      : cat /proc/sys/net/ipv4/conf/all/mc_forwarding"
echo
echo "  ✅ v33 口径：组播订阅只由 rtp2httpd 自己完成；omcproxy 按需在 ONU 菜单启用；"
echo "     igmpproxy 已删除。IGMP(协议2) 与 224.0.0.0/4 UDP 在 input + forward 都放行。"
echo "  ⚠ MROUTER=2 会让组播泛洪到每个口（含 WiFi），高码率 IPTV 慎用；"
echo "    需要时：export ALL_PORTS_MROUTER=2 后重跑本脚本。"
exit 0
