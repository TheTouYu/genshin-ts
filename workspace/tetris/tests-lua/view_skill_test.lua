--[[==========================================================================
  tests-lua/view_skill_test.lua —— 纳西妲技能区纯描述（view_skill.lua）的 headless 断言（v6.37）
  跑法：cd /home/h/genshin-ts/workspace/tetris && lua5.3 tests-lua/view_skill_test.lua
  守四件事：① 三态 / 两端之间节点数恒定（render.apply 才能走增量）② lint 0 issue
           ③ 键本体是正圆、三态面色互不相同、热区带五个回调 ④ 读数与几何（刻度数 / 倒计时 / 不压拇指簇）
==========================================================================]]
local layers = dofile('lua/tetris/view_layers.lua')
local kit = dofile('lua/tetris/view_kit.lua').new { layers = layers }
local V = dofile('lua/tetris/view_node.lua').new { layers = layers }
local cfg = dofile('lua/tetris/config.lua')
local copy = dofile('lua/tetris/copy.lua')
local M = dofile('lua/tetris/view_skill.lua')
local S = M.new { config = cfg, layers = layers, kit = kit, copy = copy }

local pass, fail = 0, 0
local function ok(cond, name, detail)
  if cond then pass = pass + 1 print('PASS  ' .. name)
  else fail = fail + 1 print('FAIL  ' .. name .. (detail and ('  <<' .. tostring(detail) .. '>>') or '')) end
  return cond
end
local function get(nodes, key) for i = 1, #nodes do if nodes[i].key == key then return nodes[i] end end end
local function parked(n) return n and n.pos[2] <= -3000 end
local ON = { CursorEnter = function() end, CursorExit = function() end, CursorDown = function() end,
  CursorUp = function() end, CursorClick = function() end }
local function build(dev, canvas, scale, extra)
  canvas = canvas or (dev == 'mobile' and { 1280, 720 } or { 1600, 900 })
  local o = { canvas = canvas, device = dev,
    scale = scale or (dev == 'mobile' and cfg.viewScale and cfg.viewScale(canvas[1], canvas[2], true) or 1) or 1,
    state = 'ready', lv = 1, ui = { hover = false, down = false }, on = ON }
  if extra then for k, v in pairs(extra) do o[k] = v end end
  return S.zone(o)
end

print('== A. 节点数恒定 + lint ==')
local STATES = { 'ready', 'take', 'cd' }
local COUNT = {}
for _, dev in ipairs({ 'pc', 'mobile' }) do
  local n0, bad, lintBad = nil, nil, nil
  for _, st in ipairs(STATES) do
    local nodes = build(dev, nil, nil, { state = st, cdLeft = 9, cdTotal = 18, takeLeft = 5, takeTotal = 10 })
    if not n0 then n0 = #nodes elseif #nodes ~= n0 then bad = st .. ' 节点数 ' .. #nodes .. '≠' .. n0 end
    local iss = V.lint(nodes)
    if #iss > 0 then lintBad = st .. ' ' .. tostring(iss[1].key) .. ':' .. tostring(iss[1].msg) end
  end
  COUNT[dev] = n0
  ok(bad == nil, 'A1 ' .. dev .. ' 三态节点数恒为 ' .. tostring(n0), bad)
  ok(lintBad == nil, 'A2 ' .. dev .. ' 三态 lint 0 issue', lintBad)
end
ok(COUNT.pc and COUNT.mobile and COUNT.pc == COUNT.mobile + 4,
  'A3 PC 比手机多 4 个节点（键位徽标 = 键帽胶囊 3 + 字 1）', tostring(COUNT.pc) .. '/' .. tostring(COUNT.mobile))

