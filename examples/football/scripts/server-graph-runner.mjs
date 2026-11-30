// @status: active (2026-11-30; bounded interpreter for decoded football server graphs)
import assert from 'node:assert/strict'
export const literal=v=>v==null?0:typeof v!=='object'?v:Array.isArray(v)?v.map(literal):'value'in v?literal(v.value):'id'in v?v.id:'enum'in v?v.enum:'array'in v?v.array.map(literal):v.empty?0:undefined
export function executeGraph(graph, world, event){
 const nodes=new Map(graph.nodes.map(n=>[n.index,n])),locals=new Map(),graphVars=new Map(),iteration=new Map()
 const signalName=n=>literal(n.pins.find(p=>p.kind==='ClientExecNode')?.value)
 const start=graph.nodes.find(n=>event.signal?n.api==='复合:监听信号'&&signalName(n)===event.signal:n.api===event.api)
 assert(start,'missing event '+JSON.stringify(event))
 let executions=0
 const input=(n,i)=>{const p=n.inputs.find(p=>p.index===i);assert(p,`${n.api} ${n.index}: input ${i}`);assert((p.sources?.length??0)<=1);return p.sources?.length?ev(nodes.get(p.sources[0].node),p.sources[0].pin.index):literal(p.value)}
 function ev(n,out=0){const a=i=>input(n,i);switch(n.api){
  case '复合:监听信号':return out<3?world.self:event.params[out-3]
  case 'When Entity Is Created':return event.entity??world.self
  case 'When Timer Is Triggered':return out===2?event.timer:world.self
  case 'Get Self Entity':return world.self
  case 'Query Entity by GUID':assert(a(0)>0,'GUID=0 is not an empty entity constructor');return a(0)
  case 'Get Custom Variable':return world.vars.get(a(0))?.[a(1)]??0
  case 'Get Node Graph Variable':return graphVars.get(a(0))??0
  case 'Get Local Variable':return out===0?n.index:(locals.get(n.index)??a(0))
  case 'Get List of Player Entities on the Field':return [...world.players]
  case 'List Iteration Loop':return iteration.get(n.index)
  case 'Get All Character Entities of Specified Player':return world.characters.get(a(0))??[]
  case 'Get Player Client Input Device Type':return world.devices.get(a(0))
  case 'Query If Entity Is on the Field':return world.players.includes(a(0))||world.positions.has(a(0))
  case 'Get List Length':return a(0).length
  case 'Get Corresponding Value From List':{const list=a(0),i=a(1);assert(i>=0&&i<list.length,'unguarded list index');return list[i]}
  case 'Assembly List':return n.inputs.map(p=>input(n,p.index))
  case 'Get Entity Location and Rotation':assert(world.positions.has(a(0)));return world.positions.get(a(0))
  case 'Split 3D Vector':return a(0)[out]
  case 'Create 3D Vector':return [a(0),a(1),a(2)]
  case '3D Vector Modulo Operation':return Math.hypot(...a(0))
  case 'Addition':return a(0)+a(1)
  case 'Subtraction':return a(0)-a(1)
  case 'Multiplication':return a(0)*a(1)
  case 'Division':return a(0)/a(1)
  case 'Greater Than':return a(0)>a(1)
  case 'Greater Than or Equal To':return a(0)>=a(1)
  case 'Less Than':return a(0)<a(1)
  case 'Less Than or Equal To':return a(0)<=a(1)
  case 'Equal':case 'Enumerations Equal':return a(0)===a(1)
  case 'Logical AND Operation':return Boolean(a(0)&&a(1))
  case 'Logical OR Operation':return Boolean(a(0)||a(1))
  case 'Logical NOT Operation':return !a(0)
  default:throw Error('unsupported data '+n.api+' n'+n.index)
 }}
 function next(n,port=0){for(const c of n.pins.find(p=>p.kind==='OutFlow'&&p.index===port)?.connections??[])exec(nodes.get(c.id))}
 function exec(n){assert(++executions<3000,'server event exceeded execution budget');const a=i=>input(n,i);let port=0
  switch(n.api){
   case 'When Entity Is Created':case 'When Timer Is Triggered':case '复合:监听信号':break
   case 'Double Branch':port=a(0)?0:1;break
   case 'Multiple Branches':port=a(1).indexOf(a(0))+1;break
   case 'List Iteration Loop':for(const p of a(0)){iteration.set(n.index,p);next(n,0)}next(n,1);return
   case 'Set Local Variable':locals.set(a(0),a(1));break
   case 'Set Node Graph Variable':graphVars.set(a(0),a(1));break
   case 'Set Custom Variable':{const entity=a(0),name=a(1),value=a(2);assert(world.vars.has(entity),'write to unknown entity '+entity);world.vars.get(entity)[name]=value;world.writes.push({entity,name,value});break}
   case "Set Player's Cursor to Always Visible":assert(world.players.includes(a(0)));break
   case 'Start Timer':world.timers.push({entity:a(0),name:a(1)});break
   case 'Print String':world.prints.push(a(0));break
   case '复合:发送客户端脚本信号':world.replies.push({name:signalName(n),target:a(0),params:n.inputs.filter(p=>p.index>0).map(p=>a(p.index))});break
   default:throw Error('unsupported exec '+n.api+' n'+n.index)
  }
  next(n,port)
 }
 exec(start)
 return {executions}
}
