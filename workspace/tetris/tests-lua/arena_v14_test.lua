--[[==========================================================================
 tests-lua/arena_v14_test.lua —— v14 多组双盘比赛运行时（core_arena + core_arena_board）
 ----------------------------------------------------------------------------
 跑法：cd E:/h/genshin-ts/workspace/tetris && E:/tools/lua53/lua53.exe tests-lua/arena_v14_test.lua
 也可：node qxqy/run-l0.mjs arena_v14
 覆盖：v14 §4 分组/列宽（1v1/2v2/3v3/4v4、合作 2/3/4/5/8 人、稀疏玩家号）、岗位权限、
       同拍到达顺序、R1 空中碰撞、R2 被队友托住不锁、R3 消行归属/下移、R4 顶死/等待出块、
       R5 出生槽、R6 垃圾行/干燥垃圾/嵌入式锁定、共享技能（充能/CD/时长/全控/删行/额外垃圾）、
       消 2/3/4 垃圾表与 B2B、合作 AI（内置与可注入）、1v1/2v2/3v3/4v4、离线接管、
       时钟胜负（比分/平局/关闭）、单房单场拒绝第二场、旧轮次 stale、快照独立副本、确定性。
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local PIECES = load('lua/tetris/core_pieces.lua').new({ shapes = CFG.SHAPES, cols = CFG.COLS })
local BOARD = load('lua/tetris/core_board.lua')
local RNG = load('lua/tetris/core_rng.lua')
local SK = load('lua/tetris/core_mp_skill.lua')
local AB = load('lua/tetris/core_arena_board.lua')
local ARENA = load('lua/tetris/core_arena.lua')

local ROWS, COLS = CFG.ROWS or 20, CFG.COLS or 10
local GRAY = CFG.COL_GRAY
local COLOR1 = CFG.SHAPES.T.color

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
    print('PASS  ' .. name)
  else
    fail = fail + 1
    print('FAIL  ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or ''))
  end
end
local function eq(got, want, name)
  ok(got == want, name, 'got=' .. tostring(got) .. ' want=' .. tostring(want))
end
local function near(got, want, name, tol)
  local d = math.abs((tonumber(got) or 0) - (tonumber(want) or 0))
  ok(d <= (tol or 1e-9), name, 'got=' .. tostring(got) .. ' want=' .. tostring(want))
end

local function deepEq(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= 'table' then return a == b end
  for k, v in pairs(a) do
    if not deepEq(v, b[k]) then return false end
  end
  for k, _ in pairs(b) do
    if a[k] == nil then return false end
  end
  return true
end

local function copyTable(t)
  if type(t) ~= 'table' then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = copyTable(v) end
  return o
end

local function makeArena(extra)
  extra = extra or {}
  return ARENA.new({
    pieces = PIECES, boardModule = BOARD, rngModule = RNG, skill = SK, arenaBoard = AB,
    num = extra.num or CFG.NUM, garbageColor = GRAY, seed = extra.seed or 20261214,
    matchSeconds = extra.matchSeconds, aiLevel = extra.aiLevel or 2,
    aiDelay = extra.aiDelay or 999, ai = extra.ai,
    holeRng = extra.holeRng, rows = ROWS, baseCols = COLS,
    rngFactory = extra.rngFactory, rngs = extra.rngs,
  })
end

local function baseMatch(over)
  local m = {
    id = 1, round = 1, mode = 0, host = 1, players = { 1, 2 },
    names = { [1] = '甲', [2] = '乙' }, ready = { [1] = true, [2] = false },
    left = 60, stage = 'RUN',
  }
  for k, v in pairs(over or {}) do m[k] = v end
  return m
end

local function start(arena, match)
  local okB, why = arena:begin(match or baseMatch())
  assert(okB, 'begin failed: ' .. tostring(why))
  arena:drainEvents()
  return arena:snapshot()
end

local function blankGrid(cols, rows)
  local g = {}
  for r = 1, rows or ROWS do
    g[r] = {}
    for c = 1, cols or COLS do g[r][c] = 0 end
  end
  return g
end

local function fillRowsExcept(grid, rowsList, exceptSet, color)
  local cols = #grid[1]
  for _, r in ipairs(rowsList) do
    for c = 1, cols do
      if not (exceptSet and exceptSet[c]) then grid[r][c] = color or COLOR1 end
    end
  end
  return grid
end

local function fillCells(grid, cellsList, color)
  for _, cell in ipairs(cellsList) do
    grid[cell.row][cell.col] = color or COLOR1
  end
  return grid
end

local function countColorInRow(row, color)
  local n = 0
  for c = 1, #row do if row[c] == color then n = n + 1 end end
  return n
end

local function countZeroInRow(row)
  local n = 0
  for c = 1, #row do if row[c] == 0 then n = n + 1 end end
  return n
end

-- 垃圾行：整行仅 1 个 0、其余为 GRAY；返回洞列或 nil
local function garbageHole(row, cols)
  cols = cols or #row
  local holes, gray = {}, 0
  for c = 1, cols do
    if row[c] == 0 then holes[#holes + 1] = c
    elseif row[c] == GRAY then gray = gray + 1 end
  end
  if gray == cols - 1 and #holes == 1 then return holes[1] end
  return nil
end

local function eventsOf(events, typ)
  local out = {}
  for i = 1, #events do
    if events[i].type == typ then out[#out + 1] = events[i] end
  end
  return out
end

local function firstEvent(events, typ)
  for i = 1, #events do
    if events[i].type == typ then return events[i] end
  end
  return nil
end

-- v6.94：合作 AI 按真实 60Hz 逐动作推进（思考期自然下落 → 逐步旋转/横移 → 对齐后合法硬降）。
-- 测试给足 1/60s 时步直到出现 ai 事件（或超出帧预算），返回这期间收集的事件（含 ai 与同帧 lock/clear）。
-- 不再用一次大步 step(0.1) 假装“瞬间完成”——那条旧断言钉的正是已被修掉的瞬移行为。
local AI_DT = 1 / 60
local function finishAI(A, maxSteps)
  local all = {}
  for _ = 1, maxSteps or 90 do
    A:step(AI_DT)
    local sawAI = false
    -- 同帧后续事件（lock/clear/garbage/spawn）也要收齐，不能见到 ai 就提前返回丢掉本帧剩余事件
    for _, e in ipairs(A:drainEvents()) do
      all[#all + 1] = e
      if e.type == 'ai' then sawAI = true end
    end
    if sawAI then return all end
  end
  return all
end

local function seedForFirst(want, offset)
  offset = offset or 0
  for s = 1, 60000 do
    local r = RNG.new({ seed = s + offset })
    local q = {}
    local name = r.take(q)
    if name == want then return s end
  end
  error('seedForFirst: not found ' .. tostring(want))
end

-- 全部 7 种方块（按 core_pieces 形状）在给定列宽/组槽位的出生绝对格
local function spawnCellsOf(name, cols, groupIndex, groupCount)
  local n = PIECES.nOf(name)
  local cells = PIECES.cellsOf(name)
  local total = groupCount or 1
  local w = cols / total
  local center = ((groupIndex or 1) - 0.5) * w
  local x = math.floor(center - (n - 1) / 2 + 0.5)
  if x < 1 then x = 1 end
  if x + n - 1 > cols then x = cols - n + 1 end
  local out = {}
  for i = 1, #cells do
    out[i] = { col = x + cells[i][2] - 1, row = cells[i][1] }
  end
  return out, x
end

local function cellSet(cells)
  local set = {}
  for i = 1, #cells do set[cells[i].col .. ':' .. cells[i].row] = true end
  return set
end

local function firstFreeCell(cellsA, cellsB)
  local a = cellSet(cellsA)
  for i = 1, #cellsB do
    local key = cellsB[i].col .. ':' .. cellsB[i].row
    if not a[key] then return cellsB[i] end
  end
  return nil
end

---------------------------------------------------------------------------
-- 0 模块契约与纯模块静态检查
---------------------------------------------------------------------------
ok(type(ARENA.new) == 'function' and type(AB.new) == 'function', '0-1 两个模块均 return M + M.new(spec)')
ok(type(ARENA.new) == 'function', '0-2 ARENA.new 是构造函数')
do
  local okCall, err = pcall(function() ARENA.new({}) end)
  ok(not okCall and tostring(err):find('spec.pieces') ~= nil, '0-3 缺 pieces 时给出明确依赖错误', err)
end
eq(ARENA.ACT.LEFT, 1, '0-4 ACT.LEFT=1')
eq(ARENA.ACT.SKILL, 7, '0-5 ACT.SKILL=7')
eq(ARENA.ACT_NAME[5], 'rot', '0-6 数字码 5 = rot')
eq(ARENA.STAGE.SETTLE, 'SETTLE', '0-7 STAGE.SETTLE')
ok(#ARENA.DEFAULT_NUM.SCORE == 4, '0-8 内置兜底数值表存在')
do
  for _, f in ipairs({ 'lua/tetris/core_arena.lua', 'lua/tetris/core_arena_board.lua' }) do
    local fh = assert(io.open(ROOT .. '/' .. f, 'rb'))
    local src = fh:read('*a')
    fh:close()
    ok(src:find('require%s*%(') == nil, '0-9 ' .. f .. ' 不直接 require')
    ok(src:find('game%.') == nil, '0-10 ' .. f .. ' 不直接碰 game.*')
  end
end

---------------------------------------------------------------------------
-- 1 分组 / 列宽 / 座次（v14 §4）
---------------------------------------------------------------------------
-- 1a 合作 2 人：1 双人组 vs AI 盘，10/10 列
do
  local A = makeArena()
  local s = start(A, baseMatch({ id = 2, round = 1, mode = 0, host = 2,
    names = { [1] = '行动', [2] = '旋转' }, left = 33 }))
  eq(#s.groups, 2, '1a-1 合作 2 人 = 1 玩家组 + 1 AI 组')
  eq(s.boards[1].cols, 10, '1a-2 单组盘 10 列')
  eq(s.boards[2].cols, 10, '1a-3 AI 盘 10 列')
  eq(s.boards[1].kind, 'players', '1a-4 board1 kind=players')
  eq(s.boards[2].kind, 'ai', '1a-5 board2 kind=ai')
  eq(s.boards[1].team, 1, '1a-6 board1 team=1')
  eq(s.boards[2].team, 2, '1a-7 AI 盘 team=2（对手侧）')
  local g1, g2 = s.groups[1], s.groups[2]
  eq(g1.id, 1, '1a-8 group.id 从 1 起')
  eq(g1.tag, 'P12', '1a-9 双人组 tag=P12（升序拼接）')
  eq(g1.role, 'double', '1a-10 双人组 role=double')
  eq(g1.actionPlayer, 1, '1a-11 前位=行动手')
  eq(g1.rotationPlayer, 2, '1a-12 后位=旋转手')
  eq(g1.team, 1, '1a-13 玩家组 team=1')
  eq(g1.colorIdx, 1, '1a-14 队内组色序号 1')
  eq(g1.board, 1, '1a-15 玩家组 board=1')
  eq(g2.tag, 'AI', '1a-16 AI 组 tag=AI')
  eq(g2.isAI, true, '1a-17 AI 组 isAI')
  eq(g2.players[1], nil, '1a-18 AI 组 players 为空')
  eq(g2.board, 2, '1a-19 AI 组 board=2')
  eq(g2.team, 2, '1a-20 AI 组 team=2')
  eq(g2.role, 'single', '1a-21 AI 组单组全控')
  eq(g2.fullControl, true, '1a-22 AI 全控')
  eq(s.mode, 0, '1a-23 mode=0')
  eq(s.matchId, 2, '1a-24 matchId 透传')
  eq(s.host, 2, '1a-25 host 透传')
  eq(s.left, 33, '1a-26 left 原样透传')
  eq(s.names[1], '行动', '1a-27 names 透传')
  eq(s.ready[1], true, '1a-28 ready 透传')
  eq(#s.boards[1].groupIds, 1, '1a-29 board1.groupIds')
  eq(s.boards[1].groupIds[1], 1, '1a-30 board1 组引用=1')
  eq(s.boards[2].groupIds[1], 2, '1a-31 board2 组引用=2')
  eq(s.teams[1].score, 0, '1a-32 teams[1].score')
  eq(s.teams[2].online, true, '1a-33 AI 队在线')
  A:finish()
end

-- 1b 合作 3/4/5/8 人：奇数尾单人全控，列宽 12/12/14/16
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 0, host = 3, players = { 3, 5, 8 },
    names = { [3] = 'a', [5] = 'b', [8] = 'c' } }))
  eq(#s.groups, 3, '1b-1 合作 3 人 = 双人组 + 单人尾 + AI')
  eq(s.groups[1].players[1], 3, '1b-2 双人组前位玩家 3')
  eq(s.groups[1].players[2], 5, '1b-3 双人组后位玩家 5')
  eq(s.groups[1].actionPlayer, 3, '1b-4 行动手=3')
  eq(s.groups[1].rotationPlayer, 5, '1b-5 旋转手=5')
  eq(s.groups[2].tag, 'P8', '1b-6 单人尾 tag=P8')
  eq(s.groups[2].role, 'single', '1b-7 单人尾 role=single')
  eq(s.groups[2].actionPlayer, 8, '1b-8 单人尾全控（行动=8）')
  eq(s.groups[2].rotationPlayer, 8, '1b-9 单人尾全控（旋转=8）')
  eq(s.groups[2].fullControl, true, '1b-10 单人尾 fullControl')
  eq(s.groups[1].fullControl, false, '1b-11 双人组常态非全控')
  eq(s.groups[2].colorIdx, 2, '1b-12 队内第二组 colorIdx=2')
  eq(s.boards[1].cols, 12, '1b-13 2 组盘 12 列')
  eq(s.boards[2].cols, 10, '1b-14 AI 盘仍 10 列')
  eq(#s.boards[1].groupIds, 2, '1b-15 board1 两组')
  A:finish()
end
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2, 3, 4 } }))
  eq(#s.groups, 3, '1b-16 合作 4 人 = 2 双人组 + AI')
  eq(s.groups[1].tag, 'P12', '1b-17 4 人组1=P12')
  eq(s.groups[2].tag, 'P34', '1b-18 4 人组2=P34')
  eq(s.groups[2].fullControl, false, '1b-19 第二组常态分工')
  eq(s.boards[1].cols, 12, '1b-20 2 组盘 12 列')
  eq(s.groups[1].colorIdx, 1, '1b-21 组1 colorIdx=1')
  eq(s.groups[2].colorIdx, 2, '1b-22 组2 colorIdx=2')
  A:finish()
end
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2, 3, 4, 5 } }))
  eq(#s.groups, 4, '1b-23 合作 5 人 = 2 双人 + 1 单人尾 + AI')
  eq(s.groups[3].tag, 'P5', '1b-24 5 人尾=P5')
  eq(s.groups[3].role, 'single', '1b-25 5 人尾单控')
  eq(s.boards[1].cols, 14, '1b-26 3 组盘 14 列')
  eq(#s.boards[1].groupIds, 3, '1b-27 board1 三组')
  A:finish()
end
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }))
  eq(#s.groups, 5, '1b-28 合作 8 人 = 4 双人 + AI')
  eq(s.boards[1].cols, 16, '1b-29 4 组盘 16 列')
  eq(s.boards[2].cols, 10, '1b-30 AI 盘 10 列')
  local xs, nActive = {}, 0
  for gid = 1, 4 do
    local g = s.groups[gid]
    eq(g.role, 'double', '1b-31 组' .. gid .. ' 双人')
    eq(g.colorIdx, gid, '1b-32 组' .. gid .. ' colorIdx')
    if g.piece then
      nActive = nActive + 1
      xs[g.piece.x] = (xs[g.piece.x] or 0) + 1
    end
  end
  eq(nActive, 4, '1b-33 盘上 4 个活动块同时出生')
  local distinct = true
  for _, n in pairs(xs) do if n > 1 then distinct = false end end
  ok(distinct, '1b-34 4 组出生槽互不重叠（槽中心均匀）')
  A:finish()
end

-- 1c 对抗 1v1/2v2/3v3/4v4
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 1, host = 5, players = { 5, 9 }, names = { [5] = '蓝', [9] = '红' } }))
  eq(#s.groups, 2, '1c-1 1v1 = 两组')
  eq(s.groups[1].team, 1, '1c-2 1v1 组1 team=1')
  eq(s.groups[2].team, 2, '1c-3 1v1 组2 team=2')
  eq(s.groups[1].tag, 'P5', '1c-4 1v1 组1 tag=P5')
  eq(s.groups[2].tag, 'P9', '1c-5 1v1 组2 tag=P9')
  eq(s.groups[1].role, 'single', '1c-6 1v1 单人全控')
  eq(s.groups[2].role, 'single', '1c-7 1v1 单人全控')
  eq(s.groups[1].fullControl, true, '1c-8 1v1 全控')
  eq(s.groups[2].fullControl, true, '1c-9 1v1 全控')
  eq(s.groups[1].board, 1, '1c-10 队1在盘1')
  eq(s.groups[2].board, 2, '1c-11 队2在盘2')
  eq(s.boards[1].cols, 10, '1c-12 1v1 盘1 10 列')
  eq(s.boards[2].cols, 10, '1c-13 1v1 盘2 10 列')
  eq(s.boards[1].kind, 'team', '1c-14 对抗盘 kind=team')
  eq(s.boards[2].kind, 'team', '1c-15 对抗盘 kind=team')
  A:finish()
end
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2, 3, 4 } }))
  eq(#s.groups, 2, '1c-16 2v2 = 每队 1 双人组')
  eq(s.groups[1].tag, 'P12', '1c-17 2v2 队1=P12')
  eq(s.groups[2].tag, 'P34', '1c-18 2v2 队2=P34')
  eq(s.groups[1].role, 'double', '1c-19 2v2 双人组')
  eq(s.groups[2].role, 'double', '1c-20 2v2 双人组')
  eq(s.boards[1].cols, 10, '1c-21 2v2 盘1 10 列（一组）')
  eq(s.boards[2].cols, 10, '1c-22 2v2 盘2 10 列（一组）')
  eq(s.groups[1].colorIdx, 1, '1c-23 队1组色 1')
  eq(s.groups[2].colorIdx, 1, '1c-24 队2组色 1')
  A:finish()
end
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2, 3, 4, 5, 6 } }))
  eq(#s.groups, 4, '1c-25 3v3 = 每队 双人+单人 = 4 组')
  eq(s.groups[1].tag, 'P12', '1c-26 3v3 队1 双人=P12')
  eq(s.groups[2].tag, 'P3', '1c-27 3v3 队1 单人=P3')
  eq(s.groups[3].tag, 'P45', '1c-28 3v3 队2 双人=P45')
  eq(s.groups[4].tag, 'P6', '1c-29 3v3 队2 单人=P6')
  eq(s.groups[2].role, 'single', '1c-30 3v3 单人组全控')
  eq(s.groups[4].role, 'single', '1c-31 3v3 单人组全控')
  eq(s.groups[1].board, 1, '1c-32 3v3 队1盘1')
  eq(s.groups[2].board, 1, '1c-33 3v3 队1盘1 第二组')
  eq(s.groups[3].board, 2, '1c-34 3v3 队2盘2')
  eq(s.groups[4].board, 2, '1c-35 3v3 队2盘2 第二组')
  eq(s.boards[1].cols, 12, '1c-36 3v3 盘1 12 列（2 活动块）')
  eq(s.boards[2].cols, 12, '1c-37 3v3 盘2 12 列（2 活动块）')
  eq(#s.boards[1].groupIds, 2, '1c-38 3v3 board1 2 组')
  eq(#s.boards[2].groupIds, 2, '1c-39 3v3 board2 2 组')
  eq(s.groups[1].colorIdx, 1, '1c-40 队1 组色 1')
  eq(s.groups[2].colorIdx, 2, '1c-41 队1 组色 2')
  eq(s.groups[3].colorIdx, 1, '1c-42 队2 组色 1')
  eq(s.groups[4].colorIdx, 2, '1c-43 队2 组色 2')
  local p1, p2 = 0, 0
  for _, g in ipairs(s.groups) do
    if g.piece then
      if g.board == 1 then p1 = p1 + 1 else p2 = p2 + 1 end
    end
  end
  eq(p1, 2, '1c-44 3v3 盘1 同时 2 活动块')
  eq(p2, 2, '1c-45 3v3 盘2 同时 2 活动块')
  A:finish()
end
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }))
  eq(#s.groups, 4, '1c-46 4v4 = 每队 2 双人组 = 4 组')
  eq(s.groups[1].tag, 'P12', '1c-47 4v4 队1 组1')
  eq(s.groups[2].tag, 'P34', '1c-48 4v4 队1 组2')
  eq(s.groups[3].tag, 'P56', '1c-49 4v4 队2 组1')
  eq(s.groups[4].tag, 'P78', '1c-50 4v4 队2 组2')
  eq(s.boards[1].cols, 12, '1c-51 4v4 盘1 12 列')
  eq(s.boards[2].cols, 12, '1c-52 4v4 盘2 12 列')
  eq(#s.boards[1].groupIds, 2, '1c-53 4v4 board1 2 组')
  eq(#s.boards[2].groupIds, 2, '1c-54 4v4 board2 2 组')
  A:finish()
end

-- 1b-2 合作 1 人（单人全控 + AI）
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 0, host = 4, players = { 4 } }))
  eq(#s.groups, 2, '1b-35 合作 1 人 = 1 单人组 + AI')
  eq(s.groups[1].tag, 'P4', '1b-36 单人组 tag=P4')
  eq(s.groups[1].role, 'single', '1b-37 单人组 role=single')
  eq(s.groups[1].fullControl, true, '1b-38 单人组全控')
  eq(s.boards[1].cols, 10, '1b-39 单人组盘 10 列')
  eq(s.boards[2].cols, 10, '1b-40 AI 盘 10 列')
  A:finish()
end

-- 1c-2 对抗奇数人数：floor(n/2) 归队1、其余队2
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2, 3 } }))
  eq(#s.groups, 2, '1c-55 3 人对抗 = 队1 单人 + 队2 双人')
  eq(s.groups[1].team, 1, '1c-56 队1 1 人')
  eq(s.groups[1].role, 'single', '1c-57 队1 单人组')
  eq(s.groups[2].team, 2, '1c-58 队2 2 人')
  eq(s.groups[2].role, 'double', '1c-59 队2 双人组')
  eq(s.groups[2].tag, 'P23', '1c-60 队2 tag=P23')
  eq(s.boards[1].cols, 10, '1c-61 队1 盘 10 列')
  eq(s.boards[2].cols, 10, '1c-62 队2 盘 10 列（1 组）')
  A:finish()
end

-- 1d 稀疏/非连续玩家号、host 校验
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 1, host = 11, players = { 7, 11, 20, 3 },
    names = { [7] = 'a', [11] = 'b', [20] = 'c', [3] = 'd' } }))
  eq(s.groups[1].players[1], 7, '1d-1 玩家号按座次（非升序）')
  eq(s.groups[1].players[2], 11, '1d-2 队1 前两名')
  eq(s.groups[1].tag, 'P711', '1d-3 tag 升序拼接')
  eq(s.groups[2].players[1], 20, '1d-4 队2 前位 20')
  eq(s.groups[2].players[2], 3, '1d-5 队2 后位 3')
  eq(s.groups[2].tag, 'P320', '1d-6 队2 tag 升序拼接')
  eq(s.host, 11, '1d-7 host 允许稀疏玩家号')
  A:finish()
