-- Explicit opt-in integration test in a temporary copy, with local lab.lua.
local r=dofile("lab.lua")
assert(r.run:match("^/tmp/guardian%-lab"))
r.init()
local x=r.inventory(r.settings(),r.state())
local a=dofile("adapter.lua")(r)
local t=r.core.targets(r.settings().targets)
local checked={}
for _,v in ipairs(x.nodes)do
 if v.supported and not v.paid and not v.excluded and (checked[v.core] or 0)<2 then
  checked[v.core]=(checked[v.core] or 0)+1
  local result=a.candidate(v,t,8)
  print(v.core,result)
  if result and result>=0 then checked[v.core]=2 end
 end
end
