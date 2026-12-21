-- Only the authenticated administrator may issue or revoke a feed.
local n=require'nixio'
local M={}
local path='/etc/passwall-guardian-feed.json'
local function enc(s)
 return (s:gsub('[^%w%-._~]',function(c)return string.format('%%%02X',c:byte())end))
end
local function required(s)return assert(type(s)=='string' and #s>0 and s)end
function M.uri(o,name)
 local host=required(o.address)
 assert(host:match('^[%w.:%-]+$'))
 if host:find(':',1,true) then host='['..host..']' end
 local port=assert(tonumber(o.port));assert(port%1==0 and port>0 and port<65536)
 local addr='@'..host..':'..port
 local suffix='#'..enc(name)
 local p=o.protocol
 local params={}
 local function q(k,v)if v and v~='' then params[#params+1]=k..'='..enc(v) end end
 local function uri(auth)
  return p..'://'..enc(required(auth))..addr..(#params>0 and '?'..table.concat(params,'&') or '')..suffix
 end
 if p=='shadowsocks' then
  assert(not o.plugin or o.plugin=='')
  local cred=n.bin.b64encode(required(o.method)..':'..required(o.password)):gsub('%+','-'):gsub('/','_'):gsub('=+$','')
  return 'ss://'..cred..addr..suffix
 end
 q('sni',o.tls_serverName)
 if o.tls_allowInsecure=='1' then q('allowInsecure','1');q('insecure','1') end
 if p=='hysteria2' then
  assert(not o.hysteria2_obfs or o.hysteria2_obfs=='none')
  return uri(o.hysteria2_auth_password)
 end
 local transport=o.transport or 'tcp'
 if transport=='raw' then transport='tcp' end
 if p=='trojan' then assert(transport=='tcp' and o.tls=='1');return uri(o.password) end
 assert(p=='vless' and (transport=='tcp' or transport=='xhttp'))
 q('type',transport);q('encryption',o.encryption or 'none');q('flow',o.flow)
 q('security',o.reality=='1' and 'reality' or o.tls=='1' and 'tls' or 'none')
 q('fp',o.fingerprint)
 if o.reality=='1' then q('pbk',required(o.reality_publicKey));q('sid',o.reality_shortId) end
 if transport=='xhttp' then q('host',o.xhttp_host);q('path',o.xhttp_path);q('mode',o.xhttp_mode) end
 return uri(o.uuid)
end
function M.clash(o,name)
 local p=o.protocol
 local x={name=name,server=o.address,port=tonumber(o.port),type=p,udp=true}
 if p=='shadowsocks' then
  x.type='ss';x.cipher=o.method;x.password=o.password
  return x
 end
 x['skip-cert-verify']=o.tls_allowInsecure=='1'
 if p=='vless' then
  x.uuid=o.uuid;x.tls=o.tls=='1';x.servername=o.tls_serverName
  x['client-fingerprint']=o.fingerprint;x.flow=o.flow
  if o.reality=='1' then
   x['reality-opts']={['public-key']=o.reality_publicKey,['short-id']=o.reality_shortId or ''}
  end
  if o.transport=='xhttp' then
   x.network='xhttp'
   x['xhttp-opts']={host=o.xhttp_host,path=o.xhttp_path,mode=o.xhttp_mode}
  end
 else
  x.sni=o.tls_serverName
  x.password=p=='trojan' and o.password or o.hysteria2_auth_password
 end
 return x
end
function M.render(rows,format)
 if #rows==0 then return end
 local names,lines={},{}
 for i,v in ipairs(rows)do
  names[i]=v.proxy.name
  lines[i]=format=='clash' and v.proxy or v.link
 end
 if format=='clash' then
  local body=require'luci.jsonc'.stringify({proxies=lines,
   ['proxy-groups']={{name='OpenAI',type='select',proxies=names}},
   rules={'DOMAIN-SUFFIX,chatgpt.com,OpenAI','DOMAIN-SUFFIX,openai.com,OpenAI',
    'DOMAIN-SUFFIX,oaistatic.com,OpenAI','DOMAIN-SUFFIX,oaiusercontent.com,OpenAI','MATCH,DIRECT'}})
  -- json-c escapes slashes, which some Clash YAML readers reject.
  -- Only remove that optional JSON escape; preserve literal backslashes.
  return (body:gsub('\\/', '/'))
 end
 return n.bin.b64encode(table.concat(lines,'\n'))
end
-- Only rank the presentation snapshot. Do not reorder the failover inventory.
function M.rank(R,inv,s,cfg)
 for _,v in ipairs(inv.nodes) do
  if not s or s.sampleTargets~=cfg.targets then R.core.rate(v,{})
  elseif v.id==s.node then R.core.rate(v,s.mainSamples or {}) end
 end
 table.sort(inv.nodes,function(a,b)
  if a.score~=b.score then return a.score>b.score end
  local x,y=a.ms or math.huge,b.ms or math.huge
  if x~=y then return x<y end
  return a.id<b.id
 end)
 for i,v in ipairs(inv.nodes) do
  local source=v.provider and v.provider~='' and v.provider or '本地'
  local score=v.n>0 and v.score..'分' or '未评分'
  v.label=table.concat({i,v.name,score,source},' '):gsub('%c',' ')
 end
end
function M.pick(R,opts,inventory,state,policy)
 local s=state or R.state() or {samples={},feeds={}}
 local cfg=policy or R.settings()
 local now=os.time()
 local all=opts.all==true
 if not all then
  if not cfg.enabled or s.error or not s.checked or s.sampleTargets~=cfg.targets or
     not s.updated or now-s.updated>300+cfg.interval then return {},'stale' end
  local hosts={}
  for _,t in ipairs(R.core.targets(cfg.targets))do
   if t.codes[200] then hosts[t.url:match('^https://([^/]+)')]=true end
  end
  if not hosts['chatgpt.com'] or not hosts['openai.com'] then return {},'targets' end
 end
 local inv=inventory or R.inventory(cfg,s)
 if not all and (inv.issue or not inv.active or s.node~=inv.active.id) then return {},'stale' end
 M.rank(R,inv,s,cfg)
 local c=require'uci'.cursor()
 local out={}
 for _,v in ipairs(inv.nodes)do
  local at=s.checked and s.checked[v.id]
  if all or (at and at<=now and now-at<=3600 and v.supported and not v.excluded and not v.paid
    and v.n>=opts.minimum and v.score>=opts.score) then
   local o=c:get_all('passwall',v.id)
   local name=v.label:gsub('^%d+ ',tostring(#out+1)..' ')
   local ok,link=pcall(M.uri,o,name)
   if ok then
    v.selectedName=name
    out[#out+1]={name=name,proxy=M.clash(o,name),region=v.region,score=v.score,ms=v.ms,good=v.good,n=v.n,at=at,link=link}
    if not all and #out>=opts.count then break end
   end
  end
 end
 return out
end
function M.options(R)
 return assert(R.load(path,{score=80,minimum=3,count=10}))
end
function M.manage(R,action,p)
 local lock=assert(R.lock('feed'))
 local cfg=M.options(R)
 if action=='save' then
  if p.all~=nil then assert(type(p.all)=='boolean');cfg.all=p.all end
  for k,v in pairs({score=100,minimum=30,count=50})do
   local x=p[k];assert(type(x)=='number' and x%1==0 and x>=1 and x<=v);cfg[k]=x
  end
 elseif action=='rotate' then
  local f=assert(io.open('/dev/urandom','rb'));local bytes=f:read(32);f:close()
  assert(bytes and #bytes==32);cfg.key=n.bin.hexlify(bytes)
 elseif action=='revoke' then cfg.key=nil
 else assert(action=='view' or action=='show') end
 if action~='view' and action~='show' then R.write(path,cfg) end
 lock:close()
 local rows,issue=M.pick(R,cfg)
 for _,v in ipairs(rows) do v.link=nil;v.proxy=nil end
 return {endpoint=R.load("/etc/passwall-guardian-endpoint.json",{}).url,enabled=cfg.key~=nil,key=(action=='rotate' or action=='show') and cfg.key or nil,
  all=cfg.all==true,count=cfg.count,score=cfg.score,minimum=cfg.minimum,rows=rows,issue=issue}
end
return M
