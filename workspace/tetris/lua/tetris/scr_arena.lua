--[[==========================================================================
 tetris/scr_arena.lua —— v14 比赛网络控制器（单场主机权威 + 镜像同步 + 重同步 + 结束上报）
 ----------------------------------------------------------------------------
 用户修订（2026-12-14）：全房同一时刻只允许一场多人联机（不做多场并行/选场次），
 保留同时单机、观战、连续重组与旧轮次隔离；第二场请求被拒绝且当前局零改动。
 本模块职责：
   · 每场由 match.host 运行唯一权威 core_arena 引擎；其余参赛者/观战者只做镜像。
   · 按玩家/组/轮次收发输入（INPUT）、比赛状态（FULL/STATE）、事件、结束（END/SETTLE）。
   · 断线/丢包重同步：镜像按 host 状态流 seq 连续性判缺口 → RESYNC → host 广播 FULL；
     重连客户端 seq 重置由 host 的 RESYNC 处理；周期自动 FULL 兜底。
   · 旧包隔离：比赛包公共头 a=matchId,b=round + seq；旧场/旧轮/旧序号一律丢弃。
   · 结束：arena 出 result → host 先补最终差分，再发 END（给镜像/观战）并上报 SETTLE（给服务端）；
     服务端置 SETTLE 并广播 kind=20（客户端幂等兜底）；stage 离开 RUN 后停发包、保留结算视图。
   · 社交：court 定稿 C2S 53 MARK / 54 EMOTE（经服务端转 69/70）；本层校验（团队/观战/轮次）
     后把 69/70 原样交注入的 onSocialWire（court scr_social.ingestWire）；出站可 sendSocial(evt)
     或 sendRaw(kind,a..g)。nextRound 属 room 52，不经本层。

 host 运行顺序：main 每帧 ①S:setMatch(room.S.match())（幂等；nil 释放）②把每个中继包喂
 S:onRelay(pkt) ③S:tick(dt) ④输入 S:input(action,arg) ⑤取 S:getSnapshot()/S:getView() 给
 view_arena/scr_social。

 线协议唯一真源：lua/tetris/core_arena_wire.lua（本模块只调用它，不重写位布局）。
 契约：Lua 5.3；纯模块（return M + M.new(spec) 注入依赖）；不 require、不碰 game.*、不 print。
 ========================================================================]]

local M = {}

M.VERSION = 'v14.0-arena-sync'

M.PHASE = { IDLE = 'IDLE', HOST = 'HOST', MIRROR = 'MIRROR', SPECTATOR = 'SPECTATOR', DONE = 'DONE' }

M.DEFAULTS = {
  pieceEvery = 0.05,       -- 活动块差量最小间隔（20Hz 上限，仅变化时发）
  ghostEvery = 0.05,       -- 落点（ghost）差量最小间隔
  rowsEvery = 0.1,         -- 板面行差量最小间隔（10Hz）
  groupEvery = 0.1,        -- 组 HUD 差量最小间隔（10Hz）
  fullPeriod = 30.0,       -- 周期全量兜底（秒；<=0 关闭；有 1s 心跳后无需高频兜底）
  fullCooldown = 0.25,     -- 两次 FULL 最小间隔（合并 RESYNC 请求）
  resyncEvery = 0.4,       -- 镜像重复 RESYNC 最小间隔（指数退避基数）
  -- 3744 的 32/33 记录成簇，两场各自序号连续。5s 一批只是压力回放模型，不是固定投递机制。
  -- 超时必须大于批间隔+一个分帧 FULL 的发送跨度，否则镜像每次都在半途放弃 FULL 并狂发 RESYNC。
  syncingTimeout = 7.0,    -- FULL 发出后多久没收到任何后续包视为丢包重请
  syncMaxSpan = 12.0,      -- 单次 FULL 从 FULL 头起最长等待（秒；包一直来但永远没 SYNC_DONE 也重请）
  silenceTimeout = 7.0,    -- 已同步后多久没有任何 host 包视为失联重请（> 回放模型 5s 成簇间隔）
  settleRepeat = 1.0,      -- 服务端未推 stage 前重发 SETTLE 的间隔（幂等）
  markerTtl = 3.5,
  emoteTtl = 4.0,
  emoteCooldown = 2.0,
  markCooldown = 1.5,
  maxMarkers = 4,
  maxMessages = 5,
  chargeMax = 40,
  autoFull = true,
  -- v6.92 出站节流/重同步。默认“差量不节流、只限流 FULL”：常态差量(PIECE/ROW/GHOST/GROUP/EVENT)全量即发，
  -- 保留 v6.91 的逐手反馈（rotate/move/lock 差分音效与落地格），不要为了成簇/回放模型去压日常增量；
  -- stateRate>0 才启用公共令牌桶（压力/实验用；7/s 会合并多步动作，反馈回归会红）。
  stateRate = 0,           -- 0=关闭常态化令牌桶（旧即时发送）；>0=STATE/FULL 公共令牌桶速率（个/秒）
  stateBurst = 8,          -- 令牌桶突发上限（仅 stateRate>0 生效）
  stateMaxPerTick = 2,     -- 每 tick 最多发出的 STATE 类包（仅 stateRate>0 生效）
  pieceRate = 0,           -- PIECE 专用子桶速率（仅 stateRate>0 生效；<=0 取 stateRate*70%）
  fullMaxPerTick = 3,      -- FULL 流式每 tick 最多包数（只限流快照重传，独立于差量；<=0 不限）
  heartbeat = 1.0,         -- 无差量时 CLOCK 心跳保活间隔（秒；<=0 关闭）
  endRepeat = 1.0,         -- END 重发间隔（秒）
  resyncMax = 3.0,         -- 镜像 RESYNC 指数退避上限（秒）
  startWait = 5.0,         -- 开局已发一次 start RESYNC 后的宽限（秒）；等主机首个 FULL 到达（回放模型下可能成簇晚到）前不重复催
  localEcho = false,       -- true 时把本地社交回显也交给 onSocial/onSocialWire（court 自己乐观显示，默认关）
}

-- 事件过滤：只转表现层需要的（input/spawn/spawn-wait/lock 不转；行/块/组状态已覆盖）
M.EVENT_FORWARD = { clear = true, garbage = true, skill = true, ['skill-end'] = true,
  topout = true, hold = true, offline = true, online = true }

local function shallowCopy(t)
  if type(t) ~= 'table' then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = v end
  return o
end

local function copyList(t)
  local o = {}
  if type(t) == 'table' then for i = 1, #t do o[i] = t[i] end end
  return o
end

local function inList(list, v)
  if type(list) ~= 'table' then return false end
  for i = 1, #list do if list[i] == v then return true end end
  return false
end

local function newCells(rows, cols)
  local out = {}
  for r = 1, rows do
    local row = {}
    for c = 1, cols do row[c] = 0 end
    out[r] = row
  end
  return out
end

-- 组/队推导（与 core_room.assignments / core_arena 全局组顺序一致；仅用于社交默认组与校验）
local function groupOfPlayer(players,mode,pid,elements)
  local n=#players
  local size=mode==1 and math.floor(n/2) or n
  local gid=0
  for team=1,2 do
    local count=team==1 and size or n-size
    local cap=mode==1 and 2 or count>=7 and 4 or 3
    local doubles=elements and math.max(0,count-cap) or math.floor(count/2)
    local i=1
    while i<=count do
      local j=team==1 and i or size+i
      local pair=i<=doubles*2
      gid=gid+1
      if players[j]==pid or (pair and players[j+1]==pid) then return gid,team end
      i=i+(pair and 2 or 1)
    end
  end
  return 0,0
end

local function teamOfPlayer(players, mode, pid)
  if mode ~= 1 then return 1 end
  local n = #players
  local n1 = math.floor(n / 2)
  for i = 1, n do
    if players[i] == pid then return (i <= n1) and 1 or 2 end
  end
  return 0
end

