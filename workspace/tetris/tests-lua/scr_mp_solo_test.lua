--[[==========================================================================
 tests-lua/scr_mp_solo_test.lua —— 联机对局控制器的 **1v1 SOLO 状态机**（v1.2）
 ----------------------------------------------------------------------------
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs scr_mp
 判据：输出全 PASS、退出码 0。

 覆盖：
   ① 准备闸（stage=5）solo 模型：myNo/oppNo/对标签/双方准备态；回车=PLAY_READY；
      闸期旋转+移动键都可本地试控（1v1 每名玩家全操作自己的盘）
   ② stage=6 → SOLO 形态（不是 v1.1 的 HOST/MIRROR）：两盘重开、底栏 solo 提示
   ③ 发送：FULL/PIECE/BOARD(boardId=0)/HUD；不发 AI_PIECE；无变化不重发
   ④ 收包：FULL 只清对手盘；BOARD/PIECE 落 G[2]；HUD 走 applyHudSolo；
      重复序号丢弃、跳号发 RESYNC、收到 RESYNC 下一拍补 FULL
   ⑤ 自己顶死：发 EVENT GAMEOVER(b=2)+SETTLE(2)，本地 result=2（你输了），只结算一次
   ⑥ 对手顶死：收到 GAMEOVER ⇒ 本地 result=1（你赢了）
   ⑦ SOLO 期动作全部交还 main（返回 false）；stage 7 兜底不重复结算；回大厅 reset
   ⑧ sendGarbage：1v1 技能垃圾行走 EVENT GARBAGE（远端对手收到自己推）
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local W = load('lua/tetris/core_mp.lua')
local SCR = load('lua/tetris/scr_mp.lua')
local P = W.palette(CFG)
local COL_I, COL_T, COL_L = CFG.SHAPES.I.color, CFG.SHAPES.T.color, CFG.SHAPES.L.color

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then pass = pass + 1
  else
    fail = fail + 1
    print('FAIL ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or ''))
  end
end

local function mkFrame(o)
  o = o or {}
  local mr = o.myReady == true
  local orr = o.oppReady == true
  return {
    stage = o.stage or 6, mode = 1, players = 2,
    slots = { 5, 5, 6, 6, 0, 0, 0, 0 },
    readySlots = { mr, mr, orr, orr, false, false, false, false },
    pairs = {
      { tag = 'P5', rotation = 5, action = 5, rotReady = mr, actReady = mr },
      { tag = 'P6', rotation = 6, action = 6, rotReady = orr, actReady = orr },
    },
  }
end
local function emptyBoard()
  local b = {}
  for r = 1, CFG.ROWS do
    b[r] = {}
    for c = 1, CFG.COLS do b[r][c] = 0 end
  end
  return b
end
local function mkGame(o)
  o = o or {}
  return {
    board = o.board or emptyBoard(), piece = o.piece,
    score = o.score or 0, lines = o.lines or 0, level = o.level or 1,
    nextName = 'T', bagQ = { { name = 'S' } }, st = { name = 'I', can = true },
    combo = 0, gameOver = o.gameOver == true,
  }
end

local function newH(o)
  o = o or {}
  local h = { sent = {}, calls = { piece = {}, boardRow = {}, afterBoard = {}, hudSolo = {},
    clearBoard = {}, garbage = {}, settle = {}, gate = {}, hints = {}, applyLocal = {} },
    frame = mkFrame(o), now = 0 }
  h.g1 = mkGame(o.g1)
  h.g2 = mkGame(o.g2)
  local env = {
    frame = function() return h.frame end,
    selfId = function() return 5 end,
    sendPlayReady = function() h.calls.playReady = (h.calls.playReady or 0) + 1 return true end,
    sendLobbyAction = function(kind) h.calls.lobbyAction = kind return true end,
    prepare = function() h.calls.prepare = (h.calls.prepare or 0) + 1 end,
    resetForRun = function() h.calls.reset = (h.calls.reset or 0) + 1 end,
    clearBoards = function() h.calls.clearBoards = true end,
    clearBoard = function(idx) h.calls.clearBoard[#h.calls.clearBoard + 1] = idx end,
    board = function(idx) return (idx == 2) and h.g2 or h.g1 end,
    applyPiece = function(boardId, piece)
      h.calls.piece[#h.calls.piece + 1] = { boardId = boardId, piece = piece }
    end,
    applyBoardRow = function(boardId, r, row)
      h.calls.boardRow[#h.calls.boardRow + 1] = { boardId = boardId, r = r, row = row }
    end,
    afterBoard = function(boardId) h.calls.afterBoard[#h.calls.afterBoard + 1] = boardId end,
    applyHud = function(x) h.calls.hud = x end,
    applyHudSolo = function(x) h.calls.hudSolo[#h.calls.hudSolo + 1] = x end,
    applyGarbage = function(n) h.calls.garbage[#h.calls.garbage + 1] = n end,
    applyLocal = function(a) h.calls.applyLocal[#h.calls.applyLocal + 1] = a return true end,
    applyRemote = function(a) h.calls.applyRemote = a end,
    renderGate = function(m) h.calls.gate[#h.calls.gate + 1] = m end,
    closeGate = function() h.calls.gateClosed = true end,
    setHints = function(kind, r) h.calls.hints[#h.calls.hints + 1] = { kind = kind, r = r } end,
    showSettle = function(result) h.calls.settle[#h.calls.settle + 1] = result end,
    flashClear = function() end,
  }
  h.S = SCR.new {
    wire = W, config = CFG, log = function() end,
    send = function(seq, kind, a, b, c, d, e, f, gg)
      h.sent[#h.sent + 1] = { seq = seq, kind = kind, a = a or 0, b = b or 0, c = c or 0,
        d = d or 0, e = e or 0, f = f or 0, g = gg or 0 }
      return true
    end,
    now = function() return h.now end,
    env = env,
  }
  return h
end
local function sentOf(h, kind)
  local out = {}
  for i = 1, #h.sent do if h.sent[i].kind == kind then out[#out + 1] = h.sent[i] end end
  return out
end
local function countKind(h, kind) return #sentOf(h, kind) end

----------------------------------------------------------------------------
-- ① 准备闸（stage=5）：solo 模型 + 逐人就绪 + 全操作试控
----------------------------------------------------------------------------
local h = newH { stage = 5 }
ok(h.S.onStage(5) == true, '①-1 SOLO：stage=5 准备闸接住')
local gm = h.calls.gate[#h.calls.gate] or {}
ok(gm.solo == true and gm.myNo == 5 and gm.oppNo == 6 and gm.mateNo == 6,
  '①-2 闸模型 solo/myNo=5/oppNo=6（同一玩家双填两槽不会被当队友）',
  tostring(gm.solo) .. '/' .. tostring(gm.myNo) .. '/' .. tostring(gm.oppNo))
ok(gm.myReady == false and gm.oppReady == false, '①-3 初始双方未准备')
ok(not h.S.toggleReady(), 'solo requires practice')
for _, a in ipairs({'left','right','rot','soft','hard','hold','skill1'}) do h.S.onAction(a, 'down') end
ok(#h.calls.applyLocal == 7 and h.S.state().gate.practiceDone, 'solo completed all actions')
h.calls.applyLocal = {}
ok(h.S.onAction('confirm', 'down') == true and (h.calls.playReady or 0) == 1,
  '①-4 闸期按确认 = 发 PLAY_READY（我准备好了）')
-- ⚠ 回归：solo 对的「队友槽」坐的是自己 ⇒ 对手准备态必须取另一对，不能拿 mateSlot
local hR = newH { stage = 5, myReady = true, oppReady = false }
hR.S.onStage(5)
local gmR = hR.calls.gate[#hR.calls.gate] or {}
ok(gmR.myReady == true and gmR.oppReady == false,
  '①-6 自己已准备/对手未准备 ⇒ oppReady=false（不把自己的就绪位当对手）',
  tostring(gmR.myReady) .. '/' .. tostring(gmR.oppReady))
local hO = newH { stage = 5, myReady = false, oppReady = true }
hO.S.onStage(5)
local gmO = hO.calls.gate[#hO.calls.gate] or {}
ok(gmO.myReady == false and gmO.oppReady == true,
  '①-7 对手已准备/自己未准备 ⇒ oppReady=true', tostring(gmO.myReady) .. '/' .. tostring(gmO.oppReady))
h.S.onAction('rot', 'down')
h.S.onAction('left', 'down')
ok(#h.calls.applyLocal == 2, '①-5 闸期 solo 旋转/移动都可本地试控（全操作）', #h.calls.applyLocal)

----------------------------------------------------------------------------
-- ② stage=6 → SOLO（不是 v1.1 的 HOST/MIRROR）
----------------------------------------------------------------------------
h = newH { stage = 6 }
h.S.onStage(5)
ok(h.S.onStage(6) == true and h.S.isSolo() == true,
  '②-1 stage=6 → SOLO 形态（不再按 role 分 host/mirror）')
ok((h.calls.reset or 0) == 1, '②-2 RUN 时两盘重开（resetForRun 被调用）')
local hk = h.calls.hints[#h.calls.hints] or {}
ok(hk.kind == 'solo' and hk.r and hk.r.oppNo == 6,
  '②-3 底栏提示切 solo 文案（带去对手号）', tostring(hk.kind))

----------------------------------------------------------------------------
-- ③ 发送侧：FULL / PIECE / BOARD(boardId=0) / HUD；不发 AI_PIECE；无变化不重发
----------------------------------------------------------------------------
h.g1.board[20][1] = COL_I
h.g1.board[20][2] = COL_T
h.g1.piece = { name = 'T', cells = { { 1, 1 }, { 2, 1 }, { 1, 2 }, { 1, 3 } }, x = 3, y = 2 }
h.S.tick(0.11)
ok(countKind(h, W.KIND.FULL) == 1, '③-1 开打首拍发 FULL（对手盘清空 + 全量补齐）')
ok(countKind(h, W.KIND.PIECE) == 1, '③-2 发自己的活动块 PIECE')
local bds = sentOf(h, W.KIND.BOARD)
local allSelf = #bds > 0
for i = 1, #bds do if (bds[i].a & 1) ~= 0 then allSelf = false end end
ok(allSelf, '③-3 BOARD 包 boardId 位恒 0（发送方自己的盘）', #bds)
ok(countKind(h, W.KIND.AI_PIECE) == 0, '③-4 不发 AI_PIECE（1v1 没有 AI 盘）')
ok(countKind(h, W.KIND.HUD) == 1, '③-5 发自己的 HUD（对手盘右栏显示对手成绩）')
local n0 = #h.sent
h.S.tick(0.11)
ok(#h.sent == n0, '③-6 无变化不重复发（10Hz 差量节流）', #h.sent - n0)

----------------------------------------------------------------------------
-- ④ 收包：FULL 只清对手盘；BOARD/PIECE 落 G[2]；HUD 走 applyHudSolo；序号门禁
----------------------------------------------------------------------------
h = newH { stage = 6 }
h.S.onStage(5)
h.S.onStage(6)
h.S.onRelay { from = 6, seq = 10, kind = W.KIND.FULL, a = 0 }
ok(h.calls.clearBoard[1] == 2, '④-1 对手 FULL 只清本地 G[2]（自己盘不动）', h.calls.clearBoard[1])
local oppBoard = emptyBoard()
oppBoard[2][3] = COL_L
local bp = W.boardPackets(W.SOLO.SELF_BOARD, { 2 }, oppBoard, P)[1]
bp.seq, bp.from = 11, 6
h.S.onRelay(bp)
local br = h.calls.boardRow[#h.calls.boardRow] or {}
ok(br.boardId == 1 and br.r == 2 and br.row[3] == COL_L,
  '④-2 对手 BOARD 行落本地 boardId=1（= G[2]）', tostring(br.boardId) .. '/' .. tostring(br.r))
ok(h.calls.afterBoard[#h.calls.afterBoard] == 1, '④-3 应用后刷新对手盘渲染（afterBoard(1)）')
local oppPieceW = W.packPiece { name = 'L', cells = { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 2, 3 } },
  x = 4, y = 3 }
h.S.onRelay { from = 6, seq = 12, kind = W.KIND.PIECE, a = oppPieceW }
local ap = h.calls.piece[#h.calls.piece] or {}
ok(ap.boardId == 2 and ap.piece and ap.piece.name == 'L',
  '④-4 对手 PIECE 落 boardId=2（= G[2]）', tostring(ap.boardId))
local ha, hb, hc, hd, he, hf = W.packHud { score = 777, lines = 9, level = 3, nextName = 'Z' }
h.S.onRelay { from = 6, seq = 13, kind = W.KIND.HUD, a = ha, b = hb, c = hc, d = hd, e = he, f = hf }
ok(h.calls.hudSolo[1] and h.calls.hudSolo[1].score == 777 and h.calls.hudSolo[1].lines == 9,
  '④-5 对手 HUD 走 applyHudSolo（只解 a/b/e/f）')
h.S.onRelay { from = 6, seq = 13, kind = W.KIND.HUD, a = ha, b = hb, c = hc, d = hd, e = he, f = hf }
ok(#h.calls.hudSolo == 1, '④-6 重复序号包丢弃')
local np = #h.calls.piece
h.S.onRelay { from = 6, seq = 20, kind = W.KIND.PIECE, a = oppPieceW }
ok(#h.calls.piece == np and h.sent[#h.sent].kind == W.KIND.RESYNC,
  '④-7 跳号 ⇒ 不应用该包 + 发 RESYNC 请求全量', h.sent[#h.sent].kind)
h.S.onRelay { from = 6, seq = 20, kind = W.KIND.FULL, a = 0 }
ok(h.S.state().soloWantResync == false, '④-8 收到 FULL 后退出重同步态')
-- 防御：from 读不到时服务端可能把包也回投给自己 ⇒ 自己的包不能当对手包应用
local nSelf = #h.calls.boardRow
local selfBp = W.boardPackets(W.SOLO.SELF_BOARD, { 5 }, oppBoard, P)[1]
selfBp.seq, selfBp.from = 30, 5
h.S.onRelay(selfBp)
ok(#h.calls.boardRow == nSelf, '④-8b from=自己 的中继包被丢弃（防镜像自污染）')
h.S.onRelay { from = 6, seq = 31, kind = W.KIND.FULL, a = 0 }
h.S.onRelay { from = 6, seq = 1, kind = W.KIND.RESYNC, a = 0 }
ok(h.S.state().wantFull == true, '④-9 对手请求 RESYNC ⇒ 本机下一拍补 FULL')
local nf = countKind(h, W.KIND.FULL)
h.S.tick(0.11)
ok(countKind(h, W.KIND.FULL) == nf + 1, '④-10 下一拍真的发了 FULL', countKind(h, W.KIND.FULL))

----------------------------------------------------------------------------
-- ⑤ 自己顶死：EVENT GAMEOVER(b=2) + SETTLE(2) + 本地「你输了」；只结算一次
----------------------------------------------------------------------------
h = newH { stage = 6 }
h.S.onStage(5)
h.S.onStage(6)
h.g1.gameOver = true
h.S.tick(0.11)
local evs = sentOf(h, W.KIND.EVENT)
ok(#evs == 1 and W.parseSoloEvent(evs[1]) == W.EV.GAMEOVER
  and select(2, W.parseSoloEvent(evs[1])) == W.SOLO.RESULT_LOSE,
  '⑤-1 自己顶死发 EVENT GAMEOVER + b=2（发送方顶死）')
local sts = sentOf(h, W.KIND.SETTLE)
ok(#sts == 1 and sts[1].a == W.SOLO.RESULT_LOSE, '⑤-2 同时上报 SETTLE(2)（服务端进 stage=7）')
ok(h.calls.settle[1] == 2, '⑤-3 本地结算 result=2（你输了）')
h.S.tick(0.11)
ok(#h.calls.settle == 1, '⑤-4 顶死只结算一次（settled 门禁）')
h.S.onStage(7)
ok(#h.calls.settle == 1, '⑤-5 stage=7 兜底不重复出结算（已展示过）')

----------------------------------------------------------------------------
-- ⑥ 对手顶死：收到 GAMEOVER ⇒ 本地「你赢了」；GARBAGE ⇒ 推给自己盘
----------------------------------------------------------------------------
h = newH { stage = 6 }
h.S.onStage(5)
h.S.onStage(6)
h.S.onRelay { from = 6, seq = 1, kind = W.KIND.FULL, a = 0 }
local go = W.packSoloGameOver()
go.seq, go.from = 2, 6
h.S.onRelay(go)
ok(h.calls.settle[1] == 1, '⑥-1 对手顶死 ⇒ 本地 result=1（你赢了）')
h = newH { stage = 6 }
h.S.onStage(5)
h.S.onStage(6)
h.S.onRelay { from = 6, seq = 1, kind = W.KIND.FULL, a = 0 }
local gb = W.packSoloEvent(W.EV.GARBAGE, 2)
gb.seq, gb.from = 2, 6
h.S.onRelay(gb)
ok(h.calls.garbage[1] == 2, '⑥-2 对手技能垃圾行 ⇒ 本地 push 2 行到自己盘')

----------------------------------------------------------------------------
-- ⑦ SOLO 期动作全交还 main；回大厅 reset 清干净
----------------------------------------------------------------------------
h = newH { stage = 6 }
h.S.onStage(5)
h.S.onStage(6)
ok(h.S.onAction('left', 'down') == false and h.S.onAction('rot', 'down') == false
  and h.S.onAction('hard', 'down') == false and h.S.onAction('confirm', 'down') == false,
  '⑦-1 SOLO 期所有动作返回 false（交给 main 的本地玩法路径执行）')
ok(h.S.onStage(1) == true and h.S.active() == false and h.S.state().solo == false,
  '⑦-2 回大厅 stage=1 ⇒ reset 回 IDLE（solo 状态清空）')

----------------------------------------------------------------------------
-- ⑧ sendGarbage：1v1 技能垃圾走 EVENT GARBAGE；非 SOLO 恒 false
----------------------------------------------------------------------------
h = newH { stage = 6 }
h.S.onStage(5)
h.S.onStage(6)
h.S.sendGarbage(3)
local gg = sentOf(h, W.KIND.EVENT)
ok(#gg == 1 and select(1, W.parseSoloEvent(gg[1])) == W.EV.GARBAGE
  and select(2, W.parseSoloEvent(gg[1])) == 3,
  '⑧-1 sendGarbage(3) 发 EVENT GARBAGE b=3')
local hIdle = newH { stage = 1 }
ok(hIdle.S.sendGarbage(3) == false, '⑧-2 非 SOLO 阶段 sendGarbage 不发（防止误发）')

print(string.format('\n== scr_mp_solo_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
