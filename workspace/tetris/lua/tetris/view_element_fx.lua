-- Transient paint only. Positions are the arena's 1600 × 900 design coordinates.
-- The clock for a projectile is its confirmed age, including on a late spectator.
local M={}
local min,max,abs,sin,cos,pi=math.min,math.max,math.abs,math.sin,math.cos,math.pi
local rays={0xa36bea,0xff762e,0x55d0e2,0x97d732,0xe9a020,0x359ef4,0x41cdaa}
local ink={0x7339b5,0xc54118,0x08798d,0x487e0b,0xa9650d,0x155db7,0x037c66}
local function clamp(t,lo,hi) return min(hi,max(lo,t)) end
local function tint(rgb,a) return (math.floor(255*clamp(a,0,1))<<24)|rgb end
local function icon(v,k,x,y,d,id,a)
  local n=v.rect(k,x,y,d,d,tint(0xffffff,a))
  n.image={s=id,source='StaticReference'}
end
local function stroke(v,k,x,y,x2,y2,h,color)
  local dx,dy=x2-x,y2-y
  local rot=-math.atan(dy,dx)*180/pi
  -- An exact zero rotation is ignored by platform.setRotation on a reused control.
  v.rect(k,(x+x2)/2,(y+y2)/2,math.sqrt(dx*dx+dy*dy)+1,h,color,false,nil,rot==0 and .001 or rot)
end
local function tip(g,f)
  local c=g.piece and g.piece.cells and g.piece.cells[1]
  if c then return f.pos(c.col or c[1],clamp(c.row or c[2],1,20)) end
  return f.x,f.y+f.d*.5
end

-- Reuse the cast's arch above the opponent. Stop the first segment at the
-- button rim so the emblem and remaining time stay clear after the burst.
local function bridge(v,k,key,edge,root,side,across)
  local startX,startY=key.x-side*key.r*.8,key.y-key.r*.6
  local span=abs(edge-key.x)
  local start=0
  if across then
    -- Intersect view_quick_bloom's curve with the skill circumference.
    local hi=1
    for _=1,7 do
      local t=(start+hi)/2
      local dy=(key.y-115)*(1-(1-t)^6)-29*t^4
      if (span*t)^2+dy^2<key.r^2 then start=t else hi=t end
    end
    startX,startY=key.x+(edge-key.x)*start,115+(key.y-115)*(1-start)^6+29*start^4
  end
  local x,y=startX,startY
  for i=1,12 do
    local t=i/12
    local u=start+(1-start)*t
    local xx=startX+(edge-startX)*t
    local yy=across and 115+(key.y-115)*(1-u)^6+29*u^4 or startY+(root-startY)*t-46*t*(1-t)
    stroke(v,k..'link'..i,x,y,xx,yy,4,0xff80bd24)
    if i==4 or i==9 then
      v.T.leaf(k..'bud'..i,xx,yy,25,side*(i==4 and 37 or -34))
      v.T.star(k..'light'..i,xx+13,yy-8,11+3*sin((v.now or 0)*4+i),0xffffef71)
    end
    x,y=xx,yy
  end
end

-- Anchor the vine at the edge nearest the skill key. On a mirror without a
-- key it sprouts from the rim. Keep it alive between lock and the next spawn.
local function vine(v,g,f)
  local k='efx_v'..g.id..'_'
  local a,now=v.a,v.now or 0
  local key=not a.spectator and a.myGroup and a.myGroup.id==g.id and v.skill
  local x,y=tip(g,f)
  local side=((key and key.x or x)<f.x) and -1 or 1
  local edge=f.x+side*(f.w/2+(key and 17 or 9))
  local root=clamp(y+(y<f.y+f.d*10 and 80 or -80),f.y+16,f.y+f.d*20-16)
  if key then
    local other=v.fields[3-g.board]
    local across=other and (other.x-f.x)*(key.x-other.x)>0
    if across then root=144 end
    bridge(v,k,key,edge,root,side,across)
  end
  local px,py=edge,root
  local phase=now*3+g.id
  local amp=clamp(abs(edge-x)*.12,4,16)
  local segments=#a.groups<=3 and 8 or 4
  for i=1,segments do
    local t=i/segments
    local xx=edge+(x+side*f.d*.36-edge)*t
    local yy=root+(y-root)*t+amp*sin(t*pi*2)
    stroke(v,k..'stem'..i,px,py,xx,yy,3,0xcd79bc27)
    if i==segments/2 then v.T.leaf(k..'leaf',xx,yy,22+2*sin(phase),-side*34) end
    px,py=xx,yy
  end
  v.T.star(k..'spark',px,py,15+3*cos(phase),0xffffcc39)