M.new = function(spec)
  spec = spec or {}
  local W = assert(spec.wire, 'scr_arena: 需要 spec.wire（core_arena_wire 模块或实例）')
  if type(W.new) == 'function' and not W.packRowWord then W = W.new { config = spec.config or spec.cfg or {} } end
  local CFG = spec.config or spec.cfg or {}
  local log = spec.log or function() end
  local send = assert(spec.send, 'scr_arena: 需要 spec.send(seq,kind,a,b,c,d,e,f,g)')
  local nowFn = spec.now or function() return 0 end
  local opts = {}
  for k, v in pairs(M.DEFAULTS) do opts[k] = v end
  if type(spec.opts) == 'table' then for k, v in pairs(spec.opts) do opts[k] = v end end
  local chargeMax = tonumber(opts.chargeMax) or 40
  local EL=spec.arenaSpec and spec.arenaSpec.combat
  local EW=EL and spec.elementWire
  local skillCdMax = 18
  if type(spec.arenaSpec) == 'table' and type(spec.arenaSpec.skill) == 'table'
      and type(spec.arenaSpec.skill.NUM) == 'table' then
    skillCdMax = tonumber(EL and spec.arenaSpec.skill.NUM.COMBAT_CD or spec.arenaSpec.skill.NUM.CD) or skillCdMax
  end
  -- v6.91 镜像本地预检 / 静默锁元数据重建用（缺省 nil 则只禁用对应表现，不影响同步）
  local piecesMod = type(spec.arenaSpec) == 'table' and spec.arenaSpec.pieces or nil
  local boardMod = type(spec.arenaSpec) == 'table' and spec.arenaSpec.boardModule or nil
  local arenaBoardInst = nil
  local arenaBoardKit = type(spec.arenaSpec) == 'table' and spec.arenaSpec.arenaBoard or nil
  if type(arenaBoardKit) == 'table' and type(arenaBoardKit.new) == 'function'
      and piecesMod and boardMod then
    -- core_arena_board 模块只导出 new；镜像本地碰撞预检需要实例方法 collides/canLock（只读，不写盘）
    local okAB, inst = pcall(arenaBoardKit.new, { pieces = piecesMod, boardModule = boardMod })
    if okAB and type(inst) == 'table' and type(inst.collides) == 'function' then
      arenaBoardInst = inst
    end
  end

  local S = {}
  S.phase = M.PHASE.IDLE
  S.match = nil
  S.matchId = nil
  S.round = nil
  S.started = false
  S.locked = false
  S.orphan = false
  S.synced = false
  S.syncing = false
  S.needFull = false
  S.resyncPending = false
  S.stateLastSeq = nil
  S.lastFullSeq = nil
  S.endSeen = false
  S.endResult = nil
  S.endSeq = nil
  S.endAnnounced = false
  S.endPacketSent = false
  S.settleSent = false
  S.lastSettleT = nil
  S.lastEndSentT = nil
  S.lastHostPacketT = nil
  S.lastResyncSentT = nil
  S.lastFullSentT = nil
  S.seq = 0
  S.seqState = 0
  S.engine = nil
  S.hostSnap = nil
  S.lastRows = { [1] = {}, [2] = {} }
  S.lastPieces = { [1] = { 0, 0, 0, 0 }, [2] = { 0, 0, 0, 0 } }
  S.lastGhosts = { [1] = { 0, 0, 0, 0 }, [2] = { 0, 0, 0, 0 } }
  S.lastGroups = {}
  S.lastClock = nil
  S.lastEmitPieceT = nil
  S.lastEmitGhostT = nil
  S.lastEmitRowsT = nil
  S.lastEmitGroupT = nil
  S.mPending = nil
  S.pendingEvents = {}
  S.fullActive = false
  S.fullOut = nil
  S.fullIdx = 0
  S.fullTicksCur = 0
  S.fullStartT = nil
  S.txLeft = 0
  S.txBlocked = false
  S.rr = 1
  S.lastHbT = nil
  S.resyncBackoff = nil
  S.peer = {}
  S.offline = {}
  S.prevPlayers = nil
  S.recentEvents = {}
  -- v6.91：表现反馈队列 + 镜像差分状态（只读；不参与任何发包/判定）
  S.fbQueue = {}
  S.fbEnded = false
  S.mfx = { pendingClear = {}, pendingHold = {}, pendingOffline = {} }
  S.rowSilentMask = { [1] = 0, [2] = 0 }
  S.stats = {
    packetsSent = 0, packetsRecv = 0, intsSent = 0, sendErrors = 0,
    inputs = 0, inputsSent = 0, inputRejected = 0,
    staleRound = 0, staleSeq = 0, selfEcho = 0, badSender = 0, badAction = 0, gap = 0,
    resyncSent = 0, resyncReq = 0, resyncTimeouts = 0, fullSent = 0, fullRecv = 0, fullDone = 0,
    stateIgnored = 0, endSent = 0, endRecv = 0, settleSent = 0, settleRecv = 0, settleDup = 0,
    hostStarts = 0, mirrorStarts = 0, spectatorStarts = 0,
    secondMatchRejected = 0, hostLost = 0, ignoredKind = 0, noMatch = 0,
    socialSent = 0, socialRecv = 0, socialDropped = 0,
    fbGenerated = 0, rowMetaSent = 0, rowMetaDropped = 0,
    byKindSent = {}, byKindRecv = {},
  }
  S.social = { markers = {}, markerCount = 0, messages = {}, lastMarkAt = nil, lastEmoteAt = nil }
  S.m = nil
  S.lastSnapCache = nil

  local function myId()
    local v = spec.selfId
    if type(v) == 'function' then
      local ok, r = pcall(v)
      if ok then v = r end
    end
    return W.toint(v or 0)
  end
  local function now()
    local ok, v = pcall(nowFn)
    if not ok then return 0 end
    return tonumber(v or 0) or 0
  end

  -- ===== 引擎创建 =====
  local function createEngine()
    if S.engine then return true end
    if type(spec.newEngine) == 'function' then
      local ok, e = pcall(spec.newEngine, S.match)
      if ok and e then S.engine = e; return true end
      log('arena engine create failed :: ' .. tostring(e))
      return false
    end
    local AR = spec.arena
    if not AR or type(AR.new) ~= 'function' then
      log('arena host start failed: missing spec.arena/newEngine')
      return false
    end
    local ok, e = pcall(AR.new, spec.arenaSpec or {})
    if ok and e then S.engine = e; return true end
    log('arena engine create failed :: ' .. tostring(e))
    return false
  end

  -- ===== 发送 =====
  local function rawSend(seq, kind, a, b, c, d, e, f, g)
    local p = { seq = W.toint(seq), kind = W.toint(kind), a = W.toint(a or 0), b = W.toint(b or 0),
      c = W.toint(c or 0), d = W.toint(d or 0), e = W.toint(e or 0), f = W.toint(f or 0), g = W.toint(g or 0) }
    S.stats.packetsSent = S.stats.packetsSent + 1
    S.stats.intsSent = S.stats.intsSent + 10
    S.stats.byKindSent[p.kind] = (S.stats.byKindSent[p.kind] or 0) + 1
    local ok, res = pcall(send, p.seq, p.kind, p.a, p.b, p.c, p.d, p.e, p.f, p.g)
    if not ok then
      S.stats.sendErrors = S.stats.sendErrors + 1
      log('arena send fail :: ' .. tostring(res))
      return false
    end
    if res == false then
      S.stats.sendErrors = S.stats.sendErrors + 1
      log('arena send returned false kind=' .. tostring(p.kind))
      return false
    end
    return true
  end
  local function emitOther(kind, a, b, c, d, e, f, g)
    S.seq = S.seq + 1
    if S.seq > 2000000000 then S.seq = 1 end
    return rawSend(S.seq, kind, a, b, c, d, e, f, g)
  end
  local function emitState(kind, a, b, c, d, e, f, g)
    S.seqState = S.seqState + 1
    if S.seqState > 2000000000 then S.seqState = 1 end
    return rawSend(S.seqState, kind, a, b, c, d, e, f, g)
  end

  -- v6.92 主机 STATE 出站令牌桶（短租约）：stateRate<=0 关闭；每 tick 另有 stateMaxPerTick 上限
  local txTok = { t = nil, v = 0 }
  -- v6.92 PIECE 专用子桶：避免高频横移把公共桶吃光导致 ROW/GROUP（锁/消行/分数）饿死；
  -- 也让 PIECE 不必排在 CLOCK/GROUP 之后等待。pieceRate<=0 时取 stateRate 的 70%。
  local pcTok = { t = nil, v = 0 }
  local function txResetTokens()
    txTok.t = nil; txTok.v = 0
    pcTok.t = nil; pcTok.v = 0
  end
  local function pcTake(t)
    local rate = tonumber(opts.stateRate) or 0
    if rate <= 0 then return true end
    if S.txBypass then return true end
    local pr = tonumber(opts.pieceRate) or 0
    if pr <= 0 then pr = rate * 0.7 end
    if pr > rate then pr = rate end
    if pr <= 0 then return true end
    local burst = tonumber(opts.stateBurst) or 8
    local pb = math.max(1, math.floor(burst * pr / rate + 0.5))
    if pcTok.t == nil then pcTok.t = t; pcTok.v = pb end
    if t > pcTok.t then
      pcTok.v = math.min(pb, pcTok.v + (t - pcTok.t) * pr)
      pcTok.t = t
    end
    if pcTok.v >= 1 then pcTok.v = pcTok.v - 1; return true end
    return false
  end
  local function txTake(t)
    local rate = tonumber(opts.stateRate) or 0
    if rate <= 0 then return true end
    -- v6.92 终局旁路：hostTick 置 S.txLeft=1000000 时 (S.endSeen) 连令牌桶也绕过，最后快照的 ROW/EVENT/END 不能因令牌耗尽丢
    if S.txBypass then return true end
    local burst = tonumber(opts.stateBurst) or 8
    if txTok.t == nil then txTok.t = t; txTok.v = burst end
    if t > txTok.t then
      txTok.v = math.min(burst, txTok.v + (t - txTok.t) * rate)
      txTok.t = t
    end
    if txTok.v >= 1 then txTok.v = txTok.v - 1; return true end
    return false
  end
  local function emitPacedState(t, kind, a, b, c, d, e, f, g, sameSeq)
    if (S.txLeft or 0) <= 0 then return false end
    if not txTake(t) then S.txBlocked = true; return false end
    S.txLeft = S.txLeft - 1
    -- sameSeq=true：重传同一个序号（SYNC_DONE 双发共用序号）；丢第一份时第二份仍是 expected=last+1，不触发 seq gap
    local ok
    if sameSeq then ok = rawSend(S.seqState, kind, a, b, c, d, e, f, g) else ok = emitState(kind, a, b, c, d, e, f, g) end
    if not ok then S.txLeft = S.txLeft + 1 end
    return ok
  end

  -- ===== match 拷贝与校验 =====
  local function copyMatch(m)
    if type(m) ~= 'table' then return nil end
    local id = tonumber(m.id) or 0
    local round = tonumber(m.round) or 0
    if id <= 0 or round <= 0 then return nil end
    local players, seen = {}, {}
    for i = 1, #(m.players or {}) do
      local p = tonumber(m.players[i]) or 0
      if p > 0 and not seen[p] then players[#players + 1] = p; seen[p] = true end
    end
    if #players == 0 then return nil end
    local names, ready = {}, {}
    for k, v in pairs(m.names or {}) do
      local pk = tonumber(k) or k
      names[pk] = tostring(v)
    end
    for k, v in pairs(m.ready or {}) do
      local pk = tonumber(k)
      if pk then ready[pk] = v == true end
    end
    local mode = (tonumber(m.mode) == 1) and 1 or 0
    local host = tonumber(m.host) or 0
    if host == 0 or not seen[host] then host = players[1] end
    local out = {
      id = id, round = round, mode = mode, host = host,
      players = players, names = names, ready = ready,
      left = tonumber(m.left) or 0,
      stage = tostring(m.stage or 'RUN'),
      timeout = tonumber(m.timeout),
    }
    out.goal=m.goal
    if m.matchSeconds ~= nil then out.matchSeconds = tonumber(m.matchSeconds) end
    if type(m.levels) == 'table' then out.levels = m.levels end
    if type(m.groups) == 'table' then out.groups = m.groups end
    if type(m.assignments) == 'table' then out.assignments = m.assignments end
    return out
  end

  local function engineMatchArg(m)
    local arg = { id = m.id, round = m.round, mode = m.mode, host = m.host,
      players = copyList(m.players), names = m.names, ready = m.ready,
      left = m.left, stage = 'RUN' }
    arg.goal=m.goal
    if m.matchSeconds ~= nil then arg.matchSeconds = m.matchSeconds end
    if m.levels ~= nil then arg.levels = m.levels end
    if m.timeout ~= nil then arg.timeout = m.timeout end
    return arg
  end

  -- ===== 镜像状态 =====
  -- v6.91：镜像差分反馈的挂起标记（clear/hold/offline 事件先于 PIECE 包到达；
  -- 见到挂起标记的下一次 PIECE 变化不算锁定/移动，避免与事件反馈重复播放）。
  local function resetMirrorFx()
    S.mfx = { pendingClear = {}, pendingHold = {}, pendingOffline = {} }
  end

  local function resetMirrorState()
    resetMirrorFx()
    S.m = {
      cols = { [1] = 10, [2] = 10 }, rows = { [1] = 20, [2] = 20 },
      cells = { [1] = newCells(20, 10), [2] = newCells(20, 10) },
      groups = {}, groupOrder = {}, slotMap = { [1] = {}, [2] = {} },
      pieces = { [1] = {}, [2] = {} }, ghosts = { [1] = {}, [2] = {} },
      clock = { left = 0, limit = 0, pending = true }, result = nil, events = {},
      eventSeq = 0,
    }
  end

  local function resetRoundState()
    S.elementBase,S.elementQueue={},{}
    S.inputReady = {}
    S.hostSnap = nil
    S.endSeen = false
    S.endResult = nil
    S.endSeq = nil
    S.endAnnounced = false
    S.endPacketSent = false
    S.settleSent = false
    S.lastSettleT = nil
    S.lastEndSentT = nil
    S.orphan = false
    S.synced = false
    S.syncing = false
    S.needFull = false
    S.resyncPending = false
    S.stateLastSeq = nil
    S.lastFullSeq = nil
    S.lastHostPacketT = nil
    S.lastResyncSentT = nil
    S.lastFullSentT = nil
    S.peer = {}
    S.offline = {}
    S.prevPlayers = nil
    S.recentEvents = {}
    S.fbQueue = {}
    S.fbEnded = false
    S.rowSilentMask = { [1] = 0, [2] = 0 }
    S.mPending = nil
    S.pendingEvents = {}
    S.fullActive = false; S.fullOut = nil; S.fullIdx = 0; S.fullTicksCur = 0; S.fullStartT = nil
    S.txLeft = 0; S.txBlocked = false; S.rr = 1; S.lastHbT = nil; S.resyncBackoff = nil
    S.social.markers = {}
    S.social.markerCount = 0
    S.social.messages = {}
    S.social.lastMarkAt = nil
    S.social.lastEmoteAt = nil
    S.lastRows = { [1] = {}, [2] = {} }
    S.lastPieces = { [1] = { 0, 0, 0, 0 }, [2] = { 0, 0, 0, 0 } }
    S.lastGhosts = { [1] = { 0, 0, 0, 0 }, [2] = { 0, 0, 0, 0 } }
    S.lastGroups = {}
    S.lastClock = nil
    S.lastEmitPieceT = nil
    S.lastEmitGhostT = nil
    S.lastEmitRowsT = nil
    S.lastEmitGroupT = nil
    S.m = nil
    resetMirrorState()
  end

  -- ===== v6.91 表现反馈队列（零发包、零玩法副作用）=====
  -- 主机：喂 engine 的全量事件（含 input/lock，二者不进线包）；镜像：喂已转发的
  -- EVENT + PIECE 差分（从可见状态变化推导移动/旋转/锁定）。任一方都不会因此多发一个包。
  local function pushFb(ev)
    if type(ev) ~= 'table' then return end
    ev.at = now()
    S.fbQueue[#S.fbQueue + 1] = ev
    S.stats.fbGenerated = (S.stats.fbGenerated or 0) + 1
    -- 防御：正常调用方（scr_session）每拍取走队列；如果外部单独使用 scr_arena 长期不取，
    -- 丢掉最旧反馈而不是无限增长内存（只影响表现队列，不影响任何玩法/发包）。
    while #S.fbQueue > 256 do table.remove(S.fbQueue, 1) end
  end

  local function fbCells(cells)
    if type(cells) ~= 'table' then return nil end
    local out = {}
    for i = 1, #cells do
      local c = cells[i]
      local col = tonumber(c and (c.col or c[1]))
      local row = tonumber(c and (c.row or c[2]))
      if col and row then out[#out + 1] = { col = col, row = row } end
    end
    return out
  end

  local function rowsFromMask(mask)
    local out = {}
    local m = W.toint(mask or 0)
    for r = 1, 20 do
      if (m & (1 << (r - 1))) ~= 0 then out[#out + 1] = r end
    end
    return out
  end

  -- 主机：engine 事件 → 反馈事件（所有玩家/AI 的操作都进队列，客户端各播一次）。
  local function feedHostEvent(ev)
    if type(ev) ~= 'table' then return end
    local ty = ev.type
    if ty == 'input' then
      local me = myId()
      local act = ev.action or ev.act
      local isLocal = (ev.player == me)
      if ev.ok then
        if act == 'left' or act == 'right' then
          pushFb({ type = 'move', board = ev.board, group = ev.group, player = ev.player,
            localPlayer = isLocal, dir = (act == 'left') and -1 or 1, source = 'host' })
        elseif act == 'rot' then
          pushFb({ type = 'rotate', board = ev.board, group = ev.group, player = ev.player,
            localPlayer = isLocal, source = 'host' })
        elseif act == 'hard' and ev.supported then
          pushFb({ type = 'collide', board = ev.board, group = ev.group, player = ev.player,
            localPlayer = isLocal, cells = fbCells(ev.cells), action = 'hard', source = 'host' })
        end
        -- soft 成功 = 下落一步（单机无音）；hold/skill 成功由后续 hold/skill 事件驱动
      else
        local why = ev.reason
        if why == 'blocked' or why == 'supported' then
          pushFb({ type = 'collide', board = ev.board, group = ev.group, player = ev.player,
            localPlayer = isLocal, cells = fbCells(ev.cells), action = act, source = 'host' })
        elseif act == 'skill' and (why == 'charge' or why == 'not-ready'
            or why == 'cd' or why == 'active') then
          pushFb({ type = 'skill-fail', board = ev.board, group = ev.group, player = ev.player,
            localPlayer = isLocal, reason = why, source = 'host' })
        end
      end
    elseif ty == 'lock' then
      pushFb({ type = 'lock', board = ev.board, group = ev.group, name = ev.name, cells = fbCells(ev.cells),
        hard = ev.hard and true or false, embedded = ev.embedded and true or false,
        cleared = tonumber(ev.cleared) or 0, source = 'host' })
    elseif ty == 'clear' then
      pushFb({ type = 'clear', board = ev.board, group = ev.group, n = tonumber(ev.n) or 0,
        rows = copyList(ev.rows), combo = tonumber(ev.combo) or 0,
        b2b = ev.b2b and true or false, score = tonumber(ev.score) or 0,
        level = tonumber(ev.level), lines = tonumber(ev.lines), source = 'host' })
    elseif ty == 'garbage' then
      pushFb({ type = 'garbage', board = ev.board, n = tonumber(ev.n) or 0,
        kind = ev.kind or 'recv', from = ev.from, group = ev.group, source = 'host' })
    elseif ty == 'skill' then
      if ev.cast then
        pushFb({ type = 'skill', board = ev.board, group = ev.group, cast = true,
          removed = tonumber(ev.removed) or 0, duration = ev.duration, left = ev.left, source = 'host' })
      end
    elseif ty == 'skill-end' then
      pushFb({ type = 'skill-end', board = ev.board, group = ev.group, source = 'host' })
    elseif ty == 'hold' then
      pushFb({ type = 'hold', board = ev.board, group = ev.group, inName = ev.inName,
        outName = ev.outName, forced = ev.forced and true or false, source = 'host' })
    elseif ty == 'topout' then
      pushFb({ type = 'topout', board = ev.board, group = ev.group, team = ev.team,
        player = ev.player, source = 'host' })
    end
  end

  -- 镜像：只处理线上既有 EVENT（clear/garbage/skill/skill-end/hold/topout/offline/online）。
  local mirrorClearPose
  local function feedMirrorEvent(ev)
    if type(ev) ~= 'table' then return end
    local ty = ev.type
    local board = ev.board or 1
    local gid = ev.group
    if ty == 'clear' then
      local rows = rowsFromMask(ev.rowsMask)
      pushFb({ type = 'clear', board = board, group = gid, n = tonumber(ev.n) or 0,
        rows = rows, landing = mirrorClearPose(board,gid), combo = tonumber(ev.combo) or 0, score = tonumber(ev.score) or 0,
        source = 'mirror' })
      S.mfx.pendingClear[board .. ':' .. tostring(gid)] = true
    elseif ty == 'garbage' then
      pushFb({ type = 'garbage', board = board, n = tonumber(ev.n) or 0,
        kind = ev.kind or 'recv', from = ev.from, group = gid, source = 'mirror' })
    elseif ty == 'skill' then
      if ev.cast ~= false then
        pushFb({ type = 'skill', board = board, group = gid, cast = true,
          removed = tonumber(ev.removed) or 0, duration = ev.duration, left = ev.left, source = 'mirror' })
      end
    elseif ty == 'skill-end' then
      pushFb({ type = 'skill-end', board = board, group = gid, source = 'mirror' })
    elseif ty == 'hold' then
      pushFb({ type = 'hold', board = board, group = gid, inName = ev.inName,
        outName = ev.outName, forced = false, source = 'mirror' })
      S.mfx.pendingHold[board .. ':' .. tostring(gid)] = true
    elseif ty == 'topout' then
      pushFb({ type = 'topout', board = board, group = gid, team = ev.team,
        player = ev.player, source = 'mirror' })
    elseif ty == 'offline' then
      if gid then S.mfx.pendingOffline[gid] = true end
    end
  end

  local function mirrorSlotGroup(board, slot)
    local sm = S.m and S.m.slotMap and S.m.slotMap[board]
    local gid = sm and sm[slot]
    if gid then
      local g = S.m.groups and S.m.groups[gid]
      if g then return gid, g end
    end
    for gid2, g in pairs((S.m and S.m.groups) or {}) do
      if (tonumber(g.board) or 1) == board and (tonumber(g.slot) or 0) == slot then
        return gid2, g
      end
    end
    return nil, nil
  end

  -- 镜像推定「落地接触格」（1 基 col/row）：PIECE 包先于 ROW 包到达，所以此刻 S.m.cells
  -- 还是锁定前的盘面；把旧活动块按同一盘面/其它旧活动块下落到支撑位，即锁定位置。
  -- 用途仅为碰撞闪白定位，不参与任何判定；失败时回退到旧活动块坐标。
  -- v6.91：不改变 host 发包节奏（不强制 PIECE 先于 ROW）。ROW 可能先于 PIECE 到：
  -- 那时 S.m.cells 已含落定方块，先在盘面找「旧块形状+颜色」的落定格（精确命中），
  -- 找不到（PIECE 先到 / 盘面尚未合并）再用旧活动块下落推算。两条路都只读镜像本地状态。
  local function mirrorLockedShapeCells(board, oldPiece)
    local m = S.m
    local b = m and m.cells and m.cells[board]
    if not b or not oldPiece or type(oldPiece.cells) ~= 'table' then return nil end
    local color = tonumber(oldPiece.color)
    if not color or color == 0 then return nil end
    local rows = (m.rows and m.rows[board]) or 20
    local cols = (m.cols and m.cols[board]) or 10
    local ox = tonumber(oldPiece.x) or 1
    local oy = tonumber(oldPiece.y) or 1
    local rel = {}
    for i = 1, #oldPiece.cells do
      local cc = oldPiece.cells[i]
      local col = tonumber(cc.col or cc[1])
      local row0 = tonumber(cc.row or cc[2])
      if not col or not row0 then return nil end
      rel[#rel + 1] = { dc = col - ox, dr = row0 - oy }
    end
    local inShape = {}
    for i = 1, #rel do inShape[rel[i].dr .. ':' .. rel[i].dc] = true end
    local best = nil
    for x = 1, cols do
      for y = oy, rows do
        local good = true
        for i = 1, #rel do
          local c = x + rel[i].dc
          local r = y + rel[i].dr
          if c < 1 or c > cols or r < 1 or r > rows then good = false break end
          local v = b[r] and b[r][c]
          if v ~= color then good = false break end
        end
        if good then
          -- 支撑判据：每个底部格（同一列下方无同形状格）正下方须有方块或地面
          for i = 1, #rel do
            local dr, dc = rel[i].dr, rel[i].dc
            if not inShape[(dr + 1) .. ':' .. dc] then
              local c = x + dc
              local r = y + dr
              if r < rows then
                local below = b[r + 1] and b[r + 1][c]
                if not below or below == 0 then good = false break end
              end
            end
          end
        end
        if good then
          local dx = math.abs(x - ox)
          -- 同列优先；落块在旧堆之上 ⇒ 取最上面的匹配（y 最小）；软降/重力锁定时 y==oy
          if (not best) or dx < best.dx or (dx == best.dx and y < best.y) then
            best = { x = x, y = y, dx = dx }
          end
        end
      end
    end
    if not best then return nil end
    local out = {}
    for i = 1, #rel do
      out[#out + 1] = { col = best.x + rel[i].dc, row = best.y + rel[i].dr }
    end
    return out
  end

  local function mirrorLandingCells(board, oldPiece, oldSlots)
    local m = S.m
    local b = m and m.cells and m.cells[board]
    if not b or not oldPiece or type(oldPiece.cells) ~= 'table' then return nil end
    local rows = (m.rows and m.rows[board]) or 20
    local cols = (m.cols and m.cols[board]) or 10
    local function blocked(y)
      for i = 1, #oldPiece.cells do
        local cc = oldPiece.cells[i]
        local col = tonumber(cc.col or cc[1])
        local row0 = tonumber(cc.row or cc[2])
        if not col or not row0 then return true end
        local rr = y + (row0 - oldPiece.y)
        if rr > rows then return true end
        if rr >= 1 and col >= 1 and col <= cols then
          local v = b[rr] and b[rr][col]
          if v and v ~= 0 then return true end
        end
        for s2, op in pairs(oldSlots or {}) do
          if s2 ~= nil and op ~= oldPiece and type(op.cells) == 'table' then
            for j = 1, #op.cells do
              local oc = op.cells[j]
              local c2 = tonumber(oc.col or oc[1])
              local r2 = tonumber(oc.row or oc[2])
              if c2 == col and r2 == rr then return true end
            end
          end
        end
      end
      return false
    end
    local y = tonumber(oldPiece.y) or 1
    local guard = 0
    while guard < 64 and not blocked(y + 1) do
      y = y + 1
      guard = guard + 1
    end
    local out = {}
    local shifted = y - (tonumber(oldPiece.y) or y)
    for i = 1, #oldPiece.cells do
      local cc = oldPiece.cells[i]
      local col = tonumber(cc.col or cc[1])
      local row0 = tonumber(cc.row or cc[2])
      if col and row0 then out[#out + 1] = { col = col, row = row0 + shifted } end
    end
    return out
  end

  -- 镜像：PIECE 差分 → 移动/旋转/锁定。顺序与主机事件流同语义，且每条变化只产出一次反馈。
  -- A mirror receives a row mask before the next slot snapshot. Recover the
  -- last piece while it still exists without emitting a second lock event.
  mirrorClearPose=function(board,gid)
    local slots=S.m and S.m.pieces and S.m.pieces[board]
    if not slots or not gid then return end
    for i=1,4 do
      local old=slots[i]
      if old and mirrorSlotGroup(board,i)==gid then
        local cells=mirrorLandingCells(board,old,slots)
        if cells then return {name=old.name,cells=cells,hard=cells[1] and old.y and cells[1].row-old.y>4} end
      end
    end
  end
  local function feedMirrorPiece(board, oldSlots, newSlots)
    if not S.mfx then resetMirrorFx() end
    local mfx = S.mfx
    for s = 1, 4 do
      local old = oldSlots and oldSlots[s]
      local new = newSlots and newSlots[s]
      local gid = mirrorSlotGroup(board, s)
      local key = board .. ':' .. tostring(gid or ('s' .. s))
      local skip = false
      if mfx.pendingClear[key] then mfx.pendingClear[key] = nil; skip = true end
      if mfx.pendingHold[key] then mfx.pendingHold[key] = nil; skip = true end
      if gid and mfx.pendingOffline[gid] then mfx.pendingOffline[gid] = nil; skip = true end
      if not skip then
        if old ~= nil and new == nil then
          local cells = mirrorLockedShapeCells(board, old) or mirrorLandingCells(board, old, oldSlots)
            or fbCells(old.cells)
          pushFb({ type = 'lock', board = board, group = gid, name = old.name, cells = cells,
            hard = cells and cells[1] and old.y and cells[1].row-old.y>4 or false, cleared = 0, source = 'mirror' })
        elseif old ~= nil and new ~= nil then
          if old.name ~= new.name then
            -- 旧块已锁、新块已出（clear/hold/offline 已由 skip 吃掉）
            local cells = mirrorLockedShapeCells(board, old) or mirrorLandingCells(board, old, oldSlots)
              or fbCells(old.cells)
            pushFb({ type = 'lock', board = board, group = gid, name = old.name, cells = cells,
              hard = cells and cells[1] and old.y and cells[1].row-old.y>4 or false, cleared = 0, source = 'mirror' })
          elseif old.rot ~= new.rot then
            pushFb({ type = 'rotate', board = board, group = gid, source = 'mirror' })
          elseif old.x ~= new.x then
            pushFb({ type = 'move', board = board, group = gid,
              dir = (new.x > old.x) and 1 or -1, source = 'mirror' })
          end
          -- 仅 y 变化 = 重力/软降/技能/消行位移/垃圾顶推：单机无音，不产生反馈
        end
      end
    end
  end

  -- 镜像技能可放性（只给镜像本地失败提示用；不参与输入路由/判定）。
  local function mirrorOwnGroup(player)
    local m = S.m
    if not m or not m.groups then return nil end
    local grp = nil
    for _, g in pairs(m.groups) do
      local ps = g.players or {}
      for i = 1, #ps do
        if ps[i] == player then grp = g break end
      end
      if grp then break end
    end
    return grp
  end

  local function mirrorCastState(player)
    local grp = mirrorOwnGroup(player)
    if not grp then return nil end
    if grp.isAI or grp.offline or grp.active == false then return false, grp end
    if (tonumber(grp.skillLeft) or 0) > 0 then return false, grp end
    if (tonumber(grp.cd) or 0) > 0 then return false, grp end
    local maxc = tonumber(grp.chargeMax) or tonumber(chargeMax) or 40
    if (tonumber(grp.charge) or 0) < maxc - 1e-9 then return false, grp end
    return true, grp
  end

  -- ===== v6.91 镜像本地受阻反馈（纯本地预检；不改变输入发送，不新增通信）=====
  -- 镜像收不到 host 的 input 拒绝回执（INPUT 不转发）；对本人 left/right/rot 用最近一次已同步
  -- 镜像状态跑与 host 相同的 core_arena_board 碰撞判定：本地若确定被挡，就在按键当帧播碰撞
  -- 反馈（音效/闪白/轻震）；输入仍照旧发给 host 裁决。与 host 对同一输入的 collide 各自一端一次。
  local function mirrorPieceRel(p)
    if type(p) ~= 'table' then return nil end
    local rel = {}
    if type(p.boxCells) == 'table' and #p.boxCells >= 4 then
      for i = 1, #p.boxCells do
        local b = p.boxCells[i]
        local dr = tonumber(b and (b.dr or b[1]))
        local dc = tonumber(b and (b.dc or b[2]))
        if not dr or not dc then return nil end
        rel[i] = { dr, dc }
      end
    elseif type(p.cells) == 'table' then
      for i = 1, #p.cells do
        local cc = p.cells[i]
        local col = tonumber(cc and (cc.col or cc[1]))
        local row = tonumber(cc and (cc.row or cc[2]))
        if not col or not row then return nil end
        rel[i] = { row - (tonumber(p.y) or 1) + 1, col - (tonumber(p.x) or 1) + 1 }
      end
    end
    if #rel ~= 4 and #rel ~= 5 then return nil end
    return rel
  end

  local function mirrorBlockedPrediction(action, arg)
    if not (arenaBoardInst and boardMod and piecesMod) then
      return nil
    end
    if action ~= 'left' and action ~= 'right' and action ~= 'rot' then return nil end
    local me = myId()
    local g = mirrorOwnGroup(me)
    if not g or g.isAI or g.offline or g.active == false then
      return nil
    end
    local full = g.fullControl == true or (tonumber(g.skillLeft) or 0) > 0
    local ps = g.players or {}
    local p1, plast = ps[1], ps[#ps]
    local allowed = false
    if action == 'left' or action == 'right' then
      allowed = full or g.role == 'single' or p1 == me or g.actionPlayer == me
    else
      allowed = full or g.role == 'single' or plast == me or g.rotationPlayer == me
    end
    if not allowed then
      return nil
    end
    local m = S.m
    local board = (tonumber(g.board) == 2) and 2 or 1
    local slot = tonumber(g.slot) or 1
    local p = m.pieces and m.pieces[board] and m.pieces[board][slot]
    if not p then
      return nil
    end
    local rel = mirrorPieceRel(p)
    if not rel then
      return nil
    end
    local rows = (m.rows and m.rows[board]) or 20
    local cols = (m.cols and m.cols[board]) or 10
    local piecesByGid = {}
    for ogid, og in pairs(m.groups or {}) do
      if (tonumber(og.board) or 1) == board then
        local oslot = tonumber(og.slot) or 0
        local op = oslot > 0 and m.pieces[board] and m.pieces[board][oslot]
        if op then
          local orel = (ogid == g.id) and rel or mirrorPieceRel(op)
          if orel then
            piecesByGid[ogid] = { x = op.x, y = op.y, cells = orel, n = op.n or 3 }
          end
        end
      end
    end
    local okB, binst = pcall(boardMod.new, { cols = cols, rows = rows })
    if not okB or type(binst) ~= 'table' or not binst.collides then return nil end
    local bobj = { cells = m.cells[board], rows = rows, cols = cols,
      pieces = piecesByGid, B = binst }
    if action == 'left' or action == 'right' then
      local dx = (action == 'left') and -1 or 1
      return arenaBoardInst.collides(bobj, g.id, rel, p.x + dx, p.y) == true
    end
    local dir = (arg == -1) and -1 or 1
    local nc = piecesMod.rotateWithKicks(rel, p.n or 3, dir, p.x, p.y,
      function(cc, x, y) return arenaBoardInst.collides(bobj, g.id, cc, x, y) end, nil)
    return nc == nil
  end

  -- ===== v6.91 静默锁标记：host 仅 PIECE 差分盲区生成 / mirror 还原 =====
  -- 仅当「锁定后新活动块字 == 上次已发 PIECE 字」（连续同形跨袋边界，PIECE 差分为空）时，
  -- 在 host 本就会发的 ROW 包 c 的 bits 12..15 置该 slot 一位（bit12=slot1..bit15=slot4）；
  -- d..g/c 低 12 位不动，不增包不改判脏；普通锁不带任何位。旧端解码 c 只取低12位→忽略高位；
  -- 旧包高位为0→无标记。镜像只回收已有 PIECE 姿态用原有落点推算补一次锁反馈（不保证无损几何）。
  local function groupSlotInSnap(snap, board, gid)
    local n = 0
    local groups = (snap and snap.groups) or {}
    for i = 1, #groups do
      local g = groups[i]
      if (tonumber(g.board) or 1) == board then
        n = n + 1
        if g.id == gid then return n, g end
      end
    end
    return nil, nil
  end

  local function silentLockSlot(snap, ev)
    if type(ev) ~= 'table' or ev.type ~= 'lock' then return nil end
    if type(W.packPiece) ~= 'function' then return nil end
    local b = (tonumber(ev.board) == 2) and 2 or 1
    local gid = tonumber(ev.group) or 0
    if gid < 1 then return nil end
    local slot, grp = groupSlotInSnap(snap, b, gid)
    if not slot or not grp or not grp.piece then return nil end
    local newWord = W.packPiece(grp.piece)
    local oldWord = (S.lastPieces[b] and S.lastPieces[b][slot]) or 0
    if oldWord == 0 or newWord ~= oldWord then return nil end
    return b, slot
  end

  local function popcount4(m)
    local n = 0
    for _ = 1, 4 do n = n + (m & 1); m = m >> 1 end
    return n
  end

  local function feedMirrorRowMeta(board, mask)
    mask = tonumber(mask) or 0
    if mask == 0 then return end
    if not S.mfx then resetMirrorFx() end
    for slot = 1, 4 do
      if ((mask >> (slot - 1)) & 1) == 1 then
        local gid = mirrorSlotGroup(board, slot)
        if gid then
          local key = board .. ':' .. tostring(gid)
          local consumeHold = S.mfx.pendingHold[key]
          local consumeClear = S.mfx.pendingClear[key]
          S.mfx.pendingHold[key] = nil
          S.mfx.pendingClear[key] = nil
          if not consumeHold and not consumeClear then
            local old = S.m.pieces and S.m.pieces[board] and S.m.pieces[board][slot]
            if old then
              local cells = mirrorLockedShapeCells(board, old)
                or mirrorLandingCells(board, old, S.m.pieces[board]) or fbCells(old.cells)
              pushFb({ type = 'lock', board = board, group = gid, name = old.name, cells = cells,
                hard = cells and cells[1] and old.y and cells[1].row-old.y>4 or false, cleared = 0, source = 'mirror-metadata' })
            end
          end
        end
      end
    end
  end

  -- ===== 回调 =====
  local function notifyEvent(ev, t)
    if spec.onEvent then pcall(spec.onEvent, ev, t) end
  end
  local function notifyEnd(res)
    if spec.onEnd then pcall(spec.onEnd, res, S) end
  end
  local function notifyOrphan(reason)
    if spec.onOrphan then pcall(spec.onOrphan, reason, S) end
  end
  local function deliverSocialEvt(evt)
    local fn = spec.onSocial
    if not fn and type(spec.social) == 'table' then fn = spec.social.ingest end
    if fn then pcall(fn, evt, evt.at) end
  end
  local function deliverSocialWire(kind, a, b, c, d, e, f, g)
    local fn = spec.onSocialWire
    if not fn and type(spec.social) == 'table' then fn = spec.social.ingestWire end
    if fn then pcall(fn, kind, a, b, c, d, e, f, g) end
  end

  -- ===== 社交状态 =====
  local function nameOf(pid, m)
    m = m or S.match
    if not m then return nil end
    local nm = m.names and m.names[pid]
    if nm and nm ~= '' then return nm end
    return 'P' .. tostring(pid)
  end

  local function expireSocial(t)
    local ms = S.social.markers
    for k, mk in pairs(ms) do
      if (mk.expiresAt or 0) <= t then ms[k] = nil end
    end
    local count = 0; for _ in pairs(ms) do count = count + 1 end
    S.social.markerCount = count
    local list = S.social.messages
    local i = 1
    while i <= #list do
      if (list[i].expiresAt or 0) <= t then table.remove(list, i) else i = i + 1 end
    end
  end

  local function addMarker(evt, t)
    local ms = S.social.markers
    ms[evt.from] = { from = evt.from, name = evt.name, board = evt.board, col = evt.col,
      row = evt.row or 0, group = evt.group or 0, colorIdx = evt.colorIdx or 0,
      at = t, ttl = opts.markerTtl, expiresAt = t + opts.markerTtl, round = evt.round }
    -- 最多 maxMarkers：按 at 淘汰最旧
    local keys = {}
    for k, mk in pairs(ms) do keys[#keys + 1] = k end
    if #keys > opts.maxMarkers then
      table.sort(keys, function(x, y) return (ms[x].at or 0) < (ms[y].at or 0) end)
      while #keys > opts.maxMarkers do
        local k = table.remove(keys, 1)
        ms[k] = nil
      end
    end
    local count = 0; for _ in pairs(ms) do count = count + 1 end
    S.social.markerCount = count
  end

  local function addMessage(evt, t)
    local list = S.social.messages
    list[#list + 1] = { from = evt.from, name = evt.name, kind = evt.kind, msgId = evt.msgId,
      kindCode = evt.kindCode, msgCode = evt.msgCode, at = t, ttl = opts.emoteTtl,
      expiresAt = t + opts.emoteTtl, round = evt.round }
    while #list > opts.maxMessages do table.remove(list, 1) end
  end

  -- ===== RUN 启动/停止 =====
  local function reportCombat(final)
    local st=S.engine and S.engine._active
    if EL and EL.report and st and st.combat then
      local m=S.match
      local tag=m and table.concat({m.id,m.round or 1,m.mode or 0,#(m.players or {})},'/') or 0
      EL.report(st.combat,log,tag,final)
    end
  end
  local function releaseRun(reason)
    if S.engine then
      reportCombat('leave')
      local ok, err = pcall(S.engine.finish, S.engine)
      if not ok then log('arena finish error :: ' .. tostring(err)) end
      S.engine = nil
    end
    S.locked = false
    S.started = false
    S.needFull = false
    S.syncing = false
    S.resyncPending = false
    S.fullActive = false
    S.fullOut = nil
    S.fullIdx = 0
    S.fullTicksCur = 0
    S.pendingEvents = {}
  end

  local sendResync
  local function startHost(m)
    if not createEngine() then return false, 'no-arena' end
    local arg = engineMatchArg(m)
    local ok, res, why = pcall(S.engine.begin, S.engine, arg)
    if not ok then
      log('arena begin error :: ' .. tostring(res))
      return false, 'begin-error'
    end
    local beginSnap = nil
    if res == false then
      -- 旧引擎若仍挂活动场：先 finish 再 begin 一次（正常情况下 reset 已 finish）
      pcall(S.engine.finish, S.engine)
      local ok2, res2, why2 = pcall(S.engine.begin, S.engine, arg)
      if not ok2 or res2 == false then
        log('arena begin failed :: ' .. tostring(why or why2))
        return false, why or why2 or 'begin-failed'
      end
      beginSnap = why2
    else
      beginSnap = why -- arena:begin 成功返回 (true, snapshot)
    end
    S.phase = M.PHASE.HOST
    S.started = true
    S.locked = true
    S.orphan = false
    S.fbQueue = {}; S.fbEnded = false
    S.hostSnap = (type(beginSnap) == 'table') and beginSnap or nil
    S.endSeen = false; S.endResult = nil; S.endPacketSent = false; S.settleSent = false
    S.needFull = true; S.lastFullSentT = nil; S.lastSettleT = nil; S.lastEndSentT = nil
    S.peer = {}; S.offline = {}; S.prevPlayers = {}
    for i = 1, #m.players do S.prevPlayers[m.players[i]] = true end
    S.stats.hostStarts = S.stats.hostStarts + 1
    S.fullActive = false; S.fullOut = nil; S.fullIdx = 0; S.fullTicksCur = 0
    S.pendingEvents = {}; S.txLeft = 0; S.txBlocked = false; S.rr = 1; S.lastHbT = nil
    S.resyncBackoff = nil
    txResetTokens()
    log('arena host start id=' .. tostring(m.id) .. ' round=' .. tostring(m.round) .. ' players=' .. tostring(#m.players))
    return true
  end

  local function startMirror(m, spectator)
    S.phase = spectator and M.PHASE.SPECTATOR or M.PHASE.MIRROR
    S.started = true
    S.locked = true
    S.orphan = false
    S.synced = false; S.syncing = false; S.needFull = true
    S.stateLastSeq = nil; S.lastFullSeq = nil
    S.endSeen = false; S.endResult = nil; S.endSeq = nil; S.endAnnounced = false
    S.fbQueue = {}; S.fbEnded = false
    S.lastHostPacketT = nil; S.lastResyncSentT = nil
    S.startedT = now()
    resetMirrorState()
    S.lastResyncSentT = now()
    S.stats.resyncSent = S.stats.resyncSent + 1
    if spectator then S.stats.spectatorStarts = S.stats.spectatorStarts + 1
    else S.stats.mirrorStarts = S.stats.mirrorStarts + 1 end
    emitOther(W.KIND.RESYNC, m.id, m.round, W.RESYNC_REASON.start, 0, 0, 0, 0, 0)
    log('arena ' .. (spectator and 'spectator' or 'mirror') .. ' start id=' .. tostring(m.id) .. ' round=' .. tostring(m.round))
    return true
  end

  local function startRun(m)
    local me = myId()
    local participant = (me > 0) and inList(m.players, me)
    local spect = nil
    if type(spec.isSpectator) == 'function' then
      local ok, r = pcall(spec.isSpectator)
      if ok then spect = (r == true) end
    end
    if spect == nil then spect = not participant end
    -- 新一轮：清社交/视图残留
    S.social.markers = {}; S.social.markerCount = 0; S.social.messages = {}
    S.recentEvents = {}
    if me <= 0 then
      S.phase = M.PHASE.IDLE; S.started = false; S.locked = false
      return true, 'wait-self'
    end
    if participant and me == m.host then
      return startHost(m)
    elseif participant then
      return startMirror(m, false)
    elseif spect then
      return startMirror(m, true)
    end
    S.phase = M.PHASE.IDLE; S.started = false; S.locked = false
    log('arena idle: self=' .. tostring(me) .. ' not participant/spectator')
    return true, 'idle'
  end

  local function setOf(list)
    local s = {}
    for i = 1, #list do s[list[i]] = true end
    return s
  end

  -- ===== 公共方法：setMatch / release =====
  function S:release(reason)
    releaseRun(reason or 'manual')
    S.match = nil; S.matchId = nil; S.round = nil
    S.phase = M.PHASE.IDLE; S.started = false; S.locked = false; S.orphan = false
    S.hostSnap = nil
    resetRoundState()
  end

  function S:setMatch(match)
    local me = myId()
    if match == nil then
      if S.match then
        releaseRun('match-cleared')
        S.match = nil; S.matchId = nil; S.round = nil
        S.phase = M.PHASE.IDLE; S.started = false; S.locked = false; S.orphan = false
        resetRoundState()
      end
      return true, 'cleared'
    end
    local m = copyMatch(match)
    if not m then return false, 'invalid-match' end
    local cur = S.match
    local same = cur and cur.id == m.id and cur.round == m.round

    -- 单场不变式：当前场仍在 RUN/未释放时，拒绝另一场（零改动）
    if cur and S.locked and not same then
      S.stats.secondMatchRejected = S.stats.secondMatchRejected + 1
      log('arena second match rejected id=' .. tostring(m.id) .. ' active=' .. tostring(cur.id))
      return false, 'match-active'
    end

    if cur and same and S.locked then
      local oldHost = cur.host
      local oldPlayers = cur.players
      local oldStage = cur.stage
      S.match = m
      S.matchId = m.id; S.round = m.round
      -- 1) 阶段离开 RUN（SETTLE/PLAY/VOTE）：停引擎、保留最后视图/结果
      if m.stage ~= 'RUN' then
        releaseRun('stage-' .. tostring(m.stage))
        S.phase = M.PHASE.DONE
        S.started = false; S.locked = false
        return true, 'stopped'
      end
      -- 2) host 变更（服务端在 RUN 中 host 离开会直接 SETTLE；这里兜底）
      if m.host ~= oldHost then
        S.stats.hostLost = S.stats.hostLost + 1
        log('arena host changed ' .. tostring(oldHost) .. '->' .. tostring(m.host) .. ' (migration unsupported)')
        if oldHost == me or S.phase == M.PHASE.HOST then
          releaseRun('host-left')
          S.phase = M.PHASE.DONE
          S.started = false; S.locked = false
          S.orphan = true
          notifyOrphan('host-left')
          return true, 'host-left'
        end
        S.orphan = true
        S.needFull = false
        notifyOrphan('host-changed')
        return true, 'host-changed'
      end
      -- 3) 我方作为 host 被移出 players（离开）
      if S.phase == M.PHASE.HOST and not inList(m.players, me) then
        S.stats.hostLost = S.stats.hostLost + 1
        releaseRun('host-left')
        S.phase = M.PHASE.DONE
        S.started = false; S.locked = false; S.orphan = true
        notifyOrphan('host-left')
        return true, 'host-left'
      end
      -- 4) 玩家集合变化：host 同步给 arena setOffline（掉线/回归）
      if S.phase == M.PHASE.HOST and S.engine then
        local newSet = setOf(m.players)
        for i = 1, #oldPlayers do
          local p = oldPlayers[i]
          if not newSet[p] then
            S.offline[p] = true
            S.peer[p] = nil
            local ok, res, why = pcall(S.engine.setOffline, S.engine, p, true)
            if not ok or res == false then log('arena setOffline true fail p=' .. tostring(p) .. ' :: ' .. tostring(why or res)) end
          end
        end
        for i = 1, #m.players do
          local p = m.players[i]
          if S.offline[p] then
            S.offline[p] = nil
            S.peer[p] = nil
            local ok, res, why = pcall(S.engine.setOffline, S.engine, p, false)
            if not ok or res == false then log('arena setOffline false fail p=' .. tostring(p) .. ' :: ' .. tostring(why or res)) end
          end
        end
        S.prevPlayers = newSet
      end
      return true, 'updated'
    end

    -- 未锁定：同一轮（等待 RUN 或已 SETTLE 保留视图）
    if cur and same then
      S.match = m
      S.matchId = m.id; S.round = m.round
      if m.stage ~= 'RUN' then
        -- 已结束的同一轮（如 SETTLE 持续快照）：只更新元数据，保留视图/结果
        return true, 'meta'
      end
      if S.phase == M.PHASE.IDLE or S.phase == M.PHASE.DONE then
        -- 新一场 RUN 开始（round 递增通常走下面的新场分支；这里处理同轮 PLAY→RUN 或 selfId 迟到）
        resetRoundState()
        S.phase = M.PHASE.IDLE
        local ok, why = startRun(m)
        return ok, why
      end
      return true, 'meta'
    end

    -- 新场/新轮：释放旧场、清旧状态；第二场仅在它未锁定（SETTLE/已释放）时才允许
    releaseRun('new-match')
    resetRoundState()
    S.match = m
    S.matchId = m.id; S.round = m.round
    S.phase = M.PHASE.IDLE; S.started = false; S.locked = false; S.orphan = false
    if m.stage == 'RUN' then
      local ok, why = startRun(m)
      if not ok then return false, why end
      return true, 'adopted'
    end
    return true, 'adopted-idle'
  end

  -- ===== 输入 =====
  function S:input(action, arg)
    local m = S.match
    if not m or not S.started or S.orphan then return false, 'inactive' end
    if S.phase ~= M.PHASE.HOST and S.phase ~= M.PHASE.MIRROR then
      return false, (S.phase == M.PHASE.SPECTATOR and 'spectator' or 'inactive')
    end
    if S.endSeen then return false, 'ended' end
    local me = myId()
    if not inList(m.players, me) then return false, 'not-player' end
    if m.stage ~= 'RUN' then return false, 'stage' end
    local code, name
    if type(action) == 'number' then
      code = W.toint(action); name = W.ACT_NAME[code]
    else
      local a = tostring(action or '')
      a = W.ACT_ALIAS[a] or a
      code = W.ACT[a]; name = (code and W.ACT_NAME[code]) or nil
    end
    if not code or code == 0 or not name then return false, 'bad-action' end
    -- 所有设备的游戏动作汇入这里。抬键、观战和网络控制包不参与。
    local at = now()
    local gate = (code >= 1 and code <= 7) or name == 'hold2'
    local timing=CFG.NUM and CFG.NUM.TACTIC or {}
    local cd=name=='soft' and (timing.DROP or .10) or name=='hard' and (timing.HARD_GAP or .12) or .2
    local combat=(S.hostSnap or S.m or {}).combat
    if gate and combat and combat.stop>0 then return false,'freeze' end
    if combat and gate and name~='skill' then
      if S.phase==M.PHASE.HOST then
        for _,grp in ipairs(S.hostSnap.groups) do
          if inList(grp.players,me) then
            if (combat.boards[grp.board].chill or 0)>0 then return false,'iced' end
            if not grp.piece then return false,'no-piece' end
            break
          end
        end
      else
        local grp=mirrorOwnGroup(me)
        if grp then
          if (combat.boards[grp.board].chill or 0)>0 then return false,'iced' end
          local slots=S.m.pieces and S.m.pieces[grp.board]
          if not (slots and slots[grp.slot]) then return false,'no-piece' end
        end
      end
    end
    if gate and at + 1e-8 < (S.inputReady[code] or -1) then return false, 'cooldown' end
    if S.phase == M.PHASE.HOST then
      if not S.engine then return false, 'no-engine' end
      local ok, res, why = pcall(S.engine.input, S.engine, me, name, arg, { matchId = m.id, round = m.round })
      if not ok then
        log('arena local input error :: ' .. tostring(res))
        return false, 'input-error'
      end
      S.stats.inputs = S.stats.inputs + 1
      if res == false then
        S.stats.inputRejected = S.stats.inputRejected + 1
        return false, why or 'rejected'
      end
      if gate then S.inputReady[code] = at + cd end
      return true
    end
    -- v6.91：镜像技能未就绪时本地给失败音（纯表现；输入仍照旧发主机裁决，不改协议）。
    -- 镜像收不到 input 事件的回执，只能用当前已同步的组状态判定；未知时宁可不提示。
    if name == 'skill' then
      local can, grp = mirrorCastState(me)
      if can == false and grp then
        pushFb({ type = 'skill-fail', board = grp.board or 1, group = grp.id, player = me,
          localPlayer = true, reason = 'not-ready', source = 'mirror-local' })
      end
    elseif name == 'left' or name == 'right' or name == 'rot' then
      -- 镜像本人撞墙/被挡：以最近同步状态跑同一套 core_arena_board 判定；只影响本地表现，
      -- 输入仍按原样发送（host 仍自行裁决并给 host 端 collide；不新增任何包/字段）。
      if mirrorBlockedPrediction(name, arg) == true then
        local grp = mirrorOwnGroup(me)
        if grp then
          local board = (tonumber(grp.board) == 2) and 2 or 1
          local slot = tonumber(grp.slot) or 1
          local p = S.m and S.m.pieces and S.m.pieces[board] and S.m.pieces[board][slot]
          pushFb({ type = 'collide', board = board, group = grp.id, player = me,
            localPlayer = true, cells = fbCells(p and p.cells), action = name,
            source = 'mirror-local' })
        end
      end
    end
    local ok = emitOther(W.KIND.INPUT, m.id, m.round, code, W.clamp(arg or 0, 0, W.MAX_30), 0, 0, 0, 0)
    if ok then
      if gate then S.inputReady[code] = at + cd end
      S.stats.inputsSent = S.stats.inputsSent + 1
    end
    return ok, (ok and nil or 'send-fail')
  end

  function S:setOffline(player, offline)
    player = W.toint(player)
    offline = offline and true or false
    if S.phase ~= M.PHASE.HOST or not S.engine then return false, 'not-host' end
    if offline then S.offline[player] = true; S.peer[player] = nil
    else S.offline[player] = nil; S.peer[player] = nil end
    local ok, res, why = pcall(S.engine.setOffline, S.engine, player, offline)
    if not ok then log('arena setOffline error :: ' .. tostring(res)); return false, 'error' end
    return res ~= false, why
  end

  -- ===== 社交：出站 =====
  function S:sendRaw(kind, a, b, c, d, e, f, g)
    if type(kind) == 'table' then
      local p = kind
      return S:sendRaw(p.kind, p.a, p.b, p.c, p.d, p.e, p.f, p.g)
    end
    local k = W.toint(kind)
    local m = S.match
    -- 53 MARK 需要 e=match.round（服务端 12-14 更新：e 用当前轮，0 视为无效）
    if k == W.KIND.C_MARK and m then
      local ee = W.toint(e or 0)
      if ee == 0 then e = m.round end
      return emitOther(k, a, b, c, d, e, 0, 0)
    end
    return emitOther(k, a, b, c, d, e, f, g)
  end

  function S:sendSocial(evt)
    if type(evt) ~= 'table' then return false, 'bad-evt' end
    local m = S.match
    local me = myId()
    if not m or not S.started or S.orphan or S.match.stage ~= 'RUN' then return false, 'inactive' end
    if S.endSeen then return false, 'ended' end
    local t = now()
    local ty = evt.type
    if ty == 'mark' then
      if S.phase ~= M.PHASE.HOST and S.phase ~= M.PHASE.MIRROR then return false, 'spectator' end
      if not inList(m.players, me) then return false, 'not-player' end
      if S.social.lastMarkAt and (t - S.social.lastMarkAt) < opts.markCooldown then return false, 'rate' end
      local gid, team = groupOfPlayer(m.players, m.mode, me,EL)
      local board = (m.mode == 1) and team or 1
      local cols = 10
      if S.hostSnap and S.hostSnap.boards and S.hostSnap.boards[board] then cols = S.hostSnap.boards[board].cols or 10
      elseif S.m and S.m.cols[board] then cols = S.m.cols[board] end
      local col = W.toint(evt.col or 0)
      if col < 1 or col > cols then return false, 'bad-col' end
      local row = W.toint(evt.row or 0)
      if row < 0 or row > 20 then return false, 'bad-row' end
      local g = W.toint(evt.group or 0)
      if g == 0 then g = gid end
      local w = { W.packSocialC2S({ type = 'mark', board = board, col = col, row = row, group = g }) }
      local ok = emitOther(w[1], w[2], w[3], w[4], w[5], m.round, 0, 0)
      if not ok then return false, 'send-fail' end
      S.social.lastMarkAt = t
      S.stats.socialSent = S.stats.socialSent + 1
      local echo = { type = 'mark', from = me, name = nameOf(me, m), board = board, col = col,
        row = row, group = g, colorIdx = 0, at = t, round = m.round, localEcho = true }
      if opts.localEcho then
        addMarker(echo, t)
        deliverSocialEvt(echo)
      end
      return true, echo
    elseif ty == 'emote' then
      local kc = W.toint(evt.kindCode or 0)
      local mc = W.toint(evt.msgCode or 0)
      if mc == 0 then mc = W.EMOTE_MSG_CODE[evt.msgId or evt.msg or ''] or W.toint(evt.code or 0) end
      if kc == 0 then kc = W.EMOTE_KIND_CODE[evt.kind or ''] or (mc > 0 and (W.EMOTE_MSG_KIND[mc] or 0)) or 0 end
      if kc == 0 or mc == 0 then return false, 'bad-emote' end
      if S.social.lastEmoteAt and (t - S.social.lastEmoteAt) < opts.emoteCooldown then return false, 'rate' end
      local w = { W.packSocialC2S({ type = 'emote', kindCode = kc, msgCode = mc }) }
      local ok = emitOther(w[1], w[2], w[3], 0, 0, 0, 0, 0)
      if not ok then return false, 'send-fail' end
      S.social.lastEmoteAt = t
      S.stats.socialSent = S.stats.socialSent + 1
      local echo = { type = 'emote', from = me, name = nameOf(me, m), kindCode = kc, msgCode = mc,
        kind = W.EMOTE_KIND[kc], msgId = W.EMOTE_MSG[mc], code = mc, at = t, round = m.round, localEcho = true }
      if opts.localEcho then
        addMessage(echo, t)
        deliverSocialEvt(echo)
      end
      return true, echo
    end
    return false, 'unsupported'
  end

  -- ===== 社交：入站（69/70）=====
  local function handleSocialS2C(kind, pktFrom, a, b, c, d, e, f, g)
    local m = S.match
    local me = myId()
    if not m or not S.started or S.orphan then S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'inactive' end
    local t = now()
    local sender = W.toint(a)
    if sender == 0 then sender = W.toint(pktFrom) end
    if sender == 0 then S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'bad-sender' end
    if sender == me then S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'self' end
    if kind == W.KIND.S_MARK then
      if m.stage ~= 'RUN' then S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'stage' end
      if S.phase == M.PHASE.SPECTATOR then S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'spectator' end
      if not inList(m.players, sender) then S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'not-player' end
      local sTeam = teamOfPlayer(m.players, m.mode, sender)
      local myTeam = teamOfPlayer(m.players, m.mode, me)
      if m.mode == 1 and sTeam ~= myTeam then S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'other-team' end
      local board = W.toint(b)
      local sBoard = (m.mode == 1) and sTeam or 1
      if board ~= sBoard then S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'board' end
      local cols = 10
      if S.hostSnap and S.hostSnap.boards and S.hostSnap.boards[board] then cols = S.hostSnap.boards[board].cols or 10
      elseif S.m and S.m.cols[board] then cols = S.m.cols[board] end
      local col = W.toint(c); local row = W.toint(d)
      -- 同队零列 = 搭档提醒。绝不进入落点缓存，只有实际搭档的当前轮消息交给分工层。
      if col == 0 and row >= 1 and row <= 7 and W.toint(e) == m.id*32 + m.round then
        if groupOfPlayer(m.players,m.mode,sender,EL) ~= groupOfPlayer(m.players,m.mode,me,EL) then
          S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'other-group'
        end
        deliverSocialWire(kind, sender, b, c, d, e, f, g)
        S.stats.socialRecv = S.stats.socialRecv + 1
        return true
      end
      if col < 1 or col > cols or row > 20 then S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'bad-coord' end
      local group = W.toint(e); local colorIdx = W.toint(f)
      if group == 0 then local gid = groupOfPlayer(m.players, m.mode, sender,EL); group = gid end
      if colorIdx == 0 then
        for _, gr in ipairs(S.m and S.m.groups or {}) do
          if gr.players and inList(gr.players, sender) then colorIdx = gr.colorIdx or 0 break end
        end
      end
      local evt = { type = 'mark', from = sender, name = nameOf(sender, m), board = board, col = col,
        row = row, group = group, colorIdx = colorIdx, at = t, round = m.round }
      addMarker(evt, t)
      S.stats.socialRecv = S.stats.socialRecv + 1
      deliverSocialWire(kind, sender, b, c, d, e, f, g)
      return true
    elseif kind == W.KIND.S_EMOTE then
      if m.stage ~= 'RUN' then S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'stage' end
      local kc = W.toint(b); local mc = W.toint(c)
      if kc < 1 or kc > 5 or mc < 1 or mc > 6 then S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'bad-emote' end
      local evt = { type = 'emote', from = sender, name = nameOf(sender, m), kindCode = kc, msgCode = mc,
        kind = W.EMOTE_KIND[kc], msgId = W.EMOTE_MSG[mc], code = mc, at = t, round = m.round }
      addMessage(evt, t)
      S.stats.socialRecv = S.stats.socialRecv + 1
      deliverSocialWire(kind, sender, b, c, d, e, f, g)
      return true
    end
    return false
  end

  -- ===== 索引入站（比赛包）=====
  local function handleInput(from, seq, c, d)
    local m = S.match
    if S.phase ~= M.PHASE.HOST then return false, 'not-host' end
    if not inList(m.players, from) then S.stats.badSender = S.stats.badSender + 1; return false, 'not-player' end
    if from == m.host then S.stats.badSender = S.stats.badSender + 1; return false, 'host-input' end
    if not S.engine or S.endSeen then return false, 'ended' end
    local peer = S.peer[from]
    if peer and peer.lastSeq and seq <= peer.lastSeq then
      if S.offline[from] then
        -- 掉线重连后 seq 从低处重来：RESYNC 之外的兜底
        S.peer[from] = { lastSeq = seq }
        S.offline[from] = nil
        pcall(S.engine.setOffline, S.engine, from, false)
      else
        S.stats.staleSeq = S.stats.staleSeq + 1
        return false, 'stale-seq'
      end
    else
      S.peer[from] = S.peer[from] or {}
      S.peer[from].lastSeq = seq
    end
    local input = W.unpackInput(c, d)
    if not input.action then S.stats.badAction = S.stats.badAction + 1; return false, 'bad-action' end
    local arg = input.arg ~= 0 and input.arg or nil
    local ok, res, why = pcall(S.engine.input, S.engine, from, input.action, arg, { matchId = m.id, round = m.round })
    if not ok then log('arena remote input error :: ' .. tostring(res)); return false, 'input-error' end
    S.stats.inputs = S.stats.inputs + 1
    if res == false then
      S.stats.inputRejected = S.stats.inputRejected + 1
      return false, why or 'rejected'
    end
    return true
  end

  local function handleResync(from, seq, c)
    if S.phase ~= M.PHASE.HOST then return false, 'not-host' end
    if not S.engine then return false, 'no-engine' end
    -- 重连/新会话：以该包 seq 重置对端序号基线；清离线态（同组有在线队友才会恢复）
    S.peer[from] = { lastSeq = seq }
    if S.offline[from] then
      S.offline[from] = nil
      local ok, res, why = pcall(S.engine.setOffline, S.engine, from, false)
      if not ok or res == false then log('arena resync setOffline false rejected p=' .. tostring(from) .. ' :: ' .. tostring(why or res)) end
    end
    if not S.fullActive then S.resyncPending = true end
    S.stats.resyncReq = S.stats.resyncReq + 1
    log('arena resync req from=' .. tostring(from) .. ' reason=' .. tostring(c))
    return true
  end

  -- 房主终局前的最后一包统计与 END 共用队伍顺序，旁观镜像不按本机视角改写。
  local function finalStats(r,snap)
    local c=snap and snap.combat
    if not c or not EL then return end
    r.goal,r.deathmatch=c.goal,c.deathmatch
    r.tally=EL.stats(c,r.lines1 and {r.lines1,r.lines2})
    if r.health then r.tally[1][1],r.tally[2][1]=r.health[1],r.health[2] end
  end
  local function normalizeResult(raw, snap)
    if not raw then return nil end
    local r = { winner = raw.winner, reason = raw.reason, draw = raw.draw, board = raw.board,
      loserTeam = raw.loserTeam, group = raw.group, at = raw.at, clockLeft = raw.clockLeft }
    local s1, s2, l1, l2 = 0, 0, 0, 0
    if raw.scores then s1 = tonumber(raw.scores[1]) or 0; s2 = tonumber(raw.scores[2]) or 0 end
    if raw.lines then l1 = tonumber(raw.lines[1]) or 0; l2 = tonumber(raw.lines[2]) or 0 end
    if (s1 == 0 and s2 == 0) and snap and snap.teams then
      s1 = tonumber(snap.teams[1] and snap.teams[1].score) or 0
      s2 = tonumber(snap.teams[2] and snap.teams[2].score) or 0
      l1 = tonumber(snap.teams[1] and snap.teams[1].lines) or 0
      l2 = tonumber(snap.teams[2] and snap.teams[2].lines) or 0
    end
    if snap and snap.combat then
      local b=snap.combat.boards
      r.health={b[1].hp,b[2].hp}
    end
    r.score1, r.score2, r.lines1, r.lines2 = s1, s2, l1, l2
    finalStats(r,snap)
    return r
  end

  -- ===== 镜像：应用 FULL/STATE/END =====
  -- v6.92 原子重同步：FULL 头只构建 staging（S.mPending），live S.m 保留上一好帧直到 SYNC_DONE。
  local function resetMirrorFromFull(h)
    local cols = { [1] = h.cols[1] or 10, [2] = h.cols[2] or 10 }
    local rows = { [1] = h.rows[1] or 20, [2] = h.rows[2] or 20 }
    S.mPending = {
      cols = cols, rows = rows,
      cells = { [1] = newCells(rows[1], cols[1]), [2] = newCells(rows[2], cols[2]) },
      groups = {}, groupOrder = {}, slotMap = { [1] = {}, [2] = {} },
      pieces = { [1] = {}, [2] = {} }, ghosts = { [1] = {}, [2] = {} },
      clock = { left = h.clock.left or 0, limit = h.clock.limit or 0 },
      result = nil, events = {}, eventSeq = 0,
    }
  end

  local function applyStateSub(c, d, e, f, g, t)
    local sub = W.toint(c) & 15
    -- v6.92：FULL 同步期间写入 staging（S.mPending），SYNC_DONE 才原子切换；live 保持上一好帧
    local staging = S.mPending ~= nil
    local m = staging and S.mPending or S.m
    if sub == W.SUB.ROW then
      local board = ((W.toint(c) >> 4) & 1) + 1
      local cols = m.cols[board] or 10
      local parsed = W.unpackRowSub(c, d, e, f, g, cols)
      if parsed.board == board then
        for r, row in pairs(parsed.rows) do
          if r >= 1 and r <= (m.rows[board] or 20) then m.cells[board][r] = row end
        end
      end
      -- ROW.c bits12..15 静默锁槽位掩码（旧包高位为 0 → 无标记；只读，不改 rows/状态）
      if not staging then feedMirrorRowMeta(board, (W.toint(c) >> 12) & 15) end
    elseif sub == W.SUB.ROWX then
      local board = ((W.toint(c) >> 4) & 1) + 1
      local cols = m.cols[board] or 10
      local parsed = W.unpackRowsDense(c, d, e, f, g, cols)
      if parsed.board == board then
        for r, row in pairs(parsed.rows) do
          if r >= 1 and r <= (m.rows[board] or 20) then m.cells[board][r] = row end
        end
      end
    elseif sub == W.SUB.PIECE then
      local parsed = W.unpackPieceSub(c, d, e, f, g)
      local board = parsed.board
      local slots = {}
      for s = 1, 4 do
        local w = parsed.words[s]
        if w and w ~= 0 then
          slots[s] = W.unpackPiece(w, { xShift = parsed.shifts and parsed.shifts[s] or 0 })
        end
      end
      if not staging then
        local oldSlots = m.pieces[board] or {}
        feedMirrorPiece(board, oldSlots, slots)
      end
      m.pieces[board] = slots
      if parsed.ghostInPiece then
        -- v6.92 投影随 PIECE 捎带：整体替换该盘 ghost（槽位 y=0 即无投影；x 已按真实锚还原）。
        -- 4 槽/ghost 与块不匹配时 wire 不置 bit17（ghostInPiece=false），仍由独立 GHOST 子包更新。
        local ng = {}
        if parsed.ghosts then
          for s = 1, 4 do
            local gh = parsed.ghosts[s]
            if gh then ng[s] = { x = gh.x, y = gh.y } end
          end
        end
        m.ghosts[board] = ng
      end
    elseif sub == W.SUB.GROUP then
      local grp = W.unpackGroup(c, d, e, f, g)
      if grp and grp.id and grp.id > 0 then
        m.groups[grp.id] = grp
        local ord = m.groupOrder
        local found = false
        for i = 1, #ord do if ord[i] == grp.id then found = true break end end
        if not found then ord[#ord + 1] = grp.id; table.sort(ord) end
        m.slotMap[grp.board] = m.slotMap[grp.board] or {}
        m.slotMap[grp.board][grp.slot] = grp.id
      end
    elseif sub == W.SUB.GHOST then
      local parsed = W.unpackGhostSub(c, d, e)
      local board = parsed.board
      local gs = {}
      for s = 1, 4 do gs[s] = parsed.ghosts[s] end
      m.ghosts[board] = gs
    elseif sub == W.SUB.CLOCK then
      local cl = W.unpackClockSub(c)
      m.clock.left = cl.left; m.clock.limit = cl.limit; m.clock.pending = nil
    elseif EW and sub>=9 and sub<=14 then
      EW.apply(m,EL,c,d,e,f,g)
      if sub==13 and S.endResult then finalStats(S.endResult,m) end
    elseif sub == W.SUB.EVENT then
      local ev = W.unpackEventSub(c, d, e, f, g)
      ev.round = S.match and S.match.round; ev.at = t
      -- 事件是即时的表现反馈：始终记到 live 镜像（staging 期间也不延迟）
      local live = S.m
      live.events[#live.events + 1] = ev
      S.recentEvents[#S.recentEvents + 1] = ev
      feedMirrorEvent(ev)
      notifyEvent(ev, t)
    end
  end

  local sendResync = function(reason, force)
    if not S.match then return false end
    S.needFull = true
    local t = now()
    if not force and S.lastResyncSentT and (t - S.lastResyncSentT) < opts.resyncEvery then return false end
    S.lastResyncSentT = t
    S.stats.resyncSent = S.stats.resyncSent + 1
    local w = (type(reason) == 'number') and W.clamp(reason, 1, 15) or (W.RESYNC_REASON[reason or 'manual'] or W.RESYNC_REASON.manual)
    return emitOther(W.KIND.RESYNC, S.match.id, S.match.round, w, 0, 0, 0, 0, 0)
  end

  local function handleState(kind, seq, c, d, e, f, g, t)
    if kind == W.KIND.FULL then
      if S.stateLastSeq and seq <= S.stateLastSeq then S.stats.staleSeq = S.stats.staleSeq + 1; return false, 'stale-seq' end
      if S.lastFullSeq and seq <= S.lastFullSeq then S.stats.staleSeq = S.stats.staleSeq + 1; return false, 'stale-full' end
      S.lastFullSeq = seq; S.stateLastSeq = seq
      S.syncing = true; S.synced = false; S.needFull = false
      S.stats.synced = false
      S.syncStartT = t
      S.lastHostPacketT = t
      S.stats.fullRecv = S.stats.fullRecv + 1
      resetMirrorFromFull(W.unpackFullHeader(c, d)) -- 仅写 S.mPending；live S.m 不动
      return true
    elseif kind == W.KIND.STATE then
      if S.needFull or S.stateLastSeq == nil then
        S.stats.stateIgnored = S.stats.stateIgnored + 1
        -- v6.92：退避重请统一由 mirrorTick 负责（不再每条被忽略的包都尝试 RESYNC）
        return false, 'need-full'
      end
      if seq <= S.stateLastSeq then S.stats.staleSeq = S.stats.staleSeq + 1; return false, 'stale-seq' end
      if seq ~= S.stateLastSeq + 1 then
        S.stats.gap = S.stats.gap + 1
        S.needFull = true; S.syncing = false; S.synced = false; S.stateLastSeq = nil
        S.stats.synced = false
        S.mPending = nil; S.syncStartT = nil
        S.resyncBackoff = nil
        sendResync('gap', true)
        S.resyncBackoff = math.min(tonumber(opts.resyncMax) or 3.0, (tonumber(opts.resyncEvery) or 0.4) * 2)
        return false, 'gap'
      end
      S.stateLastSeq = seq
      S.lastHostPacketT = t
      local sub = W.toint(c) & 15
      if sub == W.SUB.SYNC_DONE then
        if S.mPending then
          S.m = S.mPending
          S.mPending = nil
          if S.endSeen and S.endResult then S.m.result = S.endResult end
          resetMirrorFx()
          S.stats.fullDone = (S.stats.fullDone or 0) + 1 -- 镜像提交计数（host 侧同名字段=流式发完次数）
        end
        S.syncing = false; S.synced = true; S.stats.synced = true
        S.syncStartT = nil
        S.resyncBackoff = nil
      else
        applyStateSub(c, d, e, f, g, t)
      end
      return true
    elseif kind == W.KIND.ENDPKT then
      if S.endSeq and seq <= S.endSeq then S.stats.staleSeq = S.stats.staleSeq + 1; return false, 'stale-end' end
      S.endSeq = seq
      S.lastHostPacketT = t
      local res = W.unpackEnd(c, d, e, f, g)
      finalStats(res,S.mPending or S.m)
      res.round = S.match.round
      S.endSeen = true
      if S.m then S.m.result = res end -- v6.92：END 可能早于首个 FULL 到达（S.m 尚为 nil）
      S.endResult = res
      S.stats.endRecv = S.stats.endRecv + 1
      if not S.endAnnounced then S.endAnnounced = true; notifyEnd(res) end
      -- 同步中（FULL 流式）不重复请求；未同步且不在同步才补请
      if not S.synced and not S.syncing then sendResync('gap', false) end
      return true
    end
    return false
  end

  -- ===== 入站总入口 =====
  function S:onRelay(pkt)
    if type(pkt) ~= 'table' then return false, 'bad-pkt' end
    local from = W.toint(pkt.from)
    local seq = W.toint(pkt.seq)
    local kind = W.toint(pkt.kind)
    local a = W.toint(pkt.a)
    local b = W.toint(pkt.b)
    local c = W.toint(pkt.c)
    local d = W.toint(pkt.d)
    local e = W.toint(pkt.e)
    local f = W.toint(pkt.f)
    local g = W.toint(pkt.g)
    S.stats.packetsRecv = S.stats.packetsRecv + 1
    S.stats.byKindRecv[kind] = (S.stats.byKindRecv[kind] or 0) + 1
    -- 1) 社交 S2C 69/70（无 matchId/round 头；服务端按当前场转发）
    if kind == W.KIND.S_MARK or kind == W.KIND.S_EMOTE then
      return handleSocialS2C(kind, from, a, b, c, d, e, f, g)
    end
    if W.isSocialKind(kind) then return false, 'ignored-kind' end -- C2S 53/54 回显等
    if not W.isMatchKind(kind) then
      S.stats.ignoredKind = S.stats.ignoredKind + 1
      return false, 'ignored-kind'
    end
    local m = S.match
    if not m then S.stats.noMatch = S.stats.noMatch + 1; return false, 'no-match' end
    -- 2) 服务端 SETTLE 广播（kind=20）：客户端幂等兜底；无 host 身份要求，但校验 match/round
    if kind == W.KIND.SETTLE then
      if a ~= m.id or b ~= m.round then S.stats.staleRound = S.stats.staleRound + 1; return false, 'stale-round' end
      if S.phase == M.PHASE.HOST then return false, 'host-settle' end
      if S.match.stage ~= 'RUN' and S.match.stage ~= 'SETTLE' then return false, 'bad-stage' end
      if S.endSeen then S.stats.settleDup = S.stats.settleDup + 1; return false, 'dup-settle' end
      local res = W.unpackSettle(c, d, e, f, g)
      finalStats(res,S.mPending or S.m)
      res.round = m.round
      S.endSeen = true; S.endResult = res; S.endAnnounced = true
      if S.m then S.m.result = res end
      S.stats.settleRecv = S.stats.settleRecv + 1
      notifyEnd(res)
      return true
    end
    -- 3) 公共头：a=matchId, b=round（旧场/旧轮丢弃）
    if a ~= m.id or b ~= m.round then
      S.stats.staleRound = S.stats.staleRound + 1
      return false, 'stale-round'
    end
    local me = myId()
    if from == me then S.stats.selfEcho = S.stats.selfEcho + 1; return false, 'self-echo' end
    if kind == W.KIND.INPUT then
      if from == 0 then S.stats.badSender = S.stats.badSender + 1; return false, 'bad-sender' end
      return handleInput(from, seq, c, d)
    elseif kind == W.KIND.RESYNC then
      if from == 0 then S.stats.badSender = S.stats.badSender + 1; return false, 'bad-sender' end
      return handleResync(from, seq, c)
    elseif kind == W.KIND.STATE or kind == W.KIND.FULL or kind == W.KIND.ENDPKT then
      if S.phase ~= M.PHASE.MIRROR and S.phase ~= M.PHASE.SPECTATOR
        and not ((kind == W.KIND.ENDPKT or kind == W.KIND.STATE or kind == W.KIND.FULL) and S.phase == M.PHASE.DONE) then
        return false, 'not-mirror'
      end
      if from ~= m.host then S.stats.badSender = S.stats.badSender + 1; return false, 'not-host' end
      return handleState(kind, seq, c, d, e, f, g, now())
    end
    return false, 'unhandled'
  end

  -- ===== 主机：快照分析/基线 =====
  local function analyzeSnap(snap)
    local byBoard = { [1] = {}, [2] = {} }
    local groups = snap.groups or {}
    for i = 1, #groups do
      local gr = groups[i]
      local b = (tonumber(gr.board) == 2) and 2 or 1
      byBoard[b][#byBoard[b] + 1] = gr
    end
    local pieces = { [1] = {}, [2] = {} }
    for b = 1, 2 do
      for s = 1, 4 do
        local gr = byBoard[b][s]
        if gr and gr.piece then pieces[b][s] = gr.piece end
      end
    end
    return byBoard, pieces
  end

  -- v6.91：GROUP 包的 g 字低 20 位 = 两名玩家 PID（既有语义）；20..22 位顺带 next2Name。
  -- 判脏只比较低 20 位：第二格预览变化绝不能多发 GROUP 包（旧端忽略高位，包数/节奏不变）。
  local function sameGroupG(a, b)
    return ((W.toint(a) & 0xFFFFF) == (W.toint(b) & 0xFFFFF))
  end

  local function ghostWord(gh)
    if not gh then return 0 end
    local x = W.clamp(gh.x or 1, 1, 16)
    local y = W.clamp(gh.y or 1, 1, 32)
    return 1 | (((x - 1) & 15) << 1) | (((y - 1) & 31) << 5)
  end
  -- v6.92 差量基线签名：必须含负锚 shift。仅比 clamp 后的 x 字会让 x=1→0→-1 的纯横移不发生包。
  local function pieceSig(p)
    if not p then return 0 end
    local w = W.packPiece(p)
    if w == 0 then return 0 end
    -- Fengari 只有 32bit 位运算，<<32 会回绕；用 double 乘加（<2^53 精确），Lua53 下数值 == 仍成立
    return w + (W.pieceXShift(p) & 3) * 4294967296
  end
  local function ghostSig(gh)
    if not gh then return 0 end
    local w = ghostWord(gh)
    return w + (W.ghostXShift(gh) & 3) * 65536
  end

  local function resetHostBaseline()
    S.lastRows = { [1] = {}, [2] = {} }
    S.lastPieces = { [1] = { 0, 0, 0, 0 }, [2] = { 0, 0, 0, 0 } }
    S.lastGhosts = { [1] = { 0, 0, 0, 0 }, [2] = { 0, 0, 0, 0 } }
    S.lastGroups = {}
    S.lastClock = nil
    S.lastEmitPieceT = nil; S.lastEmitGhostT = nil; S.lastEmitRowsT = nil; S.lastEmitGroupT = nil
  end

  local function emitEnd(t)
    if not S.endResult then return false end
    local r = S.endResult
    local ec, ed, ee, ef, eg = W.packEnd({ winner = r.winner, reason = r.reason, board = r.board, at = r.at, health = r.health },
      { score1 = r.score1 or 0, score2 = r.score2 or 0, lines1 = r.lines1 or 0, lines2 = r.lines2 or 0 })
    local ok = emitState(W.KIND.ENDPKT, S.match.id, S.match.round, ec, ed, ee, ef, eg)
    if ok then
      S.endPacketSent = true
      S.lastEndSentT = t
      S.stats.endSent = S.stats.endSent + 1
    end
    return ok
  end

  local function emitSettle(t)
    local r = S.endResult or { winner = 0, reason = 'draw', at = 0 }
    local sc, sd, se, sf, sg = W.packSettle({ winner = r.winner, reason = r.reason, board = r.board, at = r.at, health = r.health },
      { score1 = r.score1 or 0, score2 = r.score2 or 0 })
    local ok = emitOther(W.KIND.SETTLE, S.match.id, S.match.round, sc, sd, se, sf, sg)
    if ok then
      S.settleSent = true
      S.lastSettleT = t
      S.stats.settleSent = S.stats.settleSent + 1
    end
    return ok
  end

  -- 全量（v6.92）：构建分帧小批次包序列（不再一次性倾泻）。
  -- 顺序：FULL 头（含 cols/rows/clock）→ 组 → 非零行（ROWX 密集：10 列 3 行/包）→ 活动块 → 落点 → SYNC_DONE。
  -- 全零行不发（接收端 staging 从零盘起，安全）；不再附带独立 CLOCK 子包（头已带 clock）。
  local function buildFullPackets(snap)
    local boards = snap.boards or {}
    local b1 = boards[1] or {}
    local b2 = boards[2] or {}
    local cols1 = W.clamp(b1.cols or 10, 1, 16)
    local cols2 = W.clamp(b2.cols or 10, 1, 16)
    local rows1 = W.clamp(b1.rows or 20, 1, 32)
    local rows2 = W.clamp(b2.rows or 20, 1, 32)
    local clock = snap.clock or { left = 0, limit = 0 }
    local byBoard, piecesBySlot = analyzeSnap(snap)
    local ghostBySlot = { [1] = {}, [2] = {} }
    for b = 1, 2 do
      for s = 1, 4 do
        local gr = byBoard[b][s]
        if gr and gr.ghost then ghostBySlot[b][s] = { x = gr.ghost.x, y = gr.ghost.y } end
      end
    end
    local pk = {}
    local function add(kind, c, d, e, f, g)
      pk[#pk + 1] = { kind = kind, c = c, d = d or 0, e = e or 0, f = f or 0, g = g or 0 }
    end
    local hc, hd = W.packFullHeader(cols1, cols2, rows1, rows2, clock.left or 0, clock.limit or 0)
    add(W.KIND.FULL, hc, hd)
    for b = 1, 2 do
      local list = byBoard[b]
      for s = 1, 4 do
        local gr = list[s]
        if gr then
          local gc, gd, ge, gf, gg = W.packGroup(gr, s, b)
          add(W.KIND.STATE, gc, gd, ge, gf, gg)
        end
      end
    end
    for b = 1, 2 do
      local bd2 = boards[b]
      if bd2 then
        local cols = bd2.cols or 10; local rows = bd2.rows or 20; local cells = bd2.cells or {}
        local maxN = W.maxDenseRows(cols)
        local r = 1
        while r <= rows do
          local w = W.rowWord(cells[r], cols)
          if w == 0 then r = r + 1 else
            local words = { w }
            local r2 = r + 1
            while r2 <= rows and #words < maxN do
              local w2 = W.rowWord(cells[r2], cols)
              if w2 == 0 then break end
              words[#words + 1] = w2
              r2 = r2 + 1
            end
            local c, d, e, f, g = W.packRowsDense(b, r, words, cols)
            add(W.KIND.STATE, c, d, e, f, g)
            r = r2
          end
        end
      end
    end
    for b = 1, 2 do
      local pc, pd, pe, pf, pg = W.packPieceSub(b, piecesBySlot[b])
      add(W.KIND.STATE, pc, pd, pe, pf, pg)
    end
    for b = 1, 2 do
      local has = false
      for s = 1, 4 do if ghostBySlot[b][s] then has = true break end end
      if has then
        local gc, gd, ge = W.packGhostSub(b, ghostBySlot[b])
        add(W.KIND.STATE, gc, gd, ge, 0, 0)
      end
    end
    -- SYNC_DONE 连发两次：单包丢失不会让 staging 永远悬空（第二次在已同步时是幂等 no-op）
    if EW and snap.combat then
      S.elementBase,S.elementQueue={},{}
      EW.encode(snap.combat,S.elementBase,function(c,d,e,f,g) add(W.KIND.STATE,c,d,e,f,g) end)
    end
    add(W.KIND.STATE, W.SUB.SYNC_DONE, 0, 0, 0, 0)
    add(W.KIND.STATE, W.SUB.SYNC_DONE, 0, 0, 0, 0)
    pk[#pk].sameSeq = true -- 第二份 DONE 复用第一份序号（丢第一份→第二份 last+1 直接提交；两份都到→第二份 stale 丢）
    return pk, byBoard, piecesBySlot, ghostBySlot, clock
  end

  -- 基线对齐：FULL 开始时立即对齐（FULL 流式发送期间不把全量当差量重发）
  local function alignHostBaseline(snap, byBoard, piecesBySlot, ghostBySlot, clock)
    local boards = snap.boards or {}
    resetHostBaseline()
    for b = 1, 2 do
      local bd2 = boards[b] or {}
      local cols = bd2.cols or 10; local rows = bd2.rows or 20; local cells = bd2.cells or {}
      for r = 1, rows do S.lastRows[b][r] = W.rowWord(cells[r], cols) end
      for s = 1, 4 do
        local gr = byBoard[b][s]
        local piece = gr and gr.piece
        S.lastPieces[b][s] = pieceSig(piece)
        S.lastGhosts[b][s] = ghostSig(ghostBySlot[b][s])
      end
    end
    for b = 1, 2 do
      local list = byBoard[b]
      for s = 1, 4 do
        local gr = list[s]
        if gr then
          local gc, gd, ge, gf, gg = W.packGroup(gr, s, b)
          S.lastGroups[b .. ':' .. s] = { gc, gd, ge, gf, gg }
        end
      end
    end
    local cl = clock or {}
    S.lastClock = { left10 = W.round10t(cl.left or 0), limit10 = W.round10t(cl.limit or 0), ceil = math.ceil(tonumber(cl.left) or 0) }
  end

  -- 开始一次流式 FULL：只排队 + 对齐基线；实际逐拍发送在 hostTick 的预算内完成
  local function beginFull(snap, t)
    local pk, byBoard, piecesBySlot, ghostBySlot, clock = buildFullPackets(snap)
    alignHostBaseline(snap, byBoard, piecesBySlot, ghostBySlot, clock)
    S.fullOut = pk
    S.fullIdx = 0
    S.fullTicksCur = 0
    S.fullActive = true
    S.fullStartT = t
    S.lastFullSentT = t
    S.needFull = false
    S.resyncPending = false
    S.stats.fullSent = S.stats.fullSent + 1
    S.stats.fullPackets = #pk
    -- 未发出的静默锁槽位标记随旧基线作废
    if S.rowSilentMask then
      for b = 1, 2 do
        local mk = S.rowSilentMask[b] or 0
        if mk ~= 0 then
          S.stats.rowMetaDropped = (S.stats.rowMetaDropped or 0) + popcount4(mk)
          S.rowSilentMask[b] = 0
        end
      end
    end
  end

  -- 事件先入队（由 hostTick 在预算内按序 flush；FULL 流式期间以及 clear/hold 等必须
  -- 先于对应 PIECE 到达，因此队列未清空时不发差量）
  local function emitEvent(ev, t)
    if not ev or not M.EVENT_FORWARD[ev.type or ''] then return false end
    local cp = shallowCopy(ev)
    cp.round = S.match.round; cp.at = t
    S.pendingEvents[#S.pendingEvents + 1] = cp
    return true
  end

  local function flushEvents(t)
    while #S.pendingEvents > 0 do
      local cp = S.pendingEvents[1]
      local ec, ed, ee, ef, eg = W.packEventSub(cp)
      if not ec then
        table.remove(S.pendingEvents, 1)
      else
        local ok = emitPacedState(t, W.KIND.STATE, S.match.id, S.match.round, ec, ed, ee, ef, eg)
        if not ok then return #S.pendingEvents end
        table.remove(S.pendingEvents, 1)
        cp.at = t
        S.recentEvents[#S.recentEvents + 1] = cp
        notifyEvent(cp, t)
      end
    end
    return 0
  end


  -- ===== 主机 tick =====
  local function hostTick(dt, t)
    if not S.match or not S.match.stage then return end
    if not S.engine then return end
    local m = S.match
    if not S.endSeen then
      local ok, res, why = pcall(S.engine.step, S.engine, dt)
      if not ok then log('arena step error :: ' .. tostring(res)) end
    end
    local okS, snap = pcall(S.engine.snapshot, S.engine)
    if not okS or type(snap) ~= 'table' then
      log('arena snapshot error :: ' .. tostring(snap))
      return
    end
    S.hostSnap = snap
    -- 事件（snapshot.events 若提供；否则 drainEvents）
    local events = snap.events
    if type(events) ~= 'table' then
      if type(S.engine.drainEvents) == 'function' then
        local okE, evs = pcall(S.engine.drainEvents, S.engine)
        events = okE and evs or {}
      else events = {} end
    end
    -- 结果检测
    local rawRes = snap.result
    reportCombat(rawRes~=nil)
    if rawRes and not S.endSeen then
      S.endSeen = true
      S.endResult = normalizeResult(rawRes, snap)
      S.endAnnounced = true
      S.endPacketSent = false
      notifyEnd(S.endResult)
      log('arena result winner=' .. tostring(S.endResult.winner) .. ' reason=' .. tostring(S.endResult.reason) .. ' at=' .. tostring(S.endResult.at))
    end

    -- v6.92 出站预算：每 tick 最多 stateMaxPerTick 个 STATE/FULL，令牌桶平滑（stateRate=0 退化旧即时发送）
    local seqAtTickStart = S.seqState
    local rate = tonumber(opts.stateRate) or 0
    -- v6.92 终局 tick 绕过节流：最后快照的差量/事件/FULL 余包/END 必须在同一 tick 内先于 SETTLE(20) 发出
    -- （3744 回放见主机出站成簇，回归用 ~5s 成簇回放模型；server 只在 RUN 中继 32/33/36，END 排在 20 之前才不会被 stageDrop）
    S.txLeft = (rate > 0 and not S.endSeen) and (tonumber(opts.stateMaxPerTick) or 2) or 1000000
    S.txBypass = S.endSeen and true or false
    S.txBlocked = false

    -- 是否需要开启新一轮 FULL（流式进行中不重启；期间的 RESYNC 合并进在途 FULL）
    local fullActiveAtStart = (S.fullActive and S.fullOut ~= nil) and true or false
    if not fullActiveAtStart then
      local fullNow = false
      if not S.lastFullSentT then fullNow = true
      elseif S.needFull or S.resyncPending then
        if (t - S.lastFullSentT) >= (tonumber(opts.fullCooldown) or 0.25) then fullNow = true end
      elseif opts.autoFull and opts.fullPeriod > 0 and (t - S.lastFullSentT) >= opts.fullPeriod then
        fullNow = true
      end
      if fullNow then
        beginFull(snap, t)
        fullActiveAtStart = true
      end
    end

    -- 1) 继续流式发送 FULL 包（每 tick 预算内 1..stateMaxPerTick 个）
    if S.fullActive and S.fullOut then
      local pk = S.fullOut
      local tickStartIdx = S.fullIdx
      -- v6.92：FULL 走独立小步限流（默认每 tick 3 包），不把整份快照一次倾泻到主机出站；
      -- 差量不受此限（stateRate=0 时随状态变化即时发送，保留逐手反馈）。
      -- 一旦报 20，服务端即停止转发 32/33/36。终局要把在途 FULL 和差量先送完。
      local fullLim = S.endSeen and 0 or tonumber(opts.fullMaxPerTick)
      if fullLim == nil then fullLim = 3 end
      local sentFull = 0
      while S.txLeft > 0 and S.fullIdx < #pk and (fullLim <= 0 or sentFull < fullLim) do
        local p = pk[S.fullIdx + 1]
        if not emitPacedState(t, p.kind, m.id, m.round, p.c, p.d, p.e, p.f, p.g, p.sameSeq) then break end
        S.fullIdx = S.fullIdx + 1
        sentFull = sentFull + 1
      end
      if S.fullIdx > tickStartIdx then S.fullTicksCur = (S.fullTicksCur or 0) + 1 end
      if S.fullIdx >= #pk then
        local nPk, nTk = #pk, S.fullTicksCur or 0
        S.fullActive = false
        S.fullOut = nil
        S.fullIdx = 0
        S.fullTicksCur = 0
        S.needFull = false
        S.resyncPending = false
        S.stats.fullDone = (S.stats.fullDone or 0) + 1
        S.stats.fullLastPackets = nPk
        S.stats.fullLastTicks = nTk
        log('arena full done packets=' .. tostring(nPk) .. ' ticks=' .. tostring(nTk))
      end
    end

    -- 2) 事件统一入队；FULL 流式期间不发事件（等到 SYNC_DONE 之后）；预算内按序 flush。
    --    队列未清空时不发差量：clear/hold 必须排在对应 PIECE 前，否则镜像差分反馈会重复。
    if type(events) == 'table' then
      for i = 1, #events do
        local ev = events[i]
        if ev and ev.type == 'lock' and not fullActiveAtStart then
          local sb, slot = silentLockSlot(snap, ev)
          if sb and slot then
            if not S.rowSilentMask then S.rowSilentMask = { [1] = 0, [2] = 0 } end
            S.rowSilentMask[sb] = (S.rowSilentMask[sb] or 0) | (1 << (slot - 1))
          end
        end
        feedHostEvent(ev)
        emitEvent(ev, t)
      end
    end
    local pendingEv = #S.pendingEvents
    if not S.fullActive then pendingEv = flushEvents(t) end

    -- 3) 差量：仅当没有在途 FULL 且事件队列已清空；类别轮转公平（rows→clock→piece→ghost→group）。
    --    被预算拒绝时不更新基线，下一轮按最新快照重发；不积压旧队列。
    if EW and snap.combat and not S.fullActive then
      local q=S.elementQueue
      if #q==0 or S.endSeen then
        EW.encode(snap.combat,S.elementBase,function(c,d,e,f,g)
          q[#q+1]={c,d or 0,e or 0,f or 0,g or 0}
        end)
      end
      -- 施放消息优先。大规模压行仍走现成的令牌桶，余包保序续发。
      local n=S.endSeen and #q or math.min(3,#q)
      for i=1,n do
        local p=q[1]
        if not emitPacedState(t,W.KIND.STATE,m.id,m.round,p[1],p[2],p[3],p[4],p[5]) then break end
        table.remove(q,1)
      end
    end
    if not S.fullActive and pendingEv == 0 then
      local byBoard, piecesBySlot = analyzeSnap(snap)

      local function catRows()
        local rowsDue = S.endSeen or not S.lastEmitRowsT or (t - S.lastEmitRowsT) >= opts.rowsEvery
        if not rowsDue then return end
        local sentAny = false
        local incomplete = false
        -- 一轮固定起点。第一盘发完只更新下一轮游标，否则终局可能扫描第一盘两次、遗漏第二盘。
        local start=tonumber(S.rowNextB) or 1
        for off = 0, 1 do
          local b = (start - 1 + off) % 2 + 1
          local bd = snap.boards and snap.boards[b]
          if bd then
            local boardSent = false
            local cols = bd.cols or 10
            local rows = bd.rows or 20
            local cells = bd.cells or {}
            local changed, words = {}, {}
            for r = 1, rows do
              local w = W.rowWord(cells[r], cols)
              words[r] = w
              if w ~= S.lastRows[b][r] then changed[#changed + 1] = r end
            end
            local narrow = W.chunksPerRow(cols) <= 2
            local i = 1
            while i <= #changed do
              if S.txLeft <= 0 then incomplete = true break end
              local startRow = changed[i]
              local wl = { words[startRow] }
              local n = 1
              if narrow and i < #changed and changed[i + 1] == startRow + 1 then
                wl[2] = words[startRow + 1]; n = 2
              end
              local c, d, e, f, g = W.packRowSub(b, startRow, wl, cols)
              local mask = (S.rowSilentMask and S.rowSilentMask[b]) or 0
              if mask ~= 0 then c = c | ((mask & 15) << 12) end
              if emitPacedState(t, W.KIND.STATE, m.id, m.round, c, d, e, f, g) then
                for k = 0, n - 1 do S.lastRows[b][startRow + k] = words[startRow + k] end
                if mask ~= 0 then
                  S.rowSilentMask[b] = 0
                  S.stats.rowMetaSent = (S.stats.rowMetaSent or 0) + popcount4(mask)
                end
                sentAny = true
                boardSent = true
              else
                incomplete = true
                break
              end
              i = i + n
            end
            if incomplete then S.rowNextB = b break end
            if boardSent then S.rowNextB = (b % 2) + 1 end
          end
        end
        -- 全部已改变行都已发出：仍未发出的静默锁槽位标记丢弃计数，不拖到之后的 ROW 包错时播放。
        if not incomplete then
          for b = 1, 2 do
            local mk = (S.rowSilentMask and S.rowSilentMask[b]) or 0
            if mk ~= 0 then
              S.stats.rowMetaDropped = (S.stats.rowMetaDropped or 0) + popcount4(mk)
              S.rowSilentMask[b] = 0
            end
          end
        end
        if sentAny then S.lastEmitRowsT = t end
      end

      local function catClock()
        local clock = snap.clock or { left = 0, limit = 0 }
        local left = tonumber(clock.left) or 0
        local limit = tonumber(clock.limit) or 0
        local ceilLeft = math.ceil(left)
        local lim10 = W.round10t(limit)
        if (not S.lastClock) or ceilLeft ~= S.lastClock.ceil or lim10 ~= S.lastClock.limit10 then
          local cc, cd2, ce, cf, cg = W.packClockSub(left, limit)
          if emitPacedState(t, W.KIND.STATE, m.id, m.round, cc, cd2, ce, cf, cg) then
            S.lastClock = { left10 = W.round10t(left), limit10 = lim10, ceil = ceilLeft }
          end
        end
      end

      local function catPiece()
        local pieceDue = S.endSeen or not S.lastEmitPieceT or (t - S.lastEmitPieceT) >= opts.pieceEvery
        if not pieceDue then return end
        local sentAny = false
        local start = tonumber(S.pcNext) or 1
        for off = 0, 1 do
          -- v6.92：跨调用游标 pcNext 轮转两块盘。原先固定 b=1 起，每有 1 个令牌都先给 board1，
          -- board2 还没轮到就因预算耗尽被 break，结果 AI 盘的活动块/投影长时间停在旧值（实测 15s 只更新 1 次）。
          local b = ((start - 1 + off) % 2) + 1
          local changed = false
          local words = {}
          for s = 1, 4 do
            local p = piecesBySlot[b][s]
            local w = pieceSig(p)
            words[s] = w
            if w ~= S.lastPieces[b][s] then changed = true end
          end
          if changed then
            if S.txLeft <= 0 then S.pcNext = b; break end
            if not pcTake(t) then S.pcNext = b; break end
            -- v6.92：≤3 活动槽时 PIECE 最后一个空字捎带整盘投影 y（x 跟随真实锚），
            -- 一次令牌同时更新活动块+落点；4 槽/异常时 packPieceSub 自动不置 bit17，由 catGhost 独立补发。
            local gs, gw = {}, {}
            for s = 1, 4 do
              local gr = byBoard[b][s]
              local gh = gr and gr.ghost
              gs[s] = gh and { x = gh.x, y = gh.y } or nil
              gw[s] = ghostSig(gh)
            end
            local pc, pd, pe, pf, pg = W.packPieceSub(b, piecesBySlot[b], gs)
            if emitPacedState(t, W.KIND.STATE, m.id, m.round, pc, pd, pe, pf, pg) then
              for s = 1, 4 do S.lastPieces[b][s] = words[s] end
              if ((pc >> 17) & 1) == 1 then
                for s = 1, 4 do S.lastGhosts[b][s] = gw[s] end
                S.stats.ghostPiggy = (S.stats.ghostPiggy or 0) + 1
              else
                S.stats.ghostSeparate = (S.stats.ghostSeparate or 0) + 1
              end
              S.pcNext = (b % 2) + 1
              sentAny = true
            else
              S.pcNext = b
              break
            end
          end
        end
        if sentAny then S.lastEmitPieceT = t end
      end

      local function catGhost()
        local ghostDue = S.endSeen or not S.lastEmitGhostT or (t - S.lastEmitGhostT) >= opts.ghostEvery
        if not ghostDue then return end
        local sentAny = false
        local start = tonumber(S.ghNext) or 1
        for off = 0, 1 do
          local b = ((start - 1 + off) % 2) + 1
          local gs = {}
          local changed = false
          local words = {}
          for s = 1, 4 do
            local gr = byBoard[b][s]
            local gh = gr and gr.ghost
            local w = ghostSig(gh)
            words[s] = w
            gs[s] = gh and { x = gh.x, y = gh.y } or nil
            if w ~= S.lastGhosts[b][s] then changed = true end
          end
          if changed then
            local gc, gd, ge = W.packGhostSub(b, gs)
            if emitPacedState(t, W.KIND.STATE, m.id, m.round, gc, gd, ge, 0, 0) then
              for s = 1, 4 do S.lastGhosts[b][s] = words[s] end
              S.ghNext = (b % 2) + 1
              sentAny = true
            else
              S.ghNext = b
              break
            end
          end
        end
        if sentAny then S.lastEmitGhostT = t end
      end

      local function catGroup()
        local groupDue = S.endSeen or not S.lastEmitGroupT or (t - S.lastEmitGroupT) >= opts.groupEvery
        if not groupDue then return end
        local sentAny = false
        local list = {}
        for b = 1, 2 do
          local boardList = byBoard[b]
          for s = 1, 4 do
            local gr = boardList[s]
            if gr then list[#list + 1] = { b = b, s = s, gr = gr } end
          end
        end
        local n = #list
        if n == 0 then return end
        local cur = ((tonumber(S.grNext) or 1) - 1) % n + 1
        for _ = 1, n do
          local it = list[cur]
          local gc, gd, ge, gf, gg = W.packGroup(it.gr, it.s, it.b)
          local key = it.b .. ':' .. it.s
          local last = S.lastGroups[key]
          if not last or last[1] ~= gc or last[2] ~= gd or last[3] ~= ge or last[4] ~= gf
              or not sameGroupG(last[5], gg) then
            if emitPacedState(t, W.KIND.STATE, m.id, m.round, gc, gd, ge, gf, gg) then
              S.lastGroups[key] = { gc, gd, ge, gf, gg }
              sentAny = true
              cur = (cur % n) + 1
              S.grNext = cur
            else
              S.grNext = cur
              return
            end
          else
            cur = (cur % n) + 1
            S.grNext = cur
          end
        end
        if sentAny then S.lastEmitGroupT = t end
      end

      -- v6.92 调度：PIECE 最优先（活动块响应不等 CLOCK/GROUP；自带 pieceRate 子桶限速，防独占公共桶），
      -- 其后 bulk 四类按 S.rr 轮转（rows→clock→ghost→group 次序仅决定同 tick 余量分配），
      -- 各类内部再按盘/组游标轮转，被预算拒绝的项停在游标首位下一令牌先服务它。
      if S.txLeft > 0 then
        S.txBlocked = false
        catPiece()
      end
      if S.txLeft > 0 and not S.txBlocked then
        local cats = { catRows, catClock, catGhost, catGroup }
        local nc = #cats
        local idx = ((S.rr or 1) - 1) % nc + 1
        local checked = 0
        while checked < nc do
          S.txBlocked = false
          cats[idx]()
          checked = checked + 1
          idx = idx + 1
          if idx > nc then idx = 1 end
          if S.txLeft <= 0 or S.txBlocked then break end
        end
        S.rr = idx
      end
    end

    -- 4) 心跳：本 tick 一个 STATE 都没发且距上次心跳 ≥ heartbeat 时，发一个当前 CLOCK 保活
    --    （计入同一令牌桶；镜像不再因 3s 无包误判断线重同步）
    local hb = tonumber(opts.heartbeat) or 0
    if hb > 0 and not S.fullActive and S.seqState == seqAtTickStart
        and (t - (S.lastHbT or -1e9)) >= hb then
      local clock = snap.clock or {}
      local cc, cd2, ce, cf, cg = W.packClockSub(clock.left or 0, clock.limit or 0)
      if emitPacedState(t, W.KIND.STATE, m.id, m.round, cc, cd2, ce, cf, cg) then
        S.lastHbT = t
        S.stats.heartbeats = (S.stats.heartbeats or 0) + 1
      end
    end

    -- 5) 结束上报：END（镜像，绕开令牌桶按 endRepeat 重试直到阶段离开 RUN）+ SETTLE（服务端，幂等重发）
    if S.endSeen and S.endResult and not S.fullActive then
      local lastEnd = S.lastEndSentT
      if (not S.endPacketSent) or lastEnd == nil or (t - lastEnd) >= (tonumber(opts.endRepeat) or 1.0) then
        emitEnd(t)
      end
      if (not S.settleSent) or (t - (S.lastSettleT or -1e9)) >= opts.settleRepeat then
        emitSettle(t)
      end
    end
  end

  -- ===== 镜像 tick =====
  local function mirrorTick(dt, t)
    if not S.match or not S.started or S.orphan then return end
    if EW and not S.endSeen then EW.tick(S.m,EL,dt) end
    local maxBackoff = tonumber(opts.resyncMax) or 3.0
    local baseEvery = tonumber(opts.resyncEvery) or 0.4
    local function noteSent(prev, wait)
      if S.lastResyncSentT ~= prev then
        S.resyncBackoff = math.min(maxBackoff, (wait or baseEvery) * 2)
        S.stats.resyncBackoffSent = (S.stats.resyncBackoffSent or 0) + 1
      end
    end
    if S.syncing then
      -- FULL 已开始但尚未收到 SYNC_DONE：若一段时间没有新的连续包（末包丢失），重请 FULL
      local ref = S.lastHostPacketT or S.lastResyncSentT or -1e9
      local span = (S.syncStartT and (t - S.syncStartT)) or 0
      if (t - ref) >= opts.syncingTimeout or span >= (tonumber(opts.syncMaxSpan) or 12.0) then
        S.syncing = false; S.synced = false; S.needFull = true; S.stateLastSeq = nil; S.mPending = nil; S.syncStartT = nil
        S.stats.resyncTimeouts = (S.stats.resyncTimeouts or 0) + 1
        local prev = S.lastResyncSentT
        sendResync('timeout', true)
        noteSent(prev, S.resyncBackoff or baseEvery)
      end
      return
    end
    if S.needFull then
      -- v6.92：开局 startMirror 已发过一次 RESYNC；首个 FULL 可能成簇晚到，宽限期内不再重复催（否则 4.5s 内 4 次）
      if S.lastHostPacketT == nil and (t - (S.startedT or t)) < (tonumber(opts.startWait) or 5.0) then return end
      local wait = S.resyncBackoff or baseEvery
      if (t - (S.lastResyncSentT or -1e9)) >= wait then
        local prev = S.lastResyncSentT
        sendResync(S.lastHostPacketT and 'gap' or 'start', false)
        noteSent(prev, wait)
      end
      return
    end
    if S.synced and not S.endSeen and S.lastHostPacketT and (t - S.lastHostPacketT) >= opts.silenceTimeout then
      S.synced = false; S.needFull = true; S.stateLastSeq = nil; S.mPending = nil
      S.stats.resyncTimeouts = (S.stats.resyncTimeouts or 0) + 1
      local prev = S.lastResyncSentT
      sendResync('timeout', true)
      noteSent(prev, baseEvery)
    end
  end

  -- ===== 公开 tick =====
  function S:tick(dt)
    local t = now()
    S.recentEvents = {}
    expireSocial(t)
    if not S.match then return end
    if S.phase == M.PHASE.HOST then
      hostTick(tonumber(dt) or 0, t)
    elseif S.phase == M.PHASE.MIRROR or S.phase == M.PHASE.SPECTATOR then
      mirrorTick(tonumber(dt) or 0, t)
    end
  end

  function S:requestResync(reason)
    if S.phase ~= M.PHASE.MIRROR and S.phase ~= M.PHASE.SPECTATOR then return false, 'not-mirror' end
    return sendResync(reason or 'manual', true)
  end

  -- ===== 快照/视图 =====
  local function ghostCellsFor(piece, gh)
    if not piece or not gh then return nil end
    local cells = {}
    local box = piece.boxCells
    if not box then return nil end
    for i = 1, #box do
      local b = box[i]
      local dr = b and (b.dr or b[1]) or 1
      local dc = b and (b.dc or b[2]) or 1
      cells[i] = { col = gh.x + dc - 1, row = gh.y + dr - 1 }
    end
    return cells
  end

  local function mirrorSnapshot()
    local m = S.m or S.m
    local match = S.match
    if not m then return nil end
    local groups = {}
    local boards = {}
    for b = 1, 2 do
      boards[b] = { index = b, team = (b == 1) and 1 or 2,
        kind = (match and match.mode == 0 and b == 2) and 'ai' or ((match and match.mode == 0) and 'players' or 'team'),
        cols = m.cols[b] or 10, rows = m.rows[b] or 20, cells = m.cells[b],
        over = false, garbage = 0, dry = 0, groupIds = {} }
    end
    local teams = { [1] = { team = 1, board = 1, score = 0, lines = 0, online = false, groupIds = {} },
      [2] = { team = 2, board = 2, score = 0, lines = 0, online = false, groupIds = {} } }
    local result = m.result or S.endResult
    for i = 1, #(m.groupOrder or {}) do
      local gid = m.groupOrder[i]
      local g = m.groups[gid]
      if g then
        local gr = shallowCopy(g)
        local b = gr.board or 1
        local slot = gr.slot or 1
        gr.colorIdx = gr.colorIdx or slot
        gr.piece = (m.pieces[b] and m.pieces[b][slot]) or nil
        local rune=m.combat and m.combat.runes and m.combat.runes[gid]
        if rune then
          gr.nextAura,gr.holdAura,gr.hold2Aura=rune.next,rune.hold,rune.hold2
          if gr.piece then gr.piece.aura=rune.cur end
        end
        local gh = (m.ghosts[b] and m.ghosts[b][slot]) or nil
        if gh then
          gr.ghost = { x = gh.x, y = gh.y, cells = ghostCellsFor(gr.piece, gh) }
        else gr.ghost = nil end
        -- 补齐 arena 快照派生字段（court 兼容；缺省时 view_arena 也有兜底）
        if gr.isAI then gr.tag = 'AI'
        else
          local ps = copyList(gr.players or {})
          table.sort(ps)
          local s = 'P'
          for k = 1, #ps do s = s .. tostring(ps[k]) end
          gr.tag = s
        end
        gr.actionPlayer = gr.players and gr.players[1] or nil
        gr.rotationPlayer = gr.players and gr.players[#gr.players] or nil
        if gr.isAI then gr.actionPlayer, gr.rotationPlayer = nil, nil end
        gr.chargeMax = gr.chargeMax or chargeMax
        gr.cdMax = gr.cdMax or skillCdMax
        gr.skillState = (gr.offline and 'offline') or ((gr.skillLeft or 0) > 0 and 'take')
          or ((gr.cd or 0) > 0 and 'cd') or ((gr.charge or 0) >= (gr.chargeMax or chargeMax) and 'ready') or 'charging'
        gr.state = (gr.offline or gr.active == false) and 'offline' or ((gr.waitingSpawn or not gr.piece) and 'wait' or 'active')
        gr.takeover = false
        gr.offlinePlayers = gr.offlinePlayers or {}
        gr.canSkill = (not gr.offline) and gr.active ~= false and (gr.charge or 0) >= (gr.chargeMax or chargeMax)
          and (gr.skillLeft or 0) <= 0 and (gr.cd or 0) <= 0 and not gr.isAI
        gr.fullControl = gr.fullControl == true or gr.role == 'single' or gr.isAI == true
        gr.b2b = gr.b2b == true
        gr.canHold = gr.canHold == true
        groups[#groups + 1] = gr
        boards[b].groupIds[#boards[b].groupIds + 1] = gid
        local tm = teams[gr.team == 2 and 2 or 1]
        tm.score = tm.score + (tonumber(gr.score) or 0)
        tm.lines = tm.lines + (tonumber(gr.lines) or 0)
        tm.groupIds[#tm.groupIds + 1] = gid
        if gr.active ~= false and not gr.offline then tm.online = true end
        if result and result.board == b then boards[b].over = true end
      end
    end
    local clock = { left = tonumber(m.clock.left) or 0, limit = tonumber(m.clock.limit) or 0, pending = m.clock.pending,
      running = (m.result == nil and (tonumber(m.clock.limit) or 0) > 0 and (tonumber(m.clock.left) or 0) > 0) }
    local out = {
      matchId = match and match.id or 0, round = match and match.round or 0,
      mode = match and match.mode or 0, stage = match and match.stage or 'RUN',
      host = match and match.host or 0,
      players = match and match.players or {}, names = match and match.names or {},
      ready = match and match.ready or {}, left = match and match.left or 0,
      combat=m.combat, clock = clock, boards = boards, groups = groups, teams = teams,
      result = result, events = m.events or {},
      eventSeq = m.eventSeq or 0, version = 0, seq = 0,
    }
    return out
  end

  function S:getSnapshot()
    local match = S.match
    if not match then return nil end
    if S.hostSnap and (S.phase == M.PHASE.HOST or S.phase == M.PHASE.DONE) then
      local snap = S.hostSnap
      local out = {
        matchId = match.id, round = match.round, mode = match.mode, stage = match.stage,
        host = match.host, players = match.players, names = match.names, ready = match.ready,
        left = match.left, clock = snap.clock, boards = snap.boards, groups = snap.groups,
        combat = snap.combat, teams = snap.teams, events = snap.events,
        result = S.endResult or snap.result,
        version = snap.version, seq = snap.seq, eventSeq = snap.eventSeq,
      }
      return out
    end
    if S.m then return mirrorSnapshot() end
    return nil
  end

  local function markersList(t)
    local out = {}
    for _, mk in pairs(S.social.markers) do
      if (mk.expiresAt or 0) > t then out[#out + 1] = shallowCopy(mk) end
    end
    table.sort(out, function(a, b) return (a.at or 0) < (b.at or 0) end)
    return out
  end
  local function messagesList(t)
    local out = {}
    for i = 1, #S.social.messages do
      local mm = S.social.messages[i]
      if (mm.expiresAt or 0) > t then out[#out + 1] = shallowCopy(mm) end
    end
    return out
  end

  function S:getView()
    local t = now()
    local snap = S:getSnapshot()
    local me = myId()
    local markers, messages = {}, {}
    for _, mk in pairs(S.social.markers) do
      if (mk.expiresAt or 0) > t then markers[#markers + 1] = shallowCopy(mk) end
    end
    table.sort(markers, function(a, b) return (a.at or 0) < (b.at or 0) end)
    for i = 1, #S.social.messages do
      local mm = S.social.messages[i]
      if (mm.expiresAt or 0) > t then messages[#messages + 1] = shallowCopy(mm) end
    end
    return {
      match = S.match, matchId = S.match and S.match.id, round = S.match and S.match.round,
      mode = S.match and S.match.mode, host = S.match and S.match.host,
      stage = S.match and S.match.stage, left = S.match and S.match.left,
      players = S.match and S.match.players, names = S.match and S.match.names,
      ready = S.match and S.match.ready,
      me = me, selfId = me,
      phase = S.phase,
      isHost = S.phase == M.PHASE.HOST,
      isMirror = S.phase == M.PHASE.MIRROR,
      isSpectator = S.phase == M.PHASE.SPECTATOR,
      spectator = S.phase == M.PHASE.SPECTATOR,
      synced = (S.phase == M.PHASE.HOST) or (S.synced == true)
        or (S.phase == M.PHASE.DONE and (S.synced == true or S.hostSnap ~= nil)),
      orphan = S.orphan, endSeen = S.endSeen,
      snapshot = snap, boards = snap and snap.boards, groups = snap and snap.groups,
      clock = snap and snap.clock, result = snap and snap.result,
      markers = markers, messages = messages,
      events = S.recentEvents,
    }
  end

  function S:result() return S.endResult end
  -- v6.91：取走自上次调用以来的本地表现反馈（只进本地队列；不存在任何出站路径）
  function S:takeFeedback()
    local out = S.fbQueue
    S.fbQueue = {}
    return out
  end
  function S:peekFeedback() return S.fbQueue end
  function S:phaseName() return S.phase end
  function S:isHost() return S.phase == M.PHASE.HOST end
  function S:isMirror() return S.phase == M.PHASE.MIRROR end
  function S:isSpectator() return S.phase == M.PHASE.SPECTATOR end
  function S:active() return S.phase == M.PHASE.HOST or S.phase == M.PHASE.MIRROR or S.phase == M.PHASE.SPECTATOR end
  function S:currentMatch() return S.match end
  S.phaseOf = function() return S.phase end
  S.S = S
  S.opts = opts
  S.wire = W

  return S
end

return M
