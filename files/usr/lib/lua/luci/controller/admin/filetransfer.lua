--[[
filetransfer —— LuCI「系统 → 文件传输」：把本地文件上传到 /www 目录
================================================================
用户 2026-11-29 要求「在系统里添加一个文件传输插件，我可以自己上传
文件到 WWW 目录等」。做成零依赖的自托管 LuCI 页面，放进 files/ 即可，
不 clone 第三方仓库、不进 package 索引、不受上游删包影响（fastnet #40
那种迁移风险），也不需要 Go/Rust 二进制。

两条写入路径（双保险，任何一条都能用）：
  ① multipart 文件上传：luci.http.setfilehandler(meta, chunk, eof)，
     LuCI 长期稳定 API（luci-mod-status 的 sysupgrade 也用它）。
  ② 文本粘贴：普通表单字段 content + filename，走 http.formvalue()，
     即使 dispatcher 已提前消费 POST body，这条也一定生效。
     适合 HTML / CSS / JS / 配置等文本文件。

安全：文件名取 basename、去控制字符、拒绝 . / ..；子目录只允许
[A-Za-z0-9._/-] 且拒绝 ..；根目录固定 /www（UCI 可改，但限制在 /www
及其子目录内），杜绝路径穿越。所有写操作都要求已登录 LuCI。
--]]
module("luci.controller.admin.filetransfer", package.seeall)

local http = require "luci.http"
local fs   = require "nixio.fs"
local sys  = require "luci.sys"
local disp = require "luci.dispatcher"

function index()
	entry({"admin", "system", "filetransfer"}, call("action_index"), _("文件传输"), 89).dependent = false
	entry({"admin", "system", "filetransfer", "upload"}, call("action_upload")).leaf = true
	entry({"admin", "system", "filetransfer", "delete"}, call("action_delete")).leaf = true
end

local function urldecode(s)
	return (tostring(s or ""):gsub("+", " "):gsub("%%(%x%x)",
		function(h) return string.char(tonumber(h, 16)) end))
end

-- 只从 QUERY_STRING 读，不触发 POST body 解析（setfilehandler 必须先注册）
local function qs_get(key)
	local q = http.getenv("QUERY_STRING") or ""
	for k, v in q:gmatch("([^&=]+)=([^&]*)") do
		if k == key then return urldecode(v) end
	end
	return ""
end

local function safe_name(s)
	s = tostring(s or ""):gsub("\\", "/")
	s = s:match("([^/]+)$") or ""
	if s == "" or s == "." or s == ".." then return nil end
	s = s:gsub("[%z\1-\31]", "_")
	return s
end

local function safe_sub(s)
	s = tostring(s or ""):gsub("\\", "/")
	if s:sub(1, 1) == "/" then s = s:sub(2) end
	if s:find("%.%.") then return "" end
	-- 黑名单：去控制字符与 shell 元字符，中文/空格都保留（路径已用单引号包）
	s = s:gsub("[%z\1-\31]", ""):gsub("[|;&`%%$]", "_"):gsub("/+", "/")
	if s:sub(-1) == "/" then s = s:sub(1, -2) end
	return s
end

local function get_root()
	local uci = require "luci.model.uci".cursor()
	local r = uci:get("filetransfer", "main", "root")
	if type(r) ~= "string" or r == "" then r = "/www" end
	if r ~= "/www" and r:sub(1, 5) ~= "/www/" then r = "/www" end
	return r
end

local function dest_dir(sub)
	local base = get_root()
	if sub ~= "" then
		base = base .. "/" .. sub
		sys.call("mkdir -p '" .. base .. "' 2>/dev/null")
	end
	return base
end

local function jstr(s)
	return '"' .. tostring(s or ""):gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('[\r\n]', ' ') .. '"'
end

function action_index()
	local list = {}
	local root = get_root()
	local iter = fs.dir(root)
	if iter then
		for f in iter do
			local st = fs.stat(root .. "/" .. f)
			if st then
				list[#list + 1] = {
					name = f,
					size = tonumber(st.size) or 0,
					mtime = tonumber(st.mtime) or 0,
					dir = (st.type == "dir")
				}
			end
		end
	end
	table.sort(list, function(a, b) return a.name < b.name end)

	luci.template.render("filetransfer/index", {
		token      = (disp.context and disp.context.token) or "",
		root       = root,
		files      = list,
		msg        = qs_get("msg"),
		upload_url = disp.build_url("admin/system/filetransfer/upload"),
		delete_url = disp.build_url("admin/system/filetransfer/delete"),
		self_url   = disp.build_url("admin/system/filetransfer")
	})
end

function action_upload()
	local sub  = safe_sub(qs_get("subdir"))
	local base = dest_dir(sub)
	local saved = {}
	local fd = nil

	-- ① multipart：先注册回调，后面的 formvalue() 才触发解析
	if http.setfilehandler then
		http.setfilehandler(function(meta, chunk, eof)
			if not fd then
				local raw = (type(meta) == "table" and
					(meta.file or meta.filename or meta.name)) or "upload.bin"
				local n = safe_name(raw)
				if n then
					fd = io.open(base .. "/" .. n, "wb")
					if fd then saved[#saved + 1] = n end
				end
			end
			if fd and chunk then fd:write(chunk) end
			if fd and eof then fd:close(); fd = nil end
			return true
		end)
	end

	-- 触发解析（同时读取普通字段）；② 文本粘贴兜底
	local content = http.formvalue("content")
	local textname = http.formvalue("filename")
	if content and content ~= "" then
		local n = safe_name(textname)
		if n then
			local f = io.open(base .. "/" .. n, "wb")
			if f then f:write(content); f:close(); saved[#saved + 1] = n end
		end
	end

	local out = { "{\"ok\":" .. (#saved > 0 and "true" or "false") ..
	              ",\"dir\":" .. jstr(base) .. ",\"files\":[" }
	for i, n in ipairs(saved) do
		if i > 1 then out[#out + 1] = "," end
		out[#out + 1] = jstr(n)
	end
	out[#out + 1] = "]}"
	http.prepare_content("application/json")
	http.write(table.concat(out))
end

function action_delete()
	local n   = safe_name(qs_get("name"))
	local sub = safe_sub(qs_get("subdir"))
	local base = dest_dir(sub)
	if n then os.remove(base .. "/" .. n) end
	http.redirect(disp.build_url("admin/system/filetransfer") .. "?msg=deleted")
end
