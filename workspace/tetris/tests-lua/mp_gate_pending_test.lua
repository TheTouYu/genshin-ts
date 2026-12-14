-- Real scr_mp controller regression for pending ready/cancel and practice input.
local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end
local SCR = load('lua/tetris/scr_mp.lua')
local W = load('lua/tetris/core_mp.lua')
local CFG = load('lua/tetris/config.lua')
local passed = 0
local function check(ok, name) assert(ok, name) passed = passed + 1 end
local function fixture(ready, slot)
  slot = slot or 5
  local me = slot
  local h = { frame = { stage = 5, mode = 0, players = 2, version = 4,
    slots = { 5, 6 }, readySlots = { ready, false } }, packets = {}, readyCalls = 0, applied = {} }
  h.S = SCR.new { wire = W, config = CFG, now = function() return h.now or 0 end,
    send = function(seq, kind, a, b) h.packets[#h.packets + 1] = { kind = kind, a = a, b = b } return true end,
    env = { selfId = function() return me end, frame = function() return h.frame end,
      renderGate = function(m) h.model = m end,
      applyLocal = function(action) h.applied[#h.applied + 1] = action return false end,
      sendPlayReady = function() h.readyCalls = h.readyCalls + 1 return true end,
    } }
  h.S.onStage(5)
  return h
end
local h = fixture(true)
h.S.practiceStep = #SCR.PRACTICE[0] + 1
check(h.S.toggleReady(), 'cancel ready request sent')
check(h.model.pendingReady, 'cancel displays pending while current ready is true')
h.S.tick(0.1)
check(h.model.pendingReady, 'unchanged ready does not acknowledge cancel')
h.S.tick(3)
check(not h.S.toggleReady() and h.readyCalls == 1, 'timeout blocks duplicate toggle until late acknowledgement')
h.frame.readySlots[1], h.frame.version = false, 5
h.S.tick(0.1)
check(not h.model.pendingReady and not h.model.myReady, 'late cancel acknowledgement clears pending')
check(h.S.toggleReady() and h.readyCalls == 2, 'explicit next request after acknowledgement is allowed')
h.frame.readySlots[1] = true
h.S.tick(0.1)
check(h.model.pendingReady, 'same server version does not acknowledge a new request')
h.frame.version = 6
h.S.tick(0.1)
check(not h.model.pendingReady and h.model.myReady, 'new version and target value acknowledge ready')
h = fixture(false, 5)
check(not h.S.toggleReady(), 'cannot prepare before completing the role practice')
h.S.onAction('left', 'down')
check(#h.packets == 0, 'rotation-role player cannot move during coop practice')
h.S.onAction('rot', 'down')
check(h.packets[#h.packets].a == W.REQ.ROTATE, 'rotation-role player can rotate during coop practice')
h = fixture(false, 6)
h.S.onAction('rot', 'down')
check(#h.packets == 0, 'action-role player cannot rotate during coop practice')
h.S.onAction('left', 'down')
check(#h.applied == 1 and h.applied[1] == 'left', 'action-role player can move during coop practice')
h = fixture(false, 5)
h.S.onAction('left', 'down')
check(#h.packets == 0, 'rotation-role player movement remains blocked in gate')
h = fixture(false, 6)
check(h.model.nextAction ~= 'done', 'practice stays incomplete until an action is confirmed')
h.S.onAction('left', 'down')
check(h.model.completed == 0, 'failed movement gets no credit')
h.frame.left = 1 h.S.tick(0.1)
check(h.model.secondsLeft == 1 and h.model.fullSeconds == 60, 'authoritative countdown')
h.frame.stage = 1
check(h.S.holdTimeout(1) and h.model.timeout and h.model.secondsLeft == 0, 'show timeout before reset')
h.now = 1.9
check(h.S.holdTimeout(1) and not h.S.toggleReady(), 'cannot click through timeout')
h.now = 2
check(not h.S.holdTimeout(1), 'return after message')
h.S.onStage(1)
check(not h.S.active(), 'cleared after timeout')
-- Execute the actual main render hook so model-only wiring cannot pass this regression.
local f = assert(io.open(ROOT .. '/lua/main.lua', 'rb'))
local source = f:read('*a') f:close()
local first = assert(source:find('  FN.mpRenderGate = function(model)', 1, true))
local last = assert(source:find('  FN.mpCloseGate = function()', first, true))
local opens = 0
local FN = { MP = { V = {} }, LOBBY = { SH = { open = function() opens = opens + 1 end } } }
assert(_G.load(source:sub(first, last - 1), '@main-render-gate', 't',
  setmetatable({ FN = FN }, { __index = _G })))()
local m = { nextAction = 'left', pendingReady = true, readyTarget = true, readyTimedOut = false }
FN.mpRenderGate(m)
local sig = FN.MP.gateSig
m.nextAction = 'right' FN.mpRenderGate(m)
check(FN.MP.gateSig ~= sig, 'main redraw signature changes with nextAction')
sig = FN.MP.gateSig
m.readyTarget = false FN.mpRenderGate(m)
check(FN.MP.gateSig ~= sig, 'main redraw signature changes with readyTarget')
sig = FN.MP.gateSig
m.readyTimedOut = true FN.mpRenderGate(m)
check(FN.MP.gateSig ~= sig and opens == 4, 'main redraw signature changes with ready timeout')
print('mp_gate_pending_test: ' .. passed .. ' passed')
