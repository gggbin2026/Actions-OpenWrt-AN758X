#!/bin/sh
# ================================================================
# check-upstream.sh —— 每次修复 / 编译前，先和两层上游各比对一次
#
# 第一层｜云编译配置仓库：qwe-qaq/Actions-OpenWrt-AN758X（本仓库 fork 来源）
#   拉 main 的 tarball 逐文件比对，输出四类差异。
#
# 第二层｜固件源码仓库（v30 新增，补上之前只比配置层漏掉内核/无线修复的盲区）：
#   pbs05/ponwrt@master       —— 默认源码，workflow 每次 clone，自动跟随
#   qwe-qaq/ponwrt@master     —— fork 实验源码，含 AN7581 WED / NPU / PPE 补丁
#   两边拉 Atom 比最新提交，再列出 fork 独有提交里涉及
#   airoha / kernel / wifi / mt76 / mt7916 / npu / ppe / wed 的条目。
#   不下载 14MB tarball，只读、轻量。
#
# **全程只读、不修改任何文件、永远 exit 0**，不会把编译挡住。
#
# 用法：
#   sh scripts/check-upstream.sh                 # 两层都比对
#   SKIP_SOURCE=1 sh scripts/check-upstream.sh  # 只比配置层（省时间/限流时）
#   UPSTREAM_LOCAL=/path/to/upstream sh scripts/check-upstream.sh   # 配置层离线
#   UPSTREAM_REPO=owner/repo sh scripts/check-upstream.sh           # 换配置层上游
#   SRC_OFFICIAL=owner/repo SRC_FORK=owner/repo sh scripts/check-upstream.sh
#
# ⚠ 比对 ≠ 同步。本仓库主 workflow / configs / diy / files 已重度定制，
#   整体覆盖会一次性带回 ARGON 主题、tar.zst、profile=all、release_backup=true
#   等早已被用户否掉的行为。源码层同理：**看到修复不等于要换源码**，
#   判定原则见脚本末尾与「固件修复与配置总览.md」v30 专节。
# ================================================================

REPO="${UPSTREAM_REPO:-qwe-qaq/Actions-OpenWrt-AN758X}"
BRANCH="${UPSTREAM_BRANCH:-main}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP=""
SKIP_NET=0

log() { printf '%s\n' "$@"; }

# ---- 1) 准备上游快照 ------------------------------------------------
if [ -n "${UPSTREAM_LOCAL:-}" ] && [ -d "$UPSTREAM_LOCAL" ]; then
  UP="$UPSTREAM_LOCAL"
  log "== 上游快照（离线）: $UP"
else
  TMP="$(mktemp -d)"
  UP="$TMP/up"
  mkdir -p "$UP"
  log "== 拉取上游: $REPO @ $BRANCH"
  if curl -fsSL --max-time 60 --connect-timeout 8 \
       "https://codeload.github.com/${REPO}/tar.gz/refs/heads/${BRANCH}" \
       -o "$TMP/up.tar.gz" 2>/dev/null && \
     tar -xzf "$TMP/up.tar.gz" -C "$UP" --strip-components=1 2>/dev/null; then
    log "   解包文件数: $(find "$UP" -type f | wc -l)"
  else
    log "   ⚠ 拉取失败（网络/限流）；只做本地清单与判定原则输出，不影响后续操作"
    SKIP_NET=1
  fi
fi

# ---- 2) 「本地独立修复，禁止覆盖」清单 --------------------------------
# 这些文件上游是旧版或行为被用户明确否掉，差异是**我们有意为之**。
is_local_fix() {
  case "$1" in
    .github/workflows/build-ponwrt.yml|.github/workflows/warm-cache.yml| \
    scripts/defconfig.sh|diy-part1.sh|diy-part2.sh| \
    configs/fiberhome_hg5585f-ct.config|configs/nokia_xg-040g-md-ubi.config| \
    files/etc/uci-defaults/96-wifi-5g-cn|README.md) return 0 ;;
    *) return 1 ;;
  esac
}