end

-- 1e 非法 match 校验
do
  local A = makeArena()
  local cases = {
    { { }, '空 match' },
    { { players = {}, mode = 0, host = 1 }, '空 players' },
    { { players = { 1, 1 }, mode = 0, host = 1 }, '重复玩家号' },
    { { players = { 1, 'x' }, mode = 0, host = 1 }, '非数字玩家号' },
    { { players = { 1, 2 }, mode = 0, host = 3 }, 'host 不在 players' },
    { { players = { 1 }, mode = 1, host = 1 }, '对抗只有 1 人' },
    { { players = { 1, 2 }, mode = 2, host = 1 }, 'mode 非法' },
    { { players = { 1, 2 }, mode = 0, host = 1, stage = 'SETTLE' }, 'begin 不接受 SETTLE' },
    { { players = { 1, 2 }, mode = 0, host = 1, id = 0 }, 'id 非正' },
    { { players = { 1, 2 }, mode = 0, host = 1, round = -1 }, 'round 非正' },
  }
  for i = 1, #cases do
    local okB, why, detail = A:begin(cases[i][1])
    ok(okB == false and why == 'bad-match', '1e-' .. i .. ' 拒绝非法 match：' .. cases[i][2], tostring(why))
  end
  ok(A:isActive() == false, '1e-11 非法 begin 不留下活动场')
  local okB = A:begin(baseMatch({ id = 9, round = 2 }))
  ok(okB == true, '1e-12 失败后可正常 begin 合法场')
  eq(A:activeMatchId(), 9, '1e-13 activeMatchId=9')
  A:finish()
end

---------------------------------------------------------------------------
-- 2 输入权限、角色、同拍到达顺序、旧包
---------------------------------------------------------------------------
-- 2a 岗位权限：双人组行动手=移动/下落，旋转手=旋转/存取/技能
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 } }))
  local x0 = s.groups[1].piece.x
  eq(A:input(1, 'left'), true, '2a-1 行动手 left 入队')
  A:step(0)
  local ev = A:drainEvents()
  local inp = firstEvent(ev, 'input')
  eq(inp.ok, true, '2a-2 行动手 left 生效')
  eq(A:snapshot().groups[1].piece.x, x0 - 1, '2a-3 行动手 left 移一格')
  eq(A:input(1, 'rot'), true, '2a-4 行动手 rot 入队（执行时判权限）')
  A:step(0)
  inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, false, '2a-5 行动手 rot 被拒')
  eq(inp.reason, 'role', '2a-6 拒绝原因 role')
  eq(A:snapshot().groups[1].piece.rot, 0, '2a-7 行动手 rot 未改变朝向')
  -- 旋转手 rot 成功
  eq(A:input(2, 'rot'), true, '2a-8 旋转手 rot 入队')
  A:step(0)
  inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, true, '2a-9 旋转手 rot 生效')
  eq(A:snapshot().groups[1].piece.rot, 1, '2a-10 旋转手 rot 改朝向')
  -- 旋转手 left 被拒
  local px = A:snapshot().groups[1].piece.x
  A:input(2, 'left'); A:step(0)
  inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, false, '2a-11 旋转手 left 被拒')
  eq(inp.reason, 'role', '2a-12 拒绝原因 role')
  eq(A:snapshot().groups[1].piece.x, px, '2a-13 旋转手 left 未移动')
  -- 旋转手 hold 成功（空槽存入当前块并出下一块）
  local curName = A:snapshot().groups[1].piece.name
  local nxtName = A:snapshot().groups[1].nextName
  A:input(2, 'hold'); A:step(0)
  ev = A:drainEvents()
  inp = firstEvent(ev, 'input')
  eq(inp.ok, true, '2a-14 旋转手 hold 生效')
  local sg = A:snapshot().groups[1]
  eq(sg.holdName, curName, '2a-15 空槽存入当前块')
  eq(sg.piece.name, nxtName, '2a-16 出下一块（nextName）')
  eq(sg.canHold, false, '2a-17 本次落子已用 hold')
  ok(firstEvent(ev, 'hold') ~= nil, '2a-18 产生 hold 事件')
  -- 行动手 hold 被拒
  A:input(1, 'hold'); A:step(0)
  inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, false, '2a-19 行动手 hold 被拒')
  eq(inp.reason, 'role', '2a-20 行动手 hold 原因 role')
  A:finish()
end

-- 2b 单人组全控；1v1 各控自己盘
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 0, host = 3, players = { 3, 5, 8 } }))
  local g1x = s.groups[1].piece.x
  local g2x = s.groups[2].piece.x
  eq(A:input(8, 'left'), true, '2b-1 单人尾玩家 left')
  A:step(0)
  local inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, true, '2b-2 单人尾 left 生效')
  eq(A:snapshot().groups[2].piece.x, g2x - 1, '2b-3 单人尾自己的块移动')
  eq(A:snapshot().groups[1].piece.x, g1x, '2b-4 不影响双人组块')
  eq(A:input(8, 'rot'), true, '2b-5 单人尾 rot')
  A:step(0)
  inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, true, '2b-6 单人尾 rot 生效')
  eq(A:snapshot().groups[2].piece.rot, 1, '2b-7 单人尾朝向改变')
  eq(A:input(8, 'hold'), true, '2b-8 单人尾 hold')
  A:step(0)
  inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, true, '2b-9 单人尾 hold 生效')
  A:finish()
end
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2 } }))
  local x1, x2 = s.groups[1].piece.x, s.groups[2].piece.x
  A:input(1, 'left'); A:input(2, 'right'); A:step(0)
  local snap = A:snapshot()
  eq(snap.groups[1].piece.x, x1 - 1, '2b-10 1v1 P1 操作只影响盘1')
  eq(snap.groups[2].piece.x, x2 + 1, '2b-11 1v1 P2 操作只影响盘2')
  A:finish()
end

-- 2c 同拍到达顺序（技能期全控）：左移撞墙 + 右移，先后决定最终列
do
  local function runOrder(order, seed)
    local A = makeArena({ seed = 2 })
    local s = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
    eq(s.groups[1].piece.name, 'I', '2c-0 seed=2 首块 I')
    A:setCharge(1, 40)
    A:input(2, 'skill'); A:step(0)
    A:drainEvents()
    -- 移到最左 x=1（I 横向宽 4）
    A:input(1, 'left'); A:input(1, 'left'); A:input(1, 'left'); A:step(0)
    A:drainEvents()
    eq(A:snapshot().groups[1].piece.x, 1, '2c-1 已到最左列 x=1')
    local queue = {}
    for i = 1, #order do queue[#queue + 1] = order[i] end
    for i = 1, #queue do A:input(queue[i][1], queue[i][2]) end
    A:step(0)
    local evs = A:drainEvents()
    local orderSeen = {}
    for _, e in ipairs(evs) do
      if e.type == 'input' then orderSeen[#orderSeen + 1] = e.player end
    end
    local finalX = A:snapshot().groups[1].piece.x
    A:finish()
    return finalX, orderSeen
  end
  local xA, orderA = runOrder({ { 1, 'left' }, { 2, 'right' } })
  local xB, orderB = runOrder({ { 2, 'right' }, { 1, 'left' } })
  eq(orderA[1], 1, '2c-2 顺序 A：先 P1 后 P2（事件顺序=到达顺序）')
  eq(orderA[2], 2, '2c-3 顺序 A：输入事件保持到达顺序')
  eq(orderB[1], 2, '2c-4 顺序 B：先 P2 后 P1')
  eq(xA, 2, '2c-5 顺序 A（先撞墙左移、后右移）最终 x=2')
  eq(xB, 1, '2c-6 顺序 B（先右移、后有效左移）最终 x=1')
  ok(xA ~= xB, '2c-7 同拍输入最终状态由到达顺序决定（后到者在前一动作结果上生效）')
end

-- 2d 动作词表/别名/数字码/非法输入/离线/旧包
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, id = 10, round = 3 }))
  -- 数字码：1=left, 5=rot
  local x0 = s.groups[1].piece.x
  eq(A:input(1, ARENA.ACT.LEFT), true, '2d-1 数字码 left 入队')
  A:step(0)
  local inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, true, '2d-2 数字码 left 生效')
  eq(A:snapshot().groups[1].piece.x, x0 - 1, '2d-3 数字码 left 移一格')
  eq(A:input(2, 'rotate'), true, '2d-4 别名 rotate 接受')
  A:step(0)
  eq(firstEvent(A:drainEvents(), 'input').ok, true, '2d-5 rotate 生效')
  eq(A:input(2, 'skill1'), true, '2d-6 别名 skill1 接受（充能不足时执行拒绝）')
  A:step(0)
  inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, false, '2d-7 skill1 充能不足被拒')
  ok(inp.reason == 'charge' or inp.reason == 'not-ready', '2d-8 拒绝原因 charge/not-ready', inp.reason)
  eq(A:input(1, 'leftUp'), true, '2d-9 leftUp 接受为无副作用清理')
  A:step(0)
  inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, true, '2d-10 leftUp ok=true')
  eq(A:input(1, 'bogus'), false, '2d-11 未知动作拒绝')
  eq(select(2, A:input(1, 'bogus')), 'bad-action', '2d-12 未知动作原因 bad-action')
  eq(select(2, A:input(999, 'left')), 'not-in-match', '2d-13 非本场玩家拒绝')
  eq(A:input(1, 'left', nil, { matchId = 9, round = 3 }), false, '2d-14 旧 matchId 拒绝')
  eq(select(2, A:input(1, 'left', nil, { matchId = 10, round = 2 })), 'stale', '2d-15 旧 round 拒绝')
  eq(A:input(1, 'left', nil, { matchId = 10, round = 3 }), true, '2d-16 当前 matchId/round 接受')
  -- 第三参传 seq 兼容（sync 写法）
  eq(A:input(1, 'left', 7), true, '2d-17 第三参 numeric seq 兼容')
  eq(A:input(1, 'left', nil, 10, 3), true, '2d-17a 五参写法 (matchId, round) 兼容')
  eq(select(2, A:input(1, 'left', nil, 10, 2)), 'stale', '2d-17b 五参写法旧 round 拒绝')
  eq(select(2, A:input(1, 'left', nil, 9, 3)), 'stale', '2d-17c 五参写法旧 matchId 拒绝')
  A:step(0)
  local evs = A:drainEvents()
  local seqSeen = false
  for _, e in ipairs(evs) do
    if e.type == 'input' and e.seq == 7 then seqSeen = true end
  end
  ok(seqSeen, '2d-18 seq 记录进事件（不做重排）')
  -- isCurrent 辅助
  eq(A:isCurrent(10, 3), true, '2d-19 isCurrent 当前轮次')
  eq(A:isCurrent(10, 2), false, '2d-20 isCurrent 旧轮次 false')
  eq(A:isCurrent(9), false, '2d-21 isCurrent 旧场 false')
  A:finish()
