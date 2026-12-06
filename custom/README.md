# custom/ —— 反复编译使用的静态覆盖文件

这个目录放的是**固件每次编译都要用的成品文件**，不再是 `diy-part1.sh` 里
用 heredoc / sed 现场拼出来的字符串。编译期由 `diy-part1.sh` 整体 `cp` 覆盖
到对应包源码，因此：上游版本锁死后每次编译结果逐字节一致；上游改版不会让
「按内容替换」静默失效；文件可直接在仓库里 diff / review / 回滚。

| 文件 | 覆盖到 | 作用 |
|---|---|---|
| `vantage/app.css` | `luci-app-vantage/htdocs/luci-static/resources/vantage/app.css` | 上游 v1.1.1 全文 + **`VT_ARGON_FIX_V2`**（撤销 ARGON 强加的 flex 布局 / 标题条 / 卡片裁切） |
| `vantage/overview.js` | `.../resources/view/vantage/overview.js` | 上游全文 + **`VT_CSS_FALLBACK_V2`**（`adoptedStyleSheets` 不可用时退回普通 `<style>`） |
| `vantage/firewall.js` | `.../resources/view/vantage/firewall.js` | 同上（防火墙概览页共用同一份 CSS） |
| `gecoosac/gecoosac.lua` | `luci-app-gecoosac/luasrc/controller/gecoosac.lua` | 上游全文 + `_("Control")`（菜单「管控」汉化，仅 040G-MD） |

## v35 变更（2026-12-05）

用户明确：**Vantage 主题外壳不要了**，换回上游仓库的 **ARGON 主题**；
「加这个 vantage 什么的那统计界面就行，只看统计结果及界面」。

所以 `luci-theme-argon=y`（PonWrt feed 自带，无需 clone），
`luci-app-vantage` + 中文包单独启用 —— 这正是 v21~v24 的组合，
而 **ARGON 与统计界面的 CSS 会打架**：

| 来源 | 规则 | 后果 |
|---|---|---|
| ARGON `admin.css:429` | `#view > div:first-child:not(.cbi-map, .Dashboard) { display:flex; flex-direction:column; gap:1rem }`，特异性 (1,2,1) | 把统计界面根 `#vt-app` 强制 flex 化，app 自己的 `.vt-app` (0,1,0) 赢不了 → 卡片错位、重叠、右侧裁切 |
| ARGON `base.css:619/628` | 全局 `h2/h3` 带 padding / 背景 / 圆角 / `width:100%` | 分组标题变成标题条，压住文字 |
| 上游 `loadCss()` | 只用 `document.adoptedStyleSheets` | 浏览器不支持时**整个统计界面没有样式**，只剩 ARGON → 看起来像错乱 |

因此 **v24 的三件套整套恢复**（v25 曾删除）：V2 全部用 `#vt-app`（ID）
+ `!important`，与主题版本、CSS 加载顺序、`:has()` 支持无关；JS 加
`<style>` 兜底。`custom/vantage/` 一个文件都不能漏 —— diy 里是硬校验。

> 主题外壳本身（`custom/` 里没有）：ARGON 来自 feed，包自带 uci-defaults
> 注册 `luci.themes` 与 `mediaurlbase`；`99-zz-theme-fallback` 负责
> 「保留配置」升级时把失效指向自愈到 ARGON → Bootstrap。

## 维护规则

1. 上游锁的是 **v1.1.1 tag**（anothaDev/luci-theme-vantage，只取
   `luci-app-vantage` 目录）/ **V2.2.20251015 tag**（集客 AC），不会自动漂移；
   升级上游版本时先更新这里的原文、重新打 marker，再改 diy 的 tag。
2. `diy-part1.sh` 对静态文件做「存在 + marker」硬校验，缺一个就在 #16
   几分钟内 `exit 1`，不会等 1.5 小时才编出一个没修复的固件。
3. **不要**把这里的文件再塞进 `files/`：`files/` 是两台机型共用的 rootfs
   覆盖层，而 gecoosac 只有 040G-MD 装，放进去会在 5585F-CT 留下孤儿文件；
   Vantage 统计界面的 CSS 属于**包源码**，必须在编译期覆盖。
4. 主题现机应急用 `tools/主题_现机切换.sh {status|argon|bootstrap}`；
   网页终端现机修复用 `tools/终端_现机修复.sh`。
5. 已刷机且 CSS 仍遮挡时，清 `/tmp/luci-*`、重启 rpcd，浏览器
   **Ctrl+F5 或开无痕窗口**（LuCI 用 `?v=` 缓存了旧 CSS）。
