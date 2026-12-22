local function mod(n) return dofile('lua/tetris/'..n..'.lua') end
local cfg,E=mod('config'),mod('core_element')
local function spec()
  return {pieces=mod('core_pieces').new{shapes=cfg.SHAPES,cols=10},boardModule=mod('core_board'),
    arenaBoard=mod('core_arena_board'),rngModule=mod('core_rng'),skill=mod('core_mp_skill'),
    num=cfg.NUM,bag=cfg.BAG,garbageColor=cfg.COL_GRAY,combat=E,burst=mod('core_burst'),seed=347}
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
local function react(c,bi,row,col,el,trigger)
  put(c,bi,row,col,el); put(c,bi,row-1,col)
  E.land(c,bi,row-1,col,trigger)
  return E.at(c.boards[bi],row,col)
end
local function run(a,n) for j=1,n do a:step(1/60) end end
local function close(v,u) assert(math.abs(v-u)<1e-6, tostring(v)..' ~= '..u) end

-- 连续两次直落不能穿过等待，暂存即时，首格 84 帧，各次落地重新计时。
do
  local a,s,c=start()
  local g=s.groups[1]
  run(a,83);assert(g.piece.y==1)
  run(a,1);assert(g.piece.y==2)
  local old,nextName=g.piece.name,g.nextName
  a:step(0,{{player=1,action='hold'}})
  assert(g.piece.name==nextName and g.holdName==old and g.piece.y==1)
  nextName=g.nextName
  a:step(0,{{player=1,action='hard'},{player=1,action='hard'}})
  assert(g.entry==.8 and not g.piece and g.pieceCount==1)
  run(a,47); assert(not g.piece and g.nextName==nextName)
  a:step(1/60,{{player=1,action='hard'}})
  assert(g.piece and g.piece.name==nextName and g.pieceCount==1)
  run(a,83);assert(g.piece.y==1);run(a,1);assert(g.piece.y==2)
end

-- 同一帧排队的动作在冻结命中后也要被拒。双方各自可行动的秒数独立。
for _,wait in ipairs{false,true} do
  local a,s,c=start()
  local me,g,b=s.groups[1],s.groups[2],c.boards[2]
  if wait then
    a:step(0,{{player=2,action='hard'}});run(a,18)
    close(g.entry,.5);assert(not g.piece)
  else run(a,27) end
  local p,elapsed,gravity,count=g.piece,s.elapsed,g.gravityAcc,g.pieceCount
  local x,y,rot=p and p.x,p and p.y,p and p.rot
  assert(a:input(2,'hard'))
  local crystal=react(c,1,20,1,W,I)
  assert(crystal.state=='frozen' and b.chill==5 and c.boards[1].chill==0)
  a:step(0)
  for _,act in ipairs{'left','right','soft','rot','hold','hard'} do
    local ok,why=a:input(2,act)
    assert(not ok and why=='iced')
  end
  assert(a:input(1,'right'));run(a,120)
  assert(me.piece.y==2 and me.piece.x>=5 and g.piece==p)
  react(c,1,20,3,I,W);close(b.chill,3)
  run(a,180);close(s.elapsed-elapsed,5)
  assert(b.chill==0 and b.ward>4.99 and g.piece==p and count==g.pieceCount)
  react(c,1,20,5,I,W);assert(b.chill==3 and b.ward==0)
  run(a,180);close(b.chill,0);close(b.ward,5);close(c.boards[1].control,8)
  if wait then
    close(g.entry,.5);run(a,29);assert(not g.piece);run(a,1);assert(g.piece and g.piece.y==1)
  else
    assert(x==p.x and y==p.y and rot==p.rot)
    close(g.gravityAcc,gravity);run(a,56);assert(p.y==y);run(a,1);assert(p.y==y+1)
  end
  run(a,301)
  put(c,2,10,8,I);E.impact(c,2,8,W,25)
  assert(b.chill==5 and c.boards[1].chill==0,'projectile freezes receiver')
