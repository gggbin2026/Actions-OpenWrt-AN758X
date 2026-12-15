#!/bin/sh
# ============================================================================
# IPTV_只读核查.sh —— 只查不改，回答三个问题（v34 / 2026-12-05）
#   ① rtp2httpd 为什么起不来？是 5140 / 4022 被占或被防火墙禁了吗？
#   ② IGMP Snooping 开了，multicast_querier 到底开没开？
#   ③ 组播上游有没有被 igmpproxy / 硬件卸载搅乱？
#   ⑦ v52：No data received for 1 seconds 的六层判读（接口/加组/桥/防火墙/PPE/M3U）
#   ⑧ v53：EPG fetch failed (exit 22) 的独立判读（M3U 头 x-tvg-url / 占位域名）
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
echo "==================== 7) 组播无数据：No data received for 1 seconds ===================="
echo "  先定性：这条 ERROR 是**症状，不是根因，也不是仓库 bug**。"
echo "    rtp2httpd 3.17.2 的 src/stream.h:15 把 MCAST_TIMEOUT_SEC 硬编码为 1，"
echo "    src/multicast.c:1074 每秒 tick 检查 last_data_time，1 秒没数据就"
echo "    LOG_ERROR + source->failed=1 关掉该组的所有订阅者；客户端接着重连，"
echo "    于是每秒一条刷屏。上游 AI 诊断文档明确：单纯延长超时/续订不能修复"
echo "    完全收不到包。所以不要靠改 verbosity 或加防火墙规则'消日志'。"
echo
echo "  --- (a) 官方续订旋钮（只对 MDB 老化类断流有效）---"
echo "    mcast_rejoin_interval = $(uci -q get rtp2httpd.@rtp2httpd[0].mcast_rejoin_interval 2>/dev/null || echo '❌ 未设（默认 0 禁用）→ v52 出厂应为 60')"
echo "    → init.d 会拼 --mcast-rejoin-interval；官方推荐 30-120s（<260s 交换机超时）。"
echo
echo "  --- (b) 上游接口 / 加组证据（最关键的两项）---"
UPI="$(uci -q get rtp2httpd.@rtp2httpd[0].upstream_interface 2>/dev/null || echo '(未设)')"
echo "    upstream_interface = $UPI"
[ -d "/sys/class/net/$UPI" ] && echo "      接口存在 operstate=$(cat /sys/class/net/$UPI/operstate 2>/dev/null)" \
  || echo "      ❌ 接口不存在 → if_nametoindex 会失败，日志会有 'interface does not exist'"
