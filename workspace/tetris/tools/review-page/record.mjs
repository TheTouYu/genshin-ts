// Observation is opt-in for one new solo board. Only the current frame and nonce
// can contribute. The regular playable HTML, multiplayer and exports are unchanged.
import {feedbackKit,newRecord,observe,probeSource,summarize} from '../../../../frameworks/qxqy-ui/tooling/play-record.mjs'
import {textZip} from '../../../../frameworks/qxqy-ui/tooling/portable-game.mjs'
const $=id=>document.getElementById(id)
const label={win:'已通关',loss:'步数用完',restarted:'已重开',left:'已换关或离开单人局',
  starting:'准备中',playing:'记录中',stopped:'已停止',invalid:'记录不全'}
export function recording({current,download}){
  let source,run,token,error=''
  const busy=()=>run?.state==='playing'||run?.state==='starting'
  function sync(){
    const ready=!!run&&!busy()
    const details=run&&summarize(run)
    const valid=ready&&details.actions>0&&run.state!=='invalid'
    const game=current()
    $('logOpen').disabled=!game
    $('logOpen').dataset.state=run?.state||'off'
    $('logOpen').textContent=busy()?'● 记录中':run?'看记录':'记录一局'
    $('logStop').hidden=!busy()
    $('newRound').hidden=busy()
    $('logFeedback').hidden=!valid
    $('logSummary').hidden=!run
    $('logTarget').textContent=game?'为《'+game.brief.title+'》开始新记录':'请先生成一局'
    if(!run)return
    $('logStart').textContent='重新开局，替换上次记录'
    $('logTitle').textContent='《'+source.brief.title+'》 第 '+run.level+' 关 · '+label[run.state]
    const seconds=details.firstMs==null?'还没走第一步':'首步 '+(details.firstMs/1000).toFixed(2)+' 秒'
    $('logNumbers').textContent=[seconds,'落子 '+details.actions+' 次','撤回 '+details.undos+' 次',
      '主动提示 '+details.hintShows+' 次',details.coachShown?'出现自动引导':'未见自动引导'].join('　')
    $('logAdvice').textContent=error||(!ready?'回到预览继续玩。结局、换关或手动停止后可以导出。':
      !valid?'至少实际走一步，才能导出回放。':'这个用例会核对每步的步数和胜负。失败局应当能再次失败。')
  }
  function stop(){
    if(busy())run.state='stopped'
    token=undefined
    sync()
  }
  $('logOpen').onclick=()=>{sync();$('logBook').showModal()}
  $('logStop').onclick=stop
  $('logStart').onclick=()=>{
    if(busy()||!current())return
    source=current()
    error=''
    $('logNote').value=''
    $('logAgain').value=''
    token=Array.from(crypto.getRandomValues(new Uint8Array(8)),n=>n.toString(16).padStart(2,'0')).join('')
    run=newRecord(source,+$('logLevel').value)
    sync()
    $('logBook').close()
    $('game').srcdoc=probeSource(source,run.level,token)
    $('game').focus({preventScroll:true})
    $('preview').scrollIntoView({block:'nearest'})
  }
  window.addEventListener('message',event=>{
    if(!busy()||event.source!==$('game').contentWindow||event.data?.nonce!==token||event.data?.type!=='observed')return
    try{observe(run,event.data)}
    catch(e){run.state='invalid';error=e.message}
    if(!busy())token=undefined
    sync()
  })
  $('logDownload').onclick=()=>{
    try{
      const files=feedbackKit(source,run,{note:$('logNote').value,playAgain:$('logAgain').value})
      download(textZip(files),'observation-'+run.fp+'-L'+run.level+'.zip')
    }catch(e){$('logAdvice').textContent=e.message}
  }
  sync()
  return {stop,sync}
}
