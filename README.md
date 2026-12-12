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

#### v43：通读复核 + 日志/文档自动整理 + 运行期日志收敛

用户要求「通读仓库文件代码、按配置清单排查哪里还有问题」「仓库里日志太多了，
能自动整理合并优化吗」。按配置清单 19 项逐条核验、5 个 YAML / 39 个 `run` 块 /
56 个 shell / 2 个 Python / JS·Lua·ucode·CSS·nft 全扫、双机一致性、引用完整性、
核查段实跑 **ALL_OK**，固件逻辑面**没有新错误**；真正的问题在"日志与历史文件堆积"：

- 线上根目录有 **10 个 `.md` + 6 个 `7581-*-清单.txt` + 9 个散脚本副本 +
  5 个 `custom/vantage/` 旧补丁 + `files/etc/config/igmpproxy` 残留 + 4 个一次性清理脚本**
  = 30 个历史遗留、约 666 KB；其中 `igmpproxy` 残留会被 `cp -a` 编进 rootfs，
  和 `custom/vantage` 一起让每次编译多两条 `::warning::`。
- 运行期：`hotplug.d/net/98-factory-defaults` 末尾**每次 net 事件无条件**写一条长日志，
  两个库各写一条「复核通过…无需写入」，开机分阶段事件跨过 5 秒节流就反复刷 logd。

**自动整理**：新增 `scripts/tidy-repo.sh`（默认 `--check` 只读、`--apply` 才删、白名单保护
4 份保留文档与所有构建目录、历史清单只留最新一个、不新增文档）。
增量包里带一次性 `仓库整理合并.sh`，执行后自删。实测线上副本 137 → 108 文件、
根目录 10 → 4 个 md、6 → 1 个清单，二次 `--check` 幂等。

**日志收敛**：两个库加 `IPV6_OFF_QUIET` / `IPTV_VLAN_QUIET`，hotplug 以 QUIET=1 调用；
hotplug 自身日志改走 `f_log()` 计数，末尾汇总只在 `CHANGES>0` 时输出一条，
`FACTORY_DEFAULTS_QUIET=1` 可彻底静默。fake UCI 完整态实测：**常态 0 条 logger、
0 重启、0 reload、state 逐字节幂等**；真变更时 2 条（明细 + 汇总）且二次即静默。

#### v42：网页终端「还是连接失败」——不是防火墙

用户再反馈「终端网页还是提示连接失败，是不是防火墙的问题」。**结论：不是。**
全仓实读 `firewall.ttyd_lan` 是 `src=lan / proto=tcp / dest_port=7681 / target=ACCEPT`
的**放行**规则；fw4 的 `zone lan` 默认 `input=ACCEPT` 本来就不拦本机 7681；
`multicast-allow.nft` 是 `policy accept` 只放组播，`rogue-dhcp.nft` 只 drop udp 67→68，
没有任何 `REJECT`/`DROP` 碰 7681 —— 再加放行规则治不了这个症状。

真因与 v41 的 rtp2httpd **完全同构**：v35 把「删 `option interface` 绑定 /
`enable=1` / `port=7681` / `command` / enable+restart」全写在只跑一次的
uci-defaults（`99-zzz-services-boot`）里。保留配置升级或旧 overlay 把官方
`ttyd.config` 的 `option interface '@lan'` 带回来 → `ttyd.init` 的
`${interface:+-i $interface}` 让 ttyd 只监听 br-lan 的 IP，而官方 `term.js` 是
`iframe.src='http://'+window.location.hostname+':'+port`，hostname 对不上必然失败。
v41 加了目录扫描兜底**却漏了 ttyd**，v42 补上。

