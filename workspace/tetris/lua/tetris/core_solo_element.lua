-- 单机继续复用 core_state 的输入、连消、成就及纳西妲接管。只共用战斗规则。
local M={}
local function rowsBefore(removed)
  -- core_board 从下往上边移边记，第二个 20 对应原 19。还原压行前的升序行号。
  local rows={}
  for i=#removed,1,-1 do rows[#rows+1]=removed[i]-i+1 end
  return rows
end
M.rowsBefore=rowsBefore
function M.new(games,load,cfg,pieces,goal,seed)
  local E,B=load('core_element'),load('core_burst')
  local AB=load('core_arena_board').new{pieces=pieces,boardModule=load('core_board'),
    garbageColor=cfg.COL_GRAY,rows=cfg.ROWS}
  local fields={}
  for i,s in ipairs(games) do
    local f=AB.newBoard{index=i,cols=#s.board[1],rows=#s.board}
    f.cells=s.board
    fields[i]=f
  end
  local c=E.new(fields,{practice=not games[2],goal=goal})
  local self={state=c,remaining=games[2] and load('core_room').PACE.TIMED or nil}
  local function bind()
    for i,s in ipairs(games) do
      local f=fields[i]
      f.cells=s.board
      f.pieces[i]=s.piece
    end
  end
  function self.report(log,final)
    E.report(c,log,c.practice and 'practice' or 'ai',final)
  end
  function self.release()
    for _,s in ipairs(games) do
      s.elementFight=nil; s.elementSide=nil; s.entry=nil
      s.nextAura,s.outAura,s.heldPiece,s.heldPiece2=nil,nil,nil,nil
    end
  end
  function self.frozen(s)
    return (c.boards[s.elementSide].chill or 0)>0
  end
  function self.rescue(s)
    bind()
    return E.rescue(c,s.elementSide)
  end
  function self.born(s,held)
    local p=s.piece
    local restored=held and s.outAura
    if not restored then
      p.aura=s.nextAura or E.draw(s,p.name)
      s.nextAura=E.draw(s,s.nextName)
    end
    s.outAura=nil
    bind()
    E.open(c,s.elementSide,p,s.elementSide,restored)
  end
  function self.land(s,p)
    bind()
    local first=p.cells[1]
    E.land(c,s.elementSide,p.y+first[1]-1,p.x+first[2]-1,E.ELEMENT[p.name],p,s.hardDrop,s.elementSide)
  end
  function self.clear(s,removed)
    E.clear(c,s.elementSide,rowsBefore(removed))
  end
  function self.cast(s,grass)
    if grass then B.cast(c,{id=s.elementSide,board=s.elementSide})
    else c.stop,c.caster=c.stopTotal,s.elementSide end
    for _,game in ipairs(games) do
      game.softHeld=nil
      if game.das then game.das.dir=0 end
    end
  end
  -- 技能和天赋对底部/顶部的直接改盘不等同主动消行，不为清空的格子发弹。
  function self.shift(s,dr)
    local b=c.boards[s.elementSide]
    E.moveBodies(b,{},dr,s.board)
    for i=#b.marks,1,-1 do
      local m=b.marks[i]
      m.row=m.row+dr
      if not s.board[m.row] or (s.board[m.row][m.col] or 0)==0 then table.remove(b.marks,i) end
    end
  end
  function self.tally()
    return E.stats(c,{games[1].lines,games[2] and games[2].lines or 0})
  end
  function self.tick(dt,clearFx,onSpawn,onEnergy)
    if self.remaining then dt=math.min(dt,self.remaining) end
    self.paused=c.stop>0
    if self.paused then
      c.stop=math.max(0,c.stop-dt)
      if c.stop<1e-7 then c.stop=0 end
      return
    end
    bind()
    E.tick(c,dt)
    if not E.loser(c) then
      B.seeds(c,dt,AB,E,pieces.colorOf('S'),function(bi,res)
        E.clear(c,bi,res.rows)
        local s,n=games[bi],res.cleared
        s.score=s.score+(cfg.NUM.SCORE[n] or 100*n)*s.level
        s.lines=s.lines+n
        s.level=math.min(cfg.NUM.LEVEL_CAP,1+s.lines//cfg.NUM.LEVEL_UP_LINES)
        if clearFx then clearFx(bi,n,res.rows) end
      end)
    end
    for i,s in ipairs(games) do
      local charge=E.drainEnergy(c,i)
      if onEnergy and charge>0 then onEnergy(i,charge) end
      if self.frozen(s) then
        s.softHeld=nil
        if s.das then s.das.dir=0 end
      elseif s.entry and not s.gameOver and not E.loser(c) then
        s.entry=s.entry-math.max(0,dt-(c.boards[i].paused or 0))
        if s.entry<=1e-7 then
          local events=s.core.spawn(s)
          if onSpawn then onSpawn(s,events) end
        end
      end
    end
    if c.practice and c.bonus and c.bonus>0 then
      games[1].score=games[1].score+c.bonus
      c.bonus=0
    end
    if self.remaining then
      self.remaining=math.max(0,self.remaining-dt)
      if self.remaining==0 then E.flush(c) end
    end
    local lost=E.loser(c)
    if lost then return lost end
    if self.remaining==0 then
      local winner=E.winner(c,{games[1].lines,games[2].lines})
      return winner and 3-winner or 0
    end
  end
  for i,s in ipairs(games) do
    s.elementSide=i; s.elementFight=self; s.entry=nil
    s.auraSeed=((seed or 20261023)+7919*i)%2147483646+1
    s.nextAura,s.outAura,s.heldPiece,s.heldPiece2,s.drawn=nil,nil,nil,nil,0
    if s.piece then self.born(s) end
  end
  bind()
  return self
end
return M
