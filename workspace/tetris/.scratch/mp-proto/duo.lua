--[[==========================================================================
 .scratch/mp-proto/duo.lua —— 多人共用一块棋盘的规则原型 v2（纯逻辑，无引擎/UI/网络）

 v2 改动（用户 2026-12-05）：活动块**空中也要碰撞**（增加玩家间互动）。
   R1 活动块之间互相碰撞：不能互相穿过；可以停在队友的块上。
   R2 被队友的块支撑时**不能锁定**，悬停等待；队友移开/锁定后自然落下或锁定。
   R3 消行：整行全宽满才消；记在触发锁定那一对；其它活动块按「被消行在其下方」的数量下移。
   R4 顶死：spawn 位被**堆叠**占 → 整盘 over；被**其它活动块**占 → 该对等待（空出来再出生）。
   R5 每对有固定出生槽（按对数均分），避免同时出生互相卡住。
 棋盘口径沿用 core_board：board[r][c]，r=1 顶行，0 空、非 0 已填（颜色值）。
==========================================================================]]

local M = {}

local SHAPES = {
  I = { n = 4, color = 1, cells = { {1,1},{1,2},{1,3},{1,4} } },
  O = { n = 2, color = 2, cells = { {1,1},{1,2},{2,1},{2,2} } },
  T = { n = 3, color = 3, cells = { {1,1},{1,2},{1,3},{2,2} } },
  S = { n = 3, color = 4, cells = { {1,2},{1,3},{2,1},{2,2} } },
  Z = { n = 3, color = 5, cells = { {1,1},{1,2},{2,2},{2,3} } },
  J = { n = 3, color = 6, cells = { {1,1},{2,1},{2,2},{2,3} } },
  L = { n = 3, color = 7, cells = { {1,3},{2,1},{2,2},{2,3} } },
}
M.SHAPES = SHAPES
M.CHARGE_MAX = 40

-- 技能持续时间沿用单机的成长表（skills.lua：TAKE_DUR / DUR_LV / AI_DUR_PER_LV）
-- Lv1–2 = 10s、Lv3–4 = 15s、Lv5 起 = 20s，另每级 +0.04s；冷却 18s 与持续时间无关
M.SKILL_TAKE_DUR = { 10, 15, 20 }
M.SKILL_DUR_LV = { 3, 5 }
function M.skillDuration(level)
  local lv = math.max(1, math.floor(level or 1))
  local tier = 1
  for i = 1, #M.SKILL_DUR_LV do
    if lv >= M.SKILL_DUR_LV[i] then tier = i + 1 end
  end
  return (M.SKILL_TAKE_DUR[tier] or 20) + 0.04 * lv
end

-- 技能属于方块、等级属于玩家：两人等级不同时取较低（合作友好，不逼肝）
function M.pairSkillDuration(lvA, lvB)
  return M.skillDuration(math.min(lvA or 1, lvB or 1))
end

-- 充能表沿用单机 skills.lua 的 CHARGE.GAIN：每消 1 行 12、多消每多一行 10、四消追加 12、落块 +1
function M.gainOfClear(cleared)
  local g = 1
  if cleared and cleared > 0 then
    g = g + 12 + (cleared - 1) * 10
    if cleared >= 4 then g = g + 12 end
  end
  return g
end

function M.cellsOf(name, rot)
  local s = assert(SHAPES[name], 'unknown shape ' .. tostring(name))
  local cells = {}
  for i = 1, #s.cells do cells[i] = { s.cells[i][1], s.cells[i][2] } end
  local n = s.n
  for _ = 1, ((rot or 0) % 4) do
    local nc = {}
    for i = 1, #cells do nc[i] = { cells[i][2], n + 1 - cells[i][1] } end
    cells = nc
  end
  return cells
end

local function emptyRow(cols)
  local row = {}
  for c = 1, cols do row[c] = 0 end
  return row
end

local function newStack(cols, rows)
  local stack = {}
  for r = 1, rows do stack[r] = emptyRow(cols) end
  return stack
end

local function pieceCells(p)
  return M.cellsOf(p.name, p.rot)
end

local function maxRow(cells)
  local m = 0
  for i = 1, #cells do if cells[i][1] > m then m = cells[i][1] end end
  return m
end

local function pieceBottom(p)
  return p.y + maxRow(pieceCells(p)) - 1
end

-- 与墙/底/堆叠碰撞（不含其它活动块）
local function collidesStack(st, cells, x, y)
  for i = 1, #cells do
    local r = y + cells[i][1] - 1
    local c = x + cells[i][2] - 1
    if c < 1 or c > st.cols or r > st.rows then return true end
    if r >= 1 and st.stack[r][c] ~= 0 then return true end
  end
  return false
end

-- 与其它活动块碰撞
local function collidesPiece(st, cells, x, y, ignorePair)
  for i = 1, #cells do
    local r = y + cells[i][1] - 1
    local c = x + cells[i][2] - 1
    for j = 1, #st.pairs do
      if j ~= ignorePair then
        local q = st.pairs[j]
        if q.name then
          local qc = pieceCells(q)
          for k = 1, #qc do
            if q.y + qc[k][1] - 1 == r and q.x + qc[k][2] - 1 == c then return true end
          end
        end
      end
    end
  end
  return false