同修两处编译期缺陷：① `firewall.ttyd_lan` 改为**逐项幂等补全**（原「段存在就整个跳过」
不补残缺字段，与 br-iptv 同款坑）；② 规则写进 UCI 后补 `fw4 reload`（原来只躺在
`/etc/config/firewall`，根本没进 nftables —— 现机脚本有 reload 所以现机能修、编译期不行）。
`hotplug.d/net/98-factory-defaults` 新增 ttyd 启动链持续复核：值不对才写、写了才 restart、
配置对但进程缺失补 start、正常固件零写入零重启零 reload。现机脚本
`tools/终端_现机修复.sh` 新增「是不是防火墙」确定性诊断段与 `ssl`/`url_override` 备查项。

#### v41：IPv6 全段扫描 / rtp2httpd 持续兜底 / 网口速率 / 配置清单

新增 **`配置清单.md`**：两台机型、编译参数、出厂默认全表、刷机口径、刷完逐条核验命令、
`tools/` 现机脚本速查、包命名规范 —— 一份可反复使用的固定口径，编译前替换、刷完核对都看它。
详细修复历史仍只在 `固件修复与配置总览.md`。

v41 四处实修：① `ipv6-off-apply` 补「`uci show network` 里**任何段**已存在的
`ipv6`/`delegate`/`sourcefilter` 一律写 0」，挡住新版 LuCI 把控件挂到 device 段；
② `hotplug.d/net/98-factory-defaults` 补 **rtp2httpd 启动链持续复核**（原来 `disabled=0`/
删 `option verbose`/`enable+restart` 全写在只跑一次的 uci-defaults 里，保留配置升级或 LuCI
点过停用就永久 `active with no instances`）；③ `custom/maofan/snapshot-speed.uc` 追加补丁，
DSA 口 sysfs 无 `speed` 时用已编入的 `ethtool-full` 补 `Speed/Link detected/Duplex`，
让 MaoFan「物理接口」面板显示 2.5G/1G/100M 协商速率（**不覆盖上游全文**，随自动同步最新
tag 一起生效）；④ 现机脚本 `出厂默认_现机修复.sh` / `长期稳态_现机自查.sh` 同步补齐。

⚠ 内核 `CONFIG_IPV6` / `CONFIG_KERNEL_IPV6` 两份 config 本来就是 `is not set` —— IPv6 栈
**根本没编进来**；界面上那几个复选框是 LuCI 通用渲染，v41 做的是把 UCI 值按下去并持续复核，
不是「再删一次 IPv6」。

#### R3：低内存 / 低 CPU / 长时间不卡不死

把「用时占用低、长期不卡」当验收口径重查了一遍。**上游 `collector.uc` 默认
`interval=3` / `history_minutes=15`，对 256MB 光猫偏密**：每 3 秒一整轮采集，
且每轮把整份 `/tmp/maofan-history.json`（302 个样本 + 每设备 16 点 × 最多
128 客户端，常驻 tmpfs=RAM）全量序列化重写，约 20 次/分钟。

已固化成 **`interval=10` / `history_minutes=5`**：主循环 20→6 次/分、样本
302→102、/tmp JSON 缩 2/3，曲线 10 秒一格仍流畅。同时修了 4 处长期隐患：
restart 挪到 commit 之后（否则采集器读到旧参数）、hotplug 每次 net 事件复核
防「保留配置升级把 3/15 盖回来」、清理残留 `/tmp/maofan-nat.lock`（用久了
NAT 检测会永久显示「正在进行」）、`miaplus-apply` 加 cron 幂等（原来无论规则
变不变每分钟都 `nft -c` + `nft -f` + 写日志，**1440 次/天**，现在未启用时
一天只跑 1 次）。

**不靠关采集器省资源** —— 关了首页曲线就全空。`homebox` / `fastnet` 也默认
不动，自查脚本里给了可选的 disable 命令。新增只读的
`sh tools/长期稳态_现机自查.sh`：刷完当天 / 第 3 天 / 第 7 天各跑一次，比
`free` 的 available、`/tmp` 占用、`loadavg`、日志刷屏、采集器进程数。

