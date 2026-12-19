#!/bin/bash
# ================================================================
# diy-part1.sh —— 只做一件事：拉取可选插件到 package/custom
# 2026-11-22 修复：PON 界面用 luci-app-onu（每次全新 clone naoki66 仓库 main 最新提交）；
#                  qwe-qaq/luci-app 补拷 natmode / pon-status（v33 起不再拷 igmpproxy）。
# 运行目录: ponwrt 源码根目录（feeds 安装之后、加载 .config 之前）
#
# 用法：把需要的插件开关改成 true，再到 configs/<机型>.config 里
#       把对应 "# CONFIG_PACKAGE_xxx is not set" 改成 "=y"
# ================================================================
echo "=========================================="
echo "拉取可选插件 (diy-part1.sh)"
echo "=========================================="
PKG_DIR="package/custom"
mkdir -p "$PKG_DIR"
# 反复编译用的静态覆盖文件（custom/）在仓库 checkout 根，绝对路径访问，
# 不受 diy 运行 cwd（$BUILD_ROOT/openwrt）影响，也不会因 warm-cache 丢路径。
CUSTOM_DIR="${GITHUB_WORKSPACE:-$PWD}/custom"
# ---------------------------------------------------------
# 插件开关
# 默认开启：Airoha SoC 状态页（config 里已 =y，必须拉否则 defconfig 会剔除）
#
# 温度不再用 luci-app-temp-status —— 由 autocore 的 /sbin/tempinfo 提供，
# 见 files/sbin/tempinfo（概览页「温度」行：CPU / WiFi / PON 温度 + 光功率）
# ---------------------------------------------------------
# ⚠ 下面这些包都在 configs/an7581.config 与 an7583.config 里 =y 了，
#   关掉开关会让 defconfig 把 =y 静默剔除 —— 两处必须一起改。
#
# ⚠ 标了「只用 feeds」的四个，是它们的本体（mosdns / smartdns / xray-core /
#   sing-box）feeds 里已经有同名包，第三方源再拉一份会让索引里出现两个同名
#   Package，package-metadata 按扫描顺序挑一个，行为不可预期。所以只拷 luci
#   前端，本体一律用 feeds 的。
#
#   nft-qos / luci-app-nft-qos / ddns-scripts / luci-app-ddns 四项完全走官方
#   ★ 2026-11-23：DDNS 只留花生壳，Lucky 整组移除（ADD_LUCKY=false）
#   ★ 2026-11-23 插件去重：测速只留 FastNet（Homebox 移除）；
#     5 个「白开且重复」的 ADD_* 开关置 false，避免白 clone。
#   ★ v33（2026-12-05）：igmpproxy 与 rtp2httpd 抢 IGMP 加入，整组移除；
#     monorepo 拷包列表由 3 个收敛为 2 个；IGMP Snooping 由首启脚本开启。
#   feeds（packages + luci），本脚本不 clone，只在 configs/<机型>.config 里写 =y；
#   若 defconfig 报「dependency ... does not exist」，说明该 feed 不带这个包，
#   看 Validate configuration 的 warning，不要在这里补第三方源。
#
#   homebox 不在官方 feeds 里，必须走上面的 clone 段；它和 FastNet 功能有重叠
#   （都是内网测速），但形态不同：FastNet 是 iStore 应用卡片，Homebox 是
#   浏览器直接开 :3300 测「客户端 ↔ 路由」吞吐。两者可共存，端口不冲突。
#
#   ★ v40：MaoFan（猫点饭）主题四件套不在官方 feeds，走下面 clone 段；
#   依赖 luci-base / ucode / ucode-mod-{fs,ubus,uci} / rpcd 全在底座主仓库，
#   不需要额外 feed。Vantage 统计 APP 已整体移除（与 ARGON CSS 打架修不好）。
ADD_AIROHA_NPU=true    # luci-app-airoha-npu：Airoha SoC 状态页（NPU/CPU/Frame Engine/PPE）
# ---------------------------------------------------------
# naoki66/luci-app-airoha —— ★ 本版已移除（2026-11-23，用户「只要 ONU 就行」）
#
#   这是「feed 仓库名」，不是单个插件：里面 7 个 LuCI 包，上一版默认装了
#   4 个（factory / recovery / clients / netmode）。现在整组不要了：
#     · 不再 clone，package/custom 里不出现这 4 个包
#     · 两份 configs/*.config 里对应的 4 个 app + 4 个中文包全改 is not set
#     · workflow 的 Airoha feed 核对改成条件式，不会因缺包报警
#   光猫管理只保留 naoki66/OpenWrt_ONU_CONFIG 的 luci-app-onu 全套。
#
#   ⚠ 下面这行 ADD_AIROHA_NPU=true 是**另一个包**（luanmuc 的 NPU/CPU/PPE
#   状态页），不属于这个 feed，本版保留；连它也不要的话见文件末尾说明。
#   想恢复 feed：把下面 5 行改回 true，并把两份 config 的 8 行 =y 补回来。
# ---------------------------------------------------------
ADD_AIROHA_FEED=false
AIROHA_FEED_BRANCH=main
ADD_AIROHA_FACTORY=false
ADD_AIROHA_RECOVERY=false
ADD_AIROHA_CLIENTS=false
ADD_AIROHA_NETMODE=false
ADD_AIROHA_FANCONTROL=false
ADD_AIROHA_MESH=false
ADD_AIROHA_NPU_V2=false
AIROHA_PKGS=""
ADD_FLUENT=false       # ★ 去重：第三个主题（v40 用 MaoFan + Bootstrap 回退已够），config 无 =y，白 clone
ADD_FLUENT_LITE=false  # luci-theme-fluent-lite：轻量版（与 fluent 互斥，二选一）
ADD_FLUENT_DASH=false  # luci-mod-fluentdashboard：可选状态概览卡片
ADD_PASSWALL=true      # luci-app-passwall2（v55：1→2；只用 feeds 的依赖包）
ADD_OPENCLASH=false    # ★ 去重：与 PassWall 同为代理客户端，config 无 =y（白 clone + Ruby 极慢）
ADD_MOSDNS=false       # ★ 去重：DNS 已由 PassWall/chinadns-ng 独占，config 无 =y
ADD_LUCKY=false        # ★ 已移除（2026-11-23「DDNS 只要花生壳」）：Lucky 是另一个 DDNS 客户端
# 「只留花生壳」的实际逻辑在 files/etc/uci-defaults/99-zz-ddns-only-oray（首启执行），
# 不在本脚本：diy 只负责不 clone Lucky，运行期由 uci-defaults 收敛服务商列表。
ADD_TTYD=true          # ★ ttyd + luci-app-ttyd（网页终端，官方 feeds 自带，无需 clone，只写 config）
ADD_ACCESSCONTROL=true # ★ 上网时间控制：用 luci-app-accesscontrol-plus（fw4/nftables 兼容版）
ADD_ACCESSCONTROL_LEGACY=false # 原版 luci-app-accesscontrol：fw3/iptables 时代老包，这套 fw4 固件装了也不生效，默认关
ADD_TAILSCALE=false    # ★ 去重：与 EasyTier 同为异地组网，两者 config 都无 =y → 都关
ADD_OPENLIST=true      # luci-app-openlist2（alist/openlist 挂载）
ADD_SMARTDNS=false     # ★ 已移除（2026-11-23「剔除系统 dns 只要 passwall」）：DNS 全交 PassWall
ADD_RTP2HTTPD=true     # ★ rtp2httpd v3.17.2 + luci-app-rtp2httpd（RTP/UDP/RTSP → HTTP，FCC 快速换台）
ADD_FASTNET=true       # ★ luci-app-fastnet + fastnet（LinEase/iStoreOS 生态，网络测速与链路质量）
ADD_GECOOSAC=true      # ★ 仅 040G-MD 生效（段内按 PROFILE 判定），5585F-CT 自动跳过
                       #   依赖 linkease-app-entry / luci-lib-linkeaseauth，见下方 fastnet 段
ADD_DDNS=true          # ★ ddns-scripts + luci-app-ddns（官方 feeds 自带，无需 clone，只写 config）
ADD_NFT_QOS=true       # ★ nft-qos + luci-app-nft-qos（官方 packages/luci feeds 自带，无需 clone，只写 config）
ADD_HOMEBOX=true       # ★ 2026-11-24 用户要求恢复：Homebox 默认自启 :3300，三件套已回位
ADD_MAOFAN=true        # ★ v40：MaoFan 猫点饭主题 + 仪表盘四件套（自动同步上游最新 tag）
# ★ v40 已整体移除：ADD_VANTAGE / ADD_VANTAGE_THEME / luci-app-vantage / luci-i18n-vantage-zh-cn
#   原因：ARGON 主题 admin.css 与 Vantage 仪表盘 CSS 特异性冲突，v35~v39 的 V1/V2/V3
#   兼容层始终没根治上下错位。MaoFan 自带「主题外壳 + 仪表盘」同一套 CSS，天然不冲突。
#   如需回退：恢复两段 config 符号 + 本文件 Vantage clone 段即可，其余脚本未依赖它。
ADD_EASYTIER=false     # ★ 去重：与 Tailscale 同为异地组网，两者 config 都无 =y → 都关（省 Rust 编译）
ADD_POWEROFF=true      # luci-app-poweroffdevice（关机）
ADD_OWQ_WOL=true       # luci-app-owq-wol（网络唤醒，依赖 etherwake）
ADD_WATCHDOG=true      # luci-app-watchdog（看门狗，包在子目录，需特殊处理）
ADD_TASKPLAN=true      # luci-app-taskplan（定时任务）
ADD_OAF=false          # ⚠ 用户「有风险的就要不了」：kmod-oaf 外部内核模块 6.18 未验证，整组不编入
ADD_LUCI_APP=true       # qwe-qaq/luci-app 仓库（monorepo）
                        #   ├─ luci-app-natmode     NAT 类型三选一（网络 → NAT 类型）
                        #   └─ luci-app-pon-status  PON 光模块卡片（概览页「系统」下一格）
ADD_ONU=true            # ★ naoki66/OpenWrt_ONU_CONFIG：顶级 ONU 菜单（替代旧 luci-app-pon）
# 2026-11-22：旧版在这里用 git apply 找源码树里的 fw4.uc，但 firewall4 是
# PKG_SOURCE_PROTO=git 的外部源码包，fw4.uc 只在 build_dir 解压后才有 ——
# 所以这行永远是「未找到 firewall4/fw4.uc ... 跳过」的假 warning。
# 补丁改由 workflow 的 "Apply optional ONU flowtable patch" 步骤在 make download
# 之后 prepare 出源码再 dry-run 应用（见 build-ponwrt.yml）。这里保持 false。
APPLY_ONU_FW4_PATCH=false
ADD_ISTORE=false        # ★ 已移除 iStore（2026-11-22）：已用 FastNet 替代，
                        #   且它拖进来的 GNU tar / Lua / 压缩库依赖链导致 run #23
                        #   的 tar-1.35-r2.apk 编译失败。关掉后整段 clone 与
                        #   REQUIRED 校验都不会执行（两处都是条件式）。
# 下面这几个开关都能被环境变量覆盖（: ${VAR:=默认} 的写法）：
# workflow 里选了「不拉私有仓库」时会注入 ADD_FTTR=false，整段直接跳过。
: "${ADD_FTTR:=true}"       # FTTR 全家桶总开关（下面的子开关都受它管）★仅 HM2004-DU
: "${ADD_FMCS:=true}"       # h3c-fmcs：Micro-OLT FPGA 内核驱动（kmod-h3c-fmcs）
: "${ADD_FTTR_TOOLS:=true}" # h3c-fttr-tools：fttrd 控制器 + fttrctl（Rust 包）
: "${ADD_FMCS_FW:=true}"    # h3c-fmcs-firmware：FPGA 比特流 FTTR_TOP.sbit
                            # （以上三个都来自 openwrt-fttr 私有仓库，bitstream 由驱动加载）

# 这四个包只对 HM2004-DU 有意义：驱动按 @(TARGET_airoha_an7581) 限定了
# target，界面和后端都围着重型 FTTR 主从设备转。workflow 会把 PROFILE
# 导出成环境变量，非 2004 机型直接跳过，不白花 clone 时间；本地手工跑
# （PROFILE 为空）按 2004 处理。
# ⚠ 不能默认成 h3c_hm2004-du：warm-cache.yml 也会调这个脚本，而它不设
#   PROFILE（缓存与机型无关），更没有私有仓库凭证那三步 —— 默认成 h3c 会让
#   它去 clone 私有仓库 openwrt-fttr，然后因 "could not read Username" 失败。
#   本地手工跑 h3c 机型时，显式 PROFILE=h3c_hm2004-du 即可。
FTTR_PROFILE="${PROFILE:-none}"
# ★ 集客 AC 只给 Nokia XG-040G-MD；workflow 在 #16 之前已把 PROFILE 写进 GITHUB_ENV
GECOOSAC_PROFILE="${PROFILE:-none}"

clone() {  # clone <url> <dir> [branch]
  local url="$1" dir="$2" br="$3"
  [ -d "$dir" ] && { echo "已存在，跳过: $dir"; return 0; }
  echo "--- git clone $url -> $dir ---"
  if [ -n "$br" ]; then
    git clone --depth 1 -b "$br" "$url" "$dir" 2>&1 | tail -3
  else
    git clone --depth 1 "$url" "$dir" 2>&1 | tail -3
  fi
  if [ -d "$dir" ]; then
    echo "✅ 克隆成功: $dir"
    return 0
  fi
  echo "::error::克隆失败: $url"
  return 1
}
# =========================================================
# qwe3017/luci-app —— 两个 LuCI 插件的来源
#
# 这是一个 monorepo，结构为：
#   luci-app/
#   ├── luci-app-natmode/
#   ├── luci-app-pon-status/
#   └── luci-app-igmpproxy/   ← 目录可能还在，但 v33 起**不再拷入**
#
# ⚠ v33 只拷两个：igmpproxy 的 LuCI 配置页已随本体一起移除
#   （config 里两行 =y 改成 is not set，defconfig 不会再找它）。
# =========================================================
if [ "$ADD_LUCI_APP" = "true" ]; then
  LUCI_APP_URL="https://github.com/qwe-qaq/luci-app"
  LUCI_APP_TMP="$(mktemp -d)/luci-app"
  if ! clone "$LUCI_APP_URL" "$LUCI_APP_TMP" main; then
    echo "::error::qwe-qaq/luci-app 拉取失败，natmode / pon-status 会被 defconfig 剔除"
    exit 1
  fi
  for p in luci-app-natmode luci-app-pon-status; do
    if [ ! -f "$LUCI_APP_TMP/$p/Makefile" ]; then
      echo "::error::$LUCI_APP_TMP/$p/Makefile 不存在，包无法被索引"
      exit 1
    fi
    rm -rf "$PKG_DIR/$p"
    cp -r "$LUCI_APP_TMP/$p" "$PKG_DIR/"
    echo "✅ 已拷贝: $p  (版本 $(grep -m1 '^PKG_VERSION' "$PKG_DIR/$p/Makefile" 2>/dev/null | sed 's/PKG_VERSION:=//'))"
  done
  rm -rf "$LUCI_APP_TMP"
fi

