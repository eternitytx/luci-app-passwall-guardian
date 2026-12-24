local M=dofile('root/usr/share/passwall-guardian/selection.lua')
local rows={}
for _,p in ipairs({'shadowsocks','trojan','vless','hysteria2'}) do
 local o={protocol=p,address='example.org',port='443',password='a &+@b',method='aes-128-gcm',tls='1',
  hysteria2_auth_password='a &+@b',uuid='test',transport=p=='vless' and 'xhttp' or 'tcp',
  reality='1',reality_publicKey='pub',xhttp_path='/path?x=2',xhttp_mode='stream-one'}
 local link=M.uri(o,p)
 local x=M.clash(o,p)
 assert(x.server=='example.org' and x.port==443)
 if p=='vless' then assert(link:find('path=%%2Fpath%%3Fx%%3D2') and x['xhttp-opts'].mode=='stream-one')
 elseif p~='shadowsocks' then assert(link:find('a%%20%%26%%2B%%40b@')) end
 rows[#rows+1]={link=link,proxy=x}
end
rows[1].region='TW';rows[2].region='HK';rows[3].region='SG';rows[4].region='JP'
local clash=M.render(rows,'clash')
assert(not clash:find('\\/',1,true))
local parsed=require'luci.jsonc'.parse(clash)
assert(#parsed.proxies==4 and parsed.proxies[3]['xhttp-opts'].path=='/path?x=2')
local special='US / "test" \\ / 示例'
local secret='a\\/b+c=='
local sample={{region='US',proxy={name=special,password=secret}}}
local decoded=require'luci.jsonc'.parse(M.render(sample,'clash'))
assert(decoded.proxies[1].password==secret and decoded.proxies[1].name==special)
assert(decoded['proxy-groups'][1].proxies[1]==special)
assert(require'nixio'.bin.b64decode(M.render(rows,'rocket')):find('ss://'))
assert(not M.render({},'rocket'))
print('Both formats passed')
local C=dofile('root/usr/share/passwall-guardian/core.lua')
local now=os.time()
local s={node='active',checked={active=now},mainSamples={220,220,220},updated=now,sampleTargets=C.defaults.targets}
local inv={active={id='active'},nodes={}}
for _,id in ipairs({'active','expired','excluded','metered','low','few','failed','ok'})do
 s.checked[id]=now
 inv.nodes[#inv.nodes+1]={id=id,name=id,supported=true,excluded=id=='excluded',paid=id=='metered',ms=100,
  score=id=='low' and 79 or 90,n=id=='few' and 2 or 10,good=8}
end
s.checked.failed=nil;s.checked.expired=now-3601
local R={core=C,state=function()return s end,inventory=function()return inv end,
 settings=function()return {enabled=true,targets=C.defaults.targets,interval=10} end}
package.loaded.uci={cursor=function()return {get_all=function()
 return {address='example.org',port=443,tls='1',protocol='trojan',password='test'}
end} end}
local cfg={minimum=3,score=80,count=10}
local out=M.pick(R,cfg)
assert(#out==2 and out[1].name=='1 ok 90分 本地' and out[2].name:match('^2 active '))
cfg.count=1;assert(#M.pick(R,cfg)==1)
s.sampleTargets='other';assert(#M.pick(R,cfg)==0)
print('Selection boundaries passed')
cfg.all=true
local all=M.pick(R,cfg)
assert(#all==8)
for i,v in ipairs(all) do
 assert(v.name:match('^'..i..' .+ 未评分 本地$') and v.proxy.name==v.name)
end
s.sampleTargets=C.defaults.targets
for i,v in ipairs(inv.nodes) do C.rate(v,{100,120,100});v.name='同名';v.provider='Test' end
local sorted=M.pick(R,cfg)
assert(#sorted==8 and sorted[1].name:match('^1 同名 %d+分 Test$'))
assert(sorted[8].score<=sorted[1].score)
print('Full inventory, ties and unscored labels passed')
assert(parsed.mode=='rule')
local groups=parsed['proxy-groups']
assert(#groups==2 and groups[1].name=='OpenAI 专用' and groups[1].type=='fallback')
assert(groups[2].name=='普通加速' and groups[2].type=='url-test')
assert(#groups[1].proxies==2 and groups[1].proxies[1]==rows[1].proxy.name and groups[1].proxies[2]==rows[4].proxy.name)
local links=require'nixio'.bin.b64decode(M.render(rows,'rocket'))
local idx=0
for link in links:gmatch('[^\n]+') do
 idx=idx+1
 assert((link:sub(-5)=='%20AI')==(idx==1 or idx==4))
end
assert(idx==4)
local limited=require'luci.jsonc'.parse(M.render({rows[2],rows[3]},'clash'))
assert(limited['proxy-groups'][1].proxies[1]=='REJECT')
local live=M.profile('https://example.org/config')
assert(live:find('update-url = https://example.org/config',1,true))
assert(live:find('policy-regex-filter=· AI$',1,true))
assert(groups[1].interval==60 and #groups[2].proxies==#rows)
for i,row in ipairs(rows) do assert(groups[2].proxies[i]==row.proxy.name) end
local function route(host)
 for _,rule in ipairs(parsed.rules) do
  local name,target=rule:match('^DOMAIN%-SUFFIX,([^,]+),(.+)$')
  if name and (name==host or host:sub(-#name-1)=='.'..name) then return target end
 end
end
assert(route('api.openai.com')=='OpenAI 专用' and route('chatgpt.com')=='OpenAI 专用')
assert(route('www.googleapis.cn')=='普通加速' and route('www.example.cn')=='DIRECT')
assert(route('store.steampowered.com')=='普通加速' and route('store.fastly.steamstatic.com')=='DIRECT')
assert(route('www.youtube.com')=='普通加速' and route('github.com')=='普通加速')
assert(parsed.rules[#parsed.rules-1]=='GEOIP,CN,DIRECT' and parsed.rules[#parsed.rules]=='MATCH,普通加速')
for host in ('img10.360buyimg.com www.jdpay.com i.alipayobjects.com img.alicdn.com i0.hdslb.com www.baidu.com static.zhimg.com www.douyincdn.com sns.xhscdn.com res.wx.qq.com www.deepseek.com router.lan'):gmatch('%S+') do
 assert(route(host)=='DIRECT',host)
end
assert(not route('notjd.com') and not route('jd.com.example.org'))
print('Clash split routing passed')
local original=io.open
io.open=function(path,mode)
 if path~='/etc/passwall-guardian-direct.list' then return original(path,mode) end
 local lines={'Host.Example','host.example','invalid.example/path?key=value','bad..example','-bad.example','bad.example,PROXY','https://bad.example','com'}
 local i=0
 return {lines=function()return function()i=i+1;return lines[i] end end,close=function() end}
end
local profile=M.profile()
local data=require'luci.jsonc'.parse(M.render(rows,'clash'))
io.open=original
assert(data.rules[1]=='DOMAIN-SUFFIX,host.example,DIRECT' and data.rules[2]=='DOMAIN-SUFFIX,localhost,DIRECT')
assert(not profile:find('bad.example',1,true) and not profile:find('key=',1,true))
data.rules[#data.rules]='FINAL,普通加速'
assert(profile:match('%[Rule%]\n(.*)')==table.concat(data.rules,'\n')..'\n')
print('Private rule filtering and profile parity passed')
local policy={Account={'login.example'},AI={'assistant.example'},Fast={'search.example'},
 Apple={'shop.example'},Direct={'assets.example'},telegram={'192.0.2.0/24'}}
rows[4].active=true
local grouped=require'luci.jsonc'.parse(M.render(rows,'clash',policy))
assert(#grouped['proxy-groups']==4)
assert(grouped['proxy-groups'][3].proxies[1]==rows[4].proxy.name)
local marks=require'nixio'.bin.b64decode(M.render(rows,'rocket',policy))
assert(marks:find('%%E7%%A8%%B3%%E5%%AE%%9A%%20%%C2%%B7%%20AI'))
assert(M.render({rows[2],rows[3]},'clash',policy)==nil)
for mode,dest in pairs({auto='Apple 服务',direct='DIRECT',proxy='普通加速'}) do
 local text=M.profile(nil,policy,mode)
 local idx=assert(text:find('DOMAIN-SUFFIX,shop.example,'..dest,1,true))
 assert((idx>text:find('GEOIP,CN,DIRECT',1,true))==(mode=='auto'))
 assert(text:find('DOMAIN-SUFFIX,login.example,账号稳定',1,true))
 assert(text:find('DOMAIN-SUFFIX,assistant.example,OpenAI 专用',1,true))
 assert(text:find('DOMAIN-SUFFIX,assets.example,DIRECT',1,true))
end
print('Account pin, regional exclusions and three store modes passed')
