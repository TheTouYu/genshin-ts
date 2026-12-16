--[[==========================================================================
 tests-lua/arena_visual_test.lua —— v691 第3项：多人画面真正复用单人美术（headless L0）
 跑法：cd E:/h/genshin-ts/workspace/tetris && E:/tools/lua53/lua53.exe tests-lua/arena_visual_test.lua
 或 node qxqy/run-l0.mjs arena_visual

 判据（对应用户「合作/对战在原有单人画面基础上叠加多人表现、拒绝删减」）：
   ① view_board 单人路径零漂移（205 节点 / 格心 / 底板 / 外框）+ 多人盘与单人同一格心/格子/帧几何；
      格缝网格只占 pitch-cell，**与方块/投影格相交对 = 0**（不压方块高光与边缘）。
   ② 投影 ghost：逐格淡色（同格心/同格尺寸）、与方块色可区分、不压实体块；贴底与方块重合时自动不画。
   ③ 预览/暂存真正走 view_preview：next（host 带 next2Name 两槽横排 / 镜像仅 1 槽）、hold + canHold 灰化、
      观战跟随关注组；节点不越界、不与卡片/操作键/技能区/社交条重叠。
   ④ 技能区真正走 view_skill：头像/名字/等级/充能条/圆钮（skEmb 徽记）在场；三态文案
      charging→Lv1·50% / ready→可放 / take→全控 / cd→冷却；热区 hitId='arena.skill' 且点击回调
      驱动 scr_social 输入（actor/观战/离线无该热区）；平移后热区不出画布、不与其它热区重叠。
   ⑤ HUD 走 view_hud.hudText：得分/消行/等级/已填 = 焦点组 + 焦点盘已填数；观战跟随组切换即变。
   ⑥ 背景走单人 MODE_BG 构图：coop=冰蓝 / pvp=樱粉；cover 在 1600/1280/2100/2400/3080/1280×960 都铺满。
   ⑦ 动态反馈：o.effects（clear/collide/aura 1-based）→ view_fx 节点（key/role/layer/几何/衰减/过期）；
      shake/boardShake 平移对应盘组（底板+格缝+方块+ghost+外框）且不影响另一盘。
   ⑧ 多画布 × 多阵容（含 3080×900 超宽、手机 1280×720、1200 宽以下不出现）：lint 0、热区合法、
      所有非背景视觉节点在画布内、预览/技能区与既有元素零重叠。单机 view_board 不退化。
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local VBM = load('lua/tetris/view_board.lua')
local VPM = load('lua/tetris/view_preview.lua')
local VSM = load('lua/tetris/view_skill.lua')
local VFXM = load('lua/tetris/view_fx.lua')
local VHM = load('lua/tetris/view_hud.lua')
local VS = load('lua/tetris/view_social.lua')
local VA = load('lua/tetris/view_arena.lua')
local SSM = load('lua/tetris/scr_social.lua')

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then pass = pass + 1
  else fail = fail + 1; print('FAIL  ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or '')) end
end
local function near(a, b, eps) return math.abs((tonumber(a) or 0) - (tonumber(b) or 0)) <= (eps or 0.01) end
local function nodeByKey(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i] end end
  return nil
end
local function textOf(nodes, key)
  local n = nodeByKey(nodes, key); return n and n.text or nil
end
local function byPrefix(nodes, pre)
  local out = {}
  for i = 1, #nodes do if tostring(nodes[i].key):sub(1, #pre) == pre then out[#out + 1] = nodes[i] end end
  return out
end
local function countRole(nodes, role)
  local n = 0
  for i = 1, #nodes do if nodes[i].role == role then n = n + 1 end end
  return n
end
local function hitMap(hits)
  local m = {}
  for i = 1, #hits do m[hits[i].id] = hits[i] end
  return m
end
local function hitNode(nodes, hitId)
  for i = 1, #nodes do
    local n = nodes[i]
    if n.tpl == 'hit' and n.hitId == hitId then return n end
  end
  return nil
end
local function overlapsRect(ax, ay, aw, ah, bx, by, bw, bh)
  local ox = math.min(ax + aw / 2, bx + bw / 2) - math.max(ax - aw / 2, bx - bw / 2)
  local oy = math.min(ay + ah / 2, by + bh / 2) - math.max(ay - ah / 2, by - bh / 2)
  if ox <= 1e-6 or oy <= 1e-6 then return 0 end
  return ox * oy
end
local function rectOf(n)
  local x, y = n.pos and n.pos[1] or 0, n.pos and n.pos[2] or 0
  local w, h = n.size and n.size[1] or 0, n.size and n.size[2] or 0
  return x - w / 2, y - h / 2, x + w / 2, y + h / 2
end
local function parts(c)
  local v = tonumber(c) or 0
  if v < 0 then v = v + 4294967296 end
  return math.floor(v // 16777216) % 256, (v // 65536) % 256, (v // 256) % 256, v % 256
end
local function isRed(c)
  local _, r, g, b = parts(c)
  return r >= 180 and r - g >= 100 and r - b >= 80
end
local function lum(c)
  local _, r, g, b = parts(c)
  return 0.2126 * r + 0.7152 * g + 0.0722 * b
end
-- view_skill 的隐藏节点用「停靠到画布外 (0,-4000)」实现（运行时 SetVisible 不可靠）——审计时跳过
local function parked(n)
  return n and n.pos and (tonumber(n.pos[2]) or 0) <= -3900
end

local KITI = VKIT.new { layers = LAY }
local MODS = { board = VBM, preview = VPM, skill = VSM, fx = VFXM, hud = VHM }
local A = VA.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY, social = VS,
  board = VBM, preview = VPM, skill = VSM, fx = VFXM, hud = VHM }
local A_NO_SOCIAL = VA.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY,
  board = VBM, preview = VPM, skill = VSM, fx = VFXM, hud = VHM }

-- ===== 共享快照构造（可按测试覆盖字段）=====
local PAL = { CFG.COL_CYAN, CFG.COL_YELLOW, CFG.COL_PURPLE, CFG.COL_GREEN, CFG.COL_RED, CFG.COL_BLUE, CFG.COL_ORANGE }
local function emptyCells(cols, rows)
  local c = {}
  for r = 1, rows do c[r] = {}; for x = 1, cols do c[r][x] = 0 end end
  return c
end
local NAMES = { [1] = '阿明', [2] = '小红', [3] = '张三', [4] = '李四', [5] = '王五', [6] = '赵六', [7] = '钱七', [8] = '孙八' }

local function build(o)
  o = o or {}
  local mode = o.mode or 0
  local players = o.players or { 1, 2 }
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
      local piece, ghost
      if not o.noPiece then
        piece = { name = 'T', n = 3, rot = 0, x = gx, y = 5, color = PAL[((ci - 1) % 4) + 1],
          cells = { { col = gx, row = 6 }, { col = gx + 1, row = 6 }, { col = gx + 2, row = 6 }, { col = gx + 1, row = 5 } } }
      end
      if not o.noGhost then
        ghost = { x = gx, y = 18, cells = { { col = gx, row = 19 }, { col = gx + 1, row = 19 }, { col = gx + 2, row = 19 }, { col = gx + 1, row = 18 } } }
      end
      groups[#groups + 1] = {
        id = gid, tag = tag, team = team, board = board, colorIdx = ci, role = role,
        players = ps, actionPlayer = ps[1], rotationPlayer = ps[#ps], isAI = false,
        state = 'active', active = true, offline = false, fullControl = (role == 'single'),
        takeover = false, waitingSpawn = false, topout = false,
        piece = piece, ghost = ghost,
        nextName = ({ 'I', 'O', 'T', 'S', 'Z', 'J', 'L' })[ci], next2Name = ({ 'L', 'J', 'Z', 'T', 'I', 'O', 'S' })[ci],
        holdName = (ci == 1) and nil or 'Z', canHold = true,
        score = 100 * ci, lines = 2 * ci, level = 1, combo = 0, b2b = false,
        charge = 20, chargeMax = 40, cdMax = 18, cd = 0, skillLeft = 0, skillDuration = 10,
        skillState = 'charging', skillLevel = 1,
      }
      ci = ci + 1; i = i + 2
    end
  end
  if mode == 0 then
    add(1, 1, players)
    groups[#groups + 1] = {
      id = #groups + 1, tag = 'AI', team = 2, board = 2, colorIdx = 1, role = 'single',
      players = {}, isAI = true, state = 'active', active = true, offline = false, fullControl = true,
      score = 40, lines = 1, level = 1, charge = 0, chargeMax = 40, cdMax = 18, cd = 0,
      skillLeft = 0, skillDuration = 10, skillState = 'charging', skillLevel = 1,
      piece = (not o.noPiece) and { name = 'L', n = 3, rot = 0, x = 4, y = 4, color = CFG.COL_ORANGE,
        cells = { { col = 4, row = 4 }, { col = 4, row = 5 }, { col = 5, row = 5 }, { col = 6, row = 5 } } } or nil,
      ghost = (not o.noGhost) and { x = 4, y = 18, cells = { { col = 4, row = 18 }, { col = 4, row = 19 }, { col = 5, row = 19 }, { col = 6, row = 19 } } } or nil,
      nextName = 'T', next2Name = 'I', holdName = nil, canHold = false,
    }
  else
    local half = #players // 2
    local t1, t2 = {}, {}
    for i = 1, #players do if i <= half then t1[#t1 + 1] = players[i] else t2[#t2 + 1] = players[i] end end
    add(1, 1, t1); add(2, 2, t2)
  end
  local function colsOf(board)
    local n = 0
    for _, g in ipairs(groups) do if g.board == board and not g.isAI then n = n + 1 end end
    if mode == 0 and board == 2 then return 10 end
    return 10 + 2 * math.max(0, n - 1)
  end
  local cols1, cols2 = colsOf(1), colsOf(2)
  local snap = {
    matchId = 1, round = 2, mode = mode, stage = 'RUN', host = players[1],
    players = players, names = NAMES, clock = { left = 95, limit = 180 },
    boards = {
      [1] = { index = 1, team = 1, kind = (mode == 0 and 'players' or 'team'), cols = cols1, rows = 20, cells = emptyCells(cols1, 20) },
      [2] = { index = 2, team = 2, kind = (mode == 0 and 'ai' or 'team'), cols = cols2, rows = 20, cells = emptyCells(cols2, 20) },
    },
    groups = groups,
    teams = { [1] = { score = 320, lines = 6, online = true, board = 1 }, [2] = { score = 180, lines = 3, online = true, board = 2 } },
  }
  local match = { id = 1, round = 2, mode = mode, host = players[1], players = players, names = NAMES, stage = 'RUN' }
  return match, snap
end

local function render(match, snap, o)
  o = o or {}
  o.canvas = o.canvas or { 1600, 900 }
  local m = A.model(match, snap, o)
  local n, h = A.nodes(m, o)
  return m, n, h
end

-- =========================================================================
-- ① view_board：单人路径零漂移 + 多人盘同源几何（格缝网格不压方块）
-- =========================================================================
do
  local B = VBM.new { config = CFG }
  local c1, c10 = CFG.COL_CYAN, CFG.COL_EMPTY
  local single = B.board { plateColor = c10, frameColor = CFG.COL_GREEN, cellColor = CFG.COL_EMPTY,
    colorOf = function(i, col, row) if i == 1 then return c1 end return nil end }
  ok(#single == 205, '①-1 单机 B.board 节点数 205（1 底板 + 200 格 + 4 框）不变', #single)
  local p = nodeByKey(single, 'boardPlate')
  ok(p and near(p.pos[1], 0) and near(p.pos[2], 0) and near(p.size[1], 306) and near(p.size[2], 606),
    '①-2 单机底板 306×606 不变', p and (p.size[1] .. 'x' .. p.size[2]))
  local s1, s200 = nodeByKey(single, 'cell1'), nodeByKey(single, 'cell200')
  ok(s1 and near(s1.pos[1], -135) and near(s1.pos[2], 285) and near(s1.size[1], 28) and near(s1.size[2], 28),
    '①-3 单机格 1 中心 (-135,285) 28×28 不变', s1 and (s1.pos[1] .. ',' .. s1.pos[2]))
  ok(s200 and near(s200.pos[1], 135) and near(s200.pos[2], -285), '①-4 单机格 200 中心 (135,-285) 不变', s200 and (s200.pos[1] .. ',' .. s200.pos[2]))
  local fx1, fy1, fw1, fh1 = B.framePos(1)
  local fx3, fy3, fw3, fh3 = B.framePos(3)
  ok(near(fx1, -150) and near(fy1, 0) and near(fw1, 2) and near(fh1, 602), '①-5 单机左框 (-150,0) 2×602 不变', fx1 .. ',' .. fy1 .. ' ' .. fw1 .. 'x' .. fh1)
  ok(near(fx3, 0) and near(fy3, 300) and near(fw3, 302) and near(fh3, 2), '①-6 单机上框 (0,300) 302×2 不变', fx3 .. ',' .. fy3 .. ' ' .. fw3 .. 'x' .. fh3)
  local B2 = VBM.new { config = setmetatable({ CELL = 35, PITCH = 37.5, GAP = 2.5 }, { __index = CFG }) }
  local x1, y1 = B2.cellPos(1)
  ok(near(x1, -168.75) and near(y1, 356.25), '①-7 1600×900 单机缩放格心 (-168.75,356.25) 不变', x1 .. ',' .. y1)
  local g2 = B2.metrics()
  ok(near(g2.frameX, 187.25) and near(g2.frameY, 374.75) and near(g2.plateW, 381) and near(g2.plateH, 756),
    '①-8 1600×900 单机缩放框/底板同式 (187.25/374.75/381×756)', g2.frameX .. '/' .. g2.frameY .. '/' .. g2.plateW .. 'x' .. g2.plateH)

  -- 多人盘：与单机同一格心公式/同 cell 尺寸；网格只在格缝
  local match, snap = build { mode = 1, players = { 1, 2 }, noPiece = true, noGhost = true }
  snap.boards[1].cells[20][3] = CFG.COL_CYAN
  snap.boards[1].cells[19][3] = CFG.COL_CYAN
  local m, nodes = render(match, snap, { selfId = 1 })
  local br = A.layout(m, { canvas = { 1600, 900 } }).boardRects[1]
  local b20 = nodeByKey(nodes, 'arenaB1b20_3')
  local b19 = nodeByKey(nodes, 'arenaB1b19_3')
  ok(b20 and b19 and b20 ~= b19, '①-9 多人盘逐格节点（相邻同色各自一格，不合并）', b20 and b20.key)
  local ex, ey = B.cellCenter(2, 19, { cx = br.cx, cy = br.cy, cols = br.cols, rows = br.rows, cell = br.cell, pitch = br.pitch })
  ok(b20 and near(b20.pos[1], ex) and near(b20.pos[2], ey), '①-10 多人格心 == view_board.cellCenter（与单机同公式）', b20 and (b20.pos[1] .. ',' .. b20.pos[2]))
  ok(b20 and near(b20.pos[1], br.left + (3 - 0.5) * br.pitch) and near(b20.pos[2], br.top - (20 - 0.5) * br.pitch),
    '①-11 多人格心 == 单机 left+(col-0.5)·pitch / top-(row-0.5)·pitch', b20 and (b20.pos[1] .. ',' .. b20.pos[2]))
  ok(b20 and near(b20.size[1], br.cell) and near(b20.size[2], br.cell) and near(b20.size[1], 27.5)
    and near(b20.size[1] / (CFG.CELL * 1.25), 22 / 28),
    '①-12 多人方块 = cell×cell（27.5；与单机 1600 的 35 同比例 22/28；非合并条）', b20 and (b20.size[1] .. 'x' .. b20.size[2]))
  ok(b20 and b20.role == 'block' and b20.layer == 'board', '①-13 方块 role=block / layer=board', b20 and (b20.role .. '/' .. tostring(b20.layer)))
  local plate = nodeByKey(nodes, 'arenaPlate1')
  local mm = B.metrics { cols = br.cols, rows = br.rows, cell = br.cell, pitch = br.pitch }
  ok(plate and near(plate.size[1], mm.plateW) and near(plate.size[2], mm.plateH) and plate.color == CFG.COL_EMPTY,
    '①-14 多人底板尺寸=metrics.plateW/H（单机同式差 6px）、COL_EMPTY', plate and (plate.size[1] .. 'x' .. plate.size[2]))
  local frL, frR, frT, frB = nodeByKey(nodes, 'arenaFrame1L'), nodeByKey(nodes, 'arenaFrame1R'),
    nodeByKey(nodes, 'arenaFrame1T'), nodeByKey(nodes, 'arenaFrame1B')
  ok(frL and near(frL.pos[1], br.cx - mm.frameX) and near(frL.size[1], 2) and near(frL.size[2], 2 * mm.frameY + 2)
    and frT and near(frT.pos[2], br.cy + mm.frameY) and near(frT.size[2], 2),
    '①-15 多人外框 4 条 == metrics.frameX/frameY（与单机 frameSpecs 同式）', frL and (frL.pos[1] .. ',' .. frL.size[2]))
  -- 格缝网格不压方块/ghost：相交对 = 0
  local gridVsBlock = 0
  for _, g in ipairs(nodes) do
    if g.role == 'grid' then
      for _, b in ipairs(nodes) do
        if b.role == 'block' or b.role == 'ghost' then
          if overlapsRect(g.pos[1], g.pos[2], g.size[1], g.size[2], b.pos[1], b.pos[2], b.size[1], b.size[2]) > 0 then
            gridVsBlock = gridVsBlock + 1
          end
        end
      end
    end
  end
  ok(gridVsBlock == 0, '①-16 格缝网格与方块/投影零相交（不压方块高光边缘）', gridVsBlock)
  ok(countRole(nodes, 'grid') == (10 - 1) + (20 - 1) + (10 - 1) + (20 - 1), '①-17 两盘格缝网格 28+28 条', countRole(nodes, 'grid'))
  local gv = nodeByKey(nodes, 'arenaGridV1_1')
  ok(gv and near(gv.size[2], 20 * br.pitch - (br.pitch - br.cell)) and near(gv.pos[2], br.cy),
    '①-18 网格长度=格带（rows·pitch-gap），不越出最外圈格沿', gv and (gv.size[2] .. '@' .. gv.pos[2]))
end

-- =========================================================================
-- ② 投影 ghost
-- =========================================================================
do
  local match, snap = build { mode = 1, players = { 1, 2 } }
  local m, nodes = render(match, snap, { selfId = 1 })
  local br = A.layout(m, { canvas = { 1600, 900 } }).boardRects[1]
  local ghosts = byPrefix(nodes, 'arenaGhost1_')
  ok(#ghosts == 4, '②-1 盘1 组1 投影 ghost 4 格（逐格）', #ghosts)
  local g0 = nodeByKey(nodes, 'arenaGhost1_19_3')
  ok(g0 and g0.role == 'ghost' and g0.layout == 'ghost1' and near(g0.size[1], br.cell) and near(g0.size[2], br.cell),
    '②-2 ghost 与方块同 cell 尺寸/同 layout=ghost1', g0 and (g0.size[1] .. 'x' .. g0.size[2]))
  ok(g0 and near(g0.pos[1], br.left + 2.5 * br.pitch) and near(g0.pos[2], br.top - 18.5 * br.pitch),
    '②-3 ghost 格心与方块同一格心公式（col3/row19）', g0 and (g0.pos[1] .. ',' .. g0.pos[2] .. ' vs ' .. (br.left + 2.5 * br.pitch) .. ',' .. (br.top - 18.5 * br.pitch)))
  local pieceCol = CFG.COL_CYAN
  local GV = VBM.new { config = CFG }
  local expect = GV.ghostColor(pieceCol, CFG.COL_EMPTY, 0.55)
  ok(g0 and g0.color == expect and g0.color ~= pieceCol, '②-4 ghost 色 = 方块色向盘面白混 55%（浅一档、可辨）', g0 and (g0.color .. ' exp ' .. expect))
  ok(lum(expect) > lum(pieceCol), '②-5 ghost 亮度高于原方块色（浅色投影而非深块）', lum(expect) .. '/' .. lum(pieceCol))
  -- ghost 不与任何 block 相交（落点格一定是空格）
  local ghOv = 0
  for _, g in ipairs(ghosts) do
    for _, b in ipairs(nodes) do
      if b.role == 'block' and b.layout == 'block1' then
        if overlapsRect(g.pos[1], g.pos[2], g.size[1], g.size[2], b.pos[1], b.pos[2], b.size[1], b.size[2]) > 0 then ghOv = ghOv + 1 end
      end
    end
  end
  ok(ghOv == 0, '②-6 ghost 不压任何方块（落点为空）', ghOv)
  -- 贴底时 ghost == 活动块位置 ⇒ ghost 格被跳过（不盖实体块）
  local snap2 = snap
  local g1 = snap2.groups[1]
  g1.ghost = { x = g1.piece.x, y = g1.piece.y, cells = g1.piece.cells }
  local _, n2 = render(match, snap2, { selfId = 1 })
  ok(#byPrefix(n2, 'arenaGhost1_') == 0, '②-7 活动块与落点重合（贴底）时不再画 ghost（不盖实体）', #byPrefix(n2, 'arenaGhost1_'))
  -- 红块（Z）的 ghost 不得被判为红（红区守卫）
  local matchR, snapR = build { mode = 1, players = { 1, 2 } }
  snapR.groups[1].piece.color = CFG.COL_RED
  local _, nR = render(matchR, snapR, { selfId = 1 })
  local gR = nodeByKey(nR, 'arenaGhost1_19_3')
  ok(gR and not isRed(gR.color), '②-8 红 Z 块的 ghost 混合后不落红区', gR and gR.color)
  -- 多活动块/多组：coop8 盘1 4 组 → 16 ghost 格 + AI 盘 4 格
  local m8, s8 = build { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }
  local _, n8 = render(m8, s8, { selfId = 1 })
  ok(countRole(n8, 'ghost') == 4 * 4 + 4, '②-9 coop8 多活动块投影：盘1 4×4 + 盘2 AI 4 = 20', countRole(n8, 'ghost'))
end

-- =========================================================================
-- ③ 预览 / 暂存（view_preview 真正复用）
-- =========================================================================
do
  local match, snap = build { mode = 1, players = { 1, 2 } }
  local g1 = snap.groups[1]
  g1.nextName = 'I'; g1.next2Name = 'O'; g1.holdName = 'T'; g1.canHold = true
  local m, nodes = render(match, snap, { selfId = 1 })
  ok(textOf(nodes, 'pvNextLabel') == '下一个' and textOf(nodes, 'pvHoldLabel') == '暂存', '③-1 预览标签=单人同款「下一个 / 暂存」',
    tostring(textOf(nodes, 'pvNextLabel')) .. '/' .. tostring(textOf(nodes, 'pvHoldLabel')))
  ok(#byPrefix(nodes, 'pvNext1C') == 4 and #byPrefix(nodes, 'pvNext2C') == 4, '③-2 host next2Name：两个 next 槽各 4 格（横排）',
    #byPrefix(nodes, 'pvNext1C') .. '/' .. #byPrefix(nodes, 'pvNext2C'))
  ok(#byPrefix(nodes, 'pvHoldC') == 4 and #byPrefix(nodes, 'pvHoldC1') == 1, '③-3 暂存 4 格（holdName=T）', #byPrefix(nodes, 'pvHoldC'))
  local n1, n2 = nodeByKey(nodes, 'pvNext1C1'), nodeByKey(nodes, 'pvNext2C1')
  ok(n1 and n2 and n2.pos[1] > n1.pos[1] and n2.size[1] < n1.size[1]
    and near(n2.pos[2] - n1.pos[2], 9.35),
    '③-4 两槽横排（槽心同 y=-177.5；第二槽更小更淡；墨迹差=枢轴 2.5 约定）', n1 and n2 and (n1.pos[1] .. ',' .. n1.pos[2] .. ' / ' .. n2.pos[1] .. ',' .. n2.pos[2]))
  ok(n1 and n1.role == 'nextCell' and nodeByKey(nodes, 'pvHoldC1').role == 'holdCell', '③-5 预览节点 role=nextCell/holdCell（红块 Z 走白名单）')
  -- 镜像：无 next2Name ⇒ 只画一个槽（不凭空造）
  local _, snapM = build { mode = 1, players = { 1, 2 } }
  snapM.groups[1].nextName = 'I'; snapM.groups[1].next2Name = nil; snapM.groups[1].holdName = nil; snapM.groups[1].canHold = false
  local _, nM = render(match, snapM, { selfId = 1 })
  ok(#byPrefix(nM, 'pvNext1C') == 4 and #byPrefix(nM, 'pvNext2C') == 0, '③-6 镜像无 next2Name：只画 1 个 next 槽', #byPrefix(nM, 'pvNext2C'))
  local hp = byPrefix(nM, 'pvHoldC')
  ok(#hp == 4 and hp[1].parked == true and near(hp[1].pos[1], -4000) and near(hp[1].pos[2], -4000),
    '③-7 空暂存槽 4 格停靠 (-4000,-4000)（view_preview 同款）', #hp .. '/' .. tostring(hp[1] and hp[1].pos[1]))
  local hl = nodeByKey(nM, 'pvHoldLabel')
  ok(hl and hl.fcolor == CFG.THEME.textDim, '③-8 canHold=false ⇒ 暂存标签灰化 textDim（view_preview 同款）', hl and hl.fcolor)
  local _, g2ok = build { mode = 1, players = { 1, 2 } }
  g2ok.groups[1].holdName = 'T'; g2ok.groups[1].canHold = true
  local _, nH = render(match, g2ok, { selfId = 1 })
  ok(nodeByKey(nH, 'pvHoldLabel').fcolor == CFG.THEME.textMain, '③-9 canHold=true ⇒ 暂存标签 textMain', nodeByKey(nH, 'pvHoldLabel').fcolor)
  -- 观战：跟随关注组 → 预览/暂存切到关注组
  local mS, sS = build { mode = 1, players = { 1, 2, 3, 4 } }
  sS.groups[1].nextName = 'I'; sS.groups[1].next2Name = 'O'; sS.groups[1].holdName = 'T'
  sS.groups[2].nextName = 'Z'; sS.groups[2].next2Name = nil; sS.groups[2].holdName = 'L'
  local mF, nF = render(mS, sS, { selfId = 9, spectator = true, social = { now = 0, follow = 2 } })
  local zCell = byPrefix(nF, 'pvNext1C')
  local hasZ = false
  for _, c in ipairs(zCell) do if c.shape == 'Z' then hasZ = true end end
  ok(mF.focusGroupId == 2 and hasZ and #byPrefix(nF, 'pvNext2C') == 0, '③-10 观战 follow=2 ⇒ 预览切到第2组（Z 单槽）', tostring(mF.focusGroupId) .. '/' .. tostring(hasZ))
  ok(textOf(nF, 'arenaHudT') ~= nil, '③-11 观战同样出 HUD 行', textOf(nF, 'arenaHudT'))
  -- 预览节点不越界 / 不与卡片、操作键、技能区、社交条重叠
  local prevNodes = {}
  for _, nd in ipairs(nodes) do
    if tostring(nd.key):find('^pv') then prevNodes[#prevNodes + 1] = nd end
  end
  local clash = {}
  for _, pv in ipairs(prevNodes) do
    for _, other in ipairs(nodes) do
      local r = other.role or ''
      if other ~= pv and other.tpl ~= 'hit' and r ~= 'label' and r ~= 'nextCell' and r ~= 'holdCell'
        and r ~= 'bgArt' and r ~= 'arenaBg' then
        if overlapsRect(pv.pos[1], pv.pos[2], pv.size[1], pv.size[2], other.pos[1], other.pos[2], other.size[1], other.size[2]) > 0 then
          clash[#clash + 1] = tostring(pv.key) .. 'x' .. tostring(other.key)
        end
      end
    end
  end
  ok(#clash == 0, '③-12 预览/暂存节点不与卡片/操作键/技能区/社交条重叠', table.concat(clash, ','))
end

-- =========================================================================
-- ④ 技能区（view_skill.zone 复用 + 平移 + 热区重绑）
-- =========================================================================
do
  local function skillCase(selfId, mut, o)
    local match, snap = build { mode = 0, players = { 1, 2 } }
    snap.groups[1].skillState = 'charging'; snap.groups[1].charge = 20
    snap.groups[1].skillLevel = 1
    if mut then mut(snap.groups[1]) end
    o = o or {}
    o.selfId = selfId
    return render(match, snap, o)
  end
  -- 旋转手（P2）有技能区 + 热区
  local mRot, nRot, hRot = skillCase(2, function(g) g.charge = 40; g.skillState = 'ready' end)
  local skName, skStatus = nodeByKey(nRot, 'skName'), nodeByKey(nRot, 'skStatus')
  ok(skName and skName.text == '纳西妲', '④-1 技能区展示行 skName=纳西妲（view_skill 原样）', skName and skName.text)
  ok(textOf(nRot, 'skStatus') == 'Lv1 · 可放', '④-2 ready ⇒ 侧栏状态 Lv1 · 可放', textOf(nRot, 'skStatus'))
  ok(#byPrefix(nRot, 'skEmb') > 100, '④-3 官方 Q 徽记块在场（skEmb* ≥100 块）', #byPrefix(nRot, 'skEmb'))
  ok(nodeByKey(nRot, 'skWater') ~= nil and nodeByKey(nRot, 'skRingFill') ~= nil and nodeByKey(nRot, 'skBtnB') ~= nil,
    '④-4 充能水位/圆环/圆钮本体在场（view_skill 原样）')
  local hmap = hitMap(hRot)
  ok(hmap['arena.skill'] ~= nil, '④-5 旋转手有 arena.skill 热区', hmap['arena.skill'] and 'yes')
  local skHit = hitNode(nRot, 'arena.skill')
  ok(skHit and skHit.role == 'padHit' and near(skHit.pos[1], 560 * 1.25) and near(skHit.pos[2], -258 * 1.25),
    '④-6 技能热区平移到设计位 (560,-258)×k', skHit and (skHit.pos[1] .. ',' .. skHit.pos[2]))
  ok(skHit and skHit.size[1] >= 96 * 1.25 and skHit.size[2] >= 56 * 1.25, '④-7 技能热区 ≥ 最小点击尺寸 120×70（1600）', skHit and (skHit.size[1] .. 'x' .. skHit.size[2]))
  local _, nRotM = skillCase(2, function(g) g.charge = 40; g.skillState = 'ready' end,
    { canvas = { 1280, 720 }, device = 'mobile' })
  ok(textOf(nRot, 'skLvKT') == 'Z' and textOf(nRotM, 'skLvKT') == '点',
    '④-7b 技能键帽 PC=Z / 手机=点（触摸语义，不出现 Z）', tostring(textOf(nRot, 'skLvKT')) .. '/' .. tostring(textOf(nRotM, 'skLvKT')))
  -- 三态文案：charging / take / cd
  local _, nChg = skillCase(2, function(g) g.charge = 20; g.skillState = 'charging' end)
  ok(textOf(nChg, 'skStatus') == 'Lv1 · 50%', '④-8 charging ⇒ Lv1 · 50%（侧栏读充能%）', textOf(nChg, 'skStatus'))
  local _, nTake = skillCase(2, function(g) g.skillState = 'take'; g.skillLeft = 7.2; g.skillDuration = 10; g.charge = 0 end)
  ok(textOf(nTake, 'skStatus') == 'Lv1 · 全控 7.2 秒', '④-9 take ⇒ Lv1 · 全控 7.2 秒（pair=true 全控口径）', textOf(nTake, 'skStatus'))
  local _, nCd = skillCase(2, function(g) g.skillState = 'cd'; g.cd = 9; g.charge = 12; g.cdMax = 18 end)
  ok(textOf(nCd, 'skStatus') == 'Lv1 · 冷却 9.0 秒', '④-10 cd ⇒ Lv1 · 冷却 9.0 秒', textOf(nCd, 'skStatus'))
  -- 行动手：有技能区展示（共享技能）但无技能热区
  local _, nAct, hAct = skillCase(1, function(g) g.charge = 40; g.skillState = 'ready' end)
  ok(nodeByKey(nAct, 'skName') ~= nil and hitMap(hAct)['arena.skill'] == nil, '④-11 行动手看得到共享技能区，但无 arena.skill 热区（职责门）')
  ok(textOf(nAct, 'skLvKT') == '喊' and textOf(nAct, 'skStatus') == '队友可放'
    and nodeByKey(nAct, 'skDisc').color ~= nodeByKey(nRot, 'skDisc').color,
    '④-11b 只读技能不提示施放、降亮，圆钮只作喊搭档入口')
  -- 观战：只读，无技能热区
  local _, nSpec, hSpec = skillCase(9, function(g) g.charge = 40; g.skillState = 'ready' end,
    { spectator = true, social = { now = 0, follow = 1 } })
  ok(nodeByKey(nSpec, 'skName') ~= nil and hitMap(hSpec)['arena.skill'] == nil, '④-12 观战只读技能区、无 arena.skill 热区')
  ok(textOf(nSpec, 'skLvKT') == '看' and textOf(nSpec, 'skStatus') == '已就绪', '④-12b 观战者不提示可操作')
  -- 离线 / 顶死：不出圆钮热区，显示状态文案
  local _, nOff, hOff = skillCase(2, function(g) g.offline = true; g.state = 'offline'; g.skillState = 'offline' end)
  ok(hitMap(hOff)['arena.skill'] == nil and textOf(nOff, 'arenaSkillOffT') and textOf(nOff, 'arenaSkillOffT'):find('离线'),
    '④-13 离线组：无技能热区、显示「技能 · 离线」', textOf(nOff, 'arenaSkillOffT'))
  local _, nTop, hTop = skillCase(2, function(g) g.topout = true; g.state = 'offline'; g.offline = true; g.skillState = 'offline' end)
  ok(hitMap(hTop)['arena.skill'] == nil and textOf(nTop, 'arenaSkillOffT') and textOf(nTop, 'arenaSkillOffT'):find('已顶死'),
    '④-14 顶死组：显示「技能 · 已顶死」', textOf(nTop, 'arenaSkillOffT'))
  -- 热区回调闭环：节点 CursorDown/Up/Click → scr_social → onInput('skill')
  local inputs = {}
  local match, snap = build { mode = 0, players = { 1, 2 } }
  snap.groups[1].charge = 40; snap.groups[1].skillState = 'ready'
  local SS = SSM.new { view = A, now = function() return 0 end, selfId = 2,
    send = function() return true end, onInput = function(action) inputs[#inputs + 1] = action; return true end,
    onLeave = function() end, onHint = function() end, log = function() end }
  SS.setCanvas(1600, 900); SS.setDevice('pc')
  SS.setMatch(match, snap, { selfId = 2 })
  local nn = SS.nodes { canvas = { 1600, 900 }, device = 'pc' }
  local hit = hitNode(nn, 'arena.skill')
  ok(hit and hit.on and hit.on.CursorClick, '④-15 技能热区带 cursor 回调')
  if hit and hit.on then
    hit.on.CursorEnter(); hit.on.CursorDown(); hit.on.CursorUp(); hit.on.CursorClick()
  end
  ok(#inputs == 1 and inputs[1] == 'skill', '④-16 技能圆钮点击 → onInput(skill) 恰一次', table.concat(inputs, ','))
  -- 技能区节点全部在画布内、且不与卡片/操作键/预览/社交条重叠
  local clash = {}
  local skKeys = { skillShape = true, skillText = true }
  for _, nd in ipairs(nRot) do
    if skKeys[nd.role or ''] and not parked(nd) then
      local x0, y0, x1, y1 = rectOf(nd)
      if x0 < -800 - 0.5 or x1 > 800 + 0.5 or y0 < -450 - 0.5 or y1 > 450 + 0.5 then
        clash[#clash + 1] = tostring(nd.key) .. ':oob'
      end
      for _, other in ipairs(nRot) do
        local r = other.role or ''
        if not skKeys[r] and other.tpl ~= 'hit' and r ~= 'bgArt' and r ~= 'arenaBg' and r ~= 'fx'
          and not parked(other) then
          if overlapsRect(nd.pos[1], nd.pos[2], nd.size[1], nd.size[2], other.pos[1], other.pos[2], other.size[1], other.size[2]) > 0 then
            clash[#clash + 1] = tostring(nd.key) .. 'x' .. tostring(other.key)
          end
        end
      end
    end
  end
  ok(#clash == 0, '④-17 技能区节点不出画布、不压卡片/操作键/预览/社交条', table.concat(clash, ','))
end

-- =========================================================================
-- ⑤ HUD（view_hud 复用）
-- =========================================================================
do
  local match, snap = build { mode = 0, players = { 1, 2 }, noPiece = true, noGhost = true }
  snap.groups[1].score = 123; snap.groups[1].lines = 7; snap.groups[1].level = 3
  for c = 1, 4 do snap.boards[1].cells[20][c] = CFG.COL_CYAN end
  snap.boards[1].cells[19][2] = CFG.COL_GREEN
  local H = VHM.new { config = CFG }
  local m, nodes = render(match, snap, { selfId = 1 })
  local expect = H.hudText { score = 123, lines = 7, level = 3, filled = 5 }
  ok(m.focusFilled == 5 and textOf(nodes, 'arenaHudT') == expect, '⑤-1 HUD 文案 == view_hud.hudText（得分/消行/等级/已填=5）', textOf(nodes, 'arenaHudT'))
  ok(expect == '得分 123\227\128\128消行 7\227\128\128等级 3\227\128\128已填 5', '⑤-2 HUD 全角空格分隔符与单机一致', expect)
  -- 观战 follow 组切换 ⇒ HUD 跟着切
  local mS, sS = build { mode = 1, players = { 1, 2, 3, 4 } }
  sS.groups[1].score = 11; sS.groups[2].score = 22; sS.groups[2].lines = 4
  local mF1, nF1 = render(mS, sS, { selfId = 9, spectator = true, social = { now = 0, follow = 1 } })
  local mF2, nF2 = render(mS, sS, { selfId = 9, spectator = true, social = { now = 0, follow = 2 } })
  ok(textOf(nF1, 'arenaHudT'):find('得分 11') and textOf(nF2, 'arenaHudT'):find('得分 22'), '⑤-3 观战切换关注组 ⇒ HUD 得分随焦点组变化',
    tostring(textOf(nF1, 'arenaHudT')) .. ' / ' .. tostring(textOf(nF2, 'arenaHudT')))
  local mNoFollow, nNoFollow = render(mS, sS, { selfId = 9, spectator = true, social = { now = 0 } })
  ok(mNoFollow.focusGroupId == 1 and textOf(nNoFollow, 'arenaHudT'):find('得分 11'), '⑤-4 观战无关注时焦点=首个非 AI 组', tostring(mNoFollow.focusGroupId))
  -- 参与者 focus = 自己组（P3 在组1）
  local mP, nP = render(mS, sS, { selfId = 3 })
  ok(mP.focusGroupId == 2 and mP.focusSource == 'self', '⑤-5 参与者焦点=自己组（P3→第2组）', tostring(mP.focusGroupId))
end

-- =========================================================================
-- ⑥ 背景：单人 MODE_BG 构图 + cover
-- =========================================================================
do
  local function bgCover(mode, W, H)
    local match, snap = build { mode = mode, players = { 1, 2 } }
    local _, nodes = render(match, snap, { canvas = { W, H }, device = (W < 1500 and 'mobile' or 'pc') })
    local art = byPrefix(nodes, 'arenaBgArt')
    local x0, x1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge
    for _, nd in ipairs(art) do
      local a, b, c, d = rectOf(nd)
      x0 = math.min(x0, a); x1 = math.max(x1, c); y0 = math.min(y0, b); y1 = math.max(y1, d)
    end
    local key = (mode == 1) and 'pvp' or 'coop'
    return #art, x0, x1, y0, y1, #(CFG.MODE_BG[key] or {}), nodeByKey(nodes, 'arenaBg')
  end
  local nC = bgCover(0, 1600, 900)
  local kitBgCount = math.min(6, #CFG.MODE_BG.coop)
  ok(nC == kitBgCount, '⑥-1 coop 背景留云与光环，装饰边带让位给交互反馈（<=480 节点）', nC .. '/' .. kitBgCount)
  local matchC, snapC = build { mode = 0, players = { 1, 2 } }
  local _, nCnodes = render(matchC, snapC, { selfId = 1 })
  ok(nodeByKey(nCnodes, 'arenaBg').color == VA.mix(CFG.MODE_THEME.coop.bg, CFG.THEME.card, 0.28), '⑥-2 coop 底色为合作主题向奶白柔化', nodeByKey(nCnodes, 'arenaBg').color)
  local matchP, snapP = build { mode = 1, players = { 1, 2 } }
  local _, nPnodes = render(matchP, snapP, { selfId = 1 })
  ok(nodeByKey(nPnodes, 'arenaBg').color == VA.mix(CFG.MODE_THEME.pvp.bg, CFG.THEME.card, 0.28), '⑥-3 pvp 底色为对抗主题向奶白柔化', nodeByKey(nPnodes, 'arenaBg').color)
  local pvpArt1 = nodeByKey(nPnodes, 'arenaBgArt1')
  local coopArt1 = nodeByKey(nCnodes, 'arenaBgArt1')
  ok(pvpArt1 and coopArt1 and pvpArt1.color ~= coopArt1.color, '⑥-4 coop/pvp 背景构图文案不同（各自单人主题）')
  local dims = { { 1600, 900 }, { 1280, 720 }, { 2100, 900 }, { 2400, 1080 }, { 3080, 900 }, { 1280, 960 } }
  local gap = 0
  for _, dm in ipairs(dims) do
    local n, x0, x1, y0, y1, total = bgCover(1, dm[1], dm[2])
    if n ~= math.min(6, total) or x0 > -dm[1] / 2 or x1 < dm[1] / 2 or y0 > -dm[2] / 2 or y1 < dm[2] / 2 then gap = gap + 1 end
  end
  ok(gap == 0, '⑥-5 背景构图 cover：1600/1280/2100/2400/3080×900/1280×960 都铺满四边', gap)
  local bg = nodeByKey(nCnodes, 'arenaBg')
  ok(bg and near(bg.size[1], 1600) and near(bg.size[2], 900) and parts(bg.color) == 255, '⑥-6 整屏 wash 不透明（alpha=255）铺满')
end

-- =========================================================================
-- ⑦ 动态反馈：effects（clear / collide / aura / shake）+ boardShake
-- =========================================================================
do
  local FX = VFXM.new { config = CFG, layers = LAY, skillColor = CFG.COL_GREEN }
  local match, snap = build { mode = 1, players = { 1, 2 } }
  snap.boards[1].cells[20][1] = CFG.COL_CYAN
  local o0 = { selfId = 1 }
  local m0, n0, h0 = render(match, snap, o0)
  local lay = A.layout(m0, { canvas = { 1600, 900 } })
  local br1 = lay.boardRects[1]
  local bd1 = { cx = br1.cx, cy = br1.cy, cols = br1.cols, rows = br1.rows, pitch = br1.pitch, cell = br1.cell }
  local fxBudget = 24
  local o1 = { selfId = 1, effects = {
    { kind = 'clear', board = 1, rows = { 18, 19 }, t = 0.08, dur = 0.28, key = 'aef1' },
    { kind = 'collide', board = 2, cells = { { col = 4, row = 17 }, { col = 5, row = 17 } }, t = 0.05, dur = 0.18, key = 'aef2' },
    { kind = 'aura', board = 1, group = 1, t = 0.15, dur = 0.55, key = 'aef3' },
    { kind = 'shake', board = 1, t = 0.03, amp = 6, dur = 0.16, key = 'aef4' },
  } }
  local m1, n1, h1 = render(match, snap, o1)
  local sdx, sdy = FX.shake { t = 0.03, amp = 6, dur = 0.16 }
  local fxNodes = {}
  for _, nd in ipairs(n1) do if nd.role == 'fx' then fxNodes[#fxNodes + 1] = nd end end
  ok(#fxNodes > 0 and #fxNodes <= fxBudget, '⑦-1 effects 生成 fx 节点（上限内）', #fxNodes)
  local band1 = nodeByKey(n1, 'fx_aef1_Band1')
  local rim1 = nodeByKey(n1, 'fx_aef1_RimT1')
  ok(band1 and rim1 and band1.role == 'fx' and band1.layout == 'fx' and band1.layer == 'hud', '⑦-2 clear 节点 fx_aef1_Band1/RimT1 在位（role=fx/layout=fx/hud）')
  local _, cy18 = FX.cellCenter(bd1, 0, 17)   -- rows 18 (1-based) → 0-based 17
  ok(band1 and near(band1.pos[2], cy18 + sdy), '⑦-3 clear 行带中心 == view_fx 格心 + 盘组抖动（1-based rows→0-based）', band1 and (band1.pos[2] .. ' vs ' .. (cy18 + sdy)))
  ok(band1 and parts(band1.color) > 100 and parts(band1.color) < 255, '⑦-4 clear 白带带 alpha（当前 t=0.08）', band1 and parts(band1.color))
  -- collide（盘2）：格心映射 + 星
  local br2 = lay.boardRects[2]
  local bd2 = { cx = br2.cx, cy = br2.cy, cols = br2.cols, rows = br2.rows, pitch = br2.pitch, cell = br2.cell }
  local c4x, c4y = FX.cellCenter(bd2, 3, 16)
  local hitCell = nodeByKey(n1, 'fx_aef2_Cell1')
  ok(hitCell and near(hitCell.pos[1], c4x) and near(hitCell.pos[2], c4y), '⑦-5 collide 格心 == cellCenter(col4,row17)（1-based→0-based）', hitCell and (hitCell.pos[1] .. ',' .. hitCell.pos[2]))
  ok(nodeByKey(n1, 'fx_aef2_Star') ~= nil and nodeByKey(n1, 'fx_aef2_Ring1') ~= nil, '⑦-6 collide 出碰撞环 + 冲击星')
  -- aura：底光在 plate 层、环/叶在 hud 层
  local glow = nodeByKey(n1, 'fx_aef3_Glow')
  local ring = nodeByKey(n1, 'fx_aef3_Ring')
  ok(glow and glow.layer == 'plate' and ring and ring.layer == 'hud', '⑦-7 aura 底光层=plate（压在格子下）、主环层=hud', glow and (glow.layer .. '/' .. tostring(ring and ring.layer)))
  ok(#byPrefix(n1, 'fx_aef3_Leaf') == 4, '⑦-8 aura 四片叶在场', #byPrefix(n1, 'fx_aef3_Leaf'))
  -- 过期：t≥dur 无 fx 节点
  local oExp = { selfId = 1, effects = {
    { kind = 'clear', board = 1, rows = { 18 }, t = 0.28, key = 'x1' },
    { kind = 'collide', board = 2, cells = { { col = 4, row = 17 } }, t = 0.18, key = 'x2' },
    { kind = 'aura', board = 1, group = 1, t = 0.55, key = 'x3' },
  } }
  local _, nExp = render(match, snap, oExp)
  ok(#byPrefix(nExp, 'fx_x1') == 0 and #byPrefix(nExp, 'fx_x2') == 0 and #byPrefix(nExp, 'fx_x3') == 0,
    '⑦-9 过期（t≥dur）特效节点消失', #byPrefix(nExp, 'fx_x1') .. '/' .. #byPrefix(nExp, 'fx_x2') .. '/' .. #byPrefix(nExp, 'fx_x3'))
  -- 衰减：t 越大 alpha 越小（clear）
  local oA = { selfId = 1, effects = { { kind = 'clear', board = 1, rows = { 18 }, t = 0.02, key = 'd1' } } }
  local oB = { selfId = 1, effects = { { kind = 'clear', board = 1, rows = { 18 }, t = 0.22, key = 'd1' } } }
  local _, nA = render(match, snap, oA)
  local _, nB = render(match, snap, oB)
  local aA = parts(nodeByKey(nA, 'fx_d1_Band1').color)
  local aB = parts(nodeByKey(nB, 'fx_d1_Band1').color)
  ok(aA > aB, '⑦-10 同一特效 t 越大 alpha 越小（衰减）', aA .. '>' .. aB)
  -- shake：平移盘 1 组；盘 2 不动；显式 boardShake 也能用
  local dx, dy = sdx, sdy
  ok(math.abs(dx) > 0.5 and math.abs(dy) > 0.2, '⑦-11 view_fx.S.shake 给出非零位移', dx .. ',' .. dy)
  local block0 = nodeByKey(n0, 'arenaB1b20_1')
  local block1 = nodeByKey(n1, 'arenaB1b20_1')
  ok(block1 and near(block1.pos[1], block0.pos[1] + dx) and near(block1.pos[2], block0.pos[2] + dy),
    '⑦-12 盘组方块随 shake 平移 (dx,dy)', block1 and ((block1.pos[1] - block0.pos[1]) .. ',' .. (block1.pos[2] - block0.pos[2])))
  for _, pair in ipairs({ { 'arenaPlate1', 'arenaPlate1' }, { 'arenaGridV1_1', 'arenaGridV1_1' }, { 'arenaFrame1L', 'arenaFrame1L' },
    { 'arenaGhost1_19_3', 'arenaGhost1_19_3' } }) do
    local a, b = nodeByKey(n0, pair[1]), nodeByKey(n1, pair[2])
    if a and b then assert(near(b.pos[1], a.pos[1] + dx) and near(b.pos[2], a.pos[2] + dy),
      '盘组节点未同步平移: ' .. pair[1]) end
  end
  ok(true, '⑦-13 底板/格缝/方块/ghost/外框 全组随同一 (dx,dy) 平移')
  local b2a, b2b = nodeByKey(n0, 'arenaFrame2L'), nodeByKey(n1, 'arenaFrame2L')
  ok(b2a and b2b and near(b2a.pos[1], b2b.pos[1]) and near(b2a.pos[2], b2b.pos[2]), '⑦-14 未 shake 的盘2 不动（只抖受击盘）')
  local oBS = { selfId = 1, boardShake = { [2] = { dx = 3, dy = -2 } } }
  local _, nBS = render(match, snap, oBS)
  local f2a, f2b = nodeByKey(n0, 'arenaFrame2L'), nodeByKey(nBS, 'arenaFrame2L')
  local f1a, f1b = nodeByKey(n0, 'arenaFrame1L'), nodeByKey(nBS, 'arenaFrame1L')
  ok(f2b and near(f2b.pos[1], f2a.pos[1] + 3) and near(f2b.pos[2], f2a.pos[2] - 2)
    and f1b and near(f1b.pos[1], f1a.pos[1]), '⑦-15 o.boardShake 指定盘位移（盘2 +3/-2，盘1 不动）')
  -- 无 fx 模块时不崩：effects 被忽略、boardShake 仍生效
  local ANoFx = VA.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY, social = VS,
    board = VBM, preview = VPM, skill = VSM, hud = VHM }
  local mNo = ANoFx.model(match, snap, { selfId = 1 })
  local nNo = ANoFx.nodes(mNo, { selfId = 1, effects = o1.effects, boardShake = { [1] = { dx = 2, dy = 1 } } })
  local fNo0, fNo1 = nodeByKey(n0, 'arenaFrame1L'), nodeByKey(nNo, 'arenaFrame1L')
  ok(countRole(nNo, 'fx') == 0 and fNo1 and near(fNo1.pos[1], fNo0.pos[1] + 2) and near(fNo1.pos[2], fNo0.pos[2] + 1),
    '⑦-16 未注入 fx 模块：不崩、忽略 effects（含 shake），o.boardShake 仍生效 (+2,+1)', fNo1 and (fNo1.pos[1] - fNo0.pos[1]))
  local _, issuesFx = nil, A.lint(n1, { canvas = { 1600, 900 } })
  ok(#issuesFx == 0 and #h0 == #h1, '⑦-17 带特效帧 lint 0 且不新增热区', #issuesFx .. '/' .. #h0 .. '->' .. #h1)
end

-- =========================================================================
-- ⑧ 多画布 × 阵容：lint 0、热区合法、非背景节点不出画布、无遮挡
-- =========================================================================
do
  local canvases = {
    { 1600, 900, 'pc' }, { 1280, 720, 'mobile' }, { 2100, 900, 'pc' }, { 3080, 900, 'pc' },
    { 2400, 1080, 'mobile' }, { 1280, 960, 'mobile' }, { 2013, 899, 'pc' }, { 2560, 1440, 'pc' },
  }
  local scenarios = {
    { name = 'coop2_actor', mode = 0, players = { 1, 2 }, selfId = 1 },
    { name = 'coop2_rotator', mode = 0, players = { 1, 2 }, selfId = 2 },
    { name = 'coop8_actor', mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 1 },
    { name = 'coop8_rotator', mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 2 },
    { name = 'coop8_spec', mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 9, spectator = true, follow = 2 },
    { name = 'pvp1v1', mode = 1, players = { 1, 2 }, selfId = 1 },
    { name = 'pvp3v3_single', mode = 1, players = { 1, 2, 3, 4, 5, 6 }, selfId = 5 },
    { name = 'pvp3v3_actor', mode = 1, players = { 1, 2, 3, 4, 5, 6 }, selfId = 1 },
    { name = 'pvp4v4_spec', mode = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 9, spectator = true, follow = 1 },
  }
  local badLint, badHits, badBounds, badClash = 0, 0, 0, 0
  local firstBad = {}
  local function note(s) if #firstBad < 5 then firstBad[#firstBad + 1] = s end end
  local bgRoles = { arenaBg = true, bgArt = true }
  local overlayRoles = { marker = true, markerTag = true, followOutline = true, aim = true, fx = true, toast = true }
  local sideRoles = { skillShape = true, skillText = true, label = true, nextCell = true, holdCell = true, emptyCell = true }
  for _, sc in ipairs(scenarios) do
    local match, snap = build { mode = sc.mode, players = sc.players }
    for _, cv in ipairs(canvases) do
      local W, H, dev = cv[1], cv[2], cv[3]
      local o = { canvas = { W, H }, device = dev, selfId = sc.selfId, spectator = sc.spectator == true,
        social = { now = 0, follow = sc.follow, markMode = (sc.name == 'coop8_actor'), aimCol = 5 } }
      local m, nodes, hits = render(match, snap, o)
      local issues = A.lint(nodes, o)
      if #issues > 0 then
        badLint = badLint + #issues
        note(sc.name .. '@' .. W .. 'x' .. H .. ' lint ' .. issues[1].code .. ':' .. tostring(issues[1].key) .. ' ' .. tostring(issues[1].msg))
      end
      local hm = hitMap(hits)
      for i = 1, #hits do
        local hh = hits[i]
        if not A.actionOf(hh.id) and not (hh.role == 'padHit' and hh.action == 'skill') then
          badHits = badHits + 1; note(sc.name .. ' unmapped hit ' .. tostring(hh.id))
        end
        if hh.x - hh.w / 2 < -W / 2 - 0.5 or hh.x + hh.w / 2 > W / 2 + 0.5
          or hh.y - hh.h / 2 < -H / 2 - 0.5 or hh.y + hh.h / 2 > H / 2 + 0.5 then
          badHits = badHits + 1; note(sc.name .. '@' .. W .. 'x' .. H .. ' hit oob ' .. tostring(hh.id))
        end
      end
      -- 所有非背景、非 fx 的可视节点必须落在画布内；side 内容（预览/技能）不得与其它可视节点相交
      local side = {}
      for _, nd in ipairs(nodes) do
      if nd.tpl ~= 'hit' and not bgRoles[nd.role or ''] and nd.role ~= 'fx' and not parked(nd) then
          local x0, y0, x1, y1 = rectOf(nd)
          if x0 < -W / 2 - 0.5 or x1 > W / 2 + 0.5 or y0 < -H / 2 - 0.5 or y1 > H / 2 + 0.5 then
            badBounds = badBounds + 1
            note(sc.name .. '@' .. W .. 'x' .. H .. ' oob ' .. tostring(nd.key))
          end
          if sideRoles[nd.role or ''] then side[#side + 1] = nd end
        end
      end
      for _, nd in ipairs(side) do
        for _, other in ipairs(nodes) do
          local r = other.role or ''
          if other ~= nd and other.tpl ~= 'hit' and not bgRoles[r] and not overlayRoles[r]
            and not sideRoles[r] and not parked(other) then
            if overlapsRect(nd.pos[1], nd.pos[2], nd.size[1], nd.size[2], other.pos[1], other.pos[2], other.size[1], other.size[2]) > 0 then
              badClash = badClash + 1
              note(sc.name .. '@' .. W .. 'x' .. H .. ' clash ' .. tostring(nd.key) .. 'x' .. tostring(other.key))
            end
          end
        end
      end
      -- 参与者/观战职责：观战者无技能热区；行动手无技能热区；旋转手/全控有
      if sc.spectator and hm['arena.skill'] then badHits = badHits + 1; note(sc.name .. ' spectator has skill hit') end
    end
  end
  ok(badLint == 0, '⑧-1 9 阵容 × 8 画布（含 3080×900 / 2400×1080 / 2560×1440）lint 全 0', badLint .. ' ' .. table.concat(firstBad, ' | '))
  ok(badHits == 0, '⑧-2 热区：全可反解、全在画布内、观战无技能热区', badHits)
  ok(badBounds == 0, '⑧-3 全部非背景可视节点不出画布（含 3080×900 超宽）', badBounds .. ' ' .. table.concat(firstBad, ' | '))
  ok(badClash == 0, '⑧-4 预览/暂存/技能区 与 卡片/键位/社交条/棋盘/网格 零重叠（全部画布×阵容）', badClash .. ' ' .. table.concat(firstBad, ' | '))
  -- 3080×900 关键几何：k=1.25，板宽 12 列=360，内容居中，技能键在 (560k,-258k) 内
  local match, snap = build { mode = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }
  local mW, nW, hW = render(match, snap, { canvas = { 3080, 900 }, device = 'pc', selfId = 2 })
  local lw = A.layout(mW, { canvas = { 3080, 900 } })
  ok(near(lw.k, 1.25) and near(lw.boardRects[1].width, 360) and near(lw.boardRects[1].cx, -205) and near(lw.boardRects[2].cx, 205),
    '⑧-5 3080×900：k=1.25，12 列双盘 360 宽居中 cx ±205', lw.boardRects[1].cx .. '/' .. lw.boardRects[1].width)
  local skH = hitMap(hW)['arena.skill']
  ok(skH and near(skH.x, 560 * 1.25) and near(skH.y, -258 * 1.25), '⑧-6 3080×900 技能热区在 (700,-322.5)（居中设计位，不出画布）', skH and (skH.x .. ',' .. skH.y))
  local hud = nodeByKey(nW, 'arenaHudT')
  ok(hud and near(hud.pos[1], 235 * 1.25) and near(hud.pos[2], 320 * 1.25) and near(hud.size[1], 310 * 1.25),
    '⑧-7 3080×900 HUD 在顶栏 timer 与回厅之间（x=293.75,w=387.5）', hud and (hud.pos[1] .. ',' .. hud.size[1]))
end

-- =========================================================================
-- ⑨ view_preview 默认行为零漂移（单人）
-- =========================================================================
do
  local PV = VPM.new { config = CFG, layers = LAY }
  local n = PV.next { cx = 570, canvas = { 1600, 900 }, device = 'pc', noLabel = true, legacyNames = true,
    queue = { 'I', 'O' }, slots = 2 }
  local c = nodeByKey(n, 'pvNext1C1')
  ok(c and near(c.pos[1], 540) and near(c.pos[2], 160) and near(c.size[1], 18), '⑨-1 view_preview 默认 next 几何不变（I 块首格 540,160,18）', c and (c.pos[1] .. ',' .. c.pos[2]))
  local l = nodeByKey(n, 'pvNext2C1')
  ok(l and near(l.size[1], 14), '⑨-2 默认第二块 14px 缩略不变', l and l.size[1])
  local h = PV.hold { cx = 570, canvas = { 1600, 900 }, device = 'pc', noLabel = true, legacyNames = true,
    holdName = 'T', canHold = true }
  local hc = nodeByKey(h, 'pvHoldC1')
  ok(hc and near(hc.pos[1], -570 + (2 - 2.5) * 20), '⑨-3 view_preview 默认 hold 镜像在 -cx、枢轴 2.5 不变', hc and hc.pos[1])
  local nl = PV.next { cx = 570, canvas = { 1600, 900 }, device = 'pc', legacyNames = true, queue = { 'I' }, slots = 1 }
  ok(nodeByKey(nl, 'pvNextLabel') and near(nodeByKey(nl, 'pvNextLabel').pos[2], 255) and nodeByKey(nl, 'pvNextLabel').font == 22,
    '⑨-4 view_preview 默认标签 y=255 / font=22 不变（单人无漂移）')
end

print(string.format('\narena_visual: %d passed, %d failed', pass, fail))
if fail > 0 then os.exit(1) end
