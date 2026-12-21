-- Independent actions share a clock across touch, key and held input. Release never waits.
local function mod(n) return dofile('lua/tetris/'..n..'.lua') end
local cfg=mod('config')
local wire=mod('core_arena_wire').new{config=cfg}
assert(mod('core_room').PACE.TIMED==240,'coop and versus must use four minutes')
for _,limit in ipairs{0,180,204.7,204.8,239.9,240,409.5} do
  for _,left in ipairs{0,limit/2,limit} do
    local c=wire.unpackClockSub(wire.packClockSub(left,limit))
    local h=wire.unpackFullHeader(wire.packFullHeader(16,10,20,20,left,limit))
    for _,t in ipairs{c,h.clock} do
      assert(t.limit==limit and math.abs(t.left-left)<.051,'clock overflow '..limit)
    end
  end
end
local function spec()
  return {pieces=mod('core_pieces').new{shapes=cfg.SHAPES,cols=10},boardModule=mod('core_board'),
    arenaBoard=mod('core_arena_board'),rngModule=mod('core_rng'),skill=mod('core_mp_skill'),
    num=cfg.NUM,bag=cfg.BAG,garbageColor=cfg.COL_GRAY,aiDelay=0,seed=342}
end
local now=1
for _,id in ipairs{1,2} do
  local s=mod('scr_arena').new{selfId=id,config=cfg,wire=wire,arena=mod('core_arena'),
    arenaSpec=spec(),now=function()return now end,send=function()return true end}
  local match={id=1,round=1,stage='RUN',players={1,2},mode=1,host=1}
  s:setMatch(match)
  for _,a in ipairs{'left','right','rot','soft','hold','hold2','hard','skill'} do
    assert(s:input(a),a)
    local ok,why=s:input(a=='rot' and 'rotate' or a)
    assert(not ok and why=='cooldown',a..' duplicated '..tostring(why))
  end
  assert(s:input('leftUp'));assert(s:input('leftUp'))
  now=now+.099
  assert(not s:input('soft') and not s:input('hard'))
  now=now+.001
  assert(s:input('soft') and not s:input('hard'))
  now=now+.020
  assert(s:input('hard') and not s:input('left'))
  now=now+.079
  assert(not s:input('left'))
  now=now+.001
  assert(s:input('left'))
  match.stage='SETTLE'
  assert(s:setMatch(match))
  match.round,match.stage=2,'RUN'
  assert(s:setMatch(match))
  assert(s:input('left'),'release and new rounds')
end
local a=mod('core_arena').new(spec())
assert(a:begin{mode=0,players={1,2},host=1,aiDelay=0,stage='RUN'})
local g=a._active.groups[2]
local elapsed,prior,actions=0,-1,0
for i=1,360 do
  local p=g.piece
  local x,r=p.x,p.rot
  local dt=i%37==0 and .28 or 1/60
  a:step(dt)
  elapsed=elapsed+dt
  if p~=g.piece or p.x~=x or p.rot~=r then
    assert(elapsed-prior>=.1-1e-7,'AI burst across frame or piece at '..i)
    actions,prior=actions+1,elapsed
  end
end
assert(actions>20)
-- 共盘分工、真实引擎分组、活动块，以及合作移动后的元素收益。
local E,Room,B=mod('core_element'),mod('core_room'),mod('core_burst')
for mode=0,1 do
  for n=mode==0 and 1 or 2,8 do
    local players={}
    for i=1,n do players[i]=i end
    local args=spec()
    args.combat,args.burst=E,B
    if mode==0 and n==2 then args.seed=20261214 end -- no birth reaction during the movement check
    local game=mod('core_arena').new(args)
    assert(game:begin{mode=mode,players=players,host=1,stage='RUN'})
    local live=game._active
    -- A birth reaction can freeze an opponent before their first piece.
    if live.combat.boards[2].chill>0 then
      assert(not live.groups[#live.groups].piece)
      for i=1,152 do game:step(1/30) end
    end
    local groups=Room.assignments(players,mode)
    assert(#groups.groups==#live.groups-(mode==0 and 1 or 0))
    for id,r in ipairs(groups.groups) do
      local g=live.groups[id]
      assert(g.team==r.team and g.piece and #g.players==#r.players)
      for j,p in ipairs(r.players) do
        assert(g.players[j]==p and live.playerGroup[p]==g.id)
        assert((groups.byPlayer[p].role~='action')==(p==g.rotationPlayer))
        assert((groups.byPlayer[p].role~='rotate')==(p==g.actionPlayer))
      end
    end
    for bi,field in ipairs(live.boards) do
      local cap=mode==1 and 2 or bi==1 and 4 or 1
      assert(#field.groupIds<=cap)
    end
    if n==2 and mode==0 then
      local b=live.boards[1]
      for i=1,2 do
        local p=game._board.makePiece('O',i==1 and 2 or 5,4,0)
        p.aura=i==1 and 3<<4 or 6
        b.pieces[i],live.groups[i].piece=p,p
        E.open(live.combat,1,p,i)
      end
      game:step(0,{{player=2,action='left'}})
      assert(live.combat.boards[2].chill==5 and live.combat.metrics[1].team==1)
    end
  end
end
local freq={}
for _,deep in ipairs{false,true} do
  local c=E.new({{cols=10},{cols=10}},{deathmatch=deep})
  local g={piece={},id=1,board=1}
  local chases,pairs=0,0
  for i=0,9999 do
    g.pieceCount=i
    B.chase(c,g,603)
    if g.tracker then
      chases=chases+1
      if g.tracker.pair then pairs=pairs+1 end
      B.detach(c,g)
    end
  end
  if deep then assert(chases>4000 and chases<4800 and pairs>800 and pairs<1300)
  else assert(chases>1300 and chases<2000 and pairs==0) end
  freq[deep and 2 or 1]=chases..'/'..pairs
end
print('party/air cooldown test, abyss per 10000 timed and deep (total/pair): '..table.concat(freq,' '))
print('four-minute clocks, host/mirror 8 independent cooldowns, releases, reset, AI spacing '..actions..' passed')