⚠ 沙盒没真机、做不了 7 天烤机；R3 交付的是编译期 + 运行期的确定性加固
和一把自查尺子，趋势仍需你在真机上量。完整实读证据见
[`固件修复与配置总览.md`](固件修复与配置总览.md) 文末「附：v40-R3」。

#### 交付后二次复核：修掉一个致命坑

复核发现上游 `maofan-data/root/etc/init.d/maofan-collector` 在 git 里是 **100644**：
官方 .ipk 靠 `scripts/build-ipk.py` 的 `is_executable()` 打包时补成 755，但我们是
**源码编译进固件**，Makefile 是 `$(CP) ./root/.`（保留 644）→ 进固件后不可执行，
`enable` 与开机 rcS 都 Permission denied，**采集器静默不启动、首页曲线全空**。

已四道兜底：`diy-part1.sh` 拷贝后按官方白名单 `chmod 755` + 5 个关键文件 `-x`
硬断言（缺一早退）；`maofan-data/Makefile` install 段注入 rootfs 级 `chmod 755`
（不依赖源码树 mode）；`99-zz-maofan` / `98-factory-defaults` /
`99-zzz-services-boot` / 两个现机脚本在 enable 前补执行位；workflow 核查段加 3 条。

同批还修了：workflow 硬校验禁用名单漏 `luci-app-vantage`/中文包/`luci-theme-argon`、
v40 核查段一处假 warning（STUN 字面量）、以及三处仍按 Vantage 口径的
出厂/现机脚本（含一段导致 `sh -n` 报错的残留 CSS heredoc）。完整清单见
[`固件修复与配置总览.md`](固件修复与配置总览.md) 文末「附：v40 二次复核」。

### 出厂默认持续生效 + 插件自动同步最新版（v39，2026-12-06）

用户反馈三件事：**委派 IPv6 前缀等 IPv6 都没关**；**`br-iptv` 网桥没建**、
两个 `pon0.2208/.3801` VLAN 有了却没加入桥、接口处也没建 IPTV 接口；
**仪表盘显示还是不正常**，并问「是不是没用最新版本」，要求「下次编译都要
先同步最新版本编入固件」。

**线上核验**：`main` 已是 v38 完整态（workflow 3024 行与本地逐行一致、
`7581-38-清单.txt` 在位），12-06 16:07 的 run `47615683637` **success** 并发布
`fw-bundle-20261206-160738`。所以三个问题都不是漏传文件。

| 问题 | 真因 | v39 修法 |
|---|---|---|
| IPv6 没关 | uci-defaults 只在**首次开机**跑一次；sysupgrade 勾「保留配置」时旧 `/etc/config` 盖回来、已执行标记也在 → 整批不跑。而 `zz-ipv6-off` 的 **enable 本身写在 uci-defaults 里**，所以开机复核服务也没起来（脚本写了却没生效） | 新增 `hotplug.d/net/98-factory-defaults`：目录扫描、不需 enable/rc.d 链接，任何 net 事件都复核 `ipv6-off-apply` + `iptv-vlan-apply`；uci-defaults 里再补 enable + 直接建 rc.d 链接双保险 |
| br-iptv 没建 | ① `99-zz-iptv-vlan` 用 `/sys/class/net/pon0` 存在与否门控整段，uci-defaults 跑得太早、XPON 驱动还没 probe → 全跳过（`pon0` 名字本身是对的，官方教程/DTS 已确认）② 旧脚本 `if uci get network.iptv` 存在就**整个跳过**，不再检查桥与两个 VLAN device → 正是「两个 VLAN 有、桥却没有」 | 抽成共用库 `usr/sbin/iptv-vlan-apply`：无条件写 UCI、**逐项幂等补全**（缺哪个补哪个），明确 `br_iptv.ports` 含两个 VLAN、`network.iptv.device=br-iptv`、zone `iptv`；去掉两处门控 |
| 仪表盘不正常 | **判断对了**：v35~v38 一直锁 `luci-app-vantage v1.1.1`（11 月初），上游已到 **v1.3.1**（12-04），中间 5 个正式版。而且旧做法是拿 `v1.1.1` 的 CSS/JS **全文覆盖**，直接升级会把新版功能样式冲掉 | `diy-part1.sh` 每次编译自动解析上游最新稳定 tag（`git ls-remote --tags --refs` → `sort -V | tail -1`），失败回退 `v1.3.1`，可用 `VT_TAG=vX.Y.Z` 锁定；兼容层改成**纯补丁片段追加**（`argon-fix.css` / `css-fallback.js`），上游全文一个字节不覆盖 |

