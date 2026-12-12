#!/bin/sh
# 清理Vantage与旧文件.sh —— v41 一次性清理（执行完自删）
# 线上 v40-R3 状态仍留着 30 个历史遗留；cp -a 不会删旧文件，必须跑一次。
set -e
cd "$(dirname "$0")"
echo "=== 1) Vantage 兼容层（5 个文件）==="
for f in custom/vantage/app.css custom/vantage/overview.js custom/vantage/firewall.js \
         custom/vantage/argon-fix.css custom/vantage/css-fallback.js; do
  [ -f "$f" ] && { rm -f -- "$f"; echo "  ✅ 删 $f"; }
done
rmdir custom/vantage 2>/dev/null || true
echo "=== 2) 旧文档 / 散脚本 / 旧清单 / 残留配置 / 旧清理脚本 ==="
for f in PassWall_启用引导.md 上传与核对说明.md 修复说明.md 固件发布日志.md \
         固件配置与服务总览.md 插件冲突排查报告.md \
         清理旧文档.sh 清理旧覆盖层.sh 仓库精简.sh \
         DNS_现机清理.sh FCC_现机修复.sh Homebox_现机救急.sh STP_现机关闭.sh 主题_现机切换.sh \
         服务_现机一键.sh 服务状态_现机一键.sh 组播_现机一键.sh 集客AC_现机启用.sh \
         7581-31-清单.txt 7581-35-清单.txt 7581-38-清单.txt 7581-39-清单.txt \
         7581-40-R3-清单.txt files/etc/config/igmpproxy; do
  [ -f "$f" ] && { rm -f -- "$f"; echo "  ✅ 删 $f"; }
done
echo
echo "  根目录 .md: $(ls -1 *.md 2>/dev/null | tr '\n' ' ')"
echo "  custom/:    $(find custom -type f 2>/dev/null | tr '\n' ' ')"
echo "  tools/ 数:  $(ls -1 tools/*.sh 2>/dev/null | wc -l)"
echo
echo "  ⚠ 删除动作需随 git add -A 一起提交（cp -a 不会删旧文件）。"
echo "✅ 清理脚本已自删"
rm -f "$0" 2>/dev/null || true
