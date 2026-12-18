-- The local and network HUD consume the same confirmed takeover state.
-- No effect is initiated by the click or by a full charge alone.
local M={}
local sin,cos,pi=math.sin,math.cos,math.pi
local function clamp(x) return math.min(1,math.max(0,x)) end
-- Presentation lags a confirmed award, never the skill input or real cooldown.
local function energyTick(q,g,model,key,dt)
  local e=q.energy
  if not g then q.energy=nil return end
  local value,max=g.charge or 0,g.chargeMax or 40
  if not e or key~=e.key or e.max~=max or value<e.target then
    q.energy={key=key,max=max,target=value,shown=value}
    return
  end
  local gain=value-e.target
  if gain>0 then
    local row
    for _,fx in ipairs(model.effects or {}) do
      if fx.kind=='clear' and fx.board==g.board and fx.rows and fx.rows[1] then row=fx.rows[1] end
    end
    if gain>1 or (row and value==max) then
      -- Merge confirmations that arrive before the first particle lands.
      e.delta=(e.delta and e.age<.30 and e.delta or 0)+gain
      e.row,e.age,e.volt=row or 18,0,false
    elseif not e.age or e.age>=.46 or not e.delta then
      e.age,e.delta=0,nil
    end
    e.start,e.target=e.shown,value
  end
  if e.age then
    -- 镜像的技能量和反应可能相差一帧，不能只在加点当帧查一次。
    if e.delta and e.age<.3 and not e.volt then
      for _,fx in ipairs(model.combat and model.combat.fx or {}) do
        if fx.kind=='reaction' and fx.icon==103020 and fx.owner==g.board and fx.age<.4 then
          e.volt=true
          break
        end
      end
    end
    local delay=e.delta and .30 or 0
    local u=clamp((e.age-delay)/.16)
    e.shown=e.start+(e.target-e.start)*u*(2-u)
    e.age=e.age+dt
    if e.age>(e.delta and .94 or .18) then e.age,e.delta,e.shown=nil,nil,e.target end
  end
end
function M.collect(e,rect,text,T,f,x,y,r,other)
  if not e or not e.delta then return end
  local age=e.age
  local dir=x>f.x and 1 or -1
  local ox=f.x+dir*f.w/2
  local _,oy=f.pos(1,e.row)
  local ex=x-dir*(r-5)
  local lift=math.min(146,math.max(28,math.abs(oy-y)*.41))
  local function point(u)
    if other and dir>0 then
      -- Follow the gutter below the mirror board before curling up to the button.
      local bend=other.x+other.w*.5+25
      local low=other.y+other.d*20+31
      if u<.58 then
        local v=u/.58
        return ox+(bend-ox)*v,oy+(low-oy)*(1-(1-v)^5)
      end
      local v=(u-.58)/.42
      return bend+(ex-bend)*v*(2-v),low+(y-low)*v
    end
    return ox+(ex-ox)*u,oy+(y-oy)*u-4*u*(1-u)*lift
  end
  if age<=.42 then
    for j=1,(e.volt and 2 or 4) do
      local k='pollen'..j
      local u=clamp((age-(j-1)*.04)/.30)
      local px,py=point(u)
      local size=37-j*3
      for i=1,5 do
        local tx,ty=point(clamp(u-i*.036))
        local ax,ay=point(clamp(u-(i-1)*.036))
        local dx,dy=ax-tx,ay-ty
        local len=math.sqrt(dx*dx+dy*dy)
        rect(k..'tail'..i,(tx+ax)/2,(ty+ay)/2,len+1,6-i,0xbcffec70,false,nil,-math.atan(dy,dx)*180/pi)
      end
      rect(k..'aura',px,py,size*2,size*2,0x41d0ff38,true)
      rect(k..'edge',px,py,size+4,size+4,0xfffffc99,true)
      rect(k..'core',px,py,size,size,0xff9bdd19,true)
      T.star(k..'glint',px,py,size*.82,0xffffffff)
      rect(k..'leaf',px-17,py+15*sin(age*14+j),16,7,0xffd7ff52,true,nil,35)
    end
  end
  if age>=.30 then
    local u=clamp((age-.30)/.64)
    local yy=y-r*.6-u*30
    local label=string.format('+%.0f',e.delta)
    T.star('pollenImpact',ex,y,54*(1-u),0xfffff697)
    for i=-1,1,2 do
      text('gainInk'..i,ex+2*i,yy+i*2,108,label,34,0xff084b34,'toast')
    end
    text('gain',ex,yy,108,label,34,0xfff4ffca,'toast')
  end
