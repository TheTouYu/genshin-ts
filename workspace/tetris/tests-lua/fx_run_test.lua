--[[==========================================================================
 tests-lua/fx_run_test.lua —— 描述贴片时间窗调度器（core_fx_run.lua）的 headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs fx_run
 判据：输出全 PASS、退出码 0。

 这份测试钉住七件事：
   ① 生命周期：add 只登记（不 spawn）→ update 每帧 spawn → 到点 despawn 恰好一次
   ② 时间：t 逐帧推进、包络时长决定窗口寿命；dt=0 / 负数 / 非数字 / 大步长跳窗都有明确行为
   ③ 并发：多窗口同帧 spawn、超上限丢最老、clear 全收
   ④ 防御：key 漂移 / make 抛错 / 返回非表 / 节点无 key / 一帧 key 重复 —— 一律拒绝并计 dropped，不抛错
   ⑤ 空表帧（dt=0 首帧）不算漂移（view_fx 的 env(0)=0 就是这个形状）
   ⑥ despawn 拿到的是**最后一帧**的 key（不重建、不全量扫描）
   ⑦ 模块契约：不 require / 不打印 / 顶层无副作用
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end
local fxrun = load('lua/tetris/core_fx_run.lua')

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
    print('PASS  ' .. name)
  else
    fail = fail + 1
    print('FAIL  ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or ''))
  end
end
local function near(a, b, eps) return math.abs((a or 0) - (b or 0)) <= (eps or 1e-6) end

-- 记录注入：spawn/despawn 各调了几次、收到了什么（原样保存引用，便于断言"最后一帧"）
local function recorder(limit)
  local rec = { spawns = {}, despawns = {}, spawnN = 0, despawnN = 0 }
  local D = fxrun.new {
    spawn = function(list)
      rec.spawnN = rec.spawnN + 1
      rec.spawns[rec.spawnN] = list
    end,
    despawn = function(keys)
      rec.despawnN = rec.despawnN + 1
      rec.despawns[rec.despawnN] = keys
    end,
    limit = limit,
  }
  return D, rec
end

-- make 工厂：固定 key 集，pos 里带 t（用于断言 spawn 收到的是第几帧的节点）
local function maker(keys)
  return function(t)
    local list = {}
    for i = 1, #keys do
      list[i] = { key = keys[i], name = keys[i], pos = { t, i * 1.0 }, color = 12345 }
    end
    return list
  end
end

----------------------------------------------------------------------------
-- ⑦ 模块契约（静态检查：读源码，不靠"用的时候没炸"）
----------------------------------------------------------------------------
local fh = assert(io.open(ROOT .. '/lua/tetris/core_fx_run.lua', 'r'))
local source = fh:read('a')
fh:close()
ok(type(fxrun.VERSION) == 'string' and fxrun.VERSION ~= '', 'S1 M.VERSION 存在（模块可被 loadfile 加载）', fxrun.VERSION)
ok(not source:find('require%s*%('), 'S2 源码没有 require(...)（不 require 其它 tetris 模块）')
ok(not source:find('print%s*%('), 'S3 源码没有 print(...)（本模块不打印）')
ok(not source:find('game%s*%.'), 'S3b 源码不碰引擎全局 game.*（平台调用只允许在 platform 层）')
ok(type(fxrun.new) == 'function' and fxrun.LIMIT == 12, 'S4 M.new 是函数、缺省上限 M.LIMIT = 12', fxrun.LIMIT)
ok(not pcall(fxrun.new, {}), 'S5 没注入 spawn ⇒ 构造即报错（spawn/despawn 必须注入）')
ok(not pcall(fxrun.new, { spawn = function() end }), 'S6 没注入 despawn ⇒ 构造即报错')

----------------------------------------------------------------------------
-- ① 登记（add）
----------------------------------------------------------------------------
local D, rec = recorder()
ok(D.active() == 0, 'A1 新建时 active() = 0')
local id1 = D.add { tag = 'clear', dur = 1, make = maker { 'a' } }
local id2 = D.add { tag = 'hit', dur = 1, make = maker { 'b' } }
ok(id1 == 1 and id2 == 2, 'A2 add 返回自增 id（1, 2）', tostring(id1) .. ',' .. tostring(id2))
ok(D.active() == 2, 'A3 active() 数窗口')
ok(rec.spawnN == 0 and rec.despawnN == 0, 'A4 add 只登记：不调 spawn、不调 despawn（首帧交给 update）')
local p1 = D.peek(id1)
ok(p1 and p1.tag == 'clear' and p1.t == 0 and p1.keys == nil and p1.spawns == 0,
  'A5 peek 给出 tag / t=0 / keys=nil（还没画过）')
ok(D.peek(999) == nil, 'A6 peek 未知 id 返回 nil')
ok(D.active() == 2 and rec.spawnN == 0, 'A7 active()/peek() 不触发 spawn（只读）')
ok(D.add() == nil, 'A8 add 非表参数拒绝')
ok(D.add { dur = 0, make = maker { 'x' } } == nil, 'A9 dur=0 拒绝（返回 nil）')
ok(D.add { dur = -0.2, make = maker { 'x' } } == nil, 'A10 负 dur 拒绝')
ok(D.add { dur = nil, make = maker { 'x' } } == nil, 'A11 dur 缺失拒绝')
ok(D.add { dur = 1, make = 'nope' } == nil, 'A12 make 不是函数拒绝')
ok(D.dropped() == 5, 'A13 非法 add 计入累计 dropped（5 次）', D.dropped())
local Did = recorder()
local iA = Did.add { dur = 1, make = maker { 'a' } }
Did.add { dur = 0, make = maker { 'x' } }
local iB = Did.add { dur = 1, make = maker { 'b' } }
ok(iB == iA + 1, 'A14 非法 add 不消耗 id（日志对号不乱）')
local r0 = D.update(0)
ok(r0.spawned == 2 and r0.active == 2 and r0.despawned == 0, 'A15 两个窗口同帧各 spawn 一次', r0.spawned .. '/' .. r0.active)
local nFields = 0
for _ in pairs(r0) do nFields = nFields + 1 end
ok(nFields == 4 and r0.spawned and r0.despawned and r0.active and r0.dropped,
  'A16 update 返回恰好四个字段 spawned/despawned/active/dropped', nFields)
ok(r0.dropped == 5, 'A17 update 结果带累计 dropped=5', r0.dropped)
local s1 = rec.spawns[1]
ok(#s1 == 1 and s1[1].key == 'a' and s1[1].pos[1] == 0, 'A18 spawn 收到 make 返回的原始节点表（key/pos 原样）')
ok(rec.spawns[2][1].key == 'b', 'A19 同帧多窗口按登记顺序 spawn（先 clear 后 hit）')

----------------------------------------------------------------------------
-- ② 时间推进（update）
----------------------------------------------------------------------------
local D2, rec2 = recorder()
local idT = D2.add { tag = 'clear', dur = 0.28, make = maker { 'a', 'b' } }
local r1 = D2.update(0.1)
ok(r1.spawned == 1 and r1.active == 1, 'U1 第一次 update 才 spawn（t=0.1）')
ok(near(rec2.spawns[1][1].pos[1], 0.1), 'U2 make 收到推进后的 t=0.1', rec2.spawns[1][1].pos[1])
ok(near(D2.peek(idT).t, 0.1) and D2.peek(idT).spawns == 1, 'U3 peek 的 t 推进到 0.1、spawns=1')
local r2 = D2.update(0.05)
ok(near(D2.peek(idT).t, 0.15) and r2.spawned == 1 and rec2.spawnN == 2, 'U4 每帧 spawn 一次（第二帧再 spawn）')
ok(near(rec2.spawns[2][2].pos[1], 0.15), 'U5 第二帧节点带新 t（render 据此增量改透明度）')
local r3 = D2.update(0)
ok(near(D2.peek(idT).t, 0.15) and r3.spawned == 1 and rec2.spawnN == 3,
  'U6 dt=0：t 不动但仍 spawn 一帧（render 增量写幂等）')
local r4 = D2.update(-0.5)
ok(near(D2.peek(idT).t, 0.15) and r4.spawned == 1, 'U7 负 dt 按 0 处理（t 不倒退）')
local r5 = D2.update('x')
ok(near(D2.peek(idT).t, 0.15) and r5.spawned == 1, 'U8 非数字 dt 按 0 处理、不抛错')

----------------------------------------------------------------------------
-- ③ 到期与 despawn（恰好一次、用最后一帧 key）
----------------------------------------------------------------------------
local D3, rec3 = recorder()
D3.add { tag = 'hit', dur = 0.2, make = maker { 'k1', 'k2' } }
D3.update(0.1)
local rEnd = D3.update(0.1)
ok(rEnd.despawned == 1 and rEnd.active == 0 and D3.active() == 0, 'E1 t 到 dur ⇒ despawn 一次、窗口移除')
ok(rec3.despawnN == 1 and #rec3.despawns[1] == 2, 'E2 despawn 恰好一次、收到 2 个 key')
ok(rec3.despawns[1][1] == 'k1' and rec3.despawns[1][2] == 'k2',
  'E3 despawn 的 key = 最后一帧节点的 key（原值数组、按原顺序）')
ok(rec3.spawnN == 1, 'E4 生命周期内只 spawn 1 帧（t=0.1）；结束帧不再 spawn')
local rAfter = D3.update(0.5)
ok(rAfter.spawned == 0 and rAfter.despawned == 0 and rAfter.active == 0 and rec3.despawnN == 1,
  'E5 结束后再 update 不再 despawn（恰好一次，不会重复删）')
local D4, rec4 = recorder()
D4.add { dur = 0.1, make = maker { 'z' } }
local rBig = D4.update(0.5)
ok(rBig.spawned == 0 and rBig.despawned == 0 and rBig.active == 0 and rec4.spawnN == 0 and rec4.despawnN == 0,
  'E6 一步跳过整个窗口 ⇒ 从未画过：不 spawn 也不 despawn（不伪造控件）')
local D5, rec5 = recorder()
D5.add { dur = 0.2, make = maker { 's' } }
for _ = 1, 5 do D5.update(0.05) end
ok(rec5.spawnN == 3 and rec5.despawnN == 1,
  'E7 5×0.05s / dur=0.2：spawn 3 帧（0.05/0.10/0.15）、despawn 1 次（0.20）',
  rec5.spawnN .. '/' .. rec5.despawnN)
local D6, rec6 = recorder()
D6.add { tag = 'short', dur = 0.1, make = maker { 's' } }
D6.add { tag = 'long', dur = 1.0, make = maker { 'l' } }
D6.update(0.05)
local r6 = D6.update(0.05)
ok(r6.spawned == 1 and r6.despawned == 1 and r6.active == 1,
  'E8 并发窗口各自到期（短的 despawn、长的不受影响）')

----------------------------------------------------------------------------
-- ④ 上限（丢最老，先 despawn 再计 dropped）
----------------------------------------------------------------------------
local D7, rec7 = recorder(2)
local idA = D7.add { tag = 'A', dur = 9, make = maker { 'a' } }
D7.update(0.1)
local idB = D7.add { tag = 'B', dur = 9, make = maker { 'b' } }
D7.update(0.1)
local idC = D7.add { tag = 'C', dur = 9, make = maker { 'c' } }
ok(idC ~= nil and D7.active() == 2 and D7.dropped() == 1,
  'L1 超上限：新窗进、最老窗被丢、active 保持 limit', D7.active() .. '/' .. D7.dropped())
ok(rec7.despawnN == 1 and rec7.despawns[1][1] == 'a', 'L2 丢最老时先 despawn 它的最后一帧 key', rec7.despawns[1] and rec7.despawns[1][1])
ok(D7.peek(idA) == nil and D7.peek(idB) ~= nil and D7.peek(idC) ~= nil, 'L3 peek 反映：A 已不在、B/C 在')
local D7b = { D7 = D7, rec = rec7 }
D7b = nil
local r7 = D7.update(0.1)
ok(r7.spawned == 2 and rec7.spawnN == 5 and rec7.spawns[5][1].key == 'c',
  'L4 丢完之后接着跑：本帧 spawn B/C', r7.spawned .. '/' .. rec7.spawnN)
local Dl, recl = recorder()
for i = 1, 13 do Dl.add { tag = 'w' .. i, dur = 5, make = maker { 'k' .. i } } end
ok(Dl.active() == 12 and Dl.dropped() == 1, 'L5 缺省 limit=12：第 13 个挤掉最老、dropped=1')
ok(recl.despawnN == 0, 'L6 被挤掉的窗口还没画过 ⇒ 不调 despawn（无孤儿可删）')

----------------------------------------------------------------------------
-- ⑤ clear
----------------------------------------------------------------------------
local Dc, recc = recorder()
Dc.add { dur = 5, make = maker { 'p' } }
Dc.add { dur = 5, make = maker { 'q' } }
Dc.update(0.1)
local cleared = Dc.clear()
ok(cleared == 2 and Dc.active() == 0 and recc.despawnN == 2, 'C1 clear 全部 despawn、返回 despawn 次数', cleared)
local rc = Dc.update(0.1)
ok(rc.spawned == 0 and rc.despawned == 0 and Dc.active() == 0, 'C2 clear 之后再 update 什么也不做')
local Dc2, recc2 = recorder()
Dc2.add { dur = 1, make = maker { 'x' } }
ok(Dc2.clear() == 0 and recc2.despawnN == 0, 'C3 clear 未画过的窗口 ⇒ 0 次 despawn（没有孤儿）')

----------------------------------------------------------------------------
-- ⑥ 防御：key 漂移 / make 异常 / 非法节点（运行期不抛错）
----------------------------------------------------------------------------
local Dd, recd = recorder()
local flipD = 0
Dd.add { dur = 1, make = function(t)
  flipD = flipD + 1
  return maker(flipD == 1 and { 'a' } or { 'b' })(t)
end }
Dd.update(0.1)
local rd = Dd.update(0.1)
ok(rd.dropped == 1 and rd.despawned == 1 and rd.active == 0,
  'K1 key 集合跨帧变化 ⇒ 拒绝整窗、despawn 上一帧 key、dropped+1')
ok(recd.spawnN == 1 and recd.despawns[1][1] == 'a',
  'K2 漂移帧不 spawn（旧 key 先收掉，不会留下两套控件）', recd.spawnN)
ok(pcall(Dd.update, 0.1), 'K3 漂移在运行期不抛错（拒绝即可）')
local Dd2, recd2 = recorder()
local flipD2 = 0
Dd2.add { dur = 1, make = function(t)
  flipD2 = flipD2 + 1
  return maker(flipD2 == 1 and { 'a', 'b' } or { 'a' })(t)
end }
Dd2.update(0.1)
local rd2 = Dd2.update(0.1)
ok(rd2.dropped == 1 and #recd2.despawns[1] == 2, 'K4 数量变化也算漂移（2 key → 1 key）')
local Dx, recx = recorder()
Dx.add { dur = 1, make = function() return { { key = 'same' }, { key = 'same' } } end }
local rx = Dx.update(0.1)
ok(rx.spawned == 0 and rx.dropped == 1 and recx.spawnN == 0 and Dx.active() == 0,
  'K5 一帧里 key 重复 ⇒ 拒绝（render 的 key 是唯一索引）')
local Dn, recn = recorder()
Dn.add { dur = 1, make = function() return nil end }
ok(Dn.update(0.1).dropped == 1 and Dn.active() == 0 and recn.spawnN == 0, 'K6 make 返回 nil ⇒ 拒绝')
local Dn2, recn2 = recorder()
Dn2.add { dur = 1, make = function() return 42 end }
ok(Dn2.update(0.1).dropped == 1 and recn2.spawnN == 0, 'K7 make 返回非表 ⇒ 拒绝')
local Dt, rect = recorder()
Dt.add { dur = 1, make = function() error('boom') end }
local okT, rt = pcall(Dt.update, 0.1)
ok(okT and rt.dropped == 1 and rt.active == 0 and rect.despawnN == 0,
  'K8 make 抛错不炸 update；首帧无旧 key ⇒ 无 despawn，只记 dropped')
local Dt2, rect2 = recorder()
local cntT = 0
Dt2.add { dur = 1, make = function(t)
  cntT = cntT + 1
  if cntT >= 2 then error('late') end
  return maker { 'a' }(t)
end }
Dt2.update(0.1)
local okT2, rt2 = pcall(Dt2.update, 0.1)
ok(okT2 and rt2.dropped == 1 and rt2.despawned == 1 and rect2.despawnN == 1 and rect2.despawns[1][1] == 'a',
  'K9 第二帧才抛错 ⇒ 旧 key 先收掉再拒绝，不抛错')
local Dw, recw = recorder()
Dw.add { dur = 1, make = function() return { { name = nil } } end }
ok(Dw.update(0.1).dropped == 1 and recw.spawnN == 0, 'K10 节点没有 key/name ⇒ 拒绝')

----------------------------------------------------------------------------
-- ⑤'' 空表帧（view_fx 的 env(0)=0 形状）：不 spawn、不更新 lastKeys、不算漂移
----------------------------------------------------------------------------
local De, rece = recorder()
local frameE = 0
local idE = De.add { dur = 1, make = function(t)
  frameE = frameE + 1
  if frameE == 1 then return {} end
  return maker { 'e' }(t)
end }
local re1 = De.update(0)
ok(re1.spawned == 0 and De.active() == 1 and rece.spawnN == 0, 'K11 空表帧（dt=0 首帧）：不 spawn、窗口仍活')
local re2 = De.update(0.1)
ok(re2.spawned == 1 and re2.dropped == 0 and De.peek(idE).spawns == 1, 'K12 空表不算 key 漂移（下一帧正常 spawn）')
local De2, rece2 = recorder()
local frameE2 = 0
local idE2 = De2.add { dur = 0.5, make = function(t)
  frameE2 = frameE2 + 1
  if frameE2 == 1 or frameE2 == 3 then return {} end
  return maker { 'e1', 'e2' }(t)
end }
De2.update(0.1)
De2.update(0.1)
De2.update(0.1)
De2.update(0.1)
local reEnd = De2.update(0.1)
ok(rece2.spawnN == 2 and rece2.despawnN == 1 and reEnd.dropped == 0,
  'K13 中途空表帧不改变 lastKeys、不算漂移（再非空仍是同一组 key）', rece2.spawnN .. '/' .. rece2.despawnN)
ok(rece2.despawns[1][1] == 'e1' and rece2.despawns[1][2] == 'e2',
  'K14 结束 despawn 用最后一帧（第 4 帧）的 key')

----------------------------------------------------------------------------
-- ⑧ 回调护栏 + 跨窗口 key 重叠守卫（2026-12-07 复核建议 5/6 的回归）
----------------------------------------------------------------------------
-- ⑧-1 spawn 抛错：调度器不穿透、记 dropped、收窗不留半批
local boomSpawn, boomDespawnN = 0, 0
local Db = fxrun.new {
  spawn = function() boomSpawn = boomSpawn + 1 error('boom-spawn') end,
  despawn = function() boomDespawnN = boomDespawnN + 1 end,
}
Db.add { dur = 1, make = maker { 'b1' } }
local rb = Db.update(0.1)
ok(rb.spawned == 0 and Db.active() == 0 and Db.dropped() == 1,
  'L1 spawn 回调抛错：窗口被拒、dropped+1、不向上抛', rb.spawned .. '/' .. Db.dropped())
ok(pcall(function() Db.update(0.1) end), 'L2 spawn 抛错后调度器仍可继续 update（不污染状态）')
-- ⑧-2 despawn 抛错：收窗时不穿透
local Dd = fxrun.new {
  spawn = function() end,
  despawn = function() error('boom-despawn') end,
}
Dd.add { dur = 0.1, make = maker { 'd1' } }
Dd.update(0.05)
local okD = pcall(function() return Dd.update(0.1) end)
ok(okD and Dd.active() == 0, 'L3 despawn 回调抛错：不穿透，窗口照样移除')
-- ⑧-3 稀疏节点表：不能静默 0 key
local Ds, recs = recorder()
Ds.add { dur = 1, make = function()
  local list = {}
  list[1] = { key = 's1' }
  list[3] = { key = 's3' }        -- 空洞
  return list
end }
local rs = Ds.update(0.1)
ok(rs.spawned == 0 and Ds.active() == 0 and Ds.dropped() == 1,
  'L4 稀疏节点表（#list 失真）被拒绝，不静默生成 0 个 key', rs.spawned .. '/' .. Ds.dropped())
-- ⑧-4 跨窗口 key 重叠：新窗口被拒，旧窗口不被污染
local Do, reco = recorder()
local idOld = Do.add { dur = 1, make = maker { 'same_a', 'same_b' } }
Do.update(0.1)                                    -- 旧窗口先画上
local idNew = Do.add { dur = 1, make = maker { 'same_a', 'same_b' } }
local ro = Do.update(0.1)
-- 注意：旧窗口每帧都会 spawn 一次（增量重画），所以 spawned=1 是正常的；关键是**新窗口**被拒
ok(ro.dropped == 1 and Do.active() == 1 and Do.peek(idOld) ~= nil and ro.despawned == 0,
  'L5 两个窗口返回同一批 key：新窗口被拒、旧窗口保持且未被误删（否则 render 会互删）',
  ro.spawned .. '/' .. Do.active() .. '/' .. ro.dropped .. '/' .. ro.despawned)
ok(reco.despawnN == 0, 'L6 被拒的新窗口没有 despawn 过（还没画过，不能误删旧窗口的 key）')
-- ⑧-5 不重叠的并发窗口照常共存
local Dn, recn = recorder()
Dn.add { dur = 1, make = maker { 'n1', 'n2' } }
Dn.add { dur = 1, make = maker { 'm1', 'm2' } }
local rn = Dn.update(0.1)
ok(rn.spawned == 2 and Dn.active() == 2 and Dn.dropped() == 0,
  'L7 不重叠的两窗并排 spawn（守卫只拦同 key，不误杀正常并发）', rn.spawned .. '/' .. Dn.active())

----------------------------------------------------------------------------
print(string.format('\n== fx_run_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
