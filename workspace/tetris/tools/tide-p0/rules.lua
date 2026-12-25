local cfg=require('lua/tetris/config')
local A=require('lua/tetris/core_arena')
local E=require('lua/tetris/core_element')
local B=require('lua/tetris/core_burst')
local P=require('lua/tetris/core_pieces').new{shapes=cfg.SHAPES,cols=10}
local SM=require('lua/tetris/core_mp_skill')
local AB=require('lua/tetris/core_arena_board')
local Board=require('lua/tetris/core_board')
local R={}
R.__index=R
-- The arena owns all piece movement, contacts, compaction, native reactions and gravity.
-- The expedition owns rock seams, stars and the incoming tide. Every turn persists.
local min,max=math.min,math.max
local function random(seed)
 local v=seed
 return function(n) v=(48271.0*v)%2147483647;return math.floor(v%n)+1 end
end
local function bag(seed)
 local roll=random(seed*113+47)
 local q={'I','T','S','J','O','L','Z'}
 return {take=function()
  if #q==0 then
   q={'T','S','I','J','O','Z','L'}
   for j=#q,2,-1 do local k=roll(j);q[k],q[j]=q[j],q[k] end
  end
  return table.remove(q,1),1
 end}
end
local function solid(g,x,y)
 local row=g.f.cells[y]
 return row and row[x] and row[x]~=0
end
function R:top(x)
 if not x or x<1 or x>10 then return nil end
 for y=1,20 do if solid(self,x,y) then return y end end
end
function R:aim()
 local p=self.g.piece
 if not p then return nil end
 for i,v in ipairs(p.cells) do
  if E.rune(p.aura,i,p.name) then return p.x+v[2]-1,p.y+v[1]-1 end
 end
 return p.x+p.cells[1][2]-1,p.y+p.cells[1][1]-1