end

-- 2e 离线/接管/重连（双人组）
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  eq(s.groups[1].fullControl, false, '2e-1 常态双人组非全控')
  eq(A:input(1, 'rot'), true, '2e-2 常态行动手 rot 入队')
  A:step(0)
  eq(firstEvent(A:drainEvents(), 'input').ok, false, '2e-3 常态行动手 rot 被拒')
  -- 旋转手掉线：行动手接管全控
  local okOff = A:setOffline(2, true)
  eq(okOff, true, '2e-4 setOffline(2,true)')
  local snap = A:snapshot()
  eq(snap.groups[1].fullControl, true, '2e-5 一人掉线→剩余者全控')
  eq(snap.groups[1].takeover, true, '2e-6 takeover=true')
  eq(snap.groups[1].offline, false, '2e-7 组未离线（仍有一人在线）')
  eq(snap.groups[1].state, 'active', '2e-8 组仍 active')
  eq(#snap.groups[1].offlinePlayers, 1, '2e-9 offlinePlayers 记录掉线者')
  eq(snap.groups[1].offlinePlayers[1], 2, '2e-10 offlinePlayers[1]=2')
  local evOff = A:drainEvents()
  ok(firstEvent(evOff, 'offline') ~= nil and firstEvent(evOff, 'offline').takeover == true,
    '2e-11 offline 事件 takeover=true')
  eq(A:input(2, 'left'), false, '2e-12 离线玩家输入直接拒绝')
  eq(select(2, A:input(2, 'left')), 'offline', '2e-13 拒绝原因 offline')
  local rot0 = A:snapshot().groups[1].piece.rot
  A:input(1, 'rot'); A:step(0)
  local inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, true, '2e-14 接管后行动手可旋转')
  eq(A:snapshot().groups[1].piece.rot, (rot0 + 1) % 4, '2e-15 旋转生效')
  eq(A:input(1, 'hold'), true, '2e-16 接管后可 hold')
  A:step(0)
  eq(firstEvent(A:drainEvents(), 'input').ok, true, '2e-17 接管后 hold 生效')
  -- 重连：恢复常态分工
  eq(A:setOffline(2, false), true, '2e-18 旋转手重连')
  snap = A:snapshot()
  eq(snap.groups[1].fullControl, false, '2e-19 重连后恢复常态分工')
  eq(snap.groups[1].takeover, false, '2e-20 takeover=false')
  eq(#snap.groups[1].offlinePlayers, 0, '2e-21 offlinePlayers 清空')
  ok(firstEvent(A:drainEvents(), 'online') ~= nil, '2e-22 online 事件')
  A:input(1, 'rot'); A:step(0)
  eq(firstEvent(A:drainEvents(), 'input').ok, false, '2e-23 重连后行动手 rot 再次被拒')
  A:finish()
end

-- 2f 双掉线：块抹去、组退役、盘空结算；不回归
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  local pieceCells = s.groups[1].piece.cells
  local beforeCells = s.boards[1].cells
  local wasStacked = false
  for _, cell in ipairs(pieceCells) do
    if beforeCells[cell.row][cell.col] ~= 0 then wasStacked = true end
  end
  eq(wasStacked, false, '2f-0 初始活动块不重叠堆叠')
  A:setOffline(1, true)
  eq(A:snapshot().result, nil, '2f-1 只掉一人不结算')
  A:setOffline(2, true)
  local snap = A:snapshot()
  eq(A:isActive(), true, '2f-2 结算后场仍占用（等待 finish）')
  eq(snap.groups[1].offline, true, '2f-3 双掉线组离线')
  eq(snap.groups[1].active, false, '2f-4 双掉线组停摆')
  eq(snap.groups[1].state, 'offline', '2f-5 group.state=offline')
  eq(snap.groups[1].piece, nil, '2f-6 活动块已抹去')
  eq(snap.groups[1].fullControl, false, '2f-7 离线组无全控')
  eq(snap.result ~= nil, true, '2f-8 盘上 0 活跃组→结算')
  eq(snap.result.winner, 2, '2f-9 玩家盘全掉线→AI 队(2)胜')
  eq(snap.result.reason, 'offline', '2f-10 reason=offline')
  eq(snap.result.board, 1, '2f-11 输盘 board=1')
  eq(snap.result.loserTeam, 1, '2f-12 loserTeam=1')
  eq(snap.stage, 'SETTLE', '2f-13 stage=SETTLE')
  -- 活动块未写入堆叠/未消行：盘面与初始相同（只可能被清空的是活动块，不在 cells 里）
  eq(deepEq(snap.boards[1].cells, beforeCells), true, '2f-14 抹去不入堆、不消行')
  eq(A:step(0), false, '2f-15 结算后 step 停止推进')
  eq(select(2, A:step(0)), 'settled', '2f-16 step 原因 settled')
  eq(A:input(2, 'left'), false, '2f-17 结算后输入拒绝')
  local okRe = A:setOffline(2, false)
  eq(okRe, false, '2f-18 整组退役后重连拒绝')
  eq(select(2, A:setOffline(2, false)), 'no-rejoin', '2f-19 原因 no-rejoin')
  A:finish()
end
-- 2g 3v3：一组双掉线不停赛，另一组仍活跃；全队都离线才结算
do
  local A = makeArena()
  local s = start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2, 3, 4, 5, 6 }, matchSeconds = 60 }))
  A:setOffline(1, true)
  A:setOffline(2, true)
  local snap = A:snapshot()
  eq(snap.result, nil, '2g-1 队1 双人组全掉线但单人组在场→不结算')
  eq(snap.groups[1].active, false, '2g-2 双人组停摆')
  eq(snap.groups[2].active, true, '2g-3 单人组仍活跃')
  eq(snap.boards[1].over, false, '2g-4 盘未 over')
  A:setOffline(3, true)
  snap = A:snapshot()
  eq(snap.result ~= nil, true, '2g-5 队1 全部离线→结算')
  eq(snap.result.winner, 2, '2g-6 队2 胜')
  eq(snap.result.reason, 'offline', '2g-7 reason=offline')
  A:finish()
end
-- 2h 1v1 单人掉线：直接结算
do
  local A = makeArena()
  start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  A:setOffline(1, true)
  local snap = A:snapshot()
  eq(snap.result ~= nil, true, '2h-1 1v1 单人掉线→结算')
  eq(snap.result.winner, 2, '2h-2 对手胜')
  eq(snap.result.reason, 'offline', '2h-3 reason=offline')
  A:finish()
end

-- 2i 阶段：PLAY 冻结，setStage RUN 启动；SETTLE 冻结
do
  local A = makeArena()
  local okB, s = A:begin(baseMatch({ mode = 0, host = 1, players = { 1, 2 }, stage = 'PLAY', matchSeconds = 5 }))
  ok(okB == true, '2i-1 begin stage=PLAY 成功')
  eq(s.stage, 'PLAY', '2i-2 stage=PLAY')
  eq(s.clock.running, false, '2i-3 PLAY 时钟不走')
  eq(A:input(1, 'left'), false, '2i-4 PLAY 输入拒绝')
  eq(select(2, A:input(1, 'left')), 'not-running', '2i-5 原因 not-running')
  eq(A:step(0.1), false, '2i-6 PLAY step 不推进')
  eq(A:snapshot().clock.left, 5, '2i-7 PLAY 时钟不减')
  eq(A:setStage('RUN'), true, '2i-8 setStage RUN')
  eq(A:snapshot().stage, 'RUN', '2i-9 stage=RUN')
  eq(A:snapshot().clock.running, true, '2i-10 RUN 时钟启动')
  eq(A:input(1, 'left'), true, '2i-11 RUN 输入接受')
  A:step(1)
  eq(A:snapshot().clock.left, 4, '2i-12 RUN 时钟递减')
  eq(A:setStage('SETTLE'), true, '2i-13 外部 setStage SETTLE')
  eq(A:snapshot().stage, 'SETTLE', '2i-14 stage=SETTLE')
  eq(A:step(1), false, '2i-15 外部 SETTLE 后不推进')
  A:finish()
end

---------------------------------------------------------------------------
-- 3 core_arena_board 单盘几何（R1/R2/R3/R4/R5/R6）
---------------------------------------------------------------------------
local function makeAB(opts)
  opts = opts or {}
  return AB.new({
    pieces = PIECES, boardModule = BOARD, rows = ROWS,
    garbageColor = GRAY, holeRng = opts.holeRng or { rand = function(n) return 1 end },
  })
end

-- 3a 出生槽：单组与 core_pieces.spawnX 同式；多组均匀且不重叠
do
  local B = makeAB()
  local b = B.newBoard({ cols = 10, groupIds = { 1 } })
  local same = true
  for _, name in ipairs({ 'I', 'O', 'T', 'S', 'Z', 'J', 'L' }) do
    local x = B.slotX(b, 1, PIECES.nOf(name))
    if x ~= PIECES.spawnX(name) then same = false end
  end
  ok(same, '3a-1 单组出生槽 = core_pieces.spawnX（7 种方块）')
  local b2 = B.newBoard({ cols = 12, groupIds = { 1, 2 } })
  local x1 = B.slotX(b2, 1, 3)
  local x2 = B.slotX(b2, 2, 3)
  eq(x1, 2, '3a-2 12 列 2 组 槽1 T x=2')
  eq(x2, 8, '3a-3 12 列 2 组 槽2 T x=8')
  local b3 = B.newBoard({ cols = 16, groupIds = { 1, 2, 3, 4 } })
  local xs = {}
  for g = 1, 4 do xs[g] = B.slotX(b3, g, 4) end
  eq(xs[1], 1, '3a-4 16 列 4 组 I 槽1 x=1')
  eq(xs[2], 5, '3a-5 16 列 4 组 I 槽2 x=5')
  eq(xs[3], 9, '3a-6 16 列 4 组 I 槽3 x=9')
  eq(xs[4], 13, '3a-7 16 列 4 组 I 槽4 x=13')
end

-- 3b R1 活动块空中碰撞 + R2 被队友托住不锁
do
  local B = makeAB()
  local b = B.newBoard({ cols = 12, groupIds = { 1, 2 } })
  local p1, w1 = B.spawn(b, 1, 'T')
  eq(w1, 'ok', '3b-1 组1 出生')
  eq(p1.x, 2, '3b-2 组1 T 出生 x=2')
  local p2, w2 = B.spawn(b, 2, 'O')
  eq(w2, 'ok', '3b-3 组2 出生')
  eq(p2.x, 9, '3b-4 组2 O 出生 x=9')
  -- 组2 左移到 x=5 可行；再左移一格会撞组1（T 占 cols2..4 rows1..2）
  for _ = 1, 4 do ok(B.move(b, 2, -1), '3b-5 组2 左移一格') end
  eq(b.pieces[2].x, 5, '3b-6 组2 到 x=5')
  ok(B.collidesPieces(b, b.pieces[2].cells, 4, 1, 2), '3b-7 预测 x=4 与组1 重叠')
  eq(B.move(b, 2, -1), false, '3b-8 R1 组2 不能再左移（空中互撞）')
  eq(b.pieces[2].x, 5, '3b-9 组2 位置不变')
  -- 移回 slot2，硬降组1 到底
  for _ = 1, 4 do B.move(b, 2, 1) end
  eq(b.pieces[2].x, 9, '3b-10 组2 回 x=9')
  local d1 = B.hardDrop(b, 1)
  eq(d1, 18, '3b-11 T 从 y=1 落到 y=19（18 格）')
  eq(b.pieces[1].y, 19, '3b-12 组1 落底 y=19')
  -- 组2 移到组1 正上方：O 宽2 与 T 底行 cols2..4；x=2 覆盖 cols2..3
  for _ = 1, 7 do B.move(b, 2, -1) end
  eq(b.pieces[2].x, 2, '3b-13 组2 移到 x=2')
  local d2 = B.hardDrop(b, 2)
  eq(d2, 16, '3b-14 O 落在组1 上方（y=17，16 格）')
  eq(b.pieces[2].y, 17, '3b-15 组2 被托住 y=17')
  eq(B.canLock(b, 2), false, '3b-16 R2 被队友托住不能锁')
  eq(B.canMove(b, 2, 0, 1), false, '3b-17 被托住不能下移')
  -- 组1 右移一格：O 立即下方空出（row19 cols2-3 无支撑）→ 可落 1 格到 y=18，但 row20 col3 仍是 T，落底后又被托住
  eq(B.move(b, 1, 1), true, '3b-18 组1 右移一格')
  eq(B.canLock(b, 2), true, '3b-19 当前位置下方无支撑→R2 解除（可锁）')
  eq(B.canMove(b, 2, 0, 1), true, '3b-20 支撑移开→可以下落')
  local d3 = B.hardDrop(b, 2)
  eq(d3, 1, '3b-21 组2 再落 1 格（row20 col3 仍被 T 占）')
  eq(b.pieces[2].y, 18, '3b-22 组2 落到 y=18（rows18-19）')
  eq(B.canLock(b, 2), false, '3b-23 落下后被 row20 col3 的 T 托住→再次不能锁')
  -- 组1 再右移一格：T 底行 cols4-6，完全离开 O 的 cols2-3
  eq(B.move(b, 1, 1), true, '3b-24 组1 再右移一格')
  eq(B.canLock(b, 2), true, '3b-25 支撑完全移开→可以锁')
  local d4 = B.hardDrop(b, 2)
  eq(d4, 1, '3b-26 组2 再落 1 格到底')
  eq(b.pieces[2].y, 19, '3b-27 组2 落底 y=19')
  eq(B.canLock(b, 2), true, '3b-28 落底后可锁')
  local resLock = B.settleLock(b, 2)
  eq(resLock.cleared, 0, '3b-29 落底锁定无消行')
  eq(b.pieces[2], nil, '3b-30 锁后组2 离场')
end

