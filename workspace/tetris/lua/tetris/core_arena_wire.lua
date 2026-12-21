--[[==========================================================================
 tetris/core_arena_wire.lua —— v14 比赛网络层的**线协议编解码**（纯逻辑）
 ----------------------------------------------------------------------------
 职责：把 v14 比赛同步所需的一切对象（板面行、活动块、组 HUD/ghost、时钟、事件、
 结果、输入、重同步、结束上报、社交标记/快捷消息）与现役 `tetris_mp_msg` 的
 10 个 int（from, seq, kind, a, b, c, d, e, f, g）互转。不碰引擎、不 require、不持久。

 为什么单独一层：v14 换成了「单场主机权威 + 镜像同步」，载荷比 v1.2 的 2 盘 2 块大
 得多（最多 2 盘 × 4 组、盘宽 10/12/14/16 列）。位布局若在 host/mirror 各写一遍必漂，
 所以所有打包/解包、调色板、序号与旧包判定都收在这里；scr_arena 只决定「何时发什么」。

 传输约束：
  · 单条 tetris_mp_msg = 10 个 int；room 协议约定所有字 31 位无符号（0..0x7FFFFFFF）；
    本模块所有载荷字都控制在 30 bit 内（0..0x3FFFFFFF），避免符号位/溢出歧义。
  · 颜色是 32 位 ARGB，不能直接进信号 ⇒ 板面格走 9 色调色板（0 空；1..7 =
    NAME_ORDER I,O,T,S,Z,J,L；8 = 垃圾行灰）。一行最多 16 格 × 4 bit = 64 bit，
    拆成 2（≤10 列）或 3（12..16 列）个 22 bit 字。

 包结构（a=matchId, b=round 为比赛包公共头；from/seq/kind 在信号外层）：
   kind 30 INPUT  : c=动作码(1..9), d=arg
   kind 31 RESYNC : c=原因码, d=0
   kind 32 STATE  : c[0..3]=子类型（1 行 / 2 活动块 / 3 组 / 4 时钟 / 5 事件 / 6 全量结束）
   kind 33 FULL   : c=cols1|cols2|rows1|rows2 ; d=clockLeft10|clockLimit10 ; 随后逐行/块/组
   kind 36 END    : c=winner|reason|board ; d=at10 ; e=score1 ; f=score2 ; g=lines1|lines2
   kind 20 SETTLE : a=matchId,b=round,c=winner,d=reason,e=score1,f=score2,g=at10（上报服务端）
 社交包沿用 court 定稿（无 matchId/round 头，服务端按当前场/轮过滤）：
   C2S 53 MARK  : a=board, b=col, c=row(0=自动), d=group
   C2S 54 EMOTE : a=kindCode, b=msgCode
   S2C 69 MARK  : a=from, b=board, c=col, d=row, e=group, f=colorIdx
   S2C 70 EMOTE : a=from, b=kindCode, c=msgCode

 契约：Lua 5.3；纯函数；不 print；不 require；chunk 顶层只有表与函数；return M。
 ========================================================================]]

local M = {}

M.VERSION = 'v14.0-arena-wire'

M.MAX_31 = 0x7FFFFFFF
M.MAX_30 = 0x3FFFFFFF
M.COLS_MAX = 16
M.ROWS_DEFAULT = 20
M.MAX_GROUPS_PER_BOARD = 4
M.CHUNK_BITS = 22
M.CHUNK_MASK = 0x3FFFFF

M.KIND = {
  INPUT = 30,
  RESYNC = 31,
  STATE = 32,
  FULL = 33,
  ENDPKT = 36,
  SETTLE = 20,
  -- court 定稿的社交线（C2S 53/54，S2C 69/70）
  C_MARK = 53,
  C_EMOTE = 54,
  S_MARK = 69,
  S_EMOTE = 70,
}

-- STATE 子类型（c 的低 4 位）
M.SUB = { ROW = 1, PIECE = 2, GROUP = 3, CLOCK = 4, EVENT = 5, SYNC_DONE = 6, GHOST = 7, ROWX = 8 }

-- 1..7 与 arena 数字码同序。8/9 是旧协议松手清理，右槽用空闲的 10。
M.ACT = { left = 1, right = 2, soft = 3, hard = 4, rot = 5, hold = 6, skill = 7, leftUp = 8, rightUp = 9, hold2 = 10 }
M.ACT_NAME = { [1] = 'left', [2] = 'right', [3] = 'soft', [4] = 'hard', [5] = 'rot', [6] = 'hold', [7] = 'skill', [8] = 'leftUp', [9] = 'rightUp', [10] = 'hold2' }
M.ACT_ALIAS = { rotate = 'rot', skill1 = 'skill', skill2 = 'skill', skillP2 = 'skill' }

-- RESYNC 原因码
M.RESYNC_REASON = { start = 1, gap = 2, timeout = 3, manual = 4, reconnect = 5 }

-- 结束原因码（与服务端 SETTLE 约定一致）
M.REASON = { topout = 1, time = 2, offline = 3, draw = 4, health = 5 }
M.REASON_NAME = { [1] = 'topout', [2] = 'time', [3] = 'offline', [4] = 'draw', [5] = 'health' }

-- 事件类型（core_arena 的 snapshot.events 字符串 → 线码）
M.EV = { clear = 1, garbage = 2, skill = 3, skill_end = 4, topout = 5, hold = 6,
  offline = 7, online = 8, result = 9, lock = 10, spawn = 11, spawn_wait = 12 }
M.EV_NAME = { [1] = 'clear', [2] = 'garbage', [3] = 'skill', [4] = 'skill-end', [5] = 'topout',
  [6] = 'hold', [7] = 'offline', [8] = 'online', [9] = 'result', [10] = 'lock', [11] = 'spawn', [12] = 'spawn-wait' }
M.EV_ARENA_TO_CODE = { clear = 1, garbage = 2, skill = 3, ['skill-end'] = 4, topout = 5, hold = 6,
  offline = 7, online = 8, result = 9, lock = 10, spawn = 11, ['spawn-wait'] = 12 }
M.GARBAGE_KIND = { send = 1, recv = 2, dry = 3, skill = 4 }
M.GARBAGE_KIND_NAME = { [1] = 'send', [2] = 'recv', [3] = 'dry', [4] = 'skill' }

-- court 定稿的社交码表（唯一真源：scr_social.M；此处同表，供 sync 独立编解码/回归比对）
M.EMOTE_MSG = { [1] = 'steady', [2] = 'cheer', [3] = 'nice', [4] = 'thanks', [5] = 'comfort', [6] = 'great' }
M.EMOTE_MSG_CODE = { steady = 1, cheer = 2, nice = 3, thanks = 4, comfort = 5, great = 6,
  ['稳住'] = 1, ['加油'] = 2, ['漂亮'] = 3, ['谢谢救场'] = 4, ['没关系'] = 5, ['太棒了'] = 6 }
