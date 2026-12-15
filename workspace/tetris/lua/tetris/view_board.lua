--[[==========================================================================
 tetris/view_board.lua —— 棋盘几何（纯函数：状态/配色 → 节点描述）
 ----------------------------------------------------------------------------
 从 main.lua 的「背板 + 200 格 + 4 条外框」创建段（历史位置 5877-5939）抽出的**纯几何**：
   格心 x = (col - 4.5) * PITCH      （col 0-based）
   格心 y = (9.5 - row) * PITCH      （row 0-based，上方为正）
 PITCH=30 / CELL=28 ⇒ cell1 = (-135, 285)，cell200 = (135, -285)（tests/01 断言的就是这组数）
 这些数字以前只存在于一个 755 行的 layout 函数里，改一个像素都要开模拟器验证；
 现在它是纯函数，tests-lua 里 50ms 就能证明「几何没变」。

 v691（第 3 项美术复用）：本模块成为**单人与多人棋盘美术的唯一来源**。
   · 单机仍走 B.board{...}（输出逐字节不变：boardPlate + 200 格 + 4 框）。
   · 多人（view_arena）走 B.arenaBoard{...}：与单机同一套 metrics / 格心 / 格子尺寸 /
     底板尺寸 / 外框几何 / 配色语义；支持 10–16 列、任意缩放（cell/pitch 由调用方给）。
     多人盘按「逐格方块」出节点（与单机 200 格视觉一致），格缝网格只画在**格与格之间**
     （不覆盖任何方块格：方块高光/边缘不被网格压住）；同色不再跨格合并。
   · B.ghost 给多人投影：以同格心/同格尺寸画淡色投影格（颜色由方块色向盘面白混），
     单机无投影，故只在多人路径使用。
   · B.framePos / B.cellIndex / B.cellPos 旧接口原样保留（单机 main 5115 行仍在用）。

 契约：Lua 5.3；纯函数；不 require / 不 print / 不碰引擎。
 ========================================================================]]

local M = {}