-- 3c R3 消行：整行全宽才消、归属触发块、其它活动块按「消行在其下方」下移、遇阻即停
do
  local B = makeAB()
  local b = B.newBoard({ cols = 12, groupIds = { 1, 2 } })
  B.spawn(b, 1, 'O') -- x=3, cols3-4
  B.spawn(b, 2, 'O') -- x=9, cols9-10
  -- 第 19/20 行除 cols3-4 外填满：组1 O 硬降后填满两行，消 2 行
  for _, r in ipairs({ 19, 20 }) do
    for c = 1, 12 do
      if c ~= 3 and c ~= 4 then b.cells[r][c] = COLOR1 end
    end
  end
  local d = B.hardDrop(b, 1)
  eq(d, 18, '3c-1 O 硬降 18 格')
  eq(b.pieces[1].y, 19, '3c-2 O 落在 y=19（rows19-20）')
  local y2Before = b.pieces[2].y
  local res = B.settleLock(b, 1)
  eq(res.cleared, 2, '3c-3 消 2 行（整行全宽）')
  eq(res.rows[1], 19, '3c-4 记录消行号 19')
  eq(res.rows[2], 20, '3c-5 记录消行号 20')
  eq(b.pieces[1], nil, '3c-6 触发块已并入堆叠/离场')
  eq(b.pieces[2].y, y2Before + 2, '3c-7 组2 下移 2 格（消行在其下方）')
  eq(#res.shifted, 1, '3c-8 shifted 报告 1 个块')
  eq(res.shifted[1].group, 2, '3c-9 shifted 组=2')
  eq(res.shifted[1].rows, 2, '3c-10 shifted 行数=2')
  -- 消行后底部应为空（两行全消，上方空行补顶）
  local bottomEmpty = true
  for c = 1, 12 do
    if b.cells[19][c] ~= 0 or b.cells[20][c] ~= 0 then bottomEmpty = false end
  end
  ok(bottomEmpty, '3c-11 两行全消后底部清空')
end
do
  local B = makeAB()
  local b = B.newBoard({ cols = 12, groupIds = { 1, 2 } })
  B.spawn(b, 1, 'O') -- x=3
  B.spawn(b, 2, 'T') -- x=8（12 列槽2）
  for _, r in ipairs({ 19, 20 }) do
    for c = 1, 12 do
      if c ~= 3 and c ~= 4 then b.cells[r][c] = COLOR1 end
    end
  end
  -- 组2 的 T 在 y=1（row1 col10 / row2 cols9-11）；在 row1 col9 放堆叠（不压住 T），
  -- 消 2 行后原 row1 下移到 row3 col9 → T 从 y=1 想下移 1 到 y=2（rows2-3 含 row3 col9）被挡
  b.cells[1][9] = COLOR1
  B.hardDrop(b, 1)
  local res = B.settleLock(b, 1)
  eq(res.cleared, 2, '3c-12 第二盘同样消 2 行')
  eq(b.pieces[2].y, 1, '3c-13 消行后原 row1 堆叠落到 row3→组2 下移 0 格（遇阻即停）')
  eq(#res.shifted, 0, '3c-14 无实际下移时 shifted 为空')
end

-- 3d R4 出生：堆叠占位=stack；其它活动块占位=busy；空出后成功
do
  local B = makeAB()
  local b = B.newBoard({ cols = 12, groupIds = { 1, 2 } })
  -- 堆叠占位：T 在槽1 x=2，第 1 行第 3 列是其格
  b.cells[1][3] = COLOR1
  local p, why = B.spawn(b, 1, 'T')
  eq(p, nil, '3d-1 堆叠占 spawn 位→不生成')
  eq(why, 'stack', '3d-2 原因 stack（整盘 over 由调用方置）')
  eq(b.over, false, '3d-3 spawn 本身不改 over（调用方结算）')
  -- 活动块占位：先把组2 块移到槽1 的出生位
  local B2 = makeAB()
  local b2 = B2.newBoard({ cols = 12, groupIds = { 1, 2 } })
  local q = B2.spawn(b2, 2, 'T') -- x=8
  for _ = 1, 6 do B2.move(b2, 2, -1) end
  eq(b2.pieces[2].x, 2, '3d-4 组2 块移到槽1 出生位')
  local p1, why1 = B2.spawn(b2, 1, 'T')
  eq(p1, nil, '3d-5 其它活动块占位→不生成')
  eq(why1, 'busy', '3d-6 原因 busy（等待，不消耗队列）')
  -- 移开组2 后成功
  for _ = 1, 6 do B2.move(b2, 2, 1) end
  local p2, why2 = B2.spawn(b2, 1, 'T')
  ok(p2 ~= nil and why2 == 'ok', '3d-7 空出后出生成功')
  eq(p2.x, 2, '3d-8 出生在自身槽位 x=2')
  -- 出生槽固定：组2 空位仍 x=8
  local p3, why3 = B2.spawn(b2, 2, 'O')
  eq(p3, nil, '3d-9 组2 已有块时重复 spawn 返回 busy')
  eq(why3, 'busy', '3d-10 重复 spawn 原因 busy')
end

-- 3e R5 多组出生槽（16 列 4 组 I/T 同时出生不重叠）
do
  local B = makeAB()
  local b = B.newBoard({ cols = 16, groupIds = { 1, 2, 3, 4 } })
  local okAll = true
  for g = 1, 4 do
    local p, why = B.spawn(b, g, 'T')
    if not p or why ~= 'ok' then okAll = false end
  end
  ok(okAll, '3e-1 16 列 4 组 T 全部出生成功（槽位不互卡）')
  local xs = {}
  for g = 1, 4 do
    xs[g] = b.pieces[g].x
    eq(b.pieces[g].y, 1, '3e-2 组' .. g .. ' 出生 y=1')
  end
  ok(xs[1] < xs[2] and xs[2] < xs[3] and xs[3] < xs[4], '3e-3 出生槽从左到右单调')
  eq(xs[1], 1, '3e-4 组1 x=1')
  eq(xs[4], 13, '3e-5 组4 x=13')
end

-- 3f R6 垃圾行：底行追加带 1 洞、活动块被顶起、y=1 仍碰撞→embedded
do
  local B = makeAB({ holeRng = { rand = function(n) return 3 end } })
  local b = B.newBoard({ cols = 10, groupIds = { 1 } })
  local p = B.spawn(b, 1, 'T') -- x=4, y=1
  eq(p.x, 4, '3f-1 T 在 10 列居中 x=4')
  -- 活动块在 y=10，堆叠 row12 cols4-6：加 1 行垃圾 → 堆叠上移到 row11，撞到块底行 (y=10 → rows10-11)
  b.pieces[1].y = 10
  for c = 4, 6 do b.cells[12][c] = COLOR1 end
  local res = B.raiseGarbage(b, 1)
  eq(res.n, 1, '3f-2 garbage n=1')
  eq(res.holes[1], 3, '3f-3 洞位来自注入 rng=3')
  eq(#res.embedded, 0, '3f-4 未嵌入')
  eq(b.pieces[1].y, 9, '3f-5 活动块被顶起回退 1 格（y=10→9，不碰撞）')
  eq(garbageHole(b.cells[20], 10), 3, '3f-6 底行是 1 洞垃圾（洞列 3）')
  eq(b.garbage, 1, '3f-7 board.garbage 计数=1')
  -- 2 行垃圾：底两行都是 1 洞垃圾
  local b2 = B.newBoard({ cols = 10, groupIds = { 1 } })
  B.spawn(b2, 1, 'T')
  local res2 = B.raiseGarbage(b2, 2)
  eq(res2.n, 2, '3f-8 一次加 2 行')
  eq(garbageHole(b2.cells[19], 10), 3, '3f-9 row19 垃圾洞列 3')
  eq(garbageHole(b2.cells[20], 10), 3, '3f-10 row20 垃圾洞列 3')
  -- 嵌入：块在 y=1，堆叠 row3 正好在块下方；加 1 行把 row3 顶到 row2 → 与块重叠，y=1 无法再退
  local b3 = B.newBoard({ cols = 10, groupIds = { 1 } })
  B.spawn(b3, 1, 'T') -- x=4, rows1-2: row1 col5, row2 cols4-6
  for c = 4, 6 do b3.cells[3][c] = COLOR1 end
  local res3 = B.raiseGarbage(b3, 1, { rand = function() return 1 end })
  eq(res3.n, 1, '3f-11 嵌入场景加 1 行')
  eq(#res3.embedded, 1, '3f-12 y=1 仍碰撞→embedded 报告 1 组')
  eq(res3.embedded[1], 1, '3f-13 embedded 组=1')
  eq(b3.pieces[1].y, 1, '3f-14 嵌入块停在 y=1')
  eq(res3.holes[1], 1, '3f-15 嵌入场景使用传入 rng 洞列 1')
end

-- 3g 技能删行辅助：contentRows / shiftPiecesDown 逐格遇阻即停；ghost
do
  local B = makeAB()
  local b = B.newBoard({ cols = 12, groupIds = { 1, 2 } })
  B.spawn(b, 1, 'T') -- x=2, rows1-2
  b.cells[20][1] = COLOR1
  b.cells[18][2] = COLOR1
  local rows = B.contentRows(b)
  eq(#rows, 2, '3g-1 contentRows 只列有内容行')
  eq(rows[1], 20, '3g-2 自底向上首个=20')
  eq(rows[2], 18, '3g-3 跳过空行 19，次个=18')
  -- 无阻挡：shiftPiecesDown 2 → T 从 y=1 下移到 y=3
  local sh = B.shiftPiecesDown(b, 2)
  eq(b.pieces[1].y, 3, '3g-4 无阻挡下移 2 格（y=1→3）')
  eq(#sh, 1, '3g-5 shifted 记录 1 个组')
  eq(sh[1].rows, 2, '3g-6 shifted rows=2')
  -- 有阻挡：T 在 y=1，row4 cols2-4 有堆叠；下移 1 到 y=2 行 2-3 可行，再下移撞 row4 → 停
  local B2 = makeAB()
  local b2 = B2.newBoard({ cols = 12, groupIds = { 1 } })
  B2.spawn(b2, 1, 'T') -- x=2: row1 col3, row2 cols2-4
  for c = 5, 7 do b2.cells[4][c] = COLOR1 end
  local sh2 = B2.shiftPiecesDown(b2, 2)
  eq(b2.pieces[1].y, 2, '3g-7 遇阻即停：只下移 1 格（y=2）')
  eq(sh2[1].rows, 1, '3g-8 shifted rows=1')
  -- ghost：空盘 I 横放，落点 y=19（row20），cells 全在 row20
  local gb = B.newBoard({ cols = 10, groupIds = { 1 } })
  B.spawn(gb, 1, 'I')
  local gh = B.ghost(gb, 1)
  eq(gh.x, 4, '3g-9 ghost x=4')
  eq(gh.y, 19, '3g-10 ghost y=19（I 横放底行 row20）')
  eq(gh.cells[1].row, 20, '3g-11 ghost cells row=20')
  eq(gh.cells[1].col, 4, '3g-12 ghost cells col=4')
end

---------------------------------------------------------------------------
-- 4 合作：消行垃圾、共享技能、B2B、干燥垃圾、等待出块、AI
---------------------------------------------------------------------------
local function verticalIClear(n, seed, matchOver)
  local A = makeArena({ seed = seed or 2 })
  start(A, baseMatch(matchOver or { mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  local grid = blankGrid(10, ROWS)
  local rows = {}
  for r = ROWS - n + 1, ROWS do rows[#rows + 1] = r end
  fillRowsExcept(grid, rows, { [5] = true }, COLOR1)
  A:setBoardCells(1, grid)
  A:input(2, 'rot')
  A:input(1, 'left')
  for _ = 1, 16 do A:input(1, 'soft') end
  A:input(1, 'hard')
  A:step(0)
  local ev = A:drainEvents()
  return A, A:snapshot(), ev
end

-- 4a 合作 2 人：2 消 → 消行归属/得分/充能 35/送 AI 1 行
do
  local s0 = start(makeArena({ seed = 2 }), baseMatch({ matchSeconds = 60 }))
  eq(s0.groups[1].piece.name, 'I', '4a-0 seed=2 玩家组首块 I（core_rng 同序）')
  eq(s0.groups[1].skillDuration, 10, '4a-1 技能等级 1 时长 10s')
  eq(s0.groups[1].piece.color, CFG.SHAPES.I.color, '4a-2 活动块颜色=CFG.SHAPES.I.color')
  local A, s, ev = verticalIClear(2)
  local clear = firstEvent(ev, 'clear')
  ok(clear ~= nil, '4a-3 产生 clear 事件')
  eq(clear.n, 2, '4a-4 消 2 行')
  eq(clear.score, 300, '4a-5 2 消基础分 300（Lv1）')
  eq(clear.lines, 2, '4a-6 lines=2')
  eq(clear.level, 1, '4a-7 level=1')
  eq(clear.combo, 1, '4a-8 combo=1')
  eq(clear.b2b, false, '4a-9 b2b=false')
  eq(clear.group, 1, '4a-10 消行记在触发组 1')
  local g1 = s.groups[1]
  eq(g1.score, 316, '4a-11 组1 得分=软降16+消行300')
  eq(g1.lines, 2, '4a-12 组1 lines=2')
  eq(g1.charge, 35, '4a-13 统一充能表：2 消 = 34 + 落块1 = 35')
  eq(g1.skillState, 'charging', '4a-14 35<40 仍 charging')
  eq(g1.canSkill, false, '4a-15 不能放技能')
  eq(g1.holdName, nil, '4a-16 未用 hold')
  eq(g1.piece ~= nil, true, '4a-17 锁定后已出下一块')
  eq(s.boards[1].cells[19][5], CFG.SHAPES.I.color, '4a-18 消行上方 I 残留下移到 row19 col5')
  eq(s.boards[1].cells[20][5], CFG.SHAPES.I.color, '4a-19 消行上方 I 残留下移到 row20 col5')
  -- 垃圾送往 AI 盘
  local gar = firstEvent(ev, 'garbage')
  ok(gar ~= nil, '4a-20 产生 garbage 事件')
  eq(gar.kind, 'send', '4a-21 kind=send')
  eq(gar.board, 2, '4a-22 合作垃圾落点=AI 盘 board2')
  eq(gar.n, 1, '4a-23 2 消送 1 行')
  eq(gar.from, 1, '4a-24 from=组1')
  eq(s.boards[2].garbage, 1, '4a-25 AI 盘收到 1 行垃圾')
  eq(s.boards[1].garbage, 0, '4a-26 玩家盘不收自己的垃圾')
  eq(garbageHole(s.boards[2].cells[20], 10) ~= nil, true, '4a-27 AI 盘底行是 1 洞垃圾')
  eq(s.teams[1].score, 316, '4a-28 队1 总分=组1')
  eq(s.teams[1].lines, 2, '4a-29 队1 总消行=2')
  eq(s.teams[2].score, 0, '4a-30 AI 队尚未得分')
  eq(s.boards[2].over, false, '4a-31 AI 盘未 over')
  eq(s.groups[2].active, true, '4a-32 AI 组仍活跃')
  A:finish()
end

-- 4b 3 消 / 4 消垃圾表与充能封顶
do
  local A, s, ev = verticalIClear(3)
  local clear = firstEvent(ev, 'clear')
  eq(clear.n, 3, '4b-1 3 消')
  eq(clear.score, 500, '4b-2 3 消基础分 500')
  local gar = firstEvent(ev, 'garbage')
  eq(gar.n, 2, '4b-3 3 消送 2 行（GARBAGE[3]=2）')
  eq(s.groups[1].score, 516, '4b-4 得分=16+500')
  eq(s.groups[1].lines, 3, '4b-5 lines=3')
  eq(s.groups[1].charge, 40, '4b-6 充能封顶 40（1+56→40）')
  eq(s.groups[1].skillState, 'ready', '4b-7 满 40 → ready')
  eq(s.groups[1].canSkill, true, '4b-8 可施放')
  eq(s.boards[2].garbage, 2, '4b-9 AI 盘收到 2 行垃圾')
  A:finish()
end
do
  local A, s, ev = verticalIClear(4)
  local clear = firstEvent(ev, 'clear')
  eq(clear.n, 4, '4b-10 4 消')
  eq(clear.score, 800, '4b-11 4 消基础分 800')
  eq(clear.b2b, false, '4b-12 首次四消不算 B2B')
  local gar = firstEvent(ev, 'garbage')
  eq(gar.n, 4, '4b-13 4 消送 4 行（GARBAGE[4]=4）')
  eq(s.groups[1].score, 816, '4b-14 得分=16+800')
  eq(s.groups[1].lines, 4, '4b-15 lines=4')
  eq(s.groups[1].charge, 40, '4b-16 充能封顶 40')
  eq(s.boards[2].garbage, 4, '4b-17 AI 盘收到 4 行垃圾')
  local gh = 0
  for r = 17, 20 do if garbageHole(s.boards[2].cells[r], 10) then gh = gh + 1 end end
  eq(gh, 4, '4b-18 AI 盘底部 4 行都是 1 洞垃圾')
  A:finish()
end

-- 4c B2B 四消 + 连击加分 + 额外 1 行垃圾（假 RNG 恒出 I，便于连续四消）
do
  local fakeRngFactory = function(seed)
    return { take = function(queue) return 'I', 1 end }
  end
  local A = makeArena({ seed = 77, rngFactory = fakeRngFactory })
  start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  local function clear4()
    local grid = blankGrid(10, ROWS)
    local rows = { 17, 18, 19, 20 }
    fillRowsExcept(grid, rows, { [5] = true }, COLOR1)
    A:setBoardCells(1, grid)
    A:input(2, 'rot'); A:input(1, 'left')
    for _ = 1, 16 do A:input(1, 'soft') end
    A:input(1, 'hard')
    A:step(0)
    return A:drainEvents()
  end
  local ev1 = clear4()
  local c1 = firstEvent(ev1, 'clear')
  eq(c1.n, 4, '4c-1 第一次四消')
  eq(c1.b2b, false, '4c-2 首次 b2b=false')
  eq(c1.score, 800, '4c-3 首次四消 800')
  eq(firstEvent(ev1, 'garbage').n, 4, '4c-4 首次四消送 4 行')
  local s1 = A:snapshot()
  eq(s1.groups[1].b2b, true, '4c-5 四消后 b2b 状态=true')
  eq(s1.groups[1].combo, 1, '4c-6 combo=1')
  eq(s1.boards[2].garbage, 4, '4c-7 AI 盘垃圾=4')
  local ev2 = clear4()
  local c2 = firstEvent(ev2, 'clear')
  eq(c2.n, 4, '4c-8 第二次四消')
  eq(c2.b2b, true, '4c-9 连续四消 b2b=true')
  eq(c2.score, 1250, '4c-10 B2B 基础 1200 + 连击 50×1×Lv1 = 1250')
  eq(c2.combo, 2, '4c-11 combo=2')
  eq(firstEvent(ev2, 'garbage').n, 5, '4c-12 B2B 四消送 4+1=5 行')
  local s2 = A:snapshot()
  eq(s2.boards[2].garbage, 9, '4c-13 AI 盘累计垃圾 4+5=9')
  eq(s2.groups[1].score, 816 + 16 + 1250, '4c-14 总得分=816+16软降+1250')
  eq(s2.groups[1].lines, 8, '4c-15 lines=8')
  eq(s2.groups[1].level, 1, '4c-16 8 行未升级')
  eq(s2.groups[1].charge, 40, '4c-17 充能封顶 40')
  eq(s2.groups[1].combo, 2, '4c-18 快照 combo=2')
  -- 第三次四消：总分升级前仍按 Lv1，12 行后升 Lv2；连击 3 → 50×2×Lv1=100
  local ev3 = clear4()
  local c3 = firstEvent(ev3, 'clear')
  eq(c3.n, 4, '4c-19 第三次四消')
  eq(c3.b2b, true, '4c-20 仍 b2b=true')
  eq(c3.score, 1300, '4c-21 B2B 1200 + 连击 50×2×Lv1 = 1300')
  eq(c3.level, 2, '4c-22 12 行升级到 Lv2')
  eq(firstEvent(ev3, 'garbage').n, 5, '4c-23 第三次四消仍送 4+1=5 行')
  local s3 = A:snapshot()
  eq(s3.groups[1].lines, 12, '4c-24 lines=12')
  eq(s3.groups[1].level, 2, '4c-25 快照 level=2')
  eq(s3.groups[1].score, 816 + 16 + 1250 + 16 + 1300, '4c-26 总得分累计=3398')
  eq(s3.boards[2].garbage, 14, '4c-27 AI 盘累计垃圾=4+5+5=14')
  eq(s3.groups[1].combo, 3, '4c-28 combo=3')
  eq(s3.groups[1].b2b, true, '4c-29 b2b=true')
  A:finish()
end

-- 4d 技能：充能40→释放、删最底2个有内容行、活动块下移、全控、时长按较低等级
do
  local A = makeArena({ seed = 2 })
  start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60,
    levels = { [1] = 1, [2] = 3 } }))
  local s0 = A:snapshot()
  eq(s0.groups[1].skillLevel, 1, '4d-1 双人组技能等级取较低者=1')
  eq(s0.groups[1].skillDuration, 10, '4d-2 Lv1 时长 10s')
  eq(s0.groups[1].charge, 0, '4d-3 初始充能 0')
  eq(s0.groups[1].fullControl, false, '4d-4 初始非全控')
  -- 摆盘：row20 与 row18 有内容（保留空洞），row17 col1 有内容，row19 空
  local grid = blankGrid(10, ROWS)
  grid[20][1] = COLOR1
  grid[20][3] = COLOR1
  grid[18][2] = COLOR1
  grid[18][4] = COLOR1
  grid[17][1] = COLOR1
  A:setBoardCells(1, grid)
  -- 未满/冷却时不能放
  A:input(2, 'skill'); A:step(0)
  local inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, false, '4d-5 充能不足技能被拒')
  -- 满充能
  A:setCharge(1, 40)
  local sr = A:snapshot()
  eq(sr.groups[1].charge, 40, '4d-6 setCharge 到 40')
  eq(sr.groups[1].skillState, 'ready', '4d-7 skillState=ready')
  eq(sr.groups[1].canSkill, true, '4d-8 canSkill=true')
  A:input(2, 'skill'); A:step(0)
  local ev = A:drainEvents()
  local sk = firstEvent(ev, 'skill')
  ok(sk ~= nil and sk.cast == true, '4d-9 旋转手施放技能成功')
  eq(sk.removed, 2, '4d-10 删除最底 2 个有内容行（row20/row18）')
  near(sk.duration, 10, '4d-11 技能时长=10s', 1e-9)
  local s = A:snapshot()
  local g1 = s.groups[1]
  eq(g1.charge, 0, '4d-12 消耗 40 充能')
  eq(g1.cd, 18, '4d-13 进入 18s 冷却')
  near(g1.skillLeft, 10, '4d-14 skillLeft=10', 1e-9)
  eq(g1.skillState, 'take', '4d-15 skillState=take')
  eq(g1.canSkill, false, '4d-16 持续/冷却中不能再放')
  eq(g1.fullControl, true, '4d-17 技能期双方全控')
  -- 删行结果：原 row17 col1 → row19 col1；原 row18/row20 被删；row19 空行 → row20 空；顶部补两空行
  eq(s.boards[1].cells[19][1], COLOR1, '4d-18 原 row17 内容下移 2 到 row19')
  eq(s.boards[1].cells[18][2], 0, '4d-19 原 row18 内容被删')
  eq(s.boards[1].cells[20][1], 0, '4d-20 原 row19 空行落到 row20（仍空）')
  eq(s.boards[1].cells[1][1], 0, '4d-21 顶部补空行')
  eq(s.boards[1].cells[2][1], 0, '4d-22 顶部补两空行')
  -- 活动块安全下移 2 格：I 从 y=1 → y=3
  eq(g1.piece.y, 3, '4d-23 活动块随删行下移 2 格（y=1→3）')
  -- 全控：行动手可旋转、旋转手可左右
  A:input(1, 'rot')
  A:input(2, 'left')
  A:step(0)
  ev = A:drainEvents()
  local inputs = eventsOf(ev, 'input')
  eq(#inputs, 2, '4d-24 全控期两条输入都处理')
  eq(inputs[1].ok, true, '4d-25 行动手在技能期可旋转')
  eq(inputs[2].ok, true, '4d-26 旋转手在技能期可左右')
  s = A:snapshot()
  eq(s.groups[1].piece.rot, 1, '4d-27 I 旋转后 rot=1')
  eq(s.groups[1].piece.x, 3, '4d-28 旋转手左移后 x=3')
  -- 时长推进：5s 后仍在技能期；再 5s 到点结束，角色权限收回；cd 8s；再 8s cd 归零
  A:step(5)
  s = A:snapshot()
  near(s.groups[1].skillLeft, 5, '4d-29 5s 后 skillLeft=5', 1e-9)
  eq(s.groups[1].fullControl, true, '4d-30 技能期仍全控')
  near(s.groups[1].cd, 13, '4d-31 冷却同步递减到 13', 1e-9)
  A:step(5)
  s = A:snapshot()
  local evEnd = A:events()
  local skEnd = firstEvent(evEnd, 'skill-end')
  ok(skEnd ~= nil and skEnd.board == 1 and skEnd.group == 1, '4d-31a 技能结束产生 skill-end 事件')
  eq(s.groups[1].skillLeft, 0, '4d-32 10s 后技能结束')
  near(s.groups[1].cd, 8, '4d-33 冷却剩 8s', 1e-9)
  eq(s.groups[1].fullControl, false, '4d-34 技能结束恢复常态分工')
  eq(s.groups[1].skillState, 'cd', '4d-35 skillState=cd')
  A:input(1, 'rot'); A:step(0)
  inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, false, '4d-36 技能结束后行动手 rot 再次被拒')
  eq(inp.reason, 'role', '4d-37 原因 role')
  A:input(2, 'rot'); A:step(0)
  inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, true, '4d-38 旋转手 rot 仍允许')
  A:step(8)
  s = A:snapshot()
  eq(s.groups[1].cd, 0, '4d-39 18s 冷却走完')
  eq(s.groups[1].skillState, 'charging', '4d-40 充能不足回到 charging')
  A:finish()
end
-- 4d-2 技能时长按等级：Lv2→10.04；Lv5→20.16
do
  local A1 = makeArena({ seed = 2 })
  start(A1, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, levels = { [1] = 5, [2] = 2 } }))
  eq(A1:snapshot().groups[1].skillLevel, 2, '4d-41 Lv5/Lv2 取较低=2')
  near(A1:snapshot().groups[1].skillDuration, 10.04, '4d-42 Lv2 时长 10.04', 1e-9)
  A1:finish()
  local A2 = makeArena({ seed = 2 })
  start(A2, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, levels = { [1] = 5, [2] = 5 } }))
  near(A2:snapshot().groups[1].skillDuration, 20.16, '4d-43 Lv5 时长 20.16', 1e-9)
  A2:finish()
end

-- 4e 技能期额外 +1 垃圾（即使只消 1 行）；空盘释放仍消耗充能/起 CD；等待出块也能放
do
  local A = makeArena({ seed = 2 })
  start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  A:setCharge(1, 40)
  A:input(2, 'skill'); A:step(0)
  local ev = A:drainEvents()
  eq(firstEvent(ev, 'skill').removed, 0, '4e-1 空盘放技能删除 0 行')
  local sg = A:snapshot().groups[1]
  eq(sg.charge, 0, '4e-2 空盘释放仍消耗充能')
  eq(sg.cd, 18, '4e-3 空盘释放仍起 18s CD')
  near(sg.skillLeft, 10, '4e-4 空盘释放仍有全控时长', 1e-9)
  -- 摆一行：row20 除 cols4..7 外填满；I 横放在 x=4 落 row20，消 1 行
  local grid = blankGrid(10, ROWS)
  fillRowsExcept(grid, { 20 }, { [4] = true, [5] = true, [6] = true, [7] = true }, COLOR1)
  A:setBoardCells(1, grid)
  A:input(1, 'hard'); A:step(0)
  ev = A:drainEvents()
  local clear = firstEvent(ev, 'clear')
  eq(clear.n, 1, '4e-5 消 1 行')
  eq(clear.skillExtra, 1, '4e-6 技能期消行额外垃圾 +1')
  local gar = firstEvent(ev, 'garbage')
  ok(gar ~= nil, '4e-7 技能期 1 消也送垃圾')
  eq(gar.kind, 'send', '4e-8 kind=send')
  eq(gar.n, 1, '4e-9 送 1 行（技能额外）')
  eq(gar.board, 2, '4e-10 送往 AI 盘')
  eq(A:snapshot().boards[2].garbage, 1, '4e-11 AI 盘收到 1 行')
  eq(A:snapshot().groups[1].charge, 13, '4e-12 技能期充能：落块1+1消12=13')
  A:finish()
end

-- 4e-2 垃圾洞位随机源注入：holeRng 决定洞列
do
  local A = makeArena({ seed = 2, holeRng = { rand = function(n) return 4 end } })
  start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  local grid = blankGrid(10, ROWS)
  fillRowsExcept(grid, { 19, 20 }, { [5] = true }, COLOR1)
  A:setBoardCells(1, grid)
  A:input(2, 'rot'); A:input(1, 'left')
  for _ = 1, 16 do A:input(1, 'soft') end
  A:input(1, 'hard')
  A:step(0)
  A:drainEvents()
  local s = A:snapshot()
  eq(s.boards[2].garbage, 1, '4e-13 AI 盘收到 1 行垃圾')
  eq(garbageHole(s.boards[2].cells[20], 10), 4, '4e-14 洞列来自注入 holeRng=4')
  A:finish()
end

-- 4f 干燥垃圾：按盘共享、阈值 = DRYNESS_N[段] × 该盘组数、任一对方块消行清零
do
  local num = copyTable(CFG.NUM)
  num.DRYNESS_N = { 2, 2, 2 }
  -- 单组盘（合作 2 人）：阈值 2×1=2
  local A = makeArena({ seed = 2, num = num })
  start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  A:input(1, 'hard'); A:step(0); A:input(1, 'hard'); A:step(0)
  local ev = A:drainEvents()
  local gar = firstEvent(ev, 'garbage')
  ok(gar ~= nil, '4f-1 单组盘 2 块不消行触发干燥垃圾')
  eq(gar.kind, 'dry', '4f-2 kind=dry')
  eq(gar.board, 1, '4f-3 干燥垃圾落本盘')
  eq(gar.n, 1, '4f-4 1 行')
  eq(A:snapshot().boards[1].garbage, 1, '4f-5 本盘 garbage=1')
  eq(A:snapshot().boards[2].garbage, 0, '4f-6 不送对方盘')
  eq(A:snapshot().boards[1].dry, 0, '4f-7 触发后 dry 归零')
  A:finish()
  -- 两组盘（合作 3 人）：阈值 2×2=4；交替由两个组硬降 4 块
  local B = makeArena({ seed = 72, num = num })
  start(B, baseMatch({ mode = 0, host = 1, players = { 1, 2, 3 }, matchSeconds = 60 }))
  B:drainEvents()
  B:input(3, 'hard'); B:step(0)  -- 组2 单人
  eq(B:snapshot().boards[1].dry, 1, '4f-8 第1块后 dry=1')
  B:input(1, 'hard'); B:step(0)  -- 组1 行动手
  eq(B:snapshot().boards[1].dry, 2, '4f-9 第2块后 dry=2（跨组共享计数）')
  B:input(3, 'hard'); B:step(0)
  eq(B:snapshot().boards[1].dry, 3, '4f-10 第3块后 dry=3')
  eq(B:snapshot().boards[1].garbage, 0, '4f-11 未到阈值 4 不触发')
  B:input(1, 'hard'); B:step(0)
  ev = B:drainEvents()
  gar = firstEvent(ev, 'garbage')
  ok(gar ~= nil and gar.kind == 'dry' and gar.board == 1, '4f-12 第4块触发干燥垃圾（阈值×2组=4）')
  eq(B:snapshot().boards[1].garbage, 1, '4f-13 本盘 garbage=1')
  eq(B:snapshot().boards[2].garbage, 0, '4f-14 不送 AI 盘')
  eq(B:snapshot().boards[1].dry, 0, '4f-15 触发后归零')
  B:finish()
  -- 任一对方块消行即清零：3 块(含一次消行) → dry 重计
  local C = makeArena({ seed = 72, num = num })
  start(C, baseMatch({ mode = 0, host = 1, players = { 1, 2, 3 }, matchSeconds = 60 }))
  C:input(3, 'hard'); C:step(0)  -- dry=1
  C:input(1, 'hard'); C:step(0)  -- dry=2
  -- 用组2 当前块消 1 行（底部一行按当前块落点补洞）
  local sNow = C:snapshot()
  local g2 = sNow.groups[2]
  local p = g2.piece
  local maxr = 0
  for _, bc in ipairs(p.boxCells) do if bc[1] > maxr then maxr = bc[1] end end
  local except = {}
  for _, bc in ipairs(p.boxCells) do
    if bc[1] == maxr then except[p.x + bc[2] - 1] = true end
  end
  local grid = blankGrid(12, ROWS)
  fillRowsExcept(grid, { 20 }, except, COLOR1)
  C:setBoardCells(1, grid)
  C:input(3, 'hard'); C:step(0)
  local evc = C:drainEvents()
  local clr = firstEvent(evc, 'clear')
  ok(clr ~= nil and clr.n == 1, '4f-16 组2 消 1 行（清空干燥计数）')
  eq(C:snapshot().boards[1].dry, 0, '4f-17 任一对方块消行→dry 清零')
  eq(C:snapshot().boards[1].garbage, 0, '4f-18 消行清 dry 后不触发垃圾')
  -- 之后重新计 3 块：dry=3 未触发；第 4 块才触发
  C:input(3, 'hard'); C:step(0)
  C:input(1, 'hard'); C:step(0)
  C:input(3, 'hard'); C:step(0)
  eq(C:snapshot().boards[1].dry, 3, '4f-19 消行后重新累计到 3')
  eq(C:snapshot().boards[1].garbage, 0, '4f-20 3<4 不触发')
  C:input(1, 'hard'); C:step(0)
  local evd = C:drainEvents()
  local gar2 = firstEvent(evd, 'garbage')
  ok(gar2 ~= nil and gar2.kind == 'dry', '4f-21 重新累计到 4 再触发')
  eq(C:snapshot().boards[2].garbage, 0, '4f-22 干燥垃圾仍只落本盘')
  C:finish()
end

-- 4g 合作 AI：内置 1-ply 清 2 行 → 送玩家垃圾；可注入 planner；AI 顶死→玩家胜
do
  -- 内置 AI：seed=6 → AI 组种子 6+7919 首块 I
  local A = makeArena({ seed = 6, aiDelay = 0.1 })
  local s0 = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  eq(s0.groups[2].piece.name, 'I', '4g-1 seed=6 AI 组首块 I')
  eq(s0.groups[2].piece.x, 4, '4g-2 AI I 出生 x=4')
  local grid = blankGrid(10, ROWS)
  fillRowsExcept(grid, { 19, 20 }, { [5] = true }, COLOR1)
  A:setBoardCells(2, grid)
  local ev = finishAI(A)
  local ai = firstEvent(ev, 'ai')
  ok(ai ~= nil, '4g-3 内置 AI 行动产生 ai 事件')
  eq(ai.x, 3, '4g-4 内置 AI 选竖 I x=3（占 col5）')
  eq(ai.rot, 1, '4g-5 内置 AI 顺时针转 1 次')
  local clear = firstEvent(ev, 'clear')
  ok(clear ~= nil, '4g-6 AI 消行产生 clear 事件')
  eq(clear.board, 2, '4g-7 AI 消行在盘2')
  eq(clear.group, 2, '4g-8 AI 组=2')
  eq(clear.n, 2, '4g-9 AI 消 2 行')
  eq(clear.score, 300, '4g-10 AI 2 消基础分 300')
  local gar = firstEvent(ev, 'garbage')
  ok(gar ~= nil and gar.kind == 'send', '4g-11 AI 消行送垃圾给玩家')
  eq(gar.board, 1, '4g-12 AI 垃圾落点=玩家盘 board1')
  eq(gar.n, 1, '4g-13 AI 2 消送 1 行')
  eq(gar.from, 2, '4g-14 from=AI 组2')
  local s = A:snapshot()
  eq(s.boards[1].garbage, 1, '4g-15 玩家盘收到 1 行垃圾')
  eq(garbageHole(s.boards[1].cells[20], 10) ~= nil, true, '4g-16 玩家盘底行是 1 洞垃圾')
  eq(s.boards[2].garbage, 0, '4g-17 AI 盘自身未被送垃圾')
  eq(s.groups[2].lines, 2, '4g-18 AI lines=2')
  eq(s.groups[2].score, 332, '4g-19 AI 得分=300+硬降16×2')
  eq(s.teams[2].score, 332, '4g-20 队2(AI) 总分=332')
  eq(s.groups[2].piece ~= nil, true, '4g-21 AI 已出下一块')
  A:finish()
end
do
  -- 注入 planner：记录 ctx，指定 x=2 rot=0
  local seen = nil
  local A = makeArena({ seed = 2, aiDelay = 0.1, ai = { plan = function(ctx)
    seen = ctx
    return { x = 2, rot = 0 }
  end } })
  local s0 = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  local ev = finishAI(A)
  ok(seen ~= nil, '4g-22 注入 planner 被调用')
  eq(seen.board, 2, '4g-23 ctx.board=2')
  eq(seen.cols, 10, '4g-24 ctx.cols=10')
  eq(seen.rows, 20, '4g-25 ctx.rows=20')
  eq(seen.piece.name, s0.groups[2].piece.name, '4g-26 ctx.piece.name 与快照一致')
  eq(seen.piece.x, s0.groups[2].piece.x, '4g-27 ctx.piece.x 一致')
  eq(seen.nextName, s0.groups[2].nextName, '4g-28 ctx.nextName 一致')
  eq(type(seen.cells), 'table', '4g-29 ctx.cells 提供盘面副本')
  local ai = firstEvent(ev, 'ai')
  ok(ai ~= nil and ai.x == 2, '4g-30 注入 planner 的落点 x=2 生效')
  eq(A:snapshot().teams[2].score, 36, '4g-31 注入 AI 硬降到底得 18×2=36')
  A:finish()
end
do
  -- planner 返回 nil → 兜底当前列硬降
  local A = makeArena({ seed = 2, aiDelay = 0.1, ai = { plan = function() return nil end } })
  start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  local ev = finishAI(A)
  local ai = firstEvent(ev, 'ai')
  ok(ai ~= nil, '4g-32 planner 返回 nil 仍有兜底行动')
  eq(ai.x, 4, '4g-33 兜底在当前列 x=4 硬降')
  eq(A:snapshot().teams[2].score, 36, '4g-34 兜底硬降得分 36')
  A:finish()
end
do
  -- AI 顶死：找一个目标种子的 AI 首块/次块出生格有差异，在次块出生位放堆叠
  local function findCfg()
    for base = 1, 400 do
      local r = RNG.new({ seed = base + 7919 })
      local q = {}
      local n1 = r.take(q)
      local n2 = r.take(q)
      local cur = spawnCellsOf(n1, 10, 1, 1)
      local nxt = spawnCellsOf(n2, 10, 1, 1)
      local cell = firstFreeCell(cur, nxt)
      if cell then return base, n1, n2, cell end
    end
    return nil
  end
  local base, n1, n2, cell = findCfg()
  ok(base ~= nil, '4g-35 找到 AI 顶死测试种子', tostring(base))
  local A = makeArena({ seed = base, aiDelay = 0.1, ai = { plan = function(ctx) return { x = ctx.piece.x, rot = 0 } end } })
  local s0 = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  eq(s0.groups[2].piece.name, n1, '4g-36 AI 首块=预期')
  eq(s0.groups[2].nextName, n2, '4g-37 AI 次块=预期')
  local grid = blankGrid(10, ROWS)
  grid[cell.row][cell.col] = COLOR1
  A:setBoardCells(2, grid)
  local ev = finishAI(A)
  local snap = A:snapshot()
  ok(firstEvent(ev, 'spawn-fail') ~= nil, '4g-38 次块出生位被堆叠占→spawn-fail')
  eq(snap.boards[2].over, true, '4g-39 AI 盘 over=true')
  eq(snap.groups[2].topout, true, '4g-40 AI 组 topout=true')
  eq(snap.result ~= nil, true, '4g-41 产生结算')
  eq(snap.result.winner, 1, '4g-42 AI 顶死→玩家队(1)胜')
  eq(snap.result.reason, 'topout', '4g-43 reason=topout')
  eq(snap.result.board, 2, '4g-44 输盘=2')
  eq(snap.result.loserTeam, 2, '4g-45 loserTeam=2')
  eq(snap.stage, 'SETTLE', '4g-46 stage=SETTLE')
  ok(firstEvent(ev, 'topout') ~= nil, '4g-47 topout 事件')
  A:finish()
end

-- 4h 等待出块（R4 busy）+ 等待期间可放技能 + 队友让位后出块
do
  -- seed=72：组1 T、组2 单人 T（12 列槽1 x=2 / 槽2 x=8）
  local A = makeArena({ seed = 72, matchSeconds = 60 })
  local s0 = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2, 3 } }))
  eq(s0.groups[1].piece.name, 'T', '4h-1 组1 首块 T')
  eq(s0.groups[1].piece.x, 2, '4h-2 组1 T 出生 x=2')
  eq(s0.groups[2].piece.name, 'T', '4h-3 组2 首块 T')
  eq(s0.groups[2].piece.x, 8, '4h-4 组2 T 出生 x=8')
  -- 组2 软降 10 行让出顶部
  for _ = 1, 10 do A:input(3, 'soft') end
  A:step(0)
  eq(A:snapshot().groups[2].piece.y, 11, '4h-5 组2 T 软降到 y=11')
  -- 组1 右移 6 格占住槽2 出生位（rows1-2 cols9-11）
  for _ = 1, 6 do A:input(1, 'right') end
  A:step(0)
  local s1 = A:snapshot()
  eq(s1.groups[1].piece.x, 8, '4h-6 组1 移到 x=8（占住槽2 出生位）')
  eq(s1.groups[1].piece.y, 1, '4h-7 组1 仍在 y=1')
  -- 组2 空槽 hold：当前 T 入槽，下一块尝试在槽2 出生 → 被组1 挡住 waiting
  A:input(3, 'hold'); A:step(0)
  local ev = A:drainEvents()
  ok(firstEvent(ev, 'hold') ~= nil, '4h-8 组2 空槽 hold')
  ok(firstEvent(ev, 'spawn-wait') ~= nil, '4h-9 槽2 出生位被组1 占→spawn-wait')
  local s2 = A:snapshot()
  eq(s2.groups[2].piece, nil, '4h-10 组2 等待出块（piece=nil）')
  eq(s2.groups[2].waitingSpawn, true, '4h-11 waitingSpawn=true')
  eq(s2.groups[2].state, 'wait', '4h-12 group.state=wait')
  eq(s2.groups[2].holdName, 'T', '4h-13 当前 T 已入 hold 槽')
  eq(s2.groups[2].nextName ~= nil, true, '4h-14 等待期间保留 nextName（不消耗队列）')
  eq(s2.result, nil, '4h-15 等待不结算')
  -- 等待出块期间可放技能（单人全控组）
  A:setCharge(2, 40)
  A:input(3, 'skill'); A:step(0)
  ev = A:drainEvents()
  ok(firstEvent(ev, 'skill') ~= nil, '4h-16 等待出块期间可施放技能')
  local s3 = A:snapshot()
  eq(s3.groups[2].skillLeft, 10, '4h-17 技能期已开始（全控）')
  eq(s3.groups[2].waitingSpawn, true, '4h-18 施放技能后仍等待出块')
  eq(s3.groups[2].piece, nil, '4h-19 施放技能不强行出块')
  eq(s3.boards[1].cells[1][1], 0, '4h-20 空盘放技能无删行副作用')
  -- 组1 左移让位 → 组2 立即出块
  for _ = 1, 6 do A:input(1, 'left') end
  A:step(0)
  ev = A:drainEvents()
  local sp = firstEvent(ev, 'spawn')
  ok(sp ~= nil and sp.group == 2 and sp.waiting == true, '4h-21 组1 让位后组2 立即出块（spawn waiting=true）')
  local s4 = A:snapshot()
  eq(s4.groups[2].piece ~= nil, true, '4h-22 组2 已出块')
  eq(s4.groups[2].waitingSpawn, false, '4h-23 waitingSpawn 清除')
  eq(s4.groups[2].state, 'active', '4h-24 组2 回到 active')
  eq(s4.groups[2].nextName, 'O', '4h-25 出块后 nextName=组2 次块 O（core_rng 第二块）')
  A:finish()
