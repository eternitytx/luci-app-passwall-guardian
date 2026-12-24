-- PassWall unified node adapter. No access to subscription URLs.
return function(R)
local n,j,fs=require'nixio',require'luci.jsonc',require'nixio.fs'
local M={}
local function out(cmd)
 local f=io.popen(cmd.." 2>/dev/null")
 if not f then return "" end
 local s=f:read("*a");f:close();return s
end
local function sleep()n.nanosleep(0,100000000)end
local function probe(port,t,timeout)
 -- t.url is parsed by core.targets. Keep quoting independent of validation.
 local url="'"..t.url:gsub("'","'\\''").."'"
 local route=port and ("--noproxy '' --proxy socks5h://127.0.0.1:"..port) or "--noproxy '*'"
 local cmd="curl -q -sI -o /dev/null "..route.." --proto '=https' --max-time "..timeout.." -w '%{http_code} %{time_total}' "..url
 local code,time=out(cmd):match("^(%d+) ([%d%.]+)")
 code=tonumber(code) or 0
 return {code=code,ms=math.floor(1000*(tonumber(time) or 0)),state=t.codes[code] and "ok" or
   ((code==0 or code==408 or code>=500) and "fail" or "unknown")}
end
function M.batch(port,targets,timeout)
 local jobs,res={},{}
 for i,t in ipairs(targets)do
  local path=R.run.."/result"..n.getpid().."."..i
  os.remove(path)
  io.stdout:flush();local p=n.fork()
  if p==0 then R.write(path,probe(port,t,timeout));os.exit(0) end
  jobs[i]={pid=p,file=path}
 end
 for i,x in ipairs(jobs)do
  if x.pid then n.waitpid(x.pid) end
  res[i]=R.load(x.file) or {state="unknown",code=0,ms=0}
  os.remove(x.file)
 end
 return res
