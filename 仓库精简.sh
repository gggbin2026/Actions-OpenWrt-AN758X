#!/bin/sh
# 仓库精简.sh —— v38 附带的一次性清理（执行完自删）
# 线上 main 还有 19 个历史遗留：6 份已合并的旧 md、9 个根目录散脚本、
# 2 个旧清单、files/etc/config/igmpproxy（v33 起已不编入）。
# 它们不影响编译（workflow 零处引用），但根目录显乱、LuCI 里也可能看到旧配置。
set -e
cd "$(dirname "$0")"
echo "=== 1) 删除 6 份已并入《固件修复与配置总览.md》的旧文档 ==="
for f in PassWall_启用引导.md 上传与核对说明.md 修复说明.md 固件发布日志.md \
         固件配置与服务总览.md 插件冲突排查报告.md 清理旧文档.sh; do
  [ -f "$f" ] && { rm -f -- "$f"; echo "  ✅ 删 $f"; }
done
echo "=== 2) 根目录散脚本归拢到 tools/ ==="
mkdir -p tools
for f in DNS_现机清理.sh FCC_现机修复.sh Homebox_现机救急.sh STP_现机关闭.sh \
         主题_现机切换.sh 服务_现机一键.sh 服务状态_现机一键.sh 组播_现机一键.sh \
         集客AC_现机启用.sh; do
  if [ -f "$f" ]; then
    if [ -f "tools/$f" ]; then rm -f -- "$f"; echo "  ✅ $f 已在 tools/，删根目录副本"
    else mv -- "$f" "tools/$f"; echo "  ✅ 移到 tools/$f"; fi
  fi
done
echo "=== 3) 删历史清单与已移除插件的残留配置 ==="
for f in 7581-31-清单.txt 7581-35-清单.txt 7581-36-清单.txt 7581-37-清单.txt \
         files/etc/config/igmpproxy; do
  [ -f "$f" ] && { rm -f -- "$f"; echo "  ✅ 删 $f"; }
done
echo "=== 4) 结果 ==="
echo "  根目录文件数: $(find . -maxdepth 1 -type f | wc -l)"
echo "  tools/ 脚本数: $(find tools -type f -name '*.sh' 2>/dev/null | wc -l)"
echo "  根目录 .md: $(find . -maxdepth 1 -name '*.md' -printf '%f ' 2>/dev/null || ls -1 *.md | tr '\n' ' ')"
echo
echo "⚠ 删掉的文件需要 git 记录：git add -A 会把删除一并提交。"
echo "✅ 精简脚本已自删"
rm -f "$0" 2>/dev/null || true