end

-- 4i 内存放/交换 hold：空槽存入→下一块；交换时两块各推进 1 格
do
  local A = makeArena({ seed = 2 })
  local s0 = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  local p0 = s0.groups[1].piece
  local n1 = s0.groups[1].nextName
  -- 空槽 hold：I 入槽，出 nextName
  A:input(2, 'hold'); A:step(0)
  A:drainEvents()
  local s1 = A:snapshot()
  eq(s1.groups[1].holdName, 'I', '4i-1 空槽 hold 存入 I')
  eq(s1.groups[1].piece.name, n1, '4i-2 出下一块')
  eq(s1.groups[1].canHold, false, '4i-3 本块已用 hold')
  -- 尝试再次 hold 被拒
  A:input(2, 'hold'); A:step(0)
  local inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, false, '4i-4 同一落子周期内不能二次 hold')
  eq(inp.reason, 'hold-used', '4i-5 原因 hold-used')
  -- 锁定当前块后恢复 canHold；下一块与 I 交换
  A:input(1, 'hard'); A:step(0)
  A:drainEvents()
  local s2 = A:snapshot()
  eq(s2.groups[1].canHold, true, '4i-6 落子后 hold 闸恢复')
  local cur = s2.groups[1].piece
  local curName = cur.name
  local curY = cur.y
  -- 换出 I：当前块先落 1 格，I 出生位再落 1 格
  A:input(2, 'hold'); A:step(0)
  local ev = A:drainEvents()
  local h = firstEvent(ev, 'hold')
  ok(h ~= nil and h.inName == curName and h.outName == 'I', '4i-7 交换 hold：当前入槽、I 换出')
  local s3 = A:snapshot()
  eq(s3.groups[1].holdName, curName, '4i-8 槽内变为原当前块')
  eq(s3.groups[1].piece.name, 'I', '4i-9 换出 I 到出生位')
  eq(s3.groups[1].piece.y, 2, '4i-10 换出块立即再落 1 格（y=1→2）')
  eq(s3.boards[1].cells[curY + 1][cur.x + 1] ~= nil, true, '4i-11 当前块先落 1 格后锁定入盘')
  A:finish()