end
function M.tick(q,page,dt)
  local model=(page=='soloPlay' or page=='arena') and q.arena
  local g=model and not model.spectator and model.myGroup
  local match=page=='arena' and q.m or {}
  local key=g and table.concat({page,match.id or 0,match.round or 0,g.id or 0,g.board or 0},'/')
  energyTick(q,g,model,key,dt)
  local left=g and g.skillLeft or 0
  if left<=0 then q.bloom=nil return end
  local state=q.bloom
  if not state or state.key~=key or left>state.left+.65 then
    -- A late snapshot should show the sustained effect, not replay the cast.
    state={key=key,age=math.max(0,(g.skillDuration or left)-left)}
    q.bloom=state
  else state.age=state.age+dt end
  state.left=left
end
function M.ready(rect,T,x,y,r,t)
  local a=3.1*t
  for i=1,3 do
    local size=2*r+10*i+sin(a)*7
    rect('readyLight'..i,x,y,size,size,0x3ddfff59,true)
  end
  for i=1,3 do
    local b=a*.65+i*2*pi/3
    T.star('readySpark'..i,x+cos(b)*(r+13),y+sin(b)*(r+13),13+6*sin(b),0xfffef5a3)
  end
end
function M.draw(state,v,b)
  local T,rect=v.T,v.rect
  local t=state.age
  local burst=clamp((1.65-t)*2)
  local fade=clamp(state.left*3)
  local function tint(c,a) return (math.floor(255*clamp(a*fade))<<24)|c end
  local function gleam(k,x,y,d,a)
    rect(k..'a',x,y,d*2,d*2,tint(0xc4fc42,a*.26),true)
    T.star(k..'h',x,y,d*1.44,tint(0xffe568,a))
    T.star(k,x,y,d,tint(0xfffff6,a))
  end
  local function leaf(k,x,y,d,angle,a)
    rect(k..'a',x,y,d*1.64,d*.98,tint(0xdafa63,a*.22),true,nil,angle)
    rect(k..'b',x,y,d*1.08,d*.54,tint(0xffffba,a),true,nil,angle)
    rect(k..'c',x,y,d,d*.41,tint(0x99df38,a),true,nil,angle)
    rect(k..'d',x,y,d*1.25,2,tint(0xffffc0,a),true,nil,angle)
  end
  local function stroke(k,x,y,w,h,a,rot)
    rect(k..'halo',x,y,w+5,h*6,tint(0x9fff27,a*.18),true,nil,rot)
    rect(k..'gold',x,y,w+2,h*2.3,tint(0xcafa44,a*.91),true,nil,rot)
    rect(k,x,y,w,h,tint(0xffffcc,a),true,nil,rot)
  end
  local left,right=b.x-b.width/2,b.x+b.width/2
  local bottom=b.top+b.height
  -- Keep the moving arc outside the play area. On split screens route it
  -- over the opponent preview rather than cutting across either stack.
  if burst>0 and b.button then
    local function point(u)
      local x=b.sx+(right+17-b.sx)*u
      -- Beneath the single-player preview, including the travelling star.
      local y=b.sy+(b.top+244-b.sy)*u-4*u*(1-u)*65
      if not b.solo then
        y=115+(b.sy-115)*(1-u)^6+29*(u^4)
      end
      return x,y
    end
    local head=clamp(t/.49)
    for i=1,30 do
      local u=(i-.5)/30
      local x,y=point(u)
      local x0,y0=point(u-.02)
      local x1,y1=point(u+.02)
      local dx,dy=x1-x0,y1-y0
      local alpha=clamp((head-u)*12)*burst
      stroke('shoot'..i,x,y,math.sqrt(dx*dx+dy*dy)*1.55,4,alpha,-math.atan(dy,dx)*180/pi)
      rect('shootDust'..i,x,y+12*sin(12*u+t*5),6,6,tint(0xfffa97,alpha),true)
    end
    local x,y=point(head)
    gleam('head',x,y,41,burst)
    for i=1,6 do
      local u=clamp(head-.05*i)
      local u1,v1=point(u)
      leaf('shootLeaf'..i,u1,v1+15*cos(t*7+i),32-i*2,i*35+90*t,burst)
    end
  end
  local strength=clamp((t-.17)*4)*(.51+.09*sin(t*4)+.45*burst)
  for side=-1,1,2 do
    local k='vine'..side..'_'
    local edge=side==-1 and left or right
    local cx=edge+side*12
    -- 四人共盘开大时，左侧藤蔓贴着聊天框收束，花叶绕过系统控件。
    local nearChat=side<0 and b.chatX and cx-b.chatX<100
    local function inner(y,pad)
      if nearChat and y+pad>b.chatY-3 then return b.chatX+pad+3 end
      return -math.huge
    end
    for j=1,4 do
      rect(k..'line'..j,cx,b.top+b.height/2,j*7,b.height+7,tint(0xb8fc4a,strength*.22))
      rect(k..'lip'..j,b.x,side==-1 and b.top-10 or bottom+10,b.width+20,j*7,tint(0xe2ff5c,strength*.24))
    end
    for i=1,32 do
      local u=(i-.5)/32
      local theta=11*u+side*t*3
      local x=cx+side*(14+13*sin(theta))
      local y=b.top+b.height*u
      local angle=math.atan(143*side*cos(theta)/b.height)*180/pi
      stroke(k..i,math.max(x,inner(y,20)),y,b.height/24,4,strength,90+angle)
    end
    for i=1,10 do
      local u=(i/10-t*.18+side*.04)%1
      local x=cx+side*(24+14*sin(i+t*3))
      local y=b.top+u*b.height
      local d=(20+16*burst)*(.9+.2*cos(i+t*4))
      if x>=inner(y,d) then
        leaf(k..'leaf'..i,x,y,d,32*side+21*cos(i+t*5),strength)
        gleam(k..'star'..i,math.max(inner(y+17,23),x+side*16),y+17,10+12*(1+sin(i*7+t*6))*.5,strength)
      end
    end
    for j=-1,1,2 do
      local y=j<0 and b.top-12 or bottom+12
      local r=nearChat and y>b.chatY-46 and 16 or 32+12*cos(3*t+side*j)
      gleam(k..'corner'..j,math.max(cx,inner(y,r)),y,r,strength)
      leaf(k..'cornerleaf'..j,cx-side*28,y+j*3,45,side*j*26,strength)
    end
  end
  if burst>0 and t>.12 then
    -- A short nameplate gets its own space in each layout.
    local wide=b.solo
    local x,y=wide and 301 or 562,wide and 318 or 63
    local r=wide and 61 or 35
    local w=wide and 320 or 241
    local h=wide and 75 or 52
    if wide then x=x-(1-clamp((t-.12)*4))^2*55 end
    if wide then
      for i=1,3 do v.pill('tagHalo'..i,x,y,w+15*i,h+14*i,0x38c5fc37) end
    end
    T.rim('skillTag',x,y,w,h)
    v.portrait('castFace',1,x-w/2+16,y,r,wide and 280 or 156)
    T.diamond('tagTail',x+w/2,y,18,0xff85cc28)
    v.text('bloomName',x+29,y,w-62,'所闻遍计',wide and 36 or 28,0xff225121,'toast')
    gleam('tagSpark',x-w/2-7,y-r+4,25,burst)
  end
end
return M
