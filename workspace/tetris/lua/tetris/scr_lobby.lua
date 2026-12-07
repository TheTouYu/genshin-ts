--[[==========================================================================
 tetris/scr_lobby.lua —— 多人大厅的**客户端控制器**（纯逻辑，不碰引擎）
 ----------------------------------------------------------------------------
 这一层把「服务端 1Hz 写下来的 3 个 int」变成「当前该画哪一屏、按下键该发什么动作」。
 它不创建控件（view_lobby 出描述、main.lua 的 render 实例负责 apply），也不直接调 game.*
 （读变量 / 发信号由 main.lua 以 read/send 回调注入）⇒ 可以在 lua5.3 上 headless 跑。

 为什么单独一层而不是再往 main.lua 里塞：main chunk 贴着 Lua 5.3 的 200 local 硬上限，
 而大厅要管「版本栅栏 / 本地倒计时 / 选择态 / 动作编码」四件有状态的事——塞进 OnStart 只会
 再多一处无法复现的状态。控制器收在这里，main 只留三行接线。

 数据流（契约见 docs/multiplayer-server-data.md）：
   read() -> sint, seats, seatsHi        -- game.GetGlobalCustomVariableValue(PlayerSelf, …)
   core_seatwire.sameFrame(sint, lo, hi) -- 版本栅栏：三份不同版本 = 中间态，丢弃等下一拍
   core_seatwire.decode(sint, lo, hi)    -- 一帧 → { stage, mode, votes, players, pairs, slots }
   view_lobby.model(frame, o)            -- 一帧 + 我是谁 → 屏上要用的纯数据
   view_lobby.screen(model, o)           -- → node 数组
   send(kind, arg)                        -- game.ServerSignal('tetris_lobby_action') 三个 int

 本地倒计时：服务端 secondsLeft 不进 version（契约 §4.3），所以 model 用
 「快照 + 本地时间差」自己走表——recvAt 只在**快照变化**时刷新，否则秒数会被每帧重置。

 动作编码（唯一真源 = examples/tetris-lobby/src/graph.ts 顶部常量）：
   VOTE=1 (arg 0=合作 1=对抗) · CLAIM=2 (arg 1..8 槽序) · READY=3 (arg 1..4 对号)
   FORCE=5 · ACK=9 (arg=version)

 契约：Lua 5.3；不 print（日志走注入的 log）；不 require；chunk 顶层只有表与函数；return M。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-scr-lobby'

-- 动作 kind（与 graph.ts 的 KIND_* 逐值相同；测试断言这份表，防单边改）
M.KIND = { VOTE = 1, CLAIM = 2, READY = 3, FORCE = 5, ACK = 9 }

M.new = function(spec)
  spec = spec or {}
  local SW = spec.seatwire                 -- core_seatwire（注入；测试可换假模块）
  local V = spec.view                      -- view_lobby 实例（可选：只测控制器时可不给）
  local log = spec.log or function() end
  local read = spec.read                   -- function() -> sint, seats, seatsHi
  local send = spec.send                   -- function(kind, arg)
  local selfNo = spec.selfNo or function() return nil end
  local nowFn = spec.now or function() return 0 end
  local onExit = spec.onExit               -- 按「返回」时通知 main（关大厅回标题）

  local S = {}
  S.live = false

  local lastSint = nil
  local frame = nil
  local recvAt = 0
  local lastVer = -1
  local lastStage = 0
  local lastAckVer = -1
  local rejects, accepts = 0, 0
  local sel = 1
  local myVote = nil
  local canvas = spec.canvas or { W = 1600, H = 900 }
  local device = spec.device or 'pc'

  local function readVars()
    if not read then return nil end
    local ok, a, b, c = pcall(read)
    if not ok then return nil end
    if a == nil and b == nil and c == nil then return nil end
    return tonumber(a) or 0, tonumber(b) or 0, tonumber(c) or 0
  end

  function S.setCanvas(w, h) if w and h then canvas = { W = w, H = h } end end
  function S.setDevice(d) device = (d == 'mobile') and 'mobile' or 'pc' end
  function S.setView(v) V = v end
  function S.setSeatwire(m) SW = m end

  function S.stage() return (frame and frame.stage) or 0 end
  function S.frame() return frame end
  function S.version() return (frame and frame.version) or -1 end
  function S.selection() return sel end
  function S.setSelection(i) sel = math.max(1, math.floor(tonumber(i) or 1)) end
  function S.myVote() return myVote end
  function S.stats()
    return { accepts = accepts, rejects = rejects, stage = S.stage(),
      version = S.version(), live = S.live }
  end

  -- ===== 模型 / 描述 =====
  function S.model()
    if not (frame and V) then return nil end
    -- 本局对数 = floor(非观战人数 / 2)，clamp 1..4 —— 与大厅图 graph.ts 的 activePairs 同一条公式。
    -- 必须从 players 推：SINT 里没有 activePairs 字段；不传的话 view_lobby 会退化成"按已坐满的对数推、
    -- 空盘按 4 对"，2 人局会显示「0/4 对已准备」并放开 8 个槽（服务端只收 1..2 ⇒ 点 3 号槽静默无效）。
    local players = tonumber(frame.players) or 0
    local active = math.floor(players / 2)
    if active < 1 then active = 1 elseif active > 4 then active = 4 end
    return V.model(frame, { playerNo = selfNo(), now = nowFn(), recvAt = recvAt,
      activePairs = active })
  end

  function S.nodes()
    local m = S.model()
    if not m then return {} end
    return V.screen(m, { canvas = canvas, device = device, myVote = myVote })
  end

  -- ===== 选择态缺省 =====
  -- VOTE：默认停在「我投过的卡」，没投过停合作；SEAT：优先自己已占的槽，否则第一个空槽；
  -- READY：默认是本对。阶段一变就重算（否则从 SEAT 回 VOTE 时会停在 8 号槽）。
  function S.defaultSel()
    local m = S.model()
    local st = S.stage()
    if st == (SW.STAGE and SW.STAGE.VOTE or 1) then
      return (myVote ~= nil) and (myVote + 1) or 1
    elseif st == (SW.STAGE and SW.STAGE.SEAT or 2) then
      if m and m.me and m.me.spectator == 0 then
        return m.me.pair * 2 + m.me.role + 1
      end
      local maxSlot = (m and m.activePairs or 1) * 2
      for i = 1, maxSlot do
        local p = m and m.pairs and m.pairs[math.floor((i - 1) / 2) + 1]
        local n = p and (((i % 2 == 1) and p.rot or p.act) or 0) or 0
        if n == 0 then return i end
      end
      return 1
    elseif st == (SW.STAGE and SW.STAGE.READY or 3) then
      return ((m and m.me and m.me.pair) or 0) + 1
    end
    return 1
  end

  -- ===== 发动作 =====
  local function emit(kind, arg, tag)
    if not send then
      log('lobby send skipped (no transport) ' .. tostring(tag))
      return true
    end
    local ok, res = pcall(send, kind, arg)
    if not ok then
      log('lobby send fail ' .. tostring(tag) .. ' :: ' .. tostring(res))
      return false
    end
    if res == false then
      log('lobby send refused ' .. tostring(tag))
      return false
    end
    return true
  end

  function S.ack()
    if lastVer < 0 then return false end
    return emit(M.KIND.ACK, lastVer, 'ack=' .. lastVer)
  end

  function S.vote(arg)
    if S.stage() ~= (SW.STAGE and SW.STAGE.VOTE or 1) then return false end
    arg = tonumber(arg) or 0
    if arg ~= 0 and arg ~= 1 then return false end
    myVote = arg
    sel = arg + 1
    return emit(M.KIND.VOTE, arg, 'vote=' .. arg)
  end

  function S.claim(slot)
    if S.stage() ~= (SW.STAGE and SW.STAGE.SEAT or 2) then return false end
    slot = math.floor(tonumber(slot) or 0)
    local m = S.model()
    local maxSlot = (m and m.activePairs or 1) * 2
    if slot < 1 or slot > maxSlot then
      log('lobby claim out of range slot=' .. slot .. ' max=' .. maxSlot)
      return false
    end
    sel = slot
    return emit(M.KIND.CLAIM, slot, 'claim=' .. slot)
  end

  function S.ready(pair)
    if S.stage() ~= (SW.STAGE and SW.STAGE.READY or 3) then return false end
    pair = math.floor(tonumber(pair) or 0)
    local m = S.model()
    local maxPair = (m and m.activePairs) or 1
    if pair < 1 or pair > maxPair then
      log('lobby ready out of range pair=' .. pair .. ' max=' .. maxPair)
      return false
    end
    sel = pair
    return emit(M.KIND.READY, pair, 'ready=' .. pair)
  end

  function S.force()
    if S.stage() ~= (SW.STAGE and SW.STAGE.READY or 3) then return false end
    return emit(M.KIND.FORCE, 0, 'force')
  end

  -- ===== 每拍读一次：版本栅栏 + 快照变化才刷新 recvAt =====
  function S.tick()
    local sint, lo, hi = readVars()
    if sint == nil then return false end
    local ok, same = pcall(SW.sameFrame, sint, lo, hi)
    if not ok or not same then
      rejects = rejects + 1
      if rejects == 1 or rejects % 30 == 0 then
        log('lobby frame rejected (三份版本不一致) n=' .. rejects)
      end
      return false
    end
    if sint == lastSint then return false end        -- 快照没变（同一次读重复）⇒ 不重建
    lastSint = sint
    recvAt = nowFn()                                  -- 新快照的到达时刻（本地倒计时基准）
    local okD, f = pcall(SW.decode, sint, lo, hi)
    if not okD or type(f) ~= 'table' then
      log('lobby decode fail :: ' .. tostring(f))
      return false
    end
    frame = f
    accepts = accepts + 1
    if frame.version ~= lastVer then
      local prev = lastVer
      lastVer = frame.version
      if prev >= 0 and frame.stage ~= lastStage then
        myVote = nil
        sel = S.defaultSel()
      end
      lastStage = frame.stage
      if lastAckVer ~= frame.version then
        lastAckVer = frame.version
        S.ack()
      end
    end
    return true
  end

  -- ===== 输入 =====
  -- 返回 true = 已消费（main 的 dispatch 据此不再往下派发，防大厅按键漏进玩法）。
  -- phase=='up' 直接吞掉：大厅没有长按语义，但抬起若漏下去会去清底层盘的 DAS。
  function S.onAction(action, keyName, phase)
    if not S.live then return false end
    if phase == 'up' then return true end
    local st = S.stage()
    local m = S.model()
    local ST = SW.STAGE or { VOTE = 1, SEAT = 2, READY = 3, COUNT = 4, PLAY = 5 }

    if st == ST.VOTE then
      if action == 'left' then sel = 1 return true end
      if action == 'right' then sel = 2 return true end
      if action == 'confirm' then return S.vote(sel - 1) end
      if action == 'mode1' then return S.vote(0) end
      if action == 'mode2' then return S.vote(1) end
    elseif st == ST.SEAT then
      local maxSlot = (m and m.activePairs or 1) * 2
      if action == 'left' then
        sel = sel - 1
        if sel < 1 then sel = maxSlot end
        return true
      end
      if action == 'right' then
        sel = sel + 1
        if sel > maxSlot then sel = 1 end
        return true
      end
      if action == 'confirm' then return S.claim(sel) end
    elseif st == ST.READY then
      if action == 'confirm' then
        local pair = (m and m.me and m.me.spectator == 0) and (m.me.pair + 1) or sel
        return S.ready(pair)
      end
      if action == 'mode1' then return S.ready(1) end
      if action == 'mode2' then return S.ready(2) end
      if action == 'mode3' then return S.force() end
    end

    if action == 'back' then
      if onExit then pcall(onExit) end
      return true
    end
    return false
  end

  function S.reset()
    lastSint, frame, recvAt = nil, nil, 0
    lastVer, lastStage, lastAckVer = -1, 0, -1
    sel, myVote = 1, nil
    rejects, accepts = 0, 0
  end

  return S
end

return M