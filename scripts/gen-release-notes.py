#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
gen-release-notes.py —— v26「一个下载页」统一说明生成器。

profile=both 时 build 的两个 matrix job 各自把最终 .config 与固件上传为
artifact；publish job 把它们重命名成「<机型>_sysupgrade_<TS>.itb /
<机型>_uboot-recovery_<TS>.itb」，然后调用本脚本生成**一份** release.txt。

所以下载页要改文案，只改这一个文件，不用再分机型维护两份日志。
下载表为「机型 / 用途 / 文件」三列（每台两行），并附「N 个包共用什么、差什么」。
★ v38：文案按【本次实际发布的机型数与 .itb 数】动态渲染。
  profile=both → 2 机型 / 4 个包；单机型 → 1 机型 / 2 个包。
  以前写死「双机 / 两台 / 四个包」，单机型发布时下载页会显示不存在的另一台
  机型对比，正是用户说的「界面显示跟实际不一样」。
插件清单从每个机型随 artifact 带来的 `firmware.config`（即最终 .config）
实读，不手抄；两台都有配置时取交集作「公共插件」、差集作「机型差异」；
单机型时只列该机型插件，不输出机型对比表。

环境变量：
  FW_OUT        重命名后的固件目录（*.itb / *.config / *.commit / sha256sums）
  RELEASE_TXT   输出 release.txt 绝对路径
  BUILD_TIME     编译时间（Asia/Shanghai）
  RELEASE_TAG   本次统一 tag
  FW_TS         文件名时间戳 YYYYMMDD-HHMM
  DEVICES       本次实际发布的机型中文名（publish job 汇总）
  顶层 env 继承：REPO_URL / REPO_BRANCH / SOC / KEEP_FW_RELEASES
