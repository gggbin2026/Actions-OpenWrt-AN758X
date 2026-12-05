#!/bin/sh
# ================================================================
# STP_现机关闭.sh —— 已刷机、不想重编固件时，SSH 整段粘贴运行
#
# 作用：把所有桥的**生成树协议（802.1D STP）**明确关掉
#   · UCI   → network.<bridge>.stp=0（下次重启 / network reload 后仍保持）
#   · sysfs → /sys/class/net/<br>/bridge/stp_state=0（立即生效，不用重启、不断网）
#
# ⚠ 不碰 IGMP Snooping / Querier / DHCP Snooping / 组播端口参数：
#   这些都是用户明确要过的功能，与 STP 是两套独立机制，关 STP 不影响 IPTV。
# ⚠ 不执行 network reload / 不重启：避免刷机现场断网。
#   下次开机由 UCI 的 stp=0 保证；本次立即生效靠已写入的 sysfs。
#
# 幂等：值已是 0 就不写；可反复运行。
# ================================================================

log() { logger -t stp-off "$@" 2>/dev/null; printf '%s\n' "$@"; }

# 默认真机路径；离线验证可用 STP_SYSFS_ROOT 指向模拟目录（不影响真机行为）
SYSFS_ROOT="${STP_SYSFS_ROOT:-/sys/class/net}"

# ---------- 1) 诊断：先看当前有没有被开成 1 ------------------------
log "=== 关闭前诊断 ==="
FOUND=0
for s in $(uci -q show network 2>/dev/null \
           | sed -n 's/^network\.\([^.=]*\)=device$/\1/p'); do
  if [ "$(uci -q get "network.$s.type" 2>/dev/null)" = "bridge" ]; then
    CUR="$(uci -q get "network.$s.stp" 2>/dev/null)"
    log "  UCI network.$s.stp = ${CUR:-（未设置，默认 0）}"
    FOUND=1
  fi
done
# 旧式写法：config interface 'lan' 带 option type 'bridge'
if [ "$FOUND" = "0" ] && [ "$(uci -q get network.lan.type 2>/dev/null)" = "bridge" ]; then
  CUR="$(uci -q get network.lan.stp 2>/dev/null)"
  log "  UCI network.lan.stp = ${CUR:-（未设置，默认 0）}（旧式 bridge 段）"
fi
for f in "$SYSFS_ROOT"/*/bridge/stp_state; do
  [ -r "$f" ] || continue
  br="$(basename "$(dirname "$(dirname "$f")")")"
  log "  sysfs $br/bridge/stp_state = $(cat "$f" 2>/dev/null)"
done

# ---------- 2) UCI：所有 bridge 段显式写 stp=0 ---------------------
CHANGED=0
BRSEC=""
for s in $(uci -q show network 2>/dev/null \
           | sed -n 's/^network\.\([^.=]*\)=device$/\1/p'); do
  if [ "$(uci -q get "network.$s.type" 2>/dev/null)" = "bridge" ]; then
    BRSEC="$BRSEC $s"
  fi
done
if [ -z "$BRSEC" ] && [ "$(uci -q get network.lan.type 2>/dev/null)" = "bridge" ]; then
  BRSEC="lan"
fi
if [ -n "$BRSEC" ]; then
  for s in $BRSEC; do
    if [ "$(uci -q get "network.$s.stp" 2>/dev/null)" != "0" ]; then
      uci -q set "network.$s.stp=0" && CHANGED=1
    fi
  done
  [ "$CHANGED" = "1" ] && uci -q commit network
  log "=== UCI 已写入 stp=0：[$BRSEC]（改动 $CHANGED）==="
else
  log "=== 未找到 type=bridge 的 UCI 段，跳过 UCI（sysfs 仍会兜底）==="
fi

# ---------- 3) sysfs：立即生效，不 reload、不断网 ------------------
N=0
for f in "$SYSFS_ROOT"/*/bridge/stp_state; do
  [ -w "$f" ] || continue
  br="$(basename "$(dirname "$(dirname "$f")")")"
  CUR="$(cat "$f" 2>/dev/null)"
  if [ "$CUR" != "0" ]; then
    if echo 0 > "$f" 2>/dev/null; then
      log "  ✅ $br: stp_state $CUR -> 0"
      N=$((N + 1))
    else
      log "  ⚠ $br: stp_state 写入失败（只读 sysfs？），跳过"
    fi
  else
    log "  ✅ $br: stp_state 已是 0"
  fi
done
log "=== 完成：本次改写 $N 个桥；STP 已关闭 ==="

# ---------- 4) 复核 -------------------------------------------------
log "=== 复核 ==="
for s in $BRSEC; do
  log "  uci get network.$s.stp = $(uci -q get "network.$s.stp" 2>/dev/null)"
done
for f in "$SYSFS_ROOT"/*/bridge/stp_state; do
  [ -r "$f" ] || continue
  br="$(basename "$(dirname "$(dirname "$f")")")"
  log "  $br/bridge/stp_state = $(cat "$f" 2>/dev/null)"
done
log "提示：UCI 改动不 reload 即不中断网络；下次开机自动保持 stp=0。"
log "若以后在 LuCI 里看到「生成树协议」被勾选，重跑本脚本即可。"
exit 0
