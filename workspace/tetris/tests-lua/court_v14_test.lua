--[[==========================================================================
 tests-lua/court_v14_test.lua —— v14 比赛/观战互动界面（task-6）headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && E:/tools/lua53/lua53.exe tests-lua/court_v14_test.lua
 或 node qxqy/run-l0.mjs court_v14
 判据：输出全 PASS、退出码 0。

 覆盖（v14 §3/§4 + 用户 2026-12-14 单房唯一一场修订 + lead 实例预算优化）：
   ① 模型归一：arena 快照（boards/groups/teams/clock/result/back）→ 本机组/队/盘/职责/pad 裁剪；缺快照推导；
      1v1/2v2/3v3 方案 A/4v4、合作 2/3/8 人（多组、奇数尾单人全控、双人组常态分工/技能期全控/接管）
   ② 版面几何：10/12/16 列双盘、两侧分组卡、pad、底栏、顶栏；1600×900/1280×720/2013×899/2560×1080；
      PC 与手机、无 kit、无 social 模块；热区全覆盖可视项、互不重叠、不出画布
   ③ 双盘渲染（v691 复用单人美术）：盘底/格缝网格/逐格方块（不再跨格合并）/ghost 全走 view_board；
      网格与方块零相交、活动块 piece.cells 逐格叠画、队色外框、队标+分数+「你」、倒计时、模式/轮次、回厅投票进度
   ④ 分组卡：组色/标签/姓名（▲行动手 ★旋转手 ◎全控、昵称截短）/技能状态与进度条（充能/可释放/释放中/
      冷却/离线/顶死/等待出块/全控）/AI 卡；观战关注（卡片高亮+关注徽章+盘上活动块外框+follow hit）
   ⑤ 操作热区：PC/手机 pad 按职责显示（行动手 4 / 旋转手 3 / 单人·全控·接管 7 / 观战 0）；
      arena.left/right/rot/soft/hard/hold/skill + arena.mark + arena.mark.c<N> + arena.leave / arena.exitSpectate
   ⑥ 落点标记：轮廓+组色+来源 P 签、自动落点行、每人 1 个（新替旧）、全场 ≤4、TTL 3.5s、观战不可见/不可发、
      对抗仅本队本盘、旧轮丢弃
   ⑦ 情绪消息：6 条覆盖 5 类、toast 在盘下专用条（不压棋盘/按钮/教学）、最多显示最新 2 条、TTL 4s、
      限频（2s/条、10s≤4 条）、超限可见提示、发送者组色
   ⑧ 交互控制器：pad 按下/松手（left→leftUp）、一次性动作、职责拒绝、观战拒绝、回厅/退出观战、
      标记模式（M→←→→Enter）、关注切换、申请下一局（room 52 语义 + 掩码/ACK/超时）、
      hit 回调闭环（CursorClick/Down/Up 直接驱动控制器）、三态色、sigKey 驱动重放
   ⑨ 线协议：C2S 53 {a=board,b=col,c=row,d=group,e=round} / 54 {a=kindCode,b=msgCode}；
      S2C 69 {a=from,b=board,c=col,d=row,e=group,f=0} / 70 {a=from,b=kindCode,c=msgCode}；encode/decode 往返；
      旧轮/旧场丢弃；match.id/round 变化重置社交状态
   ⑩ 键鼠输入：onKey 归一动作（mark/cancel/confirm/left/right/up/down/followPrev/followNext/nextRound/
      emote1..6/back）；非标记态 left/right 返回 false 不抢玩法键；观战 ←→ 切关注；数字键发消息
   ⑪ 增量友好：仅状态变化时 key 集不变；新增标记只增 key；无 social / 无 kit 仍完整；文案 COPY 覆盖；
      稀疏玩家号；观战 SETTLE 仍可关注/申请下一局/退出
   ⑫ 高堆压力记录：空盘 441~456 / 半盘 641~716 / 满盘 833~972（含单人技能区 246 固定成本），预算 1000；
      逐格 50 块测试、网格不压方块机检（互交 0）
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local VS = load('lua/tetris/view_social.lua')
local VA = load('lua/tetris/view_arena.lua')
local SSM = load('lua/tetris/scr_social.lua')
local VBM = load('lua/tetris/view_board.lua')
local VPM = load('lua/tetris/view_preview.lua')
local VSM = load('lua/tetris/view_skill.lua')
local VFXM = load('lua/tetris/view_fx.lua')
local VHM = load('lua/tetris/view_hud.lua')

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then pass = pass + 1
  else fail = fail + 1; print('FAIL  ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or '')) end
end
local function near(a, b, eps) return math.abs((a or 0) - (b or 0)) <= (eps or 0.01) end
local function textOf(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i].text end end
  return nil
end
local function nodeByKey(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i] end end
  return nil
end
local function byPrefix(nodes, pre)
  local out = {}
  for i = 1, #nodes do
    if tostring(nodes[i].key):sub(1, #pre) == pre then out[#out + 1] = nodes[i] end
  end
  return out
end
local function countRole(nodes, role)
  local n = 0
  for i = 1, #nodes do if nodes[i].role == role then n = n + 1 end end
  return n
end
local function keysOf(nodes)
  local t = {}
  for i = 1, #nodes do t[#t + 1] = tostring(nodes[i].key) end
  table.sort(t)
  return t
end
local function keysEqual(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end
local function hitMap(hits)
  local m = {}
  for i = 1, #hits do m[hits[i].id] = hits[i] end
  return m
end
local function hitNode(nodes, hitId)
  for i = 1, #nodes do
    local n = nodes[i]
    if n.tpl == 'hit' and n.hitId == hitId then return n end
  end
  return nil
end
local function overlapsRect(ax, ay, aw, ah, bx, by, bw, bh)
  local ox = math.min(ax + aw / 2, bx + bw / 2) - math.max(ax - aw / 2, bx - bw / 2)
  local oy = math.min(ay + ah / 2, by + bh / 2) - math.max(ay - ah / 2, by - bh / 2)
  if ox <= 1e-6 or oy <= 1e-6 then return 0 end
  return ox * oy
end
-- 某格当前显示的颜色（走「同色最大矩形合并块」：命中即返回该块颜色）
local function blockAt(nodes, br, col, row)
  local cx = br.left + (col - 0.5) * br.pitch
  local cy = br.top - (row - 0.5) * br.pitch
  for i = 1, #nodes do
    local n = nodes[i]
    if n.role == 'block' and n.layout == ('block' .. br.board) then
      if math.abs(cx - n.pos[1]) <= n.size[1] / 2 + 1e-6 and math.abs(cy - n.pos[2]) <= n.size[2] / 2 + 1e-6 then
        return n.color, n
      end
    end
  end
  return nil, nil
end
local function gridCount(nodes, board)
  local n = 0
  for i = 1, #nodes do
    local k = tostring(nodes[i].key)
    if k:find('^arenaGrid[VH]' .. board .. '_') then n = n + 1 end
  end
  return n
end

-- ===== 共享实例 =====

local KITI = VKIT.new { layers = LAY }
local VIEW_MODS = { board = VBM, preview = VPM, skill = VSM, fx = VFXM, hud = VHM }
local A = VA.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY, social = VS,
  board = VBM, preview = VPM, skill = VSM, fx = VFXM, hud = VHM }
local A2 = VA.new { config = CFG, layers = LAY, copy = CFG.COPY,
  board = VBM, preview = VPM, fx = VFXM, hud = VHM }   -- 无 kit / 无 social（skill 模块需 kit ⇒ 退回技能药丸）
local AK = VA.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY,
  board = VBM, preview = VPM, skill = VSM, fx = VFXM, hud = VHM } -- 有 kit 无 social
local NAMES = { [1] = '阿明', [2] = '小红小红小红', [3] = '张三', [4] = '李四', [5] = '王五', [6] = '赵六', [7] = '钱七', [8] = '孙八' }

local function emptyCells(cols, rows)
  local c = {}
  for r = 1, rows do c[r] = {}; for x = 1, cols do c[r][x] = 0 end end
  return c
end

-- 构造与 arena 快照同构的测试快照（前半队1/后半队2，每 2 人 1 组，奇数尾单人全控，合作全队1 + AI）
local function makeSnap(o)
  o = o or {}
  local mode = o.mode or 0
  local players = o.players or { 1, 2 }
  local cols1, cols2 = o.cols1, o.cols2
  local groups = {}
  local function add(team, board, list)
    local i, ci = 1, 1
    while i <= #list do
      local ps = {}
      if i + 1 <= #list then ps = { list[i], list[i + 1] } else ps = { list[i] } end
      local role = (#ps == 2) and 'double' or 'single'
      local tag = (#ps == 2) and ('P' .. ps[1] .. ps[2]) or ('P' .. ps[1])
      groups[#groups + 1] = {
        id = #groups + 1, tag = tag, team = team, board = board, colorIdx = ci, role = role,
        players = ps, actionPlayer = ps[1], rotationPlayer = ps[#ps], isAI = false,
        state = 'active', active = true, offline = false, fullControl = (role == 'single'),
        takeover = false, waitingSpawn = false, topout = false,
        piece = { name = 'T', n = 3, rot = 0, x = 3, y = 3, color = CFG.COL_PURPLE,
          cells = { { col = 3, row = 3 }, { col = 4, row = 3 }, { col = 5, row = 3 }, { col = 4, row = 2 } } },
        score = 100, lines = 2, level = 1, combo = 0, b2b = 0,
        charge = 20, chargeMax = 40, cd = 0, skillLeft = 0, skillDuration = 10, skillState = 'charging',
      }
      ci = ci + 1; i = i + 2
    end
  end
  local g1, g2 = 0, 0
  if mode == 0 then
    add(1, 1, players)
    groups[#groups + 1] = {
      id = #groups + 1, tag = 'AI', team = 2, board = 2, colorIdx = 1, role = 'single',
      players = {}, actionPlayer = nil, rotationPlayer = nil, isAI = true, state = 'active',
      active = true, offline = false, fullControl = true, score = 40, lines = 1, level = 1,
      charge = 0, chargeMax = 40, cd = 0, skillLeft = 0, skillDuration = 10, skillState = 'charging',
    }
    g1 = #groups - 1
    cols1 = cols1 or (10 + 2 * math.max(0, g1 - 1))
    cols2 = cols2 or 10
  else
    local half = #players // 2
    local t1, t2 = {}, {}
    for i = 1, #players do if i <= half then t1[#t1 + 1] = players[i] else t2[#t2 + 1] = players[i] end end
    add(1, 1, t1)
    g1 = #groups
    add(2, 2, t2)
    g2 = #groups - g1
    cols1 = cols1 or (10 + 2 * math.max(0, g1 - 1))
    cols2 = cols2 or (10 + 2 * math.max(0, g2 - 1))
  end
  local b1, b2 = emptyCells(cols1, 20), emptyCells(cols2, 20)
  if o.noCells ~= true then
    b1[20][3] = CFG.COL_CYAN
    b1[19][3] = CFG.COL_CYAN
    b2[20][4] = CFG.COL_YELLOW
  end
  local snap = {
    version = 7, seq = 12, matchId = o.id or 1, round = o.round or 2, mode = mode,
    stage = o.stage or 'RUN', host = players[1], players = players, names = NAMES,
    clock = o.clock or { left = 95, limit = 180 },
    boards = {
      [1] = { index = 1, team = 1, kind = (mode == 0 and 'players' or 'team'), cols = cols1, rows = 20, cells = b1, over = false },
      [2] = { index = 2, team = 2, kind = (mode == 0 and 'ai' or 'team'), cols = cols2, rows = 20, cells = b2, over = false },
    },
    groups = groups,
    teams = { [1] = { score = 100, lines = 2 }, [2] = { score = 40, lines = 1 } },
  }
  if o.withResult then
    snap.result = { winner = 1, reason = 'topout', at = 95, board = 2 }
    snap.stage = 'SETTLE'
  end
  return snap
end

local function makeMatch(o)
  o = o or {}
  return { id = o.id or 1, round = o.round or 2, mode = o.mode or 0, host = (o.players or { 1, 2 })[1],
    players = o.players or { 1, 2 }, names = NAMES, left = 0, stage = o.stage or 'RUN' }
end

local function findGroupByPlayer(snap, pid)
  for _, g in ipairs(snap.groups) do
    for _, p in ipairs(g.players or {}) do if p == pid then return g end end
  end
  return nil
end

-- =========================================================================
-- ① 模型归一 / 职责 / pad 裁剪
-- =========================================================================
do
  local snap = makeSnap { mode = 1, players = { 1, 2 } }
  local match = makeMatch { mode = 1, players = { 1, 2 } }
  local m1 = A.model(match, snap, { selfId = 1 })
  ok(#m1.groups == 2, '①-1 1v1 两组（每队单组）', #m1.groups)
  ok(m1.spectator == false and m1.myBoard == 1 and m1.myRole == 'single', '①-2 1v1 P1=队1盘1单人', m1.myBoard .. '/' .. tostring(m1.myRole))
  ok(#m1.padActions == 7, '①-3 1v1 单人全控 7 键', #m1.padActions)
  ok(m1.boards[1].cols == 10 and m1.boards[2].cols == 10, '①-4 1v1 两盘 10 列', m1.boards[1].cols .. '/' .. m1.boards[2].cols)
  local m2 = A.model(match, snap, { selfId = 2 })
  ok(m2.myBoard == 2 and m2.myGroupId == 2, '①-5 1v1 P2=队2盘2', tostring(m2.myBoard) .. '/' .. tostring(m2.myGroupId))
  ok(m2.myRole == 'single' and #m2.padActions == 7, '①-6 1v1 P2 也 7 键')
  local s22 = makeSnap { mode = 1, players = { 1, 2, 3, 4 } }
  local mt22 = makeMatch { mode = 1, players = { 1, 2, 3, 4 } }
  local ma = A.model(mt22, s22, { selfId = 1 })
  local mr = A.model(mt22, s22, { selfId = 2 })
  ok(ma.myRole == 'actor' and #ma.padActions == 4 and ma.padActions[4] == 'hard', '①-7 2v2 行动手 4 键（左/右/加速/直落）', table.concat(ma.padActions, ','))
  ok(mr.myRole == 'rotator' and #mr.padActions == 3 and mr.padActions[1] == 'rot' and mr.padActions[3] == 'skill', '①-8 2v2 旋转手 3 键（旋转/存取/技能）', table.concat(mr.padActions, ','))
  ok(ma.boards[1].cols == 10 and ma.boards[2].cols == 10, '①-9 2v2 每盘 10 列')
  local s33 = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local mt33 = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  ok(#s33.groups == 4 and s33.boards[1].cols == 12 and s33.boards[2].cols == 12, '①-10 3v3 方案 A：4 组/两盘各 12 列', #s33.groups .. '/' .. s33.boards[1].cols)
  local m33_3 = A.model(mt33, s33, { selfId = 3 })
  ok(m33_3.myRole == 'single' and m33_3.myGroupId == 2 and #m33_3.padActions == 7 and m33_3.myBoard == 1, '①-11 3v3 队1 单人尾组=全控 7 键', tostring(m33_3.myGroupId) .. '/' .. #m33_3.padActions)
  local m33_5 = A.model(mt33, s33, { selfId = 5 })
  ok(m33_5.myRole == 'rotator' and m33_5.myGroupId == 3 and m33_5.myBoard == 2 and #m33_5.padActions == 3, '①-12 3v3 队2 双人组旋转手=盘2 3 键', tostring(m33_5.myGroupId) .. '/' .. tostring(m33_5.myBoard))
  local s44 = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }
  local mt44 = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }
  ok(#s44.groups == 4 and s44.groups[2].colorIdx == 2 and s44.groups[2].players[1] == 3, '①-13 4v4 队内两组 colorIdx 1/2', tostring(s44.groups[2].colorIdx))
  local m44 = A.model(mt44, s44, { selfId = 7 })
  ok(m44.myRole == 'actor' and m44.myGroupId == 4 and m44.myBoard == 2, '①-14 4v4 队2 第2组行动手', tostring(m44.myGroupId) .. '/' .. tostring(m44.myBoard))
  ok(m44.boards[1].cols == 12 and m44.boards[2].cols == 12, '①-15 4v4 每盘 12 列')
  local sc2 = makeSnap { mode = 0, players = { 1, 2 } }
  local mc2 = makeMatch { mode = 0, players = { 1, 2 } }
  local c_act = A.model(mc2, sc2, { selfId = 1 })
  local c_rot = A.model(mc2, sc2, { selfId = 2 })
  ok(c_act.myRole == 'actor' and #c_act.padActions == 4 and c_rot.myRole == 'rotator' and #c_rot.padActions == 3, '①-16 合作 2 人常态分工 4/3 键')
  ok(#sc2.groups == 2 and sc2.groups[2].isAI == true and sc2.boards[2].kind == 'ai', '①-17 合作 board2=AI 组')
  ok(c_act.myBoard == 1 and c_act.boards[1].cols == 10 and c_act.boards[2].cols == 10, '①-18 合作 2 人 10+10 列')
  local sc3 = makeSnap { mode = 0, players = { 1, 2, 3 } }
  local mc3 = makeMatch { mode = 0, players = { 1, 2, 3 } }
  local c3 = A.model(mc3, sc3, { selfId = 3 })
  ok(c3.myRole == 'single' and #c3.padActions == 7 and c3.boards[1].cols == 12, '①-19 合作 3 人尾组单人全控 7 键 + 12 列', tostring(c3.myRole) .. '/' .. c3.boards[1].cols)
  local c3r = A.model(mc3, sc3, { selfId = 2 })
  ok(c3r.myRole == 'rotator' and #c3r.padActions == 3, '①-20 合作 3 人双人组旋转手 3 键')
  local sc8 = makeSnap { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }
  local mc8 = makeMatch { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }
  local c8 = A.model(mc8, sc8, { selfId = 2 })
  ok(#c8.groups == 5 and c8.boards[1].cols == 16 and c8.boards[2].cols == 10, '①-21 合作 8 人：4 组+AI，16+10 列', #c8.groups .. '/' .. c8.boards[1].cols .. '+' .. c8.boards[2].cols)
  ok(c8.groups[4].players[1] == 7 and c8.groups[4].players[2] == 8 and c8.groups[4].colorIdx == 4, '①-22 合作 8 人第 4 组 P78 colorIdx=4')
  local s_skill = makeSnap { mode = 0, players = { 1, 2 } }
  local g_rot = findGroupByPlayer(s_skill, 2)
  g_rot.fullControl = true; g_rot.skillState = 'take'; g_rot.skillLeft = 8
  local mskill = A.model(mc2, s_skill, { selfId = 2 })
  ok(#mskill.padActions == 7, '①-23 技能释放期旋转手全控 7 键', #mskill.padActions)
  local s_take = makeSnap { mode = 1, players = { 1, 2, 3, 4 } }
  local g2 = findGroupByPlayer(s_take, 2)
  g2.takeover = true; g2.fullControl = true
  local mtake = A.model(mt22, s_take, { selfId = 2 })
  ok(#mtake.padActions == 7, '①-24 队友掉线接管全控 7 键', #mtake.padActions)
  local s_off = makeSnap { mode = 1, players = { 1, 2, 3, 4 } }
  local goff = findGroupByPlayer(s_off, 1)
  goff.offline = true; goff.state = 'offline'; goff.skillState = 'offline'
  local moff = A.model(mt22, s_off, { selfId = 1 })
  ok(moff.myGroup.skillState == 'offline', '①-25 离线组 skillState=offline')
  local msp = A.model(mt33, s33, { selfId = 8, spectator = true })
  ok(msp.spectator == true and #msp.padActions == 0 and msp.canMark == false, '①-26 观战者无 pad 无标记权', #msp.padActions)
  local msp2 = A.model(mt33, s33, { selfId = 8 })
  ok(msp2.spectator == true, '①-27 不在 players 内自动判观战')
  local sset = makeSnap { mode = 1, players = { 1, 2 }, withResult = true }
  local mset = A.model(makeMatch { mode = 1, players = { 1, 2 }, stage = 'SETTLE' }, sset, { selfId = 1 })
  ok(#mset.padActions == 0 and mset.canMark == false and mset.over == true, '①-28 SETTLE：无 pad 无标记', #mset.padActions)
  local mder = A.model(makeMatch { mode = 0, players = { 1, 2, 3 } }, nil, { selfId = 3 })
  ok(#mder.groups == 3 and mder.groups[3].isAI and mder.boards[1].cols == 12 and mder.myRole == 'single', '①-29 缺快照：按 v14 座次推导合作 3 人', #mder.groups .. '/' .. mder.boards[1].cols)
  local mder2 = A.model(makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }, nil, { selfId = 5 })
  ok(#mder2.groups == 4 and mder2.boards[1].cols == 12 and mder2.myBoard == 2, '①-30 缺快照：推导 3v3 方案 A', #mder2.groups .. '/' .. mder2.boards[1].cols)
  local s_noname = makeSnap { mode = 1, players = { 1, 2 } }
  s_noname.names = {}
  local mt_nn = makeMatch { mode = 1, players = { 1, 2 } }; mt_nn.names = {}
  local mnn = A.model(mt_nn, s_noname, { selfId = 1 })
  local nn = A.nodes(mnn, { canvas = { 1600, 900 } })
  ok(textOf(nn, 'arenaCard1Names') == '◎P1', '①-31 无昵称回落 P 号', textOf(nn, 'arenaCard1Names'))
  local s_flat = makeSnap { mode = 1, players = { 1, 2 }, noCells = true }
  local flat = {}; local flat2 = {}
  for i = 1, 200 do flat[i] = 0; flat2[i] = 0 end
  flat[200] = 1; flat[199] = 'T'
  s_flat.boards[1].cells = flat; s_flat.boards[2].cells = flat2
  local mflat = A.model(makeMatch { mode = 1, players = { 1, 2 } }, s_flat, { selfId = 1 })
  ok(mflat.boards[1].cells[20][10] == CFG.COL_CYAN and mflat.boards[1].cells[20][9] == CFG.COL_PURPLE, '①-32 cells 扁平/字母色兼容', tostring(mflat.boards[1].cells[20][10]))
  -- 回厅投票字段归一（room.S.match().back / snap.back）
  local mb1 = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  mb1.back = { count = 2, need = 4, mine = false, remaining = 2, passed = false }
  local bm1 = A.model(mb1, s33, { selfId = 1 })
  ok(bm1.back.active == true and bm1.back.count == 2 and bm1.back.need == 4 and bm1.back.mine == false and bm1.back.remaining == 2, '①-33 match.back 归一', bm1.back.count .. '/' .. bm1.back.need)
  local mb2 = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  mb2.back = { count = 2, need = 4, mine = true }
  local bm2 = A.model(mb2, s33, { selfId = 1 })
  ok(bm2.back.mine == true, '①-34 back.mine 归一')
  local mb3 = makeMatch { mode = 1, players = { 1, 2 } }
  local bm3 = A.model(mb3, snap, { selfId = 1 })
  ok(bm3.back.active == false and bm3.back.need == 2, '①-35 无 back 字段：inactive + need=floor(n/2)+1', bm3.back.need)
end

-- =========================================================================
-- ② 版面几何（1600×900 / 1280×720 / 2013×899 / 2560×1080）
-- =========================================================================
do
  local snap = makeSnap { mode = 1, players = { 1, 2 } }
  local match = makeMatch { mode = 1, players = { 1, 2 } }
  local m = A.model(match, snap, { selfId = 1 })
  local lay = A.layout(m, { canvas = { 1600, 900 } })
  ok(near(lay.k, 1.25), '②-1 1600×900 ⇒ k=1.25', lay.k)
  local b1, b2 = lay.boardRects[1], lay.boardRects[2]
  ok(near(b1.width, 300) and near(b1.height, 600) and near(b1.cx, -175) and near(b2.cx, 175), '②-2 10 列双盘：300×600，cx ±175', b1.cx .. ',' .. b2.cx)
  ok(near(b1.left, -325) and near(b2.right, 325), '②-3 盘左右沿 ±325（内沿 ±25，中缝 50）', b1.left .. '/' .. b2.right)
  ok(near(b1.top, 315) and near(b1.bottom, -285) and near(b1.cy, 15), '②-4 盘 y∈[-285,315]（20 行×30）', b1.top .. '/' .. b1.bottom)
  ok(near(lay.panelX, 392 * 1.25) and near(lay.panelW, 240 * 1.25), '②-5 侧栏 x=±490/w=300', lay.panelX .. '/' .. lay.panelW)
  local s16 = makeSnap { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }
  local m16 = A.model(makeMatch { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }, s16, { selfId = 2 })
  local l16 = A.layout(m16, { canvas = { 1600, 900 } })
  ok(near(l16.boardRects[1].width, 480) and near(l16.boardRects[2].width, 300), '②-6 合作 8 人：盘1 16 列=480，盘2 AI=300', l16.boardRects[1].width .. '/' .. l16.boardRects[2].width)
  ok(near(l16.boardRects[1].cx, -175) and near(l16.boardRects[2].cx, 265), '②-7 16+10 居中排列 cx -175/+265', l16.boardRects[1].cx .. '/' .. l16.boardRects[2].cx)
  ok(near(l16.panelW, 300) and near(l16.panelX, 464 * 1.25), '②-8 16 列时侧栏仍可放（x=580,w=300）', l16.panelX .. '/' .. l16.panelW)
  local s12 = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local m12 = A.model(makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }, s12, { selfId = 1 })
  local l12 = A.layout(m12, { canvas = { 1600, 900 } })
  ok(near(l12.boardRects[1].width, 360) and near(l12.boardRects[1].cx, -205) and near(l12.boardRects[2].cx, 205), '②-9 12+12：360 宽，cx ±205', l12.boardRects[1].cx)
  local lm = A.layout(m, { canvas = { 1280, 720 } })
  ok(near(lm.k, 1) and near(lm.boardRects[1].width, 240), '②-10 1280×720 ⇒ k=1，盘宽 240', lm.k)
  local lw = A.layout(m, { canvas = { 2013, 899 } })
  ok(near(lw.k, 899 / 720, 1e-6), '②-11 2013×899 ⇒ k=899/720≈1.249', lw.k)
  -- 网格线几何（v691 复用单人格缝）：只铺在格缝里（宽=pitch-cell=2.5），长=格带（rows*pitch-gap /
  -- cols*pitch-gap）——不压任何方块格（方块格 = cell 尺寸，与单机 view_board 同格心/同尺寸）。
  local n0 = A.nodes(m, { canvas = { 1600, 900 } })
  local gv1 = nodeByKey(n0, 'arenaGridV1_1')
  local gh1 = nodeByKey(n0, 'arenaGridH1_1')
  ok(gv1 and near(gv1.pos[1], -325 + 30) and near(gv1.size[1], 2.5) and near(gv1.size[2], 20 * 30 - 2.5) and near(gv1.pos[2], 15), '②-12 竖网格线 x=left+pitch / 宽=格缝 2.5 / 高=格带 597.5', gv1 and (gv1.pos[1] .. ',' .. gv1.pos[2]))
  ok(gh1 and near(gh1.pos[2], 315 - 30) and near(gh1.size[2], 2.5) and near(gh1.size[1], 10 * 30 - 2.5) and near(gh1.pos[1], -175), '②-13 横网格线 y=top-pitch / 宽=格带 297.5', gh1 and (gh1.pos[2] .. ',' .. gh1.pos[1]))
  ok(gridCount(n0, 1) == 9 + 19 and gridCount(n0, 2) == 9 + 19, '②-14 10 列盘网格线 9+19=28 条/盘', gridCount(n0, 1))
  local l16n = A.nodes(m16, { canvas = { 1600, 900 } })
  ok(gridCount(l16n, 1) == 15 + 19 and gridCount(l16n, 2) == 9 + 19, '②-15 16 列盘 34 条 / AI 10 列盘 28 条', gridCount(l16n, 1) .. '/' .. gridCount(l16n, 2))
  -- 元素垂直分区：盘顶 315 / 队标 337.5 / 顶栏命中 365..435 / toast 在盘底之下
  local team = nodeByKey(n0, 'arenaTeam1T')
  ok(team.pos[2] > 315 and team.pos[2] + team.size[2] / 2 < 365, '②-16 队标夹在盘顶与顶栏命中之间', team.pos[2])
  local _, hits = A.nodes(m, { canvas = { 1600, 900 } })
  local minW, minH = 96 * 1.25, 56 * 1.25
  local sizeBad, boundBad = 0, 0
  for i = 1, #hits do
    local h = hits[i]
    if h.role ~= 'markCol' and (h.w + 0.01 < minW or h.h + 0.01 < minH) then sizeBad = sizeBad + 1 end
    if h.x - h.w / 2 < -800 - 0.5 or h.x + h.w / 2 > 800 + 0.5 or h.y - h.h / 2 < -450 - 0.5 or h.y + h.h / 2 > 450 + 0.5 then boundBad = boundBad + 1 end
  end
  ok(sizeBad == 0 and boundBad == 0, '②-17 热区尺寸/边界（markCol 例外）', sizeBad .. '/' .. boundBad)
  local canvases = { { 1600, 900, 'pc' }, { 1280, 720, 'mobile' }, { 2013, 899, 'pc' }, { 2560, 1080, 'pc' }, { 1280, 960, 'mobile' } }
  local scenarios = {
    { name = 'coop2', mode = 0, players = { 1, 2 }, selfId = 2 },
    { name = 'coop8', mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 2 },
    { name = 'coop3', mode = 0, players = { 1, 2, 3 }, selfId = 3 },
    { name = 'pvp1v1', mode = 1, players = { 1, 2 }, selfId = 2 },
    { name = 'pvp2v2', mode = 1, players = { 1, 2, 3, 4 }, selfId = 4 },
    { name = 'pvp3v3', mode = 1, players = { 1, 2, 3, 4, 5, 6 }, selfId = 5 },
    { name = 'pvp4v4', mode = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 7 },
    { name = 'spec33', mode = 1, players = { 1, 2, 3, 4, 5, 6 }, spectator = true },
    { name = 'specCoop8', mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, spectator = true },
  }
  local lintBad, nodeMax10, nodeMax16 = 0, 0, 0
  for _, sc in ipairs(scenarios) do
    local s = makeSnap { mode = sc.mode, players = sc.players }
    local mt = makeMatch { mode = sc.mode, players = sc.players }
    for _, cv in ipairs(canvases) do
      local o = { canvas = { cv[1], cv[2] }, device = cv[3], selfId = sc.selfId, spectator = sc.spectator,
        social = { now = 0, follow = (sc.spectator and 1 or nil), markMode = (sc.name == 'coop8'), aimCol = 5 } }
      local mm = A.model(mt, s, o)
      local nn, hh = A.nodes(mm, o)
      local issues = A.lint(nn, o)
      if #issues > 0 then
        lintBad = lintBad + #issues
        if lintBad < 6 then print('  lint', sc.name, cv[1] .. 'x' .. cv[2], issues[1].code, issues[1].key) end
      end
      if #hh == 0 then lintBad = lintBad + 1 end
      if sc.name == 'coop8' then nodeMax16 = math.max(nodeMax16, #nn) else nodeMax10 = math.max(nodeMax10, #nn) end
      local unmapped = 0
      for i = 1, #hh do if not A.actionOf(hh[i].id) then unmapped = unmapped + 1 end end
      if unmapped > 0 then lintBad = lintBad + unmapped; print('  unmapped hit', sc.name, 'count=' .. unmapped) end
    end
  end
  ok(lintBad == 0, '②-18 9 场景×5 画布：lint 全 0、hit 全可反解', lintBad)
  -- v691：复用单人 view_skill（246 节点）+ view_preview + 逐格方块后节点账上移；空盘固定成本 ~441–456
  ok(nodeMax10 <= 480, '②-19 10/12 列场景（空/半盘 + 社交 + 单人技能区）节点 ≤ 480', nodeMax10)
  ok(nodeMax16 <= 480, '②-20 16 列合作场景（空/半盘 + 社交 + 单人技能区）节点 ≤ 480', nodeMax16)
end

-- =========================================================================
-- ③ 双盘渲染：底色 + 网格 + 合并块 / 活动块叠画 / 队色外框 / 队标 / 倒计时 / 模式 / 回厅投票
-- =========================================================================
do
  local snap = makeSnap { mode = 1, players = { 1, 2 } }
  local match = makeMatch { mode = 1, players = { 1, 2 } }
  local m = A.model(match, snap, { selfId = 1 })
  local nodes = A.nodes(m, { canvas = { 1600, 900 } })
  local br1 = A.layout(m, { canvas = { 1600, 900 } }).boardRects[1]
  local br2 = A.layout(m, { canvas = { 1600, 900 } }).boardRects[2]
  -- 盘底=不透明空色（COL_EMPTY）；空格不再建节点
  local plate = nodeByKey(nodes, 'arenaPlate1')
  local pr, pg, pb, pa = 0, 0, 0, 0
  do
    local v = plate.color
    if v < 0 then v = v + 4294967296 end
    pa = v // 16777216 % 256
  end
  ok(plate.color == CFG.COL_EMPTY and pa == 255, '③-1 盘底=不透明 COL_EMPTY（alpha=255，全屏有不透明背景）', plate.color)
  ok(nodeByKey(nodes, 'arenaBg').size[1] == 1600 and nodeByKey(nodes, 'arenaBg').size[2] == 900, '③-1b 全屏不透明背景节点 arenaBg=1600×900')
  local bgc = nodeByKey(nodes, 'arenaBg').color
  local bga = 0
  do local v = bgc; if v < 0 then v = v + 4294967296 end; bga = v // 16777216 % 256 end
  ok(bga == 255, '③-1c 背景 alpha=255', bga)
  ok(blockAt(nodes, br1, 1, 1) == nil, '③-2 空格无块节点（走整盘底色+网格）')
  -- 实格（v691 逐格）：盘1 c3 r19/r20 同色相邻 ⇒ 仍是两格（各自 27.5×27.5，中心 -250,-270 / -250,-240）
  local bcol, bnode = blockAt(nodes, br1, 3, 20)
  ok(bcol == CFG.COL_CYAN, '③-3 锁定格显示快照 ARGB', bcol)
  ok(bnode and near(bnode.pos[1], -250) and near(bnode.pos[2], -270) and near(bnode.size[1], 27.5) and near(bnode.size[2], 27.5), '③-4 逐格方块：r20 c3 单格 27.5×27.5 中心 -250,-270（与单机同尺寸，不合并）', bnode and (bnode.pos[1] .. ',' .. bnode.pos[2] .. ' ' .. bnode.size[1] .. 'x' .. bnode.size[2]))
  ok(bnode and bnode.key == 'arenaB1b20_3' and nodeByKey(nodes, 'arenaB1b19_3') ~= nil, '③-5 逐格键 arenaB1b20_3 / arenaB1b19_3 各一格', bnode and bnode.key)
  ok(blockAt(nodes, br1, 3, 19) == CFG.COL_CYAN, '③-6 相邻同色第二格独立显示')
  ok(blockAt(nodes, br2, 4, 20) == CFG.COL_YELLOW, '③-7 盘2 锁定格颜色', blockAt(nodes, br2, 4, 20))
  -- 活动块 piece.cells 叠画（逐格）：P1 的 T 块（r2 c4 + r3 c3/c4/c5）紫，四格各自 27.5×27.5
  ok(blockAt(nodes, br1, 3, 3) == CFG.COL_PURPLE and blockAt(nodes, br1, 4, 2) == CFG.COL_PURPLE, '③-8 活动块绝对格叠画为 piece.color', tostring(blockAt(nodes, br1, 3, 3)))
  local pb = nodeByKey(nodes, 'arenaB1b2_4')
  local pb3 = nodeByKey(nodes, 'arenaB1b3_4')
  ok(pb and pb.color == CFG.COL_PURPLE and near(pb.size[1], 27.5) and near(pb.size[2], 27.5)
    and pb3 and pb3.color == CFG.COL_PURPLE and near(pb3.size[1], 27.5) and near(pb3.size[2], 27.5),
    '③-9 T 块竖臂 c4 r2/r3 各一格紫色单格', pb and (pb.pos[1] .. ',' .. pb.pos[2]))
  local p35 = nodeByKey(nodes, 'arenaB1b3_3')
  ok(p35 and p35.color == CFG.COL_PURPLE and near(p35.size[1], 27.5) and near(p35.size[2], 27.5), '③-10 T 块左臂 c3 r3 单格')
  -- 队色外框：team1=红、team2=蓝
  ok(nodeByKey(nodes, 'arenaFrame1L').color == CFG.COL_RED, '③-11 对抗 board1 外框红（队1）')
  ok(nodeByKey(nodes, 'arenaFrame2L').color == CFG.COL_BLUE, '③-12 对抗 board2 外框蓝（队2）')
  local sc = makeSnap { mode = 0, players = { 1, 2 } }
  local ncoop = A.nodes(A.model(makeMatch { mode = 0, players = { 1, 2 } }, sc, { selfId = 1 }), { canvas = { 1600, 900 } })
  local coopFrame = (CFG.MODE_THEME and CFG.MODE_THEME.coop and CFG.MODE_THEME.coop.frame) or CFG.COL_BLUE
  ok(nodeByKey(ncoop, 'arenaFrame1L').color == coopFrame and nodeByKey(ncoop, 'arenaFrame2L').color == CFG.COL_GRAY, '③-13 合作外框：盘1 主题色 / 盘2 AI 灰')
  -- 队标 + 分数 + 「你」
  ok(textOf(nodes, 'arenaTeam1T') == '红队 · 100 分（你）', '③-14 队标=队名·分数（你）', textOf(nodes, 'arenaTeam1T'))
  ok(textOf(nodes, 'arenaTeam2T') == '蓝队 · 40 分', '③-15 对方队标无（你）', textOf(nodes, 'arenaTeam2T'))
  local ncoop2 = A.nodes(A.model(makeMatch { mode = 0, players = { 1, 2 } }, sc, { selfId = 1, spectator = true }), { canvas = { 1600, 900 } })
  ok(textOf(ncoop2, 'arenaTeam1T') == '合作方 · 100 分' and textOf(ncoop2, 'arenaTeam2T') == 'AI 对手 · 40 分', '③-16 合作队标=合作方/AI 对手（观战无你）', textOf(ncoop2, 'arenaTeam1T'))
  -- 倒计时与模式
  ok(textOf(nodes, 'arenaTimerT') == '1:35', '③-17 倒计时 95s = 1:35', textOf(nodes, 'arenaTimerT'))
  local s2 = makeSnap { mode = 1, players = { 1, 2 }, clock = { left = 55.4, limit = 180 } }
  local n2 = A.nodes(A.model(makeMatch { mode = 1, players = { 1, 2 } }, s2, { selfId = 1 }), { canvas = { 1600, 900 } })
  ok(textOf(n2, 'arenaTimerT') == '0:55', '③-18 小数倒计时取整 55.4→0:55（floor）', textOf(n2, 'arenaTimerT'))
  ok(textOf(nodes, 'arenaModeT') == '对抗 · 第 2 轮', '③-19 对抗模式标题', textOf(nodes, 'arenaModeT'))
  ok(textOf(ncoop, 'arenaModeT') == '合作 vs AI · 第 2 轮', '③-20 合作模式标题', textOf(ncoop, 'arenaModeT'))
  local nspec = A.nodes(A.model(makeMatch { mode = 1, players = { 1, 2 } }, snap, { selfId = 9, spectator = true }), { canvas = { 1600, 900 } })
  ok(textOf(nspec, 'arenaModeT') == '观战中 · 对抗 · 第 2 轮', '③-21 观战模式前缀', textOf(nspec, 'arenaModeT'))
  -- 回厅/退出观战按钮 + 回厅投票进度
  ok(textOf(nodes, 'arenaLeaveT') == '请求回大厅', '③-22 参与者按钮=请求回大厅', textOf(nodes, 'arenaLeaveT'))
  ok(textOf(nspec, 'arenaLeaveT') == '退出观战', '③-23 观战按钮=退出观战', textOf(nspec, 'arenaLeaveT'))
  local _, ph = A.nodes(m, { canvas = { 1600, 900 } })
  local hm = hitMap(ph)
  ok(hm['arena.leave'] ~= nil and hm['arena.exitSpectate'] == nil, '③-24 参与者热区=arena.leave（无 exitSpectate）')
  local _, sh = A.nodes(A.model(makeMatch { mode = 1, players = { 1, 2 } }, snap, { selfId = 9, spectator = true }), { canvas = { 1600, 900 } })
  local hsm = hitMap(sh)
  ok(hsm['arena.exitSpectate'] ~= nil and hsm['arena.leave'] == nil, '③-25 观战热区=arena.exitSpectate')
  -- 回厅投票进行中：按钮显示票数进度 + 我的票态（room 51）
  local mvb = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  mvb.back = { count = 2, need = 4, mine = false, remaining = 2 }
  local nvb = A.nodes(A.model(mvb, makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }, { selfId = 1 }), { canvas = { 1600, 900 } })
  ok(textOf(nvb, 'arenaLeaveT') == '回大厅投票 2/4', '③-26 回厅投票进度（未投）=回大厅投票 2/4', textOf(nvb, 'arenaLeaveT'))
  mvb.back = { count = 3, need = 4, mine = true, remaining = 1 }
  local nvb2 = A.nodes(A.model(mvb, makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }, { selfId = 1 }), { canvas = { 1600, 900 } })
  ok(textOf(nvb2, 'arenaLeaveT') == '已同意回厅 3/4 · 取消', '③-27 已投=已同意回厅 3/4 · 取消', textOf(nvb2, 'arenaLeaveT'))
  local mspb = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  mspb.back = { count = 2, need = 4, mine = false }
  local nspb = A.nodes(A.model(mspb, makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }, { selfId = 9, spectator = true }), { canvas = { 1600, 900 } })
  ok(textOf(nspb, 'arenaLeaveT') == '退出观战', '③-28 观战者按钮不变成投票（仍=退出观战）', textOf(nspb, 'arenaLeaveT'))
  -- 空盘/全空 cells 不崩
  local sempty = makeSnap { mode = 1, players = { 1, 2 }, noCells = true }
  for _, g in ipairs(sempty.groups) do g.piece = nil end
  local mempty = A.model(makeMatch { mode = 1, players = { 1, 2 } }, sempty, { selfId = 1 })
  local nempty = A.nodes(mempty, { canvas = { 1600, 900 } })
  local be = A.layout(mempty, { canvas = { 1600, 900 } }).boardRects[1]
  ok(blockAt(nempty, be, 1, 1) == nil and countRole(nempty, 'block') == 0, '③-29 无盘面数据时全空（0 块，不崩）')
  ok(#A.lint(nempty, { canvas = { 1600, 900 } }) == 0, '③-30 空盘 lint 0')
end

-- =========================================================================
-- ④ 分组卡：姓名/技能状态/进度条/AI/关注
-- =========================================================================
do
  local snap = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local match = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local m = A.model(match, snap, { selfId = 1 })
  local nodes = A.nodes(m, { canvas = { 1600, 900 } })
  ok(textOf(nodes, 'arenaCard1Title') == '第1组 · P12', '④-1 组1 标题=第1组·P12', textOf(nodes, 'arenaCard1Title'))
  ok(textOf(nodes, 'arenaCard1Names') == '▲P1 阿明 ★P2 小红小红…', '④-2 组1 姓名行（前行动▲后旋转★，昵称截 4 字）', textOf(nodes, 'arenaCard1Names'))
  ok(textOf(nodes, 'arenaCard2Title') == '第2组 · P3 · 全控', '④-3 单人尾组标题带全控', textOf(nodes, 'arenaCard2Title'))
  ok(textOf(nodes, 'arenaCard2Names') == '◎P3 张三', '④-4 单人组姓名行 ◎', textOf(nodes, 'arenaCard2Names'))
  ok(textOf(nodes, 'arenaCard1Skill') == '充能 20/40', '④-5 技能=充能 20/40', textOf(nodes, 'arenaCard1Skill'))
  local bf, bt = nodeByKey(nodes, 'arenaCard1BarF'), nodeByKey(nodes, 'arenaCard1BarT')
  ok(bf ~= nil and bt ~= nil and near(bf.size[1] / bt.size[1], 0.5, 0.01), '④-6 充能进度条 50%', bf and bf.size[1])
  local function skillOf(mut, pid)
    local s = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
    local g = findGroupByPlayer(s, pid or 1)
    mut(g)
    local nn = A.nodes(A.model(makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }, s, { selfId = 1 }), { canvas = { 1600, 900 } })
    return textOf(nn, 'arenaCard1Skill'), nn, g
  end
  local st, nn = skillOf(function(g) g.charge = 40; g.skillState = 'ready' end)
  ok(st == '可释放', '④-7 ready=可释放', st)
  ok(nodeByKey(nn, 'arenaCard1BarF') and near(nodeByKey(nn, 'arenaCard1BarF').size[1], nodeByKey(nn, 'arenaCard1BarT').size[1], 0.01), '④-8 ready 进度条满格')
  st = skillOf(function(g) g.skillState = 'take'; g.skillLeft = 8; g.skillDuration = 10 end)
  ok(st == '释放中 8 s', '④-9 take=释放中 8 s', st)
  st = skillOf(function(g) g.skillState = 'cd'; g.cd = 12 end)
  ok(st == '冷却 12 s', '④-10 cd=冷却 12 s', st)
  st = skillOf(function(g) g.state = 'offline'; g.offline = true; g.skillState = 'offline' end)
  ok(st == '离线', '④-11 offline=离线', st)
  st = skillOf(function(g) g.topout = true end)
  ok(st == '已顶死', '④-12 topout=已顶死', st)
  -- arena 定稿：顶死组 state='offline' + topout=true ⇒ 仍显示「已顶死」
  st = skillOf(function(g) g.topout = true; g.state = 'offline'; g.offline = true; g.skillState = 'offline' end)
  ok(st == '已顶死', '④-12b 顶死组(state=offline+topout)=已顶死（优先于离线）', st)
  st = skillOf(function(g) g.waitingSpawn = true end)
  ok(st == '等待出块', '④-13 waitingSpawn=等待出块', st)
  -- arena 定稿：state='wait' 且 skillState='ready' ⇒ 仍显示可释放（wait 不覆盖 ready）；charging 时显示等待出块
  st = skillOf(function(g) g.state = 'wait'; g.charge = 40; g.skillState = 'ready' end)
  ok(st == '可释放', '④-13b state=wait + ready ⇒ 可释放（等待出块可放技能）', st)
  st = skillOf(function(g) g.state = 'wait'; g.skillState = 'charging' end)
  ok(st == '等待出块', '④-13c state=wait + charging ⇒ 等待出块', st)
  st = skillOf(function(g) g.fullControl = true; g.takeover = true end)
  ok(st == '充能 20/40 · 全控', '④-14 双人组接管/全控追加全控', st)
  st = skillOf(function(g) g.fullControl = true; g.skillState = 'take'; g.skillLeft = 6 end)
  ok(st == '释放中 6 s', '④-15 释放中不再追加全控（语义不重复）', st)
  local s2 = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  findGroupByPlayer(s2, 3).fullControl = true
  local n2 = A.nodes(A.model(makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }, s2, { selfId = 1 }), { canvas = { 1600, 900 } })
  ok(textOf(n2, 'arenaCard2Skill') == '充能 20/40', '④-16 单人组不追加全控', textOf(n2, 'arenaCard2Skill'))
  local sco = makeSnap { mode = 0, players = { 1, 2 } }
  local nco = A.nodes(A.model(makeMatch { mode = 0, players = { 1, 2 } }, sco, { selfId = 1 }), { canvas = { 1600, 900 } })
  ok(textOf(nco, 'arenaCard2Title') == 'AI 对手' and textOf(nco, 'arenaCard2Sub') == '40 分 · 1 行', '④-17 AI 卡标题/分数行', textOf(nco, 'arenaCard2Title') .. '/' .. tostring(textOf(nco, 'arenaCard2Sub')))
  -- 关注：仅观战者、仅非 AI 组；卡片高亮 + 关注徽章 + 盘上活动块外框 + follow hit
  local o = { canvas = { 1600, 900 }, selfId = 9, spectator = true, social = { now = 0, follow = 1 } }
  local ms = A.model(match, snap, o)
  local ns, hs = A.nodes(ms, o)
  ok(ms.follow == 1, '④-18 观战 follow=1', ms.follow)
  ok(textOf(ns, 'arenaCard1FollT') == '关注' and nodeByKey(ns, 'arenaCard1FollB') ~= nil, '④-19 关注卡有「关注」徽章')
  ok(nodeByKey(ns, 'arenaCard2FollT') == nil, '④-20 未关注卡无徽章')
  local hls = hitMap(hs)
  ok(hls['arena.follow.g1'] ~= nil and hls['arena.follow.g2'] ~= nil and hls['arena.follow.g3'] ~= nil and hls['arena.follow.g4'] ~= nil, '④-21 观战 4 张非 AI 组卡都有 follow 热区', #hs)
  ok(hls['arena.follow.g1'].action == 'follow' and hls['arena.follow.g1'].group == 1, '④-22 follow 热区带 group 元数据')
  ok(nodeByKey(ns, 'arenaFollowT') ~= nil and nodeByKey(ns, 'arenaFollowB') ~= nil and nodeByKey(ns, 'arenaFollowL') ~= nil and nodeByKey(ns, 'arenaFollowR') ~= nil, '④-23 关注组活动块外框 4 条')
  local n_noF = A.nodes(A.model(match, snap, { canvas = { 1600, 900 }, selfId = 9, spectator = true, social = { now = 0 } }), { canvas = { 1600, 900 } })
  ok(nodeByKey(ns, 'arenaCard1Bg').color ~= nodeByKey(n_noF, 'arenaCard1Bg').color, '④-24 关注卡底色与未关注不同')
  ok(nodeByKey(n_noF, 'arenaFollowT') == nil, '④-25 未关注无盘上外框')
  local mp = A.model(match, snap, { canvas = { 1600, 900 }, selfId = 1, social = { now = 0, follow = 1 } })
  local np, hp = A.nodes(mp, { canvas = { 1600, 900 } })
  ok(mp.follow == nil, '④-26 参与者 follow 被忽略', tostring(mp.follow))
  local hpm = hitMap(hp)
  local followCount = 0
  for id in pairs(hpm) do if id:find('follow') then followCount = followCount + 1 end end
  ok(followCount == 0 and nodeByKey(np, 'arenaFollowT') == nil and nodeByKey(np, 'arenaCard1FollT') == nil, '④-27 参与者无 follow 热区/外框/徽章', followCount)
  local nco_spec = A.model(makeMatch { mode = 0, players = { 1, 2 } }, sco, { selfId = 9, spectator = true, social = { follow = 2 } })
  ok(nco_spec.follow == nil, '④-28 关注 AI 组被忽略', tostring(nco_spec.follow))
  local s8 = makeSnap { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }
  local n8 = A.nodes(A.model(makeMatch { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }, s8, { selfId = 8 }), { canvas = { 1600, 900 } })
  local cardTitles = 0
  for i = 1, #n8 do if tostring(n8[i].key):find('Title') and tostring(n8[i].key):find('arenaCard') then cardTitles = cardTitles + 1 end end
  ok(cardTitles == 5, '④-29 合作 8 人：4 组卡 + AI 卡 = 5 标题', cardTitles)
  local n4n = nodeByKey(n8, 'arenaCard4Names')
  ok(n4n and n4n.text == '▲P7 钱七 ★P8 孙八' and textOf(n8, 'arenaCard4Title') == '第4组 · P78', '④-30 第 4 组卡内容', n4n and n4n.text)
  -- 关注外框几何：follow 组 piece bbox（c3..5, r2..3）在盘1 上包住
  local fT = nodeByKey(ns, 'arenaFollowT')
  local brf = A.layout(ms, { canvas = { 1600, 900 } }).boardRects[1]
  local bx0 = brf.left + (3 - 0.5) * brf.pitch - brf.cell / 2
  local bx1 = brf.left + (5 - 0.5) * brf.pitch + brf.cell / 2
  ok(fT and near(fT.pos[1], (bx0 + bx1) / 2) and near(fT.size[1], (bx1 - bx0) + 2 * 3.0 * 1.25, 0.1), '④-31 关注外框贴活动块包围盒', fT and fT.pos[1])
end

-- =========================================================================
-- ⑤ 热区词表 / 职责裁剪 / 观战 / 三态 / 覆盖
-- =========================================================================
do
  local snap = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local match = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local function hitsFor(selfId, o)
    o = o or {}
    o.canvas = o.canvas or { 1600, 900 }
    o.selfId = selfId
    local m = A.model(match, snap, o)
    local n, h = A.nodes(m, o)
    return m, n, hitMap(h), h
  end
  local mact, nact, hact = hitsFor(1)
  ok(hact['arena.left'] and hact['arena.right'] and hact['arena.soft'] and hact['arena.hard'], '⑤-1 行动手有左/右/加速/直落')
  ok(not hact['arena.rot'] and not hact['arena.hold'] and not hact['arena.skill'], '⑤-2 行动手无旋转/存取/技能')
  ok(hact['arena.mark'] ~= nil, '⑤-3 行动手有标记按钮')
  local markCols = 0
  for id in pairs(hact) do if id:find('^arena%.mark%.c%d+$') then markCols = markCols + 1 end end
  ok(markCols == 12, '⑤-4 参与者自己的盘 12 列热区（3v3 盘1）', markCols)
  local mrot, nrot, hrot = hitsFor(2)
  ok(hrot['arena.rot'] and hrot['arena.hold'] and hrot['arena.skill'], '⑤-5 旋转手有旋转/存取/技能')
  ok(not hrot['arena.left'] and not hrot['arena.right'] and not hrot['arena.soft'] and not hrot['arena.hard'], '⑤-6 旋转手无移动键')
  ok(hrot['arena.mark'] ~= nil and hrot['arena.leave'] ~= nil, '⑤-7 旋转手也有标记与回厅')
  local msing, nsing, hsing = hitsFor(3)
  ok(hsing['arena.left'] and hsing['arena.rot'] and hsing['arena.hard'] and hsing['arena.skill'], '⑤-8 单人尾组 7 键')
  ok(hsing['arena.leave'] ~= nil and not hsing['arena.exitSpectate'], '⑤-9 参与者无 exitSpectate')
  local msp, nsp, hsp = hitsFor(9, { spectator = true })
  local padCount, markCount = 0, 0
  for id in pairs(hsp) do
    if id:find('^arena%.(left|right|rot|soft|hard|hold|skill)$') then padCount = padCount + 1 end
    if id:find('^arena%.mark') then markCount = markCount + 1 end
  end
  ok(padCount == 0 and markCount == 0, '⑤-10 观战者无 pad 无标记热区', padCount .. '/' .. markCount)
  ok(hsp['arena.exitSpectate'] ~= nil and hsp['arena.leave'] == nil, '⑤-11 观战者热区=exitSpectate')
  ok(hsp['arena.nextRound'] ~= nil, '⑤-12 观战者有申请下一局热区')
  local emoteCount = 0
  for id in pairs(hsp) do if id:find('^arena%.emote%.') then emoteCount = emoteCount + 1 end end
  ok(emoteCount == 6, '⑤-13 观战者也可发 6 条快捷消息', emoteCount)
  ok(hsp['arena.follow.g1'] ~= nil and hsp['arena.follow.g2'] ~= nil, '⑤-14 观战者有 follow 热区')
  -- PC / 手机 pad 文案
  local leftPc = nil
  for _, nd in ipairs(byPrefix(nact, 'arenaPad_')) do if nd.text and nd.text:find('左移') then leftPc = nd.text end end
  ok(leftPc == '左移 ←', '⑤-15 PC pad 标签带键位（左移 ←）', tostring(leftPc))
  local mprev = A.model(match, snap, { canvas = { 1600, 900 }, device = 'mobile', selfId = 1 })
  local nmobNodes = A.nodes(mprev, { canvas = { 1600, 900 }, device = 'mobile' })
  local leftMb = nodeByKey(nmobNodes, 'arenaPad_leftIcon')
  ok(leftMb and leftMb.image.s == 'triangle' and leftMb.rot == 90 and not nodeByKey(nmobNodes, 'arenaPad_leftT'),
    '⑤-16 手机左键与单机一致：三角图元，不叠文字')
  -- 热区包住可视体
  local covBad = 0
  for id, h in pairs(hact) do
    if h.role ~= 'markCol' and not id:find('follow') then
      local visual = false
      for i = 1, #nact do
        local nd = nact[i]
        if nd.tpl ~= 'hit' and not nd.container and nd.layout and nd.layout ~= 'board' and nd.layout ~= 'frame'
          and not tostring(nd.key):find('^arenaGrid') and not tostring(nd.key):find('^arenaB%d')
          and overlapsRect(h.x, h.y, h.w, h.h, nd.pos[1], nd.pos[2], nd.size[1], nd.size[2]) > 0 then
          visual = true; break
        end
      end
      if not visual then covBad = covBad + 1 end
    end
  end
  ok(covBad == 0, '⑤-17 参与者每个热区都盖住至少一个可视体', covBad)
  -- markCol 热区对齐盘格列
  local br1 = A.layout(mact, { canvas = { 1600, 900 } }).boardRects[1]
  local c4 = hact['arena.mark.c4']
  local c12 = hact['arena.mark.c12']
  ok(near(c4.x, br1.cx + (4 - 1 - 5.5) * br1.pitch) and near(c12.x, br1.cx + (12 - 1 - 5.5) * br1.pitch), '⑤-18 mark 列热区对齐盘格列心', c4.x .. '/' .. c12.x)
  ok(near(c4.h, br1.height) and near(c4.w, br1.pitch), '⑤-19 mark 列热区=整列（pitch×盘高）', c4.w .. 'x' .. c4.h)
  -- mark 列热区只在己方盘（3v3 队2 P5 盘2）
  local m5, n5, h5 = hitsFor(5)
  ok(near(h5['arena.mark.c1'].x, A.layout(m5, { canvas = { 1600, 900 } }).boardRects[2].cx + (1 - 1 - 5.5) * 30), '⑤-19b 队2 玩家的 mark 列热区在盘2')
  -- SETTLE
  local sset = makeSnap { mode = 1, players = { 1, 2 }, withResult = true }
  local mset = A.model(makeMatch { mode = 1, players = { 1, 2 }, stage = 'SETTLE' }, sset, { selfId = 1 })
  local _, hset = A.nodes(mset, { canvas = { 1600, 900 } })
  local hsm2 = hitMap(hset)
  local padSet = 0
  for id in pairs(hsm2) do if id:find('^arena%.(left|right|rot|soft|hard|hold|skill|mark)') then padSet = padSet + 1 end end
  ok(padSet == 0 and hsm2['arena.leave'] ~= nil, '⑤-20 SETTLE：无 pad/标记，保留回厅', padSet)
  -- 三态色
  local function chipColor(hover, press, focus)
    local o = { canvas = { 1600, 900 }, selfId = 1, hover = hover, press = press, focus = focus }
    local mm = A.model(makeMatch { mode = 1, players = { 1, 2 } }, makeSnap { mode = 1, players = { 1, 2 } }, o)
    local nn2 = A.nodes(mm, o)
    return nodeByKey(nn2, 'socChip2B').color
  end
  local cN, cH, cP = chipColor(), chipColor('arena.emote.cheer'), chipColor(nil, 'arena.emote.cheer')
  ok(cN ~= cH and cN ~= cP and cH ~= cP, '⑤-21 快捷消息胶囊三态三色（normal/hover/press）', cN .. '/' .. cH .. '/' .. cP)
  local function padColor(hover, press)
    local o = { canvas = { 1600, 900 }, selfId = 1, hover = hover, press = press }
    local mm = A.model(makeMatch { mode = 1, players = { 1, 2 } }, makeSnap { mode = 1, players = { 1, 2 } }, o)
    local nn2 = A.nodes(mm, o)
    return nodeByKey(nn2, 'arenaPad_leftB').color
  end
  local pN, pH, pP = padColor(), padColor('arena.left'), padColor(nil, 'arena.left')
  ok(pN ~= pH and pN ~= pP, '⑤-22 pad 按钮三态变色', pN .. '/' .. pH .. '/' .. pP)
  -- 现场热区两两不重叠
  local hlist = {}
  for _, h in pairs(hact) do hlist[#hlist + 1] = h end
  local ov = 0
  for i = 1, #hlist do for j = i + 1, #hlist do
    if overlapsRect(hlist[i].x, hlist[i].y, hlist[i].w, hlist[i].h, hlist[j].x, hlist[j].y, hlist[j].w, hlist[j].h) > 0 then ov = ov + 1 end
  end end
  ok(ov == 0, '⑤-23 现场热区两两零重叠', ov)
end

-- =========================================================================
-- ⑥ 落点标记（overlay / 自动落点行 / 替换 / 上限 / 过期 / 观战）
-- =========================================================================
do
  local snap = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local match = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local function nodesWith(markers, o)
    o = o or {}
    o.canvas = o.canvas or { 1600, 900 }
    o.selfId = o.selfId or 1
    o.social = { now = o.now or 0, markers = markers }
    local m = A.model(match, snap, o)
    local n, h = A.nodes(m, o)
    return m, n, h
  end
  local m, n = nodesWith { { from = 1, board = 1, col = 3, row = 0, at = 0 } }
  ok(#m.markers == 1 and m.markers[1].row == 18, '⑥-1 自动落点行：col3 堆到 r19 ⇒ r18', m.markers[1] and m.markers[1].row)
  ok(m.markers[1].color == CFG.COL_CYAN, '⑥-2 组色来自发送者所在组（组1 青）', m.markers[1].color)
  local br = A.layout(m, { canvas = { 1600, 900 } }).boardRects[1]
  local cx = br.cx + (3 - 1 - (br.cols - 1) / 2) * br.pitch
  local cy = br.cy + ((br.rows - 1) / 2 - (18 - 1)) * br.pitch
  local t = 2.4 * 1.25
  local outT = nodeByKey(n, 'socMark1_1_3_18T')
  local outL = nodeByKey(n, 'socMark1_1_3_18L')
  ok(outT and near(outT.pos[1], cx) and near(outT.pos[2], cy + 13.75 + t / 2) and near(outT.size[2], t), '⑥-3 轮廓上边贴目标格上沿（col3,row18）', outT and (outT.pos[1] .. ',' .. outT.pos[2]))
  ok(outL and near(outL.pos[1], cx - 13.75 - t / 2) and near(outL.size[2], 27.5), '⑥-4 轮廓左边贴目标格左沿', outL and outL.pos[1])
  ok(outT.color == VA.mix(CFG.COL_CYAN, CFG.THEME.textMain, 0.16), '⑥-5 轮廓颜色=组色压墨（浅底更醒目）', outT.color)
  ok(textOf(n, 'socMark1_1_3_18TagT') == 'P1', '⑥-6 来源签=P1', tostring(textOf(n, 'socMark1_1_3_18TagT')))
  local tagColor = nil
  for _, kk in ipairs({ 'TagB', 'TagL', 'TagR' }) do local nd = nodeByKey(n, 'socMark1_1_3_18' .. kk); if nd then tagColor = nd.color; break end end
  ok(tagColor == VA.mix(CFG.COL_CYAN, CFG.THEME.textMain, 0.12), '⑥-7 来源签底色=组色压墨（与盘上轮廓同组）', tagColor)
  local tags = byPrefix(n, 'socMark1_1_3_18Tag')
  local inBoard = true
  for _, nd in ipairs(tags) do
    local x0, x1 = nd.pos[1] - nd.size[1] / 2, nd.pos[1] + nd.size[1] / 2
    local y0, y1 = nd.pos[2] - nd.size[2] / 2, nd.pos[2] + nd.size[2] / 2
    if x0 < br.left - 1 or x1 > br.right + 1 or y0 < br.bottom - 1 or y1 > br.top + 1 then inBoard = false end
  end
  ok(inBoard and #tags >= 2, '⑥-8 来源签夹在盘内（不越界）', #tags)
  local m2 = A.model(match, snap, { canvas = { 1600, 900 }, selfId = 1, social = { now = 0, markers = { { from = 1, board = 1, col = 1, row = 0, at = 0 } } } })
  ok(m2.markers[1].row == 20, '⑥-9 空列落点=盘底 row20', m2.markers[1].row)
  local sfull = makeSnap { mode = 1, players = { 1, 2 } }
  for r = 1, 20 do sfull.boards[1].cells[r][5] = CFG.COL_CYAN end
  local mfull = A.model(makeMatch { mode = 1, players = { 1, 2 } }, sfull, { canvas = { 1600, 900 }, selfId = 1, social = { now = 0, markers = { { from = 1, board = 1, col = 5, row = 0, at = 0 } } } })
  ok(mfull.markers[1].row == 1, '⑥-10 满列落点夹到 row1', mfull.markers[1].row)
  local mrep = A.model(match, snap, { selfId = 1, canvas = { 1600, 900 }, social = { now = 0.5, markers = { { from = 1, board = 1, col = 2, at = 0.1 }, { from = 1, board = 1, col = 7, at = 0.4 } } } })
  ok(#mrep.markers == 1 and mrep.markers[1].col == 7, '⑥-11 同一发送者只保留最新标记', #mrep.markers .. '/' .. tostring(mrep.markers[1] and mrep.markers[1].col))
  local ms5 = { { from = 1, board = 1, col = 1, at = 0.1 }, { from = 2, board = 1, col = 2, at = 0.2 }, { from = 3, board = 1, col = 3, at = 0.3 }, { from = 4, board = 1, col = 4, at = 0.4 }, { from = 5, board = 1, col = 5, at = 0.5 } }
  local m5 = A.model(match, snap, { selfId = 1, canvas = { 1600, 900 }, social = { now = 0.6, markers = ms5 } })
  ok(#m5.markers == 4 and m5.markers[1].from == 2 and m5.markers[4].from == 5, '⑥-12 全场 ≤4 个标记，保留最新 4 个', #m5.markers .. '/' .. tostring(m5.markers[1] and m5.markers[1].from))
  local mk = { { from = 1, board = 1, col = 3, at = 0 } }
  local m349 = A.model(match, snap, { selfId = 1, canvas = { 1600, 900 }, social = { now = 3.49, markers = mk } })
  local m350 = A.model(match, snap, { selfId = 1, canvas = { 1600, 900 }, social = { now = 3.5, markers = mk } })
  ok(#m349.markers == 1 and #m350.markers == 0, '⑥-13 标记 TTL 3.5s', #m349.markers .. '/' .. #m350.markers)
  local mexp = A.model(match, snap, { selfId = 1, canvas = { 1600, 900 }, social = { now = 0, markers = { { from = 1, board = 1, col = 4, row = 7, at = 0 }, { from = 2, board = 9, col = 4, at = 0 }, { from = 3, board = 1, col = 99, at = 0 } } } })
  ok(#mexp.markers == 2 and mexp.markers[1].row == 7 and mexp.markers[2].col == 12, '⑥-14 显式 row 保留 / 越界列夹取 / 非法 board 丢弃', #mexp.markers .. '/' .. tostring(mexp.markers[2] and mexp.markers[2].col))
  local mcol = A.model(match, snap, { selfId = 1, canvas = { 1600, 900 }, social = { now = 0, markers = { { from = 3, board = 1, col = 2, at = 0 }, { from = 1, board = 1, col = 1, at = 0.01, colorIdx = 4 }, { from = 2, board = 1, col = 6, at = 0.02, color = CFG.COL_RED } } } })
  local cByFrom = {}
  for _, r in ipairs(mcol.markers) do cByFrom[r.from] = r.color end
  ok(cByFrom[3] == CFG.COL_ORANGE and cByFrom[1] == CFG.COL_GREEN and cByFrom[2] == CFG.COL_RED, '⑥-15 组色映射 / colorIdx 覆盖 / ARGB 覆盖', tostring(cByFrom[3]) .. '/' .. tostring(cByFrom[1]) .. '/' .. tostring(cByFrom[2]))
  local msp = A.model(match, snap, { selfId = 9, spectator = true, canvas = { 1600, 900 }, social = { now = 0, markers = mk } })
  ok(#msp.markers == 0, '⑥-16 观战者不显示落点标记', #msp.markers)
  local _, n0 = nodesWith {}
  local _, n1 = nodesWith { { from = 1, board = 1, col = 3, row = 0, at = 0 } }
  ok(#n1 - #n0 == 8, '⑥-17 每个标记增加 8 个节点（4 轮廓+3 胶囊+1 字）', #n1 - #n0)
  local mdup = A.model(match, snap, { selfId = 1, canvas = { 1600, 900 }, social = { now = 0.2, markers = { { from = 1, board = 1, col = 3, at = 0 }, { from = 2, board = 1, col = 3, at = 0.1 } } } })
  ok(#mdup.markers == 2, '⑥-18 两个不同玩家同格并列保留（来源各一）')
end

-- =========================================================================
-- ⑦ 情绪消息 toast（专用条 / 最新 2 条 / TTL / 组色 / 截短 / 不压棋盘按钮）
-- =========================================================================
do
  local snap = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local match = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local function build(toasts, o)
    o = o or {}
    o.canvas = o.canvas or { 1600, 900 }
    o.selfId = o.selfId or 1
    o.social = { now = o.now or 0, toasts = toasts }
    local m = A.model(match, snap, o)
    local n, h = A.nodes(m, o)
    return m, n, h
  end
  local ts = {
    { from = 1, msgId = 'steady', at = 0.0 },
    { from = 2, msgId = 'nice', at = 0.1 },
    { from = 3, msgId = 'thanks', at = 0.2 },
    { from = 4, msgId = 'comfort', at = 0.3 },
    { from = 5, msgId = 'great', at = 0.4 },
    { from = 6, msgId = 'cheer', at = 0.5 },
  }
  local m, n = build(ts, { now = 1.0 })
  ok(#m.toasts == 5, '⑦-1 状态最多保留 5 条（丢弃最早）', #m.toasts)
  local toastT = 0
  for i = 1, #n do
    local k = tostring(n[i].key)
    if k:find('^socToast%d+T$') then toastT = toastT + 1 end
  end
  ok(toastT == 2, '⑦-2 底部条最多同时显示最新 2 条', toastT)
  ok(textOf(n, 'socToast2T') == 'P6 赵六：加油' and textOf(n, 'socToast1T') == 'P5 王五：太棒了', '⑦-3 显示最新两条（按时间序左→右）', tostring(textOf(n, 'socToast1T')) .. ' / ' .. tostring(textOf(n, 'socToast2T')))
  local mL, nL = build({ { from = 2, msgId = 'thanks', at = 0 } }, { now = 0.5 })
  ok(textOf(nL, 'socToast1T') == 'P2 小红小红…：谢谢救场', '⑦-4 昵称截 4 字 + … + 文案走目录', textOf(nL, 'socToast1T'))
  local t2 = nodeByKey(n, 'socToast2B') or nodeByKey(n, 'socToast2L') or nodeByKey(n, 'socToast2R')
  local t1 = nodeByKey(n, 'socToast1B') or nodeByKey(n, 'socToast1L') or nodeByKey(n, 'socToast1R')
  ok(t2 and t2.color == VA.mix(CFG.COL_ORANGE, 0xFFFFFFFF, 0.66), '⑦-5 toast 底色=发送者组色混白（P6=组2 橙）', t2 and t2.color)
  ok(t1 and t1.color == VA.mix(CFG.COL_CYAN, 0xFFFFFFFF, 0.66), '⑦-6 P5 在队2 第1组（青）', t1 and t1.color)
  -- toast 行在盘底之下，且不与棋盘块/按钮/卡片/提示重叠
  local br = A.layout(m, { canvas = { 1600, 900 } }).boardRects[1]
  local okay = true
  local why = {}
  for _, nd in ipairs(byPrefix(n, 'socToast')) do
    local ytop = nd.pos[2] + nd.size[2] / 2
    if ytop >= br.bottom then okay = false; why[#why + 1] = nd.key .. ':top' end
    if nd.role == 'toast' then
      for i = 1, #n do
        local other = n[i]
        if other.role ~= 'toast' and other.tpl ~= 'hit' and other.role ~= 'arenaBg'
          and other.role ~= 'bgArt' then
          if overlapsRect(nd.pos[1], nd.pos[2], nd.size[1], nd.size[2], other.pos[1], other.pos[2], other.size[1], other.size[2]) > 0 then
            okay = false; why[#why + 1] = tostring(nd.key) .. 'x' .. tostring(other.key)
          end
        end
      end
    end
  end
  ok(okay, '⑦-7 toast 不压棋盘/按钮/卡片（专用条）', table.concat(why, ','))
  local m399 = build({ { from = 1, msgId = 'nice', at = 0 } }, { now = 3.99 })
  local m400 = build({ { from = 1, msgId = 'nice', at = 0 } }, { now = 4.0 })
  ok(#m399.toasts == 1 and #m400.toasts == 0, '⑦-8 toast TTL 4.0s', #m399.toasts .. '/' .. #m400.toasts)
  local kinds = {}
  for _, c in ipairs(VS.CATALOG) do kinds[c.kind] = true end
  local nk = 0
  for _ in pairs(kinds) do nk = nk + 1 end
  ok(#VS.CATALOG == 6 and nk == 5 and kinds.encourage and kinds.praise and kinds.thanks and kinds.comfort and kinds.celebrate, '⑦-9 目录 6 条覆盖 5 类（鼓励/称赞/感谢/安慰/庆祝）', #VS.CATALOG .. '/' .. nk)
  local fallback = true
  for _, c in ipairs(VS.CATALOG) do
    if VS.msgOf(c.id, CFG.COPY) ~= c.text then fallback = false end
  end
  ok(fallback, '⑦-10 6 条文案唯一（config 或内置一致）')
  local good = true
  for _, c in ipairs(VS.CATALOG) do
    local mm, nn2 = build({ { from = 1, msgId = c.id, at = 0 } }, { now = 0.1 })
    local txt = textOf(nn2, 'socToast1T')
    if not txt or not txt:find(c.text, 1, true) then good = false end
  end
  ok(good, '⑦-11 6 条消息 toast 文案逐一出现')
  local mn, nT = build({ { from = 7, msgId = 'nice', at = 0 } }, { now = 0.1, selfId = 7 })
  ok(textOf(nT, 'socToast1T') == 'P7 钱七：漂亮', '⑦-12 P7 名字=钱七', textOf(nT, 'socToast1T'))
  -- 未知 msgId 回落不崩
  local mu, nU = build({ { from = 1, msgId = 'nope', at = 0 } }, { now = 0.1 })
  ok(textOf(nU, 'socToast1T') == 'P1 阿明：nope', '⑦-13 未知 msgId 回落原文不崩', textOf(nU, 'socToast1T'))
end

-- =========================================================================
-- ⑧ 交互控制器 scr_social（真实 view + 假时钟/发送/输入/提示）
-- =========================================================================
do
  local nowT = 0
  local sent, inputs, leaves, hints, logs = {}, {}, {}, {}, {}
  local SS = SSM.new {
    view = A, now = function() return nowT end,
    send = function(evt) sent[#sent + 1] = evt; return true end,
    onInput = function(action) inputs[#inputs + 1] = action; return true end,
    onLeave = function(kind) leaves[#leaves + 1] = kind end,
    onHint = function(msg) hints[#hints + 1] = msg end,
    log = function(m) logs[#logs + 1] = m end,
  }
  local snap = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local match = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  SS.setMatch(match, snap, { selfId = 1, spectator = false })
  SS.setDevice('pc'); SS.setCanvas(1600, 900)
  ok(SS.selfNo() == 1 and SS.isSpectator() == false, '⑧-1 身份/观战判定')
  local m = SS.model()
  ok(m.myRole == 'actor' and #m.padActions == 4, '⑧-2 控制器模型=行动手 4 键', tostring(m.myRole))
  ok(SS.activate('arena.left') == true and inputs[1] == 'left' and inputs[2] == 'leftUp', '⑧-3 设备只送 click 时 left 补发 left→leftUp', table.concat(inputs, ','))
  inputs = {}
  ok(SS.press('arena.left', true) == true and inputs[1] == 'left', '⑧-4 按住 left → 输入 left', table.concat(inputs, ','))
  ok(SS.press('arena.left', true) == true and #inputs == 1, '⑧-5 重复按下不连发', #inputs)
  ok(SS.press('arena.left', false) == true and inputs[2] == 'leftUp', '⑧-6 松手 → leftUp', table.concat(inputs, ','))
  inputs = {}
  ok(SS.press('arena.soft', true) and inputs[1] == 'soft', '⑧-7 按住 soft → soft')
  SS.press('arena.soft', false)
  ok(#inputs == 1, '⑧-8 soft 松手不补发', #inputs)
  inputs = {}
  ok(SS.activate('arena.hard') == true and inputs[1] == 'hard', '⑧-9 直落 click → hard')
  local hn = #hints
  ok(SS.activate('arena.rot') == false and #inputs == 1 and #hints == hn + 1, '⑧-10 行动手点旋转被拒并给提示', hints[#hints])
  inputs = {}
  SS.press('arena.left', true); SS.press('arena.left', false); inputs = {}
  -- 旋转手职责
  SS.setMatch(match, snap, { selfId = 2, spectator = false })
  ok(SS.model().myRole == 'rotator', '⑧-11 切到旋转手模型')
  SS.activate('arena.rot'); SS.activate('arena.hold'); SS.activate('arena.skill')
  ok(inputs[1] == 'rot' and inputs[2] == 'hold' and inputs[3] == 'skill', '⑧-12 旋转手 rot/hold/skill', table.concat(inputs, ','))
  inputs = {}
  local hn2 = #hints
  ok(SS.activate('arena.left') == false and #inputs == 0 and #hints == hn2 + 1, '⑧-13 旋转手点左移被拒', hints[#hints])
  local s2 = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local g2 = findGroupByPlayer(s2, 2); g2.fullControl = true; g2.skillState = 'take'; g2.skillLeft = 8
  SS.setMatch(match, s2, { selfId = 2 })
  ok(#SS.model().padActions == 7 and SS.activate('arena.left') == true and SS.activate('arena.hard') == true, '⑧-14 技能期旋转手全控可操作', table.concat(inputs, ','))
  inputs = {}
  -- 标记模式：M → ←→ → Enter
  local s3 = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  SS.setMatch(match, s3, { selfId = 1, spectator = false })
  nowT = 10
  sent = {}
  ok(SS.onKey('mark') == true and SS.state().markMode == true and SS.state().aimCol == 6, '⑧-15 按 M 进入标记模式（12 列中心=6）', tostring(SS.state().aimCol))
  ok(SS.onKey('left') == true and SS.state().aimCol == 5, '⑧-16 标记态 ← 瞄准列 6→5', SS.state().aimCol)
  ok(SS.onKey('right') == true and SS.state().aimCol == 6, '⑧-17 标记态 → 瞄准列 5→6', SS.state().aimCol)
  ok(SS.onKey('up') == true and SS.state().aimCol == 6, '⑧-18 标记态 ↑ 被消费但不改列')
  ok(SS.onKey('confirm') == true and #sent == 1, '⑧-19 Enter 发送落点', #sent)
  local ev = sent[1]
  ok(ev.type == 'mark' and ev.board == 1 and ev.col == 6 and ev.row == 0 and ev.group == 1 and ev.round == 2, '⑧-20 MARK 事件字段：board/col/row=0自动/group/round=2', ev.col .. '/' .. tostring(ev.round))
  ok(SS.state().markMode == false and #SS.state().markers == 1, '⑧-21 发送后退出标记模式并乐观显示自己的标记', #SS.state().markers)
  nowT = 10.5
  local hn3 = #hints
  ok(SS.sendMarker(3) == false and #sent == 1 and #hints == hn3 + 1, '⑧-22 1.5s 内二次标记被限频（不发不替换）', hints[#hints])
  nowT = 11.6
  ok(SS.sendMarker(3) == true and #sent == 2 and sent[2].col == 3, '⑧-23 1.6s 后可再标记', #sent)
  ok(#SS.state().markers == 1 and SS.state().markers[1].col == 3, '⑧-24 自己的新标记替换旧标记（1 个）', SS.state().markers[1] and SS.state().markers[1].col)
  nowT = 13.2
  ok(SS.activate('arena.mark.c8') == true and #sent == 3 and sent[3].col == 8 and sent[3].board == 1, '⑧-25 点盘面第 8 列直接发落点', sent[3] and sent[3].col)
  nowT = 16.7
  local changed = SS.tick()
  ok(changed == true and #SS.state().markers == 0, '⑧-26 tick 过期清掉落点（3.5s）', #SS.state().markers)
  SS.onKey('mark'); SS.onKey('cancel')
  ok(SS.state().markMode == false, '⑧-27 Esc 取消标记模式')
  nowT = 20
  ok(SS.ingestWire(69, 2, 1, 3, 0, 1, 0, 0) == true and #SS.state().markers == 1, '⑧-28 队友 MARK(69) 入站有效（第 3 列）', #SS.state().markers)
  local mm = SS.model()
  ok(mm.markers[1].from == 2 and mm.markers[1].col == 3 and mm.markers[1].row == 18 and mm.markers[1].color == CFG.COL_CYAN, '⑧-29 入站标记自动落点行(18)/组色/来源', tostring(mm.markers[1].row) .. '/' .. tostring(mm.markers[1].color))
  ok(SS.ingestWire(69, 4, 1, 5, 0, 3, 0, 0) == false and #SS.state().markers == 1, '⑧-30 对手队 MARK 丢弃（from=4 队2）', #SS.state().markers)
  ok(SS.ingestWire(69, 2, 2, 4, 0, 1, 0, 0) == false, '⑧-31 他队盘上的 MARK 丢弃')
  ok(SS.ingest({ type = 'mark', from = 2, board = 1, col = 6, row = 0, group = 1, round = 1 }) == false, '⑧-32 旧轮 MARK 丢弃')
  nowT = 21
  ok(SS.ingest({ type = 'mark', from = 2, board = 1, col = 6, row = 0, group = 1, round = 2 }) == true and #SS.state().markers == 1 and SS.state().markers[1].col == 6, '⑧-33 同发送者新 MARK 替换旧标记', SS.state().markers[1] and SS.state().markers[1].col)
  -- 情绪
  nowT = 30
  sent = {}; hints = {}
  ok(SS.sendEmote('nice') == true and #sent == 1 and sent[1].msgId == 'nice' and sent[1].code == 3 and sent[1].kind == 'praise', '⑧-34 发漂亮 → evt(nice,3,praise)', sent[1] and (sent[1].msgId .. '/' .. tostring(sent[1].code)))
  ok(#SS.state().toasts == 1 and SS.state().toasts[1].self == true, '⑧-35 乐观本地 toast')
  local hn5 = #hints
  ok(SS.sendEmote('steady') == false and #sent == 1 and #hints == hn5 + 1, '⑧-36 2s 内第二条被限频并提示', hints[#hints])
  nowT = 32.1
  ok(SS.sendEmote('steady') == true and #sent == 2 and sent[2].code == 1, '⑧-37 2.1s 后可发', #sent)
  nowT = 34.2; SS.sendEmote('thanks')
  nowT = 36.3; SS.sendEmote('great')
  ok(#sent == 4, '⑧-38 0/2.1/4.2/6.3 共 4 条', #sent)
  nowT = 38.4
  local hn6 = #hints
  ok(SS.sendEmote('comfort') == false and #sent == 4 and #hints == hn6 + 1 and hints[#hints]:find('频繁'), '⑧-39 10s 窗口内第 5 条被拒（突发上限 4）', hints[#hints])
  nowT = 40.2
  ok(SS.sendEmote('comfort') == true and #sent == 5, '⑧-40 窗口滑出后可再发（40.2: 30 滑出）', #sent)
  local beforeSelf = #SS.state().toasts
  ok(SS.ingestWire(70, 1, 2, 3, 0, 0, 0, 0) == true and #SS.state().toasts == beforeSelf, '⑧-41 自己的消息回显去重（不重复 toast）', #SS.state().toasts)
  ok(SS.ingestWire(70, 6, 5, 6, 0, 0, 0, 0) == true, '⑧-42 P6 太棒了入站')
  local tm = SS.model()
  local lastT = tm.toasts[#tm.toasts]
  ok(lastT.from == 6 and lastT.msgId == 'great' and lastT.color == CFG.COL_ORANGE, '⑧-43 入站消息来源/文案/组色（P6 组2 橙）', tostring(lastT.msgId) .. '/' .. tostring(lastT.color))
  ok(SS.ingest({ type = 'emote', from = 6, msgId = 'great', round = 1 }) == false, '⑧-44 旧轮消息丢弃')
  -- 观战者
  local smatch = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  SS.setMatch(smatch, s3, { selfId = 9, spectator = true })
  nowT = 50
  ok(SS.isSpectator() == true and #SS.model().padActions == 0, '⑧-45 观战者无 pad')
  local wonBefore = #SS.state().markers
  ok(SS.ingestWire(69, 1, 1, 4, 0, 1, 0, 0) == false and #SS.state().markers == wonBefore, '⑧-46 观战者不收 MARK')
  local hn7 = #hints
  ok(SS.activate('arena.mark') == false and #hints == hn7 + 1, '⑧-47 观战者点标记被拒并提示', hints[#hints])
  ok(SS.activate('arena.left') == false and SS.onKey('mark') == true and SS.state().markMode == false, '⑧-48 观战者无 pad/不能进标记模式')
  local leavesBefore = #leaves
  ok(SS.activate('arena.exitSpectate') == true and #leaves == leavesBefore + 1 and leaves[#leaves] == 'exitSpectate', '⑧-49 观战者点退出观战 → onLeave(exitSpectate)')
  ok(SS.toggleFollow(1) == true and SS.state().follow == 1, '⑧-50 观战关组1')
  ok(SS.toggleFollow(1) == true and SS.state().follow == nil, '⑧-51 再点取消关注')
  ok(SS.toggleFollow(2) == true and SS.state().follow == 2, '⑧-52 关注组2')
  ok(SS.toggleFollow(99) == false and SS.state().follow == 2, '⑧-53 无效组号被拒')
  ok(SS.onKey('right') == true and SS.state().follow == 3, '⑧-54 观战 → 切下一组 2→3', tostring(SS.state().follow))
  ok(SS.onKey('left') == true and SS.state().follow == 2, '⑧-55 观战 ← 切上一组 3→2', tostring(SS.state().follow))
  -- 申请下一局
  sent = {}
  nowT = 60
  ok(SS.activate('arena.nextRound') == true, '⑧-56 观战点申请下一局')
  ok(SS.state().nextApplied == true and SS.state().nextPending == true, '⑧-57 applied+pending')
  ok(#sent == 1 and sent[1].type == 'nextRound' and sent[1].on == true and sent[1].matchId == 1 and sent[1].round == 2, '⑧-58 nextRound 语义事件带 matchId/round', sent[1] and (tostring(sent[1].matchId) .. '/' .. tostring(sent[1].round)))
  local hn8 = #hints
  ok(SS.onKey('nextRound') == false and #sent == 1 and #hints == hn8 + 1, '⑧-59 pending 期间重复申请被拒并提示', hints[#hints])
  local s_mask = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  s_mask.nextRoundMask = 256
  SS.setSnap(s_mask)
  ok(SS.state().nextPending == false and SS.state().nextApplied == true, '⑧-60 掩码 bit(self=9) 确认后 pending 清除', tostring(SS.state().nextPending))
  nowT = 62
  ok(SS.toggleNextRound() == true and SS.state().nextApplied == false and SS.state().nextPending == true and sent[2].on == false, '⑧-61 再点取消申请（on=false）', sent[2] and tostring(sent[2].on))
  ok(SS.ingest({ type = 'nextRoundAck', from = 9, on = false }) == true and SS.state().nextApplied == false and SS.state().nextPending == false, '⑧-62 nextRoundAck 同步取消')
  ok(SS.ingest({ type = 'nextRoundAck', from = 1, on = true }) == false, '⑧-63 他人 Ack 忽略')
  SS.setMatch(smatch, s3, { selfId = 1, spectator = false })
  ok(SS.activate('arena.nextRound') == false and SS.onKey('nextRound') == false, '⑧-64 参与者不能申请下一局')
  local lb = #leaves
  ok(SS.activate('arena.leave') == true and #leaves == lb + 1 and leaves[#leaves] == 'leave', '⑧-65 参与者点回厅 → onLeave(leave)（main 接 room 51 投票/回厅）')
  ok(SS.onKey('back') == false, '⑧-66 参与者 back 不抢（交 main 流程）')
  -- hit 回调闭环（真实节点上的 cursor 回调驱动控制器）
  SS.setMatch(smatch, s3, { selfId = 2, spectator = false })
  SS.setDevice('pc')
  inputs, sent, leaves = {}, {}, {}
  local nodes, hits = SS.nodes({ canvas = { 1600, 900 }, device = 'pc' })
  local hnode = hitNode(nodes, 'arena.rot')
  ok(hnode and hnode.on and hnode.on.CursorClick, '⑧-67 旋转热区有 CursorClick')
  hnode.on.CursorClick()
  ok(inputs[1] == 'rot', '⑧-68 点旋转热区回调 → onInput(rot)', table.concat(inputs, ','))
  inputs = {}
  ok(hitNode(nodes, 'arena.left') == nil, '⑧-69 旋转手无 left 热区（职责裁剪到节点层）')
  local hmark = hitNode(nodes, 'arena.mark')
  hmark.on.CursorClick()
  ok(SS.state().markMode == true, '⑧-70 点「标记」热区 → 进入标记模式')
  local hc3 = hitNode(nodes, 'arena.mark.c3')
  ok(hc3 ~= nil, '⑧-71 盘面列热区存在')
  nowT = 80
  hc3.on.CursorClick()
  ok(#sent == 1 and sent[1].type == 'mark' and sent[1].col == 3 and SS.state().markMode == false, '⑧-72 点列3热区 → 发落点 col3 并退出标记模式', #sent)
  sent = {}
  local hnice = hitNode(nodes, 'arena.emote.nice')
  nowT = 85
  hnice.on.CursorClick()
  ok(#sent == 1 and sent[1].type == 'emote' and sent[1].msgId == 'nice', '⑧-73 点「漂亮」热区 → 发消息')
  local hleave = hitNode(nodes, 'arena.leave')
  hleave.on.CursorClick()
  ok(#leaves == 1 and leaves[1] == 'leave', '⑧-74 点「请求回大厅」热区 → onLeave(leave)')
  -- 观战热区回调
  SS.setMatch(smatch, s3, { selfId = 9, spectator = true })
  SS.resetSocial()
  nodes, hits = SS.nodes({ canvas = { 1600, 900 }, device = 'pc' })
  local hf2 = hitNode(nodes, 'arena.follow.g2')
  ok(hf2 ~= nil and hf2.on and hf2.on.CursorClick, '⑧-75 观战 follow 热区')
  hf2.on.CursorClick()
  ok(SS.state().follow == 2, '⑧-76 点组2卡片 → 关注组2', tostring(SS.state().follow))
  local hnext = hitNode(nodes, 'arena.nextRound')
  nowT = 90
  sent = {}
  hnext.on.CursorClick()
  ok(#sent == 1 and sent[1].type == 'nextRound' and SS.state().nextApplied == true, '⑧-77 点「申请下一局」热区 → 申请', #sent)
  local hexit = hitNode(nodes, 'arena.exitSpectate')
  hexit.on.CursorClick()
  ok(leaves[#leaves] == 'exitSpectate', '⑧-78 点「退出观战」热区 → onLeave(exitSpectate)')
  -- 换轮/换场重置
  SS.setMatch(smatch, s3, { selfId = 9, spectator = true })
  SS.toggleFollow(1)
  local m3 = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 }, round = 3, id = 1 }
  SS.setMatch(m3, s3, { selfId = 9, spectator = true })
  ok(#SS.state().markers == 0 and #SS.state().toasts == 0 and SS.state().follow == nil and SS.state().nextApplied == false and SS.state().nextPending == false, '⑧-79 轮次变更重置 markers/toasts/follow/next')
  SS.toggleFollow(1)
  SS.setMatch(makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 }, round = 1, id = 2 }, s3, { selfId = 9, spectator = true })
  ok(SS.state().follow == nil and SS.state().matchId == 2, '⑧-80 换场重置 follow')
  nowT = 100
  SS.setMatch(makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 }, round = 2, id = 2 }, s3, { selfId = 9, spectator = true })
  sent = {}
  SS.toggleNextRound()
  nowT = 103.1
  SS.tick()
  ok(SS.state().nextPending == false and SS.state().nextApplied == true and #sent == 1, '⑧-81 nextRound pending 3s 超时清除 pending（乐观 applied 保留）')
  -- 焦点/悬停/按下经控制器传入视图（三态）
  SS.setMatch(smatch, s3, { selfId = 1, spectator = false })
  local nodesN = SS.nodes({ canvas = { 1600, 900 } })
  SS.hover('arena.emote.cheer', true)
  local nodesH = SS.nodes({ canvas = { 1600, 900 } })
  ok(SS.state().hover == 'arena.emote.cheer' and nodeByKey(nodesH, 'socChip2B').color ~= nodeByKey(nodesN, 'socChip2B').color, '⑧-82 hover 经控制器进入视图（chip 变色）')
  SS.hover('arena.emote.cheer', false)
  ok(SS.state().hover == nil and nodeByKey(SS.nodes({ canvas = { 1600, 900 } }), 'socChip2B').color == nodeByKey(nodesN, 'socChip2B').color, '⑧-83 hover 可清除')
end

-- =========================================================================
-- ⑨ 线协议 encode/decode 往返 + 旧轮/旧场过滤
-- =========================================================================
do
  local e1 = SSM.encode { type = 'mark', board = 2, col = 7, row = 0, group = 3, round = 4 }
  ok(e1.kind == 53 and e1.a == 2 and e1.b == 7 and e1.c == 0 and e1.d == 3 and e1.e == 4 and e1.f == 0, '⑨-1 C2S 53 = {a=board,b=col,c=row,d=group,e=round}', table.concat({ e1.kind, e1.a, e1.b, e1.c, e1.d, e1.e }, ','))
  local e2 = SSM.encode { type = 'emote', msgId = 'thanks' }
  ok(e2.kind == 54 and e2.a == 3 and e2.b == 4, '⑨-2 C2S 54 谢谢 = {a=kindCode=3,b=msgCode=4}', e2.a .. '/' .. e2.b)
  local e3 = SSM.encode { type = 'nextRound', on = true, matchId = 3, round = 5 }
  ok(e3.kind == 52 and e3.a == 1 and e3.b == 3 and e3.c == 5, '⑨-3 nextRound = room 52 {a=on,b=matchId,c=round}', table.concat({ e3.kind, e3.a, e3.b, e3.c }, ','))
  local d1 = SSM.decode(69, 6, 2, 9, 0, 3, 0, 0)
  ok(d1.type == 'mark' and d1.from == 6 and d1.board == 2 and d1.col == 9 and d1.row == 0 and d1.group == 3 and d1.colorIdx == nil, '⑨-4 S2C 69 = {a=from,b=board,c=col,d=row,e=group,f=0}', d1.from .. '/' .. d1.board .. '/' .. d1.col)
  local d2 = SSM.decode(70, 6, 2, 3, 0, 0, 0, 0)
  ok(d2.type == 'emote' and d2.from == 6 and d2.kindCode == 2 and d2.kind == 'praise' and d2.code == 3 and d2.msgId == 'nice', '⑨-5 S2C 70 = {a=from,b=kindCode,c=msgCode}', tostring(d2.msgId))
  local ids = { 'steady', 'cheer', 'nice', 'thanks', 'comfort', 'great' }
  local codesOk = true
  for i = 1, #ids do
    local enc = SSM.encode { type = 'emote', msgId = ids[i] }
    if enc.a ~= VS.BY_ID[ids[i]].kindCode or enc.b ~= i then codesOk = false end
  end
  ok(codesOk, '⑨-6 码表与 view_social 一致（msgCode 1..6 / kindCode 1..5）')
  local kindsOk = true
  for i = 1, 6 do
    local kc = VS.BY_CODE[i].kindCode
    local ev = SSM.decode(70, 1, kc, i, 0, 0, 0, 0)
    if not ev or ev.msgId ~= ids[i] then kindsOk = false end
  end
  ok(kindsOk, '⑨-7 70 解码覆盖 6 个 msgCode')
  local nowT = 0
  local SS = SSM.new { view = A, now = function() return nowT end, send = function() return true end }
  local snap = makeSnap { mode = 1, players = { 1, 2, 3, 4 }, round = 3, id = 2 }
  local match = makeMatch { mode = 1, players = { 1, 2, 3, 4 }, round = 3, id = 2 }
  SS.setMatch(match, snap, { selfId = 1, spectator = false })
  ok(SS.ingest({ type = 'emote', from = 2, msgId = 'nice', matchId = 1, round = 3 }) == false, '⑨-8 旧场消息丢弃（matchId 不符）')
  ok(SS.ingest({ type = 'emote', from = 2, msgId = 'nice', matchId = 2, round = 2 }) == false, '⑨-9 旧轮消息丢弃（round 不符）')
  ok(SS.ingest({ type = 'emote', from = 2, msgId = 'nice', matchId = 2, round = 3 }) == true, '⑨-10 当前场当前轮接受')
  nowT = 2.1
  ok(SS.ingest({ type = 'mark', from = 2, board = 1, col = 4, row = 0, group = 1, matchId = 2, round = 2 }) == false, '⑨-11 旧轮 MARK 丢弃')
  ok(SS.ingest({ type = 'mark', from = 2, board = 1, col = 4, row = 0, group = 1, matchId = 2, round = 3 }) == true, '⑨-12 当前轮 MARK 接受')
end

-- =========================================================================
-- ⑩ 键盘归一动作 / 非标记态不抢玩法键 / 数字键
-- =========================================================================
do
  local nowT = 0
  local sent, inputs, hints = {}, {}, {}
  local SS = SSM.new { view = A, now = function() return nowT end,
    send = function(e) sent[#sent + 1] = e; return true end,
    onInput = function(a) inputs[#inputs + 1] = a end,
    onHint = function(m) hints[#hints + 1] = m end }
  local snap = makeSnap { mode = 1, players = { 1, 2 } }
  local match = makeMatch { mode = 1, players = { 1, 2 } }
  SS.setMatch(match, snap, { selfId = 1, spectator = false })
  ok(SS.onKey('left') == false and SS.onKey('right') == false and SS.onKey('up') == false and SS.onKey('down') == false, '⑩-1 非标记态 ←→↑↓ 不消费（交 main→arena）')
  ok(SS.onKey('confirm') == false and SS.onKey('cancel') == false and SS.onKey('followPrev') == false and SS.onKey('followNext') == false, '⑩-2 非标记态 confirm/cancel/follow 不消费')
  ok(SS.onKey('emote1') == true and #sent == 1 and sent[1].msgId == 'steady', '⑩-3 数字键 1 → 稳住', #sent)
  nowT = 2.1
  ok(SS.onKey('emote3') == true and #sent == 2 and sent[2].msgId == 'nice', '⑩-4 数字键 3 → 漂亮')
  nowT = 4.2
  ok(SS.onKey('emote6') == true and sent[3].msgId == 'great', '⑩-5 数字键 6 → 太棒了')
  ok(SS.onKey('emote9') == true and #sent == 3, '⑩-6 越界数字键被消费但不发', #sent)
  nowT = 6.4
  ok(SS.onKey('emote.nice') == true and #sent == 4, '⑩-7 emote.<id> 别名可发', #sent)
  SS.onKey('mark')
  inputs = {}
  ok(SS.onKey('left') == true and SS.state().aimCol == 4, '⑩-8 标记态 ← 被消费（10 列中心5→4），不发输入', #inputs .. '/' .. tostring(SS.state().aimCol))
  ok(SS.onKey('cancel') == true and SS.state().markMode == false, '⑩-9 cancel 退出标记态')
  SS.setMatch(match, snap, { selfId = 9, spectator = true })
  nowT = 10
  ok(SS.onKey('emote4') == true and sent[#sent].msgId == 'thanks', '⑩-10 观战数字键 4 → 谢谢救场')
  ok(SS.onKey('back') == true, '⑩-11 观战 back 被消费（退出观战）')
end

-- =========================================================================
-- ⑪ 增量友好 / 文案覆盖 / 无 social / 无 kit / 生命周期
-- =========================================================================
do
  local snap = makeSnap { mode = 1, players = { 1, 2 } }
  local match = makeMatch { mode = 1, players = { 1, 2 } }
  local m = A.model(match, snap, { canvas = { 1600, 900 }, selfId = 1 })
  local o = { canvas = { 1600, 900 }, selfId = 1 }
  local nNormal = A.nodes(m, o)
  o.hover = 'arena.emote.nice'
  local nHover = A.nodes(A.model(match, snap, o), o)
  ok(keysEqual(keysOf(nNormal), keysOf(nHover)), '⑪-1 hover 只改字段不增删 key（render 增量友好）')
  local o2 = { canvas = { 1600, 900 }, selfId = 1, social = { now = 0, markers = { { from = 1, board = 1, col = 3, at = 0 } } } }
  local nMark = A.nodes(A.model(match, snap, o2), o2)
  local k0, k1 = keysOf(nNormal), keysOf(nMark)
  local added, removed = 0, 0
  local set0 = {}; for i = 1, #k0 do set0[k0[i]] = true end
  local set1 = {}; for i = 1, #k1 do set1[k1[i]] = true end
  for i = 1, #k1 do if not set0[k1[i]] then added = added + 1 end end
  for i = 1, #k0 do if not set1[k0[i]] then removed = removed + 1 end end
  ok(added == 8 and removed == 0, '⑪-2 新增落点只增 8 key、不删旧 key', added .. '/' .. removed)
  -- 文案覆盖：config.COPY 注入优先
  local custom = { mp = { arena = { teamRed = '赤队' }, social = { nice = '太漂亮了' } } }
  local AC = VA.new { config = CFG, layers = LAY, kit = KITI, copy = custom, social = VS,
    board = VBM, preview = VPM, skill = VSM, fx = VFXM, hud = VHM }
  local oc = { canvas = { 1600, 900 }, selfId = 1, social = { now = 0, toasts = { { from = 1, msgId = 'nice', at = 0 } } } }
  local mc2 = AC.model(match, snap, oc)
  local nc = AC.nodes(mc2, oc)
  ok(textOf(nc, 'arenaTeam1T') == '赤队 · 100 分（你）', '⑪-3 队名走 COPY 覆盖', textOf(nc, 'arenaTeam1T'))
  ok(textOf(nc, 'socChip3T') == '太漂亮了' and textOf(nc, 'socToast1T') == 'P1 阿明：太漂亮了', '⑪-4 社交文案走 COPY 覆盖', tostring(textOf(nc, 'socToast1T')))
  -- 无 social 模块：只有主屏；lint 0
  local mn2 = A2.model(match, snap, { canvas = { 1600, 900 }, selfId = 1 })
  local n2n, h2h = A2.nodes(mn2, { canvas = { 1600, 900 } })
  local i2 = A2.lint(n2n, { canvas = { 1600, 900 } })
  ok(#i2 == 0 and #h2h > 0, '⑪-5 不注入 social：主屏仍完整、lint 0', #i2)
  local noEmote = true
  for i = 1, #h2h do if tostring(h2h[i].id):find('emote') then noEmote = false end end
  ok(noEmote and #h2h == 19, '⑪-6 无 social 时无 emote/next 热区（19 个=7 pad+mark+leave+10 列）', #h2h)
  ok(#n2n >= 120 and #n2n <= 200, '⑪-6b 无 social 主屏 120~200 节点（优化后）', #n2n)
  -- 无 kit
  local mn3 = A.model(match, snap, { canvas = { 1600, 900 }, selfId = 1 })
  local n3n = AK.nodes(mn3, { canvas = { 1600, 900 } })
  local i3 = AK.lint(n3n, { canvas = { 1600, 900 } })
  ok(#i3 == 0 and nodeByKey(n3n, 'arenaModeT').tpl == 'stext', '⑪-7 无 kit：stext 回落，lint 0', #i3)
  -- 换轮/倒计时：key 集不变
  local sa = makeSnap { mode = 1, players = { 1, 2 }, round = 2 }
  local sb = makeSnap { mode = 1, players = { 1, 2 }, round = 3, clock = { left = 50 } }
  local ka = keysOf(A.nodes(A.model(makeMatch { mode = 1, players = { 1, 2 }, round = 2 }, sa, { canvas = { 1600, 900 }, selfId = 1 }), { canvas = { 1600, 900 } }))
  local kb = keysOf(A.nodes(A.model(makeMatch { mode = 1, players = { 1, 2 }, round = 3 }, sb, { canvas = { 1600, 900 }, selfId = 1 }), { canvas = { 1600, 900 } }))
  ok(keysEqual(ka, kb), '⑪-8 换轮/倒计时变化：key 集不变')
  -- 观战 SETTLE 仍可关注/申请下一局/退出
  local sset = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 }, withResult = true }
  local mspec = A.model(makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 }, stage = 'SETTLE' }, sset, { canvas = { 1600, 900 }, selfId = 9, spectator = true, social = { now = 0, follow = 2 } })
  local ns2, hs2 = A.nodes(mspec, { canvas = { 1600, 900 } })
  local ihs = hitMap(hs2)
  ok(ihs['arena.nextRound'] ~= nil and ihs['arena.exitSpectate'] ~= nil and #A.lint(ns2, { canvas = { 1600, 900 } }) == 0, '⑪-9 观战 SETTLE 仍可关注/申请下一局/退出')
  -- 玩家号稀疏（5/7/11/16）与上限编号
  local ssp = makeSnap { mode = 1, players = { 5, 7, 11, 16 } }
  local msp = A.model(makeMatch { mode = 1, players = { 5, 7, 11, 16 } }, ssp, { selfId = 16 })
  local nsp = A.nodes(msp, { canvas = { 1600, 900 } })
  ok(msp.myBoard == 2 and msp.myGroupId == 2 and #A.lint(nsp, { canvas = { 1600, 900 } }) == 0, '⑪-10 玩家号稀疏（5/7/11/16）照常渲染', tostring(msp.myGroupId))
  ok(textOf(nsp, 'arenaCard1Names') == '▲P5 王五 ★P7 钱七', '⑪-11 稀疏玩家号卡名', textOf(nsp, 'arenaCard1Names'))
end

-- =========================================================================
-- ⑫ 高堆压力记录（空盘 / 半盘 / 满盘 / 垃圾行 / 棋盘格最坏）
-- =========================================================================
do
  local PAL = { CFG.COL_CYAN, CFG.COL_YELLOW, CFG.COL_PURPLE, CFG.COL_GREEN, CFG.COL_RED, CFG.COL_BLUE, CFG.COL_ORANGE }
  local function fill(cols, pattern)
    local c = {}
    for r = 1, 20 do
      c[r] = {}
      for x = 1, cols do
        local v = 0
        if pattern == 'half' then
          if r > 10 then v = PAL[((r * 3 + x * 5) % 5) + 1] end
        elseif pattern == 'full' then
          v = PAL[((r * 3 + x * 5) % 5) + 1]
        elseif pattern == 'garbage' then
          if r > 5 then v = (x == ((r * 7) % cols) + 1) and 0 or CFG.COL_GRAY end
        elseif pattern == 'checker' then
          v = (((r + x) % 2) == 0) and CFG.COL_CYAN or CFG.COL_ORANGE
        end
        c[r][x] = v
      end
    end
    return c
  end
  local function measure(mode, players, cols1, cols2, pattern)
    local snap = makeSnap { mode = mode, players = players, noCells = true }
    snap.boards[1].cols = cols1; snap.boards[1].cells = fill(cols1, pattern)
    snap.boards[2].cols = cols2; snap.boards[2].cells = fill(cols2, pattern)
    local match = makeMatch { mode = mode, players = players }
    local o = { canvas = { 1600, 900 }, selfId = players[1] }
    local m = A.model(match, snap, o)
    local n, h = A.nodes(m, o)
    local issues = A.lint(n, o)
    return #n, #h, countRole(n, 'block'), #issues
  end
  local p = { 1, 2 }; local p8 = { 1, 2, 3, 4, 5, 6, 7, 8 }
  local e10, h10, b10 = measure(1, p, 10, 10, 'empty')
  local e16, he16, be16 = measure(0, p8, 16, 10, 'empty')
  local half10 = measure(1, p, 10, 10, 'half')
  local half16 = measure(0, p8, 16, 10, 'half')
  local full10 = measure(1, p, 10, 10, 'full')
  local full16 = measure(0, p8, 16, 10, 'full')
  local garb10 = measure(1, p, 10, 10, 'garbage')
  local garb16 = measure(0, p8, 16, 10, 'garbage')
  local chk10 = measure(1, p, 10, 10, 'checker')
  local chk16 = measure(0, p8, 16, 10, 'checker')
  print(string.format('INFO  high-stack nodes: pvp10 empty=%d half=%d full=%d garbage=%d checker=%d | coop16 empty=%d half=%d full=%d garbage=%d checker=%d',
    e10, half10, full10, garb10, chk10, e16, half16, full16, garb16, chk16))
  print(string.format('INFO  high-stack blocks: pvp10 empty=%d half=%d full=%d garbage=%d checker=%d | coop16 empty=%d half=%d full=%d garbage=%d checker=%d',
    b10, select(3, measure(1, p, 10, 10, 'half')), select(3, measure(1, p, 10, 10, 'full')), select(3, measure(1, p, 10, 10, 'garbage')), select(3, measure(1, p, 10, 10, 'checker')),
    be16, select(3, measure(0, p8, 16, 10, 'half')), select(3, measure(0, p8, 16, 10, 'full')), select(3, measure(0, p8, 16, 10, 'garbage')), select(3, measure(0, p8, 16, 10, 'checker'))))
  -- v691 节点账：固定成本 = 单人技能区 246 + 预览/暂存 15 + 背景构图 10 + 两盘底板/格缝/外框 ~76
  -- + 卡片/操作/社交 ~95；逐格方块 ⇒ 每占用格 1 节点（拒绝合并以恢复单机逐格观感）。
  -- 430 是 render 软告警（旧双盘真机 live=721 已跑）；最坏棋盘格 972 → 预算 1000，真机单列。
  ok(e10 <= 470 and e16 <= 470, '⑫-1 空盘固定成本（pvp10/coop16 均 ≤470）', e10 .. '/' .. e16)
  ok(half10 <= 700 and full10 <= 900 and garb10 <= 800, '⑫-2 常规高堆 pvp10 ≤ 900（半盘/满盘/垃圾行）', half10 .. '/' .. full10 .. '/' .. garb10)
  ok(half16 <= 740 and full16 <= 1000 and garb16 <= 880, '⑫-3 常规高堆 coop16 ≤ 1000（半盘/满盘/垃圾行）', half16 .. '/' .. full16 .. '/' .. garb16)
  ok(chk10 <= 900 and chk16 <= 1000, '⑫-4 棋盘格最坏（每格异色）记录 ≤ 900/1000', chk10 .. '/' .. chk16)
  local _, _, _, il10 = measure(1, p, 10, 10, 'full')
  local _, _, _, il16 = measure(0, p8, 16, 10, 'checker')
  ok(il10 == 0 and il16 == 0, '⑫-5 高堆/最坏布局 lint 仍 0', il10 .. '/' .. il16)
  -- v691 逐格规则：满行同类色（垃圾行 5 行 × 10 列灰）= 50 个单格（与单机 200 格同一个观感），
  -- 每格 27.5×27.5；「同色最大矩形跨格合并」旧策略退役（它让方块变成整条色带、丢掉单机格缝高光）。
  local sgap = makeSnap { mode = 1, players = { 1, 2 }, noCells = true }
  for _, g in ipairs(sgap.groups) do g.piece = nil end
  for r = 16, 20 do for c = 1, 10 do sgap.boards[1].cells[r][c] = CFG.COL_GRAY end end
  local ngap = A.nodes(A.model(makeMatch { mode = 1, players = { 1, 2 } }, sgap, { selfId = 1, canvas = { 1600, 900 } }), { canvas = { 1600, 900 } })
  local gapBlocks = 0
  for i = 1, #ngap do
    if ngap[i].role == 'block' and ngap[i].layout == 'block1' then
      gapBlocks = gapBlocks + 1
      assert(near(ngap[i].size[1], 27.5) and near(ngap[i].size[2], 27.5), '逐格块应为 27.5×27.5: ' .. tostring(ngap[i].key))
    end
  end
  ok(gapBlocks == 50, '⑫-6 5×10 同色垃圾块 = 50 个逐格单块（不跨格合并）', gapBlocks)
  local gb = nodeByKey(ngap, 'arenaB1b16_1')
  ok(gb and near(gb.size[1], 27.5) and near(gb.size[2], 27.5) and gb.color == CFG.COL_GRAY
    and nodeByKey(ngap, 'arenaB1b20_10') ~= nil, '⑫-7 逐格垃圾块 27.5×27.5（r16c1 与 r20c10 均在）', gb and (gb.size[1] .. 'x' .. gb.size[2]))
  -- 网格只占格缝：任何 grid 节点与任何 block / ghost 节点都不相交（「网格别盖掉方块高光和边缘」机检）
  local gridHits = 0
  for i = 1, #ngap do
    local a = ngap[i]
    if a.role == 'grid' then
      for j = 1, #ngap do
        local b = ngap[j]
        if b.role == 'block' or b.role == 'ghost' then
          if overlapsRect(a.pos[1], a.pos[2], a.size[1], a.size[2], b.pos[1], b.pos[2], b.size[1], b.size[2]) > 0 then
            gridHits = gridHits + 1
          end
        end
      end
    end
  end
  ok(gridHits == 0, '⑫-8 格缝网格不压任何方块/投影格（相交对数 0）', gridHits)
end

-- =========================================================================
-- ⑬ 真实身份/提示文案/标记覆盖（2026-12-14 真实图 social-mobile-16-9 复核修复）
-- =========================================================================
do
  -- A. 占位名 'P<号>'（core_room.buildMatch 无真实昵称时 names[pid]='P<号>'）不得重复成 'P3 P3'
  local players = { 3, 4, 5, 6, 7, 8 }
  local pnames = {}
  for _, p in ipairs(players) do pnames[p] = 'P' .. p end
  local snap = makeSnap { mode = 1, players = players }
  snap.names = pnames
  local mt = makeMatch { mode = 1, players = players }
  mt.names = pnames
  local o = { canvas = { 1600, 900 }, selfId = 3,
    social = { now = 0, toasts = { { from = 4, msgId = 'steady', at = 0 }, { from = 3, msgId = 'nice', at = 0 } } } }
  local m = A.model(mt, snap, o)
  local n = A.nodes(m, o)
  ok(textOf(n, 'arenaCard1Names') == '▲P3 ★P4', '⑬-1 占位名 3v3 组1=▲P3 ★P4（不重复 P3 P3）', textOf(n, 'arenaCard1Names'))
  ok(textOf(n, 'arenaCard2Names') == '◎P5', '⑬-2 占位名单人组=◎P5', textOf(n, 'arenaCard2Names'))
  ok(textOf(n, 'arenaCard3Names') == '▲P6 ★P7' and textOf(n, 'arenaCard4Names') == '◎P8', '⑬-3 占位名 3v3 队2 组=▲P6 ★P7 / ◎P8', tostring(textOf(n, 'arenaCard3Names')) .. '/' .. tostring(textOf(n, 'arenaCard4Names')))
  ok(textOf(n, 'arenaCard1Title') == '第1组 · P34' and textOf(n, 'arenaCard2Title') == '第2组 · P5 · 全控', '⑬-4 组标题不受影响', tostring(textOf(n, 'arenaCard1Title')))
  -- 全屏不得出现 'P<n> P<n>' 重复（含 toast）
  local dupCount = 0
  for i = 1, #n do
    local tx = n[i].text
    if type(tx) == 'string' then
      local a, b = tx:match('P(%d+) P(%d+)')
      if a and a == b then dupCount = dupCount + 1 end
    end
  end
  ok(dupCount == 0, '⑬-5 占位名场景全屏无 P<n> P<n> 重复', dupCount)
  ok(textOf(n, 'socToast1T') == 'P4：稳住' and textOf(n, 'socToast2T') == 'P3：漂亮', '⑬-6 占位名 toast=P4：稳住 / P3：漂亮', tostring(textOf(n, 'socToast1T')) .. ' / ' .. tostring(textOf(n, 'socToast2T')))
  -- B. 真实昵称：有昵称显示 'P号 昵称'，无昵称只显示 P 号；混排/首尾空白/字符串键
  local sm2 = makeSnap { mode = 1, players = { 1, 2, 3, 4 } }
  local mt2 = makeMatch { mode = 1, players = { 1, 2, 3, 4 } }
  mt2.names = { [1] = ' 小明 ', [2] = ' P2 ' }
  sm2.names = mt2.names
  local o2 = { canvas = { 1600, 900 }, selfId = 1,
    social = { now = 0, toasts = { { from = 2, msgId = 'steady', at = 0 }, { from = 1, msgId = 'nice', at = 0 } } } }
  local n2 = A.nodes(A.model(mt2, sm2, o2), o2)
  ok(textOf(n2, 'arenaCard1Names') == '▲P1 小明 ★P2', '⑬-7 真实昵称+占位名混排：▲P1 小明 ★P2（去空白/占位不重复）', textOf(n2, 'arenaCard1Names'))
  ok(textOf(n2, 'arenaCard2Names') == '▲P3 ★P4', '⑬-8 另一组无昵称=▲P3 ★P4（不重复）', textOf(n2, 'arenaCard2Names'))
  ok(textOf(n2, 'socToast1T') == 'P2：稳住' and textOf(n2, 'socToast2T') == 'P1 小明：漂亮', '⑬-9 混排 toast：无昵称只 P 号 / 有昵称 P号 昵称', tostring(textOf(n2, 'socToast1T')) .. ' / ' .. tostring(textOf(n2, 'socToast2T')))
  -- 字符串键 names
  local mt3 = makeMatch { mode = 1, players = { 1, 2, 3, 4 } }
  mt3.names = { ['1'] = '阿花', [2] = 'P2' }
  local sm3 = makeSnap { mode = 1, players = { 1, 2, 3, 4 } }
  sm3.names = mt3.names
  local o3 = { canvas = { 1600, 900 }, selfId = 1, social = { now = 0 } }
  local n3 = A.nodes(A.model(mt3, sm3, o3), o3)
  ok(textOf(n3, 'arenaCard1Names') == '▲P1 阿花 ★P2', '⑬-10 字符串键昵称正常显示（阿花）', textOf(n3, 'arenaCard1Names'))
  -- 真实昵称截 4 字 + …（续 ④-2）
  local mt4 = makeMatch { mode = 1, players = { 1, 2, 3, 4 } }
  local o4 = { canvas = { 1600, 900 }, selfId = 1, social = { now = 0, toasts = { { from = 2, msgId = 'thanks', at = 0 } } } }
  local n4 = A.nodes(A.model(mt4, makeSnap { mode = 1, players = { 1, 2, 3, 4 } }, o4), o4)
  ok(textOf(n4, 'arenaCard1Names') == '▲P1 阿明 ★P2 小红小红…' and textOf(n4, 'socToast1T') == 'P2 小红小红…：谢谢救场', '⑬-11 真实长昵称截 4 字（卡面+toast 一致）', tostring(textOf(n4, 'arenaCard1Names')) .. ' / ' .. tostring(textOf(n4, 'socToast1T')))
  -- 占位名在 4v4 / coop8 / 3v3 mobile 真实布局同样不重复
  local s44 = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }
  local pn8 = {}; for p = 1, 8 do pn8[p] = 'P' .. p end
  s44.names = pn8
  local m44 = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }; m44.names = pn8
  local o44 = { canvas = { 1600, 900 }, selfId = 1, social = { now = 0 } }
  local n44 = A.nodes(A.model(m44, s44, o44), o44)
  ok(textOf(n44, 'arenaCard1Names') == '▲P1 ★P2' and textOf(n44, 'arenaCard2Names') == '▲P3 ★P4' and textOf(n44, 'arenaCard3Names') == '▲P5 ★P6' and textOf(n44, 'arenaCard4Names') == '▲P7 ★P8', '⑬-12 占位名 4v4 四组卡均无重复', tostring(textOf(n44, 'arenaCard1Names')) .. '|' .. tostring(textOf(n44, 'arenaCard3Names')))
  local sc8 = makeSnap { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }; sc8.names = pn8
  local mc8 = makeMatch { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 } }; mc8.names = pn8
  local o8 = { canvas = { 1600, 900 }, selfId = 2, social = { now = 0 } }
  local n8 = A.nodes(A.model(mc8, sc8, o8), o8)
  ok(textOf(n8, 'arenaCard1Names') == '▲P1 ★P2' and textOf(n8, 'arenaCard2Names') == '▲P3 ★P4' and textOf(n8, 'arenaCard3Names') == '▲P5 ★P6' and textOf(n8, 'arenaCard4Names') == '▲P7 ★P8', '⑬-13 占位名合作 8 人四组卡均无重复', tostring(textOf(n8, 'arenaCard4Names')))
  -- 6 人合作（3 组 P34/P56/P78，真实图 coop6-pc-21-9）
  local s6 = makeSnap { mode = 0, players = { 3, 4, 5, 6, 7, 8 } }
  local pn6 = {}; for _, p in ipairs({ 3, 4, 5, 6, 7, 8 }) do pn6[p] = 'P' .. p end
  s6.names = pn6
  local m6 = makeMatch { mode = 0, players = { 3, 4, 5, 6, 7, 8 } }; m6.names = pn6
  local o6 = { canvas = { 2100, 900 }, selfId = 3, social = { now = 0, follow = 1 } }
  local m6m = A.model(m6, s6, o6)
  local n6 = A.nodes(m6m, o6)
  ok(m6m.boards[1].cols == 14 and m6m.boards[2].cols == 10 and #m6m.groups == 4, '⑬-14 合作 6 人：3 组+AI / 14+10 列', #m6m.groups .. '/' .. m6m.boards[1].cols)
  ok(textOf(n6, 'arenaCard1Names') == '▲P3 ★P4' and textOf(n6, 'arenaCard2Names') == '▲P5 ★P6' and textOf(n6, 'arenaCard3Names') == '▲P7 ★P8', '⑬-15 合作 6 人三组卡无重复', tostring(textOf(n6, 'arenaCard1Names')) .. '|' .. tostring(textOf(n6, 'arenaCard3Names')))
  ok(#A.lint(n6, { canvas = { 2100, 900 } }) == 0, '⑬-16 合作 6 人 2100×900 lint 0', #A.lint(n6, { canvas = { 2100, 900 } }))
  -- C. 提示文案与真实 main 键位（scr_session.S.key：H→mark、R→confirm、Q→nextRound、1-6→emote）对齐
  local s33 = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local m33 = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local function hintOf(selfId, extra, cv, dev)
    local oo = { canvas = cv or { 1600, 900 }, device = dev or 'pc', selfId = selfId, social = { now = 0 } }
    for k, v in pairs(extra or {}) do oo[k] = v end
    local nn = A.nodes(A.model(m33, s33, oo), oo)
    return textOf(nn, 'socHintT'), nn
  end
  local hPc = hintOf(1)
  ok(hPc == '点灰键提醒搭档 · 点棋盘标记落点 · 按住 ↓ 加速 · 数字 1–6 发消息', '⑬-17 PC 参与者提示=真实键位与搭档提醒', tostring(hPc))
  ok(not hPc:find('按 M', 1, true) and not hPc:find('Enter', 1, true) and not hPc:find('Esc', 1, true), '⑬-18 PC 参与者提示不含未接线键 M/Enter/Esc', hPc)
  local hMark, nMark = hintOf(1, { social = { now = 0, markMode = true, aimCol = 4 } })
  ok(hMark == '标记模式：← → 选列（第 4 列）· 按 H 或 R 发送（也可点「标记」按钮）', '⑬-19 PC 标记态提示=H/R 发送 + 当前列', tostring(hMark))
  ok(not hMark:find('Enter', 1, true) and not hMark:find('Esc', 1, true), '⑬-20 PC 标记态提示不含 Enter/Esc', hMark)
  local hSpec = hintOf(9, { spectator = true })
  ok(hSpec == '观战中 · 点卡片或 ←→ 切关注 · 数字键 1-6 发快捷消息 · Q 申请下一局', '⑬-21 PC 观战提示=Q 申请下一局（非 N）', tostring(hSpec))
  ok(not hSpec:find(' N ', 1, true) and not hSpec:find('按 M', 1, true), '⑬-22 PC 观战提示不含 N/M', hSpec)
  local hMb = hintOf(1, nil, { 1280, 720 }, 'mobile')
  ok(hMb == '点灰键提醒搭档 · 点棋盘标记落点 · 按住加速连续下落', '⑬-23 手机参与者提示（提醒搭档/标记落点/加速）', tostring(hMb))
  local hMbMark = hintOf(1, { social = { now = 0, markMode = true, aimCol = 5 } }, { 1280, 720 }, 'mobile')
  ok(hMbMark == '标记模式：用左/右按钮选列（第 5 列）· 再点一次「标记」发送', '⑬-24 手机标记态提示（左/右按钮 + 再点标记）', tostring(hMbMark))
  local hMbSpec = hintOf(9, { spectator = true }, { 1280, 720 }, 'mobile')
  ok(hMbSpec == '观战中 · 点分组卡片关注 · 点快捷消息鼓励 · 点「申请下一局」', '⑬-25 手机观战提示', tostring(hMbSpec))
  -- 3v3/4v4/coop8 各场景提示一致且 lint 0（PC+手机）
  local hintBad, hintWhy = 0, ''
  for _, sc in ipairs({
    { mode = 1, players = { 1, 2, 3, 4, 5, 6 }, selfId = 1, spec = false },
    { mode = 1, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 7, spec = false },
    { mode = 0, players = { 1, 2, 3, 4, 5, 6, 7, 8 }, selfId = 2, spec = false },
    { mode = 1, players = { 1, 2, 3, 4, 5, 6 }, selfId = 9, spec = true },
  }) do
    local ss = makeSnap { mode = sc.mode, players = sc.players }
    local mm = makeMatch { mode = sc.mode, players = sc.players }
    for _, cv in ipairs({ { 1600, 900, 'pc' }, { 1280, 720, 'mobile' } }) do
      local oo = { canvas = { cv[1], cv[2] }, device = cv[3], selfId = sc.selfId, spectator = sc.spec, social = { now = 0 } }
      local nn, hh = A.nodes(A.model(mm, ss, oo), oo)
      local hx = textOf(nn, 'socHintT') or ''
      local issues = A.lint(nn, oo)
      if #issues > 0 or hx == '' then hintBad = hintBad + 1; hintWhy = hintWhy .. tostring(sc.mode) .. '/' .. cv[3] .. '/' .. tostring(sc.selfId) .. ':' .. tostring(issues[1]) .. ':' .. hx .. '; ' end
      if sc.spec and not hx:find('观战中', 1, true) then hintBad = hintBad + 1 end
      if (not sc.spec) and not hx:find('提醒搭档', 1, true) then hintBad = hintBad + 1 end
    end
  end
  ok(hintBad == 0, '⑬-26 3v3/4v4/coop8 × PC/手机 提示行完整且 lint 0', tostring(hintBad) .. ' ' .. hintWhy)
  -- D. 标记覆盖：层序/边界/队友盘/全场多枚/满列与顶行
  -- 层序：标记轮廓+签在 toast(80)，方块 board(30)，卡片 card(60)，按钮 touch(70)；标记必压在盘面上
  local oMk = { canvas = { 1600, 900 }, selfId = 5,
    social = { now = 0, markers = { { from = 6, board = 2, col = 4, at = 0 } } } }
  local mSp = makeSnap { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local mMt = makeMatch { mode = 1, players = { 1, 2, 3, 4, 5, 6 } }
  local mkM = A.model(mMt, mSp, oMk)
  local mkN = A.nodes(mkM, oMk)
  ok(#mkM.markers == 1 and mkM.markers[1].from == 6 and mkM.markers[1].board == 2 and mkM.markers[1].row == 19, '⑬-27 队2 队员（P6）在盘2 的标记被 P5 看到（自动落点 r19：col4 底行已占）', mkM.markers[1] and (mkM.markers[1].board .. '/' .. mkM.markers[1].row))
  local mkOut, mkTag = nil, nil
  for i = 1, #mkN do
    local nd = mkN[i]
    if nd.role == 'marker' and tostring(nd.key):find('^socMark6_2_4_19') then mkOut = nd end
    if nd.role == 'markerTag' and tostring(nd.key):find('^socMark6_2_4_19Tag') then mkTag = nd end
  end
  ok(mkOut ~= nil and mkTag ~= nil, '⑬-28 盘2 标记轮廓+来源签节点生成')
  local layers = { LAY.order('toast'), LAY.order('touch'), LAY.order('card'), LAY.order('board') }
  ok(layers[1] > layers[2] and layers[2] > layers[3] and layers[3] > layers[4], '⑬-29 层序 toast>touch>card>board', table.concat(layers, '>'))
  ok(mkOut and mkOut.layer == 'toast' and mkTag and mkTag.layer == 'toast', '⑬-30 标记节点层=toast（压在方块/卡片/按钮之上）', tostring(mkOut and mkOut.layer))
  local blkLayer, padLayer = nil, nil
  for i = 1, #mkN do
    if mkN[i].role == 'block' and not blkLayer then blkLayer = mkN[i].layer end
    if mkN[i].role == 'pad' and not padLayer then padLayer = mkN[i].layer end
  end
  ok(blkLayer == 'board' and padLayer == 'touch', '⑬-31 方块=board / 按钮=touch（标记层更高）', tostring(blkLayer) .. '/' .. tostring(padLayer))
  -- 盘2 组色：P6 属队2 第2组 colorIdx=2 ⇒ 橙；轮廓=组色压墨、签底=组色压墨
  ok(mkM.markers[1].color == CFG.COL_ORANGE, '⑬-32 盘2 标记组色=P6 组2 橙', mkM.markers[1].color)
  ok(mkOut and mkOut.color == VA.mix(CFG.COL_ORANGE, CFG.THEME.textMain, 0.16), '⑬-33 盘2 标记轮廓=橙压墨', mkOut and mkOut.color)
  -- 边缘列：col1 / col12 的签夹在盘内；顶行(row1) 签改贴下方；底行上方
  for _, col in ipairs({ 1, 12 }) do
    local oE = { canvas = { 1600, 900 }, selfId = 1, social = { now = 0, markers = { { from = 1, board = 1, col = col, at = 0 } } } }
    local nE = A.nodes(A.model(mMt, mSp, oE), oE)
    local brE = A.layout(A.model(mMt, mSp, oE), oE).boardRects[1]
    local inside = true
    for _, nd in ipairs(byPrefix(nE, 'socMark1_1_' .. col .. '_' .. (col == 1 and 20 or 20) .. 'Tag')) do
      local x0, x1 = nd.pos[1] - nd.size[1] / 2, nd.pos[1] + nd.size[1] / 2
      if x0 < brE.left - 1 or x1 > brE.right + 1 then inside = false end
    end
    ok(inside, '⑬-34 边缘列 col' .. col .. ' 来源签夹在盘内', col)
  end
  local oRow1 = { canvas = { 1600, 900 }, selfId = 1, social = { now = 0, markers = { { from = 1, board = 1, col = 4, row = 1, at = 0 } } } }
  local mRow1 = A.model(mMt, mSp, oRow1)
  local nRow1 = A.nodes(mRow1, oRow1)
  local brR = A.layout(mRow1, oRow1).boardRects[1]
  local cellY1 = brR.top - 0.5 * brR.pitch
  local tagR = nodeByKey(nRow1, 'socMark1_1_4_1TagT')
  ok(mRow1.markers[1].row == 1 and tagR and tagR.pos[2] < cellY1, '⑬-35 顶行(row1) 来源签改贴目标格下方（不越出盘顶）', tagR and tagR.pos[2])
  -- 全场 4 枚标记全部绘制（4×8 节点）且互不吞掉
  local four = {
    { from = 1, board = 1, col = 2, at = 0.1 }, { from = 2, board = 1, col = 3, at = 0.2 },
    { from = 3, board = 1, col = 5, at = 0.3 }, { from = 4, board = 1, col = 6, at = 0.4 },
  }
  local o4m = { canvas = { 1600, 900 }, selfId = 1, social = { now = 0.5, markers = four } }
  local m4m = A.model(mMt, mSp, o4m)
  local n4m = A.nodes(m4m, o4m)
  local outCount, tagCount = 0, 0
  for i = 1, #n4m do
    if n4m[i].role == 'marker' then outCount = outCount + 1 end
    if n4m[i].role == 'markerTag' then tagCount = tagCount + 1 end
  end
  ok(#m4m.markers == 4 and outCount == 16 and tagCount == 16, '⑬-36 4 枚标记全部绘制（轮廓 16 + 签 16 节点）', outCount .. '/' .. tagCount)
  -- 满列落点 row1 时轮廓仍压在堆叠块之上（层 toast > board）
  local sFull = makeSnap { mode = 1, players = { 1, 2 } }
  for rr = 1, 20 do sFull.boards[1].cells[rr][5] = CFG.COL_GRAY end
  for _, g in ipairs(sFull.groups) do g.piece = nil end
  local oFull = { canvas = { 1600, 900 }, selfId = 1, social = { now = 0, markers = { { from = 1, board = 1, col = 5, at = 0 } } } }
  local mFull = A.model(makeMatch { mode = 1, players = { 1, 2 } }, sFull, oFull)
  local nFull = A.nodes(mFull, oFull)
  local oFullNode = nodeByKey(nFull, 'socMark1_1_5_1T')
  local blkFull = nodeByKey(nFull, 'arenaB1b1_5')
  ok(mFull.markers[1].row == 1 and oFullNode and blkFull and oFullNode.layer == 'toast' and blkFull.layer == 'board', '⑬-37 满列标记(row1) 压在灰块之上（toast>board）', mFull.markers[1].row)
  -- E. 控制器：真实 main 键序列（H→←→→R 发送；Q 仅观战；V 参与者不消费/观战退出；数字键）
  local nowT = 0
  local sent, inputs, leaves, hints = {}, {}, {}, {}
  local SS = SSM.new { view = A, now = function() return nowT end,
    send = function(e) sent[#sent + 1] = e; return true end,
    onInput = function(a) inputs[#inputs + 1] = a end,
    onLeave = function(k) leaves[#leaves + 1] = k end,
    onHint = function(m) hints[#hints + 1] = m end }
  SS.setCanvas(1600, 900); SS.setDevice('pc')
  SS.setMatch(mMt, mSp, { selfId = 1, spectator = false })
  nowT = 5
  ok(SS.onKey('mark') == true and SS.state().markMode == true, '⑬-38 H（help→mark）进入标记模式')
  ok(SS.onKey('left') == true and SS.state().aimCol == 5, '⑬-39 标记态 ← 瞄准 6→5（不发给 arena）', #inputs)
  ok(SS.onKey('right') == true and SS.state().aimCol == 6, '⑬-40 标记态 → 瞄准 5→6', #inputs)
  ok(SS.onKey('left') == true and SS.onKey('left') == true and SS.state().aimCol == 4, '⑬-41 再 ←← 到第 4 列', SS.state().aimCol)
  ok(SS.onKey('rot') == false and #inputs == 0, '⑬-42 标记态 rot 不消费（交 main→arena，不改瞄准）')
  ok(SS.onKey('confirm') == true and #sent == 1 and sent[1].type == 'mark' and sent[1].col == 4 and SS.state().markMode == false, '⑬-43 R（restart→confirm）发送标记 col4 并退出标记态', sent[1] and sent[1].col)
  local sentN = #sent
  ok(SS.onKey('confirm') == false and #sent == sentN, '⑬-44 非标记态 R 不消费不发送（交 main 无动作）')
  nowT = 10
  ok(SS.onKey('emote3') == true and sent[#sent].type == 'emote' and sent[#sent].msgId == 'nice', '⑬-45 数字键 3 → 发漂亮')
  ok(SS.onKey('nextRound') == false and SS.onKey('back') == false, '⑬-46 参与者 Q/V 不消费（V 由 main 调 room.leaveMatch）')
  SS.setMatch(mMt, mSp, { selfId = 9, spectator = true })
  sent, leaves = {}, {}
  nowT = 20
  ok(SS.onKey('nextRound') == true and sent[1] and sent[1].type == 'nextRound' and sent[1].on == true, '⑬-47 观战 Q（settle→nextRound）申请下一局', sent[1] and sent[1].type)
  ok(SS.onKey('back') == true and #leaves == 1 and leaves[1] == 'exitSpectate', '⑬-48 观战 V（back）退出观战（onLeave exitSpectate）')
  ok(SS.onKey('left') == true and SS.state().follow ~= nil, '⑬-49 观战 ← 切到首个关注组', tostring(SS.state().follow))
end

-- 真正通过视图的按下、滑出和抬起回调；只调 activate 无法发现黏键和丢失权限。
do
  local t, inputs = 0, {}
  local kit = CFG.NUM.UI_KIT
  local s = SSM.new { view=A, now=function() return t end,
    repeatDelay=kit.HOLD_DELAY, repeatRate=kit.HOLD_RATE,
    onInput=function(a) inputs[#inputs+1]=a return true end }
  local seed = {mode=1, players={1,2,3,4,5,6}}
  local match, snap = makeMatch(seed), makeSnap(seed)
  s.setDevice('mobile'); s.setCanvas(1280,720)
  s.setMatch(match,snap,{selfId=1,spectator=false})
  local n = s.nodes()
  local h = nodeByKey(n,'arenaPadHit_left')
  local l, r = nodeByKey(n,'arenaPad_leftIcon'), nodeByKey(n,'arenaPad_rightIcon')
  ok(l and r and l.image.s=='triangle' and r.image.s=='triangle' and l.rot==90 and r.rot==-90,
    '⑭-1 真机方向键用左右三角图元')
  ok(h and h.on.CursorExit and not h.on.CursorClick and not nodeByKey(n,'arenaPadHit_hold2'),
    '⑭-2 行动手不显示存取热区，按住键不重复派发 click')
  h.on.CursorDown(); t=kit.HOLD_DELAY-0.001; s.tick()
  ok(#inputs==1 and inputs[1]=='left', '⑭-3 首次按下立即走一步，等待期间不重发')
  t=t+0.002; s.tick(); t=t+kit.HOLD_RATE; s.tick()
  ok(#inputs==3 and inputs[3]=='left', '⑭-4 连发读单机间隔')
  h.on.CursorExit(); h.on.CursorUp(); t=t+1; s.tick()
  ok(#inputs==4 and inputs[4]=='leftUp' and not next(s.state().pressed), '⑭-5 滑出松手一次，迟到抬起不重复')
  h.on.CursorDown(); s.setMatch(match,snap,{selfId=2,spectator=false}); s.tick()
  ok(#inputs==6 and inputs[6]=='leftUp' and not next(s.state().pressed), '⑭-6 失去移动权限即清除按住')
  n=s.nodes(); nodeByKey(n,'arenaPadHit_hold2').on.CursorClick(); nodeByKey(n,'arenaPadHit_rot2').on.CursorClick()
  ok(#inputs==8 and inputs[7]=='hold' and inputs[8]=='rot', '⑭-7 两个镜像键各派发一次规范动作')
  s.setMatch(match,snap,{selfId=1,spectator=false}); h.on.CursorDown(); s.resetSocial(); t=t+1; s.tick()
  ok(#inputs==9 and not next(s.state().pressed), '⑭-8 离开旧局不向新局补发按键')
end

-- 同队多组也只能搭档互喊。7 个码逐项从真实手机热区出发，不能混入游戏输入或标记。
do
  local t, inputs, sent, cues = 0, 0, {}, 0
  local o = {mode=0, players={1,2,3,4}}
  local m,snap=makeMatch(o),makeSnap(o)
  local function client(pid)
    local s = SSM.new{view=A, now=function() return t end,
      onInput=function() inputs=inputs+1 end,
      cue=function(id) if id=='partner' then cues=cues+1 end end,
      sendWire=function(...) sent[#sent+1]={...} return true end}
    s.setDevice('mobile'); s.setCanvas(1280,720)
    s.setMatch(m,snap,{selfId=pid,spectator=pid==9})
    return s
  end
  local a,b,c,watch=client(1),client(2),client(3),client(9)
  for code, key in ipairs({'left','right','soft','hard','rot','hold','skill'}) do
    local from,to = code<5 and b or a,code<5 and a or b
    local id = from.selfNo()
    local hit=nodeByKey(from.nodes(),'arenaPingHit_'..key)
    assert(hit and hit.on.CursorClick,key)
    hit.on.CursorClick(); hit.on.CursorClick()
    local p=sent[code]
    ok(inputs==0 and #sent==code and p[1]==53 and p[2]==1 and p[3]==0 and p[4]==code and p[5]==34 and p[6]==2, key..' 仅一条零列消息')
    ok(not c.ingestWire(69,id,1,0,code,34) and not watch.ingestWire(69,id,1,0,code,34),key..' 别组和观战者不收')
    ok(not to.ingestWire(69,id,1,0,code,33) and not to.ingestWire(69,id,1,0,code,66),key..' 拒绝旧轮和其他场次')
    ok(to.ingestWire(69,id,1,0,code,34) and not to.ingestWire(69,id,1,0,code,34)
      and cues==code and #to.model().markers==0,key..' 搭档响一次，不留落点')
    t=t+1.3
  end
  ok(not a.activate('arena.ping.left') and not watch.activate('arena.ping.skill'), '本人有权限或观战不代传')
end

print(string.format('\ncourt_v14: %d passed, %d failed', pass, fail))
if fail > 0 then os.exit(1) end
