-- Supplemental relay candidates. Do not change the active node or AI samples.
local R=dofile('/usr/share/passwall-guardian/runtime.lua')
R.init()
local lock=R.lock('relay-speed')
if not lock then return end
local feed=R.load('/etc/passwall-guardian-feed.json',{})
if not feed.key or not feed.hkExtra or feed.all then return end
local cfg=R.settings()
if not cfg.enabled then return end
cfg.allowedRegions='HK'
local candidates={}
local M=dofile(R.base..'/selection.lua')
local c=require'uci'.cursor()
for _,v in ipairs(R.inventory(cfg,R.state()).nodes) do
 if v.region=='HK' and v.supported and not v.excluded and not v.paid and
    pcall(M.uri,c:get_all('passwall',v.id),'test') then
  candidates[#candidates+1]=v
 end
end
local dir=R.run..'/speed'
local fs=require'nixio.fs'
if not fs.lstat(dir) then assert(fs.mkdir(dir,700)) end
local P=setmetatable({run=dir},{__index=R})
local A=dofile(R.base..'/adapter.lua')(P)
local targets={{url='https://www.gstatic.com/generate_204',codes={[204]=true}}}
local results={}
for i=1,#candidates,3 do
 local batch={candidates[i],candidates[i+1],candidates[i+2]}
 local ms=A.wave(batch,targets,5)
 for j,v in ipairs(batch)do
  if ms[j] and ms[j]>=0 then results[v.id]=ms[j] end
 end
end
R.write(R.run..'/relay-speed.json',{at=os.time(),results=results})
lock:close()