end
do
  -- hold 交换强制锁定：当前块已触底（锁定延迟中），hold 交换时当前块就地锁定、槽不变、新块从队列出
  local A = makeArena({ seed = 2 })
  start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  A:input(2, 'hold'); A:step(0); A:drainEvents()     -- 槽 I，出下一块
  A:input(1, 'hard'); A:step(0); A:drainEvents()     -- 当前块锁掉，出下一块 B；槽仍 I
  local s1 = A:snapshot()
  eq(s1.groups[1].holdName, 'I', '4i-12 槽内仍是 I')
  eq(s1.groups[1].canHold, true, '4i-13 新块可 hold')
  local curName = s1.groups[1].piece.name
  local nextName = s1.groups[1].nextName
  -- 用重力小步推进到触底（此时锁定延迟未走满，仍由当前块控制）
  local grounded = false
  local steps = 0
  while steps < 300 do
    steps = steps + 1
    local sn = A:snapshot()
    if sn.groups[1].piece and sn.groups[1].ghost and sn.groups[1].ghost.y == sn.groups[1].piece.y then
      grounded = true
      break
    end
    A:step(0.1)
  end
  ok(grounded, '4i-14 gravity 推进到触底（锁定延迟中，仍由当前块控制）', 'steps=' .. tostring(steps))
  local sg = A:snapshot().groups[1]
  eq(sg.piece.name, curName, '4i-15 触底后仍是同一块（未被提前锁定）')
  eq(sg.canHold, true, '4i-16 触底状态可 hold')
  -- 触底时 hold：当前块强制锁定，槽不变，新块从队列出
  A:drainEvents()
  A:input(2, 'hold'); A:step(0)
  local ev = A:drainEvents()
  local h = firstEvent(ev, 'hold')
  ok(h ~= nil and h.inName == curName and h.outName == nil and h.forced == true,
    '4i-17 强制锁定 hold：事件 in=当前块 forced=true（槽未换出）')
  local locked = firstEvent(ev, 'lock')
  ok(locked ~= nil and locked.name == curName, '4i-18 当前块就地锁定（lock 事件）')
  local sf = A:snapshot()
  eq(sf.groups[1].holdName, 'I', '4i-19 强制锁定：槽不变（仍为 I）')
  eq(sf.groups[1].piece.name, nextName, '4i-20 换出的是队列下一块（nextName），不是槽内 I')
  eq(sf.groups[1].canHold, true, '4i-21 强制锁定后 hold 闸恢复（下块可再用）')
  A:finish()
end

-- 2j 技能期间一人掉线：接管继续、技能计时/冷却照常；重连后技能期仍全控、结束后恢复分工
do
  local A = makeArena({ seed = 2 })
  start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  A:setCharge(1, 40)
  A:input(2, 'skill'); A:step(0); A:drainEvents()
  local s = A:snapshot()
  near(s.groups[1].skillLeft, 10, '2j-1 技能已施放（left=10）', 1e-9)
  eq(s.groups[1].fullControl, true, '2j-2 技能期全控')
  eq(A:setOffline(2, true), true, '2j-3 技能期旋转手掉线')
  s = A:snapshot()
  eq(s.groups[1].fullControl, true, '2j-4 掉线后仍全控（技能+接管）')
  eq(s.groups[1].takeover, true, '2j-5 takeover=true')
  eq(s.groups[1].offline, false, '2j-6 组未离线')
  A:step(2)
  s = A:snapshot()
  near(s.groups[1].skillLeft, 8, '2j-7 掉线不暂停技能计时（left=8）', 1e-9)
  near(s.groups[1].cd, 16, '2j-8 冷却照常递减（cd=16）', 1e-9)
  eq(s.groups[1].fullControl, true, '2j-9 接管+技能期间全控')
  local r0 = s.groups[1].piece.rot
  A:input(1, 'rot'); A:step(0)
  eq(firstEvent(A:drainEvents(), 'input').ok, true, '2j-10 接管者行动手可旋转')
  eq(A:snapshot().groups[1].piece.rot, (r0 + 1) % 4, '2j-11 旋转生效')
  eq(A:setOffline(2, false), true, '2j-12 旋转手重连')
  s = A:snapshot()
  eq(s.groups[1].takeover, false, '2j-13 重连后 takeover=false')
  eq(s.groups[1].fullControl, true, '2j-14 技能仍未结束→仍全控')
  A:step(8)
  s = A:snapshot()
  eq(s.groups[1].skillLeft, 0, '2j-15 技能到点结束')
  eq(s.groups[1].fullControl, false, '2j-16 技能结束恢复常态分工')
  A:input(1, 'rot'); A:step(0)
  local inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, false, '2j-17 结束后行动手 rot 再次被拒')
  eq(inp.reason, 'role', '2j-18 原因 role')
  A:finish()
end

