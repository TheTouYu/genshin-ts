--[[==========================================================================
 .scratch/mp-proto/render/mp_pair.lua —— task-2 出图场景：对单元面板 + 名字牌 + 观战者
 SPEC: 'names'（对局屏 + 盘下 2 个对单元 + 两块活动块带同色小字）| 'spec'（同上 + 观战徽章）
 依赖（assemble.mjs 内联）：CFG / LAY / KIT / SKV / PAIR / COMMON / PLT / RND
 坐标：中心原点、y 向上（mp_common 口径）。对单元行由 view_pair.row 从**棋盘矩形**反解。

 场景职责边界（别把这些搬进 view_pair）：
   · 棋盘/堆叠/活动块/预览/顶部条/得分 —— 全部走 mp_common（与 task-1/3 同一张对局屏）
   · 自己那一对的技能按钮 —— 调 view_skill.zone() 真身（官方 Q 圆盘），**不手绘**
   · 别人的对单元 —— view_pair 的"环 + 充能"降级形态
   · 名字牌 —— 放**左侧空带**竖排：盘下 110px 已被对单元行占满（v7 G5 的落点裁决见模块头注释）
==========================================================================]]
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__

local W, H, R = 1600, 900, nil
local PT, RD, C, PR, SUITE, PITCH, CELL, SC
local nK = 0
local function key(tag) nK = nK + 1 return tag .. nK end

