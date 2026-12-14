--[[==========================================================================
 tests-lua/home_v14_test.lua —— v14 主页棋盘几何/残留头less回归（不依赖模拟器）
 ----------------------------------------------------------------------------
 为什么要有这份（2026-12-14 用户图 78f1458：主页演示棋盘右侧约两列绿竖线/网格异色/
 底部方块断层）：根因虽在 main.enterMode 泄漏旧 G[2] 控件（由 qxqy/home-v14.mjs 的
 真实模拟器场景 + 场景审计钉住），但『十列网格是否真在视窗里』是一条纯几何判据——
 以后任何缩放/展台改动都该在这里 50ms 内被抓住，而不是等出图/真机。
 本测试覆盖：
   H1 真实设备画布 2098.31×900 的缩放读数：S≈1.25、CELL=35、GAP=2、PITCH=37
   H2 六种画布下：棋盘十列等距、全部在展台视窗内、左右留边对称、外框/背板对称且覆盖棋盘
   H3 展台装饰（墙/云带/装饰/阴影/描金边/角标）与格子区的重叠 ≤ 2px（正常为 0；
      仅 2100×900 整数缩放 GAP 进位到 3 时描金边内探约 1.6px，真机 2098.31 无重叠）
   H4 标题描述无 p2/棋盘 key 残留、key 唯一、三态与悬停节点数一致（99）
 跑法：cd <root> && lua53 tests-lua/home_v14_test.lua
 判据：输出全 PASS、退出码 0。
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(p) return assert(loadfile(ROOT .. '/' .. p))() end

local cfg = load('lua/tetris/config.lua')
local L = load('lua/tetris/view_layers.lua')
local KITM = load('lua/tetris/view_kit.lua')
local TITLEM = load('lua/tetris/view_title.lua')
local BOARDTM = load('lua/tetris/view_board.lua')

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then pass = pass + 1 print('PASS  ' .. name)
  else fail = fail + 1 print('FAIL  ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or '')) end
end
local function near(a, b, eps) return a ~= nil and math.abs(a - b) <= (eps or 1e-6) end
local function byKey(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i] end end
  return nil
end

local KIT = KITM.new({ layers = L })
local T = TITLEM.new { config = cfg, layers = L, kit = KIT }
local ST = TITLEM.STAGE

-- 与 main.lua OnStart 完全同口径：cell/gap 各四舍五入后相加得 pitch（不得单独舍入 pitch）
local function scaledBoard(W, H, mobile)
  local S = cfg.viewScale(W, H, mobile)
  local cell = math.floor(cfg.CELL * S + 0.5)
  local gap = math.floor(cfg.GAP * S + 0.5)
  local pitch = cell + gap
  local VCFG = setmetatable({ CELL = cell, PITCH = pitch, GAP = gap }, { __index = cfg })
  local VB = BOARDTM.new({ config = VCFG })
  return S, cell, gap, pitch, VB
end

-- 与 main.lua TITLEV.apply 同口径：描述按设计画布生成，再整体乘 VIEW_S
local function titleNodes(W, H, device, opts)
  local S = cfg.viewScale(W, H, device == 'mobile')
  local o = opts or {}
  o.canvas = { W / S, H / S }
  o.device = device or 'pc'
  o.stage = o.stage or { on = true, visible = true }
  local _, cell, _, pitch = scaledBoard(W, H, device == 'mobile')
  o.stage.boardW, o.stage.boardH = (9*pitch+cell)/S, (19*pitch+cell)/S
  local list = T.title(o)
  if S ~= 1 then
    for i = 1, #list do
      local n = list[i]
      if n.pos then n.pos = { n.pos[1] * S, n.pos[2] * S } end
      if n.size then n.size = { n.size[1] * S, n.size[2] * S } end
      if type(n.font) == 'number' then n.font = math.max(12, math.floor(n.font * S + 0.5)) end
    end
  end
  return list, S
end

-- ===== H1 真实设备画布缩放读数（3737 日志 rec45-47）=====
do
  local W, H = 2098.3098144531, 899.99975585938
  local S, cell, gap, pitch = scaledBoard(W, H, false)
  ok(near(S, 1.25, 1e-4), 'H1a 2098.31×900 S≈1.25', string.format('S=%.7f', S))
  ok(S < 1.25, 'H1b S 略小于 1.25（高度 899.99976/720 < 1.25 ⇒ GAP 舍入到 2）', string.format('S=%.7f', S))
  ok(cell == 35 and gap == 2 and pitch == 37, 'H1c CELL=35 GAP=2 PITCH=37（与 3737 rec47 一致）',
    string.format('CELL=%d GAP=%d PITCH=%d', cell, gap, pitch))
  -- 对照：整数 2100×900 的 S 恰为 1.25 ⇒ GAP=3、PITCH=38（模拟器 pc-21-9 预设）
  local S2, c2, g2, p2 = scaledBoard(2100, 900, false)
  ok(near(S2, 1.25, 1e-9) and c2 == 35 and g2 == 3 and p2 == 38, 'H1d 2100×900 S=1.25 ⇒ GAP=3 PITCH=38（预设臂）',
    string.format('S=%.3f CELL=%d GAP=%d PITCH=%d', S2, c2, g2, p2))
end

-- ===== H2/H3 六画布几何：十列在视窗内、左右对称、装饰不压格子 =====+
local CASES = {
  { W = 1600, H = 900, dev = 'pc' },
  { W = 2100, H = 900, dev = 'pc' },
  { W = 2098.3098144531, H = 899.99975585938, dev = 'pc' },
  { W = 1280, H = 720, dev = 'mobile' },
  { W = 2400, H = 1080, dev = 'mobile' },
  { W = 1560, H = 720, dev = 'mobile' },
}
local STAGE_ROLES = { [TITLEM.ROLE.wall] = true, [TITLEM.ROLE.sky] = true,
  [TITLEM.ROLE.deco] = true, [TITLEM.ROLE.shade] = true,
  [TITLEM.ROLE.bezel] = true, [TITLEM.ROLE.tick] = true }
for _, c in ipairs(CASES) do
  local tag = string.format('%dx%d', math.floor(c.W + 0.5), math.floor(c.H + 0.5))
  local S, cell, gap, pitch, VB = scaledBoard(c.W, c.H, c.dev == 'mobile')
  local nodes, S2 = titleNodes(c.W, c.H, c.dev)
  local board = VB.board { plateColor = 0xFFFFFFFF, cellColor = 0xFFFFFFFF, frameColor = 0xFFFFFFFF }
  -- 十列格心：VB.cellPos 给的已是设备像素（缩放后），距 1 列 = pitch
  local xs = {}
  for col = 0, cfg.COLS - 1 do xs[#xs + 1] = VB.cellPos(col + 1) end
  local cols = {}
  for i = 1, #xs do
    local seen = false
    for j = 1, #cols do if near(cols[j], xs[i], 0.01) then seen = true end end
    if not seen then cols[#cols + 1] = xs[i] end
  end
  ok(#cols == 10, tag .. ' 十列格心', 'cols=' .. #cols)
  local uniform = true
  for i = 2, #cols do if not near(cols[i] - cols[i - 1], pitch, 0.01) then uniform = false end end
  ok(uniform, tag .. ' 十列等距 = PITCH(' .. pitch .. ')', string.format('%.1f..%.1f', cols[1], cols[#cols]))
  -- 展台视窗内沿（从描述节点反推，和 main 用同一份节点）
  local wR = byKey(nodes, 'menuWallR')
  local winR = wR.pos[1] - wR.size[1] / 2
  local winL = -winR
  local cellsHalf = 4.5 * pitch + cell / 2
  local cellsYHalf = 9.5 * pitch + cell / 2
  ok(cellsHalf <= winR - 0.2, tag .. ' 棋盘左右全在视窗内（留边 ' .. string.format('%.2f', winR - cellsHalf) .. 'px）',
    string.format('cellsHalf=%.2f winR=%.2f', cellsHalf, winR))
  local wallT = byKey(nodes, 'menuWallT')
  local winT = wallT.pos[2] - wallT.size[2]/2
  ok(cellsYHalf <= winT, tag .. ' 网格顶底完整可见')
  ok(winR - cellsHalf >= 1.5*S, tag .. ' 两侧描边不压单元格')
  ok(near(winR + winL, 0, 0.6), tag .. ' 视窗左右对称')
  -- 外框/背板对称且覆盖棋盘（设备像素）
  local plate, f1, f2, f3, f4 = byKey(board, 'boardPlate'), byKey(board, 'frame1'),
    byKey(board, 'frame2'), byKey(board, 'frame3'), byKey(board, 'frame4')
  local plateHalf = plate.size[1] / 2
  ok(plate.pos[1] == 0 and near(plateHalf, 10 * pitch / 2 + 3, 0.01), tag .. ' 背板宽 = 10×PITCH+6 且居中',
    string.format('half=%.2f', plateHalf))
  ok(plateHalf >= cellsHalf - 0.6, tag .. ' 背板覆盖棋盘', string.format('plate=%.2f cells=%.2f', plateHalf, cellsHalf))
  ok(near(f1.pos[1] + f2.pos[1], 0, 0.01) and near(f3.pos[2] + f4.pos[2], 0, 0.01), tag .. ' 四外框对称')
  ok(math.abs(f2.pos[1] - (4.5 * pitch + cell / 2 + 1)) <= 0.01, tag .. ' 右外框贴棋盘右缘',
    string.format('f2=%.2f', f2.pos[1]))
  local allowedBezel, allowedWall = 0, 0
  local worstOther, worstKey, worstWall = 0, '', 0
  for _, n in ipairs(nodes) do
    if STAGE_ROLES[n.role] and n.pos and n.size then
      local ox = math.min(n.pos[1] + n.size[1] / 2, cellsHalf) - math.max(n.pos[1] - n.size[1] / 2, -cellsHalf)
      local oy = math.min(n.pos[2] + n.size[2] / 2, cellsYHalf) - math.max(n.pos[2] - n.size[2] / 2, -cellsYHalf)
      if ox > 0 and oy > 0 then
        local area = math.min(ox, oy)
        if n.role == TITLEM.ROLE.wall then
          if area > worstWall then worstWall = area end
        elseif area > worstOther then
          worstOther, worstKey = area, n.key
        end
      end
    end
  end
  ok(worstOther <= allowedBezel + 0.02, tag .. ' 描金边/阴影/云带/装饰重叠 ≤ 理论上界',
    string.format('worst=%.2f %s allowed=%.2f', worstOther, worstKey, allowedBezel))
  ok(worstWall <= allowedWall + 0.02, tag .. ' 墙的覆盖 ≤ 理论上界',
    string.format('wall=%.2f allowed=%.2f', worstWall, allowedWall))
  if math.abs(c.W - 2098.3098144531) < 0.01 then
    ok(worstOther == 0 and worstWall == 0, '设备 2098.31×900 全部展台装饰与格子零重叠',
      string.format('other=%.2f wall=%.2f', worstOther, worstWall))
  end
end

-- ===== H4 标题描述无残留 key / 三态节点数一致 =====+
do
  -- main 的 TITLEV.opts 在 boot 后把 note 置 ''（藏手记）⇒ 默认 99 节点（与日志 menu stage n=99 一致）
  local nodes = titleNodes(1600, 900, 'pc', { note = '', buildTag = 'v6 · test' })
  local seen, dup, badPre = {}, {}, {}
  for i = 1, #nodes do
    local k = tostring(nodes[i].key or '')
    if seen[k] then dup[#dup + 1] = k end
    seen[k] = true
    if k:match('^p2') or k:match('^cell%d+$') or k:match('^frame%d+$') or k:match('^boardPlate$') then
      badPre[#badPre + 1] = k
    end
  end
  ok(#dup == 0, 'H4a 标题 key 唯一', dup[1])
  ok(#badPre == 0, 'H4b 标题描述不含 p2/棋盘格/外框 key（棋盘只能来自 G[1] 的 view_board）', badPre[1])
  local n0 = #nodes
  ok(n0 == 99, 'H4c 标题节点数 99（与 main 日志 menu stage n=99 同值）', 'n=' .. n0)
  local o = { canvas = { cfg.HOME_LAYOUT and 1600 or 1600, 900 }, device = 'pc', stage = { on = true, visible = true } }
  local variants = {
    { name = 'normal' },
    { name = 'hover', hover = 1 },
    { name = 'press', pressed = 2 },
    { name = 'select', active = 3 },
  }
  for _, v in ipairs(variants) do
    local opts = { device = 'pc', stage = { on = true, visible = true }, hover = v.hover, pressed = v.pressed, active = v.active, note = '', buildTag = 'v6 · test' }
    local list = T.title(opts)
    ok(#list == n0, 'H4d 三态节点数一致 ' .. v.name, 'n=' .. #list)
  end
end

print(string.format('\n== home_v14_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
