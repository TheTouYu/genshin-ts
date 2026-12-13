--[[
tests-lua/mp_capacity_test.lua — capacity boundary through the existing controllers
Run: node qxqy/run-l0.mjs mp_capacity

This is an executable local model check. It drives the real scr_lobby controllers
against mp_server_model, then hands decoded server frames to real scr_mp instances.
The configured capacity remains one cooperative pair. Eight-client coverage proves
that the other six clients remain spectators, not that four pairs work end to end.
]]
local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local VIEW = load('lua/tetris/view_lobby.lua')
local LOBBY = load('lua/tetris/scr_lobby.lua')
local SEAT = load('lua/tetris/core_seatwire.lua')
local SRV = load('tests-lua/mp_server_model.lua')
local WIRE = load('lua/tetris/core_mp.lua')
local MP = load('lua/tetris/scr_mp.lua')

local pass, fail = 0, 0
local function ok(cond, label, detail)
  if cond then pass = pass + 1
  else
    fail = fail + 1
    print('FAIL ' .. label .. (detail ~= nil and (' :: ' .. tostring(detail)) or ''))
  end
end

local function makeCase(n)
  local players = {}
  for i = 1, n do players[i] = i end
  local srv = SRV.new { mode = 'v11', seatwire = SEAT, players = players, maxPairs = 1 }
  local clients = {}
  for _, id in ipairs(players) do
    local c = { id = id }
    c.view = VIEW.new { config = CFG, layers = LAY, kit = VKIT.new { layers = LAY }, copy = CFG.COPY }
    c.lobby = LOBBY.new {
      seatwire = SEAT, view = c.view, maxPairs = 1,
      read = function() return srv:readFor(id) end,
      send = function(kind, arg) return srv.send(id, id, kind, arg) end,
      selfNo = function() return id end,
      now = function() return srv.t end,
      log = function() end,
    }
    clients[#clients + 1] = c
  end
  return srv, clients
end

local function sync(clients)
  for _, c in ipairs(clients) do c.lobby.tick() end
end

local function frame(srv)
  local sint, lo, hi = srv.frame()
  return SEAT.decode(sint, lo, hi)
end

local function runCapacity(n)
  local srv, clients = makeCase(n)
  -- Every lobby client acknowledges and votes through the real controller.
  sync(clients)
  for _, c in ipairs(clients) do c.lobby.vote(0) end
  srv.tick(1)
  sync(clients)
  ok(srv.stage == SEAT.STAGE.SEAT, n .. 'p lobby reaches SEAT', srv.stageName())
  ok(srv.modeVal == 0 and srv.activePairs() == 1,
    n .. 'p keeps cooperative capacity at one pair', 'mode=' .. srv.modeVal .. ' pairs=' .. srv.activePairs())

  -- Only the two advertised places may be claimed. Additional players stay in the
  -- spectator area even when four/eight clients are present.
  local first = clients[1]
  local second = clients[2]
  ok(first.lobby.claim(3) == false, n .. 'p client cannot claim beyond one-pair capacity')
  ok(first.lobby.claim(1), n .. 'p first client claims slot 1')
  sync(clients)
  ok(second.lobby.claim(2), n .. 'p second client claims slot 2')
  srv.tick(1)
  sync(clients)
  ok(srv.stage == SEAT.STAGE.READY, n .. 'p lobby reaches READY', srv.stageName())
  ok(srv.seats[1] == 1 and srv.seats[2] == 2 and srv.seats[3] == 0,
    n .. 'p seats stop at one pair', table.concat(srv.seats, ','))
  for i = 3, n do
    local m = clients[i].lobby.model()
    ok(m and m.me and m.me.spectator == 1, n .. 'p player ' .. i .. ' remains spectator',
      m and m.me and m.me.spectator)
    ok(clients[i].lobby.claim(3) == false, n .. 'p spectator ' .. i .. ' cannot claim slot 3')
  end

  -- Seated users pass the lobby-ready and PLAY gate using the actual controller.
  first.lobby.ready(1)
  sync(clients)
  second.lobby.ready(1)
  srv.tick(1)
  sync(clients)
  ok(srv.stage == SEAT.STAGE.COUNT, n .. 'p seated pair becomes ready', srv.stageName())
  srv.tick(3)
  sync(clients)
  ok(srv.stage == SEAT.STAGE.PLAY, n .. 'p reaches formal-game PLAY gate', srv.stageName())
  ok(clients[1].lobby.playReady() == true and clients[2].lobby.playReady() == true,
    n .. 'p seated clients acknowledge formal-game gate')
  for i = 3, n do
    ok(clients[i].lobby.playReady() == false, n .. 'p spectator ' .. i .. ' cannot pass PLAY gate')
  end
  srv.tick(1)
  sync(clients)
  ok(srv.stage == SEAT.STAGE.RUN, n .. 'p lobby transitions into formal RUN', srv.stageName())

  -- Hand the real decoded frame to real scr_mp controllers. The cooperative pair
  -- becomes host/mirror. Spectators have no seat and are intentionally not started.
  local decoded = frame(srv)
  local phases = {}
  for i = 1, 2 do
    local c = clients[i]
    local env = {
      frame = function() return decoded end,
      selfId = function() return c.id end,
      resetForRun = function() end,
      closeGate = function() end,
      setHints = function() end,
      prepare = function() end,
      renderGate = function() end,
    }
    c.mp = MP.new { wire = WIRE, config = CFG, env = env, log = function() end }
    c.mp.onStage(SEAT.STAGE.PLAY)
    c.mp.onStage(SEAT.STAGE.RUN)
    phases[i] = c.mp.state().phase
  end
  ok(phases[1] == MP.PHASE.MIRROR and phases[2] == MP.PHASE.HOST,
    n .. 'p actual scr_mp controllers start mirror/host for the one pair',
    tostring(phases[1]) .. '/' .. tostring(phases[2]))
  ok(srv.activePairsVal == 1, n .. 'p formal frame advertises only one active pair', srv.activePairsVal)
  print('case ' .. n .. ' clients: RUN, seats=2, spectators=' .. (n - 2) .. ', activePairs=1')
end

for _, n in ipairs({ 2, 3, 4, 8 }) do runCapacity(n) end
print(('mp_capacity_test: %d passed / %d failed'):format(pass, fail))
if fail > 0 then os.exit(1) end
