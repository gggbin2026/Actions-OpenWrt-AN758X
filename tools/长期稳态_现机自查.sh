#!/bin/sh
# ============================================================================
# 长期稳态_现机自查.sh —— v40-R3 / 2026-12-11 · SSH 整段粘贴
#
# 用途：验收「内存和 CPU 占用低，长时间使用不卡顿不死机」。
#   **纯只读**，不改任何 UCI、不重启服务、不写文件。
#   建议：刷完当天跑一次存着，第 3 天 / 第 7 天各跑一次对比。
#
# 判读口径（看趋势，别看某一秒的绝对值）：
#   · free 的 available 不持续下降  → 没有内存泄漏
#   · /tmp 占用稳定不爬升          → MaoFan history / 锁 / 缓存都有界
#   · loadavg 1 分钟长期 < 1       → 没有常驻 CPU 空转
#   · logread 里 miaplus 不刷屏     → R3 的 cron 幂等生效
#   · 采集器 1 个进程、没反复 respawn → 没有崩溃重启循环
# ============================================================================
set -u
echo "======== 长期稳态自查（只读） $(date '+%F %T') ========"
echo
echo "---- 1) 内存 ----"
free 2>/dev/null || cat /proc/meminfo | grep -E 'MemTotal|MemFree|MemAvailable|Buffers|Cached|SReclaimable'
echo "  SwapUsed: $(grep -i SwapTotal /proc/meminfo 2>/dev/null | tr -s ' ')"
echo
echo "---- 2) 负载 / 运行时长 ----"
echo "  uptime   : $(uptime 2>/dev/null)"
echo "  loadavg  : $(cat /proc/loadavg 2>/dev/null)"
echo "  判读：1 分钟 loadavg 长期 <1 即达标；光猫双核短时冲高属正常"
echo
echo "---- 3) 内存/CPU 占用前 12 进程 ----"
ps -o pid,ppid,stat,%cpu,%mem,rss,comm -A 2>/dev/null | sort -k4 -rn | head -13 \
  || ps w 2>/dev/null | head -13
echo
echo "---- 4) 文件系统（/tmp 是 tmpfs，占的就是 RAM）----"
df -h / /tmp /overlay 2>/dev/null
echo "  /tmp 里 MaoFan / 锁 / 缓存明细："
for f in /tmp/maofan-history.json /tmp/maofan-daily.json /tmp/maofan-nat.json \
         /tmp/maofan-nat.log /tmp/maofan-wallpapers.json /tmp/miaplus.nft \
         /tmp/miaplus.last.nft /tmp/factory-defaults.stamp; do
  [ -f "$f" ] && echo "    $(ls -l "$f" 2>/dev/null | awk '{print $5" B  "$9}')"
done
[ -d /tmp/maofan-nat.lock ] && echo "    ⚠ /tmp/maofan-nat.lock 目录仍在（mtime $(stat -c %y /tmp/maofan-nat.lock 2>/dev/null)）" \
  || echo "    ✅ NAT 检测锁无残留"
echo "  判读：history.json 应稳定在几十 KB 量级，不该逐日变大"
echo
echo "---- 5) MaoFan 采集器 ----"
echo "  interval        = $(uci -q get maofan.main.interval 2>/dev/null || echo '?') s（R3 目标 10）"
echo "  history_minutes = $(uci -q get maofan.main.history_minutes 2>/dev/null || echo '?') min（R3 目标 5）"
echo "  wallpaper_mode  = $(uci -q get maofan.main.wallpaper_mode 2>/dev/null || echo '?')（目标 gradient，不发外网请求）"
echo "  update_check    = $(uci -q get maofan.main.update_check 2>/dev/null || echo '?')（目标 0）"
echo "  mediaurlbase    = $(uci -q get luci.main.mediaurlbase 2>/dev/null || echo '?')"
echo "  init.d 可执行   = $([ -x /etc/init.d/maofan-collector ] && echo '✅' || echo '❌ 跑 sh tools/MaoFan_现机启用.sh 修')"
echo "  collector 进程  : $(ps w 2>/dev/null | grep '[c]ollector.uc' || echo '未命中（看下一行日志）')"
echo "  conntrack       : $(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null || echo '?') / max $(cat /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null || echo '?')"
echo "  nf_conntrack_acct = $(cat /proc/sys/net/netfilter/nf_conntrack_acct 2>/dev/null || echo '?')（1=采集器为单设备速率打开，属预期）"
echo
echo "---- 6) 物理接口协商速率（v41 补丁的数据源）----"
echo "  MaoFan 的『物理接口』面板读 /sys/class/net/<dev>/speed；"
echo "  AN7581 是 DSA，lan1~lan4 常不导出 → v41 起由 ethtool 补读。"
ET="$(command -v ethtool || true)"
[ -z "$ET" ] && for c in /usr/sbin/ethtool /usr/bin/ethtool /sbin/ethtool; do [ -x "$c" ] && ET="$c" && break; done
if [ -n "$ET" ]; then
  echo "  ethtool: $ET ✅"
  for d in /sys/class/net/*; do
    n="$(basename "$d")"
    case "$n" in lo|br-*|*.*|pppoe*|phy*|wlan*|ra*|wl*|ifb*|sit*) continue ;; esac
    sys="$(cat "$d/speed" 2>/dev/null || echo '-')"
    out="$("$ET" "$n" 2>/dev/null | tr '\n' ' ')"
    sp="$(printf '%s' "$out" | sed -n 's/.*Speed: \([0-9]*Mb\/s\).*/\1/p')"
    lk="$(printf '%s' "$out" | sed -n 's/.*Link detected: \([a-z]*\).*/\1/p')"
    echo "    $n  sysfs_speed=$sys  ethtool=${sp:-无}  link=${lk:-无}"
  done
  echo "  判读：ethtool 有 2500Mb/s / 1000Mb/s 而 sysfs=- → v41 补丁正是补这个缺口"
else
  echo "  ⚠ 没找到 ethtool：需重编 v41（config 里 ethtool-full=y）才有速率显示兜底"
fi
echo
echo "---- 7) 日志（确认没有刷屏 / 反复 respawn）----"
echo "  [maofan 最近 6 条]"; logread -e maofan 2>/dev/null | tail -6 | sed 's/^/    /'
echo "  [miaplus 最近 3 条]（R3 后应只有跨时间段才新增，不该每分钟一条）"
logread -e miaplus 2>/dev/null | tail -3 | sed 's/^/    /'
echo "  [OOM / 重启痕迹]"; logread 2>/dev/null | grep -iE 'out of memory|oom-kill|kernel panic|segfault' | tail -5 | sed 's/^/    /' \
  || echo "    无"
echo
echo "---- 8) 结论提示 ----"
echo "  对比第 7 天：available 不掉、/tmp 不涨、loadavg 平稳、采集器 1 个进程"
echo "             → 达标。任一持续恶化，把两次输出一起发来定位。"
echo "  想再省一点（可选，会牺牲功能，默认不改）："
echo "    /etc/init.d/homebox disable && /etc/init.d/homebox stop   # 关 :3300 内网测速"
echo "    /etc/init.d/fastnet  disable && /etc/init.d/fastnet  stop   # 关外网测速"
echo "    uci set maofan.main.auto_nat=0 && uci commit maofan      # 关 STUN NAT 探测（12h 一次，本来就很轻）"
echo "  ⚠ 别关 collector=0 —— 首页实时曲线与客户端速率会全空。"
exit 0
