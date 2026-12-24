local S={}
S.__index=S
local names={'纳西妲','哥伦比娅','甘雨','刻晴'}
local hints={'附草生核，E 连结当前各列','洒水治疗，E 留下三次潮雨','点射结冰，长按贯穿岩层','引雷破核，E 留楔再按追击'}
local min,max=math.min,math.max
function S.new(g)
 return setmetatable({g=g,dir=1,energy={0,0,0,0},cd={0,0,0,0},stamina=100,serial=0,uses=2,held=0,tier=0,
  charge=0,rain=0,lotus=0,vines=0,garden=0,storm=0,casts=0,bursts=0,reactions=0,types={},shots=0},S)
end
function S:gain(n,active)
 for i=1,4 do self.energy[i]=min(40,self.energy[i]+n+(self.g.hero==i and active or 0)) end
end
local function has(g,x,y,e)
 if y then return g.E.at(g.b,y,x,e) end
end
local function hit(s,x,y,id,from)
 local g=s.g
 if not y or not g.f.cells[y] or (g.f.cells[y][x] or 0)==0 then return end
 local el=({4,6,3,1})[id]
 g:effect(id,x,y,from,.53)
 if id==3 and has(g,x,y,10) then el=5 end
 g.E.apply(g.c,1,y,x,{el=el,units=1,source=1})
end
local function top(s,x,id,from)
 hit(s,x,s.g:top(x),id,from)
end
local function contains(a,x)
 for _,v in ipairs(a) do if v==x then return true end end
end
function S:react()
 local g=self.g
 if self.serial>=g.c.serial then return end
 local from=self.serial;self.serial=g.c.serial
 local triggered,water
 for _,e in ipairs(g.c.fx) do
  if e.id>from and e.kind=='reaction' and e.board==1 and not e.gift and not e.air and not e.pulse then
   local spec=g.E.byIcon(e.icon,e.variant)
   local k=spec and spec.kind or '?'
   self.reactions=self.reactions+1;self.types[k]=(self.types[k] or 0)+1;if not self.spark then self:gain(1,2);self.spark=true end
   local x,y=e.col,e.row
   if k=='hyper' then
    local depth=0
    for row=y,20 do
     if g:erase(x,row) then depth=depth+1 end
     if depth==5 then break end
    end
    g:effect('bolt',x,y,{x=x,y=20},.86);g:say('超绽放  ·  草原核击穿下方岩层')
   elseif k=='charged' then
    for _,dx in ipairs({-1,1}) do
     for i=1,3 do
      local col=x+i*dx
      local row=g:top(col)
      if not row or math.abs(row-y)>1 or not has(g,col,row,6) then break end
      g:effect(4,col,row,{x=x,y=y});g:erase(col,row)
     end
    end
    g:erase(x,y);g:say('感电  ·  冲走相连的湿岩')
   elseif k=='freeze' then g:say('水已冻结  ·  直落砸碎周围岩层')
   elseif k=='bloom' then g:say('绽放  ·  雷击草原核能穿五层')
   elseif k=='shatter' then g:say('碎冰  ·  周围岩层崩解') end
   if self.rain>0 and spec and (spec.a==6 or spec.b==6) then water=true end
   if self.vines>0 and contains(self.links,x) then triggered={x=x,y=y} end
  end
 end
 if water and not self.healed then g:heal(48);self.healed=true end
 if triggered and not self.echoed then
  self.echoed=true;self.echoes=(self.echoes or 0)+1
  for _,x in ipairs(self.links) do
   if x~=triggered.x then
    local y=g:top(x)
    if y then g:effect(1,x,y,triggered,1);g:dig(x,1,'vine');top(self,x,1) end
   end
  end
  g:say('蕴种印共鸣  ·  破岩后继续附草')
 end
end
function S:cancel()
 self.held=0;self.tier=0;self.charge=0;self.charging=false
