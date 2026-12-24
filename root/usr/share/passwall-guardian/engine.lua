return function(R,A)
local C=R.core
local pending=R.config..".pending"
local D=dofile(R.base.."/analysis.lua")
local event=D.event
local function rollback(s,p)
 if not p.hash or not A.set(p.to,p.from,p.hash) then event(s,"conflict");return end
 if A.restart() then os.remove(pending);event(s,"rollback",p.from)
 else event(s,"manual") end
end
local function change(cfg,s,inv,dst,hash,targets,reason)
 local start=os.time()
 local lock=R.lock("policy")
 if not lock then return event(s,"busy") end
 if cfg.rev~=R.settings().rev or A.fingerprint()~=hash then lock:close();return event(s,"changed") end
 local p={from=inv.active.id,to=dst.id}
 R.write(pending,p)
 p.hash=A.set(p.from,p.to,hash)
 if not p.hash then
  if A.fingerprint()==hash then os.remove(pending) end
  lock:close();return event(s,"conflict")
 end
 R.write(pending,p)
 s.hold=os.time()+cfg.cooldown
 if A.restart() and A.verify(dst.id,inv.port,targets,cfg.timeout) then
  os.remove(pending)
  s.owner=dst.paid and dst.id or nil
  local d=D.day(s)
  d.switches=d.switches+1
  if reason~="manualSwitch" then d.automatic=d.automatic+1 end
  if reason=="switched" then d.failovers=d.failovers+1 end
  event(s,reason,dst.id,{from=p.from,elapsed=os.time()-start,old=inv.active.name,new=dst.name})
 else rollback(s,p) end
 lock:close()
