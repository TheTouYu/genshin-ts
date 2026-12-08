local ROOT = '.'
local function load(p) return assert(loadfile(ROOT .. '/' .. p))() end
local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VNODE = load('lua/tetris/view_node.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local LOBBY = load('lua/tetris/view_lobby.lua')
local V = VNODE.new { layers = LAY }
local KITI = VKIT.new { layers = LAY }
local S = LOBBY.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY }

local function mkFrame(t)
  local f = { stage = t.stage or 0, mode = t.mode or 0, version = t.version or 1,
    left = t.left or 12, players = t.players or 8, pairs = {}, slots = t.slots or {} }
  for i = 1, 4 do
    f.pairs[i] = { rotation = t.slots and t.slots[i*2-1] or 0, action = t.slots and t.slots[i*2] or 0 }
  end
  f.votes = { coop = t.coop or 3, pvp = t.pvp or 2 }
  f.ready = t.ready or { true, false, false, false }
  return f
end
local fVote = mkFrame { stage = 1, slots = { 1, 2, 3, 4, 5, 6, 0, 0 }, players = 8 }
local fSeat = mkFrame { stage = 2, slots = { 1, 2, 3, 0, 0, 0, 0, 0 }, players = 8 }
local fSeatPvp = mkFrame { stage = 2, mode = 1, slots = { 1, 2, 3, 0, 0, 0, 0, 0 }, players = 8 }
local fReady = mkFrame { stage = 3, slots = { 1, 2, 3, 4, 0, 0, 0, 0 }, players = 8 }
local fCount = mkFrame { stage = 4, slots = { 1, 2, 3, 4, 5, 6, 7, 8 }, players = 8 }
local oBase = { playerNo = 1, teamOfPair = { 0, 0, 0, 0 }, activePairs = 4, now = 100, recvAt = 100 }

local cases = {
  { 'vote', fVote, oBase, 'vote.pvp' },
  { 'vote-focus', fVote, oBase, nil, { focus = 'vote.coop' } },
  { 'seat', fSeat, oBase, nil, { focus = 'seat.3' } },
  { 'seat-hover', fSeat, oBase, nil, { hover = 'seat.5' } },
  { 'seat-press', fSeat, oBase, nil, { press = 'seat.5' } },
  { 'seatpvp', fSeatPvp, { playerNo = 3, teamOfPair = { 0, 0, 1, 1 }, activePairs = 4 },
    'seat.8', { focus = 'seat.8' } },
  { 'ready', fReady, oBase, nil, { focus = 'ready.1' } },
  { 'ready-spec', fReady, { playerNo = 9, activePairs = 4, spectator = true }, nil, { focus = 'ready.1' } },
  { 'count', fCount, oBase, nil, {} },
}
for _, c in ipairs(cases) do
  local m = S.model(c[2], c[3])
  local o = { canvas = { 1600, 900 }, device = 'pc' }
  for k, v in pairs(c[5] or {}) do o[k] = v end
  local nodes = S.screen(m, o)
  local lint = V.lint(nodes)
  local ovBad, ovDetail = 0, ''
  for i = 1, #nodes do
    for j = i + 1, #nodes do
      local a, b = nodes[i], nodes[j]
      if not a.container and not b.container and a.layout ~= b.layout then
        if V.overlap(a, b) > 0 then ovBad = ovBad + 1; if ovDetail == '' then ovDetail = a.key .. ' x ' .. b.key end end
      end
    end
  end
  local outBad = 0
  local insideBad = 0
  for i = 1, #nodes do
    local x0, y0, x1, y1 = V.rect(nodes[i])
    if x0 < -800 or x1 > 800 or y0 < -450 or y1 > 450 then outBad = outBad + 1 end
    if not nodes[i].container then
      local cx0, cy0, cx1, cy1 = -480 * 1.25, -280 * 1.25, 480 * 1.25, 280 * 1.25
      if x0 < cx0 - 0.5 or x1 > cx1 + 0.5 or y0 < cy0 - 0.5 or y1 > cy1 + 0.5 then
        insideBad = insideBad + 1
      end
    end
  end
  local hits = {}
  for i = 1, #nodes do if nodes[i].tpl == 'hit' then hits[#hits + 1] = nodes[i] end end
  local hitOv = 0
  for i = 1, #hits do
    for j = i + 1, #hits do
      if V.overlap(hits[i], hits[j]) > 0 then hitOv = hitOv + 1 end
    end
  end
  print(string.format('%-12s nodes=%3d lint=%d ovBad=%d outBad=%d insideBad=%d hits=%d hitOv=%d',
    c[1], #nodes, #lint, ovBad, outBad, insideBad, #hits, hitOv))
  if #lint > 0 then for _, is in ipairs(lint) do print('   LINT', is.code, tostring(is.key), is.msg) end end
  if ovBad > 0 then print('   OV', ovDetail) end
  if hitOv > 0 then print('   HITOV') end
  if c[4] then
    for i = 1, #nodes do
      if nodes[i].tpl == 'hit' and nodes[i].hitId == c[4] then
        local x0, y0, x1, y1 = V.rect(nodes[i])
        print(string.format('   focus-hit %s enabled=%s rect=[%.1f,%.1f .. %.1f,%.1f]',
          nodes[i].key, tostring(nodes[i].hitEnabled), x0, y0, x1, y1))
      end
    end
  end
end
-- 三态色差
print('--- 三态色 ---')
local base = LOBBY.mix(CFG.THEME.card, CFG.COL_CYAN, 0.30)
for _, st in ipairs({ 'normal', 'hover', 'press', 'focus' }) do
  local c = S.tintColor(base, st)
  print(string.format('%-7s %08X lum=%.1f', st, c, LOBBY.lum(c)))
end
for _, st in ipairs({ 'normal', 'hover', 'press' }) do
  print(string.format('btn %-7s %08X lum=%.1f', st, S.btnColor(st), LOBBY.lum(S.btnColor(st))))
end
print('copy keys = ' .. (function() local n = 0; for _ in pairs(LOBBY.leaves(LOBBY.COPY_KEY)) do n = n + 1 end; return n end)())
