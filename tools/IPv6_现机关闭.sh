#!/bin/sh
# ================================================================
# IPv6_现机关闭.sh —— 已刷机不用重编，SSH 整段粘贴即可
#   用途：关闭「启用 IPv6」「IPv6 源路由」「委派 IPv6 前缀」等所有 IPv6
#         相关开关，并把 DHCP 租期改成 2h。
#   自包含：把与固件完全同一份 ipv6-off-apply 落到 /usr/sbin/，
#           以后开机由 zz-ipv6-off（若固件里已有）继续复核。
#   幂等：可反复跑；值没变不写 flash，不断网、不重启 network。
# ================================================================
set -u

echo "=== 1/4 落库 /usr/sbin/ipv6-off-apply ==="
cat > /usr/sbin/ipv6-off-apply <<'IPV6OFF_LIB_EOF'
#!/bin/sh
# ================================================================
# ipv6-off-apply —— IPv6 全关 + DHCP 租期 2h（幂等，可反复执行）
# 仓库：gggbin2026/Actions-OpenWrt-AN758X  ·  v32 / 2026-12-05
#
# 用户要求：「启用 IPv6 / IPv6 源路由 也都要关闭，凡是涉及到 IPv6
#            都要关闭」「DHCP 服务时间修改为 2H」。
#
# 为什么要有这个库（v21 的 99-z-custom-defaults 不够）：
#   1) LuCI「接口 → 高级设置 → IPv6 source routing」= option sourcefilter，
#      官方 interfaces.js:1343 明确写了 `o.default = o.enabled`（默认勾选）。
#      旧脚本只写 ipv6=0 / delegate=0，**漏了 sourcefilter**，界面仍打勾。
#   2) 旧脚本只处理 =interface 段、只处理 dhcp.lan，RA/DHCPv6 键删得不干净，
#      IPv6 隧道协议（6in4/6to4/6rd/dslite/map/464xlat）也没删。
#   3) uci-defaults 只在首次开机跑一次；跨版本 sysupgrade 勾「保留配置」
#      旧 /etc/config/* 盖回来，IPv6 整组复活 —— 这是「刷完还是没关」主因。
#      所以本库同时被 /etc/init.d/zz-ipv6-off 每次开机调用。
#
# 编译期 CONFIG_IPV6 / CONFIG_KERNEL_IPV6 本来就是 is not set，内核没有
# IPv6 栈；界面里那些复选框是 LuCI 前端通用渲染。本库把 UCI 显式写成
# 0 / disabled，界面显示关闭，也杜绝以后内核带 IPv6 时被重新启用。
#
# 设计：每个 set 前先 get 比较，只有真的不同才写；changed=0 就不 commit，
# 绝大多数开机是零写入，不耗 flash。
# ================================================================

LEASE='2h'
log() { logger -t ipv6-off "$@" 2>/dev/null || :; }

changed=0

# 值不同才 set（uci get 失败 = 键不存在 = 需要写）
u_set() {
	cur="$(uci -q get "$1" 2>/dev/null || true)"
	if [ "$cur" != "$2" ]; then
		uci -q set "$1=$2" 2>/dev/null || return 0
		changed=1
	fi
}

u_del() {
	if uci -q get "$1" >/dev/null 2>&1; then
		uci -q delete "$1" 2>/dev/null || return 0
		changed=1
	fi
}

[ -f /etc/config/network ] || { log "无 /etc/config/network，跳过"; exit 0; }

# ---------------------------------------------------------------
# 1. 全局网络选项：IPv6 ULA 前缀 / 默认 DUID
# ---------------------------------------------------------------
u_del network.globals.ula_prefix
u_del network.globals.dhcp_default_duid

