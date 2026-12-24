/* Legacy updater compatibility signature: Dashboard Toolbar V154; brandMenuToggleV154 */
(()=>{
/* Dashboard Toolbar */

// Browser-tab preferences are local to this browser and origin, independent of server branding.
const tabStorageKey='dashboard.browserTabSettings';
const tabFields=[['name','Dashboard-Name'],['cpu','CPU-Auslastung'],['ram','RAM-Auslastung'],['power','Leistungsaufnahme (Watt)']];
const tabDefaults={active:['name'],inactive:['name','cpu','ram','power'],interval:5,updateInterval:3,update:true};
function normalizeTabSettings(raw){
  raw=raw&&typeof raw==='object'?raw:{};
  const result={};
  for(const mode of ['active','inactive']){
    const selected=Array.isArray(raw[mode])?tabFields.map(([key])=>key).filter(key=>raw[mode].includes(key)):tabDefaults[mode].slice();
    result[mode]=selected.length?selected:['name'];
  }
  result.interval=[3,5,10,15,30].includes(raw.interval)?raw.interval:5;
  result.updateInterval=[2,3,5,10].includes(raw.updateInterval)?raw.updateInterval:3;
  result.update=raw.update!==false;
  return result;
}
function readTabSettings(){
  try{return normalizeTabSettings(JSON.parse((localStorage.getItem(tabStorageKey)||localStorage.getItem('node'+'zero.browserTabSettings'))))}catch(e){return normalizeTabSettings(null)}
}
let tabSettings=readTabSettings();
let tabName=document.title||'PVE Hardware Monitor';
let tabMetrics=null,tabMetricsTime=0,tabUpdate=null,tabUpdateTime=0;
let tabIndex=0,tabMode='',tabTimer=null;
function tabNumber(value,digits=0){
  if(typeof value!=='number'||!Number.isFinite(value)||value<0)return null;
  return value.toLocaleString('de-DE',{minimumFractionDigits:digits,maximumFractionDigits:digits});
}
function decimalTransferRate(v){
  if(typeof v!=='number'||!Number.isFinite(v)||v<0)return '–';
  const units=['B/s','kB/s','MB/s','GB/s','TB/s'];
  let i=0;
  while(v>=1000&&i<units.length-1){v/=1000;i++}
  // Promote values which would otherwise round to 1000 of the smaller unit.
  if(i<units.length-1&&Number(v.toFixed(i?2:0))>=1000){v/=1000;i++}
  return v.toLocaleString('de-DE',{useGrouping:false,minimumFractionDigits:0,maximumFractionDigits:i?2:0})+' '+units[i];
}
 // Existing installations receive this through the managed branding update.
 if(typeof rate==='function')rate=decimalTransferRate;
 if(typeof draw==='function'){
   const originalDraw=draw;
   draw=function(id,series,opt={}){
     if(id==='cNet'||id==='cIO')opt={...opt,y:decimalTransferRate};
     return originalDraw.call(this,id,series,opt);
   };
 }
 // V190: Verlauf – verständliche Titel, Symbole mit Erklärung (abschaltbar),
 // keine doppelten Werte, anwendungsspezifische Skalierung und Achsen-
 // beschriftung, die nicht mehr abgeschnitten wird. Ersetzt den V188-Block.
 const historyPrefsKey='proxmoxHistoryPrefs';
 const historyDefaults={icons:true,autoscale:true};
 let historyPrefs={...historyDefaults,...(readLocal(historyPrefsKey,{})||{})};
 const HISTORY_ICONS={
   cpu:'M7 7h10v10H7z M9 2v3 M15 2v3 M9 19v3 M15 19v3 M2 9h3 M2 15h3 M19 9h3 M19 15h3',
   board:'M4 4h16v16H4z M8 8h4v4H8z M15 8h1.5 M15 12h1.5 M8 16h8',
   memory:'M3 8h18v8H3z M7 8v8 M11 8v8 M15 8v8 M6 16v3 M18 16v3',
   power:'M13 2L4 14h7l-1 8 9-12h-7z',
   network:'M8 20V4 M4 8l4-4 4 4 M16 4v16 M12 16l4 4 4-4',
   disk:'M4 6c0-1.7 3.6-3 8-3s8 1.3 8 3-3.6 3-8 3-8-1.3-8-3z M4 6v12c0 1.7 3.6 3 8 3s8-1.3 8-3V6 M4 12c0 1.7 3.6 3 8 3s8-1.3 8-3',
   load:'M4 18a8 8 0 1 1 16 0 M12 18l4-6 M12 6v1 M6.3 8.3l.7.7 M17.7 8.3l-.7.7',
   temp:'M14 14.8V4a2 2 0 1 0-4 0v10.8a4 4 0 1 0 4 0z M12 10v6',
   guests:'M3 4h8v7H3z M13 4h8v7h-8z M3 13h8v7H3z M13 13h8v7h-8z'
 };
 const HISTORY_CHARTS={
   cCpu:{title:'CPU-Auslastung & I/O-Wartezeit',icon:'cpu',scale:'percent',
     labels:{'CPU':'CPU-Auslastung','I/O Wait':'I/O-Wartezeit'},
     tip:'CPU-Auslastung: wie stark die Prozessorkerne arbeiten. I/O-Wartezeit: Anteil der Zeit, in der die CPU auf Festplatten oder SSDs wartet. Dauerhaft hohe Wartezeit deutet auf einen langsamen oder überlasteten Datenträger hin.'},
   cTemp:{title:'Mainboard-Temperaturen',icon:'board',scale:'temp',
     labels:{'Mainboard':'Mainboard','VRM':'Spannungswandler (VRM)','PCH':'Chipsatz (PCH)'},
     dropWhenVisible:{cpu_temp:'cCpuGpu'},
     tip:'Temperaturen von Mainboard, Spannungswandlern (VRM) und Chipsatz (PCH). Die CPU-Temperatur steht im Diagramm „CPU-, GPU- & SSD-Temperatur“. Sensoren ohne Messwert werden ausgeblendet.'},
   cMem:{title:'Arbeitsspeicher & Systemlaufwerk',icon:'memory',scale:'percent',
     labels:{'RAM':'RAM belegt','Disk':'Systemlaufwerk belegt'},
     tip:'Belegung des Arbeitsspeichers (RAM) und des Proxmox-Systemlaufwerks in Prozent. Linux nutzt freien RAM auch als Cache; entscheidend ist ein dauerhafter Anstieg.'},
   cPower:{title:'Stromverbrauch',icon:'power',scale:'watts',hideZero:true,
     labels:{'System':'Gesamtserver (IPMI)','CPU Package':'CPU gesamt','Cores':'CPU-Kerne','DRAM':'Arbeitsspeicher','GPU':'Grafikkarte'},
     tip:'Leistungsaufnahme in Watt. Gesamtserver: Messung über IPMI/Netzteil, falls vorhanden. CPU gesamt, CPU-Kerne und Arbeitsspeicher: Intel-RAPL-Messung des Prozessors. Grafikkarten-Leistung wird separat angezeigt. Quellen ohne Messwert werden ausgeblendet.'},
   cNet:{title:'Netzwerk-Durchsatz',icon:'network',scale:'rate',
     labels:{'Download':'Empfangen','Upload':'Gesendet'},
     tip:'Datenmenge pro Sekunde über das Netzwerk des Hosts: Empfangen (Download) und Gesendet (Upload).'},
   cIO:{title:'Datenträger-Durchsatz',icon:'disk',scale:'rate',
     labels:{'Lesen':'Lesen','Schreiben':'Schreiben'},
     tip:'Lese- und Schreibgeschwindigkeit der Datenträger des Hosts. Spitzen entstehen zum Beispiel bei Backups, Updates oder Paperless-Importen.'},
   cLoad:{title:'Systemlast (Load Average)',icon:'load',scale:'load',
     labels:{'1 min':'Ø 1 Minute','5 min':'Ø 5 Minuten','15 min':'Ø 15 Minuten'},
     tip:'Durchschnittliche Zahl laufender oder wartender Prozesse über 1, 5 und 15 Minuten. Faustregel: Werte unter der Zahl der CPU-Kerne sind unkritisch.'},
   cCpuGpu:{title:'CPU-, GPU- & SSD-Temperatur',icon:'temp',scale:'temp',
     labels:{},
     tip:'Temperatur von Prozessor, Grafikkarte und SSD/NVMe. Sensoren ohne Messwert (z. B. keine Grafikkarte) werden ausgeblendet.'},
   cGuests:{title:'Gäste online',icon:'guests',scale:'count',
     labels:{},
     tip:'Wie viele VMs und LXC-Container laufen, verglichen mit allen angelegten Gästen. Liegt „Online“ unter „Gesamt“, ist ein Gast gestoppt oder ausgefallen – so sieht man, wann und wie lange.'}
 };
 const TEMP_MIN_VALID=10, PAD=5;
 function historyVisible(id){const el=typeof document.getElementById==='function'?document.getElementById(id):null;return !!(el&&el.offsetParent!==null)}
 function historyScale(kind,lo,hi,opt){
   if(!historyPrefs.autoscale||!Number.isFinite(lo)||!Number.isFinite(hi))return {min:opt.min??0,max:opt.max};
   let min,max;
   if(kind==='temp'){min=Math.floor(lo-PAD);max=Math.ceil(hi+PAD)}
   else if(kind==='percent'){min=Math.max(0,Math.floor(lo-PAD));max=Math.min(100,Math.ceil(hi+PAD))}
   else if(kind==='watts'){min=Math.max(0,Math.floor(lo-PAD));max=Math.ceil(hi+PAD)}
   else if(kind==='load'){min=0;max=Math.ceil((hi+0.5)*2)/2}
   else if(kind==='rate'){min=0;max=hi>0?hi*1.1:1}
   else if(kind==='count'){min=0;max=Math.ceil(hi)+1}
   else return {min:opt.min??0,max:opt.max};
   if(!(max>min))max=min+1;
   return {min,max};
 }
 function historyTicks(min,max,integer){
   const raw=(max-min)/4, mag=Math.pow(10,Math.floor(Math.log10(raw)));
   let step=(integer?[1,2,5,10]:[1,2,2.5,5,10]).map(f=>f*mag).find(s=>s>=raw)||raw;
   if(integer)step=Math.max(1,Math.round(step));
   const ticks=[];
   for(let v=Math.ceil(min/step-1e-9)*step;v<=max+step*1e-9;v+=step)ticks.push(Number(v.toPrecision(12)));
   return ticks.length>=2?ticks:[min,max];
 }
 function prepareHistory(id,series){
   const meta=HISTORY_CHARTS[id];
   const rows=(typeof hist!=='undefined'&&Array.isArray(hist))?hist:[];
   const palette=(typeof colors!=='undefined'&&Array.isArray(colors))?colors:['#64a7ff','#9b7cff','#37d996','#ffbd4a','#ff7080'];
   const kept=[];let lo=Infinity,hi=-Infinity;
   series.forEach((s,si)=>{
     const other=meta.dropWhenVisible&&meta.dropWhenVisible[s.key];
     if(other&&historyVisible(other))return;
     const valid=v=>Number.isFinite(v)&&(meta.scale==='temp'?v>=TEMP_MIN_VALID:v>=0);
     let found=false,nonZero=false,slo=Infinity,shi=-Infinity;
     for(const row of rows){
       if(row[s.key]===null||row[s.key]===undefined)continue;
       const v=Number(row[s.key]);
       if(!valid(v))continue;
       found=true;if(v>0)nonZero=true;if(v<slo)slo=v;if(v>shi)shi=v;
     }
     if(!found||(meta.hideZero&&!nonZero))return;
     lo=Math.min(lo,slo);hi=Math.max(hi,shi);
     kept.push({...s,valid,label:meta.labels[s.label]||s.label,color:s.color||palette[si%palette.length]});
   });
   return {rows,kept,lo,hi};
 }
 function drawHistory(id,series,opt){
   const meta=HISTORY_CHARTS[id];
   if(typeof document==='undefined'||typeof document.getElementById!=='function')return false;
   const c=document.getElementById(id);
   if(!meta||!c||typeof timeLabel!=='function')return false;
   const r=c.getBoundingClientRect(),dpr=Math.max(1,window.devicePixelRatio||1);
   c.width=Math.floor(r.width*dpr);c.height=Math.floor(r.height*dpr);
   const x=c.getContext('2d');x.scale(dpr,dpr);
   const w=r.width,h=r.height;
   x.clearRect(0,0,w,h);
   const {rows,kept,lo,hi}=prepareHistory(id,series);
   if(!rows.length)return true;
   if(!kept.length){
     x.fillStyle='#92a4bc';x.font='13px system-ui';x.textAlign='center';
     x.fillText('Keine Messquelle verfügbar',w/2,h/2);
     return true;
   }
   const fmt=(meta.scale==='rate'&&typeof decimalTransferRate==='function')?decimalTransferRate:meta.scale==='count'?(v=>String(Math.round(v))):(opt.y||(v=>String(Math.round(v*100)/100)));
   const {min,max}=historyScale(meta.scale,lo,hi,opt);
   const ymax=Number.isFinite(max)?max:(typeof niceMax==='function'?niceMax(hi*1.08):hi*1.1||1);
   const ymin=min;
   const ticks=historyTicks(ymin,ymax,meta.scale==='count');
   x.font='11px system-ui';
   const labelWidth=Math.max(...ticks.map(t=>x.measureText(fmt(t)).width));
   const p={l:Math.max(40,Math.ceil(labelWidth)+14),r:12,t:20,b:28},iw=w-p.l-p.r,ih=h-p.t-p.b;
   const t0=rows[0].ts,t1=rows[rows.length-1].ts||t0+1,span=Math.max(1,t1-t0);
   const yOf=v=>p.t+(ymax-v)/(ymax-ymin)*ih;
   x.strokeStyle='#28364b';x.lineWidth=1;x.fillStyle='#92a4bc';
   for(const t of ticks){
     const yy=yOf(t);
     x.beginPath();x.moveTo(p.l,yy);x.lineTo(w-p.r,yy);x.stroke();
     x.textAlign='right';x.textBaseline='middle';x.fillText(fmt(t),p.l-7,yy);
   }
   for(let i=0;i<=4;i++){
     const xx=p.l+iw*i/4;
     x.textAlign='center';x.textBaseline='top';
     x.fillText(timeLabel(t0+span*i/4,span),xx,h-p.b+7);
   }
   x.save();x.beginPath();x.rect(p.l,p.t-1,iw,ih+2);x.clip();
   kept.forEach(s=>{
     x.strokeStyle=s.color;x.lineWidth=2;x.beginPath();
     let started=false;
     for(const row of rows){
       const raw=row[s.key];
       const v=(raw===null||raw===undefined)?NaN:Number(raw);
       if(!s.valid(v)){started=false;continue}
       const xx=p.l+(row.ts-t0)/span*iw,yy=yOf(v);
       if(!started){x.moveTo(xx,yy);started=true}else{x.lineTo(xx,yy)}
     }
     x.stroke();
   });
   x.restore();
   let lx=p.l;
   kept.forEach(s=>{
     x.fillStyle=s.color;x.fillRect(lx,p.t-13,10,3);
     x.fillStyle='#d7e4f4';x.textAlign='left';x.textBaseline='middle';
     x.fillText(s.label,lx+15,p.t-11);
     lx+=x.measureText(s.label).width+42;
   });
   return true;
 }
 if(typeof draw==='function'){
   const drawBeforeHistory=draw;
   draw=function(id,series,opt={}){
     try{if(HISTORY_CHARTS[id]&&drawHistory(id,series,opt))return}
     catch(e){console.error('Verlauf',id,e)}
     return drawBeforeHistory.call(this,id,series,opt);
   };
 }
 function historyIcon(name){
   const ns='http://www.w3.org/2000/svg',svg=document.createElementNS(ns,'svg');
   svg.setAttribute('viewBox','0 0 24 24');svg.setAttribute('aria-hidden','true');
   const path=document.createElementNS(ns,'path');path.setAttribute('d',HISTORY_ICONS[name]);svg.append(path);
   return svg;
 }
 function applyHistoryTitles(){
   for(const [id,meta] of Object.entries(HISTORY_CHARTS)){
     const h3=document.getElementById(id)?.closest('.chart')?.querySelector('h3');
     if(!h3)continue;
     const state=meta.title+'|'+historyPrefs.icons;
     if(h3.dataset.v190===state)continue;
     h3.dataset.v190=state;h3.classList.add('v190Title');
     const parts=[];
     if(historyPrefs.icons){
       const icon=document.createElement('span');
       icon.className='v190Icon';icon.tabIndex=0;icon.setAttribute('role','img');
       icon.setAttribute('aria-label',meta.title+': '+meta.tip);icon.dataset.tip=meta.tip;
       icon.append(historyIcon(meta.icon));parts.push(icon);
     }
     const text=document.createElement('span');text.textContent=meta.title;parts.push(text);
     h3.replaceChildren(...parts);
   }
 }
 function installHistoryStyle(){
   if(document.getElementById('v190HistoryStyle'))return;
   const st=document.createElement('style');st.id='v190HistoryStyle';
   st.textContent='.chart h3.v190Title{display:flex;align-items:center;gap:7px}'
    +'.v190Icon{position:relative;display:inline-flex;width:18px;height:18px;flex:0 0 18px;color:#64a7ff;cursor:help;border-radius:5px;outline:none}'
    +'.v190Icon svg{width:18px;height:18px;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}'
    +'.v190Icon:hover,.v190Icon:focus-visible{color:#9b7cff}'
    +'.v190Icon::after{content:attr(data-tip);position:absolute;left:0;top:calc(100% + 8px);z-index:50;width:max-content;max-width:320px;padding:9px 11px;border-radius:8px;border:1px solid #28364b;background:#0d1622;color:#dce8f7;font:400 12px/1.45 system-ui;box-shadow:0 10px 28px rgba(0,0,0,.45);white-space:normal;opacity:0;visibility:hidden;transform:translateY(-3px);transition:opacity .15s,transform .15s;pointer-events:none}'
    +'.v190Icon:hover::after,.v190Icon:focus::after{opacity:1;visibility:visible;transform:none}';
   document.head.append(st);
 }
 function saveHistoryPrefs(){
   saveLocal(historyPrefsKey,historyPrefs);
   applyHistoryTitles();
   if(typeof charts==='function'&&typeof hist!=='undefined'&&hist.length)charts();
 }
 function installHistorySettings(){
   if(document.getElementById('v190HistorySettings'))return;
   const anchor=document.getElementById('settingsSave')?.closest('.modalButtons');if(!anchor)return;
   const panel=document.createElement('section');panel.id='v190HistorySettings';panel.className='browserTabSettings';
   const h=document.createElement('h3');h.textContent='Verlauf-Diagramme';
   const p=document.createElement('p');p.textContent='Individuell für diesen Browser.';
   panel.append(h,p);
   for(const [key,label] of [['icons','Symbole mit Erklärung beim Überfahren'],['autoscale','Achsen automatisch an die Werte anpassen']]){
     const l=document.createElement('label'),i=document.createElement('input');
     i.type='checkbox';i.checked=!!historyPrefs[key];i.dataset.v190Pref=key;
     i.addEventListener('change',()=>{historyPrefs[key]=i.checked;saveHistoryPrefs()});
     l.append(i,document.createTextNode(' '+label));panel.append(l);
   }
   anchor.before(panel);
 }
 // V191: Standard-Anordnung – CPU-Auslastung und CPU-Temperatur nebeneinander,
 // Mainboard-Temperaturen ausgeblendet, „Gäste online“ als letztes Diagramm.
 // Gilt nur, solange kein eigenes Layout gespeichert ist (Layout-Editor bleibt maßgeblich).
 const LAYOUT_OLD_DEFAULT_V191=['cpu-io','temperature','memory','power','network','disk-io','load','cpu-gpu-temp'];
 const LAYOUT_NEW_DEFAULT_V191=['cpu-io','cpu-gpu-temp','memory','power','network','disk-io','load','temperature'];
 function layoutDefaultV191(layout){
   if(!layout||typeof layout!=='object'||!Array.isArray(layout.charts))return layout;
   const hidden=Array.isArray(layout.hidden)?layout.hidden:[];
   if(layout.charts.join()!==LAYOUT_OLD_DEFAULT_V191.join()||hidden.some(k=>String(k).startsWith('chart:')))return layout;
   return {...layout,charts:[...LAYOUT_NEW_DEFAULT_V191],hidden:[...hidden,'chart:temperature']};
 }
 function ensureGuestChartV191(){
   if(typeof document.querySelector!=='function')return null;
   const host=document.querySelector('.charts');if(!host)return null;
   let canvas=document.getElementById('cGuests');
   if(!canvas){
     const tile=document.createElement('div');tile.className='chart';tile.id='v191GuestChart';
     const h=document.createElement('h3');h.textContent=HISTORY_CHARTS.cGuests.title;
     canvas=document.createElement('canvas');canvas.id='cGuests';
     tile.append(h,canvas);host.append(tile);
   }
   const tile=canvas.closest('.chart');
   if(tile&&tile.parentElement===host&&host.lastElementChild!==tile)host.append(tile);
   return canvas;
 }
 function drawGuestsV191(){
   if(!ensureGuestChartV191()||typeof hist==='undefined'||!Array.isArray(hist))return;
   const num=v=>(v===null||v===undefined||v==='')?NaN:Number(v);
   for(const row of hist){
     const on=num(row.vm_running)+num(row.ct_running),all=num(row.vm_total)+num(row.ct_total);
     row.__guests_online=Number.isFinite(on)?on:null;
     row.__guests_total=Number.isFinite(all)?all:null;
   }
   draw('cGuests',[{key:'__guests_online',label:'Online'},{key:'__guests_total',label:'Gesamt'}],{min:0});
 }
 let layoutWrappedV191=false,chartsWrappedV191=false;
 function installLayoutV191(){
   if(!chartsWrappedV191&&typeof charts==='function'){
     const chartsBefore=charts;
     charts=function(...args){
       const result=chartsBefore.apply(this,args);
       try{drawGuestsV191()}catch(e){console.error('Verlauf',e)}
       return result;
     };
     chartsWrappedV191=true;
   }
   if(!layoutWrappedV191&&typeof applyDashboardLayoutV71==='function'){
     const applyBefore=applyDashboardLayoutV71;
     applyDashboardLayoutV71=function(layout,...args){
       const result=applyBefore.call(this,layoutDefaultV191(layout),...args);
       try{ensureGuestChartV191()}catch(e){}
       return result;
     };
     layoutWrappedV191=true;
     try{if(typeof dashboardLayoutV71!=='undefined'&&dashboardLayoutV71)applyDashboardLayoutV71(dashboardLayoutV71)}catch(e){}
   }
   ensureGuestChartV191();
 }
 function historyTick(){if(typeof document.getElementById!=='function')return;try{installLayoutV191();installHistoryStyle();applyHistoryTitles();installHistorySettings()}catch(e){console.error('Verlauf',e)}}
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',historyTick);else historyTick();
 window.setInterval(historyTick,2000);
 window.addEventListener('storage',e=>{if(e.key===historyPrefsKey){historyPrefs={...historyDefaults,...(readLocal(historyPrefsKey,{})||{})};document.querySelectorAll('[data-v190-pref]').forEach(i=>{i.checked=!!historyPrefs[i.dataset.v190Pref]});saveHistoryPrefs()}});
function powerGpuModel(model,fallback='GPU'){
  if(typeof model!=='string'||!model.trim())return fallback;
  const raw=model.replace(/\s*\(rev [^)]+\)\s*$/i,'').trim();
  const bracket=raw.match(/\[([^\]]+)\]\s*$/);
  const vendor=/^NVIDIA\b/i.test(raw)?'NVIDIA':/^Intel\b/i.test(raw)?'Intel':null;
  let name=bracket?bracket[1]:raw.replace(/^((?:NVIDIA|Intel)) Corporation\s+/i,'$1 ');
  if(vendor&&!name.toLowerCase().startsWith(vendor.toLowerCase()+' '))name=vendor+' '+name;
  if(vendor==='Intel')name=name.replace(/UHD Graphics (\d+)/i,'UHD $1');
  return name||fallback;
}
function localHostPower(d,sample=lastPing,now=Date.now()){
  const valid=v=>typeof v==='number'&&Number.isFinite(v)&&v>=0;
  // PCI-bound NVIDIA telemetry from the host ping service identifies a separate
  // graphics card; the collector's generic gpu_power_w alone does not.
  const age=now-Date.parse(sample?.gpu_checked||'');
  const g=Number.isFinite(age)&&age>=0&&age<=90000?sample?.gpu:null;
  const gpu=g?.driver==='nvidia'&&valid(g.power_w)&&g.power_w<=2000?g.power_w:null;
  const gpuName=powerGpuModel(g?.model);
  const cpuName=g?.intel_cpu_graphics?'CPU inkl. '+powerGpuModel(g.intel_cpu_graphics,'Intel-Grafik'):'CPU gesamt';
  // IPMI/DCMI measures the complete server: never add component readings to it.
  if(valid(d.system_power_w))return {value:d.system_power_w,total:true,label:'Gesamtserver via IPMI/DCMI',basis:'IPMI',gpu,gpuName,cpuName,parts:[]};
  const parts=[];
  if(valid(d.cpu_power_w))parts.push(['CPU-Package',d.cpu_power_w]);
  else if(valid(d.cpu_core_power_w))parts.push(['CPU-Kerne',d.cpu_core_power_w]);
  else if(valid(d.uncore_power_w))parts.push(['Uncore',d.uncore_power_w]);
  // This collector exposes the separate Intel RAPL DRAM domain.
  if(valid(d.dram_power_w))parts.push(['DRAM',d.dram_power_w]);
  if(gpu!==null)parts.push(['GPU',gpu]);
  else if(!parts.length&&valid(d.gpu_power_w))parts.push(['GPU (nicht zugeordnet)',d.gpu_power_w]);
  if(!parts.length)return {value:null,total:false,label:'Keine lokale Watt-Messquelle verfügbar',basis:'',gpu,gpuName,cpuName,parts:[]};
  const scope=parts.map(p=>p[0]).join(' + ');
  // Keep history separate when the measured GPU or detected device count changes.
  const basis=parts.map(p=>p[0]==='GPU'?'GPU ('+gpuName+'; '+(g?.count??'?')+')':p[0]).join(' + ');
  return {value:parts.reduce((sum,p)=>sum+p[1],0),total:false,label:'Teilmessung: '+scope+' · Gesamtverbrauch nicht messbar',basis,gpu,gpuName,cpuName,parts};
}
if(typeof bestPower==='function'){
  bestPower=function(d){
    const p=localHostPower(d);
    const value=p.value===null?'n/v':tabNumber(p.value,1)+' W';
    return [value,p.label];
  };
}
// Only combine paired values from one interval. Rounding can overshoot 100 by 0.01.
function cpuLoadV197(d){
  const valid=v=>v174Valid(v)&&v>=0&&v<=100;
  const active=valid(d.cpu_percent)?d.cpu_percent:null;
  const wait=valid(d.iowait_percent)?d.iowait_percent:null;
  const paired=active!==null&&wait!==null&&active+wait<=100.02;
  return {active,wait:paired?wait:null,total:paired?Math.min(100,active+wait):active,paired};
}
function applyCpuMeasurementV197(d,age){
  const live=cpuLoadV197({cpu_percent:d.cpu_live_percent,iowait_percent:d.cpu_live_iowait_percent});
  if(live.paired&&Number.isFinite(age)&&age>=0&&age<=45000&&d.fresh!==false){
    d.cpu_percent=live.active;d.iowait_percent=live.wait;d.cpu_sample_v197='live';
  }else{
    // Older API/first request: use the coherent collector pair, never mix
    // instantaneous CPU with a historical I/O value.
    d.cpu_sample_v197='interval';
  }
  return d;
}
function buildTabFrames(mode,now=Date.now()){
  if(tabSettings.update&&tabUpdate&&now-tabUpdateTime<3600000){
    return ['Update verfügbar','Update V'+tabUpdate,tabName];
  }
  const selected=tabSettings[mode];
  const frames=[];
  if(selected.includes('name'))frames.push(tabName);
  const metricsFresh=tabMetrics&&tabMetrics.fresh!==false&&now-tabMetricsTime<120000;
  const d=metricsFresh?tabMetrics:{};
  const usage=[];
  for(const [key,field,label] of [['cpu','cpu_percent','CPU'],['ram','ram_percent','RAM']]){
    if(!selected.includes(key))continue;
    const cpu=key==='cpu'?cpuLoadV197(d):null;
    const value=tabNumber(cpu?cpu.total:d[field]);
    if(value!==null)usage.push((cpu?.paired?'CPU + I/O':label)+' '+value+' %');
  }
  if(usage.length)frames.push(usage.join(' | '));
  if(selected.includes('power')){
    const p=localHostPower(d,metricsFresh?lastPing:null,now);
    const value=tabNumber(p.value,2);
    if(value!==null)frames.push('Leistung '+value+' W');
  }
  return frames.length?frames:[tabName];
}
function refreshTabTitle(reset=false){
  const visible=document.visibilityState==='visible';
  const mode=tabSettings.update&&tabUpdate&&Date.now()-tabUpdateTime<3600000?'update':visible?'active':'inactive';
  if(reset||mode!==tabMode){tabMode=mode;tabIndex=0}
  const frames=buildTabFrames(visible?'active':'inactive');
  document.title=frames[tabIndex%frames.length];
}
function restartTabRotation(){
  if(tabTimer!==null)window.clearTimeout(tabTimer);
  refreshTabTitle(true);
  function tick(){
    tabIndex++;
    refreshTabTitle();
    tabTimer=window.setTimeout(tick,(tabMode==='update'?tabSettings.updateInterval:tabSettings.interval)*1000);
  }
  tabTimer=window.setTimeout(tick,(tabMode==='update'?tabSettings.updateInterval:tabSettings.interval)*1000);
}
function setTabUpdateStatus(data){
  const valid=Number.isSafeInteger(data?.remote)&&Number.isSafeInteger(data?.local)&&data.remote>data.local&&data.status==='available';
  const next=valid?data.remote:null;
  const checked=Date.parse(data?.checked||'');
  const timestamp=Number.isFinite(checked)?Math.min(checked,Date.now()):0;
  const changed=next!==tabUpdate;
  tabUpdate=next;tabUpdateTime=timestamp;
  if(changed)restartTabRotation();else refreshTabTitle();
}

