#!/bin/sh
# ============================================================================
# check-config-hygiene.sh —— 《配置优化清单.md》自动护栏（v45 / 2026-12-12）
#
# 用户要求：「以后修复优化后，也是要按这个要求，不然日志太多了」。
# 光写一份规范没人执行会退化，所以把清单里**可机检**的条款全部做成护栏：
#   sh scripts/check-config-hygiene.sh        # 输出 [OK]/[WARN] 明细 + 一行结论
#
# 设计口径（吃过 #37/#38/#50 的亏）：
#   · **永远 exit 0**（非阻断）：本地 / CI / workflow 核查段都能直接调，
#     绝不因为文档或残留问题把编译打断；
#   · 只读，不改任何文件；删除动作归 scripts/tidy-repo.sh --apply；
#   · 只查「清单里写死的规则」，不按通配符乱扫、不猜用户意图。
#
# 覆盖：编译完整性红线 / 5 份文档白名单 / 清单 txt ≤1 / 根目录无脚本副本 /
#       无旧补丁与失效出厂配置 / 无一次性脚本常驻 / 高频路径日志门控 /
#       hotplug 汇总条件输出 / cron 幂等。
# ============================================================================
set -u
cd "$(dirname "$0")/.." || exit 0

OK=0
WARN=0
ok()   { OK=$((OK + 1));   echo "  [OK]   $1"; }
warn() { WARN=$((WARN + 1)); echo "  [WARN] $1"; }

echo '======== 配置优化清单 · 自动护栏（v45）========'

# ---- 1) 编译完整性红线（清单第 2 节）------------------------------------
# 缺一个编译/发布就会直接失败或悄悄丢数据，逐个点名，不用通配符；
#   v45 新增 full-audit.sh（一次性全量排查总入口）与 99-zz-maofan（稳态参数）
MISS=0
for f in .github/workflows/build-ponwrt.yml \
         diy-part1.sh diy-part2.sh \
         configs/an7581.config configs/fiberhome_hg5585f-ct.config \
         configs/nokia_xg-040g-md-ubi.config \
         files/etc/config/ttyd files/etc/hotplug.d/net/98-factory-defaults \
         scripts/check-upstream.sh scripts/tidy-repo.sh scripts/full-audit.sh \
         scripts/check-config-hygiene.sh scripts/gen-release-notes.py \
         files/etc/uci-defaults/99-zz-maofan \
         tools/终端_现机修复.sh tools/长期稳态_现机自查.sh \
         custom/maofan/snapshot-speed.uc custom/ttyd/100-run-libuv-loop-directly-for-lws-5.1.patch \
         RELEASES.md README.md 配置清单.md 固件修复与配置总览.md 配置优化清单.md; do
  [ -e "$f" ] || { warn "编译/发布必需文件缺失: $f（从全量包补回，不要用增量包）"; MISS=$((MISS + 1)); }
done
[ "$MISS" = 0 ] && ok '编译完整性红线：21 个必需路径全部在位'

# ---- 2) 根目录文档白名单（清单第 1 节）----------------------------------
KEEP='README.md RELEASES.md 固件修复与配置总览.md 配置清单.md 配置优化清单.md'
EXTRA=0
for f in *.md; do
  [ -f "$f" ] || continue
  case " $KEEP " in
    *" $f "*) : ;;
    *) warn "根目录出现第 6 份文档: $f（内容应并入 5 份保留文档，跑 tidy-repo.sh --apply）"; EXTRA=$((EXTRA + 1)) ;;
  esac
done
[ "$EXTRA" = 0 ] && ok "根目录文档：仅 $KEEP 白名单内"
for f in $KEEP; do
  [ -f "$f" ] || warn "保留文档缺失: $f"
done

# ---- 3) 交付清单 txt 只留最新 1 个 --------------------------------------
# ★ v49：两种清单命名都算（旧 7581-NN / 新 PonWrt_..._vNN）
CNT=$(ls -1 7581-*-清单.txt PonWrt_*_清单.txt 2>/dev/null | sort -u | wc -l)
if [ "$CNT" -le 1 ]; then
  ok "交付清单 txt：$CNT 个（≤1，符合）"
else
  warn "交付清单 txt 有 $CNT 个（应只留最新 1 个，跑 tidy-repo.sh --apply）"
