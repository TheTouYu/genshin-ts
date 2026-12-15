--[[==========================================================================
 tetris/core_guide.lua —— v14 §2 教学/练习的纯规则核心（零引擎、零全局、不 require）
 ----------------------------------------------------------------------------
 设计真源：docs/room-v14-20261214.md §2 + docs/multiplayer-rules-v1.md §15。
 职责：
   · 职责→步骤表（行动手/旋转手/全操作）、解锁位（FULL/ACTION/ROTATE）；
   · 60 秒准备计时告警阈值（20s 橙 / 10s 红放大 / 末 5 秒逐秒）；
   · 独立练习盘引擎（10×20、7 种方块、移动/旋转/软降/硬降/存取/技能/消行/
     技能删底部两行/全控窗口/能量与冷却/溢出重置）——scr_guide 用它跑练习，
     不依赖 main 的正式棋盘（单机中接受邀请不会污染原盘）。
   · 确定性练习种子（clear 步骤：底行留 2 格缺口 + 首块 O，直落必消一行）。
 契约：Lua 5.3；不 require；不碰 game.*；不 print；chunk 顶层只有表与函数；return M。
 解锁位（int，storage 由调用方注入）：
   bit0 FULL(1)   单人全操作 + 正式 1v1（共用记录）
   bit1 ACTION(2) 行动手
   bit2 ROTATE(4) 旋转手
 练习盘约定（与 core_board 一致）：board[r][c]，r=1 顶行..ROWS 底行，c=1..COLS 左→右；
   0=空，非 0=颜色值（直接用于渲染）。
 ========================================================================]]

local M = {}

M.VERSION = 'v14.1-guide'

local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end

-- ===== 角色 / 解锁位 =====
M.ROLE = { FULL = 'full', ACTION = 'action', ROTATE = 'rotate' }
M.ROLE_LIST = { 'full', 'action', 'rotate' }
M.ROLE_BIT = { full = 1, action = 2, rotate = 4 }
M.UNLOCK = { FULL = 1, ACTION = 2, ROTATE = 4 }
M.ROLE_LABEL = { full = '全操作', action = '行动手', rotate = '旋转手' }
-- 统一 match.assignments[pid].role 的取值是 'action'|'rotate'|'solo'（solo=全控）；这里把 solo 归一到 full
M.ROLE_ALIAS = { solo = 'full', full = 'full', action = 'action', rotate = 'rotate' }
function M.roleKey(role)
  if role == nil then return 'full' end
  return M.ROLE_ALIAS[role] or role
end

-- ===== 动作归一 =====（skill 家族多个名字都归到 skill1）
M.ALIAS = {
  skill = 'skill1', skill1 = 'skill1', skill2 = 'skill1', skillP2 = 'skill1', skillQ = 'skill1',
  rotate = 'rot', softDrop = 'soft', hardDrop = 'hard',
}
M.GAME_ACTIONS = { left = true, right = true, rot = true, soft = true, hard = true, hold = true, skill1 = true }
M.RELEASE_ACTIONS = { leftUp = true, rightUp = true }
M.UI_ACTIONS = { ready = true, start = true, skip = true, relearn = true, back = true,
  reset = true, confirm = true, practice = true, help = true }
M.ACTION_ORDER = { 'left', 'right', 'rot', 'soft', 'hard', 'hold', 'skill1' }

-- 权限表（常态）：技能持续期间双方全控（allowed 在 practice 里叠加）
M.ROLE_ACTIONS = {
  full = { left = true, right = true, rot = true, soft = true, hard = true, hold = true, skill1 = true },
  action = { left = true, right = true, soft = true, hard = true },
  rotate = { rot = true, hold = true, skill1 = true },
}
-- 教学步骤：full 含 clear（消行：种子保证直落可消一行）；action/rotate 依 §15.1 职责
M.STEPS = {
  full = { 'clear', 'left', 'right', 'rot', 'soft', 'hard', 'hold', 'skill1' },
  action = { 'left', 'right', 'soft', 'hard' },
  rotate = { 'rot', 'hold', 'skill1' },
}

