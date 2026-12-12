#!/bin/sh
# ============================================================================
# 出厂默认_现机修复.sh —— v39 / 2026-12-06 · 已刷机 SSH 整段粘贴，不用重编
#
# 一次把用户 2026-12-06 反馈的三件运行期问题做实：
#   ① IPv6（含「委派 IPv6 前缀」「IPv6 源路由」）全部关闭 + DHCP 租期 2h
#   ② pon0.2208 / pon0.3801 → br-iptv 桥 → network.iptv(device=br-iptv)
#      逐项幂等补全（旧脚本漏建桥 / 被 sysfs 门控跳过的都补回来）
#   ③ 清 LuCI 缓存，让「网络 → 接口 / 设备」里立刻能看到新段
#   ④ v41：rtp2httpd 启动链持续修复（disabled=1 / option verbose / listen）
#
# ★ 为什么刷了新固件还是没生效（真因，不是文件漏传）：
#   uci-defaults 只在首次开机跑一次；sysupgrade 勾「保留配置」时旧
#   /etc/config 盖回来、uci-defaults 的已执行标记也在 → 整批不重跑。
#   且 /etc/init.d/zz-ipv6-off 的 enable 本身写在 uci-defaults 里，
#   所以开机复核服务也没起来。本脚本直接调用两个出厂库 + 补 enable，
#   并把 hotplug 兜底脚本装上，以后开机自动复核。
#
# ⚠ 不 reload network（会断 SSH）；只写 UCI + ifup iptv。
#   刷机以后请**不要勾「保留配置」**，否则这批默认还会被旧配置盖掉。
# ============================================================================
set -u
echo "======== 0) 环境 ========"
echo "  机型: $(cat /tmp/sysinfo/model 2>/dev/null || echo '?')"
echo "  固件: $(cat /etc/os-release 2>/dev/null | grep PRETTY_NAME | cut -d= -f2)"
echo "  PON 口候选:"
for d in /sys/class/net/*; do
  n="$(basename "$d")"; case "$n" in lo|br-*|*.*|pppoe*|phy*|wlan*|ra*|wl*) continue ;; esac
  echo "    $n (operstate=$(cat "$d/operstate" 2>/dev/null || echo '?'))"
done
PON_DEV="${PON_DEV:-pon0}"
echo "  本次 VLAN 父接口: $PON_DEV（若上面没有它，粘贴前先 export PON_DEV=<名字>）"
echo

echo "======== 1) IPv6 全关（含委派前缀 / 源路由）+ 租期 2h ========"
if [ -x /usr/sbin/ipv6-off-apply ]; then
  /usr/sbin/ipv6-off-apply
  echo "  ✅ 已调用 ipv6-off-apply"
else
  echo "  ❌ 缺 /usr/sbin/ipv6-off-apply（固件比 v32 老？需要重编 v39）"
  echo "     临时兜底："
  for s in $(uci -q show network | sed -n 's/^network\.\([^=]*\)=interface$/\1/p'); do
    uci -q set network.$s.ipv6=0
    uci -q set network.$s.delegate=0
    uci -q set network.$s.sourcefilter=0
  done
  uci -q delete network.globals.ula_prefix
  uci -q delete network.globals.dhcp_default_duid
  uci -q delete network.wan6
  uci -q delete network.wan_6
  uci -q set dhcp.lan.leasetime=2h
  uci -q set dhcp.lan.ra=disabled
  uci -q set dhcp.lan.dhcpv6=disabled
  uci -q set dhcp.lan.ndp=disabled
  uci commit network; uci commit dhcp
  echo "  ✅ 临时 UCI 兜底已写入"
fi
echo "  核验："
for s in $(uci -q show network | sed -n 's/^network\.\([^=]*\)=interface$/\1/p'); do
  printf '    %-12s ipv6=%s delegate=%s sourcefilter=%s\n' "$s" \
    "$(uci -q get network.$s.ipv6 2>/dev/null || echo '-')" \
    "$(uci -q get network.$s.delegate 2>/dev/null || echo '-')" \
    "$(uci -q get network.$s.sourcefilter 2>/dev/null || echo '-')"
done
echo "    leasetime=$(uci -q get dhcp.lan.leasetime 2>/dev/null || echo '-')"
echo "    ULA/DUID/WAN6: $(uci -q get network.globals.ula_prefix 2>/dev/null || echo '已删') / $(uci -q get network.wan6 2>/dev/null || echo '已删')"
echo

echo "======== 2) 双 VLAN → br-iptv → IPTV 接口 ========"
if [ -x /usr/sbin/iptv-vlan-apply ]; then
  PON_DEV="$PON_DEV" /usr/sbin/iptv-vlan-apply
  echo "  ✅ 已调用 iptv-vlan-apply"
else
  echo "  ❌ 缺 /usr/sbin/iptv-vlan-apply（需要重编 v39）"
fi
echo "  --- network.br_iptv（桥，必须有两个 ports）---"
uci show network.br_iptv 2>/dev/null | sed 's/^/    /'
echo "  --- network.iptv（接口，device 必须是 br-iptv）---"
uci show network.iptv 2>/dev/null | sed 's/^/    /'
echo "  --- 两个 8021q device ---"
for v in 2208 3801; do uci show network.iptv_$v 2>/dev/null | sed 's/^/    /'; done
echo "  --- firewall zone ---"
uci show firewall.iptv 2>/dev/null | sed 's/^/    /'
echo

echo "======== 3) 起接口 + 桥级 Querier / STP ========"
if command -v ifup >/dev/null 2>&1; then
  ifup iptv >/dev/null 2>&1 && echo "  ✅ ifup iptv 完成" || echo "  ⚠ ifup iptv 返回非 0（看 logread）"
fi
sleep 2
for b in /sys/class/net/*/bridge; do
  [ -d "$b" ] || continue
  br="$(basename "$(dirname "$b")")"
  setw() { [ -w "$1" ] || return 0; [ "$(cat "$1" 2>/dev/null)" = "$2" ] && return 0; echo "$2" > "$1" 2>/dev/null || :; }
  setw "$b/multicast_snooping"        1
  setw "$b/multicast_querier"         1
  setw "$b/multicast_query_interval"  6000
  setw "$b/multicast_router"          2
  setw "$b/stp_state"                 0
  echo "  $br: snooping=$(cat "$b/multicast_snooping" 2>/dev/null) querier=$(cat "$b/multicast_querier" 2>/dev/null) mrouter=$(cat "$b/multicast_router" 2>/dev/null) stp=$(cat "$b/stp_state" 2>/dev/null)"
