// Isolated title-screen study. Never operate on the live Lua source tree.
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync,realpathSync,lstatSync} from 'node:fs'
import {dirname,isAbsolute,relative,resolve,sep} from 'node:path'
import {fileURLToPath} from 'node:url'
import {createHash} from 'node:crypto'

const root=realpathSync(resolve(dirname(fileURLToPath(import.meta.url)),'..'))
const study={
  L:{actor:'nahida',scale:.636,x:-213,y:457,gem:[377,682]},
  R:{actor:'keqing',scale:.604,x:817,y:396,gem:[1316,648]}
}
function inside(root,path){
  const rel=relative(root,path)
  assert(rel && !isAbsolute(rel) && rel!=='..' && !rel.startsWith('..'+sep),'outside isolated project')
}
export function installHome(dir){
  assert(isAbsolute(dir),'absolute project path required')
  const scratch=resolve(root,'.scratch')
  assert.equal(realpathSync(scratch),scratch)
  inside(scratch,resolve(dir))
  assert.equal(realpathSync(dir),resolve(dir),'linked destination')
  const files=['view_quick_art.lua','view_quick_trim.lua'].map(name=>{
    const file=resolve(dir,'lua/tetris',name)
    const st=lstatSync(file)
    assert(st.isFile() && st.nlink===1 && realpathSync(file)===file,'linked Lua file')
    const text=readFileSync(file,'utf8')
    assert(text===readFileSync(resolve(root,'lua/tetris',name),'utf8'),'use a fresh copy of '+name)
    return {file,text:text.replaceAll('\r\n','\n')}
  })
  const paint={},detail={}
  for(const [side,{actor}] of Object.entries(study)){
    const data=JSON.parse(readFileSync(resolve(scratch,'wallpaper-637e/fit',actor+'.json'),'utf8'))
    assert.equal(data.source,createHash('sha256').update(readFileSync(resolve(root,'art/wallpapers',actor+'.png'))).digest('hex'))
    Object.assign(paint,data.paint)
    Object.assign(detail,data.detail)
    delete paint['blink'+side] // trim.cast owns the two sets of four lid strokes.
  }
  function brush(key,loan=false){
    const s=study[key.slice(-1)]
    const row=(loan?detail:paint)[key].shift()
    const [x,y,w,h,a,c,k]=row||[0,0,2,2,0,'00000000',0]
    const u=x*s.scale+s.x,v=y*s.scale+s.y
    const geom=[u*8000/1672,v*4500/941,w*s.scale*8000/1672,h*s.scale*4500/941].map(Math.round)
    assert(geom.every(Number.isFinite) && geom[2]>0 && geom[3]>0)
    // A borrowed sheet draws above the demonstration boards.
    const reach=Math.hypot(w,h)*s.scale/2
    const overlap=loan && ((key.endsWith('L')?u+reach>430:u-reach<1240) ||
      Math.hypot(u-s.gem[0],v-s.gem[1])<reach+64)
    return '{'+[...geom,-a,'0x'+(overlap?'00000000':c)].join(',')+(loan?'':','+k+",'"+key+"'")+'},'
  }
  let base=0,loans=0
  const art=files[0].text.replace(/(cover=\{\n)([\s\S]+?)(\},loans=\{\n)([\s\S]+?)(\},coop=\{)/,
    (_,a,body,b,shared,c)=>{
      const cover=body.replace(/^\{[^\n]*,'(\w+)'\},$/gm,(line,key)=>{
        if(Object.hasOwn(paint,key)){base++;return brush(key)}
        const side=key==='square'||/^(aura|glint)L/.test(key)?'L':key==='hook'||/^(aura|glint)R/.test(key)?'R':null
        if(!side)return line
        const offset=study[side].gem[1]-(side==='L'?511:459)
        return line.replace(/^(\{\d+,)(\d+),/,(_,p,y)=>p+Math.round(+y+offset*4500/941)+',')
      })
      const extra=shared.replace(/(joint='(\w+)',paint=\{\n)([\s\S]*?)(\}\},\n)/g,(_,title,key,rows,end)=>
        title+rows.replace(/^\{[^\n]*\},$/gm,()=>{loans++;return brush(key,true)})+end)
      return a+cover+b+extra+c
    })
  assert.equal(loans,1275)
  assert.equal(base,815)
  assert(Object.values(paint).every(list=>list.length===0) && Object.values(detail).every(list=>list.length===0))
  const trim=files[1].text.replace(/  -- Landmarks[\s\S]*?(?=  local left,right=actor)/,
    `  local function stage(side,x,y)
    if side=='L' then return ${study.L.scale}*x+${study.L.x},${study.L.scale}*y+${study.L.y} end
    return ${study.R.scale}*x+${study.R.x},${study.R.scale}*y+${study.R.y}
  end
  local function actor(side,sign)
    local left=side=='L'
    local function joint(key,x,y,u,v)
      return pivot(key..side,stage(side,left and x or u,left and y or v))
    end
    return {sign=sign,
      body=joint('body',522,684,1193,794),head=joint('head',565,487,1213,423),
      tail=joint('tail',329,143,1015,227),lock=joint('lock',561,139,1161,134),
      flower=joint('flower',367,180,1338,137),hand=joint('hand',725,640,1021,709),
      lash=joint('lash',598,363,1172,305),look=joint('look',598,363,1172,305),
      blink=joint('blink',598,363,1172,305),smile=joint('smile',632,445,1195,372),
      gem=left and pivot('square',${study.L.gem}) or pivot('hook',${study.R.gem})}
  end
`).replace("width*(side=='L' and .72 or .51)","width*(side=='L' and "+study.L.scale+" or "+study.R.scale+")")
    .replace('337,434,72,9','534,380,94,14').replace('466,412,55,10','663,346,58,9')
    .replace('322,493,80,-16','1122,331,57,19').replace('486,432,97,23','1223,280,86,24')
  assert(trim.includes('body=joint(\'body\',522') && trim.includes('1223,280,86,24'))
  writeFileSync(files[0].file,art)
  writeFileSync(files[1].file,trim)
  return {base,loans}
}
