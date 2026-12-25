// @status: active (2026-12-25; offline reconfiguration of checked templates)
// Works in browsers and Node. No user text is treated as source or as a pathname.
import {readIntent,withVariant,themeSource} from './brief-rules.mjs'

const enc=new TextEncoder()
async function digest(text){
  if(!globalThis.crypto?.subtle)throw Error('请用支持本地文件的现代浏览器打开此页。')
  const bytes=await crypto.subtle.digest('SHA-256',enc.encode(text))
  return [...new Uint8Array(bytes)].map(v=>v.toString(16).padStart(2,'0')).join('')
}
function once(source,find,next){
  const i=source.indexOf(find)
  if(i<0||source.indexOf(find,i+find.length)>=0)throw Error('底版结构已变化，需要重新打包。')
  return source.slice(0,i)+next+source.slice(i+find.length)
}
export async function portableGame(stock,text) {
  const intent=readIntent(text)
  const brief=withVariant(intent,await digest(intent.prompt))
  const base=stock[brief.world]
  if(!base||base.world!==brief.world)throw Error('缺少对应的完整场景。')
  const {title}=brief
  const files={...base.files}
  const before=files['lua/game/theme.lua']
  const after=themeSource(brief)
  files['lua/game/theme.lua']=after
  files['brief.json']=JSON.stringify(brief,null,2)+'\n'
  const lua=Object.keys(files).filter(f=>f.startsWith('lua/')&&f.endsWith('.lua')).sort()
  const fp=(await digest(lua.map(f=>'/'+f+files[f]).join(''))).slice(0,8)
  // Replace the entire typed theme, never arbitrary title occurrences in bundled code.
  for(const file of ['index.html','room.cjs'])files[file]=once(files[file],before,after)
  let html=once(files['index.html'],'<title>'+base.title+'</title>','<title>'+title+'</title>')
  html=once(html,'aria-label="'+base.title+'，','aria-label="'+title+'，')
  files['index.html']=once(html,'name="lua-fp" content="'+base.fp+'"','name="lua-fp" content="'+fp+'"')
  files['README.md']=[
    '# '+title,'',brief.action,'',
    '打开 index.html。鼠标或触屏点击，方向键选格，空格确认。H 提示，Z 撤一步。右上角选择关卡或同屏双人。',
    '第三关起粉钻成对。使用提示完成一星，独立通关两星，在目标步数内独立通关三星。',
    '安装 Node 后，可双击 play-room.cmd 或运行 node room.cjs。在玩法与组队里创建房间、加开一席。仅本机使用。',
    '等待方可以标记一次建议。房主开始，平票时改票。中途加入只能观战。关终端停止房间。','',
    '## 工程','',
    '生成配置见 brief.json。Lua 模块指纹 '+fp+'。单人和同屏、房间权威端和浏览器共用同一份规则。',
    '本包为离线生成结果，未在此浏览器完成原生构建、逐一过关或真机验证。不要继承示例的通过记录。',
    '先阅读 docs/PLAYTEST.md。游戏目录运行 lua53 tests/play.lua 和 lua53 tests/decisions.lua。',
    '完整构建需配好模拟器及宿主。宿主根运行 node frameworks/qxqy-ui/tooling/check-game.mjs "游戏目录"。',
    '本包不含宿主工具、技能链接、地图或玩家数据。网页和房间文件内保留所用依赖的许可信息。','',
  ].join('\n')
  return {brief,fp,files}
}

// ZIP store mode for small UTF-8 text bundles, readable by Windows Explorer.
// No path comes from a name, sentence, input field or arbitrary local directory.
const crc=Uint32Array.from({length:256},(_,n)=>{
  for(let j=0;j<8;j++)n=(n>>>1)^((n&1)?0xedb88320:0)
  return n>>>0
})
export function textZip(files){
  const local=[],central=[]
  let offset=0,dirLength=0
  function header(size,sig){
    const a=new Uint8Array(size),v=new DataView(a.buffer)
    v.setUint32(0,sig,true)
    return {a,short:(i,x)=>v.setUint16(i,x,true),word:(i,x)=>v.setUint32(i,x,true)}
  }
  const entries=Object.entries(files)
  if(!entries.length||entries.length>=65535)throw Error('Invalid archive size')
  for(const [name,text] of entries){
    if(typeof text!=='string'||!/^[a-zA-Z0-9._-]+(?:\/[a-zA-Z0-9._-]+)*$/.test(name)||
       name.split('/').some(x=>x.endsWith('.')))throw Error('Invalid archive entry')
    const key=enc.encode(name),bytes=enc.encode(text)
    if(key.length>512||bytes.length>100_000_000)throw Error('Oversized entry')
    let sum=0xffffffff
    for(const b of bytes)sum=crc[(sum^b)&255]^(sum>>>8)
    const row=header(30,0x04034b50)
    row.short(4,20);row.short(6,0x800);row.short(12,33)
    row.word(14,~sum);row.word(18,bytes.length);row.word(22,bytes.length)
    row.short(26,key.length)
    const copy=header(46,0x02014b50)
    copy.short(4,20);copy.a.set(row.a.subarray(4),6);copy.word(42,offset)
    local.push(row.a,key,bytes)
    central.push(copy.a,key)
    dirLength+=copy.a.length+key.length
    offset+=row.a.length+key.length+bytes.length
    if(offset+dirLength>=0xffffffff)throw Error('Oversized archive')
  }
  const end=header(22,0x06054b50)
  end.short(8,entries.length);end.short(10,entries.length)
  end.word(12,dirLength);end.word(16,offset)
  return new Blob([...local,...central,end.a],{type:'application/zip'})
}
