-- 固定种子回归：9 种阵容 × 6 局，随机输入、掉线与恢复。复现时从首局跑。
local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(p) return assert(loadfile(ROOT .. '/' .. p))() end
local CFG = load('lua/tetris/config.lua')
local P = load('lua/tetris/core_pieces.lua').new{ shapes = CFG.SHAPES, cols = CFG.COLS }
local BM = load('lua/tetris/core_board.lua')
local RNG = load('lua/tetris/core_rng.lua')
local SK = load('lua/tetris/core_mp_skill.lua')
local AB = load('lua/tetris/core_arena_board.lua')
local ARENA = load('lua/tetris/core_arena.lua')
local COLORS = {}
for name, s in pairs(CFG.SHAPES) do COLORS[s.color] = name end
COLORS[CFG.COL_GRAY] = 'GRAY'
local ACTIONS = { 'left', 'right', 'soft', 'hard', 'rot', 'hold', 'skill', 'leftUp', 'rightUp', 1, 2, 5, 7 }
local seedState = 1234567
local function rnd(n)
  seedState = (seedState * 1103515245 + 12345) % 2147483648
  return ((seedState // 65536) % n) + 1
end
local function rndf() return rnd(10000) / 10000 end

local configs = {
  { mode = 0, players = { 1, 2 }, host = 1, aiDelay = 0.2 },
  { mode = 0, players = { 3, 5, 8 }, host = 3, aiDelay = 0.2 },
  { mode = 0, players = { 1, 2, 3, 4 }, host = 1, aiDelay = 0.2 },
  { mode = 0, players = { 1, 2, 3, 4, 5 }, host = 1, aiDelay = 0.3 },
  { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, host = 1, aiDelay = 0.3 },
  { mode = 1, players = { 1, 2 }, host = 1 },
  { mode = 1, players = { 1, 2, 3, 4 }, host = 1 },
  { mode = 1, players = { 1, 2, 3, 4, 5, 6 }, host = 1 },
  { mode = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, host = 1 },
}
local totalSteps, totalMatches, results = 0, 0, { topout = 0, time = 0, offline = 0, draw = 0 }
local function checkSnap(A, tag)
  local s = A:snapshot()
  assert(s and s.boards and s.boards[1] and s.boards[2], tag .. ': snapshot')
  for b = 1, 2 do
    local brd = s.boards[b]
    assert(#brd.cells == brd.rows, tag .. ': rows')
    for r = 1, brd.rows do
      assert(#brd.cells[r] == brd.cols, tag .. ': cols')
      for c = 1, brd.cols do
        local v = brd.cells[r][c]
        if v ~= 0 and not COLORS[v] then error(tag .. ': bad color ' .. tostring(v)) end
      end
    end
  end
  local occ = {}
  for i = 1, #s.groups do
    local g = s.groups[i]
    if g.board < 1 or g.board > 2 then error(tag .. ': board') end
    if g.piece then
      for _, cell in ipairs(g.piece.cells) do
        if cell.col < 1 or cell.col > s.boards[g.board].cols or cell.row < 1 or cell.row > s.boards[g.board].rows then
          error(tag .. ': piece out of bounds g' .. i .. ' ' .. cell.col .. ',' .. cell.row)
        end
        local key = g.board .. ':' .. cell.col .. ':' .. cell.row
        if occ[key] then error(tag .. ': active overlap ' .. key) end
        occ[key] = true
        if s.boards[g.board].cells[cell.row][cell.col] ~= 0 then
          error(tag .. ': active overlaps stack g' .. i .. ' ' .. key)
        end
      end
    end
  end
  if s.result then
    assert(s.stage == 'SETTLE', tag .. ': result stage')
    local r = s.result
    assert(r.reason == 'topout' or r.reason == 'time' or r.reason == 'offline' or r.reason == 'draw',
      tag .. ': reason ' .. tostring(r.reason))
    if r.reason == 'time' or r.reason == 'draw' then
      if r.winner == nil then assert(r.draw == true, tag .. ': draw flag') end
    end
  end
  return s
end
for ci = 1, #configs do
  for rep = 1, 6 do
    local cfg = configs[ci]
    local A = ARENA.new{
      pieces = P, boardModule = BM, rngModule = RNG, skill = SK, arenaBoard = AB,
      num = CFG.NUM, garbageColor = CFG.COL_GRAY,
      seed = 1000 + ci * 37 + rep, matchSeconds = 8 + (rep % 3) * 2,
      aiLevel = (rep % 3) + 1, aiDelay = cfg.aiDelay or 0.3,
    }
    local m = { id = ci * 100 + rep, round = 1, mode = cfg.mode, host = cfg.host,
      players = cfg.players, names = {}, ready = {}, left = 30, stage = 'RUN',
      matchSeconds = 8 + (rep % 3) * 2, levels = {} }
    for i = 1, #cfg.players do
      m.names[cfg.players[i]] = 'P' .. cfg.players[i]
      m.levels[cfg.players[i]] = (i % 5) + 1
    end
    local okB, why = A:begin(m)
    assert(okB, 'begin: ' .. tostring(why))
    totalMatches = totalMatches + 1
    local offline = {}
    local steps = 0
    local ended = false
    while steps < 900 do
      steps = steps + 1
      totalSteps = totalSteps + 1
      local tag = 'cfg' .. ci .. ' rep' .. rep .. ' step' .. steps
      local nIn = rnd(4)
      for _ = 1, nIn do
        local p = cfg.players[rnd(#cfg.players)]
        local act = ACTIONS[rnd(#ACTIONS)]
        local okI, reason = A:input(p, act, nil, { matchId = m.id, round = m.round })
        assert(okI or reason == 'offline' or reason == 'bad-action', tag .. ': ' .. tostring(reason))
      end
      -- random offline toggles occasionally
      if rnd(100) <= 3 then
        local p = cfg.players[rnd(#cfg.players)]
        local flag = not offline[p]
        local okS, reason = A:setOffline(p, flag)
        assert(okS or (not flag and reason == 'no-rejoin'), tag .. ': ' .. tostring(reason))
        if okS then offline[p] = flag end
      end
      local dt = rndf() * 0.2
      -- 最后一组离线时 setOffline 已当场结算，下一步必须拒绝推进。
      local advanced, reason = A:step(dt)
      local s = checkSnap(A, tag)
      assert(advanced or (reason == 'settled' and s.result and s.result.reason == 'offline'),
        tag .. ': step ' .. tostring(reason))
      if s.result then
        ended = true
        results[s.result.reason] = (results[s.result.reason] or 0) + 1
        -- 结算后：第二场拒绝 & 当前场不变
        local ok2, why2, id2 = A:begin(m)
        assert(ok2 == false and why2 == 'match-active' and id2 == m.id, tag .. ': second begin after settle')
        local after = A:snapshot()
        assert(after.result and after.matchId == s.matchId, tag .. ': settled unchanged')
        break
      end
    end
    assert(ended, 'cfg' .. ci .. ' rep' .. rep .. ': no result after 900 steps')
    assert(A:finish() == true, 'finish')
    assert(A:isActive() == false, 'inactive after finish')
    assert(A:begin({ id = 9999 + ci, round = 1, mode = cfg.mode, host = cfg.host,
      players = cfg.players, matchSeconds = 5 }) == true, 'begin after finish')
    A:finish()
  end
end
print(string.format('FUZZ OK matches=%d steps=%d topout=%d time=%d offline=%d draw=%d',
  totalMatches, totalSteps, results.topout, results.time, results.offline, results.draw))
