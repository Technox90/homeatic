set -Eeuo pipefail
conf=/etc/nginx/conf.d/pve-master-standard-web.conf
dir=/var/www/upper
page="$dir/index.html"
legacy=/var/www/nodezero-kuma-status
zone="${1:-$(timedatectl show -p Timezone --value)}"
[[ "$zone" =~ ^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)*$ && -f "/usr/share/zoneinfo/$zone" ]]
test -f "$conf"
curl -fsS --max-time 10 http://127.0.0.1:3001/ >/dev/null
nginx -t
install -d -m 0755 "$dir"
zone_tmp="$(mktemp "$dir/.timezone.XXXXXX")"
printf '{"timezone":"%s"}\n' "$zone" > "$zone_tmp"
chmod 0644 "$zone_tmp"
mv -f "$zone_tmp" "$dir/timezone.json"
# Copy only missing personal images on migration; never replace them.
for asset in logo.png favicon.png; do
    if [[ ! -e "$dir/$asset" && -f "$legacy/$asset" && ! -L "$legacy/$asset" ]]; then
        cp -n -- "$legacy/$asset" "$dir/$asset"
        chmod 0644 "$dir/$asset"
    fi
done
backup="$(mktemp -d /root/upper-backup.XXXXXX)"
cp -a "$conf" "$backup/nginx.conf"
if [[ -f "$page" ]]; then cp -a "$page" "$backup/index.html"; fi
tmp="$(mktemp "$dir/.index.XXXXXX")"
rollback() {
    cp -a "$backup/nginx.conf" "$conf"
    if [[ -f "$backup/index.html" ]]; then cp -a "$backup/index.html" "$page"; else rm -f "$page"; fi
    rm -f "$tmp"
    nginx -t && systemctl reload nginx || true
}
trap rollback ERR
cat > "$tmp" <<'KUMA_STATUS_HTML'
<!doctype html>
<html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Status & Antwortzeiten</title>
<link rel="icon" type="image/png" href="/upper/favicon.png">
<style>
:root{color-scheme:dark light;font:16px system-ui}body{max-width:1000px;margin:30px auto;padding:0 16px}header{display:flex;align-items:center;gap:12px;flex-wrap:wrap}input,button{font:inherit;padding:8px;border-radius:6px;border:1px solid #888}article{border:1px solid #8885;border-radius:12px;padding:16px;margin:12px 0}h2{font-size:1.2rem}h3{margin:0 0 12px}.stats{display:flex;gap:20px;flex-wrap:wrap}.stats span{display:block;font-size:.8rem;opacity:.75}.stats strong{font-size:1.2rem}.bars{display:flex;gap:3px;margin:12px 0;height:22px}.bars i{flex:1;border-radius:3px;background:#888}.up{color:#20a65b}.down{color:#dc4444}.pending{color:#c58b17}.bars .up{background:#20a65b}.bars .down{background:#dc4444}.bars .pending{background:#c58b17}svg{display:block;width:100%;height:auto;margin-top:12px}.muted{opacity:.75;font-size:.85rem}a{color:inherit}
header{flex-direction:column;justify-content:center;text-align:center;gap:15px;margin-bottom:30px}
header h1{margin:0;text-align:center}
#upperLogo{display:block;width:auto;height:auto;max-width:min(450px,90%);max-height:150px;object-fit:contain;margin:10px auto}
#upperLogo[hidden],#form[hidden]{display:none!important}
body{min-height:calc(100vh - 60px);min-height:calc(100dvh - 60px);display:flex;flex-direction:column;box-sizing:border-box}
#upperFooter{margin-top:auto;padding:25px 10px 12px;text-align:center;color:#888;font-size:12px;line-height:1.8}
#upperFooter .footerLine{border-top:1px solid #8884;padding-top:15px}
#upperFooter a{color:inherit;text-decoration:none}
#upperFooter a:hover{color:#20a65b}
.pingChart{position:relative;min-width:0}
.pingChart svg{touch-action:pan-y;cursor:crosshair}
.pingTooltip{position:absolute;z-index:2;pointer-events:none;max-width:100%;box-sizing:border-box;background:#20252b;color:#fff;border:1px solid #707780;border-radius:8px;padding:8px 10px;font-size:12px;line-height:1.5;box-shadow:0 3px 12px #0005}
.pingTooltip[hidden]{display:none}
</style></head><body>
<header><img id="upperLogo" src="/upper/logo.png" alt="" onerror="this.hidden=true"><h1 id="title">Status & Antwortzeiten</h1></header>
<form id="form" method="get" action="/upper/"><label for="slug">Statusseiten-Name: </label><input id="slug" name="slug" required maxlength="100" pattern="[A-Za-z0-9_\-]+" placeholder="z. B. familie"><button>Öffnen</button></form>
<p id="message" role="status">Öffentliche Kuma-Statusseite auswählen.</p><main id="groups"></main>
<script>
"use strict";
const el=(tag,txt,cls)=>{const n=document.createElement(tag);if(txt!==undefined)n.textContent=txt;if(cls)n.className=cls;return n};
const $=id=>document.getElementById(id);
const valid=s=>/^[A-Za-z0-9_-]{1,100}$/.test(s);
let active="", generation=0, busy=false;
const state=s=>s===1?["Online","up"]:s===0?["Offline","down"]:s===2?["Ausstehend","pending"]:s===3?["Wartung","pending"]:["Unbekannt",""];
const ms=p=>typeof p==="number"&&Number.isFinite(p)&&p>=0?p:null;
const format=p=>p===null?"—":p.toFixed(1)+" ms";
// Kuma heartbeat.time is UTC, including legacy timestamps without an offset.
let upperZone=null,upperDateFormat=null,upperClockFormat=null;
function setUpperZone(zone){
 if(typeof zone!=="string"||!zone)throw Error("Host-Zeitzone fehlt");
 const date=new Intl.DateTimeFormat("de-DE",{timeZone:zone,year:"numeric",month:"2-digit",day:"2-digit",hour:"2-digit",minute:"2-digit",second:"2-digit",hourCycle:"h23",timeZoneName:"short"});
 const clock=new Intl.DateTimeFormat("de-DE",{timeZone:zone,hour:"2-digit",minute:"2-digit",second:"2-digit",hourCycle:"h23",timeZoneName:"short"});
 upperZone=zone;upperDateFormat=date;upperClockFormat=clock;
}
function kumaEpoch(value){
 if(typeof value!=="string")return NaN;
 const raw=value.trim();
 if(!/^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:?\d{2})?$/i.test(raw))return NaN;
 const iso=raw.replace(" ","T");
 return Date.parse(/(?:Z|[+-]\d{2}:?\d{2})$/i.test(iso)?iso:iso+"Z");
}
function kumaLocal(value){const epoch=kumaEpoch(value);return Number.isFinite(epoch)&&upperDateFormat?upperDateFormat.format(epoch):"—"}
function kumaSort(a,b){const x=kumaEpoch(a.time),y=kumaEpoch(b.time);return (Number.isFinite(x)?x:-Infinity)-(Number.isFinite(y)?y:-Infinity)||0}
async function json(url){const response=await fetch(url,{cache:"no-store",credentials:"omit",signal:AbortSignal.timeout(12000)});if(!response.ok)throw Error("HTTP "+response.status);return response.json()}
async function upperTime(){const response=await fetch("/upper/timezone.json",{cache:"no-store",credentials:"omit",signal:AbortSignal.timeout(12000)});if(!response.ok)throw Error("Host-Zeit HTTP "+response.status);const data=await response.json();return {timezone:data.timezone,epoch:Date.parse(response.headers.get("Date")||"")}}
function stat(parent,label,value){const n=el("div");n.append(el("span",label),el("strong",value));parent.append(n)}
function graph(rows){
 const svg=document.createElementNS("http://www.w3.org/2000/svg","svg");svg.setAttribute("viewBox","0 0 640 130");svg.setAttribute("role","img");svg.setAttribute("aria-label","Antwortzeitverlauf in Millisekunden");
 const pts=rows.map(r=>ms(r.ping));const finite=pts.filter(x=>x!==null);if(!finite.length)return el("p","Keine Antwortzeitdaten vorhanden.","muted");
 const max=Math.max(1,...finite), min=0;
 const add=(tag,attrs,text)=>{const n=document.createElementNS(svg.namespaceURI,tag);Object.entries(attrs).forEach(([k,v])=>n.setAttribute(k,v));if(text!==undefined)n.textContent=text;svg.append(n);return n};
 for(const v of [0,max/2,max]){const y=105-v/max*90;add("line",{x1:55,x2:630,y1:y,y2:y,stroke:"currentColor",opacity:".15"});add("text",{x:2,y:y+4,fill:"currentColor","font-size":"10"},Math.round(v)+" ms")}
 let segment=[];const flush=()=>{if(segment.length>1)add("polyline",{points:segment.join(" "),fill:"none",stroke:"#20a65b","stroke-width":"2"});else if(segment.length===1){const [cx,cy]=segment[0].split(",");add("circle",{cx,cy,r:3,fill:"#20a65b"})}segment=[]};
 pts.forEach((p,i)=>{if(p===null){flush();return}segment.push((55+i*575/Math.max(1,pts.length-1))+","+(105-p/max*90))});flush();
 const wrap=el("div",undefined,"pingChart"),tip=el("div",undefined,"pingTooltip");
 tip.hidden=true;tip.setAttribute("role","status");
 const guide=add("line",{y1:15,y2:105,stroke:"currentColor","stroke-dasharray":"4 3",opacity:".6",visibility:"hidden"});
 const dot=add("circle",{r:4,fill:"#20a65b",stroke:"currentColor","stroke-width":"1",visibility:"hidden"});
 const xAt=i=>55+i*575/Math.max(1,rows.length-1);
 let selected=0;
 function show(i){
   selected=Math.max(0,Math.min(rows.length-1,i));
   const row=rows[selected],p=pts[selected],x=xAt(selected);
   guide.setAttribute("x1",x);guide.setAttribute("x2",x);guide.setAttribute("visibility","visible");
   dot.setAttribute("cx",x);dot.setAttribute("cy",p===null?105:105-p/max*90);dot.setAttribute("visibility",p===null?"hidden":"visible");
   const [label]=state(row.status);
   tip.replaceChildren(el("strong",kumaLocal(row.time)),el("div","Antwortzeit: "+format(p)),el("div","Status: "+label));
   tip.hidden=false;tip.style.top="0px";
   tip.style.left=Math.max(0,Math.min(wrap.clientWidth-tip.offsetWidth,x/640*svg.clientWidth+8))+"px";
 }
 function pointer(e){const r=svg.getBoundingClientRect();if(!r.width)return;show(Math.round(((e.clientX-r.left)/r.width*640-55)/575*Math.max(1,rows.length-1)))}
 function hide(){tip.hidden=true;guide.setAttribute("visibility","hidden");dot.setAttribute("visibility","hidden")}
 svg.setAttribute("tabindex","0");svg.setAttribute("aria-label","Antwortzeitverlauf; mit Pfeiltasten Messpunkte auswählen");
 svg.addEventListener("pointermove",pointer);svg.addEventListener("pointerdown",pointer);
 svg.addEventListener("pointerleave",e=>{if(e.pointerType!=="touch")hide()});
 svg.addEventListener("keydown",e=>{if(e.key==="ArrowLeft"||e.key==="ArrowRight"){e.preventDefault();show(selected+(e.key==="ArrowLeft"?-1:1))}else if(e.key==="Escape")hide()});
 svg.addEventListener("blur",hide);
 wrap.append(svg,tip);return wrap;
}
function render(config,heartbeat){
 const root=document.createDocumentFragment();
 for(const group of Array.isArray(config.publicGroupList)?config.publicGroupList:[]){
  const section=el("section");section.append(el("h2",String(group.name||"Monitore")));
  for(const monitor of Array.isArray(group.monitorList)?group.monitorList:[]){
   const id=String(monitor.id);const rows=(Array.isArray(heartbeat.heartbeatList?.[id])?heartbeat.heartbeatList[id]:[]).slice(-100).sort(kumaSort);
   const latest=rows.at(-1);const [status,cls]=state(latest?.status);
   const card=el("article");const heading=el("h3",String(monitor.name||"Monitor")+" · ");heading.append(el("span",status,cls));card.append(heading);
   const bars=el("div",undefined,"bars");for(const row of rows.slice(-50)){const [label,c]=state(row.status);const bar=el("i",undefined,c);bar.title=kumaLocal(row.time)+" · "+label+" · "+format(ms(row.ping));bars.append(bar)}card.append(bars);
   const stats=el("div",undefined,"stats");const values=rows.map(r=>ms(r.ping)).filter(v=>v!==null);
   stat(stats,"Letzte Antwort",format(ms(latest?.ping)));stat(stats,"Ø sichtbarer Verlauf",format(values.length?values.reduce((a,b)=>a+b,0)/values.length:null));
   const uptime=heartbeat.uptimeList?.[id+"_24"];stat(stats,"Verfügbarkeit 24h",typeof uptime==="number"?(uptime*100).toFixed(2)+" %":"—");card.append(stats,graph(rows));
   card.append(el("p",latest?"Letzte Messung (Kuma): "+kumaLocal(latest.time)+" · "+rows.length+" Messpunkte":"Noch keine Messwerte","muted"));section.append(card);
  }root.append(section);
 }
 $("groups").replaceChildren(root);$("title").textContent=String(config.config?.title||"Status")+" · Antwortzeiten";
}
async function refresh(){
 if(!active||busy)return;busy=true;const token=generation,slug=encodeURIComponent(active);
 try{const [config,heartbeat,tz]=await Promise.all([json("/api/status-page/"+slug),json("/api/status-page/heartbeat/"+slug),upperTime()]);if(token!==generation)return;setUpperZone(tz.timezone);if(!Array.isArray(config.publicGroupList)||!heartbeat.heartbeatList)throw Error("Unerwartetes API-Format");render(config,heartbeat);$("form").hidden=true;$("message").textContent="Aktualisiert: "+(Number.isFinite(tz.epoch)?upperClockFormat.format(tz.epoch):"n/v")+" · alle 60 Sekunden";}
 catch(e){if(token===generation){$("groups").replaceChildren();$("message").textContent="Statusdaten nicht verfügbar: "+e.message;}}
 finally{busy=false;if(token!==generation)refresh()}
}
const initial=new URLSearchParams(location.search).get("slug");
if(initial!==null){
 const slug=initial.trim();
 $("slug").value=slug;
 if(valid(slug)){generation++;active=slug;$("message").textContent="Lade öffentliche Statusdaten …";refresh()}
 else{$("message").textContent="Ungültiger Statusseiten-Name. Bitte erneut eingeben.";}
}
setInterval(refresh,60000);
</script>
<footer id="upperFooter">
<div class="footerLine">UPPER &middot; Powered by Uptime Kuma</div>
<div>Copyright &copy; <span id="upperYear"></span> Technox1990 &middot; <a href="https://github.com/Technox90" target="_blank" rel="noopener noreferrer">GitHub</a></div>
<div>Alle Rechte vorbehalten.</div>
</footer>
<script>document.getElementById("upperYear").textContent=new Date().getFullYear();</script>
</body></html>
KUMA_STATUS_HTML
chmod 0644 "$tmp"
python3 - "$conf" <<'PY_UPPER_NGINX'
from pathlib import Path
import sys, re
p=Path(sys.argv[1])
s=p.read_text()
# Remove only old managed routes (including the temporary /status/ route).
s=re.sub(r'(?m)^[ \t]*# (?:NODEZERO KUMA PUBLIC STATUS V155|UPPER PUBLIC STATUS)[ \t]*\n[ \t]*location\s*=\s*/(?:nodezero-status|status|upper)/\s*\{[^}]*\}[ \t]*\n?', '', s)
s=re.sub(r'(?m)^[ \t]*location\s*=\s*/upper(?:/|/logo\.png|/favicon\.png|/timezone\.json)?\s*\{[^}]*\}[ \t]*\n?', '', s)
anchor="    location / {\n"
if s.count(anchor)!=1:
    raise SystemExit("UPPER: nginx location nicht eindeutig")
block="""    # UPPER PUBLIC STATUS
    location = /upper {
        return 308 /upper/$is_args$args;
    }
    location = /upper/ {
        root /var/www/upper;
        try_files /index.html =404;
        default_type text/html;
        add_header Cache-Control "no-store";
        add_header X-Content-Type-Options nosniff;
    }
    location = /upper/timezone.json {
        root /var/www/upper;
        try_files /timezone.json =404;
        default_type application/json;
        add_header Cache-Control "no-store";
        add_header X-Content-Type-Options nosniff;
    }
    location = /upper/logo.png {
        root /var/www/upper;
        try_files /logo.png =404;
        default_type image/png;
        add_header Cache-Control "no-cache";
    }
    location = /upper/favicon.png {
        root /var/www/upper;
        try_files /favicon.png =404;
        default_type image/png;
        add_header Cache-Control "no-cache";
    }

"""
# Remove excess blank lines only immediately before the managed insertion.
before, after=s.split(anchor,1)
p.write_text(before.rstrip()+"\n\n"+block+anchor+after)
PY_UPPER_NGINX
if cmp -s "$tmp" "$page" && cmp -s "$conf" "$backup/nginx.conf"; then
    rm -f "$tmp"
    trap - ERR
    rm -rf "$backup"
    echo UPPER_CURRENT
    exit 0
fi
mv -f "$tmp" "$page"
nginx -t
systemctl reload nginx
check="$backup/response.html"
ok=0
for attempt in $(seq 1 15); do
    if curl -kfsS --noproxy '*' --max-time 3 https://127.0.0.1/upper/ -o "$check" && cmp -s "$page" "$check"; then ok=1; break; fi
    sleep 1
done
if [[ "$ok" != 1 ]]; then
    echo "UPPER: HTML-Prüfung fehlgeschlagen" >&2
    rollback
    exit 1
fi
rm -f "$check"
trap - ERR
echo "UPPER installiert. Backup: $backup"
