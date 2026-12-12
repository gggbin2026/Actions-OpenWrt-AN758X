#!/bin/sh
# 服务_现机一键.sh —— 已刷固件，SSH 整段粘贴
# 修「上网时间控制Plus 未运行」+ 清掉抢 53 的旧规则 + PassWall 启动检查
# 2026-11-25；不依赖仓库文件，全部内联。
echo "==================== 1) 诊断 ===================="
echo -n "  iptables 命令    : "; command -v iptables || echo "❌ 不存在 → 这就是 miaplus 永远「未运行」的原因"
echo -n "  nft 命令         : "; command -v nft || echo "无"
echo -n "  旧 miaplus 配置  : "; cat /etc/config/miaplus 2>/dev/null | tr '\n' ' ' || echo "（无）"; echo
echo -n "  fw3 include      : "; uci -q get firewall.miaplus 2>/dev/null || echo "无"
echo -n "  miaplus enable   : "; uci -q get miaplus.@basic[0].enable 2>/dev/null || echo "无"
echo -n "  PassWall enabled : "; uci -q get passwall.@global[0].enabled 2>/dev/null || echo "无"
echo -n "  PassWall 节点    : "; uci -q get passwall.@global[0].node 2>/dev/null || echo "❌ 没选节点（PassWall 不会启动代理）"
echo -n "  节点段数量       : "; uci show passwall 2>/dev/null | grep -c '=nodes' || echo 0
echo

echo "==================== 2) 清掉旧 fw3 include / 53 劫持 ===================="
if uci -q get firewall.miaplus >/dev/null 2>&1; then
  uci -q delete firewall.miaplus; uci -q commit firewall
  echo "  ✅ 已删除 firewall.miaplus（fw4 会执行它 → 抢 53）"
else
  echo "  firewall.miaplus 不存在，无需删"
fi
# 若系统侥幸有 iptables-nft 兼容层，清掉 MIAPLUS 链与 53 REDIRECT
if command -v iptables >/dev/null 2>&1; then
  for t in filter nat; do
    iptables -t "$t" -D PREROUTING -p udp --dport 53 -j REDIRECT --to-ports 53 -m comment --comment "Rule For Control" 2>/dev/null
    iptables -t "$t" -D PREROUTING -p tcp --dport 53 -j REDIRECT --to-ports 53 -m comment --comment "Rule For Control" 2>/dev/null
    iptables -t "$t" -D INPUT -p udp --dport 53 -j MIAPLUS 2>/dev/null
    iptables -t "$t" -D INPUT -p tcp --dport 53 -j MIAPLUS 2>/dev/null
    iptables -t "$t" -F MIAPLUS 2>/dev/null
    iptables -t "$t" -X MIAPLUS 2>/dev/null
  done
  echo "  ✅ 已清 MIAPLUS 链与 53 REDIRECT"
fi
echo

echo "==================== 3) 装 nftables 版 miaplus 后端 ===================="
cat > /etc/init.d/miaplus <<'EOF'
#!/bin/sh /etc/rc.common
START=30
STOP=10
USE_PROCD=1
APPLY=/usr/sbin/miaplus-apply
start_service() {
  [ -x "$APPLY" ] || return 0
  "$APPLY"
  logger -t miaplus "服务已启动：table inet miaplus（forward 按 MAC 管控，不碰 53）"
}
stop_service() {
  command -v nft >/dev/null 2>&1 && nft delete table inet miaplus 2>/dev/null
  logger -t miaplus "服务已停止"
}
service_triggers() { procd_add_reload_trigger miaplus; }
reload_service() { [ -x "$APPLY" ] && "$APPLY"; }
EOF

cat > /usr/sbin/miaplus-apply <<'EOF'
#!/bin/sh
log() { logger -t miaplus "$@"; }
CFG=/etc/config/miaplus
[ -f "$CFG" ] || exit 0
command -v nft >/dev/null 2>&1 || exit 0
# ⚠ busybox ash / dash 的 $(( )) **不支持 bash 的 10# 前缀**，
#   date +%H 返回 "08" 直接算会被当八进制报错。纯 POSIX 去前导零。
strip0() { _v="$1"; while [ "${_v#0}" != "$_v" ]; do _v="${_v#0}"; done; [ -n "$_v" ] || _v=0; echo "$_v"; }

