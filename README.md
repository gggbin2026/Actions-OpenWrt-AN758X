# PonWrt CI — Airoha AN758x 光猫固件（自用）

> 源码：[pbs05/ponwrt](https://github.com/pbs05/ponwrt) @ `master`（Linux 6.18 / apk 全量签名）
> Fork 自：[qwe-qaq/Actions-OpenWrt-AN758X](https://github.com/qwe-qaq/Actions-OpenWrt-AN758X)
>
> ⚠ **本仓库已重度定制，不是上游镜像**。上游 README 里「全部插件默认开启 /
> `all` = 全机型 / 改两个通用 config / tag 每次覆盖旧 Release /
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
**不要勾「保留配置」**，否则旧 overlay 会盖掉账号、DNS、NTP、主题等出厂默认。
> v32 起 IPv6 全关与 DHCP 租期 `2h` 由 `/etc/init.d/zz-ipv6-off` **每次开机复核**，
> 即便误勾保留配置也会自动纠正；其余出厂默认仍以「不保留配置」为准。

## 出厂默认（两台完全一致）

| 项 | 值 |
|---|---|
| 管理地址 | `http://192.168.1.1` · `root` / `admin` · SSH :22 |
| 主题 / 语言 | **ARGON 主题**（v35 换回上游同款，feed 自带）/ 简体中文；Bootstrap 仅作 fallback；**Vantage 主题外壳不编** |
| 统计界面 | **`luci-app-vantage`**（v35 恢复）：LuCI「状态 → 概览 / Dashboard」实时统计，只要统计结果及界面；与主题是两个独立包。已带 `VT_ARGON_FIX_V2` 兼容层，杜绝 ARGON 下的遮挡/裁切 |
| 时区 / 时间 | Asia/Shanghai；**完整时间格式已勾**（`clock_timestyle=1` + 24 小时制） |
| 内网 NTP | 本机 `192.168.1.1:123` 作服务端，DHCP option 42 自动下发 |
| DNS | PassWall 独占（`chinadns-ng`）；SmartDNS 整组移除；`dnsmasq` 只发 DHCP + 缓存，不配上游 |
| IPv6 | **全关**：内核栈未编；启用 IPv6 / 委派前缀 / **IPv6 源路由 `sourcefilter`** / RA / DHCPv6 / NDP / ULA / 默认 DUID / WAN6 与 IPv6 隧道接口全部关闭；`zz-ipv6-off` 每次开机复核（跨版本保留配置也不会复活）。DHCP **顺序分配 IP** 开启 |
| DHCP 租期 | **`2h`**（LuCI「网络 → 接口 → LAN → DHCP 服务器 → 常规设置 → 租期」） |
| 无线 | 2.4G / 5G 信道均 `auto`；2.4G 20/40MHz 同支持，5G 160MHz；国家码 CN |
| 双频同步 | 「**网络 → 双频同步设置**」：一处填 SSID / 密码 / 加密，2.4G + 5G 所有无线接口同时生效；可填 5G 后缀分开命名（不改信道/频宽/国家码） |
| 组播 | 所有桥 IGMP Snooping + Querier（60s）、逐端口 mrouter/fast_leave、无线 to_unicast；**`igmpproxy` 已整组移除**（与 `rtp2httpd` 抢 IGMP 加入），只留 `omcproxy`（ONU 硬依赖，默认不自动启用）。组播订阅由 rtp2httpd 自己完成 |
| 组播防火墙 | **IGMP（IP 协议 2）+ 目的 `224.0.0.0/4` 的 UDP 已放行**：`multicast-allow.nft` 在 input 链（priority -10）显式 accept，fw4 原生规则 `mcast_allow_udp_fwd` 覆盖 forward；不挂独立 forward hook，避免绕过防火墙 |
| IPTV VLAN（v34） | 两个 802.1Q 子接口 `pon0.2208` / `pon0.3801` → 桥 **`br-iptv`** → `network.iptv`（`proto none`，纯二层收组播）→ firewall zone `iptv`（input ACCEPT / forward REJECT）。见 `files/etc/uci-defaults/99-zz-iptv-vlan` |
| IGMP Querier（v34） | 所有 bridge device 补 `multicast_querier=1` + `query_interval=6000`（60s）；sysfs 再写桥自身 `multicast_router=2`（无对应 UCI 选项）。**Snooping 开了没 Querier，MDB 约 125s 老化，IPTV 两分钟断流** |
| rtp2httpd 启动 | 出厂 `disabled=0` / `list listen 4022` / 不写 `option verbose` / `upstream_interface=br-iptv`。`active with no instances` 不是端口被占，是 init.d 第 43 行读 `disabled=1` 直接 `return 1` |
| STP（生成树） | **明确关闭**（所有桥 `stp=0` + `stp_state=0`），与 IGMP/DHCP Snooping 互不影响 |
| DHCP Snooping | 已启用：桥层丢弃私设 DHCP 的 OFFER/ACK，有线和 WiFi 一视同仁 |
| PassWall | 已装但**不自动启用**（不预置节点）：节点订阅 → 选节点 → 勾「启用」 |
| 需手动启用 | 花生壳 DDNS、rtp2httpd 节目源（M3U / `external_m3u`）、按需在 ONU 菜单启用 omcproxy 组播路径；VLAN 子接口是否已由 OLT 透传需按运营商核对 |
| 开箱自启 | `cron` / `sysntpd` / Homebox(:3300) / rtp2httpd(:4022) / p910nd(:9100) / 上网时间控制 Plus / ttyd(:7681) |

端口：22 / 53 / 80 / 123 / 1070 / 3300 / **4022** / 60650（仅 040G-MD 集客 AC）/ 7681 / 9100。
集客 AC 控制器（`luci-app-gecoosac` 中文版）**只装在 040G-MD**，密码 `admin`，
只管刷了集客固件的第三方 AP；5585F-CT 自带 WiFi 走原生无线，不受它管。

### 换用 MaoFan（猫点饭）主题，整体移除 Vantage（v40，2026-12-11）

用户发来一张 OpenWrt 后台截图：「用这个主题吧，之前那个老是修不好、上下还是有错……把左手边第一个那个显示去掉，那个 APP 都给它去掉，改用这个主题」。

**截图识别结果**：**MaoFan 猫点饭主题 / 家庭网络仪表盘**
（`huladabang/luci-theme-maofan`，Apache-2.0 永久免费开源，截图是
`1.0.0` 版界面；GitHub 最新 `v1.2.0`，2026-12-06 发布）。公众号「开源精研社」
等有介绍。它不是单纯换皮，是**四件套**：

| 包 | 作用 |
|---|---|
| `luci-theme-maofan` | 主题外壳：ucode 模板、毛玻璃登录页、深浅色、68px 折叠侧栏、全站二级页面统一、移动端堆叠 |
| `luci-app-maofan` | 首页仪表盘：注册 `admin/dashboard`「主页」（左侧第一个） |
| `maofan-data` | procd 采集器 + rpcd 后端（纯 ucode，数据驻留 `/tmp` 内存盘，低频落盘护 Flash） |
| `maofan-stun` | 约 60KB 纯 C RFC5780 STUN NAT 探测，交叉编译、零外部库 |

截图里那一屏就是它的首页：下载/上传速率、连接数、NAT 类型、实时流量曲线、
上网信息、客户端列表与详情抽屉、CPU/内存/存储/温度、无线网络、物理接口。

**为什么它跟咱这固件配合度好**：
- 官方兼容表覆盖 OpenWrt / ImmortalWrt **23.05 / 24.10 / 25.12+ / Main**，
  `opkg` 与 **`apk` 都适配**；只要求 **ucode LuCI**（老 Lua 固件不行）。
  咱们 PonWrt 底座是 Linux 6.18 + apk + ucode LuCI（两份 config 里
  `luci-base` / `ucode` / `ucode-mod-{fs,ubus,uci}` / `rpcd` 全 `=y`），
  正落在「25.12+/Main apk」这一档，四个依赖全有。
- **冲突根源消失**：v35~v39 是「ARGON 主题 + 独立 Vantage 统计 APP」两套
  CSS 打架（ARGON `#view > div:first-child` 特异性 1,2,1 把 `#vt-app`
  强制 flex 化），V1/V2/V3 补丁都在事后撤销，上游一改版就又要重算。
  MaoFan 的主题与仪表盘是**同一个项目、同一套 CSS**，不需要任何兼容补丁。
- IPv6 全关不影响：`stun.uc` 用 `AF_INET` + DoH 解析 A 记录；`wifi_query=auto`
  已规避 Wi-Fi 7 `mld-*` 让旧 `rpcd-mod-iwinfo` 崩溃的问题。
- 不编入 `nlbwmon` 也能跑：采集器自动退回内核 `nf_conntrack_acct`。
- 已知打折点：Airoha **NPU 硬件流卸载**会让 conntrack 计数失真，
  实时速率/单设备流量可能偏低（上游 FAQ 明确，关硬件加速或装 nlbwmon 可缓解）；
  光猫的 `pon0` 在「物理接口」面板里未必能像家用路由器那样逐个显示。

**v40 做了什么**：
1. **左侧第一个「主页」不再由 Vantage 生成**：`luci-app-vantage`、
   `luci-i18n-vantage-zh-cn`、`luci-theme-vantage`、`luci-theme-argon`
   两份 config 全部 `is not set`；`custom/vantage/` 五个文件全删；
   `diy-part1.sh` 的 Vantage clone 段**整段移除**（不再有兼容补丁、marker、自动 tag）。
2. **编入 MaoFan 四件套**，每次编译自动解析上游最新稳定 tag
   （`MF_TAG`，`git ls-remote --tags --refs` → `sort -V | tail -1`，
   失败回退 `v1.2.0`，可用 `MF_TAG=vX.Y.Z` 锁定），四个 Makefile + 关键文件
   结构硬校验，缺一早退。
3. **主题激活 + 采集器启动做实**：上游主题包「只注册不激活」，
   且编译进固件时 postinst 因 `IPKG_INSTROOT` 整个跳过 → 新增
   `files/etc/uci-defaults/99-zz-maofan` 设 `mediaurlbase=/luci-static/maofan`、
   注册主题、`maofan-collector enable+restart`；`98-factory-defaults`
   在每次 net 事件复核（保留配置升级也不失效）。
4. 出厂口径：`wallpaper_mode=gradient`（断网秒开、不拉必应壁纸）、
   `update_check=0`（固件是 apk 且编译期固化版本，不让 Web 在线升级下 .ipk
   覆盖内建包）；`auto_nat` / `stun_host` / `wifi_query` 保留上游默认。
5. `99-zz-theme-fallback` 自愈顺序改 MaoFan → ARGON → Bootstrap；
   workflow 禁用名单加 Vantage 两包、必留反查改 MaoFan 四件套 + Bootstrap、
   v39 核查段升级 v40（全部非阻断）；发布说明 / 上游比对 / 文档同步。
6. **没动**：v39 的 IPv6 全关、br-iptv+IPTV 接口、v38 下载页、v37 发布修复、
   v36 中文流程树、ttyd 网页终端、自建页面、两份 config 其余全部符号。

**立刻看效果（不用重编）**：`sh tools/MaoFan_现机启用.sh`。v40 固件直接激活；
旧固件会打印官方一键安装命令（apk 兼容）可先预览，但要**彻底去掉 Vantage
并固化进固件**，还是得刷 v40 编译出的固件。刷完 Ctrl+F5 / 无痕窗口。

#### 版本沿革（v45 合并，只留一张表）

> 原来这里有 **14 个 `#### vNN` / `### …（vNN）` 历次修复章节、约 21 KB**，
> 每轮都往 README 追加一段，越看越乱。v45 一次性合并成下表：
> **以后每轮只加/改一行，不再新增版本章节**；细节在 `固件修复与配置总览.md`
> 摘要表、`配置清单.md` 与脚本注释里固化。

| 版本 | 主题 | 是否仍有效 |
|---|---|---|
| v34 | IPTV / rtp2httpd 排障速查、双 VLAN + br-iptv | ✅ 见 `配置清单.md` |
| v35 | ttyd 网页终端「无法连接」速查（interface 绑定） | ✅ 见 `配置清单.md` 网页终端判读 |
| v36 | 编译流程树全中文（仅 `name` 字段） | ✅ |
| v37 | 单机型发布失败（`download-artifact@v5` 平铺） | ✅ |
| v38 | 单机型下载页文案按实际机型数渲染 | ✅ |
| v39 | 出厂默认持续生效 + 第三方插件自动同步最新 tag | ✅ |
| v40-R3 | 低内存 / 低 CPU / 长时间不卡不死 | ✅ |
| v40 二次复核 | 采集器执行位致命坑 | ✅ |
| v41 | IPv6 全段扫描 / rtp2httpd 持续兜底 / DSA 网口速率 / 配置清单 | ✅ |
| v42 | ttyd 还是连接失败——**不是防火墙** | ✅ |
| v43 | 通读复核 + 日志/文档自动整理 + 运行期日志收敛 | ✅ |
| v44 | 《配置优化清单》+ 自动护栏 + 线上破损修复 | ✅（规范由 v45 升级） |
| v45 | 一次性全量排查 + 日志合并，全量包编译发布成功 | ✅ |
| v46 | 服务兜底改按端口 LISTEN 判定 | ✅ |
| v47 | 编译期修 ttyd ↔ libwebsockets 5.1.0 上游不兼容 | ✅ |
| v48 | 核查段 cwd 根治假 warning，护栏真正落地 | ✅ |
| v49 | 清单命名与护栏同步 + 单机型下载页按实际机型渲染 | ✅ |
| v50 | 每次编译都执行 run 记录清理（只留最近 5 次） | ✅ |
| v51 | 清单登记已验证不可动基准 + 内容级机检，命名口径同步 | ✅ |
| v52 | 组播无数据一次性排查与稳态加固（续订 / 桥 / 判读） | ✅ |
| v53 | EPG 抓取失败与组播链分开判读，修法在 M3U 数据源 | ✅ |
| v54 | 现机兜底固化进固件（dropbear 只内网 / br-iptv 端口）+ 每轮《修复清单》 | ✅ |
| **v54** | **现机兜底固化 + 每轮《修复清单》** | ✅ **当前基线** |

**v45 本轮**：一次性跑完排查矩阵，固件逻辑面无新错误；清掉 7 个不参与构建的
上游遗留 config 与线上残留；把总览 26 个附录与 README 14 个章节合并成摘要表/沿革表；
新增 `scripts/full-audit.sh` 一次性总核查入口；八条硬验收（稳定不卡顿、插件可用、
长时间有线无线、CPU/内存不暴增、不死机）全部转为可机检项。
**以后每次修复优化都按 `配置优化清单.md`：先一次性排查完，再一次性修好。**

## 内置插件（概览，精确清单由下载页从最终 `.config` 实读）

- PON / 光猫：`luci-app-onu`、`luci-app-pon-status`、`luci-app-rtp2httpd`（`luci-app-igmpproxy` 已于 v33 移除）
- 硬件 / 状态：`luci-app-airoha-npu`、`luci-app-natmode`、PPE 硬件流卸载
- 网络 / 代理：`luci-app-passwall2`、`luci-app-ddns`（只留花生壳）、`luci-app-fastnet`、`luci-app-nft-qos`
- 系统 / 工具：`luci-app-ttyd`、`taskplan`、`watchdog`、`accesscontrol-plus`、`homebox`、
  `usb-printer`、`package-manager`、`系统 → 文件传输`（自托管，可传到 `/www`）、
  **`luci-app-vantage` 统计界面**
- 已剔除：iStore、Lucky、OpenClash、MosDNS、SmartDNS、Tailscale、EasyTier、Fluent、OAF、
  Airoha feed 四包、**Vantage 主题外壳**（统计 app 保留）、`luci-app-argon-config` 设置页

## 仓库结构（已精简）

```
.github/workflows/   5 个工作流；build-ponwrt.yml 是主流程
configs/             2 份主力机型 config（其余为上游遗留，不参与构建）
files/               出厂默认脚本、nftables 片段、LuCI 页面（两台共用）
custom/              Vantage 统计界面 V2 兼容层 / 集客 AC 菜单汉化（编译期 cp，反复编译逐字节一致）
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
| 上游 ARGON 的配置页 `luci-app-argon-config` / 其它主题 | 本版启用 ARGON 主题本体，但不编配置页；统计界面单独用 `luci-app-vantage`（上游没有） |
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
