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
  f.votes = { coop = t.coop or 0, pvp = t.pvp or 0 }
  f.ready = t.ready or {}
  return f
end
local fSeat = mkFrame { stage = 2, slots = { 1, 2, 3, 0, 0, 0, 0, 0 }, players = 8 }
local oBase = { playerNo = 1, teamOfPair = { 0, 0, 0, 0 }, activePairs = 4, now = 100, recvAt = 100 }
local m = S.model(fSeat, oBase)
local nodes = S.screen(m, { canvas = { 1600, 900 } })
print('n nodes = ' .. #nodes)
for i = 1, #nodes do
  local n = nodes[i]
  local x0, y0, x1, y1 = V.rect(n)
  print(string.format('%-16s lay=%-12s cont=%s rect=[%.1f,%.1f .. %.1f,%.1f]',
    tostring(n.key), tostring(n.layout), tostring(n.container or false), x0, y0, x1, y1))
end
print('--- 非容器 + 不同 layout 的重叠对 ---')
for i = 1, #nodes do
  for j = i + 1, #nodes do
    local a, b = nodes[i], nodes[j]
    if not a.container and not b.container and a.layout ~= b.layout then
      local ov = V.overlap(a, b)
      if ov > 0 then print(string.format('OVERLAP %.1f  %s x %s', ov, a.key, b.key)) end
    end
  end
end
print('--- lint ---')
for _, is in ipairs(V.lint(nodes)) do print(is.code, tostring(is.key), is.msg) end
