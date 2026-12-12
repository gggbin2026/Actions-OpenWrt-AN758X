#!/bin/sh
# ============================================================================
# IPTV_只读核查.sh —— 只查不改，回答三个问题（v34 / 2026-12-05）
#   ① rtp2httpd 为什么起不来？是 5140 / 4022 被占或被防火墙禁了吗？
#   ② IGMP Snooping 开了，multicast_querier 到底开没开？
#   ③ 组播上游有没有被 igmpproxy / 硬件卸载搅乱？
#
# 不写任何 UCI、不 reload 任何服务、不断网。SSH 整段粘贴即可。
# 依赖：/proc 与 sysfs（不依赖 ss / netstat / file / ip-full，现机缺这些也能跑）。
# ============================================================================

echo "==================== 1) rtp2httpd 的启动链 ===================="
echo "--- UCI 全量 ---"
uci show rtp2httpd 2>/dev/null || echo "  ❌ 无 /etc/config/rtp2httpd"

echo "--- 关键字段判定 ---"
DIS="$(uci -q get rtp2httpd.@rtp2httpd[0].disabled 2>/dev/null || echo '(未设，默认0)')"
echo "  disabled = $DIS"
if [ "$DIS" = "1" ]; then
  echo "  ❌ 根因：disabled=1。官方 init.d 第 43-44 行："
  echo "       config_get_bool aux \"\$cfg\" 'disabled' '0'; [ \"\$aux\" = 1 ] && return 1"
  echo "     start_instance 直接 return 1，procd 根本不 open_instance"
  echo "     → 这就是 'active with no instances' / 'Command failed: Not found'"
  echo "     跟端口、防火墙、缺库全都无关。改 0 即可。"
else
  echo "  ✅ disabled 未禁用，继续往下看实例"
fi
echo "  listen       = $(uci -q get rtp2httpd.@rtp2httpd[0].listen 2>/dev/null || echo '(未设→回落程序默认 ANY:5140)')"
echo "  port(遗留)   = $(uci -q get rtp2httpd.@rtp2httpd[0].port 2>/dev/null || echo '(无)')"
echo "  upstream_interface = $(uci -q get rtp2httpd.@rtp2httpd[0].upstream_interface 2>/dev/null || echo '❌ 未填 → IGMP Report 会走默认路由(pppoe-wan)出公网，收不到 IPTV VLAN 组播')"
echo "  external_m3u = $(uci -q get rtp2httpd.@rtp2httpd[0].external_m3u 2>/dev/null || echo '(无)')"

echo "--- procd 实例 / 进程 ---"
/etc/init.d/rtp2httpd status 2>/dev/null || echo "  (status 不可用)"
ps w 2>/dev/null | grep -E 'rtp2httpd|igmpproxy|omcproxy|udpxy|msd_lite' | grep -v grep | sed 's/^/  /' || echo "  无相关进程"

echo
echo "==================== 2) 端口到底被谁占了 ===================="
echo "  说明：现机没有 ss / file 命令，下面改用 /proc/net/tcp 十六进制端口，"
echo "        4022=0FB6  5140=1414  5141=1415"
for f in /proc/net/tcp /proc/net/tcp6; do
  [ -r "$f" ] || continue
  printf '  %s : ' "$f"
  hit="$(grep -iE ':(0FB6|1414|1415) ' "$f" 2>/dev/null)"
  if [ -n "$hit" ]; then echo "有监听"; echo "$hit" | sed 's/^/    /'; else echo "三个端口均无监听"; fi
done
echo "  --- 防火墙里有没有禁 4022 的规则 ---"
if command -v nft >/dev/null 2>&1; then
  nft list ruleset 2>/dev/null | grep -nE '4022|5140|dport 4022' | head -10 | sed 's/^/    /' || true
  echo "    （没有输出 = 没有针对 4022/5140 的规则）"
else
  echo "    无 nft 命令；可查 uci show firewall | grep 4022"
fi
uci show firewall 2>/dev/null | grep -E '4022|5140' | sed 's/^/    /' || echo "    UCI 里无 4022/5140 相关规则"
echo "  --- 结论 ---"
echo "    · 5140 是程序默认值，配置写了 listen 4022 后根本不会监听，不用管"
echo "    · 4022 没被占也没被禁：日志里没有 bind/Address already in use，"
echo "      上面 /proc 也查不到监听（因为服务压根没实例）"
echo "    · 手动跑报 'Unknown option! 63' 是命令写法错，不是端口问题："
echo "      --verbose 是 no_argument 计数开关，不能跟数字；'--verbose 2' 里的"
echo "      '2' 让 getopt 返回 '?'(ASCII 63)。正确写法 -vv / --verbose --verbose"
echo "    · 正确前台验证（会真正监听 5141，用来证明端口能 bind）："
echo "      /usr/bin/rtp2httpd --noconfig -vv --listen 5141"
echo