fi

# ---- 4) 根目录不许放 tools/ 脚本副本 / 一次性脚本 ----------------------
DUP=0
for f in *.sh; do
  [ -f "$f" ] || continue
  case "$f" in
    diy-part1.sh|diy-part2.sh) : ;;   # 编译核心，本来就该在根目录
    仓库整理合并.sh) : ;;             # 由下面专门一条负责，避免重复告警
    *) warn "根目录散脚本: $f（现机脚本只放 tools/；一次性脚本应自删）"; DUP=$((DUP + 1)) ;;
  esac
done
[ "$DUP" = 0 ] && ok '根目录脚本：仅 diy-part1.sh / diy-part2.sh 两个编译核心'
[ ! -e 仓库整理合并.sh ] && ok '一次性整理入口未常驻（已执行自删或未随包上传）' \
  || warn '仓库整理合并.sh 仍在（应执行后自删，或由 tidy-repo.sh --apply 清掉）'

# ---- 5) 旧补丁 / 失效出厂配置残留 ---------------------------------------
if [ -d custom/vantage ]; then
  warn 'custom/vantage/ 旧补丁仍在（diy 已不引用，会触发编译期 ::warning::）'
else
  ok 'custom/vantage/ 旧补丁已清除'
fi
if [ -f files/etc/config/igmpproxy ]; then
  warn 'files/etc/config/igmpproxy 残留仍在（会被 cp -a 编进 rootfs + 触发 ::warning::）'
else
  ok 'igmpproxy 失效出厂配置已清除'
fi

# ★ v48：workflow 核查段 cwd 与仓库相对路径匹配（防止每轮刷假 warning）
W=$(cat .github/workflows/build-ponwrt.yml 2>/dev/null || :)
case "$W" in
  *'cd "$GITHUB_WORKSPACE" || exit 1'*'cd "$BUILD_ROOT/openwrt" || exit 1'*)
    ok 'workflow 核查段已切仓库根并恢复源码根（仓库相对路径能命中）' ;;
  *) warn 'workflow 核查段 cwd 错配：v21~v40 核查用仓库相对路径却跑在源码根，每轮刷假 warning' ;;
esac

# ★ v50：运行记录清理必须「每次编译都执行」（参考 OPNWRT5.4 的 r29.65a）
W=$(cat .github/workflows/build-ponwrt.yml 2>/dev/null || :)
case "$W" in
  *'run-cleanup:'*'KEEP_WORKFLOW_RUNS'*)
    if printf '%s\n' "$W" | grep -qE '^[[:space:]]+uses:[[:space:]]+Mattraks/delete-workflow-runs'; then
      warn '旧条件式 run 清理残段仍在（retain_days 与只留 5 条口径打架）'
    else
      ok '每次编译都执行 run-cleanup（独立 job，无 needs/if），旧条件式残段已清'
    fi ;;
  *) warn '缺每次执行的 run-cleanup：Actions 运行列表会越堆越多' ;;
esac


# ★ v51 已验证不可动基准（内容级机检，防改错/防误删）
#   只查文件存在不够：补丁内容被改坏、注入段被删、job 结构被改都会让
#   「终端修好了 / 每次只留 5 条」悄悄回退，而路径检查仍全绿。
PATCH=custom/ttyd/100-run-libuv-loop-directly-for-lws-5.1.patch
DIY=diy-part1.sh
W=$(cat .github/workflows/build-ponwrt.yml 2>/dev/null || :)
[ -f "$PATCH" ] && grep -qF 'uv_run(server->loop, UV_RUN_DEFAULT)' "$PATCH" \
  && ok '终端基准：ttyd 兼容补丁内容含 uv_run(server->loop, UV_RUN_DEFAULT)' \
  || warn '终端基准：ttyd 兼容补丁内容被改错/删除（网页终端会回到连接被拒）'
[ -f "$DIY" ] && grep -qF 'TTYD_PATCH="$CUSTOM_DIR/ttyd/' "$DIY" \
  && ok '终端基准：diy-part1.sh 的注入段在位（immortalwrt feed 吃不到上游修复）' \
  || warn '终端基准：diy-part1.sh 注入段被删（补丁不会打进源码）'
