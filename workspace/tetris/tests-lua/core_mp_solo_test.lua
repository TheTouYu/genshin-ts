--[[==========================================================================
 tests-lua/core_mp_solo_test.lua —— 1v1 SOLO 编解码路径（core_mp 的 v1.2 新增面）
 ----------------------------------------------------------------------------
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs core_mp
 判据：输出全 PASS、退出码 0。

 为什么单独一条：v1.1 只测了"合作 host→mirror"那条线（而且 core_mp 此前零 L0 断言，
 靠 L1 用例间接覆盖）。1v1 把方向语义改成「发送方把自己的盘发给对手」，一旦 boardId/
  HUD 字段/事件号哪一位漂了，表现是"对手盘不动/对手成绩乱跳"，很难在现场定位。
 本文件把 SOLO 的位布局与白名单逐条钉死。
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local W = load('lua/tetris/core_mp.lua')
local P = W.palette(CFG)

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then pass = pass + 1
  else
    fail = fail + 1
    print('FAIL ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or ''))
  end
end

----------------------------------------------------------------------------
-- ① SOLO 常量与包种类白名单
----------------------------------------------------------------------------
ok(W.SOLO.SELF_BOARD == 0 and W.SOLO.OPP_BOARD == 1 and W.SOLO.RESULT_LOSE == 2,
  '①-1 SOLO 常量：SELF_BOARD=0 / OPP_BOARD=1 / RESULT_LOSE=2',
  W.SOLO.SELF_BOARD .. '/' .. W.SOLO.OPP_BOARD .. '/' .. W.SOLO.RESULT_LOSE)
local allowed = { W.KIND.PIECE, W.KIND.BOARD, W.KIND.HUD, W.KIND.EVENT,
  W.KIND.FULL, W.KIND.RESYNC, W.KIND.SETTLE }
local allOK = true
for _, k in ipairs(allowed) do if not W.isSoloKind(k) then allOK = false end end
ok(allOK, '①-2 SOLO 白名单 = PIECE/BOARD/HUD/EVENT/FULL/RESYNC/SETTLE')
ok(W.isSoloKind(W.KIND.REQ) == false and W.isSoloKind(W.KIND.AI_PIECE) == false,
  '①-3 共操专用包（REQ/AI_PIECE）不在 SOLO 白名单（1v1 没有主机/镜像角色）')

----------------------------------------------------------------------------
-- ② 行 / 盘面（SOLO 发送自己盘：boardId 恒 0）
----------------------------------------------------------------------------
local COL_I = CFG.SHAPES.I.color
local COL_T = CFG.SHAPES.T.color
local COL_L = CFG.SHAPES.L.color
local row = { COL_I, 0, COL_T, 0, 0, COL_L, 0, 0, COL_I, 0 }
local lo, hi = W.packRowCells(row, P, 10)
local back = W.unpackRow(lo, hi, P, 10)
local same = true
for c = 1, 10 do if back[c] ~= row[c] then same = false end end
ok(same, '②-1 一行 10 格 4bit×2 编解码往返（颜色经调色板索引）')
ok(W.rowFromWord(W.rowWord(lo, hi), P)[3] == COL_T,
  '②-2 rowWord/rowFromWord 往返（差量比较用的整行压缩键）')

local board = {}
for r = 1, CFG.ROWS do board[r] = {} for c = 1, CFG.COLS do board[r][c] = 0 end end
board[3][1] = COL_I
board[3][2] = COL_T
board[4][7] = COL_L
local pkts = W.boardPackets(W.SOLO.SELF_BOARD, { 3, 4 }, board, P)
ok(#pkts == 1, '②-3 两行相邻变化打成一个 BOARD 包', #pkts)
local parsed = W.parseBoardPacket(pkts[1], P)
ok((pkts[1].a & 1) == W.SOLO.SELF_BOARD, '②-4 BOARD.a 的 boardId 位 = 0（发送方自己的盘）',
  pkts[1].a & 1)
ok(parsed.boardId == 0 and parsed.count == 2 and parsed.start == 3,
  '②-5 BOARD 包解出 boardId=0 / start=3 / count=2')
ok(parsed.rows[3][1] == COL_I and parsed.rows[3][2] == COL_T and parsed.rows[4][7] == COL_L,
  '②-6 解出的行颜色正确（对手盘可直接按行覆盖渲染）')

----------------------------------------------------------------------------
-- ③ 活动块（SOLO 发自己的块）
----------------------------------------------------------------------------
local piece = { name = 'T', cells = { { 1, 1 }, { 2, 1 }, { 1, 2 }, { 1, 3 } }, x = 3, y = 5 }
local word = W.packPiece(piece)
local up = W.unpackPiece(word, P)
ok(up and up.name == 'T' and up.x == 3 and up.y == 5,
  '③-1 PIECE 28bit 往返：名字/x/y', up and (up.name .. '@' .. up.x .. ',' .. up.y))
ok(up and up.cells[2][1] == 2 and up.cells[2][2] == 1,
  '③-2 PIECE 盒内 cell 往返（对手盘要按同一形状画活动块）')

----------------------------------------------------------------------------
-- ④ HUD（SOLO 只发自己那一半；c/d 的 AI 账字段不会被对手当数据）
----------------------------------------------------------------------------
local hud = { score = 12345, lines = 42, level = 7, nextName = 'S', bagName = 'Z',
  holdName = 'I', canHold = true, combo = 5, charge = 0 }
local a, b, c, d, e, f = W.packHud(hud)
ok(c == 0 and d == 1024, '④-1 SOLO HUD 的 AI 账字段固定为 0 / aiLevel=1（不参与 1v1）',
  tostring(c) .. '/' .. tostring(d))
local sh = W.unpackSoloHud(a, b, e, f)
ok(sh.score == 12345 and sh.lines == 42 and sh.level == 7,
  '④-2 unpackSoloHud 成绩/消行/等级往返', sh.score .. '/' .. sh.lines .. '/' .. sh.level)
ok(sh.nextName == 'S' and sh.bagName == 'Z' and sh.holdName == 'I'
  and sh.canHold == true and sh.combo == 5,
  '④-3 unpackSoloHud 下一块/袋首/Hold/可 Hold/连击往返')
ok(sh.aiScore == nil and sh.aiLines == nil and sh.aiLevel == nil and sh.score == 12345,
  '④-4 SoloHud 不含 AI 账字段（c/d 不泄漏到对手数据）')

----------------------------------------------------------------------------
-- ⑤ 事件（GAMEOVER / GARBAGE）：事件号在低 4 位，boardId 位恒 0
----------------------------------------------------------------------------
local ev = W.packSoloEvent(W.EV.GARBAGE, 3)
ok(ev.kind == W.KIND.EVENT and (ev.a & 15) == W.EV.GARBAGE and ((ev.a >> 4) & 7) == 0,
  '⑤-1 packSoloEvent：kind=EVENT、事件号低 4 位、boardId 位=0', tostring(ev.a))
local et, eb = W.parseSoloEvent(ev)
ok(et == W.EV.GARBAGE and eb == 3, '⑤-2 parseSoloEvent：GARBAGE 行数 3 往返', tostring(et) .. '/' .. tostring(eb))
local go = W.packSoloGameOver()
local gt, gb = W.parseSoloEvent(go)
ok(gt == W.EV.GAMEOVER and gb == W.SOLO.RESULT_LOSE,
  '⑤-3 packSoloGameOver：GAMEOVER + b=2（发送方顶死 ⇒ 接收方赢）', tostring(gt) .. '/' .. tostring(gb))

----------------------------------------------------------------------------
-- ⑥ 序号判定（SOLO 双方各自单调序号；重复包丢弃、跳号请求重同步）
----------------------------------------------------------------------------
ok(W.seqNewer(1, nil) == true and W.seqNewer(5, 5) == false and W.seqNewer(6, 5) == true,
  '⑥-1 seqNewer：首包接受 / 同号丢弃 / 新号接受')

print(string.format('\n== core_mp_solo_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
