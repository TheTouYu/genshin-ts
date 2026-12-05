--[[==========================================================================
 tests-lua/view_charge_guide_test.lua —— 满充能引导浮层纯描述的 headless 断言（v6.65）
 跑法：cd workspace/tetris && lua5.3 tests-lua/view_charge_guide_test.lua
 守四件事：① 两种设备节点数一致、lint 0 ② 文案含真实数值（60/18/10~20）与正确键位
           ③ 文字框高 ≥ 1.45×字号+4（否则引擎整行不画）④ 面板/热区在画布内、落在 modal 层
==========================================================================]]
local layers = dofile('lua/tetris/view_layers.lua')
local kit = dofile('lua/tetris/view_kit.lua').new { layers = layers }
local V = dofile('lua/tetris/view_node.lua').new { layers = layers }
local cfg = dofile('lua/tetris/config.lua')
local M = dofile('lua/tetris/view_charge_guide.lua')
local S = M.new { config = cfg, layers = layers, kit = kit }

local pass, fail = 0, 0
local function ok(cond, name, detail)
  if cond then pass = pass + 1 print('PASS  ' .. name)
  else fail = fail + 1 print('FAIL  ' .. name .. (detail and ('  <<' .. tostring(detail) .. '>>') or '')) end
  return cond
end
local function get(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i] end end
end
local function texts(nodes)
  local t = {}
  for i = 1, #nodes do if nodes[i].tpl == 'stext' then t[#t + 1] = nodes[i] end end
  return t
end
local function build(dev)
  local canvas = (dev == 'mobile') and { 1280, 720 } or { 1600, 900 }
  local closed = 0
  local nodes = S.guide {
    canvas = canvas, device = dev, seat = 1, keyLabel = 'Z',
    max = 40, cd = 18, takeMin = 10, takeMax = 20,
    onClose = function() closed = closed + 1 end,
  }
  return nodes, canvas, function() return closed end
end

print('== A. 结构 / 层序 ==')
local pc, pcCanvas, pcClosed = build('pc')
local mob, mobCanvas = build('mobile')
ok(#pc == #mob, 'A1 PC 与手机节点数一致（' .. #pc .. '）', #mob)
local iss = V.lint(pc)
ok(#iss == 0, 'A2 lint 0 issue', iss[1] and (tostring(iss[1].key) .. ':' .. tostring(iss[1].msg)) or '')
local badLayer
for i = 1, #pc do
  if pc[i].layer ~= 'modal' then badLayer = tostring(pc[i].key) .. '=' .. tostring(pc[i].layer) break end
end
ok(badLayer == nil, 'A3 所有节点落在 modal 层（压住技能区/用时胶囊）', badLayer)
local scrim = get(pc, 'chargeScrim')
ok(scrim and scrim.size[1] >= 1600 and scrim.size[2] >= 900, 'A4 遮罩盖满画布')
local paper = get(pc, 'chargePaper')
ok(paper and paper.image.s == 'circle' and paper.size[1] >= 850 and V.alpha(paper.color) < 255,
  'A5 单片椭圆磨砂板（circle、半透明、无拼块白斑）')

print('== B. 文案（数字与键位）==')
local function joined(nodes)
  local s = {}
  for _, t in ipairs(texts(nodes)) do s[#s + 1] = t.text end
  return table.concat(s, '\n')
end
local sPC, sMob = joined(pc), joined(mob)
ok(sPC:find('满充能了', 1, true) ~= nil, 'B1 标题命中「满充能了」')
ok(sPC:find('40', 1, true) ~= nil and sPC:find('18', 1, true) ~= nil
  and sPC:find('10~20', 1, true) ~= nil, 'B2 数字来自注入：40 / 18 / 10~20', sPC)
ok(sPC:find('Z', 1, true) ~= nil and not sMob:find('按 Z', 1, true), 'B3 PC 写按 Z，手机不写 Z')
ok(sMob:find('技能键', 1, true) ~= nil, 'B4 手机写「技能键」', sMob)
ok(sPC:find('消行', 1, true) ~= nil and sPC:find('落块', 1, true) ~= nil, 'B5 充能来源讲清（消行/落块）')

print('== C. 文字框高与宽度 ==')
local tall
for _, t in ipairs(texts(pc)) do
  if t.size[2] < math.ceil(t.font * 1.45 + 4) then
    tall = t.key .. ' h=' .. t.size[2] .. ' font=' .. t.font
    break
  end
end
ok(tall == nil, 'C1 每个文字框 h ≥ 1.45×字号+4', tall)
local body1 = get(pc, 'chargeBody1')
ok(body1 and body1.size[1] >= 550, 'C2 正文框够宽（≥550）', body1 and body1.size[1])

print('== D. 关闭热区与画布边界 ==')
local hit = get(pc, 'chargeDismissHit')
ok(hit and hit.tpl == 'hit' and type(hit.on) == 'table' and type(hit.on.CursorClick) == 'function',
  'D1 关闭热区带 CursorClick')
ok(hit and hit.cursor and hit.cursor[1] == 'CursorClick', 'D2 热区 cursor 声明 CursorClick')
hit.on.CursorClick()
ok(pcClosed() == 1, 'D3 点击会调用 onClose 一次')
local halfW, halfH = pcCanvas[1] / 2, pcCanvas[2] / 2
local out
for i = 1, #pc do
  local n = pc[i]
  if n.tpl ~= 'stext' and n.key ~= 'chargeScrim' then
    local x, y = n.pos[1], n.pos[2]
    local w, h = n.size[1], n.size[2]
    if x - w / 2 < -halfW - 1 or x + w / 2 > halfW + 1
      or y - h / 2 < -halfH - 1 or y + h / 2 > halfH + 1 then
      out = n.key .. string.format(' (%.0f,%.0f %.0fx%.0f)', x, y, w, h)
      break
    end
  end
end
ok(out == nil, 'D4 所有可见件在画布内', out)

print('== E. 手机画布 ==')
local issM = V.lint(mob)
ok(#issM == 0, 'E1 手机 lint 0 issue', issM[1] and issM[1].msg or '')
local cta = get(mob, 'chargeCtaT')
ok(cta and cta.size[2] >= math.ceil(cta.font * 1.45 + 4), 'E2 手机 CTA 文字框高合规')

print(string.format('\n%d passed, %d failed', pass, fail))
if fail > 0 then os.exit(1) end