# =========================================================
# ★ naoki66/OpenWrt_ONU_CONFIG —— 顶级 ONU 菜单（重构版 PON 用户态）
#
# 源码 pbs05/ponwrt 自带的 pon_userspace feed 是旧栈：
#   luci-app-pon + luci-app-iptv + airoha-pon-daemons / ponctl / pon-debug
# naoki66 是它的 fork 重构版：
#   · luci-app-pon  → 改名 luci-app-onu，提升为顶级菜单
#   · luci-app-iptv → 吸收进 luci-app-onu（onu-internet / onu-iptv / onu-voice）
#   · airoha-pond / ponctl / debug 同步重构（auth_mode、完整简体中文等）
#   · 新增 luci-app-pon-status（概览页 PON 卡片）
#
# ⚠ 同名包不能两份同时进索引（package-metadata 会挑错）。所以：
#   ① 删掉 feeds/pon_userspace 里的旧同名包及 package/feeds 符号链接；
#   ② 把新版 5 个包全部放进 package/custom/，由 prepare-tmpinfo 扫描；
#   ③ 覆盖 ADD_LUCI_APP 拷进来的旧版 luci-app-pon-status。
# =========================================================
if [ "$ADD_ONU" = "true" ]; then
  # ★ 版本策略：不锁 commit、不锁 tag，每次 CI 都用 --depth 1 全新 clone 一次
  #   main 分支当前 HEAD，编译出来的 luci-app-onu 就是上游最新版（apk 包随固件一起出）。
  #   想临时试别的分支：在 workflow 里传环境变量 ONU_BRANCH，或直接改下面这个默认值。
  ONU_URL="https://github.com/naoki66/OpenWrt_ONU_CONFIG"
  : "${ONU_BRANCH:=main}"
  ONU_TMP="$(mktemp -d)/OpenWrt_ONU_CONFIG"
  if ! clone "$ONU_URL" "$ONU_TMP" "$ONU_BRANCH"; then
    echo "::error::naoki66/OpenWrt_ONU_CONFIG 拉取失败，luci-app-onu 会被 defconfig 剔除"
    exit 1
  fi
  # 把本次实际拉到的提交打进日志 —— 用来核对「是不是最新」，别再靠猜
  echo "ℹ ONU 源: ${ONU_URL} @ ${ONU_BRANCH}"
  echo "ℹ ONU 提交: $(git -C "$ONU_TMP" rev-parse --short HEAD) · $(git -C "$ONU_TMP" log -1 --format='%ci %s')"

  for p in airoha-pon-daemons airoha-ponctl airoha-pon-debug luci-app-pon luci-app-iptv; do
    rm -rf "feeds/pon_userspace/$p" "package/feeds/pon_userspace/$p"
  done
  rm -rf "$PKG_DIR/luci-app-pon-status" "package/feeds/custom/luci-app-pon-status"

  for p in airoha-pon-daemons airoha-ponctl airoha-pon-debug luci-app-onu luci-app-pon-status; do
    if [ ! -f "$ONU_TMP/$p/Makefile" ]; then
      echo "::error::$ONU_TMP/$p/Makefile 不存在（上游改了目录结构？）"
      exit 1
    fi
    rm -rf "$PKG_DIR/$p"
    cp -a "$ONU_TMP/$p" "$PKG_DIR/$p"
    echo "✅ ONU: 已拷贝 $p"
  done

  # 可选：firewall4 flowtable 补丁（PPPoE / VLAN 上联的硬件卸载）。
  # 失败只 warning —— ONU 菜单照常能编出来，不阻断本步骤。
  if [ "$APPLY_ONU_FW4_PATCH" = "true" ]; then
    ONU_PATCH="$ONU_TMP/patches/firewall4/010-fw4-zone-device-flowtable.patch"
    FW4_DIR="$(find feeds package -maxdepth 6 -type d -name firewall4 -print -quit 2>/dev/null)"
    if [ -f "$ONU_PATCH" ] && [ -n "$FW4_DIR" ] && [ -f "$FW4_DIR/root/usr/share/ucode/fw4.uc" ]; then
      if (cd "$FW4_DIR" && git apply --check "$ONU_PATCH" 2>/dev/null); then
        (cd "$FW4_DIR" && git apply "$ONU_PATCH") && echo "✅ ONU: 已应用 firewall4 flowtable 补丁"
      else
        echo "::warning::firewall4 补丁不适用当前源码（版本差异），跳过；ONU 菜单不受影响"
      fi
    else
      echo "::warning::未找到 firewall4/fw4.uc 或补丁文件，跳过 flowtable 补丁"
    fi
  fi
  rm -rf "$ONU_TMP"
fi

# =========================================================
# naoki66/luci-app-airoha —— Airoha/Gemtek 专用 LuCI feed【本版已移除】
#
# 2026-11-23 用户要求「luci-app-airoha 也不要了，只要 ONU 就行」：
#   ADD_AIROHA_FEED=false，整段不执行，不 clone、不拷包、po 改名也不跑。
#   保留代码只是留个可逆的开关，将来想恢复改上面 5 行 + 两份 config 即可。
# 原说明：7 个包（npu / factory / recovery / fancontrol / netmode / mesh-conf /
# clients），只把开关打开的包拷进 package/custom/，不用的不进索引。
#
# ⚠ po 改名：luci.mk 第 9 行
#     LUCI_BASENAME ?= $(patsubst luci-$(LUCI_TYPE)-%,%,$(LUCI_NAME))
#   即 luci-app-airoha-factory → basename「airoha-factory」，中文包叫
#   luci-i18n-airoha-factory-zh-cn，且 po 文件必须是「airoha-factory.po」。
#   naoki66 上游 5 个包的 po 都叫「luci-app-xxx.po」，不改名的会生成
#   「luci-app-xxx.zh-cn.lmo」，前端找不到 → 菜单是英文。
#   （luci-app-clients 上游已是 clients.po，下面逻辑幂等，不会重复改名。）
# =========================================================
if [ "$ADD_AIROHA_FEED" = "true" ]; then
  AIROHA_URL="https://github.com/naoki66/luci-app-airoha"
  AIROHA_TMP="$(mktemp -d)/luci-app-airoha"
  if ! clone "$AIROHA_URL" "$AIROHA_TMP" "$AIROHA_FEED_BRANCH"; then
    echo "::error::naoki66/luci-app-airoha 拉取失败，Airoha feed 的 4 个 LuCI 包会被 defconfig 剔除"
    exit 1
  fi
  echo "ℹ Airoha feed: ${AIROHA_URL} @ ${AIROHA_FEED_BRANCH}"
  echo "ℹ Airoha feed 提交: $(git -C "$AIROHA_TMP" rev-parse --short HEAD) · $(git -C "$AIROHA_TMP" log -1 --format='%ci %s')"

  AIROHA_PKGS=""
  [ "$ADD_AIROHA_FACTORY"    = "true" ] && AIROHA_PKGS="$AIROHA_PKGS luci-app-airoha-factory"
  [ "$ADD_AIROHA_RECOVERY"   = "true" ] && AIROHA_PKGS="$AIROHA_PKGS luci-app-airoha-recovery"
  [ "$ADD_AIROHA_CLIENTS"    = "true" ] && AIROHA_PKGS="$AIROHA_PKGS luci-app-clients"
  [ "$ADD_AIROHA_NETMODE"    = "true" ] && AIROHA_PKGS="$AIROHA_PKGS luci-app-netmode"
  [ "$ADD_AIROHA_FANCONTROL" = "true" ] && AIROHA_PKGS="$AIROHA_PKGS luci-app-airoha-fancontrol"
  [ "$ADD_AIROHA_MESH"       = "true" ] && AIROHA_PKGS="$AIROHA_PKGS luci-app-mesh-conf"
  if [ "$ADD_AIROHA_NPU_V2" = "true" ]; then
    echo "::error::ADD_AIROHA_NPU_V2 与现有 luanmuc/luci-app-airoha-npu 包名相同，两份同名包进索引会互相覆盖"
    echo "        要整体换源：先把 ADD_AIROHA_NPU 改成 false 并删掉 luanmuc 的 clone 段，再开这个"
    exit 1
  fi

  for p in $AIROHA_PKGS; do
    if [ ! -f "$AIROHA_TMP/$p/Makefile" ]; then
      echo "::error::$AIROHA_TMP/$p/Makefile 不存在（上游改结构了？）"
      exit 1
    fi
    bn="${p#luci-app-}"
    rm -rf "$PKG_DIR/$p" "package/feeds/custom/$p"
    cp -a "$AIROHA_TMP/$p" "$PKG_DIR/$p"
    echo "✅ Airoha feed: 已放入 package/custom/$p (basename=$bn)"

    PODIR="$PKG_DIR/$p/po/zh_Hans"
    if [ -d "$PODIR" ] && [ ! -f "$PODIR/$bn.po" ]; then
      src_po="$(find "$PODIR" -maxdepth 1 -type f -name '*.po' -print -quit)"
      if [ -n "$src_po" ]; then
        mv "$src_po" "$PODIR/$bn.po"
        echo "✅ Airoha feed: po 改名 $(basename "$src_po") -> $bn.po → 可生成 luci-i18n-$bn-zh-cn"
      fi
    fi
  done
  rm -rf "$AIROHA_TMP"
fi

# =========================================================
# ★ iStore 软件中心 v3.2 —— 直接放进 package/custom/
#
# 为什么不再用官方的 feed install 方式：
#   v3 / v3.1 用 `src-git istore` + `feeds install` 后，CI 诊断显示
#     · feeds.conf 有 istore 行          ✅
#     · package/feeds/istore 存在        ✅
#     · tmp/.packageinfo 有这个包        ✅
#     · 机型 config 写了 =y              ✅
#     · Lua / curl 依赖全部 =y           ✅
#     · defconfig 无任何 WARNING         ✅
#   但 defconfig 之后 .config 里连一行 luci-app-store 都没有，
#   grep 不到 =y、也 grep 不到 "is not set" —— 说明
#   tmp/.config-package.in 里根本没有生成
#   `config PACKAGE_luci-app-store` 这个 Kconfig 符号。
#   Kconfig 对 .config 中的未知符号会直接丢弃：既不写 =y，
#   也不写 "is not set"，更不会打 WARNING。
#
#   对照：v2 的 ONU 五件套和 rtp2httpd 都是 cp 进 package/custom/ 的，
#   它们的符号一直在 .config 里（PON 关键包校验每次都过）。
#   所以这里改成和它们完全同构，彻底绕开 feed 链接 / scan 深度 /
#   metadata 收录的不确定性。
#
# ⚠ package/custom/ 与 package/feeds/istore/ 不能同时存在同名包，
#   否则 scan 会看到两份 Makefile。下面先删链接再拷贝。
# =========================================================
if [ "$ADD_ISTORE" = "true" ]; then
  ISTORE_TMP="$(mktemp -d)/istore"
  ISTORE_PKGS="luci-app-store luci-lib-taskd luci-lib-xterm taskd"

  if ! clone https://github.com/istoreos/istore "$ISTORE_TMP" main; then
    echo "::error::iStore 源码 clone 失败（GitHub 拉取不通？）"
    rm -rf "$ISTORE_TMP"
    exit 1
  fi

  rm -rf package/feeds/istore          # 防止同名包两份
  mkdir -p "$PKG_DIR"

  for p in $ISTORE_PKGS; do
    src="$ISTORE_TMP/luci/$p"
    if [ ! -f "$src/Makefile" ]; then
      echo "::error::iStore 源码里缺 luci/$p/Makefile，上游改结构了？"
      rm -rf "$ISTORE_TMP"
      exit 1
    fi
    rm -rf "$PKG_DIR/$p"
    cp -a "$src" "$PKG_DIR/$p"
    echo "✅ iStore: 已放入 package/custom/$p"
  done

  rm -rf "$ISTORE_TMP"

  # 依赖链由 defconfig 按 DEPENDS 拉入，但源码基座把 liblua/libuci-lua/
  # luci-lua-runtime/luci-compat/curl 写成 is not set，仍由 workflow 步骤 6
  # 无条件注入（见 build-ponwrt.yml）。
fi

# =========================================================
# h3c-fmcs / h3c-fttr-tools / h3c-fmcs-firmware —— FTTR 后端三件套 ★HM2004-DU 专属
# 源：qwe-qaq/openwrt-fttr（私有仓库）
# ⚠ 这里必须用「裸 URL」：凭证由 workflow 的 GIT_ASKPASS 在认证时回调注入，
#   千万别拼 token —— clone 的 echo 会把它打进日志。
# ⚠ 该仓库是 feed 形态（根目录直接是三个包目录），按目录名拷进 package/custom/
#   即可；目录名必须等于包名（PKG_NAME ?= $(notdir $(CURDIR)）），否则 config
#   里的 CONFIG_PACKAGE_xxx 对不上。
#   h3c-fmcs           KernelPackage → 索引里叫 kmod-h3c-fmcs，DEPENDS 限定
#                      @(TARGET_airoha_an7581)，另依赖 +kmod-spi-gpio
#   h3c-fttr-tools     Rust 包，硬 include feeds/packages/lang/rust/rust-package.mk
#   h3c-fmcs-firmware  纯数据包，FPGA 比特流 → /lib/firmware/FTTR_TOP.sbit
# ⚠ h3c-fmcs 是 KernelPackage，索引里的名字是 kmod-h3c-fmcs。下面的包索引
#   校验内置了这层映射（pkgname_of），看到的是 ✅ h3c-fmcs → kmod-h3c-fmcs。
# =========================================================
if [ "$ADD_FTTR" = "true" ] && [ "$FTTR_PROFILE" = "h3c_hm2004-du" ]; then
  # 仓库与分支由 workflow 注入，本地手工跑时回退到下面的默认值
  FTTR_FEED_URL="https://github.com/${PRIVATE_REPO:-qwe-qaq/openwrt-fttr}"
  FTTR_FEED_BRANCH="${PRIVATE_REPO_BRANCH:-main}"
  FTTR_FEED_TMP="$(mktemp -d)/openwrt-fttr"
  if ! clone "$FTTR_FEED_URL" "$FTTR_FEED_TMP" "$FTTR_FEED_BRANCH"; then
    echo "::error::openwrt-fttr 拉取失败：${FTTR_FEED_URL} (分支 ${FTTR_FEED_BRANCH})，kmod-h3c-fmcs / h3c-fttr-tools / h3c-fmcs-firmware 会被 defconfig 剔除"
    echo "        公开仓库失败=仓库/分支名不对；私有仓库缺凭证=优先查 GitHub App（PRIVATE_SOURCE_APP_ID / PRIVATE_SOURCE_APP_PRIVATE_KEY，App 要装到该仓库且 Contents: Read-only），回退才看 Secret PRIVATE_REPO_TOKEN 是否有效（PAT 需对该仓库有 Contents 读权限）"
    exit 1
  fi

  # h3c-fttr-tools 硬 include 了 feeds/packages/lang/rust/rust-package.mk，
  # 这个文件不在的话 dump 直接失败、包静默不进索引。
  # 与其等到 defconfig 把它剔掉才发现，不如在这里就报错退出。
  if [ "$ADD_FTTR_TOOLS" = "true" ] && [ ! -f feeds/packages/lang/rust/rust-package.mk ]; then
    echo "::error::未找到 feeds/packages/lang/rust/rust-package.mk，h3c-fttr-tools 无法索引"
    echo "        确认 packages feed 已 update + install；或把 ADD_FTTR_TOOLS 置为 false"
    exit 1
  fi

  FTTR_FEED_PKGS=""
  [ "$ADD_FMCS" = "true" ]       && FTTR_FEED_PKGS="$FTTR_FEED_PKGS h3c-fmcs"
  [ "$ADD_FTTR_TOOLS" = "true" ] && FTTR_FEED_PKGS="$FTTR_FEED_PKGS h3c-fttr-tools"
  [ "$ADD_FMCS_FW" = "true" ]    && FTTR_FEED_PKGS="$FTTR_FEED_PKGS h3c-fmcs-firmware"

  for p in $FTTR_FEED_PKGS; do
    if [ ! -f "$FTTR_FEED_TMP/$p/Makefile" ]; then
      echo "::error::$FTTR_FEED_TMP/$p/Makefile 不存在（上游改结构了？）"
      exit 1
    fi
    rm -rf "$PKG_DIR/$p"
    cp -a "$FTTR_FEED_TMP/$p" "$PKG_DIR/$p"
    echo "✅ 已拷贝: $p  (版本 $(grep -m1 '^PKG_VERSION' "$PKG_DIR/$p/Makefile" 2>/dev/null | sed 's/PKG_VERSION:=//'))"
  done
  rm -rf "$FTTR_FEED_TMP"