end

local function collides(st, cells, x, y, ignorePair)
  return collidesStack(st, cells, x, y) or collidesPiece(st, cells, x, y, ignorePair)
end

local function findFullRows(st)
  local out = {}
  for r = 1, st.rows do
    local full = true
    for c = 1, st.cols do
      if st.stack[r][c] == 0 then full = false break end
    end
    if full then out[#out + 1] = r end
  end
  return out
end

local function removeRows(st, clearedIdx)
  if #clearedIdx == 0 then return end
  local new = {}
  for r = 1, st.rows do
    local full = false
    for k = 1, #clearedIdx do
      if clearedIdx[k] == r then full = true break end
    end
    if not full then new[#new + 1] = st.stack[r] end
  end
  local pad = st.rows - #new
  local stack = {}
  for i = 1, pad do stack[i] = emptyRow(st.cols) end
  for i = 1, #new do stack[pad + i] = new[i] end
  st.stack = stack
end

local function merge(st, p)
  local cells = pieceCells(p)
  local color = SHAPES[p.name].color
  for i = 1, #cells do
    local r = p.y + cells[i][1] - 1
    local c = p.x + cells[i][2] - 1
    if r >= 1 and r <= st.rows and c >= 1 and c <= st.cols then
      st.stack[r][c] = color
    end
  end
  p.name = nil
end

-- 出生槽：按对数均分宽度，取槽中心
local function slotX(st, i, n)
  local slots = #st.pairs
  local w = st.cols / slots
  local center = (i - 0.5) * w
  local x = math.floor(center) - math.floor(n / 2) + 1
  if x < 1 then x = 1 end
  if x + n - 1 > st.cols then x = st.cols - n + 1 end
  return x
end

function M.new(opts)
  opts = opts or {}
  local st = {
    cols = opts.cols or 10,
    rows = opts.rows or 20,
    stack = nil,
    pairs = {},
    queues = {},
    over = false,
    log = {},
  }
  st.stack = newStack(st.cols, st.rows)
  local n = opts.pairs or 2
  for i = 1, n do
    st.pairs[i] = { id = i, name = nil, x = 1, y = 1, rot = 0, score = 0, lines = 0,
                    charge = 0, skillT = 0, fullControl = false }
    local q = (opts.queues and opts.queues[i]) and opts.queues[i] or {}
    st.queues[i] = q
  end
  if opts.autospawn ~= false then
    for i = 1, n do M.spawn(st, i) end
  end
  return st
end

function M.setPiece(st, i, name, x, y, rot)
  local p = assert(st.pairs[i], 'pair ' .. tostring(i))
  p.name = name
  p.x, p.y, p.rot = x, y, rot or 0
  return p
end

-- 出生：堆叠占位 = 顶死；其它活动块占位 = 等待（不消耗队列）
function M.spawn(st, i)
  local p = st.pairs[i]
  local q = st.queues[i] or {}
  if #q == 0 then return false end
  local name = q[1]
  local s = SHAPES[name]
  local x = slotX(st, i, s.n)
  local cells = M.cellsOf(name, 0)
  if collidesStack(st, cells, x, 1) then
    st.over = true
    return false
  end
  if collidesPiece(st, cells, x, 1, i) then
    return false      -- 被队友的块占着出生位：等待
  end
  table.remove(q, 1)
  p.name, p.x, p.y, p.rot = name, x, 1, 0
  return true
end

function M.trySpawn(st)
  for i = 1, #st.pairs do
    if st.pairs[i].name == nil then M.spawn(st, i) end
  end
  return not st.over
end

function M.canMove(st, i, dx, dy)
  local p = st.pairs[i]
  if not p or not p.name then return false end
  return not collides(st, pieceCells(p), p.x + (dx or 0), p.y + (dy or 0), i)
end

-- 能否锁定：不能下移，且下方没有「队友的活动块」托着
function M.canLock(st, i)
  local p = st.pairs[i]
  if not p or not p.name then return false end
  local cells = pieceCells(p)
  local own = {}
  for k = 1, #cells do own[cells[k][1] .. ':' .. cells[k][2]] = true end
  for k = 1, #cells do
    local cr, cc = cells[k][1], cells[k][2]
    if not own[(cr + 1) .. ':' .. cc] then
      local r = p.y + cr - 1
      local c = p.x + cc - 1
      if r + 1 <= st.rows and st.stack[r + 1][c] == 0 then
        for j = 1, #st.pairs do
          if j ~= i and st.pairs[j].name then
            local q = st.pairs[j]
            local qc = pieceCells(q)
            for m = 1, #qc do
              if q.y + qc[m][1] - 1 == r + 1 and q.x + qc[m][2] - 1 == c then return false end
            end
          end
        end
      end
    end
  end
  return true
end

function M.move(st, i, dx)
  if not M.canMove(st, i, dx, 0) then return false end
  st.pairs[i].x = st.pairs[i].x + dx
  return true
end

function M.rotate(st, i, dir)
  local p = st.pairs[i]
  if not p or not p.name then return false end
  local nr = (p.rot + (dir or 1)) % 4
  if collides(st, M.cellsOf(p.name, nr), p.x, p.y, i) then return false end
  p.rot = nr
  return true
end

-- 锁定 + 消行 + 其它块下移 + 出生/顶死
function M.lock(st, i)
  local initiator = st.pairs[i]
  if not initiator or not initiator.name then return 0 end

  merge(st, initiator)

  -- 被锁入的块（理论上 v2 不会发生；保留兜底）
  local guard = 0
  local changed = true
  while changed and guard < 50 do
    changed = false
    guard = guard + 1
    for j = 1, #st.pairs do
      local q = st.pairs[j]
      if q.name and collidesStack(st, pieceCells(q), q.x, q.y) then
        merge(st, q)
        changed = true
      end
    end
  end

  -- 消行前先算「被消行在下方」的数量
  local clearedIdx = findFullRows(st)
  local shiftOf = {}
  for j = 1, #st.pairs do
    local q = st.pairs[j]
    if q.name then
      local bottom = pieceBottom(q)
      local shift = 0
      for k = 1, #clearedIdx do
        if clearedIdx[k] > bottom then shift = shift + 1 end
      end
      shiftOf[j] = shift
    end
  end
  removeRows(st, clearedIdx)
  for j = 1, #st.pairs do
    local q = st.pairs[j]
    local steps = shiftOf[j] or 0
    for _ = 1, steps do
      if M.canMove(st, j, 0, 1) then q.y = q.y + 1 else break end
    end
  end

  local cleared = #clearedIdx
  local pts = ({ 0, 100, 300, 500, 800 })[cleared + 1] or (800 + 300 * (cleared - 4))
  initiator.lines = initiator.lines + cleared
  initiator.score = initiator.score + pts
  -- 充能只记给「触发这次消行的方块」；不是全队/全局加
  initiator.charge = math.min(M.CHARGE_MAX, (initiator.charge or 0) + M.gainOfClear(cleared))
  st.log[#st.log + 1] = { pair = i, cleared = cleared }

  M.trySpawn(st)
  return cleared
end

function M.stepDown(st, i)
  local p = st.pairs[i]
  if not p or not p.name then return end
  if M.canMove(st, i, 0, 1) then
    p.y = p.y + 1
    return false
  end
  if M.canLock(st, i) then return M.lock(st, i) end
  return false
end

function M.drop(st, i)
  local p = st.pairs[i]
  if not p or not p.name then return end
  while M.canMove(st, i, 0, 1) do p.y = p.y + 1 end
  if M.canLock(st, i) then return M.lock(st, i) end
  return false
end

function M.filled(st, r, c) return st.stack[r] and st.stack[r][c] or 0 end

function M.render(st)
  local out = {}
  for r = 1, st.rows do
    local line = ''
    for c = 1, st.cols do
      local ch = st.stack[r][c] ~= 0 and '#' or '.'
      for j = 1, #st.pairs do
        local p = st.pairs[j]
        if p.name then
          local cells = pieceCells(p)
          for k = 1, #cells do
            if p.y + cells[k][1] - 1 == r and p.x + cells[k][2] - 1 == c then
              ch = tostring(j)
            end
          end
        end
      end
      line = line .. ch
    end
    out[#out + 1] = line
  end
  return table.concat(out, '\n')
end

-- 小草神技能 v1：释放时立刻删除「最底部 2 行有内容的行」顶上来的活动块整体下移
-- 18 秒全控 + 攻击 +1 是引擎侧行为，这里只记录 skillT / fullControl 供接线使用
function M.castSkill(st, i, dur)
  local p = st.pairs[i]
  if not p then return 0 end
  if (p.charge or 0) < M.CHARGE_MAX then return 0 end

  local rows = {}
  for r = st.rows, 1, -1 do
    local has = false
    for c = 1, st.cols do
      if st.stack[r][c] ~= 0 then has = true break end
    end
    if has then rows[#rows + 1] = r end
    if #rows >= 2 then break end
  end

  local shiftOf = {}
  for j = 1, #st.pairs do
    local q = st.pairs[j]
    if q.name then
      local bottom = pieceBottom(q)
      local s = 0
      for k = 1, #rows do
        if rows[k] > bottom then s = s + 1 end
      end
      shiftOf[j] = s
    end
  end
  if #rows > 0 then removeRows(st, rows) end
  for j = 1, #st.pairs do
    local q = st.pairs[j]
    local steps = shiftOf[j] or 0
    for _ = 1, steps do
      if M.canMove(st, j, 0, 1) then q.y = q.y + 1 else break end
    end
  end

  p.charge = p.charge - M.CHARGE_MAX
  p.skillT = dur or M.skillDuration(1)
  p.fullControl = true
  st.log[#st.log + 1] = { pair = i, removed = #rows, skill = true }
  return #rows
end

return M