end
function M.diagnose(port,timeout)
 local targets={}
 for _,host in ipairs({"chatgpt.com","claude.ai","gemini.google.com","github.com"})do
  targets[#targets+1]={url="https://"..host.."/robots.txt",codes={[200]=true,[301]=true,[302]=true}}
 end
 local services=M.batch(port,targets,timeout)
 local gw=out("ip -4 route show default"):match("default via (%d+%.%d+%.%d+%.%d+)")
 local function ping(ip)
  return ip and tonumber(out("ping -c 1 -W 2 "..ip):match("time[=<]([%d%.]+)")) or nil
 end
 local gateway,ip=ping(gw),ping("223.5.5.5")
 local localdns=out("timeout 5 nslookup openai.com 127.0.0.1"):match("Name:.-Address")~=nil
 local baidu=probe(nil,{url="https://www.baidu.com/robots.txt",codes={[200]=true,[301]=true,[302]=true}},timeout)
 local dns=out("timeout 5 nslookup example.com"):match("Name:.-Address")~=nil
 local direct=probe(nil,{url="https://example.com/",codes={[200]=true}},timeout)
 return {at=os.time(),gateway=not not gateway,gatewayMs=gateway,ip=not not ip,ipMs=ip,localdns=localdns,baidu=baidu,dns=dns,direct=direct,sites=services}
end

local function valid(id)return type(id)=="string" and id:match("^[%w_]+$")end
local function matches(file,id,port)
 local cfg=R.load(file)
 if not cfg or type(cfg.outbounds)~="table" then return false end
 if port then
  local b=cfg.inbounds and cfg.inbounds[1]
  if not b or #cfg.inbounds~=1 or (b.protocol or b.type)~="socks" or b.listen~="127.0.0.1"
     or (b.port or b.listen_port)~=port then return false end
 end
 for _,v in ipairs(cfg.outbounds)do
  local tag=v.tag or ""
  local shunt=not port and tag:match('^PGAI:') and R.slot(require'uci'.cursor())==id
  if shunt or tag==id or tag:sub(1,#id+1)==id..":" then
   local o=require'uci'.cursor():get_all("passwall",id)
   local settings=v.settings or {}
   local server=(settings.vnext or settings.servers or {})[1] or settings
   if shunt and o and o.type=='sing-box' and v.protocol=='socks' and server.address=='127.0.0.1' then
    local p=tonumber(server.port)
    if not p then return false end
    for _,prefix in ipairs({'nodesocks_PGAI_','nodesocks_PGAccount_','nodesocks_'}) do
     if matches('/tmp/etc/passwall/'..prefix..id..'_'..p..'.json',id,p) then return true end
    end
    return false
   end
   return o and (v.type or v.protocol)==o.protocol and (v.server or server.address or ""):lower()==o.address:lower()
     and tonumber(v.server_port or server.port)==tonumber(o.port)
  end
 end
 return false
end
function M.candidate(v,targets,timeout)
 if not valid(v.id) or not v.supported then return end
 local sock=n.socket("inet","stream")
 if not sock or not sock:bind("127.0.0.1",0) then return end
 local _,port=sock:getsockname()
 local flag="guardian_"..n.getpid()
 local file="/tmp/etc/passwall/"..flag..".json"
 local bin=v.core=="Xray" and "/usr/bin/xray" or "/usr/bin/sing-box"
 if not fs.access(bin) then sock:close();return end
 os.remove(file)
 local cmd=string.format("NO_REC_PROCESS=1 timeout -k 1 6 /usr/share/passwall/app.sh run_socks flag=%s node=%s bind=127.0.0.1 socks_port=%d config_file=%s.json no_run=1",flag,v.id,port,flag)
 os.execute(cmd.." >/dev/null 2>&1")
 sock:close()
 if not matches(file,v.id,port) then os.remove(file);return end
 io.stdout:flush();local pid=n.fork()
 if pid==0 then
  local null=n.open("/dev/null","w");n.dup(null,n.stdout);n.dup(null,n.stderr)
  n.exec("/usr/bin/timeout","-k","1",tostring(timeout+5),bin,"run","-c",file)
  os.exit(1)
 end
 if not pid then os.remove(file);return end
 local exited=false
 local ok,ms=pcall(function()
  for i=1,25 do
   if n.waitpid(pid,"nohang") then exited=true;return end
   if R.read('/proc/net/tcp'):find(string.format("0100007F:%04X 00000000:0000 0A",port),1,true) then
    local results=M.batch(port,targets,timeout)
    if n.waitpid(pid,"nohang") then exited=true;return end
    local elapsed=0
    for _,x in ipairs(results)do
     if x.state=="unknown" then return end
     if x.state=="fail" then return -1 end
     elapsed=math.max(elapsed,x.ms)
    end
    return elapsed
   end
   sleep()
  end
 end)
 if not exited then n.kill(pid,n.const.SIGTERM);n.waitpid(pid) end
 os.remove(file)
 if ok then return ms end
end
-- Each worker owns its own proxy and probe paths; collect in policy order.
function M.wave(list,targets,timeout)
 local jobs,values={},{}
 for i,v in ipairs(list)do
  local file=R.run.."/wave-"..i
  os.remove(file)
  io.stdout:flush()
  local pid=n.fork()
  if pid==0 then
   local ok,ms=pcall(M.candidate,v,targets,timeout)
   if ok and ms then R.write(file,{ms=ms}) end
   os.exit(0)
  end
  jobs[i]={pid=pid,path=file}
 end
 for i,j in ipairs(jobs) do
  if j.pid then n.waitpid(j.pid) end
  values[i]=(R.load(j.path) or {}).ms
  os.remove(j.path)
 end
 return values
end
function M.fingerprint()
 return out("sha256sum /etc/config/passwall"):match("^(%x+)")
end
function M.set(from,to,hash)
 if not valid(to) or not hash or hash~=M.fingerprint() then return end
 local c=require'uci'.cursor()
 local current,managed=R.slot(c)
 if current~=from or c:get("passwall",to)~="nodes" or
  c:get("passwall","@global[0]","enabled")~="1" or next(c:changes("passwall") or {}) then return end
 local sub=n.open("/var/lock/passwall_sub_rule.lock","a","600")
 if not sub or not sub:lock("tlock") then return end
 local ok=pcall(function()
  assert(os.execute('flock -n /var/lock/passwall.lock true >/dev/null 2>&1')==0)
  assert(hash==M.fingerprint())
  if managed then
   assert(c:get('passwall','PGMain','PGAccount')==from)
   for _,key in ipairs({'PGAI','PGAccount'})do assert(c:set('passwall','PGMain',key,to)) end
   if c:get('passwall','PGFast','fallback_node')==from then assert(c:set('passwall','PGFast','fallback_node',to)) end
  else assert(c:set('passwall','@global[0]','node',to)) end
  assert(c:commit('passwall'))
 end)
 sub:close()
 if not ok or R.slot(require'uci'.cursor())~=to then return end
 return M.fingerprint()
end
function M.restart()
 return os.execute("timeout -k 3 35 /etc/init.d/passwall restart >/dev/null 2>&1")==0
end
function M.verify(id,port,targets,timeout)
 for i=1,60 do
  if matches("/tmp/etc/passwall/acl/default/global.json",id) then
   return R.core.all(M.batch(port,targets,timeout))
  end
  sleep()
 end
 return false
end
return M
end
