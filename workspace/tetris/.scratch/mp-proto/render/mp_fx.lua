--[[==========================================================================
 .scratch/mp-proto/render/mp_fx.lua —— task-1 出图场景：对局屏 + 表现层特效
 SPEC: 'clear'（消行闪白） | 'collide'（碰撞闪白 + 轻抖） | 'skill'（技能释放光环）
 依赖（assemble.mjs 内联）：CFG / LAY / KIT / FX / COMMON / PLT / RND
 坐标：中心原点、y 向上（mp_common 口径）。棋盘/特效几何全部来自 view_fx 的格心公式。
==========================================================================]]
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__

local W, H, R = 1600, 900, nil
local PT, RD, C, FXX

local function build()
  local mode = 'coop'
  PT = PLT.new { game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } }
  RD = RND.new { platform = PT, layers = LAY, log = function() end }
  C = COMMON.new { W = W, H = H, mode = mode, render = RD }
  FXX = FX.new { config = CFG, layers = LAY }

  local L = C.layout { playerCols = 12 }
  local PITCH, CELL = C.PITCH, C.CELL
  -- 对色 4 套：直接用 config 的方块色板（青/橙/紫/绿），不要自造色。
  -- 理由（task-2 查出的一致性问题）：自造色会让"方块上的 P12 小字"与"面板上的 P12 标签"
  -- 漂成两种青 —— 同一个事实两处表达，正是本项目反复踩的"同一条规则两份实现"。
  local PAIRC = { CFG.COL_CYAN, CFG.COL_ORANGE, CFG.COL_PURPLE, CFG.COL_GREEN }
  local function fillRow(board, row, cols, fn)
    for col = 0, cols - 1 do
      local color = fn(col)
      if color then
        local x, y = FXX.cellCenter(board, col, row)
        C.rect('stk_' .. row .. '_' .. col, x, y, CELL, CELL, color, nil, 'board')
      end
    end
  end

  C.background()
  local bA = C.boardOf(L.ax0, L.plCols, L)
  local bB = C.boardOf(L.bx0, L.aiCols, L)
  C.board(L.ax0, L.plCols, C.theme.frame, L)
  C.board(L.bx0, L.aiCols, CFG.MODE_THEME['ai-battle'].frame, L)

  local SH = CFG.SHAPES
  local stackCols = { 'I', 'O', 'T', 'S', 'Z', 'J', 'L' }

  -- ===== 各场景的盘面 =====
  if SPEC == 'clear' then
    -- 底部两行将被消掉：整行 12 格排满（颜色按列轮换，模拟不同来源的块）
    for row = 18, 19 do
      fillRow(bA, row, bA.cols, function(col)
        local nm = stackCols[((col + row) % 7) + 1]
        return CFG.SHAPES[nm].color
      end)
    end
    -- 上方残堆（证明"消行只闪那两行，不闪整盘"）
    fillRow(bA, 17, bA.cols, function(col)
      if col < 4 or col > 9 then return CFG.COL_GRAY end
      return nil
    end)
    fillRow(bA, 16, bA.cols, function(col)
      if col == 2 or col == 9 or col == 10 then return CFG.COL_GRAY end
      return nil
    end)
    -- 活动块（T）刚落在这两行上方
    C.piece(L.ax0, bA.cols, L, 14, 4, CFG.SHAPES.T.cells, CFG.COL_PURPLE, 'pcA')
    -- 特效：两行闪白（t=0.05 → 包络平台）
    C.push(FXX.clear { board = bA, rows = { 18, 19 }, t = 0.05 })
  elseif SPEC == 'collide' then
    -- P12 的 T 与 P34 的 S 贴在一起：P34 左移被 P12 挡住（R1 空中碰撞）
    -- 格号换算：C.piece 的 col 参数是 0 基起始列 → T 占 col1..3(row10)/col2(row9)，
    -- S 从 col4 起 → 与 T 的 col3 相邻。**闪白必须打在这两格方块上**（打中间空格=白压白看不见）。
    C.piece(L.ax0, bA.cols, L, 15, 1, CFG.SHAPES.T.cells, CFG.COL_PURPLE, 'pcA')
    C.piece(L.ax0, bA.cols, L, 15, 4, CFG.SHAPES.S.cells, CFG.COL_GREEN, 'pcB')
    -- 盘底残堆（让画面像一局进行到一半的中盘）
    fillRow(bA, 19, bA.cols, function(col)
      if col < 6 then return CFG.COL_GRAY end
      return nil
    end)
    fillRow(bA, 18, bA.cols, function(col)
      if col == 1 or col == 2 or col == 5 then return CFG.COL_GRAY end
      return nil
    end)
    fillRow(bA, 17, bA.cols, function(col)
      if col == 2 then return CFG.COL_GRAY end
      return nil
    end)
    -- 特效：接触格闪白 + 轻抖（抖动只作用于棋盘组）
    local t = 0.03
    C.push(FXX.collide { board = bA, cells = { { 3, 16 }, { 4, 16 } }, t = t })
    local sx, sy = FXX.shake { t = t }
    for i = 1, #C.list do
      local n = C.list[i]
      local ly = n.layer
      if ly == 'plate' or ly == 'frame' or ly == 'board' then
        n.pos[1] = n.pos[1] + sx
        n.pos[2] = n.pos[2] + sy
      end
    end
  elseif SPEC == 'skill' then
    -- 技能释放瞬间：最底 2 个有内容的行刚被删，上方整体下移 2（这里直接画"删完"的盘面）
    fillRow(bA, 17, bA.cols, function(col)
      if col < 5 then return CFG.COL_GRAY end
      return nil
    end)
    fillRow(bA, 16, bA.cols, function(col)
      if col < 3 or col > 8 then return CFG.COL_GRAY end
      return nil
    end)
    fillRow(bA, 19, bA.cols, function(col)
      if col > 8 then return CFG.COL_GRAY end
      return nil
    end)
    -- 该对的活动块（被光环罩住的那块）
    C.piece(L.ax0, bA.cols, L, 11, 3, CFG.SHAPES.T.cells, CFG.COL_PURPLE, 'pcA')
    -- 特效：以该块格心为圆心的释放光环
    local px = L.ax0 - bA.cols * PITCH / 2 + (3 + 1.5) * PITCH
    local py = L.topY - (11 + 1.5) * PITCH
    C.push(FXX.aura { x = px, y = py, R = math.floor(PITCH * 3.4), t = 0.09 })
    -- 播报（设计 v7 §4：全队可见的徽章 + 播报；徽章在 view_pair，这里只出播报）
    local by = L.topY + 38
    C.pill('bcBd', 0, by, 560, 36, C.C(236, 116, 196, 128), 'toast')
    C.txt('bcTxt', '小草神：这次由你来决定', 0, by, 540, 16, C.C(255, 255, 255, 255), 'Middle', 'toast')
  end

  -- ===== 常驻 HUD =====
  C.topBar(L, {})
  C.scorePad(L, { score = 1240, lines = 9, level = 2, filled = 37, best = 4820 })
  C.previews {
    { tag = 'P12', color = PAIRC[1], cells = CFG.SHAPES.O.cells, fill = CFG.COL_YELLOW },
    { tag = 'P34', color = PAIRC[2], cells = CFG.SHAPES.S.cells, fill = CFG.COL_GREEN },
  }
  C.txt('aiName', 'AI 盘', L.bx0, L.bottomY - 26, 200, 13, C.SUB)
  C.txt('aiScore', '得分 0　消行 0', L.bx0, L.bottomY - 52, 240, 12, C.SUB)
  C.txt('aiLv', '等级 1　落块 1', L.bx0, L.bottomY - 76, 240, 12, C.SUB)
  C.keyHint(nil, -H / 2 + 20)

  return C.commit()
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_fx: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('MP_FX_ERR :: ' .. tostring(errB)) end
end

function OnUpdate(dt) end
function OnDestroy() end
