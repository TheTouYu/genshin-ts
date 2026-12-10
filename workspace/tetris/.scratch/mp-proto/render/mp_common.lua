--[[==========================================================================
 .scratch/mp-proto/render/mp_common.lua —— 出图共享场景件（只用于出图，不发布）
 ----------------------------------------------------------------------------
 被 assemble.mjs 内联进场景脚本；依赖已内联的 CFG / LAY / KIT / PLT / RND 五个模块
 （内联顺序见各 shot-*.mjs 的 deps）。

 为什么要它：task-1/2/3 各要出 2–3 张图，三张图必须画在**同一张对局屏**上，
 否则「名字牌放这里好看吗」无法判断。此前 mp_final.lua 是把整屏手搓一遍（4071 行），
 三份复制必然漂。这里只保留「对局屏」这一件事，且**几何全部走 view_board 的格心公式**。

 坐标口径（与 view_* 一致，别再混 top-left）：
   画布中心 = (0,0)，**y 向上**；棋盘顶边 y = L.topY，格心 y = topY - (row+0.5)*PITCH。
   之所以不用 mp_final 的 top-left 口径：本轮 fx/pair/settle 三个模块都吃中心原点坐标，
   场景若再转一次就是两套坐标，错位 bug 会从这个缝里长出来。
 ========================================================================]]

local M = {}

