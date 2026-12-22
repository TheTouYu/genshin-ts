// Eye geometry is measured on the four uncropped 1672 × 941 paintings.
// Cubics run from the temple to the nose. The mask follows the bangs and
// outer lashes; only the open aperture exposes the original painted iris.
;(() => {
  const scenes = {
columbina: {
      beats: [[3.15,3.30,.14,.22], [9.65,9.77,.13,.21]],
      ink:'#251237', edge:'#70294b', glint:'#fff0ff',
      eyes:[
        {
          mask:[[1126,308],[1133,296],[1147,292,1165,290,1183,294],
            [1196,296,1209,306,1196,320],[1182,331,1162,337,1146,337],
            [1132,332],[1126,319]],
          tint:[1128,311,1198,311,'#bd7999','#e4b6cf','#e9c7e2','#e8d1e6'],
          fringe:[
            ['#3a2653',[[1112,319],[1121,312],[1129,304],[1131,321],[1117,321]]],
            ['#342045',[[1125,304],[1126,321,1132,346,1164,351],[1132,343,1133,322,1130,304]]],
            ['#bf7b99',[[1137,299],[1154,285,1177,287,1198,302],[1179,290,1154,288,1137,299]]]
          ],
          ambient:[1161,293,1165,338,'#f2c1df56','#ffe2fb36','#e5b8d790'],
          top:[1133,317,1150,303,1177,297,1199,312],
          low:[1133,317,1147,333,1165,332,1199,317],
          shut:[1133,317,1148,329,1175,327,1197,315],
          light:[1165,311,1173,322,2.3]
        },
        {
          mask:[[1256,298],[1269,282,1293,272,1314,276],[1320,276],[1337,286],
            [1338,305],[1330,319,1309,322,1289,318],[1270,315,1253,313,1256,298]],
          tint:[1336,298,1256,302,'#b96e95','#e5b4d4','#eac3e0','#e8cfe4'],
          fringe:[
            ['#32204a',[[1340,281],[1358,291],[1358,300],[1336,296]]],
            ['#291437',[[1338,282],[1336,300,1337,316,1330,328],[1339,317,1339,300,1340,284]]],
            ['#c0849e',[[1259,295],[1271,280,1296,272,1324,281],[1295,269,1270,279,1259,295]]]
          ],
          ambient:[1291,279,1295,320,'#f1c3df77','#ffe2fb28','#e6b1cf7a'],
          top:[1334,296,1309,286,1278,286,1260,305],
          low:[1334,296,1325,319,1292,312,1260,309],
          shut:[1334,298,1318,312,1289,312,1261,305],
          light:[1289,295,1297,306,2.35]
        }
      ]
    },
    keqing: {
      beats: [[1.73,1.81,.08,.15], [6.15,6.23,.09,.13], [6.49,6.55,.075,.14], [10.50,10.58,.10,.16]],
      ink:'#2a0e1d', edge:'#712230', glint:'#ffd8fc',
      eyes:[
        {
          mask:[[1084,311],[1098,312],[1101,310,1119,305,1125,310],[1127,315],
            [1134,318],[1147,321,1148,338,1139,343],[1129,349,1120,351,1112,348],
            [1103,338],[1080,329]],
          tint:[1088,325,1141,332,'#ae5c6c','#f0a9a3','#ffd1c7','#f9c1c0'],
          fringe:[
            ['#793d84',[[1070,328],[1078,320],[1080,311],[1094,334],[1081,333]]],
            ['#4c2248',[[1073,294],[1085,314,1088,325,1093,334],[1081,324,1083,318,1073,294]]],
            ['#ffdfd1',[[1093,332],[1100,337,1107,345,1114,351],[1106,343,1100,335,1093,332]]]
          ],
          ambient:[1107,307,1110,346,'#f1b3a856','#ffe5cb28','#ffbab377'],
          top:[1094,329,1105,316,1131,312,1141,333],
          low:[1094,329,1115,350,1125,347,1141,333],
          shut:[1093,329,1106,341,1123,345,1141,333],
          light:[1124,320,1131,335,1.85]
        },
        {
          mask:[[1181,282],[1198,258,1223,246,1250,244],[1272,247],
            [1271,279,1242,300,1217,306],[1199,311,1172,303,1181,282]],
          tint:[1270,255,1187,292,'#e08287','#f4a5aa','#f5b2b7','#f6bfc4'],
          fringe:[
            ['#713173',[[1243,240],[1269,243],[1273,251],[1265,250],[1250,247]]],
            ['#402040',[[1243,243],[1253,246,1262,247,1273,247],[1271,249],[1251,247]]],
            ['#ce797b',[[1182,282],[1193,263,1230,249,1252,249],[1220,252,1191,262,1182,282]]]
          ],
          ambient:[1220,246,1238,293,'#f6a7c2ba','#ffcfc73a','#f5adb597'],
          top:[1259,264,1238,263,1206,270,1187,298],
          low:[1259,264,1251,299,1221,304,1187,298],
          shut:[1260,269,1245,291,1213,302,1188,295],
          light:[1218,276,1222,293,2]
        }
      ]
    },
    ganyu: {
      beats: [[2.37,2.50,.14,.22], [5.35,6.30,.70,.58], [9.80,9.92,.13,.22]],
      ink:'#301421', edge:'#882738', glint:'#ffe3aa',
      eyes:[
        {
          mask:[[474,388],[483,385,487,376,489,370],[513,371],[511,362],
            [538,341,557,339,574,344],[595,350,612,373,597,406],
            [567,433,518,438,490,421],[469,413],[484,403],[474,393]],
          tint:[483,397,598,388,'#ecb3b3','#f3bebb','#f6c7c6','#f8c7c8'],
          fringe:[
            ['#a99de5',[[459,403],[469,405,477,406,489,401],[482,408,479,411,468,411]]],
            ['#5c427a',[[458,404],[469,410,483,408,495,397],[484,407,468,414,458,404]]],
            ['#918bd1',[[558,338],[570,338,579,343,592,348],[577,344,569,345,558,338]]]
          ],
          ambient:[540,342,558,429,'#ffd4c67d','#ffcbbf21','#f7b8b5cc'],
          top:[498,408,521,367,562,349,592,374],
          low:[498,408,521,430,559,429,590,401],
          shut:[497,406,525,423,564,416,591,396],
          light:[561,372,571,401,2.6]
        },
        {
          mask:[[657,331],[664,304,683,289,700,288],[723,301],
            [724,321],[725,351,717,373,695,375],[672,375,654,363,657,331]],
          tint:[726,307,660,354,'#ea9896','#f9bcb8','#fecac4','#f8cfcb'],
          fringe:[
            ['#8b76b2',[[711,285],[723,293,734,304,742,308],[744,317,734,337,724,352],[722,310]]],
            ['#a69be2',[[727,280],[749,296,745,319,731,347],[742,316,736,298,727,280]]],
            ['#917bb8',[[725,294],[742,310,736,330,726,352],[730,332,727,308,725,294]]],
            ['#735892',[[727,299],[739,315,736,330,726,354],[735,324,732,316,727,299]]],
            ['#735892',[[711,284],[720,294,727,317,726,349],[721,314],[715,294]]],
            ['#574070',[[712,282],[719,294,725,313,726,334],[722,315],[715,296]]],
            ['#b56563',[[660,316],[666,297,691,291,708,299],[693,289,666,294,660,316]]]
          ],
          ambient:[685,291,699,372,'#f8c8c7db','#ffd1bc22','#fac4bee3'],
          top:[718,324,701,309,674,311,660,345],
          low:[718,324,716,379,678,383,660,345],
          shut:[719,335,712,356,688,368,660,349],
          light:[688,326,700,356,2.5]
        }
      ]
    },
    nahida: {
      beats: [[1.15,1.25,.11,.17], [4.92,5.01,.10,.17], [8.27,8.38,.095,.16], [8.64,8.72,.10,.21]],
      ink:'#371808', edge:'#813419', glint:'#fffeae',
      eyes:[
        {
          mask:[[470,362],[490,341,512,321,533,320],[560,320,583,353,581,382],
            [580,415,549,432,512,422],[486,416,477,396,471,377]],
          tint:[473,396,578,381,'#eeb8a4','#f4c7bb','#f6cbbb','#f1d1c6'],
          fringe:[
            ['#efc4b8',[[471,366],[481,372],[478,397],[473,388]]],
            ['#efcabc',[[461,399],[483,383],[481,407],[470,404]]],
            ['#cbb1b1',[[454,390],[479,414],[458,405]]],
            ['#af8a84',[[456,390],[462,399,473,405,480,416],[467,405,460,403,456,390]]],
            ['#b56d53',[[490,351],[506,332,546,317,569,339],[545,321,510,333,490,351]]]
          ],
          ambient:[511,334,533,423,'#e9ccc4cb','#fff4e91b','#f8c7b0f0'],
          top:[490,394,502,345,544,337,569,366],
          low:[490,394,510,428,564,420,570,400],
          shut:[485,394,499,377,540,377,566,393],
          light:[533,361,549,400,3.6]
        },
        {
          mask:[[640,328],[648,303,658,294,673,291],[685,291],[699,316],
            [696,365],[692,379,685,384,667,385],[649,382,641,359,640,328]],
          tint:[700,322,646,364,'#f4a37f','#fec7a7','#fcd3bb','#f5d6c7'],
          fringe:[
            ['#c4a599',[[681,285],[702,304],[717,321],[711,330],[699,342],[691,308]]],
            ['#dcc2b7',[[699,293],[710,310],[717,317],[715,342],[709,349]]],
            ['#946b59',[[685,292],[699,301,702,329,698,357],[697,322],[692,307]]],
            ['#fff7e6',[[695,341],[696,355,691,369,686,377],[694,373],[696,366]]],
            ['#b8755b',[[644,312],[658,294,668,290,683,300],[668,286,656,295,644,312]]]
          ],
          ambient:[671,293,673,381,'#f4d2b9ad','#fff4df38','#ffd4bdaa'],
          top:[696,334,687,306,650,309,644,345],
          low:[696,334,692,390,655,390,644,345],
          shut:[698,350,683,338,656,344,646,359],
          light:[660,329,668,366,3]
        }
      ]
    }
  }
  const mix=(a,b,u)=>a+(b-a)*u
  const smooth=u=>u*u*(3-2*u)

  function blink(beats,t) {
    for(const [start,end,down,up] of beats){
      if(t<start-down || t>end+up) continue
      if(t<start) return smooth(1+(t-start)/down)
      if(t>end) return smooth(1-(t-end)/up)
      return 1
    }
    return 0
  }
  function curve(ctx,p,dy=0) {
    ctx.bezierCurveTo(p[2],p[3]+dy,p[4],p[5]+dy,p[6],p[7]+dy)
  }
  function point(p,t) {
    const a=1-t
    const at=k=>a*a*a*p[k]+3*t*a*a*p[k+2]+3*t*t*a*p[k+4]+t*t*t*p[k+6]
    return [at(0),at(1)]
  }
  function contour(ctx,points) {
    ctx.moveTo(...points[0])
    for(let i=1;i<points.length;i++){
      const p=points[i]
      if(p.length===2) ctx.lineTo(...p)
      else ctx.bezierCurveTo(...p)
    }
    ctx.closePath()
  }
  function gradient(ctx,spec){
    const [x,y,x2,y2,...stops]=spec
    const g=ctx.createLinearGradient(x,y,x2,y2)
    stops.forEach((color,i)=>g.addColorStop(i/(stops.length-1),color))
    return g
  }

  function blinkEye(ctx,scene,eye,p){
    const top=eye.top.map((v,i)=>mix(v,eye.shut[i],p))
    const low=eye.low.map((v,i)=>mix(v,eye.shut[i],p*p))
    const [x,y,a,b,u,v,X,Y]=top
    const side=Math.sign(x-X)
    const w=Math.hypot(x-X,y-Y)
    const d=(w*.094+1.25)*(1.38-.65*Math.sqrt(p))
    const skin=gradient(ctx,eye.tint)
    const alpha=ctx.globalAlpha
    ctx.save()
    ctx.globalAlpha=alpha*smooth(Math.min(1,p*13))
    // Clip the bare skin and its shading to the hand-traced outline minus
    // the changing aperture. No copy of the background is needed.
    ctx.save()
    ctx.beginPath()
    contour(ctx,eye.mask)
    if(p<.93){
      ctx.moveTo(x,y)
      curve(ctx,top)
      ctx.lineTo(low[6],low[7])
      ctx.bezierCurveTo(low[4],low[5],low[2],low[3],low[0],low[1])
      ctx.closePath()
    }
    ctx.clip('evenodd')
    ctx.fillStyle=skin
    ctx.fillRect(x-160,y-160,320,320)
    ctx.fillStyle=gradient(ctx,eye.ambient)
    ctx.fillRect(x-160,y-160,320,320)
    const [mx,my]=point(top,.52)
    const shadow=ctx.createRadialGradient(mx,my,0,mx,my,.51*w)
    shadow.addColorStop(0,'rgba(160,53,55,.17)')
    shadow.addColorStop(1,'rgba(186,47,54,0)')
    ctx.fillStyle=shadow
    ctx.fillRect(x-160,y-160,320,320)
    // The upper eyelid catches a narrow line of ambient light.
    ctx.lineWidth=d*.32
    ctx.strokeStyle=gradient(ctx,[x,y,X,Y,'#fff2e000','#fff2e069','#fff2e069','#fff2e000'])
    ctx.beginPath()
    ctx.moveTo(x,y-d)
    curve(ctx,top,-1.7*d)
    ctx.stroke()
    ctx.lineWidth=Math.max(1,d*.22)
    ctx.strokeStyle=gradient(ctx,[x,y,X,Y,'#99363800','#99363862','#99363852','#99363800'])
    ctx.beginPath()
    ctx.moveTo(x,y-d*1.65)
    curve(ctx,top,-2.35*d)
    ctx.stroke()
    ctx.restore()

    for(const [color,points] of eye.fringe){
      ctx.fillStyle=color
      ctx.beginPath()
      contour(ctx,points)
      ctx.fill()
    }
    ctx.save()
    ctx.globalAlpha*=.67*(1-p)
    ctx.lineWidth=1.2
    ctx.strokeStyle=scene.edge
    ctx.beginPath()
    ctx.moveTo(low[0],low[1])
    curve(ctx,low)
    ctx.stroke()
    ctx.restore()

    const wingX=x+side*w*.22, wingY=y+mix(-.13,.046,p)*w
    ctx.fillStyle=gradient(ctx,[x,y,X,Y,scene.edge,scene.ink,scene.ink,scene.edge])
    ctx.beginPath()
    ctx.moveTo(wingX,wingY)
    ctx.quadraticCurveTo(x+side*d,y+d*.25,x,y)
    curve(ctx,top)
    ctx.bezierCurveTo(u,v-d*.67,a,b-d*1.43,x,y-d*.65)
    ctx.quadraticCurveTo(x+side*d,y,wingX,wingY)
    ctx.fill()
    // Tapered lashes turn with the lid. Shorter toward the inner canthus.
    for(const [t,size] of [[.075,1.25],[.19,.99],[.35,.85],[.56,.64]]){
      const [tx,ty]=point(top,t)
      const [ex,ey]=point(top,t+.083)
      ctx.beginPath()
      ctx.moveTo(tx,ty-d*.24)
      ctx.quadraticCurveTo(tx,ty-d*.49,tx+side*d*(.87+p*.45)*size,ty+d*mix(-2.15,1.52,p)*size)
      ctx.quadraticCurveTo(tx+d*side*.16,ty-d*.11,ex,ey-d*.25)
      ctx.fill()
    }
    ctx.restore()
  }

  function sparkle(ctx,scene,eye,t,p){
    const [x,y,u,v,r]=eye.light
    const pulse=(1+Math.sin(t))*.5
    const k=(.55+.45*pulse)*(1-Math.min(1,p*5))
    if(!k) return
    ctx.save()
    ctx.globalAlpha*=k
    ctx.fillStyle=scene.glint
    ctx.beginPath()
    ctx.arc(u+1.4*Math.cos(t),v+.9*Math.sin(t),.86*r,0,Math.PI*2)
    ctx.fill()
    ctx.fillStyle='white'
    ctx.beginPath()
    ctx.arc(x+.47*Math.sin(t),y+.31*Math.cos(t),r*(.64+.45*pulse),0,Math.PI*2)
    ctx.fill()
    ctx.restore()
  }
  globalThis.drawEyes=function drawEyes(ctx,key,seconds){
    const scene=scenes[key]
    if(!scene) return
    const t=(seconds%12+12)%12
    const p=blink(scene.beats,t)
    for(const eye of scene.eyes){
      if(p>0) blinkEye(ctx,scene,eye,p)
      sparkle(ctx,scene,eye,t*Math.PI/2,p)
    }
  }
})()
