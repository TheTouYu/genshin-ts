-- v10 经营回归。物理伤害单独记账，赠送、主动、空中三个来源分别验。
local function mod(n) return dofile('lua/tetris/'..n..'.lua') end
local cfg,E,Wire=mod('config'),mod('core_element'),mod('core_element_wire')
local P=mod('core_pieces').new{shapes=cfg.SHAPES,cols=10}
local AB=mod('core_arena_board').new{pieces=P,boardModule=mod('core_board'),garbageColor=cfg.COL_GRAY,rows=20}
local function board()
  local c=E.new({AB.newBoard{index=1,cols=10,rows=20},AB.newBoard{index=2,cols=10,rows=20}})
  return c,c.boards[1],c.boards[2]
end
local function put(c,i,r,x,el,u)
  c.fields[i].cells[r][x]=cfg.SHAPES.S.color
  if el then return E.put(c,i,r,x,el,nil,false,false,nil,u) end
end
local function count(c)
  local n=0
  for _,e in ipairs(c.fx) do if e.kind=='reaction' then n=n+1 end end
  return n
end
local T,F,I,D,G,W,A=1,2,3,4,5,6,7
-- 同一接触面的连通与分离。连片按总量消费，原位各获剩余，分离两次全额收益。
for _,connected in ipairs{true,false} do for _,amount in ipairs{1,2} do
  for _,old in ipairs{1,.75} do
    local c,b,foe=board()
    local j=connected and 3 or 6
    put(c,1,20,4,T,old);put(c,1,20,j,T,old);put(c,1,20,5)
    local n=E.apply(c,1,20,5,{el=I,units=amount,near=true})
    assert(n==(connected and 1 or 2) and foe.hp==1000-20*n)
    for _,x in ipairs{4,j} do
      assert(E.units(E.at(b,20,x,T))==(connected and math.max(0,2*old-amount) or 0))
    end
    assert(E.units(E.at(b,20,5,I))==math.max(0,amount-2*old))
  end
end end
-- 反向合量与有转角的路径。空缺断开，不能依靠斜角连接。
for _,bridge in ipairs{true,false} do
  local c,b=board()
  put(c,1,20,2,T);put(c,1,20,3,T)
  if bridge then put(c,1,19,3,T) end
  put(c,1,19,4,I);put(c,1,20,1)
  E.land(c,1,20,1,T)
  assert(count(c)==(bridge and 1 or 0))
  for x=1,3 do assert(E.units(E.at(b,20,x,T))==(bridge and 3 or 1)) end
