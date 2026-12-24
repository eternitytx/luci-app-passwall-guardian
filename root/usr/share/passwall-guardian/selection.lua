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
-- Keep the portable profile independent of private PassWall lists and URLs.
-- Import only explicitly shared DNS suffixes, never raw router rules or URLs.
local function directSuffixes()
 local list,seen={},{}
 local file=io.open('/etc/passwall-guardian-direct.list','r')
 if not file then return list end
 for line in file:lines() do
  local d=line:lower():match('^%s*([a-z0-9.-]+)%s*$')
  if d and #d<=253 and d:match('^[a-z0-9].*%.[a-z]+$') and
     not d:find('..',1,true) and not seen[d] then
   local valid=true
   for label in d:gmatch('[^.]+') do
    if #label>63 or label:match('^%-') or label:match('%-$') then valid=false end
   end
   if valid then list[#list+1]=d;seen[d]=true end
  end
 end
 file:close()
 return list
end
local function clashRules()
 local rules={}
 local function add(kind,items,target)
  for item in items:gmatch('%S+') do
   rules[#rules+1]=kind..','..item..','..target
  end
 end
 add('DOMAIN-SUFFIX',table.concat(directSuffixes(),' '),'DIRECT')
 add('DOMAIN-SUFFIX','localhost local lan home.arpa','DIRECT')
 add('IP-CIDR','0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 224.0.0.0/4','DIRECT,no-resolve')
 add('IP-CIDR6','::1/128 fc00::/7 fe80::/10 ff00::/8','DIRECT,no-resolve')
 add('DOMAIN-SUFFIX','chatgpt.com openai.com oaistatic.com oaiusercontent.com oaistatsig.com openai.org chat.com','OpenAI 专用')
 -- Download and static asset exceptions precede the Steam store rule.
 add('DOMAIN-SUFFIX',[[steamcontent.com dl.steam.clngaa.com dl.steam.ksyna.com
  store.fastly.steamstatic.com shared.fastly.steamstatic.com cdn.fastly.steamstatic.com]],'DIRECT')
 add('DOMAIN-SUFFIX',[[google.com googleapis.cn googleapis.com gstatic.com googleusercontent.com
  youtube.com youtu.be ytimg.com googlevideo.com github.com githubusercontent.com githubassets.com
  steampowered.com steamcommunity.com steamstatic.com]],'普通加速')
 -- Match the site's own assets even when a CDN answers with a non-CN IP.
 add('DOMAIN-SUFFIX',[[cn xn--fiqs8s xn--fiqz9s
  baidu.com bdstatic.com bdimg.com bcebos.com baidubce.com baidupcs.com baidustatic.com hao123.com
  qq.com qqmail.com gtimg.com tencent.com weixin.com wechat.com
  myqcloud.com qcloud.com dnspod.com doh.pub dot.pub tencentcloud.com tencentmeeting.com weiyun.com
  taobao.com tmall.com tmall.hk alibaba.com 1688.com alicdn.com taobaocdn.com
  alipay.com alipayobjects.com alipaydns.com antgroup.com aliyun.com aliyuncs.com aliyundrive.com
  alipan.com alidns.com dingtalk.com dingding.xin ele.me amap.com autonavicdn.com liangxinyao.com tao.co
  jd.com jd.hk jingdong.com 360buy.com 360buyimg.com jdpay.com jdcloud.com jdcloudcdn.com
  pinduoduo.com yangkeduo.com pddpic.com vip.com suning.com meituan.com dianping.com meituan.net
  bilibili.com bilivideo.com bilibili.tv hdslb.com biliapi.net biliapi.com b23.tv
  douyin.com douyincdn.com douyinpic.com douyinvod.com douyinstatic.com douyinliving.com
  bytedance.com byteimg.com bytetos.com ibytedapm.com snssdk.com toutiao.com
  toutiaoimg.com ixigua.com pstatp.com feishucdn.com volcengine.com volces.com doubao.com
  xiaohongshu.com xhslink.com xhscdn.com xiaohongshu.net kuaishou.com gifshow.com kwaicdn.com
  zhihu.com zhimg.com zhihuishu.com weibo.com sina.com sohu.com sogou.com soso.com
  163.com 126.com 126.net 163yun.com netease.com 163mail.com 139.com youdao.com
  iqiyi.com qiyi.com qiyipic.com youku.com ykimg.com mgtv.com hunantv.com douyu.com
  huya.com msstatic.com kugou.com ximalaya.com xmcdn.com
  mi.com xiaomi.com miui.com mi-img.com mipay.com huawei.com hihonor.com hicloud.com
  huaweicloud.com dbankcdn.com oppo.com vivo.com
  ctrip.com qunar.com didichuxing.com didiglobal.com sf-express.com
  eastmoney.com cmbchina.com abchina.com bankcomm.com ccb.com unionpay.com
  10010.com kingsoft.com csdn.net gitee.com
  gitcode.com oschina.net juejin.im yuque.com deepseek.com kimi.com
  360.com 360safe.com 360kuai.com szfw.org]],'DIRECT')
 rules[#rules+1]='GEOIP,CN,DIRECT'
 rules[#rules+1]='MATCH,普通加速'
 return rules
end
local aiURL='https://chatgpt.com/robots.txt'
local fastURL='https://www.gstatic.com/generate_204'
local function eligible(v)
 return v.region=='US' or v.region=='TW' or v.region=='JP'
end
-- Optional site policy stays on the router, separate from the public profile.
local function policyRules(policy,mode,rocket)
 local base=clashRules()
 if not policy then return base end
 local rules,used={},{}
 local function put(l)
  local id=l:match('^([^,]+,[^,]+)')
  if not used[id] then rules[#rules+1]=l;used[id]=true end
 end
 local function domains(list,target)
  for _,h in ipairs(list or {})do
   assert(h:match('^[%w.-]+$'))
   put('DOMAIN-SUFFIX,'..h..','..target)
  end
 end
 domains(directSuffixes(),'DIRECT')
 domains(policy.Account,'账号稳定')
 domains(policy.AI,'OpenAI 专用')
 domains({'iosapps.itunes.apple.com','osxapps.itunes.apple.com','store.fastly.steamstatic.com',
  'shared.fastly.steamstatic.com','cdn.fastly.steamstatic.com'},'DIRECT')
 domains(policy.Fast,'普通加速')
 for _,ip in ipairs(policy.telegram or {})do
  put((ip:find(':') and 'IP-CIDR6,' or 'IP-CIDR,')..ip..',普通加速,no-resolve')
 end
 local late={['apple.com']=true,['apple.com.cn']=true,cn=true}
 for _,h in ipairs(policy.Apple or {}) do late[h]=true end
 local function early(l)
  local host=l:match('^DOMAIN%-SUFFIX,([^,]+),')
  if not late[host] then put(l) end
 end
 for _,h in ipairs(policy.Direct or {}) do early('DOMAIN-SUFFIX,'..h..',DIRECT') end
 for i=1,#base-2 do early(base[i]) end
 if rocket and policy.extra then
  for _,l in ipairs(policy.extra.rules or {}) do early(l) end
 end
 if mode=='direct' or mode=='proxy' then
  domains(policy.Apple,mode=='proxy' and '普通加速' or 'DIRECT')
 end
 domains({'cn'},'DIRECT')
 put('GEOIP,CN,DIRECT')
 domains(policy.Apple,'Apple 服务')
 domains({'apple.com.cn','apple.com'},'DIRECT')
 put('MATCH,普通加速')
 return rules
end
function M.profile(url,policy,mode)
 local rules=policyRules(policy,mode,true)
 rules[#rules]=rules[#rules]:gsub('^MATCH,','FINAL,')
 local header='# Name the node subscription Guardian before activating this profile.\n'
 local extra=policy and policy.extra
 local groups,tail='',''
 if url or extra then
  header=header..'[General]\n'
  if url then
   assert(url:match('^https://[^%s]+$'))
   header=header..'update-url = '..url..'\n'
  end
  if extra then
   header=header..table.concat(extra.general,'\n')..'\n'
   tail='\n[Host]\n'..table.concat(extra.host,'\n')..'\n\n[URL Rewrite]\n'..table.concat(extra.rewrite,'\n')..'\n'
  end
  header=header..'\n'
 end
 if policy then
  groups='账号稳定 = fallback,Guardian,use=true,policy-regex-filter=稳定 · AI$,interval=120,timeout=5000,url='..fastURL..'\n'..
         'Apple 服务 = select,普通加速,DIRECT,select=0\n'
  for i,r in ipairs(rules) do rules[i]=r:gsub('^IP%-CIDR6,','IP-CIDR,') end
 end
 return header..'[Proxy Group]\n'..
  'OpenAI 专用 = fallback,Guardian,use=true,policy-regex-filter=· AI$,interval=60,timeout=5000,url='..aiURL..'\n'..
  '普通加速 = url-test,Guardian,use=true,interval=60,timeout=5000,tolerance=20,url='..fastURL..'\n'..groups..
  '\n[Rule]\n'..table.concat(rules,'\n')..'\n'..tail
end
function M.render(rows,format,policy,mode)
 if #rows==0 then return end
 local names,ai,lines,stable={},{},{},{}
 local first,pin
 for i,v in ipairs(rows)do
  if eligible(v) then
   first=first or i
   if v.active then pin=i end
  end
 end
 pin=pin or first
 if policy and not pin then return end
 for i,v in ipairs(rows)do
  names[i]=v.proxy.name
  local suffix=' · 普通'
  if eligible(v) then
   ai[#ai+1]=v.proxy.name
   suffix=' · AI'
   if policy and i>=pin and #stable<3 then
    stable[#stable+1]=v.proxy.name
    suffix=' · 稳定 · AI'
   end
  end
  if format=='clash' then lines[i]=v.proxy
  else lines[i]=v.link..enc(suffix) end
 end
 if format=='clash' then
  local groups={{name='OpenAI 专用',type='fallback',proxies=#ai>0 and ai or {'REJECT'},
     url=aiURL,interval=60,lazy=false},
    {name='普通加速',type='url-test',proxies=names,tolerance=20,
     url=fastURL,interval=60,lazy=false}}
  if policy then
   groups[3]={name='账号稳定',type='fallback',proxies=stable,url=fastURL,interval=120,lazy=false}
   groups[4]={name='Apple 服务',type='select',proxies={'普通加速','DIRECT'}}
  end
  local body=require'luci.jsonc'.stringify({mode='rule',proxies=lines,
   ['proxy-groups']=groups,rules=policyRules(policy,mode,false)})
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
 local used={}
 for _,v in ipairs(inv.nodes)do
  local at=s.checked and s.checked[v.id]
  if all or (at and at<=now and now-at<=3600 and v.supported and not v.excluded and not v.paid
    and v.n>=opts.minimum and v.score>=opts.score) then
   local o=c:get_all('passwall',v.id)
   local name=v.label:gsub('^%d+ ',tostring(#out+1)..' ')
   local ok,link=pcall(M.uri,o,name)
   if ok then
    used[v.id]=true
    v.selectedName=name
    out[#out+1]={active=inv.active and inv.active.id==v.id,name=name,proxy=M.clash(o,name),region=v.region,score=v.score,ms=v.ms,good=v.good,n=v.n,at=at,link=link}
    if not all and #out>=opts.count then break end
   end
  end
 end
 if opts.hkExtra==true and not all and #out>0 then
  local cache=R.load(R.run..'/relay-speed.json',{})
  if cache and cache.at and now-cache.at>=0 and now-cache.at<1800 then
   local policy={}
   for k,v in pairs(cfg) do policy[k]=v end
   policy.allowedRegions='HK'
   local hk={}
   for _,v in ipairs(inv.nodes) do
    local ms=(cache.results or {})[v.id]
    if v.region=='HK' and not used[v.id] and type(ms)=='number' and ms>=0 then
     local o=c:get_all('passwall',v.id)
     local item=o and R.core.node(o,policy)
     if item and item.region=='HK' and item.supported and not item.excluded and not item.paid then
      hk[#hk+1]={v=v,o=o,ms=ms}
     end
    end
   end
   table.sort(hk,function(a,b) if a.ms==b.ms then return a.v.id<b.v.id end return a.ms<b.ms end)
   local added=0
   for _,x in ipairs(hk)do
    local v=x.v
    local name=table.concat({#out+1,v.name,x.ms..'ms',v.provider or ''},' '):gsub('%c',' ')
    local ok,link=pcall(M.uri,x.o,name)
    if ok then
     v.selectedName=name
     out[#out+1]={name=name,proxy=M.clash(x.o,name),region='HK',ms=x.ms,good=1,n=1,at=cache.at,link=link,extra=true}
     added=added+1
     if added==5 then break end
    end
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
  if p.apple then
   assert(p.apple=='auto' or p.apple=='direct' or p.apple=='proxy')
   cfg.apple=p.apple
  end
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
  advanced=require'nixio.fs'.access('/etc/passwall-guardian-routing.json') and true or false,apple=cfg.apple or 'auto',
  all=cfg.all==true,count=cfg.count,score=cfg.score,minimum=cfg.minimum,rows=rows,issue=issue}
end
return M
