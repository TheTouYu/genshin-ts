--[[==========================================================================
 tests-lua/mp_server_model.lua —— 多人大厅「服务端阶段机」的白盒仿真模型
 ----------------------------------------------------------------------------
 为什么要有它（HANDOFF §1.13 的失职点修复）：
   2026-12-09 真机双人实测不合格，根因是**从没把 N 个客户端串起来跑过全流程**。
   L0/L1/L2 全绿只证明「单客户端 + 单帧」。本模型 + mp_flow_sim_test.lua 把
   「服务端 1Hz 阶段机 + N 个客户端控制器 + 假传输」放进一个 lua5.3 进程里跑，
   用**同一个 scr_lobby 真代码**驱动客户端，全流程断言。

 它与 examples/tetris-lobby/src/graph.ts 的关系：
   · 本文件是**可执行规格**（白盒）：规则/边界/为什么这么写都在这里；
   · graph.ts 是它的节点图转录（DSL 不能 require lua）；两边改动必须同轮，
     任何一边单独改 = 两套口径（项目已经踩过四次）。
   · 位打包不在这里重写：全部走 core_seatwire.M.packState/packSeat（唯一真源）。

 语义版本（spec.mode）：
   'v1'  = 2026-12-09 真机跑的旧口径（用于**复现** P1/P3，先证明仿真器有判定力）
   'v11' = T14 口径（逐人就绪 / SEAT 超时自动补齐 / PLAY=准备闸 / <4 人强制合作）
   'v12' = 2026-12-09 用户裁决后的 1v1 口径（**规格与 v11 同一份实现，差异只是下面几条**）：
     ① 2 人投对抗 = mode=1 + activePairs=2：每个玩家认领一个「solo 对」（对=队），
        同一玩家号写进该对两个槽；ready/PLAY_READY 同时翻该对两位 ⇒ recompute 公式不变。
     ② 3 人（和 1 人）仍强制合作；>=4 人保持 v11 旧规则。
     ③ mode=1 且 activePairs=2 时 claim 的 arg 1..4 按 team=(arg-1)//2 双填两槽。
     ④ v1.3（2026-12-10 用户裁决「1v1 根本不需要玩家选位置」）：进 SEAT 后**每拍**直接
        把未就座玩家填进空的 solo 对，不再等 CLAIM/30s 超时；合作/>=4 人仍只在超时兜底。
        服务端图同口径 = graph.ts SEAT 分支自动补齐条件「left<=1 或 (mode==1 且 activePairs==2)」。
     ⑤ v1.3 多人投票回大厅（KIND_LEAVE=10）：PLAY/COUNT/RUN 阶段任一玩家可发起；第一位同意者写
        图变量 leaveReq 低 4 位，并向其他玩家中继 tetris_mp_msg kind=22（from=发起者）；第二位
        **不同**玩家同意 ⇒ stage=VOTE，并清空 mode/票数/座位/就绪/leaveReq；同一人重复按无效。
        服务端图同口径 = graph.ts KIND_LEAVE 分支（'lobby-leave-req' / 'lobby->vote-leave'）。
     ⑥ v1.4 平票不自动开局（2026-12-10 真机反馈 bug ①）：coopVotes==pvpVotes 且票和>0 时
        VOTE **不推进**（倒计时照走）；走到 TIME.VOTE 只把 stageT 归零、secondsLeft 回
        TIME.VOTE 并 bump（'vote-tie-wait' 事件），票一律保留、允许改票（S.votes 覆盖）；
        S.secondsLeft 与 stageT 一旦判平就不再裁决，票不再相等后按原规则裁决。0 票→合作、
        只有一方投票→到点按那一方，两条不变。graph.ts 同口径 = VOTE 分支的 tie doubleBranch。
     ⑦ v1.4 全员 ACK 才开投票倒计时（真机反馈 bug ②：移动端载入 20~40s 超过 20s 投票窗口）：
        S.ack(no) 置 ackMask 第 (no-1) 位（幂等：已置位不 bump）；每拍由在场玩家重算 pmask。
        门闩 = (ackMask & pmask)==pmask 且人数>=2；等 ACK 时 secondsLeft 保持 TIME.VOTE、
        waitT 累加（第 1 拍 'wait-ack' 事件）；waitT 到 60 兜底 ackMask=pmask + 'ack-timeout'
        并同拍继续裁决。单人房（人数<2）不倒计时、不计 waitT（等第二人）。
     ⑧ v1.4 未开局（VOTE..PLAY）前新人进场 ⇒ 整局重置回 VOTE：票/座位/就绪/leaveReq/ackMask/
        waitT 全清，secondsLeft=TIME.VOTE，'vote-newcomer' 事件；每拍末尾 lastPlayers=n。
        lastPlayers==0 表示还没有上一拍快照（会话首拍）⇒ 不判新人，避免把开局前已投的票清掉。

 v1 与 v11 的差异（每条都对应一个真机问题编号）：
   P1a 身份：v1 只用客户端自报 seat 反查实体（tetris_seat 由结算图每 10s 才盖一次
       ⇒ 早期动作 'lobby-action-nobody' 被整条丢弃）；v11 用信号来源实体当主身份。
   P1b 座位超时：v1 30s 没坐齐就回 VOTE（座位保留 ⇒ 同一个人一直占着槽、另一个永远抢不到
       ⇒ 无限「投票↔选座」循环）；v11 超时**自动补齐**（N3 服务端兜底）再进 READY。
   P3 准备：v1 按「对」置一个就绪位（一对任一人按了就整对算准备 ⇒ 2 人局一人准备就开局）；
       v11 按**人**（逐槽位），一对两人都确认才算该对就绪。
   另：v11 少于 4 人投票对抗结果 → 强制合作（why='players<4-forced-coop'）；
       PLAY(5) 改成对局屏准备闸，全员 playReady 才 RUN(6)；SETTLE(7) 后 again/back 回 VOTE。

 契约：Lua 5.3；纯逻辑；不 print；不 require 任何 tetris 模块（seatwire 由调用方注入）。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.4-server-model'

-- 阶段码（与 core_seatwire.M.STAGE 同值）
local ST = { VOTE = 1, SEAT = 2, READY = 3, COUNT = 4, PLAY = 5, RUN = 6, SETTLE = 7 }
M.STAGE = ST

-- 动作 kind（与 examples/tetris-lobby/src/graph.ts 同值；scr_lobby.M.KIND 是客户端侧子集，
-- v1.3 的 LEAVE=10 客户端表尚未接 ⇒ 本模型按 graph.ts 口径建模）
-- 注意：本局结束在真图走中继信号 tetris_mp_msg kind=20（MP_KIND_SETTLE），不是大厅动作 kind；
-- 模型侧只暴露 S.setGameOver，v1.3 前那个 kind=10=GAME_OVER 的旧口径已删（10 现在是 LEAVE）。
local K = { VOTE = 1, CLAIM = 2, READY = 3, PLAY_READY = 4, FORCE = 5, AGAIN = 6, BACK = 7,
  ACK = 9, LEAVE = 10, LEAVE_REJECT = 11, LEAVE_CANCEL = 12 }
M.KIND = K

local function clamp(v, lo, hi)
  if v < lo then return lo elseif v > hi then return hi end
  return v
end

-- spec = {
--   mode = 'v1' | 'v11',
--   seatwire = core_seatwire（必须注入）,
--   players = { 引擎玩家号… }（初始在场；后续用 addPlayer/removePlayer）,
--   maxPairs = 4|1（v11 本机只支持 1 对；缺省 v1=4 / v11=1）,
--   seatKnownAfter = 秒（只对 v1 身份有意义：tetris_seat 何时才盖上；缺省 13）,
--   log = function(str) end,
-- }
M.new = function(spec)
  spec = spec or {}
  local W = assert(spec.seatwire, 'mp_server_model: 需要 spec.seatwire')
  local SM = spec.mode or 'v11'
  local isV1 = (SM == 'v1')
  local log = spec.log or function() end
  local maxPairs = spec.maxPairs or (isV1 and 4) or 1
  local seatKnownAfter = spec.seatKnownAfter or 13

  local S = {}
  S.mode = SM
  S.t = 0               -- 服务端时间（秒）
  S.stage = ST.VOTE
  S.modeVal = 0         -- 投票裁决结果 0 coop 1 pvp
  S.secondsLeft = W.TIME.VOTE
  S.stageT = 0
  S.version = 1
  S.seats = { 0, 0, 0, 0, 0, 0, 0, 0 }         -- 槽 1..8 = 玩家号（0=空）
  S.ready = { false, false, false, false, false, false, false, false }   -- v11 逐槽就绪
  S.playReady = { false, false, false, false, false, false, false, false }
  S.votes = {}                                  -- 玩家号 → 0/1
  S.voters = 0
  S.votedCount = 0
  S.players = {}                                -- 顺序表：引擎玩家号（在场）
  S.knownSeat = {}                              -- 客户端侧"知不知道自己是谁"（v1 复现用）
  S.gameOver = false
  S.againReq, S.againCount, S.backReq = 0, 0, false
  S.leaveReq = 0                 -- v2.3 回大厅投票=同意位图：第 (玩家号-1) 位 = 该玩家已同意（16 位）
  S.leaveRej = 0                 -- v2.3 回大厅投票=拒绝位图（少数服从多数：拒绝过半 ⇒ 请求作废）
  S.leaveCount = 0               -- 每拍数出的同意人数
  S.leaveRejCount = 0            -- 每拍数出的拒绝人数
  S.ackMask = 0                  -- v1.4 载入回执位图：第 (玩家号-1) 位 = 该玩家客户端已载入完成
  S.pmask = 0                    -- v1.4 本拍在场玩家位图（S.tick 每拍重算）
  S.waitT = 0                    -- v1.4 等全员 ACK 的拍数（1..60，到 60 兜底放行）
  S.lastPlayers = 0              -- v1.4 上一拍人数快照（0=还没有快照，首拍不判新人）
  S.mpOut = {}                   -- 中继通道模型：{t,to,from,seq,kind}（见 relayMp）
  S.stats = { nobody = 0, busy = 0, ignored = 0, ack = 0, seatTimeouts = 0,
    claimOk = 0, readyOn = 0, readyOff = 0, playReadyOn = 0, autofill = 0,
    leaveReqSent = 0, leaveAgreed = 0, leaveIgnored = 0,
    ackPlayer = 0, ackTimeout = 0, tieWait = 0, newcomerResets = 0 }
  S.events = {}                                 -- 阶段迁移等（{t, kind, why}）

  local function bump()
    S.version = (S.version + 1) % 32
  end
  local function ev(kind, why)
    S.events[#S.events + 1] = { t = S.t, kind = kind, why = why or '', stage = S.stage }
    log(string.format('lobby->%s%s', kind, why ~= '' and (' why=' .. why) or ''))
  end

  function S.addPlayer(id)
    for i = 1, #S.players do if S.players[i] == id then return end end
    S.players[#S.players + 1] = id
    table.sort(S.players)
  end
  function S.removePlayer(id)
    for i = #S.players, 1, -1 do
      if S.players[i] == id then table.remove(S.players, i) end
    end
    S.votes[id] = nil
  end
  function S.isOnField(id)
    for i = 1, #S.players do if S.players[i] == id then return true end end
    return false
  end
  function S.playerCount() return #S.players end
  function S.activePairs()
    local n = #S.players
    -- v1.2：1v1（mode=1 且 2 人）= 2 个 solo 对（对=队）；其余沿用 clamp(floor(n/2),1,maxPairs)。
    -- 注意：VOTE 阶段 modeVal 还是 0 ⇒ 公式走旧分支；VOTE→SEAT 迁移后 modeVal=1，下一拍起为 2。
    if not isV1 and S.modeVal == 1 and n == 2 then return 2 end
    return clamp(math.floor(n / 2), 1, maxPairs)
  end
  function S.slotOf(id)
    for i = 1, 8 do if S.seats[i] == id then return i end end
    return nil
  end
  function S.seatKnown(id)
    if not isV1 then return true end
    return S.t >= seatKnownAfter and S.knownSeat[id] ~= false
  end
  -- 客户端可用 false 显式表达"我还不知道我是谁"（复现真机早期 seat 读不到）
  function S.setSeatKnown(id, v) S.knownSeat[id] = v and true or false end
  function S.slotReady(i) return S.ready[i] == true end

  local function fullPairs()
    local n = 0
    for i = 1, 4 do
      if S.seats[i * 2 - 1] > 0 and S.seats[i * 2] > 0 then n = n + 1 end
    end
    return n
  end
  S.fullPairs = fullPairs

  local function pairReadyArr()
    if isV1 then
      -- v1：按对 bit（任一人按了就置位；这里用"该对已置位"近似）
      local out = {}
      for i = 1, 4 do out[i] = S.ready[i * 2 - 1] or S.ready[i * 2] or false end
      return out
    end
    return W.pairReadyOf(S.ready, S.seats, S.activePairs())
  end
  S.pairReady = pairReadyArr

  local function cleanAbsent()
    local changed = false
    for i = 1, 8 do
      local id = S.seats[i]
      if id > 0 and not S.isOnField(id) then
        S.seats[i] = 0
        S.ready[i] = false
        S.playReady[i] = false
        changed = true
      elseif id == 0 and (S.ready[i] or S.playReady[i]) then
        S.ready[i] = false
        S.playReady[i] = false
        changed = true
      end
    end
    -- 掉线者的票也要清
    for id, _ in pairs(S.votes) do
      if not S.isOnField(id) then S.votes[id] = nil changed = true end
    end
    if changed then bump() end
  end

  local function recountVotes()
    local coop, pvp, n = 0, 0, 0
    for id, v in pairs(S.votes) do
      if S.isOnField(id) then
        n = n + 1
        if v == 0 then coop = coop + 1 else pvp = pvp + 1 end
      end
    end
    S.votedCount = n
    S.coopVotes, S.pvpVotes = coop, pvp
  end

  -- 自动补齐：把未就座玩家填进本局空槽（槽号升序、玩家号升序）
  -- v1.2 1v1 solo 对：一个空对（两槽都空）填同一名玩家；合作/旧对抗仍逐槽填。
  local function autoFill()
    local active = S.activePairs()
    local unseated = {}
    for i = 1, #S.players do
      if not S.slotOf(S.players[i]) then unseated[#unseated + 1] = S.players[i] end
    end
    local filled = 0
    if S.modeVal == 1 and active == 2 then
      for k = 1, #unseated do
        local pid = unseated[k]
        local placed = false
        for i = 0, active - 1 do
          local base = i * 2 + 1
          if S.seats[base] == 0 and S.seats[base + 1] == 0 then
            S.seats[base], S.seats[base + 1] = pid, pid
            placed = true
            break
          end
        end
        if placed then filled = filled + 1 else break end
      end
    else
      local free = {}
      for i = 1, active * 2 do
        if S.seats[i] == 0 then free[#free + 1] = i end
      end
      for k = 1, math.min(#unseated, #free) do
        S.seats[free[k]] = unseated[k]
        filled = filled + 1
      end
    end
    if filled > 0 then
      S.stats.autofill = S.stats.autofill + filled
      bump()
    end
    return filled > 0
  end
  S.autoFill = autoFill

  local function canAutoFill()
    local active = S.activePairs()
    local seated, free = 0, 0
    for i = 1, active * 2 do
      if S.seats[i] > 0 then seated = seated + 1 else free = free + 1 end
    end
    local unseated = #S.players - seated
    return unseated > 0 and free > 0
  end

  local function enter(stage, why)
    local prev = S.stage
    S.stage = stage
    S.stageT = 0
    S.secondsLeft = W.TIME[({ [ST.VOTE] = 'VOTE', [ST.SEAT] = 'SEAT',
      [ST.READY] = 'READY', [ST.COUNT] = 'COUNT', [ST.PLAY] = 'PLAY' })[stage] or 'VOTE'] or 0
    if stage == ST.RUN or stage == ST.SETTLE then S.secondsLeft = 0 end
    if stage == ST.SETTLE then S.againReq, S.againCount = 0, 0 end
    -- v1.3 leaveReq 生命周期（与 graph.ts 同：boot/进 RUN/leave-agreed/again-back 四处清零）
    if stage == ST.RUN then S.leaveReq = 0 end
    if stage == ST.SEAT then
      -- 进座位阶段：清准备/对局闸状态（座位保留，见 HANDOFF：座位跨轮保留是现状）
      for i = 1, 8 do S.ready[i] = false S.playReady[i] = false end
    end
    if stage == ST.PLAY then
      for i = 1, 8 do
        S.ready[i] = false
        S.playReady[i] = false
      end
    end
    if stage == ST.VOTE then
      S.votes = {}
      S.votedCount, S.voters = 0, 0
      S.coopVotes, S.pvpVotes = 0, 0
      S.gameOver = false
      S.againReq, S.againCount, S.backReq = 0, 0, false
      -- 结算后回大厅 = 下一局重排座位（设计 §14.5）；SEAT 超时回投票则保留座位（方便重试）
      if prev == ST.SETTLE then
        for i = 1, 8 do S.seats[i] = 0 S.ready[i] = false S.playReady[i] = false end
        S.leaveReq = 0
      end
    end
    bump()
    ev('stage-' .. tostring(stage), why)
  end
  S.enter = enter

  -- v1.4：未开局（VOTE..PLAY）前新人进场 ⇒ 整局重置回 VOTE（graph.ts 'lobby->vote-newcomer' 同口径）。
  -- 注意与 leave-agreed 的差别：这里**不清 mode**（graph.ts 的重置清单里没有 mode），
  -- 票/座位/就绪/leaveReq/ackMask/waitT 全清；voteMap 在模型里就是 S.votes 表。
  local function newcomerReset()
    for i = 1, 8 do S.seats[i] = 0 S.ready[i] = false S.playReady[i] = false end
    S.leaveReq = 0
    S.ackMask = 0
    S.waitT = 0
    S.votes = {}
    S.coopVotes, S.pvpVotes, S.votedCount, S.voters = 0, 0, 0, 0
    S.stats.newcomerResets = S.stats.newcomerResets + 1
    enter(ST.VOTE, 'vote-newcomer')   -- enter 负责 stage/倒计时/版本/事件（并再清一次票数）
  end

  -- ===== 每拍（1Hz）：人数/座位/投票人集合/阶段机 =====
  local function timeLimitOf(stage)
    local key = ({ [ST.VOTE] = 'VOTE', [ST.SEAT] = 'SEAT', [ST.READY] = 'READY',
      [ST.COUNT] = 'COUNT', [ST.PLAY] = 'PLAY' })[stage]
    return key and W.TIME[key] or 0
  end

  function S.tick(dt)
    dt = tonumber(dt) or 1
    S.t = S.t + dt
    S.stageT = S.stageT + dt
    -- ===== v1.4 每拍：在场玩家掩码 + 新人进场检查（graph.ts tick 同序：人数/掩码 → 新人 → 清理）=====
    local n = #S.players
    local pmask = 0
    for i = 1, n do
      local pid = S.players[i]
      if pid >= 1 and pid <= 16 then pmask = pmask + 2 ^ (pid - 1) end
    end
    S.pmask = pmask
    -- lastPlayers==0 = 还没有上一拍快照（会话首拍）⇒ 不判新人（否则会把开局前已投的票清掉）
    if (not isV1) and S.lastPlayers > 0 and n > S.lastPlayers
        and S.stage >= ST.VOTE and S.stage <= ST.PLAY then
      newcomerReset()
    end
    S.lastPlayers = n
    cleanAbsent()
    recountVotes()
    -- v2.4 重开计票范围暂按所有在场玩家（包含 spectator），与 players 字段一致。
    S.againCount = 0
    if S.stage == ST.SETTLE and S.againReq ~= 0 then
      for i = 1, n do
        local b = 2 ^ (S.players[i] - 1)
        if math.floor(S.againReq / b) % 2 == 1 then S.againCount = S.againCount + 1 end
      end
      if n > 0 and S.againCount == n then
        S.againReq = 0
        S.leaveCount = 0
        enter(ST.PLAY, 'rematch-agreed')
        return
      end
    end
    -- v2.3 回大厅投票：同意/拒绝各数在场玩家，**过半**判据（同意*2>n 通过 / 拒绝*2>n 作废）。
    S.leaveCount, S.leaveRejCount = 0, 0
    if S.leaveReq ~= 0 or S.leaveRej ~= 0 then
      for i = 1, n do
        local b = 2 ^ (S.players[i] - 1)
        if math.floor(S.leaveReq / b) % 2 == 1 then S.leaveCount = S.leaveCount + 1 end
        if math.floor(S.leaveRej / b) % 2 == 1 then S.leaveRejCount = S.leaveRejCount + 1 end
      end
      local canLeaveStage = S.stage == ST.PLAY or S.stage == ST.COUNT or S.stage == ST.RUN
        or S.stage == ST.SETTLE
      if canLeaveStage and n >= 2 and S.leaveCount * 2 > n then
        S.modeVal = 0
        for i = 1, 8 do
          S.seats[i] = 0
          S.ready[i] = false
          S.playReady[i] = false
        end
        S.leaveReq, S.leaveRej = 0, 0
        S.leaveCount, S.leaveRejCount = 0, 0
        S.stats.leaveAgreed = S.stats.leaveAgreed + 1
        ev('vote-leave', 'n=' .. n)
        enter(ST.VOTE, 'vote-leave')
        return
      end
      if canLeaveStage and n >= 2 and S.leaveRejCount * 2 > n then
        S.leaveReq, S.leaveRej = 0, 0
        S.leaveCount, S.leaveRejCount = 0, 0
        S.stats.leaveRejected = (S.stats.leaveRejected or 0) + 1
        bump()
        ev('leave-rejected', 'n=' .. n)
      end
    end
    local active = S.activePairs()

    -- v1.3（2026-12-10 用户裁决）：2 人 1v1 每人各控一块盘，**不需要玩家选座** ——
    -- 进 SEAT 后每拍把未就座玩家填进空的 solo 对（同一玩家双填该对两槽），填满后
    -- 下一行 W.next 的 seatsFilled>=active 自然迁移到 READY。合作/>=4 人分支不变。
    -- 与服务端图 graph.ts 同一触发条件：left<=1 或 (mode==1 且 activePairs==2)。
    if (not isV1) and S.stage == ST.SEAT and S.modeVal == 1 and active == 2 then
      if fullPairs() < active then autoFill() end
    end

    -- VOTE 投票人集合：第一票落下前跟随实时人数；落下即冻结（T13 口径）
    if S.stage == ST.VOTE then
      if S.votedCount == 0 then
        if S.voters < n then S.voters = n end
      elseif S.voters == 0 then
        -- 防御：若第一拍之前就有票落下（仿真里客户端可能先于首个 tick 动作），
        -- 投票人集合按"实时人数"补上，否则 allVoted 永远为假、VOTE 会白等满 20s。
        S.voters = math.max(n, S.votedCount)
      end
    end

    -- ===== v1.4 VOTE：全员 ACK 门闩 + 平票不裁决（graph.ts VOTE 分支同口径）=====
    -- 门闩 = ackMask 覆盖本拍在场玩家 pmask，且人数>=2。单人房（<2）不倒计时、不计 waitT，
    -- 等第二人（第二人进场由上面的 newcomerReset 清 ackMask/waitT，等其 ACK 再开）。
    if (not isV1) and S.stage == ST.VOTE then
      local allAcked = (S.ackMask & S.pmask) == S.pmask     -- Lua 5.3 位运算
      if n < 2 then
        S.stageT = 0
        S.secondsLeft = W.TIME.VOTE
        return
      elseif not allAcked then
        if S.waitT < 60 then
          S.waitT = S.waitT + 1
          S.stageT = 0
          S.secondsLeft = W.TIME.VOTE
          if S.waitT == 1 then ev('wait-ack', '') end      -- 只第 1 拍打点，别每拍刷
          return
        end
        -- 60 拍仍未齐：视为到齐（防一端永不 ACK 把大厅卡死），同拍继续正常裁决
        S.ackMask = S.pmask
        S.stats.ackTimeout = S.stats.ackTimeout + 1
        ev('ack-timeout', '')
      else
        S.waitT = 0
      end
      -- 平票：票数相等且有人投过 ⇒ 不裁决（倒计时照走；到点只重计倒计时，票不动）
      if S.coopVotes == S.pvpVotes and (S.coopVotes + S.pvpVotes) > 0 then
        if S.stageT >= W.TIME.VOTE then
          S.stageT = 0
          S.secondsLeft = W.TIME.VOTE
          S.stats.tieWait = S.stats.tieWait + 1
          bump()
          ev('vote-tie-wait', '')
        else
          S.secondsLeft = math.max(0, W.TIME.VOTE - S.stageT)
        end
        return
      end
    end

    local limit = timeLimitOf(S.stage)
    S.secondsLeft = math.max(0, limit - S.stageT)

    local allVoted = (S.stage == ST.VOTE) and (S.voters > 0 and S.votedCount >= S.voters)
    local playAllReady = false
    if S.stage == ST.PLAY then
      local seated = 0
      playAllReady = true
      for i = 1, active * 2 do
        if S.seats[i] > 0 then
          seated = seated + 1
          if not S.playReady[i] then playAllReady = false end
        end
      end
      if seated ~= active * 2 or seated == 0 then playAllReady = false end
    end

    local st = {
      stage = S.stage, mode = S.modeVal,
      votes = { coop = S.coopVotes, pvp = S.pvpVotes },
      players = n, ready = pairReadyArr(), activePairs = active,
      seatsFilled = fullPairs(),
      t = allVoted and W.TIME.VOTE or S.stageT,
      -- v1 语义没有服务端补齐（真机那版就是超时回投票）；只有 v11 才补
      canAutoFill = (not isV1) and canAutoFill() or false,
      allPlayReady = playAllReady,
    }
    local nev = W.next(st, { dt = 0, gameOver = S.gameOver,
      again = false, back = S.backReq })
    if nev.stage ~= S.stage then
      local why = nev.why or ''
      if S.stage == ST.VOTE and nev.stage == ST.SEAT then
        S.modeVal = nev.mode
        -- 1v1 使用两个独立 solo 对，不能沿用合作局已经占满的第一对。
        -- 真图在裁决同拍清槽，模型也要保持同一时序，才能覆盖残留座位回退。
        if S.modeVal == 1 and #S.players == 2 then
          for i = 1, 8 do S.seats[i] = 0 S.ready[i] = false S.playReady[i] = false end
        end
      end
      if S.stage == ST.SEAT and nev.stage == ST.READY and why == 'seat-timeout-autofill' then
        local filled = autoFill()
        S.stats.seatTimeouts = S.stats.seatTimeouts + 1
        if not filled then why = 'seat-timeout->vote' end
      end
      if S.stage == ST.SEAT and nev.stage == ST.VOTE then
        S.stats.seatTimeouts = S.stats.seatTimeouts + 1
      end
      enter(nev.stage, why)
    end
  end

  -- ===== 中继通道模型（graph.ts 的 sendSignalToClientScript('tetris_mp_msg', …)）=====
  -- 模型不模拟客户端消费，只记录"服务端会发给谁、发什么"：S.mpOut = {t,to,from,seq,kind}。
  -- 这样测试能断言「B 侧真的收到 leave-req（kind=22、from=发起者）」，而不是只看服务端自己记了一笔。
  local function relayMp(from, kind, seq)
    for i = 1, #S.players do
      local pid = S.players[i]
      if pid ~= from then
        S.mpOut[#S.mpOut + 1] = { t = S.t, to = pid, from = from, seq = seq or 0, kind = kind }
      end
    end
  end

  -- ===== v1.4 载入回执（ACK）=====
  -- 与 graph.ts KIND_ACK 分支同口径：阶段 VOTE..COUNT 内、身份合法才置位；**幂等**——
  -- 已置位不再 bump（否则「版本变化→ACK→bump→版本变化」会形成 ACK 风暴）。
  -- S.ack(no) 是测试/客户端模型的显式入口；真实链路仍走 S.send(sender, seat, K.ACK, arg)。
  local function ackBy(pid)
    if S.stage < ST.VOTE or S.stage > ST.COUNT then return false end
    if not pid or pid < 1 or pid > 16 or not S.isOnField(pid) then return false end
    local bit = 2 ^ (pid - 1)
    if math.floor(S.ackMask / bit) % 2 == 1 then return true end   -- 已置位：成功但不 bump
    S.ackMask = S.ackMask + bit
    S.stats.ackPlayer = S.stats.ackPlayer + 1
    bump()
    ev('ack-player', 'who=' .. pid)
    return true
  end
  function S.ack(pid) return ackBy(pid) end

  -- ===== 动作入口 =====
  -- sender = 真实发送者（传输层知道；v11 主身份）；seatSent = 客户端自报（v1 唯一身份；v11 兜底）
  function S.send(sender, seatSent, kind, arg)
    kind = tonumber(kind) or 0
    arg = tonumber(arg) or 0
    local who
    if isV1 then
      -- v1：只信自报 seat，且用"引擎玩家号 == 参数"反查
      if not seatSent or seatSent <= 0 or not S.isOnField(seatSent) then
        S.stats.nobody = S.stats.nobody + 1
        ev('action-nobody', 'seat=' .. tostring(seatSent))
        return false
      end
      who = seatSent
    else
      -- v11：信号来源实体优先；解析不出才退回自报 seat（3 参里那个）
      if sender and S.isOnField(sender) then
        who = sender
      elseif seatSent and seatSent > 0 and S.isOnField(seatSent) then
        who = seatSent
        ev('action-fallback-seat', tostring(seatSent))
      else
        S.stats.nobody = S.stats.nobody + 1
        -- v1.4：ACK 是载入完成回执，身份没解析出来时单独记（graph.ts 'lobby-ack-nobody'）
        if kind == K.ACK then ev('ack-nobody', 'seat=' .. tostring(seatSent))
        else ev('action-nobody', 'seat=' .. tostring(seatSent)) end
        return false
      end
    end

    if kind == K.ACK then
      S.stats.ack = S.stats.ack + 1
      -- v1.4：载入完成回执置位（幂等；阶段 VOTE..COUNT 之外不置位，与 graph.ts 同口径）；
      -- 模型 'v1' 模式是旧图复现，不接 ACK 门闩。
      if not isV1 then ackBy(who) end
      return true
    end

    if kind == K.VOTE then
      if S.stage ~= ST.VOTE then ev('vote-ignored', 'stage=' .. S.stage) return false end
      if arg ~= 0 and arg ~= 1 then ev('vote-ignored', 'arg=' .. arg) return false end
      local old = S.votes[who]
      if old ~= nil then
        -- 改票：先清旧票（recount 每拍重算，不用手工减）
      end
      S.votes[who] = arg
      recountVotes()
      bump()
      ev('vote', 'arg=' .. arg)
      return true
    end

    if kind == K.CLAIM then
      if S.stage ~= ST.SEAT then ev('claim-ignored', 'stage=' .. S.stage) return false end
      local active = S.activePairs()
      if arg < 1 or arg > active * 2 then ev('claim-ignored', 'arg=' .. arg) return false end
      local solo = (not isV1) and S.modeVal == 1 and active == 2
      if solo then
        -- v1.2 1v1：arg 1..4 = 槽号，team = (arg-1)//2（0=蓝/对1，1=红/对2）；
        -- 把同一玩家双填进该对两个槽（solo 对）。两槽都空 + 玩家未在座才可认领。
        local base = ((arg - 1) // 2) * 2 + 1
        if S.seats[base] > 0 or S.seats[base + 1] > 0 then
          S.stats.busy = S.stats.busy + 1
          ev('claim-busy', 'pair=' .. ((arg - 1) // 2))
          return false
        end
        if S.slotOf(who) then
          S.stats.busy = S.stats.busy + 1
          ev('claim-busy', 'dup who=' .. who)
          return false
        end
        S.seats[base], S.seats[base + 1] = who, who
        S.ready[base], S.ready[base + 1] = false, false
        S.stats.claimOk = S.stats.claimOk + 1
        bump()
        ev('claim', 'solo pair=' .. ((arg - 1) // 2) .. ' who=' .. who)
        return true
      end
      if S.seats[arg] > 0 then
        S.stats.busy = S.stats.busy + 1
        ev('claim-busy', 'slot=' .. arg)
        return false
      end
      if S.slotOf(who) then
        S.stats.busy = S.stats.busy + 1
        ev('claim-busy', 'dup who=' .. who)
        return false
      end
      S.seats[arg] = who
      S.ready[arg] = false
      S.stats.claimOk = S.stats.claimOk + 1
      bump()
      ev('claim', 'slot=' .. arg .. ' who=' .. who)
      return true
    end

    if kind == K.READY then
      if S.stage ~= ST.READY then ev('ready-ignored', 'stage=' .. S.stage) return false end
      if isV1 then
        -- v1：按对置位（任一人可按；arg = 对号）
        if arg < 1 or arg > S.activePairs() then
          ev('ready-ignored', 'arg=' .. arg)
          return false
        end
        local a, b = (arg - 1) * 2 + 1, (arg - 1) * 2 + 2
        local on = not (S.ready[a] or S.ready[b])
        S.ready[a], S.ready[b] = on, on
        if on then S.stats.readyOn = S.stats.readyOn + 1
        else S.stats.readyOff = S.stats.readyOff + 1 end
        bump()
        ev(on and 'ready-on' or 'ready-off', 'pair=' .. arg)
        return true
      end
      -- v11：逐人（只改自己那个槽）；v1.2 1v1 solo 对：同一玩家占一对两槽 ⇒ 两位同翻
      local slot = S.slotOf(who)
      if not slot or slot > S.activePairs() * 2 then
        ev('ready-ignored', 'not-seated who=' .. who)
        return false
      end
      local solo = S.modeVal == 1 and S.activePairs() == 2
      local on = not S.ready[slot]
      if solo then
        local base = ((slot - 1) // 2) * 2 + 1
        S.ready[base], S.ready[base + 1] = on, on
      else
        S.ready[slot] = on
      end
      if on then S.stats.readyOn = S.stats.readyOn + 1
      else S.stats.readyOff = S.stats.readyOff + 1 end
      bump()
      ev(on and 'ready-on' or 'ready-off', 'slot=' .. slot)
      return true
    end

    if kind == K.PLAY_READY then
      if not isV1 then
        if S.stage ~= ST.PLAY then ev('playready-ignored', 'stage=' .. S.stage) return false end
        local slot = S.slotOf(who)
        if not slot or slot > S.activePairs() * 2 then
          ev('playready-ignored', 'not-seated')
          return false
        end
        local solo = S.modeVal == 1 and S.activePairs() == 2
        local on = not S.playReady[slot]
        if solo then
          local base = ((slot - 1) // 2) * 2 + 1
          S.playReady[base], S.playReady[base + 1] = on, on
        else
          S.playReady[slot] = on
        end
        if on then S.stats.playReadyOn = S.stats.playReadyOn + 1 end
        bump()
        ev(on and 'playready-on' or 'playready-off', 'slot=' .. slot)
        return true
      end
      return false
    end

    -- ---- 多人回大厅投票（v2.3）：同意/拒绝两个 16 位位图 + 过半判据 ----
    -- 用户 2026-12-10：「看到同意和拒绝的实时人数，超过半数认为同意。少数服从多数。」
    --   · LEAVE(10) 同意：置同意位（两个位图都空时这一票=发起，中继 kind=22）；可换票
    --   · LEAVE_REJECT(11) 拒绝：置拒绝位（可换票）
    --   · LEAVE_CANCEL(12) 撤回：清两个位图
    -- 过半判据在 S.tick（同意*2>n ⇒ 回 VOTE；拒绝*2>n ⇒ 请求作废）。
    local function canLeaveStageNow()
      return S.stage == ST.PLAY or S.stage == ST.COUNT or S.stage == ST.RUN
        or S.stage == ST.SETTLE
    end
    local function bitOf(pid) return 2 ^ (pid - 1) end
    local function hasBit(map, pid) return math.floor(map / bitOf(pid)) % 2 == 1 end
    if kind == K.AGAIN then
      if S.stage ~= ST.SETTLE or who < 1 or who > 16
          or S.leaveReq ~= 0 or S.leaveRej ~= 0 then
        ev('again-ignored', 'stage=' .. S.stage .. ' who=' .. who)
        return false
      end
      local b = bitOf(who)
      if hasBit(S.againReq, who) then
        ev('again-duplicate', 'who=' .. who)
        return true
      end
      S.againReq = S.againReq + b
      bump()
      ev('again-consent', 'who=' .. who)
      return true
    end
    if kind == K.LEAVE then
      if not canLeaveStageNow() or who < 1 or who > 16 or S.againReq ~= 0 then
        S.stats.leaveIgnored = S.stats.leaveIgnored + 1
        ev('leave-ignored', 'stage=' .. S.stage .. ' who=' .. who)
        return false
      end
      if hasBit(S.leaveReq, who) then
        S.stats.leaveIgnored = S.stats.leaveIgnored + 1
        ev('leave-ignored', 'already who=' .. who)
        return false
      end
      local isFirst = (S.leaveReq == 0 and S.leaveRej == 0)
      if hasBit(S.leaveRej, who) then S.leaveRej = S.leaveRej - bitOf(who) end   -- 换票
      S.leaveReq = S.leaveReq + bitOf(who)
      if isFirst then
        S.stats.leaveReqSent = S.stats.leaveReqSent + 1
        ev('leave-req', 'who=' .. who)
        relayMp(who, 22)
      else
        ev('leave-agree', 'who=' .. who)
      end
      return true
    end
    if kind == K.LEAVE_REJECT then
      if not canLeaveStageNow() or who < 1 or who > 16 or S.againReq ~= 0 then
        S.stats.leaveIgnored = S.stats.leaveIgnored + 1
        ev('leave-ignored', 'stage=' .. S.stage .. ' who=' .. who)
        return false
      end
      if S.leaveReq == 0 and S.leaveRej == 0 then
        ev('leave-reject-none', 'who=' .. who)      -- 没人发起时拒绝无意义
        return false
      end
      if hasBit(S.leaveRej, who) then
        S.stats.leaveIgnored = S.stats.leaveIgnored + 1
        ev('leave-ignored', 'already-reject who=' .. who)
        return false
      end
      if hasBit(S.leaveReq, who) then S.leaveReq = S.leaveReq - bitOf(who) end   -- 换票
      S.leaveRej = S.leaveRej + bitOf(who)
      ev('leave-reject', 'who=' .. who)
      return true
    end

    -- ---- 撤回回大厅请求（v2.3，KIND_LEAVE_CANCEL=12）：清两个位图 ----
    if kind == K.LEAVE_CANCEL then
      if S.againReq ~= 0 then
        S.againReq, S.againCount = 0, 0
        bump()
        ev('again-cancel', 'who=' .. who)
        return true
      end
      if S.leaveReq ~= 0 or S.leaveRej ~= 0 then
        S.leaveReq, S.leaveRej = 0, 0
        S.stats.leaveCancel = (S.stats.leaveCancel or 0) + 1
        ev('leave-cancel', 'who=' .. who)
        return true
      end
      ev('leave-cancel-none', 'who=' .. who)
      return false
    end

    if kind == K.FORCE then
      if S.stage == ST.READY then
        -- 强制开始：直接进 COUNT（v1/v11 同）；阶段机下一拍会因 t 不够而不动，
        -- 所以这里直接迁移（房主权在 v1 不校验身份，保持原实现）
        S.stage = ST.COUNT
        S.stageT = 0
        S.secondsLeft = W.TIME.COUNT
        bump()
        ev('force-start', '')
        return true
      end
      ev('force-ignored', 'stage=' .. S.stage)
      return false
    end

    if kind == K.BACK then
      if S.stage == ST.SETTLE then S.backReq = true return true end
      return false
    end
    ev('action-unknown', 'kind=' .. kind)
    return false
  end

  -- 模拟"本局结束"（对局侧事件）
  function S.setGameOver(v) S.gameOver = v and true or false end

  -- ===== 帧打包（与 graph.ts 的 tick 写变量同公式）=====
  function S.frame()
    local active = S.activePairs()
    local pr = pairReadyArr()
    local readyMask = 0
    for i = 1, 4 do if pr[i] then readyMask = readyMask + 2 ^ (i - 1) end end
    -- v2.3：PLAY 起把票数字段 coop/pvp 借给回大厅投票的同意/拒绝计数（graph.ts tick 同口径，饱和 15）
    local coopOut, pvpOut = S.coopVotes or 0, S.pvpVotes or 0
    if S.stage >= ST.PLAY then
      coopOut = math.min((S.stage == ST.SETTLE and S.againReq ~= 0) and S.againCount or S.leaveCount or 0, 15)
      pvpOut = math.min(S.leaveRejCount or 0, 15)
    end
    local sint = W.packState {
      stage = S.stage, mode = S.modeVal,
      coopVotes = coopOut, pvpVotes = pvpOut,
      players = #S.players, readyMask = readyMask,
      secondsLeft = math.floor(S.secondsLeft + 0.5), version = S.version,
    }
    local function readyWord(base)
      local v = 0
      for i = 1, 4 do
        if S.ready[base + i] then v = v + 2 ^ (i - 1) end
      end
      return v
    end
    local lo = W.packSeat { slot0 = S.seats[1], slot1 = S.seats[2], slot2 = S.seats[3],
      slot3 = S.seats[4], stage = S.stage, version = S.version, half = 0,
      ready = isV1 and 0 or readyWord(0) }
    if S.againReq ~= 0 then lo = lo + 2 ^ 30 end
    local hi = W.packSeat { slot0 = S.seats[5], slot1 = S.seats[6], slot2 = S.seats[7],
      slot3 = S.seats[8], stage = S.stage, version = S.version, half = 1,
      ready = isV1 and 0 or readyWord(4),
      leavePending = (S.leaveReq ~= 0 or S.leaveRej ~= 0) and 1 or 0 }
    S._sint, S._lo, S._hi = sint, lo, hi
    S.activePairsVal = active
    return sint, lo, hi
  end

  function S.readFor(id)
    S.frame()
    return S._sint, S._lo, S._hi
  end
  function S.meOf(id)
    for i = 1, 8 do if S.seats[i] == id then return i end end
    return 0
  end
  function S.stageName()
    return ({ [ST.VOTE] = 'VOTE', [ST.SEAT] = 'SEAT', [ST.READY] = 'READY',
      [ST.COUNT] = 'COUNT', [ST.PLAY] = 'PLAY', [ST.RUN] = 'RUN', [ST.SETTLE] = 'SETTLE' })[S.stage] or '?'
  end

  -- 初始玩家（spec.players）
  if spec.players then
    for i = 1, #spec.players do S.addPlayer(spec.players[i]) end
  end
  return S
end

return M