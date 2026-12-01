// @status: active (2026-11-28; execute the decoded production client graph, no map writes)
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
const {graph}=JSON.parse(readFileSync(process.argv[2],'utf8').replace(/^\uFEFF/,''))
assert.equal(graph.type,20008)
assert(graph.node_count<2000)
const nodes=new Map(graph.nodes.map(n=>[n.index,n]))
const lit=v=>v==null?0:typeof v!=='object'?v:'value'in v?lit(v.value):'enum'in v?v.enum:'id'in v?v.id:'x'in v?[v.x,v.y,v.z]:v.empty?0:0
const start=graph.nodes.find(n=>n.api==='节点图开始')
function world(){
 const slots=new Map(), vars=new Map(), positions=new Map([[101,[0,0,0]],[102,[20,0,0]],[1082130445,[0,-3.515007,-79.57402]]])
 const defaults={fb_dt:1/15,fb_g:4,fb_maxv:22,fb_kick:.8}
 vars.set(1077936163,{...defaults})
 vars.set(1082130445,{fb_player1_e:1,fb_player2_e:2,fbc_e:101,fb_char2_e:102,fb_follow_char:101})
 for(const p of [1,2])vars.set(p,{fb_seq:0,fb_key:0,fb_f_seq:0,fb_fx:0,fb_fy:0,fb_fz:0,fb_t_pow:1})
 const w={slots,vars,positions,packets:[],teleports:[],maxExec:0,maxDataReads:0}
 w.step=()=>{
  const locals=new Map();let executed=0,evaluated=0
  const input=(n,i)=>{const p=n.inputs.find(p=>p.index===i);assert(p,`${n.api} ${n.index}: input ${i}`);assert((p.sources?.length??0)<=1);return p.sources?.length?ev(nodes.get(p.sources[0].node),p.sources[0].pin.index):lit(p.value)}
  function ev(n,out=0){evaluated++;const a=i=>input(n,i);switch(n.api){
   case '获取局部变量':return locals.get(a(0))??0
   case '查询技能变量对应值':return slots.get(a(0))??0
   case '数据类型转换':return a(0)===807?Math.trunc(a(1)):Number(a(1))
   case '以GUID查询实体':return a(0)
   case '获取自身实体':return 1082130445
   case '获取自定义变量':return vars.get(a(0))?.[a(1)]??0
   case '查询实体是否在场':return vars.has(a(0))||positions.has(a(0))
   case '获取实体位置':assert(positions.has(a(0)),'invalid location handle');return positions.get(a(0))
   case '获取实体旋转':return [0,w.yaw?.[a(0)]??0,0]
   case '创建三维向量':return [a(0),a(1),a(2)]
   case '拆分三维向量':return a(0)[out]
   case '三维向量模运算':return Math.hypot(...a(0))
   case '三维向量加法':return a(1).map((v,i)=>v+a(2)[i])
   case '三维向量减法':return a(1).map((v,i)=>v-a(2)[i])
   case '三维向量缩放':return a(1).map(v=>v*a(0))
   case '三维向量旋转':{const v=a(0),r=a(1);assert(r[0]===0&&r[2]===0,'fixture supports yaw rotations');const c=Math.cos(r[1]*Math.PI/180),s=Math.sin(r[1]*Math.PI/180);return [v[0]*c+v[2]*s,v[1],v[2]*c-v[0]*s]}
   case '加法运算':return a(1)+a(2)
   case '减法运算':return a(1)-a(2)
   case '乘法运算':return a(1)*a(2)
   case '除法运算':return a(1)/a(2)
   case '绝对值运算':return Math.abs(a(0))
   case '是否小于':return a(1)<a(2)
   case '是否大于':return a(1)>a(2)
   case '是否小于等于':return a(1)<=a(2)
   case '是否大于等于':return a(1)>=a(2)
   case '是否相等':return a(1)===a(2)
   case '逻辑与运算':return Boolean(a(0)&&a(1))
   case '逻辑或运算':return Boolean(a(0)||a(1))
   case '逻辑非运算':return !a(0)
   default:throw Error(`unsupported data ${n.api}`)
  }}
  function exec(n){assert(++executed<3000,'per-tick execution budget');const a=i=>input(n,i);let port=0
   switch(n.api){
    case '节点图开始':break
    case '双分支':port=a(0)?0:1;break
    case '设置局部变量':locals.set(a(0),a(1));break
    case '设置技能变量':{const id=a(0),v=a(1);assert(Number.isFinite(v),`nonfinite slot ${id}`);slots.set(id,v);break}
    case '复合:向服务器节点图发送信号':w.packets.push({tag:a(0),tick:a(1),pos:a(2),vel:a(3),spin:a(4),state:a(5)});break
    case '复杂造物瞬移':{const p=a(0);assert.equal(p[1],positions.get(1082130445)[1],'preserve user carrier height');positions.set(1082130445,p);w.teleports.push(p);break}
    default:throw Error(`unsupported exec ${n.api}`)
   }
   for(const c of n.pins.find(p=>p.kind==='OutFlow'&&p.index===port)?.connections??[])exec(nodes.get(c.id))
  }
  exec(start);w.maxExec=Math.max(w.maxExec,executed);w.maxDataReads=Math.max(w.maxDataReads,evaluated)
  const v=[slots.get(1207959556),slots.get(1207959559),slots.get(1207959560)]
  assert(Math.hypot(...v)<=22.01,'physical speed cap')
  assert(slots.get(1207959554)>=.2499,'ground penetration')
 }
 w.warm=()=>{for(let i=0;i<90;i++)w.step()}
 w.key=(p,key)=>{const v=vars.get(p);v.fb_key=key;v.fb_seq++}
 return w
}
const results=[]
for(const player of [1,2])for(const speed of [2,4,7])for(const dir of [[1,0],[0,1],[-1,0],[0,-1]]){
 const w=world(),char=100+player;w.positions.set(char,[0,0,0]);w.positions.set(100+(3-player),[30,0,30]);w.warm()
 // Place the ball in touch range using canonical state, then move for 3s.
 w.slots.set(1207959553,dir[0]*.8);w.slots.set(1207959555,dir[1]*.8)
 let touches=0,maxGap=0
 for(let t=1;t<=45;t++){
  w.positions.set(char,[dir[0]*speed*t/15,0,dir[1]*speed*t/15]);w.step()
  const pos=[w.slots.get(1207959553),w.slots.get(1207959555)]
  const gap=Math.hypot(pos[0]-dir[0]*speed*t/15,pos[1]-dir[1]*speed*t/15);maxGap=Math.max(gap,maxGap)
  if(w.slots.get(1207959562)===5)touches++
 }
 assert(touches>0,`player ${player} ${speed}m/s ${dir}: dribble never touched`)
 assert(maxGap<4,`dribble separation ${maxGap}`)
 results.push({player,speed,dir,touches,maxGap,maxExec:w.maxExec,maxDataReads:w.maxDataReads})
}
{
 const w=world();w.warm();w.key(1,2);w.key(2,4);w.step();w.step()
 assert.equal(w.slots.get(1207959564),1,'P1 action consumed')
 assert.equal(w.slots.get(1207959585),1,'P2 action consumed')
 for(let i=0;i<100;i++){if(i%3===0)w.key(i%2+1,2);w.step()}
 w.key(2,6);w.step();const packet=w.packets.at(-1)
 assert(packet.state>=16,'reset marker reaches B packet')
 const p2=w.positions.get(102);assert(Math.hypot(packet.pos[0]-p2[0],packet.pos[2]-p2[2])<1.51,'P2 reset uses own location')
 // Joining with a reset sequence must recover rather than waiting for the old counter.
 w.vars.get(2).fb_seq=0;w.step();w.key(2,4);w.step();assert.equal(w.slots.get(1207959585),1)
 results.push({simultaneousInputs:true,repeatedShots:34,player2Reset:true,rejoin:true,maxExec:w.maxExec})
}
{
 const w=world();w.warm();w.positions.delete(101);w.positions.delete(102);w.step()
 results.push({noCharacter:true,maxExec:w.maxExec})
}
// These cases exercise values from the decoded production graph, including the
// finite swept segment and independent force windows (not copied TS formulas).
function isolated(position,velocity){
 const w=world();w.warm();w.positions.set(101,[-30,0,-25]);w.positions.set(102,[-25,0,-25])
 for(const [i,v] of position.entries())w.slots.set([1207959553,1207959554,1207959555][i],v)
 for(const [i,v] of velocity.entries())w.slots.set([1207959556,1207959559,1207959560][i],v)
 for(const id of [1207959558,1207959565,1207959567])w.slots.set(id,0)
 return w
}
{
 const w=isolated([0,.3,0],[0,-8,0]);w.step()
 assert(w.slots.get(1207959559)>1,'hard bounce must survive the following soft-contact branch')
 results.push({hardBounce:true,vy:w.slots.get(1207959559),y:w.slots.get(1207959554)})
}
{
 const w=isolated([0,3,0],[20,20,20]);w.step()
 const v=[1207959556,1207959559,1207959560].map(k=>w.slots.get(k))
 assert(Math.hypot(...v)>21.9,'mixed-component cap should preserve intended magnitude')
 assert(Math.abs(v[0]-v[2])<.0001,'uniform cap must preserve symmetric horizontal components')
 results.push({mixedVectorCap:true,speed:Math.hypot(...v)})
}
for(const sign of [-1,1])for(const z of [-3.6,3.6]){
 const far=isolated([sign*45,1,z],[sign*10,0,0]);far.step()
 assert(Math.abs(far.slots.get(1207959553)-sign*45)<.8,'distant ray intersection must not teleport to post')
 assert(far.slots.get(1207959556)*sign>0,'distant post must not reflect')
 const hit=isolated([sign*51.8,1,z],[sign*15,0,0]);hit.step()
 assert(hit.slots.get(1207959556)*sign<0,'segment crossing post must reflect')
 assert(Math.hypot(hit.slots.get(1207959556),hit.slots.get(1207959560))<=15.001,'post must not add energy')
 results.push({finitePostSegment:true,sign,z,reflectedVx:hit.slots.get(1207959556)})
}
{
 const baseline=isolated([0,3,0],[0,0,0]),single=isolated([0,3,0],[0,0,0]),both=isolated([0,3,0],[0,0,0])
 for(const w of [single,both])Object.assign(w.vars.get(1),{fb_f_seq:1,fb_fx:12,fb_fy:18,fb_fz:-6})
 Object.assign(both.vars.get(2),{fb_f_seq:1,fb_fx:12,fb_fy:18,fb_fz:-6})
 for(let t=0;t<3;t++){
  for(const w of [baseline,single,both])w.step()
  // The force-panel contract suspends gravity once during the shared pulse;
  // each player's published vector is net acceleration, not compensated twice.
  for(const slot of [1207959556,1207959559,1207959560])assert(Math.abs(both.slots.get(slot)-2*single.slots.get(slot))<.0001,'dual net-force addition / shared gravity compensation')
  assert(baseline.slots.get(1207959559)<0,'gravity remains active outside force windows')
 }
 both.step();assert.equal(both.slots.get(1207959571),0);assert.equal(both.slots.get(1207959590),0)
 results.push({dualForce:true,pulseTicks:3,sharedGravity:true})
}
for(const distance of [7.99,8,8.01]){
 const w=world();w.positions.set(1082130445,[0,-3.515007,0]);w.positions.set(101,[distance,0,0]);w.step()
 assert.equal(w.teleports.length,distance>8?1:0,'strict 8m horizontal threshold including warm-up')
 results.push({rescueDistance:distance,teleports:w.teleports.length})
}
{
 const w=world();w.vars.get(1082130445).fb_follow_char=102;w.positions.set(102,[20,0,4]);w.positions.set(101,[0,0,0]);w.positions.set(1082130445,[0,-3.515007,0]);w.key(1,6);w.step()
 assert.equal(w.teleports.length,1);assert(w.teleports[0].every((v,i)=>Math.abs(v-[20.8,-3.515007,4][i])<1e-6),'follow P2 independently of P1 action')
 w.positions.delete(102);const count=w.teleports.length;w.step();assert.equal(w.teleports.length,count,'missing follow character cannot teleport')
 results.push({followIndependentOfActor:true,missingTarget:true})
}
if(process.argv.includes('--cadence')){
 const w=world();w.step();assert.equal(w.packets.at(-1)?.tick,1,'initial state is immediate')
 w.warm();w.packets.length=0
 for(let i=0;i<270;i++){
  w.positions.set(101,[-30,0,-25]);w.positions.set(102,[-25,0,-25])
  for(const [slot,v] of [[1207959553,0],[1207959554,3],[1207959555,0],[1207959556,1],[1207959559,0],[1207959560,0]])w.slots.set(slot,v)
  w.step()
 }
 const packets=w.packets.filter(p=>p.tag==='B');assert.equal(packets.length,100,'270 physical steps publish exactly 100 regular packets')
 const gaps=packets.slice(1).map((p,i)=>p.tick-packets[i].tick);assert(gaps.every(g=>g===2||g===3));assert(gaps.includes(2)&&gaps.includes(3))
 w.slots.set(1207959592,0);w.key(2,6);w.step();assert.equal(w.packets.at(-1).tick,w.slots.get(1207959557));assert(w.packets.at(-1).state>=16,'off-cadence reset publishes marker immediately')
 const idle=isolated([0,.25,0],[0,0,0]);idle.packets.length=0
 for(let i=0;i<90;i++)idle.step()
 const heartbeats=idle.packets.filter(p=>p.tag==='B');assert(heartbeats.length>=4&&heartbeats.length<=6,'rest heartbeat survives cadence gating')
 const goal=isolated([51.8,1,0],[15,0,0]);goal.slots.set(1207959592,0);goal.step()
 assert(goal.packets.some(p=>p.tag==='G'&&p.tick===goal.slots.get(1207959557)),'goal event is immediate')
 assert(goal.packets.some(p=>p.tag==='B'&&p.tick===goal.slots.get(1207959557)&&p.state>=16),'goal reset marker is immediate')
 results.push({cadence:true,physicalTicks:270,regularPackets:packets.length,gaps:[...new Set(gaps)],heartbeatPackets:heartbeats.length,resetImmediate:true,goalImmediate:true,maxExec:w.maxExec})
}
if(process.argv.includes('--latency')){
 // Enumerate all 27 phase values for both seats. An action applied between two
 // regular publish steps must appear in that same decoded-graph execution.
 let actions=0
 for(const player of [1,2])for(let phase=0;phase<27;phase++){
  const w=isolated([0,3,0],[0,0,0]);w.slots.set(1207959592,phase)
  w.packets.length=0;w.key(player,1);w.step()
  const tick=w.slots.get(1207959557),packets=w.packets.filter(p=>p.tag==='B')
  assert.equal(packets.length,1,`one same-step action packet: seat${player} phase${phase}`)
  assert.equal(packets[0].tick,tick,'action cannot wait for the next regular phase')
  assert(Math.hypot(...packets[0].vel)>1,'packet contains the applied impulse')
  actions++
 }
 for(const player of [1,2])for(const key of [2,3,4,5]){
  const w=isolated([0,3,0],[0,0,0]);w.slots.set(1207959592,0)
  w.packets.length=0;w.key(player,key);w.step()
  assert.equal(w.packets.filter(p=>p.tag==='B').length,1)
  assert.equal(w.packets.at(-1).tick,w.slots.get(1207959557))
  actions++
 }
 const force=isolated([0,3,0],[0,0,0]);force.slots.set(1207959592,0);force.packets.length=0
 Object.assign(force.vars.get(2),{fb_f_seq:1,fb_fx:12,fb_fy:18,fb_fz:-6})
 for(let i=0;i<3;i++){
  force.step()
  assert.equal(force.packets.at(-1)?.tick,force.slots.get(1207959557),'each force pulse step publishes')
 }
 assert.equal(force.packets.filter(p=>p.tag==='B').length,3)
 results.push({latency:true,actions,phaseValues:27,seats:2,forcePulseSteps:3,atMostOneBPerStep:true})
}
console.log(JSON.stringify({status:'PASS',graph:graph.id,nodes:graph.node_count,cases:results.length,results},null,2))