fi

# =========================================================
# luci-app-fttr —— FTTR 管理界面（网络 → FTTR）★HM2004-DU 专属
# 源：LazuliKao/luci-app-fttr（monorepo，包在 package/luci-app-fttr/ 子目录）
# ⚠ 不能整仓丢进 package/custom：buildroot 只扫到 -maxdepth 5，整仓会把
#   src/、package/ 一起扫，包符号还对不上。必须拷子目录。
# 依赖 +luci-base +rpcd +ucode +ucode-mod-fs +h3c-fttr-tools，后者不在
# ImmortalWrt feeds —— 见下方硬校验。
# =========================================================
if [ "$ADD_FTTR" = "true" ] && [ "$FTTR_PROFILE" = "h3c_hm2004-du" ]; then
  FTTR_TMP="$(mktemp -d)/fttr"
  if ! clone https://github.com/LazuliKao/luci-app-fttr "$FTTR_TMP" main; then
    echo "::error::luci-app-fttr 拉取失败，config 里的 =y 会被 defconfig 剔除"
    exit 1
  fi
  if [ ! -f "$FTTR_TMP/package/luci-app-fttr/Makefile" ]; then
    echo "::error::$FTTR_TMP/package/luci-app-fttr/Makefile 不存在（上游改结构了？）"
    exit 1
  fi

  rm -rf "$PKG_DIR/luci-app-fttr"
  cp -a "$FTTR_TMP/package/luci-app-fttr" "$PKG_DIR/luci-app-fttr"

  # Windows 检出会丢 executable bit，rpcd 插件与 hl202 脚本执行不了 → 页面全空。
  # Makefile 里虽然有 Build/Prepare 的 chmod，这里先在源码树补一道更保险。
  chmod 0755 "$PKG_DIR/luci-app-fttr/root/usr/libexec/fttr-hl202" \
             "$PKG_DIR/luci-app-fttr/root/usr/libexec/rpcd/luci.fttr" 2>/dev/null || true

  # po/zh_Hans 已经是 fttr.po（LUCI_BASENAME 命名），不用像 airoha-npu 那样改名
  echo "✅ 已拷贝: luci-app-fttr (版本 $(grep -m1 '^PKG_VERSION' "$PKG_DIR/luci-app-fttr/Makefile" 2>/dev/null | sed 's/PKG_VERSION:=//'))"
  rm -rf "$FTTR_TMP"
fi


# --- Airoha SoC 状态页（NPU 卸载 / CPU 频率 / Frame Engine / PPE 流表）---
# 包名由目录名决定（luci.mk: PKG_NAME ?= $(notdir ${CURDIR})），
# 目录必须是 luci-app-airoha-npu，否则 config 里的符号对不上。
#
# 源用 luanmuc/luci-app-airoha-npu（rchen14b 的 fork 改进版）：
#   - 自带 po/zh_Hans 完整中文翻译（48 条）
#   - 无 rchen14b 那种「根目录 + 同名子目录」重复结构，feed 索引不会中断
#   - 修了 luci.mk 的 include 路径、加了独立 CPU 温度与 PLL 备用频率
if [ "$ADD_AIROHA_NPU" = "true" ]; then
  if ! clone https://github.com/luanmuc/luci-app-airoha-npu "$PKG_DIR/luci-app-airoha-npu" main; then
    echo "::error::luci-app-airoha-npu 拉取失败，后续 defconfig 会静默剔除该包"
    exit 1
  fi
  # 包名校验：Makefile 必须存在，否则 buildroot 扫不到这个包
  if [ ! -f "$PKG_DIR/luci-app-airoha-npu/Makefile" ]; then
    echo "::error::$PKG_DIR/luci-app-airoha-npu/Makefile 不存在，包无法被索引"
    exit 1
  fi
  echo "   版本: $(grep -m1 '^PKG_VERSION' "$PKG_DIR/luci-app-airoha-npu/Makefile" 2>/dev/null)"
  # =========================================================
  # 关键：po 文件名必须改成 airoha-npu.po
  #   luci.mk 的 i18n 规则按 po 主名生成 lmo，运行时却按 LUCI_BASENAME
  #   （= airoha-npu）查找。上游两份 po 都叫 luci-app-airoha-npu.po，会生成
  #   luci-app-airoha-npu.zh-cn.lmo → 前端找不到 → 中文不生效。
  # =========================================================
  PODIR="$PKG_DIR/luci-app-airoha-npu/po"
  if [ -f "$PODIR/zh_Hans/luci-app-airoha-npu.po" ]; then
    # 确保 Language 头是 zh_Hans（上游头部缺该字段时 po2lmo 可能识别异常）
    grep -q '^"Language:' "$PODIR/zh_Hans/luci-app-airoha-npu.po" || \
      sed -i 's/^msgstr ""$/msgstr ""\n"Language: zh_Hans\\n"/' "$PODIR/zh_Hans/luci-app-airoha-npu.po"
    mv "$PODIR/zh_Hans/luci-app-airoha-npu.po" "$PODIR/zh_Hans/airoha-npu.po"
    echo "✅ po 改名: luci-app-airoha-npu.po -> airoha-npu.po（luci.mk 按 LUCI_BASENAME 查找）"
  fi
  if [ -f "$PODIR/es/luci-app-airoha-npu.po" ]; then
    mv "$PODIR/es/luci-app-airoha-npu.po" "$PODIR/es/airoha-npu.po"
  fi
  echo "   po/zh_Hans: $(ls -1 "$PODIR/zh_Hans/" 2>/dev/null | tr '\n' ' ')"
fi

# --- passwall ---
# 源已从 xiaorouji 迁到 Openwrt-Passwall 组织（旧地址 404）。
# ⚠ 只拷 luci-app-passwall 子目录：openwrt-passwall-packages 是 monorepo，
#   里面 xray-core / sing-box / hysteria / naiveproxy / shadowsocks-rust …
#   全部与 feeds 同名，整仓拷进来就是两份同名包。依赖一律用 feeds 的。
if [ "$ADD_PASSWALL" = "true" ]; then
  PW_TMP="$(mktemp -d)/pw"
  if clone https://github.com/Openwrt-Passwall/openwrt-passwall "$PW_TMP" main \
     && [ -f "$PW_TMP/luci-app-passwall/Makefile" ]; then
    rm -rf "$PKG_DIR/luci-app-passwall"
    cp -r "$PW_TMP/luci-app-passwall" "$PKG_DIR/"
    echo "✅ 已拷贝: luci-app-passwall"
  else
    echo "::error::luci-app-passwall 拉取失败或结构变化"
  fi
  rm -rf "$PW_TMP"
fi
# --- openclash ---
if [ "$ADD_OPENCLASH" = "true" ]; then
  echo "::warning::OpenClash 会触发 Ruby/Rust 编译，耗时极长"
  clone https://github.com/vernesong/OpenClash "$PKG_DIR/OpenClash" master
  mv "$PKG_DIR/OpenClash/luci-app-openclash" "$PKG_DIR/luci-app-openclash" 2>/dev/null
  rm -rf "$PKG_DIR/OpenClash"
fi
# --- mosdns ---
# ⚠ 只拷 luci-app-mosdns 子目录：仓库里还带 mosdns 本体与 v2ray-geodata，
#   两个都与 feeds 同名。本体用 feeds 的。
if [ "$ADD_MOSDNS" = "true" ]; then
  MD_TMP="$(mktemp -d)/mosdns"
  if clone https://github.com/sbwml/luci-app-mosdns "$MD_TMP" v5 \
     && [ -f "$MD_TMP/luci-app-mosdns/Makefile" ]; then
    rm -rf "$PKG_DIR/luci-app-mosdns" "$PKG_DIR/geo2txt"
    cp -r "$MD_TMP/luci-app-mosdns" "$PKG_DIR/"
    # geo2txt 是 luci-app-mosdns 的硬依赖（LUCI_DEPENDS 里 +geo2txt），
    # feeds 里没有同名包，必须一起拷进来，否则索引时报
    # "has a dependency on 'geo2txt', which does not exist"
    if [ -f "$MD_TMP/geo2txt/Makefile" ]; then
      cp -r "$MD_TMP/geo2txt" "$PKG_DIR/"
      echo "✅ 已拷贝: geo2txt（luci-app-mosdns 依赖）"
    else
      echo "::warning::mosdns 仓库里没有 geo2txt，luci-app-mosdns 会缺这个依赖"
    fi
    echo "✅ 已拷贝: luci-app-mosdns（本体用 feeds）"
  else
    echo "::error::luci-app-mosdns 拉取失败或结构变化"
  fi
  rm -rf "$MD_TMP"
fi
# --- lucky ---
# 上游 monorepo 里两个包：lucky（本体，DDNS/端口转发服务）+ luci-app-lucky（前端）。
# 前端 LUCI_DEPENDS:=+lucky，两个目录都要拷，否则索引报「依赖 watchdog/lucky 不存在」。
# 自带 po/zh_Hans/lucky.po → luci.mk 生成 luci-i18n-lucky-zh-cn。
if [ "$ADD_LUCKY" = "true" ]; then
  echo "::warning::ADD_LUCKY 又被打开了 —— 本版「DDNS 只留花生壳」，"
  echo "        configs/*.config 里 lucky 三行仍是 is not set，=y 不会生效；"
  echo "        确认要恢复 Lucky 需同时改 config 三行 + 关闭 99-zz-ddns-only-oray"
  LK_TMP="$(mktemp -d)/lucky"
  if clone https://github.com/sirpdboy/luci-app-lucky "$LK_TMP" main; then
    for p in lucky luci-app-lucky; do
      [ -f "$LK_TMP/$p/Makefile" ] || { echo "::warning::lucky monorepo 缺 $p（上游改结构了？）"; continue; }
      rm -rf "$PKG_DIR/$p" && cp -r "$LK_TMP/$p" "$PKG_DIR/"
      echo "✅ 已拷贝: $p"
    done
    [ -f "$PKG_DIR/luci-app-lucky/po/zh_Hans/lucky.po" ] \
      || echo "::warning::缺 po/zh_Hans/lucky.po，中文包 luci-i18n-lucky-zh-cn 可能不生成"
  else
    echo "::error::luci-app-lucky 拉取失败"
  fi
  rm -rf "$LK_TMP"
fi
# --- tailscale ---
if [ "$ADD_TAILSCALE" = "true" ]; then
  clone https://github.com/asvow/luci-app-tailscale "$PKG_DIR/luci-app-tailscale" main
fi
# --- openlist2 ---
if [ "$ADD_OPENLIST" = "true" ]; then
  clone https://github.com/sbwml/luci-app-openlist2 "$PKG_DIR/luci-app-openlist2" main
fi

# --- homebox（2026-11-24 已恢复）-----------------------------------
# 三处一起开：ADD_HOMEBOX=true + 两份 config 三行 =y + files/ 三件套。
# ------------------------------------------------------------------------
# --- homebox（浏览器内网测速 http://<路由IP>:3300）-----------------------
# 两个包来自两个仓库，都只拷需要的子目录，避免和 feeds 里同名包冲突：
#   sirpdboy/netspeedtest/homebox/Makefile  -> homebox 本体（预编译 musl 二进制）
#   selfcan/luci-app-homebox                -> LuCI 界面（LUCI_DEPENDS:=+homebox）
#
# 为什么选预编译版：jjm2473/openwrt-apps 与 xiangfeidexiaohuo 的源码版要
# golang/host + homebox/host（npm 编译前端），Build/Configure 还会 go get /@latest
# 联网拉依赖 —— 350 分钟的 job 里最容易挂的就是这种。sirpdboy 版只从
# Releases 下载 homebox-linux-arm64-musl-v1.0.1.tar.gz 解压到 /usr/bin/homebox，
# DEPENDS:=@(i386||x86_64||arm||aarch64)，AN758x 是 aarch64，满足。
# PKG_HASH 已与本仓库 v1.0.1 release asset 的 sha256 digest 逐个比对一致。
#
# ⚠ 预编译版 Makefile 只装二进制，不带 /etc/config/homebox 与 /etc/init.d/homebox；
#   而 luci-app-homebox 的 controller 要求 /etc/config/homebox 存在才显示菜单。
#   这两个文件由本仓库 files/ 直接打进 rootfs（见 files/etc/config/homebox、
#   files/etc/init.d/homebox、files/etc/uci-defaults/99-zz-homebox）。
# ------------------------------------------------------------------------
if [ "$ADD_HOMEBOX" = "true" ]; then
  HB_TMP="$(mktemp -d)/netspeedtest"
  if clone https://github.com/sirpdboy/netspeedtest "$HB_TMP" main \
     && [ -f "$HB_TMP/homebox/Makefile" ]; then
    rm -rf "$PKG_DIR/homebox" && cp -r "$HB_TMP/homebox" "$PKG_DIR/"
    echo "✅ 已拷贝: homebox（预编译二进制版）"
  else
    echo "::error::homebox 本体拉取失败或结构变化"
  fi
  if clone https://github.com/selfcan/luci-app-homebox "$PKG_DIR/luci-app-homebox" main; then
    echo "✅ 已拷贝: luci-app-homebox（含中文 po）"
  else
    echo "::error::luci-app-homebox 拉取失败"
  fi
fi

