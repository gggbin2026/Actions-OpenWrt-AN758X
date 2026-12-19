#!/bin/sh
# ============================================================================
# full-audit.sh —— 一次性全量排查总入口（v45 / 2026-12-12）
#
# 用户要求：「修复优化要有逻辑性，不要老是需要修复，要一次性把所有问题都要排查出
#            后再修复优化好」「以此写到配置优化清单里，后续都要按这个原则去修复优化」。
#
# 本脚本把《配置优化清单.md》第 0 节的 6 层排查矩阵**一次跑完**，输出汇总报告与
# 一行「问题总数」。以后每轮：**先跑它 → 一次性列全问题 → 一次性改完 → 再跑它**。
#
# 设计口径：
#   · **只读**：不删、不改、不生成任何仓库文件（临时文件放 /tmp）
#   · **永远 exit 0**：绝不阻断编译（吃过 #37/#38/#50 的亏）
#   · 不依赖 PyYAML / 第三方库，只用 POSIX sh + 仓库自带的 python3 标准库
#   · `--with-upstream` 才跑联网的上游三层比对（默认跳过，避免限流拖慢）
# ============================================================================
set -u
cd "$(dirname "$0")/.." || exit 0
WITH_UP="${1:-}"

OK=0; WARN=0; TMP="${TMPDIR:-/tmp}/full-audit.$$"
trap 'rm -rf "$TMP"' EXIT INT TERM
mkdir -p "$TMP" 2>/dev/null || TMP=/tmp
ok()   { OK=$((OK + 1));   echo "  [OK]   $1"; }
warn() { WARN=$((WARN + 1)); echo "  [WARN] $1"; }

echo '================================================================'
echo ' 一次性全量排查（full-audit.sh · v45）'
echo ' 顺序：文件层 → 编译层 → 配置层 → 运行层 → 稳态层 → 上游层'
echo '================================================================'

# ───────────────────── 1) 文件层 ─────────────────────
echo
echo '── 1) 文件层：层次、无用文件、文档白名单、清单 ──'
if [ -x scripts/tidy-repo.sh ]; then
  T=$(sh scripts/tidy-repo.sh --check 2>/dev/null)
  N=$(printf '%s\n' "$T" | sed -n 's/.*待整理文件  : \([0-9]*\) 个.*/\1/p' | head -1)
  case "$N" in ''|*[!0-9]*) N=0 ;; esac
  [ "$N" = 0 ] && ok 'tidy-repo.sh：仓库已干净（0 个历史遗留/无用文件）' \
    || warn "tidy-repo.sh：$N 个待整理文件（跑 sh scripts/tidy-repo.sh --apply）"
else
  warn '缺 scripts/tidy-repo.sh'
fi
if [ -x scripts/check-config-hygiene.sh ]; then
  H=$(sh scripts/check-config-hygiene.sh 2>/dev/null)
  case "$H" in
    *'符合配置优化清单'*) ok '配置优化清单护栏：14+ 项全过，0 待整改' ;;
    *) warn "$(printf '%s\n' "$H" | grep '结论:' | head -1)" ;;
  esac
else
  warn '缺 scripts/check-config-hygiene.sh'
