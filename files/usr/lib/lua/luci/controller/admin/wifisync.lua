--[[
wifisync —— LuCI「网络 → 双频同步设置」
================================================================
用户 2026-12-05 要求：「能编译一个设置一个无线可以同步设置两个无线的
设置界面吗？」—— 即一处填 SSID / 密码 / 加密，2.4G 与 5G 两个射频
上的所有 wifi-iface 同时生效（双频合一）；可选给 5G 加名称后缀实现
「一处管理、两个名字」。

做法：零依赖自托管 LuCI 页面（controller + view + uci-defaults 清缓存），
全部放 files/，不 clone 第三方包、不进 package 索引、不受上游删包影响
（fastnet #40 那种迁移风险），与已有的「系统 → 文件传输」同款。

只改 ssid / encryption / key 三个字段，**不动** device / network / mode /
disabled / channel / htmode / country —— v21 定的「双频信道 auto、
2.4G 20/40MHz 共存、5G 160/80MHz、CN」完全保留。

兼容：
  · 新版段名 default_radio0 / 旧版 @wifi-iface[0] 都是 wifi-iface 类型
  · mtwifi（Airoha/MTK 闭源驱动）同样用 wifi-iface + psk2+ccmp
  · Nokia XG-040G-MD 无 WiFi：页面显示「未检测到无线接口」，不报错
安全：所有写操作在 admin 节点下（需登录）；值经长度/字符白名单校验；
      UCI set 不经过 shell，不存在命令注入；输出统一 esc() 转义。
--]]
module("luci.controller.admin.wifisync", package.seeall)

local http   = require "luci.http"
local sys    = require "luci.sys"
local disp   = require "luci.dispatcher"
local ucimod = require "luci.model.uci"

local function esc(s)
	s = tostring(s or "")
	return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
	         :gsub('"', "&quot;"):gsub("'", "&#39;"))
end

local function qs_get(key)
	local q = http.getenv("QUERY_STRING") or ""
	for k, v in q:gmatch("([^&=]+)=([^&]*)") do
		if k == key then
			return (v:gsub("+", " "):gsub("%%(%x%x)",
				function(h) return string.char(tonumber(h, 16)) end))
		end
	end
	return ""
end

local function clean(s, maxlen)
	s = tostring(s or ""):gsub("[%z\1-\31\127]", "")
	if #s > maxlen then s = s:sub(1, maxlen) end
	return s
end

function index()
	entry({"admin", "network", "wifisync"}, call("action_index"), _("双频同步设置"), 60).dependent = false
	entry({"admin", "network", "wifisync", "apply"}, call("action_apply")).leaf = true
end

local function collect()
	local c = ucimod.cursor()
	local radios, ifaces, band = {}, {}, {}

	c:foreach("wireless", "wifi-device", function(s)
		local n = s[".name"] or "-"
		local b = s.band or s.hwmode or "-"
		local is5 = (b == "5g" or b == "11a" or b == "6g" or b == "11axa")
		band[n] = is5 and "5g" or "2g"
		radios[#radios + 1] = {
			name    = n,
			band    = is5 and "5 GHz" or "2.4 GHz",
			channel = s.channel or "-",
			htmode  = s.htmode or "-",
			vendor  = s.type or "-",
			state   = (s.disabled == "1") and "已禁用" or "已启用"
		}
	end)

	c:foreach("wireless", "wifi-iface", function(s)
		local n = s[".name"] or "-"
		ifaces[#ifaces + 1] = {
			name       = n,
			device     = s.device or "-",
			band       = band[s.device or ""] or "-",
			ssid       = esc(s.ssid or ""),
			encryption = esc(s.encryption or "none"),
			haskey     = (s.key and #tostring(s.key) > 0) and "已设置" or "未设置",
			state      = (s.disabled == "1") and "已禁用" or "已启用"
		}
	end)

	return radios, ifaces, band
end

local function self_url()
	return disp.build_url("admin", "network", "wifisync")
end

function action_index()
	local radios, ifaces = collect()
	luci.template.render("wifisync/index", {
		token     = (disp.context and disp.context.token) or "",
		radios    = radios,
		ifaces    = ifaces,
		has_wifi  = (#radios > 0 or #ifaces > 0),
		msg       = qs_get("msg"),
		self_url  = self_url(),
		apply_url = disp.build_url("admin", "network", "wifisync", "apply")
	})
end

function action_apply()
	if http.getenv("REQUEST_METHOD") ~= "POST" then
		http.redirect(self_url() .. "?msg=badmethod")
		return
	end

	local ssid   = clean(http.formvalue("ssid"), 32)
	local key    = clean(http.formvalue("key"), 63)
	local enc    = tostring(http.formvalue("encryption") or "psk2+ccmp")
	local suffix = clean(http.formvalue("suffix5g"), 16)

	local enc_ok = {
		["none"] = true, ["psk2+ccmp"] = true,
		["psk2+tkip+ccmp"] = true, ["sae"] = true
	}

	if #ssid == 0 then
		http.redirect(self_url() .. "?msg=err_ssid"); return
	end
	if not enc_ok[enc] then
		http.redirect(self_url() .. "?msg=err_enc"); return
	end
	if enc ~= "none" and key ~= "" and (#key < 8 or #key > 63) then
		http.redirect(self_url() .. "?msg=err_key"); return
	end

	local _, ifaces, band = collect()
	if #ifaces == 0 then
		http.redirect(self_url() .. "?msg=nowifi"); return
	end

	-- 留空密码 = 不改密码；此时要求每个接口原本都已有 key，否则会变成开放式
	if enc ~= "none" and key == "" then
		for _, it in ipairs(ifaces) do
			if it.haskey ~= "已设置" then
				http.redirect(self_url() .. "?msg=err_key"); return
			end
		end
	end

	local c = ucimod.cursor()
	for _, it in ipairs(ifaces) do
		local target = ssid
		if suffix ~= "" and band[it.device] == "5g" then
			target = ssid .. suffix
		end
		c:set("wireless", it.name, "ssid", target)
		c:set("wireless", it.name, "encryption", enc)
		if key ~= "" then
			c:set("wireless", it.name, "key", key)
		end
		if enc == "none" then
			c:delete("wireless", it.name, "key")
		end
	end
	c:commit("wireless")

	-- 重载无线（不会改信道/频宽/国家码，只让新 SSID/密码生效）
	sys.call("wifi reload >/dev/null 2>&1")

	http.redirect(self_url() .. "?msg=ok")
end
