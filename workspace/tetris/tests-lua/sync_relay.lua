-- 两个套件共用房间中继，路由/一帧延迟只维护一处；不执行服务端图。
local SYNC, WIRE, CFG, ARENA, arenaSpec, defaults = ...
local function copy(t)
  local o = {}
  if type(t) == 'table' then for i = 1, #t do o[i] = t[i] end end
  return o
end

local Relay = {}
Relay.__index = Relay
function Relay.new(def)
  local R = setmetatable({}, Relay)
  R.T = 0
  R.members = copy(def.members or { 1, 2, 3, 4, 5, 6, 7, 8 })
  R.names = def.names or {}
  R.clients = {}
  R.disabled = {}
  R.inbox = {}
  R.activity = {}
  R.online = {}
  for _, pid in ipairs(R.members) do R.activity[pid] = 'room'; R.online[pid] = true end
  R.match = nil
  R.spectators = {}
  R.endResult = nil
  R.dropFn = nil
  R.stats = { signIn = 0, fwd = 0, intsIn = 0, intsFwd = 0, dropped = 0, staleRound = 0, badRound = 0,
    badHost = 0, stageDrop = 0, settleAccepted = 0, settleRepeat = 0, markAccepted = 0, emoteAccepted = 0,
    secondMatchReject = 0, byKindIn = {}, byKindFwd = {} }
  R.logs = {}
  R.verbose = false
  R.opts = {}
  for k, v in pairs(defaults or {}) do R.opts[k] = v end
  for k, v in pairs(def.opts or {}) do R.opts[k] = v end
  return R
end
function Relay:isSpectator(pid)
  return self.match ~= nil and self.spectators[pid] == true
end
function Relay:matchFor(pid)
  local m = self.match
  if not m then return nil end
  return { id = m.id, round = m.round, mode = m.mode, host = m.host, players = copy(m.players),
    names = self.names, ready = m.ready, left = m.left, stage = m.stage,
    matchSeconds = m.matchSeconds, timeout = m.timeout }
