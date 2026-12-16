--[[ ui_spring_test.lua — 胶囊按钮的按压收肩、松手回弹和稳定态。
  不连引擎：假控件的尺寸/位置可读回。美术动作只覆盖既有底胶囊三件，命中区保持矩形。 ]]
local ROOT = os.getenv('QxqyUiRoot') or os.getenv('TETRIS_ROOT') or '.'
local CFG = assert(loadfile(ROOT .. '/lua/tetris/config.lua'))()
local UIM = assert(loadfile(ROOT .. '/lua/tetris/ui.lua'))()
local pass, fail = 0, 0
local function ok(cond, name, detail)
  if cond then pass = pass + 1 print('PASS  ' .. name)
  else fail = fail + 1 print('FAIL  ' .. name .. (detail and (' :: ' .. tostring(detail)) or '')) end
end
local function mk(name)
  local c = { __name = name, __pos = { 0, 0 }, __size = { 0, 0 }, __alive = true }
  function c:SetAnchoredPosition(x, y) self.__pos[1], self.__pos[2] = x, y end
  function c:GetAnchoredPosition()
    if not self.__alive then error('invalid object') end
    return self.__pos[1], self.__pos[2]
  end
  function c:SetSizeDelta(w, h) self.__size[1], self.__size[2] = w, h end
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
    pool = function() return {} end,
    log = function() end, tb = function() return nil end, instHud = function() return nil end,
    instInto = function() return nil end, onSkillArea = function() end, bindCursor = function() end,
    makeHit = function(nm) return mk(nm) end, instCell = function(nm) return mk(nm) end,
    instText = function(nm) local c = mk(nm); c.text = '' return c end,
    instHit = function(nm) return mk(nm) end, mode = function() return 'casual' end,
  }
  local U = UIM.new(spec)
  U.padBuildNow(true)
  return U
end
local function btn(U, id)
  for _, b in ipairs(U.allBtns or {}) do if b.id == id then return b end end
end
local function near(a, b, eps) return math.abs((a or 1e9) - b) <= (eps or 0.001) end

local U = build(1280, 720)
U.apply('game', false, 'casual')
U.sync(0)                       -- 真机先走一帧同步；稳定后用户才触碰按钮
local b = assert(btn(U, 'soft'))
local baseX, baseY = b.x, b.y
local hitX, hitY = b.hit.__pos[1], b.hit.__pos[2]
local hitW, hitH = b.hit.__size[1], b.hit.__size[2]
U.paint(b, 'down')
local body, left, right = b.bg.parts[1], b.bg.parts[2], b.bg.parts[3]
ok(b.spring and b.spring.phase == 'hold', '按下进入保持收肩态')
ok(near(body.__size[1], b.bg.w * 0.965 - b.bg.h * 0.915), '中段收窄，两端不被拉长', body.__size[1])
ok(near(body.__size[2], b.bg.h * 0.915) and near(left.__size[1], body.__size[2]), '高度轻微下压且胶囊圆端等径')
ok(near(body.__pos[2], baseY - 4) and near(b.txt.__pos[2], baseY - 4), '胶囊与文字同步轻移，不重叠')
ok(near(hitX, b.hit.__pos[1]) and near(hitY, b.hit.__pos[2])
  and near(hitW, b.hit.__size[1]) and near(hitH, b.hit.__size[2]), '命中区不随美术件缩放或移动')
ok(near(body.__pos[1] - left.__pos[1], body.__size[1] / 2)
  and near(right.__pos[1] - body.__pos[1], body.__size[1] / 2), '三件仍共线相接，无裂缝')
U.sync(0.2)
ok(near(body.__size[2], b.bg.h * 0.915), '持续按住不会自动弹回或越压越扁')
U.paint(b, 'hover')
ok(b.spring and b.spring.phase == 'release', '松手切到回弹段')
U.sync(0.1)
ok(b.spring and b.spring.phase == 'release', '回弹未到稳定时间仍保留运动')
ok(body.__pos[2] > baseY and body.__size[2] > b.bg.h, '阻尼过冲让胶囊短暂回到基线另一侧')
U.sync(0.07)
ok(b.spring and b.spring.phase == 'release', '0.17s 尚在收尾，不提前截断')
U.sync(0.18)
ok(b.spring == nil, '0.35s 后弹簧结束，不持续占用帧循环')
ok(near(body.__pos[2], baseY) and near(b.txt.__pos[2], baseY) and near(b.icon and b.icon.__pos[2] or baseY, baseY),
  '回稳后底胶囊、文字、图标精确复位', body.__pos[2])
ok(near(body.__size[2], b.bg.h) and near(body.__size[1], b.bg.iw)
  and near(left.__size[1], b.bg.h) and near(right.__size[1], b.bg.h), '回稳后三段尺寸完全还原')

-- 按住时直接切盘/收起，apply 必须清掉未完成的回弹，不能把旧屏的弹簧画到新位置。
U.paint(b, 'down')
U.apply('game', true, 'casual')
local movedX, movedY = b.x, b.y
ok(b.spring == nil and movedX ~= baseX, '切盘立即取消旧回弹并归位到新布局')
ok(near(body.__pos[1], movedX) and near(body.__pos[2], movedY), '新布局的胶囊中心与记录坐标一致')
U.sync(0.4)
ok(near(body.__pos[1], movedX) and near(body.__pos[2], movedY), '已取消的弹簧不会在后续帧复活')

-- 非按下→悬停（正常鼠标经过）不产生额外弹跳；控件失效仍按原口径静默。
U.paint(b, 'hover')
ok(b.spring == nil, '单纯悬停不误触发按下回弹')
b.bg.parts[1].__alive = false
local done, threw = pcall(U.paint, b, 'down')
ok(done and threw == nil and b.dead == true and b.spring == nil, '控件已销毁时安全跳过，不留下孤儿弹簧')

print(string.format('\n== ui_spring_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
