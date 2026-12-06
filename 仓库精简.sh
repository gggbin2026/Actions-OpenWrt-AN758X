#!/bin/sh
# 仓库精简.sh —— v39 附带的一次性清理（执行完自删）
set -e
cd "$(dirname "$0")"
for f in PassWall_启用引导.md 上传与核对说明.md 修复说明.md 固件发布日志.md \
         固件配置与服务总览.md 插件冲突排查报告.md 清理旧文档.sh \
         DNS_现机清理.sh FCC_现机修复.sh Homebox_现机救急.sh STP_现机关闭.sh \
         主题_现机切换.sh 服务_现机一键.sh 服务状态_现机一键.sh 组播_现机一键.sh \
         集客AC_现机启用.sh \
         7581-31-清单.txt 7581-35-清单.txt 7581-36-清单.txt 7581-37-清单.txt 7581-38-清单.txt \
         files/etc/config/igmpproxy; do
  if [ -f "$f" ]; then
    if [ -f "tools/$(basename "$f")" ] && [ "${f%%/*}" != "files" ]; then
      rm -f -- "$f"; echo "  ✅ $f 已在 tools/，删根目录副本"
    else
      rm -f -- "$f"; echo "  ✅ 删 $f"
    fi
  fi
done
echo "  根目录 .md: $(ls -1 *.md 2>/dev/null | tr '\n' ' ')"
echo "  ⚠ 删除需随 git add -A 一起提交"
echo "✅ 仓库精简脚本已自删"
rm -f "$0" 2>/dev/null || true
