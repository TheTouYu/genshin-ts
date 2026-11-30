// @status: active (2026-11-30; replay all logged render inputs through decoded old/new graphs)
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync} from 'node:fs'
const literal=v=>v==null?0:typeof v!=='object'?v:Array.isArray(v)?v.map(literal):'value'in v?literal(v.value):'id'in v?v.id:'enum'in v?v.enum:'x'in v||'y'in v||'z'in v?[v.x??0,v.y??0,v.z??0]:v.empty?0:undefined
const dir=process.argv[2]??'examples/football/evidence/session-3543-20261130'
const read=n=>JSON.parse(readFileSync(dir+'/'+n+'.json','utf8').replace(/^\uFEFF/,''))
const before=read('parsed-render').graph, after=read('candidate-render').graph
const oldDrive=read('parsed-fb_drive_ball').graph,newDrive=read('candidate-drive').graph
const chain=read('aligned-chain').flatMap(s=>s.renders.map(t=>{
 const arrival=s.arrivals.filter(a=>a.rec<t.rec).at(-1);assert(arrival)
 const reads={...t.reads}
 for(const [field,prefix]of [['pos','p'],['vel','v'],['spin','s']])for(let i=0;i<3;i++){
  const name='fb_r'+prefix+'xyz'[i];if(!(name in reads))reads[name]=arrival[field][i]
 }
 return {...t,reads}
})),variables=read('playtest-variables')
const params=(e,k='inputs')=>Object.fromEntries(e[k].map(([i,,v])=>[i??0,v===''?0:v]))
const sum=(a,b)=>a.map((v,i)=>v+b[i]), sub=(a,b)=>a.map((v,i)=>v-b[i]), zoom=(v,k)=>v.map(x=>x*k)
const rotate=(r,v)=>{let [x,y,z]=v;const [rx,ry,rz]=r.map(x=>x*Math.PI/180)
 let c=Math.cos(rz),s=Math.sin(rz);[x,y]=[x*c-y*s,x*s+y*c]
 c=Math.cos(rx);s=Math.sin(rx);[y,z]=[y*c-z*s,y*s+z*c]
 c=Math.cos(ry);s=Math.sin(ry);[x,z]=[x*c+z*s,-x*s+z*c];return [x,y,z]
}
function execute(graph,drive,fixture){
 const count={},motions=[],writes=[],timers=[]
 const gv={}
 for(const v of variables.filter(v=>v.rec===fixture.rec&&v.api==='Get Node Graph Variable')){
  const iv=params(v),name=typeof iv[1]==='string'?iv[1]:typeof iv[0]==='string'?iv[0]:null
  if(name!==null)gv[name]=params(v,'outputs')[0]
 }
 const custom={...fixture.reads};for(const k in custom)if(custom[k]==='')custom[k]=0
 const location=fixture.locations[0]
 function run(g,capture={}){
  const nodes=new Map(g.nodes.map(n=>[n.index,n])),locals=new Map()
  const boundary=new Map((g.boundary??[]).filter(b=>b.outer.kind===3).map(b=>[b.inner_node+':'+b.inner.index,b.outer.index]))
  function input(n,i){const captured=boundary.get(n.index+':'+i);if(captured!==undefined)return capture[captured]
   const p=n.inputs.find(p=>p.index===i);assert(p,`${n.api} ${n.index} input ${i}`);assert((p.sources?.length??0)<=1)
   if(p.sources?.length){const s=p.sources[0];return ev(nodes.get(s.node),s.pin.index)}return literal(p.value)
  }
  function ev(n,out=0){count[n.api]=(count[n.api]??0)+1;const a=i=>input(n,i)
   switch(n.api){
    case 'Get Self Entity':return 8
    case 'Query Entity by GUID':assert.equal(a(0),1077936168);return 10
    case 'Query Timestamp (UTC+0)':return 0
    case 'Get Current Global Timer Time':assert.equal(a(1),'fb_clk');return fixture.time
    case 'Get Custom Variable':assert.equal(a(0),8);assert(a(1) in custom,a(1));return custom[a(1)]
    case 'Get Node Graph Variable':return gv[a(0)]??0
    case 'Get Local Variable':return out===0?n.index:locals.get(n.index)??a(0)
    case 'Get Entity Location and Rotation':assert.equal(a(0),10);return out===0?location.pos:location.rot
    case 'Create 3D Vector':return [a(0),a(1),a(2)]
    case 'Split 3D Vector':return a(0)[out]
    case '3D Vector Addition':return sum(a(0),a(1))
    case '3D Vector Subtraction':return sub(a(0),a(1))
    case '3D Vector Zoom':return zoom(a(0),a(1))
    case '3D Vector Modulo Operation':return Math.hypot(...a(0))
    case '3D Vector Normalization':return zoom(a(0),1/Math.hypot(...a(0)))
    case '3D Vector Rotation':return rotate(a(0),a(1))
    case 'Addition':return a(0)+a(1)
    case 'Subtraction':return a(0)-a(1)
    case 'Multiplication':return a(0)*a(1)
    case 'Division':return a(0)/a(1)
    case 'Greater Than':return a(0)>a(1)
    case 'Less Than':return a(0)<a(1)
    case 'Logical AND Operation':return Boolean(a(0)&&a(1))
    case 'Logical OR Operation':return Boolean(a(0)||a(1))
    default:throw Error('unsupported data '+n.api)
   }
  }
  function next(n,port=0){for(const c of n.pins.find(p=>p.kind==='OutFlow'&&p.index===port)?.connections??[])exec(nodes.get(c.id))}
  function exec(n){count[n.api]=(count[n.api]??0)+1;const a=i=>input(n,i);let port=0
   switch(n.api){
    case 'When Global Timer Is Triggered':break
    case 'Double Branch':port=a(0)?0:1;break
    case 'Set Local Variable':locals.set(a(0),a(1));break
    case 'Set Node Graph Variable':{const name=a(0),value=a(1);gv[name]=value;writes.push([name,value]);break}
    case 'Set Custom Variable':{assert.equal(a(0),8);const name=a(1),value=a(2);custom[name]=value;writes.push([name,value]);break}
    case 'Start Global Timer':timers.push([a(0),a(1)]);break
    case 'Activate Fixed-Point Motion Device':motions.push({api:n.api,values:n.inputs.map(p=>a(p.index))});break
    case 'Add Uniform Basic Linear Motion Device':case 'Add Uniform Basic Rotation-Based Motion Device':motions.push({api:n.api,values:n.inputs.map(p=>a(p.index))});break
    case '复合:fb_drive_ball':{
     const args=n.inputs.map(p=>a(p.index));run(drive,args);break
    }
    default:throw Error('unsupported exec '+n.api)
   }
   next(n,port)
  }
  if(g===graph)exec(g.nodes.find(n=>n.api==='When Global Timer Is Triggered'))
  else {
   const entry=g.boundary.find(b=>b.outer.kind===1&&b.outer.index===0)
   assert(entry,'missing Composite inflow')
   exec(nodes.get(entry.inner_node))
  }
 }
 run(graph)
 return {motions,writes,timers,count}
}
const result=[]
for(const f of chain){
 const a=execute(before,oldDrive,f),b=execute(after,newDrive,f)
 assert.deepEqual(b.motions,a.motions,`motion changed rec${f.rec}`)
 assert.deepEqual(b.writes,a.writes,`writes changed rec${f.rec}`)
 assert.deepEqual(b.timers,a.timers,`timer changed rec${f.rec}`)
 result.push({rec:f.rec,before:a.count,after:b.count})
}
const totals={before:{},after:{}}
for(const r of result)for(const side of ['before','after'])for(const [api,n]of Object.entries(r[side]))totals[side][api]=(totals[side][api]??0)+n
const report={status:'PASS',snapshots:chain.length,semantics:'frozen-input formula parity only: all reads of a location/clock use the first sample. The real old graph can see different samples within one record (analysis-details.json). Interpreter node visits are not engine f6 or wall time; logged Euler values rounded to 4 decimals',totals,result}
writeFileSync(dir+'/render-replay.json',JSON.stringify(report,null,2)+'\n')
console.log(JSON.stringify({status:report.status,snapshots:chain.length,totals},null,2))
