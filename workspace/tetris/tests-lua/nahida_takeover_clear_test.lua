--[[==========================================================================
 tests-lua/nahida_takeover_clear_test.lua —— 单人小草神 Q 代打消行不额外清底（v6.93）
 ----------------------------------------------------------------------------
 复现（修复前，真实 main 闭包见 tests-lua/solo_takeover_clear_test.lua）：
   单人 casual，纳西妲蕴种印（seedT>0）+ Q 代打接管（AI 落块消 1 行）时，
   onClear 把这次消行当成普通手动消行，额外触发「灭净三业」clear-bottom 再清盘底 1 行
   —— 玩家看到“Q 代打时一消就异常多消”。
 规则（用户 2026-12-16 反馈定稿）：Q 代打 AI 落块触发的消行只按规则消满行，
   不触发灭净三业清底，也不占用种子印的触发间隔；手动消行照旧清底；
   对战（推垃圾）与联机技能不受影响。
 本文件是纯规则层：skills.lua（真实接线用的实现）与 core_skills.lua（纯规则核心镜像）同口径。
 跑法：lua53 tests-lua/nahida_takeover_clear_test.lua   判据：exit 0
=========================================================================]]
local ROOT = os.getenv('TETRIS_ROOT') or '.'

local function loadCandidates(paths)
  for i = 1, #paths do
    local ok, mod = pcall(dofile, paths[i])
    if ok and type(mod) == 'table' then return mod end
  end
  return nil
end
local function prefixed(p) return { ROOT .. '/' .. p, p, './' .. p, '../' .. p } end

local pass, fail = 0, 0
local function ok(cond, name, detail)
  if cond then pass = pass + 1
  else fail = fail + 1; print('FAIL ' .. name .. (detail ~= nil and (' :: ' .. tostring(detail)) or '')) end
end
local function eq(got, want, name) ok(got == want, name, 'got=' .. tostring(got) .. ' want=' .. tostring(want)) end
local function hasKind(effects, kind)
  for _, e in ipairs(effects or {}) do if e.kind == kind then return true end end
  return false
end

local SKILLS = assert(loadCandidates(prefixed('lua/tetris/skills.lua')), 'skills.lua missing')
local CORE = assert(loadCandidates(prefixed('lua/tetris/core_skills.lua')), 'core_skills.lua missing')
local COPY = loadCandidates(prefixed('lua/tetris/copy.lua'))
local NUM = SKILLS.NUM