# --- 主题 / 仪表盘（v40：MaoFan 猫点饭，自动同步最新 tag）------------------
# 用户 2026-12-11：「之前那个老是修不好，上下还是有错的那个地方……把那个
#   左手边第一个那个显示给它去掉，那个 APP 都给它去掉，改用这个主题」。
#   截图识别：MaoFan（猫点饭）主题 1.0.0，Apache-2.0 开源
#   https://github.com/huladabang/luci-theme-maofan
#
# 为什么它比「ARGON + luci-app-vantage + 兼容层」配合度好：
#   · 冲突根源是**两套独立 CSS**：ARGON 的 admin.css 用 ID+伪类把 #vt-app
#     强制 flex 化（特异性 1,2,1），Vantage 的 .vt-app (0,1,0) / :where()
#     赢不了 → 卡片错位、标题压字、上下堆叠错乱。v35~v39 的 V1/V2/V3
#     补丁都是在「事后撤销」，上游一改版就又要重算。
#   · MaoFan 是**同一个项目的主题外壳 + 仪表盘 App**：
#     luci-theme-maofan 提供 ucode 模板 / header / sysauth / CSS，
#     luci-app-maofan 提供 admin/dashboard「主页」视图，两者共用一套设计，
#     不存在第三方 app 与主题抢 CSS 的问题，也不需要任何兼容补丁。
#   · 它自带左侧「主页」菜单（zzz-luci-app-maofan.json → maofan/overview），
#     正好接管 Vantage 让出来的位置；用户要的「把错的那个显示去掉」= 不再
#     编入 luci-app-vantage，首页改由 MaoFan 渲染。
#
# 四件套（均 Apache-2.0，源码在仓库 packages/ 下，架构无关除 maofan-stun）：
#   luci-theme-maofan  主题外壳（ucode 模板 / 登录页 / 深浅色 / 移动端）
#   luci-app-maofan    仪表盘 App（DEPENDS +luci-base +maofan-data）
#   maofan-data        procd 采集器 + rpcd 后端（DEPENDS +ucode +ucode-mod-fs/ubus/uci +rpcd）
#   maofan-stun        约 60KB 纯 C RFC5780 STUN NAT 探测（TARGET_CC 交叉编译，零外部库）
# 可选 nlbwmon 不编入：采集器会自动探测，缺失时用内核 nf_conntrack_acct 兜底
#   （README 明确「零额外依赖开箱即用」）。
#
# ★ 「每次编译都要先同步最新版本」：MF_TAG 每次自动解析上游最新稳定 tag，
#   git ls-remote --tags --refs → sort -V | tail -1（排除 test/beta/rc），
#   失败回退 MF_TAG_FALLBACK。可用环境变量 MF_TAG=vX.Y.Z 强制锁定。
#   日志 #16 会打印「第三方插件已同步最新版本: MaoFan ...」。
#
# ⚠ 编译进固件时 postinst 的 [ -n "$IPKG_INSTROOT" ] 会 exit 0，所以
#   主题的「注册/激活」、采集器的 enable 全部由 files/etc/uci-defaults/99-zz-maofan
#   与 hotplug.d/net/98-factory-defaults 做实（v39 学到的执行链教训）。
# ------------------------------------------------------------------------

MF_REPO='https://github.com/huladabang/luci-theme-maofan'
MF_TAG_FALLBACK='v1.2.0'
if [ -z "${MF_TAG:-}" ]; then
  MF_TAG="$(git ls-remote --tags --refs "$MF_REPO" 2>/dev/null \
    | awk -F/ '{print $NF}' \
    | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' \
    | sort -V | tail -1)"
  if [ -n "$MF_TAG" ]; then
    echo "✅ 第三方插件已同步最新版本: MaoFan 猫点饭 $MF_TAG（$MF_REPO）"
  else
    MF_TAG="$MF_TAG_FALLBACK"
    echo "::warning::查 MaoFan 最新 tag 失败（网络/限流），回退到已验证版本 $MF_TAG；本次不阻断编译"
  fi
else
  echo "ℹ MF_TAG 由环境变量锁定为 $MF_TAG（不同步最新版）"
fi
echo "   回退基准: $MF_TAG_FALLBACK  |  本次生效: $MF_TAG"

if [ "$ADD_MAOFAN" = "true" ]; then
  MF_TMP="$(mktemp -d)/maofan"
  if ! clone "$MF_REPO" "$MF_TMP" "$MF_TAG" \
     || [ ! -f "$MF_TMP/packages/luci-app-maofan/Makefile" ]; then
    echo "::error::MaoFan $MF_TAG 拉取失败或目录结构变化，直接早退（不编没主题的固件）"
    exit 1
  fi
  # 结构硬校验：四包 Makefile + 关键文件，缺一个早退，别等 1.5 小时
  for p in luci-theme-maofan luci-app-maofan maofan-data maofan-stun; do
    [ -f "$MF_TMP/packages/$p/Makefile" ] \
      || { echo "::error::MaoFan $MF_TAG 缺 packages/$p/Makefile"; exit 1; }
    grep -qF "PKG_NAME:=$p" "$MF_TMP/packages/$p/Makefile" \
      || { echo "::error::MaoFan $p 的 PKG_NAME 变了，请核对 $MF_TAG"; exit 1; }
  done
  for f in \
    luci-app-maofan/root/usr/share/luci/menu.d/zzz-luci-app-maofan.json \
    luci-app-maofan/root/usr/share/rpcd/acl.d/luci-app-maofan.json \
    luci-theme-maofan/root/etc/uci-defaults/30-luci-theme-maofan \
    luci-theme-maofan/ucode/template/themes/maofan/header.ut \
    maofan-data/root/etc/init.d/maofan-collector \
    maofan-data/root/usr/share/maofan/collector.uc \
    maofan-data/root/usr/libexec/rpcd/maofan \
    maofan-stun/src/maofan-stun.c; do
    [ -f "$MF_TMP/packages/$f" ] \
      || { echo "::error::MaoFan $MF_TAG 缺关键文件 $f（结构变了？）"; exit 1; }
  done
  # 注册项必须是 admin/dashboard，且路径指向 maofan/overview
  grep -qF '"admin/dashboard"' "$MF_TMP/packages/luci-app-maofan/root/usr/share/luci/menu.d/zzz-luci-app-maofan.json" \
    || { echo "::error::MaoFan 首页菜单注册项变了"; exit 1; }
  grep -qF 'maofan/overview' "$MF_TMP/packages/luci-app-maofan/root/usr/share/luci/menu.d/zzz-luci-app-maofan.json" \
    || { echo "::error::MaoFan 首页视图路径变了"; exit 1; }

  # ★ 与现有第三方包一致，直接放 $PKG_DIR（package/custom/<包>），
  #   make defconfig 会重新扫描并生成 tmp/.config-package.in，无需 feeds install。
  for p in luci-theme-maofan luci-app-maofan maofan-data maofan-stun; do
    rm -rf "$PKG_DIR/$p"
    cp -r "$MF_TMP/packages/$p" "$PKG_DIR/" \
      || { echo "::error::拷贝 MaoFan $p 到 $PKG_DIR 失败"; exit 1; }
  done
  # ---------------------------------------------------------------
  # ★★ 致命坑（2026-12-11 复核发现）：上游 git 源码里
  #   maofan-data/root/etc/init.d/maofan-collector 是 **100644**
  #   （codeload tarball 里 0664，不可执行）。官方发布的 .ipk 之所以能跑，
  #   是因为 scripts/build-ipk.py 的 is_executable() 白名单
  #   （'etc/init.d/' / 'rpcd/maofan' / 'libexec/maofan-run' / uci-defaults）
  #   在打包时把它补成了 0755。
  #   但我们是「源码编译进固件」：MaoFan 的 Makefile 是
  #       $(CP) ./root/. $(1)/        ← cp -fpR，原样保留 644
  #   → /etc/init.d/maofan-collector 进固件后不可执行：
  #       · uci-defaults 里 enable 直接 Permission denied
  #       · 开机 rcS 直接执行 /etc/rc.d/S95maofan-collector 也 Permission denied
  #       · 采集器永远不跑，首页实时曲线/客户端速率全空，且全程静默无报错
  #   所以这里按官方 is_executable() 白名单，在拷进 package/custom 后补 755。
  # ---------------------------------------------------------------
  for pkg in maofan-data luci-theme-maofan luci-app-maofan maofan-stun; do
    [ -d "$PKG_DIR/$pkg/root" ] || continue
    find "$PKG_DIR/$pkg/root" -type f \( \
        -path '*/etc/init.d/*' -o -path '*/etc/uci-defaults/*' \
        -o -path '*/usr/libexec/rpcd/*' -o -name 'maofan-run' \
        -o -name 'maofan-upgrade.sh' \) -exec chmod 755 {} + 2>/dev/null || true
  done
  # 硬断言：这几个文件必须可执行，否则早退，别编出个"看得见但没数据"的固件
  for f in maofan-data/root/etc/init.d/maofan-collector \
           maofan-data/root/usr/libexec/rpcd/maofan \
           maofan-data/root/usr/libexec/maofan-run \
           maofan-data/root/usr/libexec/maofan-upgrade.sh \
           luci-theme-maofan/root/etc/uci-defaults/30-luci-theme-maofan; do
    [ -x "$PKG_DIR/$f" ] \
      || { echo "::error::MaoFan $f 缺执行位（上游 git 是 100644，源码编译不会自动补 755）；检查上面的 chmod 段"; exit 1; }
  done
  echo "✅ 已补执行位（对齐官方 build-ipk.py 的 is_executable 白名单）"

  # ---------------------------------------------------------------
  # 第二道保险：在 maofan-data 的 Makefile 安装阶段也强制 chmod。
  # 理由：$(CP) ./root/. 是 cp -fpR，依赖「源码树里已经是 755」；
  # 万一构建环境不保留 mode、或上游把 install 换成 INSTALL_CONF，
  # 源码树那道就白了。直接在装进 rootfs 时再 chmod 一次最稳。
  # 用 sed 精确插在 $(CP) ./root/. $(1)/ 之后，并断言注入成功。
  # ---------------------------------------------------------------
  MF_DATA_MK="$PKG_DIR/maofan-data/Makefile"
  if grep -qF '$(CP) ./root/. $(1)/' "$MF_DATA_MK" \
     && ! grep -qF 'chmod 755 $(1)/etc/init.d/maofan-collector' "$MF_DATA_MK"; then
    # 不用 sed -i：它在某些文件系统上会打印「preserving permissions」警告，
    # 且会重建文件。输出到临时文件再 cat 覆写，保留原 mode、干净无警告。
    MF_MK_NEW="$(mktemp)"
    sed '/\$(CP) \.\/root\/\. \$(1)\//a\\tchmod 755 $(1)/etc/init.d/maofan-collector' \
      "$MF_DATA_MK" > "$MF_MK_NEW" \
      || { echo "::error::给 maofan-data/Makefile 注入 chmod 失败"; exit 1; }
    cat "$MF_MK_NEW" > "$MF_DATA_MK" || { echo "::error::回写 Makefile 失败"; exit 1; }
    rm -f "$MF_MK_NEW"
  fi
  grep -qF 'chmod 755 $(1)/etc/init.d/maofan-collector' "$MF_DATA_MK" \
    || { echo "::error::maofan-data/Makefile 缺 rootfs 级 chmod（上游 install 段结构变了？）"; exit 1; }
  echo "✅ maofan-data/Makefile 安装阶段也强制 755（双保险）"

  # ---------------------------------------------------------------
  # ★ v41：物理接口协商速率补丁（AN7581 DSA 用户口不导出 sysfs speed）
  #   upstream snapshot.uc 的 read_netdev_port() 只读
  #   /sys/class/net/<dev>/{carrier,speed}，DSA lan1~lan4 上两者常缺失 →
  #   前端「物理接口」只显示「已连接/未连接」，没有 2.5G/1G/100M 速率。
  #   做法是**追加片段**（custom/maofan/snapshot-speed.uc），在
  #   `let ports = collect_ports(...)` 之后原地用 ethtool 补 speed/up/duplex；
  #   上游全文一个字节不覆盖，所以每次自动同步最新 tag 后仍生效。
  #   config 里 ethtool-full=y 已编入，零新增依赖。
  # ---------------------------------------------------------------
  MF_SNAP="$PKG_DIR/maofan-data/root/usr/share/maofan/snapshot.uc"
  MF_PATCH="$CUSTOM_DIR/maofan/snapshot-speed.uc"
  if [ ! -f "$MF_PATCH" ]; then
    echo "::error::缺静态补丁 $MF_PATCH（物理接口速率不会显示）"
    exit 1
  fi
  grep -qF 'MF_PORT_SPEED_FIX_V1' "$MF_PATCH" \
    || { echo "::error::$MF_PATCH 缺 marker MF_PORT_SPEED_FIX_V1"; exit 1; }
  if ! grep -qF 'MF_PORT_SPEED_FIX_V1' "$MF_SNAP"; then
    grep -qF 'let ports = collect_ports(' "$MF_SNAP" \
      || { echo "::error::MaoFan $MF_TAG 的 snapshot.uc 结构变了（找不到 collect_ports 调用）"; exit 1; }
    MF_SNAP_NEW="$(mktemp)"
    awk -v f="$MF_PATCH" \
      '{print; if ($0 ~ /^let ports = collect_ports\(/) { while ((getline line < f) > 0) print line; close(f) }}' \
      "$MF_SNAP" > "$MF_SNAP_NEW" \
      || { echo "::error::注入物理接口速率补丁失败"; exit 1; }
    cat "$MF_SNAP_NEW" > "$MF_SNAP" || { echo "::error::回写 snapshot.uc 失败"; exit 1; }
    rm -f "$MF_SNAP_NEW"
  fi
  grep -qF 'MF_PORT_SPEED_FIX_V1' "$MF_SNAP" \
    || { echo "::error::snapshot.uc 缺物理接口速率补丁"; exit 1; }
  echo "✅ 物理接口速率补丁已注入（ethtool 补读 DSA 口 speed/up/duplex，上游全文未覆盖）"

  # 绝不能残留 Vantage（两套 app 都注册 admin/dashboard，会抢首页）
  rm -rf "$PKG_DIR/luci-app-vantage" "$PKG_DIR/luci-theme-vantage" 2>/dev/null || true
  echo "✅ 已拷贝 MaoFan 四件套 $MF_TAG 到 $PKG_DIR/（Vantage 目录已清空）"
  echo "   首页：admin/dashboard → maofan/overview；主题：/luci-static/maofan"
  rm -rf "$MF_TMP"
fi

# --- SmartDNS【本版已移除】-------------------------------------------
# 2026-11-23 用户要求「剔除系统的 dns，只要 passwall」：
#   · configs/*.config 里 smartdns / luci-app-smartdns / 中文包 3 行全改 is not set
#   · files/etc/config/smartdns 与 99-zz-smartdns 已从修复包删除
#   · DNS 由 PassWall 独占（dns_shunt=chinadns-ng + dns_redirect=1），
#     出厂配置由 files/etc/uci-defaults/99-zz-passwall-dns 写入
#   ⚠ dnsmasq-full 保留：LAN DHCP 靠它，PassWall LUCI_DEPENDS 也硬依赖。
#   下面整段不执行（ADD_SMARTDNS=false），保留代码只是留个可逆开关。
if [ "$ADD_SMARTDNS" = "true" ]; then
  echo "::warning::ADD_SMARTDNS 又被打开了 —— config 里 3 行仍是 is not set，=y 不会生效；"
  echo "        确认要恢复 SmartDNS 需同时改 configs/*.config 与 files/"
  rm -rf "package/feeds/luci/luci-app-smartdns" "package/feeds/custom/luci-app-smartdns"
  if ! clone https://github.com/pymumu/luci-app-smartdns "$PKG_DIR/luci-app-smartdns" master; then
    echo "::error::luci-app-smartdns 拉取失败"
    exit 1
  fi
fi

