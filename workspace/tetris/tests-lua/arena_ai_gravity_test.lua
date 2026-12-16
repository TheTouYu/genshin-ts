--[[==========================================================================
 tests-lua/arena_ai_gravity_test.lua —— 联机合作「对手 AI 思考时方块不动」（v6.93 回归）
 ----------------------------------------------------------------------------
 真实 core_arena 引擎 + 真实 dt=1/60，coop（mode=0, host=1, players={1}）默认内置 AI。
 症状（修复前）：tickGravity 首轮条件带 `not g.isAI` ⇒ AI 块出生后悬停在 y=1，
 思考计时（tier2 ≈2.0s、tier3 ≈1.3s）内一动不动，直到到点硬降才瞬移到底 ——
 玩家体感「对手 AI 思考时方块不动」。
 修订（v6.93）：AI 块也走自然重力（思考期逐格下落）；AI 不参与下方锁定延迟
 （不会在堆高时被重力锁在出生列）。
 v6.94：思考期只占前 45%（tier2 首块 ≈0.9s），随后进入行动期——重力暂停、按可见间隔
 逐步合法旋转/横移，对齐后再合法硬降。首块思考期自然下落 1 格（y 1→2），其余 17 格
 由最后的合法硬降完成并计 17×2 分；行动期不再自然下落（y 恒为 2）。
 判据：exit 0。修复前本文件应红在「思考期 y 下落」与首块落点读数上。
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
  if cond then pass = pass + 1
  else fail = fail + 1; print('FAIL ' .. label .. (detail ~= nil and (' :: ' .. tostring(detail)) or '')) end
end

local function newArena(seed, cap, aiDelay)
  local spec = { pieces = P_MOD.new { shapes = CFG.SHAPES, cols = CFG.COLS }, boardModule = BM,
    rngModule = RNG, skill = SK, arenaBoard = AB, num = CFG.NUM, garbageColor = CFG.COL_GRAY,
    seed = seed, matchSeconds = cap, aiLevel = 2 }
  if aiDelay ~= nil then spec.aiDelay = aiDelay end
  local A = ARENA.new(spec)
  local match = { mode = 0, host = 1, players = { 1 }, matchSeconds = cap, seed = seed }
  if aiDelay ~= nil then match.aiDelay = aiDelay end
  local okb, why = A:begin(match)
  assert(okb, why)
  return A
end

local function aiPiece(A)
  local st = A._active
  if not st then return nil end
  local b = st.boards[2]
  if not b or not b.groupIds then return nil end
  local gid = b.groupIds[1]
  local g = gid and st.groups[gid] or nil
  return g and g.piece, g
end

-- ===========================================================================
-- 一、tier2 默认档：AI 首块在思考期内逐格下落；到点仍按原节奏硬降，落点不变
-- ===========================================================================
do
  local A = newArena(20261214, 60, nil)
  local dt = 1 / 60
  local t, tFirstAI, evFirst = 0, nil, nil
  local ys, yAt = {}, {}
  local sawLockBeforeAI, gravityLocks, aiCount, aiHardLocks = 0, 0, 0, 0
  local firstPieceName = nil
  while t < 30 do
    A:step(dt); t = t + dt
    -- 先消费本帧事件：首块 'ai' 事件后引擎已换成下一块，不能再把下一块的 y=1 记进首块
    for _, ev in ipairs(A:drainEvents()) do
      if ev.type == 'ai' and ev.board == 2 then
        aiCount = aiCount + 1
        if not tFirstAI then tFirstAI, evFirst = t, ev end
      elseif ev.type == 'lock' and ev.board == 2 then
        if not tFirstAI then sawLockBeforeAI = sawLockBeforeAI + 1 end
        if ev.ai and ev.hard then aiHardLocks = aiHardLocks + 1
        else gravityLocks = gravityLocks + 1 end
      end
    end
    local p = aiPiece(A)
    if p and not tFirstAI then
      if not firstPieceName then firstPieceName = p.name end
      local last = ys[#ys]
      if last ~= p.y then ys[#ys + 1] = p.y end
      for _, mark in ipairs({ 0.5, 1.0, 1.5 }) do
        if not yAt[mark] and t >= mark then yAt[mark] = p.y end
      end
    end
    if tFirstAI and aiCount >= 10 then break end
  end
  ok(firstPieceName == 'T', 'tier2: 首块名为 T（seed 20261214 确定）', firstPieceName)
  ok(#ys >= 2, 'tier2: 思考/行动期观察到的 y 取值 >= 2 个（首块至少自然下落 1 格，不是悬停）', table.concat(ys, ','))
  ok(ys[1] == 1, 'tier2: 出生 y=1', ys[1])
  ok(yAt[1.0] ~= nil and yAt[1.0] == 2, 'tier2: t≈1.0s 思考末/行动初已自然落到 y=2（v6.93 自然重力保留）', yAt[1.0])
  ok(yAt[1.5] ~= nil and yAt[1.5] == 2, 'tier2: t≈1.5s 行动期移动时不叠加下落（y 保持 2）', yAt[1.5])
  ok(ys[#ys] == 2, 'tier2: 首块到锁定前只经自然重力下落 1 格（0.5s/格，0.9s 思考期）', table.concat(ys, '→'))
  ok(sawLockBeforeAI == 0, 'tier2: 第一个 AI 计划执行前没有锁定', sawLockBeforeAI)
  ok(tFirstAI ~= nil and tFirstAI >= 1.9 and tFirstAI <= 2.1, 'tier2: 首块仍按 ~2.02s 节奏决策', tFirstAI)
  ok(evFirst ~= nil and evFirst.name == 'T' and evFirst.x == 1 and evFirst.rot == 0,
    'tier2: 首块落点/朝向不变（T x=1 rot=0）', evFirst and (evFirst.name .. ' x=' .. tostring(evFirst.x) .. ' rot=' .. tostring(evFirst.rot)))
  ok(evFirst ~= nil and evFirst.dropped == 17, 'tier2: 首块合法硬降 17 格（18 格中有 1 格由思考期自然重力完成）',
    evFirst and evFirst.dropped)
  ok(evFirst ~= nil and evFirst.hard == true and evFirst.moves == 3 and evFirst.rotations == 0,
    'tier2: 首块 T 以 3 次逐格横移 + 合法硬降完成（x=4→1）',
    evFirst and (tostring(evFirst.moves) .. ' moves / ' .. tostring(evFirst.rotations) .. ' rots / hard=' .. tostring(evFirst.hard)))
  ok(gravityLocks == 0 and aiHardLocks == aiCount, 'tier2: 30s 内 AI 从未被重力锁定；每次锁定都是 AI 自己的合法硬降', gravityLocks .. '/' .. aiHardLocks .. '/' .. aiCount)
  ok(aiCount >= 10, 'tier2: 30s 内 AI 正常决策 >=10 次', aiCount)
  print(string.format('[ai gravity] tier2 first=%s firstAI=%.2fs x=%s rot=%s dropped=%s yPath=%s aiPlans=%d aiHardLocks=%d gravityLocks=%d moves=%s rots=%s interval=%.3fs',
    tostring(evFirst and evFirst.name), tFirstAI or -1, tostring(evFirst and evFirst.x), tostring(evFirst and evFirst.rot),
    tostring(evFirst and evFirst.dropped), table.concat(ys, '..'), aiCount, aiHardLocks, gravityLocks,
    tostring(evFirst and evFirst.moves), tostring(evFirst and evFirst.rotations), (evFirst and evFirst.interval) or -1))
  A:finish()
end

-- ===========================================================================
-- 二、思考被冻结（显式 aiDelay=999）：AI 块仍受重力落到堆上，但不被重力锁定、
--     也不提前执行计划（保留「显式 aiDelay 优先」与测试冻结语义）。
-- ===========================================================================
do
  local A = newArena(20261214, 30, 999)
  local dt = 1 / 60
  local t, y10, y12 = 0, nil, nil
  local locks, aiEvents, ys = 0, 0, {}
  local lockedCells = 0
  while t < 12 do
    A:step(dt); t = t + dt
    local p = aiPiece(A)
    if p then
      local last = ys[#ys]
      if last ~= p.y then ys[#ys + 1] = p.y end
      if not y10 and t >= 10 then y10 = p.y end
    end
    if not y12 and t >= 12 then y12 = p.y end
    for _, ev in ipairs(A:drainEvents()) do
      if ev.type == 'ai' and ev.board == 2 then aiEvents = aiEvents + 1 end
      if ev.type == 'lock' and ev.board == 2 then locks = locks + 1 end
    end
  end
  local st = A._active
  local b = st.boards[2]
  for r = 1, b.rows do for c = 1, b.cols do if b.cells[r][c] ~= 0 then lockedCells = lockedCells + 1 end end end
  ok(aiEvents == 0, 'frozen: aiDelay=999 时 12s 内不执行 AI 计划', aiEvents)
  ok(locks == 0, 'frozen: AI 块静止在堆上也不被重力锁（AI 不参与锁定延迟）', locks)
  ok(lockedCells == 0, 'frozen: AI 盘面没有落下锁定的格', lockedCells)
  ok(#ys >= 4, 'frozen: 冻结思考期间方块仍逐格下落', table.concat(ys, ','))
  ok(y12 ~= nil and y10 ~= nil and y12 == y10 and y12 > 10, 'frozen: 约 10s 后已落到堆上静止（y10==y12>10）',
    tostring(y10) .. '→' .. tostring(y12))
  print(string.format('[ai gravity] frozen aiDelay=999: yPath=1..%s y10=%s y12=%s locks=%d aiEvents=%d boardCells=%d',
    tostring(ys[#ys]), tostring(y10), tostring(y12), locks, aiEvents, lockedCells))
  A:finish()
end

print(string.format('== arena_ai_gravity_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
