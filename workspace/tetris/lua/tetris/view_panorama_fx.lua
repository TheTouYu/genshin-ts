-- Foreground ink over the clean 1672 x 941 plates. Coordinates are local to
-- the painting. Every moving group is hinged on the centre of its first mark.
local sin,cos,pi,abs=math.sin,math.cos,math.pi,math.abs
local tau,deg=2*pi,180/pi
local function smooth(x)
  if x<0 then return 0 elseif x>1 then return 1 end
  return x*x*(3-2*x)
end
local function pulse(p) return (.5+.5*cos(p))^4 end
local function part(draw,id,x,y)
  local first=true
  local function mark(u,v,w,h,col,a,k)
    if first and (u~=0 or v~=0) then draw(id,x,y,1,1,0,0,'circle') end
    first=false
    draw(id,x+u,y+v,w,h,col,a or 0,k or 'circle')
  end
  local function put(move,u,v,a,s,r)
    move(id,u-x,v-y,a or 0,s or 1,r or s or 1)
  end
  return mark,put
end
local function pen(mark,x,y,u,v,w,col)
  mark((x+u)*.5,(y+v)*.5,math.sqrt((u-x)^2+(v-y)^2),w,col,deg*math.atan(v-y,u-x))
end
local function halo(e,d,col)
  for j=1,3 do
    local w=d*(1.31-.31*j)
    e(0,0,w,w,(j*j*5+9)*0x1000000+col)
  end
end
local function turn(x,y,a)
  return x*cos(a)-y*sin(a),y*cos(a)+x*sin(a)
end

-- Periodic Hermite splines from art/wallpapers/motif.js. Adjacent segments
-- share a tangent even when their keyframes are not evenly spaced.
local function track(points)
  local n=#points
  return function(t)
    t=t%12
    local i=1
    while i<n and points[i+1][1]<=t do i=i+1 end
    local a,b,c,d=points[(i-2)%n+1],points[i],points[i%n+1],points[(i+1)%n+1]
    local dt=(c[1]-b[1])%12
    local f=(t-b[1])/dt
    local h=f*f*(3-2*f)
    local l=dt*f*(1-f)^2/((c[1]-a[1])%12)
    local r=dt*f*f*(1-f)/((d[1]-b[1])%12)
    local function sample(j)
      return b[j]+h*(c[j]-b[j])+l*(c[j]-a[j])-r*(d[j]-b[j])
    end
    return sample(2),sample(3),sample(4)
  end
end
local butterfly=track{
  {0,1051,442,1},{.78,1036,383,.97},{1.53,984,375,.93},{2.03,976,401,.94},
  {2.42,975,401,.94},{2.93,1023,355,.98},{3.72,1118,449,.92},{4.65,1239,396,.81},
  {5.35,1361,421,.7},{6.2,1489,351,.59},{6.94,1551,255,.52},{7.72,1427,233,.58},
  {8.45,1300,334,.71},{9.35,1225,405,.85},{10.33,1107,473,.94},{11.17,1049,414,1},{11.7,1057,428,1}}
local blossom=track{
  {0,1137,345,1},{.93,1265,382,.92},{1.94,1370,309,.79},{2.87,1295,231,.67},
  {3.82,1104,267,.75},{4.81,944,333,.91},{5.62,862,357,.97},{6.14,824,326,1.04},
  {6.75,883,261,.95},{7.67,1055,211,.76},{8.6,1181,278,.79},{9.53,1121,376,.91},
  {10.48,986,437,.96},{11.21,1029,396,1}}
local flight=track{
  {0,808,315,1},{1.48,880,248,.94},{2.9,830,212,.8},{4.3,732,251,.69},
  {5.98,631,352,.63},{7.63,604,387,.74},{9.18,681,320,.86},{10.48,732,301,.95},{11.32,762,324,.98}}

local function trail(draw,route,life,col)
  local dots={}
  for i=1,8 do
    local e,m=part(draw,'trail'..i,route(0))
    e(0,0,13,13,col)
    e(0,0,5,8,0xfffffff6,6,'fourstar')
    dots[i]=m
  end
  return function(t,p,move)
    for i,m in ipairs(dots) do
      local f=(t*math.floor(12/life+.5)/12+i*.61803)%1
      local x,y,s=route(t-f*life)
      if route==flight then x,y=x-54*s-110*f,y+24*s+15*f*sin(p*4+i) end
      m(move,x+sin(i*9+f*5)*14*f,y+26*f*f+10*f*cos(i),i*40,.01+s*sin(pi*f))
    end
  end
