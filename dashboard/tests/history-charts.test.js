// V190: Verlauf-Diagramme – Skalierung je Anwendung, ausgeblendete/doppelte
// Sensoren, verständliche Legenden, nicht abgeschnittene Achsenbeschriftung.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const src=fs.readFileSync('dashboard/branding-v154.js','utf8');
const block=src.slice(src.indexOf(' // V190:'),src.indexOf('function localHostPower'));
assert.ok(block.length>1000,'V190-Block gefunden');

let store={};
const readLocal=(k,f)=>k in store?JSON.parse(store[k]):f;
const saveLocal=(k,v)=>{store[k]=JSON.stringify(v)};
const decimalTransferRate=v=>(v/1e6).toLocaleString('de-DE')+' MB/s';
const colors=['#64a7ff','#9b7cff','#37d996','#ffbd4a','#ff7080'];
const timeLabel=t=>String(t);
let hist=[], texts=[], visible={cCpuGpu:true};
const ctx={scale(){},clearRect(){},beginPath(){},moveTo(){},lineTo(){},stroke(){},save(){},restore(){},rect(){},clip(){},fillRect(){},
  measureText:t=>({width:String(t).length*6}),fillText(t,x,y){texts.push({t:String(t),x,align:this.textAlign})}};
const canvas=id=>({getBoundingClientRect:()=>({width:600,height:240}),getContext:()=>ctx,offsetParent:visible[id]===false?null:{}, closest:()=>null});
const document={readyState:'complete',getElementById:id=>canvas(id),addEventListener(){},querySelectorAll:()=>[],head:{append(){}},createElement:()=>({}) ,};
const window={devicePixelRatio:1,setInterval(){},addEventListener(){}};
let calls=[];
let draw=(id,series,opt)=>calls.push({id,series,opt});
const console={error(...a){throw new Error(a.join(' '))},log:(...a)=>globalThis.console.log(...a)};
const api=eval(block+'\n;({prefs:()=>historyPrefs,layoutDefaultV191,historyTicks})');
const prefs=api.prefs;

function run(id,series,opt={min:0,max:110,y:v=>v.toFixed(0)+'°'}){texts=[];draw(id,series,opt);
  const legend=texts.filter(t=>t.align==='left').map(t=>t.t);
  const axis=texts.filter(t=>t.align==='right');
  return {legend,axis,values:axis.map(t=>parseFloat(t.t.replace(',','.')))};}

// Temperatur: 25–50 °C -> 20–55 °C, GPU (0 °C) ausgeblendet, Aussetzer übersprungen
hist=[{ts:0,cpu_temp:31,gpu_temp:0,drive_temp:33},{ts:60,cpu_temp:50,gpu_temp:0,drive_temp:38},{ts:120,cpu_temp:25,gpu_temp:0,drive_temp:30},{ts:180,cpu_temp:0,gpu_temp:0,drive_temp:31}];
let r=run('cCpuGpu',[{key:'cpu_temp',label:'CPU'},{key:'gpu_temp',label:'GPU'},{key:'drive_temp',label:'SSD/NVMe'}]);
assert.deepEqual(r.legend,['CPU','SSD/NVMe']);
assert.ok(Math.min(...r.values)>=20&&Math.max(...r.values)<=55,'Ticks im Bereich 20–55: '+r.values);
assert.ok(r.values.length>=3,'genug Achsenwerte');

// Keine Dopplung: CPU-Temperatur nicht zusätzlich im Mainboard-Diagramm
hist=[{ts:0,cpu_temp:40,board_temp:27,vrm_temp:null,chipset_temp:0},{ts:60,cpu_temp:45,board_temp:28,vrm_temp:null,chipset_temp:0}];
r=run('cTemp',[{key:'cpu_temp',label:'CPU'},{key:'board_temp',label:'Mainboard'},{key:'vrm_temp',label:'VRM'},{key:'chipset_temp',label:'PCH'}]);
assert.deepEqual(r.legend,['Mainboard']);
visible.cCpuGpu=false;
r=run('cTemp',[{key:'cpu_temp',label:'CPU'},{key:'board_temp',label:'Mainboard'}]);
assert.deepEqual(r.legend,['CPU','Mainboard'],'ist das CPU/GPU-Diagramm ausgeblendet, bleibt CPU hier');
visible.cCpuGpu=true;

// Prozent: 0–25 % -> 0–30 %, nie über 100
hist=[{ts:0,cpu_percent:0,iowait_percent:0},{ts:60,cpu_percent:25,iowait_percent:2}];
r=run('cCpu',[{key:'cpu_percent',label:'CPU'},{key:'iowait_percent',label:'I/O Wait'}],{min:0,max:100,y:v=>v.toFixed(0)+'%'});
assert.deepEqual(r.legend,['CPU-Auslastung','I/O-Wartezeit']);
assert.ok(Math.max(...r.values)<=30&&Math.min(...r.values)>=0,'Prozent 0–30: '+r.values);
hist=[{ts:0,ram_percent:97},{ts:60,ram_percent:99}];
r=run('cMem',[{key:'ram_percent',label:'RAM'}],{min:0,max:100,y:v=>v.toFixed(0)+'%'});
assert.ok(Math.max(...r.values)<=100,'nie über 100 %');

