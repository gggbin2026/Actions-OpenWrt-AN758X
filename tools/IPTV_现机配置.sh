#!/bin/sh
# ============================================================================
# IPTV_现机配置.sh —— v34 / 2026-12-05 · 已刷机不用重编，SSH 整段粘贴
#
# 一次做四件事（顺序有讲究，别拆开乱跑）：
#   ① 修 rtp2httpd 启动：disabled 1→0、清掉会炸的 verbose、统一 4022、
#      填 upstream_interface、保留 external_m3u / FCC / maxclients
#   ② 关掉 igmpproxy 残留（v33 起已删包；旧固件升级「保留配置」会带回来）
#   ③ 建两个 802.1Q VLAN 子接口 pon0.2208 / pon0.3801，桥成 br-iptv，
#      配 iptv 接口 + firewall zone
#   ④ 给 br-iptv 和 br-lan 都开 IGMP Snooping + Querier，桥自身
#      multicast_router=2（CPU 端口才收得到组播）
#
# ⚠ 不执行 network reload（会断 SSH）。只 ifup iptv 起新接口，
#   不动 br-lan；若桥没建出来，脚本会打印一条延迟 reload 命令给你自己决定。
#
# 可调变量（粘贴前按需改这几行，或 export 覆盖）：
#   PON_DEV=pon0            物理 PON 口名（先探测，不存在会退出并列出候选）
#   VLANS="2208 3801"      两个 802.1Q VID
#   BR=br-iptv             桥名
#   IPTV_PROTO=none        none=纯二层收组播；dhcp=运营商 IPTV 内网要拿地址
#                          （dhcp 时脚本会自动关 defaultroute/peerdns，不抢公网路由）
#   UPSTREAM_MODE=simple   simple=upstream_interface 指向 br-iptv
#                          advanced=分别指定 upstream_interface_multicast
#   IPTV_MCAST_IF=pon0.2208  advanced 模式下的组播出接口
# ============================================================================

PON_DEV="${PON_DEV:-pon0}"
VLANS="${VLANS:-2208 3801}"
BR="${BR:-br-iptv}"
IPTV_PROTO="${IPTV_PROTO:-none}"
UPSTREAM_MODE="${UPSTREAM_MODE:-simple}"
IPTV_MCAST_IF="${IPTV_MCAST_IF:-${PON_DEV}.2208}"

set -u
BRQ="/sys/class/net/${BR}/bridge"