end

local function cast(v,c,g,f)
  local t=1-clamp(c.stop/max(.01,c.stopTotal or .65),0,1)
  local x,y=tip(g,f)
  local d=min(f.d*2.35,76)
  local r=min(d*(1.32-t)+8,885-y,max(20,y-105))
  local opacity=min(1,(1-t)*4)
  local halo=d*(1.25+.45*sin(t*pi))
  v.rect('efx_aura',x,y,halo,halo,tint(0xccff58,.48*opacity),true)
  v.rect('efx_ring',x,y,2*r,2*r,tint(0x82ce26,.8*opacity)).image.s='ring'
  for i=1,5 do
    local angle=i*pi*.4+t*1.6
    local u,w=x+r*cos(angle),y+r*sin(angle)
    v.rect('efx_leaf'..i,u,w,d*.37,d*.15,tint(0x84c72b,opacity),true,nil,30-angle*180/pi)
    v.T.star('efx_bud'..i,u,w,d*.22,tint(0xfff796,opacity))
  end
  icon(v,'efx_cast',x,y,d*(.6+.48*sin(t*pi)),103011,opacity)
end

-- Three native controls per pearl. The yellow-green core stays distinct from
-- the pale green square blocks and their dark outlined elemental attachments.
local function pearl(v,k,x,y,d)
  v.rect(k..'rim',x,y,d,d,0xff518923,true)
  v.rect(k,x,y,d*.82,d*.82,0xffd6ff44,true)
  v.rect(k..'light',x-.12*d,y-.15*d,d*.38,d*.31,0xffffffe5,true,nil,32)
end
local function rack(v,b,group,slot,count,j)
  local f,other=v.fields[b],v.fields[3-b]
  local d=min(24,max(16,f.d*.68))
  local wave=3*sin((v.now or 0)*3+j)
  if not v.a.spectator and v.skill and v.a.myGroup and v.a.myGroup.id==group
    and other and other.y>=180 and v.skill.x>other.x then
    -- The large cast already uses the side margins. Hang seeds below its arch.
    return f.x+f.w/2+60+(j-1)*(d+6),other.y-39+wave,d
  end
  local side=f.x<800 and 1 or -1
  if other and abs(f.x-other.x)-(f.w+other.w)/2<72 then side=-side end
  local y=f.y+f.d*(2+16*(slot-1)/count)+(j-1)*(d+5)
  return f.x+side*(f.w/2+29+wave),y,d
