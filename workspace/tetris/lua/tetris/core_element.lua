-- 两个盘各自持有生命、护盾和稀疏附着。落定与同列命中共用 resolve。
-- 所有时间以运行中的棋局秒计，宿主暂停期间不调用 tick。元素序号与原生图一致。
local M = {}
local min, max, floor = math.min, math.max, math.floor
local E, F, I, D, G, W, A = 1, 2, 3, 4, 5, 6, 7 -- 雷火冰草岩水风
M.ELEMENT = { T=E, Z=F, I=I, S=D, O=G, J=W, L=A }
M.NUM = { hp=1000, top=350, rows=5, life=12, quick=6, shred=12, shield=65,
  physical={16,38,66,100}, attack=12, heal=8, flight=0.36, freeze=0.65 }
local N = M.NUM
local dirs = { {1,0}, {0,-1}, {0,1}, {-1,0} }
local pairsById = {}
M.REACTIONS = {}
local function pair(a,b,kind,label,id)
  local p = {kind=kind,label=label,icon=id,a=a,b=b}
  pairsById[a*8+b], pairsById[b*8+a] = p,p
  M.REACTIONS[#M.REACTIONS+1] = p
end
pair(W,F,'vapor','蒸发',103027)
pair(F,I,'melt','融化',103024)
for k,x in ipairs({E,F,I,W}) do
  pair(A,x,'swirl','扩散',103028+k)
  pair(G,x,'crystal','结晶',103015+k)
end
pair(I,E,'conduct','超导',103028)
pair(D,E,'quicken','激化',103025)
pair(E,F,'overload','超载',103021)
local extra = {kind='extra',label='超激化',icon=103025}
local spread = {kind='extra',label='蔓激化',icon=103025}
function M.reaction(el,old,quick)
  if quick then return el==D and spread or el==E and extra or nil end
  return pairsById[el*8+old]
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
  return {hp=n,max=n,shield=0,shieldEl=0,superconduct=0,marks={},rev=0}
end
function M.new(fields,opts)
  opts=opts or {}
  local hp=opts.hp or N.hp
  return { fields=fields, boards={health(hp),health(hp)}, pursuit={},seeds={},fx={},shots={},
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
function M.put(c,bi,r,x,el,left,quick,weak)
  local b=c.boards[bi]
  local m=at(b,r,x)
  if not m then m={row=r,col=x}; b.marks[#b.marks+1]=m end
  m.el,m.left,m.quick,m.weak=el,left or N.life,quick or false,weak or false
  changed(b)
  return m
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
  b.hp=max(0,b.hp-amount)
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
local function adj(b,r,x,el)
  for _,d in ipairs(dirs) do
    local m=at(b,r+d[1],x+d[2])
    if m and not m.weak and M.reaction(el,m.el,m.quick) then return m end
  end
end
M.adjacent=adj
-- 扩散固定先取样再扣除。所有能反应的相邻附着先移出，避免某处超载吞掉同拍的其他目标。
local resolve
local function swirl(c,owner,bi,r,x,el)
  local b,targets=c.boards[bi],{}
  for y=r-1,r+1 do for j=x-1,x+1 do
    if (r~=y or x~=j) and occupied(c,bi,y,j) then
      local m=at(b,y,j)
      local p=m and not m.weak and M.reaction(el,m.el,m.quick)
      if p and p.kind~='swirl' then
        if not m.quick then remove(b,y,j) end
        targets[#targets+1]={m,p}
      elseif not m or m.weak then
        M.put(c,bi,y,j,el,3,false,true)
      end
    end
  end end
  for _,t in ipairs(targets) do resolve(c,owner,bi,el,t[1],t[2],4,true) end
end
resolve=function(c,owner,bi,el,m,p,base,secondary)
  local b,r,x,kind=c.boards[bi],m.row,m.col,p.kind
  local foe=3-owner
  if not m.quick and not secondary then remove(b,r,x) end
  local amount,attr,breaker=base,el,0
  if kind=='melt' or kind=='vapor' then
    if el==p.a then amount=base*2
    else
      amount=base*3//2
      M.put(c,bi,r,x,m.el,m.left/2)
    end
  elseif kind=='swirl' then
    attr,amount=p.b,base+6
  elseif kind=='conduct' then
    local enemy=c.boards[foe]
    attr,amount=I,base+6
    enemy.superconduct=N.shred
    changed(enemy)
  elseif kind=='crystal' then
    local own=c.boards[owner]
    own.shield,own.shieldEl=N.shield,p.b
    changed(own)
  elseif kind=='quicken' then
    M.put(c,bi,r,x,D,N.quick,true)
  elseif kind=='extra' then
    amount=base+16
  elseif kind=='overload' then
    local n=0
    for i=#b.marks,1,-1 do
      local a=b.marks[i]
      if not a.quick and not a.weak and math.abs(a.row-r)<=1 and math.abs(a.col-x)<=1 then
        table.remove(b.marks,i); n=n+1; changed(b)
      end
    end
    attr,amount,breaker=F,base+10+min(n,2)*6,24
  end
  M.fx(c,'reaction',bi,0.82,{row=r,col=x,el=attr,icon=p.icon,label=p.label,
    owner=owner,amount=amount,secondary=secondary})
  -- 扩散的小股不重复打出基础伤害。仅附加激化、增幅、超导、超载的那部分。
  if secondary then amount=amount-base end
  damage(c,foe,amount,attr,breaker)
  if kind=='swirl' and not secondary then swirl(c,owner,bi,r,x,p.b) end
end
-- 新块全部写进棋盘之后、移除整行之前调用。附着随第一格一起转，不因边缘滑过触发。
function M.land(c,bi,r,x,el)
  if not el or not occupied(c,bi,r,x) then return end
  local b=c.boards[bi]
  local target=adj(b,r,x,el)
  if target then
    resolve(c,bi,bi,el,target,M.reaction(el,target.el,target.quick),N.attack)
  else M.put(c,bi,r,x,el) end
end
local function first(c,bi,x)
  local f=c.fields[bi]
  if not f then return nil end
  for r=1,f.rows do if occupied(c,bi,r,x) then return r end end
end
-- 命中时重查表面，消行或技能改变堆叠也不会让新附着悬空。
function M.impact(c,bi,x,el,left)
  local r=first(c,bi,x)
  if r then
    local b=c.boards[bi]
    local m=at(b,r,x)
    if not m or m.weak then M.put(c,bi,r,x,el,left)
    else
      local p=M.reaction(el,m.el,m.quick)
      if p then return resolve(c,3-bi,bi,el,m,p,N.attack) end
      if m.el==el and not m.quick then m.left=max(m.left,left); changed(b) end
    end
  end
  damage(c,bi,N.attack,el)
end
function M.mapColumn(x,src,dst)
  return min(dst,1+((2*x-1)*dst)//(2*src))
end
local function fire(c,bi,m)
  local to=3-bi
  local src,dst=c.fields[bi],c.fields[to]
  local col=M.mapColumn(m.col,src.cols,dst and dst.cols or src.cols)
  local e=M.fx(c,'shot',to,N.flight,{fromBoard=bi,fromRow=m.row,fromCol=m.col,
    row=first(c,to,col) or (dst and dst.rows or src.rows),col=col,el=m.el,left=m.left,due=c.clock+N.flight})
  c.shots[#c.shots+1]=e
  if m.el==W then heal(c,bi,N.heal) end
end
-- 消行已移动实体。按自下而上、从左到右发弹，压缩附着，新接缝只判一轮。
function M.clear(c,bi,rows)
  if #rows==0 then return end
  local enemy=c.boards[3-bi]
  local n=#rows
  local amount=N.physical[n] or N.physical[4]+32*(n-4)
  if enemy.superconduct>0 then amount=amount*3//2 end
  damage(c,3-bi,amount,0)
  local b=c.boards[bi]
  local gone,joins={},{}
  for i=n,1,-1 do
    local row=rows[i]
    gone[row]=true
    for x=1,c.fields[bi].cols do
      local m=remove(b,row,x)
      if m and not m.quick and not m.weak then fire(c,bi,m) end
    end
  end
  for _,m in ipairs(b.marks) do
    local r=m.row
    for _,y in ipairs(rows) do if y>r then m.row=m.row+1 end end
    if gone[r+1] and not m.weak and not m.quick then joins[#joins+1]=m end
  end
  changed(b)
  local used={}
  for _,m in ipairs(joins) do
    local t=at(b,m.row+1,m.col)
    local p=t and not t.weak and M.reaction(m.el,t.el,t.quick)
    if p and at(b,m.row,m.col)==m and not used[t] and not used[m] then
      used[t],used[m]=true,true
      remove(b,m.row,m.col)
      resolve(c,bi,bi,m.el,t,p,N.attack)
    end
  end
end
function M.rescue(c,bi)
  local b,f=c.boards[bi],c.fields[bi]
  local cost=min(N.top,b.hp)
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
function M.flush(c)
  for _,e in ipairs(c.shots) do M.impact(c,e.board,e.col,e.el,e.left) end
  c.shots={}
end
function M.tick(c,dt)
  if dt<=0 then return end
  c.clock=c.clock+dt
  for _,b in ipairs(c.boards) do
    b.superconduct=max(0,b.superconduct-dt)
    for i=#b.marks,1,-1 do
      local m=b.marks[i]
      m.left=m.left-dt
      if m.left<=1e-7 then table.remove(b.marks,i); changed(b) end
    end
  end
  for i=#c.fx,1,-1 do
    local e=c.fx[i]
    e.age=e.age+dt
    if e.age+1e-7>=e.dur then table.remove(c.fx,i) end
  end
  local i=1
  while i<=#c.shots do
    local e=c.shots[i]
    e.row=first(c,e.board,e.col) or e.row
    if c.clock+1e-7>=e.due then
      M.impact(c,e.board,e.col,e.el,e.left)
      table.remove(c.shots,i)
    else i=i+1 end
  end
end
return M
