-- Client-only proposed SETTLE restart contract. Does not execute a server graph.
local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end
local W = load('lua/tetris/core_seatwire.lua')
local SCR = load('lua/tetris/scr_mp.lua')
local CFG = load('lua/tetris/config.lua')
local MP = load('lua/tetris/core_mp.lua')
local VM = load('lua/tetris/view_settle.lua')
local VK = load('lua/tetris/view_kit.lua')
local VL = load('lua/tetris/view_layers.lua')
local passed = 0
local function check(ok, name) assert(ok, name) passed = passed + 1 end
local state = W.packState { stage = 7, version = 3, players = 2, coopVotes = 1 }
local lo = W.packSeat { stage = 7, version = 3, slot0 = 5, slot1 = 6 }
local hi = W.packSeat { stage = 7, version = 3, half = 1 }
local frame = W.decode(state, lo | 0x40000000, hi)
check(frame.againPending == 1, 'seatLo bit30 is againPending')
check(frame.leavePending == 0, 'restart bit must not become leavePending')
frame = W.decode(state, lo, hi | 0x40000000)
check(frame.againPending == 0 and frame.leavePending == 1, 'seatHi bit30 remains leavePending')
check(W.packSeat { againPending = 1 } == 0x40000000, 'restart bit can be packed')
check(W.sameFrame(state, lo | 0x40000000, hi), 'restart bit preserves frame fence')
frame = W.decode(state, lo, hi)
local sent, allow = {}, true
local function client(id)
  return SCR.new { wire = MP, config = CFG, env = {
    frame = function() return frame end, selfId = function() return id end,
    sendLobbyAction = function(kind) sent[#sent + 1] = kind return allow end,
  } }
end
local a, b = client(5), client(6)
a.onStage(5) b.onStage(5)
a.onStage(7) b.onStage(7)
local m = a.settleModel()
check(m.mode == 'coop' and m.seat == 1 and not m.readyPending, 'settle model uses controller mode and seat')
allow = false
check(a.again() == false and not a.settleModel().readyPending, 'failed send allows retry')
allow = true
check(a.again() == true and sent[#sent] == 6, 'restart uses kind6')
check(a.settleModel().readyPending == true, 'successful send enters pending state')
local n = #sent
check(a.again() == false and #sent == n, 'repeated restart is suppressed')
frame.againPending, frame.votes.coop = 1, 1
check(a.settleModel().voteMode == 'wait', 'requester waits after server bit')
check(b.settleModel().voteMode == 'ask', 'other client confirms after server bit')
check(b.again() and b.settleModel().voteMode == 'wait', 'confirmation also sends kind6 and waits')
check(b.settleModel().agree == 1 and b.settleModel().total == 2, 'restart count uses votes.coop')
check(not b.back(), 'active restart blocks a parallel leave vote')
frame.againPending = 0
check(a.settleModel().voteMode == nil and not a.settleModel().readyPending, 'cleared server bit ends observed vote')
b.settleModel()
check(b.back() and sent[#sent] == 10, 'cleared restart permits original kind10 leave vote')
frame.stage = 5
a.onStage(5)
check(not a.settleModel().readyPending, 'new PLAY clears restart vote')
local pvpFrame = W.decode(W.packState { stage = 7, mode = 1, players = 2 },
  W.packSeat { slot0 = 5, slot1 = 5, slot2 = 6, slot3 = 6 }, W.packSeat { half = 1 })
frame = pvpFrame
b.refreshRole()
check(b.settleModel().mode == 'pvp' and b.settleModel().seat == 3, 'pvp mode and seat come from role state')
local view = VM.new { config = CFG, layers = VL, kit = VK.new { layers = VL } }
local function find(nodes, key)
  for _, node in ipairs(nodes) do if node.key == key then return node end end
end
for _, device in ipairs { 'pc', 'mobile' } do
  local model = { mode = 'pvp', seat = 3, readyPending = false, againPending = true, agree = 1, total = 2 }
  local nodes = view.settle { device = device, style = 'pill', mp = model }
  local key = device == 'pc' and 'optT1' or 'settleLabelRestart'
  check(find(nodes, key).text:find('同意重开', 1, true), device .. ' restart confirms pending request')
  model.readyPending = true
  nodes = view.settle { device = device, style = 'pill', mp = model }
  check(find(nodes, key).text:find('等待同意', 1, true), device .. ' restart shows waiting')
  check(find(nodes, 'settleNote').text:find('座位 3', 1, true), device .. ' settle shows controller seat')
  check(find(nodes, device == 'pc' and 'optT2' or 'settleLabelHome').text:find('回大厅', 1, true),
    device .. ' return label is lobby')
end
-- Execute the actual main action definitions with the same controller, without booting the engine.
local sourceFile = assert(io.open(ROOT .. '/lua/main.lua', 'rb'))
local source = sourceFile:read('*a') sourceFile:close()
local first = assert(source:find('  SETTLE_ACT.restart = function()', 1, true))
local last = assert(source:find('  SETTLE_ACT.detail = function', first, true))
local actions = {}
local mainEnv = setmetatable({ FN = { MP = { S = b }, mpLeaveVote = function() sent[#sent + 1] = 10 end }, SETTLE_ACT = actions,
  g = { gameOver = true }, MODE_OVER = true, guideStage = 1, frameSeq = 3 }, { __index = _G })
assert(_G.load(source:sub(first, last - 1), '@main-settle-actions', 't', mainEnv))()
frame.stage = 7
b.onStage(7)
local before = #sent
actions.restart()
check(#sent == before + 1 and sent[#sent] == 6, 'main settle capsule uses controller kind6')
actions.backHome()
check(sent[#sent] == 10, 'main settle home retains leave vote')
-- Reuse actual main notification functions to verify reply and leave routing.
local panel, controls
local c = client(6)
frame = W.decode(state, lo | 0x40000000, hi)
c.onStage(5) c.onStage(7)
local FN = { MP = { S = c }, LOBBY = { S = {
  stage = function() return frame.stage end, frame = function() return frame end } },
  mpPrompt = function() end,
  mpLeaveVote = function() sent[#sent + 1] = 10 end }
FN.MP.voteV = { panel = function(model, opts) panel, controls = model, opts return {} end }
FN.MP.voteR = { apply = function() end, clear = function() end }
local begin = assert(source:find('  FN.mpVoteProgress = function()', 1, true))
local ending = assert(source:find('  if FN.MP and FN.MP.M and FN.MP.S == nil', begin, true))
local env = setmetatable({ FN = FN, SETTLEV = { live = false } }, { __index = _G })
assert(_G.load(source:sub(begin, ending - 1), '@main-vote-functions', 't', env))()
FN.mpVoteTick()
check(panel.mode == 'ask' and panel.yes == '同意重开', 'main pending bit opens restart confirmation')
check(panel.progress.agree == 1 and panel.progress.total == 2, 'main restart panel uses real vote count')
controls.onActivate('mpvote.yes')
check(sent[#sent] == 6 and panel.noButtons == false and panel.mode == 'wait', 'main confirmation sends kind6 and waits with cancel')
controls.onActivate('mpvote.yes')
check(sent[#sent] == 12 and panel.noButtons == true, 'waiting requester can cancel with kind12')
check(not c.again() and not c.cancelAgain(), 'cancel awaiting server clear suppresses duplicate requests')
frame.againPending = 0
FN.mpVoteTick()
check(FN.MP.voteMode == nil, 'main clears restart notification with server bit')
frame.againPending = 1
FN.mpVoteTick()
controls.onActivate('mpvote.no')
check(sent[#sent] == 12, 'restart alternative cancels kind12 before leave vote')
frame.againPending, frame.leavePending = 0, 1
FN.mpVoteTick()
check(FN.MP.voteKind == 'leave', 'leave notification retains separate vote kind')
check(not c.again(), 'leavePending blocks parallel restart request')
frame = W.decode(state, lo, hi)
local d = client(5)
d.onStage(5) d.onStage(7)
check(d.again() and d.cancelAgain(), 'request can be cancelled before pending bit is polled')
frame.version = frame.version + 1
check(not d.settleModel().readyPending, 'new clear frame acknowledges cancellation after missed pending pulse')
print('mp_restart_client_test: ' .. passed .. ' passed')
