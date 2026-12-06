#!/bin/sh
# 清理旧覆盖层.sh —— v39 一次性清理（执行完自删）
# v35~v38 的 custom/vantage/ 三件套是「上游 v1.1.1 全文 + V2 补丁」。
# v39 起 diy 改成只追加纯补丁片段，这三份全文已不再被引用。
set -e
cd "$(dirname "$0")"
for f in custom/vantage/app.css custom/vantage/overview.js custom/vantage/firewall.js; do
  [ -f "$f" ] && { rm -f -- "$f"; echo "  ✅ 删除旧全文 $f"; }
done
echo "  custom/vantage/ 现在应有：argon-fix.css / css-fallback.js"
echo "✅ 清理脚本已自删"
rm -f "$0" 2>/dev/null || true
