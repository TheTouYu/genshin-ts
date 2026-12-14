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
   core_seatwire.decode(sint, lo, hi)    -- 一帧 → { stage, mode, votes, players, waiting, pairs, slots }
                                          --   waiting=1（v1.4)= 服务端在等在场玩家客户端载入
   view_lobby.model(frame, o)            -- 一帧 + 我是谁 → 屏上要用的纯数据
   view_lobby.screen(model, o)           -- → node 数组
   send(kind, arg)                        -- game.ServerSignal('tetris_lobby_action') 三个 int

 本地倒计时：服务端 secondsLeft 不进 version（契约 §4.3），所以 model 用
 「快照 + 本地时间差」自己走表——recvAt 只在**快照变化**时刷新，否则秒数会被每帧重置。

 动作编码（唯一真源 = examples/tetris-lobby/src/graph.ts 顶部常量）：
   VOTE=1 (arg 0=合作 1=对抗) · CLAIM=2 (arg 1..8 槽序) · READY=3 (arg 1..4 对号)
   FORCE=5 · ACK=9 (arg=version)

 v1.4（2026-12-10，服务端图 v1.4）三件事：
   · 可改票：VOTE 阶段每次点模式卡都发 VOTE（服务端先减后加），不只在"第一次"发；日志区分 first / change。
   · waiting 透传：decode 的 waiting 原样进 view_lobby.model（等待载入时倒计时胶囊改等待文案）。
   · ACK 补发：服务端用 ACK 判断"该玩家客户端已载入"（全员 ACK 才开投票倒计时）。首拍 ACK 时
     selfNo 可能还是 nil/0（tetris_seat 还没盖下来）⇒ 服务端记不到身份。本层记住上次 selfNo，
     它从 nil/0 变成有效值的那一拍把 lastAckVer 清成 -1，下一拍再 ACK 一次（快照没变也要发）。

 契约：Lua 5.3；不 print（日志走注入的 log）；不 require；chunk 顶层只有表与函数；return M。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.3-scr-lobby'

-- v11 桌面壳：窗口 chrome/两档透明度/最小化/置顶全部上移到 lua/tetris/shell.lua（§14.13.6）。
-- 本控制器只保留「帧解码 + 版本栅栏 + 选择态 + 动作分发」，渲染交给 shell 的 tick。

-- 动作 kind（与 graph.ts 的 KIND_* 逐值相同；测试断言这份表，防单边改）
-- v1.1：READY 改成**逐人**（服务端按发送者身份定位槽位，arg 只是兼容/兜底）；
-- 新增 PLAY_READY=4（对局屏准备闸）、AGAIN=6 / BACK=7（结算回大厅，设计 §14.5）。
M.KIND = { VOTE = 1, CLAIM = 2, READY = 3, PLAY_READY = 4, FORCE = 5, AGAIN = 6, BACK = 7, ACK = 9 }

-- hitId 反解（T10c）。**运行时优先用注入的 view.parseId**（唯一真源在 view_lobby.M.parseId），
-- 这里的副本只服务「没注入 view 的 headless 控制器测试」；L0 用全词表对拍两份实现，漂移即报红。
M.parseId = function(id)
  local s = tostring(id or '')
  local a, b = s:match('^(%a+)%.(.+)$')
  if a == 'vote' then
    if b == 'coop' then return 'vote', 0 end
    if b == 'pvp' then return 'vote', 1 end
    return nil
  end
  if a == 'seat' then
    if b == 'random' then return 'random', 0 end
    local n = tonumber(b)
    if n then return 'seat', math.floor(n) end
  end
  if a == 'ready' then
    local n = tonumber(b)
    if n then return 'ready', math.floor(n) end
  end
  -- v11 窗口壳：win = 整窗（无后缀，先于正则分支）；win.min = 右上「—」
  if s == 'win' then return 'win', 0 end
  if a == 'win' then
    if b == 'min' then return 'min', 0 end
    return 'win', 0
  end
  return nil
end

