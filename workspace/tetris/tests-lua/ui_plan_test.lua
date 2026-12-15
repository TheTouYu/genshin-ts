--[[==========================================================================
 tests-lua/ui_plan_test.lua —— 布局层（ui.lua 的 U.plan）的静态判据
 跑法：cd <root> && lua5.3 tests-lua/ui_plan_test.lua

 为什么要有这份（2026-11-17 复盘发现的框架空白）：
   `view_node.lint` 的 L1–L6 全部作用于 **view_* 描述层的节点表**，
   而 `ui.lua` 的 `U.plan`（**对局屏 / 双盘屏的布局**）在 tests-lua 里**零引用**。
   四起真机事故里，#1（双盘横幅位置）恰好就发生在这一层，且当时没有任何判据。

 本测试补的是"布局表的**结构**判据"，不涉及渲染：
   P1 同一屏内控件名唯一（GetChild 按名寻址会歧义）
   P2 **两条文字不得占用同一个矩形**（v6.18 实测：ibotBanner 与 ihint 同为 ty=-452，
      出图是一团花字；这类叠印靠人眼发现太晚）
   P3 文字框高必须 ≥ 1.45×字号+4（引擎判据；不足则**整条一个字都不画**）
   P4 除显式停靠（y=-4000）外，矩形必须落在画布内
   P5 条目必须带完整数值（x/y/w/h），nil 会在 center() 里炸
==========================================================================]]

local ROOT = os.getenv('QxqyUiRoot') or os.getenv('TETRIS_ROOT') or '.'
local function load(p) return assert(loadfile(ROOT .. '/' .. p))() end

local CFG = load('lua/tetris/config.lua')
local UIM = load('lua/tetris/ui.lua')
-- v7.1：判据已上移进框架层（view_node.lintPlan）——本文件只剩"跑矩阵 + 断言零违规"。
-- 两个入口别混：V.lint 查**节点表**（view_* 描述），V.lintPlan 查**布局表**（ui.lua 的 U.plan）。
local VNODE = load('lua/tetris/view_node.lua')
assert(type(VNODE.lintPlan) == 'function', 'view_node.lintPlan 缺失（框架层判据没上移成功）')

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then pass = pass + 1 print('PASS  ' .. name)
  else fail = fail + 1 print('FAIL  ' .. name .. (extra and (' :: ' .. tostring(extra)) or '')) end
end

local PARKED_Y = -4000
local CANVASES = { { 1600, 900, 'pc' }, { 1280, 720, 'mobile' }, { 1280, 960, 'mobile' }, { 1560, 720, 'mobile' } }
local SCREENS = { 'title', 'game', 'settle' }

local totalIssues = { P1 = 0, P2 = 0, P3 = 0, P4 = 0, P5 = 0 }
local samples = {}
-- v6.30 新增（用户：「移动端箭头左右反了」「按钮被画布边缘切掉」）：
-- 触屏槽位（slots）与导航键（nav）**必须整体落在画布内**，且同一行两键不得重叠。
-- lintPlan 只看文字表，槽位从来没被任何判据看过——本轮两起缺陷都落在它身上。
local slotBad, slotWorst = 0, nil
local overlapBad, overlapWorst = 0, nil
local arrowBad, arrowWorst = 0, nil   -- ◀ 必须在 ▶ 左边：统计**违规**数（0 才算过）
local arrowChecked = 0
local colBad, colWorst, colChecked = 0, nil, 0

-- 独立冻结原单机 1280 设计坐标，防止练习/实战一起改错仍互相印证。
local original = {left={-364,60},right={-228,60},hold2={-364,152},rot={-228,152},
  soft={228,60},hard={364,60},hold={228,152},rot2={364,152}}