done
[ -d /sys/class/net/br-iptv ] && echo "  ✅ br-iptv 已建出来" || echo "  ⚠ br-iptv 还没出现：需一次 network reload（会断 SSH），串口或 nohup 执行：nohup sh -c 'sleep 3; /etc/init.d/network reload' >/dev/null 2>&1 &"
echo

echo "======== 4) 装上开机持续复核（防「保留配置」升级后失效）========"
for svc in zz-ipv6-off zz-iptv-vlan; do
  if [ -x "/etc/init.d/$svc" ]; then
    /etc/init.d/$svc enable >/dev/null 2>&1 || :
    echo "  ✅ $svc 已 enable"
  fi
done
if [ -f /etc/hotplug.d/net/98-factory-defaults ]; then
  chmod 755 /etc/hotplug.d/net/98-factory-defaults
  echo "  ✅ hotplug 兜底在位（net 事件目录扫描，不依赖 rc.d 链接）"
else
  echo "  ⚠ 缺 hotplug 兜底（v39 固件自带；旧固件请重编）"
fi
echo

echo "======== 5) 清 LuCI 缓存 ========"
rm -f /tmp/luci-indexcache /tmp/luci-indexcache.* 2>/dev/null || :
[ -d /tmp/luci-modulecache ] && rm -rf /tmp/luci-modulecache/* 2>/dev/null || :
/etc/init.d/rpcd restart >/dev/null 2>&1 || :
echo "  ✅ 已清（浏览器请 Ctrl+F5 或无痕窗口）"
echo
echo "======== 完成：浏览器刷新后核对 ========"
echo
echo "======== 4) rtp2httpd 启动链（v41：'active with no instances' 根因）========"
if [ -f /etc/config/rtp2httpd ] && [ -x /etc/init.d/rtp2httpd ]; then
  CH=0
  echo "  修复前: disabled=$(uci -q get rtp2httpd.@rtp2httpd[0].disabled 2>/dev/null || echo '?') listen=$(uci -q get rtp2httpd.@rtp2httpd[0].listen 2>/dev/null || echo '?')"
  [ "$(uci -q get rtp2httpd.@rtp2httpd[0].disabled 2>/dev/null)" = "0" ] \
    || { uci -q set rtp2httpd.@rtp2httpd[0].disabled='0'; CH=1; }
  # option verbose → init.d 拼 "--verbose <值>" → getopt '?'(63) → Unknown option
  if uci -q get rtp2httpd.@rtp2httpd[0].verbose >/dev/null 2>&1; then
    uci -q delete rtp2httpd.@rtp2httpd[0].verbose; CH=1; echo "  ✅ 删 option verbose"
  fi
  if uci -q get rtp2httpd.@rtp2httpd[0].port >/dev/null 2>&1; then
    uci -q delete rtp2httpd.@rtp2httpd[0].port; CH=1; echo "  ✅ 删遗留 option port(5140)"
  fi
  if [ "$(uci -q get rtp2httpd.@rtp2httpd[0].listen 2>/dev/null)" != "4022" ]; then
    uci -q delete rtp2httpd.@rtp2httpd[0].listen 2>/dev/null || :
    uci -q add_list rtp2httpd.@rtp2httpd[0].listen='4022'; CH=1; echo "  ✅ listen 归一为 4022"
  fi
  if [ -z "$(uci -q get rtp2httpd.@rtp2httpd[0].upstream_interface 2>/dev/null)" ]; then
    uci -q set rtp2httpd.@rtp2httpd[0].upstream_interface='br-iptv'
    CH=1; echo "  ✅ 补 upstream_interface=br-iptv"
  fi
  F="$(uci -q get rtp2httpd.@rtp2httpd[0].fcc_listen_port_range 2>/dev/null || true)"
  case "$F" in ''|*[!0-9-]*) uci -q set rtp2httpd.@rtp2httpd[0].fcc_listen_port_range='40000-40100'; CH=1; echo "  ✅ 补 FCC UDP 池 40000-40100" ;; esac
  [ "$CH" = 1 ] && { uci -q commit rtp2httpd; echo "  ✅ 已提交"; } || echo "  ✅ 配置本来就对，无需写入"
  /etc/init.d/rtp2httpd enable  >/dev/null 2>&1 || :
  /etc/init.d/rtp2httpd restart >/dev/null 2>&1 || :
  sleep 1
  echo "  进程: $(ps w 2>/dev/null | grep '[r]tp2httpd --' || echo '⚠ 未命中，看 logread -e rtp2httpd')"
  echo "  监听: $(grep -iE ':(0FB6|1414) ' /proc/net/tcp* 2>/dev/null | head -2 || echo '（0FB6=4022；无输出即没监听）')"
  echo "  ✅ 已 enable + restart（HTTP 仅 :4022）"
else
  echo "  ❌ rtp2httpd 未编入本固件，需要重编"
fi

echo
echo "  网络 → 接口：应看到 IPTV 接口，设备 = br-iptv，协议 = 不配置协议"
echo "  网络 → 接口 → 设备：应看到 br-iptv 桥，端口 pon0.2208 + pon0.3801"
echo "  接口 → 高级设置：启用 IPv6 / 委派 IPv6 前缀 / IPv6 源路由 三个都不勾"
echo "  logread -e ipv6-off | tail -5"
echo "  logread -e iptv-vlan | tail -5"
echo
echo "  ⚠ 刷机别勾「保留配置」；否则下次旧 /etc/config 还会盖回来。"
echo "  ⚠ 两个不同 VID 桥进同一桥 = 二层广播域合并，串流时拆成两个桥。"
exit 0
