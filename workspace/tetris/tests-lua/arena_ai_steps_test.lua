--[[==========================================================================
 tests-lua/arena_ai_steps_test.lua —— v6.94 合作 AI「像玩家一样逐帧合法行动」独立回归
 ----------------------------------------------------------------------------
 真实 core_arena 引擎，真实 dt=1/60。逐个时步对照行动前/后的活动块，验证：
   * 思考期：只允许自然重力（y 每 0.5s 下移 1 格，x/rot/cells 不变，阶段必须仍是 think）；
   * 行动期：重力暂停；每个时步至多一个原子动作——顺时针旋转一次（不踢墙，x/y 必须不变）
     或横移一格（y/rot/cells 必须不变）；动作后活动块与堆叠/其它活动块不碰撞、不出界；
     移动/旋转本身不加分；
   * 落点：对齐后至少停顿一个动作间隔，再经 AB.hardDrop 合法下落；AI 事件 dropped 恰等于
     y 增量、计真实硬降分；所有 board2 锁定都必须是 AI 自己的 ai+hard 锁定，同帧成对出现；
   * 可见性：相邻动作至少间隔 1 帧；默认档的间隔不应退化成逐帧连走（可见间隔占比统计）。
 另含一个注入 planner 的确定性场景组：贴左墙旋转+逐格横移（并核对每步 y 不变）、
 贴右墙越界目标重规划→兜底原地硬降、贴墙受阻后重规划成功、堆叠柱阻挡横移后重规划。
 判据：exit 0。未修复（单帧瞬移）时，第一组默认档逐帧不变量必然失败。
 Run: E:/tools/lua53/lua53.exe tests-lua/arena_ai_steps_test.lua
=========================================================================]]
local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end
local CFG = load('lua/tetris/config.lua')
local P_MOD = load('lua/tetris/core_pieces.lua')
local BM = load('lua/tetris/core_board.lua')
local RNG = load('lua/tetris/core_rng.lua')
local SK = load('lua/tetris/core_mp_skill.lua')
local AB = load('lua/tetris/core_arena_board.lua')
local ARENA = load('lua/tetris/core_arena.lua')

local pass, fail = 0, 0
local function ok(cond, label, detail)
  if cond then pass = pass + 1; print('ok   ' .. label)
  else fail = fail + 1; print('FAIL ' .. label .. (detail ~= nil and (' :: ' .. tostring(detail)) or '')) end
end

local function sig(p)
  local t = {}
  for i = 1, #p.cells do t[i] = tostring(p.cells[i][1]) .. ',' .. tostring(p.cells[i][2]) end
  return table.concat(t, ';')
end
local function snap(p)
  if not p then return nil end
  return { name = p.name, x = p.x, y = p.y, rot = p.rot, cells = sig(p) }
end
local function fmtPiece(p)
  if not p then return 'nil' end
  return string.format('%s(x=%d,y=%d,rot=%d)', tostring(p.name), p.x, p.y, p.rot)
end

local function newArena(opts)
  local spec = { pieces = P_MOD.new { shapes = CFG.SHAPES, cols = CFG.COLS }, boardModule = BM,
    rngModule = RNG, skill = SK, arenaBoard = AB, num = CFG.NUM, garbageColor = CFG.COL_GRAY,
    seed = opts.seed, matchSeconds = opts.cap, aiLevel = opts.tier or 2, aiDelay = opts.aiDelay }
  if opts.plan then spec.ai = { plan = opts.plan } end
  local A = ARENA.new(spec)
  local m = { mode = 0, host = 1, players = { 1 }, matchSeconds = opts.cap, seed = opts.seed }
  if opts.aiDelay ~= nil then m.aiDelay = opts.aiDelay end
  local good, why = A:begin(m)
  assert(good, why)
  return A
end