M.new = function(spec)
  spec = spec or {}
  local W = spec.W or 1600
  local H = spec.H or 900
  local mode = spec.mode or 'coop'
  local RD = assert(spec.render, 'mp_common: 需要 spec.render（render.new 的实例）')
  local theme = (CFG.MODE_THEME and CFG.MODE_THEME[mode]) or CFG.MODE_THEME.coop
  local CH = CFG.THEME

  local S = CFG.viewScale(W, H, false)
  local CELL = math.floor(CFG.CELL * S + 0.5)
  local GAP = math.max(2, math.floor(CFG.GAP * S + 0.5))
  local PITCH = CELL + GAP
  local top, band = math.floor(44 * S), math.floor(132 * S)
  local maxPitch = math.floor((H - top - band) / 20)
  if PITCH > maxPitch then PITCH = maxPitch; CELL = PITCH - GAP end

  local K = KIT.new { layers = LAY }        -- view_kit 要给**实例**（K.text/K.pill 都在实例上）
  local C = { W = W, H = H, S = S, CELL = CELL, GAP = GAP, PITCH = PITCH,
              top = top, band = band, theme = theme, chrome = CH, mode = mode,
              list = {} }

  local function Cc(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
  C.C = Cc
  C.TXT, C.SUB, C.DIM = CH.textMain, CH.textSub, CH.textDim

  -- ===== 节点工厂（全部走 render 的节点表；坐标就是中心原点）=====
  function C.rect(key, x, y, w, h, color, shape, layer)
    local n = { key = key, name = key, layer = layer or 'hud', tpl = 'cell',
      pos = { x, y }, size = { w, h }, color = color }
    if shape then n.image = { s = shape } end
    C.list[#C.list + 1] = n
    return n
  end

  function C.txt(key, str, x, y, w, font, color, align, layer)
    local n = K.text { key = key, name = key, x = x, y = y, w = w,
      text = str, font = font, color = color, align = align or 'Middle',
      layer = layer or 'hud' }
    C.list[#C.list + 1] = n
    return n
  end

  function C.push(list)
    for i = 1, #list do C.list[#C.list + 1] = list[i] end
  end

  -- ===== 版面：玩家盘（左）+ AI/红队盘（右）=====
  -- 对齐 mp_final 的现网口径：两盘按列数分物理宽度、中间留 70*S 的缝、整体居中。
  function C.layout(o)
    o = o or {}
    local plCols = o.playerCols or CFG.COLS
    local aiCols = o.aiCols or (o.pvp and plCols or CFG.COLS)
    local gapX = math.floor(70 * S)
    local totalW = (plCols + aiCols) * PITCH + gapX
    local left = -totalW / 2
    local plW, aiW = plCols * PITCH, aiCols * PITCH
    local bh = 20 * PITCH
    local L = {
      plCols = plCols, aiCols = aiCols, plW = plW, aiW = aiW, bh = bh,
      ax0 = left + plW / 2, bx0 = left + plW + gapX + aiW / 2,
      topY = bh / 2, bottomY = -bh / 2, gapX = gapX, totalW = totalW, left = left,
    }
    if o.raiseY then
      L.topY = L.topY - o.raiseY
      L.bottomY = L.bottomY - o.raiseY
    end
    L.centerY = (L.topY + L.bottomY) / 2
    return L
  end

  -- view_fx / view_board 口径的 board 描述（盘心）
  function C.boardOf(cx, cols, L)
    return { cx = cx, cy = (L.topY + L.bottomY) / 2, cols = cols, rows = 20,
      pitch = PITCH, cell = CELL }
  end

  -- ===== 背景：浅底 + 两颗角落柔云 + 一条顶部压线 =====
  -- 云只放两处、只到 alpha 90：现网是"极淡的角落雾气"，放大放大到满屏会抢棋盘。
  function C.background()
    C.rect('bgWash', 0, 0, W + 8, H + 8, theme.bg, nil, 'wash')
    local cloud = Cc(70, 255, 255, 255)
    local spots = { { -W * 0.40, H * 0.26, 210 }, { W * 0.42, -H * 0.30, 170 } }
    for i = 1, #spots do
      local s = spots[i]
      C.rect('bgCloud' .. i, s[1], s[2], s[3] * S, s[3] * S * 0.55, cloud, 'circle', 'bg')
      C.rect('bgCloud' .. i .. 'b', s[1] + s[3] * 0.20, s[2] - s[3] * 0.09,
        s[3] * S * 0.66, s[3] * S * 0.42, cloud, 'circle', 'bg')
    end
    C.rect('bgTopRule', 0, H / 2 - top * 0.78, W, 2, theme.plate, nil, 'bg')
  end

  -- ===== 一块棋盘：白面 + 网格 + 外框 =====
  function C.board(cx, cols, frameColor, L)
    local bw = cols * PITCH
    local cy = (L.topY + L.bottomY) / 2
    C.rect('boardFace' .. cx, cx, cy, bw, L.bh, CFG.COL_EMPTY, nil, 'plate')
    for c = 1, cols - 1 do
      C.rect('gv' .. cx .. '_' .. c, cx - bw / 2 + c * PITCH, cy, 2, L.bh, theme.plate, nil, 'plate')
    end
    for r = 1, 19 do
      C.rect('gh' .. cx .. '_' .. r, cx, L.topY - r * PITCH, bw, 2, theme.plate, nil, 'plate')
    end
    C.rect('bfT' .. cx, cx, L.topY, bw + 4, 2, frameColor, nil, 'frame')
    C.rect('bfB' .. cx, cx, L.bottomY, bw + 4, 2, frameColor, nil, 'frame')
    C.rect('bfL' .. cx, cx - bw / 2 - 1, cy, 2, L.bh + 4, frameColor, nil, 'frame')
    C.rect('bfR' .. cx, cx + bw / 2 + 1, cy, 2, L.bh + 4, frameColor, nil, 'frame')
  end

  -- 一个方块（cells 是 1 基相对格，同 config.SHAPES 口径）
  function C.piece(cx, cols, L, row, col, cells, color, keyPrefix)
    local bw = cols * PITCH
    for i = 1, #cells do
      local cc = cells[i]
      C.rect((keyPrefix or 'pc') .. i,
        cx - bw / 2 + (col + cc[2] - 1 + 0.5) * PITCH,
        L.topY - (row + cc[1] - 1 + 0.5) * PITCH, CELL, CELL, color, nil, 'board')
    end
  end

  -- ===== 胶囊（K.pill = 中段矩形 + 两端整圆；引擎没有圆角矩形图元）=====
  function C.pill(key, x, y, w, h, color, layer)
    local nodes = K.pill { key = key, x = x, y = y, w = w, h = h, color = color,
      layer = layer or 'hud' }
    for i = 1, #nodes do C.list[#C.list + 1] = nodes[i] end
    return nodes
  end

  -- ===== 顶部条（四个**按钮**：角色 / 结算倒计时 / 回主页 / 说明）=====
  -- 2026-12-07 用户反馈：中间那两条盘名标签「玩家·12列 / AI·固定难度」可以不要；
  -- 剩下四个是按钮、可点击、**不许重叠**。布局改成一个以右缘为基准的按钮组：
  --   结算胶囊 [W/2-435 .. W/2-205] · 回主页 [..-185..-95] · 说明 [-75..-5]
  -- 真机接线时这四个位置各挂一个 touch 热区（名字沿用 main.lua 的按钮族），这里只画视觉。
  function C.topBar(L, o)
    o = o or {}
    local y = H / 2 - top * 0.42
    local ex = -W / 2 + 100
    C.pill('topRoleBd', ex, y, 120, 34, Cc(255, 255, 255, 255), 'hud')
    C.txt('topRole', '角色', ex, y, 110, 14, C.TXT)
    if o.mp then
      -- v1.3 多人顶栏（用户 2026-12-10）：没有单机「结算」闸；状态胶囊写「准备中/对局中」，
      -- 回主页换成「请求回大厅」（需双方投票同意，不可直点）。
      C.pill('topStatusBd', W / 2 - 380, y, 210, 34, Cc(228, 150, 205, 150), 'hud')
      C.txt('topStatus', o.clock or '准备中', W / 2 - 380, y, 200, 13, Cc(255, 255, 255, 255))
      C.txt('topHome', '请求回大厅', W / 2 - 172, y, 132, 14, C.TXT)
      C.txt('topHelp', '说明', W / 2 - 52, y, 68, 14, C.TXT)
      return
    end
    local sx = W / 2 - 320
    C.pill('topSettleBd', sx, y, 230, 34, Cc(228, 120, 176, 96), 'hud')
    C.txt('topSettle', o.clock or '结算 · 剩 0:51', sx, y, 220, 13, Cc(255, 255, 255, 255))
    C.txt('topHome', '回主页', W / 2 - 140, y, 90, 14, C.TXT)
    C.txt('topHelp', '说明', W / 2 - 40, y, 60, 14, C.TXT)
  end

  -- ===== 左下 HUD：得分/消行/等级/已填 + 最高 =====
  function C.scorePad(L, o)
    o = o or {}
    local x = L.left - 170
    C.txt('hudLine1', string.format('得分 %d　消行 %d　等级 %d　已填 %d',
      o.score or 0, o.lines or 0, o.level or 1, o.filled or 0), x, L.topY - 22, 360, 15, C.TXT)
    C.txt('hudLine2', string.format('最高 %d', o.best or 0), x, L.topY - 54, 260, 15, C.TXT)
  end

  -- ===== 右侧「下一个（每对）」竖排 =====
  function C.previews(o)
    local x = W / 2 - 78
    C.txt('pvTitle', '下一个（每对）', x, 250, 180, 11, C.SUB)
    for i = 1, #(o or {}) do
      local p = o[i]
      local y = 210 - (i - 1) * 74
      C.txt('pvLab' .. i, p.tag or ('P' .. (i * 2 - 1) .. (i * 2)), x - 52, y + 16, 70, 10, p.color or C.SUB)
      for k = 1, #p.cells do
        local cc = p.cells[k]
        C.rect('pv' .. i .. '_' .. k, x - 10 + (cc[2] - 1) * (CELL * 0.64),
          y - (cc[1] - 1) * (CELL * 0.64), math.floor(CELL * 0.62), math.floor(CELL * 0.62),
          p.fill or C.SUB, nil, 'hud')
      end
    end
  end

  -- ===== 底部键位行 =====
  function C.keyHint(str, y)
    C.txt('keyHint', str or '← → 移动 · ↑ 旋转 · ↓ 软降 · X 直落 · G 暂存 · Z 技能 · H 说明',
      0, y or (-H / 2 + 20), W * 0.9, 12, C.SUB)
  end

  -- ===== 提交（render.apply：创建/增量/销毁一起做）=====
  function C.commit()
    local ok, err = pcall(function() RD.apply(C.list) end)
    if not ok then print('MP_COMMON_ERR :: ' .. tostring(err)) end
    return #C.list, ok
  end

  function C.reset() C.list = {} RD.clear() end

  return C
end

return M