/* V174: live metric presentation and browser-local alarm state. */
const v174Palette={white:'#FFFFFF',green:'#22C55E',yellow:'#EAB308',amber:'#FFB020',red:'#EF4444',blue:'#3B82F6',muted:'#94A3B8'};
const v174Valid=v=>typeof v==='number'&&Number.isFinite(v);
function v174Color(v,stops){
 if(!v174Valid(v))return v174Palette.muted;
 if(v<=stops[0][0])return stops[0][1];
 for(let i=1;i<stops.length;i++){const [b,bc]=stops[i], [a,ac]=stops[i-1];if(v<=b){const t=(v-a)/(b-a);const rgb=h=>[1,3,5].map(j=>parseInt(h.slice(j,j+2),16));return 'rgb('+rgb(ac).map((x,j)=>Math.round(x+(rgb(bc)[j]-x)*t)).join(',')+')'}}
 return stops[stops.length-1][1];
}
const vp=v174Palette;
const usageStops=(a=55,b=80)=>[[a-10,vp.white],[a,vp.amber],[b-10,vp.amber],[b,vp.red]];
const tempStops=(a=50,b=76)=>[[a-10,vp.green],[a,vp.amber],[b-10,vp.amber],[b,vp.red]];
const pingStops=[[25,vp.green],[50,'#84CC16'],[100,vp.yellow],[150,vp.amber],[200,vp.red]];
const warnKey='dashboard.warningSettingsV174',snoozeKey='dashboard.warningSnoozeV174';
const warnDefaults={sound:true,volume:75,frames:true,icons:true,glow:true,ping:true,pingInterval:15,providers:['Google','Quad9','Cloudflare'],pingColors:true,bars:true,netDown:0,netUp:0,netUnit:'mb'};
function readLocal(key,fallback){try{return JSON.parse(localStorage.getItem(key))??fallback}catch{return fallback}}
function saveLocal(key,value){try{localStorage.setItem(key,JSON.stringify(value))}catch{}}
let warnPrefs={...warnDefaults,...readLocal(warnKey,{})},snooze=readLocal(snoozeKey,null);
let lastMetrics=null,lastMetricsAt=0,lastPing=null,pingIndex=0,pingRotated=0,activeWarnings=new Map(),warningHistory=readLocal('dashboard.warningHistoryV174',[]);
let alarmContext=null,alarmNodes=[],alarmBusy=0;
const svgPaths={cpu:'<rect x="5" y="5" width="14" height="14" rx="2"/><rect x="9" y="9" width="6" height="6"/><path d="M9 1v4m6-4v4M9 19v4m6-4v4M1 9h4m-4 6h4m14-6h4m-4 6h4"/>',disk:'<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M3 13h18m-5 3h2"/>',ram:'<rect x="3" y="6" width="18" height="12" rx="2"/><path d="M7 9v6m5-6v6m5-6v6M6 18v3m6-3v3m6-3v3"/>',net:'<rect x="9" y="2" width="6" height="6" rx="1"/><rect x="2" y="16" width="6" height="6" rx="1"/><rect x="16" y="16" width="6" height="6" rx="1"/><path d="M12 8v4M5 16v-4h14v4"/>',server:'<rect x="3" y="3" width="18" height="8" rx="2"/><rect x="3" y="13" width="18" height="8" rx="2"/><path d="M7 7h1m-1 10h1"/>',shield:'<path d="M12 2 3 6v6c0 5 5 8 9 10 4-2 9-5 9-10V6z"/><path d="m8 12 3 3 5-6"/>',alert:'<path d="M12 3 2 21h20zM12 9v5m0 3v1"/>',bell:'<path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4"/>',off:'<path d="M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9M10 21h4M3 3l18 18"/>'};
function v174Icon(name){const el=document.createElementNS('http://www.w3.org/2000/svg','svg');el.setAttribute('viewBox','0 0 24 24');el.setAttribute('fill','none');el.setAttribute('stroke','currentColor');el.setAttribute('stroke-width','1.6');el.setAttribute('aria-hidden','true');el.classList.add('v174Icon');el.innerHTML=svgPaths[name]||svgPaths.shield;return el}
function v174Span(text,color){const e=document.createElement('span');e.textContent=text;if(color){e.className='v174Color';e.style.color=color}return e}
function v174Card(id,title,icon,right=''){
 const val=document.getElementById(id),card=val?.closest('.card');if(!card)return null;
 const label=card.querySelector('.label');if(label){label.classList.add('v174Label');label.replaceChildren();if(warnPrefs.icons)label.append(v174Icon(icon));label.append(v174Span(title));if(right){const r=v174Span(right);r.className='v174Right';label.append(r)}}
 return card;
}
function v174Value(id,v,stops){const e=document.getElementById(id);if(e){e.classList.add('v174Color');e.style.color=v174Color(v,stops)}}
function v174Sub(id,...parts){const e=document.getElementById(id);if(e)e.replaceChildren(...parts)}
function v174Line(text,color){const e=v174Span(text,color);e.classList.add('v174Line');return e}
function v174Temp(v){return v174Valid(v)?v.toLocaleString('de-DE',{maximumFractionDigits:1})+' °C':'n/v'}
function v174Bytes(v){if(!v174Valid(v)||v<0)return 'n/v';const units=['B','kB','MB','GB','TB'];let i=0;while(v>=1000&&i<4){v/=1000;i++}return v.toLocaleString('de-DE',{maximumFractionDigits:1})+' '+units[i]}
function v176HostDate(value,zone=lastPing?.timezone,clock=false){
 const t=new Date(value);if(!zone||!Number.isFinite(t.getTime()))return 'n/v';
 try{return new Intl.DateTimeFormat('de-DE',clock?{timeZone:zone,hour:'2-digit',minute:'2-digit',second:'2-digit',hourCycle:'h23'}:{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',second:'2-digit',hourCycle:'h23'}).format(t)}catch{return 'n/v'}
}
function v176MB(v){if(!v174Valid(v)||v<0)return 'n/v';if(v>=950000000)return (v/1000000000).toLocaleString('de-DE',{minimumFractionDigits:2,maximumFractionDigits:2})+' GB';return (v/1000000).toLocaleString('de-DE',{maximumFractionDigits:2})+' MB'}
function v176SecuritySummary(sample,now=Date.now()){
 const age=now-Date.parse(sample?.checked||'');const s=sample?.security;
 if(!Number.isFinite(age)||age<0||age>35000||!s)return {state:'unknown',label:'n/v',rows:[]};
 if(s.active===false)return {state:'inactive',label:'Inaktiv',rows:[]};
 if(s.active!==true)return {state:'unknown',label:'n/v',rows:[]};
 const rows=['sshd','proxmox-nginx'].map(name=>{const j=s.jails?.[name];return {name,ok:j?.ok===true,banned:Number.isSafeInteger(j?.banned)&&j.banned>=0?j.banned:null,failed:Number.isSafeInteger(j?.failed)&&j.failed>=0?j.failed:null,nftables:j?.nftables===true,pushover:j?.pushover===true,actionsKnown:j?.actions_known===true}});
 const known=rows.every(j=>j.ok&&j.banned!==null&&j.failed!==null&&j.actionsKnown),protectedBoth=known&&rows.every(j=>j.nftables);
 const banned=known?rows.reduce((n,j)=>n+j.banned,0):null,failed=known?rows.reduce((n,j)=>n+j.failed,0):null;
 return {state:!known?'unknown':protectedBoth?'active':'partial',label:!known?'n/v':protectedBoth?'Aktiv':'Teilaktiv',rows,banned,failed,pushover:known&&rows.every(j=>j.pushover)};
}
function v176RenderSecurity(){
 const s=v176SecuritySummary(lastPing),card=v174Card('disk','Schutz · Fail2Ban','shield');if(!card)return;
 const color=s.state==='active'?vp.green:s.state==='inactive'?vp.red:s.state==='partial'?vp.red:vp.muted;
 v175Set('disk',s.label,color);
 const rows=s.rows.map(j=>v175Row(j.name==='sshd'?'SSH':'Proxmox HTTPS',!j.ok||!j.actionsKnown?'n/v':j.nftables?'Aktiv':'Nicht geschützt',!j.ok||!j.actionsKnown?vp.muted:j.nftables?vp.green:vp.red));
 if(s.rows.length)rows.push(v175Row('IP-Sperren (aktiv)',s.banned===null?'n/v':String(s.banned),s.banned>0?vp.amber:s.banned===0?vp.green:vp.muted),v175Row('Fehlversuche (seit Start)',s.failed===null?'n/v':String(s.failed)),v175Row('Pushover-Aktion',s.state==='unknown'?'n/v':s.pushover?'Konfiguriert':'Nicht vollständig',s.state==='unknown'?vp.muted:s.pushover?vp.green:vp.amber));
 else rows.push(v174Line(s.state==='inactive'?'Fail2Ban-Dienst nicht aktiv':'Keine aktuellen Schutzdaten'));
 v174Sub('diskSub',...rows);
 // A successful ban is not a protection failure. Stale/unknown data is never green.
 const severity=s.state==='inactive'||s.state==='partial'?2:s.state==='active'&&s.banned>0?1:0;
 v174Frame(card,severity);
 card.classList.toggle('v194ProtectionOk',warnPrefs.frames&&s.state==='active'&&s.banned===0);
}
function v175Percent(v){return v174Valid(v)?v.toLocaleString('de-DE',{minimumFractionDigits:1,maximumFractionDigits:1})+' %':'n/v'}
function v175Ratio(v,max){return v174Valid(v)&&v174Valid(max)&&max>0?Math.max(0,Math.min(100,v/max*100)):null}
function v175Row(label,value,color){const e=document.createElement('div');e.className='v175Row';e.append(v174Span(label),v174Span(value,color));return e}
function v175Bar(value,color,track){const e=document.createElement('div');e.className='v175Bar';e.hidden=!warnPrefs.bars||!v174Valid(value);e.setAttribute('aria-hidden','true');if(track)e.style.background=track;const b=document.createElement('span');b.style.width=Math.max(0,Math.min(100,value||0))+'%';b.style.background=color;e.append(b);return e}
function v175Set(id,text,color){const e=document.getElementById(id);if(e){e.textContent=text;e.classList.add('v174Color');if(color)e.style.color=color}}
function v175NetRate(v){return v174Valid(v)?warnPrefs.netUnit==='mbit'?(v*8/1000000).toLocaleString('de-DE',{maximumFractionDigits:2})+' Mbit/s':decimalTransferRate(v):'n/v'}
let v175PowerHistory=[],v175LastPower=0,v175Ups=null;
function v175PowerGraph(d){
 const p=localHostPower(d), watt=v=>v.toLocaleString('de-DE',{minimumFractionDigits:2,maximumFractionDigits:2})+' W';
 if(lastMetricsAt!==v175LastPower){
  v175LastPower=lastMetricsAt;
  if(v174Valid(p.value))v175PowerHistory.push({v:p.value,t:lastMetricsAt,basis:p.basis});
  v175PowerHistory=v175PowerHistory.filter(x=>Date.now()-x.t<=900000).slice(-120);
 }
 // Do not mix samples taken with different sets of power sensors.
 const rows=v175PowerHistory.filter(x=>x.basis===p.basis);
 const c=v174Card('power',p.total?'Gesamtleistung':'Gemessene Leistung','cpu');if(!c)return;
 v175Set('power',v174Valid(p.value)?watt(p.value):'n/v',vp.white);
 // Keep the measurement scope accessible without a permanent explanatory line.
 c.title=p.label;
 const details=[];
 const breakdown=p.total?(p.gpu!==null?[['GPU',p.gpu]]:[]):p.parts;
 for(const [name,value] of breakdown){
  const label=name==='CPU-Package'?p.cpuName:name==='DRAM'?'Arbeitsspeicher':name==='GPU'?p.gpuName:name;
  const row=v175Row(label,watt(value));row.classList.add('v196PowerRow');row.title=label+': '+watt(value);details.push(row);
 }
 if(rows.length<2){v174Sub('powerSub',...details);return}
 const min=Math.min(...rows.map(x=>x.v)),max=Math.max(...rows.map(x=>x.v));
 const graph=document.createElementNS('http://www.w3.org/2000/svg','svg');
 graph.setAttribute('viewBox','0 0 240 24');graph.setAttribute('preserveAspectRatio','none');graph.classList.add('v175Graph');
 const path=document.createElementNS(graph.namespaceURI,'polyline');
 path.setAttribute('points',rows.map((x,i)=>(i/(rows.length-1)*240)+','+(22-(x.v-min)/(max-min||1)*20)).join(' '));
 path.setAttribute('fill','none');path.setAttribute('stroke','#60A5FA');path.setAttribute('stroke-width','1.5');graph.append(path);
 v174Sub('powerSub',...details,graph,v175Row('Min. / Max. (15 Min.)',min.toFixed(1).replace('.',',')+' / '+max.toFixed(1).replace('.',',')+' W'));
}
function v175RenderUps(){const u=v175Ups;if(!u?.ok)return;const card=document.getElementById('upsCard'),sub=document.getElementById('upsSub'),meter=document.getElementById('upsMeter');if(!card||!sub)return;const charge=u.battery_charge_pct==null?null:Number(u.battery_charge_pct),load=u.load_pct==null?null:Number(u.load_pct),runtime=u.runtime_remaining_min==null?null:Number(u.runtime_remaining_min);const color=v174Valid(charge)?v174Color(charge,[[15,vp.red],[30,vp.amber],[40,vp.green]]):vp.muted;if(meter){meter.style.background=color;meter.parentElement.hidden=!warnPrefs.bars}v175Set('upsValue',v175Percent(charge),color);const source=typeof upsSourceText==='function'?upsSourceText(u.power_source):String(u.power_source||'n/v');sub.replaceChildren(v175Row('Quelle',source),v175Row('Auslastung',v175Percent(load)),v175Bar(load,vp.white),v175Row('Restlaufzeit',v174Valid(runtime)?Math.round(runtime)+' Min.':'n/v'));v174Frame(card,v174Valid(charge)&&charge<15?2:v174Valid(charge)&&charge<30?1:0)}

function v174Frame(card,level){
 if(!card)return;
 // The branding layer owns these status frames; the legacy view observer must not
 // infer a warning from transient percentage text inserted by the base dashboard.
 card.classList.add('v194ManagedFrame');
 card.classList.remove('view-alert','view-critical');
 card.classList.toggle('v174Warning',warnPrefs.frames&&level===1);
 card.classList.toggle('v174Critical',warnPrefs.frames&&level===2);
 card.classList.toggle('v174Glow',warnPrefs.glow&&warnPrefs.frames&&level>0);
}
const level=(v,a,b)=>!v174Valid(v)?0:v>=b?2:v>=a?1:0;
function v177Storage(sample,now=Date.now()){
 const age=now-Date.parse(sample?.storage_checked||''),s=sample?.storage;
 if(!Number.isFinite(age)||age<0||age>90000||!s||!v174Valid(s.total)||s.total<=0)return null;
 if(!s.complete)return {total:s.total,kind:s.kind==='SSD'?'SSD':'Datenträger',complete:false,smart:s.smart};
 if(![s.used,s.available,s.reserved,s.root_percent,s.pool_percent].every(v174Valid)||[s.used,s.available,s.reserved].some(x=>x<0)||s.used+s.available+s.reserved!==s.total||[s.root_percent,s.pool_percent].some(x=>x<0||x>100))return null;
 return {...s,kind:s.kind==='SSD'?'SSD':'Datenträger',percent:s.used/s.total*100};
}
function v177Capacity(n){return v176MB(n)}
function v177Metric(label,detail,pct,color,foot,iconName=label.toLowerCase()){
 const e=document.createElement('div');e.className='v177Metric';
 const value=v174Span(v175Percent(pct),color);value.classList.add('v177Big');
 const row=v175Row(label,detail);if(warnPrefs.icons){row.firstChild.classList.add('v179MetricLabel');row.firstChild.prepend(v174Icon(iconName));}
 e.append(row,value,v175Bar(pct,color));if(foot)e.append(v174Line(foot));return e;
}
// GPU-Zeilen sind nur bei erkannter Hardware bzw. vorhandener Telemetrie sichtbar.
function v194Gpu(d,sample=lastPing,now=Date.now()){
 const age=now-Date.parse(sample?.gpu_checked||''),fresh=Number.isFinite(age)&&age>=0&&age<=90000;
 const g=fresh&&sample?.gpu&&typeof sample.gpu==='object'?sample.gpu:null;
 const valid=(v,max)=>v174Valid(v)&&v>=0&&v<=max;
 // Bei mehreren GPUs keine Werte unterschiedlicher Geräte zu einem Gerät mischen.
 const fallback=!g||g.count===1;
 const temp=valid(g?.temp,160)&&g.temp>0?g.temp:fallback&&valid(d.gpu_temp,160)&&d.gpu_temp>0?d.gpu_temp:null;
 const util=valid(g?.util,100)?g.util:fallback&&valid(d.gpu_util_percent,100)?d.gpu_util_percent:null;
 if(!g&&temp===null&&util===null)return null;
 const details=[g?.model,g?.driver?'Treiber: '+g.driver:null,
   valid(g?.fan_rpm,50000)?'Lüfter: '+Math.round(g.fan_rpm)+' RPM':null,
   valid(g?.fan_percent,100)?'Lüftersteuerung: '+v175Percent(g.fan_percent):null,
   valid(g?.vram_used,1e15)&&valid(g?.vram_total,1e15)&&g.vram_total>0?'VRAM: '+v174Bytes(g.vram_used)+' / '+v174Bytes(g.vram_total):null,
   valid(g?.power_w,2000)?'Leistung: '+g.power_w.toLocaleString('de-DE',{maximumFractionDigits:1})+' W':null].filter(Boolean).join(' · ');
 return {temp,util,details};
}
function v194Smart(s){
 const h=s?.smart;
 const remaining=v174Valid(h?.remaining)&&h.remaining>=0&&h.remaining<=100?h.remaining:null;
 const bad=h?.passed===false,good=h?.passed===true;
 return {remaining,bad,good,label:bad?'Fehler':good?'OK':'n/v',color:bad?vp.red:good?vp.green:vp.muted,
   lifeColor:remaining===null?vp.muted:remaining<=10?vp.red:remaining<=20?vp.amber:vp.green};
}
function v177RenderCompute(d){
 const card=document.getElementById('cpu')?.closest('.card');if(!card)return;const heading=card.querySelector('.label');if(heading){heading.replaceChildren();heading.hidden=true;}
 card.classList.add('v177Compute');
 const load=cpuLoadV197(d),cc=v174Color(load.active,usageStops()),rc=v174Color(d.ram_percent,usageStops(70,90));
 v175Set('cpu',v175Percent(load.total),cc);
 const top=document.createElement('div');top.className='v177Metrics';
 const gpu=v194Gpu(d),cpuMetric=v177Metric(load.paired?'CPU + I/O':'CPU',v174Valid(d.cpu_freq)?(d.cpu_freq/1000).toLocaleString('de-DE',{minimumFractionDigits:1,maximumFractionDigits:1})+' GHz':'n/v',load.total,cc,'','cpu');
 if(load.paired){
  const bar=cpuMetric.children[2];bar.classList.add('v197CpuBar');
  const segment=(pct,color)=>{const e=document.createElement('span');e.style.width=pct+'%';e.style.background=color;return e};
  bar.replaceChildren(segment(load.active,'#60A5FA'),segment(Math.min(load.wait,100-load.active),'#A78BFA'));
  const detail=document.createElement('div');detail.className='v197CpuDetail';
  detail.append(v174Span('CPU: '+v175Percent(load.active),'#60A5FA'),v174Span('I/O: '+v175Percent(load.wait),'#A78BFA'));
  cpuMetric.append(detail);
  cpuMetric.title=(d.cpu_sample_v197==='live'?'Live-Messintervall':'Collector-Messintervall')+' · CPU aktiv: '+v175Percent(load.active)+' · I/O-Wartezeit: '+v175Percent(load.wait);
 }
 top.append(cpuMetric,v177Metric('RAM',v174Bytes(d.ram_total),d.ram_percent,rc,'Belegt: '+v174Bytes(d.ram_used)));
 const temps=document.createElement('div');temps.className='v177Temps';
 for(const [name,value,stops] of [['CPU',d.cpu_temp,tempStops()],['Board',d.board_temp,tempStops()],['SSD',d.drive_temp,tempStops(50,70)]]){
 const t=document.createElement('div'),tempValue=v174Span(v174Temp(value),v174Color(value,stops));tempValue.classList.add('v194TempValue');t.append(v174Span(name),tempValue);
 temps.append(t)}
 if(gpu){
  temps.classList.add('v194WithGpu');
  const g=document.createElement('div');g.className='v194GpuTemp';g.title=gpu.details;
  g.append(v174Span('GPU'),v174Span(v174Temp(gpu.temp),v174Color(gpu.temp,tempStops(75,90))));
  const meter=document.createElement('div');meter.className='v194GpuUsage';meter.title=['GPU-Auslastung: '+v175Percent(gpu.util),gpu.details].filter(Boolean).join(' · ');
  const color=v174Valid(gpu.util)?vp.white:vp.muted;
  const util=v174Span(v175Percent(gpu.util),color);util.classList.add('v194GpuValue');util.setAttribute('aria-label','GPU-Auslastung: '+v175Percent(gpu.util));
  meter.append(util,v175Bar(gpu.util,color));
  temps.append(g,meter)
 }
 v174Sub('cpuSub',top,temps);
 v174Frame(card,Math.max(level(d.cpu_percent,55,80),level(d.ram_percent,70,90),level(d.cpu_temp,50,76),level(d.board_temp,50,76),level(d.drive_temp,50,70),level(gpu?.temp,75,90)));
}
function v177RenderStorage(){
 const s=v177Storage(lastPing),card=v174Card('ram',(s?.kind||'SSD')+'-Speicher','disk',v177Capacity(s?.total));if(!card)return;
 card.classList.add('v177StorageCard');
 const color=v174Color(s?.percent,usageStops());
 v175Set('ram',v175Percent(s?.percent),color);
 const smart=v194Smart(s),healthRows=s?.kind==='SSD'?[v175Row('SMART-Gesundheit',smart.label,smart.color),v175Row('SSD-Lebensdauer',v175Percent(smart.remaining),smart.lifeColor)]:[];
 const healthLevel=smart.bad||smart.remaining!==null&&smart.remaining<=10?2:smart.remaining!==null&&smart.remaining<=20?1:0;
 if(!s?.complete){v174Sub('ramSub',v174Line('Physische Belegung nicht verfügbar'),...healthRows);v174Frame(card,healthLevel);return}
 const rootColor=v174Color(s.root_percent,usageStops()),poolColor=v174Color(s.pool_percent,usageStops());
 const capacityLevel=Math.max(level(s.percent,55,80),level(s.root_percent,55,80),level(s.pool_percent,55,80));
 const reasons=[['SSD-Belegung',s.percent],['Systempartition',s.root_percent],['VM / LXC Speicher',s.pool_percent]].filter(([,v])=>v>=80).map(([name])=>name);
 v174Sub('ramSub',v175Bar(s.percent,color),v175Row('Belegt',v176MB(s.used)),v175Row('Verfügbar',v176MB(s.available)),v175Row('Reserviert / Sonstiges',v176MB(s.reserved)),v175Row('Systempartition',v175Percent(s.root_percent),rootColor),v175Bar(s.root_percent,rootColor),v175Row('VM / LXC Speicher',v175Percent(s.pool_percent),poolColor),v175Bar(s.pool_percent,poolColor),...healthRows,...(reasons.length?[v174Line('Kapazitätswarnung: '+reasons.join(', '),vp.red)]:[]));
 v174Frame(card,Math.max(capacityLevel,healthLevel));
}
function renderMetrics(d){
 v175Observer?.disconnect();try{
 v177RenderCompute(d);v176RenderSecurity();v177RenderStorage();
 const guests=v174Card('guests','VM / LXC','server');
 const valid=[d.vm_running,d.vm_total,d.ct_running,d.ct_total].every(v174Valid);
 if(valid){const a=d.vm_running+d.ct_running,total=d.vm_total+d.ct_total,vm=d.vm_running===d.vm_total,ct=d.ct_running===d.ct_total;const e=document.getElementById('guests');e.classList.remove('v174Guests');v175Set('guests',a+' Aktiv',a===total?vp.green:a===0?vp.red:vp.yellow);v174Sub('guestSub',v175Row('Virtuelle Maschinen',d.vm_running+'/'+d.vm_total,vm?vp.green:vp.red),v175Bar(v175Ratio(d.vm_running,d.vm_total),vp.green,vp.red),v175Row('LXC-Container',d.ct_running+'/'+d.ct_total,ct?vp.green:vp.red),v175Bar(v175Ratio(d.ct_running,d.ct_total),vp.green,vp.red));v174Frame(guests,a===total?0:a===0?2:1)}
 const pi=v174Card('piholeBlockedPct','Pi-hole','shield',v174Valid(d.pihole_queries_total)?'Daten verfügbar':'n/v'),pct=d.pihole_blocked_percent,pc=v174Color(pct,[[50,vp.white],[60,vp.red]]),number=v=>v174Valid(v)?v.toLocaleString('de-DE'):'n/v';v175Set('piholeBlockedPct',v175Percent(pct),pc);v174Sub('piholeBlockedSub',v175Bar(pct,pc),v175Row('Anfragen',number(d.pihole_queries_total)),v175Row('Blockiert',number(d.pihole_queries_blocked),pc),v175Row('Zugelassen',v174Valid(d.pihole_queries_total)&&v174Valid(d.pihole_queries_blocked)?number(Math.max(0,d.pihole_queries_total-d.pihole_queries_blocked)):'n/v',vp.green));v174Frame(pi,level(pct,60,60));
 v174Card('net','Netzwerk','net');renderNetPairV192(d);renderPing();
 v175PowerGraph(d);v175RenderUps();evaluateWarnings(d);
 }finally{v175Watch()}
}
// V192: Download und Upload gleich groß nebeneinander, je mit Beschriftung und Balken.
function renderNetPairV192(d){
 const e=document.getElementById('net');if(!e)return;
 const cells=[['↓ Download',v175NetRate(d.net_rx_bps),vp.white,v175Ratio(d.net_rx_bps,Number(warnPrefs.netDown)*125000),vp.green],
  ['↑ Upload',v175NetRate(d.net_tx_bps),'#60A5FA',v175Ratio(d.net_tx_bps,Number(warnPrefs.netUp)*125000),'#60A5FA']];
 e.classList.add('v174Color','v192NetPair');e.style.color='';
 e.classList.toggle('v192NetLong',cells.some(c=>c[1].length>11));
 e.replaceChildren(...cells.map(([label,rate,color,ratio,barColor])=>{
  const cell=document.createElement('div');cell.className='v192NetCell';
  const l=document.createElement('span');l.className='v192NetLabel';l.textContent=label;
  const v=document.createElement('span');v.className='v192NetRate';v.textContent=rate;v.style.color=color;
  cell.append(l,v,v175Bar(ratio,barColor));return cell;
 }));
 v174Sub('netSub');
}
// V193: Alle Ping-Ziele untereinander, je mit aktuellem Wert und automatisch
// skaliertem Verlaufsgraphen (30 Minuten). Verlauf kommt vom Server (ping JSON
// "history"); fehlt er (ältere Ping-Dienste), wird er im Browser mitgeschrieben.
const PING_NAMES_V193=['Google','Quad9','Cloudflare'];
const pingLocalV193={ts:[],Google:[],Quad9:[],Cloudflare:[]};let pingLastCheckedV193='';
function pingRecordV193(){
 if(!lastPing||!lastPing.checked||lastPing.checked===pingLastCheckedV193)return;
 pingLastCheckedV193=lastPing.checked;
 const t=Math.round(Date.parse(lastPing.checked)/1000);if(!Number.isFinite(t))return;
 pingLocalV193.ts.push(t);PING_NAMES_V193.forEach(n=>pingLocalV193[n].push(v174Valid(lastPing.targets?.[n])?lastPing.targets[n]:null));
 while(pingLocalV193.ts.length&&pingLocalV193.ts[0]<t-1800){pingLocalV193.ts.shift();PING_NAMES_V193.forEach(n=>pingLocalV193[n].shift())}
}
function pingHistoryV193(){const h=lastPing&&lastPing.history;return h&&Array.isArray(h.ts)&&h.ts.length>1?h:pingLocalV193}
function pingSparkV193(canvas,ts,values,color){
 const r=canvas.getBoundingClientRect(),dpr=Math.max(1,window.devicePixelRatio||1),w=Math.max(10,r.width),h=Math.max(10,r.height);
 canvas.width=Math.round(w*dpr);canvas.height=Math.round(h*dpr);
 const x=canvas.getContext('2d');x.setTransform(dpr,0,0,dpr,0,0);x.clearRect(0,0,w,h);
 const pts=values.map((v,i)=>[ts[i],v]).filter(([t])=>Number.isFinite(t));
 const ok=pts.filter(([,v])=>v174Valid(v)).map(([,v])=>v);
 if(pts.length<2||!ok.length)return null;
 const lo=Math.min(...ok),hi=Math.max(...ok),pad=Math.max(1,(hi-lo)*0.15),min=Math.max(0,lo-pad),max=hi+pad;
 const t0=pts[0][0],span=Math.max(1,pts[pts.length-1][0]-t0);
 const X=t=>1+(t-t0)/span*(w-2),Y=v=>h-2-(v-min)/(max-min||1)*(h-4);
 x.strokeStyle='rgba(146,164,188,.18)';x.lineWidth=1;x.beginPath();x.moveTo(0,h-.5);x.lineTo(w,h-.5);x.stroke();
 x.strokeStyle=color;x.lineWidth=1.6;x.lineJoin='round';x.beginPath();let on=false;
 for(const [t,v] of pts){if(!v174Valid(v)){on=false;continue}const px=X(t),py=Y(v);on?x.lineTo(px,py):x.moveTo(px,py);on=true}
 x.stroke();
 x.fillStyle=vp.red;for(const [t,v] of pts)if(v===null)x.fillRect(X(t)-1,h-4,2,4);
 const avg=ok.reduce((a,b)=>a+b,0)/ok.length,lost=pts.length-ok.length;
 return {avg,lo,hi,lost,minutes:Math.round(span/60)};
}
function renderPing(){
 const e=document.getElementById('netSub');if(!e)return;
 pingRecordV193();
 let box=document.getElementById('v174Ping');
 if(box&&!box.classList.contains('v193Ping')){box.remove();box=null}
 if(!box){box=document.createElement('div');box.id='v174Ping';box.className='v193Ping';e.append(box)}
 else if(box.parentElement!==e)e.append(box);
 if(!warnPrefs.ping){box.hidden=true;return}box.hidden=false;
 const providers=Array.isArray(warnPrefs.providers)?warnPrefs.providers.filter(x=>PING_NAMES_V193.includes(x)):warnDefaults.providers;
 if(!providers.length){box.replaceChildren(v174Line('Ping: keine Ziele'));return}
 const now=Date.now(),fresh=lastPing&&now-Date.parse(lastPing.checked)<35000,hist=pingHistoryV193();
 const key=providers.join();
 if(box.dataset.v193!==key){
  box.dataset.v193=key;
  box.replaceChildren(...providers.map(name=>{
   const row=document.createElement('div');row.className='v193PingRow';row.dataset.ping=name;
   const n=document.createElement('span');n.className='v193PingName';n.textContent=name;
   const v=document.createElement('span');v.className='v193PingValue';
   const c=document.createElement('canvas');c.className='v193PingSpark';c.setAttribute('aria-hidden','true');
   row.append(n,v,c);return row;
  }));
 }
 for(const row of box.querySelectorAll('.v193PingRow')){
  const name=row.dataset.ping,v=fresh?lastPing.targets?.[name]:undefined;
  const color=!warnPrefs.pingColors?vp.white:v===null?vp.red:v174Valid(v)?v174Color(v,pingStops):'#92a4bc';
  const valueEl=row.querySelector('.v193PingValue');
  valueEl.textContent=v174Valid(v)?Math.round(v)+' ms':v===null?'Timeout':'n/v';valueEl.style.color=color;
  const stats=pingSparkV193(row.querySelector('canvas'),hist.ts||[],hist[name]||[],v174Valid(v)?color:'#60A5FA');
  row.title=stats?`${name}: Ø ${Math.round(stats.avg)} ms · min ${Math.round(stats.lo)} · max ${Math.round(stats.hi)} ms · letzte ${stats.minutes} Min.`+(stats.lost?` · ${stats.lost}× Timeout`:''):`${name}: noch kein Verlauf`;
 }
}
async function fetchPing(){try{const r=await fetch('/dashboard-ping-v174.json',{cache:'no-store'});if(!r.ok)throw Error();lastPing=await r.json()}catch{lastPing=null}v175Observer?.disconnect();try{renderPing();v176RenderSecurity();v177RenderStorage();if(lastMetrics){v177RenderCompute(lastMetrics);if(Date.now()-lastMetricsAt<45000)v175PowerGraph(lastMetrics)}}finally{v175Watch()}if(lastMetrics)evaluateWarnings(lastMetrics);refreshTabTitle()}
// V191: Browser drosseln Zeitgeber in Hintergrund-Tabs (Chrome nach 5 Minuten auf
// 1x pro Minute) oder frieren den Tab ein. Daten gelten erst als veraltet, wenn sie
// im sichtbaren Tab älter als 45 s bzw. im Hintergrund älter als 3 Minuten sind;
// nach der Rückkehr in den Tab gibt es 20 s Zeit für die sofortige Aktualisierung.
let resumeAtV191=Date.now();
// V195: use the API's clock, never renew the age of an old measurement.
function metricsAgeV195(data,now=Date.now()){
 const ts=data?.ts;
 if(typeof ts!=='number'||!Number.isFinite(ts))return Infinity;
 const age=(typeof data.age_s==='number'&&Number.isFinite(data.age_s))?data.age_s:(now/1000-ts);
 return Number.isFinite(age)&&age>=0?age*1000:Infinity;
}
function renderFreshnessV195(now=Date.now()){
 const state=document.getElementById('state'),dot=document.getElementById('dot');
 if(!state||!dot||!lastMetrics)return;
 const age=now-lastMetricsAt;
 if(age>45000||lastMetrics.fresh===false){
  state.textContent='VERALTET';state.title='Letzte Messung: '+(Number.isFinite(age)?Math.round(age/1000)+' s':'Zeitstempel ungueltig');
  dot.style.background='#FFB020';dot.style.boxShadow='0 0 14px #FFB020';
 }else{state.title='Messdaten: '+Math.max(0,Math.round(age/1000))+' s alt'}
}
function metricsStaleV191(now){
 const hidden=typeof document!=='undefined'&&document.hidden===true;
 return (lastMetrics?.fresh===false||now-lastMetricsAt>(hidden?180000:45000))&&now-resumeAtV191>20000;
}
function evaluateWarnings(d){
 const now=Date.now(),checks=[['CPU-Auslastung',d.cpu_percent,80,60],['I/O-Wartezeit',cpuLoadV197(d).wait,80,120],['RAM-Auslastung',d.ram_percent,90,60],['CPU-Temperatur',d.cpu_temp,76,10],['Board-Temperatur',d.board_temp,76,10],['SSD-Temperatur',d.drive_temp,70,10],['Systempartition',d.root_percent,80,30],['SSD-Belegung',v177Storage(lastPing)?.percent,80,30],['VM / LXC Speicher',v177Storage(lastPing)?.pool_percent,80,30],['Pi-hole-Blockrate',d.pihole_blocked_percent,60,30]];
 const smart=v194Smart(v177Storage(lastPing));
 if(smart.bad)checks.push(['SSD SMART-Gesundheit',1,1,0]);
 if(smart.remaining!==null)checks.push(['SSD-Verschleiß',100-smart.remaining,90,30]);
 const gpu=v194Gpu(d);if(gpu)checks.push(['GPU-Temperatur',gpu.temp,90,10]);
 if([d.vm_running,d.vm_total,d.ct_running,d.ct_total].every(v174Valid))checks.push(['VM / LXC offline',d.vm_total+d.ct_total-d.vm_running-d.ct_running,1,30]);
 if(lastPing&&now-Date.parse(lastPing.checked)<35000&&lastPing.targets)checks.push(['Internet-Ping',Object.values(lastPing.targets).length===3&&Object.values(lastPing.targets).every(v=>v===null)?1:0,1,30]);
 if(metricsStaleV191(now)){for(const name of activeWarnings.keys())if(name!=='Messdaten veraltet')activeWarnings.delete(name);checks.length=0;checks.push(['Messdaten veraltet',1,1,0])}else{activeWarnings.delete('Messdaten veraltet')}
 for(const [name,v,limit,delay] of checks){const bad=v174Valid(v)&&v>=limit;let w=activeWarnings.get(name);if(!bad){if(w?.confirmed){warningHistory.unshift({name,at:new Date().toISOString(),event:'Behoben'});saveLocal('dashboard.warningHistoryV174',warningHistory=warningHistory.slice(0,50))}activeWarnings.delete(name);continue}if(!w){w={since:now,confirmed:false,heard:false};activeWarnings.set(name,w)}if(!w.confirmed&&now-w.since>=delay*1000){w.confirmed=true;warningHistory.unshift({name,at:new Date().toISOString(),event:'Aktiv'});saveLocal('dashboard.warningHistoryV174',warningHistory=warningHistory.slice(0,50))}}
 const confirmed=[...activeWarnings].filter(([n,w])=>w.confirmed);renderSystemStatus(confirmed);if(confirmed.some(([n,w])=>!w.heard)&&!isSnoozed()&&warnPrefs.sound&&playAlarm())confirmed.forEach(([n,w])=>w.heard=true);
}
function stopAlarm(){for(const n of alarmNodes){try{n.stop()}catch{}}alarmNodes=[];alarmBusy=0}
function unlockAlarm(){try{const A=window.AudioContext||window.webkitAudioContext;if(!A)return;if(!alarmContext)alarmContext=new A();if(alarmContext.state!=='running')alarmContext.resume().catch(()=>{})}catch{}}
function playAlarm(){
 if(!alarmContext||alarmContext.state!=='running'||alarmContext.currentTime<alarmBusy||window.__dashboardUpdateAudioBusy?.())return false;
 const c=alarmContext,t=c.currentTime+.02;alarmBusy=t+2.5;
 for(const [offset,hz] of [[0,440],[.55,554.37],[1.1,659.25]]){const o=c.createOscillator(),g=c.createGain();o.frequency.value=hz;o.type='sine';g.gain.setValueAtTime(.0001,t+offset);g.gain.exponentialRampToValueAtTime(Math.max(.0002,.12*Math.max(0,Math.min(100,Number(warnPrefs.volume)||0))/100),t+offset+.05);g.gain.exponentialRampToValueAtTime(.0001,t+offset+1.2);o.connect(g);g.connect(c.destination);o.start(t+offset);o.stop(t+offset+1.25);alarmNodes.push(o);o.onended=()=>{o.disconnect();g.disconnect();alarmNodes=alarmNodes.filter(n=>n!==o)}}return true;
}
window.__dashboardWarningAudioBusy=()=>!!alarmContext&&alarmContext.currentTime<alarmBusy;
document.addEventListener('pointerdown',unlockAlarm);document.addEventListener('keydown',unlockAlarm);
function isSnoozed(){return snooze?.permanent===true||Number(snooze?.until)>Date.now()}
function setSnooze(minutes){snooze=minutes===0?null:minutes===-1?{permanent:true}:{until:Date.now()+minutes*60000,duration:minutes*60000};saveLocal(snoozeKey,snooze);if(isSnoozed())stopAlarm();else activeWarnings.forEach(w=>w.heard=false);renderSnooze()}
function installSnooze(){
 if(document.getElementById('v174Snooze'))return;
 const wrap=document.createElement('div');wrap.id='v174Snooze';wrap.innerHTML='<div class="v174SnoozeMenu" hidden><strong>Systemwarntöne</strong><div data-snooze-options></div></div><button type="button" class="v174SnoozeButton" aria-label="Systemwarntöne schlummern" aria-expanded="false"><span data-snooze-time></span><span class="v174Z" hidden><i>z</i><i>Z</i><i>Z</i></span><span class="v174Bell"></span></button>';
 const menu=wrap.querySelector('.v174SnoozeMenu'),button=wrap.querySelector('button');
 for(const [n,label] of [[5,'5 Minuten'],[10,'10 Minuten'],[30,'30 Minuten'],[60,'60 Minuten'],[-1,'Dauerhaft deaktivieren'],[0,'Warntöne aktivieren']]){const b=document.createElement('button');b.type='button';b.textContent=label;b.addEventListener('click',()=>{setSnooze(n);menu.hidden=true;button.setAttribute('aria-expanded','false')});wrap.querySelector('[data-snooze-options]').append(b)}
 button.addEventListener('click',()=>{menu.hidden=!menu.hidden;button.setAttribute('aria-expanded',String(!menu.hidden))});document.body.append(wrap);
}
function renderSnooze(){
 installSnooze();const wrap=document.getElementById('v174Snooze'),now=Date.now();if(snooze&&!snooze.permanent&&snooze.until<=now){snooze=null;saveLocal(snoozeKey,null);activeWarnings.forEach(w=>w.heard=false)}
 const timed=isSnoozed()&&!snooze.permanent,permanent=snooze?.permanent===true,remaining=timed?Math.max(0,snooze.until-now):0,ratio=timed?remaining/snooze.duration:0;
 const color=timed?v174Color(100-ratio*100,[[0,vp.amber],[25,vp.yellow],[50,vp.green],[75,'#22D3EE'],[85,vp.blue],[100,vp.blue]]):permanent||!warnPrefs.sound?vp.red:vp.green;
 wrap.style.setProperty('--snooze-color',color);wrap.style.setProperty('--snooze-progress',Math.max(0,Math.min(1,ratio))*360+'deg');
 const seconds=Math.ceil(remaining/1000);wrap.querySelector('[data-snooze-time]').textContent=timed?String(Math.floor(seconds/60)).padStart(2,'0')+':'+String(seconds%60).padStart(2,'0'):permanent?'Stumm':'';
 wrap.querySelector('.v174Z').hidden=!timed;const bell=wrap.querySelector('.v174Bell');bell.classList.toggle('timed',timed);const state=timed||permanent||!warnPrefs.sound?'off':'bell';if(bell.dataset.state!==state){bell.dataset.state=state;bell.replaceChildren(v174Icon(state))}
}
function renderSystemStatus(confirmed){
 const host=document.querySelector('.toolbarCenter');if(!host)return;
 let b=document.getElementById('v174SystemStatus');if(!b){b=document.createElement('button');b.type='button';b.id='v174SystemStatus';b.addEventListener('click',()=>{const p=document.getElementById('v174WarningList');if(p)p.hidden=!p.hidden});host.append(b)}
 b.replaceChildren(v174Icon(confirmed.length?'alert':'shield'),v174Span(confirmed.length?confirmed.length+' Kritisch':'System OK'));b.style.color=confirmed.length?vp.red:vp.green;
 let list=document.getElementById('v174WarningList');if(!list){list=document.createElement('aside');list.id='v174WarningList';list.hidden=true;document.body.append(list)}list.replaceChildren(v174Line('Systemwarnungen'));for(const [name,w] of confirmed)list.append(v174Line(name+' · seit '+v176HostDate(w.since,undefined,true),vp.red));if(!confirmed.length)list.append(v174Line('Keine bestätigten kritischen Warnungen',vp.green));
}
function installWarningSettings(){
 if(document.getElementById('v174WarningSettings'))return;
 const anchor=document.getElementById('settingsSave')?.closest('.modalButtons');if(!anchor)return;
 const panel=document.createElement('section');panel.id='v174WarningSettings';panel.className='browserTabSettings';
 panel.innerHTML='<h3>Systemwarnungen und Ping</h3><div data-v174-options></div><label>Lautstärke System Alert <input type="range" min="0" max="100" step="1" data-v174-volume><span data-v174-volume-label></span></label><label>Ping-Wechsel <select data-v174-interval><option>5</option><option>10</option><option>15</option><option>20</option><option>30</option><option>60</option></select> Sekunden</label><div data-v174-providers></div><button type="button" data-v174-test>Systemwarnton testen</button><details><summary>Warnungshistorie (Browser)</summary><div data-v174-history></div></details>';
 const opts=panel.querySelector('[data-v174-options]');for(const [key,label] of [['sound','Systemwarnton'],['frames','Dynamische Rahmen'],['icons','Kachel-Symbole'],['glow','Leuchteffekt'],['ping','Ping-Anzeige'],['pingColors','Ping-Farbverlauf'],['bars','Fortschrittsbalken']]){const l=document.createElement('label'),i=document.createElement('input');i.type='checkbox';i.checked=!!warnPrefs[key];i.addEventListener('change',()=>{warnPrefs[key]=i.checked;if(!warnPrefs.sound)stopAlarm();saveLocal(warnKey,warnPrefs);if(lastMetrics)renderMetrics(lastMetrics)});l.append(i,document.createTextNode(label));opts.append(l)}
 const vol=panel.querySelector('[data-v174-volume]'),vl=panel.querySelector('[data-v174-volume-label]');vol.value=warnPrefs.volume;vl.textContent=vol.value+' %';vol.addEventListener('input',()=>{warnPrefs.volume=Number(vol.value);vl.textContent=vol.value+' %';saveLocal(warnKey,warnPrefs)});
 const interval=panel.querySelector('[data-v174-interval]');interval.value=warnPrefs.pingInterval;interval.addEventListener('change',()=>{warnPrefs.pingInterval=Number(interval.value);saveLocal(warnKey,warnPrefs)});
 for(const name of warnDefaults.providers){const l=document.createElement('label'),i=document.createElement('input');i.type='checkbox';i.checked=warnPrefs.providers.includes(name);i.addEventListener('change',()=>{warnPrefs.providers=i.checked?[...new Set([...warnPrefs.providers,name])]:warnPrefs.providers.filter(n=>n!==name);saveLocal(warnKey,warnPrefs);renderPing()});l.append(i,document.createTextNode(name));panel.querySelector('[data-v174-providers]').append(l)}
 panel.querySelector('[data-v174-test]').addEventListener('click',()=>{unlockAlarm();if(!isSnoozed())playAlarm()});
 const h=panel.querySelector('[data-v174-history]');for(const w of warningHistory.slice(0,20))h.append(v174Line(w.event+' · '+w.name+' · '+v176HostDate(w.at)));
 const net=document.createElement('div');net.innerHTML='<label>Download-Maximum (Mbit/s, 0 = kein Balken) <input type="number" min="0" max="1000000" data-down></label><label>Upload-Maximum (Mbit/s, 0 = kein Balken) <input type="number" min="0" max="1000000" data-up></label><label>Netzwerkeinheit <select data-unit><option value="mb">MB/s</option><option value="mbit">Mbit/s</option></select></label>';for(const [sel,key] of [['[data-down]','netDown'],['[data-up]','netUp'],['[data-unit]','netUnit']]){const e=net.querySelector(sel);e.value=warnPrefs[key];e.addEventListener('change',()=>{warnPrefs[key]=key==='netUnit'?e.value:Math.max(0,Math.min(1000000,Number(e.value)||0));saveLocal(warnKey,warnPrefs);if(lastMetrics)renderMetrics(lastMetrics)})}panel.append(net);
 anchor.before(panel);
}
let v175Observer=null,v175Pending=false;
function v175Observe(){if(v175Observer||typeof MutationObserver!=='function')return;v175Observer=new MutationObserver(()=>{if(v175Pending)return;v175Pending=true;window.setTimeout(()=>{v175Pending=false;if(lastMetrics&&Date.now()-lastMetricsAt<45000)renderMetrics(lastMetrics)},0)});v175Watch()}
function v175Watch(){if(!v175Observer)return;for(const id of ['cpu','cpuSub','disk','diskSub','ram','ramSub','guests','guestSub','piholeBlockedPct','piholeBlockedSub','net','netSub','power','powerSub','upsValue','upsSub']){const e=document.getElementById(id);if(e)v175Observer.observe(e,{childList:true,characterData:true,subtree:true})}}
function v174Tick(){renderSnooze();installWarningSettings();v175Observe();if(lastMetrics){v175Observer?.disconnect();try{renderPing();v176RenderSecurity();v177RenderStorage()}finally{v175Watch()}evaluateWarnings(lastMetrics)}renderFreshnessV195()}
window.addEventListener('storage',e=>{if(e.key===snoozeKey){snooze=readLocal(snoozeKey,null);if(isSnoozed())stopAlarm();renderSnooze()}if(e.key===warnKey){warnPrefs={...warnDefaults,...readLocal(warnKey,{})};if(!warnPrefs.sound)stopAlarm()}});
window.setInterval(v174Tick,1000);window.setInterval(fetchPing,10000);
window.setTimeout(()=>{v174Tick();fetchPing()},0);

if(typeof upsPollTime==='function'){
 upsPollTime=function(value){return value?v176HostDate(value,undefined,true):null};
}
if(typeof getJSON==='function'){
  const originalGetJSON=getJSON;
  getJSON=async function(url,...args){
    const data=await originalGetJSON.call(this,url,...args);
    if(typeof url==='string'&&url.split('?')[0]==='/api/current'&&data&&typeof data==='object'){
      const now=Date.now(),age=metricsAgeV195(data,now);
      applyCpuMeasurementV197(data,age);
      lastMetrics=data;lastMetricsAt=now-age;
      tabMetrics=data;tabMetricsTime=lastMetricsAt;refreshTabTitle();
    }
    if(typeof url==='string'&&url.split('?')[0]==='/api/ups')v175Ups=data;
    return data;
  };
}
if(typeof current==='function'){
 const originalCurrent=current;
 current=async function(...args){try{return await originalCurrent.apply(this,args)}finally{if(lastMetrics&&Date.now()-lastMetricsAt<45000)renderMetrics(lastMetrics);renderFreshnessV195()}};
}
// V191: Messdaten auch im Hintergrund-Tab aktuell halten. Ein Web-Worker gibt alle
// 15 s den Takt vor (Worker-Zeitgeber werden nicht wie Tab-Zeitgeber gedrosselt);
// bei Rückkehr in den Tab wird sofort neu geladen.
let refreshWorkerV191=null,refreshTicksV191=0;
function refreshNowV191(withHistory){
 try{if(typeof current==='function')Promise.resolve(current()).catch(()=>{})}catch{}
 if(withHistory){try{if(typeof history==='function')Promise.resolve(history()).catch(()=>{})}catch{}}
}
function startRefreshWorkerV191(){
 if(refreshWorkerV191||typeof Worker!=='function'||typeof Blob!=='function'||typeof URL==='undefined')return;
 try{
  const url=URL.createObjectURL(new Blob(['setInterval(function(){postMessage(1)},15000);'],{type:'text/javascript'}));
  refreshWorkerV191=new Worker(url);
  refreshWorkerV191.onmessage=()=>{if(!document.hidden)return;refreshTicksV191++;refreshNowV191(refreshTicksV191%4===0)};
  refreshWorkerV191.onerror=()=>{try{refreshWorkerV191.terminate()}catch{}refreshWorkerV191=null};
 }catch{refreshWorkerV191=null}
}
function resumeV191(){if(document.hidden)return;resumeAtV191=Date.now();refreshNowV191(true)}
if(typeof document!=='undefined'&&typeof document.addEventListener==='function'){
 document.addEventListener('visibilitychange',resumeV191);
 document.addEventListener('resume',()=>{resumeAtV191=Date.now();refreshNowV191(true)});
 window.addEventListener('pageshow',resumeV191);
 startRefreshWorkerV191();
}
function installTabSettings(){
  if(document.getElementById('browserTabSettings'))return;
  const anchor=document.getElementById('settingsSave')?.closest('.modalButtons');
  if(!anchor)return;
  const panel=document.createElement('section');
  panel.id='browserTabSettings';
  panel.className='browserTabSettings';
  const checks=(mode,title)=>'<fieldset><legend>'+title+'</legend>'+tabFields.map(([key,label])=>'<label><input type="checkbox" data-tab-mode="'+mode+'" value="'+key+'"> '+label+'</label>').join('')+'</fieldset>';
  const options=values=>values.map(v=>'<option value="'+v+'">'+v+' Sekunden</option>').join('');
  panel.innerHTML='<h3>Browser-Tab-Anzeige</h3><p>Individuell für diesen Browser. CPU und RAM erscheinen gemeinsam, wenn beide ausgewählt sind.</p><div class="browserTabChoices">'+checks('active','Aktiver Tab')+checks('inactive','Inaktiver Tab')+'</div><label>Wechselintervall <select data-tab-setting="interval">'+options([3,5,10,15,30])+'</select></label><label><input type="checkbox" data-tab-setting="update"> Update-Hinweise priorisieren (auch im aktiven Tab)</label><label>Update-Wechselintervall <select data-tab-setting="updateInterval">'+options([2,3,5,10])+'</select></label><div class="browserTabActions"><button type="button" data-tab-reset>Standard wiederherstellen</button><span role="status" data-tab-message></span></div>';
  anchor.before(panel);
  function sync(){
    panel.querySelectorAll('[data-tab-mode]').forEach(el=>{el.checked=tabSettings[el.dataset.tabMode].includes(el.value)});
    panel.querySelectorAll('[data-tab-setting]').forEach(el=>{const v=tabSettings[el.dataset.tabSetting];if(el.type==='checkbox')el.checked=v;else el.value=String(v)});
  }
  function save(){
    const msg=panel.querySelector('[data-tab-message]');
    try{localStorage.setItem(tabStorageKey,JSON.stringify(tabSettings));msg.textContent='Gespeichert.'}
    catch(e){msg.textContent='Nur für diese Sitzung gespeichert.'}
    sync();restartTabRotation();
  }
  panel.addEventListener('change',()=>{
    const next={...tabSettings};
    for(const mode of ['active','inactive'])next[mode]=Array.from(panel.querySelectorAll('[data-tab-mode="'+mode+'"]:checked'),el=>el.value);
    for(const key of ['interval','updateInterval'])next[key]=Number(panel.querySelector('[data-tab-setting="'+key+'"]').value);
    next.update=panel.querySelector('[data-tab-setting="update"]').checked;
    tabSettings=normalizeTabSettings(next);save();
  });
  panel.querySelector('[data-tab-reset]').addEventListener('click',()=>{tabSettings=normalizeTabSettings(null);save()});
  window.addEventListener('storage',e=>{if(e.key===tabStorageKey||e.key===null){tabSettings=readTabSettings();sync();restartTabRotation()}});
  sync();
}
document.addEventListener('visibilitychange',restartTabRotation);
if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',installTabSettings,{once:true});
else installTabSettings();
restartTabRotation();

function brandImageHasVisiblePixels(img){
  try{
    const max=64;
    const ratio=Math.min(max/img.naturalWidth,max/img.naturalHeight,1);
    const w=Math.max(1,Math.round(img.naturalWidth*ratio));
    const h=Math.max(1,Math.round(img.naturalHeight*ratio));
    const c=document.createElement('canvas');
    c.width=w;c.height=h;
    const x=c.getContext('2d',{willReadFrequently:true});
    if(!x)return false;
    x.clearRect(0,0,w,h);
    x.drawImage(img,0,0,w,h);
    const data=x.getImageData(0,0,w,h).data;
    for(let i=3;i<data.length;i+=4){
      if(data[i]>8)return true;
    }
  }catch(e){
    return false;
  }
  return false;
}

function toggleBrandMenu(){
  const nav=document.getElementById('sideNav');
  if(!nav)return;
  if(nav.classList.contains('show')){
    if(typeof closeNav==='function')closeNav();
  }else{
    if(typeof openNav==='function')openNav();
  }
}

const brandMenuConfigured=new WeakMap();
function configureBrandMenu(button,settings,force=false){
  if(!button)return;
  const text=String(settings?.logo_text||'DASHBOARD').trim()||'DASHBOARD';
  if(!force&&brandMenuConfigured.get(button)===text&&button.querySelector('#randMenuLogo'))return;
  brandMenuConfigured.set(button,text);

  button.id='brandMenuToggle';
  button.classList.add('brandMenuToggle');
  button.removeAttribute('onclick');
  button.onclick=toggleBrandMenu;
  button.setAttribute('aria-label','Menü öffnen oder schließen');
  button.innerHTML=
    '<span class="brandMenuHamburger" aria-hidden="true">☰</span>'
    +'<img class="randMenuLogo" id="randMenuLogo" alt="">'
    +'<span class="brandMenuText" id="brandMenuText"></span>';

  const label=document.getElementById('brandMenuText');
  if(label)label.textContent=text;

  const img=document.getElementById('randMenuLogo');
  if(!img)return;

  button.classList.remove('hasImage');
  img.onload=()=>{
    const visible=brandImageHasVisiblePixels(img);
    button.classList.toggle('hasImage',visible);
    img.alt=visible?text+' Logo':'';
  };
  img.onerror=()=>{
    button.classList.remove('hasImage');
    img.alt='';
  };
  img.src='/assets/logo.png?ts='+Date.now();
}

function preparePowerButton(button,label,symbol){
  if(button.querySelector('.brandPowerIcon svg'))return;
  const icon=document.createElement('span');
  icon.className='brandPowerIcon';
  icon.setAttribute('aria-hidden','true');
  const ns='http://www.w3.org/2000/svg';
  const svg=document.createElementNS(ns,'svg');
  for(const [k,v] of Object.entries({viewBox:'0 0 24 24',fill:'none',stroke:'currentColor','stroke-width':'2','stroke-linecap':'round','stroke-linejoin':'round',focusable:'false'}))svg.setAttribute(k,v);
  const paths=symbol==='power'?['M12 2v10','M6 5a9 9 0 1 0 12 0']:['M20 4v6h-6','M20 10a8 8 0 1 0 .1 5'];
  for(const d of paths){const path=document.createElementNS(ns,'path');path.setAttribute('d',d);svg.appendChild(path)}
  icon.appendChild(svg);
  const text=document.createElement('span');
  text.className='brandPowerLabel';
  text.textContent=label;
  button.setAttribute('aria-label',label);
  button.title=label;
  button.replaceChildren(icon,text);
}

function ensureBrandToolbarLayout(settings={},refreshLogo=false){
  const bar=document.querySelector('.toolbar');
  if(!bar)return;

  let shell=document.getElementById('dashboardFixedToolbar');
  if(!shell){
    shell=document.createElement('div');
    shell.id='dashboardFixedToolbar';
    document.body.prepend(shell);
  }
  if(bar.parentElement!==shell)shell.appendChild(bar);

  document.body.classList.add('dashboardToolbarFixed');
  document.body.classList.remove('dashboardToolbarFixed'+'V151');

  let left=document.getElementById('toolbarLeft');
  let center=document.getElementById('toolbarCenter');
  let right=document.getElementById('toolbarRight');

  if(!left){
    left=document.createElement('div');
    left.id='toolbarLeft';
    left.className='toolbarLeft';
  }
  if(!center){
    center=document.createElement('div');
    center.id='toolbarCenter';
    center.className='toolbarCenter';
  }
  if(!right){
    right=document.createElement('div');
    right.id='toolbarRight';
    right.className='toolbarRight';
  }

  const menu=bar.querySelector('.menuBtn')||document.getElementById('brandMenuToggle');
  const live=document.getElementById('state')?.closest('.live');
  const ups=document.getElementById('upsTopState');
  const reboot=bar.querySelector('.reboot');
  const shutdown=bar.querySelector('.danger');

  if(menu){configureBrandMenu(menu,settings,refreshLogo);left.appendChild(menu)}
  if(live)center.appendChild(live);
  if(ups)center.appendChild(ups);
  if(reboot){preparePowerButton(reboot,'Neustart','restart');right.appendChild(reboot);}
  if(shutdown){preparePowerButton(shutdown,'Herunterfahren','power');right.appendChild(shutdown);}

  [left,center,right].forEach(el=>bar.appendChild(el));
}

function applyBrandFavicon(settings){
  if(typeof ensureFaviconLink!=='function')return;
  const link=ensureFaviconLink();
  if(settings?.favicon_url){
    link.type='';
    link.href=settings.favicon_url;
    return;
  }
  link.type='image/png';
  link.href='/assets/favicon.png?ts='+Date.now();
}

function applyDashboardBranding(settings){
  settings=settings||{};
  const website=String(settings.website_name||'PVE Hardware Monitor').trim()||'PVE Hardware Monitor';
  tabName=website;
  window.dispatchEvent(new CustomEvent('dashboard-branding-ready',{detail:{website_name:website}}));
  refreshTabTitle();

  const h1=
    document.getElementById('websiteTitle')
    ||document.querySelector('.top .brand h1')
    ||document.querySelector('.brand h1');

  if(h1){
    h1.id='websiteTitle';
    h1.textContent=website;
  }

  applyBrandFavicon(settings);
  ensureBrandToolbarLayout(settings,true);
}

if(typeof applyUiSettings==='function'){
  const previousApplyUiSettings=applyUiSettings;
  applyUiSettings=function(settings){
    const result=previousApplyUiSettings(settings);
    window.__proxmoxUiSettings=settings||{};
    applyDashboardBranding(window.__proxmoxUiSettings);
    return result;
  };
}

if(typeof setUpsTopState==='function'){
  const previousSetUpsTopState=setUpsTopState;
  setUpsTopState=function(data){
    const result=previousSetUpsTopState(data);
    const text=document.getElementById('upsTopStateText');
    if(
      text&&data&&data.ok&&data.reachable
      &&String(data.power_source||'').toLowerCase()==='mains'
    ){
      text.textContent='USV Online';
    }
    ensureBrandToolbarLayout(window.__proxmoxUiSettings||{});
    return result;
  };
}

setTimeout(async()=>{
  let settings={};
  try{
    settings=await getJSON('/api/ui-settings');
  }catch(e){}
  window.__proxmoxUiSettings=settings||{};
  applyDashboardBranding(settings||{});
},0);


// System details belong at the bottom, not under the dashboard title.
function installSystemFooter(){
  const source=document.getElementById('hostinfo');
  if(!source || document.getElementById('proxmoxSystemFooter'))return;
  const footer=document.createElement('footer');
  footer.id='proxmoxSystemFooter';
  const details=document.createElement('div');
  details.className='proxmoxFooterDetails';
  const credit=document.createElement('div');
  credit.className='proxmoxFooterCredit';
  credit.append(document.createTextNode('Copyright © Technox1990 · '));
  const link=document.createElement('a');
  link.href='https://github.com/Technox90/homeatic';
  link.target='_blank';
  link.rel='noopener noreferrer';
  link.textContent='GitHub';
  credit.append(link);
  footer.append(details,credit);
  document.body.append(footer);
  source.classList.add('proxmoxHostInfoHidden');
  let version='Version unbekannt';
  const render=()=>{
    const parts=source.textContent.trim().split(/\s+·\s+/);
    details.textContent=[version,...(parts.length>1?parts.slice(1):[])].join(' · ');
  };
  render();
  if(window.MutationObserver){
    new MutationObserver(render).observe(source,{childList:true,characterData:true,subtree:true});
  }
  const refresh=async()=>{
    try{
      const response=await fetch('/installer-update-status.json',{cache:'no-store'});
      if(!response.ok)throw Error('status');
      const data=await response.json();
      setTabUpdateStatus(data);
      if(Number.isSafeInteger(data.local)&&data.local>0){
        version='Version '+data.local;
        render();
      }
    }catch(e){/* keep last confirmed local version */}
  };
  refresh();
  window.setInterval(refresh,60000);
}
if(document.readyState==='loading'){
  document.addEventListener('DOMContentLoaded',installSystemFooter,{once:true});
}else{
  installSystemFooter();
}

})();
