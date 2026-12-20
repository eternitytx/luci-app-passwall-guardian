-- Policy and inventory. No I/O in this module.
local M={}
local defaults={enabled=false,auto=false,emergency=false,interval=60,timeout=6,
 retries=3,pause=2,cooldown=120,priority="region",limit=5,
 targets="https://chatgpt.com/robots.txt 200\nhttps://openai.com/robots.txt 200",
 regions="",exclude="",paid="",aliases="",disabled={}}
M.defaults=defaults

-- PassWall starts asynchronously. Bound the grace period by router uptime,
-- so restarting Guardian cannot hide an outage on a running router.
function M.waitForBoot(uptime,delay,ready)
 if ready or not uptime or uptime<0 then return false end
 return uptime<math.min(300,math.max(0,tonumber(delay) or 1)+45)
end

local function lines(s)
 local t={}
 for l in s:gmatch("[^\r\n]+") do
  local x=l:match("^%s*(.-)%s*$")
  if x~="" then t[#t+1]=x end
 end
 return t
end
function M.targets(s)
 local list={}
 for _,row in ipairs(lines(s)) do
  local url,codes=row:match("^(%S+)%s+([%d,]+)$")
  if not url then url=row;codes="200" end
  local host,path=url:match("^https://([a-zA-Z0-9%.%-]+)(.*)$")
  if not host or #url>320 or not host:match("^[%w%-]+%..*%a$") or host:find("..",1,true)
    or (path~="" and not path:match("^/[%w%._~/%-]*$")) then return nil end
  local allowed={}
  for c in (codes..","):gmatch("([^,]*),") do
   if not c:match("^[2-5]%d%d$") then return nil end
   allowed[tonumber(c)]=true
  end
  list[#list+1]={url=url,codes=allowed}
 end
 if #list>=1 and #list<=6 then return list end
end
function M.validate(p)
 if type(p)~="table" then return nil,"config" end
 local cfg={}
 for key,v in pairs(defaults) do
  if p[key]~=nil and type(p[key])~=type(v) then return nil,key end
  if p[key]==nil then cfg[key]=v else cfg[key]=p[key] end
  if type(v)=="string" and #cfg[key]>2048 then return nil,key end
 end
 for k,r in pairs({interval={10,1800},timeout={2,20},pause={1,10},retries={2,5},cooldown={30,3600},limit={1,100}})do
  local x=cfg[k]
  if x%1~=0 or x<r[1] or x>r[2] then return nil,k end
 end
 if not M.targets(cfg.targets) then return nil,"targets" end
 if cfg.priority~="score" and cfg.priority~="region" then return nil,"priority" end
 for _,r in ipairs(lines(cfg.aliases))do if not r:match("^[A-Z][A-Z]=.+$") then return nil,"aliases" end end
 if cfg.regions~="" and not cfg.regions:match("^[A-Z,%s]+$") then return nil,"regions" end
 for r in cfg.regions:gmatch("[^,%s]+")do if #r~=2 then return nil,"regions" end end
 for k,v in pairs(cfg.disabled)do if type(k)~="string" or not k:match("^[%w_]+$") or v~=true then return nil,"disabled" end end
 return cfg
end

local function contains(s,words)
 for _,w in ipairs(lines(words))do if s:lower():find(w:lower(),1,true) then return true end end
 return false
end
local common={"HK香港","TW台湾","TW台灣","TW臺灣","SG新加坡","JP日本","US美国","US美國","KR韩国","GB英国","DE德国","FR法国","CA加拿大","AU澳大利亚","IN印度","TH泰国","NL荷兰","RU俄罗斯","MY马来西亚","BR巴西","VN越南","TR土耳其","IT意大利","CH瑞士","ES西班牙","ID印尼","CN中国","MO澳门","PH菲律宾","AE阿联酋","ZA南非","SE瑞典","PL波兰","NZ新西兰"}
function M.region(s,aliases)
 for _,rule in ipairs(lines(aliases))do
  if s:lower():find(rule:sub(4):lower(),1,true) then return rule:sub(1,2) end
 end
 local l,r=s:match("\240\159\135([\166-\191])\240\159\135([\166-\191])")
 if l then return string.char(l:byte()-101,r:byte()-101) end
 for _,v in ipairs(common)do if s:find(v:sub(3),1,true) then return v:sub(1,2) end end
 return s:match("%f[%a]([A-Z][A-Z])%f[^%a]") or "?"
end
local protocols={trojan=true,vless=true,vmess=true,shadowsocks=true,hysteria2=true,tuic=true}
function M.node(o,cfg)
 local id=o[".name"]
 if not id or not id:match("^[%w_]+$") then return end
 local name=o.remarks or id
 local r=M.region(name,cfg.aliases)
 local rate=0
 for v in name:lower():gsub("×","x"):gsub("倍","x"):gmatch("(%d+%.?%d*)%s*x")do rate=math.max(rate,tonumber(v) or 0) end
 local paid=rate>=cfg.limit or contains(name,cfg.paid)
 local valid=(o.type=="Xray" or o.type=="sing-box") and protocols[o.protocol] and o.address and o.address~="" and tonumber(o.port) and tonumber(o.port)>0 and tonumber(o.port)<=65535
 local rank=999
 local idx=0
 for code in cfg.regions:gmatch("[A-Z][A-Z]") do
  idx=idx+1
  if code==r then rank=idx end
 end
 return {id=id,name=name,provider=o.group or "",core=o.type,region=r,rank=rank,paid=paid,
  supported=not not valid,excluded=contains(name,cfg.exclude) or cfg.disabled[id]==true}
end
function M.sample(list,ms)
 list[#list+1]=ms
 if #list>30 then table.remove(list,1) end
end
function M.rate(v,list)
 local ok,sum=0,0
 for _,ms in ipairs(list)do if ms>=0 then ok=ok+1;sum=sum+ms end end
 v.n=#list;v.good=ok
 if #list==0 then v.score=-1;return end
 v.ms=ok>0 and math.floor(sum/ok) or nil
 v.score=math.floor(80*(ok+2)/(#list+3)+20*math.max(0,1-(v.ms or 6000)/6000)+.5)
end
function M.order(nodes,active,cfg,paid)
 local list={}
 for _,v in ipairs(nodes)do
  if v.id~=active.id and v.supported and not v.excluded and v.paid==paid then list[#list+1]=v end
 end
 table.sort(list,function(a,b)
  local sameA=active.region~="?" and a.region==active.region
  local sameB=active.region~="?" and b.region==active.region
  if cfg.priority=="score" and a.score~=b.score then return a.score>b.score end
  if sameA~=sameB then return sameA end
  if a.rank~=b.rank then return a.rank<b.rank end
  if a.score~=b.score then return a.score>b.score end
  return a.id<b.id
 end)
 return list
end
-- The same target must fail on every retry. A challenge or rate limit
-- doesn't prove a transport outage.
function M.intersect(previous,results)
 local bad={}
 for i,x in ipairs(results)do
  if (not previous or previous[i]) and x.state=="fail" then bad[i]=true end
 end
 return next(bad) and bad or nil
end
function M.all(results)
 for _,r in ipairs(results)do if r.state~="ok" then return false end end
 return #results>0
end
return M
