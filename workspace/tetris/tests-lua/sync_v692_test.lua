-- v6.92 同步修订回归（真实 core_arena + core_arena_wire + scr_arena + 5s 成簇回放 Relay 模型 + 丢包/乱序/背压）。
-- 3744 两份日志中 32+33 分别连续 480、368 包。成簇可见，但固定 5s 和丢包都是回放注入的条件。
-- 覆盖：左/右墙负左锚 x<=0 与 ghost 经 wire 往返不偏移；FULL staging 原子提交（丢包/乱序/跨批次/旧帧可见）；
-- FULL 瘦身+流式限 3 包/tick；默认差量不节流保声画反馈、仅 FULL 分帧；RESYNC 退避/去重/超时；END 终局重试且 DONE 仍收；
-- 默认与 opt-in stateRate=7 压力阀；AI 独立墙钟生存/消行/节拍见 tests-lua/arena_ai_wall_test.lua。
-- Run: E:/tools/lua53/lua53.exe tests-lua/sync_v692_test.lua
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
local function arenaSpec(over)
  local s = { pieces = P_MOD.new { shapes = CFG.SHAPES, cols = CFG.COLS }, boardModule = BM,
    rngModule = RNG, skill = SK, arenaBoard = AB, num = CFG.NUM, garbageColor = CFG.COL_GRAY,
    seed = 20261214, matchSeconds = 180, aiLevel = 2 }
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end
local Relay = assert(loadfile(ROOT .. '/tests-lua/sync_relay.lua'))(SYNC, WIRE, CFG, ARENA, arenaSpec)


local pass, fail = 0, 0
local function ok(cond, label, detail)
  if cond then pass = pass + 1; print('ok   ' .. label)
  else fail = fail + 1; print('FAIL ' .. label .. (detail ~= nil and (' :: ' .. tostring(detail)) or '')) end
end
local function eq(a, b, label) ok(a == b, label, 'got=' .. tostring(a) .. ' want=' .. tostring(b)) end
local function cid(x) return W.colorId(x) end
local function cmpSnap(a, b)
  if not a or not b then return 'missing snapshot' end
  for board = 1, 2 do
    local ca = (a.boards and a.boards[board] and a.boards[board].cells) or {}
    local cb = (b.boards and b.boards[board] and b.boards[board].cells) or {}
    local rows = (a.boards and a.boards[board] and a.boards[board].rows) or 20
    local cols = (a.boards and a.boards[board] and a.boards[board].cols) or 10
    for r = 1, rows do for c = 1, cols do
      local va = cid(ca[r] and ca[r][c]); local vb = cid(cb[r] and cb[r][c])
      if va ~= vb then return string.format('b%d r%d c%d host=%s mir=%s', board, r, c, tostring(va), tostring(vb)) end
    end end
  end
  local ga, gb = a.groups or {}, b.groups or {}
  for i = 1, #ga do
    local g1, g2 = ga[i], gb[i]
    if not g2 then return 'missing group ' .. i end
    local p1, p2 = g1.piece, g2.piece
    if (p1 == nil) ~= (p2 == nil) then return 'piece nil mismatch slot ' .. i end
    if p1 then
      if p1.x ~= p2.x or p1.y ~= p2.y then
        return string.format('piece slot%d x/y host=%s,%s mir=%s,%s', i, tostring(p1.x), tostring(p1.y), tostring(p2.x), tostring(p2.y))
      end
      for k = 1, #p1.cells do
        local q1, q2 = p1.cells[k], p2.cells[k]
        if not q2 or q1.col ~= q2.col or q1.row ~= q2.row then return 'piece cells differ slot ' .. i end
      end
    end
    local h1, h2 = g1.ghost, g2.ghost
    if h1 and h2 then if h1.x ~= h2.x or h1.y ~= h2.y then
      return string.format('ghost slot%d x/y host=%s,%s mir=%s,%s', i, tostring(h1.x), tostring(h1.y), tostring(h2.x), tostring(h2.y)) end end
  end
  return nil
end
local function nonEmpty(snap)
  local n = 0
  for b = 1, 2 do
    local cells = snap.boards and snap.boards[b] and snap.boards[b].cells or {}
    for r = 1, 20 do for c = 1, 12 do if cid(cells[r] and cells[r][c]) ~= 0 then n = n + 1 end end end
  end
  return n
end

