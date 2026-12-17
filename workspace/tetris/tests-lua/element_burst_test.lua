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
local B=mod('core_burst')
local W=mod('core_arena_wire').new{config=cfg}
local function opts(n,sec,mode)
  local players={}
  for i=1,n do players[i]=i end
  return {id=1,round=1,host=1,players=players,stage='RUN',mode=mode or 1,matchSeconds=sec}
end
local function run(a,n) for j=1,n do a:step(1/60) end end
-- 全场冻结。暂停期不吃掉技能、计时、附着、AI 的间隔，也不补执行缓存输入。
do
  local a,s,c=start(opts(2,240,0))
  local g=s.groups[1]
  for r=17,20 do for x=1,9 do put(c,1,r,x) end end
  E.put(c,1,20,1,6)
  a:setCharge(1,40)
  local x=g.piece.x
  a:step(0,{{player=2,action='skill'},{player=1,action='left'}})
  assert(g.skill.left==10 and g.skill.cd==12 and g.skill.charge==0 and g.piece.x==x)
  assert(c.stop==.65 and c.caster==1 and #c.seeds==1)
  assert(s.boards[1].cells[20][1]~=0 and s.groups[2].aiT==0)
  local ok,reason=a:input(1,'left')
  assert(not ok and reason=='freeze')
  run(a,39)
  assert(c.stop==0 and s.clock.left==240 and s.elapsed==0 and g.skill.left==10)
  assert(c.boards[1].marks[1].left==36 and s.groups[2].aiT==0 and not s.result)
  -- 技能期行动手可转、旋转手可移动。
  a:step(0,{{player=1,action='rot'},{player=2,action='left'}})
  assert(g.piece.rot==1 and g.piece.x==x-1)
  run(a,70)
  assert(g.lines==3 and g.score==300 and g.skill.charge==0 and #c.seeds==0)
  assert(s.boards[1].cells[20][1]~=0 and s.boards[1].cells[19][1]==0)
  assert(c.boards[2].hp==940 and s.boards[2].garbage==0)
  assert(a:snapshot().groups[1].fullControl)
  run(a,550)
  assert(not a:snapshot().groups[1].fullControl)
end
-- 稀疏盘、最满行抢救、目的地被占、无格可填、充能、重复施放。
do
  local a,s,c=start()
  local g=s.groups[1]
  for r=18,20 do put(c,1,r,1) end
  put(c,1,18,2)
  a:setCharge(1,40); a:input(1,'skill'); a:step(0); a:step(.65); a:step(.01)
  local o=c.seeds[1]
  assert(o.row==18 and o.col==3)
  put(c,1,18,3); s.boards[1].cells[18][3]=cfg.SHAPES.I.color
  run(a,15)
  assert(s.boards[1].cells[18][3]==cfg.SHAPES.I.color and o.col==4)
  run(a,380)
  assert(g.lines==3 and #c.seeds==0)
  assert(g.skill.charge==0)
  -- 保持真空盘，排除 12 秒内已落下一块带来的真实充能与可补行。
  run(a,360)
  assert(a:setBoardCells(1,s.boards[1].B.newBoard()))
  piece(a,1,'I',4,1,0); g.ldT=-1
  a:setCharge(1,40); a:input(1,'skill'); a:step(0); assert(c.stop>0)
  a:step(.65); run(a,430)
  assert(#c.seeds==0 and g.lines==3 and g.skill.charge==0)
end
do
  local a,s,c=start()
  a:input(1,'hard');a:step(0)
  assert(s.groups[1].skill.charge==2)
end
-- 同盘两组各发一轮，目标不得撞车，也不得抹掉活动块。
do
  local a,s,c=start(opts(8,240))
  for y=15,20 do for x=1,10 do put(c,1,y,x) end end
  for i=1,2 do a:setCharge(i,40);a:input(i*2,'skill');a:step(0);a:step(.65) end
  a:step(.02)
  assert(#c.seeds==2 and c.seeds[1].col~=c.seeds[2].col)
  run(a,220)
  assert(s.groups[1].lines+s.groups[2].lines>=3 and s.groups[1].lines+s.groups[2].lines<=6)
  for _,g in ipairs(s.groups) do
    local p=g.piece
    assert(not a._board.collidesStack(s.boards[g.board],p.cells,p.x,p.y))
  end
end
-- 追上后是可转可移可落定的第五格。七形四向、两侧来袭，连同投影和镜像编码一起核对。
local n=0
for name in pairs(cfg.SHAPES) do for rot=0,3 do for side=1,2 do
  local a,s,c=start(opts(2,0))
  local g=s.groups[1]
  local p=piece(a,1,name,4,5,rot)
  g.pieceCount=2; B.chase(c,g,1)
  local t=g.tracker; t.col=side==1 and 1 or 10;t.row=5
  assert(#c.pursuit==1); B.attach(c,g,a._board)
  assert(#p.cells==5 and #c.pursuit==0)
  for i=1,4 do
    local snap=a:snapshot().groups[1]
    assert(#snap.ghost.cells==5)
    local w=W.packPiece(snap.piece)
    local r=W.unpackPiece(w,{xShift=W.pieceXShift(snap.piece)})
    assert(#r.cells==5 and w<2^30)
    for j,v in ipairs(r.cells) do assert(v.row==snap.piece.cells[j].row and v.col==snap.piece.cells[j].col) end
    assert(a._board.rotate(s.boards[1],1,1)); n=n+1
  end
  local fifth=a:snapshot().groups[1].ghost.cells[5]
  a:input(1,'hard');a:step(0)
  assert(s.boards[1].cells[fifth.row][fifth.col]==cfg.COL_GRAY)
end end end
assert(n==224)
do
  local a,s,c=start(opts(2,0))
  local g=s.groups[1]
  run(a,43); assert(g.piece.y==1); run(a,1); assert(g.piece.y==2 and s.clock.limit==0)
  for i=1,2 do
    a:input(1,'hard');a:step(0)
    assert(not g.piece and g.entry==.8)
    run(a,47); assert(not g.piece); run(a,1); assert(g.piece)
  end
  assert(g.tracker and #c.pursuit>=1)
  a:input(1,'hold');a:step(0);assert(g.tracker)
  a:input(1,'left'); a:input(1,'rot'); a:step(0)
  run(a,90);assert(not g.tracker and #g.piece.cells==5)
  a:input(1,'hard');a:step(0)
  local total=0
  for _,row in ipairs(s.boards[1].cells) do
    for _,v in ipairs(row) do if v==cfg.COL_GRAY then total=total+1 end end
  end
  assert(total>=1)
  run(a,48);g.pieceCount=8;B.chase(c,g,2)
  assert(g.tracker);a:input(1,'hard');a:step(0)
  local count=0
  for _,row in ipairs(s.boards[1].cells) do
    for _,v in ipairs(row) do if v==cfg.COL_GRAY then count=count+1 end end
  end
  assert(count>total,'immediate hard drop cannot dodge')
end
do
  local a,s,c=start(opts(8,240,0))
  assert(a:input(1,'hard'));a:step(0)
  assert(s.groups[1].skill.charge==3 and s.groups[2].skill.charge==0)
end
do
  local a,s,c=start(opts(2,0))
  local g=s.groups[1]
  piece(a,1,'O',4,19)
  for _,x in ipairs{3,6} do put(c,1,19,x);put(c,1,20,x) end
  put(c,1,18,4);put(c,1,18,5)
  g.pieceCount=2;B.chase(c,g,234)
  assert(g.tracker and not B.attach(c,g,a._board))
  g.tracker.row,g.tracker.col=19,9
  assert(a:input(1,'hard'));a:step(0)
  assert(not g.carry and s.boards[1].cells[19][5]==cfg.COL_GRAY)
  assert(s.boards[1].cells[19][6]==cfg.SHAPES.S.color and E.at(c.boards[1],19,4))
end
do
  local a,s,c=start(opts(2,240))
  for i=1,2 do
    c.boards[i].hp=1
    c.shots[i]={board=i,col=1,el=2,left=7,due=.1}
  end
  a:step(.1)
  assert(s.result and s.result.draw and not s.result.winner and s.result.reason=='draw')
end
print('element_burst: freeze, 3-line assistance, 2-group safety, hold, hard and 224 fifth-cell rotations OK')