DOW="$(date +%u)"; NOW="$(date +%H:%M)"
NOW_MIN=$(( $(strip0 "${NOW%%:*}") * 60 + $(strip0 "${NOW##*:}") ))
u() { uci -q get "$1" 2>/dev/null; }
in_window() {
  _on="$1"; _off="$2"
  case "$_on" in *:*) ;; *) return 1 ;; esac
  case "$_off" in *:*) ;; *) return 1 ;; esac
  _a=$(( $(strip0 "${_on%%:*}") * 60 + $(strip0 "${_on##*:}") ))
  _b=$(( $(strip0 "${_off%%:*}") * 60 + $(strip0 "${_off##*:}") ))
  if [ "$_a" -le "$_b" ]; then [ "$NOW_MIN" -ge "$_a" ] && [ "$NOW_MIN" -le "$_b" ]
  else [ "$NOW_MIN" -ge "$_a" ] || [ "$NOW_MIN" -le "$_b" ]; fi
}
template_allows() {
  _t="$1"; _i=0
  while [ "$_i" -lt 100 ]; do
    _en="$(u "miaplus.@${_t}[${_i}].enable")"
    [ -z "$_en" ] && break
    if [ "$_en" = "1" ]; then
      _z="$(u "miaplus.@${_t}[${_i}].z${DOW}")"
      if [ "$_z" != "0" ] && in_window "$(u "miaplus.@${_t}[${_i}].timeon")" "$(u "miaplus.@${_t}[${_i}].timeoff")"; then return 0; fi
    fi
    _i=$((_i+1))
  done
  return 1
}
EN="$(u miaplus.@basic[0].enable)"; [ -z "$EN" ] && EN=0
F=/tmp/miaplus.nft
{
  echo 'table inet miaplus'; echo 'flush table inet miaplus'
  echo 'table inet miaplus {'; echo '    chain forward {'
  echo '        type filter hook forward priority 0; policy accept;'
  if [ "$EN" = "1" ]; then
    _i=0; BLOCKED=0
    while [ "$_i" -lt 100 ]; do
      _en="$(u "miaplus.@macbind[${_i}].enable")"
      [ -z "$_en" ] && break
      _mac="$(u "miaplus.@macbind[${_i}].macaddr")"
      _tpl="$(u "miaplus.@macbind[${_i}].template")"
      if [ "$_en" = "1" ] && [ -n "$_mac" ] && [ -n "$_tpl" ]; then
        _mac="$(printf '%s' "$_mac" | tr 'A-F-' 'a-f:')"
        if ! template_allows "$_tpl"; then
          echo "        ether saddr $_mac drop comment \"miaplus: outside schedule\""
          BLOCKED=$((BLOCKED+1))
        fi
      fi
      _i=$((_i+1))
    done
    LOGMSG="enable=1  ${NOW} 周${DOW}  阻断 ${BLOCKED} 个 MAC"
  else
    LOGMSG="enable=0  未启用，chain 为空"
  fi
  echo '    }'; echo '}'
} > "$F"
log "${LOGMSG}"
nft -c -f "$F" >/dev/null 2>&1 || { log "nft 校验失败，保留旧规则"; exit 0; }
nft -f "$F" 2>/dev/null || log "nft 加载失败"
exit 0
EOF

# 覆盖 LuCI controller 的状态判定（原来靠 iptables -L）
cat > /usr/lib/lua/luci/controller/miaplus.lua <<'EOF'
module("luci.controller.miaplus",package.seeall)
function index()
	if not nixio.fs.access("/etc/config/miaplus") then return end
	entry({"admin", "services", "miaplus"}, cbi("base"), _("Internet Access Schedule Control Plus"), 30).dependent = true
	entry({"admin", "services", "miaplus", "status"}, call("act_status")).leaf = true
	entry({"admin", "services", "miaplus", "base"}, cbi("base"), _("Base Setting"), 40).leaf = true
	entry({"admin", "services", "miaplus", "advanced"}, cbi("advanced"), _("Advance Setting"), 50).leaf = true
	entry({"admin", "services", "miaplus", "template"}, cbi("template"), nil).leaf = true
end
function act_status()
	local e = {}
	e.running = luci.sys.call("nft list table inet miaplus >/dev/null 2>&1") == 0
	luci.http.prepare_content("application/json")
	luci.http.write_json(e)
end
EOF

