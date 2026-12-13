--[[==========================================================================
 tetris/core_seatwire.lua —— 大厅/开局阶段的**位打包与阶段机**（纯逻辑，服务端与客户端共用一份）
 ----------------------------------------------------------------------------
 为什么要有这个文件：多人开局要在大厅屏幕上显示「票数 / 座位 / 谁准备好了 / 还剩几秒」，
 而客户端拿不到玩家列表、也没有"玩家进入/离开"事件（设计 v7 §8 / §14.3）——唯一的信息通道是
 **服务端节点图 1 秒轮询一次，把状态压成整数，写进每个玩家的自定义变量**（同 tetris_seat 通道）。
 服务端用节点图 DSL 实现位运算，客户端用 Lua 解包；两边一旦各写一遍掩码，漂一次就是
 「屏幕上 3 号玩家坐在 5 号位」这种没人能复现的错。

 所以本文件是**位布局的唯一真源**：节点图照这里的 BITS 表实现，客户端直接 require 本模块。
 它也承担"阶段机"的白盒规格（N1–N6 六条裁决，见设计 v7 §14.4）。

 ----------------------------------------------------------------------------
 一、为什么是 3 个 int 而不是 1 个（设计稿写的是"打包成一个 int"，落地要 3 个）
 引擎侧安全位宽 = **31 位**（第 31 位是符号位，不用）。实际要传的量：
   阶段 3 + 模式 1 + 合作票 4 + 对抗票 4 + 人数 4 + 准备位 4 + 倒计时 6 = 26 位 → 一个 int 够
   但**座位表**是 4 对 × 2 槽 × 4 位（玩家号 1–8，0=空）= 32 位 → 单独一个 int 都放不下。
 结论：拆成 3 个 int（状态 SINT / 座位低半 SEAT_LO / 座位高半 SEAT_HI），
 **每个 int 自带 stage + version**，客户端只在"这三份的 version 相同"时才组装成一帧
 （= 版本栅栏）。版本栅栏是必须的：3 个 int 是 3 次独立写入，中间态一定存在。

 二、位布局（写死在这里；节点图照抄，客户端 require 本模块）
   SINT（状态，31 位）
     stage      [0,3)   1..5  VOTE/SEAT/READY/COUNT/PLAY
     mode       [3,1)   0=合作 1=对抗（投票结束后的裁决结果）
     coopVotes  [4,4)   0..8
     pvpVotes   [8,4)   0..8
     players    [12,4)  0..8  当前在场的**非观战**玩家数
     readyMask  [16,4)  bit i = 第 i 对已准备（i=0..3）
     secondsLeft[20,6)  0..60 本阶段剩余秒
     version    [26,5)  0..31 每次状态变化 +1（回绕）
   SEAT（一座位表的一半，30 位；v1.1 起从 25 位扩到 30 位）
     slot0..slot3 [0,4) 每个槽的玩家号（0=空）—— 槽序 = 对序优先、旋转手在前
     stage      [16,3)
     version    [19,5)
     half       [24,1)  0=第 1–2 对 1=第 3–4 对
     ready      [25,4)  v1.1 逐人就绪位（bit i-1 = 本半第 i 槽的玩家已准备）
     waiting    [29,1)  v1.3 服务端在等在场玩家客户端载入（1 = 投票倒计时不开始）
     槽序（唯一口径，别在别处再排一遍）：
       slot1 = 对1 旋转手  slot2 = 对1 行动手  slot3 = 对2 旋转手  slot4 = 对2 行动手
       SEAT_HI 同理（对3/对4）
   ASSIGN（**定向下发**给某一名玩家，17 位）
     pair       [0,2)   0..3
     role       [2,1)   0=旋转手（技能在这边） 1=行动手
     team       [3,1)   0=蓝 1=红（合作模式恒 0）
     mate       [4,4)   队友玩家号（0..8；观战或落单=0）
     stage      [8,3)
     spectator  [11,1)  1=观战
     version    [12,5)

 三、数值口径（全部来自设计 v7 §14；v1.3 起两条变化见下）
   投票 20s（2026-12-08 用户口径：窗口最多等 20s、不等设备，晚加载进来的不参与本局投票）；
   准备 60s 超时回投票（N6）；开局倒计时 3s；轮询 1s；奇数落单者进观战席（N5）。
   · v1.3 平票（服务端图 v1.4）：VOTE 阶段 **双方都有票且相等** ⇒ 服务端不推进，
     倒计时到点重置 20 秒、票保留、可改票，等玩家点同一张卡统一模式（不再自动按合作开局）。
     0 票仍按 N2 判合作（"没意见" ≠ "意见相反"）。
   · v1.3 ACK：服务端用 ACK 判断该玩家客户端**已载入**（全员 ACK 才开投票倒计时）⇒
     客户端在 selfNo 从 nil/0 变成有效值后必须**补发一次** ACK（见 scr_lobby.tick）。
   ⚠ M.next() 是**白盒阶段机规格**（core_seatwire_test 钉住）：平票分支已同步服务端图 v1.4
     （tie-hold：不裁决、重置计时、票保留）；但 **ACK 载入闸只在服务端图实现**（M.next 是阶段机上层，
     不含 ACK 位图），真规则以 examples/tetris-lobby/src/graph.ts 为准，客户端不裁决。

 四、契约：Lua 5.3；纯函数；不 print；不 require 任何 tetris 模块；chunk 顶层只有表与函数。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.3-seatwire'

-- v1.1（2026-12-09，T14 真机打回后）：
--   · STAGE 扩到 RUN(6)/SETTLE(7)：PLAY(5) 改成「对局屏准备闸」，全员在游玩界面按「我准备好了」才进 RUN。
--   · READY 从「按对」改成「按人」：每个玩家各自确认，一对里两人都确认才算该对就绪。
--     逐人就绪位放在**座位表每个字（SEAT word）的空闲高位** [25,29)，不新增第 4 个 int——
--     seatLo 的 4 位 = 槽 1..4，seatHi 的 4 位 = 槽 5..8；SINT 里的 readyMask 仍是对级汇总位。
--   · SEAT 30s 超时不再直接回投票：能自动补齐（有未就座玩家 + 有空槽）就自动分配进 READY，
--     否则才回投票。这是 N3「自选 + 随机按钮兜底」的服务端兜底，专治 P1「永远坐不满」
--     （真机 2026-12-09 两次 30s 超时回投票死循环）。
-- v1.3（2026-12-10，服务端图 v1.4 同步）：
--   · 座位表高位新增 waiting [29,1)：1 = 服务端在等在场玩家客户端载入，投票倒计时不开始。
--     空闲位正好剩 29..30（31 位是符号位）⇒ 不新增第 4 个 int，也不动既有字段偏移。
--   · 平票不再自动按合作：双方都有票且相等 ⇒ 不推进、20s 到点重置、票保留可改票。
--   · ACK 语义升级：服务端靠 ACK 判「客户端已载入」，没 ACK 的玩家不开倒计时
--     ⇒ 客户端 identity 就绪后要补发 ACK（客户端侧实现见 scr_lobby.tick）。

-- ===== 位宽安全线 =====
M.BITS_MAX = 31          -- 第 31 位是符号位，禁用
M.MASK31 = 2147483647    -- 2^31-1

-- ===== 阶段 =====
-- PLAY 是对局屏准备闸（两屏已出、方块已渲染、等「我准备好了」）；RUN 才是正式开打。
M.STAGE = { VOTE = 1, SEAT = 2, READY = 3, COUNT = 4, PLAY = 5, RUN = 6, SETTLE = 7 }
M.STAGE_NAME = { 'VOTE', 'SEAT', 'READY', 'COUNT', 'PLAY', 'RUN', 'SETTLE' }

-- ===== 规则常量 =====
-- v1.2（2026-12-09 用户裁决：「1v1 是最自然形态」，覆盖旧「对抗最少 4 人」）：
--   对抗合法人数 = 2 人（1v1）或 >=4 人（v1.1 旧规则）；3 人凑不齐两队（1 对 2 人 + 落单）仍强制合作。
--   1v1 的座位口径 = 「对 = 一队」：同一玩家号同时写进该对两个槽（solo 对），
--   ready/PLAY_READY 同时翻该对两位 ⇒ 位布局与 recompute 公式一行不用改。
M.MIN_PVP_PLAYERS = 2     -- 1v1 起可投对抗
M.FORCED_COOP_ODD = 3     -- 这个人数仍强制合作（1 对 2 人 + 落单，凑不出两队）
M.FORCE_COOP_BELOW = 4    -- 历史字段（v1.1 的「<4 强制合作」已作废；保留防外部引用报 nil）

-- ===== 时限（秒）=====
-- ⚠ 改这里等于改规则：服务端图 examples/tetris-lobby/src/graph.ts 的 T_VOTE 必须同值，
--   屏上文案 config.COPY.lobby.vote.hint 里的秒数也要同轮改（图/常量/文案三处不同步 = 屏上倒计时自相矛盾）。
M.TIME = { VOTE = 20, SEAT = 30, READY = 60, COUNT = 3, PLAY = 60, POLL = 1 }

-- ===== 位布局表（唯一真源）=====
-- 每项 { off, width }，字段按 SINT / SEAT / ASSIGN 三张表分开。
M.BITS = {
  state = {
    stage = { 0, 3 }, mode = { 3, 1 }, coopVotes = { 4, 4 }, pvpVotes = { 8, 4 },
    players = { 12, 4 }, readyMask = { 16, 4 }, secondsLeft = { 20, 6 }, version = { 26, 5 },
  },
  seat = {
    slot0 = { 0, 4 }, slot1 = { 4, 4 }, slot2 = { 8, 4 }, slot3 = { 12, 4 },
    stage = { 16, 3 }, version = { 19, 5 }, half = { 24, 1 },
    -- v1.1：逐人就绪位（4 位 = 本半 4 个槽各自的玩家是否已准备）。
    -- 为什么塞进座位表而不是 SINT：SINT 31 位已经用满；座位表 25 位用了 25，正好剩 6 位。
    -- 版本栅栏天然覆盖它（同一份 SEAT word 一次性写），不需要第 4 个 int。
    ready = { 25, 4 },
    -- v1.3：服务端"等客户端载入"位。写在 **seatHi** 的 bit 29（0x20000000）；
    -- 1 = 还在等在场玩家载入，投票倒计时不开始（客户端显示「等待队友进入房间…」）。
    -- 布局在两张 SEAT 表里是同一套（half 区分），decode 时以 seatHi 为准。
    waiting = { 29, 1 },
    -- v2.1（2026-12-10「回主页要全体玩家同意」）：有未决的回大厅请求。
    -- 写在 **seatHi** 的 bit 30（0x40000000）；1 = 某一方已发起、等对方同意。
    -- 客户端面板状态由这一位单一驱动（0→1 对方弹确认；1→0 等待面板收起），不需要额外中继 kind。
    leavePending = { 30, 1 },
    -- SETTLE 重开投票使用 seatLo.bit30，与 seatHi 的 leavePending 按 half 分离。
    againPending = { 30, 1 },
  },
  assign = {
    pair = { 0, 2 }, role = { 2, 1 }, team = { 3, 1 }, mate = { 4, 4 },
    stage = { 8, 3 }, spectator = { 11, 1 }, version = { 12, 5 },
  },
}

-- ===== 语义域（位宽能装 ≠ 业务合法：4 位能装 0..15，但人数只有 0..8）=====
-- 打包时先过这道：宁可在服务端写变量那一刻报错，也不要让 9 个人挤进 4 位的"随便一个值"
-- （症状是客户端把 9 读成"没人"或"同一个人坐两槽"，极难查）。
M.DOMAIN = {
  stage = { 0, 7 }, mode = { 0, 1 }, coopVotes = { 0, 8 }, pvpVotes = { 0, 8 },
  players = { 0, 8 }, readyMask = { 0, 15 }, secondsLeft = { 0, 60 }, version = { 0, 31 },
  slot0 = { 0, 8 }, slot1 = { 0, 8 }, slot2 = { 0, 8 }, slot3 = { 0, 8 }, half = { 0, 1 },
  ready = { 0, 15 }, waiting = { 0, 1 }, leavePending = { 0, 1 }, againPending = { 0, 1 },
  pair = { 0, 3 }, role = { 0, 1 }, team = { 0, 1 }, mate = { 0, 8 },
  spectator = { 0, 1 },
}

local function checkDomain(src, who)
  for name, v in pairs(src) do
    local d = M.DOMAIN[name]
    if d and type(v) == 'number' and (v < d[1] or v > d[2]) then
      error(string.format('seatwire(%s): %s=%d 超出语义域 [%d,%d]', who, name, v, d[1], d[2]))
    end
  end
end

-- ===== 基础位运算（Lua 5.3 有原生位运算；这里包一层是为了"越界就报错"而不是静默截断）=====
local function packFields(layout, src)
  local out = 0
  for name, spec in pairs(layout) do
    local off, width = spec[1], spec[2]
    local v = src[name]
    if v == nil then v = 0 end
    if type(v) ~= 'number' or v ~= math.floor(v) then
      error('seatwire: 字段 ' .. name .. ' 必须是整数，收到 ' .. tostring(src[name]))
    end
    if v < 0 or v >= (1 << width) then
      error(string.format('seatwire: 字段 %s=%d 超出 %d 位范围 [0,%d]', name, v, width, (1 << width) - 1))
    end
    out = out | (v << off)
  end
  return out
end

local function unpackFields(layout, word)
  local out = {}
  for name, spec in pairs(layout) do
    local off, width = spec[1], spec[2]
    out[name] = (word >> off) & ((1 << width) - 1)
  end
  return out
end

-- ===== 打包 / 解包 =====
M.packState = function(t) t = t or {} checkDomain(t, 'state') return packFields(M.BITS.state, t) end
M.unpackState = function(w) return unpackFields(M.BITS.state, w or 0) end
M.packSeat = function(t) t = t or {} checkDomain(t, 'seat') return packFields(M.BITS.seat, t) end
M.unpackSeat = function(w) return unpackFields(M.BITS.seat, w or 0) end
M.packAssign = function(t) t = t or {} checkDomain(t, 'assign') return packFields(M.BITS.assign, t) end
M.unpackAssign = function(w) return unpackFields(M.BITS.assign, w or 0) end

-- 三个 int 是否属于同一帧（版本栅栏）。seat 可以缺（大厅早期没有座位表）。
M.sameFrame = function(sint, seatLo, seatHi)
  local s = M.unpackState(sint)
  if seatLo then
    local a = M.unpackSeat(seatLo)
    if a.version ~= s.version or a.stage ~= s.stage then return false end
  end
  if seatHi then
    local b = M.unpackSeat(seatHi)
    if b.version ~= s.version or b.stage ~= s.stage then return false end
  end
  return true
end

-- 把一帧拆成客户端要用的结构（大厅 UI 直接吃这个）
-- 返回 { stage, mode, votes = {coop,pvp}, players, ready = {bool×4}, left, version,
--        waiting = 0/1, pairs = { {tag='P12', players={1,2}}, … } }
M.decode = function(sint, seatLo, seatHi)
  local s = M.unpackState(sint)
  local out = {
    stage = s.stage, mode = s.mode, players = s.players, left = s.secondsLeft,
    version = s.version, votes = { coop = s.coopVotes, pvp = s.pvpVotes }, ready = {},
    waiting = 0, leavePending = 0, againPending = 0,
    -- v2.2：回大厅投票的「已同意人数」。PLAY/RUN/SETTLE 阶段服务端把 4 位 readyMask 借给这个计数
    -- （该阶段大厅屏已关闭，对级就绪不再被消费）；READY 阶段仍是"对级就绪"位，两个含义按 stage 区分。
    -- 上限 15：16 人局第 16 人会直接触发回 VOTE（判据在服务端 tick），不会停在 15/16。
    leaveVotes = 0,
  }
  for i = 1, 4 do out.ready[i] = ((s.readyMask >> (i - 1)) & 1) == 1 end
  out.leaveVotes = s.readyMask
  local slots = {}
  -- 逐人就绪位：槽 1..4 在 seatLo 的 [25,29)，槽 5..8 在 seatHi 的同一段。
  local rdy = {}
  if seatLo then
    local a = M.unpackSeat(seatLo)
    slots[1], slots[2], slots[3], slots[4] = a.slot0, a.slot1, a.slot2, a.slot3
    for i = 1, 4 do rdy[i] = ((a.ready >> (i - 1)) & 1) == 1 end
    out.waiting = a.waiting            -- 低半只是兜底（服务端把 waiting 写在 seatHi）
    out.againPending = a.againPending -- SETTLE 重开请求只读 seatLo.bit30
  end
  if seatHi then
    local b = M.unpackSeat(seatHi)
    slots[5], slots[6], slots[7], slots[8] = b.slot0, b.slot1, b.slot2, b.slot3
    for i = 1, 4 do rdy[4 + i] = ((b.ready >> (i - 1)) & 1) == 1 end
    out.waiting = b.waiting            -- v1.3 契约位：seatHi.bit29（高半为准）
    out.leavePending = b.leavePending  -- v2.1 契约位：seatHi.bit30（回大厅请求未决）
  end
  out.slots = slots
  out.readySlots = {}
  for i = 1, 8 do out.readySlots[i] = rdy[i] == true end
  out.pairs = {}
  for i = 1, 4 do
    local rot, act = slots[i * 2 - 1] or 0, slots[i * 2] or 0
    local tag = nil
    if rot > 0 and act > 0 then
      -- v1.2：1v1 的「对 = 一队」，同一玩家双填两槽 ⇒ 标签只写一个玩家号（P5，不是 P55）
      if rot == act then tag = 'P' .. rot
      else tag = 'P' .. math.min(rot, act) .. math.max(rot, act) end
    elseif rot > 0 then tag = 'P' .. rot .. '·'
    elseif act > 0 then tag = 'P' .. act .. '·' end
    local rotReady = out.readySlots[i * 2 - 1] == true
    local actReady = out.readySlots[i * 2] == true
    out.pairs[i] = { tag = tag, rotation = rot, action = act,
      filled = (rot > 0 and act > 0),
      rotReady = rotReady, actReady = actReady,
      -- bothReady = 一对里两人都按了准备（逐人语义的"该对就绪"）
      bothReady = (rotReady and actReady),
    }
  end
  return out
end

-- ===== 座位 → 定向分配（服务端为每名玩家算一个 ASSIGN）=====
-- 入参 decode() 的输出 + 该玩家号；返回 { pair, role, team, mate, stage, spectator, version }
M.assignFor = function(frame, playerNo, teamOfPair)
  frame = frame or {}
  local a = { stage = frame.stage or M.STAGE.VOTE, version = frame.version or 0,
    pair = 0, role = 0, team = 0, mate = 0, spectator = 0 }
  local slots = frame.slots or {}
  local found = false
  for i = 1, 8 do
    if slots[i] == playerNo then
      -- 槽序固定：奇数槽 = 旋转手、偶数槽 = 行动手（1 基），队友就是相邻那一槽
      local pairIdx = (i - 1) // 2
      a.pair = pairIdx
      a.role = (i - 1) % 2
      a.mate = slots[(i % 2 == 1) and (i + 1) or (i - 1)] or 0
      a.team = (teamOfPair and teamOfPair[pairIdx + 1]) or 0
      found = true
      break
    end
  end
  if not found then a.spectator = 1 end
  return a
end

-- ===== 阶段机（N1/N2/N5/N6 的可执行规格；v1.1 扩到 RUN/SETTLE）=====
-- state = { stage, mode, votes={coop,pvp}, players, ready={bool×4}, activePairs, seatsFilled,
--           t=本阶段已用秒, canAutoFill, allPlayReady }
-- ready 是"对级就绪"（一对里两人都确认）。逐人位在座位表里，由服务端先算成对级再进这里。
-- 返回 { stage, mode, votes, …, why='' }（why 是给日志/排障用的原因串，不参与逻辑）
M.next = function(st, ev)
  st = st or {}
  ev = ev or {}
  local S = M.STAGE
  local stage = st.stage or S.VOTE
  local votes = st.votes or { coop = 0, pvp = 0 }
  local t = (st.t or 0) + (ev.dt or 0)
  local active = tonumber(st.activePairs) or 4      -- 本局实际有几对（2 人=1 对 … 8 人=4 对）
  if active < 1 then active = 1 elseif active > 4 then active = 4 end
  local players = tonumber(st.players)
  local ready = st.readyPairs or st.ready or { false, false, false, false }
  local out = { stage = stage, mode = st.mode or 0, votes = votes,
    players = st.players or 0, ready = ready,
    activePairs = active, t = t, why = '' }

  local function decideMode()
    -- v1.2：1v1（2 人）可以对抗；3 人与 1 人凑不齐两队 ⇒ 按对抗投票也强制合作，
    -- 并给出 why 供屏上解释（view_lobby 的 modeNote 同口径）。
    local unfit = players and players >= 1
      and (players < M.MIN_PVP_PLAYERS or players == M.FORCED_COOP_ODD)
    if unfit and (votes.pvp or 0) > (votes.coop or 0) then
      return 0, 'players-unfit-forced-coop'
    end
    if votes.pvp > votes.coop then return 1, 'majority-pvp' end
    if votes.coop > votes.pvp then return 0, 'majority-coop' end
    return 0, 'tie-or-empty->coop'          -- N2 零票→合作（v1.4 起平票在调用点先拦成 tie-hold，不再到这里）
  end

  if stage == S.VOTE then
    -- v1.3/v1.4 平票（与服务端图 v1.4 同口径）：双方都有票且相等 ⇒ 不裁决、不推进；
    -- 倒计时到点只把本阶段计时清零（票保留，等玩家改票破平）。0 票仍走 N2（按合作）。
    local tie = (votes.coop or 0) > 0 and (votes.coop or 0) == (votes.pvp or 0)
    if ev.startNow or t >= M.TIME.VOTE then
      if tie then
        out.stage, out.t, out.why = S.VOTE, 0, 'tie-hold'
      else
        out.mode, out.why = decideMode()
        out.stage, out.t = S.SEAT, 0
      end
    end
  elseif stage == S.SEAT then
    -- seatsFilled = 已经"两人齐"的对数（0..activePairs）。**不能写死 4**：
    -- 4 人局只有 2 对，写死 4 会让这一局永远进不了准备阶段（等于卡在大厅）。
    local filled = st.seatsFilled or 0
    if ev.seatsComplete or filled >= active then
      out.stage, out.t = S.READY, 0
      out.why = 'seats-complete'
    elseif t >= M.TIME.SEAT then
      -- v1.1：N3 的服务端兜底 —— 能补就补（有未就座玩家 + 有空槽），补不齐才回投票。
      if st.canAutoFill or ev.autoFill then
        out.stage, out.t = S.READY, 0
        out.why = 'seat-timeout-autofill'
      else
        out.stage, out.t = S.VOTE, 0
        out.why = 'seat-timeout->vote'
      end
    end
  elseif stage == S.READY then
    local allReady, any = true, false
    for i = 1, active do                       -- 只看**本局真实存在**的对
      local r = ready[i]
      if r then any = true else allReady = false end
    end
    if any and allReady then
      out.stage, out.t = S.COUNT, 0
      out.why = 'all-ready'
    elseif ev.forceStart then                       -- N6 房主强制开始
      out.stage, out.t = S.COUNT, 0
      out.why = 'force-start'
    elseif t >= M.TIME.READY then
      out.stage, out.t = S.VOTE, 0
      out.why = 'ready-timeout->vote'               -- N6 60s 回到投票
    end
  elseif stage == S.COUNT then
    if t >= M.TIME.COUNT then
      out.stage, out.t = S.PLAY, 0
      out.why = 'countdown-done'
    end
  elseif stage == S.PLAY then
    -- PLAY = 对局屏准备闸：两屏已出、方块已渲染，等每个玩家在游玩界面按「我准备好了」。
    if ev.allPlayReady or st.allPlayReady then
      out.stage, out.t = S.RUN, 0
      out.why = 'play-ready'
    elseif t >= M.TIME.PLAY then
      out.stage, out.t = S.VOTE, 0
      out.why = 'play-gate-timeout->vote'
    end
  elseif stage == S.RUN then
    if ev.gameOver then
      out.stage, out.t = S.SETTLE, 0
      out.why = 'game-over'
    end
  elseif stage == S.SETTLE then
    -- 回主页 / 再来一局都回**本局大厅投票屏**（设计 §14.5：回大厅而不是单机标题）。
    if ev.again then
      out.stage, out.t = S.VOTE, 0
      out.why = 'rematch'
    elseif ev.back then
      out.stage, out.t = S.VOTE, 0
      out.why = 'back-to-lobby'
    end
  end
  return out
end

-- ===== 逐人就绪 → 对级就绪（服务端与仿真器共用同一份口径）=====
-- readySlots：1..8 槽的逐人就绪 bool；slots：1..8 槽的玩家号。返回 pairReady[1..4]。
M.pairReadyOf = function(readySlots, slots, activePairs)
  local n = tonumber(activePairs) or 4
  if n < 1 then n = 1 elseif n > 4 then n = 4 end
  local out = {}
  for i = 1, 4 do
    local rot = (slots and slots[i * 2 - 1]) or 0
    local act = (slots and slots[i * 2]) or 0
    out[i] = i <= n and rot > 0 and act > 0
      and (readySlots and readySlots[i * 2 - 1] == true)
      and (readySlots and readySlots[i * 2] == true) or false
  end
  return out
end

-- ===== 掉线处置（N5：奇数落单进观战席；离开的人腾出座位）=====
-- slots：8 槽；playerNo 离开 → 清空它所在的槽；返回新 slots（不原地改）
M.leaveSlot = function(slots, playerNo)
  local out = {}
  for i = 1, 8 do
    out[i] = (slots and slots[i] == playerNo) and 0 or (slots and slots[i] or 0)
  end
  return out
end

-- 落单者（奇数人数）→ 观战席：把最后一对的行动手腾出来，返回 { slots, spectator }
-- 口径（N5）：观战者不占对槽；腾出的是**最后一对里玩家号最大的那个槽**。
M.demoteOdd = function(slots, playerNos)
  local out = {}
  for i = 1, 8 do out[i] = (slots and slots[i]) or 0 end
  local n = 0
  for i = 1, #(playerNos or {}) do n = n + 1 end
  if n % 2 == 0 then return out, 0 end
  local target, best = nil, -1
  for i = 8, 1, -1 do
    if out[i] > best then best, target = out[i], i end
  end
  if not target then return out, 0 end
  local who = out[target]
  out[target] = 0
  return out, who
end

return M
