// @status: active (2026-12-25; opt-in local observation -> portable Lua regression)
// Read semantic game state only. Never capture text entry, keys, screen, names or
// traffic. The preview listens only to revisions of a single local solo board.
export function frameProbe(level,nonce){
  const canvas=document.getElementById('game')
  let since=null,stage=0,ended=false,previous
  function next(){
    if(ended)return
    const d=canvas.dataset
    const send=(type,extra={})=>parent.postMessage({nonce,type,...extra},'*')
    if(!d.phase)return
    if(level>1&&stage===0){
      stage++
      document.querySelector('[data-op="menu"]').click()
      return
    }
    if(stage===1){
      if(d.dialog!=='menu')return
      stage++
      document.querySelector('[data-op="level'+level+'"]').click()
      return
    }
    if(since===null){
      if(+d.level!==level||d.dialog)return
      since=performance.now()
    }
    const snapshot=[+d.level,d.mode,d.phase,+d.rev,+d.steps,+d.pulse,+d.hint,+d.coach,d.assisted==='true',d.outcome]
    const key=JSON.stringify(snapshot)
    if(previous===key)return
    previous=key
    send('observed',{snapshot,ms:Math.round(performance.now()-since)})
    if(d.phase==='end'||d.mode!=='solo'||+d.level!==level)ended=true
  }
  new MutationObserver(next).observe(canvas,{attributes:true,attributeFilter:['data-rev','data-phase','data-steps','data-hint','data-coach','data-level','data-dialog']})
  next()
}

function ensure(test,reason){if(!test)throw Error(reason)}
export function probeSource(game,level,nonce){
  ensure(Number.isInteger(level)&&level>=1&&level<=6,'关卡必须介于 1 到 6')
  ensure(/^[a-f0-9]{16}$/.test(nonce),'invalid token')
  return game.files['index.html'].replace('</body>',()=>'<script>('+frameProbe.toString()+')('+level+',"'+nonce+'")</script></body>')
}

export function newRecord({brief,fp},level){
  ensure(Number.isInteger(level)&&level>=1&&level<=6,'invalid level')
  return {schema:1,fp,seed:brief.seed,kind:brief.kind,level,events:[],state:'starting'}
}
// Published UI revisions are authoritative. An unobserved intermediate revision
// invalidates the trace rather than guessing what the player did.
export function observe(run,{ms,snapshot}){
  if(run.state!=='playing'&&run.state!=='starting')return
  const [level,mode,phase,rev,steps,pulse,hint,coach,assisted,status]=snapshot
  if(mode!=='solo'||level!==run.level){run.state='left';return}
  ensure([ms,steps,pulse,rev,hint,coach].every(x=>Number.isSafeInteger(x)&&x>=0),'读数不完整')
  ensure(['play','win','loss'].includes(status)&&phase===(status==='play'?'play':'end'),'结果不完整')
  ensure(typeof assisted==='boolean','缺提示状态')
  const last=run.events.at(-1)
  if(last&&rev===1&&last.rev>1){run.state='restarted';return}
  const size=level<4?16:25
  ensure(hint<=size&&coach<=size,'提示位置超出棋盘')
  let operation
  if(!last){
    ensure(steps===0&&rev===1&&status==='play'&&!assisted,'首帧不是新局')
    operation='start'
  }else{
    ensure(ms>=last.ms&&run.events.length<256,'记录超出范围')
    if(rev===last.rev){
      ensure(steps===last.steps&&status===last.status,'步数或结果跳变')
      if(hint&&hint!==last.hint)operation='hint'
      else if(coach&&coach!==last.coach)operation='coach'
      else return
    }else{
      ensure(rev===last.rev+1,'错过中间一步，无法生成可复核的用例')
      if(steps===last.steps+1&&pulse>=1&&pulse<=size)operation='tile'+pulse
      else if(steps===last.steps-1)operation='undo'
      else throw Error('操作与步数不符')
    }
  }
  run.events.push({ms,rev,steps,operation,hint,coach,assisted,status})
  run.state=status==='play'?'playing':status
}
export function summarize(run){
  const events=run.events,tiles=events.filter(e=>e.operation.startsWith('tile'))
  const count=op=>events.filter(e=>e.operation===op).length
  return {firstMs:tiles[0]?.ms??null,actions:tiles.length,undos:count('undo'),hintShows:count('hint'),
    coachShown:count('coach')>0,net:events.at(-1)?.steps??0}
}

export function makeFixture(run){
  const integer=(n,max)=>Number.isInteger(n)&&n>=0&&n<=max
  ensure(run.schema===1&&['route','flip'].includes(run.kind)&&integer(run.seed,65520)&&integer(run.level,6)&&run.level>0,'invalid game')
  ensure(['win','loss','stopped','left','restarted'].includes(run.state)&&run.events.length<=256,'invalid state')
  ensure(run.events[0]?.operation==='start'&&summarize(run).actions>0,'请先实际走一步')
  const steps=run.events.map(e=>{
    ensure(integer(e.steps,256)&&integer(e.hint,25)&&integer(e.coach,25)&&typeof e.assisted==='boolean'&&
      /^(start|hint|coach|tile(?:[1-9]|1\d|2[0-5])|undo)$/.test(e.operation)&&/^(play|loss|win)$/.test(e.status),'invalid event')
    return '  {"'+e.operation+'",'+e.steps+',"'+e.status+'",'+e.hint+','+e.coach+','+e.assisted+'},'
  })
  // Only typed enum and integer fields enter Lua. Free text stays in a JSON file.
  return [
    '-- Recorded solo board. Check rule changes against the original observations.',
    "local R=dofile('lua/game/rules.lua')",
    "local T=dofile('lua/game/theme.lua')",
    "assert(T.kind=='"+run.kind+"' and T.seed=="+run.seed+",'wrong game')",
    'local b=R.board(T,'+run.level+')',
    'local events={',...steps,'}',
    'for i,e in ipairs(events) do',
    '  local op=e[1]',
    '  local k=tonumber(op:match("^tile(%d+)$"))',
    '  if k or op=="undo" then assert(R.action(b,k or op),"move "..i)',
    '  elseif op=="coach" then assert(R.hint(b)==e[5],"coach "..i)',
    '  elseif op=="hint" then assert(R.hint(b)==e[4],"hint "..i)',
    '  else assert(op=="start" and i==1) end',
    '  assert(b.used==e[2] and b.status==e[3],"observed state differs at event "..i)',
    'end',
    'print("PASS observation",T.kind,T.seed,b.lv,#events,b.used,b.status,R.stars(b,events[#events][6]))',''
  ].join('\n')
}
export function feedbackKit(game,run,reply={}) {
  ensure(run.fp===game.fp&&run.seed===game.brief.seed&&run.kind===game.brief.kind,'game mismatch')
  const files={...game.files}
  files['tests/observed.lua']=makeFixture(run)
  files['tests/play.lua']+="\n-- Local playtest regression, including the original losing route if any.\ndofile('tests/observed.lua')\n"
  files['feedback.json']=JSON.stringify({...run,summary:summarize(run),
    feedback:{playAgain:['yes','no','unsure'].includes(reply.playAgain)?reply.playAgain:null,note:String(reply.note||'').slice(0,400)}},null,2)+'\n'
  files['README.md']+='\n## 复查这一次试玩\n\n在解压后的工程目录运行 lua53 tests/observed.lua。默认 tests/play.lua 也会执行它。若规则改变使原结果不再成立，先核对 feedback.json 和本次改动，单独记录新旧差异。原始失败局能按原样重现也属于回归通过。\n'
  return files
}
