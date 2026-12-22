-- 实体保留底色，附着、反应产物和生命独立。时间均为对局秒，开大时由宿主暂停。
local M = {}
local min, max, floor = math.min, math.max, math.floor
local E, F, I, D, G, W, A = 1, 2, 3, 4, 5, 6, 7 -- 雷火冰草岩水风
M.ELEMENT = { T=E, Z=F, I=I, S=D, O=G, J=W, L=A }
M.NUM = { hp=1000, raceHp={2000,3200,3600,4000}, top=350, rows=5, life=36, spread=22, quick=20, shred=18, shield=76, shieldGrace=2, shieldLoss=4,
  physical={10,24,43,70}, attack=14, heal=8, flight=.36, freeze=.65,
  -- 碎冰、超激化和蔓激化加在主击上。两种原核追击按每发独立结算。
  shatterBonus=42, aggravateBonus=50, spreadBonus=38, hyperPower=82, burgeonPower=26,
  chill=5, repeatChill=3, immunity=5, step=.25, reserve=3, pulse=6, drain=.5,
  burnBonus=6, overloadBonus=10, meltBonus=6, vaporBonus=4, volt=14, voltArc=4, pulseDamage=16, pulseEnergy=4,
  reactionTime=1.18, frozen=20, core=18, burn=20, flameStep=4, debris=.52, sprout=.4 }
local N = M.NUM
local dirs = { {1,0}, {0,-1}, {0,1}, {-1,0} }
local pairsById,byIcon = {},{}
M.REACTIONS,M.EXTRAS = {},{}
local function register(a,b,kind,label,id,variant)
  local p={kind=kind,label=label,icon=id,a=a,b=b,variant=variant or 0}
  p.id=#M.REACTIONS+#M.EXTRAS+1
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
  return {hp=n,max=n,shield=0,shieldEl=0,superconduct=0,marks={},body={},rev=0,chill=0,ward=0,energy=0,damage=0,healing=0,control=0,cleared=0}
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
    gifts={{},{}},terrain={},metrics={{},{}},
    serial=0,clock=0,stop=0,stopTotal=N.freeze,caster=0,deathmatch=opts.deathmatch or false,
    practice=opts.practice or false,goal=goal,shieldGrace=N.shieldGrace }
end
function M.snapshot(c,groups)
  local s=copy(c)
  if groups then
    s.runes={}
    for i,g in ipairs(groups) do
      s.runes[i]={cur=g.piece and g.piece.aura or 0,next=g.nextAura or 0,hold=g.heldPiece and g.heldPiece.aura or 0,hold2=g.heldPiece2 and g.heldPiece2.aura or 0}
    end
  end
  s.seeds,s.pursuit,s.fx,s.boards=list(c.seeds),list(c.pursuit),list(c.fx),{}
  for i,b in ipairs(c.boards) do
    s.boards[i]=copy(b)
    s.boards[i].marks=list(b.marks)
  end
  return s
end
-- 只累计可归因的账目。由宿主在取样点输出，镜像、预演和客户端视效不重复记账。
local function credit(c,bi,key,n)
  if c.remote or not c.metrics or not bi then return end
  local t=c.metrics[bi]
  t[key]=(t[key] or 0)+(n or 1)