if printf '%s\n' "$W" | grep -qE '^  KEEP_WORKFLOW_RUNS: .5.' \
   && printf '%s\n' "$W" | grep -qE '^  KEEP_FW_RELEASES: .5.' \
   && printf '%s\n' "$W" | grep -qE '^[[:space:]]+- name: 只保留最近 5 次固件发布'; then
  ok '每次删除基准：run 留 5 / Release 留 5 的开关与发布清理 step 全在'
else
  warn '每次删除基准：KEEP 开关或「只保留最近 5 次固件发布」step 被改错/删除'
fi
case "$W" in
  *'actions: write'*) ok '每次删除基准：permissions actions:write 在位（DELETE 旧 run 需要）' ;;
  *) warn '每次删除基准：缺 actions:write，删旧 run 会无权限' ;;
esac


# ★ v52 组播稳态基准（内容级机检）
#   "Multicast: No data received for 1 seconds" 是上游硬编码 1 秒超时的症状，
#   仓库侧能做的是把官方续订旋钮与 br-iptv 上游端口 mrouter 做实，
#   并靠 IPTV_只读核查.sh 第 7 节一次定位，而不是加日志/关防火墙掩盖。
CFG=files/etc/config/rtp2httpd
BR=files/etc/hotplug.d/net/99-bridge-multicast
HP=files/etc/hotplug.d/net/98-factory-defaults
[ -f "$CFG" ] && grep -qF "option mcast_rejoin_interval '60'" "$CFG" \
  && ok '组播基准：官方续订旋钮 mcast_rejoin_interval=60 已在出厂配置' \
  || warn '组播基准：缺 mcast_rejoin_interval=60（snooping 成员老化会两分钟断流）'
[ -f "$BR" ] && grep -qF 'br-iptv:*.*' "$BR" \
  && ok '组播基准：br-iptv 上游 VLAN 端口固定 mrouter=2（组播能进桥）' \
  || warn '组播基准：br-iptv 上游端口未固定 mrouter=2（上游组播会被 snooping 丢弃）'
[ -f "$HP" ] && grep -qF 'mcast_rejoin_interval' "$HP" \
  && ok '组播基准：hotplug 在键缺失时补 60，且不覆盖用户自定义' \
  || warn '组播基准：hotplug 缺续订键补齐（保留配置升级后会退回 0）'
[ -f tools/IPTV_只读核查.sh ] && grep -qF '7) 组播无数据' tools/IPTV_只读核查.sh \
  && ok '组播基准：只读核查第 7 节六层判读在位（不新增日志/文件）' \
  || warn '组播基准：缺第 7 节分层判读'


# ★ v53 EPG 链基准（内容级机检）
#   "EPG fetch failed (exit code 22)" 来自 M3U 头 x-tvg-url 的占位示例域名，
#   与组播无数据是两条独立链。仓库侧只做判读与治理口径，不改上游 C 源码。
[ -f tools/IPTV_只读核查.sh ] && grep -qF '8) EPG 链' tools/IPTV_只读核查.sh \
  && ok 'EPG 基准：只读核查第 8 节独立判读在位（M3U 头 / 占位域名 / 现机修法）' \
  || warn 'EPG 基准：缺第 8 节判读（两类 ERROR 会被混为一谈反复试）'
if grep -rqF 'example.com/epg' files/ custom/ 2>/dev/null; then
  warn 'EPG 基准：files/ 或 custom/ 里写死了占位 EPG 地址（会编进固件）'
else
  ok 'EPG 基准：编译进固件的文件里没有写死占位 EPG 地址'
fi

# ★ v54 现机兜底固化基准（内容级机检，防「刷完还得贴一堆命令」）
H98=files/etc/hotplug.d/net/98-factory-defaults
[ -f "$H98" ] && grep -qF 'db_fix "$DB.DirectInterface"' "$H98" \
  && grep -qF 'firewall.wan_ssh' "$H98" \
  && ok '内网 22 基准：hotplug 复核 DirectInterface=lan 且清除 wan_ssh（改错/删了自愈）' \
  || warn '内网 22 基准：hotplug 缺 dropbear 只内网复核段（误改后会退回外网/失联）'
[ -f "$H98" ] && grep -qF '/sys/class/net/br-iptv/brif/*' "$H98" \
  && ok '组播基准：hotplug 98 顺序无关复核 br-iptv 上游端口 mrouter=2' \
  || warn '组播基准：hotplug 98 缺端口级 mrouter 复核（99 脚本被改坏时无兜底）'
