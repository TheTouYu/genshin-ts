-- 实体保留底色，附着、反应产物和生命独立。时间均为对局秒，开大时由宿主暂停。
local M = {}
local min, max, floor = math.min, math.max, math.floor
local E, F, I, D, G, W, A = 1, 2, 3, 4, 5, 6, 7 -- 雷火冰草岩水风
M.ELEMENT = { T=E, Z=F, I=I, S=D, O=G, J=W, L=A }
M.NUM = { hp=1000, top=350, rows=5, life=36, spread=22, quick=20, shred=18, shield=65,
  physical={16,38,66,100}, attack=12, heal=8, flight=.36, freeze=.65,
  chill=3, immunity=4, frozen=20, core=18, burn=20, flameStep=4, debris=.52, sprout=.4 }
local N = M.NUM
local dirs = { {1,0}, {0,-1}, {0,1}, {-1,0} }
local pairsById,byIcon = {},{}
M.REACTIONS,M.EXTRAS = {},{}
local function register(a,b,kind,label,id,variant)
  local p={kind=kind,label=label,icon=id,a=a,b=b,variant=variant or 0}
  byIcon[id*4+p.variant]=p
  if variant then M.EXTRAS[#M.EXTRAS+1]=p
  else
    pairsById[a*8+b],pairsById[b*8+a]=p,p
    M.REACTIONS[#M.REACTIONS+1]=p
  end
  return p
end
register(W,F,'vapor','蒸发',103027)
register(F,I,'melt','融化',103024)
for k,x in ipairs({E,F,I,W}) do
  register(A,x,'swirl','扩散',103028+k)
  register(G,x,'crystal','结晶',103015+k)
end
register(I,E,'conduct','超导',103028)
register(D,E,'quicken','激化',103025)
register(E,F,'overload','超载',103021)
register(I,W,'freeze','冻结',103022)
register(W,E,'charged','感电',103020)
register(F,D,'burn','燃烧',103015)
register(D,W,'bloom','绽放',103026)
local extra=register(E,D,'aggravate','超激化',103025,1)
local spread=register(D,D,'spread','蔓激化',103025,2)
local shatter=register(G,I,'shatter','碎冰',103022,1)
local hyper=register(E,D,'hyper','超绽放',103026,1)
local burgeon=register(F,D,'burgeon','烈绽放',103026,2)
function M.byIcon(id,variant)
  return byIcon[id*4+(variant or 0)]
end
function M.reaction(el,old,quick,state)
  if quick then return el==D and spread or el==E and extra or nil end
  if state=='core' then return el==E and hyper or el==F and burgeon or nil end
  if state=='frozen' and el==G then return shatter end
  return pairsById[el*8+old]
end
function M.match(el,m)
  if not m then return nil end
  return M.reaction(el,m.el,m.quick,m.state)
end
function M.life(m)
  if m.weak then return N.spread end
  if m.quick then return N.quick end
  return N[m.state] or N.life
end
local function copy(t)
  local out={}
  for k,v in pairs(t) do if type(v)~='table' then out[k]=v end end
  return out
end
local function list(t)
  local out={}
  for i,v in ipairs(t) do out[i]=copy(v) end
  return out
end
local function health(n)
  return {hp=n,max=n,shield=0,shieldEl=0,superconduct=0,marks={},rev=0,chill=0,ward=0,energy=0}
end
function M.new(fields,opts)
  opts=opts or {}
  local hp=opts.hp or N.hp
  return { fields=fields, boards={health(hp),health(hp)}, pursuit={},seeds={},sprouts={},fx={},shots={},
    serial=0,clock=0,stop=0,stopTotal=N.freeze,caster=0,deathmatch=opts.deathmatch or false,
    practice=opts.practice or false }
end
function M.snapshot(c)
  local s=copy(c)
  s.seeds,s.pursuit,s.fx,s.boards=list(c.seeds),list(c.pursuit),list(c.fx),{}
  for i,b in ipairs(c.boards) do
    s.boards[i]=copy(b)
    s.boards[i].marks=list(b.marks)
  end
  return s
end
function M.fx(c,kind,bi,dur,e)
  c.serial=c.serial+1
  e=e or {}
  e.id,e.kind,e.board,e.age,e.dur=c.serial,kind,bi,0,dur
  if #c.fx>=32 then table.remove(c.fx,1) end
  c.fx[#c.fx+1]=e
  return e
end
local function changed(b) b.rev=b.rev+1 end
local function at(b,r,x)
  for i,m in ipairs(b.marks) do
    if m.row==r and m.col==x then return m,i end
  end
end
M.at=at
local function remove(b,r,x)
  local m,i=at(b,r,x)
  if m then table.remove(b.marks,i); changed(b) end
  return m
end
function M.put(c,bi,r,x,el,left,quick,weak,state)
  local b=c.boards[bi]
  local m=at(b,r,x)
  if not m then m={row=r,col=x}; b.marks[#b.marks+1]=m end
  m.state=state
  m.el,m.left,m.quick,m.weak=el,left or N.life,quick or false,weak or false
  changed(b)
  return m
end
-- 多组共盘时吸收集中攻击与顶出失误。同盘每多一组，有效生命增加三分之一。
function M.grouped(c,amount)
  local a,b=c.fields[1],c.fields[2]
  local n=max(a and a.groupIds and #a.groupIds or 1,b and b.groupIds and #b.groupIds or 1)
  if n<=1 or amount<=0 then return amount end
  return max(1,floor(amount*3/(n+2)+.5))
end
-- 管理对盘伤害的唯一入口。额外破盾不会溢出到生命。同属性盾用一半盾值挡住一击。
local function damage(c,bi,amount,el,breaker)
  if bi==2 and c.practice then
    if el~=0 then c.bonus=(c.bonus or 0)+amount end
    return
  end
  local b=c.boards[bi]
  if b.hp==0 or amount<=0 then return end
  local original=b.hp
  if b.shield>0 then
    local k=b.shieldEl==el and 2 or 1
    local absorbed=min(b.shield*k,amount)
    b.shield=max(0,b.shield-math.ceil(absorbed/k)-(breaker or 0))
    if b.shield==0 then b.shieldEl=0 end
    amount=amount-absorbed
  end
  b.hp=max(0,b.hp-M.grouped(c,amount))
  changed(b)
  M.fx(c,'hit',bi,0.62,{amount=original-b.hp,el=el})
end
local function heal(c,bi,amount)
  local b=c.boards[bi]
  amount=min(b.max-b.hp,amount)
  if b.hp>0 and amount>0 then
    b.hp=b.hp+amount
    changed(b)
    M.fx(c,'heal',bi,0.62,{amount=amount,el=W})
  end
end
local function occupied(c,bi,r,x)
  local f=c.fields[bi]
  return f and f.cells[r] and (f.cells[r][x] or 0)~=0
end
local function first(c,bi,x)
  local f=c.fields[bi]
  if not f then return nil end
  for r=1,f.rows do if occupied(c,bi,r,x) then return r end end
end
function M.mapColumn(x,src,dst)
  return min(dst,1+((2*x-1)*dst)//(2*src))
end
local function aimRow(c,to,x,kind,rows)
  local top=first(c,to,x)
  if kind=='shard' then return top and max(1,top-1) or rows end
  return top or rows
end
local function launch(c,kind,from,r,x,to,col,el,left,power,color,lane)
  local dst=c.fields[to]
  local dur=kind=='shard' and N.debris or N.flight
  local e=M.fx(c,kind,to,dur,{fromBoard=from,fromRow=r,fromCol=x,
    row=aimRow(c,to,col,kind,(dst or c.fields[from]).rows),
    col=col,el=el,left=left,due=c.clock+dur,power=power,color=color,lane=lane})
  c.shots[#c.shots+1]=e
end
local function fire(c,bi,m)
  local to=3-bi
  local src,dst=c.fields[bi],c.fields[to]
  local col=M.mapColumn(m.col,src.cols,dst and dst.cols or src.cols)
  launch(c,'shot',bi,m.row,m.col,to,col,m.el,m.left)
  if m.el==W then heal(c,bi,N.heal) end
end

-- 选中表面有雷/火的列，其次选堆得最高的列。同分靠近原列，避免随机分歧。
local function bloomShots(c,owner,bi,r,x,guided)
  local to=3-owner
  local f=c.fields[to]
  local cols=(f or c.fields[bi]).cols
  local middle=M.mapColumn(x,c.fields[bi].cols,cols)
  if guided then
    local best,col
    for j=1,cols do
      local y=first(c,to,j)
      if y then
        local m=at(c.boards[to],y,j)
        local value=(M.match(D,m) and 1000 or 0)-y*32-math.abs(j-middle)
        if not best or value>best then best,col=value,j end
      end
    end
    launch(c,'shot',bi,r,x,to,col or middle,D,N.spread,36)
  else
    middle=max(2,min(cols-1,middle))
    for j=middle-1,middle+1 do launch(c,'shot',bi,r,x,to,j,D,N.spread,10,nil,j-middle) end
  end
end
local function sprout(c,bi,m)
  -- 仅权威盘生成。一枚原核只补一格，化为实体后不带附着。
  if not c.fields or not c.fields[bi] or #c.sprouts>=8 then return end
  c.sprouts[#c.sprouts+1]={board=bi,fromRow=m.row,fromCol=m.col,t=0}
end
local function holes(f,y)
  local n=0
  for _,v in ipairs(f.cells[y]) do if v==0 then n=n+1 end end
  return n
end
local function partOf(p,y,j)
  if not p then return false end
  for _,v in ipairs(p.cells) do
    if p.y+v[1]-1==y and p.x+v[2]-1==j then return true end
  end
  return false
end
local function blast(c,owner,bi,r,x,landing)
  local f,dest=c.fields[owner],c.fields[3-owner]
  if not f then return end
  local cx=M.mapColumn(x,c.fields[bi].cols,f.cols)
  -- 只炸己方表面，不凿洞、不打断消行、不吞掉旁边尚待结算的产物。
  for _,offset in ipairs({0,-1,1}) do
    local j=cx+offset
    local y=first(c,owner,j)
    if y and (bi~=owner or math.abs(r-y)<=1 or partOf(landing,y,j)) and holes(f,y)>0 then
      local m=at(c.boards[owner],y,j)
      if not m or m.weak then
        local color=f.cells[y][j]
        f.cells[y][j]=0
        if m then remove(c.boards[owner],y,j) end
        local col=M.mapColumn(j,f.cols,(dest or f).cols)
        launch(c,'shard',owner,y,j,3-owner,col,0,nil,nil,color)
        return
      end
    end
  end
end
local function stick(c,e)
  local bi,x=e.board,e.col
  local f,b=c.fields[bi],c.boards[bi]
  if not f then return end
  if b.shield>0 then
    b.shield=max(0,b.shield-16)
    if b.shield==0 then b.shieldEl=0 end
    changed(b)
    M.fx(c,'hit',bi,.62,{amount=0,el=0})
    return
  end
  local y=aimRow(c,bi,x,'shard',f.rows)
  if y<=4 or holes(f,y)<=1 then return end
  for _,p in pairs(f.pieces or {}) do
    for _,v in ipairs(p.cells) do
      if p.x+v[2]-1==x and p.y+v[1]-1==y then return end
    end
  end
  f.cells[y][x]=e.color
end
local function energize(c,owner,n)
  local b=c.boards[owner]
  b.energy=min(40,b.energy+n)
end
function M.drainEnergy(c,bi)
  local b=c.boards[bi]
  local n=b.energy
  b.energy=0
  return n
end

-- 实体导电，不穿越空格。最多三条分支，保留沿途水/雷供下一手使用。
local function arc(c,owner,bi,r,x)
  local b,n=c.boards[bi],0
  for _,d in ipairs(dirs) do
    for step=1,4 do
      local y,j=r+d[1]*step,x+d[2]*step
      if not occupied(c,bi,y,j) then break end
      local m=at(b,y,j)
      if m and (m.el==E or m.el==W) then
        m.left=max(m.left,N.spread)
        changed(b)
        M.fx(c,'arc',bi,.46,{fromBoard=bi,fromRow=r,fromCol=x,row=y,col=j,el=E})
        n=n+1
        break
      end
    end
    if n>=3 then break end
  end
  energize(c,owner,6+2*n)
  return n
end
local function burnEdge(c,bi,m,step)
  local b,y=c.boards[bi],m.row
  for _,sign in ipairs({-1,1}) do
    local x=m.col+sign*step
    local prev=step==1 and m or at(b,y,x-sign)
    local a=at(b,y,x)
    if prev and prev.el==F and occupied(c,bi,y,x) and (not a or a.weak) then
      M.put(c,bi,y,x,F,N.spread)
      M.fx(c,'ember',bi,.46,{fromBoard=bi,fromRow=y,fromCol=x-sign,row=y,col=x,el=F})
    end
  end
end

local function adj(b,r,x,el)
  for _,d in ipairs(dirs) do
    local m=at(b,r+d[1],x+d[2])
    if M.match(el,m) then return m end
  end
end
M.adjacent=adj
local resolve
local function swirl(c,owner,bi,r,x,el)
  local b,targets=c.boards[bi],{}
  -- 一次取样，先移出会反应的目标。同一阵风不能递归扩散。
  for y=r-1,r+1 do for j=x-1,x+1 do
    if (r~=y or x~=j) and occupied(c,bi,y,j) then
      local m=at(b,y,j)
      local p=M.match(el,m)
      if p and p.kind~='swirl' then
        if not m.quick then remove(b,y,j) end
        targets[#targets+1]={m,p}
      elseif not m or m.weak then
        M.put(c,bi,y,j,el,N.spread,false,true)
      end
    end
  end end
  for _,t in ipairs(targets) do resolve(c,owner,bi,el,t[1],t[2],4,true) end
end
local function physical(enemy,base)
  return enemy.superconduct>0 and base*3//2 or base
end
resolve=function(c,owner,bi,el,m,p,base,secondary,landing)
  local b,r,x,kind=c.boards[bi],m.row,m.col,p.kind
  local foe=3-owner
  local enemy=c.boards[foe]
  if not m.quick and not secondary then remove(b,r,x) end
  local amount,attr,breaker=base,el,0
  if kind=='melt' or kind=='vapor' then
    if el==p.a then amount=base*2
    else
      amount=base*3//2
      M.put(c,bi,r,x,m.el,m.left/2,false,m.weak)
    end
  elseif kind=='swirl' then
    attr,amount=p.b,base+6
  elseif kind=='conduct' then
    attr,amount=I,base+6
    enemy.superconduct=N.shred
    changed(enemy)
  elseif kind=='crystal' then
    local own=c.boards[owner]
    own.shield,own.shieldEl=N.shield,p.b
    changed(own)
  elseif kind=='quicken' then
    M.put(c,bi,r,x,D,N.quick,true)
  elseif kind=='aggravate' then
    amount=base+16
    energize(c,owner,5)
  elseif kind=='spread' then
    amount=base+16
    heal(c,owner,18)
  elseif kind=='overload' then
    local n=0
    for i=#b.marks,1,-1 do
      local a=b.marks[i]
      if not a.quick and not a.weak and not a.state and math.abs(a.row-r)<=1 and math.abs(a.col-x)<=1 then
        table.remove(b.marks,i); n=n+1; changed(b)
      end
    end
    attr,amount,breaker=F,base+10+min(n,2)*6,24
    blast(c,owner,bi,r,x,landing)
  elseif kind=='freeze' then
    -- 获益归触发者。即使飞弹落在对方盘，也始终冻结对手，连击不续控。
    if enemy.chill<=0 and enemy.ward<=0 then
      enemy.chill=N.chill
      changed(enemy)
    end
    M.put(c,bi,r,x,I,N.frozen,false,false,'frozen')
  elseif kind=='shatter' then
    attr,amount=0,physical(enemy,base+22)
  elseif kind=='charged' then
    attr,amount=E,base+arc(c,owner,bi,r,x)*3
  elseif kind=='burn' then
    M.put(c,bi,r,x,F,N.burn,false,false,'burn')
  elseif kind=='bloom' then
    M.put(c,bi,r,x,D,N.core,false,false,'core')
  elseif kind=='hyper' or kind=='burgeon' then
    bloomShots(c,owner,bi,r,x,kind=='hyper')
  end
  -- 先前分支可能打掉这一格，绝不让附着悬空。
  if not occupied(c,bi,r,x) then remove(b,r,x) end
  M.fx(c,'reaction',bi,.86,{row=r,col=x,el=attr,icon=p.icon,label=p.label,variant=p.variant,
    owner=owner,amount=amount,secondary=secondary})
  if secondary then amount=amount-base end
  if c.practice and kind=='shatter' then c.bonus=(c.bonus or 0)+amount end
  damage(c,foe,amount,attr,breaker)
  if kind=='swirl' and not secondary then swirl(c,owner,bi,r,x,p.b) end
end

-- 产物向光生长到刚落下的块顶面，优先同列。旧位置能直接接到、即将消行时不搬。
local function surface(c,bi,target,p)
  local b,f=c.boards[bi],c.fields[bi]
  local r,x=target.row,target.col
  local mark=at(b,r,x)
  if not mark or not (mark.quick or mark.state=='core' or mark.state=='frozen') then return end
  if first(c,bi,x)==r or holes(f,r)==0 then return end
  local best,ny,nx
  for i=1,min(4,#p.cells) do
    local v=p.cells[i]
    local y,j=p.y+v[1]-1,p.x+v[2]-1
    local dist=math.abs(j-x)*8+math.abs(y-r)
    if i~=p.corrupt and (not best or dist<best) and first(c,bi,j)==y
        and holes(f,y)>0 and not at(b,y,j) then
      best,ny,nx=dist,y,j
    end
  end
  if ny then mark.row,mark.col=ny,nx;changed(b) end
end

-- 接触只算落定瞬间。先判已经存在的冰晶，不能在同一落点刚结冰就碎掉。
function M.land(c,bi,r,x,el,p,hard)
  if not el or not occupied(c,bi,r,x) then return end
  local b=c.boards[bi]
  if p and hard then
    for _,v in ipairs(p.cells) do
      local m=at(b,p.y+v[1],p.x+v[2]-1)
      if m and m.state=='frozen' then
        resolve(c,bi,bi,el,m,shatter,N.attack)
        break
      end
    end
  end
  local target=adj(b,r,x,el)
  if target then
    local reaction=M.match(el,target)
    resolve(c,bi,bi,el,target,reaction,N.attack,false,p)
    if p and (reaction.kind=='bloom' or reaction.kind=='quicken' or reaction.kind=='freeze') then
      surface(c,bi,target,p)
    end
  else M.put(c,bi,r,x,el) end
end

function M.impact(c,bi,x,el,left,power)
  local r=first(c,bi,x)
  local base=power or N.attack
  if r then
    local b=c.boards[bi]
    local m=at(b,r,x)
    local p=M.match(el,m)
    if p then return resolve(c,3-bi,bi,el,m,p,base) end
    if not m or m.weak then M.put(c,bi,r,x,el,left)
    elseif m.el==el and not m.quick and not m.state then m.left=max(m.left,left or N.life); changed(b) end
  end
  damage(c,bi,base,el)
end

-- 消行已移动实体。按自下而上、从左到右发弹，压缩附着，新接缝只判一轮。
function M.clear(c,bi,rows)
  if #rows==0 then return end
  local enemy=c.boards[3-bi]
  local n=#rows
  local amount=N.physical[n] or N.physical[4]+32*(n-4)
  amount=physical(enemy,amount)
  damage(c,3-bi,amount,0)
  local b=c.boards[bi]
  local gone,joins={},{}
  for i=n,1,-1 do
    local row=rows[i]
    gone[row]=true
    for x=1,c.fields[bi].cols do
      local m=remove(b,row,x)
      if m and m.state=='core' then sprout(c,bi,m)
      elseif m and not m.quick and not m.weak then fire(c,bi,m) end
    end
  end
  for _,m in ipairs(b.marks) do
    local r=m.row
    for _,y in ipairs(rows) do if y>r then m.row=m.row+1 end end
    if gone[r+1] and m.state~='core' and not m.quick then joins[#joins+1]=m end
  end
  changed(b)
  local used={}
  for _,m in ipairs(joins) do
    local t=at(b,m.row+1,m.col)
    local p=M.match(m.el,t)
    if p and at(b,m.row,m.col)==m and not used[t] and not used[m] then
      used[t],used[m]=true,true
      remove(b,m.row,m.col)
      resolve(c,bi,bi,m.el,t,p,N.attack)
    end
  end
end
function M.rescue(c,bi)
  local b,f=c.boards[bi],c.fields[bi]
  local cost=min(M.grouped(c,N.top),b.hp)
  b.hp=b.hp-cost
  changed(b)
  M.fx(c,'rescue',bi,1.1,{amount=cost,rows=N.rows})
  if b.hp==0 then return false end
  for r=1,min(f.rows,N.rows) do for x=1,f.cols do f.cells[r][x]=0 end end
  for i=#b.marks,1,-1 do
    if b.marks[i].row<=N.rows then table.remove(b.marks,i) end
  end
  return true
end
function M.loser(c)
  if not c.practice and c.boards[1].hp<=0 and c.boards[2].hp<=0 then return 0 end
  for i,b in ipairs(c.boards) do if b.hp<=0 and not (i==2 and c.practice) then return i end end
end
local function arrive(c,e)
  if e.kind=='shard' then stick(c,e)
  else M.impact(c,e.board,e.col,e.el,e.left,e.power) end
end
function M.flush(c)
  -- 结算前也处理已经发射的原核追击。草弹不会再制造草弹。
  for _,e in ipairs(c.shots) do arrive(c,e) end
  c.shots={}
end
local function advance(c,bi,b,dt)
  b.superconduct=max(0,b.superconduct-dt)
  b.paused=min(dt,b.chill)
  if b.chill>0 then
    b.chill=b.chill-b.paused
    if b.chill<=1e-7 then b.chill,b.ward=0,N.immunity end
  end
  b.ward=max(0,b.ward-(dt-b.paused))
  if b.ward<1e-7 then b.ward=0 end
  for i=#b.marks,1,-1 do
    local m=b.marks[i]
    m.left=m.left-dt
    if not c.remote and m.state=='burn' then
      local before=N.burn-(m.left+dt)
      for step=1,2 do
        local t=step*N.flameStep
        if before+1e-7<t and N.burn-m.left+1e-7>=t then burnEdge(c,bi,m,step) end
      end
    end
    if m.left<=1e-7 then
      if not c.remote and m.state=='core' then sprout(c,bi,m) end
      table.remove(b.marks,i)
      changed(b)
    end
  end
end
function M.tick(c,dt)
  if dt<0 then return end
  c.clock=c.clock+dt
  for bi,b in ipairs(c.boards) do advance(c,bi,b,dt) end
  for i=#c.fx,1,-1 do
    local e=c.fx[i]
    e.age=e.age+dt
    if e.age+1e-7>=e.dur then table.remove(c.fx,i) end
  end
  local i=1
  while i<=#c.shots do
    local e=c.shots[i]
    local f=c.fields[e.board] or c.fields[3-e.board]
    e.row=aimRow(c,e.board,e.col,e.kind,f.rows)
    if c.clock+1e-7>=e.due then
      table.remove(c.shots,i)
      arrive(c,e)
    else i=i+1 end
  end
end
return M