local function compsOf(snap)
  -- 逐组件键（盘面/每组活动块/每组 ghost），用于测各组件显示滞后，允许不同类别分别落后（不要求组合态曾在主机同时出现）
  local c = { board = {}, piece = {}, ghost = {} }
  for b = 1, 2 do
    local bd = snap.boards and snap.boards[b]
    if bd then
      local cells = bd.cells or {}; local rows = bd.rows or 20; local cols = bd.cols or 10; local t = {}
      for r = 1, rows do for cc = 1, cols do t[#t + 1] = string.format('%.0f', cid(cells[r] and cells[r][cc])) end end
      c.board[b] = table.concat(t, ',')
    end
  end
  for i, g in ipairs(snap.groups or {}) do
    local p = g.piece
    c.piece[i] = p and string.format('%s:%s:%s:%s', tostring(p.name), tostring(p.x), tostring(p.y), tostring(p.rot)) or 'nil'
    local gh = g.ghost
    c.ghost[i] = gh and string.format('%s:%s', tostring(gh.x), tostring(gh.y)) or 'nil'
  end
  return c
end
local CATS = { 'board', 'piece', 'ghost' }

-- ===== 1) Wire: negative/overflow anchors & dense rows =====
do
  local bad = 0
  local spec = arenaSpec()
  local A = ARENA.new(spec)
  local match = { id = 9, round = 1, mode = 1, host = 1, players = { 1, 2 }, stage = 'RUN', matchSeconds = 60 }
  local okA, whyA = A:begin(match); if not okA then print("   begin fail", whyA) end
  A:step(1 / 60)
  local snap0 = A:snapshot()
  local realPiece
  for i = 1, #(snap0.groups or {}) do if snap0.groups[i].piece then realPiece = snap0.groups[i].piece break end end
  ok(realPiece ~= nil, 'anchor probe: real engine snapshot exposes active piece')
  local tested = 0
  for _, x in ipairs({ -1, 0, 1, 2, 8, 10, 15 }) do
    local p = { name = realPiece.name, rot = realPiece.rot or 0, x = x, y = 5, cells = {}, boxCells = {} }
    for i, bc in ipairs(realPiece.boxCells or {}) do
      local dr = bc.dr or bc[1]; local dc = bc.dc or bc[2]
      p.boxCells[i] = { dr = dr, dc = dc }
      p.cells[i] = { col = x + dc - 1, row = 5 + dr - 1 }
    end
    local c4, d4, e4, f4, g4 = W.packPieceSub(1, { [1] = p })
    local ps4 = W.unpackPieceSub(c4, d4, e4, f4, g4)
    local u = W.unpackPiece(ps4.words[1], { xShift = ps4.shifts[1] })
    if not u or u.x ~= x then bad = bad + 1; print('   packPiece mismatch x=' .. tostring(x) .. ' -> ' .. tostring(u and u.x)) end
    for i, bc in ipairs(p.boxCells) do
      local uc = u.cells[i]
      if not uc or uc.col ~= x + bc.dc - 1 or uc.row ~= 5 + bc.dr - 1 then bad = bad + 1 end
    end
    tested = tested + 1
  end
  eq(bad, 0, 'T1a packPiece/unpackPiece roundtrip keeps x=-1..15 and absolute cells (real engine boxCells)')
  ok(tested == 7, 'T1b anchor probe covered 7 x values', tested)
  -- ghost word: negative anchor too
  local gb = 0
  for _, x in ipairs({ -2, -1, 0, 1, 2, 9, 15, 16 }) do
    local c, d, e = W.packGhostSub(1, { [1] = { x = x, y = 7 }, [2] = { x = 3, y = 12 } })
    local p = W.unpackGhostSub(c, d, e)
    local g = p.ghosts[1]
    if not g or g.x ~= x or g.y ~= 7 then gb = gb + 1 end
  end
  eq(gb, 0, 'T1c ghost packing keeps negative/overflow x (x=-2..16)')
  -- dense rows all widths & palette ids
  local db = 0
  for cols = 10, 16 do
    local n = W.maxDenseRows(cols)
    local rows, words = {}, {}
    for i = 1, n do
      rows[i] = {}
      for c = 1, cols do rows[i][c] = W.idColor(((i * 3 + c * 5) % 7) + 1) end
      words[i] = W.rowWord(rows[i], cols)
    end
    local cc, d, e, f, g = W.packRowsDense(2, 18, words, cols)
    local p = W.unpackRowsDense(cc, d, e, f, g, cols)
    for i = 1, n do for c = 1, cols do
      if cid(p.rows[18 + i - 1][c]) ~= cid(rows[i][c]) then db = db + 1 end
    end end
  end
  eq(db, 0, 'T1d dense ROWX roundtrip 10..16 cols (incl. 40-64bit row words)')
end

