import {bridge} from './bridge.mjs'
import {client} from './session.mjs'
import {makeCues} from './cues.mjs'
const canvas=document.getElementById('game')
const context=canvas.getContext('2d',{alpha:false})
const sky=document.createElement('canvas')
sky.width=1600;sky.height=900
const layer=sky.getContext('2d',{alpha:false})
const actions=document.getElementById('actions')
const palette=new Map()
const css=c=>{
  const v=c>>>0
  if(!palette.has(v)){
    const s=v.toString(16).padStart(8,'0')
    palette.set(v,'#'+s.slice(2)+s.slice(0,2))
  }
  return palette.get(v)
}
function shape(g,node) {
  const [kind,x,y,w,h,c,a,text,size]=node
  if(kind==='hit')return
  g.save()
  g.translate(x,y)
  if(a)g.rotate(a*Math.PI/180)
  g.fillStyle=css(c)
  if(kind==='rect')g.fillRect(-w/2,-h/2,w,h)
  else if(kind==='text'){
    g.font=(size>=28?'700 ':'600 ')+size+'px "Microsoft YaHei UI","PingFang SC","Noto Sans CJK SC",sans-serif'
    g.textAlign='center'
    g.textBaseline='middle'
    g.fillText(text,0,1,w)
  }else{
    g.beginPath()
    if(kind==='circle')g.ellipse(0,0,w/2,h/2,0,0,Math.PI*2)
    else{
      const sides=kind==='fivestar'?5:4
      for(let k=0;k<sides*2;k++){
        const t=k*Math.PI/sides
        const z=k%2?(sides===5?.43:.32):1
        g.lineTo(Math.sin(t)*z*w/2,-Math.cos(t)*z*h/2)
      }
      g.closePath()
    }
    g.fill()
  }
  g.restore()
}
let network,scene=false,storage
const nodes=[]
function paint(i,...n){
  if(!scene)shape(layer,n)
  else nodes[i-1]=n
}
const audio=makeCues(canvas)
const vm=bridge(__GAME_LUA__,{
  cue:audio.play,
  paint,send:(...args)=>network.send(...args),service:op=>network.service(op),
  record:(i,n,stars)=>{try{localStorage.setItem(storage+i,JSON.stringify([n,stars]))}catch{}},
})
const online=location.protocol==='http:'&&location.hostname==='127.0.0.1'
network=client(vm)
const [title,kind,seed]=vm('boot',online)
storage='lantern:v2:'+title+':'+kind+':'+seed+':'
try{
  for(let i=1;i<=6;i++){
    const entry=JSON.parse(localStorage.getItem(storage+i))
    if(!Array.isArray(entry))continue
    const [n,stars]=entry
    if(Number.isInteger(n)&&n>0&&n<100&&[1,2,3].includes(stars))vm('best',i,n,stars)
  }
}catch{}
scene=true
const query=new URLSearchParams(location.search)
if(online&&query.get('room'))network.join(query.get('room'))
let last=performance.now(),hover=null,pressed=null,keyboard=null,targets=[]
function pos(e){
  const b=canvas.getBoundingClientRect()
  const x=(e.clientX-b.left)/b.width,y=(e.clientY-b.top)/b.height
  return matchMedia('(orientation:portrait)').matches?[1600*y,900*(1-x)]:[1600*x,900*y]
}
function pick(e){
  const [x,y]=pos(e)
  return targets.find(n=>Math.abs(x-n[1])*2<=n[3]&&Math.abs(y-n[2])*2<=n[4])?.[7]||null
}
canvas.onpointerdown=e=>{
  if(e.button||!e.isPrimary)return
  audio.enable()
  canvas.focus({preventScroll:true})
  canvas.setPointerCapture(e.pointerId)
  pressed=pick(e)
  keyboard=null
}
canvas.onpointermove=e=>{
  hover=pick(e)
  canvas.style.cursor=hover?'pointer':'default'
}
canvas.onpointerup=e=>{
  if(!e.isPrimary)return
  const op=pick(e)
  canvas.dataset.click=[pressed,op].join('/')
  if(op&&op===pressed)vm('input',op)
  pressed=null
  if(e.pointerType!=='mouse')hover=null
}
canvas.onpointerleave=()=>hover=null
canvas.onpointercancel=()=>{pressed=null;hover=null}
canvas.onpointercancel=()=>{pressed=null;hover=null}
const keys={ArrowLeft:'left',ArrowRight:'right',ArrowUp:'up',ArrowDown:'down',
  a:'left',d:'right',w:'up',s:'down',' ':'enter',Enter:'enter',h:'hint',z:'undo',Escape:'escape'}
window.addEventListener('keydown',e=>{
  audio.enable()
  if(e.ctrlKey||e.metaKey||e.altKey||e.target.tagName==='BUTTON'&&['Enter',' '].includes(e.key))return
  const k=keys[e.key]
  if(k&&(!e.repeat||!['enter','undo','escape'].includes(k))){
    e.preventDefault()
    canvas.focus({preventScroll:true})
    keyboard=null
    vm('key',k)
  }
})
function refresh(){
  targets=nodes.filter(n=>n[0]==='hit').reverse()
  const existing=new Map(Array.from(actions.children,b=>[b.dataset.op,b]))
  for(const n of [...targets].reverse()){
    const op=n[7]
    const b=existing.get(op)||document.createElement('button')
    if(!existing.has(op)){
      b.type='button';b.dataset.op=op
      b.onclick=()=>vm('input',op)
      b.onfocus=()=>keyboard=op
      b.onblur=()=>keyboard=null
      actions.append(b)
    }
    existing.delete(op)
    b.dataset.center=n[1]+','+n[2]
    b.textContent=nodes.find(m=>m[0]==='text'&&Math.abs(m[1]-n[1])<3&&Math.abs(m[2]-n[2])<3)?.[7]||
      (op.startsWith('tile')?'格子 '+op.slice(4):op)
  }
  for(const b of existing.values())b.remove()
}
function loop(now) {
  if(now-last<1000/40&&nodes.length&&!pressed){ requestAnimationFrame(loop);return }
  const [length,dirty,phase,mode,rev,turn,seat,level,dialog,hint,steps,pulse,host,coach,medal,assisted,outcome,sound]=vm('frame',Math.max(0,(now-last)/1000))
  last=now
  nodes.length=length
  if(dirty){
    Object.assign(canvas.dataset,{phase,mode,rev,turn,seat,level,dialog,hint,steps,pulse,host,coach,medal,assisted,outcome,sound})
    refresh()
  }
  context.drawImage(sky,0,0)
  for(const node of nodes)shape(context,node)
  const button=targets.find(n=>n[7]===(keyboard||pressed||hover))
  if(button){
    const [,x,y,w,h,,,,]=button
    const square=button[7].startsWith('tile')
    context.beginPath()
    context.roundRect(x-w/2,y-h/2,w,h,square?4:h/2)
    context.fillStyle=pressed?'#ffdd9955':'#fffbd01d'
    context.fill()
    context.lineWidth=keyboard?5:2
    context.strokeStyle=keyboard?'#ffdc69':'#fffbd0ac'
    context.stroke()
  }
  requestAnimationFrame(loop)
}
document.getElementById('alert').hidden=true
loop(last)
