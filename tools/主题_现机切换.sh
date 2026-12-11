#!/bin/sh
# 现机切换 LuCI 主题 / 进不去后台时应急回退（SSH 整段粘贴执行）
#   sh 主题_现机切换.sh status        # 只看当前指向
#   sh 主题_现机切换.sh maofan        # 切回 v40 默认 MaoFan（猫点饭）
#   sh 主题_现机切换.sh bootstrap     # 回退到 Bootstrap（主题外壳异常时用）
#
# ★ v40（2026-12-11）：ARGON 主题与 luci-app-vantage 已整体移除，
#   默认主题换成 MaoFan 四件套。这个脚本原来只认 argon/bootstrap，
#   v40 固件里 /luci-static/argon 已不存在，跑 argon 只会报「不存在」。
#   现改成 MaoFan 口径，并顺手复核采集器执行位（上游 git 源码是 100644，
#   源码编译不会自动补 755，缺执行位时 enable 会静默失败）。
set -u
ACTION="${1:-status}"
case "$ACTION" in
  status)
    echo "mediaurlbase = $(uci -q get luci.main.mediaurlbase 2>/dev/null)"
    echo "已注册主题:"; uci -q show luci.themes 2>/dev/null | sed 's/^/  /'
    for d in /luci-static/maofan /luci-static/argon /luci-static/bootstrap /luci-static/vantage; do
      [ -d "/www$d" ] && echo "  ✅ $d 存在" || echo "  ❌ $d 不存在"
    done
    echo "首页仪表盘: $([ -f /www/luci-static/resources/maofan/dashboard.js ] && echo '✅ MaoFan 已编入' || echo '❌ 未编入（旧固件请刷 v40）')"
    echo "Vantage 残留: $([ -f /usr/share/luci/menu.d/zz-luci-app-vantage.json ] && echo '⚠ 仍在（旧固件）' || echo '无 ✅')"
    echo "采集器: $([ -f /etc/init.d/maofan-collector ] && { [ -x /etc/init.d/maofan-collector ] && echo '✅ 可执行' || echo '⚠ 缺执行位（跑 sh tools/MaoFan_现机启用.sh 修复）'; } || echo '❌ 未编入')"
    exit 0
    ;;
  maofan|bootstrap) TARGET="/luci-static/$ACTION" ;;
  *)
    echo "用法: $0 {status|maofan|bootstrap}"
    echo "  ⚠ v40 起不再提供 argon 参数（ARGON 主题已不编入固件）"
    exit 1 ;;
esac
if [ ! -d "/www$TARGET" ]; then
  echo "❌ /www$TARGET 不存在，不能切（固件里没编这个主题）"
  exit 1
fi
uci -q set luci.main.mediaurlbase="$TARGET"
uci -q commit luci
rm -f /tmp/luci-indexcache* /tmp/luci-modulecache* 2>/dev/null
if [ "$ACTION" = "maofan" ] && [ -f /etc/init.d/maofan-collector ]; then
  [ -x /etc/init.d/maofan-collector ] || chmod 755 /etc/init.d/maofan-collector 2>/dev/null || :
  [ -x /etc/init.d/maofan-collector ] && /etc/init.d/maofan-collector enable 2>/dev/null || :
fi
/etc/init.d/rpcd restart >/dev/null 2>&1 || true
/etc/init.d/uhttpd restart >/dev/null 2>&1 || true
echo "✅ 已切到 $TARGET；浏览器 Ctrl+F5 或开无痕窗口重开"
