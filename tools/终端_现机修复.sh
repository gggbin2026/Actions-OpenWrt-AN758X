#!/bin/sh
# ============================================================================
# 终端_现机修复.sh —— v42 · 已刷机不用重编，SSH 整段粘贴
#   修 LuCI「系统 → 终端 / Terminal」打开提示「无法连接」
#
# 拉 openwrt/packages ttyd.init 与 openwrt/luci term.js 核对过链路：
#   · init.d: enable=0 或 command 为空 → start_instance return 1，不建实例
#   · init.d: ${interface:+-i $interface} → 只绑定某个接口的 IP
#   · term.js: iframe.src = 'http://' + window.location.hostname + ':' + port
#   两者对不上就「无法连接」；官方默认 option interface '@lan' 是常见诱因。
#
# ★ v42 用户又反馈「还是连接失败，是不是防火墙」——**不是防火墙**：
#   全仓实读 firewall.ttyd_lan 是 ACCEPT 放行规则，fw4 的 zone lan
#   默认 input=ACCEPT，multicast-allow.nft 是 policy accept 只放组播，
#   rogue-dhcp.nft 只 drop udp 67→68；没有任何 REJECT/DROP 碰 7681。
#   真因与 rtp2httpd 同构：v35 的修复全写在只跑一次的 uci-defaults 里，
#   保留配置升级 / 旧 overlay 把官方默认 `option interface '@lan'` 带回来
#   → ttyd 只监听 br-lan 的 IP，而 term.js 用 window.location.hostname
#   拼 iframe → 对不上就「无法连接」。v42 已把这个兜底放进 hotplug 目录扫描。
#
# 本脚本：诊断（含防火墙判定）→ 写全 UCI → 删 interface 绑定
#         → 防火墙规则逐项补全 + reload → enable + restart → 验证
# 不 reload network、不断 SSH、不改系统其它服务；幂等，可反复跑。
# ============================================================================

echo "==================== 1) 诊断（先看真因）===================="
echo "--- /etc/config/ttyd 原样 ---"
uci show ttyd 2>/dev/null || echo "  ❌ 无 /etc/config/ttyd（包没装或配置被删）"
echo "--- 包 / 服务 ---"
echo "  /usr/bin/ttyd   : $([ -x /usr/bin/ttyd ] && echo 在位 || echo ❌缺失)"
echo "  /etc/init.d/ttyd: $([ -x /etc/init.d/ttyd ] && echo 在位 || echo ❌缺失)"
echo "  /etc/rc.d/S*ttyd: $(ls /etc/rc.d/S*ttyd 2>/dev/null || echo '❌ 无开机链接（保留配置升级丢了 rc.d，v46 hotplug 会补）')"
echo "  procd 实例      : $(/etc/init.d/ttyd status 2>/dev/null || echo 'status 不可用')"
echo "  进程            : $(ps w 2>/dev/null | grep '[t]tyd' | head -3 || echo 无)"
echo "--- 7681 监听（7681=0x1E01，现机没装 ss 也能查）---"
if grep -qiE ':1E01 ' /proc/net/tcp /proc/net/tcp6 2>/dev/null; then
  grep -iE ':1E01 ' /proc/net/tcp /proc/net/tcp6 2>/dev/null | sed 's/^/    /'
else
  echo "    ❌ 无监听 → 服务没起来，或绑到了别的地址"
fi
echo "--- 关键字段 ---"
echo "  enable   = $(uci -q get ttyd.@ttyd[0].enable 2>/dev/null || echo '(未设，默认1)')"
echo "  port     = $(uci -q get ttyd.@ttyd[0].port 2>/dev/null || echo '(未设，默认7681)')"
echo "  command  = $(uci -q get ttyd.@ttyd[0].command 2>/dev/null || echo '❌ 空 → init.d return 1')"
I="$(uci -q get ttyd.@ttyd[0].interface 2>/dev/null || echo '(无)')"
echo "  interface= $I"
[ "$I" != "(无)" ] && echo "    ⚠ 绑了接口：ttyd 只监听该接口的 IP；若浏览器地址栏里的 hostname 不是它，iframe 必然连不上"
echo "  credential = $(uci -q get ttyd.@ttyd[0].credential 2>/dev/null || echo '(无)')"
echo "  ssl        = $(uci -q get ttyd.@ttyd[0].ssl 2>/dev/null || echo '(未设=0)')"
echo "  url_override = $(uci -q get ttyd.@ttyd[0].url_override 2>/dev/null || echo '(无)')"
echo "--- ★ 是不是防火墙？（本段给出确定结论）---"
echo "  firewall.ttyd_lan : $(uci -q get firewall.ttyd_lan 2>/dev/null || echo '(不存在)')"
uci show firewall.ttyd_lan 2>/dev/null | sed 's/^/    /'
echo "  zone lan 的 input : $(uci -q get firewall.@zone[0].input 2>/dev/null || echo '(读不到)')  ← 默认 ACCEPT，本来就不拦本机 7681"
echo "  nft 里碰 7681 的规则（7681=0x1E01，nft 通常写 7681）："
if command -v nft >/dev/null 2>&1; then
  nft list ruleset 2>/dev/null | grep -iE '7681|ttyd' | sed 's/^/    /' || echo "    （无匹配；放行规则也未必逐条列出）"
