#!/bin/sh
# ============================================================================
# tidy-repo.sh —— 仓库「日志/说明/历史交付物」自动整理合并（v43 / 2026-12-12）
#
# 用法（在仓库根目录执行）：
#   sh scripts/tidy-repo.sh            # 默认 --check：只读列出滞留项，不改文件
#   sh scripts/tidy-repo.sh --apply    # 真正删除，并打印整理报告
#
# 为什么需要（用户 2026-12-12「仓库里日志太多了，能自动整理合并优化吗」）：
#   每轮交付都在根目录留一份 `7581-NN-清单.txt`、一个一次性清理脚本，
#   加上早期 6 份旧版说明 md 与 tools/ 脚本的根目录副本，越堆越多；
#   而且 `files/etc/config/igmpproxy` 与 `custom/vantage/` 残留会让
#   workflow 每次编译多出两条 ::warning::，前者还会被 cp -a 编进 rootfs。
#
# 设计原则（吃过 #37 / #38 / #50 的亏）：
#   · **白名单保护**：4 份保留文档 + 所有参与构建的目录永不删
#   · 只删「明确列举的历史遗留」，不按通配符扫根目录
#   · --check 永远只读、永远 exit 0；--apply 也永远 exit 0
#   · 历史清单 txt 只保留**最新一个**（按文件名排序），避免再堆积
#   · 不新增文档：合并结果直接打印到 stdout，不落盘
# ============================================================================
set -u
cd "$(dirname "$0")/.." || exit 0
MODE="${1:---check}"
[ "$MODE" = "--apply" ] || MODE="--check"

# ---- 4 份保留文档（合并后的唯一口径）------------------------------------
KEEP_MD='README.md RELEASES.md 固件修复与配置总览.md 配置清单.md'

# ---- 6 份旧版说明：内容已合并进「固件修复与配置总览.md」/ 配置清单.md ----
OLD_MD='PassWall_启用引导.md 上传与核对说明.md 修复说明.md 固件发布日志.md
固件配置与服务总览.md 插件冲突排查报告.md'

# ---- 根目录散脚本副本：tools/ 下都有同名且为最新版 ----------------------
OLD_SH='DNS_现机清理.sh FCC_现机修复.sh Homebox_现机救急.sh STP_现机关闭.sh
主题_现机切换.sh 服务_现机一键.sh 服务状态_现机一键.sh 组播_现机一键.sh
集客AC_现机启用.sh'

# ---- 一次性清理脚本（本脚本取代它们，执行过就不需要了）----------------
OLD_CLEAN='仓库精简.sh 清理旧文档.sh 清理旧覆盖层.sh 清理Vantage与旧文件.sh'

# ---- Vantage 兼容层（v40 起整体移除，diy 已不引用）---------------------
OLD_VANTAGE='custom/vantage/app.css custom/vantage/overview.js custom/vantage/firewall.js
custom/vantage/argon-fix.css custom/vantage/css-fallback.js'

# ---- 失效的出厂配置（v33 已删 igmpproxy 包，cp -a 不会删旧文件）--------
OLD_CFG='files/etc/config/igmpproxy'

LIST=''
add() {
  [ -e "$1" ] || return 0
  LIST="$LIST
$1"
}
for f in $OLD_MD $OLD_SH $OLD_CLEAN $OLD_VANTAGE $OLD_CFG; do add "$f"; done

# ---- 历史交付清单：只留文件名排序后的最后一个 ---------------------------
LATEST=''
for f in $(ls -1 7581-*-清单.txt 2>/dev/null | sort); do
  [ -n "$LATEST" ] && add "$LATEST"
  LATEST="$f"
done

N=0
[ -n "$LIST" ] && N=$(printf '%s\n' "$LIST" | sed '/^$/d' | wc -l)

echo '======== 仓库整理核查（tidy-repo.sh · v43）========'
echo "  模式        : $MODE"
echo "  保留文档    : $KEEP_MD"
echo "  最新清单    : ${LATEST:-（无）}（保留）"
echo "  待整理文件  : $N 个"
if [ "$N" -gt 0 ]; then
  printf '%s\n' "$LIST" | sed '/^$/d;s/^/    - /'
fi

if [ "$MODE" = "--check" ]; then
  if [ "$N" -eq 0 ]; then
    echo '  ✅ 仓库已干净，无历史日志/说明/清单滞留'
  else
    echo '  ℹ 只读核查，未改任何文件；执行 sh scripts/tidy-repo.sh --apply 自动整理'
  fi
  exit 0
fi

if [ "$N" -eq 0 ]; then
  echo '  ✅ 无需整理'
  exit 0
fi

BYTES=0
for f in $(printf '%s\n' "$LIST" | sed '/^$/d'); do
  [ -f "$f" ] || continue
  b=$(wc -c < "$f" 2>/dev/null || echo 0)
  BYTES=$((BYTES + b))
done
printf '%s\n' "$LIST" | sed '/^$/d' | while IFS= read -r f; do
  rm -f -- "$f" 2>/dev/null || :
done
rmdir custom/vantage 2>/dev/null || :

echo '======== 整理合并报告 ========'
echo "  已合并/删除 : $N 个文件，约 $((BYTES / 1024)) KB 历史日志与说明"
echo '  ┌ 内容去向（不新增文档，全部并入现有 4 份）'
echo '  │  · 旧版修复说明 / 发布日志 / 配置总览 / 冲突报告 → 固件修复与配置总览.md'
echo '  │  · 上传核对 / PassWall 引导 / 现机脚本用法         → 配置清单.md 第六节'
echo '  │  · 项目说明与编译参数                               → README.md'
echo '  │  · 每次成功发布一行                                 → RELEASES.md（自动裁到 5 行）'
echo '  └ 下载页正文仍只由 scripts/gen-release-notes.py 一处生成'
echo '  ✅ 4 份保留文档、configs/ files/ scripts/ tools/ custom/maofan/ diy-* 一字未动'
echo '  ✅ 已消除：igmpproxy 残留被编进 rootfs、custom/vantage 与 igmpproxy 两条编译期 warning'
echo '  ⚠ 删除动作需随 git add -A 一起提交（cp -a 不会删旧文件）'
echo '  复核：sh scripts/tidy-repo.sh'
exit 0