for _, cv in ipairs({{1280,720,1},{1600,900,1.25},{2400,1080,1.5},{1280,960,1}}) do
  local W,H,s=cv[1],cv[2],cv[3]
  local U=UIM.new { game={},cfg=CFG,widgets={},layers={},canvas=function() return W,H end,
    mobile=function() return true end,device=function() return 'mobile' end,log=function() end }
  local actual={}
  for _, b in ipairs(U.plan('game',false,false).slots) do actual[b.id]=b end
  local slots=CFG.mobileThumbSlots(W,H)
  ok(#slots==8,'原单机八键 '..W..'×'..H)
  for _, b in ipairs(slots) do
    local a, p=actual[b.id],original[b.id]
    ok(a and p and a.x==b.x and a.y==b.y and a.w==b.w and a.h==b.h and a.fs==b.fs
      and b.x==p[1]*s and b.y==p[2]*s-H/2 and b.w==120*s and b.h==72*s,
      '原始坐标与缩放 '..W..'×'..H..' '..b.id)
  end
end

for _, cv in ipairs(CANVASES) do
  local W, H, dev = cv[1], cv[2], cv[3]
  for _, dual in ipairs({ false, true }) do
    -- 双盘只在 game 屏有意义
    for _, screen in ipairs(SCREENS) do
      local useDual = dual and (screen == 'game')
      local U = UIM.new {
        game = {}, cfg = CFG, widgets = {}, layers = {},
        canvas = function() return W, H end,
        mobile = function() return dev == 'mobile' end,
        device = function() return dev end,
        log = function() end,
      }
      local p = U.plan(screen, useDual, false)
      local tag = string.format('%s %dx%d %s', screen, W, H, useDual and 'dual' or 'single')
      -- 槽位在画布内
      for _, b in ipairs(p.slots or {}) do
        local over = math.max(0, math.abs(b.x) + b.w / 2 - W / 2) + math.max(0, math.abs(b.y) + b.h / 2 - H / 2)
        if over > 0.5 then
          slotBad = slotBad + 1
          slotWorst = slotWorst or string.format('%s slot=%s 出画布 %.0fpx (x=%.0f y=%.0f w=%.0f)', tag, tostring(b.id), over, b.x, b.y, b.w)
        end
      end
      -- 同一行两键不得重叠（左右两列）
      local byRow = {}
      for _, b in ipairs(p.slots or {}) do
        local k = math.floor((b.y or 0) / 10)
        byRow[k] = byRow[k] or {}
        table.insert(byRow[k], b)
      end
      for _, row in pairs(byRow) do
        for i = 1, #row do
          for j = i + 1, #row do
            local a, b2 = row[i], row[j]
            local ox = math.min(a.x + a.w / 2, b2.x + b2.w / 2) - math.max(a.x - a.w / 2, b2.x - b2.w / 2)
            if ox > 1 then
              overlapBad = overlapBad + 1
              overlapWorst = overlapWorst or string.format('%s %s∩%s 重叠 %.0fpx', tag, tostring(a.id), tostring(b2.id), ox)
            end
          end
        end
      end
      -- 方向键语义：◀ 必须比 ▶ 更靠左
      local L, R
      for _, b in ipairs(p.slots or {}) do
        if b.id == 'left' then L = b end
        if b.id == 'right' then R = b end
      end
      if L and R then
        arrowChecked = arrowChecked + 1
        if not (R.x > L.x) then
          arrowBad = arrowBad + 1
          arrowWorst = arrowWorst or string.format('%s ◀x=%.0f ▶x=%.0f', tag, L.x, R.x)
        end
      end
      -- S4（v6.33）：拇指簇必须是**一套网格**——同一列的两颗键 x 必须相等。
      -- 真机 2026-11-20 形态：「缓降」留在上一套布局的 +228，而同列「暂存」在 +454。
      -- 这是"布局被应用一半"的现象；plan 层守住它，运行时冷冻（placeBtnNow 跳过）另有用例 U1。
      local col = {}
      for _, b in ipairs(p.slots or {}) do col[b.id] = b end
      local pairs4 = { { 'soft', 'hold' }, { 'hard', 'rot2' }, { 'left', 'hold2' }, { 'right', 'rot' } }
      for _, pr in ipairs(pairs4) do
        local a, b2 = col[pr[1]], col[pr[2]]
        if a and b2 then
          colChecked = colChecked + 1
          if math.abs(a.x - b2.x) > 0.5 then
            colBad = colBad + 1
            colWorst = colWorst or string.format('%s %s.x=%.0f ≠ %s.x=%.0f', tag, pr[1], a.x, pr[2], b2.x)
          end
        end
      end
      local issues = VNODE.lintPlan(p, { canvas = { W, H }, parkedY = PARKED_Y })
      for _, it in ipairs(issues) do
        totalIssues[it.code] = (totalIssues[it.code] or 0) + 1
        samples[it.code] = samples[it.code] or (tag .. ' ' .. tostring(it.key) .. ': ' .. tostring(it.msg))
      end
    end
  end
end

ok(totalIssues.P1 == 0, 'P1 同屏控件名唯一', samples.P1)
ok(totalIssues.P2 == 0, 'P2 两条文字不得占用同一矩形（叠印）', samples.P2)
ok(totalIssues.P3 == 0, 'P3 文字框高 ≥ 1.45×字号+4（否则整条不画）', samples.P3)
ok(totalIssues.P4 == 0, 'P4 未停靠的矩形必须落在画布内', samples.P4)
ok(totalIssues.P5 == 0, 'P5 条目必须带完整数值', samples.P5)

ok(slotBad == 0, 'S1 触屏槽位必须整体落在画布内（v6.30 箭头被边缘切掉的守卫）', slotWorst)
ok(overlapBad == 0, 'S2 同一行两键不得重叠（v6.30 按钮互压的守卫）', overlapWorst)
ok(colBad == 0 and colChecked > 0,
  string.format('S4 拇指簇同列必须同 x（%d 组检查，0 违规）', colChecked), colWorst)
ok(arrowBad == 0 and arrowChecked > 0,
  string.format('S3 ◀ 必须在 ▶ 左边（%d 组检查，0 违规）', arrowChecked), arrowWorst)

-- S5（v6.64，用户 2026-12-01 图一/图二「P1/P2 键位行被挡住、缺技能键」）：
-- 真机 canvas=2013×899 ⇒ viewScale=1.2486 ⇒ CELL=floor(28*S+.5)=35、GAP=floor(2*S+.5)=2
-- ⇒ 板高 20*(35+2)=740、板底 -370；旧写法 rowY=-(H/2-110)=-339.5 落在棋盘**内部**
-- （棋盘格 z 高于 HUD 实例）⇒ 整行被格子吃掉。
-- 判据：(a) 顶边在板底之下 (b) 底边在画布内 (c) 左右不越界、两卡不重叠 (d) 宽度装得下文案。
local readyChecked = 0
local readyWorst = nil
-- 粗估文本宽度：CJK/全角≈1em，ASCII≈0.55em。用来判「卡宽装不装得下」，不依赖任何渲染器。
local function estTextWidth(txt, fs)
  local n, i = 0, 1
  while i <= #txt do
    local b = txt:byte(i)
    local step = 1
    if b >= 0xF0 then step = 4 elseif b >= 0xE0 then step = 3 elseif b >= 0xC0 then step = 2 end
    if step == 1 then n = n + fs * 0.55 else n = n + fs end
    i = i + step
  end
  return n
end
local function checkReady(W, H, modeName)
  local U = UIM.new {
    game = {}, cfg = CFG, widgets = {}, layers = {},
    canvas = function() return W, H end,
    mobile = function() return false end,
    device = function() return 'pc' end,
    mode = function() return modeName or 'pvp' end,
    log = function() end,
  }
  local p = U.plan('game', true, true)
  local s = CFG.viewScale(W, H, false)
  local cell = math.floor(CFG.CELL * s + 0.5)
  local gap = math.floor(CFG.GAP * s + 0.5)
  local boardBottom = -(CFG.ROWS * (cell + gap)) / 2
  local rects = {}
  for _, key in ipairs({ 'keyA', 'keyB' }) do
    local r = p.text and p.text[key]
    readyChecked = readyChecked + 1
    if not r then
      readyWorst = readyWorst or string.format('%dx%d %s 缺失', W, H, key)
    else
      rects[#rects + 1] = r
      local top = r.y + r.h / 2
      local bottom = r.y - r.h / 2
      local left = r.x - r.w / 2
      local right = r.x + r.w / 2
      local tbl = CFG.READY_KEYS and (CFG.READY_KEYS[modeName or 'pvp'] or CFG.READY_KEYS.pvp) or {}
      local msg = tbl[key == 'keyA' and 'p1' or 'p2'] or ''
      local need = estTextWidth(msg, r.fs or 16) + 8
      if top > boardBottom + 0.5 then
        readyWorst = readyWorst or string.format('%dx%d %s 顶边 %.1f 压进棋盘（板底 %.1f）', W, H, key, top, boardBottom)
      elseif bottom < -H / 2 then
        readyWorst = readyWorst or string.format('%dx%d %s 底边 %.1f 出画布', W, H, key, bottom)
      elseif left < -W / 2 or right > W / 2 then
        readyWorst = readyWorst or string.format('%dx%d %s 左右越界（%.0f..%.0f / 画布 %.0f）', W, H, key, left, right, W)
      elseif r.w < need then
        readyWorst = readyWorst or string.format('%dx%d %s 宽 %.0f 装不下文案（估 %.0f）', W, H, key, r.w, need)
      end
    end
  end
  if #rects == 2 then
    local a, b = rects[1], rects[2]
    if a.x + a.w / 2 > b.x - b.w / 2 + 0.5 then
      readyWorst = readyWorst or string.format('%dx%d 两张键位卡重叠（%.0f > %.0f）', W, H, a.x + a.w / 2, b.x - b.w / 2)
    end
  end
end
for _, modeName in ipairs({ 'pvp', 'coop', 'ai-battle' }) do
  for _, cv in ipairs({ { 2013, 899 }, { 1600, 900 }, { 1280, 720 }, { 2560, 1080 }, { 1920, 1080 } }) do
    checkReady(cv[1], cv[2], modeName)
  end
end
ok(readyChecked > 0 and readyWorst == nil,
  string.format('S5 准备屏键位行不压棋盘/不出画布/不重叠/装得下（%d 项检查，pvp/coop/ai 三模式）', readyChecked), readyWorst)

-- T1（v6.64）：准备期键位文案必须带技能键（用户原话「缺少 p1，p2 释放技能的按键」）。
local K = CFG.READY_KEYS or {}
local pvp = K.pvp or {}
ok(type(pvp.p1) == 'string' and pvp.p1:find('Z 技能', 1, true) ~= nil,
  'T1 P1 键位串包含「Z 技能」', pvp.p1)
ok(type(pvp.p2) == 'string' and pvp.p2:find('/ 技能', 1, true) ~= nil,
  'T2 P2 键位串包含「/ 技能」', pvp.p2)

print(string.format('\n== ui_plan_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
