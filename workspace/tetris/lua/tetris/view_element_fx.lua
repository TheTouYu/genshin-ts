-- Transient paint only. Positions are the arena's 1600 × 900 design coordinates.
-- The clock for a projectile is its confirmed age, including on a late spectator.
local M={}
local min,max,abs,sin,cos,pi=math.min,math.max,math.abs,math.sin,math.cos,math.pi
local rays={0xa36bea,0xff762e,0x55d0e2,0x97d732,0xe9a020,0x359ef4,0x41cdaa}
local ink={0x7339b5,0xc54118,0x08798d,0x487e0b,0xa9650d,0x155db7,0x037c66}
-- 伤害取反应色。相同的元素来招也能区分，例如火触发的融化、蒸发与烈绽放。
local damageInk={
  [103015]=0xc43d0e,[103020]=0x6531cb,[103021]=0xc0233e,[103022]=0x087798,
  [103024]=0xb75206,[103025]=0x7639ad,[103026]=0x487c0e,[103027]=0x116cc0,[103028]=0x3b51a8,
}
local function hitColor(e)
  if e.icon==103025 and e.variant==2 then return 0x137638 end
  if e.icon==103026 and e.variant==1 then return 0x5721bd end
  if e.icon==103026 and e.variant==2 then return 0xb44205 end
  if e.icon==103022 and e.variant==1 then return 0x305578 end
  if e.icon and e.icon>=103016 and e.icon<=103019 then return 0x995700 end
  if e.icon and e.icon>=103029 then return 0x007866 end
  return damageInk[e.icon] or ink[e.el] or 0x9e3621
end
local function clamp(t,lo,hi) return min(hi,max(lo,t)) end
local function tint(rgb,a) return (math.floor(255*clamp(a,0,1))<<24)|rgb end
local function icon(v,k,x,y,d,id,a)
  local n=v.rect(k,x,y,d,d,tint(0xffffff,a))
  n.image={s=id,source='StaticReference'}
end
local function facet(v,k,x,y,w,h,angle,c)
  v.rect(k,x,y,w,h,c,false,nil,angle).image.s='triangle'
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
  if p.pair then
    local u,w=x-d*cos(angle),y-d*sin(angle)
    v.rect(k..'twin',u,w,d,d,0xff201a34)
    v.rect(k..'twinGem',u,w,.74*d,.74*d,0xff68429a)
    v.T.star(k..'twinEye',u,w,.55*d,0xffc6adff)
  end
  v.rect(k,x,y,d,d,0xff201a34)
  v.rect(k..'facets',x,y,.74*d,.74*d,0xff4c3269)
  v.T.star(k..'eye',x,y,d*.56,0xffdea8ff)
end

local function fly(v,e,f,rank,volley)
  local k,t='efx_'..e.id..'_',e.age/e.dur
  local seed=e.kind=='seed' or e.kind=='sprout'
  local shard=e.kind=='shard'
  local arc=e.kind=='arc'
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
  if e.kind=='ember' then
    local x,y=ox+(destX-ox)*t,oy+(destY-oy)*t
    stroke(v,k..'ember',ox,oy,x,y,7,tint(0xff5a18,1-t*t))
    if not volley then
      local dy=f.d*sin(pi*t)
      v.rect(k..'flame',x,y-dy*.34,f.d*.45,dy*.85+3,0xeeff8223,true)
      v.T.star(k..'spark',x,y-dy*.28,f.d*.45,0xffffed94)
    end
    return
  end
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
      lift=clamp(lift+(e.lane or 0)*29,-max(0,845-max(oy,destY)),max(0,min(destY,oy)-114))
    elseif e.lane then
      -- 烈绽放三条弧线中段错开，终点收束到三列各自对应的格心。
      local lane=destX<ox and -e.lane or e.lane
      lift=clamp(lift+lane*60,-max(0,845-max(oy,destY)),max(0,min(destY,oy)-114))
      d=min(d,34,f.d*.9+(1-t)*27)
    end
  end
  local function point(u) return ox+(destX-ox)*u,oy+(destY-oy)*u-4*lift*u*(1-u) end
  local x,y=point(t)
  local pod=e.kind=='shot' and e.power and not e.gift and not volley
  local trail=pod and (e.lane and 0xff7224 or 0x9946f4) or rays[el]
  if rank<=2 or (e.lane and rank==3 and not volley) then
    local px,py=x,y
    -- A launch starts at one point. Grow the trail as the shot travels
    -- instead of drawing overlapping segments at the emitter.
    local opacity=min(1,t/.10,(1-t)/.16)
    for i=1,6 do
      if t<=(i-1)*.085 then break end
      local u,w=point(max(0,t-i*.085))
      stroke(v,k..'tail'..i,u,w,px,py,(pod and 19 or 13)-i*1.8,tint(trail,opacity*(1-.11*i)))
      if i<=3 then stroke(v,k..'ray'..i,u,w,px,py,3,tint(0xfff2a4,opacity*(1-.12*i))) end
      px,py=u,w
    end
    if t>0 then v.T.star(k..'spark',px,py,14,tint(0xffe473,opacity)) end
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
    if pod then
      -- 雷追单列，火分三路。落点仍由权威盘给出，镜像只收到是否为草弹和分路。
      local a=sin(pi*t)
      v.T.arc(k..'lock',destX,destY,f.d*(.76+.38*(1-t)),1,tint(trail,.87*a))
      v.rect(k..'blaze',x,y,d*1.29,d*1.29,tint(trail,.94),true)
      v.rect(k..'heart',x,y,d,d,0xfffffcda,true)
    end
    if rank<=4 then
      v.rect(k..'light',x,y,d*1.36,d*1.36,tint(rays[el],.32),true)
      if e.gift then v.rect(k..'pearl',x,y,d*1.1,d*1.1,0xeaffffff,true) end
    end
    icon(v,k..'head',x,y,d,103007+el,1)
  end
