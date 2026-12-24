(() => {
'use strict';
const root=document.getElementById('pwg'), $=id=>document.getElementById('pg-'+id);
let zh=(localStorage.getItem('pwg-lang')||navigator.language).startsWith('zh');
const t=(cn,en)=>zh?cn:en;
const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const fmt=x=>x?new Date(x*1000).toLocaleString(zh?'zh-CN':'en-GB',{hour12:false}):'—';
const messages={
 regions:['地区顺序请使用不重复的两位大写代码','Use unique two-letter region codes'],allowedRegions:['参与地区请使用不重复的两位大写代码','Use unique two-letter region codes'],
 first:['首次连接失败，已重试','First attempt failed, retried'],unclear:['首次响应待确认','Inconclusive first attempt'],
 manualSwitch:['手动切换成功','Manual switch verified'],returned:['普通节点连续两次通过，已退出应急','Verified return to regular node'],
 rejected:['目标验证未通过，未切换','Candidate not verified'],emergency:['普通备选全部失败，开始验证应急节点','Checking metered fallback'],
 monitor:['仅监控，未切换','Monitor only'],cooling:['保护期内，未切换','Cooldown active'],
 parsed:['已解析','Parsed'],unchanged:['无变化','Unchanged'],feedFailed:['订阅刷新失败','Refresh failed'],
 api:['API 周期填 0 或 15–3600 秒','API interval 0 or 15–3600'],retry:['复查超时填 0 或 2–20 秒','Retry timeout 0 or 2–20'],
 disabled:['PassWall 未开启','PassWall is off'],unsupported:['请使用支持统一主节点的 PassWall 和普通节点','Use a supported unified PassWall node'],
 conflict:['检测到其他切换服务，请勿同时运行','Another failover service detected'],port:['请检查本地 SOCKS 端口','Check local SOCKS port'],
 empty:['请保留普通备选','Keep a regular standby'],failed:['连续检测失败','Failure confirmed'],switched:['已验证并切换','Switched and verified'],
 recovered:['重试成功，未切换','Recovered on retry'],unknown:['响应不确定，未切换','Inconclusive response'],retained:['原线路已无连续失败','Failure no longer reproduced'],
 noBackup:['未找到可用备选','No verified standby'],rollback:['复查失败，已还原配置并重启','Restored previous configuration and restarted'],
 manual:['存在未完成的切换，请人工检查','Unfinished switch, manual review required'],busy:['服务忙，请重试','Busy, retry later'],
 changed:['配置有变化，已停止切换','Configuration changed'],revision:['设置已更新，请重新载入','Settings changed, reload'],
 targets:['请检查 HTTPS 地址和状态码','Check HTTPS targets and codes'],internal:['服务异常，请检查运行环境','Service error, check runtime'],
 ok:['正常','OK'],fail:['失败','Failed']
};
const msg=k=>messages[k]?t(...messages[k]):t('参数无效 ','Invalid setting ')+esc(k);
let managePool=false,tab=0,data,draft,dirty=false,busy=false,query='';
const card=(title,value,detail='')=>'<div class="pg-card"><small>'+esc(title)+'</small><strong>'+esc(value)+'</strong><small>'+esc(detail)+'</small></div>';
const row=(a,b,c='')=>'<div class="pg-row"><b>'+esc(a)+'</b><span>'+esc(b)+'</span><small>'+esc(c)+'</small></div>';
const note=s=>'<p class="pg-note">'+esc(s)+'</p>';
const routes=['overview','nodes','relay','policy','history','insights'];
const pages=()=>[t('运行概览','Overview'),t('节点池','Nodes'),t('中转订阅','Relay'),t('策略设置','Policy'),t('切换记录','History'),t('保障分析','Insights')];
tab=Math.max(0,routes.indexOf(location.hash.slice(1)));
const openSection=(id,label,html)=>'<section class="pg-fold" id="pg-'+id+'" aria-labelledby="pg-heading-'+id+'">'+
 '<div class="pg-section-title" role="heading" aria-level="2" id="pg-heading-'+id+'">'+esc(label)+'</div>'+
 '<div id="pg-panel-'+id+'">'+html+'</div></section>';
const fold=(id,label,html)=>'<section class="pg-fold" id="pg-'+id+'">'+
 '<button type="button" class="pg-toggle" aria-expanded="false" aria-controls="pg-panel-'+id+'">'+esc(label)+
 '<span aria-hidden="true"></span></button><div id="pg-panel-'+id+'" hidden>'+html+'</div></section>';
function expand(button,open){
 button.setAttribute('aria-expanded',String(open));
 document.getElementById(button.getAttribute('aria-controls')).hidden=!open;
}
let feedDirty=false;
// Eternity adds a live chart asynchronously. Keep it mounted outside the polled content.
function attachHistory(){
 const area=root.previousElementSibling;
 if(!area?.matches('.em-area')||!area.querySelector('.em-score'))return false;
 area.hidden=tab!==1;
 area.id='pg-score-history';
 $('main').before(area);
 return true;
}
if(!attachHistory()){
 const observer=new MutationObserver(()=>{if(attachHistory())observer.disconnect()});
 observer.observe(root.parentElement,{childList:true});
 setTimeout(()=>observer.disconnect(),22000);
}
window.addEventListener('hashchange',()=>{
 const index=routes.indexOf(location.hash.slice(1));
 if(index>=0&&index!==tab)$('tabs').querySelector('[data-guardian-tab="'+index+'"]')?.click();
});
let page=1,area='',source='',kind='';
function filters(){
 const select=(key,label,items,selected)=>'<select aria-label="'+esc(label)+'" data-filterby="'+key+'"><option value="">'+esc(label)+'</option>'+items.map(([k,v])=>'<option value="'+esc(k)+'" '+(selected===k?'selected':'')+'>'+esc(v)+'</option>').join('')+'</select>';
 const unique=k=>[...new Set(data.nodes.map(x=>x[k]).filter(Boolean))].sort().map(v=>[v,v]);
 return '<div class="pg-grid">'+select('area',t('全部地区','All regions'),unique('region'),area)+select('source',t('全部订阅','All providers'),unique('provider'),source)+select('kind',t('全部状态','All states'),[['active',t('当前使用','Current')],['paid',t('应急','Metered')],['off',t('已排除','Excluded')],['ok',t('通过','Passed')],['fail',t('失败','Failed')],['wait',t('待复测','Pending')]],kind)+'</div>';
}
const category=n=>n.id===data.active?'active':n.excluded||!n.supported?'off':n.paid?'paid':!known(n)?'wait':pass(n)?'ok':'fail';
function orderUI(){
 const custom=draft.regions.trim();
 const codes=[...new Set([...custom.split(/[,\s]+/),...data.nodes.map(x=>x.region)].filter(k=>/^[A-Z]{2}$/.test(k)))];
 return '<div class="pg-top"><b>'+t('跨地区顺序','Region order')+'</b><button data-order="auto">'+t('自动择优','Automatic')+'</button></div><div class="pg-grid">'+codes.map((k,i)=>'<div class="pg-top"><b>'+(custom?i+1+' · ':'')+k+'</b><div>'+[-1,1].map(d=>'<button data-offset="'+d+'" data-code="'+k+'" '+(i+d<0||i+d>=codes.length?'disabled':'')+'>'+(d<0?'↑':'↓')+'</button>').join('')+'</div></div>').join('')+'</div>';
}
const percent=(n,total)=>total?(100*n/total).toFixed(1)+'%':'—';
const priority=()=>({region:t('同地区优先','Region first'),score:t('高评分优先','Score first'),health:t('不参考评分','Ignore score')})[data.policy.priority];
const nodeName=id=>data.nodes.find(v=>v.id===id)?.name||id||'';
const btn=(a,label,id='')=>'<button type="button" data-action="'+a+'" data-node="'+esc(id)+'">'+esc(label)+'</button>';
const eligible=n=>n.supported&&!n.excluded&&!n.paid&&n.id!==data.active;
const known=n=>n.probe&&data.now-n.probe.at<3600&&n.probe.ms!=null;
const pass=n=>known(n)&&n.probe.ms>=0;
const ratio=(label,n,total,sub)=>'<div class="pg-card"><small>'+esc(label)+'</small><strong>'+percent(n,total)+'</strong><div class="pg-meter"><div style="width:'+(total?100*n/total:0)+'%"></div></div><small>'+n+' / '+total+' · '+esc(sub)+'</small></div>';
const paths={
 shield:'M12 2 21 6V12Q20 19 12 22Q4 19 3 12V6Z M7 12H10L12 8L14 15L16 12H18',
 pulse:'M2 12H7L10 4L14 20L17 12H22',
 globe:'M22 12a10 10 0 1 1-20 0a10 10 0 1 1 20 0 M2 12H22 M12 2C6 7 6 17 12 22C18 17 18 7 12 2',
 relay:'M4 4a16 16 0 0 1 16 16 M4 10a10 10 0 0 1 10 10 M7 18a2 2 0 1 1-4 0a2 2 0 1 1 4 0',
 policy:'M3 7H7M11 7H21M3 17H13M17 17H21 M11 7a2 2 0 1 1-4 0a2 2 0 1 1 4 0 M17 17a2 2 0 1 1-4 0a2 2 0 1 1 4 0',
 history:'M3 5V10H8M3 10A9 9 0 1 1 4 17M12 7V12L15 14',
 arrow:'M6 12H18M13 7L18 12L13 17'
};
const icon=k=>'<svg class="pg-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="'+paths[k]+'"/></svg>';
root.querySelector('.pg-top strong').insertAdjacentHTML('afterbegin',icon('shield'));
const clock=x=>x?new Date(x*1000).toLocaleTimeString('en-GB',{hour12:false}):'—';
const jump=(i,text)=>'<button type="button" class="pg-link" data-jump="'+i+'">'+text+icon('arrow')+'</button>';
function regions(){
 const list=data.nodes.filter(eligible),p=data.status.progress;
 const names=zh?{TW:'台湾',US:'美国',SG:'新加坡',JP:'日本'}:{};
 const current=data.nodes.find(x=>x.id===data.active)?.region;
 return '<section class="pg-block"><div class="pg-top"><b>'+t('备用节点','Standby')+' <small>'+list.filter(pass).length+' / '+list.length+t(' 可用',' available')+'</small></b>'+
 (p?.left?t('正在重测，剩余 ','Remaining ')+p.left:btn('retest',t('重新检测','Retest')))+'</div><div class="pg-regions">'+
 [...new Set(list.map(n=>n.region))].sort((a,b)=>Number(b===current)-Number(a===current)||String(a).localeCompare(String(b))).map(k=>{
 const pool=list.filter(n=>n.region===k),ok=pool.filter(pass).length,pending=pool.length-pool.filter(known).length;
 return '<div><div class="pg-top"><b>'+esc(names[k]||k||'—')+(k===current?' <small>'+t('当前','Current')+'</small>':'')+'</b><span>'+ok+' / '+pool.length+'</span></div><div class="pg-meter"><div style="width:'+100*ok/pool.length+'%"></div></div><small>'+percent(ok,pool.length)+t(' 可用',' available')+(pending?' · '+pending+t(' 待测',' pending'):'')+'</small></div>';
 }).join('')+'</div></section>';
}
function today(){
 const d=data.status.day;
 if(!d)return '';
 return '<div class="pg-kpis">'+card(t('首次检测耗时','Initial check'),d.ms==null?'—':d.ms+' ms',t('本轮最慢请求','Slowest request'))+
 card(t('今日首次通过率','First pass today'),percent(d.good,d.total),d.good+' / '+d.total)+
 card(t('重试恢复','Recovered'),d.recovered,t('无需切换','No switch needed'))+
 card(t('今日切换','Switches today'),d.switches,t('自动 ','Auto ')+d.automatic+t(' · 手动 ',' · Manual ')+(d.switches-d.automatic))+'</div>';
}
function targets(){
 const s=data.status,targets=Object.entries(s.day?.targets||{});
 return '<section class="pg-block pg-targets"><div class="pg-top"><b>'+t('站点响应','Reachability')+'</b><small>'+t('最近检测','Latest')+'</small></div>'+
 (targets.map(([url,x])=>{
 const host=url.split('/')[2]||url,valid=x.id===data.active&&data.policy.enabled&&data.now-x.at<=Math.max(180,3*data.policy.interval,2*data.policy.api);
 const name=({'chatgpt.com':'ChatGPT','openai.com':'OpenAI','api.openai.com':'OpenAI API'})[host]||host;
 return '<div class="pg-target"><div><b>'+esc(name)+'</b><small>'+esc(valid?clock(x.at)+' · HTTP '+x.code:host)+'</small></div><span class="pg-signal '+(valid?(x.state==='ok'?'up':'warn'):'')+'">'+(valid?msg(x.state):'—')+'</span></div>';
 }).join('')||note(t('等待首次检测','Waiting for checks')))+jump(2,t('中转订阅','Subscription relay')+' · '+data.nodes.filter(n=>n.selectedName).length)+'</section>';
}
function analysis(){
 const d=data.status.day,c=data.policy;
 if(!d)return note('—');
 const points=Array.from({length:60},(_,i)=>{const m=Math.floor(data.now/60)-59+i,b=d.minutes[m];return {m,b,ms:b?Math.round(b.ms/b.n):0}});
 const max=Math.max(...points.map(p=>p.ms));
 const retry=c.retry||c.timeout;
 const seconds=c.timeout+(c.retries-1)*(retry+c.pause)+(c.retries>2?c.timeout-retry:0);
 return '<div class="pg-top"><b>'+t('最近 60 分钟 · 每分钟首测平均耗时','60 minutes · minute averages')+'</b><small>'+t('峰值 ','Peak ')+max+' ms</small></div>'+
 '<div class="pg-chart">'+points.map(({m,b,ms})=>'<i title="'+esc(fmt(m*60)+' · '+(b?ms+' ms · '+b.good+'/'+b.n:'—'))+'" class="'+(b?b.good===b.n?'good':'bad':'')+'" style="height:'+Math.max(4,100*ms/(max||1))+'%"></i>').join('')+'</div>'+
 note(t('绿为全部通过，橙为出现波动，灰为无采样。连续 ','Green passed, orange unstable, grey missing. ')+c.retries+t(' 次同一目标失败才确认故障。全部超时约 ',' consecutive failures on one target. Timeout budget ~')+seconds+t(' 秒，另需验证备选。',' s plus candidate checks.'))+
 '<div class="pg-grid">'+card(t('首测失败','First failures'),d.failed,t('另有待确认 ','Inconclusive ')+d.unknown)+card(t('重试恢复','Recovered'),d.recovered)+card(t('确认故障','Confirmed'),d.confirmed)+card(t('故障切换成功','Failovers'),d.failovers)+'</div>'+
 '<b>'+t('各目标今日首次检测通过率','Daily first attempts by target')+'</b><div class="pg-grid">'+Object.entries(d.targets).map(([k,v])=>ratio(k,v.good,v.n,t('待确认 ','Inconclusive ')+v.unknown)).join('')+'</div>'+
 '<b>'+t('最近 16 次首测失败 · 复查过程','Last 16 first failures · retry details')+'</b>'+
 (d.history.map(h=>row(fmt(h.at)+' · '+nodeName(h.id),h.steps.map((x,i)=>(i+1)+'. '+([x.failed.length?x.failed.join(', ')+t(' 失败',' failed'):'',x.unknown.length?x.unknown.join(', ')+t(' 待确认',' inconclusive'):''].filter(Boolean).join(' / ')||'✓')+' '+x.ms+' ms').join(' → '),msg(h.reason)+(h.to?' · '+h.to:''))).join('')||note(t('今天尚无首测失败','No first failures today')));
}
function performance(){
 return note(t('今日普通备选的有效抽测，按通过率排序。各订阅样本数不同，待确认结果单列。','Regular standby checks today. Sample counts vary. Inconclusive results shown separately.'))+
 (Object.entries(data.status.day?.providers||{}).sort((a,b)=>b[1].good/(b[1].n||1)-a[1].good/(a[1].n||1)).map(([k,v])=>ratio(k,v.good,v.n,t('待确认 ','Inconclusive ')+v.unknown)).join('')||note(t('等待抽测','Waiting for samples')));
}
function logbook(){
 return note(t('最近 80 条事件。首测失败后会重试，只有明确标注切换成功才计入切换次数。','Last 80 events. Only verified changes count as switches.'))+
 (data.status.events.map(e=>'<div class="pg-event '+(['switched','manualSwitch','recovered','returned'].includes(e.key)?'up':['failed','rollback','noBackup'].includes(e.key)?'warn':'')+'">'+row(fmt(e.at),msg(e.key)+(e.tries?' · '+t('重试 ','Retries ')+e.tries:''),[e.sites?.join(', '),e.from?(e.old||nodeName(e.from))+' → '+(e.new||nodeName(e.id))+' · '+e.elapsed+' s':nodeName(e.id)].filter(Boolean).join(' · '))+'</div>').join('')||note('—'));
}
function trace(key){
 const str=data.status.services.trends?.[key]||'';
 return '<div class="pg-bars pg-trace">'+Array.from(str.padStart(60,'.'),c=>'<i class="'+({'+':'good','-':'down','?':'bad'}[c]||'')+'"></i>').join('')+'</div>';
}
async function action(b){
 if(dirty||busy)return alert(t('请先保存设置或稍后重试','Save edits or retry later'));
 const a=b.dataset.action,n=data.nodes.find(v=>v.id===b.dataset.node);
 if(a==='switch'&&(!n||!confirm(t('先验证，再切换到以下节点。切换会重启 PassWall，短暂中断连接。','Validate and switch. PassWall will restart and interrupt connections.')+'\n'+n.name)))return;
 b.disabled=true;
 try{
  const res=await fetch(root.dataset.url+'/action',{method:'POST',credentials:'same-origin',body:new URLSearchParams({token:root.dataset.token,action:a,active:data.active,rev:data.policy.rev,id:n?.id||'',name:n?.name||'',provider:n?.provider||''})});
  if(!res.ok)throw Error('HTTP '+res.status);
  const r=await res.json();if(r.error)throw Error(msg(r.error));
  if(!dirty)$('message').textContent=t('已提交，后台验证中。结果将在下一轮更新。','Queued for the next monitoring cycle.');
  setTimeout(()=>{if(!dirty){$('message').textContent='';if(tab===0||tab===4)refresh()}},12000);
 }catch(e){alert(e.message)}finally{b.disabled=false}
}

function overview(){
 const s=data.status,v=data.nodes.find(x=>x.id===data.active);
 const recent=s.node===data.active&&s.last?.length&&data.now-s.at<Math.max(180,data.policy.interval*3);
 const trend=s.trend||'',passed=trend.split('+').length-1;
 const active=!data.policy.enabled?t('未启用','Off'):data.issue?t('不可用','Unavailable'):!recent?t('等待采样','Waiting'):(s.last||[]).every(r=>r.state==='ok')?t('在线','Online'):t('需检查','Check');
 const online=recent&&data.policy.enabled&&!data.issue&&s.last?.length&&s.last.every(r=>r.state==='ok');
 const d=s.day;
 const score=v?.n?Math.min(100,Math.max(0,Number(v.score))):null;
 return (s.hold>data.now?note(t('切换保护剩余 ','Cooldown ')+(s.hold-data.now)+' s'):'')+'<div class="pg-overview"><section class="pg-block pg-line"><div class="pg-top"><span class="pg-signal '+(online?'up':data.policy.enabled?'warn':'')+'">'+active+'</span><small>'+t('上次检测 ','Checked ')+clock(s.at)+'</small></div>'+
 '<div class="pg-route"><div><div class="pg-title">'+esc(v?.name||'—')+'</div><span>'+esc([v?.provider,v?.region,priority()].filter(Boolean).join(' · '))+'</span></div>'+
 '<div class="pg-ring" style="--value:'+(score??0)+'%"><div><b>'+(score??'—')+'</b><small>'+t('评分','Score')+'</small></div></div></div>'+
 '<div class="pg-top"><small>'+t('最近 60 轮首次检测','Last 60 first checks')+'</small><small>'+passed+' / '+trend.length+t(' 通过',' passed')+'</small></div>'+
 '<div class="pg-bars">'+Array.from(trend.padStart(60,'.'),x=>'<i title="'+(x==='+'?t('通过','Passed'):x==='-'?t('异常','Failed'):t('未采样','No sample'))+'" class="'+(x==='+'?'good':x==='-'?'bad':'')+'"></i>').join('')+'</div>'+
 today()+'</section>'+targets()+'</div>'+regions()+
 openSection('diagnostics',t('网站与网络诊断','Sites and network'),diagnostics())+
 openSection('checks',t('最近一轮检测详情','Latest checks'),(d?note(t('路由器今日统计从 ','Router day since ')+fmt(d.start)+t(' 开始，重启清零。',' · cleared on reboot.')):'')+note(t('仅验证网络响应，不代表登录或实际对话可用。','Checks measure reachability, not login or chat.'))+
 (s.last||[]).map((x,i)=>row(s.urls?.[i]||'#'+(i+1),msg(x.state),x.ms+' ms · HTTP '+x.code)).join(''));
}
function ranks(){
 const list=data.nodes.filter(n=>(!area||n.region===area)&&(!source||n.provider===source)&&(!kind||category(n)===kind)&&(managePool||n.selectedName)&&(n.name+' '+n.provider+' '+n.region).toLowerCase().includes(query.toLowerCase())).sort((a,b)=>b.score-a.score);
 const pages=Math.max(1,Math.ceil(list.length/12));
 page=Math.min(pages,Math.max(page,1));
 const pager='<div class="pg-top"><span>'+list.length+t(' 条 · ',' nodes · ')+page+' / '+pages+'</span><div><button data-step="-1" '+(page===1?'disabled':'')+'>'+t('上一页','Previous')+'</button> <button data-step="1" '+(page===pages?'disabled':'')+'>'+t('下一页','Next')+'</button></div></div>';
 return (list.length?'':note(t('没有符合条件的节点','No matches')))+pager+note(t('最近 30 次检测 · 通过率占 80%，耗时占 20%。少于 3 次仅供参考。','Last 30 samples. 80% smoothed availability, 20% latency. Below 3 samples is provisional.'))+list.slice((page-1)*12,page*12).map(n=>'<div class="pg-row"><label><input type="checkbox" data-id="'+esc(n.id)+'" '+(draft.disabled[n.id]?'':'checked')+' '+(!n.supported?'disabled':'')+'> '+esc(((managePool?n.label:n.selectedName)||'').match(/^\d+ /)?.[0]||'')+esc(n.name)+'<small>'+esc(n.provider||t('本地','Local'))+'</small></label><span><b class="pg-rating">'+(n.n?esc(n.score):'—')+'</b> '+esc(n.region)+(n.paid?' · '+t('高倍率','Metered'):'')+'</span><small>'+
 (!n.supported?t('不支持','Unsupported'):n.excluded?t('已排除','Excluded'):(n.id===data.active?t('当前 · ','Active · '):'')+(n.n?n.good+'/'+n.n+' · '+(n.ms??'—')+' ms':t('待采样','Pending')))+(n.probe?' · '+esc(fmt(n.probe.at))+' · '+(known(n)?pass(n)?'✓':'×':'—'):'')+
 (eligible(n)&&data.policy.auto&&data.policy.enabled?btn('switch',t('验证并切换','Verify & switch'),n.id):'')+'</small></div>').join('')+pager;
}
function feeds(){
 return note(t('节点数量变化自监控开启后记录。到期前 7 天在此提醒。','Node changes are tracked while enabled. Expiry alerts start 7 days ahead.'))+data.feeds.map(f=>row(f.name+' · '+f.count,(f.remaining||'—')+' · '+(f.expiry||'—')+(f.days<=7?' ⚠ '+t('即将或已经到期','Due or expired'):''),[f.report?msg(f.report.status)+' '+(f.report.count??'')+' '+(f.report.time||''):'',f.delta?'+'+f.delta.plus+' / −'+f.delta.minus+' · '+fmt(f.delta.at):'—'].filter(Boolean).join(' · '))).join('');
}
function diagnostics(){
 const s=data.status.services||{},sites=s.sites||[];
 const now=btn('diagnose',t('立即检测','Check now'));
 if(!s.at||s.node!==data.active)return now+note(t('等待当前节点完成检测','Waiting for current node checks'));
 const failed=sites.filter(x=>x.state==='fail').length;
 const tip=s.localdns===false?t('请检查本机 DNS 与上游解析','Check local DNS and upstream'):s.ip===false&&!s.gateway?t('网关与外网均未响应 Ping，请核对局域网','Check LAN and gateway'):!s.dns?t('检查本地 DNS','Check DNS'):s.direct.state==='fail'?t('检查外网或直连目标','Check uplink or direct target'):failed===4?t('检查代理出口和节点','Check proxy and node'):failed?t('检查异常站点或对应线路','Check affected sites/routes'):sites.some(x=>x.state!=='ok')?t('部分响应待确认','Some responses inconclusive'):t('网站均有响应','Sites responding');
 const stat=(key,label,ok,ms)=>row(label,ok?'✓':'—',ms!=null?ms+' ms':'')+trace(key);
 return now+note(fmt(s.at)+' · '+tip)+stat('gateway',t('网关 Ping','Gateway ping'),s.gateway,s.gatewayMs)+stat('ip','223.5.5.5 · Ping',s.ip,s.ipMs)+
 stat('localdns','DNS · 127.0.0.1 → openai.com',s.localdns)+stat('dns','DNS · example.com',s.dns)+
 stat('direct','HTTPS · example.com',s.direct.state==='ok',s.direct.ms)+stat('baidu','HTTPS · www.baidu.com',s.baidu?.state==='ok',s.baidu?.ms)+
 '<div class="pg-grid">'+sites.map((x,i)=>'<div class="pg-card"><img alt="" class="pg-site" src="'+esc(document.querySelector('script[src*="/guardian.js"]').src.split('guardian.js')[0])+'guardian/'+['openai','claude-color','gemini-color','github'][i]+'.png"><b>'+['ChatGPT','Claude','Gemini','GitHub'][i]+'</b><strong>'+esc(x.state==='unknown'?t('响应受限','Restricted'):msg(x.state))+'</strong><small>HTTP '+x.code+' · '+x.ms+' ms</small>'+trace('site'+(i+1))+'</div>').join('')+'</div>'+
 note(t('最近 60 次，绿色通过，橙色待确认，红色失败。切换后重计。附加诊断不触发切换，单次 Ping 失败不能证明断网。','Last 60 checks per node. Green passed, amber inconclusive, red failed. Diagnostics never switch nodes. ICMP may be blocked.'));
}
function settings(){

 const field=(k,cn,en,type='number')=>{
  const v=draft[k],attr=' data-key="'+k+'"';
  const input=type==='text'?'<textarea rows="3"'+attr+'>'+esc(v)+'</textarea>':type==='select'?'<select'+attr+'><option value="region">'+t('同地区优先','Region first')+'</option><option value="score" '+(v==='score'?'selected':'')+'>'+t('高评分优先','Score first')+'</option><option value="health" '+(v==='health'?'selected':'')+'>'+t('不参考评分','Ignore scores')+'</option></select>':'<input'+attr+' type="'+type+'" '+(type==='checkbox'?(v?'checked':''):'value="'+esc(v)+'"')+'>';
  return '<label>'+t(cn,en)+input+'</label>';
 };
 return '<div class="pg-heading">'+t('自动保障','Protection')+'</div><div class="pg-grid pg-switches">'+field('enabled','启用监控','Monitor','checkbox')+field('auto','允许自动切换并重启 PassWall','Allow switch and PassWall restart','checkbox')+field('isolate','连续 3 次失败后跳过该备用节点','Skip backups after 3 failures','checkbox')+field('emergency','普通节点全部失败才启用高倍率','Metered fallback after all regular nodes fail','checkbox')+'</div>'+
 note(t('启动后会检测下方地址及概览中的诊断站点，轮流抽测普通备选。仅在同一目标连续失败、备选验证通过后切换。重启 PassWall 会中断连接。','Monitoring contacts configured and diagnostic sites and rotates standby tests. Switching requires consecutive failures on the same target and a verified backup. A restart interrupts connections.'))+
 '<div class="pg-heading">'+t('检测与切换','Checks and failover')+'</div><div class="pg-grid pg-options">'+field('priority','选择偏好','Preference','select')+field('interval','轮间等待 5–1800 秒','Cycle wait 5–1800 s')+field('timeout','首测超时 2–20 秒','Initial timeout 2–20 s')+field('retry','复查超时 2–20 秒，0 跟随首测','Retry timeout 2–20 s, 0 inherits')+field('api','OpenAI API 检查间隔 15–3600 秒，0 关闭','OpenAI API interval 15–3600 s, 0 off')+field('retries','连续失败 2–5 次','Failure threshold 2–5')+field('pause','重试间隔 1–10 秒','Retry delay 1–10 s')+field('cooldown','保护期 10–3600 秒','Cooldown 10–3600 s')+field('limit','高倍率门槛 1–100','Metered threshold 1–100')+'</div>'+
 note(t('API 检查只验证主机响应，200 或 404 通过。启用后，备用节点需同时通过 API 检查。复查仅重试失败目标，三次及以上时最后一次沿用首测超时。普通节点每批最多验证 3 个。','API reachability accepts 200 or 404 and applies to standby tests. Only failed targets retry. At 3+ attempts the final timeout follows the initial one. Up to 3 regular candidates per batch.'))+
 note(t('自动隔离仅影响自动切换。复测通过后恢复，整组都失败时仍按原策略重试。','Isolation applies only to automatic switching. A successful check restores eligibility. If all candidates fail, the original group is retried.'))+
 field('targets','检测目标 · 每行一个 HTTPS 地址和成功状态码，例如 https://example.com/ 200,204','HTTPS targets · URL and accepted codes per line, e.g. https://example.com/ 200,204','text')+
 '<div class="pg-heading">'+t('地区与节点','Region and node rules')+'</div>'+orderUI()+'<div class="pg-grid">'+field('regions','地区顺序 · 如 JP,SG,US','Region order · JP,SG,US','text')+field('allowedRegions','参与切换的地区 · 留空不限，如 TW,US,JP,SG','Eligible regions · blank for any, e.g. TW,US,JP,SG','text')+field('aliases','地区别名 · 每行如 JP=东京','Aliases · JP=Tokyo per line','text')+field('exclude','排除关键词 · 每行一个','Exclude keywords · one per line','text')+field('paid','高倍率关键词 · 每行一个','Metered keywords · one per line','text')+'</div>';
}
function feed(){
 return '<div id="pg-feed">'+t('正在加载精选节点…','Loading selection…')+'</div>';
}
async function updateFeed(action='view'){
 const box=$('feed');
 if(!box||box.dataset.pending)return;
 if(feedDirty&&action!=='save'&&!confirm(t('放弃未保存的筛选条件？','Discard filter edits?')))return;
 if(['rotate','revoke'].includes(action)&&box.dataset.enabled==='yes'&&!confirm(t('现有链接将立即失效，继续吗？','Invalidate existing URLs?')))return;
 const options={};
 if(action==='save'){
  options.all=$('all').checked;
  const store=box.querySelector('input[name="pg-store"]:checked');
  if(store)options.apple=store.value;
  if(options.all&&box.dataset.all!=='true'&&box.dataset.enabled==='yes'&&!confirm(t('现有订阅链接将包含全部可导出的节点，包括未测速、被排除和高倍率节点。继续吗？','Include all exportable nodes in existing URLs, including excluded and metered nodes?')))return;
  for(const input of box.querySelectorAll('[data-filter]')){
   if(!input.reportValidity())return;
   options[input.dataset.filter]=Number(input.value);
  }
 }
 box.dataset.pending='1';
 try{
  const r=await fetch(root.dataset.url+'/feed',{method:'POST',credentials:'same-origin',cache:'no-store',
   body:new URLSearchParams({token:root.dataset.token,action,options:JSON.stringify(options)})});
  if(!r.ok)throw Error('HTTP '+r.status);
  const f=await r.json();
  if(f.error)throw Error(msg(f.error));
  const rows=Array.isArray(f.rows)?f.rows:[];
  const btn=(key,text)=>'<button type="button" data-feed="'+key+'">'+text+'</button>';
  const field=(key,label,max)=>'<label>'+label+'<input type="number" data-filter="'+key+'" required min="1" max="'+max+'" value="'+f[key]+'"></label>';
  if(!box.isConnected)return;
  feedDirty=false;
  box.dataset.all=String(f.all);
  box.dataset.enabled=f.enabled?'yes':'no';
  box.innerHTML='<section class="pg-relay">'+
   (!f.endpoint?note(t('尚未配置 HTTPS 订阅入口。','Configure an HTTPS endpoint first.')):
    '<div class="pg-top"><b>'+t('中转订阅','Subscription relay')+' · '+(f.enabled?t('已启用','Enabled'):t('未启用','Disabled'))+'</b><div>'+
     (f.enabled?btn(f.key?'view':'show',f.key?t('隐藏','Hide'):t('查看与复制链接','Show and copy URLs')):btn('rotate',t('生成链接','Create URLs')))+'</div></div>'+
     (f.key?note(t('链接持有人可以获取节点凭据。请勿公开或提交给在线转换工具。','URLs grant access to credentials. Keep private.')):'')+
     '<div id="pg-urls"></div><small>Shadowrocket · Clash / Mihomo · '+esc(f.endpoint)+'</small>'+(f.enabled?fold('keys',t('密钥管理','Key management'),btn('rotate',t('更换密钥','Rotate key'))+' '+btn('revoke',t('停用链接','Revoke'))):''))+
   '</section><div class="pg-top"><b>'+t('节点筛选','Node filters')+'</b><small role="status" id="pg-saved">'+(action==='save'?t('已保存','Saved'):'')+'</small></div>'+
   (f.advanced?'<div class="pg-top"><b>App Store</b><div>'+[['auto',t('智能','Auto')],['direct',t('直连','Direct')],['proxy',t('普通加速','Proxy')]].map(([v,l])=>'<label><input type="radio" name="pg-store" value="'+v+'" '+(v===f.apple?'checked':'')+'> '+l+'</label>').join('　')+'</div></div>'+note(t('保存后更新客户端配置。智能模式按 IP 判断，国内直连，境外由 Apple 服务组选路。账号稳定组优先使用入选的主节点。','Refresh client profiles after saving. Auto uses GeoIP, and account traffic prefers the selected primary.')):'')+
   '<label><span><input type="checkbox" id="pg-all" '+(f.all?'checked':'')+'> '+t('订阅全部节点，按评分排序','Subscribe to all nodes by score')+'</span></label>'+
   '<div id="pg-filters" '+(f.all?'hidden':'')+'><div class="pg-grid">'+field('score',t('最低评分','Minimum score'),100)+field('minimum',t('最少检测次数','Minimum samples'),30)+field('count',t('最多节点数','Node limit'),50)+'</div></div>'+
   btn('save',t('保存筛选条件','Save filters'))+
   note(f.all?t('包含未测速、未通过及高倍率节点。未评分的排在末尾。','Includes untested, failed and metered nodes. Unrated nodes appear last.'):t('按评分从高到低排列。仅保留最近一小时内末次检测通过的普通节点。客户端更新订阅时获取最新名单。','Highest scores first. Only regular nodes passing their latest check within one hour. Refresh the client subscription to update.'))+
   note(t('OpenAI 专用按评分回退，仅使用美国、日本和台湾节点。普通加速按延迟选路，可额外加入最多 5 个香港节点。小火箭请更新节点及远程配置。','OpenAI uses ranked US, JP and TW nodes. General traffic uses latency tests with up to 5 extra HK nodes. Refresh both Shadowrocket nodes and profile.'))+
   (f.issue?note(f.issue==='targets'?t('请同时检测 chatgpt.com 和 openai.com。','Monitor both chatgpt.com and openai.com.'):t('等待下一轮有效检测。','Waiting for fresh checks.')):'')+
   '<div class="pg-top"><b>'+t('订阅名单','Selected nodes')+' · '+rows.length+'</b>'+btn('view',t('刷新名单','Refresh'))+'</div>'+
   (rows.length?rows.map(v=>row(v.name,v.region,(v.extra?t('普通组测速','Speed test'):v.good+'/'+v.n)+' · '+(v.ms==null?'—':v.ms+' ms')+' · '+fmt(v.at))).join(''):
    note(t('暂无符合条件的节点，订阅暂时返回 503，避免清空客户端。','No matches. Returning 503 instead of an empty subscription.')));
  if(f.key&&f.endpoint){
   for(const [type,title] of [['rocket',t('小火箭节点（订阅备注填 Guardian）','Shadowrocket nodes (name it Guardian)')],['profile',t('小火箭配置（在配置页导入）','Shadowrocket profile')],['clash','Clash / Mihomo']]){
    const label=document.createElement('label'),input=document.createElement('input');
    label.textContent=title;input.readOnly=true;input.autocomplete='off';
    input.value=f.endpoint+'?format='+type+'&key='+f.key;
    input.onclick=()=>input.select();label.append(input);
    const copy=document.createElement('button');copy.type='button';copy.textContent=t('复制','Copy');
    copy.onclick=async()=>{
     input.select();
     try{if(navigator.clipboard)await navigator.clipboard.writeText(input.value);
      else if(!document.execCommand('copy'))throw Error();
      copy.textContent=t('已复制','Copied');
     }catch{copy.textContent=t('请手动复制','Copy manually')}
    };
    label.append(copy);$('urls').append(label);
   }
  }
 }catch(e){if(box.isConnected){if($('saved'))$('saved').textContent=e.message;else box.textContent=e.message}}
 finally{delete box.dataset.pending}
}
function insights(){
 const d=data.insights;
 if(!d)return note(t('正在读取保障分析…','Loading insights…'));
 const nodes=Array.isArray(d.nodes)?d.nodes:[], active=nodes.find(n=>n.id===d.active);
 const sites=Object.entries({chatgpt:'ChatGPT',claude:'Claude',gemini:'Gemini',github:'GitHub'}).map(([key,name])=>{
  const v=d.sites?.[key];
  return card(name,v?.n?Math.round(100*v.good/v.n)+'%':'—',v?.n?v.good+' / '+v.n+t(' 次通过',' passed'):t('等待采样','No samples'));
 }).join('');
 const trend=n=>{
  const h=Array.isArray(n.history)?n.history:[];
  if(!h.length)return '—';
  const points=h.map((v,i)=>[2+i*116/Math.max(1,h.length-1),30-28*Math.min(100,Math.max(0,Number(v[1])||0))/100]);
  const [x,y]=points[points.length-1];
  return '<svg viewBox="0 0 120 32" aria-hidden="true"><polyline fill="none" stroke="currentColor" stroke-width="1.8" points="'+points.join(' ')+'"/><circle cx="'+x+'" cy="'+y+'" r="2" fill="currentColor"/></svg>';
 };
 const best=d.best;
 const heading='<div class="pg-top"><b>'+t('当前线路','Active route')+' · '+esc(active?.name||'—')+'</b>'+jump(3,t('自动隔离','Auto isolation')+' · '+(data.policy.isolate?t('已开启','On'):t('已关闭','Off')))+'</div>';
 const ranks=nodes.slice().sort((a,b)=>b.score-a.score).map((n,i)=>{
  const tag=n.id===d.active?t('当前','Active'):n.excluded?t('已排除','Excluded'):n.unstable?t('连续失败','Failed repeatedly'):'';
  return '<div class="pg-rank"><small>'+(i+1)+'</small><div><b>'+esc(n.name)+'</b> '+(tag?'<span class="pg-rating">'+tag+'</span>':'')+'<small>'+esc(n.provider||'—')+' · '+t('连续通过 ','Pass streak ')+esc(n.streak)+'</small></div>'+trend(n)+'<b>'+esc(n.n?n.score:'—')+'</b></div>';
 }).join('');
 const providers=Array.isArray(d.providers)?d.providers:[];
 return heading+
  (Object.keys(d.sites||{}).length?'<div class="pg-grid pg-sites">'+sites+'</div>'+note(t('最近 24 小时内，当前节点各站点的探测通过率。','Site checks for the active node over the last 24 hours.')):'')+
  '<div class="pg-grid">'+card(t('今日最佳','Best today'),best?.name||'—',best?t('平均分 ','Average ')+best.avg+' · '+best.n+t(' 次',' samples'):t('至少需要 3 次评分','Needs 3 scores'))+
  providers.map(v=>card(v.name||'—',v.n?(100*v.rate).toFixed(1)+'%':'—',t('订阅通过率 ','Provider checks ')+v.good+' / '+v.n)).join('')+'</div>'+
  fold('analysis',t('首测与重试详情','First checks and retries'),analysis())+
  '<div class="pg-top"><b>'+t('节点评分','Node scores')+' · '+nodes.length+'</b>'+jump(1,t('管理节点','Manage nodes'))+'</div>'+
  note(t('趋势显示最近 30 条评分。今日最佳取其中今天至少 3 次评分的可用节点，按均分排名。','Trends use the last 30 scores. Today’s best requires three scores today.'))+
  '<div class="pg-ranks">'+ranks+'</div>';
}
function render(){
 root.dataset.page=routes[tab];
 $('lang').textContent=zh?'EN':'中文';
 const s=data.status;
 $('state').textContent=data.policy.enabled?(data.policy.auto?t('自动切换','Automatic'):t('仅监控','Monitor')):t('未启用','Off');
 $('tabs').innerHTML=pages().map((v,i)=>'<button data-guardian-tab="'+i+'" aria-pressed="'+(tab===i)+'" class="'+(tab===i?'chosen':'')+'">'+icon(['pulse','globe','relay','policy','history','pulse'][i])+v+'</button>').join('');
 const issue=data.pending?'manual':data.issue||(s.error?'internal':'');
 const expanded=[...root.querySelectorAll('.pg-toggle[aria-expanded="true"]')].map(b=>b.parentElement.id);
 const focused=document.activeElement?.closest('#pwg .pg-toggle')?.parentElement.id;
 const pool=()=>fold('sources',t('上游订阅与通过率','Providers and pass rates')+' · '+data.feeds.length,feeds()+performance())+
  '<div class="pg-top"><b>'+ (managePool?t('全部节点','All nodes'):t('中转精选','Relay selection'))+' · '+data.nodes.filter(v=>managePool||v.selectedName).length+'</b><button data-pool="1">'+(managePool?t('返回精选','Selection'):t('全部节点','All nodes'))+'</button></div>' +'<input id="pg-search" placeholder="'+t('搜索地区、节点、订阅','Filter nodes')+'" value="'+esc(query)+'">'+filters()+'<div id="pg-list">'+ranks()+'</div>';
 const history=logbook;
 $('main').innerHTML=(issue?note(msg(issue)):'')+[overview,pool,feed,settings,history,insights][tab]();
 for(const id of expanded){
  const button=document.getElementById(id)?.querySelector('.pg-toggle');
  if(button)expand(button,true);
 }
 if(focused)document.getElementById(focused)?.querySelector('.pg-toggle')?.focus({preventScroll:true});
 if($('score-history'))$('score-history').hidden=tab!==1;
 const activeTab=$('tabs').querySelector('.chosen');
 if(activeTab)$('tabs').scrollLeft=activeTab.offsetLeft-$('tabs').offsetLeft-20;
 if(tab===2)updateFeed();
}
function edit(){
 dirty=true;
 $('message').innerHTML='<button data-save="1">'+t('保存更改','Save')+'</button> <button data-reset="1">'+t('撤销','Discard')+'</button> <span id="pg-error"></span>';
}
async function refresh(save=false,force=false){
 if(busy)return;
 busy=true;
 try{
  const opt={cache:'no-store',credentials:'same-origin'};
  if(save){opt.method='POST';opt.body=new URLSearchParams({token:root.dataset.token,policy:JSON.stringify(draft)});}
  const detail=tab===5;
  const res=await fetch(root.dataset.url+(save?'/save':detail?'/status?insights=1':'/status'),opt);
  if(!res.ok)throw Error('HTTP '+res.status);
  const next=await res.json();
  if(next.error)throw Error(msg(next.error));
  if(save){dirty=false;$('message').textContent=t('已保存','Saved');busy=false;return refresh(false,true);}
  if(dirty||feedDirty||(data&&tab===2&&!save&&!force))return;
  if(tab===5&&!detail){busy=false;return refresh();}
  if(tab===5&&!next.insights)throw Error(t('暂时无法读取分析数据','Insights unavailable'));
  data=next;draft=JSON.parse(JSON.stringify(data.policy));
  if(Array.isArray(draft.disabled))draft.disabled={};
  render();
 }catch(e){($('error')||$('message')).textContent=e.message;}
 finally{busy=false;}
}
root.addEventListener('input',e=>{
 const b=e.target,k=b.dataset.key,id=b.dataset.id;
 if(b.id==='pg-all'||b.name==='pg-store'||b.dataset.filter){feedDirty=true;$('saved').textContent=t('尚未保存','Unsaved changes')}
 if(b.id==='pg-all'){$('filters').hidden=b.checked;return;}
 if(b.dataset.filterby){
  if(b.dataset.filterby==='kind')kind=b.value;
  if(b.dataset.filterby==='area')area=b.value;
  if(b.dataset.filterby==='source')source=b.value;
  page=1;$('list').innerHTML=ranks();return;
 }
 if(b.id==='pg-search'){page=1;query=b.value;$('list').innerHTML=ranks();return;}
 if(k)draft[k]=b.type==='checkbox'?b.checked:b.type==='number'?Number(b.value):b.value;
 else if(id){if(b.checked)delete draft.disabled[id];else draft.disabled[id]=true;}else return;
 edit();
});
root.addEventListener('click',e=>{
 const b=e.target.closest('button');if(!b||!data)return;
 if(b.classList.contains('pg-toggle')){expand(b,b.getAttribute('aria-expanded')!=='true');return}
 if(b.dataset.jump){
  $('tabs').querySelector('[data-guardian-tab="'+b.dataset.jump+'"]').click();
  $('tabs').scrollIntoView({block:'nearest'});
  return;
 }
 if(b.dataset.guardianTab===String(tab))return;
 if(b.dataset.guardianTab==='5'&&dirty){alert(t('请先保存或撤销更改','Save or discard edits first'));return;}
 if(b.id==='pg-lang'||b.dataset.guardianTab!=null){
  if($('feed')?.dataset.pending)return;
  if(feedDirty&&!confirm(t('放弃未保存的筛选条件？','Discard filter edits?')))return;
  feedDirty=false;
 }
 if(b.id==='pg-lang'){zh=!zh;localStorage.setItem('pwg-lang',zh?'zh':'en');if(dirty)edit();render();}
 if(b.dataset.guardianTab!=null){tab=Number(b.dataset.guardianTab);managePool=false;query=area=source=kind='';page=1;
  window.history.replaceState(null,'','#'+routes[tab]);
  render();
  if((tab===1||tab===5)&&!dirty)refresh();
 }
 if(b.dataset.pool){managePool=!managePool;query=area=source=kind='';page=1;render();}
 if(b.dataset.step){page+=Number(b.dataset.step);$('list').innerHTML=ranks();$('list').scrollIntoView({block:'nearest'});}
 if(b.dataset.order||b.dataset.code){
  const codes=Array.from(root.querySelectorAll('[data-offset="1"]'),x=>x.dataset.code);
  const i=codes.indexOf(b.dataset.code),j=i+Number(b.dataset.offset);
  if(i>=0&&j>=0&&j<codes.length)[codes[i],codes[j]]=[codes[j],codes[i]];
  draft.regions=b.dataset.order?'':codes.join(',');edit();render();
 }
 if(b.dataset.action)action(b);
 if(b.dataset.feed)updateFeed(b.dataset.feed);
 if(b.dataset.save)refresh(true);
 if(b.dataset.reset){dirty=false;$('message').textContent='';refresh(false,true);}
});
refresh();setInterval(()=>{if(!dirty&&!document.hidden&&tab!==1&&tab!==2&&tab!==3)refresh();},10000);
})();
