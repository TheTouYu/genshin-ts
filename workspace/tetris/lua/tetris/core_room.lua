--[[==========================================================================
 tetris/core_room.lua —— v14 房间/组队/邀请/观战/准备/结算投票 的纯逻辑与线协议（无引擎、不 require）
 ----------------------------------------------------------------------------
 真源：docs/room-v14-20261214.md + .scratch/v14-room/WIRE.md（room 提议稿，server 若改字段只改本文件）。
 本文件收四件事，别的模块不再各写一遍：
   ① tetris_mp_msg 10 int 的 kind 表与快照位布局（60/61/62/63 四包同 version 原子应用）；
   ② 名字编解码（21 字节 UTF-8 塞进 7 个 31 位 int；缺省名 'P<号>'）；
   ③ players 顺序 → 队伍/组/职责 的唯一推导（前半队1后半队2；队内每2人一组，前行动后旋转；
      奇数尾全控；合作全是队1）；以及 PICK 排序参考算法 arrangePlayers；
   ④ 拒绝/通知码的名称表与 match 对象构造（客户端统一上层对象，见 docs/room-v14 接口草案）。

 单场不变式：全房唯一场；第二场请求由 server 拒绝（REJECT b=1），客户端收到后不改 match/场景，
 只显示提示。旧轮次隔离：动作带 matchId/round，快照带 round；controller 只在 id/round 变化时
 重置本地准备/投票缓存。

 契约：Lua 5.3；纯函数；不 print；不 require；chunk 顶层只有表与函数；return M。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-room'

-- ===== 线协议 kind 分区（server 若改，改这里与 encode/decode 即可）=====
M.WIRE = {
  C2S = {
    ROSTER_NAMES = 39, HELLO = 40, ACTIVITY = 41, OPEN = 42, JOIN = 43, LEAVE = 44,
    INVITE = 45, INVITE_RESP = 46, PICK = 47, READY = 48, START = 49,
    RESTART = 50, BACK = 51, NEXT_ROUND = 52,
    GUIDE_DONE = 38, ACK = 58, RESYNC = 59,
  },
  S2C = {
    META = 60, PLAYERS = 61, MEMBERS = 62, AUX = 63,
    INVITE = 64, INVITE_END = 65, REJECT = 66, NOTICE = 67, NAME = 68,
  },
}
M.KC = M.WIRE.C2S
M.KS = M.WIRE.S2C

-- 组队预览借用 B 图的双字广播：54 → 70。普通表情种类只有 1..5。
-- 正式比赛只认主机的 FULL/CLOCK，不依赖预览包是否送达。
M.PACE = { SEND = 54, RECV = 70, TAG = 693, VOTE = 694, TIMED = 240, REPEAT = 4 }

-- ===== 阶段（match.stage 字符串；server 快照 3 bit）=====
M.STAGE = { NONE = 0, VOTE = 1, PLAY = 2, RUN = 3, SETTLE = 4 }
M.STAGE_NAME = { [0] = 'NONE', [1] = 'VOTE', [2] = 'PLAY', [3] = 'RUN', [4] = 'SETTLE' }
M.STAGE_NO = { NONE = 0, VOTE = 1, PLAY = 2, RUN = 3, SETTLE = 4 }

-- ===== 成员活动（members activity 2 bit）=====
M.ACT = { ROOM = 0, SOLO = 1, MATCH = 2, SPECTATE = 3 }
M.ACT_NAME = { [0] = 'ROOM', [1] = 'SOLO', [2] = 'MATCH', [3] = 'SPECTATE' }

-- ===== 动作结果码（REJECT b）=====
M.REJECT = {
  SECOND_MATCH = 1,   -- 已有进行中的对局：第二场拒绝，当前局不受影响
  NO_MATCH = 2, BAD_STAGE = 3, NOT_HOST = 4, FULL = 5, NOT_JOINABLE = 6,
  INVITE_NOT_FOUND = 7, INVITE_EXPIRED = 8, NO_TARGET = 9, NOT_ALLOWED = 10, PLAYERS_MIN = 11,
}
M.REJECT_NAME = {
  [1] = 'secondMatch', [2] = 'noMatch', [3] = 'badStage', [4] = 'notHost', [5] = 'full',
  [6] = 'notJoinable', [7] = 'inviteNotFound', [8] = 'inviteExpired', [9] = 'noTarget',
  [10] = 'notAllowed', [11] = 'playersMin',
}

-- ===== 广播通知码（NOTICE a）=====
M.NOTICE = {
  MATCH_OPEN = 1, JOIN = 2, LEAVE = 3, TIMEOUT = 4, RESTART_PASS = 5, BACK_PASS = 6,
  START = 7, RUN = 8, ROUND = 9, INVITE_ACCEPT = 10, INVITE_DECLINE = 11, INVITE_EXPIRE = 12,
  SECOND_MATCH_REJECT = 13, NEXT_ROUND = 14, HOST_CHANGE = 15, INVITE_CANCEL = 16,
}
M.NOTICE_NAME = {
  [1] = 'matchOpen', [2] = 'join', [3] = 'leave', [4] = 'timeout', [5] = 'restartPass',
  [6] = 'backPass', [7] = 'start', [8] = 'run', [9] = 'round', [10] = 'inviteAccept',
  [11] = 'inviteDecline', [12] = 'inviteExpire', [13] = 'secondMatchReject',
  [14] = 'nextRound', [15] = 'hostChange', [16] = 'inviteCancel',
}

-- ===== 邀请结束状态（INVITE_END b）=====
M.INVITE_END = { EXPIRE = 0, DECLINE = 1, ACCEPT = 2, CANCEL = 3, SENT = 4 }
M.INVITE_KIND = { MATCH = 0, LAST_TEAM = 1, SPECTATE = 2 }
M.INVITE_TARGET = { ALL = 0, ONE = 1, LAST_TEAM = 2, SPECTATORS = 3 }
-- 46 INVITE_RESP b：0 拒绝 / 1 现在加入 / 2 本局结束后加入 / 3 发起方取消（发给目标 65 status=3）
M.INVITE_RESP = { DECLINE = 0, NOW = 1, LATER = 2, CANCEL = 3 }

-- ===== 时限/容量 =====
M.TIME = {
  INVITE_TTL = 20,       -- 邀请未回应自动过期（秒）
  RESYNC_AFTER = 1.5,    -- 缺包多久发 RESYNC_REQ
  RESYNC_EVERY = 2.0,    -- RESYNC 最小间隔
  HELLO_EVERY = 8.0,     -- 名字心跳
  READY_PENDING = 3.0,   -- 准备请求等待上限（超时允许重试）
  NOTICE_TTL = 4.0,
}
M.MAX_PLAYERS = 8
M.MAX_MEMBERS = 16
M.MAX_ID = 31
-- 38 GUIDE_DONE 的 a（= SNAP_AUX.e 的 myGuideMask 位）：1 全控 / 2 行动手 / 4 旋转手
M.GUIDE = { SOLO = 1, ACTION = 2, ROTATE = 4 }
M.guideName = function(mask)
  mask = tonumber(mask) or 0
  if mask == 1 then return 'solo' elseif mask == 2 then return 'action' elseif mask == 4 then return 'rotate' end
  return nil
end

-- ===== 31 位基础工具 =====
local function mask(width) return (1 << width) - 1 end
M.bits = function(v, off, width) return ((tonumber(v) or 0) >> off) & mask(width) end
local function put(v, off, width, val)
  v = tonumber(v) or 0
  local x = math.floor(tonumber(val) or 0)
  if x < 0 then x = 0 end
  local m = mask(width)
  x = x & m
  return (v & ~(m << off)) | (x << off)
end
M.put = put
M.bit = function(v, idx) return ((tonumber(v) or 0) >> idx) & 1 end
M.setBit = function(v, idx, on)
  local b = 1 << idx
  v = tonumber(v) or 0
  if on then return v | b else return v & ~b end
end

-- ===== 颜色/文案无关：纯数据工具 =====
M.clamp = function(v, lo, hi)
  v = tonumber(v) or lo
  if v < lo then return lo elseif v > hi then return hi end
  return v
end
M.copyList = function(t)
  local out = {}
  for i = 1, #(t or {}) do out[i] = t[i] end
  return out
end
M.pidList = function(maskVal)
  local out = {}
  for pid = 1, M.MAX_MEMBERS do
    if M.bit(maskVal, pid - 1) == 1 then out[#out + 1] = pid end
  end
  return out
end

-- ===== 名字编解码：7 × 3 字节 = 21 字节 UTF-8 =====
local function utf8Cut(s, maxBytes)
  if #s <= maxBytes then return s end
  local i = maxBytes
  while i > 1 do
    local nxt = s:byte(i + 1)
    if nxt and nxt >= 0x80 and nxt <= 0xBF then i = i - 1 else break end
  end
  return s:sub(1, i)
end
M.encodeName = function(str)
  str = utf8Cut(tostring(str or ''), 21)
  local out = {}
  for w = 1, 7 do
    local i = (w - 1) * 3
    local b1, b2, b3 = str:byte(i + 1), str:byte(i + 2), str:byte(i + 3)
    out[w] = (b1 or 0) | ((b2 or 0) << 8) | ((b3 or 0) << 16)
  end
  return out
end
M.decodeNameWords = function(words)
  local chunks = {}
  for w = 1, 7 do
    local v = tonumber(words and words[w]) or 0
    chunks[w] = string.char(v & 255, (v >> 8) & 255, (v >> 16) & 255)
  end
  return (table.concat(chunks):gsub('%z+$', ''))
end
M.pktName = function(str)
  local w = M.encodeName(str)
  return { a = w[1], b = w[2], c = w[3], d = w[4], e = w[5], f = w[6], g = w[7] }
end
M.nameFromPkt = function(pkt)
  if type(pkt) ~= 'table' then return '' end
  return M.decodeNameWords({ pkt.a, pkt.b, pkt.c, pkt.d, pkt.e, pkt.f, pkt.g })
end

-- ===== 通用包构造 =====
M.pkt = function(from, seq, kind, a, b, c, d, e, f, g)
  return { from = tonumber(from) or 0, seq = tonumber(seq) or 0, kind = tonumber(kind) or 0,
    a = tonumber(a) or 0, b = tonumber(b) or 0, c = tonumber(c) or 0, d = tonumber(d) or 0,
    e = tonumber(e) or 0, f = tonumber(f) or 0, g = tonumber(g) or 0 }
end

-- ===== 快照位布局（唯一真源；server 照抄）=====
-- META.b: matchId[0,5) round[5,10) stage[10,13) mode[13,14) host[14,19) left[19,25) timeout[25,27)
M.packMeta = function(f)
  f = f or {}
  local nPlayers = tonumber(f.nPlayers) or #(f.players or {})
  local nMembers = tonumber(f.nMembers) or #(f.members or {})
  local nSpectators = tonumber(f.nSpectators)
  if nSpectators == nil then
    nSpectators = 0
    for i = 1, #(f.members or {}) do
      if (f.members[i].activity or 0) == M.ACT.SPECTATE then nSpectators = nSpectators + 1 end
    end
  end
  local pendingJoinCount = tonumber(f.pendingJoinCount)
  if pendingJoinCount == nil then pendingJoinCount = #M.pidList(f.pendingJoinMask or 0) end
  local b = put(0, 0, 5, f.matchId or 0)
  b = put(b, 5, 5, f.round or 0)
  b = put(b, 10, 3, f.stage or 0)
  b = put(b, 13, 1, f.mode or 0)
  b = put(b, 14, 5, f.host or 0)
  b = put(b, 19, 6, math.floor(tonumber(f.left) or 0))
  b = put(b, 25, 2, f.timeout or 0)
  local cc = put(0, 0, 4, f.coopVotes or 0)
  cc = put(cc, 4, 4, f.pvpVotes or 0)
  cc = put(cc, 8, 4, nPlayers)
  cc = put(cc, 12, 5, nSpectators)
  cc = put(cc, 17, 5, nMembers)
  cc = put(cc, 22, 4, pendingJoinCount)
  return {
    { kind = M.KS.META, b = b, c = cc, d = f.readyMask or 0, e = f.restartMask or 0,
      f = f.backMask or 0, g = f.nextRoundMask or 0 },
  }
end

M.unpackMeta = function(w)
  w = w or {}
  local b, cc, d, e, f, g = w.b or 0, w.c or 0, w.d or 0, w.e or 0, w.f or 0, w.g or 0
  return {
    matchId = M.bits(b, 0, 5), round = M.bits(b, 5, 5), stage = M.bits(b, 10, 3),
    mode = M.bits(b, 13, 1), host = M.bits(b, 14, 5), left = M.bits(b, 19, 6),
    timeout = M.bits(b, 25, 2),
    coopVotes = M.bits(cc, 0, 4), pvpVotes = M.bits(cc, 4, 4),
    nPlayers = M.bits(cc, 8, 4), nSpectators = M.bits(cc, 12, 5),
    nMembers = M.bits(cc, 17, 5), pendingJoinCount = M.bits(cc, 22, 4),
    readyMask = d & 0xFFFF, restartMask = e & 0xFFFF, backMask = f & 0xFFFF,
    nextRoundMask = g & 0xFFFF,
  }
end

M.packPlayers = function(list)
  local b, c = 0, 0
  list = list or {}
  for i = 1, 6 do b = put(b, (i - 1) * 5, 5, list[i] or 0) end
  for i = 7, 8 do c = put(c, (i - 7) * 5, 5, list[i] or 0) end
  return { kind = M.KS.PLAYERS, b = b, c = c, d = 0, e = 0, f = 0, g = 0 }
end
M.unpackPlayers = function(w, n)
  w = w or {}
  local out = {}
  for i = 1, 6 do out[#out + 1] = M.bits(w.b or 0, (i - 1) * 5, 5) end
  for i = 7, 8 do out[#out + 1] = M.bits(w.c or 0, (i - 7) * 5, 5) end
  -- 截到 n（若 n 缺省，去掉尾部 0）
  if n then
    local cut = {}
    for i = 1, math.min(n, 8) do cut[i] = out[i] end
    return cut
  end
  while #out > 0 and out[#out] == 0 do out[#out] = nil end
  return out
end

M.packMembers = function(members)
  local words = { 0, 0, 0, 0 }
  for i = 1, math.min(#(members or {}), 16) do
    local m = members[i]
    local entry = ((tonumber(m.id) or 0) & 31) | (((tonumber(m.activity) or 0) & 3) << 5)
    local wi = math.floor((i - 1) / 4) + 1   -- 4 项 × 7 bit = 28 bit/字
    local off = ((i - 1) % 4) * 7
    words[wi] = words[wi] | (entry << off)
  end
  return { kind = M.KS.MEMBERS, b = words[1], c = words[2], d = words[3], e = words[4],
    f = 0, g = 0 }
end
M.unpackMembers = function(w, n)
  w = w or {}
  local words = { w.b or 0, w.c or 0, w.d or 0, w.e or 0 }
  local out = {}
  n = tonumber(n) or 16
  for i = 1, math.min(n, 16) do
    local wi = math.floor((i - 1) / 4) + 1
    local off = ((i - 1) % 4) * 7
    local entry = (words[wi] >> off) & 0x7F
    local id = entry & 31
    local act = (entry >> 5) & 3
    if id > 0 then out[#out + 1] = { id = id, activity = act } end
  end
  return out
end

M.packAux = function(f)
  f = f or {}
  local b = (f.pendingJoinMask or 0) & 0xFFFF
  local c = (f.lastTeamMask or 0) & 0xFFFF
  -- e = myGuideMask（按收件人不同；server 按成就 7/8/9 查询；1 全控/2 行动手/4 旋转手）
  return { kind = M.KS.AUX, b = b, c = c, d = f.flags or 0,
    e = (f.guideMask or 0) & 7, f = 0, g = 0 }
end
M.unpackAux = function(w)
  w = w or {}
  return { pendingJoinMask = (w.b or 0) & 0xFFFF, lastTeamMask = (w.c or 0) & 0xFFFF,
    flags = w.d or 0, guideMask = (w.e or 0) & 7 }
end

-- 把 4 个部分（每项 {kind=,b=..}）编码成带版本的四包（server 打包参考 / 测试用）
M.snapshotPackets = function(version, parts)
  local out = {}
  local meta = M.packMeta(parts)[1]
  local play = M.packPlayers(parts.players or {})
  local mem = M.packMembers(parts.members or {})
  local aux = M.packAux(parts)
  for _, w in ipairs({ meta, play, mem, aux }) do
    out[#out + 1] = M.pkt(0, 0, w.kind, version, w.b, w.c, w.d, w.e, w.f, w.g)
  end
  return out
end

-- 由四包原文（{[60]={b=..}, ...}）解出一帧纯数据
M.unpackSnapshot = function(parts)
  parts = parts or {}
  local meta = M.unpackMeta(parts[M.KS.META] or {})
  local play = parts[M.KS.PLAYERS] or {}
  local mem = parts[M.KS.MEMBERS] or {}
  local aux = M.unpackAux(parts[M.KS.AUX] or {})
  local players = M.unpackPlayers(play, meta.nPlayers)
  -- 去掉尾部 0（防 server nPlayers 偏大）
  while #players > 0 and players[#players] == 0 do players[#players] = nil end
  local members = M.unpackMembers(mem, meta.nMembers)
  local f = {}
  for k, v in pairs(meta) do f[k] = v end
  f.players = players
  f.members = members
  f.pendingJoinMask = aux.pendingJoinMask
  f.lastTeamMask = aux.lastTeamMask
  f.flags = aux.flags
  f.guideMask = aux.guideMask
  f.stageName = M.STAGE_NAME[f.stage] or 'NONE'
  return f
end

-- 动作/事件字段约定（客户端组包用；测试与 server 对齐）：
--   OPEN:      a=mode
--   JOIN:      a=matchId, b=0 玩家/1 观战
--   LEAVE:     a=matchId
--   INVITE:    a=targetScope, b=targetPid(指定时), c=matchId, d=kind, e=inviteId(1..15，客户端生成；server 沿用为 64/65 的 a；冲突/满 4 槽 → REJECT(45,10))
--   INVITE_RESP: a=inviteId, b=0/1/2, c=matchId
--   INVITE_RESP(b=3): a=inviteId, b=3, c=matchId  （发起方取消邀请，不单独占 kind）
--   PICK:      a=matchId, b=modeVote(0/1/2), c=teamPref(0/1/2), d=rolePref(0/1/2), e=round
--   READY:     a=matchId, b=ready(1/0), c=round
--   START:     a=matchId, b=1, c=round
--   RESTART:   a=matchId, b=1/0, c=round
--   BACK:      a=matchId, b=1/0, c=round
--   NEXT_ROUND:a=1/0, b=matchId, c=round
-- 动作包统一带 from=自己、seq=单调序号（由 scr_room 填）。

-- ===== 队伍/组/职责推导（唯一口径）=====
-- 输入：players 有序列表。合作前 3 人独控，7 人起第 4 块。对抗每队最多 2 块。
-- 输出：{ groups = { {index, team, mode='pair'|'solo', players={...}, roles={[pid]=..}}, ... },
--         byPlayer = { [pid] = { team, group, role='action'|'rotate'|'solo', mate, solo } } }
M.assignments = function(players, mode)
  players = players or {}
  mode = (tonumber(mode) == 1) and 1 or 0
  local n = #players
  local groups, byPlayer = {}, {}
  local gidx = 0
  local function addList(team, list)
    local cap=mode==1 and 2 or #list>=7 and 4 or 3
    local doubles=math.max(0,#list-cap)
    local i = 1
    while i <= #list do
      local a = list[i]
      local b = i<=doubles*2 and list[i+1] or nil
      gidx = gidx + 1
      local g = { index = gidx, team = team, mode = b and 'pair' or 'solo', players = {}, roles = {} }
      g.players[1] = a
      if b then
        g.players[2] = b
        g.roles[a] = 'action'
        g.roles[b] = 'rotate'
        byPlayer[a] = { team = team, group = gidx, role = 'action', mate = b, solo = false }
        byPlayer[b] = { team = team, group = gidx, role = 'rotate', mate = a, solo = false }
      else
        g.roles[a] = 'solo'
        byPlayer[a] = { team = team, group = gidx, role = 'solo', mate = 0, solo = true }
      end
      groups[#groups + 1] = g
      i = i + (b and 2 or 1)
    end
  end
  -- 前半队1后半队2（合作全是队1）
  local n1
  if mode == 1 then
    n1 = math.floor(n / 2)
    if n < 2 then n1 = n end
  else
    n1 = n
  end
  local team1, team2 = {}, {}
  for i = 1, n1 do team1[#team1 + 1] = players[i] end
  for i = n1 + 1, n do team2[#team2 + 1] = players[i] end
  addList(1, team1)
  addList(2, team2)
  return { groups = groups, byPlayer = byPlayer, mode = mode, team1Count = n1,
    team2Count = n - n1 }
end

-- 玩家在 match 中的身份（不含分组也可判）；无 match/不在 players → nil
M.whoAmI = function(players, mode, pid)
  local a = M.assignments(players, mode)
  return a.byPlayer[pid], a
end

-- 队内排序参考算法（PICK 后 server 可用；客户端只显示 server 给的有序 players）
local function sortTeam(team, picks)
  local m = #team
  if m <= 1 then return M.copyList(team) end
  local oddSlots, evenSlots = {}, {}
  for i = 1, m do
    if i % 2 == 1 then oddSlots[#oddSlots + 1] = i else evenSlots[#evenSlots + 1] = i end
  end
  local rot, act, auto = {}, {}, {}
  for _, pid in ipairs(team) do
    local r = tonumber((picks[pid] or {}).rolePref) or 0
    if r == 2 then rot[#rot + 1] = pid
    elseif r == 1 then act[#act + 1] = pid
    else auto[#auto + 1] = pid end
  end
  local out, overflow = {}, {}
  local function place(list, slots)
    for _, pid in ipairs(list) do
      local s = table.remove(slots, 1)
      if s then out[s] = pid else overflow[#overflow + 1] = pid end
    end
  end
  place(rot, evenSlots)
  place(act, oddSlots)
  local function fill(list)
    for _, pid in ipairs(list) do
      local done = false
      for i = 1, m do
        if out[i] == nil then out[i] = pid done = true break end
      end
      if not done then overflow[#overflow + 1] = pid end
    end
  end
  -- 溢出偏好排 auto 后（server task-8：同队 rolePref 超额时先让自动位补空，再落溢出偏好；并列按输入序=玩家号升序）
  fill(auto)
  fill(overflow)
  for i = 1, m do if out[i] == nil then out[i] = team[i] end end
  return out
end

M.sortTeam = sortTeam
M.arrangePlayers = function(players, mode, picks)
  players = players or {}
  picks = picks or {}
  local n = #players
  if n == 0 then return {} end
  -- 同优先级取玩家号升序（server task-8 口径）：先按 pid 升序再分队列/分槽，结果与输入顺序无关
  players = M.copyList(players)
  table.sort(players)
  mode = (tonumber(mode) == 1) and 1 or 0
  if mode == 0 then
    return sortTeam(M.copyList(players), picks)
  end
  local n1 = math.floor(n / 2)
  if n < 2 then n1 = n end
  local team1, team2, auto = {}, {}, {}
  for _, pid in ipairs(players) do
    local tp = tonumber((picks[pid] or {}).teamPref) or 0
    if tp == 1 then team1[#team1 + 1] = pid
    elseif tp == 2 then team2[#team2 + 1] = pid
    else auto[#auto + 1] = pid end
  end
  for _, pid in ipairs(auto) do
    if #team1 < n1 then team1[#team1 + 1] = pid else team2[#team2 + 1] = pid end
  end
  -- 显式选队超额时把末尾移到另一队，保证人数平衡
  while #team1 > n1 and #team1 > 0 do
    team2[#team2 + 1] = table.remove(team1)
  end
  while #team2 > n - n1 and #team2 > 0 do
    team1[#team1 + 1] = table.remove(team2)
  end
  local out = {}
  for _, pid in ipairs(sortTeam(team1, picks)) do out[#out + 1] = pid end
  for _, pid in ipairs(sortTeam(team2, picks)) do out[#out + 1] = pid end
  return out
end

-- ===== 名字表与 match 对象 =====
M.PLACEHOLDER_NAME = function(pid) return 'P' .. tostring(tonumber(pid) or 0) end

-- names: { [pid] = 字符串 }；缺省 'P<号>'
-- 点路径解析（copy 兜底用；数字段同时试字符串与数字键）
M.resolve = function(copy, path)
  local cur = copy
  if type(path) ~= 'string' then return nil end
  for part in string.gmatch(path, '[^.]+') do
    if type(cur) ~= 'table' then return nil end
    local v = cur[part]
    if v == nil and tonumber(part) then v = cur[tonumber(part)] end
    cur = v
  end
  return cur
end

M.displayName = function(names, pid)
  local s = names and names[pid]
  if type(s) == 'string' and s ~= '' then return s end
  return M.PLACEHOLDER_NAME(pid)
end

-- 由一帧快照 + 名字缓存构造统一 match 对象（stage 字符串；players 无空洞）
M.buildMatch = function(frame, names)
  if not frame or (tonumber(frame.matchId) or 0) <= 0 then return nil end
  names = names or {}
  local players = M.copyList(frame.players or {})
  local stages = M.STAGE_NAME[frame.stage] or 'NONE'
  local mode = (tonumber(frame.mode) == 1) and 1 or 0
  local a = M.assignments(players, mode)
  local ready, pnames = {}, {}
  for _, pid in ipairs(players) do
    ready[pid] = (M.bit(frame.readyMask or 0, pid - 1) == 1)
    pnames[pid] = M.displayName(names, pid)
  end
  for _, m in ipairs(frame.members or {}) do
    if pnames[m.id] == nil then pnames[m.id] = M.displayName(names, m.id) end
  end
  local spectators = {}
  for _, m in ipairs(frame.members or {}) do
    if m.activity == M.ACT.SPECTATE then spectators[#spectators + 1] = m.id end
  end
  local m = {
    id = frame.matchId, round = frame.round or 1, mode = mode, host = frame.host or 0,
    players = players, names = pnames, ready = ready,
    left = math.floor(tonumber(frame.left) or 0),
    stage = stages, stageNo = frame.stage or 0,
    votes = { coop = frame.coopVotes or 0, pvp = frame.pvpVotes or 0 },
    timeout = frame.timeout or 0,
    spectators = spectators,
    nextRound = { mask = frame.nextRoundMask or 0, list = M.pidList(frame.nextRoundMask or 0) },
    pendingJoin = { mask = frame.pendingJoinMask or 0,
      list = M.pidList(frame.pendingJoinMask or 0) },
    lastTeamMask = frame.lastTeamMask or 0,
    flags = frame.flags or 0,
    groups = a.groups, assignments = a.byPlayer,
  }
  return m
end

-- 结算投票/观战申请等（依赖于 self，故单独构造）
M.decorateMatch = function(match, frame, selfPid)
  if not match then return nil end
  local function maskInfo(mask, need)
    local list, agree = {}, {}
    for _, pid in ipairs(match.players) do
      if M.bit(mask or 0, pid - 1) == 1 then
        agree[pid] = true
        list[#list + 1] = pid
      end
    end
    need = tonumber(need) or #match.players
    if need < 1 then need = 1 end
    local remaining = {}
    for _, pid in ipairs(match.players) do
      if not agree[pid] then remaining[#remaining + 1] = pid end
    end
    return { mask = mask or 0, list = list, agree = agree, count = #list,
      need = need, mine = (agree[selfPid] == true),
      passed = #list >= need, remaining = remaining }
  end
  -- 40 RESTART：SETTLE 且全员同意（need = nPlayers）；51 BACK：PLAY/RUN/SETTLE 且超过半数同意
  -- （need = floor(nPlayers/2)+1，v2.3 旧规则；通过即解散回房间）。
  local n = #(match.players or {})
  match.restart = maskInfo(frame and frame.restartMask or 0, n)
  match.back = maskInfo(frame and frame.backMask or 0, math.floor(n / 2) + 1)
  if selfPid then
    match.readyCount = 0
    match.readyList, match.waiting = {}, {}
    for _, pid in ipairs(match.players) do
      local entry = { id = pid, name = match.names[pid] or M.PLACEHOLDER_NAME(pid),
        ready = match.ready[pid] == true,
        role = (match.assignments[pid] or {}).role, team = (match.assignments[pid] or {}).team,
        group = (match.assignments[pid] or {}).group,
        isMe = (pid == selfPid) }
      if entry.ready then
        match.readyCount = match.readyCount + 1
        match.readyList[#match.readyList + 1] = entry
      else
        match.waiting[#match.waiting + 1] = entry
      end
    end
    -- 观战/申请下一局状态
    match.nextRound.mine = M.bit(match.nextRound.mask, selfPid - 1) == 1
    match.nextRound.names = {}
    for _, pid in ipairs(match.nextRound.list) do
      match.nextRound.names[#match.nextRound.names + 1] = match.names[pid] or M.PLACEHOLDER_NAME(pid)
    end
    match.pendingJoin.names = {}
    for _, pid in ipairs(match.pendingJoin.list) do
      match.pendingJoin.names[#match.pendingJoin.names + 1] = match.names[pid] or M.PLACEHOLDER_NAME(pid)
    end
    match.me = match.assignments[selfPid]
    match.isPlayer = match.assignments[selfPid] ~= nil
  end
  return match
end

M.new = function(spec)
  spec = spec or {}
  local C = {}
  for k, v in pairs(M) do
    if k ~= 'new' then C[k] = v end
  end
  C.spec = spec
  return C
end

return M
