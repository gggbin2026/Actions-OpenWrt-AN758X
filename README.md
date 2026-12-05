# PonWrt CI — Airoha AN758x 光猫固件（自用）

> 源码：[pbs05/ponwrt](https://github.com/pbs05/ponwrt) @ `master`（Linux 6.18 / apk 全量签名）
> Fork 自：[qwe-qaq/Actions-OpenWrt-AN758X](https://github.com/qwe-qaq/Actions-OpenWrt-AN758X)
>
> ⚠ **本仓库已重度定制，不是上游镜像**。上游 README 里「全部插件默认开启 /
> `all` = 全机型 / 改两个通用 config / tag 每次覆盖旧 Release / ARGON 主题 /
> `tar.zst` 压缩包」这套介绍**早已不适用**，一切以本文件与
> [`固件修复与配置总览.md`](固件修复与配置总览.md) 为准。

## 一句话

只维护 **两台 AN7581 光猫**，一次 `profile=both` 并行编译，汇总成**一个下载页**：

| 机型 | 系统内升级 | UBOOT / TTL 首次刷机 |
|---|---|---|
| 烽火 HG5585F-CT 电信版（MT7916D WiFi） | `HG5585F-CT_sysupgrade_<时间>.itb` | `HG5585F-CT_uboot-recovery_<时间>.itb` |
| Nokia XG-040G-MD（UBI，双 USB，无 WiFi） | `XG-040G-MD_sysupgrade_<时间>.itb` | `XG-040G-MD_uboot-recovery_<时间>.itb` |

四个都是**裸 `.itb` 普通文件，无压缩包、不用解压**；另附一个 `sha256sums`。
Release tag 形如 `fw-bundle-20261205-0815-r<run>a1`，**只保留最近 5 次发布**。

> v31 起这条策略是「做实」的：每次 `publish` 成功后自动列出全部 `fw-*`、
> 按创建时间倒序删到第 5 个、删完**再复核一次实际剩余数**；删除失败会打
> `::warning::` 并把原因打进日志，不再出现「日志说清理了、页面还挂着 9 条」。
> `RELEASES.md` 也同步裁到 5 行；历史遗留的缓存 Release 单独识别后自动清掉。
> 不需要手动操作，编译成功即执行。

## 怎么编译

Actions → **Build PonWrt** → Run workflow：

| 输入 | 取值 |
|---|---|
| `profile` | **`both`**（推荐，两台并行）或 `fiberhome_hg5585f-ct` / `nokia_xg-040g-md-ubi` |
| `scope` | `firmware` |
| `ignore_cache` | `false`（工具链缓存照常复用） |
| `prebuilt_host` | `true`（默认，快 1.5~2.5 小时） |

`both` 时流程是 `build × 2`（各自独立 VM、独立 artifact）→ **`publish`**（统一下载、
重命名、生成一份说明、发唯一一个 Release）→ `cache-rollover`。单机型也走同一个
publish。`profile=all` **已停用**，选了会直接在配置校验处 `::error::` 早退。

刷机前用 AN758x-Stock2UBI 备份原厂 flash 与 PON / 校准数据；跨版本 sysupgrade
**不要勾「保留配置」**，否则旧 overlay 会盖掉账号、DNS、NTP、IPv6、主题等出厂默认。

## 出厂默认（两台完全一致）

| 项 | 值 |
|---|---|
| 管理地址 | `http://192.168.1.1` · `root` / `admin` · SSH :22 |
| 主题 / 语言 | **Vantage 主题**（不含仪表盘 app）/ 简体中文；Bootstrap 仅作 fallback，ARGON 不编 |
| 时区 / 时间 | Asia/Shanghai；**完整时间格式已勾**（`clock_timestyle=1` + 24 小时制） |
| 内网 NTP | 本机 `192.168.1.1:123` 作服务端，DHCP option 42 自动下发 |
| DNS | PassWall 独占（`chinadns-ng`）；SmartDNS 整组移除；`dnsmasq` 只发 DHCP + 缓存，不配上游 |
| IPv6 | 全关（内核栈、DUID、ULA、WAN6、RA/DHCPv6/NDP）；DHCP **顺序分配 IP** 开启 |
| 无线 | 2.4G / 5G 信道均 `auto`；2.4G 20/40MHz 同支持，5G 160MHz；国家码 CN |
| 组播 | 所有桥 IGMP Snooping + Querier（60s）、逐端口 mrouter/fast_leave、无线 to_unicast；`igmpproxy` + `omcproxy` 双代理保留（**别在同一上行同时启用**） |
| STP（生成树） | **明确关闭**（所有桥 `stp=0` + `stp_state=0`），与 IGMP/DHCP Snooping 互不影响 |
| DHCP Snooping | 已启用：桥层丢弃私设 DHCP 的 OFFER/ACK，有线和 WiFi 一视同仁 |
| PassWall | 已装但**不自动启用**（不预置节点）：节点订阅 → 选节点 → 勾「启用」 |
| 需手动启用 | 花生壳 DDNS、组播上游二选一、rtp2httpd 节目源 |
| 开箱自启 | `cron` / `sysntpd` / Homebox(:3300) / rtp2httpd(:4022) / p910nd(:9100) / 上网时间控制 Plus / ttyd(:7681) |

端口：22 / 53 / 80 / 123 / 1070 / 3300 / **4022** / 60650（仅 040G-MD 集客 AC）/ 7681 / 9100。
集客 AC 控制器（`luci-app-gecoosac` 中文版）**只装在 040G-MD**，密码 `admin`，
只管刷了集客固件的第三方 AP；5585F-CT 自带 WiFi 走原生无线，不受它管。

## 内置插件（概览，精确清单由下载页从最终 `.config` 实读）

- PON / 光猫：`luci-app-onu`、`luci-app-pon-status`、`luci-app-igmpproxy`、`luci-app-rtp2httpd`
- 硬件 / 状态：`luci-app-airoha-npu`、`luci-app-natmode`、PPE 硬件流卸载
- 网络 / 代理：`luci-app-passwall`、`luci-app-ddns`（只留花生壳）、`luci-app-fastnet`、`luci-app-nft-qos`
- 系统 / 工具：`luci-app-ttyd`、`taskplan`、`watchdog`、`accesscontrol-plus`、`homebox`、
  `usb-printer`、`package-manager`、`系统 → 文件传输`（自托管，可传到 `/www`）
- 已剔除：iStore、Lucky、OpenClash、MosDNS、SmartDNS、Tailscale、EasyTier、Fluent、OAF、
  Airoha feed 四包、Vantage 仪表盘 app、ARGON 主题

## 仓库结构（已精简）

```
.github/workflows/   5 个工作流；build-ponwrt.yml 是主流程
configs/             2 份主力机型 config（其余为上游遗留，不参与构建）
files/               出厂默认脚本、nftables 片段、LuCI 页面（两台共用）
custom/              Vantage / 集客 AC 的静态覆盖层（编译期 cp）
scripts/             构建、缓存、发布脚本 + check-upstream.sh
tools/               已刷机用的一键脚本（原根目录散文件已归拢）
README.md            本文件
固件修复与配置总览.md  唯一综合文档：插件 / 服务 / 端口 / 修复历史 / 核查 / 操作
RELEASES.md          机器自动写：每次成功发布追加一行，勿删
```

> ⚠ v29 的「精简」不是上传就自动生效：上传后要在仓库里执行一次
> `sh 仓库精简.sh`（脚本会自删），才会删 6 份旧文档、把 9 个现机脚本归拢到
> `tools/`。**只传文件不跑脚本，根目录仍是 9 个 `.md`**。v31 包里带着这个脚本。

`configs/an7581.config` / `an7583.config` 保留是因为 `warm-cache.yml` 会用
`configs/<SoC>.config`；其余机型 config 不参与任何构建，可从上游取回。

## 与上游仓库的关系（重要）

本仓库 fork 自 `qwe-qaq/Actions-OpenWrt-AN758X`，长期落后上游若干提交，但
**主 workflow 与两份 config 是我们自己的定制版，行数、修复量都超过上游**，
不能整体同步覆盖。已确认「上游是旧版、我们更优」的文件：

- `build-ponwrt.yml`：上游仍是单机型发布、`all` 全机型、时间戳带 `(Shanghai)` 括号
- `warm-cache.yml`：上游没有「预热时剔除已删除插件」的修复
- `scripts/defconfig.sh`：上游没有 warning 精准分流（我们只报涉及 `=y` 包的缺失）
- 两份主力 config、两份 diy、`files/` 全部出厂脚本

**上游其实有两层，都要比**：

| 层 | 仓库 | 我们跟的是 |
|---|---|---|
| 云编译配置 | `qwe-qaq/Actions-OpenWrt-AN758X` | 只摘取可借鉴的修复，不整体同步 |
| **固件源码** | `pbs05/ponwrt@master` | **workflow 每次 `git clone`，内核 / 无线驱动修复自动跟随** |
| 固件源码（实验） | `qwe-qaq/ponwrt@master` | 仅 `source=fork` 时才用；含 WED / NPU-MT7916 / PPE 补丁 |

```sh
sh scripts/check-upstream.sh                 # 两层都比对（只读、exit 0）
SKIP_SOURCE=1 sh scripts/check-upstream.sh  # 只比配置层
```

它会列出配置层四类差异 + 上游最近提交 + **源码层 fork 独有的内核/无线/NPU/PPE 提交**，
以及「本仓库独立修复，禁止覆盖」清单。可借鉴的合并进来（例如已合并的
`cache-clean.yml` 的 `mode=runs` 清理构建历史），会破坏现状的一律不照搬：

| 上游默认 | 为什么不能照搬 |
|---|---|
| `release_backup` 默认 `true` | 会让 1.1 GB 缓存文件回到下载页 |
| `profile=all` 全机型 | 通用 config 未同步，会在去重校验处失败 |
| 固件打成 `tar.zst` | 用户要求两个裸 `.itb` 并列、无压缩包 |
| ARGON 主题 / 仪表盘 app | 已换 Vantage 主题，且 app 已移除 |
| **固件源码直接切 `source=fork`** | DTS 要 MT7916 专用 NPU 固件、缓存全失效、WED 是实验特性，见下 |

### 内核 / 无线：已经吃到的，和暂时不吃的

默认源码 `pbs05/ponwrt@master` 是每次编译现 clone 的，所以**官方合进 master 的
内核与无线修复会自动进固件**，不需要手工合并。当前已包含：

- `mt7916-cpu-affinity`（MT7916 TX / NAPI 绑核，11-12 合入）
- 6.18.60 bridge flowtable / netfilter / mt7530 补丁刷新
- `mt7530: trap BPDU and LLDP frames to conduit on EN7581`
- PPE 硬件流卸载、NPU 通用固件、`airoha-en7581-npu-firmware`

本仓库自己的优化：内核 `CC_OPTIMIZE_FOR_PERFORMANCE`、Stack Protector、
squashfs 1024 KiB、`CONFIG_KERNEL_IP_MROUTE`（组播）、IPv6 全关；无线侧国家码 CN、
2.4G/5G 信道 `auto`、2.4G HE40、5G HE160（不支持回落 HE80）、`country_ie=1`；
桥侧 IGMP Snooping + Querier、逐端口 mrouter / fast_leave、无线 to_unicast、STP 关闭。

**fork 源码（`qwe-qaq/ponwrt`）比官方新两周**（11-30），多出 21 个文件：
AN7581 WED 支持、PPE 直接 CPU 编程、NPU mailbox 竞态修复、MT7916 98K RX-only
NPU 固件与 DTS、FTTR/VLAN 802.1ad 补丁等。这批**默认不吃**，原因：
fork 的 HG5585F-CT DTS 已 include `an7581-npu-mt7916-wlan.dtsi`，要求
`en7581_MT7916_npu_*.bin`，而我们 config 装的是通用 `en7581_npu_*.bin`，
只改 `source` 会让 NPU probe 失败；切过去还得同步换固件包、先预热缓存
（源码 slug 变 → 工具链缓存全失效）；WED 是 opt-in 内核符号且会失去 WiFi AQL。
详见 [`固件修复与配置总览.md`](固件修复与配置总览.md) 的 v30 专节。

## 构建缓存

一份缓存 = `staging_dir/host*`（工具）+ `staging_dir/tool*`（交叉编译器）+ `.ccache`，
key 含源站 / 分支 / SoC / host 模式 / 上游提交号；`cache-keepalive.yml` 每 3 天
真实恢复一次避免 7 天回收；`cache-clean.yml` 手动或每周一 04:20 UTC 轮换，
模式 `rollover` / `backup` / `prefix` / `all` / **`runs`**（清 Actions 运行历史）。
`release_backup` 默认关，Release 下载页不会出现缓存文件。

## 排错

编译失败先看失败步骤的第一条 `::error::` 原文；历史失败与修复对照见
`固件修复与配置总览.md`「八、编译失败编年」。常见几条：

| 现象 | 位置 |
|---|---|
| Startup failure / 表达式报错 | workflow 的 job 级 `env:` 里不能引用 `env` 上下文 |
| 必装插件未进 `tmp/.packageinfo` | 上游删包/迁包，核对 `diy-part1.sh` 的 clone 源 |
| `Library not found: lib/libc.so` | `USE_MKLIBS` 必须 `is not set` |
| 服务显示「未运行」 | 多数是设计如此（PassWall 无节点、DDNS 无账号），见总览第三节 |