end
-- Fields bind to a lane, not a row. A wedge binds to the actual rock.
function S:shift(rows,dy)
 local w=self.wedge
 if not w then return end
 local y=w.y
 for _,r in ipairs(rows) do
  if r==y then self.wedge=nil;return end
  if y<r then w.y=w.y+1 end
 end
 w.y=w.y+dy
 if w.y<1 then self.wedge=nil end
end
function S:step(dt)
 if self.wedge and (self.g.f.cells[self.wedge.y][self.wedge.x] or 0)==0 then self.wedge=nil end
 if not self.charging then return end
 self.held=self.held+dt
 local g=self.g
 local high=g.hero==3 and g.p and g.ab.dropRows(g.f,1)>=5
 self.charge=min(1,self.held/(high and .98 or .39))
 self.tier=high and self.held>=.98 and 2 or self.held>=.39 and 1 or 0
end
function S:preview(heavy)
 local g=self.g
 local x=g:aim()
 if not x then return {} end
 if not heavy then
  local y=g:top(x);return y and {{x=x,y=y}} or {}
 end
 local blocked,out={},{}
 for _,p in ipairs(g:targets(self.tier==2 and 2 or 0)) do
  if not blocked[p.x] then
   out[#out+1]=p
   if g.hero==3 and has(g,p.x,p.y) then blocked[p.x]=true end
  end
 end
 return out
end
local function strike(s)
 local g=s.g
 local id=g.hero
 local x,y=g:aim()
 local heavy=s.tier>0
 if heavy and s.stamina<40 then g:say('体力不足  ·  落块恢复体力');return end
 local t=g:top(x)
 if not heavy and not t then g:say('这一列已空，移动准星再出手');return end
 local a=s:preview(heavy)
 if id==4 and not heavy and t then
  local gap=30
  for _,v in ipairs(g.ab.ghost(g.f,1).cells) do if v.col==x then gap=min(gap,t-v.row) end end
  if gap>1 then g:say('剑够不到井底  ·  旋转贴近或蓄力斩');return end
 end
 if #a==0 then g:say('移到岩层上方再出手');return end
 if heavy then s.stamina=s.stamina-40 end
 s.uses=s.uses-1;s.shots=s.shots+1
 s.lastTier=s.tier;s.lastTargets=#a
 if s.tier==2 then s.fullShots=(s.fullShots or 0)+1 end
 local origin={x=x,y=y}
 for _,p in ipairs(a) do
  local col,row=p.x,p.y
  if heavy and id==3 and not has(g,col,row) then
   g:effect(3,col,row,origin);g:erase(col,row)
  elseif heavy and id==4 and has(g,col,row,1) then g:dig(col,2,'bolt')
  else hit(s,col,row,id,origin) end
 end
 if id==2 and heavy then g:heal(44) end
 if id==1 and heavy then
  for _,col in ipairs(g:profile()) do
   local y=g:top(col)
   if y and has(g,col,y,4) then g:effect('vine',col,y);g:erase(col,y) end
  end
 end
 s:react();g:free()
end
local function skill(s)
 local g=s.g
 local h=g.hero
 local x,y=g:aim()
 local origin={x=x,y=y}
 if h==4 and s.wedge then
  local w=s.wedge
  local sign=x<w.x and 1 or -1
  while x~=w.x and g:moveInstant(sign) do x=g:aim() end
  s.wedge=nil;s.cd[4]=4
  if x==w.x then hit(s,x,w.y,4,origin);s:react();g:dig(x,2,'bolt');g:say('雷楔追击  ·  破开两层')
  else g:say('岩壁挡住了追击') end
  return
 end
 if s.cd[h]>0 then g:say('再落 '..s.cd[h]..' 块，战技就绪');return end
 s.cd[h]=4;s.casts=s.casts+1
 if h==1 then
  s.vines=3;s.links=g:profile();s.echoed=false
  for _,col in ipairs(s.links) do top(s,col,1,origin) end
  g:say('蕴种印  ·  一列反应，其他列破岩')
 elseif h==2 then
  s.rain=3;s.cloud=g:profile()
  for _,col in ipairs(s.cloud) do top(s,col,2,origin) end
  g:say('潮雨  ·  留场三块，遇水反应回血')
 elseif h==3 then
  s.lotus=2;s.flower=x;top(s,x,3,origin)
  g:say('冰莲  ·  接下来两次落定，追射这一列')
 else
  local row=g:top(x)
  if not row then s.cd[h]=0;s.casts=s.casts-1;g:say('此处无岩石可放置雷楔');return end
  s.wedge={x=x,y=row}
  g:effect(4,x,row,origin);g:say('雷楔已留  ·  再按 E 闪回并斩击')
 end
end
local function burst(s)
 local g=s.g
 local h=g.hero
 if s.energy[h]<40 then g:say('爆发能量  '..s.energy[h]..' / 40  ·  落块与反应充能');return end
 s.energy[h]=0;s.bursts=s.bursts+1
 local x,y=g:aim()
 if h==1 then
  s.garden=4;g:say('心景幻成  ·  救出一星，其他星井开两层')
  for _,p in ipairs(g.stars) do top(s,p.x,1,{x=x,y=y}) end
 elseif h==2 then g.ward=true;g:heal(125);g:say('月域  ·  下次涨潮无伤，压住岩层')
 elseif h==3 then
  s.storm=3;g:say('降众天华  ·  三次落块后追加冰雨')
  for _,p in ipairs(g:targets(1)) do hit(s,p.x,p.y,3,{x=x,y=y}) end
 else
  g:say('天街巡游  ·  全场落雷')
  for i=1,10 do top(s,i,4,{x=x,y=y}) end
  s:react()
  for i=1,10 do g:dig(i,1,'bolt') end
 end
end
function S:press(k)
 local g=self.g
 if g.status~='play' then return end
 local slot=tonumber(k:match('^hero(%d)$'))
 if slot then
  local h=g.team[slot]
  if h then self:cancel();g.hero=h;g:say(names[h]..'  ·  '..hints[h],2.5) end
  return
 end
 if not g.g.piece then return end
 if k=='dash' then
  if self.stamina>=15 and g:moveInstant(self.dir) then
   g:moveInstant(self.dir);self.stamina=self.stamina-15
  else g:say('冲刺受阻或体力不足') end
 elseif self.charging then return
 elseif k=='attack' then
  if self.uses<=0 then g:say('本块已出手两次，落定后恢复');return end
  self.charging=true
 elseif k=='skill' then skill(self)
 elseif k=='burst' then burst(self) end
 self:react();g:free()
end
function S:release(k)
 if k=='attack' and self.charging then
  if self.g.g.piece and self.g.status=='play' then strike(self) end
  self:cancel()
 end
end
function S:land(p,lines)
 local g=self.g
 self:cancel();self.uses=2
 self.stamina=min(100,self.stamina+(g.lesson and 40 or 22)+lines*8)
 self:gain(2+lines*3,2);self.spark=false
 for i=1,4 do self.cd[i]=max(0,self.cd[i]-1) end
 if self.rain>0 then
  for _,x in ipairs(self.cloud) do top(self,x,2) end
  if g.hero~=2 then self.offRain=(self.offRain or 0)+1 end
 end
 if self.lotus>0 then
  local x=self.flower
  local y=g:top(x)
  if y and not has(g,x,y) then g:dig(x,1,'ice') else top(self,x,3) end
 end
 if self.storm>0 and p then
  local used={}
  for _,v in ipairs(p.cells) do
   local x=p.x+v[2]-1
   if not used[x] then
    used[x]=true;top(self,x,3);g:dig(x,1,'ice')
   end
  end
 end
 self:react();g:free()
 for _,n in ipairs({'rain','lotus','storm','garden','vines'}) do self[n]=max(0,self[n]-1) end
 self.echoed=false;self.healed=false
end
return S
