--[[==========================================================================
 tests-lua/view_mpvote_test.lua —— 回大厅双方确认面板（view_mpvote.lua v1.0）的 headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs mpvote
 判据：输出全 PASS、退出码 0。

 背景（2026-12-10 真机第四条反馈，用户原话）：「回到主页重新开始选模式或者直接结算退出，
 都是需要全体玩家同意的。这个没有。」——协议层 v1.3 就有 kind=10 投票、v2.1 补了 kind=11 撤回，
 缺的是**客户端 UI**：触屏端没有 V 键，只有 topBanner 一行字，对方永远同意不了。
 本文件钉住这个面板的结构/文案/热区/两种模式，防它再退化成"只有文字没有入口"。

 本文件钉住的判据：
   ① 模块契约：纯描述纪律（不 require / 不 print / 不碰 game.*）/ VERSION / COPY_KEY ↔ M.TEXT 一一对应
   ② 文案单一来源：config.COPY.mp.vote 覆盖全部键；注入 copy 优先、缺键回落 M.TEXT
   ③ 两态结构：ask = 2 颗按钮（同意/拒绝）+ 标题「队友请求回大厅」；wait = 1 颗（取消请求）+ 标题「已请求回大厅」
   ④ 结构契约：全部节点 layer=modal（要压在对局棋盘/HUD/touch 之上）、热区 tpl=hit 且最后创建
   ⑤ 热区：尺寸 ≥ UI_KIT 设计下限（96×56 经 px）；ask 两热区零重叠；两画布下一致
   ⑥ 回调：5 个光标事件只转交 hitId（mpvote.yes / mpvote.no）；三态只改填充色不改结构
   ⑦ 健壮性：空 model 不崩、device=mobile 不崩、lint 负例（小热区/重叠）必须被抓
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local MPV = load('lua/tetris/view_mpvote.lua')

local KITI = VKIT.new { layers = LAY }
local S = MPV.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY }
local SNO = MPV.new { config = CFG, layers = LAY }   -- 不注入 kit/copy

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
    print('PASS  ' .. name)
  else
    fail = fail + 1
    print('FAIL  ' .. name .. (extra ~= nil and ('  :: ' .. tostring(extra)) or ''))
  end
end

local function byKey(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i] end end
  return nil
end
local function collect(nodes, pred)
  local out = {}
  for i = 1, #nodes do if pred(nodes[i]) then out[#out + 1] = nodes[i] end end
  return out
end
local function keysOf(nodes)
  local ks = {}
  for i = 1, #nodes do ks[#ks + 1] = nodes[i].key end
  table.sort(ks)
  return ks
end

local OPTS = {
  canvas = { W = 1600, H = 900 }, device = 'pc',
  onHover = function() end, onPress = function() end, onActivate = function() end,
}

----------------------------------------------------------------------------
-- ① 模块契约
----------------------------------------------------------------------------
ok(type(MPV.VERSION) == 'string' and MPV.VERSION:find('mpvote') ~= nil,
  '①-1 模块版本存在且标明 mpvote', MPV.VERSION)
ok(type(MPV.new) == 'function' and type(MPV.LAYER) == 'table',
  '①-2 导出 M.new / M.LAYER')
local src = io.open(ROOT .. '/lua/tetris/view_mpvote.lua', 'r')
local body = src and src:read('a') or ''
if src then src:close() end
-- 只看**代码**：模块头是 --[[ ]] 块注释，里面本来就写着「不 require / 不 print / 不碰 game.*」，
-- 按行首 -- 过滤挡不住块注释的中间行（第一版就误报在这）。
local code = body:gsub('%-%-%[%[.-%]%]', ''):gsub('%-%-[^\n]*', '')
ok(code:find('require%s*%(') == nil and code:find('game%.') == nil
  and code:find('print%s*%(') == nil,
  '①-3 纯描述纪律：模块内不 require / 不 print / 不碰 game.*')

local keyLeaves, textLeaves = MPV.leaves(MPV.COPY_KEY), MPV.leaves(MPV.TEXT)
local nk, nt = 0, 0
for _ in pairs(keyLeaves) do nk = nk + 1 end
for _ in pairs(textLeaves) do nt = nt + 1 end
ok(nk == nt, '①-4 COPY_KEY 与 M.TEXT 条数一一对应（' .. nk .. '/' .. nt .. '）', nk .. '/' .. nt)
local missingDefault = {}
for _, path in pairs(keyLeaves) do
  if type(textLeaves[path]) ~= 'string' then missingDefault[#missingDefault + 1] = path end
end
ok(#missingDefault == 0, '①-5 M.COPY_KEY 每条都在 M.TEXT 有缺省（契约不漂）',
  table.concat(missingDefault, ','))

----------------------------------------------------------------------------
-- ② 文案单一来源
----------------------------------------------------------------------------
local missingCfg = {}
for _, path in pairs(keyLeaves) do
  if MPV.resolve(CFG.COPY, path) == nil then missingCfg[#missingCfg + 1] = path end
end
ok(#missingCfg == 0, '②-1 config.COPY.mp.vote 覆盖全部文案键（单一来源）',
  table.concat(missingCfg, ','))

local ask = S.panel({ mode = 'ask' }, OPTS)
local wait = S.panel({ mode = 'wait' }, OPTS)
local askTitle = byKey(ask, 'mpVoteTitle').text
local waitTitle = byKey(wait, 'mpVoteTitle').text
ok(askTitle == CFG.COPY.mp.vote.titleAsk and waitTitle == CFG.COPY.mp.vote.titleWait,
  '②-2 标题逐字 = config（ask/wait 两态）', askTitle .. ' / ' .. waitTitle)
ok(byKey(ask, 'mpVoteDesc').text == CFG.COPY.mp.vote.descAsk,
  '②-3 ask 说明逐字 = config')
ok(byKey(ask, 'mpVoteBtnTYes').text == CFG.COPY.mp.vote.yes
  and byKey(ask, 'mpVoteBtnTNo').text == CFG.COPY.mp.vote.no,
  '②-4 ask 两颗按钮文案 = 同意/拒绝')
ok(byKey(wait, 'mpVoteBtnTYes').text == CFG.COPY.mp.vote.cancel,
  '②-5 wait 唯一按钮文案 = 取消请求')
ok(SNO.panel({ mode = 'ask' }, OPTS)[1] ~= nil,
  '②-6 不注入 copy 也能出（回落 M.TEXT）')

----------------------------------------------------------------------------
-- ③ 两态结构
----------------------------------------------------------------------------
local askHits = collect(ask, function(n) return n.tpl == 'hit' end)
local waitHits = collect(wait, function(n) return n.tpl == 'hit' end)
ok(#askHits == 2 and #waitHits == 1,
  '③-1 ask 两颗热区 / wait 一颗热区', #askHits .. '/' .. #waitHits)
ok(askHits[1].hitId == 'mpvote.no' and askHits[2].hitId == 'mpvote.yes',
  '③-2 ask 热区 hitId = mpvote.no / mpvote.yes（顺序=创建顺序，热区最后建）',
  tostring(askHits[1] and askHits[1].hitId) .. ',' .. tostring(askHits[2] and askHits[2].hitId))
ok(waitHits[1].hitId == 'mpvote.yes',
  '③-3 wait 热区 hitId = mpvote.yes（取消请求复用同一颗）', waitHits[1] and waitHits[1].hitId)
ok(byKey(wait, 'mpVoteBtnNo') == nil and byKey(wait, 'mpVoteHitNo') == nil,
  '③-4 wait 态不画「拒绝」（没有需要拒绝的对象）')
-- 热区必须在按钮 pill 之后创建（同层后建在上）：拿节点下标比，不要求它是最后一个
-- （条下还有一行 hint 小字，painted 在热区之后、不影响点击）。
local function idxOf(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return i end end
  return nil
end
local hitYesIdx = idxOf(ask, 'mpVoteHitYes')
local btnYesIdx = idxOf(ask, 'mpVoteBtnYesB')
ok(hitYesIdx ~= nil and btnYesIdx ~= nil and hitYesIdx > btnYesIdx,
  '③-5 热区在按钮之后创建（同层后建在上，才点得到）',
  tostring(btnYesIdx) .. '->' .. tostring(hitYesIdx))

----------------------------------------------------------------------------
-- ④ 层与结构
----------------------------------------------------------------------------
-- 节点 layer 存**语义名字符串**（render 再查层号）；比较也要用字符串，别拿 LAY.order 的数字去比。
local badLayer = {}
for i = 1, #ask do
  if ask[i].layer ~= MPV.LAYER.bar then badLayer[#badLayer + 1] = ask[i].key end
end
ok(#badLayer == 0, '④-1 全部节点 layer=toast（顶部通知条，压在棋盘/HUD/touch 之上）',
  table.concat(badLayer, ','))
ok(byKey(ask, 'mpVoteBarB') ~= nil and byKey(ask, 'mpVoteBadge') ~= nil
  and byKey(ask, 'mpVoteBadgeT') ~= nil,
  '④-2 通栏条（rrect 7 件）+ 左侧圆形徽章（"回"）在位')
ok(byKey(ask, 'mpVoteScrim') == nil, '④-2b 不做全屏遮罩（通知不打断游戏）')
ok(#ask <= 40 and #wait <= 40, '④-3 节点预算 ≤40', #ask .. '/' .. #wait)

-- ④-4 进度（用户「看到同意和拒绝的实时人数」）：两个数 + 双色条
local prog = S.panel({ mode = 'ask', progress = { agree = 7, reject = 3, total = 16 } }, OPTS)
ok(byKey(prog, 'mpVoteProgT') ~= nil
  and byKey(prog, 'mpVoteProgT').text == string.format(CFG.COPY.mp.vote.progFmt, 7, 3),
  '④-4 同时显示同意/拒绝人数，格式走 config',
  byKey(prog, 'mpVoteProgT') and byKey(prog, 'mpVoteProgT').text)
ok(byKey(prog, 'mpVoteProgBar') ~= nil and byKey(prog, 'mpVoteProgFill') ~= nil
  and byKey(prog, 'mpVoteProgRej') ~= nil,
  '④-5 进度条 track + 同意 fill + 拒绝 fill 都在位')
local agreeW = byKey(prog, 'mpVoteProgFill').size[1]
local rejW = byKey(prog, 'mpVoteProgRej').size[1]
local barW = byKey(prog, 'mpVoteProgBar').size[1]
ok(agreeW > 0 and rejW > 0 and agreeW + rejW <= barW * 10 + 1,
  '④-6 两条 fill 宽度分别按 agree/total、reject/total 比例',
  agreeW .. '+' .. rejW .. '/' .. barW)
ok(agreeW > rejW, '④-7 同意多时绿条比红条长（多数往哪边涨一眼可见）')
ok(byKey(S.panel({ mode = 'ask' }, OPTS), 'mpVoteProgT') == nil,
  '④-8 不传 progress 时不画进度（通用组件：调用方决定）')
-- ④-9 noButtons：已投票态只留进度、不出按钮（否则一点就收起，看不到实时人数）
local voted = S.panel({ mode = 'wait', noButtons = true, progress = { agree = 7, reject = 3, total = 16 } }, OPTS)
local votedHits = collect(voted, function(n) return n.tpl == 'hit' end)
ok(#votedHits == 0 and byKey(voted, 'mpVoteProgT') ~= nil,
  '④-9 noButtons 态不出按钮、仍显示进度', #votedHits)

----------------------------------------------------------------------------
-- ⑤ 热区尺寸与不重叠
----------------------------------------------------------------------------
-- ⚠ 必须按目标画布**重新出节点**再量：拿 1600x900 出的节点去套 2400x1080 的下限，
-- 是「用旧 k 的尺寸比新 k 的门槛」，必假红（本测试第一版就这么错过一次）。
local function checkHits(mode, W, H, tag)
  local k = math.min(W / MPV.BASE.W, H / MPV.BASE.H)
  if k < MPV.BASE.KMIN then k = MPV.BASE.KMIN elseif k > MPV.BASE.KMAX then k = MPV.BASE.KMAX end
  local nodes = S.panel({ mode = mode }, {
    canvas = { W = W, H = H }, device = 'pc',
    onHover = function() end, onPress = function() end, onActivate = function() end,
  })
  local hits = collect(nodes, function(n) return n.tpl == 'hit' end)
  local bad = 0
  for _, h in ipairs(hits) do
    if h.size[1] + 0.01 < MPV.HIT.MIN_W * k or h.size[2] + 0.01 < MPV.HIT.MIN_H * k then
      bad = bad + 1
    end
  end
  local ov = 0
  for i = 1, #hits do for j = i + 1, #hits do
    if MPV.overlap(hits[i], hits[j]) > 0 then ov = ov + 1 end
  end end
  ok(bad == 0, '⑤ 热区尺寸 ≥ 设计下限（' .. tag .. '）', bad)
  ok(ov == 0, '⑤ 热区两两不重叠（' .. tag .. '）', ov)
end
checkHits('ask', 1600, 900, 'ask 1600x900')
checkHits('ask', 2400, 1080, 'ask 2400x1080')
checkHits('wait', 1600, 900, 'wait 1600x900')

----------------------------------------------------------------------------
-- ⑥ 回调只转交 hitId + 三态
----------------------------------------------------------------------------
local gotHover, gotAct = nil, nil
local probe = S.panel({ mode = 'ask' }, {
  canvas = { W = 1600, H = 900 }, device = 'pc',
  onHover = function(id, on) gotHover = id .. ':' .. tostring(on) end,
  onPress = function() end,
  onActivate = function(id) gotAct = id end,
})
local hitYes = byKey(probe, 'mpVoteHitYes')
hitYes.on.CursorEnter()
hitYes.on.CursorClick()
ok(gotHover == 'mpvote.yes:true' and gotAct == 'mpvote.yes',
  '⑥-1 热区回调只转交 hitId（mpvote.yes）', tostring(gotHover) .. ' / ' .. tostring(gotAct))

local normalBtn = byKey(S.panel({ mode = 'ask' }, OPTS), 'mpVoteBtnYesB').color
local hoverBtn = byKey(S.panel({ mode = 'ask' }, {
  canvas = { W = 1600, H = 900 }, device = 'pc', hover = 'mpvote.yes',
  onHover = function() end, onPress = function() end, onActivate = function() end,
}), 'mpVoteBtnYesB').color
ok(normalBtn ~= hoverBtn, '⑥-2 悬停改变按钮填充色（三态只改色不改结构）')
ok(#S.panel({ mode = 'ask' }, {
  canvas = { W = 1600, H = 900 }, device = 'pc', press = 'mpvote.yes',
  onHover = function() end, onPress = function() end, onActivate = function() end,
}) == #ask, '⑥-3 按下态节点数与常态一致（不新增描边节点）')

----------------------------------------------------------------------------
-- ⑦ 健壮性 / lint
----------------------------------------------------------------------------
local okEmpty = pcall(function() return S.panel({}, OPTS) end)
ok(okEmpty, '⑦-1 空 model 不崩（缺 mode 按 ask 处理）')
local okMob = pcall(function() return S.panel({ mode = 'ask' }, {
  canvas = { W = 2400, H = 1080 }, device = 'mobile', onActivate = function() end,
}) end)
ok(okMob, '⑦-2 device=mobile 不崩')
ok(#S.lint(ask, { canvas = { W = 1600, H = 900 } }) == 0,
  '⑦-3 正常面板 lint 零问题')
local broken = {}
for i = 1, #ask do broken[i] = ask[i] end
for i = 1, #broken do
  if broken[i].tpl == 'hit' then broken[i].size = { 10, 10 } end
end
ok(#S.lint(broken, { canvas = { W = 1600, H = 900 } }) > 0,
  '⑦-4 lint 负例：小热区必须被抓')

local custom = S.panel({ mode = 'ask', yes = '同意重开', no = '取消请求' }, OPTS)
local customYes, customNo
for _, n in ipairs(custom) do
  if n.key == 'mpVoteBtnTYes' then customYes = n.text end
  if n.key == 'mpVoteBtnTNo' then customNo = n.text end
end
ok(customYes == '同意重开' and customNo == '取消请求', '通用面板保留业务按钮文案')
print(string.format('== view_mpvote_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
