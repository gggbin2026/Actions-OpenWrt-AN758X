#!/bin/sh
# ============================================================================
# MaoFan_现机启用.sh —— v40 / 2026-12-11 · 已刷机 SSH 整段粘贴
#
# 两种情形自动判断：
#   A) v40 固件（MaoFan 已编入）：直接激活主题 + 起采集器，不用重编、不装包
#   B) v39 及更早固件（只有 ARGON + Vantage）：打印官方一键安装命令，
#      可立刻预览；但要「编译进固件 / 彻底去掉 Vantage」还是得刷 v40。
#
# ⚠ 不 reload network、不改网络/防火墙/无线；只动 luci 与 maofan 的 UCI。
# R3：顺带把采集器固化成低占用口径（interval=10 / history_minutes=5）。
# ============================================================================
set -u
echo "======== 0) 环境 ========"
echo "  固件: $(cat /etc/os-release 2>/dev/null | grep PRETTY_NAME | cut -d= -f2)"
echo "  当前主题: $(uci -q get luci.main.mediaurlbase 2>/dev/null || echo '未设置')"
echo "  MaoFan 目录: $([ -d /www/luci-static/maofan ] && echo '✅ 已编入' || echo '❌ 未编入')"
echo "  Vantage 菜单: $([ -f /usr/share/luci/menu.d/zz-luci-app-vantage.json ] && echo '仍在（旧固件）' || echo '无 ✅')"
echo

if [ -d /www/luci-static/maofan ]; then
  echo "======== A) v40 固件：直接激活 ========"
  if [ -x /etc/uci-defaults/99-zz-maofan ]; then
    sh /etc/uci-defaults/99-zz-maofan
  else
    uci -q set luci.themes.Maofan=/luci-static/maofan
    uci -q set luci.main.mediaurlbase=/luci-static/maofan
    uci -q commit luci
    # R3 低占用口径：主循环 10s / 历史 5min（上游默认 3s / 15min）
    uci -q set maofan.main.interval='10'
    uci -q set maofan.main.history_minutes='5'
    uci -q set maofan.main.wallpaper_mode='gradient'
    uci -q set maofan.main.update_check='0'
    uci -q commit maofan
    [ -f /etc/init.d/maofan-collector ] && {
      [ -x /etc/init.d/maofan-collector ] || chmod 755 /etc/init.d/maofan-collector 2>/dev/null || :
      [ -x /etc/init.d/maofan-collector ] && /etc/init.d/maofan-collector enable && /etc/init.d/maofan-collector restart
    }
    [ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd reload
    rm -f /tmp/luci-indexcache* 2>/dev/null
  fi
  echo "  ✅ mediaurlbase = $(uci -q get luci.main.mediaurlbase)"
  echo "  ✅ 采集频率 = $(uci -q get maofan.main.interval 2>/dev/null || echo '?')s / 历史 = $(uci -q get maofan.main.history_minutes 2>/dev/null || echo '?')min（R3 低占用口径）"
  echo "  ✅ 采集器进程: $(pidof ucode 2>/dev/null | head -1 || echo '（看 logread -e maofan）')"
  echo
  echo "  浏览器请 Ctrl+F5 / 无痕窗口（LuCI 用 ?v= 缓存旧 CSS）。"
  echo "  登录后左侧第一个「主页」= MaoFan 仪表盘；系统→系统→语言与界面 可手动切回 Bootstrap。"
else
  echo "======== B) 旧固件：官方一键安装（可立刻预览）========"
  echo "  国内加速："
  echo '  sh -c "$(curl -fsSL https://ghfast.top/https://raw.githubusercontent.com/huladabang/luci-theme-maofan/main/install.sh || wget -qO- https://ghfast.top/https://raw.githubusercontent.com/huladabang/luci-theme-maofan/main/install.sh)"'
  echo "  GitHub 直连：把上面地址里的 ghfast.top/ 前缀去掉即可。"
  echo "  装完脚本会自动切主题；若没切："
  echo "    uci set luci.main.mediaurlbase=/luci-static/maofan && uci commit luci"
  echo
  echo "  ⚠ 旧固件里 luci-app-vantage 仍占着 admin/dashboard，两套菜单文件并存；"
  echo "    若首页仍是错位那套，清缓存 + Ctrl+F5，仍不行就刷 v40 固件（Vantage 不编入）。"
  echo "  ⚠ 本固件是 apk 包管理，安装脚本会自动启用 apk 兼容；别加 --force-reinstall。"
  echo "  ⚠ 这是运行期安装，重刷固件会丢；要固化请上传 7581-40 包重新编译。"
fi
echo
echo "======== 验证 ========"
echo "  uci show luci.main ; uci show luci.themes ; uci show maofan.main"
echo "  logread -e maofan | tail -10 ; ps | grep '[m]aofan'"
echo
echo "======== 长期稳态（R3）========"
echo "  sh tools/长期稳态_现机自查.sh     # 只读，刷完当天 / 第 7 天各跑一次对比"
echo "  判读：free 的 available 不持续下降、/tmp 占用稳定、loadavg 长期 <1 即达标"
exit 0
