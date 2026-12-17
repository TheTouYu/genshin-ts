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
  for _,a in ipairs{'left','right','rot','soft','hold','hard','skill'} do
    assert(s:input(a),a)
    local ok,why=s:input(a=='rot' and 'rotate' or a)
    assert(not ok and why=='cooldown',a..' duplicated '..tostring(why))
  end
  assert(s:input('leftUp'));assert(s:input('leftUp'))
  now=now+.199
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
print('four-minute clocks, host/mirror 7 independent cooldowns, releases, reset, AI spacing '..actions..' passed')
