-- 只放慢重力与 AI，真实引擎跨过限时边界，随后用硬降触发顶死。
local function loadMod(name) return dofile('lua/tetris/' .. name .. '.lua') end
local cfg = loadMod('config')
local engine = loadMod('core_arena')
local wire = loadMod('core_arena_wire').new { config = cfg }
local num = setmetatable({ SPEED = { 60000 } }, { __index = cfg.NUM })
for mode = 0, 1 do
  for _, endless in ipairs({false, true}) do
    local a = engine.new { pieces = loadMod('core_pieces').new { shapes = cfg.SHAPES, cols = cfg.COLS },
      boardModule = loadMod('core_board'), arenaBoard = loadMod('core_arena_board'),
      rngModule = loadMod('core_rng'), skill = loadMod('core_mp_skill'), num = num,
      garbageColor = cfg.COL_GRAY, seed = 693, aiDelay = 1000 }
    assert(a:begin { id = 1, round = 1, mode = mode, host = 1, players = {1, 5},
      stage = 'RUN', matchSeconds = endless and 0 or nil })
    for i = 1, 239 do assert(a:step(1)) end
    assert(not a:snapshot().result)
    assert(a:step(1))
    if endless then
      for i = 241, 360 do assert(a:step(1)) end
      assert(a:snapshot().clock.limit == 0 and not a:snapshot().result)
      for i = 1, 30 do
        assert(a:input(1, 'hard')); assert(a:step(0.1))
        if a:snapshot().result then break end
      end
      local r = assert(a:snapshot().result)
      assert(r.reason == 'topout' and r.winner == 2 and r.at > 360)
    else
      local r = assert(a:snapshot().result)
      assert(r.reason == 'time' and r.at == 240)
    end
  end
end
for _, v in ipairs({ {0,0}, {1048575,1023}, {1048576,1024}, {2356009,5206}, {134217727,32767} }) do
  local words = {wire.packGroup {score=v[1], lines=v[2], skillLeft=4.5, skillDuration=20}}
  for _, word in ipairs(words) do assert(word >= 0 and word < (1 << 30)) end
  local g = wire.unpackGroup(table.unpack(words))
  assert(g.score == v[1] and g.lines == v[2] and g.skillLeft == 4.5 and g.skillDuration == 20)
  local r = { at = 3600.5, winner = 1, reason = 'topout', score1 = v[1], score2 = 2314179 }
  local e = wire.unpackEnd(wire.packEnd(r, {lines1 = v[2], lines2 = 4711}))
  assert(e.lines1 == v[2] and e.lines2 == 4711)
  for _, t in ipairs({ e, wire.unpackSettle(wire.packSettle(r)) }) do
    assert(t.at == r.at and t.score1 == r.score1 and t.score2 == r.score2)
  end
end
print('coop/pvp: 240s time, 360s+ topout; long GROUP/END/SETTLE passed')