M.EMOTE_KIND = { [1] = 'encourage', [2] = 'praise', [3] = 'thanks', [4] = 'comfort', [5] = 'celebrate' }
M.EMOTE_KIND_CODE = { encourage = 1, praise = 2, thanks = 3, comfort = 4, celebrate = 5,
  ['鼓励'] = 1, ['称赞'] = 2, ['感谢'] = 3, ['安慰'] = 4, ['庆祝'] = 5 }
-- msgCode → kindCode（与 court CATALOG 同源；用于只给 msgId 时的兜底推导）
M.EMOTE_MSG_KIND = { [1] = 1, [2] = 1, [3] = 2, [4] = 3, [5] = 4, [6] = 5 }

M.NAME_ORDER = { 'I', 'O', 'T', 'S', 'Z', 'J', 'L' }

local function toint(v)
  v = tonumber(v)
  if not v or v ~= v then return 0 end
  v = math.floor(v)
  if v < 0 then return 0 end
  if v > 0x7FFFFFFF then return v & 0x7FFFFFFF end
  return v
end
M.toint = toint

local function clamp(v, lo, hi)
  v = toint(v)
  if v < lo then return lo elseif v > hi then return hi end
  return v
end
M.clamp = clamp

local function round10(v)
  v = tonumber(v) or 0
  if v ~= v then return 0 end
  if v < 0 then return 0 end
  return clamp(math.floor(v * 10 + 0.5), 0, 511)
end
-- FULL/CLOCK 的剩余时间和上限各 12 bit；保留旧版低 22 位，高两位放扩展位。
local function elapsed10(v)
  return clamp(math.floor((tonumber(v) or 0) * 10 + 0.5), 0, M.MAX_30)
end
local function round10t(v)
  v = tonumber(v) or 0
  if v ~= v then return 0 end
  if v < 0 then return 0 end
  return clamp(math.floor(v * 10 + 0.5), 0, 4095)
end
M.round10 = round10
M.round10t = round10t

-- 名称 ↔ 调色板/名字索引（I=1..L=7；0=无）
M.nameIdx = function(name)
  if name == nil then return 0 end
  for i = 1, 7 do if M.NAME_ORDER[i] == name then return i end end
  return 0
end
M.idxName = function(i)
  i = toint(i)
  if i < 1 or i > 7 then return nil end
  return M.NAME_ORDER[i]
end

-- 原因/结果码
M.reasonCode = function(reason)
  if type(reason) == 'number' then return clamp(reason, 0, 7) end
  return M.REASON[reason or ''] or 0
end
M.reasonName = function(code) return M.REASON_NAME[toint(code)] or nil end

local function validInt(v)
  return type(v) == 'number' and v == math.floor(v) and v >= 0 and v <= M.MAX_31
end
M.validInt = validInt