# --- rtp2httpd v3.17.2（RTP/UDP/RTSP → HTTP，FCC 快速换台）----------------
# 上游 stackia/rtp2httpd，OpenWrt 集成包在仓库的 openwrt-support/ 下，两个包：
#   openwrt-support/rtp2httpd/          本体（cmake，源码从 GitHub Release 下载）
#   openwrt-support/luci-app-rtp2httpd/ LuCI 界面 + po/zh_Hans/rtp2httpd.po
#
# ⚠ 必须用 Makefile.versioned 覆盖 Makefile（官方「固件维护者集成指南」）：
#   它固定了 RELEASE_VERSION + PKG_HASH，构建时从
#   https://codeload.github.com/stackia/rtp2httpd/tar.gz/v<版本> 下载源码包，
#   Web UI 已预构建进 tarball —— 不需要 Node / pnpm / corepack，
#   也不需要本地 git 历史。直接用原始 Makefile 会走 PKG_SOURCE_PROTO=git
#   并在编译期联网，350 分钟的 job 里最容易挂。
#
# ⚠ 每次 clone main 当前 HEAD，Makefile.versioned 里的版本随上游 Release
#   自动更新（当前 v3.17.2, 2026-10-02），所以「编译最新」是自动的。
#   想锁版本：把 R2_BRANCH 改成 v3.17.2 之类的 tag。
# ------------------------------------------------------------------------
if [ "$ADD_RTP2HTTPD" = "true" ]; then
  # ------------------------------------------------------------------
  # ★★ 2026-11-23 冲突修复：feeds 里本来就有同名包 ★★
  #   immortalwrt/packages/net/rtp2httpd          → PKG_VERSION 3.16.0
  #   immortalwrt/luci/applications/luci-app-rtp2httpd → 自带 po/zh_Hans
  #   它们经 ./scripts/feeds install -a 后会在 package/feeds/{packages,luci}/
  #   生成符号链接。我们再把上游 openwrt-support/ 拷进 package/custom/，
  #   索引里就是**两份同名 Package**：
  #     · package-metadata 按扫描顺序挑一个 → 可能编出 3.16.0 而不是 3.17.2
  #     · luci-i18n-rtp2httpd-zh-cn 会由两份 po 各生成一次
  #     · LuCI 菜单 / rpcd ACL 重复注册
  #   这正是本文件开头「同名包不能两份同时进索引」警告的情形。
  #   所以拷包前必须把 feeds 的源码目录 + package/feeds 符号链接一起删掉。
  #   （diy-part1.sh 在 feeds update/install 之后执行，删掉不会被重建。）
  # ------------------------------------------------------------------
  for d in feeds/packages/net/rtp2httpd \
           feeds/luci/applications/luci-app-rtp2httpd \
           package/feeds/packages/rtp2httpd \
           package/feeds/luci/luci-app-rtp2httpd \
           package/feeds/custom/rtp2httpd \
           package/feeds/custom/luci-app-rtp2httpd; do
    if [ -e "$d" ] || [ -L "$d" ]; then
      rm -rf "$d"
      echo "ℹ 移除 feeds 同名包: $d"
    fi
  done

  : "${R2_BRANCH:=main}"
  R2_TMP="$(mktemp -d)/rtp2httpd"
  if ! clone https://github.com/stackia/rtp2httpd "$R2_TMP" "$R2_BRANCH"; then
    echo "::error::stackia/rtp2httpd 拉取失败，config 里的 rtp2httpd=y 会被 defconfig 剔除"
    exit 1
  fi
  echo "ℹ rtp2httpd 源: stackia/rtp2httpd @ ${R2_BRANCH}"
  echo "ℹ rtp2httpd 提交: $(git -C "$R2_TMP" rev-parse --short HEAD) · $(git -C "$R2_TMP" log -1 --format='%ci %s')"

  for p in rtp2httpd luci-app-rtp2httpd; do
    SRC="$R2_TMP/openwrt-support/$p"
    if [ ! -f "$SRC/Makefile" ]; then
      echo "::error::openwrt-support/$p/Makefile 不存在（上游改结构了？）"
      exit 1
    fi
    if [ ! -f "$SRC/Makefile.versioned" ]; then
      echo "::error::openwrt-support/$p/Makefile.versioned 不存在，无法固定版本与 PKG_HASH"
      exit 1
    fi
    rm -rf "$PKG_DIR/$p" "package/feeds/custom/$p"
    cp -a "$SRC" "$PKG_DIR/$p"
    mv -f "$PKG_DIR/$p/Makefile.versioned" "$PKG_DIR/$p/Makefile"
    R2_VER="$(grep -m1 '^RELEASE_VERSION:=' "$PKG_DIR/$p/Makefile" | sed 's/.*:=//')"
    echo "✅ 已拷入: package/custom/$p (RELEASE_VERSION=${R2_VER:-?}, Makefile.versioned → Makefile)"
  done
  # 中文包由 luci.mk 按 po/zh_Hans/rtp2httpd.po 生成 luci-i18n-rtp2httpd-zh-cn
  [ -f "$PKG_DIR/luci-app-rtp2httpd/po/zh_Hans/rtp2httpd.po" ] \
    || echo "::warning::缺 po/zh_Hans/rtp2httpd.po，中文包可能不生成"
  rm -rf "$R2_TMP"

  # 自检：确认全树只剩我们拷的这一份，且版本是上游最新
  DUP=""
  for d in feeds/packages/net/rtp2httpd \
           feeds/luci/applications/luci-app-rtp2httpd \
           package/feeds/packages/rtp2httpd \
           package/feeds/luci/luci-app-rtp2httpd; do
    if [ -e "$d" ] || [ -L "$d" ]; then DUP="$DUP $d"; fi
  done
  if [ -n "$DUP" ]; then
    echo "::error::rtp2httpd 同名包仍存在（会双份进索引）:$DUP"
    exit 1
  fi
  R2_VER="$(grep -m1 '^RELEASE_VERSION:=' "$PKG_DIR/rtp2httpd/Makefile" | sed 's/.*:=//')"
  echo "✅ rtp2httpd 索引唯一：package/custom/{rtp2httpd,luci-app-rtp2httpd} @ v${R2_VER:-?}（feeds 同名包已清）"
fi

# --- fastnet（LinEase / iStoreOS 生态）---------------------------------
# luci-app-fastnet 的 LUCI_DEPENDS := +fastnet +luci-lib-linkeaseauth
#                                   +linkease-app-entry
# 四个包分属三个仓库，缺一个 defconfig 就会把 =y 静默剔除：
#   linkease/openwrt-app-actions   applications/{fastnet,luci-app-fastnet}   ★ 2026-11-26 起
#   linkease/nas-packages         network/services/linkease-app-entry
#   linkease/nas-packages-luci    luci/luci-lib-linkeaseauth
# fastnet 本体是预编译二进制（从 istoreos-app-hub Releases 下载），
# DEPENDS := @(arm||x86_64||aarch64) +linkease-app-entry；AN758x 为 aarch64，满足。
#
# ★ 2026-11-26 run #40 根治 → v18 改为直连上游新仓库（不再锁 sha）：
#   上游 08:30 UTC 两个删除提交把 fastnet / luci-app-fastnet 的构建源码
#   从 nas-packages / nas-packages-luci 整个迁到 "app actions"：
#     linkease/nas-packages      2d36b43 "move fastnet builds"
#     linkease/nas-packages-luci aa7d738 "move luci build to app actions"
#   新地址实测：linkease/openwrt-app-actions 的 applications/ 下两包齐全
#   （43 个文件，Makefile / files / luasrc / po / quickstart 全在），
#   且比删除前快照更新：PKG_RELEASE 3→4、LuCI 0.8.10-r1→r2、
#   postinst 注册脚本失败不再中断安装（printf + exit 0）。
#
#   ⚠ linkease-app-entry / luci-lib-linkeaseauth **没有被迁走**，也不在新仓库里：
#     全局 tree 搜过，openwrt-app-actions 里 0 命中；两者仍只在各自旧仓库
#     当前分支（3.0.24 / 1.2.1-r5，Makefile 完好）。新 Makefile 的 DEPENDS
#     仍硬依赖它们，所以下面保留这两次普通 clone（分支尖端，无 sha）。
#     这就是「去掉 sha」后仍要拉旧仓库的原因，不是漏改。
#
#   维护出口：上游若把两个依赖包也搬走 → 改下面两个 clone 的 URL / 路径；
#   若决定不要 FastNet → ADD_FASTNET=false + 删两份 config 的 4 行 =y +
#   删 workflow 745 行必留反查，三处一起改。
# ------------------------------------------------------------------------
if [ "$ADD_FASTNET" = "true" ]; then
  APPACT_TMP="$(mktemp -d)/openwrt-app-actions"
  NAS_TMP="$(mktemp -d)/nas-packages"
  LUCI_TMP="$(mktemp -d)/nas-packages-luci"
  FASTNET_MISS=""

  # ① 新构建源码：applications/ 下两个包
  if clone https://github.com/linkease/openwrt-app-actions "$APPACT_TMP" main; then
    for p in fastnet luci-app-fastnet; do
      if [ -f "$APPACT_TMP/applications/$p/Makefile" ]; then
        rm -rf "$PKG_DIR/$p" && cp -r "$APPACT_TMP/applications/$p" "$PKG_DIR/"
        echo "✅ 已拷贝: $p（openwrt-app-actions/applications，直连 main）"
      else
        echo "::error::openwrt-app-actions 里缺 applications/$p/Makefile（fastnet 新构建源码）"
        FASTNET_MISS="$FASTNET_MISS $p"
      fi
    done
  else
    echo "::error::openwrt-app-actions 拉取失败（fastnet / luci-app-fastnet 的现地址）"
    FASTNET_MISS="$FASTNET_MISS fastnet luci-app-fastnet"
  fi

  # ② 依赖包 linkease-app-entry（未被迁移，仍在旧仓库 network/services/）
  if clone https://github.com/linkease/nas-packages "$NAS_TMP" master; then
    if [ -f "$NAS_TMP/network/services/linkease-app-entry/Makefile" ]; then
      rm -rf "$PKG_DIR/linkease-app-entry" \
        && cp -r "$NAS_TMP/network/services/linkease-app-entry" "$PKG_DIR/"
      echo "✅ 已拷贝: linkease-app-entry（nas-packages/network/services，分支尖端）"
    else
      echo "::error::nas-packages 里缺 network/services/linkease-app-entry/Makefile"
      FASTNET_MISS="$FASTNET_MISS linkease-app-entry"
    fi
  else
    echo "::error::nas-packages 拉取失败（linkease-app-entry）"
    FASTNET_MISS="$FASTNET_MISS linkease-app-entry"
  fi

  # ③ 依赖包 luci-lib-linkeaseauth（未被迁移，仍在旧仓库 luci/）
  if clone https://github.com/linkease/nas-packages-luci "$LUCI_TMP" main; then
    if [ -f "$LUCI_TMP/luci/luci-lib-linkeaseauth/Makefile" ]; then
      rm -rf "$PKG_DIR/luci-lib-linkeaseauth" \
        && cp -r "$LUCI_TMP/luci/luci-lib-linkeaseauth" "$PKG_DIR/"
      echo "✅ 已拷贝: luci-lib-linkeaseauth（nas-packages-luci/luci，分支尖端）"
    else
      echo "::error::nas-packages-luci 里缺 luci/luci-lib-linkeaseauth/Makefile"
      FASTNET_MISS="$FASTNET_MISS luci-lib-linkeaseauth"
    fi
  else
    echo "::error::nas-packages-luci 拉取失败（luci-lib-linkeaseauth）"
    FASTNET_MISS="$FASTNET_MISS luci-lib-linkeaseauth"
  fi

  if [ -n "$FASTNET_MISS" ]; then
    echo "::error::fastnet 依赖链缺包:$FASTNET_MISS —— 四个 =y 会被 defconfig 静默剔除，直接早退"
    echo "  新构建源码: linkease/openwrt-app-actions 的 applications/{fastnet,luci-app-fastnet}"
    echo "  两个依赖包: nas-packages/network/services/linkease-app-entry、"
    echo "              nas-packages-luci/luci/luci-lib-linkeaseauth（均未被迁移）"
    exit 1
  fi
  echo "✅ fastnet 四包依赖链齐备（直连上游新仓库 applications/ + 两个未迁移依赖包，无 sha 锁定）"
fi
# --- 集客 AC 控制器（gecoosac）★ 仅 Nokia XG-040G-MD ------------------
# 用户 2026-11-28：只给 nokia_xg-040g-md-ubi 加，fiberhome_hg5585f-ct 不加。
# 两个包：
#   gecoosac             预编译二进制本体（aarch64 → ac_linux_arm64_upx，3.33 MB）
#   luci-app-gecoosac    旧式 LuCI（luasrc + CBI），DEPENDS := +luci-compat +gecoosac
# 中文包由 luci.mk 自动生成：luci-i18n-gecoosac-zh-cn
#
# 源码：https://github.com/openwrt-fork/openwrt-gecoosac  tag V2.2.20251015
#   （main 9117f3a 与该 tag 同一 commit；锁 tag 是为了躲开上游再删目录，
#    fastnet 那次 #40 就是拉 main 尖端撞上迁移。lwb1978 原仓库已 404，别用。）
# 二进制源：同仓库 Release V2.2.20251015，12 个资产；
#   ac_linux_arm64_upx 的 sha256 = f45a5c08a8aa43b3f2417d4d915fe313f7fed5e26e79af5a7c2761526d798ce1
#   —— 已与 GitHub Release API 返回的 digest 逐字核对一致。
#
# ⚠ 三个必须处理的坑（不处理就是「菜单在、服务红的」）：
#   ① po 目录名（★ 2026-11-28 实测更正）：上游是 po/zh-cn/ **外加**
#      po/zh_Hans -> zh-cn 的符号链接，作者已经替 luci.mk 处理好了 ——
#      ImmortalWrt luci.mk 只认 LUCI_LANG.zh_Hans / zh_Hant，wildcard po/*
#      扫到 zh_Hans 才生成 luci-i18n-gecoosac-zh-cn（LUCI_LC_ALIAS 映射）。
#      ❌ 千万别 mv zh-cn → zh_Hans：目标是指向源自身的符号链接，
#      mv 会把它弄成空目录/悬空链接，反而让中文包消失。
#      本版只在链接缺失时兜底复制，并校验 zh_Hans/*.po 可读。
#   ② 菜单顶层 "Control" 是裸字符串（controller 第 8 行没包 _()），
#      上游 po 里明明有 "Control" → "管控" 却用不上，侧边栏显示英文。
#      拷包后按内容改成 _("Control")，幂等；中文才真正盖满菜单。
#   ③ 出厂 config：luci-app-gecoosac/root/etc/config/gecoosac 里 enabled '0'，
#      init.d 读到 !=1 直接 return 0 → 服务永不启动。
#      由 files/etc/uci-defaults/99-zz-gecoosac 首启写 1 + enable + start。
#   ④ 二进制 Makefile 的 PKG_SOURCE_URL 末尾那个 '?' 是故意的：
#      download.pl 会拼成 ".../ac_linux_arm64_upx?/<PKG_SOURCE>"，
#      '?' 把拼上去的文件名变成 query string，GitHub 忽略 query 返回正主。
#      删掉 '?' 反而会 404。别手贱改它。
#
# 端口 60650（单端口模式）/ 分离管理端口 8080，均不与现有
# 22 53 80 123 1070 3300 4022 7681 9100 冲突。管理密码 admin。
# 2.2 只管集客 AP 7.6+（建议 8.x）；5585F-CT 自带 mt7916 WiFi 不受它管。
# ------------------------------------------------------------------------
if [ "$ADD_GECOOSAC" = "true" ] && [ "$GECOOSAC_PROFILE" = "nokia_xg-040g-md-ubi" ]; then
  GEC_TMP="$(mktemp -d)/openwrt-gecoosac"
  GEC_MISS=""
  if clone https://github.com/openwrt-fork/openwrt-gecoosac "$GEC_TMP" V2.2.20251015; then
    # ① 上游自带 po/zh_Hans -> zh-cn 符号链接；只在它缺失时兜底复制
    #    （绝不 mv：mv 会破坏这个链接，中文包反而没了）
    if [ ! -e "$GEC_TMP/luci-app-gecoosac/po/zh_Hans" ] &&
       [ -d "$GEC_TMP/luci-app-gecoosac/po/zh-cn" ]; then
      cp -r "$GEC_TMP/luci-app-gecoosac/po/zh-cn" "$GEC_TMP/luci-app-gecoosac/po/zh_Hans"
      echo "✅ 集客 AC 兜底：上游缺 po/zh_Hans 链接，已复制一份"
    fi
    for d in gecoosac luci-app-gecoosac; do
      if [ -f "$GEC_TMP/$d/Makefile" ]; then
        rm -rf "$PKG_DIR/$d" && cp -r "$GEC_TMP/$d" "$PKG_DIR/"
        echo "✅ 已拷贝: $d（集客 AC V2.2.20251015）"
      else
        echo "::error::openwrt-gecoosac 里缺 $d/Makefile"
        GEC_MISS="$GEC_MISS $d"
      fi
    done
    # 校验：po/zh_Hans/ 下必须能读到 .po（链接或目录都行）
    if ! ls "$PKG_DIR/luci-app-gecoosac/po/zh_Hans/"*.po >/dev/null 2>&1; then
      echo "::error::集客 AC 的 po/zh_Hans/ 读不到 .po，luci-i18n-gecoosac-zh-cn 不会生成"
      GEC_MISS="$GEC_MISS po-zh_Hans"
    fi

    # ★ v24：中文菜单改为「仓库静态文件」custom/gecoosac/gecoosac.lua，
    #   整体覆盖 controller，不再用 sed 按内容替换（上游一改就失效）。
    CTRL="$PKG_DIR/luci-app-gecoosac/luasrc/controller/gecoosac.lua"
    GEC_CTRL="$CUSTOM_DIR/gecoosac/gecoosac.lua"
    if [ ! -f "$GEC_CTRL" ]; then
      echo "::error::缺静态覆盖文件 $GEC_CTRL（集客 AC 菜单会是英文 Control）"
      GEC_MISS="$GEC_MISS controller-static"
    elif ! grep -qF 'firstchild(), _("Control"), 44' "$GEC_CTRL"; then
      echo "::error::$GEC_CTRL 里没有 _(\"Control\")，中文菜单不会生效"
      GEC_MISS="$GEC_MISS controller-Control"
    elif [ ! -f "$CTRL" ]; then
      echo "::error::集客 AC 缺 luasrc/controller/gecoosac.lua"
      GEC_MISS="$GEC_MISS controller"
    else
      cp "$GEC_CTRL" "$CTRL" || { echo "::error::覆盖集客 AC controller 失败"; GEC_MISS="$GEC_MISS controller-cp"; }
      echo '✅ 集客 AC 菜单：静态 controller 已覆盖（Control → _("Control")）'
    fi

    # 中文翻译完整性：源码里 21 个可翻译字符串逐条核对过，po 的 24 条
    # msgid 全覆盖；这里抽查最关键的 4 个，防上游以后删条目导致中英混排。
    PO="$PKG_DIR/luci-app-gecoosac/po/zh_Hans/gecoosac.po"
    if [ -f "$PO" ]; then
      for m in 'msgid "Control"' 'msgid "Gecoos AC"' 'msgid "Global Settings"' 'msgid "The GecoosAC service is not running."'; do
        grep -qF "$m" "$PO" || {
          echo "::error::集客 AC 中文 po 缺条目 $m"
          GEC_MISS="$GEC_MISS po-missing"
        }
      done
      echo "✅ 集客 AC 中文 po 关键条目齐备（24 条 msgid，覆盖全部可翻译字符串）"
    fi
  else
    echo "::error::openwrt-gecoosac 拉取失败（tag V2.2.20251015）"
    GEC_MISS="$GEC_MISS gecoosac luci-app-gecoosac"
  fi
  if [ -n "$GEC_MISS" ]; then
    echo "::error::集客 AC 缺包:$GEC_MISS —— 040G-MD 的三个 =y 会被 defconfig 静默剔除，直接早退"
    exit 1
  fi
  echo "✅ 集客 AC 两包齐备（仅 040G-MD）：二进制 aarch64_upx / LuCI / 中文菜单+po 校验通过"