end
do
  local a,s,c=start()
  local g=s.groups[2]
  piece(a,2,'O',5,19,0);g.ldT=.42
  react(c,1,20,1,I,W);run(a,300);close(g.ldT,.42)
  run(a,13);assert(g.piece);run(a,1);assert(g.entry)
end
do
  local a,s,c=start({id=1,round=1,mode=0,host=1,players={1,2},stage='RUN'})
  local g=s.groups[3]
  assert(g.isAI)
  react(c,1,20,1,I,W);run(a,150)
  assert(g.aiT==0 and g.piece.y==1 and g.pieceCount==0)
  run(a,180);assert(g.aiT>.49 and g.aiT<.51)
  react(c,2,20,1,W,I)
  a:setCharge(1,40)
  assert(a:input(1,'skill'));a:step(0)
  assert(c.stop==.65 and c.boards[1].chill==5 and s.groups[1].skill.charge==0)
  run(a,39);close(c.boards[1].chill,5)
end
-- 冰晶只能由下一步砸碎，带超导时按物理伤害强化。其它格落在上面也能击碎。
for _,geo in ipairs{true,false} do
  local a,s,c=start()
  local b=c.boards[1]
  put(c,1,20,5,W);put(c,1,20,4);E.land(c,1,20,4,I)
  local before=c.boards[2].hp
  c.boards[2].superconduct=18
  if geo then put(c,1,20,6);E.land(c,1,20,6,G)
  else
    piece(a,1,'I',3,1,0); a:step(0,{{player=1,action='hard'}})
  end
  assert(fx(c,'reaction')[2].label=='碎冰' and not E.at(b,20,5))
  assert(before-c.boards[2].hp==84 and c.fields[1].cells[20][5]==0)
end

