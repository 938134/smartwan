module("luci.controller.smartwan", package.seeall)
local http = require("luci.http")
-- 依赖容错: cjson/luaci 不可用时降级，避免整个 controller 加载失败导致菜单消失/500
local has_cjson, cjson = pcall(require, "cjson")
if not has_cjson then cjson = nil end
local uci_ok, uci_cursor = pcall(function()
	return require("luci.model.uci").cursor()
end)
local uci = uci_ok and uci_cursor or nil

function index()
	entry({"admin", "services", "smartwan"},
		view("smartwan/status"), _("多 WAN 智能选路"), 60)
	entry({"admin", "services", "smartwan", "data"}, call("data")).leaf = true
	entry({"admin", "services", "smartwan", "apply"}, post("apply")).leaf = true
end

local function read_file(p)
	local f = io.open(p, "r")
	if not f then return nil end
	local c = f:read("*a")
	f:close()
	return c
end

local function decode(p)
	if not cjson then return nil end
	local c = read_file(p)
	if not c then return nil end
	local ok, v = pcall(cjson.decode, c)
	if ok then return v end
	return nil
end

-- 聚合数据端点（供前端渲染）
function data()
	http.prepare_content("application/json; charset=utf-8")
	local dir = "/usr/share/smartwan"
	local out = { status = "ok" }
	out.meta = decode(dir .. "/db/meta.json")
	out.matrix = decode(dir .. "/matrix.json")
	out.decision = read_file(dir .. "/decision.txt")
	out.log = read_file(dir .. "/smartwan.log")
	-- WAN 配置列表（uci 不可用时跳过）
	out.wans = {}
	if uci then
		local i = 0
		while true do
			local name = uci:get("smartwan", "@wan[" .. i .. "]", "name")
			if not name then break end
			local iface = uci:get("smartwan", "@wan[" .. i .. "]", "iface")
			local gw = uci:get("smartwan", "@wan[" .. i .. "]", "gateway") or ""
			table.insert(out.wans, { name = name, iface = iface, gateway = gw })
			i = i + 1
		end
	end
	if not cjson then
		http.status(500, "cjson 依赖缺失")
		http.write("<pre>lua-cjson 未安装: opkg install lua-cjson</pre>")
		return
	end
	http.write_json(out)
end

-- 手动触发一轮（POST）
function apply()
	http.prepare_content("application/json; charset=utf-8")
	local dir = "/usr/share/smartwan"
	os.execute(dir .. "/scripts/run_once.sh " .. dir .. " >> " .. dir .. "/smartwan.log 2>&1 &")
	http.write_json({ status = "triggered", ok = true })
end