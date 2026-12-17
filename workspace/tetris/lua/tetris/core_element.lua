-- 实体保留底色，附着、反应产物和生命独立。时间均为对局秒，开大时由宿主暂停。
local M = {}
local min, max, floor = math.min, math.max, math.floor
local E, F, I, D, G, W, A = 1, 2, 3, 4, 5, 6, 7 -- 雷火冰草岩水风
M.ELEMENT = { T=E, Z=F, I=I, S=D, O=G, J=W, L=A }
M.NUM = { hp=1000, raceHp={2000,3200,3600,4000}, top=350, rows=5, life=36, spread=22, quick=20, shred=18, shield=65,
  physical={16,38,66,100}, attack=12, heal=8, flight=.36, freeze=.65,
  chill=5, repeatChill=3, immunity=5, step=.25, pulse=6, drain=.5,
  volt=10, voltArc=4, pulseDamage=14, pulseEnergy=2, reactionTime=1.18, frozen=20, core=18, burn=20, flameStep=4, debris=.52, sprout=.4 }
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
  if quick then return el==D and spread or el==E and extra or pairsById[el*8+D] end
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
-- 目标编号是线上约定。控制以 0.1 对局秒计分，取已实际暂停的时间。
M.GOALS={'生命','消行','控制','伤害','治疗'}
function M.goal(i)
  return M.GOALS[i] and i or 1
end
function M.stats(c,lines)
  local results={}
  for i,b in ipairs(c.boards) do
    results[i]={b.hp,lines and lines[i] or b.cleared or 0,floor((b.control or 0)*10+.5),
      b.damage or 0,b.healing or 0}
  end
  return results
end
function M.winner(c,lines)
  local t=M.stats(c,lines)
  local i=M.goal(c.goal)
  if t[1][i]~=t[2][i] then return t[1][i]>t[2][i] and 1 or 2 end
