--[[==========================================================================
 tests-lua/solo_soft_hold_test.lua — 单人真实 main.lua 键盘软降长按回归（v6.94）
 ----------------------------------------------------------------------------
 真实链路：engine_shim 加载当前 lua/main.lua，按键进入单人 casual 局；只把运行时
 g.core.tickGravity / tickLockDelay 包成 no-op，以获得确定的重力空隙；软降动作、
 dispatch、doPlay、U.rep 以外的 tickInstance/softHeld 计时、stepDown、锁定、切屏
 全部走生产代码。不写生产文件、不改存档。
 覆盖：S1 单击只降一格且松开后不再降；S2 长按首降即时、首连发 HOLD_DELAY、
 之后 HOLD_RATE 节奏、每帧最多一步且不改 x/块；Up 后立即停；S3 丢 Up 到锁定 spawn
 新块后 softHeld 清、新块不自动降、迟到 Up 无害；S4 切角色页即清 held、暂停不降、
 页内松开 Up 无害、关闭后不残留；S5/S6 切角色页/说明页且没有 Up（丢失或未松开）
 同样期望进浮层即清软降，关闭后不得无新按键自动续降 — 切屏泄漏回归。
 跑法：lua53 tests-lua/solo_soft_hold_test.lua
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
local UI4 = e.env.ROSTER_ENV and e.env.ROSTER_ENV.UI4
local NUM = e.env.ROSTER_ENV and e.env.ROSTER_ENV.NUM
local ROSTER = e.env.ROSTER
local CHGV = e.env.CHGV
assert(FN and G and UI4 and NUM and ROSTER, '真实 main 注入面缺失')
-- 多次长按会真实累积纳西妲充能并弹出满充能引导（全局暂停，非本测试目标）；同 gravity 回归预置已看过。
if CHGV and CHGV.done then CHGV.done[1] = true end
local KIT = assert(NUM.UI_KIT)
assert(type(KIT.HOLD_DELAY) == 'number' and type(KIT.HOLD_RATE) == 'number')
local DT = 1 / 60
local DOWN, UP = 'KeyboardCraftspersonKey37Down', 'KeyboardCraftspersonKey37Up'
local function step(n) for _ = 1, n do e:step(DT) end end
local function key(name)
  e:key('Keyboard' .. name .. 'Down'); step(1)
  e:key('Keyboard' .. name .. 'Up'); step(1)
end
-- 与 solo_takeover_gravity_test 相同的真实按键进单人 casual 局
step(100)
key('CraftspersonKey27'); key('CraftspersonKey27'); key('CraftspersonKey12'); step(20)
for _, k in ipairs({ 'JumpKey', 'JumpKey', 'CraftspersonKey38', 'CraftspersonKey39', 'CraftspersonKey36',
  'CraftspersonKey37', 'JumpKey', 'CraftspersonKey14', 'CraftspersonKey12' }) do
  key(k); step(20)
end
assert(FN.session.key('confirm', 'x', 'down'))
step(40)
local g = G[1]
assert(type(g) == 'table' and type(g.core) == 'table', '未进入单人局')
ok(not g.gameOver and g.softHeld == nil, 'S0 进入单人局无残留 softHeld')
-- 只替换测试实例上的重力/锁延，保留软降与锁定处理真实逻辑
local origGravity, origLock, origDown = g.core.tickGravity, g.core.tickLockDelay, g.core.stepDown
g.core.tickGravity = function() return { name = 'gravity-disabled-for-soft-hold-test' } end
g.core.tickLockDelay = function() return { name = 'lock-delay-disabled-for-soft-hold-test' } end
local stepCalls = 0
g.core.stepDown = function(gg, manual, ...)
  stepCalls = stepCalls + 1
  return origDown(gg, manual, ...)
end
local function reset()
  for r = 1, 20 do for c = 1, 10 do g.board[r][c] = 0 end end
  g.piece = { name = 'O', n = 2, color = 4, x = 5, y = 1,
    cells = { { 1, 1 }, { 1, 2 }, { 2, 1 }, { 2, 2 } } }
  g.softHeld = nil; g.das.dir = 0; g.das.t = 0; g.das.arr = 0; g.das.hold = 0
  g.gameOver = false; g.score = 0; g.pieceMoved = false
  stepCalls = 0
end
local SOFT = NUM.SOFT
local function near(a, b) return math.abs(a - b) < 1e-6 end
local function summaryText()
  return string.format('pass=%d fail=%d errors=%d', pass, fail, #e.errors)
end

-- ===== S1 单击：Down 立即一格，Up 前不连发，Up 后长时间不再降 =====
reset()
local p1 = g.piece
e:key(DOWN)
ok(g.piece == p1 and g.piece.x == 5 and g.piece.y == 2, 'S1 单击即时软降一格', g.piece.y)
ok(g.score == SOFT and stepCalls == 1, 'S1 单击计分一次', tostring(g.score) .. '/' .. tostring(stepCalls))
ok(type(g.softHeld) == 'table' and g.softHeld.piece == p1 and g.softHeld.key == DOWN,
  'S1 建立键盘 softHeld 且绑定当前块与键')
ok(g.softHeld and near(g.softHeld.wait, KIT.HOLD_DELAY), 'S1 初等待=HOLD_DELAY', g.softHeld and g.softHeld.wait)
step(1)
ok(g.piece.y == 2 and g.score == SOFT and stepCalls == 1, 'S1 未到 HOLD_DELAY 不连发')
e:key(UP)
ok(g.softHeld == nil, 'S1 Up 当帧清 softHeld')
step(60)
ok(g.piece == p1 and g.piece.y == 2 and g.score == SOFT and stepCalls == 1, 'S1 松开后 60 帧不续降', g.piece.y)

-- ===== S2 长按节奏、每帧至多一步、松开即停 =====
reset()
local p2 = g.piece
e:key(DOWN)
ok(g.piece.y == 2 and stepCalls == 1 and g.score == SOFT, 'S2 长按首步即时只降一格')
local held = g.softHeld
ok(type(held) == 'table' and held.piece == p2 and held.key == DOWN, 'S2 softHeld 身份稳定')
-- 独立数字参考时钟：仅用配置常量推导期望连发帧，不读生产 softHeld.wait 结果
local refWait, expected = KIT.HOLD_DELAY, {}
for i = 1, 45 do
  refWait = refWait - DT
  if refWait <= 0 then refWait = math.max(0, refWait + KIT.HOLD_RATE); expected[#expected + 1] = i end
end
local triggers = {}
local prevY, prevScore, prevCalls = g.piece.y, g.score, stepCalls
local badPiece, badDelta, badScore, badCalls, badMove = 0, 0, 0, 0, 0
for i = 1, 45 do
  e:step(DT)
  local dy, ds, dc = g.piece.y - prevY, g.score - prevScore, stepCalls - prevCalls
  if g.piece ~= p2 or g.piece.x ~= 5 or g.piece.y < prevY then badPiece = badPiece + 1 end
  if dy ~= 0 and dy ~= 1 then badDelta = badDelta + 1 end
  if ds ~= dy * SOFT then badScore = badScore + 1 end
  if dc ~= dy then badCalls = badCalls + 1 end
  if dc > 1 then badMove = badMove + 1 end
  if dy ~= 0 or ds ~= 0 or dc ~= 0 then triggers[#triggers + 1] = i end
  prevY, prevScore, prevCalls = g.piece.y, g.score, stepCalls
end
ok(badPiece == 0, 'S2 长按期间块身份/x 不变且 y 单调', badPiece)
ok(badDelta == 0 and badCalls == 0 and badMove == 0, 'S2 每帧至多一次合法软降且日志与格数同步', badDelta .. '/' .. badCalls .. '/' .. badMove)
ok(badScore == 0, 'S2 每次软降只加一次 NUM.SOFT', badScore)
ok(#triggers == #expected and table.concat(triggers, ',') == table.concat(expected, ','),
  'S2 连发帧=HOLD_DELAY 后按 HOLD_RATE', table.concat(triggers, ',') .. ' vs ' .. table.concat(expected, ','))
ok(#triggers == 7 and triggers[1] == 16, 'S2 45 帧实测 7 次连发、首连发帧=16', #triggers .. ':' .. tostring(triggers[1]))
ok(g.piece.y == 9 and stepCalls == 8 and g.score == 8 * SOFT, 'S2 长按累计 1 次初降+7 次连发',
  g.piece.y .. '/' .. stepCalls .. '/' .. g.score)
ok(g.softHeld == held and g.softHeld.piece == p2 and g.softHeld.wait > 0 and g.softHeld.wait < KIT.HOLD_RATE,
  'S2 长按后 held 仍绑定同块且等待值合法', g.softHeld and g.softHeld.wait)
e:key(UP)
ok(g.softHeld == nil, 'S2 Up 同步清 held')
local yAtRelease, scoreAtRelease, callsAtRelease = g.piece.y, g.score, stepCalls
step(45)
ok(g.piece == p2 and g.piece.y == yAtRelease and g.score == scoreAtRelease and stepCalls == callsAtRelease,
  'S2 松开后 45 帧无续降无加分', g.piece.y .. '/' .. g.score .. '/' .. stepCalls)

-- ===== S3 丢 Up：长按到触底锁定换新块，不串到下一块；迟到 Up 无害 =====
reset()
local oldP = g.piece
e:key(DOWN)
local lockFrame, newP
local dropTrace = {}
local prevTraceY = g.piece.y
for i = 1, 240 do
  e:step(DT)
  if g.piece.y ~= prevTraceY then dropTrace[#dropTrace + 1] = string.format('%d:%d->%d', i, prevTraceY, g.piece.y); prevTraceY = g.piece.y end
  if g.piece ~= oldP then lockFrame, newP = i, g.piece; break end
end
ok(oldP.name == 'O' and newP ~= nil and lockFrame ~= nil, 'S3 丢 Up 长按最终触底锁定并 spawn 新块', lockFrame)
ok(lockFrame == 93, 'S3 丢 Up 仍在第 93 帧触底换块（节奏未加快）', lockFrame)
ok(stepCalls == 19 and g.score == 18 * SOFT, 'S3 丢 Up 共 19 次软降调用（18 次计分下落+1 次触底锁定）',
  tostring(stepCalls) .. '/' .. tostring(g.score))
local yNew, scoreNew, callsNew = newP and newP.y, g.score, stepCalls
-- 锁定帧同拍 held 还引用旧块指针，tickInstance 下一拍应识别换块并清掉
e:step(DT)
ok(g.piece == newP and g.softHeld == nil, 'S3 新块首帧清掉旧 held，无残留', g.piece == newP)
step(90)
ok(g.piece == newP, 'S3 新块 90 帧内保持不变')
ok(g.piece.y == yNew and g.score == scoreNew and stepCalls == callsNew, 'S3 下一块不自动软降也不加分',
  tostring(g.piece.y) .. ' vs ' .. tostring(yNew) .. ' / ' .. tostring(stepCalls) .. ' vs ' .. tostring(callsNew))
e:key(UP)
ok(g.softHeld == nil and g.piece == newP and g.piece.y == yNew and stepCalls == callsNew, 'S3 迟到 Up 不影响下一块')
print(string.format('S3 observe: lockFrame=%s old=%s new=%s yNew=%s drops=%s', tostring(lockFrame), tostring(oldP.name),
  tostring(newP and newP.name), tostring(yNew), table.concat(dropTrace, ' ')))

-- ===== S4 切角色页（暂停即清）：页内松开 Up 无害、关闭不续降 =====
reset()
local p4 = g.piece
e:key(DOWN); step(10)
local held4 = g.softHeld
local wait4 = g.softHeld and g.softHeld.wait
ok(g.piece.y == 2 and stepCalls == 1 and type(held4) == 'table' and near(held4.wait, KIT.HOLD_DELAY - 10 * DT), 'S4 开浮层前只降了初降一格',
  tostring(wait4))
key('CraftspersonKey16')
ok(ROSTER.on == true, 'S4 真实角色页已打开')
ok(g.piece.y == 2 and stepCalls == 1 and g.softHeld == nil,
  'S4 角色页打开即清 held，打开当帧不额外软降', 'y=' .. tostring(g.piece.y) .. ' calls=' .. tostring(stepCalls) .. ' held=' .. tostring(g.softHeld))
step(30)
ok(ROSTER.on == true and g.piece == p4 and g.piece.y == 2 and stepCalls == 1, 'S4 角色页停 30 帧不自动降')
ok(g.softHeld == nil, 'S4 暂停期间 held 保持已清', tostring(g.softHeld))
e:key(UP)
ok(g.softHeld == nil, 'S4 角色页开着时收到 Up 无害')
step(5)
key('CraftspersonKey16')
ok(ROSTER.on == false, 'S4 真实角色页已关闭')
step(45)
ok(g.piece == p4 and g.piece.y == 2 and g.score == SOFT and stepCalls == 1, 'S4 关闭角色页后无旧按住自动续降',
  g.piece.y .. '/' .. g.score .. '/' .. stepCalls)

-- ===== S5 切角色页且丢 Up：期望切屏时清 held，关闭后无新按键不续降 =====
reset()
local p5 = g.piece
e:key(DOWN); step(10)
key('CraftspersonKey16')
ok(ROSTER.on == true, 'S5 真实角色页已打开')
ok(g.softHeld == nil, 'S5 进入角色页即应清 softHeld（不把旧按住带过屏）', g.softHeld and 'softHeld still references old piece')
step(30)
local yPaused, callsPaused = g.piece.y, stepCalls
ok(yPaused == 2 and callsPaused == 1, 'S5 页面暂停的 30 帧没有任何软降', yPaused .. '/' .. callsPaused)
key('CraftspersonKey16')
ok(ROSTER.on == false, 'S5 真实角色页已关闭')
step(45)
ok(g.softHeld == nil and g.piece == p5 and g.piece.y == yPaused and stepCalls == callsPaused,
  'S5 无新按键关闭角色页后不自动续降', 'y=' .. g.piece.y .. ' calls=' .. stepCalls .. ' held=' .. tostring(g.softHeld))

-- ===== S6 切说明页（H / Key15）且丢 Up：同上，应独立于角色页清理 =====
reset()
local p6 = g.piece
e:key(DOWN); step(10)
local logBase = #e.log_texts
key('CraftspersonKey15')
local opened = false
for i = math.max(1, logBase), #e.log_texts do if e.log_texts[i]:match('help pause') then opened = true end end
ok(opened, 'S6 真实说明页已打开（help pause 日志锚）')
ok(g.softHeld == nil, 'S6 进入说明页即应清 softHeld', g.softHeld and 'softHeld still references old piece')
local yHeld, scoreHeld, callsHeld = g.piece.y, g.score, stepCalls
step(30)
ok(g.piece == p6 and g.piece.y == yHeld and g.score == scoreHeld and stepCalls == callsHeld,
  'S6 说明页暂停 30 帧不自动降', g.piece.y .. '/' .. stepCalls)
key('CraftspersonKey15')
local closed = false
for i = math.max(1, logBase), #e.log_texts do if e.log_texts[i]:match('guide help closed') then closed = true end end
ok(closed, 'S6 真实说明页已关闭（guide help closed 日志锚）')
step(45)
ok(g.softHeld == nil and g.piece == p6 and g.piece.y == yHeld and g.score == scoreHeld and stepCalls == callsHeld,
  'S6 无新按键关闭说明页后不自动续降', 'y=' .. g.piece.y .. ' calls=' .. stepCalls .. ' held=' .. tostring(g.softHeld))

-- 恢复实例方法并收尾
g.core.tickGravity, g.core.tickLockDelay, g.core.stepDown = origGravity, origLock, origDown
ok(#e.errors == 0, '真实 main 全程零脚本错误', #e.errors)
for i = 1, #e.errors do print('ERR ' .. tostring(e.errors[i])) end
print('solo_soft_hold_test ' .. summaryText())
if fail > 0 then os.exit(1) end