M.new = function(spec)
  spec = spec or {}
  local SW = spec.seatwire                 -- core_seatwire（注入；测试可换假模块）
  local V = spec.view                      -- view_lobby 实例（可选：只测控制器时可不给）
  local log = spec.log or function() end
  local read = spec.read                   -- function() -> sint, seats, seatsHi
  local send = spec.send                   -- function(kind, arg)
  local selfNo = spec.selfNo or function() return nil end
  local nowFn = spec.now or function() return 0 end
  local random = spec.random or math.random
  local onExit = spec.onExit               -- 按「返回」时通知 main（关大厅回标题）
  -- v2.1：点击被拒时的可见反馈（main 注入 mpPrompt）。旧实现拒绝路径只 log，
  -- 真机上表现为「点了没反应」——玩家无法区分"没点到"与"现在不能点"。
  local onHint = spec.onHint

  local S = {}
  S.live = false
  local previewEnabled = spec.preview == true

  local lastSint = nil
  local frame = nil
  local recvAt = 0
  local lastVer = -1
  local lastStage = 0
  local lastAckVer = -1
  local lastSelfNo = nil   -- v1.4：上次读到的 selfNo（用于「身份就绪后补发 ACK」）
  local rejects, accepts = 0, 0
  local sel = 1
  local myVote = nil
  local pending = nil
  local feedback = nil
  local feedbackAt = 0
  local function hint(text)
    feedback, feedbackAt = text, nowFn()
    if onHint then pcall(onHint, text) end
  end
  local function waiting(kind, arg)
    if pending and pending.kind ~= M.KIND.READY and nowFn() - pending.at >= 3 then
      if pending.kind == M.KIND.VOTE then myVote = nil end
      pending = nil
    end
    if pending and (kind ~= M.KIND.VOTE or pending.arg == arg) then
      hint('请求已发送，等待同步…')
      return true
    end
    return false
  end
  local canvas = spec.canvas or { W = 1600, H = 900 }
  local device = spec.device or 'pc'
  -- v1.1：本机服务端只开 1 对（2 人）正式对局，其余玩家进观战席。
  -- 客户端算 activePairs 必须与 graph.ts 的 maxPairs 同值，否则 SEAT 屏会放开服务端不接受的槽。
  local maxPairs = tonumber(spec.maxPairs) or 1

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
  function S.setPreview(on) previewEnabled = on == true end
  function S.openPreview() previewEnabled = true end
  function S.closePreview() previewEnabled = false end
  function S.isPreview()
    return previewEnabled and not (frame and (tonumber(frame.stage) or 0) > 0
      and (tonumber(frame.players) or 0) > 1)
  end

  function S.stage() return (S.isPreview() and 1) or (frame and frame.stage) or 0 end
  function S.frame() return frame end
  function S.version() return (frame and frame.version) or -1 end
  function S.selection() return sel end
  function S.setSelection(i) sel = math.max(1, math.floor(tonumber(i) or 1)) end
  function S.myVote() return myVote end
  function S.stats()
    return { accepts = accepts, rejects = rejects, stage = S.stage(),
      version = S.version(), live = S.live }
  end

  -- ===== T10c 交互态（悬停 / 按下 / 键盘选中）=====
  -- 三态由**控制器持有、view 只读**：view_lobby 是纯描述，重放整屏时不该记得任何状态
  -- （render 按字段 diff，同 key 集重放不会重建控件）。
  local hoverId, pressId = nil, nil
  local onHoverHook, onPressHook = spec.onHover, spec.onPress

  function S.setHover(id, on)
    if on then hoverId = id elseif hoverId == id then hoverId = nil end
  end
  function S.setPress(id, on)
    if on then pressId = id elseif pressId == id then pressId = nil end
  end
  function S.hoverId() return hoverId end
  function S.pressId() return pressId end
  -- 内容签名（shell 只在签名变化时重放；stage/version/倒计时/选择态/三态都进）
  function S.sigKey()
    local m = S.model()
    if not m then return 'none' end
    return table.concat({ tostring(m.stage), tostring(m.version), tostring(S.isPreview()),
      string.format('%.1f', tonumber(m.left) or 0), tostring(sel), tostring(myVote),
      tostring(m.players), tostring(m.me and m.me.pair or -1),
      tostring(m.me and m.me.role or -1), tostring(m.me and m.me.spectator or 0),
      tostring(hoverId), tostring(pressId), tostring(m.pending and m.pending.kind),
      tostring(m.pending and m.pending.arg), tostring(m.feedback), tostring(m.guidePhase) }, '|')
  end

  -- 当前键盘/手柄选中项 → hitId（与 defaultSel 同一套 sel 口径，不再造第二个"选中"）
  function S.focusId()
    local st = S.stage()
    local ST = SW.STAGE or { VOTE = 1, SEAT = 2, READY = 3, COUNT = 4, PLAY = 5 }
    if st == ST.VOTE then return (sel == 2) and 'vote.pvp' or 'vote.coop' end
    if st == ST.SEAT then return 'seat.' .. tostring(sel) end
    if st == ST.READY then
      local m = S.model()
      if m and m.me and m.me.spectator == 0 then return 'ready.' .. tostring(m.me.pair + 1) end
      return nil
    end
    return nil
  end

  -- ===== 模型 / 描述 =====
  function S.model()
    if not V then return nil end
    if S.isPreview() then
      local preview = V.model({ stage = 1, mode = 0, players = 1, waiting = 1,
        left = 0, version = -1, slots = {}, votes = {}, ready = {}, pairs = {}, readySlots = {} },
        { playerNo = 0, now = nowFn(), recvAt = nowFn(), activePairs = 1 })
      preview.preview = true
      preview.readOnly = true
      return preview
    end
    if not frame then return nil end
    -- 本局对数 = floor(非观战人数 / 2)，clamp 1..4 —— 与大厅图 graph.ts 的 activePairs 同一条公式。
    -- 必须从 players 推：SINT 里没有 activePairs 字段；不传的话 view_lobby 会退化成"按已坐满的对数推、
    -- 空盘按 4 对"，2 人局会显示「0/4 对已准备」并放开 8 个槽（服务端只收 1..2 ⇒ 点 3 号槽静默无效）。
    -- v1.2：1v1（mode=1 且 2 人）= 2 个 solo 对（对=队，同一玩家双填两槽），上限不再受合作 maxPairs 夹。
    local players = tonumber(frame.players) or 0
    local active
    if frame.mode == 1 and players == 2 then
      active = 2
    else
      active = math.floor(players / 2)
      if active < 1 then active = 1 elseif active > maxPairs then active = maxPairs end
    end
    local model = V.model(frame, { playerNo = selfNo(), now = nowFn(), recvAt = recvAt,
      activePairs = active })
    if pending and pending.kind ~= M.KIND.READY and nowFn() - pending.at >= 3 then
      if pending.kind == M.KIND.VOTE then myVote = nil end
      pending = nil
      hint('同步超时，请重试')
    end
    model.pending = pending and { kind = pending.kind, arg = pending.arg } or nil
    model.feedback = feedback and nowFn() - feedbackAt < 3 and feedback or nil
    model.guidePhase = math.floor(nowFn() * 2) % 2
    model.preview = false
    model.readOnly = false
    return model
  end

  -- v11：内容节点只给 view_lobby（不再带窗口 alpha/minimized —— 那是 shell 的事）。
  -- opts 由 shell 注入：hover/press（窗口级聚合后的 id）与三个回调。
  function S.nodes(opts)
    opts = opts or {}
    local m = S.model()
    if not m then return {} end
    local hv = opts.hover
    if hv == nil then hv = hoverId end
    local pr = opts.press
    if pr == nil then pr = pressId end
    return V.screen(m, {
      canvas = canvas, device = device, myVote = myVote,
      focus = S.focusId(), hover = hv, press = pr,
      -- 回调只转交 hitId：控件只在创建那一刻注册监听（render.create），闭包必须只捕获字符串。
      -- shell 注入的 ctx 回调优先（窗口级 hover 聚合在 shell 里）；没有就落回控制器自己的三态。
      onHover = opts.onHover or function(id, on)
        S.setHover(id, on)
        if onHoverHook then pcall(onHoverHook, id, on) end
      end,
      onPress = opts.onPress or function(id, on)
        S.setPress(id, on)
        if onPressHook then pcall(onPressHook, id, on) end
      end,
      onActivate = opts.onActivate or function(id) S.activate(id) end,
    })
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

  local function request(kind, arg, tag)
    if waiting(kind, arg) then return false end
    local m = S.model()
    if not emit(kind, arg, tag) then hint('请求未发送，请重试') return false end
    pending = { kind = kind, arg = arg, at = nowFn(), stage = S.stage(),
      ready = m and m.me and m.me.ready }
    hint('请求已发送，等待同步…')
    return true
  end

  function S.ack()
    if S.isPreview() or lastVer < 0 then return false end
    return emit(M.KIND.ACK, lastVer, 'ack=' .. lastVer)
  end

  function S.vote(arg)
    if S.isPreview() then return false end
    if S.stage() ~= (SW.STAGE and SW.STAGE.VOTE or 1) then return false end
    arg = tonumber(arg) or 0
    if arg ~= 0 and arg ~= 1 then return false end
    -- v1.1（P6）：少于 4 人凑不出两队，对抗卡在视图里是禁用态；这里再拦一层，
    -- 保证「灰掉的项点了也不发信号」（视觉禁用与行为禁用同一条口径）。
    if arg == 1 then
      local m = S.model()
      if m and m.pvpEnabled == false then
        log('lobby vote pvp disabled players<4')
        return false
      end
    end
    -- 改选仍可发票，同模式连点由本地 pending 拦住。
    if waiting(M.KIND.VOTE, arg) then return false end
    local prevVote = myVote
    if prevVote == arg then hint('已选择这个模式') return false end
    if not request(M.KIND.VOTE, arg, 'vote=' .. arg) then return false end
    myVote = arg
    sel = arg + 1
    if prevVote == nil then
      log('lobby vote first=' .. tostring(arg))
    else
      log('lobby vote change ' .. tostring(prevVote) .. '->' .. tostring(arg))
    end
    return true
  end

  function S.claim(slot)
    if S.isPreview() then return false end
    if S.stage() ~= (SW.STAGE and SW.STAGE.SEAT or 2) then
      hint('当前不能选择职责，请等待位置选择')
      return false
    end
    slot = math.floor(tonumber(slot) or 0)
    local m = S.model()
    local maxSlot = (m and m.activePairs or 1) * 2
    if slot < 1 or slot > maxSlot then
      log('lobby claim out of range slot=' .. slot .. ' max=' .. maxSlot)
      return false
    end
    if m and m.me and m.me.slot ~= nil then
      hint('你已入座，等待队友准备')
      return false
    end
    if m and m.pairs then
      local p = m.pairs[math.floor((slot - 1) / 2) + 1] or {}
      if (tonumber(slot % 2 == 1 and p.rot or p.act) or 0) > 0 then
        hint('这个位置已有玩家，请选择空位')
        return false
      end
    end
    sel = slot
    local sent = request(M.KIND.CLAIM, slot, 'claim=' .. slot)
    if sent then hint('正在认领该职责，等待同步…') end
    return sent
  end

  -- v1.1：准备是**逐人**语义（服务端按发送者身份置自己那一槽）；arg 仍带本对号，
  -- 只用于兜底与日志可读性。第一次按=准备，再按=取消。
  function S.ready(pair)
    if S.isPreview() then return false end
    if S.stage() ~= (SW.STAGE and SW.STAGE.READY or 3) then return false end
    pair = math.floor(tonumber(pair) or 0)
    local m = S.model()
    local maxPair = (m and m.activePairs) or 1
    if pair < 1 or pair > maxPair then
      log('lobby ready out of range pair=' .. pair .. ' max=' .. maxPair)
      return false
    end
    sel = pair
    return request(M.KIND.READY, pair, 'ready=' .. pair)
  end

  -- 对局屏准备闸（stage=PLAY）：每人一次，服务端收齐才 RUN。
  function S.playReady()
    if S.isPreview() then return false end
    if S.stage() ~= (SW.STAGE and SW.STAGE.PLAY or 5) then return false end
    local m = S.model()
    local slot = (m and m.me and m.me.spectator == 0) and (m.me.pair * 2 + m.me.role + 1) or 0
    return emit(M.KIND.PLAY_READY, slot, 'playready=' .. tostring(slot))
  end

  function S.again()
    if S.isPreview() then return false end
    if S.stage() ~= (SW.STAGE and SW.STAGE.SETTLE or 7) then return false end
    return emit(M.KIND.AGAIN, 0, 'again')
  end

  function S.back()
    if S.isPreview() then return false end
    if S.stage() ~= (SW.STAGE and SW.STAGE.SETTLE or 7) then return false end
    return emit(M.KIND.BACK, 0, 'back')
  end

  -- ===== 点击分发（T10c）：热区的唯一入口 =====
  -- 这里同时是**可操作性守卫**的落点：view 端一律绑回调（否则"先禁用后启用"的项绑不上监听），
  -- 所以「不该发的信号」必须在这层拦住 —— 拦在这里的好处是 headless 可测。
  local function mineSlot()
    local m = S.model()
    if not (m and m.me and m.me.spectator == 0) then return nil end
    return m.me.pair * 2 + m.me.role + 1
  end
  local function slotOcc(slot)
    local m = S.model()
    local p = m and m.pairs and m.pairs[math.floor((slot - 1) / 2) + 1]
    if not p then return 0 end
    return tonumber(((slot % 2 == 1) and p.rot or p.act)) or 0
  end

  function S.activate(id)
    if S.isPreview() or id == nil then return false end
    local parser = (V and V.parseId) or M.parseId
    local kind, arg = parser(id)
    log('lobby act id=' .. tostring(id))     -- L1 锚：点击真的落到控制器上了没有
    if kind == 'vote' then return S.vote(arg) end
    if kind == 'seat' then
      if slotOcc(arg) ~= 0 and mineSlot() ~= arg then
        log('lobby seat busy slot=' .. tostring(arg))
        hint('这个位置已有玩家，请选择空位')
        return false
      end
      return S.claim(arg)
    end
    if kind == 'ready' then
      local m = S.model()
      local mine = m and m.me and m.me.spectator == 0 and (m.me.pair + 1 == arg)
      if not mine then
        log('lobby ready not-mine pair=' .. tostring(arg))
        -- v2.1 兜底（2026-12-10 真机「移动端点准备没反应」）：本地 me 解析失败
        -- （selfNo 还没读到 / 座位表还没同步 / 首屏控件状态旧）时不要吞掉这次点击 ——
        -- 服务端按 seat 反查身份，客户端只负责把「点了哪个对」发出去；发错服务端会 ignore，
        -- 但「发都不发」就必然静默无反应（也是这次真机日志里零 lobby-action 的唯一解释之一）。
        if S.stage() == (SW.STAGE and SW.STAGE.READY or 3) then
          return S.ready(arg)
        end
        if onHint then pcall(onHint, '还没到准备阶段') end
        return false
      end
      local ok = S.ready(arg)
      if not ok and onHint then pcall(onHint, '准备请求没发出去（请稍后再点一次）') end
      return ok
    end
    if kind == 'random' then return S.randomSeat() end
    log('lobby act unknown id=' .. tostring(id))
    return false
  end

  -- 随机分配（设计 §14 N3「自选 + 随机按钮兜底」）：只挑**本局对内的空槽**；
  -- 乱数源可注入（spec.random），否则 headless 测不出"挑中的是不是空槽"。
  function S.randomSeat()
    if S.isPreview() then return false end
    if S.stage() ~= (SW.STAGE and SW.STAGE.SEAT or 2) then return false end
    local m = S.model()
    if not m then return false end
    local maxSlot = (m.activePairs or 1) * 2
    local free = {}
    for i = 1, maxSlot do
      if slotOcc(i) == 0 then free[#free + 1] = i end
    end
    if #free == 0 then
      log('lobby random no-free-slot')
      return false
    end
    local pick = tonumber(random(1, #free)) or 1
    pick = math.floor(pick)
    if pick < 1 then pick = 1 elseif pick > #free then pick = #free end
    log('lobby random slot=' .. tostring(free[pick]) .. ' free=' .. tostring(#free))
    return S.claim(free[pick])
  end

  function S.force()
    if S.isPreview() then return false end
    if S.stage() ~= (SW.STAGE and SW.STAGE.READY or 3) then return false end
    return emit(M.KIND.FORCE, 0, 'force')
  end

  -- ===== 每拍读一次：版本栅栏 + 快照变化才刷新 recvAt =====
  function S.tick()
    local sint, lo, hi = readVars()
    if sint == nil then return false end
    -- v1.4 ACK 补发：服务端靠 ACK 判「该玩家客户端已载入」（全员 ACK 才开投票倒计时），
    -- 而首拍 ACK 时 selfNo 可能还是 nil/0（tetris_seat 还没盖下来）⇒ 服务端记不到身份。
    -- 记住上次 selfNo；它从 nil/0 变成有效值的那一拍把 lastAckVer 清成 -1，本拍/下一拍再 ACK 一次。
    -- ⚠ 必须在「快照没变就 return」之前判断：身份就绪往往发生在同一版本快照里（version 不变）。
    local selfNow = tonumber(selfNo() or 0) or 0
    if selfNow > 0 and (lastSelfNo == nil or lastSelfNo <= 0) then
      lastAckVer = -1
      log('lobby selfNo=' .. selfNow .. ' ack-resend armed'
        .. (frame and (' v=' .. tostring(frame.version)) or ''))
    end
    lastSelfNo = selfNow
    local ok, same = pcall(SW.sameFrame, sint, lo, hi)
    if not ok or not same then
      rejects = rejects + 1
      if rejects == 1 or rejects % 30 == 0 then
        log('lobby frame rejected (三份版本不一致) n=' .. rejects)
      end
      return false
    end
    if sint == lastSint then
      -- 快照没变（同一次读重复）⇒ 正常不重建；但若刚补到身份，必须把当前版本 ACK 补出去
      if frame and lastAckVer ~= frame.version then
        lastAckVer = frame.version
        if not S.isPreview() and (tonumber(frame.stage) or 0) > 0
            and (tonumber(frame.players) or 0) > 1 then S.ack() end
      end
      return false
    end
    lastSint = sint
    recvAt = nowFn()                                  -- 新快照的到达时刻（本地倒计时基准）
    local okD, f = pcall(SW.decode, sint, lo, hi)
    if not okD or type(f) ~= 'table' then
      log('lobby decode fail :: ' .. tostring(f))
      return false
    end
    frame = f
    if pending then
      local m = S.model()
      if pending and (frame.stage ~= pending.stage
        or (pending.kind == M.KIND.CLAIM and m and m.me.slot ~= nil)
        or (pending.kind == M.KIND.READY and m and m.me.ready ~= pending.ready)) then
        local doneKind = pending.kind
        pending = nil
        if doneKind == M.KIND.CLAIM then
          hint('已认领该职责，等待队友准备')
        else
          hint('已同步')
        end
      end
    end
    accepts = accepts + 1
    -- v1.1 诊断锚（真机 f23 唯一可读的服务端状态）：每版本一行，数字全部可读。
    -- 2026-12-09 17:0x 那次「闪一下/单机」就是靠这类行 + 服务端 f22 才定位到定时器串台。
    if frame.version ~= lastVer then
      local s1 = (frame.slots and frame.slots[1]) or 0
      local s2 = (frame.slots and frame.slots[2]) or 0
      local r1 = (frame.pairs and frame.pairs[1]) or {}
      log('lobby frame v=' .. tostring(frame.version) .. ' st=' .. tostring(frame.stage)
        .. ' players=' .. tostring(frame.players) .. ' slots=' .. tostring(s1) .. ',' .. tostring(s2)
        .. ' ready=' .. tostring(r1.rotReady and 1 or 0) .. tostring(r1.actReady and 1 or 0)
        .. ' mode=' .. tostring(frame.mode) .. ' left=' .. tostring(math.floor((frame.left or 0) + 0.5))
        .. ' wait=' .. tostring(frame.waiting or 0))
    end
    if frame.version ~= lastVer then
      local prev = lastVer
      lastVer = frame.version
      if prev >= 0 and frame.stage ~= lastStage then
        myVote = nil
        sel = S.defaultSel()
        hoverId, pressId = nil, nil        -- 换屏后旧 hitId 不存在了，留着只会让 view 白比一轮
      end
      lastStage = frame.stage
    end
    -- ACK：每个 version 一次；身份刚就绪时 lastAckVer=-1 ⇒ 这里补发同一版本
    if lastAckVer ~= frame.version then
      lastAckVer = frame.version
      if not S.isPreview() and (tonumber(frame.stage) or 0) > 0
          and (tonumber(frame.players) or 0) > 1 then S.ack() end
    end
    return true
  end

  -- ===== 输入 =====
  -- 返回 true = 已消费（main 的 dispatch 据此不再往下派发，防大厅按键漏进玩法）。
  -- phase=='up' 直接吞掉：大厅没有长按语义，但抬起若漏下去会去清底层盘的 DAS。
  function S.onAction(action, keyName, phase)
    if not S.live then return false end
    if S.isPreview() then return true end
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
    elseif st == ST.PLAY then
      if action == 'confirm' then return S.playReady() end
    elseif st == ST.SETTLE then
      if action == 'confirm' or action == 'mode1' then return S.again() end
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
    lastSelfNo = nil
    sel, myVote = 1, nil
    pending, feedback, feedbackAt = nil, nil, 0
    hoverId, pressId = nil, nil
    rejects, accepts = 0, 0
  end

  return S
end

return M