// Watt: GPU 0 W ausgeblendet, verständliche Namen
hist=[{ts:0,system_power_w:20,cpu_power_w:18,gpu_power_w:0},{ts:60,system_power_w:40,cpu_power_w:35,gpu_power_w:0}];
r=run('cPower',[{key:'system_power_w',label:'System'},{key:'cpu_power_w',label:'CPU Package'},{key:'gpu_power_w',label:'GPU'}],{y:v=>v.toFixed(0)+' W'});
assert.deepEqual(r.legend,['Gesamtserver (IPMI)','CPU gesamt']);
assert.ok(Math.min(...r.values)>=13&&Math.max(...r.values)<=45,'Watt 13–45: '+r.values);

// Datenrate: Beschriftung passt links vollständig ins Bild (keine "00 MB/s" mehr)
hist=[{ts:0,net_rx_bps:0,net_tx_bps:0},{ts:60,net_rx_bps:1e6,net_tx_bps:95e6}];
r=run('cNet',[{key:'net_rx_bps',label:'Download'},{key:'net_tx_bps',label:'Upload'}],{y:decimalTransferRate});
for(const a of r.axis)assert.ok(a.x-a.t.length*6>=0,'Beschriftung abgeschnitten: '+a.t);
assert.deepEqual(r.legend,['Empfangen','Gesendet']);

// Automatische Skalierung abschaltbar
prefs().autoscale=false;
hist=[{ts:0,cpu_temp:30},{ts:60,cpu_temp:40}];
r=run('cCpuGpu',[{key:'cpu_temp',label:'CPU'}]);
assert.ok(Math.max(...r.values)>=100,'ohne Autoskalierung feste 0–110: '+r.values);
prefs().autoscale=true;

// Andere Diagramm-IDs laufen unverändert über die alte Zeichenroutine
draw('cUnbekannt',[],{});assert.equal(calls.pop().id,'cUnbekannt');
// V191: Gäste online – ganze Zahlen, 0 bis Gesamt + 1
hist=[{ts:0,__guests_online:11,__guests_total:11},{ts:60,__guests_online:10,__guests_total:11}];
r=run('cGuests',[{key:'__guests_online',label:'Online'},{key:'__guests_total',label:'Gesamt'}],{min:0});
assert.deepEqual(r.legend,['Online','Gesamt']);
assert.ok(r.values.every(Number.isInteger)&&Math.min(...r.values)===0&&Math.max(...r.values)<=12,'Gäste-Achse: '+r.values);

// V191: Standard-Layout -> CPU neben CPU-Temperatur, Mainboard ausgeblendet; eigenes Layout bleibt
const oldDefault={charts:['cpu-io','temperature','memory','power','network','disk-io','load','cpu-gpu-temp'],hidden:[]};
const mapped=api.layoutDefaultV191(oldDefault);
assert.deepEqual(mapped.charts.slice(0,2),['cpu-io','cpu-gpu-temp']);
assert.ok(mapped.hidden.includes('chart:temperature'));
const custom={charts:['load','cpu-io','temperature','memory','power','network','disk-io','cpu-gpu-temp'],hidden:[]};
assert.equal(api.layoutDefaultV191(custom),custom,'eigenes Layout unverändert');
const customHidden={charts:oldDefault.charts,hidden:['chart:power']};
assert.equal(api.layoutDefaultV191(customHidden),customHidden,'eigene Ausblendungen unverändert');

console.log('V190 Verlauf-Diagramme: Skalierung, keine Dopplung, Legenden, Beschriftung, Schalter OK; V191 Gäste-Diagramm und Standard-Layout OK');

// V191: veraltete Messdaten – Hintergrund-Tab und Schonfrist nach Rückkehr
{
  const fn='let resumeAtV191=Date.now();\n'+src.match(/function metricsStaleV191\(now\)\{[\s\S]*?\n\}/)[0];
  const make=(hidden)=>new Function('document','lastMetricsAt','lastMetrics',fn.replace('let resumeAtV191=Date.now();','let resumeAtV191=0;')+';return metricsStaleV191;')({hidden},0,null);
  assert.equal(make(false)(46000),true,'sichtbar: nach 45 s veraltet');
  assert.equal(make(true)(90000),false,'Hintergrund: 90 s noch nicht veraltet');
  assert.equal(make(true)(181000),true,'Hintergrund: nach 3 Minuten veraltet');
  const resumed=new Function('document','lastMetricsAt','lastMetrics',fn+';return metricsStaleV191;')({hidden:false},0,null);
  assert.equal(resumed(Date.now()+5000),false,'kurz nach Rückkehr keine Meldung');
  assert.ok(/new Worker\(/.test(src)&&/visibilitychange',resumeV191/.test(src),'Worker-Takt und Sofort-Aktualisierung vorhanden');
  globalThis.console.log('V191 veraltete Messdaten: Hintergrund 3 min, Schonfrist 20 s, Worker-Takt OK');
}
