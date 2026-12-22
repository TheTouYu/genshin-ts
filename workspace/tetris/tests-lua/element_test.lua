local function mod(n) return dofile('lua/tetris/'..n..'.lua') end
local cfg,E=mod('config'),mod('core_element')
local function spec()
  return {pieces=mod('core_pieces').new{shapes=cfg.SHAPES,cols=10},boardModule=mod('core_board'),
    arenaBoard=mod('core_arena_board'),rngModule=mod('core_rng'),skill=mod('core_mp_skill'),
    num=cfg.NUM,bag=cfg.BAG,garbageColor=cfg.COL_GRAY,combat=E,seed=347}
end
local function start(opts)
  local a=mod('core_arena').new(spec())
  assert(a:begin(opts or {id=1,round=1,mode=1,host=1,players={1,2},stage='RUN'}))
  return a,a._active,a._active.combat
end
local function piece(a,gid,name,x,y,rot)
  local s=a._active
  local p=a._board.makePiece(name,x,y,rot)
  s.groups[gid].piece=p
  s.boards[s.groups[gid].board].pieces[gid]=p
  return p
end
local function put(c,bi,r,x,el,t)
  c.fields[bi].cells[r][x]=cfg.SHAPES.S.color
  if el then return E.put(c,bi,r,x,el,t) end
