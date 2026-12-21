--[[==========================================================================
 tetris/core_arena_board.lua —— v14 多活动块双盘：单盘几何 / 碰撞 / 消行 / 垃圾行
 ----------------------------------------------------------------------------
 规则真源：docs/multiplayer-rules-v1.md §3（R1–R7）与 docs/room-v14-20261214.md §4。
 纯逻辑：零引擎、零全局、不 require；依赖从 M.new(spec) 注入：
   pieces       core_pieces 实例（形状/旋转/颜色；不复制 SHAPES 数据）
   boardModule  core_board 模块（.new{cols,rows}；每盘列数可能不同：10/12/14/16）
                （也接受 boardFactory(cols,rows) 或同尺寸的 board 实例）
   rows         缺省 20；garbageColor 缺省 0x8090A0（接线传 CFG.COL_GRAY）
   holeRng      垃圾洞位随机源 { rand=function(n) return 1..n end }
                （缺省：本模块内置整数 LCG，仅作独立可用兜底；正式接线传 main 的 aiRand）

 棋盘口径沿用 core_board：
   board.cells[row][col]，row=1 顶行，col=1 左列；0=空，非 0=ARGB 颜色值。
   board.pieces[gid] = 活动块 { name, n, color, cells={{dr,dc},...}, x, y, rot }
     x = 包围盒最左列（1-based），y = 包围盒最顶行（1-based）；
     占格：br = y + dr - 1，bc = x + dc - 1。

 本模块只负责「一块盘上的几何与盘面变换」，不碰分数/技能/时钟/输入归属：
   AB.newBoard{ index, team, kind, cols, rows, groupIds } -> board
   AB.newPiece(name) / AB.makePiece(name, x, y, rot)
   AB.slotX(board, gid, n)                 固定出生槽（R5；单组时与 core_pieces.spawnX 同式）
   AB.spawn(board, gid, name)              -> piece, 'ok' | nil, 'stack' | nil, 'busy' | 'over'
   AB.removePiece(board, gid)              -> piece（掉线抹去，不入堆、不消行）
   AB.collidesStack / AB.collidesPieces / AB.collides(board, gid, cells, x, y)
   AB.canLock(board, gid)                  仅当没有被队友活动块托住（R2）
   AB.canMove / AB.move(board, gid, dx) / AB.rotate(board, gid, dir)
   AB.dropRows / AB.hardDrop(board, gid)   -> dropped（只落不锁）
   AB.landingY(board, gid, cells, x, y0)   -> y（直落落点）
   AB.ghost(board, gid)                    -> { x, y, cells={{col,row},...} } | nil
   AB.settleLock(board, gid)               -> { cleared, rows, shifted={{group,rows}}, piece }
       合并写盘 + 全宽消行（R3：其他活动块按「被消行在其下方」数量逐行下移、遇阻即停）
   AB.raiseGarbage(board, n, rng)          -> { n, holes, embedded={gid...} }
       R6：顶行挤掉、底部追加 n 行带 1 洞垃圾；活动块逐块回退 y 到不碰撞，y=1 仍碰撞→
       embedded（由调用方就地锁定走正常消行/顶死结算，本模块不代锁）
   AB.contentRows(board)                   -> 自底向上的有内容行号列表（技能删行用）
   AB.shiftPiecesDown(board, steps)        -> shifted（技能删行后活动块逐格下移、遇阻即停）
   AB.copyCells(board) / AB.copyCellsFrom(cells, rows, cols)

 ⚠ 本模块不做踢墙（与 core_pieces 默认一致）；不做 T-spin（多人 v13 未列）。
 ⚠ 不处理技能充能/CD（core_arena 调注入的 core_mp_skill），不处理计时/胜负。
 ⚠ 活动块之间迭代用 pairs 只求布尔 OR；涉及顺序的输出（shifted / embedded）显式排序。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-arena-board'

local DEFAULT_ROWS = 20
local DEFAULT_GARBAGE = 0x8090A0     -- 兜底石板灰；正式接线注入 config.COL_GRAY

local function numOr(v, d)
  local n = tonumber(v)
  if n == nil or n ~= n then return d end
  return n
end

local function copyCells(cells, rows, cols)
  local out = {}
  for r = 1, rows do
    local src = cells and cells[r]
    local row = {}
    for c = 1, cols do row[c] = src and src[c] or 0 end
    out[r] = row
  end
  return out
end

-- 盒内 cells 最大行号（包围盒底边相对偏移）
local function maxRow(cells)
  local m = 0
  for i = 1, #cells do if cells[i][1] > m then m = cells[i][1] end end
  return m
end

local function makeFallbackRng(seed)
  local s = math.floor(numOr(seed, 20261214))
  return {
    rand = function(n)
      n = math.floor(numOr(n, 1))
      if n < 1 then n = 1 end
      s = (s * 1103515245 + 12345) % 2147483648
      return ((s // 65536) % n) + 1
    end,
  }
end

function M.new(spec)
  spec = spec or {}
  local P = assert(spec.pieces, 'core_arena_board: 需要 spec.pieces（core_pieces 实例）')
  local boardModule = spec.boardModule
  if not (boardModule and boardModule.new) then boardModule = nil end
  local boardFactory = spec.boardFactory
  local fixedBoard = spec.board
  local ROWS = numOr(spec.rows, DEFAULT_ROWS)
  local GARBAGE = spec.garbageColor
  if GARBAGE == nil then GARBAGE = DEFAULT_GARBAGE end
  local defaultRng = spec.holeRng
  if not defaultRng and spec.holeRand then defaultRng = { rand = spec.holeRand } end
  if not defaultRng then defaultRng = makeFallbackRng(spec.seed) end

  local function makeB(cols, rows)
    if boardFactory then
      local b = boardFactory(cols, rows)
      assert(type(b) == 'table' and b.collides, 'core_arena_board: boardFactory 返回值不是 core_board 实例')
      return b
    end
    if boardModule then
      return boardModule.new({ cols = cols, rows = rows })
    end
    if fixedBoard then
      assert(fixedBoard.cols == cols and fixedBoard.rows == rows,
        'core_arena_board: 只注入单个 board 实例时要求每盘列数/行数一致（' ..
        tostring(fixedBoard.cols) .. 'x' .. tostring(fixedBoard.rows) ..
        ' vs ' .. tostring(cols) .. 'x' .. tostring(rows) .. '）；多列宽请注入 boardModule')
      return fixedBoard
    end
    error('core_arena_board: 需要 spec.boardModule（core_board 模块）或 spec.boardFactory 或 spec.board')
  end

  local AB = { rows = ROWS, garbageColor = GARBAGE, pieces = P }
  AB.makeFallbackRng = makeFallbackRng

  function AB.newBoard(opts)
    opts = opts or {}
    local cols = math.floor(numOr(opts.cols, 10))
    local rows = math.floor(numOr(opts.rows, ROWS))
    assert(cols >= 4, 'core_arena_board: cols 过小 ' .. tostring(cols))
    assert(rows >= 4, 'core_arena_board: rows 过小 ' .. tostring(rows))
    local inst = makeB(cols, rows)
    local board = {
      index = opts.index or 1,
      team = opts.team or opts.index or 1,
      kind = opts.kind or 'team',
      cols = cols,
      rows = rows,
      cells = inst.newBoard(),
      B = inst,
      over = false,
      pieces = {},
      groupIds = {},
      garbage = 0,
      dry = 0,
    }
    if opts.groupIds then
      for i = 1, #opts.groupIds do board.groupIds[i] = opts.groupIds[i] end
    end
    return board
  end

  -- 绝对格（快照/表现用）：{ {col=bc, row=br}, ... }
  function AB.pieceCells(piece)
    if not piece then return nil end
    local out = {}
    local cells = piece.cells
    for i = 1, #cells do
      out[i] = { col = piece.x + cells[i][2] - 1, row = piece.y + cells[i][1] - 1 }
    end
    return out
  end

  function AB.pieceBottom(piece)
    if not piece then return 0 end
    return piece.y + maxRow(piece.cells) - 1
  end

  function AB.makePiece(name, x, y, rot)
    local s = P.shape(name)
    local cells = P.cellsOf(name)
    local r = math.floor(numOr(rot, 0)) % 4
    for _ = 1, r do cells = P.rotateCells(cells, s.n, 1) end
    return { name = name, n = s.n, color = s.color, cells = cells,
             x = x or 1, y = y or 1, rot = r }
  end

  function AB.copyCells(board)
    return copyCells(board.cells, board.rows, board.cols)
  end
  AB.copyCellsFrom = copyCells

  function AB.collidesStack(board, cells, x, y)
    for i=5,#cells do if y+cells[i][1]-1<1 then return true end end
    return board.B.collides(board.cells, cells, x, y)
  end

  -- 与其它活动块碰撞（不含同组；边界由 collidesStack 兜底，这里只查界内格）
  function AB.collidesPieces(board, cells, x, y, ignoreGid)
    local rows, cols = board.rows, board.cols
    for i = 1, #cells do
      local br = y + cells[i][1] - 1
      local bc = x + cells[i][2] - 1
      if br >= 1 and br <= rows and bc >= 1 and bc <= cols then
        for gid, q in pairs(board.pieces) do
          if gid ~= ignoreGid and q then
            local qc = q.cells
            for k = 1, #qc do
              if q.y + qc[k][1] - 1 == br and q.x + qc[k][2] - 1 == bc then return true end
            end
          end
        end
      end
    end
    return false
  end

  function AB.collides(board, gid, cells, x, y)
    return AB.collidesStack(board, cells, x, y)
      or AB.collidesPieces(board, cells, x, y, gid)
  end

  -- R5 出生槽：按该盘「组槽位」均分宽度取中心；单组时与 core_pieces.spawnX 一致。
  function AB.slotX(board, gid, n)
    local idx, total = 1, 1
    for i = 1, #board.groupIds do
      if board.groupIds[i] == gid then idx = i; total = #board.groupIds; break end
    end
    if #board.groupIds == 0 then total = 1 end
    local w = board.cols / total
    local center = (idx - 0.5) * w
    local x = math.floor(center - (n - 1) / 2 + 0.5)
    if x < 1 then x = 1 end
    if x + n - 1 > board.cols then x = board.cols - n + 1 end
    return x, idx, total
  end

  -- 试算存取和真正换入共用同一形状，包含盒外第五、第六格及出生位修正。
  function AB.spawnShape(board, gid, name, saved)
    local n = P.nOf(name)
    local cells = P.cellsOf(name)
    local x = AB.slotX(board, gid, n)
    local y = 1
    if saved and saved.cells[5] then
      -- 暂存按原形状方向取出，连污染一起旋回。格子可超出原盒两格。
      cells = {}
      for i,v in ipairs(saved.cells) do cells[i]={v[1],v[2]} end
      for i=1,saved.rot or 0 do cells = P.rotateCells(cells,n,-1) end
      for i=5,#cells do
        local dr,dc = cells[i][1],cells[i][2]
        y = math.max(y,2-dr)
        x = math.min(math.max(x,2-dc),board.cols+1-dc)
      end
    end
    return { name = name, n = n, color = P.colorOf(name), cells = cells, x = x, y = y, rot = 0 }
  end

  -- 出生：堆叠占位 → 'stack'；其它活动块占位 → 'busy'（等待，不消耗队列）
  function AB.spawn(board, gid, name, saved)
    if board.over then return nil, 'over' end
    if board.pieces[gid] then return nil, 'busy' end
    local piece = AB.spawnShape(board,gid,name,saved)
    if AB.collidesStack(board, piece.cells, piece.x, piece.y) then return nil, 'stack' end
    if AB.collidesPieces(board, piece.cells, piece.x, piece.y, gid) then return nil, 'busy' end
    board.pieces[gid] = piece
    return piece, 'ok'
  end

  function AB.removePiece(board, gid)
    local p = board.pieces[gid]
    board.pieces[gid] = nil
    return p
  end

  -- R2：仅当某底边暴露格正下方是「其它活动块」时不能锁定。
  function AB.canLock(board, gid)
    local p = board.pieces[gid]
    if not p then return false end
    local cells = p.cells
    local own = {}
    for k = 1, #cells do own[cells[k][1] .. ':' .. cells[k][2]] = true end
    for k = 1, #cells do
      local dr, dc = cells[k][1], cells[k][2]
      if not own[(dr + 1) .. ':' .. dc] then
        local br = p.y + dr - 1
        local bc = p.x + dc - 1
        local sr = br + 1
        if sr <= board.rows then
          for ogid, q in pairs(board.pieces) do
            if ogid ~= gid and q then
              local qc = q.cells
              for m = 1, #qc do
                if q.y + qc[m][1] - 1 == sr and q.x + qc[m][2] - 1 == bc then return false end
              end
            end
          end
        end
      end
    end
    return true
  end

  function AB.canMove(board, gid, dx, dy)
    local p = board.pieces[gid]
    if not p then return false end
    return not AB.collides(board, gid, p.cells, p.x + (dx or 0), p.y + (dy or 0))
  end

  function AB.move(board, gid, dx)
    if not AB.canMove(board, gid, dx, 0) then return false end
    local p = board.pieces[gid]
    p.x = p.x + dx
    return true
  end

  -- 顺时针旋转（dir=1）或逆时针（dir=-1）；沿用 core_pieces 的默认不踢墙。
  function AB.rotate(board, gid, dir)
    local p = board.pieces[gid]
    if not p then return false end
    local d = (dir == -1) and -1 or 1
    local nc, nx, ny = P.rotateWithKicks(p.cells, p.n, d, p.x, p.y,
      function(cells, x, y) return AB.collides(board, gid, cells, x, y) end, nil)
    if not nc then return false end
    p.cells, p.x, p.y = nc, nx, ny
    p.rot = (p.rot + (d == -1 and 3 or 1)) % 4
    return true
  end

  function AB.landingY(board, gid, cells, x, y0)
    local y = math.floor(numOr(y0, 1))
    local guard = 0
    while not AB.collides(board, gid, cells, x, y + 1) do
      y = y + 1
      guard = guard + 1
      if guard > board.rows + 4 then break end
    end
    return y
  end

  function AB.dropRows(board, gid)
    local p = board.pieces[gid]
    if not p then return 0 end
    local y = AB.landingY(board, gid, p.cells, p.x, p.y)
    return y - p.y
  end

  -- 只落不锁：调用方随后按 R2（canLock）决定锁定或悬停等待。
  function AB.hardDrop(board, gid)
    local p = board.pieces[gid]
    if not p then return 0 end
    local dropped = AB.dropRows(board, gid)
    p.y = p.y + dropped
    return dropped
  end

  function AB.ghost(board, gid)
    local p = board.pieces[gid]
    if not p then return nil end
    local y = AB.landingY(board, gid, p.cells, p.x, p.y)
    local ghost = { x = p.x, y = y, cells = {} }
    local cells = p.cells
    for i = 1, #cells do
      ghost.cells[i] = { col = p.x + cells[i][2] - 1, row = y + cells[i][1] - 1 }
    end
    return ghost
  end

  -- R3：合并、消行、其它活动块下移。返回 {cleared, rows（消行前满行号）, shifted, piece}。
  function AB.settleLock(board, gid, afterPlace)
    local p = board.pieces[gid]
    if not p then return nil end
    local cells = p.cells
    for i = 1, #cells do
      local br = p.y + cells[i][1] - 1
      local bc = p.x + cells[i][2] - 1
      if br >= 1 and br <= board.rows and bc >= 1 and bc <= board.cols then
        board.cells[br][bc] = (i>=5 or i==p.corrupt) and GARBAGE or p.color
      end
    end
    board.pieces[gid] = nil
    if afterPlace then afterPlace(p) end
    return AB.collapse(board,p)
  end

  -- 逐颗草球与落块共用压行和同盘其余活动块的位移检查。
  function AB.collapse(board,p,anchored)
    local full = {}
    for r = 1, board.rows do
      local isFull = true
      for c = 1, board.cols do
        if board.cells[r][c] == 0 then isFull = false break end
      end
      if isFull then full[#full + 1] = r end
    end
    local shifts, others = {}, {}
    for ogid, q in pairs(board.pieces) do
      if q then
        local bottom = q.y + maxRow(q.cells) - 1
        local cnt = 0
        for i = 1, #full do if full[i] > bottom then cnt = cnt + 1 end end
        shifts[ogid] = cnt
        others[#others + 1] = ogid
      end
    end
    local cleared = 0
    if #full > 0 then
      cleared = board.B.clearRows(board.cells) or 0
    end
    table.sort(others, function(a, b)
      local pa, pb = board.pieces[a], board.pieces[b]
      local ba = pa.y + maxRow(pa.cells) - 1
      local bb = pb.y + maxRow(pb.cells) - 1
      if ba ~= bb then return ba > bb end
      return a < b
    end)
    local shifted = {}
    for i = 1, #others do
      local ogid = others[i]
      local steps = (not anchored and shifts[ogid]) or 0
      local done = 0
      if steps > 0 then
        for _ = 1, steps do
          if AB.canMove(board, ogid, 0, 1) then
            board.pieces[ogid].y = board.pieces[ogid].y + 1
            done = done + 1
          else
            break
          end
        end
      end
      if done > 0 then shifted[#shifted + 1] = { group = ogid, rows = done } end
    end
    -- 相邻多消时，实格可能直接从凹角上方落到活动块里。逐格尝试在中间一步
    -- 遇阻，不代表原位仍然可站。仅在已经嵌入时，让所有活动块随原行整体平移。
    -- 满行没有活动格，连通的四格/五格块不会横跨它，整段平移保留原相对位置。
    if cleared>0 and not anchored then
      for _,ogid in ipairs(others) do
        local q=board.pieces[ogid]
        if AB.collidesStack(board,q.cells,q.x,q.y) then
          for _,s in ipairs(shifted) do board.pieces[s.group].y=board.pieces[s.group].y-s.rows end
          shifted={}
          for _,id in ipairs(others) do
            local n=shifts[id]
            if n>0 then
              board.pieces[id].y=board.pieces[id].y+n
              shifted[#shifted+1]={group=id,rows=n}
            end
          end
          break
        end
      end
    end
    return { cleared = cleared, rows = full, shifted = shifted, piece = p }
  end

  -- R6：顶行挤掉、底部追加 n 行带 1 洞垃圾；活动块随之上移（逐块回退至不碰撞，最低 y=1）。
  -- 返回 embedded 列表（y=1 仍碰撞的组）：调用方必须把它们就地锁定。
  function AB.raiseGarbage(board, n, rng)
    n = math.floor(numOr(n, 0))
    if n < 1 or board.over then return { n = 0, holes = {}, embedded = {} } end
    local R = rng or defaultRng
    local cols, rows = board.cols, board.rows
    local holes = {}
    for _ = 1, n do
      local hole = math.floor(numOr(R.rand(cols), 1))
      if hole < 1 then hole = 1 elseif hole > cols then hole = cols end
      holes[#holes + 1] = hole
      table.remove(board.cells, 1)
      local row = {}
      for c = 1, cols do row[c] = (c == hole) and 0 or GARBAGE end
      board.cells[rows] = row
    end
    board.garbage = (board.garbage or 0) + n
    local gids = {}
    for gid in pairs(board.pieces) do gids[#gids + 1] = gid end
    table.sort(gids, function(a, b)
      local pa, pb = board.pieces[a], board.pieces[b]
      if pa.y ~= pb.y then return pa.y < pb.y end
      return a < b
    end)
    local embedded = {}
    for i = 1, #gids do
      local gid = gids[i]
      local p = board.pieces[gid]
      if p then
        local guard = 0
        while p.y > 1 and AB.collides(board, gid, p.cells, p.x, p.y) do
          p.y = p.y - 1
          guard = guard + 1
          if guard > rows + 4 then break end
        end
        if AB.collides(board, gid, p.cells, p.x, p.y) then
          embedded[#embedded + 1] = gid
        end
      end
    end
    return { n = n, holes = holes, embedded = embedded }
  end

  -- 自底向上的「有内容」行号列表（≥1 格非空，非满行也算）
  function AB.contentRows(board)
    local out = {}
    for r = board.rows, 1, -1 do
      local row = board.cells[r]
      local has = false
      for c = 1, board.cols do
        if row[c] ~= 0 then has = true break end
      end
      if has then out[#out + 1] = r end
    end
    return out
  end

  -- 技能/消行后：活动块逐格下移，遇阻即停（底部的块先走，避免互相挡路）
  function AB.shiftPiecesDown(board, steps)
    steps = math.floor(numOr(steps, 0))
    local shifted = {}
    if steps <= 0 then return shifted end
    local gids = {}
    for gid in pairs(board.pieces) do gids[#gids + 1] = gid end
    table.sort(gids, function(a, b)
      local pa, pb = board.pieces[a], board.pieces[b]
      local ba = pa.y + maxRow(pa.cells) - 1
      local bb = pb.y + maxRow(pb.cells) - 1
      if ba ~= bb then return ba > bb end
      return a < b
    end)
    for i = 1, #gids do
      local gid = gids[i]
      local done = 0
      for _ = 1, steps do
        if AB.canMove(board, gid, 0, 1) then
          board.pieces[gid].y = board.pieces[gid].y + 1
          done = done + 1
        else
          break
        end
      end
      if done > 0 then shifted[#shifted + 1] = { group = gid, rows = done } end
    end
    return shifted
  end

  return AB
end

M.makeFallbackRng = makeFallbackRng

return M
