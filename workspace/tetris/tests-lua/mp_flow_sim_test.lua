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
   ③ v1.4（⑫–⑭）补 2026-12-10 真机反馈两条：平票不自动开局（⑫）；全员 ACK 才开投票
      倒计时 + waitT 60 拍兜底（⑬）；未开局前新人进场回 VOTE（⑭）。客户端 ACK 不需要仿真器
      额外加：真实 scr_lobby 每次版本变化自动补一次 ACK（v1.4 服务端幂等）。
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
  -- v1.4：仿真中途「玩家实体进场」（客户端还没载入）与「客户端载入完成」（会自动 ACK）
  function sim:addPlayerOnly(id) server.addPlayer(id) end
  function sim:addClientFor(id) return addClient(id) end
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
  -- ⚠ v1.4（2026-12-10）起 M.next 的平票语义改成 tie-hold（不裁决）⇒ 本条 P1 复现改用
  -- 「两人都投合作」（不再靠 1:1 平票进 SEAT）；复现目标不变：抢同一槽 → SEAT 30s 超时 → 回投票。
  run(sim, 130, { votes = { [5] = 0, [6] = 0 }, seatSlot = { [5] = 1, [6] = 1 } })
  local srv = sim.server
  ok(srv.stats.seatTimeouts >= 2, 'P1-repro(v1)：SEAT 30s 超时回投票发生 ≥2 次（真机日志同款循环）',
    'timeouts=' .. srv.stats.seatTimeouts)
  ok(srv.stats.nobody >= 1, 'P1-repro(v1)：身份链断时动作被静默丢弃（lobby-action-nobody）',
    'nobody=' .. srv.stats.nobody)
  ok((function()
    for _, s in ipairs(stages(sim)) do if s == SEAT.STAGE.READY then return false end end
    return true
  end)(), 'P1-repro(v1)：130s 内从未进入 READY（主流程走不完）')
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
  -- 第一位重开同意由 cfg.againId 注入，第二位显式同意后才进入 PLAY。
  srv.send(6, 6, SCR.KIND.AGAIN, 0)
  run(sim, 1, { skipPlayReady = { [5] = true, [6] = true } })
  if os.getenv('MP_FLOW_DEBUG') then print(table.concat(sim.logs, '\n')) end
  local seq = stages(sim)
  ok(seqHas(seq, { 2, 3, 4, 5, 6, 7, 5 }), 'P1-fix(v11)：抢槽后自动补齐 + 全流程含 SETTLE 全员同意重开回 PLAY', table.concat(seq, ','))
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
  -- SETTLE → AGAIN 需全员同意，保留本局 mode/seats 进入 PLAY 准备闸。
  run(sim, 1.5, { againId = 5 })
  ok(srv.stage == SEAT.STAGE.SETTLE, 'flow⑤：仅一人同意重开仍停在 SETTLE', srv.stageName())
  ok(srv.seats[1] == 5 and srv.seats[2] == 6 and srv.modeVal == 0,
    'flow⑤：等待全员同意期间保留座位与模式')
  srv.send(6, 6, SCR.KIND.AGAIN, 0)
  run(sim, 1.5, { skipPlayReady = noPlay })
  ok(srv.stage == SEAT.STAGE.PLAY, 'flow⑤：全员同意重开 → PLAY 准备闸', srv.stageName())
  ok(srv.seats[1] == 5 and srv.seats[2] == 6 and srv.modeVal == 0,
    'flow⑤：重开保留原座位与模式')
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
  -- v1.4：VOTE 推进前要求全员 ACK（客户端进大厅载入完成即发）——这里直接补两端的回执
  srv2.ack(5)
  srv2.ack(6)
  -- 模拟上轮合作座位残留：两名玩家已占满同一对，切换 1v1 必须清空并重排。
  srv2.seats[1], srv2.seats[2] = 5, 6
  srv2.send(5, 5, SCR.KIND.VOTE, 1)
  srv2.send(6, 6, SCR.KIND.VOTE, 1)
  srv2.tick(1)
  ok(srv2.modeVal == 1, 'pvp2⑨：2 人局对抗 2:0 → mode=1（1v1 合法；旧「<4 强制合作」作废）', tostring(srv2.modeVal))
  ok(srv2.activePairs() == 2, 'pvp2⑨：mode=1 且 2 人 ⇒ activePairs=2（两个 solo 对）', srv2.activePairs())
  ok(srv2.stage == SEAT.STAGE.SEAT and srv2.seats[1] == 0 and srv2.seats[2] == 0,
    'pvp2⑨：切换 1v1 清空上一轮合作座位', srv2.stageName())
  srv2.tick(1)
  ok(srv2.stage == SEAT.STAGE.READY and srv2.seats[1] == 5 and srv2.seats[2] == 5
    and srv2.seats[3] == 6 and srv2.seats[4] == 6,
    'pvp2⑨：残留合作座位重排成两个 solo 对并进入 READY',
    srv2.stageName() .. ' slots=' .. table.concat(srv2.seats, ','))

  local srv3 = SRV.new { mode = 'v11', seatwire = SEAT, players = { 5, 6, 7 }, maxPairs = 1 }
  srv3.ack(5)
  srv3.ack(6)
  srv3.ack(7)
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
  ok(srv.stage == SEAT.STAGE.SETTLE, '1v1⑩：仅一人同意重开仍停在 SETTLE', srv.stageName())
  ok(srv.seats[1] == 5 and srv.seats[2] == 5 and srv.seats[3] == 6 and srv.seats[4] == 6,
    '1v1⑩：等待同意期间保留 solo 对座位')
  srv.send(6, 6, SCR.KIND.AGAIN, 0)
  run(sim, 1.5, { skipPlayReady = noPlay })
  ok(srv.stage == SEAT.STAGE.PLAY, '1v1⑩：全员同意重开 → PLAY 准备闸', srv.stageName())
  ok(srv.seats[1] == 5 and srv.seats[2] == 5 and srv.seats[3] == 6 and srv.seats[4] == 6,
    '1v1⑩：重开保留 solo 对座位')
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
  local REJECT = SRV.KIND.LEAVE_REJECT
  local CANCEL = SRV.KIND.LEAVE_CANCEL
  local srv = SRV.new { mode = 'v11', seatwire = SEAT, players = { 5, 6 }, maxPairs = 1 }
  -- 摆一局「1v1 对局中」：mode=1 / 两个 solo 对都坐满且就绪
  srv.modeVal = 1
  srv.seats[1], srv.seats[2] = 5, 5
  srv.seats[3], srv.seats[4] = 6, 6
  srv.ready[1], srv.ready[2], srv.ready[3], srv.ready[4] = true, true, true, true
  srv.playReady[1], srv.playReady[2], srv.playReady[3], srv.playReady[4] = true, true, true, true

  -- 门槛：READY 阶段不允许回大厅（stage 不变、不广播、不记位图）
  srv.enter(SEAT.STAGE.READY, 'test')
  local gateRejected = srv.send(5, 5, LEAVE, 0)
  -- 进 RUN 后，5 单独同意：置同意位 bit4（16）+ 中继给 6，不回 VOTE
  srv.enter(SEAT.STAGE.RUN, 'test')
  local first = srv.send(5, 5, LEAVE, 0)
  local relay = srv.mpOut[1] or {}
  ok(gateRejected == false and first == true and srv.stage == SEAT.STAGE.RUN
    and srv.leaveReq == 16 and srv.seats[1] == 5 and #srv.mpOut == 1
    and relay.to == 6 and relay.from == 5 and relay.kind == 22,
    'leave⑪A：单独同意（位图 bit4=16）不回 VOTE，B 侧收到 leave-req（kind=22 from=5）；READY 阶段被门槛拒绝',
    'gate=' .. tostring(gateRejected) .. ' stage=' .. srv.stageName()
      .. ' leaveReq=' .. tostring(srv.leaveReq) .. ' out=' .. #srv.mpOut)

  -- 2 人局「超过半数」：1/2 票 = 1*2>2 为假 ⇒ 不通过（少数服从多数要求 >50%）
  srv.tick(1)
  ok(srv.leaveCount == 1 and srv.stage == SEAT.STAGE.RUN,
    'leave⑪B：2 人局 1/2 同意未过半（1*2>2 为假），仍停在对局',
    'count=' .. tostring(srv.leaveCount) .. ' stage=' .. srv.stageName())

  -- 同一人重复同意：无效（位图已置，不再广播）
  local again5 = srv.send(5, 5, LEAVE, 0)
  ok(again5 == false and srv.leaveReq == 16 and #srv.mpOut == 1,
    'leave⑪C：同一人重复同意无效（位图不变、不再广播）',
    'leaveReq=' .. tostring(srv.leaveReq))

  -- 第二人同意：只置位（bit5=32 ⇒ 48），回 VOTE 留给 tick
  local agreed6 = srv.send(6, 6, LEAVE, 0)
  ok(agreed6 == true and srv.leaveReq == 48 and srv.stage == SEAT.STAGE.RUN,
    'leave⑪D：第二人同意只置位（leaveReq=48），本拍仍在对局',
    'leaveReq=' .. tostring(srv.leaveReq))
  srv.tick(1)
  ok(srv.stage == SEAT.STAGE.VOTE and srv.leaveReq == 0 and srv.leaveCount == 0
    and srv.stats.leaveAgreed == 1 and srv.modeVal == 0
    and srv.seats[1] == 0 and srv.seats[3] == 0
    and srv.ready[1] == false and srv.playReady[1] == false,
    'leave⑪E：2/2 同意（2*2>2）⇒ tick 当拍回 VOTE，mode/座位/位图全清',
    'stage=' .. srv.stageName() .. ' leaveReq=' .. tostring(srv.leaveReq))

  -- ⑪F：3 人局 2/3 同意 = 4>3 ⇒ 通过（真正的"超过半数"，不是"全员"也不是"第二位即通过"）
  local srv3 = SRV.new { mode = 'v11', seatwire = SEAT, players = { 1, 2, 3 }, maxPairs = 1 }
  srv3.enter(SEAT.STAGE.RUN, 'test')
  srv3.send(1, 1, LEAVE, 0)
  srv3.send(2, 2, LEAVE, 0)
  srv3.tick(1)
  ok(srv3.stage == SEAT.STAGE.VOTE,
    'leave⑪F：3 人局 2/3 同意（4>3）⇒ 回 VOTE（少数服从多数）',
    'stage=' .. srv3.stageName() .. ' count=' .. tostring(srv3.leaveCount))

  -- ⑪G：3 人局 1/3 同意不够 ⇒ 停在原阶段
  local srv4 = SRV.new { mode = 'v11', seatwire = SEAT, players = { 1, 2, 3 }, maxPairs = 1 }
  srv4.enter(SEAT.STAGE.RUN, 'test')
  srv4.send(1, 1, LEAVE, 0)
  srv4.tick(1)
  ok(srv4.stage == SEAT.STAGE.RUN and srv4.leaveCount == 1,
    'leave⑪G：3 人局 1/3 同意（2>3 为假）不够，仍在对局',
    'stage=' .. srv4.stageName())

  -- ⑪H：3 人局拒绝过半（2/3 = 4>3）⇒ 请求作废，两个位图清空
  local srv5 = SRV.new { mode = 'v11', seatwire = SEAT, players = { 1, 2, 3 }, maxPairs = 1 }
  srv5.enter(SEAT.STAGE.RUN, 'test')
  srv5.send(1, 1, LEAVE, 0)
  srv5.send(2, 2, REJECT, 0)
  srv5.send(3, 3, REJECT, 0)
  srv5.tick(1)
  ok(srv5.stage == SEAT.STAGE.RUN and srv5.leaveReq == 0 and srv5.leaveRej == 0
    and (srv5.stats.leaveRejected or 0) == 1,
    'leave⑪H：拒绝 2/3 过半（4>3）⇒ 请求作废（两位图清空、阶段不变）',
    'stage=' .. srv5.stageName() .. ' req=' .. tostring(srv5.leaveReq)
      .. ' rej=' .. tostring(srv5.leaveRej))

  -- ⑪I：换票 —— 先拒绝再同意，拒绝位被清、同意位置上
  local srv6 = SRV.new { mode = 'v11', seatwire = SEAT, players = { 1, 2 }, maxPairs = 1 }
  srv6.enter(SEAT.STAGE.RUN, 'test')
  srv6.send(1, 1, LEAVE, 0)
  srv6.send(2, 2, REJECT, 0)
  srv6.send(2, 2, LEAVE, 0)
  ok(srv6.leaveRej == 0 and srv6.leaveReq == 3,
    'leave⑪I：换票（拒绝→同意）清掉拒绝位、置上同意位',
    'req=' .. tostring(srv6.leaveReq) .. ' rej=' .. tostring(srv6.leaveRej))

  -- ⑪J：4 人局 2/2 同意 = 4>4 为假 ⇒ 不通过（"超过"半数不是"达到"半数）
  local srv7 = SRV.new { mode = 'v11', seatwire = SEAT, players = { 1, 2, 3, 4 }, maxPairs = 1 }
  srv7.enter(SEAT.STAGE.RUN, 'test')
  srv7.send(1, 1, LEAVE, 0)
  srv7.send(2, 2, LEAVE, 0)
  srv7.tick(1)
  ok(srv7.stage == SEAT.STAGE.RUN,
    'leave⑪J：4 人局 2/4 同意（4>4 为假）不算过半，仍在对局',
    'stage=' .. srv7.stageName())
  srv7.send(3, 3, LEAVE, 0)
  srv7.tick(1)
  ok(srv7.stage == SEAT.STAGE.VOTE,
    'leave⑪K：4 人局 3/4 同意（6>4）⇒ 回 VOTE',
    'stage=' .. srv7.stageName())

  -- ⑪L（v2.1）：SETTLE 阶段也能发起。
  srv.enter(SEAT.STAGE.SETTLE, 'test')
  local settleReq = srv.send(5, 5, LEAVE, 0)
  ok(settleReq == true and srv.leaveReq == 16 and srv.stage == SEAT.STAGE.SETTLE,
    'leave⑪L：SETTLE 阶段可发起回大厅投票（结算退出也走投票）',
    'stage=' .. srv.stageName())

  -- ⑪M（v2.3）：kind=12 撤回 —— 清两个位图、阶段不变。
  local canceled = srv.send(6, 6, CANCEL, 0)
  ok(canceled == true and srv.leaveReq == 0 and srv.leaveRej == 0
    and srv.stage == SEAT.STAGE.SETTLE,
    'leave⑪M：kind=12 撤回清空位图（阶段保持 SETTLE）',
    'stage=' .. srv.stageName() .. ' req=' .. tostring(srv.leaveReq))
  local cancelAgain = srv.send(6, 6, CANCEL, 0)
  ok(cancelAgain == false, 'leave⑪N：无请求时 kind=12 幂等返回 false（不报错）',
    'ret=' .. tostring(cancelAgain))
end

----------------------------------------------------------------------------
-- ⑫ v1.4 目标 1：平票不自动开局（真 scr_lobby 客户端 ×2，2026-12-10 真机反馈 bug ①）
--    旧行为：2 人各投不同 → allVoted 一成立就 tie→coop 裁决、直接进 SEAT。
--    新行为：平票（coopVotes==pvpVotes 且票和>0）不推进；倒计时到点只重计倒计时、票保留；
--           改票破平后按新票数裁决。客户端 ACK 由 scr_lobby「版本变化补一次」自动发出。
----------------------------------------------------------------------------
do
  local sim = newSim { mode = 'v11', players = { 5, 6 }, maxPairs = 1 }
  local srv = sim.server
  run(sim, 1.5, { votes = { [5] = 0, [6] = 1 } })
  if os.getenv('MP_FLOW_DEBUG') then print(table.concat(sim.logs, '\n')) end
  ok(srv.stage == SEAT.STAGE.VOTE, 'tie⑫：1:1 平票停在 VOTE（旧版立刻按合作进 SEAT）', srv.stageName())
  ok(srv.coopVotes == 1 and srv.pvpVotes == 1, 'tie⑫：票数解包 1:1',
    (srv.coopVotes or '?') .. ':' .. (srv.pvpVotes or '?'))
  ok(srv.modeVal == 0, 'tie⑫：平票未裁决（没写 mode）', srv.modeVal)
  -- 倒计时走到 20s 到点：只重计倒计时，票一律保留
  run(sim, 18.5, {})
  ok(srv.stage == SEAT.STAGE.VOTE, 'tie⑫：倒计时到点仍停在 VOTE', srv.stageName())
  ok(srv.secondsLeft == SEAT.TIME.VOTE, 'tie⑫：到点后 left 重置回 20（不是按合作开局）',
    srv.secondsLeft)
  ok(srv.coopVotes == 1 and srv.pvpVotes == 1, 'tie⑫：平票挂起后票保留（玩家可改票）',
    (srv.coopVotes or '?') .. ':' .. (srv.pvpVotes or '?'))
  ok(srv.stats.tieWait == 1, 'tie⑫：平票重计倒计时真的发生（stats.tieWait=1）', srv.stats.tieWait)
  -- 其中一人改票 → 不再平票 → 按新票数推进
  local c6 = sim.clients[2]
  c6.ctl.vote(0)
  run(sim, 1.5, {})
  ok(srv.stage == SEAT.STAGE.SEAT, 'tie⑫：改票破平后推进到 SEAT', srv.stageName())
  ok(srv.modeVal == 0, 'tie⑫：2:0 合作票 → mode=0（裁决按改后票数）', srv.modeVal)
end

----------------------------------------------------------------------------
-- ⑬ v1.4 目标 2：全员 ACK 才开投票倒计时（真机反馈 bug ②：移动端载入 20~40s）
--    b) 2 人只有 1 人 ACK → VOTE 不推进、left 不变；第二人 ACK 后才开始倒计时。
--    d) waitT>=60 兜底：一人 ACK、另一人永不 ACK → 60 拍后放行（不卡死）。
----------------------------------------------------------------------------
do
  -- b) 半到齐：模型直驱（真实链路里 ACK 由 scr_lobby 版本变化自动发）
  local srv = SRV.new { mode = 'v11', seatwire = SEAT, players = { 5, 6 }, maxPairs = 1 }
  srv.ack(5)                                   -- 只有 PC 端载入完成
  srv.tick(1)
  ok(srv.stage == SEAT.STAGE.VOTE and srv.secondsLeft == SEAT.TIME.VOTE
    and srv.waitT == 1,
    'ack⑬b：只 1 人 ACK → VOTE 不推进、left 保持 20、waitT=1',
    srv.stageName() .. ' left=' .. tostring(srv.secondsLeft) .. ' waitT=' .. tostring(srv.waitT))
  for _ = 1, 5 do srv.tick(1) end
  ok(srv.stage == SEAT.STAGE.VOTE and srv.secondsLeft == SEAT.TIME.VOTE and srv.waitT == 6,
    'ack⑬b：等 6 拍仍不推进（倒计时原地）',
    srv.stageName() .. ' left=' .. tostring(srv.secondsLeft) .. ' waitT=' .. tostring(srv.waitT))
  srv.ack(6)                                   -- 移动端载入完成
  srv.tick(1)
  ok(srv.stage == SEAT.STAGE.VOTE and srv.secondsLeft == SEAT.TIME.VOTE - 1 and srv.waitT == 0,
    'ack⑬b：第二人 ACK 后开始倒计时（left 20→19）',
    srv.stageName() .. ' left=' .. tostring(srv.secondsLeft) .. ' waitT=' .. tostring(srv.waitT))

  -- d) 兜底：一人 ACK、另一人永不 ACK
  local srv2 = SRV.new { mode = 'v11', seatwire = SEAT, players = { 5, 6 }, maxPairs = 1 }
  srv2.ack(5)
  for _ = 1, 60 do srv2.tick(1) end
  ok(srv2.stage == SEAT.STAGE.VOTE and srv2.secondsLeft == SEAT.TIME.VOTE
    and srv2.waitT == 60 and srv2.stats.ackTimeout == 0,
    'ack⑬d：等满 60 拍：仍停 VOTE、left 保持 20、waitT=60、未提前放行',
    srv2.stageName() .. ' left=' .. tostring(srv2.secondsLeft) .. ' waitT=' .. tostring(srv2.waitT))
  srv2.tick(1)
  ok(srv2.stats.ackTimeout == 1 and srv2.stage == SEAT.STAGE.VOTE
    and srv2.secondsLeft == SEAT.TIME.VOTE - 1,
    'ack⑬d：第 61 拍兜底视为到齐 → 开始倒计时（不卡死）',
    srv2.stageName() .. ' left=' .. tostring(srv2.secondsLeft)
      .. ' timeouts=' .. tostring(srv2.stats.ackTimeout))
