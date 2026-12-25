import {test} from 'node:test'
import assert from 'node:assert/strict'
import {spawnSync} from 'node:child_process'
import {feedbackKit,makeFixture,newRecord,observe,probeSource,summarize} from '../tooling/play-record.mjs'
const game={fp:'fixture',brief:{kind:'route',seed:17},files:{'tests/play.lua':'','index.html':'<body></body>','README.md':''}}
function state(ms,rev,steps,pulse=0,status='play',hint=0,coach=0,assisted=false){
  return {ms,snapshot:[1,'solo',status==='play'?'play':'end',rev,steps,pulse,hint,coach,assisted,status]}
}
function begin(){
  const run=newRecord(game,1)
  observe(run,state(0,1,0))
  return run
}
function lua(source){
  const r=spawnSync('lua53',['-'],{input:source,encoding:'utf8',cwd:new URL('../templates/2d-ui/',import.meta.url)})
  if(r.error)throw r.error
  return r
}
test('an observed loss must lose again, without embedding personal feedback in Lua',()=>{
  const r=begin()
  for(let i=1;i<=7;i++)observe(r,state(100*i,i+1,i,1,i===7?'loss':'play'))
  observe(r,state(900,1,0))
  const note='要不要改指引？\nerror("input-text")'
  const f=feedbackKit(game,r,{playAgain:'no',note})
  const source=f['tests/observed.lua']
  assert.equal(JSON.parse(f['feedback.json']).feedback.note,note)
  assert(!source.includes('input-text'))
  assert.equal(game.files['tests/play.lua'],'')
  assert(f['tests/play.lua'].includes("dofile('tests/observed.lua')"))
  const result=lua(source)
  assert.equal(result.status,0,result.stderr)
  assert.match(result.stdout,/loss/)
  assert.notEqual(lua(source.replace('"loss"','"win"')).status,0)
  assert.throws(()=>feedbackKit({...game,fp:'wrong'},r))
  assert.throws(()=>makeFixture({...r,events:[...r.events,{...r.events[1],operation:'tile2"); print("'}]}))
})
test('coach, requested hint, undo and victory agree with the actual Lua module',()=>{
  const r=begin()
  for(const event of [state(3000,1,0,0,'play',0,10),state(3155,1,0,0,'play',10,0,true),
    state(3300,2,1,1),state(3412,3,0),state(3600,4,1,10),state(3850,5,2,14),state(4100,6,3,7,'win',0,0,true)]){
    event.snapshot[8]=event.ms>3000
    observe(r,event)
  }
  assert.deepEqual(summarize(r),{firstMs:3300,actions:4,undos:1,hintShows:1,coachShown:true,net:3})
  const result=lua(makeFixture(r))
  assert.equal(result.status,0,result.stderr)
  assert.match(result.stdout,/win\s+1/)
})
test('invalid input, omitted steps, moving to another mode and restarting never create invented actions',()=>{
  const r=begin()
  assert.throws(()=>observe(r,state(54,3,2,1)),/错过/)
  assert.throws(()=>observe(r,state(54,2,1,0)),/步数/)
  assert.throws(()=>observe(r,state(54,1,1)),/跳变/)
  assert.throws(()=>observe(r,state(54,1,0,0,'play',22)),/超出/)
  assert.throws(()=>makeFixture({...r,state:'stopped'}),/走一步/)
  observe(r,state(99,2,1,1))
  assert.throws(()=>makeFixture(r))
  observe(r,state(103,1,0))
  assert.equal(r.state,'restarted')
  assert.equal(lua(makeFixture(r)).status,0)
  const second=begin(),s=state(55,2,1,2)
  s.snapshot[1]='coop'
  observe(second,s)
  assert.equal(second.state,'left')
  assert.throws(()=>makeFixture(second))
  assert.throws(()=>probeSource(game,7,'1234567890abcdef'))
  assert.throws(()=>probeSource(game,1,'<script>'))
  assert(probeSource(game,2,'1234567890abcdef').includes('MutationObserver'))
})