end

local function labelSlot(v,e,f,x,y,w,d,size,band)
  local margin=(f.w-w)/2
  local u=clamp(x,f.x-margin,f.x+margin)
  local top=f.y+d*.55+size+band
  local h=max(top,y-d*(1.23+.3*e.age/e.dur))
  local board=v.a.boards and v.a.boards[e.board]
  if board and board.cells then
    local first=e.row
    for dy,cells in ipairs(board.cells) do
      if dy>=first then break end
      for dx,color in ipairs(cells) do
        if color~=0 and abs(dx-e.col)*f.d<=w*.5+f.d then first=dy;break end
      end
    end
    -- 下一块刚出现时，反应说明仍在。让出落点虚影和状态徽记。
    if e.icon==103025 or e.icon==103026 then
      for _,g in ipairs(v.a.groups) do
        if g.board==e.board and g.ghost then
          for _,p in ipairs(g.ghost.cells or {}) do
            local px=f.pos(p.col or p[1],p.row or p[2])
            if abs(px-u)<(max(w,124)+f.d)/2 then first=min(first,p.row or p[2]) end
          end
        end
      end
      first=first-.37
    end
    h=min(h,max(top,f.y+f.d*(first-1)-d*.58-36))
  end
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
-- 雷微粒从反应的真实格心出发。自己的充能飞向技能，观众和对手看归属方队牌。
-- 不在表现层加能量，最后的技能数字仍以实际充能变化为准。
local function sparks(v,e,f,light)
  if not e.owner then return end
  local own=e.owner==v.own and not v.a.spectator
  local skill=own and v.skill
  local to=skill or v.headers and v.headers[e.owner]
  if not to or e.age>.8 then return end
  local x,y=f.pos(e.col,e.row)
  local sx,sy=to.x,to.y
  if skill then sx=sx+(sx<x and 1 or -1)*skill.r*.82 else sy=sy+22 end
  local amount=e.benefit or 0
  local n=light and 1 or amount<=2 and 2 or 3
  local tintA=v.C and v.C.volt or {0xab64ff,0x7026e0,0xf7cfff}
  local root='efx_'..e.id..'_volt'
  for i=1,n do
    local k=root..i
    local t=clamp((e.age-.055*(i-1))/.52,0,1)
    if t<1 then
      local bend=sin(t*pi)
      local side=i-(n+1)/2
      local u=t*t*(3-2*t)
      local tx=x+(sx-x)*u+side*48*bend
      local h=min(154,max(34,abs(sx-x)*.2))
      local ty=y+(sy-y)*u-bend*(h+side*39)
      local other=skill and e.board==e.owner and v.fields[3-e.owner]
      if other and sx>other.x and x<other.x-other.w/2 then
        -- 先沿敌盘下缘走，到右侧再折向大招。微粒错开，不从对方活动块上穿过。
        local edge=other.x+other.w/2+35
        local bottom=other.y+20*other.d+66+side*22
        if u<.69 then
          local p=u/.69
          tx=x+(edge-x)*p
          ty=bottom+(y-bottom)*(1-p)^5
        else
          local p=(u-.69)/.31
          tx=edge+(sx-edge)*p*(2-p)
          ty=bottom+(sy-bottom)*p*p
        end
      end
      ty=clamp(ty,28,858)
      local d=(light and 15 or 21)+5*bend
      v.rect(k..'mist',tx,ty,d*1.62,d*1.62,tint(tintA[1],.35),true)
      v.rect(k..'rim',tx,ty,d,d,tint(tintA[2],.97),true)
      v.rect(k..'gem',tx,ty,d*.73,d*.73,tint(tintA[3],1),true)
      if not light then
        if i==1 then icon(v,k..'spark',tx,ty,d*.91,103008,1)
        else v.T.star(k..'spark',tx,ty,d*.79,0xffffffff) end
      end
    end
  end
  if e.age>.46 and e.age<.78 then
    local pulse=sin((e.age-.46)/.32*pi)
    v.T.star(root..'land',sx,sy,18+30*pulse,tint(tintA[1],pulse))
  end
