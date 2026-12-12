#!/bin/sh
# FCC_现机修复.sh —— 不重编固件，现机把 FCC 快速换台的 UDP 端口池补回来
# 适用：已刷 v21（或更早）固件、不想重新编译。两台机型通用。
# 幂等、不阻断；只动 rtp2httpd 一个 UCI 段。
echo "===== FCC 快速换台现机修复 ====="

# 1) HTTP 监听：仍然只留 4022（用户「只要 4022」的口径不变）
uci -q delete rtp2httpd.@rtp2httpd[0].listen 2>/dev/null
uci -q add_list rtp2httpd.@rtp2httpd[0].listen='4022'
# option port 是遗留 HTTP 监听，删；FCC UDP 池不是监听，不动
uci -q delete rtp2httpd.@rtp2httpd[0].port 2>/dev/null

# 2) FCC 客户端 socket 的本地 UDP 端口池
#    留空 = 随机端口（上游默认，FCC 也能用）；固定后便于防火墙放行、
#    也兼容「rtp2httpd 在 NAT 后 + 电信/中兴/烽火协议」的端口转发场景。
FCCR="$(uci -q get rtp2httpd.@rtp2httpd[0].fcc_listen_port_range 2>/dev/null)"
if [ -z "$FCCR" ]; then
  uci -q set rtp2httpd.@rtp2httpd[0].fcc_listen_port_range='40000-40100'
  echo "  ✅ 已补 FCC UDP 端口池 40000-40100"
elif echo "$FCCR" | grep -qE '^[0-9]+-[0-9]+$'; then
  echo "  ℹ 已有合法 FCC 端口池 $FCCR，原样保留（不覆盖你的自定义）"
else
  uci -q set rtp2httpd.@rtp2httpd[0].fcc_listen_port_range='40000-40100'
  echo "  ✅ '$FCCR' 格式非法 → 规范化为 40000-40100"
fi

uci -q set rtp2httpd.@rtp2httpd[0].disabled='0'
uci -q commit rtp2httpd
/etc/init.d/rtp2httpd enable  2>/dev/null
/etc/init.d/rtp2httpd restart 2>/dev/null

echo "----- 核对 -----"
echo "  HTTP 监听     : $(uci -q get rtp2httpd.@rtp2httpd[0].listen)   ← 必须只有 4022"
echo "  FCC UDP 端口池: $(uci -q get rtp2httpd.@rtp2httpd[0].fcc_listen_port_range)"
echo "  option port   : $(uci -q get rtp2httpd.@rtp2httpd[0].port 2>/dev/null || echo '已删 ✅')"
echo
echo "⚠ 光有端口池还不够，FCC 换台要生效还需要（详见 固件修复与配置总览.md）："
echo "   ① 播放地址带 ?fcc=<运营商FCC服务器IP>:<端口>，或 M3U 里写 ?fcc="
echo "   ② LuCI「服务 → rtp2httpd」填 upstream_interface（IPTV 上行接口）"
echo "   ③ IGMP Snooping + 组播防火墙放行正常；igmpproxy 应已移除（v33）"
echo "   ④ 日志出现 'FCC: Unicast stream started successfully' 才算成功"
echo "   ⑤ 仅当本机在 NAT 后且用电信/中兴/烽火协议：上级路由器转发 40000-40100/udp"