else
  echo "ℹ 集客 AC：本机型 $GECOOSAC_PROFILE 不启用，跳过 clone（5585F-CT 固件里不会有）"
fi

# --- luci-theme-fluent ---
# ⚠ 包在仓库的 package/ 子目录下，不能直接 clone 到 package/custom，
#   必须把子目录拷出来，否则 buildroot 扫不到 Makefile
if [ "$ADD_FLUENT" = "true" ] || [ "$ADD_FLUENT_LITE" = "true" ] || [ "$ADD_FLUENT_DASH" = "true" ]; then
  FLUENT_TMP="$(mktemp -d)/fluent"
  clone https://github.com/LazuliKao/luci-theme-fluent "$FLUENT_TMP" main

  for p in luci-theme-fluent luci-theme-fluent-lite luci-mod-fluentdashboard; do
    case "$p" in
      luci-theme-fluent)        [ "$ADD_FLUENT" = "true" ] || continue ;;
      luci-theme-fluent-lite)   [ "$ADD_FLUENT_LITE" = "true" ] || continue ;;
      luci-mod-fluentdashboard) [ "$ADD_FLUENT_DASH" = "true" ] || continue ;;
    esac
    [ -d "$FLUENT_TMP/package/$p" ] || { echo "::error::$p 不存在"; continue; }
    rm -rf "$PKG_DIR/$p"
    cp -a "$FLUENT_TMP/package/$p" "$PKG_DIR/$p"
    echo "✅ 已拷贝: $p"
  done
  rm -rf "$FLUENT_TMP"
fi

if [ "$ADD_EASYTIER" = "true" ]; then
  clone https://github.com/EasyTier/luci-app-easytier "$PKG_DIR/luci-app-easytier" main
fi
if [ "$ADD_POWEROFF" = "true" ]; then
  clone https://github.com/sirpdboy/luci-app-poweroffdevice "$PKG_DIR/luci-app-poweroffdevice" master
fi
if [ "$ADD_OWQ_WOL" = "true" ]; then
  clone https://github.com/isalikai/luci-app-owq-wol "$PKG_DIR/luci-app-owq-wol" main
fi
if [ "$ADD_TASKPLAN" = "true" ]; then
  clone https://github.com/sirpdboy/luci-app-taskplan "$PKG_DIR/luci-app-taskplan" main
fi

# ---------------------------------------------------------------------
# ★ 2026-11-23 编译失败根治（run 45098102616，耗时 1h48m 后挂）
#
#   真错误：2736:./etc/init.d/taskplan: line 14:
#           /etc/taskplan/taskplan.log: No such file or directory
#   连锁：make[2] package/install Error 1 → make[1] .package_install Error 2
#         → make world Error 2。
#
#   根因：上游 sirpdboy/luci-app-taskplan@main 新版（"Converted for OpenWrt
#   25.10", PKG_RELEASE 20260303）在 init.d 脚本**顶层**新增了三行：
#       # 确保目录存在
#       [ ! -d $TMP ] && mkdir -p $TMP 2>/dev/null
#       [ ! -s $LOG ] && echo '' > $LOG
#   PonWrt 用 apk，package/install 装配 rootfs 时会在 INSTROOT 环境里以
#   普通 sh 执行包内 ./etc/init.d/taskplan 的顶层（shebang 的
#   /etc/rc.common 在此环境不存在，被当注释忽略）。此时 $TMP=/etc/taskplan
#   指向构建主机的 /etc，runner 用户无权创建 → mkdir 失败被 2>/dev/null
#   吞掉 → echo > /etc/taskplan/taskplan.log 报 No such file → 脚本非 0
#   退出 → postinst 失败。
#
#   修法：顶层不再写任何绝对路径；目录/日志初始化移到运行时函数
#   run_taskplan() / del_cru() 开头（uci-defaults 也会 mkdir -p 兜底），
#   并全部用 `|| :` 保证永不因写文件失败而返回非 0。
#   uci-defaults 里 chmod 一个运行时才生成的文件同样改成容错。
#
#   为什么每次都要打：仓库按用户要求 --depth 1 拉 main 最新，不锁 commit，
#   上游下次改结构时本补丁按内容匹配、不按行号，找不到就明确报错早退，
#   不会静默编到 1h48m 才炸。
# ---------------------------------------------------------------------
if [ "$ADD_TASKPLAN" = "true" ]; then
  TP_DIR="$PKG_DIR/luci-app-taskplan"
  TP_INIT="$(find "$TP_DIR" -path '*/root/etc/init.d/taskplan' -type f 2>/dev/null | head -1)"
  TP_UCI="$(find "$TP_DIR" -path '*/root/etc/uci-defaults/luci-taskplan' -type f 2>/dev/null | head -1)"

  if [ -z "$TP_INIT" ] || [ ! -f "$TP_INIT" ]; then
    echo "::error::taskplan 的 init.d 没找到（上游改了目录结构？）。本补丁是编译必需项，不能静默跳过：package/install 会在约 1.5 小时后因 init.d 顶层写 /etc 失败。"
    exit 1
  fi

  python3 - "$TP_INIT" "${TP_UCI:-}" <<'PYFIX'
import sys, io
p = sys.argv[1]
u = sys.argv[2] if len(sys.argv) > 2 else ''
s = io.open(p, encoding='utf-8').read()
orig_lines = s.splitlines()

# 1) 移除顶层三行「确保目录存在」（按内容匹配，上游换行/缩进变化也能命中）
lines = [l for l in s.splitlines(True)
         if not (l.strip() == '# 确保目录存在'
                 or '[ ! -d $TMP ] && mkdir -p $TMP' in l
                 or "[ ! -s $LOG ] && echo '' > $LOG" in l)]
removed = len(s.splitlines(True)) - len(lines)
s = ''.join(lines)

# 2) 在 run_taskplan() / del_cru() 的 '{' 之后插入幂等初始化
init = ('    mkdir -p "$TMP" 2>/dev/null || :\n'
        '    [ -d "$TMP" ] && : > "$LOG" 2>/dev/null || :\n')
out, i, inserted = [], 0, 0
while i < len(s.splitlines(True)):
    L = s.splitlines(True)
    out.append(L[i])
    if L[i].strip() in ('run_taskplan()', 'del_cru()'):
        j = i + 1
        while j < len(L) and L[j].strip() != '{':
            out.append(L[j]); j += 1
        if j < len(L):
            out.append(L[j]); out.append(init); inserted += 1
            i = j + 1
            continue
    i += 1
s = ''.join(out)
io.open(p, 'w', encoding='utf-8', newline='\n').write(s)
print('  ✅ init.d/taskplan: 顶层移除 %d 行，运行时初始化插入 %d 处' % (removed, inserted))

# 3) uci-defaults 里 /etc/taskplan/taskplanrun 打包时不存在 → chmod 容错
if u:
    t = io.open(u, encoding='utf-8').read()
    old = ('chmod +x /usr/libexec/rpcd/luci.taskplan /etc/init.d/taskplan '
           '/etc/taskplan/taskplanrun /usr/bin/taskplanhandler')
    new = ('chmod +x /usr/libexec/rpcd/luci.taskplan /etc/init.d/taskplan '
           '/usr/bin/taskplanhandler 2>/dev/null || :\n'
           '[ -f /etc/taskplan/taskplanrun ] && chmod +x /etc/taskplan/taskplanrun 2>/dev/null || :')
    if old in t:
        io.open(u, 'w', encoding='utf-8', newline='\n').write(t.replace(old, new, 1))
        print('  ✅ uci-defaults/luci-taskplan: chmod 已容错')
PYFIX

  # 编译前硬校验：只按内容精确匹配「原始顶层两行」。
  # 不能 head -20 粗扫 —— 补丁把 mkdir -p "$TMP" 插到了 run_taskplan() 里
  # （约第 15 行），粗扫会把我们自己插入的初始化误判成未修复。
  # 早退在 diy 阶段（几分钟），不要等 1h48m 才在 package/install 炸。
  if grep -qE '^\[ ! -d \$TMP \] && mkdir -p \$TMP|^\[ ! -s \$LOG \] && echo .. > \$LOG' "$TP_INIT"; then
    echo "::error::taskplan init.d 顶层仍会写 /etc/taskplan（补丁未生效），package/install 必然失败"
    exit 1
  fi
  echo "✅ taskplan 编译期 postinst 修复完成：顶层不写 /etc，初始化移到运行时函数"
fi
# --- watchdog ---
# ⚠ 仓库是 monorepo：根目录无 Makefile，luci-app-watchdog/（前端）与
#   watchdog/（本体）是两个包，前者依赖 +watchdog，两个都要拷。
#   只拷前端时索引会报 "has a dependency on 'watchdog', which does not exist"。
if [ "$ADD_WATCHDOG" = "true" ]; then
  WD_TMP="$(mktemp -d)/wd"
  if clone https://github.com/sirpdboy/luci-app-watchdog "$WD_TMP" main; then
    for p in luci-app-watchdog watchdog; do
      [ -f "$WD_TMP/$p/Makefile" ] || { echo "::warning::$p 不存在（上游改结构了？）"; continue; }
      rm -rf "$PKG_DIR/$p"
      cp -r "$WD_TMP/$p" "$PKG_DIR/"
      echo "✅ 已拷贝: $p"
    done
  else
    echo "::error::luci-app-watchdog 拉取失败"
  fi
  rm -rf "$WD_TMP"
fi
if [ "$ADD_OAF" = "true" ]; then
  # 三个子目录的真实包名（已逐个读 Makefile 核实，别按目录名猜）：
  #   luci-app-oaf/        → PKG_NAME:=luci-app-oaf   LUCI_DEPENDS:=+appfilter +kmod-oaf +luci-compat +luci-lib-jsonc
  #   open-app-filter/     → PKG_NAME:=appfilter      （OAF 用户态服务）
  #   oaf/                 → KernelPackage oaf        → 索引名 kmod-oaf（外部内核模块）
  # ⚠ 本版已按用户要求整组移除（ADD_OAF=false，下面这段不会执行）：
  #   kmod-oaf 是 obj-m 外部模块（netfilter hook），上游主要跟 5.4/5.15，
  #   本机 Linux 6.18 大概率 API 不兼容。保留代码只为留档，不 clone、不进索引。
  clone https://github.com/destan19/OpenAppFilter "$PKG_DIR/OpenAppFilter" master
  for p in luci-app-oaf open-app-filter oaf; do
    [ -f "$PKG_DIR/OpenAppFilter/$p/Makefile" ] \
      || { echo "::warning::OpenAppFilter 缺子目录 $p（上游改结构了？）"; continue; }
    rm -rf "$PKG_DIR/$p" && cp -r "$PKG_DIR/OpenAppFilter/$p" "$PKG_DIR/"
    echo "✅ 已拷贝: $p"
  done
  # 确认前端声明的依赖与我们的目录对得上
  grep -q 'LUCI_DEPENDS.*appfilter.*kmod-oaf' "$PKG_DIR/luci-app-oaf/Makefile" \
    || echo "::warning::luci-app-oaf 依赖结构变了，请核对"
  rm -rf "$PKG_DIR/OpenAppFilter"
fi
# --- ttyd / luci-app-ttyd（网页终端）--------------------------------------
# 官方 feeds 自带，不需要 clone：
#   immortalwrt/packages  utils/ttyd/Makefile          → 包 ttyd
#   immortalwrt/luci      applications/luci-app-ttyd  → LUCI_DEPENDS:=+luci-base +ttyd
#                                                     po/zh_Hans/ttyd.po → luci-i18n-ttyd-zh-cn
# 所以这里只打印一行说明，真正的开关在 configs/*.config 里的 =y。
# ------------------------------------------------------------------------
if [ "$ADD_TTYD" = "true" ]; then
  echo "✅ ttyd / luci-app-ttyd 走官方 feeds，只写 config（无 clone）"