end

----------------------------------------------------------------------------
-- ⑭ v1.4 目标 2 后半：未开局前新人回 VOTE（模拟移动端晚加载，实体先到、客户端后到）
--    2 人已投票进 SEAT、座位已认领 → 第 3 人实体进场 ⇒ 整局重置回 VOTE（票/座位清空）；
--    此时门闩等新人的 ACK（waitT 重新累加、left 保持 20）→ 新客户端载入完成才重新倒计时。
----------------------------------------------------------------------------
do
  local sim = newSim { mode = 'v11', players = { 5, 6 }, maxPairs = 1 }
  local srv = sim.server
  run(sim, 1.5, { votes = { [5] = 1, [6] = 1 }, seatSlot = { [5] = 1, [6] = 3 } })
  ok(srv.stage == SEAT.STAGE.SEAT and srv.modeVal == 1,
    'newcomer⑭：2 人投对抗 → SEAT（1v1 两个 solo 对）',
    srv.stageName() .. ' mode=' .. tostring(srv.modeVal))
  ok(srv.seats[1] == 5 and srv.seats[2] == 5 and srv.seats[3] == 6 and srv.seats[4] == 6,
    'newcomer⑭：座位已认领（重置前有东西可清）',
    table.concat({ srv.seats[1], srv.seats[2], srv.seats[3], srv.seats[4] }, ','))
  ok(srv.pvpVotes == 2, 'newcomer⑭：重置前票数=2（对抗票）', tostring(srv.pvpVotes))
  -- 移动端：实体进场（客户端尚未载入，不会 ACK）
  sim:addPlayerOnly(7)
  run(sim, 1, {})
  ok(srv.stage == SEAT.STAGE.VOTE, 'newcomer⑭：新人进场 → 整局重置回 VOTE', srv.stageName())
  ok(srv.seats[1] == 0 and srv.seats[2] == 0 and srv.seats[3] == 0 and srv.seats[4] == 0,
    'newcomer⑭：座位清空', table.concat({ srv.seats[1], srv.seats[2], srv.seats[3], srv.seats[4] }, ','))
  ok(srv.coopVotes == 0 and srv.pvpVotes == 0 and srv.votedCount == 0,
    'newcomer⑭：票清空', tostring(srv.coopVotes) .. ':' .. tostring(srv.pvpVotes))
  ok(srv.secondsLeft == SEAT.TIME.VOTE and srv.stats.newcomerResets == 1,
    'newcomer⑭：倒计时重置回 20（stats.newcomerResets=1）',
    'left=' .. tostring(srv.secondsLeft) .. ' resets=' .. tostring(srv.stats.newcomerResets))
  -- 新人没 ACK ⇒ waiting 重新成立（waitT 累加、left 原地）
  run(sim, 2, {})
  ok(srv.stage == SEAT.STAGE.VOTE and srv.waitT >= 2 and srv.secondsLeft == SEAT.TIME.VOTE,
    'newcomer⑭：等新人 ACK 时倒计时不推进（waiting 重新成立）',
    'waitT=' .. tostring(srv.waitT) .. ' left=' .. tostring(srv.secondsLeft))
  -- 移动端客户端载入完成（自动 ACK）→ 重新开始倒计时
  sim:addClientFor(7)
  run(sim, 1.5, {})
  ok(srv.stage == SEAT.STAGE.VOTE and srv.secondsLeft < SEAT.TIME.VOTE,
    'newcomer⑭：新人载入完成 ACK 后重新开始倒计时（left<20）',
    srv.stageName() .. ' left=' .. tostring(srv.secondsLeft))
