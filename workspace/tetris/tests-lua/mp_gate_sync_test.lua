-- Two real scr_mp controllers communicate through a queued relay, without recursive delivery.
-- Run with node qxqy/run-l0.mjs mp_gate_sync.
-- TETRIS_MP_SCRIPT selects an external controller candidate without changing the working tree.
-- TETRIS_MP_MUTATION=gate-sync|full-state|phase-filter mutates only the loaded source in memory.
-- This is an L0 controller/protocol regression, independent of the server graph and game engine.
local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end
local CFG = load('lua/tetris/config.lua')
local W = load('lua/tetris/core_mp.lua')
local function loadController()
  local path = os.getenv('TETRIS_MP_SCRIPT') or (ROOT .. '/lua/tetris/scr_mp.lua')
  local mutation = os.getenv('TETRIS_MP_MUTATION')
  if not mutation then return assert(loadfile(path))() end
  local file = assert(io.open(path, 'rb'))
  local source = file:read('*a')
  file:close()
  local changes = {
    ['gate-sync'] = {
      '  function S.tick(dt)',
      '  function S.tick(dt)\n    if S.phase == M.PHASE.GATE then return end',
    },
    ['full-state'] = {
      '      S.lastPiece[0], S.lastPiece[1], S.lastHud = -1, -1, nil',
      '      -- mutation: keep stale piece/HUD baselines after FULL',
    },
    ['phase-filter'] = {
      '    if packetPhase > 0 and packetPhase ~= currentPhase then return end',
      '    -- mutation: accept packets from the other stage',
    },
  }
  local change = assert(changes[mutation], 'unknown mutation ' .. mutation)
  local first, last = source:find(change[1], 1, true)
  assert(first, 'mutation target missing ' .. mutation)
  source = source:sub(1, first - 1) .. change[2] .. source:sub(last + 1)
  print('mutation=' .. mutation .. ' controller=' .. path)
  return assert(_G.load(source, '@' .. path))()
end
local SCR = loadController()

local passed, failed = 0, 0
local function check(condition, name, detail)
  if condition then
    passed = passed + 1
  else
    failed = failed + 1
    print('FAIL ' .. name .. (detail and (' :: ' .. detail) or ''))
  end
end

local function copy(value)
  if type(value) ~= 'table' then return value end
  local result = {}
  for key, item in pairs(value) do result[key] = copy(item) end
  return result
end

local function emptyBoard()
  local board = {}
  for r = 1, CFG.ROWS do
    board[r] = {}
    for c = 1, CFG.COLS do board[r][c] = 0 end
  end
  return board
end

local function piece(name, x, y)
  local shape = CFG.SHAPES[name]
  return { name = name, cells = copy(shape.cells), n = shape.n,
    color = shape.color, x = x, y = y }
end

local function game(id, idx, generation)
  local name = id == 5 and 'T' or 'L'
  local g = {
    board = emptyBoard(), piece = piece(name, 3 + idx, 2 + generation),
    score = id * 100 + idx * 10 + generation,
    lines = idx + generation, level = idx + 1, combo = id - 4,
    nextName = id == 5 and 'S' or 'Z', bagQ = { { name = 'I' } },
    st = { name = 'O', can = true }, gameOver = false,
  }
  g.board[CFG.ROWS][id - 3] = CFG.SHAPES[name].color
  -- Every row has nonzero right-half cells, including the BOARD packet g payload.
  for r = 1, CFG.ROWS do
    g.board[r][6 + ((r + id + idx) % 5)] = CFG.SHAPES[name].color
  end
  return g
end

