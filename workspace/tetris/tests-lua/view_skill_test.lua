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
  ok(get(ready, 'skBtnT').text == '' and not parked(get(ready, 'skEmb1')) and parked(get(ready, 'skRingFill'))
    and not parked(get(ready, 'skGlow1')) and get(ready, 'skStatus').text == '所闻遍计 · 就绪'
    and get(ready, 'skBarFill').size[1] == 116 and get(ready, 'skKeyKT').text == 'Z',
    'C1 就绪：徽记在、外圈环收起、发光在、状态行「所闻遍计 · 就绪」、状态条满格、徽标 Z')
  -- v6.56：外圈不再拼圆点，改用官方 SetFillRadial360 —— 断言直接读节点的 fill.amount
  local function fillOf(nodes, key)
    local n = get(nodes, key)
    return (n and n.fill and n.fill.amount) or -1
  end
  local cd = build('pc', nil, nil, { state = 'cd', cdLeft = 9, cdTotal = 18 })
  ok(get(cd, 'skBtnT').text == '9.0' and math.abs(fillOf(cd, 'skRingFill') - 0.5) < 0.01
    and not parked(get(cd, 'skDisc')) and parked(get(cd, 'skEmb1')) and parked(get(cd, 'skGlow1'))
    and get(cd, 'skStatus').text == '所闻遍计 · 冷却 9.0 秒'
    and math.floor(get(cd, 'skBarFill').size[1] + 0.5) == 58,
    'C2 冷却 9/18：数字 9.0、圆环填充 50%、暗盘在、徽记与发光收起、状态行与状态条同步')
  local take = build('pc', nil, nil, { state = 'take', takeLeft = 5, takeTotal = 10, tierName = '标准' })
  ok(get(take, 'skBtnT').text == '5.0' and math.abs(fillOf(take, 'skRingFill') - 0.5) < 0.01
    and get(take, 'skStatus').text == '标准代打 · 还剩 5.0 秒'
    and get(take, 'skBtnB').color == M.BTN.take.normal,
    'C3 代打 5/10：数字 5.0、圆环填充 50%（剩余时间）、状态行「标准代打 · 还剩 5.0 秒」')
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

