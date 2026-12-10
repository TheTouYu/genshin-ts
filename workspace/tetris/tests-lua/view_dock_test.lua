--[[==========================================================================
 tests-lua/view_dock_test.lua —— 桌面壳底部 dock（lua/tetris/view_dock.lua）headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs dock
 判据：输出全 PASS、退出码 0。

 设计真源：docs/multiplayer-rules-v1.md §14.13.2（2026-12-11 用户裁决）
   · dock 常驻底部：主页 / 大厅 / 角色 / 说明；「大厅」带角标（房间人数）。
   · 底注文案已移除；导航贴底放在中央棋盘左侧。
   · 大厅窗口最小化「收进底部 dock」⇒ minimized 时大厅项加一个回收圆点。

 本文件钉住：① 四项文案/顺序/单一来源；② 四个热区 hitId 与五事件回调；
 ③ 角标/回收圆点/高亮项；④ 贴底几何与画布内；⑤ 层/role/layout/key 唯一；⑥ 纯模块纪律。
========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end
local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local DOCK = load('lua/tetris/view_dock.lua')

local KITI = VKIT.new { layers = LAY }
local D = DOCK.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY }

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
    print('PASS  ' .. name)
  else
    fail = fail + 1
    print('FAIL  ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or ''))
  end
end
local function near(a, b, eps) return math.abs((a or 0) - (b or 0)) <= (eps or 0.01) end
local function deepCopy(v)
  if type(v) ~= 'table' then return v end
  local o = {}
  for k, x in pairs(v) do o[k] = deepCopy(x) end
  return o
end
local function rect(n)
  local x, y = n.pos[1], n.pos[2]
  local w, h = n.size[1], n.size[2]
  return x - w / 2, y - h / 2, x + w / 2, y + h / 2
end
local function overlap(a, b)
  if not a or not b then return 0 end
  local ax0, ay0, ax1, ay1 = rect(a)
  local bx0, by0, bx1, by1 = rect(b)
  local w = math.min(ax1, bx1) - math.max(ax0, bx0)
  local h = math.min(ay1, by1) - math.max(ay0, by0)
  if w <= 0 or h <= 0 then return 0 end
  return w * h
end
local function hits(nodes)
  local t = {}
  for i = 1, #nodes do if nodes[i].tpl == 'hit' then t[#t + 1] = nodes[i] end end
  return t
end
local function textOf(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i].text end end
end
local function keySet(nodes)
  local seen, dup = {}, 0
  for i = 1, #nodes do
    local k = tostring(nodes[i].key)
    if seen[k] then dup = dup + 1 end
    seen[k] = true
  end
  return dup
end
local cb = { onHover = function() end, onPress = function() end, onActivate = function() end }

local n16 = D.screen({ canvas = { 1600, 900 }, active = 'home', badge = nil, hover = nil,
  press = nil, onHover = cb.onHover, onPress = cb.onPress, onActivate = cb.onActivate })
local n12 = D.screen({ canvas = { 1280, 720 }, active = 'home', badge = nil,
  onHover = cb.onHover, onPress = cb.onPress, onActivate = cb.onActivate })
local nBadge = D.screen({ canvas = { 1600, 900 }, active = 'lobby', badge = '2',
  minimized = true, onHover = cb.onHover, onPress = cb.onPress, onActivate = cb.onActivate })

----------------------------------------------------------------------------
-- ① 四项文案 / 顺序 / 单一来源
----------------------------------------------------------------------------
local cd = CFG.COPY.dock
ok(type(cd) == 'table' and cd.home == '主页' and cd.lobby == '大厅'
  and cd.roster == '角色' and cd.help == '说明',
  '①-1 config.COPY.dock 四项文案落地（主页/大厅/角色/说明）')
local labelBad, labelDetail = 0, ''
for i, id in ipairs({ 'home', 'lobby', 'roster', 'help' }) do
  local got = textOf(n16, 'dockLabel' .. i)
  if got ~= cd[id] then labelBad = labelBad + 1 labelDetail = tostring(got) end
end
ok(labelBad == 0, '①-2 四项顺序 = 主页/大厅/角色/说明，文案逐字来自 config.COPY.dock', labelDetail)
local cfg2 = deepCopy(CFG)
cfg2.COPY.dock.lobby = 'LBY|cfg'
local D2 = DOCK.new { config = cfg2, layers = LAY, kit = KITI, copy = cfg2.COPY }
local n2 = D2.screen({ canvas = { 1600, 900 }, active = 'home' })
ok(textOf(n2, 'dockLabel2') == 'LBY|cfg',
  '①-3 改 config 文案 ⇒ dock 输出跟着变（不是模块内硬编码）', textOf(n2, 'dockLabel2'))
local hintN = 0
for i = 1, #n16 do if tostring(n16[i].key):match('^dockHint') then hintN = hintN + 1 end end
ok(hintN == 0, '①-4 底注文案已删除（用户 2026-12-11：不需要这行，dock 不再画 dockHint*）', hintN)

----------------------------------------------------------------------------
-- ② 四个热区：hitId / 五事件 / 几何
----------------------------------------------------------------------------
local hs = hits(n16)
ok(#hs == 4, '②-1 dock 有 4 个热区（主页/大厅/角色/说明）', #hs)
local idBad, cursorBad = 0, 0
local want = { 'dock.home', 'dock.lobby', 'dock.roster', 'dock.help' }
for i = 1, #hs do
  if hs[i].hitId ~= want[i] then idBad = idBad + 1 end
  if not (hs[i].cursor and #hs[i].cursor == 5 and hs[i].container == true) then cursorBad = cursorBad + 1 end
end
ok(idBad == 0, '②-2 hitId 顺序 = dock.home/lobby/roster/help（scr_lobby 分发同一词表）', idBad)
ok(cursorBad == 0, '②-3 每个热区 5 个光标事件 + container=true（几何判据豁免通道）', cursorBad)
local bar = nil
for i = 1, #n16 do if n16[i].key == 'dockBarB' then bar = n16[i] end end
local barX0, barX1 = nil, nil
if bar then
  -- 底条 = 中段矩形 + 两端整圆 ⇒ 总宽 = body + barH
  local full = bar.size[1] + bar.size[2]
  barX0, barX1 = bar.pos[1] - full / 2, bar.pos[1] + full / 2
end
local outBad = 0
for i = 1, #hs do
  local x0, _, x1 = rect(hs[i])
  if not barX0 or x0 < barX0 - 0.01 or x1 > barX1 + 0.01 then outBad = outBad + 1 end
end
ok(outBad == 0, '②-4 四个热区水平都落在 dock 条内', outBad)
local overlaps = 0
for i = 1, #hs do
  for j = i + 1, #hs do if overlap(hs[i], hs[j]) > 0 then overlaps = overlaps + 1 end end
end
ok(overlaps == 0, '②-5 四个热区两两零重叠（点哪个就是哪个）', overlaps)
ok(#DOCK.ITEMS == 4 and DOCK.ITEMS[1] == 'home' and DOCK.ITEMS[4] == 'help',
  '②-6 M.ITEMS 顺序也是主页→说明（单源）')

----------------------------------------------------------------------------
-- ③ 角标 / 回收圆点 / 高亮项
----------------------------------------------------------------------------
local badgeT = textOf(nBadge, 'dockBadgeT2')
local badgeDot = 0
for i = 1, #nBadge do
  if nBadge[i].key == 'dockBadge2' then badgeDot = badgeDot + 1 end
end
ok(badgeT == '2' and badgeDot == 1,
  '③-1 房间态角标 = 大厅项右上数字（badge=2 ⇒ 画「2」+ 一枚圆底）',
  tostring(badgeT) .. '/' .. tostring(badgeDot))
local noBadge = 0
for i = 1, #n16 do
  if tostring(n16[i].key):match('^dockBadge') then noBadge = noBadge + 1 end
end
ok(noBadge == 0, '③-2 badge=nil ⇒ 不画角标（单机/未知不编造人数）', noBadge)
local restore = 0
for i = 1, #nBadge do if tostring(nBadge[i].key):match('^dockRestore') then restore = restore + 1 end end
local restore16 = 0
for i = 1, #n16 do if tostring(n16[i].key):match('^dockRestore') then restore16 = restore16 + 1 end end
ok(restore == 1 and restore16 == 0,
  '③-3 大厅窗口最小化 ⇒ 大厅项出现回收圆点（dockRestore）；展开态没有',
  tostring(restore) .. '/' .. tostring(restore16))
local item2Badge = nil
for i = 1, #nBadge do if nBadge[i].key == 'dockItem2B' then item2Badge = nBadge[i] end end
local item2Home = nil
for i = 1, #n16 do if n16[i].key == 'dockItem2B' then item2Home = n16[i] end end
local item1 = nil
for i = 1, #n16 do if n16[i].key == 'dockItem1B' then item1 = n16[i] end end
ok(item2Badge and item2Home and item1 and item2Badge.color ~= item2Home.color
  and item2Home.color ~= item1.color,
  '③-4 高亮项换填充色：大厅活跃时大厅项 ≠ 未活跃时；活跃项 ≠ 主页项')

----------------------------------------------------------------------------
-- ④ 贴底几何与画布内（两种画布）
----------------------------------------------------------------------------
local function barOf(nodes)
  local b
  for i = 1, #nodes do if nodes[i].key == 'dockBarB' then b = nodes[i] end end
  return b
end
local b16, b12 = barOf(n16), barOf(n12)
ok(b16 and near(b16.pos[2] - b16.size[2] / 2, -450 + DOCK.BAR.BOTTOM * 1.25, 0.7),
  '④-1 1600×900：dock 底边贴近画布下沿（bar 底 = -H/2 + BOTTOM×k，BOTTOM 现算）',
  tostring(b16 and (b16.pos[2] - b16.size[2] / 2)))
ok(b16 and b12 and near((b16.size[1] + b16.size[2]) / (b12.size[1] + b12.size[2]), 1.25, 0.01),
  '④-2 尺寸随 k 缩放（1600×900/1280×720 ≈ 1.25）',
  tostring(b16 and b16.size[1]) .. '/' .. tostring(b12 and b12.size[1]))
local belowBad = 0
for i = 1, #n16 do
  local x0, y0, x1, y1 = rect(n16[i])
  if y0 < -450 - 0.01 or x0 < -800 - 0.01 or x1 > 800 + 0.01 then belowBad = belowBad + 1 end
end
ok(belowBad == 0, '④-3 所有节点在画布内（不越界、不贴地被裁）', belowBad)
local anyAbove = 0
for i = 1, #n16 do
  if n16[i].layer == 'toast' and b16 and n16[i].pos[2] > b16.pos[2] + b16.size[2] / 2 then
    anyAbove = anyAbove + 1
  end
end
ok(anyAbove == 0, '④-4 dock 条上方没有额外文案件（底注已删）', anyAbove)

----------------------------------------------------------------------------
-- ⑤ 结构契约：层 / role / layout / key
----------------------------------------------------------------------------
local layerNames, roles = {}, {}
for k in pairs(LAY.L) do layerNames[k] = true end
for _, v in pairs(DOCK.ROLE) do roles[v] = true end
local badLayer, badRole, badLayout = 0, 0, 0
for i = 1, #n16 do
  local n = n16[i]
  if not layerNames[n.layer or ''] then badLayer = badLayer + 1 end
  if not roles[n.role] then badRole = badRole + 1 end
  if type(n.layout) ~= 'string' or n.layout == '' then badLayout = badLayout + 1 end
end
ok(badLayer == 0 and badRole == 0 and badLayout == 0,
  '⑤-1 每个节点层名来自 view_layers / role 来自 M.ROLE / layout 非空',
  badLayer .. '/' .. badRole .. '/' .. badLayout)
ok(keySet(n16) == 0 and keySet(nBadge) == 0, '⑤-2 单屏 key 唯一（render 按 key 增量协调）')
ok(D.order('toast') == LAY.order('toast') and D.order('modal') == LAY.order('modal')
  and D.order() == LAY.order('toast'),
  '⑤-3 order() 把层名换成 view_layers 的层号（toast=80 / modal=90）')
local item2 = nil
for i = 1, #n16 do if n16[i].key == 'dockItem2B' then item2 = n16[i] end end
ok(item2 and item2.layer == 'toast' and item2.image and item2.image.s == 'circle',
  '⑤-4 大厅按钮是圆角胶囊（单件 ellipse，不额外吃节点）')

----------------------------------------------------------------------------
-- ⑥ 纯模块纪律（assemble/出图脚本的 A2–A3 判据 + 模块边界）
----------------------------------------------------------------------------
-- 真实棋盘宽由 config.PITCH 推导，避免仅比较两份相同的布局常量。
local boardHalf = (CFG.COLS * CFG.PITCH + 6) / 2
local geometryBad = 0
for _, cv in ipairs({ {1280,720}, {1600,900}, {2400,1080}, {3080,900} }) do
  local k = CFG.viewScale(cv[1], cv[2])
  for count = 3, 6 do
    local items = {}
    for i = 1, count do items[i] = { id = 'item' .. i, label = '入口' } end
    local nodes = D.screen { canvas = cv, items = items }
    for _, n in ipairs(nodes) do
      local x0, y0, x1 = rect(n)
      if x0 < -cv[1] / 2 or y0 < -cv[2] / 2 or x1 > -boardHalf * k then
        geometryBad = geometryBad + 1
      end
    end
  end
end
ok(geometryBad == 0, '⑦ 多画布 × 3–6 入口：dock 在画布内且与中央棋盘分离', geometryBad)

local src = assert(io.open(ROOT .. '/lua/tetris/view_dock.lua', 'r')):read('a')
ok(src:find('return%s+M%s*$') ~= nil, '⑥-1 模块以 return M 结尾（assemble.mjs A2）')
ok(src:find('require%s*%(') == nil, '⑥-2 模块里没有 require(（纯描述）')
ok(src:find('[^%w_]print%s*%(') == nil, '⑥-3 模块里没有 print(')
ok(src:find('game%.[A-Za-z_]') == nil, '⑥-4 模块里没有 game.* 调用')
ok(src:find('M%.new%s*=') ~= nil and src:find('S%.screen%s*=') ~= nil,
  '⑥-5 对外只有 M.new + S.screen（与 view_lobby 同形）')

print(string.format('\n== view_dock_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
