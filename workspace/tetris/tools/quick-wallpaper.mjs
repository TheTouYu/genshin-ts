// Warm native controls from the existing 1672 x 941 in-game illustration.
// The store cover is a separate image. No bitmap or path parser ships to Lua.
import assert from 'node:assert/strict'
import left from './actor-left.mjs'
import right from './actor-right.mjs'

// Keep the gold logotype from the deterministic cover pass. The characters
// and scenery no longer share these strokes, even when their silhouettes move.
export function letteringFromCover(legacy) {
  const ink=legacy.trim().split('\n').filter(row=>{
    const [x,y,w]=row.slice(1,-2).split(',').map(Number)
    return x>2370 && x<5670 && y<=823 && w<3000
  })
  assert.equal(ink.length,300)
  return titleBacking(ink)
}
export function titleBacking(ink){
  // The original broad underpaint also covered the boards. Replace it with
  // four separate ivory grounds and the gold stroke clipped to the word.
  const backing=['{2930,444,645,664,-4,0xfffafff8},','{3590,428,758,683,1,0xfffafff8},',
    '{4315,439,752,655,-2,0xfffafff8},','{5002,443,708,666,0,0xfffafff8},',
    '{4090,480,2490,335,-1,0xffffdf46},','{4250,535,715,403,-8,0xffffdf46},']
  const skip=new Set([4107,4509,2431,5517,5463,2531])
  const clean=ink.filter(row=>!skip.has(Number(row.slice(1,row.indexOf(',')))) && !backing.includes(row))
  assert.equal(clean.length,294)
  return [...backing,...clean].join('\n')+'\n'
}

export function wallpaper(title,tiles) {
  const groups=new Map()
  let name,rows=title
  const group=k=>{
    assert(/^[a-zA-Z]+\d*$/.test(k) && !groups.has(k),'noncontiguous actor part '+k)
    groups.set(k,0)
    name=k
  }
  const shape=kind=>(x,y,w,h,color,angle=0)=>{
    assert(name && [x,y,w,h,angle].every(Number.isFinite) && w>0 && h>0, 'bad art geometry '+[name,x,y,w,h,angle])
    assert(/^(?:[\da-f]{6}|[\da-f]{8})$/i.test(color),String(color))
    const xy=[x*8000/1672,y*4500/941,w*8000/1672,h*4500/941].map(Math.round)
    assert(xy[2] && xy[3])
    rows+='{'+[...xy,-Math.round(angle*10)/10,'0x'+color.toLowerCase().padStart(8,'f'),kind,"'"+name+"'"].join(',')+'},\n'
    groups.set(name,groups.get(name)+1)
  }
  const e=shape(0),r=shape(1),t=shape(2),star=shape(3)
  const line=(x,y,u,v,w,c)=>r((x+u)/2,(y+v)/2,Math.hypot(u-x,v-y),w,c,Math.atan2(v-y,u-x)*180/Math.PI)
  const api={group,e,r,t,line,star}
  scenery(api)
  left(api)
  right(api)
  air(api)
  const crystals=tiles.trim().split('\n')
  assert.equal(crystals.length,32)
  for(const [i,v] of crystals.entries()) rows+=v.slice(0,-2)+",'"+(i<16?'square':'hook')+"'},\n"
  const count=rows.trim().split('\n').length
  console.log('wallpaper',count,'warm',1799+38+count,Object.fromEntries(groups))
  assert(1799+38+count<=3000,'21 sheets including actor parents exceed preload budget')
  return rows
}

function scenery({group,e,r,star}) {
  // Backlight and sunlit canopy stay behind the moving silhouettes.
  group('canopy')
  e(175,519,525,721,'63fffada',-8)
  e(1487,511,526,803,'57eadfff',12)
  for(const [x,y,a,c] of [[0,30,-20,'34695e'],[62,3,-8,'509459'],[138,5,23,'82b953'],
    [27,108,47,'619747'],[202,17,34,'c6e950'],[39,176,48,'a0cb50'],[1506,5,-41,'9cbe4b'],
    [1589,23,-38,'bad952'],[1688,26,8,'477754']]) {
    e(x,y,125,51,c,a)
    e(x+6,y-4,113,4,'85ecffad',a)
  }
  group('sun')
  r(335,104,387,38,'2cfffde4',-53)
  r(393,83,372,7,'48ffffef',-53)
  r(1460,49,381,52,'36ffffef',-51)
  r(1450,105,394,9,'66ffffef',-51)
  group('bokeh')
  for(const [x,y,d] of [[85,215,27],[228,133,17],[369,227,52],[118,274,9],[1314,157,19],[1402,106,38],[1642,124,32],[1299,394,62]]) {
    e(x,y,d,d,'6bffffeb')
  }
  group('logoStars')
  star(519,46,40,48,'fff990',8)
  star(487,78,19,25,'ffffee')
  star(1181,131,43,48,'fff497',-8)
  star(1207,101,20,25,'ffffef')
}

function air({group,e,star}) {
  // Bright moving cores and short tangents trace two separate orbits.
  for(const [side,x,y,col] of [['L',394,511,'c4ff46'],['R',1314,574,'df83ff']]) {
    group('aura'+side)
    for(const [d,a] of [[125,'45'],[105,'5b'],[90,'66']]) e(x,y,d,d,a+col)
    for(let i=0;i<2;i++) {
      group('glint'+side+i)
      star(x+(i?-54:54),y,15,26,'ffffe3',14)
      e(x+(i?-54:54),y,4,42,'d8ffffff',-20)
    }
  }
  for(const [i,[x,y,d,a,c]] of [
    [113,182,53,38,'c7f46c'],[353,308,44,-138,'afdd4a'],[397,716,43,-24,'7ebe3c'],
    [1350,160,43,32,'edff9b'],[1276,391,28,-48,'f0d0ff'],[1543,123,26,-20,'f3ffad']
  ].entries()) {
    group('petal'+i)
    e(x,y,d,d*.32,c,a)
  }
  // Foreground leaves overlap only the bottom of the costumes.
  group('near')
  for(const [x,y,a,c] of [[65,910,-36,'487842'],[108,874,14,'7aa83d'],[5,895,34,'80ad44'],
    [1573,891,-16,'73a936'],[1655,860,25,'b3d747'],[1658,910,-35,'488544']]) {
    e(x,y,188,52,c,a)
    e(x-5,y-4,161,6,'a4f5ff9d',a)
  }
  group('bloom')
  for(let i=0;i<5;i++){
    const a=i*2*Math.PI/5
    e(53+20*Math.sin(a),878-20*Math.cos(a),30,56,'fff9db',i*72)
  }
  star(53,878,30,30,'ffa52c',15)
}
