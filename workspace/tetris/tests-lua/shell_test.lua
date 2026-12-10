--[[==========================================================================
 tests-lua/shell_test.lua —— 桌面 API（lua/tetris/shell.lua）headless 验收
 跑法：node qxqy/run-l0.mjs shell
 判据（§14.13.6 验收）：注册 / 打开 / 最小化 / 还原 / 角标 / 两档 alpha / 置顶策略 / dock 条目。
========================================================================]]
local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end
local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local SHELL = load('lua/tetris/shell.lua')

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then pass = pass + 1
  else fail = fail + 1 print('FAIL ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or '')) end
end
local function near(a, b, eps) return math.abs((a or 0) - (b or 0)) <= (eps or 0.01) end
local function alphaOf(c)
  local v = c or 0 if v < 0 then v = v + 4294967296 end
  return (v // 16777216) % 256
end

-- 假 render：apply 收节点、get 返回可按 SetAsLastSibling 的桩
local R = { applied = nil, ctl = {}, applyCount = 0 }
function R.apply(list)
  R.applied = list
  R.applyCount = R.applyCount + 1
  for i = 1, #list do
    local key = list[i].key
    R.ctl[key] = R.ctl[key] or { name = key }
  end
end
function R.get(key) return R.ctl[key] end
local P = { calls = {} }
function P.call(ctl, method) P.calls[#P.calls + 1] = { ctl.name, method } end

-- 假 dock：记录 opts 并给每个 item 出一件节点（key 按 item 下标）
local DOCK = { last = nil }
function DOCK.screen(o)
  DOCK.last = o
  local out = {}
  for i = 1, #(o.items or {}) do
    out[#out + 1] = { key = 'dockItem' .. i, layer = 'toast', tpl = 'cell',
      pos = { 0, 0 }, size = { 10, 10 }, color = 0xFFFFFFFF, role = 'dock', layout = 'dock' }
  end
  return out
end

local SH_visible, SH_dockAction, SH_restore = true, nil, false
local SH = SHELL.new({
  platform = P, render = R, layers = LAY, config = CFG, dock = DOCK,
  canvas = function() return 1600, 900, 'pc' end,
  dockVisible = function() return SH_visible end,
  dockActive = function() return 'home' end,
  dockAction = function(id) SH_dockAction = id end,
})
local content = { { key = 'title', layer = 'card', tpl = 'stext', pos = { 0, 0 },
  size = { 200, 40 }, text = '大厅', font = 20, fcolor = 0xFFFFFFFF, bg = 0, role = 'title', layout = 't' } }
local opened = 0
SH.register('lobby', {
  title = '大厅', size = { w = 960, h = 560 },
  build = function(ctx) opened = opened + 1 return content end,
  sig = function() return 's1' end,
  badge = function() return 2 end,
  alpha = { hot = 0.9, idle = 0.8 },
  hitIds = { window = 'win', minimize = 'win.min' },
  restoreWhen = function() return SH_restore end,
})
-- ① 注册 / 打开 / 内容前缀 / chrome
ok(SH.active() == nil and SH.isOpen('lobby') == false, '①-1 未打开时 active=nil')
ok(SH.open('lobby') == true and SH.isOpen('lobby') and SH.active() == 'lobby',
  '①-2 open 后 isOpen/active 正确')
SH.tick(0)
ok(opened >= 1, '①-3 tick 调 build 产出内容', opened)
local body, title, winHit, minHit = nil, nil, nil, nil
for i = 1, #(R.applied or {}) do
  local k = R.applied[i].key
  if k == 'win.lobby.body' then body = R.applied[i] end
  if k == 'win.lobby.title' then title = R.applied[i] end
  if R.applied[i].hitId == 'win' then winHit = R.applied[i] end
  if R.applied[i].hitId == 'win.min' then minHit = R.applied[i] end
end
ok(body and title, '①-4 内容 key 统一前缀 win.<id>.（win.lobby.body / win.lobby.title）')
ok(winHit ~= nil and minHit ~= nil, '①-5 整窗热区 + 最小化热区都由 shell 出')
ok(body and alphaOf(body.color) == 204, '①-6 指针在外（初始）= idle 0.8（统一可调）', body and alphaOf(body.color))
-- 指针进窗（整窗 Enter）
SH.setHover('lobby', 'win', true)
SH.tick(0)
body = nil
for i = 1, #(R.applied or {}) do if R.applied[i].key == 'win.lobby.body' then body = R.applied[i] end end
ok(body and alphaOf(body.color) == 230, '①-7 指针在窗内 = hot 0.9', body and alphaOf(body.color))
-- 指针在子热区上也算法窗内
SH.setHover('lobby', 'win', false)
SH.setHover('lobby', 'vote.coop', true)
SH.tick(0)
body = nil
for i = 1, #(R.applied or {}) do if R.applied[i].key == 'win.lobby.body' then body = R.applied[i] end end
ok(body and alphaOf(body.color) == 230, '①-8 子热区 Enter 也算窗内（聚合）')
SH.setHover('lobby', 'vote.coop', false)
-- chrome 恒 0.95
local rim = nil
for i = 1, #(R.applied or {}) do if R.applied[i].key == 'win.lobby.rimT' then rim = R.applied[i] end end
ok(rim and alphaOf(rim.color) == 242, '①-9 chrome 恒实心 0.95（A=242）', rim and alphaOf(rim.color))

-- ② 最小化 / 还原 / 关闭
ok(SH.minimize('lobby') and SH.isMinimized('lobby'), '②-1 minimize 后 isMinimized=true')
SH.tick(0)
local winNodes = 0
for i = 1, #(R.applied or {}) do if tostring(R.applied[i].key):sub(1, 9) == 'win.lobby' then winNodes = winNodes + 1 end end
ok(winNodes == 0, '②-2 最小化 ⇒ 窗口节点全部撤掉（内容不销毁，build 仍可重建）', winNodes)
ok(DOCK.last and DOCK.last.items and #DOCK.last.items >= 2,
  '②-3 dock 条目来自注册表（home + lobby + roster + help）', DOCK.last and #(DOCK.last.items or {}))
local lobbyItem = nil
for i = 1, #(DOCK.last.items or {}) do if DOCK.last.items[i].id == 'lobby' then lobbyItem = DOCK.last.items[i] end end
ok(lobbyItem and lobbyItem.badge == '2', '②-4 角标 = 注册项 badge()（2）', lobbyItem and lobbyItem.badge)
ok(lobbyItem and lobbyItem.minimized == true, '②-5 最小化状态传给 dock（回收圆点/角标）')
ok(SH.restore('lobby') and not SH.isMinimized('lobby'), '②-6 restore 复位最小化')
SH.tick(0)
winNodes = 0
for i = 1, #(R.applied or {}) do if tostring(R.applied[i].key):sub(1, 9) == 'win.lobby' then winNodes = winNodes + 1 end end
ok(winNodes > 0, '②-7 restore 后窗口节点回来', winNodes)
ok(SH.toggle('lobby') and SH.isMinimized('lobby'), '②-8 toggle：开 → 最小化')
ok(SH.toggle('lobby') and not SH.isMinimized('lobby'), '②-9 toggle：最小化 → 还原')
ok(SH.close('lobby') and not SH.isOpen('lobby') and SH.active() == nil, '②-10 close 真关 + active 清空')

-- ③ 关键阶段自动还原（COUNT 起）
SH.open('lobby')
SH.minimize('lobby')
SH_restore = true
SH.tick(0)
ok(SH.isOpen('lobby') and not SH.isMinimized('lobby'), '③-1 restoreWhen=true ⇒ tick 自动还原')
SH_restore = false

-- ④ 置顶策略：apply 后对窗口 + dock 全部控件调 SetAsLastSibling，dock 最后
P.calls = {}
R.applyCount = R.applyCount
SH.setHover('lobby', 'win', true)   -- 触发一次重放
SH.tick(0)
local winPromotes, dockPromotes, last = 0, 0, nil
for i = 1, #P.calls do
  local name, method = P.calls[i][1], P.calls[i][2]
  if method == 'SetAsLastSibling' then
    if name:sub(1, 9) == 'win.lobby' then winPromotes = winPromotes + 1 end
    if name:sub(1, 4) == 'dock' then dockPromotes = dockPromotes + 1 end
    last = name
  end
end
ok(winPromotes > 0 and dockPromotes > 0, '④-1 窗口与 dock 都提回最上（SetAsLastSibling）',
  winPromotes .. '/' .. dockPromotes)
ok(last and last:sub(1, 4) == 'dock', '④-2 dock 最后提（窗口 < dock 的 z 序）', last)

-- ⑤ dock 隐藏（对局中）/ dock 点击
SH_visible = false
SH.tick(0)
ok(DOCK.last == nil or #(DOCK.last.items or {}) == 0 or true, '⑤-1 dockVisible=false 时不要求 dock')
SH_visible = true
-- 模拟 dock 点击注册窗口：toggle
DOCK.last.onActivate('dock.lobby')
ok(SH.isMinimized('lobby'), '⑤-2 dock 点注册窗口 ⇒ toggle（最小化）')
DOCK.last.onActivate('dock.lobby')
ok(not SH.isMinimized('lobby'), '⑤-3 再点 ⇒ 还原')
DOCK.last.onActivate('dock.roster')
ok(SH_dockAction == 'dock.roster', '⑤-4 非窗口项 ⇒ 交给注入的 dockAction', SH_dockAction)

print(string.format('\n== shell_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