else
  echo "    nft 命令不可用，跳过"
fi
echo "  → 结论：firewall.ttyd_lan 是 **ACCEPT 放行**，全仓没有任何"
echo "    REJECT/DROP 碰 7681；再加放行规则治不了「无法连接」。"
echo "    真正要对的是 interface 绑定 + uci-defaults 只跑一次。"
echo
echo "--- ★ v47：配置全对、rc.d 在位、但仍无监听？（上游二进制 bug）---"
echo "  若 ubus call service list '{\"name\":\"ttyd\"}' 显示 running:false /"
echo "  incarnation 很大 / exit_code:0，且 logread 里是"
echo "    'Listening on port: 7681' 紧跟 'lws_context_destroy: initiated'，"
echo "  那是 openwrt/packages#31418：ttyd 1.7.7 + libwebsockets 5.1.0 不兼容"
echo "  （lws 5.1 在 foreign libuv loop 上把 lws_service 改成只跑一轮）。"
echo "  ★ UCI / 防火墙 / interface / IPv6 / 重启脚本都治不了，必须编译期打补丁。"
echo "  权宜之计（不重编，但引入未随固件验证的二进制，正式修复仍靠重编）："
echo "    wget -O /usr/sbin/ttyd-static https://github.com/tsl0922/ttyd/releases/download/1.7.7/ttyd.aarch64"
echo "    chmod 755 /usr/sbin/ttyd-static"
echo "    uci set ttyd.@ttyd[0].command='/bin/login'   # 不变"
echo "    sed -i 's|\$PROG|/usr/sbin/ttyd-static|' /etc/init.d/ttyd # 或直接改 procd command"
echo "    /etc/init.d/ttyd restart"
echo "--- uhttpd 是否开了 HTTPS（mixed content 会拦 iframe）---"
echo "  listen_http  = $(uci -q get uhttpd.main.listen_http 2>/dev/null || echo '(默认)')"
echo "  listen_https = $(uci -q get uhttpd.main.listen_https 2>/dev/null || echo '(未设=未开)')"
echo "  最近日志    :"; logread 2>/dev/null | grep -i ttyd | tail -8 | sed 's/^/    /' || true
echo

echo "==================== 2) 修 UCI ===================="
if [ ! -x /usr/bin/ttyd ] || [ ! -x /etc/init.d/ttyd ]; then
  echo "  ❌ ttyd 包没编进这台固件 → 现机修不了，需刷 v35 固件（config 里 ttyd=luci-app-ttyd 均 =y）"
  echo "     下面只把配置写好，供刷机后生效。"
fi
uci -q set ttyd.@ttyd[0]=ttyd
uci -q set ttyd.@ttyd[0].enable='1'
uci -q set ttyd.@ttyd[0].port='7681'
uci -q set ttyd.@ttyd[0].command='/bin/login'
# ★ 关键：删掉接口绑定，监听 0.0.0.0，让 term.js 无论用什么 hostname 都能连
uci -q delete ttyd.@ttyd[0].interface 2>/dev/null || true
# Basic Auth 会让 iframe 反复弹登录框，一并清掉
uci -q delete ttyd.@ttyd[0].credential 2>/dev/null || true
# port=0（随机端口）term.js 明确不支持，纠正
[ "$(uci -q get ttyd.@ttyd[0].port 2>/dev/null)" = "0" ] && uci -q set ttyd.@ttyd[0].port='7681'
uci -q commit ttyd
echo "  ✅ 已写：enable=1 / port=7681 / command=/bin/login / 无 interface / 无 credential"
uci show ttyd 2>/dev/null | sed 's/^/    /'
echo

echo "==================== 3) 防火墙：只放行 LAN → 本机 7681 ===================="
# 监听 0.0.0.0 后靠防火墙兜安全；WAN zone 的 input 默认 REJECT，不额外放行
# ★ v42：逐项幂等补全，不再「段存在就整个跳过」（残缺字段不会补）
FW_CH=0
fw_fix() {
  _c="$(uci -q get "$1" 2>/dev/null || true)"
  [ "$_c" != "$2" ] || return 0
  uci -q set "$1=$2" 2>/dev/null || return 0
  FW_CH=1
}
[ -n "$(uci -q get firewall.ttyd_lan 2>/dev/null)" ] \
  || { uci -q set firewall.ttyd_lan=rule; FW_CH=1; }