end
function M.report(c,log,tag,final)
  if not log or not c or c.remote or c.reported then return end
  if not final and c.clock<(c.reportAt or 30) then return end
  c.reportAt,c.reported=c.clock+30,final
  for i,b in ipairs(c.boards) do
    local t=c.metrics[i]
    local prefix=string.format('element-stat at=%d match=%s side=%d goal=%d deep=%d end=%d',
      floor(c.clock),tostring(tag),i,c.goal,c.deathmatch and 1 or 0,final and 1 or 0)
    if final=='leave' then prefix=prefix..' left=1' end
    local chunk=1
    local function emit(line,last)
      log(line..' part='..chunk..' last='..(last and 1 or 0))
      chunk=chunk+1
    end
    local part=prefix..string.format(' hp=%d rows=%d damage=%d healed=%d freeze=%d',
      b.hp,b.cleared,b.damage,b.healing,floor(b.control*10+.5))
    local keys={}
    for k in pairs(t) do keys[#keys+1]=k end
    table.sort(keys)
    for _,k in ipairs(keys) do
      local item=' '..k..'='..t[k]
      if #part+#item>174 then emit(part,false);part=prefix end
      part=part..item
    end
    emit(part,true)
  end
end
function M.fx(c,kind,bi,dur,e)
  c.serial=c.serial+1
  e=e or {}
  e.id,e.kind,e.board,e.age,e.dur=c.serial,kind,bi,0,dur
  if c.muted then e.gift=true end
  if kind=='reaction' then
    if c.air then e.air=true end
    local p=M.byIcon(e.icon,e.variant)
    if p then
      local prefix=e.gift and 'g' or c.air and 'a' or 'r'
      -- 类型名跨版本稳定。感电追加放电另列，不能当成又对准了一次。
      credit(c,e.owner,prefix..'_'..(e.pulse and 'pulse' or p.kind))
      if p.variant>0 then e.dur=max(e.dur,1.68) end
    end
  elseif kind=='hit' or kind=='heal' then
    -- 一次连锁可能分成几包到达。仅让同一结算拍、同一棋盘的同种数值共用飘字。
    e.batch=e.id
    for j=#c.fx,1,-1 do
      local prev=c.fx[j]
      if prev.age>.0001 then break end
      if prev.kind==kind and prev.board==bi then e.batch=prev.batch or prev.id; break end
    end
  elseif kind=='shard' then credit(c,e.fromBoard,'debris') end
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
        if wet then wet.pulseAt,wet.pulseOwner,wet.pulseGift=nil,nil,nil end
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
-- 击中、消行时整枚原核只结算一次。地形破坏只移走被破坏的格子。
local function removeArea(b,id)
  for i=#b.marks,1,-1 do
    if b.marks[i].area==id then table.remove(b.marks,i) end
  end
  changed(b)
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
  m.area=nil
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
  if m.area then
    if m.state=='core' or before<=n+EPS then removeArea(b,m.area);return 0 end
    local left=m.left*(before-n)/before
    for _,a in ipairs(b.marks) do
      if a.area==m.area then a.amount,a.left=before-n,left end
    end
    changed(b)
    return before-n
  end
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
local function damage(c,bi,amount,el,breaker,origin)
  if c.muted then return 0 end
  origin=c.chase or origin
  if bi==2 and c.practice then
    if el~=0 then c.bonus=(c.bonus or 0)+amount end
    if origin and amount>0 then M.fx(c,'score',1,.92,{origin=origin,amount=amount,el=el}) end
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
  credit(c,3-bi,c.lineHit and 'lineHp' or 'activeHp',taken)
  if shield>b.shield then credit(c,bi,'guard',shield-b.shield) end
  M.fx(c,'hit',bi,.92,{amount=taken,blocked=shield-b.shield,el=el,origin=origin})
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
  if c.air and bi==c.air.board then return c.air.cells[r*32+x]~=nil end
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
  e.units,e.source,e.gift=M.units(m),m.source,true
  credit(c,bi,'sent')
end

-- 选中表面有雷/火的列，其次选堆得最高的列。同分靠近原列，避免随机分歧。
local function bloomShots(c,owner,bi,r,x,guided,origin)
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
    launch(c,'shot',bi,r,x,to,col or middle,D,N.spread,N.hyperPower).origin=origin
  else
    middle=max(2,min(cols-1,middle))
    for j=middle-1,middle+1 do launch(c,'shot',bi,r,x,to,j,D,N.spread,N.burgeonPower,nil,j-middle).origin=origin end
  end
end
local function sprout(c,bi,m)
  -- 仅权威盘生成。一枚原核只补一格，化为实体后不带附着。
  if not c.fields or not c.fields[bi] or #c.sprouts>=8 then return end
  c.sprouts[#c.sprouts+1]={board=bi,fromRow=m.row,fromCol=m.col,t=0,gift=c.muted or m.gift}
end
local function holes(f,y)
  local n=0
  for _,v in ipairs(f.cells[y]) do if v==0 then n=n+1 end end
  return n
end
-- 反应先预定受影响的原行，压行以后只处理还存在的邻格，绝不吞掉已经完成的行。
local function erase(c,bi,y,x)
  local f,b=c.fields[bi],c.boards[bi]
  local color=f.cells[y][x]
  f.cells[y][x]=0
  b.body[y*32+x]=nil
  while M.remove(b,y,x) do end
  changed(b)
  return color
end
local function breakZone(c,e,rows)
  local bi=e.bi
  local f=c.fields[bi]
  if not f then return 0 end
  local count=0
  for dr=-1,1 do for dx=-1,1 do
    if e.r+dr>=1 and e.r+dr<=f.rows and e.x+dx>=1 and e.x+dx<=f.cols then
      local orig=e.r+dr
      local y,j=orig,e.x+dx
      local lost=false
      for _,r in ipairs(rows) do
        if r==orig then lost=true elseif r>orig then y=y+1 end
      end
      if not lost and occupied(c,bi,y,j) then
        local color=erase(c,bi,y,j)
        count=count+1
        if not e.smash then
          -- 爆心上方和外侧碎块偏向敌盘，下方、中央部分回落。按棋格决定，回放无需随机同步。
          local out=dr<0 or dr==0 and dx~=0 or dr>0 and dx~=0 and (j+y)%2==0
          local to=out and 3-bi or bi
          local dest=c.fields[to] or f
          local push=dx==0 and (j%2==0 and 1 or -1) or dx
          local col=max(1,min(dest.cols,M.mapColumn(j,f.cols,dest.cols)+push*(out and 1 or 2)))
          local sh=launch(c,'shard',bi,y,j,to,col,0,nil,nil,color,push)
          sh.gift=e.gift
        end
      end
    end
  end end
  credit(c,e.owner,e.smash and 'broken' or 'lifted',count)
  return count
end
local function terrain(c,e,rows)
  if e.event then e.event.benefit=breakZone(c,e,rows) else breakZone(c,e,rows) end
end
local function settleTerrain(c,bi,rows)
  local i=1
  while i<=#c.terrain do
    local e=c.terrain[i]
    if e.bi==bi then
      table.remove(c.terrain,i)
      terrain(c,e,rows)
    else i=i+1 end
  end
end
local function stick(c,e)
  local bi,x=e.board,e.col
  local f,b=c.fields[bi],c.boards[bi]
  if not f then return end
  if b.shield>0 and e.fromBoard~=bi then
    if e.gift then return end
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
  energize(c,owner,8+2*n)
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
-- 只沿有附着的共边实格搜索。区域扩散已逐格施加，不重复跨越相邻目标。
-- 同种普通附着构成一个连通分量。先求连通性，再按来招优先级排序，
-- 因此颜色相同但只在落点相遇的两片可以各结算一次。
local function contacts(b,r,x,el,near,area,linked)
  local found,own={},{}
  if #b.marks==0 then return found,own end
  local map={}
  local function key(y,j) return y*32+j end
  for _,m in ipairs(b.marks) do
    if M.units(m)>EPS then
      local k=key(m.row,m.col)
      if not map[k] then map[k]={} end
      local t=map[k]
      t[#t+1]=m
    end
  end
  local seen,visit,orderAt={},{},{}
  local function queue(k,i)
    if map[k] and not orderAt[k] then
      orderAt[k]=i
      visit[#visit+1]=k
    end
  end
  local start=key(r,x)
  local function neighbours(k,i)
    queue(k+32,i or 1);queue(k-1,i or 2);queue(k+1,i or 3);queue(k-32,i or 4)
  end
  if near then neighbours(start) else queue(start,1) end
  local multi=not area and (near or linked)
  local i=1
  while i<=#visit do
    local k=visit[i]
    if multi then neighbours(k,4+i) end
    i=i+1
  end
  local function component(m)
    local group={m}
    seen[m]=true
    if not multi or M.slot(m)>7 then return group end
    local j=1
    while j<=#group do
      local a=group[j]
      for _,d in ipairs(dirs) do
        local same=map[key(a.row+d[1],a.col+d[2])]
        if same then
          for _,t in ipairs(same) do
            if not seen[t] and M.slot(t)==m.el then
              seen[t]=true
              group[#group+1]=t
            end
          end
        end
      end
      j=j+1
    end
    return group
  end
  for _,k in ipairs(visit) do
    for _,m in ipairs(map[k]) do
      if not seen[m] then
        local p=M.match(el,m)
        if p then
          found[#found+1]={m=m,p=p,rank=rank(el,m,p),index=orderAt[k],members=component(m)}
        elseif near and M.slot(m)==el and orderAt[k]<=4 then
          for _,t in ipairs(component(m)) do own[#own+1]=t end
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
  return found,own
end
local function pool(list)
  local u=0
  for _,m in ipairs(list) do u=u+M.units(m) end
  return u
end
-- 结余写回每个原位，不平分。不参与反应时不会刷新寿命。
-- 只限制重复复制产生的超大余量，不压低未来角色施加的单份强附着。
local function share(b,list,amount)
  local cap=N.reserve
  for _,m in ipairs(list) do cap=max(cap,M.units(m)) end
  amount=min(cap,amount)
  for _,m in ipairs(list) do
    if amount<=EPS then drop(b,m)
    else
      m.amount,m.left=amount,amount*M.life(m)
      changed(b)
    end
  end
  return amount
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
    w.pulseAt,w.pulseOwner,w.pulseGift=c.clock+N.pulse,owner,c.muted
    changed(b)
  end
end
-- 每个实格只存所属方块号。落定按新块挂印，礼物和飞弹按被击中的原块挂印。
-- 空中状态随原格序旋转和存取，落地时切到固定格编号。无归属的补格只挂自身。
local function imprint(c,bi,y,x,core,left,source,gift)
  local b=c.boards[bi]
  local loc=c.air and c.air.cells[y*32+x]
  local body=loc and -loc.p.birth or b.landing or b.body[y*32+x]
  local area=body and body*2+(core and 1 or 0) or nil
  local function put(r,j)
    local m=M.put(c,bi,r,j,D,left,not core,false,core and 'core' or nil,nil,source)
    m.area,m.gift=area,gift
    return m
  end
  if not area then return put(y,x) end
  if b.used then b.used[area]=true end
  if loc then
    local p=loc.p
    for i=1,4 do
      local v=p.cells[i]
      put(p.y+v[1]-1,p.x+v[2]-1)
    end
    return
  end
  -- 固定坐标顺序，保证同一时刻的成熟、压行与连锁可重放。
  local keys={}
  for k,id in pairs(b.body) do if id==body then keys[#keys+1]=k end end
  table.sort(keys)
  for _,k in ipairs(keys) do put(k//32,k%32) end
end
-- 将耗量与收益分离。每次施加只打一次基础攻击，次级反应仍有自己的加成。
local function resolve(c,owner,bi,el,m,p,base,secondary,landing,source)
  local b,r,x,kind=c.boards[bi],m.row,m.col,p.kind
  local foe=3-owner
  local own,enemy=c.boards[owner],c.boards[foe]
  local amount,attr,breaker=base,el,0
  local product,benefit
  local zone
  if kind=='melt' or kind=='vapor' then
    if c.muted and kind=='vapor' then heal(c,owner,12) end
    if c.muted and kind=='melt' then energize(c,owner,4) end
    local power=base+(kind=='melt' and N.meltBonus or N.vaporBonus)
    amount=el==p.a and power*2 or power*3//2
    benefit=el==p.a and 2 or 1
  elseif kind=='swirl' then
    attr,amount=p.b,base+6
  elseif kind=='conduct' then
    attr,amount=I,base+6
    enemy.superconduct=N.shred
    changed(enemy)
  elseif kind=='crystal' then
    own.shield,own.shieldEl,own.shieldAge,own.leak=N.shield,p.b,0,0
    own.faded,own.shieldRev=0,(own.shieldRev or 0)+1
    credit(c,owner,'crystals')
    changed(own)
  elseif kind=='quicken' then
    product=imprint(c,bi,r,x,false,N.quick,source)
    energize(c,owner,2)
  elseif kind=='aggravate' then
    amount=base+N.aggravateBonus
    benefit=10
    energize(c,owner,benefit)
  elseif kind=='spread' then
    amount=base+N.spreadBonus
    heal(c,owner,40)
    sprout(c,owner,{row=r,col=x})
  elseif kind=='overload' then
    zone={owner=owner,bi=bi,r=r,x=x,gift=c.muted}
    attr,amount,breaker=F,base+N.overloadBonus,16
  elseif kind=='freeze' then
    if enemy.chill<=0 then
      enemy.chill=enemy.ward>0 and N.repeatChill or N.chill
      enemy.ward=0
      changed(enemy)
      benefit=enemy.chill
    else benefit=0 end
    product=M.put(c,bi,r,x,I,N.frozen,false,false,'frozen',nil,source)
  elseif kind=='shatter' then
    zone={owner=owner,bi=bi,r=r,x=x,smash=true,gift=c.muted}
    attr,amount=0,physical(enemy,base+N.shatterBonus)
  elseif kind=='charged' then
    local n=arc(c,owner,bi,r,x)
    benefit=8+n*2
    attr,amount=E,base+N.volt+n*N.voltArc
  elseif kind=='burn' then
    amount=base+N.burnBonus
    product=M.put(c,bi,r,x,F,N.burn,false,false,'burn',nil,source)
  elseif kind=='bloom' then
    product=imprint(c,bi,r,x,true,N.core,source,c.muted)
  end
  if secondary then amount=amount-base end
  if c.practice and not c.muted and kind=='shatter' then c.bonus=(c.bonus or 0)+amount end
  local ev=M.fx(c,'reaction',bi,N.reactionTime,{row=r,col=x,el=attr,icon=p.icon,label=p.label,variant=p.variant,
    owner=owner,secondary=secondary,benefit=benefit or 0,source=source})
  if kind=='hyper' or kind=='burgeon' then bloomShots(c,owner,bi,r,x,kind=='hyper',ev.id) end
  ev.amount=damage(c,foe,amount,attr,breaker,ev.id) or 0
  if ev.amount>0 then credit(c,owner,'hp_'..p.kind,ev.amount) end
  if zone then
    zone.event=ev
    if c.air then
      -- 空中奖励立刻生效，爆点跟随对应格到真正压行之后。
      local loc=c.air.cells[r*32+x]
      if loc then
        loc.p.fuses=loc.p.fuses or {}
        loc.p.fuses[loc.i]=zone.smash and 'smash' or 'blast'
      end
    elseif c.placing then c.terrain[#c.terrain+1]=zone
    else terrain(c,zone,{}) end
  end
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
local function apply(c,bi,r,x,src)
  if not occupied(c,bi,r,x) then return 0 end
  local el,b,owner=src.el,c.boards[bi],src.owner or bi
  local initial=src.units or 1
  if not order[el] or initial<=EPS then return 0 end
  local targets,own=src.targets,{}
  if not targets then targets,own=contacts(b,r,x,el,src.near,src.spread,src.impact) end
  if src.processed then for _,m in ipairs(own) do src.processed[m]=true end end
  local total=initial+pool(own)
  local budget,base=total,src.power or N.attack
  local done,products,waves=0,{},{}
  local retain=src.keep or total>1
  local previous,offered
  for _,target in ipairs(targets) do
    local m,p=target.m,target.p
    -- 同一时刻打到两片独立的同种附着，各有一次接触机会。
    -- 扣除总量后才让下一种元素继续，任何情况下都不允许负余量。
    local fork=previous==p and M.slot(m)<=7
    if not fork then offered=budget end
    if offered<=EPS then break end
    local y,j=m.row,m.col
    if not (m.area and b.used[m.area]) and not (src.fresh and src.fresh[m]) and at(b,y,j,M.slot(m))==m and occupied(c,bi,y,j) and not (src.spread and p.kind=='swirl') then
      if m.area then b.used[m.area]=true end
      local added=p.kind=='aggravate' or p.kind=='spread'
      local charged=p.kind=='charged'
      if not added then
        local k=ratio(p,el)
        local group=target.members or {m}
        local old=pool(group)
        local cost=min(old,offered*k,charged and N.drain or math.huge)
        if k<=1 and old<1 then retain=true end
        budget=max(0,budget-cost/k)
        local rest
        if #group>1 then rest=share(b,group,old-cost)
        else rest=spend(b,m,cost) end
        local charge=charged and offered-cost/k or 0
        if charged and rest>EPS and charge>EPS then
          -- 水雷同格保留双方剩余量。放电时再查是否仍有双方，不预扣下一跳。
          applyAura(c,bi,y,j,el,charge,nil,src.weak,src.source)
          lockPair(c,b,y,j,owner)
          if src.piece then products[#products+1]=at(b,y,j,W) end
          budget=0
        end
      end
      local product=resolve(c,owner,bi,el,m,p,base,src.spread or (done>0 and not fork),src.piece,src.source)
      previous=M.slot(m)<=7 and p or nil
      if product then products[#products+1]=product end
      if p.kind=='swirl' then waves[#waves+1]={y,j,p.b} end
      done=done+1
    end
  end
  if #own>0 then
    if budget<total-EPS then budget=share(b,own,budget)
    else budget=initial end
  end
  -- 强来招或对方衰减带来的余量先试下一目标，剩下的再附着。足量弱元素间
  -- 的正向增幅不额外制造一发弹。激化后的追加可以和印共存。
  if budget>EPS and occupied(c,bi,r,x) and (done==0 or retain or budget==initial) then
    local left=src.left and src.left*budget/initial
    applyAura(c,bi,r,x,el,budget,left,src.weak,src.source)
  end
  if done==0 and src.impact and not src.gift then damage(c,bi,base,el) end
  if src.piece then
    for _,product in ipairs(products) do
      if product.state~='burn' then surface(c,bi,product,src.piece) end
    end
  end
  for _,w in ipairs(waves) do swirl(c,owner,bi,w[1],w[2],w[3],src.source) end
  return done
end
-- 无伤策略只在本次调用链上生效。延迟飞行和感电把策略保存在自己的事件上。
function M.apply(c,bi,r,x,src)
  local b=c.boards[bi]
  local used=b.used
  b.used=used or {}
  local was=c.muted
  c.muted=src.gift or was
  -- 爆心也要移走，先让同一施加内余下的元素完成反应（例如先超载再蒸发）。
  local defer=not c.placing and not c.air
  if defer then c.placing=true end
  local n=apply(c,bi,r,x,src)
  if defer then c.placing=nil;settleTerrain(c,bi,{}) end
  c.muted=was
  b.used=used
  return n
end
-- 每格四位，按形状原始格序保存。0 是已经用完，nil 才是旧式的首格单印。
-- 8..11 与堆内的产物槽相同，12 表示水雷共存。余量和多槽明细只由权威端持有。
function M.rune(word,i,name)
  if i>4 then return nil end
  if word==nil then return i==1 and M.ELEMENT[name] or nil end
  local id=(word>>(4*(i-1)))&15
  return id>0 and id or nil
end
function M.draw(g,name)
  local primary=M.ELEMENT[name]
  if not primary then return 0 end
  -- 独立随机流，浮点乘法不越过精确整数范围。刷新预览、旋转、存取不重抽。
  local function rand(n)
    g.auraSeed=(g.auraSeed*48271.0)%2147483647
    return floor(g.auraSeed/2147483647*n)+1
  end
  g.drawn=(g.drawn or 0)+1
  if (g.drawn-1)%7==0 then g.specialAt=rand(7) end
  local count=1
  if (g.drawn-1)%7+1==g.specialAt then
    local roll=rand(27)
    count=roll<=21 and 2 or roll<=26 and 3 or 4
  end
  local pos={1,2,3,4}
  local word=0
  for i=1,count do
    local pick=count==1 and (name=='S' and 2 or 1) or i-1+rand(5-i)
    pos[i],pos[pick]=pos[pick],pos[i]
    local el=primary
    if i>1 and rand(100)<=26 then
      local other=rand(6)
      el=other>=primary and other+1 or other
    end
    word=word | (el<<(4*(pos[i]-1)))
  end
  return word
end
local function point(p,i)
  local v=p.cells[i]
  return p.y+v[1]-1,p.x+v[2]-1
end
local function liveMarks(p,i)
  if i==p.corrupt then return nil end
  if p.details then return p.details[i] end
  local el=M.rune(p.aura,i,p.name)
  if el then return {{el=el,left=(p.units or 1)*N.life,amount=p.units}} end
end
local function stamp(c,bi,r,x,m,source)
  if not c.air and (m.quick or m.state=='core') then
    if not at(c.boards[bi],r,x,M.slot(m)) then
      imprint(c,bi,r,x,m.state=='core',m.left,m.source or source,m.gift)
    end
    return
  end
  local t=M.put(c,bi,r,x,m.el,m.left,m.quick,m.weak,m.state,m.amount,m.source or source)
  t.area,t.gift=m.area,m.gift
  if m.pulseAt then t.pulseAt,t.pulseOwner,t.pulseGift=c.clock+N.pulse,m.pulseOwner,m.pulseGift end
  return t
end
-- 临时接触面只包含真实活动格，复用地面的元素量、优先级和扩散，不把空中产物写入固定棋盘。
local function meet(c,bi,p,source,other,targets)
  local b=c.boards[bi]
  local fixed=b.marks
  local occupiedAir={}
  local function map(q)
    for i=1,4 do
      local r,x=point(q,i)
      occupiedAir[r*32+x]={p=q,i=i}
    end
  end
  map(p)
  if other then map(other) end
  local oldRev=b.rev
  b.marks,b.used={},{}
  c.air={board=bi,cells=occupiedAir}
  local function add(q,skip)
    for i=1,4 do
      if not (skip and skip[i]) then
        local list=liveMarks(q,i)
        if list then
          local r,x=point(q,i)
          for _,m in ipairs(list) do stamp(c,bi,r,x,m,source) end
        end
      end
    end
  end
  if other then add(other);add(p,targets) end
  local n=0
  for i=1,4 do
    if not other or targets[i] then
      local list=liveMarks(p,i)
      if list then
        local r,x=point(p,i)
        for _,m in ipairs(list) do
          if M.slot(m)>7 or m.pulseAt then stamp(c,bi,r,x,m,source)
          else n=n+M.apply(c,bi,r,x,{el=m.el,near=true,source=source,units=M.units(m),left=m.left,weak=m.weak}) end
        end
      end
    end
  end
  p.aura,p.details=0,{}
  if other then other.aura,other.details=0,{} end
  for _,m in ipairs(b.marks) do
    local loc=occupiedAir[m.row*32+m.col]
    if loc then
      local q,i=loc.p,loc.i
      local list=q.details[i] or {}
      q.details[i]=list
      list[#list+1]=m
      local rune=M.slot(m)
      if #list>1 then
        rune=max(rune,M.rune(q.aura,i) or 0)
        if at(b,m.row,m.col,W) and at(b,m.row,m.col,E) then rune=12 end
      end
      local shift=(i-1)*4
      q.aura=(q.aura & (~(15<<shift))) | (rune<<shift)
    end
  end
  b.marks,b.rev,c.air,b.used=fixed,oldRev,nil,nil
  return n
end
function M.open(c,bi,p,source,saved)
  if saved then
    p.aura,p.details,p.fuses,p.bonds,p.birth=saved.aura,saved.details,saved.fuses,saved.bonds,saved.birth
    return 0
  end
  c.birth=(c.birth or 0)+1
  p.birth=c.birth
  local count,linked=0,false
  for i=1,4 do
    local el=M.rune(p.aura,i,p.name)
    if el then
      count=count+1
      for j=1,i-1 do
        local prev=M.rune(p.aura,j,p.name)
        if prev and M.reaction(el,prev) then
          local v,w=p.cells[i],p.cells[j]
          if math.abs(v[1]-w[1])+math.abs(v[2]-w[2])==1 then linked=true end
        end
      end
    end
  end
  credit(c,bi,'draw'..count)
  if linked then
    local n=meet(c,bi,p,source)
    credit(c,bi,'spawn',n)
    return n
  end
  return 0
end
-- 同两格在空中反复离合不会循环刷增益。一次新落块才重开机会。
function M.air(c,bi,p,source,back)
  local f=c.fields[bi]
  if not p or not p.birth or not f or #f.groupIds<2 or p.aura==0 then return 0 end
  local done=0
  for _,id in ipairs(f.groupIds) do
    local other=f.pieces[id]
    if other and other~=p and other.birth and other.aura~=0 and math.abs(other.y-p.y)<=4 and math.abs(other.x-p.x)<=4 then
      local hits
      for i=1,4 do
        local el=M.rune(p.aura,i)
        if el and el<=7 then
          local r,x=point(p,i)
          for j=1,4 do
            if M.rune(other.aura,j) then
              local y,k=point(other,j)
              if math.abs(y-r)+math.abs(k-x)==1 then
                local key=i*8+j
                if not (p.bonds and p.bonds[key]==other.birth) then
                  for _,m in ipairs(liveMarks(other,j) or {}) do
                    if M.match(el,m) then
                      hits=hits or {}; hits[i]=true
                      p.bonds=p.bonds or {};p.bonds[key]=other.birth
                      other.bonds=other.bonds or {};other.bonds[j*8+i]=p.birth
                      break
                    end
                  end
                end
              end
            end
          end
        end
      end
      if hits then done=done+meet(c,bi,p,source,other,hits)
      elseif not back and p.details then M.air(c,bi,other,id,true) end
    end
  end
  if done>0 then credit(c,bi,'team',done) end
  return done
end

-- 落定前已有的冰晶才会被砸碎。
function M.land(c,bi,r,x,el,p,hard,source)
  if not el or (not (p and p.aura~=nil) and not occupied(c,bi,r,x)) then return end
  local b=c.boards[bi]
  local pending=false
  if p then
    b.serial=(b.serial or 0)+1
    b.used={}
    for i=1,min(4,#p.cells) do
      local y,j=point(p,i)
      if occupied(c,bi,y,j) then
        b.landing=b.serial
        b.body[y*32+j]=b.serial
      end
    end
    for _,v in ipairs(p.cells) do
      local y=p.y+v[1]-1
      if c.fields[bi].cells[y] and holes(c.fields[bi],y)==0 then pending=true;break end
    end
  end
  c.placing=true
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
  local n=0
  if p and p.aura~=nil then
    local fresh,processed,all={},{},{}
    -- 先放齐本块的各个印，再按原格序启动触边。相连来招只发起一次。
    for i=1,4 do
      local y,j=point(p,i)
      if occupied(c,bi,y,j) then
        for _,m in ipairs(liveMarks(p,i) or {}) do
          local t=stamp(c,bi,y,j,m,source)
          if t then
            fresh[t]=true
            if not t.state and not t.quick and not t.pulseAt then all[#all+1]=t end
          end
        end
      end
    end
    for _,m in ipairs(all) do
      local y,j=m.row,m.col
      if not processed[m] and at(b,y,j,m.el)==m and not (m.el==E and (at(b,y,j,W) or {}).pulseAt) then
        drop(b,m)
        n=n+M.apply(c,bi,y,j,{el=m.el,near=true,piece=p,source=source,units=M.units(m),
          weak=m.weak,left=m.left,fresh=fresh,processed=processed})
      end
    end
    if p.fuses then
      for i=1,4 do
        if p.fuses[i] then
          local y,j=point(p,i)
          c.terrain[#c.terrain+1]={bi=bi,r=y,x=j,owner=bi,smash=p.fuses[i]=='smash'}
        end
      end
    end
  else
    n=M.apply(c,bi,r,x,{el=el,near=true,piece=p,units=p and p.units,source=source})
  end
  c.placing=nil
  if not pending then settleTerrain(c,bi,{}) end
  b.landing,b.used=nil,nil
  return n
end

function M.impact(c,bi,x,el,left,power,units,source,gift)
  local r=first(c,bi,x)
  if gift then
    local f=c.fields[bi]
    if not f or (left or N.life)<=EPS then return 0 end
    if not r then
      -- 空列先找最近非空列，空盘则等首块，再以剩余时长附着。
      for d=1,f.cols do
        for j=x-d,x+d,2*d do
          if j>0 and j<=f.cols then
            r=first(c,bi,j)
            if r then x=j;break end
          end
        end
        if r then break end
      end
      if not r then
        local q=c.gifts[bi]
        if #q>=f.cols*2 then table.remove(q,1) end
        q[#q+1]={x=x,el=el,left=left or N.life,units=units,at=c.clock,power=power}
        return 0
      end
    end
    credit(c,bi,'received')
    if el==W then heal(c,bi,N.heal) end
    return M.apply(c,bi,r,x,{el=el,owner=bi,left=left,power=power,units=units,impact=true,gift=true})
  end
  if not r then return damage(c,bi,power or N.attack,el) end
  return M.apply(c,bi,r,x,{el=el,owner=3-bi,left=left,power=power,units=units,impact=true,source=source})
end
local function receive(c,bi)
  local q=c.gifts[bi]
  if #q==0 then return end
  c.gifts[bi]={}
  for _,m in ipairs(q) do
    local left=m.left-(c.clock-m.at)
    if left>EPS then M.impact(c,bi,m.x,m.el,left,m.power,min(m.units or 1,remaining(left,N.life)),nil,true) end
  end
end

-- 方块只跟随实格移动，清行、救场和技能都不能给后来的方块留下旧归属。
function M.moveBodies(b,rows,dy,grid)
  local moved={}
  for key,id in pairs(b.body) do
    local r,x=key//32,key%32
    local y=r+dy
    for _,row in ipairs(rows) do
      if row==r then y=nil;break elseif row>r then y=y+1 end
    end
    if y and grid[y] and (grid[y][x] or 0)~=0 then moved[y*32+x]=id end
  end
  b.body=moved
end
-- 压行前收集每格的全部附着。消掉的实格可以带走多种元素，但不会重复发同一份。
function M.clear(c,bi,rows)
  if #rows==0 then settleTerrain(c,bi,rows);receive(c,bi);return end
  local enemy,b=c.boards[3-bi],c.boards[bi]
  local n=#rows
  b.cleared=b.cleared+n
  local amount=physical(enemy,N.physical[n] or N.physical[4]+32*(n-4))
  c.lineHit=true
  damage(c,3-bi,amount,0)
  c.lineHit=nil
  local gone,joins={},{}
  M.moveBodies(b,rows,0,c.fields[bi].cells)
  for i=n,1,-1 do
    local row=rows[i]
    gone[row]=true
    for x=1,c.fields[bi].cols do
      local m=M.remove(b,row,x)
      while m do
        if m.state=='core' then
          if m.area then removeArea(b,m.area) end
          sprout(c,bi,m)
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
  settleTerrain(c,bi,rows)
  for _,m in ipairs(joins) do
    local y,j=m.row+1,m.col
    if at(b,m.row,j,M.slot(m))==m and #contacts(b,y,j,m.el,false)>0 then
      drop(b,m)
      M.apply(c,bi,y,j,{el=m.el,units=M.units(m),left=m.left,weak=m.weak,source=m.source,gift=true})
    end
  end
  receive(c,bi)
end
function M.rescue(c,bi)
  local b,f=c.boards[bi],c.fields[bi]
  local cost=min(M.grouped(c,N.top),b.hp)
  b.hp=b.hp-cost
  changed(b)
  M.fx(c,'rescue',bi,1.1,{amount=cost,rows=N.rows})
  if b.hp==0 then return false end
  for r=1,min(f.rows,N.rows) do for x=1,f.cols do f.cells[r][x]=0 end end
  M.moveBodies(b,{},0,f.cells)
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
  if e.kind=='shard' then stick(c,e);return end
  local owner=3-e.board
  local before=c.boards[owner].damage
  local prev=c.chase
  c.chase=e.origin
  M.impact(c,e.board,e.col,e.el,e.left,e.power,e.units,e.source,e.gift)
  c.chase=prev
  -- 单独观察草弹命中这一拍（含引发的反应），已经计入 activeHp，不再累加。
  if e.power and not e.gift then
    credit(c,owner,e.lane and 'burgeonHp' or 'hyperHp',c.boards[owner].damage-before)
  end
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
  local prev=c.muted
  c.muted=w.pulseGift
  local cost=min(M.units(w),M.units(e),N.drain)
  local a,z=spend(b,w,cost),spend(b,e,cost)
  if a>EPS and z>EPS then lockPair(c,b,r,x,owner) end
  energize(c,owner,N.pulseEnergy)
  local p=M.reaction(W,E)
  local ev=M.fx(c,'reaction',bi,N.reactionTime,{row=r,col=x,el=E,icon=p.icon,label=p.label,variant=0,
    owner=owner,benefit=N.pulseEnergy,pulse=true,source=w.source})
  ev.amount=damage(c,3-owner,N.pulseDamage,E,nil,ev.id) or 0
  if ev.amount>0 then credit(c,owner,'hp_pulse',ev.amount) end
  c.muted=prev
end
local function advance(c,bi,b,dt)
  if b.shield>0 then
    local age=b.shieldAge or 0
    b.shieldAge=age+dt
    local exposed=max(0,age+dt-max(age,N.shieldGrace))
    b.leak=(b.leak or 0)+exposed*N.shieldLoss
    local decay=floor(b.leak+EPS)
    if decay>0 then
      b.leak=b.leak-decay
      b.faded=(b.faded or 0)+min(b.shield,decay)
      b.shield=max(0,b.shield-decay)
      if b.shield==0 then b.shieldEl=0 end
      changed(b)
    end
  end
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
  local sprouted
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
      if not c.remote and m.state=='core' and not (m.area and sprouted and sprouted[m.area]) then
        sprout(c,bi,m)
        if m.area then sprouted=sprouted or {};sprouted[m.area]=true end
      end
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
