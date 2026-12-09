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
   'v12' = 2026-12-09 用户裁决后的 1v1 口径（**规格与 v11 同一份实现，差异只是下面三条**）：
     ① 2 人投对抗 = mode=1 + activePairs=2：每个玩家认领一个「solo 对」（对=队），
        同一玩家号写进该对两个槽；ready/PLAY_READY 同时翻该对两位 ⇒ recompute 公式不变。
     ② 3 人（和 1 人）仍强制合作；>=4 人保持 v11 旧规则。
     ③ mode=1 且 activePairs=2 时 claim 的 arg 1..4 按 team=(arg-1)//2 双填两槽。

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

M.VERSION = 'v1.0-server-model'

-- 阶段码（与 core_seatwire.M.STAGE 同值）
local ST = { VOTE = 1, SEAT = 2, READY = 3, COUNT = 4, PLAY = 5, RUN = 6, SETTLE = 7 }
M.STAGE = ST

-- 动作 kind（与 examples/tetris-lobby/src/graph.ts / scr_lobby.M.KIND 同值）
local K = { VOTE = 1, CLAIM = 2, READY = 3, PLAY_READY = 4, FORCE = 5, AGAIN = 6, BACK = 7, ACK = 9, GAME_OVER = 10 }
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
  S.againReq, S.backReq = false, false
  S.stats = { nobody = 0, busy = 0, ignored = 0, ack = 0, seatTimeouts = 0,
    claimOk = 0, readyOn = 0, readyOff = 0, playReadyOn = 0, autofill = 0 }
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
    if stage == ST.SEAT then
      -- 进座位阶段：清准备/对局闸状态（座位保留，见 HANDOFF：座位跨轮保留是现状）
      for i = 1, 8 do S.ready[i] = false S.playReady[i] = false end
    end
    if stage == ST.PLAY then
      for i = 1, 8 do S.playReady[i] = false end
    end
    if stage == ST.VOTE then
      S.votes = {}
      S.votedCount, S.voters = 0, 0
      S.coopVotes, S.pvpVotes = 0, 0
      S.gameOver = false
      S.againReq, S.backReq = false, false
      -- 结算后回大厅 = 下一局重排座位（设计 §14.5）；SEAT 超时回投票则保留座位（方便重试）
      if prev == ST.SETTLE then
        for i = 1, 8 do S.seats[i] = 0 S.ready[i] = false S.playReady[i] = false end
      end
    end
    bump()
    ev('stage-' .. tostring(stage), why)
  end
  S.enter = enter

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
    cleanAbsent()
    recountVotes()
    local n = #S.players
    local active = S.activePairs()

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
      again = S.againReq, back = S.backReq })
    if nev.stage ~= S.stage then
      local why = nev.why or ''
      if S.stage == ST.VOTE and nev.stage == ST.SEAT then S.modeVal = nev.mode end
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
        ev('action-nobody', 'seat=' .. tostring(seatSent))
        return false
      end
    end

    if kind == K.ACK then
      S.stats.ack = S.stats.ack + 1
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

    if kind == K.AGAIN then
      if S.stage == ST.SETTLE then S.againReq = true return true end
      return false
    end
    if kind == K.BACK then
      if S.stage == ST.SETTLE then S.backReq = true return true end
      return false
    end
    if kind == K.GAME_OVER or (kind == 10) then
      -- 主机上报本局结束（对局侧入口；大厅模型里只用来推进阶段）
      S.gameOver = true
      return true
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
    local sint = W.packState {
      stage = S.stage, mode = S.modeVal,
      coopVotes = S.coopVotes or 0, pvpVotes = S.pvpVotes or 0,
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
    local hi = W.packSeat { slot0 = S.seats[5], slot1 = S.seats[6], slot2 = S.seats[7],
      slot3 = S.seats[8], stage = S.stage, version = S.version, half = 1,
      ready = isV1 and 0 or readyWord(4) }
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