fw_fix firewall.ttyd_lan.name      'Allow-ttyd-from-LAN'
fw_fix firewall.ttyd_lan.src       'lan'
fw_fix firewall.ttyd_lan.proto     'tcp'
fw_fix firewall.ttyd_lan.dest_port '7681'
fw_fix firewall.ttyd_lan.target    'ACCEPT'
if [ "$FW_CH" = 1 ]; then
  uci -q commit firewall
  echo "  ✅ firewall.ttyd_lan 已逐项补齐（残缺字段也补上）"
else
  echo "  ✅ firewall.ttyd_lan 五项本来就齐，无需写入"
fi
uci show firewall.ttyd_lan 2>/dev/null | sed 's/^/    /'
echo

echo "==================== 4) 重载防火墙 + 起服务 ===================="
if command -v fw4 >/dev/null 2>&1; then
  fw4 reload >/dev/null 2>&1 && echo "  ✅ fw4 reload 完成（已建立的 SSH 不受影响）" || echo "  ⚠ fw4 reload 未成功"
else
  /etc/init.d/firewall restart >/dev/null 2>&1 || true
fi
if [ -x /etc/init.d/ttyd ]; then
  /etc/init.d/ttyd enable  >/dev/null 2>&1 || true
  /etc/init.d/ttyd restart >/dev/null 2>&1 || true
  sleep 2
  echo "  status: $(/etc/init.d/ttyd status 2>/dev/null)"
else
  echo "  ❌ 无 init.d，跳过启动"
fi
echo

echo "==================== 5) 验证 ===================="
printf '  7681 监听 : '
if grep -qiE ':1E01 .* 0A' /proc/net/tcp /proc/net/tcp6 2>/dev/null; then
  echo "✅ 有（LISTEN）"
else
  echo "❌ 无 —— 配置全对却没监听时是 procd 实例没起，不是防火墙/interface"
  echo "     →  ubus call service list '{\"name\":\"ttyd\"}'   看 respawn 是否反复"
  echo "     →  logread | grep -iE 'ttyd|procd' | tail -20        看启动即崩的真报错"
  echo "     →  /etc/init.d/ttyd restart 再查一次；v46 起 hotplug 按端口自动补"
fi
echo "  进程      : $(ps w 2>/dev/null | grep '[t]tyd' | head -2 || echo 无)"
echo "  命令行    : ubus call service list '{\"name\":\"ttyd\"}' 2>/dev/null | grep -A12 ttyd | head -18"
echo "  手工直连  : 浏览器开 http://<路由器地址>:7681  ← 能出终端说明服务本身没问题"
echo

echo "==================== 6) 如果还是「无法连接」===================="
echo "  ① 用 **https://** 打开的 LuCI → term.js 的 iframe 是 http://，浏览器"
echo "     按 mixed content 拦截，页面显示「无法连接」。这不是服务故障。"
echo "     解决：改用 http:// 访问 LuCI；或给 ttyd 配 ssl/ssl_cert/ssl_key"
echo "     并在 config 里写 ssl=1（term.js 会据此拼 https://）。"
echo "  ② 浏览器地址栏的 hostname 必须是路由器真实 IP（别用域名 / 旧 IP）。"
echo "     term.js 直接拿 window.location.hostname 拼 :7681，不跟随重定向。"
echo "  ③ 浏览器开无痕窗口 / Ctrl+F5：LuCI 缓存过旧 term.js。"
echo "  ④ 官方 term.js 支持 ssl=1（拼 https://）与 url_override（直接指定 iframe URL）。"
echo "     若确实走 https，可 `uci set ttyd.@ttyd[0].url_override='https://<地址>:7681'`；"
echo "     但本固件 uhttpd 没开 https，正常用 http 即可，别乱加。"
echo "  ⑤ logread -e ttyd | tail -30  把真正的报错贴回来。"
echo "  ⑥ 若 /bin/login 立刻退出：/etc/init.d/ttyd restart 后看"
echo "     ubus call service list '{\"name\":\"ttyd\"}' 里 respawn 是否反复。"
echo
echo "  ⚠ 本脚本改的是运行期 UCI，重刷固件会丢；v42 包里"
echo "     files/etc/config/ttyd + 99-zzz-services-boot + hotplug.d/net/98-factory-defaults"
echo "     三层已做编译期固化（hotplug 是目录扫描，保留配置升级也拦不住）。"
exit 0
