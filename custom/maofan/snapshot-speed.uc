// ===== MF_PORT_SPEED_FIX_V1（v41 / 2026-12-12）==============================
// 用途：Airoha AN7581 是 DSA 交换架构，用户口 lan1~lan4 的 netdev 不导出
//   /sys/class/net/<dev>/speed（或恒为 -1），carrier 也常不导出。
//   MaoFan 上游 snapshot.uc 的 read_netdev_port() 只读这两个 sysfs 文件 →
//   speed=null / up=false → 前端 dashboard.js 的 makePortNode() 只在
//   `isWide && up && p.speed > 0` 时才显示速率，于是「物理接口」面板只剩
//   「已连接 / 未连接」，没有 2.5G / 1G / 100M 的协商速率。
//
// 修法：**追加片段**，在 `let ports = collect_ports(...)` 之后原地修正 ports，
//   不覆盖上游全文（每次编译自动同步最新 tag 仍能生效）。对
//   「已连但没速率」或「sysfs 没导出 carrier 的口」用 ethtool 补读：
//     Speed: 2500Mb/s → 2500；Link detected: yes → up=true；Duplex: Full → full
//   config 里 `ethtool-full=y` 已编入（/usr/sbin/ethtool），零新增依赖。
//   ethtool 不存在 / 口名异常 / 没输出时一律跳过，绝不改坏上游数据。
// 幂等：只按 marker 追加一次；片段本身只读 ethtool、只改内存里的 ports。
// =========================================================================
{
	let mf_ethtool = null;
	for (let cand in [ '/usr/sbin/ethtool', '/usr/bin/ethtool', '/sbin/ethtool', '/bin/ethtool' ]) {
		if (fs.access(cand)) { mf_ethtool = cand; break; }
	}
	if (mf_ethtool != null) {
		for (let i = 0; i < length(ports); i++) {
			let p = ports[i];
			if (p?.media == 'usb' || type(p?.name) != 'string')
				continue;
			if (!match(p.name, /^[A-Za-z0-9_.-]{1,32}$/))
				continue;
			// 已有有效速率的口不查，避免每次 rpcd 调用都 fork ethtool
			if (p.up && p.speed != null && p.speed > 0)
				continue;
			let mf_out = command(mf_ethtool + ' ' + p.name + ' 2>/dev/null') ?? '';
			if (!length(mf_out))
				continue;
			let mf_link = match(mf_out, /Link detected:\s*yes/i);
			let mf_sm = match(mf_out, /Speed:\s*(\d+)Mb\/s/i);
			let mf_spd = mf_sm ? +mf_sm[1] : null;
			if (mf_spd != null && mf_spd <= 0)
				mf_spd = null;
			if (mf_link)
				p.up = true;
			if (p.up && mf_spd != null)
				p.speed = mf_spd;
			if (p.up && !p.duplex) {
				let mf_dm = match(mf_out, /Duplex:\s*(Full|Half)/i);
				if (mf_dm)
					p.duplex = lc(mf_dm[1]);
			}
		}
	}
}
// ===== END MF_PORT_SPEED_FIX_V1 =============================================