end
-- Keep the actual rolling rating at each observation, not estimated past scores.
local function recordScore(state,id,list,main)
 local v={}
 C.rate(v,list)
 local history=state.history[id] or {}
 history[#history+1]={os.time(),v.score,main and 1 or 0}
 if #history>30 then table.remove(history,1) end
 state.history[id]=history
end
local function remember(state,v,ms)
 D.backup(state,v,ms)
 state.checked[v.id]=ms and ms>=0 and os.time() or nil
 if ms~=nil then
  local list=state.samples[v.id] or {}
  C.sample(list,ms);state.samples[v.id]=list
  recordScore(state,v.id,list,false)
 end
 return ms
end
local function wave(cfg,s,list,targets)
 local values={}
 if A.wave then values=A.wave(list,targets,cfg.timeout)
 else for i,v in ipairs(list)do values[i]=A.candidate(v,targets,cfg.timeout) end end
 local winner,complete=nil,true
 for i,v in ipairs(list)do
  local ms=remember(s,v,values[i])
  if ms==nil then complete=false elseif ms>=0 then winner=winner or v end
 end
 return winner,complete
end
return function(cfg,s,inv,job)
 local targets=assert(C.targets(cfg.targets))
 local full={}
 local api={url="https://api.openai.com/robots.txt",codes={[200]=true,[404]=true}}
 for _,t in ipairs(targets)do
  full[#full+1]=t
  if t.url==api.url then cfg.api=0 end
 end
 if cfg.api>0 then
  full[#full+1]=api
  if not inv.active or s.node~=inv.active.id or not s.apiAt or os.time()-s.apiAt>=cfg.api or s.apiFailed then
   targets=full;s.apiAt=os.time()
  end
 end
 local p=R.load(pending)
 if p then
  if cfg.enabled and cfg.auto and not inv.issue and p.hash and inv.active.id==p.to and p.hash==A.fingerprint() then
   rollback(s,p)
  elseif not s.blocked then event(s,"manual") end
  s.blocked=true;return
 end
 s.blocked=nil
 if not cfg.enabled or inv.issue then return end
 local hash=A.fingerprint()
 local id=inv.active.id
 -- Keep main-line samples separate from standby rankings.
 if s.sampleTargets~=cfg.targets then
  s.checked={};s.mainSamples={};s.history={};s.sampleTargets=cfg.targets
 end
 if s.node~=id then
  if s.node then s.checked[s.node]=nil end
  s.mainSamples={}
 end
 s.history=s.history or {}
 local present={}
 for _,v in ipairs(inv.nodes)do present[v.id]=true end
 for key in pairs(s.samples)do if not present[key] then s.samples[key]=nil end end
 for key in pairs(s.history)do if not present[key] then s.history[key]=nil end end
 for key in pairs(s.checked)do if not present[key] then s.checked[key]=nil end end
 for key in pairs(s.observed or {}) do if not present[key] then s.observed[key]=nil end end
 local d=D.day(s)
 local function diagnostics()
  if (job and job.action=="diagnose") or not s.services.at or os.time()-s.services.at>=180 or s.services.node~=id then
   s.services=D.services(s.services,A.diagnose(inv.port,cfg.timeout),id)
  end
 end
 local result=A.batch(inv.port,targets,cfg.timeout)
 if s.node~=id or s.rev~=cfg.rev then s.trend="";s.returnId=nil end
 s.rev=cfg.rev;s.urls={}
 for _,target in ipairs(targets)do s.urls[#s.urls+1]=target.url end
 s.at=os.time();s.node=id;s.last=result
 s.trend=((s.trend or "")..(C.all(result) and "+" or "-")):sub(-60)
 D.step(s,targets,result,1,id,cfg.retries)
 local bad=C.intersect(nil,result)
 local h=bad and d.history[1]
 if bad then
  for i=2,cfg.retries do
   A.sleep(cfg.pause)
   local subset,index={},{}
   for k,t in ipairs(targets)do
    if bad[k] then subset[#subset+1]=t;index[#subset]=k end
   end
   local timeout=cfg.retry>0 and cfg.retry or cfg.timeout
   if i==cfg.retries and i>2 then timeout=cfg.timeout end
   local check=A.batch(inv.port,subset,timeout)
   D.step(s,subset,check,i,id,cfg.retries)
   for k,x in ipairs(check) do s.last[index[k]]=x end
   bad=C.intersect(bad,s.last)
   if not bad then
    h.reason=C.all(s.last) and "recovered" or "unknown"
    if h.reason=="recovered" then d.recovered=d.recovered+1 end
    event(s,h.reason,id,{tries=i-1});break
   end
  end
 end
 if targets==full then s.apiFailed=s.last[#targets].state=="fail" end
 if s.owner~=id then s.owner=nil end
 local ms=-1
 if C.all(s.last) then
  ms=0
  for _,x in ipairs(s.last) do ms=math.max(ms,x.ms or 0) end
 end
 C.sample(s.mainSamples,ms)
 recordScore(s,id,s.mainSamples,true)
 s.checked[id]=ms>=0 and os.time() or nil
 local function poolFor(paid)
  local pool=C.order(inv.nodes,inv.active,cfg,paid)
  if inv.managed and (bad or s.owner or (job and job.action=='switch')) then
   for i=#pool,1,-1 do
    local r=pool[i].region
    if r~='TW' and r~='US' and r~='JP' then table.remove(pool,i) end
   end
  end
  return pool
 end
 local regular=poolFor(false)
 if job and job.action=="retest" then
  s.queue={}
  for _,v in ipairs(regular)do s.queue[#s.queue+1]=v.id end
  s.progress={at=os.time(),total=#regular,left=#regular}
 end
 if job and job.action=="diagnose" then diagnostics() end
 if bad then
  d.confirmed=d.confirmed+1;h.reason="failed"
  event(s,"failed",id)
 end
 if job and job.action=="switch" then
  if not cfg.auto or job.active~=id or job.rev~=cfg.rev or job.hash~=hash or os.time()-job.at>90 then return event(s,"changed") end
  for _,v in ipairs(regular)do
   if v.id==job.id then
    if not wave(cfg,s,{v},full) then return event(s,"rejected",v.id) end
    return change(cfg,s,inv,v,hash,full,"manualSwitch")
   end
  end
  return event(s,"rejected",job.id)
 end
 if bad then
  if not cfg.auto or os.time()<(s.hold or 0) or #regular==0 then
   h.reason=not cfg.auto and "monitor" or #regular==0 and "empty" or "cooling"
   return diagnostics()
  end
  local complete=true
  for _,paid in ipairs({false,true})do
   if paid and not (cfg.emergency and complete) then break end
   local pool=paid and poolFor(true) or regular
   if cfg.isolate then pool=C.eligible(pool,s) end
   if paid and #pool>0 then event(s,"emergency") end
   for start=1,#pool,3 do
    if A.fingerprint()~=hash or R.settings().rev~=cfg.rev then return event(s,"changed") end
    local group={}
    for i=start,math.min(#pool,start+2)do group[#group+1]=pool[i] end
    local v,known
    if paid then
     for _,x in ipairs(group)do
      local test=A.candidate(x,full,cfg.timeout)
      if test and test>=0 then v=x;break end
     end
    else
     v,known=wave(cfg,s,group,full)
     complete=complete and known
    end
    if v then
     if not C.intersect(bad,A.batch(inv.port,targets,cfg.timeout)) then
      h.reason="retained";return event(s,"retained",id)
     end
     change(cfg,s,inv,v,hash,full,"switched")
     h.reason=s.events[1].key;h.to=v.name
     return
    end
   end
  end
  h.reason="noBackup";event(s,"noBackup")
 elseif #regular>0 then
  local group={}
  local byId={}
  for _,v in ipairs(regular)do byId[v.id]=v end
  while s.queue and #s.queue>0 and #group<3 do
   local v=byId[table.remove(s.queue,1)]
   if v then group[#group+1]=v end
  end
  if s.progress then s.progress.left=#s.queue end
  if #group==0 then
   table.sort(regular,function(a,b)return a.id<b.id end)
   s.cursor=(s.cursor or 0)%#regular+1
   group[1]=s.owner and byId[s.returnId] or regular[s.cursor]
  end
  local v=wave(cfg,s,group,full)
  if cfg.auto and s.owner and v then
   if s.returnId==v.id and os.time()>=(s.hold or 0) then
    s.returnId=nil;return change(cfg,s,inv,v,hash,full,"returned")
   end
   s.returnId=v.id
  else s.returnId=nil end
 end
 if not (job and job.action=="diagnose") then diagnostics() end
end
end
