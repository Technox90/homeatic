// V188: automatische Skalierung der Temperaturdiagramme (nur der V188-Block, draw/hist/colors nachgebaut).
// Testet nur den V188-Block: draw/hist/colors werden nachgebaut.
const fs=require('fs');
const src=fs.readFileSync("dashboard/branding-v154.js",'utf8');
const block=src.slice(src.indexOf(' // V188:'), src.indexOf('function localHostPower'));
let calls=[];
let hist=[], colors=['#64a7ff','#9b7cff','#37d996'];
let draw=function(id,series,opt){calls.push({id,series,opt})};
eval(block);
const assert=require('assert');
hist=[{cpu_temp:31,gpu_temp:0,drive_temp:33},{cpu_temp:50,gpu_temp:0,drive_temp:38},{cpu_temp:25,gpu_temp:0,drive_temp:30},{cpu_temp:0,gpu_temp:0,drive_temp:31}];
draw('cCpuGpu',[{key:'cpu_temp',label:'CPU'},{key:'gpu_temp',label:'GPU'},{key:'drive_temp',label:'SSD/NVMe'}],{min:0,max:110,y:v=>v});
let c=calls.pop();
assert.deepStrictEqual(c.series.map(s=>s.label),['CPU','SSD/NVMe'],'GPU muss fehlen');
assert.strictEqual(c.opt.min,20); assert.strictEqual(c.opt.max,55);
assert.strictEqual(c.series[1].color,'#37d996','SSD behält Farbe');
assert.ok(!('__v188_cpu_temp' in hist[3]),'Aussetzer (0 °C) wird übersprungen');
draw('cCpu',[{key:'cpu_percent'}],{min:0,max:100}); c=calls.pop();
assert.strictEqual(c.opt.max,100,'andere Diagramme unverändert');
hist=[{cpu_temp:0,gpu_temp:0}];
draw('cTemp',[{key:'cpu_temp',label:'CPU'}],{min:0,max:110}); c=calls.pop();
assert.strictEqual(c.series.length,0,'ohne gültige Sensoren: keine Linien');
hist=[{cpu_temp:42.4},{cpu_temp:42.6}];
draw('cTemp',[{key:'cpu_temp',label:'CPU'}],{min:0,max:110}); c=calls.pop();
assert.strictEqual(c.opt.min,37); assert.strictEqual(c.opt.max,48);
console.log('OK: Temperatur-Skalierung (20–55 °C bei 25–50 °C), GPU ausgeblendet, Farben stabil, andere Diagramme unverändert');
