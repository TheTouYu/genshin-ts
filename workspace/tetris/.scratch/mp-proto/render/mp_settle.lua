--[[==========================================================================
 .scratch/mp-proto/render/mp_settle.lua —— task-3 出图场景：真实对局屏 + 多人结算浮层
 SPEC: 'rank'（A 四行排行榜·合作 4 人 2 对，P34 顶死）
       'winner'（B 胜方大字·**同一局数据**）
       'pvp'（A·8 人 4v4：蓝队 2 对 + 红队 2 对，蓝队胜）
 依赖（assemble.mjs 内联）：CFG / LAY / KIT / SETTLE / COMMON / PLT / RND
 坐标：中心原点、y 向上（mp_common 口径）。结算卡几何来自 view_settle 的 M.CARD/M.Y/M.BARS。
 结算层由 view_settle 的 S.settleMP 产出（真模块，不是手画），遮罩走 THEME.scrim 且压在对局屏之上。
==========================================================================]]
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__

local W, H, R = 1600, 900, nil
local PT, RD, C, ST, KK

local function build()
  local isPvp = (SPEC == 'pvp')
  local mode = isPvp and 'pvp' or 'coop'
  PT = PLT.new { game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } }
  RD = RND.new { platform = PT, layers = LAY, log = function() end }
  KK = KIT.new { layers = LAY }
  C = COMMON.new { W = W, H = H, mode = mode, render = RD }
  ST = SETTLE.new { config = CFG, layers = LAY, kit = KK }

  local L = C.layout { playerCols = 12, aiCols = (isPvp and 12 or 10), pvp = isPvp }
  local PITCH, CELL = C.PITCH, C.CELL
  local Cc = C.C
  -- 对色 4 套 = config 单源（青/橙/紫/绿，设计 §13.3 Q4）；不在这里手调色
  local PAIRC = { CFG.COL_CYAN, CFG.COL_ORANGE, CFG.COL_PURPLE, CFG.COL_GREEN }

  -- 一格（0 基 row/col）——与 view_board / view_fx 同一套格心公式
  local function putCell(cx, cols, row, col, color, key)
    local bw = cols * PITCH
    C.rect(key, cx - bw / 2 + (col + 0.5) * PITCH, L.topY - (row + 0.5) * PITCH,
      CELL, CELL, color, nil, 'board')
  end

  C.background()
  C.board(L.ax0, L.plCols, C.theme.frame, L)
  C.board(L.bx0, L.aiCols, isPvp and CFG.MODE_THEME.pvp.frame or CFG.MODE_THEME['ai-battle'].frame, L)

  -- ===== 左盘：一局进行到一半的残堆（合作/对抗共用）=====
  local SH = CFG.SHAPES
  local names = { 'I', 'O', 'T', 'S', 'Z', 'J', 'L' }
  local fillA = { 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18, 18,
    17, 17, 17, 17, 17, 17, 17, 0, 0, 17, 17, 17,
    16, 16, 0, 16, 16, 0, 0, 0, 0, 16, 16, 0,
    15, 0, 0, 15, 0, 0, 0, 0, 0, 15, 0, 0 }
  local gridA = {
    { 19, 'IIIIIIIIIIII' }, { 18, 'IIIIIIIIIIII' }, { 17, 'IIIIIII..III' },
    { 16, 'II.II....II.' }, { 15, 'I..I.....I..' },
  }
  for r = 1, #gridA do
    local row, pat = gridA[r][1], gridA[r][2]
    for col = 0, L.plCols - 1 do
      local ch = pat:sub(col + 1, col + 1)
      if ch ~= '.' and ch ~= '' then
        local nm = names[((row * 3 + col) % 7) + 1]
        putCell(L.ax0, L.plCols, row, col, SH[nm].color, 'stkA_' .. row .. '_' .. col)
      end
    end
  end
  -- 两块活动块（同盘多块：P12 的 T + P34 的 S）
  C.piece(L.ax0, L.plCols, L, 11, 3, SH.T.cells, SH.T.color, 'pcA')
  if isPvp then
    C.piece(L.ax0, L.plCols, L, 8, 8, SH.S.cells, SH.S.color, 'pcB')
  end

  -- ===== 右盘（AI 盘 / 红队盘）=====
  local gridB = {
    { 19, 'IIIIIIIIII' }, { 18, 'IIIIIIIIII' }, { 17, 'III..IIIII' },
    { 16, 'I.I..II..I' }, { 15, 'I....I...I' },
  }
  for r = 1, #gridB do
    local row, pat = gridB[r][1], gridB[r][2]
    for col = 0, L.aiCols - 1 do
      local ch = pat:sub(col + 1, col + 1)
      if ch ~= '.' and ch ~= '' then
        local nm = names[((row * 5 + col) % 7) + 1]
        putCell(L.bx0, L.aiCols, row, col, SH[nm].color, 'stkB_' .. row .. '_' .. col)
      end
    end
  end
  C.piece(L.bx0, L.aiCols, L, 12, 4, SH.L.cells, SH.L.color, 'pcR')

  -- ===== 常驻 HUD（结算层会把它压在遮罩之下，图里仍要能看出"这是一局进行中"）=====
  C.topBar(L, {
    nameA = isPvp and '蓝队 · 12 列' or '玩家侧 · 12 列',
    nameB = isPvp and '红队 · 12 列' or 'AI · 固定难度',
  })
  C.scorePad(L, { score = 1240, lines = 9, level = 2, filled = 37, best = 4820 })
  C.txt('aiName', isPvp and '红队盘' or 'AI 盘', L.bx0, L.bottomY - 26, 200, 13, C.SUB)
  C.txt('aiScore', '得分 1240　消行 12', L.bx0, L.bottomY - 52, 240, 12, C.SUB)
  C.txt('aiLv', '等级 4　落块 68', L.bx0, L.bottomY - 76, 240, 12, C.SUB)
  C.previews {
    { tag = 'P12', color = PAIRC[1], cells = SH.O.cells, fill = SH.O.color },
    { tag = 'P34', color = PAIRC[2], cells = SH.S.cells, fill = SH.S.color },
  }
  C.keyHint(nil, -H / 2 + 20)

  -- ===== 结算浮层（真模块：view_settle.S.settleMP）=====
  local opts
  if isPvp then
    opts = {
      layout = 'rank', mode = 'pvp', canvas = { W, H }, reason = 'topped',
      winner = { team = 'blue' },
      pairs = {
        { tag = 'P12', color = PAIRC[1], players = { 'P1', 'P2' }, score = 320, lines = 9,
          level = 2, team = 'blue' },
        { tag = 'P56', color = PAIRC[3], players = { 'P5', 'P6' }, score = 480, lines = 12,
          level = 3, team = 'blue' },
        { tag = 'P34', color = PAIRC[2], players = { 'P3', 'P4' }, score = 210, lines = 6,
          level = 2, team = 'red', toppedOut = true, lastPlayer = 'P4' },
        { tag = 'P78', color = PAIRC[4], players = { 'P7', 'P8' }, score = 90, lines = 3,
          level = 1, team = 'red' },
      },
    }
  else
    opts = {
      layout = (SPEC == 'winner') and 'winner' or 'rank', mode = 'coop',
      canvas = { W, H }, reason = 'topped',
      winner = { tag = 'P12' },
      ai = { score = 1240, lines = 12, level = 4 },
      pairs = {
        { tag = 'P12', color = PAIRC[1], players = { 'P1', 'P2' }, score = 320, lines = 9,
          level = 2, toppedOut = false, online = true },
        { tag = 'P34', color = PAIRC[2], players = { 'P3', 'P4' }, score = 210, lines = 6,
          level = 2, toppedOut = true, online = true, lastPlayer = 'P4' },
      },
    }
  end
  -- 操作带（2026-12-07 用户裁决「要」）：出图要看到两颗按钮在位。
  -- 回调是空函数——出图只验证几何/文案/热区，点下去不会真重开（避免场景副作用）。
  opts.device = 'pc'
  opts.onRestart = function() end
  opts.onHome = function() end
  C.push(ST.settleMP(opts))

  return C.commit()
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_settle: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('MP_SETTLE_ERR :: ' .. tostring(errB)) end
end

function OnUpdate(dt) end
function OnDestroy() end
