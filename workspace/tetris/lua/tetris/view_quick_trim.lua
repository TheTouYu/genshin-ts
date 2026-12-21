-- Shared motifs in 1600 × 900 design coordinates. The parent performs the one scale.
local M={}
-- One transform per contiguous group of the 1672 × 941 painting. The actual
-- controls are siblings, so the back hair can follow the head from behind
-- the torso and the forearm still passes in front of both.
function M.cast(layer,rect,s,cover)
  local ux,uy=1600/1672,900/941
  local px,py=s*ux,s*uy
  local park=layer.h+900*s
  local rig={}
  local function pivot(name,x,y)
    local p={name=name,x=x*px,y=-y*py}
    rig[name]=p
    return p
  end
  -- Landmarks use native pixels in actors.png (L) and keqing-side.png (R).
  -- Match tools/quick-wallpaper.mjs. Gems use stage coordinates.
  local function stage(side,x,y)
    if side=='L' then return .72*x-15,.72*y+96 end
    return 1258+.51*x,123+.51*y
  end
  local function actor(side,sign)
    local left=side=='L'
    local function joint(key,x,y,u,v)
      return pivot(key..side,stage(side,left and x or u,left and y or v))
    end
    return {sign=sign,
      body=joint('body',351,1005,586,1280),head=joint('head',370,560,501,620),
      tail=joint('tail',188,233,546,277),lock=joint('lock',363,192,349,191),
      flower=joint('flower',206,267,656,233),hand=joint('hand',320,913,312,1210),
      lash=joint('lash',401.5,423,404,462),look=joint('look',401.5,423,404,462),
      blink=joint('blink',401.5,423,404,462),smile=joint('smile',425,498,438,563),
      gem=left and pivot('square',377,511) or pivot('hook',1316,459)}
  end
  local left,right=actor('L',1),actor('R',-1)
  local function mount(p,shift)
    local n=rect('actor.'..p.name,p.x/s,-p.y/s,1,1,0)
    n.joint=p.name
    n.pos[2]=n.pos[2]-(shift or 0)
    p.slot=#layer
  end
  -- Keep the face visible through the lash shadow. On a blink only the
  -- open-eye groups move off-screen, with no skin-coloured cover patches.
  local function lid(side,p,cx,cy,width,slope,outer,ink)
    if not p.slot then mount(p,park) end
    local x,y=stage(side,cx,cy)
    local w=width*(side=='L' and .72 or .51)
    local rad=math.rad(slope)
    local sn,cs=math.sin(rad),math.cos(rad)
    local function stroke(k,dx,dy,a,b,c,angle)
      local u,v=x+dx*cs+dy*sn,y+dy*cs-dx*sn
      local n=rect('lid'..cx..k,ux*u,uy*v,ux*a,uy*b,c,true,nil,slope+angle)
      n.mount=p.slot
      n.pos[2]=n.pos[2]-park
    end
    stroke('shade',0,2,w*.97,10,0x50e69b97,0)
    stroke('a',-w*.2,0,w*.59,5,ink,13)
    stroke('b', w*.2,0,w*.59,5,ink,-13)
    stroke('tip',outer*w*.42,.9,w*.31,3,ink,outer*17)
  end
  local strokes={}
  for i=#layer,1,-1 do strokes[i],layer[i]=layer[i],nil end
  for i,n in ipairs(strokes) do
    local p=rig[cover[i][8]]
    if p then
      if not p.slot then
        -- Place the closed eyes behind the same fringe as the open eyes.
        if p==left.lash then
          lid('L',left.blink,337,434,72,9,-1,0xff562e22)
          lid('L',left.blink,466,412,55,10,1,0xff562e22)
        elseif p==right.lash then
          lid('R',right.blink,322,493,80,-16,-1,0xff4b2a44)
          lid('R',right.blink,486,432,97,23,1,0xff4b2a44)
        end
        mount(p)
      end
      n.mount=p.slot
    end
    layer[#layer+1]=n
  end

  -- All deltas are evaluated from the original anchors. No pose depends on
  -- the previous frame, including after suspending, resizing or skipping time.
  local sin,cos=math.sin,math.cos
  local function pose(move,p,parent,dx,dy,angle,sx,sy,shift)
    local x,y=p.x+dx*px,p.y+dy*py
    if parent then
      local u,v=x-parent.x,y-parent.y
      x=parent.wx+u*parent.cs-v*parent.sn
      y=parent.wy+u*parent.sn+v*parent.cs
      angle=angle+parent.angle
    end
    p.wx,p.wy,p.angle=x,y,angle
    local a=math.rad(angle)
    p.cs,p.sn=cos(a),sin(a)
    move(p.name,x-p.x,y-p.y+(shift or 0),angle,sx,sy)
  end
  local function ease(u)
    return u*u*(3-2*u)
  end
  local function beat(t,start,rise,hold,fall)
    local u=(t-start)%12
    if u<rise then return ease(u/rise) end
    u=u-rise-hold
    if u<=0 then return 1 end
    if u<fall then return 1-ease(u/fall) end
    return 0
  end
  local function act(t,move,a,phase,breath,blink)
    -- Eyes lead the turn. The forearm dips, then tosses the piece, and
    -- follows through while the other player takes her turn.
    local d=a.sign
    local focus=beat(phase,.28,.24,1.39,.44)
    local nod=beat(phase,.48,.67,.27,1.13)
    local dip=beat(phase,1.03,.49,.07,.4)
    local cast=beat(phase,1.61,.58,.24,1.38)
    local rise=beat(phase,1.78,.66,.31,1.21)
    local follow=beat(phase,2.12,.62,.46,1.59)
    local watch=beat(phase,6.12,.46,1.68,.88)
    local lean=beat(phase,6.43,.92,.54,1.32)
    local weight=sin(.81*t+d*.9)
    local wind=sin(.86*t-.2)+.14*sin(1.72*t+.2)
    local trail=sin(.86*t-.67)+.17*sin(1.72*t-.46)
    local sway=sin(breath-.59)
    -- Waist, neck, hair roots and elbows are fixed local pivots. In
    -- particular the right pigtails share a root behind the crown.
    pose(move,a.body,nil,.66*weight,2.65*sin(breath)+.62*(cast-dip),
      .14*weight+d*(.043*nod-.06*follow))
    pose(move,a.head,a.body,0,0,d*(.21*sway-1.18*nod+1.13*follow+.45*lean)+.12*wind)
    pose(move,a.tail,a.head,0,0,.42*trail+d*.19*(nod-follow))
    pose(move,a.lock,a.head,0,0,.31*wind+d*.09*(nod-follow))
    pose(move,a.flower,a.head,0,0,.25*wind+.09*trail)
    if blink>=0 and blink<.18 then
      move(a.lash.name,0,-park)
      move(a.look.name,0,-park)
      pose(move,a.blink,a.head,0,0,0,nil,nil,park)
    else
      move(a.blink.name,0,0)
      local wide=1-.13*math.max(0,1-math.abs(blink-.09)/.21)
      pose(move,a.lash,a.head,0,0,0,1,wide)
      pose(move,a.look,a.head,d*(1.1*watch-.69*focus+.21*weight),
        .76*rise-1.36*focus+.46*watch+.18*sway,0,1,wide)
    end
    pose(move,a.smile,a.head,0,0,0)
    pose(move,a.hand,a.body,0,0,d*(.18*sway-.31*dip+.91*cast+.15*lean))
    -- The piece carries the arc. Let it float towards the board on the
    -- upswing, clear of the jaw, without pulling the hand off its elbow.
    local float=1.78*t+d*.96
    local wave=sin(float)
    local lift=6.75*wave+1.7*wave*wave+9.8*rise-1.4*dip
    pose(move,a.gem,a.hand,d*(2.7*sin(float*.57)+6.6*rise),
      lift,d*(3.13*sin(float-.37)+3.4*rise-1.6*dip))
    return a.gem.wx-a.gem.x,a.gem.wy-a.gem.y
  end
  function layer.pose(t,move)
    if not t then
      for name in pairs(rig) do move(name,0,0) end
      return
    end
    local l,r=t%4.8,(t+1.07)%5.6
    local x,y=act(t,move,left,t,1.56*t,l-1.2)
    local u,v=act(t,move,right,t+6,1.34*t+2.06,r-3.6)
    return x,y,u,v
  end
end

-- Read actual effect ages. No new timers or packet replay on late snapshots.
function M.react(q,side,g,x,y,r)
  local a=q.arena
  local cast=g and ((a.myGroup==g and q.bloom and q.bloom.age) or (g.skillDuration or 0)-(g.skillLeft or 0))
  local function jump(t)
    return math.sin(math.pi*t)
  end
  if cast and (g.skillLeft or 0)>0 and cast>=0 and cast<.58 then
    local k=jump(cast/.58)
    return x,y-r*.26*k,r*(1+.14*k),-12*math.sin(cast/.58*2*math.pi)*k
  end
  for _,e in ipairs(a.effects or {}) do
    if e.board==side and e.kind=='clear' and e.t>=0 and e.t<e.dur then
      local k=jump(e.t/e.dur)
      return x,y-r*.23*k,r*(1+.09*k),9*k
    end
  end
  local fx=a.combat and a.combat.fx
  for i=fx and #fx or 0,1,-1 do
    local e=fx[i]
    if e.board==side and e.age<.46 then
      local t=e.age/.46
      if e.kind=='hit' and (e.amount or 0)>0 then
        local shake=(1-t)*math.sin(5*math.pi*t)
        return x+r*.14*shake,y+r*.1*jump(t),r*(1-.08*jump(t)),-15*shake
      elseif e.kind=='heal' then
        return x,y-r*.16*jump(t),r*(1+.1*jump(t)),0
      elseif e.kind=='reaction' and not e.pulse then
        return x,y-r*.15*jump(t),r*(1+.09*jump(t)),12*jump(t)
      end
    end
  end
  return x,y,r
end
local ok,bottom=pcall(function() return Enum.ImageFillVerticalType.Bottom end)
local origin=ok and bottom or 'Bottom'
local radial,top=pcall(function() return Enum.ImageFillRadialType.Top end)
function M.new(C,rect,pill)
  local T={}
  local dark,teal,gold,white=C.ink,C.teal,0xffc68725,0xffffffff
  local ivory,sun=0xfffffcf4,0xffffe298
  function T.star(k,x,y,d,col)
    local node=rect(k,x,y,d,d*1.24,col)
    node.image.s='fourstar'
  end
  local function line(k,x,y,w,d,c,degrees)
    rect(k,x,y,w,d,c,false,nil,degrees)
  end
  function T.round(k,x,y,w,h,r,c)
    r=math.min(r,h/2,w/2)
    rect(k..'a',x,y,w-2*r+1,h,c)
    rect(k..'b',x,y,w,h-2*r+1,c)
    for i=-1,1,2 do for j=-1,1,2 do
      rect(k..i..'_'..j,x+(w/2-r)*i,y+(h/2-r)*j,r*2,r*2,c,true)
    end end
  end
  function T.panel(k,x,y,w,h,r,c)
    r=r or 18
    T.round(k..'out',x,y,w+6,h+6,r+3,0xfffffff7)
    T.round(k..'line',x,y,w+2,h+2,r+1,0xffd6a048)
    T.round(k..'base',x,y,w-2,h-2,r-1,c or ivory)
  end
  function T.diamond(k,x,y,r,c)
    line(k..'o',x,y,r,r,gold,45)
    line(k..'l',x,y,r*.77,r*.77,sun,45)
    line(k..'i',x,y,r*.55,r*.55,c or teal,45)
    T.star(k..'s',x,y-r*.09,r*.35,white)
  end
  function T.flourish(k,x,y,dir,f)
    local l=f or 1
    line(k..'wire',x,y,l*93,2,gold)
    for i=-1,1,2 do
      rect(k..'e'..i,x+dir*i*10*l,y+i*3*l,32*l,13*l,gold,true,nil,dir*26)
      rect(k..'j'..i,x+dir*i*10*l,y+i*3*l,27*l,9*l,teal,true,nil,dir*26)
    end
    line(k..'vein',x,y,75*l,2,sun)
    T.star(k..'p',x+dir*32*l,y,14*l,gold)
  end
  -- Large stationary cards sit behind their contents. Five nested fills
  -- preserve the original border widths. The corner leaves meet at the tip.
  function T.cardFrame(k,x,y,w,h,fill,edge,hasTip)
    local colors={gold,sun,white,edge,fill}
    for n,pad in ipairs{16,13,9,5,0} do
      rect(k..'band'..n,x,y,w+pad,h+pad,colors[n])
    end
    for i=-1,1,2 do for j=-1,1,2 do
      local id=k..i..':'..j
      local u,v=x+i*w/2,y+j*h/2
      for a=0,1 do
        local cx,cy=u-i*(5+18*a),v-j*(23-18*a)
        local rot=-i*j*(65-40*a)
        rect(id..'leafG'..a,cx,cy,39,14,gold,true,nil,rot)
        rect(id..'leaf'..a,cx,cy,32,8,edge,true,nil,rot)
      end
      line(id..'jewel',u,v,17,17,gold,45)
    end end
    if hasTip then return end -- the ballot already puts its jewel here
    line(k..'base',x,y+h/2+4,20,20,gold,45)
    line(k..'inset',x,y+h/2+4,12,12,edge,45)
  end
  function T.frame(k,x,y,w,h,fill,edge,ornate)
    local r=ornate and 34 or 16
    T.round(k..'out',x,y,w+16,h+16,r+6,gold)
    T.round(k..'shine',x,y,w+13,h+13,r+5,sun)
    T.round(k..'trim',x,y,w+9,h+9,r+3,white)
    T.round(k..'color',x,y,w+5,h+5,r,edge or teal)
    T.round(k..'body',x,y,w,h,r-2,fill)
    for i=-1,1,2 do for j=-1,1,2 do
      local id=k..i..':'..j
      local u,v=x+i*(w/2-2),y+j*(h/2-2)
      local s=ornate and 1.3 or .76
      for a=0,1 do
        local dx,dy=(a*15+3)*s,((1-a)*15+3)*s
        local rot=a==0 and -i*j*65 or -i*j*25
        rect(id..'leafG'..a,u-i*dx,v-j*dy,30*s,11*s,gold,true,nil,rot)
        rect(id..'leaf'..a,u-i*dx,v-j*dy,26*s,7*s,sun,true,nil,rot)
        rect(id..'vein'..a,u-i*dx,v-j*dy,21*s,3*s,edge or teal,true,nil,rot)
      end
      T.diamond(id,u,v,13*s,edge)
    end end
    T.diamond(k..'bottom',x,y+h/2+4,ornate and 20 or 14,edge)
  end
  function T.arrow(k,x,y,dir,d,c,double)
    local t=d*.19
    line(k..'stem',x,y,d,t,c,0)
    for i=-1,1,2 do
      if i==dir or double then
        for a=-1,1,2 do
          local tag=k..i..'_'..a
          line(tag,x+i*.321*d,y+a*.173*d,.53*d,t,c,45*i*a)
          rect(tag..'cap',x+i*.145*d,y+a*.35*d,t,t,c,true)
        end
      end
      rect(k..'end'..i,x+i*d*.49,y,t,t,c,true)
    end
  end
  function T.turn(k,x,y,d,c)
    local r=d*.39
    for i=0,18 do
      local a=(i+1)*math.pi*.087
      rect(k..'p'..i,x+r*math.cos(a),y+r*math.sin(a),d*.21,d*.21,c,true)
    end
    line(k..'h',x+.3*d,y-.18*d,.43*d,d*.16,c,-18)
    line(k..'v',x+.48*d,y-.31*d,.16*d,.43*d,c,-18)
  end
  function T.eye(k,x,y,d)
    rect(k..'lens',x,y,d,d*.65,dark,true)
    rect(k..'white',x,y,d*.84,d*.51,white,true)
    rect(k..'dot',x,y,d*.39,d*.39,dark,true)
    rect(k..'glint',x+d*.05,y-d*.08,d*.1,d*.1,white,true)
    for side=-1,1,2 do line(k..side,x+side*d*.44,y,d*.2,d*.2,dark,45) end
  end
  function T.check(k,x,y,d)
    rect(k..'rim',x,y,d,d,ivory,true)
    rect(k..'bg',x,y,d-5,d-5,0xff06783f,true)
    line(k..'l',x-d*.14,y+d*.04,d*.29,d*.104,white,-46)
    line(k..'r',x+d*.083,y,d*.45,d*.104,white,48)
  end
  function T.book(k,x,y)
    for i=-1,1,2 do
      local id=k..i
      local u=x+i*18
      T.round(id..'rim',u,y,39,55,5,dark)
      T.round(id..'paper',u,y,34,50,4,0xfffff2c2)
      for n=1,3 do line(id..n,u,y-20+n*10,21,2,gold,i*10) end
      line(id..'page',u,y+26,36,3,dark,12*i)
    end
  end
  function T.timer(k,x,y,r)
    rect(k..'rim',x,y,r*2,r*2,dark,true)
    rect(k..'face',x,y,r*1.65,r*1.65,ivory,true)
    line(k..'hand',x,y-r*.34,r*.14,r*.78,dark,0)
    line(k..'short',x+r*.22,y+r*.14,r*.65,r*.14,dark,-33)
  end
  -- Reserve light and dark passes for a fine gold lip around every key.
  function T.rim(k,x,y,w,h)
    pill(k..'border',x,y,w+10,h+10,white)
    pill(k..'edge',x,y,w+7,h+7,gold)
    pill(k..'paper',x,y,w+4,h+4,ivory)
    pill(k..'wire',x,y,w-2,h-2,sun)
    pill(k..'in',x,y,w-5,h-5,ivory)
  end
  function T.projection(k,x,y,d)
    local edge=0xff48d892
    rect(k..'fill',x,y,d-3,d-3,0x4834e486)
    for i=-1,1,2 do
      for j=-1,1 do
        line(k..'x'..i..'_'..j,x+j*d*.29,y+i*(d-2)/2,d*.232,1.75,edge,0)
        line(k..'y'..i..'_'..j,x+i*(d-2)/2,y+j*d*.29,1.75,d*.232,edge,0)
      end
    end
  end
  function T.marker(x,y)
    pill('ownFlag',x,y,55,35,0xff007150)
    line('ownPointer',x,y+16,15,15,0xff007150,45)
    T.star('ownStar',x-30,y+33,15,0xffffcf26)
    T.star('ownGlint',x+29,y+25,11,0xffffeb50)
  end
  function T.skill(k,x,y,r,charge,art)
    local frac=math.min(1,math.max(0,charge))
    for i=1,4 do
      local d=2*r+4-i*3
      rect(k..'outer'..i,x,y,d,d,({white,gold,sun,teal})[i],true)
    end
    local scale=(r-4)*2.2/960
    -- Only the reservoir gets a vertical clip. Large fitted ellipses would
    -- otherwise turn green in a single jump when the level reaches the center.
    local diameter=(r-5)*2
    rect(k..'empty',x,y,diameter,diameter,0xff144438,true)
    local water=rect(k..'water',x,y,diameter,diameter,0xff60b519,true)
    water.fill={mode='v',type=origin,amount=frac}
    if frac>0 and frac<1 then
      local w=diameter*math.sqrt(4*frac*(1-frac))
      local level=y+diameter*(.5-frac)
      rect(k..'surface',x,level,w,7,0x9bedff4f,true)
      rect(k..'light',x,level,w,2,0xfffffe9b,true)
    end
    if T.emblem then T.emblem(k,x,y,r)
    else T.insignia(k,x,y,scale,art) end
    T.diamond(k..'shoe',x,y+r-1,r*.24,teal)
    T.star(k..'spark',x+r*.8,y-r*.58,r*.32,white)
  end
  function T.arc(k,x,y,r,value,color)
    local node=rect(k,x,y,2*r,2*r,color,true)
    node.image.s='ring'
    node.fill={mode='r360',type=radial and top or 'Top',amount=math.min(1,math.max(0,value))}
  end
  function T.leaf(k,x,y,d,angle)
    rect(k..'edge',x,y,d+3,d*.54,0xfffff9a2,true,nil,angle)
    rect(k,x,y,d,d*.42,0xff8fce18,true,nil,angle)
    rect(k..'stem',x,y,d,2,0xfff6ff91,true,nil,angle)
  end
  function T.heart(k,x,y,d)
    for j=-1,1,2 do
      rect(k..'lobe'..j,x+j*d*.215,y-d*.15,d*.58,d*.58,0xffff8530,true)
    end
    line(k..'tip',x,y+d*.045,d*.60,d*.60,0xffff8530,45)
    rect(k..'shine',x-d*.25,y-d*.26,d*.24,d*.11,white,true,nil,36)
  end
  function T.insignia(k,x,y,scale,art)
    for i,a in ipairs(art.skill) do
      local color=a[6]
      local lum=(((color>>16)&255)*2+((color>>8)&255)*5+(color&255))//8
      local alpha=math.max(0,math.min(255,(lum-111)*2))
      if lum<112 then alpha=math.min(136,(112-lum)*3) color=0x0c3e19 end
      local tint=(alpha<<24)|(color&0xffffff)
      rect(k..'m'..i,x+(a[1]-480)*scale,y+(a[2]-480)*scale,a[3]*scale,a[4]*scale,tint,not a[7],nil,a[5])
    end
  end
  return T
end
return M