end
local function fx(c,k)
  local o={}
  for _,e in ipairs(c.fx) do if e.kind==k then o[#o+1]=e end end
  return o
end
local T,F,I,D,G,W,A=1,2,3,4,5,6,7
local hp=E.NUM.hp
-- 7×7 正反向表。灰格、擦过与斜接不触发，测试直接走落定。
local combos=0
for new=1,7 do for old=1,7 do
  local a,s,c=start()
  put(c,1,19,4,old,36); put(c,1,19,5)
  E.land(c,1,19,5,new)
  local b=c.boards[1]
  local p=E.reaction(new,old)
  local effects=fx(c,'reaction')
  if p then
    combos=combos+1
    assert(#effects==1 and effects[1].icon==p.icon)
    assert(not E.at(b,19,5) or E.at(b,19,5).weak)
    local left=E.at(b,19,4)
    if p.kind=='melt' or p.kind=='vapor' then
      if p.a==new then assert(not left and c.boards[2].hp==hp-(p.kind=='melt' and 40 or 36))
      else assert(left.el==old and left.left==18 and c.boards[2].hp==hp-(p.kind=='melt' and 30 or 27)) end
    elseif p.kind=='burn' then
      assert(left.state=='burn' and c.boards[2].hp==hp-20)
      E.tick(c,8)
      assert(c.boards[2].hp==hp-20 and c.metrics[1].hp_burn==20)
    elseif p.kind=='overload' then
      assert(c.boards[2].hp==hp-24 and c.metrics[1].hp_overload==24)
    elseif p.kind=='crystal' then
      assert(b.shield==76 and b.shieldEl==p.b)
      E.impact(c,1,6,p.b,12); assert(b.shield==69 and b.hp==hp)
      E.impact(c,1,6,G,12); assert(b.shield==55 and b.hp==hp)
    elseif p.kind=='quicken' then
      assert(left.quick and left.left==20)
      E.tick(c,2)
      E.impact(c,1,4,T,6); E.impact(c,1,4,D,6)
      assert(fx(c,'reaction')[1].label=='超激化' and fx(c,'reaction')[2].label=='蔓激化')
      assert(left.left==20 and c.boards[2].hp==hp and b.hp==hp-64-52 and c.boards[2].energy==12)
      assert(fx(c,'reaction')[3].label=='激化','second aura can refresh quicken')
    end
  else assert(#effects==0 and #b.marks==2 and c.boards[2].hp==hp) end
end end
assert(combos==34 and #E.REACTIONS==17 and #E.EXTRAS==5)
do
  local a,s,c=start()
  put(c,1,19,5,I);put(c,1,18,4)
  E.land(c,1,18,4,F)
  assert(#fx(c,'reaction')==0,'diagonal did not trigger')
  E.tick(c,4)
  E.impact(c,1,4,F,3); E.impact(c,1,4,F,12)
  assert(E.at(c.boards[1],18,4).left==32,'same keeps longer')
  E.tick(c,32); assert(#c.boards[1].marks==0)
  put(c,1,20,4,W);put(c,1,19,3,I);put(c,1,19,4)
  E.land(c,1,19,4,F)
  assert(fx(c,'reaction')[1].label=='蒸发' and E.at(c.boards[1],19,3),'water has priority over ice')
end
-- 同一个雷目标，斜角冰草。扩散只复制弱元素，超导先于物理，超载额外破盾。
for _,el in ipairs{A,I,F} do
  local a,s,c=start()
  put(c,2,19,7,T); put(c,2,20,6,I); put(c,2,20,8,D); put(c,2,20,7)
  local b=c.boards[2]
  if el==F then b.shield=12; b.shieldEl=I end
  E.impact(c,2,7,el,12)
  assert((c.fields[2].cells[19][7]~=0)==(el~=F) and (c.fields[2].cells[20][6]~=0)==(el~=F))
  if el==A then
    assert(#fx(c,'reaction')==3 and E.at(b,20,8).quick and E.at(b,20,7).weak)
    assert(b.superconduct==18 and not E.at(b,20,6))
    E.clear(c,2,{20}); assert(#c.shots==0)
  elseif el==I then
    local before=b.hp
    E.clear(c,1,{19,20}); assert(before-b.hp==36)
    E.tick(c,18); before=b.hp; E.clear(c,1,{19,20}); assert(before-b.hp==24)
  else assert(#b.marks==0 and #c.shots==4 and b.shield==0 and b.hp==hp-12) end
end
-- 移行后只扫新接缝。附着跟实格落下并保持余量。
do
  local a,s,c=start()
  put(c,1,15,6,W,5);put(c,1,17,7,F);put(c,1,19,7,I); put(c,1,19,8,D)
  for x=1,10 do put(c,1,18,x) end
  local res=a._board.collapse(s.boards[1]); E.clear(c,1,res.rows)
  assert(E.at(c.boards[1],16,6).left==5 and #fx(c,'reaction')==1)
  assert(#c.boards[1].marks==2 and E.at(c.boards[1],19,8))
end
-- 横条占同样四格，半转改变第一个格子的列。由真实 hard→锁定→清行→飞行→命中走通。
for rot=0,2,2 do
  local a,s,c=start()
  piece(a,1,'I',4,1,0)
  for x=1,10 do if x<4 or x>7 then put(c,1,20,x) end end
  put(c,2,20,4); put(c,2,20,7,T)
  for i=1,rot do assert(a:input(1,'rot')); a:step(0) end
  assert(a:input(1,'hard')); a:step(0)
  assert(s.groups[1].lines==1 and #c.shots==1)
  assert(c.shots[1].col==(rot==0 and 4 or 7))
  assert(c.boards[2].hp==hp-10 and not c.fields[2].over and s.boards[2].garbage==0)
  a:step(.35); assert(#c.shots==1)
  a:step(.01); assert(#c.shots==0)
  if rot==0 then assert(E.at(c.boards[2],20,4).left==36)
  else assert(c.boards[1].superconduct==18 and c.boards[2].hp==hp-10) end
end
do
  local a,s,c=start()
  piece(a,1,'I',4,1,0)
  for x=1,10 do if x<4 or x>7 then put(c,1,20,x,x==3 and T or nil) end end
  a:input(1,'hard'); a:step(0)
  assert(#c.shots==0 and c.boards[2].hp==hp-20-15,'no double-spend')
end
do
  local a,s,c=start()
  c.boards[1].hp=900
  put(c,1,20,8,W,5); put(c,1,20,1,I,2)
  put(c,2,20,8)
  E.clear(c,1,{20}); assert(c.boards[1].hp==900 and c.boards[2].hp==990)
  put(c,2,19,8)
  E.tick(c,.36)
  assert(c.boards[2].hp==998 and c.boards[1].chill==5 and E.at(c.boards[2],19,8).state=='frozen')
  for _,src in ipairs{10,12,14,16} do for _,dst in ipairs{10,12,14,16} do
    for x=1,src do local col=E.mapColumn(x,src,dst);assert(col>=1 and col<=dst) end
  end end
end
-- 堵出生区只销毁顶部，护盾不代付，第三次致死。清顶没有分数、射击或充能。
do
  local a,s,c=start()
  local b=c.boards[1]
  b.shield,b.shieldEl=50,F
  for i=1,3 do
    for x=1,10 do put(c,1,1,x,F);put(c,1,2,x) end
    put(c,1,6,10,D)
    a._board.removePiece(s.boards[1],1); s.groups[1].piece=nil
    a:step(0)
    if i<3 then
      assert(s.groups[1].piece and b.shield==50 and b.hp==hp-i*350)
      assert(#b.marks==1 and E.at(b,6,10) and s.boards[1].cells[1][1]==0)
      assert(not s.result and s.groups[1].score==0 and s.groups[1].skill.charge==0 and #c.shots==0)
    end
  end
  assert(s.result.winner==2 and s.result.reason=='health')
end
do
  local a,s,c=start()
  s.groups[1].score=30000
  c.boards[1].hp=1; a:setClock(.1,240); a:step(.1)
  assert(s.result.winner==2 and s.result.reason=='time')
  a,s,c=start()
  c.boards[1].hp=1
  E.impact(c,1,4,T,12)
  a:step(0)
  assert(s.result.winner==2 and s.result.reason=='health')
  local w=mod('core_arena_wire').new{config=cfg}
  assert(w.unpackEnd(w.packEnd(s.result)).reason=='health')
end
print('element: 49 ordered pairs, 34 triggers, half-turn, rescue, same-column and HP OK')
