const assert=require('node:assert/strict');
const fs=require('node:fs');
const vm=require('node:vm');
const source=fs.readFileSync('dashboard/branding-v154.js','utf8');
const last=source.lastIndexOf('})();');
function el(tag='div'){
 const classes=new Set();
 return {tag,children:[],style:{},hidden:false,textContent:'',classList:{add(x){classes.add(x)},remove(...xs){xs.forEach(x=>classes.delete(x))},toggle(x,val){val?classes.add(x):classes.delete(x)},contains(x){return classes.has(x)}},
 append(...nodes){this.children.push(...nodes)},prepend(...nodes){this.children.unshift(...nodes)},replaceChildren(...nodes){this.children=nodes},
 get firstChild(){return this.children[0]},setAttribute(){},querySelector(){return this.label||null},closest(){return this.card||null}};
}
const ids={cpu:el(),cpuSub:el(),ram:el(),ramSub:el(),disk:el(),diskSub:el(),power:el(),powerSub:el()};
for(const id of ['cpu','ram','disk','power']){ids[id].card=el();ids[id].card.label=el();}
const doc={title:'Dashboard',visibilityState:'visible',readyState:'loading',addEventListener(){},getElementById(id){return ids[id]||null},createElement:el,createElementNS(ns,tag){return el(tag)}};
const ctx=vm.createContext({
 document:doc,localStorage:{getItem(){return null},setItem(){}},
 window:{setTimeout(){},clearTimeout(){},setInterval(){},clearInterval(){},addEventListener(){}},
 setTimeout(){},console
});
vm.runInContext(source.slice(0,last)+'\nglobalThis.hwTest={v194Gpu,v194Smart,v177RenderCompute,v177RenderStorage,v176RenderSecurity,v175PowerGraph,setPing(v){lastPing=v}};\n'+source.slice(last),ctx);
const {v194Gpu,v194Smart,v177RenderCompute,v177RenderStorage,v176RenderSecurity,v175PowerGraph,setPing}=ctx.hwTest;
const now=Date.now(),fresh={gpu_checked:new Date(now).toISOString()};
assert.equal(v194Gpu({},null,now),null);
assert.equal(v194Gpu({gpu_temp:0},null,now),null);
assert.equal(v194Gpu({gpu_temp:null,gpu_util_percent:null},fresh,now),null);
const nouveau=v194Gpu({gpu_temp:43,gpu_util_percent:null},{...fresh,gpu:{count:1,model:'GTX GPU',driver:'nouveau',temp:43,fan_rpm:902,fan_percent:50}},now);
assert.equal(nouveau.temp,43);assert.equal(nouveau.util,null);
assert.match(nouveau.details,/902 RPM/);
assert.equal(v194Gpu({gpu_temp:43,gpu_util_percent:0},null,now).util,0);
assert.equal(v194Gpu({}, {...fresh,gpu:{count:1,driver:'vfio-pci'}},now).temp,null);
assert.equal(v194Gpu({}, {...fresh,gpu:{count:1,temp:43}},now+91000),null);
assert.equal(v194Gpu({gpu_util_percent:95}, {...fresh,gpu:{count:2,temp:43}},now).util,null);
const good=v194Smart({smart:{passed:true,remaining:98}});
assert.equal(good.label,'OK');assert.equal(good.remaining,98);assert.equal(good.lifeColor,'#22C55E');
assert.equal(v194Smart({smart:{passed:false,remaining:98}}).color,'#EF4444');
assert.equal(v194Smart({smart:{passed:true,remaining:2}}).lifeColor,'#EF4444');
assert.equal(v194Smart({}).remaining,null);
// Exercise actual render hierarchy: location of the line, temperature and absence without GPU.
const d={cpu_temp:47,cpu_percent:0.4,cpu_freq:2800,ram_percent:21.2,ram_total:50e9,ram_used:10e9,board_temp:27.8,drive_temp:35};
setPing(fresh);v177RenderCompute(d);
assert.equal(ids.cpuSub.children[0].children[0].children.length,3);
assert.equal(ids.cpuSub.children[1].children[0].children.length,2);
v177RenderCompute({...d,cpu_percent:7.77,iowait_percent:44.1,cpu_sample_v197:'live'});
const splitCpu=ids.cpuSub.children[0].children[0];
assert.equal(splitCpu.children[1].textContent,'51,9 %');
assert.equal(splitCpu.children[2].children.length,2);
assert.equal(splitCpu.children[2].children[0].style.width,'7.77%');
assert.equal(splitCpu.children[2].children[1].style.width,'44.1%');
assert.equal(splitCpu.children[3].children[0].textContent,'CPU: 7,8 %');
assert.equal(splitCpu.children[3].children[1].textContent,'I/O: 44,1 %');
assert.match(splitCpu.title,/Live-Messintervall/);

