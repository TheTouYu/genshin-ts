--[[==========================================================================
 tests-lua/solo_takeover_clear_test.lua —— 单人小草神 Q 代打期间消行异常多消（v6.93 回归）
 ----------------------------------------------------------------------------
 真实链路：engine_shim 加载当前 lua/main.lua + lua/tetris/*.lua（与模拟器同一份源码），
 从按键进单人 casual 局 → 按 Q 施放纳西妲（AI 代打接管 SEATS[1].tk.state='ai'，蕴种印 seedT>0）。
 症状（修复前）：代打 AI 的落块消 1 行时，main 的 hooks.onClear 没区分“代打/手动”，
  这次消行被当作手动消行触发了「灭净三业」clear-bottom，额外删掉盘底 1 行
   → 玩家看到“Q 代打时一消就异常多消”。
 规则（用户 2026-12-16 反馈定稿）：
   ① 代打 AI 落块触发的消行只按规则消满行，不触发清底、不占用蕴种印触发间隔；
   ② 接管结束后的手动硬降消行照旧触发 clear-bottom（不误伤天赋）；
   ③ 实际 lines 计数只按真实消行记一次（本来就没重复记分，别误报）。
 判据：exit 0。读数打印在 [solo takeover] 行。
=========================================================================]]
local json = assert(loadfile('tests-lua/json.lua'))('module')
local f = assert(io.open('tetris.save.json', 'r'))
local save = json.decode(f:read('*a'))
f:close()
local shim = dofile('tests-lua/engine_shim.lua')
local e = shim.new { save = save, project_root = '.', source_mode = os.getenv('TETRIS_TEST_SOURCE') or 'repo' }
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
local SK = e.env.SK
local SEATS = e.env.SEATS
local function step(n) for _ = 1, n do e:step(1 / 60) end end
local function key(name)
  e:key('Keyboard' .. name .. 'Down'); step(1)
  e:key('Keyboard' .. name .. 'Up'); step(1)
end
local function tailLogs(from)
  local t = {}
  for i = from + 1, #e.log_texts do t[#t + 1] = tostring(e.log_texts[i]) end
  return table.concat(t, '\n')
end
local function boardEmpty(b)
  for r = 1, 20 do for c = 1, 10 do if b[r][c] ~= 0 then return false end end end
  return true
end

-- ---- 进入单人 casual 局并施放纳西妲 Q（与 .scratch/v693-ai/probe_flow.lua 同路径）----
step(100)
-- Direct play: enter, rotate the first I, align with the gap, lock.
for _,k in ipairs{41,36,39,41} do key('CraftspersonKey'..k) end
step(54)
assert(FN.session.page()=='direct.soloPlay',FN.session.page())
key('CraftspersonKey27'); key('CraftspersonKey27') -- two 30-point grants reach 40
step(10)
key('CraftspersonKey12'); step(10)
local tk = SEATS[1].tk
ok(tk.state == 'ai', 'setup: Q 施放后进入 AI 代打接管', tk.state)
ok(tonumber(tk.skillT) ~= nil and tk.skillT > 5, 'setup: 接管剩余时间 > 5s', tk.skillT)
ok((SK.tal.nahida.seedT or 0) > 15, 'setup: 蕴种印 seedT 就位', SK.tal.nahida.seedT)
ok(#e.errors == 0, 'setup: 无脚本错误', #e.errors)
step(240)
local g1 = G[1]
ok(tk.state == 'ai', 'setup: 4s 后仍在代打中', tk.state)
ok((SK.tal.nahida.seedT or 0) > 10, 'setup: 4s 后蕴种印仍在持续', SK.tal.nahida.seedT)

-- ---- 场景 1：Q 代打期间，AI 落块消行（盘底有一个 2 格缺口，上一行有一个标记格）----
local GARBAGE_C, MARK_C, O_C = 4294287420, 4293939290, 4294300220
local function fillGapRow20()
  -- 代打节奏变化后，固定的第 240 帧可能仍在等出块。先等真实出块，
  -- 避免残留的 entry 在三帧后用下一块覆盖指定的 O 块。
  for i=1,120 do
    if g1.piece and not g1.entry then break end
    step(1)
  end
  assert(g1.piece and not g1.entry,'fixture requires an active piece')
  -- 换成完全指定的残局时，同时清掉旧盘上正在飞的草球与附着。
  -- 否则自动补洞会抢在 O 块之前消行；两者并存由 solo_takeover_gravity_test 全程覆盖。
  local c = g1.elementFight.state
  c.seeds, c.boards[1].marks, c.shots, c.bonus = {}, {}, {}, 0
  for c = 1, 10 do g1.board[20][c] = (c == 7 or c == 8) and 0 or GARBAGE_C end
end
for r = 1, 20 do for c = 1, 10 do g1.board[r][c] = 0 end end
fillGapRow20()
g1.board[19][1] = MARK_C            -- 非满行里的标记：正常消行后应下移到底行第 1 列
g1.piece = { name = 'O', n = 2, color = O_C, x = 5, y = 1, cells = { { 1, 1 }, { 1, 2 }, { 2, 1 }, { 2, 2 } } }
g1.elapsed = 100
local nlog1 = #e.log_texts
local lines1, score1 = g1.lines, g1.score
local hits1, cd1 = SK.tal.nahida.seedHits or 0, SK.tal.nahida.seedCd or 0
local sawClear, frames1 = false, 0
for i = 1, 400 do
  e:step(1 / 60); frames1 = i
  if tailLogs(nlog1):find('clear n=', 1, true) then sawClear = true; break end
end
local chunk1 = tailLogs(nlog1)
ok(sawClear, 'takeover: 400 帧内出现一次真实消行', frames1)
ok(tk.state == 'ai', 'takeover: 消行发生时仍处于 AI 代打接管', tk.state)
ok(chunk1:find('talent onClear role=nahida cleared=1 mult=1.149 nfx=0', 1, true) ~= nil,
  'takeover: 天赋 onClear 无额外效果（nfx=0）')
ok(chunk1:find('clear-bottom', 1, true) == nil, 'takeover: 日志中没有 clear-bottom 清底')
ok(chunk1:find('nahida-seed clear', 1, true) == nil, 'takeover: 日志中没有 nahida-seed clear 额外清底')
ok(g1.lines - lines1 == 1, 'takeover: lines 只加 1（只记真实消行，无重复记分）', g1.lines - lines1)
ok(g1.score - score1 == 114, 'takeover: score 只加本次单消的 114', g1.score - score1)
ok((SK.tal.nahida.seedHits or 0) == hits1, 'takeover: seedHits 不增', SK.tal.nahida.seedHits)
ok((SK.tal.nahida.seedCd or 0) == cd1, 'takeover: seedCd 未被占用', SK.tal.nahida.seedCd)
-- 盘面：满行 row20 被消，上方下移 1 行 ⇒ 原 row19 的标记到 row20 col1，O 块上半到 row20 col7/8；
-- 其余全空（修复前 clear-bottom 会把这一底行再删掉，标记与 O 块上半一起消失）。
ok(g1.board[20][1] == MARK_C, 'takeover: 上方标记格下移到底行（未被多清）', g1.board[20][1])
ok(g1.board[20][7] == O_C and g1.board[20][8] == O_C, 'takeover: O 块上半仍在底行 col7/8',
  tostring(g1.board[20][7]) .. '/' .. tostring(g1.board[20][8]))
local clean = (g1.board[20][1] == MARK_C and g1.board[20][7] == O_C and g1.board[20][8] == O_C)
if clean then
  for c = 1, 10 do if c ~= 1 and c ~= 7 and c ~= 8 and g1.board[20][c] ~= 0 then clean = false end end
  for r = 1, 19 do for c = 1, 10 do if g1.board[r][c] ~= 0 then clean = false end end end
end
ok(clean, 'takeover: 消行后盘面=只删满行 row20、其余格按规则下移（无额外清底）')
print(string.format('[solo takeover] frames=%d state=%s linesDelta=%d scoreDelta=%d seedHits=%d seedCd=%s row20=%s',
  frames1, tostring(tk.state), g1.lines - lines1, g1.score - score1, SK.tal.nahida.seedHits or 0,
  tostring(SK.tal.nahida.seedCd), table.concat(g1.board[20], ',')))
ok(#e.errors == 0, 'takeover: 无脚本错误', #e.errors)

-- ---- 场景 2：接管结束（Q 到期回到手动）后，手动硬降消行仍触发 clear-bottom ----
local waitFrames = 0
for i = 1, 2400 do
  e:step(1 / 60); waitFrames = i
  if tk.state ~= 'ai' then break end
end
ok(tk.state == 'play', 'manual: 接管到时结束回到 play', tk.state)
ok((SK.tal.nahida.seedT or 0) > 1, 'manual: 蕴种印窗口仍在', SK.tal.nahida.seedT)
step(30)
for r = 1, 20 do for c = 1, 10 do g1.board[r][c] = 0 end end
fillGapRow20()
g1.board[19][1] = MARK_C
g1.piece = { name = 'O', n = 2, color = O_C, x = 7, y = 1, cells = { { 1, 1 }, { 1, 2 }, { 2, 1 }, { 2, 2 } } }
g1.elapsed = 100
local nlog2 = #e.log_texts
local lines2 = g1.lines
local hits2 = SK.tal.nahida.seedHits or 0
key('JumpKey'); step(10)
local chunk2 = tailLogs(nlog2)
ok(chunk2:find('harddrop', 1, true) ~= nil, 'manual: Space 硬降生效')
ok(chunk2:find('talent onClear role=nahida cleared=1 mult=1.149 nfx=1', 1, true) ~= nil,
  'manual: 手动消行天赋产出额外效果（nfx=1）')
ok(chunk2:find('talent fx kind=clear-bottom n=1', 1, true) ~= nil, 'manual: 触发 clear-bottom 清底 n=1')
ok(chunk2:find('talent nahida-seed clear n=1', 1, true) ~= nil, 'manual: 日志出现 nahida-seed clear n=1')
ok((SK.tal.nahida.seedHits or 0) == hits2 + 1, 'manual: seedHits +1', SK.tal.nahida.seedHits)
ok(tonumber(SK.tal.nahida.seedCd) ~= nil and SK.tal.nahida.seedCd > 0, 'manual: seedCd 写入触发间隔', SK.tal.nahida.seedCd)
ok(g1.lines - lines2 == 1, 'manual: lines 只按真实消行加 1（清底不重复记行）', g1.lines - lines2)
ok(boardEmpty(g1.board), 'manual: 满行 + 清底各删 1 行后盘面清空（标记格与 O 块上半被清底带走）')
print(string.format('[solo manual] state=%s seedHits=%d seedCd=%s linesDelta=%d boardEmpty=%s errors=%d',
  tostring(tk.state), SK.tal.nahida.seedHits or 0, tostring(SK.tal.nahida.seedCd), g1.lines - lines2,
  tostring(boardEmpty(g1.board)), #e.errors))
ok(#e.errors == 0, 'manual: 无脚本错误', #e.errors)

print(string.format('== solo_takeover_clear_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