-- 逐帧不变量巡检器。返回统计；任何违规都记入 stats.violations / vmsgs。
local function inspect(opts)
  local A = newArena(opts)
  local BK = A._board   -- core_arena_board.new 返回的盘面工具（模块本身只有 .new）
  local dt = opts.dt or (1 / 60)
  local blank = {}
  for r = 1, 20 do blank[r] = {}; for c = 1, 10 do blank[r][c] = 0 end end
  if opts.obstacle then
    local grid = {}
    for r = 1, 20 do grid[r] = {}; for c = 1, 10 do grid[r][c] = 0 end end
    for _, cell in ipairs(opts.obstacle) do grid[cell[1]][cell[2]] = CFG.COL_GRAY or 0xFF888888 end
    assert(A:setBoardCells(2, grid))
  end
  local S = { label = opts.label, ticks = 0, aiEvents = 0, hardLocks = 0, gravityRows = 0,
    rotActions = 0, moveActions = 0, gaps = 0, gapsVisible = 0, maxGap = 0, pauses = 0, minPause = 1e9,
    replans = 0, plans = 0, fallbacks = 0, violations = 0, vmsgs = {}, actions = {},
    aiEv = nil, lockEv = nil, finalScore = 0, scoreDrops = {} }
  local function viol(msg)
    S.violations = S.violations + 1
    if #S.vmsgs < 12 then S.vmsgs[#S.vmsgs + 1] = 't=' .. tostring(S.ticks) .. ' ' .. msg end
  end
  local st, g, board, gid, p
  local prev, prevPhase, prevScore
  local obsMoves, obsRots, actStartTick, lastAlignTick, actionLast
  local function readState()
    st = A._active
    g = st.groups[2]
    board = st.boards[2]
    gid = board.groupIds[1]
    p = gid and board.pieces[gid] or nil
  end
  readState()
  prev, prevPhase, prevScore = snap(p), g.aiPhase, g.score or 0
  obsMoves, obsRots, actStartTick, lastAlignTick, actionLast = 0, 0, nil, nil, nil
  local t, result = 0, nil
  local aiSeen, lockSeen
  local function resetPieceTracking()
    obsMoves, obsRots, actStartTick, lastAlignTick, actionLast = 0, 0, nil, nil, nil
  end
  local function recordAction(label, pNow)
    if actionLast then
      local gap = S.ticks - actionLast
      S.gaps = S.gaps + 1
      if gap >= 2 then S.gapsVisible = S.gapsVisible + 1 end
      if gap > S.maxGap then S.maxGap = gap end
      if gap < 1 then viol('two actions in one tick') end
    end
    actionLast = S.ticks
    if opts.collectPath then
      S.actions[#S.actions + 1] = { label = label, x = pNow.x, y = pNow.y, rot = pNow.rot, tick = S.ticks }
    end
  end
  while S.ticks < (opts.maxTicks or 100000) do
    st = A._active
    if not st or st.result then break end
    assert(A:setBoardCells(1, blank))
    readState()
    prev, prevPhase, prevScore = snap(p), g.aiPhase, g.score or 0
    A:step(dt); S.ticks = S.ticks + 1; t = S.ticks * dt
    local evs = A:drainEvents()
    readState()
    aiSeen, lockSeen = nil, nil
    local locks2 = 0
    for _, ev in ipairs(evs) do
      if ev.type == 'ai' and ev.board == 2 then aiSeen = ev
      elseif ev.type == 'lock' and ev.board == 2 then
        lockSeen = ev; locks2 = locks2 + 1
      end
    end
    if locks2 > 1 then viol('multiple board2 locks in one tick') end
    if lockSeen and not aiSeen then viol('board2 locked without AI event: ' .. fmtPiece(p)) end
    if aiSeen and not lockSeen then viol('AI event without board2 lock in same tick') end
    if aiSeen then
      S.aiEvents = S.aiEvents + 1; S.aiEv = aiSeen
      S.scoreDrops[#S.scoreDrops + 1] = aiSeen.dropped
      if not (prev and prevPhase == 'act') then viol('AI event without a preceding act-phase piece') end
      if not (aiSeen.hard == true and lockSeen and lockSeen.ai == true and lockSeen.hard == true) then
        viol('AI lock is not ai+hard')
      end
      if prev and prev.name == aiSeen.name then
        if not (aiSeen.dropped and aiSeen.dropped > 0 and aiSeen.y == prev.y + aiSeen.dropped) then
          viol('hardDrop event y/dropped mismatch: prevY=' .. prev.y .. ' evY=' .. tostring(aiSeen.y) .. ' dropped=' .. tostring(aiSeen.dropped))
        end
        if aiSeen.x ~= prev.x or aiSeen.rot ~= prev.rot then viol('hardDrop changed x/rot before event') end
        if aiSeen.rotations ~= obsRots then viol('event rotations=' .. tostring(aiSeen.rotations) .. ' observed=' .. obsRots) end
        if aiSeen.moves ~= obsMoves then viol('event moves=' .. tostring(aiSeen.moves) .. ' observed=' .. obsMoves) end
        if aiSeen.interval == nil or aiSeen.interval <= 0 then viol('bad action interval') end
        if not actStartTick or S.ticks <= actStartTick then viol('hardDrop without at least one tick after deciding') end
        local ref = lastAlignTick or actStartTick
        if ref then
          local pause = S.ticks - ref
          if pause < 1 then viol('no endpoint pause before hardDrop') end
          S.pauses = S.pauses + 1
          if pause < S.minPause then S.minPause = pause end
        end
        S.replans = S.replans + (aiSeen.replans or 0)
        S.plans = S.plans + (aiSeen.plans or 0)
        if aiSeen.plan == 'fallback' then S.fallbacks = S.fallbacks + 1 end
      else
        viol('AI event piece identity mismatch: ev=' .. tostring(aiSeen.name) .. ' prev=' .. tostring(prev and prev.name))
      end
      S.hardLocks = S.hardLocks + 1
      S.lockEv = lockSeen
    end
    if st.result then result = st.result; break end
    local okPhase = true
    if aiSeen then
      -- 本帧已锁旧块（对照已在上方完成），并可能立即出生下一块：只校验新块出生合法性。
      resetPieceTracking()
      if p and BK.collides(board, gid, p.cells, p.x, p.y) then viol('newly spawned AI piece collides') end
      if opts.stopAtFirstAI then
        prev, prevPhase = snap(p), g.aiPhase
        break
      end
    elseif prev == nil then
      if p then
        -- 新块出生（首块或上一块已锁后的下一块）：追踪计数归零，不算动作。
        resetPieceTracking()
      end
    elseif p == nil then
      viol('AI piece vanished without ai/lock event: ' .. fmtPiece(prev))
      okPhase = false
    elseif p.name ~= prev.name then
      viol('AI piece changed without ai/lock event: ' .. prev.name .. ' -> ' .. tostring(p.name))
      resetPieceTracking()
    else
      local dx, dy = p.x - prev.x, p.y - prev.y
      local drot = (p.rot - prev.rot) % 4
      local nowSig = sig(p)
      if (g.score or 0) ~= prevScore then viol('score changed outside lock tick') end
      if g.aiPhase == 'act' and prevPhase ~= 'act' then
        if prevPhase ~= 'think' then viol('illegal phase -> act: ' .. tostring(prevPhase)) end
        if actStartTick then viol('act phase entered twice for same piece') end
        actStartTick = S.ticks
      end
      if prevPhase == 'act' and g.aiPhase ~= 'act' then viol('act phase left without lock: ' .. tostring(g.aiPhase)) end
      if dx ~= 0 or dy ~= 0 or drot ~= 0 then
        if dy ~= 0 then
          if not (dx == 0 and drot == 0 and nowSig == prev.cells and dy == 1 and prevPhase == 'think') then
            viol('illegal vertical change outside think gravity: ' .. fmtPiece(prev) .. ' -> ' .. fmtPiece(p) .. ' phase=' .. tostring(prevPhase))
          else
            S.gravityRows = S.gravityRows + 1
          end
        elseif drot ~= 0 then
          if not (dx == 0 and dy == 0 and drot == 1 and prevPhase == 'act' and p.x == prev.x and p.y == prev.y) then
            viol('illegal rotation step: ' .. fmtPiece(prev) .. ' -> ' .. fmtPiece(p) .. ' phase=' .. tostring(prevPhase))
          else
            S.rotActions = S.rotActions + 1; obsRots = obsRots + 1
            recordAction('rot->' .. p.rot, p)
            lastAlignTick = S.ticks
          end
        else
          if not (math.abs(dx) == 1 and dy == 0 and drot == 0 and nowSig == prev.cells and prevPhase == 'act') then
            viol('illegal horizontal step: ' .. fmtPiece(prev) .. ' -> ' .. fmtPiece(p) .. ' phase=' .. tostring(prevPhase))
          else
            S.moveActions = S.moveActions + 1; obsMoves = obsMoves + 1
            recordAction(dx > 0 and '+x' or '-x', p)
            lastAlignTick = S.ticks
          end
        end
      end
    end
    -- 每个仍存在的活动块每帧都必须落在合法位置（不与堆叠/其它活动块重叠，且不出界）。
    if p and okPhase then
      if BK.collidesStack(board, p.cells, p.x, p.y) then viol('AI piece overlaps stack or out of bounds: ' .. fmtPiece(p)) end
      if BK.collidesPieces(board, p.cells, p.x, p.y, gid) then viol('AI piece overlaps another active piece: ' .. fmtPiece(p)) end
    end
    prev, prevPhase = snap(p), g.aiPhase
  end
  local snapA = A:snapshot()
  S.finalScore = snapA.groups[2].score or 0
  S.lines = snapA.groups[2].lines or 0
  S.result = result
  A:finish()
  return S
end

-- ===========================================================================
-- 一、默认内置 AI：多种子/三档逐帧不变量 + 可见间隔 + 合法收束
-- ===========================================================================
local runs = {
  { label = 'tier2 seed=20261214', seed = 20261214, tier = 2, cap = 180 },
  { label = 'tier2 seed=1', seed = 1, tier = 2, cap = 120 },
  { label = 'tier2 seed=2', seed = 2, tier = 2, cap = 120 },
  { label = 'tier3 seed=1', seed = 1, tier = 3, cap = 120 },
  { label = 'tier1 seed=20261214', seed = 20261214, tier = 1, cap = 120 },
}
for _, ro in ipairs(runs) do
  local S = inspect(ro)
  ok(S.violations == 0, ro.label .. ' per-tick legal-action invariants', S.violations .. ': ' .. table.concat(S.vmsgs, ' ; '))
  ok(S.aiEvents > 0 and S.aiEvents == S.hardLocks, ro.label .. ' every AI event has its own hard+ai lock', S.aiEvents .. '/' .. S.hardLocks)
  ok(S.gravityRows > 0, ro.label .. ' think phase still uses natural gravity', S.gravityRows)
  ok(S.rotActions > 0, ro.label .. ' rotates one clockwise step per action', S.rotActions)
  ok(S.moveActions > 0, ro.label .. ' moves one cell per action', S.moveActions)
  ok(S.replans == 0 and S.fallbacks == 0, ro.label .. ' default planner needs no replan/fallback', S.replans .. '/' .. S.fallbacks)
  ok(S.gaps > 0 and S.gapsVisible / S.gaps == 1, ro.label .. ' every consecutive AI action separated by >=2 frames (60Hz)',
    string.format('%d/%d visible, maxGap=%d', S.gapsVisible, S.gaps, S.maxGap))
  ok(S.pauses > 0 and S.minPause >= 1, ro.label .. ' endpoint pause >=1 frame before hard drop', S.pauses)
  print(string.format('   [steps] %s ticks=%d aiLocks=%d gravityRows=%d rot=%d move=%d gaps=%d visible=%d maxGap=%d minEndpointPause=%d score=%d lines=%d',
    ro.label, S.ticks, S.hardLocks, S.gravityRows, S.rotActions, S.moveActions, S.gaps, S.gapsVisible, S.maxGap, S.pauses > 0 and S.minPause or -1, S.finalScore, S.lines))
end

-- ===========================================================================
-- 二、确定性场景 1：思考期自然下落 1 格 → 行动期先旋转 1 次、再逐格左移 4 格到 x=0
--     全程行动期 y 恒为 2（移动不叠加下落），对齐后停一间隔再合法硬降 16 格到 y=18。
-- ===========================================================================
do
  local S = inspect({ label = 'wall-left rotate+move', seed = 20261214, tier = 2, cap = 20, aiDelay = 2.0,
    collectPath = true, stopAtFirstAI = true, plan = function() return { x = 0, rot = 1 } end })
  local ev = S.aiEv or {}
  ok(S.violations == 0, 'S1 left-wall rotate/move per-tick invariants', S.violations .. ': ' .. table.concat(S.vmsgs, ' ; '))
  ok(S.gravityRows == 1, 'S1 exactly one natural gravity drop during think (0.9s < 1.0s)', S.gravityRows)
  ok(S.rotActions == 1 and S.moveActions == 4, 'S1 exactly 1 rotation + 4 lateral moves', S.rotActions .. '/' .. S.moveActions)
  ok(ev.name == 'T' and ev.x == 0 and ev.y == 18 and ev.rot == 1 and ev.rotations == 1 and ev.moves == 4,
    'S1 event shows T rotated cw then walked 4→3→2→1→0 to left wall', string.format('%s x=%s y=%s rot=%s rots=%s moves=%s', tostring(ev.name), tostring(ev.x), tostring(ev.y), tostring(ev.rot), tostring(ev.rotations), tostring(ev.moves)))
  ok(ev.hard == true and ev.dropped == 16 and ev.plan == 'step' and ev.replans == 0, 'S1 legal hard drop 16 from y=2 (17 total incl. 1 gravity), no replan',
    string.format('dropped=%s plan=%s replans=%s', tostring(ev.dropped), tostring(ev.plan), tostring(ev.replans)))
  local pstr, allY2 = {}, true
  for i, a in ipairs(S.actions) do
    pstr[i] = a.label .. '@y' .. a.y .. ',x' .. a.x
    if a.y ~= 2 then allY2 = false end
  end
  ok(#S.actions == 5 and allY2, 'S1 all action ticks on y=2 (no falling while moving) and one action per tick', table.concat(pstr, ' | '))
  ok(S.actions[1] and S.actions[1].label == 'rot->1' and S.actions[1].x == 4 and S.actions[1].y == 2,
    'S1 rotates first at spawn x=4, y=2', S.actions[1] and S.actions[1].label)
  local xs = { S.actions[1] and S.actions[1].x, S.actions[1] and S.actions[1].x, S.actions[1] and S.actions[1].x, S.actions[1] and S.actions[1].x, S.actions[1] and S.actions[1].x }
  local sawMoves = 0; local seq = {}
  for _, a in ipairs(S.actions) do if a.label == '-x' then sawMoves = sawMoves + 1; seq[sawMoves] = a.x end end
  ok(seq[1] == 3 and seq[2] == 2 and seq[3] == 1 and seq[4] == 0, 'S1 lateral positions decrease exactly one column per tick: 3,2,1,0', table.concat(seq, ','))
  ok(S.finalScore == 32, 'S1 real hard-drop score = 16 cells × 2 = 32', S.finalScore)
  print('   [S1 path] ' .. table.concat(pstr, ' | ') .. ' | hardDrop->y18')
end

-- ===========================================================================
-- 三、确定性场景 2：目标越过右墙 x=9 不可达。只允许走到墙边 x=8，下一步撞墙 →
--     重规划累计超过上限 → 兜底原地对齐后合法硬降（不是瞬移到目标 x=9）。
-- ===========================================================================
do
  local S = inspect({ label = 'right-wall unreachable target -> fallback', seed = 20261214, tier = 2, cap = 20, aiDelay = 0.4,
    collectPath = true, stopAtFirstAI = true, plan = function() return { x = 9, rot = 0 } end })
  local ev = S.aiEv or {}
  ok(S.violations == 0, 'S2 right-wall boundary fallback per-tick invariants', S.violations .. ': ' .. table.concat(S.vmsgs, ' ; '))
  ok(S.moveActions == 4 and S.rotActions == 0, 'S2 stops at right wall: only 4 legal +x moves, never steps beyond', S.moveActions)
  local maxX = 0
  for _, a in ipairs(S.actions) do if a.x > maxX then maxX = a.x end end
  ok(maxX == 8 and #S.actions == 4, 'S2 furthest observed anchor x=8 (wall), target x=9 never entered', maxX .. '/' .. #S.actions)
  ok(ev.plan == 'fallback' and ev.replans == 3 and ev.x == 8 and ev.rot == 0 and ev.y == 19 and ev.dropped == 18 and ev.moves == 4,
    'S2 fallback aligns in place at x=8 then legal hard drop 18 to y=19',
    string.format('plan=%s replans=%s x=%s y=%s dropped=%s moves=%s', tostring(ev.plan), tostring(ev.replans), tostring(ev.x), tostring(ev.y), tostring(ev.dropped), tostring(ev.moves)))
  ok(ev.hard == true and S.fallbacks == 1 and S.finalScore == 36, 'S2 fallback still locks as AI hard drop with real score 36', S.finalScore)
  local pstr = {}
  for i, a in ipairs(S.actions) do pstr[i] = a.label .. '@x' .. a.x .. ',y' .. a.y end
  print('   [S2 path] ' .. table.concat(pstr, ' | ') .. ' | replan×3 -> hardDrop x8 y19')
end

-- ===========================================================================
-- 四、确定性场景 3：先给越界目标（旋转 1 次后向右走到墙边受阻）→ 重规划目标 x=6、需旋转 0 次
--     （planner.rot 是相对当前朝向的顺时针步数）→ 原路左移两格对齐后合法硬降。
-- ===========================================================================
do
  local calls = 0
  local S = inspect({ label = 'replan to reachable target', seed = 20261214, tier = 2, cap = 20, aiDelay = 0.4,
    collectPath = true, stopAtFirstAI = true, plan = function() calls = calls + 1
      if calls == 1 then return { x = 9, rot = 1 } end
      return { x = 6, rot = 0 }
    end })
  local ev = S.aiEv or {}
  ok(S.violations == 0, 'S3 replan-after-wall per-tick invariants', S.violations .. ': ' .. table.concat(S.vmsgs, ' ; '))
  ok(calls == 2 and ev.plans == 2 and ev.replans == 1 and ev.plan == 'step', 'S3 exactly one replan, then normal step execution',
    'calls=' .. calls .. ' plans=' .. tostring(ev.plans) .. ' replans=' .. tostring(ev.replans) .. ' plan=' .. tostring(ev.plan))
  ok(S.rotActions == 1 and S.moveActions == 6, 'S3 1 rotation + 4 right moves to wall + 2 left moves after replan', S.rotActions .. '/' .. S.moveActions)
  ok(ev.x == 6 and ev.rot == 1 and ev.y == 18 and ev.dropped == 17 and ev.moves == 6 and ev.rotations == 1 and ev.hard == true,
    'S3 ends at legal reachable x=6 rot=1 by hard drop (no teleport)',
    string.format('x=%s rot=%s y=%s dropped=%s moves=%s rots=%s', tostring(ev.x), tostring(ev.rot), tostring(ev.y), tostring(ev.dropped), tostring(ev.moves), tostring(ev.rotations)))
  local xs, pstr = {}, {}
  for _, a in ipairs(S.actions) do
    pstr[#pstr + 1] = a.label .. '@x' .. a.x
    if a.label ~= 'rot->1' then xs[#xs + 1] = a.x end
  end
  ok(table.concat(xs, ',') == '5,6,7,8,7,6', 'S3 observed anchors 5,6,7,8 then back 7,6', table.concat(xs, ','))
  print('   [S3 path] ' .. table.concat(pstr, ' | ') .. ' | hardDrop x6 y18')
end

-- ===========================================================================
-- 五、确定性场景 4：盘面第 8 列置实心柱（上半段）阻断右移。目标先指 x=9（向右受阻于堆叠柱），
--     重规划到 x=1 成功：先向右走到被柱挡住的前一格，再逐格左移到 x=1 合法硬降。
-- ===========================================================================
do
  local calls = 0
  local obstacle = {}
  for r = 1, 10 do obstacle[#obstacle + 1] = { r, 8 } end
  local S = inspect({ label = 'stack column blocks lateral move', seed = 20261214, tier = 2, cap = 20, aiDelay = 2.0,
    obstacle = obstacle, collectPath = true, stopAtFirstAI = true, plan = function() calls = calls + 1
      if calls == 1 then return { x = 9, rot = 0 } end
      return { x = 1, rot = 0 }
    end })
  local ev = S.aiEv or {}
  ok(S.violations == 0, 'S4 stack-blocked lateral move per-tick invariants', S.violations .. ': ' .. table.concat(S.vmsgs, ' ; '))
  ok(calls == 2 and ev.plans == 2 and ev.replans == 1 and ev.plan == 'step', 'S4 blocked by stacked column triggers one replan to a reachable target',
    'calls=' .. calls .. ' plans=' .. tostring(ev.plans) .. ' replans=' .. tostring(ev.replans) .. ' plan=' .. tostring(ev.plan))
  local pstr, rightMost = {}, -99
  for _, a in ipairs(S.actions) do
    pstr[#pstr + 1] = a.label .. '@x' .. a.x .. ',y' .. a.y
    if a.x > rightMost then rightMost = a.x end
  end
  ok(rightMost == 5, 'S4 rightward movement stops before the obstacle column (x=5, never enters x=6+)', rightMost)
  ok(ev.x == 1 and ev.rot == 0 and ev.y == 19 and ev.dropped == 17 and ev.moves == 5 and ev.hard == true,
    'S4 replanned target x=1 reached by hard drop; 1 right + 4 left moves, 17 dropped from y=2 to flat T rest y=19',
    string.format('x=%s y=%s dropped=%s moves=%s', tostring(ev.x), tostring(ev.y), tostring(ev.dropped), tostring(ev.moves)))
  print('   [S4 path] ' .. table.concat(pstr, ' | ') .. ' | replan -> hardDrop x1 y19')
end

print(string.format('== arena_ai_steps: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
