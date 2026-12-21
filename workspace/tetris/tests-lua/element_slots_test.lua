local function mod(n) return require("lua.tetris."..n) end
local cfg,E=mod('config'),mod('core_element')
local B=mod("core_burst")
local S={pieces=mod('core_pieces').new{shapes=cfg.SHAPES,cols=cfg.COLS},boardModule=mod('core_board'),
    arenaBoard=mod('core_arena_board'),rngModule=mod('core_rng'),skill=mod('core_mp_skill'),
    num=cfg.NUM,bag=cfg.BAG,garbageColor=cfg.COL_GRAY,combat=E,burst=B}

local sync={new=function(o)
 o.elementWire=mod("core_element_wire")
 return mod("scr_arena").new(o)
end}
local Relay=assert(loadfile("tests-lua/sync_relay.lua"))(sync,mod('core_arena_wire'),cfg,mod('core_arena'),function() return S end,{fullMaxPerTick=0})
local R=Relay.new{members={1,2,3}}
R:makeAll()
assert(R:open{id=1,mode=1,host=1,players={1,2},stage="RUN",matchSeconds=0})
R:addSpectator(3)
R:frames(20)
local client=R.clients[2].sync
local function group(i)
 return R.clients[i].sync:getSnapshot().groups[2]
end
local function act(k,n)
 if k then assert(client:input(k)) end
 R:frames(n or 14)
 local g=group(1)
 for i=1,3 do
  local x=group(i)
  for _,field in ipairs{'holdName','hold2Name','holdPollution','hold2Pollution','holdAura','hold2Aura'} do
   assert((g[field] or 0)==(x[field] or 0),field..':'..i)
  end
 end
end
act('hold')
assert(group(1).holdName=='T' and group(1).hold2Name==nil)
act('hard',55)
act('hold')
assert(group(1).hold2Name=='O')
act('hard',55)
act('hold2')
assert(group(1).holdName=='T' and group(1).hold2Name=='J' and group(1).piece.name=='O')
act('hard',55)
act('hold')
assert(group(1).hold2Name=='J' and group(1).piece.name=='T')

-- Third hand is chased in this deathmatch. Test swaps before and after contact.
for _,early in ipairs{false,true} do
 local a=mod('core_arena').new(S)
 assert(a:begin{id=1,round=1,host=1,mode=1,stage="RUN",players={1,5},matchSeconds=0,goal=1})
 local g=a._active.groups[2]
 local function frames(n) for i=1,n do a:step(1/30) end end
 local function act(k) assert(a:input(5,k));frames(2) end
 act('hold')
 act('hard');frames(28)
 act('hard');frames(28)
 assert(g.tracker and g.tracker.pair)
 if early then act('hold') end
 frames(58)
 assert(not g.tracker and #g.piece.cells==6)
 if not early then
  act('rot');act('hold')
  assert(#g.heldPiece2.cells==6 and #g.piece.cells==4)
  act('hard');frames(28)
  act('hold2')
  assert(#g.piece.cells==6 and g.piece.name=='S')
 end
end
print('two slots mirrored across host, guest, spectator. Double abyss preserved before/after attachment')