end
local function glints(draw,list)
  local stars={}
  for i,q in ipairs(list) do
    local e,m=part(draw,'glint'..i,q[1],q[2])
    e(0,0,q[3]*1.8,q[3]*1.8,0x1cfff9db)
    e(0,0,q[3]*.76,q[3]*1.3,0xfffffff6,6,'fourstar')
    stars[i]=m
  end
  return function(p,move)
    for i,m in ipairs(stars) do
      m(move,list[i][1],list[i][2],7*sin(2*p+i),.04+pulse((2+i%4)*p+i*3.8))
    end
  end
end

local function moon(draw)
  local e,light=part(draw,'moon',446,139)
  halo(e,485,0xaeaaff)
  local ripples={}
  for i,q in ipairs{{110,525,1,.03},{200,503,.61,.28},{290,496,.43,.6}} do
    local ring,m=part(draw,'ripple'..i,q[1],q[2])
    ring(0,0,187,26,0x14abcfff)
    for k=0,5 do
      local a=k*tau/6+.24
      ring(94*cos(a),14*sin(a),k%3==0 and 25 or 57,1.65,0xbde2fbff,deg*math.atan(-.15*cos(a),sin(a)))
    end
    ripples[i]=function(t,move)
      local f=(t*.25+q[4])%1
      local s=q[3]*(.22+f)
      m(move,q[1],q[2],0,s,.01+s*smooth((1-f)/.15)*smooth(f/.08))
    end
  end
  local waves={}
  for i=1,11 do
    local x,y=330+103*sin(41*i),450+16*i
    local wave,m=part(draw,'wave'..i,x,y)
    wave(0,0,41,2.8,0xc4ebffff)
    wave(10,4,19,1.5,0xa9bcddff)
    waves[i]=function(p,move)
      m(move,x+11*sin(3*p+i),y+2*sin(5*p+i/3),0,.04+pulse((3+i%3)*p+i))
    end
  end
  local stars=glints(draw,{{607,112,12},{743,174,15},{924,34,10},{891,169,11},
    {1100,632,20},{1400,635,19},{117,693,23},{48,561,19},{349,864,22}})
  local streak,meteor=part(draw,'meteor',944,0)
  streak(0,0,11,16,0xfffffdff,9,'fourstar')
  streak(42,-24,102,2,0xabdbdfff,-30)
  streak(19,-11,59,3.5,0xb8cedcff,-30)
  local dust=trail(draw,flight,1.5,0x3a97bcff)
  local function wing(far)
    local f,m=part(draw,far and 'doveFar' or 'doveNear',808,315)
    local col=far and 0xffacaeea or 0xffcdd4ff
    f(0,0,44,27,col,25)
    for i,q in ipairs{{-78,-134},{-87,-121},{-99,-99},{-101,-76},{-96,-56},{-87,-38},{-73,-19},{-57,-7}} do
      local x,y=q[1],q[2]
      if far then x,y=x*.57-y*.56,y*.81 end
      local w=24-i
      pen(f,0,0,x,y,w,0xff9398db)
      pen(f,0,0,x-2,y-1,w-3,col)
      pen(f,x*.54,y*.54,x,y-1,w*.56,0xfff9faff)
    end
    pen(f,10,3,-21,-53,24,0xffeaeaff)
    pen(f,10,1,-21,-53,11,0xffffffff)
    return m
  end
  local far=wing(true)
  local body,dove=part(draw,'dove',808,315)
  body(0,0,161,128,0x17939bff)
  for i=0,4 do
    local u,v=-86+15*i,43+7*sin(i*.93)
    pen(body,-1,7,u,v,15,0xffb3b4f7)
    pen(body,0,6,u,v-2,9,0xfff7f9ff)
  end
  pen(body,5,14,0,29,2,0xfff59c97)
  body(9,4,77,37,0xffb3baf9,-17)
  body(11,1,69,34,0xffedefff,-18)
  pen(body,8,7,53,-23,25,0xfff9fbff)
  body(48,-18,25,22,0xffffffff)
  body(62,-18,6,13,0xffffa98d,100,'triangle')
  body(50,-21,4.6,4.6,0xff373560)
  body(51,-22,1.9,1.9,0xffffffff)
  local near=wing(false)
  return function(t,p,move)
    light(move,446,139,0,.79+.23*pulse(2*p))
    for _,m in ipairs(ripples) do m(t,move) end
    for _,m in ipairs(waves) do m(p,move) end
    stars(p,move)
    local z=math.max(0,math.min(1,(t-.47)/1.34))
    meteor(move,944-262*z,149*z,0,.002+sin(z*pi))
    dust(t,p,move)
    local x,y,s=flight(t)
    local a=24*p+1.5*sin(3*p)+.55*sin(7*p)
    local bank=.085*sin(3*p)+.07*sin(2*p)+.029*sin(a)
    y=y+3.6*s*(cos(a)-1)
    dove(move,x,y,deg*bank,s)
    local function flap(m,u,v,phase,sweep)
      local dx,dy=turn(u*s,v*s,bank)
      local lift=cos(phase)
      m(move,x+dx,y+dy,deg*bank-sweep*(1-lift),s,s*(.56+.44*abs(lift)))
    end
    flap(far,17,-11,a-.18,61)
    flap(near,13,-7,a,46)
  end
