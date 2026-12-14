--[[==========================================================================
 tests-lua/scr_lobby_test.lua —— 多人大厅客户端控制器（scr_lobby.lua）的 headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs scr_lobby
 判据：输出全 PASS、退出码 0。

 钉住的判据（对应 T10 验收「解码 + 栅栏 + 动作编码 + 路由」）：
   ① 同帧快照被接受、解出 stage/mode；**每个 version 只 ACK 一次**
   ② 三份 int 版本不一致（服务端正在写中间态）⇒ 丢弃这一拍，旧帧保留
   ③ 同一 sint 重复读不重建；新快照刷新 recvAt，本地倒计时按 now-recvAt 走
   ④ 阶段切换重置本地投票与选择态
   ⑤ 动作编码：VOTE=1/CLAIM=2/READY=3/ACK=9，且只在对应阶段发
   ⑥ 越界守卫：槽号 ≤ activePairs*2、对号 ≤ activePairs，越界不发信号
   ⑦ 输入路由：left/right 选择、confirm 执行、back 回调、抬起吞掉
   ⑧ 与 view_lobby 合流：VOTE 出卡、PLAY 返回空表
   ⑨ T10c 交互层：点击分发 / 随机分配 / 三态 / hitId 词表 / 回调闭环
   ⑩ v1.4 可改票：VOTE 阶段每次点模式卡都发 VOTE（覆盖旧票），日志区分 first / change
   ⑪ v1.4 ACK 补发：selfNo 从 nil/0 变有效值 ⇒ 同一 version 再 ACK 一次（服务端靠它判客户端已载入）
   ⑫ v1.4 waiting 透传：decode 的 waiting 进 model、屏上出等待小字（服务端等载入时倒计时不开始）
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local SEAT = load('lua/tetris/core_seatwire.lua')
local LOBBY = load('lua/tetris/view_lobby.lua')
local SCR = load('lua/tetris/scr_lobby.lua')

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
  else
    fail = fail + 1
    print('FAIL ' .. name .. (extra and (' :: ' .. tostring(extra)) or ''))
  end
end

-- 真 view_lobby 实例（控制器与视图的真实合流；控制器本身不 require 任何东西）
local KITI = VKIT.new { layers = LAY }
local VIEW = LOBBY.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY }

local nowT = 0
local state = { sint = 0, lo = 0, hi = 0 }
local sent = {}
local logs = {}
local exited = 0

local function send(kind, arg)
  sent[#sent + 1] = { kind = kind, arg = arg }
  return true
end
local function lastSent()
  return sent[#sent]
end

local C = SCR.new {
  seatwire = SEAT, view = VIEW, maxPairs = 4,   -- 这份用例覆盖 8 人/4 对的全量边界
  read = function() return state.sint, state.lo, state.hi end,
  send = send,
  now = function() return nowT end,
  selfNo = function() return 5 end,
  onExit = function() exited = exited + 1 end,
  log = function(m) logs[#logs + 1] = m end,
}

-- 一帧 2 人局：P5(对1旋转手) + P7(对1行动手)，stage/version 三份一致
local function frame(stage, version, o)
  o = o or {}
  local sint = SEAT.packState {
    stage = stage, mode = o.mode or 0,
    coopVotes = o.coop or 0, pvpVotes = o.pvp or 0,
    players = o.players or 2, readyMask = o.ready or 0,
    secondsLeft = (o.left ~= nil) and o.left or 15, version = version,
  }
  local lo = SEAT.packSeat {
    slot0 = o.s0 or 5, slot1 = o.s1 or 7, slot2 = o.s2 or 0, slot3 = o.s3 or 0,
    stage = stage, version = version, half = 0, ready = o.readySlots or 0,
  }
  -- v1.4：waiting（seatHi bit29）默认 0；只有显式传 o.waiting 才置位
  local hi = SEAT.packSeat { stage = stage, version = version, half = 1, waiting = o.waiting or 0 }
  return sint, lo, hi
end

local function setFrame(stage, version, o)
  state.sint, state.lo, state.hi = frame(stage, version, o)
end

----------------------------------------------------------------------------
-- ① 接受 + 解码 + ACK 一次
----------------------------------------------------------------------------
setFrame(1, 3)
ok(C.tick() == true, '① 同帧快照被接受')
ok(C.stage() == 1, '① 解出 stage=VOTE', C.stage())
local ack = lastSent()
ok(ack and ack.kind == 9 and ack.arg == 3, '① 收到新版本即回 ACK(9, version=3)', ack and (ack.kind .. '/' .. ack.arg))
local nAck = #sent
ok(C.tick() == false, '① 同一 sint 重复读不重建')
ok(#sent == nAck, '① 同一版本不重复 ACK', #sent)

----------------------------------------------------------------------------
-- ② 版本栅栏：SINT 已到 v4、SEAT 还是 v3 ⇒ 丢弃
----------------------------------------------------------------------------
state.sint = select(1, frame(2, 4))
ok(C.tick() == false, '② 三份版本不一致时丢弃这一拍')
ok(C.stage() == 1, '② 丢弃后保留旧帧 stage=VOTE', C.stage())
ok(C.stats().rejects >= 1, '② 计数 rejects 增加', C.stats().rejects)
ok(#logs >= 1 and logs[#logs]:find('rejected', 1, true) ~= nil, '② 打一条 rejected 日志', logs[#logs])

----------------------------------------------------------------------------
-- ③ 补齐 SEAT 后接受；新快照刷新 recvAt，本地倒计时按 now-recvAt 走
----------------------------------------------------------------------------
setFrame(2, 4, { left = 30 })
nowT = 10
ok(C.tick() == true, '③ 三份一致后接受新帧')
nowT = 12.5
local m = C.model()
ok(m and math.abs((m.left or 0) - 27.5) < 0.11, '③ 本地倒计时 = 快照 - (now-recvAt)', m and m.left)
ok(m and m.activePairs == 1, '③ 2 人局 activePairs=1（= floor(players/2)，与 graph.ts 同式）', m and m.activePairs)
ack = lastSent()
ok(ack.kind == 9 and ack.arg == 4, '③ 新版本再 ACK(4)', ack.kind .. '/' .. ack.arg)

----------------------------------------------------------------------------
-- ④ 阶段切换重置投票/选择
----------------------------------------------------------------------------
C.setSelection(3)
ok(C.selection() == 3, '④ 选择态可设置')
setFrame(2, 5, { left = 30 })
C.tick()
ok(C.stage() == 2, '④ 进入 SEAT')
local st2 = C.defaultSel()
ok(st2 == 1, '④ 已占槽（P5=slot1）时默认选择指向自己的槽', st2)

----------------------------------------------------------------------------
-- ⑤ 动作编码 + 阶段守卫
----------------------------------------------------------------------------
sent = {}
setFrame(1, 6, { left = 15 })
C.tick()
ok(C.stage() == 1, '⑤ 回到 VOTE')
ok(C.claim(1) == false, '⑤ VOTE 阶段不发 CLAIM')
ok(C.ready(1) == false, '⑤ VOTE 阶段不发 READY')
ok(C.vote(0) == true, '⑤ VOTE 阶段可投票')
local v = lastSent()
ok(v.kind == SCR.KIND.VOTE and v.arg == 0, '⑤ 投票编码 kind=1 arg=0', v.kind .. '/' .. v.arg)
ok(C.myVote() == 0, '⑤ 本地记住投给合作')

----------------------------------------------------------------------------
-- ⑥ 越界守卫（2 人局 activePairs=1 ⇒ 槽 1..2、对 1..1）
----------------------------------------------------------------------------
setFrame(2, 7, { left = 30, s0 = 0, s1 = 0 })
C.tick()
sent = {}   -- 丢掉这一拍的 ACK，只数动作
ok(C.claim(3) == false, '⑥ 槽号 > activePairs*2 被拒')
ok(#sent == 0, '⑥ 越界不发信号', #sent)
ok(C.claim(2) == true, '⑥ 合法槽号可认领')
ok(lastSent().kind == SCR.KIND.CLAIM and lastSent().arg == 2, '⑥ 认领编码 kind=2 arg=2')

setFrame(3, 8, { left = 60, ready = 0 })
C.tick()
ok(C.stage() == 3, '⑥ 进入 READY')
sent = {}
ok(C.ready(2) == false, '⑥ 对号 > activePairs 被拒')
ok(C.ready(1) == true, '⑥ 合法对号可准备')
ok(lastSent().kind == SCR.KIND.READY and lastSent().arg == 1, '⑥ 准备编码 kind=3 arg=1')

----------------------------------------------------------------------------
-- ⑦ 输入路由
----------------------------------------------------------------------------
sent = {}
C.live = true
setFrame(1, 9, { left = 15, players = 4 })   -- v1.1：<4 人对抗卡禁用，投对抗要 4 人帧
C.tick()
ok(C.onAction('left') == true and C.selection() == 1, '⑦ ← 选合作卡')
ok(C.onAction('right') == true and C.selection() == 2, '⑦ → 选对抗卡')
ok(C.onAction('confirm') == true, '⑦ confirm 执行投票')
ok(lastSent().kind == 1 and lastSent().arg == 1, '⑦ confirm 发出对抗票（sel=2 → arg=1）')
ok(C.onAction('left', nil, 'up') == true, '⑦ 抬起被吞掉（不漏到底层盘）')
ok(C.onAction('back') == true and exited == 1, '⑦ back 触发 onExit')
C.live = false
ok(C.onAction('left') == false, '⑦ 未 live 时不吃输入')

----------------------------------------------------------------------------
-- ⑧ 与 view_lobby 合流
----------------------------------------------------------------------------
C.live = true
setFrame(1, 10, { left = 15 })
C.tick()
local nodes = C.nodes()
ok(#nodes > 0, '⑧ VOTE 出节点', #nodes)
local hasTitle = false
for i = 1, #nodes do
  if nodes[i].key == 'mpLobbyTitleT' then hasTitle = true break end
end
ok(hasTitle, '⑧ 节点里有卡内标题（v11 窗框归 shell，内容仍在）')
local countNodes
setFrame(4, 11, { left = 3 })
C.tick()
countNodes = C.nodes()
ok(#countNodes > 0, '⑧ COUNT 出节点', #countNodes)
setFrame(5, 12, { left = 0 })
C.tick()
ok(#C.nodes() == 0, '⑧ PLAY 阶段大厅不出节点（切对局屏）')

----------------------------------------------------------------------------
-- ⑨ T10c 交互层：点击分发 / 随机分配 / 三态 / hitId 词表
----------------------------------------------------------------------------
-- ⑨-1 两份 parseId 不许漂（运行时用 view 的，headless 用控制器自己的）
local pidIds = { 'vote.coop', 'vote.pvp', 'seat.1', 'seat.4', 'seat.8', 'seat.random', 'ready.1', 'ready.4' }
local pidDrift = 0
for _, id in ipairs(pidIds) do
  local ka, aa = SCR.parseId(id)
  local kb, ab = LOBBY.parseId(id)
  local kc, ac = VIEW.parseId(id)
  if ka ~= kb or aa ~= ab or kc ~= ka or ac ~= aa then pidDrift = pidDrift + 1 end
end
ok(pidDrift == 0, '⑨-1 scr_lobby.parseId 与 view_lobby.parseId 全词表逐值一致（禁止第二份词表漂移）', pidDrift)
ok(SCR.parseId('nope') == nil and SCR.parseId('seat.x') == nil and SCR.parseId('') == nil,
  '⑨-2 非法 hitId 解析为 nil（不猜、不落到 seat.0）')

-- ⑨-3 点击 → 投票
C.live = true
setFrame(1, 19, { left = 15, players = 2 })
C.tick()
sent = {}
ok(C.activate('vote.pvp') == true and lastSent().kind == SCR.KIND.VOTE and lastSent().arg == 1,
  '⑨-3b v1.2：2 人局点对抗卡合法（1v1；旧「<4 直接拒」已作废）')
setFrame(1, 19, { left = 15, players = 3 })
C.tick()
sent = {}
ok(C.activate('vote.pvp') == false and #sent == 0,
  '⑨-3c 3 人局点对抗卡，客户端直接拒（凑不齐两队；视图同一条 pvpEnabled 口径）')
setFrame(1, 20, { left = 15, players = 4 })
C.tick()
sent = {}
ok(C.activate('vote.coop') == true, '⑨-3 点合作卡 → 发 VOTE')
ok(lastSent().kind == SCR.KIND.VOTE and lastSent().arg == 0, '⑨-3 编码 kind=1 arg=0')
ok(C.activate('vote.pvp') == true and lastSent().arg == 1 and C.myVote() == 1,
  '⑨-4 点对抗卡 → arg=1 且本地记住（同键盘 confirm 一条路）')

-- ⑨-5 座位：已占槽不发信号（服务端 busy 会拒，客户端先拦一层）
setFrame(2, 21, { left = 30 })
C.tick()
sent = {}
ok(C.activate('seat.2') == false, '⑨-5 点别人的槽不发信号（slot2 = P7）')
ok(#sent == 0, '⑨-5 一个信号都没发', #sent)
ok(C.activate('seat.1') == false, '⑨-6 已入座不重复认领')
ok(#sent == 0, '⑨-6 不发送重复 CLAIM')

-- ⑨-7 随机分配：只从**本局空槽**里挑（乱数源注入 ⇒ 可判定）
local state2 = { sint = 0, lo = 0, hi = 0 }
local sent2 = {}
local function mkC(pick)
  return SCR.new {
    seatwire = SEAT, view = VIEW, maxPairs = 4,
    read = function() return state2.sint, state2.lo, state2.hi end,
    send = function(k, a) sent2[#sent2 + 1] = { kind = k, arg = a } return true end,
    now = function() return nowT end,
    selfNo = function() return 9 end,
    random = pick,
    log = function() end,
  }
end
state2.sint, state2.lo, state2.hi = frame(2, 30, { left = 30, players = 4, s2 = 0, s3 = 0 })
local Cfirst = mkC(function(a, b) return 1 end)
Cfirst.tick()
sent2 = {}
ok(Cfirst.activate('seat.random') == true, '⑨-7 随机分配发信号')
ok(sent2[1] and sent2[1].kind == SCR.KIND.CLAIM, '⑨-7 走的是 CLAIM', sent2[1] and sent2[1].kind)
ok(sent2[1].arg == 3, '⑨-7 挑第一个空槽（槽 1/2 有人，空槽是 3/4）', sent2[1].arg)
local Clast = mkC(function(a, b) return b end)
Clast.tick()
sent2 = {}
Clast.activate('seat.random')
ok(sent2[1].arg == 4, '⑨-8 挑最后一个空槽（证明是"从空槽表里挑"，不是瞎猜数字）', sent2[1].arg)
-- 没有空槽 ⇒ 不发信号
state2.sint, state2.lo, state2.hi = frame(2, 31, { left = 30, players = 2 })
local Cfull = mkC(function() return 1 end)
Cfull.tick()
sent2 = {}
ok(Cfull.activate('seat.random') == false, '⑨-9 没有空槽时随机分配不发信号（不能占别人的槽）')
ok(#sent2 == 0, '⑨-9 零信号')

-- ⑨-10 准备：只认自己那一对（观战/落单者同一条守卫）
setFrame(3, 22, { left = 60, ready = 0 })
C.tick()
sent = {}
ok(C.activate('ready.2') == false, '⑨-10 点别人的对不发准备（P5 在第 1 对）')
ok(#sent == 0, '⑨-10 零信号', #sent)
ok(C.activate('ready.1') == true, '⑨-10 点自己那一对可以')

-- ⑨-11 三态：悬停/按下只改状态，描述跟着变（press 下沉、hover 更亮）
setFrame(1, 23, { left = 15, players = 4 })   -- 4 人帧：对抗卡才是可交互项（P6 禁用态不响应三态）
C.tick()
local function cardOf(nodes)
  for i = 1, #nodes do if nodes[i].key == 'mpVoteCard2B' then return nodes[i] end end
end
local c0 = cardOf(C.nodes())
C.setHover('vote.pvp', true)
local c1 = cardOf(C.nodes())
C.setPress('vote.pvp', true)
local c2 = cardOf(C.nodes())
ok(c0 and c1 and c2 and c0.color ~= c1.color and c1.color ~= c2.color and c0.color ~= c2.color,
  '⑨-11 悬停/按下/常态三色两两不同')
ok(math.abs(LOBBY.lum(c1.color) - LOBBY.lum(c0.color)) >= 8
  and (LOBBY.lum(c0.color) - LOBBY.lum(c2.color)) >= 12,
  '⑨-11 悬停/按下都越过 Δlum 门槛（悬停=向模式色加饱和，按下=更深+下沉；见 view_lobby.tintColor 注释）',
  string.format('%.1f -> %.1f / %.1f', LOBBY.lum(c0.color), LOBBY.lum(c1.color), LOBBY.lum(c2.color)))
ok(c2.pos[2] < c0.pos[2], '⑨-12 按下时整项下沉（y 变小）', c2.pos[2] - c0.pos[2])
ok(C.hoverId() == 'vote.pvp' and C.pressId() == 'vote.pvp', '⑨-12 控制器持有三态（view 保持纯描述）')
C.setPress('vote.pvp', false)
C.setHover('vote.pvp', false)
ok(C.hoverId() == nil and C.pressId() == nil, '⑨-13 离开/抬起后三态清空')

-- ⑨-14 focusId：键盘选中 → hitId（与 defaultSel 同一套 sel）
setFrame(1, 24, { left = 15 })
C.tick()
C.setSelection(1)
ok(C.focusId() == 'vote.coop', '⑨-14 VOTE 选中第 1 张 ⇒ vote.coop', C.focusId())
C.setSelection(2)
ok(C.focusId() == 'vote.pvp', '⑨-14 VOTE 选中第 2 张 ⇒ vote.pvp')
setFrame(2, 25, { left = 30 })
C.tick()
C.setSelection(4)
ok(C.focusId() == 'seat.4', '⑨-14 座位屏 ⇒ seat.<sel>', C.focusId())
setFrame(3, 26, { left = 60 })
C.tick()
ok(C.focusId() == 'ready.1', '⑨-14 准备屏 ⇒ 自己那一对', C.focusId())

-- ⑨-15 回调闭环：hit 节点上的 CursorClick 真的走完整条链到发信号
setFrame(1, 27, { left = 15, players = 4 })
C.tick()
local nv = C.nodes()
local click
for i = 1, #nv do
  if nv[i].tpl == 'hit' and nv[i].hitId == 'vote.pvp' then
    click = nv[i].on and nv[i].on.CursorClick
  end
end
sent = {}
ok(type(click) == 'function', '⑨-15 hit 节点自带 CursorClick 回调（render 建控件时绑定）')
if click then click() end
ok(#sent == 1 and sent[1].kind == SCR.KIND.VOTE and sent[1].arg == 1,
  '⑨-15 回调 → activate → 发信号 全链通', #sent)

----------------------------------------------------------------------------
-- ⑩ v1.4 可改票：VOTE 阶段每次都发 VOTE（服务端先减后加），日志区分 first / change
-- ⑪ v1.4 ACK 补发：首拍 ACK 时 selfNo 可能是 nil/0（服务端记不到身份）⇒ 就绪后同版本再 ACK
-- ⑫ v1.4 waiting 透传：decode → model → view（屏上等待小字）
-- ⚠ 用函数包住：Lua 5.3 的 200 局部上限是「同时活跃的局部变量」，本段一次用完即释放。
----------------------------------------------------------------------------
local function sV14()
  -- ⑩ 可改票（先 reset：清掉前面用例留下的 myVote / 日志，断言才是本段自己的证据）
  C.reset()
  logs = {}
  setFrame(1, 18, { left = 15, players = 2 })
  C.tick()
  sent = {}
  ok(C.vote(0) == true and #sent == 1 and sent[1].kind == SCR.KIND.VOTE and sent[1].arg == 0,
    '⑩-1 第一次投合作：发 VOTE(1, 0)', #sent)
  ok(C.vote(1) == true and #sent == 2 and sent[2].kind == SCR.KIND.VOTE and sent[2].arg == 1
    and C.myVote() == 1,
    '⑩-2 改票（合作→1v1）再发一次 VOTE(1, 1)：覆盖旧票，不是只在第一次发', #sent)
  ok(C.vote(1) == false and #sent == 2 and C.model().pending ~= nil,
    '⑩-3 重复点同一张不重发，并保留同步反馈', #sent)
  local jlog = table.concat(logs, '|')
  ok(jlog:find('lobby vote first=0', 1, true) ~= nil
    and jlog:find('lobby vote change 0->1', 1, true) ~= nil,
    '⑩-4 日志保留 first / change')

  -- ⑪ ACK 补发（独立控制器：selfNo 先 nil、后变 5）
  local state3 = { sint = 0, lo = 0, hi = 0 }
  local sent3 = {}
  local selfNoNow = nil
  local C3 = SCR.new {
    seatwire = SEAT, view = VIEW, maxPairs = 4,
    read = function() return state3.sint, state3.lo, state3.hi end,
    send = function(k, a) sent3[#sent3 + 1] = { kind = k, arg = a } return true end,
    now = function() return nowT end,
    selfNo = function() return selfNoNow end,
    log = function() end,
  }
  local function ackCount()
    local n = 0
    for i = 1, #sent3 do if sent3[i].kind == SCR.KIND.ACK then n = n + 1 end end
    return n
  end
  state3.sint, state3.lo, state3.hi = frame(1, 18, { left = 15, players = 2 })
  ok(C3.tick() == true and ackCount() == 1,
    '⑪-1 首拍（selfNo=nil）照常 ACK 一次（旧行为保留）', ackCount())
  selfNoNow = 5
  ok(C3.tick() == false, '⑪-2 selfNo 就绪但快照没变 ⇒ tick 返回 false（不重建）')
  ok(ackCount() == 2 and sent3[#sent3].kind == SCR.KIND.ACK and sent3[#sent3].arg == 18,
    '⑪-3 selfNo 从 nil 变有效 ⇒ 同一 version 补发一次 ACK（服务端据此记到身份/开倒计时）',
    ackCount() .. ' arg=' .. tostring(sent3[#sent3] and sent3[#sent3].arg))
  ok(C3.tick() == false and ackCount() == 2,
    '⑪-4 补发只发一次：同快照同 version 不再重复 ACK', ackCount())

  -- ⑫ waiting 透传：decode → model → view
  setFrame(1, 19, { left = 20, players = 2, waiting = 1 })
  C.tick()
  local mW = C.model()
  local nodesW = C.nodes()
  local hasWaitHint, hasPill = false, false
  for i = 1, #nodesW do
    if nodesW[i].key == 'mpVoteWaitHint' then hasWaitHint = true end
    if nodesW[i].key == 'mpVoteTimeT' and nodesW[i].text == CFG.COPY.lobby.vote.waiting then
      hasPill = true
    end
  end
  ok(mW and mW.waiting == true and hasWaitHint and hasPill,
    '⑫-1 waiting 透传：model.waiting=true，屏上出等待小字且胶囊换成等待文案',
    tostring(mW and mW.waiting) .. '/' .. tostring(hasWaitHint) .. '/' .. tostring(hasPill))
end
sV14()

----------------------------------------------------------------------------
-- ⑬ 生产路径 P5 回归（2026-12-10 移动端「你」落在 P5）：
--    控制器只传 playerNo（scr_lobby 拿不到 teamOfPair）；真值三字 = slots 5,5,1,1 /
--    stage=3 / mode=1 / players=2 / version=9（PC 端 f23 与大堂 f22 同源）。
--    修复前 view_lobby 的 me.team 缺省 0 ⇒ 任何 selfNo 都命中 team0（P5 的蓝队卡）。
----------------------------------------------------------------------------
local SINT_R, LO_R, HI_R = 657465867, 4919637, 21692416
local realState = { sint = SINT_R, lo = LO_R, hi = HI_R }
local function realC(selfNoVal)
  local c = SCR.new {
    seatwire = SEAT, view = VIEW, maxPairs = 4,
    read = function() return realState.sint, realState.lo, realState.hi end,
    send = function() return true end,
    now = function() return nowT end,
    selfNo = function() return selfNoVal end,
    log = function() end,
  }
  c.live = true
  return c
end
local function meTagLayout(c)
  local nodes = c.nodes()
  for i = 1, #nodes do
    local n = nodes[i]
    if n.text == CFG.COPY.lobby.seat.meTag and type(n.key) == 'string'
      and n.key:find('MeTagT', 1, true) then return n.layout end
  end
  return nil
end
local C1r = realC(1)
ok(C1r.tick() == true, '⑬-1 真值帧（v9/st3/slots 5,5,1,1）通过版本栅栏')
local cm1r = C1r.model()
ok(cm1r.me.team == 1 and cm1r.me.seatLabel == '红队 · P1' and meTagLayout(C1r) == 'seatTeam2me',
  '⑬-2 selfNo=1（移动端）：「你」落红队卡 seatTeam2me，不再落 P5 的蓝队卡',
  tostring(cm1r.me.seatLabel) .. '/' .. tostring(meTagLayout(C1r)))
local C5r = realC(5)
C5r.tick()
ok(meTagLayout(C5r) == 'seatTeam1me', '⑬-3 selfNo=5（PC）：「你」落蓝队卡 seatTeam1me')

----------------------------------------------------------------------------
-- ⑭ 注入契约回归（2026-12-10 真机 v6.83「大厅不开」）：main 注入的 selfNo 写成
--    function() FN.lobbySelf() end（缺 return）⇒ tonumber() 无参抛错 ⇒ LB.S.tick 每拍炸、
--    被 main 的裸 pcall 静默吞掉 ⇒ 大厅永不开、服务端等 ACK 到 60s 兜底。控制器必须扛住空返回。
----------------------------------------------------------------------------
local function sSelfNoBroken()
  local state = { sint = 0, lo = 0, hi = 0 }
  local sent = {}
  local C = SCR.new {
    seatwire = SEAT, view = VIEW, maxPairs = 4,
    read = function() return state.sint, state.lo, state.hi end,
    send = function(k, a) sent[#sent + 1] = { kind = k, arg = a } return true end,
    now = function() return nowT end,
    selfNo = function() end,          -- 事故口径：返回 0 个值（不是 nil）
    log = function() end,
  }
  state.sint, state.lo, state.hi = frame(1, 21, { left = 20, players = 2 })
  local okCall, res = pcall(C.tick)
  ok(okCall == true, '⑭-1 selfNo 返回空值：tick 不抛错（不再被静默吞掉）', tostring(res))
  ok(res == true and C.model() ~= nil,
    '⑭-2 该帧照常重建、model 可用（此前每拍都炸在 tonumber 上）', tostring(res))
  ok(#sent == 1 and sent[1].kind == SCR.KIND.ACK,
    '⑭-3 仍要发出 ACK（服务端全员 ACK 门闩靠它开）', #sent)
end
sSelfNoBroken()


----------------------------------------------------------------------------
-- ⑮ v11：控制器只保留内容（窗口策略已上移 shell.lua，§14.13.6）
--   · sigKey 覆盖 stage/version/倒计时/选择态/三态（shell 只在签名变化时重放）
--   · nodes(ctx) 把 shell 注入的 hover/press/回调透传给 view
--   · back 键仍走 onExit 注入（main 把它接到 shell.minimize）
----------------------------------------------------------------------------
local function sShellContent()
  local st = { sint = 0, lo = 0, hi = 0 }
  local C2 = SCR.new{
    seatwire = SEAT, view = VIEW, maxPairs = 4,
    read = function() return st.sint, st.lo, st.hi end,
    send = function() return true end,
    now = function() return nowT end, selfNo = function() return 5 end,
    log = function() end,
  }
  st.sint, st.lo, st.hi = frame(1, 18, { left = 20, players = 2 })
  C2.tick()
  local a = C2.sigKey()
  ok(type(a) == 'string' and a:find('^1|18|') ~= nil,
    '⑮-1 sigKey 含 stage|version|倒计时（shell 的增量重放依据）', a)
  C2.setSelection(2)
  ok(C2.sigKey() ~= a, '⑮-2 选择态变化 ⇒ 签名变化（不然高亮不会重放）')
  local seen = {}
  local nodes = C2.nodes({ hover = 'vote.pvp', press = nil,
    onActivate = function(id) seen[#seen + 1] = id end })
  ok(#nodes > 0 and nodes[1].layer ~= nil, '⑮-3 nodes(ctx) 仍产出内容节点数组')
  local hovered = 0
  for i = 1, #nodes do
    local n = nodes[i]
    if n.tpl == 'hit' and n.on and n.on.CursorClick then
      n.on.CursorClick()
      break
    end
  end
  ok(#seen == 1, '⑮-4 shell 注入的 onActivate 被 view 热区转交（命中一次）', #seen)
end
local function sShellOld()
  local st = { sint = 0, lo = 0, hi = 0 }
  local C2 = SCR.new {
    seatwire = SEAT, view = VIEW, maxPairs = 4,
    read = function() return st.sint, st.lo, st.hi end,
    send = function() return true end,
    now = function() return nowT end, selfNo = function() return 5 end,
    log = function() end,
  }
  st.sint, st.lo, st.hi = frame(1, 31, { left = 20, players = 2 })
  C2.tick()
  ok(C2.insideWindow() == false and C2.alpha() == 0.7,
    '⑮-1 初始/指针在窗外的指针态 = 0.7（出界档）', tostring(C2.alpha()))
  C2.setHover('win', true)
  ok(C2.insideWindow() == true and C2.alpha() == 0.9,
    '⑮-2 整窗热区 Enter ⇒ 指针在窗内 = 0.9', tostring(C2.alpha()))
  ok(C2.hoverId() == nil, '⑮-3 整窗 hover 不进子项三态（不污染 hoverId）')
  C2.setHover('win', false)
  C2.setHover('vote.coop', true)
  ok(C2.insideWindow() == true and C2.alpha() == 0.9,
    '⑮-4 指针压在子热区上（整窗 Exit）也算窗内 = 0.9（聚合，不是单点判据）',
    tostring(C2.alpha()))
  C2.setHover('vote.coop', false)
  C2.setDockHover('dock.lobby', true)
  ok(C2.insideWindow() == false and C2.alpha() == 0.7,
    '⑮-5 hover dock 不算窗内（dock 在窗口外，不能把窗口误抬到 0.9）', tostring(C2.alpha()))
  C2.setDockHover('dock.lobby', false)
  local nodes = C2.nodes()
  local firstHit, firstOther = nil, nil
  for i = 1, #nodes do
    if nodes[i].tpl == 'hit' then
      if nodes[i].hitId == 'win' and not firstHit then firstHit = i end
      if nodes[i].hitId ~= 'win' and not firstOther then firstOther = i end
    end
  end
  ok(firstHit ~= nil and firstOther ~= nil and firstHit < firstOther,
    '⑮-6 窗口热区先于所有子热区创建（先建 = 位于子热区之下）',
    tostring(firstHit) .. '/' .. tostring(firstOther))
  C2.setHover('win', true)
  local nIn = C2.nodes()
  C2.setHover('win', false)
  local nOut = C2.nodes()
  local function alphaOf(ns, key)
    for i = 1, #ns do
      if ns[i].key == key then local c = ns[i].color or 0 if c < 0 then c = c + 4294967296 end
        return (c // 16777216) % 256 end
    end
  end
  ok(alphaOf(nIn, 'mpLobbyCardB') == 230 and alphaOf(nOut, 'mpLobbyCardB') == 179,
    '⑮-7 nodes() 把两档透明度交给 view（0.9=230 / 0.7=179）',
    tostring(alphaOf(nIn, 'mpLobbyCardB')) .. '/' .. tostring(alphaOf(nOut, 'mpLobbyCardB')))
  ok(alphaOf(nOut, 'mpLobbyRimT') == 242,
    '⑮-8 chrome 恒 0.95（窗口出界仍是实心边框）', tostring(alphaOf(nOut, 'mpLobbyRimT')))
  ok(C2.activate('win.min') == true and C2.minimized() == true,
    '⑮-9 点右上「—」⇒ 最小化')
  ok(#C2.nodes() == 0, '⑮-10 最小化 ⇒ nodes() 空表（整窗销毁）')
  ok(C2.autoRestore(3) == false and C2.minimized() == true,
    '⑮-11 READY(3) 不自动还原（用户正在看桌面）')
  ok(C2.autoRestore(4) == true and C2.minimized() == false,
    '⑮-12 COUNT(4) 自动还原（避免错过开局）')
  ok(C2.activate('win') == false, '⑮-13 整窗热区点击不产生动作（只做 hover）')
  local k, a = SCR.parseId('win')
  local k2, a2 = SCR.parseId('win.min')
  ok(k == 'win' and k2 == 'min' and a == 0 and a2 == 0,
    '⑮-14 parseId 控器副本认 win / win.min（与 view_lobby 同一词表）')
  -- 最小化状态下再点 dock 还原：main 走 setMinimized(false)（这里等价直调）
  C2.setMinimized(true)
  C2.restore()
  ok(C2.minimized() == false, '⑮-15 restore() 复位最小化态')
  -- back 键：main 注入的 onExit 已改成最小化；控制器只负责回调（不在控制器里写死）
  C2.onAction('back', 'x', 'down')
  ok(true, '⑮-16 back 走 onExit 注入（main 侧改成最小化，房间态不退出房间）')
end
sShellContent()

-- ⑯ 纯模块单人预览：仅显式开启，inactive frame 也允许预览，真实多人帧优先且无动作发送。
local function sPreview()
  local st = { sint = nil, lo = nil, hi = nil }
  local previewSent = {}
  local CPreview = SCR.new {
    seatwire = SEAT, view = VIEW, maxPairs = 4,
    read = function() return st.sint, st.lo, st.hi end,
    send = function(k, a) previewSent[#previewSent + 1] = { kind = k, arg = a } return true end,
    now = function() return nowT end, selfNo = function() return 0 end, log = function() end,
  }
  CPreview.live = true
  CPreview.setPreview(true)
  local pm = CPreview.model()
  ok(CPreview.isPreview() and pm and pm.stage == 1 and pm.players == 1 and pm.waiting == true,
    '⑯-1 显式预览提供 stage=1/players=1/waiting=1 模型')
  local pnodes = CPreview.nodes()
  local hits = 0
  for i = 1, #pnodes do if pnodes[i].tpl == 'hit' then hits = hits + 1 end end
  ok(hits == 0, '⑯-2 预览视图不生成交互热区', hits)
  ok(not CPreview.vote(0) and not CPreview.claim(1) and not CPreview.ready(1)
      and not CPreview.playReady() and not CPreview.randomSeat() and not CPreview.force()
      and not CPreview.ack() and #previewSent == 0,
    '⑯-3 预览动作入口只读，不发送 ACK/投票/准备等信号', #previewSent)
  local key = CPreview.sigKey()
  CPreview.closePreview()
  ok(not CPreview.isPreview() and CPreview.model() == nil and CPreview.sigKey() ~= key,
    '⑯-4 closePreview 清除预览并使签名变化')
  st.sint, st.lo, st.hi = frame(0, 30, { players = 1 })
  local sentBeforeInactive = #previewSent
  ok(CPreview.tick() == true and not CPreview.isPreview() and CPreview.stage() == 0,
    '⑯-5 stage=0 inactive frame 被接受但不自行启用预览')
  ok(#previewSent == sentBeforeInactive, '⑯-5b inactive 单人帧不发 ACK', #previewSent)
  CPreview.setPreview(true)
  ok(CPreview.isPreview() and CPreview.model().stage == 1 and CPreview.model().players == 1,
    '⑯-5c 先接受 stage=0 再显式开启时回退到本地预览')
  st.sint, st.lo, st.hi = frame(1, 30, { players = 1 })
  ok(CPreview.tick() == true and CPreview.isPreview() and CPreview.model().players == 1,
    '⑯-5c stage=1 单人 inactive frame 仍显示本地预览')
  st.sint, st.lo, st.hi = frame(1, 31, { players = 2 })
  ok(CPreview.tick() == true and not CPreview.isPreview() and CPreview.model().players == 2,
    '⑯-6 有效真实大厅帧优先于预览')
end
sPreview()

do
  C.reset()
  nowT = 100
  setFrame(3, 24, { ready = 0 })
  C.tick()
  sent = {}
  ok(C.ready(1), 'pending 首次准备发送')
  ok(not C.ready(1) and #sent == 1, 'pending 连点准备只发一次')
  ok(C.model().pending.kind == SCR.KIND.READY, 'pending 模型带准备请求')
  local sig = C.sigKey()
  nowT = 100.6
  ok(C.sigKey() ~= sig, 'guide 动画相位进入内容签名')
  setFrame(3, 25, { ready = 1, readySlots = 1 })
  C.tick()
  ok(C.model().pending == nil and C.model().me.ready, 'pending 服务端本人准备位确认后解锁')
  ok(C.ready(1), 'pending 确认后允许取消准备')
  nowT = 104
  ok(C.model().pending ~= nil, 'pending 准备toggle超时仍等待确认')
  ok(not C.ready(1), 'pending 准备toggle超时不重发避免迟到反转')
  setFrame(3, 26, { ready = 0, readySlots = 0 })
  C.tick()
  ok(C.model().pending == nil and not C.model().me.ready, 'pending 取消准备迟到确认后解锁')
  setFrame(1, 26)
  C.tick()
  ok(C.model().pending == nil, 'pending 换阶段清理')
  C.reset()
  setFrame(2, 27, { s0 = 0, s1 = 0 })
  C.tick()
  sent = {}
  ok(C.claim(1) and not C.claim(2) and #sent == 1, 'pending 选座期间阻止切槽重复请求')
  setFrame(2, 28, { s0 = 5, s1 = 0 })
  C.tick()
  ok(C.model().pending == nil, 'pending 本人入座后确认')
  local failure = SCR.new { seatwire = SEAT, view = VIEW,
    read = function() return frame(1, 29) end,
    send = function(kind) return kind == SCR.KIND.ACK end,
    selfNo = function() return 5 end, now = function() return nowT end }
  failure.tick()
  ok(not failure.vote(0) and failure.myVote() == nil and failure.model().pending == nil,
    'pending 发送失败不留选择和锁定')
end

do
  C.reset()
  local hints = {}
  local CH = SCR.new { seatwire = SEAT, view = VIEW, maxPairs = 4,
    read = function() return state.sint, state.lo, state.hi end,
    send = send, now = function() return nowT end, selfNo = function() return 5 end,
    onHint = function(m) hints[#hints + 1] = m end, log = function() end }
  nowT = 200
  setFrame(2, 20, { s0 = 0, s1 = 0 })
  CH.tick()
  sent = {}
  ok(CH.claim(1) and hints[#hints] == '正在认领该职责，等待同步…',
    '职责卡认领：发出请求后给出可见反馈', hints[#hints])
  ok(CH.model().pending.kind == SCR.KIND.CLAIM and CH.model().pending.arg == 1,
    '职责卡认领：pending 记录 CLAIM 槽号（视图显示「认领中…」）')
  setFrame(2, 21, { s0 = 5, s1 = 0 })
  CH.tick()
  ok(CH.model().pending == nil and hints[#hints] == '已认领该职责，等待队友准备',
    '职责卡认领：服务端确认后给出已认领反馈', hints[#hints])
  hints = {}
  ok(not CH.claim(2) and hints[#hints] == '你已入座，等待队友准备',
    '职责卡认领：已入座再点给出明确反馈', hints[#hints])
  setFrame(3, 22, { s0 = 5, s1 = 7 })
  CH.tick()
  hints = {}
  ok(not CH.claim(1) and hints[#hints] == '当前不能选择职责，请等待位置选择',
    '职责卡认领：非 SEAT 阶段给出明确反馈', hints[#hints])
end

print(string.format('== scr_lobby_test: %d passed, %d failed ==', pass, fail))
if fail > 0 then os.exit(1) end