-- 传导被空洞截断，湿印刷新。感电与激化后续直接影响技能或生命。
do
  local a,s,c=start()
  local g=s.groups[1]
  put(c,1,20,3);put(c,1,20,2,W,4)
  put(c,1,20,6,T,5)
  react(c,1,20,4,W,T)
  a:step(0)
  assert(#fx(c,'arc')==1 and g.skill.charge==10)
  assert(E.at(c.boards[1],20,2).left==22 and E.at(c.boards[1],20,6).left==5)
  a:setCharge(1,38)
  local m=react(c,1,19,9,T,D)
  assert(m.quick and m.left==20)
  c.boards[1].hp=900
  put(c,1,19,8);E.land(c,1,19,8,D)
  put(c,1,19,10);E.land(c,1,19,10,T);a:step(0)
  assert(c.boards[1].hp==940 and g.skill.charge==40 and m.quick)
end
-- 风留下的浅印能接触反应，不能单独发射。
do
  local a,s,c=start()
  put(c,1,20,4);put(c,1,20,6)
  react(c,1,20,5,W,A)
  local m=E.at(c.boards[1],20,4)
  assert(m.weak and m.left==22)
  E.tick(c,19)
  put(c,1,20,3);E.land(c,1,20,3,I)
  assert(c.boards[2].chill==5)
  assert(not E.at(c.boards[1],20,5),'the half unit left after swirl expired after 18s')
  local left=E.at(c.boards[1],20,3,I)
  assert(E.units(left)==.75 and left.left==27 and not left.weak)
  assert(E.at(c.boards[1],20,6,W).weak)
  E.clear(c,1,{20})
  assert(#c.shots==2 and c.shots[1].col==3 and c.shots[1].units==.75 and c.shots[2].col==4)
  assert(not c.shots[3],'unreacted spread at col 6 cannot fire')
end

-- 燃烧按相邻实体传两步，遇断路、浇灭或原行消除时停止，不造无限火源。
for _,cancel in ipairs{false,true} do
  local a,s,c=start()
  local b=c.boards[1]
  for _,x in ipairs{1,2,3,6} do put(c,1,20,x) end
  local m=react(c,1,20,4,F,D)
  assert(m.state=='burn' and m.left==20)
  E.tick(c,3.99);assert(not E.at(b,20,3))
  E.tick(c,.01)
  assert(E.at(b,20,3).el==F and not E.at(b,20,3).weak and not E.at(b,20,3).state)
  if cancel then put(c,1,20,5);E.land(c,1,20,5,W) end
  E.tick(c,8)
  assert(not E.at(b,20,1) and not E.at(b,20,6))
  assert((E.at(b,20,2)~=nil)==not cancel)
  E.clear(c,1,{20})
  assert(#c.shots==(cancel and 0 or 3),'water consumes both connected flames')
end
-- 成熟或消行均只补一格，和队友、技能并存也不得覆盖正在落下的格。
for _,mode in ipairs{'mature','clear','occupied','thunder','flame'} do
  local a,s,c=start()
  local m=react(c,1,19,5,D,W)
  assert(m.state=='core' and m.left==18)
  for x=1,9 do put(c,1,20,x) end
  if mode=='thunder' or mode=='flame' then
    put(c,2,12,1);put(c,2,20,9,T)
    put(c,1,19,6);E.land(c,1,19,6,mode=='thunder' and T or F)
    assert(not E.at(c.boards[1],19,5,9) and E.units(E.at(c.boards[1],19,5,D))==.5 and #c.sprouts==0)
    if mode=='thunder' then
      assert(#c.shots==1 and c.shots[1].col==9 and c.shots[1].power==82)
      E.tick(c,.36)
      assert(E.at(c.boards[2],20,9).quick and c.metrics[1].hyperHp==82)
    else
      assert(#c.shots==3)
      for j,o in ipairs(c.shots) do
        assert(o.col==3+j and o.power==26 and o.el==D)
      end
    end
    E.tick(c,18)
    assert(#c.shots==0 and #c.sprouts==0)
    if mode=='flame' then assert(c.metrics[1].burgeonHp==78) end
  else
    if mode=='clear' then
      for x=1,10 do put(c,1,19,x) end
      E.clear(c,1,a._board.collapse(c.fields[1]).rows)
    else
      E.tick(c,17.9);assert(#c.sprouts==0)
      E.tick(c,.1)
    end
    assert(#c.sprouts==1 and #c.shots==(mode=='clear' and 1 or 0))
    if mode=='clear' then assert(c.shots[1].el==D and c.shots[1].units==.5) end
    a:step(.01);local o=c.sprouts[1]
    assert(o.row==20 and o.col==10)
    if mode=='occupied' then
      put(c,1,20,10)
      c.fields[1].cells[20][10]=cfg.SHAPES.Z.color
      a:step(.4)
      assert(c.fields[1].cells[20][10]==cfg.SHAPES.Z.color and not o.done)
    else
      a:step(.4)
      assert(#c.sprouts==0 and s.groups[1].lines==1 and s.groups[1].skill.charge==0)
    end
  end
end
-- 爆心和八邻格的碎片在落地时再次查碰撞、盾和最后一格。两盘方向都测。
for _,mode in ipairs{'safe','stack','shield','active','full','away','ceiling','lastHole'} do
  local a,s,c=start()
  local b=c.boards[2]
  if mode=='full' then
    for x=1,10 do put(c,1,19,x);put(c,1,20,x) end
    E.put(c,1,20,5,T)
    E.land(c,1,19,5,F,{x=5,y=19,cells={{1,1}}})
    local res=a._board.collapse(c.fields[1])
    E.clear(c,1,res.rows)
    assert(#c.shots==0 and res.cleared==2 and c.boards[1].cleared==2)
  else
    local from=mode=='away' and 2 or 1
    local to=3-from
    if mode=='away' then
      put(c,2,20,5,T);put(c,2,20,6);E.impact(c,2,5,F,22)
    else react(c,1,20,5,T,F) end
    local sh=c.shots[1].board==to and c.shots[1] or c.shots[2]
    assert(#c.shots==2 and sh.kind=='shard' and sh.fromBoard==from and sh.board==to)
    assert(c.fields[from].cells[sh.fromRow][sh.fromCol]==0 and not E.at(c.boards[from],sh.fromRow,sh.fromCol))
    local x=sh.col
    if mode=='stack' then put(c,2,20,x) end
    if mode=='shield' then b.shield=50 end
    if mode=='active' then piece(a,2,'O',x,19,0) end
    if mode=='ceiling' then put(c,2,5,x) end
    if mode=='lastHole' then for j=1,10 do if j~=x then put(c,2,20,j) end end end
    E.tick(c,.5);assert(#c.shots==2)
    E.tick(c,.02);assert(#c.shots==0)
    if mode=='shield' then assert(b.shield==34) end
    local stack=c.fields[to].cells
    if mode=='stack' then assert(stack[19][x]==cfg.SHAPES.S.color)
    elseif mode=='safe' or mode=='away' then assert(stack[20][x]==cfg.SHAPES.S.color)
    else assert(stack[20][x]==0 and stack[4][x]==0) end
  end
end
-- 倒 T 只有爆心一圈内的格子可以飞出，外侧顶面保持不动。
do
  local a,s,c=start()
  put(c,1,19,4,F)
  piece(a,1,'T',3,1,2)
  a:step(0,{{player=1,action='hard'}})
  assert(#c.shots==2 and c.fields[1].cells[19][4]==0)
  for _,o in ipairs(c.shots) do assert(o.kind=='shard' and (o.fromRow==18 or o.fromRow==19) and math.abs(o.fromCol-4)<=1) end
  assert(c.fields[1].cells[17][4]~=0 and c.fields[1].cells[18][4]==0)
  a:step(.52)
  assert(c.fields[2].cells[20][5]==cfg.SHAPES.T.color)
end
-- 冰晶露在顶面，激化印和原核跟随形成它的四个实体。
for _,mode in ipairs{'frozen','quick','core'} do
  local a,s,c=start()
  local orig=mode=='frozen' and W or mode=='quick' and D or W
  local name=mode=='frozen' and 'I' or mode=='quick' and 'T' or 'S'
  local p=piece(a,1,name,4,1,2)
  local x=p.x+p.cells[1][2]-1
  put(c,1,20,x,orig)
  a:step(0,{{player=1,action='hard'}})
  local m
  for _,v in ipairs(c.boards[1].marks) do
    if v.col==x and (not m or v.row<m.row) then m=v end
  end
  if mode~='frozen' then
    assert(#c.boards[1].marks==4 and m.area)
    for _,v in ipairs(c.boards[1].marks) do assert(v.area==m.area) end
  end
  assert(m and m.col==x and m.row<20 and (m.state or (m.quick and 'quick'))==mode)
  for r=1,m.row-1 do assert(c.fields[1].cells[r][x]==0) end
  assert(not E.at(c.boards[1],20,x))
end
do
  local a,s,c=start()
  local g=s.groups[2]
  local y=g.piece.y
  for x=1,9 do put(c,2,20,x) end
  react(c,1,20,7,W,I);a:setCharge(2,40)
  a:step(0,{{player=2,action='skill'}})
  run(a,39+24)
  assert(c.boards[2].chill>0 and g.lines==1 and g.piece.y==y,'frozen piece moved with seed clear')
end
-- 按开局最大共盘组数缩放，双方相同。防护先抵消原值，不能影响触顶。
for n=1,4 do
  local players={}
  for i=1,({1,2,3,8})[n] do players[i]=i end
  local a,s,c=start{id=1,round=1,mode=0,host=1,players=players,stage='RUN'}
  assert(#s.boards[1].groupIds==n)
  local scale=3/(n+2)
  for bi=1,2 do
    local b=c.boards[bi]
    E.impact(c,bi,3,F,36)
    local hit=math.floor(14*scale+.5)
    assert(b.hp==1000-hit and fx(c,'hit')[bi].amount==hit)
    b.shield=60
    assert(E.rescue(c,bi) and b.shield==60 and b.hp==1000-hit-math.floor(350*scale+.5))
  end
end
print('element_tactics: cadence, active/pending enemy freeze, AI, diminishing freeze, shatter, charge, fire, swirl, five bloom paths and eight shard cases OK')
