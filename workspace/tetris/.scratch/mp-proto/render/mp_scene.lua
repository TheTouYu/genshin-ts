--[[==========================================================================
 .scratch/mp-proto/render/mp_scene.lua —— T1 本地渲染原型（1 盘 2 活动块）
 ----------------------------------------------------------------------------
 视觉基准 = **现网单人/双人出图**（docs/shots/dual-audit/pc-16-9-coop.png）：
   · 浅底 + 白色棋面 + 细网格线 + 彩色外框；两屏左右并列；顶部标题、底部键位行。
   · 颜色**直接抄 config.lua** 的 MODE_THEME.coop 与 COL_EMPTY（见下 PAL，出处已标行号），
     几何抄 view_board.lua 的口径（PITCH = CELL+GAP，格心 (col-4.5)*PITCH）。
   · 不引 lua/ 的任何模块（避免动主线）：本文件是**独立场景**，只跑 duo.lua 的规则。
 相对现网只有三处增补（正是本轮要验的）：
   ① 玩家盘加宽到 12 列（2 对）；
   ② 同一块盘上 2 个活动块，各自带**对色描边 + P12/P35 标签**；
   ③ 盘下缘一排「对单元」面板（P12/P35 + 技能图标 + 充能环 + 状态）。
 场景由构建期常量 SCEN 选择（a/b/c/d）。
==========================================================================]]

local SCEN = '__SCEN__'
local TPL_CELL  = __GUID_CELL__
local TPL_STEXT = __GUID_STEXT__

-- ===== 调色（出处：config.lua）=====
local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
local COL_EMPTY = C(255, 252, 253, 255)   -- config.lua:193
local COL_CYAN  = C(255, 60, 220, 240)    -- :194
local COL_YELLOW= C(255, 245, 210, 60)    -- :195
local COL_PURPLE= C(255, 170, 80, 240)    -- :196
local COL_GREEN = C(255, 90, 220, 110)    -- :197
local COL_RED   = C(255, 240, 80, 90)     -- :198
local COL_BLUE  = C(255, 70, 130, 240)    -- :199
local COL_ORANGE= C(255, 245, 160, 60)    -- :200
local COL_GRAY  = C(255, 146, 158, 178)   -- :202 垃圾行
-- STYLE_A.modeTheme.coop（config.lua:534 → modeTheme 表）
local TH = {
  bg    = C(255, 232, 249, 255),
  plate = C(255, 210, 241, 252),
  frame = C(255, 62, 146, 176),
}
local CARD   = C(255, 255, 255, 255)
local CARD_E = C(255, 206, 233, 244)
local TEXT   = C(255, 58, 74, 92)
local TEXT_D = C(255, 120, 136, 152)
local OK_G   = C(255, 74, 186, 110)

local PIECE_COL = { I = COL_CYAN, O = COL_YELLOW, T = COL_PURPLE, S = COL_GREEN,
                    Z = COL_RED, J = COL_BLUE, L = COL_ORANGE }
-- 对色：只用在**描边 + 标签**上，不复用方块谱色（否则「这块是谁的」和「这是什么块」打架）
local PAIR_COL  = { C(255, 96, 108, 226), C(255, 236, 122, 74) }
local PAIR_NAME = { 'P12', 'P35' }

local W, H = 1600, 900
local R, DUO = nil, nil
local CELL, PITCH = 35, 37      -- S=1.25：CELL=floor(28*S)=35、GAP=floor(2*S)=2（与 main.lua 同口径）

local function mk(tpl, w, h, ax, ay, color, text, font, shape)
  local ctl = game.InstantiateClientUIControl(tpl, R)
  if not ctl then return nil end
  if text ~= nil then
    local fs0 = font or 16
    h = math.max(h, math.floor(fs0 * 1.45 + 4) + 4)   -- 框高不足 ⇒ 引擎 fits=false 整条不画
  end
  pcall(function() ctl:SetSizeDelta(w, h) end)
  -- 引擎原点在**画布中心**、y 向上；本文件调用点统一写「左上原点」坐标，这里换算
  pcall(function() ctl:SetAnchoredPosition(ax - W / 2, H / 2 - ay) end)
  if color ~= nil then pcall(function() ctl.imageColor = color end) end
  if shape then pcall(function() ctl.image = shape end) end
  if text ~= nil then
    pcall(function() ctl.text = text end)
    pcall(function() ctl.fontSize = font or 16 end)
    pcall(function() ctl.fontColor = TEXT end)
    pcall(function() ctl.horizontalAlignment = 'Middle' end)
  end
  return ctl
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_scene: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  DUO = __DUO__
  local S = math.min(W / 1280, H / 720)
  if S < 1 then S = 1 end
  if S > 2 then S = 2 end
  S = 1.10            -- 固定 1.10：现网 pc-16-9 用 1.25 时盘高 740 已占满画布，容不下对单元行
  CELL  = math.floor(28 * S + 0.5)
  PITCH = CELL + math.floor(2 * S + 0.5)
  build()
