-- RAM only. Count one first attempt per round; retry outcomes are separate.
local M={}
function M.day(s)
 local date=os.date("%Y-%m-%d")
 if not s.day or s.day.date~=date then
  s.day={date=date,start=os.time(),total=0,good=0,failed=0,unknown=0,recovered=0,
   confirmed=0,switches=0,automatic=0,failovers=0,minutes={},targets={},providers={},history={}}
 end
 return s.day
end
local function cap(a,x,n)
 table.insert(a,1,x)
 if #a>n then table.remove(a) end
end
function M.event(s,key,id,info)
 local e=info or {}
 e.at=os.time();e.key=key;e.id=id
 cap(s.events,e,80)
end
function M.step(s,targets,results,attempt,id,limit)
 local d=M.day(s)
 local at=os.time()
 local step={at=at,ms=0,failed={},unknown={}}
 for i,x in ipairs(results) do
  local url=targets[i].url
  local v=d.targets[url] or {n=0,good=0,unknown=0}
  d.targets[url]=v
  v.state=x.state;v.at=at;v.id=id;v.code=x.code;v.ms=x.ms
  if attempt==1 then
   v.n=v.n+1
   if x.state=="ok" then v.good=v.good+1 elseif x.state=="unknown" then v.unknown=v.unknown+1 end
  end
  step.ms=math.max(step.ms,x.ms or 0)
  local list=x.state=="fail" and step.failed or x.state=="unknown" and step.unknown
  if list then list[#list+1]=url:match("://([^/]+)") or url end
 end
 if attempt==1 then
  local minute=math.floor(at/60)
  for k in pairs(d.minutes) do if tonumber(k)<minute-59 then d.minutes[k]=nil end end
  local key=tostring(minute)
  local b=d.minutes[key] or {n=0,good=0,ms=0}
  d.minutes[key]=b;b.n=b.n+1;b.ms=b.ms+step.ms
  d.ms=step.ms;d.total=d.total+1
  if #step.failed>0 then
   d.failed=d.failed+1
   cap(d.history,{at=at,id=id,limit=limit,steps={step}},16)
   M.event(s,"first",id,{sites=step.failed})
  elseif #step.unknown>0 then
   d.unknown=d.unknown+1
   M.event(s,"unclear",id,{sites=step.unknown})
  else
   b.good=b.good+1;d.good=d.good+1
  end
 elseif d.history[1] then
  local steps=d.history[1].steps
  steps[#steps+1]=step
 end
end
function M.backup(s,v,ms)
 s.observed=s.observed or {}
 s.observed[v.id]={at=os.time(),ms=ms}
 local d=M.day(s)
 local key=v.provider~="" and v.provider or "—"
 local x=d.providers[key] or {good=0,n=0,unknown=0}
 d.providers[key]=x
 if not ms then x.unknown=x.unknown+1;return end
 x.n=x.n+1
 if ms>=0 then x.good=x.good+1 end
end
function M.services(old,new,id)
 if old.node~=id then old={} end
 new.node=id
 new.trends={}
 local function add(k,state)
  new.trends[k]=((old.trends and old.trends[k] or "")..(state=="ok" and "+" or state=="fail" and "-" or "?")):sub(-60)
 end
 for i,x in ipairs(new.sites or {}) do add("site"..i,x.state) end
 for _,k in ipairs({"gateway","ip","dns","localdns"})do add(k,new[k] and "ok" or "fail") end
 for _,k in ipairs({"direct","baidu"})do if new[k] then add(k,new[k].state) end end
 return new
end
return M