# ---- 3) 逐文件比对 --------------------------------------------------
SAME=0; DIFF_UP=0; DIFF_LOCAL=0; ONLY_LOCAL=0
log ""
log "== 同名文件比对 =="
if [ "$SKIP_NET" = "0" ]; then
  # 上游全部文件（含 configs/、scripts/、workflows）
  UP_FILES="$(cd "$UP" && find . -type f | sed 's|^\./||' | sort)"
  for f in $UP_FILES; do
    [ -f "$ROOT/$f" ] || { log "  [仅上游有] $f"; continue; }
    if cmp -s "$UP/$f" "$ROOT/$f"; then
      SAME=$((SAME + 1))
      continue
    fi
    N="$(diff -u "$ROOT/$f" "$UP/$f" 2>/dev/null | grep -cE '^[+-][^+-]' || true)"
    if [ "$f" = ".github/workflows/cache-clean.yml" ]; then
      log "  [已合并] $f —— 上游 mode=runs 已在 v29 并入，剩余 $N 行差异是自仓定制，禁止整体覆盖"
      DIFF_LOCAL=$((DIFF_LOCAL + 1))
    elif is_local_fix "$f"; then
      log "  [本地定制] $f —— 差异 $N 行，上游是旧版/被否掉的行为，禁止覆盖"
      DIFF_LOCAL=$((DIFF_LOCAL + 1))
    else
      log "  [上游有差异] $f —— 差异 $N 行，需人工判断有无可借鉴的修复"
      DIFF_UP=$((DIFF_UP + 1))
    fi
  done
  # 仅本地有的文件（按目录归类统计，不逐条刷屏）
  for f in $(cd "$ROOT" && find . -type f | sed 's|^\./||' | sort); do
    case "$f" in .git/*) continue ;; esac
    [ -f "$UP/$f" ] || ONLY_LOCAL=$((ONLY_LOCAL + 1))
  done
else
  log "  （跳过：上游快照不可用）"
fi

log ""
log "== 汇总 =="
log "  完全一致 $SAME / 上游有差异 $DIFF_UP / 本地定制(禁止覆盖) $DIFF_LOCAL / 仅本地有 $ONLY_LOCAL"

# ---- 4) 上游最近提交（能拿到就看一眼改了什么） ----------------------
log ""
log "== 上游最近提交（Atom，最多 8 条）=="
ATOM="$(curl -fsSL --max-time 20 "https://github.com/${REPO}/commits/${BRANCH}.atom" 2>/dev/null || true)"
if [ -n "$ATOM" ]; then
  printf '%s' "$ATOM" | tr '\n' ' ' | sed 's|<entry>|\n|g' \
    | grep 'Grit::Commit' | head -8 \
    | while IFS= read -r line; do
        D="$(printf '%s' "$line" | grep -o '<updated>[^<]*</updated>' | head -1 | sed 's|<[^>]*>||g')"
        T="$(printf '%s' "$line" | grep -o '<title>[^<]*</title>' | head -1 \
             | sed 's|<[^>]*>||g' | sed 's/^ *//; s/ *$//')"
        [ -n "$T" ] && printf '  %s  %s\n' "$D" "$T"
      done
else
  log "  （拉取失败或限流，跳过）"
fi

# ---- 4b) 第二层：固件源码仓库（内核 / 无线 / NPU / PPE） --------------
if [ "${SKIP_SOURCE:-0}" = "1" ]; then
  log ""
  log "== 源码层比对：已按 SKIP_SOURCE=1 跳过 =="
