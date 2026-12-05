MP_DUO = (function()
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

end)()
--[[==========================================================================
 .scratch/mp-proto/render/mp_scene.lua —— T1 本地渲染原型（1 盘 2 活动块）
 ----------------------------------------------------------------------------
 视觉基准 = 现网 docs/shots/dual-audit/pc-16-9-ai.png（AI 在右）/ pc-16-9-coop.png：
   浅底 + 白棋面 + 浅蓝网格 + 青色外框 + 左上计分区 + 右侧「下一个」列 + 顶部标题 + 底部键位行。
   颜色/几何全部抄 config.lua + view_board.lua（出处见下方 PAL 注释），不自己调色。
 相对现网只加本轮要验的三样：玩家盘 12 列、同盘 2 个活动块、盘下一排对单元面板。
 技能图标**复用现网图元词汇**：ring(100006) 环 + fourstar(100004) 四角星 + 20 颗进度圆点
 （view_skill.lua M.DOTS=20 / view_charge_guide 的四角星），不自造色块。
==========================================================================]]

local SCEN = 'col'
local TPL_CELL  = 1073742105
local TPL_STEXT = 1073742106
local IMG_RING, IMG_STAR, IMG_CIRCLE = 100006, 100004, 100002

local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
local COL_EMPTY = C(255, 252, 253, 255)   -- config.lua:193
local COL_CYAN  = C(255, 60, 220, 240)    -- :194
local COL_YELLOW= C(255, 245, 210, 60)    -- :195
local COL_PURPLE= C(255, 170, 80, 240)    -- :196
local COL_GREEN = C(255, 90, 220, 110)    -- :197
local COL_RED   = C(255, 240, 80, 90)     -- :198
local COL_BLUE  = C(255, 70, 130, 240)    -- :199
local COL_ORANGE= C(255, 245, 160, 60)    -- :200
local COL_GRAY  = C(255, 146, 158, 178)   -- :202
local TH = { bg = C(255, 232, 249, 255), plate = C(255, 210, 241, 252), frame = C(255, 62, 146, 176) } -- modeTheme.coop
local AI_FRAME = C(255, 108, 142, 206)                                -- modeTheme['ai-battle'].frame
local TEXT   = C(255, 58, 74, 92)
local TEXT_D = C(255, 120, 136, 152)
local CARD   = C(255, 255, 255, 255)
local CARD_E = C(255, 206, 233, 244)
local HILITE = C(255, 255, 92, 78)        -- 碰撞高亮（红）
local HILITE_S = C(90, 255, 92, 78)       -- 高亮半透明底

local PIECE_COL = { I = COL_CYAN, O = COL_YELLOW, T = COL_PURPLE, S = COL_GREEN,
                    Z = COL_RED, J = COL_BLUE, L = COL_ORANGE }
local PAIR_COL  = { C(255, 88, 100, 224), C(255, 226, 108, 60) }   -- P12 / P35（只用在文字，不用线）
local PAIR_NAME = { 'P12', 'P35' }

local W, H = 1600, 900
local R, DUO = nil, nil
local CELL, PITCH = 30, 33

local function mk(tpl, w, h, ax, ay, color, text, font)
  local ctl = game.InstantiateClientUIControl(tpl, R)
  if not ctl then return nil end
  if text ~= nil then
    local fs0 = font or 16
    h = math.max(h, math.floor(fs0 * 1.45 + 4) + 4)
  end
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(ax - W / 2, H / 2 - ay) end)
  if color ~= nil then pcall(function() ctl.imageColor = color end) end
  if text ~= nil then
    pcall(function() ctl.text = text end)
    pcall(function() ctl.fontSize = font or 16 end)
    pcall(function() ctl.fontColor = TEXT end)
    pcall(function() ctl.horizontalAlignment = 'Middle' end)
  end
  return ctl
end