end
-- A projection follows the actual columns of the rotated tetromino. Its depth
-- in each column is exactly the number of occupied cells in that column.
function R:profile()
 local p=self.g.piece
 if not p then return {},{} end
 local cols,depth={},{}
 for _,v in ipairs(p.cells) do
  local x=p.x+v[2]-1
  if not depth[x] then cols[#cols+1]=x;depth[x]=0 end
  depth[x]=depth[x]+1
 end
 table.sort(cols)
 return cols,depth
end
function R:targets(extra)
 local cols,d=self:profile()
 local a={}
 local key=self:aim()
 for _,x in ipairs(cols) do
  local k=d[x]+(x==key and extra or 0)
  for y=1,20 do
   if solid(self,x,y) then
    a[#a+1]={x=x,y=y};k=k-1
    if k==0 then break end
   end
  end
 end
 return a
end
function R:effect(kind,x,y,from,life)
 local z=self.fx
 if #z>=30 then table.remove(z,1) end
 z[#z+1]={k=kind,x=x,y=y,ox=from and from.x or x,oy=from and from.y or y,t=0,d=life or .55}
end
function R:say(t,d)
 self.note=t; self.notes=d or 1.65
end
function R:erase(x,y,silent)
 if not solid(self,x,y) then return false end
 self.f.cells[y][x]=0
 self.b.body[32*y+x]=nil
 while E.remove(self.b,y,x) do end
 self.b.rev=self.b.rev+1
 self.broken=self.broken+1
 if not silent then self:effect('pop',x,y) end
 return true
end
function R:roof(star)
 local n=0
 for y=1,star.y-1 do if solid(self,star.x,y) then n=n+1 end end
 return n
end
function R:findStar(x)
 local match
 for _,p in ipairs(self.stars) do
  if p.x==x and (not match or match.y>p.y) then match=p end
 end
 return match
end
function R:heal(n)
 local b=self.b
 local gain=min(n,b.max-b.hp)
 if gain>0 then
  b.hp=b.hp+gain;b.rev=b.rev+1
  E.fx(self.c,'heal',1,1,{amount=gain,el=6})
 end
end
local function fatal(g,hp,source)
 if hp>0 and g.b.hp==0 then g.fatal={source=source,cost=hp,time=g.time,wave=g.wave} end
end
local function damage(g,n,source)
 local b=g.b
 local before=b.hp
 local loss=min(b.shield or 0,n)
 b.shield=(b.shield or 0)-loss
 b.hp=max(0,b.hp-n+loss);b.rev=b.rev+1
 fatal(g,before,source)
 g.losses=g.losses+1
 g.hurt=.8
end
local function exposed(g)
 local change=0
 for i=#g.stars,1,-1 do
  local p=g.stars[i]
  if p.gone or not solid(g,p.x,p.y) or g:roof(p)==0 then
   if not p.gone then g:erase(p.x,p.y,true) end
   table.remove(g.stars,i)
   g:effect('star',p.x,p.y,nil,1.45)
   g.saved=g.saved+1;change=change+1
  end
 end
 return change
end
function R:free()
 local n=exposed(self)+(self.caughtNow or 0);self.caughtNow=nil
 local sk=self.skills
 if n>0 then
  self.safe=true
  self.combo=self.combo+n
  self.best=max(self.best,self.combo)
  self.flash=1.4
  if sk then
   sk:gain(2*n,2*n)
   sk.stamina=min(100,sk.stamina+n*12)
   if sk.garden>0 then
    for _,p in ipairs(self.stars) do self:dig(p.x,2,'vine') end
    self:say('草木共鸣  ·  其余星井破开两层')
   end
  end
  while true do local more=exposed(self);if more==0 then break end;n=n+more end
 end
 if self.saved>=self.goal then self.status='win';self.reason='群星归海' end
 return n
end
function R:dig(x,n,kind)
 local y=self:top(x)
 if not y then return 0 end
 local count=0
 for r=y,20 do
  if self:erase(x,r) then count=count+1;if count==n then break end end
 end
 if count>0 then self:effect(kind or 'bolt',x,y,nil,.65) end
 return count
end
local function move(y,rows)
 local a=y
 for _,r in ipairs(rows) do
  if y==r then return nil elseif y<r then a=a+1 end
 end
 return a
end
local function clear(g,rows)
 for _,p in ipairs(g.stars) do
  local y=move(p.y,rows)
  if not y then p.gone=true else p.y=y end
 end
 if g.sky then g.sky.y=move(g.sky.y,rows) end
 if g.skills then g.skills:shift(rows,0) end
end
-- Tides lift the actual field. There is no replacement board between layers.
local bases={'#w#..##w##','##..######','##w##..###','#######..#','####..###w','###.####.#','..####w###'}
local function color(x,y)
 return cfg.SHAPES[({'I','J','I','S','J','S','T'})[1+((x+1)//3+2*(y//2))%7]].color
end
local function fill(g,y,text)
 local row=g.f.cells[y]
 for x=1,10 do
  local k=text:sub(x,x)
  if k~='.' then
   row[x]=color(x,y)
   if k=='w' then E.put(g.c,1,y,x,6,36)
   elseif k=='d' then E.put(g.c,1,y,x,4,36)
   elseif k=='o' then E.put(g.c,1,y,x,4,32,false,false,'core')
   elseif k=='i' then E.put(g.c,1,y,x,3,26,false,false,'frozen') end
  else row[x]=0 end
 end
end
local function place(g,x,y)
 g.stars[#g.stars+1]={x=x,y=y}
 g.f.cells[y][x]=cfg.SHAPES.O.color
end
local function forecast(g)
 local roll=g.roll
 local taken={}
 for _,v in ipairs(g.stars) do taken[v.x]=true end
 local x
 for i=1,15 do
  x=roll(10)
  if not taken[x] and x~=g.entrance then break end
 end
 if taken[x] then for i=1,10 do if not taken[i] then x=i;break end end end
 g.entrance=x
 g.wet=min(7,max(1,x+roll(4)-3))
end
local function rise(g)
 local cells=g.f.cells
 local shift=2
 local over=false
 for x=1,10 do if solid(g,x,1) or solid(g,x,2) then over=true end end
 if over and g.lesson then
  if g.safeAtTide then
   g:say('救星护佑  ·  本次岩层停止上升',2)
   g.averted=true
   return
  end
  damage(g,150,'surge')
  for y=1,4 do for x=1,10 do g:erase(x,y) end end
  g.surge=true
 end
 if over and not g.lesson then g.status='loss';g.reason='潮水把岩层推到了顶端';return end
 for y=1,20-shift do cells[y]=cells[y+shift] end
 for y=19,20 do cells[y]={} end
 E.moveBodies(g.b,{},-shift,cells)
 for i=#g.b.marks,1,-1 do
  local m=g.b.marks[i];m.row=m.row-shift
  if m.row<1 then table.remove(g.b.marks,i) end
 end
 for _,p in ipairs(g.stars) do p.y=p.y-shift end
 if g.skills then g.skills:shift({},-shift) end
 for _,q in ipairs(g.c.sprouts) do if q.board==1 then q.fromRow=max(1,q.fromRow-2) end end
 for y=19,20 do
  local r=bases[g.roll(#bases)]
  if g.roll(2)==2 then r=r:reverse() end
  local k=g.entrance
  if y==19 then r=r:sub(1,k-1)..'#'..r:sub(k+1) end
  if y==20 and r:sub(k,k)=='.' and not r:sub(1,k-1):find('%.') and not r:sub(k+1):find('%.') then
   r=k==1 and r:sub(1,9)..'.' or '.'..r:sub(2)
  end
  fill(g,y,r)
 end
 place(g,g.entrance,20)
 g.b.rev=g.b.rev+1
 g.pulse=1.05
end
-- A floating star is tied to a specific empty square until the next tide.
-- Destroy its support and the exact same drop can sail right past it.
local function float(g)
 local x0=(g.entrance+g.wave*3)%10+1
 g.sky=nil
 for j=0,9 do
  local x=(x0-1+j)%10+1
  local y=(g:top(x) or 21)-1
  if y>=5 and x~=g.entrance then
   g.sky={x=x,y=math.max(5,y-(g.zone==2 and 1 or 0))}
   break
  end
 end
end
function R:catches(p)
 if self.sky and p then
  for _,z in ipairs(p.cells) do
   if z.col==self.sky.x and z.row==self.sky.y then return true end
  end
 end
 return false
end
local function tide(g)
 local shield=g.safe or g.ward
 g.safeAtTide=shield;g.averted=false;g.surge=false
 if not shield then damage(g,g.lesson and 120 or 235,'tide') end
 g.sky=nil
 g.wave=g.wave+1
 g.zone=min(3,1+g.wave//3)
 g.beat=g.lesson and g.lesson.beat or 3;g.safe=false
 local x=g.entrance
 if g.ward then
  g:say('月域消潮  ·  海面平静，恢复生命',2)
  g:heal(125);g.ward=false
  -- The new star rides an existing rock when the flood is cancelled.
  local y
  for r=20,2,-1 do if solid(g,x,r) and g:top(x)<r then y=r;break end end
  if y then place(g,x,y)
  else
   place(g,x,20)
   if not solid(g,x,19) then g.f.cells[19][x]=color(x,19) end
  end
  g.b.rev=g.b.rev+1
 else
  rise(g)
  if not g.averted then
   g:say(g.surge and '触顶救场  ·  清除顶部四行' or shield and '救星免伤  ·  岩层上升两行' or '潮水上涨  ·  本潮未救星',2)
  end
 end
 if g.status~='play' then return end
 local width=g.zone==1 and 3 or g.zone==2 and 4 or 2
 for dx=0,width-1 do
  local col=g.wet+dx
  local y=g:top(col)
  if y then
   g:effect('rain',col,y,nil,.9)
   E.apply(g.c,1,y,col,{el=6,units=1,source=1})
  end
 end
 if g.zone>=2 then
  local col=g.zone==2 and (x+2)%10+1 or x
  local y=g:top(col)
  if y then E.apply(g.c,1,y,col,{el=g.zone==2 and 4 or 3,units=1,source=1}) end
 end
 float(g)
 forecast(g)
end
local function frame(g,dt)
 g.fatal=nil
 g.time=g.time+dt
 for _,k in ipairs{'hurt','flash','notes','pulse'} do g[k]=max(0,g[k]-dt) end
 for i=#g.fx,1,-1 do local f=g.fx[i];f.t=f.t+dt;if f.t>f.d then table.remove(g.fx,i) end end
 local sk=g.skills
 if sk then sk:step(dt) end
 local a=g.arena
 a._events={}
 if g.lesson and g.lesson.still then g.g.gravityAcc=0 end
 local ok=a:step(dt)
 g.b.chill=0
 local accepted,why
 for _,ev in ipairs(a._events) do if ev.type=='input' then accepted,why=ev.ok,ev.reason end end
 g.p=g.g.piece
 g.count=g.g.pieceCount
 if sk then sk:react() end
 g:free()
 if g.landed then
  local lock=g.landed;g.landed=nil;g.beat=max(0,g.beat-1)
  if sk then sk:land(lock.piece,lock.cleared or 0) end
  g:free()
  if g.saved==g.previous then g.combo=0 end
  g.previous=g.saved
  if g.lesson and g.lesson.afterLock then g.lesson.afterLock(g,lock) end
  if g.status=='play' and ((g.lesson and g.lesson.beat and g.beat<=0) or
    (not g.lesson and (g.beat<=0 or (#g.stars==0 and not g.sky)))) then
   tide(g)
  end
  if sk then sk:react() end
  g:free()
  g.history[#g.history+1]={n=g.count,saved=g.saved,hp=g.b.hp,lines=g.b.cleared,wave=g.wave,hero=g.hero}
 end
 g.hp=g.b.hp;g.lines=g.b.cleared
 if g.hp>0 then g.fatal=nil end
 if g.status=='play' and (not ok or g.f.over or g.b.hp<=0 or a._active.result) then
  local source=g.fatal and g.fatal.source
  g.status='loss'
  if g.hp>0 then g.reason='井口被封住了'
  elseif source=='spawn' then g.reason='堆到顶端，生命耗尽'
  elseif source=='tide' and not g.lesson then g.reason='潮水耗尽了生命'
  else g.reason='生命耗尽' end
 end
 return accepted,why
end
function R:input(act)
  if self.status~='play' or not self.g.piece then return false,'inactive' end
  if not (act=='left' or act=='right' or act=='rot' or act=='hard' or act=='soft' or act=='hold' or act=='hold2') then return false,'unknown' end
  local ok,why=self.arena:input(1,act)
  if not ok then return false,why end
  return frame(self,0)
end
function R:moveInstant(dx)
  if dx==-1 then return self:input('left') end
  if dx==1 then return self:input('right') end
  return false,'bad direction'
end
function R:step(dt)
  if self.status~='play' then return false end
  local remaining=math.max(dt or 0,0)
  repeat
    local step=math.min(1/60,remaining)
    frame(self,step)
    remaining=remaining-step
  until remaining<1e-7 or self.status~='play'
  return true
end

function R.new(seed,team,lesson)
 seed=seed or 1
 team=team or {3,2,1,4}
 local self=setmetatable({seed=seed,team=team,hero=team[1],status='play',time=0,count=0,saved=0,caught=0,goal=14,previous=0,
  flash=0,hurt=0,pulse=0,notes=0,roll=random(seed*71+11),wave=0,beat=3,zone=1,safe=false,stars={},fx={},E=E,
  losses=0,combo=0,best=0,broken=0,earnedLines=0,history={}},R)
 self.lesson=lesson
 if lesson then self.goal=lesson.goal or 1000;self.beat=lesson.beat or 0 end
 local rng=bag(seed)
  -- Per-match adapters only. All locks, reactions, gravity, hold restrictions and natural charge use core_arena.
  local combat={}
  for key,v in pairs(E) do combat[key]=v end
  -- A blocked spawn can exhaust health between tides. Observe the actual
  -- charge inside this match; a previous rescue effect can still be visible.
  combat.rescue=function(c,i)
    local before=c.boards[i].hp
    local result=E.rescue(c,i)
    if i==1 then fatal(self,before,'spawn') end
    return result
  end
  combat.clear=function(c,i,rows)
    if i==1 and #rows>0 then clear(self,rows) end
    E.clear(c,i,rows)
    if i==1 and #rows>0 then
     self.earnedLines=self.earnedLines+#rows
     for _,p in ipairs(self.stars) do
      if not p.gone then self:dig(p.x,#rows,'line') end
     end
     self:free()
    end
  end
  local num={}
  for k,v in pairs(cfg.NUM) do num[k]=v end
  num.TACTIC={}
  for k,v in pairs(cfg.NUM.TACTIC) do num.TACTIC[k]=v end
  num.TACTIC.SPEED={49,46,42,39,36,34,32,30,30,30,30,30}
  if lesson then
   for j=1,12 do num.TACTIC.SPEED[j]=lesson.speed or 78 end
  end
  num.TACTIC.ENTRY=lesson and .28 or .42
  local a=A.new{pieces=P,skill=SM,arenaBoard=AB,boardModule=Board,combat=combat,burst=B,num=num,rngs={rng,{take=function() return 'O',1 end}}}
  assert(a:begin{mode=1,players={1,2},matchSeconds=3600})
  local st=a._active
  st.groups[2].active=false
  a._board.removePiece(st.boards[2],2)
  st.groups[2].piece=nil
  -- The combat module uses two fields for reactions. The second is a passive projectile sink.
  -- An empty field cannot create return reactions against the player.
  self.arena,self.g,self.ab=a,st.groups[1],a._board
  self.f,self.c,self.b=st.boards[1],st.combat,st.combat.boards[1]
  self.c.practice=true
  local settle=self.ab.settleLock
  self.ab.settleLock=function(board,gid,after)
    if gid==1 and self.skills then
     if lesson and self.skills.charging then self.interrupted='方块已落定，蓄力中断' end
     self.skills:cancel()
    end
    if gid==1 and self:catches({cells=self.ab.pieceCells(board.pieces[gid])}) then
     self:effect('star',self.sky.x,self.sky.y,nil,1.35)
     self.sky=nil;self.caught=self.caught+1;self.saved=self.saved+1;self.caughtNow=1
    end
    local result=settle(board,gid,after)
    if gid==1 then self.landed=result end
    return result
  end
  local rows={'...w#..ww.','##.####.#.','##.###o.#.','###.##.#.#','#.####.###','########..'}
  if lesson then
   for i,v in ipairs(lesson.rows) do assert(#v==10);fill(self,20-#lesson.rows+i,v) end
   for _,p in ipairs(lesson.stars or {}) do place(self,p[1],p[2]) end
   if lesson.sky then self.sky={x=lesson.sky[1],y=lesson.sky[2]} end
  else
   for i,v in ipairs(rows) do fill(self,14+i,v) end
   place(self,4,17);place(self,8,19)
  end
  forecast(self)
  frame(self,0)
  return self
end
return R