-- ===== 告警阈值（可被 spec.warn 覆盖）=====
M.WARN = { ORANGE = 20, RED = 10, LAST = 5 }
M.TIME = { TOTAL = 60, TIMEOUT_HOLD = 2, READY_PENDING = 3 }
-- 技能/能量：统一充能表（2 消 = 12×2 + 10 + 1 = 35，满 40 可放；冷却 18；初始时长 10s）
M.SKILL = { MAX = 40, COST = 40, CD = 18, DUR = 10, LINE = 12, EXTRA = 10, LOCK = 1, REMOVE_ROWS = 2,
  -- 技能详情用：正式局与练习盘不同的充能/时长口径。主链可传 spec.formal = SKILLS.NUM 覆盖。
  -- 缺省值与 skills.NUM.CHARGE.GAIN / NAHIDA.DUR_LV·TAKE_DUR 对齐（练习本身只用上面的字段）。
  FORMAL = { CHARGE = { MAX = 40, GAIN = { line = 12, perExtra = 10, tetris = 12, lock = 1 } },
    NAHIDA = { DUR_LV = { 3, 5 }, TAKE_DUR = { 10, 15, 20 } } } }

-- ===== 棋盘 / 方块（config 未注入时的同值兜底）=====
M.BOARD = { COLS = 10, ROWS = 20, CELL = 28, PITCH = 30 }
M.PALETTE = {
  empty = C(255, 252, 253, 255),
  cyan = C(255, 60, 220, 240), yellow = C(255, 245, 210, 60), purple = C(255, 170, 80, 240),
  green = C(255, 90, 220, 110), red = C(255, 240, 80, 90), blue = C(255, 70, 130, 240),
  orange = C(255, 245, 160, 60), gray = C(255, 146, 158, 178),
}
M.SHAPES = {
  I = { n = 4, color = M.PALETTE.cyan, cells = { { 2, 1 }, { 2, 2 }, { 2, 3 }, { 2, 4 } } },
  O = { n = 2, color = M.PALETTE.yellow, cells = { { 1, 1 }, { 1, 2 }, { 2, 1 }, { 2, 2 } } },
  T = { n = 3, color = M.PALETTE.purple, cells = { { 1, 2 }, { 2, 1 }, { 2, 2 }, { 2, 3 } } },
  S = { n = 3, color = M.PALETTE.green, cells = { { 1, 2 }, { 1, 3 }, { 2, 1 }, { 2, 2 } } },
  Z = { n = 3, color = M.PALETTE.red, cells = { { 1, 1 }, { 1, 2 }, { 2, 2 }, { 2, 3 } } },
  J = { n = 3, color = M.PALETTE.blue, cells = { { 1, 1 }, { 2, 1 }, { 2, 2 }, { 2, 3 } } },
  L = { n = 3, color = M.PALETTE.orange, cells = { { 1, 3 }, { 2, 1 }, { 2, 2 }, { 2, 3 } } },
}
M.DEFAULT_ORDER = { 'I', 'O', 'T', 'S', 'Z', 'J', 'L' }

-- ===== 纯函数 =======
function M.canonical(action)
  if type(action) ~= 'string' then return nil end
  return M.ALIAS[action] or action
end

function M.isGameAction(action)
  local a = M.canonical(action)
  return a ~= nil and M.GAME_ACTIONS[a] == true
end

function M.isReleaseAction(action) return M.RELEASE_ACTIONS[action] == true end

function M.bitOf(role) return M.ROLE_BIT[M.roleKey(role)] or 0 end

function M.roleUnlocked(mask, role)
  local bit = M.ROLE_BIT[M.roleKey(role)]
  if not bit then return false end
  mask = math.floor(tonumber(mask) or 0)
  return (mask & bit) ~= 0
end

-- set 可以是 {full=bool, action=bool, rotate=bool}，也可以是角色名数组
function M.packUnlock(set)
  if type(set) == 'number' then return math.floor(set) end
  local mask = 0
  if type(set) == 'table' then
    for role, bit in pairs(M.ROLE_BIT) do
      if set[role] == true then mask = mask | bit end
    end
    for i = 1, #set do
      local bit = M.ROLE_BIT[set[i]]
      if bit then mask = mask | bit end
    end
  end
  return mask
end

function M.unpackUnlock(mask)
  mask = math.floor(tonumber(mask) or 0)
  return { full = (mask & 1) ~= 0, action = (mask & 2) ~= 0, rotate = (mask & 4) ~= 0, mask = mask }
end

function M.stepsFor(opts)
  opts = opts or {}
  local role = M.roleKey(opts.role or 'full')
  local src = M.STEPS[role] or M.STEPS.full
  local out = {}
  for i = 1, #src do out[i] = src[i] end
  return out
end

-- 剩余秒 → 告警档（用 ceil 与屏幕上显示的整数秒对齐：显示 20 时即橙色）
function M.warnLevel(secondsLeft, warn)
  warn = warn or M.WARN
  local left = tonumber(secondsLeft)
  if left == nil then return 'normal' end
  if left <= 0 then return 'timeout' end
  local sec = math.ceil(left)
  if sec <= (warn.LAST or 5) then return 'last' end
  if sec <= (warn.RED or 10) then return 'red' end
  if sec <= (warn.ORANGE or 20) then return 'orange' end
  return 'normal'