end

function OnUpdate(dt) end
function OnDestroy() end

-- 一块盘：浅底棋面 + 网格线 + 外框 + 已填格
local function buildBoard(cx, top, cols, rows, filled, frameCol)
  local bw, bh = cols * PITCH, rows * PITCH
  mk(TPL_CELL, bw, bh, cx, top + bh / 2, COL_EMPTY)                 -- 棋面（白）
  for c = 1, cols - 1 do                                            -- 竖网格线
    mk(TPL_CELL, 2, bh, cx - bw / 2 + c * PITCH, top + bh / 2, TH.plate)
  end
  for r = 1, rows - 1 do                                            -- 横网格线
    mk(TPL_CELL, bw, 2, cx, top + r * PITCH, TH.plate)
  end
  -- 外框（4 条，与现网同宽 2）
  mk(TPL_CELL, bw + 4, 2, cx, top, frameCol)
  mk(TPL_CELL, bw + 4, 2, cx, top + bh, frameCol)
  mk(TPL_CELL, 2, bh + 4, cx - bw / 2 - 1, top + bh / 2, frameCol)
  mk(TPL_CELL, 2, bh + 4, cx + bw / 2 + 1, top + bh / 2, frameCol)
  -- 已填格（只在有内容处建控件，省实例数）
  for r = 1, rows do
    for c = 1, cols do
      local v = filled(r, c)
      if v then
        mk(TPL_CELL, CELL, CELL,
          cx - bw / 2 + (c - 0.5) * PITCH, top + (r - 0.5) * PITCH, v)
      end
    end
  end
  return cx - bw / 2, top
end

