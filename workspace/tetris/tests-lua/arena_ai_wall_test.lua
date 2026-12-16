-- v6.92 AI 墙钟生存回归（真实 core_arena 引擎 + 真实 dt=1/60，玩家盘保持空盘不干扰）。
-- v6.91→v6.92 修订前实测（旧启发式 + 0.65s 硬降）：seed 20261214 tier2 于 29.25s 顶死、仅 4 行/1508 分。
-- 修订后：BCTS 1-ply 放置评估 + NUM.aiPace 按档位/等级取节奏（tier2 首块 2.02s，Lv1–4 均 2.0s）。
-- v6.93：AI 思考期间也走自然重力（此前 AI 块悬停在出生行不动，玩家反馈「对手 AI 思考时方块不动」）。
--   落块节奏/决策/消行数不变；原由硬降包办的若干格改由重力下移，硬降只计剩余格 ⇒ 分数少约 800
--   （硬降分 2 分/格）。tier2 四个种子消行 34/32/34/34 完全一致，仅分数基线更新为 11538/10386/11440/12208。
-- v6.94：合作 AI 不再到点单帧瞬移到落点：思考期自然下落 → 逐步合法旋转/横移 → 对齐后合法硬降。
--   总耗时期望仍等于 NUM.aiPace（tier2 = 2.0s）；硬降从思考结束时的实际高度起算，距离较长故
--   分数比 v6.93 高（真实计分）。实测 tier2 四种子消行 34/32/34/34，分数 12076/10906/11972/12742；
--   tier3 种子 1..3 消行 59/56/58；tier1 种子 20261214/1 消行 21/19。所有 AI 锁定均为 ai+hard 合法硬降。
-- Run: E:/tools/lua53/lua53.exe tests-lua/arena_ai_wall_test.lua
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

