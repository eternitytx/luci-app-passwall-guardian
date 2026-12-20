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
 local R={config='mock',core=C,settings=function()return cfg end,load=function()return pending end,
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
local changed,checked=scenario("incomplete")
assert(changed=="" and checked=="cb")
cfg.auto=false;assert(scenario("fail")=="")
print("Policy, ordering, recovery, metering and rollback tests passed")