**「每次编译先同步最新版本」怎么落地**：
1. `diy-part1.sh` 里绝大多数第三方包本就用 `main`/`master` 分支 clone →
   每次编译自动跟随上游尖端（PassWall、Homebox、rtp2httpd 等都属此类）。
2. 锁 tag 的统计界面改成自动解析最新 tag；集客 AC `V2.2.20251015` 经比对
   **已是最新**，不用动。
3. `scripts/check-upstream.sh` 新增「第三方插件版本比对」层，编译前固定动作，
   输出各仓库最新 tag 与本仓模式；结论写进当次交付说明。
4. 固件源码 `pbs05/ponwrt@master` 本身就是每轮 `--depth=1` 现拉，官方内核/
   无线修复自动跟随（这一层一直如此）。

已刷机不想重编：`sh tools/出厂默认_现机修复.sh`（SSH 整段粘贴，不 reload
network、不断 SSH）。刷机**别勾「保留配置」**，否则旧 `/etc/config` 还会盖回来。

### 界面显示核验与单机型下载页文案修复（v38，2026-12-06）

用户反馈「上次那个界面显示跟实际不一样」。逐文件核验结论：

**固件 LuCI 界面（线上 v35 与 v38 包逐字节一致，全部在位）**：
ARGON 主题 =y / Vantage 主题外壳不编 / `luci-app-vantage` 统计界面 =y /
中文包 =y / Bootstrap =y；`custom/vantage/` 三件套（V2 兼容层 + loadCss 兜底）
齐全，`diy-part1.sh` 编译期整体 cp 覆盖并有 marker 硬校验；`99-zz-theme-fallback`
是 ARGON 口径；`ttyd` 出厂 `enable=1 / :7681 / 无 interface` + LAN-only 防火墙；
`lang=zh_cn`、完整时间格式、集客 AC 中文菜单；双频同步 / 文件传输 / 上网时间控制
三个自建页面文件齐全。12-06 那次 #16 / #18 / #34 全绿，说明编译期已应用。
刷完若仍有遮挡，先 **Ctrl+F5 或无痕窗口**（LuCI 用 `?v=` 缓存旧 CSS），
F12 看 `#vt-app` 的 `display` 应为 `block`、`gap` 为 `0`。

**真正查到的「界面显示不一样」：单机型下载页写死双机文案**。
`scripts/gen-release-notes.py` 从 v26 起把「双机 / 两台机器 / 四个包共用什么差什么 /
两台机型之间对比 / 四个都是 / 出厂默认（两台完全一致）/ 含两台 × 2 个 .itb」
写死。以前 `profile=both` 一直成功、4 个 `.itb`，文案对得上；12-06 第一次单机型
编译（v37 修好后本应成功发布）会第一次暴露：页面只有 2 个文件，却写着两台机器
对比、Nokia 多出的硬件包。workflow 流程树里 `下载两台机型的固件产物` /
`汇总为一个下载页（2 机型 × 2 镜像）` / `上传 4 个镜像到一个 Release` 同理。

v38 修法：发布脚本按**实际 `*.itb` 数与机型数**动态渲染（1 机型/2 文件 →
`AN7581 固件` / 「本次只编译 1 台机型」/「两个包共用什么、差什么」，
不输出机型对比行）；三处 step 名改中性；`RELEASES.md` 表头注释改「本次编译机型」。
双机型时文案与 12-05 成功页逐项一致，未改动任何编译、缓存、发布清理逻辑。

