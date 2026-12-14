--[[==========================================================================
 tests-lua/core_mp_skill_test.lua —— 合作共享技能纯逻辑（core_mp_skill）
 ----------------------------------------------------------------------------
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs core_mp_skill
 覆盖：数值与单机 skills.lua 同源、低等级时长、共享充能与 CD、练习初始满充能、
       M.clear/M.lock 充能、技能期额外垃圾行、删最底 2 个有内容行、空洞保留、
       活动块逐格安全下移（2格/1格/0格）。
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local SK = load('lua/tetris/skills.lua')
local MS = load('lua/tetris/core_mp_skill.lua')

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then pass = pass + 1
  else
    fail = fail + 1
    print('FAIL ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or ''))
  end
end

local function eq(got, want, name)
  ok(got == want, name, 'got=' .. tostring(got) .. ' want=' .. tostring(want))
end

local function near(got, want, name, tol)
  local d = math.abs((tonumber(got) or 0) - (tonumber(want) or 0))
  ok(d <= (tol or 1e-9), name, 'got=' .. tostring(got) .. ' want=' .. tostring(want))
end

local ROWS, COLS = CFG.ROWS or 20, CFG.COLS or 10

local function newBoard()
  local b = {}
  for r = 1, ROWS do
    b[r] = {}
    for c = 1, COLS do b[r][c] = 0 end
  end
  return b
end

local function fillRow(b, r, cells)
  for c = 1, COLS do b[r][c] = 0 end
  for _, c in ipairs(cells or {}) do b[r][c] = 1 end
end

local function rowFilledCount(b, r)
  local n = 0
  for c = 1, COLS do if b[r][c] ~= 0 then n = n + 1 end end
  return n
end

local function pieceAt(x, y)
  return { name = 'T', x = x, y = y, cells = { { 1, 1 }, { 2, 1 }, { 1, 2 }, { 1, 3 } } }
end

---------------------------------------------------------------------------
-- ① 数值与单机单源 skills.lua 对齐
---------------------------------------------------------------------------
local NUM = SK.NUM
eq(MS.NUM.CHARGE_MAX, NUM.CHARGE.MAX, '①-1 充能上限 = skills.CHARGE.MAX')
eq(MS.NUM.CD, NUM.CD.nahida, '①-2 冷却 = skills.CD.nahida')
for i = 1, 3 do eq(MS.NUM.TAKE_DUR[i], NUM.NAHIDA.TAKE_DUR[i], '①-3 时长档 TAKE_DUR[' .. i .. ']') end
for i = 1, 2 do eq(MS.NUM.DUR_LV[i], NUM.NAHIDA.DUR_LV[i], '①-4 等级门槛 DUR_LV[' .. i .. ']') end
eq(MS.NUM.DUR_PER_LV, NUM.META.AI_DUR_PER_LV, '①-5 每级加时 = META.AI_DUR_PER_LV')
eq(MS.NUM.GAIN.line, NUM.CHARGE.GAIN.line, '①-6 GAIN.line')
eq(MS.NUM.GAIN.perExtra, NUM.CHARGE.GAIN.perExtra, '①-7 GAIN.perExtra')
eq(MS.NUM.GAIN.tetris, NUM.CHARGE.GAIN.tetris, '①-8 GAIN.tetris')
eq(MS.NUM.GAIN.lock, NUM.CHARGE.GAIN.lock, '①-9 GAIN.lock')
for n = 0, 6 do
  eq(MS.gainOfClear(n), NUM.gainOfClear(n), '①-10 gainOfClear(' .. n .. ') 与单机同式')
end
eq(MS.gainOfClear(2), 34, '①-11 沿用单机表：2 消 = 12*2+10 = 34')
eq(MS.gainOfClear(4), 48 + 30 + 12, '①-12 四消 = 48+30+12 = 90')

---------------------------------------------------------------------------
-- ② 低等级时长：Lv1-2≈10 / Lv3-4≈15 / Lv5+≈20，另每级 +0.04
---------------------------------------------------------------------------
near(MS.durationOf(1), 10, '②-1 Lv1 = 10s')
near(MS.durationOf(2), 10.04, '②-2 Lv2 = 10.04s')
near(MS.durationOf(3), 15.08, '②-3 Lv3 = 15.08s')
near(MS.durationOf(4), 15.12, '②-4 Lv4 = 15.12s')
near(MS.durationOf(5), 20.16, '②-5 Lv5 = 20.16s')
near(MS.durationOf(12), 20.44, '②-6 Lv12 = 20.44s')
near(MS.durationOf(0), 10, '②-7 非法/0 级按 Lv1')
near(MS.durationOf(-3), 10, '②-8 负等级按 Lv1')
near(MS.durationOf('3'), 15.08, '②-9 数字字符串等级可解析')
near(MS.durationOf(3.9), 15.08, '②-10 等级向下取整')

---------------------------------------------------------------------------
-- ③ 状态初值：共享字段 + 练习仅初始满充能
---------------------------------------------------------------------------
local st = MS.new(1, false)
eq(st.charge, 0, '③-1 正式局初始 charge=0')
eq(st.cd, 0, '③-2 初始 cd=0')
eq(st.left, 0, '③-3 初始 left=0')
eq(st.level, 1, '③-4 初始 level=1')
eq(st.practice, false, '③-5 practice=false 记录')
local stp = MS.new(5, true)
eq(stp.charge, 40, '③-6 练习初始满充能 charge=40')
eq(stp.cd, 0, '③-7 练习初始 cd=0')
eq(stp.left, 0, '③-8 练习初始 left=0')
eq(stp.level, 5, '③-9 练习 level=5')
eq(stp.practice, true, '③-10 practice=true 记录')
eq(MS.new(3).level, 3, '③-11 缺省 practice=false')
eq(MS.new().level, 1, '③-12 缺省 level=1')
eq(MS.new(-1, false).charge, 0, '③-13 负等级不崩')

---------------------------------------------------------------------------
-- ④ 施放门禁：满 40 才能放、CD 中不能放、持续中不能连放
---------------------------------------------------------------------------
local function fresh(level, practice)
  return MS.new(level or 1, practice == true)
end
local s = fresh(1, true)   -- 练习也照常扣费/起 CD，只是初始满
local g = { board = newBoard() }
eq(MS.canCast(s), true, '④-1 满充能且无 CD ⇒ 可放')
eq(MS.cast(s, g), true, '④-2 施放成功')
eq(s.charge, 0, '④-3 施放扣光 40 充能')
eq(s.cd, 18, '④-4 施放起 18 秒 CD')
near(s.left, 10, '④-5 持续 = Lv1 的 10 秒')
eq(MS.cast(s, g), false, '④-6 持续中不能再次施放')
local s2 = fresh(1, false)
eq(MS.cast(s2, g), false, '④-7 充能不足（0<40）不能放')
s2.charge = 39
eq(MS.cast(s2, g), false, '④-8 39 点不能放（须满 40）')
s2.charge = 40
s2.cd = 0.01
eq(MS.cast(s2, g), false, '④-9 CD 未到不能放')
s2.cd = 0
eq(MS.cast(s2, g), true, '④-10 CD 清空且满充能可放')
eq(MS.cast(nil, g), false, '④-11 state=nil 返回 false')
local s3 = fresh(1, true)
eq(MS.cast(s3), true, '④-12 无盘面 g 仍可施放（主效果=全控）')
eq(s3.charge, 0, '④-13 无盘面仍扣充能')
eq(s3.cd, 18, '④-14 无盘面仍起 CD')

---------------------------------------------------------------------------
-- ⑤ tick：left 与 cd 独立递减、下限 0、非法 dt 忽略
---------------------------------------------------------------------------
local stt = fresh(5, false)
stt.charge = 40
stt.cd = 18
stt.left = 0
MS.tick(stt, 0)
eq(stt.cd, 18, '⑤-1 dt=0 不推进')
MS.tick(stt, -1)
eq(stt.cd, 18, '⑤-2 dt<0 不推进')
MS.tick(stt, nil)
eq(stt.cd, 18, '⑤-3 dt=nil 不推进')
MS.tick(stt, 5)
eq(stt.cd, 13, '⑤-4 cd 18-5=13')
MS.tick(stt, 20)
eq(stt.cd, 0, '⑤-5 cd 不过零变负')
eq(stt.charge, 40, '⑤-6 tick 不改充能（等待出块期间照常积累在此之前）')
stt.left = 2
stt.cd = 5
MS.tick(stt, 2.5)
eq(stt.left, 0, '⑤-7 left 2-2.5 夹到 0')
near(stt.cd, 2.5, '⑤-8 left 与 cd 同帧各自递减')
MS.tick(nil, 1)
ok(true, '⑤-9 state=nil 不抛错')

---------------------------------------------------------------------------
-- ⑥ 充能结算：clear 只算消行、lock(0) 只算落块；返回技能期额外垃圾行数
---------------------------------------------------------------------------
local sc = fresh(1, false)
eq(MS.lock(sc, 0), 0, '⑥-1 普通落块返回 0 垃圾（技能未开）')
eq(sc.charge, 1, '⑥-2 落块 +1')
eq(MS.clear(sc, 1), 0, '⑥-3 普通消 1 行返回 0 垃圾')
eq(sc.charge, 13, '⑥-4 clear(1) 只加 12（不含落块 +1）')
eq(MS.clear(sc, 2), 0, '⑥-5 普通消 2 行返回 0 垃圾')
eq(sc.charge, 40, '⑥-6 13+34=47 封顶 40')
eq(MS.clear(sc, 1), 0, '⑥-7 已满不再涨')
eq(sc.charge, 40, '⑥-8 仍为 40')
eq(MS.clear(sc, 0), 0, '⑥-9 clear(0) 不充能')
eq(MS.clear(sc, -2), 0, '⑥-10 负行数不充能')
local sl = fresh(1, false)
eq(MS.lock(sl, 2), 0, '⑥-11 lock(2) 普通期返回 0 垃圾')
eq(sl.charge, 35, '⑥-12 lock(2) = 落块1 + 2消34 = 35')
MS.lock(sl, 0)
eq(sl.charge, 36, '⑥-13 再落一块 +1')
eq(MS.clear(sl, 4), 0, '⑥-14 四消返回 0 垃圾（未开技能）')
eq(sl.charge, 40, '⑥-15 36+90 封顶 40')
MS.clear(nil, 2)
MS.lock(nil, 2)
ok(true, '⑥-16 state=nil 结算函数不抛错')

---------------------------------------------------------------------------
-- ⑦ 技能持续期：消行额外 +1 行垃圾；只对消行返回，落块不算
---------------------------------------------------------------------------
local sa = fresh(1, false)
sa.charge = 40
eq(MS.cast(sa, { board = newBoard() }), true, '⑦-1 施放成功')
eq(MS.lock(sa, 0), 0, '⑦-2 技能期纯落块不送垃圾')
eq(MS.clear(sa, 2), 1, '⑦-3 技能期消 2 行返回额外 1 行垃圾')
eq(sa.charge, 35, '⑦-4 技能期消行仍正常回充能（34 + 先前落块1）')
eq(MS.lock(sa, 1), 1, '⑦-5 技能期 lock(lines>0) 同样返回 1')
eq(sa.charge, 40, '⑦-6 35 + (12+1) 封顶 40')
MS.tick(sa, 10)
eq(sa.left, 0, '⑦-7 10 秒后技能结束')
eq(MS.clear(sa, 2), 0, '⑦-8 技能结束后消行不再额外送垃圾')

---------------------------------------------------------------------------
-- ⑧ cast 删行：删最底部 2 个有内容的行，上方下移、空洞保留、顶部补空行
---------------------------------------------------------------------------
local b = newBoard()
fillRow(b, 20, { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 })  -- 最底有内容行（删）
fillRow(b, 18, { 2, 5, 9 })                       -- 第二底有内容行（删）
fillRow(b, 15, { 2, 7 })                          -- 上方：保留空洞
fillRow(b, 5, { 4 })                              -- 更上方
local s8 = fresh(1, true)
local g8 = { board = b }
eq(MS.cast(s8, g8), true, '⑧-1 施放成功')
eq(#b, ROWS, '⑧-2 删行后总行数不变')
eq(rowFilledCount(b, 1), 0, '⑧-3 顶部补第 1 个空行')
eq(rowFilledCount(b, 2), 0, '⑧-4 顶部补第 2 个空行')
eq(rowFilledCount(b, 17), 2, '⑧-5 原第 15 行下移 2 到第 17 行')
eq(b[17][2], 1, '⑧-6 第 17 行第 2 列保留')
eq(b[17][7], 1, '⑧-7 第 17 行第 7 列保留（不做打包对齐）')
eq(b[17][3], 0, '⑧-8 原空洞仍为空')
eq(b[7][4], 1, '⑧-9 原第 5 行下移 2 到第 7 行')
eq(rowFilledCount(b, 19), 0, '⑧-10 原第 17 行为空下移到 19 仍空')
eq(rowFilledCount(b, 20), 0, '⑧-11 原第 19 行为空下移到 20 仍空（底两内容行已删）')
eq(rowFilledCount(b, 16), 0, '⑧-12 原第 14 行为空下移到 16 仍空')

---------------------------------------------------------------------------
-- ⑨ 删行不足 2 行 / 无可删行：实际删除行数对齐下移；仍消耗充能并起 CD
---------------------------------------------------------------------------
local b1 = newBoard()
fillRow(b1, 19, { 3, 4 })
local s9 = fresh(1, false)
s9.charge = 40
local g9 = { board = b1, piece = pieceAt(4, 5) }
eq(MS.cast(s9, g9), true, '⑨-1 只有 1 个内容行也能施放')
eq(rowFilledCount(b1, 1), 0, '⑨-2 顶部补 1 个空行')
eq(rowFilledCount(b1, 20), 0, '⑨-3 唯一内容行已删，原第 20 行为空下移到 20 仍空')
eq(g9.piece.y, 6, '⑨-4 活动块同步下移 1 格')
eq(s9.charge, 0, '⑨-5 照常消耗充能')
eq(s9.cd, 18, '⑨-6 照常起 18 秒 CD')
near(s9.left, 10, '⑨-7 照常获得持续时长')

local b0 = newBoard()
fillRow(b0, 10, { 1, 2, 3 })  -- 有内容但不是「最底 2 个有内容行」？它就是唯一有内容行
-- 为了测「完全没有可删行」，另建空盘
local empty = newBoard()
local s0 = fresh(1, false)
s0.charge = 40
local g0 = { board = empty, piece = pieceAt(4, 5) }
eq(MS.cast(s0, g0), true, '⑨-8 空盘也照常施放成功（主效果=全控）')
eq(rowFilledCount(empty, 20), 0, '⑨-9 空盘不变')
eq(g0.piece.y, 5, '⑨-10 未删行则活动块不下移')
eq(s0.charge, 0, '⑨-11 空盘仍消耗充能')
eq(s0.cd, 18, '⑨-12 空盘仍起 CD')

---------------------------------------------------------------------------
-- ⑩ 活动块安全下移：能下 2 格 / 遇堆叠停 1 格 / 立即被挡停 0 格
---------------------------------------------------------------------------
-- ⑩A 能下 2 格：无阻挡
local bA = newBoard()
fillRow(bA, 20, { 1 })
fillRow(bA, 18, { 1 })
local gA = { board = bA, piece = pieceAt(4, 5) }
local sA = fresh(1, false)
sA.charge = 40
eq(MS.cast(sA, gA), true, '⑩-1 施放成功')
eq(gA.piece.y, 7, '⑩-2 无阻挡活动块下移 2 格')
eq(#gA.piece.cells, 4, '⑩-3 活动块形状不丢格')
eq(gA.piece.x, 4, '⑩-4 活动块横坐标不变')

-- ⑩B 能下 1 格后撞底部边界：删最底两个内容行（20 与 10，盘面其余为空），
--    piece y=18 占 row18-19；下 1 格到 y=19（row19-20）合法，下 2 格到 y=20 会越底 ⇒ 停 1 格。
local bB = newBoard()
fillRow(bB, 10, { 1 })
fillRow(bB, 20, { 1 })
local gB = { board = bB, piece = pieceAt(3, 18) }  -- 占 row 18-19 的 col3-5
local sB = fresh(1, false)
sB.charge = 40
eq(MS.cast(sB, gB), true, '⑩-5 施放成功')
eq(rowFilledCount(bB, 20), 0, '⑩-6 底部内容行已删，盘面已空')
eq(gB.piece.y, 19, '⑩-7 活动块能下 1 格、第二格越底即停（18→19）')

-- ⑩C 立即被挡：底部边界。唯一内容行在最顶 1/2 行（被删），piece 已在盘底 y=19（row19-20）；
--    再下 1 格越底碰撞 ⇒ 停 0 格。
local bC = newBoard()
fillRow(bC, 1, { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 })
fillRow(bC, 2, { 1, 2, 3 })
local gC = { board = bC, piece = pieceAt(3, 19) }
local sC = fresh(1, false)
sC.charge = 40
eq(MS.cast(sC, gC), true, '⑩-8 施放成功')
eq(rowFilledCount(bC, 20), 0, '⑩-9 顶行内容已删且盘底为空')
eq(gC.piece.y, 19, '⑩-10 活动块第一格就撞底部边界，停 0 格')

-- ⑩D 无活动块 / 无 piece.cells：不抛错
local gD = { board = newBoard() }
local sD = fresh(1, false)
sD.charge = 40
eq(MS.cast(sD, gD), true, '⑩-11 无活动块可施放（等待出块期间也允许放）')
local gE = { board = newBoard(), piece = { x = 1, y = 1 } }
local sE = fresh(1, false)
sE.charge = 40
eq(MS.cast(sE, gE), true, '⑩-12 piece 缺 cells 不抛错')
eq(gE.piece.y, 1, '⑩-13 缺 cells 时不下移')

---------------------------------------------------------------------------
-- ⑪ 完整周期：低等级 Lv1 冷却 18s 长于持续 10s；Lv5 持续 20.16s 长于 CD
---------------------------------------------------------------------------
local scycle = fresh(1, false)
scycle.charge = 40
local gcycle = { board = newBoard() }
eq(MS.cast(scycle, gcycle), true, '⑪-1 Lv1 施放')
MS.tick(scycle, 10)
eq(scycle.left, 0, '⑪-2 Lv1 10 秒后持续结束')
near(scycle.cd, 8, '⑪-3 CD 还剩 8 秒')
scycle.charge = 40
eq(MS.cast(scycle, gcycle), false, '⑪-4 持续结束但 CD 未到不能放')
MS.tick(scycle, 8)
eq(scycle.cd, 0, '⑪-5 CD 归零')
eq(MS.cast(scycle, gcycle), true, '⑪-6 CD 到且满充能可再次施放')
near(scycle.left, 10, '⑪-7 再次获得 Lv1 持续时长')

local s5 = fresh(5, false)
s5.charge = 40
eq(MS.cast(s5, gcycle), true, '⑪-8 Lv5 施放')
near(s5.left, 20.16, '⑪-9 Lv5 持续 20.16 秒')
MS.tick(s5, 18)
eq(s5.cd, 0, '⑪-10 CD 18 秒先到 0')
s5.charge = 40
eq(MS.cast(s5, gcycle), false, '⑪-11 持续仍在（left>0）仍不能连放')
MS.tick(s5, 2.16)
eq(s5.left, 0, '⑪-12 20.16 秒后持续结束')
eq(MS.cast(s5, gcycle), true, '⑪-13 持续与 CD 都结束后可放')

print(string.format('\n== core_mp_skill_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