-- 图元：复用 ui.lua 的 BG_IMG（100001 rect / 100002 circle / 100004 fourstar / 100006 ring）
local function img(kind, w, h, ax, ay, color)
  local ctl = game.InstantiateClientUIControl(TPL_CELL, R)
  if not ctl then return nil end
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(ax - W / 2, H / 2 - ay) end)
  local id = ({ ring = IMG_RING, fourstar = IMG_STAR, circle = IMG_CIRCLE })[kind] or nil
  if id then
    local enumT = (type(Enum) == 'table' and Enum.ImageSource) or nil
    local ok = false
    if enumT and enumT.StaticReference ~= nil then
      ok = pcall(function() ctl:SetImage(enumT.StaticReference, id) end)
    end
    if not ok then pcall(function() ctl:SetImage('StaticReference', id) end) end
  end
  if color ~= nil then pcall(function() ctl.imageColor = color end) end
  return ctl
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_scene: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  DUO = MP_DUO
  local S = 1.10
  CELL  = math.floor(28 * S + 0.5)
  PITCH = CELL + math.floor(2 * S + 0.5)
  local okB, errB = pcall(build)
  if not okB then print('MP_SCENE_ERR :: ' .. tostring(errB)) end
end
function OnUpdate(dt) end
function OnDestroy() end

local function board(cx, top, cols, rows, toned, frameCol, filled)
  local bw, bh = cols * PITCH, rows * PITCH
  mk(TPL_CELL, bw, bh, cx, top + bh / 2, COL_EMPTY)
  for c = 1, cols - 1 do mk(TPL_CELL, 2, bh, cx - bw / 2 + c * PITCH, top + bh / 2, TH.plate) end
  for r = 1, rows - 1 do mk(TPL_CELL, bw, 2, cx, top + r * PITCH, TH.plate) end
  mk(TPL_CELL, bw + 4, 2, cx, top, frameCol)
  mk(TPL_CELL, bw + 4, 2, cx, top + bh, frameCol)
  mk(TPL_CELL, 2, bh + 4, cx - bw / 2 - 1, top + bh / 2, frameCol)
  mk(TPL_CELL, 2, bh + 4, cx + bw / 2 + 1, top + bh / 2, frameCol)
  for r = 1, rows do
    for c = 1, cols do
      local v = filled(r, c)
      if v then mk(TPL_CELL, CELL, CELL, cx - bw / 2 + (c - 0.5) * PITCH, top + (r - 0.5) * PITCH, v) end
    end
  end
end