### 单机型编译发布失败（v37，2026-12-06 #51）

现象：build job 48/48 **success**、固件已编好，但 `汇总发布 · 一个下载页`
在 20 秒内挂掉，`Assemble one release` 报
「没下载到任何 `OpenWrt_firmware_*` artifact，跳过发布」。
**这不是编译失败** —— 该 run 的 artifact
`OpenWrt_firmware_ponwrt-an7581-fiberhome_hg5585f-ct-prebuilt_202612061136`
（133 MB、未过期）一直在，可从 Actions 页面直接下载解压出两个裸 `.itb` 刷机。

真因：`actions/download-artifact@v5` 的破坏性变更（官方 #416，
后续 #419 / #426 确认且**明确不回退**）—— `pattern` 只匹配到 **1 个**
artifact 时，内容会**直接平铺到 `fw-in/`**，不再建以 artifact 名命名的
子目录；只有匹配到 2 个以上才各自建子目录。旧 `Assemble` 脚本写的是
`for d in fw-in/*/`，单机型时一个目录都找不到 → `FOUND=0` → `exit 1`。
所以 12-05 跑 `profile=both`（2 个 artifact）一直成功，12-06 单机型才暴露。

v37 修法：脚本同时兼容两种布局（子目录 / 平铺），机型不再只看目录名，
改从「目录名 + 目录内 `.itb` 文件名」一起判断（`DEVICE_NAME` 含 profile），
并把误导性的报错改成「没下载到任何**可用的**固件」+ 打印 `fw-in` 实际内容。
**只改 publish 的组装脚本**，编译、缓存、发布清理逻辑一字未动。

⚠ 改 workflow 后**不能靠「Re-run failed jobs」修复**：re-run 使用触发那一刻的
commit 快照，不读新 push 的文件。要么上传 v37 后重新触发一次编译（缓存已热，
会比这次冷编快），要么直接从上面那个 artifact 取固件先刷。

### 编译日志里的中文（v36）

- **中文一直都在，没有丢**：主 workflow 里 930 行含中文、352 条中文 `echo`、
  中文 `::error::` / `::warning::` 注解一条没删。这些集中在**开头的机型解析 /
  配置校验**和**结尾的整理固件 / 发布**。
- **编译中段本来就是英文**：「编译固件（真正 make）」「编译工具与工具链」
  这几步跑的是上游 `make` / gcc / 内核 / apk 输出，不能也不该汉化（翻了会破坏
  报错关键字，没法拿去搜）。之前几次**编译失败**日志很短，红字中文注解最显眼；
  正常成功编译日志几万行，中文被淹没在中间，看起来像「没了」。
- **v36 把左侧流程树整个中文化**：5 个 workflow 的顶层名、job 名、共 103 个
  name 字段全部改中文（产物 artifact / Release 的 `name` 字段保持英文原样，
  改了下载逻辑会对不上）。**只改 `name:` 显示字段，所有 `run` 块逐字节不变**，
  零逻辑风险。
- 快速定位中文：在日志页搜索 `齐备` / `::error::` / `::warning::`，
  或展开开头「载入机型配置与出厂校验」、结尾「准备裸固件」「汇总为一个下载页」。
  中文注解会被 GitHub 渲染成折叠的 annotation 框，普通滚动不一定展开。

### 网页终端（ttyd）「无法连接」速查（v35）

LuCI「系统 → 终端」的 iframe 是 `http://<浏览器地址栏 hostname>:7681`
（`luci-app-ttyd/term.js` 直接取 `window.location.hostname`）。四个真因：

1. `/etc/config/ttyd` 缺 `command` 或 `enable=0` → 官方 init.d
   `start_instance` 直接 `return 1`，procd 不建实例（`active with no instances`）。
