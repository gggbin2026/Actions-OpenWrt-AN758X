#!/bin/sh
# 仓库整理合并.sh —— v43 一次性入口（执行完自删）
# 只是 scripts/tidy-repo.sh --apply 的快捷方式；日常直接用那个脚本即可。
set -u
echo '======== v43 仓库整理合并（一次性）========'
if [ -f scripts/tidy-repo.sh ]; then
  sh scripts/tidy-repo.sh --apply
else
  echo '  ❌ 缺 scripts/tidy-repo.sh：请先上传 7581-43 包'
fi
echo
echo '  整理脚本本身保留在 scripts/tidy-repo.sh，以后随时可跑：'
echo '    sh scripts/tidy-repo.sh          # 只读核查'
echo '    sh scripts/tidy-repo.sh --apply  # 再次整理'
echo '✅ 一次性入口已自删'
rm -f "$0" 2>/dev/null || :