print('== B. 键本体：正圆 + 三态面色 + 热区 ==')
do
  local nodes = build('pc')
  local b, l, r = get(nodes, 'skBtnB'), get(nodes, 'skBtnL'), get(nodes, 'skBtnR')
  ok(b.size[1] <= 2 and l.size[1] == l.size[2] and r.size[1] == r.size[2] and l.size[1] == 104
    and l.image.s == 'circle' and r.image.s == 'circle', 'B1 胶囊宽=高 ⇒ 中段 2px + 两个 ⌀104 圆 = 正圆')
  local hit = get(nodes, 'skBtnHit')
  ok(hit and hit.layer == 'touch' and hit.size[1] == 132 and hit.size[2] == 132 and hit.on == ON
    and hit.cursor and #hit.cursor == 5, 'B2 热区在 touch 层、132×132（键 +28 外扩）、五个回调原样挂上')
  for _, st in ipairs(STATES) do
    local c = M.BTN[st]
    ok(c.normal ~= c.hover and c.normal ~= c.press and c.hover ~= c.press,
      'B3 ' .. st .. ' 三态面色互不相同')
  end
  ok(M.mix(M.COLOR.greenL, M.COLOR.bg, 0) == M.COLOR.greenL
    and M.mix(M.COLOR.greenL, M.COLOR.bg, 1) == M.COLOR.bg
    and math.floor(M.mix(M.COLOR.greenL, M.COLOR.bg, 0.5) / 65536) % 256 == 200
    and math.floor(M.mix(M.COLOR.greenL, M.COLOR.bg, 0.5) / 16777216) == 255,
    'B4 mix 是不透明预混（k=0/1 回到两端，k=0.5 取中值 200，alpha 恒 255）')
  -- 悬停抬起 4、按下下沉 2 并换压深色
  local hov = get(build('pc', nil, nil, { ui = { hover = true, down = false } }), 'skBtnB')
  local dwn = get(build('pc', nil, nil, { ui = { hover = true, down = true } }), 'skBtnB')
  ok(hov.pos[2] == -268 and hov.color == M.BTN.ready.hover and dwn.pos[2] == -274
    and dwn.color == M.BTN.ready.press, 'B5 hover：y+4 且升温色；press：y-2 且压深色')
end

print('== C. 三态读数 ==')
do
  local ready = build('pc')
  ok(get(ready, 'skBtnT').text == '' and not parked(get(ready, 'skStar')) and parked(get(ready, 'skTick1'))
    and not parked(get(ready, 'skGlow1')) and get(ready, 'skStatus').text == '所闻遍计 · 就绪'
    and get(ready, 'skBarFill').size[1] == 116 and get(ready, 'skKeyKT').text == 'Z',
    'C1 就绪：星图标在、刻度收起、发光在、状态行「所闻遍计 · 就绪」、状态条满格、徽标 Z')
  local function litCount(nodes, st)
    local litCol = (st == 'take') and M.C(255, 196, 255, 150) or M.C(255, 150, 226, 104)
    local n = 0
    for i = 1, M.TICKS do if get(nodes, 'skTick' .. i).color == litCol then n = n + 1 end end
    return n
  end
  local cd = build('pc', nil, nil, { state = 'cd', cdLeft = 9, cdTotal = 18 })
  local lit = litCount(cd, 'cd')
  ok(get(cd, 'skBtnT').text == '9.0' and lit == 6 and parked(get(cd, 'skStar')) and parked(get(cd, 'skGlow1'))
    and get(cd, 'skStatus').text == '所闻遍计 · 冷却 9.0 秒'
    and math.floor(get(cd, 'skBarFill').size[1] + 0.5) == 58,
    'C2 冷却 9/18：数字 9.0、刻度亮 6 格（已回复一半）、星与发光收起、状态行与状态条同步')
  local take = build('pc', nil, nil, { state = 'take', takeLeft = 5, takeTotal = 10, tierName = '标准' })
  lit = litCount(take, 'take')
  ok(get(take, 'skBtnT').text == '5.0' and lit == 6 and get(take, 'skStatus').text == '标准代打 · 还剩 5.0 秒'
    and get(take, 'skBtnB').color == M.BTN.take.normal,
    'C3 代打 5/10：数字 5.0、刻度亮 6 格（剩余一半）、状态行「标准代打 · 还剩 5.0 秒」')
  local mt = build('mobile', nil, nil, { state = 'take', takeLeft = 5, takeTotal = 10 })
  local mc = build('mobile', nil, nil, { state = 'cd', cdLeft = 9, cdTotal = 18 })
  ok(get(mt, 'skStatus').text == '标准代打 5.0 秒' and get(mc, 'skStatus').text == '冷却 9.0 秒'
    and get(mt, 'skKeyKT') == nil, 'C4 手机文案更短（状态框只有 136 宽）、没有键位徽标')
end

print('== D. 几何：锚在右下角、不压拇指簇、不出画布 ==')
do
  local LY = M.layout('pc', 1600, 900, 1)
  ok(LY.cx == 612 and LY.rowY == -150 and LY.btnY == -272 and LY.d == 104 and LY.badge == true,
    'D1 PC 1600×900：键心 (612,-272) ⌀104、展示行 y=-150')
  LY = M.layout('pc', 2100, 900, 1)
  ok(LY.cx == 862 and LY.btnY == -272, 'D2 PC 2100×900：cx 跟着画布右沿走（862）')
  LY = M.layout('mobile', 1280, 720, 1)
  ok(LY.cx == 520 and LY.btnY == -250 and LY.d == 100 and LY.badge == false and LY.f(13) == 13,
    'D3 手机 1280×720（S=1）：键心 (520,-250) ⌀100、无徽标')
  LY = M.layout('mobile', 2400, 1080, 1.875)
  ok(LY.cx == 975 and LY.d == 187.5 and LY.f(13) == 24, 'D4 手机 2400×1080（S=1.875）：整体放大')
  -- 手机拇指簇（1280×720 实测）：外列 x∈[328,400] + 描边 3、y∈[-336,-172]
  local half = (LY.d / 1.875 + 28) / 2
  ok(520 - half > 403 + 40 and 520 + (100 / 2 + 22) < 640 and -250 - (100 / 2 + 22) > -360,
    'D5 1280×720：热区左缘离拇指簇 ≥40px，发光外缘不出画布')
  for _, dev in ipairs({ 'pc', 'mobile' }) do
    local cv = dev == 'mobile' and { 1280, 720 } or { 1600, 900 }
    local nodes = build(dev, cv)
    local outB = nil
    for i = 1, #nodes do
      local n = nodes[i]
      if not parked(n) and (n.tpl == 'cell' or n.tpl == 'hit') then
        local x, y = n.pos[1], n.pos[2]
        if x - n.size[1] / 2 < -cv[1] / 2 or x + n.size[1] / 2 > cv[1] / 2
          or y - n.size[2] / 2 < -cv[2] / 2 or y + n.size[2] / 2 > cv[2] / 2 then
          outB = tostring(n.key) .. ' (' .. x .. ',' .. y .. ') ' .. n.size[1] .. 'x' .. n.size[2]
        end
      end
    end
    ok(outB == nil, 'D6 ' .. dev .. ' 就绪态所有可见图元 / 热区都在画布内', outB)
  end
end

print('')
print(string.format('== view_skill_test: %d passed, %d failed ==', pass, fail))
if fail > 0 then os.exit(1) end