echo "    /proc/net/igmp（内核实际加的组；有频道在播时应出现 224./239. 开头的组）:"
if [ -r /proc/net/igmp ]; then sed 's/^/      /' /proc/net/igmp; else echo "      不可读"; fi
echo "    → 有组但无数据：流没进桥/被 snooping 或 PPE 吃掉，看 (c)(d)(e)。"
echo "    → 连组都没有：客户端请求的 URL/频道地址不对，或 ifname 解析失败。"
echo
echo "  --- (c) 桥 snooping / 上游端口 mrouter（v52 修复点）---"
for b in /sys/class/net/br-iptv/bridge /sys/class/net/br-lan/bridge; do
  [ -d "$b" ] || continue
  br="$(basename "$(dirname "$b")")"
  echo "    桥 $br: snooping=$(cat "$b/multicast_snooping" 2>/dev/null) querier=$(cat "$b/multicast_querier" 2>/dev/null) 自身mrouter=$(cat "$b/multicast_router" 2>/dev/null) stp=$(cat "$b/stp_state" 2>/dev/null)"
  for q in /sys/class/net/$br/brif/*; do
    [ -d "$q" ] || continue
    echo "      端口 $(basename "$q"): mrouter=$(cat "$q/multicast_router" 2>/dev/null) fast_leave=$(cat "$q/multicast_fast_leave" 2>/dev/null) carrier=$(cat "$q/../$(basename "$q")/carrier" 2>/dev/null || echo '?')"
  done
done
echo "    → br-iptv 的 pon0.* 端口 mrouter 必须是 2（永远接收全部组播）。"
echo "      若是 1（自动检测）而上游不发 Query，从 OLT 进来的组播会被 snooping 丢弃，"
echo "      这正是「加组成功但一个包都收不到」的常见原因；v52 起 hotplug 固定写 2。"
echo
echo "  --- (d) 防火墙 input 是否真的生效 ---"
if command -v nft >/dev/null 2>&1; then
  nft list table inet multicast_allow 2>/dev/null | sed 's/^/      /' || echo "      ❌ 表不存在（99-zz-igmp-snooping 的 nft -c 校验没过 / include 没注册）"
else
  echo "      无 nft 命令"
fi
echo "    uci show firewall.mcast_allow_udp_fwd:"
uci show firewall.mcast_allow_udp_fwd 2>/dev/null | sed 's/^/      /' || echo "      (无)"
echo
echo "  --- (e) 硬件卸载 / PPE（对比项，别直接持久化关掉）---"
echo "    flow_offloading=$(uci -q get firewall.@defaults[0].flow_offloading 2>/dev/null || echo '(未设)') / hw=$(uci -q get firewall.@defaults[0].flow_offloading_hw 2>/dev/null || echo '(未设)')"
echo "    临时对比（会持久 commit，测完改回 1）："
echo "      uci set firewall.@defaults[0].flow_offloading=0; uci set firewall.@defaults[0].flow_offloading_hw=0"
echo "      uci commit firewall; /etc/init.d/firewall restart; /etc/init.d/rtp2httpd restart"
echo "    → 关了就能出流 = PPE/flowtable 把组播绕过 CPU；回来告诉我，再做定向豁免，"
echo "      不要为了组播把整机硬件卸载永久关掉（会拖慢上网）。"
echo
echo "  --- (f) M3U 频道地址是不是组播 ---"
M3U="$(uci -q get rtp2httpd.@rtp2httpd[0].external_m3u 2>/dev/null || echo '(无)')"
echo "    external_m3u = $M3U"
case "$M3U" in
  file://*) L="${M3U#file://}"; [ -r "$L" ] && grep -E 'udp://|rtp://|239\.|224\.' "$L" 2>/dev/null | head -6 | sed 's/^/      /' || echo "      文件不可读或没匹配到组播频道" ;;
  http://*|https://*) wget -qO- "$M3U" 2>/dev/null | grep -E 'udp://|rtp://|239\.|224\.' | head -6 | sed 's/^/      /' || echo "      本机也取不到（.254 是内网地址，正常应从路由器取）" ;;
  *) echo "      未配置外部 M3U（可用 /udp/239.x.x.x:port 直接测一条）" ;;
esac
echo "    → 拿一条组播地址直接测：http://<LAN_IP>:4022/udp/239.x.x.x:port"
echo "      仍是 1 秒超时，就按 (b)(c)(d)(e) 顺序定位；OLT 侧没透传 2208/3801"
echo "      属外部条件，仓库改不了，需确认光猫/OLT 的 VLAN 与组播 VLAN 配置。"
echo

echo "==================== 8) EPG 链（与第 7 节组播是两条独立链）===================="
echo "  定性：EPG 抓取失败与组播无数据、端口、防火墙、仓库文件全都无关。"
echo "    rtp2httpd 3.17.2 的 src/m3u.c:1172-1180 解析 #EXTM3U 头里的"
echo "    x-tvg-url= / url-tvg= 属性 → epg_set_url() → epg_fetch_async()；"
echo "    **程序没有 epg-url 命令行/配置选项**（init.d 与 configuration.c 均无），"
echo "    所以 EPG 地址 100% 来自 M3U 播放列表头部，改 UCI 关不掉这个功能。"
echo "    src/http_fetch.c:159 用 curl -L -f -s -S -k ...，-f(--fail) 遇到"
echo "    HTTP>=400 返回 22 → 'Async HTTP fetch failed (exit code 22)'。"
echo "    src/epg.c:13-17 退避 {2,4,8,16,32,64,128,256}s，最多 8 次，之后"
echo "    'max retries (8) exceeded, will wait for next update interval'；"
echo "    worker.c:602 按 external_m3u_update_interval（默认 7200=2h）再来一轮。"
echo "    ⇒ 一个无效的示例 EPG 地址，每天会稳定制造几十条 ERROR，纯粹刷屏。"
echo
echo "  --- (a) M3U 来源 ---"
M3U="$(uci -q get rtp2httpd.@rtp2httpd[0].external_m3u 2>/dev/null || echo '(无)')"
echo "    external_m3u = $M3U"
echo "    external_m3u_update_interval = $(uci -q get rtp2httpd.@rtp2httpd[0].external_m3u_update_interval 2>/dev/null || echo '(未设→7200 秒=2h)')"
echo
echo "  --- (b) M3U 头里的 EPG 地址（只读取一次，超时 3 秒）---"
TVG=''
case "$M3U" in
  file://*) L="${M3U#file://}"; [ -r "$L" ] && TVG="$(head -5 "$L" 2>/dev/null | grep -ioE '(x-tvg-url|url-tvg)=[^ >]*' | head -1)" ;;
  http://*|https://*) TVG="$(wget -q -T 3 -O - "$M3U" 2>/dev/null | head -5 | grep -ioE '(x-tvg-url|url-tvg)=[^ >]*' | head -1)" ;;
  *) echo "    (未配置外部 M3U → 不会有 EPG 抓取；若仍刷 EPG ERROR，看 inline [services] 段)" ;;
esac
if [ -n "$TVG" ]; then
  echo "    头属性: $TVG"
  case "$TVG" in
    *example.com*|*example.org*|*example.net*|*'x-tvg-url=""'*)
      echo "    ❌ 命中 IANA 保留示例域名/空占位（example.com 永远返回 404）。"
      echo "       这就是 exit code 22 的原因；user_doc 解析服务请求失败也是同一原因。"
      echo "       该地址不是仓库写死，是 M3U 模板/数据源里带的占位属性。" ;;
    *) echo "    ℹ 非示例域名；若仍 exit 22，用 wget 从路由器本机测该地址可达性" ;;
  esac
else
  echo "    (没取到头属性：本机取不到 M3U，或头里本来就没有 x-tvg-url)"
  echo "    本机自测：wget -q -T 3 -O - '$M3U' | head -5"
fi
echo
echo "  --- (c) 一次性修法（数据源，不用重编、不用打补丁改上游 C 源码）---"
echo "    ① 把 M3U 里的无效 x-tvg-url 属性删掉，或换成真实可达的 EPG 地址；"
echo "    ② 顺带把 M3U 存成本地文件，external_m3u 改 file://，避免"
echo "       'http://172.100.10.254/tjcnc.m3u' 这种内网地址在刷机后失效。"
echo "    可直接执行（占位地址才剥，其他 EPG 原样保留）："
cat <<'EOS'
      DST=/www/tjcnc.m3u
      wget -q -T 5 -O "$DST" http://172.100.10.254/tjcnc.m3u
      sed -i 's/[[:space:]]*x-tvg-url="[^"]*example\.com[^"]*"//I; s/[[:space:]]*url-tvg="[^"]*example\.com[^"]*"//I' "$DST"
      uci set rtp2httpd.@rtp2httpd[0].external_m3u="file://$DST"
      uci commit rtp2httpd; /etc/init.d/rtp2httpd restart
      logread -e 'EPG fetch' | tail -5       # 应不再新增
EOS
echo "    ⚠ 不要为了消 EPG ERROR 去改 verbosity、关整机 flow_offloading、"
echo "      或另写日志清理脚本；也不要给上游 C 源码打补丁忽略 EPG URL ——"
echo "      根因在数据源，且上游版本每次编译都自动同步最新，补丁会漂移失效。"
echo

echo "==================== 核查结束（全程只读，未改任何配置）===================="
exit 0
