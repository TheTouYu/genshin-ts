--[[==========================================================================
 tests-lua/core_seatwire_test.lua —— 大厅位打包 / 阶段机的 headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs seatwire
 判据：输出全 PASS、退出码 0。

 这份测试的核心是**三个边界用例**（task-4 判据），外加位域相邻性/越界/版本栅栏：
   B1 满员 8 人 + 全员准备 + PLAY：所有字段取最大值 → 往返一致，且相邻字段不串位
   B2 空房 0 人：全零 → 解包不炸，阶段停在 VOTE，且 0 票按 N2 判合作
   B3 中途：8 人满座 → 1 人掉线 → 座位腾空 + 奇数落单进观战席；版本栅栏挡住半帧
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end
local W = load('lua/tetris/core_seatwire.lua')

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
local function eq(a, b) return a == b end

-- 位宽自检：所有字段都在 [0,31) 内且不越界
local function layoutOK(layout)
  local maxEnd = 0
  for name, spec in pairs(layout) do
    if spec[1] < 0 or spec[2] < 1 or spec[1] + spec[2] > W.BITS_MAX then
      return false, name
    end
    if spec[1] + spec[2] > maxEnd then maxEnd = spec[1] + spec[2] end
  end
  return true, maxEnd
end
local okS, maxS = layoutOK(W.BITS.state)
local okA, maxA = layoutOK(W.BITS.seat)
local okG, maxG = layoutOK(W.BITS.assign)
ok(okS and okA and okG, 'L1 三张布局表所有字段都落在 31 位内', tostring(maxS) .. '/' .. tostring(maxA) .. '/' .. tostring(maxG))
ok(maxS <= W.BITS_MAX and maxA <= W.BITS_MAX and maxG <= W.BITS_MAX,
  'L2 SINT 占 ' .. maxS .. ' 位、SEAT 占 ' .. maxA .. ' 位、ASSIGN 占 ' .. maxG .. ' 位（都 ≤31）')

----------------------------------------------------------------------------
-- B1 满员边界：8 人 / 全员准备 / PLAY / 倒计时 0 / 版本回绕到 31
----------------------------------------------------------------------------
local S_FULL = { stage = W.STAGE.PLAY, mode = 1, coopVotes = 8, pvpVotes = 7,
  players = 8, readyMask = 15, secondsLeft = 60, version = 31 }
local wFull = W.packState(S_FULL)
local d = W.unpackState(wFull)
local fullOK = true
for k, v in pairs(S_FULL) do if d[k] ~= v then fullOK = false print('  差异 ' .. k .. ': ' .. tostring(d[k])) end end
ok(fullOK, 'B1a 满员边界：每个字段取上位值 → 打包/解包往返一致', wFull)
ok(wFull > 0 and wFull < 2147483648, 'B1b 满员值仍是正数（没顶到符号位）', wFull)

-- 相邻字段不串位：左字段拉满、右字段置 1
local probe = W.packState { stage = 5, mode = 1, version = 0 }
local up = W.unpackState(probe)
ok(up.stage == 5 and up.mode == 1 and up.coopVotes == 0 and up.pvpVotes == 0
  and up.players == 0 and up.readyMask == 0 and up.secondsLeft == 0 and up.version == 0,
  'B1c 串位检查：stage 拉满 + mode=1 时其它字段仍为 0', string.format('%d/%d/%d', up.stage, up.mode, up.coopVotes))
local probe2 = W.packState { coopVotes = 8 }
local up2 = W.unpackState(probe2)
ok(up2.coopVotes == 8 and up2.pvpVotes == 0 and up2.players == 0 and up2.stage == 0,
  'B1d 串位检查：coopVotes 拉满不吃掉 pvpVotes/players', string.format('%d/%d/%d', up2.coopVotes, up2.pvpVotes, up2.players))

-- 满座座位表
local seats8 = { 1, 2, 3, 4, 5, 6, 7, 8 }
local lo = W.packSeat { slot0 = seats8[1], slot1 = seats8[2], slot2 = seats8[3], slot3 = seats8[4],
  stage = W.STAGE.PLAY, version = 31, half = 0 }
local hi = W.packSeat { slot0 = seats8[5], slot1 = seats8[6], slot2 = seats8[7], slot3 = seats8[8],
  stage = W.STAGE.PLAY, version = 31, half = 1 }
ok(W.unpackSeat(lo).slot3 == 4 and W.unpackSeat(hi).slot3 == 8 and W.unpackSeat(hi).half == 1,
  'B1e 座位表两半各装 4 槽：低半 1/2/3/4、高半 5/6/7/8',
  W.unpackSeat(lo).slot3 .. '/' .. W.unpackSeat(hi).slot3)
ok(W.sameFrame(wFull, lo, hi), 'B1f 版本栅栏：stage/version 相同的三份 int 判为同一帧')

local frame = W.decode(wFull, lo, hi)
ok(frame.pairs[1].tag == 'P12' and frame.pairs[4].tag == 'P78',
  'B1g 解码出对标签 P12/P34/P56/P78（升序拼接）', tostring(frame.pairs[1].tag) .. ',' .. tostring(frame.pairs[4].tag))
local as = W.assignFor(frame, 4, { 0, 0, 1, 1 })
ok(as.pair == 1 and as.role == 1 and as.mate == 3 and as.team == 0 and as.spectator == 0,
  'B1h 4 号玩家 → 对 2 的行动手（槽 4 = 偶数槽）、队友 3 号、蓝队',
  string.format('pair=%d role=%d mate=%d team=%d', as.pair, as.role, as.mate, as.team))
local as8 = W.assignFor(frame, 8, { 0, 0, 1, 1 })
ok(as8.pair == 3 and as8.role == 1 and as8.team == 1,
  'B1i 8 号玩家 → 对 4 的行动手、红队', string.format('pair=%d role=%d team=%d', as8.pair, as8.role, as8.team))
local asX = W.assignFor(frame, 99, {})
ok(asX.spectator == 1 and asX.pair == 0, 'B1j 不在座位上的人 → 观战标记')

----------------------------------------------------------------------------
-- B2 空房边界：0 人 / 0 票 / 一切为零
----------------------------------------------------------------------------
local w0 = W.packState {}
ok(w0 == 0, 'B2a 空状态打包 = 0', w0)
local z = W.unpackState(0)
ok(z.stage == 0 and z.players == 0 and z.version == 0, 'B2b 解包全零不炸（stage=0 表示"还没开局"）')
local zf = W.decode(0, 0, 0)
ok(zf.pairs[1].tag == nil and zf.pairs[1].filled == false, 'B2c 空房没有对标签（不显示 P00）')
-- N2：0 票 → 合作
local ev = W.next({ stage = W.STAGE.VOTE, votes = { coop = 0, pvp = 0 }, t = 0 }, { dt = 20 })
ok(ev.stage == W.STAGE.SEAT and ev.mode == 0 and ev.why == 'tie-or-empty->coop',
  'B2d N2：20s 到且 0 票 → 进座位阶段、判合作', ev.why)
-- 8 人上限之外的越界必须报错（不静默截断）
local okErr = pcall(function() W.packState { players = 16 } end)
local okErr2 = pcall(function() W.packState { players = 9 } end)
ok(okErr == false and okErr2 == false, 'B2e 越界（人数 16 / 9 超出 4 位能表达的 0..8 也要拦）→ 打包直接报错')

----------------------------------------------------------------------------
-- B3 中途边界：满座 → 掉线 → 奇数落单 → 半帧被版本栅栏挡住
----------------------------------------------------------------------------
local slots8 = { 1, 2, 3, 4, 5, 6, 7, 8 }
local afterLeave = W.leaveSlot(slots8, 6)
ok(afterLeave[6] == 0 and afterLeave[5] == 5 and afterLeave[7] == 7,
  'B3a 6 号掉线 → 只腾空他那一槽，别人不动', table.concat(afterLeave, ','))
local demoted, who = W.demoteOdd(afterLeave, { 1, 2, 3, 4, 5, 7, 8 })
ok(who == 8 and demoted[8] == 0, 'B3b 奇数落单：玩家号最大的 8 号被移出对槽（N5）', tostring(who))
local demoted2 = W.demoteOdd(demoted, { 1, 2, 3, 4, 5, 7 })
ok(demoted2[8] == 0, 'B3c 已经是偶数就不动座位')
-- 版本栅栏：座位半帧的 version/stage 与状态 int 不同 ⇒ 判为不同帧
local staleSeat = W.packSeat { slot0 = 1, slot1 = 2, stage = W.STAGE.READY, version = 30, half = 0 }
ok(W.sameFrame(wFull, staleSeat, nil) == false,
  'B3d 半帧（座位 version 旧 1 拍）被版本栅栏挡下，客户端等下一拍再组装')
local goodSeat = W.packSeat { slot0 = 1, slot1 = 2, stage = W.STAGE.PLAY, version = 31, half = 0 }
ok(W.sameFrame(wFull, goodSeat, nil) == true, 'B3e 同一拍的三份 int 通过栅栏')

----------------------------------------------------------------------------
-- 阶段机：N1 平票 / N2 零票 / N6 准备超时 / 全就绪 / 强制开始 / 倒计时
----------------------------------------------------------------------------
local tie = W.next({ stage = W.STAGE.VOTE, votes = { coop = 3, pvp = 3 }, t = 19 }, { dt = 1 })
ok(tie.stage == W.STAGE.VOTE and tie.t == 0 and tie.why == 'tie-hold',
  'N1 平票 3:3 → 不裁决（tie-hold：保持 VOTE、清零阶段计时）', tie.why)
local tieFix = W.next({ stage = W.STAGE.VOTE, votes = { coop = 4, pvp = 3 }, t = 19 }, { dt = 1 })
ok(tieFix.stage == W.STAGE.SEAT and tieFix.mode == 0,
  'N1c 平票后有人改票（4:3）→ 按多数决进座位、判合作', tieFix.why)
local pvp = W.next({ stage = W.STAGE.VOTE, votes = { coop = 2, pvp = 4 }, t = 19 }, { dt = 1 })
ok(pvp.stage == W.STAGE.SEAT and pvp.mode == 1, 'N1b 多数决 4:2 → 对抗', pvp.why)
local waiting = W.next({ stage = W.STAGE.VOTE, votes = { coop = 2, pvp = 1 }, t = 3 }, { dt = 1 })
ok(waiting.stage == W.STAGE.VOTE and waiting.t == 4, 'N2b 20s 没到就继续等（t 累加）', waiting.t)
local seatDone = W.next({ stage = W.STAGE.SEAT, seatsFilled = 4, t = 2 }, { dt = 1 })
ok(seatDone.stage == W.STAGE.READY, '座位齐 4 对 → 进准备阶段', seatDone.why)
local seatTimeout = W.next({ stage = W.STAGE.SEAT, seatsFilled = 2, t = 29 }, { dt = 1 })
ok(seatTimeout.stage == W.STAGE.VOTE, '座位 30s 未齐 → 回投票阶段', seatTimeout.why)
local allReady = W.next({ stage = W.STAGE.READY, ready = { true, true, true, true }, t = 2 }, { dt = 1 })
ok(allReady.stage == W.STAGE.COUNT, '全员就绪 → 进 3 秒倒计时', allReady.why)
-- 4 人局（2 对）：写死"4 对都齐"会让这一局永远进不了准备阶段
local twoPairs = W.next({ stage = W.STAGE.READY, activePairs = 2,
  ready = { true, true, false, false }, t = 2 }, { dt = 1 })
ok(twoPairs.stage == W.STAGE.COUNT, '4 人局（activePairs=2）两对就绪 → 开倒计时（不要求空的第 3/4 对）', twoPairs.why)
local twoSeats = W.next({ stage = W.STAGE.SEAT, activePairs = 2, seatsFilled = 2, t = 2 }, { dt = 1 })
ok(twoSeats.stage == W.STAGE.READY, '4 人局 2 对坐满 → 进准备（不是等 4 对）', twoSeats.why)
local force = W.next({ stage = W.STAGE.READY, ready = { true, false, false, false }, t = 2 }, { dt = 1, forceStart = true })
ok(force.stage == W.STAGE.COUNT and force.why == 'force-start', 'N6 房主强制开始（不必全员就绪）', force.why)
local readyTimeout = W.next({ stage = W.STAGE.READY, ready = { true, false, false, false }, t = 59 }, { dt = 1 })
ok(readyTimeout.stage == W.STAGE.VOTE and readyTimeout.why == 'ready-timeout->vote',
  'N6 准备 60s 超时 → 回投票', readyTimeout.why)
local count = W.next({ stage = W.STAGE.COUNT, t = 2 }, { dt = 1 })
ok(count.stage == W.STAGE.PLAY and count.why == 'countdown-done', '倒计时 3s 结束 → 开局')
local count2 = W.next({ stage = W.STAGE.COUNT, t = 1 }, { dt = 1 })
ok(count2.stage == W.STAGE.COUNT and count2.t == 2, '倒计时未到不提前开局', count2.t)

-- 轮询/时限常量是设计稿 v7 §14 的数字（改这里等于改规则，要同步文档）
ok(W.TIME.VOTE == 20 and W.TIME.READY == 60 and W.TIME.COUNT == 3 and W.TIME.POLL == 1,
  'C1 时限常量 = 20s 投票（2026-12-08 用户改）/ 60s 准备 / 3s 倒计时 / 1s 轮询', string.format('%d/%d/%d/%d',
    W.TIME.VOTE, W.TIME.READY, W.TIME.COUNT, W.TIME.POLL))

----------------------------------------------------------------------------
print(string.format('\n== core_seatwire_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