end
local function outcome(v,e)
  local n=e.benefit or 0
  local id=e.icon
  if e.air then return id==103021 and '落地引爆' or '空中连携' end
  if id==103020 then return e.pulse and '再放电' or n>0 and '充能 +'..n or '充能' end
  if id==103021 and n>0 then return '炸飞 '..n..' 格' end
  if id==103024 or id==103027 then
    if e.gift then return id==103027 and '回复生命' or '补充能量' end
    return n==2 and '伤害 ×2' or n==1 and '伤害 ×1.5' or nil
  end
  if id==103028 then return '物伤 +50%' end
  if id==103015 then return '沿行铺火' end
  if id==103022 then
    if e.variant==1 then return n>0 and '粉碎 '..n..' 格' or '九格破冰' end
    if n>0 then return '冻结 '..n..' 秒' end
  end
  if id==103025 then
    if e.variant==2 then return '治疗 · 补格' end
    if e.variant==1 then return '充能 +'..n end
    return '接雷或草'
  end
  if id==103026 then
    if e.gift and (e.variant or 0)>0 then return '受赠无伤' end
    if e.variant==1 then return '追击 '..v.el.NUM.hyperPower end
    if e.variant==2 then return '三路 ×'..v.el.NUM.burgeonPower end
    return '接雷或火'
  end
  if id and id>=103016 and id<=103019 then return '护盾 '..(v.el and v.el.NUM.shield or 76) end
  if e.gift then return '受赠反应' end
end
-- 用触发元素和轮廓区分共享图标的五种后续。只读事件年龄，不改命中时刻。
local function signature(e)
  if (e.variant or 0)==0 then return end
  if e.icon==103022 then return 'ice',0x126c9f,0x7aeaff,103010 end
  if e.icon==103025 then
    if e.variant==1 then return 'bolt',0x6a299c,0xcf86ff,103008 end
    return 'leaf',0x16703b,0x98e443,103011
  end
  if e.icon==103026 then
    if e.variant==1 then return 'seek',0x5637a3,0xbda2ff,103008 end
    return 'fan',0xaf3a11,0xff9033,103009
  end
end
local function flourish(v,e,f,k,kind,color,light)
  local t=min(1,e.age/.68)
  if t>=1 then return end
  local x,y=f.pos(e.col,e.row)
  local u=t*(2-t)
  local d=f.d
  local a=1-t*t
  local function trace(i,dx,dy)
    local tx,ty=x+d*dx,y+d*dy
    stroke(v,k..'ray'..i,x,y,tx,ty,7,tint(color,a*.85))
    stroke(v,k..'line'..i,x,y,tx,ty,2,tint(0xfffee0,a))
    v.T.star(k..'tip'..i,tx,ty,d*(.53-.27*t),tint(light,a))
  end
  if kind=='ice' then
    -- 先让九格从中心向外结白，再让冰片沿裂纹飞散、消融。冰片没有落地事件。
    for dy=-1,1 do for dx=-1,1 do
      local px,py=x+d*dx,y+d*dy
      if abs(px-f.x)<f.w/2 and py>f.y and py<f.y+20*d then
        local id=k..'fissure'..(dy*3+dx+5)
        local s=clamp(1-t*1.65+(abs(dx)+abs(dy))*.09,0,1)
        local edge=d*(.64+.32*s)
        v.rect(id,px,py,edge,edge,tint(0x37bff7,.75*s))
        v.rect(id..'lit',px,py,edge*.84,edge*.84,tint(0xdeffff,.92*s))
      end
    end end
    v.T.arc(k..'shock',x,y,d*(.32+1.55*u),1,tint(0x69daff,.91*a))
    v.T.star(k..'flare',x,y,d*(2.3-1.8*u),tint(0xffffff,a))
    for i=1,8 do
      local angle=pi*i/4
      local r=(i%2==0 and 1.48 or 2.04)*u+.26
      local px=x+cos(angle)*d*r
      local py=y+sin(angle)*d*r-d*.66*sin(pi*t)
      if py<864 and py>65 then
        local tilt=90-45*i+(i%2==0 and 1 or -1)*u*95
        local w=d*(.48-t*.27)
        local id=k..'chip'..i
        stroke(v,id..'ray',x,y,px,py,2.3,tint(0xf3ffff,a))
        facet(v,id,px,py,w,w*1.72,tilt,tint(0x1775bd,a))
        facet(v,id..'cut',px,py-1,w*.6,w*1.54,tilt+9,tint(0x96faff,a))
        v.T.star(id..'spark',px,py,w*.59,tint(0xffffff,a))
      end
    end
  elseif kind=='bolt' then
    for side=-1,1,2 do
      local px,py=x,y
      for j=1,4 do
        local tx=x+side*d*(j%2==1 and .48 or .12)
        local ty=y-j*d*(.24+.39*u)
        stroke(v,k..'zap'..side..j,px,py,tx,ty,6,tint(color,a))
        stroke(v,k..'arc'..side..j,px,py,tx,ty,2,tint(0xfff4ff,a))
        px,py=tx,ty
      end
    end
  elseif kind=='leaf' then
    for i=1,5 do
      local angle=i*pi*.4+u
      local tx,ty=x+cos(angle)*d*u,y+sin(angle)*d*u-d*u
      v.rect(k..'petal'..i,tx,ty,d*.68,d*.32,tint(light,a),true,nil,45-angle*180/pi)
    end
    for i=0,1 do v.rect(k..'heal'..i,x,y-u*d*1.65,d*(i==0 and 1 or .29),d*(i==1 and 1 or .29),tint(color,a)) end
  elseif kind=='fan' then
    for i=-1,1 do trace(i,i*1.23*u,-(.33+1.53*u)) end
  else
    for i=1,2 do v.T.arc(k..'aim'..i,x,y,d*(.45+i*.54*u),1,tint(i==1 and color or light,a)) end
    for i=-1,1,2 do trace(i,i*(1.48-u),0) end
  end
