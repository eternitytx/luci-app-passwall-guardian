local base=arg[1] or 'root/usr/share/passwall-guardian/'
local C=dofile(base..'core.lua')
assert(C.waitForBoot(30,"60",false))
assert(C.waitForBoot(70,"60",false))
assert(not C.waitForBoot(70,"60",true))
assert(not C.waitForBoot(105,"60",false))
assert(not C.waitForBoot(301,"9999",false))
assert(not C.waitForBoot(nil,"60",false))
assert(C.validate({}))
assert(not C.validate({interval=-1}))
for _,url in ipairs({"http://example.com","https://example.com/?token=1","https://bad.org;id","https://x.com/a'","https://x.com/ 000","https://x.com/ 200,","https://127.0.0.1"}) do
 assert(not C.targets(url),url)
end
assert(C.targets("https://example.com/ 200,204")[1].codes[204])
assert(C.region('🇨🇦 Toronto','')=='CA')
assert(C.region('Mexico','MX=Mexico')=='MX')
local cfg=C.validate({enabled=true,auto=true,retries=3,limit=5,emergency=true})
cfg.rev=1
local function node(id,name,score)
 local node=assert(C.node({['.name']=id,remarks=name,type='Xray',protocol='vless',address='example.org',port='443'},cfg))
 node.score=score;return node
