// Run from workspace/tetris, after wallpaper-fit. Never patch a live Lua file.
import assert from 'node:assert/strict'
import {execFileSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {cpSync,mkdtempSync,readFileSync,writeFileSync} from 'node:fs'
import {join,resolve} from 'node:path'
import {moduleFingerprint} from '../qxqy/buildtag.mjs'

const root=resolve('.')
const fit=resolve('.scratch/wallpaper-637e/fit')
const before=moduleFingerprint(root)
const dir=mkdtempSync(resolve('.scratch/wallpaper-637e/study-'))
console.log('Isolated study:',dir)
const module=name=>join(dir,'lua/tetris',name+'.lua')
cpSync('lua',join(dir,'lua'),{recursive:true,filter:p=>!p.includes('.scratch')})
for(const entry of ['buildtag','build','shot-style','v14-entry','quick-play','quick-pause','element-duel','handbook']){
  const file='qxqy/'+entry+'.mjs'
  cpSync(file,join(dir,file))
}
const art=[]
for(const name of ['ganyu','columbina','nahida','keqing']){
  const {source,paint}=JSON.parse(readFileSync(join(fit,name+'.json')))
  assert.equal(createHash('sha256').update(readFileSync('art/wallpapers/'+name+'.png')).digest('hex'),source,'Refit '+name)
  const reverse=name==='columbina'
  if(!reverse&&name!=='ganyu')continue
  for(const [part,rows] of Object.entries(paint)){
    assert(/^[a-z]+[LR]$/.test(part))
    const strokes=rows.map(([x,y,w,h,a,color,k])=>{
      assert(/^[a-f0-9]{8}$/i.test(color)&&[x,y,w,h,a,k].every(Number.isFinite))
      // Shorten only the trailing locks in the paired composition. A full
      // width panorama spills over the neighbouring portrait in a duel.
      if(reverse && x<970 && y>395){
        const f=Math.min(1,(970-x)/125)
        x=970-(970-x)*.31
        w*=1-.57*f
      }
      // The companion rig reflects its right painting already. Store distance
      // from the outer edge and clockwise rotation in its local coordinate frame.
      return '{'+[reverse?+(1672-x).toFixed(1):x,y,w,h,reverse?-a:a,'0x'+color,k].join(',')+'}'
    })
    art.push(part+'={'+strokes.join(',\n')+'}')
  }
}
writeFileSync(module('view_companion_art'),'return {\n'+art.join(',\n')+'\n}\n')
let src=readFileSync(module('view_companions'),'utf8')
function change(pattern,replacement){
  assert(pattern instanceof RegExp?pattern.test(src):src.includes(pattern),'Companion layout changed: '+pattern)
  src=src.replace(pattern,replacement)
}
// Measure the new source in its own pixels. The eyes must close on the same
// pivot as the pupils. The previous drawings' procedural eyelids are omitted.
change(/local pivots=\{[\s\S]*?\n\}/,`local pivots={
  tailL={130,436},bodyL={603,690},headL={615,426},blinkL={620,360},
  lashL={620,360},lookL={620,360},smileL={674,462},lockL={557,196},
  flowerL={232,343},handL={525,825},square={740,196},
  tailR={900,692},bodyR={421,708},headR={442,437},blinkR={446,308},
  lashR={446,308},lookR={446,308},smileR={431,385},lockR={471,164},
  flowerR={421,540},handR={662,791},hook={613,492},
}`)
change(/  -- Resting eyelids[\s\S]*?  -- A six-petal/,'  -- A six-petal')
change(/  -- The crescent[\s\S]*?  return paint/,`  -- A dove approaches from the water. Keep it clear of the collar.
  mark('hook',-14,23,107,38,0x5537529a,-15)
  mark('hook',-27,23,78,26,0xffb4c6ff,-33)
  mark('hook',-28,29,83,19,0xffe5ecff,-42)
  for i=0,2 do
    mark('hook',-43,-11-i*6,69-i*7,13,0xfff5f7ff,27+i*5)
  end
  mark('hook',1,1,87,36,0xff8293da,15)
  mark('hook',3,3,82,32,0xffeff5ff,15)
  mark('hook',-12,34,97,26,0xfff8fcff,-52)
  mark('hook',-14,27,82,18,0xffcdd8ff,-38)
  mark('hook',30,16,33,29,0xfffbffff)
  mark('hook',48,13,18,7,0xffffcaa7,-15)
  mark('hook',37,19,6,6,0xff455497)
  mark('hook',-74,0,14,22,0xffffffff,5,4)
  mark('hook',-89,-24,8,14,0xffd2f4ff,0,4)
  return paint`)
change("local gap=vote and 27 or 0","local gap=vote and -80 or key=='solo' and 10 or -5")
change("part('hook',-5*wind,gap+3*wind,14*amp*breath+22*hum,1+.08*breath+.09*hum,1+.08*breath)",
       "part('hook',-6*wind,gap+10*wind,21*amp*breath+30*hum,.88+.07*breath,.9+.08*breath)")
change(/local layouts=\{[\s\S]*?\n\}/,`local layouts={
  vote={{-316,313,.704},{1762,344,.637}},
  solo={{-44,211,.796},{1562,202,.79}},
  duel={{736,653,.294},{1214,642,.30}},
  wide={{841,679,.266},{1218,678,.27}},
  pair={{-307,281,.66},{1833,214,.75}},
  versus={{-223,337,.48},{1818,166,.806}},
}`)
change('left and 1448 or 1536','left and 875 or 930')
// The 4:3 viewport extends 150 design units below the 16:9 play area.
// Keep the eyes beside the controls as the lower edge drops. The full-control
// miniatures have a clear pocket below the opposing board and follow the edge.
change('    local delta=grow/sourceHeight',`    if vote or key=='solo' or pair then
      local extra=math.max(0,bottom-900)
      local delta=math.min(1,extra/150)
      local more=pair and 0 or (left and (vote and .038 or .109) or .147)*delta
      local down=(pair and 22 or vote and 41 or 44)*delta
      grow=more*sourceHeight
      margin=grow+down-more*(left and 360 or 308)
    end
    local delta=grow/sourceHeight`)
change('local edge=pair and 680 or 550','local edge=left and 620 or 446')
change("part('square',14*drift,6*wind-5*lift,21*amp*drift+23*focus+2*lift,1+.08*drift)",
       "part('square',14*drift,6*wind-5*lift,21*amp*drift+23*focus+2*lift,.74+.06*drift)")
change('local phase=time%8','local phase=time%12')
change('swell(phase,1.18,.65,.26,.81)','swell(phase,4.65,.7,.95,.58)')
change('phase>=1.72 and phase<2.23','phase>=5.35 and phase<6.30')
change('phase>=5.6 and phase<5.77','(phase>=2.37 and phase<2.5) or (phase>=9.8 and phase<9.92)')
change('swell(phase,.86,.09,.11,.12)','swell(phase,3.06,.09,.15,.12)')
change('swell(phase,4.18,.11,.36,.13)','swell(phase,9.54,.11,.12,.13)')
change('time*math.pi/4','time*math.pi/3')
change('time*math.pi/4','time*math.pi/3')
change('math.pi*time*.75','math.pi*time*.5')
writeFileSync(module('view_companions'),src)
if(!process.argv.includes('--play-only')){
  const {installHome}=await import('./wallpaper-home.mjs')
  await installHome(dir)
}
const tag=join(dir,'lua/main.lua')
const main=readFileSync(tag,'utf8').replace(/^BUILD_TAG = '[^']*'/m,"BUILD_TAG = 'wallpaper-study'")
writeFileSync(tag,main)
console.log('Source',before,'Study',moduleFingerprint(dir))
const env={...process.env,QXQY_SIMULATOR:process.env.QXQY_SIMULATOR||'H:/@home/h/miliastra-beyond-simulator'}
function simulate(tool,...args){
  execFileSync(process.execPath,['qxqy/'+tool+'.mjs',...args],{cwd:dir,env,windowsHide:true,stdio:'inherit'})
}
try{
  const lua=env.LUA_BIN||(process.platform==='win32'?'E:/tools/lua53/lua53.exe':'lua5.3')
  execFileSync(lua,[resolve('tools/wallpaper-geometry.lua'),resolve('tests-lua/quick_companions_test.lua')],
    {cwd:dir,env,windowsHide:true,stdio:'inherit'})
  if(!process.argv.includes('--geometry-only')){
    simulate('shot-style','all','study','--fresh','--out=style')
    for(const suite of ['lone','multi']){
      simulate('v14-entry','--quick','--suite='+suite,'--out='+suite)
    }
  }
}finally{
  assert.deepEqual(moduleFingerprint(root),before,'Live source changed during trial')
}
console.log('Isolated study:',dir)