# ---------------------------------------------------------------
# 2. 删除 WAN6 / wan_6 / 所有 IPv6 隧道型接口
# ---------------------------------------------------------------
u_del network.wan6
u_del network.wan_6
for sec in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\([^=]*\)=\([a-z0-9_-]*\)$/\1 \2/p' | awk '$2=="interface"{print $1}'); do
	[ "$sec" = "loopback" ] && continue   # 回环口不参与 IPv6，别给它加无关字段
	proto="$(uci -q get "network.$sec.proto" 2>/dev/null || true)"
	case "$proto" in
		dhcpv6|6in4|6to4|6rd|dslite|map|464xlat|hnet6|pppoev6)
			uci -q delete "network.$sec" 2>/dev/null || :
			changed=1
			log "已删 IPv6 接口 $sec (proto=$proto)"
			continue ;;
	esac

	# 3. 逐接口：删全部 IPv6 字段 + 显式关三个开关
	#    ipv6        = 「启用 IPv6 / 获取 IPv6 地址」
	#    delegate    = 「委派 IPv6 前缀」（LuCI 默认勾选）
	#    sourcefilter= 「IPv6 源路由」（LuCI 默认勾选，v21 漏掉的那个）
	for k in ip6assign ip6class ip6hint ip6prefix ip6ifaceid ip6weight \
	         ip6gw ip6table ip6prefix_filter ip6neighproxy; do
		u_del "network.$sec.$k"
	done
	u_set "network.$sec.ipv6" '0'
	u_set "network.$sec.delegate" '0'
	u_set "network.$sec.sourcefilter" '0'
done

# device / globals 等段里若被旧配置塞了 IPv6 字段，也扫一遍删掉
for line in $(uci -q show network 2>/dev/null | sed -n 's/^\(network\.[^.]*\)\.\(ip6[a-zA-Z0-9_]*\)=.*/\1.\2/p'); do
	u_del "$line"
done

# ---------------------------------------------------------------
# 4. DHCP：所有 config dhcp 段租期 2h + IPv6 服务全部 disabled
#    dnsmasq.init:573 `config_get leasetime "$cfg" leasetime 12h`，
#    值原样拼进 --dhcp-range=...,<leasetime>，'2h' 是合法写法。
# ---------------------------------------------------------------
if [ -f /etc/config/dhcp ]; then
	for sec in $(uci -q show dhcp 2>/dev/null | sed -n 's/^dhcp\.\([^=]*\)=dhcp$/\1/p'); do
		u_set "dhcp.$sec.leasetime" "$LEASE"

		# 先按「键名前缀」扫掉新旧版本各种 ra_* / dhcpv6_* / ndproxy_* / ip6*
		for line in $(uci -q show "dhcp.$sec" 2>/dev/null \
			| sed -n 's/^\(dhcp\.[^.]*\)\.\(ra_[a-zA-Z0-9_]*\|dhcpv6_[a-zA-Z0-9_]*\|ndproxy_[a-zA-Z0-9_]*\|ip6[a-zA-Z0-9_]*\)=.*/\1.\2/p'); do
			u_del "$line"
		done
		# 固定键（LuCI「IPv6 设置」页的那些开关）
		#   ⚠ 下面要 u_set 成 0 的五个键不要放进删除表，否则「删了又设」
		#      会让 changed 永远为 1，每次开机都白写一次 flash。
		for k in dnr; do
			u_del "dhcp.$sec.$k"
		done
		u_set "dhcp.$sec.ra" 'disabled'
		u_set "dhcp.$sec.dhcpv6" 'disabled'
		u_set "dhcp.$sec.ndp" 'disabled'
		u_set "dhcp.$sec.ndproxy_routing" '0'
		u_set "dhcp.$sec.ndproxy_slave" '0'
		u_set "dhcp.$sec.master" '0'
		u_set "dhcp.$sec.dns_service" '0'
	done

	# 全局：过滤 AAAA（内核无 IPv6，返回 AAAA 也连不上）
	if uci -q get dhcp.@dnsmasq[0] >/dev/null 2>&1; then
		u_set dhcp.@dnsmasq[0].filter_aaaa '1'
	fi
fi

# ---------------------------------------------------------------
# 5. 其余涉及 IPv6 的开关
# ---------------------------------------------------------------
# PassWall 的 IPv6 代理过滤（保留既有口径：0 = 不额外过滤）
if [ -f /etc/config/passwall ] && uci -q get passwall.@global[0] >/dev/null 2>&1; then
	u_set passwall.@global[0].filter_proxy_ipv6 '0'
fi
# 防火墙 defaults：fw3 认识 disable_ipv6，fw4 忽略该键（UCI 里多一个键无害）
#   ⚠ 先判段存在再写，避免 @defaults[0] 不存在时 uci set 凭空建一个段
if [ -f /etc/config/firewall ] && uci -q get firewall.@defaults[0] >/dev/null 2>&1; then
	u_set firewall.@defaults[0].disable_ipv6 '1'
fi

