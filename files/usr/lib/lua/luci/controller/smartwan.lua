module("luci.controller.smartwan", package.seeall)
local http = require("luci.http")
local cjson = require("cjson")
local uci = require("luci.model.uci").cursor()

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
	-- WAN 配置列表
	out.wans = {}
	local i = 0
	while true do
		local name = uci:get("smartwan", "@wan[" .. i .. "]", "name")
		if not name then break end
		local iface = uci:get("smartwan", "@wan[" .. i .. "]", "iface")
		local gw = uci:get("smartwan", "@wan[" .. i .. "]", "gateway") or ""
		table.insert(out.wans, { name = name, iface = iface, gateway = gw })
		i = i + 1
	end
	http.write_json(out)
end

-- 手动触发一轮（POST）
function apply()
	http.prepare_content("application/json; charset=utf-8")
	local dir = "/usr/share/smartwan"
	local ok, err = os.execute(dir .. "/scripts/run_once.sh " .. dir .. " >/dev/null 2>&1 &")
	http.write_json({ status = "triggered", ok = (ok == true) })
end