end
-- 消行让受方反冻出手者，不穿盾、不扣血。感电后跳、扩散、超绽放都传递无伤上下文。
for new=1,7 do for old=1,7 do
  local c,sender,receiver=board()
  for x=1,10 do put(c,1,20,x,x==4 and new or nil) end
  put(c,2,20,4,old);put(c,2,20,5,new==A and F or nil)
  E.clear(c,1,AB.collapse(c.fields[1]).rows)
  assert(#c.shots==1 and c.shots[1].gift and receiver.hp==990)
  E.tick(c,.36)
  if new==I and old==W then assert(sender.chill==5 and receiver.chill==0) end
  if new==G and old==T then assert(receiver.shield==76 and sender.shield==0) end
  if new==W and old==T then assert(receiver.hp==998 and receiver.energy>0) end
  for _,e in ipairs(c.fx) do if e.kind=='reaction' then
    assert(e.owner==2 and e.gift and e.amount==0)
  end end
  E.tick(c,6)
  if new==W and old==T then assert(receiver.energy==12) end
  assert(sender.damage==10 and receiver.damage==0 and sender.hp==1000)
  assert(not c.muted)
end end
for _,el in ipairs{T,F} do
  local c,a,b=board()
  put(c,1,20,4,T);put(c,2,20,4)
  E.put(c,2,20,4,D,18,false,false,'core')
  E.impact(c,2,4,el,36,nil,1,nil,true)
  assert(#c.shots==(el==T and 1 or 3))
  for _,s in ipairs(c.shots) do assert(s.gift) end
  E.tick(c,.4)
  assert(a.damage==0 and b.damage==0)
end
do
  local c,sender,b=board()
  E.impact(c,2,10,F,36,nil,1,nil,true)
  E.impact(c,2,1,D,4,nil,1,nil,true)
  E.tick(c,9)
  put(c,2,20,7);E.clear(c,2,{})
  assert(#b.marks==1 and E.units(E.at(b,20,7,F))==.75 and b.hp==1000)
  put(c,2,20,6);E.land(c,2,20,6,W)
  assert(sender.hp==964 and b.damage==36,'later deliberate contact is not silent')
end
-- 整圈超载与满行优先。消掉爆心行后，旁边的实格只动一次，残留标记无悬空。
for _,full in ipairs{false,true} do
  local c,b=board()
  for y=18,20 do for x=4,6 do put(c,1,y,x) end end
  if full then for j=1,10 do put(c,1,19,j) end end
  E.put(c,1,19,5,T)
  E.land(c,1,19,4,F,{x=4,y=19,cells={{1,1}}})
  local r=AB.collapse(c.fields[1])
  E.clear(c,1,r.rows)
  assert(b.cleared==(full and 1 or 0) and #c.terrain==0)
  assert(#c.shots==(full and 6 or 9))
  local to={}
  for _,s in ipairs(c.shots) do to[s.board]=true;assert(s.kind=='shard') end
  assert(to[1] and to[2] and #b.marks==0)
  E.tick(c,E.NUM.debris)
  assert(#c.shots==0 and AB.collapse(c.fields[1]).cleared==0)
end
do
  local c,b=board()
  for y=18,20 do for x=4,6 do put(c,1,y,x) end end
  E.put(c,1,19,5,I,20,false,false,'frozen')
  E.land(c,1,19,4,G)
  for y=18,20 do for x=4,6 do
    assert(c.fields[1].cells[y][x]==0)
  end end
  assert(#b.marks==0 and c.metrics[1].broken==9 and #c.shots==0 and b.damage==56)
end
-- 贴墙时只取盘内交集，不向另一边平移补足九格。满行先结算，不误伤上方移入区域的格子。
for _,smash in ipairs{false,true} do
  local c,b=board()
  for y=18,20 do for x=1,3 do put(c,1,y,x) end end
  if smash then E.put(c,1,20,1,I,20,false,false,'frozen') else E.put(c,1,20,1,T) end
  E.land(c,1,20,2,smash and G or F)
  for y=18,20 do for x=1,3 do
    assert((c.fields[1].cells[y][x]==0)==(y>=19 and x<=2))
  end end
  assert(#c.shots==(smash and 0 or 4) and #b.marks==0)
end
do
  local c,b=board()
  for y=17,20 do for x=4,6 do put(c,1,y,x) end end
  for x=1,10 do put(c,1,19,x) end
  E.put(c,1,19,5,I,20,false,false,'frozen')
  E.land(c,1,19,4,G,{x=4,y=19,cells={{1,1}}})
  E.clear(c,1,AB.collapse(c.fields[1]).rows)
  assert(b.cleared==1 and c.metrics[1].broken==6 and #c.shots==0 and #c.terrain==0)
  for y=18,20 do for x=4,6 do assert((c.fields[1].cells[y][x]~=0)==(y==18)) end end
end
-- 两段缓冲、线性耗尽、刷新及断线全量，无每帧发盾值。
do
  local c,b=board()
  local mirror,base,n={},{},0
  local function encode(...)
    if (...)&15==9 then n=n+1 end
    for _,w in ipairs{...} do assert(w>=0 and w<2^30) end
    Wire.apply(mirror,E,...)
  end
  local function create()
    put(c,1,20,4,G);E.impact(c,1,4,I,36,nil,1,nil,true)
    Wire.encode(c,base,encode)
    assert(b.shield==76 and mirror.combat.boards[1].shield==76)
  end
  create()
  assert(mirror.combat.fx[1].gift)
  for i=1,32 do
    E.tick(c,.25);Wire.tick(mirror,E,.25);Wire.encode(c,base,encode)
    assert(b.shield==76-math.max(0,i-8) and b.shield==mirror.combat.boards[1].shield)
  end
  assert(n==1)
  create()
  assert(n==2)
  E.tick(c,1);Wire.encode(c,{},encode)
  Wire.tick(mirror,E,2)
  assert(mirror.combat.boards[1].shield==72)
  E.tick(c,20);Wire.encode(c,base,encode)
  assert(b.shield==0 and b.shieldEl==0)
  local log={}
  local function record(s) assert(#s<=190);log[#log+1]=s end
  E.report(c,record,77);assert(#log==0)
  E.tick(c,1);E.report(c,record,77);assert(#log==2)
  E.report(c,record,77,true);E.report(c,record,77,true);assert(#log==4)
  local sample=E.new({})
  sample.clock=30.5
  for _,ps in ipairs{E.REACTIONS,E.EXTRAS} do
    for _,p in ipairs(ps) do sample.metrics[1]['g_'..p.kind]=100 end
  end
  sample.metrics[1].r_charged,sample.metrics[1].a_melt,sample.metrics[1].g_pulse=3,1,2
  sample.metrics[1].hp_charged=42
  sample.boards[1].damage=42
  log={}
  E.report(sample,record,'1/2/0/3')
  assert(#log>=4 and log[1]:find('part=1 last=0') and log[#log]:find('part=1 last=1'))
  sample.clock=66
  sample.metrics[1].g_pulse=3
  E.report(sample,record,'1/2/0/3','leave')
  assert(log[#log]:find('end=1 left=1'))
  if arg and arg[1]=='--samples' then for _,line in ipairs(log) do print(line) end end
end
-- 一方阵亡前不存在达标判胜。限时仍优先判生命；死斗只比较开场目标。
for goal=1,5 do for _,seconds in ipairs{0,240} do
  for _,tie in ipairs{false,true} do
    local engine=mod('core_arena').new{pieces=P,boardModule=mod('core_board'),arenaBoard=mod('core_arena_board'),
      rngModule=mod('core_rng'),skill=mod('core_mp_skill'),num=cfg.NUM,bag=cfg.BAG,garbageColor=cfg.COL_GRAY,combat=E,seed=46}
    assert(engine:begin{id=1,round=1,host=1,stage='RUN',players={1,2},mode=1,matchSeconds=seconds,goal=goal})
    local s=engine._active
    local a,b=s.combat.boards[1],s.combat.boards[2]
    a.healing,a.damage,a.control,s.groups[1].lines=82,2900,30,24
    b.healing,b.damage,b.control,s.groups[2].lines=52,900,20,15
    if tie then b.healing,b.damage,b.control,s.groups[2].lines=82,2900,30,24 end
    engine:step(0);assert(not s.result)
    a.hp=0;engine:step(0)
    assert(s.result and s.result.goal==goal and s.result.reason=='health')
    if seconds==240 or goal==1 then assert(s.result.winner==2)
    elseif tie then assert(s.result.draw)
    else assert(s.result.winner==1 and s.result.board==1 and s.result.loserTeam==2) end
  end
end end
print('element_garden: linked / forked / 49 gifts / followups / 9 and 6 blasts / 3x3 smash / shield wire / 20 endings OK')