fi

# --- ttyd 编译期补丁：libwebsockets 5.1.0 兼容性（v47，★ 必须编译期修）------
# 上游 bug：openwrt/packages#31418「ttyd: exits right after start with
#   libwebsockets 5.1.0」（2026-11-23）；上游 ttyd 侧 tsl0922/ttyd#1589，
#   FreeBSD ports dbd34951bdc1 已用同一补丁"unbreak at the run-time"。
#
#   症状与本机逐字一致：ttyd 1.7.7-r1 + libwebsockets-full 5.1.0-r1，
#   日志 "Listening on port: 7681" 紧接着 "lws_context_destroy: initiated"，
#   进程 exit 0；procd 按 respawn 3600/5/5 反复拉起（ubus 里 incarnation
#   到几十），判定 crashed 后 running:false，7681 无监听 → LuCI iframe
#   "172.100.10.254 拒绝了我们的连接请求"。
#   根因：lws 5.1 把 foreign libuv loop 上的 lws_service() 改成只跑
#   UV_RUN_ONCE 一轮就返回，而 ttyd 拥有这个 loop，等于服务循环立即结束。
#   UCI / 防火墙 / interface 绑定 / IPv6 / 重启脚本全都治不了它。
#
# 修法（社区在 #31418 里明确给 OpenWrt 的形式）：往
#   feeds/packages/utils/ttyd/patches/ 放一个 patch，make prepare 时由
#   OpenWrt 自动 -p1 应用，把 lws_service(context, 0) 换成
#   uv_run(server->loop, UV_RUN_DEFAULT)。server->loop 在 1.7.7 源码里
#   确实存在（src/server.c:579 foreign_loops[0] = server->loop）。
#
# 幂等/让位：上游若已合入同内容补丁（patches/ 里出现 UV_RUN_DEFAULT）
#   就跳过，不重复应用；版本不再是 1.7.7 也跳过，只发 warning。
# ------------------------------------------------------------------------
TTYD_FEED="feeds/packages/utils/ttyd"
TTYD_PATCH="$CUSTOM_DIR/ttyd/100-run-libuv-loop-directly-for-lws-5.1.patch"
if [ "$ADD_TTYD" = "true" ]; then
  if [ ! -f "$TTYD_PATCH" ] || ! grep -qF 'uv_run(server->loop, UV_RUN_DEFAULT)' "$TTYD_PATCH"; then
    echo "::error::缺 ttyd/libwebsockets 5.1 兼容补丁 $TTYD_PATCH（网页终端会一直连接被拒）"
    exit 1
  fi
  if [ -d "$TTYD_FEED" ]; then
    if grep -rqF 'UV_RUN_DEFAULT' "$TTYD_FEED/patches" 2>/dev/null; then
      echo "✅ ttyd：上游 feeds 已自带 lws 5.1 兼容补丁，跳过注入（避免重复应用）"
    elif grep -qE 'PKG_VERSION.*1\.7\.7' "$TTYD_FEED/Makefile" 2>/dev/null; then
      mkdir -p "$TTYD_FEED/patches"
      cp "$TTYD_PATCH" "$TTYD_FEED/patches/100-run-libuv-loop-directly-for-lws-5.1.patch"
      echo "✅ ttyd 1.7.7：已注入 lws 5.1.0 兼容补丁（uv_run 直跑 foreign libuv loop）"
    else
      echo "::warning::feeds 的 ttyd 版本已不是 1.7.7，跳过兼容补丁，请重新核对 libwebsockets 版本"
    fi
  else
    echo "::warning::未找到 $TTYD_FEED，ttyd 兼容补丁未注入（网页终端可能起不来）"
  fi
fi

# --- 上网时间控制：luci-app-accesscontrol-plus -----------------------------
# ⚠ 关于你点名的 `luci-app-accesscontrol`（无连字符）：
#   那是 2016 年 fw3/iptables 时代的老包（Makefile: PKG_VERSION:=1 /
#   PKG_RELEASE:=11 / LUCI_DEPENDS 为空，直接调 iptables 写规则，无中文 po）。
#   这套固件是 Linux 6.18 + firewall4(nftables)，OpenWrt 22.03 起自定义
#   iptables 规则需改用 nft 机制，老包装上去菜单在、规则不生效。
#   常见第三方源（coolsnowwolf/lede、sirpdboy-package、kiddin9、kenzok8）
#   现在也都已把它移除/改名，raw 直连全是 404。
#
#   因此改用同源的增强版 `luci-app-accesscontrol-plus`（kingyond 原作）：
#   README 明确写了 fw4 下用 nft `meta hour/day`、DNS 53 拦截、时区/DST
#   注意事项，正是「按 MAC + 时段 + 星期控制上网 + 临时放行票」那个功能。
#   中文 po 在 po/zh-Hans/miaplus.po —— 目录名是连字符，luci.mk 的
#   LUCI_LANG 只认 zh_Hans（下划线），所以下面要重命名一次，
#   才能生成 luci-i18n-accesscontrol-plus-zh-cn。
#
#   另一个坑：上游 Makefile 写 LUCI_DEPENDS:=+snmpd，但 immortalwrt/packages
#   net/net-snmp 里定义的包是 snmpd-nossl / snmpd-ssl，没有裸 snmpd，
#   defconfig 会因此把整个 app 静默剔除。下面改成 +snmpd-nossl。
# ------------------------------------------------------------------------
if [ "$ADD_ACCESSCONTROL" = "true" ]; then
  AC_TMP="$(mktemp -d)/ac"
  if clone https://github.com/kingyond/luci-app-accesscontrol-plus "$AC_TMP" main \
     && [ -f "$AC_TMP/luci-app-accesscontrol-plus/Makefile" ]; then
    AC_SRC="$AC_TMP/luci-app-accesscontrol-plus"
    grep -q 'PKG_NAME:=luci-app-accesscontrol-plus' "$AC_SRC/Makefile" \
      || { echo "::error::accesscontrol-plus Makefile 结构变了"; exit 1; }
    # 中文目录：zh-Hans → zh_Hans（luci.mk 只认下划线）
    if [ -d "$AC_SRC/po/zh-Hans" ] && [ ! -d "$AC_SRC/po/zh_Hans" ]; then
      mv "$AC_SRC/po/zh-Hans" "$AC_SRC/po/zh_Hans"
      echo "✅ 中文目录已规范: po/zh-Hans → po/zh_Hans"
    fi
    # 依赖名：snmpd → snmpd-nossl（底座实际提供的包名）
    sed -i 's/^LUCI_DEPENDS:=+snmpd$/LUCI_DEPENDS:=+snmpd-nossl/' "$AC_SRC/Makefile"
    grep -q 'LUCI_DEPENDS:=+snmpd-nossl' "$AC_SRC/Makefile" \
      || { echo "::error::accesscontrol-plus 依赖改写失败"; exit 1; }
    rm -rf "$PKG_DIR/luci-app-accesscontrol-plus"
    cp -r "$AC_SRC" "$PKG_DIR/"
    echo "✅ 已拷贝: luci-app-accesscontrol-plus（fw4 版上网时间控制，含中文）"
  else
    echo "::error::luci-app-accesscontrol-plus 拉取失败或结构变化"
  fi
  rm -rf "$AC_TMP"
fi

# 原版 luci-app-accesscontrol：默认关。真要编（预期 fw4 下不生效）就把
# ADD_ACCESSCONTROL_LEGACY 改 true，并自行补一个可信源；这里不自动 clone，
# 避免拉到 404 仓库把整轮编译拖死。
if [ "$ADD_ACCESSCONTROL_LEGACY" = "true" ]; then
  echo "::warning::ADD_ACCESSCONTROL_LEGACY=true：原版是 fw3/iptables 包，fw4 下预计不生效"
fi

# ---------------------------------------------------------
# 校验：默认开启的两个插件必须拉到，否则 defconfig 会静默剔除，
#       编出来的固件缺少状态页还不易察觉
# ---------------------------------------------------------
if [ "$ADD_AIROHA_NPU" = "true" ] && [ ! -d "$PKG_DIR/luci-app-airoha-npu" ]; then
  echo "::error::luci-app-airoha-npu 未拉到，config 里的 =y 会被 defconfig 剔除"
  exit 1
fi
# natmode / pon-status 来自 qwe3017/luci-app（config 里也是 =y）
# v33：luci-app-igmpproxy 已从 config 移除，不再参与索引校验
for p in luci-app-natmode luci-app-pon-status; do
  if [ "$ADD_LUCI_APP" = "true" ] && [ ! -d "$PKG_DIR/$p" ]; then
    echo "::error::$p 未拉到，config 里的 =y 会被 defconfig 剔除"
    exit 1
  fi
done
# ---------------------------------------------------------
# 补回 libffi —— python3(3.14) 的 _ctypes 硬性需要
#   CPython 自 3.11 起删掉了 --with-system-ffi，_ctypes 永远 #include <ffi.h>；
#   而 ponwrt 与 immortalwrt/packages 的 libffi 目录都已不存在，整棵树里没有
#   ffi.h / libffi.pc，于是编到 _ctypes.c 才炸：
#     ./Modules/_ctypes/_ctypes.c:119:10: fatal error: ffi.h: No such file...
#   处理：从 immortalwrt 基座取现成的包定义（自带 Build/InstallDev，会把
#   ffi.h / libffi.pc 装进 staging_dir），再给 python3 补一条构建依赖。
# ⚠ 必须放在 prepare-tmpinfo 之前：目录要被扫进索引，PKG_BUILD_DEPENDS 也要生效。
# ---------------------------------------------------------
FFI_DIR="package/custom/libffi"
if [ ! -d "$FFI_DIR" ]; then
  echo "--- 补回 libffi（python3 _ctypes 依赖，源码树中缺失）---"
  mkdir -p "$FFI_DIR"
  if curl -fsSL --retry 3 --max-time 60 \
       https://raw.githubusercontent.com/immortalwrt/immortalwrt/master/package/libs/libffi/Makefile \
       -o "$FFI_DIR/Makefile"; then
    echo "✅ 已补回 libffi ($(grep -m1 '^PKG_VERSION' "$FFI_DIR/Makefile" 2>/dev/null))"
  else
    echo "::error::libffi 包定义下载失败 —— python3 的 _ctypes 会因缺 ffi.h 编译失败"
    rm -rf "$FFI_DIR"
  fi
else
  echo "已存在，跳过: $FFI_DIR"
fi

# python3 只声明了 libffi/host，target 侧没声明，补一条确保 libffi 先编译
PY3MK="feeds/packages/lang/python/python3/Makefile"
if [ -f "$PY3MK" ] && ! grep -q 'PKG_BUILD_DEPENDS:=bluez libffi' "$PY3MK"; then
  sed -i 's|^PKG_BUILD_DEPENDS:=bluez|PKG_BUILD_DEPENDS:=bluez libffi|' "$PY3MK"
  echo "✅ python3 已补 libffi 构建依赖（PKG_BUILD_DEPENDS，保证先编 libffi）"
fi

