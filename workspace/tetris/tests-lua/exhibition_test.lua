-- Two independent board states, one bounded sound channel and no progress writes.
local function mod(name) return dofile('lua/tetris/'..name..'.lua') end
local events={}
local D=mod('core_exhibition').new(mod,mod('config'),function(kind,n)
  events[kind]=(events[kind] or 0)+1
  if kind=='clear' then assert(n>=1 and n<=4) end
end)
local frames,seen={},{}
for _=1,1800 do
  D.tick(1/30)
  assert(D[1].cells~=D[2].cells)
  for i=1,2 do
    local s=D[i]
    frames[s.stage]=true
    for _,e in ipairs(D.combat.fx) do
      if e.kind=='shot' and e.gift then frames.flight=true end
      if e.kind=='reaction' then seen[e.label]=true end
    end
    if s.piece then assert(s.piece.aura and s.piece.birth) end
    if s.trail then frames.trail=true end
    assert(#s.cells==20 and #s.cells[1]==10)
    assert(D.received[i]<=D.sent[3-i])
  end
end
for i=1,2 do
  assert(D.locks[i]>20 and D.lines[i]>0 and D.sent[i]>0 and D.received[i]>0)
end
for _,k in ipairs{'rotate','move','lock','clear','garbageSend','garbageRecv'} do assert(events[k],k) end
for _,k in ipairs{'aim','drop','lock','flash','spawn','flight','trail'} do assert(frames[k],k) end
assert(seen['融化'] and seen['感电'] and seen['蒸发'])
local round=D.round
local s=D[1]
D.combat.boards[1].hp=0
D.tick(.05)
assert(s.lost and D.restart and events.over)
for _=1,36 do D.tick(1/30) end
assert(D.round==round+1 and D[1]~=s and not D.restart and D[1].piece and D[2].piece)
print('exhibition locks '..table.concat(D.locks,'/')..', sent '..table.concat(D.sent,'/')..', restart OK')
