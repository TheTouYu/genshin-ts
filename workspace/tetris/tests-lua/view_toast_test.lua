--[[==========================================================================
  tests-lua/view_toast_test.lua —— 成就通知卡（view_toast.lua）的 headless 断言（v6.49）
  跑法：node scripts/py.mjs workspace/tetris/tests-lua/run_l0_win.py --only view_toast
  守五件事：
    ① 节点数恒定（11 个：圆角卡 7 + 强调条 1 + 三行字 3）——入场/停留/退场/不同稀有度/不同条目之间都不能变，
       否则 render.apply 会销毁重建，动效会闪；
    ② lint 0 issue（层名、位置、尺寸都在合法面内）；
    ③ 文案来自 copy.M.ACH（名称/稀有度标签/极致标题），未知 id 也要出卡而不是空卡；
    ④ 动效时间轴：in 0.25 → hold 2.2 → out 0.35 → gap 0.3 → next；位移在入场时为正（从上方压下来）；
    ⑤ 手机宽度 = min(560, 画布宽×76%)，卡片整块在画布内。
=========================================================================]]
local layers = dofile('lua/tetris/view_layers.lua')
local kit = dofile('lua/tetris/view_kit.lua').new { layers = layers }
local V = dofile('lua/tetris/view_node.lua').new { layers = layers }
local copy = dofile('lua/tetris/copy.lua')
local M = dofile('lua/tetris/view_toast.lua')
local S = M.new { kit = kit, layers = layers, copy = copy }

local pass, fail = 0, 0
local function ok(cond, name, detail)
  if cond then pass = pass + 1 print('PASS  ' .. name)
  else fail = fail + 1 print('FAIL  ' .. name .. (detail and ('  <<' .. tostring(detail) .. '>>') or '')) end
  return cond
end
local function get(nodes, key) for i = 1, #nodes do if nodes[i].key == key then return nodes[i] end end end
local function build(dev, canvas, scale, extra)
  canvas = canvas or (dev == 'mobile' and { 1280, 720 } or { 1600, 900 })
  local o = { canvas = canvas, device = dev,
    scale = scale or ((dev == 'mobile' and kit and M and 1) or 1),
    id = 2, phase = 'hold', t = 1.0, queue = 0 }
  if extra then for k, v in pairs(extra) do o[k] = v end end
  return S.toast(o)
end

print('== A. 节点数恒定 + lint ==')
local PHASES = { 'in', 'hold', 'out' }
local IDS = { 1, 2, 3, 4, 5, 6, 99 }     -- 99 = 未知序号（也要出卡）
for _, dev in ipairs({ 'pc', 'mobile' }) do
  local n0, bad, lintBad = nil, nil, nil
  for _, ph in ipairs(PHASES) do
    for _, id in ipairs(IDS) do
      local nodes = build(dev, nil, nil, { phase = ph, t = 0.1, id = id })
      if not n0 then n0 = #nodes elseif #nodes ~= n0 then bad = ph .. '/id' .. id .. ' 节点数 ' .. #nodes .. '≠' .. n0 end
      local iss = V.lint(nodes)
      if #iss > 0 then lintBad = ph .. '/id' .. id .. ' ' .. tostring(iss[1].key) .. ':' .. tostring(iss[1].msg) end
    end
  end
  ok(bad == nil, 'A1 ' .. dev .. ' 三阶段 × 七条目之间节点数恒定（' .. tostring(n0) .. ' 个）', bad)
  ok(n0 == 57, 'A2 ' .. dev .. ' 节点数 = 57（金边、勋章、叶饰与三段动态文字）', tostring(n0))
  ok(lintBad == nil, 'A3 ' .. dev .. ' lint 0 issue', lintBad)
end

print('== B. 文案与稀有度（来自 copy.M.ACH）==')
local p2 = build('pc', nil, nil, { id = 2 })
ok(get(p2, 'achName').text == '初来乍到', 'B1 id=2 名称取 copy.M.ACH', get(p2, 'achName').text)
ok(get(p2, 'achTitle').text == '成就达成', 'B2 普通成就标题 = 成就达成', get(p2, 'achTitle').text)
ok(get(p2, 'achRar').text == '辉铜', 'B3 id=2 稀有度 = 辉铜（编辑器 f7=2）', get(p2, 'achRar').text)
local p4 = build('pc', nil, nil, { id = 4 })
ok(get(p4, 'achRar').text == '星银', 'B4 id=4 稀有度 = 星银（f7=1）', get(p4, 'achRar').text)
local p1 = build('pc', nil, nil, { id = 1 })
ok(get(p1, 'achTitle').text == '极致成就达成', 'B5 极致成就换标题', get(p1, 'achTitle').text)
ok(get(p1, 'achRar').text == '耀金', 'B6 缺省稀有度 = 耀金（官方口径）', get(p1, 'achRar').text)
local p99 = build('pc', nil, nil, { id = 99 })
ok(get(p99, 'achName') ~= nil and get(p99, 'achName').text ~= '', 'B7 未知序号也出卡（名字降级，不静默不弹）')
ok(get(build('pc', nil, nil, { id = 3, queue = 2 }), 'achRar').text == '辉铜 +2',
  'B8 队列数写进稀有度行（还有 2 张）', get(build('pc', nil, nil, { id = 3, queue = 2 }), 'achRar').text)