echo "==================== 0) 探测物理口（不盲写）===================="
if [ ! -d "/sys/class/net/${PON_DEV}" ]; then
  echo "  ❌ 找不到 ${PON_DEV}。你的第 4 步 ip -br link 还没跑，接口名不能假定。"
  echo "     现机可用接口："
  for d in /sys/class/net/*; do
    n="$(basename "$d")"; [ "$n" = "lo" ] && continue
    echo "       $n  operstate=$(cat "$d/operstate" 2>/dev/null || echo '?')"
  done
  echo "     把正确的名字填进脚本开头 PON_DEV=<名字> 后重跑。"
  echo "     （Airoha AN7581 PonWrt 可能是 pon0 / eth1 / xpON 等，以实读为准）"
  exit 1
fi
echo "  ✅ ${PON_DEV} 存在，operstate=$(cat /sys/class/net/${PON_DEV}/operstate 2>/dev/null || echo '?')"
echo "     VID=${VLANS}  桥=${BR}  proto=${IPTV_PROTO}"
echo

echo "==================== 1) 修 rtp2httpd 启动链 ===================="
if [ ! -f /etc/config/rtp2httpd ]; then
  echo "  ❌ 无 /etc/config/rtp2httpd，包可能没编入；跳过本节"
else
  # 1a 根因：disabled=1 → init.d 第 43-44 行 return 1，procd 不建实例
  echo "  原 disabled = $(uci -q get rtp2httpd.@rtp2httpd[0].disabled 2>/dev/null || echo '(未设)')"
  uci -q set rtp2httpd.@rtp2httpd[0].disabled='0'

  # 1b 统一成 list listen 4022；删遗留 option port（会回落到 5140）
  uci -q delete rtp2httpd.@rtp2httpd[0].listen 2>/dev/null || true
  uci -q add_list rtp2httpd.@rtp2httpd[0].listen='4022'
  uci -q delete rtp2httpd.@rtp2httpd[0].port 2>/dev/null || true

  # 1c ★ 删 verbose：init.d 会拼成 "--verbose <值>"，但 --verbose 是
  #     no_argument 计数开关，多出的值让 getopt 返回 '?'(63) →
  #     就是现机手动跑时那句 "[Supervisor] Unknown option! 63"
  if [ -n "$(uci -q get rtp2httpd.@rtp2httpd[0].verbose 2>/dev/null)" ]; then
    uci -q delete rtp2httpd.@rtp2httpd[0].verbose
    echo "  ✅ 已删除会炸的 option verbose（要调试请前台用 -vv，不要写 UCI）"
  fi

  # 1d 组播出接口：不填的话 IGMP Report 走默认路由 pppoe-wan 出公网
  uci -q delete rtp2httpd.@rtp2httpd[0].advanced_interface_settings 2>/dev/null || true
  uci -q delete rtp2httpd.@rtp2httpd[0].upstream_interface_multicast 2>/dev/null || true
  uci -q delete rtp2httpd.@rtp2httpd[0].upstream_interface_fcc 2>/dev/null || true
  if [ "$UPSTREAM_MODE" = "advanced" ]; then
    uci -q set rtp2httpd.@rtp2httpd[0].advanced_interface_settings='1'
    uci -q set rtp2httpd.@rtp2httpd[0].upstream_interface_multicast="$IPTV_MCAST_IF"
    echo "  ✅ 高级模式：--upstream-interface-multicast ${IPTV_MCAST_IF}"
  else
    uci -q set rtp2httpd.@rtp2httpd[0].advanced_interface_settings='0'
    uci -q set rtp2httpd.@rtp2httpd[0].upstream_interface="$BR"
    echo "  ✅ 简单模式：--upstream-interface ${BR}"
  fi

  # 1e 这几项原样保留，绝不覆盖（用户现机已配）
  #    external_m3u / maxclients / fcc_listen_port_range / respawn
  [ -n "$(uci -q get rtp2httpd.@rtp2httpd[0].fcc_listen_port_range 2>/dev/null)" ] || \
    uci -q set rtp2httpd.@rtp2httpd[0].fcc_listen_port_range='40000-40100'
  uci -q commit rtp2httpd
  echo "  ✅ UCI 已提交（保留 external_m3u=$(uci -q get rtp2httpd.@rtp2httpd[0].external_m3u 2>/dev/null || echo 无)）"
fi
echo

echo "==================== 2) 关闭 igmpproxy 残留 ===================="
IGP=0
if [ -x /etc/init.d/igmpproxy ]; then
  IGP=1
  /etc/init.d/igmpproxy stop    >/dev/null 2>&1 || true
  /etc/init.d/igmpproxy disable >/dev/null 2>&1 || true
  echo "  ✅ 已 stop + disable（它会与 rtp2httpd 抢 IGMP 加入）"
fi
[ -f /etc/config/igmpproxy ] && { rm -f /etc/config/igmpproxy; IGP=1; echo "  ✅ 已删 /etc/config/igmpproxy"; }
rm -f /etc/rc.d/S*igmpproxy /etc/rc.d/K*igmpproxy 2>/dev/null || true
[ "$IGP" = "0" ] && echo "  ✅ 无残留（v33+ 预期状态）"
echo "  omcproxy 保留：$(command -v omcproxy >/dev/null 2>&1 && echo '在位（ONU 硬依赖，默认不启用）' || echo '未找到')"
echo

echo "==================== 3) 802.1Q 子接口 + br-iptv + iptv 接口 ===================="
# 用具名 section，先删后建 → 幂等，可反复跑；不碰任何已有的 lan/wan 段
for v in $VLANS; do
  sec="iptv_${v}"
  uci -q delete "network.${sec}" 2>/dev/null || true
done
uci -q delete network.br_iptv 2>/dev/null || true
uci -q delete network.iptv    2>/dev/null || true

# 逐条 set（不用嵌套 heredoc，避免 shell 展开歧义）
for v in $VLANS; do
  sec="iptv_${v}"
  uci -q set "network.${sec}=device"
  uci -q set "network.${sec}.name=${PON_DEV}.${v}"
  uci -q set "network.${sec}.type=8021q"
  uci -q set "network.${sec}.ifname=${PON_DEV}"
  uci -q set "network.${sec}.vid=${v}"
done
uci -q set network.br_iptv=device
uci -q set "network.br_iptv.name=${BR}"
uci -q set network.br_iptv.type=bridge
for v in $VLANS; do
  uci -q add_list "network.br_iptv.ports=${PON_DEV}.${v}"
done
uci -q set network.br_iptv.stp='0'
uci -q set network.br_iptv.igmp_snooping='1'
uci -q set network.br_iptv.multicast_querier='1'
uci -q set network.br_iptv.query_interval='6000'
uci -q set network.iptv=interface
uci -q set "network.iptv.device=${BR}"
uci -q set "network.iptv.proto=${IPTV_PROTO}"
if [ "$IPTV_PROTO" = "dhcp" ]; then
  # 运营商 IPTV 内网 DHCP 绝不能抢默认路由和 DNS，否则公网会断
  uci -q set network.iptv.defaultroute='0'
  uci -q set network.iptv.peerdns='0'
fi
# 给所有已有 bridge device 也补上 snooping/querier（含 br-lan），UCI 层统一
for sec in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\([^.=]*\)=device$/\1/p'); do
  [ "$(uci -q get network.${sec}.type 2>/dev/null)" = "bridge" ] || continue
  uci -q set "network.${sec}.igmp_snooping=1"
  uci -q set "network.${sec}.multicast_querier=1"
  uci -q set "network.${sec}.query_interval=6000"
  uci -q set "network.${sec}.stp=0"
  echo "  已给桥段 $sec 写 snooping/querier/interval/stp"
done
uci -q commit network
echo "  ✅ network 已提交："
uci show network.br_iptv 2>/dev/null | sed 's/^/    /'
for v in $VLANS; do uci show network.iptv_${v} 2>/dev/null | sed 's/^/    /'; done
uci show network.iptv 2>/dev/null | sed 's/^/    /'
echo

echo "==================== 4) 防火墙 zone ===================="
uci -q delete firewall.iptv 2>/dev/null || true
uci -q batch <<'UCI'
set firewall.iptv=zone
set firewall.iptv.name='iptv'
add_list firewall.iptv.network='iptv'
set firewall.iptv.input='ACCEPT'
set firewall.iptv.output='ACCEPT'
set firewall.iptv.forward='REJECT'
commit firewall
UCI
echo "  ✅ zone iptv：input ACCEPT（本机 rtp2httpd 要收组播）/ forward REJECT"
echo "     ⚠ 若想收紧：把 input 改 REJECT，再单独加一条允许 224.0.0.0/4 的 rule；"
echo "       注意独立 nft 表的 accept 不能越过 fw4 自己的 reject（accept 只终结该 chain）。"
echo

echo "==================== 5) 起新接口（不 reload network，SSH 不断）===================="
if command -v ifup >/dev/null 2>&1; then
  ifup iptv >/dev/null 2>&1 || echo "  ⚠ ifup iptv 返回非 0，见下面诊断"
else
  echo "  ⚠ 无 ifup 命令，需手动 /etc/init.d/network reload"
fi
sleep 2
if [ -d "/sys/class/net/${BR}" ]; then
  echo "  ✅ ${BR} 已建出来"
else
  echo "  ⚠ ${BR} 还没出现。多半需要一次 network reload（会断 SSH），自己决定："
  echo "      nohup sh -c 'sleep 3; /etc/init.d/network reload' >/dev/null 2>&1 &"
  echo "     断线后等 30 秒重连；或走串口执行。"
fi
for v in $VLANS; do
  n="${PON_DEV}.${v}"
  [ -d "/sys/class/net/$n" ] && echo "  ✅ $n 存在 (operstate=$(cat /sys/class/net/$n/operstate 2>/dev/null || echo '?'))" \
    || echo "  ⚠ $n 未出现（查 OLT 侧是否透传该 VLAN、pon0 是否 UP）"
done
echo

echo "==================== 6) sysfs 立即生效：Snooping / Querier / mrouter ===================="
setw() { [ -w "$1" ] || return 0; [ "$(cat "$1" 2>/dev/null)" = "$2" ] && return 0; echo "$2" > "$1" 2>/dev/null || true; }
for b in /sys/class/net/*/bridge; do
  [ -d "$b" ] || continue
  br="$(basename "$(dirname "$b")")"
  setw "$b/multicast_snooping"      1
  setw "$b/multicast_querier"       1
  setw "$b/multicast_query_interval" 6000   # 1/100 秒 = 60s
  setw "$b/multicast_router"        2      # ★ 桥自身端口：CPU 收全部组播
  setw "$b/stp_state"               0
  echo -n "  桥 $br : snooping=$(cat "$b/multicast_snooping" 2>/dev/null) "
  echo    "querier=$(cat "$b/multicast_querier" 2>/dev/null) interval=$(cat "$b/multicast_query_interval" 2>/dev/null) mrouter=$(cat "$b/multicast_router" 2>/dev/null || echo n/a) stp=$(cat "$b/stp_state" 2>/dev/null)"
  for p in /sys/class/net/$br/brif/*; do
    [ -d "$p" ] || continue
    setw "$p/multicast_router"      1
    setw "$p/multicast_fast_leave"  1
    case "$(basename "$p")" in
      phy*-ap*|wlan*|ra[0-9]*|rai[0-9]*|wl*) setw "$p/multicast_to_unicast" 1 ;;
    esac
  done
done
echo "  ✅ querier=1 已开（IGMP Snooping 有了它 MDB 才不会 ~125s 老化断流）"
echo

echo "==================== 7) 重载防火墙 + 起 rtp2httpd ===================="
if command -v fw4 >/dev/null 2>&1; then
  fw4 reload >/dev/null 2>&1 && echo "  ✅ fw4 reload 完成（已建立的 SSH 不受影响）" || echo "  ⚠ fw4 reload 未成功"
else
  /etc/init.d/firewall restart >/dev/null 2>&1 || true
fi
if [ -x /etc/init.d/rtp2httpd ]; then
  /etc/init.d/rtp2httpd enable  >/dev/null 2>&1 || true
  /etc/init.d/rtp2httpd restart >/dev/null 2>&1 || true
  sleep 2
  echo "  status: $(/etc/init.d/rtp2httpd status 2>/dev/null)"
  echo "  进程  : $(ps w 2>/dev/null | grep '[r]tp2httpd' | head -3)"
else
  echo "  ❌ 无 /etc/init.d/rtp2httpd（包未编入，需重编 v34 固件）"
fi
echo "  实际命令行（procd 生成的参数）:"
echo "    ubus call service list '{\"name\":\"rtp2httpd\"}' 2>/dev/null | grep -A20 rtp2httpd | head -25"
echo

echo "==================== 8) 验证 ===================="
printf '  4022 监听 : '
if grep -qiE ':0FB6 ' /proc/net/tcp /proc/net/tcp6 2>/dev/null; then echo "✅ 有"; else echo "❌ 无（看上面 status / logread -e rtp2httpd）"; fi
echo "  multicast_querier(br-iptv) : $(cat $BRQ/multicast_querier 2>/dev/null || echo '桥未建')"
echo "  multicast_router(br-iptv)  : $(cat $BRQ/multicast_router 2>/dev/null || echo '桥未建')"
echo "  igmpproxy 进程 : $(pidof igmpproxy 2>/dev/null || echo '✅ 无')"
echo "  组播组成员 : cat /proc/net/igmp | grep -E '^[^0-9]' | head"
echo "  播放地址   : http://<LAN_IP>:4022/rtp/225.x.x.x:port"
echo "  状态页     : http://<LAN_IP>:4022/status"
echo
echo "  日志（把真正的报错贴回来）："
echo "    logread -e rtp2httpd | tail -30"
echo "    logread -e igmp-snoop | tail -10"
echo "    nft list table inet multicast_allow"
echo "    uci show firewall.mcast_allow_udp_fwd"
echo

echo "==================== 回退（万一桥接两个 VLAN 后串流/异常）===================="
echo "  uci -q delete network.iptv_2208; uci -q delete network.iptv_3801"
echo "  uci -q delete network.br_iptv;  uci -q delete network.iptv; uci -q delete firewall.iptv"
echo "  uci commit network; uci commit firewall; ifdown iptv; fw4 reload"
echo
echo "  ⚠ 两个不同 VID 桥进同一个 br-iptv = 二层广播域合并。若 2208 是组播 VLAN、"
echo "     3801 是点播/管理 VLAN，部分运营商下会串流或不通；真遇到就拆成两个桥，"
echo "     只把组播那个给 rtp2httpd 的 upstream_interface。"
echo "  ⚠ 本脚本改的是运行期 UCI，重刷固件会丢 → v34 包里有"
echo "     files/etc/uci-defaults/99-zz-iptv-vlan 做编译期固化。"
echo "  ⚠ 刷 v34 若不勾「保留配置」，LAN 会被出厂默认改回 192.168.1.1，"
echo "     届时 http://172.100.10.254/tjcnc.m3u 和你自己都连不上，记得改回来。"
exit 0