chmod +x /etc/init.d/miaplus /usr/sbin/miaplus-apply
[ -f /etc/miaplus.include ] && printf '#!/bin/sh\nexit 0\n' > /etc/miaplus.include && chmod +x /etc/miaplus.include
sh -n /etc/init.d/miaplus && sh -n /usr/sbin/miaplus-apply && echo "  ✅ 两个脚本语法通过"

# 出厂配置：enable=1（空规则＝运行状态、不限制任何客户端）
if [ ! -f /etc/config/miaplus ]; then
  cat > /etc/config/miaplus <<'EOF'
config basic
	option enable '1'
	option strict '0'
	option ipv6enable '0'

config templates
	option enable '1'
	option title 'default'
EOF
else
  [ "$(uci -q get miaplus.@basic[0].enable)" != "1" ] && uci -q set miaplus.@basic[0].enable='1' && uci -q commit miaplus
fi

# cron 每分钟重算（nftables 无内建时间段匹配）
if command -v crontab >/dev/null 2>&1; then
  T="$(mktemp)"; crontab -l 2>/dev/null | grep -vF '/usr/sbin/miaplus-apply' > "$T" || true
  echo '* * * * * /usr/sbin/miaplus-apply >/dev/null 2>&1' >> "$T"
  crontab "$T" 2>/dev/null; rm -f "$T"; echo "  ✅ 已注册 cron"
fi

/etc/init.d/miaplus enable 2>/dev/null
/etc/init.d/miaplus restart 2>/dev/null
sleep 1
echo -n "  table inet miaplus : "; nft list table inet miaplus >/dev/null 2>&1 && echo "✅ 存在（LuCI 应显示 RUNNING）" || echo "❌ 未建立"
echo

echo "==================== 4) PassWall 检查 ===================="
echo "  enabled = $(uci -q get passwall.@global[0].enabled 2>/dev/null || echo 0)   node = $(uci -q get passwall.@global[0].node 2>/dev/null || echo 未设置)"
echo "  节点段  = $(uci show passwall 2>/dev/null | grep -c '=nodes') 个"
echo "  ⚠ 没节点就不会启动代理：服务 → PassWall → 节点订阅(填订阅URL并更新)"
echo "       → 节点列表(选一个) → 基本设置(勾「启用」) → 等 10~30 秒刷新"
echo "  首页「GitHub 连接失败」是浏览器直连测试，不是 PassWall 状态，不用管"
echo "  详细三步见仓库 固件修复与配置总览.md 附录 A"
echo "  日志：logread -e PSW | tail -40"
echo

