// Structural strokes measured on art/quick/sumeru.png (1672 × 941).
// Keep the negative space inside arches open to the fitted sky behind them.
// Units below are source pixels. Each stroke costs one existing native shape.
export function landmarks(native){
  const s=400/1672
  const rows=[]
  function shape(x,y,w,h,t,color,rect=false){
    // Stay translucent so the lower fit can recover the shading of the cliffs.
    color=Math.round(parseInt(color.slice(0,2),16)*.78).toString(16).padStart(2,'0')+color.slice(2)
    rows.push(native(x*s,y*s,w*s,h*s,t,'0x'+color,rect))
  }
  const line=(x,y,u,v,width,color)=>shape((x+u)/2,(y+v)/2,Math.hypot(u-x,v-y)+1,width,Math.atan2(v-y,u-x)*180/Math.PI,color,true)
  const gold='fff8db91',sun='fffff8d8',stone='f8eee7d9',shade='dc6a94af'
  function arcade(x,y,span,rise,h,n){
    for(let i=0;i<=n;i++){
      const a=x+i*span,b=y+i*rise
      const d=span*.19
      // Blue shaded shaft, lit face and projecting capital.
      line(a,b,a,b+h,d,shade)
      line(a+d*.19,b,a+d*.19,b+h,d*.51,'dcedeedf')
      line(a-d*.76,b+span*.33,a+d*.76,b+span*.33,span*.068,sun)
      if(i===n)break
      const u=a+span,v=b+rise
      for(const [z,w] of [[a,b],[u,v]]){
        const dir=z===a?1:-1
        line(z,w+span*.35,z+dir*span*.17,w+span*.12,span*.14,stone)
        line(z+dir*span*.17,w+span*.12,a+span*.5,b+rise*.5-1,span*.09,sun)
      }
    }
    line(x-10,y-6,x+n*span+10,y+n*rise-6,20,stone)
    line(x-10,y-13,x+n*span+10,y+n*rise-13,4,gold)
    line(x-10,y-18,x+n*span+10,y+n*rise-18,4,sun)
  }
  function waterfall(x,y,h){
    shape(x-5,y+4,89,24,-12,'bc478ba9')
    shape(x-7,y-4,83,13,-11,'efc3df8a')
    shape(x,y+h*.51,26,h*1.2,4,'898feaff')
    shape(x-3,y+h*.41,7,h*.89,3,'ccffffff')
    shape(x+4,y+h*.23,4,h*.55,1,'eeffffff')
    shape(x-5,y+h,85,36,-8,'75eafaff')
  }
  // Left skyline, branches splitting under the canopy.
  for(const [x,y,t] of [[184,183,20],[242,145,17],[430,178,22],[383,146,14]]){
    line(304,232,x,y,t,'cf2a6685')
    line(306,222,x,y-4,4,'b3a7c796')
  }
  line(314,183,302,271,28,'d44a7a72')
  line(328,182,311,261,8,'e6dfd684')
  // Tree terrace, falls and the little bridge to the left of the playfield.
  line(192,295,316,278,6,sun)
  line(316,278,490,351,6,sun)
  line(316,286,490,359,4,gold)
  waterfall(232,353,93)
  waterfall(377,605,93)
  arcade(322,525,68,1,50,2)
  shape(362,582,236,46,8,'8b579ea9')
  // Two tiers of the pavilion. Dome, ribs and spire remain separate
  // silhouettes even when the opening-only detail sheet is hidden.
  shape(1323,271,162,66,-10,'ff087f86')
  shape(1333,252,100,42,-8,'bb2db9a1')
  for(const [x,y] of [[1247,310],[1292,303],[1359,294],[1398,284]]){
    line(1337,229,(x+1337)/2,241,3,gold)
    line((x+1337)/2,241,x,y,3,gold)
  }
  line(1337,196,1337,235,6,gold)
  shape(1337,216,18,18,45,sun,true)
  arcade(1178,341,84,-14,137,3)
  arcade(1296,477,104,-31,177,2)
  for(const [x,y] of [[1400,446],[1504,415]]){
    line(x,y-28,x,y+89,31,'f6d5b25e')
    line(x,y-27,x,y+87,26,'ff238578')
    shape(x,y+49,14,14,45,gold,true)
    line(x,y+5,x,y+78,2,gold)
    shape(x,y+88,22,22,45,gold,true)
    shape(x,y+84,18,18,45,'ff238578',true)
  }
  shape(1376,650,295,49,-11,'aa388797')
  waterfall(1101,597,77)
  waterfall(1190,687,115)
  // Small broken highlights at the tree line and along the green terraces.
  for(const [x,y] of [[237,138],[320,114],[384,131],[272,458],[437,488],[1225,566],[1370,408]]){
    shape(x,y,74,22,-8,'d278ac60')
    shape(x+8,y-10,47,13,13,'f1d8eb76')
    shape(x-17,y-7,23,11,-29,'edfff59b')
  }
  return rows.join('')
}