-- ===== Bursty 5s downstream model =====
local function newLab(burst)
  local R = Relay.new { members = { 1, 2 } } -- nil opts → v6.92 production defaults
  R:makeAll()
  local lab = { R = R, buf = {}, nextFlush = 5.0, hostSend = {}, sendLog = {}, allSends = {}, windows = {}, stepN = 0 }
  local origPush = R.push
  R.push = function(self, to, pkt)
    if R.dropFn and R.dropFn(pkt, to) then R.stats.dropped = (R.stats.dropped or 0) + 1; return end -- 先丢再入 5s 缓冲（丢包测真）
    if burst and to == 2 and pkt.from == 1 and (pkt.kind == 32 or pkt.kind == 33 or pkt.kind == 36 or pkt.kind == 20) then
      lab.buf[#lab.buf + 1] = { to = to, pkt = pkt }
      return
    end
    return origPush(self, to, pkt)
  end
  local origSend = R.send
  R.send = function(self, from, seq, kind, a, b, c, d, e, f, g)
    lab.allSends[#lab.allSends + 1] = { t = self.T, from = from, kind = kind, seq = seq, c = c }
    if from == 1 then
      lab.sendLog[#lab.sendLog + 1] = { t = self.T, kind = kind, seq = seq, c = c }
      if kind == 32 or kind == 33 then lab.hostSend[#lab.hostSend + 1] = { t = self.T, kind = kind } end
    end
    return origSend(self, from, seq, kind, a, b, c, d, e, f, g)
  end
  lab.host = R.clients[1].sync
  lab.mir = R.clients[2].sync
  -- run frames; cb(kind, data) called on flush boundary after host tick, before delivery pump
  function lab.run(n, cb)
    for i = 1, n do
      R:frame(1 / 60)
      lab.stepN = lab.stepN + 1
      if R.T >= lab.nextFlush - 1e-6 then
        local batch = lab.buf; lab.buf = {}
        lab.windows[#lab.windows + 1] = { t = R.T, n = #batch }
        if cb then cb('flush', { batch = batch, t = R.T }) end
        for _, it in ipairs(batch) do R.inbox[#R.inbox + 1] = it end
        lab.nextFlush = lab.nextFlush + 5.0
      end
      if cb then cb('frame', { t = R.T }) end
    end
  end
  return lab
end
local function maxWin(hostSend, win)
  local m = 0
  for i = 1, #hostSend do
    local n = 0
    for j = i, #hostSend do
      if hostSend[j].t - hostSend[i].t < win - 1e-9 then n = n + 1 end
    end
    if n > m then m = n end
  end
  return m
end

-- ===== 1e) Real-engine wall anchors: drive pieces to the left wall & rotate; observe x<1 and roundtrip every frame =====
do
  local lab = newLab(false)
  local R = lab.R
  R:open { id = 8, round = 1, mode = 0, host = 1, players = { 1, 2 }, stage = 'PLAY', matchSeconds = 120 }
  lab.run(10)
  R:startRun()
  local hits, bad, seen = {}, 0, {}
  for piece = 1, 16 do
    local acts = { 'left', 'left', 'left', 'left', 'left', 'left', 'left', 'left', 'left', 'rot' }
    for rr = 1, 4 do
      R.clients[2].sync:input('rot'); for _ = 1, 20 do lab.host:input('left') end -- coop：pid1 行动 / pid2 旋转（真实角色分工）
      lab.run(1)
      local hs = lab.host:getSnapshot()
      for i = 1, #(hs.groups or {}) do
        local p = hs.groups[i].piece
        if p and p.x ~= nil and p.x < 1 then
          local key = tostring(p.name) .. ':rot' .. tostring(p.rot) .. ':x' .. tostring(p.x)
          if not seen[key] then
            seen[key] = true
            local c4, d4, e4, f4, g4 = W.packPieceSub(i, { [1] = p })
            local ps4 = W.unpackPieceSub(c4, d4, e4, f4, g4)
            local u = W.unpackPiece(ps4.words[1], { xShift = ps4.shifts[1] })
            local okp = u and u.x == p.x and #u.cells == #p.cells
            if okp then for j = 1, #p.cells do if u.cells[j].col ~= p.cells[j].col or u.cells[j].row ~= p.cells[j].row then okp = false end end end
            hits[#hits + 1] = key .. (okp and ' ok' or ' BAD')
            if not okp then bad = bad + 1 end
          end
        end
      end
    end
    for f = 1, 4 do lab.host:input('left'); lab.run(1) end
    -- rotate once more at the wall to catch other rotations, then lock and move on
    R.clients[2].sync:input('rot'); lab.run(1)
    local hs2 = lab.host:getSnapshot()
    for i = 1, #(hs2.groups or {}) do
      local p = hs2.groups[i].piece
      if p and p.x ~= nil and p.x < 1 then
        local key = tostring(p.name) .. ':rot' .. tostring(p.rot) .. ':x' .. tostring(p.x)
        if not seen[key] then
          seen[key] = true
          local c4, d4, e4, f4, g4 = W.packPieceSub(i, { [1] = p })
          local ps4 = W.unpackPieceSub(c4, d4, e4, f4, g4)
          local u = W.unpackPiece(ps4.words[1], { xShift = ps4.shifts[1] })
          local okp = u and u.x == p.x
          hits[#hits + 1] = key .. (okp and ' ok' or ' BAD')
          if not okp then bad = bad + 1 end
        end
      end
    end
    lab.host:input('hard'); lab.run(20)
  end
  print('   [A read] real-engine wall anchors: ' .. table.concat(hits, ' | '))
  ok(#hits >= 1, 'T1e real engine produced x<1 wall anchors during play', #hits)
  eq(bad, 0, 'T1f every observed real wall anchor roundtrips through PIECE sub-packet (x & absolute cells)')
end

-- ===== 2)+3) Bursty delivery: initial sync, atomic re-FULL across a 5s boundary, END ordering, wall anchors =====
do
  local lab = newLab(true)
  local R = lab.R
  R:open { id = 1, round = 1, mode = 0, host = 1, players = { 1, 2 }, stage = 'PLAY', matchSeconds = 40 }
  -- delay RUN to t≈0.5s so FULL starts inside first window; initial board empty so FULL is small
  lab.run(30) -- T=0.5
  ok(R:startRun(), 'T2 start RUN')
  local sawSync, fullDone0, syncedAt = false, nil, nil
  lab.run(330) -- to T=6.0: flush at 5.0 delivers initial FULL; sync by 5.1
  ok(lab.host.stats.fullRecv == nil or true, 'noop')
  ok(lab.mir.stats.synced == true or lab.mir.stats.fullRecv >= 1, 'T2a mirror received FULL')
  eq(lab.mir.stats.fullDone >= 1 or lab.mir.stats.synced, true, 'T2b mirror completed initial FULL')
  ok(lab.mir.phaseName() == 'MIRROR', 'T2c mirror phase MIRROR', lab.mir.phaseName())
  local staleChecks, hist, pendingCheck = {}, {}, nil
  local maxAgeBy = { board = 0, piece = 0, ghost = 0 }
  local worstDetail = ''
  local midsync = 0
  -- play: moves + rotations + hard drops; check real engine pieces at wall and wire anchor roundtrip
  local anchorHits, anchorBad, h1 = 0, 0, nil
  local moves = { 'left', 'left', 'left', 'left', 'left', 'left', 'left', 'left', 'rot', 'hard', 'right', 'right' }
  local k = 0
  local preResyncMir = nil
  local resyncIssued = false
  local fullDoneBefore = 0
  local expectOldCells = nil
  local syncingSeen = false
  local function onFlush(kind, d)
    if kind ~= 'flush' then return end
    -- 批次在下一帧投递；检查镜像是否停在主机近期真实出现过的状态（不要求瞬时相等：限速下主机最新状态可能还在令牌桶/本缓冲之后）
    pendingCheck = { t = d.t + 0.04, flushT = d.t, skip = resyncIssued and d.t < 33 }
  end
  for frame = 1, 60 * 36 do
    -- inputs roughly every 12 frames (5Hz); prefer left/rot to hug walls
    if frame % 12 == 0 then
      k = k + 1
      local act = moves[(k % #moves) + 1]
      lab.host:input(act)
    end
    lab.run(1, onFlush)
    -- real engine wall anchors: when any active piece has x<1, verify codec on the actual piece
    if frame % 5 == 0 then
      local hs = lab.host:getSnapshot()
      for i = 1, #(hs.groups or {}) do
        local p = hs.groups[i].piece
        if p and p.x ~= nil and p.x < 1 then
          anchorHits = anchorHits + 1
          local cc4, dd4, ee4, ff4, gg4 = W.packPieceSub(1, { [1] = p })
          local ps4 = W.unpackPieceSub(cc4, dd4, ee4, ff4, gg4)
          local u = W.unpackPiece(ps4.words[1], { xShift = ps4.shifts[1] })
          if not u or u.x ~= p.x then anchorBad = anchorBad + 1 end
          for j = 1, #p.cells do
            local uc = u.cells[j]
            if not uc or uc.col ~= p.cells[j].col or uc.row ~= p.cells[j].row then anchorBad = anchorBad + 1 end
          end
        end
      end
    end
    -- flush moments: mirror must show a real recent host state (bounded display age), not blank/partial
    hist[#hist + 1] = { t = lab.R.T, c = compsOf(lab.host:getSnapshot()) }
    if #hist > 500 then table.remove(hist, 1) end
    if pendingCheck and lab.R.T >= pendingCheck.t then
      local pc = pendingCheck; pendingCheck = nil
      if not pc.skip and pc.flushT <= 20.01 + 1e-6 or (pc.flushT >= 33 and not lab.host.fullActive) then
        local mc = compsOf(lab.mir:getSnapshot())
        local okAll = true
        for _, cat in ipairs(CATS) do
          local n = 0
          for idx in pairs(mc[cat]) do if idx > n then n = idx end end
          for idx = 1, n do
            local v = mc[cat][idx]
            local foundT = nil
            for i = #hist, 1, -1 do
              local hv = hist[i].c[cat][idx]
              if hv == v and hist[i].t <= lab.R.T - 1e-9 then foundT = hist[i].t; break end
            end
            if not foundT then
              okAll = false; midsync = midsync + 1
              if midsync <= 8 then print('   phantom component at flush t=' .. string.format('%.2f', pc.flushT) .. ' cat=' .. cat .. ' idx=' .. idx .. ' value=' .. tostring(v):sub(1, 80)) end
            else
              local age = lab.R.T - foundT
              if age > maxAgeBy[cat] then maxAgeBy[cat] = age; worstDetail = cat .. idx .. '@flush' .. string.format('%.2f', pc.flushT) end
              if age > 6.2 then okAll = false; midsync = midsync + 1; print('   stale ' .. cat .. idx .. ' at flush t=' .. string.format('%.2f', pc.flushT) .. ' age=' .. string.format('%.2f', age)) end
            end
          end
        end
        staleChecks[#staleChecks + 1] = { flushT = pc.flushT, ok = okAll }
      end
    end
    -- at t≈24.8 trigger mirror RESYNC so the re-FULL starts just before the 25s boundary → splits across batches
    -- v6.92 默认差量不节流、FULL 按 fullMaxPerTick=3/tick 小步流式：在 24.95 发 RESYNC，
    -- 主机 24.9667 起发 3 包/tick，到 25.0 批次边界只送出 9/15 包 → 真正跨 5s 批次的重同步。
    if not resyncIssued and lab.R.T >= 24.95 then
      resyncIssued = true
      preResyncMir = lab.mir.stats.fullDone
      expectOldCells = nonEmpty(lab.mir:getSnapshot())
      lab.mir:requestResync('manual')
    end
    if resyncIssued and lab.R.T >= 25.08 and lab.R.T < 25.2 then
      -- first slice of re-FULL delivered at 25.0; live board must still be the OLD complete frame (not blank)
      local ms = lab.mir:getSnapshot()
      if lab.mir.stats.fullDone == preResyncMir and nonEmpty(ms) ~= expectOldCells then
        midsync = midsync + 1; print('   staging leaked into live view at t=' .. string.format('%.2f', lab.R.T) .. ' old=' .. expectOldCells .. ' now=' .. nonEmpty(ms))
      end
      if lab.mir.stats.fullDone == preResyncMir then syncingSeen = true end
    end
  end
  eq(anchorBad, 0, 'T2e every real wall-anchored piece survives packPiece/unpackPiece (x & absolute cells)')
  print(string.format('   [B read] t=%.2f host.fullDone=%s mir.fullDone=%s mir.resyncSent=%s mir.resyncTimeouts=%s mir.gap=%s mir.stateIgnored=%s mir.staleSeq=%s host.fullLastPackets=%s host.fullLastTicks=%s',
    lab.R.T, tostring(lab.host.stats.fullDone), tostring(lab.mir.stats.fullDone), tostring(lab.mir.stats.resyncSent), tostring(lab.mir.stats.resyncTimeouts), tostring(lab.mir.stats.gap), tostring(lab.mir.stats.stateIgnored), tostring(lab.mir.stats.staleSeq), tostring(lab.host.stats.fullLastPackets), tostring(lab.host.stats.fullLastTicks)))
  local maxAge = 0
  for _, cat in ipairs(CATS) do if maxAgeBy[cat] > maxAge then maxAge = maxAgeBy[cat] end end
  ok(#staleChecks >= 4 and midsync == 0, 'T2f under 5s-batch delivery every visible component shows a real recent host value (no phantom/staged leak; bounded staleness)', 'checks=' .. #staleChecks .. ' fail=' .. midsync .. ' maxAge=' .. string.format('%.2f', maxAge))
  ok(maxAge <= 6.2, 'T2f2 worst observed component staleness under 5s-batch delivery <= 6.2s', string.format('board=%.2f piece=%.2f ghost=%.2f %s', maxAgeBy.board, maxAgeBy.piece, maxAgeBy.ghost, worstDetail))
  ok(lab.mir.stats.fullDone >= 2, 'T2g re-FULL completed after mid-play RESYNC across a batch boundary', lab.mir.stats.fullDone)
  ok(lab.mir.stats.resyncTimeouts == 0, 'T2h no syncing/silence timeout under 5s-batch delivery', lab.mir.stats.resyncTimeouts)
  ok(lab.mir.stats.resyncSent <= 2, 'T2i mirror did not spam RESYNC beyond initial start + one manual', lab.mir.stats.resyncSent)
  ok(syncingSeen, 'T2j observed partial re-FULL in flight (staging phase) across the 25s boundary')
  local wmax = maxWin(lab.hostSend, 5.0)
  -- v6.92 默认契约（lead 反馈 68→61/68 后定）：日常差量(PIECE/ROW/EVENT)不节流以保留逐手反馈，
  -- 仅 FULL 重传小步限流（fullMaxPerTick=3/tick；dense ROWX 后整份快照 15 包 / 5 tick）。
  ok(lab.host.opts.stateRate == 0, 'T2k default keeps deltas unthrottled (stateRate=0) to preserve per-action feedback')
  ok(lab.host.stats.fullLastPackets <= 18 and lab.host.stats.fullLastTicks >= 5,
    'T2k2 FULL retransmit is compact + streamed (dense packets<=18, ticks>=5)', tostring(lab.host.stats.fullLastPackets) .. '/' .. tostring(lab.host.stats.fullLastTicks))
  ok((lab.host.stats.fullLastPackets or 0) <= 3 * (lab.host.stats.fullLastTicks or 0),
    'T2k3 FULL never exceeds fullMaxPerTick=3 packets per tick', tostring(lab.host.stats.fullLastPackets) .. '/' .. tostring(lab.host.stats.fullLastTicks))
  local avg = #lab.hostSend / math.max(lab.R.T, 1)
  print(string.format('   [B2 read] default unthrottled: maxWin5s=%d avg=%.2f/s total=%d (v6.91 old-即时口径；3744 回放日志观察到成簇 17-43/5s，成因属推断、仅作回放模型，非硬上限)', wmax, avg, #lab.hostSend))
  ok(avg <= 16.0, 'T2l default host STATE+FULL average rate <= 16/s under 60Hz sim with 5Hz inputs', string.format('%.2f/s total=%d maxWin=%d', avg, #lab.hostSend, wmax))
  -- END ordering / result
  local i36, i20, t36, t20 = nil, nil, nil, nil
  for i, e in ipairs(lab.sendLog) do
    if e.kind == 36 and not i36 then i36, t36 = i, e.t end
    if e.kind == 20 and not i20 then i20, t20 = i, e.t end
  end
  ok(i36 ~= nil and i20 ~= nil, 'T3a host emitted END(36) and SETTLE(20)')
  ok(i36 ~= nil and i20 ~= nil and i36 < i20, 'T3b host emitted END(36) before SETTLE(20)', tostring(i36) .. ' vs ' .. tostring(i20))
  ok(t36 ~= nil and t20 ~= nil and math.abs(t36 - t20) < 1e-6, 'T3c END and SETTLE in the same tick (terminal tick bypasses pacing)', tostring(t36) .. ' / ' .. tostring(t20))
  -- flush windows: find the batch that carried END / 20
  local seqKinds = {}
  for _, e in ipairs(lab.sendLog) do if e.t >= (t20 or 1e18) - 1e-6 then seqKinds[#seqKinds + 1] = e.kind end end
  local firstTerm = nil
  for _, kk in ipairs(seqKinds) do if kk == 36 or kk == 20 then firstTerm = kk break end end
  local i20k = nil
  for i, kk in ipairs(seqKinds) do if kk == 20 then i20k = i break end end
  ok(firstTerm == 36 and i20k ~= nil, 'T3d terminal outbound order: optional STATE diffs, then 36 before 20', table.concat(seqKinds, ','))
  print(string.format('   [C read] host end=$%s settle=$%s fullEnd=%s', tostring(t36), tostring(t20), tostring(lab.host.stats.fullDone)))
  -- deliver remaining batches (END+20 will be in the batch emitted at t20 → its flush is the next 5s boundary)
  local guard = 0
  while lab.mir.stats.endRecv == 0 and lab.mir.stats.settleRecv == 0 and guard < 60 * 12 do lab.run(1, onFlush); guard = guard + 1 end
  ok(lab.mir.stats.endRecv == 1, 'T3e mirror received END(36) even though room stage already left RUN', lab.mir.stats.endRecv)
  ok(lab.mir.stats.settleRecv >= 1 or lab.mir.stats.settleDup >= 1, 'T3f mirror handled SETTLE(20) (applied or idempotent dup after earlier END)', tostring(lab.mir.stats.settleRecv) .. '/' .. tostring(lab.mir.stats.settleDup))
  eq(#R.clients[2].ends, 1, 'T3g mirror onEnd fired exactly once')
  local mr, hr = lab.mir:getSnapshot().result, lab.host:getSnapshot().result
  ok(mr ~= nil and hr ~= nil, 'T3h both host and mirror expose result')
  if mr and hr then
    ok(mr.winner == hr.winner and mr.reason == hr.reason and (mr.score1 or 0) == (hr.score1 or 0) and (mr.score2 or 0) == (hr.score2 or 0), 'T3i mirror result equals host result (incl. scores)', string.format('mir=%s/%s/%s/%s host=%s/%s/%s/%s', tostring(mr.winner), tostring(mr.reason), tostring(mr.score1), tostring(mr.score2), tostring(hr.winner), tostring(hr.reason), tostring(hr.score1), tostring(hr.score2)))
  end
  local dEnd = cmpSnap(lab.host:getSnapshot(), lab.mir:getSnapshot())
  ok(dEnd == nil, 'T3j final board state equals host after terminal flush', dEnd)
  -- DONE tick is a no-op: repeated setMatch/tick must not clear the result
  local before = lab.mir:getSnapshot()
  for _ = 1, 30 do lab.run(1) end
  local after = lab.mir:getSnapshot()
  ok(after.result ~= nil and before.result ~= nil and after.result.winner == before.result.winner and after.result.reason == before.result.reason, 'T3k ticks after DONE keep SETTLE result intact')
  local dAfter = cmpSnap(before, after)
  ok(dAfter == nil, 'T3l ticks after DONE keep view intact', dAfter)
  print(string.format('   [C2 read] mir.endRecv=%d mir.settleRecv=%d mir.ends=%d mir.phase=%s', lab.mir.stats.endRecv, lab.mir.stats.settleRecv, #R.clients[2].ends, lab.mir.phaseName()))
end

-- ===== 4) Single dropped diff packet → gap → RESYNC → paced FULL → recover (bursty 5s delivery) =====
do
  local lab = newLab(true)
  local R = lab.R
  R:open { id = 2, round = 1, mode = 0, host = 1, players = { 1, 2 }, stage = 'PLAY', matchSeconds = 80 }
  lab.run(12)
  R:startRun()
  -- initial sync
  lab.run(60 * 6)
  local synced0 = lab.mir.stats.synced
  ok(synced0 == true or lab.mir.stats.fullDone >= 1, 'T4a initial sync under bursty delivery')
  local dropped, gap0 = false, lab.mir.stats.gap
  local dropAt = nil
  R.dropFn = function(pkt, toPid)
    if not dropped and toPid == 2 and pkt.from == 1 and pkt.kind == 32 and ((pkt.c or 0) & 15) == 1 and R.T > 8.5 then
      dropped = true; dropAt = R.T
      return true -- drop one ROW diff
    end
    return false
  end
  local flushCmp = nil
  local function onFlush(kind, d) if kind == 'flush' then flushCmp = { snap = lab.host:getSnapshot(), t = d.t } end end
  local recoveredAt = nil
  local k = 0
  local acts = { 'hard', 'hard', 'left', 'left', 'hard', 'rot', 'hard', 'right', 'hard', 'hard' }
  for f = 1, 60 * 45 do
    if f % 20 == 0 then k = k + 1; lab.host:input(acts[(k % #acts) + 1]) end
    lab.run(1, onFlush)
    -- 丢弃发送侧的一包后，下一批尚未抵达时镜像仍显示 synced；这段不算恢复。
    if lab.mir.stats.gap > gap0 and lab.mir.synced and not recoveredAt then recoveredAt = R.T end
  end
  ok(dropped, 'T4b dropped one real ROW diff packet at t=' .. tostring(dropAt and string.format('%.2f', dropAt)))
  ok(lab.mir.stats.gap >= 1, 'T4c mirror detected seq gap', lab.mir.stats.gap)
  ok(recoveredAt ~= nil, 'T4d mirror recovered (synced again) after gap → RESYNC → paced FULL', tostring(recoveredAt and string.format('%.2f', recoveredAt)))
  ok(recoveredAt ~= nil and (recoveredAt - dropAt) <= 16, 'T4e recovery within 16s under 5s-batch delivery', recoveredAt and string.format('%.2fs', recoveredAt - dropAt))
  local d = cmpSnap(flushCmp and flushCmp.snap, lab.mir:getSnapshot())
  ok(d == nil, 'T4e2 final cells and pieces converge after a missing ROW', d)
  if recoveredAt then print(string.format('   [D recovery] elapsed=%.2fs', recoveredAt - dropAt)) end
  print(string.format('   [D read] drop=%.2f gap=%s mir.resyncSent=%s mir.resyncTimeouts=%s fullRecv=%s fullDone=%s stateIgnored=%s', dropAt, tostring(lab.mir.stats.gap), tostring(lab.mir.stats.resyncSent), tostring(lab.mir.stats.resyncTimeouts), tostring(lab.mir.stats.fullRecv), tostring(lab.mir.stats.fullDone), tostring(lab.mir.stats.stateIgnored)))
  ok(lab.mir.stats.resyncSent <= 4, 'T4f mirror RESYNC not spammed (backoff + cooldown)', lab.mir.stats.resyncSent)
  local steadySend, termN = {}, 0
  local tTerm = nil
  local tEndSent = lab.host.lastEndSentT or 1e18
  for _, e in ipairs(lab.hostSend) do if tTerm or (e.t >= tEndSent - 1e-6) then termN = termN + 1 else steadySend[#steadySend + 1] = e end end
  -- 终局 tick 有意旁路限速（补发全部最新差量 + END/SETTLE/重试），单独计数，不计入稳态预算
  local steadyMax = maxWin(steadySend, 5.0)
  print(string.format('   [D2 read] steady maxWin(32/33 per 5s)=%d terminalBurst=%d total=%d tEnd=%s', steadyMax, termN, #lab.hostSend, tostring(lab.host.lastEndSentT)))
  -- v6.92 默认不节流差量（feedback 68/68 要求）；FULL 重传仍小步流式：≤3 包/tick、整份 ≤18 包。
  local fp, ft = lab.host.stats.fullLastPackets or 0, lab.host.stats.fullLastTicks or 0
  ok(fp <= 18 and ft >= 5 and fp <= 3 * ft, 'T4g recovery FULL retransmit is dense + paced (packets<=18, ticks>=5, <=3/tick)', tostring(fp) .. '/' .. tostring(ft))
  ok(steadyMax > 0, 'T4g1b steady-state diffs still flowing unthrottled during recovery window', steadyMax)
  ok(termN <= 120, 'T4g2 terminal tick burst bounded (flush all changed + END/SETTLE + retries)', termN)
end

-- ===== 5) SETTLE(20) arrives before END(36)/final STATE (lead server change): DONE still accepts, result preserved =====
do
  local lab = newLab(true)
  local R = lab.R
  R:open { id = 3, round = 1, mode = 0, host = 1, players = { 1, 2 }, stage = 'PLAY', matchSeconds = 14 }
  lab.run(10)
  R:startRun()
  -- let it end naturally; capture the terminal batch
  local terminal = nil
  local function onFlush(kind, d)
    if kind ~= "flush" then return end
    if not terminal and d.batch then
      for _, it in ipairs(d.batch) do if it.pkt.kind == 36 or it.pkt.kind == 20 then terminal = d.batch; break end end
    end
  end
  for f = 1, 60 * 20 do lab.run(1, onFlush); if terminal then break end end
  ok(terminal ~= nil, 'T5a captured terminal batch')
  if terminal then
    -- simulate transport reordering: deliver 20 first, then remaining 36/32 in original order
    local ordered = {}
    for _, it in ipairs(terminal) do if it.pkt.kind == 20 then ordered[#ordered + 1] = it end end
    for _, it in ipairs(terminal) do if it.pkt.kind ~= 20 then ordered[#ordered + 1] = it end end
    for _, it in ipairs(ordered) do R:write(it) end
    local ms = lab.mir:getSnapshot()
    ok(ms.result ~= nil, 'T5b mirror shows result when 20 arrives first')
    local w0, s1 = ms.result and ms.result.winner, ms.result and ms.result.score1
    ok(lab.mir.stats.endRecv == 1, 'T5c late END(36) still accepted in DONE', lab.mir.stats.endRecv)
    local ms2 = lab.mir:getSnapshot()
    ok(ms2.result ~= nil and ms2.result.winner == w0 and (ms2.result.score1 or 0) >= (s1 or 0), 'T5d late END merges without losing SETTLE result', string.format('%s/%s -> %s/%s', tostring(w0), tostring(s1), tostring(ms2.result and ms2.result.winner), tostring(ms2.result and ms2.result.score1)))
    eq(#R.clients[2].ends, 1, 'T5e onEnd fired once even with 20-first ordering')
  end
end

-- 5b: 时间刚好用尽时重传尚未完成。20 之后服务端不能再转发剩余半盘。
do
  local lab = newLab(false)
  local R = lab.R
  lab.host.opts.fullMaxPerTick = 1
  R:open { id=7, round=1, mode=0, host=1, players={1,2}, stage='PLAY', matchSeconds=2 }
  lab.run(10); R:startRun(); lab.run(117)
  lab.mir:requestResync('manual'); lab.run(2)
  ok(lab.host.fullActive, 'T5f FULL really is in flight before time expires')
  lab.run(12)
  local tail, ending, report
  for i, p in ipairs(lab.sendLog) do
    if p.kind == 32 and (p.c & 15) == 6 then tail = i end
    if p.kind == 36 then ending = ending or i end
    if p.kind == 20 then report = report or i end
  end
  ok(tail and ending and report and tail < ending and ending < report and lab.mir.stats.fullDone >= 2,
    'T5g complete in-flight FULL, then END, then SETTLE; never report half a board')
end

-- ===== 6) Opt-in overload guard: stateRate>0 still bounds sustained outbound (optional; OFF by default) =====
do
  local lab = newLab(true)
  local R = lab.R
  -- 仅显式开启压力模式：默认 stateRate=0（差量不节流，保反馈）。这里验证压力阀仍有效。
  lab.host.opts.stateRate = 7.0
  lab.host.opts.stateBurst = 8
  lab.host.opts.stateMaxPerTick = 2
  lab.host.opts.pieceRate = 0
  R:open { id = 6, round = 1, mode = 0, host = 1, players = { 1, 2 }, stage = 'PLAY', matchSeconds = 120 }
  lab.run(10)
  R:startRun()
  lab.run(60 * 6)
  local acts = { 'left', 'left', 'rot', 'right', 'hard', 'right', 'rot', 'left', 'hard' }
  local k = 0
  for f = 1, 60 * 15 do
    if f % 15 == 0 then k = k + 1; lab.host:input(acts[(k % #acts) + 1]) end
    lab.run(1)
  end
  local tEndSent = lab.host.lastEndSentT or 1e18
  local steady = {}
  for _, e in ipairs(lab.hostSend) do if e.t < tEndSent - 1e-6 then steady[#steady + 1] = e end end
  local w = maxWin(steady, 5.0)
  local avg = #steady / math.max(lab.R.T, 1)
  print(string.format('   [E read] opt-in stateRate=7: maxWin5s=%d avg=%.2f/s total=%d phase=%s end=%s', w, avg, #steady, lab.mir.phaseName(), tostring(lab.host.lastEndSentT)))
  ok(w <= 43, 'T6a opt-in stateRate=7 bounds host 32/33 to <=43 per 5s window', w)
  ok(avg <= 8.5, 'T6b opt-in stateRate=7 average <=8.5/s', string.format('%.2f', avg))
  ok(lab.mir.stats.resyncTimeouts == 0, 'T6c opt-in overload mode remains healthy (no sync timeout)', tostring(lab.mir.stats.resyncTimeouts))
end

print(string.format('== sync_v692: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
