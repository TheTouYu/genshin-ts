--[[==========================================================================
 .scratch/mp-proto/render/mp_scene.lua —— T1 本地渲染原型（1 盘 2 活动块）
 ----------------------------------------------------------------------------
 独立场景：**不挂 main.lua、不 require lua/tetris/**，只跑 duo.lua 的规则 + 自己画。
 目的（T1 acceptance）：出图验证 互撞 / 垫脚石 / 被托住不能锁 / 消行下移 / 技能清 2 行，
 以及「对单元（P12 + 技能图标）」在同屏 4 个时的密度。
 场景由构建期常量 SCEN 选择（a/b/c/d），每个场景在自己的 studio 里独立渲染。

 画什么：左 AI 盘（10 列，固定难度，空）、右玩家盘（12 列 = 2 对）、
 盘下缘一排「对单元」面板（P12 / P35 + 技能图标 + 充能环 + 状态）。
 色板是原型近似色（正式接 main.lua 时改回 config.lua 的真源色）。
==========================================================================]]

local SCEN = '__SCEN__'

local TPL_CELL  = __GUID_CELL__
local TPL_STEXT = __GUID_STEXT__

local COL = {
  bg      = 0xFF1B2027,
  board   = 0xFF11161C,
  grid    = 0xFF2A323C,
  stack   = 0xFF6E7C8C,
  garbage = 0xFF8A8F96,
  p1      = 0xFF3FBFAE,   -- P12 对色（青）
  p1dim   = 0x883FBFAE,
  p2      = 0xFFE0913F,   -- P35 对色（橙）
  p2dim   = 0x88E0913F,
  text    = 0xFFE9EDF2,
  dim     = 0xFF9AA5B1,
  panel   = 0xFF232B34,
  ok      = 0xFF6BD08A,
  warn    = 0xFFE0B050,
  ring    = 0xFF3A4652,
}

local W, H = 1600, 900

local R = nil   -- root control

local function mk(tpl, w, h, x, y, color, text, font)
  local ctl = game.InstantiateClientUIControl(tpl, R)
  if not ctl then return nil end
  -- 文本框：框高必须 >= fontSize*1.45+4，否则引擎 fits=false ⇒ 整条一个字都不画（skill 硬判据）
  if text ~= nil then
    local fs0 = font or 16
    h = math.max(h, math.floor(fs0 * 1.45 + 4) + 4)
  end
  pcall(function() ctl:SetSizeDelta(w, h) end)
  -- 引擎坐标：锚点原点在**画布中心**、y 轴向上；本文件所有调用点写的是「绝对左上原点」坐标，
  -- 转发到这里统一换算，免得每个调用点各写一次还写错符号（首版就是因为没换算出图全被推到右边）。
  pcall(function() ctl:SetAnchoredPosition(x - W / 2, H / 2 - y) end)
  if color ~= nil then pcall(function() ctl.imageColor = color end) end
  if text ~= nil then
    pcall(function() ctl.text = text end)
    pcall(function() ctl.fontSize = font or 16 end)
    pcall(function() ctl.fontColor = COL.text end)
  end
  return ctl
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R     -- 挂脚本的控件本身（与 main.lua 同口径：root = script.object）
  if not R then error('mp_scene: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local DUO = __DUO__
  build(DUO)
end

function OnUpdate(dt) end
function OnDestroy() end

function build(DUO)
  -- ===== 场景搭建（规则状态用 duo.lua 真跑，不手搓堆叠）=====
  local st = DUO.new({ cols = 12, rows = 20, pairs = 2,
    queues = { { 'O', 'T' }, { 'L', 'S' } } })
  local note = ''
  local pairState = { '就绪', '就绪' }

  if SCEN == 'a' then
    -- 互撞：两块同一高度，右边那块左移被左边挡住
    DUO.setPiece(st, 1, 'O', 4, 8, 0)
    DUO.setPiece(st, 2, 'O', 8, 8, 0)
    local moved = 0
    while DUO.canMove(st, 2, -1, 0) and moved < 10 do DUO.move(st, 2, -1); moved = moved + 1 end
    note = '互撞：P35 左移 ' .. moved .. ' 格后被 P12 挡住（canMove=false），两块的空中体积不可重叠'
  elseif SCEN == 'b' then
    -- 垫脚石：P12 悬空的 I 当平台，P35 落到它上面；被托住 ⇒ 不能锁
    DUO.setPiece(st, 1, 'I', 4, 13, 0)
    DUO.setPiece(st, 2, 'O', 5, 8, 0)
    local n = 0
    while DUO.canMove(st, 2, 0, 1) and n < 20 do DUO.stepDown(st, 2); n = n + 1 end
    local canLock = DUO.canLock(st, 2)
    pairState[2] = '等队友让位'
    note = '垫脚石：P35 向下 ' .. n .. ' 格后停在 P12 的 I 条上（支撑者未锁定 → canLock='
      .. tostring(canLock) .. '，悬停等待）'
  elseif SCEN == 'c' then
    -- 消行下移：底部 2 行各缺 1 格，P12 落块补齐 → 消 2 行，P35 整体下移 2 格
    for r = 19, 20 do
      for c = 1, 10 do st.stack[r][c] = 0xFF6E7C8C end     -- 只填 1..10 列
    end
    DUO.setPiece(st, 1, 'O', 11, 19, 0)   -- O 补第 11、12 列 → 两行同时满
    DUO.setPiece(st, 2, 'O', 4, 10, 0)
    local yBefore = st.pairs[2].y
    DUO.lock(st, 1)
    local yAfter = st.pairs[2].y
    note = '消行下移：P12 补满底部 2 行 → 消 2 行；P35 活动块从 y=' .. yBefore ..
      ' 下移到 y=' .. yAfter .. '（记分与充能归触发者 P12）'
  elseif SCEN == 'd' then
    -- 技能：P12 满充能（40）放技能 → 删最底部 2 个有内容的行，全盘下移；P12 进全控
    for r = 17, 20 do
      for c = 1, 12 do if (r + c) % 5 ~= 0 then st.stack[r][c] = 0xFF6E7C8C end end
    end
    DUO.setPiece(st, 1, 'T', 4, 10, 0)
    DUO.setPiece(st, 2, 'O', 8, 12, 0)
    st.pairs[1].charge = DUO.CHARGE_MAX
    st.pairs[2].charge = 23
    local okCast, msg = DUO.castSkill(st, 1, DUO.pairSkillDuration(3, 3))
    pairState[1] = '全控中'
    note = '技能（小草神）：P12 消耗 40 充能 → 立刻删除最底部 2 个有内容的行，上方内容与两块活动块整体下移 2 格；P12 进入全控 15 秒（' .. tostring(msg or '') .. '）'
  end

  -- ===== 布局（全部用「绝对左上原点」坐标，mk 内部换算成引擎的画布中心原点）=====
  mk(TPL_CELL, W, H, W / 2, H / 2, COL.bg)          -- 整屏底（盖掉工程自带的演示 UI）
  local rows, aiCols, plCols, cell = 20, 10, 12, 30
  local boardH = rows * cell
  local aiW, plW = aiCols * cell, plCols * cell
  local gap = 80
  local totalW = aiW + gap + plW
  local left = math.floor((W - totalW) / 2)
  local boardTop = 130
  local aiCX = left + aiW / 2
  local plCX = left + aiW + gap + plW / 2
  local aiTop, plTop = boardTop, boardTop

  local function cellX(cx, cols, c) return cx - cols * cell / 2 + (c - 0.5) * cell end
  local function cellY(top, r) return top + (r - 0.5) * cell end

  -- 标题 + 说明
  mk(TPL_STEXT, W - 80, 34, W / 2, 42, nil, 'T1 本地渲染原型 · 1 盘 2 活动块 · 场景 ' .. SCEN, 22)
  mk(TPL_STEXT, W - 120, 26, W / 2, 78, nil, note, 15)

  -- 盘底板 + 盘名
  mk(TPL_CELL, aiW + 12, boardH + 12, aiCX, aiTop + boardH / 2, COL.board)
  mk(TPL_CELL, plW + 12, boardH + 12, plCX, plTop + boardH / 2, COL.board)
  mk(TPL_STEXT, 240, 24, aiCX, boardTop - 24, nil, 'AI · 10 列 · 固定难度', 15)
  mk(TPL_STEXT, 280, 24, plCX, boardTop - 24, nil, '玩家 · 12 列（2 对）', 15)

  -- 列分隔线：右盘每 2 列一条，直观看出「10+2×(对数-1)」的加宽
  for c = 3, plCols, 2 do
    mk(TPL_CELL, 1, boardH, plCX - plW / 2 + (c - 1) * cell, plTop + boardH / 2, COL.grid)
  end

  -- 堆叠
  for r = 1, rows do
    for c = 1, plCols do
      local v = st.stack[r][c]
      if v and v ~= 0 then
        mk(TPL_CELL, cell - 2, cell - 2, cellX(plCX, plCols, c), cellY(plTop, r), v)
      end
    end
  end

  -- 活动块（每对一块，带同色 P 标签）
  local PC = { COL.p1, COL.p2 }
  local PCDIM = { COL.p1dim, COL.p2dim }
  local LABEL = { 'P12', 'P35' }
  local function drawPiece(i)
    local p = st.pairs[i]
    if not p or not p.name then return end
    local cells = DUO.cellsOf(p.name, p.rot or 0)
    local color = PC[i]
    if i == 2 and SCEN == 'b' then color = PCDIM[i] end   -- 被托住：半透明描边感
    local minc, maxc, maxr = 99, -99, -99
    for _, cc in ipairs(cells) do
      minc = math.min(minc, cc[1]); maxc = math.max(maxc, cc[1]); maxr = math.max(maxr, cc[2])
      mk(TPL_CELL, cell - 2, cell - 2,
        cellX(plCX, plCols, p.x + cc[1] - 1), cellY(plTop, p.y + cc[2] - 1), color)
    end
    -- 标签放**块底之下**：块贴着顶行时放上面会撞到盘名/标题（场景 c 首版实证）
    mk(TPL_STEXT, 70, 20,
      cellX(plCX, plCols, p.x + (minc + maxc) / 2 - 0.5),
      cellY(plTop, p.y + maxr) + cell / 2 + 11, nil, LABEL[i], 13)
  end
  drawPiece(1); drawPiece(2)

  -- ===== 对单元面板（P12 / P35）：图标 + 充能刻度环 + 状态 =====
  local panelY = boardTop + boardH + 56
  local pw, ph = 200, 64
  local rowW = pw * 2 + 16
  for i = 1, 2 do
    local px = plCX - rowW / 2 + pw / 2 + (i - 1) * (pw + 16)
    mk(TPL_CELL, pw, ph, px, panelY, COL.panel)
    local iconX = px - pw / 2 + 34
    mk(TPL_CELL, 30, 30, iconX, panelY, PC[i])
    local charge = st.pairs[i].charge or 0
    local ratio = math.min(1, charge / DUO.CHARGE_MAX)
    local lit = math.floor(ratio * 12 + 0.5)
    for k = 0, 11 do
      local ang = (k / 12) * math.pi * 2 - math.pi / 2
      mk(TPL_CELL, 6, 6, iconX + math.cos(ang) * 25, panelY + math.sin(ang) * 25,
        (k < lit) and COL.ok or COL.ring)     -- 底轨常显，充能越多越绿
    end
    mk(TPL_STEXT, 70, 22, px - pw / 2 + 108, panelY - 14, nil, LABEL[i], 17)
    mk(TPL_STEXT, 90, 20, px - pw / 2 + 108, panelY + 13, nil, charge .. '/' .. DUO.CHARGE_MAX, 14)
    mk(TPL_STEXT, 100, 20, px + pw / 2 - 46, panelY, nil, pairState[i], 13)
  end
  mk(TPL_STEXT, 900, 24, plCX, panelY + 52, nil,
    '对单元：P12 = 玩家1+2，P35 = 玩家3+5（图标 + 充能环 + 状态）', 14)
end
