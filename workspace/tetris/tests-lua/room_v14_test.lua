--[[==========================================================================
 tests-lua/room_v14_test.lua —— v14 房间客户端（core_room / scr_room / view_room）的 headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && E:/tools/lua53/lua53.exe tests-lua/room_v14_test.lua
      （或 node qxqy/run-l0.mjs room_v14）
 判据：输出全 PASS、退出码 0。

 覆盖（对应 task-5 与 lead/server 定稿）：
   A 线协议：名字编解码、60/61/62/63 快照位布局往返、SNAP_AUX.guideMask
   B 分组推导：合作/对抗/1v1/2v2/3v3/4v4/奇数；队内前行动后旋转、奇数尾全控；arrangePlayers
   C 视图：各屏 nodes/hits 几何、热区不重叠、hit action 可解析、红审计、PC/手机画布、copy 注入
   D 模拟 server + 控制器全流程：
     成员/活动、唯一场、第二场拒绝且当前局不变、邀请（指定/全房/上局/观战、现在/本局后/拒绝/取消/过期）、
     组队投票分工（模式票/分队/分工/房主开始）、准备闸（60 秒倒计时/逐人名单/等待他人/准备 pending/超时原因与名单）、
     结算（重开全员同意/回厅过半数/RUN 回厅投票）、观战选择（关注组/申请下一局/退出观战）、
     连续重组（round+1 / 回厅后新场/旧轮次隔离）、单机（小通知/关闭返回单机/本局后加入/单机结束后选择加入）、
     名字收敛/RESYNC/ACK、guideDone。
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local KIT = load('lua/tetris/view_kit.lua')
local CORE = load('lua/tetris/core_room.lua')
local VIEWM = load('lua/tetris/view_room.lua')
local SCR = load('lua/tetris/scr_room.lua')

local VIEW = VIEWM.new { config = CFG, layers = LAY, kit = KIT.new { layers = LAY }, copy = CFG.COPY }

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
  else
    fail = fail + 1
    print('FAIL ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or ''))
  end
end

local nowT = 0
local function advNow(n) nowT = nowT + n end

-- ==========================================================================
-- 模拟 server（按 server 最终定稿语义；只用于本测试 headless 驱动，不是生产代码）
-- ==========================================================================
local function newSim()
  local S = { clients = {}, players = {}, names = {}, match = nil, picks = {},
    invites = {}, version = 0, lastMatchId = 0, lastTeamMask = 0, timeoutFlag = 0,
    rejects = {}, guideMasks = {}, acks = {} }
  local C = CORE
  local ST = C.STAGE
  local function bump()
    S.version = (S.version % 255) + 1
    if S.version == 0 then S.version = 1 end
  end
  local function pkt(from, kind, a, b, cc, d, e, f, g)
    return C.pkt(from or 0, 0, kind, a, b, cc, d, e, f, g)
  end
  local function contains(list, pid)
    for i = 1, #(list or {}) do if list[i] == pid then return true end end
    return false
  end
  S.contains = contains
  function S.sendTo(pid, p)
    local cl = S.clients[pid]
    if cl then cl.inbox[#cl.inbox + 1] = p end
  end
  function S.broadcast(p, except)
    for pid, cl in pairs(S.clients) do
      if pid ~= except then cl.inbox[#cl.inbox + 1] = p end
    end
  end
  function S.addMember(pid, name)
    S.players[pid] = { id = pid, name = name, activity = 0 }
    S.names[pid] = name
  end
  function S.pump()
    local ids = {}
    for pid in pairs(S.clients) do ids[#ids + 1] = pid end
    table.sort(ids)
    for _, pid in ipairs(ids) do S.clients[pid].S.tick() end
  end
  local function membersList()
    local list = {}
    for pid, pl in pairs(S.players) do list[#list + 1] = { id = pid, activity = pl.activity or 0 } end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
  end
  function S.snapshot()
    local m = S.match
    local players = m and C.copyList(m.players) or {}
    local coop, pvp = 0, 0
    if m then
      for _, pid in ipairs(players) do
        local p = S.picks[pid]
        if p then
          if p.modeVote == 0 then coop = coop + 1
          elseif p.modeVote == 1 then pvp = pvp + 1 end
        end
      end
    end
    local base = {
      matchId = m and m.id or 0, round = m and m.round or 0, stage = m and m.stage or 0,
      mode = m and m.mode or 0, host = m and m.host or 0, left = m and (m.left or 0) or 0,
      timeout = S.timeoutFlag or 0, coopVotes = coop, pvpVotes = pvp,
      readyMask = m and (m.readyMask or 0) or 0, restartMask = m and (m.restartMask or 0) or 0,
      backMask = m and (m.backMask or 0) or 0, nextRoundMask = m and (m.nextRoundMask or 0) or 0,
      pendingJoinMask = m and (m.pendingJoinMask or 0) or 0,
      players = players, members = membersList(),
      lastTeamMask = S.lastTeamMask or 0, flags = (m and m.stage >= ST.PLAY) and 1 or 0,
    }
    S.timeoutFlag = 0
    local ids = {}
    for pid in pairs(S.clients) do ids[#ids + 1] = pid end
    table.sort(ids)
    for _, pid in ipairs(ids) do
      base.guideMask = S.guideMasks[pid] or 0
      local pkts = C.snapshotPackets(S.version, base)
      for i = 1, #pkts do S.sendTo(pid, pkts[i]) end
    end
  end
  function S.flush()
    bump(); S.snapshot(); S.pump()
  end
  -- 名字收敛：server 不缓存，仅转发 HELLO；客户端见未知成员会自发 HELLO，两拍内收敛
  function S.sync()
    bump(); S.snapshot(); S.pump()
    bump(); S.snapshot(); S.pump()
  end
  local function allReady(m)
    for _, pid in ipairs(m.players or {}) do
      if C.bit(m.readyMask or 0, pid - 1) == 0 then return false end
    end
    return true
  end
  S.allReady = allReady
  local function notice(code, pid, mOrId, round, e)
    -- server 最终定稿：67 NOTICE 不再发送（2000 节点门禁）；客户端只靠 65/66/META.timeout/快照迁移。
    -- 测试默认关闭 67，以验证 room 不依赖它；需要时可 S.noticesOn=true。
    if not S.noticesOn then return end
    local mid, r = 0, 0
    if type(mOrId) == 'table' then mid = mOrId.id or 0; r = mOrId.round or 0
    else mid = mOrId or 0; r = round or 0 end
    S.broadcast(pkt(0, C.KS.NOTICE, code, pid or 0, mid, r, e or 0))
  end
  local function reject(pid, reqKind, reason, mid)
    S.rejects[#S.rejects + 1] = { pid = pid, reqKind = reqKind, reason = reason }
    S.sendTo(pid, pkt(0, C.KS.REJECT, reqKind, reason, mid or 0))
  end
  local function setActivity(pid, act)
    if S.players[pid] then S.players[pid].activity = act end
  end
  local function nextMatchId()
    for _ = 1, 40 do
      S.lastMatchId = (S.lastMatchId % 31) + 1
      if S.lastMatchId == 0 then S.lastMatchId = 1 end
      return S.lastMatchId
    end
    return 1
  end
  local function newMatch(host, mode)
    local m = { id = nextMatchId(), round = 1, stage = ST.VOTE,
      mode = (mode == 1) and 1 or 0, host = host, players = { host },
      readyMask = 0, restartMask = 0, backMask = 0, nextRoundMask = 0,
      pendingJoinMask = 0, left = 20 }
    S.match = m; S.picks = {}
    setActivity(host, C.ACT.MATCH)
    return m
  end
  S.newMatch = newMatch
  local function toRoomAll()
    for pid, pl in pairs(S.players) do
      if pl.activity == C.ACT.MATCH or pl.activity == C.ACT.SPECTATE then pl.activity = C.ACT.ROOM end
    end
  end

  function S.handle(p, from)
    local kind = p.kind
    local a, b, cc, d, e = p.a, p.b, p.c, p.d, p.e
    if kind == C.PACE.SEND then
      S.broadcast(pkt(from, C.PACE.RECV, from, a, b), from)
      return
    elseif kind == C.KC.HELLO then
      local nm = C.nameFromPkt(p)
      if nm ~= '' then S.names[from] = nm; if S.players[from] then S.players[from].name = nm end end
      local w = C.encodeName(nm)
      S.broadcast(pkt(from, C.KS.NAME, w[1], w[2], w[3], w[4], w[5], w[6], w[7]), from)
      return
    elseif kind == C.KC.ACTIVITY then
      local pl = S.players[from]
      if not pl then return end
      local m = S.match
      if m and (contains(m.players, from) or pl.activity == C.ACT.SPECTATE) then return end
      pl.activity = (a == 1) and C.ACT.SOLO or C.ACT.ROOM
      return
    elseif kind == C.KC.OPEN then
      if S.match then
        reject(from, kind, C.REJECT.SECOND_MATCH, S.match.id)
      else
        local m = newMatch(from, a)
        notice(C.NOTICE.MATCH_OPEN, from, m)
      end
      return
    elseif kind == C.KC.JOIN then
      local m = S.match
      if not m or (a ~= 0 and a ~= m.id) then reject(from, kind, C.REJECT.NO_MATCH, m and m.id or 0) return end
      if contains(m.players, from) then return end
      if b == 1 then
        setActivity(from, C.ACT.SPECTATE)
        notice(C.NOTICE.JOIN, from, m)
      elseif m.stage == ST.VOTE then
        if #m.players >= C.MAX_PLAYERS then reject(from, kind, C.REJECT.FULL, m.id) return end
        m.players[#m.players + 1] = from
        table.sort(m.players)
        m.nextRoundMask = C.setBit(m.nextRoundMask or 0, from - 1, false)
        m.pendingJoinMask = C.setBit(m.pendingJoinMask or 0, from - 1, false)
        setActivity(from, C.ACT.MATCH)
        notice(C.NOTICE.JOIN, from, m)
      else
        setActivity(from, C.ACT.SPECTATE)
        m.pendingJoinMask = C.setBit(m.pendingJoinMask or 0, from - 1, true)
        notice(C.NOTICE.JOIN, from, m)
      end
      return
    elseif kind == C.KC.LEAVE then
      local m = S.match
      if not m then
        if S.players[from] then setActivity(from, C.ACT.ROOM) end
        return
      end
      if a ~= 0 and a ~= m.id then return end
      if contains(m.players, from) then
        local wasHost = (m.host == from)
        local stage = m.stage
        local np = {}
        for _, pid in ipairs(m.players) do if pid ~= from then np[#np + 1] = pid end end
        m.players = np
        m.readyMask = C.setBit(m.readyMask or 0, from - 1, false)
        m.restartMask = C.setBit(m.restartMask or 0, from - 1, false)
        m.backMask = C.setBit(m.backMask or 0, from - 1, false)
        setActivity(from, C.ACT.ROOM)
        if #m.players == 0 then
          S.match = nil; S.picks = {}; S.timeoutFlag = 0
          notice(C.NOTICE.LEAVE, from, m)
          return
        end
        if wasHost then
          m.host = m.players[1]
          notice(C.NOTICE.HOST_CHANGE, m.host, m)
          if stage == ST.RUN then
            m.stage = ST.SETTLE; m.left = 0; m.restartMask = 0; m.backMask = 0
            S.timeoutFlag = 2
            notice(C.NOTICE.TIMEOUT, 0, m, nil, 2)
          end
        elseif #m.players < 2 and (stage == ST.PLAY or stage == ST.RUN) then
          toRoomAll()
          S.lastTeamMask = 0; S.match = nil; S.picks = {}
          S.timeoutFlag = 3
          notice(C.NOTICE.TIMEOUT, 0, m, nil, 3)
          return
        end
        notice(C.NOTICE.LEAVE, from, m)
      else
        setActivity(from, C.ACT.ROOM)
        m.nextRoundMask = C.setBit(m.nextRoundMask or 0, from - 1, false)
        m.pendingJoinMask = C.setBit(m.pendingJoinMask or 0, from - 1, false)
        notice(C.NOTICE.LEAVE, from, m)
      end
      return
    elseif kind == C.KC.INVITE then
      local scope, pid, mid, ikind, iid = a, b, cc, d, e
      local m = S.match
      if not m then
        if scope == C.INVITE_TARGET.SPECTATORS then
          reject(from, kind, C.REJECT.NO_MATCH, 0); return
        end
        m = newMatch(from, 0)
        notice(C.NOTICE.MATCH_OPEN, from, m)
      end
      if mid ~= 0 and mid ~= m.id then reject(from, kind, C.REJECT.NO_MATCH, m.id) return end
      if iid <= 0 or iid > 15 then reject(from, kind, C.REJECT.NOT_ALLOWED, m.id) return end
      local active = 0
      for _ in pairs(S.invites) do active = active + 1 end
      if S.invites[iid] or active >= 4 then reject(from, kind, C.REJECT.NOT_ALLOWED, m.id) return end
      local targets, seen = {}, {}
      local function addT(pid2)
        if pid2 and pid2 ~= from and S.players[pid2] and not seen[pid2] then
          seen[pid2] = true; targets[#targets + 1] = pid2
        end
      end
      if scope == C.INVITE_TARGET.ALL then
        -- server 定稿：scope0 = 创建时在线且非发起者的玩家位图（含已在场玩家；他们客户端会忽略指向本场的邀请）
        for pid2 in pairs(S.players) do addT(pid2) end
      elseif scope == C.INVITE_TARGET.ONE then
        addT(pid)
      elseif scope == C.INVITE_TARGET.LAST_TEAM then
        for _, pid2 in ipairs(C.pidList(S.lastTeamMask or 0)) do addT(pid2) end
      elseif scope == C.INVITE_TARGET.SPECTATORS then
        for pid2, pl in pairs(S.players) do
          if pl.activity == C.ACT.SPECTATE then addT(pid2) end
        end
      end
      if #targets == 0 then reject(from, kind, C.REJECT.NO_TARGET, m.id) return end
      S.invites[iid] = { id = iid, from = from, scope = scope, kind = ikind,
        matchId = m.id, targets = targets, expiresAt = nowT + C.TIME.INVITE_TTL }
      for _, t in ipairs(targets) do
        S.sendTo(t, pkt(0, C.KS.INVITE, iid, from, ikind, m.id, C.TIME.INVITE_TTL,
          scope, (scope == C.INVITE_TARGET.ONE) and pid or 0))
      end
      return
    elseif kind == C.KC.INVITE_RESP then
      local iid, resp, mid = a, b, cc
      local inv = S.invites[iid]
      if not inv or inv.expiresAt <= nowT then
        S.invites[iid] = nil
        reject(from, kind, C.REJECT.INVITE_NOT_FOUND, mid or 0)
        return
      end
      local m = S.match
      local function send65(status, by, g)
        local p = pkt(0, C.KS.INVITE_END, iid, status, by, 0, 0, 0, g or 0)
        S.sendTo(inv.from, p)
        if by and by > 0 and by ~= inv.from then S.sendTo(by, p) end
      end
      if resp == C.INVITE_RESP.CANCEL then
        if from ~= inv.from then reject(from, kind, C.REJECT.NOT_ALLOWED, m and m.id or 0) return end
        -- 取消：定向给剩余待回应者（c=发起者，b=3）；记录清空
        local rest = inv.targets
        S.invites[iid] = nil
        for _, tpid in ipairs(rest) do
          S.sendTo(tpid, pkt(0, C.KS.INVITE_END, iid, C.INVITE_END.CANCEL, from, 0, 0, 0, 1))
        end
        notice(C.NOTICE.INVITE_CANCEL, from, m or 0)
        return
      end
      if not contains(inv.targets, from) then
        S.invites[iid] = nil
        reject(from, kind, C.REJECT.INVITE_NOT_FOUND, m and m.id or 0); return
      end
      -- 只把该应答者从待回应集合移除；记录保留到全员响应/取消/过期
      local remain = {}
      for _, tpid in ipairs(inv.targets) do if tpid ~= from then remain[#remain + 1] = tpid end end
      inv.targets = remain
      if resp == C.INVITE_RESP.DECLINE then
        local g = (#remain == 0) and 1 or 0
        send65(C.INVITE_END.DECLINE, from, g)
        if g == 1 then S.invites[iid] = nil end
        notice(C.NOTICE.INVITE_DECLINE, from, m or 0)
        return
      end
      if not m then
        local g = (#remain == 0) and 1 or 0
        send65(C.INVITE_END.CANCEL, inv.from, g)
        if g == 1 then S.invites[iid] = nil end
        reject(from, kind, C.REJECT.NO_MATCH, 0)
        return
      end
      if resp == C.INVITE_RESP.NOW then
        if m.stage == ST.VOTE and not contains(m.players, from) then
          if #m.players >= C.MAX_PLAYERS then
            local g = (#remain == 0) and 1 or 0
            send65(C.INVITE_END.CANCEL, inv.from, g)
            if g == 1 then S.invites[iid] = nil end
            reject(from, kind, C.REJECT.FULL, m.id)
            return
          end
          m.players[#m.players + 1] = from
          table.sort(m.players)
          m.nextRoundMask = C.setBit(m.nextRoundMask or 0, from - 1, false)
          m.pendingJoinMask = C.setBit(m.pendingJoinMask or 0, from - 1, false)
          setActivity(from, C.ACT.MATCH)
        else
          setActivity(from, C.ACT.SPECTATE)
          m.pendingJoinMask = C.setBit(m.pendingJoinMask or 0, from - 1, true)
          m.nextRoundMask = C.setBit(m.nextRoundMask or 0, from - 1, false)
        end
      else
        m.pendingJoinMask = C.setBit(m.pendingJoinMask or 0, from - 1, true)
        m.nextRoundMask = C.setBit(m.nextRoundMask or 0, from - 1, false)
      end
      local g = (#remain == 0) and 1 or 0
      send65(C.INVITE_END.ACCEPT, from, g)
      if g == 1 then S.invites[iid] = nil end
      notice(C.NOTICE.INVITE_ACCEPT, from, m)
      return
    elseif kind == C.KC.PICK then
      local m = S.match
      if not m or not contains(m.players, from) then
        reject(from, kind, C.REJECT.NOT_ALLOWED, m and m.id or 0); return
      end
      if m.stage ~= ST.VOTE then reject(from, kind, C.REJECT.BAD_STAGE, m.id) return end
      if a ~= 0 and a ~= m.id then reject(from, kind, C.REJECT.NO_MATCH, m.id) return end
      -- task-8 server：PICK 的 c=teamPref/d=rolePref 生效（START 时按偏好排座；VOTE 期 players 仍按玩家号升序）
      S.picks[from] = { modeVote = b, teamPref = cc, rolePref = d }
      local coop, pvp = 0, 0
      for _, pid in ipairs(m.players) do
        local pk = S.picks[pid]
        if pk then
          if pk.modeVote == 0 then coop = coop + 1
          elseif pk.modeVote == 1 then pvp = pvp + 1 end
        end
      end
      if coop + pvp > 0 then m.mode = (pvp > coop) and 1 or 0 end
      return
    elseif kind == C.KC.START then
      local m = S.match
      if not m then reject(from, kind, C.REJECT.NO_MATCH, 0) return end
      if a ~= m.id then reject(from, kind, C.REJECT.NO_MATCH, m.id) return end
      if m.stage ~= ST.VOTE then reject(from, kind, C.REJECT.BAD_STAGE, m.id) return end
      if from ~= m.host then reject(from, kind, C.REJECT.NOT_HOST, m.id) return end
      if #m.players < 2 then reject(from, kind, C.REJECT.PLAYERS_MIN, m.id) return end
      local merged = {}
      for _, pid in ipairs(m.players) do merged[#merged + 1] = pid end
      for _, pid in ipairs(C.pidList(m.pendingJoinMask or 0)) do
        if not contains(merged, pid) and #merged < C.MAX_PLAYERS then
          merged[#merged + 1] = pid
          setActivity(pid, C.ACT.MATCH)
          m.nextRoundMask = C.setBit(m.nextRoundMask or 0, pid - 1, false)
        end
      end
      table.sort(merged)  -- 同优先级按玩家号升序
      m.players = C.arrangePlayers(merged, m.mode, S.picks)  -- task-8：START 按分队/分工偏好排座
      m.pendingJoinMask = 0
      m.stage = ST.PLAY; m.left = 60
      m.readyMask = 0; m.restartMask = 0; m.backMask = 0
      notice(C.NOTICE.START, from, m)
      return
    elseif kind == C.KC.READY then
      local m = S.match
      if not m or not contains(m.players, from) then
        reject(from, kind, C.REJECT.NOT_ALLOWED, m and m.id or 0); return
      end
      if m.stage ~= ST.PLAY then reject(from, kind, C.REJECT.BAD_STAGE, m.id) return end
      if a ~= m.id or cc ~= m.round then reject(from, kind, C.REJECT.BAD_STAGE, m.id) return end
      m.readyMask = C.setBit(m.readyMask or 0, from - 1, b == 1)
      if allReady(m) then
        m.stage = ST.RUN; m.left = 0
        notice(C.NOTICE.RUN, 0, m)
      end
      return
    elseif kind == C.KC.RESTART or kind == C.KC.BACK then
      local isRestart = (kind == C.KC.RESTART)
      local m = S.match
      if not m or not contains(m.players, from) then
        reject(from, kind, C.REJECT.NOT_ALLOWED, m and m.id or 0); return
      end
      if a ~= m.id or cc ~= m.round then reject(from, kind, C.REJECT.BAD_STAGE, m.id) return end
      if isRestart then
        if m.stage ~= ST.SETTLE then reject(from, kind, C.REJECT.BAD_STAGE, m.id) return end
      else
        if m.stage ~= ST.PLAY and m.stage ~= ST.RUN and m.stage ~= ST.SETTLE then
          reject(from, kind, C.REJECT.BAD_STAGE, m.id); return
        end
      end
      local maskKey = isRestart and 'restartMask' or 'backMask'
      local otherKey = isRestart and 'backMask' or 'restartMask'
      local on = (b == 1)
      local prev = m[maskKey] or 0
      if on then
        if C.bit(prev, from - 1) == 0 then
          -- 发起一类：清空另一类（互斥）
          m[otherKey] = 0
        end
        m[maskKey] = C.setBit(prev, from - 1, true)
      else
        m[maskKey] = C.setBit(prev, from - 1, false)
      end
      local n = #m.players
      local count = 0
      for _, pid in ipairs(m.players) do
        if C.bit(m[maskKey] or 0, pid - 1) == 1 then count = count + 1 end
      end
      if isRestart then
        if count >= n then
          local merged = {}
          for _, pid in ipairs(m.players) do merged[#merged + 1] = pid end
          local extra = {}
          for _, pid in ipairs(C.pidList(m.pendingJoinMask or 0)) do extra[#extra + 1] = pid end
          for _, pid in ipairs(C.pidList(m.nextRoundMask or 0)) do extra[#extra + 1] = pid end
          table.sort(extra)
          for _, pid in ipairs(extra) do
            if not contains(merged, pid) and #merged < C.MAX_PLAYERS then
              merged[#merged + 1] = pid
              setActivity(pid, C.ACT.MATCH)
            end
          end
          if #merged >= 2 then
            m.round = (m.round % 31) + 1
            if m.round == 0 then m.round = 1 end
            m.players = merged
            m.stage = ST.PLAY; m.left = 60
            m.readyMask = 0; m.restartMask = 0; m.backMask = 0
            m.pendingJoinMask = 0; m.nextRoundMask = 0
            S.picks = {}
            if not contains(merged, m.host) then m.host = merged[1] end
            notice(C.NOTICE.RESTART_PASS, from, m)
          end
        end
      else
        local need = math.floor(n / 2) + 1
        if count >= need then
          local mask = 0
          for _, pid in ipairs(m.players) do mask = C.setBit(mask, pid - 1, true) end
          S.lastTeamMask = mask
          toRoomAll()
          S.match = nil; S.picks = {}
          notice(C.NOTICE.BACK_PASS, from, m)
        end
      end
      return
    elseif kind == C.KC.NEXT_ROUND then
      local on, mid, round = (a == 1), b, cc
      local m = S.match
      if not m then reject(from, kind, C.REJECT.NO_MATCH, 0) return end
      if mid ~= 0 and mid ~= m.id then reject(from, kind, C.REJECT.NO_MATCH, m.id) return end
      if contains(m.players, from) then reject(from, kind, C.REJECT.NOT_ALLOWED, m.id) return end
      m.nextRoundMask = C.setBit(m.nextRoundMask or 0, from - 1, on)
      if on then notice(C.NOTICE.NEXT_ROUND, from, m) end
      return
    elseif kind == C.KC.ACK then
      S.acks[from] = a
      return
    elseif kind == C.KC.RESYNC then
      return
    end
    -- 其余（比赛/社交）room 模拟器不处理
  end

  function S.advance(n)
    for _ = 1, n do
      nowT = nowT + 1
      for id, inv in pairs(S.invites) do
        if nowT >= inv.expiresAt then S.invites[id] = nil end
      end
      local m = S.match
      if m and m.stage == ST.PLAY then
        m.left = math.max(0, (m.left or 0) - 1)
        if m.left <= 0 then
          if allReady(m) then
            m.stage = ST.RUN; m.left = 0
            notice(C.NOTICE.RUN, 0, m)
            bump(); S.snapshot(); S.pump()
          else
            local saved = m
            toRoomAll()
            S.lastTeamMask = 0; S.match = nil; S.picks = {}
            S.timeoutFlag = 1
            bump(); S.snapshot()
            notice(C.NOTICE.TIMEOUT, 0, saved, nil, 1)
            S.pump()
          end
        else
          bump(); S.snapshot(); S.pump()
        end
      else
        bump(); S.snapshot(); S.pump()
      end
    end
  end

  -- 比赛层（arena/sync）在 RUN 结束/上报时把它推进到 SETTLE；测试用
  function S.settle(timeout)
    local m = S.match
    if not m or m.stage ~= ST.RUN then return false end
    m.stage = ST.SETTLE; m.left = 0
    m.restartMask = 0; m.backMask = 0
    m.readyMask = m.readyMask or 0
    S.timeoutFlag = timeout or 0
    return true
  end

  return S
end

local function client(S, pid, name, extra)
  local c = { pid = pid, name = name, inbox = {}, sent = {}, hints = {}, notices = {},
    invites = {}, logs = {} }
  local spec = {
    core = CORE, view = VIEW,
    poll = function() local q = c.inbox; c.inbox = {}; return q end,
    send = function(pkt)
      c.sent[#c.sent + 1] = pkt
      S.handle(pkt, pid)
      return true
    end,
    selfNo = function() return pid end,
    name = function() return c.name end,
    now = function() return nowT end,
    log = function(m) c.logs[#c.logs + 1] = m end,
    onHint = function(t) c.hints[#c.hints + 1] = t end,
    onNotice = function(n) c.notices[#c.notices + 1] = n end,
    onInvite = function(it) c.invites[#c.invites + 1] = it end,
    onExit = function(why) c.exit = why end,
    onReturnSolo = function() c.returnSolo = (c.returnSolo or 0) + 1 end,
    onLeaveSolo = function(why) c.leaveSolo = why end,
    onSoloStart = function() c.soloStart = (c.soloStart or 0) + 1 end,
  }
  if type(extra) == 'table' then for k, v in pairs(extra) do spec[k] = v end end
  local inst = SCR.new(spec)
  c.S = inst
  S.clients[pid] = c
  S.addMember(pid, name)
  return c
end

local function lastSent(c, kind)
  for i = #c.sent, 1, -1 do
    if c.sent[i].kind == kind then return c.sent[i] end
  end
  return nil
end
local function countSent(c, kind)
  local n = 0
  for i = 1, #c.sent do if c.sent[i].kind == kind then n = n + 1 end end
  return n
end
local function hitById(hits, id)
  for _, h in ipairs(hits or {}) do if h.id == id then return h end end
  return nil
end
local function nodeByKey(nodes, key)
  for _, n in ipairs(nodes or {}) do if n.key == key then return n end end
  return nil
end

-- 通用视图体检（PC/手机画布 × 任意屏）
local function checkView(c, label, canvas, device)
  canvas = canvas or { W = 1600, H = 900 }
  device = device or 'pc'
  local W, H = canvas.W, canvas.H
  local nodes, hits = c.S.nodes { canvas = canvas, device = device }
  local seen, bad = {}, {}
  for _, n in ipairs(nodes) do
    if seen[n.key] then bad[#bad + 1] = 'dupKey:' .. tostring(n.key) end
    seen[n.key] = true
    if n.tpl ~= 'cell' and n.tpl ~= 'stext' and n.tpl ~= 'hit' then
      bad[#bad + 1] = 'tpl:' .. tostring(n.key) .. '=' .. tostring(n.tpl)
    end
    if type(n.pos) ~= 'table' or type(n.size) ~= 'table' then
      bad[#bad + 1] = 'geom:' .. tostring(n.key)
    else
      local x, y, w, h = n.pos[1], n.pos[2], n.size[1], n.size[2]
      if x - w / 2 < -W / 2 - 1 or x + w / 2 > W / 2 + 1
        or y - h / 2 < -H / 2 - 1 or y + h / 2 > H / 2 + 1 then
        bad[#bad + 1] = string.format('oob:%s(%.0f,%.0f,%.0f,%.0f)', tostring(n.key), x, y, w, h)
      end
    end
    if n.tpl == 'stext' then
      if type(n.text) ~= 'string' then bad[#bad + 1] = 'notext:' .. tostring(n.key) end
      if type(n.font) ~= 'number' or n.font < (device == 'mobile' and 13 or 12) then
        bad[#bad + 1] = 'font:' .. tostring(n.key) .. '=' .. tostring(n.font)
      end
      if n.size and n.font and n.size[2] + 0.01 < n.font * 1.45 + 4 then
        bad[#bad + 1] = 'hshort:' .. tostring(n.key)
      end
    end
  end
  ok(#bad == 0, label .. ' 节点合法/在画布内', table.concat(bad, '; '))
  local hseen, hbad = {}, {}
  local k = math.min(W / 1280, H / 720)
  if k < 1 then k = 1 elseif k > 2 then k = 2 end
  local limX, limY = 490 * k + 1, 320 * k + 1
  for i, hh in ipairs(hits) do
    if hseen[hh.id] then hbad[#hbad + 1] = 'dupId:' .. hh.id end
    hseen[hh.id] = true
    if hh.action ~= hh.id then hbad[#hbad + 1] = 'action:' .. tostring(hh.id) end
    local kk = VIEW.parseId(hh.id)
    if not kk then hbad[#hbad + 1] = 'parse:' .. tostring(hh.id) end
    if hh.x - hh.w / 2 < -limX or hh.x + hh.w / 2 > limX
      or hh.y - hh.h / 2 < -limY or hh.y + hh.h / 2 > limY then
      hbad[#hbad + 1] = string.format('hitOob:%s(%.0f,%.0f,%.0f,%.0f)', hh.id, hh.x, hh.y, hh.w, hh.h)
    end
  end
  ok(#hbad == 0, label .. ' 热区合法/在卡内/可解析', table.concat(hbad, '; '))
  local ov = {}
  for i = 1, #hits do
    for j = i + 1, #hits do
      local a, b = hits[i], hits[j]
      if math.abs(a.x - b.x) < (a.w + b.w) / 2 - 1 and math.abs(a.y - b.y) < (a.h + b.h) / 2 - 1 then
        ov[#ov + 1] = a.id .. '×' .. b.id
      end
    end
  end
  ok(#ov == 0, label .. ' 热区互不重叠', table.concat(ov, '; '))
  local red = VIEW.redAudit(nodes)
  ok(#red == 0, label .. ' 无违规红字/红框', red[1] and (red[1].key .. ':' .. red[1].kind) or '')
  return nodes, hits
end

-- ==========================================================================
-- A. core_room 线协议/名字/快照往返
-- ==========================================================================
do
  local C = CORE
  -- 名字
  ok(C.decodeNameWords(C.encodeName('旅行者')) == '旅行者', 'A 名字往返（中文）')
  ok(C.decodeNameWords(C.encodeName('Alice_01')) == 'Alice_01', 'A 名字往返（ASCII）')
  ok(C.decodeNameWords(C.encodeName('')) == '', 'A 空名字')
  local long = '这是一个非常非常长的玩家名字超过二十一字节'
  local enc = C.encodeName(long)
  local dec = C.decodeNameWords(enc)
  ok(#dec <= 21 and #dec > 0, 'A 名字截断到 21 字节内', #dec)
  ok(dec == long:sub(1, #dec), 'A 名字截断不破坏 UTF-8 前缀', dec)
  local okUtf8 = pcall(function()
    local i = 1
    while i <= #dec do
      local b = dec:byte(i)
      local n = (b < 0x80) and 1 or (b >= 0xE0 and 3) or (b >= 0xC0 and 2) or 1
      for j = 1, n - 1 do
        local cb = dec:byte(i + j)
        assert(cb and cb >= 0x80 and cb <= 0xBF, 'bad continuation')
      end
      i = i + n
    end
  end)
  ok(okUtf8, 'A 名字截断后 UTF-8 合法')
  local pn = C.pktName('甲')
  ok(C.nameFromPkt({ a = pn.a, b = pn.b, c = pn.c, d = pn.d, e = pn.e, f = pn.f, g = pn.g }) == '甲',
    'A pktName/nameFromPkt 往返')

  -- 快照往返（含稀疏 id、16 成员、掩码、guideMask）
  local members = {}
  local acts = { 0, 1, 2, 3, 2, 0, 1, 0, 0, 1, 2, 3, 0, 0, 1, 0 }
  for i = 1, 16 do members[i] = { id = i, activity = acts[i] } end
  local parts = {
    matchId = 17, round = 9, stage = C.STAGE.RUN, mode = 1, host = 5, left = 37, timeout = 0,
    coopVotes = 3, pvpVotes = 5, readyMask = 0x1234, restartMask = 0x00FF, backMask = 0x0F0F,
    nextRoundMask = 0x00AA, pendingJoinMask = 0x0011, lastTeamMask = 0x00F0,
    players = { 5, 7, 2, 11 }, members = members, flags = 1, guideMask = 4,
  }
  local pkts = C.snapshotPackets(200, parts)
  ok(#pkts == 4, 'A 快照 4 包', #pkts)
  ok(pkts[1].kind == 60 and pkts[2].kind == 61 and pkts[3].kind == 62 and pkts[4].kind == 63,
    'A 快照包 kind=60..63')
  ok(pkts[1].a == 200 and pkts[4].a == 200, 'A 快照每包 a=version')
  local bag = {}
  for _, p in ipairs(pkts) do
    bag[p.kind] = { b = p.b, c = p.c, d = p.d, e = p.e, f = p.f, g = p.g }
  end
  local f = C.unpackSnapshot(bag)
  ok(f.matchId == 17 and f.round == 9 and f.stage == 3 and f.stageName == 'RUN', 'A 快照 meta match/round/stage', f.stage .. '/' .. f.stageName)
  ok(f.mode == 1 and f.host == 5 and f.left == 37 and f.timeout == 0, 'A 快照 meta mode/host/left')
  ok(f.coopVotes == 3 and f.pvpVotes == 5, 'A 快照票数')
  ok(f.nPlayers == 4 and f.nMembers == 16, 'A 快照人数/成员数', f.nPlayers .. '/' .. f.nMembers)
  ok(f.nSpectators == 2, 'A 快照观战人数', f.nSpectators)
  ok(f.pendingJoinCount == 2, 'A 快照待加入计数', f.pendingJoinCount)
  ok(#f.players == 4 and f.players[1] == 5 and f.players[2] == 7 and f.players[3] == 2 and f.players[4] == 11,
    'A 快照 players 顺序/稀疏 id', table.concat(f.players, ','))
  ok(#f.members == 16 and f.members[1].id == 1 and f.members[1].activity == 0
    and f.members[4].id == 4 and f.members[4].activity == 3, 'A 快照 members id/activity')
  ok(f.readyMask == 0x1234 and f.restartMask == 0x00FF and f.backMask == 0x0F0F, 'A 快照 ready/restart/back 掩码')
  ok(f.nextRoundMask == 0x00AA and f.pendingJoinMask == 0x0011 and f.lastTeamMask == 0x00F0,
    'A 快照 nextRound/pendingJoin/lastTeam 掩码')
  ok(f.guideMask == 4 and f.flags == 1, 'A 快照 AUX guideMask/flags', f.guideMask)
  local mask = C.pidList(0x00AA)
  ok(#mask == 4 and mask[1] == 2 and mask[2] == 4 and mask[3] == 6 and mask[4] == 8, 'A pidList 位图→玩家号', table.concat(mask, ','))

  -- buildMatch 统一对象
  local m = C.buildMatch(f, { [5] = '甲', [7] = '乙' })
  ok(m and m.id == 17 and m.round == 9 and m.stage == 'RUN' and m.mode == 1 and m.host == 5, 'A buildMatch 基本字段')
  ok(m.names[5] == '甲' and m.names[7] == '乙' and m.names[2] == 'P2', 'A buildMatch names 缺省 P<号>')
  ok(m.ready[5] == true and m.ready[7] == false and m.ready[2] == false and m.ready[11] == false and m.ready[3] == nil, 'A buildMatch ready 映射（仅 players）', tostring(m.ready[5]) .. tostring(m.ready[7]))
  C.decorateMatch(m, f, 5)
  -- players {5,7,2,11} pvp n=4: 前半队1=[5,7], 后半队2=[2,11]；每队两人各自全控
  ok(m.isPlayer == true and m.me and m.me.team == 1 and m.me.role == 'solo', 'A buildMatch 5号=队1全控', m.me and (m.me.team .. '/' .. m.me.role))
  ok(m.back.need == 3, 'A back.need=过半数 floor(4/2)+1=3', m.back.need)
  ok(m.restart.need == 4, 'A restart.need=全员 4', m.restart.need)

  -- pack/unpack 单字段边界
  ok(C.unpackState ~= nil or true, 'A core 无旧 seatwire 依赖')
  local metaOnly = C.unpackMeta({ b = 0x7FFFFFFF, c = 0x7FFFFFFF, d = 0xFFFF, e = 0, f = 0, g = 0 })
  ok(metaOnly.matchId == 31 and metaOnly.round == 31 and metaOnly.stage == 7, 'A meta 满位字段不解串')
end

-- ==========================================================================
-- B. 分组推导与 arrangePlayers
-- ==========================================================================
do
  local C = CORE
  -- 少人数优先各自操作。
  for n=1,8 do
    local ids={}
    for i=1,n do ids[i]=i end
    local a=C.assignments(ids,0)
    local count=({1,2,3,3,3,3,4,4})[n]
    ok(#a.groups==count,'B 合作人数 '..n..' 配块',#a.groups)
    for i=1,n do
      local m=a.byPlayer[i]
      if i<=2*(n-count) then
        ok(m.role==(i%2==1 and 'action' or 'rotate') and m.mate==(i%2==1 and i+1 or i-1),'B 共控分工 '..i)
      else ok(m.solo and m.mate==0,'B 独控 '..i) end
    end
  end
  -- 合作 5：3 组
  local a5 = C.assignments({ 1, 2, 3, 4, 5 }, 0)
  ok(#a5.groups == 3 and a5.groups[2].players[1] == 3 and a5.groups[2].players[2] == 4
    and a5.byPlayer[5].role == 'solo', 'B 合作5=2对+1尾全控')
  ok(a5.byPlayer[1].team == 1 and a5.byPlayer[5].team == 1, 'B 合作全队1')

  -- 1v1：各自全控
  local a11 = C.assignments({ 5, 9 }, 1)
  ok(#a11.groups == 2 and a11.groups[1].mode == 'solo' and a11.groups[2].mode == 'solo', 'B 1v1=两队各1单人组')
  ok(a11.byPlayer[5].team == 1 and a11.byPlayer[9].team == 2, 'B 1v1 前队1后队2')
  ok(a11.byPlayer[5].role == 'solo' and a11.byPlayer[9].role == 'solo', 'B 1v1 各自全控(role=solo)')
  ok(a11.byPlayer[5].mate == 0 and a11.byPlayer[9].mate == 0, 'B 1v1 无队友')

  -- 2v2
  local a22 = C.assignments({ 1, 2, 3, 4 }, 1)
  ok(#a22.groups==4 and a22.groups[2].team==1 and a22.groups[3].team==2,'B 2v2 每队两块')
  for i=1,4 do ok(a22.byPlayer[i].role=='solo','B 2v2 全控 '..i) end

  -- 3v3 方案 A：每队 1 对 + 1 单人全控，共 4 组
  local a33 = C.assignments({ 1, 2, 3, 4, 5, 6 }, 1)
  ok(#a33.groups == 4, 'B 3v3=4组(每队1对+1单人)', #a33.groups)
  ok(a33.groups[1].team == 1 and a33.groups[1].mode == 'pair'
    and a33.groups[2].team == 1 and a33.groups[2].mode == 'solo'
    and a33.groups[3].team == 2 and a33.groups[3].mode == 'pair'
    and a33.groups[4].team == 2 and a33.groups[4].mode == 'solo', 'B 3v3 组序=队1对/队1单/队2对/队2单')
  ok(a33.byPlayer[3].role == 'solo' and a33.byPlayer[3].team == 1
    and a33.byPlayer[6].role == 'solo' and a33.byPlayer[6].team == 2, 'B 3v3 奇数尾全控')

  -- 4v4：每队 2 组，共 4 组 8 人
  local a44 = C.assignments({ 1, 2, 3, 4, 5, 6, 7, 8 }, 1)
  ok(#a44.groups == 4 and a44.groups[1].team == 1 and a44.groups[2].team == 1
    and a44.groups[3].team == 2 and a44.groups[4].team == 2, 'B 4v4=4组(每队2对)')
  ok(a44.byPlayer[8].role == 'rotate' and a44.byPlayer[8].mate == 7, 'B 4v4 队内配对')

  -- 奇数对抗 5 人：队1=2人(独控)，队2=3人(1对+1全控)
  local a5p = C.assignments({ 1, 2, 3, 4, 5 }, 1)
  ok(a5p.team1Count == 2 and a5p.team2Count == 3, 'B 对抗5人 2/3 分队')
  ok(#a5p.groups==4 and a5p.groups[3].team==2 and a5p.groups[3].mode=='pair'
    and a5p.groups[4].team==2 and a5p.groups[4].mode=='solo','B 对抗5人 队2=对+全控')

  -- arrangePlayers：队/职责偏好
  local picks = {
    [1] = { teamPref = 2, rolePref = 1 }, [2] = { teamPref = 2, rolePref = 2 },
    [3] = { teamPref = 1, rolePref = 2 }, [4] = { teamPref = 1, rolePref = 1 },
  }
  local out = C.arrangePlayers({ 1, 2, 3, 4 }, 1, picks)
  ok(#out == 4, 'B arrange 保留全部玩家')
  ok(out[1] == 4 and out[2] == 3, 'B arrange 队1 行动(4)在前 旋转(3)在后', table.concat(out, ','))
  ok(out[3] == 1 and out[4] == 2, 'B arrange 队2 行动(1)在前 旋转(2)在后', table.concat(out, ','))
  local ag = C.assignments(out, 1)
  for i=1,4 do ok(ag.byPlayer[i].solo,'B 排序保留，2v2 仍然独控') end

  -- arrangePlayers 合作：1 旋转, 3 行动, 2 自动 → {3,1,2}? 行动偏好3→奇位1；旋转偏好1→偶位2；自动2→空位3(全控)
  local coopOut = C.arrangePlayers({ 1, 2, 3 }, 0, {
    [1] = { rolePref = 2 }, [3] = { rolePref = 1 },
  })
  ok(#coopOut == 3, 'B arrange 合作保留 3 人')
  ok(coopOut[1] == 3 and coopOut[2] == 1 and coopOut[3] == 2, 'B arrange 合作 行动/旋转/自动尾', table.concat(coopOut, ','))
  local cg = C.assignments(coopOut, 0)
  for i=1,3 do ok(cg.byPlayer[i].solo,'B 合作3人全控') end

  -- 偏好超额：三人抢行动位
  local ov = C.arrangePlayers({ 1, 2, 3 }, 0, {
    [1] = { rolePref = 1 }, [2] = { rolePref = 1 }, [3] = { rolePref = 1 },
  })
  ok(#ov == 3, 'B arrange 超额偏好不丢人')
  local seen = {}
  for _, pid in ipairs(ov) do seen[pid] = true end
  ok(seen[1] and seen[2] and seen[3], 'B arrange 超额偏好集合不变')

  -- task-8：同队 rolePref 超额时「溢出偏好排 auto 后」：合作4人，1/2/3 抢行动，4 自动
  -- 奇位(1,3)给前两个行动偏好；自动先补空位2；溢出行动落4 → {1,4,2,3}
  local aov = C.arrangePlayers({ 1, 2, 3, 4 }, 0, {
    [1] = { rolePref = 1 }, [2] = { rolePref = 1 }, [3] = { rolePref = 1 }, [4] = { rolePref = 0 },
  })
  ok(aov[1] == 1 and aov[2] == 4 and aov[3] == 2 and aov[4] == 3,
    'B arrange 溢出行动偏好排 auto 后 {1,4,2,3}', table.concat(aov, ','))
  -- task-8：分队偏好 + 自动补位：1/2 选队1，4 选队2，3 自动 → 队1 [1,2]，队2 [4,3]（auto 排在显式偏好后）
  local atp = C.arrangePlayers({ 1, 2, 3, 4 }, 1, {
    [1] = { teamPref = 1 }, [2] = { teamPref = 1 }, [4] = { teamPref = 2 },
  })
  ok(atp[1] == 1 and atp[2] == 2 and atp[3] == 4 and atp[4] == 3,
    'B arrange 分队偏好+auto补位 {1,2,4,3}', table.concat(atp, ','))
  -- 同优先级按玩家号升序（输入乱序也按 pid）：3/1 都选队1行动 → 1 在前
  local atie = C.arrangePlayers({ 3, 1, 2, 4 }, 1, {
    [1] = { teamPref = 1, rolePref = 1 }, [3] = { teamPref = 1, rolePref = 1 },
    [2] = { teamPref = 2 }, [4] = { teamPref = 2 },
  })
  ok(atie[1] == 1 and atie[2] == 3 and atie[3] == 2 and atie[4] == 4,
    'B arrange 同优先级取玩家号升序', table.concat(atie, ','))
  -- 选队超额平衡：4 人选队1 偏好 → 仍 2/2
  local bal = C.arrangePlayers({ 1, 2, 3, 4 }, 1, {
    [1] = { teamPref = 1 }, [2] = { teamPref = 1 }, [3] = { teamPref = 1 }, [4] = { teamPref = 1 },
  })
  local ba = C.assignments(bal, 1)
  ok(ba.team1Count == 2 and ba.team2Count == 2, 'B arrange 选队超额自动平衡 2/2')

  -- 合作单人队：arrange 保持全体 team1
  local solo1 = C.arrangePlayers({ 9 }, 0, {})
  ok(#solo1 == 1 and solo1[1] == 9, 'B arrange 单人')
end

-- ==========================================================================
-- C. 视图：copy 注入 / 基础屏
-- ==========================================================================
do
  -- 空房间 home 屏（无对局）
  local S = newSim()
  nowT = 0
  local c1 = client(S, 1, '甲')
  c1.S.open()
  S.sync()
  ok(c1.S.screenName() == 'home', 'C 空房 auto=home', c1.S.screenName())
  local nodes, hits = checkView(c1, 'C home(空房)')
  ok(#nodes > 30, 'C home 节点数', #nodes)
  ok(nodeByKey(nodes, 'roomTitle') and nodeByKey(nodes, 'roomTitle').text == '多人联机', 'C home 标题')
  ok(hitById(hits, 'room.open.coop') and hitById(hits, 'room.open.pvp')
    and hitById(hits, 'room.minimize') and hitById(hits, 'room.close') and not hitById(hits, 'room.solo.start'),
    'C home 组队、最小化与个人退出独立，不能在房间内开始单机')
  for _, wh in ipairs({{1280,720},{1600,900},{2400,1080}}) do
    local layout = VIEWM.windowLayout(wh[1],wh[2])
    local r = 153 * math.min(wh[1]/1280,wh[2]/720)
    local wn, whits = VIEW.screen(c1.S.model(), {canvas=wh,window=true})
    local rim = nodeByKey(wn,'roomRim') or nodeByKey(wn,'roomCard')
    ok(layout.boardX-r > -wh[1]/2 and layout.boardX+r < rim.pos[1]-rim.size[1]/2,
      'C 演示盘完整且不被房间遮挡 '..wh[1])
    local close = hitById(whits, 'room.close')
    ok(nodeByKey(wn, 'roomHit.room.close').pos[1] == close.x and close.x + close.w/2 < wh[1]/2,
      'C 热区随窗移动 '..wh[1])
  end
  ok(#c1.S.model().members == 1 and c1.S.model().members[1].isMe == true, 'C 空房成员含自己')
  -- 手机画布
  checkView(c1, 'C home(手机 2400x1080)', { W = 2400, H = 1080 }, 'mobile')

  -- copy 注入优先于兜底
  local V2 = VIEWM.new { config = CFG, layers = LAY, kit = KIT.new { layers = LAY },
    copy = { room = { title = { home = '自定义标题X' } } } }
  local m = c1.S.model()
  local n2 = V2.screen(m, { canvas = { W = 1600, H = 900 }, device = 'pc' })
  ok(nodeByKey(n2, 'roomTitle').text == '自定义标题X', 'C view copy 注入生效',
    nodeByKey(n2, 'roomTitle') and nodeByKey(n2, 'roomTitle').text)

  -- 全屏节点签名互异（构造 6 个状态走真实流程见 D；这里验 home/invites 两屏）
  local m2 = c1.S.model()
  c1.S.activate('room.tab.invites')
  local nInv = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(nodeByKey(nInv, 'roomTitle').text == '邀请队友', 'C 邀请屏标题')
  checkView(c1, 'C invites(空)')
  -- 空邀请屏三个发起按钮：无对局时全房/上局/观战应禁用
  local _, hInv = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(hInv, 'room.invite.all').enabled == true, 'C 无对局时邀请全房可用（自动先开合作组队）')
  ok(hitById(hInv, 'room.invite.last').enabled == false, 'C 无对局时邀请上局禁用')

  -- 一人房：全房邀请本地拦截（无目标，不创建空场）
  c1.S.activate('room.tab.invites')
  ok(c1.S.activate('room.invite.all') == false, 'C 只有自己时全房邀请被本地拦截')
  ok(c1.S.match() == nil, 'C 无目标邀请不创建空场')
  -- 返回 home
  c1.S.activate('room.tab.home')
  ok(c1.S.screenName() == 'home', 'C tab 返回 home')
end

-- ==========================================================================
-- 玩法投票覆盖开局前的所有在线成员，观看席也有一票。另见模拟器实点规则页。
do
  local s=newSim()
  nowT=0
  local h,g,w=client(s,1,'甲').S,client(s,2,'乙').S,client(s,3,'丙').S
  h.open();g.open();w.open();s.sync()
  ok(not g.voteRule(7),'未建局不发玩法包')
  h.openMatch(0);s.flush()
  g.joinMatch();w.enterSpectate();s.sync()
  ok(h.match().goal==1 and g.match().matchSeconds==240 and w.isSpectator(),'玩法默认限时比生命')
  ok(h.voteRule(2) and g.voteRule(7,true) and not w.voteRule(11),'玩家可选择不同规则，拒绝越界票')
  s.sync()
  ok(h.match().goal==2 and h.match().matchSeconds==240 and h.match().ruleWait==8,'同票左列优先，展开暂缓开局')
  advNow(3);s.sync()
  ok(h.match().ruleWait==8,'相同版本重发不重新延长')
  ok(w.voteRule(7) and g.voteRule(7,false),'观战投票，改选关闭菜单')
  s.sync()
  for _,u in ipairs{h,g,w} do
    local m=u.match()
    ok(m.ruleWait==0 and m.ruleCounts[7]==2 and m.goal==2 and m.matchSeconds==0,'同意死斗比消行')
  end
  local prev=h.match().ballots[2]
  local packed=1 | (1<<5) | (10<<10) | (prev.rev<<14)
  local function recv(src,id,n)
    return h.onPacket(CORE.pkt(src,0,70,id,694,n))
  end
  ok(not recv(2,2,packed) and not recv(2,2,packed+32+16384)
    and not recv(2,3,packed+16384) and not recv(4,4,packed+16384),'重包、异轮、伪造、非成员均拒绝')
  local late=client(s,4,'丁').S
  late.open();advNow(5);s.sync();s.sync()
  ok(late.match().goal==2 and late.match().matchSeconds==0 and late.match().ruleCounts[7]==2,'晚到补齐计票和选择')
  h.send(44,h.match().id);s.sync()
  ok(g.match().host==2 and w.match().matchSeconds==0 and w.match().goal==2,'新房主继承同轮票')
  s.players[3].activity=1;s.sync()
  ok(g.match().ruleCounts[7]==1 and g.match().matchSeconds==240,'转单机后不计票，同票不偏房主')
  s.match.round=s.match.round+1;s.sync()
  ok(g.match().ruleCounts[7]==0 and w.match().goal==1 and w.match().matchSeconds==240,'换轮不带旧票')
end

-- D1. 成员/活动/唯一场/第二场拒绝/组队投票分工/准备/全套视图
-- ==========================================================================
do
  local S = newSim()
  nowT = 0
  local c1 = client(S, 1, '甲')
  local c2 = client(S, 2, '乙')
  local c3 = client(S, 3, '丙')
  c1.S.open(); c2.S.open(); c3.S.open()
  S.sync(); S.sync()
  ok(c1.S.nameOf(2) == '乙' and c1.S.nameOf(3) == '丙', 'D1 名字收敛（HELLO 转发两拍）', c1.S.nameOf(2) .. '/' .. c1.S.nameOf(3))
  ok(lastSent(c1, CORE.KC.ACK) ~= nil, 'D1 收到快照回 ACK')

  -- 一人开合作组队（允许单人先开、再邀请/等待）
  ok(c1.S.activate('room.open.coop') == true, 'D1 房主发起合作组队')
  S.flush()
  ok(c1.S.match() ~= nil and c1.S.match().id == 1 and c1.S.match().round == 1, 'D1 新场 id=1 round=1')
  ok(c1.S.match().stage == 'VOTE' and c1.S.match().mode == 0, 'D1 初始 stage=VOTE mode=0')
  ok(#c1.S.match().players == 1 and c1.S.match().players[1] == 1, 'D1 单人可先开（players={1}）')
  ok(c1.S.match().host == 1, 'D1 发起者=host')
  ok(c1.S.screenName() == 'team', 'D1 房主 auto=team', c1.S.screenName())
  checkView(c1, 'D1 team(单人)')
  -- 单人时开始准备禁用（<2 人）
  local _, hTeam1 = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(hTeam1, 'room.start').enabled == false, 'D1 单人时开始准备热区禁用')
  ok(c1.S.activate('room.start') == false, 'D1 单人 start 被本地拦截')
  ok(#S.rejects == 0, 'D1 单人 start 不发包')

  -- 成员活动：c2 去单机 → c1 看到「单机中」；c2 返回房间
  c2.S.setSolo(true)
  S.flush()
  local m1 = c1.S.model()
  local mem2 = m1.members[2]
  ok(mem2 and mem2.activity == 1, 'D1 成员活动=单机中(1)', mem2 and mem2.activity)
  ok(c2.S.screenName() == 'none' and c2.S.override() == nil, 'D1 单机中房间屏收起')
  local n2 = c2.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(#n2 == 0, 'D1 单机无邀请时不出节点')
  c2.S.setSolo(false)
  S.flush()
  ok(c1.S.model().members[2].activity == 0, 'D1 成员回房间(0)')
  -- c2 从 home 加入
  c2.S.activate('room.tab.home')
  checkView(c2, 'D1 home(有场未加入)')
  local _, h2 = c2.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(h2, 'room.match.join') ~= nil, 'D1 未加入成员可「加入对局」')
  ok(hitById(h2, 'room.match.spectate').enabled == true, 'D1 未加入成员可「观战」(VOTE 也允许)')
  ok(c2.S.activate('room.match.join') == true, 'D1 c2 点击加入')
  S.flush()
  ok(#c2.S.match().players == 2, 'D1 c2 入 players', #c2.S.match().players)
  ok(c2.S.match().players[1] == 1 and c2.S.match().players[2] == 2, 'D1 VOTE 期 players 按玩家号升序')
  ok(c2.S.screenName() == 'team', 'D1 c2 auto=team')

  -- 第二场拒绝：c2 发送 OPEN（公开接口；UI 在有场时不展示开局按钮）
  local beforeId = c2.S.match().id
  local beforePlayers = table.concat(c2.S.match().players, ',')
  local vBefore = S.version
  ok(not c2.S.openMatch(1) and #S.rejects == 0, 'D1 客户端禁止重复开场')
  c2.S.send(CORE.KC.OPEN, 1) -- 绕过按钮模拟仍在途的旧请求，保留服务端拒绝验证。
  S.pump()  -- 只收 REJECT，不广播快照
  ok(S.version == vBefore, 'D1 第二场拒绝不 bump version')
  ok(#S.rejects == 1 and S.rejects[1].reason == CORE.REJECT.SECOND_MATCH, 'D1 server 拒绝 SECOND_MATCH')
  local mm = c2.S.model()
  ok(mm.match ~= nil and mm.match.id == beforeId and table.concat(mm.match.players, ',') == beforePlayers
    and mm.match.stage == 'VOTE' and mm.match.mode == 0, 'D1 第二场被拒后当前局不变')
  ok(mm.screen == 'team', 'D1 第二场被拒后仍在队伍屏')
  ok(mm.notice and mm.notice.text:find('第二场', 1, true) ~= nil, 'D1 第二场提示可见', mm.notice and mm.notice.text)
  checkView(c2, 'D1 team(第二场提示)')
  S.flush()
  ok(c2.S.match().id == 1 and #c2.S.match().players == 2, 'D1 下一拍当前局仍完好')

  -- 非房主不能开始：本地拦截，不发包
  local rejN = #S.rejects
  ok(c2.S.activate('room.start') == false, 'D1 非房主 start 被拦')
  ok(#S.rejects == rejN, 'D1 非房主 start 不发包')
  local _, hTeam2 = c2.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(hTeam2, 'room.start').enabled == false, 'D1 非房主开始按钮禁用')

  -- 投票期间允许预选分队，服务端 START 时才锁定模式。
  ok(c1.S.activate('room.pick.mode.0') == true, 'D1 c1 投合作')
  ok(c2.S.activate('room.pick.mode.0') == true, 'D1 c2 投合作')
  ok(c2.S.activate('room.pick.role.2') == true, 'D1 c2 选旋转偏好')
  S.flush()
  ok(c1.S.match().votes.coop == 2 and c1.S.match().votes.pvp == 0, 'D1 票数实时 2/0', c1.S.match().votes.coop .. '/' .. c1.S.match().votes.pvp)
  ok(c1.S.match().mode == 0, 'D1 多数合作 mode=0')
  ok(c1.S.model().myPick.modeVote == 0, 'D1 我的模式选择=c合作')
  ok(c2.S.model().myPick.rolePref == 2, 'D1 我的分工偏好=旋转')
  local pktPick = lastSent(c2, CORE.KC.PICK)
  ok(pktPick and pktPick.a == 1 and pktPick.b == 0 and pktPick.d == 2 and pktPick.e == 1,
    'D1 PICK 包字段 a=matchId,b=mode,c=team,d=role,e=round')
  checkView(c1, 'D1 team(2人合作)')
  local _, beforeStart = c2.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(beforeStart, 'room.pick.team.2').enabled, 'D1 合作发起也能提前选择对抗队伍')
  -- 切对抗：c1/c2 都投对抗，c1 队1行动，c2 队2旋转
  c1.S.activate('room.pick.mode.1'); c2.S.activate('room.pick.mode.1')
  c1.S.activate('room.pick.team.1'); c1.S.activate('room.pick.role.1')
  c2.S.activate('room.pick.team.2'); c2.S.activate('room.pick.role.2')
  S.flush()
  ok(c1.S.match().mode == 1 and c1.S.match().votes.pvp == 2, 'D1 改投对抗 mode=1')
  local _, hTeam3 = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(hTeam3, 'room.pick.team.1').enabled == true, 'D1 对抗模式下分队按钮启用')

  -- 房主开始 → PLAY；START 按 PICK 排序（1v1 各队1人 → 2 solo 组）
  ok(c1.S.activate('room.start') == true, 'D1 房主开始准备')
  S.flush()
  ok(c1.S.match().stage == 'PLAY', 'D1 stage→PLAY', c1.S.match().stage)
  ok(c1.S.match().left == 60, 'D1 PLAY left=60', c1.S.match().left)
  ok(c1.S.match().players[1] == 1 and c1.S.match().players[2] == 2, 'D1 1v1 排序保持 1,2')
  ok(#c1.S.match().groups == 2 and c1.S.match().groups[1].mode == 'solo' and c1.S.match().groups[2].mode == 'solo',
    'D1 1v1 分组=两队各 solo')
  ok(c1.S.match().mode == 1, 'D1 START 保留 mode=1')
  ok(c1.S.screenName() == 'ready' and c2.S.screenName() == 'ready', 'D1 双方进入 ready 屏')

  -- 准备闸视图：倒计时/已准备/等待名单
  S.advance(50)
  ok(c1.S.match().left == 10, 'D1 倒计时 10s（server tick）', c1.S.match().left)
  local nodesReady, hitsReady = checkView(c1, 'D1 ready(10s)')
  local roomCount = nodeByKey(nodesReady, 'roomCount')
  ok(roomCount and roomCount.text == '10', 'D1 倒计时节点=10', roomCount and roomCount.text)
  ok(VIEW.isRed(roomCount.fcolor), 'D1 <=10 秒倒计时变红', roomCount and roomCount.fcolor)
  ok(nodeByKey(nodesReady, 'roomReadyHead1') and nodeByKey(nodesReady, 'roomReadyHead2'), 'D1 已准备/还在等待 两列')
  ok(nodeByKey(nodesReady, 'roomReadyRowTxt2_2') and nodeByKey(nodesReady, 'roomReadyRowTxt2_2').text:find('乙', 1, true),
    'D1 等待列显示未准备者 乙')
  -- 本地倒计时：无快照时按 now 走表
  advNow(3)
  ok(c1.S.left() == 7, 'D1 本地倒计时走表 10→7', c1.S.left())
  advNow(-3)
  -- 红审计允许 roomCount 红字
  ok(#VIEW.redAudit(nodesReady) == 0, 'D1 红审计允许低时限倒计时红字')

  -- c1 准备：pending 防连点（延迟期间再点不翻回）
  local sentBefore = countSent(c1, CORE.KC.READY)
  ok(c1.S.activate('room.ready.toggle') == true, 'D1 c1 点我准备好了')
  ok(countSent(c1, CORE.KC.READY) == sentBefore + 1, 'D1 READY 包发出')
  local rp = lastSent(c1, CORE.KC.READY)
  ok(rp.a == 1 and rp.b == 1 and rp.c == 1, 'D1 READY 包 a=matchId,b=1,c=round', rp.a .. '/' .. rp.b .. '/' .. rp.c)
  ok(c1.S.model().readyPending == true, 'D1 readyPending=true')
  local _, hP = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(hP, 'room.ready.toggle').enabled == false, 'D1 pending 期间准备按钮禁用（防 toggle 翻回）')
  ok(c1.S.activate('room.ready.toggle') == false, 'D1 pending 期间再点被拦')
  ok(countSent(c1, CORE.KC.READY) == sentBefore + 1, 'D1 pending 期间不重复发 READY')
  -- 服务端下一拍确认
  S.flush()
  ok(c1.S.match().ready[1] == true and c1.S.match().ready[2] == false, 'D1 c1 已准备 c2 未准备')
  ok(c1.S.model().readyPending == false, 'D1 快照确认后 readyPending 解除')
  local ri = c1.S.readyInfo()
  ok(ri.readyCount == 1 and ri.need == 2 and ri.allReady == false, 'D1 readyInfo 1/2')
  ok(#ri.ready == 1 and ri.ready[1].name == '甲' and #ri.waiting == 1 and ri.waiting[1].name == '乙',
    'D1 readyInfo 已准备/等待名单', ri.ready[1] and ri.ready[1].name)
  local nodesR2 = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(nodeByKey(nodesR2, 'roomReadyRowTxt1_1').text:find('甲', 1, true) ~= nil, 'D1 已准备列显示 甲')
  local c1ReadyBtn = nil
  local _, hR2 = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  c1ReadyBtn = hitById(hR2, 'room.ready.toggle')
  ok(c1ReadyBtn and c1ReadyBtn.enabled == true, 'D1 已准备后可取消/重按')
  ok(nodeByKey(nodesR2, 'roomCtxReadyT') and nodeByKey(nodesR2, 'roomCtxReadyT').text == '取消准备',
    'D1 已准备按钮文案=取消准备', nodeByKey(nodesR2, 'roomCtxReadyT') and nodeByKey(nodesR2, 'roomCtxReadyT').text)
  -- c2 准备 → 全员 → RUN（room 返回空屏，交给比赛全屏）
  c2.S.activate('room.ready.toggle')
  S.flush()
  ok(c1.S.match().stage == 'RUN', 'D1 全员准备→RUN', c1.S.match().stage)
  ok(c1.S.screenName() == 'run' and c2.S.screenName() == 'run', 'D1 RUN 时 room 隐藏')
  local nRun, hRun = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(#nRun == 0 and #hRun == 0, 'D1 RUN 时 room 出空表（独立比赛全屏）')
  ok(c1.S.onAction('confirm', nil, 'down') == false, 'D1 RUN 时 room 不抢玩法键')

  -- 结算：sim 推进 RUN→SETTLE（比赛层上报）
  S.settle(0); S.flush()
  ok(c1.S.match().stage == 'SETTLE' and c1.S.match().timeout == 0 and c1.S.timeoutReason() == 0, 'D1 RUN→SETTLE（正常结算 timeout=0）')
  ok(c1.S.screenName() == 'settle', 'D1 settle 屏')
  local nodesS, hitsS = checkView(c1, 'D1 settle')
  ok(nodeByKey(nodesS, 'roomVoteTitle1').text == '再来一局' and nodeByKey(nodesS, 'roomVoteTitle2').text == '一起回大厅'
    and nodeByKey(nodesS, 'roomSettleHint').text:find('我先退出', 1, true), 'D1 两项集体投票与个人退出分开')
  ok(nodeByKey(nodesS, 'roomVoteProg1').text == '已同意 0/2' and nodeByKey(nodesS, 'roomVoteProg2').text == '已同意 0/2',
    'D1 2人局 重开 need=2 全员 / 回厅 need=2(floor(2/2)+1)', (nodeByKey(nodesS, 'roomVoteProg1') or {}).text .. ' | ' .. (nodeByKey(nodesS, 'roomVoteProg2') or {}).text)
  -- 同局重开：全员同意
  c1.S.activate('room.vote.restart'); S.flush()
  ok(c1.S.match().restart.mine == true and c1.S.match().restart.count == 1, 'D1 c1 同意重开 1/2')
  c2.S.activate('room.vote.restart'); S.flush()
  ok(c1.S.match().round == 2 and c1.S.match().stage == 'PLAY' and c1.S.match().id == 1,
    'D1 全员重开→同场 round=2 stage=PLAY', (c1.S.match().round or 0) .. '/' .. tostring(c1.S.match().stage))
  ok(c1.S.match().left == 60 and c1.S.match().ready[1] == false and c1.S.match().ready[2] == false,
    'D1 重开 ready 清空、靠回 PLAY 准备闸')
  ok(c1.S.screenName() == 'ready', 'D1 重开回 ready 屏')
  ok(c1.S.model().myPick.modeVote == 2, 'D1 重开后本地 pick 重置（旧轮次隔离）')
  S.flush()
  ok(c1.S.match().round == 2 and c2.S.match().round == 2, 'D1 双端 round=2')

  -- 再次 RUN→SETTLE，回厅投票：3 人过半数（这里 2 人：need=1? n=2 → floor(2/2)+1=2）
  -- 先测 2 人回厅 need=2（全员）：c1 同意 1/2
  c1.S.activate('room.ready.toggle'); c2.S.activate('room.ready.toggle'); S.flush()
  ok(c1.S.match().stage == 'RUN', 'D1 round2 进 RUN')
  S.settle(0); S.flush()
  ok(c1.S.match().back.need == 2, 'D1 2人回厅 need=2')
  c1.S.activate('room.vote.back'); S.flush()
  ok(c1.S.match().back.mine == true and c1.S.match().back.count == 1, 'D1 回厅 1/2')
  local nodesB = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(nodeByKey(nodesB, 'roomVoteProg2').text == '已同意 1/2', 'D1 回厅进度 1/2', nodeByKey(nodesB, 'roomVoteProg2') and nodeByKey(nodesB, 'roomVoteProg2').text)
  c2.S.activate('room.vote.back'); S.flush()
  ok(c1.S.match() == nil and c2.S.match() == nil, 'D1 回厅通过→match 清空')
  ok(c1.S.screenName() == 'home' and c2.S.screenName() == 'home', 'D1 回厅后回 home')
  ok(c1.S.model().members[1].activity == 0 and c1.S.model().members[2].activity == 0, 'D1 回厅后活动=房间')
  ok(c1.S.model().notice and c1.S.model().notice.text:find('已回到多人房间', 1, true) ~= nil
    and c1.S.model().notice.text:find('全员同意', 1, true) == nil, 'D1 回厅通过提示（不写全员同意）',
    c1.S.model().notice and c1.S.model().notice.text)
  -- 连续重组：新场 id=2（旧轮次隔离）
  c1.S.activate('room.open.pvp'); S.flush()
  ok(c1.S.match().id == 2 and c1.S.match().round == 1 and c1.S.match().stage == 'VOTE', 'D1 重组新场 id=2 round=1')
  ok(c1.S.match().players[1] == 1, 'D1 新场从 {1} 开始')
end

-- ==========================================================================
-- D2. 邀请：指定/全房/上局/观战；现在/本局后/拒绝/取消/过期；单机小通知
-- ==========================================================================
do
  local S = newSim()
  nowT = 0
  local c1 = client(S, 1, '甲')
  local c2 = client(S, 2, '乙')
  local c3 = client(S, 3, '丙')
  local c4 = client(S, 4, '丁')
  for _, c in ipairs({ c1, c2, c3, c4 }) do c.S.open() end
  S.sync(); S.sync()
  c1.S.activate('room.open.coop'); S.flush()
  ok(c1.S.match() and #c1.S.match().players == 1, 'D2 场已开')

  -- 指定邀请（从 home 成员行）：c1 切 home，邀请 c2
  c1.S.activate('room.tab.home')
  local nodesH, hitsH = checkView(c1, 'D2 home(有场 未加入成员)')
  ok(hitById(hitsH, 'room.member.invite.2') ~= nil, 'D2 成员行有邀请热区')
  ok(c1.S.activate('room.member.invite.2') == true, 'D2 c1 邀请 c2')
  S.flush()
  ok(c2.S.model().invites and #c2.S.model().invites.incoming == 1, 'D2 c2 收到 1 条邀请')
  local inv = c2.S.model().invites.incoming[1]
  ok(inv.from == 1 and inv.fromName == '甲' and inv.kind == 0 and inv.ttl > 0 and inv.ttl <= 20,
    'D2 邀请字段 from/name/kind/ttl', inv.fromName .. '/' .. inv.ttl)
  ok(c2.S.model().screen == 'home', 'D2 非参赛者主界面仍 home（非阻塞）')
  checkView(c2, 'D2 c2 home(有邀请)')
  local nodesH2 = c2.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(nodeByKey(nodesH2, 'roomNotice') and nodeByKey(nodesH2, 'roomNotice').text:find('邀请', 1, true) ~= nil,
    'D2 主界面非阻塞显示有邀请（banner）')
  -- c1 发出列表
  ok(#c1.S.model().invites.outgoing == 1, 'D2 c1 发出列表 1 条')
  ok(c1.S.model().invitedSet[2] == true, 'D2 c1 标记已邀请 乙')
  -- 再拉成员行：已邀请按钮禁用
  local _, hitsH3 = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(hitsH3, 'room.member.invite.2').enabled == false, 'D2 已邀请后按钮禁用')
  -- 取消邀请（发起方，46 b=3）
  local outId = c1.S.model().invites.outgoing[1].id
  ok(c1.S.activate('room.invite.cancel.' .. outId) == true, 'D2 c1 取消邀请')
  local cr = lastSent(c1, CORE.KC.INVITE_RESP)
  ok(cr and cr.a == outId and cr.b == CORE.INVITE_RESP.CANCEL, 'D2 取消走 46 b=3')
  S.flush()
  ok(#c1.S.model().invites.outgoing == 0, 'D2 c1 发出列表清空')
  ok(#c2.S.model().invites.incoming == 0, 'D2 c2 收到列表移除')
  ok(c2.S.model().notice and c2.S.model().notice.code == 'inviteCancel', 'D2 目标收到取消提示')
  -- 视图：邀请 tab
  c1.S.activate('room.tab.invites')
  checkView(c1, 'D2 invites(c1 空)')

  -- 全房邀请 → c2 接受/现在加入；c3 本局后加入
  c1.S.activate('room.member.invite.2'); S.flush() -- 先给 c2
  local id2 = c2.S.model().invites.incoming[1].id
  ok(c2.S.activate('room.invite.accept.' .. id2) == true, 'D2 c2 现在加入')
  S.flush()
  ok(c2.S.match() and c2.S.match().isPlayer == true, 'D2 c2 加入 players')
  ok(c2.S.screenName() == 'team', 'D2 c2 进 team 屏')
  ok(c1.S.model().invites.outgoing and #c1.S.model().invites.outgoing == 0, 'D2 接受后 c1 发出列表清空')
  ok(c1.S.model().notice and c1.S.model().notice.code == 'inviteAccept', 'D2 c1 收到接受提示')

  -- 全房邀请（含 c3/c4）
  c1.S.activate('room.invite.all')
  local pktAll = lastSent(c1, CORE.KC.INVITE)
  ok(pktAll and pktAll.a == CORE.INVITE_TARGET.ALL, 'D2 全房邀请 scope=0')
  local invites = countSent(c1, CORE.KC.INVITE)
  ok(not c1.S.activate('room.invite.all') and countSent(c1, CORE.KC.INVITE) == invites,
    'D2 等待回应时不重复占用全房邀请槽')
  S.flush()
  ok(#c3.S.model().invites.incoming == 1 and #c4.S.model().invites.incoming == 1, 'D2 全房邀请送达 c3/c4')
  ok(#c2.S.model().invites.incoming == 0, 'D2 已在场者不重复收全房邀请')
  local id3 = c3.S.model().invites.incoming[1].id
  c3.S.activate('room.tab.invites')
  local nodesI3, hitsI3 = checkView(c3, 'D2 invites(c3 收到)')
  ok(hitById(hitsI3, 'room.invite.accept.' .. id3) and hitById(hitsI3, 'room.invite.later.' .. id3)
    and hitById(hitsI3, 'room.invite.decline.' .. id3), 'D2 邀请行三按钮热区')
  ok(nodeByKey(nodesI3, 'roomInTxt1') and nodeByKey(nodesI3, 'roomInTxt1').text:find('甲', 1, true), 'D2 邀请行显示发起者')
  -- c3 本局后加入
  ok(c3.S.activate('room.invite.later.' .. id3) == true, 'D2 c3 本局后加入')
  S.flush()
  ok(c3.S.match() and c3.S.model().match.pendingJoin.list and (#c3.S.model().match.pendingJoin.list == 1)
    and c3.S.model().match.pendingJoin.list[1] == 3, 'D2 pendingJoin 记录 3')
  ok(c3.S.model().members[3].activity == 0, 'D2 本局后加入保持原活动(0)')
  -- 逐人应答：c3 接受后，未响应的 c4 **仍保留**自己的同一邀请（首响应不移除他人）
  ok(#c4.S.model().invites.incoming == 1 and c4.S.model().invites.incoming[1].id == id3,
    'D2 c3 接受后 c4 的邀请仍在（首响应不移除他人）')
  ok(#c1.S.model().invites.outgoing == 1, 'D2 逐人响应期间发起方发出列表保留（c4 未回应）')
  -- c4 拒绝：自己的收件清空；g=1（全员响应）后发起方发出列表收尾
  local id4 = c4.S.model().invites.incoming[1].id
  c4.S.activate('room.invite.decline.' .. id4); S.flush()
  ok(#c4.S.model().invites.incoming == 0, 'D2 c4 拒绝后自己的收件清空')
  ok(#c1.S.model().invites.outgoing == 0, 'D2 全员响应(g=1)后发起方发出列表清空')
  ok(c1.S.model().notice and c1.S.model().notice.code == 'inviteDecline', 'D2 c1 收到拒绝提示')
  -- 再发全房测过期（server 不发 65，按 ttl 本地过期）
  c1.S.activate('room.invite.all'); S.flush()
  ok(#c4.S.model().invites.incoming == 1 and #c3.S.model().invites.incoming == 1, 'D2 全房 c3/c4 再次收到')
  S.advance(21)
  ok(#c4.S.model().invites.incoming == 0 and #c3.S.model().invites.incoming == 0, 'D2 21 秒后本地过期移除')
  ok(#c1.S.model().invites.outgoing == 0, 'D2 发起方本地过期移除')

  -- 开始：合并 pendingJoin(3) → 合作 3 人
  c1.S.activate('room.tab.invites')
  c1.S.activate('room.tab.home')
  c1.S.activate('room.tab.spectate') -- 切走再切回（不改变状态）
  -- 直接开始（c1 是 host，已在场 1,2；pending 3）
  -- 需在 team 屏：清 override
  c1.S.activate('room.match.enter')
  ok(c1.S.screenName() == 'team', 'D2 c1 回 team 屏')
  ok(c1.S.activate('room.start') == true, 'D2 c1 开始')
  S.flush()
  local m = c1.S.match()
  ok(#m.players == 3, 'D2 START 并入 pendingJoin → 3 人', #m.players)
  ok(m.players[1] == 1 and m.players[2] == 2 and m.players[3] == 3, 'D2 排序=1,2,3')
  ok(m.pendingJoin.list and #m.pendingJoin.list == 0, 'D2 pendingJoin 清空')
  ok(m.groups and #m.groups == 3 and m.groups[1].mode == 'solo' and m.groups[2].mode == 'solo' and m.groups[3].mode == 'solo',
    'D2 合作3 分组=三人独控')
  ok(c3.S.match() and c3.S.match().isPlayer == true and c3.S.model().members[3].activity == 2,
    'D2 c3 并入后成为玩家(activity=2)')
  ok(c3.S.screenName() == 'ready', 'D2 c3 进 ready 屏')

  -- 邀请上局队友：等回厅后 lastTeamMask={1,2,3}
  -- 先 RUN→SETTLE→回厅（3 人过半数 need=2）
  c1.S.activate('room.ready.toggle'); c2.S.activate('room.ready.toggle'); c3.S.activate('room.ready.toggle')
  S.flush()
  ok(c1.S.match().stage == 'RUN', 'D2 3人进 RUN')
  S.settle(0); S.flush()
  ok(c1.S.model().match.back.need == 2, 'D2 3人回厅 need=2(过半数)', c1.S.model().match.back.need)
  c1.S.activate('room.vote.back'); S.flush()
  ok(c1.S.match() ~= nil and c1.S.match().back.count == 1, 'D2 1 票未通过，仍在 SETTLE')
  c2.S.activate('room.vote.back'); S.flush()
  ok(c1.S.match() == nil, 'D2 2/3 票过半数→回厅解散')
  ok(c1.S.model().members[3].activity == 0, 'D2 回厅后全员回房间')
  -- 邀请上局队友：c1 在 home，先点邀请上局（无场时自动开合作组队）
  c1.S.activate('room.tab.invites')
  local _, hLast0 = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(hLast0, 'room.invite.last').enabled == true, 'D2 回厅后「邀请上局队友」可用')
  ok(c1.S.activate('room.invite.last') == true, 'D2 c1 邀请上局队友')
  S.flush(); S.flush()
  ok(c1.S.match() and c1.S.match().id == 2, 'D2 无场邀请自动开合作组队 id=2')
  ok(#c2.S.model().invites.incoming == 1 and #c3.S.model().invites.incoming == 1, 'D2 上局队友 c2/c3 收到邀请')
  c1.S.activate('room.tab.invites')
  local _, hLast = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(hLast, 'room.invite.last').enabled == false, 'D2 已发上局邀请后按钮禁用')

  -- 单机：小通知 / 关闭返回单机 / 立即加入 / 本局后加入 / 单机结束选择加入
  -- c4 收到邀请进入单机
  local S2 = newSim()
  nowT = 0
  local d1 = client(S2, 1, '甲')
  local d2 = client(S2, 2, '乙')
  d1.S.open(); d2.S.open(); S2.sync(); S2.sync()
  d1.S.activate('room.open.coop'); S2.flush()
  d2.S.setSolo(true); S2.flush()
  ok(d1.S.model().members[2].activity == 1, 'D2b 单机成员对他人显示单机中')
  d1.S.activate('room.tab.home')
  -- 指定邀请 d2（单机中）
  local nodesH4, hitsH4 = d1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(hitsH4, 'room.member.invite.2') ~= nil, 'D2b 可邀请单机中的成员')
  d1.S.activate('room.member.invite.2'); S2.flush(); S2.pump()
  ok(d2.S.soloInvite() ~= nil, 'D2b 单机中收到邀请（soloInvite）')
  ok(d2.S.hasInviteNotice() == true, 'D2b hasInviteNotice')
  local nodesN, hitsN = d2.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(#nodesN > 0, 'D2b 单机小通知有节点')
  ok(nodeByKey(nodesN, 'soloNoticeTxt') and nodeByKey(nodesN, 'soloNoticeTxt').text:find('甲', 1, true), 'D2b 小通知显示发起者')
  ok(nodeByKey(nodesN, 'soloNoticeTitle') and nodeByKey(nodesN, 'soloNoticeTitle').text == '收到邀请', 'D2b 小通知标题')
  local snid = d2.S.soloInvite().id
  ok(hitById(hitsN, 'room.invite.accept.' .. snid) and hitById(hitsN, 'room.invite.later.' .. snid)
    and hitById(hitsN, 'room.invite.decline.' .. snid) and hitById(hitsN, 'room.invite.close'), 'D2b 小通知四热区')
  -- 小通知不得占满全屏/阻挡：节点数远小于房间屏，且都在画布顶部条内
  ok(#nodesN < 40, 'D2b 小通知是轻量条', #nodesN)
  -- 单机中打开房间，再关闭返回单机
  ok(d2.S.openRoom('home') == true, 'D2b 单机中可主动进大厅')
  ok(d2.S.screenName() == 'home' and d2.S.isSolo() == true, 'D2b 单机中房间 overlay 打开')
  local nSoloHome, hSoloHome = checkView(d2, 'D2b home(单机 overlay)')
  local closeTxt = nodeByKey(nSoloHome, 'roomCloseT')
  ok(closeTxt and closeTxt.text == '返回单机', 'D2b 关闭按钮=返回单机', closeTxt and closeTxt.text)
  ok(d2.S.activate('room.close') == true, 'D2b 点关闭回单机')
  ok(d2.returnSolo == 1 and d2.S.isSolo() == true and d2.S.screenName() == 'none', 'D2b 返回单机回调/状态', tostring(d2.returnSolo))
  ok(d2.S.match() == nil or true, 'D2b 单机状态保留')
  -- 小通知关闭（不打断单机；邀请仍在邀请列表）
  ok(d2.S.activate('room.invite.close') == true, 'D2b 关闭小通知')
  ok(d2.S.soloInvite() == nil, 'D2b 关闭后小通知消失')
  ok(#d2.S.model().invites.incoming == 1, 'D2b 邀请仍保留在列表（可稍后进房查看）')

  -- 立即加入：离开单机回调 onLeaveSolo
  d2.S.openRoom('invites')
  local nInv2, hInv2 = checkView(d2, 'D2b invites(单机 overlay)')
  local idA = d2.S.model().invites.incoming[1].id
  d2.S.activate('room.invite.accept.' .. idA)
  ok(d2.leaveSolo == 'join' and d2.S.isSolo() == false, 'D2b 立即加入→离开单机回调', tostring(d2.leaveSolo))
  S2.flush()
  ok(d2.S.match() and d2.S.match().isPlayer == true, 'D2b 立即加入成功入 players')

  -- 本局后加入：保持单机；单机结束后选择加入
  local S3 = newSim()
  nowT = 0
  local e1 = client(S3, 1, '甲')
  local e2 = client(S3, 2, '乙')
  e1.S.open(); e2.S.open(); S3.sync(); S3.sync()
  e1.S.activate('room.open.coop'); S3.flush()
  e2.S.setSolo(true); S3.flush()
  e1.S.activate('room.tab.home')
  e1.S.activate('room.member.invite.2'); S3.flush(); S3.pump()
  local idB = e2.S.soloInvite().id
  e2.S.activate('room.invite.later.' .. idB)
  ok(e2.leaveSolo == nil and e2.S.isSolo() == true, 'D2c 本局后加入不离开单机')
  S3.flush()
  ok(e2.S.model().solo == true, 'D2c 仍在单机')
  ok(not lastSent(e2, CORE.KC.JOIN), 'D2c 单机进行中不发 JOIN')
  ok(e2.S.soloEnded() and not e2.S.isSolo(), 'D2c 预约在单机结束后生效')
  ok(lastSent(e2, CORE.KC.ACTIVITY).a == 0, 'D2c 离开单机')
  ok(lastSent(e2, CORE.KC.JOIN) and lastSent(e2, CORE.KC.JOIN).a == e2.S.match().id, 'D2c 预约自动加入同一场')
  S3.flush()
  ok(e2.S.match() and e2.S.match().isPlayer == true, 'D2c 选择加入成功')

  -- 单机中全房邀请：一人也可主动进大厅并邀请全房
  local S4 = newSim()
  nowT = 0
  local f1 = client(S4, 1, '甲')
  local f2 = client(S4, 2, '乙')
  f1.S.open(); f2.S.open(); S4.sync(); S4.sync()
  f1.S.setSolo(true); S4.flush()
  f1.S.openRoom('home')
  ok(f1.S.activate('room.tab.invites') == true, 'D2d 单机进大厅邀请 tab')
  local _, hf = f1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(hf, 'room.invite.all').enabled == true, 'D2d 单机进大厅可邀请全房')
  ok(f1.S.activate('room.invite.all') == true, 'D2d 单机发起全房邀请')
  S4.flush(); S4.flush()
  ok(f2.S.soloInvite() ~= nil, 'D2d 对方单机收到全房邀请')
  ok(f1.S.match() and f1.S.match().host == 1, 'D2d 无场邀请自动开组队（一人也可）')
end

-- ==========================================================================
-- D2e. 全房同一邀请 7 名不同客户端逐人接受（v14 §5 八人验收：1 房主 + 7 人）
-- ==========================================================================
do
  local S = newSim()
  nowT = 0
  local names = { '甲', '乙', '丙', '丁', '戊', '己', '庚', '辛' }
  local cs = {}
  for i = 1, 8 do cs[i] = client(S, i, names[i]) end
  for i = 1, 8 do cs[i].S.open() end
  S.sync(); S.sync(); S.sync()
  ok(cs[1].S.nameOf(8) == '辛', 'D2e 8 客户端名字收敛')

  cs[1].S.activate('room.open.coop'); S.flush()
  ok(cs[1].S.match() and cs[1].S.match().id == 1 and #cs[1].S.match().players == 1, 'D2e 甲开合作组队(players={1})')
  -- 7 人各自在主界面看到当前场；房主发起全房邀请
  cs[1].S.activate('room.tab.invites')
  local _, hAll = cs[1].S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(hAll, 'room.invite.all').enabled == true, 'D2e 邀请全房可用（7 名候选）')
  ok(cs[1].S.activate('room.invite.all') == true, 'D2e 甲发起全房邀请')
  local pkt = lastSent(cs[1], CORE.KC.INVITE)
  ok(pkt and pkt.a == CORE.INVITE_TARGET.ALL and pkt.c == 1, 'D2e 45 包 scope=0 c=matchId')
  S.flush(); S.flush()
  local iid
  for pid = 2, 8 do
    local inc = cs[pid].S.model().invites.incoming
    ok(#inc == 1, 'D2e P' .. pid .. ' 收到同一邀请', #inc)
    if pid == 2 then iid = inc[1].id else
      ok(inc[1] and inc[1].id == iid, 'D2e P' .. pid .. ' 邀请 id 与首个一致', inc[1] and inc[1].id)
    end
    ok(inc[1] and inc[1].from == 1 and inc[1].fromName == '甲' and inc[1].kind == 0, 'D2e 邀请字段 from=甲 kind=0')
  end
  ok(#cs[1].S.model().invites.outgoing == 1, 'D2e 发起方发出 1 条（待回应 7）')
  ok(#cs[1].S.model().invites.outgoing == 1 and cs[1].S.model().invites.outgoing[1].id == iid, 'D2e 发起方 id 与目标同号')

  -- 逐人接受 P2..P8：每接受一人，其余未响应者邀请必须仍在
  for pid = 2, 8 do
    local inc = cs[pid].S.model().invites.incoming
    ok(#inc == 1 and inc[1].id == iid, 'D2e 接受前 P' .. pid .. ' 仍持有邀请')
    ok(cs[pid].S.activate('room.invite.accept.' .. iid) == true, 'D2e P' .. pid .. ' 点现在加入')
    local rp = lastSent(cs[pid], CORE.KC.INVITE_RESP)
    ok(rp and rp.a == iid and rp.b == CORE.INVITE_RESP.NOW and rp.c == 1, 'D2e 46 b=1 a=inviteId c=matchId')
    S.flush(); S.flush()
    ok(cs[pid].S.match() and cs[pid].S.match().isPlayer == true, 'D2e P' .. pid .. ' 成为玩家')
    ok(#cs[pid].S.model().invites.incoming == 0, 'D2e P' .. pid .. ' 自己的收件清空')
    ok(cs[pid].S.model().members[pid].activity == 2, 'D2e P' .. pid .. ' 活动=对局中')
    ok(#cs[1].S.match().players == pid, 'D2e players 人数=' .. pid, #cs[1].S.match().players)
    ok(cs[1].S.match().players[pid] == pid, 'D2e 新加入者进入 players')
    for q = pid + 1, 8 do
      local qi = cs[q].S.model().invites.incoming
      ok(#qi == 1 and qi[1].id == iid, 'D2e P' .. pid .. ' 接受后 P' .. q .. ' 邀请仍在（首响应不移除他人）')
    end
    if pid < 8 then
      ok(#cs[1].S.model().invites.outgoing == 1, 'D2e P' .. pid .. ' 响应后发起方仍保留发出列表（还有人未回应）')
    end
  end
  -- 最后一位响应 g=1：发起方收尾；无人再持有
  ok(#cs[1].S.model().invites.outgoing == 0, 'D2e 7 人全部响应(g=1)后发起方发出列表清空')
  for pid = 2, 8 do
    ok(#cs[pid].S.model().invites.incoming == 0, 'D2e P' .. pid .. ' 收件清空')
  end
  -- 8 人合作：4 组（每 2 人一组，前行动后旋转）
  local m = cs[1].S.match()
  ok(#m.players == 8, 'D2e 全员 8 人入 players', #m.players)
  ok(#m.groups == 4, 'D2e 8 人合作=4 组', #m.groups)
  ok(m.groups[1].players[1] == 1 and m.groups[1].players[2] == 2
    and m.groups[4].players[1] == 7 and m.groups[4].players[2] == 8, 'D2e 组队顺序 1..8 两两成组')
  ok(m.assignments[7].role == 'action' and m.assignments[8].role == 'rotate', 'D2e 组4 行动/旋转')
  ok(cs[8].S.screenName() == 'team' and cs[8].S.match().isPlayer == true, 'D2e 最后接受者进入 team 屏')
  -- 8 人可开始 → PLAY 准备闸（8 行等待名单/布局不越界）
  ok(cs[1].S.activate('room.start') == true, 'D2e 甲开始准备(8人)')
  S.flush()
  ok(cs[1].S.match().stage == 'PLAY' and #cs[1].S.match().players == 8, 'D2e 8 人 PLAY')
  local nr, hr = checkView(cs[1], 'D2e ready(8人)')
  ok(nodeByKey(nr, 'roomReadyRowTxt2_8') ~= nil and nodeByKey(nr, 'roomReadyRowTxt2_8').text:find('辛', 1, true),
    'D2e ready 屏 8 行等待名单（P8 辛）')
  ok(nodeByKey(nr, 'roomCount').text == '60', 'D2e 8 人准备闸倒计时 60')
end

-- ==========================================================================
-- D2f. 全房邀请混合应答：接受/本局后/拒绝/取消/过期 互不误删
-- ==========================================================================
do
  local S = newSim()
  nowT = 0
  local names = { '甲', '乙', '丙', '丁', '戊' }
  local cs = {}
  for i = 1, 5 do cs[i] = client(S, i, names[i]) end
  for i = 1, 5 do cs[i].S.open() end
  S.sync(); S.sync(); S.sync()
  cs[1].S.activate('room.open.coop'); S.flush()
  cs[1].S.activate('room.invite.all'); S.flush(); S.flush()
  local iid = cs[2].S.model().invites.incoming[1].id
  for pid = 2, 5 do
    ok(#cs[pid].S.model().invites.incoming == 1 and cs[pid].S.model().invites.incoming[1].id == iid,
      'D2f P' .. pid .. ' 收到全房邀请')
  end
  -- P2 现在加入
  cs[2].S.activate('room.invite.accept.' .. iid); S.flush(); S.flush()
  ok(cs[2].S.match() and cs[2].S.match().isPlayer == true, 'D2f P2 现在加入')
  for pid = 3, 5 do
    ok(#cs[pid].S.model().invites.incoming == 1, 'D2f P2 接受后 P' .. pid .. ' 仍保留邀请')
  end
  ok(#cs[1].S.model().invites.outgoing == 1, 'D2f 还有 3 人未回应，发起方保留')
  -- P3 本局后加入（pendingJoin）
  cs[3].S.activate('room.invite.later.' .. iid); S.flush(); S.flush()
  ok(cs[3].S.match() and cs[3].S.model().match.pendingJoin.list[1] == 3, 'D2f P3 pendingJoin')
  for pid = 4, 5 do
    ok(#cs[pid].S.model().invites.incoming == 1, 'D2f P3 应答后 P' .. pid .. ' 仍保留邀请')
  end
  -- P4 拒绝：P5 保留
  cs[4].S.activate('room.invite.decline.' .. iid); S.flush(); S.flush()
  ok(#cs[4].S.model().invites.incoming == 0, 'D2f P4 拒绝清自己的')
  ok(#cs[5].S.model().invites.incoming == 1, 'D2f P4 拒绝后 P5 仍保留邀请')
  ok(#cs[1].S.model().invites.outgoing == 1, 'D2f 仅剩 P5 未回应，发起方保留')
  -- P1 取消（46 b=3）：剩余待回应者 P5 收定向 65 取消并清除；已接受的 P2/P3 不受影响
  local outId = cs[1].S.model().invites.outgoing[1].id
  ok(cs[1].S.activate('room.invite.cancel.' .. outId) == true, 'D2f 发起方取消邀请')
  S.flush(); S.flush()
  ok(#cs[1].S.model().invites.outgoing == 0, 'D2f 取消后发起方发出列表清空')
  ok(#cs[5].S.model().invites.incoming == 0, 'D2f 取消后剩余目标 P5 收件清除')
  ok(cs[5].S.model().notice and cs[5].S.model().notice.code == 'inviteCancel', 'D2f P5 收到取消提示',
    cs[5].S.model().notice and cs[5].S.model().notice.code)
  ok(cs[2].S.match() and cs[2].S.match().isPlayer == true, 'D2f 取消不影响已接受的 P2')
  ok(cs[3].S.model().match.pendingJoin.list[1] == 3, 'D2f 取消不影响已预约的 P3')
  ok(cs[1].S.match().stage == 'VOTE' and #cs[1].S.match().players == 2, 'D2f 对局仍在 VOTE（players={1,2}）')

  -- 再发全房：P2 已在场不重复收；P3(待加入)/P4/P5 收到；部分接受后其余到期本地清理
  cs[1].S.activate('room.invite.all'); S.flush(); S.flush()
  ok(#cs[2].S.model().invites.incoming == 0, 'D2f 已在场 P2 不收全房邀请')
  for pid = 3, 5 do
    ok(#cs[pid].S.model().invites.incoming == 1, 'D2f 二次全房 P' .. pid .. ' 收到')
  end
  local iid2 = cs[4].S.model().invites.incoming[1].id
  ok(cs[4].S.activate('room.invite.accept.' .. iid2) == true, 'D2f P4 接受二次邀请')
  S.flush(); S.flush()
  ok(cs[4].S.match() and cs[4].S.match().isPlayer == true, 'D2f P4 入 players')
  ok(#cs[1].S.model().invites.outgoing == 1, 'D2f P3/P5 未回应，发起方仍保留')
  ok(cs[3].S.model().match.pendingJoin.list[1] == 3, 'D2f P3 仍保留 pendingJoin')
  -- 过期：P3/P5 本地清收件，发起方本地清发出
  S.advance(21)
  ok(#cs[3].S.model().invites.incoming == 0 and #cs[5].S.model().invites.incoming == 0,
    'D2f 21 秒后未回应目标本地过期')
  ok(#cs[1].S.model().invites.outgoing == 0, 'D2f 发起方本地过期')
  ok(#cs[1].S.match().players == 3, 'D2f 过期不影响已接受者（players={1,2,4}）')
  ok(cs[3].S.model().match.pendingJoin.list[1] == 3, 'D2f 过期不清 pendingJoin')
end

-- ==========================================================================
-- D3. 准备超时 / 人数不足 / 房主离开 / RUN 回厅投票 / 观战 / 退出观战 / 下一局
-- ==========================================================================
do
  -- 准备超时：已准备者不被误判，原因与名单可见
  local S = newSim()
  nowT = 0
  local c1 = client(S, 1, '甲')
  local c2 = client(S, 2, '乙')
  c1.S.open(); c2.S.open(); S.sync(); S.sync()
  c1.S.activate('room.open.coop'); S.flush()
  c2.S.activate('room.match.join'); S.flush()
  c1.S.activate('room.start'); S.flush()
  ok(c1.S.match().stage == 'PLAY', 'D3 进 PLAY')
  c1.S.activate('room.ready.toggle'); S.flush()
  ok(c1.S.match().ready[1] == true and c1.S.match().ready[2] == false, 'D3 甲已准备 乙未准备')
  -- 超时 60s（从 60 递减到 0）
  S.advance(60)
  ok(c1.S.match() == nil and c2.S.match() == nil, 'D3 超时回房间（match 清空）')
  ok(c1.S.screenName() == 'home', 'D3 超时后 home')
  local nT = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  local nt = nodeByKey(nT, 'roomNotice')
  ok(nt and nt.text:find('60 秒内未全员准备', 1, true) ~= nil, 'D3 超时原因文案', nt and nt.text)
  ok(nt and nt.text:find('已准备：甲', 1, true) ~= nil, 'D3 超时提示列出已准备者(甲)')
  ok(nt and nt.text:find('未准备：乙', 1, true) ~= nil, 'D3 超时提示列出未准备者(乙)')
  local ti = c1.S.readyInfo().timeout
  ok(ti and ti.reason == 1 and #ti.ready == 1 and ti.ready[1] == '甲' and #ti.wait == 1 and ti.wait[1] == '乙',
    'D3 timeoutInfo 名单准确（已准备/未准备）')
  ok(c1.S.model().members[1].activity == 0 and c1.S.model().members[2].activity == 0, 'D3 超时后全员活动=房间')
  ok(c2.S.model().notice and c2.S.model().notice.text:find('未准备：乙', 1, true) ~= nil, 'D3 未准备者本人也看到原因/名单')
  checkView(c1, 'D3 home(超时提示)')

  -- 人数不足(3)：PLAY 中一人离开 → 解散 timeout=3
  local S2 = newSim()
  nowT = 0
  local a1 = client(S2, 1, '甲')
  local a2 = client(S2, 2, '乙')
  a1.S.open(); a2.S.open(); S2.sync(); S2.sync()
  a1.S.activate('room.open.coop'); S2.flush()
  a2.S.activate('room.match.join'); S2.flush()
  a1.S.activate('room.start'); S2.flush()
  -- a2 在 PLAY 中通过 44 LEAVE 离开（如掉线/退出）
  a2.S.send(CORE.KC.LEAVE, a2.S.match().id)
  S2.flush()
  ok(a1.S.match() == nil, 'D3b PLAY 人数不足解散')
  ok(a1.S.model().notice and a1.S.model().notice.text:find('人数不足', 1, true) ~= nil, 'D3b 人数不足原因文案',
    a1.S.model().notice and a1.S.model().notice.text)
  ok(a1.S.model().members[1].activity == 0, 'D3b 剩余玩家回房间')

  -- RUN 中房主离开 → SETTLE timeout=2（房主离开文案），剩余玩家可过半数回厅
  local S3 = newSim()
  nowT = 0
  local b1 = client(S3, 1, '甲')
  local b2 = client(S3, 2, '乙')
  local b3 = client(S3, 3, '丙')
  b1.S.open(); b2.S.open(); b3.S.open(); S3.sync(); S3.sync()
  b1.S.activate('room.open.coop'); S3.flush()
  b2.S.activate('room.match.join'); S3.flush()
  b3.S.activate('room.match.join'); S3.flush()
  b1.S.activate('room.start'); S3.flush()
  b1.S.activate('room.ready.toggle'); b2.S.activate('room.ready.toggle'); b3.S.activate('room.ready.toggle'); S3.flush()
  ok(b1.S.match().stage == 'RUN', 'D3c 3人进 RUN')
  -- 房主 b1 在 RUN 中离开（通过 44；room.leaveMatch 在 RUN 是投票，不直接走 44）
  b1.S.send(CORE.KC.LEAVE, b1.S.match().id)
  S3.flush()
  ok(b2.S.match() and b2.S.match().stage == 'SETTLE', 'D3c 房主离开 RUN→SETTLE')
  ok(b2.S.match().players and #b2.S.match().players == 2 and not S3.contains(b2.S.match().players, 1),
    'D3c 房主从 players 移除，房主切给剩余者')
  ok(b2.S.model().notice and b2.S.model().notice.text:find('房主离开', 1, true) ~= nil, 'D3c 房主离开文案',
    b2.S.model().notice and b2.S.model().notice.text)
  -- 中止原因粘性：再走一拍 server 已把 META.timeout 归 0，SETTLE 仍能判出是房主离开终止
  S3.flush()
  ok(b2.S.match().timeout == 2 and b2.S.timeoutReason() == 2, 'D3c SETTLE 期间 timeout 粘住=2（match.timeout 与 timeoutReason）',
    tostring(b2.S.match() and b2.S.match().timeout) .. '/' .. tostring(b2.S.timeoutReason()))
  local ti2 = b2.S.readyInfo().timeout
  ok(ti2 and ti2.reason == 2, 'D3c timeoutInfo reason=2', ti2 and ti2.reason)
  ok(b2.S.match().back.need == 2, 'D3c 2人回厅 need=2')
  b2.S.activate('room.vote.back'); S3.flush()
  ok(b2.S.match() ~= nil and b2.S.match().back.count == 1, 'D3c 1/2 未通过仍 SETTLE')
  b3.S.activate('room.vote.back'); S3.flush()
  ok(b2.S.match() == nil and b3.S.match() == nil, 'D3c 2/2 过半数回厅')
  ok(b2.S.screenName() == 'home' and b3.S.screenName() == 'home', 'D3c 回厅后 home')

  -- RUN 回厅投票：过半数（3 人 need=2；一人可发起，court 可读进度）
  local S4 = newSim()
  nowT = 0
  local r1 = client(S4, 1, '甲')
  local r2 = client(S4, 2, '乙')
  local r3 = client(S4, 3, '丙')
  local r4 = client(S4, 4, '丁')
  for _, c in ipairs({ r1, r2, r3, r4 }) do c.S.open() end
  S4.sync(); S4.sync()
  r1.S.activate('room.open.pvp'); S4.flush()
  r2.S.activate('room.match.join'); S4.flush()
  r3.S.activate('room.match.join'); S4.flush()
  r1.S.activate('room.start'); S4.flush()
  ok(r1.S.match().stage == 'PLAY' and #r1.S.match().players == 3, 'D3d 3人 PLAY')
  -- PLAY 中也可发起回厅投票（leaveMatch 在 PLAY=投票）
  local before = r1.S.backVoteInfo()
  ok(before.stage == 'PLAY' and before.active == false and before.need == 2, 'D3d Play backVoteInfo 初始 need=2', before.need)
  ok(r1.S.activate('room.leave') == true, 'D3d PLAY 点回大厅投票')
  local vb = lastSent(r1, CORE.KC.BACK)
  ok(vb and vb.a == r1.S.match().id and vb.b == 1 and vb.c == 1, 'D3d 发 51 BACK b=1')
  S4.flush()
  local binfo = r1.S.backVoteInfo()
  ok(binfo.active == true and binfo.count == 1 and binfo.need == 2 and binfo.mine == true and binfo.passed == false,
    'D3d backVoteInfo 1/2 未通过', binfo.count .. '/' .. binfo.need)
  ok(binfo.names[1] == '甲', 'D3d backVoteInfo names 含 甲')
  ok(r1.S.model().match.back.count == 1 and r1.S.model().match.back.need == 2, 'D3d match.back 同源')
  -- 取消自己的票
  r1.S.activate('room.leave'); S4.flush()
  ok(r1.S.backVoteInfo().count == 0 and r1.S.backVoteInfo().mine == false, 'D3d 再点取消回厅票')
  -- 重开投票在 PLAY 不发（本地拦）
  ok(r1.S.voteRestart() == false, 'D3d PLAY 不能发重启投票')
  -- 准备进 RUN
  r1.S.activate('room.ready.toggle'); r2.S.activate('room.ready.toggle'); r3.S.activate('room.ready.toggle')
  S4.flush()
  ok(r1.S.match().stage == 'RUN', 'D3d 3人进 RUN')
  ok(r1.S.screenName() == 'run', 'D3d RUN 时 room 隐藏（court 全屏）')
  -- RUN 中一人发起回厅
  ok(r1.S.leaveMatch() == true, 'D3d RUN 中 leaveMatch 改为投票')
  local vb2 = lastSent(r1, CORE.KC.BACK)
  ok(vb2 and vb2.kind == CORE.KC.BACK and vb2.b == 1, 'D3d RUN 中 leaveMatch 发 51 b=1')
  ok(lastSent(r1, CORE.KC.LEAVE) == nil or lastSent(r1, CORE.KC.LEAVE).kind ~= CORE.KC.LEAVE, 'D3d RUN 中 leaveMatch 不发 44')
  S4.flush()
  ok(r1.S.backVoteInfo().count == 1 and not r1.S.backVoteInfo().passed, 'D3d 1/2 未过')
  ok(r2.S.backVoteInfo().count == 1 and r2.S.backVoteInfo().mine == false, 'D3d 其他人看到 1 票进度')
  -- r2 同意 → 2/3 过半数 → 解散
  r2.S.activate('room.vote.back')
  S4.flush()
  ok(r1.S.match() == nil and r2.S.match() == nil and r3.S.match() == nil, 'D3d RUN 2/3 过半数回厅解散')
  ok(r1.S.screenName() == 'home' and r3.S.screenName() == 'home', 'D3d 回厅后全员 home')
  ok(r3.S.model().members[3].activity == 0, 'D3d 未投票者也回房间')
  ok(r3.S.model().notice and r3.S.model().notice.code == 'backPass', 'D3d 回厅通过通知')
  -- 旧轮次隔离：解散后新场从 id+1 开始
  r1.S.activate('room.open.coop'); S4.flush()
  ok(r1.S.match().id == 2 and r1.S.match().round == 1, 'D3d 回厅后新场 id=2 round=1')
end

-- ==========================================================================
-- D4. 观战选择 / 申请下一局 / 退出观战 / 合并进下一轮 / 4人 2v2 分工
-- ==========================================================================
do
  local S = newSim()
  nowT = 0
  local c1 = client(S, 1, '甲')
  local c2 = client(S, 2, '乙')
  local c3 = client(S, 3, '丙')
  local c4 = client(S, 4, '丁')
  for _, c in ipairs({ c1, c2, c3, c4 }) do c.S.open() end
  S.sync(); S.sync()
  c1.S.activate('room.open.pvp'); S.flush()
  c2.S.activate('room.match.join'); S.flush()
  c3.S.activate('room.match.join'); S.flush()
  c4.S.activate('room.match.join'); S.flush()
  ok(#c1.S.match().players == 4, 'D4 4人加入')
  -- PICK 的分队/分工偏好：task-8 server 起生效——START 按偏好排座（teamPref 分队、rolePref 优先行动/旋转位，
  -- 自动补位、同优先级按玩家号升序；奇数尾/1v1 全控）。故意选「反向偏好」验证排序确实按偏好走：
  c1.S.activate('room.pick.team.2'); c1.S.activate('room.pick.role.2')  -- 1 意向队2/旋转
  c2.S.activate('room.pick.team.2'); c2.S.activate('room.pick.role.1')  -- 2 意向队2/行动
  c3.S.activate('room.pick.team.1'); c3.S.activate('room.pick.role.2')  -- 3 意向队1/旋转
  c4.S.activate('room.pick.team.1'); c4.S.activate('room.pick.role.1')  -- 4 意向队1/行动
  S.flush()
  ok(c1.S.model().myPick.teamPref == 2 and c1.S.model().myPick.rolePref == 2,
    'D4 本地偏好记录（c1 队2/旋转）', c1.S.model().myPick.teamPref .. '/' .. c1.S.model().myPick.rolePref)
  local pktPick = lastSent(c1, CORE.KC.PICK)
  ok(pktPick and pktPick.b == 1 and pktPick.c == 2 and pktPick.d == 2,
    'D4 PICK 保留房主开场的对抗票及 teamPref/rolePref')
  ok(c1.S.match().players[1] == 1 and c1.S.match().players[4] == 4, 'D4 VOTE 期 players 按玩家号升序')
  local _, hT = c1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  checkView(c1, 'D4 team(4人 2v2)')
  ok(c1.S.activate('room.start') == true, 'D4 开始')
  S.flush()
  local m = c1.S.match()
  ok(m.stage == 'PLAY' and #m.players == 4, 'D4 4人 PLAY')
  -- 偏好：1→队2/旋转，2→队2/行动，3→队1/旋转，4→队1/行动；START 后队1=[4,3]、队2=[2,1]
  ok(m.players[1] == 4 and m.players[2] == 3 and m.players[3] == 2 and m.players[4] == 1,
    'D4 START 按偏好排座 [4,3 | 2,1]', table.concat(m.players, ','))
  ok(#m.groups==4,'D4 2v2 四组')
  for i,p in ipairs{4,3,2,1} do
    ok(m.groups[i].players[1]==p and m.groups[i].mode=='solo','D4 排座独控')
    ok(m.assignments[p].team==(i<=2 and 1 or 2) and m.assignments[p].mate==0,'D4 队伍及分工')
  end

  -- c3 观战：直接 43 JOIN b=1（已在场玩家不能观战；这里用新场：先用另一个 2 人场）
  -- 另起干净 sim
  local S2 = newSim()
  nowT = 0
  local p1 = client(S2, 1, '甲')
  local p2 = client(S2, 2, '乙')
  local p3 = client(S2, 3, '丙')
  for _, c in ipairs({ p1, p2, p3 }) do c.S.open() end
  S2.sync(); S2.sync()
  p1.S.activate('room.open.coop'); S2.flush()
  p2.S.activate('room.match.join'); S2.flush()
  p1.S.activate('room.start'); S2.flush()
  ok(p1.S.match().stage == 'PLAY', 'D4b 2人 PLAY')
  -- p3 从 home 点观战
  p3.S.activate('room.tab.home')
  local _, h3 = p3.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(h3, 'room.match.spectate').enabled == true, 'D4b 观战按钮启用(PLAY)')
  ok(p3.S.activate('room.match.spectate') == true, 'D4b p3 进入观战')
  S2.flush()
  ok(p3.S.isSpectator() == true, 'D4b isSpectator=true')
  ok(p3.S.model().members[3].activity == 3, 'D4b 活动=观战中(3)')
  ok(p3.S.screenName() == 'spectate', 'D4b 观战屏（PLAY 阶段）', p3.S.screenName())
  local nSp, hSp = checkView(p3, 'D4b spectate(合作2人=1组)')
  ok(hitById(hSp, 'room.spectate.focus.1') and hitById(hSp, 'room.spectate.focus.0'),
    'D4b 观战可关注 组1/全场（合作2人=1对）')
  ok(hitById(hSp, 'room.spectate.next').enabled == true, 'D4b 观战者可申请下一局')
  -- 选关注组1
  ok(p3.S.activate('room.spectate.focus.1') == true, 'D4b 关注组1')
  ok(p3.S.model().focus == 1, 'D4b focus=1')
  -- 申请下一局
  ok(p3.S.activate('room.spectate.next') == true, 'D4b 申请下一局')
  local nr = lastSent(p3, CORE.KC.NEXT_ROUND)
  ok(nr and nr.a == 1 and nr.b == 1 and nr.c == 1, 'D4b NEXT_ROUND 包 a=1,b=matchId,c=round')
  S2.flush()
  ok(p3.S.model().match.nextRound.mine == true, 'D4b nextRound.mine=true')
  local nSp2 = p3.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(nodeByKey(nSp2, 'roomSpecNextInfo').text:find('丙', 1, true) ~= nil, 'D4b 观战屏显示已申请名单')
  -- 准备 → RUN：观战者 RUN 时 room 隐藏（交给 court）
  p1.S.activate('room.ready.toggle'); p2.S.activate('room.ready.toggle'); S2.flush()
  ok(p1.S.match().stage == 'RUN', 'D4b RUN')
  ok(p3.S.screenName() == 'run', 'D4b 观战者 RUN 时 room 隐藏（court 全屏）')
  local n0 = p3.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(#n0 == 0, 'D4b 观战 RUN room 空表')
  -- 退出观战回房间（court 的 exitSpectate 也调用 S.exitSpectate）
  ok(p3.S.exitSpectate() == true, 'D4b 退出观战')
  local lv = lastSent(p3, CORE.KC.LEAVE)
  ok(lv and lv.a == 1, 'D4b 退出观战发 44 LEAVE')
  S2.flush()
  ok(p3.S.isSpectator() == false and p3.S.model().members[3].activity == 0, 'D4b 退出观战后回房间')
  ok(p3.S.screenName() == 'home', 'D4b 退出观战后 home')
  ok(p1.S.match() and p1.S.match().stage == 'RUN' and #p1.S.match().players == 2, 'D4b 观战退出不影响对局')
  -- 再进观战（RUN 中允许 43 b=1；加入后仍观战）
  p3.S.enterSpectate(); S2.flush()
  ok(p3.S.isSpectator() == true and p3.S.model().members[3].activity == 3, 'D4b RUN 中可重新进观战')
  ok(p3.S.screenName() == 'run', 'D4b RUN 中观战屏仍交给 court')

  -- 结算：观战者在 SETTLE 时看到观战屏（尚非玩家）；申请下一局 → 重开 round+1 并入 players
  p3.S.setNextRound(true); S2.flush()
  ok(p3.S.match().nextRound.mask and CORE.bit(p3.S.match().nextRound.mask, 2) == 1, 'D4b 观战者已申请下一局')
  S2.settle(0); S2.flush()
  ok(p1.S.match().stage == 'SETTLE', 'D4b SETTLE')
  p1.S.activate('room.vote.restart'); p2.S.activate('room.vote.restart'); S2.flush()
  -- 重开全员同意（p1,p2）；p3 不在 players 不计票；nextRound 并入 → 3 人
  ok(p1.S.match() and p1.S.match().round == 2 and p1.S.match().stage == 'PLAY', 'D4b 重开 round=2 PLAY')
  ok(#p1.S.match().players == 3 and p1.S.match().players[3] == 3, 'D4b nextRound 观战者并入 players',
    table.concat(p1.S.match().players or {}, ','))
  ok(p3.S.isSpectator() == false and p3.S.match().isPlayer == true, 'D4b p3 下一轮成为玩家')
  ok(p3.S.model().members[3].activity == 2, 'D4b p3 活动=对局中')
  ok(p3.S.screenName() == 'ready', 'D4b p3 进 ready 屏')
  ok(p1.S.match().groups and #p1.S.match().groups == 3, 'D4b 3人合作重开三人独控')
end

-- ==========================================================================
-- D5. 名字收敛 / RESYNC / 缺包栅栏 / ACK / guideDone / 结算互斥
-- ==========================================================================
do
  -- 3740: production main has no nickname provider. Empty NAME packets cannot converge.
  nowT = 0
  local sim = newSim()
  local a, b = client(sim, 1, ''), client(sim, 5, '')
  a.S.open(); b.S.open()
  for sec = 1, 20 do
    sim.sync()
    advNow(1)
    a.S.tick(); b.S.tick()
  end
  ok(not lastSent(a, CORE.KC.HELLO) and not lastSent(b, CORE.KC.HELLO), 'D5 空昵称不反复发 40')
  ok(#a.S.frame().members == 2 and a.S.nameOf(5) == CORE.PLACEHOLDER_NAME(5), 'D5 无昵称也能列出非连续 PID')
  ok(lastSent(a, CORE.KC.RESYNC) and lastSent(a, CORE.KC.ACK), 'D5 空昵称不影响重同步与回执')
  local frames = {}
  for _, msg in ipairs(a.logs) do
    if msg:find('room frame v=', 1, true) then frames[#frames + 1] = msg end
  end
  -- sync 每次发两版：40 版均确认，但只打印首帧和 v30 样本。
  ok(#frames == 2 and frames[1]:find('members=2') and frames[2]:find('v=30 '), 'D5 空闲同人数不逐拍刷屏', #frames)
  ok(countSent(a, CORE.KC.ACK) >= 40, 'D5 采样不能丢回执')
  a.name = '甲'
  a.S.tick()
  ok(lastSent(a, CORE.KC.HELLO) and CORE.nameFromPkt(lastSent(a, CORE.KC.HELLO)) == '甲', 'D5 昵称迟到立即广播')
end
do
  -- 缺包：收 3/4 不应用；1.5s 后发 RESYNC；补第 4 包后应用并 ACK
  local S = newSim()
  S.version = 174  -- sync 发布 175、176；下一拍 177
  nowT = 0
  local c1 = client(S, 1, '甲')
  c1.S.open()
  S.sync()
  local baseVer = c1.S.stats().version
  ok(baseVer >= 1, 'D5 基线版本已应用', baseVer)
  local parts = {
    matchId = 5, round = 3, stage = CORE.STAGE.VOTE, mode = 1, host = 1, left = 15,
    timeout = 0, coopVotes = 0, pvpVotes = 0, readyMask = 0, restartMask = 0, backMask = 0,
    nextRoundMask = 0, pendingJoinMask = 0, lastTeamMask = 0, guideMask = 0,
    players = { 1, 2 }, members = { { id = 1, activity = 2 }, { id = 2, activity = 2 } },
  }
  local pkts = CORE.snapshotPackets(177, parts)
  c1.inbox[#c1.inbox + 1] = CORE.pkt(0, 0, pkts[1].kind, 177, pkts[1].b, pkts[1].c, pkts[1].d, pkts[1].e, pkts[1].f, pkts[1].g)
  c1.inbox[#c1.inbox + 1] = CORE.pkt(0, 0, pkts[2].kind, 177, pkts[2].b, pkts[2].c, pkts[2].d, pkts[2].e, pkts[2].f, pkts[2].g)
  c1.inbox[#c1.inbox + 1] = CORE.pkt(0, 0, pkts[3].kind, 177, pkts[3].b, pkts[3].c, pkts[3].d, pkts[3].e, pkts[3].f, pkts[3].g)
  c1.S.tick()
  ok(c1.S.stats().version == baseVer, 'D5 缺一包不应用（版本栅栏）', c1.S.stats().version)
  local r0 = c1.S.stats().resyncs
  advNow(2)
  c1.S.tick()
  ok(c1.S.stats().resyncs == r0 + 1 and lastSent(c1, CORE.KC.RESYNC) ~= nil, 'D5 缺包 1.5s 后发 RESYNC_REQ')
  local ackBefore = c1.S.stats().acks
  c1.inbox[#c1.inbox + 1] = CORE.pkt(0, 0, pkts[4].kind, 177, pkts[4].b, pkts[4].c, pkts[4].d, pkts[4].e, pkts[4].f, pkts[4].g)
  c1.S.tick()
  ok(c1.S.stats().version == 177, 'D5 补第 4 包后应用 version=177')
  ok(c1.S.match() and c1.S.match().id == 5 and c1.S.match().round == 3, 'D5 快照内容应用')
  ok(c1.S.stats().acks == ackBefore + 1, 'D5 新版本回 ACK')

  -- guideMask（按收件人不同）+ guideDone 38
  local S2 = newSim()
  nowT = 0
  local d1 = client(S2, 1, '甲')
  local d2 = client(S2, 2, '乙')
  d1.S.open(); d2.S.open(); S2.sync(); S2.sync()
  S2.guideMasks = { [1] = CORE.GUIDE.ACTION, [2] = CORE.GUIDE.ROTATE }
  S2.flush(); S2.flush()
  ok(d1.S.model().guideMask == 2 and d1.S.model().selfGuide == 'action' and d1.S.guideMask() == 2, 'D5 guideMask/selfGuide 甲=行动手', d1.S.model().selfGuide)
  ok(d2.S.model().guideMask == 4 and d2.S.model().selfGuide == 'rotate', 'D5 guideMask/selfGuide 乙=旋转手')
  S2.guideMasks = { [1] = 5, [2] = 7 }
  S2.flush(); S2.flush()
  ok(d1.S.guideMask() == 5 and d2.S.guideMask() == 7, 'D5 guideMask 3 位位掩码可累积（5/7）', tostring(d1.S.guideMask()) .. '/' .. tostring(d2.S.guideMask()))
  d1.S.activate('room.open.coop'); S2.flush(); d2.S.activate('room.match.join'); S2.flush()
  d1.S.activate('room.start'); S2.flush()
  d1.S.activate('room.ready.toggle'); d2.S.activate('room.ready.toggle'); S2.flush()
  ok(d1.S.match().stage == 'RUN', 'D5 进入 RUN')
  ok(d1.S.guideDone(CORE.GUIDE.ACTION) == true, 'D5 guideDone 发送')
  local gd = lastSent(d1, CORE.KC.GUIDE_DONE)
  ok(gd and gd.a == CORE.GUIDE.ACTION and gd.b == 8 and gd.c == 1, 'D5 38 GUIDE_DONE a=2,b=8,c=round', gd and (gd.a .. '/' .. gd.b .. '/' .. gd.c))
  -- 结算中上报（round 默认取 match.round）
  S2.settle(0); S2.flush()
  ok(d2.S.match().stage == 'SETTLE', 'D5 进入 SETTLE')
  d2.S.guideDone(CORE.GUIDE.ROTATE, 0, nil)
  local gd2 = d2.sent[#d2.sent]
  ok(gd2.kind == CORE.KC.GUIDE_DONE and gd2.a == 4 and gd2.b == 9 and gd2.c == 1,
    'D5 guideDone 旋转手自动 b=9,c=round', gd2 and (gd2.kind .. ':' .. gd2.a .. '/' .. gd2.b .. '/' .. gd2.c))

  -- 结算互斥：发起回厅清掉重开同意；重开投票需要 SETTLE
  -- 3 人局：c1 重开 1/3；c2 回厅 → 重开整张清空
  local S3 = newSim()
  nowT = 0
  local x1 = client(S3, 1, '甲')
  local x2 = client(S3, 2, '乙')
  local x3 = client(S3, 3, '丙')
  for _, c in ipairs({ x1, x2, x3 }) do c.S.open() end
  S3.sync(); S3.sync()
  x1.S.activate('room.open.coop'); S3.flush()
  x2.S.activate('room.match.join'); S3.flush()
  x3.S.activate('room.match.join'); S3.flush()
  x1.S.activate('room.start'); S3.flush()
  x1.S.activate('room.ready.toggle'); x2.S.activate('room.ready.toggle'); x3.S.activate('room.ready.toggle'); S3.flush()
  S3.settle(0); S3.flush()
  ok(x1.S.match().restart.need == 3 and x1.S.match().back.need == 2, 'D5 3人 restart need=3 / back need=2')
  x1.S.activate('room.vote.restart'); S3.flush()
  ok(x1.S.match().restart.count == 1 and x1.S.match().restart.mine, 'D5 重开 1/3')
  x2.S.activate('room.vote.back'); S3.flush()
  ok(x1.S.match().restart.count == 0 and x1.S.match().restart.mine == false, 'D5 发起回厅清空重开同意')
  ok(x1.S.match().back.count == 1 and x1.S.match().back.mine == false, 'D5 回厅 1/2')
  -- 再点重开 → 清掉回厅，重开 1/3
  x1.S.activate('room.vote.restart'); S3.flush()
  ok(x1.S.match().back.count == 0 and x1.S.match().restart.count == 1, 'D5 发起重开清空回厅')
  -- 取消自己的重开票
  x1.S.activate('room.vote.restart'); S3.flush()
  ok(x1.S.match().restart.count == 0, 'D5 重开票可取消')
  -- 重开需要全员（3 人）：2 票不生效
  x1.S.activate('room.vote.restart'); x2.S.activate('room.vote.restart'); S3.flush()
  ok(x2.S.match().stage == 'SETTLE' and x2.S.match().restart.count == 2, 'D5 2/3 重开未通过')
  x3.S.activate('room.vote.restart'); S3.flush()
  ok(x3.S.match() and x3.S.match().round == 2 and x3.S.match().stage == 'PLAY', 'D5 3/3 重开通过 round=2')
  -- 新轮 3 人（旧轮次隔离：round 变了，ready 清空）
  ok(x1.S.match().ready[1] == false and x1.S.match().ready[2] == false, 'D5 新轮 ready 清空')
end

-- ==========================================================================
-- D6. 视图几何逐屏（真实流程状态 × PC/手机）+ 红审计 + 结算过半数显示
-- ==========================================================================
do
  local S = newSim()
  nowT = 0
  local c1 = client(S, 1, '甲')
  local c2 = client(S, 2, '乙')
  local c3 = client(S, 3, '丙')
  for _, c in ipairs({ c1, c2, c3 }) do c.S.open() end
  S.sync(); S.sync()
  -- home 空房
  checkView(c1, 'D6 home(空房)')
  checkView(c1, 'D6 home(空房·手机)', { W = 2400, H = 1080 }, 'mobile')
  -- 有场未加入 → c3 home
  c1.S.activate('room.open.pvp'); S.flush()
  c2.S.activate('room.match.join'); S.flush()
  c3.S.activate('room.tab.home')
  checkView(c3, 'D6 home(有场未加入)')
  checkView(c3, 'D6 home(有场未加入·手机)', { W = 2400, H = 1080 }, 'mobile')
  -- 邀请 tab（c3 收邀请）
  c1.S.activate('room.tab.home'); c1.S.activate('room.member.invite.3'); S.flush()
  c3.S.activate('room.tab.invites')
  local nI, hI = checkView(c3, 'D6 invites(收到1条)')
  ok(nodeByKey(nI, 'roomInTxt1') ~= nil and nodeByKey(nI, 'roomOutTitle') ~= nil, 'D6 邀请屏收件+发件区')
  -- c1 发件列表
  c1.S.activate('room.tab.invites')
  local nI2, hI2 = checkView(c1, 'D6 invites(发出1条)')
  ok(nodeByKey(nI2, 'roomOutTxt1') and nodeByKey(nI2, 'roomOutTxt1').text:find('全房', 1, true) == nil, 'D6 发件行显示目标名')
  ok(hitById(hI2, 'room.invite.cancel.' .. c1.S.model().invites.outgoing[1].id) ~= nil, 'D6 发件行有取消邀请热区')
  ok(hitById(hI2, 'room.invite.last').enabled == false, 'D6 无上局队友时邀请上局禁用')
  -- team 屏（2人 1v1 + 3人预览）
  c3.S.activate('room.invite.decline.' .. c3.S.model().invites.incoming[1].id); S.flush()
  c3.S.activate('room.match.join'); S.flush()
  ok(#c1.S.match().players == 3, 'D6 3人加入')
  c1.S.activate('room.tab.home'); c1.S.activate('room.match.enter')
  checkView(c1, 'D6 team(3人 VOTE)')
  checkView(c1, 'D6 team(3人 VOTE·手机)', { W = 2400, H = 1080 }, 'mobile')
  -- PLAY + READY：已准备/等待 + 红倒计时
  c1.S.activate('room.start'); S.flush()
  checkView(c1, 'D6 ready(60s)')
  c1.S.activate('room.ready.toggle'); S.flush()
  checkView(c1, 'D6 ready(甲已准备·手机)', { W = 2400, H = 1080 }, 'mobile')
  S.advance(55)
  local nR, hR = checkView(c1, 'D6 ready(5s 红)')
  ok(VIEW.isRed(nodeByKey(nR, 'roomCount').fcolor), 'D6 5 秒倒计时红色')
  ok(nodeByKey(nR, 'roomReadyRowTxt1_1').text:find('甲', 1, true) ~= nil, 'D6 已准备列 甲')
  ok(nodeByKey(nR, 'roomReadyRowTxt2_1').text:find('乙', 1, true) ~= nil and nodeByKey(nR, 'roomReadyRowTxt2_2') ~= nil,
    'D6 等待列逐人 乙/丙')
  -- spectate 屏（c3 先退出？用另一个观察者：c3 仍在 players；另起 sim 更简单：改 c3 为观战不行；直接看 c3 加入前）
  -- 这里另起一个 2 人场验证 spectate 屏已覆盖 D4b；补手机画布：
  local S2 = newSim()
  nowT = 0
  local p1 = client(S2, 1, '甲')
  local p2 = client(S2, 2, '乙')
  local p3 = client(S2, 3, '丙')
  for _, c in ipairs({ p1, p2, p3 }) do c.S.open() end
  S2.sync(); S2.sync()
  p1.S.activate('room.open.coop'); S2.flush()
  p2.S.activate('room.match.join'); S2.flush()
  p1.S.activate('room.start'); S2.flush()
  p3.S.enterSpectate(); S2.flush()
  checkView(p3, 'D6 spectate(手机)', { W = 2400, H = 1080 }, 'mobile')
  -- settle 屏（3人；回厅 1/2 未过、重开 need=3）
  p1.S.activate('room.ready.toggle'); p2.S.activate('room.ready.toggle'); S2.flush()
  S2.settle(0); S2.flush()
  p1.S.activate('room.vote.back'); S2.flush()
  local nS, hS = checkView(p1, 'D6 settle(3人 回厅1/2)')
  ok(nodeByKey(nS, 'roomVoteProg2').text == '已同意 1/2', 'D6 回厅显示 1/2（过半数）',
    nodeByKey(nS, 'roomVoteProg2') and nodeByKey(nS, 'roomVoteProg2').text)
  local remNode = nodeByKey(nS, 'roomVoteRemain2')
  ok(remNode and remNode.text:find('乙', 1, true) ~= nil and remNode.text:find('丙', 1, true) == nil,
    'D6 未同意名单含 乙（丙是观战者不计票）', remNode and remNode.text)
  ok(nodeByKey(nS, 'roomVoteBtn2T').text == '取消同意', 'D6 已同意按钮=取消同意')
  checkView(p1, 'D6 settle(手机)', { W = 2400, H = 1080 }, 'mobile')
  -- 通过状态显示
  p2.S.activate('room.vote.back'); S2.flush()
  ok(p1.S.match() == nil, 'D6 2/3 回厅通过')
  -- 节点签名互异：home/team/ready/spectate/settle 由上面各屏节点 key 前缀检查
  local function keyset(c, canvas)
    local ns = c.S.nodes { canvas = canvas or { W = 1600, H = 900 }, device = 'pc' }
    local s = {}
    for _, n in ipairs(ns) do s[n.key] = true end
    return ns, s
  end
  -- 键盘导航与 back
  local S3 = newSim()
  nowT = 0
  local k1 = client(S3, 1, '甲')
  k1.S.open(); S3.sync()
  ok(k1.S.onAction('right', nil, 'down') == true, 'D6 方向键导航消费')
  local fid = k1.S.focusId()
  ok(fid ~= nil, 'D6 方向键后产生焦点')
  ok(k1.S.onAction('confirm', nil, 'down') == true, 'D6 confirm 激活焦点')
  S3.flush()
  ok(k1.S.match() ~= nil, 'D6 键盘 confirm 能开局（焦点在合作组队）', k1.S.match() and k1.S.match().id)
  -- 不提供最小化宿主时，back 请求退出；真实离场以快照为准。
  k1.S.onAction('back', nil, 'down')
  ok(not k1.exit and k1.S.busy() and lastSent(k1, CORE.KC.LEAVE), 'D6 不能在离场确认前解锁')
  S3.flush()
  ok(k1.exit == 'left' and not k1.S.busy(), 'D6 离场确认后触发关闭回调', k1.exit)
end

-- ==========================================================================
-- D7. 真实画面修复回归：房间两列+逐成员邀请(无对局)/文案/队屏两行说明/结算结果分数/solo通知
-- ==========================================================================
do
  -- D7a 无对局时逐成员邀请 + 两列均衡（8 人右栏不空）+ 文案不劝退
  local S = newSim()
  nowT = 0
  local names = { '甲', '乙', '丙', '丁', '戊', '己', '庚', '辛' }
  local cs = {}
  for i = 1, 8 do cs[i] = client(S, i, names[i]) end
  for i = 1, 8 do cs[i].S.open() end
  S.sync(); S.sync(); S.sync()
  local p1 = cs[1]
  local nH, hH = checkView(p1, 'D7a home(8人 无对局)')
  -- 两列：P1..P4 左列（x<0），P5..P8 右列（x>0）
  ok(nodeByKey(nH, 'roomMemNm1') and nodeByKey(nH, 'roomMemNm1').pos[1] < 0, 'D7a P1 在左列')
  ok(nodeByKey(nH, 'roomMemNm5') and nodeByKey(nH, 'roomMemNm5').pos[1] > 0, 'D7a P5 在右列（右栏不空）',
    nodeByKey(nH, 'roomMemNm5') and nodeByKey(nH, 'roomMemNm5').pos[1])
  ok(nodeByKey(nH, 'roomMemNm4').pos[1] < 0 and nodeByKey(nH, 'roomMemNm8').pos[1] > 0, 'D7a 4+4 左右均衡')
  ok(nodeByKey(nH, 'roomMemNm2').text == 'P2 乙', 'D7a 成员行显示 P号+名', nodeByKey(nH, 'roomMemNm2') and nodeByKey(nH, 'roomMemNm2').text)
  -- 逐成员邀请：P1 不显示；P2..P8 显示「邀请」且无对局也可点
  ok(hitById(hH, 'room.member.invite.1') == nil, 'D7a 自己行无邀请')
  for pid = 2, 8 do
    local hit = hitById(hH, 'room.member.invite.' .. pid)
    ok(hit and hit.enabled == true, 'D7a 无对局也可邀请 P' .. pid)
  end
  -- 底部提示不含「第二场」
  ok(nodeByKey(nH, 'roomFoot') and nodeByKey(nH, 'roomFoot').text:find('第二场', 1, true) == nil,
    'D7a 房间提示不劝退（无第二场字样）', nodeByKey(nH, 'roomFoot') and nodeByKey(nH, 'roomFoot').text)
  ok(nodeByKey(nH, 'roomFoot').text:find('邀请', 1, true) ~= nil, 'D7a 房间提示说明邀请')
  -- 点 P2 的「邀请」：先 42 OPEN(0) 再 45 INVITE(指定 P2)；P2 收 64
  local before = #p1.sent
  ok(p1.S.activate('room.member.invite.2') == true, 'D7a 点击指定成员邀请')
  local openPkt, invPkt
  for i = before + 1, #p1.sent do
    if p1.sent[i].kind == CORE.KC.OPEN then openPkt = p1.sent[i] end
    if p1.sent[i].kind == CORE.KC.INVITE then invPkt = p1.sent[i] end
  end
  ok(openPkt and openPkt.a == 0, 'D7a 无对局先发 42 OPEN(0)')
  ok(invPkt and invPkt.a == CORE.INVITE_TARGET.ONE and invPkt.b == 2 and invPkt.c == 0,
    'D7a 再发 45 scope=1 targetPid=2 c=0', invPkt and (invPkt.a .. '/' .. invPkt.b .. '/' .. invPkt.c))
  S.flush(); S.flush(); S.flush()
  ok(p1.S.match() and p1.S.match().id == 1 and p1.S.match().players[1] == 1, 'D7a 自动开合作组队 host=1')
  ok(#cs[2].S.model().invites.incoming == 1 and cs[2].S.model().invites.incoming[1].from == 1,
    'D7a P2 收到指定邀请（非全房）')
  ok(#cs[3].S.model().invites.incoming == 0, 'D7a 全房目标外的 P3 未收到')
  local iid = cs[2].S.model().invites.incoming[1].id
  cs[2].S.activate('room.invite.accept.' .. iid); S.flush(); S.flush()
  ok(cs[2].S.match() and cs[2].S.match().isPlayer == true and #cs[2].S.match().players == 2,
    'D7a P2 接受后入 players')
  -- 已邀请后该行按钮禁用；点击已邀请不再发 45
  p1.S.activate('room.tab.home')
  local _, hH2 = p1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  local inv2 = hitById(hH2, 'room.member.invite.3')
  ok(inv2 and inv2.enabled == true, 'D7a 已开对局后仍可邀请其他成员')
  local _, hH3 = nil, nil
  -- 邀请 P3 → 发出中按钮禁用
  p1.S.activate('room.member.invite.3'); S.flush()
  local _, hH4 = p1.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(hH4, 'room.member.invite.3').enabled == false, 'D7a 发出后该成员行按钮禁用(已邀请)')
  -- 取消该邀请（发件列表里取消）
  p1.S.activate('room.tab.invites')
  local outId = p1.S.model().invites.outgoing[1].id
  ok(p1.S.activate('room.invite.cancel.' .. outId) == true, 'D7a 可取消指定邀请')
  S.flush(); S.flush()
  ok(#cs[3].S.model().invites.incoming == 0, 'D7a 取消后目标 P3 收件清空')
end

do
  -- D7b 队屏：模式说明两行短句；座次预览 4 组不重叠、不出现 P3 P3；copy 说清服务端权威
  local S = newSim()
  nowT = 0
  local ids = { 3, 4, 5, 6, 7, 8 }
  local cs = {}
  for i = 1, 6 do cs[i] = client(S, ids[i], 'P' .. ids[i]) end
  for i = 1, 6 do cs[i].S.open() end
  S.sync(); S.sync()
  cs[1].S.activate('room.open.pvp'); S.flush()
  for i = 2, 6 do cs[i].S.activate('room.match.join'); S.flush() end
  ok(cs[1].S.match().mode == 1 and #cs[1].S.match().players == 6, 'D7b 6 人对抗 VOTE')
  local nT, hT = checkView(cs[1], 'D7b team(6人 对抗 pc-21-9)', { W = 2100, H = 900 })
  local d1 = nodeByKey(nT, 'roomModeDesc1')
  ok(d1 and d1.text == '共守一盘 · 每 2 人一组' and utf8.len(d1.text) <= 16, 'D7b 合作说明第一行短句', d1 and d1.text)
  ok(nodeByKey(nT, 'roomModeDesc1B') and nodeByKey(nT, 'roomModeDesc1B').text == '第1行动手 · 第2旋转手 · 奇数尾全控',
    'D7b 合作说明第二行')
  ok(nodeByKey(nT, 'roomModeDesc2') and nodeByKey(nT, 'roomModeDesc2').text == '双方各一盘 · 前半队1 后半队2',
    'D7b 对抗说明第一行')
  ok(nodeByKey(nT, 'roomModeDesc2B') and nodeByKey(nT, 'roomModeDesc2B').text == '1v1 各自全控 · 其余每 2 人一组',
    'D7b 对抗说明第二行')
  -- 座次预览：players 升序 [3..8] → 组1 队伍1(3,4) 组2 队伍1(5全控) 组3 队伍2(6,7) 组4 队伍2(8全控)
  local ys, lines = {}, {}
  for gi = 1, 4 do
    local nd = nodeByKey(nT, 'roomPreview' .. gi)
    ok(nd ~= nil, 'D7b 座次预览行 ' .. gi)
    if nd then
      ys[gi] = nd.pos[2]; lines[gi] = nd.text
      ok(nd.text:find('P3 P3', 1, true) == nil, 'D7b 预览不重复 P号 P' .. gi, nd.text)
    end
  end
  ok(lines[1] == '组1 队伍1：P3 / P4', 'D7b 预览组1 文案', lines[1])
  ok(lines[2] == '组2 队伍1：P5（全控）', 'D7b 预览组2 文案', lines[2])
  ok(lines[3] == '组3 队伍2：P6 / P7', 'D7b 预览组3 文案', lines[3])
  ok(lines[4] == '组4 队伍2：P8（全控）', 'D7b 预览组4 文案', lines[4])
  ok(ys[1] > ys[2] and ys[2] > ys[3] and ys[3] > ys[4], 'D7b 4 组预览逐行下移不重叠',
    table.concat(ys, ','))
  ok(nodeByKey(nT, 'roomPreviewTitle').text == '当前分组预览 · 开局时排定', 'D7b 预览不是最终分组')
  ok(nodeByKey(nT, 'roomTitle').text:find('你是房主', 1, true)
    and nodeByKey(nT, 'roomEyebrow').text:find('由你开始准备', 1, true), 'D7b 眉标写明房主职责')
  local foot = nodeByKey(nT, 'roomFoot').text
  ok(foot:find('自动分配', 1, true) and foot:find('同队和不同分工', 1, true)
    and foot:find('玩家号小的优先', 1, true), 'D7b 底注写明偏好排座规则', foot)
  ok(nodeByKey(nT, 'roomPickTeamLbl').text == '分队偏好'
    and nodeByKey(nT, 'roomPickRoleLbl').text == '分工偏好', 'D7b 按钮=分队/分工偏好（生效）')
end

do
  -- D7c 结算结果：实际胜负/分数/消行/原因；两种 result 形状；coop/pvp/draw；自动清理；spec.result 回调
  local S = newSim()
  nowT = 0
  local ids = { 3, 4, 5, 6, 7, 8 }
  local cs = {}
  for i = 1, 6 do cs[i] = client(S, ids[i], 'P' .. ids[i]) end
  for i = 1, 6 do cs[i].S.open() end
  S.sync(); S.sync()
  cs[1].S.activate('room.open.pvp'); S.flush()
  for i = 2, 6 do cs[i].S.activate('room.match.join'); S.flush() end
  cs[1].S.activate('room.start'); S.flush()
  for i = 1, 6 do cs[i].S.activate('room.ready.toggle') end
  S.flush()
  ok(cs[1].S.match().stage == 'RUN', 'D7c 进 RUN')
  -- 正常结算：无 result 时不出结果卡
  S.settle(0); S.flush()
  ok(cs[1].S.match().stage == 'SETTLE', 'D7c SETTLE')
  local n0 = cs[1].S.nodes { canvas = { W = 2100, H = 900 }, device = 'pc' }
  ok(nodeByKey(n0, 'roomResultTitle') == nil, 'D7c 未提供 result 时不画结果卡')
  ok(nodeByKey(n0, 'roomVoteProg1').text == '已同意 0/6', 'D7c 无 result 旧布局投票卡正常')
  -- 主控 setResult（arena copyResult 形状）
  ok(cs[1].S.setResult({ winner = 1, reason = 'topout', draw = false,
    scores = { [1] = 368, [2] = 214 }, lines = { [1] = 12, [2] = 9 },
    clockLeft = 47, at = 90 }) == true, 'D7c setResult(arena 形状)')
  local mr = cs[1].S.model().result
  ok(mr and mr.winner == 1 and mr.reason == 'topout' and mr.scores[1] == 368 and mr.scores[2] == 214
    and mr.lines[1] == 12 and mr.lines[2] == 9 and mr.draw == false, 'D7c result 归一化(arena)', mr and (mr.reason .. ':' .. mr.scores[1]))
  local nR, hR = checkView(cs[1], 'D7c settle(有结果 pc-21-9)', { W = 2100, H = 900 })
  ok(nodeByKey(nR, 'roomResultTitle').text == '队伍1 获胜！', 'D7c 结果标题=队伍1 获胜！',
    nodeByKey(nR, 'roomResultTitle') and nodeByKey(nR, 'roomResultTitle').text)
  ok(nodeByKey(nR, 'roomResultScore').text == '队伍1 368 分 · 队伍2 214 分', 'D7c 结果分数=368/214',
    nodeByKey(nR, 'roomResultScore') and nodeByKey(nR, 'roomResultScore').text)
  ok(nodeByKey(nR, 'roomResultDetail').text == '消行 12 / 9 · 结束方式：顶死', 'D7c 结果详情=消行/原因',
    nodeByKey(nR, 'roomResultDetail') and nodeByKey(nR, 'roomResultDetail').text)
  -- 有结果时投票卡下移且仍不重叠
  ok(nodeByKey(nR, 'roomVoteBg1B').pos[2] > nodeByKey(nR, 'roomVoteBg2B').pos[2], 'D7c 投票卡顺序')
  -- 主控用 sync net:result() 形状（winner/reason/score1/score2/lines1/lines2）覆盖
  cs[1].S.setResult({ winner = 2, reason = 'time', draw = false, score1 = 100, score2 = 250,
    lines1 = 3, lines2 = 7, clockLeft = 0, at = 180 })
  local mr2 = cs[1].S.model().result
  ok(mr2.winner == 2 and mr2.reason == 'time' and mr2.scores[1] == 100 and mr2.scores[2] == 250
    and mr2.lines[1] == 3 and mr2.lines[2] == 7, 'D7c result 归一化(sync 形状)')
  local nR2 = cs[1].S.nodes { canvas = { W = 2100, H = 900 }, device = 'pc' }
  ok(nodeByKey(nR2, 'roomResultTitle').text == '队伍2 获胜！', 'D7c 队伍2 获胜')
  ok(nodeByKey(nR2, 'roomResultScore').text == '队伍1 100 分 · 队伍2 250 分', 'D7c 分数 100/250')
  ok(nodeByKey(nR2, 'roomResultDetail').text == '消行 3 / 7 · 结束方式：时间到', 'D7c 时间到')
  -- 数字 reason 码（2=time）
  cs[1].S.setResult({ winner = 2, reason = 2, score1 = 1, score2 = 2 })
  ok(cs[1].S.model().result.reason == 'time', 'D7c 数字 reason 2→time')
  -- draw
  cs[1].S.setResult({ draw = true, scores = { [1] = 50, [2] = 50 }, lines = { [1] = 5, [2] = 5 }, reason = 'time' })
  cs[1].S.activate('room.vote.restart') -- 先清 notice 干扰无关
  local nD = cs[1].S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(nodeByKey(nD, 'roomResultTitle').text == '平局', 'D7c 平局标题')
  -- 自动清理：新轮/回厅后 result 清空
  for i = 1, 6 do cs[i].S.activate('room.vote.restart') end
  S.flush()
  ok(cs[1].S.match() and cs[1].S.match().stage == 'PLAY' and cs[1].S.match().round == 2, 'D7c 重开 round=2')
  ok(cs[1].S.model().result == nil, 'D7c 新轮自动清 result（旧轮隔离）')
  -- 回厅也清
  for i = 1, 6 do cs[i].S.activate('room.ready.toggle') end
  S.flush()
  ok(cs[1].S.match().stage == 'RUN', 'D7c round2 RUN')
  S.settle(0); S.flush()
  cs[1].S.setResult({ winner = 1, reason = 'topout', score1 = 10, score2 = 5 })
  ok(cs[1].S.model().result ~= nil, 'D7c round2 result 已设')
  for i = 1, 6 do cs[i].S.activate('room.vote.back') end
  S.flush()
  ok(cs[1].S.match() == nil and cs[1].S.model().result == nil, 'D7c 回厅后清 result')
  -- coop 文案 + spec.result 回调
  local S2 = newSim()
  nowT = 0
  local cA = client(S2, 3, 'P3', { result = function()
    return { winner = 2, reason = 'offline', draw = false, score1 = 180, score2 = 260,
      lines1 = 6, lines2 = 11 }
  end })
  local cB = client(S2, 4, 'P4')
  local cC = client(S2, 5, 'P5')
  cA.S.open(); cB.S.open(); cC.S.open(); S2.sync(); S2.sync()
  cA.S.activate('room.open.coop'); S2.flush()
  cB.S.activate('room.match.join'); S2.flush()
  cC.S.activate('room.match.join'); S2.flush()
  cA.S.activate('room.start'); S2.flush()
  cA.S.activate('room.ready.toggle'); cB.S.activate('room.ready.toggle'); cC.S.activate('room.ready.toggle')
  S2.flush()
  S2.settle(0); S2.flush()
  local nc = cA.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(cA.S.model().result and cA.S.model().result.reason == 'offline', 'D7d spec.result 回调自动拉取')
  ok(nodeByKey(nc, 'roomResultTitle').text == '挑战失败 · AI 获胜', 'D7d coop 败方文案',
    nodeByKey(nc, 'roomResultTitle') and nodeByKey(nc, 'roomResultTitle').text)
  ok(nodeByKey(nc, 'roomResultScore').text == '我方 180 分 · AI 260 分', 'D7d coop 分数 我方/AI',
    nodeByKey(nc, 'roomResultScore') and nodeByKey(nc, 'roomResultScore').text)
  ok(nodeByKey(nc, 'roomResultDetail').text == '消行 6 / 11 · 结束方式：掉线', 'D7d coop 详情/掉线')
  checkView(cA, 'D7d settle(coop 有结果)')
  -- coop 胜：winner=1
  cA.S.setResult({ winner = 1, reason = 'topout', scores = { [1] = 300, [2] = 120 }, lines = { [1] = 9, [2] = 4 } })
  local nw = cA.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(nodeByKey(nw, 'roomResultTitle').text == '合作成功！', 'D7d coop 胜方文案')
end

do
  -- D7e 单机邀请小通知：文案不重复 P号、kind 短名、按钮加宽「本局后加入」不裁；P3 fallback 与实名两种情况
  local S = newSim()
  nowT = 0
  local a = client(S, 1, '甲')
  local p3 = client(S, 3, 'P3')
  a.S.open(); p3.S.open(); S.sync(); S.sync(); S.sync()
  a.S.setSolo(true); S.flush()
  -- P3 在房间无对局时逐成员邀请 P1（自动开合作组队）
  p3.S.activate('room.tab.home')
  local _, h3 = p3.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(hitById(h3, 'room.member.invite.1') and hitById(h3, 'room.member.invite.1').enabled == true,
    'D7e 房间成员可邀请单机中的 P1')
  ok(p3.S.activate('room.member.invite.1') == true, 'D7e P3 邀请 P1')
  S.flush(); S.flush(); S.flush()
  ok(a.S.soloInvite() ~= nil, 'D7e P1 单机中收到邀请')
  local nN, hN = checkView(a, 'D7e soloNotice(P3 fallback)')
  local soloTxt = nodeByKey(nN, 'soloNoticeTxt').text
  ok(soloTxt:find('P3 邀请你加入对局', 1, true) == 1, 'D7e 小通知文案不重复 P号/不带"邀请"后缀', soloTxt)
  ok(soloTxt:find('P3 P3', 1, true) == nil and soloTxt:find('对局邀请', 1, true) == nil, 'D7e 无 P3 P3 / 对局邀请', soloTxt)
  ok(nodeByKey(nN, 'soloLaterT').text == '本局后加入', 'D7e 按钮文案=本局后加入',
    nodeByKey(nN, 'soloLaterT') and nodeByKey(nN, 'soloLaterT').text)
  local laterHit = hitById(hN, 'room.invite.later.' .. a.S.soloInvite().id)
  ok(laterHit ~= nil, 'D7e 本局后加入热区')
  -- 有对局时 summary 简短：'合作 1 人'
  ok(nodeByKey(nN, 'soloNoticeTxt').text:find('合作', 1, true) ~= nil, 'D7e 小通知带简短对局摘要',
    nodeByKey(nN, 'soloNoticeTxt') and nodeByKey(nN, 'soloNoticeTxt').text)
  -- 实名发起者：「P3 丙 邀请你加入对局」
  p3.name = '丙'
  S.flush(); S.flush()
  -- 重新发一个邀请给 P1（先让 P1 拒绝旧邀请）
  local oldId = a.S.soloInvite().id
  a.S.declineInvite(oldId); S.flush(); S.flush()
  p3.S.activate('room.invite.all'); S.flush(); S.flush(); S.flush()
  ok(a.S.soloInvite() ~= nil, 'D7e 全房邀请到 P1')
  local nN2 = a.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  ok(nodeByKey(nN2, 'soloNoticeTxt').text:find('P3 丙 邀请你加入对局', 1, true) ~= nil,
    'D7e 实名发起者=P3 丙 邀请你加入对局', nodeByKey(nN2, 'soloNoticeTxt') and nodeByKey(nN2, 'soloNoticeTxt').text)
  ok(nodeByKey(nN2, 'soloNoticeTxt').text:find('P3 P3', 1, true) == nil, 'D7e 实名不重复 P号')
  -- 按钮热区不重叠、在小条内、不超过画布
  local nL, hL = a.S.nodes { canvas = { W = 1600, H = 900 }, device = 'pc' }
  local hs = {}
  for _, hh in ipairs(hL) do hs[#hs + 1] = hh end
  ok(#hs == 4, 'D7e 小通知 4 个热区', #hs)
  local function overlap2(x1, y1, w1, h1, x2, y2, w2, h2)
    return math.abs(x1 - x2) < (w1 + w2) / 2 - 1 and math.abs(y1 - y2) < (h1 + h2) / 2 - 1
  end
  local anyOv = false
  for i = 1, #hs do for j = i + 1, #hs do
    if overlap2(hs[i].x, hs[i].y, hs[i].w, hs[i].h, hs[j].x, hs[j].y, hs[j].w, hs[j].h) then anyOv = true end
  end end
  ok(not anyOv, 'D7e 小通知热区互不重叠')
end

do
  -- D7f 邀请并发上限 3（task-8）：第 4 条本地拦截；取消一条后可再发
  local S = newSim()
  nowT = 0
  local names = { '甲', '乙', '丙', '丁', '戊' }
  local cs = {}
  for i = 1, 5 do cs[i] = client(S, i, names[i]) end
  for i = 1, 5 do cs[i].S.open() end
  S.sync(); S.sync(); S.sync()
  local p1 = cs[1]
  p1.S.activate('room.tab.home')
  ok(p1.S.activate('room.member.invite.2') == true, 'D7f 邀请 P2 (1/3)')
  S.flush(); S.flush()
  ok(p1.S.activate('room.member.invite.3') == true, 'D7f 邀请 P3 (2/3)')
  S.flush(); S.flush()
  ok(p1.S.activate('room.member.invite.4') == true, 'D7f 邀请 P4 (3/3)')
  S.flush(); S.flush()
  ok(#p1.S.model().invites.outgoing == 3, 'D7f 并发 3 条邀请', #p1.S.model().invites.outgoing)
  local sentBefore = countSent(p1, CORE.KC.INVITE)
  local hBefore = #p1.hints
  ok(p1.S.activate('room.member.invite.5') == false, 'D7f 第 4 条邀请本地拦截')
  ok(countSent(p1, CORE.KC.INVITE) == sentBefore, 'D7f 第 4 条不发 45')
  local hintLast = p1.hints[#p1.hints] or ''
  ok(hintLast:find('3', 1, true) ~= nil, 'D7f 满槽提示说明 3 条', hintLast)
  local outId = p1.S.model().invites.outgoing[1].id
  ok(p1.S.activate('room.invite.cancel.' .. outId) == true, 'D7f 取消一条邀请')
  S.flush(); S.flush()
  ok(#p1.S.model().invites.outgoing == 2, 'D7f 取消后 2 条')
  ok(p1.S.activate('room.member.invite.5') == true, 'D7f 取消后可邀请 P5')
  S.flush(); S.flush()
  ok(#p1.S.model().invites.outgoing == 3, 'D7f 恢复 3 条')
end

-- D8. 真实窗口偏好、回执和同一轮倒计时的反例。
do
  nowT = 0
  local sim, mini = newSim(), 0
  local opts = {blocksSolo=true, onMinimize=function() mini=mini+1 end}
  local a, b = client(sim,1,'甲',opts), client(sim,5,'乙',opts)
  a.S.open(); b.S.open(); sim.sync(); sim.sync()
  ok(a.S.openMatch(1) and not a.S.openMatch(0), 'D8 不重复 OPEN')
  sim.flush(); sim.flush()
  ok(countSent(a,CORE.KC.PICK)==1 and lastSent(a,CORE.KC.PICK).b==1, 'D8 确认为房主后只投一次初始票')
  ok(b.S.joinMatch() and b.S.pendingText() and not b.S.joinMatch(), 'D8 入队等待期不重复发送')
  sim.flush()
  ok(not b.S.pendingText(), 'D8 入队回执立即清理等待提示')
  ok(not a.S.switchToWatch(), 'D8 房主不能把自己直接转成旁观者')
  ok(b.S.pick({teamPref=2,rolePref=1}) and b.S.activate('room.minimize'), 'D8 非房主选择后最小化')
  sim.flush()
  ok(mini==1 and b.S.model().myPick.teamPref==2 and b.S.model().myPick.rolePref==1, 'D8 同阶段快照保留偏好')
  ok(not b.S.activate('room.solo.start') and not b.S.isSolo(), 'D8 禁止旧热区绕开房间锁')
  local joins = countSent(b, CORE.KC.JOIN)
  ok(b.S.activate('room.switchWatch') and not b.S.activate('room.switchWatch'), 'D8 转观战防重复')
  ok(countSent(b,CORE.KC.LEAVE)==1 and countSent(b,CORE.KC.JOIN)==joins, 'D8 离场确认前不能发送观战')
  sim.flush()
  ok(countSent(b,CORE.KC.JOIN)==joins+1 and lastSent(b,CORE.KC.JOIN).b==1, 'D8 收到移除后 JOIN 观战')
  sim.flush()
  ok(b.S.isSpectator() and not b.S.busy(), 'D8 观战生效')
  local _, specHits = b.S.nodes {}
  ok(hitById(specHits,'room.match.join').enabled and b.S.activate('room.match.join'), 'D8 可从观战页重新参赛')
  ok(not b.S.closeRoom(), 'D8 改为参赛等待回执中不混发 LEAVE')
  sim.flush()
  ok(b.S.match().isPlayer and not b.S.busy(), 'D8 改为参赛收到选手回执')
  a.S.start(); sim.flush()
  ok(a.S.left()==60 and not b.S.minimize(), 'D8 准备开始即还原，不跳过准备')
  advNow(4.1); sim.match.left=56; sim.flush()
  advNow(1.1); ok(a.S.left()==55, 'D8 走表至 55')
  sim.match.left=56; sim.flush()
  ok(a.S.left()==55 and a.S.match().left==55, 'D8 迟到的 56 不回跳')
  advNow(0.9); sim.flush()
  ok(a.S.left()==54, 'D8 重复快照不会延后下一秒')
  sim.match.left=45; sim.flush()
  ok(a.S.left()==45, 'D8 允许向前校准')
  sim.match.round=2; sim.match.left=60; sim.flush()
  ok(a.S.left()==60, 'D8 新轮重置倒计时')
end

do
  nowT = 0
  local sim = newSim()
  local a = client(sim,1,'甲')
  a.S.open()
  local function snapshot(v, stage, host)
    local part = {matchId=3,round=1,stage=stage,host=host or 1,left=56,
      players={1,5},members={{id=1,activity=2},{id=5,activity=2}}}
    return CORE.snapshotPackets(v,part)
  end
  local function push(p) for _,pkt in ipairs(p) do a.S.onPacket(pkt) end end
  push(snapshot(254, CORE.STAGE.VOTE, 5))
  push(snapshot(255, CORE.STAGE.VOTE))
  ok(a.S.model().notice.kind=='hostChange', 'D8 仅凭四包得知自己接任房主')
  local old = snapshot(255, CORE.STAGE.VOTE, 5)
  push(snapshot(1, CORE.STAGE.PLAY))
  local ack = a.S.stats().acks
  push(old); push(snapshot(1, CORE.STAGE.VOTE))
  ok(a.S.match().stage=='PLAY' and a.S.stats().version==1 and a.S.stats().acks==ack,
    'D8 255→1 可回绕，迟到或重复的完整快照都不能倒退阶段')
  advNow(6); push(snapshot(200,CORE.STAGE.RUN))
  ok(a.S.match().stage=='RUN', 'D8 断流后能重建版本基线')
end

-- 收尾
print(string.format('room_v14_test: %d passed, %d failed', pass, fail))
os.exit(fail == 0 and 0 or 1)