-- 以真实引擎步进，记录 AI 盘（盘2）的顶死时刻、消行/分数/等级、首块时刻与平均落块间隔。
local function bench(seed, tier, cap)
  local spec = { pieces = P_MOD.new { shapes = CFG.SHAPES, cols = CFG.COLS }, boardModule = BM,
    rngModule = RNG, skill = SK, arenaBoard = AB, num = CFG.NUM, garbageColor = CFG.COL_GRAY,
    seed = seed, matchSeconds = cap, aiLevel = tier }
  local A = ARENA.new(spec)
  local okb, why = A:begin({ mode = 0, host = 1, players = { 1 }, matchSeconds = cap, seed = seed })
  assert(okb, why)
  local dt = 1 / 60; local t = 0; local stopAt = nil
  local gaps = {}; local lastAt = nil; local sentGarbage = 0; local maxH = 0; local gravLocks = 0
  local aiHardLocks, nonAiLocks = 0, 0
  local blank = {}; for r = 1, 20 do blank[r] = {}; for c = 1, 10 do blank[r][c] = 0 end end
  while t < cap do
    local stA = A._active
    if stA and not stA.result then A:setBoardCells(1, blank) end
    A:step(dt); t = t + dt
    local st = A._active
    for _, ev in ipairs(A:drainEvents()) do
      if ev.type == 'ai' then
        if lastAt then gaps[#gaps + 1] = t - lastAt end
        lastAt = t
      elseif ev.type == 'lock' and ev.board == 2 then
        if ev.ai and ev.hard then aiHardLocks = aiHardLocks + 1
        else
          nonAiLocks = nonAiLocks + 1
          gravLocks = gravLocks + 1   -- AI 盘出现非硬降锁/非 AI 自己落下的锁 = 被重力锁死（不应发生）
        end
      elseif ev.type == 'garbage' and ev.board == 1 and ev.kind == 'send' then
        sentGarbage = sentGarbage + (ev.n or 0)
      end
    end
    local b2 = st.boards[2]
    for r = 1, b2.rows do
      local any = false
      for c = 1, b2.cols do if b2.cells[r][c] ~= 0 then any = true break end end
      if any then local h = b2.rows - r + 1; if h > maxH then maxH = h end break end
    end
    if st.result then stopAt = t; break end
  end
  local snap = A:snapshot(); local g2 = snap.groups[2]
  local reason = snap.result and snap.result.reason or 'time'
  local topoutAt = (reason ~= 'time') and stopAt or nil
  local gb = 0; for i = 1, #gaps do gb = gb + gaps[i] end
  local avgGap = (#gaps > 0) and (gb / #gaps) or 0
  local res = { topout = topoutAt, endReason = reason, lines = g2.lines, score = g2.score, level = g2.level, pieces = #gaps + 1,
    avgGap = avgGap, garbageSent = sentGarbage, maxH = maxH, gravLocks = gravLocks, result = snap.result,
    aiHardLocks = aiHardLocks, nonAiLocks = nonAiLocks }
  A:finish()
  return res
end

-- 首块延迟单独探针（真实引擎，tier2）：必须在 2.0s 左右而非旧 0.65s。
local function firstDelay(seed, tier)
  local spec = { pieces = P_MOD.new { shapes = CFG.SHAPES, cols = CFG.COLS }, boardModule = BM,
    rngModule = RNG, skill = SK, arenaBoard = AB, num = CFG.NUM, garbageColor = CFG.COL_GRAY,
    seed = seed, matchSeconds = 30, aiLevel = tier }
  local A = ARENA.new(spec)
  assert(A:begin({ mode = 0, host = 1, players = { 1 }, matchSeconds = 30, seed = seed }))
  local dt = 1 / 60; local t = 0
  while t < 10 do
    A:step(dt); t = t + dt
    for _, ev in ipairs(A:drainEvents()) do
      if ev.type == 'ai' then A:finish(); return t, ev end
    end
  end
  A:finish()
  return nil
end

-- ===== tier2（默认档）：4 个固定种子在 180s 时限内全部存活且稳定消行 =====
-- 覆盖 x<=0 的候选后，四个种子的消行分别由 33/30/32/32 提高至 34/32/34/34。
-- v6.94 确定性基线（真实 60Hz；逐步动作 + 对齐后合法硬降，消行数与 v6.93 相同）。
local tier2 = { { 20261214, 34, 12076 }, { 1, 32, 10906 }, { 2, 34, 11972 }, { 3, 34, 12742 } }
for _, row in ipairs(tier2) do
  local seed, expLines, expScore = row[1], row[2], row[3]
  local r = bench(seed, 2, 180)
  local tag = 'tier2 seed=' .. seed
  ok(r.topout == nil, tag .. ' survives full 180s (no topout)', r.result and r.result.reason or 'ok')
  ok(r.lines >= 25, tag .. ' clears >=25 lines', r.lines)
  ok(r.score >= 10000, tag .. ' scores >=10000', r.score)
  ok(math.abs(r.avgGap - 2.0) <= 0.06, tag .. ' average drop gap ~2.00s (real dt, pace retained)', string.format('%.3f', r.avgGap))
  ok(math.abs(r.score - expScore) <= 1 and r.lines == expLines, tag .. ' deterministic v6.94 baseline', r.lines .. '/' .. r.score)
  ok(r.gravLocks == 0 and r.aiHardLocks == r.pieces,
    tag .. ' every AI lock is its own legal hard drop (no gravity lock)', r.gravLocks .. '/' .. r.aiHardLocks .. '/' .. r.pieces)
  print(string.format('   [AI read] %s: %s at=%.2f lines=%d score=%d level=%d maxH=%d pieces=%d avgGap=%.3fs garbageSent=%d hardAILocks=%d',
    tag, r.topout and ('topout@' .. string.format('%.2f', r.topout)) or 'TIME', r.topout or 180, r.lines, r.score, r.level, r.maxH, r.pieces, r.avgGap, r.garbageSent, r.aiHardLocks))
end

-- ===== tier3（高难档）：另测 3 个种子，消行更多 =====
for _, seed in ipairs({ 1, 2, 3 }) do
  local r = bench(seed, 3, 180)
  local tag = 'tier3 seed=' .. seed
  ok(r.topout == nil, tag .. ' survives full 180s', r.result and r.result.reason or 'ok')
  ok(r.lines >= 40, tag .. ' clears >=40 lines', r.lines)
  ok(r.avgGap <= 1.4, tag .. ' faster pace than tier2', string.format('%.3f', r.avgGap))
  ok(r.gravLocks == 0 and r.aiHardLocks == r.pieces, tag .. ' AI never gravity-locked in 180s; all locks legal AI hard drops', r.gravLocks)
  print(string.format('   [AI read] %s: %s at=%.2f lines=%d score=%d level=%d maxH=%d avgGap=%.2fs', tag,
    r.topout and ('topout@' .. string.format('%.2f', r.topout)) or 'TIME', r.topout or 180, r.lines, r.score, r.level, r.maxH, r.avgGap))
end

-- ===== tier1（休闲档）：更慢但同样必须完整存活、节奏仍按 NUM.aiPace =====
for _, row in ipairs({ { 20261214, 21, 5880 }, { 1, 19, 5078 } }) do
  local seed, expLines, expScore = row[1], row[2], row[3]
  local r = bench(seed, 1, 180)
  local tag = 'tier1 seed=' .. seed
  ok(r.topout == nil, tag .. ' survives full 180s', r.result and r.result.reason or 'ok')
  ok(r.lines == expLines and math.abs(r.score - expScore) <= 1, tag .. ' deterministic v6.94 baseline', r.lines .. '/' .. r.score)
  ok(math.abs(r.avgGap - 2.8) <= 0.06, tag .. ' average drop gap ~2.80s (easy pace retained)', string.format('%.3f', r.avgGap))
  ok(r.gravLocks == 0 and r.aiHardLocks == r.pieces, tag .. ' all locks legal AI hard drops', r.gravLocks)
  print(string.format('   [AI read] %s: %s at=%.2f lines=%d score=%d level=%d maxH=%d pieces=%d avgGap=%.3fs garbageSent=%d',
    tag, r.topout and ('topout@' .. string.format('%.2f', r.topout)) or 'TIME', r.topout or 180, r.lines, r.score, r.level, r.maxH, r.pieces, r.avgGap, r.garbageSent))
end

-- ===== 节奏真源：tier2 首块 2.0s 左右（旧 0.65s 硬降的回归钉）=====
local t1, ev1 = firstDelay(20261214, 2)
ok(t1 ~= nil and t1 >= 1.9 and t1 <= 2.1, 'tier2 first AI lock at ~2.02s (not old 0.65s)', t1)
print(string.format('   [AI read] tier2 first AI event: t=%s piece=%s x=%s rot=%s', tostring(t1), tostring(ev1 and ev1.name), tostring(ev1 and ev1.x), tostring(ev1 and ev1.rot)))

print(string.format('== arena_ai_wall: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