print('== C. 动效时间轴 ==')
local a = M.advance('in', 0, 0.1)
ok(a.phase == 'in' and math.abs(a.t - 0.1) < 1e-9, 'C1 in 阶段累积时间')
local b = M.advance('in', 0.2, 0.1)
ok(b.phase == 'hold' and math.abs(b.t - 0.05) < 1e-9, 'C2 in(0.25) 到点转 hold，余量结转到 hold', b.phase .. '@' .. tostring(b.t))
local c = M.advance('hold', 2.1, 0.2)
ok(c.phase == 'out' and math.abs(c.t - 0.1) < 1e-9, 'C3 hold(2.2) 到点转 out', c.phase .. '@' .. tostring(c.t))
local d = M.advance('out', 0.3, 0.1)
ok(d.phase == 'gap' and math.abs(d.t - 0.05) < 1e-9, 'C4 out(0.35) 到点转 gap', d.phase .. '@' .. tostring(d.t))
local e = M.advance('gap', 0.25, 0.1)
ok(e.phase == 'next', 'C5 gap(0.3) 到点转 next（由 main 取队列里下一张）', e.phase)
ok(M.slide('in', 0, 92) > 0 and M.slide('in', 0.25, 92) == 0, 'C6 入场从上方压下来（起点位移 > 0，到点归零）')
ok(M.slide('out', 0, 92) == 0 and M.slide('out', 0.35, 92) > 0, 'C7 退场向上滑走（起点 0，到点位移 > 0）')
ok(M.slide('hold', 1.0, 92) == 0, 'C8 停留阶段不位移')
-- C9/C10（v6.50 用户试玩反馈①「悬停一会然后上移之后，本应该消失，但是又卡住了停一会」）：
-- gap 是**出场之后**的间隔，卡必须留在画面外；曾经这里 return 0 ⇒ 上滑结束立刻跳回静止位，
-- 肉眼看到的就是"滑走→又冒出来停 0.3 秒→再消失"。判据：gap 与 idle 都必须 ≥ 卡高。
ok(M.slide('gap', 0, 92) >= 92 and M.slide('gap', 0.15, 92) >= 92,
  'C9 gap 阶段保持在画面外（不再跳回静止位）')
ok(M.slide('idle', 0, 92) >= 92, 'C10 idle（无卡）不占画面')

print('== D. 几何：手机 76% / 画布内 ==')
local LP = S.layout(1600, 900, 1, 'pc')
ok(math.abs(LP.w - 560) < 1e-6, 'D1 PC 卡宽 = 560', tostring(LP.w))
local LM = S.layout(1280, 720, 1.35, 'mobile')
ok(LM.w <= 1280 * 0.76 + 1e-6, 'D2 手机卡宽 ≤ 画布宽 × 76%', tostring(LM.w))
ok(LM.w == math.min(560, (1280 * 0.76) / 1.35) * 1.35, 'D3 手机卡宽 = min(560, W×76%/k)×k', tostring(LM.w))
for _, cvs in ipairs({ { 1600, 900 }, { 1280, 720 }, { 2400, 1080 }, { 1280, 960 }, { 3440, 1440 } }) do
  local k = (cvs[1] < 1700) and 1.35 or 1
  local L = S.layout(cvs[1], cvs[2], k, 'mobile')
  ok(L.x - L.w / 2 >= -cvs[1] / 2 - 0.5 and L.x + L.w / 2 <= cvs[1] / 2 + 0.5
    and L.y + L.h / 2 <= cvs[2] / 2 + 0.5,
    'D4 ' .. cvs[1] .. '×' .. cvs[2] .. ' 卡片整块在画布内（含顶端贴边 14）',
    tostring(L.x) .. ',' .. tostring(L.y) .. ' ' .. tostring(L.w) .. 'x' .. tostring(L.h))
end
for _,cvs in ipairs{{1280,720},{1600,900},{2100,900}} do
  local box=S.bounds{canvas=cvs,compact=true}
  ok(cvs[2]/2-box.y1 < cvs[2]*.08,'D6 成就停靠在棋盘上方 '..cvs[1])
end
local pu = build('pc', { 1600, 900 }, 1, { phase = 'in', t = 0 })
ok(get(pu, 'achCardB').pos[2] > S.layout(1600, 900, 1, 'pc').y, 'D5 入场第一帧卡片位置高于停靠位（正在压下来）')

print('----')
print((fail == 0) and ('ALL GREEN  ' .. pass .. ' assertions passed') or ('FAILED  ' .. fail .. ' of ' .. (pass + fail)))
if fail > 0 then os.exit(1) end