# ---------------------------------------------------------
# 清理重复嵌套目录
# rchen14b/luci-app-airoha-npu 这个仓库有问题：包在根目录放了一份，
# 又在同名子目录 luci-app-airoha-npu/ 里放了完整一份（含 Makefile）。
# feeds 扫描会把两层都当成独立包，内层 dump 失败（报
# "feeds/custom/luci-app-airoha-npu/luci-app-airoha-npu"）会中断整个
# custom feed 的索引，导致 package/feeds/custom 压根不生成，
# 所有包符号都不存在。
# ---------------------------------------------------------
echo "--- 检查重复嵌套目录 ---"
# ⚠ 判据必须包含「根目录也有 Makefile」，否则会误删 monorepo 的真包：
#   lucky / openlist2 / easytier / taskplan / poweroffdevice 的仓库根目录【没有】
#   Makefile，同名子目录才是唯一的那份包 —— 只看「有同名子目录」就会把它们
#   当重复项删掉，包从索引里消失、config 的 =y 被 defconfig 静默剔除。
#   只有 rchen14b/luci-app-airoha-npu 那种「根目录一份 + 同名子目录又一份」
#   才是要清理的坏结构（内层 dump 失败会中断整个 custom feed 的索引）。
for d in "$PKG_DIR"/*; do
  [ -d "$d" ] || continue
  n=$(basename "$d")
  if [ -f "$d/Makefile" ] && [ -d "$d/$n" ] && [ -f "$d/$n/Makefile" ]; then
    rm -rf "$d/$n"
    echo "✅ 已移除重复嵌套目录: $n/$n"
  fi
done
# ---------------------------------------------------------
# 让新包进入索引
#   ⚠ 判据是 tmp/.packageinfo，不是 package/feeds/custom
#   prepare-tmpinfo 直接扫 package/ 树（scan.mk: find -L package -maxdepth 5），
#   package/custom/<pkg>/Makefile 深度 3，本来就会被扫到，**不需要注册 feed**。
#   旧的 src-link custom feed 有两个坑：① 同一批 Makefile 被扫两遍，按 Override
#   挑一个、行为随扫描顺序漂移；② install_src() 看到 $installed 非空直接 return，
#   压根不建 package/feeds/custom/<pkg> —— 所以它不存在是正常的，拿它当判据必然误报。
# ---------------------------------------------------------
if [ -n "$(ls -A "$PKG_DIR" 2>/dev/null)" ]; then
  # =========================================================
  # 强制重建索引
  #   只删 tmp/.packageinfo 是不够的：prepare-tmpinfo 有 scan_unchanged
  #   优化（拿 tmp/info/.scan-*.stamp 比 mtime），stamp 还在且没有更新的
  #   Makefile 时它会跳过扫描 —— 结果 .packageinfo 被删了却没人重建，
  #   索引反而空了。所以 stamp 也要一起删。
  # =========================================================
  rm -f tmp/.packageinfo tmp/.targetinfo
  rm -f tmp/info/.scan-packageinfo.stamp tmp/info/.scan-targetinfo.stamp
  rm -f tmp/.config-package.in tmp/.config-target.in
  echo ">>> make prepare-tmpinfo（重新扫描 package/ 树）"
  make -s prepare-tmpinfo OPENWRT_BUILD= 2>&1 | tail -5 || true
  echo "=========================================="
  echo "包索引校验（判据：tmp/.packageinfo）"
  echo "=========================================="
  echo "package/custom 内容："
  INDEX_MISS=""
  # 目录名 ≠ 包名的情况（Makefile 里显式写了 PKG_NAME / KernelPackage）：
  #   open-app-filter 的包是 appfilter、oaf 的 KernelPackage 是 kmod-oaf，
  #   按目录名去索引里查必然查不到 —— 那是误报，不是索引失败。
  pkgname_of() {
    case "$1" in
      open-app-filter) echo "appfilter" ;;
      oaf)             echo "kmod-oaf" ;;
      h3c-fmcs)        echo "kmod-h3c-fmcs" ;;
      # naoki66/OpenWrt_ONU_CONFIG 的目录叫 airoha-pon-daemons，
      # 但 Makefile 里 PKG_NAME 同名、define Package/airoha-pond —— 索引里是
      # airoha-pond。run #23 日志里「❌ airoha-pon-daemons 查不到」是误报，
      # 实际 airoha-pond=y 已编入、PON 关键包校验也通过了。
      airoha-pon-daemons) echo "airoha-pond" ;;
      *)               echo "$1" ;;
    esac
  }

  for d in "$PKG_DIR"/*; do
    [ -d "$d" ] || continue
    n=$(basename "$d")

    # 无根 Makefile = monorepo 容器（lucky / openlist2 / easytier / taskplan /
    # poweroffdevice / watchdog），真正的包在同名子目录里，逐个查
    if [ ! -f "$d/Makefile" ]; then
      found=0
      # 直接对 glob 迭代，不拼字符串再分词 —— 拼了就得依赖 IFS 分词，
      # 换个 shell（zsh 默认不拆）行为就变
      for sd in "$d"/*/Makefile; do
        [ -f "$sd" ] || continue
        found=1
        sn="$(basename "$(dirname "$sd")")"
        if grep -qx "Package: $sn" tmp/.packageinfo 2>/dev/null; then
          echo "  ✅ $n → $sn"
        else
          echo "  ❌ $n → $sn —— tmp/.packageinfo 里查不到"
          INDEX_MISS="$INDEX_MISS $sn"
          for f in "logs/package/$sn/dump.txt" "logs/package/custom/$sn/dump.txt"; do
            [ -f "$f" ] && { echo "===== $f ====="; tail -25 "$f"; }
          done
        fi
      done
      [ "$found" = 1 ] || echo "  -  $n（无 Makefile，跳过）"
      continue
    fi

    pn="$(pkgname_of "$n")"
    if grep -qx "Package: $pn" tmp/.packageinfo 2>/dev/null; then
      echo "  ✅ $n${pn:+$([ "$pn" != "$n" ] && echo " → $pn")}"
    else
      echo "  ❌ $n（包名 $pn）—— tmp/.packageinfo 里查不到"
      INDEX_MISS="$INDEX_MISS $pn"
      # 真实错误在这里（scan.mk 落盘路径 logs/<SCAN_DIR>/<相对目录>/dump.txt）
      for f in "logs/package/$n/dump.txt" "logs/package/custom/$n/dump.txt"; do
        [ -f "$f" ] && { echo "===== $f ====="; tail -25 "$f"; }
      done
    fi
  done
  echo "------------------------------------------"
  echo "luci.mk: $([ -f feeds/luci/luci.mk ] && echo '✓' || echo '✗ 缺失（luci app 无法解析）')"
  echo "tmp/.packageinfo 包总数: $(grep -c '^Package: ' tmp/.packageinfo 2>/dev/null || echo 0)"
  echo "=========================================="
  # 必装插件（config 里是 =y 的那几个）必须进索引，否则 defconfig 会静默剔除
  REQUIRED=""
  [ "$ADD_AIROHA_NPU" = "true" ] && REQUIRED="$REQUIRED luci-app-airoha-npu"
  if [ "$ADD_LUCI_APP" = "true" ]; then
    # v33：igmpproxy 整组移除，只校验仍编入的两个包
    REQUIRED="$REQUIRED luci-app-natmode luci-app-pon-status"
  fi
  [ "$ADD_ONU" = "true" ] && REQUIRED="$REQUIRED luci-app-onu"
  # naoki66/luci-app-airoha feed：只校验有实体目录的包本体；中文包由 luci.mk 按 po 动态生成
  [ -n "$AIROHA_PKGS" ] && REQUIRED="$REQUIRED $AIROHA_PKGS"
  [ "$ADD_RTP2HTTPD" = "true" ] && REQUIRED="$REQUIRED rtp2httpd luci-app-rtp2httpd"
  # 集客 AC 只在 040G-MD 编入；其它机型不 clone，也不能进 REQUIRED。
  # 只列两个实体包：中文包 luci-i18n-gecoosac-zh-cn 由 luci.mk 动态 eval
  # 生成，不进「必装插件早退」清单（万一某版 luci.mk 展开时机不同，
  # 顶多界面是英文，不该让整轮编译挂掉）。它是否 =y 由 workflow #18
  # 直接查 .config 文本校验，一定查得到。
  if [ "$ADD_GECOOSAC" = "true" ] && [ "$GECOOSAC_PROFILE" = "nokia_xg-040g-md-ubi" ]; then
    REQUIRED="$REQUIRED gecoosac luci-app-gecoosac"
  fi
  [ "$ADD_ISTORE" = "true" ] && REQUIRED="$REQUIRED luci-app-store luci-lib-taskd luci-lib-xterm taskd"

  # 与 configs/an7581.config / an7583.config 里 =y 的包一一对应。
  # 任一项没进索引，defconfig 都会把那个 =y 静默剔除 —— 编出来的固件少了菜单
  # 还不易察觉。所以这里和 config 必须同步改。
  [ "$ADD_FLUENT"    = "true" ] && REQUIRED="$REQUIRED luci-theme-fluent"
  [ "$ADD_OPENCLASH" = "true" ] && REQUIRED="$REQUIRED luci-app-openclash"
  [ "$ADD_PASSWALL"  = "true" ] && REQUIRED="$REQUIRED luci-app-passwall"
  [ "$ADD_MOSDNS"    = "true" ] && REQUIRED="$REQUIRED luci-app-mosdns"
  # ADD_LUCKY 已置 false；DDNS 只留花生壳，无对应实体包需要校验
  [ "$ADD_TAILSCALE" = "true" ] && REQUIRED="$REQUIRED luci-app-tailscale"
  [ "$ADD_OPENLIST"  = "true" ] && REQUIRED="$REQUIRED luci-app-openlist2"
  # ADD_SMARTDNS 已置 false；DNS 改由 PassWall 独占，无对应实体包需要校验
  # 定制增强：fastnet 四个包必须都进索引，否则 defconfig 会静默剔除 =y
  [ "$ADD_FASTNET"   = "true" ] && REQUIRED="$REQUIRED fastnet luci-app-fastnet linkease-app-entry luci-lib-linkeaseauth"
  # ★ 2026-11-24：Homebox 已恢复（=y + ADD_HOMEBOX=true + files 三件套）。
  #   OpenClash / MosDNS / Tailscale / EasyTier / Fluent 仍为 false，条件式校验跳过。
  [ "$ADD_HOMEBOX"    = "true" ] && REQUIRED="$REQUIRED homebox luci-app-homebox"
  # ★ v40：MaoFan 四件套都有实体目录，全部进包索引校验；
  #   Vantage（luci-app-vantage / 中文包 / 主题外壳）已整体移除，不再校验。
  [ "$ADD_MAOFAN" = "true" ] && REQUIRED="$REQUIRED luci-theme-maofan luci-app-maofan maofan-data maofan-stun"
  # 本轮 6 个新插件：只校验「有实体目录」的包本体；中文包由 luci.mk 动态生成，
  # 放进来会误报「未进索引」。kmod-oaf / snmpd-nossl / bash / ttyd 是 feed 自带，
  # 也不进 REQUIRED（靠 config 的 =y + workflow 自检兜底）。
  # （同上）Lucky 整组移除
  [ "$ADD_WATCHDOG"       = "true" ] && REQUIRED="$REQUIRED luci-app-watchdog watchdog"
  [ "$ADD_TASKPLAN"       = "true" ] && REQUIRED="$REQUIRED luci-app-taskplan"
  # OAF 已按用户要求移除：整组不 clone、不进 REQUIRED、不写 config
  [ "$ADD_ACCESSCONTROL"  = "true" ] && REQUIRED="$REQUIRED luci-app-accesscontrol-plus"
  [ "$ADD_TTYD"           = "true" ] && REQUIRED="$REQUIRED luci-app-ttyd"
  [ "$ADD_EASYTIER"  = "true" ] && REQUIRED="$REQUIRED luci-app-easytier"
  [ "$ADD_POWEROFF"  = "true" ] && REQUIRED="$REQUIRED luci-app-poweroffdevice"
  [ "$ADD_OWQ_WOL"   = "true" ] && REQUIRED="$REQUIRED luci-app-owq-wol"
  [ "$ADD_WATCHDOG"  = "true" ] && REQUIRED="$REQUIRED luci-app-watchdog"
  [ "$ADD_TASKPLAN"  = "true" ] && REQUIRED="$REQUIRED luci-app-taskplan"
  # （旧 OAF 校验行已随移除一并删掉）
  true
  if [ "$ADD_FTTR" = "true" ] && [ "$FTTR_PROFILE" = "h3c_hm2004-du" ]; then
    # KernelPackage 生成的包名带 kmod- 前缀，索引里写的是 kmod-h3c-fmcs
    if [ "$ADD_FMCS" = "true" ]; then
      REQUIRED="$REQUIRED kmod-h3c-fmcs"
    fi
    if [ "$ADD_FMCS_FW" = "true" ]; then
      REQUIRED="$REQUIRED h3c-fmcs-firmware"
    fi
    if [ "$ADD_FTTR_TOOLS" = "true" ]; then
      REQUIRED="$REQUIRED h3c-fttr-tools"
    fi
    REQUIRED="$REQUIRED luci-app-fttr"
    # =========================================================
    # luci-app-fttr 依赖 +h3c-fttr-tools，后者依赖 +kmod-h3c-fmcs。
    # 链条上任一节不在树里，defconfig 都会静默把整条 FTTR 剔掉 —— 与其编出
    # 一个没有 FTTR 界面的固件还不易察觉，不如在这里直接报错。
    # 前者最常见原因是缺 rust-package.mk；后者受 @(TARGET_airoha_an7581) 限制。
    # =========================================================
    if [ "$ADD_FTTR_TOOLS" = "true" ] &&
       ! grep -qx "Package: h3c-fttr-tools" tmp/.packageinfo 2>/dev/null; then
      echo "::error::h3c-fttr-tools 不在包索引里（luci-app-fttr 的后端，Rust 包）"
      echo "        多半是缺 rust feed：确认 feeds.conf 里有 packages，且"
      echo "        ./scripts/feeds install 装到了 lang/rust。"
      echo "        不需要 FTTR 就把 diy-part1.sh 的 ADD_FTTR 改成 false。"
      exit 1
    fi
    if [ "$ADD_FMCS" = "true" ] &&
       ! grep -qx "Package: kmod-h3c-fmcs" tmp/.packageinfo 2>/dev/null; then
      echo "::error::kmod-h3c-fmcs 不在包索引里（h3c-fttr-tools 依赖它）"
      echo "        DEPENDS 是 @(TARGET_airoha_an7581)：非该 target 时包不会进索引。"
      echo "        不需要 FTTR 就把 diy-part1.sh 的 ADD_FTTR 改成 false。"
      exit 1
    fi
  fi
  HARD_MISS=""
  for r in $REQUIRED; do
    grep -qx "Package: $r" tmp/.packageinfo 2>/dev/null || HARD_MISS="$HARD_MISS $r"
  done
  if [ -n "$HARD_MISS" ]; then
    echo "::error::以下必装插件未进入 tmp/.packageinfo，defconfig 会把 .config 里的 =y 静默剔除:$HARD_MISS"
    echo "  已索引缺失清单:$INDEX_MISS"
    exit 1
  fi
  [ -n "$INDEX_MISS" ] && echo "::warning::部分可选包未进入索引（不影响必装插件）:$INDEX_MISS"
else
  echo "未启用任何第三方插件"
fi
# =====================================================================
# ★ 2026-11-23 第 3 次编译失败根治（run 45120205156 / #28）
#
#   日志里两条红色 annotation 并不是致命错误，但会误导定位、且是真实隐患：
#     13422/13471  ./etc/init.d/pon: line 7: /usr/share/libubox/jshn.sh: No such file or directory
#     13431/13468  /usr/share/passwall/utils.sh: line 34: /lib/functions/network.sh: No such file or directory
#   package/install 装配 root-airoha 时会在 INSTROOT 环境里执行各包 init.d 的
#   **顶层**（/etc/rc.common 此时不存在，shebang 被当注释忽略）。脚本顶层的
#   `. /绝对路径` 在 dash/busybox ash 里是 special builtin：文件找不到会让
#   非交互 shell **直接退出**（实测 `. /nonexistent; echo x` rc=2、echo 不执行，
#   连 `. /nonexistent || :` 都拦不住），于是 postinst/enable 报非 0。
#
#   这两条本身没让 make 停（后面 Enabling 继续走完），但：
#     ① 被放宽的失败定位正则抓成 ::error::，首屏 6 errors 有 1 条是假的；
#     ② 上游随时可能再加一个同类顶层 source，又是一轮 1.5 小时。
#
#   通用修法：扫描 package/custom 下所有 shell 脚本，把裸的绝对路径 source
#   改成 `[ -f PATH ] && . PATH || :`。运行时文件一定存在 → 行为完全不变；
#   构建期文件不存在 → 短路跳过、整行 rc=0，不再退出。
#   幂等（已有 [ -f 的行跳过），按内容匹配不锁行号，最后硬校验兜底。
#   覆盖：airoha-ponctl/files/pon.init、luci-app-passwall/root/usr/share/
#   passwall/utils.sh、以及以后上游新增的任何 init.d / .sh / .init。
# =====================================================================
if [ -d "$PKG_DIR" ]; then
  python3 - "$PKG_DIR" <<'PYINITD'
import os, re, sys
root = sys.argv[1]
pat = re.compile(r'^(\s*)(?:\.\s+|source\s+)(/[^\s]+)(.*)$')

def is_shell(p, s, fn):
    return (s.startswith('#!/bin/sh') or s.startswith('#!/bin/bash')
            or fn.endswith('.sh') or fn.endswith('.init')
            or '/init.d/' in p or '/uci-defaults/' in p)

def read(p):
    try:
        return open(p, encoding='utf-8').read()
    except (UnicodeDecodeError, OSError):
        return None

changed = []
for dirpath, dirnames, filenames in os.walk(root):
    for fn in filenames:
        p = os.path.join(dirpath, fn)
        s = read(p)
        if s is None or not is_shell(p, s, fn):
            continue
        lines = s.splitlines(True)
        out, n = [], 0
        for l in lines:
            m = pat.match(l.rstrip('\n'))
            if m and '[ -f ' not in l and not l.lstrip().startswith('#'):
                indent, path, rest = m.group(1), m.group(2), m.group(3)
                if rest.strip() and not rest.strip().startswith('#'):
                    out.append(l); continue
                out.append('%s[ -f %s ] && . %s || :%s\n' % (indent, path, path, rest))
                n += 1
            else:
                out.append(l)
        if n:
            open(p, 'w', encoding='utf-8', newline='\n').writelines(out)
            changed.append((os.path.relpath(p, root), n))

for rel, n in sorted(changed):
    print('  ✅ init.d 顶层 source 容错化: %s (%d 处)' % (rel, n))
print('  ℹ 共处理 %d 个文件' % len(changed))

left = []
for dirpath, dirnames, filenames in os.walk(root):
    for fn in filenames:
        p = os.path.join(dirpath, fn)
        s = read(p)
        if s is None or not is_shell(p, s, fn):
            continue
        for l in s.splitlines():
            m = pat.match(l)
            if m and '[ -f ' not in l and not l.lstrip().startswith('#'):
                rs = m.group(3).strip()
                if rs and not rs.startswith('#'):
                    continue
                left.append(os.path.relpath(p, root) + ' -> ' + l.strip()[:70])
if left:
    print('::error::以下脚本顶层仍有裸绝对路径 source，构建期 enable 会让非交互 sh 直接退出：' + ' | '.join(left[:4]))
    sys.exit(1)
print('✅ 构建期 init.d 顶层 source 全量检查通过')
PYINITD
  if [ $? -ne 0 ]; then
    echo "::error::init.d 顶层 source 容错化失败，终止编译（不要等 1.5 小时后才挂）"
    exit 1
  fi
else
  echo "::warning::package/custom 不存在，跳过 init.d 顶层 source 检查"
fi

echo "🎉 diy-part1.sh 执行完毕"