function build()
  local rows, aiCols, plCols = 20, 10, 12
  local st = DUO.new({ cols = plCols, rows = rows, pairs = 2,
    queues = { { 'O', 'T' }, { 'L', 'S' } } })
  local note, pairState = '', { '就绪', '就绪' }

  if SCEN == 'a' then
    DUO.setPiece(st, 1, 'O', 4, 8, 0)
    DUO.setPiece(st, 2, 'O', 8, 8, 0)
    local moved = 0
    while DUO.canMove(st, 2, -1, 0) and moved < 10 do DUO.move(st, 2, -1); moved = moved + 1 end
    note = '互撞：P35 左移 ' .. moved .. ' 格后被 P12 挡住（canMove=false），两块体积不可重叠'
  elseif SCEN == 'b' then
    DUO.setPiece(st, 1, 'I', 4, 13, 0)
    DUO.setPiece(st, 2, 'O', 5, 8, 0)
    local n = 0
    while DUO.canMove(st, 2, 0, 1) and n < 20 do DUO.stepDown(st, 2); n = n + 1 end
    pairState[2] = '等队友让位'
    note = '垫脚石：P35 向下 ' .. n .. ' 格后停在 P12 的 I 条上，支撑者未锁定 → canLock='
      .. tostring(DUO.canLock(st, 2)) .. '，悬停等待'
  elseif SCEN == 'c' then
    for r = 19, 20 do
      for c = 1, 10 do st.stack[r][c] = COL_GRAY end
    end
    DUO.setPiece(st, 1, 'O', 11, 19, 0)
    DUO.setPiece(st, 2, 'O', 4, 10, 0)
    local y0 = st.pairs[2].y
    DUO.lock(st, 1)
    note = '消行下移：P12 补满底部 2 行 → 消 2 行；P35 从 y=' .. y0 .. ' 下移到 y='
      .. st.pairs[2].y .. '（记分与充能归触发者 P12）'
  elseif SCEN == 'd' then
    for r = 17, 20 do
      for c = 1, 12 do if (r + c) % 5 ~= 0 then st.stack[r][c] = COL_GRAY end end
    end
    DUO.setPiece(st, 1, 'T', 4, 10, 0)
    DUO.setPiece(st, 2, 'O', 8, 12, 0)
    st.pairs[1].charge = DUO.CHARGE_MAX
    st.pairs[2].charge = 23
    DUO.castSkill(st, 1, DUO.pairSkillDuration(3, 3))
    pairState[1] = '全控中'
    note = '技能（小草神）：P12 消耗 40 充能 → 立刻删最底部 2 个有内容的行、上方与两块活动块整体下移；P12 全控 15 秒'
  end

  -- ===== 版面（对齐现网：标题 42/76，盘 top=64，底部键位行 880）=====
  mk(TPL_CELL, W, H, W / 2, H / 2, TH.bg)                       -- 整屏底色
  local boardTop = 96
  local bh = rows * PITCH
  local totalW = aiCols * PITCH + 44 + plCols * PITCH
  local left = (W - totalW) / 2
  local aiCX = left + aiCols * PITCH / 2
  local plCX = left + aiCols * PITCH + 44 + plCols * PITCH / 2
  if plCX + plCols * PITCH / 2 > W - 24 then                        -- 兜底：贴边则整体左移
    local shift = plCX + plCols * PITCH / 2 - (W - 24)
    aiCX, plCX = aiCX - shift, plCX - shift
  end

  mk(TPL_STEXT, W - 240, 36, W / 2, 34, nil, '方块大战 · 合作（2 对）', 26)
  mk(TPL_STEXT, W - 200, 24, W / 2, 66, nil, note, 14)

  -- AI 盘（空盘，只用来看两屏比例）
  buildBoard(aiCX, boardTop, aiCols, rows, function() return nil end, TH.frame)
  -- 玩家盘
  buildBoard(plCX, boardTop, plCols, rows, function(r, c)
    local v = st.stack[r][c]
    if v and v ~= 0 then return v end
    return nil
  end, TH.frame)

  local function cellX(c) return plCX - plCols * PITCH / 2 + (c - 0.5) * PITCH end
  local function cellY(r) return boardTop + (r - 0.5) * PITCH end

  -- ===== 活动块：正常方块色 + 对色描边 + 标签 =====
  local function drawPiece(i)
    local p = st.pairs[i]
    if not p or not p.name then return end
    local cells = DUO.cellsOf(p.name, p.rot or 0)
    local col = PIECE_COL[p.name] or COL_PURPLE
    local minc, maxc, minr, maxr = 99, -99, 99, -99
    for _, cc in ipairs(cells) do
      local c, r = p.x + cc[1] - 1, p.y + cc[2] - 1
      minc, maxc = math.min(minc, c), math.max(maxc, c)
      minr, maxr = math.min(minr, r), math.max(maxr, r)
      mk(TPL_CELL, CELL, CELL, cellX(c), cellY(r), col)
    end
    -- 对色描边：bbox 四边各一条 2px（虚线感不做，先看归属能不能一眼认出）
    local pad = 3     -- 描边外扩：相邻两块共用边时不至于叠成一条粗线
    local x0, x1 = cellX(minc) - PITCH / 2 - pad, cellX(maxc) + PITCH / 2 + pad
    local y0, y1 = cellY(minr) - PITCH / 2 - pad, cellY(maxr) + PITCH / 2 + pad
    local pc = PAIR_COL[i]
    mk(TPL_CELL, x1 - x0, 3, (x0 + x1) / 2, y0, pc)
    mk(TPL_CELL, x1 - x0, 3, (x0 + x1) / 2, y1, pc)
    mk(TPL_CELL, 3, y1 - y0, x0, (y0 + y1) / 2, pc)
    mk(TPL_CELL, 3, y1 - y0, x1, (y0 + y1) / 2, pc)
    -- 标签贴在块底下方（贴顶行时放上面会撞盘名）
    mk(TPL_STEXT, 60, 18, (x0 + x1) / 2, y1 + 13, nil, PAIR_NAME[i], 14)
  end
  drawPiece(1); drawPiece(2)

  -- ===== 对单元面板：P12 / P35 + 技能图标 + 充能环 + 状态 =====
  local panelY = boardTop + bh + 46
  local pw, ph = 220, 48
  local rowW = pw * 2 + 14
  for i = 1, 2 do
    local px = plCX - rowW / 2 + pw / 2 + (i - 1) * (pw + 14)
    mk(TPL_CELL, pw, ph, px, panelY, CARD)
    mk(TPL_CELL, pw, 2, px, panelY - ph / 2, CARD_E)
    mk(TPL_CELL, pw, 2, px, panelY + ph / 2, CARD_E)
    local iconX = px - pw / 2 + 28
    mk(TPL_CELL, 26, 26, iconX, panelY, PAIR_COL[i])
    local charge = st.pairs[i].charge or 0
    local lit = math.floor(math.min(1, charge / DUO.CHARGE_MAX) * 12 + 0.5)
    for k = 0, 11 do
      local ang = (k / 12) * math.pi * 2 - math.pi / 2
      mk(TPL_CELL, 5, 5, iconX + math.cos(ang) * 21, panelY + math.sin(ang) * 21,
        (k < lit) and OK_G or TH.plate)
    end
    mk(TPL_STEXT, 60, 20, px - pw / 2 + 104, panelY - 11, nil, PAIR_NAME[i], 15)
    mk(TPL_STEXT, 70, 18, px - pw / 2 + 104, panelY + 11, nil, charge .. '/40', 13)
    mk(TPL_STEXT, 100, 18, px + pw / 2 - 52, panelY, nil, pairState[i], 13)
  end
  mk(TPL_STEXT, W - 120, 22, W / 2, 880, nil,
    'P1 ← → 移动 · ↑ 旋转 · ↓ 软降 · 空格 直落 · G 暂存 · Z 技能　|　P2 方向键 · 右Shift 直落 · 右Ctrl 暂存 · / 技能', 13)
end
