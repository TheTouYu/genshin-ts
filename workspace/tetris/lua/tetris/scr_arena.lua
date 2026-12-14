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
  fullPeriod = 20.0,       -- 周期全量兜底（秒；<=0 关闭）
  fullCooldown = 0.25,     -- 两次 FULL 最小间隔（合并 RESYNC 请求）
  resyncEvery = 0.4,       -- 镜像重复 RESYNC 最小间隔
  syncingTimeout = 0.9,    -- FULL 发出后多久没收到 SYNC_DONE 视为丢包重请
  silenceTimeout = 3.0,    -- 已同步后多久没有任何 host 包视为失联重请
  settleRepeat = 1.0,      -- 服务端未推 stage 前重发 SETTLE 的间隔（幂等）
  markerTtl = 3.5,
  emoteTtl = 4.0,
  emoteCooldown = 2.0,
  markCooldown = 1.5,
  maxMarkers = 4,
  maxMessages = 5,
  chargeMax = 40,
  autoFull = true,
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
local function groupOfPlayer(players, mode, pid)
  local n = #players
  local n1 = (mode == 1) and math.floor(n / 2) or n
  local t1g = math.ceil(n1 / 2)
  for g = 1, t1g do
    local i = (g - 1) * 2 + 1
    if players[i] == pid or players[i + 1] == pid then return g, 1 end
  end
  local n2 = n - n1
  for g = 1, math.ceil(n2 / 2) do
    local i = n1 + (g - 1) * 2 + 1
    if players[i] == pid or players[i + 1] == pid then return t1g + g, 2 end
  end
  return 0, 0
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
  S.peer = {}
  S.offline = {}
  S.prevPlayers = nil
  S.recentEvents = {}
  S.stats = {
    packetsSent = 0, packetsRecv = 0, intsSent = 0, sendErrors = 0,
    inputs = 0, inputsSent = 0, inputRejected = 0,
    staleRound = 0, staleSeq = 0, selfEcho = 0, badSender = 0, badAction = 0, gap = 0,
    resyncSent = 0, resyncReq = 0, resyncTimeouts = 0, fullSent = 0, fullRecv = 0,
    stateIgnored = 0, endSent = 0, endRecv = 0, settleSent = 0, settleRecv = 0, settleDup = 0,
    hostStarts = 0, mirrorStarts = 0, spectatorStarts = 0,
    secondMatchRejected = 0, hostLost = 0, ignoredKind = 0, noMatch = 0,
    socialSent = 0, socialRecv = 0, socialDropped = 0,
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
    if m.matchSeconds ~= nil then arg.matchSeconds = m.matchSeconds end
    if m.levels ~= nil then arg.levels = m.levels end
    if m.timeout ~= nil then arg.timeout = m.timeout end
    return arg
  end

  -- ===== 镜像状态 =====
  local function resetMirrorState()
    S.m = {
      cols = { [1] = 10, [2] = 10 }, rows = { [1] = 20, [2] = 20 },
      cells = { [1] = newCells(20, 10), [2] = newCells(20, 10) },
      groups = {}, groupOrder = {}, slotMap = { [1] = {}, [2] = {} },
      pieces = { [1] = {}, [2] = {} }, ghosts = { [1] = {}, [2] = {} },
      clock = { left = 0, limit = 0 }, result = nil, events = {},
      eventSeq = 0,
    }
  end

  local function resetRoundState()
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
  local function releaseRun(reason)
    if S.engine then
      local ok, err = pcall(S.engine.finish, S.engine)
      if not ok then log('arena finish error :: ' .. tostring(err)) end
      S.engine = nil
    end
    S.locked = false
    S.started = false
    S.needFull = false
    S.syncing = false
    S.resyncPending = false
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
    S.hostSnap = (type(beginSnap) == 'table') and beginSnap or nil
    S.endSeen = false; S.endResult = nil; S.endPacketSent = false; S.settleSent = false
    S.needFull = true; S.lastFullSentT = nil; S.lastSettleT = nil; S.lastEndSentT = nil
    S.peer = {}; S.offline = {}; S.prevPlayers = {}
    for i = 1, #m.players do S.prevPlayers[m.players[i]] = true end
    S.stats.hostStarts = S.stats.hostStarts + 1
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
    S.lastHostPacketT = nil; S.lastResyncSentT = nil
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
      return true
    end
    local ok = emitOther(W.KIND.INPUT, m.id, m.round, code, W.clamp(arg or 0, 0, W.MAX_30), 0, 0, 0, 0)
    if ok then S.stats.inputsSent = S.stats.inputsSent + 1 end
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
      local gid, team = groupOfPlayer(m.players, m.mode, me)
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
      if col < 1 or col > cols or row > 20 then S.stats.socialDropped = S.stats.socialDropped + 1; return false, 'bad-coord' end
      local group = W.toint(e); local colorIdx = W.toint(f)
      if group == 0 then local gid = groupOfPlayer(m.players, m.mode, sender); group = gid end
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
    S.resyncPending = true
    S.stats.resyncReq = S.stats.resyncReq + 1
    log('arena resync req from=' .. tostring(from) .. ' reason=' .. tostring(c))
    return true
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
    r.score1, r.score2, r.lines1, r.lines2 = s1, s2, l1, l2
    return r
  end

  -- ===== 镜像：应用 FULL/STATE/END =====
  local function resetMirrorFromFull(h)
    local cols = { [1] = h.cols[1] or 10, [2] = h.cols[2] or 10 }
    local rows = { [1] = h.rows[1] or 20, [2] = h.rows[2] or 20 }
    S.m = {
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
    if sub == W.SUB.ROW then
      local board = ((W.toint(c) >> 4) & 1) + 1
      local m = S.m
      local cols = m.cols[board] or 10
      local parsed = W.unpackRowSub(c, d, e, f, g, cols)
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
        if w and w ~= 0 then slots[s] = W.unpackPiece(w) end
      end
      S.m.pieces[board] = slots
    elseif sub == W.SUB.GROUP then
      local grp = W.unpackGroup(c, d, e, f, g)
      if grp and grp.id and grp.id > 0 then
        S.m.groups[grp.id] = grp
        local ord = S.m.groupOrder
        local found = false
        for i = 1, #ord do if ord[i] == grp.id then found = true break end end
        if not found then ord[#ord + 1] = grp.id; table.sort(ord) end
        S.m.slotMap[grp.board] = S.m.slotMap[grp.board] or {}
        S.m.slotMap[grp.board][grp.slot] = grp.id
      end
    elseif sub == W.SUB.GHOST then
      local parsed = W.unpackGhostSub(c, d, e)
      local board = parsed.board
      local gs = {}
      for s = 1, 4 do gs[s] = parsed.ghosts[s] end
      S.m.ghosts[board] = gs
    elseif sub == W.SUB.CLOCK then
      local cl = W.unpackClockSub(c)
      S.m.clock.left = cl.left; S.m.clock.limit = cl.limit
    elseif sub == W.SUB.EVENT then
      local ev = W.unpackEventSub(c, d, e, f, g)
      ev.round = S.match and S.match.round; ev.at = t
      S.m.events[#S.m.events + 1] = ev
      S.recentEvents[#S.recentEvents + 1] = ev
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
      S.lastHostPacketT = t
      S.stats.fullRecv = S.stats.fullRecv + 1
      resetMirrorFromFull(W.unpackFullHeader(c, d))
      return true
    elseif kind == W.KIND.STATE then
      if S.needFull or S.stateLastSeq == nil then
        S.stats.stateIgnored = S.stats.stateIgnored + 1
        if not S.lastResyncSentT or (t - S.lastResyncSentT) >= opts.resyncEvery then
          sendResync(S.syncing and 'gap' or 'start', true)
        end
        return false, 'need-full'
      end
      if seq <= S.stateLastSeq then S.stats.staleSeq = S.stats.staleSeq + 1; return false, 'stale-seq' end
      if seq ~= S.stateLastSeq + 1 then
        S.stats.gap = S.stats.gap + 1
        S.needFull = true; S.syncing = false; S.synced = false; S.stateLastSeq = nil
        sendResync('gap', true)
        return false, 'gap'
      end
      S.stateLastSeq = seq
      S.lastHostPacketT = t
      applyStateSub(c, d, e, f, g, t)
      if (W.toint(c) & 15) == W.SUB.SYNC_DONE then
        S.syncing = false; S.synced = true
      end
      return true
    elseif kind == W.KIND.ENDPKT then
      if S.endSeq and seq <= S.endSeq then S.stats.staleSeq = S.stats.staleSeq + 1; return false, 'stale-end' end
      S.endSeq = seq
      S.lastHostPacketT = t
      local res = W.unpackEnd(c, d, e, f, g)
      res.round = S.match.round
      S.endSeen = true
      S.m.result = res
      S.endResult = res
      S.stats.endRecv = S.stats.endRecv + 1
      if not S.endAnnounced then S.endAnnounced = true; notifyEnd(res) end
      if not S.synced then sendResync('gap', false) end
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
        and not (kind == W.KIND.ENDPKT and S.phase == M.PHASE.DONE) then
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

  local function ghostWord(gh)
    if not gh then return 0 end
    local x = W.clamp(gh.x or 1, 1, 16)
    local y = W.clamp(gh.y or 1, 1, 32)
    return 1 | (((x - 1) & 15) << 1) | (((y - 1) & 31) << 5)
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
    local ec, ed, ee, ef, eg = W.packEnd({ winner = r.winner, reason = r.reason, board = r.board, at = r.at },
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
    local sc, sd, se, sf, sg = W.packSettle({ winner = r.winner, reason = r.reason, board = r.board, at = r.at },
      { score1 = r.score1 or 0, score2 = r.score2 or 0 })
    local ok = emitOther(W.KIND.SETTLE, S.match.id, S.match.round, sc, sd, se, sf, sg)
    if ok then
      S.settleSent = true
      S.lastSettleT = t
      S.stats.settleSent = S.stats.settleSent + 1
    end
    return ok
  end

  -- 全量：FULL 头 → 组 → 行 → 活动块 → 落点 → 时钟 → SYNC_DONE →（若已结束）END
  local function emitFull(snap, t)
    local boards = snap.boards or {}
    local b1 = boards[1] or {}
    local b2 = boards[2] or {}
    local cols1 = W.clamp(b1.cols or 10, 1, 16)
    local cols2 = W.clamp(b2.cols or 10, 1, 16)
    local rows1 = W.clamp(b1.rows or 20, 1, 32)
    local rows2 = W.clamp(b2.rows or 20, 1, 32)
    local clock = snap.clock or { left = 0, limit = 0 }
    local bd = snap.boards or {}
    local byBoard, piecesBySlot = analyzeSnap(snap)
    local ghostBySlot = { [1] = {}, [2] = {} }
    for b = 1, 2 do
      for s = 1, 4 do
        local gr = byBoard[b][s]
        if gr and gr.ghost then ghostBySlot[b][s] = { x = gr.ghost.x, y = gr.ghost.y } end
      end
    end
    local mid, rnd = S.match.id, S.match.round
    local hc, hd = W.packFullHeader(cols1, cols2, rows1, rows2, clock.left or 0, clock.limit or 0)
    emitState(W.KIND.FULL, mid, rnd, hc, hd, 0, 0, 0)
    for b = 1, 2 do
      local list = byBoard[b]
      for s = 1, 4 do
        local gr = list[s]
        if gr then
          local gc, gd, ge, gf, gg = W.packGroup(gr, s, b)
          emitState(W.KIND.STATE, mid, rnd, gc, gd, ge, gf, gg)
        end
      end
    end
    for b = 1, 2 do
      local bd2 = boards[b]
      if bd2 then
        local cols = bd2.cols or 10; local rows = bd2.rows or 20; local cells = bd2.cells or {}
        local narrow = W.chunksPerRow(cols) <= 2
        local r = 1
        while r <= rows do
          local w1 = W.rowWord(cells[r], cols)
          if narrow and r + 1 <= rows then
            local w2 = W.rowWord(cells[r + 1], cols)
            local c, d, e, f, g = W.packRowSub(b, r, { w1, w2 }, cols)
            emitState(W.KIND.STATE, mid, rnd, c, d, e, f, g)
            r = r + 2
          else
            local c, d, e, f, g = W.packRowSub(b, r, { w1 }, cols)
            emitState(W.KIND.STATE, mid, rnd, c, d, e, f, g)
            r = r + 1
          end
        end
      end
    end
    for b = 1, 2 do
      local pc, pd, pe, pf, pg = W.packPieceSub(b, piecesBySlot[b])
      emitState(W.KIND.STATE, mid, rnd, pc, pd, pe, pf, pg)
    end
    for b = 1, 2 do
      local has = false
      for s = 1, 4 do if ghostBySlot[b][s] then has = true break end end
      if has then
        local gc, gd, ge = W.packGhostSub(b, ghostBySlot[b])
        emitState(W.KIND.STATE, mid, rnd, gc, gd, ge, 0, 0)
      end
    end
    local cc, cd2, ce, cf, cg = W.packClockSub(clock.left or 0, clock.limit or 0)
    emitState(W.KIND.STATE, mid, rnd, cc, cd2, ce, cf, cg)
    emitState(W.KIND.STATE, mid, rnd, W.SUB.SYNC_DONE, 0, 0, 0, 0)
    -- 基线对齐（避免下一拍把全量当差量重发）
    resetHostBaseline()
    for b = 1, 2 do
      local bd2 = boards[b] or {}
      local cols = bd2.cols or 10; local rows = bd2.rows or 20; local cells = bd2.cells or {}
      for r = 1, rows do S.lastRows[b][r] = W.rowWord(cells[r], cols) end
      for s = 1, 4 do
        local gr = byBoard[b][s]
        local piece = gr and gr.piece
        S.lastPieces[b][s] = piece and W.packPiece(piece) or 0
        S.lastGhosts[b][s] = ghostWord(ghostBySlot[b][s])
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
    S.lastClock = { left10 = W.round10t(clock.left or 0), limit10 = W.round10t(clock.limit or 0), ceil = math.ceil(tonumber(clock.left) or 0) }
    S.lastFullSentT = t
    S.needFull = false
    S.resyncPending = false
    S.stats.fullSent = S.stats.fullSent + 1
    if S.endSeen and S.endResult then emitEnd(t) end
  end

  local function emitEvent(ev, t)
    if not ev or not M.EVENT_FORWARD[ev.type or ''] then return false end
    local ec, ed, ee, ef, eg = W.packEventSub(ev)
    if not ec then return false end
    local ok = emitState(W.KIND.STATE, S.match.id, S.match.round, ec, ed, ee, ef, eg)
    if ok then
      local cp = shallowCopy(ev)
      cp.round = S.match.round; cp.at = t
      S.recentEvents[#S.recentEvents + 1] = cp
      notifyEvent(cp, t)
    end
    return ok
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
    if rawRes and not S.endSeen then
      S.endSeen = true
      S.endResult = normalizeResult(rawRes, snap)
      S.endAnnounced = true
      S.endPacketSent = false
      notifyEnd(S.endResult)
      log('arena result winner=' .. tostring(S.endResult.winner) .. ' reason=' .. tostring(S.endResult.reason) .. ' at=' .. tostring(S.endResult.at))
    end
    -- 是否需要 FULL
    local fullNow = false
    if not S.lastFullSentT then fullNow = true
    elseif S.needFull or S.resyncPending then
      if (t - S.lastFullSentT) >= opts.fullCooldown then fullNow = true end
    elseif opts.autoFull and opts.fullPeriod > 0 and (t - S.lastFullSentT) >= opts.fullPeriod then
      fullNow = true
    end
    local fullSentThisTick = false
    if fullNow then
      emitFull(snap, t)
      fullSentThisTick = true
    end
    -- 表现事件（FULL 之后发，避免被 FULL 重置）
    if type(events) == 'table' then
      for i = 1, #events do emitEvent(events[i], t) end
    end
    if not fullSentThisTick then
      local byBoard, piecesBySlot = analyzeSnap(snap)
      -- 活动块
      local pieceDue = S.endSeen or not S.lastEmitPieceT or (t - S.lastEmitPieceT) >= opts.pieceEvery
      if pieceDue then
        local sentAny = false
        for b = 1, 2 do
          local changed = false
          local words = {}
          for s = 1, 4 do
            local p = piecesBySlot[b][s]
            local w = p and W.packPiece(p) or 0
            words[s] = w
            if w ~= S.lastPieces[b][s] then changed = true end
          end
          if changed then
            local pc, pd, pe, pf, pg = W.packPieceSub(b, piecesBySlot[b])
            if emitState(W.KIND.STATE, m.id, m.round, pc, pd, pe, pf, pg) then
              for s = 1, 4 do S.lastPieces[b][s] = words[s] end
              sentAny = true
            end
          end
        end
        if sentAny then S.lastEmitPieceT = t end
      end
      -- 落点
      local ghostDue = S.endSeen or not S.lastEmitGhostT or (t - S.lastEmitGhostT) >= opts.ghostEvery
      if ghostDue then
        local sentAny = false
        for b = 1, 2 do
          local gs = {}
          local changed = false
          local words = {}
          for s = 1, 4 do
            local gr = byBoard[b][s]
            local gh = gr and gr.ghost
            local w = ghostWord(gh)
            words[s] = w
            gs[s] = gh and { x = gh.x, y = gh.y } or nil
            if w ~= S.lastGhosts[b][s] then changed = true end
          end
          if changed then
            local gc, gd, ge = W.packGhostSub(b, gs)
            if emitState(W.KIND.STATE, m.id, m.round, gc, gd, ge, 0, 0) then
              for s = 1, 4 do S.lastGhosts[b][s] = words[s] end
              sentAny = true
            end
          end
        end
        if sentAny then S.lastEmitGhostT = t end
      end
      -- 板面行
      local rowsDue = S.endSeen or not S.lastEmitRowsT or (t - S.lastEmitRowsT) >= opts.rowsEvery
      if rowsDue then
        local sentAny = false
        for b = 1, 2 do
          local bd = snap.boards and snap.boards[b]
          if bd then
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
              local startRow = changed[i]
              local wl = { words[startRow] }
              local n = 1
              if narrow and i < #changed and changed[i + 1] == startRow + 1 then
                wl[2] = words[startRow + 1]; n = 2
              end
              local c, d, e, f, g = W.packRowSub(b, startRow, wl, cols)
              if emitState(W.KIND.STATE, m.id, m.round, c, d, e, f, g) then
                for k = 0, n - 1 do S.lastRows[b][startRow + k] = words[startRow + k] end
                sentAny = true
              end
              i = i + n
            end
          end
        end
        if sentAny then S.lastEmitRowsT = t end
      end
      -- 组 HUD
      local groupDue = S.endSeen or not S.lastEmitGroupT or (t - S.lastEmitGroupT) >= opts.groupEvery
      if groupDue then
        local sentAny = false
        for b = 1, 2 do
          local list = byBoard[b]
          for s = 1, 4 do
            local gr = list[s]
            if gr then
              local gc, gd, ge, gf, gg = W.packGroup(gr, s, b)
              local key = b .. ':' .. s
              local last = S.lastGroups[key]
              if not last or last[1] ~= gc or last[2] ~= gd or last[3] ~= ge or last[4] ~= gf or last[5] ~= gg then
                if emitState(W.KIND.STATE, m.id, m.round, gc, gd, ge, gf, gg) then
                  S.lastGroups[key] = { gc, gd, ge, gf, gg }
                  sentAny = true
                end
              end
            end
          end
        end
        if sentAny then S.lastEmitGroupT = t end
      end
      -- 时钟（只在整秒变化时发，10Hz 以内）
      local clock = snap.clock or { left = 0, limit = 0 }
      local left = tonumber(clock.left) or 0
      local limit = tonumber(clock.limit) or 0
      local ceilLeft = math.ceil(left)
      local lim10 = W.round10t(limit)
      if (not S.lastClock) or ceilLeft ~= S.lastClock.ceil or lim10 ~= S.lastClock.limit10 then
        local cc, cd2, ce, cf, cg = W.packClockSub(left, limit)
        if emitState(W.KIND.STATE, m.id, m.round, cc, cd2, ce, cf, cg) then
          S.lastClock = { left10 = W.round10t(left), limit10 = lim10, ceil = ceilLeft }
        end
      end
    end
    -- 结束上报：END（镜像）+ SETTLE（服务端，重复幂等直到 stage 离开 RUN）
    if S.endSeen and S.endResult then
      if not fullSentThisTick and not S.endPacketSent then emitEnd(t) end
      if (not S.settleSent) or (t - (S.lastSettleT or -1e9)) >= opts.settleRepeat then
        emitSettle(t)
      end
    end
  end

  -- ===== 镜像 tick =====
  local function mirrorTick(dt, t)
    if not S.match or not S.started or S.orphan then return end
    if S.syncing then
      -- FULL 已开始但尚未收到 SYNC_DONE：若一段时间没有新的连续包（末包丢失），重请 FULL
      local ref = S.lastHostPacketT or S.lastResyncSentT or -1e9
      if (t - ref) >= opts.syncingTimeout then
        S.syncing = false; S.synced = false; S.needFull = true; S.stateLastSeq = nil
        S.stats.resyncTimeouts = S.stats.resyncTimeouts + 1
        sendResync('timeout', true)
      end
      return
    end
    if S.needFull then
      if (t - (S.lastResyncSentT or -1e9)) >= opts.resyncEvery then
        sendResync(S.lastHostPacketT and 'gap' or 'start', false)
      end
      return
    end
    if S.synced and not S.endSeen and S.lastHostPacketT and (t - S.lastHostPacketT) >= opts.silenceTimeout then
      S.synced = false; S.needFull = true; S.stateLastSeq = nil
      S.stats.resyncTimeouts = S.stats.resyncTimeouts + 1
      sendResync('timeout', true)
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
    for i = 1, 4 do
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
    local clock = { left = tonumber(m.clock.left) or 0, limit = tonumber(m.clock.limit) or 0,
      running = (m.result == nil and (tonumber(m.clock.limit) or 0) > 0 and (tonumber(m.clock.left) or 0) > 0) }
    local out = {
      matchId = match and match.id or 0, round = match and match.round or 0,
      mode = match and match.mode or 0, stage = match and match.stage or 'RUN',
      host = match and match.host or 0,
      players = match and match.players or {}, names = match and match.names or {},
      ready = match and match.ready or {}, left = match and match.left or 0,
      clock = clock, boards = boards, groups = groups, teams = teams,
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
        teams = snap.teams, events = snap.events,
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
