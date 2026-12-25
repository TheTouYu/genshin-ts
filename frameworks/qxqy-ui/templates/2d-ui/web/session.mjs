// Replay only accepted, ordered operations. Delayed responses may overlap.
export function client(call) {
  let current=null,joining=false
  const recent=[]
  function trace(...entry){
    recent.push(entry)
    if(recent.length>16)recent.shift()
    document.getElementById('game').dataset.wire=JSON.stringify(recent)
  }
  const emit=(...args)=>call(...args)
  const notice=text=>emit('inform',text)
  async function post(path,data){
    const r=await fetch('/'+path,{method:'POST',headers:{'Content-Type':'application/json'},
      body:JSON.stringify(data),signal:AbortSignal.timeout(5000)})
    if(!r.ok)throw Error('本机房间连接失败')
    return r.json()
  }
  function attach(seat,reply) {
    if(current!==seat)return
    if(reply.gone){stop(false);notice(reply.error);return}
    if(reply.events){
      if(reply.from>seat.from)throw Error('事件序列不连续')
      for(let k=seat.from-reply.from;k<reply.events.length;k++){
        const [ok]=emit('event',...reply.events[k])
        trace('receive',seat.from+1,...reply.events[k],ok)
        if(!ok)throw Error('客户端状态不一致')
        seat.from++
      }
    }
    if(reply.error){trace('reject',seat.from,reply.error);notice(reply.error)}
  }
  function stop(report) {
    const seat=current
    current=null
    if(seat&&report)navigator.sendBeacon('/leave',JSON.stringify({id:seat.id,token:seat.token}))
    history.replaceState({},'',location.pathname)
    emit('leave')
  }
  async function poll(seat){
    if(current!==seat)return
    try{
      const {id,token,from}=seat
      attach(seat,await post('poll',{id,token,from}))
      seat.failures=0
    }catch{
      if(current!==seat)return
      if(++seat.failures>=5){stop(true);notice('连接中断，已回到单人游戏');return}
      if(seat.failures===1)notice('同步中，正在重连')
    }
    if(current===seat)setTimeout(()=>poll(seat),seat.failures?900:260)
  }
  async function join(id){
    if(joining||current)return
    joining=true
    try{
      const reply=await post('join',{id})
      if(reply.error){notice(reply.error);history.replaceState({},'',location.pathname);return}
      current={id:reply.id,token:reply.token,from:0,failures:0}
      history.replaceState({},'','?room='+current.id)
      emit('network',reply.p)
      attach(current,reply)
      poll(current)
    }catch{
      if(current)stop(true)
      notice('房间未连接，请检查本机服务')
    }finally{joining=false}
  }
  async function send(op,rev) {
    trace('send',rev,op,current?.busy===rev)
    if(!current||current.busy===rev)return
    const seat=current
    seat.busy=rev
    try{
      const {id,token,from}=seat
      attach(seat,await post('move',{id,token,op,rev,from}))
    }catch{
      if(current===seat)notice('暂未收到回执，请等待同步')
    }finally{if(seat.busy===rev)seat.busy=null}
  }
  function service(op){
    if(op==='host')join()
    if(op==='share'&&current){
      const w=window.open(location.href,'_blank')
      if(w)w.opener=null
      else queueMicrotask(()=>notice('请把本页地址粘贴到新窗口'))
    }
    if(op==='leave')queueMicrotask(()=>stop(true))
  }
  window.addEventListener('pagehide',()=>{if(current)stop(true)})
  return {join,send,service}
}