end
function Relay:makeClient(pid)
  local c = { id = pid, socialWire = {}, socialEvt = {}, events = {}, ends = {} }
  c.sync = SYNC.new {
    wire = WIRE, config = CFG, arena = ARENA, arenaSpec = arenaSpec(), opts = self.opts,
    selfId = function() return pid end,
    isSpectator = function() return self:isSpectator(pid) end,
    now = function() return self.T end,
    send = function(seq, kind, a, b, c1, d, e, f, g)
      self:send(pid, seq, kind, a, b, c1, d, e, f, g)
      return true
    end,
    log = function(msg) if self.verbose then self.logs[#self.logs + 1] = '[' .. pid .. '] ' .. msg end end,
    onSocialWire = function(kind, aa, bb, cc, dd, ee, ff, gg)
      c.socialWire[#c.socialWire + 1] = { kind = kind, a = aa, b = bb, c = cc, d = dd, e = ee, f = ff, g = gg }
    end,
    onSocial = function(evt) c.socialEvt[#c.socialEvt + 1] = evt end,
    onEvent = function(evt) c.events[#c.events + 1] = evt end,
    onEnd = function(res) c.ends[#c.ends + 1] = res end,
  }
  self.clients[pid] = c
  return c
end
function Relay:makeAll()
  for _, pid in ipairs(self.members) do self:makeClient(pid) end
end
function Relay:open(def)
  if self.match then
    self.stats.secondMatchReject = self.stats.secondMatchReject + 1
    return false, 'second-match'
  end
  self.match = { id = def.id, round = def.round or 1, mode = def.mode or 0, host = def.host,
    players = copy(def.players), ready = {}, left = def.left or 60, stage = def.stage or 'PLAY',
    matchSeconds = def.matchSeconds or 60, timeout = 0 }
  self.spectators = {}
  self.endResult = nil
  for _, pid in ipairs(self.match.players) do self.activity[pid] = 'match' end
  return true
end
function Relay:addSpectator(pid)
  if not self.match then return false end
  self.spectators[pid] = true; self.activity[pid] = 'spectate'
  return true
end
function Relay:startRun()
  if not self.match then return false end
  self.match.stage = 'RUN'; self.match.left = 0
  return true
end
function Relay:setStage(stage, timeout)
  if not self.match then return false end
  self.match.stage = stage
  if timeout ~= nil then self.match.timeout = timeout end
  return true
end
function Relay:removePlayer(pid)
  local m = self.match
  if not m then return false end
  for i = #m.players, 1, -1 do if m.players[i] == pid then table.remove(m.players, i) end end
  self.activity[pid] = 'room'
  self.online[pid] = false
  return true
end
function Relay:addPlayer(pid, idx)
  local m = self.match
  if not m then return false end
  local exists = false
  for _, p in ipairs(m.players) do if p == pid then exists = true end end
  if not exists then
    if idx then table.insert(m.players, idx, pid) else m.players[#m.players + 1] = pid end
  end
  self.activity[pid] = 'match'; self.online[pid] = true
  return true
end
function Relay:dissolve()
  local m = self.match
  if not m then return false end
  for _, pid in ipairs(m.players) do self.activity[pid] = 'room' end
  for pid in pairs(self.spectators) do self.activity[pid] = 'room' end
  self.match = nil; self.spectators = {}
  return true
end
function Relay:hostLeave()
  local m = self.match
  if not m then return false end
  local old = m.host
  for i = #m.players, 1, -1 do if m.players[i] == old then table.remove(m.players, i) end end
  self.online[old] = false; self.activity[old] = 'room'
  m.host = m.players[1] or 0
  m.stage = 'SETTLE'; m.timeout = 2; m.left = 0
  return true
end
function Relay:push(toPid, pkt)
  if not self.online[toPid] then return end
  if self.dropFn and self.dropFn(pkt, toPid) then
    self.stats.dropped = self.stats.dropped + 1
    return
  end
  self.inbox[#self.inbox + 1] = { to = toPid, pkt = pkt }
  self.stats.fwd = self.stats.fwd + 1
  self.stats.intsFwd = self.stats.intsFwd + 10
  self.stats.byKindFwd[pkt.kind] = (self.stats.byKindFwd[pkt.kind] or 0) + 1
end
local function inList(list, v) for i = 1, #list do if list[i] == v then return true end end return false end
local function teamIn(players, mode, pid)
  if mode ~= 1 then return 1 end
  local n1 = math.floor(#players / 2)
  for i = 1, #players do if players[i] == pid then return (i <= n1) and 1 or 2 end end
  return 0
end
function Relay:send(from, seq, kind, a, b, c, d, e, f, g)
  local m = self.match
  local pkt = { from = from, seq = seq, kind = kind, a = a, b = b, c = c, d = d, e = e, f = f, g = g }
  self.stats.signIn = self.stats.signIn + 1
  self.stats.intsIn = self.stats.intsIn + 10
  self.stats.byKindIn[kind] = (self.stats.byKindIn[kind] or 0) + 1
  if not m then return end
  if kind == 53 then -- MARK → 69：sender∈players、stage∈PLAY|RUN、e==round、仅同队 participants
    if m.stage ~= 'PLAY' and m.stage ~= 'RUN' then return end
    if not inList(m.players, from) then return end
    if e ~= m.round then self.stats.badRound = self.stats.badRound + 1; return end
    local team = teamIn(m.players, m.mode, from)
    self.stats.markAccepted = self.stats.markAccepted + 1
    for _, pid in ipairs(m.players) do
      if pid ~= from and teamIn(m.players, m.mode, pid) == team then
        self:push(pid, { from = from, seq = 0, kind = 69, a = from, b = a, c = b, d = c, e = d, f = 0, g = 0 })
      end
    end
    return
  end
  if kind == 54 then -- EMOTE → 70：房间内所有其他在线者
    self.stats.emoteAccepted = self.stats.emoteAccepted + 1
    for _, pid in ipairs(self.members) do
      if pid ~= from and self.online[pid] then
        self:push(pid, { from = from, seq = 0, kind = 70, a = from, b = a, c = b, d = 0, e = 0, f = 0, g = 0 })
      end
    end
    return
  end
  if kind ~= 30 and kind ~= 31 and kind ~= 32 and kind ~= 33 and kind ~= 36 and kind ~= 20 then return end
  if a ~= m.id or b ~= m.round then self.stats.staleRound = self.stats.staleRound + 1; return end
  if kind == 20 then -- SETTLE：仅 host、stage RUN|SETTLE
    if from ~= m.host or (m.stage ~= 'RUN' and m.stage ~= 'SETTLE') then return end
    if m.stage == 'RUN' then
      m.stage = 'SETTLE'; m.left = 0
      self.stats.settleAccepted = self.stats.settleAccepted + 1
      local wr = c & 3
      self.endResult = { matchId = m.id, round = m.round, host = from, winnerRaw = wr,
        winner = (wr ~= 0) and wr or nil, reason = d, board = (c >> 5) & 3,
        score1 = e, score2 = f, at = (g or 0) / 10 }
    else
      self.stats.settleRepeat = self.stats.settleRepeat + 1
    end
    for _, pid in ipairs(m.players) do if pid ~= from then self:push(pid, pkt) end end
    for pid in pairs(self.spectators) do if pid ~= from then self:push(pid, pkt) end end
    return
  end
  if m.stage ~= 'RUN' then self.stats.stageDrop = self.stats.stageDrop + 1; return end
  if kind == 30 then
    if not inList(m.players, from) or from == m.host then return end
    self:push(m.host, pkt)
  elseif kind == 31 then
    if from ~= m.host and (inList(m.players, from) or self.spectators[from] == true) then self:push(m.host, pkt) end
  elseif kind == 32 or kind == 33 or kind == 36 then
    if from ~= m.host then self.stats.badHost = self.stats.badHost + 1; return end
    for _, pid in ipairs(m.players) do if pid ~= from then self:push(pid, pkt) end end
    for pid in pairs(self.spectators) do if pid ~= from then self:push(pid, pkt) end end
  end
end
function Relay:pump()
  local cur = self.inbox; self.inbox = {}
  for i = 1, #cur do
    local it = cur[i]
    local c = self.clients[it.to]
    if c and c.sync and not self.disabled[it.to] then c.sync:onRelay(it.pkt) end
  end
end
function Relay:frame(dt)
  dt = dt or (1 / 60)
  self.T = self.T + dt
  self:pump()
  for _, pid in ipairs(self.members) do
    local c = self.clients[pid]
    if c and c.sync and not self.disabled[pid] then c.sync:setMatch(self:matchFor(pid)) end
  end
  for _, pid in ipairs(self.members) do
    local c = self.clients[pid]
    if c and c.sync and not self.disabled[pid] then c.sync:tick(dt) end
  end
end
function Relay:frames(n, dt)
  for _ = 1, n do self:frame(dt) end
end
function Relay:write(pkt)
  local c = self.clients[pkt.to]
  if c and c.sync and not self.disabled[pkt.to] then c.sync:onRelay(pkt.pkt) end
end

return Relay
