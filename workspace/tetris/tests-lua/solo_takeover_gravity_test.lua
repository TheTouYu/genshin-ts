--[[==========================================================================
 tests-lua/solo_takeover_gravity_test.lua —— 单人小草神 Q 代打「思考阶段」自然下落（v6.93 回归）
 ----------------------------------------------------------------------------
 真实链路：engine_shim 加载当前 lua/main.lua + lua/tetris/*.lua，从按键进单人 casual 局，
 把纳西妲练度置 Lv5（TIER_BY_LV[5]=4 → FN.aiLevelIdxOfTier(4)=3 → hard 档、逐帧 refineSearch 分片），
 按 Q 施放纳西妲触发真实 AI 代打接管（SEATS[1].tk.state='ai'，持续约 20.66s）。
 症状（修复前）：代打盘走 skipTick（不跑 tickInstance），而唯一的自然重力只在 tickInstance 里
  ⇒ AI 思考阶段（首帧 1-ply、分片精化、hold 检查、buildQueue 之后的 g.AI.wait 等待段）整块悬在
  spawn 位不动，只在 acting 的 soft 软降里下移。
 修复（lua/main.lua OnUpdate）：跳过 tickInstance 的接帧若 AI 处于 'thinking'，补推同一
  core_state.tickGravity（同一 NUM.SPEED 节奏/acc/tickCount，不重复锁定）；进入 acting/dropping 即停。
 本用例只验单人 hard 真实接管长窗（≥20s、多块、多消行）的读数：
   ① 思考期确实逐格下落，且既发生在 refineSearch 分片帧（search.done==false、queue==nil），
      也发生在等待段（search.done==true）；
   ② 同一块相邻的思考期下落间隔恒为 84 帧（Lv1 重力 1.4s，证明没有第二套重力/重复推进）；
   ③ acting 阶段只做 soft 软降，没有额外重力；没有在 thinking 期间推锁定延迟（ld.t 始终 <0）；
   ④ 接管走完整段后正常交还 play，无脚本错误，消行计数与 clear 日志一致。
 注意：首次「满充能引导」浮层打开即全局暂停（CHGV.open），代打中第三次消行充满 40 点时可能弹出；
 那是 UI 引导，不是代打卡死。本用例在施放前预置 CHGV.done[1]=true（该席位已看过引导），并断言
 接管期间没有 guide charge on 日志，保证测到的是连续代打而不是暂停。
   ⑤ 直接包一层 core.tickGravity 观测：除接管生效首帧（i==1 未 step）外只在 thinking 帧被调用且
      tickCount 随之 +1，acting/dropping 帧调用次数为 0（墙踢/软降不是重力）；thinking 期 y +1
      均落在这些调用内，其中换块首帧（新块出生同帧被重力推一格）逐块追踪看不到，单列 spawnFrameFalls。
 判据：exit 0。修复前（git HEAD 版 main.lua）应红在「思考期无下落」等断言。
 跑法：lua53 tests-lua/solo_takeover_gravity_test.lua
       修复前对照：把 HEAD 的 main.lua 放进目录后 TETRIS_ROOT=<该目录> lua53 tests-lua/solo_takeover_gravity_test.lua
=========================================================================]]
local ROOT = os.getenv('TETRIS_ROOT') or '.'
local json = assert(loadfile('tests-lua/json.lua'))('module')
local f = assert(io.open('tetris.save.json', 'r'))
local save = json.decode(f:read('*a'))
f:close()
local shim = dofile('tests-lua/engine_shim.lua')
local e = shim.new { save = save, project_root = ROOT, source_mode = 'repo' }
assert(not e:load_main())

local pass, fail = 0, 0
local function ok(cond, name, detail)
  if cond then pass = pass + 1
  else fail = fail + 1; print('FAIL ' .. name .. (detail ~= nil and (' :: ' .. tostring(detail)) or '')) end
end
local function up(fn, name)
  local i = 1
  while true do
    local n, v = debug.getupvalue(fn, i)
    if not n then return nil end
    if n == name then return v end
    i = i + 1
  end
end
local FN = up(e.env.OnUpdate, 'FN')
local G = up(e.env.OnUpdate, 'G')
local SEATS = e.env.SEATS
local SK = e.env.SK
local CHGV = e.env.CHGV
assert(CHGV and CHGV.done, 'CHGV missing on env')

-- 进入单人 casual 局（与 tests-lua/solo_takeover_clear_test.lua 相同按键路径）
local function step(n) for _ = 1, n do e:step(1 / 60) end end
local function key(name)
  e:key('Keyboard' .. name .. 'Down'); step(1)
  e:key('Keyboard' .. name .. 'Up'); step(1)
end
step(100)
-- Direct play: enter, rotate the first I, align with the gap, lock.
for _,k in ipairs{41,36,39,41} do key('CraftspersonKey'..k) end
step(54)
assert(FN.session.page()=='direct.soloPlay',FN.session.page())
key('CraftspersonKey27'); key('CraftspersonKey27') -- two 30-point grants reach 40
step(10)

-- 真实 hard 档接管：纳西妲 Lv5 → tier 4 → lvIdx 3；预置满充能引导已看过（防 UI 暂停混入）
SK.lv.nahida = 5
CHGV.done[1] = true
local tk = SEATS[1].tk
local g1 = G[1]
-- 从下一次重力还有三帧的时刻接管，覆盖搜索期间自然下落。
local period=dofile('lua/tetris/config.lua').NUM.TACTIC.SPEED[1]
assert(period==84)
-- 在真实对局中先连续推进两个完整周期，接管后单块的思考通常短于 84 帧。
local initial=g1.piece
local startY=initial.y
g1.tickCount,g1.acc=0,0
for t=1,period*2 do
  step(1)
  assert(g1.piece==initial and initial.y==startY+t//period,'early or missed drop at '..t)
end
g1.tickCount=period-3
local logIdx = #e.log_texts

-- 按 Q（CraftspersonKey12）施放：KeyDown 后首帧生效，第二帧抬键
e:key('KeyboardCraftspersonKey12Down')
local dt = 1 / 60
local frames = 0
local scanned = logIdx
local started, endedAt
local stats = {
  aiFrames = 0, entryFrames=0, thinkingFrames = 0, sliceFrames = 0, waitFrames = 0,
  actingFrames = 0, droppingFrames = 0,
  sliceFalls = 0, waitFalls = 0, preFalls = 0, actingFalls = 0, droppingFalls = 0,
  ldNonNegThinking = 0, locks = 0, softLogs = 0, paceSoft = 0, softActions = 0, clearEvents = 0, clearedLines = 0,
  chargeGuideDuringAI = 0, endLogs = 0, skillAiStart = nil,
  gCallsSlice = 0, gCallsWait = 0, gCallsActing = 0, gCallsDropping = 0, gCallsOther = 0,
  gTicksSlice = 0, gTicksWait = 0, gTicksActing = 0, gTicksDropping = 0, gTicksOther = 0,
  gYFallsSlice = 0, gYFallsWait = 0, gYFallsActing = 0, gYFallsDropping = 0, gYFallsOther = 0,
  spawnGravityFalls = 0,
}
-- 直接观测重力源 core_state.tickGravity：记录每次调用的 tickCount 增量与 y 变化（测试内包一层，不改生产代码）
local coreMod = g1.core
assert(type(coreMod) == 'table' and type(coreMod.tickGravity) == 'function', 'g1.core.tickGravity missing')
-- 草球补行也会压实棋盘，并同步下移悬空的方块。逐帧独立计数，防止它掩盖真实重力。
local fight = g1.elementFight
local tickBattle = fight.tick
local shifted, frozen, seedLines, shifts, violations, emptyClears = 0, 0, 0, 0, 0, 0
fight.tick = function(dt, fx, ...)
  local p, y, wait, old = g1.piece, g1.piece and g1.piece.y, fight.state.stop, g1.lines
  local out = tickBattle(dt, fx, ...)
  if wait > 0 then frozen = frozen + 1 end
  local lines = g1.lines-old
  shifted = p and p == g1.piece and p.y-y or 0
  if shifted < 0 or shifted > lines or (wait > 0 and lines ~= 0) then violations=violations+1 end
  if not p then emptyClears=emptyClears+lines end
  seedLines, shifts = seedLines+lines, shifts+shifted
  return out
end
local origTickGravity = coreMod.tickGravity
local callLog, callStart = {}, 0
local expectedFalls,waitingSamples=0,{}
coreMod.tickGravity = function(s, d2, ...)
  local rec = { tickBefore = tonumber(s.tickCount) or 0, yBefore = s.piece and s.piece.y }
  local res = origTickGravity(s, d2, ...)
  rec.tickAfter = tonumber(s.tickCount) or 0
  rec.yAfter = s.piece and s.piece.y
  if rec.yBefore and rec.yAfter and s.level==1 then
    local drops=rec.tickAfter//period-rec.tickBefore//period
    assert(rec.yAfter-rec.yBefore==drops,'each real frame follows the Lv1 period')
    expectedFalls=expectedFalls+drops
    waitingSamples[s.piece]=(waitingSamples[s.piece] or 0)+1
  end
  callLog[#callLog + 1] = rec
  return res
end
local pieces = {}
local cur, curRef = nil, nil
local seenTier = nil
local MAX_FRAMES = math.floor((tonumber(arg and arg[1]) or 23) / dt)
for i = 1, MAX_FRAMES do
  if i > 1 then e:step(dt) end
  if i == 2 then e:key('KeyboardCraftspersonKey12Up') end
  frames = i
  local A = g1.AI or {}
  local p = g1.piece
  local phase = A.phase
  local S = A.search
  if tk.state == 'ai' then
    stats.aiFrames = stats.aiFrames + 1
    if started == nil then started = i end
    local tv = tonumber(tk.skillTier); if tv and (seenTier == nil or tv > seenTier) then seenTier = tv end
    local wasNewPiece = false
    if not p then stats.entryFrames=stats.entryFrames+1;assert(g1.entry and g1.entry>0) end
    if p ~= curRef then
      wasNewPiece = true
      curRef = p
      cur = { name = p and p.name or '?', ref = p, y0 = p and p.y, yPath = {}, thinkFallFrames = {},
        thinkFallKinds = {}, softFalls = 0, otherFalls = 0 }
      pieces[#pieces + 1] = cur
    end
    if p and cur and cur.ref == p then
      local last = cur.yPath[#cur.yPath]
      if last ~= nil and p.y ~= last then
        local dy = p.y - last - shifted
        cur.yPath[#cur.yPath + 1] = p.y
        if dy > 0 then
          if phase == 'thinking' then
            local kind = 'pre'
            if S and S.done == false then kind = 'slice'
            elseif S and S.done == true then kind = 'wait' end
            cur.thinkFallFrames[#cur.thinkFallFrames + 1] = i
            cur.thinkFallKinds[#cur.thinkFallKinds + 1] = kind .. ':dy=' .. tostring(dy)
            if kind == 'slice' then stats.sliceFalls = stats.sliceFalls + 1
            elseif kind == 'wait' then stats.waitFalls = stats.waitFalls + 1
            else stats.preFalls = stats.preFalls + 1 end
          elseif phase == 'acting' then
            stats.actingFalls = stats.actingFalls + 1
            cur.softFalls = cur.softFalls + 1
          elseif phase == 'dropping' then
            stats.droppingFalls = stats.droppingFalls + 1
            cur.otherFalls = cur.otherFalls + 1
          else
            cur.otherFalls = cur.otherFalls + 1
          end
        end
      elseif last == nil then
        local y = p.y
        cur.y0 = y
        cur.yPath[1] = y
      end
    end
    -- 本帧 core.tickGravity 调用读数（只统计 AI 接管帧）
    for ci = callStart + 1, #callLog do
      local rec = callLog[ci]
      local td = rec.tickAfter - rec.tickBefore
      local yf = (rec.yBefore ~= nil and rec.yAfter ~= nil and rec.yAfter > rec.yBefore) and 1 or 0
      if yf == 1 and wasNewPiece and phase == 'thinking' then stats.spawnGravityFalls = stats.spawnGravityFalls + 1 end
      if phase == 'thinking' then
        if S and S.done == false then
          stats.gCallsSlice = stats.gCallsSlice + 1; stats.gTicksSlice = stats.gTicksSlice + td; stats.gYFallsSlice = stats.gYFallsSlice + yf
        elseif S and S.done == true then
          stats.gCallsWait = stats.gCallsWait + 1; stats.gTicksWait = stats.gTicksWait + td; stats.gYFallsWait = stats.gYFallsWait + yf
        else
          stats.gCallsOther = stats.gCallsOther + 1; stats.gTicksOther = stats.gTicksOther + td; stats.gYFallsOther = stats.gYFallsOther + yf
        end
      elseif phase == 'acting' then
        stats.gCallsActing = stats.gCallsActing + 1; stats.gTicksActing = stats.gTicksActing + td; stats.gYFallsActing = stats.gYFallsActing + yf
      elseif phase == 'dropping' then
        stats.gCallsDropping = stats.gCallsDropping + 1; stats.gTicksDropping = stats.gTicksDropping + td; stats.gYFallsDropping = stats.gYFallsDropping + yf
      else
        stats.gCallsOther = stats.gCallsOther + 1; stats.gTicksOther = stats.gTicksOther + td; stats.gYFallsOther = stats.gYFallsOther + yf
      end
    end
    callStart = #callLog
    if not p then
      assert(g1.entry)
    elseif phase == 'thinking' then
      stats.thinkingFrames = stats.thinkingFrames + 1
      if S and S.done == false then stats.sliceFrames = stats.sliceFrames + 1
      elseif S and S.done == true then stats.waitFrames = stats.waitFrames + 1 end
      if (g1.ld and g1.ld.t or -1) >= 0 then stats.ldNonNegThinking = stats.ldNonNegThinking + 1 end
    elseif phase == 'acting' then
      stats.actingFrames = stats.actingFrames + 1
    elseif phase == 'dropping' then
      stats.droppingFrames = stats.droppingFrames + 1
    end
  elseif started and not endedAt then
    endedAt = i
  end
  for li = scanned + 1, #e.log_texts do
    local s = tostring(e.log_texts[li]):gsub('%s+', ' ')
    if s:find('lock ', 1, true) then stats.locks = stats.locks + 1 end
    if s:find('demo act soft', 1, true) then stats.softLogs = stats.softLogs + 1 end
    local ps = s:match('demo pace .* soft=(%d+)')
    if ps then
      stats.paceSoft = stats.paceSoft + tonumber(ps)
      if tonumber(ps)>0 then stats.softActions = stats.softActions + 1 end
    end
    -- 只认真正落块消行的 'clear n='（带 score=）；talent nahida-seed clear 是另一条天赋日志，不混入
    local n = s:match('clear n=(%d+) score=')
    if n then stats.clearEvents = stats.clearEvents + 1; stats.clearedLines = stats.clearedLines + tonumber(n) end
    if s:find('guide charge on seat=1', 1, true) then stats.chargeGuideDuringAI = stats.chargeGuideDuringAI + 1 end
    if s:find('skill ai start', 1, true) and stats.skillAiStart == nil then stats.skillAiStart = s end
    if s:find('skill ai end role=nahida', 1, true) then stats.endLogs = stats.endLogs + 1 end
  end
  scanned = #e.log_texts
  if endedAt and i >= endedAt + 3 then break end
end

-- ---- 前置：确实走的是真实 hard 档 AI 代打接管（非短空窗、非其他模式） ----
ok(started ~= nil and stats.aiFrames >= 1200, 'setup: 真实 AI 代打持续 >= 20s（1200 帧）',
  'aiFrames=' .. tostring(stats.aiFrames) .. ' started=' .. tostring(started) .. ' endedAt=' .. tostring(endedAt))
ok(stats.skillAiStart ~= nil and stats.skillAiStart:find('tier=4 lvidx=3', 1, true) ~= nil,
  'setup: 技能日志为 tier=4 lvidx=3（hard）', tostring(stats.skillAiStart))
ok(stats.skillAiStart ~= nil and stats.skillAiStart:find('dur=20.66', 1, true) ~= nil,
  'setup: 接管时长 20.66s', tostring(stats.skillAiStart))
ok(stats.chargeGuideDuringAI == 0, 'setup: 接管期间未弹满充能引导浮层（无 UI 暂停干扰）', stats.chargeGuideDuringAI)
-- tk.skillTier 存的是 lvIdx（日志 tier=4 lvidx=3）：Lv5 纳西妲对应 hard lvIdx=3
ok(seenTier == 3, 'setup: 接管期间档位 tk.skillTier=3（hard 的 lvIdx；日志 tier=4 lvidx=3）', tostring(seenTier))

-- ---- 事实 1：思考阶段（含分片帧与等待段）确实逐格下落 ----
ok(stats.sliceFrames >= 30, 'thinking: 观测到足够多的 refineSearch 分片帧（search.done==false）', stats.sliceFrames)
ok(stats.waitFrames >= 500, 'thinking: 观测到足够长的等待段（search.done==true）', stats.waitFrames)
ok(stats.sliceFalls >= 1, 'thinking: 至少一次下落发生在 refineSearch 搜索分片帧（queue 尚未建立）', stats.sliceFalls)
local across=0
for _,n in pairs(waitingSamples) do if n>=50 then across=across+1 end end
ok(across>=7,'thinking: 至少七个活动块覆盖 50 帧以上思考，逐拍按新周期核对',across)
local thinkFalls = stats.sliceFalls + stats.waitFalls + stats.preFalls
ok(thinkFalls==expectedFalls and thinkFalls>0,'thinking: 思考期实际落格数与跨越重力周期数一致',thinkFalls)
ok(stats.preFalls == 0, 'thinking: 搜索对象建立前的帧不产生下落（无第二套重力提前推进）', stats.preFalls)

local thinkPieces, singleRowViolations, gapCount, gapBad, gapMin, gapMax = 0, 0, 0, 0, nil, nil
local totalThinkFalls = 0
local samples = {}
for _, c in ipairs(pieces) do
  local n = #c.thinkFallFrames
  if n > 0 then
    thinkPieces = thinkPieces + 1
    totalThinkFalls = totalThinkFalls + n
    if #samples < 3 then
      local fr = {}
      for k = 1, n do fr[k] = c.thinkFallFrames[k] .. '(' .. c.thinkFallKinds[k] .. ')' end
      samples[#samples + 1] = c.name .. ':f' .. table.concat(fr, ',f')
    end
    for k = 1, n do
      local kind = c.thinkFallKinds[k]
      if not kind:find('dy=1', 1, true) then singleRowViolations = singleRowViolations + 1 end
      if k > 1 then
        local gap = c.thinkFallFrames[k] - c.thinkFallFrames[k - 1]
        gapCount = gapCount + 1
        if gap ~= period then gapBad = gapBad + 1 end
        if gapMin == nil or gap < gapMin then gapMin = gap end
        if gapMax == nil or gap > gapMax then gapMax = gap end
      end
    end
  end
end
ok(thinkPieces>=1 and thinkPieces<=expectedFalls,'thinking: 落下的块数不超过实际周期数',thinkPieces)
ok(totalThinkFalls == thinkFalls, 'track: 逐块下落累计与全局统计一致', totalThinkFalls .. ' vs ' .. thinkFalls)
ok(singleRowViolations == 0, 'thinking: 每次自然下落只降 1 格（非硬降/多步）', singleRowViolations)
ok(gapBad==0 and (gapCount==0 or (gapMin==period and gapMax==period)),
  'thinking: 同块相邻下落间隔恒为 84 帧=1.4s（Lv1 重力周期，无重复重力）',
  string.format('gaps=%d bad=%d min=%s max=%s', gapCount, gapBad, tostring(gapMin), tostring(gapMax)))

-- ---- 事实 1b：直接以 core.tickGravity 调用 + tickCount 增量为证（不单凭 y；墙踢/软降另计） ----
local gCallsThink = stats.gCallsSlice + stats.gCallsWait + stats.gCallsOther
local gTicksThink = stats.gTicksSlice + stats.gTicksWait + stats.gTicksOther
local gYFallsThink = stats.gYFallsSlice + stats.gYFallsWait + stats.gYFallsOther
-- 接管生效首帧（Q 生效/切态发生在该帧模拟之后）尚未进入 takeover 分支，其后每个 thinking 帧恰好一次
ok(frozen == 39 and seedLines == 3 and shifts>0 and emptyClears>0 and shifts+emptyClears==3 and violations == 0,
  'burst: 39 帧时停，草球补足 3 行且空档与活动块受压实行数之和一致', frozen..'/'..seedLines..'/'..shifts..'/'..violations)
ok(gCallsThink == stats.thinkingFrames - 1 - frozen and gTicksThink == gCallsThink,
  'gravity: 除静止的首帧和时停外每个 thinking 帧恰好调用一次 core.tickGravity（每次 tickCount+1，无漏帧无重复）',
  gCallsThink .. ' calls vs ' .. stats.thinkingFrames .. ' thinkingFrames')
ok(stats.gCallsSlice >= 1 and stats.gTicksSlice >= 1 and stats.gYFallsSlice >= 1,
  'gravity: 搜索分片帧内 tickGravity 被调用、tickCount 增长且产生实际下落',
  string.format('calls=%d ticks=%d yFalls=%d', stats.gCallsSlice, stats.gTicksSlice, stats.gYFallsSlice))
ok(stats.gCallsWait>=500 and stats.gYFallsWait==stats.waitFalls,
  'gravity: 等待阶段持续推进，实际单步重力与等待期间观测下落吻合',
  string.format('calls=%d ticks=%d yFalls=%d', stats.gCallsWait, stats.gTicksWait, stats.gYFallsWait))
ok(math.abs(gTicksThink - (stats.thinkingFrames-frozen)) <= 2,
  'gravity: 思考期 tickCount 总增量 == 未时停的 thinking 帧数（STEP=1/60、dt=1/60，容浮点 ±2）',
  gTicksThink .. ' ticks vs ' .. stats.thinkingFrames .. ' frames')
ok(gYFallsThink == thinkFalls + stats.spawnGravityFalls,
  'gravity: 思考期 y 上升 = 逐块记录的下落 + 新块出生当帧就被重力推一格（均在 tickGravity 调用内，无墙踢/软降混入）',
  gYFallsThink .. ' vs tracked ' .. thinkFalls .. ' + spawnFrame ' .. stats.spawnGravityFalls)
ok(stats.gCallsActing == 0 and stats.gCallsDropping == 0 and stats.gTicksActing == 0 and stats.gTicksDropping == 0,
  'gravity: acting/dropping 阶段 tickGravity 调用为 0、tickCount 不增长（无第二套重力）',
  string.format('acting calls=%d ticks=%d | dropping calls=%d ticks=%d', stats.gCallsActing, stats.gTicksActing, stats.gCallsDropping, stats.gTicksDropping))
ok(stats.gYFallsActing == 0 and stats.gYFallsDropping == 0, 'gravity: acting/dropping 无 tickGravity 引起的 y 位移',
  stats.gYFallsActing .. '/' .. stats.gYFallsDropping)

coreMod.tickGravity = origTickGravity

-- ---- 事实 2：acting 阶段只做 soft 软降；dropping 阶段无额外位移；thinking 不推锁定延迟 ----
ok(stats.droppingFalls == 0, 'acting/dropping: 硬降落锁过程没有额外重力位移', stats.droppingFalls)
-- 'demo act soft' 只在一次 soft 动作的最后一步打日志（soft=2 只打 1 条），故用 pace 日志里的 soft=格数 对照
ok(stats.actingFalls == stats.paceSoft, 'acting: 非 thinking 的下落格数 == 各块 pace soft= 软降格数之和',
  stats.actingFalls .. ' vs ' .. stats.paceSoft .. ' (softLogs=' .. stats.softLogs .. ')')
ok(stats.softActions == stats.softLogs, 'acting: 每组软降结束记录一次', stats.softActions .. ' actions / ' .. stats.softLogs .. ' logs')
ok(stats.entryFrames>=7*48 and stats.entryFrames<=stats.locks*48,'entry: 每次等待48帧，末块允许未等完',stats.entryFrames)
ok(stats.ldNonNegThinking == 0, 'lock: thinking 全程 ld.t<0（不推锁定延迟、不提前锁死）', stats.ldNonNegThinking)
ok(stats.actingFrames >= 100 and stats.droppingFrames >= 8, 'acting/dropping: 两类阶段都真实经历',
  stats.actingFrames .. '/' .. stats.droppingFrames)

-- ---- 事实 3：整段接管正常结束、无错误、消行符合规则 ----
ok(endedAt ~= nil and tk.state == 'play', 'end: 接管按时结束并交还 play', tostring(endedAt) .. ' ' .. tostring(tk.state))
ok(stats.endLogs == 1, 'end: 技能结束日志恰好 1 次', stats.endLogs)
ok(#e.errors == 0, 'end: 全程无脚本错误', #e.errors)
ok(stats.locks >= 8, 'end: 接管期间落锁块数 >= 8（持续正常出块，不是卡住）', stats.locks)
local linesDelta, scoreDelta = g1.lines, g1.score
ok(stats.clearEvents >= 1 and stats.clearedLines + seedLines == linesDelta, 'rules: 真实落块消行与草球补行之和 == lines（计分口径一致）',
  stats.clearEvents .. ' events, sum=' .. stats.clearedLines .. ' lines=' .. linesDelta)
ok(linesDelta >= 3, 'rules: 接管期间正常消行 >= 3', linesDelta)
ok(scoreDelta > 0, 'rules: 接管期间得分正常增加', scoreDelta)

print(string.format('[solo gravity] aiFrames=%d endedAt=%s locks=%d clearEvents=%d clearedLines=%d lines=%d score=%d',
  stats.aiFrames, tostring(endedAt), stats.locks, stats.clearEvents, stats.clearedLines, linesDelta, scoreDelta))
print(string.format('[solo gravity] thinkFalls=%d sliceFalls=%d waitFalls=%d preFalls=%d piecesWithThinkFalls=%d slices=%d waits=%d',
  thinkFalls, stats.sliceFalls, stats.waitFalls, stats.preFalls, thinkPieces, stats.sliceFrames, stats.waitFrames))
print(string.format('[solo gravity] actingFalls=%d paceSoft=%d softLogs=%d droppingFalls=%d actingFrames=%d droppingFrames=%d gaps=%d gapMin=%s gapMax=%s ldNonNegThinking=%d errors=%d',
  stats.actingFalls, stats.paceSoft, stats.softLogs, stats.droppingFalls, stats.actingFrames, stats.droppingFrames,
  gapCount, tostring(gapMin), tostring(gapMax), stats.ldNonNegThinking, #e.errors))
print(string.format('[solo gravity] gravityCalls think=%d (slice=%d wait=%d other=%d) acting=%d dropping=%d | tickDeltaThink=%d (slice=%d wait=%d) tickDeltaActing=%d tickDeltaDropping=%d | yFallsInGravity think=%d (slice=%d wait=%d) spawnFrameFalls=%d',
  gCallsThink, stats.gCallsSlice, stats.gCallsWait, stats.gCallsOther, stats.gCallsActing, stats.gCallsDropping,
  gTicksThink, stats.gTicksSlice, stats.gTicksWait, stats.gTicksActing, stats.gTicksDropping,
  gYFallsThink, stats.gYFallsSlice, stats.gYFallsWait, stats.spawnGravityFalls))
print('[solo gravity] samples: ' .. table.concat(samples, ' | '))

print(string.format('== solo_takeover_gravity_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