end

local function forest(draw)
  local sun,light=part(draw,'forestLight',1085,71)
  for i=0,3 do
    sun(-130+76*i,136,51+i*6,650,0x14fffee1,35)
    sun(-130+76*i,136,17,582,0x0ffefffa,35)
  end
  local lamp,lit=part(draw,'lamp',833,139)
  halo(lamp,147,0xffef92)
  local wash,book=part(draw,'book',795,777)
  halo(wash,233,0xffed7f)
  wash(0,0,267,42,0x40fffbaf,-17)
  wash(31,-9,116,5,0x85ffffec,-17)
  local drops={}
  for i=1,7 do
    local x,y=i<=4 and 1382+12*i or 1084+11*(i-5),i<=4 and 442 or 342
    local e,m=part(draw,'water'..i,x,y)
    e(0,0,2.4,35,0x74eaffff)
    e(1,17,4,5,0x9ee5feff)
    drops[i]=function(t,move)
      local u=(t*.75+i*.38)%1
      m(move,x+4*u,y+u*u*(i<=4 and 139 or 91),0,.02+sin(pi*u))
    end
  end
  local pages={}
  for i=1,9 do
    local e,m=part(draw,'page'..i,775,829)
    e(0,0,22,22,0x4afff88c)
    e(0,0,9,13,0xfffffecc,12,'fourstar')
    pages[i]=m
  end
  local stars=glints(draw,{{360,188,21},{561,560,18},{1128,330,13},{1346,557,21},
    {831,820,22},{766,709,16},{1446,242,14},{1610,441,16}})
  local gleam,finger=part(draw,'finger',970,418)
  halo(gleam,119,0xfff672)
  gleam(0,0,22,34,0xfffffff6,0,'fourstar')
  local dust=trail(draw,butterfly,.72,0x64ebff83)
  local function wing(side)
    local e,m=part(draw,side<0 and 'wingL' or 'wingR',1051,442)
    e(0,0,58,54,0x53e7ff6c)
    local function vein(x,y,u,v,w,col) pen(e,side*x,y,side*u,v,w,col) end
    vein(-4,0,80,2,39,0xfff9ffd8)
    vein(-4,0,76,2,34,0xff94bc31)
    vein(-3,0,71,2,29,0xffc9ed42)
    vein(32,2,89,17,9,0xffefffad)
    vein(6,0,61,9,2,0xfffdffdc)
    vein(-4,7,59,-102,45,0xffffffe8)
    vein(2,-1,59,-101,41,0xff9bbc38)
    vein(0,1,58,-100,36,0xffd8f457)
    vein(0,1,45,-86,26,0xffebff8c)
    vein(2,-5,70,-64,15,0xfffbffd5)
    vein(1,-3,61,-55,10,0xffc2e83a)
    vein(2,-2,49,-87,4,0xfffcffda)
    vein(22,-40,26,-70,2,0xfffeffd9)
    vein(27,-47,52,-62,2,0xfffeffd9)
    vein(12,-16,55,-29,2,0xfffeffd9)
    for i=1,5 do
      e(side*(44-i*1.8),-86+i*9,4,6,0xfffffff8,side*27)
    end
    e(side*60,3,9,9,0xffffffe7)
    e(side*60,3,5,5,0xff83b437)
    return m
  end
  local left,right=wing(-1),wing(1)
  local body,fly=part(draw,'butterfly',1051,442)
  halo(body,195,0xe4ff60)
  pen(body,-28,21,20,-10,9,0xff8eab35)
  pen(body,-28,19,20,-10,6,0xffffffe0)
  body(16,-8,10,10,0xffe7ef61)
  pen(body,16,-9,37,-18,1.7,0xffffffda)
  pen(body,16,-9,27,-28,1.7,0xffffffda)
  return function(t,p,move)
    light(move,1085,71,3*sin(p),1+.16*sin(2*p))
    lit(move,833,139,0,.87+.19*cos(3*p))
    book(move,795,777,0,.98+.18*cos(4*p))
    for _,m in ipairs(drops) do m(t,move) end
    for i,m in ipairs(pages) do
      local u=(t/4+i*.618)%1
      m(move,775+257*u+54*sin(i*9+u*5),829-395*u,deg*2*p,.02+sin(pi*u))
    end
    stars(p,move)
    dust(t,p,move)
    local x,y,s=butterfly(t)
    local perch=smooth((t-1.45)/.56)*smooth((2.9-t)/.47)
    local beat=29*p+1.25*sin(3*p)-1.2*sin(5*p)
    y=y+(3.2*sin(8*p)+1.9*sin(beat))*(1-perch)
    local facing=math.max(-1,math.min(1,(butterfly(t+.24)-butterfly(t-.24))/27+1.35*cos(p)))
    local a=deg*(.08*sin(3*p)-.12*facing)
    finger(move,970,418,0,.06+perch)
    fly(move,x,y,a,s)
    local function flap(m,side)
      local open=.5+.5*cos(beat+side*.11)
      m(move,x,y,a,s*(.13+.87*open^.78)*(1-side*.15*facing),s*(.83+.17*open))
    end
    flap(left,-1)
    flap(right,1)
  end
