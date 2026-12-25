// Short, non-musical interaction sounds. A single decaying impulse per accepted
// event. Does not load third-party clips or start before a foreground gesture.
const envelopes={
  move:[565,-3700,.070], back:[810,-4100,.124], lit:[620,4080,.154],
  dim:[320,-1180,.160], pair:[755,1750,.182], mark:[980,3450,.081], finish:[480,3100,.294],
}
export function impulse(event,rate){
  const [start,sweep,duration]=envelopes[event]
  const samples=new Float32Array(Math.round(rate*duration))
  let k=32771
  for(let i=0;i<samples.length;i++){
    const t=i/rate,v=t/duration
    k=k*16807%2147483647
    const a=2*Math.PI*(start*t+sweep*t*t/2)
    samples[i]=Math.min(t/.003,1)*(1-v)**3*(
      .105*Math.sin(a)+.027*Math.sin(a*2.513)+.036*(k/1073741824-1)*Math.exp(-220*t))
  }
  return samples
}
export function makeCues(canvas){
  let context,last=-1,count=0
  const sounds=new Map()
  const enable=()=>{
    try{
      context??=new AudioContext()
      if(context.state==='suspended')context.resume().catch(()=>{})
    }catch{canvas.dataset.audio='unavailable'}
  }
  function play(event){
    if(!context||document.hidden||context.state==='closed'||context.currentTime-last<.032)return
    try{
      if(!sounds.has(event)){
        const data=impulse(event,context.sampleRate)
        const b=context.createBuffer(1,data.length,context.sampleRate)
        b.copyToChannel(data,0)
        sounds.set(event,b)
      }
      const s=context.createBufferSource()
      s.buffer=sounds.get(event)
      s.connect(context.destination)
      s.onended=()=>s.disconnect()
      s.start()
      last=context.currentTime
      canvas.dataset.audio=event
      canvas.dataset.sounds=String(++count)
    }catch{canvas.dataset.audio='unavailable'}
  }
  return {enable,play}
}
