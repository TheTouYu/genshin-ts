-- 跨屏集成。只用框架自带模块，合成棋盘/说明/结算夹具，真实渲染器和场景栈。
-- 430 是本测试选定的预警配置。具体项目按实际画布与设备另测。
-- 从仓库根运行 lua53 frameworks/qxqy-ui/tests/run_all.lua。
local ROOT = os.getenv('QxqyUiRoot') or os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local platformM = load('lua/qxqy_ui/platform.lua')
local layers = load('lua/qxqy_ui/view_layers.lua')
local vnode = load('lua/qxqy_ui/view_node.lua')
local renderM = load('lua/qxqy_ui/render.lua')
local scenesM = load('lua/qxqy_ui/scenes.lua')
local appM = load('lua/qxqy_ui/app.lua')
local kitM = load('lua/qxqy_ui/view_kit.lua')
local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then pass = pass + 1 print('PASS  ' .. name)
  else fail = fail + 1 print('FAIL  ' .. name .. (extra and (' :: ' .. tostring(extra)) or '')) end
end

-- ===== 装配（与 main.lua 里将来要做的完全同构）=====
local logs = {}
local P = platformM.new {
  mock = true, canvas = { 1280, 720 },
  templates = { cell = { kind = 'image' }, hit = { kind = 'cursor' },
    settle = { kind = 'container' }, stext = { kind = 'text' } },
  logSink = function(m) logs[#logs + 1] = m end,
}
local R = renderM.new { platform = P, layers = layers, maxInstances = 430 }
local S = scenesM.new { log = function(m) logs[#logs + 1] = m end }
local A = appM.new { platform = P, render = R, scenes = S, layers = layers,
  log = function(m) logs[#logs + 1] = m end }
local V = vnode.new { layers = layers }
local KIT = kitM.new { layers = layers }
local VB, VH, VS = {}, {}, {}
local function grid(nx,ny,w,h,prefix)
  local a={}
  for i=1,nx*ny do
    a[i]={key=prefix..i,layer='card',tpl='cell',color=0xFF1A1D26,
      pos={((i-1)%nx-(nx-1)/2)*w,((ny-1)/2-math.floor((i-1)/nx))*h},size={w-1,h-1}}
  end
  return a
end
function VB.board() return grid(10,20,24,24,'cell') end
function VH.help(o)
  local width,height=table.unpack(o.canvas)
  local a=grid(20,12,width*.04,height*.05,'sample')
  local btn=KIT.button{key='close',label='继续',y=-height*.4,ink=0xFFFFFFFF,fill=0xFF1A1D26,
    keyLabel=o.device=='pc' and 'Q' or nil}
  for _,n in ipairs(btn) do a[#a+1]=n end
  return a
end
function VS.settle(o)
  local a={KIT.text{key='status',text=o.title,y=120}}
  for j,action in ipairs({'Restart','Home','Detail'}) do
    local key=({'R','V','Q'})[j]
    local btn=KIT.button{key='result'..key,x=(j-2)*300,label=action,
      ink=0xFFFFFFFF,fill=0xFF1A1D26,on={CursorClick=o['on'..action]},
      keyLabel=(o.device=='pc' and o.style=='text') and key or nil}
    for _,n in ipairs(btn) do
      if n.tpl=='hit' then n.name='hotSettle'..key end
      a[#a+1]=n
    end
  end
  return a
end

-- 一个"屏幕"= 一份节点描述；切屏时用快照重放实现 exit
local MODE = 'casual'

-- ===== F1 标题 → 对局 =====
A.register {
  name = 'play',
  opaque = true,
  view = function()
    local nodes = VB.board { plateColor = 0xFFFFFFFF, cellColor = 0xFF1A1D26 }
    -- 加一个 HUD 文本（服务端 textbox 在真机永远在实例之下，这里用实例模拟）
    nodes[#nodes + 1] = { key = 'hudScore', layer = 'hud', tpl = 'stext', name = 'hudScore',
      pos = { 0, 420 }, size = { 400, 40 }, text = '得分 0　消行 0　等级 1　已填 0', font = 20 }
    return nodes
  end,
}
A.register {
  name = 'title',
  opaque = true,
  view = function()
    return {
      { key = 'titleCard', layer = 'card', tpl = 'cell', name = 'titleCard',
        pos = { 0, 0 }, size = { 900, 400 }, color = 0xFFF7FAFF },
      { key = 'titleText', layer = 'card', tpl = 'stext', name = 'titleText',
        pos = { 0, 40 }, size = { 600, 60 }, text = '俄罗斯方块', font = 44 },
    }
  end,
}

-- app 已收缩为"覆盖屏记账 + 基础层注册表"，不再驱动渲染（见 app.lua 文件头）。
-- 本文件测的是**场景栈 + 渲染**的跨屏流程，直接驱动 scenes/render 即可，语义不变。
ok(S.push('title') == true, 'F1.0 启动标题屏')
R.apply(S.view())
assert(S.push('play'))
R.apply(S.view())
ok(R.get('titleCard') == nil and R.get('titleText') == nil, 'F1.1 进对局后标题节点被销毁（不残留）')
ok(R.get('cell1') ~= nil and R.get('cell200') ~= nil, 'F1.2 棋盘 200 格建起来')
ok(R.get('hudScore') ~= nil, 'F1.3 HUD 文本在场')
local playLive = R.live()

-- ===== F2 对局 → 说明页 =====
S.register{name='help',opaque=true,view=function()return VH.help{canvas={1280,720},device='pc'}end}
assert(S.push('help'))
-- 说明页是 heavy scene：必须先 clear（实例上限），再 apply
R.clear()
ok(R.live() == 0, 'F2.0 clear 之后在场实例归零', R.live())
local helpNodes = S.view()
R.apply(helpNodes)
ok(R.live() > 100, 'F2.1 说明页节点全部建成', R.live())
local helpIssues = V.lint(helpNodes)
ok(#helpIssues == 0, 'F2.2 说明页 lint 0 issue', #helpIssues > 0 and helpIssues[1].msg or '')

-- ===== F3 说明页 → 对局（exit 重放前一屏）=====
assert(S.pop()=='help' and S.topName()=='play')
R.clear()
R.apply(S.view())
ok(R.get('cell1') ~= nil, 'F3.1 退回后棋盘回来了')
ok(R.live() == playLive, 'F3.2 退回后在场景数回到原值', R.live() .. ' vs ' .. playLive)

-- ===== F4 对局 → 结算 =====
local settleNodes = VS.settle {
  canvas = { 1280, 720 }, device = 'mobile', mode = MODE, style = 'pill',
  title = '游戏结束', score = 152, best = 152, lines = 0, drops = 10, level = 1,
  onRestart = function() end, onHome = function() end, onDetail = function() end,
}
R.apply(settleNodes)
local hotKeys = {}
for i = 1, #settleNodes do
  local nm = tostring(settleNodes[i].name or '')
  if nm:find('^hotSettle') then hotKeys[#hotKeys + 1] = nm end
end
-- 在**引擎侧**核对：render 真正建出来的控件里必须有这三个名字（不是只看描述）
local hotInEngine = 0
for _, ctl in pairs(R.controls()) do
  local nm = tostring(ctl.name or '')
  if nm:find('^hotSettle') then hotInEngine = hotInEngine + 1 end
end
ok(#hotKeys == 3 and hotInEngine == 3,
  'F4.1 结算三键热区在引擎侧在场（hitagain/hithome/hitdetail -> hotSettleR/V/Q）',
  table.concat(hotKeys, ',') .. ' engine=' .. hotInEngine)
local padHits = 0
for _, n in ipairs(settleNodes) do
  local nm = tostring(n.name or n.key)
  if nm:find('^pt') or nm:find('^pb') or nm:find('^pe') or nm:find('^pbtn')
    or nm:find('^btnA') or nm:find('^phone') then padHits = padHits + 1 end
end
ok(padHits == 0, 'F4.2 结算页不出现 pad 家族名字（缺陷③跨屏复发守卫）', padHits)
local settleIssues = V.lint(settleNodes)
ok(#settleIssues == 0, 'F4.3 结算页 lint 0 issue', #settleIssues > 0 and settleIssues[1].msg or '')

-- ===== F5 实例预算 =====
ok(playLive < 430, 'F5.1 对局屏在场实例 < 430', playLive)
ok(#helpNodes + playLive > 430, 'F5.2 说明页+对局会超 430 ⇒ 必须先 clear（这条证明守卫必要性）',
  #helpNodes .. '+' .. playLive)
local r2 = false
for _, is in ipairs(R.issues()) do
  if is.code == 'R2' then r2 = true end
end
ok(not r2, 'F5.3 清屏后没有触发 R2 预算告警')

-- ===== F6 三种设备的说明页 lint =====
local deviceOk = true
local firstMsg = ''
for _, dev in ipairs({ 'pc', 'mobile' }) do
  for _, cv in ipairs({ { 1600, 900 }, { 1280, 720 }, { 2340, 1080 } }) do
    local ns = VH.help { canvas = cv, device = dev, page = 1, pages = 1 }
    local is = V.lint(ns)
    if #is > 0 then deviceOk = false firstMsg = dev .. '@' .. cv[1] .. ' :: ' .. is[1].msg break end
  end
end
ok(deviceOk, 'F6.1 说明页 2 设备 × 3 画布 lint 全 0', firstMsg)

-- ===== F7 结算两种 style =====
local textNodes = VS.settle {
  canvas = { 1600, 900 }, device = 'pc', mode = MODE, style = 'text',
  title = '游戏结束', score = 1, best = 1, lines = 0, drops = 0, level = 1,
  onRestart = function() end, onHome = function() end, onDetail = function() end,
}
local pillNodes = VS.settle {
  canvas = { 1600, 900 }, device = 'pc', mode = MODE, style = 'pill',
  title = '游戏结束', score = 1, best = 1, lines = 0, drops = 0, level = 1,
  onRestart = function() end, onHome = function() end, onDetail = function() end,
}
ok(#textNodes ~= #pillNodes, 'F7.1 桌面键帽增加节点数',
  #textNodes .. ' vs ' .. #pillNodes)
local mobileText = VS.settle {
  canvas = { 1280, 720 }, device = 'mobile', mode = MODE, style = 'text',
  title = '游戏结束', score = 1, best = 1, lines = 0, drops = 0, level = 1,
  onRestart = function() end, onHome = function() end, onDetail = function() end,
}
local mobilePill = VS.settle {
  canvas = { 1280, 720 }, device = 'mobile', mode = MODE, style = 'pill',
  title = '游戏结束', score = 1, best = 1, lines = 0, drops = 0, level = 1,
  onRestart = function() end, onHome = function() end, onDetail = function() end,
}
ok(#mobileText == #mobilePill, 'F7.2 mobile 传 text 仍出胶囊（触摸屏没有键盘的兜底）',
  #mobileText .. ' vs ' .. #mobilePill)

-- ===== F8 实例上限是「全工程总量」，不是单个 render 实例的量 =====
-- 真实场景：常驻约 240 + 说明页 277 = 517，而每个 render 都觉得自己"才 277"。
-- 判据：platform 记总账；第二个实例在总量越线时就报警，而不是等它自己涨到 366。
local P2 = platformM.new { mock = true, canvas = { 1280, 720 },
  templates = { cell = { kind = 'image' } } }
local RL = layers
local Rbig = renderM.new { platform = P2, layers = RL, maxInstances = 430 }
local Rsmall = renderM.new { platform = P2, layers = RL, maxInstances = 430 }
local function many(n, pre)
  local t = {}
  for i = 1, n do t[i] = { key = pre .. i, layer = 'card', tpl = 'cell', name = pre .. i,
    pos = { 0, 0 }, size = { 8, 8 }, color = 0 } end
  return t
end
Rbig.apply(many(300, 'big'))
ok(P2.liveCount() == 300, 'F8.1 platform 台账记到 300', P2.liveCount())
ok(#Rsmall.issues() == 0, 'F8.2 未越线时不误报')
Rsmall.apply(many(100, 'small'))
ok(P2.liveCount() == 400, 'F8.3 两个实例合计 400（台账跨实例）', P2.liveCount())
local sawR2 = false
for _, is in ipairs(Rsmall.issues()) do if is.code == 'R2' then sawR2 = true end end
ok(sawR2, 'F8.4 总量越线时，**仅建了 100 个**的那个实例也报 R2（守的是总量）')
Rbig.clear()
ok(P2.liveCount() == 100, 'F8.5 清一个大实例，台账正确回落', P2.liveCount())

print(string.format('\n== flow_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