-- ===========================================================================
-- 一、skills.lua（真实接线路径）：M.onClear(state, role, cleared, info)
-- ===========================================================================
do
  local function castCasual()
    local s = SKILLS.newState({ startRoles = { 'nahida' } })
    s.energy.nahida = SKILLS.NUM.CHARGE.MAX
    local c = SKILLS.cast(s, 'nahida', { mode = 'casual' })
    ok(c ~= nil, 'skills: cast casual ok')
    ok((s.tal.nahida.seedT or 0) > 0, 'skills: 蕴种印 seedT 已就位', s.tal.nahida.seedT)
    return s
  end

  local S = castCasual()
  -- 1) 代打消行（info.takeover=true）：不产出 clear-bottom，也不写 seedHits/seedCd
  local r1 = SKILLS.onClear(S, 'nahida', 1, { mode = 'casual', takeover = true })
  eq(hasKind(r1.effects, 'clear-bottom'), false, 'skills: 代打单消不触发 clear-bottom')
  eq(#r1.effects, 0, 'skills: 代打单消无任何额外效果')
  eq(S.tal.nahida.seedHits or 0, 0, 'skills: 代打消行 seedHits 不增')
  eq(S.tal.nahida.seedCd or 0, 0, 'skills: 代打消行不占用触发间隔 seedCd')
  ok((S.tal.nahida.seedT or 0) > 0, 'skills: 蕴种印窗口未被消耗')
  -- 代打多消（2/4 行）同样不触发；不能因为 cleared 大就又放出来
  local r1b = SKILLS.onClear(S, 'nahida', 2, { mode = 'casual', takeover = true })
  eq(#r1b.effects, 0, 'skills: 代打双消同样不触发')
  local r1c = SKILLS.onClear(S, 'nahida', 4, { mode = 'casual', takeover = true })
  eq(#r1c.effects, 0, 'skills: 代打四消同样不触发')
  eq(S.tal.nahida.seedHits or 0, 0, 'skills: 连续代打消行 seedHits 仍为 0')

  -- 2) 手动消行照旧触发 clear-bottom（只清 1 行底，不额外加 lines —— lines 由调用方按 cleared 记）
  local r2 = SKILLS.onClear(S, 'nahida', 1, { mode = 'casual' })
  eq(hasKind(r2.effects, 'clear-bottom'), true, 'skills: 手动单消仍触发 clear-bottom')
  eq((r2.effects[1] or {}).kind, 'clear-bottom', 'skills: 手动单消效果 kind')
  eq(S.tal.nahida.seedHits or 0, 1, 'skills: 手动消行 seedHits=1')
  ok((S.tal.nahida.seedCd or 0) > 0, 'skills: 手动消行写入触发间隔 seedCd', S.tal.nahida.seedCd)

  -- 3) 间隔被代打消行跳过后（人为清零模拟间隔已过），代打消行仍被抑制且不空耗间隔
  S.tal.nahida.seedCd = 0
  local r3 = SKILLS.onClear(S, 'nahida', 2, { mode = 'casual', takeover = true })
  eq(#r3.effects, 0, 'skills: 间隔到期后的代打消行仍不触发')
  eq(S.tal.nahida.seedCd or 0, 0, 'skills: 代打消行不消耗已到期的触发间隔')
  eq(S.tal.nahida.seedHits or 0, 1, 'skills: seedHits 保持 1')
  -- 随即手动消行立刻能触发（说明上一步没把间隔或计数写坏）
  local r4 = SKILLS.onClear(S, 'nahida', 1, { mode = 'casual' })
  eq(hasKind(r4.effects, 'clear-bottom'), true, 'skills: 代打之后的手动消行照常触发')
  eq(S.tal.nahida.seedHits or 0, 2, 'skills: 手动消行 seedHits=2')
  -- 4) 同为手动但未标 takeover（旧调用方/联机测试省略字段）语义不变
  local S2 = castCasual()
  local r5 = SKILLS.onClear(S2, 'nahida', 1, { mode = 'casual', takeover = false })
  eq(hasKind(r5.effects, 'clear-bottom'), true, 'skills: takeover=false 视为手动，照常触发')
  local S3 = castCasual()
  local r6 = SKILLS.onClear(S3, 'nahida', 1, { mode = 'casual' })
  eq(hasKind(r6.effects, 'clear-bottom'), true, 'skills: 缺省 takeover 视为手动，照常触发')

  -- 5) 对战（pvp / ai-battle）推垃圾不受 takeover 标记影响
  local SD = SKILLS.newState({ startRoles = { 'nahida' } })
  SD.energy.nahida = SKILLS.NUM.CHARGE.MAX
  SKILLS.cast(SD, 'nahida', { mode = 'pvp' })
  local rd = SKILLS.onClear(SD, 'nahida', 2, { mode = 'pvp', takeover = true })
  eq(hasKind(rd.effects, 'garbage-push'), true, 'skills: pvp 双消 takeover=true 仍推垃圾')
  eq(hasKind(rd.effects, 'clear-bottom'), false, 'skills: pvp 不产生 clear-bottom')
  ok((SD.tal.nahida.seedCd or 0) > 0, 'skills: pvp 双消照常写触发间隔')
  local SD2 = SKILLS.newState({ startRoles = { 'nahida' } })
  SD2.energy.nahida = SKILLS.NUM.CHARGE.MAX
  SKILLS.cast(SD2, 'nahida', { mode = 'ai-battle' })
  local rd2 = SKILLS.onClear(SD2, 'nahida', 2, { mode = 'ai-battle', takeover = true })
  eq(hasKind(rd2.effects, 'garbage-push'), true, 'skills: ai-battle 双消 takeover=true 仍推垃圾')
end