end

local function crane(draw,i)
  local id='crane'..(i+1)
  local function wing(far)
    local e,m=part(draw,id..(far and 'Far' or 'Near'),1090,130)
    local d=far and 1 or -1
    pen(e,3,1,d*10,-19,10,0xffedf4ff)
    for k=0,3 do
      pen(e,d*7,-11,d*(26-k*3),-32+k*5,5,0xff556583)
    end
    pen(e,d*5,-10,d*21,-26,9,far and 0xffd6def3 or 0xfffffbef)
    return m
  end
  local far=wing(true)
  local e,body=part(draw,id,1090,130)
  e(0,0,33,8,0xffcedcf3,-4)
  pen(e,-9,1,-32,5,1.8,0xff4e5b79)
  pen(e,-9,1,-32,7,1.8,0xff4e5b79)
  e(1,-1,32,7,0xfffffff7,-4)
  pen(e,8,0,25,-6,3.5,0xfffffff7)
  pen(e,24,-6,36,-7,1.7,0xff485377)
  e(24,-6,6,4,0xfffbcd88)
  local near=wing(false)
  return function(t,move)
    local u=(t+4.05)%12/12
    local p=tau*u
    local phase=16*p+i*1.95+.9*sin(4*p)-3.17
    local glide=.82*smooth((sin(3*p+i*.93-.67)-.08)/.79)
    local lift=glide*.52+(1-glide)*cos(phase)
    local tip=glide*.11+(1-glide)*cos(phase-.98)
    local x=803+923*u+67*i
    local y=146-75*u+10*sin(p*2+2.1)+23*i+3*sin(phase-.84)*(1-glide)
    local s=(.82+.22*sin(p-.7))*(1-i*.13)*smooth(u/.105)*smooth((1-u)/.085)+.01
    local a=deg*(-.26+.045*sin(p*3))
    body(move,x,y,a,s)
    local sweep=44*(1-lift)+7*(1-tip)
    near(move,x,y,a-sweep,s,s*(.58+.42*abs(lift)))
    far(move,x,y,a+sweep,s*.77,s*(.49+.33*abs(tip)))
  end
