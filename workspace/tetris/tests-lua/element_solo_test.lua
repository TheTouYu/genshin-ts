local function load(n) return dofile('lua/tetris/'..n..'.lua') end
local M,E=load('core_solo_element'),load('core_element')
local C=load('config')
local P=load('core_pieces').new{cols=10,shapes=C.SHAPES}
local B=load('core_board').new{cols=10,rows=20}
local function game()
  local R=load('core_rng').new{bag=C.BAG,seed=1838}
  local state=load('core_state').new{pieces=P,board=B,rng=R,num=C.NUM,cols=10,rows=20}
  local s=state.newGame()
  s.core=state
  return s
end
-- 五种限时目标只看一项。分数不破平，提前归零不能凭领先的目标翻盘。
for goal=1,5 do
  for _,mode in ipairs{'decide','tie','ko'} do
    local games={game(),game()}
    local s=M.new(games,load,C,P,goal)
    local a,b=s.state.boards[1],s.state.boards[2]
    games[1].score=2000;games[2].score=50
    a.hp,b.hp=420,680
    games[1].lines,games[2].lines=24,15
    a.control,b.control=5,3
    a.damage,b.damage=320,580
    a.healing,b.healing=26,16
    if mode=='tie' then
      if goal==1 then b.hp=a.hp
      elseif goal==2 then games[2].lines=24
      elseif goal==3 then b.control=5
      elseif goal==4 then b.damage=320
      else b.healing=26 end
    elseif mode=='ko' then a.hp=0 end
    s.remaining=.05
    local lost=s.tick(.07)
    assert(lost==(mode=='ko' and 1 or mode=='tie' and 0 or ({1,2,2,1,2})[goal]))
    assert(s.tally()[1][2]==24)
    s.release()
  end
end
-- 穷举四行及以内的所有原始行组合。主机和单机的压行返回值语义不同。
local cases=0
local function explore(rows,from)
  if #rows>0 then
    local b=B.newBoard()
    for _,r in ipairs(rows) do for x=1,10 do b[r][x]=1 end end
    local n,removed=B.clearRows(b)
    local got=M.rowsBefore(removed)
    assert(n==#rows and table.concat(rows,',')==table.concat(got,','))
    cases=cases+1
  end
  if #rows<4 then for i=from,20 do rows[#rows+1]=i;explore(rows,i+1);table.remove(rows) end end
end
explore({},1);assert(cases==6195)
local function place(s,name,x)
  s.piece={name=name,n=P.nOf(name),x=x,y=1,cells=P.cellsOf(name),color=P.colorOf(name)}
end
for players=1,2 do
  local games={game()}
  if players==2 then games[2]=game() end
  local s=games[1]
  local m=M.new(games,load,C,P)
  local c=m.state
  for i=1,10 do if i<4 or i>7 then s.board[20][i]=C.SHAPES.J.color end end
  place(s,'I',4)
  if players==2 then
    games[2].board[20][4]=C.SHAPES.Z.color
    E.put(c,2,20,4,2)
  end
  s.core.hardDrop(s)
  assert(#c.shots==1 and s.lines==1)
  local score=s.score
  m.cast(s,true);m.tick(.65)
  assert(c.clock==0 and m.paused and m.state.stop==0)
  m.tick(.4)
  if players==1 then assert(s.score==score+12 and not m.remaining)
  else
    assert(c.boards[2].hp==966 and c.boards[2].marks[1].left==17.8)
    assert(m.remaining==239.6)
  end
  for j=1,2 do
    for y=1,2 do for i=1,10 do s.board[y][i]=C.SHAPES.S.color end end
    s.core.spawn(s,'I',4)
    assert(not s.gameOver and c.boards[1].hp==1000-350*j and s.board[1][1]==0)
  end
  m.release();assert(not s.elementFight and not s.elementSide)
end
print('solo_element: 6195 row combinations, real single lock, score, damage, pause and rescue OK')