end
-- 同一轮的主反应和后续并排，先结算的先出现。同种只显示一次，窄盘按宽度收拢。
-- One contact per distinct reaction. Use the damage colour and the event's
-- own age so a later reaction cannot restart the first flash in the chain.
local function contact(v,e,f,k,crowded)
  local x,y=f.pos(e.col,e.row)
  local u=min(1,e.age/.42)
  local c=hitColor(e)
  local a=(e.row<=2 and .46 or 1)*(1-u)^2
  if not crowded and u<1 then
    local d=f.d*(.68+1.22*u*(2-u))
    v.rect(k..'glow',x,y,d,d,tint(c,.32*a),true)
    v.T.star(k..'core',x,y,f.d*(.97-.6*u),tint(0xffffe4,a))
  end
  v.T.star(k..'flash',x,y,f.d*(1.48-.83*u),tint(c,.87*a))
end
local function reaction(v,e,f,band,chain,crowded)
  local k,t='efx_'..e.id..'_',e.age/e.dur
  local x,y=f.pos(e.col,e.row)
  local fade=min(1,4*(1-t))
  contact(v,e,f,k,crowded)
  if not band then
    icon(v,k..'icon',x,y,f.d*1.45,e.icon,fade)
    return
  end
  local n=#chain
  local spacing=min(122,(f.w-4)/n)
  local d=min(n==1 and 102 or 84,f.d*3.55,spacing*.89)
  local size=min(32,max(21,f.d*.97),(spacing-9)/3)
  local w=size*3+7
  local u,h=labelSlot(v,e,f,x,y,min(f.w,min(spacing,w+15)+(n-1)*spacing),d,size,band)
  local focus
  for _,other in ipairs(chain) do
    if signature(other) and (not focus or focus.gift) then focus=other end
  end
  if focus and not crowded and (not focus.gift or focus.icon==103022) then
    flourish(v,focus,f,'efx_'..focus.id..'_burst_',signature(focus))
  elseif not crowded and e.icon==103022 and e.age<.56 then
    -- 冻结触点绽出六瓣霜花，与粉碎的方形范围区分。
    local u=e.age/.56
    local r=f.d*(.28+1.15*u*(2-u))
    for i=1,6 do
      local angle=i*pi/3+u*.3
      local px,py=x+cos(angle)*r,y+sin(angle)*r
      stroke(v,k..'frostRay'..i,x,y,px,py,4,tint(0x42b5de,1-u))
      v.T.star(k..'frostTip'..i,px,py,f.d*.38,tint(0xd3ffff,1-u*u))
    end
    icon(v,k..'bloomIce',x,y,r*1.38,103010,1-u*u)
  end
  for i,other in ipairs(chain) do
    local key='efx_'..other.id..'_'
    local a=u+(i-(n+1)*.5)*spacing
    local yy=h-d*.55-size*.5
    local kind,color,light,trigger=signature(other)
    local c=color or hitColor(other)
    local appear=i==1 and 1 or clamp((e.age-(i-2)*.12)/.16,0,1)
    local weight=fade*appear
    if i>1 then
      contact(v,other,f,key,crowded)
      v.text(key..'then',a-spacing*.5,h,36,'›',26,tint(0xae6715,weight),'toast')
    end
    local b=min(spacing-2,w)
    if kind and v.pill and not crowded then
      v.pill(key..'paper',a,yy,min(b+15,spacing-2),size*1.4,tint(color,weight))
    else
      v.rect(key..'paper',a,yy,b,size*1.38,tint(color or 0xfffcf2,.97*weight),not kind)
    end
    v.text(key..'name',a,yy,b,other.label,size,tint(kind and 0xffffff or c,weight),'toast')
    local rare=(other.variant or 0)>0 or other.air or other.icon and other.icon>=103029
    if kind and not crowded then
      local pulse=sin(min(1,other.age/.46)*pi)
      v.rect(key..'seal',a,h,d,d,tint(color,.92*weight),true)
      v.T.arc(key..'halo',a,h,d*(.51+.07*pulse),1,tint(light,weight))
      v.T.star(key..'shine',a-d*.39,h-d*.28,d*(.23+.14*pulse),tint(0xffe570,weight))
    elseif rare then
      local size=d*(1.09+.08*sin(t*pi))
      v.rect(key..'bloom',a,h,size,size,tint(rays[other.el] or 0x86ddee,.26*weight),true)
      v.T.star(key..'gleam',a+d*.38,h-d*.28,d*.33,tint(0xffb213,weight))
      v.T.star(key..'shine',a-d*.37,h+d*.18,d*.21,tint(0xffd23f,weight))
    end
    local rise=clamp((other.age-(i-1)*.06)/.18,0,1)
    local scale=.81+.19*rise+.14*sin(pi*rise)
    icon(v,key..'icon',a,h,d*scale*(kind and .83 or 1+(rare and .09 or .05)*sin(t*pi)),other.icon,weight)
    if trigger and not crowded then
      v.rect(key..'inset',a+d*.3,h+d*.27,d*.5,d*.5,tint(0xfff9db,weight),true)
      icon(v,key..'trigger',a+d*.3,h+d*.27,d*.45,trigger,weight)
    end
    if other.gift then
      v.rect(key..'gift',a+d*.37,h-d*.24,47,28,tint(0x0e655d,.98*weight),true)
      v.text(key..'giftLabel',a+d*.37,h-d*.24,49,'受赠',18,tint(0xffffff,weight),'toast')
    end
    local detail=(n==1 or other==focus) and outcome(v,other)
    if detail and h+d*.58+32<f.y+20*f.d then
      local cy=h+d*.57+14
      local tx=clamp(a,f.x-f.w/2+62,f.x+f.w/2-62)
      v.rect(key..'effectPlate',tx,cy,124,34,tint(0xfffcf2,.95*weight),true)
      v.text(key..'effect',tx,cy,123,detail,19,tint(c,weight),'toast')
    end
  end
  return {x=u,y=h,w=max(124,w+(n-1)*spacing),h=d+size*2.6}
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
local function value(v,p,f,kind,row)
  local e=p.event
  local heal,guard=kind=='heal',kind=='guard'
  local k,t='efx_'..e.id..(guard and '_guard' or '_'),e.age/e.dur
  local x=f.x+((heal or guard) and -1 or 1)*(f.w/2-50)
  local y=f.y+33-11*t+43*(row-1)
  local fade=min(1,(1-t)*3)
  local c=guard and 0x1565a0 or heal and 0x087d47 or ink[e.el] or 0x9e3621
  local label=(guard and '盾 -' or heal and '+' or '-')..math.floor(p.amount+.5)
  v.rect(k..'plate',x,y,98,41,tint(0xffffff,.92*fade),true)
  v.text(k..'value',x,y,98,label,guard and 21 or #label>5 and 23 or 29,tint(c,fade),'toast')
end
-- 只叠加同刻、同种伤害。护盾吸收另计，不能覆盖有效伤害，满血不会凭空冒绿字。
local function sum(n,kind,e,amount)
  if not amount or amount<=0 then return end
  local p=n[kind]
  if not p then n[kind]={event=e,amount=amount}
  elseif (e.batch and e.batch==p.event.batch) or (not e.batch and math.abs(e.age-p.event.age)<.001) then
    if kind=='hit' and e.el~=p.event.el then
      local second=n.extra
      if not second then n.extra={event=e,amount=amount}
      elseif second.event.el==e.el then second.amount=second.amount+amount end
    else p.amount=p.amount+amount end
  end
end
-- 回到触发格显示实际扣血。每个反应单独汇总，原核三路只累计已经命中的弹。
-- 这里不读反应的面板威力，也不把同帧消行和其他属性伤害算进来。
local function popups(v,events,named,crowded)
  local hits={}
  for _,e in ipairs(events) do
    if e.origin and (e.kind=='hit' or e.kind=='score') and e.age>=0 and e.age<e.dur then
      local p=hits[e.origin] or {amount=0,shield=0,age=e.age}
      p.amount,p.shield=p.amount+e.amount,p.shield+(e.blocked or 0)
      p.age=min(p.age,e.age)
      p.score=e.kind=='score'
      hits[e.origin]=p
    end
  end
  for i=#events,1,-1 do
    local e=events[i]
    local p=hits[e.id]
    local f,n=v.fields[e.board],named[e.board]
    if p and f and e.kind=='reaction' and not e.gift and e.age<.92 and (n.shown or 0)<(crowded and 1 or 3) then
      local t=e.age/.92
      local fade=min(1,4*(1-t))
      local x,y=f.pos(e.col,e.row)
      local guard=p.amount==0 and p.shield>0
      local color=guard and 0x165f9a or hitColor(e)
      local label=guard and '盾 -'..p.shield or (p.score and '+' or '-')..p.amount
      local scale=clamp(f.d/30,.79,1)
      local punch=sin(pi*min(1,p.age/.24))
      local font=math.floor((guard and 28 or #label>4 and 34 or 40)*scale+5*punch)
      local w,h=min(f.w-4,(guard and 123 or #label>3 and 118 or 98)*scale),53*scale
      local side=x<=f.x and 1 or -1
      local u,z,best
      local function try(dir,level)
        local inset=e.icon==103022 and e.variant==1 and 1.62 or .59
        local a=clamp(x+dir*(w*.5+inset*f.d),f.x-(f.w-w)*.5,f.x+(f.w-w)*.5)
        local b=clamp(y-(.65+t*.93)*f.d+level*(h+3),f.y+30,f.y+20*f.d-h*.5-2)
        local cost=abs(level)*6+(dir==side and 0 or 1)
        local function crosses(box)
          return box and abs(a-box.x)<(w+box.w)*.5 and abs(b-box.y)<(h+box.h)*.5
        end
        if crosses(n.banner) then cost=cost+40 end
        -- Keep the local number clear of the board's HP/shield summary.
        if n.hit or n.heal or n.guard or n.rescue then
          if b-h*.5 < f.y+(n.rescue and 96 or n.second and 98 or 54) then cost=cost+55 end
        end
        if abs(a-x)<(w+f.d)*.5 and abs(b-y)<(h+f.d)*.5 then cost=cost+20 end
        for _,box in ipairs(n.placed) do if crosses(box) then cost=cost+100 end end
        if not best or cost<best then u,z,best=a,b,cost end
      end
      n.placed=n.placed or {}
      for _,level in ipairs{0,-1,1,-2,2} do
        try(side,level);try(-side,level)
        if best==0 then break end
      end
      n.shown=(n.shown or 0)+1
      n.placed[n.shown]={x=u,y=z,w=w,h=h}
      local k='efx_'..e.id..'_local'
      if v.pill and not crowded then
        v.pill(k..'rim',u,z,w,h,tint(color,.97*fade))
        v.pill(k..'plate',u,z,w-5,h-5,tint(0xfffdf4,.99*fade))
      else
        v.rect(k..'plate',u,z,w,h,tint(0xfffdf4,.97*fade),true)
      end
      v.text(k..'Value',u,z,w,label,font,tint(color,fade),'toast')
    end
  end
end
local function feedback(v,events)
  local flights,named={},{{chain={}},{chain={}}}
  for i=#events,1,-1 do
    local e=events[i]
    local b,kind=e.board,e.kind
    local f=v.fields[b]
    if f and e.age>=0 and e.age<e.dur then
      local n=named[b]
      if kind=='shot' or kind=='seed' or kind=='shard' or kind=='arc' or kind=='sprout' or kind=='ember' then
        if #flights<32 then flights[#flights+1]=e end
      elseif kind=='reaction' then
        if e.icon==103020 or e.icon==103025 and e.variant==1 then n.volt=n.volt or e end
        if not n.age then n.age=e.age end
        if e.age-n.age<.13 then
          local list=n.chain
          for j,prev in ipairs(list) do
            if e.label==prev.label then table.remove(list,j) break end
          end
          table.insert(list,1,e)
          if #list>3 then
            local i=4
            while i>1 and signature(list[i]) do i=i-1 end
            table.remove(list,i)
          end
        end
      elseif kind=='rescue' then n.rescue=n.rescue or e
      elseif kind=='hit' or kind=='heal' then
        sum(n,kind,e,e.amount)
        if kind=='hit' then sum(n,'guard',e,e.blocked) end
      end
    end
  end
  for i,e in ipairs(flights) do fly(v,e,v.fields[e.board],i,#flights>3) end
  for b,n in ipairs(named) do
    local f=v.fields[b]
    local crowded=#flights>10
    local second=not n.rescue and (n.extra or n.guard and n.heal)
    n.second=second
    if n.rescue then rescue(v,n.rescue,f) end
    if n.chain[1] then
      local band=n.rescue and 115 or second and 107 or (n.hit or n.heal or n.guard) and 64 or 18
      if crowded then
        for _,e in ipairs(n.chain) do if signature(e) then n.chain[1]=e;break end end
        n.chain[3],n.chain[2]=nil,nil
      end
      n.banner=reaction(v,n.chain[1],f,band,n.chain,crowded)
    end
    if n.volt then sparks(v,n.volt,f,crowded) end
    if n.hit then value(v,n.hit,f,'hit',1) end
    if n.extra and second then value(v,n.extra,f,'hit',2) end
    if n.heal then value(v,n.heal,f,'heal',1) end
    if n.guard and (not n.heal or second) then value(v,n.guard,f,'guard',n.heal and 2 or 1) end
  end
  popups(v,events,named,#flights>10)
end
-- 在首帧就占好背景层。冻结才创建的同级控件会盖住既有文字和方块。
-- 背景连同出血区通铺，前景霜晶单独避开左下聊天。
function M.polar(v)
  local a=clamp((v.a.combat.boards[v.own].chill or 0)*2,0,1)
  local w,h=v.viewportW,v.viewportH
  local bleed=h*v.C.backdropBleed
  v.rect('polarSky',800,450,w+2*bleed,h+2*bleed,tint(0x286fc2,.15*a),false,'frame')
  for side=-1,1,2 do
    local x,y=800+side*w/2,450+side*h/2
    for j,r in ipairs{.23,.164,.112,.074,.046,.024,.009} do
      local col=tint(j<=3 and 0x58b2ed or 0xd9ffff,(.027+j*j*.0036)*a)
      local d=h*r
      v.rect('polarX'..side..j,x-side*(d-bleed)/2,450,d+bleed,h+2*bleed,col,false,'frame')
      v.rect('polarY'..side..j,800,y-side*(d*.7-bleed)/2,w+2*bleed,d*.7+bleed,col,false,'frame')
    end
  end
end

-- 复用按键的渐变切片，不替换热区。冰凌生在轮廓上，中央留给箭头和字。
function M.iceTint(i)
  return 0xff0000ff | (math.floor(239-6.8*i)<<16) | (math.floor(255-2.4*i)<<8)
end
function M.iceKey(v,key,x,y,w,h,slot)
  local k='efx_key_'..key..'_'
  local left=v.a.combat.boards[v.own].chill
  local a=min(1,left*2)
  local d=min(h,100)*(.56+.32*a)
  local round=w==h
  local u=x+w/2-(slot and 10 or round and h*.19 or h*.24)
  local t=y-h*(slot and .4 or round and .36 or .414)
  local r=slot and d*.27 or d*.38
  v.rect(k..'base',u,t,r+5,r+5,tint(0x347cab,a),true)
  v.rect(k..'halo',u,t,r+2,r+2,tint(0xecffff,a),true)
  icon(v,k..'crystal',u,t,r,103010,a)
  if slot then return end
  local l=x-w/2+h*(round and .25 or .28)
  local top=y-h*.415
  local pulse=.5+.5*sin(left*5+x*.014)
  facet(v,k..'crest',l,top,d*.29,d*.48,186,tint(0x3ca0dd,a))
  facet(v,k..'shine',l-3,top-1,d*.16,d*.44,191,tint(0xb8faff,a))
  facet(v,k..'chip',l+d*.14,top-4,d*.18,d*.35,173,tint(0xffffff,a))
  v.T.star(k..'glint',l-d*.10,top-3,12+8*pulse,tint(0xffffff,a))
  local b=x+w/2-h*.22
  facet(v,k..'tip',b,y+h*.44,.24*d,.45*d,175,tint(0x359cd7,a))
  facet(v,k..'facet',b-2,y+h*.43,.16*d,.39*d,178,tint(0xb3ffff,a))
  facet(v,k..'lip',b-.17*d,y+h*.47,.14*d,.28*d,186,tint(0x59caef,a))
  v.T.star(k..'star',b+1,y+h*.36,15,tint(0xffffff,a))
end

-- 霜沿四角长出。底部控制条和聊天区留空，最后半秒晶尖向边缘收回。
local function frostFrame(v,f,k,left,a,pulse,own,light)
  local mid=f.y+10*f.d
  local melt=1-min(1,left*2)
  local d=min(35,f.d)
  v.rect(k..'veil',f.x,mid,f.w,20*f.d,tint(0x65b9ff,a*(.10+pulse*.04)))
  for side=-1,1,2 do
    local x=f.x+side*f.w/2
    local y=mid+side*10*f.d
    local key=k..side
    v.rect(k..'rim'..side,x,mid,5,20*f.d,tint(0x428bc6,a))
    v.rect(k..'cap'..side,f.x,y,f.w,5,tint(0x428bc6,a))
    v.rect(key..'edgeLit',x-side*2,mid,3,20*f.d,tint(0xf5ffff,a))
    v.rect(key..'capLit',f.x,y-side*2,f.w,3,tint(0xbef7ff,a))
    if not light then
      v.rect(key..'mist',x-side*7,mid,12,20*f.d,tint(0x77e4ff,.25*a))
      v.rect(key..'under',x-side*3,mid,6,20*f.d,tint(0xa3f1ff,.58*a))
      -- 每角一簇切面。长棱沿边生长，短棱伸入盘内，露出格心。
      for sign=-1,1,2 do
        local id=key..'c'..sign
        local top=mid+sign*10*f.d
        local r=d*(1-melt*.84)
        local angle=sign<0 and 180 or 0
        facet(v,id..'b',x-side*.24*r,top-sign*.76*r,.74*r,1.75*r,angle-side*sign*13,tint(0x4097de,.88*a))
        facet(v,id..'c',x-side*.32*r,top-sign*.68*r,.37*r,1.55*r,angle-side*sign*16,tint(0xb9faff,a))
        facet(v,id..'d',x-side*.87*r,top-sign*.15*r,.54*r,1.92*r,side*90+side*sign*10,tint(0x79daf5,a))
        v.rect(id..'jewel',x,top,.42*r,.42*r,tint(0xe6ffff,a),false,nil,45)
        v.T.star(id..'glint',x,top,.67*r,tint(0xffffff,a))
        if own then
          facet(v,id..'e',x-side*.13*r,top-sign*1.86*r,.38*r,1.56*r,angle-side*sign*5,tint(0x84ddff,.75*a))
          facet(v,id..'f',x-side*.9*r,top-sign*.1*r,.21*r,1.64*r,side*90+side*sign*8,tint(0xf4ffff,a))
          v.T.star(id..'spark',x-side*.28*r,top-sign*(1.35+pulse*.24)*r,.38*r,tint(0xffffff,a))
        end
      end
      if own then
        for i=1,3 do
          local id=key..'drift'..i
          local t=(left*.32+i*.29+side*.09)%1
          local yy=f.y+30+t*(20*f.d-60)
          local alpha=a*sin(t*pi)
          v.T.star(id,x-side*(6+5*cos(t*15)),yy,12+8*pulse,tint(0xffffff,alpha))
          v.rect(id..'dust',x-side*(17+6*sin(t*12)),yy+12,5,5,tint(0x66b8ef,alpha),false,nil,45)
        end
      end
    end
  end
end

local function iceClock(v,f,k,left,a,pulse)
  local x,y=f.x,f.y+8*f.d
  -- 让出冻住的活动块，数字全程固定在同一枚徽章内。
  for _,g in ipairs(v.a.groups) do
    if v.fields[g.board]==f and g.piece then
      for _,pt in ipairs(g.piece.cells or {}) do
        local row=pt.row or pt[2]
        if row>=6 and row<=10 then y=f.y+13*f.d end
      end
    end
  end
  local function band(key,w,h,col,dy)
    local u=x+9
    local span=(w-h)*.5
    v.rect(k..key,u,y+dy,w-h+1,h,col)
    for s=-1,1,2 do v.rect(k..key..s,u+s*span,y+dy,h,h,col,true) end
  end
  band('shadow',202,62,tint(0x175297,.24*a),4)
  band('glint',204,62,tint(0xf7ffff,a),0)
  band('trim',199,57,tint(0x4fb4de,a),0)
  band('plate',193,51,tint(0x143c67,a),0)
  v.rect(k..'sheen',x+23,y-20,123,2,tint(0x89ecff,.69*a),true)
  v.rect(k..'jewel',x+103,y,16,16,tint(0xbffbff,a),false,nil,45)
  v.rect(k..'inlay',x+103,y,10,10,tint(0x218cb8,a),false,nil,45)
  v.T.star(k..'pin',x+103,y,10,tint(0xffffff,a))
  local u=x-74
  for i,color in ipairs{0x2078b3,0xf2ffff,0x194979,0xe5fbff} do
    local d=81-i*6
    v.rect(k..'disc'..i,u,y,d,d,tint(color,a),true)
  end
  v.T.arc(k..'timer',u,y,32,math.min(1,left/5),tint(0x53e4ff,a))
  icon(v,k..'crystal',u,y,47+3*pulse,103010,a)
  v.T.star(k..'crown',u-21,y-25,19+pulse*7,tint(0xffffff,a))
  v.T.star(k..'gleam',u+24,y+20,12,tint(0xc1fcff,a))
  v.text(k..'count',x+28,y,130,'冻结 '..math.ceil(left)..' 秒',26,tint(0xf2ffff,a),'toast')
end

-- 只有受控者的窗口结霜，观战和进攻方只看棋盘边缘。密集飞行时保留轮廓与读秒。
local function winter(v,c)
  if not c.boards then return end
  local light=c.fx and #c.fx>16
  for i,b in ipairs(c.boards) do
    local f,left=v.fields[i],b.chill or 0
    if f and left>0 then
      local k='efx_ice'..i..'_'
      local pulse=.5+.5*sin(left*pi*2)
      local a=min(1,left*3)
      local own=i==v.own and not v.a.spectator
      frostFrame(v,f,k,left,a,pulse,own,light)
      if own then
        local w,h=v.viewportW or 1600,v.viewportH or 900
        local xmin,xmax,ymin,ymax=800-w/2,800+w/2,450-h/2,450+h/2
        local cut=v.C and v.C.chat or {w=360,h=154}
        for sign=-1,1,2 do
          local t=k..sign
          local x=sign<0 and xmin or xmax
          local y=sign<0 and ymin or ymax
          local vh=h-(sign<0 and cut.h+4 or 0)
          local ww=w-(sign>0 and cut.w+4 or 0)
          if not light then
            -- 冰层从上下沿向内生长。下沿左端从聊天区右侧开始。
            local depth=(.4+.6*min(1,left*2))
            for j,fraction in ipairs{.054,.091,.238,.47,.635,.89,.955} do
              local u=xmax-ww+ww*fraction
              local r=((j==1 or j==7) and 58 or j*17%23+13)*depth
              local breadth=min(ww*.085,r*1.9)
              local angle=sign<0 and 180 or 0
              local tilt=(fraction-.5)*54*sign
              facet(v,t..'shelf'..j,u,y-sign*r*.29,breadth,r,angle+tilt,tint(0xb4f8ff,.43*a))
              facet(v,t..'floe'..j,u+breadth*.12,y-sign*r*.28,breadth*.43,r*1.14,angle+tilt,tint(0xe3ffff,.53*a))
            end
            for j=1,3 do
              local s=(j*.31+left*.051+sign*.13)%1
              v.T.star(t..'snow'..j,x-sign*(18+9*cos(11*s)),ymin+22+s*(vh-48),12+j*4,tint(0xf4ffff,a*sin(pi*s)))
            end
          end
        end
        if (c.stop or 0)<=0 then iceClock(v,f,k,left,a,pulse) end
      end
    end
  end
end
function M.draw(v)
  local a=v.a
  local c=a.combat
  if not c then return end
  winter(v,c)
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