end
local function dawn(draw)
  local sun,light=part(draw,'sun',1525,196)
  halo(sun,380,0xffce85)
  sun(6,9,800,29,0x19ffffcf)
  sun(6,8,540,5,0x5affffe2)
  local mist={}
  for i=1,6 do
    local x,y=868+i*121,276+30*i
    local e,m=part(draw,'mist'..i,x,y)
    e(0,0,352,28,0x1efffcf4)
    e(-53,4,152,18,0x27fffefb)
    e(47,-5,201,7,0x35fff7dd)
    mist[i]=function(p,move)
      m(move,x+59*sin(p+.94*i),y+5*sin(2*p+i),0,.9+.2*cos(p*2+i))
    end
  end
  local first,second=crane(draw,0),crane(draw,1)
  local stars=glints(draw,{{664,738,22},{242,308,15},{881,435,16},{1237,226,13},
    {1549,156,18},{951,687,23},{1480,825,27},{1205,649,13},{281,706,18}})
  local dust=trail(draw,blossom,1.16,0x59bcecff)
  local frost={}
  for i=1,6 do
    local e,m=part(draw,'frost'..i,838,326)
    e(0,0,18,18,0x5de0ffff)
    e(0,0,5,14,0xffffffff,27,'fourstar')
    frost[i]=m
  end
  local e,ice=part(draw,'blossom',1137,345)
  halo(e,218,0x95dfff)
  for j=0,4 do
    local a=tau*j/5
    local function petal(x,y,w,h,c,angle,k)
      local u,v=turn(x,y,a)
      e(u,v,w,h,c,a*deg+angle,k)
    end
    petal(33,0,58,28,0xfaffffff,0)
    petal(34,0,51,24,0xff82ccf3,0)
    petal(37,-4,41,13,0xffc4f4ff,-5)
    petal(33,2,23,42,0xafecffff,90,'triangle')
    petal(27,0,39,2.2,0xffffffff,0)
    petal(31,-4,14,2,0xfffcfffe,-35)
    petal(31,4,14,2,0xfffcfffe,35)
    petal(58,0,9,16,0xfffdffff,0,'fourstar')
    petal(12,9,16,3.5,0xfffcffdc,36)
  end
  e(0,0,29,29,0xfff7fefa)
  e(0,0,17,17,0xff78caff)
  e(0,0,23,28,0xffffffff,16,'fourstar')
  return function(t,p,move)
    light(move,1525,196,0,.92+.14*sin(2*p))
    for _,m in ipairs(mist) do m(p,move) end
    first(t,move)
    second(t,move)
    stars(p,move)
    dust(t,p,move)
    local wake=smooth((t-5.56)/.61)*smooth((6.9-t)/.73)
    for i,m in ipairs(frost) do
      local r=math.max(0,t-5.56)*(50+12*i)
      m(move,838+r*cos(i),326+r*sin(i),i*54,.01+wake)
    end
    local x,y,s=blossom(t)
    local a=.28*sin(p*2)+p*2+.41*sin(p*3)-.06
    ice(move,x,y,a*deg,s*(.96+.04*cos(3*p)),s*(.89+.1*cos(4*p)))
  end
end

local function lantern(draw,i)
  local near=i<3
  local x=near and ({225,80,314})[i+1] or 201+178*sin(i*17)
  local s=near and ({1.06,.38,.54})[i+1] or .12+.045*sin(7*i)
  local e,m=part(draw,'lantern'..(i+1),x,220)
  if near then
    e(0,0,201,230,0x11ff7733)
    e(0,0,164,179,0x22ff7733)
    e(0,-3,92,99,0xffef6850)
    e(0,-36,87,27,0xfff8755c,0,'rect')
    e(0,-50,90,13,0xffffc676)
    e(0,-50,86,10,0xffdc4b40)
    e(0,-1,81,100,0xffffa263)
    e(0,8,69,78,0xffffda83)
    for k=-2,2 do
      pen(e,k*18,-55,k*10,41,1.7,0xb0c34a41)
    end
    e(0,42,57,22,0xffae4029)
    e(0,42,52,18,0xffffc86b)
    e(0,25,64,67,0x72fff68d)
    e(0,35,17,23,0xfffff8d4)
    e(0,58,3,15,0xffae3c2c,0,'rect')
    e(0,71,7,20,0xffeb5a35,0,'rect')
    e(0,62,12,4,0xffffce61)
  else
    e(0,0,197,204,0x45ff8739)
    e(0,0,79,96,0xffffc469,0,'rect')
  end
  return function(t,p,move)
    local u=(t/12+(near and .61-i/3 or .618*i))%1
    local y=near and 274-388*u or 220-285*u
    m(move,x+u*92+16*sin(2*p+i),y,deg*(.13*sin(2*p+i)+.21),.01+s*math.min(1,u*5,(1-u)*9))
  end
end

