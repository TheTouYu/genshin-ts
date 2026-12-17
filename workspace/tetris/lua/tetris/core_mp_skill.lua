--[[==========================================================================
 tetris/core_mp_skill.lua —— 多人合作「小草神」共享技能纯逻辑（零引擎、零全局）
 ----------------------------------------------------------------------------
 规则真源：docs/multiplayer-rules-v1.md §4（小草神技能定稿）。
 数值真源：仍以 skills.lua 的单机表为准（本文件按 §4「沿用单机表」逐项对齐）：
   CHARGE.MAX=40 / CD.nahida=18 / NAHIDA.TAKE_DUR={10,15,20} / DUR_LV={3,5} /
   META.AI_DUR_PER_LV=0.04 / CHARGE.GAIN={line=12, perExtra=10, tetris=12, lock=1}。
   （测试 tests-lua/core_mp_skill_test.lua 会把本表与 skills.lua 的实际数值逐项对照，
     防止两边漂移；设计 v13 §15 统一充能表已校准为 2 消 = 12*2+10+1 = 35。）
 ----------------------------------------------------------------------------
 归属：一个虚拟合作单元（一对玩家）持有**一份** state；方块锁定/重生不丢充能。
 等级：调用方传入两名操作手中的较低等级（level，缺省/非法按 1）。
 接口（全部容错、不抛错）：
   state = M.new(level, practice)  -> { charge, cd, left, level, practice }
  M.cast(state, g) -> boolean     尝试施放；成功才消耗/起 CD/清行/下移
  M.tick(state, dt)               推进 left 与 cd（独立递减，下限 0）
  M.lock(state, lines) -> number  落块结算（lines>0 时同时结算消行）；返回技能期额外垃圾行数
  M.clear(state, lines) -> number 只结算消行充能（不含落块 +1）；返回技能期额外垃圾行数
  M.durationOf(level) -> 秒       低等级时长（tier + 每级 +0.04s）
  M.gainOfClear(lines) -> 点      与 skills.lua NUM.gainOfClear 同式
  M.canCast(state) -> boolean     与 cast 相同的门禁（不含清行副作用）

 盘面约定（与 core_board.lua 一致，不要改口径）：
   g.board[r][c]，r=1..ROWS（1=顶行），c=1..COLS；0/nil = 空，非 0 = 已填。
   g.piece = { x, y, cells={{dr,dc},...}, ... }（1-based，可以没有活动块）。

 施放瞬间（设计 §4）：
   1. 删最底部 2 个「有内容」的行（≥1 格非空，不要求满行；不足 2 行就删实际行数）。
   2. 被删行上方的行整体下移（保留行内空洞，不做打包对齐）；顶部补同样数量的空行。
   3. 活动块同步下移：逐格步进检查碰撞，能下 1 格下 1 格，遇堆叠即停，绝不穿模。
   4. 只清行：不计分、不送垃圾、不回充能；没有可删的行也照常消耗充能/起 CD。
   5. 持续 left 秒（按等级）；期间本对消行由 M.lock/M.clear 返回额外 1 行垃圾（送 AI）。

 练习阶段（practice=true，对应准备闸/熟悉操作）：
   仅初始满充能（charge=40），施放仍照常扣 40 充能并起 18 秒 CD；其余规则与正式局
   完全一致（含低等级时长、删行、活动块安全下移）。正式局请传 practice=false。
   M.lock(state,0) 用于每次落块（+1）；消行另调 M.clear(state,lines)。也兼容
   M.lock(state,lines>0) 一次结算落块+消行——两种调法充能结果相同，但不要重复调用。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-mp-skill'

M.NUM = {
  CHARGE_MAX   = 40,
  CD           = 18,
  COMBAT_CD    = 12,
  COMBAT_LOCK  = 2,
  WIDE_LOCK    = 3,
  TAKE_DUR     = { 10, 15, 20 },
  DUR_LV       = { 3, 5 },
  DUR_PER_LV   = 0.04,
  GAIN         = { line = 12, perExtra = 10, tetris = 12, lock = 1 },
  DELETE_ROWS  = 2,
  EXTRA_GARBAGE = 1,
}

local N = M.NUM

local function numOr(v, d)
  local n = tonumber(v)
  if n == nil then return d end
  if n ~= n then return d end
  return n
end

local function levelOf(v)
  local n = math.floor(numOr(v, 1))
  if n < 1 then n = 1 end
  return n
end

local function tierOf(lv)
  local t = 1
  for s = 1, #N.DUR_LV do
    if lv >= numOr(N.DUR_LV[s], math.huge) then t = s + 1 end
  end
  if t > #N.TAKE_DUR then t = #N.TAKE_DUR end
  return t
end

local function durationOf(lv)
  lv = levelOf(lv)
  local base = numOr(N.TAKE_DUR[tierOf(lv)], 10)
  return base + numOr(N.DUR_PER_LV, 0) * (lv - 1)
end

local function gainOfClear(lines)
  local n = math.floor(numOr(lines, 0))
  if n <= 0 then return 0 end
  local G = N.GAIN
  local v = numOr(G.line, 0) * n
  if n > 1 then v = v + numOr(G.perExtra, 0) * (n - 1) end
  if n >= 4 then v = v + numOr(G.tetris, 0) end
  return v
end

M.durationOf = durationOf
M.gainOfClear = gainOfClear

local function isFilled(v)
  return v ~= nil and v ~= 0 and v ~= false
end

local function rowHasContent(row)
  if type(row) ~= 'table' then return false end
  for c = 1, #row do
    if isFilled(row[c]) then return true end
  end
  return false
end

local function colsOf(board)
  for r = 1, #board do
    local row = board[r]
    if type(row) == 'table' and #row > 0 then return #row end
  end
  return 10
end

-- 删最底部 want 个有内容的行；被删行上方下移，顶部补空行。返回实际删除行数。
local function deleteRows(board, want)
  if type(board) ~= 'table' then return 0 end
  local cols = colsOf(board)
  local picked = {}
  for r = #board, 1, -1 do
    local row = board[r]
    if type(row) == 'table' and rowHasContent(row) then
      picked[#picked + 1] = r
      if #picked >= want then break end
    end
  end
  if #picked == 0 then return 0 end
  -- picked 自底向上；按原索引从底删起，索引不会失效。
  for i = 1, #picked do table.remove(board, picked[i]) end
  for i = 1, #picked do
    local row = {}
    for c = 1, cols do row[c] = 0 end
    table.insert(board, 1, row)
  end
  return #picked
end

-- 活动块在行 y 是否碰撞（与 core_board.collides 同口径：左右/底越界算，顶部越界不算）。
local function collidesAt(board, piece, y)
  local cells = piece.cells
  local x = tonumber(piece.x)
  if not x then return true end
  local cols = colsOf(board)
  local rows = #board
  for i = 1, #cells do
    local cell = cells[i]
    local br = y + numOr(cell[1], 0) - 1
    local bc = x + numOr(cell[2], 0) - 1
    if bc < 1 or bc > cols or br > rows then return true end
    if br >= 1 then
      local row = board[br]
      if type(row) ~= 'table' or isFilled(row[bc]) then return true end
    end
  end
  return false
end

-- 活动块尝试下移 steps 格：一次一格，碰了就停。返回实际下移格数。
local function shiftPieceDown(g, steps)
  if type(g) ~= 'table' or type(g.board) ~= 'table' then return 0 end
  local piece = g.piece
  if type(piece) ~= 'table' then return 0 end
  local cells = piece.cells
  if type(cells) ~= 'table' or #cells == 0 then return 0 end
  local y = tonumber(piece.y)
  if not y then return 0 end
  local moved = 0
  for _ = 1, steps do
    if collidesAt(g.board, piece, y + 1) then break end
    y = y + 1
    moved = moved + 1
  end
  if moved > 0 then piece.y = y end
  return moved
end

local function canCast(state)
  if type(state) ~= 'table' then return false end
  if numOr(state.left, 0) > 0 then return false end
  if numOr(state.cd, 0) > 0 then return false end
  return numOr(state.charge, 0) >= N.CHARGE_MAX - 1e-9
end

M.canCast = canCast

function M.new(level, practice, combat)
  local lp = (practice == true)
  return {
    charge = lp and N.CHARGE_MAX or 0,
    cd = 0,
    left = 0,
    level = levelOf(level),
    practice = lp,
    combat = combat or nil,
  }
end

function M.cast(state, g)
  if not canCast(state) then return false end
  local charge = numOr(state.charge, 0)
  state.charge = math.max(0, charge - N.CHARGE_MAX)
  state.cd = state.combat and N.COMBAT_CD or N.CD
  state.left = durationOf(state.level)
  if not state.combat and type(g) == 'table' then
    local removed = deleteRows(g.board, N.DELETE_ROWS)
    if removed > 0 then shiftPieceDown(g, removed) end
  end
  return true
end

function M.tick(state, dt)
  if type(state) ~= 'table' then return end
  local d = tonumber(dt)
  if d == nil or d ~= d or d <= 0 then return end
  local left = numOr(state.left, 0)
  if left > 0 then
    left = left - d
    if left < 0 then left = 0 end
    state.left = left
  end
  local cd = numOr(state.cd, 0)
  if cd > 0 then
    cd = cd - d
    if cd < 0 then cd = 0 end
    state.cd = cd
  end
end

function M.lock(state, lines, groups)
  if type(state) ~= 'table' then return 0 end
  local n = math.floor(numOr(lines, 0))
  if n < 0 then n = 0 end
  local gain = state.combat and ((groups or 1)>1 and N.WIDE_LOCK or N.COMBAT_LOCK) or numOr(N.GAIN.lock, 0)
  if n > 0 then gain = gain + gainOfClear(n) end
  local charge = numOr(state.charge, 0) + gain
  if charge > N.CHARGE_MAX then charge = N.CHARGE_MAX end
  if charge < 0 then charge = 0 end
  state.charge = charge
  if n > 0 and numOr(state.left, 0) > 0 then return N.EXTRA_GARBAGE end
  return 0
end

-- 只结算消行充能（不含落块 +1）；返回技能持续期内的额外垃圾行数。
function M.clear(state, lines)
  if type(state) ~= 'table' then return 0 end
  local n = math.floor(numOr(lines, 0))
  if n <= 0 then return 0 end
  local charge = numOr(state.charge, 0) + gainOfClear(n)
  if charge > N.CHARGE_MAX then charge = N.CHARGE_MAX end
  if charge < 0 then charge = 0 end
  state.charge = charge
  if numOr(state.left, 0) > 0 then return N.EXTRA_GARBAGE end
  return 0
end

return M
