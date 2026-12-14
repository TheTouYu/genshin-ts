--[[==========================================================================
 tests-lua/sync_v14_test.lua —— v14 比赛网络层（core_arena_wire + scr_arena）验收
 ----------------------------------------------------------------------------
 跑法：cd E:/h/genshin-ts/workspace/tetris && E:/tools/lua53/lua53.exe tests-lua/sync_v14_test.lua
 范围：
   A. 线协议 codec 单测（10/12/14/16 列行、30bit 块、组 HUD、GHOST、事件、END/SETTLE、社交 53/54/69/70；
      与 court 的 scr_social.M.encode/decode 交叉核对）
   B. 真实模块端到端：core_arena（真实比赛引擎）+ core_arena_wire + scr_arena（真实同步控制器）+
      本地服务端中继模型（按 server 2026-12-14 确认的 kind/路由/过滤/轮次/结束规则，异步一帧延迟）：
        · 8 端 3v3（6 参赛 + 1 观战 + 1 单机旁观）全流程
        · 8 端 4 对合作（16 列宽盘 + AI 盘）含技能/全控/落点/事件
        · 8 端 4v4 全覆盖输入与社交团队隔离
        · 1v1 真实顶死 → winner/END/SETTLE/观战结果
        · 丢包缺口→RESYNC→FULL、FULL 中丢行、失联静默重请、断线离线接管→重连（seq 重置）
        · 旧场/旧轮/旧 seq/自回显/伪造发送者丢弃；第二场请求被拒且当前局零改动；
          同局重开 round+1 与连续重组（新 matchId/host）
        · 结束上报 SETTLE（服务端只认首次 RUN→SETTLE、重复/旧轮忽略）+ stage SETTLE 收尾
   C. 负载预算：测 host 发包/服务端转发/单端收包速率与 FULL 突发包数，断言预算上限并打印。

 边界：中继模型是本地白盒（不执行真实服务端节点图）；真机/真实图由 lead 验收。
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local P_MOD = load('lua/tetris/core_pieces.lua')
local BM = load('lua/tetris/core_board.lua')
local RNG = load('lua/tetris/core_rng.lua')
local SK = load('lua/tetris/core_mp_skill.lua')
local AB = load('lua/tetris/core_arena_board.lua')
local ARENA = load('lua/tetris/core_arena.lua')
local WIRE = load('lua/tetris/core_arena_wire.lua')
local W = WIRE.new { config = CFG }
local SYNC = load('lua/tetris/scr_arena.lua')
local SS = load('lua/tetris/scr_social.lua')

local pass, fail = 0, 0
local function ok(cond, label, detail)
  if cond then pass = pass + 1
  else fail = fail + 1; print('FAIL ' .. label .. (detail ~= nil and (' :: ' .. tostring(detail)) or '')) end
end
local function eq(a, b, label)
  ok(a == b, label, 'got=' .. tostring(a) .. ' want=' .. tostring(b))
end
local function copy(t)
  local o = {}
  if type(t) == 'table' then for i = 1, #t do o[i] = t[i] end end
  return o
end
local function round1(v) if type(v) ~= 'number' then return v end return math.floor(v * 10 + 0.5) / 10 end
local function arenaSpec()
  return { pieces = P_MOD.new { shapes = CFG.SHAPES, cols = CFG.COLS }, boardModule = BM,
    rngModule = RNG, skill = SK, arenaBoard = AB, num = CFG.NUM, garbageColor = CFG.COL_GRAY,
    seed = 20261214, matchSeconds = 60, aiLevel = 2 }
end

-- ==========================================================================
-- A. 线协议 codec 单测
-- ==========================================================================
local function testCodec()
  local shapes = CFG.SHAPES
  -- 行：10/12/14/16 列，含空/七色/垃圾灰
  for _, cols in ipairs({ 10, 12, 14, 16 }) do
    local row, exp = {}, {}
    for c = 1, cols do
      local v
      if c == 1 or c == cols then v = 0
      elseif c == 2 then v = CFG.COL_GRAY
      else v = shapes[W.NAME_ORDER[((c - 2) % 7) + 1]].color end
      row[c] = v
      exp[c] = v
    end
    local word = W.rowWord(row, cols)
    local back = W.rowFromWord(word, cols)
    local same = (#back == cols)
    for c = 1, cols do if back[c] ~= exp[c] then same = false end end
    ok(same, 'wire row roundtrip cols=' .. cols)
    local ch = W.rowChunksFromWord(word, cols)
    eq(#ch, math.ceil(cols * 4 / 22), 'row chunk count cols=' .. cols)
    local back2 = W.rowFromChunks(ch, cols)
    local same2 = true
    for c = 1, cols do if back2[c] ~= exp[c] then same2 = false end end
    ok(same2, 'row chunks roundtrip cols=' .. cols)
    for k = 1, #ch do ok(ch[k] >= 0 and ch[k] < 2 ^ 22, 'row chunk fits 22bit') end
  end
  -- ROW 子包：窄盘 2 行/包、宽盘 1 行/包
  local w1 = W.rowWord({ shapes.T.color, 0, shapes.I.color, 0, shapes.O.color, 0, 0, 0, 0, CFG.COL_GRAY }, 10)
  local w2 = W.rowWord({ 0, shapes.L.color, 0, shapes.J.color, 0, 0, 0, shapes.Z.color, 0, 0 }, 10)
  local c, d, e, f, g = W.packRowSub(1, 18, { w1, w2 }, 10)
  local u = W.unpackRowSub(c, d, e, f, g, 10)
  eq(u.board, 1, 'rowSub board'); eq(u.start, 18, 'rowSub start'); eq(u.count, 2, 'rowSub count')
  eq(u.rows[18][1], shapes.T.color, 'rowSub row18 col1'); eq(u.rows[19][2], shapes.L.color, 'rowSub row19 col2')
  eq(u.rows[19][10], 0, 'rowSub row19 col10')
  local w3 = 0; for cc = 1, 16 do w3 = w3 | (((cc % 9) & 15) << ((cc - 1) * 4)) end
  local c2, d2, e2, f2, g2 = W.packRowSub(2, 20, { w3 }, 16)
  local u2 = W.unpackRowSub(c2, d2, e2, f2, g2, 16)
  eq(u2.board, 2, 'wide rowSub board'); eq(u2.start, 20, 'wide rowSub start'); eq(u2.count, 1, 'wide rowSub count')
  eq(u2.rows[20][16], W.idColor((16 % 9) & 15), 'wide rowSub col16')
  -- 块：30bit，x=15/y=19、rot=3、I 横/竖（boxCells 1-based）
  local piece = { name = 'O', x = 15, y = 19, rot = 3, boxCells = { { 1, 1 }, { 1, 2 }, { 2, 1 }, { 2, 2 } } }
  local pw = W.packPiece(piece)
  ok(pw >= 0 and pw < 2 ^ 30, 'piece word fits 30bit', pw)
  local up = W.unpackPiece(pw)
  eq(up.name, 'O', 'piece name'); eq(up.x, 15, 'piece x'); eq(up.y, 19, 'piece y'); eq(up.rot, 3, 'piece rot')
  eq(up.cells[4].col, 16, 'piece abs col'); eq(up.cells[4].row, 20, 'piece abs row')
  eq(up.boxCells[2].dr, 1, 'piece box dr'); eq(up.boxCells[2].dc, 2, 'piece box dc')
  eq(up.color, shapes.O.color, 'piece color')
  local ip = { name = 'I', x = 13, y = 19, rot = 0, boxCells = { { 2, 1 }, { 2, 2 }, { 2, 3 }, { 2, 4 } } }
  local iu = W.unpackPiece(W.packPiece(ip))
  eq(iu.x, 13, 'I x'); eq(iu.cells[4].col, 16, 'I top-right col'); eq(iu.cells[4].row, 20, 'I row')
  -- 组 HUD：双人组全字段 / AI 组 / 单人组
  local gd = { id = 2, board = 1, slot = 2, team = 1, role = 'double', players = { 3, 7 },
    active = true, offline = false, fullControl = false, waitingSpawn = false, topout = false,
    canHold = true, score = 123456, lines = 123, level = 12, combo = 7, b2b = true, charge = 40,
    cd = 17.3, skillLeft = 10.4, skillDuration = 10.4, holdName = 'I', nextName = 'L' }
  local gc, gd2, ge, gf, gg = W.packGroup(gd, 2, 1)
  local ug = W.unpackGroup(gc, gd2, ge, gf, gg)
  eq(ug.id, 2, 'group id'); eq(ug.board, 1, 'group board'); eq(ug.slot, 2, 'group slot'); eq(ug.colorIdx, 2, 'group colorIdx=slot')
  eq(ug.role, 'double', 'group role'); eq(ug.players[1], 3, 'group p1'); eq(ug.players[2], 7, 'group p2')
  eq(ug.score, 123456, 'group score'); eq(ug.lines, 123, 'group lines'); eq(ug.level, 12, 'group level')
  eq(ug.combo, 7, 'group combo'); eq(ug.b2b, true, 'group b2b'); eq(ug.charge, 40, 'group charge')
  eq(ug.cd, 17.3, 'group cd'); eq(ug.skillLeft, 10.4, 'group skillLeft'); eq(ug.skillDuration, 10.4, 'group skillDuration')
  eq(ug.holdName, 'I', 'group holdName'); eq(ug.nextName, 'L', 'group nextName'); eq(ug.canHold, true, 'group canHold')
  eq(ug.active, true, 'group active'); eq(ug.offline, false, 'group offline'); eq(ug.topout, false, 'group topout')
  local gai = { id = 5, board = 2, slot = 1, team = 2, role = 'single', isAI = true, players = {},
    active = true, offline = false, fullControl = true, waitingSpawn = false, topout = false, canHold = false,
    score = 0, lines = 0, level = 1, combo = 0, b2b = false, charge = 0, cd = 0, skillLeft = 0, skillDuration = 0 }
  local ac, ad, ae, af, ag = W.packGroup(gai, 1, 2)
  local ua = W.unpackGroup(ac, ad, ae, af, ag)
  eq(ua.isAI, true, 'AI group isAI'); eq(ua.board, 2, 'AI group board'); eq(ua.team, 2, 'AI group team=2')
  eq(ua.role, 'single', 'AI group role'); eq(#ua.players, 0, 'AI group no players'); eq(ua.fullControl, true, 'AI fullControl')
  eq(ua.ghost, nil, 'group packet carries no ghost')
  -- GHOST 子包
  local hc, hd, he = W.packGhostSub(1, { [1] = { x = 3, y = 10 }, [3] = { x = 16, y = 20 } })
  local uh = W.unpackGhostSub(hc, hd, he)
  eq(uh.board, 1, 'ghost board'); eq(uh.mask, 5, 'ghost mask')
  eq(uh.ghosts[1].x, 3, 'ghost1 x'); eq(uh.ghosts[1].y, 10, 'ghost1 y')
  eq(uh.ghosts[3].x, 16, 'ghost3 x'); eq(uh.ghosts[3].y, 20, 'ghost3 y'); eq(uh.ghosts[2], nil, 'ghost2 nil')
  -- 时钟 / FULL 头
  local cl = W.unpackClockSub(W.packClockSub(123.4, 180))
  eq(cl.left, 123.4, 'clock left'); eq(cl.limit, 180, 'clock limit')
  local fc, fd = W.packFullHeader(16, 10, 20, 20, 179.9, 180)
  local fh = W.unpackFullHeader(fc, fd)
  eq(fh.cols[1], 16, 'full cols1'); eq(fh.cols[2], 10, 'full cols2'); eq(fh.clock.left, 179.9, 'full clock left'); eq(fh.clock.limit, 180, 'full clock limit')
  -- 事件
  local ev, ed, ee, ef, eg = W.packEventSub({ type = 'clear', board = 2, group = 3, n = 2, rows = { 18, 19 }, combo = 1, score = 300 })
  local ue = W.unpackEventSub(ev, ed, ee, ef, eg)
  eq(ue.type, 'clear', 'ev clear type'); eq(ue.board, 2, 'ev clear board'); eq(ue.group, 3, 'ev clear group')
  eq(ue.n, 2, 'ev clear n'); eq(ue.rowsMask, (1 << 17) | (1 << 18), 'ev clear rowsMask'); eq(ue.score, 300, 'ev clear score')
  local gv, gd3, ge3, gf3, gg3 = W.packEventSub({ type = 'garbage', board = 1, n = 2, kind = 'send', from = 5, holes = { 1, 3 } })
  local ugv = W.unpackEventSub(gv, gd3, ge3, gf3, gg3)
  eq(ugv.type, 'garbage', 'ev garbage type'); eq(ugv.n, 2, 'ev garbage n'); eq(ugv.kind, 'send', 'ev garbage kind'); eq(ugv.from, 5, 'ev garbage from'); eq(ugv.holesMask, (1 << 0) | (1 << 2), 'ev garbage holes')
  local sv, sd, se, sf, sg = W.packEventSub({ type = 'skill', board = 1, group = 1, cast = true, removed = 2, duration = 10.04, left = 5.5 })
  local usv = W.unpackEventSub(sv, sd, se, sf, sg)
  eq(usv.type, 'skill', 'ev skill type'); eq(usv.cast, true, 'ev skill cast'); eq(usv.removed, 2, 'ev skill removed'); eq(round1(usv.duration), 10, 'ev skill duration')
  local ov, od, oe, of, og = W.packEventSub({ type = 'offline', player = 7, group = 3, takeover = true })
  local uov = W.unpackEventSub(ov, od, oe, of, og)
  eq(uov.type, 'offline', 'ev offline type'); eq(uov.player, 7, 'ev offline player'); eq(uov.group, 3, 'ev offline group'); eq(uov.takeover, true, 'ev offline takeover')
  local hv, hd4, he4, hf4, hg4 = W.packEventSub({ type = 'hold', board = 1, group = 1, inName = 'T', outName = 'I' })
  local uhv = W.unpackEventSub(hv, hd4, he4, hf4, hg4)
  eq(uhv.type, 'hold', 'ev hold type'); eq(uhv.inName, 'T', 'ev hold in'); eq(uhv.outName, 'I', 'ev hold out')
  -- END / SETTLE
  local ec, ed2, ee2, ef2, eg2 = W.packEnd({ winner = 2, reason = 'topout', board = 1, at = 42.5 }, { score1 = 1234, score2 = 5678, lines1 = 10, lines2 = 20 })
  local uen = W.unpackEnd(ec, ed2, ee2, ef2, eg2)
  eq(uen.winner, 2, 'end winner'); eq(uen.reason, 'topout', 'end reason'); eq(uen.board, 1, 'end board'); eq(uen.at, 42.5, 'end at')
  eq(uen.score1, 1234, 'end score1'); eq(uen.score2, 5678, 'end score2'); eq(uen.lines1, 10, 'end lines1'); eq(uen.lines2, 20, 'end lines2')
  local dc, dd, de, df, dg = W.packEnd({ winner = nil, reason = 'draw', at = 0 })
  local ud = W.unpackEnd(dc, dd, de, df, dg)
  eq(ud.winner, nil, 'end draw winner nil'); eq(ud.reason, 'draw', 'end draw reason')
  local sc, sd2, se2, sf2, sg2 = W.packSettle({ winner = 1, reason = 'time', board = 2, at = 60 }, { score1 = 1000, score2 = 900 })
  local us = W.unpackSettle(sc, sd2, se2, sf2, sg2)
  eq(us.winner, 1, 'settle winner'); eq(us.reason, 'time', 'settle reason'); eq(us.board, 2, 'settle board'); eq(us.at, 60, 'settle at')
  eq(us.score1, 1000, 'settle score1'); eq(us.score2, 900, 'settle score2')
  -- 社交：与 court 的 scr_social.M.encode/decode 交叉核对
  local sw_mark = SS.encode({ type = 'mark', board = 2, col = 5, row = 0, group = 4, round = 7 })
  local m1, m2, m3, m4, m5 = W.packSocialC2S({ type = 'mark', board = 2, col = 5, row = 0, group = 4 })
  eq(m1, 53, 'soc mark kind'); eq(m2, sw_mark.kind == 53 and sw_mark.a or -1, 'soc mark a=board match court')
  eq(m2, 2, 'soc mark board'); eq(m3, 5, 'soc mark col'); eq(m4, 0, 'soc mark row'); eq(m5, 4, 'soc mark group')
  eq(sw_mark.e, 7, 'soc mark e=round (court encode)')
  local sw_emote = SS.encode({ type = 'emote', msgId = 'nice', kind = 'praise' })
  local e1, e2, e3 = W.packSocialC2S({ type = 'emote', kind = 'praise', msgId = 'nice' })
  eq(e1, 54, 'soc emote kind'); eq(e2, sw_emote.a, 'soc emote a=kindCode match court'); eq(e3, sw_emote.b, 'soc emote b=msgCode match court')
  eq(e2, 2, 'soc emote kindCode praise=2'); eq(e3, 3, 'soc emote msgCode nice=3')
  local d69 = SS.decode(69, 7, 1, 5, 12, 2, 0, 0)
  local u69 = W.unpackSocialS2C(69, 7, 1, 5, 12, 2, 0)
  eq(u69.type, 'mark', 's2c69 type'); eq(u69.from, d69.from, 's2c69 from'); eq(u69.board, d69.board, 's2c69 board')
  eq(u69.col, d69.col, 's2c69 col'); eq(u69.row, d69.row, 's2c69 row'); eq(u69.group, d69.group, 's2c69 group')
  local d70 = SS.decode(70, 7, 2, 3, 0, 0, 0, 0)
  local u70 = W.unpackSocialS2C(70, 7, 2, 3, 0, 0, 0, 0)
  eq(u70.type, 'emote', 's2c70 type'); eq(u70.from, 7, 's2c70 from'); eq(u70.kind, d70.kind, 's2c70 kind'); eq(u70.msgId, d70.msgId, 's2c70 msgId')
  -- kind 分类
  for _, k in ipairs({ 30, 31, 32, 33, 36, 20 }) do ok(W.isMatchKind(k), 'isMatchKind ' .. k) end
  for _, k in ipairs({ 34, 35, 53, 54, 69, 70, 40, 60, 52 }) do ok(not W.isMatchKind(k), 'not matchKind ' .. k) end
  for _, k in ipairs({ 53, 54, 69, 70 }) do ok(W.isSocialKind(k), 'isSocialKind ' .. k) end
  -- 所有打包字在 31 位以内
  local words = { pw, gc, gd2, ge, gf, gg, hc, hd, he, fc, fd, ec, ed2, ee2, ef2, eg2 }
  local maxw = 0
  for _, wv in ipairs(words) do if wv > maxw then maxw = wv end end
  ok(maxw <= 0x7FFFFFFF, 'packed words <= 31bit', maxw)
end

-- ==========================================================================
-- 服务端中继模型（按 server 2026-12-14 确认的路由/过滤/轮次/结束规则；异步一帧）
-- ==========================================================================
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
  R.opts = def.opts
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

-- ==========================================================================
-- 快照对比（host vs mirror/观战，全部字段；浮点按 0.1 对齐）
-- ==========================================================================
local function compareSnap(hs, ms, opts)
  opts = opts or {}
  local diffs = {}
  local function add(fmt, ...) if #diffs < 8 then diffs[#diffs + 1] = string.format(fmt, ...) end end
  if not hs or not ms then return { 'missing snapshot' } end
  for b = 1, 2 do
    local hb, mb = hs.boards and hs.boards[b], ms.boards and ms.boards[b]
    if not hb or not mb then add('board%d missing', b)
    else
      if hb.cols ~= mb.cols then add('b%d cols %s~%s', b, tostring(hb.cols), tostring(mb.cols)) end
      if hb.rows ~= mb.rows then add('b%d rows %s~%s', b, tostring(hb.rows), tostring(mb.rows)) end
      for r = 1, (hb.rows or 20) do
        for cc = 1, (hb.cols or 10) do
          local hc = hb.cells and hb.cells[r] and hb.cells[r][cc] or 0
          local mc = mb.cells and mb.cells[r] and mb.cells[r][cc] or 0
          if hc ~= mc then add('b%d r%dc%d %s~%s', b, r, cc, tostring(hc), tostring(mc)) end
        end
      end
    end
  end
  local hg, mg = hs.groups or {}, ms.groups or {}
  if #hg ~= #mg then add('groups # %d~%d', #hg, #mg) end
  for i = 1, math.min(#hg, #mg) do
    local ga, gb = hg[i], mg[i]
    local function eqf(k, rnd)
      local va, vb = ga[k], gb[k]
      if rnd then va = round1(va or 0); vb = round1(vb or 0) end
      if va ~= vb then add('g%d.%s %s~%s', i, k, tostring(va), tostring(vb)) end
    end
    for _, k in ipairs({ 'id', 'board', 'team', 'role', 'isAI', 'active', 'offline', 'fullControl',
      'waitingSpawn', 'topout', 'canHold', 'score', 'lines', 'level', 'combo', 'b2b', 'holdName', 'nextName' }) do eqf(k) end
    eqf('charge')
    for _, k in ipairs({ 'cd', 'skillLeft', 'skillDuration' }) do
      local va, vb = round1(ga[k] or 0), round1(gb[k] or 0)
      if math.abs(va - vb) > 0.16 then add('g%d.%s %s~%s', i, k, tostring(ga[k]), tostring(gb[k])) end
    end
    local pa, pb = ga.players or {}, gb.players or {}
    if #pa ~= #pb then add('g%d.players # %d~%d', i, #pa, #pb) end
    for j = 1, math.min(#pa, #pb) do if pa[j] ~= pb[j] then add('g%d.player%d %s~%s', i, j, tostring(pa[j]), tostring(pb[j])) end end
    local hpa, mpb = ga.piece, gb.piece
    if (hpa == nil) ~= (mpb == nil) then add('g%d.piece nil mismatch', i)
    elseif hpa then
      for _, k in ipairs({ 'name', 'x', 'y', 'rot' }) do if hpa[k] ~= mpb[k] then add('g%d.piece.%s %s~%s', i, k, tostring(hpa[k]), tostring(mpb[k])) end end
      local hbox, mbox = hpa.boxCells or {}, mpb.boxCells or {}
      for j = 1, 4 do
        local h2, m2 = hbox[j] or {}, mbox[j] or {}
        local hdr, hdc = h2.dr or h2[1], h2.dc or h2[2]
        local mdr, mdc = m2.dr or m2[1], m2.dc or m2[2]
        if hdr ~= mdr or hdc ~= mdc then add('g%d.piece.box%d', i, j) end
      end
    end
    local hga, mga = ga.ghost, gb.ghost
    if (hga == nil) ~= (mga == nil) then add('g%d.ghost nil mismatch', i)
    elseif hga then
      if hga.x ~= mga.x or hga.y ~= mga.y then add('g%d.ghost xy %s,%s~%s,%s', i, tostring(hga.x), tostring(hga.y), tostring(mga.x), tostring(mga.y)) end
      local hc, mc = hga.cells or {}, mga.cells or {}
      for j = 1, 4 do
        local h1, m1 = hc[j] or {}, mc[j] or {}
        if h1.col ~= m1.col or h1.row ~= m1.row then add('g%d.ghost.cell%d %s,%s~%s,%s', i, j, tostring(h1.col), tostring(h1.row), tostring(m1.col), tostring(m1.row)) end
      end
    end
  end
  local hcl, mcl = hs.clock or {}, ms.clock or {}
  if not opts.ignoreClock then
    -- 镜像按整秒变化同步时钟（1Hz 更新），允许 ≤1.1s 显示滞后；FULL 后立即一致
    if math.abs((tonumber(hcl.left) or 0) - (tonumber(mcl.left) or 0)) > 1.1 then add('clock.left %s~%s', tostring(hcl.left), tostring(mcl.left)) end
    if round1(hcl.limit or 0) ~= round1(mcl.limit or 0) then add('clock.limit %s~%s', tostring(hcl.limit), tostring(mcl.limit)) end
  end
  local hr, mr = hs.result, ms.result
  if (hr == nil) ~= (mr == nil) then add('result nil mismatch h=%s m=%s', tostring(hr ~= nil), tostring(mr ~= nil))
  elseif hr then
    local function wres(r) return r.winnerRaw or r.winner or 0 end
    if wres(hr) ~= wres(mr) then add('result.winner %s~%s', tostring(wres(hr)), tostring(wres(mr))) end
    if (hr.reason or '') ~= (mr.reason or '') then add('result.reason %s~%s', tostring(hr.reason), tostring(mr.reason)) end
    if (hr.board or 0) ~= (mr.board or 0) then add('result.board %s~%s', tostring(hr.board), tostring(mr.board)) end
    if round1(hr.at or 0) ~= round1(mr.at or 0) then add('result.at %s~%s', tostring(hr.at), tostring(mr.at)) end
    if (hr.score1 or 0) ~= (mr.score1 or 0) then add('result.score1 %s~%s', tostring(hr.score1), tostring(mr.score1)) end
    if (hr.score2 or 0) ~= (mr.score2 or 0) then add('result.score2 %s~%s', tostring(hr.score2), tostring(mr.score2)) end
  end
  return diffs
end

local function compareWithHost(R, pids, label, opts, maxTry)
  opts = opts or {}
  maxTry = maxTry or 10
  local host = R.match.host
  local last = {}
  for try = 1, maxTry do
    R:pump() -- 把 host 刚发出的包投递到镜像，再比较（否则镜像天然落后一帧）
    local hs = R.clients[host].sync:getSnapshot()
    local good = true
    last = {}
    for _, pid in ipairs(pids) do
      local d = compareSnap(hs, R.clients[pid].sync:getSnapshot(), opts)
      last[pid] = d
      if #d > 0 then good = false end
    end
    if good then break end
    if try < maxTry then R:frame() end -- 等节流窗口把最后一个差量发出去
  end
  for _, pid in ipairs(pids) do
    ok(#last[pid] == 0, label .. ' :: P' .. tostring(pid) .. ' ~= host', table.concat(last[pid] or {}, ' | '))
  end
end

local function waitSync(R, pids, maxFrames)
  maxFrames = maxFrames or 40
  for i = 1, maxFrames do
    local all = true
    for _, pid in ipairs(pids) do
      local c = R.clients[pid]
      if c and c.sync then
        local s = c.sync
        if not (s.synced or s.phaseName() == 'HOST' or s.phaseName() == 'DONE') then all = false end
      end
    end
    if all then return i end
    R:frames(1)
  end
  return -1
end

local function clientSync(R, pid) return R.clients[pid].sync end
local function hasWire(c, kind)
  for i = 1, #c.socialWire do if c.socialWire[i].kind == kind then return true, c.socialWire[i] end end
  return false, nil
end
local function countWire(c, kind)
  local n = 0; for i = 1, #c.socialWire do if c.socialWire[i].kind == kind then n = n + 1 end end; return n
end
local function clearSocialWire(R)
  for _, pid in ipairs(R.members) do local c = R.clients[pid]; if c then c.socialWire = {}; c.socialEvt = {} end end
end
local function snapAt(R, pid) return R.clients[pid].sync:getSnapshot() end

-- 标记/消息等定时推进辅助：跑 n 帧
local function run(R, n) R:frames(n or 1) end

local scenarios = {}

-- ==========================================================================
-- B1. 8 端 3v3（6 参赛 + 1 观战 + 1 单机旁观）：全流程
-- ==========================================================================
function scenarios.s1_3v3()
  local R = Relay.new { members = { 1, 2, 3, 4, 5, 6, 7, 8 }, names = { [1] = 'Solo', [2] = 'Spec', [3] = 'P3', [4] = 'P4', [5] = 'P5', [6] = 'P6', [7] = 'P7', [8] = 'P8' } }
  R:makeAll()
  R.activity[1] = 'solo'
  local okOpen, whyOpen = R:open { id = 1, round = 1, mode = 1, host = 3, players = { 3, 4, 5, 6, 7, 8 }, stage = 'PLAY', matchSeconds = 60 }
  ok(okOpen, '3v3 server open', whyOpen)
  R:addSpectator(2)
  R:frames(4)
  eq(clientSync(R, 3).phaseName(), 'IDLE', '3v3 PLAY: host idle before RUN')
  eq(clientSync(R, 2).phaseName(), 'IDLE', '3v3 PLAY: spectator idle before RUN')
  ok(R:startRun(), '3v3 server start RUN')
  R:frames(1)
  local s1Hdr = clientSync(R, 3).stats.byKindSent[33] or 0
  local s1State0 = clientSync(R, 3).stats.byKindSent[32] or 0
  eq(s1Hdr, 1, '3v3 one FULL header in first tick')
  eq(s1State0, 50, '3v3 FULL burst state packet count (4 groups + 40 rows + 2 pieces + 2 ghosts + clock + done)')
  local f = waitSync(R, { 4, 5, 6, 7, 8, 2 }, 40)
  ok(f > 0 and f < 40, '3v3 all mirrors+spectator synced', f)
  eq(clientSync(R, 3).phaseName(), 'HOST', '3v3 P3 host')
  eq(clientSync(R, 4).phaseName(), 'MIRROR', '3v3 P4 mirror')
  eq(clientSync(R, 2).phaseName(), 'SPECTATOR', '3v3 P2 spectator')
  eq(clientSync(R, 1).phaseName(), 'IDLE', '3v3 P1 solo idle')
  R:frames(2)
  local hs = snapAt(R, 3)
  eq(hs.boards[1].cols, 12, '3v3 board1 cols=12'); eq(hs.boards[2].cols, 12, '3v3 board2 cols=12')
  eq(#hs.groups, 4, '3v3 groups=4')
  eq(hs.groups[1].players[1], 3, '3v3 g1 action=3'); eq(hs.groups[1].players[2], 4, '3v3 g1 rotate=4')
  eq(hs.groups[2].role, 'single', '3v3 g2 single'); eq(hs.groups[2].players[1], 5, '3v3 g2 player=5')
  eq(hs.groups[3].board, 2, '3v3 g3 board2'); eq(hs.groups[3].team, 2, '3v3 g3 team2')
  eq(hs.groups[4].players[1], 8, '3v3 g4 player=8')
  compareWithHost(R, { 4, 5, 6, 7, 8, 2 }, '3v3 initial sync')
  ok(clientSync(R, 4).stats.fullRecv >= 1, '3v3 P4 received FULL')
  ok(clientSync(R, 2).stats.fullRecv >= 1, '3v3 P2 spectator received FULL')
  ok(clientSync(R, 3).stats.fullSent >= 1, '3v3 P3 host sent FULL')
  local v4 = clientSync(R, 4):getView()
  ok(v4.isMirror and not v4.isHost and not v4.isSpectator, '3v3 P4 view roles')
  eq(v4.snapshot.groups[1].tag, 'P34', '3v3 P4 mirror group1 tag P34')
  eq(v4.snapshot.groups[1].colorIdx, 1, '3v3 P4 mirror group1 colorIdx')
  eq(v4.snapshot.groups[3].tag, 'P67', '3v3 P4 mirror group3 tag P67')
  eq(v4.snapshot.groups[3].colorIdx, 1, '3v3 P4 mirror group3 colorIdx=1 (team2 slot1)')
  eq(v4.snapshot.groups[3].actionPlayer, 6, '3v3 P4 mirror group3 actionPlayer=6')
  eq(v4.snapshot.groups[3].rotationPlayer, 7, '3v3 P4 mirror group3 rotationPlayer=7')
  eq(v4.snapshot.boards[1].team, 1, '3v3 mirror board1 team=1'); eq(v4.snapshot.boards[2].team, 2, '3v3 mirror board2 team=2')
  ok(v4.snapshot.teams and v4.snapshot.teams[1] and v4.snapshot.teams[2], '3v3 mirror snapshot has teams')
  local v2 = clientSync(R, 2):getView()
  ok(v2.isSpectator and not v2.isHost and not v2.isMirror, '3v3 P2 view spectator role')

  -- 输入：行动手/旋转手权限 + 单人全控 + host 本地 + 镜像中继
  eq(clientSync(R, 2):input('left'), false, '3v3 spectator input rejected')
  local okSp2, whySp2 = clientSync(R, 2):input('left'); eq(whySp2, 'spectator', '3v3 spectator input reason')
  local okBad, whyBad = clientSync(R, 3):input('fly'); eq(okBad, false, '3v3 bad action rejected'); eq(whyBad, 'bad-action', '3v3 bad action reason')
  local out0 = snapAt(R, 3)
  -- 权限：arena 的 input 只入队，角色校验在 step；动作手 rot 不应改变旋转态
  local rot0 = out0.groups[1].piece and out0.groups[1].piece.rot
  eq(clientSync(R, 3):input('rot'), true, '3v3 host action-hand rot enqueued') -- 入队成功但 step 会以 role 拒绝
  R:frames(2)
  local rotAfterReject = snapAt(R, 3).groups[1].piece and snapAt(R, 3).groups[1].piece.rot
  eq(rotAfterReject, rot0, '3v3 host action-hand rot does not change piece (role rejected at step)')
  eq(clientSync(R, 3):input('left'), true, '3v3 host action-hand left ok')
  eq(clientSync(R, 4):input('rot'), true, '3v3 mirror rot sends')
  eq(clientSync(R, 4):input('left'), true, '3v3 mirror left sends (host rejects role at step)')
  eq(clientSync(R, 5):input('soft'), true, '3v3 single-group soft')
  eq(clientSync(R, 6):input('right'), true, '3v3 P6 action-hand right')
  eq(clientSync(R, 7):input('rot'), true, '3v3 P7 rotation-hand rot')
  eq(clientSync(R, 8):input('hard'), true, '3v3 P8 single hard')
  eq(clientSync(R, 5):input('hold'), true, '3v3 P5 single hold')
  eq(clientSync(R, 4):input('leftUp'), true, '3v3 P4 leftUp relayed')
  eq(clientSync(R, 3):input('rightUp'), true, '3v3 P3 rightUp local noop')
  R:frames(12)
  local hs2 = snapAt(R, 3)
  ok(clientSync(R, 3).stats.inputs >= 8, '3v3 host processed inputs', clientSync(R, 3).stats.inputs)
  ok(snapAt(R, 3).groups[1].piece and snapAt(R, 3).groups[1].piece.rot ~= rot0, '3v3 rotation-hand rot took effect')
  local changedCells = 0
  for b = 1, 2 do for r = 1, 20 do for c = 1, 12 do
    if out0.boards[b].cells[r][c] ~= hs2.boards[b].cells[r][c] then changedCells = changedCells + 1 end
  end end end
  ok(changedCells > 0, '3v3 inputs changed board cells (hard drop locked)', changedCells)
  local moved = false
  for i = 1, 4 do
    local a, b = out0.groups[i], hs2.groups[i]
    if (a.piece and a.piece.x) ~= (b.piece and b.piece.x) or (a.piece and a.piece.rot) ~= (b.piece and b.piece.rot) then moved = true end
  end
  ok(moved, '3v3 inputs moved/rotated pieces')
  compareWithHost(R, { 4, 5, 6, 7, 8, 2 }, '3v3 after inputs')

  -- 战术标记：同队可见、对手/观战不可见、错盘被拒、频率限制、轮次字段
  clearSocialWire(R)
  local okM1 = clientSync(R, 3):sendSocial { type = 'mark', board = 1, col = 5, row = 0, group = 1 }
  ok(okM1 == true, '3v3 P3 mark send')
  R:frames(3)
  local h4, w4 = hasWire(R.clients[4], 69)
  ok(h4, '3v3 P4 (team1) received 69 mark')
  if w4 then eq(w4.a, 3, '3v3 69 from=3'); eq(w4.b, 1, '3v3 69 board=1'); eq(w4.c, 5, '3v3 69 col=5'); eq(w4.e, 1, '3v3 69 group=1') end
  ok(hasWire(R.clients[5], 69), '3v3 P5 (team1) received mark')
  ok(not hasWire(R.clients[6], 69), '3v3 P6 (team2) must NOT receive team1 mark')
  ok(not hasWire(R.clients[7], 69), '3v3 P7 (team2) must NOT receive team1 mark')
  ok(not hasWire(R.clients[8], 69), '3v3 P8 (team2) must NOT receive team1 mark')
  ok(not hasWire(R.clients[2], 69), '3v3 P2 spectator must NOT receive mark')
  local m4 = clientSync(R, 4):getView().markers
  eq(#m4, 1, '3v3 P4 markers=1'); eq(m4[1] and m4[1].from, 3, '3v3 P4 marker from=3'); eq(m4[1] and m4[1].col, 5, '3v3 P4 marker col=5')
  eq(#clientSync(R, 6):getView().markers, 0, '3v3 P6 markers=0')
  eq(#clientSync(R, 2):getView().markers, 0, '3v3 P2 markers=0')
  clearSocialWire(R)
  local okM2 = clientSync(R, 8):sendSocial { type = 'mark', board = 1, col = 7, row = 0, group = 4 }
  ok(okM2 == true, '3v3 P8 mark send (wrong board forced to own board2)')
  R:frames(3)
  local h6, w6 = hasWire(R.clients[6], 69)
  ok(h6, '3v3 P6 (team2) received 69 from P8')
  if w6 then eq(w6.a, 8, '3v3 69 from=8'); eq(w6.b, 2, '3v3 69 board forced=2'); eq(w6.c, 7, '3v3 69 col=7'); eq(w6.e, 4, '3v3 69 group=4') end
  ok(hasWire(R.clients[7], 69), '3v3 P7 (team2) received mark')
  ok(not hasWire(R.clients[3], 69), '3v3 P3 (team1) must NOT receive team2 mark')
  ok(not hasWire(R.clients[4], 69), '3v3 P4 (team1) must NOT receive team2 mark')
  ok(not hasWire(R.clients[2], 69), '3v3 P2 spectator must NOT receive team2 mark')
  clearSocialWire(R)
  local drop0 = clientSync(R, 6).stats.socialDropped
  local mk0 = #clientSync(R, 6):getView().markers
  local okRaw = clientSync(R, 8):sendRaw(53, 1, 3, 0, 4, 1, 0, 0, 0) -- board=1 (wrong) round=1（服务端不校验盘，客户端纵深丢弃）
  ok(okRaw, '3v3 P8 raw 53 wrong-board sent')
  R:frames(3)
  eq(countWire(R.clients[6], 69), 0, '3v3 wrong-board 69 not delivered to court sink')
  eq(#clientSync(R, 6):getView().markers, mk0, '3v3 P6 sync dropped wrong-board mark')
  ok(clientSync(R, 6).stats.socialDropped > drop0, '3v3 wrong-board mark counted dropped')
  -- 频率：P4 刚发过? 让它再发两次间隔不足
  clearSocialWire(R)
  local okR1 = clientSync(R, 4):sendSocial { type = 'mark', board = 1, col = 3, row = 0, group = 1 }
  local okR2, whyR2 = clientSync(R, 4):sendSocial { type = 'mark', board = 1, col = 4, row = 0, group = 1 }
  ok(okR1 == true, '3v3 P4 first mark ok'); eq(okR2, false, '3v3 P4 second mark rate-limited'); eq(whyR2, 'rate', '3v3 P4 mark rate reason')
  -- 观战者禁止 mark（本地 + 服务端）
  local okSp, whySp = clientSync(R, 2):sendSocial { type = 'mark', board = 1, col = 5, row = 0, group = 1 }
  eq(okSp, false, '3v3 spectator mark rejected'); eq(whySp, 'spectator', '3v3 spectator mark reason')
  clearSocialWire(R)
  R.clients[2].sync:sendRaw(53, 1, 5, 0, 1, R.match.round, 0, 0, 0)
  R:frames(3)
  eq(countWire(R.clients[4], 69), 0, '3v3 spectator raw 53 dropped by server')
  -- 53 e!=round 被服务端丢弃
  clearSocialWire(R)
  local bad0 = R.stats.badRound
  R.clients[4].sync:sendRaw(53, 1, 9, 0, 1, 7, 0, 0, 0)
  R:frames(3)
  eq(countWire(R.clients[5], 69), 0, '3v3 mark with e!=round dropped by server')
  ok(R.stats.badRound > bad0, '3v3 server counted bad round mark')

  -- 快捷消息：观战者/参赛者均可发；全场可见；限频
  clearSocialWire(R)
  local okE1 = clientSync(R, 2):sendSocial { type = 'emote', msgId = 'cheer' }
  ok(okE1 == true, '3v3 spectator emote send')
  R:frames(3)
  local hE4, wE4 = hasWire(R.clients[4], 70)
  ok(hE4, '3v3 P4 received spectator emote 70')
  if wE4 then eq(wE4.a, 2, '3v3 70 from=2'); eq(wE4.b, 1, '3v3 70 kindCode=encourage'); eq(wE4.c, 2, '3v3 70 msgCode=cheer') end
  ok(hasWire(R.clients[8], 70), '3v3 P8 received spectator emote')
  ok(not hasWire(R.clients[2], 70), '3v3 spectator sender excluded from 70')
  local em4 = clientSync(R, 4):getView().messages
  eq(#em4, 1, '3v3 P4 messages=1'); eq(em4[1] and em4[1].msgId, 'cheer', '3v3 P4 message cheer'); eq(em4[1] and em4[1].kind, 'encourage', '3v3 P4 message kind')
  clearSocialWire(R)
  local okE2 = clientSync(R, 3):sendSocial { type = 'emote', kind = 'praise', msgId = 'nice' }
  ok(okE2 == true, '3v3 P3 emote send')
  local okE3, whyE3 = clientSync(R, 3):sendSocial { type = 'emote', kind = 'praise', msgId = 'nice' }
  eq(okE3, false, '3v3 P3 second emote rate-limited'); eq(whyE3, 'rate', '3v3 emote rate reason')
  R:frames(3)
  ok(hasWire(R.clients[4], 70), '3v3 P4 received P3 emote')
  ok(hasWire(R.clients[2], 70), '3v3 spectator P2 received P3 emote')
  local hE2, wE2 = hasWire(R.clients[2], 70)
  if wE2 then eq(wE2.a, 3, '3v3 70 from=3'); eq(wE2.b, 2, '3v3 70 kindCode=praise=2'); eq(wE2.c, 3, '3v3 70 msgCode=nice=3') end
  -- 过期：快进 >4s 消息/标记过期
  R:frames(260)
  eq(#clientSync(R, 4):getView().messages, 0, '3v3 messages expire after ttl')
  eq(#clientSync(R, 4):getView().markers, 0, '3v3 markers expire after ttl')

  -- 旧包/旧轮/旧 seq/自回显/伪造发送者
  local beforeSnap = snapAt(R, 3)
  local st3 = clientSync(R, 3).stats
  local stale0 = st3.staleRound
  ok(not clientSync(R, 3):onRelay({ from = 4, seq = 999, kind = 30, a = 1, b = 99, c = 1, d = 0 }), '3v3 host drops old-round INPUT')
  ok(st3.staleRound > stale0, '3v3 host counted staleRound INPUT')
  local seqLast = (clientSync(R, 3).peer[4] and clientSync(R, 3).peer[4].lastSeq) or 1
  local staleSeq0 = st3.staleSeq
  ok(not clientSync(R, 3):onRelay({ from = 4, seq = seqLast, kind = 30, a = 1, b = 1, c = 1, d = 0 }), '3v3 host drops duplicate-seq INPUT')
  ok(st3.staleSeq > staleSeq0, '3v3 host counted staleSeq INPUT')
  local st4 = clientSync(R, 4).stats
  local sr0 = st4.staleRound
  ok(not clientSync(R, 4):onRelay({ from = 3, seq = 900, kind = 32, a = 1, b = 99, c = 4, d = 0 }), '3v3 mirror drops old-round STATE')
  ok(st4.staleRound > sr0, '3v3 mirror counted staleRound STATE')
  local bs0 = st4.badSender
  ok(not clientSync(R, 4):onRelay({ from = 6, seq = 900, kind = 32, a = 1, b = 1, c = 4, d = 0 }), '3v3 mirror drops non-host STATE')
  ok(st4.badSender > bs0, '3v3 mirror counted badSender STATE')
  local se0 = st4.selfEcho
  clientSync(R, 4):onRelay({ from = 4, seq = 900, kind = 32, a = 1, b = 1, c = 4, d = 0 })
  ok(st4.selfEcho > se0, '3v3 mirror drops self echo')
  local afterSnap = snapAt(R, 3)
  local d0 = compareSnap(beforeSnap, afterSnap)
  ok(#d0 == 0, '3v3 stale packets did not change host state', table.concat(d0, ' | '))

  -- 丢包缺口 → RESYNC → FULL
  local gap0 = clientSync(R, 6).stats.gap
  local fullRecv0 = clientSync(R, 6).stats.fullRecv
  local dropped = 0
  R.dropFn = function(pkt, toPid)
    if toPid == 6 and pkt.kind == 32 and pkt.from == 3 and ((pkt.c or 0) & 15) == 2 and dropped == 0 then
      dropped = dropped + 1
      return true
    end
    return false
  end
  clientSync(R, 3):input('left')
  R:frames(1) -- host tick emits PIECE (seq k) + GHOST (seq k+1) ...；丢弃 PIECE
  R:frames(3)
  R.dropFn = nil
  local okGap = waitSync(R, { 6 }, 60) > 0
  ok(okGap, '3v3 P6 recovers after dropped STATE')
  ok(clientSync(R, 6).stats.gap > gap0, '3v3 P6 detected gap', clientSync(R, 6).stats.gap)
  ok(clientSync(R, 6).stats.fullRecv > fullRecv0, '3v3 P6 received new FULL after gap')
  R:frames(2)
  compareWithHost(R, { 4, 5, 6, 7, 8, 2 }, '3v3 after gap resync')

  -- FULL 突发中丢一行 → 再次 RESYNC 后恢复
  local dropRow = true
  R.dropFn = function(pkt, toPid)
    if dropRow and toPid == 7 and pkt.kind == 32 and pkt.from == 3 and ((pkt.c or 0) & 15) == 1 then
      dropRow = false
      return true
    end
    return false
  end
  clientSync(R, 7):requestResync('manual')
  R:frames(12)
  R.dropFn = nil
  local okRow = waitSync(R, { 7 }, 80) > 0
  ok(okRow, '3v3 P7 recovers after dropped FULL-burst ROW')
  R:frames(2)
  compareWithHost(R, { 4, 5, 6, 7, 8, 2 }, '3v3 after full-burst drop resync')

  -- 失联静默：P8 收不到 STATE 超过 silenceTimeout → 重请；恢复后一致
  local rt0 = clientSync(R, 8).stats.resyncTimeouts
  local silenceUntil = R.T + 3.4
  R.dropFn = function(pkt, toPid) return toPid == 8 and pkt.kind == 32 and R.T < silenceUntil end
  R:frames(215)
  ok(clientSync(R, 8).stats.resyncTimeouts > rt0, '3v3 P8 silence timeout triggered RESYNC', clientSync(R, 8).stats.resyncTimeouts)
  R.dropFn = nil
  local okSil = waitSync(R, { 8 }, 100) > 0
  ok(okSil, '3v3 P8 recovers after silence')
  R:frames(2)
  compareWithHost(R, { 4, 5, 6, 7, 8, 2 }, '3v3 after silence resync')

  -- 断线：P7 离开（team2 双人组 {6,7} 的旋转手）→ host setOffline(true) → 搭档 P6 全控接管
  eq(clientSync(R, 3).phaseName(), 'HOST', '3v3 before offline P3 still host')
  R.disabled[7] = true
  R:removePlayer(7)
  R:frames(4)
  local hsOff = snapAt(R, 3)
  eq(hsOff.groups[3].fullControl, true, '3v3 offline: team2 double group fullControl=true')
  ok(clientSync(R, 3).offline[7] == true, '3v3 host marked P7 offline')
  local rejected0 = clientSync(R, 3).stats.inputRejected
  eq(clientSync(R, 6):input('rot'), true, '3v3 takeover: P6 (action) can rot after partner offline')
  R:frames(6)
  ok(clientSync(R, 3).stats.inputRejected == rejected0, '3v3 takeover rot accepted (no rejection)', clientSync(R, 3).stats.inputRejected)
  compareWithHost(R, { 4, 5, 6, 8, 2 }, '3v3 after partner offline')
  -- 重连：新控制器（seq 重置）加入 players；RESYNC 先到重置 peer 基线；再输入被接受
  R.clients[7] = nil
  R:makeClient(7)
  R.disabled[7] = false
  R.online[7] = true
  R:addPlayer(7, 4) -- 放回原位（team2 顺序 {6,7,8}）
  local fRe = waitSync(R, { 7 }, 60)
  ok(fRe > 0 and fRe < 60, '3v3 P7 reconnect synced', fRe)
  R:frames(3)
  ok(clientSync(R, 3).offline[7] ~= true, '3v3 host cleared P7 offline')
  compareWithHost(R, { 4, 5, 6, 7, 8, 2 }, '3v3 after P7 reconnect')
  local inputs0 = clientSync(R, 3).stats.inputs
  eq(clientSync(R, 7):input('rot'), true, '3v3 reconnected P7 can rot')
  eq(clientSync(R, 7):input('hold'), true, '3v3 reconnected P7 can hold')
  R:frames(8)
  ok(clientSync(R, 3).stats.inputs >= inputs0 + 2, '3v3 host accepted inputs from reconnected P7', clientSync(R, 3).stats.inputs - inputs0)
  compareWithHost(R, { 4, 5, 6, 7, 8, 2 }, '3v3 after reconnected inputs')

  -- 第二场拒绝：服务端拒绝且状态不变；sync.setMatch 也拒绝且当前局零改动
  local snapBefore2 = snapAt(R, 3)
  local okOpen2, whyOpen2 = R:open { id = 2, round = 1, mode = 0, host = 1, players = { 1, 2 }, stage = 'RUN' }
  eq(okOpen2, false, '3v3 second server open rejected'); eq(whyOpen2, 'second-match', '3v3 second server open reason')
  eq(R.match.id, 1, '3v3 current match id still 1'); eq(R.match.round, 1, '3v3 current round still 1')
  local okS2, whyS2 = clientSync(R, 4):setMatch { id = 99, round = 1, mode = 0, host = 5, players = { 5, 6 }, stage = 'RUN' }
  eq(okS2, false, '3v3 sync mirror rejects second match'); eq(whyS2, 'match-active', '3v3 sync mirror second-match reason')
  local okH2, whyH2 = clientSync(R, 3):setMatch { id = 99, round = 1, mode = 0, host = 3, players = { 3, 4 }, stage = 'RUN' }
  eq(okH2, false, '3v3 sync host rejects second match'); eq(whyH2, 'match-active', '3v3 sync host second-match reason')
  eq(clientSync(R, 3).currentMatch().id, 1, '3v3 host match unchanged'); eq(clientSync(R, 4).currentMatch().id, 1, '3v3 mirror match unchanged')
  eq(clientSync(R, 3).phaseName(), 'HOST', '3v3 host still host'); eq(clientSync(R, 4).phaseName(), 'MIRROR', '3v3 mirror still mirror')
  local d2 = compareSnap(snapBefore2, snapAt(R, 3))
  ok(#d2 == 0, '3v3 second-match rejection leaves host state unchanged', table.concat(d2, ' | '))
  eq(clientSync(R, 5):input('left'), true, '3v3 input still works after second-match rejection')
  R:frames(6)
  compareWithHost(R, { 4, 5, 6, 7, 8, 2 }, '3v3 after second-match rejection')

  -- 结束：host 调时钟到点 → 结果 → END+SETTLE → 服务端 SETTLE 广播 → 各方收尾
  local hostEng = clientSync(R, 3).engine
  ok(hostEng ~= nil, '3v3 host engine exists')
  hostEng:setClock(0.35, 60)
  local endFrame = 0
  for i = 1, 90 do
    R:frame()
    if R.match.stage == 'SETTLE' and clientSync(R, 3).endSeen and clientSync(R, 4).endSeen then endFrame = i break end
  end
  ok(endFrame > 0, '3v3 end reported and observed within frames', endFrame)
  eq(R.match.stage, 'SETTLE', '3v3 server stage SETTLE')
  eq(R.stats.settleAccepted, 1, '3v3 server accepted SETTLE once')
  ok(R.endResult ~= nil, '3v3 server recorded end result')
  if R.endResult then
    eq(R.endResult.matchId, 1, '3v3 settle matchId=1'); eq(R.endResult.round, 1, '3v3 settle round=1')
    eq(R.endResult.reason, 2, '3v3 settle reason=time(2)')
    local hr = clientSync(R, 3):result()
    eq(R.endResult.winnerRaw or 0, hr.winner or 0, '3v3 settle winner matches host result')
    eq(R.endResult.score1, hr.score1 or 0, '3v3 settle score1 matches host'); eq(R.endResult.score2, hr.score2 or 0, '3v3 settle score2 matches host')
  end
  R:frames(6)
  for _, pid in ipairs({ 3, 4, 5, 6, 7, 8, 2 }) do
    local s = clientSync(R, pid)
    eq(s.phaseName(), 'DONE', '3v3 P' .. pid .. ' DONE after SETTLE')
    ok(s:getView().result ~= nil, '3v3 P' .. pid .. ' has result')
    ok(R.clients[pid].ends and #R.clients[pid].ends >= 1, '3v3 P' .. pid .. ' onEnd fired')
  end
  compareWithHost(R, { 4, 5, 6, 7, 8, 2 }, '3v3 final result')
  -- 结束后禁止输入/社交
  local okPostIn, whyPostIn = clientSync(R, 4):input('left')
  eq(okPostIn, false, '3v3 post-end input rejected'); eq(whyPostIn, 'inactive', '3v3 post-end input reason')
  local okPostSoc, whyPostSoc = clientSync(R, 4):sendSocial { type = 'emote', msgId = 'cheer' }
  eq(okPostSoc, false, '3v3 post-end social rejected'); ok(whyPostSoc == 'inactive' or whyPostSoc == 'ended', '3v3 post-end social reason', whyPostSoc)
  -- 结束后不再发状态包
  local sent0 = clientSync(R, 3).stats.packetsSent
  R:frames(30)
  eq(clientSync(R, 3).stats.packetsSent, sent0, '3v3 host stops sending after stage SETTLE')
  -- 服务端重复 SETTLE 幂等：stage 已 SETTLE，不再计 accepted
  R:send(3, 999, 20, 1, 1, 2, 1, 10, 20, 100)
  eq(R.stats.settleAccepted, 1, '3v3 duplicate SETTLE not accepted twice')
  eq(R.match.stage, 'SETTLE', '3v3 stage stays SETTLE')
  -- 客户端收到重复 20 幂等（结果不变）
  local r0 = clientSync(R, 4):result()
  clientSync(R, 4):onRelay({ from = 3, seq = 0, kind = 20, a = 1, b = 1, c = 2, d = 1, e = 1, f = 2, g = 5 })
  eq(clientSync(R, 4):result().winner, r0.winner, '3v3 duplicate SETTLE 20 does not change result')
  eq(clientSync(R, 4):result().reason, r0.reason, '3v3 duplicate SETTLE 20 reason unchanged')

  -- 同局重开：round+1 stage PLAY → 新 RUN；旧轮结果清空、旧轮包丢弃
  R.match.round = 2; R.match.stage = 'PLAY'; R.match.ready = {}; R.match.left = 60; R.match.timeout = 0
  R:frames(3)
  for _, pid in ipairs({ 3, 4, 5, 6, 7, 8, 2, 1 }) do
    eq(clientSync(R, pid).phaseName(), 'IDLE', '3v3 round2 PLAY P' .. pid .. ' idle')
    eq(clientSync(R, pid):getView().result, nil, '3v3 round2 old result cleared P' .. pid)
  end
  ok(clientSync(R, 3).currentMatch().round == 2, '3v3 host adopted round 2')
  R:startRun()
  R:frames(1)
  local f2 = waitSync(R, { 4, 5, 6, 7, 8, 2 }, 40)
  ok(f2 > 0 and f2 < 40, '3v3 round2 sync', f2)
  R:frames(2)
  eq(clientSync(R, 3).phaseName(), 'HOST', '3v3 round2 P3 host')
  compareWithHost(R, { 4, 5, 6, 7, 8, 2 }, '3v3 round2 initial')
  -- 旧轮包（round=1）在 round2 被丢
  local sr2 = clientSync(R, 3).stats.staleRound
  clientSync(R, 3):onRelay({ from = 4, seq = 1, kind = 30, a = 1, b = 1, c = 1, d = 0 })
  ok(clientSync(R, 3).stats.staleRound > sr2, '3v3 round2 host drops round1 INPUT')
  local sr3 = clientSync(R, 4).stats.staleRound
  clientSync(R, 4):onRelay({ from = 3, seq = 1, kind = 36, a = 1, b = 1, c = 0, d = 0, e = 0, f = 0, g = 0 })
  ok(clientSync(R, 4).stats.staleRound > sr3, '3v3 round2 mirror drops round1 END')
  -- 旧轮 mark：server 校验 e==round（round=2，e=1 丢弃）
  clearSocialWire(R)
  local br0 = R.stats.badRound
  clientSync(R, 4):sendRaw(53, 1, 5, 0, 1, 1, 0, 0, 0)
  R:frames(3)
  ok(R.stats.badRound > br0, '3v3 round2 server drops round1 MARK')
  eq(countWire(R.clients[5], 69), 0, '3v3 round2 no mark leaked from round1')
  -- round1 的 SETTLE 上报在 round2 被服务端按 staleRound 丢弃、且不影响当前局
  local srSrv = R.stats.staleRound
  R:send(3, 12345, 20, 1, 1, 2, 1, 1, 2, 100)
  R:frames(2)
  ok(R.stats.staleRound > srSrv, '3v3 round2 server drops round1 SETTLE')
  eq(R.match.stage, 'RUN', '3v3 round2 stage remains RUN after old SETTLE')
  eq(clientSync(R, 3).phaseName(), 'HOST', '3v3 round2 host remains active')
  -- round2 结束（时钟）并连续重组到新 match（新 id/host）
  clientSync(R, 3).engine:setClock(0.3, 60)
  for i = 1, 90 do R:frame(); if R.match.stage == 'SETTLE' then break end end
  eq(R.match.stage, 'SETTLE', '3v3 round2 SETTLE')
  R:frames(4)
  eq(clientSync(R, 3).phaseName(), 'DONE', '3v3 round2 P3 DONE')
  R:dissolve()
  R:frames(2)
  eq(clientSync(R, 3).phaseName(), 'IDLE', 'dissolve: P3 idle'); eq(clientSync(R, 5).phaseName(), 'IDLE', 'dissolve: P5 idle')
  local okNew, whyNew = R:open { id = 2, round = 1, mode = 0, host = 5, players = { 5, 6 }, stage = 'PLAY', matchSeconds = 60 }
  ok(okNew, '3v3 regroup: new match allowed after SETTLE', whyNew)
  R:frames(3)
  eq(clientSync(R, 5).phaseName(), 'IDLE', 'regroup P5 idle in PLAY')
  eq(clientSync(R, 3).phaseName(), 'IDLE', 'regroup P3 idle (not in match2)')
  R:startRun()
  R:frames(1)
  local f3 = waitSync(R, { 6 }, 40)
  ok(f3 > 0 and f3 < 40, 'regroup P6 mirror synced', f3)
  R:frames(2)
  eq(clientSync(R, 5).phaseName(), 'HOST', 'regroup P5 host'); eq(clientSync(R, 6).phaseName(), 'MIRROR', 'regroup P6 mirror')
  compareWithHost(R, { 6 }, 'regroup new match2')
  -- 释放：match 消失 → 全部 IDLE/DOUT
  R.match = nil
  R:frames(2)
  eq(clientSync(R, 5).phaseName(), 'IDLE', 'regroup P5 released to IDLE'); eq(clientSync(R, 6).phaseName(), 'IDLE', 'regroup P6 released to IDLE')
  eq(clientSync(R, 5):currentMatch(), nil, 'regroup P5 currentMatch nil')
end

-- ==========================================================================
-- B2. 8 端 4 对合作（16 列宽盘 + AI 盘）：全流程 + 技能 + 事件 + 负载预算
-- ==========================================================================
function scenarios.s2_coop8()
  local R = Relay.new { members = { 1, 2, 3, 4, 5, 6, 7, 8 } }
  R:makeAll()
  ok(R:open { id = 1, round = 1, mode = 0, host = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, stage = 'PLAY', matchSeconds = 60 }, 'coop8 open')
  R:frames(3)
  for pid = 1, 8 do eq(clientSync(R, pid).phaseName(), 'IDLE', 'coop8 PLAY idle P' .. pid) end
  R:startRun()
  R:frames(1)
  local fullHdr = clientSync(R, 1).stats.byKindSent[33] or 0
  local fullState0 = clientSync(R, 1).stats.byKindSent[32] or 0
  eq(fullHdr, 1, 'coop8 one FULL header in first tick')
  ok(fullState0 >= 38 and fullState0 <= 46, 'coop8 FULL burst state packets bounded', fullState0)
  local f = waitSync(R, { 2, 3, 4, 5, 6, 7, 8 }, 40)
  ok(f > 0 and f < 40, 'coop8 all mirrors synced', f)
  R:frames(2)
  eq(clientSync(R, 1).phaseName(), 'HOST', 'coop8 P1 host')
  local hs = snapAt(R, 1)
  eq(hs.boards[1].cols, 16, 'coop8 board1 cols=16')
  eq(hs.boards[2].cols, 10, 'coop8 board2 AI cols=10')
  eq(hs.boards[2].kind, 'ai', 'coop8 board2 kind=ai')
  eq(#hs.groups, 5, 'coop8 groups=5 (4 player + AI)')
  eq(hs.groups[1].players[1], 1, 'coop8 g1 action=1'); eq(hs.groups[1].players[2], 2, 'coop8 g1 rot=2')
  eq(hs.groups[4].players[1], 7, 'coop8 g4 action=7'); eq(hs.groups[4].players[2], 8, 'coop8 g4 rot=8')
  eq(hs.groups[5].isAI, true, 'coop8 g5 AI'); eq(hs.groups[5].board, 2, 'coop8 g5 board=2'); eq(hs.groups[5].tag, 'AI', 'coop8 g5 tag AI')
  compareWithHost(R, { 2, 3, 4, 5, 6, 7, 8 }, 'coop8 initial sync')
  ok(clientSync(R, 2).stats.fullRecv >= 1, 'coop8 P2 fullRecv')

  -- 8 人输入（4 组行动手/旋转手；镜像经 host 生效） */
  local out0 = snapAt(R, 1)
  eq(clientSync(R, 1):input('left'), true, 'coop8 P1 left')
  eq(clientSync(R, 2):input('rot'), true, 'coop8 P2 rot')
  eq(clientSync(R, 3):input('left'), true, 'coop8 P3 left')
  eq(clientSync(R, 4):input('rot'), true, 'coop8 P4 rot')
  eq(clientSync(R, 5):input('left'), true, 'coop8 P5 left')
  eq(clientSync(R, 6):input('rot'), true, 'coop8 P6 rot')
  eq(clientSync(R, 7):input('left'), true, 'coop8 P7 left')
  eq(clientSync(R, 8):input('rot'), true, 'coop8 P8 rot')
  eq(clientSync(R, 5):input('soft'), true, 'coop8 P5 soft')
  eq(clientSync(R, 6):input('hold'), true, 'coop8 P6 hold')
  R:frames(12)
  ok(clientSync(R, 1).stats.inputs >= 10, 'coop8 host processed 10 inputs', clientSync(R, 1).stats.inputs)
  local hs2 = snapAt(R, 1)
  local rots = 0
  for i = 1, 4 do
    if (out0.groups[i].piece and out0.groups[i].piece.rot) ~= (hs2.groups[i].piece and hs2.groups[i].piece.rot) then rots = rots + 1 end
  end
  ok(rots >= 2, 'coop8 rotation hands changed >=2 groups rot', rots)
  compareWithHost(R, { 2, 3, 4, 5, 6, 7, 8 }, 'coop8 after 8-player inputs')
  -- hold 事件与落点：全队可见（合作无对手/无观战）
  local evHold = false
  for _, ev in ipairs(R.clients[4].events) do if ev.type == 'hold' then evHold = true end end
  ok(evHold, 'coop8 hold event forwarded to mirror')
  clearSocialWire(R)
  ok(clientSync(R, 3):sendSocial { type = 'mark', board = 2, col = 4, row = 0, group = 2 } == true, 'coop8 P3 mark send (forced board1)')
  R:frames(3)
  local hm, wm = hasWire(R.clients[8], 69)
  ok(hm, 'coop8 P8 received teammate mark')
  if wm then eq(wm.a, 3, 'coop8 69 from=3'); eq(wm.b, 1, 'coop8 69 board forced=1'); eq(wm.c, 4, 'coop8 69 col=4'); eq(wm.e, 2, 'coop8 69 group=2') end

  -- 技能：满充能 → 旋转手放技能 → 全控/充能/冷却/技能事件同步
  local eng = clientSync(R, 1).engine
  ok(eng ~= nil, 'coop8 host engine')
  ok(eng:setCharge(1, 40), 'coop8 setCharge g1=40')
  R:frames(2)
  eq(clientSync(R, 2):input('skill'), true, 'coop8 P2 (rotation) skill sent')
  R:frames(8)
  local hs3 = snapAt(R, 1)
  ok((hs3.groups[1].skillLeft or 0) > 0, 'coop8 skill active on g1', hs3.groups[1].skillLeft)
  eq(hs3.groups[1].fullControl, true, 'coop8 skill fullControl true')
  ok((hs3.groups[1].charge or 0) < 40, 'coop8 skill consumed charge', hs3.groups[1].charge)
  local evSkill = false
  for _, ev in ipairs(R.clients[5].events) do if ev.type == 'skill' and ev.group == 1 then evSkill = true end end
  ok(evSkill, 'coop8 skill event forwarded to mirror')
  compareWithHost(R, { 2, 3, 4, 5, 6, 7, 8 }, 'coop8 during skill')

  -- 负载预算：3 秒（180 帧）8 人活跃输入（4 组左右移动/旋转 + 一次技能；无硬降避免顶死）
  R:pump()
  local host = clientSync(R, 1)
  local basePkts = host.stats.packetsSent
  local baseFwd = R.stats.fwd
  local baseInts = R.stats.intsFwd
  local baseByKind, baseFwdKind = {}, {}
  for kk, vv in pairs(host.stats.byKindSent) do baseByKind[kk] = vv end
  for kk, vv in pairs(R.stats.byKindFwd) do baseFwdKind[kk] = vv end
  local baseRecv = {}
  for pid = 2, 8 do baseRecv[pid] = clientSync(R, pid).stats.packetsRecv end
  eng:setCharge(2, 40)
  for i = 1, 180 do
    local m = i % 8
    if m == 0 then clientSync(R, 1):input('left')
    elseif m == 1 then clientSync(R, 2):input('rot')
    elseif m == 2 then clientSync(R, 3):input('right')
    elseif m == 3 then clientSync(R, 4):input('rot')
    elseif m == 4 then clientSync(R, 5):input('left')
    elseif m == 5 then clientSync(R, 6):input('rot')
    elseif m == 6 then clientSync(R, 7):input('right')
    elseif m == 7 then clientSync(R, 8):input('rot') end
    if i == 30 then clientSync(R, 4):input('skill') end
    R:frame()
  end
  R:pump()
  local secs = 180 / 60
  local hostPps = (host.stats.packetsSent - basePkts) / secs
  local fwdPps = (R.stats.fwd - baseFwd) / secs
  local intsPps = (R.stats.intsFwd - baseInts) / secs
  local recvMax = 0
  for pid = 2, 8 do
    local r = (clientSync(R, pid).stats.packetsRecv - baseRecv[pid]) / secs
    if r > recvMax then recvMax = r end
  end
  print(string.format('LOAD coop8: host=%.1f pkt/s, serverFwd=%.1f pkt/s, ints=%.0f int/s, maxClientRecv=%.1f pkt/s, fullBurst=%d pkt',
    hostPps, fwdPps, intsPps, recvMax, fullState0 + fullHdr))
  do
    local parts = {}
    for kk, vv in pairs(host.stats.byKindSent) do
      local d = vv - (baseByKind[kk] or 0); if d > 0 then parts[#parts + 1] = kk .. ':' .. string.format('%.1f', d / secs) end
    end
    table.sort(parts); print('LOAD coop8 hostByKind pkt/s -> ' .. table.concat(parts, ' '))
    parts = {}
    for kk, vv in pairs(R.stats.byKindFwd) do
      local d = vv - (baseFwdKind[kk] or 0); if d > 0 then parts[#parts + 1] = kk .. ':' .. string.format('%.1f', d / secs) end
    end
    table.sort(parts); print('LOAD coop8 serverFwdByKind pkt/s -> ' .. table.concat(parts, ' '))
  end
  ok(hostPps <= 65, 'coop8 host packet rate within budget (<=65/s)', hostPps)
  ok(fwdPps <= 520, 'coop8 server forward rate within budget (<=520/s)', fwdPps)
  ok(intsPps <= 5200, 'coop8 server ints within budget (<=5200/s)', intsPps)
  ok(recvMax <= 65, 'coop8 client recv rate within budget (<=65/s)', recvMax)
  ok((fullState0 + fullHdr) <= 46, 'coop8 FULL burst within budget', fullState0 + fullHdr)
  compareWithHost(R, { 2, 3, 4, 5, 6, 7, 8 }, 'coop8 after load run')

  -- 最坏情形负载：4 组同时处于技能/冷却（组 HUD 每 0.1s 全变）+ 8 人持续左右移动（两块盘块/落点不断变）
  for gi = 1, 4 do eng:setCharge(gi, 40) end
  for _, pid in ipairs({ 2, 4, 6, 8 }) do clientSync(R, pid):input('skill') end
  R:frames(10)
  local hsW = snapAt(R, 1)
  local activeSkills = 0
  for gi = 1, 4 do if (hsW.groups[gi].skillLeft or 0) > 0 then activeSkills = activeSkills + 1 end end
  eq(activeSkills, 4, 'coop8 worst-load: all 4 groups casting skill')
  R:pump()
  local wBasePkts = host.stats.packetsSent
  local wBaseFwd = R.stats.fwd
  local wBaseRecv = {}
  for pid = 2, 8 do wBaseRecv[pid] = clientSync(R, pid).stats.packetsRecv end
  for i = 1, 120 do
    local m = i % 8
    local dir = (math.floor(i / 8) % 2 == 0) and 'left' or 'right'
    if m == 0 then clientSync(R, 1):input(dir)
    elseif m == 1 then clientSync(R, 2):input((dir == 'left') and 'right' or 'left')
    elseif m == 2 then clientSync(R, 3):input(dir)
    elseif m == 3 then clientSync(R, 4):input((dir == 'left') and 'right' or 'left')
    elseif m == 4 then clientSync(R, 5):input(dir)
    elseif m == 5 then clientSync(R, 6):input((dir == 'left') and 'right' or 'left')
    elseif m == 6 then clientSync(R, 7):input(dir)
    elseif m == 7 then clientSync(R, 8):input((dir == 'left') and 'right' or 'left') end
    R:frame()
  end
  R:pump()
  local wSecs = 120 / 60
  local wHost = (host.stats.packetsSent - wBasePkts) / wSecs
  local wFwd = (R.stats.fwd - wBaseFwd) / wSecs
  local wRecv = 0
  for pid = 2, 8 do
    local r = (clientSync(R, pid).stats.packetsRecv - wBaseRecv[pid]) / wSecs
    if r > wRecv then wRecv = r end
  end
  print(string.format('LOAD coop8 worst(all 4 groups skill + 8 movers): host=%.1f pkt/s, serverFwd=%.1f pkt/s, ints=%.0f int/s, maxClientRecv=%.1f pkt/s',
    wHost, wFwd, wFwd * 10, wRecv))
  ok(wHost <= 130, 'coop8 worst-load host rate bounded (<=130/s)', wHost)
  ok(wFwd <= 1000, 'coop8 worst-load server forward bounded (<=1000/s)', wFwd)
  ok(wRecv <= 130, 'coop8 worst-load client recv bounded (<=130/s)', wRecv)

  -- 非 host 伪造 SETTLE 被服务端忽略
  R:send(8, 777, 20, 1, 1, 2, 1, 10, 20, 100)
  R:frames(2)
  eq(R.match.stage, 'RUN', 'coop8 non-host SETTLE ignored'); eq(R.stats.settleAccepted, 0, 'coop8 non-host SETTLE not accepted')
  ok(clientSync(R, 8).phaseName() == 'MIRROR', 'coop8 P8 still mirror after fake SETTLE')
  -- 结束（时钟）：全员 DONE + 结果一致 + SETTLE
  eng:setClock(0.35, 60)
  local endFrame = 0
  for i = 1, 90 do
    R:frame()
    if R.match.stage == 'SETTLE' and clientSync(R, 1).endSeen and clientSync(R, 8).endSeen then endFrame = i break end
  end
  ok(endFrame > 0, 'coop8 end reported within frames', endFrame)
  R:frames(5)
  eq(R.match.stage, 'SETTLE', 'coop8 server SETTLE')
  eq(R.stats.settleAccepted, 1, 'coop8 SETTLE accepted once')
  local hr = clientSync(R, 1):result()
  ok(hr ~= nil, 'coop8 host result')
  eq(R.endResult.reason, 2, 'coop8 settle reason=time')
  eq(R.endResult.winnerRaw or 0, hr.winner or 0, 'coop8 settle winner matches host')
  for pid = 1, 8 do
    eq(clientSync(R, pid).phaseName(), 'DONE', 'coop8 DONE P' .. pid)
    ok(clientSync(R, pid):getView().result ~= nil, 'coop8 result P' .. pid)
  end
  compareWithHost(R, { 2, 3, 4, 5, 6, 7, 8 }, 'coop8 final result')
  R:dissolve()
  R:frames(2)
  for pid = 1, 8 do eq(clientSync(R, pid).phaseName(), 'IDLE', 'coop8 dissolve IDLE P' .. pid) end
end

-- ==========================================================================
-- B3. 8 端 4v4（2 盘 12 列 × 4 组）：全输入 + 团队社交隔离 + 结果
-- ==========================================================================
function scenarios.s3_4v4()
  local R = Relay.new { members = { 1, 2, 3, 4, 5, 6, 7, 8 } }
  R:makeAll()
  ok(R:open { id = 1, round = 1, mode = 1, host = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, stage = 'RUN', matchSeconds = 60 }, '4v4 open')
  R:frames(1)
  local f = waitSync(R, { 2, 3, 4, 5, 6, 7, 8 }, 40)
  ok(f > 0 and f < 40, '4v4 all synced', f)
  R:frames(2)
  local hs = snapAt(R, 1)
  eq(hs.boards[1].cols, 12, '4v4 b1 cols=12'); eq(hs.boards[2].cols, 12, '4v4 b2 cols=12'); eq(#hs.groups, 4, '4v4 groups=4')
  eq(hs.groups[1].players[1], 1, '4v4 g1 p1=1'); eq(hs.groups[2].players[2], 4, '4v4 g2 p2=4')
  eq(hs.groups[3].team, 2, '4v4 g3 team2'); eq(hs.groups[4].players[2], 8, '4v4 g4 p2=8')
  compareWithHost(R, { 2, 3, 4, 5, 6, 7, 8 }, '4v4 initial')
  eq(clientSync(R, 1):input('left'), true, '4v4 P1 left'); eq(clientSync(R, 2):input('rot'), true, '4v4 P2 rot')
  eq(clientSync(R, 3):input('left'), true, '4v4 P3 left'); eq(clientSync(R, 4):input('rot'), true, '4v4 P4 rot')
  eq(clientSync(R, 5):input('left'), true, '4v4 P5 left'); eq(clientSync(R, 6):input('rot'), true, '4v4 P6 rot')
  eq(clientSync(R, 7):input('hard'), true, '4v4 P7 hard'); eq(clientSync(R, 8):input('rot'), true, '4v4 P8 rot')
  R:frames(12)
  ok(clientSync(R, 1).stats.inputs >= 8, '4v4 host processed 8 inputs', clientSync(R, 1).stats.inputs)
  compareWithHost(R, { 2, 3, 4, 5, 6, 7, 8 }, '4v4 after inputs')
  -- 团队隔离
  clearSocialWire(R)
  ok(clientSync(R, 1):sendSocial { type = 'mark', board = 1, col = 4, row = 0, group = 1 } == true, '4v4 P1 mark')
  R:frames(3)
  for _, pid in ipairs({ 2, 3, 4 }) do ok(hasWire(R.clients[pid], 69), '4v4 team1 P' .. pid .. ' got P1 mark') end
  for _, pid in ipairs({ 5, 6, 7, 8 }) do ok(not hasWire(R.clients[pid], 69), '4v4 team2 P' .. pid .. ' must NOT get P1 mark') end
  clearSocialWire(R)
  ok(clientSync(R, 5):sendSocial { type = 'mark', board = 2, col = 6, row = 0, group = 3 } == true, '4v4 P5 mark')
  R:frames(3)
  for _, pid in ipairs({ 6, 7, 8 }) do ok(hasWire(R.clients[pid], 69), '4v4 team2 P' .. pid .. ' got P5 mark') end
  for _, pid in ipairs({ 1, 2, 3, 4 }) do ok(not hasWire(R.clients[pid], 69), '4v4 team1 P' .. pid .. ' must NOT get P5 mark') end
  clearSocialWire(R)
  ok(clientSync(R, 3):sendSocial { type = 'emote', msgId = 'thanks' } == true, '4v4 P3 emote')
  R:frames(3)
  for _, pid in ipairs({ 1, 2, 4, 5, 6, 7, 8 }) do ok(hasWire(R.clients[pid], 70), '4v4 P' .. pid .. ' got P3 emote') end
  ok(not hasWire(R.clients[3], 70), '4v4 sender excluded from emote')
  -- 结束：时钟
  clientSync(R, 1).engine:setClock(0.35, 60)
  local endFrame = 0
  for i = 1, 90 do R:frame(); if R.match.stage == 'SETTLE' and clientSync(R, 1).endSeen and clientSync(R, 8).endSeen then endFrame = i break end end
  ok(endFrame > 0, '4v4 end within frames', endFrame)
  R:frames(5)
  eq(R.match.stage, 'SETTLE', '4v4 SETTLE'); eq(R.stats.settleAccepted, 1, '4v4 SETTLE once')
  local hr = clientSync(R, 1):result()
  eq(R.endResult.winnerRaw or 0, hr.winner or 0, '4v4 settle winner matches host')
  for pid = 1, 8 do eq(clientSync(R, pid).phaseName(), 'DONE', '4v4 DONE P' .. pid) end
  compareWithHost(R, { 2, 3, 4, 5, 6, 7, 8 }, '4v4 final result')
  R:dissolve()
end

-- ==========================================================================
-- B4. 1v1 真实顶死 → winner/END/SETTLE/观战结果
-- ==========================================================================
function scenarios.s4_1v1_topout()
  local R = Relay.new { members = { 1, 2, 3 } }
  R:makeAll()
  ok(R:open { id = 1, round = 1, mode = 1, host = 1, players = { 1, 2 }, stage = 'RUN', matchSeconds = 60 }, '1v1 open')
  R:addSpectator(3)
  R:frames(1)
  local f = waitSync(R, { 2, 3 }, 40)
  ok(f > 0 and f < 40, '1v1 mirror+spectator synced', f)
  R:frames(2)
  compareWithHost(R, { 2, 3 }, '1v1 initial')
  -- 丢 END 给 P2：验证服务端 kind=20 广播兜底结果（END 与 SETTLE 双通道）
  R.dropFn = function(pkt, toPid) return toPid == 2 and pkt.kind == 36 end
  -- P1 连续硬降（每帧），P2 每 4 帧硬降一次 → P1 先堆到顶
  local done = false
  for i = 1, 300 do
    if not clientSync(R, 1).endSeen then
      clientSync(R, 1):input('hard')
      if i % 4 == 0 then clientSync(R, 2):input('hard') end
    end
    R:frame()
    if clientSync(R, 1).endSeen and R.match.stage == 'SETTLE' then done = true break end
  end
  ok(done, '1v1 topout ended within 300 frames')
  R.dropFn = nil
  R:frames(4)
  eq(clientSync(R, 2).stats.endRecv, 0, '1v1 P2 END was dropped')
  ok(clientSync(R, 2).stats.settleRecv >= 1, '1v1 P2 got result via kind=20 broadcast fallback', clientSync(R, 2).stats.settleRecv)
  ok(clientSync(R, 3).stats.endRecv >= 1, '1v1 spectator got END')
  local hr = clientSync(R, 1):result()
  ok(hr ~= nil, '1v1 host result')
  eq(hr and hr.reason, 'topout', '1v1 result reason=topout')
  eq(hr and hr.winner, 2, '1v1 winner=2 (P2) when P1 tops out')
  eq(hr and hr.board, 1, '1v1 losing board=1')
  local mr = clientSync(R, 2):result()
  eq(mr and mr.winnerRaw, 2, '1v1 mirror winnerRaw=2')
  eq(mr and mr.reason, 'topout', '1v1 mirror reason=topout')
  eq(mr and mr.board, 1, '1v1 mirror board=1')
  local spr = clientSync(R, 3):result()
  eq(spr and spr.reason, 'topout', '1v1 spectator got result')
  eq(R.stats.settleAccepted, 1, '1v1 SETTLE accepted once')
  eq(R.endResult.winnerRaw, 2, '1v1 server settle winner=2'); eq(R.endResult.reason, 1, '1v1 server settle reason=topout')
  eq(R.endResult.board, 1, '1v1 server settle board=1')
  local hasTopout = false
  for _, ev in ipairs(R.clients[2].events) do if ev.type == 'topout' then hasTopout = true end end
  ok(hasTopout, '1v1 topout event forwarded to mirror')
  for _, pid in ipairs({ 1, 2, 3 }) do eq(clientSync(R, pid).phaseName(), 'DONE', '1v1 DONE P' .. pid) end
  compareWithHost(R, { 2, 3 }, '1v1 final result')
  R:dissolve()
end

-- ==========================================================================
-- B5. host 掉线（RUN 中离开）：服务端 SETTLE+timeout=2；不做 host 迁移
-- ==========================================================================
function scenarios.s5_host_leave()
  local R = Relay.new { members = { 1, 2, 3, 4, 5 } }
  R:makeAll()
  ok(R:open { id = 1, round = 1, mode = 1, host = 1, players = { 1, 2, 3, 4 }, stage = 'RUN', matchSeconds = 60 }, 'hostleave open')
  R:addSpectator(5)
  R:frames(1)
  local f = waitSync(R, { 2, 3, 4, 5 }, 40)
  ok(f > 0 and f < 40, 'hostleave synced', f)
  R:frames(2)
  local snapBefore = snapAt(R, 2)
  R.disabled[1] = true
  ok(R:hostLeave(), 'server host leave')
  eq(R.match.host, 2, 'server host promoted to P2')
  eq(R.match.stage, 'SETTLE', 'server stage SETTLE on host leave')
  eq(R.match.timeout, 2, 'server timeout=2 (host left)')
  R:frames(6)
  for _, pid in ipairs({ 2, 3, 4, 5 }) do
    local s = clientSync(R, pid)
    eq(s.phaseName(), 'DONE', 'hostleave P' .. pid .. ' DONE (no migration)')
    eq(s.engine, nil, 'hostleave P' .. pid .. ' has no engine')
    ok(s:getView().result == nil, 'hostleave P' .. pid .. ' no fabricated result')
    ok(s:currentMatch().stage == 'SETTLE' and s:currentMatch().timeout == 2, 'hostleave P' .. pid .. ' sees SETTLE timeout=2')
    ok(not s.orphan, 'hostleave P' .. pid .. ' stopped cleanly via stage SETTLE')
  end
  eq(R.stats.settleAccepted, 0, 'hostleave server did not accept any SETTLE')
  local snapAfter = snapAt(R, 2)
  ok(#compareSnap(snapBefore, snapAfter) == 0, 'hostleave P2 keeps last state', table.concat(compareSnap(snapBefore, snapAfter), ' | '))
  local sent0 = 0
  for _, pid in ipairs({ 2, 3, 4, 5 }) do sent0 = sent0 + clientSync(R, pid).stats.packetsSent end
  R:frames(20)
  local sent1 = 0
  for _, pid in ipairs({ 2, 3, 4, 5 }) do sent1 = sent1 + clientSync(R, pid).stats.packetsSent end
  eq(sent1, sent0, 'hostleave no packets after stage SETTLE')
  R:dissolve()
end

-- ==========================================================================
-- B6. FULL 末包丢失（syncingTimeout）：缩小时限专测超时重请路径
-- ==========================================================================
function scenarios.s6_sync_timeout()
  local R = Relay.new { members = { 1, 2 }, opts = { syncingTimeout = 0.2 } }
  R:makeAll()
  ok(R:open { id = 1, round = 1, mode = 1, host = 1, players = { 1, 2 }, stage = 'RUN', matchSeconds = 60 }, 's6 open')
  R:frames(1)
  ok(waitSync(R, { 2 }, 40) > 0, 's6 initial sync')
  R:frames(2)
  local rt0 = clientSync(R, 2).stats.resyncTimeouts
  local dropDone = true
  R.dropFn = function(pkt, toPid)
    if dropDone and toPid == 2 and pkt.kind == 32 and pkt.from == 1 and ((pkt.c or 0) & 15) == 6 then
      dropDone = false
      return true
    end
    return false
  end
  clientSync(R, 2):requestResync('manual')
  for _ = 1, 40 do
    R:frame()
    if clientSync(R, 2).stats.resyncTimeouts > rt0 then break end
  end
  ok(clientSync(R, 2).stats.resyncTimeouts > rt0, 's6 syncing timeout re-request when SYNC_DONE lost', clientSync(R, 2).stats.resyncTimeouts)
  R.dropFn = nil
  ok(waitSync(R, { 2 }, 80) > 0, 's6 mirror recovers after syncing timeout')
  R:frames(2)
  compareWithHost(R, { 2 }, 's6 after syncing timeout')
  R:dissolve()
end

-- ==========================================================================
-- 运行
-- ==========================================================================
testCodec()
print('codec done: pass=' .. pass .. ' fail=' .. fail)
local order = { 's1_3v3', 's2_coop8', 's3_4v4', 's4_1v1_topout', 's5_host_leave', 's6_sync_timeout' }
for _, name in ipairs(order) do
  local fn = scenarios[name]
  local p0, f0 = pass, fail
  local okRun, err = pcall(fn)
  if not okRun then fail = fail + 1; print('SCENARIO ERROR ' .. name .. ' :: ' .. tostring(err)) end
  print(string.format('scenario %-10s pass=+%d fail=+%d', name, pass - p0, fail - f0))
end
print(string.format('== sync_v14: %d passed, %d failed ==', pass, fail))
if fail > 0 then os.exit(1) end
os.exit(0)
