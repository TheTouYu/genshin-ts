--[[==========================================================================
 .scratch/mp-proto/render/mp_fxrun.lua —— task-B 出图场景：时间窗调度器 + 真模块拼装
 SPEC: 'base'（同一屏静态基线，不触发特效）| 'run'（按时间轴触发三个特效）
 依赖（assemble.mjs 内联）：CFG / LAY / KIT / FX / COMMON / PLT / RND / FXRUN

 证据链（这张图为什么算"真模块"）：
   lua/tetris/view_fx.lua 产描述（FXX.clear / FXX.collide / FXX.aura）
     → lua/tetris/core_fx_run.lua 调度（每帧 make(t) → spawn、t≥dur → despawn 恰好一次）
     → lua/tetris/render.lua 的 R.spawn / R.despawn 落真实控件。
   画面里每个特效节点都是这三个模块跑出来的，场景自身只画静态对局屏。

 时间轴（1/30 s 一帧；shot-fxrun.mjs 的 matrix 用 steps 选帧）：
   t=0.10 clear  （消 2 行；DUR 0.28 → t=0.38 despawn）
   t=0.45 collide（碰撞闪白；DUR 0.18 → t=0.63 despawn）
   t=0.85 aura   （技能光环；DUR 0.55 → t=1.40 despawn）
   三个窗口不重叠 ⇒ 任一帧最多 1 个窗口；RUNNER 的 limit 收到 3（硬约束：同一时刻最多 3 个）。

 每帧打印一行（probe 解析最后一行）：
   FX_RUN t=0.400 active=0 spawned=0 despawned=0 nodes=132 base=132
   nodes = RD.live()（当前控件数），base = 建屏完成时的控件数。
   ⇒ 「结束帧 nodes == base」就是「没有控件泄漏」；SPEC=base 与 SPEC=run 的静态屏逐节点相同。

 已知限制（不在本卡修，接线 main.lua 时要一起处理）：
   aura 的底光节点（view_fx.M.LAYER_GLOW='plate'）是 spawn 时才创建的，而引擎层序按创建顺序
   实现 ⇒ 它会落在已建好的 HUD 之上，而不是压在格子下。这是「R.spawn 给常驻屏追加低层节点」
   的固有代价，不是 core_fx_run 的调度问题；单机 main.lua 若要正确层序，应把底光并入整屏 apply。
==========================================================================]]
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__

local W, H, R = 1600, 900, nil
local PT, RD, C, FXX, RUNNER      -- 依赖名（CFG/LAY/KIT/FX/COMMON/PLT/RND/FXRUN）不可再 local 同名
local BASE = 0                    -- 建屏完成后的控件数（无泄漏基线）
local BOARD_A, LAYOUT             -- 玩家盘描述（view_fx 口径）+ 版面
local TL = { t = 0 }              -- 场景时间（秒）
local TRIG = {
  { at = 0.10, tag = 'clear' },
  { at = 0.45, tag = 'hit' },
  { at = 0.85, tag = 'aura' },
}

local function addClear()
  return RUNNER.add {
    tag = 'clear',
    dur = FX.DUR.clear,
    make = function(t)
      return FXX.clear { board = BOARD_A, rows = { 18, 19 }, t = t }
    end,
  }
end

local function addCollide()
  return RUNNER.add {
    tag = 'hit',
    dur = FX.DUR.hit,
    -- 接触格必须传**方块格**（view_fx 头注释坑①：白闪压空格 = 白压白看不见）。
    -- 这两格正好是下面 T(col1..3,row16) 与 S(col4..5,row16) 接触的两格。
    make = function(t)
      return FXX.collide { board = BOARD_A, cells = { { 3, 16 }, { 4, 16 } }, t = t }
    end,
  }
end

local function addAura()
  local L, B = LAYOUT, BOARD_A
  -- 中心 = 两块方块（row15..16 / col1..6）的重心；半径吃盘宽（PITCH×3.4，与 mp_fx 同口径）
  local x = L.ax0 - B.cols * C.PITCH / 2 + 4.0 * C.PITCH
  local y = L.topY - 16.0 * C.PITCH
  return RUNNER.add {
    tag = 'aura',
    dur = FX.DUR.aura,
    make = function(t)
      return FXX.aura { x = x, y = y, R = math.floor(C.PITCH * 3.4), t = t }
    end,
  }
