--[[==========================================================================
 tetris/scr_guide.lua —— v14 §2 教学/练习独立控制器（单人与新多人共用）
 ----------------------------------------------------------------------------
 与 main.lua 的边界：本模块不 require 任何模块、不碰 game.*、不 print；
   · 依赖注入：spec.core（core_guide）、spec.config（可选）、spec.storage（解锁位）、
     spec.env（回调）、spec.now / spec.log / spec.warn / spec.skill。
   · 控制器自己持有独立练习盘（core_guide.newPractice）：所有普通动作、种子、
     实际结果验证与渲染数据都在这里，不碰 main 的正式棋盘——单机中接受邀请不会污染原盘。
   · 视图渲染由 view_guide.screen(model, opts) 完成；控制器只产出 model 并调 env.render。

 状态机（S.phase）：idle → teach（逐步验证）→ free（自由练习）→ formal（正式局）→ done
                              ↘ timeout（多人超时：先显示原因 TIMEOUT_HOLD 秒，再 env.onTimeout）
   · 首次（该职责未解锁）begin 进 teach；解锁后 begin 直接进 free（可「重新学习」回 teach）。
   · teach 中每步只有「该动作实际生效」才打勾（S.play 内部用练习盘结果调 S.onResult/onClear；
     也可由外部直接调 S.onResult(action, applied)）；全部完成 → free。
   · 首次不可跳过（canSkip=false）；解锁后 teach 可 S.skip → 只进 free（不直接开局）。
   · 单人：free 里点「开始正式对局」→ S.startFormal → env.startFormal（main 正式开局）。
   · 多人：free 里「我准备好了」→ S.toggleReady → env.sendReady；RUN 来 → S.onFormalStart。
   · 正式局正常结算 → S.onFormalEnd({completed=true}) → 解锁当前职责位 + storage.save +
     env.sendUnlock；异常离局/超时/观战/练习 → 不解锁（S.abort / completed=false）。

 解锁位（与 core_guide 同）：FULL=1（单人全操作 + 正式 1v1 共用）、ACTION=2、ROTATE=4。
 跨会话持久化：客户端无写存储 API；真实途径 = 调用方注入 storage（main 接 PlayerSelf
   自定义变量 tetris_guide_unlock 读 + 服务端信号 OR 位写，见 .scratch/v14-guide/DESIGN.md）。
   storage 缺省时仅会话内（sessionMask）；读失败/无变量降级为会话内，不报错。

 动作入口（键鼠/触屏统一成字符串 action）：
   S.onAction(action)  → UI 动作（ready/start/skip/relearn/reset/back/confirm/practice）直接处理；
                         游戏动作（left/right/rot/soft/hard/hold/skill1/skill2…）转 S.play；
                         返回 true=控制器已消费（main 不要当普通输入/切屏）。
   S.play(action)      → 在独立练习盘执行并内部调 onResult/onClear；返回 applied, res。
   S.onResult/S.onClear 公开保留（外部/测试可直接驱动验证）。
 契约：Lua 5.3；chunk 顶层只有表与函数；return M；实例方法用点调用（S.begin(...)）。
 ========================================================================]]

local M = {}

M.VERSION = 'v14.1-guide'

local function clamp(v, lo, hi)
  v = tonumber(v) or 0
  if v < lo then return lo elseif v > hi then return hi end
  return v
end