-- Deterministic state mutations expose wrong action routing without simulating gravity.
local function apply(g, action)
  if action == 'left' then
    g.piece.x = g.piece.x - 1
  elseif action == 'right' then
    g.piece.x = g.piece.x + 1
  elseif action == 'soft' then
    g.piece.y = g.piece.y + 1
  elseif action == 'rot' then
    for _, cell in ipairs(g.piece.cells) do
      cell[1], cell[2] = cell[2], g.piece.n + 1 - cell[1]
    end
  elseif action == 'hard' then
    g.board[CFG.ROWS - 1][g.piece.x] = g.piece.color
    g.score, g.lines = g.score + 20, g.lines + 1
    g.nextName, g.bagQ[1].name = 'J', 'S'
  elseif action == 'hold' then
    local old = g.piece.name
    g.piece = piece(g.st.name, g.piece.x, g.piece.y)
    g.st.name, g.st.can = old, false
  elseif action == 'skill' or action == 'skill1' or action == 'skill2'
    or action == 'skillP2' then
    g.score, g.combo = g.score + 7, g.combo + 1
    g.board[CFG.ROWS - 2][1] = CFG.COL_GRAY
  else
    error('unexpected action ' .. tostring(action))
  end
end

local function hudKey(g)
  return table.concat({ g.score, g.lines, g.level, g.combo,
    g.nextName or '-', g.bagQ[1] and g.bagQ[1].name or '-',
    g.st.name or '-', tostring(g.st.can) }, '/')
end

local function difference(actual, expected, fullHud)
  if W.packPiece(actual.piece) ~= W.packPiece(expected.piece) then
    return 'piece actual=' .. W.packPiece(actual.piece) .. ' expected=' .. W.packPiece(expected.piece)
  end
  for r = 1, CFG.ROWS do
    for c = 1, CFG.COLS do
      if actual.board[r][c] ~= expected.board[r][c] then
        return 'row=' .. r .. ' col=' .. c .. ' actual=' .. actual.board[r][c]
          .. ' expected=' .. expected.board[r][c]
      end
    end
  end
  if fullHud and hudKey(actual) ~= hudKey(expected) then
    return 'HUD actual=' .. hudKey(actual) .. ' expected=' .. hudKey(expected)
  end
  if actual.score ~= expected.score or actual.lines ~= expected.lines
    or actual.level ~= expected.level then return 'score/lines/level differ' end
end

local function equalGame(actual, expected, fullHud, name)
  local detail = difference(actual, expected, fullHud)
  check(detail == nil, name, detail)
end

