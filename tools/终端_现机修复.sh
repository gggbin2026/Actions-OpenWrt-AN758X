#!/bin/sh
# ============================================================================
# 终端_现机修复.sh —— v35 · 已刷机不用重编，SSH 整段粘贴
#   修 LuCI「系统 → 终端 / Terminal」打开提示「无法连接」
#
# 拉 openwrt/packages ttyd.init 与 openwrt/luci term.js 核对过链路：
#   · init.d: enable=0 或 command 为空 → start_instance return 1，不建实例
#   · init.d: ${interface:+-i $interface} → 只绑定某个接口的 IP
#   · term.js: iframe.src = 'http://' + window.location.hostname + ':' + port
#   两者对不上就「无法连接」；官方默认 option interface '@lan' 是常见诱因。
#
# 本脚本：诊断 → 写全 UCI → 删 interface 绑定（监听 0.0.0.0:7681）
#         → 防火墙只放行 LAN → enable + restart → 验证
# 不 reload network、不断 SSH、不改系统其它服务；幂等，可反复跑。
# ============================================================================

echo "==================== 1) 诊断（先看真因）===================="
echo "--- /etc/config/ttyd 原样 ---"
uci show ttyd 2>/dev/null || echo "  ❌ 无 /etc/config/ttyd（包没装或配置被删）"
echo "--- 包 / 服务 ---"
echo "  /usr/bin/ttyd   : $([ -x /usr/bin/ttyd ] && echo 在位 || echo ❌缺失)"
echo "  /etc/init.d/ttyd: $([ -x /etc/init.d/ttyd ] && echo 在位 || echo ❌缺失)"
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
if ! uci -q get firewall.ttyd_lan >/dev/null 2>&1; then
  uci -q set firewall.ttyd_lan=rule
  uci -q set firewall.ttyd_lan.name='Allow-ttyd-from-LAN'
  uci -q set firewall.ttyd_lan.src='lan'
  uci -q set firewall.ttyd_lan.proto='tcp'
  uci -q set firewall.ttyd_lan.dest_port='7681'
  uci -q set firewall.ttyd_lan.target='ACCEPT'
  uci -q commit firewall
  echo "  ✅ 已建 firewall.ttyd_lan"
else
  echo "  ✅ firewall.ttyd_lan 已存在，不重复建"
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
if grep -qiE ':1E01 ' /proc/net/tcp /proc/net/tcp6 2>/dev/null; then echo "✅ 有"; else echo "❌ 无（看 logread -e ttyd）"; fi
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
echo "  ④ logread -e ttyd | tail -30  把真正的报错贴回来。"
echo "  ⑤ 若 /bin/login 立刻退出：/etc/init.d/ttyd restart 后看"
echo "     ubus call service list '{\"name\":\"ttyd\"}' 里 respawn 是否反复。"
echo
echo "  ⚠ 本脚本改的是运行期 UCI，重刷固件会丢；v35 包里"
echo "     files/etc/config/ttyd + 99-zzz-services-boot 已做编译期固化。"
exit 0
