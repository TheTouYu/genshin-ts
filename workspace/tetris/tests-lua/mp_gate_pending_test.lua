-- Real scr_mp controller regression for pending ready/cancel and practice input.
local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end
local SCR = load('lua/tetris/scr_mp.lua')
local W = load('lua/tetris/core_mp.lua')
local CFG = load('lua/tetris/config.lua')
local passed = 0
local function check(ok, name) assert(ok, name) passed = passed + 1 end
local function fixture(ready)
  local h = { frame = { stage = 5, mode = 0, players = 2, version = 4,
    slots = { 5, 6 }, readySlots = { ready, false } }, packets = {}, readyCalls = 0 }
  h.S = SCR.new { wire = W, config = CFG,
    send = function(seq, kind, a, b) h.packets[#h.packets + 1] = { kind = kind, a = a, b = b } return true end,
    env = { selfId = function() return 5 end, frame = function() return h.frame end,
      renderGate = function(m) h.model = m end,
      sendPlayReady = function() h.readyCalls = h.readyCalls + 1 return true end,
    } }
  h.S.onStage(5)
  return h
end
local h = fixture(true)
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
h = fixture(false)
h.S.onAction('left', 'down')
h.S.onAction('left', 'up')
local p = h.packets[#h.packets]
check(p.kind == W.KIND.REQ and p.a == W.REQ.RELEASE and p.b == 1, 'gate mirror releases left through relay')
h.S.onAction('right', 'down') h.S.onAction('right', 'up')
p = h.packets[#h.packets]
check(p.a == W.REQ.RELEASE and p.b == 2, 'gate mirror releases right through relay')
h = fixture(false)
for _, action in ipairs { 'left', 'right', 'rot', 'soft', 'hard', 'hold', 'skill1' } do
  check(h.model.nextAction == action, 'controller exposes practice step ' .. action)
  h.S.onAction(action, 'down')
end
check(h.model.nextAction == 'done', 'practice sequence shows completion after seven actions')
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