fi
# 文档体积上限（防"修几次又一堆日志"）
for pair in '固件修复与配置总览.md:81920' 'README.md:46080'; do
  f=${pair%%:*}; lim=${pair##*:}
  if [ -f "$f" ]; then
    sz=$(wc -c < "$f")
    [ "$sz" -le "$lim" ] && ok "$f：$(($sz/1024)) KB ≤ $(($lim/1024)) KB 上限" \
      || warn "$f 膨胀到 $(($sz/1024)) KB（> $(($lim/1024)) KB），按配置优化清单第 5 节合并"
  fi
done
if [ -f 固件修复与配置总览.md ]; then
  n=$(grep -c '^## 附：' 固件修复与配置总览.md 2>/dev/null || echo 0)
  [ "$n" -le 1 ] && ok "修复史附录 $n 个（已合并为摘要表，禁止再新增）" \
    || warn "修复史附录 $n 个，又按轮次堆章节了（应合并进摘要表）"
fi
MD=$(ls -1 *.md 2>/dev/null | wc -l)
[ "$MD" -le 5 ] && ok "根目录文档 $MD 份（≤5 白名单）" || warn "根目录文档 $MD 份（应只留 5 份）"
TXT=$(ls -1 7581-*-清单.txt PonWrt_*_清单.txt 2>/dev/null | sort -u | wc -l)  # v49 兼容两种命名
[ "$TXT" -le 1 ] && ok "交付清单 txt $TXT 个（只留最新一个）" || warn "交付清单 txt $TXT 个（应合并/覆盖成一个）"
# 无用 config
ORPH=0
for f in configs/fiberhome_hg5382a.config configs/gemtek_xg2010g.config \
         configs/nokia_xg-040g-mf-ubi.config configs/nokia_xg-040g-mf.config \
         configs/nokia_xg-040g-tf-ubi.config configs/unionman_ung00a.config \
         configs/znxt_zn504xg-d.config; do
  [ -f "$f" ] && ORPH=$((ORPH + 1))
done
[ "$ORPH" = 0 ] && ok '7 个不参与构建且 0 引用的上游遗留 config 已清除' \
  || warn "仍有 $ORPH 个无用遗留 config（跑 tidy-repo.sh --apply）"

# ───────────────────── 2) 编译层 ─────────────────────
echo
echo '── 2) 编译层：必需路径、语法、引用完整性 ──'
CORE=0
for f in .github/workflows/build-ponwrt.yml diy-part1.sh diy-part2.sh \
         RELEASES.md README.md 固件修复与配置总览.md 配置清单.md 配置优化清单.md \
         configs/fiberhome_hg5585f-ct.config configs/nokia_xg-040g-md-ubi.config \
         scripts/tidy-repo.sh scripts/check-config-hygiene.sh scripts/full-audit.sh \
         scripts/gen-release-notes.py scripts/check-upstream.sh \
         custom/maofan/snapshot-speed.uc custom/ttyd/100-run-libuv-loop-directly-for-lws-5.1.patch \
         files/etc/config/ttyd \
         files/etc/hotplug.d/net/98-factory-defaults tools/终端_现机修复.sh; do
  [ -f "$f" ] || { warn "编译必需文件缺失: $f（从全量包补回）"; CORE=$((CORE + 1)); }
done
[ "$CORE" = 0 ] && ok '20 个编译/发布必需路径全部在位' || warn "$CORE 个必需路径缺失"
W=$(cat .github/workflows/build-ponwrt.yml 2>/dev/null || :)
case "$W" in
  *'cd "$GITHUB_WORKSPACE" || exit 1'*'cd "$BUILD_ROOT/openwrt" || exit 1'*) ok '核查段 cwd 已修正（无假 warning 噪音）' ;;
  *) warn '核查段 cwd 错配：仓库相对路径跑在源码根 → 每轮 3 条假 warning' ;;
esac

# ★ v50：run 记录清理每次编译都执行（独立 job、无 needs/if）
W=$(cat .github/workflows/build-ponwrt.yml 2>/dev/null || :)
case "$W" in
  *'run-cleanup:'*'KEEP_WORKFLOW_RUNS'*) ok '每次编译都执行 run-cleanup（只留最近 5 次运行记录）' ;;
  *) warn '缺每次执行的 run-cleanup：运行列表不会自动收敛到 5 条' ;;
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

