--[[==========================================================================
 tetris/scr_mp.lua —— 联机对局屏控制器（准备闸 + 主机权威同步 + 镜像跟随 + 结算）
 ----------------------------------------------------------------------------
 背景（HANDOFF 1.13 P4）：2026-12-09 真机里 PLAY 之后还是本地占位对局，「进入游玩界面
 什么都没做」。这一层把 PLAY(5) 之后的体验接成真联机：
   PLAY(5)  = 对局屏准备闸：两屏棋盘已渲染、每个玩家按键/点按钮「我准备好了」；
              全员准备好 → 服务端进 RUN(6) → 这里 startRun()。
   RUN(6)   = 2 人 1 对合作：行动手（role=1）= **主机**，本地跑完整模拟；
              旋转手（role=0）= **镜像**，不本地模拟，按主机增量包渲染。
              旋转手的旋转/暂存/技能经中继通道发给主机执行（设计 7：200-300ms 双跳）。
   结算      = 主机上报 SETTLE → 服务端 stage=7 → 两端都走既有结算屏；
              「再来一局 / 回主页」发大厅动作 kind=6/7，服务端回 VOTE（设计 14.5）。
   回大厅    = stage 回到 1..4 时本层 reset，交给大厅屏。

 与 main.lua 的边界：本层不 require 任何模块（wire/config 注入），不直接碰 game.*——
 渲染/状态都在 env 回调里（main 持有 G[1]/G[2] 与 render 闭包）。
 协议编解码在 core_mp.lua（唯一真源）；本层只负责「什么时候发什么包、收到怎么落到画面上」。

 契约：Lua 5.3；不 print（日志走注入的 log）；chunk 顶层只有表与函数；return M。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-scr-mp'

M.PHASE = { IDLE = 0, GATE = 1, HOST = 2, MIRROR = 3 }

-- 角色动作集（与 main 的 action 名同词表）
local ROT_ACTIONS = { rot = true, hold = true, skill1 = true, skill2 = true, skillP2 = true }
local MOVE_ACTIONS = { left = true, right = true, soft = true, hard = true }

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
  S.readySent = nil
  S.role = nil
  S.mySlot = nil
  S.pairTag = nil
  S.mateNo = nil
  S.mode = 0

  local function phase() return S.phase end
  S.phaseOf = phase
  S.active = function() return S.phase ~= M.PHASE.IDLE end
  S.isHost = function() return S.phase == M.PHASE.HOST end
  S.isMirror = function() return S.phase == M.PHASE.MIRROR end
  S.isGate = function() return S.phase == M.PHASE.GATE end

  local function nextSeq()
    S.seq = (S.seq + 1) % 1000000
    return S.seq
  end

  local function sendPkt(pkt)
    if not send then return false end
    local ok, err = pcall(send, nextSeq(), pkt.kind, pkt.a or 0, pkt.b or 0, pkt.c or 0,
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
    return {
      mySlot = mySlot, mateSlot = mateSlot, pair = pair,
      role = (mySlot - 1) % 2,
      mateNo = slots[mateSlot] or 0,
      pairTag = p.tag or ('P' .. tostring(me)),
      myReady = (frame.readySlots and frame.readySlots[mySlot]) == true,
      mateReady = (frame.readySlots and frame.readySlots[mateSlot]) == true,
      players = frame.players or 0, mode = frame.mode or 0,
    }
  end
  S.refreshRole = function()
    local r = readRoleInfo()
    if not r then return nil end
    S.role, S.mySlot, S.pairTag, S.mateNo = r.role, r.mySlot, r.pairTag, r.mateNo
    S.mode = r.mode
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
    S.readySent = nil
    S.settled = false
    S.lastSeq, S.seq = nil, 0
    S.lastPiece[0], S.lastPiece[1] = -1, -1
    S.lastHud = nil
    S.lastRows[0], S.lastRows[1] = {}, {}
    if env.prepare then pcall(env.prepare) end
    S.renderGate()
    log('mp gate role=' .. tostring(S.role) .. ' slot=' .. tostring(S.mySlot))
    return true
  end

  function S.renderGate()
    if S.phase ~= M.PHASE.GATE then return end
    local r = readRoleInfo() or {}
    local model = {
      role = r.role or S.role or 0,
      pairTag = r.pairTag or S.pairTag,
      myReady = r.myReady == true,
      mateReady = r.mateReady == true,
      mateNo = r.mateNo or S.mateNo or 0,
      players = r.players or 0,
      mode = r.mode or S.mode or 0,
      pairIdx = r.pair or 0,
    }
    S.gateModel = model
    if env.renderGate then pcall(env.renderGate, model) end
  end

  -- 准备闸按钮/按键：发 PLAY_READY（大厅动作 kind=4，服务端按人记位）
  function S.toggleReady()
    if S.phase ~= M.PHASE.GATE then return false end
    if not (env.sendPlayReady and env.sendPlayReady()) then return false end
    S.readySent = not S.readySent
    log('mp gate ready=' .. tostring(S.readySent))
    return true
  end

  -- ===== RUN：正式开打 =====
  function S.startRun()
    if S.phase == M.PHASE.HOST or S.phase == M.PHASE.MIRROR then return end
    local r = S.refreshRole()
    if not r then return false end
    if env.closeGate then pcall(env.closeGate) end
    if env.resetForRun then pcall(env.resetForRun) end
    S.settled = false
    S.lastSeq, S.seq = nil, 0
    S.lastPiece[0], S.lastPiece[1] = -1, -1
    S.lastHud = nil
    S.lastRows[0], S.lastRows[1] = {}, {}
    S.diffT = 0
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
    if S.phase ~= M.PHASE.HOST then return end
    local g1, g2 = readBoard(1), readBoard(2)
    if not g1 then return end
    sendPiece(W.KIND.PIECE, 0, g1)
    sendPiece(W.KIND.AI_PIECE, 1, g2)
    S.diffT = S.diffT + (tonumber(dt) or 0)
    if S.diffT < 0.1 then return end
    S.diffT = 0
    if S.wantFull then
      S.wantFull = false
      sendPkt { kind = W.KIND.FULL, a = 0 }
      local all = {}
      for r = 1, ROWS do all[#all + 1] = r end
      local pkts = W.boardPackets(0, all, g1.board, P)
      for i = 1, #pkts do sendPkt(pkts[i]) end
      if g2 and g2.board then
        local pkts2 = W.boardPackets(1, all, g2.board, P)
        for i = 1, #pkts2 do sendPkt(pkts2[i]) end
      end
    else
      diffBoard(0, g1)
      diffBoard(1, g2)
    end
    local hud = buildHud(g1, g2)
    local a, b, c, d, e, f = W.packHud(hud)
    local key = tostring(a) .. '/' .. tostring(b) .. '/' .. tostring(c) .. '/' .. tostring(d)
      .. '/' .. tostring(e) .. '/' .. tostring(f)
    if key ~= S.lastHud then
      S.lastHud = key
      sendPkt { kind = W.KIND.HUD, a = a, b = b, c = c, d = d, e = e, f = f }
    end
    -- 本局结束：任一盘顶死 ⇒ 上报 SETTLE（服务端推进阶段）+ 给镜像发 EVENT
    if not S.settled then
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
    if S.phase ~= M.PHASE.MIRROR then return end
    S.resyncT = (S.resyncT or 0) + (tonumber(dt) or 0)
    if S.wantResync and S.resyncT >= 1 then
      S.resyncT = 0
      sendPkt { kind = W.KIND.RESYNC, a = 0 }
    end
  end

  function S.tick(dt)
    if S.phase == M.PHASE.GATE then
      S.renderGate()
    elseif S.phase == M.PHASE.HOST then
      S.hostTick(dt)
    elseif S.phase == M.PHASE.MIRROR then
      S.mirrorTick(dt)
    end
  end

  -- ===== 收包（中继通道；from 是发送者玩家号）=====
  function S.onRelay(pkt)
    if not pkt then return end
    local kind = tonumber(pkt.kind) or 0
    if S.phase == M.PHASE.HOST then
      if kind == W.KIND.REQ then
        if W.seqNewer(tonumber(pkt.seq) or 0, S.lastReqSeq) then
          S.lastReqSeq = tonumber(pkt.seq) or 0
          local code = tonumber(pkt.a) or 0
          local action = nil
          if code == W.REQ.ROTATE then action = 'rot'
          elseif code == W.REQ.HOLD then action = 'hold'
          elseif code == W.REQ.SKILL then action = 'skill' end
          if action and env.applyRemote then pcall(env.applyRemote, action) end
        end
      elseif kind == W.KIND.RESYNC then
        S.wantFull = true
      end
      return
    end
    if S.phase ~= M.PHASE.MIRROR then return end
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

  -- ===== 输入路由（main 的 dispatch 先问这里）=====
  function S.onAction(action, phaseName)
    if S.phase == M.PHASE.IDLE then return false end
    if phaseName == 'up' then
      -- 联机对局里 Up 只清本地 DAS（主机在 main 的常规分支里清；镜像没有 DAS）
      return (S.phase ~= M.PHASE.HOST)
    end
    if S.phase == M.PHASE.GATE then
      -- 回车/手柄 confirm、数字键 1（mode1）都能表示「我准备好了」；Z 留给旋转手的技能预览
      if action == 'confirm' or action == 'mode1' then
        S.toggleReady()
        return true
      end
      -- 闸期允许各自试控自己的角色动作（本地演示，不联网）
      if S.role == 0 and ROT_ACTIONS[action] then
        if env.applyLocal then pcall(env.applyLocal, action) end
        return true
      end
      if S.role == 1 and MOVE_ACTIONS[action] then
        if env.applyLocal then pcall(env.applyLocal, action) end
        return true
      end
      return ROT_ACTIONS[action] or MOVE_ACTIONS[action] or false
    end
    if S.phase == M.PHASE.HOST then
      -- 主机=行动手：旋转/暂存/技能不本地执行（那是镜像的活），吞掉
      if ROT_ACTIONS[action] then return true end
      return false
    end
    if S.phase == M.PHASE.MIRROR then
      if action == 'rot' then sendPkt { kind = W.KIND.REQ, a = W.REQ.ROTATE, b = 1 } return true end
      if action == 'hold' then sendPkt { kind = W.KIND.REQ, a = W.REQ.HOLD } return true end
      if action == 'skill1' or action == 'skill2' or action == 'skillP2' then
        sendPkt { kind = W.KIND.REQ, a = W.REQ.SKILL }
        return true
      end
      if MOVE_ACTIONS[action] then return true end   -- 镜像不本地移动
      return false
    end
    return false
  end

  -- ===== 结算 / 重开 =====
  function S.settle(result)
    if S.phase == M.PHASE.IDLE then return end
    if S.settled and S.settleShown then return end
    S.settled = true
    S.settleShown = true
    if env.showSettle then pcall(env.showSettle, result or 0) end
  end

  function S.again()
    if env.sendLobbyAction then pcall(env.sendLobbyAction, 6) end
    log('mp again')
  end
  function S.back()
    if env.sendLobbyAction then pcall(env.sendLobbyAction, 7) end
    log('mp back-lobby')
  end

  function S.reset(why)
    if S.phase == M.PHASE.IDLE then return end
    S.phase = M.PHASE.IDLE
    S.settled, S.settleShown, S.readySent = false, false, nil
    S.lastSeq, S.seq, S.lastReqSeq = nil, 0, nil
    S.lastPiece[0], S.lastPiece[1] = -1, -1
    S.lastHud = nil
    S.lastRows[0], S.lastRows[1] = {}, {}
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
    return { phase = S.phase, role = S.role, slot = S.mySlot, seq = S.seq,
      lastSeq = S.lastSeq, wantFull = S.wantFull, wantResync = S.wantResync,
      settled = S.settled, gate = S.gateModel }
  end

  return S
end

return M