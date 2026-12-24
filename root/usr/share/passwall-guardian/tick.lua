local R=dofile("/usr/share/passwall-guardian/runtime.lua")
R.init()
local lock=R.lock('tick')
if not lock then return end
local cfg=R.settings()
if not cfg.enabled then return end
local state=assert(R.state())
if not state.at and not R.load(R.config..".pending") then
 local uptime=tonumber(R.read("/proc/uptime"):match("^%S+"))
 local delay=require'uci'.cursor():get("passwall","@global_delay[0]","start_delay")
 if R.core.waitForBoot(uptime,delay,require'nixio.fs'.access("/var/lock/passwall_ready.lock")) then
  lock:close()
  print(2)
  return
 end
end
local inv=R.inventory(cfg,state)
local A=dofile(R.base.."/adapter.lua")(R)
A.sleep=function(t) require'nixio'.nanosleep(t,0) end
local tick=dofile(R.base.."/engine.lua")(R,A)
local jobs=R.lock("jobs")
local job
if jobs then
 job=R.load(R.run.."/job")
 os.remove(R.run.."/job")
 jobs:close()
end
local ok=pcall(tick,cfg,state,inv,job)
state.error=not ok
state.updated=os.time()
R.write(R.run.."/state",state)
local feed=R.load('/etc/passwall-guardian-feed.json',{}) or {}
if feed.hkExtra and feed.key and not feed.all then
 local stamp=R.load(R.run..'/relay-speed.json',{}) or {}
 if os.time()-(stamp.at or 0)>=900 or stamp.at and stamp.at>os.time() then
  os.execute('lua /usr/share/passwall-guardian/speed.lua </dev/null >/dev/null 2>&1 &')
 end
end
lock:close()
print(cfg.interval)