-- ===========================================================================
-- 二、core_skills.lua（纯规则核心镜像）：C.charge(state, { kind='clear', ... })
-- ===========================================================================
do
  local C = CORE.new { num = NUM, copy = COPY, roster = NUM.ROLES }
  local function firedCasual()
    local s = C.newState { startRoles = { 'nahida' } }
    s.energy.nahida = NUM.CHARGE.MAX   -- v6.50 起纳西妲需满能量才可施放
    C.fire(s, { role = 'nahida', mode = 'casual' })
    ok((s.tal.nahida.seedT or 0) > 0, 'core: fire casual 后 seedT>0', s.tal.nahida.seedT)
    eq(s.tal.nahida.seedHits or 0, 0, 'core: fire 后 seedHits=0')
    eq(s.tal.nahida.seedCd or 0, 0, 'core: fire 后 seedCd=0')
    return s
  end

  local S = firedCasual()
  local r1 = C.charge(S, { kind = 'clear', role = 'nahida', cleared = 1, info = { mode = 'casual', takeover = true } })
  eq(hasKind(r1.effects, 'clearBottom'), false, 'core: 代打单消不产出 clearBottom')
  eq(#r1.effects, 0, 'core: 代打单消无额外效果')
  eq(S.tal.nahida.seedHits or 0, 0, 'core: 代打消行 seedHits 不增')
  eq(S.tal.nahida.seedCd or 0, 0, 'core: 代打消行不写 seedCd')
  local r1b = C.charge(S, { kind = 'clear', role = 'nahida', cleared = 2, info = { mode = 'casual', takeover = true } })
  eq(#r1b.effects, 0, 'core: 代打双消同样不触发')
  eq(S.tal.nahida.lines, 3, 'core: 消行累计仍按真实 clears 记账（1+2）')

  local r2 = C.charge(S, { kind = 'clear', role = 'nahida', cleared = 1, info = { mode = 'casual' } })
  eq(hasKind(r2.effects, 'clearBottom'), true, 'core: 手动单消仍触发 clearBottom')
  eq(S.tal.nahida.seedHits or 0, 1, 'core: 手动消行 seedHits=1')
  ok((S.tal.nahida.seedCd or 0) > 0, 'core: 手动消行写 seedCd')

  S.tal.nahida.seedCd = 0
  local r3 = C.charge(S, { kind = 'clear', role = 'nahida', cleared = 2, info = { mode = 'casual', takeover = true } })
  eq(#r3.effects, 0, 'core: 间隔到期后代打消行仍不触发')
  eq(S.tal.nahida.seedCd or 0, 0, 'core: 代打消行不消耗已到期间隔')
  eq(S.tal.nahida.seedHits or 0, 1, 'core: seedHits 保持 1')
  local r4 = C.charge(S, { kind = 'clear', role = 'nahida', cleared = 1, info = { mode = 'casual' } })
  eq(hasKind(r4.effects, 'clearBottom'), true, 'core: 代打之后的手动消行照常触发')
  eq(S.tal.nahida.seedHits or 0, 2, 'core: 手动消行 seedHits=2')

  local S2 = firedCasual()
  local r5 = C.charge(S2, { kind = 'clear', role = 'nahida', cleared = 1, info = { mode = 'casual', takeover = false } })
  eq(hasKind(r5.effects, 'clearBottom'), true, 'core: takeover=false 视为手动')
  local S3 = firedCasual()
  local r6 = C.charge(S3, { kind = 'clear', role = 'nahida', cleared = 1, info = { mode = 'casual' } })
  eq(hasKind(r6.effects, 'clearBottom'), true, 'core: 缺省 takeover 视为手动')

  local SD = C.newState { startRoles = { 'nahida' } }
  SD.energy.nahida = NUM.CHARGE.MAX
  C.fire(SD, { role = 'nahida', mode = 'pvp' })
  SD.tal.nahida.seedCd = 0
  local rd = C.charge(SD, { kind = 'clear', role = 'nahida', cleared = 2, info = { mode = 'pvp', takeover = true } })
  eq(hasKind(rd.effects, 'addGarbage'), true, 'core: pvp 双消 takeover=true 仍推垃圾')
  eq(hasKind(rd.effects, 'clearBottom'), false, 'core: pvp 不产出 clearBottom')
  ok((SD.tal.nahida.seedCd or 0) > 0, 'core: pvp 双消照常写触发间隔')
end

-- ===========================================================================
-- 三、接线契约：main.lua 的 onClear 钩子必须把 SEATS[seat].tk.state=='ai' 传成 takeover
-- ===========================================================================
do
  local fh = assert(io.open((os.getenv('TETRIS_ROOT') or '.') .. '/lua/main.lua', 'r'))
  local src = fh:read('*a'); fh:close()
  local hi = src:find('CORE.hooks.onClear = function', 1, true)
  ok(hi ~= nil, 'main: 找到 CORE.hooks.onClear 钩子')
  if hi then
    local hook = src:sub(hi, hi + 1600)
    ok(hook:find("takeover = takeover", 1, true) ~= nil, 'main: onClear 调用 SKILLS.onClear 时传 takeover 字段')
    ok(hook:find("tk.state == 'ai'", 1, true) ~= nil, 'main: takeover 由该盘座位 SEATS[seat].tk.state==\'ai\' 判定')
  end
end

print(string.format('== nahida_takeover_clear_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
