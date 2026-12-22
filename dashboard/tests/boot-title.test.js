const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const source = fs.readFileSync("dashboard/views/runtime.js", "utf8");
function render(configured, fallback, updated) {
  const listeners = new Map();
  function node() { return { textContent: "", classList: {add(){},toggle(){}}, style: {}, children: [], setAttribute(){}, append(...items){this.children.push(...items)}, addEventListener(){}, remove(){} }; }
  const body = node();
  const document = { readyState: "complete", body, documentElement: node(),
    getElementById(id){ return id==="websiteTitle" ? {textContent:fallback} : null; },
    querySelectorAll(){return []},querySelector(){return null},createElement(){return node();} };
  const window = {PROXMOX_DASHBOARD_VIEW:"boot",__proxmoxUiSettings:configured===undefined?{}:{website_name:configured},
    matchMedia(){return {matches:false}},setTimeout(){},addEventListener(k,fn){listeners.set(k,fn)},removeEventListener(k){listeners.delete(k)}};
  vm.runInNewContext(source,{document,window});
  const title=body.children[0].children[0].children[1];
  if(updated!==undefined)listeners.get("dashboard-branding-ready")({detail:{website_name:updated}});
  return title.textContent;
}
assert.equal(render("Dashboard EXAMPLE",""),"EXAMPLE");
assert.equal(render("dashboard: EXAMPLE",""),"EXAMPLE");
assert.equal(render("Dashboard – EXAMPLE",""),"EXAMPLE");
assert.equal(render("EXAMPLE",""),"EXAMPLE");
assert.equal(render("My Dashboard",""),"My Dashboard");
assert.equal(render("Dashboarding",""),"Dashboarding");
assert.equal(render(undefined,"Dashboard EXAMPLE"),"EXAMPLE");
assert.equal(render(undefined,"PVE Hardware Monitor","Dashboard EXAMPLE"),"EXAMPLE");
assert.equal(render("Dashboard",""),"");
console.log("Boot title regression tests passed");

// The legacy view must clear stale percentage frames and leave managed cards alone.
{
 const classes=new Set();
 const classList={add(...x){x.forEach(v=>classes.add(v))},remove(...x){x.forEach(v=>classes.delete(v))},
   contains(x){return classes.has(x)},toggle(x,on){on?classes.add(x):classes.delete(x)}};
 const card={classList}, el={textContent:'95,9 %',closest(){return card},classList:{add(){},remove(){}}};
 let update;
 class MutationObserver {constructor(fn){update=fn} observe(){}}
 const document={readyState:'complete',documentElement:{classList:{add(){}}},getElementById(id){return id==='disk'?el:null},querySelectorAll(){return []}};
 const window={PROXMOX_DASHBOARD_VIEW:'live',matchMedia(){return {matches:true}},MutationObserver};
 vm.runInNewContext(source,{document,window,MutationObserver});
 assert.equal(classes.has('view-critical'),true);
 el.textContent='Aktiv';update();
 assert.equal(classes.has('view-critical'),false);
 classList.add('v194ManagedFrame','view-alert','view-critical');
 el.textContent='95,9 %';update();
 assert.equal(classes.has('view-critical'),false);
 assert.equal(classes.has('view-alert'),false);
}
