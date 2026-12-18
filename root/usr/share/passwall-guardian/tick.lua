local R=dofile("/usr/share/passwall-guardian/runtime.lua")
R.init()
local lock=R.lock('tick')
if not lock then return end
local cfg=R.settings()
if not cfg.enabled then return end
local state=assert(R.state())
local inv=R.inventory(cfg,state)
local A=dofile(R.base.."/adapter.lua")(R)
A.sleep=function(t) require'nixio'.nanosleep(t,0) end
local tick=dofile(R.base.."/engine.lua")(R,A)
local ok=pcall(tick,cfg,state,inv)
state.error=not ok
state.updated=os.time()
R.write(R.run.."/state",state)
lock:close()
print(cfg.interval)
