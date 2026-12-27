-- smartwan decide.lua
-- 读 matrix.json，输出 decision.txt (每行: cat<TAB>best_wan)
-- pin 类(mobile/wasu)绑同名 WAN；probe 类取质量矩阵最高分 WAN
local mf = arg[1]
if not mf then mf = "/usr/share/smartwan/matrix.json" end
local cjson = require("cjson")
local f = io.open(mf, "r")
if not f then os.exit(2) end
local d = cjson.decode(f:read("a"))
f:close()
local m = d.matrix or {}

local CLASSES = { "mobile", "wasu", "telecom", "unicom", "edu", "guangdian", "cloud", "othercn" }
local PIN = { mobile = 1, wasu = 1 }

for _, c in ipairs(CLASSES) do
  local bw
  if PIN[c] then
    bw = c
  else
    local bs = -1
    bw = "default"
    for wan, t in pairs(m) do
      local sc = (t and t[c] and t[c].score) or -1
      if sc > bs then bs = sc; bw = wan end
    end
  end
  print(c .. "\t" .. bw)
end
