local n,fs,j=require'nixio',require'nixio.fs',require'luci.jsonc'
local M={}
M.base="/usr/share/passwall-guardian"
M.run="/tmp/passwall-guardian"
M.config="/etc/passwall-guardian.json"
M.core=dofile(M.base.."/core.lua")
local C=M.core
local function conflict()
 for name in fs.dir("/etc/init.d") do
  if name:match("^passwall.*failover") then return true end
 end
 return false
end
function M.init()
 if not fs.lstat(M.run) then fs.mkdir(M.run,700) end
 local s=assert(fs.lstat(M.run))
 assert(s.type=="dir" and s.uid==0)
 fs.chmod(M.run,700)
end
function M.read(path)
 local f=io.open(path)
 if not f then return "" end
 local s=f:read("*a");f:close();return s
end
function M.load(path,fallback)
 local raw=M.read(path)
 if raw=="" then return fallback end
 local ok,t=pcall(j.parse,raw)
 if ok and type(t)=="table" then return t end
end
function M.write(path,t)
 local tmp=path..".tmp."..n.getpid()
 local f=assert(io.open(tmp,"w"));fs.chmod(tmp,600)
 assert(f:write(j.stringify(t)));assert(f:close());assert(os.rename(tmp,path))
end
function M.lock(name)
 local f=assert(n.open(M.run.."/"..name,"a","600"))
 if f:lock("tlock") then return f end
 f:close()
end
function M.settings()
 local p=M.load(M.config,{})
 if p.isolate==nil then
  local legacy=M.load("/etc/eternity-isolation.json",{})
  p.isolate=legacy and legacy.enabled==true or false
 end
 local cfg=assert(C.validate(p))
 cfg.rev=p.rev or 0
 return cfg
end
-- Only manage the designated slots of a Guardian shunt.
function M.slot(c)
 local id=c:get('passwall','@global[0]','node')
 if id=='PGMain' and c:get('passwall',id,'protocol')=='_shunt' and
    c:get('passwall',id,'shunt_group')=='Guardian' then
  return c:get('passwall',id,'PGAI'),true
 end
 return id,false
end
function M.inventory(cfg,state)
 local c=require'uci'.cursor()
 local function get(k)return c:get("passwall","@global[0]",k)end
 local id,managed=M.slot(c)
 local inv={managed=managed,nodes={},feeds={},port=tonumber(get("node_socks_port") or "1070")}
 c:foreach("passwall","nodes",function(o)
  if managed and (o[".name"]=="PGMain" or o[".name"]=="PGFast") then return end
  local v=C.node(o,cfg)
  if v then
   C.rate(v,state.samples[v.id] or {})
   local obs=(state.observed or {})[v.id]
   if obs then
    v.probe=obs
    if os.time()-obs.at<3600 and obs.ms then v.recent=obs.ms>=0 and "ok" or "fail" end
   end
   if id==v.id then inv.active=v end
   inv.nodes[#inv.nodes+1]=v
  end
 end)
 -- Never return raw log lines or subscription URLs.
 local reports={}
 local log=io.open("/tmp/log/passwall.log","r")
 if log then
  log:seek("set",math.max(0,(log:seek("end") or 0)-65536))
  for line in log:lines()do
   local name,count=line:match("成功解析【(.-)】节点数量：(%d+)")
   local same=line:match("订阅:【(.-)】没有变化")
   local failed=line:match("【(.-)】订阅失败")
   if name or same or failed then
    reports[name or same or failed]={time=line:match("(%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d)"),
     status=name and "parsed" or same and "unchanged" or "feedFailed",count=tonumber(count)}
   end
  end
  log:close()
 end
 c:foreach("passwall","subscribe_list",function(o)
  local expiry=o.expired_date or ""
  local y,m,d=expiry:match("^(%d%d%d%d)%D(%d%d?)%D(%d%d?)")
  local days
  if y and tonumber(m)<=12 and tonumber(d)<=31 then
   days=math.floor((os.time{year=tonumber(y),month=tonumber(m),day=tonumber(d),hour=23,min=59}-os.time())/86400)
  end
  local ids,count={},0
  for _,v in ipairs(inv.nodes)do if v.provider==o.remark then ids[v.id]=true;count=count+1 end end
  local prev=state.feeds[o[".name"]]
  local plus,minus=0,0
  if prev then
   for k in pairs(ids)do if not prev.ids[k] then plus=plus+1 end end
   for k in pairs(prev.ids)do if not ids[k] then minus=minus+1 end end
  end
  local delta=(plus+minus>0) and {plus=plus,minus=minus,at=os.time()} or (prev and prev.delta)
  state.feeds[o[".name"]]={ids=ids,delta=delta}
  inv.feeds[#inv.feeds+1]={name=o.remark or "",report=reports[o.remark],expiry=expiry,days=days,remaining=o.rem_traffic or "",count=count,delta=delta}
 end)
 if get('enabled')~='1' then inv.issue='disabled'
 elseif not inv.active or not inv.active.supported then inv.issue='unsupported'
 elseif not inv.port or inv.port%1~=0 or inv.port<1 or inv.port>65535 then inv.issue='port'
 elseif not fs.access('/usr/share/passwall/app.sh') or not M.read('/usr/share/passwall/app.sh'):find('node_socks_port',1,true) then inv.issue='unsupported'
 elseif conflict() then inv.issue='conflict' end
 return inv
end
function M.state()
 return M.load(M.run.."/state",{events={},samples={},feeds={},trend="",services={}})
end
function M.snapshot(insights)
 local cfg=M.settings()
 local state=M.state()
 dofile(M.base.."/analysis.lua").day(state)
 local inv=M.inventory(cfg,state)
 local detail
 if insights==true then
  local ok,v=pcall(function()
   return dofile(M.base.."/insights.lua")(M,state,{active=inv.active and inv.active.id,nodes=inv.nodes})
  end)
  if ok then detail=v end
 end
 local Mfeed=dofile(M.base.."/selection.lua")
 Mfeed.pick(M,Mfeed.options(M),inv,state,cfg)
 state.samples=nil;state.feeds=nil;state.history=nil;state.observed=nil;state.queue=nil
 return {insights=detail,policy=cfg,status=state,nodes=inv.nodes,feeds=inv.feeds,active=inv.active and inv.active.id,
  issue=inv.issue,now=os.time(),pending=not not fs.access(M.config..".pending")}
end
function M.save(p)
 local cfg,err=C.validate(p)
 if not cfg then return {error=err} end
 local lock=M.lock("policy")
 if not lock then return {error="busy"} end
 local current=M.settings()
 if current.rev~=p.rev then lock:close();return {error="revision"} end
 if cfg.enabled and cfg.auto then
  local inv=M.inventory(cfg,M.state())
  if inv.issue or #C.order(inv.nodes,inv.active,cfg,false)==0 then
   lock:close();return {error=inv.issue or "empty"}
  end
 end
 cfg.rev=current.rev+1
 M.write(M.config,cfg)
 lock:close()
 return {ok=true}
end
return M
