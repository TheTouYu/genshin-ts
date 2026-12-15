-- L2 出图场景：v691 第3项 · 多人屏复用单人美术（view_board/view_preview/view_skill/view_fx/view_hud）
-- 受管入口 = qxqy/arena-visual.mjs（内联拼装 lua/tetris/*.lua 真模块 + 本场景；simulator host-png 出图）。
-- SCEN 由 qxqy/arena-visual.mjs 注入；产物写 .scratch/v691-art/shots/。
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__
local W, H, R = 1600, 900, nil
local PT, RD, VA, SS

local NAMES = { [1] = '阿明', [2] = '小红', [3] = '张三', [4] = '李四', [5] = '王五', [6] = '赵六', [7] = '钱七', [8] = '孙八' }
local PAL = { CFG.COL_CYAN, CFG.COL_YELLOW, CFG.COL_PURPLE, CFG.COL_GREEN, CFG.COL_RED, CFG.COL_BLUE, CFG.COL_ORANGE }

local function emptyCells(cols, rows)
  local c = {}
  for r = 1, rows do c[r] = {}; for x = 1, cols do c[r][x] = 0 end end
  return c
end

-- 盘面堆叠（按行号：r=1 顶行、r=20 底行）
local function fill(cols, kind)
  local c = emptyCells(cols, 20)
  if kind == 'empty' then return c end
  for r = 15, 20 do
    for x = 1, cols do
      if (r + x) % 7 ~= 0 then c[r][x] = PAL[((r * 3 + x * 5) % 5) + 1] end
    end
  end
  if kind == 'mid' or kind == 'high' then
    for r = 12, 14 do
      for x = 1, cols do
        if x <= cols - 2 and ((r * 2 + x) % 5) ~= 0 then c[r][x] = PAL[((r + x * 2) % 5) + 1] end
      end
    end
  end
  if kind == 'high' then
    for r = 9, 11 do
      for x = 1, cols - 3 do
        if ((r + x) % 4) ~= 0 then c[r][x] = PAL[((r * 2 + x) % 5) + 1] end
      end
    end
  end
  if kind == 'garbage' then
    for r = 16, 20 do
      local hole = ((r * 7) % cols) + 1
      for x = 1, cols do c[r][x] = (x == hole) and 0 or CFG.COL_GRAY end
    end
  end
  return c
end

-- 活动块：cells 用绝对格 {col,row}（1-based，同 core_arena 快照）；ghost 用落点投影（落到底或堆叠上）
local function pieceOf(shape, gx, gy, color)
  local shapes = {
    T = { { 0, -1 }, { -1, 0 }, { 0, 0 }, { 1, 0 } },   -- 相对中心（列,行）
    L = { { 0, 1 }, { 0, 0 }, { 0, -1 }, { 1, -1 } },
    S = { { -1, 0 }, { 0, 0 }, { 0, -1 }, { 1, -1 } },
    I = { { -1, 0 }, { 0, 0 }, { 1, 0 }, { 2, 0 } },
    O = { { 0, 0 }, { 1, 0 }, { 0, -1 }, { 1, -1 } },
  }
  local rel = shapes[shape] or shapes.T
  local cells = {}
  for i = 1, 4 do
    cells[i] = { col = gx + rel[i][1], row = gy + rel[i][2] }
  end
  return { name = shape, n = 3, rot = 0, x = gx, y = gy, color = color, cells = cells }
end

local function buildGhost(board, piece)
  if not piece then return nil end
  local function blocked(cells)
    for i = 1, #cells do
      local c, r = cells[i].col, cells[i].row
      if c < 1 or c > board.cols or r > board.rows then return true end
      if r >= 1 and board.cells[r] and board.cells[r][c] ~= 0 then return true end
    end
    return false
  end
  local cur = {}
  for i = 1, 4 do cur[i] = { col = piece.cells[i].col, row = piece.cells[i].row } end
  if blocked(cur) then return nil end
  local guard = 0
  while guard < 24 do
    local nxt = {}
    for i = 1, 4 do nxt[i] = { col = cur[i].col, row = cur[i].row + 1 } end
    if blocked(nxt) then break end
    cur = nxt
    guard = guard + 1
  end
  return { x = piece.x, y = piece.y + guard, cells = cur }
end

local function makeCase(cs)
  local mode = cs.mode or 1
  local players = cs.players or { 1, 2 }
  local namesTbl = NAMES
  if cs.placeholder then
    namesTbl = {}
    for _, p in ipairs(players) do namesTbl[p] = 'P' .. p end
  end
  local groups = {}
  local function add(team, board, list)
    local i, ci = 1, 1
    while i <= #list do
      local ps = {}
      if i + 1 <= #list then ps = { list[i], list[i + 1] } else ps = { list[i] } end
      local role = (#ps == 2) and 'double' or 'single'
      local tag = (#ps == 2) and ('P' .. ps[1] .. ps[2]) or ('P' .. ps[1])
      local gid = #groups + 1
      local gx = 3 + (ci - 1) * 3
      local gy = 4 + (ci % 2)
      local shape = ({ 'T', 'L', 'S', 'I', 'O' })[((ci - 1) % 5) + 1]
      local pcol = PAL[((ci - 1) % 4) + 1]
      local piece = nil
      if not cs.noPiece then piece = pieceOf(shape, gx, gy, pcol) end
      local skState = cs.skillState
      if not skState then
        skState = (ci == 1) and 'charging' or ((ci == 2) and 'ready' or 'cd')
      end
      local holdN = 'Z'
      if ci == 1 then holdN = nil end
      groups[#groups + 1] = {
        id = gid, tag = tag, team = team, board = board, colorIdx = ci, role = role,
        players = ps, actionPlayer = ps[1], rotationPlayer = ps[#ps], isAI = false,
        state = (cs.offlineGroup == gid) and 'offline' or 'active',
        offline = (cs.offlineGroup == gid), active = true,
        fullControl = (role == 'single'), takeover = false,
        waitingSpawn = false, topout = false,
        piece = piece,
        nextName = ({ 'I', 'O', 'T', 'S', 'Z', 'J', 'L' })[((ci * 2) % 7) + 1],
        next2Name = (not cs.noNext2) and ({ 'L', 'J', 'Z', 'T', 'I', 'O', 'S' })[((ci * 3) % 7) + 1] or nil,
        holdName = holdN,
        canHold = true,
        -- 截图 fixture 自洽：队标/队分 = 各组成员求和（与 core_arena.snapshot 同口径，见下方 teams 计算）
        score = 100 - (ci - 1) * 20, lines = ci, level = 1, combo = 0, b2b = false,
        charge = (skState == 'ready') and 40 or ((ci == 1) and 20 or 12),
        chargeMax = 40, cdMax = 18,
        cd = (skState == 'cd') and 9 or 0,
        skillLeft = (skState == 'take') and 7.2 or 0, skillDuration = 10,
        skillState = skState, skillLevel = 1,
      }
      ci = ci + 1
      i = i + 2
    end
  end
  if mode == 0 then
    add(1, 1, players)
    local aiPiece = nil
    if not cs.noPiece then aiPiece = pieceOf('L', 4, 3, CFG.COL_ORANGE) end
    groups[#groups + 1] = {
      id = #groups + 1, tag = 'AI', team = 2, board = 2, colorIdx = 1, role = 'single',
      players = {}, isAI = true, state = 'active', active = true, offline = false, fullControl = true,
      score = 40, lines = 1, level = 1, charge = 0, chargeMax = 40, cdMax = 18, cd = 0,
      skillLeft = 0, skillDuration = 10, skillState = 'charging', skillLevel = 1,
      piece = aiPiece, nextName = 'T', next2Name = 'I', canHold = false, holdName = nil,
    }
  else
    local half = #players // 2
    local t1, t2 = {}, {}
    for i = 1, #players do if i <= half then t1[#t1 + 1] = players[i] else t2[#t2 + 1] = players[i] end end
    add(1, 1, t1)
    add(2, 2, t2)
  end
  local function colsOf(board)
    local n = 0
    for _, g in ipairs(groups) do if g.board == board and not g.isAI then n = n + 1 end end
    if mode == 0 and board == 2 then return 10 end
    return 10 + 2 * math.max(0, n - 1)
  end
  local cols1, cols2 = colsOf(1), colsOf(2)
  local b1, b2 = fill(cols1, cs.kind1 or 'mid'), fill(cols2, cs.kind2 or 'low')
  local boards = {
    [1] = { index = 1, team = 1, kind = (mode == 0 and 'players' or 'team'), cols = cols1, rows = 20, cells = b1 },
    [2] = { index = 2, team = 2, kind = (mode == 0 and 'ai' or 'team'), cols = cols2, rows = 20, cells = b2 },
  }
  -- 活动块画进盘（给 ghost 判落点）：核心快照的 cells 只存堆叠；投影以堆叠为基准
  for _, g in ipairs(groups) do
    if g.piece then g.ghost = buildGhost(boards[g.board], g.piece) end
  end
  local snap = {
    version = 7, seq = 12, matchId = 1, round = 2, mode = mode, stage = 'RUN', host = players[1],
    players = players, names = namesTbl, clock = { left = cs.left or 125, limit = 180 },
    boards = boards, groups = groups,
    teams = nil,
  }
  -- 队分/队行 = 本队各组成员求和（与 core_arena.snapshot 同口径；截图 fixture 自洽）
  local teams = { [1] = { score = 0, lines = 0 }, [2] = { score = 0, lines = 0 } }
  for _, g in ipairs(groups) do
    local ty = (g.team == 2) and 2 or 1
    teams[ty].score = teams[ty].score + (g.score or 0)
    teams[ty].lines = teams[ty].lines + (g.lines or 0)
  end
  snap.teams = teams
  local match = { id = 1, round = 2, mode = mode, host = players[1], players = players,
    names = namesTbl, stage = 'RUN' }
  if cs.back then match.back = cs.back end
  return match, snap
end

local CASES = {
  ['coop2_actor_pc'] = { mode = 0, players = { 1, 2 }, selfId = 1, kind1 = 'mid', kind2 = 'low',
    marks = { { from = 2, board = 1, col = 4, row = 0, group = 1, at = 0 } },
    toasts = { { from = 2, msgId = 'steady', at = 0 }, { from = 1, msgId = 'nice', at = 0 } } },
  ['coop2_rotator_pc'] = { mode = 0, players = { 1, 2 }, selfId = 2, kind1 = 'mid', kind2 = 'low', skillState = 'ready' },
  ['pvp1v1_pc'] = { mode = 1, players = { 1, 2 }, selfId = 1, kind1 = 'mid', kind2 = 'low',
    marks = { { from = 2, board = 1, col = 5, row = 0, group = 1, at = 0 } },
    toasts = { { from = 2, msgId = 'thanks', at = 0 }, { from = 1, msgId = 'great', at = 0 } } },
  ['pvp3v3_single_mb'] = { mode = 1, players = { 1, 2, 3, 4, 5, 6 }, selfId = 5, kind1 = 'mid', kind2 = 'low',
    marks = { { from = 5, board = 2, col = 6, row = 0, group = 3, at = 0 } } },
  ['pvp3v3_spec_mb'] = { mode = 1, players = { 1, 2, 3, 4, 5, 6 }, selfId = 9, spectator = true, follow = 2,
    kind1 = 'mid', kind2 = 'garbage', nextApplied = true,
    toasts = { { from = 3, msgId = 'great', at = 0 }, { from = 5, msgId = 'steady', at = 0 } } },
  ['coop8_rotator_pc'] = { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 2, kind1 = 'mid', kind2 = 'low',
    markMode = true, aimDelta = -3,
    toasts = { { from = 4, msgId = 'thanks', at = 0 }, { from = 8, msgId = 'great', at = 0 } } },
  ['coop8_actor_pc'] = { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 1, kind1 = 'garbage', kind2 = 'low',
    marks = { { from = 2, board = 1, col = 9, row = 0, group = 1, at = 0 } },
    toasts = { { from = 2, msgId = 'cheer', at = 0 } } },
  ['coop8_spec_pc'] = { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 9, spectator = true, follow = 2,
    kind1 = 'high', kind2 = 'low', nextApplied = false,
    toasts = { { from = 1, msgId = 'nice', at = 0 }, { from = 7, msgId = 'comfort', at = 0 } } },
  ['pvp4v4_pc'] = { mode = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 1, kind1 = 'mid', kind2 = 'mid' },
  -- 真机日志里的 3080×900 超宽屏：脚本按 3080×900 计算布局，出图脚本把画布根心平移后按 3080×900 落图
  ['pvp4v4_3080'] = { mode = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 1, kind1 = 'mid', kind2 = 'mid',
    forceW = 3080, forceH = 900, markMode = true, aimDelta = -4,
    toasts = { { from = 3, msgId = 'great', at = 0 }, { from = 6, msgId = 'nice', at = 0 } } },
  ['fx_pc'] = { mode = 1, players = { 1, 2 }, selfId = 1, kind1 = 'mid', kind2 = 'low',
    effects = {
      { kind = 'clear', board = 1, rows = { 18, 19 }, t = 0.08, dur = 0.28, key = 'aef1' },
      { kind = 'collide', board = 2, cells = { { col = 4, row = 17 }, { col = 5, row = 17 } }, t = 0.05, dur = 0.18, key = 'aef2' },
      { kind = 'aura', board = 1, group = 1, t = 0.15, dur = 0.55, key = 'aef3' },
      { kind = 'shake', board = 1, t = 0.03, amp = 6, dur = 0.16, key = 'aef4' },
    },
    toasts = { { from = 2, msgId = 'nice', at = 0 } } },
  ['coop2_empty_pc'] = { mode = 0, players = { 1, 2 }, selfId = 1, kind1 = 'empty', kind2 = 'empty', noPiece = true },
  ['real3v3_mb'] = { mode = 1, players = { 3, 4, 5, 6, 7, 8 }, selfId = 3, placeholder = true,
    kind1 = 'low', kind2 = 'low',
    marks = { { from = 3, board = 1, col = 3, row = 0, group = 1, at = 0 } },
    toasts = { { from = 4, msgId = 'steady', at = 0 } } },
}

local function build()
  local cs = CASES[SPEC]
  if not cs then error('arena-visual-scene: 未知 SPEC ' .. tostring(SPEC)) end
  if cs.forceW then W, H = cs.forceW, cs.forceH end
  local match, snap = makeCase(cs)
  PT = PLT.new { game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } }
  RD = RND.new { platform = PT, layers = LAY, log = function() end }
  local KITI = KIT.new { layers = LAY }
  VA = VARENA.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY, social = VSOCIAL,
    board = BVIEW, preview = PREVIEW, skill = SKV, fx = FX, hud = HUD }
  local device = (W < 1500) and 'mobile' or 'pc'
  local sent = 0
  SS = SSOCIAL.new { view = VA, now = function() return 0 end,
    selfId = cs.selfId, spectator = cs.spectator == true,
    send = function(evt) sent = sent + 1; return true end,
    onInput = function() return true end,
    onLeave = function() end,
    onHint = function() end,
    log = function() end }
  SS.setCanvas(W, H); SS.setDevice(device)
  SS.setMatch(match, snap, { selfId = cs.selfId, spectator = cs.spectator == true })
  if cs.follow then SS.toggleFollow(cs.follow) end
  if cs.markMode then
    SS.onKey('mark')
    for _ = 1, math.abs(cs.aimDelta or 0) do SS.onKey((cs.aimDelta or 0) < 0 and 'left' or 'right') end
  end
  for _, mk in ipairs(cs.marks or {}) do
    SS.ingestWire(69, mk.from, mk.board, mk.col, mk.row or 0, mk.group or 0, 0, 0)
  end
  for _, ts in ipairs(cs.toasts or {}) do
    SS.ingestWire(70, ts.from, VSOCIAL.KIND_CODE[ts.kind or (VSOCIAL.BY_ID[ts.msgId] or {}).kind or 'encourage'] or 1,
      (VSOCIAL.BY_ID[ts.msgId] or {}).code or 1, 0, 0, 0, 0)
  end
  if cs.nextApplied then SS.ingest({ type = 'nextRoundAck', on = true }) end
  local o = { canvas = { W, H }, device = device, effects = cs.effects, boardShake = cs.boardShake }
  local nodes, hits = SS.nodes(o)
  local issues = VA.lint(nodes, { canvas = { W, H } })
  local bad = {}
  for i = 1, math.min(6, #issues) do bad[#bad + 1] = issues[i].code .. ':' .. tostring(issues[i].key) end
  local counts = { block = 0, ghost = 0, grid = 0, fx = 0, nextCell = 0, holdCell = 0, skillShape = 0, skillText = 0 }
  for i = 1, #nodes do
    local r = nodes[i].role
    if counts[r] ~= nil then counts[r] = counts[r] + 1 end
  end
  print(string.format('VIS_AUDIT :: spec=%s w=%d h=%d nodes=%d hits=%d issues=%d blocks=%d ghosts=%d grids=%d fx=%d next=%d hold=%d skill=%d/%d %s',
    SPEC, W, H, #nodes, #hits, #issues, counts.block, counts.ghost, counts.grid, counts.fx,
    counts.nextCell, counts.holdCell, counts.skillShape, counts.skillText, table.concat(bad, ';')))
  local visual = {}
  for i = 1, #nodes do if nodes[i].tpl ~= 'hit' then visual[#visual + 1] = nodes[i] end end
  RD.apply(visual)
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('arena-visual-scene: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('VIS_AUDIT :: BUILD_ERR ' .. tostring(errB)) end
end
function OnUpdate(dt) end
function OnDestroy() end