end

local function build()
  PT = PLT.new { game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } }
  RD = RND.new { platform = PT, layers = LAY, log = function() end }
  C = COMMON.new { W = W, H = H, mode = 'coop', render = RD }
  FXX = FX.new { config = CFG, layers = LAY }
  RUNNER = FXRUN.new {
    spawn = function(list) RD.spawn(list) end,
    despawn = function(keys) RD.despawn(keys) end,
    limit = 3,                       -- 硬约束：同一时刻最多 3 个窗口（时间轴本身也不重叠）
  }

  local L = C.layout { playerCols = 12 }
  LAYOUT = L
  local CELL, PITCH = C.CELL, C.PITCH
  local PAIRC = { CFG.COL_CYAN, CFG.COL_ORANGE, CFG.COL_PURPLE, CFG.COL_GREEN }
  local stackCols = { 'I', 'O', 'T', 'S', 'Z', 'J', 'L' }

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
  BOARD_A = bA
  C.board(L.ax0, L.plCols, C.theme.frame, L)
  C.board(L.bx0, L.aiCols, CFG.MODE_THEME['ai-battle'].frame, L)

  -- 玩家盘：底两行排满（= clear 的目标行）、上方残堆（证明只闪那两行）、中盘两块相碰的方块
  for row = 18, 19 do
    fillRow(bA, row, bA.cols, function(col)
      return CFG.SHAPES[stackCols[((col + row) % 7) + 1]].color
    end)
  end
  fillRow(bA, 17, bA.cols, function(col)
    if col < 4 or col > 9 then return CFG.COL_GRAY end
  end)
  fillRow(bA, 16, bA.cols, function(col)
    if col == 2 or col == 9 or col == 10 then return CFG.COL_GRAY end
  end)
  C.piece(L.ax0, bA.cols, L, 15, 1, CFG.SHAPES.T.cells, CFG.COL_PURPLE, 'pcA')
  C.piece(L.ax0, bA.cols, L, 15, 4, CFG.SHAPES.S.cells, CFG.COL_GREEN, 'pcB')

  -- AI 盘：底部一点残堆，让右盘不是空板（证明特效只作用于玩家盘）
  fillRow(bB, 19, bB.cols, function(col)
    if col < 5 then return CFG.COL_GRAY end
  end)
  fillRow(bB, 18, bB.cols, function(col)
    if col == 2 or col == 3 then return CFG.COL_GRAY end
  end)

  -- 常驻 HUD（与 mp_fx 同一套，保证这张图能跟 fx-clear/fx-collide/fx-skill 并排比较）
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

  C.commit()
  BASE = RD.live()
  return #C.list
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_fxrun: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then
    print('MP_FXRUN_ERR :: ' .. tostring(errB))
    return
  end
  print(string.format('FX_RUN_START spec=%s nodes=%d base=%d', SPEC, RD.live(), BASE))
end

function OnUpdate(dt)
  if not RUNNER or not RD then return end
  local d = tonumber(dt) or 0
  TL.t = TL.t + d
  local res = RUNNER.update(d)
  if SPEC ~= 'base' then
    for i = 1, #TRIG do
      local tr = TRIG[i]
      if not tr.done and TL.t + 1e-6 >= tr.at then
        tr.done = true
        local id
        if tr.tag == 'clear' then id = addClear()
        elseif tr.tag == 'hit' then id = addCollide()
        else id = addAura() end
        if not id then print('MP_FXRUN_ERR :: 触发被调度器拒绝 tag=' .. tostring(tr.tag)) end
      end
    end
  end
  print(string.format('FX_RUN t=%.3f active=%d spawned=%d despawned=%d nodes=%d base=%d',
    TL.t, RUNNER.active(), res.spawned, res.despawned, RD.live(), BASE))
end

function OnDestroy() end