"""

import glob
import os
import re

FW_OUT = os.environ['FW_OUT']
OUT = os.environ['RELEASE_TXT']
BUILD_TIME = os.environ.get('BUILD_TIME', '')
TAG = os.environ.get('RELEASE_TAG', '')
TS = os.environ.get('FW_TS', '')
DEVICES = os.environ.get('DEVICES', '')
REPO_URL = os.environ.get('REPO_URL', 'https://github.com/pbs05/ponwrt')
BRANCH = os.environ.get('REPO_BRANCH', 'master')
SOC = os.environ.get('SOC', 'an7581')
KEEP = os.environ.get('KEEP_FW_RELEASES', '5')

DEV = {
    'HG5585F-CT': ('fiberhome_hg5585f-ct',
                   '烽火 HG5585F-CT 电信版（XG-PON 网关，MT7916D WiFi）'),
    'XG-040G-MD': ('nokia_xg-040g-md-ubi',
                   'Nokia XG-040G-MD（UBI，双 USB，无 WiFi）'),
}
# 下载表用短名，避免三列表在手机竖屏被机型全称挤爆
DEV_SHORT = {'HG5585F-CT': '烽火 HG5585F-CT',
             'XG-040G-MD': 'Nokia XG-040G-MD'}
# 只允许这三个机型专属差异；workflow 的 Validate configuration 已硬校验
LUCI_RE = re.compile(r'^luci-(app|theme|mod|i18n)-')
# 编译期硬校验只放行这两个 040G-MD 专属的 LuCI 包
GECOOSAC_RE = re.compile(r'^luci-(app|i18n)-gecoosac(-zh-cn)?$')


def parse_cfg(path):
    sel = set()
    with open(path, encoding='utf-8', errors='replace') as f:
        for line in f:
            m = re.match(r'^CONFIG_PACKAGE_([A-Za-z0-9_.+-]+)=y', line.strip())
            if m:
                sel.add(m.group(1))
    return sel


cfgs = {}
for p in sorted(glob.glob(os.path.join(FW_OUT, '*.config'))):
    short = os.path.basename(p)[:-len('.config')]
    cfgs[short] = parse_cfg(p)

# 实读不到（artifact 里没带 firmware.config）时回退读仓库 configs/
if not cfgs:
    for short, (profile, _) in DEV.items():
        p = os.path.join(os.environ.get('GITHUB_WORKSPACE', '.'),
                         'configs', profile + '.config')
        if os.path.isfile(p):
            cfgs[short] = parse_cfg(p)

common = set.intersection(*cfgs.values()) if cfgs else set()
a_only = sorted(cfgs.get('HG5585F-CT', set()) - cfgs.get('XG-040G-MD', set()))
b_only = sorted(cfgs.get('XG-040G-MD', set()) - cfgs.get('HG5585F-CT', set()))

# 扫描实际发布的文件，按机型分组
files = {'sysupgrade': {}, 'uboot-recovery': {}}
for p in sorted(glob.glob(os.path.join(FW_OUT, '*.itb'))):
    name = os.path.basename(p)
    m = re.match(r'^(.+?)_(sysupgrade|uboot-recovery)_(\d{8}-\d{4})\.itb$', name)
    if m and m.group(2) in files:
        files[m.group(2)][m.group(1)] = (name, os.path.getsize(p))

# ---- v38：按实际产物渲染，不再假设一定是 2 机型 / 4 个包 ----
N_IMG = sum(len(v) for v in files.values())
N_DEV = len({k for v in files.values() for k in v}) or len(cfgs)
SINGLE = N_DEV < 2
CN_DEV = '1' if SINGLE else '2'
CN_IMG = '两个' if N_IMG <= 2 else '四个'

commit = ''
for p in sorted(glob.glob(os.path.join(FW_OUT, '*.commit'))):
    commit = open(p, encoding='utf-8', errors='replace').read().strip().splitlines()[0]
    if commit:
        break
if not commit:
    commit = '见 Artifact 内 config.buildinfo'

o = open(OUT, 'w', encoding='utf-8')
w = o.write

w('# AN7581 %s固件 · %s\n\n' % ('' if SINGLE else '双机', BUILD_TIME))
if SINGLE:
    w('> **本次只编译 1 台机型，一个下载页、2 个文件**：'
      '直接升级固件 + UBOOT 刷机固件。\n')
else:
    w('> **一个下载页，两台机器，每台两个文件**：直接升级固件 + UBOOT 刷机固件。\n')
w('> 文件名末段 `%s` 是编译时间（Asia/Shanghai）；两个都是裸 `.itb` 普通文件，'
  '**没有压缩包、不用解压**。\n' % (TS or 'YYYYMMDD-HHMM'))
w('> 本次发布机型：%s\n\n' % (DEVICES or ' / '.join(DEV[k][1] for k in DEV)))

w('| 项目 | 内容 |\n|------|------|\n')
w('| 适用光猫 | %s |\n' % (DEVICES or ' / '.join(DEV[k][1] for k in DEV)))
w('| SoC | `%s` |\n' % SOC)
w('| 编译时间 | %s |\n' % BUILD_TIME)
w('| 源码 | %s @ `%s` (`%s`) |\n' % (REPO_URL, BRANCH, commit))
w('| 内核 / 包管理 | Linux 6.18 / apk（全量签名） |\n')
w('| Release tag | `%s` |\n\n' % TAG)

# ---------------------------------------------------------------- 下载表
# 三列表（机型 / 用途 / 文件）：每台两行，一眼看清刷哪个文件，
# 不再把两个用途横向塞进同一行；参考其它固件发布页的做法。
w('## 下载与校验\n\n')
w('| 机型 | 用途 | 文件 |\n|------|------|------|\n')
USE = [('sysupgrade', '系统内升级'),
       ('uboot-recovery', 'UBOOT / TTL 首次刷机')]
for short, (_, cn) in DEV.items():
    for kind, label in USE:
        f = files[kind].get(short)
        if not f:
            continue
        w('| %s | %s | `%s` |\n'
          % (DEV_SHORT.get(short, cn), label, f[0]))
w('\n')
w('### %s包共用什么、差什么\n\n' % CN_IMG)
w('| 对比 | 共用 | 差什么 |\n|------|------|--------|\n')
if not SINGLE:
    w('| 两台机型之间 | 同一次编译、同一源码提交、同一软件层（LuCI 插件 / 主题 / '
      '语言包逐项一致）、同一出厂默认（IP / 账号 / DNS / NTP / IPv6 / 主题 / '
      '完整时间格式 / Snooping / STP） | 只有板级硬件包：烽火多 MT7916D WiFi 与 PON 驱动；'
      'Nokia 多 PHY 固件与集客 AC 中文版 |\n')
w('| 两类固件之间 | 同一 rootfs、同一编译时间 | `sysupgrade` = squashfs 直接升级；'
  '`uboot-recovery` = initramfs FIT，给 U-Boot / TTL 用。底座每机型只产这两个镜像，'
  '发布时仅重命名 |\n')
w('| 该刷哪个 | — | **日常升级** → 系统内升级；**从原厂首次刷 / 变砖** → '
  'UBOOT / TTL 首次刷机 |\n\n')
w('- 本次 %d 个都是裸 `.itb` 普通文件，**无压缩包、不用解压**；'
  '文件名末段 `%s` 是编译时间。\n'
  % (N_IMG, TS or 'YYYYMMDD-HHMM'))
w('- SHA256 见同页 `sha256sums`（只列本次上传的 `.itb`）；`config.buildinfo` / '
  '`profiles.json` / 原始文件名仍在本次 run 的 Artifact 里。\n')
w('- ⚠ 跨版本 sysupgrade **不要勾「保留配置」**：旧 `/etc/config/*` 会盖掉'
  '账号、DNS、NTP、IPv6、主题等出厂默认。\n\n')

# ---------------------------------------------------------------- 出厂默认
w('## 出厂默认%s\n\n' % ('' if SINGLE else '（两台完全一致）'))
w('| 项 | 值 |\n|----|----|\n')
rows = [
    ('管理地址', '`http://192.168.1.1`'),
    ('账号 / 密码', '`root` / `admin`'),
    ('时区', 'Asia/Shanghai（UTC+8）'),
    ('内网 NTP', '本机 `192.168.1.1:123`，DHCP option 42 自动下发；'
     '上游 ntp.aliyun.com / time1.cloud.tencent.com / cn.pool.ntp.org'),
    ('**完整时间格式**', '✅ **已默认勾上**：`clock_timestyle=1`（显示完整时区名/完整时间）'
     ' + `clock_hourcycle=h23`（24 小时制）。LuCI「系统 → 系统」时间区可见'),
    ('IPv6', '**全关**：内核栈未编；启用 IPv6 / 委派 IPv6 前缀 / '
     '**IPv6 源路由 `sourcefilter`** / RA / DHCPv6 / NDP / ULA 前缀 / '
     '默认 DUID / WAN6 与 IPv6 隧道接口全部关闭。v39 起由 '
     '`hotplug.d/net/98-factory-defaults` 在每次 net 事件复核，'
     '不再只靠 uci-defaults 跑一次（保留配置升级也不会复活）'),
    ('DHCP 租期', '`2h`（LuCI「网络 → 接口 → LAN → DHCP 服务器 → 常规设置 → 租期」）'),
    ('双频无线同步', '「**网络 → 双频同步设置**」：一处填 SSID / 密码 / 加密，'
     '2.4G + 5G 所有无线接口同时生效；可填 5G 后缀实现分开命名。'
     '不改信道 / 频宽 / 国家码'),
    ('DNS', 'PassWall 独占（chinadns-ng 分流）；SmartDNS 已移除；'
     '系统仅 `dnsmasq` 发 DHCP + 缓存，不配上游'),
    ('主题 / 语言', '**MaoFan 猫点饭**（v40 换用，Apache-2.0，每次编译自动同步'
     '最新 tag，当前基线 `v1.2.0`）/ 简体中文；Bootstrap 保留作最终 fallback；'
     '**Vantage 与 ARGON 全停用**'),
    ('首页仪表盘', '**`luci-app-maofan`**（MaoFan 自带，注册左侧第一个「主页」）：'
     '主题外壳与仪表盘是同一项目、共用一套 CSS，**不存在 ARGON × Vantage 的'
     '特异性冲突**，v35~v39 的兼容补丁已全部删除。配套 `maofan-data` 采集器'
     '（开机 enable 已由出厂默认做实）与 `maofan-stun` NAT 探测一起编入'),
    ('网页终端', '**`ttyd` :7681 已修「无法连接」**：出厂 `enable=1` / `port=7681` / '
     '`command=/bin/login` / **不写 interface**（监听 0.0.0.0），'
     '`firewall.ttyd_lan` 只放行 LAN；开机 enable+restart'),
    ('PassWall', '**已装但未自动启用**（固件不预置节点，不是故障）。'
     '三步：① 节点订阅→更新 ② 节点列表→选节点 ③ 基本设置→勾「启用」'),
    ('服务自启', '`cron`、`sysntpd`（UDP 123）、**`ttyd`（:7681）**、`rtp2httpd`（:4022）、'
     'Homebox（:3300）、p910nd USB 打印（:9100）、上网时间控制 Plus'),
    ('组播 / 防火墙', '**IGMP（IP 协议 2）+ 目的 `224.0.0.0/4` 的 UDP 已放行**：'
     '`multicast-allow.nft`（input 链，priority -10）+ fw4 原生规则 '
     '`mcast_allow_udp_fwd`（含 forward）。所有桥 IGMP Snooping + Querier、'
     '逐端口 mrouter/fast_leave、无线 to_unicast 保持开启'),
    ('igmpproxy', '**已整组移除**（`igmpproxy` / `luci-app-igmpproxy` 不编入）：'
     '它会与 `rtp2httpd` 抢 IGMP 加入。组播订阅由 rtp2httpd 自己完成；'
     '只留 `omcproxy`（luci-app-onu 硬依赖，默认不自动启用）'),
    ('IPTV VLAN（v39）', '`pon0.2208` + `pon0.3801`（802.1Q）→ 桥 **`br-iptv`** '
     '（两个 VLAN 都加入 ports）→ 接口 **`IPTV`**（`device=br-iptv` / `proto none`）'
     '→ zone `iptv`（input ACCEPT / forward REJECT）。v39 逐项幂等补全，'
     '去掉「sysfs 探测门控」与「iptv 存在就整段跳过」两个导致桥建不出来的旧判断'),
    ('IGMP Querier（v34）', '所有 bridge device `multicast_querier=1` + '
     '`query_interval=6000`（60s）；sysfs 补桥自身 `multicast_router=2`。'
     'Snooping 无 Querier 时 MDB 约 125s 老化，IPTV 两分钟断流'),
    ('rtp2httpd 启动', '出厂 `disabled=0` / 仅 `4022` / 不写 `option verbose` / '
     '`upstream_interface=br-iptv`。`active with no instances` 是 disabled=1 导致 '
     'init.d `return 1`，**不是 5140/4022 被占或被禁**'),
    ('需手动启用', 'PassWall、花生壳 DDNS、rtp2httpd 节目源（M3U / `external_m3u`）、'
     '按需在 ONU 菜单启用 omcproxy 组播路径；VLAN 需 OLT 侧已透传'),
    ('DHCP Snooping', '已启用：br-lan 桥层丢弃私设 DHCP 的 OFFER/ACK'),
]
for k, v in rows:
    w('| %s | %s |\n' % (k, v))
w('\n> 以上由 `files/etc/uci-defaults/` 首启写入；'
  '完整参数与操作见仓库 `固件修复与配置总览.md`。\n\n')

# ---------------------------------------------------------------- 插件清单
GROUPS = [
    ('PON / 光猫', ['luci-app-onu', 'luci-app-pon', 'luci-app-iptv',
                    'luci-app-pon-status', 'luci-app-rtp2httpd']),
    ('Airoha 硬件 / 状态', ['luci-app-airoha-npu', 'luci-app-natmode']),
    ('网络 / 代理 / DNS', ['luci-app-passwall', 'luci-app-nft-qos',
                          'luci-app-ddns', 'luci-app-fastnet']),
    ('系统 / 工具 / 管控', ['luci-app-ttyd', 'luci-app-watchdog',
                            'luci-app-taskplan', 'luci-app-accesscontrol-plus',
                            'luci-app-package-manager', 'luci-app-firewall',
                            'luci-app-poweroffdevice', 'luci-app-owq-wol']),
    ('内网测速', ['luci-app-homebox']),
    ('USB 打印', ['luci-app-usb-printer', 'luci-app-p910nd']),
    ('主题 / 首页仪表盘', ['luci-theme-maofan', 'luci-app-maofan', 'maofan-data',
                        'maofan-stun', 'luci-theme-bootstrap']),
]
w('## 内置插件（由最终 .config 实读）\n\n')
w('| 分类 | 编入的 LuCI 包 |\n|------|--------------------|\n')
listed = set()
for gname, pkgs in GROUPS:
    hit = [p for p in pkgs if p in common]
    listed.update(hit)
    if hit:
        w('| %s | %s |\n' % (gname, ' '.join('`%s`' % p for p in hit)))
other = sorted(p for p in common
               if (p.startswith('luci-app-') or p.startswith('luci-theme-')
                   or p.startswith('luci-mod-')) and p not in listed)
if other:
    w('| 其他 | %s |\n' % ' '.join('`%s`' % p for p in other))
i18n = sorted(p for p in common if p.startswith('luci-i18n-') and p.endswith('-zh-cn'))
if SINGLE:
    w('\n- 简体中文包：`%d` 个；以上为本机型实际编入的 LuCI 包，'
      '出厂设置两台机型共用同一套 `files/`。\n' % len(i18n))
else:
    w('\n- 简体中文包：`%d` 个；两台的 LuCI 插件与出厂设置逐项对齐，'
      '差异只在下面「仅机型差异」表里列出。\n' % len(i18n))
w('- 文件传输：`系统 → 文件传输`（可传到 `/www`）；状态页：LuCI 概览。\n\n')

# ---------------------------------------------------------------- 机型差异
# ★ v49：按「实际编译机型数」判定，不再看 configs/ 里有几份 config。
#   cfgs 回退读仓库两份 config 时，单机型发布也会列出两台差异表，
#   与页面「本次只编译 1 台机型」自相矛盾（v38 动态渲染的残留错配）。
if SINGLE:
    w('## 仅机型差异\n\n')
    w('> 本次只编译一台机型，下载页只有该机型的两个固件；'
      '`profile=both` 双机并行时这里会列出两台的 LuCI 插件与硬件差异。\n\n')
else:
    w('## 仅机型差异（其余全部一致）\n\n')


    def split_diff(items):
        """把差集拆成「LuCI 插件」与「硬件/内核包」两组"""
        return ([p for p in items if LUCI_RE.match(p)],
                [p for p in items if not LUCI_RE.match(p)])


    luci_a, hw_a = split_diff(a_only)
    luci_b, hw_b = split_diff(b_only)
    w('| 机型 | 多出的 LuCI 插件 | 多出的硬件 / 内核包 |\n')
    w('|---|---|---|\n')
    w('| 烽火 HG5585F-CT | %s | %s |\n' % (
        ' '.join('`%s`' % p for p in luci_a) or '—',
        ' '.join('`%s`' % p for p in hw_a) or '—'))
    w('| Nokia XG-040G-MD | %s | %s |\n' % (
        ' '.join('`%s`' % p for p in luci_b) or '—',
        ' '.join('`%s`' % p for p in hw_b) or '—'))
    w('\n- 烽火多出的硬件包来自 MT7916D WiFi 与该机型 PON 光模块驱动；'
      'Nokia 多出的来自集客 AC 本体与该机型 PHY 固件 —— 都是板级差异，不是插件漂移。\n')
    w('- 两台的 **LuCI 插件、主题、语言包与 `files/` 出厂设置逐项一致**，'
      '这就是「一个下载页只写一份日志」的前提。\n')

    luci_extra = [p for p in luci_a + luci_b if not GECOOSAC_RE.match(p)]
    if luci_extra:
        w('\n> ⚠ 检测到白名单外的 LuCI 差异：%s —— 编译期应已被 '
          'Validate configuration 拦下，请核对 `configs/`。\n'
          % ' '.join('`%s`' % p for p in luci_extra))
    w('\n> 编译期硬校验**只比 LuCI 层**（`luci-app-` / `luci-theme-` / '
      '`luci-mod-` / `luci-i18n-`），只允许 `luci-app-gecoosac` 与 '
      '`luci-i18n-gecoosac-zh-cn` 两个 040G-MD 专属包；'
      'kmod / 无线驱动 / PHY 固件属于硬件差异，不参与校验。\n\n')


# ---------------------------------------------------------------- 收尾
w('## 发布记录与保留\n\n')
w('- 本次发布在仓库 `RELEASES.md` 追加一行；说明正文由 '
  '`scripts/gen-release-notes.py` 统一生成（只维护这一处）。\n')
w('- GitHub Release 长期有效；为控制体积只保留最近 `%s` 次发布'
  '（每次一个下载页，本次含 %s 台 × 2 个 `.itb`），更早的 `fw-*` 自动删除。\n'
  % (KEEP, CN_DEV))
w('- 同次编译的 Artifact 另存 90 天，里面有未改名的原始固件与 buildinfo。\n')
o.close()
print('✅ 统一 release.txt 已生成：%d 个机型 / %d 个 .itb / %d 个 sysupgrade / %d 个 uboot-recovery / %s'
      % (N_DEV, N_IMG, len(files['sysupgrade']), len(files['uboot-recovery']),
         '单机型文案' if SINGLE else '双机型文案'))
