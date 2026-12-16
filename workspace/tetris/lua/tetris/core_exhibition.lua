-- Title exhibition. Both sides play on isolated boards, even while a room is joining.
-- No player progress, room packets, wall clock timers or global random state.
local M={}
function M.new(load,cfg,sound)
  local B=load('core_board').new{rows=20,cols=10}
  local ai=load('core_ai')
  local plan=ai.new{rows=20,cols=10,num=cfg.NUM,shapes=cfg.SHAPES}
  local D={t=0,revision=0,round=0,locks={0,0},lines={0,0},sent={0,0},received={0,0}}
  local seed=27671
  local function random(n)
    seed=seed*48271%2147483647
    return seed%n+1
  end
  local function draw(s)
    if #s.bag==0 then
      for i,v in ipairs(cfg.BAG) do s.bag[i]=v end
    end
    return table.remove(s.bag,random(#s.bag))
  end
  local function spawn(s,name)
    local tpl=cfg.SHAPES[name or draw(s)]
    local piece={cells=tpl.cells,n=tpl.n,x=(10-tpl.n)//2+1,y=1,color=tpl.color}
    if B.collides(s.cells,piece.cells,piece.x,1) then return false end
    local best=plan.bestPlacement(s.cells,nil,piece)
    if not best or best.reset then return false end
    s.piece,s.rot,s.x=piece,best.rot,best.x
    s.stage,s.delay='aim',.23
    return true
  end
  local function reset()
    D.revision=D.revision+1
    D.round=D.round+1
    D.restart=nil
    for i=1,2 do
      local s={cells=B.newBoard(),bag={},pending=0}
      D[i]=s
      for r=17,20 do
        for c=1,10 do
          local gap=i==1 and c==6 or i==2 and (c==5 or (r<19 and (c==4 or c==6)))
          if not gap and (r>=19 or i==1 or c%3~=0) then
            s.cells[r][c]=cfg.QUICK.colors[1+(c//2+r//2+i*2)%7]
          end
        end
      end
      spawn(s,i==1 and 'I' or 'T')
      s.piece.y=i==1 and 6 or 7
      if i==1 then
        s.piece.cells=ai.rot(s.piece.cells,4)
        s.piece.color=cfg.QUICK.colors[1]
        s.rot,s.x,s.piece.x=0,4,4
      end
      s.delay=.56+i*.32
    end
  end
  local cue,priority,value
  local function play(k,p,n)
    if p>priority then cue,priority,value=k,p,n end
  end
  local function finish(s)
    D.restart=D.t+1.1
    s.lost=true
    play('over',8)
  end
  local function step(i,dt)
    local s=D[i]
    s.delay=s.delay-dt
    if s.delay>0 then return end
    D.revision=D.revision+1
    local p=s.piece
    if s.stage=='aim' then
      local cs,x=p.cells,p.x
      if s.rot>0 then
        cs=ai.rot(cs,p.n)
        s.rot=s.rot-1
        play('rotate',2)
      elseif p.x~=s.x then
        x=x+(p.x<s.x and 1 or -1)
        play('move',1)
      else
        s.stage,s.delay='drop',.12
        return
      end
      if not B.collides(s.cells,cs,x,p.y) then
        p.cells,p.x=cs,x
        if not B.collides(s.cells,cs,x,p.y+1) then p.y=p.y+1 end
      else s.stage='drop' end
      s.delay=.105
    elseif s.stage=='drop' then
      local d=B.dropRows(s.cells,p.cells,p.x,p.y)
      if d>0 then
        s.trail=math.min(d,math.min(5,1+(p.y//3)))
        p.y=p.y+s.trail
        s.delay=.059
      else
        s.trail=nil
        B.lock(s.cells,p.cells,p.x,p.y,p.color)
        s.rows={}
        for r=1,20 do
          local full=true
          for c=1,10 do if s.cells[r][c]==0 then full=false break end end
          if full then s.rows[#s.rows+1]=r end
        end
        D.locks[i]=D.locks[i]+1
        s.piece,s.stage,s.delay=nil,'lock',.13
        s.landed=p
        play('lock',3)
      end
    elseif s.stage=='lock' then
      s.landed=nil
      if #s.rows>0 then
        s.stage,s.delay='flash',.24
        play('clear',6,#s.rows)
      else s.stage,s.delay='spawn',.085 end
    elseif s.stage=='flash' then
      local n=B.clearRows(s.cells)
      D.lines[i]=D.lines[i]+n
      local power=({0,1,2,4})[n] or 0
      local blocked=math.min(s.pending,power)
      s.pending,power=s.pending-blocked,power-blocked
      if power>0 then
        s.flight={start=D.t,n=power}
        D.sent[i]=D.sent[i]+power
        play('garbageSend',5)
      end
      s.stage,s.delay='spawn',.15
    elseif s.pending>0 then
      local n=s.pending
      for r=1,n do for col=1,10 do
        if s.cells[r][col]~=0 then finish(s) return end
      end end
      local hole=random(10)
      B.addGarbage(s.cells,n,function() return hole end,cfg.COL_GRAY)
      D.received[i]=D.received[i]+n
      s.pending,s.delay=0,.24
      play('garbageRecv',4)
    elseif not spawn(s) then finish(s) end
  end
  function D.tick(dt)
    D.t=D.t+math.min(dt,.1)
    cue,priority,value=nil,0,nil
    if D.restart then
      if D.t>=D.restart then reset() end
    else
      for i=1,2 do
        local f=D[i].flight
        if f and D.t>=f.start+.43 then
          D[3-i].pending=D[3-i].pending+f.n
          D[i].flight=nil
        end
        if not D.restart then step(i,math.min(dt,.1)) end
      end
    end
    if cue and sound then sound(cue,value) end
    if D[1].flight or D[2].flight or D[1].stage=='flash' or D[2].stage=='flash' or D.restart then
      D.revision=D.revision+1
    end
  end
  reset()
  return D
end
return M