end
local me=node('a','US East',20)
local local1=node('b','US West',70)
local far=node('c','JP 0.5x',95)
local expensive=node('d','SG 5倍',99)
local inv={nodes={me,local1,far,expensive},active=me,port=1080}
assert(C.order(inv.nodes,me,cfg,false)[1]==local1 and expensive.paid and not far.paid)
cfg.priority="score"
assert(C.order(inv.nodes,me,cfg,false)[1]==far)
far.excluded=true;assert(C.order(inv.nodes,me,cfg,false)[1]==local1);far.excluded=false
local list={}
for i=1,40 do C.sample(list,i)end
assert(#list==30 and list[1]==11)
local function scenario(mode)
 local calls,restarts,tried,probes={},{},{},0
 local pending
 local R={base=base,config='mock',core=C,settings=function()return cfg end,load=function()return pending end,
  write=function(_,p) pending=p end,lock=function()return {close=function()end} end}
 local A={fingerprint=function()return 'hash'end,sleep=function()end,
  batch=function()
   probes=probes+1
   return {{state=mode=='unknown' and 'unknown' or mode=='recover' and probes>1 and 'ok' or 'fail'}}
  end,
  candidate=function(v)
   tried[#tried+1]=v.id
   if mode=='incomplete' then return nil end
   if mode=='paid' and not v.paid then return -1 end
   return 120
  end,
  set=function(a,b)calls[#calls+1]=b;return 'hash' end,
  restart=function()restarts[#restarts+1]=1;return true end,
  verify=function()return mode~='rollback' end,diagnose=function()return {} end}
 local s={samples={removed={100}},events={},trend='',services={}}
 local orig=os.remove
 os.remove=function(path)assert(path=='mock.pending');pending=nil end
 dofile(base..'engine.lua')(R,A)(cfg,s,inv)
 assert(s.samples.removed==nil)
 assert(#s.history[me.id]==1 and s.history[me.id][1][3]==1)
 for id,list in pairs(s.history) do assert(list[1][2]>=0 and list[1][2]<=100) end
 if not cfg.auto then assert(s.services.node==me.id) end
 os.remove=orig
 return table.concat(calls),table.concat(tried)
end
assert(scenario("recover")=="")
assert(scenario("unknown")=="")
assert(scenario("fail")=="c")
assert(scenario("rollback")=="ca")
assert(scenario("paid")=="d")
inv.managed=true
assert(scenario("paid")=="")
far.region='HK'
assert(scenario("fail")=="b")
far.region='JP'
inv.managed=nil
local changed,checked=scenario("incomplete")
assert(changed=="" and checked=="cb")
cfg.auto=false;assert(scenario("fail")=="")
print("Policy, ordering, recovery, metering and rollback tests passed")

-- Personal dashboard and independent API cadence, with no network or UCI.
local D=dofile(base..'analysis.lua')
assert(C.validate({api=60,retry=8,cooldown=10,interval=5,timeout=4,priority='health'}))
assert(not C.validate({api=10}))
assert(not C.validate({retry=1}))
assert(not C.validate({cooldown=9}))
local state={events={},services={},samples={}}
local settings=C.validate({auto=true,enabled=true,api=60,timeout=5,retry=8,cooldown=10})
settings.rev=7
local changedTo,batches,mode=nil,{},'retry'
local R={config='mock',base=base,core=C,settings=function()return settings end,
 lock=function()return {close=function()end}end,load=function()end,write=function()end}
local adapter={fingerprint=function()return 'revision'end,sleep=function()end,diagnose=function()return {at=os.time(),sites={{state='ok'}}}end,
 batch=function(_,targets,limit)
  batches[#batches+1]={n=#targets,limit=limit}
  local a={}
  for i,target in ipairs(targets)do
   local api=target.url:find('api.openai.com',1,true)
   if api then assert(target.codes[404]) end
   local fail=(api and mode=='retry' and #batches==1) or mode=='down'
   a[i]={ms=100*i,code=fail and 0 or 200,state=fail and 'fail' or 'ok'}
  end
  return a
 end,
 wave=function(list,targets)
  assert(#list<=3 and #targets==3)
  local values={}
  for i=1,#list do values[i]=mode=='reject' and -1 or 100 end
  return values
 end,
 set=function(_,to)changedTo=to;return 'revision'end,restart=function()return true end,verify=function()return true end}
local tick=dofile(base..'engine.lua')(R,adapter)
tick(settings,state,inv)
assert(batches[1].n==3 and batches[2].n==1 and batches[2].limit==8)
local d=state.day
assert(d.total==1 and d.failed==1 and d.recovered==1 and d.switches==0 and d.ms==300)
assert(#d.history[1].steps==2 and d.history[1].reason=='recovered')
assert(d.targets['https://api.openai.com/robots.txt'].good==0)
tick(settings,state,inv,{action='retest'})
assert(batches[3].n==2 and state.progress.left==0 and d.good==1)
assert(d.providers['—'].n==3 and d.providers['—'].good==3)
local job={action='switch',active='a',rev=7,hash='revision',at=os.time(),id='d'}
tick(settings,state,inv,job)
assert(not changedTo and state.events[1].key=='rejected')
job.id='b';job.rev=6
tick(settings,state,inv,job)
assert(not changedTo and state.events[1].key=='changed')
job.rev=7;mode='reject'
tick(settings,state,inv,job)
assert(not changedTo and state.events[1].key=='rejected')
mode='pass'
local remove=os.remove
os.remove=function(f)assert(f=='mock.pending')end
tick(settings,state,inv,job)
os.remove=remove
assert(changedTo=='b' and d.switches==1 and d.automatic==0 and state.events[1].from=='a')
mode='down';changedTo=nil
tick(settings,state,inv)
assert(not changedTo and d.confirmed==1 and d.history[1].reason=='cooling')
assert(batches[#batches].limit==5)
state.day.date='past'
assert(D.day(state).total==0 and #state.events>0)
print('Daily metrics, API retry, retest, manual safeguards and cooldown passed')
local filtered=C.validate({allowedRegions='TW,JP,US,SG'})
local function parse(label)
 return C.node({['.name']='x',remarks=label},filtered)
end
assert(parse('荷兰').excluded and not parse('新加坡').excluded)
assert(parse('台湾 x５．０').paid and not parse('美国 0.5x').paid)
assert(parse('日本 剩余流量').excluded)
assert(not C.validate({allowedRegions='US,US'}))

assert(C.validate({}).isolate==false and C.validate({isolate=true}).isolate)
local fn=C.eligible
local a,b={id='a'},{id='b'}
local s={samples={a={-1,-1,-1},b={-1,1,-1}}}
assert(#fn({a,b},s)==1 and fn({a,b},s)[1]==b and #fn({a},s)==1)
s.samples.a[4]=100
assert(#fn({a,b},s)==2)