print('== E. v6.38 按布局定位：PC 双盘左/右席位、手机双盘中缝 ==')
do
  local LYL = M.layout('pc', 1600, 900, 1, 'left')
  ok(LYL.cx == -718 and LYL.rowX == -578 and LYL.rowY == -290 and LYL.btnY == -300 and LYL.d == 88
    and LYL.badge == false and LYL.compact == true and LYL.side == 'left',
    'E1 PC 双盘左席位：键心 (-718,-300) ⌀88 贴左外沿，展示行中心 (-578,-290) 在键右侧（side），无徽标')
  local LYR = M.layout('pc', 1600, 900, 1, 'right')
  ok(LYR.cx == 718 and LYR.rowX == 578 and LYR.btnY == -300 and LYR.side == 'right', 'E2 PC 双盘右席位：镜像 (718,-300)，展示行在键左侧')
  -- 侧栏纵向净空（PC 1600×900 双盘实测）：左栏暂存预览方块底 y≈-210，右栏战况末行底 y≈-190；底部横幅顶 y≈-398
  local BL = M.bounds(LYL)
  local BR = M.bounds(LYR)
  ok(BL.y2 >= -398 and BL.y1 <= -215 and BR.y2 >= -398 and BR.y1 <= -195,
    'E2a 双盘技能区落在侧栏底部空带里：左 ' .. math.floor(BL.y2) .. '..' .. math.floor(BL.y1)
    .. '，右 ' .. math.floor(BR.y2) .. '..' .. math.floor(BR.y1))
  ok(BL.x1 >= -800 and BL.x2 <= -486 and BR.x1 >= 486 and BR.x2 <= 800,
    'E2b 左右栏各 314 宽（盘沿 ±486 到画布边 ±800）：技能区不出侧栏')
  local LYM = M.layout('mobile', 1280, 720, 1, 'mid')
  ok(LYM.cx == 0 and LYM.d == 88 and LYM.compact == true and LYM.badge == false,
    'E3 手机双盘：键心 x=0 ⌀88、紧凑展示行、无徽标')
  local LYM2 = M.layout('mobile', 2400, 1080, 1.5, 'mid')
  ok(LYM2.d == 132 and LYM2.btnY == -232 * 1.5, 'E4 手机 2400×1080：中缝位置随 S=1.5 放大')
  -- 中缝净空（1280×720 双盘）：两盘内沿在 x=±86（盘心 ±236、半宽 150）；底部横幅上沿 y=-306
  local B = M.bounds(LYM)
  ok(B.x1 >= -86 and B.x2 <= 86, 'E5 中缝布局的外接矩形不压到两块盘', B.x1 .. '..' .. B.x2)
  ok(B.y2 >= -306, 'E6 键底（含发光）不压到底部横幅（y ≥ -306）', B.y2)
  -- 节点数：中缝布局与常规手机布局相同（同一席位换布局时 render 走增量，不销毁重建）
  local nm = build('mobile', nil, nil, { place = 'mid' })
  local ns = build('mobile')
  ok(#nm == #ns and parked(get(nm, 'skBarTrack')) and parked(get(nm, 'skBarFill')),
    'E7 中缝布局节点数不变（' .. #nm .. '），状态条挪出画布')
  local iss = V.lint(nm)
  ok(#iss == 0, 'E8 中缝布局 lint 0 issue', iss[1] and (iss[1].key .. ':' .. iss[1].msg))
  local hit = get(nm, 'skBtnHit')
  ok(hit and hit.pos[1] == 0 and hit.size[1] == 116, 'E9 中缝热区居中、116 宽（88 + 28）')
  -- 反例守卫（2026-11-28 真机反馈的根因）：单盘键位的热区 [456,584] 落在双盘右簇 [392,632] 里
  --   （右簇 phone.hard px=1155 ⇒ 设计 x=515，宽 114）⇒ 手机双盘必须换位置，不能沿用 single
  local LYS = M.layout('mobile', 1280, 720, 1)
  local hitL, hitR = LYS.cx - (LYS.d + 28) / 2, LYS.cx + (LYS.d + 28) / 2
  ok(hitL < 632 and hitR > 392, 'E10 （反例）单盘热区 [' .. hitL .. ',' .. hitR .. '] 与双盘右簇 [392,632] 相交')
end

print('== F. v6.38 升级提示（状态行直接写新数值）==')
do
  local up = build('pc', nil, nil, { state = 'cd', cdLeft = 9, cdTotal = 18, lv = 4,
    lvUp = { lv = 4, dur = 10.44, cd = 18, kind = 'ai' } })
  ok(get(up, 'skStatus').text == '升级 Lv4 · 代打 AI 更强' and not parked(get(up, 'skGlow1'))
    and get(up, 'skLvKT').text == 'Lv4', 'F1 升级提示：AI 档位提升写进状态行、冷却态下发光也亮、等级胶囊已换新')
  ok(get(build('pc', nil, nil, { state = 'ready', lv = 7, lvUp = { lv = 7, kind = 'lv' } }), 'skStatus').text == '升级 Lv7',
    'F1b 没有档位变化的那级只报等级（冷却用户定死不动，不报冷却）')
  local up2 = build('pc', nil, nil, { state = 'ready', lv = 3, lvUp = { lv = 3, dur = 15, cd = 17, kind = 'dur' } })
  ok(get(up2, 'skStatus').text == '升级 Lv3 · 代打 15 秒', 'F2 升档的那一级报代打时长')
  local upm = build('mobile', nil, nil, { place = 'mid', state = 'ready', lv = 5,
    lvUp = { lv = 5, dur = 20, cd = 16, kind = 'dur' } })
  ok(get(upm, 'skStatus').text == 'Lv5 · 代打 20 秒', 'F3 手机文案更短')
  -- side（PC 双盘）：胶囊显示键位、等级进状态行；头像与状态条不出；文字宽度都在 136 的框里
  local sdL = build('pc', nil, nil, { place = 'left', keyLabel = 'Z' })
  local sdR = build('pc', nil, nil, { place = 'right', keyLabel = '/', state = 'take', takeLeft = 9.5, takeTotal = 10.5 })
  ok(get(sdL, 'skLvKT').text == 'Z' and get(sdL, 'skStatus').text == 'Lv1 · 就绪'
    and parked(get(sdL, 'skAvaDisc')) and parked(get(sdL, 'skBarTrack')) and get(sdL, 'skKeyKT') == nil,
    'F4 PC 双盘左席位：胶囊 = 键位 Z、状态行「Lv1 · 就绪」、头像与状态条不出、无徽标')
  ok(get(sdR, 'skLvKT').text == '/' and get(sdR, 'skStatus').text == 'Lv1 · 代打 9.5 秒',
    'F5 PC 双盘右席位：胶囊 = 键位 /、状态行「Lv1 · 代打 9.5 秒」')
  ok(get(sdR, 'skStatus').pos[1] < get(sdR, 'skBtnB').pos[1] and get(sdL, 'skStatus').pos[1] > get(sdL, 'skBtnB').pos[1],
    'F6 展示行在键的内侧（左席位在键右、右席位在键左）')
  local issS = V.lint(sdL)
  local issS2 = V.lint(sdR)
  ok(#issS == 0 and #issS2 == 0, 'F7 side 布局两种状态 lint 0 issue',
    (issS[1] or issS2[1]) and ((issS[1] or issS2[1]).key .. ':' .. (issS[1] or issS2[1]).msg))
end

print('== G. v6.48 用时胶囊已删除 + v6.45 全局结算键（S.settleBtn）==')
do
  ok(S.time == nil and S.timeLayout == nil,
    'G1 局内「进关 0:07」胶囊已整个删除（用户 2026-11-29：结算键已经报「剩 m:ss」，这颗是多出来的）')
  ok(M.fmtClock(0) == '0:00' and M.fmtClock(119.6) == '2:00' and M.fmtClock(3725) == '62:05',
    'G4 fmtClock 四舍五入到秒（结算键文案仍在用）')
  -- ===== G10+ 全局结算键 =====
  local function sb(extra)
    local o = { canvas = { 1600, 900 }, device = 'pc', anchor = { x = 706, y = 300 }, state = 'wait',
      playT = 20, minT = 60, ui = { hover = false, down = false }, on = ON }
    if extra then for k, v in pairs(extra) do o[k] = v end end
    return S.settleBtn(o)
  end
  local s1 = sb()
  ok(get(s1, 'sbBtnT').text == '结算 · 剩 0:40', 'G10 wait 文案直接报剩余秒数')
  ok(get(s1, 'sbBtnT').layer == 'touch' and get(s1, 'sbBtnHit').layer == 'toast',
    'G11 键体在 touch(70)（高于 panel/card，说明页与结算卡盖不住）、热区在 toast(80)（压住键体才点得到）')
  ok(get(sb({ state = 'ready' }), 'sbBtnT').text == '结算 · 可结算'
    and get(sb({ state = 'armed' }), 'sbBtnT').text == '再点一次 · 结算'
    and get(sb({ state = 'early', playT = 23 }), 'sbBtnT').text == '还剩 0:37',
    'G12 ready / armed / early 三态文案')
  local sbBad = nil
  for _, st in ipairs({ 'wait', 'ready', 'armed', 'early' }) do
    local n = sb({ state = st })
    if #n ~= 5 and not sbBad then sbBad = st .. ' 节点数 ' .. #n end
    local iss = V.lint(n)
    if #iss > 0 and not sbBad then sbBad = st .. ' lint ' .. iss[1].key .. ':' .. iss[1].msg end
  end
  ok(sbBad == nil, 'G13 结算键四态节点数恒定、lint 0 issue', sbBad)
  local sm = sb({ device = 'mobile', scale = 1.5 })
  ok(get(sm, 'sbBtnHit').size[1] == 270 and get(sm, 'sbBtnHit').size[2] == 66
    and get(sm, 'sbBtnT').font == 23, 'G14 手机 S=1.5：热区 270×66、字号 15→23')
  ok(math.abs(M.TIME.minT - 60) < 0.001 and math.abs(M.SETTLE_KEY.w - 170) < 0.001,
    'G15 默认闸门 = 60 秒（v6.45），键宽 170 常量化')
end

print('== H. v6.57 充能态：能量水位三态可见 + 外环走剩余时间（用户 2026-11-30 反馈①）==')
do
  local function fillOf(nodes, key)
    local n = get(nodes, key)
    return (n and n.fill and n.fill.amount) or -1
  end
  local function indexOf(nodes, key)
    for i = 1, #nodes do if nodes[i].key == key then return i end end
    return -1
  end
  local function chg(extra)
    local o = { charge = true, energy = 40, energyMax = 100 }
    if extra then for k, v in pairs(extra) do o[k] = v end end
    return build('pc', nil, nil, o)
  end
  local r = chg()
  ok(math.abs(fillOf(r, 'skRingFill') - 0.4) < 0.01 and math.abs(fillOf(r, 'skWater') - 0.4) < 0.01
    and not parked(get(r, 'skWater')) and get(r, 'skStatus').text:find('蓄能 40%%') ~= nil,
    'H1 蓄能 40%%：外环与水位同取 0.4、水位可见、状态行报 40%%')
  -- v6.58（用户 2026-11-30 夜间）：倒计时态 = 满能量外观 + 透明度调低 + 额外倒计时；
  -- 能量水位/闪光/外环仍按能量比例，和就绪态同一套。外环不再走剩余时间。
  local t = chg { state = 'take', takeLeft = 5, takeTotal = 10, tierName = '标准' }
  ok(math.abs(fillOf(t, 'skRingFill') - 0.4) < 0.01 and math.abs(fillOf(t, 'skWater') - 0.4) < 0.01
    and not parked(get(t, 'skWater')) and not parked(get(t, 'skWaterTop'))
    and get(t, 'skBtnT').text == '5.0',
    'H2 代打 5/10 且蓄能 40%%：外环与水位都按能量 0.4、数字 5.0')
  ok(indexOf(t, 'skWater') < indexOf(t, 'skBtnB') and indexOf(t, 'skWaterTop') < indexOf(t, 'skBtnB'),
    'H3 水位画在按钮之前（按钮文字在水位之上，满能量时不盖倒计时）')
  ok(get(t, 'skWater').color ~= get(t, 'skDisc').color, 'H4 代打态水位色与盘面色可区分（水涨看得见）')
  local c = chg { state = 'cd', cdLeft = 9, cdTotal = 18 }
  ok(math.abs(fillOf(c, 'skRingFill') - 0.4) < 0.01 and math.abs(fillOf(c, 'skWater') - 0.4) < 0.01
    and get(c, 'skStatus').text:find('蓄能 40%%') ~= nil, 'H5 冷却 9/18：外环与水位都按能量 0.4')
  local cf = chg { state = 'cd', cdLeft = 9, cdTotal = 18, energy = 100 }
  ok(get(cf, 'skStatus').text:find('可释放') == nil and get(cf, 'skStatus').text:find('已满') ~= nil
    and math.abs(fillOf(cf, 'skRingFill') - 1) < 0.01,
    'H6 冷却中满能量：环按能量满圈、文案不报「可释放」而是冷却+已满（不能施放就别装成就绪）')
  local rt = chg { state = 'take', takeLeft = 5, takeTotal = 10 }
  local rf = get(rt, 'skRingFill')
  ok(get(rt, 'skRingTrack').color ~= rf.color
    and math.floor(rf.color / 65536) % 256 == 92 and math.floor(rf.color / 256) % 256 == 196
    and math.floor(rf.color) % 256 == 112 and math.floor(rf.color / 16777216) % 256 < 255,
    'H7 充能态圆环用能量色（RGB 与就绪同一套）、透明度调低、轨道色独立', tostring(rf.color))
  -- 倒计时外观：满能量盘面色 + 低透明度；数字比就绪徽记小
  local alpha = function(col) return math.floor(col / 16777216) % 256 end
  local red = function(col) return math.floor(col / 65536) % 256 end
  local grn = function(col) return math.floor(col / 256) % 256 end
  local blu = function(col) return math.floor(col) % 256 end
  local d = get(t, 'skDisc')
  ok(alpha(d.color) < 255 and red(d.color) == 103 and grn(d.color) == 210 and blu(d.color) == 59,
    'H8 代打盘面 = 满能量色 (103,210,59) 但透明度调低', tostring(d.color))
  ok(alpha(get(t, 'skWater').color) < 255, 'H9 代打水位同样半透明（跟盘面同一层调暗）')
  ok(get(t, 'skBtnT').font >= 22 and get(t, 'skBtnT').font <= 32,
    'H10 中间倒计时数字变小（22~32，不再 36）', tostring(get(t, 'skBtnT').font))
end

print('')
print(string.format('== view_skill_test: %d passed, %d failed ==', pass, fail))
if fail > 0 then os.exit(1) end