# 刷 LuCI 索引缓存，状态页立刻用新 controller
rm -f /tmp/luci-indexcache /tmp/luci-indexcache.* 2>/dev/null
[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart >/dev/null 2>&1 || true
echo "  ✅ LuCI 索引缓存已刷新，Ctrl+F5 刷新页面查看"

echo
echo "==================== 5) v13 服务自启兜底 ===================="
# cron：miaplus 每分钟重算 + taskplan 定时都靠它
CRONTAB=/etc/crontabs/root
LINE='* * * * * /usr/sbin/miaplus-apply >/dev/null 2>&1'
if [ -x /etc/init.d/cron ]; then
  mkdir -p /etc/crontabs
  [ -f "$CRONTAB" ] || : > "$CRONTAB"
  T="$(mktemp)"; grep -vF '/usr/sbin/miaplus-apply' "$CRONTAB" 2>/dev/null > "$T" || true
  echo "$LINE" >> "$T"; cat "$T" > "$CRONTAB"; rm -f "$T"
  chmod 600 "$CRONTAB" 2>/dev/null || true
  /etc/init.d/cron enable 2>/dev/null || true
  /etc/init.d/cron restart 2>/dev/null || true
  echo -n "  crond        : "; pidof crond >/dev/null 2>&1 && echo "✅ 运行中" || echo "⚠ 未起（查 logread）"
else
  echo "  ⚠ /etc/init.d/cron 不存在"
fi
# sysntpd：NTP 服务端
if [ -x /etc/init.d/sysntpd ]; then
  uci -q set system.ntp.enable_server='1'; uci -q commit system
  /etc/init.d/sysntpd enable 2>/dev/null || true
  /etc/init.d/sysntpd restart 2>/dev/null || true
  echo -n "  ntpd :123   : "; pidof ntpd >/dev/null 2>&1 && echo "✅ 运行中" || echo "⚠ 未起"
fi
# rtp2httpd：上游默认 disabled=1
if [ -x /etc/init.d/rtp2httpd ]; then
  if [ -f /etc/config/rtp2httpd ]; then
    uci -q set rtp2httpd.@rtp2httpd[0].disabled='0'
    # 删整个 listen 列表再写唯一值：清掉旧端口以及任何残留监听
    uci -q delete rtp2httpd.@rtp2httpd[0].listen 2>/dev/null || true
    uci -q add_list rtp2httpd.@rtp2httpd[0].listen='4022'
    uci -q commit rtp2httpd
  fi
  /etc/init.d/rtp2httpd enable 2>/dev/null || true
  /etc/init.d/rtp2httpd restart 2>/dev/null || true
  echo -n "  rtp2httpd    : "; pidof rtp2httpd >/dev/null 2>&1 && echo "✅ 运行中 (:4022)" || echo "⚠ 未起（查 logread -e rtp2httpd）"
else
  echo "  rtp2httpd    : 未安装，跳过"
fi
# USB 打印：包默认 disabled=0，改成开箱即用（无打印机时 init 不启动实例，安全）
if [ -x /etc/init.d/p910nd ]; then
  if uci -q get p910nd.@p910nd[0] >/dev/null 2>&1; then
    uci -q set p910nd.@p910nd[0].enabled='1'
    uci -q commit p910nd
  fi
  /etc/init.d/p910nd enable 2>/dev/null || true
  /etc/init.d/p910nd restart 2>/dev/null || true
  echo "  p910nd       : ✅ 已默认启用（插上打印机即用 :9100）"
fi
for SVC in ttyd taskplan watchdog maofan-collector nft-qos fastnet homebox; do
  [ -x "/etc/init.d/$SVC" ] && /etc/init.d/"$SVC" enable 2>/dev/null || true
done
# 统一 reload：让组播放行 include 生效
command -v fw4 >/dev/null 2>&1 && fw4 reload >/dev/null 2>&1 && echo "  ✅ fw4 reload：rogue_dhcp / multicast_allow 两条 include 已加载"
echo
echo "  仍需手动配置：PassWall（订阅→选节点→勾启用）、花生壳 DDNS（Oray 账号）、"
echo "                rtp2httpd 节目源（upstream_interface）；omcproxy 按需，igmpproxy 已移除"
echo "  USB 打印 p910nd 已默认启用，插上打印机即用 :9100"

# =====================================================================
# ★ v21 段（2026-11-29）：IPv6 全关 / 顺序分配 IP / 双频无线 /
#   rtp2httpd 仅 4022 / MaoFan 主题与采集器 / 文件传输目录
# =====================================================================
echo "---- v21: IPv6 全关 + 顺序分配 IP ----"
uci -q delete network.globals.dhcp_default_duid 2>/dev/null
uci -q delete network.globals.ula_prefix 2>/dev/null
uci -q delete network.wan6 2>/dev/null
uci -q delete network.wan_6 2>/dev/null
for s in $(uci -q show network 2>/dev/null | sed -n "s/^network\.\([A-Za-z0-9_-]*\)\.proto='dhcpv6'$/\1/p"); do
  uci -q delete "network.$s" 2>/dev/null
done
for s in $(uci -q show network 2>/dev/null | sed -n 's/^network\.\([A-Za-z0-9_-]*\)=interface$/\1/p'); do
  [ "$s" = "loopback" ] && continue
  for k in ip6assign ip6class ip6hint ip6prefix ip6ifaceid; do uci -q delete "network.$s.$k" 2>/dev/null; done
  uci -q set "network.$s.ipv6=0"; uci -q set "network.$s.delegate=0"
done
for k in ra_management ra_default ra_flags ra_slaac ra_offlink ndproxy_slave ndproxy_routing; do
  uci -q delete "dhcp.lan.$k" 2>/dev/null
done
uci -q set dhcp.lan.ra='disabled'; uci -q set dhcp.lan.dhcpv6='disabled'; uci -q set dhcp.lan.ndp='disabled'
uci -q set dhcp.@dnsmasq[0].sequential_ip='1'
uci -q set dhcp.@dnsmasq[0].filter_aaaa='1'
uci -q commit network; uci -q commit dhcp
[ -x /etc/init.d/odhcpd ] && { /etc/init.d/odhcpd disable; /etc/init.d/odhcpd stop; } 2>/dev/null
echo "  uci get network.globals.dhcp_default_duid → $(uci -q get network.globals.dhcp_default_duid 2>/dev/null || echo 已删)"
echo "  sequential_ip → $(uci -q get dhcp.@dnsmasq[0].sequential_ip)"

echo "---- v21: 双频无线信道 auto / 2.4G 20-40MHz ----"
[ -x /etc/init.d/wifi ] && wifi reload 2>/dev/null
sh /rom/etc/uci-defaults/96-wifi-5g-cn 2>/dev/null || sh /etc/uci-defaults/96-wifi-5g-cn 2>/dev/null || echo "  （首启脚本已自删，可直接 uci set wireless.<radio>.channel=auto）"
uci -q show wireless | grep -E 'channel=|htmode=' | head -12

echo "---- v21: rtp2httpd 只留 4022 ----"
uci -q delete rtp2httpd.@rtp2httpd[0].listen 2>/dev/null
uci -q add_list rtp2httpd.@rtp2httpd[0].listen='4022'
uci -q delete rtp2httpd.@rtp2httpd[0].port 2>/dev/null
# FCC UDP 端口池：为空补默认、非法才规范化，合法值（用户自定义）保留
FCCR="$(uci -q get rtp2httpd.@rtp2httpd[0].fcc_listen_port_range 2>/dev/null)"
if [ -z "$FCCR" ]; then
  uci -q set rtp2httpd.@rtp2httpd[0].fcc_listen_port_range='40000-40100'
elif ! echo "$FCCR" | grep -qE '^[0-9]+-[0-9]+$'; then
  uci -q set rtp2httpd.@rtp2httpd[0].fcc_listen_port_range='40000-40100'
  echo "  FCC 端口范围 '$FCCR' 非法 → 40000-40100"
fi
uci -q set rtp2httpd.@rtp2httpd[0].disabled='0'
uci -q commit rtp2httpd && /etc/init.d/rtp2httpd restart 2>/dev/null
echo "  HTTP listen → $(uci -q get rtp2httpd.@rtp2httpd[0].listen)"
echo "  FCC UDP 池 → $(uci -q get rtp2httpd.@rtp2httpd[0].fcc_listen_port_range)"

echo "---- v40: MaoFan 主题 / 采集器 ----"
if [ -d /www/luci-static/maofan ]; then
  uci -q set luci.themes.Maofan=/luci-static/maofan
  uci -q set luci.main.mediaurlbase=/luci-static/maofan
  uci -q commit luci
  # R3 低占用口径：上游默认 3s/15min 太密，10s/5min 曲线仍流畅
  uci -q set maofan.main.interval='10'
  uci -q set maofan.main.history_minutes='5'
  uci -q set maofan.main.wallpaper_mode='gradient'
  uci -q set maofan.main.update_check='0'
  uci -q commit maofan
  if [ -f /etc/init.d/maofan-collector ]; then
    [ -x /etc/init.d/maofan-collector ] || chmod 755 /etc/init.d/maofan-collector 2>/dev/null || :
    [ -x /etc/init.d/maofan-collector ] && /etc/init.d/maofan-collector enable 2>/dev/null || true
    # 参数改了必须 restart，collector.uc 只在启动时读 cfg
    [ -x /etc/init.d/maofan-collector ] && /etc/init.d/maofan-collector restart 2>/dev/null || true
  fi
  echo "  ✅ mediaurlbase=$(uci -q get luci.main.mediaurlbase 2>/dev/null) / 采集器执行位=$([ -x /etc/init.d/maofan-collector ] && echo OK || echo 缺失) / 采集 $(uci -q get maofan.main.interval 2>/dev/null)s"
  echo "  浏览器 Ctrl+F5（LuCI 缓存旧 CSS）"
else
  echo "  ℹ 本固件未编入 MaoFan（旧固件请用 sh tools/MaoFan_现机启用.sh）"
fi


echo "---- v21: 文件传输目录 ----"
mkdir -p /www/upload && chmod 0755 /www/upload
rm -f /tmp/luci-indexcache /tmp/luci-indexcache.* 2>/dev/null
[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd restart >/dev/null 2>&1
echo "  ✅ LuCI：系统 → 文件传输（上传目标 /www 或 /www/upload）"