end

function M.playerTag(pid, name)
  local n = math.floor(tonumber(pid) or 0)
  local tag = (n > 0) and ('P' .. tostring(n)) or '玩家'
  if type(name) == 'string' and name ~= '' then
    -- match.names 可能是占位 'P3'（core_room.displayName）或已带前缀 'P3: 名字'，避免 'P3: P3'
    if name == tag then return tag end
    if name:sub(1, #tag + 2) == tag .. ': ' then return name end
    return tag .. ': ' .. name
  end
  return tag
end

-- ===== 练习种子 =======
-- rows: 行号(1=顶行,20=底行) → 长度=COLS 的 '#'/'.' 串（'#' 填灰块）。
-- full: 底行 20 留 cols 5,6 缺口（O 块出生列 5,6）→ 空格直落必消一行；
--       其余角色：底 3 行错位堆放，技能删底部 2 行时效果可见。
function M.practiceSeed(opts)
  opts = opts or {}
  local role = M.roleKey(opts.role or 'full')
  if role == 'full' then
    return {
      rows = { [20] = '####..####' },
      fillColor = M.PALETTE.gray,
      piece = 'O',
      order = { 'I', 'T', 'S', 'Z', 'J', 'L' },
      energy = M.SKILL.MAX,
    }
  end
  return {
    rows = { [18] = '####......', [19] = '######....', [20] = '########..' },
    fillColor = M.PALETTE.gray,
    piece = 'T',
    order = { 'O', 'I', 'S', 'Z', 'J', 'L' },
    energy = M.SKILL.MAX,
  }
end

-- ===== 练习盘引擎 =======
-- P = M.newPractice{ shapes=..., cols=10, rows=20, skill=..., order=... }
-- 所有方法点调用（P.reset / P.play / P.tick / P.allowed / P.enabled / P.snapshot）。
function M.newPractice(spec)
  spec = spec or {}
  local shapes = spec.shapes or M.SHAPES
  local cols = math.floor(tonumber(spec.cols) or M.BOARD.COLS)
  local rows = math.floor(tonumber(spec.rows) or M.BOARD.ROWS)
  local SK = spec.skill or M.SKILL
  local ORDER = spec.order or M.DEFAULT_ORDER
  local P = { cols = cols, rows = rows, shapes = shapes, skill = SK }

  local function newBoard()
    local b = {}
    for r = 1, rows do
      local row = {}
      for c = 1, cols do row[c] = 0 end
      b[r] = row
    end
    return b
  end

  local function collides(board, cells, px, py)
    for i = 1, #cells do
      local br = py + cells[i][1] - 1
      local bc = px + cells[i][2] - 1
      if bc < 1 or bc > cols or br > rows then return true end
      if br >= 1 and board[br][bc] ~= 0 then return true end
    end
    return false
  end

  local function dropRows(board, cells, px, py)
    local n = 0
    while not collides(board, cells, px, py + n + 1) do n = n + 1 end
    return n
  end

  local function clearRows(board)
    local cleared = 0
    local r = rows
    while r >= 1 do
      local full = true
      for c = 1, cols do
        if board[r][c] == 0 then full = false break end
      end
      if full then
        table.remove(board, r)
        local row = {}
        for c = 1, cols do row[c] = 0 end
        table.insert(board, 1, row)
        cleared = cleared + 1
      else
        r = r - 1
      end
    end
    return cleared
  end

  local function removeBottomRows(board, n)
    local removed = 0
    local r = rows
    while r >= 1 and removed < n do
      local any = false
      for c = 1, cols do if board[r][c] ~= 0 then any = true break end end
      if any then
        table.remove(board, r)
        local row = {}
        for c = 1, cols do row[c] = 0 end
        table.insert(board, 1, row)
        removed = removed + 1
      else
        r = r - 1
      end
    end
    return removed
  end

  local function shapeOf(name)
    return shapes[name] or shapes.T or M.SHAPES.T
  end

  local function rotateCells(cells, n)
    local out = {}
    for i = 1, #cells do out[i] = { cells[i][2], n + 1 - cells[i][1] } end
    return out
  end

  local function takeNext()
    if P.qPos >= #P.q then
      local cyc = (P.cycle and #P.cycle > 0) and P.cycle or ORDER
      for i = 1, #cyc do P.q[#P.q + 1] = cyc[i] end
    end
    P.qPos = P.qPos + 1
    return P.q[P.qPos]
  end

  local function nextName()
    if P.qPos + 1 <= #P.q then return P.q[P.qPos + 1] end
    local cyc = (P.cycle and #P.cycle > 0) and P.cycle or ORDER
    return cyc[1]
  end

  local spawn
  spawn = function(overrideName)
    local name = overrideName or takeNext()
    local sh = shapeOf(name)
    local n = sh.n or 2
    local piece = { name = name, n = n, color = sh.color or M.PALETTE.gray,
      cells = {}, x = (cols - n) // 2 + 1, y = 1 }
    for i = 1, #sh.cells do piece.cells[i] = { sh.cells[i][1], sh.cells[i][2] } end
    P.piece = piece
    if collides(P.board, piece.cells, piece.x, piece.y) then
      -- 练习盘不设顶死：堆满自动清盘重来（不影响教学步骤，只记一次溢出）
      P.board = newBoard()
      P.overflows = P.overflows + 1
      P.events[#P.events + 1] = { kind = 'overflow' }
    end
  end

  local function lockAndClear()
    local piece = P.piece
    if not piece then return 0 end
    for i = 1, #piece.cells do
      local br = piece.y + piece.cells[i][1] - 1
      local bc = piece.x + piece.cells[i][2] - 1
      if br >= 1 and br <= rows and bc >= 1 and bc <= cols then
        P.board[br][bc] = piece.color
      end
    end
    P.lockCount = P.lockCount + 1
    P.holdCan = true
    P.piece = nil
    local cleared = clearRows(P.board)
    P.lines = P.lines + cleared
    local gain = (SK.LOCK or 1) + ((cleared > 0) and ((SK.LINE or 12) * cleared + (cleared >= 2 and (SK.EXTRA or 10) or 0)) or 0)
    P.energy = math.min(SK.MAX or 40, P.energy + gain)
    spawn()
    return cleared
  end

  -- 权限：职责常态表；技能持续期间双方全控（全部动作）
  function P.allowedRaw(action)
    local a = M.canonical(action)
    if not a or not M.GAME_ACTIONS[a] then return false end
    if P.skillLeft > 0 then return true end
    local tbl = M.ROLE_ACTIONS[P.role] or M.ROLE_ACTIONS.full
    return tbl[a] == true
  end
  P.allowed = P.allowedRaw

  function P.canCast()
    return P.cd <= 0 and P.energy >= (SK.COST or 40)
  end

  function P.enabled(action)
    local a = M.canonical(action)
    if not P.allowedRaw(a) then return false end
    if a == 'skill1' then return P.canCast() end
    return true
  end

  function P.reset(seed, opts)
    seed = seed or {}
    P.seed = seed
    P.role = (opts and opts.role) or 'full'
    P.board = newBoard()
    local fill = seed.fillColor or M.PALETTE.gray
    for r, pattern in pairs(seed.rows or {}) do
      local ri = tonumber(r)
      if ri and ri >= 1 and ri <= rows and type(pattern) == 'string' then
        for c = 1, math.min(cols, #pattern) do
          local ch = pattern:sub(c, c)
          if ch == '#' or ch == 'X' or ch == '1' then P.board[ri][c] = fill end
        end
      end
    end
    P.q = {}
    P.cycle = {}
    if seed.piece then P.q[#P.q + 1] = seed.piece end
    local src = seed.order or ORDER
    for i = 1, #src do
      P.q[#P.q + 1] = src[i]
      P.cycle[#P.cycle + 1] = src[i]
    end
    if #P.q == 0 then
      for i = 1, #ORDER do P.q[#P.q + 1] = ORDER[i] P.cycle[#P.cycle + 1] = ORDER[i] end
    end
    P.qPos = 0
    P.holdName, P.holdColor, P.holdCan = nil, nil, true
    P.energy = math.min(SK.MAX or 40, tonumber(seed.energy) or (SK.MAX or 40))
    P.cd, P.skillLeft = 0, 0
    P.lines, P.lockCount, P.overflows, P.skillCasts = 0, 0, 0, 0
    P.events = {}
    P.piece = nil
    spawn()
    return P
  end

  function P.refill()
    P.energy = SK.MAX or 40
    P.cd = 0
    return P
  end

  function P.tick(dt)
    dt = tonumber(dt) or 0
    if dt <= 0 then return end
    if P.cd > 0 then P.cd = math.max(0, P.cd - dt) end
    if P.skillLeft > 0 then
      P.skillLeft = math.max(0, P.skillLeft - dt)
      if P.skillLeft == 0 then P.events[#P.events + 1] = { kind = 'skillEnd' } end
    end
  end

  -- 返回 { applied, action, reason, cleared, locked, skill, skillRemoved, held, events }
  function P.play(action)
    local a = M.canonical(action)
    local res = { action = a, applied = false, cleared = 0, locked = false, skill = false,
      held = false, events = {} }
    if not a or not M.GAME_ACTIONS[a] then res.reason = 'not-action' return res end
    if not P.piece then spawn() end
    if not P.allowedRaw(a) then res.reason = 'role' return res end
    local piece = P.piece
    if a == 'left' or a == 'right' then
      local dx = (a == 'left') and -1 or 1
      if not collides(P.board, piece.cells, piece.x + dx, piece.y) then
        piece.x = piece.x + dx
        res.applied = true
      else
        res.reason = 'blocked'
      end
    elseif a == 'rot' then
      local nc = rotateCells(piece.cells, piece.n)
      if not collides(P.board, nc, piece.x, piece.y) then
        piece.cells = nc
        res.applied = true
      else
        res.reason = 'blocked'
      end
    elseif a == 'soft' then
      if not collides(P.board, piece.cells, piece.x, piece.y + 1) then
        piece.y = piece.y + 1
        res.applied = true
      else
        res.locked = true
        res.cleared = lockAndClear()
        res.applied = true
      end
    elseif a == 'hard' then
      local n = dropRows(P.board, piece.cells, piece.x, piece.y)
      piece.y = piece.y + n
      res.locked = true
      res.cleared = lockAndClear()
      res.applied = true
    elseif a == 'hold' then
      if not P.holdCan then
        res.reason = 'hold-used'
      else
        local cur = P.piece
        local swap = P.holdName
        P.holdName, P.holdColor = cur.name, cur.color
        P.holdCan = false
        if swap then spawn(swap) else spawn() end
        res.applied = true
        res.held = true
      end
    elseif a == 'skill1' then
      if P.cd > 0 then res.reason = 'cd' return res end
      if P.energy < (SK.COST or 40) then res.reason = 'energy' return res end
      P.energy = P.energy - (SK.COST or 40)
      P.cd = SK.CD or 18
      P.skillLeft = SK.DUR or 10
      P.skillCasts = P.skillCasts + 1
      local removed = removeBottomRows(P.board, SK.REMOVE_ROWS or 2)
      res.applied = true
      res.skill = true
      res.skillRemoved = removed
      res.events[#res.events + 1] = { kind = 'skill', removed = removed }
    end
    return res
  end

  function P.snapshot()
    local board = {}
    for r = 1, rows do
      local row = {}
      for c = 1, cols do row[c] = P.board[r][c] end
      board[r] = row
    end
    local piece = nil
    if P.piece then
      local cells = {}
      for i = 1, #P.piece.cells do cells[i] = { P.piece.cells[i][1], P.piece.cells[i][2] } end
      piece = { name = P.piece.name, n = P.piece.n, color = P.piece.color,
        x = P.piece.x, y = P.piece.y, cells = cells }
    end
    local allowed, enabled = {}, {}
    for i = 1, #M.ACTION_ORDER do
      local a = M.ACTION_ORDER[i]
      allowed[a] = P.allowedRaw(a)
      enabled[a] = P.enabled(a)
    end
    local function cellsByName(name)
      if not name then return nil, 0 end
      local sh = shapes[name] or M.SHAPES[name]
      if not sh then return nil, 0 end
      local cells = {}
      for i = 1, #sh.cells do cells[i] = { sh.cells[i][1], sh.cells[i][2] } end
      return cells, sh.n or 2, sh.color
    end
    local holdCells, holdN = cellsByName(P.holdName)
    local nextNm = nextName()
    local nextCells, nextN, nextColor = cellsByName(nextNm)
    return {
      board = board, cols = cols, rows = rows, piece = piece,
      hold = P.holdName, holdColor = P.holdColor, holdCan = P.holdCan,
      holdN = holdN, holdCells = holdCells,
      nextName = nextNm, nextN = nextN, nextCells = nextCells, nextColor = nextColor,
      energy = P.energy, energyMax = SK.MAX or 40, cd = P.cd, skillLeft = P.skillLeft,
      lines = P.lines, lockCount = P.lockCount, overflows = P.overflows,
      skillCasts = P.skillCasts or 0, role = P.role,
      allowed = allowed, enabled = enabled, canCast = P.canCast(),
      skill = { max = SK.MAX or 40, cost = SK.COST or 40, cd = SK.CD or 18, dur = SK.DUR or 10 },
    }
  end

  P.reset(M.practiceSeed({ role = 'full' }), { role = 'full' })
  return P
end

return M
