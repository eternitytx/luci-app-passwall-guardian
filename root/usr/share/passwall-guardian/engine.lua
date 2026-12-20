return function(R,A)
local C=R.core
local pending=R.config..".pending"
local function event(s,key,id)
 table.insert(s.events,1,{at=os.time(),key=key,id=id})
 if #s.events>60 then table.remove(s.events) end
end
local function rollback(s,p)
 if not p.hash or not A.set(p.to,p.from,p.hash) then event(s,"conflict");return end
 if A.restart() then os.remove(pending);event(s,"rollback",p.from)
 else event(s,"manual") end
end
local function change(cfg,s,inv,dst,hash,targets)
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
  event(s,"switched",dst.id)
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
local function sample(cfg,state,v,targets)
 local ms=A.candidate(v,targets,cfg.timeout)
 state.checked[v.id]=ms and ms>=0 and os.time() or nil
 if ms~=nil then
  local list=state.samples[v.id] or {}
  C.sample(list,ms);state.samples[v.id]=list
  recordScore(state,v.id,list,false)
 end
 return ms
end
return function(cfg,s,inv)
 local targets=assert(C.targets(cfg.targets))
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
 local function diagnostics()
  if not s.services.at or os.time()-s.services.at>=180 or s.services.node~=id then
   s.services=A.diagnose(inv.port,cfg.timeout);s.services.node=id
  end
 end
 local result=A.batch(inv.port,targets,cfg.timeout)
 if s.node~=id or s.rev~=cfg.rev then s.trend="";s.returnId=nil end
 s.rev=cfg.rev;s.urls={}
 for _,target in ipairs(targets)do s.urls[#s.urls+1]=target.url end
 s.at=os.time();s.node=id;s.last=result
 s.trend=((s.trend or "")..(C.all(result) and "+" or "-")):sub(-60)
 local bad=C.intersect(nil,result)
 if bad then
  for i=2,cfg.retries do
   A.sleep(cfg.pause)
   s.last=A.batch(inv.port,targets,cfg.timeout)
   bad=C.intersect(bad,s.last)
   if not bad then event(s,C.all(s.last) and "recovered" or "unknown");break end
  end
 end
 if s.owner~=id then s.owner=nil end
 local ms=-1
 if C.all(s.last) then
  ms=0
  for _,x in ipairs(s.last) do ms=math.max(ms,x.ms or 0) end
 end
 C.sample(s.mainSamples,ms)
 recordScore(s,id,s.mainSamples,true)
 s.checked[id]=ms>=0 and os.time() or nil
 local regular=C.order(inv.nodes,inv.active,cfg,false)
 if bad then
  event(s,"failed",id)
  if not cfg.auto or os.time()<(s.hold or 0) or #regular==0 then return diagnostics() end
  local complete=true
  for _,v in ipairs(regular) do
   if A.fingerprint()~=hash or R.settings().rev~=cfg.rev then return event(s,"changed") end
   local ms=sample(cfg,s,v,targets)
   if ms==nil then complete=false end
   if ms and ms>=0 then
    if not C.intersect(bad,A.batch(inv.port,targets,cfg.timeout)) then return event(s,"retained") end
    return change(cfg,s,inv,v,hash,targets)
   end
  end
  if cfg.emergency and complete then
   for _,v in ipairs(C.order(inv.nodes,inv.active,cfg,true))do
    if A.fingerprint()~=hash or R.settings().rev~=cfg.rev then return event(s,"changed") end
    local ms=A.candidate(v,targets,cfg.timeout)
    if ms and ms>=0 then
     if not C.intersect(bad,A.batch(inv.port,targets,cfg.timeout)) then return event(s,"retained") end
     return change(cfg,s,inv,v,hash,targets)
    end
   end
  end
  event(s,"noBackup")
 else
  if #regular>0 then
   table.sort(regular,function(a,b)return a.id<b.id end)
   s.cursor=(s.cursor or 0)%#regular+1
   local v=regular[s.cursor]
   if s.owner and s.returnId then
    for _,x in ipairs(regular)do if x.id==s.returnId then v=x end end
   end
   local ms=sample(cfg,s,v,targets)
   if cfg.auto and s.owner and ms and ms>=0 then
    if s.returnId==v.id and os.time()>=(s.hold or 0) then
     s.returnId=nil;return change(cfg,s,inv,v,hash,targets)
    end
    s.returnId=v.id
   else s.returnId=nil end
  end
 end
 diagnostics()
end
end