else
  SRC_OFFICIAL="${SRC_OFFICIAL:-pbs05/ponwrt}"
  SRC_FORK="${SRC_FORK:-qwe-qaq/ponwrt}"
  [ -z "$TMP" ] && TMP="$(mktemp -d)"   # 离线模式也要有临时目录放 Atom
  log ""
  log "== 源码层比对：$SRC_OFFICIAL @ master  /  $SRC_FORK @ master =="

  src_head() {
    # src_head <repo> <outfile>：拉 Atom，输出「日期<TAB>标题」逐行
    _r="$1"; _o="$2"
    _a="$(curl -fsSL --max-time 25 \
          "https://github.com/${_r}/commits/master.atom" 2>/dev/null || true)"
    if [ -z "$_a" ]; then log "  ⚠ $_r Atom 拉取失败（限流？），跳过"; return 1; fi
    printf '%s' "$_a" | tr '\n' ' ' | sed 's|<entry>|\n|g' \
      | grep 'Grit::Commit' | head -20 \
      | while IFS= read -r line; do
          D="$(printf '%s' "$line" | grep -o '<updated>[^<]*</updated>' | head -1 | sed 's|<[^>]*>||g')"
          T="$(printf '%s' "$line" | grep -o '<title>[^<]*</title>' | head -1 \
               | sed 's|<[^>]*>||g' | sed 's/^ *//; s/ *$//')"
          [ -n "$T" ] && printf '%s|%s\n' "$D" "$T"
        done > "$_o"
    return 0
  }

  if src_head "$SRC_OFFICIAL" "$TMP/official.atom" && \
     src_head "$SRC_FORK" "$TMP/fork.atom"; then
    log "  默认源码最新: $(head -1 "$TMP/official.atom" | cut -d'|' -f1)  $(head -1 "$TMP/official.atom" | cut -d'|' -f2)"
    log "  fork 源码最新: $(head -1 "$TMP/fork.atom" | cut -d'|' -f1)  $(head -1 "$TMP/fork.atom" | cut -d'|' -f2)"

    # fork 独有提交：按标题去重，只看不在官方 Atom 里的
    cut -d'|' -f2 "$TMP/official.atom" | sort -u > "$TMP/official.titles"
    NEW=0
    while IFS='|' read -r d t; do
      [ -n "$t" ] || continue
      if grep -Fxq "$t" "$TMP/official.titles"; then continue; fi
      case "$(printf '%s' "$t" | tr 'A-Z' 'a-z')" in
        *airoha*|*kernel*|*wifi*|*mt76*|*mt7916*|*mt7996*|*npu*|*ppe*|*wed*|*flowtable*|*vlan*|*dts*)
          log "  [源码·内核/无线] $d  $t"
          NEW=$((NEW + 1)) ;;
      esac
    done < "$TMP/fork.atom"
    log "  fork 独有且涉及内核/无线/NPU/PPE 的提交：$NEW 条"
    if [ "$NEW" -gt 0 ]; then
      log "  ⚠ 这些是源码层的修复，**当前 workflow 默认 clone $SRC_OFFICIAL，不会自动获得**。"
      log "    是否切到 fork 源码属于人工决策，见下方判定原则 ⑤；不要只改 Run workflow 的 source。"
    fi
  else
    log "  （源码层比对不完整，不影响配置层结论）"
  fi
fi

# ---- 4.5) 第三方插件版本层（v39 新增，用户「每次编译都要先同步最新版本」） ----
#   diy-part1.sh 里绝大多数第三方包用 main/master 分支 clone → 每次编译
#   自动跟随上游尖端；少数锁 tag 的（统计界面 / 集客 AC / mosdns）要单独看。
#   本层只读、永远 exit 0，失败（限流/离线）只提示，不阻断任何后续动作。
if [ "${SKIP_THIRDPARTY:-0}" != "1" ]; then
  log ""
  log "== 第三方插件版本比对（编译前固定动作） =="
  log "  说明：clone 用 main/master 分支的插件，每次编译自动跟随上游最新提交；"
  log "        锁 tag 的插件需比对最新 tag，落后则由 diy 的 MF_TAG 自动升级或人工判断。"
  TP_LIST="huladabang/luci-theme-maofan|MaoFan主题+仪表盘|tag|自动(v40 MF_TAG)