local function newNetwork(solo)
  local net = { clients = {}, queue = {}, history = {}, errors = {}, now = 0 }
  local function newClient(id)
    local h = { id = id, games = {}, localActions = {}, remoteActions = {}, settles = {}, garbage = {},
      prepareCount = 0, resetCount = 0, generation = 0 }
    h.frame = { stage = 5, mode = solo and 1 or 0, players = 2,
      slots = solo and { 5, 5, 6, 6 } or { 5, 6 }, readySlots = {}, pairs = {} }
    local function rebuild()
      h.games = { game(id, 1, h.generation), game(id, 2, h.generation) }
    end
    rebuild()
    local function clear(idx) h.games[idx].board = emptyBoard() end
    local function applyHud(g, info)
      g.score, g.lines, g.level = info.score, info.lines, info.level
      g.combo, g.nextName = info.combo, info.nextName
      g.bagQ[1] = { name = info.bagName }
      g.st = { name = info.holdName, can = info.canHold }
    end
    h.S = SCR.new {
      wire = W, config = CFG, pairSkill = load('lua/tetris/core_mp_skill.lua'), now = function() return net.now end,
      log = function(message)
        if message:find('fail', 1, true) then net.errors[#net.errors + 1] = message end
      end,
      send = function(seq, kind, a, b, c, d, e, f, g)
        local pkt = { from = id, seq = seq, kind = kind, a = a, b = b, c = c,
          d = d, e = e, f = f, g = g }
        net.history[#net.history + 1] = copy(pkt)
        net.queue[#net.queue + 1] = pkt
        return true
      end,
      env = {
        frame = function() return h.frame end,
        selfId = function() return id end,
        prepare = function() h.prepareCount = h.prepareCount + 1 rebuild() end,
        resetForRun = function()
          h.resetCount, h.generation = h.resetCount + 1, h.generation + 1
          rebuild()
        end,
        board = function(idx) return h.games[idx] end,
        clearBoards = function() clear(1) clear(2) end,
        clearBoard = clear,
        applyPiece = function(idx, value) h.games[idx].piece = copy(value) end,
        applyBoardRow = function(boardId, r, row)
          h.games[boardId + 1].board[r] = copy(row)
        end,
        applyHud = function(info)
          applyHud(h.games[1], info)
          h.games[2].score, h.games[2].lines, h.games[2].level =
            info.aiScore, info.aiLines, info.aiLevel
        end,
        applyHudSolo = function(info) applyHud(h.games[2], info) end,
        applyGarbage = function(lines)
          h.garbage[#h.garbage + 1] = lines
          for c = 1, lines do h.games[1].board[CFG.ROWS][c] = CFG.COL_GRAY end
        end,
        applyLocal = function(action)
          h.localActions[#h.localActions + 1] = action
          apply(h.games[1], action)
          return true
        end,
        applyRemote = function(action)
          h.remoteActions[#h.remoteActions + 1] = action
          if action == 'leftUp' or action == 'rightUp' then return true end
          if action == 'skill' or action == 'skill2' then
            local pair = h.S.pairState()
            if not load('lua/tetris/core_mp_skill.lua').cast(pair) then return false end
          end
          apply(h.games[1], action)
          return true
        end,
        showSettle = function(result) h.settles[#h.settles + 1] = result end,
        sendPlayReady = function() return true end,
        renderGate = function(model) h.gate = model end,
        closeGate = function() end,
        setHints = function() end,
        afterBoard = function() end,
      },
    }
    return h
  end
  net.clients[5], net.clients[6] = newClient(5), newClient(6)
  -- Swap the queue before delivering. Responses wait until the next drain.
  function net.drain(drop)
    local pending = net.queue
    net.queue = {}
    for _, pkt in ipairs(pending) do
      if not (drop and drop(pkt)) then
        local other = pkt.from == 5 and 6 or 5
        net.clients[other].S.onRelay(copy(pkt))
      end
    end
  end
  function net.step(dt)
    net.now = net.now + dt
    net.clients[5].S.tick(dt)
    net.clients[6].S.tick(dt)
    net.drain()
  end
  function net.pump()
    for _ = 1, 16 do net.step(0.11) end
  end
  function net.enter(id, stage)
    local h = net.clients[id]
    h.frame.stage = stage
    check(h.S.onStage(stage) == true, (solo and 'solo' or 'coop')
      .. ' P' .. id .. ' enters stage ' .. stage)
  end
  function net.action(id, action)
    local h = net.clients[id]
    if not h.S.onAction(action, 'down') then apply(h.games[1], action) end
  end
  function net.count(kind, from, start)
    local n = 0
    for i = (start or 0) + 1, #net.history do
      local pkt = net.history[i]
      if pkt.kind == kind and (not from or pkt.from == from) then n = n + 1 end
    end
    return n
  end
  return net
end

local function assertConverged(net, solo, name)
  local a, b = net.clients[5], net.clients[6]
  if solo then
    equalGame(a.games[2], b.games[1], true, name .. ' P5 opponent = P6 own')
    equalGame(b.games[2], a.games[1], true, name .. ' P6 opponent = P5 own')
  else
    equalGame(a.games[1], b.games[1], true, name .. ' shared player board')
    equalGame(a.games[2], b.games[2], false, name .. ' shared AI board')
  end
end

local function testCoop()
  local n = newNetwork(false)
  local rot, host = n.clients[5], n.clients[6]
  n.enter(5, 5) n.enter(6, 5) n.pump()
  check(rot.S.state().role == 0 and host.S.state().role == 1,
    'coop slots={5,6} gives P5 rotation / P6 action host')
  assertConverged(n, false, 'coop initial gate')
  rot.S.onRelay { from = 6, seq = 999990, kind = W.KIND.EVENT, a = W.EV.GAMEOVER }
  rot.S.onRelay { from = 6, seq = 999991, kind = W.KIND.SETTLE }
  check(#rot.settles == 0, 'coop gate ignores legacy terminal packets')
  local before = W.packPiece(host.games[1].piece)
  local gateExpected = copy(host.games[1])
  apply(gateExpected, 'left') apply(gateExpected, 'rot')
  n.action(6, 'left') n.action(5, 'rot')
  check(#rot.remoteActions == 0 and #rot.localActions == 0,
    'coop rotation client never mutates shared board locally')
  check(#host.remoteActions == 0 and #n.queue > 0,
    'coop rotation REQ is queued until relay delivery')
  n.pump()
  check(host.localActions[1] == 'left' and host.remoteActions[1] == 'rot'
    and W.packPiece(host.games[1].piece) ~= before, 'coop move and rot converge at host')
  equalGame(host.games[1], gateExpected, true, 'coop stage5 really executes move and rotation')
  assertConverged(n, false, 'coop move plus rot')
  n.action(6, 'right') n.action(6, 'soft') n.action(6, 'hard')
  n.action(5, 'hold') n.pump()
  n.action(5, 'skill1')
  check(not rot.S.toggleReady(), 'no credit for undelivered skill')
  n.pump()
  check(rot.S.state().gate.practiceDone and host.S.state().gate.practiceDone, 'earned practice credit')
  check(rot.S.pairState().cd > 0 and rot.S.pairState().charge == 0, 'shared cooldown and charge')
  check(host.remoteActions[2] == 'hold' and host.remoteActions[3] == 'skill',
    'coop hold and skill REQ reach host in order')
  check(host.games[1].st.can == false and host.games[1].board[CFG.ROWS - 2][1] == CFG.COL_GRAY,
    'coop requested hold and skill really change authoritative state')
  assertConverged(n, false, 'coop hold plus skill')
  local expected = copy(host.games[1])
  apply(expected, 'left') apply(expected, 'rot')
  n.action(5, 'left') n.action(6, 'rot') n.pump()
  equalGame(host.games[1], expected, true, 'both control the piece during active skill')

  -- Corrupt every receiver field. An unchanged sender must still replenish PIECE and HUD on FULL.
  rot.games[1].piece, rot.games[2].piece = nil, nil
  rot.games[1].score, rot.games[2].score = -99, -99
  rot.games[1].lines, rot.games[1].level, rot.games[1].combo = 0, 0, 0
  rot.games[1].nextName, rot.games[1].bagQ[1].name = 'Z', 'L'
  rot.games[1].st = { name = 'S', can = true }
  rot.games[1].board[1][1] = CFG.COL_GRAY
  local start = #n.history
  n.queue[#n.queue + 1] = { from = 5, seq = 100000, kind = W.KIND.RESYNC }
  n.drain()
  n.pump()
  check(n.count(W.KIND.FULL, 6, start) > 0 and n.count(W.KIND.PIECE, 6, start) > 0
    and n.count(W.KIND.AI_PIECE, 6, start) > 0 and n.count(W.KIND.HUD, 6, start) > 0,
    'coop RESYNC FULL replenishes both active pieces and HUD even unchanged')
  assertConverged(n, false, 'coop explicit FULL restoration')
  n.step(11) n.pump()
  check(not rot.S.canAction('left') and not host.S.canAction('rot'), 'expiry restores duties on both peers')
  check(host.remoteActions[#host.remoteActions] == 'leftUp', 'expiry releases held direction')
  local prevCount = #host.remoteActions
  host.S.onRelay { from = 5, kind = W.KIND.REQ, seq = 1999900, a = W.REQ.LEFT }
  check(#host.remoteActions == prevCount, 'host rejects late movement after expiry')

  start = #n.history
  n.action(6, 'right') n.action(6, 'hard')
  host.S.tick(0.11)
  local dropped = 0
  n.drain(function(pkt)
    if pkt.from == 6 and pkt.kind == W.KIND.PIECE and dropped == 0 then
      dropped = dropped + 1 return true
    end
    return false
  end)
  n.pump()
  check(dropped == 1 and n.count(W.KIND.RESYNC, 5, start) > 0
    and n.count(W.KIND.FULL, 6, start) > 0, 'coop packet gap requests RESYNC and receives FULL')
  assertConverged(n, false, 'coop loss recovery')
  host.games[1].gameOver, host.games[2].gameOver = true, true
  start = #n.history
  n.pump()
  check(#host.settles == 0 and #rot.settles == 0 and n.count(W.KIND.SETTLE, nil, start) == 0
    and n.count(W.KIND.EVENT, nil, start) == 0, 'coop gate gameOver never emits settlement')
  n.enter(5, 6) n.enter(6, 6) n.pump()
  check(rot.resetCount == 1 and host.resetCount == 1
    and not host.games[1].gameOver, 'coop stage6 really rebuilds both clients boards')
  local runExpected = copy(host.games[1])
  apply(runExpected, 'right') apply(runExpected, 'rot')
  n.action(6, 'right') n.action(5, 'rot') n.pump()
  equalGame(host.games[1], runExpected, true, 'coop stage6 executes fresh remote rotation request')
  assertConverged(n, false, 'coop stage6 subsequent actions')
  check(#n.errors == 0, 'coop callbacks run without swallowed errors', table.concat(n.errors, ', '))
end

local function testSolo()
  local n = newNetwork(true)
  local a, b = n.clients[5], n.clients[6]
  n.enter(5, 5) n.enter(6, 5) n.pump()
  assertConverged(n, true, 'solo initial gate')
  a.S.onRelay { from = 6, seq = 999990, kind = W.KIND.EVENT, a = W.EV.GAMEOVER }
  a.S.onRelay { from = 6, seq = 999991, kind = W.KIND.SETTLE }
  check(#a.settles == 0, 'solo gate ignores legacy terminal packets')
  local aBefore, bBefore = copy(a.games[1]), copy(b.games[1])
  for _, a in ipairs({'left','right','rot','soft','hard','hold','skill1'}) do n.action(5, a) end
  n.action(5, 'left') n.action(5, 'rot') n.action(5, 'hard')
  equalGame(b.games[1], bBefore, true, 'solo P5 actions cannot touch P6 own board')
  n.pump()
  equalGame(b.games[1], bBefore, true, 'solo P5 FULL cannot clear P6 own board')
  n.action(6, 'right') n.action(6, 'hold') n.action(6, 'skill1') n.pump()
  check(W.packPiece(a.games[1].piece) ~= W.packPiece(aBefore.piece)
    and a.games[1].score ~= b.games[1].score, 'solo own boards retain independent actions and scores')
  assertConverged(n, true, 'solo both gate boards after actions')

  local start = #n.history
  a.games[2].piece, a.games[2].score = nil, -99
  a.games[2].lines, a.games[2].level, a.games[2].combo = 0, 0, 0
  a.games[2].nextName, a.games[2].bagQ[1].name = 'I', 'L'
  a.games[2].st = { name = 'S', can = true }
  a.games[2].board[1][1] = CFG.COL_GRAY
  n.queue[#n.queue + 1] = { from = 5, seq = 100000, kind = W.KIND.RESYNC }
  n.drain()
  n.pump()
  check(n.count(W.KIND.FULL, 6, start) > 0 and n.count(W.KIND.PIECE, 6, start) > 0
    and n.count(W.KIND.HUD, 6, start) > 0, 'solo RESYNC FULL replenishes active piece and HUD')
  assertConverged(n, true, 'solo explicit FULL restoration')

  -- Gate actions force FULL, so lose one BOARD inside the snapshot to expose a genuine gap.
  start = #n.history
  n.action(5, 'right') n.action(5, 'hard')
  a.S.tick(0.11)
  local dropped = 0
  n.drain(function(pkt)
    if pkt.from == 5 and pkt.kind == W.KIND.BOARD and dropped == 0 then
      dropped = dropped + 1 return true
    end
    return false
  end)
  n.pump()
  check(dropped == 1 and n.count(W.KIND.RESYNC, 6, start) > 0
    and n.count(W.KIND.FULL, 5, start) > 0, 'solo packet gap requests RESYNC and receives FULL')
  assertConverged(n, true, 'solo loss recovery')
  a.games[1].gameOver, b.games[1].gameOver = true, true
  start = #n.history
  n.pump()
  check(#a.settles == 0 and #b.settles == 0 and n.count(W.KIND.SETTLE, nil, start) == 0
    and n.count(W.KIND.EVENT, nil, start) == 0, 'solo gate gameOver never emits settlement')
  n.enter(5, 6) n.enter(6, 6) n.pump()
  check(a.resetCount == 1 and b.resetCount == 1 and not a.games[1].gameOver
    and not b.games[1].gameOver, 'solo stage6 rebuilds each own board')
  local ownA = copy(a.games[1])
  n.action(6, 'left') n.action(6, 'rot') n.action(6, 'hard') n.pump()
  equalGame(a.games[1], ownA, true, 'solo stage6 opponent updates preserve own board')
  assertConverged(n, true, 'solo stage6 subsequent actions')
  check(#n.errors == 0, 'solo callbacks run without swallowed errors', table.concat(n.errors, ', '))
end

local function testLateEntry(solo, first)
  local n = newNetwork(solo)
  local second = first == 5 and 6 or 5
  local name = (solo and 'solo' or 'coop') .. ' skew first=P' .. first
  n.enter(first, 5)
  n.pump() -- First FULL is delivered while the other controller is still IDLE.
  n.action(first, first == 5 and 'rot' or 'left')
  n.pump()
  n.enter(second, 5)
  n.pump()
  assertConverged(n, solo, name .. ' gate convergence without further input')
  check(#n.clients[5].settles == 0 and #n.clients[6].settles == 0,
    name .. ' no gate settlement')
  n.enter(first, 6) n.enter(second, 6) n.pump()
  assertConverged(n, solo, name .. ' stage6 convergence')
end

local function testStageSkew(solo)
  local n = newNetwork(solo)
  local early, late = n.clients[6], n.clients[5]
  local name = solo and 'solo' or 'coop'
  n.enter(5, 5) n.enter(6, 5) n.pump()
  n.action(6, 'left')
  early.S.tick(0.11)
  local delayedGate = n.queue
  n.queue = {}
  check(#delayedGate > 0, name .. ' retains delayed gate packets')
  local gateBefore = copy(late.games)
  n.enter(6, 6)
  early.S.tick(0.11)
  n.drain()
  equalGame(late.games[1], gateBefore[1], true, name .. ' RUN packets preserve late GATE own board')
  equalGame(late.games[2], gateBefore[2], true, name .. ' RUN packets preserve late GATE other board')
  n.enter(5, 6)
  local runBefore = copy(late.games)
  for _, pkt in ipairs(delayedGate) do n.queue[#n.queue + 1] = pkt end
  n.drain()
  equalGame(late.games[1], runBefore[1], true, name .. ' delayed GATE packets preserve RUN own board')
  equalGame(late.games[2], runBefore[2], true, name .. ' delayed GATE packets preserve RUN other board')
  n.pump()
  assertConverged(n, solo, name .. ' asynchronous GATE to RUN convergence')

  -- Old senders have no stage range in seq and leave PIECE.g at zero.
  n.queue[#n.queue + 1] = { from = 6, seq = 10, kind = W.KIND.FULL, g = 0 }
  n.drain()
  local state = late.S.state()
  check((solo and state.soloLastSeq or state.lastSeq) == 10,
    name .. ' legacy untagged FULL remains accepted')
  local legacyPiece = piece('J', 2, 4)
  n.queue[#n.queue + 1] = { from = 6, seq = 11,
    kind = W.KIND.PIECE, a = W.packPiece(legacyPiece), g = 0 }
  n.drain()
  local idx = solo and 2 or 1
  check(W.packPiece(late.games[idx].piece) == W.packPiece(legacyPiece),
    name .. ' legacy untagged g=0 PIECE remains accepted')
end

local function testSkillRequests()
  local n = newNetwork(false)
  local rot, host = n.clients[5], n.clients[6]
  n.enter(5, 5) n.enter(6, 5) n.pump()
  for _, stage in ipairs({ 5, 6 }) do
    if stage == 6 then n.enter(5, 6) n.enter(6, 6) n.pump() end
    if stage == 5 then n.action(5, 'rot') n.pump() n.action(5, 'hold') n.pump() end
    for _, skill in ipairs({ 'skill1', 'skill2' }) do
      if skill == 'skill2' then host.S.tick(19) n.pump() end
      host.S.pairState().charge = 40
      local start = #host.remoteActions
      local expected = copy(host.games[1])
      apply(expected, skill)
      n.action(5, skill)
      local pkt = n.history[#n.history]
      check(pkt.from == 5 and pkt.kind == W.KIND.REQ and pkt.a == W.REQ.SKILL
        and pkt.b == (skill == 'skill2' and 2 or 1),
        'coop stage' .. stage .. ' ' .. skill .. ' preserves skill index in REQ.b')
      check(#host.remoteActions == start, 'coop stage' .. stage .. ' ' .. skill .. ' awaits relay')
      n.pump()
      check(host.remoteActions[start + 1] == (skill == 'skill2' and 'skill2' or 'skill'),
        'coop stage' .. stage .. ' ' .. skill .. ' reaches applyRemote with compatible action')
      equalGame(host.games[1], expected, true, 'coop stage' .. stage .. ' ' .. skill .. ' changes host')
      assertConverged(n, false, 'coop stage' .. stage .. ' ' .. skill .. ' relay')
    end
  end
end

local function testSoloResyncSequence(stage)
  local n = newNetwork(true)
  local a, b = n.clients[5], n.clients[6]
  n.enter(5, 5) n.enter(6, 5) n.pump()
  if stage == 6 then n.enter(5, 6) n.enter(6, 6) n.pump() end
  local start = #n.history
  for cycle = 1, 2 do
    -- Trigger the real retry heartbeat, keeping all outgoing packets and their original sequence.
    a.S.soloWantResync = true
    a.S.tick(1.01)
    local request = n.history[#n.history] or {}
    check(request.from == 5 and request.kind == W.KIND.RESYNC,
      'solo stage' .. stage .. ' heartbeat emits RESYNC cycle ' .. cycle)
    n.drain()
    check(request.seq ~= nil and b.S.state().soloLastSeq == request.seq,
      'solo stage' .. stage .. ' RESYNC advances receiver sequence cycle ' .. cycle)
    n.action(5, 'right')
    a.S.tick(0.11)
    n.drain()
    check(n.count(W.KIND.RESYNC, 6, start) == 0 and not b.S.state().soloWantResync,
      'solo stage' .. stage .. ' continuous RESYNC then PIECE avoids reverse RESYNC cycle ' .. cycle)
    check(W.packPiece(b.games[2].piece) == W.packPiece(a.games[1].piece),
      'solo stage' .. stage .. ' PIECE after RESYNC lands cycle ' .. cycle)
  end
  n.pump()
  assertConverged(n, true, 'solo stage' .. stage .. ' repeated lossless RESYNC')
end

local function testGateGarbage()
  local n = newNetwork(true)
  local a, b = n.clients[5], n.clients[6]
  n.enter(5, 5) n.enter(6, 5) n.pump()
  local before = copy(a.games[1])
  check(a.S.sendGarbage(2) == true, 'solo gate permits sendGarbage')
  local pkt = n.history[#n.history]
  local kind, lines = W.parseSoloEvent(pkt)
  check(pkt.kind == W.KIND.EVENT and kind == W.EV.GARBAGE and lines == 2,
    'solo gate garbage uses real EVENT payload')
  check(#b.garbage == 0, 'solo gate garbage waits in relay queue')
  n.drain()
  check(#b.garbage == 1 and b.garbage[1] == 2
    and b.games[1].board[CFG.ROWS][1] == CFG.COL_GRAY,
    'solo gate remote applyGarbage receives and lands two lines')
  equalGame(a.games[1], before, true, 'solo gate outgoing garbage preserves sender own board')
  n.pump()
  assertConverged(n, true, 'solo gate garbage state synchronization')
  a.games[1].gameOver, b.games[1].gameOver = true, true
  local start = #n.history
  n.pump()
  check(#a.settles == 0 and #b.settles == 0 and n.count(W.KIND.SETTLE, nil, start) == 0
    and n.count(W.KIND.EVENT, nil, start) == 0,
    'solo gate garbage practice top-out still forbids terminal settlement')
end

testCoop()
testSolo()
testSkillRequests()
testSoloResyncSequence(5)
testSoloResyncSequence(6)
testGateGarbage()
testStageSkew(false)
testStageSkew(true)
for _, first in ipairs({ 5, 6 }) do
  testLateEntry(false, first)
  testLateEntry(true, first)
end
print('mp_gate_sync_test: ' .. passed .. ' passed / ' .. failed .. ' failed')
if failed > 0 then os.exit(1) end
