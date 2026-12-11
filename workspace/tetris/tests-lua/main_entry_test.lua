-- Main entry routing runs the actual wiring fragments with headless dependencies.
local root = os.getenv('TETRIS_ROOT') or '.'
local file = assert(io.open(root .. '/lua/main.lua', 'rb'))
local source = file:read('*a')
file:close()
local config = assert(loadfile(root .. '/lua/tetris/config.lua'))()
local pass = 0
local function check(value, message)
  assert(value, message)
  pass = pass + 1
end
local function fragment(first, after)
  local a = assert(source:find(first, 1, true), first)
  local b = assert(source:find(after, a + #first, true), after)
  return source:sub(a, b - 1)
end
local function run(code, env)
  setmetatable(env, { __index = _G })
  return assert(load(code, 'main entry fragment', 't', env))()
end
check(loadfile(root .. '/lua/main.lua') ~= nil, 'main chunk compiles within local limit')

local events, applied, cleared = {}, nil, 0
local env = {
  print = function() end, CFG = config, NUM = config.NUM,
  THEME = config.THEME, C = function(...) return { ... } end,
  UI4 = { regScreen = function() end, regAdd = function() end, dump = function() end },
  NOTEV = { S = { note = function(opts) applied = opts return {} end },
    R = { clear = function() cleared = cleared + 1 end, apply = function() end,
      get = function() return nil end } },
  sfx = function() end, SFX = {},
}
run(fragment('UI4.noteOpen = function(which)', '-- ── 手柄：'), env)
for _, kind in ipairs({ 'room', 'solo' }) do
  env.UI4.noteOpen(kind)
  check(env.UI4.noteOn and env.NOTEV.live, kind .. ' uses existing note render')
  check(applied.text.title == config.COPY.entryNotice[kind].title, kind .. ' uses COPY.entryNotice')
  check(applied.text.body3 == config.COPY.entryNotice[kind].body3, kind .. ' preserves full copy')
  applied.onClose('button')
  check(not env.UI4.noteOn and not env.NOTEV.live, kind .. ' button closes notice')
end
env.UI4.noteOpen(3)
check(applied.text.title == config.NUM.PAD_NOTE.title, 'mobile note keeps its existing copy')
env.UI4.noteClose()

env.FN = { SHELL = { room = true, bootDone = true }, overlayOpen = function() return env.UI4.noteOn end }
local serverFrame = { stage = 1, players = 1 }
env.FN.LOBBY = { S = { frame = function() return serverFrame end } }
run(fragment('  FN.roomState = function()', '  -- 单机拦截：'), env)
check(not env.FN.roomState().room, 'one-player VOTE frame keeps solo entry available')
serverFrame.players = 2
check(env.FN.roomState().room, 'two-player VOTE frame enables room entry guard')
local autoOpenCount = 0
env.FN.lobbyOpen = function() autoOpenCount = autoOpenCount + 1 end
env.LB = env.FN.LOBBY
env.st = 1
env.m = { players = 1 }
local autoOpen = fragment('    if not LB.live then\n      -- 多人房间自动开厅', '    if st == 5 then')
run(autoOpen, env)
check(autoOpenCount == 0, 'one-player server frame does not auto-open lobby')
env.m.players = 2
run(autoOpen, env)
check(autoOpenCount == 1, 'second player auto-opens lobby')
local roomRestored, roomDrawn = 0, 0
env.FN.LOBBY.SH = {
  restore = function() roomRestored = roomRestored + 1 end,
  applyNow = function() roomDrawn = roomDrawn + 1 end,
}
run(fragment('  FN.roomBlock = function(why)', '  FN.lobbyMinimize = function'), env)
env.guideStage = 0
run(fragment('menuSelectMode = function(i)', '-- ===== v6.4 标题屏'), env)
for i = 1, 4 do
  env.menuSelectMode(i)
  check(env.UI4.noteOn and env.NOTEV.which == 'room', 'mode card ' .. i .. ' opens room notice')
  check(env.pendingMode == nil and env.MODE == nil, 'mode card ' .. i .. ' keeps title state')
  env.UI4.noteClose()
end
local dispatch = run(fragment('  local function dispatch(action, keyName, phase)', '    -- v6.65：引导是模态')
  .. ' return false end return dispatch', env)
for i = 1, 4 do
  check(dispatch('mode' .. i, 'key', 'down'), 'room digit ' .. i .. ' is consumed before lobby routing')
  check(env.UI4.noteOn and env.NOTEV.which == 'room', 'room digit ' .. i .. ' opens notice')
  env.UI4.noteClose()
end
check(roomRestored == 8 and roomDrawn == 8, 'all cards and digits restore and draw lobby before notice')
env.frameSeq = 12
env.UI4.noteOpen('solo')
check(dispatch('mode2', 'key', 'up') and env.UI4.noteOn, 'release cannot dismiss or reach underlying input')
check(dispatch('skill', 'key', 'down') and not env.UI4.noteOn, 'modal key closes and consumes')
check(env.keyConsumedFrame == 12, 'modal dismissal consumes current frame')
run(fragment('closeHelp = function()', '  if not helpOpen then return end') .. 'end', env)
env.UI4.noteOpen('room')
env.closeHelp()
check(not env.UI4.noteOn, 'shared closeHelp also closes entry notice')

-- Shell owns the real lobby dock activation and calls S.toggle directly.
local shell = assert(loadfile(root .. '/lua/tetris/shell.lua'))()
local dockOptions
local previewEnabled = false
local LB = { S = { stage = function() return 0 end, model = function() return nil end,
  setPreview = function(on) previewEnabled = on end,
  isPreview = function() return previewEnabled end } }
env.LB = LB
env.FN.LOBBY = LB
env.FN.SHELL.room = false
env.FN.roomState = function() return env.FN.SHELL end
LB.DOCK = { screen = function(opts) dockOptions = opts return {} end }
run('do\n' .. fragment('          local screen = LB.DOCK.screen', '        end\n        LB.SH') .. 'end', env)
LB.SH = shell.new {
  dock = LB.DOCK, dockVisible = function() return true end, canvas = function() return 1280, 720, 'pc' end,
  render = { apply = function() events[#events + 1] = 'lobby drawn' end, get = function() return nil end },
}
local callbacks = run('return {\n'
  .. fragment('          onOpen = function()\n            LB.live', '          onClose = function()')
  .. fragment('          onRestore = function()\n            FN.roomState()', '          onActivate = function(id)') .. '}', env)
callbacks.build = function() return {} end
LB.SH.register('lobby', callbacks)
LB.SH.tick(0)
dockOptions.onActivate('dock.lobby')
check(LB.SH.isOpen('lobby') and LB.live and previewEnabled, 'real dock toggle opens local preview')
check(LB.notePending == 'solo' and not env.UI4.noteOn, 'open schedules notice after window draw')
local noteOpen = env.UI4.noteOpen
env.UI4.noteOpen = function(kind) events[#events + 1] = 'notice shown' noteOpen(kind) end
env.d = 0
local tick = fragment('    local okT, errT = true, nil', '    if not okT and not FN.shTickErr then')
run(tick, env)
check(events[#events - 1] == 'lobby drawn' and events[#events] == 'notice shown', 'window draws before notice')
check(env.UI4.noteOn and env.NOTEV.which == 'solo', 'solo dock shows entry notice')
local eventCount = #events
run(tick, env)
check(#events == eventCount, 'shell cannot raise dock over an open notice')
dockOptions.onActivate('dock.lobby')
check(not LB.SH.isMinimized('lobby'), 'modal dock click cannot minimize lobby')
env.UI4.noteClose()
check(LB.SH.isOpen('lobby') and LB.live and previewEnabled, 'closing notice preserves local waiting lobby')
dockOptions.onActivate('dock.lobby')
check(LB.SH.isMinimized('lobby'), 'dock minimizes after modal closes')
dockOptions.onActivate('dock.lobby')
check(not LB.SH.isMinimized('lobby') and LB.notePending == 'solo', 'real dock restore schedules solo notice')
LB.notePending = nil
previewEnabled = false
env.FN.roomState = function() env.FN.SHELL.room = true return env.FN.SHELL end
callbacks.onOpen()
check(LB.notePending == nil and not previewEnabled, 'fresh multiplayer frame opens without solo notice')
callbacks.onRestore()
check(LB.notePending == nil and not previewEnabled, 'multiplayer restore preserves real frame priority')
local closeCount = 0
previewEnabled = true
env.st = 0
env.TITLEV = {}
env.FN.lobbyClose = function() closeCount = closeCount + 1 end
local stageZero = fragment('    if st == 0 and not LB.S.isPreview() then', '  -- ===== v11 桌面壳')
stageZero = stageZero:gsub('  end\n$', '')
run('local LB = FN.LOBBY\n' .. stageZero, env)
check(closeCount == 0, 'stage zero keeps explicit local preview open')
previewEnabled = false
run('local LB = FN.LOBBY\n' .. stageZero, env)
check(closeCount == 1, 'stage zero still closes an inactive real lobby')
previewEnabled = true
env.FN.SHELL.room = false
env.MS = { select = function() end, focusLock = function() end }
env.TITLEV = {}
env.MODE_TITLE = {}
env.MODE_INFO = { { color = {} } }
env.setText = function() end
env.trySet = function() end
env.menuSelectMode(1)
check(env.pendingMode == 'casual', 'closing solo notice keeps normal solo mode entry available')
check(not previewEnabled and closeCount == 2, 'solo mode entry clears its preview window')
env.pendingMode = nil
env.guideStage = 0
previewEnabled = true
local startIfWaiting = run(fragment('local function startIfWaiting()', '  -- v4.0 ③：解锁计数')
  .. 'end return startIfWaiting', env)
startIfWaiting()
check(env.guideStage == 1 and not previewEnabled and closeCount == 3, 'any-key and movement start clear local preview')
env.guideStage = 0
previewEnabled = true
env.UI4.noteOpen('solo')
startIfWaiting()
check(env.guideStage == 0 and previewEnabled and not env.UI4.noteOn, 'direct start consumes notice dismissal without starting')
local redrawOrder = {}
env.MS = { stageOn = false }
env.buildMenuCards = function() redrawOrder[#redrawOrder + 1] = 'home' end
env.FN.stageWanted = function() return true end
env.FN.LOBBY.live = true
env.FN.LOBBY.SH = { applyNow = function() redrawOrder[#redrawOrder + 1] = 'lobby' end }
run(fragment('  local want = FN.stageWanted()', '  -- 服务端 textbox 永远在运行时实例层之下'), env)
check(redrawOrder[1] == 'home' and redrawOrder[2] == 'lobby', 'recreated home promotes existing lobby above it')
local mpPhase = 'gate'
local mpEnv = { FN = { MP = { S = {
  isGate = function() return mpPhase == 'gate' end,
  isSolo = function() return mpPhase == 'solo' end,
} } } }
run(fragment('  FN.mpDeferGameOver = function()', '  FN.mpApplyPiece = function'), mpEnv)
check(mpEnv.FN.mpDeferGameOver(), 'practice top-out defers local settlement')
mpPhase = 'solo'
check(mpEnv.FN.mpDeferGameOver(), 'formal solo top-out remains controller-owned')
mpPhase = 'host'
check(not mpEnv.FN.mpDeferGameOver(), 'formal co-op top-out keeps existing settlement')
local casts = 0
mpEnv.G = { {} }
mpEnv.FN.skillCast = function() casts = casts + 1 end
mpEnv.renderPiece = function() end
mpEnv.renderHud = function() end
run(fragment('  FN.mpApply = function(action)', '  -- 准备闸：'), mpEnv)
for _, action in ipairs({ 'skill', 'skill1', 'skill2', 'skillP2' }) do
  mpEnv.FN.mpApply(action)
end
check(casts == 4, 'practice skill input names reach real skill cast wiring')
local routed, castIndex, castSeat = {}, nil, nil
mpEnv.FN.MP.S.active = function() return mpPhase ~= 'idle' end
mpEnv.FN.MP.S.onAction = function(action)
  routed[#routed + 1] = action
  return mpPhase == 'gate' or mpPhase == 'host'
end
mpEnv.FN.skillCast = function(index, seat) castIndex, castSeat = index, seat end
run(fragment('  FN.skillInput = function(index, seat)', '  FN.mpDeferGameOver = function()'), mpEnv)
mpPhase = 'gate'
mpEnv.FN.skillInput(2, 2)
check(routed[#routed] == 'skill2' and castIndex == nil, 'practice touch skill routes through controller')
mpPhase = 'solo'
mpEnv.FN.skillInput(2, 2)
check(castIndex == 2 and castSeat == 1, 'solo touch skill preserves slot and targets local board')
mpPhase = 'idle'
mpEnv.FN.skillInput(1, 2)
check(castIndex == 1 and castSeat == 2, 'local touch skill preserves seat')
mpEnv.FN.mpApply('skill2')
check(castIndex == 2 and castSeat == 1, 'remote second skill reaches second role')
local aiTicks = 0
local takeover = fragment('  local mpNoSim = FN.MP', '  -- v2.2 ③：模式终局')
local aiEnv = { FN = { MP = { S = {
  isGate = function() return mpPhase == 'gate' end,
  isMirror = function() return mpPhase == 'mirror' end,
} }, aiTickCore = function() aiTicks = aiTicks + 1 end },
  g = { gameOver = false }, MODE = 'coop', TK = {}, TAKE_FRAME = {}, d = 0.1,
  eachSeat = function(fn) fn(1, { tk = { state = 'ai', skillTier = 1 } }) end,
  seatBoard = function() return { gameOver = false } end }
for _, phaseName in ipairs({ 'gate', 'mirror' }) do
  mpPhase = phaseName
  run(takeover, aiEnv)
end
check(aiTicks == 0, 'gate and mirror block takeover AI before simulation')
mpPhase = 'solo'
run(takeover, aiEnv)
check(aiTicks == 1, 'formal solo retains takeover AI')
local skillState = { cd = { nahida = 18 }, tal = { ganyu = { lotusT = 1 } }, freezeT = 3 }
local resetCount = 0
local resetEnv = { FN = { takeoverReset = function() resetCount = resetCount + 1 end },
  eachSeat = function(fn) fn(1, { sk = skillState }) end }
run(fragment('  FN.mpResetBoards = function()', '    local save = g') .. ' end', resetEnv)
resetEnv.FN.mpResetBoards()
check(resetCount == 1 and next(skillState.cd) == nil and next(skillState.tal) == nil
  and skillState.freezeT == 0, 'formal run clears practice takeover cooldown and delayed effects')
print('main_entry_test: ' .. pass .. ' passed, 0 failed')
