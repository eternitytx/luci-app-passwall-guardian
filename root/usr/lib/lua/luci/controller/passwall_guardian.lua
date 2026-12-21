module("luci.controller.passwall_guardian",package.seeall)
local http=require'luci.http'
local json=require'luci.jsonc'
local R=dofile("/usr/share/passwall-guardian/runtime.lua")
function index()
 entry({"admin","services","passwall_guardian","action"},post("action")).leaf=true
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
function status()send(function()return R.snapshot(http.formvalue("insights")=="1")end)end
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

function action()
 send(function()
  local a=http.formvalue("action")
  if a~="switch" and a~="diagnose" and a~="retest" then return {error="invalid"} end
  local cfg=R.settings()
  local inv=R.inventory(cfg,R.state())
  if not cfg.enabled or inv.issue then return {error=inv.issue or "disabled"} end
  local job={action=a,at=os.time(),rev=cfg.rev,active=inv.active.id}
  if a=="switch" then
   if not cfg.auto or http.formvalue("active")~=job.active or tonumber(http.formvalue("rev"))~=cfg.rev then return {error="changed"} end
   for _,n in ipairs(R.core.order(inv.nodes,inv.active,cfg,false)) do
    if n.id==http.formvalue("id") and n.name==http.formvalue("name") and n.provider==http.formvalue("provider") then job.id=n.id end
   end
   job.hash=dofile(R.base.."/adapter.lua")(R).fingerprint()
   if not job.id or not job.hash then return {error="changed"} end
  end
  local lock=R.lock("jobs")
  if not lock then return {error="busy"} end
  local previous=R.load(R.run.."/job")
  if previous and os.time()-previous.at<90 then lock:close();return {error="busy"} end
  R.write(R.run.."/job",job)
  lock:close()
  R.write(R.run.."/refresh",{})
  return {ok=true}
 end)
end
