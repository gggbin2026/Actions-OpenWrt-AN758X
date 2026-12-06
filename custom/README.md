# custom/ —— 编译期静态覆盖层（反复编译逐字节可复现）

## 为什么不用 `files/`

`files/` 是两台机型共用的 rootfs 覆盖层；而集客 AC 只有 040G-MD 装、Vantage
统计 app 是编译期拷进包源码的。放 `files/` 会在 5585F-CT 留下孤儿 controller，
所以这些**编译期按机型 `cp` 的成品文件**统一放 `custom/`。

## 目录

```
custom/
├── vantage/
│   ├── argon-fix.css      ARGON 主题 × Vantage 统计界面布局兼容层（纯补丁片段）
│   └── css-fallback.js    constructable stylesheet 不支持时的 CSS 加载兜底
└── gecoosac/
    └── gecoosac.lua       集客 AC 中文菜单（把 "Control" 包进 _("Control")）
```

## ★ v39 重要变化：只放补丁，不再放上游全文

v35~v38 这里放的是 **上游 v1.1.1 的 app.css / overview.js / firewall.js 全文
+ V2 补丁**，`diy-part1.sh` 用 `cp` 整文件覆盖包源码。用户 2026-12-06 要求
「下次编译都要先同步最新版本编入固件」，核查发现上游已到 **v1.3.1**
（v1.1.1 之后还有 5 个正式版）。整文件覆盖会直接把新版 CSS/JS 降级：

| 文件 | v1.1.1 | v1.3.1 |
|---|---|---|
| `app.css` | 124321 B | 134832 B |
| `overview.js` | 281174 B | 370829 B |

所以改成：
- `diy-part1.sh` 每次编译 **自动解析上游最新稳定 tag**（`git ls-remote
  --tags --refs` → `sort -V | tail -1`，排除 test/beta/rc），失败回退
  `v1.3.1`；可用环境变量 `VT_TAG=vX.Y.Z` 锁定。
- 兼容层改成**纯补丁片段**，用 `cat >>` 追加到当次 clone 的上游文件末尾，
  `VT_ARGON_FIX_V3` / `VT_CSS_FALLBACK_V3` marker 防重复追加。
- **上游全文一个字节都不覆盖**：升版本不会丢新功能，补丁又是仓库静态文件，
  反复编译逐字节一致。

> 旧的三份上游全文若还留在仓库（v35~v38 传过），用增量包里的
> `清理旧覆盖层.sh` 删掉（全量包已是精简后状态）；不删也不影响编译，
> `diy-part1.sh` 已不引用它们。

## 补丁为什么仍然需要（v1.3.1 实测）

- `ARGON admin.css` 的 `#view > div:first-child:not(.cbi-map, .Dashboard)`
  （特异性 1,2,1）把 `#vt-app` 强制 `display:flex` + `gap:1rem`；上游 app
  自己的 `.vt-app` (0,1,0) 与 `:where()` (0,0,0) 赢不了 → 错位 / 压字 /
  右侧裁切。`argon-fix.css` 全用 `#vt-app`（ID）+ `!important` 撤销，
  与主题版本、CSS 加载顺序、`:has()` 支持无关。
- 上游 v1.1.1 **和 v1.3.1** 的 `loadCss()` 都只在
  `('adoptedStyleSheets' in document)` 时注入 CSS，否则直接 `return` →
  老 WebView 下整页无样式。`css-fallback.js` 独立注入普通 `<style>`，
  不改动上游函数，任何版本都安全。

## 其余补丁仍在 `diy-part1.sh` 里按内容匹配

taskplan 的 init.d 顶层修复、init.d 裸绝对路径 source 容错、po 目录改名等
要跟着上游 main/tag 漂移，整文件替换反而会在上游改版后编出坏包，这类是
「通用修复」不是「成品文件」，不静态化。

## 硬校验

`diy-part1.sh` 对每个补丁文件做「存在 + marker」检查，缺一个在 #16 几分钟内
`exit 1`，不会等 1.5 小时编出个没修复的固件。workflow 的 v39 核查段再
做一遍非阻断反查（只发 `::warning::`），避免 #37/#38/#50 那类误伤。