end
local function reserve(v,seeds)
  local count,slot={0,0},{0,0}
  for _,e in ipairs(seeds) do
    if v.fields[e.board] and e.remaining>0 then count[e.board]=count[e.board]+1 end
  end
  for _,e in ipairs(seeds) do
    local b=e.board
    if v.fields[b] and e.remaining>0 then
      slot[b]=slot[b]+1
      local cap=(count[b]>1 or #seeds>2) and 3 or 6
      for j=1,min(e.remaining,cap) do
        pearl(v,'efx_s'..e.group..'_'..j,rack(v,b,e.group,slot[b],count[b],j))
      end
    end
  end
end

local function dark(v,p,f,i)
  local x,y=f.pos(p.col,p.row)
  local k='efx_dark'..i
  local d=f.d*.78
  local g=v.a.groups
  local tx,ty=f.x,f.y+f.d
  for _,group in ipairs(g) do
    if group.id==p.group then tx,ty=tip(group,f) break end
  end
  local angle=math.atan(ty-y,tx-x)
  for j=1,2 do
    local len=d*(.3+.93*j)
    v.rect(k..'trail'..j,x-len*cos(angle),y-len*sin(angle),d*1.53,d*(.53-.13*j),
      j==1 and 0xcf643499 or 0x818357bd,true,nil,-angle*180/pi)
  end
  v.rect(k,x,y,d,d,0xff201a34)
  v.rect(k..'facets',x,y,.74*d,.74*d,0xff4c3269)
  v.T.star(k..'eye',x,y,d*.56,0xffdea8ff)
end

local function fly(v,e,f,rank,volley)
  local k,t='efx_'..e.id..'_',e.age/e.dur
  local seed=e.kind=='seed' or e.kind=='sprout'
  local shard=e.kind=='shard'
  local arc=e.kind=='arc' or e.kind=='ember'
  local from=v.fields[e.fromBoard or e.board]
  local destX,destY=f.pos(e.col,e.row)
  local ox,oy
  if from and e.fromCol and e.fromRow then ox,oy=from.pos(e.fromCol,e.fromRow)
  elseif seed then
    local slot,count=1,0
    for _,s in ipairs(v.a.combat.seeds or {}) do
      if s.board==e.board and (s.remaining>0 or s.group==e.group) then
        count=count+1
        if s.group==e.group then slot=count end
      end
    end
    ox,oy=rack(v,e.board,e.group,slot,max(1,count),1)
  else return end
  local el=seed and 4 or shard and 2 or e.el
  local d=seed and min(24,f.d) or min(48,max(42,f.d*1.38))
  local lift=max(0,min(190,abs(destX-ox)*.35,min(destY,oy)-114))
  if arc then
    if rank>2 and volley then
      stroke(v,k..'arc',ox,oy,destX,destY,3,tint(rays[el],1-t*t))
      return
    end
    local px,py=ox,oy
    for j=1,4 do
      local u=j/4
      local dx=j==4 and 0 or (j%2==0 and 1 or -1)*f.d*.16
      local x=ox+(destX-ox)*u+(destX==ox and dx or 0)
      local y=oy+(destY-oy)*u+(destX==ox and 0 or dx)
      stroke(v,k..'arc'..j,px,py,x,y,4,tint(rays[el],1-t*t))
      px,py=x,y
    end
    v.T.star(k..'spark',px,py,f.d*(1-t),0xffffe9a3)
    return
  end
  -- Adjacent columns fly in parallel. Leave room for each mark and separate
  -- the opposing arcs where they cross in the center gutter.
  if not seed then
    if volley then d=min(f.d,from.d)*.92 end
    if destX<ox then lift=lift*.64 end
    if shard then
      d=(from.d*(1-t)+f.d*t)*.95+7*sin(pi*t)
    elseif e.lane then
      -- 烈绽放三条弧线中段错开，终点收束到三列各自对应的格心。
      local lane=destX<ox and -e.lane or e.lane
      lift=clamp(lift+lane*60,-max(0,845-max(oy,destY)),max(0,min(destY,oy)-114))
      d=min(d,34,f.d*.9+(1-t)*27)
    end
  end
  local function point(u) return ox+(destX-ox)*u,oy+(destY-oy)*u-4*lift*u*(1-u) end
  local x,y=point(t)
  if rank<=2 or (e.lane and rank==3 and not volley) then
    local px,py=x,y
    for i=1,6 do
      local u,w=point(max(0,t-i*.085))
      stroke(v,k..'tail'..i,u,w,px,py,13-i*1.8,tint(rays[el],1-.07*i))
      if i<=3 then stroke(v,k..'ray'..i,u,w,px,py,3,0xfffff2a4) end
      px,py=u,w
    end
    v.T.star(k..'spark',px,py,14,0xffffe473)
  end
  -- Keep every projectile in the combat queue (32). Under load remove
  -- highlights first, so even two full 16-column volleys retain their aim.
  if shard then
    local tilt=-t*270
    if rank>2 and volley then
      v.rect(k..'head',x,y,d,d,0xffff8b39,false,nil,tilt)
      return
    end
    if not volley then v.rect(k..'flare',x,y,d*1.6,d*1.6,0x62ff943a,true) end
    v.rect(k..'head',x,y,d,d,0xffeb6934,false,nil,tilt)
    v.rect(k..'cut',x,y,d*.76,d*.76,0xffffaf47,false,nil,tilt)
    v.rect(k..'core',x,y,d*.44,d*.44,0xffffe994,false,nil,tilt)
  elseif seed then
    if rank<=2 then pearl(v,k..'head',x,y,d)
    else
      if rank<=4 then v.rect(k..'headrim',x,y,d,d,0xff518923,true) end
      v.rect(k..'head',x,y,d*.82,d*.82,0xffc3f332,true)
    end
  else
    if rank<=4 then v.rect(k..'light',x,y,d*1.36,d*1.36,tint(rays[el],.32),true) end
    icon(v,k..'head',x,y,d,103007+el,1)
  end
end

local function labelSlot(v,e,f,x,y,w,d,size,band)
  local margin=(f.w-w)/2
  local u=clamp(x,f.x-margin,f.x+margin)
  local top=f.y+d*.55+size+band
  local h=max(top,y-d*(.86+.3*e.age/e.dur))
  -- Check all four moving cells. A straight piece may extend three columns
  -- from its marked end. Preserve a little space above it for the group flag.
  local function free(cx,cy)
    for _,g in ipairs(v.a.groups) do
      if g.board==e.board and g.piece and g.piece.cells then
        for _,p in ipairs(g.piece.cells) do
          local px,py=f.pos(p.col or p[1],p.row or p[2])
          if abs(cx-px)<(w+f.d)/2 and py+f.d/2>cy-d*.55-1.3*size
            and py-f.d/2-(v.a.single and 0 or 40)<cy+d*.55 then return false end
        end
      end
    end
    return true
  end
  local side=x>f.x and margin or -margin
  for i=0,2 do
    local row=h+(i==0 and 0 or i==1 and -1 or 1)*(d+size)
    if row>=top and row+d*.55<=f.y+20*f.d then
      if free(u,row) then return u,row end
      if free(f.x+side,row) then return f.x+side,row end
      if free(f.x-side,row) then return f.x-side,row end
    end
  end
  return u,h
end
local function reaction(v,e,f,band)
  local k,t='efx_'..e.id..'_',e.age/e.dur
  local x,y=f.pos(e.col,e.row)
  local fade=min(1,4*(1-t))
  local d=min(80,f.d*2.7)
  v.T.star(k..'flash',x,y,f.d*(1.55-t),tint(0xffb934,fade*(e.row<=2 and .46 or 1)))
  if not band then
    icon(v,k..'icon',x,y,f.d*1.25,e.icon,fade)
    return
  end
  local size=min(31,max(22,f.d*.92))
  local w=size*3+12
  local u,h=labelSlot(v,e,f,x,y,w,d,size,band)
  local c=ink[e.el] or 0x235d55
  local yy=h-d*.55-size*.5
  v.rect(k..'paper',u,yy,w,size*1.55,tint(0xfffcf2,.93*fade),true)
  v.text(k..'name',u,yy,w,e.label,size,tint(c,fade),'toast')
  icon(v,k..'icon',u,h,d*(1+.1*sin(t*pi)),e.icon,fade)
end

local function rescue(v,e,f)
  local k,t='efx_'..e.id..'_',e.age/e.dur
  local boards=v.a.combat.boards
  local board=boards and boards[e.board]
  if not board or board.hp~=0 then
    local y=f.y+f.d*((e.rows or 5)-.5)*(1-t)
    v.rect(k..'sweep',f.x,y,f.w,f.d,tint(0xff8048,.63*(1-t)))
  end
  local cost=(e.amount or 0)>0 and ' -'..math.floor(e.amount+.5) or ''
  v.text(k..'save',f.x,f.y+76,f.w,'触顶'..cost,25,tint(0xba3915,1-t*t),'toast')
end
local function value(v,p,f,heal)
  local e=p.event
  local k,t='efx_'..e.id..'_',e.age/e.dur
  local x=f.x+(heal and -1 or 1)*(f.w/2-49)
  local y=f.y+33-12*t
  local fade=min(1,(1-t)*3)
  v.rect(k..'plate',x,y,96,42,tint(0xffffff,.88*fade),true)
  v.text(k..'value',x,y,96,(heal and '+' or '-')..math.floor(p.amount+.5),
    25,tint(heal and 0x087d47 or 0xc73023,fade),'toast')
end
-- Keep each board's newest damage and heal. Add simultaneous hits, without
-- letting a fully shielded hit erase the number. Preserve the initial swirl
-- when its secondary reactions are added later in the same tick.
local function feedback(v,events)
  local flights,flashes={},{}
  local named={{},{}}
  for i=#events,1,-1 do
    local e=events[i]
    local b,kind=e.board,e.kind
    local f=v.fields[b]
    if f and e.age>=0 and e.age<e.dur then
      local n=named[b]
      if kind=='shot' or kind=='seed' or kind=='shard' or kind=='arc' or kind=='sprout' or kind=='ember' then
        if #flights<32 then flights[#flights+1]=e end
      elseif kind=='reaction' then
        if not n.reaction or (n.reaction.secondary and not e.secondary and n.reaction.age==e.age) then
          n.reaction=e
        end
        if #flashes<8 then flashes[#flashes+1]=e end
      elseif kind=='rescue' then
        n.rescue=n.rescue or e
      elseif (kind=='heal' or kind=='hit') and (e.amount or 0)>0 then
        local p=n[kind]
        if not p then n[kind]={event=e,amount=e.amount}
        elseif p.event.age==e.age then p.amount=p.amount+e.amount end
      end
    end
  end
  for i,e in ipairs(flights) do fly(v,e,v.fields[e.board],i,#flights>3) end
  local room=8-(named[1].reaction and 1 or 0)-(named[2].reaction and 1 or 0)
  for _,e in ipairs(flashes) do
    if room>0 and named[e.board].reaction~=e then
      reaction(v,e,v.fields[e.board])
      room=room-1
    end
  end
  for b,n in ipairs(named) do
    local f=v.fields[b]
    if n.rescue then rescue(v,n.rescue,f) end
    if n.reaction then
      local band=n.rescue and 115 or (n.hit or n.heal) and 64 or 18
      reaction(v,n.reaction,f,band)
    end
    if n.hit then value(v,n.hit,f,false) end
    if n.heal then value(v,n.heal,f,true) end
  end
end
function M.draw(v)
  local a=v.a
  local c=a.combat
  if not c then return end
  for _,g in ipairs(a.groups) do
    local f=v.fields[g.board]
    if f and (g.skillLeft or 0)>0 then vine(v,g,f) end
    if f and (c.stop or 0)>0 and c.caster==g.id then cast(v,c,g,f) end
  end
  if c.seeds and #c.seeds>0 then reserve(v,c.seeds) end
  if c.pursuit then
    for i=1,min(8,#c.pursuit) do
      local p=c.pursuit[i]
      if v.fields[p.board] then dark(v,p,v.fields[p.board],i) end
    end
  end
  if c.fx and #c.fx>0 then feedback(v,c.fx) end
end
return M
