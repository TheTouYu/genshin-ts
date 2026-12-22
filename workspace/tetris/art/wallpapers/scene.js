// 1672 × 941 illustration space. All animation is a function of time in a 12 s loop.
;(() => {
  'use strict'
  const {sin,cos,PI,abs,pow,floor}=Math, tau=2*PI, W=1672,H=941
  const frac=x=>x-floor(x), noise=n=>frac(sin(n*78.233+17)*43758.5453)
  const pulse=(v,n=1)=>pow(.5+.5*cos(v),n)
  const patches={
    // Feather over the original subjects once. Keep all faces, hands and the
    // rest of the painted scenery at the original sampling resolution.
    nahida:[[1053,410,93,111]],
    ganyu:[[1139,343,84,79],[1069,400,86,24,-.31],[1012,418,60,15,-.39],
           [1110,117,52,33],[1178,137,48,32]],
    keqing:[[282,40,108,144,.19],[245,117,34,45],[183,161,37,42],
            [390,63,75,42,-.47],[357,117,53,41,-.35],[479,50,32,34],[548,26,21,27]]
  }
  const prepared=new WeakMap()
  function plate(image,key,clean){
    if(!clean||!patches[key])return image
    if(prepared.has(image))return prepared.get(image)
    const layer=new OffscreenCanvas(W,H), c=layer.getContext('2d')
    for(const [x,y,w,h,a=0] of patches[key]){
      c.save(); c.translate(x,y); c.rotate(a); c.scale(w,h)
      const g=c.createRadialGradient(0,0,0,0,0,1)
      g.addColorStop(0,'#fff'); g.addColorStop(.78,'#fff'); g.addColorStop(1,'#ffffff00')
      c.fillStyle=g; c.fillRect(-1,-1,2,2); c.restore()
    }
    c.globalCompositeOperation='source-in'; c.drawImage(clean,0,0,W,H)
    c.globalCompositeOperation='destination-over'; c.drawImage(image,0,0,W,H)
    c.globalCompositeOperation='source-over'; prepared.set(image,layer)
    return layer
  }
  // Premade halos avoid blurring a full-size canvas on every frame.
  const sprites=new Map()
  function glow(c,x,y,w,h,color,strength){
    if(strength<=.001)return
    let sprite=sprites.get(color)
    if(!sprite){
      sprite=new OffscreenCanvas(192,192)
      const s=sprite.getContext('2d'),g=s.createRadialGradient(96,96,0,96,96,96)
      for(const [f,a] of [[0,'ff'],[.12,'cf'],[.37,'62'],[.68,'1e'],[1,'00']])g.addColorStop(f,color+a)
      s.fillStyle=g;s.fillRect(0,0,192,192);sprites.set(color,sprite)
    }
    const a=c.globalAlpha
    c.globalAlpha=a*Math.min(1,strength); c.drawImage(sprite,x-w,y-h,2*w,2*h); c.globalAlpha=a
  }
  function line(c,x,y,x1,y1,col,w){
    c.strokeStyle=col;c.lineWidth=w;c.beginPath();c.moveTo(x,y);c.lineTo(x1,y1);c.stroke()
  }
  function glint(c,x,y,r,a,col='#fff6d9'){
    if(a<.012)return
    c.save();c.translate(x,y);c.rotate(.12)
    glow(c,0,0,r*2.4,r*2.4,col,a*.62)
    c.globalAlpha*=a;c.fillStyle=col;c.beginPath()
    c.moveTo(0,-r);c.quadraticCurveTo(.08*r,-1,r*.65,0)
    c.quadraticCurveTo(.07*r,1,0,r);c.quadraticCurveTo(-.07*r,1,-r*.65,0)
    c.quadraticCurveTo(-.08*r,-1,0,-r);c.fill();c.restore()
  }
  function meteor(c,x,y,t,dx,dy){
    if(t<0||t>1)return
    const a=sin(PI*t)
    x+=dx*t;y+=dy*t
    const x0=x-dx*.31*a,y0=y-dy*.31*a
    const g=c.createLinearGradient(x0,y0,x,y)
    g.addColorStop(0,'#d3afff00');g.addColorStop(.8,'#96cfffad');g.addColorStop(1,'#fff4e7')
    c.save();c.globalAlpha=a;line(c,x0,y0,x,y,g,1.45);glint(c,x,y,6,a);c.restore()
  }
  function moon(c,p,t){
    glow(c,344,148,340,312,'#c4bcff',.08+.23*pulse(p*2))
    meteor(c,773,-9,(t-.43)/1.44,-245,122)
    meteor(c,688,38,(t-1.05)/1.14,-141,76)
    meteor(c,841,8,(t-7.65)/1.65,-324,133)
    for(let i=0;i<36;i++){
      const u=noise(i+19),x=65+u*720,y=noise(i+80)*380
      glint(c,x,y,3+noise(i+11)*6,pulse((i%4+2)*p+7*i,10)*.9,'#e3ecff')
    }
    // The reflection is made of broken horizontal crests, brighter near the moon.
    for(let i=0;i<110;i++){
      const v=noise(130+i),x=392+(noise(35+i)-.5)*(148+175*v)+sin(3*p+i)*9
      const y=481+v*186+sin(5*p+i/3)*2
      const a=pulse((3+i%3)*p+i,3)*(.3+.67*v)
      glow(c,x,y,5+noise(i)*26,1.4+v*2,'#fce2ff',a)
      if(i%11===0)glint(c,x,y,11,a)
    }
    // Phases start at the two fingertips. Broken arcs refract to rose and blue.
    c.save();c.translate(372,765);c.rotate(.056)
    for(let i=0;i<7;i++){
      const u=frac(t/4+(i%4)*.25+(i>3?.13:0))
      const r=(i<4?310:157)*(1-(1-u)**1.6)+6
      c.save();c.translate(i<4?0:81,i<4?0:10)
      c.globalAlpha=.85*pow(sin(PI*u),.64)*(1-.55*u)
      for(let k=0;k<9;k++){
        const a=2*p+.71*k+i*1.4+.12*sin(k*3+p*5)
        const x=r*cos(a),y=r*.147*sin(a)
        const g=c.createLinearGradient(x,y,x+Math.sign(-sin(a)||1)*22,y+3)
        g.addColorStop(0,'#e2e1ff22');g.addColorStop(.5,'#fff5f6');g.addColorStop(1,'#92ddff85')
        c.beginPath();c.ellipse(0,0,r,.147*r,0,a,a+.2+.27*noise(k+i*5))
        c.lineWidth=.65+1.45*noise(i*11+k);c.strokeStyle=g;c.stroke()
        glow(c,x,y,24,5,k%2?'#96dfff':'#fcaafe',.78)
      }
      c.restore()
    }
    for(let i=0;i<17;i++){
      const u=frac(t/2+i*.06), x=(noise(100+i)-.5)*u*95, y=-4*u*(1-u)*(12+noise(69+i)*36)
      glow(c,x,y,3,4,'#efffff',sin(PI*u))
    }
    c.restore()
    glow(c,371,766,92,35,'#ffc5f6',.48+.39*cos(6*p))
    glint(c,375,765,19,pulse(6*p,3))
    glint(c,1308,435,15,pulse(2*p+2,7));glint(c,616,597,11,pulse(3*p+3,12))
    glow(c,1290,124,102,78,'#d7d1ff',.22*pulse(3*p+2))
  }
  function lantern(c,x,y,scale,tilt,beat){
    c.save();c.translate(x,y);c.rotate(tilt);c.scale(scale,scale)
    glow(c,0,5,112,126,'#ff7733',.58)
    const g=c.createLinearGradient(-47,-45,26,48)
    ;['#ce494f','#ff8770','#ffe995','#ff9c53','#e75239'].forEach((k,i)=>g.addColorStop(i*.25,k))
    c.fillStyle=g;c.strokeStyle='#ffe492';c.lineWidth=1.8
    c.beginPath();c.moveTo(-46,-53);c.quadraticCurveTo(2,-64,46,-53)
    c.bezierCurveTo(56,-24,42,9,26,42)
    c.quadraticCurveTo(0,56,-26,42);c.bezierCurveTo(-42,9,-56,-24,-46,-53)
    c.fill();c.stroke()
    for(let j=-2;j<3;j++){
      c.beginPath();c.moveTo(j*17.1,-56);c.quadraticCurveTo(j*17,-6,j*9,45)
      c.strokeStyle='#b2383778';c.lineWidth=1.25;c.stroke()
    }
    // Warm folds in the paper and the bright underside of the bamboo hoop.
    for(let j=0;j<7;j++){
      c.beginPath();c.moveTo(-32+j,6+j*4);c.quadraticCurveTo(-8+j*4,-21+j*6,32-j,6+j*4)
      c.lineWidth=1.3;c.strokeStyle='#fffac93f';c.stroke()
    }
    c.beginPath();c.ellipse(0,42,26,10,0,0,tau)
    c.fillStyle='#ffca70';c.fill();c.strokeStyle='#ab3826';c.lineWidth=3;c.stroke()
    line(c,-16,35,0,48,'#d46434',2);line(c,16,35,0,48,'#d46434',2)
    glow(c,0,25,50,60,'#fff491',.7+.26*cos(beat))
    glow(c,0,35,16,18,'#fffbe6',.93)
    c.translate(0,50);c.rotate(.13*cos(beat*2/13))
    line(c,0,0,0,13,'#a63d32',2);line(c,-5,10,5,10,'#ffcf59',2)
    for(let j=-2;j<=2;j++)line(c,j,12,2.7*j,32-j*j,j%2?'#ec5333':'#ffbe52',2.4)
    c.restore()
  }
  function harbor(c,p,t){
    for(let i=18;i>=0;i--){
      const near=i<3, u=frac(t/12+(near?.61-i/3:noise(i+3)))
      const x=near?[225,80,314][i]:22+noise(i+29)*365
      const y=near?274-388*u:220-285*u,s=near?[1.06,.38,.54][i]:.035+.124*noise(i+23)
      c.save();c.globalAlpha=Math.min(1,u*5,(1-u)*9)*(near?.96:.87)
      lantern(c,x+u*92+16*sin(2*p+i),y,s,.13*sin(2*p+i)+.21,13*p+i)
      c.restore()
    }
    for(let i=0;i<42;i++){
      const x=73+noise(i+3)*547,y=335+noise(i+258)*92
      glow(c,x,y,17,11,'#ff9955',pulse((3+i%3)*p+i,7)*.73)
      if(x<369)glow(c,x,y+114+sin(p*4+i)*6,22,2.5,'#ffd391',pulse((4+i%3)*p+i,3))
    }
    // Current follows the cutting edge, with occasional branches to the sky.
    const current=pulse(p*3+2,11)+.7*pulse(5*p-1,18)
    const v=frac(t/4+.31), x=754*(1-v)
    c.save();c.globalCompositeOperation='screen'
    glow(c,782,767,144,131,'#e57bff',.37+.55*current)
    glow(c,x,694+x*.078,135,42,'#d167ff',sin(PI*v))
    glint(c,x,694+x*.078,24,sin(PI*v))
    for(let j=0;j<4;j++){
      const x0=736-174*j
      const power=.21+.64*current+.15*sin(17*p+3*j)
      const pt=(k)=>[x0-k*16,695+(x0-k*16)*.077+6*sin(k+j+p*14)+11*cos(p*12+k*9+j)]
      c.beginPath();c.moveTo(...pt(0))
      for(let i=1;i<=13;i++){
        const [x1,y1]=pt(i);c.lineTo(x1,y1)
        if(i===6){
          for(let h=1;h<=7;h++)c.lineTo(x1-h*20+11*sin(p*22+h*6),y1-h*(j===1?25:13)+12*sin(24*p+h*4))
          c.moveTo(x1,y1)
        }
      }
      for(const [width,color,a] of [[11,'#9941ff',.34],[4,'#d575ff',.6],[1.45,'#ffecff',.98]]){
        c.lineWidth=width;c.strokeStyle=color;c.globalAlpha=Math.min(1,power*a);c.stroke()
      }
    }
    c.restore()
    glint(c,785,770,27,pulse(3*p+2,6))
    glint(c,1324,133,15,pulse(2*p-.3,9));glint(c,1188,503,14,pulse(3*p-1.7,9))
  }
  function forest(c,p,t){
    // Light under branches and falling water.
    for(let i=0;i<9;i++){
      const x=1090+i*61+sin(2*p+i)*22,y=21+noise(i+51)*83
      c.save();c.translate(x,y);c.rotate(.61+.055*cos(p+i))
      glow(c,0,30,26+noise(i)*58,450,'#fff4b4',.14+.23*pulse(3*p+i))
      c.restore()
    }
    for(let i=0;i<42;i++){
      const side=i%3!==0, u=frac(t*(side?6:5)/12+noise(i))
      const x=side?1389+42*noise(i+101):1084+26*noise(i+90)
      const y=(side?442:342)+u*(side?153:96)
      glow(c,x,y,2.1,29,'#baffff',.48*sin(PI*u))
    }
    glow(c,833,139,91,143,'#ffce73',.21+.28*pulse(3*p))
    glow(c,795,777,212,156,'#fff072',.26+.43*pulse(2*p+.5))
    glow(c,970,418,87,68,'#cef978',.8*pulse(p-1.08,7))
    for(let i=0;i<38;i++){
      const u=frac(t/6+noise(i+76)), d=i%2?1:-1
      const x=775+u*257+24*sin(8*u+i)+d*noise(i)*u*56
      const y=829-u*395+23*sin(u*5+i)
      glint(c,x,y,5+6*noise(i+3),sin(PI*u)**1.7,'#fff392')
    }
    for(let i=0;i<14;i++){
      const u=frac(t/6+i*.073),x=975+u*662,y=434+50*sin(u*4.6+1.13)-130*u+28*sin(6*u+i)
      glint(c,x,y,10,sin(PI*u)**1.7,'#fff67d')
    }
    glint(c,360,188,16,pulse(2*p+1,11));glint(c,561,560,14,pulse(3*p+4,9))
  }
  function dawn(c,p,t){
    const wake=pulse(p-3.6,9)
    glow(c,1525,196,442,303,'#ffbd74',.24+.32*wake)
    glow(c,1531,205,439,16,'#fff8c4',.38+.52*pulse(p-3,3))
    for(let i=0;i<15;i++){
      const u=frac(t/12+noise(30+i))
      const x=880+900*u, y=286+noise(i+11)*211+sin(p+4*i)*8
      glow(c,x,y,220,15+noise(i)*51,'#fff2f4',.22*sin(PI*u))
    }
    glow(c,676,724,78,85,'#ffcd64',.18+.36*wake)
    glint(c,664,738,19,pulse(3*p+2,8));glint(c,242,308,13,pulse(2*p-1,12))
    for(let i=0;i<32;i++){
      const x=noise(i+3)*1680,y=836+noise(i+201)*104
      glint(c,x,y,5+noise(i+10)*11,pulse(p*3-x/111,7)*.86,'#e7ffff')
    }
  }
  const palette={
    columbina:['#ded8ff','#9abcff','#fff8ff',1120,243,1],
    ganyu:['#fff7ed','#ffc2d1','#fff3c6',615,356,-1],
    keqing:['#ffb2ca','#e179af','#ffdda2',1171,323,1],
    nahida:['#cced69','#70aa4f','#fffc92',591,367,-1]
  }
  function wind(c,key,p,t){
    const [light,dark,spark,cx,cy,d]=palette[key]
    for(let i=0;i<105;i++){
      const u=frac(noise(i+160)+t/12), r=noise(i+127), close=i<6, petal=i<21
      // Drift near to far at different speeds. Hide the wrap and keep eyes clear.
      const travel=close?u:frac(u*.56+.64*noise(i+13))
      const x=petal?(d>0?travel:1-travel)*1950-130+50*sin(2*p+i):r*1780-54+46*sin(p+i)
      const y=petal?106+noise(101+i)*805+117*(u-.5)+55*sin(p*2+i*3):965-991*u+13*sin(4*p+i)
      const distance=((x-cx)/251)**2+((y-cy)/186)**2
      const fade=Math.min(1,7*u,7*(1-u),Math.max(0,distance-.7))
      if(fade<.01)continue
      if(!petal){
        const a=pulse(p*(2+i%5)+i*4,2)*fade
        glow(c,x,y,3+r*10,3+r*10,spark,.72*a)
        glow(c,x,y,1.7+r*2,1.7+r*2,'#fffdea',a)
        continue
      }
      const s=(close?16:5)+r*(close?16:8)
      c.save();c.translate(x,y);c.rotate(sin(i+p*2)*1.18+p+i)
      c.globalAlpha=fade*(close?.77:.68)
      glow(c,0,0,s*2,s,light,.42)
      c.scale(s,s*(.15+.78*abs(cos(i+3*p))))
      c.beginPath();c.moveTo(-1,0)
      c.bezierCurveTo(-.62,-.56,.31,-.64,1,-.16)
      c.bezierCurveTo(.66,-.07,.56,.66,-1,0)
      const g=c.createLinearGradient(0,-.48,0,.24)
      g.addColorStop(0,light);g.addColorStop(.64,dark);g.addColorStop(1,light)
      c.fillStyle=g;c.fill()
      c.beginPath();c.moveTo(-.93,0);c.quadraticCurveTo(.05,-.27,.96,-.14)
      c.lineWidth=.047;c.strokeStyle=light;c.stroke()
      c.restore()
    }
  }
  const layers={nahida:forest,columbina:moon,ganyu:dawn,keqing:harbor}
  function draw(ctx,image,key,seconds,clean){
    const t=((seconds%12)+12)%12,p=t*tau/12
    const focus=palette[key], side=focus[5]
    const z=Math.max(ctx.canvas.width/W,ctx.canvas.height/H)*(1.027+.017*sin(p-.6))
    ctx.save()
    try{
      ctx.translate(ctx.canvas.width/2,ctx.canvas.height/2)
      ctx.scale(z,z);ctx.translate(-W/2+side*6*cos(p),-H/2+3*sin(p*2))
      ctx.drawImage(plate(image,key,clean),0,0,W,H)
      ctx.lineJoin='round';ctx.lineCap='round'
      globalThis.drawEyes(ctx,key,t)
      globalThis.drawBreeze(ctx,key,t)
      layers[key](ctx,p,t)
      globalThis.drawMotif(ctx,image,key,t)
      wind(ctx,key,p,t)
    }finally{ctx.restore()}
  }
  globalThis.Wallpaper=Object.freeze({draw,duration:12})
})()