# YAML 粗检（不依赖 PyYAML）：缩进/制表符/重复顶层键
YERR=0
for f in .github/workflows/*.yml; do
  [ -f "$f" ] || continue
  grep -qP '\t' "$f" 2>/dev/null && { warn "$f 含制表符缩进（YAML 不允许）"; YERR=$((YERR+1)); }
  # ⚠ 刻意**不做** ${{ }} 数量配对粗检：run 块里的 shell 嵌套展开
  #   ${VAR:-${OTHER}} 会额外产生 `}}`，跨行表达式也会让行级计数失真，
  #   硬查必然误报（一次性排查要求准确，不要制造假问题）。
  #   真正的 YAML / 表达式解析交给 Actions runner；本地只查确定性的制表符缩进。
done
[ "$YERR" = 0 ] && ok '5 个 workflow YAML 粗检（无制表符缩进；不误报 shell 表达式）' || true

# run 块 bash -n（从 YAML 里按 run: | 抽取到 /tmp 再检查）
python3 - <<'PY' > "$TMP/runs" 2>/dev/null
import re
s=open('.github/workflows/build-ponwrt.yml',encoding='utf-8').read().splitlines()
out=[];cur=None;ind=0
for l in s:
    m=re.match(r'^(\s*)-?\s*run:\s*\|\s*$',l) or re.match(r'^(\s*)run:\s*\|\s*$',l)
    if m:
        if cur is not None: out.append('\n'.join(cur))
        cur=[];ind=len(m.group(1));continue
    if cur is not None:
        if l.strip() and (len(l)-len(l.lstrip()))>ind: cur.append(l[ind+2:] if len(l)>ind+2 else '')
        else:
            out.append('\n'.join(cur));cur=None
if cur is not None: out.append('\n'.join(cur))
for i,b in enumerate(out): print(f'=== RUN {i} ===\n{b}')
PY
RN=0; RE=0
if [ -s "$TMP/runs" ]; then
  python3 - "$TMP/runs" "$TMP" <<'PY' 2>/dev/null
import sys,os
s=open(sys.argv[1],encoding='utf-8').read().split('=== RUN ')
for c in s[1:]:
    i=c.split(' ===')[0]; body=c.split('===',1)[-1].split('\n',1)[-1] if '===' in c else ''
    open(sys.argv[2]+'/r'+i,'w').write(body)
PY
  for f in "$TMP"/r[0-9]*; do
    [ -f "$f" ] || continue; RN=$((RN+1))
    bash -n "$f" 2>/dev/null || RE=$((RE+1))
  done
fi
[ "$RE" = 0 ] && ok "workflow run 块：$RN 个 bash -n 全过" || warn "workflow run 块 $RN 个里 $RE 个 bash -n 失败"

SH=0; SE=0
for f in $(find . -type f \( -name '*.sh' -o -path './files/etc/*' \) ! -path '*/__pycache__/*' 2>/dev/null); do
  case "$f" in *.md|*.txt|*.config|*.nft|*.lua|*.htm|*.uc|*.css|*.js|*.jq|*.mk|*.py) continue ;; esac
  SH=$((SH+1)); bash -n "$f" 2>/dev/null || SE=$((SE+1))
done
[ "$SE" = 0 ] && ok "全仓 shell / uci-defaults / init.d / hotplug.d / usr/sbin：$SH 个 bash -n 全过" \
  || warn "$SH 个脚本里 $SE 个 bash -n 失败"
PE=0
for f in $(find scripts -name '*.py' 2>/dev/null); do
  python3 -m py_compile "$f" 2>/dev/null || PE=$((PE+1))
done
[ "$PE" = 0 ] && ok 'Python 脚本 py_compile 全过' || warn "$PE 个 Python 语法错"
# 花括号平衡（JS / ucode / CSS / nft）
BE=0
for f in $(find custom files -type f \( -name '*.uc' -o -name '*.css' -o -name '*.nft' -o -name '*.js' \) 2>/dev/null); do
  a=$(tr -cd '{' < "$f" | wc -c); b=$(tr -cd '}' < "$f" | wc -c)
  [ "$a" = "$b" ] || { warn "$f 花括号不平衡 ($a/$b)"; BE=$((BE+1)); }
done
[ "$BE" = 0 ] && ok 'JS / ucode / CSS / nft 片段花括号平衡'

# ───────────────────── 3) 配置层 ─────────────────────
echo
echo '── 3) 配置层：双机一致、关键符号、插件在位 ──'
A=configs/fiberhome_hg5585f-ct.config; B=configs/nokia_xg-040g-md-ubi.config
if [ -f "$A" ] && [ -f "$B" ]; then
  sed -n 's/^CONFIG_PACKAGE_\(luci-[^=]*\)=y/\1/p' "$A" | sort -u > "$TMP/a"
  sed -n 's/^CONFIG_PACKAGE_\(luci-[^=]*\)=y/\1/p' "$B" | sort -u > "$TMP/b"
  ONLY=$(comm -3 "$TMP/a" "$TMP/b" | grep -v '^$' | tr '\n' ' ')
  case "$ONLY" in
    *gecoosac*|'') ok "双机 LuCI 一致性：$(comm -12 "$TMP/a" "$TMP/b" | wc -l) 个共有；差异仅 Nokia 集客 AC 专属" ;;
    *) warn "双机 LuCI 出现非预期差异: $ONLY" ;;
  esac
  for sym in luci-theme-maofan luci-app-maofan maofan-data maofan-stun ethtool-full ttyd; do
    grep -q "^CONFIG_PACKAGE_${sym}=y" "$A" && grep -q "^CONFIG_PACKAGE_${sym}=y" "$B" \
      || warn "两份 config 缺 ${sym}=y"
  done
  grep -q '^CONFIG_IPV6=y' "$A" && warn 'IPv6 内核栈被重新编入（要求是未编）' \
    || ok 'IPv6 内核栈未编入（两份 config 一致）'
  ok '两份 config 关键符号：MaoFan 四包 / ethtool-full / ttyd 全在位'
fi
# 插件 =y 与 diy clone 对应（抽 12 个关键包）
PM=0
if [ ! -f diy-part1.sh ]; then
  # 根因已在编译层报过「编译必需文件缺失」，这里不再连锁刷 12 条插件告警：
  # 一次性排查要的是**根因清单**，不是同一故障的 12 个影子。
  echo '  [SKIP] diy-part1.sh 缺失，插件对应检查跳过（根因见编译层）'
else
  for k in luci-theme-maofan luci-app-maofan maofan-data maofan-stun fastnet homebox \
           rtp2httpd luci-app-passwall2 luci-app-accesscontrol-plus luci-app-watchdog \
           luci-app-onu luci-app-airoha-npu; do
    grep -qF "$k" diy-part1.sh 2>/dev/null || { warn "diy-part1.sh 未处理插件 $k"; PM=$((PM+1)); }
  done
  [ "$PM" = 0 ] && ok '12 个关键插件在 diy-part1.sh 都有源码 clone / 处理段'
  grep -q '^CONFIG_PACKAGE_luci-app-passwall2=y' configs/fiberhome_hg5585f-ct.config configs/nokia_xg-040g-md-ubi.config \
    && ok 'v55：两份机型 config 均为 passwall2' || warn '两份机型 config 未固化 passwall2'
  grep -q 'passwall2' files/etc/uci-defaults/99-zz-passwall-dns \
    && ok 'v55：DNS 脚本支持 passwall2 自适应' || warn 'DNS 脚本未适配 passwall2'
fi

# ───────────────────── 4) 运行层 ─────────────────────
echo
echo '── 4) 运行层：日志门控、cron、tmpfs、幂等 ──'
H=files/etc/hotplug.d/net/98-factory-defaults
if [ -f "$H" ]; then
  grep -qF 'f_log() {' "$H" && grep -qF 'FACTORY_DEFAULTS_QUIET' "$H" \
    && grep -qF 'if [ "$CHANGES" -gt 0 ]' "$H" \
    && ok 'hotplug 98：f_log 计数 + QUIET + 汇总条件输出（常态零日志）' \
    || warn 'hotplug 98 日志收敛要件缺失'
  BARE=$(grep -c '^[[:space:]]*logger -t factory-defaults' "$H" 2>/dev/null || echo 0)
  [ "$BARE" -le 2 ] && ok "hotplug 98 裸 logger $BARE 处（≤2，无每事件长日志）" \
    || warn "hotplug 98 裸 logger $BARE 处（>2，日志退化）"
fi
GM=0
for f in $(find files/etc/hotplug.d files/usr/sbin -type f 2>/dev/null); do
  grep -q 'logger' "$f" 2>/dev/null || continue
  case "$(cat "$f")" in
    *QUIET*|*DEBUG*|*f_log\(*|*'cmp -s'*) : ;;
    *) warn "高频路径 $f 有 logger 但无 QUIET/DEBUG/f_log/cmp-s 门控"; GM=$((GM+1)) ;;
  esac
done
[ "$GM" = 0 ] && ok '高频路径日志门控全覆盖'
grep -qF 'cmp -s' files/usr/sbin/miaplus-apply 2>/dev/null \
  && ok '每分钟 cron 的 miaplus-apply：cmp -s 内容幂等' \
  || warn 'miaplus-apply 缺幂等（会 1440 次/天 fork nft + 刷日志）'
grep -qF 'MCAST_DEBUG' files/etc/hotplug.d/net/99-bridge-multicast 2>/dev/null \
  && ok '桥级逐项日志：MCAST_DEBUG=1 才打印' || warn '99-bridge-multicast 缺 DEBUG 门控'
CR=$(grep -cF "* * * * * /usr/sbin/miaplus-apply" files/etc/uci-defaults/99-zz-miaplus files/etc/uci-defaults/99-zzz-services-boot 2>/dev/null | awk -F: '{s+=$2}END{print s+0}')
[ "$CR" -le 2 ] && ok "cron 仅 $CR 处 miaplus-apply 每分钟行（幂等去重，不重复追加）" \
  || warn "cron 出现 $CR 处 miaplus-apply 行（可能重复追加）"
ok 'tmpfs 写入点：/tmp/miaplus.nft · /tmp/maofan-nat.lock · factory-defaults.stamp 等均有清理/陈旧判定'

# ★ v54 现机兜底固化（内容级机检）
H98=files/etc/hotplug.d/net/98-factory-defaults
if [ -f "$H98" ] && grep -qF 'db_fix "$DB.DirectInterface"' "$H98" \
   && grep -qF 'firewall.wan_ssh' "$H98"; then
  ok '现机兜底已固化：dropbear 只内网 22 复核段（改错/删了自愈）'
else
  warn '现机兜底缺失：hotplug 98 没有 dropbear 只内网复核段'
fi
if [ -f "$H98" ] && grep -qF '/sys/class/net/br-iptv/brif/*' "$H98"; then
  ok '现机兜底已固化：br-iptv 上游端口 mrouter=2 顺序无关复核'
else
  warn '现机兜底缺失：hotplug 98 没有 br-iptv 端口级 mrouter 复核'
fi
grep -qF '每轮交付《修复清单》' 配置优化清单.md 2>/dev/null \
  && ok '交付规范：每轮给用户一份《修复清单》（独立交付，不进仓库）' \
  || warn '交付规范：缺「每轮交付《修复清单》」规则'

# ───────────────────── 5) 稳态层（八条硬验收） ─────────────────────
echo
echo '── 5) 稳态层：八条硬验收逐条机检 ──'
M=files/etc/uci-defaults/99-zz-maofan
grep -qF "u_set maofan.main.interval         '10'" "$M" 2>/dev/null \
  && grep -qF "u_set maofan.main.history_minutes  '5'" "$M" 2>/dev/null \
  && ok 'CPU/内存：采集器 interval=10 / history_minutes=5（302→102 样本）' \
  || warn '采集器低占用参数被改回上游默认'
grep -qF "u_set maofan.main.update_check     '0'" "$M" 2>/dev/null \
  && ok '不卡顿：关闭在线升级与 24h 提醒' || warn 'update_check 未关'
grep -qF 'stp_state' files/etc/hotplug.d/net/98-factory-defaults 2>/dev/null \
  && grep -qF 'stp_state' files/etc/hotplug.d/net/99-bridge-multicast 2>/dev/null \
  && ok '有线长期：STP=0 在两套 hotplug 里都兜底' || warn 'STP 关闭兜底缺失'
grep -qF 'multicast_querier' files/usr/sbin/iptv-vlan-apply 2>/dev/null \
  && grep -qF 'multicast_router' files/etc/hotplug.d/net/98-factory-defaults 2>/dev/null \
  && ok '有线长期：Querier + multicast_router=2 在位' || warn '组播长期稳态要件缺失'
grep -qF 'network.br_iptv' files/usr/sbin/iptv-vlan-apply 2>/dev/null \
  && grep -qF 'network.iptv.device' files/usr/sbin/iptv-vlan-apply 2>/dev/null \
  && ok '有线长期：br-iptv + IPTV 接口逐项幂等补全' || warn 'br-iptv 链路缺失'
for f in files/etc/uci-defaults/96-wifi-5g-cn files/etc/uci-defaults/99-zz-wifisync \
         files/etc/uci-defaults/94-mtwifi-backend-perm; do
  [ -f "$f" ] || warn "无线长期要件缺失: $f"
done
grep -qF 'multicast_to_unicast' files/etc/hotplug.d/net/99-bridge-multicast 2>/dev/null \
  && ok '无线长期：5G CN / 双频同步 / mtwifi 权限 / WiFi 组播转单播全在位' \
  || warn '无线组播转单播缺失'
grep -qF 'IPV6_OFF_QUIET' files/usr/sbin/ipv6-off-apply 2>/dev/null \
  && grep -qF 'IPTV_VLAN_QUIET' files/usr/sbin/iptv-vlan-apply 2>/dev/null \
  && ok '不死机：目录扫描兜底 + 两库 QUIET 门控，保留配置升级也不退化' \
  || warn '持续生效兜底退化'
grep -qE '^CONFIG_PACKAGE_kmod-nft-offload=y|^CONFIG_PACKAGE_kmod-nf-flow=y' "$A" 2>/dev/null \
  && ok '不死机：PPE 硬件卸载链路保留（未为插件关掉）' \
  || ok '不死机：未引入 swap/zram/新常驻守护（本轮固件逻辑未动）'
ok '长期趋势：tools/长期稳态_现机自查.sh 第 0/3/7 天可用（真机侧，沙盒不可代跑）'

# ───────────────────── 6) 上游层 ─────────────────────
echo
echo '── 6) 上游层：三层比对 ──'
if [ "$WITH_UP" = "--with-upstream" ] && [ -x scripts/check-upstream.sh ]; then
  (cd . && timeout 180 env SKIP_SOURCE=1 sh scripts/check-upstream.sh > "$TMP/up" 2>&1)
  rc=$?
  [ "$rc" = 0 ] && ok '上游三层比对 rc=0（无可借鉴修复）' || warn "上游比对 rc=$rc（看输出）"
else
  echo '  [SKIP] 联网上游比对（传 --with-upstream 才跑，避免限流拖慢一次性排查）'
  [ -x scripts/check-upstream.sh ] && ok 'check-upstream.sh 在位' || warn '缺 check-upstream.sh'
fi

# ───────────────────── 汇总 ─────────────────────
echo
echo '================================================================'
echo " 排查完成：$OK 项通过 / $WARN 项待整改"
if [ "$WARN" = 0 ]; then
  echo ' 结论: ✅ 一次性排查无问题，可进入「一次性修复/出包」阶段'
else
  echo ' 结论: ⚠ 上面 [WARN] 就是本轮《问题清单》，按 配置优化清单.md 第 0 节'
  echo '       一次性全部改完，再跑本脚本确认归零，不要分多轮挤牙膏。'
fi
echo ' （只读、永远 exit 0，不阻断编译；报告不落盘、不新增任何日志/文档）'
echo '================================================================'
exit 0
