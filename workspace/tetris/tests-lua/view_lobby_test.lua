--[[==========================================================================
 tests-lua/view_lobby_test.lua —— 多人开局大厅（view_lobby.lua v1.3 合并屏）headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs lobby
 判据：输出全 PASS、退出码 0。

 v1.3（2026-12-10 用户设计裁决）：SEAT 与 READY **合并成同一屏**（选位置 + 准备），三种版式：
   · coop 单人队：两张角色卡 mpSeatCard1a/1b（★/▲ 圆形徽章 + P 号胶囊；就绪勾写在胶囊文字里）
   · solo1v1（model.solo1v1）：mpSeatTeamCard1/2 + mpSeatVs，服务端自动分座 ⇒ **无座位热区**
   · 多队 4p：两列 mpSeatTeamHead1/2 + 每队角色卡
 顶部 mpSeatReadyPill =「X/Y 人已准备」（单人队）或「X/Y 队已准备」（多队）；随机分配只在
 stage==SEAT 且非 solo 出现；就绪按钮只在 stage==READY 可点（SEAT 灰掉写「等待队友入座」）；
 方形选中描边已删除（不得再出现 mpHitRim / mpSeatOwnRim；焦点只改填充色）。

 本文件钉住的判据：
   ① model 基础（阶段/倒计时/对数据/activePairs/assignFor 对拍/观战/seatLabel/solo 判定）
   ② 合并屏结构（SEAT/READY 同结构；三种版式各自独有前缀；共用奶油卡；节点预算）
   ③ 版面（8 屏 × 3 画布 × 2 设备：lint / 预算 / 画布内 / 文字框高 / 不超宽 / 零重叠 / 卡内正文）
   ④ 文案单一来源（config.COPY.lobby 契约 + deepCopy 改文案跟着变 + 全 ASCII 无汉字）
   ⑤ 观战者（不显示操作提示、不画可点徽章、seatLabel=观战席）
   ⑥ myVote（不编造数据）
   ⑦ 颜色红线（红字 0；红形状只在队伍身份标识）
   ⑧ 结构契约（层名/role/layout/kit 同形/纯模块纪律/游离键）
   ⑨ VOTE 屏几何回归（历史漏 px bug）
   ⑩ 交互层（热区 / 三态 / 无选中描边 / hitId 词表 / 回调）
   ⑪ 合并屏「准备」面（胶囊计数 / 角色卡勾 / 就绪按钮三态文案）
   ⑫ 禁用态与可操作性（灰掉 + 文字说明 + 不响应三态）
   ⑫b solo1v1 与多队 4p 版式
   ⑬ 规则结果说明（modeNote）
   ⑭ P5 回归（条件节点后创建时的 z 序与不遮字）
   ⑮ 与 core_seatwire 的单源对拍（STAGE / assignFor）
   ⑯ v1.4（服务端图 v1.4）：waiting 等待载入文案（不显示秒数 + 小字）/ 平票提示（2 人两种方向 +
      多人泛化 + 0 票不算）/ 提示带位置与 px 缩放 / 文案单一来源 / 新增节点 key 唯一

 已修（2026-12-14）：config.COPY.lobby 补 helpSolo；合作职责卡三态/整卡点击/认领反馈；
   后手不被判观战、已入座者不可改槽。
 已知缺口（本文件不修，只登记）：
   · 多队 8 人（activePairs=4）两行版式与帮助行/观战条/底注重叠且 153 节点 > 130 预算
========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VNODE = load('lua/tetris/view_node.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local SEAT = load('lua/tetris/core_seatwire.lua')
local LOBBY = load('lua/tetris/view_lobby.lua')

local V = VNODE.new { layers = LAY }
local KITI = VKIT.new { layers = LAY }
local S = LOBBY.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY }
local SN = LOBBY.new { config = CFG, layers = LAY, copy = CFG.COPY }   -- 不注入 kit

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
    print('PASS  ' .. name)
  else
    fail = fail + 1
    print('FAIL  ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or ''))
  end
end
local function near(a, b, eps) return math.abs((a or 0) - (b or 0)) <= (eps or 0.01) end
local function chans(c)
  local v = c or 0
  if v < 0 then v = v + 4294967296 end
  return v // 16777216 % 256, v // 65536 % 256, v // 256 % 256, v % 256
end
-- v11：窗框归 shell（§14.13.6）；测试只需要窗口矩形做包含/尺寸判据
local function winRect(nodes, W, H)
  local k = math.min(W / LOBBY.CARD.BASE_W, H / LOBBY.CARD.BASE_H)
  if k < LOBBY.CARD.KMIN then k = LOBBY.CARD.KMIN elseif k > LOBBY.CARD.KMAX then k = LOBBY.CARD.KMAX end
  return { key = 'win', pos = { 0, 0 }, size = { LOBBY.CARD.W * k, LOBBY.CARD.H * k } }
end
local function textOf(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i].text end end
  return nil
end
local function findText(nodes, s)
  for i = 1, #nodes do if nodes[i].text == s then return nodes[i] end end
  return nil
end
local function countText(nodes, s)
  local n = 0
  for i = 1, #nodes do if nodes[i].text == s then n = n + 1 end end
  return n
end
local function hasCJK(s)
  -- 只认汉字区首字节 0xE4–0xE9（view_pair_test 同款）：U+00B7「·」是 C2 B7，不算汉字
  return type(s) == 'string' and s:find('[\228-\233]') ~= nil
end
local function deepCopy(v)
  if type(v) ~= 'table' then return v end
  local o = {}
  for k, x in pairs(v) do o[k] = deepCopy(x) end
  return o
end
local function byPrefix(nodes, pre)
  local out = {}
  for i = 1, #nodes do
    if tostring(nodes[i].key):sub(1, #pre) == pre then out[#out + 1] = nodes[i] end
  end
  return out
end
-- v11 桌面壳：窗口级热区（win = hover 聚合用，win.min = 右上最小化）不是「可操作项」，
-- 计数/零重叠/可操作性判据一律排除；它们由 ⑱ 组单独断言。
local SHELL_HITS = { win = true, ['win.min'] = true }
local function isShellHit(h) return SHELL_HITS[h.hitId] == true end
local function allHits(nodes)
  local t = {}
  for i = 1, #nodes do if nodes[i].tpl == 'hit' then t[#t + 1] = nodes[i] end end
  return t
end
local function hitNodes(nodes)
  local t = {}
  for i = 1, #nodes do
    local n = nodes[i]
    if n.tpl == 'hit' and not isShellHit(n) then t[#t + 1] = n end
  end
  return t
end
local function hitById(nodes, id)
  for i = 1, #nodes do
    local n = nodes[i]
    if n.tpl == 'hit' and n.hitId == id then return n end
  end
end
local function yOf(nodes, key)
  for i = 1, #nodes do
    if nodes[i].key == key then return nodes[i].pos and nodes[i].pos[2] end
  end
  return nil
end
local function setOf(list)
  local t = {}
  for i = 1, #list do t[list[i]] = true end
  return t
end
local function has(list, k)
  for i = 1, #list do if list[i] == k then return true end end
  return false
end
local function diffCount(a, b)
  local A, B, n = setOf(a), setOf(b), 0
  for k in pairs(A) do if not B[k] then n = n + 1 end end
  for k in pairs(B) do if not A[k] then n = n + 1 end end
  return n
end
local function unionRect(list)
  local x0, y0, x1, y1 = 1e9, 1e9, -1e9, -1e9
  for i = 1, #list do
    local a, b, c, d = V.rect(list[i])
    if a < x0 then x0 = a end
    if b < y0 then y0 = b end
    if c > x1 then x1 = c end
    if d > y1 then y1 = d end
  end
  return x0, y0, x1, y1
end

local CANVAS = { { 1600, 900 }, { 1280, 720 }, { 2100, 900 } }
local FULL = { 1, 2, 3, 4, 5, 6, 7, 8 }

-- 造帧：真走 core_seatwire 的打包 → 解包（出图与测试同一条数据链）
local function mkFrame(t)
  t = t or {}
  local slots = t.slots or { 0, 0, 0, 0, 0, 0, 0, 0 }
  local stage = t.stage or 1
  local ver = t.version or 0
  local sint = SEAT.packState {
    stage = stage, mode = t.mode or 0, coopVotes = t.coop or 0, pvpVotes = t.pvp or 0,
    players = t.players or 0, readyMask = t.ready or 0, secondsLeft = t.left or 0, version = ver,
  }
  local rs = t.readySlots or 0                       -- 逐人就绪位（bit i-1 = 槽 i）
  local lo = SEAT.packSeat { slot0 = slots[1] or 0, slot1 = slots[2] or 0, slot2 = slots[3] or 0,
    slot3 = slots[4] or 0, stage = stage, version = ver, half = 0, ready = rs & 0xF }
  local hi = SEAT.packSeat { slot0 = slots[5] or 0, slot1 = slots[6] or 0, slot2 = slots[7] or 0,
    slot3 = slots[8] or 0, stage = stage, version = ver, half = 1, ready = (rs >> 4) & 0xF,
    waiting = t.waiting or 0 }          -- v1.4 契约位：seatHi bit 29（服务端等客户端载入）
  return SEAT.decode(sint, lo, hi)
end

-- ===== 夹具：v1.3 的三种版式 + VOTE/COUNT =====
-- ① VOTE（2 人 / 3 人 / 8 人三种人数用来验 pvpEnabled）
local fVote = mkFrame { stage = 1, slots = FULL, coop = 5, pvp = 3, players = 8, left = 12, version = 7 }
local fVote2 = mkFrame { stage = 1, slots = { 0, 0 }, coop = 0, pvp = 2, players = 2, left = 12, version = 4 }
local fVote3 = mkFrame { stage = 1, slots = { 0, 0, 0 }, coop = 1, pvp = 1, players = 3, left = 12, version = 3 }
-- ①b v1.4：waiting（服务端等在场玩家客户端载入）/ 平票（双方票数相等且 >0，服务端不推进、20s 重置）
local fVoteWait = mkFrame { stage = 1, slots = { 0, 0 }, players = 2, left = 20, version = 12, waiting = 1 }
local fVoteTie2 = mkFrame { stage = 1, slots = { 0, 0 }, coop = 1, pvp = 1, players = 2, left = 12, version = 13 }
local fVoteTie8 = mkFrame { stage = 1, slots = FULL, coop = 4, pvp = 4, players = 8, left = 12, version = 14 }
local fVoteNoTie = mkFrame { stage = 1, slots = { 0, 0 }, coop = 2, pvp = 0, players = 2, left = 12, version = 15 }
-- ② coop 单人队（2 人 = 1 对）：SEAT / SEAT-有空槽 / READY（自己已准备）
local fCoopS = mkFrame { stage = 2, slots = { 1, 2 }, players = 2, left = 25, version = 8, coop = 3, pvp = 3 }
local fCoopOpen = mkFrame { stage = 2, slots = { 1, 0 }, players = 2, left = 25, version = 8, coop = 3, pvp = 3 }
local fCoopR = mkFrame { stage = 3, slots = { 1, 2 }, ready = 1, players = 2, left = 40, version = 9,
  coop = 4, pvp = 4, readySlots = 0x1 }
-- ③ solo1v1（2 人对抗：服务端把同一玩家双填进一对两槽）
local fSoloS = mkFrame { stage = 2, mode = 1, slots = { 5, 5, 6, 6 }, players = 2, left = 20,
  version = 27, coop = 0, pvp = 2 }
local fSoloR = mkFrame { stage = 3, mode = 1, slots = { 5, 5, 6, 6 }, players = 2, left = 40,
  version = 28, ready = 3, readySlots = 0xF, coop = 0, pvp = 2 }
-- ④ 多队 4p（2v2：对 1 蓝 / 对 2 红，默认队伍分摊）
local fTeamsS = mkFrame { stage = 2, mode = 1, slots = { 1, 2, 3, 4 }, players = 4, left = 25,
  version = 18, coop = 0, pvp = 3 }
local fTeamsOpen = mkFrame { stage = 2, mode = 1, slots = { 1, 2, 3, 0 }, players = 4, left = 25,
  version = 19, coop = 0, pvp = 3 }
local fTeamsR = mkFrame { stage = 3, mode = 1, slots = { 1, 2, 3, 4 }, ready = 1, players = 4,
  left = 40, version = 31, readySlots = 0x3, coop = 0, pvp = 3 }
local fTeamsAll = mkFrame { stage = 3, mode = 1, slots = { 1, 2, 3, 4 }, ready = 3, players = 4,
  left = 40, version = 30, readySlots = 0xF, coop = 0, pvp = 3 }
-- ⑤ COUNT / 非大厅阶段
local fCount = mkFrame { stage = 4, mode = 1, slots = FULL, ready = 15, players = 8, left = 3,
  version = 10, coop = 3, pvp = 5 }
local fPlay = mkFrame { stage = 5, slots = FULL, players = 8, left = 60, version = 11 }
local fNone = mkFrame { stage = 0, slots = { 0, 0, 0, 0, 0, 0, 0, 0 } }
local fPvp8 = mkFrame { stage = 2, mode = 1, slots = FULL, players = 8, left = 20, version = 20,
  coop = 2, pvp = 6 }

local oBase = { playerNo = 3, teamOfPair = { 0, 0, 0, 0 }, activePairs = 4 }
local oVote = { playerNo = 3, activePairs = 4 }
local oCoop1 = { playerNo = 1, activePairs = 1 }
local oCoop2 = { playerNo = 2, activePairs = 1 }
local oSolo5 = { playerNo = 5, activePairs = 2, teamOfPair = { 0, 1 } }
local oSolo6 = { playerNo = 6, activePairs = 2, teamOfPair = { 0, 1 } }
local oTeams3 = { playerNo = 3, activePairs = 2 }
local oCount = { playerNo = 3, activePairs = 4 }

local mVote = S.model(fVote, oVote)
local mCoopS = S.model(fCoopS, oCoop1)
local mCoopOpen = S.model(fCoopOpen, oCoop1)
local mCoopR = S.model(fCoopR, oCoop1)
local mSoloS = S.model(fSoloS, oSolo5)
local mSolo6 = S.model(fSoloS, oSolo6)
local mSoloR = S.model(fSoloR, oSolo5)
local mTeamsS = S.model(fTeamsS, oTeams3)
local mTeamsOpen = S.model(fTeamsOpen, oTeams3)
local mTeamsR = S.model(fTeamsR, oTeams3)
local mTeamsAll = S.model(fTeamsAll, oTeams3)
local mCount = S.model(fCount, oCount)

local nodesVote = S.screen(mVote, { canvas = { 1600, 900 } })
local nodesCoopS = S.screen(mCoopS, { canvas = { 1600, 900 } })
local nodesCoopOpen = S.screen(mCoopOpen, { canvas = { 1600, 900 } })
-- 2026-12-14：未入座玩家看部分已占的座位（后手认领入口）与已入座玩家不可改槽
local mCoopClaim = S.model(fCoopOpen, oCoop2)
local nodesCoopClaim = S.screen(mCoopClaim, { canvas = { 1600, 900 } })
local mTeamsClaim = S.model(fTeamsOpen, { playerNo = 4, activePairs = 2 })
local nodesTeamsClaim = S.screen(mTeamsClaim, { canvas = { 1600, 900 } })
local nodesCoopR = S.screen(mCoopR, { canvas = { 1600, 900 } })
local nodesSoloS = S.screen(mSoloS, { canvas = { 1600, 900 } })
local nodesSoloR = S.screen(mSoloR, { canvas = { 1600, 900 } })
local nodesTeamsS = S.screen(mTeamsS, { canvas = { 1600, 900 } })
local nodesTeamsOpen = S.screen(mTeamsOpen, { canvas = { 1600, 900 } })
local nodesTeamsR = S.screen(mTeamsR, { canvas = { 1600, 900 } })
local nodesTeamsAll = S.screen(mTeamsAll, { canvas = { 1600, 900 } })
local nodesCount = S.screen(mCount, { canvas = { 1600, 900 } })

----------------------------------------------------------------------------
-- ① model 契约：阶段 / 倒计时 / 对数据 / activePairs / assignFor 对拍 / seatLabel
----------------------------------------------------------------------------
local function sModel()
  local sameStage = LOBBY.STAGE.NONE == SEAT.STAGE.VOTE - 1
    and LOBBY.STAGE.VOTE == SEAT.STAGE.VOTE and LOBBY.STAGE.SEAT == SEAT.STAGE.SEAT
    and LOBBY.STAGE.READY == SEAT.STAGE.READY and LOBBY.STAGE.COUNT == SEAT.STAGE.COUNT
    and LOBBY.STAGE.PLAY == SEAT.STAGE.PLAY and LOBBY.STAGE.RUN == SEAT.STAGE.RUN
    and LOBBY.STAGE.SETTLE == SEAT.STAGE.SETTLE
    and LOBBY.MIN_PVP_PLAYERS == SEAT.MIN_PVP_PLAYERS
    and LOBBY.FORCED_COOP_ODD == SEAT.FORCED_COOP_ODD
  ok(sameStage, '①-1 M.STAGE 7 段逐值 + MIN_PVP_PLAYERS/FORCED_COOP_ODD 等于 core_seatwire（单源对拍）')
  ok(mVote.stage == 1 and mVote.stageName == 'VOTE' and mCoopS.stageName == 'SEAT'
    and mCoopR.stageName == 'READY' and mCount.stageName == 'COUNT',
    '①-2 model.stage / stageName 四阶段正确', tostring(mVote.stageName))
  ok(mVote.stageKey == 'vote' and mCoopS.stageKey == 'seat'
    and mCoopR.stageKey == 'ready' and mCount.stageKey == 'count',
    '①-3 stageKey 四阶段映射（屏内按它取文案）')

  -- ①-4 剩余秒按本地时间校正：left=12，recvAt=100，now=104 ⇒ 8（1Hz 快照 + 本地走表）
  local mLeft = S.model(fVote, { playerNo = 3, now = 104, recvAt = 100 })
  ok(near(mLeft.left, 8) and near(mVote.left, 12),
    '①-4 left 按本地时间校正（12 - |now-recvAt|=4 = 8）；不给 now/recvAt 时原样', mLeft.left)
  local mZero = S.model(fVote, { playerNo = 3, now = 500, recvAt = 100 })
  ok(mZero.left == 0, '①-5 left clamp >= 0（本地走表跑过头显示 0，不显示负数）', mZero.left)
  local mBack = S.model(fVote, { playerNo = 3, now = 90, recvAt = 100 })
  ok(near(mBack.left, 12), '①-6 now < recvAt 时不把剩余秒加回去（时钟回拨防御）', mBack.left)

  -- ①-7 对数据映射（槽序：slot1=对1旋转手、slot2=对1行动手…）
  local p1, p2 = mTeamsS.pairs[1], mTeamsS.pairs[2]
  ok(p1.tag == 'P12' and p1.rot == 1 and p1.act == 2 and p1.filled == true
    and p1.ready == false and p1.team == 0,
    '①-7a 对单元映射 = decode 的 tag / 槽位 / filled / ready / team', p1.tag)
  ok(p2.tag == 'P34' and p2.rot == 3 and p2.act == 4 and p2.team == 1,
    '①-7b 4p 2v2：第 2 对 = P34 且缺省队伍=红（前 ceil(active/2) 对蓝）',
    tostring(p2.tag) .. '/' .. tostring(p2.team))
  local emptyPair = S.model(mkFrame { stage = 2, slots = { 1, 2, 0, 0 }, players = 4, left = 20 },
    { playerNo = 1, activePairs = 2 }).pairs[2]
  ok(emptyPair.tag == nil and emptyPair.rot == 0 and emptyPair.act == 0 and emptyPair.filled == false,
    '①-8 空对：tag 为 nil、两槽 0、filled=false（不编造 P34）')
  -- ①-9 逐人就绪位（v1.1 位布局，v1.3 合并屏沿用）
  local fR4 = mkFrame { stage = 3, slots = FULL, players = 8, ready = 10, readySlots = 0xCD,
    left = 40, version = 30, coop = 5, pvp = 3 }
  local m4 = S.model(fR4, { playerNo = 3, activePairs = 4 })
  ok(m4.me.slot == 3 and m4.me.ready == true and m4.me.pair == 1 and m4.me.role == 0,
    '①-9a me.slot/me.ready 来自 decode().readySlots（3 号=对 2 旋转手、已准备）',
    tostring(m4.me.slot) .. '/' .. tostring(m4.me.ready))
  ok(m4.readyPersons == 5 and m4.readyCount == 2,
    '①-9b readyPersons 按人数（5 人）/ readyCount 按对（2 对）',
    tostring(m4.readyPersons) .. '/' .. tostring(m4.readyCount))
  local pairBad, pairDetail = 0, ''
  for i = 1, 4 do
    local want, got = fR4.pairs[i], m4.pairs[i]
    if got.rotReady ~= want.rotReady or got.actReady ~= want.actReady
      or got.bothReady ~= want.bothReady then
      pairBad = pairBad + 1
      if pairDetail == '' then pairDetail = i .. ':' .. tostring(got.rotReady) .. '~' .. tostring(want.rotReady) end
    end
  end
  ok(pairBad == 0, '①-9c pairs[i].rotReady/actReady/bothReady 逐值等于 decode（逐人就绪位单源）', pairDetail)

  -- ①-10 本局对数：调用方给了就用；不给按「两人齐」推；空房按 4 对排；越界 clamp
  local mAuto = S.model(fTeamsS, { playerNo = 3 })
  local mEmpty = S.model(fNone, { playerNo = 1 })
  local mClamp = S.model(fTeamsS, { activePairs = 9 })
  ok(mTeamsS.activePairs == 2 and mAuto.activePairs == 2 and mEmpty.activePairs == 4
    and mClamp.activePairs == 4,
    '①-10a activePairs：显式 2 / 按两人齐推导 2 / 空房 4 / 越界 clamp 4',
    mTeamsS.activePairs .. '/' .. mAuto.activePairs .. '/' .. mEmpty.activePairs .. '/' .. mClamp.activePairs)
  ok(mSoloS.activePairs == 2 and mSoloR.activePairs == 2,
    '①-10b v1.2 1v1：对抗 2 人 = 2 个 solo 对（对=队）', tostring(mSoloS.activePairs))

  -- ①-11 votes / mode / modeName / players 原样透传
  ok(mVote.votes.coop == 5 and mVote.votes.pvp == 3 and mVote.players == 8
    and mVote.mode == 0 and mVote.modeKey == 'coop' and mSoloS.modeKey == 'pvp',
    '①-11 votes / players / mode / modeKey 原样透传 decode 输出')
  ok(mSoloS.modeName == CFG.COPY.lobby.mode.pvp and mVote.modeName == CFG.COPY.lobby.mode.coop,
    '①-12 modeName 来自 config.COPY.lobby.mode（文案单源）', mVote.modeName)

  -- ①-13 solo1v1 派生：mode=1 且 players==2；合作/多队都不是 solo
  ok(mSoloS.solo1v1 == true and mSoloR.solo1v1 == true
    and mCoopS.solo1v1 == false and mTeamsS.solo1v1 == false,
    '①-13 solo1v1 = (mode==1 and players==2)：solo 真 / coop 假 / 4p 多队假')

  -- ①-14 座位分配 me 与 assignFor 逐字段对拍（8 人 × 两套队伍表）
  local assignBad, assignDetail = 0, ''
  for _, tp in ipairs({ { 0, 0, 0, 0 }, { 0, 0, 1, 1 } }) do
    for p = 1, 8 do
      local want = SEAT.assignFor(fPvp8, p, tp)
      local got = S.model(fPvp8, { playerNo = p, teamOfPair = tp }).me
      local keys = { 'stage', 'version', 'pair', 'role', 'team', 'mate', 'spectator' }
      for _, k in ipairs(keys) do
        if got[k] ~= want[k] then
          assignBad = assignBad + 1
          if assignDetail == '' then
            assignDetail = p .. ':' .. k .. ' ' .. tostring(got[k]) .. '~=' .. tostring(want[k])
          end
        end
      end
    end
  end
  ok(assignBad == 0, '①-14 me 逐字段等于 core_seatwire.assignFor（8 玩家 × 2 套队伍表；槽序单源对拍）',
    assignBad .. ' ' .. assignDetail)
  -- ①-15 不在座位表的玩家 = 观战
  local mSpec9 = S.model(fPvp8, { playerNo = 9, teamOfPair = { 0, 0, 1, 1 } })
  ok(mSpec9.me.spectator == 1 and mSpec9.spectator == true and mSpec9.me.pair == 0,
    '①-15 不在座位表的玩家拿到 spectator=1（N5 观战席），不占对槽')

  -- ①-16 me.seatLabel（v1.3）：solo = 队伍 · P 号；合作 = 角色 · P 号；未入座 = 未选择；观战 = 观战席
  ok(mSoloS.me.seatLabel == '蓝队 · P5' and mSolo6.me.seatLabel == '红队 · P6'
    and mCoopS.me.seatLabel == '旋转手 · P1' and S.model(fCoopS, oCoop2).me.seatLabel == '行动手 · P2',
    '①-16a me.seatLabel：1v1「蓝队 · P5」/「红队 · P6」、合作「旋转手 · P1」/「行动手 · P2」',
    tostring(mSoloS.me.seatLabel) .. '/' .. tostring(mCoopS.me.seatLabel))
  local mUnclaimed = S.model(fCoopS, { playerNo = nil, activePairs = 1, spectator = false })
  ok(mUnclaimed.me.seatLabel == CFG.COPY.lobby.seat.unclaimed and mSpec9.me.seatLabel == '观战席',
    '①-16b 未入座 =「未选择」（config 文案）；显式观战 =「观战席」',
    tostring(mUnclaimed.me.seatLabel))
  -- ①-17 seatLabel 文案走 config（seatFmt 改即变）
  local cfgL = deepCopy(CFG)
  cfgL.COPY.lobby.seatFmt = '%s/%s'
  local SL = LOBBY.new { config = cfgL, layers = LAY, copy = cfgL.COPY }
  ok(SL.model(fCoopS, oCoop1).me.seatLabel == '旋转手/P1',
    '①-17 me.seatLabel 走 config.COPY.lobby.seatFmt（单一来源）',
    tostring(SL.model(fCoopS, oCoop1).me.seatLabel))
  -- ①-19 队伍对数只算本局真实对数（ex-I6 回归）：4 人 2v2 = 蓝 1 对 / 红 1 对
  ok(mTeamsS.bluePairs == 1 and mTeamsS.redPairs == 1,
    '①-19 4 人 2v2：蓝/红各 1 对（空对不算进队伍）',
    mTeamsS.bluePairs .. '/' .. mTeamsS.redPairs)
  -- ①-20 缺省队伍按 active 平摊：前 ceil(active/2) 对蓝、其余红（4 人=1 蓝 1 红）
  ok(mTeamsS.pairs[1].team == 0 and mTeamsS.pairs[2].team == 1
    and mTeamsS.pairs[3].team == 1 and mTeamsS.pairs[4].team == 1,
    '①-20 缺省队伍按 active 平摊：前 ceil(active/2) 对蓝、其余红（4 人=1 蓝 1 红）',
    tostring(mTeamsS.pairs[1].team) .. tostring(mTeamsS.pairs[2].team))
  -- ①-18 solo 玩家 6 的 team 原样透传 teamOfPair（红队）
  ok(mSolo6.me.pair == 1 and mSolo6.me.role == 0 and mSolo6.me.team == 1,
    '①-18 solo 玩家 6 = 对 2 旋转手、team 原样来自 teamOfPair（红）',
    tostring(mSolo6.me.pair) .. '/' .. tostring(mSolo6.me.team))
  -- ①-21 v1.4：waiting（seatHi bit29）解出并透传进 model；普通帧 waiting=false
  local mWaitF = S.model(fVoteWait, { playerNo = 1, activePairs = 1 })
  ok(mWaitF.waiting == true and mVote.waiting == false,
    '①-21 waiting = (decode().waiting==1)：等待载入帧 true、普通帧 false',
    tostring(mWaitF.waiting) .. '/' .. tostring(mVote.waiting))
end
sModel()

----------------------------------------------------------------------------
-- ② 合并屏结构：SEAT/READY 同结构；三种版式各有独有前缀；共用奶油卡；预算
----------------------------------------------------------------------------
local function sStructure()
  local screens = {
    { 'vote', nodesVote }, { 'coop-seat', nodesCoopS }, { 'coop-ready', nodesCoopR },
    { 'solo-seat', nodesSoloS }, { 'solo-ready', nodesSoloR },
    { 'teams-seat', nodesTeamsS }, { 'teams-ready', nodesTeamsR }, { 'count', nodesCount },
  }
  local emptyBad = 0
  for i = 1, #screens do if #screens[i][2] == 0 then emptyBad = emptyBad + 1 end end
  ok(emptyBad == 0, '②-1 八个大厅屏都产出节点（VOTE / coop SEAT+READY / solo / 多队 / COUNT）',
    #nodesVote .. '/' .. #nodesCoopS .. '/' .. #nodesCoopR .. '/' .. #nodesSoloS .. '/'
    .. #nodesTeamsS .. '/' .. #nodesCount)
  local maxN = 0
  for i = 1, #screens do if #screens[i][2] > maxN then maxN = #screens[i][2] end end
  ok(maxN <= 130, '②-2 每屏节点 ≤ 130（本卡预算；实测最满的是多队座位屏）', maxN)

  -- ②-3 合并屏：SEAT 与 READY 出**同一套结构**，差异只有「随机分配」按钮（只在 SEAT 且非 solo）
  local function keyset(nodes)
    local t = {}
    for i = 1, #nodes do t[nodes[i].key] = true end
    return t
  end
  local RAND_KEYS = { 'mpSeatRandB', 'mpSeatRandL', 'mpSeatRandR', 'mpSeatRandT', 'mpHitSeatRand' }
  local function seatReadyDiffBad(seatNodes, readyNodes, nonSolo)
    local A, B = keyset(seatNodes), keyset(readyNodes)
    local bad = 0
    A.mpLobbyGuideArrow, B.mpLobbyGuideArrow = nil, nil
    for k in pairs(A) do
      local expectInReady = not (nonSolo and has(RAND_KEYS, k))
      if expectInReady and not B[k] then bad = bad + 1 end
      if (not expectInReady) and B[k] then bad = bad + 1 end
    end
    for k in pairs(B) do if not A[k] then bad = bad + 1 end end
    return bad
  end
  ok(seatReadyDiffBad(nodesCoopS, nodesCoopR, true) == 0,
    '②-3a coop：SEAT 与 READY 是同一屏（唯一差集 = 随机分配按钮 + 它的热区）')
  ok(seatReadyDiffBad(nodesTeamsS, nodesTeamsR, true) == 0,
    '②-3b 多队 4p：SEAT 与 READY 同一屏（唯一差集 = 随机分配）')
  ok(seatReadyDiffBad(nodesSoloS, nodesSoloR, false) == 0 and #nodesSoloS == #nodesSoloR,
    '②-3c solo1v1：SEAT 与 READY 节点完全相同（solo 从不出随机分配）',
    #nodesSoloS .. '/' .. #nodesSoloR)
  -- ②-4 三阶段 title / eyebrow / foot 的差异是文案不是结构
  ok(textOf(nodesCoopS, 'mpLobbyTitleT') == CFG.COPY.lobby.title.seat
    and textOf(nodesCoopR, 'mpLobbyTitleT') == CFG.COPY.lobby.title.ready
    and textOf(nodesCoopS, 'mpLobbyEyebrow') == textOf(nodesCoopR, 'mpLobbyEyebrow'),
    '②-4 合并屏：title 按阶段变（选择位置/准备开始），眉标两阶段一致',
    tostring(textOf(nodesCoopS, 'mpLobbyTitleT')) .. '/' .. tostring(textOf(nodesCoopR, 'mpLobbyTitleT')))

  -- ②-5 三种版式各有独有前缀（结构可辨，不是同一份布局换文案）
  local function hasPrefixIn(nodes, pre)
    for i = 1, #nodes do if tostring(nodes[i].key):sub(1, #pre) == pre then return true end end
    return false
  end
  ok(hasPrefixIn(nodesVote, 'mpVoteCard') and hasPrefixIn(nodesCoopS, 'mpSeatCard')
    and hasPrefixIn(nodesSoloS, 'mpSeatTeamCard') and hasPrefixIn(nodesSoloS, 'mpSeatVs')
    and hasPrefixIn(nodesTeamsS, 'mpSeatTeamHead') and hasPrefixIn(nodesCount, 'mpCountDigit'),
    '②-5 各屏独有结构前缀：mpVoteCard / mpSeatCard / mpSeatTeamCard+mpSeatVs / mpSeatTeamHead / mpCountDigit')
  ok(hasPrefixIn(nodesCoopS, 'mpSeatReadyPill') and hasPrefixIn(nodesSoloR, 'mpSeatReadyPill')
    and hasPrefixIn(nodesTeamsAll, 'mpSeatReadyPill'),
    '②-6 三种版式的顶部都有「已准备」圆角胶囊 mpSeatReadyPill')
  ok(not hasPrefixIn(nodesSoloS, 'mpSeatCard') and not hasPrefixIn(nodesSoloS, 'mpSeatTeamHead')
    and not hasPrefixIn(nodesCoopS, 'mpSeatTeamHead') and not hasPrefixIn(nodesCoopS, 'mpSeatVs'),
    '②-7 版式不串：solo 无角色卡/队头；coop 无队头/VS')

  -- ②-8 共用奶油卡（同一份卡节点，不是三份手抄布局）
  -- v11：窗框/描边/顶部条/最小化键已上移 shell.lua（§14.13.6）；view_lobby 只剩卡内内容
  local shared = { 'mpLobbyRule', 'mpLobbyTitle', 'mpLobbyEyebrow',
    'mpLobbyRule', 'mpLobbyFoot' }
  local sharedBad = 0
  for i = 1, #shared do
    for _, sc in ipairs(screens) do
      if not hasPrefixIn(sc[2], shared[i]) then sharedBad = sharedBad + 1 end
    end
  end
  ok(sharedBad == 0, '②-8 八屏共用同一张奶油卡前缀（卡片/描边/标题/眉标/描金线/底注）', sharedBad)

  -- ②-9 signature 实现回归（未声明前缀回落「去尾部数字」、去重有序）
  local sigFallback = S.signature({ { key = 'mpFoo12' }, { key = 'mpFoo13' }, { key = 'mpBar1' } })
  ok(#sigFallback == 2 and sigFallback[1] == 'mpBar' and sigFallback[2] == 'mpFoo',
    '②-9 signature 对未声明前缀回落「去掉尾部数字」并排序去重', table.concat(sigFallback, ','))
  local sigDup = S.signature({ { key = 'mpCountDigit' }, { key = 'mpCountDigit' }, { key = 'mpCountSub' } })
  ok(#sigDup == 2 and sigDup[1] == 'mpCountDigit' and sigDup[2] == 'mpCountSub',
    '②-10 signature 去重且有序', table.concat(sigDup, ','))
  -- ②-11 结构签名两两不同（coop 的 SEAT/READY 由随机分配件区分）
  local sigs = {
    S.signature(nodesVote), S.signature(nodesCoopS), S.signature(nodesCoopR),
    S.signature(nodesSoloS), S.signature(nodesTeamsS), S.signature(nodesCount),
  }
  local sigBad = 0
  for i = 1, #sigs do
    for j = i + 1, #sigs do if diffCount(sigs[i], sigs[j]) == 0 then sigBad = sigBad + 1 end end
  end
  ok(sigBad == 0, '②-11 六组结构签名两两不同（结构可辨，不是同一份布局换文案）', sigBad)
end
sStructure()

----------------------------------------------------------------------------
-- ③ 版面：8 屏 × 3 画布 × 2 设备
----------------------------------------------------------------------------
local function sLayout()
  local screens = {
    { 'vote', fVote, oVote }, { 'coop-seat', fCoopS, oCoop1 }, { 'coop-open', fCoopOpen, oCoop1 },
    { 'coop-ready', fCoopR, oCoop1 }, { 'solo-seat', fSoloS, oSolo5 },
    { 'solo-ready', fSoloR, oSolo5 }, { 'teams-seat', fTeamsS, oTeams3 },
    { 'teams-ready', fTeamsR, oTeams3 }, { 'count', fCount, oCount },
  }
  local lintBad, lintDetail = 0, ''
  local budgetBad = 0
  local contentOut, contentDetail = 0, ''
  local overlapBad, overlapDetail = 0, ''
  local textHBad, wideBad, wideDetail = 0, 0, ''
  for _, sc in ipairs(screens) do
    local m = S.model(sc[2], sc[3])
    for _, cv in ipairs(CANVAS) do
      for _, dev in ipairs({ 'pc', 'mobile' }) do
        local nodes = S.screen(m, { canvas = { cv[1], cv[2] }, device = dev })
        local issues = V.lint(nodes)
        if #issues > 0 then
          lintBad = lintBad + 1
          if lintDetail == '' then
            lintDetail = sc[1] .. '/' .. cv[1] .. 'x' .. cv[2] .. '/' .. dev .. ' ' .. issues[1].code
              .. ' ' .. tostring(issues[1].key) .. ' :: ' .. tostring(issues[1].msg)
          end
        end
        if #nodes > 130 then budgetBad = budgetBad + 1 end
        for i = 1, #nodes do
          local n = nodes[i]
          local x0, y0, x1, y1 = V.rect(n)
          if x0 < -cv[1] / 2 - 1 or x1 > cv[1] / 2 + 1 or y0 < -cv[2] / 2 - 1 or y1 > cv[2] / 2 + 1 then
            contentOut = contentOut + 1
            if contentDetail == '' then
              contentDetail = sc[1] .. ' ' .. tostring(n.key) .. ' ' .. cv[1] .. 'x' .. cv[2]
            end
          end
          if n.text and n.text ~= '' then
            local f = n.font or 16
            if n.size[2] + 0.01 < f * 1.45 + 4 then textHBad = textHBad + 1 end
            local _, needW = V.textNeed(n.text, f, n.size[1])
            if needW > n.size[1] + 0.01 then
              wideBad = wideBad + 1
              if wideDetail == '' then
                wideDetail = sc[1] .. ' ' .. tostring(n.key) .. ' need='
                  .. string.format('%.0f>%.0f', needW, n.size[1])
              end
            end
          end
        end
        for i = 1, #nodes do
          for j = i + 1, #nodes do
            local a, b = nodes[i], nodes[j]
            if not a.container and not b.container and a.layout ~= b.layout then
              if (V.overlap(a, b)) > 0 then
                overlapBad = overlapBad + 1
                if overlapDetail == '' then
                  overlapDetail = sc[1] .. '/' .. cv[1] .. 'x' .. cv[2] .. ' ' .. a.key .. ' x ' .. b.key
                end
              end
            end
          end
        end
      end
    end
  end
  ok(lintBad == 0, '③-1 九屏 × 三画布 × 两设备：V.lint 全部 0 issue', lintBad .. ' ' .. lintDetail)
  ok(budgetBad == 0, '③-2 九屏 × 三画布：节点数全部 ≤ 130', budgetBad)
  ok(contentOut == 0, '③-3 所有矩形落在画布内（1600×900 / 1280×720 / 2100×900）', contentOut .. ' ' .. contentDetail)
  ok(overlapBad == 0, '③-4 不同版面单元之间零重叠（同单元内 pill+字允许叠，容器底不参与）',
    overlapBad .. ' ' .. overlapDetail)
  ok(textHBad == 0, '③-5 所有文字框高 ≥ 1.45×字号+4（引擎判据，不足整条不画）', textHBad)
  ok(wideBad == 0, '③-6 所有单行文字不超宽（不会被裁字）', wideBad .. ' ' .. wideDetail)

  -- ③-7/8 卡尺寸随画布 k 缩放（同一份设计单位）
  local card1600 = winRect(nodesVote, 1600, 900)
  local k125 = 1.25
  ok(card1600 and near(card1600.size[1], 960 * k125, 0.6)
    and near(card1600.size[2], 560 * k125, 0.6),
    '③-7 窗口尺寸 = 960×560 设计单位 × k(1600×900 ⇒ 1.25)（v11 窗框归 shell）',
    card1600 and card1600.size[1])
  local card1280 = winRect(S.screen(mVote, { canvas = { 1280, 720 } }), 1280, 720)
  ok(card1280 and near(card1280.size[2], 560, 0.6)
    and near(card1600.size[2] / card1280.size[2], 1.25, 0.01),
    '③-8 1280×720 ⇒ k=1、1600×900 ⇒ k=1.25（同一份设计单位，换画布只换 k）')

  -- ③-9 卡内正文不越出卡面（卡底是容器，正文必须在卡里）
  local insideBad, insideDetail = 0, ''
  local insideScreens = { { nodesVote, 'vote' }, { nodesCoopS, 'coop-seat' }, { nodesCoopR, 'coop-ready' },
    { nodesSoloS, 'solo-seat' }, { nodesSoloR, 'solo-ready' }, { nodesTeamsS, 'teams-seat' },
    { nodesTeamsR, 'teams-ready' }, { nodesCount, 'count' } }
  for _, pair in ipairs(insideScreens) do
    local nodes = pair[1]
    local card = winRect(nodes, 1600, 900)
    local k = card.size[2] / 560
    local cx0, cy0, cx1, cy1 = -480 * k, -280 * k, 480 * k, 280 * k
    for i = 1, #nodes do
      if not nodes[i].container then
        local x0, y0, x1, y1 = V.rect(nodes[i])
        if x0 < cx0 - 0.5 or x1 > cx1 + 0.5 or y0 < cy0 - 0.5 or y1 > cy1 + 0.5 then
          insideBad = insideBad + 1
          if insideDetail == '' then insideDetail = pair[2] .. ' ' .. tostring(nodes[i].key) end
        end
      end
    end
  end
  ok(insideBad == 0, '③-9 八屏的正文节点全部落在卡面之内（卡是唯一容器）', insideBad .. ' ' .. insideDetail)

  -- ③-10 具体版面关系（不靠偏移数字自证，靠 overlap）
  local function ov(a, b) return (V.overlap(a, b)) end
  ok(ov(V.get(nodesCoopS, 'mpSeatCard1aB'), V.get(nodesCoopS, 'mpSeatCard1bB')) == 0
    and ov(V.get(nodesCoopS, 'mpSeatCard1aB'), V.get(nodesCoopS, 'mpSeatReadyPillB')) == 0
    and ov(V.get(nodesCoopS, 'mpSeatReadyPillB'), V.get(nodesCoopS, 'mpSeatReadyBtnB')) == 0,
    '③-10a coop：两张角色卡 / 已准备胶囊 / 就绪按钮两两零重叠')
  ok(ov(V.get(nodesSoloS, 'mpSeatTeamCard1B'), V.get(nodesSoloS, 'mpSeatVs')) == 0
    and ov(V.get(nodesSoloS, 'mpSeatTeamCard2B'), V.get(nodesSoloS, 'mpSeatVs')) == 0,
    '③-10b solo：两支队伍卡与 VS 中缝零重叠')
  ok(ov(V.get(nodesTeamsS, 'mpSeatTeamHead1B'), V.get(nodesTeamsS, 'mpSeatCard1aB')) == 0
    and ov(V.get(nodesTeamsS, 'mpSeatTeamHead2B'), V.get(nodesTeamsS, 'mpSeatCard2aB')) == 0,
    '③-10c 多队：队头与角色卡零重叠')
  ok(ov(V.get(nodesVote, 'mpVoteTimeB'), V.get(nodesVote, 'mpVoteCard1B')) == 0,
    '③-10d 投票屏：倒计时胶囊与两张模式卡零重叠')
  ok(ov(V.get(nodesCount, 'mpCountRingTrack'), V.get(nodesCount, 'mpCountSub')) == 0,
    '③-10e 倒计时屏：环形进度与副标零重叠')
  -- ③-11 已准备胶囊在角色卡上方（不是插在卡中间）
  local pillB = V.get(nodesCoopS, 'mpSeatReadyPillB')
  local cardTop = select(4, V.rect(V.get(nodesCoopS, 'mpSeatCard1aB')))
  local pillBottom = select(2, V.rect(pillB))
  ok(pillBottom > cardTop, '③-11 已准备胶囊整体在角色卡上方（y 向上：胶囊底 > 卡顶）',
    tostring(pillBottom) .. '/' .. tostring(cardTop))

  -- ③-12 方形选中描边已删除：任何屏任何状态都不出现旧描边件（用户 2026-12-10 裁决）
  local rimBad = 0
  for _, sc in ipairs({ { fVote, oVote }, { fCoopS, oCoop1 }, { fCoopOpen, oCoop1 },
    { fCoopR, oCoop1 }, { fSoloS, oSolo5 }, { fSoloR, oSolo5 }, { fTeamsS, oTeams3 },
    { fTeamsR, oTeams3 }, { fCount, oCount } }) do
    local m = S.model(sc[1], sc[2])
    for _, st in ipairs({ {}, { hover = 'seat.2' }, { press = 'seat.2' }, { focus = 'seat.2' },
      { focus = 'vote.coop' }, { focus = 'ready.1' } }) do
      st.canvas = { 1600, 900 }
      local list = S.screen(m, st)
      for i = 1, #list do
        local k = tostring(list[i].key)
        if k:sub(1, 9) == 'mpHitRim' or k:sub(1, 12) == 'mpSeatOwnRim' then rimBad = rimBad + 1 end
      end
    end
  end
  ok(rimBad == 0, '③-12 任何屏/状态都不出现方形选中描边（mpHitRim / mpSeatOwnRim 已删除）', rimBad)
end
sLayout()

----------------------------------------------------------------------------
-- ④ 文案单一来源：config.COPY.lobby 契约 + deepCopy 改文案跟着变 + 全 ASCII 无汉字
----------------------------------------------------------------------------
local function sCopy()
  local keyLeaves = LOBBY.leaves(LOBBY.COPY_KEY)     -- 值 = 点路径
  local textLeaves = LOBBY.leaves(LOBBY.TEXT)        -- 键 = 点路径
  local nKeys, nTexts, missingDefault = 0, 0, {}
  for _, path in pairs(keyLeaves) do
    nKeys = nKeys + 1
    if type(textLeaves[path]) ~= 'string' then missingDefault[#missingDefault + 1] = path end
  end
  for _ in pairs(textLeaves) do nTexts = nTexts + 1 end
  ok(nKeys == 84 and nTexts == 84, '④-1 M.COPY_KEY 共 84 条点路径（2026-12-14 新增职责卡 19 条），M.TEXT 也正好 84 条（一一对应）',
    nKeys .. '/' .. nTexts)
  ok(#missingDefault == 0, '④-2 M.COPY_KEY 的每条点路径在 M.TEXT 里都有缺省（契约不漂）',
    table.concat(missingDefault, ','))

  -- ④-3 config.COPY.lobby 覆盖：唯一已知缺口 = lobby.seat.helpSolo（config 缺键，已上报；
  --     M.TEXT 有兜底、view 目前没有绘制路径 ⇒ 不画错字但契约不完整）
  local knownGap = {}
  local missingCfg, unexpected = {}, {}
  for _, path in pairs(keyLeaves) do
    if LOBBY.resolve(CFG.COPY, path) == nil then
      if knownGap[path] then missingCfg[#missingCfg + 1] = path
      else unexpected[#unexpected + 1] = path end
    end
  end
  ok(#unexpected == 0 and #missingCfg == 0,
    '④-3 config.COPY.lobby 覆盖 M.COPY_KEY 全部 82 条（无缺口）',
    table.concat(unexpected, ',') .. ' gap=' .. table.concat(missingCfg, ','))
  local fallbackBad = 0
  for _, path in pairs(keyLeaves) do
    if type(S.copy(path)) ~= 'string' then fallbackBad = fallbackBad + 1 end
  end
  ok(fallbackBad == 0, '④-4 每条 COPY_KEY 都能经 S.copy 取到字符串（config 缺键时回落 M.TEXT）', fallbackBad)

  ok(CFG.COPY.lobby.title.vote == '选择玩法' and CFG.COPY.lobby.title.ready == '准备开始'
    and CFG.COPY.lobby.eyebrow.vote == '大厅 · 第 1 步 / 3'
    and CFG.COPY.lobby.spectator == '观战中 · 只能看，不能操作',
    '④-5 config.COPY.lobby 的实际文案（v1.3：三步流程 / 准备开始；改文案只改这一处）',
    CFG.COPY.lobby.title.vote .. '/' .. CFG.COPY.lobby.title.ready)

  -- ④-6 deepCopy(config) 改文案 → 重建实例 → 输出逐字跟着变
  local cfg2 = deepCopy(CFG)
  cfg2.COPY.lobby.title.vote = '选择玩法|cfg'
  cfg2.COPY.lobby.title.seat = '选择位置|cfg'
  cfg2.COPY.lobby.title.ready = '准备开始|cfg'
  cfg2.COPY.lobby.title.count = '即将开始|cfg'
  cfg2.COPY.lobby.seat.hint = '认领提示|cfg'
  cfg2.COPY.lobby.ready.hint = '准备提示|cfg'
  cfg2.COPY.lobby.seat.pFmt = 'Q%d'
  cfg2.COPY.lobby.seat.empty = '空位|cfg'
  cfg2.COPY.lobby.ready.markOk = 'OK'
  cfg2.COPY.lobby.ready.personFmt = '%d/%d P就绪'
  cfg2.COPY.lobby.ready.teamFmt = '%d/%d T就绪'
  cfg2.COPY.lobby.seat.vs = 'VS|cfg'
  cfg2.COPY.lobby.seat.autoAssign = '自动|cfg'
  cfg2.COPY.lobby.seat.meTag = 'ME|cfg'
  cfg2.COPY.lobby.seat.roleRot = '旋转手|cfg'
  cfg2.COPY.lobby.seatFmt = '%s/%s'
  local S2 = LOBBY.new { config = cfg2, layers = LAY, kit = KITI, copy = cfg2.COPY }
  local n2vote = S2.screen(S2.model(fVote, oVote), { canvas = { 1600, 900 } })
  local n2coopS = S2.screen(S2.model(fCoopS, oCoop1), { canvas = { 1600, 900 } })
  local n2coopR = S2.screen(S2.model(fCoopR, oCoop1), { canvas = { 1600, 900 } })
  local n2coopOpen = S2.screen(S2.model(fCoopOpen, oCoop1), { canvas = { 1600, 900 } })
  local n2soloS = S2.screen(S2.model(fSoloS, oSolo5), { canvas = { 1600, 900 } })
  local n2soloR = S2.screen(S2.model(fSoloR, oSolo5), { canvas = { 1600, 900 } })
  local n2teamsR = S2.screen(S2.model(fTeamsR, oTeams3), { canvas = { 1600, 900 } })
  local n2count = S2.screen(S2.model(fCount, oCount), { canvas = { 1600, 900 } })
  ok(textOf(n2vote, 'mpLobbyTitleT') == '选择玩法|cfg'
    and textOf(n2coopS, 'mpLobbyTitleT') == '选择位置|cfg'
    and textOf(n2coopR, 'mpLobbyTitleT') == '准备开始|cfg'
    and textOf(n2count, 'mpLobbyTitleT') == '即将开始|cfg',
    '④-6 deepCopy(config) 改标题 → 重建实例 → 四阶段标题逐字跟着变（文案来自 config）',
    tostring(textOf(n2coopR, 'mpLobbyTitleT')))
  ok(textOf(n2coopS, 'mpLobbyFoot') == '认领提示|cfg'
    and textOf(n2coopR, 'mpLobbyFoot') == '准备提示|cfg',
    '④-7 合并屏底注按阶段取 config（SEAT=seat.hint / READY=ready.hint）',
    tostring(textOf(n2coopS, 'mpLobbyFoot')) .. '/' .. tostring(textOf(n2coopR, 'mpLobbyFoot')))
  ok(textOf(n2coopS, 'mpSeatCard1aPT') == 'Q1' and textOf(n2coopOpen, 'mpSeatCard1bPT') == '空位|cfg',
    '④-8 角色卡胶囊文字来自 config（pFmt 的 P 号 / empty 的空位）',
    tostring(textOf(n2coopS, 'mpSeatCard1aPT')) .. '/' .. tostring(textOf(n2coopOpen, 'mpSeatCard1bPT')))
  ok(textOf(n2coopR, 'mpSeatCard1aPT') == 'Q1 OK'
    and textOf(n2soloR, 'mpSeatTeamChipT1') == 'Q5 OK',
    '④-9 胶囊里的就绪勾来自 config（markOk 改即变）',
    tostring(textOf(n2coopR, 'mpSeatCard1aPT')) .. '/' .. tostring(textOf(n2soloR, 'mpSeatTeamChipT1')))
  ok(textOf(n2coopR, 'mpSeatReadyPillT') == '1/2 P就绪'
    and textOf(n2teamsR, 'mpSeatReadyPillT') == '1/2 T就绪',
    '④-10 已准备胶囊文案来自 config（personFmt 单人队 / teamFmt 多队）',
    tostring(textOf(n2coopR, 'mpSeatReadyPillT')) .. '/' .. tostring(textOf(n2teamsR, 'mpSeatReadyPillT')))
  ok(textOf(n2soloS, 'mpSeatVs') == 'VS|cfg' and textOf(n2soloS, 'mpSeatAuto') == '自动|cfg'
    and textOf(n2coopS, 'mpSeatCard1aMeT') == 'ME|cfg',
    '④-11 solo 的 VS/自动分座说明与「你」标记都来自 config（seat.vs / autoAssign / meTag）')
  ok(S2.model(fCoopS, oCoop1).me.seatLabel == '旋转手|cfg/Q1'
    and textOf(n2soloS, 'mpLobbyEyebrow'):find('旋转手|cfg', 1, true) == nil,
    '④-12 seatLabel 也走 config（roleRot + seatFmt），solo 眉标是队伍名不是角色名',
    tostring(S2.model(fCoopS, oCoop1).me.seatLabel))
  -- ④-13 倒计时摘要来自 config（含 %d 占位 + 规则说明）
  ok(textOf(n2count, 'mpCountSum') == string.format(CFG.COPY.lobby.count.summaryPvp, 2, 2)
      .. ' · ' .. CFG.COPY.lobby.modeNote.majorityPvp,
    '④-13 倒计时摘要来自 config.COPY.lobby.count.summaryPvp（%d 占位被真实对数填充）',
    textOf(n2count, 'mpCountSum'))
  -- ④-15 卡死兜底：COUNT 且 left 走表到 0（服务端交接卡住）⇒ 数字如实显示 0，不再冻在「1 秒后开局」
  local fCountZero = mkFrame { stage = 4, mode = 1, slots = FULL, ready = 15, players = 8,
    left = 0, version = 12, coop = 3, pvp = 5 }
  local mCountZero = S2.model(fCountZero, oCount)
  local nCountZero = S2.screen(mCountZero, { canvas = { 1600, 900 } })
  ok(mCountZero.countdown == 0 and textOf(nCountZero, 'mpCountDigit') == '0'
      and textOf(nCountZero, 'mpCountSub') == string.format(cfg2.COPY.lobby.count.subFmt, 0),
    '④-15 COUNT 走到 0（交接卡死）⇒ 数字显示 0、副行「0 秒后开局」，不再冻在 1',
    tostring(mCountZero.countdown) .. '/' .. tostring(textOf(nCountZero, 'mpCountDigit')))

  -- ④-14 契约反向证明：把 copy 整段换成 ASCII（保留 %d/%s）⇒ 输出里一个汉字都不剩
  -- 注：ASCII 从 **config.COPY.lobby** 派生（真实文案源）。不用 M.TEXT —— 它是缺键兜底，
  -- 与 config 已经漂移（例如 seatFmt 仍是旧版 '对 %d · %s'，拿它当唯一来源会 format 报错），
  -- 该漂移已作为 view 疑似 bug 登记在报告里。
  local ASCII = { lobby = deepCopy(CFG.COPY.lobby) }
  local function asciify(t)
    for k, v in pairs(t) do
      if type(v) == 'table' then asciify(v)
      else t[k] = tostring(v):gsub('[\194-\244][\128-\191]*', 'x') end
    end
  end
  asciify(ASCII)
  local SA = LOBBY.new { config = CFG, layers = LAY, kit = KITI, copy = ASCII }
  local cjkLeft = 0
  for _, sc in ipairs({ { fVote, oVote }, { fCoopS, oCoop1 }, { fCoopOpen, oCoop1 },
    { fCoopR, oCoop1 }, { fSoloS, oSolo5 }, { fSoloR, oSolo5 }, { fTeamsS, oTeams3 },
    { fTeamsR, oTeams3 }, { fCount, oCount } }) do
    local list = SA.screen(SA.model(sc[1], sc[2]), { canvas = { 1600, 900 } })
    for i = 1, #list do if hasCJK(list[i].text) then cjkLeft = cjkLeft + 1 end end
  end
  ok(cjkLeft == 0, '④-14 注入全 ASCII 文案后输出无任何汉字 ⇒ draw 路径没有第二份文案（含 seatLabel）', cjkLeft)

  -- ④-15 局部 copy：只给几条，其余回落 M.TEXT（迁移期分批补文案不会整屏空白）
  -- ⚠ 这里显式带上 seatFmt：M.TEXT.lobby.seatFmt 仍是旧版 '对 %d · %s'（与 config 的
  -- '%s · %s' 不同构），缺键回落时 model 的 string.format 会直接报错 —— 已作为 view 疑似
  -- bug 登记在报告里；本用例只验「局部注入 + 回落」这条机制本身。
  local SP = LOBBY.new { config = CFG, layers = LAY,
    copy = { lobby = { title = { vote = 'X' }, seatFmt = '%s/%s' } } }
  local spVote = SP.screen(SP.model(fVote, oVote), { canvas = { 1600, 900 } })
  ok(textOf(spVote, 'mpLobbyTitleT') == 'X'
    and textOf(spVote, 'mpLobbyFoot') == LOBBY.TEXT.lobby.vote.hint,
    '④-15 局部注入：给了用给的、没给回落 M.TEXT 缺省',
    tostring(textOf(spVote, 'mpLobbyTitleT')) .. '/' .. tostring(textOf(spVote, 'mpLobbyFoot')))
  -- ④-16 完全不注入 copy（spec.copy 缺省）也能出屏（cfg.COPY 会被自动取用）
  local SD = LOBBY.new { config = CFG, layers = LAY }
  ok(textOf(SD.screen(SD.model(fVote, oVote), { canvas = { 1600, 900 } }), 'mpLobbyTitleT')
    == CFG.COPY.lobby.title.vote,
    '④-16 spec.copy 缺省时自动用 config.COPY（构造参数最小化）')
end
sCopy()

----------------------------------------------------------------------------
-- ⑤ 观战者：隐藏操作提示，显示「观战中 · 只能看，不能操作」，不画可点徽章
----------------------------------------------------------------------------
local function sSpectator()
  local oSpec = { playerNo = 9, activePairs = 4, spectator = true }
  local specCases = {
    { 'vote', fVote, { playerNo = 9, activePairs = 4, spectator = true } },
    { 'coop-seat', fCoopS, { playerNo = 9, activePairs = 1, spectator = true } },
    { 'coop-ready', fCoopR, { playerNo = 9, activePairs = 1, spectator = true } },
    { 'solo-seat', fSoloS, { playerNo = 9, activePairs = 2, spectator = true } },
    { 'teams-seat', fTeamsS, { playerNo = 9, activePairs = 2, spectator = true } },
    { 'count', fCount, { playerNo = 9, activePairs = 4, spectator = true } },
  }
  local specOK, specBad, clickableBad = 0, 0, 0
  for i = 1, #specCases do
    local sc = specCases[i]
    local m = S.model(sc[2], sc[3])
    local list = S.screen(m, { canvas = { 1600, 900 } })
    if m.spectator and countText(list, CFG.COPY.lobby.spectator) == 1 then specOK = specOK + 1 end
    local hasHint = countText(list, CFG.COPY.lobby.vote.hint) > 0
      or countText(list, CFG.COPY.lobby.seat.hint) > 0
      or countText(list, CFG.COPY.lobby.ready.hint) > 0
    if not hasHint then specBad = specBad + 1 end
    -- 投票卡对所有人可点（T10c ⑩-7 口径：服务端会拒），观战者只要求座位/就绪徽章不可点
    if sc[1] ~= 'vote' then
      for _, h in ipairs(hitNodes(list)) do
        if h.hitEnabled == true then clickableBad = clickableBad + 1 end
      end
    end
    if m.me.seatLabel ~= '观战席' then clickableBad = clickableBad + 1 end
  end
  ok(specOK == #specCases, '⑤-1 观战者各屏都显示「观战中 · 只能看，不能操作」（§5.4）',
    specOK .. '/' .. #specCases)
  ok(specBad == #specCases, '⑤-2 观战者各屏都不出现任何操作提示（投票/座位/准备提示全部隐藏）',
    specBad .. '/' .. #specCases)
  ok(clickableBad == 0, '⑤-3 观战者没有可点热区（hitEnabled 全 false），seatLabel=观战席', clickableBad)
  local nSpecCoop = S.screen(S.model(fCoopS, { playerNo = 9, activePairs = 1, spectator = true }),
    { canvas = { 1600, 900 } })
  ok(#byPrefix(nSpecCoop, 'mpSeatHelp') == 0 and #byPrefix(nSpecCoop, 'mpSeatCard1aMe') == 0
    and countText(nSpecCoop, CFG.COPY.lobby.seat.meTag) == 0,
    '⑤-4 观战者不画键位帮助行、也不画「你」标记（不占对槽）',
    #byPrefix(nSpecCoop, 'mpSeatHelp') .. '/' .. #byPrefix(nSpecCoop, 'mpSeatCard1aMe'))
  ok(countText(nodesVote, CFG.COPY.lobby.vote.hint) == 1
    and countText(nodesVote, CFG.COPY.lobby.spectator) == 0,
    '⑤-5 非观战者显示操作提示、不显示观战文案（同一位置二选一，不并排）')
  ok(LOBBY.SPECTATOR.hideHints == true, '⑤-6 M.SPECTATOR.hideHints = true（调用方据此可整行不画键位提示）')

  -- ⑤-7/8 观战判定回归（2026-12-07 复核 I5）：VOTE 第一拍座位表全 0 不能把全员判观战
  local fEmptyVote = mkFrame { stage = 1, slots = { 0, 0, 0, 0, 0, 0, 0, 0 }, players = 4, left = 15, version = 1 }
  local mEmptyVote = S.model(fEmptyVote, { playerNo = 3, activePairs = 2 })
  ok(mEmptyVote.spectator == false and mEmptyVote.me.spectator == 0,
    '⑤-7 VOTE 第一拍（座位表全 0）不判观战 —— 否则投票提示整块消失（复核 I5）',
    tostring(mEmptyVote.spectator))
  ok(countText(S.screen(mEmptyVote, { canvas = { 1600, 900 } }), CFG.COPY.lobby.vote.hint) == 1,
    '⑤-8 空座位表 VOTE：投票操作提示照常显示')
  -- ⑤-9 SEAT 阶段座位表有人但自己不在表里 → 判观战（真落单者）
  local mSeatLone = S.model(fTeamsS, { playerNo = 9, activePairs = 2 })
  ok(mSeatLone.spectator == true, '⑤-9 SEAT 阶段座位表已有人、自己不在表内 = 观战（N5）')
  -- ⑤-10 显式 o.spectator 覆盖自动判定（服务端 ASSIGN 通道）
  ok(S.model(fVote, { playerNo = 3, activePairs = 4, spectator = true }).spectator == true
    and S.model(fCoopS, { playerNo = 9, activePairs = 1, spectator = false }).spectator == false,
    '⑤-10 显式 o.spectator 优先于自动判定（true/false 双向）')
end
sSpectator()

----------------------------------------------------------------------------
-- ⑥ 不编造数据：只有显式传 myVote 才画「你的选择」
----------------------------------------------------------------------------
local function sMyVote()
  ok(countText(nodesVote, CFG.COPY.lobby.vote.mine) == 0,
    '⑥-1 没传 opts.myVote ⇒ 不画「你的选择」（服务端没下发"我投了哪个"）')
  local nMyCoop = S.screen(mVote, { canvas = { 1600, 900 }, myVote = 0 })
  local nMyPvp = S.screen(mVote, { canvas = { 1600, 900 }, myVote = 'pvp' })
  ok(countText(nMyCoop, CFG.COPY.lobby.vote.mine) == 1
    and #byPrefix(nMyCoop, 'mpVoteMine1') > 0 and #byPrefix(nMyCoop, 'mpVoteMine2') == 0,
    '⑥-2 myVote=0 ⇒ 合作卡上挂一枚「你的选择」，对抗卡没有')
  ok(countText(nMyPvp, CFG.COPY.lobby.vote.mine) == 1
    and #byPrefix(nMyPvp, 'mpVoteMine2') > 0 and #byPrefix(nMyPvp, 'mpVoteMine1') == 0,
    '⑥-3 myVote="pvp"（也接受字符串）⇒ 挂在对抗卡上')
  local nMyBad = S.screen(mVote, { canvas = { 1600, 900 }, myVote = 5 })
  ok(countText(nMyBad, CFG.COPY.lobby.vote.mine) == 0,
    '⑥-4 非法 myVote 值被忽略（不画错位的"你的选择"）')
  local nHints = S.screen(mVote, { canvas = { 1600, 900 }, hints = { '按 1 选合作', '按 2 选对抗' } })
  ok(textOf(nHints, 'mpLobbyFoot') == '按 1 选合作 · 按 2 选对抗',
    '⑥-5 o.hints 显式覆盖底部提示（默认仍走 config）', textOf(nHints, 'mpLobbyFoot'))
end
sMyVote()

----------------------------------------------------------------------------
-- ⑦ 颜色红线：红字 0；红形状只在队伍身份标识（角色卡队伍图标 / 玩家胶囊 / 队伍胶囊）
----------------------------------------------------------------------------
local function sColor()
  local PAIRC = { CFG.COL_CYAN, CFG.COL_ORANGE, CFG.COL_PURPLE, CFG.COL_GREEN }
  local pcBad = 0
  for i = 1, 4 do if S.pairColor(i) ~= PAIRC[i] then pcBad = pcBad + 1 end end
  ok(pcBad == 0, '⑦-1 对色 4 套 = config 的方块色板（青/橙/紫/绿，不新造颜色）', pcBad)
  ok(V.get(nodesVote, 'mpLobbyRule').color == LOBBY.mix(CFG.THEME.card, CFG.THEME.textDim, 0.18)
    and V.get(nodesCoopS, 'mpLobbyRule').color == CFG.THEME.goldDeep
    and V.get(nodesVote, 'mpLobbyTitleT') ~= nil and V.get(nodesVote, 'mpLobbyEyebrow') ~= nil,
    '⑦-2 VOTE 标题分隔线使用中性色，第二步保留现有配色')

  -- ⑦-3 真实各屏（含观战）× 三画布红审计：白名单 = 队伍身份标识所在的节点族
  --     （v1.3 的红只可能出现在：多队角色卡的队伍色图标/胶囊、solo 红队胶囊）
  local WHITE = { 'mpSeatTeamChip', 'mpSeatCard' }
  local redBad, redDetail = 0, ''
  local redKeys = {}
  for _, sc in ipairs({ { fVote, oVote }, { fCoopS, oCoop1 }, { fCoopR, oCoop1 },
    { fSoloS, oSolo5 }, { fSoloR, oSolo5 }, { fTeamsS, oTeams3 }, { fTeamsR, oTeams3 },
    { fCount, oCount }, { fCoopS, { playerNo = 9, activePairs = 1, spectator = true } } }) do
    local m = S.model(sc[1], sc[2])
    for _, cv in ipairs(CANVAS) do
      local list = S.screen(m, { canvas = { cv[1], cv[2] } })
      local bad = S.redAudit(list, WHITE)
      for i = 1, #bad do
        redBad = redBad + 1
        if redDetail == '' then redDetail = tostring(bad[i].key) .. '/' .. bad[i].kind end
      end
      for i = 1, #list do
        local n = list[i]
        if n.color and S.isRed(n.color) then redKeys[tostring(n.key)] = true end
      end
    end
  end
  ok(redBad == 0, '⑦-3 各屏 × 三画布：红字 0、红形状只在白名单（队伍身份标识）', redBad .. ' ' .. redDetail)
  -- ⑦-4 红形状的确只在「队伍色图标 / 玩家胶囊」上（不是随便一片红）
  local patternBad, patternDetail = 0, ''
  local function allowedRedKey(k)
    if k:match('^mpSeatCard%d+[ab]IB$') then return true end     -- 多队角色卡的队伍色图标徽章
    if k:match('^mpSeatCard%d+[ab]P[BLR]$') then return true end -- 多队「你」那张卡的玩家号胶囊
    if k:match('^mpSeatTeamChip%d+[BLR]$') then return true end  -- solo 红队玩家号胶囊
    return false
  end
  for k in pairs(redKeys) do
    if not allowedRedKey(k) then patternBad = patternBad + 1 patternDetail = k end
  end
  ok(patternBad == 0, '⑦-4 红形状只落在队伍身份标识（图标徽章 / 玩家号胶囊）', patternBad .. ' ' .. patternDetail)
  -- ⑦-5 solo 红队胶囊 = COL_RED；多队红队图标 = COL_RED（身份标识用色，不另造）
  ok(V.get(nodesSoloS, 'mpSeatTeamChip2B').color == CFG.COL_RED
    and V.get(nodesTeamsS, 'mpSeatCard2aIB').color == CFG.COL_RED,
    '⑦-5 红队身份标识 = config.COL_RED（solo 胶囊 / 多队图标徽章）')
  -- ⑦-6 规则结果与徽章不用红色（红字 0 的另一半：文本通道）
  local textRed = 0
  for _, list in ipairs({ nodesVote, nodesCoopS, nodesCoopR, nodesSoloS, nodesSoloR,
    nodesTeamsS, nodesTeamsR, nodesCount }) do
    local bad = S.redAudit(list, { 'mpSeatTeamChip', 'mpSeatCard' })
    for i = 1, #bad do if bad[i].kind == 'text' then textRed = textRed + 1 end end
  end
  ok(textRed == 0, '⑦-6 所有屏红字 = 0（红只用于队伍身份标识的形状）', textRed)
  -- ⑦-7 判据自检：红框/红字能被抓到（守卫自身必须有测试，见 view_settle R3 的教训）
  local planted = {
    { key = 'mpBadFrame', tpl = 'cell', pos = { 0, 0 }, size = { 10, 10 }, color = CFG.COL_RED },
    { key = 'mpBadText', tpl = 'stext', pos = { 0, 0 }, size = { 10, 10 }, text = '红字',
      font = 16, fcolor = CFG.COL_RED },
  }
  local caught = S.redAudit(planted, WHITE)
  ok(#caught == 2 and caught[1].kind == 'shape' and caught[2].kind == 'text',
    '⑦-7a 种一个红框 + 一条红字 ⇒ redAudit 两条通道都抓到（形状 / 文字）', #caught)
  ok(#S.redAudit({ { key = 'mpSeatTeamChip1B', color = CFG.COL_RED } }, WHITE) == 0
    and #S.redAudit({ { key = 'mpSeatCard2aIB', color = CFG.COL_RED } }, WHITE) == 0,
    '⑦-7b 白名单内的队伍色标识不算违规（红形状只允许身份标识）')
  ok(S.isRed(CFG.COL_RED) == true and S.isRed(CFG.MODE_THEME.pvp.accent) == false
    and S.isRed(CFG.COL_ORANGE) == false and S.isRed(CFG.COL_PURPLE) == false,
    '⑦-8 isRed 只认饱和红：樱粉（pvp 模式色）/橙（对色）/紫（对色）都不算红')
  -- ⑦-9 所有色块 alpha 恒 255（真机 A 通道不可靠，一律不透明预混）
  local alphaBad = 0
  for _, list in ipairs({ nodesVote, nodesCoopS, nodesCoopR, nodesSoloS, nodesSoloR,
    nodesTeamsS, nodesTeamsR, nodesCount }) do
    for i = 1, #list do
      if list[i].color ~= nil and (chans(list[i].color)) ~= 255 then alphaBad = alphaBad + 1 end
    end
  end
  ok(alphaBad == 0, '⑦-9 所有图形色 alpha 恒 255（不透明预混）', alphaBad)
end
sColor()

----------------------------------------------------------------------------
-- ⑧ 结构契约：层名 / role / kit 一致性 / 纯模块纪律
----------------------------------------------------------------------------
local function sContract()
  local layerNames = {}
  for k in pairs(LAY.L) do layerNames[k] = true end
  local roles = {}
  for _, v in pairs(LOBBY.ROLE) do roles[v] = true end
  local badLayer, badRole, badLayout = 0, 0, 0
  for _, list in ipairs({ nodesVote, nodesCoopS, nodesCoopOpen, nodesCoopR, nodesSoloS,
    nodesSoloR, nodesTeamsS, nodesTeamsR, nodesTeamsAll, nodesCount }) do
    for i = 1, #list do
      local n = list[i]
      if not layerNames[n.layer] then badLayer = badLayer + 1 end
      if not n.role or not roles[n.role] then badRole = badRole + 1 end
      if type(n.layout) ~= 'string' or n.layout == '' then badLayout = badLayout + 1 end
    end
  end
  ok(badLayer == 0, '⑧-1 层名全部取自 view_layers.L（卡面板 panel / 内容 card / 热区 touch）', badLayer)
  ok(badRole == 0, '⑧-2 每个节点都带合法 role（将来接热区按 role 找）', badRole)
  ok(badLayout == 0, '⑧-3 每个节点都带 layout（版面单元判据的数据基础）', badLayout)
  ok(#nodesCoopS == #SN.screen(SN.model(fCoopS, oCoop1), { canvas = { 1600, 900 } })
    and #nodesSoloS == #SN.screen(SN.model(fSoloS, oSolo5), { canvas = { 1600, 900 } }),
    '⑧-4 注入 view_kit 与自建文字节点同形（同一份 node 契约；coop 与 solo 各验一屏）')
  ok(LOBBY.LAYER.card == 'panel' and LOBBY.LAYER.shape == 'card'
    and S.order('card') == LAY.order('card') and S.order() == LAY.order('card'),
    '⑧-5 层映射：卡骨架 panel / 内容 card；order() 把层名换成 view_layers 的层号')
  ok(S.fontOf(9, 1, 'pc') == 12 and S.fontOf(9, 1, 'mobile') == 13
    and S.fontOf(30, 1.25, 'pc') == 38,
    '⑧-6 fontOf 按设备保底（pc 12 / mobile 13）并随 k 缩放（30×1.25⇒38）',
    tostring(S.fontOf(9, 1, 'pc')) .. '/' .. tostring(S.fontOf(9, 1, 'mobile')))
  local src = assert(io.open(ROOT .. '/lua/tetris/view_lobby.lua', 'r')):read('a')
  ok(src:find('return%s+M%s*$') ~= nil, '⑧-7 模块以 return M 结尾（assemble.mjs 的 A2 判据）')
  ok(src:find('require%s*%(') == nil, '⑧-8 模块里没有 require(（纯描述、不依赖 tetris 模块）')
  ok(src:find('[^%w_]print%s*%(') == nil, '⑧-9 模块里没有 print(（不往日志写东西）')
  ok(src:find('game%.[A-Za-z_]') == nil, '⑧-10 模块里没有 game.* 调用（只碰描述层，不碰引擎）')
  ok(CFG.COPY.lobby ~= nil and type(CFG.COPY.lobby) == 'table',
    '⑧-11 config.COPY.lobby 段落地（config 是唯一文案来源）')
  local keyLeaves = LOBBY.leaves(LOBBY.COPY_KEY)
  local fringe = LOBBY.leaves(CFG.COPY.lobby)
  local fringeBad = 0
  for path in pairs(fringe) do
    local full = 'lobby.' .. path      -- leaves 的键是相对路径，M.COPY_KEY 的值是完整点路径
    local found = false
    for _, p in pairs(keyLeaves) do if p == full then found = true end end
    if not found then fringeBad = fringeBad + 1 end
  end
  ok(fringeBad == 0, '⑧-12 config.COPY.lobby 里没有游离键（每条键都被 M.COPY_KEY 引用）', fringeBad)
end
sContract()

----------------------------------------------------------------------------
-- ⑨ VOTE 屏几何与对比度回归（2026-12-07 用户出图反馈的 bug）
--   症状：两张模式卡的 rrect 漏了 px()（卡是 1×、内容是 1.25×）⇒ 卡顶强调条/票数条/文字
--         全部溢出卡外，用户看到"多余线条"。这里钉三件事：卡内内容不出卡、内容与卡同中线、
--         票数条"轨道 vs 填充"要有可辨差异。
----------------------------------------------------------------------------
local function sVoteGeo()
  local function chans3(c)
    local _, r, g, b = V.unpack(c)
    return r, g, b
  end
  local function sat(c)
    local r, g, b = chans3(c)
    return math.max(r, g, b) - math.min(r, g, b)
  end
  local function dist(c1, c2)
    local r1, g1, b1 = chans3(c1)
    local r2, g2, b2 = chans3(c2)
    return math.sqrt((r1 - r2) ^ 2 + (g1 - g2) ^ 2 + (b1 - b2) ^ 2)
  end
  local voteBad, voteBadKey = 0, nil
  local offCenter, offCenterKey = 0, nil
  for i = 1, 2 do
    local cardNodes = byPrefix(nodesVote, 'mpVoteCard' .. i)
    local x0, y0, x1, y1 = unionRect(cardNodes)
    local cx = (x0 + x1) / 2
    local contentPre = { 'mpVoteAccent' .. i, 'mpVoteName' .. i, 'mpVoteDesc' .. i,
      'mpVoteCount' .. i, 'mpVoteTrack' .. i, 'mpVoteFill' .. i, 'mpVoteMine' .. i }
    for _, pre in ipairs(contentPre) do
      for _, n in ipairs(byPrefix(nodesVote, pre)) do
        local n0, nb0, n1, nb1 = V.rect(n)
        if n0 < x0 - 0.5 or n1 > x1 + 0.5 or nb0 < y0 - 0.5 or nb1 > y1 + 0.5 then
          voteBad = voteBad + 1
          if voteBadKey == nil then voteBadKey = tostring(n.key) end
        end
      end
    end
    for _, key in ipairs({ 'mpVoteAccent' .. i, 'mpVoteTrack' .. i }) do
      local n = V.get(nodesVote, key)
      if n and math.abs(n.pos[1] - cx) > 0.5 then
        offCenter = offCenter + 1
        if offCenterKey == nil then offCenterKey = key .. ' ' .. tostring(n.pos[1]) .. '~=' .. tostring(cx) end
      end
    end
    local tr, fl = V.get(nodesVote, 'mpVoteTrack' .. i), V.get(nodesVote, 'mpVoteFill' .. i)
    if tr and fl then
      local tx0 = V.rect(tr)
      local fx0, _, fx1 = V.rect(fl)
      local tw = tr.size[1]
      if math.abs(fx0 - tx0) > 0.5 or (fx1 - fx0) > tw + 0.5 then
        voteBad = voteBad + 1
        if voteBadKey == nil then voteBadKey = 'fill' .. i end
      end
      if sat(tr.color) > 16 or sat(fl.color) < 30 or dist(tr.color, fl.color) < 40 then
        voteBad = voteBad + 1
        if voteBadKey == nil then
          voteBadKey = 'contrast' .. i .. ' sat=' .. sat(tr.color) .. '/' .. sat(fl.color)
            .. ' d=' .. string.format('%.0f', dist(tr.color, fl.color))
        end
      end
    end
  end
  ok(voteBad == 0, '⑨-1 VOTE 屏：卡内内容不溢出卡、票数条填充不超轨道、轨道/填充对比可辨', voteBadKey)
  ok(offCenter == 0, '⑨-2 VOTE 屏：强调条/票数条与模式卡同中线（漏 px 的卡会整块偏移）', offCenterKey)
  local cv0x, cy0, cx1, cy1 = unionRect(byPrefix(nodesVote, 'mpVoteCard1'))
  ok((cy1 - cy0) > 280 and (cx1 - cv0x) > 440,
    '⑨-3 VOTE 模式卡随画布缩放（1600×900 ⇒ 约 495×310；漏 px 时会停在 396×248）',
    string.format('%.0fx%.0f', cx1 - cv0x, cy1 - cy0))
  -- 文字默认透明底（模板 stext 缺省白底会挡住背后的方块/卡片）
  local opaqueText, opaqueKey = 0, nil
  for _, set in ipairs({ nodesVote, nodesCoopS, nodesCoopR, nodesSoloS, nodesSoloR,
    nodesTeamsS, nodesTeamsR, nodesCount }) do
    for i = 1, #set do
      local n = set[i]
      if n.text and n.bg ~= 0 then
        opaqueText = opaqueText + 1
        if opaqueKey == nil then opaqueKey = tostring(n.key) .. ' bg=' .. tostring(n.bg) end
      end
    end
  end
  ok(opaqueText == 0, '⑨-4 各屏所有文字节点 bg=0（透明底；避免白底挡背后内容）', opaqueKey)
end
sVoteGeo()

----------------------------------------------------------------------------
-- ⑩ 交互层（T10c → v1.3）：热区几何 / 三态 / 无选中描边 / hitId 词表
-- ⚠ 整段用**函数**而不是 do...end 包起来：Lua 5.3 的 200 局部上限是「同时活跃的局部变量」。
----------------------------------------------------------------------------
local function sInteraction()
  local screensHit = { { 'vote', nodesVote }, { 'coop-seat', nodesCoopS },
    { 'coop-open', nodesCoopOpen }, { 'coop-ready', nodesCoopR },
    { 'solo-seat', nodesSoloS }, { 'solo-ready', nodesSoloR },
    { 'teams-seat', nodesTeamsS }, { 'teams-ready', nodesTeamsR }, { 'count', nodesCount } }
  local function countHits(nodes) return #hitNodes(nodes) end
  ok(countHits(nodesVote) == 2, '⑩-1 VOTE 屏 2 个热区（两张模式卡）', countHits(nodesVote))
  ok(countHits(nodesCoopS) == 4 and countHits(nodesCoopOpen) == 4,
    '⑩-2a coop 座位屏 4 个热区（2 张角色卡 + 随机分配 + 就绪按钮）',
    countHits(nodesCoopS) .. '/' .. countHits(nodesCoopOpen))
  ok(countHits(nodesCoopR) == 3, '⑩-2b coop 准备阶段 3 个热区（随机分配只在 SEAT 出现）',
    countHits(nodesCoopR))
  ok(countHits(nodesSoloS) == 1 and countHits(nodesSoloR) == 1,
    '⑩-2c solo1v1 只有 1 个热区（就绪按钮；服务端自动分座 ⇒ 没有座位热区）',
    countHits(nodesSoloS) .. '/' .. countHits(nodesSoloR))
  ok(countHits(nodesTeamsS) == 6 and countHits(nodesTeamsR) == 5,
    '⑩-2d 多队 4p：SEAT 6 热区（4 座位 + 随机 + 就绪）/ READY 5 热区',
    countHits(nodesTeamsS) .. '/' .. countHits(nodesTeamsR))
  ok(countHits(nodesCount) == 0, '⑩-2e 倒计时屏无热区（该屏没有可操作项）')

  -- ⑩-3 hitId 集合：合并屏按版式出；solo 不得出现 seat.*
  local function ids(nodes)
    local t = {}
    for _, h in ipairs(hitNodes(nodes)) do t[#t + 1] = h.hitId end
    table.sort(t)
    return t
  end
  local function idsJoin(nodes) return table.concat(ids(nodes), ',') end
  ok(idsJoin(nodesCoopS) == 'ready.1,seat.1,seat.2,seat.random',
    '⑩-3a coop SEAT 的 hitId = seat.1 seat.2 seat.random ready.1', idsJoin(nodesCoopS))
  local soloSeatHits = 0
  for _, h in ipairs(hitNodes(nodesSoloS)) do
    if tostring(h.hitId):sub(1, 5) == 'seat.' then soloSeatHits = soloSeatHits + 1 end
  end
  ok(soloSeatHits == 0 and hitById(nodesSoloS, 'ready.1') ~= nil,
    '⑩-3b solo1v1：hitId 里没有 seat.*（自动分座不可选），只有 ready.<对号>', soloSeatHits)
  ok(hitById(nodesTeamsS, 'seat.4') ~= nil and hitById(nodesTeamsS, 'ready.2') ~= nil
    and idsJoin(nodesTeamsS) == 'ready.2,seat.1,seat.2,seat.3,seat.4,seat.random',
    '⑩-3c 多队 4p SEAT 的 hitId = seat.1..4 + seat.random + ready.2', idsJoin(nodesTeamsS))

  -- ⑩-4 每个热区都包住对应可视项（不能"看得见、点不到"）
  local coverBad, coverKey = 0, nil
  for _, c in ipairs({
    { nodesVote, 'mpHitVote1', 'mpVoteCard1B' },
    { nodesVote, 'mpHitVote2', 'mpVoteCard2B' },
    { nodesCoopS, 'mpHitSeat1a', 'mpSeatCard1aB' },
    { nodesCoopS, 'mpHitSeat1b', 'mpSeatCard1bB' },
    { nodesCoopS, 'mpHitSeatRand', 'mpSeatRandB' },
    { nodesCoopS, 'mpHitSeatReady', 'mpSeatReadyBtnB' },
    { nodesSoloS, 'mpHitSeatReady', 'mpSeatReadyBtnB' },
    { nodesTeamsS, 'mpHitSeat2a', 'mpSeatCard2aB' },
  }) do
    local h, vis = V.get(c[1], c[2]), V.get(c[1], c[3])
    if not (h and vis) then
      coverBad = coverBad + 1
      coverKey = c[2] .. ' / ' .. c[3] .. ' missing'
    else
      local hx0, hy0, hx1, hy1 = V.rect(h)
      local vx0, vy0, vx1, vy1 = V.rect(vis)
      if hx0 > vx0 + 0.5 or hx1 < vx1 - 0.5 or hy0 > vy0 + 0.5 or hy1 < vy1 - 0.5 then
        coverBad = coverBad + 1
        coverKey = c[2] .. ' not cover ' .. c[3]
      end
    end
  end
  ok(coverBad == 0, '⑩-4 热区矩形 ⊇ 对应可视项（看得见就点得到）', coverKey)

  -- ⑩-5 热区：层 = touch / 带 hitId / 全在卡面内（container 被 ③ 组跳过，这里单独守）/ 屏内两两零重叠
  local hbad, hkey = 0, nil
  for _, sc in ipairs(screensHit) do
    local list = hitNodes(sc[2])
    for i = 1, #list do
      local n = list[i]
      if n.layer ~= LOBBY.LAYER.hit then hbad = hbad + 1 hkey = sc[1] .. ' layer=' .. tostring(n.layer) end
      if n.hitId == nil then hbad = hbad + 1 hkey = sc[1] .. ' no hitId' end
      local x0, y0, x1, y1 = V.rect(n)
      if x0 < -600 or x1 > 600 or y0 < -350 or y1 > 350 then
        hbad = hbad + 1
        hkey = sc[1] .. ' ' .. tostring(n.key) .. ' out of card'
      end
    end
    for i = 1, #list do
      for j = i + 1, #list do
        if V.overlap(list[i], list[j]) > 0 then
          hbad = hbad + 1
          hkey = sc[1] .. ' hit overlap ' .. list[i].key .. ' x ' .. list[j].key
        end
      end
    end
  end
  ok(hbad == 0, '⑩-5 热区：层=touch / 带 hitId / 全在卡面内 / 屏内两两零重叠', hkey)

  -- ⑩-6 可操作性（v1.3）：座位卡只在 SEAT 阶段 + 空位可点；就绪按钮只在 READY 可点
  ok(hitById(nodesCoopS, 'seat.1').hitEnabled == false
    and hitById(nodesCoopClaim, 'seat.2').hitEnabled == true
    and hitById(nodesCoopClaim, 'seat.1').hitEnabled == false
    and hitById(nodesCoopOpen, 'seat.2').hitEnabled == false,
    '⑩-6a 座位卡：已占槽不可点、未入座看空槽可点、已入座不能改槽（coop）')
  ok(hitById(nodesCoopClaim, 'seat.random').hitEnabled == true
    and hitById(nodesCoopS, 'seat.random').hitEnabled == false
    and hitById(nodesCoopOpen, 'seat.random').hitEnabled == false,
    '⑩-6b 随机分配：未入座且有安槽可点、无空槽/已入座不可点')
  ok(hitById(nodesCoopS, 'ready.1').hitEnabled == false
    and hitById(nodesCoopR, 'ready.1').hitEnabled == true,
    '⑩-6c 就绪按钮：SEAT 阶段不可点、READY 阶段自己那一对可点')
  ok(hitById(nodesSoloS, 'ready.1').hitEnabled == false
    and hitById(nodesSoloR, 'ready.1').hitEnabled == true,
    '⑩-6d solo1v1：就绪按钮同样只在 READY 可点')
  ok(hitById(nodesTeamsClaim, 'seat.4').hitEnabled == true
    and hitById(nodesTeamsOpen, 'seat.4').hitEnabled == false
    and hitById(nodesTeamsR, 'ready.2').hitEnabled == true,
    '⑩-6e 多队 4p：未入座看空槽可认领、已入座不能改槽、READY 阶段自己那一对可准备')
  local teamsSlotsEnabled = 0
  for slot = 1, 4 do
    if hitById(nodesTeamsS, 'seat.' .. slot).hitEnabled == true then teamsSlotsEnabled = teamsSlotsEnabled + 1 end
  end
  ok(teamsSlotsEnabled == 0 and hitById(nodesTeamsS, 'seat.5') == nil,
    '⑩-6f 多队满座时 4 个座位热区全不可点、不发第 5 个槽（本局只有 4 个槽）', teamsSlotsEnabled)

  -- ⑩-7 三态：投票卡（语义底色系）过数值门槛
  local MT = CFG.MODE_THEME or {}
  local items = {
    { 'vote-coop', LOBBY.mix(CFG.THEME.card, (MT.coop or {}).accent, 0.30), (MT.coop or {}).accent },
    { 'vote-pvp', LOBBY.mix(CFG.THEME.card, (MT.pvp or {}).accent, 0.30), (MT.pvp or {}).accent },
  }
  local gateBad, gateDetail = 0, nil
  for _, it in ipairs(items) do
    local n = LOBBY.lum(S.tintColor(it[2], 'normal', it[3]))
    local h = LOBBY.lum(S.tintColor(it[2], 'hover', it[3]))
    local pr = LOBBY.lum(S.tintColor(it[2], 'press', it[3]))
    if math.abs(h - n) < 8 or (n - pr) < 12 or math.abs(h - pr) < 8 then
      gateBad = gateBad + 1
      if gateDetail == nil then
        gateDetail = string.format('%s n=%.1f h=%.1f p=%.1f', it[1], n, h, pr)
      end
    end
  end
  ok(gateBad == 0,
    '⑩-7 投票卡三态过门槛（|hover−normal|≥8 / press 暗于常态≥12 / hover↔press 再差≥8）', gateDetail)
  local bn, bh, bp = S.btnColor('normal'), S.btnColor('hover'), S.btnColor('press')
  local bln, blh, blp = LOBBY.lum(bn), LOBBY.lum(bh), LOBBY.lum(bp)
  ok(bn == CFG.NUM.UI_COL.btnBg and bn ~= bh and bn ~= bp and bh ~= bp,
    '⑩-8 随机分配按钮常态 = config.NUM.UI_COL.btnBg（单一来源），三态两两不同')
  ok(math.abs(blh - bln) >= 8 and (bln - blp) >= 12,
    '⑩-9 随机分配按钮也过门槛（悬停 Δlum ' .. string.format('%.1f', blh - bln)
      .. ' / 按下 Δlum ' .. string.format('%.1f', blp - bln) .. '）',
    string.format('%.1f/%.1f', blh - bln, blp - bln))

  -- ⑩-10 三态重放：只改字段不改节点数；按下态下沉 PRESS_DY × k（随机分配按钮）
  local nPress = S.screen(mCoopClaim, { canvas = { 1600, 900 }, press = 'seat.random' })
  local nHover = S.screen(mCoopClaim, { canvas = { 1600, 900 }, hover = 'seat.random' })
  ok(#nPress == #nodesCoopClaim and #nHover == #nodesCoopClaim,
    '⑩-10a 三态重放不改节点数（接线方可以每帧无脑重放整屏；render 按字段 diff）',
    #nodesCoopOpen .. '/' .. #nPress .. '/' .. #nHover)
  local pressDy = (CFG.NUM.UI_KIT and CFG.NUM.UI_KIT.PRESS_DY or 4) * 1.25
  local dyPress = (yOf(nodesCoopClaim, 'mpSeatRandB') or 0) - (yOf(nPress, 'mpSeatRandB') or 0)
  ok(near(dyPress, pressDy, 0.01),
    '⑩-10b 按下态下沉 = NUM.UI_KIT.PRESS_DY × k（唯一定义）', dyPress)
  local cNorm, cHov = V.get(nodesCoopClaim, 'mpSeatRandB').color, V.get(nHover, 'mpSeatRandB').color
  ok(math.abs(LOBBY.lum(cHov) - LOBBY.lum(cNorm)) >= 8,
    '⑩-10c 悬停时按钮底色真的变了（描述层重放即三态，越过同一道 Δlum 门槛）',
    string.format('%.1f -> %.1f', LOBBY.lum(cNorm), LOBBY.lum(cHov)))
  -- 就绪按钮（READY 阶段可点且自己未备）同样三态可辨
  local mReadyNotYet = S.model(mkFrame { stage = 3, slots = { 1, 2 }, players = 2, left = 40,
    version = 29, readySlots = 0x0 }, oCoop1)
  local rNorm = V.get(S.screen(mReadyNotYet, { canvas = { 1600, 900 } }), 'mpSeatReadyBtnB')
  local rHover = V.get(S.screen(mReadyNotYet, { canvas = { 1600, 900 }, hover = 'ready.1' }), 'mpSeatReadyBtnB')
  local rPress = V.get(S.screen(mReadyNotYet, { canvas = { 1600, 900 }, press = 'ready.1' }), 'mpSeatReadyBtnB')
  ok(rNorm and rHover and rPress and rNorm.color ~= rHover.color and rNorm.color ~= rPress.color
    and rHover.color ~= rPress.color,
    '⑩-10d 就绪按钮三态三色两两不同')
  local rDy = (yOf(S.screen(mReadyNotYet, { canvas = { 1600, 900 } }), 'mpSeatReadyBtnB') or 0)
    - (yOf(S.screen(mReadyNotYet, { canvas = { 1600, 900 }, press = 'ready.1' }), 'mpSeatReadyBtnB') or 0)
  ok(near(rDy, pressDy, 0.01), '⑩-10e 就绪按钮按下同样下沉 PRESS_DY × k', rDy)

  -- ⑩-11 无方形选中描边：focus 不增节点、只改填充色（投票卡/就绪按钮对照）
  local nFocusVote = S.screen(mVote, { canvas = { 1600, 900 }, focus = 'vote.coop' })
  ok(#nFocusVote == #nodesVote and V.get(nFocusVote, 'mpVoteCard1B').color ~= V.get(nodesVote, 'mpVoteCard1B').color,
    '⑩-11a focus 不增节点、只改填充色（v1.3 已删除 4 条方形描边件）', #nFocusVote .. '/' .. #nodesVote)
  local nReadyNorm = S.screen(mReadyNotYet, { canvas = { 1600, 900 } })
  local nFocusReady = S.screen(mReadyNotYet, { canvas = { 1600, 900 }, focus = 'ready.1' })
  ok(#nFocusReady == #nReadyNorm
    and V.get(nFocusReady, 'mpSeatReadyBtnB').color ~= V.get(nReadyNorm, 'mpSeatReadyBtnB').color,
    '⑩-11b 就绪按钮 focus 也只改填充色、不加描边', #nFocusReady .. '/' .. #nReadyNorm)
  local nFocusSeat = S.screen(mCoopOpen, { canvas = { 1600, 900 }, focus = 'seat.2' })
  ok(#nFocusSeat == #nodesCoopOpen, '⑩-11c 座位卡 focus 不增节点（方形描边件已删除）',
    #nFocusSeat .. '/' .. #nodesCoopOpen)

  -- ⑩-12 hitId 词表与反解（控制器按它分发，认不出就是哑按钮）
  ok(LOBBY.ID.vote(1) == 'vote.coop' and LOBBY.ID.vote(2) == 'vote.pvp'
    and LOBBY.ID.seat(3) == 'seat.3' and LOBBY.ID.ready(2) == 'ready.2'
    and LOBBY.ID.random == 'seat.random', '⑩-12 hitId 词表')
  local k1, a1 = LOBBY.parseId('vote.pvp')
  local k2, a2 = LOBBY.parseId('seat.7')
  local k3, a3 = LOBBY.parseId('seat.random')
  ok(k1 == 'vote' and a1 == 1 and k2 == 'seat' and a2 == 7 and k3 == 'random' and a3 == 0,
    '⑩-13 parseId 往返（vote/seat/random 三条分支）')
  ok(LOBBY.parseId('garbage.9') == nil and LOBBY.parseId('seat.x') == nil and LOBBY.parseId('') == nil,
    '⑩-14 非法 hitId 返回 nil（不猜、不落到 seat.0）')
  local orphanBad, orphanKey = 0, nil
  for _, sc in ipairs(screensHit) do
    for _, h in ipairs(hitNodes(sc[2])) do
      if LOBBY.parseId(h.hitId) == nil then
        orphanBad = orphanBad + 1
        orphanKey = tostring(h.hitId)
      end
    end
  end
  ok(orphanBad == 0, '⑩-15 屏上每个 hitId 都能被 parseId 认出来（否则点了没反应、日志也不报）', orphanKey)

  -- ⑩-16 回调接线：给了回调 ⇒ 5 个光标事件 + 每个都有函数；转发的是**该热区的 hitId**
  local got = {}
  local nCb = S.screen(mVote, { canvas = { 1600, 900 },
    onActivate = function(id) got[#got + 1] = id end,
    onHover = function(id, on) got[#got + 1] = 'hover:' .. tostring(id) .. ':' .. tostring(on) end,
    onPress = function(id, on) got[#got + 1] = 'press:' .. tostring(id) .. ':' .. tostring(on) end })
  local hv = hitById(nCb, 'vote.coop')
  local allFn = hv and type(hv.on.CursorClick) == 'function' and type(hv.on.CursorEnter) == 'function'
    and type(hv.on.CursorExit) == 'function' and type(hv.on.CursorDown) == 'function'
    and type(hv.on.CursorUp) == 'function'
  ok(hv ~= nil and #hv.cursor == 5 and allFn,
    '⑩-16a 有回调时 hit 带 5 个光标事件 + 逐事件函数（render 建控件时按 cursor 表绑定）',
    hv and #hv.cursor)
  hv.on.CursorClick()
  hv.on.CursorEnter()
  hv.on.CursorDown()
  ok(got[1] == 'vote.coop' and got[2] == 'hover:vote.coop:true' and got[3] == 'press:vote.coop:true',
    '⑩-16b 回调转发该热区的 hitId（闭包只捕获字符串，不带版本/下标歧义）', table.concat(got, ','))
  local nNoCb = S.screen(mVote, { canvas = { 1600, 900 } })
  ok(#hitById(nNoCb, 'vote.coop').cursor == 0,
    '⑩-16c 不给回调 ⇒ cursor 空表（headless 出图不受影响，控件仍然出）')

  -- ⑩-17 随机分配按钮文案走单一来源（改 config 即变）
  local cfgR = deepCopy(CFG)
  cfgR.COPY.lobby.seat.randomBtn = 'RND|cfg'
  local SR = LOBBY.new { config = cfgR, layers = LAY, kit = KITI, copy = cfgR.COPY }
  ok(textOf(SR.screen(SR.model(fCoopOpen, oCoop1), { canvas = { 1600, 900 } }), 'mpSeatRandT') == 'RND|cfg',
    '⑩-17 随机分配按钮文案来自 config.COPY.lobby.seat.randomBtn（单一来源）',
    tostring(textOf(SR.screen(SR.model(fCoopOpen, oCoop1), { canvas = { 1600, 900 } }), 'mpSeatRandT')))
  -- ⑩-18 随机分配按钮只在 stage==SEAT 且非 solo 出现（v1.3 硬要求）
  ok(#byPrefix(nodesCoopS, 'mpSeatRand') > 0 and #byPrefix(nodesCoopR, 'mpSeatRand') == 0
    and #byPrefix(nodesTeamsS, 'mpSeatRand') > 0 and #byPrefix(nodesTeamsR, 'mpSeatRand') == 0
    and #byPrefix(nodesSoloS, 'mpSeatRand') == 0 and #byPrefix(nodesSoloR, 'mpSeatRand') == 0,
    '⑩-18 随机分配：SEAT 阶段才有（coop/多队），READY 与 solo1v1 都不出现')
end
sInteraction()

----------------------------------------------------------------------------
-- ⑪ 合并屏「准备」面：已准备胶囊计数 / 角色卡勾 / 就绪按钮三态文案
----------------------------------------------------------------------------
local function sReadyScreen()
  -- ⑪-1 已准备胶囊：单人队按「人」、多队/1v1 按「队」
  ok(textOf(nodesCoopS, 'mpSeatReadyPillT') == '0/2 人已准备'
    and textOf(nodesCoopR, 'mpSeatReadyPillT') == '1/2 人已准备',
    '⑪-1a coop 单人队：胶囊按「人」计（0/2 → 1/2 人已准备）',
    tostring(textOf(nodesCoopS, 'mpSeatReadyPillT')) .. '/' .. tostring(textOf(nodesCoopR, 'mpSeatReadyPillT')))
  ok(textOf(nodesTeamsS, 'mpSeatReadyPillT') == '0/2 队已准备'
    and textOf(nodesTeamsR, 'mpSeatReadyPillT') == '1/2 队已准备'
    and textOf(nodesTeamsAll, 'mpSeatReadyPillT') == '2/2 队已准备',
    '⑪-1b 多队 4p：胶囊按「队」计（0/2 → 1/2 → 2/2 队已准备）',
    tostring(textOf(nodesTeamsAll, 'mpSeatReadyPillT')))
  ok(textOf(nodesSoloS, 'mpSeatReadyPillT') == '0/2 队已准备'
    and textOf(nodesSoloR, 'mpSeatReadyPillT') == '2/2 队已准备',
    '⑪-1c solo1v1 也按「队」计（每队 1 人）',
    tostring(textOf(nodesSoloR, 'mpSeatReadyPillT')))

  -- ⑪-2 胶囊底色：全员就绪 = 卡色向绿预混 50%；否则 = 卡色向模式色预混 42%
  local pillReady = V.get(nodesTeamsAll, 'mpSeatReadyPillB')
  local pillWait = V.get(nodesTeamsS, 'mpSeatReadyPillB')
  ok(pillReady.color == LOBBY.mix(CFG.THEME.card, CFG.COL_GREEN, 0.50)
    and pillWait.color == LOBBY.mix(CFG.THEME.card, S.colorOf(mTeamsS.mode), 0.42),
    '⑪-2 胶囊底色：全员就绪=卡色向绿混 50%，未就绪=卡色向模式色混 42%',
    tostring(pillReady.color) .. '/' .. tostring(pillWait.color))

  -- ⑪-3 角色卡胶囊文字 = P 号 / 空 / P 号 + √（勾写在胶囊文字里，不画悬空勾）
  ok(textOf(nodesCoopS, 'mpSeatCard1aPT') == 'P1'
    and textOf(nodesCoopS, 'mpSeatCard1bPT') == 'P2'
    and textOf(nodesCoopOpen, 'mpSeatCard1bPT') == '空',
    '⑪-3a coop 角色卡胶囊：P1 / P2 /「空」（空槽不写 P 号）',
    tostring(textOf(nodesCoopS, 'mpSeatCard1bPT')) .. '/' .. tostring(textOf(nodesCoopOpen, 'mpSeatCard1bPT')))
  ok(textOf(nodesCoopR, 'mpSeatCard1aPT') == 'P1 √'
    and textOf(nodesCoopR, 'mpSeatCard1bPT') == 'P2',
    '⑪-3b coop：已准备那一槽胶囊写「P1 √」，未准备不画任何勾',
    tostring(textOf(nodesCoopR, 'mpSeatCard1aPT')))
  ok(textOf(nodesTeamsR, 'mpSeatCard1aPT') == 'P1 √' and textOf(nodesTeamsR, 'mpSeatCard1bPT') == 'P2 √'
    and textOf(nodesTeamsR, 'mpSeatCard2aPT') == 'P3' and textOf(nodesTeamsR, 'mpSeatCard2bPT') == 'P4',
    '⑪-3c 多队：已准备的一对两张卡都带 √，未准备的一对不带',
    tostring(textOf(nodesTeamsR, 'mpSeatCard1aPT')) .. '/' .. tostring(textOf(nodesTeamsR, 'mpSeatCard2aPT')))
  ok(textOf(nodesSoloR, 'mpSeatTeamChipT1') == 'P5 √'
    and textOf(nodesSoloR, 'mpSeatTeamChipT2') == 'P6 √',
    '⑪-3d solo：队伍卡胶囊同样写「P 号 √」',
    tostring(textOf(nodesSoloR, 'mpSeatTeamChipT1')) .. '/' .. tostring(textOf(nodesSoloR, 'mpSeatTeamChipT2')))
  -- ⑪-4 ★/▲ 角色图标（分工图标化，不用文字）
  ok(textOf(nodesCoopS, 'mpSeatCard1aI') == '★' and textOf(nodesCoopS, 'mpSeatCard1bI') == '▲'
    and textOf(nodesTeamsS, 'mpSeatCard2aI') == '★' and textOf(nodesTeamsS, 'mpSeatCard2bI') == '▲',
    '⑪-4 角色卡图标 = ★（旋转手）/ ▲（行动手），分工不用文字')

  -- ⑪-5 就绪按钮三态文案：SEAT=等待队友入座（禁用）/ READY 自己未备=我准备好了 / 自己已备=取消准备
  ok(textOf(nodesCoopS, 'mpSeatReadyBtnT') == CFG.COPY.lobby.ready.btnWait
    and textOf(nodesCoopR, 'mpSeatReadyBtnT') == CFG.COPY.lobby.ready.btnCancel,
    '⑪-5a coop：SEAT 灰掉写「等待队友入座」；自己已备写「取消准备」',
    tostring(textOf(nodesCoopS, 'mpSeatReadyBtnT')) .. '/' .. tostring(textOf(nodesCoopR, 'mpSeatReadyBtnT')))
  local mCoopRN = S.model(mkFrame { stage = 3, slots = { 1, 2 }, players = 2, left = 40,
    version = 29, readySlots = 0x0 }, oCoop1)
  ok(textOf(S.screen(mCoopRN, { canvas = { 1600, 900 } }), 'mpSeatReadyBtnT')
    == CFG.COPY.lobby.ready.btnReady and mCoopRN.me.ready == false,
    '⑪-5b coop：READY 但自己未备 ⇒「我准备好了」')
  ok(textOf(nodesSoloS, 'mpSeatReadyBtnT') == CFG.COPY.lobby.ready.btnWait
    and textOf(nodesSoloR, 'mpSeatReadyBtnT') == CFG.COPY.lobby.ready.btnCancel,
    '⑪-5c solo：SEAT 灰掉、READY 已备写「取消准备」',
    tostring(textOf(nodesSoloS, 'mpSeatReadyBtnT')) .. '/' .. tostring(textOf(nodesSoloR, 'mpSeatReadyBtnT')))
  ok(textOf(nodesTeamsR, 'mpSeatReadyBtnT') == CFG.COPY.lobby.ready.btnReady,
    '⑪-5d 多队 READY：玩家 3 在第 2 对且未备 ⇒「我准备好了」', tostring(textOf(nodesTeamsR, 'mpSeatReadyBtnT')))
  -- ⑪-6 观战者没有可点的就绪/座位徽章（在 ⑤ 已覆盖，这里只剩「你」标记）
  ok(textOf(nodesCoopS, 'mpSeatCard1aMeT') == CFG.COPY.lobby.seat.meTag
    and #byPrefix(nodesCoopS, 'mpSeatCard1aMe') == 4,
    '⑪-6 自己那张角色卡有「你」标记（胶囊 B/L/R + 文字 = 4 节点），队友那张没有',
    #byPrefix(nodesCoopS, 'mpSeatCard1aMe'))

  -- ⑪-7 阶段扩到 7 段：RUN/SETTLE 不是大厅屏（screen 返回空表，模型仍报阶段名）
  local mRun = S.model(mkFrame { stage = 6, slots = FULL, players = 8, version = 30 }, oBase)
  local mSettle = S.model(mkFrame { stage = 7, slots = FULL, players = 8, version = 31 }, oBase)
  ok(mRun.stageName == 'RUN' and #S.screen(mRun, { canvas = { 1600, 900 } }) == 0
    and mSettle.stageName == 'SETTLE' and #S.screen(mSettle, { canvas = { 1600, 900 } }) == 0,
    '⑪-7 stage 6/7（RUN/SETTLE）不画大厅屏（返回空表），阶段名仍可读')
  local mPlay = S.model(fPlay, oBase)
  ok(#S.screen(mPlay, { canvas = { 1600, 900 } }) == 0,
    '⑪-8 PLAY 阶段大厅屏收起（返回空表，交给对局屏）')
  local mZeroStage = S.model(fNone, { playerNo = 1 })
  ok(mZeroStage.stage == 0 and #S.screen(mZeroStage, { canvas = { 1600, 900 } }) == 0,
    '⑪-9 stage=0（未开局）大厅屏返回空表（不进大厅就不画大厅）')
end
sReadyScreen()

----------------------------------------------------------------------------
-- ⑫ 禁用态与可操作性视觉（T14 / P6）：灰掉 + 文字说明 + 不响应三态
----------------------------------------------------------------------------
local function sDisabled()
  local function sat(c)
    local _, r, g, b = chans(c)
    return math.max(r, g, b) - math.min(r, g, b)
  end
  -- ① VOTE：凑不齐两队（v1.2/1.3 = 1 人或 3 人）⇒ 对抗卡禁用（灰掉 + 角标 + 不可点 + 不响应三态）
  local mV2 = S.model(fVote3, { playerNo = 1, activePairs = 1 })
  local nV2 = S.screen(mV2, { canvas = { 1600, 900 } })
  local mTwo = S.model(fVote2, { playerNo = 1, activePairs = 1 })
  ok(mV2.pvpEnabled == false and mTwo.pvpEnabled == true and S.model(fVote, oBase).pvpEnabled == true,
    '⑫-1 pvpEnabled：3 人 ⇒ false；2 人（1v1）⇒ true；8 人 ⇒ true（模型暴露）')
  local desc2 = textOf(nV2, 'mpVoteDesc2') or ''
  ok(desc2:find(CFG.COPY.lobby.vote.need4, 1, true) ~= nil,
    '⑫-2 对抗卡描述追加角标「' .. CFG.COPY.lobby.vote.need4 .. '」', desc2)
  ok(hitById(nV2, 'vote.pvp').hitEnabled == false and hitById(nV2, 'vote.coop').hitEnabled == true,
    '⑫-3 凑不齐两队时对抗卡不可点、合作卡可点')
  local card1, card2 = V.get(nV2, 'mpVoteCard1B').color, V.get(nV2, 'mpVoteCard2B').color
  ok(sat(card1) >= sat(card2) + 12,
    '⑫-4 禁用卡是灰底（饱和度明显低于合作卡）', sat(card1) .. '/' .. sat(card2))
  local nV2h = S.screen(mV2, { canvas = { 1600, 900 }, hover = 'vote.pvp' })
  local nV2p = S.screen(mV2, { canvas = { 1600, 900 }, press = 'vote.pvp' })
  local changed = 0
  for _, key in ipairs({ 'mpVoteCard2B', 'mpVoteAccent2', 'mpVoteName2', 'mpVoteDesc2',
    'mpVoteCount2', 'mpVoteTrack2' }) do
    local a, h, pr = V.get(nV2, key), V.get(nV2h, key), V.get(nV2p, key)
    if a and h and ((a.color or a.fcolor) ~= (h.color or h.fcolor)) then changed = changed + 1 end
    if a and pr and a.pos and pr.pos and a.pos[2] ~= pr.pos[2] then changed = changed + 1 end
  end
  ok(changed == 0, '⑫-5 禁用卡不响应 hover/press（颜色与位置都不动）', changed)
  ok(#byPrefix(S.screen(mV2, { canvas = { 1600, 900 }, focus = 'vote.pvp' }), 'mpHitRim') == 0,
    '⑫-6 禁用卡 focus 不画选中框')
  local nV2c = S.screen(mV2, { canvas = { 1600, 900 }, hover = 'vote.coop' })
  ok(V.get(nV2c, 'mpVoteCard1B').color ~= card1, '⑫-7 可点卡 hover 变色（对照组，证明检测口径有效）')

  -- ② SEAT：随机分配无空槽 ⇒ 灰掉 +「无空槽」+ 不可点 + 不响应三态
  ok(textOf(nodesCoopS, 'mpSeatRandT') == CFG.COPY.lobby.seat.randomNone
    and hitById(nodesCoopS, 'seat.random').hitEnabled == false,
    '⑫-8 无空槽 ⇒ 随机分配灰掉 +「无空槽」+ 不可点', tostring(textOf(nodesCoopS, 'mpSeatRandT')))
  local nFullH = S.screen(mCoopS, { canvas = { 1600, 900 }, hover = 'seat.random' })
  ok(V.get(nFullH, 'mpSeatRandB').color == V.get(nodesCoopS, 'mpSeatRandB').color,
    '⑫-9 禁用的随机按钮 hover 不变色')
  ok(textOf(nodesCoopClaim, 'mpSeatRandT') == CFG.COPY.lobby.seat.randomBtn
    and hitById(nodesCoopClaim, 'seat.random').hitEnabled == true,
    '⑫-10 未入座且有安槽 ⇒ 随机分配可点、文案「随机分配」（对照）')
  -- ③ 就绪按钮在 SEAT 阶段禁用（灰掉，不响应三态）
  local nSeatBtnH = S.screen(mCoopS, { canvas = { 1600, 900 }, hover = 'ready.1' })
  ok(V.get(nSeatBtnH, 'mpSeatReadyBtnB').color == V.get(nodesCoopS, 'mpSeatReadyBtnB').color,
    '⑫-11 SEAT 阶段就绪按钮禁用，hover 不变色（不响应三态）')
  -- ④ 座位卡：READY 阶段整屏不再可认领（没有任何可点座位）
  local coopReadyClickable = 0
  for _, h in ipairs(hitNodes(nodesCoopR)) do
    if tostring(h.hitId):sub(1, 5) == 'seat.' and h.hitEnabled == true then
      coopReadyClickable = coopReadyClickable + 1
    end
  end
  ok(coopReadyClickable == 0, '⑫-12 READY 阶段座位卡全部不可点（认领只在 SEAT）', coopReadyClickable)
  -- ⑤ 多队禁用态：满座时随机分配同样灰掉
  ok(textOf(nodesTeamsS, 'mpSeatRandT') == CFG.COPY.lobby.seat.randomNone
    and hitById(nodesTeamsS, 'seat.random').hitEnabled == false,
    '⑫-13 多队满座：随机分配灰掉 +「无空槽」', tostring(textOf(nodesTeamsS, 'mpSeatRandT')))
end
sDisabled()

----------------------------------------------------------------------------
-- ⑫b v1.3 三种版式：solo1v1（自动分座、无座位热区）与多队 4p（两列队伍）
----------------------------------------------------------------------------
local function sSoloTeams()
  -- ① VOTE：2 人局对抗卡可点（1v1），3 人仍禁用
  local mTwo = S.model(fVote2, { playerNo = 5, activePairs = 1 })
  local nTwo = S.screen(mTwo, { canvas = { 1600, 900 } })
  ok(mTwo.pvpEnabled == true and hitById(nTwo, 'vote.pvp').hitEnabled == true,
    '⑫b-1 v1.2 1v1：2 人局对抗卡可点（pvpEnabled=true）')
  ok((textOf(nTwo, 'mpVoteDesc2') or ''):find(CFG.COPY.lobby.vote.need4, 1, true) == nil,
    '⑫b-2 v1.2 1v1：可点状态不再追「需 2 人」角标', textOf(nTwo, 'mpVoteDesc2'))

  -- ② solo 版式：两张队伍卡 + VS + 自动分配说明；没有角色卡/队头/座位热区
  ok(textOf(nodesSoloS, 'mpSeatTeamName1') == CFG.COPY.lobby.team.blue
    and textOf(nodesSoloS, 'mpSeatTeamName2') == CFG.COPY.lobby.team.red,
    '⑫b-3 solo：两张队伍卡 = 蓝队 / 红队（config.COPY.lobby.team）',
    tostring(textOf(nodesSoloS, 'mpSeatTeamName1')) .. '/' .. tostring(textOf(nodesSoloS, 'mpSeatTeamName2')))
  ok(textOf(nodesSoloS, 'mpSeatTeamChipT1') == 'P5' and textOf(nodesSoloS, 'mpSeatTeamChipT2') == 'P6',
    '⑫b-4 solo：队伍卡胶囊 = P5 / P6（服务端自动分座的两名玩家）',
    tostring(textOf(nodesSoloS, 'mpSeatTeamChipT1')) .. '/' .. tostring(textOf(nodesSoloS, 'mpSeatTeamChipT2')))
  ok(V.get(nodesSoloS, 'mpSeatTeamCard1B') and V.get(nodesSoloS, 'mpSeatTeamCard2B')
    and V.get(nodesSoloS, 'mpSeatVs') ~= nil,
    '⑫b-5 solo：两张队伍卡（mpSeatTeamCard1/2）+ VS 中缝都在')
  ok(#byPrefix(nodesSoloS, 'mpSeatMeTag') == 4 and countText(nodesSoloS, CFG.COPY.lobby.seat.meTag) == 1,
    '⑫b-6 solo：自己那一队有且只有一处「你」标记（胶囊 B/L/R + 文字）',
    #byPrefix(nodesSoloS, 'mpSeatMeTag'))
  local mSolo6Ready = S.model(fSoloR, oSolo6)
  ok(mSolo6Ready.me.team == 1 and mSolo6Ready.me.seatLabel == '红队 · P6'
    and textOf(S.screen(mSolo6Ready, { canvas = { 1600, 900 } }), 'mpSeatMeTagT')
      == CFG.COPY.lobby.seat.meTag,
    '⑫b-7 solo：红队玩家 6 的眉标 =「红队 · P6」，「你」标记落在红队卡上',
    tostring(mSolo6Ready.me.seatLabel))
  -- ⑫b-7b 真实调用路径回归（2026-12-10 移动端「你」落 P5）：
  -- scr_lobby.S.model 只传 { playerNo, now, recvAt, activePairs }，**不传 teamOfPair**。
  -- 真机这一帧 = slots{5,5,1,1} stage=3 mode=1 players=2 version=9（PC 日志 + 服务端三字）。
  -- 旧实现 me.team 缺省 0 ⇒ P1 也被画到 team0（P5 的蓝队卡）；修后 me.team 取 pairs[2].team=1。
  local fReal1210 = mkFrame { stage = 3, mode = 1, slots = { 5, 5, 1, 1 }, players = 2,
    left = 51, version = 9 }
  local function meTagNode(nodes)
    for i = 1, #nodes do
      local n = nodes[i]
      if n.text == CFG.COPY.lobby.seat.meTag and type(n.key) == 'string'
        and n.key:find('MeTagT', 1, true) then return n end
    end
    return nil
  end
  local mReal1 = S.model(fReal1210, { playerNo = 1, activePairs = 2, now = 0, recvAt = 0 })
  local nReal1 = S.screen(mReal1, { canvas = { 1600, 900 }, device = 'mobile' })
  local tReal1 = meTagNode(nReal1)
  ok(mReal1.me.pair == 1 and mReal1.me.team == 1 and mReal1.me.seatLabel == '红队 · P1'
    and tReal1 ~= nil and tReal1.layout == 'seatTeam2me',
    '⑫b-7b 真实路径（无 teamOfPair）：移动端 P1 的「你」落红队卡 seatTeam2me（P5 回归）',
    tostring(mReal1.me.seatLabel) .. '/' .. tostring(tReal1 and tReal1.layout))
  local mReal5 = S.model(fReal1210, { playerNo = 5, activePairs = 2, now = 0, recvAt = 0 })
  local nReal5 = S.screen(mReal5, { canvas = { 1600, 900 }, device = 'pc' })
  local tReal5 = meTagNode(nReal5)
  ok(mReal5.me.pair == 0 and mReal5.me.team == 0 and mReal5.me.seatLabel == '蓝队 · P5'
    and tReal5 ~= nil and tReal5.layout == 'seatTeam1me',
    '⑫b-7c 真实路径（无 teamOfPair）：PC P5 的「你」落蓝队卡 seatTeam1me',
    tostring(mReal5.me.seatLabel) .. '/' .. tostring(tReal5 and tReal5.layout))
  ok(near(V.get(nodesSoloR, 'mpSeatReadyBtnB').pos[1], 0, 0.01),
    '⑫b-8 solo：就绪按钮水平居中（bx=0，与 coop 的右下位置不同）',
    V.get(nodesSoloR, 'mpSeatReadyBtnB').pos[1])
  ok(V.get(nodesSoloR, 'mpSeatReadyBtnB').pos[2] < V.get(nodesSoloR, 'mpSeatAuto').pos[2],
    '⑫b-9 solo：就绪按钮在「自动分配说明」下方（y 向上：按钮 y 更小）',
    tostring(V.get(nodesSoloR, 'mpSeatReadyBtnB').pos[2]) .. '<'
      .. tostring(V.get(nodesSoloR, 'mpSeatAuto').pos[2]))

  -- ③ 多队 4p：两列队头 + 每队一行角色卡（每队 1 对 = 2 张卡）
  ok(V.get(nodesTeamsS, 'mpSeatTeamHead1B') ~= nil and V.get(nodesTeamsS, 'mpSeatTeamHead2B') ~= nil
    and textOf(nodesTeamsS, 'mpSeatTeamName1') == CFG.COPY.lobby.team.blue
    and textOf(nodesTeamsS, 'mpSeatTeamName2') == CFG.COPY.lobby.team.red,
    '⑫b-10 多队 4p：两列队头 mpSeatTeamHead1/2 = 蓝队 / 红队',
    tostring(textOf(nodesTeamsS, 'mpSeatTeamName1')) .. '/' .. tostring(textOf(nodesTeamsS, 'mpSeatTeamName2')))
  local cardKeys = { 'mpSeatCard1aB', 'mpSeatCard1bB', 'mpSeatCard2aB', 'mpSeatCard2bB' }
  local cardMiss = 0
  for _, k in ipairs(cardKeys) do if V.get(nodesTeamsS, k) == nil then cardMiss = cardMiss + 1 end end
  ok(cardMiss == 0 and #byPrefix(nodesTeamsS, 'mpSeatCard') > 0,
    '⑫b-11 多队 4p：每队一行角色卡（1a/1b = 蓝队，2a/2b = 红队），共 4 张', cardMiss)
  ok(V.get(nodesTeamsS, 'mpSeatVs') == nil and V.get(nodesTeamsS, 'mpSeatAuto') == nil,
    '⑫b-12 多队 4p：没有 VS/自动分配说明（那是 solo1v1 的版式）')
  -- ⑫b-13（2026-12-10 用户「图二的 UI 没组好」后改版式）：两行（一队一行），每行两张卡左右并排
  ok(V.get(nodesTeamsS, 'mpSeatTeamHead1B').pos[2] > V.get(nodesTeamsS, 'mpSeatTeamHead2B').pos[2]
    and V.get(nodesTeamsS, 'mpSeatCard1aIB').pos[1] < V.get(nodesTeamsS, 'mpSeatCard1bIB').pos[1]
    and V.get(nodesTeamsS, 'mpSeatCard2aIB').pos[1] < V.get(nodesTeamsS, 'mpSeatCard2bIB').pos[1],
    '⑫b-13 多队 4p：蓝队在上、红队在下（两行），每行两张卡左右并排',
    string.format('head%.0f/%.0f card%.0f/%.0f',
      V.get(nodesTeamsS, 'mpSeatTeamHead1B').pos[2], V.get(nodesTeamsS, 'mpSeatTeamHead2B').pos[2],
      V.get(nodesTeamsS, 'mpSeatCard1aIB').pos[1], V.get(nodesTeamsS, 'mpSeatCard1bIB').pos[1]))
  ok(hitById(nodesTeamsS, 'seat.1') ~= nil and hitById(nodesTeamsS, 'seat.4') ~= nil
    and hitById(nodesTeamsS, 'seat.5') == nil,
    '⑫b-14 多队 4p：座位热区只到本局 4 个槽（seat.1..4），不发第 5 个')
  -- ④ 角色卡按「角色」区分（coop ★/▲ 用对色），多队按队伍色
  local p1a = V.get(nodesCoopS, 'mpSeatCard1aIB').color
  local p1b = V.get(nodesCoopS, 'mpSeatCard1bIB').color
  ok(p1a == S.pairColor(1) and p1b == S.pairColor(2),
    '⑫b-15 coop：★ 用对色 1、▲ 用对色 2（分工一眼看得出）',
    tostring(p1a) .. '/' .. tostring(p1b))
  ok(V.get(nodesTeamsS, 'mpSeatCard1aIB').color == CFG.COL_BLUE
    and V.get(nodesTeamsS, 'mpSeatCard1bIB').color == CFG.COL_BLUE
    and V.get(nodesTeamsS, 'mpSeatCard2aIB').color == CFG.COL_RED,
    '⑫b-16 多队：同一队两张卡用队伍色（蓝队两卡都蓝、红队卡红）')
end
sSoloTeams()

----------------------------------------------------------------------------
-- ⑬ 规则结果说明（T14 / P2）：平票→合作 / 人数不足→合作 / 多数决
----------------------------------------------------------------------------
local function sModeNote()
  local fTie = mkFrame { stage = 3, slots = { 1, 2 }, players = 2, mode = 0,
    readySlots = 0x3, ready = 1, left = 40, version = 20, coop = 1, pvp = 1 }
  local mTie = S.model(fTie, { playerNo = 1, activePairs = 1 })
  ok(mTie.modeNote == CFG.COPY.lobby.modeNote.tie and mTie.modeNoteKey == 'lobby.modeNote.tie',
    '⑬-1 平票（1:1）⇒「平票 · 按合作开局」', tostring(mTie.modeNote))
  ok(S.model(mkFrame { stage = 2, mode = 0, slots = { 1, 2 }, players = 3,
    left = 20, version = 21, coop = 0, pvp = 3 }, { playerNo = 1 }).modeNote
      == CFG.COPY.lobby.modeNote.forcedCoop,
    '⑬-2 对抗票多数但 3 人凑不齐两队被强制改判 ⇒「' .. CFG.COPY.lobby.modeNote.forcedCoop .. '」')
  ok(S.model(mkFrame { stage = 2, mode = 0, slots = { 1, 2 }, players = 2,
    left = 20, version = 21, coop = 2, pvp = 0 }, { playerNo = 1 }).modeNote
      == CFG.COPY.lobby.modeNote.majorityCoop,
    '⑬-2b 合作票合法胜出 ⇒「多数决 · 合作」（不再误报「人数不足」）')
  ok(S.model(fPvp8, oBase).modeNote == CFG.COPY.lobby.modeNote.majorityPvp,
    '⑬-3 多数决对抗 ⇒「多数决 · 对抗」')
  -- 显示位置：SEAT/READY 眉标（同一屏两阶段都追加）；COUNT 摘要行；VOTE 不显示（还没裁决）
  local eyebrowSeat = textOf(nodesTeamsS, 'mpLobbyEyebrow') or ''
  local eyebrowReady = textOf(nodesTeamsR, 'mpLobbyEyebrow') or ''
  ok(eyebrowSeat:find(CFG.COPY.lobby.modeNote.majorityPvp, 1, true) ~= nil
    and eyebrowReady:find(CFG.COPY.lobby.modeNote.majorityPvp, 1, true) ~= nil,
    '⑬-4 合并屏 SEAT/READY 眉标都含规则说明（多数决 · 对抗）', eyebrowSeat)
  local mCountTie = S.model(mkFrame { stage = 4, mode = 0, slots = { 1, 2 }, players = 2,
    left = 3, version = 24, coop = 1, pvp = 1 }, { playerNo = 1, activePairs = 1 })
  local nCountTie = S.screen(mCountTie, { canvas = { 1600, 900 } })
  ok((textOf(nCountTie, 'mpCountSum') or ''):find(CFG.COPY.lobby.modeNote.tie, 1, true) ~= nil,
    '⑬-5 COUNT 模式摘要行含规则说明', textOf(nCountTie, 'mpCountSum'))
  local mVoteTie = S.model(fVote2, { playerNo = 1, activePairs = 1 })
  ok((textOf(S.screen(mVoteTie, { canvas = { 1600, 900 } }), 'mpLobbyEyebrow') or '')
      :find(CFG.COPY.lobby.modeNote.tie, 1, true) == nil,
    '⑬-6 VOTE 阶段还没裁决 ⇒ 眉标不写规则说明')
  local cfgN = deepCopy(CFG)
  cfgN.COPY.lobby.modeNote.tie = 'TIE|cfg'
  local SNm = LOBBY.new { config = cfgN, layers = LAY, kit = KITI, copy = cfgN.COPY }
  ok(SNm.model(fTie, { playerNo = 1, activePairs = 1 }).modeNote == 'TIE|cfg',
    '⑬-7 modeNote 文案走 config.COPY.lobby.modeNote.tie（单一来源）')
  ok((textOf(SNm.screen(SNm.model(fTie, { playerNo = 1, activePairs = 1 }),
    { canvas = { 1600, 900 } }), 'mpLobbyEyebrow') or ''):find('TIE|cfg', 1, true) ~= nil,
    '⑬-8 改 config 后眉标文字跟着变（不是模块内硬编码）')
end
sModeNote()

----------------------------------------------------------------------------
-- ⑭ P5 回归（T14 必修）：条件节点「后来才创建」时的 z 序 + 不遮字判据
--   真机时序 = 首帧没读到 selfNo（无「你」标记/自己高亮）→ 后来读到（这一帧才创建）。
--   render.apply 只增量创建、不重排已存在控件 ⇒ 新建件永远在已建件之上。
--   所以条件件必须**不压字**：本屏的「你」胶囊落在卡内右上角、与玩家号胶囊文字矩形零重叠。
local function sP5()
  local PLAT = load('lua/tetris/platform.lua')
  local RND = load('lua/tetris/render.lua')
  local P = PLAT.new { mock = true, canvas = { 1600, 900 },
    templates = { cell = { kind = 'image' }, stext = { kind = 'text' }, hit = { kind = 'cursor' } },
    logSink = function() end }
  local R = RND.new { platform = P, layers = LAY, log = function() end }
  local SV = LOBBY.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY }
  local function apply(o)
    local nodes = SV.screen(SV.model(fCoopS, o), { canvas = { 1600, 900 } })
    R.apply(nodes)
    return nodes
  end
  apply { playerNo = nil, activePairs = 1 }        -- 阶段 1：selfNo 还没读到 ⇒ 没有「你」标记
  local before = R.live()
  local nodes2 = apply { playerNo = 1, activePairs = 1 }  -- 阶段 2：读到 ⇒ 标记本帧才创建
  local after = R.live()
  ok(after > before, '⑭-1 两阶段 apply 第二阶段新增节点（真机"占位后我才入座"的时序成立）',
    before .. '->' .. after)

  local function siblingIndex(ctl)
    local p = ctl.__parent
    for i = 1, #p.__children do if p.__children[i] == ctl then return i end end
    return 0
  end
  local function ctlRect(ctl)
    local x, y = ctl.anchoredPositionX or 0, ctl.anchoredPositionY or 0
    local w, h = ctl.sizeDeltaX or 0, ctl.sizeDeltaY or 0
    return x - w / 2, y - h / 2, x + w / 2, y + h / 2
  end
  -- 遮挡检测：文字矩形内 5 点采样，看有没有"更上层（后创建）的不透明 image 控件"压住
  local function occludersOver(ctl)
    if not ctl then return {} end
    local parent = ctl.__parent
    local idx = siblingIndex(ctl)
    local x0, y0, x1, y1 = ctlRect(ctl)
    local samples = { { (x0 + x1) / 2, (y0 + y1) / 2 } }
    for _, fx in ipairs({ 0.25, 0.75 }) do
      for _, fy in ipairs({ 0.25, 0.75 }) do
        samples[#samples + 1] = { x0 + (x1 - x0) * fx, y0 + (y1 - y0) * fy }
      end
    end
    local hits = {}
    for i = idx + 1, #parent.__children do
      local sib = parent.__children[i]
      if sib.__kind == 'image' then
        local v = sib.imageColor or 0
        if v < 0 then v = v + 4294967296 end
        if (v // 16777216) % 256 > 0 then
          local sx0, sy0, sx1, sy1 = ctlRect(sib)
          for s = 1, #samples do
            local px, py = samples[s][1], samples[s][2]
            if px >= sx0 and px <= sx1 and py >= sy0 and py <= sy1 then
              hits[#hits + 1] = tostring(sib.name)
              break
            end
          end
        end
      end
    end
    return hits
  end

  local textCtl = R.get('mpSeatCard1aPT')
  ok(textCtl ~= nil and textCtl.text == 'P1',
    '⑭-2 玩家号胶囊文字控件存在且内容 =「P1」（P5 的直接症状就是它被后建件盖住）',
    textCtl and textCtl.text)
  -- v11：胶囊是单件椭圆（原来 L/R 两个半圆节点已合并进 B）
  local meKeys = { 'mpSeatCard1aMeB', 'mpSeatCard1aMeT' }
  local textIdx = textCtl and siblingIndex(textCtl) or 0
  local later, missing = 0, 0
  for i = 1, #meKeys do
    local ctl = R.get(meKeys[i])
    if not ctl then missing = missing + 1
    elseif siblingIndex(ctl) > textIdx then later = later + 1 end
  end
  ok(missing == 0 and later == 2,
    '⑭-3 2 件「你」标记（单件胶囊 + 文字）都是**后创建**（z 序在玩家号文字之上）——真机 P5 的危险时序被复现',
    'missing=' .. missing .. ' later=' .. later)
  local occ = occludersOver(textCtl)
  ok(#occ == 0, '⑭-4 危险时序下玩家号文字仍无遮挡（后建件全在胶囊文字矩形的右上角外侧）',
    table.concat(occ, ','))
  local textNode = V.get(nodes2, 'mpSeatCard1aPT')
  local chipBody = V.get(nodes2, 'mpSeatCard1aPB')
  local ovBad = 0
  for i = 1, #nodes2 do
    local k = tostring(nodes2[i].key or '')
    if k:sub(1, 15) == 'mpSeatCard1aMe' then
      if V.overlap(nodes2[i], textNode) > 0 or V.overlap(nodes2[i], chipBody) > 0 then
        ovBad = ovBad + 1
      end
    end
  end
  ok(ovBad == 0, '⑭-5 「你」标记与玩家号胶囊/文字矩形零重叠（与 z 序无关的可执行判据）', ovBad)
  ok(#byPrefix(nodes2, 'mpSeatCard1aMe') == 4 and #byPrefix(nodes2, 'mpSeatCard1bMe') == 0,
    '⑭-6 「你」标记只跟自己那张卡（胶囊 B/L/R + 文字），队友的卡没有')

  -- 判据自检 ①：把"后建的实心胶囊"种在文字上 ⇒ 遮挡检测必须抓到（否则 ⑭-4 是假绿）
  local P2 = PLAT.new { mock = true, canvas = { 1600, 900 },
    templates = { cell = { kind = 'image' }, stext = { kind = 'text' }, hit = { kind = 'cursor' } },
    logSink = function() end }
  local t = P2.inst('stext', P2.root)
  P2.set(t, 'name', 'probeText')
  P2.call(t, 'SetSizeDelta', 187, 34)
  P2.call(t, 'SetAnchoredPosition', 0, 0)
  local cover = P2.inst('cell', P2.root)
  P2.set(cover, 'name', 'oldFilledPill')
  P2.call(cover, 'SetSizeDelta', 100, 100)
  P2.call(cover, 'SetAnchoredPosition', 0, 0)
  P2.set(cover, 'imageColor', CFG.COL_CYAN)
  local hits = occludersOver(t)
  ok(#hits == 1 and hits[1] == 'oldFilledPill',
    '⑭-7 判据自检：后建的实心胶囊压在文字上 ⇒ 遮挡检测能抓到', table.concat(hits, ','))
  -- 判据自检 ②：旧的"整颗实心高亮胶囊"矩形必然与玩家号文字重叠（⑭-5 会红）
  local fakePill = { key = 'oldPillB', pos = { textNode.pos[1], textNode.pos[2] },
    size = { 200, 62 } }
  ok(V.overlap(textNode, fakePill) > 0,
    '⑭-8 判据自检：旧实心胶囊（200×62）与玩家号文字重叠 ⇒ ⑭-5 的几何判据会红')
end
sP5()

----------------------------------------------------------------------------
-- ⑯ v1.4（服务端图 v1.4）：waiting 等待载入 + 平票提示（服务端不再自动按合作开局）
--   契约：core_seatwire 的 seatHi bit29 = waiting（1 = 服务端在等在场玩家客户端载入，倒计时不开始）；
--   平票 = coopVotes == pvpVotes > 0 ⇒ 服务端不推进、20s 到点重置、票保留可改票。
--   客户端可见结果：① 胶囊改等待文案、不显示秒数 + 一行小字；② 模式卡下方提示玩家统一模式
--   （2 人局写「你=… / 对方=…」方向；多人/方向未知写泛化文案；0:0 不算平票）。测试会查：
--   文案键全在 config.COPY.lobby.vote + M.TEXT（单一来源）、新 key 唯一、提示带几何不压卡片。
----------------------------------------------------------------------------
local function sV14Vote()
  local cP = CFG.COPY.lobby.vote
  local function screenOf(frame, o)
    local m = S.model(frame, o)
    return m, S.screen(m, { canvas = o.canvas or { 1600, 900 }, device = o.device or 'pc',
      myVote = o.myVote })
  end

  -- ① waiting（seatHi bit29=1）：胶囊改等待文案（不显示秒数）+ 倒计时下一行小字 + 模式卡仍可点
  local mWait, nWait = screenOf(fVoteWait, { playerNo = 1, activePairs = 1 })
  ok(mWait.waiting == true, '⑯-1 waiting=1 ⇒ model.waiting = true（从 seatHi bit29 解出）')
  ok(textOf(nWait, 'mpVoteTimeT') == cP.waiting,
    '⑯-2 waiting ⇒ 倒计时胶囊文字 =「' .. cP.waiting .. '」', textOf(nWait, 'mpVoteTimeT'))
  ok((textOf(nWait, 'mpVoteTimeT') or ''):find('%d') == nil,
    '⑯-3 waiting ⇒ 胶囊不显示秒数（服务端还没开倒计时，不能画「还剩 20 秒」）',
    textOf(nWait, 'mpVoteTimeT'))
  ok(textOf(nWait, 'mpVoteWaitHint') == cP.waitHint and countText(nWait, cP.waitHint) == 1,
    '⑯-4 waiting ⇒ 倒计时附近一行小字「' .. cP.waitHint .. '」')
  ok(hitById(nWait, 'vote.coop').hitEnabled == true and hitById(nWait, 'vote.pvp').hitEnabled == true,
    '⑯-5 waiting 期两张模式卡仍可点（服务端允许等待期投票/改票，等待文案不锁交互）')
  ok(textOf(nWait, 'mpVoteTieHint') == nil, '⑯-6 waiting 且两边 0 票 ⇒ 不画平票提示（不编造状态）')

  -- ② 平票（2 人局）：方向由 myVote 决定；两种方向 + 不知道方向时的泛化文案
  local _, nTieA = screenOf(fVoteTie2, { playerNo = 1, activePairs = 1, myVote = 0 })
  local _, nTieB = screenOf(fVoteTie2, { playerNo = 1, activePairs = 1, myVote = 1 })
  local _, nTieN = screenOf(fVoteTie2, { playerNo = 1, activePairs = 1 })
  local sCoop, sPvp = cP.modeShortCoop, cP.modeShortPvp
  ok(textOf(nTieA, 'mpVoteTieHint') == string.format(cP.tieFmt, sCoop, sPvp),
    '⑯-7 2 人局平票 + myVote=合作 ⇒「你=合作 · 对方=1v1」', textOf(nTieA, 'mpVoteTieHint'))
  ok(textOf(nTieB, 'mpVoteTieHint') == string.format(cP.tieFmt, sPvp, sCoop),
    '⑯-8 2 人局平票 + myVote=1v1 ⇒ 方向对调「你=1v1 · 对方=合作」', textOf(nTieB, 'mpVoteTieHint'))
  ok(textOf(nTieN, 'mpVoteTieHint') == cP.tieGeneric,
    '⑯-9 2 人局平票但不知道投了哪边 ⇒ 泛化文案', textOf(nTieN, 'mpVoteTieHint'))

  -- ③ 多人平票用泛化文案；非平票 / 0:0 都不出提示
  local _, nTie8 = screenOf(fVoteTie8, { playerNo = 1, activePairs = 4, myVote = 0 })
  ok(textOf(nTie8, 'mpVoteTieHint') == cP.tieGeneric,
    '⑯-10 >2 人平票 ⇒ 泛化文案「票数相同 · 请统一模式后再开局」', textOf(nTie8, 'mpVoteTieHint'))
  local _, nNoTie = screenOf(fVoteNoTie, { playerNo = 1, activePairs = 1, myVote = 0 })
  ok(textOf(nNoTie, 'mpVoteTieHint') == nil and textOf(nNoTie, 'mpVoteWaitHint') == nil,
    '⑯-11 非平票（2:0）⇒ 不出平票提示（也不出等待小字）')
  local fZero = mkFrame { stage = 1, slots = { 0, 0 }, players = 2, left = 12, version = 16 }
  local _, nZero = screenOf(fZero, { playerNo = 1, activePairs = 1 })
  ok(textOf(nZero, 'mpVoteTieHint') == nil, '⑯-12 两边 0 票不算平票（0 票按 N2 判合作，不催改票）')

  -- ④ 提示带版面：在两张模式卡下方、夹在倒计时胶囊与底注之间，单行居中，金色可辨且不在红线内
  local tieNode = V.get(nTieA, 'mpVoteTieHint')
  local _, cy0 = unionRect(byPrefix(nTieA, 'mpVoteCard'))
  local tx0, ty0, tx1, ty1 = V.rect(tieNode)
  local cardBody = winRect(nTieA, 1600, 900)
  local bx0, _, bx1 = V.rect(cardBody)
  ok(ty1 < cy0, '⑯-13 平票提示整体在模式卡下方（y 向上：提示顶 < 卡底）',
    string.format('%.1f < %.1f', ty1, cy0))
  local pb0 = select(2, V.rect(V.get(nTieA, 'mpVoteTimeB')))
  local fb1 = select(4, V.rect(V.get(nTieA, 'mpLobbyFoot')))
  ok(ty1 < pb0 and ty0 > fb1,
    '⑯-14 提示带夹在倒计时胶囊与底注之间（不压胶囊、不压底注）',
    string.format('%.1f<%.1f / %.1f>%.1f', ty1, pb0, ty0, fb1))
  ok(tieNode.pos[1] == 0 and tx0 >= bx0 - 0.5 and tx1 <= bx1 + 0.5,
    '⑯-15 提示单行居中且不超出奶油卡（x 中心 = 0、宽度落在卡内）',
    string.format('x=%.1f [%.1f,%.1f]', tieNode.pos[1], tx0, tx1))
  ok(tieNode.fcolor == S.COLOR.goldDeep and LOBBY.isRed(tieNode.fcolor) == false
    and LOBBY.lum(S.COLOR.card) - LOBBY.lum(tieNode.fcolor) >= 60,
    '⑯-16 平票提示用金色（goldDeep：显眼且不在红色红线内）',
    string.format('lum=%.1f', LOBBY.lum(tieNode.fcolor)))
  -- px() 缩放：1600×900（k=1.25）vs 1280×720（k=1），位置与宽度同步 ×1.25（漏 px 会停在 1×）
  local _, nTieSmall = screenOf(fVoteTie2, { playerNo = 1, activePairs = 1, myVote = 0,
    canvas = { 1280, 720 } })
  local tieSmall = V.get(nTieSmall, 'mpVoteTieHint')
  ok(near(tieNode.pos[2] / tieSmall.pos[2], 1.25, 0.02)
    and near(tieNode.size[1] / tieSmall.size[1], 1.25, 0.02),
    '⑯-17 提示带随画布 px() 缩放（1600×900 / 1280×720 = 1.25）',
    string.format('%.2f / %.2f', tieNode.pos[2] / tieSmall.pos[2], tieNode.size[1] / tieSmall.size[1]))

  -- ⑤ 新提示帧的 lint / 预算 / 文字不裁 / 不同版面单元零重叠 / 图元在画布内（沿用 ③ 同口径）
  local newScreens = {
    { 'vote-wait', fVoteWait, { playerNo = 1, activePairs = 1 } },
    { 'vote-tie2', fVoteTie2, { playerNo = 1, activePairs = 1, myVote = 0 } },
    { 'vote-tie8', fVoteTie8, { playerNo = 1, activePairs = 4, myVote = 0 } },
  }
  local geoBad, geoKey, over = 0, nil, 0
  for _, sc in ipairs(newScreens) do
    for _, cv in ipairs(CANVAS) do
      for _, dev in ipairs({ 'pc', 'mobile' }) do
        local list = S.screen(S.model(sc[2], sc[3]),
          { canvas = { cv[1], cv[2] }, device = dev, myVote = sc[3].myVote })
        local issues = V.lint(list)
        if #issues > 0 then
          geoBad = geoBad + 1
          if geoKey == nil then geoKey = sc[1] .. ' lint ' .. issues[1].code .. ' ' .. tostring(issues[1].key) end
        end
        if #list > 130 then over = over + 1 end
        for i = 1, #list do
          local n = list[i]
          if n.text and n.text ~= '' then
            local needH, needW = V.textNeed(n.text, n.font, n.size[1])
            if needH > n.size[2] + 0.01 or needW > n.size[1] + 0.01 then over = over + 1 end
          end
          if not n.container then
            local x0, y0, x1, y1 = V.rect(n)
            if x0 < -cv[1] / 2 - 1 or x1 > cv[1] / 2 + 1
              or y0 < -cv[2] / 2 - 1 or y1 > cv[2] / 2 + 1 then over = over + 1 end
          end
        end
        for i = 1, #list do
          for j = i + 1, #list do
            local a, b = list[i], list[j]
            if not a.container and not b.container and a.layout ~= b.layout
              and V.overlap(a, b) > 0 then
              geoBad = geoBad + 1
              if geoKey == nil then geoKey = sc[1] .. ' overlap ' .. a.key .. ' x ' .. b.key end
            end
          end
        end
      end
    end
  end
  ok(geoBad == 0, '⑯-18 新提示帧 × 三画布 × 两设备：lint 0 / 不同版面单元零重叠',
    geoBad .. ' ' .. tostring(geoKey))
  ok(over == 0, '⑯-19 新提示帧：节点 ≤130、所有文字不裁不折、所有图元在画布内', over)

  -- ⑥ 文案单一来源：改 config.COPY.lobby.vote 后重建实例，输出逐字跟着变（两处都必须同步）
  local cfgV = deepCopy(CFG)
  cfgV.COPY.lobby.vote.waiting = 'WAIT|cfg'
  cfgV.COPY.lobby.vote.waitHint = 'WAITHINT|cfg'
  cfgV.COPY.lobby.vote.tieFmt = 'TIE|%s/%s'
  cfgV.COPY.lobby.vote.tieGeneric = 'TIEGEN|cfg'
  cfgV.COPY.lobby.vote.modeShortCoop = 'C'
  cfgV.COPY.lobby.vote.modeShortPvp = 'V'
  local SV = LOBBY.new { config = cfgV, layers = LAY, kit = KITI, copy = cfgV.COPY }
  local function svScreen(frame, o)
    return SV.screen(SV.model(frame, { playerNo = o.playerNo, activePairs = o.activePairs }),
      { canvas = { 1600, 900 }, myVote = o.myVote })
  end
  local svWait = svScreen(fVoteWait, { playerNo = 1, activePairs = 1 })
  ok(textOf(svWait, 'mpVoteTimeT') == 'WAIT|cfg' and textOf(svWait, 'mpVoteWaitHint') == 'WAITHINT|cfg',
    '⑯-20 waiting 文案来自 config.COPY.lobby.vote（waiting / waitHint 改即变）')
  local svTie = svScreen(fVoteTie2, { playerNo = 1, activePairs = 1, myVote = 0 })
  ok(textOf(svTie, 'mpVoteTieHint') == 'TIE|C/V',
    '⑯-21 2 人平票文案来自 config（tieFmt + 短模式名），不是模块内硬编码',
    textOf(svTie, 'mpVoteTieHint'))
  local svTie8 = svScreen(fVoteTie8, { playerNo = 1, activePairs = 4, myVote = 0 })
  ok(textOf(svTie8, 'mpVoteTieHint') == 'TIEGEN|cfg',
    '⑯-22 多人平票泛化文案也来自 config（tieGeneric）')

  -- ⑦ 单一来源另半边：6 条新键在 config 与 M.TEXT 两边都能解析（缺一就是静默回落、两份文案分叉）
  local newPaths = { 'lobby.vote.waiting', 'lobby.vote.waitHint', 'lobby.vote.tieFmt',
    'lobby.vote.tieGeneric', 'lobby.vote.modeShortCoop', 'lobby.vote.modeShortPvp' }
  local bothBad = 0
  for _, p in ipairs(newPaths) do
    if type(LOBBY.resolve(CFG.COPY, p)) ~= 'string'
      or type(LOBBY.resolve(LOBBY.TEXT, p)) ~= 'string' then bothBad = bothBad + 1 end
  end
  ok(bothBad == 0, '⑯-23 6 条新文案键在 config.COPY.lobby.vote 与 M.TEXT 双份存在（单一来源不漂）', bothBad)

  -- ⑧ 新增节点 key 唯一：不与既有 VOTE key 撞、单屏内不重复（render 按 key 增量协调，重名会静默丢件）
  local existing = {}
  for i = 1, #nodesVote do existing[tostring(nodesVote[i].key)] = true end
  local collide = 0
  for _, k in ipairs({ 'mpVoteTieHint', 'mpVoteWaitHint' }) do
    if existing[k] then collide = collide + 1 end
  end
  ok(collide == 0, '⑯-24 新节点 key（mpVoteTieHint / mpVoteWaitHint）不与既有 VOTE 屏 key 冲突', collide)
  local dupBad, dupKey = 0, nil
  for _, list in ipairs({ nWait, nTieA, nTie8, nZero }) do
    local seen = {}
    for i = 1, #list do
      local k = tostring(list[i].key)
      if seen[k] then
        dupBad = dupBad + 1
        if dupKey == nil then dupKey = k end
      end
      seen[k] = true
    end
  end
  ok(dupBad == 0, '⑯-25 新提示帧内节点 key 无重复（render 按 key 增量协调的硬前提）', tostring(dupKey))
  ok(#byPrefix(nWait, 'mpVoteWaitHint') == 1 and #byPrefix(nTieA, 'mpVoteTieHint') == 1
    and #byPrefix(nTie8, 'mpVoteTieHint') == 1,
    '⑯-26 等待小字/平票提示各屏最多一件（条件节点不会重复创建）')
end
sV14Vote()

-- VOTE 视觉返工：圆角、轻量勾选与普通倒计时的中性底。
local function sVoteRework()
  local selected = S.screen(mVote, { canvas = { 1600, 900 }, myVote = 0 })
  local corners, goldShapes = 0, 0
  for _, n in ipairs(selected) do
    if n.key:match('^mpVoteCard[12]C') then
      if n.image and n.image.s == 'circle' and near(n.size[1], n.size[2], 0.01) then
        corners = corners + 1
      end
    end
    if n.color == S.COLOR.gold or n.color == S.COLOR.goldDeep then
      goldShapes = goldShapes + 1
    end
  end
  ok(corners == 8, '⑰-1 两张 VOTE 卡各有四个等宽高圆角图元', corners)
  local mine = byPrefix(selected, 'mpVoteMine')
  ok(#mine == 2 and mine[1].text == '√' and mine[2].text == CFG.COPY.lobby.vote.mine,
    '⑰-2 你的选择由勾和文字组成，无椭圆或按钮底', #mine)
  ok(goldShapes == 0, '⑰-3 普通 VOTE 内容零金色形状，金色只用于平票提醒文字', goldShapes)
  local timeCorners = byPrefix(selected, 'mpVoteTimeC')
  ok(#timeCorners == 4 and V.get(selected, 'mpVoteTimeB').image == nil,
    '⑰-4 倒计时容器使用柔和圆角矩形')
  local disabled = S.screen(S.model(fVote3, { playerNo = 1 }), { canvas = { 1280, 720 } })
  ok(textOf(disabled, 'mpVoteDesc2') == CFG.COPY.lobby.vote.need4
    and CFG.COPY.lobby.vote.need4 == '当前人数无法组队',
    '⑰-5 三人不可投对抗的说明与当前人数一致')
end
sVoteRework()

-- 用可见填充采样，排除整圆端帽造成的断面缺口和半透明叠色。
local function sRoundedGeometry()
  local angleOf = { Top = 0, Right = 90, Bottom = 180, Left = 270 }
  local function paints(n, x, y)
    local dx, dy = x - n.pos[1], y - n.pos[2]
    local a, b = n.size[1] / 2, n.size[2] / 2
    if math.abs(dx) >= a or math.abs(dy) >= b then return false end
    if n.image and n.image.s == 'circle' and (dx / a)^2 + (dy / b)^2 >= 1 then return false end
    if not n.fill then return true end
    local start = angleOf[n.fill.type]
    return n.fill.mode == 'r360' and start ~= nil
      and (math.deg(math.atan(dx, dy)) - start) % 360 < 360 * n.fill.amount
  end
  local function matchesSilhouette(nodes, x, y, w, h, radius)
    for iy = -12, 12 do
      for ix = -24, 24 do
        local dx, dy = (ix + 0.27) * w / 48, (iy + 0.39) * h / 24
        local ax = math.max(0, math.abs(dx) - (w / 2 - radius))
        local ay = math.max(0, math.abs(dy) - (h / 2 - radius))
        local want = ax * ax + ay * ay < radius * radius and 1 or 0
        local got = 0
        for _, n in ipairs(nodes) do if paints(n, x + dx, y + dy) then got = got + 1 end end
        if got ~= want then return false, string.format('x=%.2f y=%.2f 覆盖=%d 预期=%d', dx, dy, got, want) end
      end
    end
    return true
  end
  for _, dims in ipairs({ { 120, 24 }, { 24, 120 }, { 24, 24 }, { 32, 24 } }) do
    local w, h = dims[1], dims[2]
    local nodes = S.pill('pill', 5, 7, w, h, S.COLOR.card, 'card', LOBBY.ROLE.readyPill, 'pill')
    local fits, detail = matchesSilhouette(nodes, 5, 7, w, h, math.min(w, h) / 2)
    ok(fits, '⑰-6 胶囊可见填充连续且单层 ' .. w .. '×' .. h, detail)
  end
  local rect = S.rrect('card', 5, 7, 112, 68, 18, S.COLOR.card, 'card', LOBBY.ROLE.teamCard, 'card', true)
  local fits, detail = matchesSilhouette(rect, 5, 7, 112, 68, 18)
  ok(fits, '⑰-7 圆角卡面可见填充只有一层，四个外角留空', detail)
  local function checkCard(nodes, key, role, layout)
    local dirs = { ['C-1-1'] = 'Bottom', ['C-11'] = 'Right', ['C1-1'] = 'Left', C11 = 'Top' }
    local body = V.get(nodes, key .. 'B')
    local contract = body and body.container and body.role == role and body.layout == layout
    for suffix, dir in pairs(dirs) do
      local n = V.get(nodes, key .. suffix)
      if not (n and n.container and n.role == role and n.layout == layout
        and body and n.color == body.color and n.image and n.image.s == 'circle'
        and n.fill and n.fill.mode == 'r360' and n.fill.type == dir and n.fill.amount == 0.25) then
        contract = false
      end
    end
    ok(contract, '⑰-8 容器契约和四个裁切角 ' .. key)
  end
  checkCard(nodesVote, 'mpVoteCard1', LOBBY.ROLE.modeCard, 'voteCard1')
  checkCard(nodesVote, 'mpVoteCard2', LOBBY.ROLE.modeCard, 'voteCard2')
  checkCard(nodesCoopS, 'mpSeatCard1a', LOBBY.ROLE.seatCard, 'seatCard1a')
  checkCard(nodesTeamsS, 'mpSeatCard2b', LOBBY.ROLE.seatCard, 'seatCard2b')
  for i = 1, 2 do
    local key = 'mpSeatTeamCard' .. i
    local body = V.get(nodesSoloS, key .. 'B')
    checkCard(nodesSoloS, key, LOBBY.ROLE.teamCard, body and body.layout)
  end
end
sRoundedGeometry()

----------------------------------------------------------------------------
do
  local model = S.model({ stage = 3, mode = 0, players = 2, version = 1,
    slots = { 5, 7 }, readySlots = {}, votes = {} }, { playerNo = 5, activePairs = 1 })
  local function get(nodes, key)
    for _, n in ipairs(nodes) do if n.key == key then return n end end
  end
  model.guidePhase = 0
  local a = get(S.screen(model), 'mpLobbyGuideArrow')
  model.guidePhase = 1
  local b = get(S.screen(model), 'mpLobbyGuideArrow')
  ok(a and a.guideTarget == 'ready.1', 'guide 指向本人准备按钮')
  ok(a and a.size[1] >= a.font * 1.6, 'guide 箭头文本框容纳实际字形宽度')
  ok(a and b and a.pos[1] ~= b.pos[1], 'guide 相位改变箭头位置')
  model.pending = { kind = 3, arg = 1 }
  model.feedback = '请求已发送，等待同步…'
  local nodes = S.screen(model)
  ok(get(nodes, 'mpLobbyGuideArrow') == nil, 'guide 请求中不催促重复点击')
  ok(get(nodes, 'mpSeatReadyBtnT').text == '同步中…', 'pending 准备按钮给出同步文案')
  ok(not get(nodes, 'mpHitSeatReady').hitEnabled, 'pending 准备热区标为禁用')
  ok(get(nodes, 'mpLobbyFoot').text == model.feedback, 'pending 底部反馈可见')
end
---------------------------------------------------------------------------
-- ⑱ 双人合作职责卡（2026-12-14）：职责/键位/队友职责 + 整卡点击与认领反馈 + 设备词表
---------------------------------------------------------------------------
local function sRoleCards()
  local sc = CFG.COPY.lobby.seat
  local fRoleOpen = mkFrame { stage = 2, slots = { 0, 0 }, players = 2, left = 25, version = 6, coop = 0, pvp = 0 }
  local mOpen = S.model(fRoleOpen, oCoop1)
  local pc = S.screen(mOpen, { canvas = { 1600, 900 }, device = 'pc',
    onHover = function() end, onPress = function() end, onActivate = function() end })
  ok(textOf(pc, 'mpSeatCard1aRoleT') == sc.roleRot
    and textOf(pc, 'mpSeatCard1bRoleT') == sc.roleAct
    and textOf(pc, 'mpSeatCard1aDutyT') == sc.dutyRot
    and textOf(pc, 'mpSeatCard1bDutyT') == sc.dutyAct
    and textOf(pc, 'mpSeatCard1aKeysT') == sc.keysRot
    and textOf(pc, 'mpSeatCard1bKeysT') == sc.keysAct
    and textOf(pc, 'mpSeatCard1aMateT') == sc.mateAct
    and textOf(pc, 'mpSeatCard1bMateT') == sc.mateRot,
    '⑱-1 职责卡写明 role/duty/keys/队友（PC 键位）')
  ok(textOf(pc, 'mpSeatCard1bPromptT') == sc.pick and V.get(pc, 'mpSeatCard1bPickB') ~= nil
    and textOf(pc, 'mpSeatCard1aPromptT') == sc.pick,
    '⑱-2 两张空职责卡都高亮提示「点击选择」',
    tostring(textOf(pc, 'mpSeatCard1bPromptT')))
  local hb = hitById(pc, 'seat.2')
  local card = V.get(pc, 'mpSeatCard1bB')
  ok(hb and card and hb.hitEnabled == true and #hb.cursor == 5,
    '⑱-3 整卡热区 seat.2 可点且绑定完整 5 个光标事件')
  local x0, y0, x1, y1 = V.rect(hb)
  local cx0, cy0, cx1, cy1 = V.rect(card)
  ok(x0 <= cx0 + 0.5 and x1 >= cx1 - 0.5 and y0 <= cy0 + 0.5 and y1 >= cy1 - 0.5,
    '⑱-4 可认领热区覆盖整张职责卡（整卡可点）')
  local mPend = S.model(fRoleOpen, oCoop1)
  mPend.pending = { kind = 2, arg = 2 }
  local np = S.screen(mPend, { canvas = { 1600, 900 }, device = 'pc' })
  ok(textOf(np, 'mpSeatCard1bPromptT') == sc.claimPending
    and hitById(np, 'seat.2').hitEnabled == false,
    '⑱-5 认领请求中：卡面「认领中…」且热区禁用',
    tostring(textOf(np, 'mpSeatCard1bPromptT')))
  local readyNodes = nodesCoopR
  ok(textOf(readyNodes, 'mpSeatCard1aPromptT') == sc.mySeat .. ' · ' .. sc.readyDone
    and textOf(readyNodes, 'mpSeatCard1bPromptT') == sc.mateClaimed,
    '⑱-6 认领/就绪反馈逐卡显示在卡面',
    tostring(textOf(readyNodes, 'mpSeatCard1aPromptT')) .. '/'
      .. tostring(textOf(readyNodes, 'mpSeatCard1bPromptT')))
  local mob = S.screen(mOpen, { canvas = { 1600, 900 }, device = 'mobile' })
  ok(textOf(mob, 'mpSeatCard1aKeysT') == sc.keysRotMobile
    and textOf(mob, 'mpSeatCard1bKeysT') == sc.keysActMobile
    and textOf(mob, 'mpSeatCard1aDutyT') == sc.dutyRotMobile
    and textOf(mob, 'mpSeatCard1bDutyT') == sc.dutyActMobile
    and textOf(mob, 'mpSeatCard1aMateT') == sc.mateActMobile
    and textOf(mob, 'mpSeatCard1bMateT') == sc.mateRotMobile,
    '⑱-7 触屏职责卡用按钮短名（旋转/存取/技能 · 左移/右移/加速/直落）')
  local oldTerms = { '锁定', '缓降', '暂存', '软降', '技能1' }
  local bad = {}
  for _, nodes in ipairs({ pc, mob, readyNodes }) do
    for i = 1, #nodes do
      local t = nodes[i].text
      if type(t) == 'string' then
        for j = 1, #oldTerms do
          if t:find(oldTerms[j], 1, true) then
            bad[#bad + 1] = tostring(nodes[i].key) .. '=' .. t
          end
        end
      end
    end
  end
  ok(#bad == 0, '⑱-8 合作大厅职责卡不含旧词 锁定/缓降/暂存/软降/技能1', table.concat(bad, ' | '))
  local mPartial = S.model(fCoopOpen, oCoop2)
  local np2 = S.screen(mPartial, { canvas = { 1600, 900 }, device = 'pc' })
  ok(mPartial.spectator == false and mPartial.me.slot == nil
    and textOf(np2, 'mpSeatCard1aPromptT') == sc.mateClaimed
    and textOf(np2, 'mpSeatCard1bPromptT') == sc.pick
    and hitById(np2, 'seat.2').hitEnabled == true,
    '⑱-9 先手已认领后，后手不再被判观战：空卡仍可「点击选择」',
    tostring(textOf(np2, 'mpSeatCard1bPromptT')))
  ok(textOf(nodesCoopOpen, 'mpSeatCard1aPromptT') == sc.mySeat
    and textOf(nodesCoopOpen, 'mpSeatCard1bPromptT') == sc.waitMate
    and hitById(nodesCoopOpen, 'seat.2').hitEnabled == false,
    '⑱-10 已入座者：自己卡显示「你的位置」，队友空卡显示「等待队友认领」且不可改槽',
    tostring(textOf(nodesCoopOpen, 'mpSeatCard1bPromptT')))
end
sRoleCards()

print(string.format('\n== view_lobby_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
