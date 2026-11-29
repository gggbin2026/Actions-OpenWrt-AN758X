# custom/ —— 反复编译使用的静态覆盖文件

这个目录放的是**固件每次编译都要用的成品文件**，不再是 `diy-part1.sh` 里
用 heredoc / sed 现场拼出来的字符串。编译期由 `diy-part1.sh` 整体 `cp` 覆盖
到对应包源码，因此：上游版本锁死后每次编译结果逐字节一致；上游改版不会让
「按内容替换」静默失效；文件可直接在仓库里 diff / review / 回滚。

| 文件 | 覆盖到 | 作用 |
|---|---|---|
| `gecoosac/gecoosac.lua` | `luci-app-gecoosac/luasrc/controller/gecoosac.lua` | 上游全文 + `_("Control")`（菜单「管控」汉化，仅 040G-MD） |

## v25 变更

**`custom/vantage/` 整个目录已删除**：本版改用 `luci-theme-vantage` 主题，
移除 `luci-app-vantage` 仪表盘 app 与 `luci-theme-argon`。两个 CSS 冲突源
同时消失，v24 的 `VT_ARGON_FIX_V2` 兼容层、JS `loadCss` 兜底、现机修复脚本
全部作废，不再需要静态覆盖。主题文件由上游包自带，编译期整体拷入
`package/custom/luci-theme-vantage`，逐项结构护栏见 `diy-part1.sh`。

## 维护规则

1. 上游锁的是 **v1.1.1 tag**（主题）/ **V2.2.20251015 tag**（集客 AC），
   不会自动漂移；升级上游版本时先更新这里的原文、重新打 marker，再改 diy 的 tag。
2. `diy-part1.sh` 对静态文件做「存在 + marker」硬校验，缺一个就在 #16
   几分钟内 `exit 1`，不会等 1.5 小时才编出一个没修复的固件。
3. **不要**把这里的文件再塞进 `files/`：`files/` 是两台机型共用的 rootfs
   覆盖层，而 gecoosac 只有 040G-MD 装，放进去会在 5585F-CT 留下孤儿文件。
4. 主题相关的现机应急用仓库根目录的 `主题_现机切换.sh`。