-- 4j R6 嵌入式锁定：干燥垃圾把堆叠顶到活动块→就地锁定→正常消行/顶死结算
do
  local num = copyTable(CFG.NUM)
  num.DRYNESS_N = { 1, 1, 1 }
  local A = makeArena({ seed = 1, num = num })  -- 合作 4 人：组1 O、组2 O（seed=1 首块 O）
  local s0 = start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2, 3, 4 }, matchSeconds = 60 }))
  eq(#s0.groups, 3, '4j-1 合作 4 人 = 2 双人组 + AI')
  local g2 = s0.groups[2]
  eq(g2.piece.name, 'O', '4j-2 组2 首块 O')
  eq(g2.piece.x, 9, '4j-3 组2 O 在槽2 x=9')
  local targetCol = nil
  for _, cell in ipairs(g2.piece.cells) do
    if cell.row == 2 then targetCol = cell.col; break end
  end
  ok(targetCol ~= nil, '4j-4 找到组2 活动块 row2 的格')
  local grid = blankGrid(12, ROWS)
  grid[3][targetCol] = COLOR1
  A:setBoardCells(1, grid)
  -- 组1 硬降两次（不消行）：阈值 = 1 × 2 组 = 2 → 第 2 次触发本盘干燥垃圾
  A:input(1, 'hard'); A:step(0)
  local s1 = A:snapshot()
  eq(s1.boards[1].dry, 1, '4j-5 第 1 块后 dry=1')
  eq(s1.result, nil, '4j-6 未触发')
  eq(s1.groups[2].piece.y, 1, '4j-7 组2 仍在 y=1')
  A:drainEvents()
  A:input(1, 'hard'); A:step(0)
  local ev = A:drainEvents()
  local snap = A:snapshot()
  local gar = firstEvent(ev, 'garbage')
  ok(gar ~= nil and gar.kind == 'dry' and gar.board == 1 and gar.n == 1,
    '4j-8 第 2 块触发干燥垃圾（本盘 1 行）')
  local embLock = nil
  for _, e in ipairs(ev) do
    if e.type == 'lock' and e.group == 2 then embLock = e end
  end
  ok(embLock ~= nil and embLock.embedded == true, '4j-9 被顶入堆叠的组2 就地锁定（lock group=2 embedded=true）')
  local sf = firstEvent(ev, 'spawn-fail')
  ok(sf ~= nil and sf.board == 1 and sf.group == 2 and sf.cause == 'stack',
    '4j-10 组2 锁在顶部后次块出生位被堆叠占→spawn-fail')
  ok(firstEvent(ev, 'topout') ~= nil, '4j-11 topout 事件')
  eq(snap.boards[1].over, true, '4j-12 玩家盘 over=true')
  eq(snap.groups[2].topout, true, '4j-13 组2 topout=true')
  eq(snap.result ~= nil, true, '4j-14 产生结算')
  eq(snap.result.winner, 2, '4j-15 玩家盘顶死→AI 队(2)胜')
  eq(snap.result.reason, 'topout', '4j-16 reason=topout')
  eq(snap.result.board, 1, '4j-17 输盘 board=1')
  eq(snap.boards[1].cells[2][targetCol], CFG.SHAPES.O.color,
    '4j-18 嵌入块合并写盘（row2 targetCol 变为 O 的颜色）')
  eq(snap.boards[1].garbage, 1, '4j-19 本盘 garbage=1')
  A:finish()
end

-- 4k R2 实战（arena）：硬降落在队友活动块上不锁；队友移开后才落地/锁定
do
  local A = makeArena({ seed = 72, matchSeconds = 60 })  -- 3v3：组1 T、组2 单人 T
  local s0 = start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2, 3, 4, 5, 6 }, matchSeconds = 60 }))
  eq(s0.groups[1].piece.name, 'T', '4k-1 队1 组1 首块 T')
  eq(s0.groups[2].piece.name, 'T', '4k-2 队1 单人组首块 T')
  eq(s0.groups[1].piece.x, 2, '4k-3 组1 T x=2')
  eq(s0.groups[2].piece.x, 8, '4k-4 单人组 T x=8')
  -- 组1 软降 16 行到 y=17（rows17-18 cols2-4）
  for _ = 1, 16 do A:input(1, 'soft') end
  A:step(0)
  eq(A:snapshot().groups[1].piece.y, 17, '4k-5 组1 软降到 y=17')
  -- 单人组左移 6 格到 x=2（在组1 上方）
  for _ = 1, 6 do A:input(3, 'left') end
  A:step(0)
  eq(A:snapshot().groups[2].piece.x, 2, '4k-6 单人组移到 x=2')
  -- 单人组硬降：落在组1 上方 y=15（rows15-16），被托住→不锁定
  A:drainEvents()
  A:input(3, 'hard'); A:step(0)
  local ev = A:drainEvents()
  local s1 = A:snapshot()
  eq(s1.groups[2].piece.y, 15, '4k-7 硬降落在队友块上 y=15')
  ok(firstEvent(ev, 'lock') == nil, '4k-8 被队友托住→硬降不锁定（无 lock 事件）')
  eq(s1.groups[2].piece ~= nil, true, '4k-9 单人组块仍在场')
  eq(s1.groups[1].piece ~= nil, true, '4k-10 组1 块仍在场（未锁）')
  eq(s1.boards[1].cells[18][2], 0, '4k-11 尚未写盘')
  -- 组1 右移 3 格到 x=5（cols5-7 底部），完全让开 cols2-4
  for _ = 1, 3 do A:input(1, 'right') end
  A:step(0)
  eq(A:snapshot().groups[1].piece.x, 5, '4k-12 组1 移到 x=5')
  A:drainEvents()
  -- 推进 2.5s：组2 落到 row20 并锁定；组1 也落底锁定
  A:step(2.5)
  ev = A:drainEvents()
  local s2 = A:snapshot()
  local lock2, lock1 = nil, nil
  for _, e in ipairs(ev) do
    if e.type == 'lock' and e.group == 2 then lock2 = e end
    if e.type == 'lock' and e.group == 1 then lock1 = e end
  end
  ok(lock1 ~= nil, '4k-13 组1 落底锁定')
  ok(lock2 ~= nil, '4k-14 支撑移开后组2 落地并锁定')
  eq(s2.groups[2].piece ~= nil, true, '4k-15 组2 已出下一块')
  eq(s2.groups[2].score, 28, '4k-16 组2 硬降 14 格得分 28')
  eq(s2.groups[2].lines, 0, '4k-17 组2 未消行')
  eq(s2.groups[1].score, 16, '4k-18 组1 软降 16 格得分 16')
  eq(s2.result, nil, '4k-19 无顶死/无结算')
  eq(s2.teams[1].lines, 0, '4k-20 队1 总消行 0')
  A:finish()
end

---------------------------------------------------------------------------
-- 5 对抗：3v3 岗位/两位玩家不同组/垃圾只送对方盘；1v1 顶死与时钟胜负
---------------------------------------------------------------------------
local function twoLineClearWithCurrent(A, groupIdx, player)
  local snap = A:snapshot()
  local g = snap.groups[groupIdx]
  local p = g.piece
  assert(p, 'twoLineClearWithCurrent: group ' .. tostring(groupIdx) .. ' 无活动块')
  local board = snap.boards[g.board]
  local cols, rows = board.cols, board.rows
  local maxr = 0
  for _, bc in ipairs(p.boxCells) do if bc[1] > maxr then maxr = bc[1] end end
  local ly = rows - maxr + 1
  local occ = {}
  for _, bc in ipairs(p.boxCells) do
    local r = ly + bc[1] - 1
    local col = p.x + bc[2] - 1
    occ[r .. ':' .. col] = true
  end
  local grid = blankGrid(cols, rows)
  for _, r in ipairs({ rows - 1, rows }) do
    for c = 1, cols do
      if not occ[r .. ':' .. c] then grid[r][c] = COLOR1 end
    end
  end
  A:setBoardCells(g.board, grid)
  A:input(player, 'hard')
  A:step(0)
  return A:drainEvents(), A:snapshot()
end

do
  local A = makeArena({ seed = 2 })
  local s0 = start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2, 3, 4, 5, 6 }, matchSeconds = 60 }))
  -- 岗位：队1 g1=[1,2] 双人、g2=[3] 单人；队2 g3=[4,5] 双人、g4=[6] 单人
  local g1, g2, g3, g4 = s0.groups[1], s0.groups[2], s0.groups[3], s0.groups[4]
  eq(g1.actionPlayer, 1, '5a-1 队1 行动手=1')
  eq(g1.rotationPlayer, 2, '5a-2 队1 旋转手=2')
  eq(g3.actionPlayer, 4, '5a-3 队2 行动手=4')
  eq(g3.rotationPlayer, 5, '5a-4 队2 旋转手=5')
  local x1, r1 = g1.piece.x, g1.piece.rot
  local x3, r3 = g3.piece.x, g3.piece.rot
  A:input(1, 'right'); A:input(2, 'rot'); A:input(4, 'left'); A:input(5, 'rot')
  A:step(0)
  local ev = A:drainEvents()
  local ins = eventsOf(ev, 'input')
  eq(#ins, 4, '5a-5 四条输入都处理')
  local allOk = true
  for _, e in ipairs(ins) do if not e.ok then allOk = false end end
  ok(allOk, '5a-6 四名玩家的合法岗位动作全生效')
  local s1 = A:snapshot()
  eq(s1.groups[1].piece.x, x1 + 1, '5a-7 P1 行动手移动队1 双人组块')
  eq(s1.groups[1].piece.rot, (r1 + 1) % 4, '5a-8 P2 旋转手旋转队1 双人组块')
  eq(s1.groups[3].piece.x, x3 - 1, '5a-9 P4 行动手移动队2 双人组块')
  eq(s1.groups[3].piece.rot, (r3 + 1) % 4, '5a-10 P5 旋转手旋转队2 双人组块')
  -- 跨岗位拒绝
  A:input(1, 'rot'); A:step(0)
  local inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, false, '5a-11 P1 不是旋转手→rot 被拒')
  eq(inp.reason, 'role', '5a-12 原因 role')
  A:input(5, 'left'); A:step(0)
  inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, false, '5a-13 P5 不是行动手→left 被拒')
  -- 单人组全控组：P3 可 left/rot/hold；P6 可 left/rot
  local x2 = A:snapshot().groups[2].piece.x
  local x4 = A:snapshot().groups[4].piece.x
  A:input(3, 'left'); A:input(6, 'right'); A:step(0)
  ev = A:drainEvents()
  ok(ev[1].type == 'input' and ev[1].ok == true, '5a-14 P3 单人组 left 生效')
  local s2 = A:snapshot()
  eq(s2.groups[2].piece.x, x2 - 1, '5a-15 P3 单人组块移动')
  eq(s2.groups[4].piece.x, x4 + 1, '5a-16 P6 单人组块移动')
  A:input(3, 'rot'); A:step(0)
  eq(firstEvent(A:drainEvents(), 'input').ok, true, '5a-17 P3 单人组 rot 生效')
  A:input(6, 'rot'); A:step(0)
  eq(firstEvent(A:drainEvents(), 'input').ok, true, '5a-18 P6 单人组 rot 生效')
  -- 队1 单人组 P3 消 2 行：垃圾只送队2 盘（board2），队1 盘不收
  A:drainEvents()
  local ev2, s3 = twoLineClearWithCurrent(A, 2, 3)
  local clear = firstEvent(ev2, 'clear')
  ok(clear ~= nil, '5a-19 P3 消行产生 clear 事件')
  eq(clear.group, 2, '5a-20 消行归属 P3 单人组')
  eq(clear.board, 1, '5a-21 消行发生在盘1')
  eq(clear.n, 2, '5a-22 消 2 行')
  local gar = firstEvent(ev2, 'garbage')
  ok(gar ~= nil and gar.kind == 'send', '5a-23 产生 send garbage')
  eq(gar.board, 2, '5a-24 对抗垃圾只送对方盘 board2')
  eq(gar.n, 1, '5a-25 2 消送 1 行')
  eq(s3.boards[2].garbage, 1, '5a-26 队2 盘收到 1 行垃圾')
  eq(s3.boards[1].garbage, 0, '5a-27 队1 盘不收')
  eq(garbageHole(s3.boards[2].cells[20], 12) ~= nil, true, '5a-28 队2 盘底行是 1 洞垃圾（12 列）')
  eq(s3.groups[3].active, true, '5a-29 队2 组3 仍活跃')
  eq(s3.groups[4].active, true, '5a-30 队2 组4 仍活跃')
  eq(s3.groups[3].piece ~= nil and s3.groups[4].piece ~= nil, true, '5a-31 队2 两活动块仍在新块上')
  eq(s3.teams[1].lines, 2, '5a-32 队1 总消行=2')
  eq(s3.teams[2].lines, 0, '5a-33 队2 总消行=0')
  eq(s3.groups[2].lines, 2, '5a-34 单人组 lines=2')
  eq(s3.groups[1].lines, 0, '5a-35 双人组未消行')
  A:finish()
end

-- 5b 1v1 顶死：次块出生位被堆叠占→该盘输、整个队输；结算后停止推进
do
  local A = makeArena({ seed = 2 })
  local s0 = start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
  eq(s0.groups[1].piece.name, 'I', '5b-1 P1 首块 I')
  local cur = s0.groups[1].piece
  local nxt = s0.groups[1].nextName
  local nextCells = spawnCellsOf(nxt, 10, 1, 1)
  local free = firstFreeCell(cur.cells, nextCells)
  ok(free ~= nil, '5b-2 找到次块出生位中不被当前块占用的格')
  local grid = blankGrid(10, ROWS)
  grid[free.row][free.col] = COLOR1
  A:setBoardCells(1, grid)
  A:input(1, 'hard'); A:step(0)
  local ev = A:drainEvents()
  local snap = A:snapshot()
  ok(firstEvent(ev, 'lock') ~= nil, '5b-3 当前块锁定')
  ok(firstEvent(ev, 'spawn-fail') ~= nil, '5b-4 次块出生位被堆叠占→spawn-fail')
  eq(firstEvent(ev, 'spawn-fail').cause, 'stack', '5b-5 原因 stack')
  local topEv = firstEvent(ev, 'topout')
  ok(topEv ~= nil and topEv.board == 1 and topEv.team == 1, '5b-6 topout 事件 board=1 team=1')
  ok(firstEvent(ev, 'result') ~= nil, '5b-7 result 事件')
  eq(snap.boards[1].over, true, '5b-8 输盘 over=true')
  eq(snap.groups[1].topout, true, '5b-9 输盘组 topout=true')
  eq(snap.groups[1].state, 'offline', '5b-9a 输盘组 state=offline（盘 over）')
  eq(snap.groups[2].state, 'active', '5b-9b 对手盘组仍 active')
  eq(snap.groups[1].active, true, '5b-9c 顶死组 active 仍为 true（非掉线；topout 标记原因）')
  eq(snap.result ~= nil, true, '5b-10 产生 result')
  eq(snap.result.winner, 2, '5b-11 盘1 顶死→队2 胜')
  eq(snap.result.reason, 'topout', '5b-12 reason=topout')
  eq(snap.result.board, 1, '5b-13 输盘 board=1')
  eq(snap.result.loserTeam, 1, '5b-14 loserTeam=1')
  eq(snap.result.draw, false, '5b-15 非平局')
  eq(snap.result.at, 0, '5b-16 at=当前 elapsed（0）')
  eq(snap.result.scores[1], 36, '5b-17 结算快照 scores[1]=36（顶死前硬降分已入账）')
  eq(snap.result.scores[2], 0, '5b-18 结算快照 scores[2]')
  eq(snap.stage, 'SETTLE', '5b-19 stage=SETTLE')
  eq(A:step(0), false, '5b-20 结算后 step 停止')
  eq(select(2, A:step(0)), 'settled', '5b-21 step 原因 settled')
  eq(A:input(2, 'left'), false, '5b-22 结算后输入拒绝')
  eq(select(2, A:input(2, 'left')), 'settled', '5b-23 输入原因 settled')
  local lr = A:lastResult()
  ok(lr ~= nil and deepEq(lr, snap.result), '5b-24 lastResult 与快照 result 一致')
  eq(A:isActive(), true, '5b-25 结算后场仍占用直到 finish')
  eq(A:finish(), true, '5b-26 finish')
  eq(A:snapshot() ~= nil, false, '5b-27 finish 后 snapshot nil')
  eq(select(2, A:snapshot()), 'no-match', '5b-28 snapshot 原因 no-match')
  eq(select(2, A:finish()), 'no-match', '5b-29 无场 finish 返回 no-match')
end

-- 5c 时钟胜负：比分高者胜；同分无消行平局；matchSeconds<=0 关闭
do
  local A = makeArena({ seed = 2 })
  local s0 = start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2 }, matchSeconds = 1 }))
  eq(s0.clock.limit, 1, '5c-1 matchSeconds 透传到 clock.limit')
  eq(s0.clock.left, 1, '5c-2 clock.left 初值=limit')
  eq(s0.clock.running, true, '5c-3 RUN 时钟 running=true')
  A:input(1, 'hard'); A:step(0); A:drainEvents()
  local s1 = A:snapshot()
  eq(s1.groups[1].score, 36, '5c-4 P1 硬降得分 36')
  eq(s1.clock.left, 1, '5c-5 step(0) 不减时钟')
  A:step(1)
  local ev = A:drainEvents()
  local snap = A:snapshot()
  ok(firstEvent(ev, 'result') ~= nil, '5c-6 时钟到点产生 result 事件')
  eq(snap.result ~= nil, true, '5c-7 时钟到点产生 result')
  eq(snap.result.winner, 1, '5c-8 比分 36>0 → 队1 胜')
  eq(snap.result.reason, 'time', '5c-9 reason=time')
  eq(snap.result.draw, false, '5c-10 非平局')
  eq(snap.result.board, nil, '5c-11 时间胜负无输盘')
  eq(snap.result.loserTeam, 2, '5c-12 loserTeam=2')
  eq(snap.result.scores[1], 36, '5c-13 result.scores[1]=36')
  eq(snap.result.scores[2], 0, '5c-14 result.scores[2]=0')
  eq(snap.result.lines[1], 0, '5c-15 result.lines[1]=0')
  eq(snap.result.lines[2], 0, '5c-16 result.lines[2]=0')
  eq(snap.result.at, 1, '5c-17 result.at=1')
  eq(snap.result.clockLeft, 0, '5c-18 result.clockLeft=0')
  eq(snap.clock.left, 0, '5c-19 clock.left=0')
  eq(snap.clock.running, false, '5c-20 结算后 clock.running=false')
  eq(snap.stage, 'SETTLE', '5c-21 stage=SETTLE')
  A:finish()