setPing({...fresh,gpu:{count:1,temp:43,driver:'nouveau'}});
v177RenderCompute(d);
const cpu=ids.cpuSub.children[0].children[0],temps=ids.cpuSub.children[1].children;
assert.equal(cpu.children.length,3); // no extra line under the CPU bar
assert.equal(temps.length,5);
assert.equal(temps[0].children.length,2);
assert.equal(temps[1].children[0].textContent,'Board');
assert.equal(temps[2].children[0].textContent,'SSD');
assert.equal(temps[3].children[0].textContent,'GPU');
assert.equal(temps[3].children[1].textContent,'43 °C');
assert.equal(temps[4].children[0].textContent,'n/v');
assert.ok(temps[4].title.startsWith('GPU-Auslastung: n/v'));
assert.equal(temps[4].children[1].hidden,true);
setPing({...fresh,gpu:{count:1,temp:43,util:10.1,driver:'nouveau'}});
v177RenderCompute(d);
const meter=ids.cpuSub.children[1].children[4];
assert.equal(meter.children[0].textContent,'10,1 %');
assert.equal(meter.children[1].hidden,false);
assert.equal(meter.children[1].children[0].style.width,'10.1%');
setPing(fresh);v177RenderCompute(d);
assert.equal(ids.cpuSub.children[1].children.length,3);
setPing({storage_checked:new Date(now).toISOString(),storage:{total:100,used:60,available:30,reserved:10,root_percent:40,pool_percent:90,complete:true,kind:'SSD',smart:{passed:true,remaining:98}}});
v177RenderStorage();
assert.equal(ids.ram.card.classList.contains('v174Critical'),true);
assert.equal(ids.ramSub.children.at(-1).textContent,'Kapazitätswarnung: VM / LXC Speicher');
assert.equal(ids.ramSub.children.at(-2).children[1].textContent,'98,0 %');
assert.doesNotMatch(source,/cpuMetric\.append\(line\)/);
assert.match(source,/temps\.append\(g,meter\)/);
// The old view marked the reused disk ID critical from the base root percentage.
const jail={ok:true,actions_known:true,nftables:true,banned:0,failed:16,pushover:true};
const protection=(a,b=jail)=>({checked:new Date().toISOString(),security:{active:a,jails:{sshd:jail,'proxmox-nginx':b}}});
const securityCard=ids.disk.card;
securityCard.classList.add('view-critical');
setPing(protection(true));v176RenderSecurity();
assert.equal(securityCard.classList.contains('view-critical'),false);
assert.equal(securityCard.classList.contains('v194ProtectionOk'),true);
assert.equal(securityCard.classList.contains('v174Critical'),false);
setPing(protection(true,{...jail,banned:1}));v176RenderSecurity();
assert.equal(securityCard.classList.contains('v174Warning'),true);
assert.equal(securityCard.classList.contains('v194ProtectionOk'),false);
setPing(protection(true,{...jail,nftables:false}));v176RenderSecurity();
assert.equal(securityCard.classList.contains('v174Critical'),true);
setPing(protection(false));v176RenderSecurity();
assert.equal(securityCard.classList.contains('v174Critical'),true);
setPing(null);v176RenderSecurity();
assert.equal(securityCard.classList.contains('v174Critical'),false);
assert.equal(securityCard.classList.contains('v194ProtectionOk'),false);
// Separate power readout uses exactly the same aggregate as the title.
setPing({...fresh,gpu:{driver:'nvidia',count:2,power_w:35.04,model:'NVIDIA Corporation GP104 [GeForce GTX 1070] (rev a1)',intel_cpu_graphics:'Intel Corporation CometLake-S GT2 [UHD Graphics 630] (rev 05)'}});
v175PowerGraph({cpu_power_w:18,dram_power_w:2,gpu_power_w:31});
assert.equal(ids.power.textContent,'55,04 W');
assert.equal(ids.power.card.label.children.at(-1).textContent,'Gemessene Leistung');
assert.match(ids.power.card.title,/Teilmessung/);
assert.equal(ids.powerSub.children.length,3);
assert.equal(ids.powerSub.children[0].children[0].textContent,'CPU inkl. Intel UHD 630');
assert.equal(ids.powerSub.children[0].children[1].textContent,'18,00 W');
assert.equal(ids.powerSub.children[1].children[0].textContent,'Arbeitsspeicher');
assert.equal(ids.powerSub.children[1].children[1].textContent,'2,00 W');
assert.equal(ids.powerSub.children[2].children[0].textContent,'NVIDIA GeForce GTX 1070');
assert.equal(ids.powerSub.children[2].children[1].textContent,'35,04 W');
v175PowerGraph({system_power_w:70,cpu_power_w:18,dram_power_w:2});
assert.equal(ids.power.textContent,'70,00 W');
assert.equal(ids.power.card.label.children.at(-1).textContent,'Gesamtleistung');
setPing(null);
v175PowerGraph({cpu_power_w:18,dram_power_w:2,gpu_power_w:35.04});
assert.equal(ids.power.textContent,'20,00 W');
assert.equal(ids.powerSub.children.length,2);
assert.equal(ids.powerSub.children[0].children[0].textContent,'CPU gesamt');
const css=fs.readFileSync('dashboard/branding-v154.css','utf8');
assert.match(css,/v194GpuUsage\{grid-column:2 \/ 4;grid-row:2/);
assert.match(source,/Kapazitätswarnung:/);
console.log('GPU conditional rows, zero vs missing, passthrough, SMART and storage warning: OK');