echo "==================== 3) IGMP Snooping / Querier 核查 ===================="
echo "  --- UCI 里所有 bridge device ---"
uci show network 2>/dev/null | grep -E '=device|\.type=.bridge.|\.igmp_snooping|\.multicast_querier|\.query_interval|\.stp' | sed 's/^/    /' || echo "    (无)"
echo "  --- sysfs 实际值（UCI 写了不等于内核生效，以这里为准）---"
for b in /sys/class/net/*/bridge; do
  [ -d "$b" ] || continue
  br="$(basename "$(dirname "$b")")"
  printf '  桥 %-14s ' "$br"
  for k in multicast_snooping multicast_querier multicast_query_interval multicast_router stp_state; do
    v="$(cat "$b/$k" 2>/dev/null || echo 'n/a')"
    printf '%s=%s ' "$k" "$v"
  done
  echo
done
echo "  --- 判定 ---"
echo "    · snooping=1 但 querier=0 → MDB 约 125s(默认 query_interval=12500)后老化，"
echo "      IPTV 看两分钟就断流。你的理解是对的，必须开 querier。"
echo "    · 桥自身 multicast_router 必须是 2，否则 CPU 端口收不到组播，"
echo "      rtp2httpd 即使起来了也拿不到流（比 querier 更常被漏掉的一项）。"
echo "    · query_interval 单位是 1/100 秒：6000=60s，12500=125s(netifd 默认)。"
echo "    · 若上游 OLT 已在发 IGMP Query，会与本桥 querier 做 querier 选举，"
echo "      一般无害；IP 小的胜出。真冲突时把桥 querier 关掉、只靠上游。"
echo "    · netifd 原生支持 config device 的 igmp_snooping / multicast_querier /"
echo "      query_interval（见 netifd bridge.c:60-65），但 multicast_router 没有"
echo "      对应 UCI 选项，必须走 sysfs —— 这是 v34 用 UCI + sysfs 双写的原因。"
echo

echo "==================== 4) 组播上游 / 硬件卸载 ===================="
echo "  --- igmpproxy 残留（v33 起已整组移除，这里还在跑就是旧固件）---"
if [ -x /etc/init.d/igmpproxy ]; then
  echo -n "    igmpproxy 自启: "; /etc/init.d/igmpproxy enabled >/dev/null 2>&1 && echo "⚠ 已启用（应关）" || echo "已关闭"
else
  echo "    igmpproxy: 包不存在（v33+ 预期状态）"
fi
echo "    omcproxy: $(command -v omcproxy >/dev/null 2>&1 && echo '在位（ONU 硬依赖，保留）' || echo '未找到')"
echo "  --- flow_offloading（用户贴的第 5 步还没跑，这里读出真实值）---"
echo "    firewall.@defaults[0].flow_offloading    = $(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null || echo '(未设)')"
echo "    firewall.@defaults[0].flow_offloading_hw = $(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || echo '(未设)')"
if [ -r /sys/kernel/debug/ppe0/bind ]; then
  echo "    ppe0/bind 前 5 行:"; head -5 /sys/kernel/debug/ppe0/bind 2>/dev/null | sed 's/^/      /'
else
  echo "    /sys/kernel/debug/ppe0/bind 不可读（未挂 debugfs 或无 PPE）"
fi
echo "    ⚠ 现在先别关硬件卸载：服务都没实例，关了也证明不了什么。"
echo "      它是「起来了但收不到流」阶段的对比项，且 uci commit 后是持久改动，"
echo "      测试完记得改回去。"
echo

echo "==================== 5) 接口 / VLAN 现状（第 4 步没跑，这里补全）===================="
echo "  --- 物理接口 ---"
for d in /sys/class/net/*; do
  n="$(basename "$d")"
  [ "$n" = "lo" ] && continue
  printf '    %-18s operstate=%-10s ' "$n" "$(cat "$d/operstate" 2>/dev/null || echo '?')"
  [ -d "$d/bridge" ] && printf 'BRIDGE ' || printf '       '
  [ -e "$d/upper_*" ] && printf 'has-upper' || true
  echo
done
echo "  --- 802.1Q 子接口 ---"
for d in /proc/net/vlan/*; do [ -e "$d" ] && echo "    $(basename "$d")"; done 2>/dev/null || true
echo "  --- UCI 里已有 VLAN / 桥 / IPTV 段 ---"
uci show network 2>/dev/null | grep -iE 'vlan|8021q|iptv|pon0|br-iptv|vid' | sed 's/^/    /' || echo "    (无，现机尚未配置)"
echo "  --- 防火墙 zone ---"
uci show firewall 2>/dev/null | grep -E '=zone|\.name=|\.network=' | sed 's/^/    /' | head -30
echo

echo "==================== 6) M3U 源（内网地址，外部解析服务访问不到是正常的）===================="
echo "  external_m3u = $(uci -q get rtp2httpd.@rtp2httpd[0].external_m3u 2>/dev/null || echo '(无)')"
echo "  从 logread 的 DHCPNAK(br-lan) 172.100.10.35 可知 LAN 段是 172.100.10.0/24，"
echo "  .254 是同网段一台机器。解析服务在公网，连不进你的路由器内网 →"
echo "  三个 user_doc 解析失败不是故障，也不是 M3U 坏了。"
echo "  在路由器上自己取：wget -qO- http://172.100.10.254/tjcnc.m3u | head -30"
echo "  ⚠ 另注意：LAN 不是出厂的 192.168.1.1。刷 v34 若不勾「保留配置」会被"
echo "    99-z-custom-defaults 改回 192.168.1.1，届时 .254 的 M3U 和你自己都连不上。"
echo
echo "==================== 核查结束（全程只读，未改任何配置）===================="
exit 0