2. **官方默认 `option interface '@lan'` 让 ttyd 只监听 br-lan 的 IP**；
   浏览器用域名 / 备用 IP / 升级后 LAN 段变了，就对不上 → 「无法连接」。
   ★ v35 出厂配置**不写 interface**，监听 `0.0.0.0:7681`，
   并由 `99-zzz-services-boot` 建 `firewall.ttyd_lan` 只放行 LAN，
   WAN 由默认 REJECT 挡住，不会把终端暴露到公网。
3. 显式写 `port '7681'`（`term.js` 不支持 `port=0` 随机端口）。
4. 若用 **https://** 打开 LuCI，iframe 是 http:// → 浏览器 mixed content
   拦截，也显示「无法连接」。改用 http://，或给 ttyd 配 `ssl`/证书并写 `ssl=1`。

```sh
sh tools/终端_现机修复.sh          # 诊断 + 修配置 + 起服务，不 reload network
uci show ttyd
grep -iE ':1E01 ' /proc/net/tcp*   # 7681 十六进制 1E01
logread -e ttyd | tail -20
```
> 现机没装 `ss`，一律用 `/proc/net/tcp` 十六进制端口核查。

### IPTV / rtp2httpd 排障速查（v34）

现机 `active with no instances` 时按这个顺序看，别先怀疑端口：

1. `uci get rtp2httpd.@rtp2httpd[0].disabled` —— **是 `1` 就是根因**。官方 init.d
   `config_get_bool disabled; [ "$aux" = 1 ] && return 1`，procd 不建实例，
   自然没有进程、没有监听、日志里也没有 `bind` 报错。
2. `uci get rtp2httpd.@rtp2httpd[0].upstream_interface` —— 空则 IGMP Report
   走默认路由（`pppoe-wan`）出公网，收不到 IPTV VLAN 组播。
3. `logread -e rtp2httpd` —— 前台正确跑法是
   `/usr/bin/rtp2httpd --noconfig -vv --listen 5141`（`-vv`，**不要** `--verbose 2`，
   那是 no_argument 开关，多出的 `2` 会触发 `Unknown option! 63`）。
4. 端口核查别用 `ss`（这台没装）：`grep -iE ':(0FB6|1414|1415) ' /proc/net/tcp*`，
   4022=`0FB6`、5140=`1414`、5141=`1415`。**5140 是程序默认值，被 4022 覆盖后不监听**。
5. `cat /sys/class/net/br-lan/bridge/multicast_querier` —— 必须是 `1`；
   还要看 `multicast_router=2`（桥自身端口，否则 CPU 收不到组播）。
6. `ps w | grep igmpproxy` —— v33 起该包已移除，还在跑就是旧固件／保留配置残留。

两个一键脚本：`tools/IPTV_只读核查.sh`（只查不改）、
`tools/IPTV_现机配置.sh`（改配置，不 reload network、不断 SSH）。

> ⚠ 两个不同 VID 桥进同一个 `br-iptv` 等于合并二层广播域。若 2208 是组播 VLAN、
> 3801 是点播/管理 VLAN，部分运营商下会串流或不通；遇到就拆成两个桥，
> 只把组播那个给 `upstream_interface`。
> ⚠ 刷机不勾「保留配置」会把 LAN 改回 `192.168.1.1`；若现机 LAN 是
> `172.100.10.0/24`（M3U 在 `.254`），刷完记得改回来，否则 M3U 源失联。

## 内置插件（概览，精确清单由下载页从最终 `.config` 实读）

- PON / 光猫：`luci-app-onu`、`luci-app-pon-status`、`luci-app-rtp2httpd`（`luci-app-igmpproxy` 已于 v33 移除）
- 硬件 / 状态：`luci-app-airoha-npu`、`luci-app-natmode`、PPE 硬件流卸载
- 网络 / 代理：`luci-app-passwall`、`luci-app-ddns`（只留花生壳）、`luci-app-fastnet`、`luci-app-nft-qos`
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