local function build()
  C = COMMON.new { W = W, H = H, mode = 'coop', render = RD }
  local KITI = KIT.new { layers = LAY }
  SC = C.S
  PITCH, CELL = C.PITCH, C.CELL
  PR = PAIR.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY,
    skillColor = SKV.COLOR.green, bg = C.theme.bg }
  SUITE = SKV.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY }

  -- 盘上抬 16：盘下要塞「对单元行 + 键位行」两件事（本模块头注释里有算术）
  local L = C.layout { playerCols = 12, raiseY = -16 }
  local SH = CFG.SHAPES
  local PC = PR.COLOR.pair

  C.background()
  local bA = C.boardOf(L.ax0, L.plCols, L)
  local bB = C.boardOf(L.bx0, L.aiCols, L)
  C.board(L.ax0, L.plCols, C.theme.frame, L)
  C.board(L.bx0, L.aiCols, CFG.MODE_THEME['ai-battle'].frame, L)

  -- ===== 堆叠（中盘：底两行有货，好读"方块落在堆上/被队友托住"）=====
  local function cellsRow(cx, cols, row, from, to, color)
    local bw = cols * PITCH
    for c = from, to do
      C.rect(key('stk'), cx - bw / 2 + (c + 0.5) * PITCH,
        L.topY - (row + 0.5) * PITCH, CELL, CELL, color, nil, 'board')
    end
  end
  local mixCols = { 'I', 'O', 'T', 'S', 'Z', 'J', 'L' }
  for c = 0, 11 do
    cellsRow(L.ax0, bA.cols, 19, c, c, SH[mixCols[(c % 7) + 1]].color)
  end
  for c = 0, 9 do cellsRow(L.ax0, bA.cols, 18, c, c, CFG.COL_GRAY) end
  for c = 0, 6 do cellsRow(L.bx0, bB.cols, 19, c, c, CFG.COL_GRAY) end
  for c = 2, 8 do cellsRow(L.bx0, bB.cols, 18, c, c, SH[mixCols[(c % 7) + 1]].color) end

  -- ===== 两块活动块：P12 的 T（落在堆上）/ P34 的 S（压在队友那块上面 ⇒ 被托住）=====
  C.piece(L.ax0, bA.cols, L, 16, 4, SH.T.cells, CFG.COL_PURPLE, 'pcA')
  C.piece(L.ax0, bA.cols, L, 14, 4, SH.S.cells, CFG.COL_GREEN, 'pcB')

  local function pieceBox(cx, cols, row, col, cells)
    local bw = cols * PITCH
    local r0, r1, c0, c1 = 9, -9, 9, -9
    for i = 1, #cells do
      local cc = cells[i]
      if cc[1] < r0 then r0 = cc[1] end
      if cc[1] > r1 then r1 = cc[1] end
      if cc[2] < c0 then c0 = cc[2] end
      if cc[2] > c1 then c1 = cc[2] end
    end
    local x0 = cx - bw / 2 + (col + c0 - 1) * PITCH
    local x1 = cx - bw / 2 + (col + c1) * PITCH
    local y1 = L.topY - (row + r0 - 1) * PITCH
    local y0 = L.topY - (row + r1) * PITCH
    return (x0 + x1) / 2, (y0 + y1) / 2, x1 - x0, y1 - y0
  end

  -- §5.1：方块上的同色 P12 小字（与对单元面板同一套编码）。
  -- 位置 = **自己那一块的最上面一行格心**（不是包围盒边沿）：两块上下相邻时（被托住），
  -- 边沿小字会落到队友的块上；放进自己顶上那一格才既"在方块上"又不糊别人的块。
  local function cellCenterX(cx, cols, col) return cx - (cols * PITCH) / 2 + (col + 0.5) * PITCH end
  local function cellCenterY(row) return L.topY - (row + 0.5) * PITCH end
  local tagW, tagH = 40 * SC, 20 * SC
  C.pill(key('tagBg'), cellCenterX(L.ax0, bA.cols, 5), cellCenterY(16), tagW, tagH,
    C.C(255, 255, 255, 255), 'hud')
  C.push(PR.pieceTag { x = cellCenterX(L.ax0, bA.cols, 5), y = cellCenterY(16), k = SC,
    key = 'pcTagA', pair = 1, tag = 'P12' })
  local _, _, sW, sH = pieceBox(L.ax0, bA.cols, 14, 4, SH.S.cells)  -- 只要包围盒尺寸（描边用）
  C.pill(key('tagBg'), cellCenterX(L.ax0, bA.cols, 5), cellCenterY(14), tagW, tagH,
    C.C(255, 255, 255, 255), 'hud')
  -- 方块标签只有小字（用户 2026-12-07 否决常驻光圈；接触反馈走 collide 闪白+轻抖+音效）
  C.push(PR.pieceTag { x = cellCenterX(L.ax0, bA.cols, 5), y = cellCenterY(14), k = SC,
    key = 'pcTagB', pair = 2, tag = 'P34' })

  -- ===== 盘下对单元行（2 对）：P12 自己（高亮圈 + 充能 32/40）/ P34（被托住 + 充能 18/40）=====
  C.push(PR.row {
    board = { cx = L.ax0, bottom = L.bottomY, cols = L.plCols, pitch = PITCH },
    k = SC,
    pairs = {
      { key = 'rowA', pair = 1, tag = 'P12', own = true, charge = 32, max = 40 },
      { key = 'rowB', pair = 2, tag = 'P34', charge = 18, max = 40, held = true },
    },
  })

  -- ===== 名字牌（左侧空带竖排）：P12 正常 / P34 挂「等队友让位」 =====
  local nmX = (-W / 2 + L.left) / 2
  C.push(PR.nameTag { x = nmX, y = 164 * SC, k = SC, key = 'ntA', pair = 1, tag = 'P12',
    players = { { no = 1, name = '纳西妲' }, { no = 2, name = '纳西妲' } } })
  C.push(PR.nameTag { x = nmX, y = 44 * SC, k = SC, key = 'ntB', pair = 2, tag = 'P34', held = true,
    players = { { no = 3, name = '纳西妲' }, { no = 4, name = '纳西妲' } } })

  -- ===== 自己那一对的技能按钮：view_skill.zone() 真身（官方 Q 圆盘 + 充能环 + Z 键帽）=====
  local okZ, zon = pcall(function()
    return SUITE.zone { canvas = { W, H }, device = 'pc', scale = SC, state = 'ready',
      place = 'left', charge = true, energy = 32, energyMax = 40, lv = 1, keyLabel = 'Z' }
  end)
  if okZ and type(zon) == 'table' then C.push(zon) end

  -- ===== 常驻 HUD（与 task-1 同一套）=====
  C.topBar(L, {})
  C.scorePad(L, { score = 1240, lines = 9, level = 2, filled = 37, best = 4820 })
  C.previews {
    { tag = 'P12', color = PC[1], cells = SH.O.cells, fill = CFG.COL_YELLOW },
    { tag = 'P34', color = PC[2], cells = SH.S.cells, fill = CFG.COL_GREEN },
  }
  C.txt('aiName', 'AI 盘', L.bx0, L.bottomY - 26, 200, 13, C.SUB)
  C.txt('aiScore', '得分 0　消行 0', L.bx0, L.bottomY - 52, 240, 12, C.SUB)
  C.txt('aiLv', '等级 1　落块 1', L.bx0, L.bottomY - 76, 240, 12, C.SUB)

  -- ===== 底部一行：观战者只出「观战提示」，**不画任何键位**（v7 §5.4）=====
  if SPEC == 'spec' then
    C.push(PR.spectator { canvas = { W, H }, k = SC, count = 1, hintY = -H / 2 + 20 })
  else
    C.keyHint(nil, -H / 2 + 20)
  end

  return C.commit()
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_pair: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  PT = PLT.new { game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } }
  RD = RND.new { platform = PT, layers = LAY, log = function() end }
  local okB, errB = pcall(build)
  if not okB then print('MP_PAIR_ERR :: ' .. tostring(errB)) end
end

function OnUpdate(dt) end
function OnDestroy() end