end
function M.format(i,value)
  if i==3 then return string.format('%d.%d秒',value//10,value%10) end
  return tostring(value)..(i==2 and '行' or '')
end
local function health(n)
  return {hp=n,max=n,shield=0,shieldEl=0,superconduct=0,marks={},rev=0,chill=0,ward=0,energy=0,damage=0,healing=0,control=0,cleared=0}
end
local function maxGroups(fields)
  local a,b=fields[1],fields[2]
  return max(1,a and a.groupIds and #a.groupIds or 0,b and b.groupIds and #b.groupIds or 0)
end
function M.new(fields,opts)
  opts=opts or {}
  local goal=M.goal(opts.goal)
  -- 只给另外四个限时目标加长血条。最大组数取两盘中较多一侧，双方生命始终相同。
  local contest=not opts.deathmatch and not opts.practice and goal~=1
  local hp=opts.hp or (contest and N.raceHp[min(#N.raceHp,maxGroups(fields))]) or N.hp
  return { fields=fields, boards={health(hp),health(hp)}, pursuit={},seeds={},sprouts={},fx={},shots={},
    serial=0,clock=0,stop=0,stopTotal=N.freeze,caster=0,deathmatch=opts.deathmatch or false,
    practice=opts.practice or false,goal=goal }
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
-- 一个坐标可以同时拥有多个元素和产物。元素号与产物槽位互相独立。
-- 行号随清行移动。消耗和删除用对象本身，避免挪动时误删同格的另一种元素。
local slots={core=9,frozen=10,burn=11}
function M.slot(m)
  return m.quick and 8 or slots[m.state] or m.el
end
local function at(b,r,x,slot)
  local mark,index
  for i,m in ipairs(b.marks) do
    if m.row==r and m.col==x then
      local key=M.slot(m)
      if key==slot then return m,i end
      if not slot and (not mark or key>M.slot(mark)) then mark,index=m,i end
    end
  end
  return mark,index
end
M.at=at
local function drop(b,m)
  for i,a in ipairs(b.marks) do
    if a==m then
      table.remove(b.marks,i)
      if M.slot(m)==E then
        local wet=at(b,m.row,m.col,W)
        if wet then wet.pulseAt,wet.pulseOwner=nil,nil end
      end
      changed(b)
      return m
    end
  end
end
function M.remove(b,r,x,slot)
  local m=at(b,r,x,slot)
  if m then return drop(b,m) end
end
local EPS=1e-7
-- 真实时间连续倒计时。只在消耗时读当前量，刚贴住的两份弱元素仍然等量。
local function remaining(left,life)
  return math.ceil(left/(life*N.step)-EPS)*N.step
end
function M.units(m)
  if not m or m.left<=EPS then return 0 end
  if m.state or m.quick then return m.amount or 1 end
  return min(m.amount or math.huge,remaining(m.left,M.life(m)))
end
function M.put(c,bi,r,x,el,left,quick,weak,state,amount,source)
  local b=c.boards[bi]
  local slot=quick and 8 or slots[state] or el
  local m=at(b,r,x,slot)
  if not m then m={row=r,col=x}; b.marks[#b.marks+1]=m end
  m.el,m.state,m.quick,m.weak=el,state,quick or false,weak or false
  m.left=left or M.life(m)*(amount or 1)
  m.amount=amount
  m.source=source
  changed(b)
  return m
end
local function applyAura(c,bi,r,x,el,units,left,weak,source)
  if units<=EPS then return end
  local b=c.boards[bi]
  local m=at(b,r,x,el)
  local t=left or units*(weak and N.spread or N.life)
  if m then
    -- 同种不叠加。较短的扩散不覆盖原先能发射的附着。
    if m.left>=t and (not m.weak or weak) then return m end
    if m.weak and not weak and m.left>t then units,t=M.units(m),m.left end
    if not m.weak then weak=false end
  end
  return M.put(c,bi,r,x,el,t,false,weak,nil,units,source)
end
local function spend(b,m,n)
  local before=M.units(m)
  if before<=n+EPS then drop(b,m);return 0 end
  m.amount=before-n
  m.left=m.left*m.amount/before
  changed(b)
  return m.amount
end
-- 多组共盘时吸收集中攻击与顶出失误。同盘每多一组，有效生命增加三分之一。
function M.grouped(c,amount)
  local n=maxGroups(c.fields)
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
  local original,shield=b.hp,b.shield
  if b.shield>0 then
    local k=b.shieldEl==el and 2 or 1
    local absorbed=min(b.shield*k,amount)
    b.shield=max(0,b.shield-math.ceil(absorbed/k)-(breaker or 0))
    if b.shield==0 then b.shieldEl=0 end
    amount=amount-absorbed
  end
  b.hp=max(0,b.hp-M.grouped(c,amount))
  changed(b)
  local taken=original-b.hp
  local src=c.boards[3-bi]
  src.damage=src.damage+taken
  M.fx(c,'hit',bi,.92,{amount=taken,blocked=shield-b.shield,el=el})
  return taken
end
local function heal(c,bi,amount)
  local b=c.boards[bi]
  amount=min(b.max-b.hp,amount)
  if b.hp>0 and amount>0 then
    b.hp=b.hp+amount
    b.healing=b.healing+amount
    changed(b)
    M.fx(c,'heal',bi,.92,{amount=amount,el=W})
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
-- 同列两块飞石要能看出上下落点。仅预估在途位置，落地仍按当时盾值和棋面复查。
local function flightRow(c,to,col,kind,rows,index)
  local y=aimRow(c,to,col,kind,rows)
  if kind=='shard' and c.boards[to].shield<=0 then
    for i=1,index-1 do
      local s=c.shots[i]
      if s.board==to and s.col==col and s.kind==kind then y=max(1,y-1) end
    end
  end
  return y
end
local function launch(c,kind,from,r,x,to,col,el,left,power,color,lane)
  local dst=c.fields[to]
  local dur=kind=='shard' and N.debris or N.flight
  local e=M.fx(c,kind,to,dur,{fromBoard=from,fromRow=r,fromCol=x,
    row=flightRow(c,to,col,kind,(dst or c.fields[from]).rows,#c.shots+1),
    col=col,el=el,left=left,due=c.clock+dur,power=power,color=color,lane=lane})
  c.shots[#c.shots+1]=e
  return e
end
local function fire(c,bi,m)
  local to=3-bi
  local src,dst=c.fields[bi],c.fields[to]
  local col=M.mapColumn(m.col,src.cols,dst and dst.cols or src.cols)
  local e=launch(c,'shot',bi,m.row,m.col,to,col,m.el,m.left)
  e.units,e.source=M.units(m),m.source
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
  if not f then return 0 end
  local cx=M.mapColumn(x,c.fields[bi].cols,f.cols)
  local b=c.boards[owner]
  -- 只动表面普通格或浅印。满行、待结算的其他附着和反应产物有优先权。
  local function eligible(y,j)
    if not y or not occupied(c,owner,y,j) or holes(f,y)==0 then return false end
    for _,a in ipairs(b.marks) do
      if a.row==y and a.col==j and not a.weak then return false end
    end
    return true
  end
  local function lift(y,j,side)
    local color=f.cells[y][j]
    f.cells[y][j]=0
    while M.remove(b,y,j) do end
    local col=M.mapColumn(j,f.cols,(dest or f).cols)
    launch(c,'shard',owner,y,j,3-owner,col,0,nil,nil,color,side)
  end
  -- 离爆心最近的表层格受力最大。尝试同向、反向、垂直的第二格，优先飞成一对。
  local single
  for _,offset in ipairs({0,-1,1}) do
    local j=cx+offset
    local y=first(c,owner,j)
    if eligible(y,j) and (bi~=owner or math.abs(r-y)<=1 or partOf(landing,y,j)) then
      single=single or {y,j}
      local dir=offset<0 and -1 or 1
      for _,dx in ipairs({dir,-dir,0}) do
        local z=j+dx
        local t=dx==0 and y+1 or first(c,owner,z)
        if t and math.abs(t-y)<=1 and eligible(t,z) then
          lift(y,j,-dir)
          lift(t,z,dir)
          return 2
        end
      end
    end
  end
  if single then lift(single[1],single[2]);return 1 end
  return 0
end
local function stick(c,e)
  local bi,x=e.board,e.col
  local f,b=c.fields[bi],c.boards[bi]
  if not f then return end
  if b.shield>0 then
    local blocked=min(16,b.shield)
    b.shield=b.shield-blocked
    if b.shield==0 then b.shieldEl=0 end
    changed(b)
    M.fx(c,'hit',bi,.92,{amount=0,el=0,blocked=blocked})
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
      local m=at(b,y,j,E) or at(b,y,j,W)
      if m then
        if not m.pulseAt and not at(b,y,j,m.el==E and W or E) then
          m.left=max(m.left,N.spread)
          changed(b)
        end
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

-- 先按来招查反应，再按消耗量结算。几何只用于筛选和同级破平。
-- 一次接触共享预算，扩散对不同实格才产生独立施加。
local order={
  [F]={E,W,I,D,A,G}, [W]={I,D,F,E,A,G}, [I]={E,F,W,A,G},
  [D]={E,W,F}, [E]={D,F,I,W,A,G}, [A]={E,W,F,I}, [G]={E,W,F,I},
}
local function rank(el,m,p)
  if p.kind=='shatter' or p.kind=='hyper' or p.kind=='burgeon' then return -2 end
  if p.kind=='aggravate' or p.kind=='spread' then return -1 end
  for i,v in ipairs(order[el] or {}) do if v==m.el then return i end end
  return 10
end
local function contacts(b,r,x,el,near,area)
  local found,seen={},{}
  local function add(m,index)
    if seen[m] then return end
    seen[m]=true
    local p=M.match(el,m)
    if p and M.units(m)>0 then
      found[#found+1]={m=m,p=p,rank=rank(el,m,p),index=index}
    end
  end
  for _,m in ipairs(b.marks) do
    local dr,dx=m.row-r,m.col-x
    if near and math.abs(dr)+math.abs(dx)==1 or not near and dr==0 and dx==0 then
      local index=dr==1 and 1 or dx==-1 and 2 or dx==1 and 3 or 4
      add(m,index)
      -- 只借一条冰草共边，不沿整片地形传递。产品中的冰晶、原核不当作这条边。
      if not area and el==W and (m.el==I or m.el==D) and not m.state then
        for _,t in ipairs(b.marks) do
          if not t.state and t.el==(m.el==I and D or I)
            and math.abs(t.row-m.row)+math.abs(t.col-m.col)==1 then add(t,5) end
        end
      end
    end
  end
  table.sort(found,function(a,t)
    if a.rank~=t.rank then return a.rank<t.rank end
    if a.index~=t.index then return a.index<t.index end
    if a.m.row~=t.m.row then return a.m.row<t.m.row end
    if a.m.col~=t.m.col then return a.m.col<t.m.col end
    return M.slot(a.m)<M.slot(t.m)
  end)
  return found
end
function M.adjacent(b,r,x,el)
  local firstTarget=contacts(b,r,x,el,true)[1]
  return firstTarget and firstTarget.m
end
local function physical(enemy,base)
  return enemy.superconduct>0 and base*3//2 or base
end
-- 接触时消耗的旧附着 / 一份来招。倍率只决定伤害，感电逐次等量扣除。
local function ratio(p,el)
  if p.kind=='melt' or p.kind=='vapor' then return p.a==el and 2 or .5 end
  if p.kind=='swirl' or p.kind=='crystal' then return .5 end
  if p.kind=='bloom' then return el==W and .5 or 2 end
  return 1
end
local function lockPair(c,b,r,x,owner)
  local w,e=at(b,r,x,W),at(b,r,x,E)
  if w and e then
    w.pulseAt,w.pulseOwner=c.clock+N.pulse,owner
    changed(b)
  end
end
-- 将耗量与收益分离。每次施加只打一次基础攻击，次级反应仍有自己的加成。
local function resolve(c,owner,bi,el,m,p,base,secondary,landing,source)
  local b,r,x,kind=c.boards[bi],m.row,m.col,p.kind
  local foe=3-owner
  local own,enemy=c.boards[owner],c.boards[foe]
  local amount,attr,breaker=base,el,0
  local product,benefit
  if kind=='melt' or kind=='vapor' then
    amount=el==p.a and base*2 or base*3//2
    benefit=el==p.a and 2 or 1
  elseif kind=='swirl' then
    attr,amount=p.b,base+6
  elseif kind=='conduct' then
    attr,amount=I,base+6
    enemy.superconduct=N.shred
    changed(enemy)
  elseif kind=='crystal' then
    own.shield,own.shieldEl=N.shield,p.b
    changed(own)
  elseif kind=='quicken' then
    product=M.put(c,bi,r,x,D,N.quick,true,false,nil,nil,source)
  elseif kind=='aggravate' then
    amount=base+16
    benefit=5
    energize(c,owner,benefit)
  elseif kind=='spread' then
    amount=base+16
    heal(c,owner,18)
  elseif kind=='overload' then
    benefit=blast(c,owner,bi,r,x,landing)
    attr,amount,breaker=F,base+10+benefit*6,24
  elseif kind=='freeze' then
    if enemy.chill<=0 then
      enemy.chill=enemy.ward>0 and N.repeatChill or N.chill
      enemy.ward=0
      changed(enemy)
      benefit=enemy.chill
    else benefit=0 end
    product=M.put(c,bi,r,x,I,N.frozen,false,false,'frozen',nil,source)
  elseif kind=='shatter' then
    attr,amount=0,physical(enemy,base+22)
  elseif kind=='charged' then
    local n=arc(c,owner,bi,r,x)
    benefit=6+n*2
    attr,amount=E,base+N.volt+n*N.voltArc
  elseif kind=='burn' then
    product=M.put(c,bi,r,x,F,N.burn,false,false,'burn',nil,source)
  elseif kind=='bloom' then
    product=M.put(c,bi,r,x,D,N.core,false,false,'core',nil,source)
  elseif kind=='hyper' or kind=='burgeon' then
    bloomShots(c,owner,bi,r,x,kind=='hyper')
  end
  if secondary then amount=amount-base end
  if c.practice and kind=='shatter' then c.bonus=(c.bonus or 0)+amount end
  local ev=M.fx(c,'reaction',bi,N.reactionTime,{row=r,col=x,el=attr,icon=p.icon,label=p.label,variant=p.variant,
    owner=owner,secondary=secondary,benefit=benefit or 0,source=source})
  ev.amount=damage(c,foe,amount,attr,breaker) or 0
  return product
end

-- 刚落下的整块盖住反应点时，把可接续的产物引到本块顶面。水雷沿实格一起导出，
-- 不复制、不刷新、不拆散。原位置能接到、即将消行、不是当前落块时不搬。
local function surface(c,bi,target,p)
  local b,f=c.boards[bi],c.fields[bi]
  local r,x=target.row,target.col
  local mark=target
  local pair=mark.pulseAt and at(b,r,x,E)
  if not (pair or mark.quick or mark.state=='core' or mark.state=='frozen') then return end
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
  if ny then
    mark.row,mark.col=ny,nx
    if pair then
      pair.row,pair.col=ny,nx
      M.fx(c,'arc',bi,.46,{fromBoard=bi,fromRow=r,fromCol=x,row=ny,col=nx,el=E})
    end
    changed(b)
  end
end

-- 每次风只向周围的实格各施加一次。先记录目标，再按反应优先级结算，
-- 避免热区遍历顺序决定爆炸、冻结和后续增益的先后。二次风不会再次播种。
local function swirl(c,owner,bi,r,x,el,source)
  local b,targets=c.boards[bi],{}
  for y=r-1,r+1 do for j=x-1,x+1 do
    if (r~=y or x~=j) and occupied(c,bi,y,j) then
      local list=contacts(b,y,j,el,false,true)
      targets[#targets+1]={row=y,col=j,order=list[1] and list[1].rank or 20,list=list}
    end
  end end
  table.sort(targets,function(a,t)
    if a.order~=t.order then return a.order<t.order end
    if a.row~=t.row then return a.row<t.row end
    return a.col<t.col
  end)
  for _,target in ipairs(targets) do
    M.apply(c,bi,target.row,target.col,{owner=owner,el=el,units=1,left=N.spread,
      weak=true,spread=true,power=4,source=source,targets=target.list})
  end
end
-- 统一的施加入口。按次传入 el、units、owner、source 和可选的伤害/寿命。
-- near 用于落定共边，默认是直接命中这个实格。无触发不在接触边复制附着。
function M.apply(c,bi,r,x,src)
  if not occupied(c,bi,r,x) then return 0 end
  local el,b,owner=src.el,c.boards[bi],src.owner or bi
  local initial=src.units or 1
  if not order[el] or initial<=EPS then return 0 end
  local budget,base=initial,src.power or N.attack
  local targets=src.targets or contacts(b,r,x,el,src.near)
  local done,products,waves=0,{},{}
  local retain=src.keep or initial>1
  for _,target in ipairs(targets) do
    if budget<=EPS then break end
    local m,p=target.m,target.p
    local y,j=m.row,m.col
    if at(b,y,j,M.slot(m))==m and occupied(c,bi,y,j) and not (src.spread and p.kind=='swirl') then
      local added=p.kind=='aggravate' or p.kind=='spread'
      local charged=p.kind=='charged'
      if not added then
        local k=ratio(p,el)
        local old=M.units(m)
        local cost=min(old,budget*k,charged and N.drain or math.huge)
        if k<=1 and old<1 then retain=true end
        budget=max(0,budget-cost/k)
        local rest=spend(b,m,cost)
        if charged and rest>EPS and budget>EPS then
          -- 水雷同格保留双方剩余量。放电时再查是否仍有双方，不预扣下一跳。
          applyAura(c,bi,y,j,el,budget,nil,src.weak,src.source)
          lockPair(c,b,y,j,owner)
          if src.piece then products[#products+1]=at(b,y,j,W) end
          budget=0
        end
      end
      local product=resolve(c,owner,bi,el,m,p,base,src.spread or done>0,src.piece,src.source)
      if product then products[#products+1]=product end
      if p.kind=='swirl' then waves[#waves+1]={y,j,p.b} end
      done=done+1
    end
  end
  -- 强来招或对方衰减带来的余量先试下一目标，剩下的再附着。足量弱元素间
  -- 的正向增幅不额外制造一发弹。激化后的追加可以和印共存。
  if budget>EPS and occupied(c,bi,r,x) and (done==0 or retain or budget==initial) then
    local left=src.left and src.left*budget/initial
    applyAura(c,bi,r,x,el,budget,left,src.weak,src.source)
  end
  if done==0 and src.impact then damage(c,bi,base,el) end
  if src.piece then
    for _,product in ipairs(products) do
      if product.state~='burn' then surface(c,bi,product,src.piece) end
    end
  end
  for _,w in ipairs(waves) do swirl(c,owner,bi,w[1],w[2],w[3],src.source) end
  return done
end
-- 落定前已有的冰晶才会被砸碎。
function M.land(c,bi,r,x,el,p,hard,source)
  if not el or not occupied(c,bi,r,x) then return end
  local b=c.boards[bi]
  if p and hard then
    for _,v in ipairs(p.cells) do
      local m=at(b,p.y+v[1],p.x+v[2]-1,slots.frozen)
      if m then
        drop(b,m)
        resolve(c,bi,bi,el,m,shatter,N.attack,false,p,source)
        break
      end
    end
  end
  return M.apply(c,bi,r,x,{el=el,near=true,piece=p,units=p and p.units,source=source})
end

function M.impact(c,bi,x,el,left,power,units,source)
  local r=first(c,bi,x)
  if not r then return damage(c,bi,power or N.attack,el) end
  return M.apply(c,bi,r,x,{el=el,owner=3-bi,left=left,power=power,units=units,impact=true,source=source})
end

-- 压行前收集每格的全部附着。消掉的实格可以带走多种元素，但不会重复发同一份。
function M.clear(c,bi,rows)
  if #rows==0 then return end
  local enemy,b=c.boards[3-bi],c.boards[bi]
  local n=#rows
  b.cleared=b.cleared+n
  local amount=physical(enemy,N.physical[n] or N.physical[4]+32*(n-4))
  damage(c,3-bi,amount,0)
  local gone,joins={},{}
  for i=n,1,-1 do
    local row=rows[i]
    gone[row]=true
    for x=1,c.fields[bi].cols do
      local m=M.remove(b,row,x)
      while m do
        if m.state=='core' then sprout(c,bi,m)
        elseif not m.quick and not m.weak then fire(c,bi,m) end
        m=M.remove(b,row,x)
      end
    end
  end
  for _,m in ipairs(b.marks) do
    local r=m.row
    for _,y in ipairs(rows) do if y>r then m.row=m.row+1 end end
    if gone[r+1] and m.state~='core' and not m.quick then joins[#joins+1]=m end
  end
  changed(b)
  for _,m in ipairs(joins) do
    local y,j=m.row+1,m.col
    if at(b,m.row,j,M.slot(m))==m and #contacts(b,y,j,m.el,false)>0 then
      drop(b,m)
      M.apply(c,bi,y,j,{el=m.el,units=M.units(m),left=m.left,weak=m.weak,source=m.source})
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
  else M.impact(c,e.board,e.col,e.el,e.left,e.power,e.units,e.source) end
end
function M.flush(c)
  -- 结算前也处理已经发射的原核追击。草弹不会再制造草弹。
  for _,e in ipairs(c.shots) do arrive(c,e) end
  c.shots={}
end
local function discharge(c,bi,b,w)
  local r,x=w.row,w.col
  w.pulseAt=nil
  local e=at(b,r,x,E)
  if not e or M.units(w)<=0 or M.units(e)<=0 or not occupied(c,bi,r,x) then return end
  local owner=w.pulseOwner or bi
  local cost=min(M.units(w),M.units(e),N.drain)
  local a,z=spend(b,w,cost),spend(b,e,cost)
  if a>EPS and z>EPS then lockPair(c,b,r,x,owner) end
  energize(c,owner,N.pulseEnergy)
  local p=M.reaction(W,E)
  local ev=M.fx(c,'reaction',bi,N.reactionTime,{row=r,col=x,el=E,icon=p.icon,label=p.label,variant=0,
    owner=owner,benefit=N.pulseEnergy,source=w.source})
  ev.amount=damage(c,3-owner,N.pulseDamage,E) or 0
end
local function advance(c,bi,b,dt)
  b.superconduct=max(0,b.superconduct-dt)
  b.paused=min(dt,b.chill)
  local attacker=c.boards[3-bi]
  attacker.control=attacker.control+b.paused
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
local function step(c,dt)
  c.clock=c.clock+dt
  for i=#c.fx,1,-1 do
    local e=c.fx[i]
    e.age=e.age+dt
    if e.age+1e-7>=e.dur then table.remove(c.fx,i) end
  end
  for bi,b in ipairs(c.boards) do
    advance(c,bi,b,dt)
    if not c.remote then
      local ready={}
      for _,w in ipairs(b.marks) do
        if w.pulseAt then
          if not at(b,w.row,w.col,E) then w.pulseAt=nil
          elseif w.pulseAt<=c.clock+EPS then ready[#ready+1]=w end
        end
      end
      for _,w in ipairs(ready) do discharge(c,bi,b,w) end
    end
  end
  local i=1
  while i<=#c.shots do
    local e=c.shots[i]
    local f=c.fields[e.board] or c.fields[3-e.board]
    e.row=flightRow(c,e.board,e.col,e.kind,f.rows,i)
    if c.clock+1e-7>=e.due then
      table.remove(c.shots,i)
      arrive(c,e)
    else i=i+1 end
  end
end
function M.tick(c,dt)
  if dt<0 then return end
  -- 即使一次推进跨过多次放电，也先处理已经到时的那一跳。
  local left=dt
  local paused={0,0}
  repeat
    local part=left
    if not c.remote then
      for _,b in ipairs(c.boards) do
        for _,m in ipairs(b.marks) do
          if m.pulseAt then part=min(part,max(0,m.pulseAt-c.clock)) end
        end
      end
    end
    step(c,part)
    for i,b in ipairs(c.boards) do paused[i]=paused[i]+b.paused end
    left=left-part
  until left<EPS
  for i,b in ipairs(c.boards) do b.paused=paused[i] end
end
return M