function build()
  local rows, aiCols, plCols = 20, 10, 12
  local st = DUO.new({ cols = plCols, rows = rows, pairs = 2, queues = { { 'O', 'T' }, { 'L', 'S' } } })
  local note, pairState = '', { '就绪', '就绪' }
  local hitPair, hitCells = nil, nil     -- 碰撞高亮：哪一对、被挡住的格子
  local sfx = ''

  if SCEN == 'col' then
    DUO.setPiece(st, 1, 'I', 3, 9, 0)
    DUO.setPiece(st, 2, 'I', 8, 9, 0)
    local moved = 0
    while DUO.canMove(st, 2, -1, 0) and moved < 10 do DUO.move(st, 2, -1); moved = moved + 1 end
    hitPair = 2; hitCells = { st.pairs[2].x - 1, st.pairs[2].y }
    note = '互撞：P35 左移 ' .. moved .. ' 格后被 P12 挡住（canMove=false），两块体积不可重叠'
    sfx = 'SFX 20004 受击 0.459s + 碰撞帧高亮 0.15s'
  elseif SCEN == 'stand' then
    DUO.setPiece(st, 1, 'I', 3, 13, 0)
    DUO.setPiece(st, 2, 'O', 5, 8, 0)
    local n = 0
    while DUO.canMove(st, 2, 0, 1) and n < 20 do DUO.stepDown(st, 2); n = n + 1 end
    pairState[2] = '等队友让位'
    hitPair = 2; hitCells = { st.pairs[2].x, st.pairs[2].y + 2 }
    note = '垫脚石：P35 向下 ' .. n .. ' 格后停在 P12 的 I 条上（canLock=false），悬停等待'
    sfx = 'SFX 50883 落停 0.151s + 「等队友让位」描边呼吸'
  elseif SCEN == 'clear' then
    for r = 19, 20 do for c = 1, 10 do st.stack[r][c] = COL_GRAY end end
    DUO.setPiece(st, 1, 'O', 11, 19, 0)
    DUO.setPiece(st, 2, 'O', 4, 10, 0)
    local y0 = st.pairs[2].y
    DUO.lock(st, 1)
    note = '消行下移：P12 补满底部 2 行 → 消 2 行；P35 从 y=' .. y0 .. ' 下移到 y=' .. st.pairs[2].y
    sfx = 'SFX 50872 锁定 1.024s + 消行闪白（现网 sfx(SFX_CLEAR[2])）'
  elseif SCEN == 'skill' then
    for r = 17, 20 do for c = 1, 12 do if (r + c) % 5 ~= 0 then st.stack[r][c] = COL_GRAY end end end
    DUO.setPiece(st, 1, 'T', 4, 10, 0)
    DUO.setPiece(st, 2, 'O', 8, 12, 0)
    st.pairs[1].charge = DUO.CHARGE_MAX
    st.pairs[2].charge = 23
    DUO.castSkill(st, 1, DUO.pairSkillDuration(3, 3))
    pairState[1] = '全控中'
    note = '技能（小草神）：P12 消耗 40 充能 → 删最底部 2 个有内容行、上方与两块整体下移；P12 全控 15 秒'
    sfx = 'SFX 40441 纳西妲技能 + 草绿徽章'
  elseif SCEN == 'w-i' then
    DUO.setPiece(st, 1, 'I', 1, 8, 0)
    DUO.setPiece(st, 2, 'I', 6, 8, 0)
    note = '宽度样例（I，4 格宽）：12 列里放两条横 I 只占 8 列，中间剩 4 列；竖 I 只占 1 列'
  elseif SCEN == 'w-o' then
    DUO.setPiece(st, 1, 'O', 2, 8, 0)
    DUO.setPiece(st, 2, 'O', 9, 8, 0)
    note = '宽度样例（O，2 格宽）：12 列里两个 O 分居两侧，中间剩 8 列'
  elseif SCEN == 'w-t' then
    DUO.setPiece(st, 1, 'T', 2, 8, 0)
    DUO.setPiece(st, 2, 'L', 8, 8, 0)
    note = '宽度样例（T/L，3 格宽）：12 列里两块 3 宽并排后，中间只剩 2 列可互穿'
  end

  -- ===== 版面：玩家盘左、AI 盘右（与现网 AI 对抗同序）=====
  mk(TPL_CELL, W, H, W / 2, H / 2, TH.bg)
  mk(TPL_STEXT, W - 240, 36, W / 2, 34, nil, '方块大战 · 合作（2 对）', 26)
  mk(TPL_STEXT, W - 200, 24, W / 2, 68, nil, note, 14)
  if sfx ~= '' then mk(TPL_STEXT, 700, 22, W / 2, 96, nil, sfx, 12) end

  local boardTop, gap = 136, 96
  local bh = rows * PITCH
  local totalW = plCols * PITCH + gap + aiCols * PITCH
  local left = (W - totalW) / 2 + 60
  local plCX = left + plCols * PITCH / 2
  local aiCX = left + plCols * PITCH + gap + aiCols * PITCH / 2

  board(plCX, boardTop, plCols, rows, false, TH.frame, function(r, c)
    local v = st.stack[r][c]
    if v and v ~= 0 then return v end
  end)
  board(aiCX, boardTop, aiCols, rows, false, AI_FRAME, function() return nil end)

  -- 计分区（左上，与现网同序：得分/消行/等级/已填 + 最高）
  local sx = left - 240
  mk(TPL_STEXT, 340, 24, sx, boardTop + 26, nil, '得分 0　消行 0　等级 1　已填 0', 15)
  mk(TPL_STEXT, 220, 24, sx, boardTop + 58, nil, '最高 0', 15)
  mk(TPL_STEXT, 220, 24, sx, boardTop + 92, nil, '下一个', 15)
  for pr = 0, 1 do
    for pc = 0, 1 do
      mk(TPL_CELL, 14, 14, sx - 8 + pc * 16, boardTop + 122 + pr * 16, COL_YELLOW)
    end
  end

  -- 右侧：盘名（AI 在右，与现网一致）
  mk(TPL_STEXT, 200, 24, plCX, boardTop - 20, nil, '玩家 · 12 列（2 对）', 14)
  mk(TPL_STEXT, 200, 24, aiCX, boardTop - 20, nil, 'AI · 10 列 · 固定难度', 14)

  local function cx(c) return plCX - plCols * PITCH / 2 + (c - 0.5) * PITCH end
  local function cy(r) return boardTop + (r - 0.5) * PITCH end

  -- ===== 活动块：方块本色，无描边线；标签用对色文字放在块外（上下择空位）=====
  local function piece(i)
    local p = st.pairs[i]
    if not p or not p.name then return end
    local cells = DUO.cellsOf(p.name, p.rot or 0)
    local col = PIECE_COL[p.name] or COL_PURPLE
    local minc, maxc, minr, maxr = 99, -99, 99, -99
    for _, cc in ipairs(cells) do
      local c, r = p.x + cc[2] - 1, p.y + cc[1] - 1   -- duo.lua: cells = {row, col}
      minc, maxc = math.min(minc, c), math.max(maxc, c)
      minr, maxr = math.min(minr, r), math.max(maxr, r)
      mk(TPL_CELL, CELL, CELL, cx(c), cy(r), col)
    end
    local lx = (cx(minc) + cx(maxc)) / 2
    local lyUp = cy(minr) - PITCH / 2 - 12
    local lyDn = cy(maxr) + PITCH / 2 + 12
    local ly = (lyUp > boardTop + 4) and lyUp or lyDn          -- 贴顶就放下方，避免撞盘名
    local lab = mk(TPL_STEXT, 64, 18, lx, ly, nil, PAIR_NAME[i], 14)
    if lab then pcall(function() lab.fontColor = PAIR_COL[i] end) end
  end
  piece(1); piece(2)

  -- ===== 碰撞高亮：被挡那一侧画一条亮线 + 半透明底 + 「碰撞」标签 =====
  if hitPair and hitCells then
    local c, r = hitCells[1], hitCells[2]
    local px, py = cx(c), cy(r)
    mk(TPL_CELL, CELL + 6, CELL + 6, px, py, HILITE_S)            -- 半透明红底
    mk(TPL_CELL, 5, CELL + 10, px - CELL / 2 - 2, py, HILITE)      -- 被挡侧亮线
    mk(TPL_CELL, CELL + 6, 3, px, py - CELL / 2 - 2, HILITE)       -- 上下各一条，闪一下能看见「顶住」
    mk(TPL_CELL, CELL + 6, 3, px, py + CELL / 2 + 2, HILITE)

  -- ===== 对单元面板（复用现网技能图标词汇：ring + fourstar + 20 点进度）=====
  local panelY = boardTop + bh + 42
  local pw, ph = 220, 48
  local rowW = pw * 2 + 14
  for i = 1, 2 do
    local px = plCX - rowW / 2 + pw / 2 + (i - 1) * (pw + 14)
    mk(TPL_CELL, pw, ph, px, panelY, CARD)
    mk(TPL_CELL, pw, 2, px, panelY - ph / 2, CARD_E)
    mk(TPL_CELL, pw, 2, px, panelY + ph / 2, CARD_E)
    local ix = px - pw / 2 + 28
    local charge = st.pairs[i].charge or 0
    local ratio = math.min(1, charge / DUO.CHARGE_MAX)
    img('ring', 44, 44, ix, panelY, C(150, 150, 190, 200))          -- 环底轨
    local lit = math.floor(ratio * 20 + 0.5)
    for k = 0, 19 do                                              -- 20 颗进度点（view_skill M.DOTS）
      local a = (k / 20) * math.pi * 2 - math.pi / 2
      img('circle', 4, 4, ix + math.cos(a) * 20, panelY + math.sin(a) * 20,
        (k < lit) and C(255, 74, 186, 110) or C(255, 226, 232, 240))
    end
    img('fourstar', 20, 20, ix, panelY, PAIR_COL[i])                -- 四角星 = 技能图标本体
    mk(TPL_STEXT, 60, 20, px - pw / 2 + 104, panelY - 11, nil, PAIR_NAME[i], 15)
    mk(TPL_STEXT, 70, 18, px - pw / 2 + 104, panelY + 11, nil, charge .. '/40', 13)
    mk(TPL_STEXT, 100, 18, px + pw / 2 - 52, panelY, nil, pairState[i], 13)
  end
  mk(TPL_STEXT, W - 120, 22, W / 2, 878, nil,
    'P1 ← → 移动 · ↑ 旋转 · ↓ 软降 · 空格 直落 · G 暂存 · Z 技能　|　P2 方向键 · 右Shift 直落 · 右Ctrl 暂存 · / 技能', 13)
end
