// Moving subjects on the 1672 × 941 artwork. The scene owns camera and backing.
;(function () {
  'use strict'
  const {sin,cos,PI}=Math, tau=2*PI
  const cycle=t=>t-12*Math.floor(t/12)
  const smooth=t=>t<=0?0:t>=1?1:t*t*(3-2*t)
  // Time-aware cubic interpolation. The last and first segments share a
  // tangent, including when sampling the ribbon before the first frame.
  function track(keys) {
    const n=keys.length
    const span=i=>cycle(keys[(i+1)%n][0]-keys[i][0])
    const speeds=keys.map((p,i)=>{
      const prev=(i+n-1)%n,next=(i+1)%n
      return p.map((_,j)=>(keys[next][j]-keys[prev][j])/(span(prev)+span(i)))
    })
    return seconds=>{
      const t=cycle(seconds)
      let i=0
      while(i+1<n&&keys[i+1][0]<=t)i++
      const j=(i+1)%n,dt=span(i),f=(t-keys[i][0])/dt,u=1-f
      const sample=k=>keys[i][k]*smooth(u)+keys[j][k]*smooth(f)
        +dt*f*u*(u*speeds[i][k]-f*speeds[j][k])
      return [sample(1),sample(2),sample(3)]
    }
  }
  const butterfly=track([
    [0,1051,442,1],[.78,1036,383,.97],[1.53,984,375,.93],
    [2.03,976,401,.94],[2.42,975,401,.94],[2.93,1023,355,.98],
    [3.72,1118,449,.92],[4.65,1239,396,.81],[5.35,1361,421,.7],
    [6.2,1489,351,.59],[6.94,1551,255,.52],[7.72,1427,233,.58],
    [8.45,1300,334,.71],[9.35,1225,405,.85],[10.33,1107,473,.94],
    [11.17,1049,414,1],[11.7,1057,428,1]
  ])
  const blossom=track([
    [0,1137,345,1],[.93,1265,382,.92],[1.94,1370,309,.79],
    [2.87,1295,231,.67],[3.82,1104,267,.75],[4.81,944,333,.91],
    [5.62,862,357,.97],[6.14,824,326,1.04],[6.75,883,261,.95],
    [7.67,1055,211,.76],[8.6,1181,278,.79],[9.53,1121,376,.91],
    [10.48,986,437,.96],[11.21,1029,396,1]
  ])
  const paths=new Map()
  function path(c,d,fill,stroke,width=1) {
    if(!paths.has(d))paths.set(d,new Path2D(d))
    const p=paths.get(d)
    if(fill){c.fillStyle=fill;c.fill(p)}
    if(stroke){c.lineWidth=width;c.strokeStyle=stroke;c.stroke(p)}
  }
  function dot(c,x,y,r,color){
    c.fillStyle=color
    c.beginPath()
    c.arc(x,y,r,0,tau)
    c.fill()
  }
  function glow(c,x,y,r,color){
    const g=c.createRadialGradient(x,y,0,x,y,r)
    g.addColorStop(0,color+'bf')
    g.addColorStop(.34,color+'57')
    g.addColorStop(1,color+'00')
    dot(c,x,y,r,g)
  }
  function gleam(c,x,y,r,color){
    c.save()
    c.translate(x,y)
    c.scale(r*.7,r)
    path(c,'M0-1 Q.07-.08 1 0 Q.07.08 0 1 Q-.07.08-1 0 Q-.07-.08 0-1Z',color)
    c.restore()
  }
  // A pair of tapering threads. Each grain is emitted at a past position on
  // the actual flight path. The plume keeps drifting even as the flower slows.
  function trail(c,route,t,ice){
    const color=ice?'#bcecff':'#fff499',light=ice?'#f2ffff':'#ffffd4'
    const life=ice?1.16:.72,phase=t*tau/12
    const [x,y,size]=route(t)
    const [u,v]=route(t-.24)
    const speed=Math.min(1,Math.hypot(x-u,y-v)/28)
    function point(f,s){
      const [a,b]=route(t-life*f)
      const curve=f*(2-f)*sin(10*f-phase*4+s*1.1)
      return [a+s*9*curve-12*f*f,b+f*f*29+curve*(ice?12:8)+s*f*7]
    }
    c.save()
    c.globalAlpha*=ice?.92:.78
    const alpha=c.globalAlpha
    for(const s of [-1,1]){
      let [a,b]=point(.1,s)
      for(let i=6;i<=50;i++){
        const f=i/50,[p,q]=point(f,s)
        c.globalAlpha=alpha*(1-f*f)*(.32+.68*speed)*(s===1?.94:.62)
        c.beginPath()
        c.moveTo(a,b)
        c.lineTo(p,q)
        c.lineWidth=(1-f)*size*(s===1?2.3:1.5)
        c.strokeStyle=s===1?light:color
        c.stroke()
        a=p;b=q
      }
    }
    const count=ice?84:54
    for(let i=0;i<count;i++){
      const f=(t*(ice?.75:1.25)+i*.618033989)%1,s=i%2?1:-1
      const [a,b]=point(f,s)
      const w=sin(i*38.71+phase*7)*.5+.5
      const p=a+(7+15*f)*cos(4.08*i+f*2.8),q=b+(4+13*f)*sin(7.47*i-f*2)
      c.globalAlpha=alpha*smooth(f*8)*(1-f*f)*(.45+.55*w)
      if(i%8===0){
        glow(c,p,q,6*size,color)
        gleam(c,p,q,(2+4*w)*size,'#ffffff')
      }else dot(c,p,q,(.34+1.1*w)*size,i%3?light:color)
    }
    c.restore()
  }

  function wing(c,side,beat,turn){
    const open=.5+.5*cos(beat+side*.11)
    c.save()
    // Foreshortening, sweep and a delayed lower lobe share a thorax hinge.
    const spread=.13+.87*Math.pow(open,.78)
    c.transform(side*spread*(1-side*.15*turn),.32*(1-open)+side*.09*turn,.14*turn,.83+.17*open,0,0)
    const silk=c.createLinearGradient(0,0,61,-102)
    silk.addColorStop(0,'#fffeda')
    silk.addColorStop(.3,'#dfff90ed')
    silk.addColorStop(.65,'#89ef81cf')
    silk.addColorStop(1,'#deff9df6')
    const bone='#fffff4'
    c.save()
    c.rotate(.09*sin(beat-.6))
    path(c,'M0-3 Q28-27 53-15 Q69-11 73 3 Q69 2 65 6 Q64 13 56 13 Q49 21 36 17 Q21 15 0-3Z',silk,bone,2.2)
    path(c,'M2-2 Q33-14 68 0 M31-8 Q43-10 49-15 M45-7 Q53-5 56 12 M36-8 Q32-1 38 16 M14-4 Q26 9 36 15',null,bone,1.65)
    path(c,'M55 6 Q73 18 90 18 Q85 22 82 21 Q62 15 55 6Z','#faffb3',bone,.95)
    path(c,'M45-5 Q51-4 54 5 Q46 4 45-5Z M22-2 Q30-2 34 9 Q25 6 22-2Z','#89cf79')
    c.restore()
    path(c,'M0 0 C-2-38 26-78 59-103 Q56-91 60-74 Q61-67 57-60 Q60-45 49-39 Q49-26 37-23 Q30-8 0 0Z',silk,bone,2.6)
    path(c,'M2-3 C32-32 38-71 56-97 M9-13 Q11-44 35-58 Q42-73 54-78 M16-22 Q33-39 49-39 M29-43 Q33-61 57-60 M32-49 Q32-67 38-80 M10-11 Q23-25 37-23 M21-32 Q23-47 15-55',null,bone,1.85)
    path(c,'M32-68 Q35-77 50-90 Q43-76 32-68Z M39-45 Q46-56 55-56 Q54-46 39-45Z M19-38 Q13-42 20-53 Q25-50 19-38Z M32-28 Q36-35 45-36 Q41-28 32-28Z','#7ac567de',bone,1.15)
    path(c,'M2-4 Q-1-34 24-62 Q11-40 12-29Z M4-2 Q23-11 33-20 Q25-7 4-2Z','#fffddd')
    for(const [x,y,r] of [[52,-68,3],[47,-72,1.7],[28,-56,2.4],[24,-49,1.3],[29,-19,1.7],[52,5,1.5]])dot(c,x,y,r,bone)
    c.restore()
  }
  function flutter(c,t){
    const [x,y,size]=butterfly(t),phase=t*tau/12
    const perch=smooth((t-1.45)/.56)*smooth((2.9-t)/.47)
    const turn=Math.tanh((butterfly(t+.24)[0]-butterfly(t-.24)[0])/27+1.35*cos(phase))
    const beat=29*phase+1.25*sin(3*phase)-1.2*sin(5*phase)
    trail(c,butterfly,t,false)
    c.save()
    c.translate(x,y+(3.2*sin(phase*8)+1.9*sin(beat))*(1-perch))
    c.scale(size,size)
    c.rotate(.08*sin(phase*3)-.12*turn)
    glow(c,0,-34,104,'#e1ff83')
    wing(c,turn>0?1:-1,beat,turn)
    wing(c,turn>0?-1:1,beat,turn)
    glow(c,0,0,33,'#fff78b')
    // Turn through the vertical, without collapsing the body to a line.
    c.rotate((turn-1)*1.01)
    path(c,'M-27 20 Q-24 11-5 0 Q10-10 19-8 Q28-7 20-2 L8 0 Q-7 8-27 20Z','#fffde4','#fff278',1.5)
    path(c,'M18-6 Q30-24 43-11 M17-7 Q24-23 32-22 M10 0 Q8 10 1 13 M7 2 Q7 14-1 18 M2 5 Q-7 12-6 20',null,'#fffec1',1.55)
    dot(c,20,-5,2.3,'#c09f36')
    dot(c,20,-6,.9,'#ffffff')
    c.restore()
  }

  function frost(c,t){
    const [x,y,size]=blossom(t),phase=t*tau/12
    const wake=smooth((t-5.56)/.61)*smooth((6.9-t)/.73)
    trail(c,blossom,t,true)
    c.save()
    c.translate(x,y)
    c.scale(size,size)
    glow(c,0,0,84+29*wake,'#98cfff')
    glow(c,0,0,40+16*wake,'#ffffff')
    c.rotate(.28*sin(phase*2))
    c.scale(.96+.04*cos(phase*3),.89+.1*cos(phase*4))
    c.rotate(phase*2+.41*sin(phase*3)-.06)
    const ice=c.createLinearGradient(0,0,54,0)
    ice.addColorStop(0,'#ffffff')
    ice.addColorStop(.34,'#cce6ffd8')
    ice.addColorStop(.69,'#a1c5ff83')
    ice.addColorStop(1,'#efffff')
    for(let i=0;i<5;i++){
      const a=i*tau/5
      c.save()
      c.rotate(a)
      const shine=Math.pow(.5+.5*cos(a+5*phase),4)
      path(c,'M0 0 Q15-19 34-12 Q45-9 57 0 Q47 3 38 9 Q17 20 0 0Z',ice,'#f7ffff',2)
      path(c,'M6-2 L24-11 18-5 26-1Z M28 1 L40-4 50-1 39 1Z M19 8 L27 2 37 3 28 10Z','#648bef93')
      path(c,'M20-5 L27-10 37-7 29-3Z M29 10 L38 1 42 4Z M39-8 L54 0 46-1Z','#e8fdffcb')
      path(c,'M1 0 Q24-1 53 0 M17 0 L27-8 M24 0 L37 8 M36 0 L45-4 M10 0 L18 7',null,'#f5ffff',1.3)
      for(const [u,v] of [[17,-3],[27,5],[31,-6],[39,3],[46,0]])dot(c,u,v,1,'#fff')
      glow(c,49,0,10+10*shine,'#c2f4ff')
      gleam(c,55,0,4+6*shine,'#ffffff')
      c.restore()
    }
    gleam(c,0,0,22+wake*16,'#ffffff')
    c.restore()
    if(wake>0){
      // A short spray of light reaches towards the fringe as her eyes reopen.
      const dt=t-5.56
      c.save()
      for(let i=0;i<19;i++){
        const f=(dt-i*.018)/.98
        if(f<=0||f>=1)continue
        c.globalAlpha=wake*sin(PI*f)
        const a=2.25+(i*1.364%1.7),r=27+(66+22*cos(i*19))*f
        const px=838+cos(a)*r,py=326+sin(a)*r+21*f*f
        glow(c,px,py,8,'#bef9ff')
        gleam(c,px,py,2+4*sin(7*i)**2,'white')
      }
      c.restore()
    }
  }

  // Each crane has a shoulder and a flexing wrist. Tips lag by a quarter
  // stroke while the bird banks, then fan out for the glide.
  function flightWing(c,lift,tip,far){
    c.save()
    if(far)c.transform(-.56,.12,0,.69,1,-2)
    const elbow=-9-6*(1-lift*lift),joint=-4-14*lift
    const end=joint-6*tip-2
    const wing=c.createLinearGradient(0,0,-30,end)
    wing.addColorStop(0,far?'#ebdff0':'#fff7fa')
    wing.addColorStop(.5,'#fff2de')
    wing.addColorStop(.77,'#d5c7d4')
    wing.addColorStop(1,'#776387')
    c.beginPath()
    c.moveTo(3,0)
    c.bezierCurveTo(-3,-3,elbow+7,joint-2,elbow,joint-3)
    c.quadraticCurveTo(-24,joint-4,-40,end-1)
    for(let i=0;i<6;i++){
      c.quadraticCurveTo(-31+i*2,joint+i*.4,-24+i,joint+i*.6)
      c.lineTo(-37+i*2.5,end+1+i*1.67)
    }
    c.quadraticCurveTo(-19,joint+2,-13,joint+5)
    c.lineTo(-5,1)
    c.closePath()
    c.fillStyle=wing
    c.fill()
    c.beginPath()
    c.moveTo(2,-1)
    c.bezierCurveTo(-4,-4,elbow+6,joint-3,elbow,joint-3)
    c.quadraticCurveTo(-23,joint-4,-37,end-1)
    c.lineWidth=1.35
    c.strokeStyle='#fff6cf'
    c.stroke()
    c.restore()
  }
  function crane(c,t,i){
    const u=cycle(t+4.05)/12,p=u*tau
    const phase=16*p+i*1.95+.9*sin(4*p)-3.17
    const glide=.82*smooth((sin(3*p+i*.93-.67)-.08)/.79)
    const lift=glide*.52+(1-glide)*cos(phase)
    const tip=glide*.11+(1-glide)*cos(phase-.98)
    const x=803+923*u+67*i
    const y=146-75*u+10*sin(p*2+2.1)+23*i+3*sin(phase-.84)*(1-glide)
    const scale=(.82+.22*sin(p-.7))*(1-i*.13)
    c.save()
    c.globalAlpha*=smooth(u/.105)*smooth((1-u)/.085)
    c.translate(x,y)
    c.scale(scale,scale)
    c.rotate(-.26+.045*sin(p*3))
    flightWing(c,lift,tip,true)
    path(c,'M-7 2 L-26 6 M-9 2 L-28 4',null,'#514361',1.2)
    path(c,'M-21 2 Q-8-3 1-3 Q13 0 27-5 L27-2 Q19 1 8 2 Q-4 6-13 3Z','#fff4ec')
    path(c,'M-19 2 Q-7 1 4 3 Q-7 6-19 2Z M9 1 Q16-1 24-2 Q17 1 9 2Z','#857496')
    path(c,'M23-3 Q25-7 29-5 L37-5 29-3 Q26-1 23-3Z','#ffe2aa')
    dot(c,26,-4.6,1,'#af5636')
    flightWing(c,lift,tip,false)
    c.restore()
  }
  const moonFlight=track([
    [0,808,315,1],[1.48,880,248,.94],[2.9,830,212,.8],
    [4.3,732,251,.69],[5.98,631,352,.63],[7.63,604,387,.74],
    [9.18,681,320,.86],[10.48,732,301,.95],[11.32,762,324,.98]
  ])
  // A curved shaft with asymmetrical vanes. Rotate each feather in its own
  // plane, so a wing passing edge-on still has volume at the wrist.
  function plume(c,x,y,u,v,width,bend,dark){
    const len=Math.hypot(u-x,v-y)
    c.save()
    c.translate(x,y)
    c.rotate(Math.atan2(v-y,u-x))
    c.scale(len,width)
    const g=c.createLinearGradient(0,-.2,1,.05)
    g.addColorStop(0,dark?'#787bd8':'#9395ed')
    g.addColorStop(.52,dark?'#b3baff':'#cad1ff')
    g.addColorStop(.91,'#fbfaff')
    g.addColorStop(1,'#ffffff')
    c.beginPath()
    c.moveTo(0,-.15)
    c.bezierCurveTo(.36,bend-.55,.93,bend-.57,.998,0)
    c.bezierCurveTo(1.02,.22,.58,bend+.84,0,.2)
    c.fillStyle=g
    c.fill()
    c.beginPath()
    c.moveTo(.12,0)
    c.quadraticCurveTo(.72,bend*1.36,.98,0)
    c.quadraticCurveTo(.72,bend*1.36+.18,.12,0)
    c.fillStyle='#ffffff88'
    c.fill()
    c.restore()
  }
  // Reference coordinates at the apex, relative to the scapula. The elbow
  // sweeps forward first, then the wrist, then each successive primary.
  const fan=[[-78,-134],[-87,-130],[-99,-108],[-101,-79],[-97,-58],
    [-88,-38],[-77,-21],[-67,-8],[-56,-2],[-44,5],[-32,7]]
  function doveWing(c,a,far){
    const lift=cos(a),sweep=sin(a),side=far?-1:1
    const arm=.83*lift+.17*side
    const wx=-19+10*sweep,wy=-44*arm
    c.save()
    c.translate(far?17:13,far?-11:-7)
    if(far)c.transform(.57,0,-.56*lift,.81,0,0)
    const tips=fan.map(([x,y],i)=>{
      const r=i/10,s=1-r
      const lag=a-.43*s
      const spread=1-.2*Math.max(0,-sweep)
      return [x*spread+13*sweep-19*s*sin(lag)**2,
        wy*s+(y+44*s)*(.83*cos(lag)+.17*side)-10*s*sin(lag)]
    })
    const down=Math.tanh(arm*2)
    for(let i=0;i<tips.length;i++){
      const t=i/10, k=1-t
      const [x,y]=tips[i]
      plume(c,wx*k-4,wy*k,x,y,(23-9*t)*(1-.31*sweep*sweep),
        (.87-1.29*t)*down,far)
    }
    for(let i=0;i<tips.length;i++){
      const t=i/10,k=1-t,[x,y]=tips[i]
      plume(c,wx*k*.71,wy*k*.68,x*.58,y*.59,14-5*t,-.12*down,true)
    }
    c.beginPath()
    c.moveTo(11,-2)
    c.bezierCurveTo(-10,-8*arm,wx+15,wy+3*arm,wx-12,wy-6*arm)
    c.quadraticCurveTo(wx-2,wy*.54,-12,1)
    c.quadraticCurveTo(-5,4,11,-2)
    const g=c.createLinearGradient(0,0,-29,wy)
    g.addColorStop(0,'#eef0ff')
    g.addColorStop(.55,'#a1a7f2')
    g.addColorStop(1,'#dfe3ff')
    c.fillStyle=g
    c.fill()
    c.beginPath()
    c.moveTo(13,-1)
    c.bezierCurveTo(-8,-8*arm,wx+15,wy+6*arm,wx-11,wy-5*arm)
    c.bezierCurveTo(wx+9,wy+6*arm,-12,4*arm,13,-1)
    c.fillStyle='#ffffffea'
    c.fill()
    c.restore()
  }
  function dove(c,t){
    const p=t*tau/12
    const [x,y,size]=moonFlight(t)
    const a=24*p+1.5*sin(3*p)+.55*sin(7*p)
    const bank=.085*sin(3*p)+.07*sin(2*p)
    c.save()
    for(let i=0;i<17;i++){
      const f=(t/1.5+i/17)%1,[u,v,s]=moonFlight(t-f*1.5)
      const X=u-56*s-114*f,Y=v+28*s+f*(29*sin(14*i)+12*sin(p*4+5*f))
      c.globalAlpha=.79*sin(PI*f)**2
      glow(c,X,Y,i%4?4:8,'#9c9bff')
      if(i%4)dot(c,X,Y,.82,'#ffffff')
      else gleam(c,X,Y,4,'#fffaff')
    }
    c.globalAlpha=1
    c.translate(x,y+3.6*size*(cos(a)-1))
    c.scale(size,size)
    c.rotate(bank+.029*sin(a))
    c.globalAlpha=.42
    glow(c,-12,-14,119,'#8f9fff')
    glow(c,-57,-85*cos(a),64,'#949bff')
    c.globalAlpha=1
    doveWing(c,a,true)
    c.save()
    c.rotate(.072*sin(a-.65)+.09*sin(2*p))
    for(let i=0;i<5;i++)
      plume(c,-1,7,-86+15*i,43+7*sin(i*.93),14,-.18,false)
    c.restore()
    path(c,'M4 16 L1 25 -6 29 M1 25 L-1 30 M7 16 L6 25 3 28',null,'#eda7a5',1.2)
    const g=c.createLinearGradient(18,-20,29,26)
    g.addColorStop(0,'#ffffff')
    g.addColorStop(.43,'#e2e5ff')
    g.addColorStop(.85,'#afb6f7')
    g.addColorStop(1,'#e5eaff')
    path(c,'M-38 22 Q-23 16 -12 5 C1-12 10-19 25-18 C34-18 39-29 48-28 Q58-28 60-18 C40-13 48 4 29 16 Q10 28-18 23 L-15 21Z',g,'#f3f5ff',1.3)
    path(c,'M-23 19 Q9 14 24-1 Q22 5 15 8 Q24 6 30 1 Q21 14-23 19 M19-11 Q32-11 45-22 Q34-10 28-9 L31-8 Q26-7 19-11','#ffffffaf')
    path(c,'M57-20 Q62-21 67-16 L57-17Z','#f39b9d','#fff1ea',.62)
    dot(c,50,-21,2.6,'#ffffff')
    dot(c,50,-21,1.96,'#38355a')
    dot(c,50.65,-21.8,.73,'#ffffff')
    doveWing(c,a,false)
    c.restore()
  }
  globalThis.drawMotif=function(c,image,key,seconds){
    if(key!=='ganyu'&&key!=='nahida'&&key!=='columbina')return
    const t=cycle(seconds)
    c.save()
    c.lineCap='round'
    c.lineJoin='round'
    if(key==='nahida')flutter(c,t)
    else if(key==='columbina')dove(c,t)
    else{crane(c,t,0);crane(c,t,1);frost(c,t)}
    c.restore()
  }
})()
