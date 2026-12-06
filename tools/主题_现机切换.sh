#!/bin/sh
# 现机切换 LuCI 主题 / 进不去后台时应急回退（SSH 整段粘贴执行）
#   sh 主题_现机切换.sh status      # 只看当前指向
#   sh 主题_现机切换.sh argon       # 切到 ARGON（v35 默认，上游同款）
#   sh 主题_现机切换.sh bootstrap   # 回退到 Bootstrap（主题外壳异常时用）
#
# v35：用户要回上游仓库的 ARGON 主题，Vantage 主题外壳不要了；
#      Vantage 只保留「统计界面」那个 app（luci-app-vantage），
#      它是独立插件，不随主题切换而变。
set -u
ACTION="${1:-status}"
case "$ACTION" in
  status)
    echo "mediaurlbase = $(uci -q get luci.main.mediaurlbase 2>/dev/null)"
    echo "已注册主题:"; uci -q show luci.themes 2>/dev/null | sed 's/^/  /'
    for d in /luci-static/argon /luci-static/bootstrap /luci-static/vantage; do
      [ -d "/www$d" ] && echo "  ✅ $d 存在" || echo "  ❌ $d 不存在"
    done
    echo "统计界面 app: $([ -d /www/luci-static/resources/vantage ] && echo '✅ 已装' || echo '❌ 未装（需刷 v35 固件）')"
    exit 0
    ;;
  argon|bootstrap) TARGET="/luci-static/$ACTION" ;;
  *) echo "用法: $0 {status|argon|bootstrap}"; exit 1 ;;
esac
if [ ! -d "/www$TARGET" ]; then
  echo "❌ /www$TARGET 不存在，不能切（固件里没编这个主题）"
  exit 1
fi
uci -q set luci.main.mediaurlbase="$TARGET"
uci -q commit luci
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache* 2>/dev/null
/etc/init.d/rpcd restart >/dev/null 2>&1 || true
/etc/init.d/uhttpd restart >/dev/null 2>&1 || true
echo "✅ 已切到 $TARGET；浏览器 Ctrl+F5 或开无痕窗口重开"