anothaDev/luci-theme-vantage|Vantage统计APP(已移除)|tag|v40 停用
openwrt-fork/openwrt-gecoosac|集客AC(仅040G-MD)|tag|锁V2.2.20251015
stackia/rtp2httpd|组播转单播|tag|分支跟随
selfcan/luci-app-homebox|内网测速|tag|分支跟随
Openwrt-Passwall/openwrt-passwall|PassWall|tag|分支跟随
sirpdboy/netspeedtest|测速源|tag|分支跟随"
  printf '%s\n' "$TP_LIST" | while IFS='|' read -r repo name kind mode; do
    [ -n "$repo" ] || continue
    latest="$(git ls-remote --tags --refs "https://github.com/$repo" 2>/dev/null \
      | awk -F/ '{print $NF}' \
      | grep -E '^(v|V)?[0-9]+\.[0-9]+' \
      | sort -V | tail -1)"
    if [ -z "$latest" ]; then
      log "  [版本] $name ($repo)：查不到 tag（可能只用分支）+ 模式=$mode"
    else
      log "  [版本] $name ($repo)：最新 tag = $latest | 本仓=$mode"
    fi
  done
  log "  ★ 默认主题 MaoFan（四件套）：v40 起 diy 每次自动解析最新稳定 tag"
  log "    （git ls-remote --tags --refs → sort -V | tail -1），失败回退 v1.2.0；"
  log "    日志 #16 会打印「第三方插件已同步最新版本: MaoFan ... vX.Y.Z」。"
  log "    Vantage 统计 APP 已整体移除（与 ARGON CSS 冲突修不好），不再同步。"
  log "  ★ 想锁定版本：Run workflow 里设 MF_TAG=vX.Y.Z 环境变量即可。"
else
  log "== 第三方插件版本层：已按 SKIP_THIRDPARTY=1 跳过 =="
fi

# ---- 5) 判定原则（每次比对后照这个做） --------------------------------
log ""
log "== 判定原则 =="
log "  ① 可借鉴：上游新增的独立功能/修复，合并时**以本仓库文件为底**，只摘取新段落。"
log "     已落地示例：cache-clean.yml 的 mode=runs（清 Actions 运行历史，v29 合并）。"
log "  ② 禁止照搬（会破坏现状）："
log "     - release_backup 默认 true  → 1.1GB 缓存文件回到下载页"
log "     - profile=all 全机型        → 通用 config 未同步，去重校验直接失败"
log "     - 固件打成 tar.zst          → 用户要两个裸 .itb 并列、无压缩包"
log "     - 上游的其它主题 / luci-app-argon-config 设置页 / 上游旧 workflow
       → v35 用 ARGON 主题本体（与上游 config 一致），但统计界面
         luci-app-vantage 是本仓库独立加的；上游 workflow/config 是旧版，
         覆盖等于回退（v25~v34 曾用 Vantage 主题，v35 已换回）"
log "     - 上游 build-ponwrt.yml / warm-cache.yml / defconfig.sh / 两份主力 config"
log "       → 上游是旧版，我们修得更多，覆盖等于回退"
log "  ③ 上游 configs/an7581.config 新增 WED / FTTR 等通用符号：本仓库两份主力"
log "     config 已按机型单独维护，通用 config 不参与构建，不必跟进。"
log "  ④ 比对结论要写进当次交付说明；确认无可用修复后，再替换文件 / 触发编译。"
log "  ⑤ 源码层（v30 新增）：默认 clone $SRC_OFFICIAL@master，官方内核/无线修复"
log "     会**自动跟随**，不需要手工合并（例如 MT7916 TX/NAPI 绑核已在本仓库固件里）。"
log "     fork 源码的 WED / NPU-MT7916 / PPE 补丁虽新，但切过去要同时："
log "       · 烽火 config 换 NPU 固件包（fork 的 DTS 要 en7581_MT7916_npu_*.bin，"
log "         通用包只有 en7581_npu_*.bin，文件名不匹配会让 NPU probe 失败）"
log "       · 先跑 Warm Build Cache（SOURCE_SLUG 变 → 工具链缓存全失效）"
log "       · WED 是 opt-in 内核符号，且会失去 WiFi AQL，默认**不要开**"
log "     所以「看到补丁」≠「换源码」；除非明确要尝鲜并接受冷编，否则保持现状。"
log "  ⑥ 第三方插件版本层（v40）：clone 用 main/master 的插件每次编译"
log "     自动跟随上游尖端；锁 tag 的（MaoFan / 集客 AC）在这一层比对。"
log "     MaoFan 已改为自动解析最新稳定 tag；Vantage 全组停用不再比对。"
log "     ★ 每次编译前跑本脚本，把「同步到哪个版本」写进当次交付说明。"
log ""
log "== 完成（只读，未修改任何文件，exit 0）=="

[ -n "$TMP" ] && rm -rf "$TMP" 2>/dev/null || true
exit 0