--[[===== 实例：W = M.new{ config = CFG } =====]]
function M.new(spec)
  spec = spec or {}
  local cfg = spec.config or spec.cfg or {}
  local shapes = cfg.SHAPES or spec.shapes or {}
  local gray = cfg.COL_GRAY or spec.colGray or 0
  local W = {}
  W.VERSION = M.VERSION
  W.KIND, W.SUB, W.ACT, W.ACT_NAME, W.ACT_ALIAS = M.KIND, M.SUB, M.ACT, M.ACT_NAME, M.ACT_ALIAS
  W.RESYNC_REASON, W.REASON, W.REASON_NAME = M.RESYNC_REASON, M.REASON, M.REASON_NAME
  W.EV, W.EV_NAME, W.EV_ARENA_TO_CODE = M.EV, M.EV_NAME, M.EV_ARENA_TO_CODE
  W.GARBAGE_KIND, W.GARBAGE_KIND_NAME = M.GARBAGE_KIND, M.GARBAGE_KIND_NAME
  W.EMOTE_MSG, W.EMOTE_MSG_CODE = M.EMOTE_MSG, M.EMOTE_MSG_CODE
  W.EMOTE_KIND, W.EMOTE_KIND_CODE = M.EMOTE_KIND, M.EMOTE_KIND_CODE
  W.EMOTE_MSG_KIND = M.EMOTE_MSG_KIND
  W.NAME_ORDER = M.NAME_ORDER
  W.nameIdx, W.idxName = M.nameIdx, M.idxName
  W.reasonCode, W.reasonName = M.reasonCode, M.reasonName
  W.toint, W.clamp, W.round10, W.round10t = M.toint, M.clamp, M.round10, M.round10t
  W.MAX_30, W.MAX_31 = M.MAX_30, M.MAX_31
  W.COLS_MAX, W.ROWS_DEFAULT = M.COLS_MAX, M.ROWS_DEFAULT
  W.shapes = shapes

  -- 调色板：ARGB ↔ 0..8
  local P = { colors = { [0] = 0 }, ids = {}, grayId = 8 }
  for i = 1, 7 do
    local s = shapes[M.NAME_ORDER[i]]
    local col = s and s.color or 0
    P.colors[i] = col
    if col ~= 0 and P.ids[col] == nil then P.ids[col] = i end
  end
  P.colors[8] = gray
  if gray ~= 0 and P.ids[gray] == nil then P.ids[gray] = 8 end
  W.P = P
  W.unknownColors = 0

  function W.colorId(color)
    local v = tonumber(color) or 0
    if v == 0 then return 0 end
    local id = P.ids[v]
    if id then return id end
    -- 兼容调用方直接传 1..8 调色板 id（非 ARGB）
    if v >= 1 and v <= 8 and P.colors[v] == v then return math.floor(v) end
    W.unknownColors = W.unknownColors + 1
    return 8
  end
  function W.idColor(id)
    id = toint(id) & 15
    local col = P.colors[id]
    if col == nil then return 0 end
    return col
  end

  -- 行指纹只做相等比较：空行仍为 0，非空每列一个调色板字节。不能把整行
  -- 移进一个 Lua 整数：32 位运行时第 9 列起丢失；double 也不能精确容纳 64 位。
  -- 线上依然是每格 4 位、小端；ROW 每字 22 位，ROWX 每字 30 位。
  local paletteBytes = {}
  for id = 0, 15 do paletteBytes[id] = string.char(id) end
  local function cellId(word, col)
    if not word or word == 0 then return 0 end
    if type(word) == 'string' then return string.byte(word, col) or 0 end
    -- 兼容原生 Lua 已有的整行数值调用；生产的行指纹不依赖整数宽度。
    return (word >> ((col - 1) * 4)) & 15
  end
  local function putRow(lanes, width, pos, word, cols)
    local mask = (1 << width) - 1
    for col = 1, cols do
      local v = cellId(word, col)
      local k, off = 1 + math.floor(pos / width), pos % width
      lanes[k] = lanes[k] | ((v << off) & mask)
      if off + 4 > width then lanes[k + 1] = lanes[k + 1] | (v >> (width - off)) end
      pos = pos + 4
    end
    return pos
  end
  local function getRow(lanes, width, pos, cols)
    local bytes, used = {}, false
    local mask = (1 << width) - 1
    for col = 1, cols do
      local k, off = 1 + math.floor(pos / width), pos % width
      local v = ((lanes[k] or 0) & mask) >> off
      if off + 4 > width then v = v | ((lanes[k + 1] or 0) << (width - off)) end
      v = v & 15
      bytes[col] = paletteBytes[v]
      if v ~= 0 then used = true end
      pos = pos + 4
    end
    return used and table.concat(bytes) or 0
  end
  function W.rowWord(row, cols)
    if not row then return 0 end
    cols = clamp(cols or cfg.COLS or 10, 1, M.COLS_MAX)
    local bytes, used = {}, false
    for c = 1, cols do
      local id = W.colorId(row[c])
      bytes[c] = paletteBytes[id]
      if id ~= 0 then used = true end
    end
    return used and table.concat(bytes) or 0
  end
  function W.rowFromWord(word, cols)
    cols = clamp(cols or cfg.COLS or 10, 1, M.COLS_MAX)
    local row = {}
    for c = 1, cols do row[c] = W.idColor(cellId(word, c)) end
    return row
  end
  function W.chunksPerRow(cols)
    cols = clamp(cols or cfg.COLS or 10, 1, M.COLS_MAX)
    return math.ceil(cols * 4 / M.CHUNK_BITS)
  end
  function W.rowChunksFromWord(word, cols)
    cols = clamp(cols or cfg.COLS or 10, 1, M.COLS_MAX)
    local out = {}
    for k = 1, W.chunksPerRow(cols) do out[k] = 0 end
    putRow(out, M.CHUNK_BITS, 0, word, cols)
    return out
  end
  function W.rowChunks(row, cols)
    return W.rowChunksFromWord(W.rowWord(row, cols), cols)
  end
  function W.wordFromChunks(chunks, cols)
    cols = clamp(cols or cfg.COLS or 10, 1, M.COLS_MAX)
    return getRow(chunks or {}, M.CHUNK_BITS, 0, cols)
  end
  function W.rowFromChunks(chunks, cols)
    return W.rowFromWord(W.wordFromChunks(chunks, cols), cols)
  end

  -- ===== 活动块（30 bit）：cells16 | name3 | x-1(4) | y-1(5) | rot(2) =====
  -- core_arena: piece.boxCells = {{dr,dc},...}（盒内 1..4），x/y 为包围盒左上角 1-based。
  -- v6.92：左墙贴靠时包围盒左锚可 < 1（旋转块在盒内有空列）。word 的 x 字段保持
  -- 旧语义（clamp 到 1..16，x>=1 时编码逐 bit 不变），负锚的偏移量另存于
  -- c bits9..16（每槽 2 bit，0..3），由 unpackPiece(opts.xShift) 还原真实 x。
  function W.pieceXShift(piece)
    if not piece then return 0 end
    local raw = tonumber(piece.x) or 1
    local base = clamp(raw, 1, 16)
    local sh = base - raw
    if sh < 0 then return 0 end
    if sh > 3 then return 3 end
    return math.floor(sh)
  end
  local function pieceBox(piece)
    local box = {}
    for i = 1, 4 do
      local dr, dc = 0, 0
      if piece.boxCells and piece.boxCells[i] then
        local bc = piece.boxCells[i]
        dr = tonumber(bc.dr or bc[1]) or 0
        dc = tonumber(bc.dc or bc[2]) or 0
      elseif piece.cells and piece.cells[i] then
        local ac = piece.cells[i]
        local col, row
        if ac.col ~= nil or ac.row ~= nil then col, row = ac.col, ac.row
        elseif ac[2] ~= nil and ac[1] ~= nil then row, col = ac[1], ac[2]
        else col, row = 0, 0 end
        if col and row then
          dr = (tonumber(row) or 0) - (tonumber(piece.y) or 1) + 1
          dc = (tonumber(col) or 0) - (tonumber(piece.x) or 1) + 1
        end
      end
      if dr < 1 then dr = 1 elseif dr > 4 then dr = 4 end
      if dc < 1 then dc = 1 elseif dc > 4 then dc = 4 end
      box[i] = { dr = dr, dc = dc }
    end
    return box
  end
  function W.packPiece(piece)
    if not piece then return 0 end
    local name = piece.name
    local ni = M.nameIdx(name)
    if ni == 0 then return 0 end
    local box = pieceBox(piece)
    local cellsBits = 0
    for i = 1, 4 do
      local b = box[i]
      local v = ((b.dr - 1) * 4) + (b.dc - 1)
      cellsBits = cellsBits | ((v & 15) << ((i - 1) * 4))
    end
    -- 前两格不可能同时占盒内 (1,1)。深渊第五格用这段保留编码，
    -- 原四格按形状和朝向重建，额外偏移可越过原盒边界（0..5），仍是 30 位。
    local fifth=piece.boxCells and piece.boxCells[5]
    if fifth then
      local dr,dc=fifth.dr or fifth[1],fifth.dc or fifth[2]
      local sixth=piece.boxCells[6]
      if sixth then
        -- 低八位全零是原四格的非法组合。高字节 1..144 表示第五格 6×6 坐标及第六格朝向。
        local dy,dx=(sixth.dr or sixth[1])-dr,(sixth.dc or sixth[2])-dc
        local dir=dy==-1 and 0 or dx==1 and 1 or dy==1 and 2 or 3
        cellsBits=(1+4*(dr*6+dc)+dir)<<8
      else cellsBits=0xC000 | (dr<<11) | (dc<<8) end
    end
    local x = clamp(tonumber(piece.x) or 1, 1, 16)
    local y = clamp(tonumber(piece.y) or 1, 1, 32)
    local rot = clamp(tonumber(piece.rot) or 0, 0, 3)
    return cellsBits | (ni << 16) | ((x - 1) << 19) | ((y - 1) << 23) | (rot << 28)
  end
  function W.unpackPiece(word, opts)
    word = tonumber(word) or 0
    if word == 0 then return nil end
    local ni = (word >> 16) & 7
    local name = M.idxName(ni)
    if not name then return nil end
    -- v6.92：x 位段按 clamp 后的基准存 1..16；真实负锚（竖 I 贴左 x=-1、Z/J/L/T 贴左 x=0）由 PIECE 子包 c 的每槽 2bit xShift 还原
    local x = ((word >> 19) & 15) + 1 - (opts and tonumber(opts.xShift) or 0)
    local y = ((word >> 23) & 31) + 1
    local rot = (word >> 28) & 3
    local boxCells = {}
    local cells = {}
    for i = 1, 4 do
      local v = (word >> ((i - 1) * 4)) & 15
      local dr = (v >> 2) + 1
      local dc = (v & 3) + 1
      boxCells[i] = { dr = dr, dc = dc }
      cells[i] = { col = x + dc - 1, row = y + dr - 1 }
    end
    local s = shapes[name]
    local code=(word>>8)&255
    local double=code>=1 and code<=144
    if (word&255)==0 and (double or code>=192) and s and s.cells then
      for i=1,double and 6 or 5 do
        local dr,dc
        if i>=5 and double then
          local side=(code-1)%4
          dr,dc=(code-1)//24,((code-1)//4)%6
          if i==6 then
            dr=dr+(side==0 and -1 or side==2 and 1 or 0)
            dc=dc+(side==1 and 1 or side==3 and -1 or 0)
          end
        elseif i==5 then dr,dc=(word >> 11)&7,(word >> 8)&7
        else
          dr,dc=s.cells[i][1],s.cells[i][2]
          for j=1,rot do dr,dc=dc,s.n+1-dr end
        end
        boxCells[i]={dr=dr,dc=dc}
        cells[i]={col=x+dc-1,row=y+dr-1}
      end
    end
    return { name = name, n = s and s.n or 3, color = s and s.color or P.colors[ni] or 0,
      x = x, y = y, rot = rot, boxCells = boxCells, cells = cells }
  end

  -- ===== 组（group）=====
  function W.packGroup(group, slot, board)
    group = group or {}
    slot = clamp(slot or 1, 1, 4) - 1
    board = clamp(board or 1, 1, 2)
    local players = group.players or {}
    local p1 = clamp(players[1] or 0, 0, 1023)
    local p2 = clamp(players[2] or 0, 0, 1023)
    local np = #players
    if np > 2 then np = 2 end
    -- ghost 走独立 GHOST 子包（避免落点变化把组 HUD 包频率拉高）：组包不再携带 ghost
    local ghostPresent, gx, gy = 0, 0, 0
    local c = M.SUB.GROUP
      | ((board - 1) & 1) << 4
      | (slot & 3) << 5
      | ((group.role == 'double') and 1 or 0) << 7
      | (group.isAI and 1 or 0) << 8
      | (np & 3) << 9
      | (group.canHold and 1 or 0) << 11
      | (group.active and 1 or 0) << 12
      | (group.offline and 1 or 0) << 13
      | (group.fullControl and 1 or 0) << 14
      | (group.waitingSpawn and 1 or 0) << 15
      | (group.topout and 1 or 0) << 16
      | ghostPresent << 17
      | (M.nameIdx(group.holdName) & 7) << 18
      | (M.nameIdx(group.nextName) & 7) << 21
      | (clamp(group.id or 0, 0, 63)) << 24
    local score, lines = clamp(group.score or 0, 0, 0x7FFFFFF), clamp(group.lines or 0, 0, 0x7FFF)
    local d = (score & 0xFFFFF) | ((lines & 0x3FF) << 20)
    local e = clamp(group.level or 1, 0, 127)
      | (clamp(group.combo or 0, 0, 31) << 7)
      | ((group.b2b and 1 or 0) << 12)
      | (clamp(group.charge or 0, 0, 127) << 13)
      | (round10(group.cd) << 20)
    -- 无尽长局沿用 d 的低位，f 空闲位带分数高 7 位、消行高 5 位；单字仍不超过 30 位。
    local f = round10(group.skillLeft) | ((round10(group.skillDuration or 0) & 511) << 9)
      | ((score >> 20) << 18) | ((lines >> 10) << 25)
    -- v6.91：g 的低 20 位仍是两名玩家 PID（原语义不变）；高位 20..22 顺带 next2Name 预览。
    -- 旧端只读低 20 位（高位忽略）；旧包高位为 0 → 解出 nil。不增包数/字数，不改服务端定义。
    local next2 = M.nameIdx(group.next2Name) & 7
    -- 23..25 第二槽形状，26..29 两个槽位各有几格深渊污染。沿用 30 位单字。
    local g = (p1 & 1023) | ((p2 & 1023) << 10) | (next2 << 20)
      | ((M.nameIdx(group.hold2Name) & 7) << 23)
      | (clamp(group.holdPollution or 0,0,2) << 26) | (clamp(group.hold2Pollution or 0,0,2) << 28)
    return c, d, e, f, g
  end
  function W.unpackGroup(c, d, e, f, g)
    c, d, e, f, g = toint(c), toint(d), toint(e), toint(f), toint(g)
    local board = ((c >> 4) & 1) + 1
    local slot = ((c >> 5) & 3) + 1
    local isAI = ((c >> 8) & 1) == 1
    local np = (c >> 9) & 3
    local ghostPresent = ((c >> 17) & 1) == 1
    local p1 = g & 1023
    local p2 = (g >> 10) & 1023
    local players = {}
    if np >= 1 and p1 ~= 0 then players[1] = p1 end
    if np >= 2 and p2 ~= 0 then players[2] = p2 end
    local holdName = M.idxName((c >> 18) & 7)
    local nextName = M.idxName((c >> 21) & 7)
    local score = (d & 0xFFFFF) | (((f >> 18) & 127) << 20)
    local lines = ((d >> 20) & 0x3FF) | (((f >> 25) & 31) << 10)
    local level = e & 0x7F
    local combo = (e >> 7) & 31
    local b2b = ((e >> 12) & 1) == 1
    local charge = (e >> 13) & 127
    local cd = ((e >> 20) & 511) / 10
    local skillLeft = (f & 511) / 10
    local skillDuration = ((f >> 9) & 511) / 10
    return {
      id = (c >> 24) & 63, board = board, slot = slot, colorIdx = slot, team = (board == 1) and 1 or 2,
      role = (((c >> 7) & 1) == 1) and 'double' or 'single',
      isAI = isAI, players = players, nPlayers = np,
      canHold = ((c >> 11) & 1) == 1,
      active = ((c >> 12) & 1) == 1,
      offline = ((c >> 13) & 1) == 1,
      fullControl = ((c >> 14) & 1) == 1,
      waitingSpawn = ((c >> 15) & 1) == 1,
      topout = ((c >> 16) & 1) == 1,
      ghost = nil,
      holdName = holdName, hold2Name = M.idxName((g >> 23) & 7), nextName = nextName,
      holdPollution = (g >> 26) & 3, hold2Pollution = (g >> 28) & 3,
      next2Name = M.idxName((g >> 20) & 7),
      score = score, lines = lines, level = level, combo = combo, b2b = b2b,
      charge = charge, cd = cd, skillLeft = skillLeft, skillDuration = skillDuration,
    }
  end

  -- GHOST: c = 7 | (board-1)<<4 | mask<<5；d = slot1(10bit)|slot2<<10；e = slot3|slot4<<10
  -- 每槽 10 bit：present(1) | (x-1)(4)<<1 | (y-1)(5)<<5
  -- v6.92：负锚偏移同样存于 c bits9..16（每槽 2 bit）；旧端读 0 → 旧行为。
  function W.ghostXShift(gh)
    if not gh then return 0 end
    local raw = tonumber(gh.x) or 1
    local base = clamp(raw, 1, 16)
    local sh = base - raw
    if sh < 0 then return 0 end
    if sh > 3 then return 3 end
    return math.floor(sh)
  end
  local function packGhostWord(gh)
    if not gh then return 0 end
    local x = clamp(gh.x or 1, 1, 16)
    local y = clamp(gh.y or 1, 1, 32)
    return 1 | (((x - 1) & 15) << 1) | (((y - 1) & 31) << 5)
  end
  function W.packGhostSub(board, ghostsBySlot)
    board = clamp(board or 1, 1, 2)
    local mask = 0
    local w = { 0, 0, 0, 0 }
    for s = 1, 4 do
      local gh = ghostsBySlot and ghostsBySlot[s]
      if gh then mask = mask | (1 << (s - 1)) end
      w[s] = packGhostWord(gh)
    end
    local c = M.SUB.GHOST | (((board - 1) & 1) << 4) | ((mask & 15) << 5)
    for s = 1, 4 do
      local gh = ghostsBySlot and ghostsBySlot[s]
      c = c | ((W.ghostXShift(gh) & 3) << (9 + 2 * (s - 1)))
    end
    local d = (w[1] & 1023) | ((w[2] & 1023) << 10)
    local e = (w[3] & 1023) | ((w[4] & 1023) << 10)
    return c, d, e, 0, 0
  end
  function W.unpackGhostSub(c, d, e)
    c, d, e = toint(c), toint(d), toint(e)
    local board = ((c >> 4) & 1) + 1
    local mask = (c >> 5) & 15
    local ws = { d & 1023, (d >> 10) & 1023, e & 1023, (e >> 10) & 1023 }
    local out = {}
    local shifts = {}
    for s = 1, 4 do
      local sh = (c >> (9 + 2 * (s - 1))) & 3
      shifts[s] = sh
      if ((mask >> (s - 1)) & 1) == 1 then
        local w = ws[s]
        if (w & 1) == 1 then
          out[s] = { x = ((w >> 1) & 15) + 1 - sh, y = ((w >> 5) & 31) + 1 }
        end
      end
    end
    return { board = board, mask = mask, ghosts = out, shifts = shifts }
  end

  -- ===== STATE 子包 =====
  -- ROW: c = 1 | board<<4 | (start-1)<<5 | count<<10；d..g = 1..2 行的 chunks
  function W.packRowSub(board, startRow, words, cols)
    board = clamp(board or 1, 1, 2)
    startRow = clamp(startRow or 1, 1, 32)
    cols = clamp(cols or 10, 1, M.COLS_MAX)
    local perRow = W.chunksPerRow(cols)
    local maxRows = (perRow <= 2) and 2 or 1
    local n = math.min(#words, maxRows)
    local c = M.SUB.ROW | (((board - 1) & 1) << 4) | (((startRow - 1) & 31) << 5) | ((n & 3) << 10)
    local vals = {}
    for i = 1, n do
      local ch = W.rowChunksFromWord(words[i], cols)
      for k = 1, perRow do vals[#vals + 1] = ch[k] or 0 end
    end
    return c, vals[1] or 0, vals[2] or 0, vals[3] or 0, vals[4] or 0
  end
  function W.unpackRowSub(c, d, e, f, g, cols)
    c, d, e, f, g = toint(c), toint(d), toint(e), toint(f), toint(g)
    local board = ((c >> 4) & 1) + 1
    local startRow = ((c >> 5) & 31) + 1
    local n = (c >> 10) & 3
    cols = clamp(cols or 10, 1, M.COLS_MAX)
    local perRow = W.chunksPerRow(cols)
    if n == 0 or n > 2 or n * perRow > 4 then
      return { board = board, start = startRow, count = 0, rows = {}, invalid = true }
    end
    local pool = { d, e, f, g }
    local rows = {}
    local idx = 1
    for i = 1, n do
      local ch = {}
      for k = 1, perRow do ch[k] = pool[idx] or 0; idx = idx + 1 end
      rows[startRow + i - 1] = W.rowFromChunks(ch, cols)
    end
    return { board = board, start = startRow, count = n, rows = rows }
  end

  -- PIECE: d..g 按 slot 升序紧排活动块；少于四块时，空余的 g 可带整盘
  -- 投影 y（每个原槽 5 位，0 表示无投影，c 第 17 位标记）。x 跟随真实锚。
  -- 不传第三参、满四块、超范围或投影与块不对应时，仍走独立 GHOST。
  function W.packPieceSub(board, piecesBySlot, ghostsBySlot)
    board = clamp(board or 1, 1, 2)
    local mask, words = 0, {}
    local c = M.SUB.PIECE | (((board - 1) & 1) << 4)
    for s = 1, 4 do
      local p = piecesBySlot and piecesBySlot[s]
      local w = p and W.packPiece(p) or 0
      if w ~= 0 then
        mask = mask | (1 << (s - 1))
        words[#words + 1] = w
        c = c | ((W.pieceXShift(p) & 3) << (9 + 2 * (s - 1)))
      end
    end
    c = c | ((mask & 15) << 5)
    if ghostsBySlot and #words < 4 then
      local packed = 0
      for s = 1, 4 do
        local gh = ghostsBySlot[s]
        if gh then
          local y = tonumber(gh.y)
          if mask & (1 << (s - 1)) == 0 or gh.x ~= piecesBySlot[s].x
              or not y or y < 1 or y > 31 or y % 1 ~= 0 then
            packed = nil
            break
          end
          packed = packed | (y << (5 * (s - 1)))
        end
      end
      if packed then c = c | (1 << 17); words[4] = packed end
    end
    return c, words[1] or 0, words[2] or 0, words[3] or 0, words[4] or 0
  end
  function W.unpackPieceSub(c, d, e, f, g)
    c, d, e, f, g = toint(c), toint(d), toint(e), toint(f), toint(g)
    local board = ((c >> 4) & 1) + 1
    local mask = (c >> 5) & 15
    local pool = { d, e, f, g }
    local idx = 1
    local out = {}
    local shifts = {}
    local embedded = mask ~= 15 and (c & (1 << 17)) ~= 0
    local ghosts = embedded and {} or nil
    for s = 1, 4 do
      shifts[s] = (c >> (9 + 2 * (s - 1))) & 3
      if ((mask >> (s - 1)) & 1) == 1 then
        out[s] = pool[idx] or 0
        if embedded and out[s] ~= 0 then
          local y = (g >> (5 * (s - 1))) & 31
          if y ~= 0 then ghosts[s] = { x = ((out[s] >> 19) & 15) + 1 - shifts[s], y = y } end
        end
        idx = idx + 1
      end
    end
    return { board = board, mask = mask, words = out, shifts = shifts,
      ghostInPiece = embedded, ghosts = ghosts }
  end

  -- ROWX（v6.92，仅 FULL 用）：密集多行包。c = 8 | board<<4 | (start-1)<<5 | (n-1)<<10；
  -- d..g = 4×30 bit 共 120 bit 的 little-endian 位流，每行 cols*4 bit（低列在前）。
  -- n ≤ min(4, floor(120/(cols*4)))：10 列 3 行/包、11..15 列 2 行、16 列 1 行。
  function W.maxDenseRows(cols)
    cols = clamp(cols or 10, 1, M.COLS_MAX)
    local n = math.floor(120 / (cols * 4))
    if n > 4 then n = 4 end
    if n < 1 then n = 1 end
    return n
  end
  function W.packRowsDense(board, startRow, words, cols)
    board = clamp(board or 1, 1, 2)
    startRow = clamp(startRow or 1, 1, 32)
    cols = clamp(cols or 10, 1, M.COLS_MAX)
    local n = math.min(#words, W.maxDenseRows(cols))
    if n == 0 then return nil end
    local lanes = { 0, 0, 0, 0 }
    local pos = 0
    for i = 1, n do pos = putRow(lanes, 30, pos, words[i], cols) end
    local c = M.SUB.ROWX | (((board - 1) & 1) << 4) | (((startRow - 1) & 31) << 5) | (((n - 1) & 3) << 10)
    return c, lanes[1], lanes[2], lanes[3], lanes[4]
  end
  function W.unpackRowsDense(c, d, e, f, g, cols)
    c, d, e, f, g = toint(c), toint(d), toint(e), toint(f), toint(g)
    local board = ((c >> 4) & 1) + 1
    local startRow = ((c >> 5) & 31) + 1
    local n = ((c >> 10) & 3) + 1
    cols = clamp(cols or 10, 1, M.COLS_MAX)
    -- v6.92 防御：畸形/未来包的 n 超过该列宽容量会越界读 lanes[5]（nil 算术崩溃）；直接拒收该包
    local maxN = W.maxDenseRows(cols)
    if n > maxN then return { board = board, start = startRow, count = 0, rows = {}, invalid = true } end
    local bits = cols * 4
    local lanes = { d, e, f, g }
    local rows = {}
    for i = 1, n do
      local w = getRow(lanes, 30, (i - 1) * bits, cols)
      rows[startRow + i - 1] = W.rowFromWord(w, cols)
    end
    return { board = board, start = startRow, count = n, rows = rows }
  end

  -- 同一编码用于 FULL 和 CLOCK。第 22、23 位分别补回剩余时间和上限的高位。
  local function packTime(l, lim)
    return (l & 2047) | ((lim & 2047) << 11) | ((l & 2048) << 11) | ((lim & 2048) << 12)
  end
  local function unpackTime(v)
    return { left = ((v & 2047) | ((v >> 11) & 2048)) / 10,
      limit = (((v >> 11) & 2047) | ((v >> 12) & 2048)) / 10 }
  end
  function W.packClockSub(left, limit)
    local l = round10t(left)
    local lim = round10t(limit)
    local c = M.SUB.CLOCK | (packTime(l, lim) << 4)
    return c, 0, 0, 0, 0
  end
  function W.unpackClockSub(c)
    c = toint(c)
    return unpackTime(c >> 4)
  end

  -- EVENT: c = 5 | evType<<4 | board<<8 | groupId<<9；d..g = args
  local function rowsMask(rows)
    if type(rows) == 'number' then return clamp(rows, 0, 0xFFFFF) end
    local mask = 0
    if type(rows) == 'table' then
      for i = 1, #rows do
        local r = tonumber(rows[i])
        if r and r >= 1 and r <= 20 then mask = mask | (1 << (r - 1)) end
      end
    end
    return mask
  end
  local function holesMask(holes)
    if type(holes) == 'number' then return clamp(holes, 0, 0xFFFF) end
    local mask = 0
    if type(holes) == 'table' then
      for i = 1, #holes do
        local c = tonumber(holes[i])
        if c and c >= 1 and c <= 16 then mask = mask | (1 << (c - 1)) end
      end
    end
    return mask
  end
  function W.packEventSub(ev)
    ev = ev or {}
    local code = M.EV_ARENA_TO_CODE[ev.type or ev.kind or ''] or 0
    if code == 0 then return nil end
    local board = clamp(ev.board or 1, 1, 2)
    local gid = clamp(ev.group or 0, 0, 63)
    local c = M.SUB.EVENT | ((code & 15) << 4) | (((board - 1) & 1) << 8) | ((gid & 63) << 9)
    local d, e, f, g = 0, 0, 0, 0
    if code == M.EV.clear then
      d = clamp(ev.n or 0, 0, 31)
      e = rowsMask(ev.rows)
      f = clamp(ev.combo or 0, 0, 31)
      g = clamp(ev.score or 0, 0, M.MAX_30)
    elseif code == M.EV.garbage then
      d = clamp(ev.n or 0, 0, 31)
      e = M.GARBAGE_KIND[ev.kind or ''] or 0
      f = clamp(ev.from or 0, 0, 255)
      g = holesMask(ev.holes)
    elseif code == M.EV.skill then
      d = ev.cast and 1 or 0
      e = clamp(ev.removed or 0, 0, 31)
      f = round10(ev.duration or 0)
      g = round10(ev.left or 0)
    elseif code == M.EV.topout then
      d = clamp(ev.team or 0, 0, 3)
      e = clamp(ev.player or 0, 0, 1023)
    elseif code == M.EV.hold then
      d = M.nameIdx(ev.inName)
      e = M.nameIdx(ev.outName)
    elseif code == M.EV.offline or code == M.EV.online then
      d = clamp(ev.player or 0, 0, 1023)
      e = clamp(ev.group or 0, 0, 63)
      f = ev.takeover and 1 or 0
    elseif code == M.EV.lock then
      d = M.nameIdx(ev.name or ev.piece and ev.piece.name)
    elseif code == M.EV.spawn then
      d = M.nameIdx(ev.name)
      e = clamp(ev.x or 0, 0, 31)
      f = clamp(ev.y or 0, 0, 31)
    elseif code == M.EV.result then
      local r = ev.result or ev
      d = clamp(r.winner or 0, 0, 3)
      e = M.reasonCode(r.reason)
      f = clamp(r.board or 0, 0, 3)
      g = elapsed10(r.at)
    end
    return c, d, e, f, g
  end
  function W.unpackEventSub(c, d, e, f, g)
    c, d, e, f, g = toint(c), toint(d), toint(e), toint(f), toint(g)
    local code = (c >> 4) & 15
    local board = ((c >> 8) & 1) + 1
    local group = (c >> 9) & 63
    local ev = { type = M.EV_NAME[code] or 'unknown', code = code, board = board, group = group }
    if code == M.EV.clear then
      ev.n, ev.rowsMask, ev.combo, ev.score = d, e, f, g
    elseif code == M.EV.garbage then
      ev.n, ev.kind, ev.from, ev.holesMask = d, M.GARBAGE_KIND_NAME[e] or '', f, g
    elseif code == M.EV.skill then
      ev.cast, ev.removed, ev.duration, ev.left = (d == 1), e, f / 10, g / 10
    elseif code == M.EV.topout then
      ev.team, ev.player = d, e
    elseif code == M.EV.hold then
      ev.inName, ev.outName = M.idxName(d), M.idxName(e)
    elseif code == M.EV.offline or code == M.EV.online then
      ev.player, ev.group, ev.takeover = d, e, (f == 1)
    elseif code == M.EV.lock then
      ev.name = M.idxName(d)
    elseif code == M.EV.spawn then
      ev.name, ev.x, ev.y = M.idxName(d), e, f
    elseif code == M.EV.result then
      ev.result = { winner = (d ~= 0) and d or nil, reason = M.reasonName(e), board = (f ~= 0) and f or nil, at = g / 10 }
    end
    return ev
  end

  -- FULL 头：c = cols1(5) | cols2(5)<<5 | rows1(6)<<10 | rows2(6)<<16；d = packTime(left10, limit10)
  function W.packFullHeader(cols1, cols2, rows1, rows2, left, limit)
    cols1 = clamp(cols1 or 10, 1, M.COLS_MAX)
    cols2 = clamp(cols2 or 10, 1, M.COLS_MAX)
    rows1 = clamp(rows1 or M.ROWS_DEFAULT, 1, 32)
    rows2 = clamp(rows2 or M.ROWS_DEFAULT, 1, 32)
    local c = (cols1 & 31) | ((cols2 & 31) << 5) | ((rows1 & 63) << 10) | ((rows2 & 63) << 16)
    local l = round10t(left)
    local lim = round10t(limit)
    local d = packTime(l, lim)
    return c, d, 0, 0, 0
  end
  function W.unpackFullHeader(c, d)
    c, d = toint(c), toint(d)
    return {
      cols = { [1] = c & 31, [2] = (c >> 5) & 31 },
      rows = { [1] = (c >> 10) & 63, [2] = (c >> 16) & 63 },
      clock = unpackTime(d),
    }
  end

  -- ===== 包级 helper =====
  function W.packInput(action, arg)
    local code
    if type(action) == 'number' then code = clamp(action, 0, 15)
    else code = M.ACT[action] or M.ACT[M.ACT_ALIAS[action] or ''] or 0 end
    return code, clamp(arg or 0, 0, M.MAX_30), 0, 0, 0
  end
  function W.unpackInput(c, d)
    c, d = toint(c), toint(d)
    return { action = M.ACT_NAME[c] or nil, actionCode = c, arg = d }
  end
  function W.packResync(reason)
    local code = (type(reason) == 'number') and clamp(reason, 1, 15) or (M.RESYNC_REASON[reason or 'manual'] or M.RESYNC_REASON.manual)
    return code, 0, 0, 0, 0
  end

  -- END：c = winner(2) | reason(3)<<2 | board(2)<<5 ; d = at10 ; e/f = 双方分数；g 两队行数各低10位再各高5位
  -- 低 7 位保留 v14 胜者、原因、棋盘。两份 END 都带最终生命，漏最后一帧也能看清胜负。
  -- 兼容 1,000 血的旧末包。高生命局才用时刻字高四位，低 26 位保留十分秒。
  local function finalWord(c,h,time)
    if not h then return c,time end
    local a,b=clamp(h[1],0,4095),clamp(h[2],0,4095)
    c=c | (1<<27) | ((a&1023)<<7) | ((b&1023)<<17)
    if a>=1024 or b>=1024 then
      c=c | (1<<28)
      time=math.min(time,0x3ffffff) | ((a>>10)<<26) | ((b>>10)<<28)
    end
    return c,time
  end
  local function finalHp(c,time)
    if (c & (1<<27))==0 then return nil,time end
    local a,b=(c>>7)&1023,(c>>17)&1023
    if (c & (1<<28))~=0 then
      a,b=a | (((time>>26)&3)<<10),b | (((time>>28)&3)<<10)
      time=time&0x3ffffff
    end
    return {a,b},time
  end
  function W.packEnd(result, opts)
    result = result or {}
    opts = opts or {}
    local winner = clamp(result.winner or 0, 0, 3)
    local reason = M.reasonCode(result.reason or (winner == 0 and 'draw' or 'topout'))
    local board = clamp(result.board or 0, 0, 3)
    local c = (winner & 3) | ((reason & 7) << 2) | ((board & 3) << 5)
    local d
    c,d = finalWord(c,result.health,elapsed10(result.at))
    local e = clamp(result.score1 or opts.score1 or 0, 0, M.MAX_30)
    local f = clamp(result.score2 or opts.score2 or 0, 0, M.MAX_30)
    local l1 = clamp(opts.lines1 or 0, 0, 0x7FFF)
    local l2 = clamp(opts.lines2 or 0, 0, 0x7FFF)
    local g = (l1 & 1023) | ((l2 & 1023) << 10) | ((l1 >> 10) << 20) | ((l2 >> 10) << 25)
    return c, d, e, f, g
  end
  function W.unpackEnd(c, d, e, f, g)
    c, d, e, f, g = toint(c), toint(d), toint(e), toint(f), toint(g)
    local winner = c & 3
    local reason = (c >> 2) & 7
    local board = (c >> 5) & 3
    local hp,at=finalHp(c,d)
    return {
      winner = (winner ~= 0) and winner or nil,
      winnerRaw = winner, health = hp,
      reason = M.reasonName(reason), reasonCode = reason,
      board = (board ~= 0) and board or nil,
      at = at / 10,
      score1 = e, score2 = f,
      lines1 = (g & 1023) | (((g >> 20) & 31) << 10),
      lines2 = ((g >> 10) & 1023) | (((g >> 25) & 31) << 10),
    }
  end

  -- SETTLE 上报：a=matchId,b=round,c=winner,d=reason,e=score1,f=score2,g=at10
  function W.packSettle(result, opts)
    result = result or {}
    opts = opts or {}
    local winner = clamp(result.winner or 0, 0, 3)
    local reason = M.reasonCode(result.reason or (winner == 0 and 'draw' or 'topout'))
    local c = (winner & 3) | ((reason & 7) << 2) | ((clamp(result.board or 0, 0, 3)) << 5)
    local d = reason
    local e = clamp(result.score1 or opts.score1 or 0, 0, M.MAX_30)
    local f = clamp(result.score2 or opts.score2 or 0, 0, M.MAX_30)
    local g
    c,g = finalWord(c,result.health,elapsed10(result.at))
    return c, d, e, f, g
  end
  function W.unpackSettle(c, d, e, f, g)
    c, d, e, f, g = toint(c), toint(d), toint(e), toint(f), toint(g)
    -- c=winner|reason<<2|board<<5, d=reason 冗余；优先读 d，其次 c
    local reason = d
    if reason == 0 then reason = (c >> 2) & 7 end
    local winner = c & 3
    local board = (c >> 5) & 3
    local hp,at=finalHp(c,g)
    return { winner = (winner ~= 0) and winner or nil, winnerRaw = winner, health = hp,
      reason = M.reasonName(reason), reasonCode = reason,
      board = (board ~= 0) and board or nil,
      score1 = e, score2 = f, at = at / 10 }
  end

  -- ===== 社交（court 53/54/69/70）=====
  -- C2S MARK: a=board,b=col,c=row(0自动),d=group；EMOTE: a=kindCode,b=msgCode
  function W.packSocialC2S(evt)
    evt = evt or {}
    if evt.type == 'mark' then
      local col = clamp(evt.col or 0, 0, 31)
      local row = clamp(evt.row or 0, 0, 31)
      local board = clamp(evt.board or 1, 1, 2)
      local group = clamp(evt.group or 0, 0, 63)
      return M.KIND.C_MARK, board, col, row, group, 0, 0, 0
    elseif evt.type == 'emote' then
      local kc = evt.kindCode or M.EMOTE_KIND_CODE[evt.kind or evt.kindId or ''] or 0
      local mc = evt.msgCode or M.EMOTE_MSG_CODE[evt.msgId or evt.msg or ''] or 0
      return M.KIND.C_EMOTE, clamp(kc, 0, 7), clamp(mc, 0, 15), 0, 0, 0, 0, 0
    end
    return nil
  end
  -- S2C MARK: a=from,b=board,c=col,d=row,e=group,f=colorIdx；EMOTE: a=from,b=kindCode,c=msgCode
  function W.packSocialS2C(evt)
    evt = evt or {}
    if evt.type == 'mark' then
      return M.KIND.S_MARK, clamp(evt.from or 0, 0, 1023), clamp(evt.board or 1, 1, 2),
        clamp(evt.col or 0, 0, 31), clamp(evt.row or 0, 0, 31), clamp(evt.group or 0, 0, 63),
        clamp(evt.colorIdx or 0, 0, 15), 0
    elseif evt.type == 'emote' then
      local kc = evt.kindCode or M.EMOTE_KIND_CODE[evt.kind or ''] or 0
      local mc = evt.msgCode or M.EMOTE_MSG_CODE[evt.msgId or evt.msg or ''] or 0
      return M.KIND.S_EMOTE, clamp(evt.from or 0, 0, 1023), clamp(kc, 0, 7), clamp(mc, 0, 15), 0, 0, 0, 0
    end
    return nil
  end
  function W.unpackSocialC2S(kind, a, b, c, d)
    a, b, c, d = toint(a), toint(b), toint(c), toint(d)
    if kind == M.KIND.C_MARK then
      return { type = 'mark', board = a, col = b, row = c, group = d }
    elseif kind == M.KIND.C_EMOTE then
      return { type = 'emote', kindCode = a, msgCode = b,
        kind = M.EMOTE_KIND[a], msgId = M.EMOTE_MSG[b] }
    end
    return nil
  end
  function W.unpackSocialS2C(kind, a, b, c, d, e, f)
    a, b, c, d, e, f = toint(a), toint(b), toint(c), toint(d), toint(e), toint(f)
    if kind == M.KIND.S_MARK then
      return { type = 'mark', from = a, board = b, col = c, row = d, group = e, colorIdx = f }
    elseif kind == M.KIND.S_EMOTE then
      return { type = 'emote', from = a, kindCode = b, msgCode = c,
        kind = M.EMOTE_KIND[b], msgId = M.EMOTE_MSG[c] }
    end
    return nil
  end

  -- ===== kind 分类 / 包尺寸 =====
  function W.isMatchKind(kind)
    kind = toint(kind)
    return kind == M.KIND.INPUT or kind == M.KIND.RESYNC or kind == M.KIND.STATE
      or kind == M.KIND.FULL or kind == M.KIND.ENDPKT or kind == M.KIND.SETTLE
  end
  function W.isSocialKind(kind)
    kind = toint(kind)
    return kind == M.KIND.C_MARK or kind == M.KIND.C_EMOTE or kind == M.KIND.S_MARK or kind == M.KIND.S_EMOTE
  end
  function W.isStateSub(c, sub)
    return (toint(c) & 15) == sub
  end

  return W
end

--[[===== 静态常量（无需实例也能读数）=====]]
M.PACKET_INTS = 10
M.PACKET_BYTES = 40

return M
