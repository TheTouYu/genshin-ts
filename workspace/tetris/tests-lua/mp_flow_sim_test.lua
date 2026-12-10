--[[==========================================================================
 tests-lua/mp_flow_sim_test.lua —— 多客户端流程仿真器（HANDOFF §1.13 的验收闸门）
 ----------------------------------------------------------------------------
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs flow_sim
 判据：输出全 PASS、退出码 0。

 这个文件补的是 2026-12-09 真机打回暴露的失职点：**从未把 2 个以上客户端串起来跑全流程**。
 结构（一个 lua5.3 进程）：
   服务端 = mp_server_model.lua（1Hz 阶段机 + 变量打包，白盒规格）
   客户端 = **真的 lua/tetris/scr_lobby.lua**（不是手写假客户端），每人一份
   传输   = 假传输：客户端 send(seat 自报) → 服务端；服务端 readFor(玩家) → 客户端读变量
   时间   = 统一的假时钟：服务端每 1s 一拍、客户端每 0.25s 读一次（与 main.lua 的 lobbyTick 同频）

 判定力自证（先复现再修，这是 HANDOFF 要求的顺序）：
   ① v1 语义（2026-12-09 真机那版）必须**复现** P1（SEAT 两次超时回投票循环、到不了 READY）
      与 P3（2 人局只有一人按准备就进 COUNT）。
   ② v11 语义（本机改造版）必须**跑通** VOTE→SEAT→READY→COUNT→PLAY→RUN→SETTLE→VOTE，
      并且 P1 场景（两人抢同一槽）被 SEAT 超时自动补齐救回来。
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local SEAT = load('lua/tetris/core_seatwire.lua')
local LOBBY = load('lua/tetris/view_lobby.lua')
local SCR = load('lua/tetris/scr_lobby.lua')
local SRV = load('tests-lua/mp_server_model.lua')

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
  else
    fail = fail + 1
    print('FAIL ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or ''))
  end
end

-- ===== 假传输 + N 客户端（真的 scr_lobby）=====
local function newSim(opts)
  local sim = { now = 0, serverAcc = 0, serverStep = opts.serverStep or 1,
    clientStep = opts.clientStep or 0.25, clients = {}, logs = {} }
  local server = SRV.new {
    mode = opts.mode,
    seatwire = SEAT,
    players = opts.players or { 5, 6 },
    maxPairs = opts.maxPairs,
    seatKnownAfter = opts.seatKnownAfter,
    log = function(s) sim.logs[#sim.logs + 1] = s end,
  }
  sim.server = server
  function sim:serverT() return server.t end
  function sim:clientSelfNo(id)
    if server.mode == 'v1' then
      if server.t >= (opts.seatKnownAfter or 13) then return id end
      return nil
    end
    return id      -- v11：客户端读 tetris_lobby_me（服务端每拍写），永远知道自己是谁
  end
  function sim:clientSend(id, kind, arg)
    local seatSent = self:clientSelfNo(id)
    return server.send(id, seatSent, kind, arg)
  end
  local function addClient(id)
    local c = { id = id, sent = {}, acted = {}, stages = {}, sawStage = {} }
    local view = LOBBY.new { config = CFG, layers = LAY, kit = VKIT.new { layers = LAY }, copy = CFG.COPY }
    c.ctl = SCR.new {
      seatwire = SEAT, view = view,
      maxPairs = opts.maxPairs,
      read = function() return server:readFor(id) end,
      send = function(kind, arg)
        c.sent[#c.sent + 1] = { kind = kind, arg = arg }
        return sim:clientSend(id, kind, arg)
      end,
      now = function() return sim.now end,
      selfNo = function() return sim:clientSelfNo(id) end,
      log = function(s) sim.logs[#sim.logs + 1] = ('c%d %s'):format(id, s) end,
    }
    sim.clients[#sim.clients + 1] = c
    return c
  end
  for i = 1, #(opts.players or { 5, 6 }) do addClient(opts.players[i]) end
  function sim:step(dt)
    local d = dt or self.clientStep
    self.now = self.now + d
    self.serverAcc = self.serverAcc + d
    while self.serverAcc >= self.serverStep do
      self.serverAcc = self.serverAcc - self.serverStep
      server.tick(self.serverStep)
    end
    for _, c in ipairs(self.clients) do
      local before = c.ctl.stage()
      c.ctl.tick()
      local st = c.ctl.stage()
      if st > 0 then
        if c.stages[#c.stages] ~= st then c.stages[#c.stages + 1] = st end
        if before ~= st then c.acted = {} end
      end
    end
  end
  return sim
end

-- 驱动：按阶段执行"一个真实玩家会做的一步"。cfg:
--   votes[id] = 0/1, skipSeat[id]=true, skipReady[id]=true, skipPlayReady[id]=true,
--   seatSlot[id] = 固定槽号（否则用控制器 defaultSel）
local function drive(sim, cfg, t)
  cfg = cfg or {}
  local srv = sim.server
  local st = srv.stage
  for _, c in ipairs(sim.clients) do
    local id = c.id
    local a = c.acted
    if st == SEAT.STAGE.VOTE and cfg.votes and cfg.votes[id] ~= nil and not a.vote then
      a.vote = true
      c.ctl.vote(cfg.votes[id])
    elseif st == SEAT.STAGE.SEAT and not cfg.skipSeat or (cfg.skipSeat and not cfg.skipSeat[id]) then
      if st == SEAT.STAGE.SEAT and not a.seat then
        a.seat = true
        local slot = cfg.seatSlot and cfg.seatSlot[id]
        if not slot then
          local sel = c.ctl.defaultSel()
          slot = sel
        end
        c.ctl.claim(slot)
      end
    end
    if st == SEAT.STAGE.READY and not a.ready then
      if not (cfg.skipReady and cfg.skipReady[id]) then
        a.ready = true
        local m = c.ctl.model()
        if m and m.me and m.me.spectator == 0 then c.ctl.ready(m.me.pair + 1) end
      end
    end
    if st == SEAT.STAGE.PLAY and not a.playready then
      if not (cfg.skipPlayReady and cfg.skipPlayReady[id]) then
        a.playready = true
        c.ctl.playReady()
      end
    end
    if st == SEAT.STAGE.SETTLE and not a.again and cfg.againId == id then
      a.again = true
      c.ctl.again()
    end
  end
  if st == SEAT.STAGE.RUN and cfg.gameOverAfter and not cfg._over and t >= cfg.gameOverAt then
    cfg._over = true
    srv.setGameOver(true)
  end
end

local function run(sim, seconds, cfg)
  local t = 0
  local steps = math.floor(seconds / sim.clientStep + 0.5)
  for _ = 1, steps do
    sim:step()
    t = t + sim.clientStep
    drive(sim, cfg, t)
  end
  return t
end

local function stages(sim)
  local out = {}
  for _, e in ipairs(sim.server.events) do
    if e.kind:match('^stage%-') then out[#out + 1] = tonumber(e.kind:match('(%d+)$')) end
  end
  return out
end
local function seqHas(seq, list)
  local i = 1
  for _, v in ipairs(seq) do
    if v == list[i] then i = i + 1; if i > #list then return true end end
  end
  return false
end

----------------------------------------------------------------------------
-- ① v1 语义复现 P1：两人抢同一槽 ⇒ SEAT 30s 超时回投票，循环两次以上，永远到不了 READY
----------------------------------------------------------------------------
do
  local sim = newSim { mode = 'v1', players = { 5, 6 }, seatKnownAfter = 13 }
  run(sim, 100, { votes = { [5] = 0, [6] = 1 }, seatSlot = { [5] = 1, [6] = 1 } })
  local srv = sim.server
  ok(srv.stats.seatTimeouts >= 2, 'P1-repro(v1)：SEAT 30s 超时回投票发生 ≥2 次（真机日志同款循环）',
    'timeouts=' .. srv.stats.seatTimeouts)
  ok(srv.stats.nobody >= 1, 'P1-repro(v1)：身份链断时动作被静默丢弃（lobby-action-nobody）',
    'nobody=' .. srv.stats.nobody)
  ok((function()
    for _, s in ipairs(stages(sim)) do if s == SEAT.STAGE.READY then return false end end
    return true
  end)(), 'P1-repro(v1)：100s 内从未进入 READY（主流程走不完）')
  ok(srv.stats.claimOk <= 2, 'P1-repro(v1)：抢槽只成功 ≤2 次（另一人一直抢不到）', srv.stats.claimOk)
end

----------------------------------------------------------------------------
-- ② v11：同样的抢槽场景被「SEAT 超时自动补齐」救回，全流程跑通
----------------------------------------------------------------------------
do
  local sim = newSim { mode = 'v11', players = { 5, 6 }, maxPairs = 1 }
  -- v1.1：<4 人时客户端会拒掉对抗票（P6 防御），所以这里两人都投合作
  run(sim, 100, { votes = { [5] = 0, [6] = 0 }, seatSlot = { [5] = 1, [6] = 1 },
    gameOverAfter = true, gameOverAt = 70, againId = 5 })
  local srv = sim.server
  if os.getenv('MP_FLOW_DEBUG') then print(table.concat(sim.logs, '\n')) end
  local seq = stages(sim)
  ok(seqHas(seq, { 2, 3, 4, 5, 6, 7, 1 }), 'P1-fix(v11)：抢槽后自动补齐 + 全流程 VOTE→SEAT→READY→COUNT→PLAY→RUN→SETTLE→VOTE', table.concat(seq, ','))
  ok(srv.stats.autofill >= 1, 'P1-fix(v11)：SEAT 超时自动补齐真的发生了', srv.stats.autofill)
  ok(srv.stats.nobody == 0, 'P1-fix(v11)：v11 身份走信号来源实体，无动作被丢弃', srv.stats.nobody)
  -- 结算后回大厅：座位与准备清零（设计 §14.5 / §14.1「座位/准备状态由阶段机重置」）
  -- 注意：不能在整段 run 结束时看 seats——重开后玩家会立刻再抢座，座位表又有值。
  -- 直接对 enter() 做单元断言（同一份实现，不靠时序）。
  local s2 = SRV.new { mode = 'v11', seatwire = SEAT, players = { 5, 6 }, maxPairs = 1 }
  s2.seats[1], s2.seats[2] = 5, 6
  s2.ready[1], s2.ready[2] = true, true
  s2.enter(SEAT.STAGE.SETTLE, 'unit')
  s2.enter(SEAT.STAGE.VOTE, 'rematch')
  ok(s2.seats[1] == 0 and s2.seats[2] == 0 and s2.ready[1] == false,
    'P1-fix(v11)：结算后回大厅，座位/准备由阶段机重置')
end

----------------------------------------------------------------------------
-- ③ v1 语义复现 P3：2 人局只有一人按准备就进 COUNT（READY 按对不按人）
----------------------------------------------------------------------------
do
  local sim = newSim { mode = 'v1', players = { 5, 6 }, seatKnownAfter = 0 }
  local srv = sim.server
  -- 直接摆成 READY：两人已就座
  srv.seats[1], srv.seats[2] = 5, 6
  srv.enter(SEAT.STAGE.READY, 'test')
  run(sim, 4, { skipReady = { [6] = true } })
  local p3seq = stages(sim)
  ok(srv.stage == SEAT.STAGE.COUNT or srv.stage == SEAT.STAGE.PLAY,
    'P3-repro(v1)：只有玩家 5 按准备，就进了 COUNT（一人准备就开局）', 'stage=' .. srv.stageName())
  ok(seqHas(p3seq, { 4 }), 'P3-repro(v1)：阶段序列里出现 COUNT（按对判就绪的必然后果）', table.concat(p3seq, ','))
  ok(srv.stats.readyOn == 1, 'P3-repro(v1)：服务端只记了 1 次（按对置位）', srv.stats.readyOn)
end

----------------------------------------------------------------------------
-- ④ v11：逐人就绪——一人准备不进 COUNT，两人都准备才进
----------------------------------------------------------------------------
do
  local sim = newSim { mode = 'v11', players = { 5, 6 }, maxPairs = 1 }
  local srv = sim.server
  srv.seats[1], srv.seats[2] = 5, 6
  srv.enter(SEAT.STAGE.READY, 'test')
  run(sim, 3, { skipReady = { [6] = true } })
  ok(srv.stage == SEAT.STAGE.READY, 'P3-fix(v11)：只一人准备 → 仍停在 READY', srv.stageName())
  ok(srv.ready[1] == true and srv.ready[2] == false, 'P3-fix(v11)：逐人就绪位 = 槽1 真 / 槽2 假')
  local pr = srv.pairReady()
  ok(pr[1] == false, 'P3-fix(v11)：一对两人未都确认 ⇒ 该对未就绪')
  run(sim, 3, {})
  ok(srv.stage == SEAT.STAGE.COUNT, 'P3-fix(v11)：另一人也准备 → 进 COUNT', srv.stageName())
end

----------------------------------------------------------------------------
-- ⑤ v11 完整正常流程（不抢槽）：逐项断言阶段、票数、倒计时、版本、准备/对局闸
--    每次 run 只放行"下一步"的动作（skip 掩码），否则一次 run 会连穿多个阶段，
--    断言读到的阶段就不可解释了。
----------------------------------------------------------------------------
do
  local sim = newSim { mode = 'v11', players = { 5, 6 }, maxPairs = 1 }
  local srv = sim.server
  local noReady = { [5] = true, [6] = true }
  local noPlay = { [5] = true, [6] = true }
  -- VOTE + SEAT：5 投合作、6 投对抗（1:1 平票 → 按合作 N1）；两人各占一槽
  run(sim, 2, { votes = { [5] = 0, [6] = 0 }, seatSlot = { [5] = 1, [6] = 2 },
    skipReady = noReady, skipPlayReady = noPlay })
  ok(srv.stage == SEAT.STAGE.READY, 'flow⑤：票完 → SEAT → 两人各占一槽 → READY', srv.stageName())
  ok(srv.modeVal == 0, 'flow⑤：2 票合作 → 合作模式', srv.modeVal)
  ok(srv.coopVotes == 2 and srv.pvpVotes == 0, 'flow⑤：票数 2:0 已解包', srv.coopVotes .. ':' .. srv.pvpVotes)
  ok(srv.seats[1] == 5 and srv.seats[2] == 6, 'flow⑤：座位表 5/6')
  -- 客户端解包：逐人就绪初始为 false
  local sint, lo, hi = srv.frame()
  local f = SEAT.decode(sint, lo, hi)
  ok(f.pairs[1].rotation == 5 and f.pairs[1].action == 6 and f.pairs[1].filled == true,
    'flow⑤：客户端 decode 出对 1 = P56 且已坐满', tostring(f.pairs[1].tag))
  ok(f.readySlots[1] == false and f.pairs[1].rotReady == false, 'flow⑤：逐人就绪初始 false')
  -- READY：5 先准备，6 不准备 → 仍 READY
  run(sim, 1.5, { skipReady = { [6] = true }, skipPlayReady = noPlay })
  ok(srv.stage == SEAT.STAGE.READY, 'flow⑤：只一半准备仍 READY', srv.stageName())
  local f2sint, f2lo, f2hi = srv.frame()
  local f2 = SEAT.decode(f2sint, f2lo, f2hi)
  ok(f2.readySlots[1] == true and f2.readySlots[2] == false and f2.pairs[1].bothReady == false,
    'flow⑤：逐人就绪位 5=真 / 6=假（客户端可分辨）')
  -- 6 也准备 → COUNT
  run(sim, 1.5, { skipPlayReady = noPlay })
  ok(srv.stage == SEAT.STAGE.COUNT, 'flow⑤：两人都准备 → COUNT', srv.stageName())
  ok(srv.ready[1] and srv.ready[2], 'flow⑤：逐人就绪位两槽都真')
  -- COUNT 3s → PLAY（对局屏准备闸，不是直接 RUN）
  run(sim, 3.5, { skipPlayReady = noPlay })
  ok(srv.stage == SEAT.STAGE.PLAY, 'flow⑤：COUNT 3s → PLAY（准备闸）', srv.stageName())
  -- 只一人 playReady → 仍 PLAY
  run(sim, 1.5, { skipPlayReady = { [6] = true } })
  ok(srv.stage == SEAT.STAGE.PLAY, 'flow⑤：只一人「我准备好了」→ 仍停在 PLAY', srv.stageName())
  -- 两人都 playReady → RUN
  run(sim, 1.5, {})
  ok(srv.stage == SEAT.STAGE.RUN, 'flow⑤：全员准备好 → RUN 正式开打', srv.stageName())
  -- RUN → 主机上报结束 → SETTLE
  srv.setGameOver(true)
  run(sim, 1.5, {})
  ok(srv.stage == SEAT.STAGE.SETTLE, 'flow⑤：本局结束 → SETTLE', srv.stageName())
  -- SETTLE → 再来一局 → VOTE（同一房间重开，设计 §14.5）
  run(sim, 1.5, { againId = 5 })
  ok(srv.stage == SEAT.STAGE.VOTE, 'flow⑤：再来一局 → 回本局大厅 VOTE', srv.stageName())
  ok(srv.seats[1] == 0 and srv.seats[2] == 0, 'flow⑤：重开一局座位已重置')
  -- 客户端每个版本都 ACK 过（真机链路锚）
  local acks = 0
  for _, c in ipairs(sim.clients) do
    for _, m in ipairs(c.sent) do if m.kind == SCR.KIND.ACK then acks = acks + 1 end end
  end
  ok(acks >= 6, 'flow⑤：两个客户端逐版本 ACK（≥6 次）', acks)
end

----------------------------------------------------------------------------
-- ⑥ v11 边界：3 人局（第 3 人观战，不阻塞准备闸）、越界槽、阶段外动作
----------------------------------------------------------------------------
do
  local sim = newSim { mode = 'v11', players = { 5, 6, 7 }, maxPairs = 1 }
  local srv = sim.server
  ok(srv.activePairs() == 1, 'edge⑥：3 人局只开 1 对（第 3 人观战，v1 本机口径）', srv.activePairs())
  local noReady = { [5] = true, [6] = true, [7] = true }
  run(sim, 2, { votes = { [5] = 0, [6] = 0, [7] = 0 },
    seatSlot = { [5] = 1, [6] = 2, [7] = 3 }, skipReady = noReady })
  ok(srv.modeVal == 0, 'edge⑥：3 人局判合作', srv.modeVal)
  ok(srv.stage == SEAT.STAGE.READY, 'edge⑥：坐满后进 READY', srv.stageName())
  ok(srv.seats[3] == 0, 'edge⑥：越界槽 3（>activePairs*2）被拒', srv.seats[3])
  -- 观战者按准备被忽略
  local spectatorReady = srv.send(7, 7, SCR.KIND.READY, 1)
  ok(spectatorReady == false, 'edge⑥：观战者按准备被忽略（不替他人在座的槽置位）')
  -- 阶段外动作：非 SEAT 阶段的 CLAIM 被忽略
  local late = srv.send(5, 5, SCR.KIND.CLAIM, 1)
  ok(late == false, 'edge⑥：非 SEAT 阶段的 CLAIM 被忽略')
  -- 全流程照样能走完（观战者不阻塞准备闸）
  run(sim, 5, {})
  ok(srv.stage == SEAT.STAGE.PLAY or srv.stage == SEAT.STAGE.RUN,
    'edge⑥：观战者不阻塞 → 两人准备+准备闸后进 PLAY/RUN', srv.stageName())
end

----------------------------------------------------------------------------
-- ⑦ v11 准备闸超时：PLAY 120s 没人全准备好 → 回 VOTE（不死锁）
----------------------------------------------------------------------------
do
  local sim = newSim { mode = 'v11', players = { 5, 6 }, maxPairs = 1 }
  local srv = sim.server
  srv.seats[1], srv.seats[2] = 5, 6
  srv.enter(SEAT.STAGE.PLAY, 'test')
  run(sim, 65, { skipPlayReady = { [5] = true, [6] = true } })
  ok(srv.stage == SEAT.STAGE.VOTE, 'gate⑦：准备闸 60s 超时 → 回 VOTE（不死锁）', srv.stageName())
end

----------------------------------------------------------------------------
-- ⑧ 核心位布局自检：逐人就绪位不越界、不串位
----------------------------------------------------------------------------
do
  ok(SEAT.BITS.seat.ready[1] + SEAT.BITS.seat.ready[2] <= SEAT.BITS_MAX,
    'wire⑧：逐人就绪位 [25,29) 在 31 位安全线内')
  local lo = SEAT.packSeat { slot0 = 1, slot1 = 2, stage = 3, version = 9, half = 0, ready = 0x5 }
  local hi = SEAT.packSeat { slot0 = 3, slot1 = 4, stage = 3, version = 9, half = 1, ready = 0xA }
  local d = SEAT.decode(SEAT.packState { stage = 3, version = 9 }, lo, hi)
  ok(d.readySlots[1] == true and d.readySlots[2] == false and d.readySlots[3] == true
    and d.readySlots[4] == false, 'wire⑧：lo.ready=0x5 → 槽1真/槽2假/槽3真/槽4假')
  ok(d.readySlots[5] == false and d.readySlots[6] == true and d.readySlots[7] == false
    and d.readySlots[8] == true, 'wire⑧：hi.ready=0xA → 槽5假/槽6真/槽7假/槽8真')
  ok(d.pairs[1].rotReady == true and d.pairs[1].actReady == false
    and d.pairs[1].bothReady == false, 'wire⑧：对 1 只旋转手准备好了')
end

----------------------------------------------------------------------------
-- ⑨ v1.2 人数规则（2026-12-09 用户裁决：「1v1 是最自然形态」，覆盖旧「对抗最少 4 人」）：
--    2 人投对抗 = 合法 1v1（mode=1、activePairs=2）；3 人仍强制合作（凑不齐两队）。
--    服务端口径不依赖客户端（老客户端/异常包也不能把 3 人局推进对抗）。
----------------------------------------------------------------------------
do
  local srv2 = SRV.new { mode = 'v11', seatwire = SEAT, players = { 5, 6 }, maxPairs = 1 }
  srv2.send(5, 5, SCR.KIND.VOTE, 1)
  srv2.send(6, 6, SCR.KIND.VOTE, 1)
  srv2.tick(1)
  ok(srv2.modeVal == 1, 'pvp2⑨：2 人局对抗 2:0 → mode=1（1v1 合法；旧「<4 强制合作」作废）', tostring(srv2.modeVal))
  ok(srv2.activePairs() == 2, 'pvp2⑨：mode=1 且 2 人 ⇒ activePairs=2（两个 solo 对）', srv2.activePairs())

  local srv3 = SRV.new { mode = 'v11', seatwire = SEAT, players = { 5, 6, 7 }, maxPairs = 1 }
  srv3.send(5, 5, SCR.KIND.VOTE, 1)
  srv3.send(6, 6, SCR.KIND.VOTE, 1)
  srv3.send(7, 7, SCR.KIND.VOTE, 1)
  srv3.tick(1)
  ok(srv3.modeVal == 0, 'pvp3⑨：3 人局对抗 3:0 → 服务端仍判合作（1 对 2 人 + 落单）', tostring(srv3.modeVal))
  local forced = false
  for _, e in ipairs(srv3.events) do
    if e.kind == 'stage-2' and (e.why or '') == 'players-unfit-forced-coop' then forced = true end
  end
  ok(forced, 'pvp3⑨：迁移原因 = players-unfit-forced-coop（屏上据此显示人数不够）')
end

----------------------------------------------------------------------------
-- ⑩ v1.2 1v1 全流程（真 scr_lobby 客户端 ×2）：VOTE(都投对抗) → SEAT(solo 对双填)
--    → READY(逐人对齐) → COUNT → PLAY(准备闸) → RUN → SETTLE → VOTE
----------------------------------------------------------------------------
do
  local sim = newSim { mode = 'v11', players = { 5, 6 }, maxPairs = 1 }
  local srv = sim.server
  local noReady = { [5] = true, [6] = true }
  local noPlay = { [5] = true, [6] = true }
  -- 座位显式指定（两个客户端同拍轮询会同时看到"空房"⇒ 都点 1 号位，第二人 busy）：
  -- P5 点蓝队（槽 1）、P6 点红队（槽 3）——服务端 solo 对会各自把玩家双填进该对两槽。
  run(sim, 4, { votes = { [5] = 1, [6] = 1 }, seatSlot = { [5] = 1, [6] = 3 },
    skipReady = noReady, skipPlayReady = noPlay })
  if os.getenv('MP_FLOW_DEBUG') then print(table.concat(sim.logs, '\n')) end
  ok(srv.modeVal == 1, '1v1⑩：两人都投对抗 → mode=1', srv.modeVal)
  ok(srv.activePairs() == 2, '1v1⑩：activePairs=2（两个 solo 对）', srv.activePairs())
  ok(srv.seats[1] == 5 and srv.seats[2] == 5,
    '1v1⑩：玩家 5 双填对 1 两槽（solo 对，同一玩家号）', tostring(srv.seats[1]) .. ',' .. tostring(srv.seats[2]))
  ok(srv.seats[3] == 6 and srv.seats[4] == 6,
    '1v1⑩：玩家 6 双填对 2 两槽', tostring(srv.seats[3]) .. ',' .. tostring(srv.seats[4]))
  ok(srv.stage == SEAT.STAGE.READY, '1v1⑩：两个 solo 对两人齐 → READY', srv.stageName())
  local sint, lo, hi = srv.frame()
  local f = SEAT.decode(sint, lo, hi)
  ok(f.pairs[1].tag == 'P5' and f.pairs[2].tag == 'P6',
    '1v1⑩：decode 对标签 P5/P6（同一玩家 solo 对不写 P55）',
    tostring(f.pairs[1].tag) .. '/' .. tostring(f.pairs[2].tag))
  run(sim, 1.5, { skipReady = { [6] = true }, skipPlayReady = noPlay })
  ok(srv.stage == SEAT.STAGE.READY, '1v1⑩：只 P5 准备 → 仍 READY', srv.stageName())
  ok(srv.ready[1] == true and srv.ready[2] == true and srv.ready[3] == false,
    '1v1⑩：solo 对两位同翻（P5 那一对 bit0/bit1 都置）')
  run(sim, 1.5, { skipPlayReady = noPlay })
  ok(srv.stage == SEAT.STAGE.COUNT, '1v1⑩：P6 也准备 → COUNT', srv.stageName())
  run(sim, 3.5, { skipPlayReady = noPlay })
  ok(srv.stage == SEAT.STAGE.PLAY, '1v1⑩：COUNT → PLAY（对局屏准备闸）', srv.stageName())
  run(sim, 1.5, { skipPlayReady = { [6] = true } })
  ok(srv.stage == SEAT.STAGE.PLAY, '1v1⑩：只一人「我准备好了」→ 仍 PLAY', srv.stageName())
  run(sim, 1.5, {})
  ok(srv.stage == SEAT.STAGE.RUN, '1v1⑩：两人都准备好 → RUN', srv.stageName())
  srv.setGameOver(true)
  run(sim, 1.5, {})
  ok(srv.stage == SEAT.STAGE.SETTLE, '1v1⑩：本局结束 → SETTLE', srv.stageName())
  run(sim, 1.5, { againId = 5 })
  ok(srv.stage == SEAT.STAGE.VOTE, '1v1⑩：再来一局 → 回大厅 VOTE 且座位重置', srv.stageName())
  ok(srv.seats[1] == 0 and srv.seats[3] == 0, '1v1⑩：重开一局 solo 对座位已重置')
end

----------------------------------------------------------------------------
-- ⑪ v1.3 多人投票回大厅（KIND_LEAVE=10，graph.ts 同口径）：
--    · 阶段门槛：只有 PLAY/COUNT/RUN 可以发起（READY 等阶段直接忽略）
--    · 第一位同意者：写 leaveReq 低 4 位 + 给**其他**玩家中继 tetris_mp_msg kind=22（from=发起者）
--    · 同一人重复按无效（不能自己把自己放回大厅）
--    · 第二位**不同**玩家同意 ⇒ stage=VOTE，mode/票数/座位/就绪/leaveReq 全清
----------------------------------------------------------------------------
do
  local LEAVE = SRV.KIND.LEAVE
  local srv = SRV.new { mode = 'v11', seatwire = SEAT, players = { 5, 6 }, maxPairs = 1 }
  -- 摆一局「1v1 对局中」：mode=1 / 两个 solo 对都坐满且就绪
  srv.modeVal = 1
  srv.seats[1], srv.seats[2] = 5, 5
  srv.seats[3], srv.seats[4] = 6, 6
  srv.ready[1], srv.ready[2], srv.ready[3], srv.ready[4] = true, true, true, true
  srv.playReady[1], srv.playReady[2], srv.playReady[3], srv.playReady[4] = true, true, true, true

  -- 门槛：READY 阶段不允许回大厅（stage 不变、不广播、不记 leaveReq）
  srv.enter(SEAT.STAGE.READY, 'test')
  local gateRejected = srv.send(5, 5, LEAVE, 0)
  -- 进 RUN（对局中）后，A 单独按：只记录 + 中继给 B，不回 VOTE、座位仍在
  srv.enter(SEAT.STAGE.RUN, 'test')
  local first = srv.send(5, 5, LEAVE, 0)
  local relay = srv.mpOut[1] or {}
  ok(gateRejected == false and first == true and srv.stage == SEAT.STAGE.RUN
    and srv.leaveReq == 5 and srv.seats[1] == 5 and #srv.mpOut == 1
    and relay.to == 6 and relay.from == 5 and relay.kind == 22,
    'leave⑪A：单独请求不回 VOTE，B 侧收到 leave-req（kind=22 from=5）；READY 阶段被门槛拒绝',
    'gate=' .. tostring(gateRejected) .. ' stage=' .. srv.stageName()
      .. ' leaveReq=' .. tostring(srv.leaveReq) .. ' out=' .. #srv.mpOut)

  -- 同一人重复按：无效（停在 RUN、leaveReq 不变、不再广播）
  local again5 = srv.send(5, 5, LEAVE, 0)
  ok(again5 == false and srv.stage == SEAT.STAGE.RUN and srv.leaveReq == 5
    and #srv.mpOut == 1 and srv.stats.leaveReqSent == 1,
    'leave⑪C：同一人重复按无效（停在 RUN、不再广播、leaveReq 不变）',
    'stage=' .. srv.stageName() .. ' leaveReq=' .. tostring(srv.leaveReq))

  -- 第二位「不同」玩家同意 ⇒ 回 VOTE，本局状态全清
  local agreed = srv.send(6, 6, LEAVE, 0)
  ok(agreed == true and srv.stage == SEAT.STAGE.VOTE and srv.modeVal == 0
    and srv.leaveReq == 0 and srv.stats.leaveAgreed == 1
    and srv.seats[1] == 0 and srv.seats[2] == 0 and srv.seats[3] == 0 and srv.seats[4] == 0
    and srv.ready[1] == false and srv.ready[3] == false
    and srv.playReady[1] == false and srv.playReady[3] == false
    and srv.coopVotes == 0 and srv.pvpVotes == 0 and srv.votedCount == 0,
    'leave⑪B：第二位不同玩家同意 → 回 VOTE，mode/票数/座位/就绪/leaveReq 全清',
    'stage=' .. srv.stageName() .. ' mode=' .. tostring(srv.modeVal)
      .. ' seats=' .. srv.seats[1] .. ',' .. srv.seats[3])
end

print(string.format('\n== mp_flow_sim_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