# ---------------------------------------------------------------
# 6. 提交（只在真有变化时写 flash）+ 停 odhcpd
# ---------------------------------------------------------------
if [ "$changed" = "1" ]; then
	uci -q commit network 2>/dev/null || :
	uci -q commit dhcp 2>/dev/null || :
	uci -q commit firewall 2>/dev/null || :
	uci -q commit passwall 2>/dev/null || :
	log "已写入：IPv6(含 sourcefilter 源路由) 全关 · ULA/DUID/WAN6/隧道接口清除 · RA/DHCPv6/NDP disabled · DHCP 租期 ${LEASE}"
else
	log "复核通过：IPv6(含源路由) 已全关，DHCP 租期 ${LEASE}，无需写入"
fi

if [ -x /etc/init.d/odhcpd ]; then
	/etc/init.d/odhcpd disable >/dev/null 2>&1 || :
	/etc/init.d/odhcpd stop    >/dev/null 2>&1 || :
fi

exit 0
IPV6OFF_LIB_EOF
chmod 0755 /usr/sbin/ipv6-off-apply || { echo "❌ 无写权限，请用 root 执行"; exit 1; }
echo "   ✅ 已写入"

echo "=== 2/4 执行（IPv6 全关 + 租期 2h）==="
/usr/sbin/ipv6-off-apply || { echo "❌ 执行失败"; exit 1; }

echo "=== 3/4 挂开机复核服务 ==="
if [ -x /etc/init.d/zz-ipv6-off ]; then
  /etc/init.d/zz-ipv6-off enable >/dev/null 2>&1 && echo "   ✅ zz-ipv6-off 已 enable（每次开机复核）"
else
  cat > /etc/init.d/zz-ipv6-off <<'RCEOF'
#!/bin/sh /etc/rc.common
START=18
start() { /usr/sbin/ipv6-off-apply >/dev/null 2>&1; return 0; }
boot()  { start; }
RCEOF
  chmod 0755 /etc/init.d/zz-ipv6-off
  /etc/init.d/zz-ipv6-off enable >/dev/null 2>&1 || :
  echo "   ✅ 已补建并 enable zz-ipv6-off（下次重编后由固件自带）"
fi

echo "=== 4/4 诊断 ==="
echo "--- network 里残留的 IPv6 接口/字段（应为空或全是 0）---"
uci -q show network 2>/dev/null | grep -Ei 'ipv6|ip6|ula_prefix|dhcp_default_duid|sourcefilter|delegate|dhcpv6|6in4|6to4|6rd|dslite|464xlat' || echo "   ✅ 无残留"
echo "--- 关键开关 ---"
for k in network.wan.ipv6 network.wan.delegate network.wan.sourcefilter network.lan.ipv6 network.lan.delegate network.lan.sourcefilter; do
  printf '   %-34s = %s\n' "$k" "$(uci -q get "$k" 2>/dev/null || echo '(未设置)')"
done
echo "--- DHCP 租期（应为 2h）---"
for sec in $(uci -q show dhcp 2>/dev/null | sed -n 's/^dhcp\.\([^=]*\)=dhcp$/\1/p'); do
  printf '   dhcp.%-12s leasetime = %s\n' "$sec" "$(uci -q get dhcp.$sec.leasetime 2>/dev/null || echo '(未设置)')"
done
echo "--- IPv6 服务 ---"
for k in ra dhcpv6 ndp; do printf '   dhcp.lan.%-8s = %s\n' "$k" "$(uci -q get dhcp.lan.$k 2>/dev/null || echo '(未设置)')"; done
echo "--- 内核 IPv6 栈 ---"
[ -d /proc/sys/net/ipv6 ] && echo "   ⚠ /proc/sys/net/ipv6 存在（本固件编译期已关，正常应不存在）" || echo "   ✅ 内核未编 IPv6 栈"
echo "--- 日志 ---"
logread -e ipv6-off 2>/dev/null | tail -3 || :
echo
echo "✅ 完成。LuCI 刷新（Ctrl+F5）后看："
echo "   网络 → 接口 → WAN/LAN → 高级设置：启用 IPv6 / 委派 IPv6 前缀 / IPv6 源路由 都不打勾"
echo "   网络 → 接口 → LAN → DHCP 服务器 → 常规设置：租期 2h"
echo "   全局网络选项：无 IPv6 ULA 前缀、无默认 DUID；无 WAN6 接口"
exit 0