end

-- SETTLE restart cancellation and leave voting share transport, but keep separate state.
do
  local function settled()
    local s = SRV.new { mode = 'v11', seatwire = SEAT, players = {5, 6}, maxPairs = 1 }
    s.seats[1], s.seats[2] = 5, 6
    s.enter(SEAT.STAGE.SETTLE, 'test')
    return s
  end
  local s = settled()
  ok(s.send(5, 5, 6, 0), 'restart 首位同意发送成功')
  local bits = s.againReq
  s.send(5, 5, 6, 0)
  ok(s.againReq == bits, 'restart 重复同意幂等')
  s.tick(1)
  local a, b, c = s.frame()
  local f = SEAT.decode(a, b, c)
  ok(f.againPending == 1 and f.leavePending == 0 and f.votes.coop == 1,
    'restart 独立pending位和实际同意人数')
  ok(not s.send(6, 6, 10, 0), 'restart 未清除前禁止回大厅请求')
  ok(s.send(6, 6, 12, 0), 'restart 任一方可取消整个请求')
  s.tick(1)
  a, b, c = s.frame()
  f = SEAT.decode(a, b, c)
  ok(f.againPending == 0 and s.stage == SEAT.STAGE.SETTLE, 'restart 取消清位且仍在结算')
  ok(s.send(5, 5, 10, 0), 'restart 取消确认后允许回大厅')
  s.tick(1)
  a, b, c = s.frame()
  f = SEAT.decode(a, b, c)
  ok(f.leavePending == 1 and f.votes.coop == 1, 'SETTLE 回大厅人数未被重开计数覆盖')
  ok(not s.send(6, 6, 6, 0), 'leave 未清除前禁止重开')
  s.send(6, 6, 10, 0)
  s.tick(1)
  ok(s.stage == SEAT.STAGE.VOTE, 'SETTLE 双方回大厅投票通过')
end

print(string.format('\n== mp_flow_sim_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
