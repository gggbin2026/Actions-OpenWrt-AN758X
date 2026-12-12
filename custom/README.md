# custom/ —— 编译期静态覆盖层（反复编译逐字节可复现）

## 为什么不用 `files/`

`files/` 是两台机型共用的 rootfs 覆盖层；而集客 AC 只有 040G-MD 装，所以
**编译期按机型 `cp` 的成品文件**统一放 `custom/`。

## 目录（v40 起只剩一个）

```
custom/
└── gecoosac/
    └── gecoosac.lua       集客 AC 中文菜单（把 "Control" 包进 _("Control")）
```

## ★ v40：Vantage 兼容层已整体删除，改用 MaoFan

v35~v39 这里放过 `custom/vantage/` 三件套 / V3 补丁片段
（`app.css` 全文、`overview.js` 全文、`firewall.js` 全文、`argon-fix.css`、
`css-fallback.js`），都是为了解决「ARGON 主题 × luci-app-vantage 统计 APP」
两套 CSS 特异性冲突造成的**上下错位、标题压字、右侧裁切**。用户
2026-12-11 反馈这套补丁始终没根治，要求把那个 APP 整体去掉、改用
截图里的 MaoFan（猫点饭）主题。

**根因**：ARGON `admin.css` 用 ID+伪类把 `#vt-app` 强制 flex 化（特异性
1,2,1），Vantage 自己的 `.vt-app` (0,1,0) 与 `:where()` (0,0,0) 赢不了。
只要主题和仪表盘是两个独立项目、两套 CSS，就得不停打补丁。

**MaoFan 为什么不用补丁**：`luci-theme-maofan`（ucode 模板 / 登录页 /
深浅色 / 全站二级页面）与 `luci-app-maofan`（`admin/dashboard`「主页」
仪表盘）是**同一个项目的四件套**，共用一套设计，天然不冲突。
`zzz-luci-app-maofan.json` 正好接管 Vantage 让出来的左侧第一个「主页」。

所以 v40：
- `luci-app-vantage` / `luci-i18n-vantage-zh-cn` / `luci-theme-vantage` /
  `luci-theme-argon` 两份 config 全部 `is not set`；
- `custom/vantage/` 整个目录删除，`diy-part1.sh` 的 Vantage clone 段
  **整段移除**，不再有任何兼容补丁或 marker 校验；
- MaoFan 四件套由 `diy-part1.sh` 每次编译自动解析上游最新稳定 tag
  （`MF_TAG`，失败回退 `v1.2.0`）clone 到 `package/custom/`；
- 主题**激活**与采集器 **enable** 由
  `files/etc/uci-defaults/99-zz-maofan` 和
  `files/etc/hotplug.d/net/98-factory-defaults` 做实
  （上游主题包「只注册不激活」，且编译进固件时 postinst 不执行）。

> 线上若仍留着 v35~v39 的 `custom/vantage/` 文件，跑一次增量包里的
> `清理Vantage与旧文件.sh` 删除；不删也不影响编译（diy 已完全不引用）。

## 其余补丁仍在 `diy-part1.sh` 里按内容匹配

taskplan 的 init.d 顶层修复、init.d 裸绝对路径 source 容错、po 目录改名等
要跟着上游 main/tag 漂移，整文件替换反而会在上游改版后编出坏包，这类是
「通用修复」不是「成品文件」，不静态化。

## 硬校验

`diy-part1.sh` 对 MaoFan 四包 Makefile、menu.d 注册项、采集器、
STUN 源码做结构校验，缺一个在 #16 几分钟内 `exit 1`，不会等 1.5 小时
编出个没主题的固件。workflow 的 v40 核查段再做一遍非阻断反查。

⚠ 二次复核补了一项**致命**校验：上游 git 源码里
`maofan-data/root/etc/init.d/maofan-collector` 是 100644（官方 .ipk 由
`build-ipk.py` 打包时补 755，源码编译的 `$(CP)` 不会补）→ diy 现在按官方
白名单 `chmod 755`、对 5 个关键脚本做 `-x` 断言，并给 `maofan-data/Makefile`
install 段注入 rootfs 级 `chmod 755`。缺执行位时采集器会**静默不启动**，
首页看着正常但实时曲线/客户端速率全空。
