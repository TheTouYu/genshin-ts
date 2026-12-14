--[[==========================================================================
 tetris/scr_mp.lua —— 联机对局屏控制器（准备闸 + 主机权威同步 + 镜像跟随 + 结算）
 ----------------------------------------------------------------------------
 背景（HANDOFF 1.13 P4）：2026-12-09 真机里 PLAY 之后还是本地占位对局，「进入游玩界面
 什么都没做」。这一层把 PLAY(5) 之后的体验接成真联机：
   PLAY(5)  = 对局屏准备闸：两屏棋盘已渲染、每个玩家按键/点按钮「我准备好了」；
              全员准备好 → 服务端进 RUN(6) → 这里 startRun()。
   RUN(6)   = 两种形态（v1.2，2026-12-09 用户裁决「1v1 是最自然形态」）：
              · 合作（mode=0，v1.1）：行动手（role=1）= **主机**，本地跑完整模拟；
                旋转手（role=0）= **镜像**，不本地模拟，按主机增量包渲染。
                旋转手的旋转/暂存/技能经中继通道发给主机执行（设计 7：200-300ms 双跳）。
              · **1v1 对抗（mode=1 且 2 人）= SOLO**：两名玩家**对等**，各控自己的一块盘
                （全操作），本地都是自己 G[1] 盘的 host；把「自己的盘」按 core_mp 的 SOLO
                口径发给对手，对手盘渲染在自己 G[2]（取代合作形态里的 AI 盘）。
                谁顶死谁输：顶死方发 EVENT GAMEOVER(b=2)+SETTLE，自己显示「你输了」；
                对手收到 GAMEOVER 显示「你赢了」。
   结算      = 主机上报 SETTLE → 服务端 stage=7 → 两端都走既有结算屏；
              「再来一局」kind=6 投票，双方同意后服务端原模式原座位重开；回大厅继续 kind=10/11/12 投票。
   回大厅    = stage 回到 1..4 时本层 reset，交给大厅屏。

 与 main.lua 的边界：本层不 require 任何模块（wire/config 注入），不直接碰 game.*——
 渲染/状态都在 env 回调里（main 持有 G[1]/G[2] 与 render 闭包）。
 协议编解码在 core_mp.lua（唯一真源）；本层只负责「什么时候发什么包、收到怎么落到画面上」。

 契约：Lua 5.3；不 print（日志走注入的 log）；chunk 顶层只有表与函数；return M。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.3-gate-sync'

M.PHASE = { IDLE = 0, GATE = 1, HOST = 2, MIRROR = 3, SOLO = 4 }
M.PRACTICE = {
  [0] = { 'rot', 'hold', 'skill1' },
  [1] = { 'left', 'right', 'soft', 'hard' },
}

M.PRACTICE.solo = { 'left', 'right', 'rot', 'soft', 'hard', 'hold', 'skill1' }
local function canonical(a)
  if a == 'skill' or a == 'skill2' or a == 'skillP2' then return 'skill1' end
  return a
end
local roles = {}
for role = 0, 1 do
  for _, a in ipairs(M.PRACTICE[role]) do roles[a] = role end
end

local function pack(...)
  return { n = select('#', ...), ... }
end

M.new = function(spec)
  spec = spec or {}
  local W = assert(spec.wire, 'scr_mp: 需要注入 wire（core_mp）')
  local CFG = assert(spec.config, 'scr_mp: 需要注入 config')
  local log = spec.log or function() end
  local send = spec.send              -- function(seq, kind, a,b,c,d,e,f,g)
  local nowFn = spec.now or function() return 0 end
  local env = assert(spec.env, 'scr_mp: 需要注入 env')
  local P = W.palette(CFG)
  local ROWS = CFG.ROWS or 20
  local COLS = CFG.COLS or 10

  local S = {}
  S.phase = M.PHASE.IDLE
  S.seq = 0
  S.lastSeq = nil
  S.lastReqSeq = nil
  S.lastPiece = { [0] = -1, [1] = -1 }
  S.lastHud = nil
  S.lastRows = { [0] = {}, [1] = {} }
  S.diffT = 0
  S.wantFull = false
  S.resyncT = 0
  S.settled = false
  S.againSent, S.againObserved, S.againCancelSent = false, false, false
  S.readySent = nil
  S.pendingReady = false
  S.pendingReadyT = 0
  S.role = nil
  S.mySlot = nil
  S.pairTag = nil
  S.mateNo = nil
  S.mode = 0
  -- v1.2 SOLO（1v1 对抗）状态：对手玩家号/槽位、发送基线、结算标志
  S.solo = false
  S.oppNo = 0
  S.oppSlot = 0
  S.soloLastRows = {}
  S.soloLastHud = nil
  S.soloLastSeq = nil
  S.soloWantResync = false
  S.soloResyncT = 0
  S.soloDiffT = 0

  local function phase() return S.phase end
  S.phaseOf = phase
  local Skill = spec.pairSkill
  local function initPair(practice)
    S.remoteDone, S.remoteHeld, S.timeout = 0, nil, false
    S.steps = M.PRACTICE[S.solo and 'solo' or S.role]
    S.localLevel = env.skillLevel and env.skillLevel() or 1
    S.pair = not S.solo and Skill and Skill.new(S.localLevel, practice) or nil
  end
  local function allowed(role, a)
    if S.settled or S.timeout or not roles[a] then return false end
    if S.phase == M.PHASE.GATE then
      local nextStep = role == S.role and S.practiceStep or S.remoteDone + 1
      local expected = M.PRACTICE[S.solo and 'solo' or role][nextStep]
      if expected then return expected == a end
    end
    return S.solo or roles[a] == role or (S.pair ~= nil and S.pair.left > 0)
  end
  function S.canAction(a) return allowed(S.role, canonical(a)) end
  local function practiced(a)
    if S.phase == M.PHASE.GATE and S.steps[S.practiceStep] == a then
      log('mp practice action=' .. a .. ' completed=' .. S.practiceStep)
      S.practiceStep = S.practiceStep + 1
      S.renderGate()
    end
  end
  function S.pairState() return S.active() and S.pair or nil end
  function S.pairLock()
    if S.pair and S.role == 1 then Skill.lock(S.pair, 0) end
  end
  function S.pairClear(n)
    if S.pair and S.role == 1 then return Skill.clear(S.pair, n) end
    return 0
  end
  S.active = function() return S.phase ~= M.PHASE.IDLE end
  S.isHost = function() return S.phase == M.PHASE.HOST end
  S.isMirror = function() return S.phase == M.PHASE.MIRROR end
  S.isGate = function() return S.phase == M.PHASE.GATE end
  S.isSolo = function() return S.phase == M.PHASE.SOLO end
  S.oppOf = function() return S.oppNo end

  local function nextSeq()
    S.seq = (S.seq + 1) % 1000000
    return S.seq
  end

  local function sendPkt(pkt)
    if not send then return false end
    -- 用独立序号区间区分练习与正式局，保留 BOARD 的全部七个负载字段。
    local sequenceBase = S.phase == M.PHASE.GATE and 1000000 or 2000000
    local ok, err = pcall(send, sequenceBase + nextSeq(), pkt.kind, pkt.a or 0, pkt.b or 0, pkt.c or 0,
      pkt.d or 0, pkt.e or 0, pkt.f or 0, pkt.g or 0)
    if not ok then log('mp send fail :: ' .. tostring(err)) return false end
    return true
  end

  -- ===== 帧信息（角色/槽位/准备态）=====
  local function readRoleInfo()
    local frame = env.frame and env.frame() or nil
    local me = env.selfId and env.selfId() or nil
    if not (frame and me) then return nil end
    local slots = frame.slots or {}
    local mySlot = nil
    for i = 1, 8 do if slots[i] == me then mySlot = i break end end
    if not mySlot then return nil end
    local mateSlot = ((mySlot % 2) == 1) and (mySlot + 1) or (mySlot - 1)
    local pair = (mySlot - 1) // 2
    local p = frame.pairs and frame.pairs[pair + 1] or {}
    local players, mode = frame.players or 0, frame.mode or 0
    -- v1.2 SOLO 判据：对抗 + 2 人（服务端 1v1 就是两个 solo 对；每对两槽同一玩家）
    local solo = (mode == 1 and players == 2)
    local oppSlot, oppNo = 0, 0
    if solo then
      for i = 1, 8 do
        local n = slots[i] or 0
        if n > 0 and n ~= me then oppSlot, oppNo = i, n break end
      end
    end
    local readySlots = frame.readySlots or {}
    -- ⚠ solo 的 mateSlot 里坐的是**自己**（同一玩家双填两槽），不能拿它当对手准备态：
    --   对手准备位必须单独取 oppSlot，否则「我已准备」会被误算成「对手已准备」。
    local mateReady
    if solo then
      mateReady = readySlots[oppSlot] == true
    else
      mateReady = readySlots[mateSlot] == true
    end
    return {
      mySlot = mySlot, mateSlot = mateSlot, pair = pair,
      role = (mySlot - 1) % 2,
      mateNo = solo and oppNo or (slots[mateSlot] or 0),
      pairTag = p.tag or ('P' .. tostring(me)),
      myReady = readySlots[mySlot] == true,
      mateReady = mateReady,
      players = players, mode = mode,
      solo = solo, oppNo = oppNo, oppSlot = oppSlot, myNo = me,
    }
  end
  S.refreshRole = function()
    local r = readRoleInfo()
    if not r then return nil end
    S.role, S.mySlot, S.pairTag, S.mateNo = r.role, r.mySlot, r.pairTag, r.mateNo
    S.mode = r.mode
    S.solo = r.solo == true
    S.oppNo, S.oppSlot = r.oppNo or 0, r.oppSlot or 0
    return r
  end

  -- ===== 对局屏准备闸 =====
  function S.beginGate()
    if S.phase == M.PHASE.GATE then return end
    local r = S.refreshRole()
    if not r then
      -- 角色解析失败时给出**数字证据**（真机 f23 只有这里能看到服务端座位表）：
      -- me / slots 是排障第一现场；节流 1s 防每帧刷屏。
      local now = nowFn()
      if not S.lastRoleLogT or now - S.lastRoleLogT >= 1 then
        S.lastRoleLogT = now
        local fr = env.frame and env.frame() or {}
        local sl = fr.slots or {}
        log('mp gate: 角色未解析 me=' .. tostring(env.selfId and env.selfId() or nil)
          .. ' st=' .. tostring(fr.stage) .. ' players=' .. tostring(fr.players)
          .. ' slots=' .. tostring(sl[1] or 0) .. ',' .. tostring(sl[2] or 0))
      end
      return false
    end
    S.phase = M.PHASE.GATE
    S.againSent, S.againObserved, S.againCancelSent = false, false, false
    S.readySent = nil
    S.pendingReady, S.pendingReadyT = false, 0
    S.pendingReadyTarget, S.pendingReadyVersion = nil, nil
    S.practiceStep = 1
    initPair(true)
    S.settled = false
    S.lastSeq, S.seq, S.lastReqSeq = nil, 0, nil
    S.lastPiece[0], S.lastPiece[1] = -1, -1
    S.lastHud = nil
    S.lastRows[0], S.lastRows[1] = {}, {}
    S.soloLastRows, S.soloLastHud = {}, nil
    S.soloLastSeq, S.soloWantResync, S.soloResyncT, S.soloDiffT = nil, true, 0, 0
    S.wantFull = true
    S.lastSeq, S.wantResync, S.resyncT = nil, true, 0
    if env.prepare then pcall(env.prepare) end
    S.renderGate()
    log('mp gate role=' .. tostring(S.role) .. ' slot=' .. tostring(S.mySlot))
    return true
  end

  function S.renderGate()
    if S.phase ~= M.PHASE.GATE then return end
    local r = readRoleInfo() or {}
    local myReady, mateReady = r.myReady == true, r.mateReady == true
    local frame = env.frame and env.frame() or {}
    local left = env.secondsLeft and env.secondsLeft() or frame.left or frame.secondsLeft or 60
    local model = {
      role = r.role or S.role or 0,
      pairTag = r.pairTag or S.pairTag,
      myReady = myReady,
      mateReady = mateReady,
      pendingReady = S.pendingReady == true,
      readyTarget = S.pendingReadyTarget, readyTimedOut = S.pendingReady and S.pendingReadyT >= 3,
      nextAction = S.steps[S.practiceStep] or 'done',
      steps = S.steps, completed = S.practiceStep - 1, practiceDone = S.practiceStep > #S.steps,
      secondsLeft = S.timeout and 0 or math.max(0, math.ceil(left)), timeout = S.timeout ~= false,
      fullSeconds = 60, skillSeconds = math.ceil(S.pair and S.pair.left or 0),
      mateNo = r.mateNo or S.mateNo or 0,
      players = r.players or 0,
      mode = r.mode or S.mode or 0,
      pairIdx = r.pair or 0,
      -- v1.2 SOLO：准备闸换成「1v1 对抗 · 全操作」文案（view_mpplay 的 solo 分支）
      solo = r.solo == true,
      myNo = r.myNo or (env.selfId and env.selfId()) or 0,
      oppNo = r.oppNo or 0,
      oppReady = mateReady,
      -- v2.0 view 需要的最小集合：已就绪计数（view 顶部胶囊）+ 观战标记。
      -- 闸里只有「本机 + 一位队友/对手」，total 恒 2（合作单人队两人 / 1v1 双人）。
      readyCount = (myReady and 1 or 0) + (mateReady and 1 or 0),
      total = 2,
      spectator = false,
    }
    S.gateModel = model
    if env.renderGate then pcall(env.renderGate, model) end
  end

  -- 准备闸按钮/按键：发 PLAY_READY（大厅动作 kind=4，服务端按人记位）
  function S.toggleReady()
    if S.phase ~= M.PHASE.GATE or S.pendingReady then return false end
    if S.timeout or S.practiceStep <= #S.steps or S.gateModel.secondsLeft <= 0 then return false end
    local r = readRoleInfo() or {}
    local f = env.frame and env.frame() or {}
    if not r.mySlot then return false end
    local version, target = f.version, r.myReady ~= true
    if not (env.sendPlayReady and env.sendPlayReady()) then return false end
    S.pendingReady, S.pendingReadyT = true, 0
    S.pendingReadyTarget, S.pendingReadyVersion = target, version
    log('mp gate ready request sent')
    S.renderGate()
    return true
  end

  -- ===== RUN：正式开打 =====
  function S.startRun()
    if S.phase == M.PHASE.HOST or S.phase == M.PHASE.MIRROR or S.phase == M.PHASE.SOLO then
      return
    end
    local r = S.refreshRole()
    if not r then return false end
    if env.closeGate then pcall(env.closeGate) end
    initPair(false)
    if env.resetForRun then pcall(env.resetForRun) end
    S.pendingReady, S.pendingReadyT = false, 0
    S.pendingReadyTarget, S.pendingReadyVersion = nil, nil
    S.settled = false
    S.lastSeq, S.seq, S.lastReqSeq = nil, 0, nil
    S.lastPiece[0], S.lastPiece[1] = -1, -1
    S.lastHud = nil
    S.lastRows[0], S.lastRows[1] = {}, {}
    S.diffT = 0
    if r.solo then
      -- v1.2 1v1：双方对等，各跑自己 G[1] 盘的本地模拟；对手盘由魔法包渲染到 G[2]。
      S.phase = M.PHASE.SOLO
      S.solo = true
      S.wantFull = true
      S.soloLastRows, S.soloLastHud = {}, nil
      S.soloLastSeq, S.soloWantResync, S.soloResyncT, S.soloDiffT = nil, true, 0, 0
      if env.setHints then pcall(env.setHints, 'solo', r) end
      log('mp solo start opp=' .. tostring(r.oppNo))
      return true
    end
    if r.role == 1 then
      S.phase = M.PHASE.HOST
      S.wantFull = true
      if env.setHints then pcall(env.setHints, 'host', r) end
      log('mp host start')
    else
      S.phase = M.PHASE.MIRROR
      S.lastSeq = nil
      S.wantResync = true
      if env.setHints then pcall(env.setHints, 'mirror', r) end
      log('mp mirror start')
    end
    -- 请求一次全量（镜像）用第一拍发送（主机则等 tick 里的 wantFull）
    return true
  end

  -- ===== 主机：每帧把状态变化编成包发出去 =====
  local function readBoard(idx) return env.board and env.board(idx) or nil end

  local function packPieceOf(g)
    return g and g.piece and W.packPiece(g.piece) or 0
  end

  local function sendPiece(kind, idx, g)
    local word = packPieceOf(g)
    if word ~= S.lastPiece[idx] then
      S.lastPiece[idx] = word
      sendPkt { kind = kind, a = word }
    end
  end

  local function buildHud(g1, g2)
    local piece = g1 and g1.piece
    return {
      score = g1 and g1.score or 0,
      lines = g1 and g1.lines or 0,
      level = g1 and g1.level or 1,
      aiScore = g2 and g2.score or 0,
      aiLines = g2 and g2.lines or 0,
      aiLevel = g2 and g2.level or 1,
      nextName = g1 and g1.nextName or nil,
      bagName = g1 and g1.bagQ and g1.bagQ[1] and g1.bagQ[1].name or nil,
      holdName = g1 and g1.st and g1.st.name or nil,
      canHold = g1 and g1.st and g1.st.can or false,
      combo = g1 and g1.combo or 0,
      charge = 0,
      flags = 0,
    }
  end

  -- 盘面差量：把变化的行打包发出去。boardId 0=玩家盘 1=AI 盘（对应 G[1]/G[2]）
  local function diffBoard(boardId, g)
    if not g or not g.board then return end
    local prev = S.lastRows[boardId]
    local changed = {}
    for r = 1, ROWS do
      local row = g.board[r]
      local lo, hi = W.packRowCells(row, P, COLS)
      local word = W.rowWord(lo, hi)
      if prev[r] ~= word then
        prev[r] = word
        changed[#changed + 1] = r
      end
    end
    if #changed == 0 then return end
    local pkts
    if #changed > 12 then
      -- 超过 1/3 盘面变化（消行整体下移等）⇒ 直接全量 20 行，避免几十个小包
      local all = {}
      for r = 1, ROWS do all[#all + 1] = r end
      pkts = W.boardPackets(boardId, all, g.board, P)
    else
      pkts = W.boardPackets(boardId, changed, g.board, P)
    end
    for i = 1, #pkts do sendPkt(pkts[i]) end
  end

  function S.hostTick(dt)
    local gateHost = S.phase == M.PHASE.GATE and not S.solo and S.role == 1
    if S.phase ~= M.PHASE.HOST and not gateHost then return end
    local g1, g2 = readBoard(1), readBoard(2)
    if not g1 then return end
    if not S.wantFull then
      sendPiece(W.KIND.PIECE, 0, g1)
      sendPiece(W.KIND.AI_PIECE, 1, g2)
    end
    S.diffT = S.diffT + (tonumber(dt) or 0)
    if S.diffT < 0.1 then return end
    S.diffT = 0
    if S.wantFull then
      S.wantFull = false
      sendPkt { kind = W.KIND.FULL, a = 0 }
      S.lastPiece[0], S.lastPiece[1], S.lastHud = -1, -1, nil
      local all = {}
      for r = 1, ROWS do all[#all + 1] = r end
      local pkts = W.boardPackets(0, all, g1.board, P)
      for i = 1, #pkts do sendPkt(pkts[i]) end
      if g2 and g2.board then
        local pkts2 = W.boardPackets(1, all, g2.board, P)
        for i = 1, #pkts2 do sendPkt(pkts2[i]) end
      end
      sendPiece(W.KIND.PIECE, 0, g1)
      sendPiece(W.KIND.AI_PIECE, 1, g2)
    else
      diffBoard(0, g1)
      diffBoard(1, g2)
    end
    local hud = buildHud(g1, g2)
    local pair = S.pair or { left = 0, cd = 0, level = 1, charge = 0 }
    hud.charge = pair.charge
    local a, b, c, d, e, f = W.packHud(hud)
    local word = W.packPair(S.remoteDone, pair)
    local key = table.concat({ a,b,c,d,e,f,word }, '/')
    if key ~= S.lastHud or S.ackRepeat then
      S.lastHud, S.ackRepeat = key, false
      sendPkt { kind = W.KIND.HUD, a = a, b = b, c = c, d = d, e = e, f = f, g = word }
    end
    -- 本局结束：任一盘顶死 ⇒ 上报 SETTLE（服务端推进阶段）+ 给镜像发 EVENT
    if not gateHost and not S.settled then
      local over = (g1.gameOver == true) or (g2 and g2.gameOver == true)
      if over then
        S.settled = true
        local result = 0
        if g2 and g2.gameOver then result = 1 end     -- AI 盘死 = 合作成功
        sendPkt { kind = W.KIND.EVENT, a = (W.EV.GAMEOVER & 15) | ((result & 7) << 4) }
        sendPkt { kind = W.KIND.SETTLE, a = result }
        if env.showSettle then pcall(env.showSettle, result) end
      end
    end
  end

  -- ===== SOLO（1v1 对抗）：两名玩家对等，各自把自己 G[1] 盘的状态发给对手 =====
  -- 发送：PIECE(自己的块) / BOARD(boardId=0=自己的盘) / HUD(a,b,e,f=自己的账) / FULL / SETTLE
  -- 接收：以上全部落 G[2]（对手盘）；EVENT GAMEOVER ⇒ 对手顶死 ⇒ 自己赢
  local function buildSoloHud(g1)
    return {
      score = g1 and g1.score or 0,
      lines = g1 and g1.lines or 0,
      level = g1 and g1.level or 1,
      aiScore = 0, aiLines = 0, aiLevel = 1,      -- SOLO 没有 AI 盘账本（c/d 恒 0）
      nextName = g1 and g1.nextName or nil,
      bagName = g1 and g1.bagQ and g1.bagQ[1] and g1.bagQ[1].name or nil,
      holdName = g1 and g1.st and g1.st.name or nil,
      canHold = g1 and g1.st and g1.st.can or false,
      combo = g1 and g1.combo or 0,
      charge = 0,
      flags = 0,
    }
  end

  -- 自己盘的差量：boardId 恒 0（= core_mp.M.SOLO.SELF_BOARD）
  local function soloDiffBoard(g)
    if not (g and g.board) then return end
    local prev = S.soloLastRows
    local changed = {}
    for r = 1, ROWS do
      local row = g.board[r]
      local lo, hi = W.packRowCells(row, P, COLS)
      local word = W.rowWord(lo, hi)
      if prev[r] ~= word then
        prev[r] = word
        changed[#changed + 1] = r
      end
    end
    if #changed == 0 then return end
    local pkts
    if #changed > 12 then
      local all = {}
      for r = 1, ROWS do all[#all + 1] = r end
      pkts = W.boardPackets(W.SOLO.SELF_BOARD, all, g.board, P)
    else
      pkts = W.boardPackets(W.SOLO.SELF_BOARD, changed, g.board, P)
    end
    for i = 1, #pkts do sendPkt(pkts[i]) end
  end

  local function sendSoloFull(g1)
    sendPkt { kind = W.KIND.FULL, a = 0 }
    local all = {}
    for r = 1, ROWS do all[#all + 1] = r end
    local pkts = W.boardPackets(W.SOLO.SELF_BOARD, all, g1.board, P)
    for i = 1, #pkts do sendPkt(pkts[i]) end
  end

  function S.soloTick(dt)
    local gateSolo = S.phase == M.PHASE.GATE and S.solo
    if S.phase ~= M.PHASE.SOLO and not gateSolo then return end
    if S.settled then return end            -- 本局已结束：不再发块/盘面/HUD，省中继负载
    local g1 = readBoard(1)
    if not g1 then return end
    -- 活动块变化每帧发送，全量恢复先发 FULL 再补活动块。
    if not S.wantFull then sendPiece(W.KIND.PIECE, 0, g1) end
    -- 盘面 + HUD：10Hz 节流（信号是事件级的，10Hz 足够；1Hz 是服务端阶段机不是它）
    S.soloDiffT = (S.soloDiffT or 0) + (tonumber(dt) or 0)
    if S.soloDiffT < 0.1 and not S.wantFull then return end
    S.soloDiffT = 0
    if S.wantFull then
      S.wantFull = false
      sendSoloFull(g1)
      S.lastPiece[0], S.soloLastHud = -1, nil
      -- 全量后基线对齐（否则下一拍又把 20 行当"变化"重发）
      for r = 1, ROWS do
        local lo, hi = W.packRowCells(g1.board[r], P, COLS)
        S.soloLastRows[r] = W.rowWord(lo, hi)
      end
      sendPiece(W.KIND.PIECE, 0, g1)
    else
      sendPiece(W.KIND.PIECE, 0, g1)
      soloDiffBoard(g1)
    end
    local hud = buildSoloHud(g1)
    local a, b, c, d, e, f = W.packHud(hud)
    local key = tostring(a) .. '/' .. tostring(b) .. '/' .. tostring(e) .. '/' .. tostring(f)
    if key ~= S.soloLastHud then
      S.soloLastHud = key
      sendPkt { kind = W.KIND.HUD, a = a, b = b, c = c, d = d, e = e, f = f }
    end
    -- 3) 自己顶死 = 输：先通知对手 + 上报服务端，再让 main 出「你输了」结算。
    --    必须由这里（而不是 main 的本地 gameover 分支）出结算：本地分支只有通用标题。
    if not gateSolo and not S.settled and g1.gameOver == true then
      S.settled, S.settleShown = true, true
      sendPkt(W.packSoloGameOver())
      sendPkt { kind = W.KIND.SETTLE, a = W.SOLO.RESULT_LOSE }
      if env.showSettle then pcall(env.showSettle, W.SOLO.RESULT_LOSE) end
      log('mp solo topped-out')
    end
  end

  -- 对手盘行（线协议 boardId=0 = 发送方自己的盘 ⇒ 本地 G[2] = applyBoardRow 的 boardId 1）
  local function applyOppBoard(pkt)
    local parsed = W.parseBoardPacket(pkt, P)
    for r, row in pairs(parsed.rows) do
      if env.applyBoardRow then pcall(env.applyBoardRow, W.SOLO.OPP_BOARD, r, row) end
    end
    if env.afterBoard then pcall(env.afterBoard, W.SOLO.OPP_BOARD) end
  end

  local function requestSoloResync()
    if not S.soloWantResync then
      S.soloWantResync = true
      log('mp solo resync req')
    end
    sendPkt { kind = W.KIND.RESYNC, a = 0 }
  end

  function S.onSoloRelay(pkt)
    local kind = tonumber(pkt.kind) or 0
    if not W.isSoloKind(kind) then return end
    -- 防御：中继正常不会回投发送者（服务端按 from 排除），但 from 读不到时可能 0/自己 ⇒
    -- 把自己的包当对手的会把自己的盘画进对手盘（镜像自污染），必须过滤。
    local from = tonumber(pkt.from) or 0
    local me = env.selfId and env.selfId() or nil
    if me and from == me then return end
    if kind == W.KIND.RESYNC then
      local seq = tonumber(pkt.seq) or 0
      if not S.soloLastSeq or seq > S.soloLastSeq then
        if S.soloLastSeq and seq > S.soloLastSeq + 1 then S.soloWantResync = true end
        S.soloLastSeq = seq
      end
      S.wantFull = true
      return
    end
    if kind == W.KIND.FULL then
      S.soloWantResync, S.soloResyncT = false, 0
      S.soloLastSeq = tonumber(pkt.seq) or 0
      if env.clearBoard then pcall(env.clearBoard, W.SOLO.OPP_BOARD + 1) end
      return
    end
    if S.soloWantResync then return end       -- 重同步中：增量全丢，等 FULL
    local seq = tonumber(pkt.seq) or 0
    if S.soloLastSeq and seq <= S.soloLastSeq then return end
    if S.soloLastSeq and seq > S.soloLastSeq + 1 then
      requestSoloResync()
      return
    end
    S.soloLastSeq = seq
    if kind == W.KIND.PIECE then
      -- applyPiece 定义在镜像段（本块之后）⇒ 这里内联解包，避免前向引用
      local piece = W.unpackPiece(tonumber(pkt.a) or 0, P)
      if env.applyPiece then pcall(env.applyPiece, W.SOLO.OPP_BOARD + 1, piece) end
    elseif kind == W.KIND.BOARD then
      applyOppBoard(pkt)
    elseif kind == W.KIND.HUD then
      local h = W.unpackSoloHud(tonumber(pkt.a) or 0, tonumber(pkt.b) or 0,
        tonumber(pkt.e) or 0, tonumber(pkt.f) or 0)
      if env.applyHudSolo then pcall(env.applyHudSolo, h) end
    elseif kind == W.KIND.EVENT then
      local evType, b = W.parseSoloEvent(pkt)
      if evType == W.EV.GAMEOVER then
        -- 对手顶死（b=2=发送方结果）⇒ 你赢了
        S.settled, S.settleShown = true, true
        if env.showSettle then pcall(env.showSettle, W.SOLO.RESULT_WIN) end
        log('mp solo opponent-out win')
      elseif evType == W.EV.GARBAGE then
        if env.applyGarbage then pcall(env.applyGarbage, b) end
      end
    elseif kind == W.KIND.SETTLE then
      -- 对手上报结算：服务端随后推 stage=7；胜负已由 GAMEOVER 先到，这里只兜底
      if not S.settled then
        S.settled, S.settleShown = true, true
        if env.showSettle then pcall(env.showSettle, 0) end
      end
    end
  end

  -- ===== 镜像：应用主机的包 =====
  local function applyPiece(boardId, word)
    local piece = W.unpackPiece(word, P)
    if env.applyPiece then pcall(env.applyPiece, boardId, piece) end
  end

  local function applyHud(a, b, c, d, e, f)
    local h = W.unpackHud(a, b, c, d, e, f)
    if env.applyHud then pcall(env.applyHud, h) end
  end

  local function applyBoard(pkt)
    local parsed = W.parseBoardPacket(pkt, P)
    for r, row in pairs(parsed.rows) do
      if env.applyBoardRow then pcall(env.applyBoardRow, parsed.boardId, r, row) end
    end
    if env.afterBoard then pcall(env.afterBoard, parsed.boardId) end
  end

  local function requestResync()
    if not S.wantResync then
      S.wantResync = true
      log('mp mirror resync req')
    end
    sendPkt { kind = W.KIND.RESYNC, a = 0 }
  end

  function S.mirrorTick(dt)
    local gateMirror = S.phase == M.PHASE.GATE and not S.solo and S.role == 0
    if S.phase ~= M.PHASE.MIRROR and not gateMirror then return end
    S.resyncT = (S.resyncT or 0) + (tonumber(dt) or 0)
    if S.wantResync and S.resyncT >= 1 then
      S.resyncT = 0
      sendPkt { kind = W.KIND.RESYNC, a = 0 }
    end
  end

  function S.tick(dt)
    if S.timeout then return end
    if S.pair and not S.settled then
      local before = S.pair.left
      Skill.tick(S.pair, dt)
      if before > 0 and S.pair.left <= 0 then
        if S.remoteHeld and S.role == 1 then env.applyRemote(S.remoteHeld .. 'Up', true) end
        S.remoteHeld = nil
      end
    end
    if S.phase == M.PHASE.GATE then
      if S.pendingReady then
        local r = readRoleInfo() or {}
        local f = env.frame and env.frame() or {}
        local newer = S.pendingReadyVersion == nil or f.version ~= S.pendingReadyVersion
        if r.mySlot and newer and (r.myReady == true) == S.pendingReadyTarget then
          S.pendingReady, S.pendingReadyT = false, 0
          S.pendingReadyTarget, S.pendingReadyVersion = nil, nil
        else
          local before = S.pendingReadyT
          S.pendingReadyT = math.min(3, before + (tonumber(dt) or 0))
          -- kind4 是 toggle，超时重发会把迟到的 ACK 反转。保持禁用直到真实目标值确认。
          if before < 3 and S.pendingReadyT >= 3 then log('mp gate ready request timeout; awaiting ack') end
        end
      end
      if S.solo then S.soloTick(dt)
      elseif S.role == 1 then S.hostTick(dt)
      elseif S.role == 0 then S.mirrorTick(dt) end
      if S.solo then
        S.soloResyncT = S.soloResyncT + (tonumber(dt) or 0)
        if S.soloWantResync and S.soloResyncT >= 1 then
          S.soloResyncT = 0
          sendPkt { kind = W.KIND.RESYNC, a = 0 }
        end
      end
      S.renderGate()
    elseif S.phase == M.PHASE.HOST then
      S.hostTick(dt)
    elseif S.phase == M.PHASE.MIRROR then
      S.mirrorTick(dt)
    elseif S.phase == M.PHASE.SOLO then
      S.soloTick(dt)
      -- 重同步心跳：请求后 1s 没等到 FULL 就再要一次（对手可能那一拍没处理）
      S.soloResyncT = (S.soloResyncT or 0) + (tonumber(dt) or 0)
      if S.soloWantResync and S.soloResyncT >= 1 then
        S.soloResyncT = 0
        sendPkt { kind = W.KIND.RESYNC, a = 0 }
      end
    end
  end

  local function execute(remote, action)
    local fn = remote and env.applyRemote or env.applyLocal
    if not fn then return false end
    local ok, result = pcall(fn, action, remote)
    if not ok then log('mp apply error ' .. tostring(result)) end
    return ok and result == true
  end

  -- ===== 收包（中继通道；from 是发送者玩家号）=====
  function S.onRelay(pkt)
    if not pkt then return end
    local packetPhase = math.floor((tonumber(pkt.seq) or 0) / 1000000)
    local currentPhase = S.phase == M.PHASE.GATE and 1 or 2
    if packetPhase > 0 and packetPhase ~= currentPhase then return end
    local kind = tonumber(pkt.kind) or 0
    if S.phase == M.PHASE.GATE then
      local terminal = kind == W.KIND.SETTLE
        or (kind == W.KIND.EVENT and ((tonumber(pkt.a) or 0) & 15) == W.EV.GAMEOVER)
      if terminal then return end
    end
    local gateSolo = S.phase == M.PHASE.GATE and S.solo
    local gateHost = S.phase == M.PHASE.GATE and not S.solo and S.role == 1
    local gateMirror = S.phase == M.PHASE.GATE and not S.solo and S.role == 0
    if S.phase == M.PHASE.SOLO or gateSolo then
      S.onSoloRelay(pkt)
      return
    end
    if pkt.from and pkt.from ~= S.mateNo then return end
    if S.phase == M.PHASE.HOST or gateHost then
      if kind == W.KIND.REQ then
        if W.seqNewer(tonumber(pkt.seq) or 0, S.lastReqSeq) then
          S.lastReqSeq = tonumber(pkt.seq) or 0
          local code = tonumber(pkt.a) or 0
          local action = nil
          if code == W.REQ.ROTATE then action = 'rot'
          elseif code == W.REQ.HOLD then action = 'hold'
          elseif code == W.REQ.SKILL then action = tonumber(pkt.b) == 2 and 'skill2' or 'skill'
          elseif code == W.REQ.LEFT then action = 'left'
          elseif code == W.REQ.RIGHT then action = 'right'
          elseif code == W.REQ.SOFT then action = 'soft'
          elseif code == W.REQ.HARD then action = 'hard'
          elseif code == W.REQ.RELEASE then action = tonumber(pkt.b) == 2 and 'rightUp' or 'leftUp' end
          if not action then return end
          if code == W.REQ.RELEASE then
            if S.remoteHeld and action == S.remoteHeld .. 'Up' then
              execute(true, action)
              S.remoteHeld = nil
            end
            return
          end
          local a = canonical(action)
          if not allowed(0, a) then S.ackRepeat = gateHost return end
          if S.pair then S.pair.level = math.min(S.localLevel, math.max(1, pkt.c or 1)) end
          if execute(true, action) then
            if a == 'left' or a == 'right' then S.remoteHeld = a end
            if gateHost and M.PRACTICE[0][S.remoteDone + 1] == a then
              S.remoteDone = S.remoteDone + 1
            end
          end
        end
      elseif kind == W.KIND.RESYNC then
        S.wantFull = true
      end
      return
    end
    if S.phase ~= M.PHASE.MIRROR and not gateMirror then return end
    if kind ~= W.KIND.FULL then
      if S.wantResync then return end
      local seq = tonumber(pkt.seq) or 0
      if S.lastSeq and seq <= S.lastSeq then return end
      if S.lastSeq and seq > S.lastSeq + 1 then
        requestResync()
        return
      end
      S.lastSeq = seq
    else
      S.wantResync = false
      S.resyncT = 0
      S.lastSeq = tonumber(pkt.seq) or 0
      if env.clearBoards then pcall(env.clearBoards) end
    end
    if kind == W.KIND.PIECE then
      applyPiece(1, tonumber(pkt.a) or 0)
    elseif kind == W.KIND.AI_PIECE then
      applyPiece(2, tonumber(pkt.a) or 0)
    elseif kind == W.KIND.BOARD then
      applyBoard(pkt)
    elseif kind == W.KIND.HUD then
      local done, pair = W.unpackPair(pkt.g or 0, (pkt.f or 0) & 127)
      if S.pair then S.pair = pair end
      if gateMirror and done <= #S.steps then
        while S.practiceStep <= done do practiced(S.steps[S.practiceStep]) end
      end
      applyHud(tonumber(pkt.a) or 0, tonumber(pkt.b) or 0, tonumber(pkt.c) or 0,
        tonumber(pkt.d) or 0, tonumber(pkt.e) or 0, tonumber(pkt.f) or 0)
    elseif kind == W.KIND.EVENT then
      local evType = (tonumber(pkt.a) or 0) & 15
      if evType == W.EV.GAMEOVER then
        local result = ((tonumber(pkt.a) or 0) >> 4) & 7
        if env.showSettle then pcall(env.showSettle, result) end
      elseif evType == W.EV.CLEAR and env.flashClear then
        pcall(env.flashClear, ((tonumber(pkt.a) or 0) >> 4) & 1, tonumber(pkt.b) or 0)
      end
    elseif kind == W.KIND.SETTLE then
      if env.showSettle then pcall(env.showSettle, tonumber(pkt.a) or 0) end
    end
  end

  local request = { rot = W.REQ.ROTATE, hold = W.REQ.HOLD, skill1 = W.REQ.SKILL,
    left = W.REQ.LEFT, right = W.REQ.RIGHT, soft = W.REQ.SOFT, hard = W.REQ.HARD }
  function S.onAction(action, phaseName)
    if S.phase == M.PHASE.IDLE or S.phase == M.PHASE.SOLO then return false end
    local gate = S.isGate()
    if gate and (action == 'confirm' or action == 'mode1') then
      if phaseName ~= 'up' then S.toggleReady() end
      return true
    end
    local a = canonical(action)
    if not roles[a] then return false end
    local mirror = not S.solo and S.role == 0
    if phaseName == 'up' then
      if mirror and S.remoteHeld == a then
        sendPkt { kind = W.KIND.REQ, a = W.REQ.RELEASE, b = a == 'right' and 2 or 1 }
        S.remoteHeld = nil
      end
      return mirror
    end
    if not S.canAction(a) then return true end
    if mirror then
      if a == 'left' or a == 'right' then S.remoteHeld = a end
      sendPkt { kind = W.KIND.REQ, a = request[a],
        b = action == 'skill2' and 2 or 1, c = S.localLevel }
    elseif execute(false, action) then
      practiced(a)
    end
    return true
  end

  -- 1v1：把技能垃圾行政走中继推给远端对手（main 的 ripple 在 SOLO 下调这里）。
  -- 线协议 EVENT GARBAGE 的 b = 行数；对手收到后落自己盘。
  function S.sendGarbage(n)
    n = math.floor(tonumber(n) or 0)
    local gateSolo = S.phase == M.PHASE.GATE and S.solo
    if (S.phase ~= M.PHASE.SOLO and not gateSolo) or n <= 0 then return false end
    if n > 4 then n = 4 end
    return sendPkt(W.packSoloEvent(W.EV.GARBAGE, n))
  end

  -- ===== 结算 / 重开 =====
  function S.settle(result)
    if S.phase == M.PHASE.IDLE then return end
    if S.settled and S.settleShown then return end
    S.settled = true
    S.settleShown = true
    if env.showSettle then pcall(env.showSettle, result or 0) end
  end

  -- 结算页、快捷键和确认条共用一份投票状态。服务端位与人数仍是权威来源。
  function S.settleModel()
    local f = env.frame and env.frame() or {}
    local pending = f.stage == 7 and tonumber(f.againPending) == 1
    if pending then S.againObserved = true end
    local cancelAck = S.againCancelSent and S.againCancelVersion ~= nil
      and f.version ~= S.againCancelVersion
    if not pending and (S.againObserved or cancelAck) then
      S.againSent, S.againObserved, S.againCancelSent = false, false, false
      S.againCancelVersion = nil
    end
    return {
      mode = S.mode == 1 and 'pvp' or 'coop', seat = S.mySlot,
      readyPending = S.againSent == true or S.againCancelSent == true, againPending = pending,
      cancelPending = S.againCancelSent == true,
      voteMode = pending and ((S.againSent or S.againCancelSent) and 'wait' or 'ask') or nil,
      agree = tonumber((f.votes or {}).coop) or 0, total = tonumber(f.players) or 0,
    }
  end

  function S.again()
    local f = env.frame and env.frame() or {}
    if not S.settled or S.againSent or S.againCancelSent or tonumber(f.leavePending) == 1
      or not env.sendLobbyAction then return false end
    local ok, sent = pcall(env.sendLobbyAction, 6)
    if not ok or sent ~= true then return false end
    S.againSent = true
    log('mp again')
    return true
  end
  function S.cancelAgain()
    local f = env.frame and env.frame() or {}
    if not S.settled or S.againCancelSent or not env.sendLobbyAction
      or (tonumber(f.againPending) ~= 1 and not S.againSent) then return false end
    local version = f.version
    local ok, sent = pcall(env.sendLobbyAction, 12)
    if not ok or sent ~= true then return false end
    S.againCancelSent, S.againCancelVersion = true, version
    return true
  end

  function S.back()
    local f = env.frame and env.frame() or {}
    if tonumber(f.againPending) == 1 or S.againSent or S.againCancelSent then return false end
    if not env.sendLobbyAction then return false end
    local ok, sent = pcall(env.sendLobbyAction, 10)
    log('mp back-lobby vote')
    return ok and sent == true
  end

  function S.holdTimeout(stage)
    if not S.isGate() or stage ~= 1 then return false end
    if not S.timeout then
      if not S.gateModel or S.gateModel.secondsLeft > 2 then return false end
      S.timeout = nowFn() + 2
      S.renderGate()
      log('mp practice timeout')
    end
    return nowFn() < S.timeout
  end

  function S.reset(why)
    if S.phase == M.PHASE.IDLE then return end
    S.phase = M.PHASE.IDLE
    S.pair, S.timeout = nil, false
    S.settled, S.settleShown, S.readySent = false, false, nil
    S.againSent, S.againObserved, S.againCancelSent = false, false, false
    S.pendingReady, S.pendingReadyT = false, 0
    S.lastSeq, S.seq, S.lastReqSeq = nil, 0, nil
    S.lastPiece[0], S.lastPiece[1] = -1, -1
    S.lastHud = nil
    S.lastRows[0], S.lastRows[1] = {}, {}
    S.solo, S.oppNo, S.oppSlot = false, 0, 0
    S.soloLastRows, S.soloLastHud, S.soloLastSeq = {}, nil, nil
    S.soloWantResync, S.soloResyncT, S.soloDiffT = false, 0, 0
    if env.closeGate then pcall(env.closeGate) end
    log('mp reset ' .. tostring(why))
  end

  -- 阶段钩子（main 的 lobbyTick 调）
  -- 返回 true = 这一阶段真的接住了（main 据此决定要不要收大厅/提示等待）
  function S.onStage(stage)
    if stage == 5 then          -- PLAY = 对局屏准备闸
      return S.beginGate()
    elseif stage == 6 then      -- RUN
      -- 2026-12-09 真机第二轮：客户端 1Hz 轮询可能整段跳过 stage 5（COUNT 3s + PLAY 自动过闸时），
      -- 只认 GATE 会让 phase 停在 IDLE ⇒ main.lua 每帧显示「正在同步座位与身份…」并 return，画面卡死。
      -- 补齐：没进过 GATE 就先补一次 beginGate（能接住就继续 startRun）。
      if S.phase == M.PHASE.IDLE then S.beginGate() end
      if S.phase == M.PHASE.GATE then return S.startRun() end
      return S.phase == M.PHASE.HOST or S.phase == M.PHASE.MIRROR
        or S.phase == M.PHASE.SOLO
    elseif stage == 7 then      -- SETTLE（服务端确认后兜底展示）
      S.settle(0)
      return true
    elseif stage >= 1 and stage <= 4 then
      if S.phase ~= M.PHASE.IDLE then S.reset('back-to-lobby-stage' .. stage) end
      return true
    end
    return false
  end

  -- 调试/测试用快照
  function S.state()
    return { phase = S.phase, role = S.role, slot = S.mySlot, seat = S.mySlot, mode = S.mode,
      readyPending = S.pendingReady, seq = S.seq,
      lastSeq = S.lastSeq, wantFull = S.wantFull, wantResync = S.wantResync,
      settled = S.settled, gate = S.gateModel, solo = S.solo,
      oppNo = S.oppNo, oppSlot = S.oppSlot, soloLastSeq = S.soloLastSeq,
      soloWantResync = S.soloWantResync, soloResyncT = S.soloResyncT, soloDiffT = S.soloDiffT }
  end

  return S
end

return M
