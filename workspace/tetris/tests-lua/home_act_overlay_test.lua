--[[==========================================================================
  tests-lua/home_act_overlay_test.lua —— 「移动端回主页点一次之后变长」的回归（v6.51）
  跑法：cd <root> && lua5.3 tests-lua/home_act_overlay_test.lua

  用户形态（2026-11-30）：移动端对局屏，点一次「回主页」（进入二段确认）之后，胶囊变长；
  PC 端正常、没有日志可查。

  根因（v6.51 定案，静态 + 模拟器出图 + 本用例三层）：
    · 移动端 padBuildNow 会建 3 颗**遗留**结算行动键（again/home/detail，208×64），
      自 v6.2 起 plan 的 acts 恒为空 ⇒ 它们只该被 park 到画布外；
    · 旧 applyButtons 把 slots/nav/acts 三组**合并进一张 byId**，同名 id 后写覆盖 ⇒
      act.home 拿到 nav.home 的矩形，被 placeBtn 置 onScreen=true 叠在 116×56 的导航键上；
    · 首按「回主页」只走 main.homeLabel → U.reapply，而旧 reapply 只跑 applyButtons、不跑 parkActs
      ⇒ 叠层从这一刻出现（首按之前是好的），超时/再按都不会消失，直到离开对局屏。
    · PC 不建 actBtns（padBuildNow 提前 return），所以 PC 正常。

  H1 首按（reapply）后，act.home 必须仍在画布外
  H2 reapply 后 nav.home 的胶囊尺寸恒为 NAV_W×NAV_H（不随文案/plan 缩放）
  H3 对局屏 apply 之后 act.home 一开始就在画布外
  H4 reapply 不会把 act.home 摆到 nav.home 的坐标上（分组查询，不再按 id 串位）
  H5 settle 屏（plan.acts 恒空）的结算键同样不许露头
==========================================================================]]
local ROOT = os.getenv('QxqyUiRoot') or os.getenv('TETRIS_ROOT') or '.'
local function load(p) return assert(loadfile(ROOT .. '/' .. p))() end
local CFG = load('lua/tetris/config.lua')
local UIM = load('lua/tetris/ui.lua')

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then pass = pass + 1 print('PASS  ' .. name)
  else fail = fail + 1 print('FAIL  ' .. name .. (extra and (' :: ' .. tostring(extra)) or '')) end
end

local function mk(name)
  local c = { __name = name, __pos = { 0, 0 }, __alive = true }
  function c:SetAnchoredPosition(x, y) self.__pos[1], self.__pos[2] = x, y end
  function c:GetAnchoredPosition()
    if not self.__alive then error('invalid object') end
    return self.__pos[1], self.__pos[2]
  end
  function c:SetSizeDelta() end
  function c:SetImage() end
  function c:SetLocalRotation() end
  return c
end

local function build(W, H)
  local spec = {
    game = setmetatable({}, { __index = function() return function() end end }),
    cfg = CFG,
    widgets = {
      trySet = function(c, k, v) if c and c['Set' .. k] then c['Set' .. k](c, v) end end,
      tryCall = function(c, k, ...) if c and c[k] then return c[k](c, ...) end end,
      addCursor = function() end,
    },
    canvas = function() return W, H end,
    mobile = function() return true end,
    device = function() return 'mobile' end,
    log = function() end,
    tb = function() return nil end,
    instHud = function() return nil end,
    instInto = function() return nil end,
    onSkillArea = function() end,
    bindCursor = function() end,
    makeHit = function(nm) return mk(nm) end,
    instCell = function(nm) return mk(nm) end,
    instText = function(nm) local c = mk(nm); c.text = '' return c end,
    instHit = function(nm) return mk(nm) end,
    mode = function() return 'casual' end,
  }
  local U = UIM.new(spec)
  U.padBuildNow(true)
  return U
end

local function btnOf(U, group, id)
  -- 按**公开分组表**找（navBtns / actBtns），不依赖按钮内部字段 ⇒ 同一份用例对旧实现也有判定力
  local list = (group == 'a') and U.actBtns or ((group == 'n') and U.navBtns or U.btns)
  for _, b in ipairs(list or {}) do
    if b.id == id then return b end
  end
end

local function offscreen(b)
  return b and b.hidden == true and (b.bg.parts[1].__pos[2] or 0) <= -1000
end

-- H1 / H2 / H4 ───────────────────────────────────────────────────────────────
local U = build(2400, 1080)
U.apply('game', false, 'casual')
local actHome = btnOf(U, 'a', 'home')
local navHome = btnOf(U, 'n', 'home')
ok(actHome ~= nil and navHome ~= nil, 'H0 结算 home 与导航 home 都建出来了',
  tostring(actHome) .. '/' .. tostring(navHome))
ok(offscreen(actHome), 'H1a 对局屏 apply 后，结算 home 在画布外',
  actHome and actHome.bg.parts[1].__pos[2])
U.reapply() -- 等价 main.homeLabel 首按「再按一次」
ok(offscreen(actHome), 'H1b reapply（首按改键名）后，结算 home 仍在画布外',
  actHome and actHome.bg.parts[1].__pos[2])
ok(navHome.bg.w == CFG.NUM.PHONE.NAV_W and navHome.bg.h == CFG.NUM.PHONE.NAV_H,
  string.format('H2 导航 home 胶囊恒为 %dx%d（实际 %sx%s）',
    CFG.NUM.PHONE.NAV_W, CFG.NUM.PHONE.NAV_H,
    navHome and navHome.bg.w, navHome and navHome.bg.h))
local differentSlot = (actHome.gx ~= navHome.gx) or (actHome.gy ~= navHome.gy)
ok(differentSlot and actHome.onScreen ~= true,
  'H4 结算 home 不再拿到导航位（分组查询，不按 id 串位）',
  string.format('act=(%s,%s) nav=(%s,%s)', actHome.gx, actHome.gy, navHome.gx, navHome.gy))
ok(navHome.onScreen == true, 'H4b 导航 home 仍在屏上', tostring(navHome.onScreen))

-- H3 ────────────────────────────────────────────────────────────────────────
do
  local U3 = build(2400, 1080)
  U3.apply('game', false, 'casual')
  local a3 = btnOf(U3, 'a', 'home')
  ok(offscreen(a3), 'H3 对局屏初始态，结算 home 已在画布外', a3 and a3.bg.parts[1].__pos[2])
end

-- H5 ────────────────────────────────────────────────────────────────────────
do
  -- v6.2 起结算屏改用 view_settle 自绘胶囊，plan.acts 恒为空 ⇒ 三颗遗留结算键任何屏都该在画布外。
  -- 这里守的是「将来若重新启用 acts，settle 屏必须能正常出现」的另一半：非 settle 屏才收。
  local U5 = build(2400, 1080)
  U5.apply('settle', false, 'casual')
  local a5 = btnOf(U5, 'a', 'home')
  ok(offscreen(a5), 'H5 settle 屏（无 acts）的结算键也不许露头',
    a5 and tostring(a5.bg.parts[1].__pos[2]))
end

print(string.format('\n== home_act_overlay_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
