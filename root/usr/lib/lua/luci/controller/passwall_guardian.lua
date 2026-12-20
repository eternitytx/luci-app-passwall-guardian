module("luci.controller.passwall_guardian",package.seeall)
local http=require'luci.http'
local json=require'luci.jsonc'
local R=dofile("/usr/share/passwall-guardian/runtime.lua")
function index()
 entry({"admin","services","passwall_guardian"},template("passwall_guardian"),"PassWall Guardian",62).dependent=true
 entry({"admin","services","passwall_guardian","status"},call("status")).leaf=true
 entry({"admin","services","passwall_guardian","feed"},post("feed")).leaf=true
 entry({"admin","services","passwall_guardian","save"},post("save")).leaf=true
end
local function send(fn)
 local ok,t=pcall(function()R.init();return fn()end)
 http.header("Cache-Control","no-store")
 http.prepare_content("application/json")
 http.write(json.stringify(ok and t or {error="internal"}))
end
function status()send(R.snapshot)end
function save()
 send(function()
  local body=http.formvalue("policy") or ""
  if #body>65536 then return {error="size"} end
  local r=R.save(json.parse(body))
  if r.ok then R.write(R.run.."/refresh",{}) end
  return r
 end)
end

function feed()
 send(function()
  local M=dofile(R.base.."/selection.lua")
  local raw=http.formvalue("options") or "{}"
  assert(#raw<1024)
  return M.manage(R,http.formvalue("action"),json.parse(raw))
 end)
end
