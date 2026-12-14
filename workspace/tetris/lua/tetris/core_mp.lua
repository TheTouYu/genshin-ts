--[[==========================================================================
 tetris/core_mp.lua —— 联机对局的**线协议编解码**（纯逻辑：不碰引擎、不 require、不持久状态）
 ----------------------------------------------------------------------------
 为什么单独一层：真联机对局要在一个 1Hz 的服务端中继通道上跑 60fps 游戏，
 唯一可行的形态是「主机权威 + 增量流」：主机把状态变化编成 10 个 int 的信号包，
 服务端只转发不解析。位布局一旦两边各写一遍就会漂（本项目已踩过四次同一条坑），
 所以编解码、调色板映射、差量行打包全部收在这一个文件里，scr_mp 只调它。

 传输约束（不是设计偏好）：
   · 客户端脚本信号参数上限 = 10 个 int（docs/game-engine-knowledge/signals.md）；
   · 颜色值是 32 位 ARGB（可能 > 2^31），**不能直接进信号参数** ⇒ 必须走调色板索引；
   · 服务端只做转发（examples/tetris-lobby/src/graph.ts 的 tetris_mp_msg），不解析游戏数据。

 调色板（3 色系 → 4 bit 单元）：0=空；1..7 = 七种方块（NAME_ORDER 顺序）；8=垃圾行石板灰。
 一行 10 格 × 4 bit = 40 bit ⇒ 拆两个 int（各 20 bit）。盘面 20 行 × 2 盘。

 包种类（kind）与载荷：
   1 REQ        a=动作码（M.REQ） b=参数 c=发送者槽位
   2 PIECE      a=packPiece（28 bit）
   3 AI_PIECE   同 2（AI 盘的活动块）
   4 BOARD      a=boardId | (startRow-1)<<1 | count<<6；b..g = count 行 × 2 int
   5 HUD        a=score b=lines|level<<10 c=aiScore d=aiLines|aiLevel<<10
                e=next|bag<<3|hold<<6|canHold<<9|combo<<10 f=charge|flags<<7
   6 EVENT      a=type | boardId<<4；b..g = 事件参数（见 M.EV）
   7 RESYNC     镜像请求全量重同步
   8 FULL       全量同步开始（epoch），随后 4/2/3/5/6 补齐；镜像收到即清盘面
   20 SETTLE    主机上报本局结束（服务端把 stage 推到 SETTLE）

 契约：Lua 5.3；纯函数；不 print；不 require；chunk 顶层只有表与函数；return M。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.2-mpwire'

M.KIND = { REQ = 1, PIECE = 2, AI_PIECE = 3, BOARD = 4, HUD = 5, EVENT = 6,
  RESYNC = 7, FULL = 8, SETTLE = 20 }

-- 镜像 → 主机的操作请求
M.REQ = { ROTATE = 1, HOLD = 2, SKILL = 3, LEFT = 4, RIGHT = 5, SOFT = 6, HARD = 7, RELEASE = 8 }

-- 主机 → 镜像的表现事件
M.EV = { CLEAR = 1, GAMEOVER = 2, GARBAGE = 3, SKILL = 4 }

-- v1.1 的 HOST/MIRROR 是「一块盘两人共操」：主机权威、镜像跟随。1v1 不是这个形态——
-- 每名玩家各控一块自己的盘（全操作），两边**对等**：都是自己 G[1] 盘的 host，
-- 同时把「自己的盘」发给对手渲染到 G[2]。所以 SOLO 复用同一批包，但方向语义固定为
-- 「发送方自己的状态」：
--   PIECE(kind=2)      发送方自己的活动块（对手收到落本地 G[2]）
--   BOARD(kind=4)      boardId 恒 0 = 发送方自己的盘（对手收到映射到 G[2]）
--   HUD(kind=5)        a/b/e/f = 发送方自己的成绩/下一块/Hold（c/d 的 ai* 字段恒 0；
--                      对手用 M.unpackSoloHud 解，只读自己那一半字段）
--   FULL(kind=8)       全量同步开始（随后 20 行 BOARD 补齐；接收方只清对手盘）
--   RESYNC(kind=7)     对手请求全量重同步
--   EVENT(kind=6)      GAMEOVER(a=EV.GAMEOVER|0<<4, b=发送方结果 2=发送方顶死) /
--                      GARBAGE(a=EV.GARBAGE, b=行数，接收方推给自己盘)
--   SETTLE(kind=20)    发送方上报本局结束（服务端 stage→SETTLE）；1v1 双方都可能发，
--                      服务端只做 stage=7，重复无副作用。
-- 序号：双方各自单调递增，接收方按发送方序号去重/丢帧（seqNewer）；FULL 之后从该 seq 继续。
M.SOLO = {
  SELF_BOARD = 0,        -- 线协议里的 boardId：0 = 发送方自己的盘
  OPP_BOARD = 1,         -- 接收方本地把对手盘放在 G[2]（= applyBoardRow 的 boardId 1）
  RESULT_LOSE = 2,       -- EVENT GAMEOVER.b：发送方顶死（接收方即赢）
  RESULT_WIN = 1,
}

-- SOLO 允许的包种类（scr_mp 只处理这批；REQ 之类共操专用包在 SOLO 无意义）
M.SOLO_KINDS = {
  [M.KIND.PIECE] = true, [M.KIND.BOARD] = true, [M.KIND.HUD] = true,
  [M.KIND.EVENT] = true, [M.KIND.FULL] = true, [M.KIND.RESYNC] = true,
  [M.KIND.SETTLE] = true,
}
M.isSoloKind = function(kind) return M.SOLO_KINDS[tonumber(kind) or 0] == true end

-- SOLO 自己的 HUD：复用 packHud 的位布局（a/b/e/f 是"自己的"那一半），
-- 接收方只解自己需要的字段，不把 c/d（合作形态的 AI 盘账本）当对手数据。
M.unpackSoloHud = function(a, b, e, f)
  a, b, e, f = tonumber(a) or 0, tonumber(b) or 0, tonumber(e) or 0, tonumber(f) or 0
  return {
    score = a & 0x1FFFFF,
    lines = b & 0x3FF,
    level = (b >> 10) & 0x7F,
    nextName = M.idxName(e & 7),
    bagName = M.idxName((e >> 3) & 7),
    holdName = M.idxName((e >> 6) & 7),
    canHold = ((e >> 9) & 1) == 1,
    combo = (e >> 10) & 31,
    charge = f & 127,
    flags = (f >> 7) & 15,
  }
end

-- SOLO 事件包（事件号在低 4 位，boardId 位恒 0 = 发送方自己的盘）
M.packSoloEvent = function(evType, b)
  return M.packEvent(evType, M.SOLO.SELF_BOARD, b)
end

M.parseSoloEvent = function(pkt)
  local a = (pkt and tonumber(pkt.a)) or 0
  return a & 15, tonumber(pkt and pkt.b) or 0
end

-- SOLO 顶死上报：b = 发送方结果（2 = 发送方顶死 ⇒ 接收方赢）
M.packSoloGameOver = function()
  return M.packSoloEvent(M.EV.GAMEOVER, M.SOLO.RESULT_LOSE)
end

-- 方块名顺序（调色板/名字索引的唯一口径）
M.NAME_ORDER = { 'I', 'O', 'T', 'S', 'Z', 'J', 'L' }

local function clamp(v, lo, hi)
  if v < lo then return lo elseif v > hi then return hi end
  return v
end
M.clamp = clamp

-- ===== 调色板（config 注入；色值唯一来源 = config.SHAPES[name].color / COL_GRAY）=====
M.palette = function(cfg)
  local shapes = cfg.SHAPES or {}
  local colors = { [0] = 0 }
  local ids = {}
  for i = 1, 7 do
    local name = M.NAME_ORDER[i]
    local s = shapes[name]
    local col = s and s.color or 0
    colors[i] = col
    ids[col] = i
  end
  local gray = cfg.COL_GRAY or 0
  colors[8] = gray
  ids[gray] = 8
  return { colors = colors, ids = ids, grayId = 8, shapes = shapes }
end

M.colorId = function(P, color)
  if not color or color == 0 then return 0 end
  return P.ids[color] or 0
end

M.nameIdx = function(name)
  for i = 1, 7 do if M.NAME_ORDER[i] == name then return i end end
  return 0
end

M.idxName = function(i)
  return M.NAME_ORDER[i]
end

-- ===== 活动块（28 bit：cells 16 | name 3 | x 4 | y 5）=====
-- cells：每个格子 (r-1)*4+(c-1)，r/c 是 1..4 的盒内坐标（七种方块最大包围盒 4）
M.packPiece = function(piece)
  if not piece or not piece.cells then return 0 end
  local w = 0
  for i = 1, 4 do
    local cell = piece.cells[i]
    if cell then
      local v = (math.floor(cell[1] or 1) - 1) * 4 + (math.floor(cell[2] or 1) - 1)
      w = w | ((v & 15) << ((i - 1) * 4))
    end
  end
  w = w | ((M.nameIdx(piece.name) & 7) << 16)
    | ((clamp(math.floor(piece.x or 0), 0, 15)) << 19)
    | ((clamp(math.floor(piece.y or 0), 0, 31)) << 23)
  return w
end

M.unpackPiece = function(word, P)
  word = tonumber(word) or 0
  if word == 0 then return nil end
  local nameIdx = (word >> 16) & 7
  local name = M.idxName(nameIdx)
  if not name then return nil end
  local x = (word >> 19) & 15
  local y = (word >> 23) & 31
  local cells = {}
  for i = 1, 4 do
    local v = (word >> ((i - 1) * 4)) & 15
    cells[i] = { (v >> 2) + 1, (v & 3) + 1 }
  end
  local s = P.shapes and P.shapes[name]
  return { name = name, n = (s and s.n) or 3,
    color = P.colors[nameIdx] or 0, cells = cells, x = x, y = y }
end

-- ===== 一行 10 格（4 bit/格 ⇒ 两个 20 bit int）=====
M.packRowCells = function(row, P, cols)
  cols = cols or 10
  local lo, hi = 0, 0
  for c = 1, math.min(5, cols) do
    lo = lo | ((M.colorId(P, row[c]) & 15) << ((c - 1) * 4))
  end
  for c = 6, math.min(10, cols) do
    hi = hi | ((M.colorId(P, row[c]) & 15) << ((c - 6) * 4))
  end
  return lo, hi
end

M.unpackRow = function(lo, hi, P, cols)
  cols = cols or 10
  local row = {}
  for c = 1, math.min(5, cols) do row[c] = P.colors[(lo >> ((c - 1) * 4)) & 15] or 0 end
  for c = 6, math.min(10, cols) do row[c] = P.colors[(hi >> ((c - 6) * 4)) & 15] or 0 end
  return row
end

-- 行快照（比较用；不上面）：lo | hi<<20
M.rowWord = function(lo, hi) return lo | (hi << 20) end
M.rowFromWord = function(word, P)
  return M.unpackRow(word & 0xFFFFF, (word >> 20) & 0xFFFFF, P)
end

-- ===== 盘面差量包：changed 是升序行号列表，≤3 行/包 =====
-- a = boardId | (startRow-1)<<1 | count<<6；b..g = count×2 个 int
M.boardPackets = function(boardId, changed, board, P)
  local out = {}
  local i = 1
  while i <= #changed do
    local start = changed[i]
    local payload = {}
    local n = 0
    while i <= #changed and changed[i] == start + n and n < 3 do
      local lo, hi = M.packRowCells(board[changed[i]], P)
      payload[#payload + 1] = lo
      payload[#payload + 1] = hi
      n = n + 1
      i = i + 1
    end
    out[#out + 1] = { kind = M.KIND.BOARD,
      a = (boardId & 1) | (((start - 1) & 31) << 1) | ((n & 7) << 6),
      b = payload[1] or 0, c = payload[2] or 0, d = payload[3] or 0,
      e = payload[4] or 0, f = payload[5] or 0, g = payload[6] or 0 }
  end
  return out
end

-- 从 BOARD 包解出 { boardId, start, rows = { [k] = 颜色行表 } }
M.parseBoardPacket = function(pkt, P)
  local a = pkt.a or 0
  local boardId = a & 1
  local start = ((a >> 1) & 31) + 1
  local n = clamp((a >> 6) & 7, 0, 3)
  local rows = {}
  for k = 0, n - 1 do
    local lo = pkt[({ 'b', 'c', 'd', 'e', 'f', 'g' })[k * 2 + 1]] or 0
    local hi = pkt[({ 'b', 'c', 'd', 'e', 'f', 'g' })[k * 2 + 2]] or 0
    rows[start + k] = M.unpackRow(lo, hi, P)
  end
  return { boardId = boardId, start = start, count = n, rows = rows }
end

-- ===== HUD（6 个 int）=====
-- a=score; b=lines|level<<10; c=aiScore; d=aiLines|aiLevel<<10;
-- e=next|bag<<3|hold<<6|canHold<<9|combo<<10; f=charge|flags<<7
M.packHud = function(h)
  h = h or {}
  local function nameIdx(n) return M.nameIdx(n) & 7 end
  local a = clamp(math.floor(h.score or 0), 0, 0x1FFFFF)
  local b = (clamp(math.floor(h.lines or 0), 0, 0x3FF)) | ((clamp(math.floor(h.level or 1), 0, 0x7F)) << 10)
  local c = clamp(math.floor(h.aiScore or 0), 0, 0x1FFFFF)
  local d = (clamp(math.floor(h.aiLines or 0), 0, 0x3FF)) | ((clamp(math.floor(h.aiLevel or 1), 0, 0x7F)) << 10)
  local e = nameIdx(h.nextName) | (nameIdx(h.bagName) << 3) | (nameIdx(h.holdName) << 6)
    | ((h.canHold and 1 or 0) << 9) | ((clamp(math.floor(h.combo or 0), 0, 31)) << 10)
  local f = (clamp(math.floor(h.charge or 0), 0, 127)) | ((h.flags or 0) << 7)
  return a, b, c, d, e, f
end

M.unpackHud = function(a, b, c, d, e, f)
  return {
    score = a & 0x1FFFFF,
    lines = b & 0x3FF,
    level = (b >> 10) & 0x7F,
    aiScore = c & 0x1FFFFF,
    aiLines = d & 0x3FF,
    aiLevel = (d >> 10) & 0x7F,
    nextName = M.idxName(e & 7),
    bagName = M.idxName((e >> 3) & 7),
    holdName = M.idxName((e >> 6) & 7),
    canHold = ((e >> 9) & 1) == 1,
    combo = (e >> 10) & 31,
    charge = f & 127,
    flags = (f >> 7) & 15,
  }
end

-- HUD.g 携带教学回执、全控与冷却剩余十分秒、合作等级。FULL 自动补齐。
M.packPair = function(done, skill)
  return (done & 7) | (math.ceil(skill.left * 10) << 3) | (math.ceil(skill.cd * 10) << 12)
    | (math.min(255, skill.level) << 21)
end
M.unpackPair = function(word, charge)
  return word & 7, { left = ((word >> 3) & 511) / 10, cd = ((word >> 12) & 511) / 10,
    level = math.max(1, (word >> 21) & 255), charge = charge }
end

-- ===== 事件包 =====
M.packEvent = function(evType, boardId, b, c, d, e, f, g)
  return { kind = M.KIND.EVENT, a = (evType & 15) | ((boardId or 0) << 4),
    b = b or 0, c = c or 0, d = d or 0, e = e or 0, f = f or 0, g = g or 0 }
end

-- ===== 序号比较（5 位回绕？这里用 20 位不回绕：正常对局 < 2^20 包）=====
M.seqNewer = function(newSeq, lastSeq)
  if lastSeq == nil then return true end
  return newSeq > lastSeq
end

return M
