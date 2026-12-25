// A local test room for separate tabs on this machine. No LAN or public binding.
import {createServer} from 'node:http'
import {readFileSync} from 'node:fs'
import {join} from 'node:path'
import {randomUUID} from 'node:crypto'
import {spawn} from 'node:child_process'
import {bridge} from './bridge.mjs'

const html=readFileSync(join(__dirname,'index.html'))
const rooms=new Map()
const idleMs=120_000
function newRoom() {
  const id=randomUUID().slice(0,8)
  if(rooms.has(id))return newRoom()
  const room={id,call:bridge(__ROOM_LUA__),players:new Map(),events:[]}
  rooms.set(id,room)
  return room
}
function apply(room,type,p,op,rev) {
  const [ok,message,current]=room.call('event',type,p,op,rev)
  if(ok)room.events.push([type,p,op,rev])
  if(current!==room.events.length)throw Error('Authority revision mismatch')
  return ok?null:(message||'操作未生效')
}
function leave(room,token) {
  const member=room.players.get(token)
  if(!member)return
  apply(room,'leave',member.p,null,null)
  room.players.delete(token)
  if(!room.players.size)rooms.delete(room.id)
}
function expire(){
  const now=Date.now()
  for(const room of rooms.values())for(const [k,seat] of room.players)
    if(now-seat.seen>idleMs)leave(room,k)
}
const sweep=setInterval(expire,15_000)
sweep.unref()
function command(path,body) {
  expire()
  let {id,token,from,op,rev}=body
  let room=rooms.get(id)
  if(path==='/join'&&!id) {
    if(rooms.size>=16)return {error:'本机房间已满'}
    room=newRoom()
  }
  if(!room)return {error:'房间已关闭',gone:true}
  if(path==='/join'){
    const taken=new Set(Array.from(room.players.values(),v=>v.p))
    let p=1
    while(taken.has(p))p++
    if(p>8)return {error:'八个座位已满'}
    if(apply(room,'join',p,null,null))return {error:'入座失败'}
    token=randomUUID()
    room.players.set(token,{p,seen:Date.now()})
    return {id:room.id,token,p,from:0,events:room.events}
  }
  const seat=room.players.get(token)
  if(!seat)return {error:'座位已释放',gone:true}
  if(path==='/leave'){leave(room,token);return {left:true}}
  if(!Number.isSafeInteger(from)||from<0||from>room.events.length)return {error:'同步位置有误'}
  seat.seen=Date.now()
  let error
  if(path==='/move') {
    if(typeof op!=='string'||op.length>18||!Number.isSafeInteger(rev)||rev<0||rev>room.events.length)
      return {error:'操作格式有误'}
    error=apply(room,'act',seat.p,op,rev)
  }
  return {from,events:room.events.slice(from),error}
}
let address=''
const srv=createServer(async(req,res)=>{
  res.setHeader('Cache-Control','no-store')
  res.setHeader('X-Content-Type-Options','nosniff')
  res.setHeader('X-Frame-Options','DENY')
  const fail=code=>{res.writeHead(code);res.end()}
  if('http://'+req.headers.host!==address || req.headers.origin&&req.headers.origin!==address)return fail(403)
  const path=req.url.split('?')[0]
  if(req.method==='GET'&&path==='/'){
    res.writeHead(200,{'Content-Type':'text/html; charset=utf-8'});res.end(html);return
  }
  if(req.method!=='POST'||!['/join','/poll','/leave','/move'].includes(path))return fail(404)
  try{
    const chunks=[]
    let bytes=0
    for await(const chunk of req){
      bytes+=chunk.length
      if(bytes>1024)return fail(413)
      chunks.push(chunk)
    }
    const body=JSON.parse(Buffer.concat(chunks).toString('utf8'))
    if(!body||typeof body!=='object'||Array.isArray(body))return fail(400)
    const result=command(path,body)
    res.writeHead(200,{'Content-Type':'application/json; charset=utf-8'})
    res.end(JSON.stringify(result))
  } catch(err) {
    if(err instanceof SyntaxError)return fail(400)
    console.error(err.message)
    fail(500)
  }
})
srv.listen(0,'127.0.0.1',()=>{
  address='http://127.0.0.1:'+srv.address().port
  console.log(address+'/')
  console.log('在「玩法与组队」创建房间，用「加开一席」打开同机新窗口。关闭终端可结束服务。')
  if(process.argv.includes('--open')&&process.platform==='win32')
    spawn('rundll32.exe',['url.dll,FileProtocolHandler',address+'/'],{windowsHide:true,stdio:'ignore'}).unref()
})