if grep -rqF 'wan_ssh' files/etc/config/ files/etc/uci-defaults/ 2>/dev/null; then
  warn '内网 22 基准：出厂配置里写死了外网 SSH 放行（违背只内网口径）'
else
  ok '内网 22 基准：出厂配置无外网 SSH 放行规则'
fi
grep -qF '每轮交付《修复清单》' 配置优化清单.md 2>/dev/null \
  && ok '交付基准：每轮给用户一份《修复清单》已写入配置优化清单' \
  || warn '交付基准：缺「每轮交付《修复清单》」规则（用户要按清单修复）'

# ---- 6) 高频路径日志门控（清单第 3 节）---------------------------------
# 只查「会被反复触发」的路径：hotplug 目录扫描 + hotplug/cron 调用的库。
# uci-defaults 只跑一次、init.d 只在 start/stop 写，不属高频，不误报。
GATE_MISS=0
for f in files/etc/hotplug.d/net/*.sh files/etc/hotplug.d/net/9* \
         files/usr/sbin/ipv6-off-apply files/usr/sbin/iptv-vlan-apply \
         files/usr/sbin/miaplus-apply; do
  [ -f "$f" ] || continue
  s=$(cat "$f" 2>/dev/null || :)
  case "$s" in
    *logger*) : ;;
    *) continue ;;
  esac
  # 门控证据：QUIET / DEBUG / f_log 计数 / cmp -s 幂等，至少要有一种
  case "$s" in
    *QUIET*|*DEBUG*|*f_log\(\)*|*'cmp -s'*) : ;;
    *) warn "高频路径 $f 含 logger 但无任何 QUIET/DEBUG/f_log/cmp -s 门控（常态会刷 logd）"; GATE_MISS=$((GATE_MISS + 1)) ;;
  esac
done
[ "$GATE_MISS" = 0 ] && ok '高频路径日志：全部有 QUIET/DEBUG/f_log/cmp -s 门控'

# 具体门控要件（缺一即视为退化）
H=files/etc/hotplug.d/net/98-factory-defaults
if [ -f "$H" ]; then
  grep -qF 'f_log() {' "$H" && grep -qF 'FACTORY_DEFAULTS_QUIET' "$H" \
    && grep -qF 'if [ "$CHANGES" -gt 0 ]' "$H" \
    && ok 'hotplug 98：f_log 计数 + QUIET 开关 + 汇总条件输出在位' \
    || warn 'hotplug 98 日志收敛要件缺失（f_log / QUIET / CHANGES 汇总）'
  # 防止「每次事件无条件 logger」回潮：裸 logger 行最多 2 处（f_log 内 + 汇总内）
  BARE=$(grep -c '^[[:space:]]*logger -t factory-defaults' "$H" 2>/dev/null || echo 0)
  [ "$BARE" -le 2 ] && ok "hotplug 98 裸 logger 行 $BARE 处（≤2，无每次事件无条件长日志）" \
    || warn "hotplug 98 裸 logger 行 $BARE 处（>2，疑似又出现每次事件无条件日志）"
fi
for pair in 'files/usr/sbin/ipv6-off-apply:IPV6_OFF_QUIET' \
            'files/usr/sbin/iptv-vlan-apply:IPTV_VLAN_QUIET'; do
  f=${pair%%:*}; k=${pair##*:}
  grep -qF "$k" "$f" 2>/dev/null && ok "$(basename "$f")：$k 门控在位" \
    || warn "$(basename "$f") 缺 $k 门控"
done
grep -qF 'cmp -s' files/usr/sbin/miaplus-apply 2>/dev/null \
  && ok '每分钟 cron 任务 miaplus-apply：cmp -s 内容幂等在位' \
  || warn 'miaplus-apply 缺 cmp -s 幂等（会 1440 次/天 fork nft + 刷日志）'
grep -qF 'MCAST_DEBUG' files/etc/hotplug.d/net/99-bridge-multicast 2>/dev/null \
  && ok '桥级逐项日志：MCAST_DEBUG=1 门控在位' \
  || warn '99-bridge-multicast 缺 MCAST_DEBUG 门控'

# ---- 7) v45：日志合并 / 一次性排查 / 八条硬验收 ---------------------
[ -x scripts/full-audit.sh ] && ok '一次性全量排查入口 full-audit.sh 在位' \
  || warn '缺 full-audit.sh（修复前必须先一次性跑完排查矩阵）'
for pair in '固件修复与配置总览.md:81920' 'README.md:46080'; do
  f=${pair%%:*}; lim=${pair##*:}
  if [ -f "$f" ]; then
    sz=$(wc -c < "$f")
    [ "$sz" -le "$lim" ] && ok "$f $(($sz/1024)) KB ≤ $(($lim/1024)) KB（修复史已合并，不堆日志）" \
      || warn "$f 膨胀到 $(($sz/1024)) KB：又按轮次堆修复日志了，按配置优化清单第 5 节合并"
  fi
done
if [ -f 固件修复与配置总览.md ]; then
  n=$(grep -c '^## 附：' 固件修复与配置总览.md 2>/dev/null || echo 0)
  [ "$n" -le 1 ] && ok "修复史附录 $n 个（已合并为一张摘要表）" \
    || warn "修复史附录 $n 个：禁止每轮新增 ## 附： 章节"
fi
ORPH=0
for f in configs/fiberhome_hg5382a.config configs/gemtek_xg2010g.config \
         configs/nokia_xg-040g-mf-ubi.config configs/nokia_xg-040g-mf.config \
         configs/nokia_xg-040g-tf-ubi.config configs/unionman_ung00a.config \
         configs/znxt_zn504xg-d.config; do
  [ -f "$f" ] && ORPH=$((ORPH + 1))
done
[ "$ORPH" = 0 ] && ok '7 个不参与构建且 0 引用的上游遗留 config 已清除' \
  || warn "$ORPH 个无用遗留 config 仍在（tidy-repo.sh --apply 可清）"

# 八条硬验收里的关键可机检点（详细矩阵见 full-audit.sh 第 5 节）
M=files/etc/uci-defaults/99-zz-maofan
if [ -f "$M" ]; then
  grep -qF "u_set maofan.main.interval         '10'" "$M" \
    && grep -qF "u_set maofan.main.history_minutes  '5'" "$M" \
    && ok '稳态：采集器低占用参数（CPU/内存不暴增）' \
    || warn '稳态：采集器参数退化（interval/history_minutes）'
fi
grep -qF 'stp_state' files/etc/hotplug.d/net/99-bridge-multicast 2>/dev/null \
  && grep -qF 'multicast_querier' files/usr/sbin/iptv-vlan-apply 2>/dev/null \
  && ok '稳态：有线长期（STP=0 / Querier / br-iptv）要件在位' \
  || warn '稳态：有线长期要件缺失'
grep -qF 'multicast_to_unicast' files/etc/hotplug.d/net/99-bridge-multicast 2>/dev/null \
  && [ -f files/etc/uci-defaults/99-zz-wifisync ] \
  && ok '稳态：无线长期（双频同步 / WiFi 组播转单播）要件在位' \
  || warn '稳态：无线长期要件缺失'

# ---- 结论 ---------------------------------------------------------------
echo '  ------------------------------------------------'
if [ "$WARN" = 0 ]; then
  echo "  结论: 符合配置优化清单（$OK 项检查全过，0 项待整改）"
else
  echo "  结论: $WARN 项待整改（$OK 项通过）；按 配置优化清单.md 第 6 节处理"
  echo '        文件层 → sh scripts/tidy-repo.sh --apply（删除随 git add -A 提交）'
  echo '        编译必需文件缺失 → 从全量包补回，不要用增量包'
fi
echo '  （护栏只读、永远 exit 0，不阻断编译）'

P1=$(grep -c '^CONFIG_PACKAGE_luci-app-passwall=y' configs/*.config 2>/dev/null | awk -F: '{t+=$2} END{print t}')
P2=$(grep -c '^CONFIG_PACKAGE_luci-app-passwall2=y' configs/*.config 2>/dev/null | awk -F: '{t+=$2} END{print t}')
[ "${P2:-0}" -ge 2 ] && ok "v55：passwall2 已在 ${P2} 份机型 config 固化（passwall1 计数=${P1:-0}）" \
  || warn "v55：passwall2 固化份数=${P2:-0}（应为 2）"

exit 0
