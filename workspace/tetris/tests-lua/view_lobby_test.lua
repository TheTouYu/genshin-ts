--[[==========================================================================
 tests-lua/view_lobby_test.lua —— 多人开局大厅四屏（view_lobby.lua）的 headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs lobby
 判据：输出全 PASS、退出码 0。

 这份测试钉住 task-A 卡的七条验收判据：
   ① 四阶段屏（VOTE/SEAT/READY/COUNT）**结构**可辨（key 前缀签名两两不同），
      PLAY / stage=0 返回空表；四屏共用同一张奶油卡 + 标题（同一份卡节点，不是四份手抄布局）
   ② 与世界设计 v7 §14 对齐：投票两张模式卡 + 票数 + 20s 倒计时；座位 4 对 × 2 槽 +
      空位/自己高亮/观战席；准备按对列角色 + 就绪徽章；倒计时大数字 + 模式摘要
   ③ 版面：三画布 V.lint 0 issue、元素之间零重叠、全部矩形落在画布内、文字框高 ≥ 1.45×字号+4
   ④ 文案单一来源：config.COPY.lobby 45 条键全覆盖 + deepCopy 改文案后输出逐字跟着变
   ⑤ 颜色红线：红字 0；红形状只出现在队伍身份标识（白名单 mpSeatTeamBar*）；
      M.redAudit 是这条判据的唯一实现，测试既断言真实四屏 0 违规，也断言「种红框必被抓」
   ⑥ 观战者（me.spectator==1）：隐藏操作提示，显示「观战中 · 只能看，不能操作」
   ⑦ 不编造数据：调用方没给 opts.myVote 时不画「你的选择」；给了才高亮对应模式卡
 另加两条与真模块的对拍（本模块不能 require，只能本地复刻）：
   · 阶段号 M.STAGE 逐值等于 core_seatwire.M.STAGE
   · 座位分配 me 逐字段等于 core_seatwire.M.assignFor（8 名玩家 × 两种队伍表）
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
local function alphaOf(c) return (chans(c)) end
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

-- 画布三档（task-A 判据列出的三个）
local CANVAS = { { 1600, 900 }, { 1280, 720 }, { 2100, 900 } }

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
  local lo = SEAT.packSeat { slot0 = slots[1] or 0, slot1 = slots[2] or 0, slot2 = slots[3] or 0,
    slot3 = slots[4] or 0, stage = stage, version = ver, half = 0 }
  local hi = SEAT.packSeat { slot0 = slots[5] or 0, slot1 = slots[6] or 0, slot2 = slots[7] or 0,
    slot3 = slots[8] or 0, stage = stage, version = ver, half = 1 }
  return SEAT.decode(sint, lo, hi)
end

-- 满员 8 人（P12/P34/P56/P78 四对）
local FULL = { 1, 2, 3, 4, 5, 6, 7, 8 }
local fVote = mkFrame { stage = 1, slots = FULL, coop = 5, pvp = 3, players = 8, left = 12, version = 7 }
local fSeat = mkFrame { stage = 2, slots = { 1, 2, 3, 4, 5, 6, 0, 0 }, players = 6, left = 25,
  version = 8, coop = 3, pvp = 3 }
local fSeatPvp = mkFrame { stage = 2, mode = 1, slots = FULL, players = 8, left = 20, version = 8,
  coop = 2, pvp = 6 }
local fReady = mkFrame { stage = 3, slots = FULL, ready = 7, players = 8, left = 45, version = 9,
  coop = 4, pvp = 4 }
local fCount = mkFrame { stage = 4, mode = 1, slots = FULL, ready = 15, players = 8, left = 3,
  version = 10, coop = 3, pvp = 5 }
local fPlay = mkFrame { stage = 5, slots = FULL, players = 8, left = 60, version = 11 }
local fNone = mkFrame { stage = 0, slots = { 0, 0, 0, 0, 0, 0, 0, 0 } }

local oBase = { playerNo = 3, teamOfPair = { 0, 0, 0, 0 }, activePairs = 4 }
local mVote = S.model(fVote, oBase)
local mSeat = S.model(fSeat, oBase)
local mSeatPvp = S.model(fSeatPvp, { playerNo = 3, teamOfPair = { 0, 0, 1, 1 }, activePairs = 4 })
local mReady = S.model(fReady, oBase)
local mCount = S.model(fCount, { playerNo = 3, teamOfPair = { 0, 0, 1, 1 }, activePairs = 4 })

local nodesVote = S.screen(mVote, { canvas = { 1600, 900 } })
local nodesSeat = S.screen(mSeat, { canvas = { 1600, 900 } })
local nodesSeatPvp = S.screen(mSeatPvp, { canvas = { 1600, 900 } })
local nodesReady = S.screen(mReady, { canvas = { 1600, 900 } })
local nodesCount = S.screen(mCount, { canvas = { 1600, 900 } })

----------------------------------------------------------------------------
-- ① 阶段号 / model 契约：与 core_seatwire 逐值对拍，不自己发明阶段
----------------------------------------------------------------------------
local stOK = M and true or true
local sameStage = LOBBY.STAGE.NONE == SEAT.STAGE.VOTE - 1
  and LOBBY.STAGE.VOTE == SEAT.STAGE.VOTE and LOBBY.STAGE.SEAT == SEAT.STAGE.SEAT
  and LOBBY.STAGE.READY == SEAT.STAGE.READY and LOBBY.STAGE.COUNT == SEAT.STAGE.COUNT
  and LOBBY.STAGE.PLAY == SEAT.STAGE.PLAY
ok(sameStage, '①-1 M.STAGE 逐值等于 core_seatwire.M.STAGE（阶段号单源；本模块不能 require 只能对拍）')
ok(mVote.stage == 1 and mVote.stageName == 'VOTE' and mSeat.stageName == 'SEAT'
  and mReady.stageName == 'READY' and mCount.stageName == 'COUNT',
  '①-2 model.stage / stageName 四阶段正确', tostring(mVote.stageName))
ok(mVote.stageKey == 'vote' and mSeat.stageKey == 'seat'
  and mReady.stageKey == 'ready' and mCount.stageKey == 'count',
  '①-3 stageKey 四阶段映射（屏内按它取文案）')

-- ①-4 剩余秒按本地时间校正：left=12，recvAt=100，now=104 ⇒ 8（1Hz 快照 + 本地走表）
local mLeft = S.model(fVote, { playerNo = 3, now = 104, recvAt = 100 })
ok(near(mLeft.left, 8) and near(mVote.left, 12),
  '①-4 left 按本地时间校正（12 - |now-recvAt|=4 = 8）；不给 now/recvAt 时原样', mLeft.left)
-- ①-5 clamp >= 0（服务端快照停了很久也不会画负秒）
local mZero = S.model(fVote, { playerNo = 3, now = 500, recvAt = 100 })
ok(mZero.left == 0, '①-5 left clamp >= 0（本地走表跑过头显示 0，不显示负数）', mZero.left)
-- ①-6 now 早于 recvAt（时钟回拨/同一帧）不加时间
local mBack = S.model(fVote, { playerNo = 3, now = 90, recvAt = 100 })
ok(near(mBack.left, 12), '①-6 now < recvAt 时不把剩余秒加回去（时钟回拨防御）', mBack.left)

-- ①-7 对数据映射（槽序：slot1=对1旋转手、slot2=对1行动手…）
local p1, p3 = mSeat.pairs[1], mSeat.pairs[3]
ok(p1.tag == 'P12' and p1.rot == 1 and p1.act == 2 and p1.filled == true
  and p1.ready == false and p1.team == 0,
  '①-7a 对单元映射 = decode 的 tag / 槽位 / filled / ready', p1.tag)
ok(p3.tag == 'P56' and p3.rot == 5 and p3.act == 6 and p3.filled == true,
  '①-7b 第 3 对 = slot5 旋转手 5 号 + slot6 行动手 6 号', tostring(p3.tag))
local emptyPair = mSeat.pairs[4]
ok(emptyPair.tag == nil and emptyPair.rot == 0 and emptyPair.act == 0 and emptyPair.filled == false,
  '①-8 空对：tag 为 nil、两槽 0、filled=false（不编造 P78）')
ok(mReady.readyCount == 3 and mReady.activePairs == 4,
  '①-9 准备数只算本局真实对数（readyMask 7 + activePairs 4 ⇒ 3/4）',
  tostring(mReady.readyCount) .. '/' .. tostring(mReady.activePairs))
-- ①-9b/9c（2026-12-07 补）：准备行组按本局对数垂直居中——4 对逐值不变，单对居中
local function yOf(nodes, key)
  for i = 1, #nodes do
    if nodes[i].key == key then return nodes[i].pos and nodes[i].pos[2] end
  end
end
ok(math.abs((yOf(nodesReady, 'mpReadyRow1') or 0) - 130) < 0.51,
  '①-9b 4 对时准备首行仍是原 rowY（104×1.25=130）', tostring(yOf(nodesReady, 'mpReadyRow1')))
local mR1 = S.model(mkFrame { stage = 3, slots = { 5, 7 }, players = 2, ready = 0, left = 40, version = 20 },
  { playerNo = 5, activePairs = 1 })
local nR1 = S.screen(mR1, { canvas = { 1600, 900 } })
ok(math.abs((yOf(nR1, 'mpReadyRow1') or 0) - (-12.5)) < 0.51,
  '①-9c 单对局准备行垂直居中（-10×1.25=-12.5）', tostring(yOf(nR1, 'mpReadyRow1')))

-- ①-10 本局对数：调用方给了就用；不给按「两人齐」推；空房按 4 对排
local mAuto = S.model(fSeat, { playerNo = 3 })
local mEmpty = S.model(fNone, { playerNo = 1 })
ok(mSeat.activePairs == 4 and mAuto.activePairs == 3 and mEmpty.activePairs == 4,
  '①-10a activePairs：显式传入 / 按两人齐推导（3 对）/ 空房按 4 对',
  tostring(mSeat.activePairs) .. '/' .. tostring(mAuto.activePairs) .. '/' .. tostring(mEmpty.activePairs))
local mClamp = S.model(fSeat, { activePairs = 9 })
ok(mClamp.activePairs == 4, '①-10b activePairs 越界 clamp 到 4（4 对是设计上限）', mClamp.activePairs)

-- ①-11 votes / mode / modeName / players 原样透传
ok(mVote.votes.coop == 5 and mVote.votes.pvp == 3 and mVote.players == 8
  and mVote.mode == 0 and mVote.modeKey == 'coop' and mSeatPvp.modeKey == 'pvp',
  '①-11 votes / players / mode / modeKey 原样透传 decode 输出')
ok(mSeatPvp.modeName == CFG.COPY.lobby.mode.pvp and mVote.modeName == CFG.COPY.lobby.mode.coop,
  '①-12 modeName 来自 config.COPY.lobby.mode（文案单源）', mVote.modeName)

-- ①-13 座位分配 me 与 assignFor 逐字段对拍（8 人 × 两套队伍表）
local assignBad, assignDetail = 0, ''
for _, tp in ipairs({ { 0, 0, 0, 0 }, { 0, 0, 1, 1 } }) do
  for p = 1, 8 do
    local want = SEAT.assignFor(fSeatPvp, p, tp)
    local got = S.model(fSeatPvp, { playerNo = p, teamOfPair = tp }).me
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
ok(assignBad == 0, '①-13 me 逐字段等于 core_seatwire.assignFor（8 玩家 × 2 套队伍表；槽序单源对拍）',
  assignBad .. ' ' .. assignDetail)
-- ①-14 不在座位表的玩家 = 观战
local mSpec9 = S.model(fSeatPvp, { playerNo = 9, teamOfPair = { 0, 0, 1, 1 } })
ok(mSpec9.me.spectator == 1 and mSpec9.spectator == true and mSpec9.me.pair == 0,
  '①-14 不在座位表的玩家拿到 spectator=1（N5 观战席），不占对槽')

-- ①-15 me 的座位标签：对号 + 角色（文案来自 config），pairTag 来自该对的 tag
ok(mSeatPvp.me.pair == 1 and mSeatPvp.me.role == 0 and mSeatPvp.me.seatLabel == '对 2 · 旋转手'
  and mSeatPvp.me.pairTag == 'P34',
  '①-15 me.seatLabel = 「对 2 · 旋转手」（seatFmt 单源）与 pairTag=P34',
  tostring(mSeatPvp.me.seatLabel) .. '/' .. tostring(mSeatPvp.me.pairTag))
ok(mSeatPvp.me.team == 0, '①-16 对抗模式 team 原样来自 teamOfPair（对 2 = 蓝队 0）', mSeatPvp.me.team)

----------------------------------------------------------------------------
-- ② 四屏结构可辨（key 前缀签名）+ 共用一张卡 + 节点预算
----------------------------------------------------------------------------
local sigV = S.signature(nodesVote)
local sigSeat = S.signature(nodesSeat)
local sigSeatPvp = S.signature(nodesSeatPvp)
local sigReady = S.signature(nodesReady)
local sigCount = S.signature(nodesCount)
local function setOf(list)
  local t = {}
  for i = 1, #list do t[list[i]] = true end
  return t
end
local function diffCount(a, b)
  local A, B, n = setOf(a), setOf(b), 0
  for k in pairs(A) do if not B[k] then n = n + 1 end end
  for k in pairs(B) do if not A[k] then n = n + 1 end end
  return n
end
ok(#nodesVote > 0 and #nodesSeat > 0 and #nodesReady > 0 and #nodesCount > 0,
  '②-1 四阶段屏都产出节点（VOTE/SEAT/READY/COUNT）',
  #nodesVote .. '/' .. #nodesSeat .. '/' .. #nodesReady .. '/' .. #nodesCount)
local maxN = math.max(#nodesVote, #nodesSeat, #nodesSeatPvp, #nodesReady, #nodesCount)
ok(maxN <= 130, '②-2 每屏节点 ≤ 130（本卡预算；实测最满的是对抗座位屏）', maxN)
ok(diffCount(sigV, sigSeat) > 0 and diffCount(sigV, sigReady) > 0 and diffCount(sigV, sigCount) > 0
  and diffCount(sigSeat, sigReady) > 0 and diffCount(sigSeat, sigCount) > 0
  and diffCount(sigReady, sigCount) > 0,
  '②-3 四屏签名两两不同（结构可辨，不是同一份布局换文案）',
  diffCount(sigV, sigSeat) .. ',' .. diffCount(sigSeat, sigReady) .. ',' .. diffCount(sigReady, sigCount))

local shared = { 'mpLobbyCard', 'mpLobbyRim', 'mpLobbyTitle', 'mpLobbyEyebrow', 'mpLobbyRule', 'mpLobbyFoot' }
local sharedBad = 0
for i = 1, #shared do
  for _, sig in ipairs({ sigV, sigSeat, sigReady, sigCount }) do
    local found = false
    for j = 1, #sig do if sig[j] == shared[i] then found = true end end
    if not found then sharedBad = sharedBad + 1 end
  end
end
ok(sharedBad == 0, '②-4 四屏共用同一张卡的节点前缀（卡片/描边/标题/眉标/描金线/底注）', sharedBad)
local ownPrefix = { { 'mpVoteCard', sigV }, { 'mpSeatRow', sigSeat }, { 'mpReadyRow', sigReady },
  { 'mpCountDigit', sigCount } }
local ownBad = 0
for i = 1, #ownPrefix do
  local found = false
  for j = 1, #ownPrefix[i][2] do if ownPrefix[i][2][j] == ownPrefix[i][1] then found = true end end
  if not found then ownBad = ownBad + 1 end
end
ok(ownBad == 0, '②-5 每屏有自己独有的结构前缀（mpVoteCard / mpSeatRow / mpReadyRow / mpCountDigit）')
-- 对抗座位屏多出蓝红队伍标识；合作屏没有
local function has(list, k)
  for i = 1, #list do if list[i] == k then return true end end
  return false
end
ok(has(sigSeatPvp, 'mpSeatTeamHead') and has(sigSeatPvp, 'mpSeatTeamBar')
  and not has(sigSeat, 'mpSeatTeamHead') and not has(sigSeat, 'mpSeatTeamBar'),
  '②-6 只有对抗座位屏有蓝红队伍小标题/色条（合作 4 对 = 四条对行）')
-- ②-7 签名实现：未知前缀回落「去掉尾部数字」
local sigFallback = S.signature({ { key = 'mpFoo12' }, { key = 'mpFoo13' }, { key = 'mpBar1' } })
ok(#sigFallback == 2 and sigFallback[1] == 'mpBar' and sigFallback[2] == 'mpFoo',
  '②-7 signature 对未声明前缀回落「去掉尾部数字」并排序去重',
  table.concat(sigFallback, ','))
-- ②-8 签名是去重后的有序表（同一前缀多次出现只算一次）
local sigDup = S.signature({ { key = 'mpCountDigit' }, { key = 'mpCountDigit' }, { key = 'mpCountSub' } })
ok(#sigDup == 2 and sigDup[1] == 'mpCountDigit' and sigDup[2] == 'mpCountSub',
  '②-8 signature 去重且有序', table.concat(sigDup, ','))

----------------------------------------------------------------------------
-- ③ 版面：三画布 lint / 零重叠 / 在画布内 / 文字框高 / 单行不超宽
----------------------------------------------------------------------------
local layoutBad, layoutDetail = 0, ''
local contentOut, contentDetail = 0, ''
local lintBad, lintDetail = 0, ''
local overlapBad, overlapDetail = 0, ''
local textHBad = 0
local wideBad, wideDetail = 0, ''
local budgetBad = 0
local screens = {
  { 'vote', fVote, oBase }, { 'seat', fSeat, oBase },
  { 'seatpvp', fSeatPvp, { playerNo = 3, teamOfPair = { 0, 0, 1, 1 } } },
  { 'ready', fReady, oBase }, { 'count', fCount, oBase },
}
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
      -- 画布外框（中心原点、y 向上）
      for i = 1, #nodes do
        local x0, y0, x1, y1 = V.rect(nodes[i])
        if x0 < -cv[1] / 2 - 1 or x1 > cv[1] / 2 + 1 or y0 < -cv[2] / 2 - 1 or y1 > cv[2] / 2 + 1 then
          contentOut = contentOut + 1
          if contentDetail == '' then
            contentDetail = sc[1] .. ' ' .. tostring(nodes[i].key) .. ' ' .. cv[1] .. 'x' .. cv[2]
          end
        end
        if nodes[i].text and nodes[i].text ~= '' then
          local f = nodes[i].font or 16
          local needH = f * 1.45 + 4
          if nodes[i].size[2] + 0.01 < needH then textHBad = textHBad + 1 end
          local needH2, needW = V.textNeed(nodes[i].text, f, nodes[i].size[1])
          if needW > nodes[i].size[1] + 0.01 then
            wideBad = wideBad + 1
            if wideDetail == '' then
              wideDetail = sc[1] .. ' ' .. tostring(nodes[i].key) .. ' need=' .. string.format('%.0f>%.0f', needW, nodes[i].size[1])
            end
          end
        end
      end
      -- 不同版面单元（layout）之间的非容器节点必须零重叠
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
ok(lintBad == 0, '③-1 五屏 × 三画布 × 两设备：V.lint 全部 0 issue', lintBad .. ' ' .. lintDetail)
ok(budgetBad == 0, '③-2 五屏 × 三画布：节点数全部 ≤ 130', budgetBad)
ok(contentOut == 0, '③-3 所有矩形落在画布内（1600×900 / 1280×720 / 2100×900）', contentOut .. ' ' .. contentDetail)
ok(overlapBad == 0, '③-4 不同版面单元之间零重叠（同单元内 pill+字允许叠，容器底不参与）',
  overlapBad .. ' ' .. overlapDetail)
ok(textHBad == 0, '③-5 所有文字框高 ≥ 1.45×字号+4（引擎判据，不足整条不画）', textHBad)
ok(wideBad == 0, '③-6 所有单行文字不超宽（不会被裁字）', wideBad .. ' ' .. wideDetail)

-- ③-7 卡片尺寸随画布 k 缩放，且卡是整屏最大的矩形（不是四份手抄布局）
local card1600 = V.get(nodesVote, 'mpLobbyCardB')
local k125 = 1.25
ok(card1600 and near(card1600.size[1], (960 - 2 * 26) * k125, 0.6)
  and near(card1600.size[2], 560 * k125, 0.6),
  '③-7 卡尺寸 = 960×560 设计单位 × k(1600×900 ⇒ 1.25)', card1600 and card1600.size[1])
local card1280 = V.get(S.screen(mVote, { canvas = { 1280, 720 } }), 'mpLobbyCardB')
ok(card1280 and near(card1280.size[2], 560, 0.6) and near(card1600.size[2] / card1280.size[2], 1.25, 0.01),
  '③-8 1280×720 ⇒ k=1、1600×900 ⇒ k=1.25（同一份设计单位，换画布只换 k）')

-- ③-9 卡内正文不越出卡面（卡底是容器，正文必须在卡里）
local insideBad, insideDetail = 0, ''
for _, pair in ipairs({ { nodesVote, 'vote' }, { nodesSeat, 'seat' }, { nodesReady, 'ready' }, { nodesCount, 'count' } }) do
  local nodes = pair[1]
  -- 卡面 = 设计尺寸 960×560 × k（rrect 的 body 节点只是中段，两端圆角会探出去 ⇒ 不能用它当卡面）
  local card = V.get(nodes, 'mpLobbyCardB')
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
ok(insideBad == 0, '③-9 四屏的正文节点全部落在卡面之内（卡是唯一容器）', insideBad .. ' ' .. insideDetail)

-- ③-10 具体版面关系（不靠偏移数字自证，靠 overlap）
local function ov(a, b) return (V.overlap(a, b)) end
ok(ov(V.get(nodesSeat, 'mpSeatChip1B'), V.get(nodesSeat, 'mpSeatS1aB')) == 0
  and ov(V.get(nodesSeat, 'mpSeatS1aB'), V.get(nodesSeat, 'mpSeatS1bB')) == 0
  and ov(V.get(nodesSeat, 'mpSeatS1bB'), V.get(nodesSeat, 'mpSeatStat1')) == 0,
  '③-10a 合作座位行内：对标签 / ★槽 / ▲槽 / 状态字 两两零重叠')
ok(ov(V.get(nodesReady, 'mpReadyRoleA1'), V.get(nodesReady, 'mpReadyRoleB1')) == 0
  and ov(V.get(nodesReady, 'mpReadyRoleB1'), V.get(nodesReady, 'mpReadyBadge1B')) == 0
  and ov(V.get(nodesReady, 'mpReadyChip1B'), V.get(nodesReady, 'mpReadyRoleA1')) == 0,
  '③-10b 准备行内：角色 A / 角色 B / 就绪徽章 / 对标签 两两零重叠')
ok(ov(V.get(nodesSeatPvp, 'mpSeatTeamHead1'), V.get(nodesSeatPvp, 'mpSeatColRow1')) == 0
  and ov(V.get(nodesSeatPvp, 'mpSeatTeamHead2'), V.get(nodesSeatPvp, 'mpSeatColRow4')) == 0,
  '③-10c 对抗座位屏：队伍小标题与对行零重叠')
ok(ov(V.get(nodesVote, 'mpVoteTimeB'), V.get(nodesVote, 'mpVoteCard1B')) == 0,
  '③-10d 投票屏：倒计时胶囊与两张模式卡零重叠')
ok(ov(V.get(nodesCount, 'mpCountRingTrack'), V.get(nodesCount, 'mpCountSub')) == 0,
  '③-10e 倒计时屏：环形进度与副标零重叠')
-- ③-11 自己那一槽才有高亮框（别人没有）
ok(#byPrefix(nodesSeat, 'mpSeatOwn') == 3 and V.get(nodesSeat, 'mpSeatOwn2') == nil,
  '③-11 自己那一槽多一圈对色高亮框（合作座位屏只 1 个位置有；别人的槽没有）',
  #byPrefix(nodesSeat, 'mpSeatOwn'))

----------------------------------------------------------------------------
-- ④ 文案单一来源：config.COPY.lobby 45 条契约 + deepCopy 改文案后逐字跟着变
----------------------------------------------------------------------------
local keyLeaves = LOBBY.leaves(LOBBY.COPY_KEY)     -- 值 = 点路径
local textLeaves = LOBBY.leaves(LOBBY.TEXT)        -- 键 = 点路径
local nKeys, nTexts, missingDefault, missingCfg = 0, 0, {}, {}
for _, path in pairs(keyLeaves) do
  nKeys = nKeys + 1
  if type(textLeaves[path]) ~= 'string' then missingDefault[#missingDefault + 1] = path end
  if LOBBY.resolve(CFG.COPY, path) == nil then missingCfg[#missingCfg + 1] = path end
end
for _ in pairs(textLeaves) do nTexts = nTexts + 1 end
ok(nKeys == 45 and nTexts == 45, '④-1 M.COPY_KEY 共 45 条点路径，M.TEXT 也正好 45 条（一一对应）',
  nKeys .. '/' .. nTexts)
ok(#missingDefault == 0, '④-2 M.COPY_KEY 的每条点路径在 M.TEXT 里都有缺省（契约不漂）',
  table.concat(missingDefault, ','))
ok(#missingCfg == 0, '④-3 config.COPY.lobby 覆盖全部 45 条键（少一条运行期就会静默回落模块缺省）',
  table.concat(missingCfg, ','))
ok(CFG.COPY.lobby.title.vote == '选择玩法' and CFG.COPY.lobby.spectator == '观战中 · 只能看，不能操作',
  '④-4 config.COPY.lobby 的实际文案（改文案只改这一处）', CFG.COPY.lobby.title.vote)

-- ④-5 deepCopy(config) 改文案 → 重建实例 → 四屏标题逐字跟着变
local cfg2 = deepCopy(CFG)
cfg2.COPY.lobby.title.vote = '选择玩法|cfg'
cfg2.COPY.lobby.title.seat = '选择位置|cfg'
cfg2.COPY.lobby.title.ready = '等待准备|cfg'
cfg2.COPY.lobby.title.count = '即将开始|cfg'
cfg2.COPY.lobby.vote.hint = '投票提示|cfg'
cfg2.COPY.lobby.seat.rotFmt = 'R%d'
cfg2.COPY.lobby.seat.pairFull = '齐了|cfg'
cfg2.COPY.lobby.ready.yes = 'OK|cfg'
cfg2.COPY.lobby.ready.no = 'NO|cfg'
cfg2.COPY.lobby.count.summaryCoop = 'COOP %d %d'
cfg2.COPY.lobby.count.summaryPvp = 'PVP %d %d'
local S2 = LOBBY.new { config = cfg2, layers = LAY, kit = KITI, copy = cfg2.COPY }
local m2vote = S2.model(fVote, oBase)
local m2seat = S2.model(fSeat, oBase)
local m2ready = S2.model(fReady, oBase)
local m2count = S2.model(mkFrame { stage = 4, slots = FULL, ready = 15, players = 8, left = 2, version = 12 }, oBase)
local n2vote = S2.screen(m2vote, { canvas = { 1600, 900 } })
local n2seat = S2.screen(m2seat, { canvas = { 1600, 900 } })
local n2ready = S2.screen(m2ready, { canvas = { 1600, 900 } })
local n2count = S2.screen(m2count, { canvas = { 1600, 900 } })
ok(textOf(n2vote, 'mpLobbyTitleT') == '选择玩法|cfg' and textOf(n2seat, 'mpLobbyTitleT') == '选择位置|cfg'
  and textOf(n2ready, 'mpLobbyTitleT') == '等待准备|cfg' and textOf(n2count, 'mpLobbyTitleT') == '即将开始|cfg',
  '④-5 deepCopy(config) 改标题 → 重建实例 → 四屏标题逐字跟着变（文案来自 config）',
  tostring(textOf(n2vote, 'mpLobbyTitleT')))
ok(textOf(n2vote, 'mpLobbyFoot') == '投票提示|cfg', '④-6 底部操作提示来自 config.COPY.lobby.vote.hint',
  textOf(n2vote, 'mpLobbyFoot'))
ok(textOf(n2seat, 'mpSeatS1aT') == 'R1' and textOf(n2seat, 'mpSeatStat1') == '齐了|cfg',
  '④-7 座位槽文字/对状态字来自 config（rotFmt / pairFull）',
  tostring(textOf(n2seat, 'mpSeatS1aT')))
ok(textOf(n2ready, 'mpReadyBadgeT1') == 'OK|cfg' and textOf(n2ready, 'mpReadyBadgeT4') == 'NO|cfg',
  '④-8 就绪徽章文案来自 config（ready.yes / ready.no）',
  tostring(textOf(n2ready, 'mpReadyBadgeT1')) .. '/' .. tostring(textOf(n2ready, 'mpReadyBadgeT4')))
ok(textOf(n2count, 'mpCountSum') == 'COOP 4 8',
  '④-9 倒计时摘要来自 config（count.summaryCoop，含 %d 占位）', textOf(n2count, 'mpCountSum'))

-- ④-10 契约反向证明：把 copy 整段换成 ASCII（保留 %d/%s）⇒ 输出里一个汉字都不剩
local ASCII = deepCopy(LOBBY.TEXT)
local function asciify(t)
  for k, v in pairs(t) do
    if type(v) == 'table' then asciify(v)
    else t[k] = tostring(v):gsub('[\194-\244][\128-\191]*', 'x') end
  end
end
asciify(ASCII)
local SA = LOBBY.new { config = CFG, layers = LAY, kit = KITI, copy = ASCII }
local cjkLeft = 0
local asciiScreens = {
  SA.screen(SA.model(fVote, oBase), { canvas = { 1600, 900 } }),
  SA.screen(SA.model(fSeat, oBase), { canvas = { 1600, 900 } }),
  SA.screen(SA.model(fSeatPvp, { playerNo = 3, teamOfPair = { 0, 0, 1, 1 } }), { canvas = { 1600, 900 } }),
  SA.screen(SA.model(fReady, oBase), { canvas = { 1600, 900 } }),
  SA.screen(SA.model(fCount, oBase), { canvas = { 1600, 900 } }),
}
for _, list in ipairs(asciiScreens) do
  for i = 1, #list do if hasCJK(list[i].text) then cjkLeft = cjkLeft + 1 end end
end
ok(cjkLeft == 0, '④-10 注入全 ASCII 文案后输出无任何汉字 ⇒ draw 路径没有第二份文案（含 seatLabel 等）', cjkLeft)

-- ④-11 局部 copy：只给一条，其余回落 M.TEXT（迁移期分批补文案不会整屏空白）
local SP = LOBBY.new { config = CFG, layers = LAY, copy = { lobby = { title = { vote = 'X' } } } }
local spVote = SP.screen(SP.model(fVote, oBase), { canvas = { 1600, 900 } })
ok(textOf(spVote, 'mpLobbyTitleT') == 'X'
  and textOf(spVote, 'mpLobbyFoot') == LOBBY.TEXT.lobby.vote.hint,
  '④-11 局部注入：给了用给的、没给回落 M.TEXT 缺省',
  tostring(textOf(spVote, 'mpLobbyTitleT')) .. '/' .. tostring(textOf(spVote, 'mpLobbyFoot')))
-- ④-12 完全不注入 copy（spec.copy 缺省）也能出屏（cfg.COPY 会被自动取用）
local SD = LOBBY.new { config = CFG, layers = LAY }
ok(textOf(SD.screen(SD.model(fVote, oBase), { canvas = { 1600, 900 } }), 'mpLobbyTitleT')
  == CFG.COPY.lobby.title.vote,
  '④-12 spec.copy 缺省时自动用 config.COPY（构造参数最小化）')

----------------------------------------------------------------------------
-- ⑤ 观战者：隐藏操作提示，显示「观战中 · 只能看，不能操作」
----------------------------------------------------------------------------
-- ⑤ 观战夹具：显式 spectator=true（2026-12-07 复核 I5 之后，模型不再"没槽位就算观战"——
-- VOTE 第一拍座位表全 0 时那样会把全员判成观战。真实观战者在运行时由服务端 ASSIGN 或
-- 座位表落后判定，这里用显式覆盖走同一条 UI 分支）。
local oSpec = { playerNo = 9, teamOfPair = { 0, 0, 1, 1 }, activePairs = 4, spectator = true }
local specScreens = {}
for _, sc in ipairs({ { fVote, oSpec }, { fSeat, oSpec }, { fReady, oSpec }, { fCount, oSpec } }) do
  local m = S.model(sc[1], sc[2])
  specScreens[#specScreens + 1] = { m, S.screen(m, { canvas = { 1600, 900 } }) }
end
local specOK, specBad = 0, 0
for i = 1, #specScreens do
  local m, list = specScreens[i][1], specScreens[i][2]
  if m.spectator and countText(list, CFG.COPY.lobby.spectator) == 1 then specOK = specOK + 1 end
  if countText(list, CFG.COPY.lobby.vote.hint) == 0
    and countText(list, CFG.COPY.lobby.seat.hint) == 0
    and countText(list, CFG.COPY.lobby.ready.hint) == 0 then specBad = specBad + 1 end
end
ok(specOK == 4, '⑤-1 观战者四屏都显示「观战中 · 只能看，不能操作」（§5.4）', specOK .. '/4')
ok(specBad == 4, '⑤-2 观战者四屏都不出现任何操作提示（投票/座位/准备提示全部隐藏）', specBad .. '/4')
ok(countText(nodesVote, CFG.COPY.lobby.vote.hint) == 1 and countText(nodesVote, CFG.COPY.lobby.spectator) == 0,
  '⑤-3 非观战者显示操作提示、不显示观战文案（同一位置二选一，不并排）')
local mSpecSeat = S.model(fSeat, oSpec)
local nSpecSeat = S.screen(mSpecSeat, { canvas = { 1600, 900 } })
ok(mSpecSeat.me.seatLabel == '观战席' and #byPrefix(nSpecSeat, 'mpSeatOwn') == 0,
  '⑤-4 观战者座位标签 = 观战席，且没有「自己那一槽」高亮框（不占对槽）',
  tostring(mSpecSeat.me.seatLabel))
ok(LOBBY.SPECTATOR.hideHints == true, '⑤-5 M.SPECTATOR.hideHints = true（调用方据此可整行不画键位提示）')

-- ⑤-6/7 观战判定的两个回归（2026-12-07 复核 I5）：VOTE 第一拍座位表全 0 不能把全员判观战
local fEmptyVote = mkFrame { stage = 1, slots = { 0, 0, 0, 0, 0, 0, 0, 0 }, players = 4, left = 15, version = 1 }
local mEmptyVote = S.model(fEmptyVote, { playerNo = 3, activePairs = 2 })
ok(mEmptyVote.spectator == false and mEmptyVote.me.spectator == 0,
  '⑤-6 VOTE 第一拍（座位表全 0）不判观战 —— 否则投票提示整块消失（复核 I5）',
  tostring(mEmptyVote.spectator))
ok(countText(S.screen(mEmptyVote, { canvas = { 1600, 900 } }), CFG.COPY.lobby.vote.hint) == 1,
  '⑤-7 空座位表 VOTE：投票操作提示照常显示')
-- ⑤-8 SEAT 阶段座位表有人但自己不在表里 → 判观战（真落单者）
local mSeatLone = S.model(fSeat, { playerNo = 9, activePairs = 4 })
ok(mSeatLone.spectator == true, '⑤-8 SEAT 阶段座位表已有人、自己不在表内 = 观战（N5）')
-- ⑤-9 显式 o.spectator 覆盖自动判定（服务端 ASSIGN 通道）
ok(S.model(fVote, { playerNo = 3, activePairs = 4, spectator = true }).spectator == true
  and S.model(fSeat, { playerNo = 9, activePairs = 4, spectator = false }).spectator == false,
  '⑤-9 显式 o.spectator 优先于自动判定（true/false 双向）')

-- ⑥-9 4 人 2v2：队伍对数只算本局真实对数、缺省按 active 平摊（复核 I6）
local fPvp4 = mkFrame { stage = 4, mode = 1, slots = { 1, 2, 3, 4, 0, 0, 0, 0 }, players = 4,
  left = 3, version = 12, coop = 1, pvp = 3 }
local mPvp4 = S.model(fPvp4, { playerNo = 3, activePairs = 2 })
ok(mPvp4.bluePairs == 1 and mPvp4.redPairs == 1,
  '⑥-9 4 人对抗：蓝/红各 1 对（不再把空对 P56/P78 算进队伍）',
  mPvp4.bluePairs .. '/' .. mPvp4.redPairs)
ok(mPvp4.pairs[3].team == 1 and mPvp4.pairs[4].team == 1,
  '⑥-10 缺省队伍按 active 平摊：前 ceil(active/2) 对蓝、其余红（4 人=1 蓝 1 红）',
  tostring(mPvp4.pairs[1].team) .. tostring(mPvp4.pairs[2].team) .. tostring(mPvp4.pairs[3].team))
-- ⑤-6 观战不改变版面结构数量（只换文案，不换布局）
ok(#nSpecSeat == #nodesSeat - #byPrefix(nodesSeat, 'mpSeatOwn'),
  '⑤-6 观战屏只少了「自己那一槽」的高亮框节点（其余布局完全一致）',
  #nSpecSeat .. '/' .. #nodesSeat)

----------------------------------------------------------------------------
-- ⑥ 不编造数据：只有显式传 myVote 才画「你的选择」
----------------------------------------------------------------------------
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
-- ⑥-5 调用方可显式覆盖操作提示（hints）；默认取 config
local nHints = S.screen(mVote, { canvas = { 1600, 900 }, hints = { '按 1 选合作', '按 2 选对抗' } })
ok(textOf(nHints, 'mpLobbyFoot') == '按 1 选合作 · 按 2 选对抗',
  '⑥-5 o.hints 显式覆盖底部提示（默认仍走 config）', textOf(nHints, 'mpLobbyFoot'))

----------------------------------------------------------------------------
-- ⑦ 颜色红线：红字 0；红形状只在队伍身份标识（白名单）；判据本身也要有测试
----------------------------------------------------------------------------
local PAIRC = { CFG.COL_CYAN, CFG.COL_ORANGE, CFG.COL_PURPLE, CFG.COL_GREEN }
local pcBad = 0
for i = 1, 4 do if S.pairColor(i) ~= PAIRC[i] then pcBad = pcBad + 1 end end
ok(pcBad == 0, '⑦-1 对色 4 套 = config 的方块色板（青/橙/紫/绿，不新造颜色）', pcBad)
local cardNode = V.get(nodesVote, 'mpLobbyCardB')
ok(cardNode.color == CFG.THEME.card and V.get(nodesVote, 'mpLobbyRimT').color == CFG.THEME.bezel
  and V.get(nodesVote, 'mpLobbyTopBar').color == CFG.THEME.gold
  and V.get(nodesVote, 'mpLobbyRule').color == CFG.THEME.goldDeep,
  '⑦-2 奶油卡四件套 = THEME.card / THEME.bezel / THEME.gold / THEME.goldDeep（单源）')
-- ⑦-3 真实四屏（合作 + 对抗，含观战）红审计：白名单只给队伍色条
local WHITE = { 'mpSeatTeamBar' }
local redBad, redDetail = 0, ''
for _, sc in ipairs({ { fVote, oBase }, { fSeat, oBase },
  { fSeatPvp, { playerNo = 3, teamOfPair = { 0, 0, 1, 1 } } }, { fReady, oBase }, { fCount, oBase },
  { fSeat, oSpec }, { fSeatPvp, oSpec } }) do
  local m = S.model(sc[1], sc[2])
  for _, cv in ipairs(CANVAS) do
    local list = S.screen(m, { canvas = { cv[1], cv[2] } })
    local bad = S.redAudit(list, WHITE)
    for i = 1, #bad do
      redBad = redBad + 1
      if redDetail == '' then redDetail = tostring(bad[i].key) .. '/' .. bad[i].kind end
    end
  end
end
ok(redBad == 0, '⑦-3 四屏 × 三画布：红字 0、红形状只在白名单（mpSeatTeamBar*）', redBad .. ' ' .. redDetail)
ok(countText(nodesSeatPvp, CFG.COPY.lobby.team.red) == 1
  and countText(nodesSeatPvp, CFG.COPY.lobby.team.blue) == 1,
  '⑦-4 对抗座位屏有且只有「蓝队 / 红队」两个队伍小标题')
local barR = V.get(nodesSeatPvp, 'mpSeatTeamBar2')
local barB = V.get(nodesSeatPvp, 'mpSeatTeamBar1')
ok(barR.color == CFG.COL_RED and barB.color == CFG.COL_BLUE,
  '⑦-5 队伍 8px 色条 = config.COL_RED / COL_BLUE（身份标识用色，不另造）')
ok(V.get(nodesSeatPvp, 'mpSeatTeamHead2').color == LOBBY.mix(CFG.THEME.card, CFG.COL_RED, 0.5),
  '⑦-6 红队小标题底 = 卡色向 COL_RED 预混 50%（不透明，不靠 A 通道）')
-- ⑦-7 判据自检：红框/红字能被抓到（守卫自身必须有测试，见 view_settle R3 的教训）
local planted = {
  { key = 'mpBadFrame', tpl = 'cell', pos = { 0, 0 }, size = { 10, 10 }, color = CFG.COL_RED },
  { key = 'mpBadText', tpl = 'stext', pos = { 0, 0 }, size = { 10, 10 }, text = '红字',
    font = 16, fcolor = CFG.COL_RED },
}
local caught = S.redAudit(planted, WHITE)
ok(#caught == 2 and caught[1].kind == 'shape' and caught[2].kind == 'text',
  '⑦-7a 种一个红框 + 一条红字 ⇒ redAudit 两条通道都抓到（形状 / 文字）', #caught)
ok(#S.redAudit({ { key = 'mpSeatTeamBar1', color = CFG.COL_RED } }, WHITE) == 0,
  '⑦-7b 白名单内的队伍色条不算违规（红形状只允许身份标识）')
ok(S.isRed(CFG.COL_RED) == true and S.isRed(CFG.MODE_THEME.pvp.accent) == false
  and S.isRed(CFG.COL_ORANGE) == false and S.isRed(CFG.COL_PURPLE) == false,
  '⑦-8 isRed 只认饱和红：樱粉（pvp 模式色）/橙（对色）/紫（对色）都不算红')
-- ⑦-9 所有色块 alpha 恒 255（真机 A 通道不可靠，一律不透明预混）
local alphaBad = 0
for _, list in ipairs({ nodesVote, nodesSeat, nodesSeatPvp, nodesReady, nodesCount }) do
  for i = 1, #list do
    if list[i].color ~= nil and (chans(list[i].color)) ~= 255 then alphaBad = alphaBad + 1 end
  end
end
ok(alphaBad == 0, '⑦-9 所有图形色 alpha 恒 255（不透明预混）', alphaBad)

----------------------------------------------------------------------------
-- ⑧ 结构契约：层名 / role / kit 一致性 / 纯模块纪律
----------------------------------------------------------------------------
local layerNames = {}
for k in pairs(LAY.L) do layerNames[k] = true end
local roles = {}
for _, v in pairs(LOBBY.ROLE) do roles[v] = true end
local badLayer, badRole, badLayout = 0, 0, 0
for _, list in ipairs({ nodesVote, nodesSeat, nodesSeatPvp, nodesReady, nodesCount }) do
  for i = 1, #list do
    local n = list[i]
    if not layerNames[n.layer] then badLayer = badLayer + 1 end
    if not n.role or not roles[n.role] then badRole = badRole + 1 end
    if type(n.layout) ~= 'string' or n.layout == '' then badLayout = badLayout + 1 end
  end
end
ok(badLayer == 0, '⑧-1 层名全部取自 view_layers.L（卡面板 panel / 内容 card）', badLayer)
ok(badRole == 0, '⑧-2 每个节点都带合法 role（将来接热区按 role 找）', badRole)
ok(badLayout == 0, '⑧-3 每个节点都带 layout（版面单元判据的数据基础）', badLayout)
ok(#nodesVote == #SN.screen(SN.model(fVote, oBase), { canvas = { 1600, 900 } }),
  '⑧-4 注入 view_kit 与自建文字节点同形（同一份 node 契约）')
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
local fringe = LOBBY.leaves(CFG.COPY.lobby)
local fringeBad = 0
for path in pairs(fringe) do
  local full = 'lobby.' .. path      -- leaves 的键是相对路径，M.COPY_KEY 的值是完整点路径
  local found = false
  for _, p in pairs(keyLeaves) do if p == full then found = true end end
  if not found then fringeBad = fringeBad + 1 end
end
ok(fringeBad == 0, '⑧-12 config.COPY.lobby 里没有游离键（每条键都被 M.COPY_KEY 引用）', fringeBad)

----------------------------------------------------------------------------
-- ⑨ VOTE 屏几何与对比度回归（2026-12-07 用户出图反馈的 bug）
--   症状：两张模式卡的 rrect 漏了 px()（卡是 1×、内容是 1.25×）⇒ 卡顶强调条/票数条/文字
--         全部溢出卡外，用户看到"多余线条"。这里钉三件事：卡内内容不出卡、内容与卡同中线、
--         票数条"轨道 vs 填充"要有可辨差异。
----------------------------------------------------------------------------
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
  -- 卡内每一块内容都必须在卡矩形之内（允许 0.5 的描边/取整容差）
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
  -- 强调条 / 票数条必须与卡同中线（漏 px 的典型症状就是整体左移/右移）
  for _, key in ipairs({ 'mpVoteAccent' .. i, 'mpVoteTrack' .. i }) do
    local n = V.get(nodesVote, key)
    if n and math.abs(n.pos[1] - cx) > 0.5 then
      offCenter = offCenter + 1
      if offCenterKey == nil then offCenterKey = key .. ' ' .. tostring(n.pos[1]) .. '~=' .. tostring(cx) end
    end
  end
  -- 票数条：填充不超过轨道、左沿对齐
  local tr, fl = V.get(nodesVote, 'mpVoteTrack' .. i), V.get(nodesVote, 'mpVoteFill' .. i)
  if tr and fl then
    local tx0 = V.rect(tr)
    local fx0, _, fx1 = V.rect(fl)
    local tw = tr.size[1]
    if math.abs(fx0 - tx0) > 0.5 or (fx1 - fx0) > tw + 0.5 then
      voteBad = voteBad + 1
      if voteBadKey == nil then voteBadKey = 'fill' .. i end
    end
    -- 对比度：轨道近中性（低饱和）、填充高饱和、两者色距 ≥ 40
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
-- 卡必须随画布缩放（漏 px 时卡高仍是 248 而不是 248×1.25=310）
local cv0x, cy0, cx1, cy1 = unionRect(byPrefix(nodesVote, 'mpVoteCard1'))
ok((cy1 - cy0) > 280 and (cx1 - cv0x) > 440,
  '⑨-3 VOTE 模式卡随画布缩放（1600×900 ⇒ 约 495×310；漏 px 时会停在 396×248）',
  string.format('%.0fx%.0f', cx1 - cv0x, cy1 - cy0))
-- 文字默认透明底（模板 stext 缺省白底会挡住背后的方块/卡片）
local opaqueText, opaqueKey = 0, nil
for _, set in ipairs({ nodesVote, nodesSeat, nodesReady, nodesCount }) do
  for i = 1, #set do
    local n = set[i]
    if n.text and n.bg ~= 0 then
      opaqueText = opaqueText + 1
      if opaqueKey == nil then opaqueKey = tostring(n.key) .. ' bg=' .. tostring(n.bg) end
    end
  end
end
ok(opaqueText == 0, '⑨-4 四屏所有文字节点 bg=0（透明底；避免白底挡背后内容）', opaqueKey)

----------------------------------------------------------------------------
-- ⑩ T10c 交互层：热区几何 / 三态 / 选中描边 / hitId 词表
-- ⚠ 整段用**函数**而不是 do...end 包起来：本文件是单个 main chunk，Lua 5.3 的 200 局部上限
-- 是「同时活跃的局部变量」；do 块内的局部在块内同时活跃、照样吃 main 的预算，
-- 而函数有自己的预算（2026-12-08 实测撞出来的）。
local function t10cInteraction()
local function hitNodes(nodes)
  local t = {}
  for i = 1, #nodes do if nodes[i].tpl == 'hit' then t[#t + 1] = nodes[i] end end
  return t
end
local function hitById(nodes, id)
  for i = 1, #nodes do
    local n = nodes[i]
    if n.tpl == 'hit' and n.hitId == id then return n end
  end
end
local screensHit = { { 'vote', nodesVote }, { 'seat', nodesSeat },
  { 'seatpvp', nodesSeatPvp }, { 'ready', nodesReady }, { 'count', nodesCount } }

ok(#hitNodes(nodesVote) == 2, '⑩-1 VOTE 屏 2 个热区（两张模式卡）', #hitNodes(nodesVote))
ok(#hitNodes(nodesSeat) == 9, '⑩-2 座位屏 9 个热区（4 对 × 2 槽 + 随机分配）', #hitNodes(nodesSeat))
ok(#hitNodes(nodesSeatPvp) == 9, '⑩-2 对抗座位屏同样 9 个（版式不同、热区口径同）', #hitNodes(nodesSeatPvp))
ok(#hitNodes(nodesReady) == 4, '⑩-3 准备屏 = 本局对数 4 个热区', #hitNodes(nodesReady))
ok(#hitNodes(nodesCount) == 0, '⑩-3 倒计时屏无热区（该屏没有可操作项）', #hitNodes(nodesCount))

-- ⑩-4 每个热区都包住对应可视项（不能"看得见、点不到"）
local coverBad, coverKey = 0, nil
for _, c in ipairs({
  { nodesVote, 'mpHitVote1', 'mpVoteCard1B' },
  { nodesVote, 'mpHitVote2', 'mpVoteCard2B' },
  { nodesSeat, 'mpHitSeat1', 'mpSeatS1aB' },
  { nodesSeat, 'mpHitSeat8', 'mpSeatS4bB' },
  { nodesSeat, 'mpHitSeatRand', 'mpSeatRandB' },
  { nodesReady, 'mpHitReady1', 'mpReadyBadge1B' },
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

-- ⑩-6 可操作性：空槽可点、已占槽不可点（fSeat = slot1..6 有人、slot7/8 空）
ok(hitById(nodesSeat, 'seat.1').hitEnabled == false, '⑩-6 已占槽 hitEnabled=false')
ok(hitById(nodesSeat, 'seat.7').hitEnabled == true, '⑩-6 空槽 hitEnabled=true')
ok(hitById(nodesSeat, 'seat.3') ~= nil and hitById(nodesSeat, 'seat.9') == nil,
  '⑩-6 热区只到 activePairs×2 = 8（不发第 9 个槽）')
local rEn = {}
for i = 1, 4 do rEn[i] = hitById(nodesReady, 'ready.' .. i).hitEnabled end
ok(rEn[1] == false and rEn[2] == true and rEn[3] == false and rEn[4] == false,
  '⑩-7 准备屏只有自己那一对可点（与键盘口径同源：me.pair+1）',
  tostring(rEn[1]) .. tostring(rEn[2]) .. tostring(rEn[3]) .. tostring(rEn[4]))
ok(hitById(nodesVote, 'vote.coop').hitEnabled == true
  and hitById(nodesVote, 'vote.pvp').hitEnabled == true
  and hitById(nodesSeat, 'seat.random').hitEnabled == true,
  '⑩-7 投票卡与随机分配对所有人可点（包括还没座位的人）')

-- ⑩-7b 2 对局：图里仍画四对行（版式固定），但第 3/4 对的热区不可点（服务端只会拒）
local mSeat2 = S.model(mkFrame { stage = 2, slots = { 1, 2, 0, 0, 0, 0, 0, 0 }, players = 4, left = 20,
  version = 31 }, { playerNo = 1, activePairs = 2 })
local nSeat2 = S.screen(mSeat2, { canvas = { 1600, 900 } })
ok(#hitNodes(nSeat2) == 9, '⑩-7b 2 对局热区数仍 9（版式不缩，可操作性单独关）', #hitNodes(nSeat2))
ok(hitById(nSeat2, 'seat.3').hitEnabled == true and hitById(nSeat2, 'seat.5').hitEnabled == false
  and hitById(nSeat2, 'seat.8').hitEnabled == false,
  '⑩-7b 本局对内的空槽可点、超出的第 3/4 对不可点（免受"点了没反应"的哑按钮）')

-- ⑩-8 三态可辨：对**每个可交互项**逐项过数值门槛（不靠肉眼，也不只挑一个探针色）
-- 门槛依据（2026-12-08 出图 Agent 实测 + 全图像素 diff）：只拿 btnHover 当混色目标时，
-- 座位空槽悬停 Δlum 只有 2.2、随机按钮 3.9 ⇒ 肉眼不可辨。所以门槛写成可执行数字：
--   |Δlum(hover−normal)| ≥ 8；press 比常态暗 ≥ 12；hover 与 press 彼此再差 ≥ 8。
local MT = CFG.MODE_THEME or {}
local items = {
  { 'vote-coop', LOBBY.mix(CFG.THEME.card, (MT.coop or {}).accent, 0.30), (MT.coop or {}).accent },
  { 'vote-pvp', LOBBY.mix(CFG.THEME.card, (MT.pvp or {}).accent, 0.30), (MT.pvp or {}).accent },
  { 'seat-slot-cyan', LOBBY.mix(CFG.THEME.card, CFG.COL_GRAY, 0.10), CFG.COL_CYAN },
  { 'seat-slot-orange', LOBBY.mix(CFG.THEME.card, CFG.COL_GRAY, 0.10), CFG.COL_ORANGE },
  { 'seat-slot-purple', LOBBY.mix(CFG.THEME.card, CFG.COL_GRAY, 0.10), CFG.COL_PURPLE },
  { 'seat-slot-green', LOBBY.mix(CFG.THEME.card, CFG.COL_GRAY, 0.10), CFG.COL_GREEN },
  { 'ready-badge-yes', LOBBY.mix(CFG.THEME.card, CFG.COL_GREEN, 0.34), CFG.COL_GREEN },
  { 'ready-badge-no', LOBBY.mix(CFG.THEME.card, CFG.COL_GRAY, 0.18), CFG.COL_GREEN },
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
  '⑩-8 八个可交互项全过三态门槛（|hover−normal|≥8 / press 暗于常态≥12 / hover↔press 再差≥8）',
  gateDetail)
local bn, bh, bp = S.btnColor('normal'), S.btnColor('hover'), S.btnColor('press')
local bln, blh, blp = LOBBY.lum(bn), LOBBY.lum(bh), LOBBY.lum(bp)
ok(bn == CFG.NUM.UI_COL.btnBg and bn ~= bh and bn ~= bp and bh ~= bp,
  '⑩-9 随机分配按钮常态 = config.NUM.UI_COL.btnBg（单一来源），三态两两不同')
ok(math.abs(blh - bln) >= 8 and (bln - blp) >= 12,
  '⑩-10 随机分配按钮也过门槛（悬停 Δlum ' .. string.format('%.1f', blh - bln)
    .. ' / 按下 Δlum ' .. string.format('%.1f', blp - bln) .. '）',
  string.format('%.1f/%.1f', blh - bln, blp - bln))

-- ⑩-11 三态只改字段、不改节点数；按下态下沉 PRESS_DY × k
local nPress = S.screen(mSeat, { canvas = { 1600, 900 }, press = 'seat.7' })
local nHover = S.screen(mSeat, { canvas = { 1600, 900 }, hover = 'seat.7' })
ok(#nPress == #nodesSeat and #nHover == #nodesSeat,
  '⑩-11 三态重放不改节点数（接线方可以每帧无脑重放整屏；render 按字段 diff）',
  #nodesSeat .. '/' .. #nPress .. '/' .. #nHover)
local dyPress = (yOf(nodesSeat, 'mpSeatS4aB') or 0) - (yOf(nPress, 'mpSeatS4aB') or 0)
ok(near(dyPress, (CFG.NUM.UI_KIT and CFG.NUM.UI_KIT.PRESS_DY or 4) * 1.25, 0.01),
  '⑩-12 按下态下沉 = NUM.UI_KIT.PRESS_DY × k（唯一定义）', dyPress)
local cNorm = V.get(nodesSeat, 'mpSeatS4aB').color
local cHov = V.get(nHover, 'mpSeatS4aB').color
ok(math.abs(LOBBY.lum(cHov) - LOBBY.lum(cNorm)) >= 8,
  '⑩-12 悬停时槽底色真的变了（描述层重放即三态，越过同一道 Δlum 门槛）',
  string.format('%.1f -> %.1f', LOBBY.lum(cNorm), LOBBY.lum(cHov)))

-- ⑩-13 选中描边：只有 focus 才画，且只给可操作项
local function rimCount(nodes) return #byPrefix(nodes, 'mpHitRim') end
ok(rimCount(nodesSeat) == 0 and rimCount(nHover) == 0,
  '⑩-13 无 focus / 只有 hover 时不画选中描边（焦点与悬停是两个通道）',
  rimCount(nodesSeat) .. '/' .. rimCount(nHover))
local nFocus = S.screen(mSeat, { canvas = { 1600, 900 }, focus = 'seat.7' })
ok(rimCount(nFocus) == 4, '⑩-14 focus 指向空槽 ⇒ 四边描边 4 件', rimCount(nFocus))
ok(#nFocus == #nodesSeat + 4, '⑩-14 描边是唯一会增节点的交互件（+4）', #nFocus)
local nFocusBusy = S.screen(mSeat, { canvas = { 1600, 900 }, focus = 'seat.1' })
ok(rimCount(nFocusBusy) == 0,
  '⑩-15 focus 指向已占槽 ⇒ 不画圈（"看起来选中、点下去没反应"比没圈更糟）', rimCount(nFocusBusy))
local nFocusRand = S.screen(mSeat, { canvas = { 1600, 900 }, focus = 'seat.random' })
ok(rimCount(nFocusRand) == 4 and V.get(nFocusRand, 'mpHitRimT') ~= nil,
  '⑩-15 随机分配按钮同样支持选中描边')

-- ⑩-16 hitId 词表与反解（控制器按它分发，认不出就是哑按钮）
ok(LOBBY.ID.vote(1) == 'vote.coop' and LOBBY.ID.vote(2) == 'vote.pvp'
  and LOBBY.ID.seat(3) == 'seat.3' and LOBBY.ID.ready(2) == 'ready.2'
  and LOBBY.ID.random == 'seat.random', '⑩-16 hitId 词表')
local k1, a1 = LOBBY.parseId('vote.pvp')
local k2, a2 = LOBBY.parseId('seat.7')
local k3, a3 = LOBBY.parseId('seat.random')
ok(k1 == 'vote' and a1 == 1 and k2 == 'seat' and a2 == 7 and k3 == 'random' and a3 == 0,
  '⑩-17 parseId 往返（vote/seat/random 三条分支）')
ok(LOBBY.parseId('garbage.9') == nil and LOBBY.parseId('seat.x') == nil and LOBBY.parseId('') == nil,
  '⑩-18 非法 hitId 返回 nil（不猜、不落到 seat.0）')
local orphanBad, orphanKey = 0, nil
for _, sc in ipairs(screensHit) do
  local list = hitNodes(sc[2])
  for i = 1, #list do
    if LOBBY.parseId(list[i].hitId) == nil then
      orphanBad = orphanBad + 1
      orphanKey = tostring(list[i].hitId)
    end
  end
end
ok(orphanBad == 0, '⑩-19 屏上每个 hitId 都能被 parseId 认出来（否则点了没反应、日志也不报）', orphanKey)

-- ⑩-20 回调接线：给了回调 ⇒ 5 个光标事件 + 每个都有函数；转发的是**该热区的 hitId**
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
  '⑩-20 有回调时 hit 带 5 个光标事件 + 逐事件函数（render 建控件时按 cursor 表绑定）',
  hv and #hv.cursor)
hv.on.CursorClick()
hv.on.CursorEnter()
hv.on.CursorDown()
ok(got[1] == 'vote.coop' and got[2] == 'hover:vote.coop:true' and got[3] == 'press:vote.coop:true',
  '⑩-21 回调转发该热区的 hitId（闭包只捕获字符串，不带版本/下标歧义）', table.concat(got, ','))
local nNoCb = S.screen(mVote, { canvas = { 1600, 900 } })
ok(#hitById(nNoCb, 'vote.coop').cursor == 0,
  '⑩-21 不给回调 ⇒ cursor 空表（headless 出图不受影响，控件仍然出）')

-- ⑩-22 随机分配按钮文案走单一来源（改 config 即变）
local cfgR = deepCopy(CFG)
cfgR.COPY.lobby.seat.randomBtn = 'RND|cfg'
local SR = LOBBY.new { config = cfgR, layers = LAY, kit = KITI, copy = cfgR.COPY }
ok(textOf(SR.screen(SR.model(fSeat, oBase), { canvas = { 1600, 900 } }), 'mpSeatRandT') == 'RND|cfg',
  '⑩-22 随机分配按钮文案来自 config.COPY.lobby.seat.randomBtn（单一来源）',
  tostring(textOf(SR.screen(SR.model(fSeat, oBase), { canvas = { 1600, 900 } }), 'mpSeatRandT')))
end
t10cInteraction()

----------------------------------------------------------------------------
print(string.format('\n== view_lobby_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