local function harbor(draw)
  local lamps={}
  for i=8,0,-1 do lamps[#lamps+1]=lantern(draw,i) end
  local waves={}
  for i=1,8 do
    local x,y=37+i*39,375+40*sin(i*17)
    local e,m=part(draw,'reflection'..i,x,y)
    e(0,0,23,13,0x85ffaf69)
    e(0,114,33,4,0xeeffd78a)
    waves[i]=function(p,move)
      m(move,x+3*sin(4*p+i),y+3*sin(p*3+i),0,.04+pulse((4+i%3)*p+i),1)
    end
  end
  local stars=glints(draw,{{785,770,36},{1324,133,20},{1188,503,23},{442,330,17},{1488,703,19}})
  local flare,guard=part(draw,'guard',782,767)
  halo(flare,246,0xe57bff)
  local arcs={}
  local function arc(index,branch)
    local e,m=part(draw,'bolt'..(#arcs+1),736-55*index,705)
    e(0,0,56,13,0x619941ff,0,'rect')
    e(0,0,56,5,0xbbd575ff,0,'rect')
    e(0,0,56,1.8,0xfffff3ff,0,'rect')
    local function point(k,p)
      local j=branch or k
      local x=736-55*j
      local y=695+x*.077+6*sin(j+p*14)+11*cos(p*12+j*9)
      if branch and k>0 then
        x=x-25*k+13*sin(p*22+k*6)
        y=y-(branch==5 and 43 or 26)*k+13*sin(24*p+4*k)
      end
      return x,y
    end
    arcs[#arcs+1]=function(p,power,move)
      local x,y=point(index,p)
      local u,v=point(index+1,p)
      local size=math.sqrt((u-x)^2+(v-y)^2)
      local strength=branch and (.01+power*.82) or (.27+.7*power+.12*sin(17*p+index))
      m(move,(x+u)/2,(y+v)/2,deg*math.atan(v-y,u-x),(size+2)/56,strength)
    end
  end
  for i=0,12 do arc(i) end
  for i=0,2 do arc(i,5) end
  for i=0,1 do arc(i,10) end
  local e,spark=part(draw,'spark',754,752)
  e(0,0,210,69,0x49d167ff)
  e(0,0,114,34,0x70efaaff)
  e(0,0,29,48,0xfffff9ff,16,'fourstar')
  return function(t,p,move)
    for _,m in ipairs(lamps) do m(t,p,move) end
    for _,m in ipairs(waves) do m(p,move) end
    stars(p,move)
    local power=(.5+.5*cos(3*p+2))^11+.7*(.5+.5*cos(5*p-1))^18
    guard(move,782,767,0,.65+.55*power)
    for _,m in ipairs(arcs) do m(p,power,move) end
    local v=(t/4+.31)%1
    local x=754*(1-v)
    spark(move,x,694+x*.078,4.46,.01+sin(pi*v))
  end
end

local palette={
  columbina={0xc4ded8ff,0xc49abcff,1225,308,-1},
  ganyu={0xc4fff7ed,0xc4ffc2d1,615,356,-1},
  keqing={0xc4ffb2ca,0xc4e179af,1171,323,1},
  nahida={0xc4cced69,0xc470aa4f,591,367,-1},
}
local function wind(draw,key)
  local c=palette[key]
  local petals={}
  for i=1,5 do
    local e,m=part(draw,'petal'..i,0,0)
    e(0,0,47,17,c[2],-3)
    e(-2,-3,42,9,c[1],-4)
    e(2,-1,36,1.7,0x9effffe9,-6)
    petals[i]=m
  end
  return function(t,p,move)
    for i,m in ipairs(petals) do
      local u=(t/12+i*.618)%1
      local x=(c[5]>0 and u or 1-u)*1950-130+50*sin(p*2+i)
      local y=32+159*i+117*(u-.5)+55*sin(p*2+i*3)
      local d=((x-c[3])/251)^2+((y-c[4])/186)^2
      local s=.01+(.9+.2*cos(i*7))*math.min(1,7*u,7*(1-u),math.max(0,d-.7))
      m(move,x,y,deg*(1.18*sin(i+2*p)+p+i),s,s*(.15+.78*abs(cos(i+3*p))))
    end
  end
end

local scenes={columbina=moon,nahida=forest,ganyu=dawn,keqing=harbor}
local function build(key,draw)
  if not scenes[key] then return function() end end
  local scene=scenes[key](draw)
  local petals=wind(draw,key)
  return function(t,move)
    t=(t or 0)%12
    local p=t*tau/12
    scene(t,p,move)
    petals(t,p,move)
  end
end
return {build=build}
