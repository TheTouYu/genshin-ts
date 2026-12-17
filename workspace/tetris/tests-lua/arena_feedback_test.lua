--[[==========================================================================
 tests-lua/arena_feedback_test.lua —— v6.91 多人大屏反馈（音效 + 动画描述）验收
 ----------------------------------------------------------------------------
 跑法：node qxqy/run-l0.mjs arena_feedback
 覆盖：
   A. core_arena 预览 2-deep lookahead：next2Name 与 core_rng 逐块同序、不改 RNG；
      GROUP.g 高位 20..22 顺带 next2Name（低 20 位 PID 不变；旧包高位 0→nil；不增包/字数）；
      判脏只比较 g 低 20 位（仅第二格变化不发 GROUP 包）。
   B. scr_arena 反馈提取（真实 core_arena + wire + 中继模型，host/mirror 双端）：
        move / rotate / hold / lock / collide / clear / garbage / skill / skill-fail /
        mirror 本地 skill-fail / 结束 onEnd；host 落地格与 mirror 推定落点格一致；
        clear 后 mirror 不补播锁音；镜像只发 30/31、不因反馈多发包。
   C. fx.arenaFeedback（音效 id/force 复用单机 audio.lua + 效果条目生命周期/过期/节流/升级/over）。
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(p) return assert(loadfile(ROOT .. '/' .. p))() end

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
local AUDIO = load('lua/tetris/audio.lua')
local FXM = load('lua/tetris/fx.lua')
local VFX = load('lua/tetris/view_fx.lua')

local pass, fail = 0, 0
local function ok(cond, label, detail)
  if cond then pass = pass + 1
  else fail = fail + 1; print('FAIL ' .. label .. (detail ~= nil and (' :: ' .. tostring(detail)) or '')) end
end
local function eq(a, b, label)
  ok(a == b, label, 'got=' .. tostring(a) .. ' want=' .. tostring(b))
end
local function sortedCellStr(cells)
  if type(cells) ~= 'table' then return '' end
  local out = {}
  for i = 1, #cells do out[#out + 1] = tostring(cells[i].col) .. '@' .. tostring(cells[i].row) end
  table.sort(out)
  return table.concat(out, ',')
end
local function findEv(list, pred, from)
  for i = from or 1, #list do if pred(list[i]) then return list[i], i end end
  return nil
end
local function countEv(list, pred, from)
  local n = 0
  for i = from or 1, #list do if pred(list[i]) then n = n + 1 end end
  return n
end

local function arenaSpec(extra)
  local s = { pieces = P_MOD.new { shapes = CFG.SHAPES, cols = CFG.COLS }, boardModule = BM,
    rngModule = RNG, skill = SK, arenaBoard = AB, num = CFG.NUM, garbageColor = CFG.COL_GRAY,
    seed = 20261214, matchSeconds = 60, aiLevel = 2, aiDelay = 999 }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

local function baseMatch(over)
  local m = { id = 1, round = 1, mode = 1, host = 1, players = { 1, 2 },
    names = { [1] = '甲', [2] = '乙' }, ready = {}, left = 0, stage = 'RUN', matchSeconds = 60 }
  for k, v in pairs(over or {}) do m[k] = v end
  return m
end

-- ==========================================================================
-- A. core_arena 2-deep 预读（next2Name）+ 镜像预览边界
-- ==========================================================================
do
  local A = ARENA.new(arenaSpec())
  local m = baseMatch({ mode = 0, host = 1, players = { 1, 2 } }) -- 合作 2 人：1 组(NaN? 1对)+AI
  local okB = A:begin(m)
  ok(okB == true, 'A1 begin')
  local s0 = A:snapshot()
  local g1 = s0.groups[1]
  -- 组1 rng 种子 = seedBase + (gid-1)*7919 = 20261214；逐块与 core_rng 同序
  local R1 = RNG.new({ seed = 20261214 })
  local q = {}
  local p1, p2, p3 = R1.take(q), R1.take(q), R1.take(q)
  eq(g1.piece.name, p1, 'A2 首块=core_rng 第1块')
  eq(g1.nextName, p2, 'A3 nextName=core_rng 第2块（与旧实现同）')
  eq(g1.next2Name, p3, 'A4 next2Name=core_rng 第3块（新增预读，不改序列）')
  -- 预读未改变后续：硬降一块后 piece=第2块、nextName=第3块、next2Name=第4块
  local R2 = RNG.new({ seed = 20261214 })
  local q2 = {}
  local a1, a2, a3, a4 = R2.take(q2), R2.take(q2), R2.take(q2), R2.take(q2)
  eq(a1, p1, 'A5 fresh rng 第1块一致'); eq(a3, p3, 'A6 fresh rng 第3块一致')
  A:input(1, 'hard'); A:step(0)
  local s1 = A:snapshot()
  eq(s1.groups[1].piece.name, p2, 'A7 预读后第2块正常出块')
  eq(s1.groups[1].nextName, p3, 'A8 出块后 nextName=第3块')
  eq(s1.groups[1].next2Name, a4, 'A9 出块后 next2Name=第4块（序列未漂）')
  -- 组2（AI）也逐块同序：种子 = seedBase + 7919
  local g2 = s0.groups[2]
  local Rg = RNG.new({ seed = 20261214 + 7919 })
  local q3 = {}
  eq(g2.piece.name, Rg.take(q3), 'A10 组2 首块同序')
  eq(g2.nextName, Rg.take(q3), 'A11 组2 nextName 同序')
  eq(g2.next2Name, Rg.take(q3), 'A12 组2 next2Name 同序')
  eq(g1.cdMax, 18, 'A13 cdMax 暴露（core_mp_skill.NUM.CD）')
  A:finish()

  -- A14+：GROUP.g 高位顺带 next2Name（低 20 位 PID 语义不变；旧包高位 0 → nil）
  local gd = { id = 2, board = 1, slot = 2, team = 1, role = 'double', players = { 3, 7 },
    active = true, offline = false, fullControl = false, waitingSpawn = false, topout = false,
    canHold = true, score = 123456, lines = 123, level = 12, combo = 7, b2b = true, charge = 40,
    cd = 17.3, skillLeft = 10.4, skillDuration = 10.4, holdName = 'I', nextName = 'L', next2Name = 'S' }
  local gc, gd2, ge, gf, gg = W.packGroup(gd, 2, 1)
  local ret = { W.packGroup(gd, 2, 1) }
  eq(#ret, 5, 'A14 packGroup 仍只返回 5 个字（不增字数）')
  local ug = W.unpackGroup(gc, gd2, ge, gf, gg)
  eq(ug.nextName, 'L', 'A15 nextName 原字段不变')
  eq(ug.next2Name, 'S', 'A16 GROUP.g 高位 20..22 解出 next2Name')
  eq(ug.players[1], 3, 'A17 低 20 位 PID1 不变'); eq(ug.players[2], 7, 'A18 低 20 位 PID2 不变')
  ok(gg >= 0 and gg < (1 << 23), 'A19 g 字占 23 bit（不越 31bit 线字上限）', gg)
  -- 旧端/旧包兼容：高位清零等价于旧包（next2Name=nil），低 20 位解码完全一致
  local oldG = gg & 0xFFFFF
  local ugOld = W.unpackGroup(gc, gd2, ge, gf, oldG)
  eq(ugOld.next2Name, nil, 'A20 旧包高位 0 → next2Name=nil')
  eq(ugOld.nextName, 'L', 'A21 旧包 nextName 照常解出')
  eq(ugOld.players[1], 3, 'A22 旧包 PID1 照常解出'); eq(ugOld.players[2], 7, 'A23 旧包 PID2 照常解出')
  -- 未带 next2Name 的新包：高位 0，解出 nil
  local gdNo = {}; for k, v in pairs(gd) do gdNo[k] = v end; gdNo.next2Name = nil
  local nc, nd, ne, nf, ng = W.packGroup(gdNo, 2, 1)
  eq((ng >> 20) & 7, 0, 'A24 无 next2Name 时高位为 0')
  eq(W.unpackGroup(nc, nd, ne, nf, ng).next2Name, nil, 'A25 无 next2Name 包解出 nil')
  -- 名字边界：7 个名字都可编码/解码
  for i, nm in ipairs(W.NAME_ORDER) do
    local x = { id = 1, board = 1, slot = 1, players = { 1, 2 }, nextName = nm, next2Name = nm }
    local c1, d1, e1, f1, g1w = W.packGroup(x, 1, 1)
    local u = W.unpackGroup(c1, d1, e1, f1, g1w)
    eq(u.next2Name, nm, 'A26 next2Name roundtrip ' .. nm)
  end
end

-- A27+：ROW.c bits12..15 静默锁槽位掩码（仅 4 位，d..g 不动；旧端掩码忽略；不增字数）
do
  local cols = 10
  local fill = CFG.SHAPES.I.color
  local words = {}
  for r = 1, 2 do
    local row = {}
    for c = 1, cols do row[c] = ((c + r) % 3 == 0) and fill or 0 end
    words[r] = W.rowWord(row, cols)
  end
  for _, n in ipairs({ 1, 2 }) do
    local wl = (n == 2) and words or { words[1] }
    local c, d, e, f, g = W.packRowSub(2, 19, wl, cols)
    for mask = 0, 15 do
      local c2 = c | ((mask & 15) << 12)
      ok(c2 <= 0x7FFFFFFF, 'A27 c+掩码仍 ≤ 0x7FFFFFFF n=' .. n .. ' mask=' .. mask)
      eq(c2 & 0xFFF, c, 'A28 掩码不动 c 低 12 位 n=' .. n .. ' mask=' .. mask)
      eq((c2 >> 12) & 15, mask, 'A29 c[12..15] 即槽位掩码 n=' .. n .. ' mask=' .. mask)
      eq(c2 >> 16, 0, 'A30 c 高位 16..30 保持 0 n=' .. n .. ' mask=' .. mask)
      local r0 = W.unpackRowSub(c, d, e, f, g, cols)
      local r1 = W.unpackRowSub(c2, d, e, f, g, cols)
      eq(r1.board, r0.board, 'A31 旧解码 board 不变'); eq(r1.start, r0.start, 'A32 旧解码 start 不变')
      eq(r1.count, r0.count, 'A33 旧解码 count 不变')
      local same = true
      for row = 1, 20 do
        local a, b = r0.rows[row], r1.rows[row]
        if (a ~= nil) ~= (b ~= nil) then same = false
        elseif a then for cc = 1, cols do if a[cc] ~= b[cc] then same = false end end end
      end
      ok(same, 'A34 旧解码器忽略 c 高位（行内容逐格相同）n=' .. n .. ' mask=' .. mask)
    end
  end
  -- slot 4 位映射：bit12=slot1 .. bit15=slot4；旧包/普通锁高位 0
  local c0, d0, e0, f0, g0 = W.packRowSub(1, 1, { words[1] }, cols)
  eq((c0 >> 12) & 15, 0, 'A35 旧包/普通锁 ROW 无掩码（c[12..15]=0）')
  for slot = 1, 4 do
    local cOne = c0 | ((1 << (slot - 1)) << 12)
    eq((cOne >> 12) & 15, 1 << (slot - 1), 'A36 slot' .. slot .. ' 对应 bit' .. (11 + slot))
  end
  eq((c0 | (0xF << 12)) >> 16, 0, 'A37 掩码只占 c[12..15]（d..g 与 c 其余位均不动）')
  -- 线协议未加入任何记录结构；ROW 元数据只有 c 的 4 位
  eq(W.packRowLockRecord, nil, 'A38 线协议不加记录 helper/字段')
  eq(W.readRowMeta, nil, 'A39 线协议不加 readRowMeta')
end
-- ==========================================================================
-- B. scr_arena host/mirror 反馈提取（真实引擎 + 线协议 + 中继）
-- ==========================================================================
local H = {}
H.__index = H
local function specFor(seed)
  return { pieces = P_MOD.new { shapes = CFG.SHAPES, cols = CFG.COLS }, boardModule = BM,
    rngModule = RNG, skill = SK, arenaBoard = AB, num = CFG.NUM, garbageColor = CFG.COL_GRAY,
    seed = seed or 20261214, matchSeconds = 60, aiLevel = 2, aiDelay = 999 }
end
function H.new(match, opts, seed)
  local h = setmetatable({ T = 0, out = {}, sent = { host = {}, mirror = {} },
    hostFb = {}, mirFb = {}, hostEnds = {}, mirEnds = {}, sendCount = { host = 0, mirror = 0 } }, H)
  local function mk(pid, isMirror)
    return SYNC.new { wire = W, config = CFG, arena = ARENA, arenaSpec = specFor(seed), opts = opts,
      selfId = function() return pid end,
      isSpectator = function() return pid == 2 end,
      now = function() return h.T end,
      send = function(seq, kind, a, b, c, d, e, f, g)
        local p = { from = pid, seq = seq, kind = kind, a = a, b = b, c = c, d = d, e = e, f = f, g = g }
        local key = pid == 1 and 'host' or 'mirror'
        h.sent[key][#h.sent[key] + 1] = p
        h.sendCount[key] = h.sendCount[key] + 1
        h.out[#h.out + 1] = p
        return true
      end,
      onEnd = function(res)
        if pid == 1 then h.hostEnds[#h.hostEnds + 1] = res
        else h.mirEnds[#h.mirEnds + 1] = res end
      end,
      onEvent = function() end,
    }
  end
  h.host = mk(1, false)
  h.mirror = mk(2, true)
  h.host:setMatch(match)
  h.mirror:setMatch(match)
  return h
end
function H:collect()
  local hf = self.host:takeFeedback()
  for i = 1, #hf do self.hostFb[#self.hostFb + 1] = hf[i] end
  local mf = self.mirror:takeFeedback()
  for i = 1, #mf do self.mirFb[#self.mirFb + 1] = mf[i] end
end
function H:relay()
  local q = self.out
  self.out = {}
  for i = 1, #q do
    local p = q[i]
    if p.kind == 30 or p.kind == 31 then
      if p.from == 2 then self.host:onRelay(p) end
    elseif p.kind == 32 or p.kind == 33 or p.kind == 36 then
      if p.from == 1 then
        if self.stripRowMeta and p.kind == 32 and ((p.c & 15) == 1) then
          -- 模拟旧 host（无 ROW 高位元数据）：把 c 低 12 位 / d,e,f 低 22 位以外全部清零
          self.mirror:onRelay({ from = p.from, seq = p.seq, kind = p.kind, a = p.a, b = p.b,
            c = p.c & 0xFFF, d = p.d & 0x3FFFFF, e = p.e & 0x3FFFFF, f = p.f & 0x3FFFFF,
            g = p.g & 0x3FFFFF })
        else
          self.mirror:onRelay(p)
        end
      end
    end
  end
end
function H:step(dt)
  dt = dt or (1 / 30)
  self.T = self.T + dt
  self.host:tick(dt)
  self:collect()
  self.mirror:tick(dt)
  self:collect()
  self:relay()
end
function H:settle(n)
  for _ = 1, n or 25 do self:step() end
  self.hostFb, self.mirFb = {}, {}
end
function H:input(who, act, wait)
  local net = who == 'host' and self.host or self.mirror
  local markH, markM = #self.hostFb + 1, #self.mirFb + 1
  local okI, why = net:input(act)
  for _ = 1, wait or 6 do self:step() end
  return okI, why, markH, markM
end

-- B1 基础操作：move / rotate / hold / lock；host 与 mirror 各播一次、落点格一致
do
  local h = H.new(baseMatch())
  h:settle(26)
  local p0 = h.host:getSnapshot().groups[1].piece
  ok(p0 ~= nil and p0.name == 'O', 'B1 seed 首块 O', p0 and p0.name)
  local mSnap0 = h.mirror:getSnapshot()
  local hSnap0 = h.host:getSnapshot()
  ok(hSnap0.groups[1].next2Name ~= nil, 'B2a host 快照有 next2Name')
  eq(mSnap0.groups[1].next2Name, hSnap0.groups[1].next2Name,
    'B2b 镜像 next2Name 由 GROUP.g 高位同步（两格预览一致）')
  ok(mSnap0.groups[1].nextName ~= nil, 'B3 镜像仍有 nextName')
  eq(mSnap0.groups[1].cdMax, 18, 'B4 镜像 cdMax=18')

  -- left
  local _, _, mh0, mm0 = h:input('host', 'left')
  local hm = findEv(h.hostFb, function(e) return e.type == 'move' and e.board == 1 and e.group == 1 end, mh0)
  local mm = findEv(h.mirFb, function(e) return e.type == 'move' and e.board == 1 and e.group == 1 end, mm0)
  ok(hm ~= nil and hm.dir == -1 and hm.source == 'host', 'B5 host left→move', hm and hm.dir)
  ok(mm ~= nil and mm.dir == -1 and mm.source == 'mirror', 'B6 mirror 差分→move', mm and mm.dir)
  eq(countEv(h.hostFb, function(e) return e.type == 'move' and e.board == 1 end, mh0), 1, 'B7 host move 恰一次')
  eq(countEv(h.mirFb, function(e) return e.type == 'move' and e.board == 1 end, mm0), 1, 'B8 mirror move 恰一次')

  -- rot
  _, _, mh0, mm0 = h:input('host', 'rot')
  local hr = findEv(h.hostFb, function(e) return e.type == 'rotate' and e.board == 1 end, mh0)
  local mr = findEv(h.mirFb, function(e) return e.type == 'rotate' and e.board == 1 end, mm0)
  ok(hr ~= nil and hr.source == 'host', 'B9 host rot→rotate')
  ok(mr ~= nil and mr.source == 'mirror', 'B10 mirror 差分→rotate')

  -- hold（空槽）：host 发 hold 事件；mirror 也由转发 hold 事件触发，不误判为 lock
  _, _, mh0, mm0 = h:input('host', 'hold')
  local hh = findEv(h.hostFb, function(e) return e.type == 'hold' and e.board == 1 end, mh0)
  local mhold = findEv(h.mirFb, function(e) return e.type == 'hold' and e.board == 1 end, mm0)
  ok(hh ~= nil and hh.forced == false, 'B11 host hold 事件')
  ok(mhold ~= nil and mhold.source == 'mirror', 'B12 mirror hold 事件')
  eq(countEv(h.mirFb, function(e) return e.type == 'lock' and e.board == 1 end, mm0), 0, 'B13 mirror hold 不误判锁')

  -- hard drop：host lock 格 / mirror 推定落点格一致
  _, _, mh0, mm0 = h:input('host', 'hard', 6)
  local hl = findEv(h.hostFb, function(e) return e.type == 'lock' and e.board == 1 end, mh0)
  local ml = findEv(h.mirFb, function(e) return e.type == 'lock' and e.board == 1 end, mm0)
  ok(hl ~= nil and hl.cleared == 0 and #(hl.cells or {}) == 4, 'B14 host lock cleared=0 cells=4')
  ok(ml ~= nil and ml.source == 'mirror', 'B15 mirror 差分→lock（普通锁保持即时 PIECE 推断）', ml and ml.source)
  eq(sortedCellStr(ml and ml.cells), sortedCellStr(hl and hl.cells), 'B16 host/mirror 落点格一致')
  eq(countEv(h.mirFb, function(e) return e.type == 'lock' and e.board == 1 end, mm0), 1, 'B17 mirror lock 恰一次')
  eq(countEv(h.hostFb, function(e) return e.type == 'lock' and e.board == 1 end, mh0), 1, 'B18 host lock 恰一次')

  -- 包种类：host 只发 STATE/FULL/END/SETTLE，mirror 只发 INPUT/RESYNC
  local hk, mk = {}, {}
  for _, p in ipairs(h.sent.host) do hk[p.kind] = (hk[p.kind] or 0) + 1 end
  for _, p in ipairs(h.sent.mirror) do mk[p.kind] = (mk[p.kind] or 0) + 1 end
  local okH = true
  for k in pairs(hk) do if k ~= 32 and k ~= 33 and k ~= 36 and k ~= 20 then okH = false end end
  local okM = true
  for k in pairs(mk) do if k ~= 30 and k ~= 31 then okM = false end end
  ok(okH, 'B19 host 包种类仅 32/33/36/20（无新增通信）', next(hk))
  ok(okM, 'B20 mirror 包种类仅 30/31（无新增通信）', next(mk))
  -- 镜像输入 3 次（left/rot/hold/hard 中 mirror 只发自己的输入；这里 host 本地输入应 0 条 mirror 30）
  eq(mk[30] or 0, 0, 'B21 host 本地输入不产生 mirror INPUT 包')
  -- 取反馈/呈现不增加任何发包
  local before = h.sendCount.host + h.sendCount.mirror
  h.host:takeFeedback(); h.mirror:takeFeedback()
  eq(h.sendCount.host + h.sendCount.mirror, before, 'B22 takeFeedback 零发包')
end

-- B1b 发包节奏不变（不加 lock 强制 PIECE 提前）：镜像落点格在 ROW 先到 / PIECE 先到两种
-- 顺序下都必须与 host 的 lock.cells 一致（前者走盘面形状匹配，后者走旧盘下落推算）。
do
  local cases = {
    { name = 'ROW-first', opts = { pieceEvery = 0.05, rowsEvery = 0, ghostEvery = 9, groupEvery = 9, fullPeriod = 0 } },
    { name = 'PIECE-first', opts = { pieceEvery = 0, rowsEvery = 9, ghostEvery = 9, groupEvery = 9, fullPeriod = 0 } },
  }
  for _, c in ipairs(cases) do
    local h = H.new(baseMatch({ round = 3 }), c.opts)
    h:settle(26)
    h:input('host', 'left', 2) -- 先让 host 发一次 PIECE，再紧接着硬降（<pieceEvery）
    local _, _, mh0, mm0 = h:input('host', 'hard', 8)
    local hl = findEv(h.hostFb, function(e) return e.type == 'lock' and e.board == 1 end, mh0)
    local ml = findEv(h.mirFb, function(e) return e.type == 'lock' and e.board == 1 end, mm0)
    ok(hl ~= nil and ml ~= nil, 'B17b-' .. c.name .. ' host/mirror lock 均触发',
      (hl and sortedCellStr(hl.cells)) .. ' / ' .. (ml and sortedCellStr(ml.cells)))
    eq(sortedCellStr(ml and ml.cells), sortedCellStr(hl and hl.cells),
      'B17c-' .. c.name .. ' mirror 落点格=host 实际锁定格')
    eq(countEv(h.mirFb, function(e) return e.type == 'lock' and e.board == 1 end, mm0), 1,
      'B17d-' .. c.name .. ' mirror lock 恰一次')
  end
end

-- B1c GROUP.g 判脏只比较低 20 位：仅 next2Name 变化不得多发 GROUP 包；nextName 变化才发，
-- 且同一包内同时携带 nextName + next2Name（不增包数/字数）。
do
  local h = H.new(baseMatch({ round = 4 }))
  h:settle(26)
  local g0 = h.host:getSnapshot().groups[1]
  local baseNext, baseNext2 = g0.nextName, g0.next2Name
  ok(baseNext ~= nil and baseNext2 ~= nil, 'B17e 初始 next/next2 非空')
  local fakeNext = (baseNext == 'L') and 'O' or 'L'
  local fakeNext2 = (baseNext2 == 'T') and 'S' or 'T'
  local _, _, _, _, gg0 = W.packGroup(g0, 1, 1)
  local low0 = gg0 & 0xFFFFF
  local function groupPkts()
    local out = {}
    for i = 1, #h.sent.host do
      local p = h.sent.host[i]
      if p.kind == 32 and ((p.c & 15) == 3) then out[#out + 1] = p end
    end
    return out
  end
  local origSnap = h.host.engine.snapshot
  local mode = 0
  h.host.engine.snapshot = function(self)
    local s = origSnap(self)
    if s and mode >= 1 then
      for i = 1, #s.groups do
        local g = s.groups[i]
        if g.id == 1 then
          if mode >= 2 then g.nextName = fakeNext end
          g.next2Name = fakeNext2
        end
      end
    end
    return s
  end
  local before = #groupPkts()
  mode = 1
  for _ = 1, 8 do h:step() end
  eq(#groupPkts() - before, 0, 'B17f 仅 next2Name 变化不发 GROUP 包（判脏只看 g 低 20 位）')
  mode = 2
  local before2 = #groupPkts()
  for _ = 1, 4 do h:step() end
  local gps = groupPkts()
  eq(#gps - before2, 1, 'B17g nextName 变化才发 1 个 GROUP 包')
  if #gps > 0 then
    local p = gps[#gps]
    local u = W.unpackGroup(p.c, p.d, p.e, p.f, p.g)
    eq(u.nextName, fakeNext, 'B17h 包内 nextName=新值')
    eq(u.next2Name, fakeNext2, 'B17i 同包携带 next2Name')
    eq(p.g & 0xFFFFF, low0, 'B17j g 低 20 位（PID）保持原值')
    eq(u.players[1], 1, 'B17k 低 20 位解出 PID1=1')
    eq(p.g, low0 | ((W.nameIdx(fakeNext2) & 7) << 20), 'B17l 高位仅放 next2Name（20..22）')
  end
  h.host.engine.snapshot = origSnap
end

-- B1d 静默锁（连续同形跨袋边界）：host 仅在 ROW.c[12..15] 标该 slot 一位；
-- 镜像回收已有 PIECE 姿态用原有落点推算补一次锁反馈（不要求无损几何）；
-- 旧 host（高位被忽略）镜像不会硬造；新 host 下 host/mirror 锁音逐次一致。
do
  local function runSilent(strip)
    local h = H.new(baseMatch({ round = 6 }), nil, 5) -- seed 5：第 7 次硬降出现同名同字出生（跨袋边界）
    if strip then h.stripRowMeta = true end
    h:settle(26)
    local prevWord = W.packPiece(h.host:getSnapshot().groups[1].piece)
    local hostLocks, mirLocks = 0, 0
    local hostByDrop, mirByDrop = {}, {}
    local silentDrop, hostSilentCells, mirSilent = nil, nil, nil
    for drop = 1, 10 do
      h.hostFb, h.mirFb = {}, {}
      assert(h.host:input('hard'))
      for _ = 1, 6 do h:step() end
      local snap = h.host:getSnapshot()
      if snap.result then break end
      local w = snap.groups[1].piece and W.packPiece(snap.groups[1].piece) or 0
      local hl = findEv(h.hostFb, function(e) return e.type == 'lock' and e.board == 1 end)
      local ml = findEv(h.mirFb, function(e) return e.type == 'lock' and e.board == 1 end)
      if hl then hostLocks = hostLocks + 1; hostByDrop[drop] = sortedCellStr(hl.cells) end
      if ml then mirLocks = mirLocks + 1; mirByDrop[drop] = sortedCellStr(ml.cells) end
      if hl and w == prevWord and prevWord ~= 0 then
        silentDrop, hostSilentCells, mirSilent = drop, hl.cells, ml
        break
      end
      prevWord = w
    end
    local masks = {}
    for _, p in ipairs(h.sent.host) do
      if p.kind == 32 and ((p.c & 15) == 1) then
        local mask = (p.c >> 12) & 15
        if mask ~= 0 then masks[#masks + 1] = { mask = mask, c = p.c } end
      end
    end
    return h, { hostLocks = hostLocks, mirLocks = mirLocks, hostByDrop = hostByDrop,
      mirByDrop = mirByDrop, silentDrop = silentDrop, hostSilentCells = hostSilentCells,
      mirSilent = mirSilent, masks = masks }
  end

  local hNew, rNew = runSilent(false)
  ok(rNew.silentDrop ~= nil, 'B18a seed5 第7次硬降=静默锁（新块字==上次已发字）', tostring(rNew.silentDrop))
  eq(rNew.silentDrop, 7, 'B18b 静默锁发生在第 7 次硬降（袋边界同名）')
  ok(rNew.mirSilent ~= nil and rNew.mirSilent.source == 'mirror-metadata', 'B18c mirror 静默锁来源=mirror-metadata',
    rNew.mirSilent and rNew.mirSilent.source)
  ok(rNew.mirSilent and type(rNew.mirSilent.cells) == 'table' and #rNew.mirSilent.cells == 4,
    'B18d 镜像静默锁带 4 格反馈（回收 PIECE 已有姿态做原有推算；不要求无损几何）')
  eq(rNew.hostLocks, rNew.mirLocks, 'B18e 新 host：镜像锁音次数=host（无漏播）')
  local allDropsHaveMirror = true
  for drop, hs in pairs(rNew.hostByDrop) do
    if rNew.mirByDrop[drop] == nil then allDropsHaveMirror = false end
  end
  ok(allDropsHaveMirror, 'B18f 每次锁定 host/mirror 都有锁反馈（普通锁保持原 PIECE 即时推断）')
  eq(#rNew.masks, 1, 'B18g 仅静默锁带 ROW.c[12..15] 掩码（普通 6 次锁 0 标记）')
  ok(rNew.masks[1] ~= nil and rNew.masks[1].mask == 1, 'B18h 掩码=slot1 对应 bit12（0x1）')
  eq(rNew.masks[1] and (rNew.masks[1].c >> 16), 0, 'B18i c 高位 16..30 保持 0（d..g 不改）')
  eq(hNew.host.stats.rowMetaSent, 1, 'B18j rowMetaSent=1（只有静默锁 1 条）'); eq(hNew.host.stats.rowMetaDropped, 0, 'B18k rowMetaDropped=0')
  -- 元数据只占未用位：ROW 包原有字段仍可被旧解码器（掩码）还原
  local rowMetaPackets = 0
  for _, p in ipairs(hNew.sent.host) do
    if p.kind == 32 and ((p.c & 15) == 1) then
      if ((p.c >> 12) & 15) ~= 0 then rowMetaPackets = rowMetaPackets + 1 end
    end
  end
  eq(rowMetaPackets, 1, 'B18l 掩码只附在 1 个既有 ROW 包上（不增包）')

  -- 对照：把 ROW 高位剥掉（模拟旧 host/旧包）→ 镜像不硬造静默锁，只保留可靠推断的锁
  local _, rOld = runSilent(true)
  ok(rOld.silentDrop ~= nil, 'B18m 旧包对照仍出现静默锁')
  ok(rOld.mirSilent == nil, 'B18n 旧 host：镜像不为静默锁硬造反馈')
  eq(rOld.mirLocks, rOld.hostLocks - 1, 'B18o 旧 host：镜像只少这一次（其余 6 次照常由 PIECE 即时推断）')
end

-- B2 碰撞：host 被墙挡的输入 → collide（带接触格）；DAS 连发仅记事件，节流在 presenter
do
  local h = H.new(baseMatch())
  h:settle(26)
  local guard = 0
  local collideEv = nil
  local firstCollideIdx = nil
  while guard < 12 do
    guard = guard + 1
    local _, _, mh0, mm0 = h:input('host', 'left')
    local ce = findEv(h.hostFb, function(e) return e.type == 'collide' and e.board == 1 end, mh0)
    if ce then collideEv = ce; firstCollideIdx = mh0; break end
  end
  ok(collideEv ~= nil and collideEv.source == 'host' and collideEv.action == 'left', 'B23 撞墙输入→collide')
  ok(collideEv ~= nil and #(collideEv.cells or {}) == 4, 'B24 collide 带 4 个接触格')
  eq(guard, 5, 'B25 O 块从 x=5 左移 4 次，第 5 次撞墙')
  -- mirror 不转发 input，因此不产生被挡 collide（边界）；它只从状态差分得到 move
  eq(countEv(h.mirFb, function(e) return e.type == 'collide' end), 0, 'B26 镜像不从 input 造 collide')
  -- 继续连按两次：host 每次 ok=false 都产生 collide 事件（presenter 节流）
  local _, _, mh1 = h:input('host', 'left')
  local _, _, mh2 = h:input('host', 'left')
  eq(countEv(h.hostFb, function(e) return e.type == 'collide' end, firstCollideIdx), 3, 'B27 连按 3 次→3 个 collide 事件')
end

-- B2b 镜像本人撞墙：本地预检（与 host 同一 core_arena_board 判定）在按键当帧给 collide；
-- host 处理被挡 INPUT 也给 collide；输入照旧发（只增既有 INPUT 包，无新包种类）。
do
  local h = H.new(baseMatch())
  h:settle(26)
  local baseMirrorSends = h.sendCount.mirror
  local markH = #h.hostFb + 1; local markM = #h.mirFb + 1
  for _ = 1, 6 do
    local okI, why, mh, mm = h:input('mirror', 'left', 6)
    eq(okI, true, 'B28-0 镜像输入仍接受入队/发送')
  end
  local mc = {}
  for i = markM, #h.mirFb do if h.mirFb[i].type == 'collide' and h.mirFb[i].source == 'mirror-local' then mc[#mc + 1] = h.mirFb[i] end end
  local hc = {}
  for i = markH, #h.hostFb do if h.hostFb[i].type == 'collide' and h.hostFb[i].source == 'host' and h.hostFb[i].player == 2 then hc[#hc + 1] = h.hostFb[i] end end
  ok(#mc >= 1, 'B28-1 mirror 本人撞墙→本地 collide 事件', #mc)
  ok(#hc >= 1, 'B28-2 host 处理 mirror 被挡 INPUT→collide 事件', #hc)
  eq(#mc, #hc, 'B28-3 同一串被挡输入两端 collide 次数一致')
  ok(mc[1] and mc[1].action == 'left' and mc[1].board == 2 and mc[1].localPlayer == true,
    'B28-4 本地 collide 带 action/board/localPlayer')
  eq(sortedCellStr(mc[1] and mc[1].cells), sortedCellStr(hc[1] and hc[1].cells),
    'B28-5 镜像预检接触格=host 实际被挡时活动块格')
  -- 只发既有 INPUT（30）：6 次 down + 6 次 leftUp = 12 条，无新种类/无额外重发
  eq(h.sendCount.mirror - baseMirrorSends, 6, 'B28-6 镜像仍只发既有 INPUT 包（6 次输入=6 条，无重发/无新种类）')
  local kinds = {}
  for i = 1, #h.sent.mirror do local k = h.sent.mirror[i].kind; kinds[k] = (kinds[k] or 0) + 1 end
  ok(kinds[30] ~= nil and kinds[30] > 0, 'B28-7 mirror 包种类仅 INPUT/RESYNC（无新包）')
  for k in pairs(kinds) do ok(k == 30 or k == 31, 'B28-8 mirror 无协议外包 kind=' .. tostring(k)) end
  -- 角色不符时不预测 collide（coop 双人组的旋转手按 left 被 host 判 role，不是 blocked）
  local h2 = H.new(baseMatch({ mode = 0, players = { 1, 2 } }))
  h2:settle(26)
  local m2 = #h2.mirFb + 1
  for _ = 1, 4 do h2:input('mirror', 'left', 6) end
  eq(countEv(h2.mirFb, function(e) return e.type == 'collide' and e.source == 'mirror-local' end, m2), 0,
    'B28-9 旋转手越权按 left 不误报撞墙（role 拒绝非 blocked）')
end

-- B3 消行 + 送垃圾：host 与 mirror 的 clear/garbage 语义一致；清除后 mirror 不补锁
do
  local h = H.new(baseMatch())
  h:settle(26)
  local piece = h.host:getSnapshot().groups[1].piece
  eq(piece and piece.name, 'O', 'B28 clear 场景首块 O')
  -- 构造底两行只留 O 落点列空洞（O 落底后占 2 列×2 行）
  local cols = 10
  local cells = {}
  local fill = CFG.SHAPES.I.color
  local pieceCols = {}
  for _, cc in ipairs(piece.cells) do pieceCols[cc.col] = true end
  for r = 1, 20 do cells[r] = {} end
  for r = 19, 20 do
    for c = 1, cols do cells[r][c] = pieceCols[c] and 0 or fill end
  end
  ok(h.host.engine:setBoardCells(1, cells) == true, 'B29 注入底两行')
  for _ = 1, 3 do h:step() end
  h.hostFb, h.mirFb = {}, {}
  local _, _, mh0, mm0 = h:input('host', 'hard', 6)
  local hl = findEv(h.hostFb, function(e) return e.type == 'lock' and e.board == 1 end, mh0)
  local hc = findEv(h.hostFb, function(e) return e.type == 'clear' and e.board == 1 end, mh0)
  local hg = findEv(h.hostFb, function(e) return e.type == 'garbage' and e.board == 2 end, mh0)
  local mc = findEv(h.mirFb, function(e) return e.type == 'clear' and e.board == 1 end, mm0)
  local mg = findEv(h.mirFb, function(e) return e.type == 'garbage' and e.board == 2 end, mm0)
  ok(hl ~= nil and hl.cleared == 2, 'B30 host lock cleared=2', hl and hl.cleared)
  ok(hc ~= nil and hc.n == 2 and #hc.rows == 2, 'B31 host clear n=2 rows=2')
  eq(hc and table.concat(hc.rows, ','), '19,20', 'B32 host clear rows=19,20（1 基）')
  ok(hg ~= nil and hg.kind == 'send' and hg.n == 1 and hg.from == 1, 'B33 host garbage send n=1 to board2')
  ok(mc ~= nil and mc.n == 2, 'B34 mirror clear n=2')
  eq(mc and table.concat(mc.rows, ','), '19,20', 'B35 mirror clear rows 由 rowsMask 还原=19,20')
  ok(mg ~= nil and mg.kind == 'send' and mg.n == 1, 'B36 mirror garbage send n=1')
  eq(countEv(h.mirFb, function(e) return e.type == 'lock' and e.board == 1 end, mm0), 0,
    'B37 镜像消行后不补播锁音/锁闪')
  -- 发送垃圾后不额外多发打包：mirror 仍未发过 30（host 本地输入）
  local mk = {}
  for _, p in ipairs(h.sent.mirror) do mk[p.kind] = (mk[p.kind] or 0) + 1 end
  eq(mk[30] or 0, 0, 'B38 host 本地消行不产生 mirror INPUT')
end

-- B4 技能：host/mirror cast→skill；失败→skill-fail；镜像本地失败预检仍照旧发包
do
  local h = H.new(baseMatch())
  h:settle(26)
  ok(h.host.engine:setCharge(1, 40) == true, 'B39 setCharge g1=40')
  local _, _, mh0, mm0 = h:input('host', 'skill', 6)
  local hs = findEv(h.hostFb, function(e) return e.type == 'skill' and e.board == 1 end, mh0)
  local ms = findEv(h.mirFb, function(e) return e.type == 'skill' and e.board == 1 end, mm0)
  ok(hs ~= nil and hs.cast == true, 'B40 host skill cast')
  ok(ms ~= nil and ms.cast == true, 'B41 mirror skill cast（转发事件）')
  eq(countEv(h.hostFb, function(e) return e.type == 'skill-fail' end, mh0), 0, 'B42 成功施放不出 fail 音')
  -- 技能持续中再按：host engine 拒绝 → input ok=false → skill-fail(active)
  local _, _, mh1, mm1 = h:input('host', 'skill', 3)
  local hf = findEv(h.hostFb, function(e) return e.type == 'skill-fail' and e.player == 1 end, mh1)
  ok(hf ~= nil and hf.reason == 'active' and hf.source == 'host', 'B43 host skill 失败→skill-fail(active)', hf and hf.reason)
  eq(countEv(h.mirFb, function(e) return e.type == 'skill-fail' end, mm1), 0, 'B44 host 失败不广播到 mirror')
  -- 镜像玩家 P2 充能 0：按技能 → 本地预检 fail（纯表现），仍照旧发 1 条 INPUT；
  -- host 收到并裁决失败（不转发）→ host 侧也得到 skill-fail
  local mirInputsBefore = 0
  for _, p in ipairs(h.sent.mirror) do if p.kind == 30 then mirInputsBefore = mirInputsBefore + 1 end end
  local markH, markM = #h.hostFb + 1, #h.mirFb + 1
  local okI = h.mirror:input('skill')
  ok(okI == true, 'B45 镜像技能输入仍照旧发出（不改协议）')
  for _ = 1, 5 do h:step() end
  local mf = findEv(h.mirFb, function(e) return e.type == 'skill-fail' and e.player == 2 end, markM)
  ok(mf ~= nil and mf.source == 'mirror-local' and mf.localPlayer == true, 'B46 镜像本地 skill-fail 预检')
  local hf2 = findEv(h.hostFb, function(e) return e.type == 'skill-fail' and e.player == 2 end, markH)
  ok(hf2 ~= nil and hf2.source == 'host', 'B47 host 收到 P2 失败输入→skill-fail')
  local mirInputsAfter = 0
  for _, p in ipairs(h.sent.mirror) do if p.kind == 30 then mirInputsAfter = mirInputsAfter + 1 end end
  eq(mirInputsAfter - mirInputsBefore, 1, 'B48 预检失败仍只发 1 条 INPUT（无额外包）')
  eq(countEv(h.mirFb, function(e) return e.type == 'skill-fail' and e.player == 2 end, markM), 1,
    'B49 镜像 fail 恰一次（不因 host 裁决重复）')
end

-- B5 结束：onEnd 在 host/mirror 各触发一次（presenter 只播一次 over）
do
  local h = H.new(baseMatch())
  h:settle(26)
  h.host.engine:setClock(0.01, 60)
  h:step(0.05)
  for _ = 1, 6 do h:step() end
  eq(#h.hostEnds, 1, 'B50 host onEnd 恰一次')
  eq(#h.mirEnds, 1, 'B51 mirror onEnd 恰一次（END 包）')
  -- 结束时仍不新增包种类
  local hk = {}
  for _, p in ipairs(h.sent.host) do hk[p.kind] = (hk[p.kind] or 0) + 1 end
  ok((hk[36] or 0) >= 1, 'B52 host 发既有 END(36) 包')
  ok((hk[20] or 0) >= 1, 'B53 host 发既有 SETTLE(20) 上报')
  local okAll = true
  for k in pairs(hk) do if k ~= 32 and k ~= 33 and k ~= 36 and k ~= 20 then okAll = false end end
  ok(okAll, 'B54 结束路径无新增包种类')
end

-- ==========================================================================
-- C. fx.arenaFeedback —— 音效映射、效果条目、过期、节流、升级、over
-- ==========================================================================
local function newP()
  local rec = { calls = {}, log = {} }
  local sfx = function(id, force) rec.calls[#rec.calls + 1] = { id = id, force = force and true or false } end
  local log = function(msg) rec.log[#rec.log + 1] = msg end
  local P = FXM.arenaFeedback { audio = AUDIO, sfx = sfx, viewFx = VFX, log = log }
  return P, rec, function(name)
    local n = 0
    for i = 1, #rec.calls do
      -- byName 仅统计；这里按 id 判断
      if rec.calls[i].id == AUDIO.SFX[name] then n = n + 1 end
    end
    return n
  end
end
local function lastCall(rec) return rec.calls[#rec.calls] end
local function clearCalls(rec) rec.calls = {} end

do
  -- 音效 id 单一来源核对
  eq(AUDIO.SFX.move, 50949, 'C1 move id=50949')
  eq(AUDIO.SFX.rotate, 50883, 'C2 rotate id=50883')
  eq(AUDIO.SFX.lock, 30119, 'C3 lock id=30119')
  eq(AUDIO.SFX.over, 50929, 'C4 over id=50929')
  eq(AUDIO.SFX.level, 40001, 'C5 level id=40001')
  eq(AUDIO.SFX.garbageSend, 40017, 'C6 garbageSend id=40017')
  eq(AUDIO.SFX.garbageRecv, 20004, 'C7 garbageRecv id=20004')
  eq(AUDIO.SFX.skillFail, 50931, 'C8 skillFail id=50931')
  eq(AUDIO.SFX.skill.nahida, 50072, 'C9 skill nahida id=50072')
  eq(AUDIO.SFX_CLEAR[1], 50928, 'C10 clear1 id=50928')
  eq(AUDIO.SFX_CLEAR[2], 50938, 'C11 clear2 id=50938')
  eq(AUDIO.SFX_CLEAR[3], 40022, 'C12 clear3 id=40022')
  eq(AUDIO.SFX_CLEAR[4], 40054, 'C13 clear4 id=40054')

  -- move / rotate / hold：非 force（走帧闸）；forced hold 不出声
  local P, rec = newP()
  P.reset('m/1')
  P.update(0, { { type = 'move', board = 1, group = 1 } })
  eq(#rec.calls, 1, 'C14 move 出 1 条音'); eq(lastCall(rec).id, 50949, 'C15 move→50949'); eq(lastCall(rec).force, false, 'C16 move 非 force')
  clearCalls(rec)
  P.update(0, { { type = 'rotate', board = 1, group = 1 } })
  eq(lastCall(rec).id, 50883, 'C17 rotate→50883'); eq(lastCall(rec).force, false, 'C18 rotate 非 force')
  clearCalls(rec)
  P.update(0, { { type = 'hold', board = 1, group = 1, forced = false } })
  eq(lastCall(rec).id, 50883, 'C19 hold→rotate 50883'); eq(lastCall(rec).force, false, 'C20 hold 非 force')
  clearCalls(rec)
  P.update(0, { { type = 'hold', board = 1, group = 1, forced = true } })
  eq(#rec.calls, 0, 'C21 forced hold 不单独出声（lock 事件接手）')

  -- lock（无消行）：force lock 音 + collide 效果（1 基格）+ shake
  local P2, rec2 = newP()
  P2.reset('m/1')
  local cells = { { col = 4, row = 19 }, { col = 5, row = 19 }, { col = 5, row = 20 }, { col = 6, row = 20 } }
  P2.update(0, { { type = 'lock', board = 1, group = 1, cleared = 0, cells = cells, source = 'host' } })
  eq(#rec2.calls, 1, 'C22 lock 出 1 条音'); eq(lastCall(rec2).id, 30119, 'C23 lock→30119'); eq(lastCall(rec2).force, true, 'C24 lock force')
  local fx = P2.effects()
  local ce = findEv(fx, function(e) return e.kind == 'collide' end)
  ok(ce ~= nil and ce.board == 1 and #ce.cells == 4 and ce.cells[1].col == 4 and ce.cells[1].row == 19, 'C25 collide 效果保留 1 基方格')
  local sh = findEv(fx, function(e) return e.kind == 'shake' end)
  ok(sh ~= nil and sh.board == 1 and sh.amp == 2, 'C26 lock 附 shake 轻抖')
  ok(ce ~= nil and ce.dur == VFX.DUR.hit and ce.t == 0 and ce.key ~= nil, 'C27 效果条目带 t/dur/key')
  -- 修改原 cells 不影响条目（拷贝）
  cells[1].col = 99
  eq(ce and ce.cells[1].col, 4, 'C28 效果格为独立拷贝')

  -- lock cleared>0：跳过（由 clear 覆盖）
  clearCalls(rec2)
  local nfxBefore = #P2.effects()
  P2.update(0, { { type = 'lock', board = 1, group = 1, cleared = 2, cells = cells }, { type = 'clear', board = 1, group = 1, n = 2, rows = { 19, 20 } } })
  eq(#rec2.calls, 1, 'C29 cleared lock 不叠锁音（只出 clear 音）')
  eq(lastCall(rec2).id, 50938, 'C30 clear 2 行→50938'); eq(lastCall(rec2).force, true, 'C31 clear force')
  local fx2 = P2.effects()
  local cl = findEv(fx2, function(e) return e.kind == 'clear' end, nfxBefore + 1)
  ok(cl ~= nil and cl.board == 1 and cl.dur == VFX.DUR.clear, 'C32 clear 效果带 dur')
  eq(cl and table.concat(cl.rows, ','), '19,20', 'C33 clear rows 1 基原样')
  local sh2 = findEv(fx2, function(e) return e.kind == 'shake' and e.amp == 3 end, nfxBefore + 1)
  ok(sh2 ~= nil, 'C34 2 行消行 shake amp=3')
  eq(P2.stats().drops >= 1, true, 'C35 跳过锁音计入 drops')

  -- 四消音 & shake 加强
  clearCalls(rec2)
  P2.update(0, { { type = 'clear', board = 2, group = 2, n = 4, rows = { 17, 18, 19, 20 } } })
  eq(lastCall(rec2).id, 40054, 'C36 clear 4 行→40054')
  ok(findEv(P2.effects(), function(e) return e.kind == 'shake' and e.board == 2 and e.amp == 5 end) ~= nil, 'C37 四消 shake amp=5')

  -- garbage：send→send+recv；dry→recv only；shake on target board
  local P3, rec3 = newP()
  P3.reset('m/1')
  P3.update(0, { { type = 'garbage', board = 2, n = 2, kind = 'send', from = 1 } })
  eq(#rec3.calls, 2, 'C38 garbage send 出 2 条音')
  eq(rec3.calls[1].id, 40017, 'C39 garbageSend=40017'); eq(rec3.calls[2].id, 20004, 'C40 garbageRecv=20004')
  eq(rec3.calls[1].force, true, 'C41 garbageSend force'); eq(rec3.calls[2].force, true, 'C42 garbageRecv force')
  local gsh = findEv(P3.effects(), function(e) return e.kind == 'shake' and e.board == 2 end)
  ok(gsh ~= nil and gsh.amp == 2, 'C43 垃圾落点 shake 在目标盘')
  clearCalls(rec3)
  P3.update(0, { { type = 'garbage', board = 1, n = 3, kind = 'dry' } })
  eq(#rec3.calls, 1, 'C44 dry 只出受击音'); eq(lastCall(rec3).id, 20004, 'C45 dry→garbageRecv')
  ok(findEv(P3.effects(), function(e) return e.kind == 'shake' and e.board == 1 and e.amp == 4 end) ~= nil, 'C46 3 行垃圾 shake amp=4')

  -- skill / skill-fail
  local P4, rec4 = newP()
  P4.reset('m/1')
  P4.update(0, { { type = 'skill', board = 1, group = 2, cast = true, removed = 2, source = 'host' } })
  eq(#rec4.calls, 1, 'C47 skill 出 1 条音'); eq(lastCall(rec4).id, 50072, 'C48 skill→50072'); eq(lastCall(rec4).force, true, 'C49 skill force')
  local au = findEv(P4.effects(), function(e) return e.kind == 'aura' end)
  ok(au ~= nil and au.board == 1 and au.group == 2 and au.dur == VFX.DUR.aura, 'C50 aura 效果带 board/group/dur')
  clearCalls(rec4)
  P4.update(0, { { type = 'skill-fail', board = 1, group = 1, reason = 'active', source = 'host' } })
  eq(lastCall(rec4).id, 50931, 'C51 skill-fail→50931'); eq(lastCall(rec4).force, true, 'C52 skill-fail force')
  clearCalls(rec4)
  P4.update(0, { { type = 'skill-end', board = 1, group = 2 }, { type = 'topout', board = 1, group = 1 } })
  eq(#rec4.calls, 0, 'C53 skill-end/topout 不单独出声')

  -- collide：非 force rotate 音 + 效果；同组 0.18s 节流；过窗后可再响
  local P5, rec5 = newP()
  P5.reset('m/1')
  local colEv = { type = 'collide', board = 1, group = 1, action = 'left', cells = { { col = 1, row = 2 }, { col = 2, row = 2 } }, source = 'host' }
  P5.update(0, { colEv })
  eq(#rec5.calls, 1, 'C54 collide 出 1 条音'); eq(lastCall(rec5).id, 50883, 'C55 collide→rotate 50883'); eq(lastCall(rec5).force, false, 'C56 collide 非 force')
  ok(findEv(P5.effects(), function(e) return e.kind == 'collide' end) ~= nil, 'C57 collide 出闪白效果')
  P5.update(0.05, { colEv })
  eq(#rec5.calls, 1, 'C58 0.18s 内同组碰撞被节流')
  P5.update(0.2, { colEv })
  eq(#rec5.calls, 2, 'C59 过 0.18s 后可再响')
  P5.update(0, { { type = 'collide', board = 1, group = 2, cells = { { col = 1, row = 3 } } } })
  eq(#rec5.calls, 3, 'C60 不同组节流互不影响')

  -- 升级音：首次观察不响；level 增长响一次
  local P6, rec6 = newP()
  P6.reset('m/1')
  P6.update(0.03, {}, { groups = { { id = 1, board = 1, level = 1 }, { id = 2, board = 2, level = 1 } } })
  eq(#rec6.calls, 0, 'C61 首次观察 level 不响')
  P6.update(0.03, {}, { groups = { { id = 1, board = 1, level = 2 }, { id = 2, board = 2, level = 1 } } })
  eq(#rec6.calls, 1, 'C62 level 1→2 响 1 次'); eq(lastCall(rec6).id, 40001, 'C63 level→40001'); eq(lastCall(rec6).force, true, 'C64 level force')
  P6.update(0.03, {}, { groups = { { id = 1, board = 1, level = 2 } } })
  eq(#rec6.calls, 1, 'C65 level 不变不重复响')

  -- over：playOver 同轮只响一次；换轮可再响
  local P7, rec7 = newP()
  P7.reset('m/1')
  ok(P7.playOver() == true, 'C66 首次 playOver=true')
  eq(lastCall(rec7).id, 50929, 'C67 over→50929'); eq(lastCall(rec7).force, true, 'C68 over force')
  ok(P7.playOver() == false, 'C69 同轮再次 playOver=false')
  eq(#rec7.calls, 1, 'C70 over 同轮不重复')
  ok(P7.playOver('m/2') == true, 'C71 下一轮 playOver=true')
  eq(#rec7.calls, 2, 'C72 下一轮 over 可再响')

  -- 效果生命周期：t 随 dt 推进；>= dur 移除；reset 清空；key 唯一
  local P8, rec8 = newP()
  P8.reset('m/1')
  P8.update(0, { { type = 'clear', board = 1, group = 1, n = 1, rows = { 20 } },
    { type = 'collide', board = 1, group = 1, cells = { { col = 1, row = 20 } } } })
  local cnt0 = #P8.effects()
  eq(cnt0, 4, 'C73 clear+collide 各出效果+shake 共 4 条')
  local keys = {}
  local dup = false
  for i = 1, #P8.effects() do
    local k = P8.effects()[i].key
    if keys[k] then dup = true end
    keys[k] = true
  end
  ok(not dup, 'C74 效果 key 唯一')
  P8.update(0.10, nil)
  local ceL = findEv(P8.effects(), function(e) return e.kind == 'clear' end)
  ok(ceL ~= nil and math.abs(ceL.t - 0.10) < 1e-9, 'C75 t 随 dt 推进')
  P8.update(0.09, nil) -- t=0.19: collide(0.18) 过期，clear(0.28)/shake(0.16) 中 shake 也已过期
  ok(findEv(P8.effects(), function(e) return e.kind == 'collide' end) == nil, 'C76 collide 到 dur 移除')
  ok(findEv(P8.effects(), function(e) return e.kind == 'shake' end) == nil, 'C77 shake 到 dur 移除')
  ok(findEv(P8.effects(), function(e) return e.kind == 'clear' end) ~= nil, 'C78 clear 未到 dur 仍在')
  P8.update(0.10, nil) -- t=0.29
  eq(#P8.effects(), 0, 'C79 clear 到 dur 移除')
  P8.update(0, { { type = 'skill', board = 1, group = 1, cast = true } })
  eq(#P8.effects(), 1, 'C80 新效果 t=0 入列（dt=0 不推进）')
  eq(P8.effects()[1].t, 0, 'C81 新效果 t=0')
  P8.reset('m/1')
  eq(#P8.effects(), 0, 'C82 reset 清空效果')
  P8.update(0.03, {}, { groups = { { id = 1, board = 1, level = 1 } } })
  P8.update(0.03, {}, { groups = { { id = 1, board = 1, level = 2 } } })
  P8.reset('m/2')
  clearCalls(rec8)
  P8.update(0.03, {}, { groups = { { id = 1, board = 1, level = 2 } } })
  eq(#rec8.calls, 0, 'C83 reset 后首次观察 level 不误响')

  -- 无 audio / 无 sfx 注入时仍产效果、不抛错
  local P9 = FXM.arenaFeedback { audio = nil, sfx = nil, viewFx = VFX }
  local okU = pcall(P9.update, 0.03, { { type = 'clear', board = 1, n = 2, rows = { 19, 20 } },
    { type = 'move', board = 1, group = 1 } }, { groups = { { id = 1, level = 1 } } })
  ok(okU, 'C84 无 audio 注入不抛错')
  eq(#P9.effects(), 2, 'C85 无 audio 仍生成 clear+shake')
  eq(P9.stats().drops >= 1, true, 'C86 缺 id 记 drops')
end

print(string.format('\n== arena_feedback_test: %d passed, %d failed ==', pass, fail))
if fail > 0 then os.exit(1) end