M.new = function(spec)
  spec = spec or {}
  local CFG = assert(spec.config, 'view_board: 需要 spec.config')
  local D = {
    cols = math.floor(tonumber(spec.cols) or CFG.COLS or 10),
    rows = math.floor(tonumber(spec.rows) or CFG.ROWS or 20),
    cell = tonumber(spec.cell) or CFG.CELL,
    pitch = tonumber(spec.pitch) or CFG.PITCH,
  }
  local B = {}

  -- ===== 共享几何（单机 B.board 与多人 B.arenaBoard 的唯一来源）=====
  -- opts 可覆盖 cols/rows/cell/pitch/frameW；cx/cy 为盘心（输出坐标系，默认 0,0）。
  local function metrics(opts)
    opts = opts or {}
    local cols = math.floor(tonumber(opts.cols) or D.cols)
    local rows = math.floor(tonumber(opts.rows) or D.rows)
    local cell = tonumber(opts.cell) or D.cell
    local pitch = tonumber(opts.pitch) or D.pitch
    local gap = pitch - cell
    local frameW = tonumber(opts.frameW) or 2
    return {
      cols = cols, rows = rows, cell = cell, pitch = pitch, gap = gap,
      w = cols * pitch, h = rows * pitch,
      -- 与单机 FRAME_SPECS 同式：10 列 30/28 ⇒ frameX=150；20 行 ⇒ frameY=300
      frameX = (cols * pitch - gap) / 2 + 1,
      frameY = (rows * pitch - gap) / 2 + 1,
      frameW = frameW,
      -- 底板比棋盘外沿每侧多 3px（单机 306×606 @ 300×600）
      plateW = cols * pitch + 6, plateH = rows * pitch + 6,
    }
  end
  B.metrics = metrics

  -- 0-based (col,row) 的格心（相对盘心 cx,cy；y 向上）
  local function centerOf(col, row, opts, g)
    opts = opts or {}
    g = g or metrics(opts)
    local cx = tonumber(opts.cx) or 0
    local cy = tonumber(opts.cy) or 0
    return cx + (col - (g.cols - 1) / 2) * g.pitch,
           cy + ((g.rows - 1) / 2 - row) * g.pitch
  end
  B.cellCenter = centerOf

  -- 四条外框（相对盘心）：与棋盘边缘对齐（竖线高/横线宽取「框到框」跨度，否则四角各伸出 ~16px）
  local function frameSpecs(g)
    local fw = g.frameW
    return {
      { -g.frameX, 0, fw, 2 * g.frameY + fw },            -- 左
      { g.frameX, 0, fw, 2 * g.frameY + fw },             -- 右
      { 0, g.frameY, 2 * g.frameX + fw, fw },             -- 上
      { 0, -g.frameY, 2 * g.frameX + fw, fw },            -- 下
    }
  end
  B.frameSpecs = frameSpecs

  function B.framePos(i)
    local g = metrics()
    local sp = frameSpecs(g)[i]
    if not sp then return nil end
    return sp[1], sp[2], sp[3], sp[4]
  end

  function B.cellIndex(col, row) return row * D.cols + col + 1 end
  local function cellPosWith(i, opts)
    local g = metrics(opts)
    local col = (i - 1) % g.cols
    local row = (i - 1) // g.cols
    return centerOf(col, row, opts, g)
  end
  function B.cellPos(i)
    local g = metrics()
    local col = (i - 1) % g.cols
    local row = (i - 1) // g.cols
    return centerOf(col, row, nil, g)
  end
  B.cellPosIn = cellPosWith
  B.frameX, B.frameY = metrics().frameX, metrics().frameY

  -- ===== 单机路径（保持原输出不变）=====
  -- opts = { plateColor, frameColor, cellColor, colorOf = function(i, col, row) -> color }
  function B.board(opts)
    opts = opts or {}
    local g = metrics()
    local COLS, ROWS, CELL, PITCH = g.cols, g.rows, g.cell, g.pitch
    local kp = opts.keyPrefix or ''
    local np = opts.namePrefix or ''
    local list = {}
    list[#list + 1] = {
      key = kp .. 'boardPlate', layer = 'plate', tpl = 'cell', name = np .. 'boardPlate',
      pos = { 0, 0 }, size = { g.plateW, g.plateH },
      color = opts.plateColor,
    }
    for i = 1, COLS * ROWS do
      local col = (i - 1) % COLS
      local row = (i - 1) // COLS
      local color = opts.cellColor
      if opts.colorOf then color = opts.colorOf(i, col, row) or opts.cellColor end
      local x, y = centerOf(col, row, nil, g)
      list[#list + 1] = {
        key = kp .. 'cell' .. i, layer = 'board', tpl = 'cell', name = np .. 'cell' .. i,
        pos = { x, y }, size = { CELL, CELL }, color = color,
      }
    end
    local fps = frameSpecs(g)
    for i = 1, #fps do
      local sp = fps[i]
      list[#list + 1] = {
        key = kp .. 'frame' .. i, layer = 'frame', tpl = 'cell', name = np .. 'frame' .. i,
        pos = { sp[1], sp[2] }, size = { sp[3], sp[4] }, color = opts.frameColor,
      }
    end
    return list
  end

  -- ===== 多人盘：逐格方块 + 格缝网格 + 投影 ghost + 外框（全与单机同源）=====
  -- 颜色混色（ARGB；alpha 保留在结果里 = 255），与 view_arena.M.mix 同式。
  local function mix(c1, c2, t)
    t = tonumber(t) or 0.5
    local function parts(c)
      local v = tonumber(c) or 0
      if v < 0 then v = v + 4294967296 end
      return math.floor(v // 16777216) % 256, math.floor(v // 65536) % 256,
             math.floor(v // 256) % 256, math.floor(v) % 256
    end
    local a1, r1, g1, b1 = parts(c1)
    local _, r2, g2, b2 = parts(c2)
    local function ch(x, y)
      local v = math.floor(x + (y - x) * t + 0.5)
      if v < 0 then return 0 elseif v > 255 then return 255 end
      return v
    end
    return a1 * 16777216 + ch(r1, r2) * 65536 + ch(g1, g2) * 256 + ch(b1, b2)
  end
  B.mix = mix

  -- 投影色：方块色向盘面白混（默认保留 55% 方块色）——比实体浅一档，仍能一眼看出落点。
  function B.ghostColor(pieceColor, emptyColor, keep)
    return mix(emptyColor, pieceColor, keep or 0.55)
  end

  --[[ 多人盘节点顺序（恢复单机「底板 → 格缝网格 → 逐格方块 → 外框」的视觉）：
       1) 底板 1 块（plateW×plateH，默认 COL_EMPTY 色，container=true 仅作底）
       2) 网格线：竖 cols-1 条 + 横 rows-1 条，线宽 = pitch-cell（格缝），只铺在格缝里
          —— 每条线的长度 = rows*pitch-gap / cols*pitch-gap（= 最外圈格子的外沿之间），
             与单机 plate 透出的格缝完全同一几何；**不与任何方块格相交**。
       3) ghost 投影格（逐格，同 cell 尺寸、同格心；在方块之下）
       4) 方块逐格（与单机 B.board 的 cell 节点同格心、同 {cell,cell} 尺寸、同 ARGB 色）
       5) 外框 4 条（位置/尺寸与单机 frameSpecs 同式；frameW 默认 2）
     opts = { cx, cy, cols, rows, cell, pitch, frameW, grid = {[r][c] = ARGB},
              ghosts = { {cells={{col=,row=},...}, color=<ARGB>}, ... },
              plateColor, gridColor, frameColor, keyPrefix='arena', boardIndex=1,
              dx=0, dy=0, ghostKeep=0.55 } ]]
  function B.arenaBoard(opts)
    opts = opts or {}
    local g = metrics(opts)
    local dx, dy = tonumber(opts.dx) or 0, tonumber(opts.dy) or 0
    local cx = (tonumber(opts.cx) or 0) + dx
    local cy = (tonumber(opts.cy) or 0) + dy
    local kp = opts.keyPrefix or 'arena'
    local b = math.floor(tonumber(opts.boardIndex) or 1)
    local list = {}
    local grid = opts.grid or {}
    local side = { cx = cx, cy = cy, cols = g.cols, rows = g.rows, cell = g.cell, pitch = g.pitch }

    -- ① 底板
    list[#list + 1] = {
      key = kp .. 'Plate' .. b, name = kp .. 'Plate' .. b, role = opts.plateRole or 'boardBg',
      layer = opts.plateLayer or 'plate', tpl = 'cell',
      pos = { cx, cy }, size = { g.plateW, g.plateH }, color = opts.plateColor,
      layout = 'plate' .. b, container = true, image = { s = 'rect' },
    }

    -- ② 格缝网格（只占 pitch-cell 的缝；不覆盖方块格）
    local gc = opts.gridColor
    local bandH = g.rows * g.pitch - g.gap
    local bandW = g.cols * g.pitch - g.gap
    for c = 1, g.cols - 1 do
      local x = cx + (c - g.cols / 2) * g.pitch
      list[#list + 1] = {
        key = kp .. 'GridV' .. b .. '_' .. c, name = kp .. 'GridV' .. b .. '_' .. c,
        role = opts.gridRole or 'grid', layer = opts.gridLayer or 'board', tpl = 'cell',
        pos = { x, cy }, size = { g.gap, bandH }, color = gc,
        layout = 'grid' .. b, image = { s = 'rect' },
      }
    end
    for r = 1, g.rows - 1 do
      local y = cy + (g.rows / 2 - r) * g.pitch
      list[#list + 1] = {
        key = kp .. 'GridH' .. b .. '_' .. r, name = kp .. 'GridH' .. b .. '_' .. r,
        role = opts.gridRole or 'grid', layer = opts.gridLayer or 'board', tpl = 'cell',
        pos = { cx, y }, size = { bandW, g.gap }, color = gc,
        layout = 'grid' .. b, image = { s = 'rect' },
      }
    end

    -- ③ ghost 投影（逐格淡色；与方块同格心/同尺寸，但不与实体块重叠）
    local ghosts = opts.ghosts or {}
    local emptyCol = opts.plateColor
    for gi = 1, #ghosts do
      local gh = ghosts[gi] or {}
      local colr = gh.color or opts.ghostColor
      if colr ~= nil then
        colr = B.ghostColor(colr, emptyCol, gh.keep or opts.ghostKeep or 0.55)
        local cells = gh.cells or {}
        for i = 1, #cells do
          local cell = cells[i]
          local c0 = (tonumber(cell.col or cell[1]) or 0) - 1
          local r0 = (tonumber(cell.row or cell[2]) or 0) - 1
          if c0 >= 0 and c0 < g.cols and r0 >= 0 and r0 < g.rows then
            local x, y = centerOf(c0, r0, side, g)
            list[#list + 1] = {
              key = kp .. 'Ghost' .. b .. '_' .. (r0 + 1) .. '_' .. (c0 + 1),
              name = kp .. 'Ghost' .. b .. '_' .. (r0 + 1) .. '_' .. (c0 + 1),
              role = opts.ghostRole or 'ghost', layer = opts.ghostLayer or 'board', tpl = 'cell',
              pos = { x, y }, size = { g.cell, g.cell }, color = colr,
              layout = 'ghost' .. b, image = { s = 'rect' }, ghost = true,
            }
          end
        end
      end
    end

    -- ④ 方块逐格（与单机 B.board 的 cell 节点同格心/同尺寸/同色）
    for r = 1, g.rows do
      local row = grid[r]
      if type(row) == 'table' then
        for c = 1, g.cols do
          local v = row[c]
          if v ~= nil and v ~= 0 and v ~= false then
            local x, y = centerOf(c - 1, r - 1, side, g)
            list[#list + 1] = {
              key = kp .. 'B' .. b .. 'b' .. r .. '_' .. c,
              name = kp .. 'B' .. b .. 'b' .. r .. '_' .. c,
              role = opts.blockRole or 'block', layer = opts.blockLayer or 'board', tpl = 'cell',
              pos = { x, y }, size = { g.cell, g.cell }, color = v,
              layout = 'block' .. b, image = { s = 'rect' },
            }
          end
        end
      end
    end

    -- ⑤ 外框 4 条（与单机 frameSpecs 同式）
    local fps = frameSpecs(g)
    local tags = { 'L', 'R', 'T', 'B' }
    for i = 1, #fps do
      local sp = fps[i]
      list[#list + 1] = {
        key = kp .. 'Frame' .. b .. tags[i], name = kp .. 'Frame' .. b .. tags[i],
        role = opts.frameRole or 'boardFrame', layer = opts.frameLayer or 'frame', tpl = 'cell',
        pos = { cx + sp[1], cy + sp[2] }, size = { sp[3], sp[4] }, color = opts.frameColor,
        layout = 'frame' .. b, image = { s = 'rect' },
      }
    end
    return list, g
  end

  -- 双屏中缝装饰（2 节点）：描金竖线 + 描金圆点（VS 点）。**不进 B.board 的整表 apply** ——
  -- 那会把 200 格颜色重置成底色（描述里不带当前棋盘内容）；由 main 用 R.spawn / R.despawn 按需增删。
  -- 层号走 hud(40)：压住棋盘(30)/外框(35)，又不盖覆盖屏(50+)。
  function B.dualDeco(opts)
    opts = opts or {}
    local h = tonumber(opts.halfH) or 720
    return {
      -- v6.15（用户 2026-11-02 图一：中缝金线横穿顶部横幅）：线高 0.66h 且居中 ⇒ 顶端压到
      -- 横幅（raw y 220~280）。改 0.50h 且整体下移 0.05h ⇒ y∈[-216,144]，让开横幅与两角导航键。
      { key = 'dualDeco1', layer = 'hud', tpl = 'cell', name = 'duoLane1',
        pos = { 0, -(h * 0.05) }, size = { 2, h * 0.50 }, color = opts.laneColor },
      { key = 'dualDeco2', layer = 'hud', tpl = 'cell', name = 'duoLane2',
        pos = { 0, 0 }, size = { 14, 14 }, color = opts.starColor, image = { s = 'circle' } },
    }
  end

  return B
end

return M