M.new = function(spec)
  spec = spec or {}
  local CORE = assert(spec.core, 'scr_guide: 需要注入 spec.core（core_guide）')
  local cfg = spec.config or {}
  local log = spec.log or function() end
  local storage = spec.storage
  local env = spec.env or {}
  local nowFn = spec.now or function()
    if os and os.clock then return os.clock() end
    return 0
  end
  local WARN = {
    ORANGE = tonumber(spec.warn and spec.warn.ORANGE) or CORE.WARN.ORANGE,
    RED = tonumber(spec.warn and spec.warn.RED) or CORE.WARN.RED,
    LAST = tonumber(spec.warn and spec.warn.LAST) or CORE.WARN.LAST,
  }
  local TIME = {
    TOTAL = tonumber(spec.time and spec.time.TOTAL) or CORE.TIME.TOTAL,
    TIMEOUT_HOLD = tonumber(spec.time and spec.time.TIMEOUT_HOLD) or CORE.TIME.TIMEOUT_HOLD,
    READY_PENDING = tonumber(spec.time and spec.time.READY_PENDING) or CORE.TIME.READY_PENDING,
  }
  local SK = {}
  for k, v in pairs(CORE.SKILL) do SK[k] = v end
  if type(spec.skill) == 'table' then for k, v in pairs(spec.skill) do SK[k] = v end end
  if type(spec.formal) == 'table' then SK.FORMAL = spec.formal end

  local S = { version = M.VERSION }
  S.kind, S.mode, S.role = 'single', 'casual', 'full'
  S.phase = 'idle'
  S.steps, S.current, S.completed, S.stepsDone = {}, 1, 0, false
  S.mask = 0
  S.sessionMask = {}
  S.playerKey = 'local'
  S.skipped = false
  S.total = nil
  S.secondsLeft = 0
  S.timeoutAt = nil
  S.warnLevel = 'normal'
  S.perSecond = false
  S.lastTickSec = nil
  S.timeout = false
  S.timeoutReason = nil
  S.timeoutT = 0
  S.timeoutSent = false
  S.helpOpen = false
  S.clockSynced = false
  S.myReady = false
  S.pendingReady = false
  S.pendingWant = nil
  S.pendingT = 0
  S.pendingLogged = false
  S.readyCount, S.readyTotal = 0, 0
  S.waiting = {}
  S.formalActive = false
  S.spectator = false
  S.fxSeq = 0
  S.feedbackQ = {}
  S.padHeld = nil
  S.renderSig = nil
  S.lastModel = nil
  S.myNo = 0
  S.P = CORE.newPractice({ shapes = cfg.SHAPES, cols = cfg.COLS, rows = cfg.ROWS, skill = SK })
  S.seed = CORE.practiceSeed({ role = 'full' })

  local function emit(name, ...)
    local fn = env[name]
    if not fn then return end
    local ok, err = pcall(fn, ...)
    if not ok then log('guide env.' .. tostring(name) .. ' fail :: ' .. tostring(err)) end
  end
  local function sfx(kind)
    if env.sfx then pcall(env.sfx, kind) end
  end

  local function clearFeedback()
    S.feedbackQ = {}
    S.padHeld = nil
    S.fxSeq = S.fxSeq + 1
  end

  local function pushFeedback(ev)
    ev.board = 'guide'
    ev.t = nowFn()
    S.feedbackQ[#S.feedbackQ + 1] = ev
  end

  -- 把棋盘格坐标统一为 1 基（arenaFeedback 的输入口径）。
  local function pieceCells(p, dy)
    local out = {}
    if not (p and p.cells) then return out end
    for i = 1, #p.cells do
      out[i] = { col = (p.x or 1) + p.cells[i][2] - 1,
        row = (p.y or 1) + dy + p.cells[i][1] - 1 }
    end
    return out
  end

  local function occupied(board, cols, rows, cells)
    local b = {}
    for r = 1, rows do
      local src = board and board[r] or {}
      local row = {}
      for c = 1, cols do row[c] = src[c] or 0 end
      b[r] = row
    end
    for i = 1, #cells do
      local cell = cells[i]
      if cell.row >= 1 and cell.row <= rows and cell.col >= 1 and cell.col <= cols then
        b[cell.row][cell.col] = 1
      end
    end
    return b
  end

  local function fullRows(b, cols, rows)
    local out = {}
    for r = 1, rows do
      local full = true
      for c = 1, cols do if (b[r][c] or 0) == 0 then full = false break end end
      if full then out[#out + 1] = r end
    end
    return out
  end

  local function collidesAt(board, cols, rows, p, dy)
    for i = 1, #p.cells do
      local r = (p.y or 1) + p.cells[i][1] - 1 + dy
      local c = (p.x or 1) + p.cells[i][2] - 1
      if c < 1 or c > cols or r > rows then return true end
      if r >= 1 and (board[r] or {})[c] and board[r][c] ~= 0 then return true end
    end
    return false
  end

  -- 练习盘事件 → 与正式局同一套 arenaFeedback 事件（见 scr_arena feedHostEvent）。
  local function feedbackFor(a, res, pre)
    local pv = pre.pv
    local p = pre.piece
    local cols, rows, board = pv.cols or 10, pv.rows or 20, pv.board or {}
    if not res.applied then
      if a == 'skill1' then
        pushFeedback { type = 'skill-fail', reason = res.reason }
      elseif a ~= 'hold' and p and p.cells then
        pushFeedback { type = 'collide', cells = pieceCells(p, 0), source = 'input' }
      end
      return
    end
    if a == 'left' or a == 'right' then
      pushFeedback { type = 'move', action = a }
    elseif a == 'rot' then
      pushFeedback { type = 'rotate' }
    elseif a == 'hold' then
      pushFeedback { type = 'hold' }
    elseif a == 'skill1' then
      pushFeedback { type = 'skill', cast = true, removed = res.skillRemoved, duration = SK.DUR, left = SK.DUR }
    end
    if res.locked and p then
      local dy = 0
      if a == 'hard' then
        local n = 0
        while n < rows and not collidesAt(board, cols, rows, p, n + 1) do n = n + 1 end
        dy = n
      end
      local cells = pieceCells(p, dy)
      if a == 'hard' or a == 'soft' then
        pushFeedback { type = 'collide', cells = cells, source = 'hard' }
      end
      pushFeedback { type = 'lock', cells = cells, cleared = res.cleared or 0, hard = (a == 'hard') }
      if (res.cleared or 0) > 0 then
        local rowsHit = fullRows(occupied(board, cols, rows, cells), cols, rows)
        pushFeedback { type = 'clear', n = res.cleared, rows = rowsHit }
      end
    end
  end

  local function loadMask(key)
    local stored = 0
    if storage and storage.load then
      local ok, v = pcall(storage.load, key)
      if ok and v ~= nil then stored = math.floor(tonumber(v) or 0)
      elseif not ok then log('guide storage load fail :: ' .. tostring(v)) end
    end
    -- 解锁位单调：会话内刚解锁的位与 storage 值取 OR（服务端 selfGuide 可能滞后一拍，
    -- 不能把本会话刚解锁的本地位盖回 0；下次新会话再以服务端为准）
    return stored | (S.sessionMask[key] or 0)
  end
  local function saveMask(key, mask)
    if key then S.sessionMask[key] = mask end
    if storage and storage.save then
      local ok, err = pcall(storage.save, key, mask)
      if not ok then log('guide storage save fail :: ' .. tostring(err)) end
    end
  end

  -- ===== 查询接口 =====
  S.active = function() return S.phase == 'teach' or S.phase == 'free' or S.phase == 'timeout' end
  S.isFormal = function() return S.phase == 'formal' end
  S.isUnlocked = function(role) return CORE.roleUnlocked(S.mask, role or S.role) end
  S.unlockedMask = function() return S.mask end
  S.setUnlocked = function(mask)
    -- 单调 OR：服务端 selfGuide 到达时不会把本会话刚解锁的位抹掉（解锁不回收）
    S.mask = S.mask | math.floor(tonumber(mask) or 0)
    if S.playerKey then S.sessionMask[S.playerKey] = S.mask end
    log(string.format('guide setUnlocked mask=%d', S.mask))
    if S.active() then S.render() end
    return S.mask
  end
  S.canSkip = function()
    if S.phase ~= 'teach' then return false end
    return S.isUnlocked(S.role)
  end
  S.canRelearn = function()
    return S.phase == 'free' and not S.myReady and not S.pendingReady
  end
  S.canReady = function()
    if S.kind ~= 'multi' then return false end
    if S.phase ~= 'free' then return false end
    if S.timeout or S.pendingReady then return false end
    if S.total and S.total > 0 and (S.secondsLeft or 0) <= 0 then return false end
    return true
  end
  S.timeoutDone = function()
    return S.phase == 'timeout' and S.timeoutT >= TIME.TIMEOUT_HOLD
  end
  S.formalInfo = function()
    return { kind = S.kind, mode = S.mode, role = S.role, playerKey = S.playerKey,
      unlocked = S.isUnlocked(S.role), mask = S.mask, skipped = S.skipped,
      stepsDone = S.stepsDone, formal = S.formalActive }
  end

  -- ===== 模型/渲染 =====
  S.model = function()
    local pv = S.P.snapshot()
    local secLeft = S.secondsLeft or 0
    local warn = S.warnLevel
    if S.phase == 'timeout' then warn = 'timeout'
    elseif S.total and S.total > 0 then warn = CORE.warnLevel(secLeft, WARN) end
    local waiting = {}
    for i = 1, #S.waiting do waiting[i] = S.waiting[i] end
    local waitingText = ''
    if S.kind == 'multi' and S.phase ~= 'timeout' then
      if #waiting > 0 then
        waitingText = (S.myReady and '已就绪 · 还在等：' or '还在等：') .. table.concat(waiting, '、')
      elseif S.myReady then
        waitingText = '已就绪 · 等待其他玩家'
      elseif S.stepsDone then
        waitingText = '等待其他玩家准备'
      end
    end
    local un = S.isUnlocked(S.role)
    return {
      version = M.VERSION,
      kind = S.kind, mode = S.mode, role = S.role, playerKey = S.playerKey,
      roleLabel = CORE.ROLE_LABEL[S.role] or S.role,
      pvp = (S.mode == 'pvp' or S.mode == '1v1' or S.mode == 'solo'),
      phase = S.phase, spectator = S.spectator,
      steps = S.steps, current = S.current, completed = S.completed,
      stepsDone = S.stepsDone, nextAction = S.steps[S.current] or 'done',
      unlocked = un, unlockedAll = CORE.unpackUnlock(S.mask), mask = S.mask,
      canSkip = S.canSkip(), skipped = S.skipped, canRelearn = S.canRelearn(),
      canReady = S.canReady(), pendingReady = S.pendingReady,
      myReady = S.myReady, readyCount = S.readyCount, readyTotal = S.readyTotal,
      waiting = waiting, waitingText = waitingText,
      total = S.total, totalSeconds = S.total, secondsLeft = secLeft,
      countdown = math.ceil(secLeft), warnLevel = warn, perSecond = (warn == 'last'),
      timeout = S.phase == 'timeout', timeoutReason = S.timeoutReason,
      timeoutT = S.timeoutT, timeoutHold = TIME.TIMEOUT_HOLD,
      formalActive = S.formalActive, helpOpen = S.helpOpen,
      holdKeys = CORE.ROLE_ACTIONS[S.role] or CORE.ROLE_ACTIONS.full,
      practice = pv,
      skill = { energy = pv.energy, max = pv.energyMax, cd = pv.cd, cdCeil = math.ceil(pv.cd),
        left = pv.skillLeft, leftCeil = math.ceil(pv.skillLeft), active = pv.skillLeft > 0,
        canCast = pv.canCast, cost = pv.skill.cost, cdTotal = pv.skill.cd, dur = pv.skill.dur,
        line = SK.LINE, extra = SK.EXTRA, lock = SK.LOCK, removeRows = SK.REMOVE_ROWS,
        formal = SK.FORMAL },
      warn = { orange = WARN.ORANGE, red = WARN.RED, last = WARN.LAST },
    }
  end

  S.sigOf = function(m)
    m = m or S.model()
    local p = m.practice or {}
    local pc = p.piece
    local parts = {
      tostring(m.phase), tostring(m.current), tostring(m.completed), tostring(m.stepsDone),
      tostring(m.warnLevel), tostring(m.countdown), tostring(m.timeout),
      tostring(m.myReady), tostring(m.pendingReady), tostring(m.readyCount), tostring(m.readyTotal),
      tostring(m.waitingText), tostring(m.canSkip), tostring(m.canRelearn), tostring(m.canReady),
      tostring(m.unlocked), tostring(m.skill and m.skill.energy), tostring(m.skill and m.skill.cdCeil),
      tostring(m.skill and m.skill.leftCeil), tostring(m.skill and m.skill.canCast),
      tostring(m.skill and m.skill.active), tostring(p.lines), tostring(p.hold), tostring(p.nextName),
      tostring(pc and pc.name), tostring(pc and pc.x), tostring(pc and pc.y),
      tostring(pc and pc.cells and pc.cells[1] and pc.cells[1][1]),
      tostring(pc and pc.cells and pc.cells[1] and pc.cells[1][2]),
      tostring(m.skipped), tostring(m.role), tostring(m.kind), tostring(m.mode),
      tostring(m.secondsLeft), tostring(m.skill and m.skill.canCast), tostring(m.helpOpen),
    }
    return table.concat(parts, '|')
  end

  S.render = function()
    local m = S.model()
    S.lastModel = m
    S.renderSig = S.sigOf(m)
    if env.render then
      local ok, err = pcall(env.render, m)
      if not ok then log('guide render fail :: ' .. tostring(err)) end
    end
    return m
  end
  S.maybeRender = function()
    local m = S.model()
    S.lastModel = m
    local sig = S.sigOf(m)
    if sig ~= S.renderSig then
      S.renderSig = sig
      if env.render then
        local ok, err = pcall(env.render, m)
        if not ok then log('guide render fail :: ' .. tostring(err)) end
      end
    end
    return m
  end

  -- ===== 步骤推进 =====
  local function advanceStep(a)
    S.completed = S.current
    S.current = S.current + 1
    log(string.format('guide step action=%s completed=%d/%d', tostring(a), S.completed, #S.steps))
    if S.current > #S.steps then
      S.stepsDone = true
      S.phase = 'free'
      S.current = #S.steps + 1
      log('guide steps done')
      sfx('done')
    else
      if S.phase == 'teach' and S.steps[S.current] == 'skill1' then
        S.P.refill()
        log('guide skill refill for step')
      end
      sfx('step')
    end
    S.render()
    return true
  end

  S.onResult = function(action, applied, detail)
    if applied ~= true then return false end
    if S.phase ~= 'teach' then return false end
    local a = CORE.canonical(action)
    if not a then return false end
    local want = S.steps[S.current]
    if want == nil then return false end
    if want == a or (want == 'clear' and a == 'clear') then
      return advanceStep(want)
    end
    return false
  end

  S.onClear = function(n)
    n = math.floor(tonumber(n) or 0)
    if n <= 0 then return false end
    if S.phase ~= 'teach' then return false end
    if S.steps[S.current] ~= 'clear' then return false end
    return advanceStep('clear')
  end

  S.onSkillResult = function(ok)
    return S.onResult('skill1', ok == true)
  end

  S.play = function(action)
    if S.helpOpen then return false, nil end
    if S.phase ~= 'teach' and S.phase ~= 'free' then return false, nil end
    local a = CORE.canonical(action)
    if not a or not CORE.GAME_ACTIONS[a] then return false, nil end
    local pre = { pv = S.P.snapshot(), piece = S.P.piece and {
      x = S.P.piece.x, y = S.P.piece.y, cells = S.P.piece.cells } or nil,
      locked = false }
    -- feedbackFor 需要锁块前的棋盘；snapshot 已给出深拷贝。
    local res = S.P.play(a)
    pre.locked = true
    feedbackFor(a, res, pre)
    if res.applied then
      S.onResult(a, true, res)
      if (res.cleared or 0) > 0 then S.onClear(res.cleared) end
      -- 消行演练：当前仍是 clear 步骤、锁块却未消行 → 自动重置回种子盘，避免新手卡死
      if res.locked and (res.cleared or 0) == 0 and S.phase == 'teach'
        and S.steps[S.current] == 'clear' then
        S.P.reset(S.seed, { role = S.role })
        log('guide clear drill retry')
      end
      log(string.format('guide play action=%s applied=1 cleared=%d locked=%s skill=%s',
        a, res.cleared or 0, tostring(res.locked == true), tostring(res.skill == true)))
    else
      log(string.format('guide play action=%s applied=0 reason=%s', a, tostring(res.reason)))
    end
    S.render()
    return res.applied == true, res
  end

  -- ===== 会话生命周期 =====
  S.begin = function(opts)
    opts = opts or {}
    clearFeedback()
    if opts.spectator then
      S.spectator = true
      S.phase = 'idle'
      S.formalActive = false
      log('guide begin ignored: spectator (no teach/no unlock)')
      return false
    end
    S.spectator = false
    local kind = opts.kind or 'single'
    if kind ~= 'multi' and kind ~= 'local' then kind = 'single' end
    S.kind = kind
    S.helpOpen = false
    S.mode = opts.mode or ((kind == 'single') and 'casual' or 'coop')
    local role = CORE.roleKey(opts.role or 'full')
    if not CORE.ROLE_BIT[role] then role = 'full' end
    S.role = role
    S.playerKey = opts.playerKey or ((kind == 'multi') and ('P' .. tostring(opts.myNo or 1)) or 'local')
    if opts.mask ~= nil then
      S.mask = math.floor(tonumber(opts.mask) or 0)
    else
      S.mask = loadMask(S.playerKey)
    end
    if opts.unlocked == true then S.mask = S.mask | CORE.bitOf(role) end
    S.sessionMask[S.playerKey] = S.mask
    S.myNo = math.floor(tonumber(opts.myNo) or 0)
    local steps = opts.steps or CORE.stepsFor({ kind = kind, mode = S.mode, role = role })
    S.steps = {}
    for i = 1, #steps do S.steps[i] = steps[i] end
    S.seed = opts.seed or CORE.practiceSeed({ role = role, kind = kind, mode = S.mode })
    S.P.reset(S.seed, { role = role })
    local total = tonumber(opts.total)
    if kind == 'multi' and total == nil then total = TIME.TOTAL end
    if kind == 'single' and opts.total == nil then total = nil end
    if total and total <= 0 then total = nil end
    S.total = total
    S.secondsLeft = total or 0
    S.clockSynced = false
    if total then
      local hasDeadline = tonumber(opts.timeoutAt) ~= nil
      S.timeoutAt = hasDeadline and tonumber(opts.timeoutAt) or (nowFn() + total)
      S.clockSynced = hasDeadline
      S.secondsLeft = clamp(S.timeoutAt - nowFn(), 0, total)
    else
      S.timeoutAt = nil
    end
    S.warnLevel = total and CORE.warnLevel(S.secondsLeft, WARN) or 'normal'
    S.lastTickSec = nil
    S.perSecond = (S.warnLevel == 'last')
    S.timeout = false
    S.timeoutReason = nil
    S.timeoutT = 0
    S.timeoutSent = false
    S.myReady = opts.myReady == true
    S.pendingReady, S.pendingWant, S.pendingT, S.pendingLogged = false, nil, 0, false
    S.readyCount = math.floor(tonumber(opts.readyCount) or 0)
    S.readyTotal = math.floor(tonumber(opts.readyTotal) or 0)
    S.waiting = {}
    if type(opts.waiting) == 'table' then
      for i = 1, #opts.waiting do S.waiting[i] = tostring(opts.waiting[i]) end
    end
    S.formalActive = false
    S.skipped = false
    local unlocked = S.isUnlocked(role)
    if unlocked and opts.forceTeach ~= true then
      S.phase = 'free'
      S.stepsDone = true
      S.completed = #S.steps
      S.current = #S.steps + 1
    else
      S.phase = 'teach'
      S.stepsDone = false
      S.completed = 0
      S.current = 1
      if S.steps[1] == 'skill1' then S.P.refill() end
    end
    S.renderSig = nil
    log(string.format('guide begin kind=%s mode=%s role=%s key=%s unlocked=%s teach=%s total=%d steps=%d',
      kind, S.mode, role, tostring(S.playerKey), tostring(unlocked), tostring(S.phase == 'teach'),
      math.floor(total or 0), #S.steps))
    emit('onBegin', S.formalInfo())
    S.render()
    return true
  end

  S.skip = function()
    if S.helpOpen or S.phase ~= 'teach' then return false end
    if not S.canSkip() then
      log('guide skip denied locked role=' .. tostring(S.role))
      return false
    end
    S.skipped = true
    S.stepsDone = true
    S.completed = #S.steps
    S.current = #S.steps + 1
    S.phase = 'free'
    log('guide skip -> free role=' .. tostring(S.role))
    sfx('step')
    S.render()
    return true
  end

  S.relearn = function()
    if not S.canRelearn() then return false end
    S.phase = 'teach'
    S.skipped = false
    S.stepsDone = false
    S.completed = 0
    S.current = 1
    S.P.reset(S.seed, { role = S.role })
    if S.steps[1] == 'skill1' then S.P.refill() end
    clearFeedback()
    log('guide relearn role=' .. tostring(S.role))
    S.render()
    return true
  end

  S.resetPractice = function()
    if S.helpOpen or not S.active() or S.phase == 'timeout' then return false end
    S.P.reset(S.seed, { role = S.role })
    clearFeedback()
    log('guide practice reset')
    S.render()
    return true
  end

  S.back = function()
    if S.phase == 'idle' or S.phase == 'done' then return false end
    log('guide back')
    emit('close', 'back')
    return S.abort('back')
  end

  S.abort = function(why)
    if S.phase == 'idle' or S.phase == 'done' then return false end
    local was = S.phase
    S.phase = 'idle'
    S.formalActive = false
    S.helpOpen = false
    S.myReady = false
    S.pendingReady, S.pendingWant, S.pendingT, S.pendingLogged = false, nil, 0, false
    S.timeout = false
    S.timeoutSent = false
    S.timeoutT = 0
    S.timeoutReason = nil
    S.waiting = {}
    clearFeedback()
    log(string.format('guide abort why=%s was=%s (no unlock)', tostring(why or ''), tostring(was)))
    return true
  end

  S.finish = function(why)
    return S.abort(why or 'finish')
  end

  S.toggleReady = function()
    if S.helpOpen then return false end
    if S.kind ~= 'multi' then return false end
    if S.pendingReady then return false end
    if not S.canReady() then
      log('guide ready denied')
      return false
    end
    local want = not S.myReady
    if env.sendReady then
      local ok, res = pcall(env.sendReady, want)
      if not ok then
        log('guide sendReady fail :: ' .. tostring(res))
        return false
      end
      if res == false then
        log('guide sendReady refused')
        return false
      end
    end
    S.pendingReady, S.pendingWant, S.pendingT, S.pendingLogged = true, want, 0, false
    log('guide ready request want=' .. tostring(want))
    sfx('ready')
    S.render()
    return true
  end

  S.setRoster = function(info)
    info = info or {}
    local changed = false
    if info.myReady ~= nil then
      local r = info.myReady == true
      if S.myReady ~= r then changed = true end
      S.myReady = r
      if S.pendingReady and S.pendingWant == r then
        S.pendingReady, S.pendingWant, S.pendingT, S.pendingLogged = false, nil, 0, false
        changed = true
        log('guide ready ack=' .. tostring(r))
      end
    end
    if info.readyCount ~= nil then
      S.readyCount = math.floor(tonumber(info.readyCount) or 0)
      changed = true
    end
    if info.readyTotal ~= nil then
      S.readyTotal = math.floor(tonumber(info.readyTotal) or 0)
      changed = true
    end
    if info.waiting ~= nil then
      local w = {}
      for i = 1, #info.waiting do w[i] = tostring(info.waiting[i]) end
      S.waiting = w
      changed = true
    end
    if info.left ~= nil then
      local before = S.secondsLeft
      S.syncClock(info.left, info.total)
      if before ~= S.secondsLeft then changed = true end
    end
    if changed then S.render() end
    return changed
  end

  -- 统一上层 match 对象 → 就绪/等待/剩余秒（见 docs/room-v14-20261214.md 接口草案）
  S.syncMatch = function(match, myNo)
    if type(match) ~= 'table' then return false end
    local me = math.floor(tonumber(myNo or S.myNo or (env.selfNo and env.selfNo()) or 0) or 0)
    local players = match.players or {}
    local names = match.names or {}
    local ready = match.ready or {}
    local readyCount, readyTotal = 0, 0
    local waitingAll, waitingOthers = {}, {}
    for i = 1, #players do
      local pid = math.floor(tonumber(players[i]) or 0)
      if pid > 0 then
        readyTotal = readyTotal + 1
        local r = ready[pid] == true
        if r then readyCount = readyCount + 1 end
        if not r then
          local tag = CORE.playerTag(pid, names[pid])
          waitingAll[#waitingAll + 1] = tag
          if pid ~= me then waitingOthers[#waitingOthers + 1] = tag end
        end
      end
    end
    local myReady = ready[me] == true
    local changed = false
    if S.myReady ~= myReady then changed = true end
    S.myReady = myReady
    if S.pendingReady and S.pendingWant == myReady then
      S.pendingReady, S.pendingWant, S.pendingT, S.pendingLogged = false, nil, 0, false
      changed = true
      log('guide ready ack(match)=' .. tostring(myReady))
    end
    S.readyCount, S.readyTotal = readyCount, readyTotal
    S.waiting = myReady and waitingAll or waitingOthers
    if match.left ~= nil then
      local before = S.secondsLeft
      S.syncClock(match.left, match.total)
      if before ~= S.secondsLeft then changed = true end
    end
    if changed then S.render() end
    return true
  end

  S.syncClock = function(left, total)
    left = tonumber(left)
    if left == nil then return false end
    if left < 0 then left = 0 end
    if S.phase ~= 'teach' and S.phase ~= 'free' then return false end
    if total ~= nil then
      total = tonumber(total)
      if total and total > 0 then S.total = total end
    end
    if S.total and left > S.total then left = S.total end
    local before = S.secondsLeft
    if not S.total or S.total <= 0 then return false end
    local now = nowFn()
    if left <= 0 then
      -- 权威归零立即生效，不被本地单调保护延后。
      S.secondsLeft = 0
      S.timeoutAt = now
    elseif not S.clockSynced then
      S.timeoutAt = now + left
      S.clockSynced = true
      S.secondsLeft = left
    else
      -- 同一轮只接受不晚于锚点的截止时间；迟到的旧快照不能把倒计时向后拨。
      local deadline = now + left
      if S.timeoutAt == nil or deadline <= S.timeoutAt + 0.05 then
        if S.timeoutAt == nil or deadline < S.timeoutAt then S.timeoutAt = deadline end
        local cur = clamp(S.timeoutAt - now, 0, S.total)
        if cur < S.secondsLeft then S.secondsLeft = cur end
      end
    end
    S.updateWarn()
    if S.secondsLeft <= 0 and (S.phase == 'teach' or S.phase == 'free') then
      S.onTimeout('time')
    end
    return before ~= S.secondsLeft
  end

  S.onTimeout = function(reason)
    if S.phase == 'idle' or S.phase == 'formal' or S.phase == 'done' or S.phase == 'timeout' then
      return false
    end
    S.phase = 'timeout'
    S.helpOpen = false
    S.padHeld = nil
    S.timeout = true
    S.timeoutReason = reason or 'time'
    S.timeoutT = 0
    S.timeoutSent = false
    S.pendingReady, S.pendingWant = false, nil
    log('guide timeout reason=' .. tostring(S.timeoutReason))
    sfx('timeout')
    S.render()
    return true
  end

  S.updateWarn = function()
    if not (S.total and S.total > 0) then return end
    local left = S.secondsLeft or 0
    local lvl = CORE.warnLevel(left, WARN)
    if lvl ~= S.warnLevel then
      S.warnLevel = lvl
      log(string.format('guide warn level=%s left=%d', lvl, math.ceil(left)))
      if lvl == 'last' then S.lastTickSec = nil end
      sfx('warn_' .. lvl)
    end
    local sec = math.ceil(left)
    if lvl == 'last' and sec >= 1 and sec <= WARN.LAST then
      if S.lastTickSec ~= sec then
        S.lastTickSec = sec
        log('guide tick left=' .. tostring(sec))
        sfx('tick')
      end
    end
    S.perSecond = (lvl == 'last')
  end

  S.onTick = function(dt)
    dt = math.max(0, tonumber(dt) or 0)
    if S.phase == 'idle' or S.phase == 'formal' or S.phase == 'done' then
      return S.lastModel or S.model()
    end
    if not S.helpOpen then S.P.tick(dt) end
    -- 手机按住连发：与单机 ui.tick 同一节拍（KIT.HOLD_DELAY / HOLD_RATE）。
    local held = (not S.helpOpen) and S.padHeld or nil
    if held then
      local kit = (cfg.NUM and cfg.NUM.UI_KIT) or {}
      local delay = tonumber(kit.HOLD_DELAY) or 0.26
      local rate = math.max(0.02, tonumber(kit.HOLD_RATE) or 0.075)
      held.t = held.t + dt
      if (S.phase ~= 'teach' and S.phase ~= 'free') or not S.P.enabled(held.action) then
        S.padHeld = nil
      elseif held.t >= delay then
        -- 同实战：单帧至多一步。卡顿后不连续补出多步，把另一块推走。
        held.t = math.min(held.t - rate, delay - 0.001)
        S.play(held.action)
      end
    end
    if S.pendingReady then
      S.pendingT = S.pendingT + dt
      if S.pendingT >= TIME.READY_PENDING and not S.pendingLogged then
        S.pendingLogged = true
        log('guide ready request pending (await ack)')
      end
    end
    if S.phase == 'timeout' then
      S.timeoutT = S.timeoutT + dt
      if S.timeoutT >= TIME.TIMEOUT_HOLD and not S.timeoutSent then
        S.timeoutSent = true
        log('guide timeout hold done reason=' .. tostring(S.timeoutReason))
        emit('onTimeout', S.timeoutReason)
      end
      return S.maybeRender()
    end
    if S.total and S.total > 0 then
      local left
      if S.timeoutAt then
        left = S.timeoutAt - nowFn()
      else
        left = (S.secondsLeft or 0) - dt
      end
      if left < 0 then left = 0 end
      if left > S.total then left = S.total end
      S.secondsLeft = left
      S.updateWarn()
      if S.secondsLeft <= 0 and S.phase ~= 'timeout' then
        S.onTimeout('time')
      end
    end
    return S.maybeRender()
  end

  -- ===== 正式局 =====
  S.startFormal = function()
    if S.helpOpen or S.kind == 'multi' then return false end
    if S.phase ~= 'free' or not S.stepsDone then return false end
    S.phase = 'formal'
    S.formalActive = true
    S.pendingReady = false
    log(string.format('guide start formal kind=%s mode=%s role=%s', S.kind, S.mode, S.role))
    emit('startFormal', S.formalInfo())
    return true
  end

  S.onFormalStart = function()
    S.helpOpen = false
    if S.phase == 'formal' then
      S.formalActive = true
      return true
    end
    if S.phase == 'idle' or S.phase == 'done' or S.phase == 'timeout' then return false end
    S.phase = 'formal'
    S.formalActive = true
    S.pendingReady, S.pendingWant = false, nil
    log(string.format('guide formal start kind=%s mode=%s role=%s', S.kind, S.mode, S.role))
    return true
  end

  -- opts = { completed=bool, aborted=bool, reason=字符串, result=any }
  -- 仅「本次正式局正常结算」解锁当前职责位；练习/超时/观战/异常离局一律不解锁。
  S.onFormalEnd = function(opts)
    opts = opts or {}
    local wasFormal = S.formalActive or S.phase == 'formal'
    if not wasFormal then
      log('guide formal end ignored (not formal)')
      return false
    end
    local completed = opts.completed == true and opts.aborted ~= true
    local role = S.role
    local key = S.playerKey
    S.formalActive = false
    S.pendingReady, S.pendingWant = false, nil
    if completed then
      local before = S.mask
      local bit = CORE.bitOf(role)
      local after = before | bit
      S.mask = after
      saveMask(key, after)
      local newly = after ~= before
      log(string.format('guide formal complete role=%s newly=%s mask=%d', tostring(role), tostring(newly), after))
      emit('sendUnlock', role, bit, after)
      emit('onUnlock', role, after, newly)
      S.phase = 'done'
      S.myReady = false
      return newly
    end
    log(string.format('guide formal end no unlock role=%s reason=%s', tostring(role),
      tostring(opts.reason or (opts.aborted and 'aborted' or 'not-completed'))))
    S.phase = 'done'
    S.myReady = false
    return false
  end

  -- ===== 统一动作入口 =====（键鼠/触屏都转 action 字符串；返回 true = 已消费）
  S.REPEAT_ACTIONS = { left = true, right = true, soft = true }
  S.onPadPress = function(action, down)
    local a = CORE.canonical(action)
    if not a then return false end
    if not down then
      if S.padHeld and S.padHeld.action == a then S.padHeld = nil end
      return CORE.RELEASE_ACTIONS[tostring(action or '')] == true
    end
    if S.helpOpen then return false end
    if S.phase ~= 'teach' and S.phase ~= 'free' then return false end
    if not (CORE.GAME_ACTIONS[a] and S.P.enabled(a)) then
      -- 被锁的键在触屏上是灰的、没有热区；即便误派发也不能越权执行。
      return false
    end
    if S.padHeld and S.padHeld.action == a then return true end
    S.padHeld = nil
    S.onAction(a)
    if S.REPEAT_ACTIONS[a] and S.P.enabled(a) then
      S.padHeld = { action = a, t = 0 }
    end
    return true
  end

  -- 正式局同款特效通道：arenaFeedback.update(dt, takeFeedback(), feedbackSnapshot())。
  S.takeFeedback = function()
    local out = S.feedbackQ
    S.feedbackQ = {}
    return out
  end
  S.feedbackSnapshot = function() return { groups = {} } end
  S.fxEpoch = function() return S.fxSeq end

  S.onAction = function(action)
    action = tostring(action or '')
    if S.phase == 'idle' or S.phase == 'formal' or S.phase == 'done' then return false end
    if action == 'help' then
      if S.phase == 'teach' or S.phase == 'free' then
        S.helpOpen = true
        S.padHeld = nil
        S.render()
        return true
      end
      return false
    elseif action == 'helpClose' then
      if S.helpOpen then
        S.helpOpen = false
        S.render()
        return true
      end
      return false
    end
    if S.helpOpen then
      if action == 'back' then
        S.helpOpen = false
        S.render()
      end
      -- 详情打开时游戏键、就绪、开始等都被消费但不执行；权威倒计时仍在 onTick 推进。
      return true
    end
    local a = CORE.canonical(action)
    if a and CORE.GAME_ACTIONS[a] then
      if S.phase == 'timeout' then return true end
      S.play(a)
      return true
    end
    if CORE.RELEASE_ACTIONS[action] then return true end
    if action == 'confirm' then
      if S.phase == 'free' then
        if S.kind == 'multi' then S.toggleReady() else S.startFormal() end
      end
      return true
    elseif action == 'ready' then
      if S.phase == 'free' then S.toggleReady() end
      return true
    elseif action == 'start' then
      if S.phase == 'free' then S.startFormal() end
      return true
    elseif action == 'skip' or action == 'practice' then
      if S.phase == 'teach' then S.skip() end
      return true
    elseif action == 'relearn' then
      S.relearn()
      return true
    elseif action == 'reset' then
      S.resetPractice()
      return true
    elseif action == 'back' then
      S.back()
      return true
    end
    return false
  end

  -- ===== 测试/日志快照 =====
  S.state = function()
    return { phase = S.phase, kind = S.kind, mode = S.mode, role = S.role,
      playerKey = S.playerKey, steps = S.steps, current = S.current,
      completed = S.completed, stepsDone = S.stepsDone, unlocked = S.isUnlocked(S.role),
      mask = S.mask, skipped = S.skipped, canSkip = S.canSkip(),
      canRelearn = S.canRelearn(), canReady = S.canReady(), myReady = S.myReady,
      pendingReady = S.pendingReady, readyCount = S.readyCount, readyTotal = S.readyTotal,
      waiting = S.waiting, total = S.total, secondsLeft = S.secondsLeft,
      warnLevel = S.warnLevel, timeout = S.phase == 'timeout',
      timeoutReason = S.timeoutReason, timeoutT = S.timeoutT, timeoutSent = S.timeoutSent,
      formalActive = S.formalActive, spectator = S.spectator }
  end

  S.practiceState = function() return S.P.snapshot() end
  S.maskOf = function(role) return CORE.bitOf(role or S.role) end

  return S
end

return M
