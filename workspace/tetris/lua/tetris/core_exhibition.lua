-- Title exhibition. Both sides play on isolated boards, even while a room is joining.
-- No player progress, room packets, wall clock timers or global random state.
local M={}
function M.new(load,cfg,sound)
  local B=load('core_board').new{rows=20,cols=10}
  local E,burst=load('core_element'),load('core_burst')
  local AB=load('core_arena_board').new{boardModule=load('core_board'),rows=20,garbageColor=cfg.COL_GRAY,
    pieces=load('core_pieces').new{shapes=cfg.SHAPES,cols=10}}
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
    local first=name~=nil
    name=name or draw(s)
    local tpl=cfg.SHAPES[name]
    local piece={cells=tpl.cells,n=tpl.n,x=(10-tpl.n)//2+1,y=1,color=tpl.color}
    if B.collides(s.cells,piece.cells,piece.x,1) then return false end
    local best=plan.bestPlacement(s.cells,nil,piece)
    if not best or best.reset then return false end
    piece.name=name
    piece.aura=first and E.ELEMENT[name] or E.draw(s,name)
    s.field.pieces[s.index]=piece
    E.open(D.combat,s.index,piece,s.index)
    s.piece,s.rot,s.x=piece,best.rot,best.x
    s.stage,s.delay='aim',.23
    return true
  end
  local function reset()
    D.revision=D.revision+1
    D.round=D.round+1
    D.restart=nil
    local fields={}
    for i=1,2 do fields[i]=AB.newBoard{index=i,cols=10,rows=20,groupIds={i}} end
    D.combat=E.new(fields)
    for i=1,2 do
      local s={index=i,field=fields[i],cells=fields[i].cells,bag={},auraSeed=7951+i*601}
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
        -- 第一手把冰对准火，随后四消只把仍有附着的格子送过去。
        s.cells[17][5]=cfg.SHAPES.Z.color
        E.put(D.combat,i,17,5,2,E.NUM.life)
        E.put(D.combat,i,20,2,5,E.NUM.life)
        s.rot,s.x,s.piece.x=0,4,4
      else
        s.cells[19][4]=cfg.SHAPES.J.color
        E.put(D.combat,i,19,4,6,E.NUM.life)
        E.put(D.combat,i,19,8,4,E.NUM.life)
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
    if s.piece and D.combat.boards[i].chill>0 then return end
    if s.stage=='spawn' then
      for _,e in ipairs(D.combat.fx) do
        if e.board==i and e.kind=='reaction' and e.age<.92 then return end
      end
    end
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
        -- The flash is a snapshot. The AI and all incoming gifts already see the collapsed board.
        local result=AB.settleLock(s.field,i,function()
          E.land(D.combat,i,nil,nil,E.ELEMENT[p.name],p,true,i)
          local before={}
          for r,row in ipairs(s.cells) do before[r]={table.unpack(row)} end
          s.flash=before
        end)
        s.rows=result.rows
        E.clear(D.combat,i,s.rows)
        if #s.rows==0 then s.flash=nil end
        D.lines[i]=D.lines[i]+result.cleared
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
      s.flash=nil
      s.stage,s.delay='spawn',.15
    elseif not spawn(s) then finish(s) end
  end
  function D.tick(dt)
    D.t=D.t+math.min(dt,.1)
    cue,priority,value=nil,0,nil
    if D.restart then
      if D.t>=D.restart then reset() end
    else
      local c=D.combat
      local last=c.serial
      local delta=math.min(dt,.1)
      local moving=#c.fx>0
      for _,e in ipairs(c.shots) do
        if e.kind=='shot' and e.due<=c.clock+delta+1e-7 then
          D.received[e.board]=D.received[e.board]+1
          play('garbageRecv',4)
        end
      end
      E.tick(c,delta)
      if #c.sprouts>0 then
        burst.seeds(c,delta,AB,E,cfg.SHAPES.S.color,function(bi,res)
          E.clear(c,bi,res.rows)
          D.lines[bi]=D.lines[bi]+res.cleared
        end)
      end
      for i=1,2 do
        if not D.restart then step(i,delta) end
      end
      for _,e in ipairs(c.fx) do
        if e.id>last and e.kind=='shot' then
          D.sent[e.fromBoard]=D.sent[e.fromBoard]+1
          play('garbageSend',5)
        end
      end
      if moving and (#c.fx==0 or math.floor(D.t*15)~=math.floor((D.t-delta)*15)) then
        D.revision=D.revision+1
      end
      local dead=E.loser(c)
      if dead and not D.restart then finish(D[dead==2 and 2 or 1]) end
    end
    if cue and sound then sound(cue,value) end
    if D[1].stage=='flash' or D[2].stage=='flash' or D.restart then
      D.revision=D.revision+1
    end
  end
  reset()
  return D
end
return M
