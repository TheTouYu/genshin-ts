-- guide_v14_test.lua —— v14 §2 教学/练习/跨会话解锁（core_guide + scr_guide + view_guide）L0 回归
-- 跑法：E:/tools/lua53/lua53.exe tests-lua/guide_v14_test.lua
local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local CORE = load('lua/tetris/core_guide.lua')
local SCR = load('lua/tetris/scr_guide.lua')
local VG = load('lua/tetris/view_guide.lua')
local SKILLS = load('lua/tetris/skills.lua')
local MPSKILL = load('lua/tetris/core_mp_skill.lua')
local MP_FORMAL = { CHARGE = { MAX = MPSKILL.NUM.CHARGE_MAX, GAIN = MPSKILL.NUM.GAIN }, NAHIDA = MPSKILL.NUM }

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then pass = pass + 1
  else fail = fail + 1; print('FAIL  ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or '')) end
end
local function near(a, b, eps) return math.abs((a or 0) - (b or 0)) <= (eps or 0.01) end
local function findKey(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i] end end
  return nil
end
local function textOf(nodes, key)
  local n = findKey(nodes, key)
  return n and n.text or nil
end
local function countPrefix(nodes, pre)
  local c = 0
  for i = 1, #nodes do if tostring(nodes[i].key):sub(1, #pre) == pre then c = c + 1 end end
  return c
end
local function hitByAction(hits, action)
  for i = 1, #hits do if hits[i].action == action then return hits[i] end end
  return nil
end
local function hitNodeByAction(nodes, action)
  for i = 1, #nodes do
    local n = nodes[i]
    if n.tpl == 'hit' and n.action == action then return n end
  end
  return nil
end

-- =============================================================
-- A. core_guide 纯规则
-- =============================================================
ok(type(CORE.VERSION) == 'string' and CORE.VERSION:find('guide', 1, true) ~= nil, 'A1 core VERSION', CORE.VERSION)
ok(CORE.ROLE.FULL == 'full' and CORE.ROLE.ACTION == 'action' and CORE.ROLE.ROTATE == 'rotate', 'A2 角色常量')
ok(CORE.UNLOCK.FULL == 1 and CORE.UNLOCK.ACTION == 2 and CORE.UNLOCK.ROTATE == 4, 'A3 解锁位 FULL/ACTION/ROTATE = 1/2/4')
local sf = CORE.stepsFor({ role = 'full' })
ok(#sf == 8 and sf[1] == 'clear' and sf[2] == 'left' and sf[8] == 'skill1', 'A4 full 步骤 = clear + 7 个核心动作', table.concat(sf, ','))
local sa = CORE.stepsFor({ role = 'action' })
ok(#sa == 4 and sa[1] == 'left' and sa[2] == 'right' and sa[3] == 'soft' and sa[4] == 'hard', 'A5 行动手步骤 = 左/右/加速/直落')
local sr = CORE.stepsFor({ role = 'rotate' })
ok(#sr == 3 and sr[1] == 'rot' and sr[2] == 'hold' and sr[3] == 'skill1', 'A6 旋转手步骤 = 旋转/存取/技能')
ok(CORE.canonical('skill2') == 'skill1' and CORE.canonical('skill') == 'skill1' and CORE.canonical('skillP2') == 'skill1', 'A7 skill 别名归一')
ok(CORE.canonical('rotate') == 'rot' and CORE.canonical('softDrop') == 'soft', 'A8 动作别名')
ok(CORE.isGameAction('skill2') == true and CORE.isGameAction('rot') == true and CORE.isGameAction('ready') == false, 'A9 isGameAction')
ok(CORE.isReleaseAction('leftUp') and CORE.isReleaseAction('rightUp') and not CORE.isReleaseAction('left'), 'A10 release 动作')
ok(CORE.packUnlock({ full = true, rotate = true }) == 5, 'A11 packUnlock = FULL|ROTATE = 5')
ok(CORE.packUnlock({ 'action' }) == 2 and CORE.packUnlock(3) == 3 and CORE.packUnlock(false) == 0, 'A12 packUnlock 兼容数组/数字/空')
local u = CORE.unpackUnlock(6)
ok(u.full == false and u.action == true and u.rotate == true and u.mask == 6, 'A13 unpackUnlock(6)')
ok(CORE.roleUnlocked(1, 'full') and not CORE.roleUnlocked(1, 'action') and CORE.roleUnlocked(7, 'rotate'), 'A14 roleUnlocked')
ok(CORE.roleUnlocked('2', 'action') == true and CORE.roleUnlocked(nil, 'rotate') == false, 'A15 roleUnlocked 容错')
ok(CORE.bitOf('full') == 1 and CORE.bitOf('nope') == 0, 'A16 bitOf')
local wl = { { 60, 'normal' }, { 21, 'normal' }, { 20, 'orange' }, { 11, 'orange' }, { 10, 'red' }, { 6, 'red' },
  { 5, 'last' }, { 1, 'last' }, { 0, 'timeout' }, { -3, 'timeout' } }
for _, pair in ipairs(wl) do ok(CORE.warnLevel(pair[1]) == pair[2], 'A17 warnLevel(' .. pair[1] .. ')=' .. pair[2], CORE.warnLevel(pair[1])) end
ok(CORE.warnLevel(20.5) == 'normal' and CORE.warnLevel(20.0) == 'orange', 'A18 阈值按 ceil 显示秒对齐（20.5 仍 normal）')
ok(CORE.warnLevel(20, { ORANGE = 30, RED = 15, LAST = 3 }) == 'orange' and CORE.warnLevel(15, { ORANGE = 30, RED = 15, LAST = 3 }) == 'red' and CORE.warnLevel(3, { ORANGE = 30, RED = 15, LAST = 3 }) == 'last', 'A19 自定义阈值')
ok(CORE.warnLevel(nil) == 'normal', 'A20 warnLevel(nil)=normal')
ok(CORE.playerTag(3, nil) == 'P3' and CORE.playerTag(3, '甘雨') == 'P3: 甘雨' and CORE.playerTag(0, 'x') == '玩家: x', 'A21 playerTag')
ok(CORE.playerTag(3, 'P3') == 'P3' and CORE.playerTag(3, 'P3: 甘雨') == 'P3: 甘雨', 'A21b playerTag 不吃 core_room 占位/已带前缀')
ok(CORE.roleKey('solo') == 'full' and CORE.bitOf('solo') == 1 and CORE.roleUnlocked(1, 'solo') and #CORE.stepsFor({ role = 'solo' }) == 8, 'A21c room 的 role=solo 归一到 full（全控）')
local seedFull = CORE.practiceSeed({ role = 'full' })
ok(seedFull.rows[20] == '####..####' and seedFull.piece == 'O', 'A22 full 种子：底行缺口 cols5,6 + 首块 O')
local seedRot = CORE.practiceSeed({ role = 'rotate' })
ok(seedRot.rows[20] == '########..' and seedRot.rows[19] and seedRot.rows[18] and seedRot.piece == 'T', 'A23 action/rotate 种子：底 3 行 + 首块 T')
ok(seedFull.energy == CORE.SKILL.MAX and CORE.SKILL.MAX == 40 and CORE.SKILL.COST == 40 and CORE.SKILL.CD == 18 and CORE.SKILL.DUR == 10, 'A24 初始满能量 40 / 技能 40 冷却 18 时长 10')
ok(CORE.TIME.TOTAL == 60 and CORE.TIME.TIMEOUT_HOLD == 2, 'A25 准备 60 秒 / 超时原因停留 2 秒')

-- =============================================================
-- B. core_guide 独立练习盘引擎
-- =============================================================
local P = CORE.newPractice({ shapes = CFG.SHAPES, cols = CFG.COLS, rows = CFG.ROWS })
P.reset(seedFull, { role = 'full' })
local pv = P.snapshot()
ok(pv.piece.name == 'O' and pv.piece.x == 5 and pv.piece.y == 1, 'B1 首块 O 在出生位 x=5,y=1')
ok(pv.board[20][1] ~= 0 and pv.board[20][4] ~= 0 and pv.board[20][5] == 0 and pv.board[20][6] == 0 and pv.board[20][7] ~= 0, 'B2 种子底行 cols5,6 为空')
local r = P.play('hard')
ok(r.applied == true and r.cleared == 1 and r.locked == true, 'B3 直落 O 必消一行', tostring(r.cleared))
local pv2 = P.snapshot()
ok(pv2.lines == 1 and pv2.board[20][1] == 0 and pv2.board[20][10] == 0, 'B4 消行后盘面全空')
ok(pv2.piece.name == 'I', 'B5 下一块 I（种子 order I,T,S,Z,J,L）', pv2.piece.name)
ok(pv2.energy == 40, 'B6 技能/消行加能量封顶 40', pv2.energy)
ok(pv2.cd == 0 and pv2.skillLeft == 0 and pv2.canCast == true, 'B7 初始可放技能')

-- 权限：行动手不能旋转/存取/技能；旋转手不能左右/下落；技能持续期间全控
P.reset(seedRot, { role = 'action' })
ok(P.allowed('left') and P.allowed('right') and P.allowed('soft') and P.allowed('hard'), 'B8 行动手允许 4 个动作')
ok(not P.allowed('rot') and not P.allowed('hold') and not P.allowed('skill1'), 'B9 行动手禁止旋转/存取/技能')
local blocked = P.play('rot')
ok(blocked.applied == false and blocked.reason == 'role', 'B10 行动手旋转未生效（reason=role）')
ok(P.play('left').applied == true, 'B11 行动手左移生效')
P.reset(seedRot, { role = 'rotate' })
ok(P.allowed('rot') and P.allowed('hold') and P.allowed('skill1') and not P.allowed('left') and not P.allowed('hard'), 'B12 旋转手允许 3 个动作、禁止移动/下落')
ok(P.play('left').applied == false and P.play('left').reason == 'role', 'B13 旋转手左移未生效')
local cast = P.play('skill1')
ok(cast.applied == true and cast.skill == true and cast.skillRemoved == 2, 'B14 技能：删底部 2 行有内容的行', tostring(cast.skillRemoved))
ok(P.snapshot().energy == 0 and near(P.snapshot().cd, 18) and near(P.snapshot().skillLeft, 10), 'B15 技能消耗 40 / 冷却 18 / 时长 10')
ok(P.allowed('left') and P.allowed('hard') and P.allowed('right'), 'B16 技能持续期间旋转手也全控')
ok(P.play('left').applied == true, 'B17 全控期旋转手左移生效')
ok(P.play('skill1').applied == false and P.play('skill1').reason == 'cd', 'B18 冷却中不能再放技能')
P.tick(5)
ok(near(P.snapshot().cd, 13) and near(P.snapshot().skillLeft, 5), 'B19 tick 推进冷却与全控时长')
P.tick(5)
ok(near(P.snapshot().cd, 8) and P.snapshot().skillLeft == 0, 'B20 10 秒后全控结束、冷却剩 8')
ok(P.allowed('left') == false and P.play('left').reason == 'role', 'B21 全控结束后恢复职责限制')
P.refill()
ok(P.snapshot().energy == 40 and P.snapshot().cd == 0 and P.snapshot().canCast == true, 'B22 refill 回满能量与冷却（教学步前补给）')

-- 移动/旋转/软降/存取/未生效不置 applied
P.reset(seedFull, { role = 'full' })
ok(P.play('left').applied == true and P.snapshot().piece.x == 4, 'B23 左移生效')
ok(P.play('right').applied == true and P.snapshot().piece.x == 5, 'B24 右移生效')
local rotRes = P.play('rot')
ok(rotRes.applied == true, 'B25 旋转生效')
ok(P.play('rot').applied == true, 'B26 连续旋转（O 形状旋转仍算生效，与现网 rotate 新表一致）')
local soft = P.play('soft')
ok(soft.applied == true and P.snapshot().piece.y == 2, 'B27 软降一格生效')
local held = P.play('hold')
ok(held.applied == true and held.held == true and P.snapshot().hold == 'O' and P.snapshot().holdCan == false, 'B28 存取生效、holdCan 置 false')
local held2 = P.play('hold')
ok(held2.applied == false and held2.reason == 'hold-used', 'B29 同块二次存取未生效')
local hd = P.play('hard')
ok(hd.applied == true and hd.locked == true and P.snapshot().holdCan == true, 'B30 硬降锁定后 holdCan 恢复')
ok(P.play('rot').applied == true, 'B31 新块可行动作')
-- 软降触底即时锁定
P.reset(seedFull, { role = 'full' })
for _ = 1, 30 do P.play('soft') end
ok(P.snapshot().lockCount >= 1, 'B32 连续软降触底会锁定（不卡死）')
-- 溢出：堆满自动清盘（练习不顶死）
P.reset({ rows = {}, piece = 'O', order = { 'O' }, energy = 40 }, { role = 'full' })
for _ = 1, 40 do P.play('hard') end
ok(P.snapshot().overflows >= 1, 'B33 练习盘溢出自动重置，不顶死')
-- 不自动下落（tick 不改变盘/块）
P.reset(seedFull, { role = 'full' })
local y0 = P.snapshot().piece.y
P.tick(10)
ok(P.snapshot().piece.y == y0, 'B34 练习期不自动下落（tick 不动方块）')
-- 练习不计分：snapshot 无 score 递增；lines 只记消行
ok(P.snapshot().lines == 0 and P.snapshot().lockCount == 0, 'B35 练习不计分（只有消行计数）')

-- =============================================================
-- C. scr_guide 单机：教学 → 消行/技能 → 自由 → 正式 → 解锁
-- =============================================================
local T = 1000
local function nowFn() return T end
local function sharedStorage(store)
  return { load = function() return store.mask end, save = function(_, m) store.mask = m end }
end
local function mk(opts)
  opts = opts or {}
  local env = opts.env or {}
  local logs = {}
  local sfx = {}
  local realSfx = env.sfx
  env.sfx = function(k) sfx[#sfx + 1] = k; if realSfx then realSfx(k) end end
  local S = SCR.new({ core = CORE, config = CFG, now = opts.now or nowFn,
    storage = opts.storage, warn = opts.warn, time = opts.time, formal = opts.formal,
    log = function(m) logs[#logs + 1] = m end, env = env })
  return S, logs, sfx, env
end
local function hasLog(logs, pat)
  for i = 1, #logs do if tostring(logs[i]):find(pat, 1, true) then return true end end
  return false
end

do
  T = 1000
  local store = {}
  local env = { render = function() end }
  env.startFormal = function(info) env.formalInfo = info end
  env.sendUnlock = function(role, bit, mask) env.unlock = { role = role, bit = bit, mask = mask } end
  env.onUnlock = function(role, mask, newly) env.unlockNew = newly end
  local S, logs = mk { storage = sharedStorage(store), env = env }
  ok(S.begin({ kind = 'single', mode = 'casual', role = 'full' }) == true, 'C1 单机 begin 成功')
  local st = S.state()
  ok(st.phase == 'teach' and st.current == 1 and st.completed == 0 and #st.steps == 8, 'C2 首次进 teach，步骤 8 个（含 clear）')
  ok(S.canSkip() == false and S.skip() == false and S.state().phase == 'teach', 'C3 首次不可跳过（canSkip=false / skip 拒绝）')
  ok(S.startFormal() == false, 'C4 教学未完成不能开始正式局')
  ok(S.onAction('start') == true and S.state().phase == 'teach', 'C5 教学期 start 被消费但不开局')
  ok(env.formalInfo == nil, 'C6 未调用 env.startFormal')
  local applied, res = S.play('hard')
  ok(applied == true and res.cleared == 1, 'C7 教学第一步 clear：直落消行')
  st = S.state()
  ok(st.current == 2 and st.completed == 1 and st.phase == 'teach', 'C8 实际消行后打勾推进到 left')
  ok(S.play('right') == true and S.state().current == 2, 'C9 未到步骤的右移不推进（仍停在 left）')
  ok(S.onResult('left', false) == false and S.state().current == 2, 'C10 未生效结果不打勾')
  for _, a in ipairs({ 'left', 'right', 'rot', 'soft', 'hard', 'hold' }) do
    local o = S.play(a)
    ok(o == true, 'C11 顺序完成 ' .. a, S.state().current)
  end
  ok(S.state().current == 8 and S.state().steps[8] == 'skill1', 'C12 完成 7 步后当前为 skill1')
  local o, r2 = S.play('skill1')
  ok(o == true and r2.applied == true and r2.skill == true, 'C13 技能实际生效打勾')
  st = S.state()
  ok(st.phase == 'free' and st.stepsDone == true and st.completed == 8, 'C14 全部完成 → free / stepsDone')
  ok(S.canRelearn() == true, 'C15 free 可重新学习')
  ok(S.onAction('start') == true and S.state().phase == 'formal', 'C16 单机 free 点开始 → formal')
  ok(env.formalInfo and env.formalInfo.kind == 'single' and env.formalInfo.role == 'full', 'C17 env.startFormal 收到角色信息')
  ok(env.unlock == nil and S.mask == 0, 'C18 未结束前不解锁')
  ok(S.onFormalEnd({ completed = false, aborted = true }) == false, 'C19 异常离局不解锁')
  ok(S.mask == 0 and store.mask == nil and S.state().unlocked == false, 'C20 异常离局后 mask=0 / storage 未写')
  ok(S.state().phase == 'done', 'C21 正式局结束回到 done')
end

-- 完整流程：再进仍是 teach（上次离局未解锁）→ 完成正式局 → 解锁 FULL 并写入 storage
do
  T = 1000
  local store = {}
  local env = { render = function() end, startFormal = function() end }
  env.sendUnlock = function(role, bit, mask) env.unlock = { role = role, bit = bit, mask = mask } end
  local S, logs = mk { storage = sharedStorage(store), env = env }
  S.begin({ kind = 'single', mode = 'casual', role = 'full' })
  ok(S.state().phase == 'teach', 'C22 上次异常离局后本次仍进 teach')
  ok(S.onClear(0) == false, 'C23 消行 0 不推进')
  ok(S.onClear(2) == true and S.state().current == 2, 'C24 onClear(2) 直接驱动消行步骤')
  for _, a in ipairs({ 'left', 'right', 'rot', 'soft', 'hard', 'hold', 'skill1' }) do
    ok(S.onResult(a, true) == true, 'C25 外部 onResult 驱动 ' .. a)
  end
  ok(S.state().phase == 'free', 'C26 外部结果驱动完成 → free')
  ok(S.startFormal() == true and S.state().phase == 'formal', 'C27 开始正式局')
  local newly = S.onFormalEnd({ completed = true })
  ok(newly == true and S.state().unlocked == true, 'C28 正式局正常结算解锁 FULL')
  ok(S.mask == 1 and store.mask == 1, 'C29 FULL 位=1 并写入 storage', tostring(S.mask))
  ok(env.unlock and env.unlock.role == 'full' and env.unlock.bit == 1 and env.unlock.mask == 1, 'C30 sendUnlock(full,1,1) 通知服务端')
  -- 跨会话：新控制器 + 同一 storage → 直接 free，可重新学习、可跳过
  local env2 = { render = function() end }
  local S2, logs2 = mk { storage = sharedStorage(store), env = env2 }
  S2.begin({ kind = 'single', mode = 'casual', role = 'full' })
  local st = S2.state()
  ok(st.phase == 'free' and st.stepsDone == true and st.unlocked == true, 'C31 跨会话读 storage → 直接 free')
  ok(S2.canRelearn() == true and S2.relearn() == true and S2.state().phase == 'teach', 'C32 已解锁可重新学习 → teach')
  ok(S2.canSkip() == true, 'C33 已解锁的 teach 可跳过')
  ok(S2.skip() == true and S2.state().phase == 'free' and S2.state().skipped == true, 'C34 跳过只进入自由练习（free，不是 formal）')
  ok(S2.state().phase ~= 'formal', 'C35 跳过不开正式局')
  ok(S2.onAction('skip') == true and S2.state().phase == 'free', 'C36 free 下 skip 被消费且不改变')
  S2.onAction('reset')
  ok(S2.state().phase == 'free', 'C37 重置练习不改变阶段')
end

-- 直接进 free 的已解锁角色（1v1 与单人共用 FULL）
do
  T = 1000
  local store = { mask = 1 }
  local env = { render = function() end, sendReady = function() return true end }
  local S = mk { storage = sharedStorage(store), env = env }
  S.begin({ kind = 'multi', mode = 'pvp', role = 'full', playerKey = 'P1', myNo = 1, total = 60 })
  local st = S.state()
  ok(st.phase == 'free' and st.unlocked == true and st.total == 60, 'C38 单人解锁 FULL 后 1v1 直接 free（共用全操作记录）')
  -- 反过来：1v1 完成正式局也解锁 FULL
  store.mask = 0
  local env2 = { render = function() end }
  env2.sendUnlock = function(role, bit) env2.u = { role = role, bit = bit } end
  local S2 = mk { storage = sharedStorage(store), env = env2 }
  S2.begin({ kind = 'multi', mode = 'pvp', role = 'full', playerKey = 'P1', myNo = 1, total = 60 })
  ok(S2.state().phase == 'teach', 'C39 未解锁 1v1 进 teach')
  for _, a in ipairs({ 'clear', 'left', 'right', 'rot', 'soft', 'hard', 'hold', 'skill1' }) do
    if a == 'clear' then ok(S2.onClear(1), 'C40 1v1 clear 步') else ok(S2.onResult(a, true), 'C41 1v1 ' .. a) end
  end
  ok(S2.state().phase == 'free', 'C42 1v1 教学完成 → free')
  ok(S2.onFormalStart() == true and S2.state().phase == 'formal', 'C43 RUN 开始 → formal')
  ok(S2.onFormalEnd({ completed = true }) == true and store.mask == 1 and env2.u.bit == 1, 'C44 1v1 正式局完成 → FULL=1 / kind=38 a=1')
  -- 单人会话读同一 storage → free
  local S3 = mk { storage = sharedStorage(store), env = { render = function() end } }
  S3.begin({ kind = 'single', mode = 'ai-battle', role = 'full' })
  ok(S3.state().phase == 'free' and S3.state().unlocked == true, 'C45 1v1 解锁后单人直接 free（共用记录）')
end

-- 提前放技能 / 不卡死：教学期提前放掉技能，到 skill1 步自动补满
do
  T = 1000
  local S = mk { storage = sharedStorage({}) }
  S.begin({ kind = 'single', mode = 'casual', role = 'full' })
  S.play('hard') -- clear
  S.play('skill1') -- 提前放（当前步是 left，不推进）
  ok(S.state().current == 2, 'C46 提前放技能不跳过当前步')
  ok(S.practiceState().energy == 0 and S.practiceState().cd > 0, 'C47 提前放技能消耗能量并进冷却')
  for _, a in ipairs({ 'left', 'right', 'rot', 'soft', 'hard', 'hold' }) do S.play(a) end
  ok(S.state().current == 8, 'C48 到 skill1 步')
  ok(S.practiceState().energy == 40 and S.practiceState().cd == 0, 'C49 进入 skill1 步自动补满能量/清冷却')
  ok(S.play('skill1') == true and S.state().phase == 'free', 'C50 skill1 步可再次施放并完成')
end

-- 消行演练：clear 步若锁块没消行 → 自动重置回种子盘，不卡死
do
  T = 1000
  local S = mk { storage = sharedStorage({}) }
  S.begin({ kind = 'single', mode = 'casual', role = 'full' })
  S.play('left') -- O 移到 x=4，直落会错过缺口（锁在 cols4,5，底行 col4 已占）
  S.play('hard')
  ok(S.state().current == 1 and S.state().phase == 'teach', 'C51 clear 步未消行不推进（clear drill retry）')
  local pv = S.practiceState()
  ok(pv.piece.name == 'O' and pv.piece.x == 5 and pv.piece.y == 1 and pv.board[20][5] == 0 and pv.board[20][6] == 0, 'C52 自动重置回种子盘（O 回出生位、底行缺口恢复）')
  ok(S.play('hard') == true and S.state().current == 2, 'C53 重试直落消行成功推进')
end

-- 观战不解锁 / 不教学
do
  local env = { render = function() end }
  local S = mk { storage = sharedStorage({}), env = env }
  ok(S.begin({ kind = 'multi', mode = 'coop', role = 'action', spectator = true }) == false, 'C54 观战 begin 返回 false')
  ok(S.active() == false and S.state().phase == 'idle' and S.state().spectator == true, 'C55 观战不进入教学/练习')
  ok(S.onResult('left', true) == false and S.onFormalEnd({ completed = true }) == false and S.mask == 0, 'C56 观战不能解锁')
  ok(S.onAction('left') == false, 'C57 观战期动作不消费')
end

-- 单机返回主页 / abort 释放
do
  local closed = 0
  local S = mk { storage = sharedStorage({}), env = { render = function() end, close = function() closed = closed + 1 end } }
  S.begin({ kind = 'single', mode = 'casual', role = 'full' })
  ok(S.onAction('back') == true and closed == 1 and S.state().phase == 'idle' and S.mask == 0, 'C58 back 关闭并 abort（不解锁）')
  ok(S.onAction('left') == false, 'C59 idle 时 onAction 返回 false（交给 main）')
end

-- =============================================================
-- D. scr_guide 多人：60 秒倒计时/告警/超时/准备/等待
-- =============================================================
do
  T = 1000
  local sfx = {}
  local readySends = {}
  local timeouts = {}
  local env = { render = function() end, sfx = function(k) sfx[#sfx + 1] = k end,
    sendReady = function(want) readySends[#readySends + 1] = want; return true end,
    onTimeout = function(reason) timeouts[#timeouts + 1] = reason end }
  local S, logs = mk { storage = sharedStorage({}), env = env }
  ok(S.begin({ kind = 'multi', mode = 'coop', role = 'rotate', playerKey = 'P2', myNo = 2, total = 60 }) == true, 'D1 多人 begin')
  local st = S.state()
  ok(st.phase == 'teach' and st.total == 60 and near(st.secondsLeft, 60) and st.warnLevel == 'normal', 'D2 多人 60 秒 / 初始 normal')
  ok(S.toggleReady() == false and S.canReady() == false, 'D3 未完成教学不能准备')
  ok(S.play('rot') == true and S.play('hold') == true and S.play('skill1') == true, 'D4 旋转手三步完成')
  st = S.state()
  ok(st.phase == 'free' and S.canReady() == true, 'D5 完成教学 → free，可准备')
  ok(S.toggleReady() == true and readySends[1] == true and S.state().pendingReady == true, 'D6 请求准备 want=true → pendingReady')
  ok(S.toggleReady() == false, 'D7 等待确认中重复请求被拒')
  S.setRoster({ myReady = true, readyCount = 1, readyTotal = 2, waiting = { 'P1: 纳西妲' } })
  st = S.state()
  ok(st.pendingReady == false and st.myReady == true and st.readyCount == 1 and st.readyTotal == 2, 'D8 ack 清 pending、就绪 1/2')
  local m = S.model()
  ok(m.waitingText == '已就绪 · 还在等：P1: 纳西妲', 'D9 已准备者显示还在等谁', m.waitingText)
  ok(type(m.readyCount) == 'number' and m.readyCount == 1, 'D10 模型就绪数')
  -- 已准备后再点准备 = 取消请求
  ok(S.toggleReady() == true and readySends[2] == false and S.state().pendingReady == true, 'D11 已准备再点 → 请求取消 want=false')
  S.setRoster({ myReady = false, readyCount = 0, readyTotal = 2, waiting = { 'P1: 纳西妲', 'P2: 甘雨' } })
  ok(S.state().pendingReady == false and S.state().myReady == false, 'D12 取消 ack')
  -- syncMatch：未准备时 waiting 不含自己；已准备时含所有未准备者
  S.syncMatch({ players = { 1, 2, 3 }, names = { [1] = '纳西妲', [2] = '甘雨', [3] = '刻晴' },
    ready = { [1] = false, [2] = false, [3] = true }, left = 42 }, 2)
  st = S.state()
  ok(st.readyCount == 1 and st.readyTotal == 3 and st.myReady == false, 'D13 syncMatch：1/3 已就绪')
  ok(#st.waiting == 1 and st.waiting[1] == 'P1: 纳西妲', 'D14 未准备者的等待列表不含自己、只列未准备他人', table.concat(st.waiting, ','))
  m = S.model()
  ok(m.waitingText == '还在等：P1: 纳西妲', 'D15 未准备者等待文案', m.waitingText)
  ok(near(st.secondsLeft, 42), 'D16 syncMatch 同步剩余秒')
  S.syncMatch({ players = { 1, 2, 3 }, names = { [1] = '纳西妲', [2] = '甘雨', [3] = '刻晴' },
    ready = { [1] = false, [2] = true, [3] = false }, left = 41 }, 2)
  st = S.state()
  ok(st.myReady == true and st.readyCount == 1 and #st.waiting == 2, 'D17 已准备者看到两个未准备者', #st.waiting)
  ok(st.waiting[1] == 'P1: 纳西妲' and st.waiting[2] == 'P3: 刻晴', 'D18 等待名单顺序与名字格式')
  m = S.model()
  ok(m.waitingText == '已就绪 · 还在等：P1: 纳西妲、P3: 刻晴', 'D19 已准备者等待文案', m.waitingText)
end

-- 告警级别与逐秒提示 + 超时原因停留 2 秒
do
  T = 1000
  local sfx = {}
  local timeouts = {}
  local env = { render = function() end, sfx = function(k) sfx[#sfx + 1] = k end,
    onTimeout = function(reason) timeouts[#timeouts + 1] = reason end }
  local S, logs = mk { storage = sharedStorage({}), env = env }
  S.begin({ kind = 'multi', mode = 'coop', role = 'action', playerKey = 'P1', myNo = 1, total = 60 })
  ok(S.state().warnLevel == 'normal', 'D20 初始 normal')
  T = 1045; S.syncClock(20, 60)
  ok(S.state().warnLevel == 'orange' and near(S.state().secondsLeft, 20), 'D21 剩 20 秒 → orange')
  ok(hasLog(logs, 'guide warn level=orange') and hasLog(logs, 'guide warn level=orange'), 'D22 orange 记日志')
  T = 1050; S.syncClock(10, 60)
  ok(S.state().warnLevel == 'red', 'D23 剩 10 秒 → red')
  T = 1054; S.syncClock(6, 60)
  ok(S.state().warnLevel == 'red', 'D24 剩 6 秒仍 red')
  T = 1055; S.syncClock(5, 60)
  ok(S.state().warnLevel == 'last' and S.model().perSecond == true, 'D25 剩 5 秒 → last / 逐秒')
  ok(hasLog(logs, 'guide tick left=5'), 'D26 末 5 秒首拍 tick left=5')
  local ticks = 0
  for i = 1, #logs do if logs[i]:find('guide tick left=', 1, true) then ticks = ticks + 1 end end
  for sec = 4, 1, -1 do
    T = 1060 - sec; S.onTick(1)
    ok(S.state().warnLevel == 'last', 'D27 剩 ' .. sec .. ' 秒 last')
  end
  ticks = 0
  for i = 1, #logs do if logs[i]:find('guide tick left=', 1, true) then ticks = ticks + 1 end end
  ok(ticks == 5, 'D28 末 5 秒逐秒提示共 5 次（5..1）', ticks)
  T = 1060; S.onTick(1)
  ok(S.state().phase == 'timeout' and S.state().timeout == true, 'D29 到 0 秒进入 timeout 展示原因')
  ok(#timeouts == 0, 'D30 超时展示期间先不返回（等原因停留）')
  ok(S.model().timeout == true and S.model().timeoutReason == 'time', 'D31 模型 timeout=true / reason')
  T = 1061; S.onTick(1)
  ok(#timeouts == 0 and S.state().timeoutT >= 1, 'D32 停留 1 秒仍未返回')
  T = 1062; S.onTick(1)
  ok(#timeouts == 1 and timeouts[1] == 'time', 'D33 停留满 2 秒调用 env.onTimeout（回大厅）')
  T = 1063; S.onTick(1)
  ok(#timeouts == 1, 'D34 onTimeout 只调一次')
  ok(S.mask == 0, 'D35 超时不解锁')
  ok(S.onFormalEnd({ completed = true }) == false, 'D36 超时后不能补领解锁')
  -- sfx 事件
  local seen = {}
  for i = 1, #sfx do seen[sfx[i]] = true end
  ok(seen.warn_orange and seen.warn_red and seen.warn_last and seen.tick and seen.timeout, 'D37 告警音效事件齐全')
  -- syncClock(0) 直接触发超时展示
  local T2 = 2000
  local S2 = mk { now = function() return T2 end, storage = sharedStorage({}),
    env = { render = function() end, onTimeout = function() end } }
  S2.begin({ kind = 'multi', mode = 'coop', role = 'rotate', playerKey = 'P2', myNo = 2, total = 60 })
  S2.syncClock(0, 60)
  ok(S2.state().phase == 'timeout' and S2.model().timeout == true, 'D38 syncClock(0) 立即进入超时原因展示')
  ok(S2.model().timeoutReason ~= nil, 'D39 超时有原因')
end

-- 多人正式局完成按职责解锁（行动手=2 / 旋转手=4）与异常离局不算
do
  T = 1000
  local store = {}
  local env = { render = function() end, sendReady = function() return true end }
  env.sendUnlock = function(role, bit, mask) env.u = { role = role, bit = bit, mask = mask } end
  local S = mk { storage = sharedStorage(store), env = env }
  S.begin({ kind = 'multi', mode = 'coop', role = 'action', playerKey = 'P1', myNo = 1, total = 60 })
  for _, a in ipairs({ 'left', 'right', 'soft', 'hard' }) do S.play(a) end
  ok(S.state().phase == 'free' and S.canReady(), 'D40 行动手四步完成 → free')
  ok(S.onFormalStart() == true and S.state().phase == 'formal', 'D41 RUN → formal')
  ok(S.abort('disconnect') == true and S.state().phase == 'idle', 'D42 异常离局 abort')
  ok(S.mask == 0 and store.mask == nil and env.u == nil, 'D43 异常离局不解锁、不发 kind=38')
  -- 再来一次并正常结算 → ACTION=2
  S.begin({ kind = 'multi', mode = 'coop', role = 'action', playerKey = 'P1', myNo = 1, total = 60 })
  ok(S.state().phase == 'teach', 'D44 离局未计入 → 下次仍 teach')
  S.onClear(0)
  for _, a in ipairs({ 'left', 'right', 'soft', 'hard' }) do S.onResult(a, true) end
  S.onFormalStart()
  ok(S.onFormalEnd({ completed = true }) == true, 'D45 行动手正式局完成')
  ok(S.mask == 2 and store.mask == 2 and env.u.role == 'action' and env.u.bit == 2, 'D46 解锁 ACTION=2 / sendUnlock(action,2,2)')
  -- 旋转手 → ROTATE=4
  local env2 = { render = function() end }
  env2.sendUnlock = function(role, bit, mask) env2.u = { role = role, bit = bit, mask = mask } end
  local S2 = mk { storage = sharedStorage(store), env = env2 }
  S2.begin({ kind = 'multi', mode = 'coop', role = 'rotate', playerKey = 'P2', myNo = 2, total = 60 })
  ok(S2.state().phase == 'teach', 'D47 不同职责不共用解锁（旋转手仍 teach）')
  for _, a in ipairs({ 'rot', 'hold', 'skill1' }) do S2.play(a) end
  S2.onFormalStart()
  ok(S2.onFormalEnd({ completed = true }) == true, 'D48 旋转手正式局完成')
  ok(store.mask == 6 and env2.u.bit == 4 and env2.u.role == 'rotate', 'D49 解锁 ROTATE=4，累计 ACTION|ROTATE=6', tostring(store.mask))
  -- 下次进旋转手 → free
  local S3 = mk { storage = sharedStorage(store), env = { render = function() end } }
  S3.begin({ kind = 'multi', mode = 'coop', role = 'rotate', playerKey = 'P2', myNo = 2, total = 60 })
  ok(S3.state().phase == 'free' and S3.state().unlocked == true, 'D50 跨会话旋转手直接 free')
  -- 行动手也 free
  S3.begin({ kind = 'multi', mode = 'coop', role = 'action', playerKey = 'P1', myNo = 1, total = 60 })
  ok(S3.state().phase == 'free' and S3.state().unlocked == true, 'D51 跨会话行动手直接 free')
end

-- 本地入口 onAction 路由（游戏动作 → play；UI 动作消费）
do
  T = 1000
  local env = { render = function() end, sendReady = function() return true end,
    startFormal = function() end }
  local S = mk { storage = sharedStorage({}), env = env }
  S.begin({ kind = 'single', mode = 'casual', role = 'full' })
  ok(S.onAction('hard') == true and S.state().current == 2, 'D52 onAction(hard) 内部 play 并验证推进')
  ok(S.onAction('leftUp') == true and S.state().current == 2, 'D53 释放动作被消费不推进')
  ok(S.onAction('bogus') == false, 'D54 未知动作不消费')
  S.onAction('reset')
  ok(S.practiceState().piece.name == 'O' and S.state().current == 2, 'D55 onAction(reset) 重置练习盘但保留进度')
  -- 完成剩余步骤 → free → confirm 开始正式局
  for _, a in ipairs({ 'left', 'right', 'rot', 'soft', 'hard', 'hold', 'skill1' }) do S.onAction(a) end
  ok(S.state().phase == 'free', 'D56 onAction 完成全部步骤')
  ok(S.onAction('confirm') == true and S.state().phase == 'formal', 'D57 单机 confirm 开始正式局')
  ok(S.onAction('left') == false, 'D58 formal 阶段动作交还 main')
end

-- 异步 selfGuide / storage 失败降级 / 多人 confirm
-- =============================================================
do
  T = 1000
  local sends = {}
  local S = mk { storage = sharedStorage({}), env = { render = function() end,
    sendReady = function(w) sends[#sends + 1] = w; return true end } }
  S.begin({ kind = 'multi', mode = 'coop', role = 'action', playerKey = 'P1', myNo = 1, total = 60 })
  ok(S.state().phase == 'teach' and S.canSkip() == false, 'D59 初始未解锁 teach/不可跳过')
  S.setUnlocked(2) -- 服务端 selfGuide 异步到达（ACTION 位）
  ok(S.state().unlocked == true and S.canSkip() == true, 'D60 异步 setUnlocked 后可跳过')
  ok(S.skip() == true and S.state().phase == 'free', 'D61 异步解锁后跳过进 free')
  ok(S.onAction('confirm') == true and #sends == 1 and sends[1] == true and S.state().pendingReady == true, 'D62 多人 confirm = 准备请求')
  local S2 = mk { storage = { load = function() error('boom') end }, env = { render = function() end } }
  ok(S2.begin({ kind = 'single', mode = 'casual', role = 'full' }) == true and S2.state().phase == 'teach', 'D63 storage.load 抛错降级会话内、不崩')
  local S3 = mk { env = { render = function() end } }
  ok(S3.begin({ kind = 'single', mode = 'casual', role = 'full', mask = 0 }) == true, 'D64 无 storage / mask=0')
  S3.begin({ kind = 'single', mode = 'casual', role = 'full', mask = 1 })
  ok(S3.state().phase == 'free' and S3.state().unlocked == true, 'D65 begin mask=1 直接 free')
  -- 同会话：本地刚解锁后，服务端 selfGuide 仍是旧值（0）→ 不能把本地位盖回 0
  local stale = 0
  local S4 = mk { storage = { load = function() return stale end, save = function() end },
    env = { render = function() end } }
  S4.begin({ kind = 'single', mode = 'casual', role = 'full' })
  S4.onClear(1)
  for _, a in ipairs({ 'left', 'right', 'rot', 'soft', 'hard', 'hold', 'skill1' }) do S4.onResult(a, true) end
  S4.startFormal()
  ok(S4.onFormalEnd({ completed = true }) == true and S4.mask == 1, 'D66 正式局完成本地立即解锁')
  S4.begin({ kind = 'single', mode = 'casual', role = 'full' })
  ok(S4.state().phase == 'free' and S4.state().unlocked == true, 'D67 同会话滞后 server 值不覆盖本地解锁（单调 OR）')
end

-- =============================================================
-- E. view_guide：整屏棋盘 + 触屏按钮 + 清单/告警/按钮/hit
-- =============================================================
local V = VG.new { config = CFG, layers = LAY, kit = VKIT.new { layers = LAY }, copy = CFG.COPY }
local function renderAt(model, W, H, mobile, extra)
  local o = { W = W, H = H, mobile = mobile, device = mobile and 'mobile' or 'pc' }
  if extra then for k2, v in pairs(extra) do o[k2] = v end end
  local nodes, hits = V.screen(model, o)
  local issues = V.lint(nodes, o)
  return nodes, hits, issues, o
end
local function noIssues(issues, label)
  if #issues == 0 then return true end
  local t = {}
  for i = 1, math.min(3, #issues) do t[#t + 1] = issues[i].code .. ':' .. tostring(issues[i].key) .. ' ' .. tostring(issues[i].msg) end
  print('  view issues @ ' .. label .. ': ' .. table.concat(t, ' | '))
  return false
end

do
  T = 1000
  local S = mk { storage = sharedStorage({}) }
  -- 1) 单机 teach（首次）：完整棋盘 200 格 + 种子缺口 + 当前步高亮 + 禁用按钮
  S.begin({ kind = 'single', mode = 'casual', role = 'full' })
  local m = S.model()
  local nodes, hits, issues = renderAt(m, 1600, 900, false)
  ok(#issues == 0, 'E1 单机 teach PC lint 0 issue', #issues)
  ok(countPrefix(nodes, 'guideCell') == 200, 'E2 完整棋盘 10×20=200 格', countPrefix(nodes, 'guideCell'))
  local cell20_5 = findKey(nodes, 'guideCell' .. ((20 - 1) * 10 + 5))
  local cell20_6 = findKey(nodes, 'guideCell' .. ((20 - 1) * 10 + 6))
  local cell20_4 = findKey(nodes, 'guideCell' .. ((20 - 1) * 10 + 4))
  ok(cell20_5.color == CFG.COL_EMPTY and cell20_6.color == CFG.COL_EMPTY and cell20_4.color ~= CFG.COL_EMPTY, 'E3 种子底行 cols5,6 空、其余灰块')
  ok(findKey(nodes, 'guideStepBand1') ~= nil and findKey(nodes, 'guideStepBand2') == nil, 'E4 当前步（第 1 步）胶囊高亮')
  ok((textOf(nodes, 'guidePromptT') or ''):find('消掉这一行', 1, true) ~= nil, 'E5 当前步提示 = 消行演练文案')
  ok(textOf(nodes, 'guideBtnPrimaryT') == VG.TEXT.lockedStart, 'E6 未完成教学：主按钮=完成教学后开始（禁用）', textOf(nodes, 'guideBtnPrimaryT'))
  ok(textOf(nodes, 'guideBtnRow2T') == VG.TEXT.skipLocked, 'E7 首次不可跳过按钮（禁用）', textOf(nodes, 'guideBtnRow2T'))
  ok(hitByAction(hits, 'start') == nil and hitByAction(hits, 'skip') == nil, 'E8 禁用按钮不出热区')
  ok(hitByAction(hits, 'reset') ~= nil and hitByAction(hits, 'back') ~= nil, 'E9 重置/返回热区存在')
  ok(textOf(nodes, 'guideStatusT') == VG.TEXT.lockedPill, 'E10 首次学习胶囊')
  ok(textOf(nodes, 'guideTitleT') == '单人全操作 · 逐步教学', 'E11 标题=单人全操作 · 逐步教学', textOf(nodes, 'guideTitleT'))
  ok(textOf(nodes, 'guideEnergyT') == '能量 40 / 40', 'E12 能量 40/40')
  ok(textOf(nodes, 'guideNoteT') ~= nil and textOf(nodes, 'guideNoteT'):find('不自动下落', 1, true) ~= nil, 'E13 练习不计分/不自动下落说明')
  ok(findKey(nodes, 'guideKeyHintT') ~= nil and findKey(nodes, 'guidePadleftB') == nil, 'E14 PC 显示键位提示、不出触屏按钮')
  ok(findKey(nodes, 'guideHoldEmptyT') ~= nil and findKey(nodes, 'guideNextC1') ~= nil, 'E15 存取为空 + 下一块预览（I）')
  -- 移动端：单机同款 8 槽 + 技能键 + 重置/返回/完整技能详情 = 12 热区
  local mn, mh, mi = renderAt(m, 1280, 720, true)
  ok(#mi == 0, 'E16 单机 teach MB lint 0 issue', #mi)
  ok(findKey(mn, 'guidePadleftIcon').rot == 90 and findKey(mn, 'guidePadrightIcon').rot == -90
    and findKey(mn, 'guidePadSkillB') ~= nil, 'E17 移动端技能按钮与方向图元存在')
  ok(#mh == 12 and hitByAction(mh, 'left') and hitByAction(mh, 'right') and hitByAction(mh, 'rot') and hitByAction(mh, 'soft') and hitByAction(mh, 'hard') and hitByAction(mh, 'hold') and hitByAction(mh, 'skill1'), 'E18 移动端 7 个动作热区 + 重置/返回/详情 = 12', #mh)
  ok(countPrefix(mn, 'guideCell') == 200, 'E19 移动端同样画 200 格完整棋盘')
  -- 点击回调：onAction 收到 action 字符串
  local clicked = {}
  local cn, ch = V.screen(m, { W = 1280, H = 720, mobile = true, onAction = function(a) clicked[#clicked + 1] = a end })
  local hLeft = hitNodeByAction(cn, 'left')
  local hReset = hitNodeByAction(cn, 'reset')
  local hSkill = hitNodeByAction(cn, 'skill1')
  ok(hLeft and hLeft.on and hLeft.on.CursorClick and hLeft.hitId == 'guide.left', 'E20 触屏热区带 hitId/on.CursorClick')
  if hLeft and hLeft.on then hLeft.on.CursorClick() end
  if hReset and hReset.on then hReset.on.CursorClick() end
  if hSkill and hSkill.on then hSkill.on.CursorClick() end
  ok(clicked[1] == 'left' and clicked[2] == 'reset' and clicked[3] == 'skill1', 'E21 点击派发 action 字符串', table.concat(clicked, ','))
  ok(#ch == 12, 'E22 带回调时 hits 数量不变')
  local pn = renderAt(m, 2400, 1080, true, { onPadPress=S.onPadPress })
  for _, slot in ipairs(CFG.mobileThumbSlots(2400, 1080)) do
    local hit = findKey(pn,'guideHitPad' .. slot.id)
    ok(hit.action == slot.action and hit.pos[1] == slot.x and hit.pos[2] == slot.y
      and hit.size[1] == slot.w and hit.size[2] == slot.h, 'E22 同单机完整热区 ' .. slot.id)
  end
  local touch = findKey(pn,'guideHitPadleft').on
  touch.CursorDown()
  ok(S.padHeld and S.padHeld.action=='left' and not touch.CursorClick, 'E22 练习长按不叠加 click')
  touch.CursorExit(); touch.CursorUp()
  ok(not S.padHeld, 'E22 练习滑出立即释放按住，重复松手安全')
end

do
  T = 1000
  -- 2) 单机 free（完成教学）：开始正式对局可点；重新学习可点
  local S = mk { storage = sharedStorage({}) }
  S.begin({ kind = 'single', mode = 'casual', role = 'full' })
  for _, a in ipairs({ 'hard', 'left', 'right', 'rot', 'soft', 'hard', 'hold', 'skill1' }) do S.play(a) end
  local m = S.model()
  local nodes, hits, issues = renderAt(m, 1600, 900, false)
  ok(#issues == 0, 'E23 单机 free PC lint 0 issue', #issues)
  ok(textOf(nodes, 'guideTitleT') == '单人全操作 · 自由练习', 'E24 标题=自由练习')
  ok(textOf(nodes, 'guideBtnPrimaryT') == VG.TEXT.start, 'E25 主按钮=开始正式对局', textOf(nodes, 'guideBtnPrimaryT'))
  ok(hitByAction(hits, 'start') ~= nil and hitByAction(hits, 'start').hitId == 'guide.start', 'E26 开始按钮热区 action=start')
  ok(hitByAction(hits, 'relearn') ~= nil and textOf(nodes, 'guideBtnRow2T') == VG.TEXT.relearn, 'E27 重新学习入口')
  ok(#hits == 5, 'E28 单机 free 热区=开始/重新学习/重置/返回/完整详情=5', #hits)
  local cells = countPrefix(nodes, 'guideCell')
  ok(cells == 200, 'E29 free 仍画完整棋盘', cells)
  ok(textOf(nodes, 'guideEnergyT') == '能量 0 / 40' and findKey(nodes, 'guideEnergyFill') == nil, 'E30 技能放完后能量 0 / 能量条不画填充')
  -- 移动端：能量 0 时技能按钮禁用 → 不出技能热区
  local mn, mh = renderAt(m, 1280, 720, true)
  ok(hitByAction(mh, 'skill1') == nil, 'E31 能量不足时技能触屏热区禁用')
  ok(hitByAction(mh, 'left') ~= nil and hitByAction(mh, 'start') ~= nil, 'E32 其余动作/开始仍可点')
  ok(hitByAction(mh, 'relearn') ~= nil and hitByAction(mh, 'reset') ~= nil and hitByAction(mh, 'back') ~= nil, 'E33 移动端重新学习/重置/返回热区')
end

do
  T = 1000
  -- 3) 已解锁后的 teach（重新学习）：跳过教学可点，主按钮仍锁
  local store = { mask = 1 }
  local S = mk { storage = sharedStorage(store) }
  S.begin({ kind = 'single', mode = 'casual', role = 'full' })
  ok(S.state().phase == 'free', 'E34 已解锁直接 free')
  S.relearn()
  local m = S.model()
  local nodes, hits = renderAt(m, 1600, 900, false)
  ok(textOf(nodes, 'guideBtnRow2T') == VG.TEXT.skip, 'E35 已解锁 teach：跳过教学可点', textOf(nodes, 'guideBtnRow2T'))
  ok(hitByAction(hits, 'skip') ~= nil and hitByAction(hits, 'skip').hitId == 'guide.skip', 'E36 跳过热区 action=skip')
  ok(textOf(nodes, 'guideBtnPrimaryT') == VG.TEXT.lockedStart and hitByAction(hits, 'start') == nil, 'E37 跳过前主按钮仍锁（跳过只进自由练习）')
  ok(textOf(nodes, 'guideStatusT') == VG.TEXT.unlockedPill, 'E38 已长期解锁胶囊')
end

do
  T = 1000
  -- 4) 多人行动手：4 步清单、按旋转手技能文案、触屏只给 4 动作
  local S = mk { storage = sharedStorage({}) }
  S.begin({ kind = 'multi', mode = 'coop', role = 'action', playerKey = 'P1', myNo = 1, total = 60 })
  S.play('left')
  S.setRoster({ myReady = false, readyCount = 0, readyTotal = 2, waiting = { 'P1', 'P2: 甘雨' } })
  local m = S.model()
  local nodes, hits, issues = renderAt(m, 1600, 900, false)
  ok(#issues == 0, 'E39 行动手 PC lint 0 issue', #issues)
  ok(textOf(nodes, 'guideTitleT') == '行动手 · 逐步教学', 'E40 标题=行动手 · 逐步教学', textOf(nodes, 'guideTitleT'))
  ok(findKey(nodes, 'guideStep4T') ~= nil and findKey(nodes, 'guideStep5T') == nil, 'E41 行动手 4 步清单')
  ok((textOf(nodes, 'guideStep1T') or ''):find('√', 1, true) ~= nil and (textOf(nodes, 'guideStep2T') or ''):find('○', 1, true) ~= nil, 'E42 第 1 步已勾、第 2 步未勾')
  ok((textOf(nodes, 'guidePromptT') or ''):find('右移', 1, true) ~= nil, 'E43 当前提示=右移', textOf(nodes, 'guidePromptT'))
  ok((textOf(nodes, 'guideSkillT') or ''):find('旋转手', 1, true) ~= nil, 'E44 行动手技能说明写旋转手释放')
  ok(textOf(nodes, 'guideRulesT') == VG.TEXT.rules.coop, 'E45 合作胜负规则')
  ok(textOf(nodes, 'guideStatusT') == '已就绪 0/2', 'E46 已就绪 0/2')
  ok(hitByAction(hits, 'left') == nil and hitByAction(hits, 'rot') == nil, 'E47 PC 无触屏动作热区')
  local mn, mh, mi = renderAt(m, 1280, 720, true)
  ok(#mi == 0, 'E48 行动手 MB lint 0 issue', #mi)
  ok(hitByAction(mh, 'left') and hitByAction(mh, 'right') and hitByAction(mh, 'soft') and hitByAction(mh, 'hard'), 'E49 移动端行动手 4 动作可点')
  ok(hitByAction(mh, 'rot') == nil and hitByAction(mh, 'hold') == nil and hitByAction(mh, 'skill1') == nil, 'E50 非职责动作不出热区')
  ok(#mh == 7, 'E51 行动手触屏热区=4 动作+重置+返回+完整详情=7', #mh)
  ok(findKey(mn, 'guidePadrotB') ~= nil and findKey(mn, 'guidePadrotT').fcolor ~= nil, 'E52 非职责触屏按钮仍画（灰态）')
end

do
  T = 1000
  -- 5) 多人旋转手 free + 已准备：取消准备 + 等待名单 + 2 秒红/末 5 秒逐秒
  local S = mk { storage = sharedStorage({}) }
  S.begin({ kind = 'multi', mode = 'coop', role = 'rotate', playerKey = 'P2', myNo = 2, total = 60 })
  ok(S.play('rot') == true and S.play('hold') == true and S.play('skill1') == true, 'E53 旋转手三步')
  S.syncMatch({ players = { 1, 2 }, names = { [1] = '纳西妲', [2] = '甘雨' },
    ready = { [1] = false, [2] = true }, left = 15 }, 2)
  local m = S.model()
  local nodes, hits = renderAt(m, 1600, 900, false)
  ok(textOf(nodes, 'guideTitleT') == '旋转手 · 自由练习', 'E54 标题=旋转手 · 自由练习')
  ok(textOf(nodes, 'guideStatusT') == '已就绪 1/2', 'E55 已就绪 1/2')
  ok(textOf(nodes, 'guideWaitingT') == '已就绪 · 还在等：P1: 纳西妲', 'E56 等待名单文案', textOf(nodes, 'guideWaitingT'))
  ok(textOf(nodes, 'guideBtnPrimaryT') == VG.TEXT.cancelReady, 'E57 已准备主按钮=取消准备', textOf(nodes, 'guideBtnPrimaryT'))
  ok(hitByAction(hits, 'ready') ~= nil and hitByAction(hits, 'ready').hitId == 'guide.ready', 'E58 取消准备热区 action=ready')
  ok(hitByAction(hits, 'relearn') == nil and textOf(nodes, 'guideBtnRow2T') == VG.TEXT.relearn, 'E59 已准备时重新学习禁用（不出热区）')
  local tNode = findKey(nodes, 'guideTimerT')
  local orange = CFG.COL_ORANGE
  ok(tNode.text == '准备倒计时 15 / 60 秒', 'E60 15 秒文案', tNode.text)
  ok((function() local _, r, g, b = VG.parts(tNode.fcolor); return r > 200 and g > 100 and g < 180 and b < 80 end)(), 'E61 15 秒橙色', tostring(tNode.fcolor))
  local fontOrange = tNode.font
  S.syncClock(8, 60)
  local n8 = renderAt(S.model(), 1600, 900, false)
  local t8 = findKey(n8, 'guideTimerT')
  ok(t8.text == '准备倒计时 8 / 60 秒' and VG.isRed(t8.fcolor) and t8.font > fontOrange, 'E62 8 秒红色放大（字号>橙）', t8.text .. ' font=' .. t8.font)
  S.syncClock(4, 60)
  local n4 = renderAt(S.model(), 1600, 900, false)
  local t4 = findKey(n4, 'guideTimerT')
  ok(t4.text == '还剩 4 秒' and VG.isRed(t4.fcolor) and t4.font > t8.font, 'E63 末 5 秒：还剩 4 秒 · 更大红字', t4.text .. ' font=' .. t4.font)
  -- 红字只用于 timer/timeout 角色
  local redOther = 0
  for i = 1, #nodes do
    local nn = nodes[i]
    if nn.fcolor and VG.isRed(nn.fcolor) and nn.role ~= VG.ROLE.timer and nn.role ~= VG.ROLE.stepsTitle then redOther = redOther + 1 end
  end
  ok(redOther == 0, 'E64 红字仅用于低时限/超时', redOther)
end

do
  T = 1000
  -- 6) 超时画面 + 1v1 标题 + 观战/正式空表 + 宽屏
  local env = { render = function() end, onTimeout = function() end }
  local S = mk { storage = sharedStorage({}), env = env }
  S.begin({ kind = 'multi', mode = 'coop', role = 'rotate', playerKey = 'P2', myNo = 2, total = 60 })
  S.syncClock(0, 60)
  local m = S.model()
  ok(m.timeout == true, 'E65 超时模型')
  local nodes, hits, issues = renderAt(m, 1600, 900, false)
  ok(#issues == 0, 'E66 超时 PC lint 0 issue', #issues)
  ok(textOf(nodes, 'guideTimerT') == VG.TEXT.timeoutTitle, 'E67 超时标题=准备超时', textOf(nodes, 'guideTimerT'))
  ok((textOf(nodes, 'guideTimerSubT') or ''):find('60 秒内未全员准备', 1, true) ~= nil, 'E68 超时原因文案', textOf(nodes, 'guideTimerSubT'))
  ok(textOf(nodes, 'guideTitleT') == '旋转手 · 准备超时', 'E69 超时标题', textOf(nodes, 'guideTitleT'))
  ok(hitByAction(hits, 'back') ~= nil and #hits == 1, 'E70 超时只留返回热区', #hits)
  ok(hitByAction(hits, 'ready') == nil and hitByAction(hits, 'relearn') == nil, 'E71 超时无准备/重学入口')
  local mn, mh, mi = renderAt(m, 1280, 720, true)
  ok(#mi == 0 and #mh == 1 and findKey(mn, 'guidePadleftB') ~= nil, 'E72 超时移动端：仍画盘与灰态按钮，只有返回热区')
  -- 观战/空闲/正式：空表
  local e1, e2 = V.screen({ phase = 'idle' }, { W = 1600, H = 900 })
  ok(#e1 == 0 and #e2 == 0, 'E73 idle 返回空表')
  local f1, f2 = V.screen({ phase = 'formal' }, { W = 1600, H = 900 })
  ok(#f1 == 0 and #f2 == 0, 'E74 formal 返回空表')
  -- 1v1：标题 + 共用解锁文案 + 完整 8 步
  local S2 = mk { storage = sharedStorage({}) }
  S2.begin({ kind = 'multi', mode = 'pvp', role = 'full', playerKey = 'P1', myNo = 1, total = 60 })
  local n2, h2, i2 = renderAt(S2.model(), 1600, 900, false)
  ok(#i2 == 0, 'E75 1v1 PC lint 0 issue', #i2)
  ok(textOf(n2, 'guideTitleT') == '1v1 对抗 · 逐步教学', 'E76 1v1 标题', textOf(n2, 'guideTitleT'))
  ok((textOf(n2, 'guideUnlockT') or ''):find('1v1 与单人共用', 1, true) ~= nil, 'E77 1v1 共用全操作解锁说明')
  ok(findKey(n2, 'guideStep8T') ~= nil, 'E78 1v1 8 步清单')
  for _, phone in ipairs({false, true}) do
    local duo = mk { storage = sharedStorage({}) }
    duo.begin({ kind = 'multi', mode = 'pvp', role = 'action', playerKey = 'P1', myNo = 1, readyTotal = 6, total = 60 })
    local d, _, issues = renderAt(duo.model(), 1280, 720, phone)
    ok(#issues == 0 and textOf(d, 'guideTitleT') == '对抗 · 行动手 · 逐步教学'
      and textOf(d, 'guideSkillStateT') == '由旋转手释放' and not (textOf(d, 'guideUnlockT') or ''):find('1v1'),
      'E78b 多人对抗按实际分工教学，不展示 1v1 或错误技能提示', textOf(d, 'guideTitleT'))
  end
  -- 宽屏 2100×900 与 4:3 也过 lint
  local _, _, i3 = renderAt(S2.model(), 2100, 900, false)
  local _, _, i4 = renderAt(S2.model(), 1280, 960, false)
  ok(#i3 == 0 and #i4 == 0, 'E79 宽屏 2100×900 / 4:3 1280×960 lint 0 issue')
end

-- =============================================================
-- G. 完整技能详情：第一视角、真实数值生成、权限分流、三画布不压按钮
-- =============================================================
local function helpGapOk(nodes)
  local last = findKey(nodes, 'guideHelpPracticeT')
  local btn = findKey(nodes, 'guideBtnHelpCloseB')
  if not (last and btn and last.pos and last.size and btn.pos and btn.size) then return false end
  return (last.pos[2] - last.size[2] / 2) > (btn.pos[2] + btn.size[2] / 2 + 2)
end
do
  T = 1000
  local S = mk { storage = sharedStorage({}), formal = SKILLS.NUM }
  S.begin({ kind = 'single', mode = 'casual', role = 'full' })
  ok(S.onAction('help') == true and S.model().helpOpen == true, 'G1 单机帮助按钮打开完整技能详情')
  local m = S.model()
  local nodes, hits, issues = renderAt(m, 1600, 900, false)
  ok(#issues == 0, 'G2 技能详情 PC lint 0 issue', #issues)
  ok(textOf(nodes, 'guideHelpTitleT') == '技能详情 · 纳西妲 Q · 单机练习', 'G3 详情标题含当前身份', textOf(nodes, 'guideHelpTitleT'))
  local role = textOf(nodes, 'guideHelpRoleT') or ''
  ok(role:find('当前是单机练习', 1, true) ~= nil and role:find('能量 40 / 40', 1, true) ~= nil and role:find('冷却 0.0 秒', 1, true) ~= nil,
    'G4 单机练习身份与实时能量/冷却', role)
  local charge = textOf(nodes, 'guideHelpChargeT') or ''
  local chargeFlat = charge:gsub('\n', '')
  ok(chargeFlat:find('练习盘：落块 +1、每行 +12；双消额外 +10（共 35）；三消及以上直接充满 40。', 1, true) ~= nil
    and chargeFlat:find('单机正式局（纳西妲）：落块 +1、每行 +12；同次第 2 行起每多一行额外 +10，四消再 +12；双消 +35；三消及以上直接充满 40。', 1, true) ~= nil
    and chargeFlat:find('纳西妲能量最高 40 点；其他角色各有独立技能和充能。', 1, true) ~= nil
    and chargeFlat:find('共享能量', 1, true) == nil and chargeFlat:find('你们这一对', 1, true) == nil,
    'G5 单机练习/正式两套真实充能公式，不冒用多人共享口径', charge)
  local effect = textOf(nodes, 'guideHelpEffectT') or ''
  local effectFlat = effect:gsub('\n', '')
  ok(effectFlat:find('练习盘：点技能会模拟清除底部 2 行有方块的行，并进入 10 秒技能演示，不送行。', 1, true) ~= nil
    and effectFlat:find('单机正式局：纳西妲 Q 是「智慧代打」，由 AI 接手约 10–20 秒，每级额外 +0.04 秒，不是直接清底，也不是由你全控；按任意键可提前交还。', 1, true) ~= nil,
    'G6 单机练习模拟清底、正式局 AI 代打与成长时长', effect)
  ok(effectFlat:find('双方全控', 1, true) == nil and effectFlat:find('额外送对手', 1, true) == nil
    and not effectFlat:find('吸', 1, true), 'G7 单机详情不写多人全控、共享能量或技能期送行', effect)
  local release = textOf(nodes, 'guideHelpReleaseT') or ''
  ok(release:find('练习盘全部按键可用', 1, true) ~= nil and release:find('PC 按 Z', 1, true) ~= nil
    and release:find('单机正式局可选不同角色', 1, true) ~= nil and release:find('AI「智慧代打」', 1, true) ~= nil
    and release:find('并非由你全控', 1, true) ~= nil,
    'G8 单机权限：练习全键可用，正式局可选角色且纳西妲为 AI 代打', release)
  local cost = textOf(nodes, 'guideHelpCostT') or ''
  ok(cost:find('消耗 40 点能量', 1, true) ~= nil and cost:find('18 秒冷却', 1, true) ~= nil
    and cost:find('重新充满 40 点', 1, true) ~= nil, 'G9 消耗冷却以按键者视角完整说明', cost)
  local practice = textOf(nodes, 'guideHelpPracticeT') or ''
  ok(practice:find('初始就是 40 点满能量', 1, true) ~= nil and practice:find('不自动回复', 1, true) ~= nil
    and practice:find('准备倒计时', 1, true) ~= nil and practice:find('不计入正式解锁', 1, true) ~= nil,
    'G10 练习初始满能量、不回流倒计时、不计分/解锁', practice)
  -- 第一人称称呼检查：行动权限段不再用生硬的“玩家/行动手：”作主语。
  ok(release:find('你', 1, true) ~= nil, 'G11 权限文案有“你”作主语')
  -- 三画布：文本块全部在底部按钮上方（移动 16:9 字号取整最容易顶到按钮）。
  ok(helpGapOk(nodes), 'G12 PC 1600×900 最后一行在返回练习按钮上方')
  for _, wh in ipairs({ { 1280, 720 }, { 2400, 1080 } }) do
    local mn, mh, mi = renderAt(m, wh[1], wh[2], true)
    ok(#mi == 0, 'G13 详情移动端 ' .. wh[1] .. '×' .. wh[2] .. ' lint 0 issue', #mi)
    ok(helpGapOk(mn), 'G14 详情移动端 ' .. wh[1] .. '×' .. wh[2] .. ' 不压返回练习按钮')
    ok(hitByAction(mh, 'helpClose') ~= nil and hitByAction(mh, 'left') == nil and hitByAction(mh, 'skill1') == nil,
      'G15 详情打开时只有关闭热区，不越权操作棋盘 ' .. wh[1])
    local p = findKey(mn, 'guideHelpPanelB')
    local bot = findKey(mn, 'guideHelpPracticeT')
    ok(p and bot and (bot.pos[2] - bot.size[2] / 2) > (p.pos[2] - p.size[2] / 2),
      'G16 详情文字未掉出面板下沿 ' .. wh[1])
  end
  ok(#hits == 1 and hitByAction(hits, 'helpClose') ~= nil, 'G17 PC 详情仅保留关闭热区', #hits)
  ok(S.onAction('left') == true and S.model().helpOpen == true and S.state().completed == 0,
    'G18 详情打开时游戏键被消费但不执行')
  ok(S.onAction('helpClose') == true and S.model().helpOpen == false, 'G19 返回练习关闭详情')

  -- 多人三种身份：行动手只得到行动手权限说明；旋转手可见技能/释放；观战无操作。
  local A = mk { storage = sharedStorage({}), formal = MP_FORMAL }
  A.begin({ kind = 'multi', mode = 'coop', role = 'action', playerKey = 'P1', myNo = 1, total = 60 })
  A.onAction('help')
  local an, ah, ai = renderAt(A.model(), 1600, 900, false)
  local ar = textOf(an, 'guideHelpReleaseT') or ''
  local arFlat = (ar:gsub('\n', ''))
  ok(#ai == 0 and textOf(an, 'guideHelpTitleT') == '技能详情 · 纳西妲 Q · 行动手', 'G20 行动手详情标题与 lint')
  ok(arFlat:find('不能旋转、存取或释放技能', 1, true) ~= nil and arFlat:find('技能由旋转手发动', 1, true) ~= nil
    and arFlat:find('你也能使用全部操作', 1, true) ~= nil and arFlat:find('PC 按 Z', 1, true) == nil,
    'G21 行动手：常态受限、不可自放，技能期共享全控', ar)
  local ac = textOf(an, 'guideHelpChargeT') or ''
  local ae = textOf(an, 'guideHelpEffectT') or ''
  local acFlat = ac:gsub('\n', '')
  local aeFlat = ae:gsub('\n', '')
  ok(acFlat:find('共享能量最高 40 点；本组落块和消行充能，别组不计。', 1, true) ~= nil
    and acFlat:find('多人正式局：落块 +1、每行 +12；同次第 2 行起每多一行额外 +10，四消再 +12；双消 +35；三消及以上直接充满 40。', 1, true) ~= nil,
    'G21b 多人充能只计本组落块和消行', ac)
  ok(aeFlat:find('双方全控基础约 10–20 秒，每级额外 +0.04 秒；释放立刻清除底部 2 行有方块的行（不足 2 行则清实际行数）', 1, true) ~= nil
    and aeFlat:find('全控时移动、旋转、加速、直落、存取全部按键可用', 1, true) ~= nil
    and aeFlat:find('全控期间本组每次消行额外送对手 1 行垃圾（合作给AI、对抗给对方）', 1, true) ~= nil
    and aeFlat:find('练习盘同样清底 2 行、全控 10 秒，但不送行', 1, true) ~= nil,
    'G21c 多人正式局全控时长/每级加成/全键/额外垃圾与练习盘口径', ae)
  ok(#ah == 1 and helpGapOk(an), 'G22 行动手详情不泄露操作热区且不压按钮')

  local R = mk { storage = sharedStorage({}), formal = MP_FORMAL }
  R.begin({ kind = 'multi', mode = 'coop', role = 'rotate', playerKey = 'P2', myNo = 2, total = 60 })
  R.onAction('help')
  local rn, rh, ri = renderAt(R.model(), 1600, 900, false)
  local rr = textOf(rn, 'guideHelpReleaseT') or ''
  ok(#ri == 0 and textOf(rn, 'guideHelpTitleT') == '技能详情 · 纳西妲 Q · 旋转手', 'G23 旋转手详情标题与 lint')
  ok(rr:find('旋转、存取和技能', 1, true) ~= nil and rr:find('PC 按 Z', 1, true) ~= nil
    and rr:find('你也能移动、加速、直落', 1, true) ~= nil, 'G24 旋转手：可释放，技能期也能用行动手按键', rr)
  ok(#rh == 1 and helpGapOk(rn), 'G25 旋转手详情不泄露操作热区且不压按钮')

  local specModel = {}
  for k, v in pairs(R.model()) do specModel[k] = v end
  specModel.spectator = true
  specModel.role = 'spectator'
  local sn, sh, si = V.screen(specModel, { W = 1600, H = 900 })
  local siList = V.lint(sn, { W = 1600, H = 900 })
  ok(#siList == 0 and textOf(sn, 'guideHelpReleaseT') == '你正在观战：不能操作，也不能释放技能。',
    'G26 观战详情：无操作、无释放权限', textOf(sn, 'guideHelpReleaseT'))
  ok(#sh == 1 and hitByAction(sh, 'helpClose') ~= nil, 'G27 观战详情只剩关闭')

  -- 真实数值注入：不是把 40/12/10/18/10–20 写死在 view 里。
  local custom = { CHARGE = { MAX = 55, GAIN = { lock = 2, line = 7, perExtra = 4, tetris = 5 } },
    NAHIDA = { TAKE_DUR = { 8, 12, 20 } } }
  local C = SCR.new({ core = CORE, config = CFG, now = nowFn, storage = sharedStorage({}), env = {},
    skill = { MAX = 55, COST = 55, DUR = 8 }, formal = custom })
  C.begin({ kind = 'single', mode = 'casual', role = 'full' })
  C.onAction('help')
  local cn, chi, cii = renderAt(C.model(), 1600, 900, false)
  ok(#cii == 0, 'G28 自定义数值详情 lint 0 issue')
  local cc = textOf(cn, 'guideHelpChargeT') or ''
  local ce = textOf(cn, 'guideHelpEffectT') or ''
  local co = textOf(cn, 'guideHelpCostT') or ''
  local cp = textOf(cn, 'guideHelpPracticeT') or ''
  local ccFlat = cc:gsub('\n', '')
  local ceFlat = ce:gsub('\n', '')
  ok(ccFlat:find('练习盘：落块 +1、每行 +12；双消额外 +10（共 35）；三消 +47、四消 +55；单次最多 55 点。', 1, true) ~= nil
    and ccFlat:find('单机正式局（纳西妲）：落块 +2、每行 +7；同次第 2 行起每多一行额外 +4，四消再 +5；双消 +20；三消 +31、四消 +47；单次最多 55 点。', 1, true) ~= nil
    and ccFlat:find('纳西妲能量最高 55 点', 1, true) ~= nil,
    'G29 练习与正式充能文案分别随注入数值重算', cc)
  ok(ceFlat:find('由 AI 接手约 8–20 秒', 1, true) ~= nil and ceFlat:find('并进入 8 秒技能演示', 1, true) ~= nil,
    'G30 全控时长与练习固定时长随注入数值重算', ce)
  ok(co:find('消耗 55 点能量', 1, true) ~= nil and co:find('重新充满 55 点', 1, true) ~= nil
    and cp:find('初始就是 55 点满能量', 1, true) ~= nil, 'G31 消耗/初始能量随注入数值重算')
  ok(helpGapOk(cn), 'G32 长数字文案仍不压返回练习按钮')
end

-- =============================================================
-- F. 模块边界：纯模块（无 require / 无 game.* 调用 / 无 print）
-- =============================================================
local function readSrc(path)
  local f = assert(io.open(ROOT .. '/' .. path, 'r'))
  local s = f:read('a')
  f:close()
  return s
end
for _, path in ipairs({ 'lua/tetris/core_guide.lua', 'lua/tetris/scr_guide.lua', 'lua/tetris/view_guide.lua' }) do
  local src = readSrc(path)
  ok(src:find('return M', 1, true) ~= nil, 'F1 ' .. path .. ' return M')
  ok(src:find('require%s*%(') == nil, 'F2 ' .. path .. ' 无 require()')
  ok(src:find('game%.[A-Za-z]') == nil, 'F3 ' .. path .. ' 无 game.* 调用')
  ok(src:find('print%s*%(') == nil, 'F4 ' .. path .. ' 无 print()')
  ok(src:sub(1, 3) ~= '\239\187\191', 'F5 ' .. path .. ' 无 UTF-8 BOM')
end

print(string.format('\n== guide_v14_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