end
do
  local A = makeArena({ seed = 2 })
  start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2 }, matchSeconds = 1 }))
  A:step(1)
  local snap = A:snapshot()
  eq(snap.result ~= nil, true, '5c-22 无操作到点也结算')
  eq(snap.result.winner, nil, '5c-23 0:0 平局 winner=nil')
  eq(snap.result.draw, true, '5c-24 draw=true')
  eq(snap.result.reason, 'time', '5c-25 reason=time')
  eq(snap.result.loserTeam, nil, '5c-26 平局无 loserTeam')
  eq(snap.result.board, nil, '5c-27 平局无 board')
  eq(snap.result.scores[1], 0, '5c-28 平局 scores[1]=0')
  eq(snap.result.scores[2], 0, '5c-29 平局 scores[2]=0')
  eq(A:step(0), false, '5c-30 平局后 step 停止')
  A:finish()
end
do
  -- 时钟关闭：matchSeconds=0
  local A = makeArena({ matchSeconds = 0, seed = 2 })
  local s0 = start(A, baseMatch({ mode = 1, host = 1, players = { 1, 2 }, matchSeconds = 0 }))
  eq(s0.clock.limit, 0, '5c-31 limit=0 关闭时钟')
  eq(s0.clock.left, 0, '5c-32 left=0')
  eq(s0.clock.running, false, '5c-33 running=false')
  A:step(0.1)
  local s1 = A:snapshot()
  eq(s1.result, nil, '5c-34 关闭时钟不产生时间胜负')
  eq(s1.stage, 'RUN', '5c-35 仍 RUN')
  near(s1.clock.left, 0, '5c-36 clock.left 保持 0', 1e-9)
  eq(s1.clock.running, false, '5c-37 running 仍 false')
  A:finish()
end

---------------------------------------------------------------------------
-- 6 单房单场：拒绝第二场且当前局零改动；旧轮次 stale；settled 后仍占用
---------------------------------------------------------------------------
do
  local A = makeArena({ seed = 2 })
  local ok1 = A:begin(baseMatch({ id = 21, round = 4, matchSeconds = 60 }))
  eq(ok1, true, '6-1 begin 第一场 id=21/round=4')
  A:drainEvents()
  A:input(1, 'left'); A:step(0); A:drainEvents()
  local before = copyTable(A:snapshot())
  local ok2, why, activeId = A:begin(baseMatch({ id = 22, round = 4, matchSeconds = 60 }))
  eq(ok2, false, '6-2 已有未结束场→拒绝第二场')
  eq(why, 'match-active', '6-3 拒绝原因 match-active')
  eq(activeId, 21, '6-4 返回当前场 id=21')
  ok(deepEq(A:snapshot(), before), '6-5 拒绝第二场后当前场快照逐字段零改动')
  -- 当前场继续正常工作
  eq(A:input(1, 'right'), true, '6-6 当前场仍可输入')
  A:step(0)
  local inp = firstEvent(A:drainEvents(), 'input')
  eq(inp.ok, true, '6-7 当前场输入正常生效')
  eq(A:snapshot().groups[1].piece.x, before.groups[1].piece.x + 1, '6-8 当前场移动生效')
  eq(A:isCurrent(21, 4), true, '6-9 当前场 isCurrent')
  eq(A:isCurrent(22, 4), false, '6-10 被拒场次 isCurrent=false')
  local id, round = A:activeMatchId()
  eq(id, 21, '6-11 activeMatchId id=21')
  eq(round, 4, '6-12 activeMatchId round=4')
  -- finish 后才能开下一场
  eq(A:finish(), true, '6-13 finish 释放当前场')
  eq(A:isActive(), false, '6-14 finish 后无活动场')
  eq(select(2, A:snapshot()), 'no-match', '6-15 finish 后 snapshot no-match')
  local ok3 = A:begin(baseMatch({ id = 22, round = 5, matchSeconds = 60 }))
  eq(ok3, true, '6-16 finish 后可 begin 下一场')
  eq(A:snapshot().matchId, 22, '6-17 新场 matchId=22')
  eq(A:snapshot().round, 5, '6-18 新场 round=5')
  eq(A:finish(), true, '6-19 finish 第二场')
  -- 已结算但未 finish：仍拒绝第二场，且 result 不受影响
  local ok4 = A:begin(baseMatch({ id = 23, round = 2, matchSeconds = 0.01 }))
  eq(ok4, true, '6-20 begin 短时钟场 id=23')
  A:step(0.02)
  local settled = copyTable(A:snapshot())
  eq(settled.result ~= nil, true, '6-21 短时钟场已结算')
  local ok5, why5, id5 = A:begin(baseMatch({ id = 24, round = 2, matchSeconds = 60 }))
  eq(ok5, false, '6-22 已结算但未 finish 仍拒绝第二场')
  eq(why5, 'match-active', '6-23 原因 match-active')
  eq(id5, 23, '6-24 返回当前场 id=23')
  ok(deepEq(A:snapshot(), settled), '6-25 拒绝后当前结算场零改动（result 保持）')
  eq(A:finish(), true, '6-26 finish 结算场')
  local ok6 = A:begin(baseMatch({ id = 24, round = 2, matchSeconds = 60 }))
  eq(ok6, true, '6-27 finish 后可继续下一场')
  A:finish()
end

---------------------------------------------------------------------------
-- 7 快照字段/独立副本/事件接口/设置接口
---------------------------------------------------------------------------
do
  local A = makeArena({ seed = 2 })
  local s = start(A, baseMatch({ matchSeconds = 60,
    names = { [1] = '甲', [2] = '乙' }, ready = { [1] = true, [2] = false }, left = 44 }))
  local g = s.groups[1]
  local p = g.piece
  eq(#p.cells, 4, '7-1 piece.cells 4 格')
  eq(#p.boxCells, 4, '7-2 piece.boxCells 4 格相对坐标')
  eq(p.x, 4, '7-3 I 出生 x=4')
  eq(p.y, 1, '7-4 I 出生 y=1')
  eq(p.rot, 0, '7-5 出生 rot=0')
  eq(p.color, CFG.SHAPES.I.color, '7-6 piece.color=ARGB')
  local cellsOk = true
  for i = 1, 4 do
    local cell = p.cells[i]
    local box = p.boxCells[i]
    if cell.col ~= p.x + box[2] - 1 or cell.row ~= p.y + box[1] - 1 then cellsOk = false end
    if cell.col < 1 or cell.col > 10 or cell.row < 1 or cell.row > 20 then cellsOk = false end
  end
  ok(cellsOk, '7-7 piece.cells 为绝对格且与 x/y/boxCells 一致、在盘内')
  ok(g.ghost ~= nil, '7-8 有 ghost 落点')
  eq(g.ghost.x, p.x, '7-9 ghost.x=piece.x')
  eq(g.ghost.cells[1].row, 20, '7-10 ghost.cells 落在底行 row20')
  local ghostOk = true
  for i = 1, 4 do
    local c = g.ghost.cells[i]
    if c.col < 1 or c.col > 10 or c.row < 1 or c.row > 20 then ghostOk = false end
  end
  ok(ghostOk, '7-11 ghost.cells 都在盘内')
  eq(g.state, 'active', '7-12 group.state=active')
  eq(g.skillState, 'charging', '7-13 skillState=charging')
  eq(g.chargeMax, 40, '7-14 chargeMax=40')
  eq(g.nextName, s.groups[1].nextName, '7-15 nextName 存在')
  eq(g.canHold, true, '7-16 canHold=true')
  eq(g.nextName ~= nil, true, '7-17 nextName 非 nil')
  eq(g.holdName, nil, '7-18 holdName 初始 nil')
  eq(s.boards[1].index, 1, '7-19 boards[1].index=1')
  eq(s.boards[1].rows, 20, '7-20 boards.rows=20')
  eq(#s.boards[1].cells, 20, '7-21 boards.cells 20 行')
  eq(#s.boards[1].cells[1], 10, '7-22 boards.cells 每行 10 列')
  eq(s.names[1], '甲', '7-23 names 保留')
  eq(s.ready[1], true, '7-24 ready 保留')
  eq(s.left, 44, '7-25 left 透传')
  -- 快照独立副本：改快照不影响引擎
  local origCol = s.groups[1].piece.cells[1].col
  s.boards[1].cells[1][1] = 12345
  s.groups[1].score = 999
  s.groups[1].piece.cells[1].col = 99
  s.groups[1].players[1] = 999
  s.players[1] = 999
  s.names[1] = '改'
  s.teams[1].score = 999
  local s2 = A:snapshot()
  eq(s2.boards[1].cells[1][1], 0, '7-26 改快照 boards.cells 不影响引擎')
  eq(s2.groups[1].score, 0, '7-27 改快照 group.score 不影响引擎')
  eq(s2.groups[1].piece.cells[1].col, origCol, '7-28 改快照 piece.cells 不影响引擎')
  eq(s2.groups[1].players[1], 1, '7-29 改快照 group.players 不影响引擎')
  eq(s2.players[1], 1, '7-30 改快照 players 不影响引擎')
  eq(s2.names[1], '甲', '7-31 改快照 names 不影响引擎')
  eq(s2.teams[1].score, 0, '7-32 改快照 teams 不影响引擎')
  -- 事件：events() 不清、drainEvents() 取并清
  A:input(1, 'left'); A:step(0)
  local peek1 = A:events()
  ok(#peek1 >= 1, '7-33 events() 可取事件')
  local peek2 = A:events()
  eq(#peek2, #peek1, '7-34 events() 不消耗事件')
  local drained = A:drainEvents()
  eq(#drained, #peek1, '7-35 drainEvents() 返回同量事件')
  eq(#A:events(), 0, '7-36 drainEvents() 后清空')
  -- 设置接口
  eq(A:setCharge(1, 999), true, '7-37 setCharge 接受超界')
  eq(A:snapshot().groups[1].charge, 40, '7-38 setCharge 上限 40')
  eq(A:setCharge(1, -3), true, '7-39 setCharge 接受负值')
  eq(A:snapshot().groups[1].charge, 0, '7-40 setCharge 下限 0')
  eq(select(2, A:setCharge(99, 5)), 'bad-group', '7-41 setCharge 非法组')
  eq(select(2, A:setBoardCells(99, {})), 'bad-board', '7-42 setBoardCells 非法盘')
  eq(select(2, A:setBoardCells(1, {})), 'bad-cells', '7-43 setBoardCells 非法盘面')
  eq(A:setLeft(12), true, '7-44 setLeft')
  eq(A:snapshot().left, 12, '7-45 setLeft 更新快照 left')
  eq(A:setHost(2), true, '7-46 setHost 合法玩家')
  eq(A:snapshot().host, 2, '7-47 host 更新')
  eq(select(2, A:setHost(99)), 'not-in-match', '7-48 setHost 非法玩家')
  eq(A:setClock(7, 30), true, '7-49 setClock')
  local ck = A:snapshot().clock
  eq(ck.left, 7, '7-50 setClock left=7')
  eq(ck.limit, 30, '7-51 setClock limit=30')
  eq(ck.running, true, '7-52 时钟仍 running')
  -- stage 非法
  eq(select(2, A:setStage('bad')), 'bad-stage', '7-53 setStage 非法阶段')
  eq(select(2, A:setStage('PLAY')), 'bad-transition', '7-54 RUN 不能回退 PLAY')
  A:finish()
end

---------------------------------------------------------------------------
-- 8 确定性：同种子/同输入/同 AI → 两实例快照与事件序列一致
---------------------------------------------------------------------------
do
  local function runDet()
    local A = makeArena({ seed = 6, aiDelay = 0.1 })
    start(A, baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 }))
    local grid = blankGrid(10, ROWS)
    fillRowsExcept(grid, { 19, 20 }, { [5] = true }, COLOR1)
    A:setBoardCells(2, grid)
    local seq = {
      { 1, 'left', 0 }, { 2, 'rot', 0 }, { 1, 'right', 0 },
      { 1, 'soft', 1 }, { 1, 'soft', 1 }, { 1, 'hard', 0 },
      { 2, 'hold', 0 }, { 1, 'left', 0 },
    }
    for i = 1, #seq do
      local e = seq[i]
      A:input(e[1], e[2])
      if e[3] and e[3] > 0 then A:step(e[3]) else A:step(0) end
    end
    A:step(0.1); A:step(0.2); A:step(0.3); A:step(0.4)
    local snap = A:snapshot()
    local ev = A:drainEvents()
    A:finish()
    return snap, ev
  end
  local sA, eA = runDet()
  local sB, eB = runDet()
  ok(deepEq(sA, sB), '8-1 确定性：两实例快照逐字段相等')
  local function types(evs)
    local t = {}
    for i = 1, #evs do t[i] = evs[i].type end
    return t
  end
  ok(deepEq(types(eA), types(eB)), '8-2 确定性：两实例事件类型序列一致')
  eq(#eA >= 1, true, '8-3 确定性用例确实产生了事件')
  eq(eA[1].seq, 3, '8-4 事件 seq 连续（begin 的 2 个 spawn 占 1/2，之后从 3 起）')
  local seqOk = true
  for i = 2, #eA do if eA[i].seq ~= eA[i - 1].seq + 1 then seqOk = false end end
  ok(seqOk, '8-5 事件 seq 连续递增')
  -- 快照含 seq（步序号）与 eventSeq
  eq(sA.seq > 0, true, '8-6 快照 seq 记录步数')
  eq(sA.eventSeq >= #eA, true, '8-7 快照 eventSeq 不小于事件数')
end

-- 8-2 兜底 7-bag 与 core_rng 同序（未注入 rngModule 时）
do
  local A = ARENA.new({
    pieces = PIECES, boardModule = BOARD, skill = SK, arenaBoard = AB,
    num = CFG.NUM, garbageColor = GRAY, seed = 20261214,
  })
  local okB = A:begin(baseMatch({ id = 1, round = 1, mode = 0, host = 1,
    players = { 1, 2 }, matchSeconds = 60, seed = 20261214 }))
  ok(okB == true, '8-8 无 rngModule 时用内部兜底 7-bag 可开局')
  local snap = A:snapshot()
  local R = RNG.new({ seed = 20261214 })
  local q = {}
  local first = R.take(q)
  local second = R.take(q)
  eq(snap.groups[1].piece.name, first, '8-9 兜底 7-bag 首块与 core_rng 同序')
  eq(snap.groups[1].nextName, second, '8-10 兜底 7-bag 次块与 core_rng 同序')
  A:finish()
end
-- 8-3 match.aiDelay 覆盖 spec.aiDelay（0.1s 节奏：先思考，再逐格横移 4→3→2，对齐后合法硬降）
do
  local A = makeArena({ seed = 6, aiDelay = 999, ai = { plan = function(ctx) return { x = 2, rot = 0 } end } })
  local m = baseMatch({ mode = 0, host = 1, players = { 1, 2 }, matchSeconds = 60 })
  m.aiDelay = 0.1
  start(A, m)
  -- 前两帧 t=1/30s 仍在思考（自然重力间隔 0.5s，尚未下落）：I 停在出生位 x=4,y=1
  A:step(AI_DT); A:step(AI_DT)
  local early = A:drainEvents()
  eq(firstEvent(early, 'ai'), nil, '8-11 match.aiDelay=0.1：思考前半段尚未决定/行动')
  eq(A:snapshot().groups[2].piece.x, 4, '8-11a 思考期不横移（x=4）')
  ok(firstEvent(early, 'lock') == nil, '8-11b 思考期不锁定')
  local xs, aiEv, lockEv = {}, nil, nil
  for _ = 1, 60 do
    A:step(AI_DT)
    for _, e in ipairs(A:drainEvents()) do
      if e.type == 'ai' then aiEv = e
      elseif e.type == 'lock' and e.board == 2 then lockEv = e end
    end
    local p = A:snapshot().groups[2].piece
    if p and p.name == 'I' and not aiEv then
      if xs[#xs] ~= p.x then xs[#xs + 1] = p.x end
    end
    if aiEv then break end
  end
  ok(aiEv ~= nil, '8-12 match.aiDelay=0.1(覆盖999)：AI 在 1s 内完成动作产生 ai 事件')
  ok(#xs >= 3 and xs[1] == 4 and xs[2] == 3 and xs[3] == 2,
    '8-12a 逐格可见横移 4→3→2（每帧最多一格）', table.concat(xs, '→'))
  eq(aiEv and aiEv.x, 2, '8-12b 落点 x=2')
  eq(aiEv and aiEv.moves, 2, '8-12c 恰执行 2 次合法横移')
  eq(aiEv and aiEv.rotations, 0, '8-12d 无需旋转')
  eq(lockEv ~= nil and lockEv.hard == true, true, '8-12e 对齐后合法硬降锁定')
  eq(A:snapshot().teams[2].score, 36, '8-13 AI 真实硬降得分 36（18 格×2）')
  A:finish()
end

---------------------------------------------------------------------------
-- 9 最终汇总
---------------------------------------------------------------------------
print(string.format('\n== arena_v14_test: pass=%d fail=%d ==', pass, fail))
if fail > 0 then os.exit(1) end
os.exit(0)
