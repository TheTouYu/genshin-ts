// Rebind both character sources on the 1672 x 941 stage.
// The store cover is a separate image. No bitmap or path parser ships to Lua.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {createHash} from 'node:crypto'
import {fitActors} from './fit-actors.mjs'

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
  if(ink.length===260)return ink.join('\n')+'\n'
  // The original broad underpaint also covered the boards. Replace it with
  // four separate ivory grounds and the gold stroke clipped to the word.
  const backing=['{2930,444,645,664,-4,0xfffafff8},','{3590,428,758,683,1,0xfffafff8},',
    '{4315,439,752,655,-2,0xfffafff8},','{5002,443,708,666,0,0xfffafff8},',
    '{4090,480,2490,335,-1,0xffffdf46},','{4250,535,715,403,-8,0xffffdf46},']
  const skip=new Set([4107,4509,2431,5517,5463,2531])
  const clean=ink.filter(row=>!skip.has(Number(row.slice(1,row.indexOf(',')))) && !backing.includes(row))
  assert.equal(clean.length,294)
  // Lowest visible contribution in the old title at 2x. Rank each stroke
  // by RGB squared error against the intact logotype when removed alone.
  const redundant=new Set([27,28,33,35,61,64,111,133,150,155,197,198,200,215,216,217,226,228,233,234,
    235,236,243,245,254,257,261,263,268,272,281,283,284,285,290,291,294,297,298,299])
  return [...backing,...clean].filter((_,i)=>!redundant.has(i)).join('\n')+'\n'
}

export function wallpaper(title,tiles) {
  const sheet=readFileSync('art/quick/actors.png')
  assert.equal(createHash('sha256').update(sheet).digest('hex'),
    '4adc5fa2bd936d995284e55c7ce366bcd6053d5230b867f5122c11e2c62242b1','retrace both actors and update joint locations')
  assert.equal(title.trim().split('\n').length,260)
  assert.equal(createHash('sha256').update(readFileSync('art/quick/keqing-side.png')).digest('hex'),
    '7f7f52520fa8e64dc899ba272b8b6654156e842d49765feb4cb47e99d337a855')
  const groups=new Map()
  const extra={}
  let ink
  let name,rows=title,side
  const group=k=>{
    ink=null
    assert(/^[a-zA-Z]+\d*$/.test(k) && !groups.has(k),'noncontiguous actor part '+k)
    groups.set(k,0)
    name=k
  }
  const shape=kind=>(x,y,w,h,color,angle=0)=>{
    assert(name && [x,y,w,h,angle].every(Number.isFinite) && w>0 && h>0, 'bad art geometry '+[name,x,y,w,h,angle])
    assert(/^(?:[\da-f]{6}|[\da-f]{8})$/i.test(color),String(color))
    if(side){
      const l=side==='L'
      assert(name.endsWith(side) && (l?x<760:x<1080),name+' outside source half')
      const k=l?.72:.51
      x=l?x*k-15:1258+x*k
      y=y*k+(l?96:123)
      w*=k
      h*=k
    }
    const xy=[x*8000/1672,y*4500/941,w*8000/1672,h*4500/941].map(Math.round)
    assert(xy[2] && xy[3])
    const base=[...xy,-Math.round(angle*10)/10,'0x'+color.toLowerCase().padStart(8,'f')]
    if(ink){assert.equal(kind,0);ink.push('{'+base.join(',')+'},\n');return}
    rows+='{'+[...base,kind,"'"+name+"'"].join(',')+'},\n'
    groups.set(name,groups.get(name)+1)
  }
  const e=shape(0),r=shape(1),t=shape(2),star=shape(3)
  const line=(x,y,u,v,w,c)=>r((x+u)/2,(y+v)/2,Math.hypot(u-x,v-y),w,c,Math.atan2(v-y,u-x)*180/Math.PI)
  const api={group,e,r,t,line,star,detail:k=>{name=k;ink=extra[k]??=[]}}
  scenery(api)
  const [left,right]=fitActors()
  side='L'
  left(api)
  side='R'
  right(api)
  side=null
  air(api)
  const crystals=tiles.trim().split('\n')
  assert.equal(crystals.length,32)
  for(const [i,v] of crystals.entries()) rows+=v.slice(0,-2)+",'"+(i<16?'square':'hook')+"'},\n"
  const count=rows.trim().split('\n').length
  console.log('wallpaper',count,'warm',1799+38+count,Object.fromEntries(groups))
  assert(1799+38+count<=3000,'21 sheets including actor parents exceed preload budget')
  const plan={tailL:['avatar1'],tailR:['avatar2'],bodyL:['duelArt','avatar3'],bodyR:['vote'],
    headL:['folio','avatar4'],headR:['more','avatar5','avatar6','avatar7','avatar8'],
    lookL:['detail1'],lookR:['detail2'],handL:['detail3'],handR:['detail4']}
  let loans=''
  for(const [joint,list] of Object.entries(plan)){
    const strokes=extra[joint]
    for(const kind of list){
      const lines=strokes.splice(0,({vote:350,duelArt:232,folio:144,more:45})[kind]||42)
      if(lines.length)loans+="{kind='"+kind+"',joint='"+joint+"',paint={\n"+lines.join('')+'}},\n'
    }
    assert.equal(strokes.length,0)
  }
  return {rows,loans}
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
  // Keep drifting leaves behind the silhouettes, even during a head turn.
  for(const [i,[x,y,d,a,c]] of [
    [93,151,40,38,'c7f46c'],[356,191,39,-138,'afdd4a'],[387,750,35,-24,'7ebe3c'],
    [1321,122,37,32,'edff9b'],[1276,391,26,-48,'f0d0ff'],[1512,125,22,-20,'f3ffad']
  ].entries()) {
    group('petal'+i)
    e(x,y,d,d*.32,c,a)
  }
}

function air({group,e,star}) {
  // Bright moving cores and short tangents trace two separate orbits.
  for(const [side,x,y,col] of [['L',377,511,'c4ff46'],['R',1316,459,'df83ff']]) {
    group('aura'+side)
    for(const [d,a] of [[125,'45'],[105,'5b'],[90,'66']]) e(x,y,d,d,a+col)
    for(let i=0;i<2;i++) {
      group('glint'+side+i)
      star(x+(i?-54:54),y,15,26,'ffffe3',14)
      e(x+(i?-54:54),y,4,42,'d8ffffff',-20)
    }
  }
}
