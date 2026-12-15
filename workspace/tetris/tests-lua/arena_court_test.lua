-- v14 court × 真实 core_arena 快照 接线冒烟（不 mock snapshot）
local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(p) return assert(loadfile(ROOT .. '/' .. p))() end
local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local VS = load('lua/tetris/view_social.lua')
local VA = load('lua/tetris/view_arena.lua')
local SSM = load('lua/tetris/scr_social.lua')
local P_MOD = load('lua/tetris/core_pieces.lua')
local BM = load('lua/tetris/core_board.lua')
local RNG = load('lua/tetris/core_rng.lua')
local SK = load('lua/tetris/core_mp_skill.lua')
local AB = load('lua/tetris/core_arena_board.lua')
local ARENA = load('lua/tetris/core_arena.lua')
local VBM = load('lua/tetris/view_board.lua')
local VPM = load('lua/tetris/view_preview.lua')
local VSM = load('lua/tetris/view_skill.lua')
local VFXM = load('lua/tetris/view_fx.lua')
local VHM = load('lua/tetris/view_hud.lua')
local AR = ARENA.new { pieces = P_MOD.new { shapes = CFG.SHAPES, cols = CFG.COLS },
  boardModule = BM, rngModule = RNG, skill = SK, arenaBoard = AB, num = CFG.NUM,
  garbageColor = CFG.COL_GRAY, seed = 20261214, matchSeconds = 120, aiLevel = 2 }
local KITI = VKIT.new { layers = LAY }
local A = VA.new { config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY, social = VS,
  board = VBM, preview = VPM, skill = VSM, fx = VFXM, hud = VHM }
local NAMES = { [1]='阿明',[2]='小红',[3]='张三',[4]='李四',[5]='王五',[6]='赵六',[7]='钱七',[8]='孙八' }
local pass, fail = 0, 0
local function ok(c, n, e) if c then pass = pass + 1 else fail = fail + 1; print('FAIL ' .. n .. ' :: ' .. tostring(e)) end end
local function run(name, mode, players, cols2, follow, spectator)
  local match = { id = 1, round = 1, mode = mode, host = players[1], players = players,
    names = NAMES, ready = {}, left = 0, stage = 'RUN', matchSeconds = 120 }
  local okb, why = AR:begin(match)
  ok(okb == true, name .. ' begin', why)
  -- 让引擎跑几步：输入一些动作 + AI 重力，产生真实盘面/活动块/充能
  for step = 1, 40 do
    if step % 4 == 0 then for _, p in ipairs(players) do AR:input(p, 'soft', nil, { matchId = 1, round = 1 }) end end
    if step % 9 == 0 then AR:input(players[1], 'hard', nil, { matchId = 1, round = 1 }) end
    if step % 11 == 0 and mode == 1 then
      local rot = players[2] and players[2] or players[1]
      AR:input(rot, 'rot', nil, { matchId = 1, round = 1 })
    end
    assert(AR:step(1 / 15), name .. ' step ' .. step)
  end
  local snap = AR:snapshot()
  ok(snap ~= nil, name .. ' snapshot', snap)
  local o = { canvas = { 1600, 900 }, device = 'pc', selfId = spectator and 16 or players[1], spectator = spectator,
    social = { now = 0, follow = follow } }
  local m = A.model(match, snap, o)
  local nodes, hits = A.nodes(m, o)
  local issues = A.lint(nodes, o)
  local blocks, grids = 0, 0
  for i = 1, #nodes do
    if nodes[i].role == 'block' then blocks = blocks + 1 end
    if nodes[i].role == 'grid' then grids = grids + 1 end
  end
  local bad = {}
  for i = 1, math.min(4, #issues) do bad[#bad + 1] = issues[i].code .. ':' .. issues[i].key end
  print(string.format('AUDSMOKE %-10s groups=%d boards=%dx%d/%dx%d blocks=%d grids=%d nodes=%d hits=%d issues=%d myRole=%s pad=%d %s',
    name, #m.groups, m.boards[1].cols, m.boards[1].rows, m.boards[2].cols, m.boards[2].rows,
    blocks, grids, #nodes, #hits, #issues, tostring(m.myRole), #m.padActions, table.concat(bad, ';')))
  ok(#issues == 0, name .. ' lint 0', table.concat(bad, ';'))
  ok(#hits >= 10, name .. ' hits', #hits)
  ok(#m.groups == #snap.groups, name .. ' groups 对齐', #m.groups)
  ok(m.boards[2].cols == cols2, name .. ' 对手盘列数', m.boards[2].cols)
  ok((#m.padActions == 0) == spectator, name .. ' 仅参赛者显示操作区', #m.padActions)
  -- 真实快照的卡片/棋盘必出：组卡数与节点块数 > 0
  local cardTitles = 0
  for i = 1, #nodes do
    local k = tostring(nodes[i].key)
    if k:sub(1, 9) == 'arenaCard' and k:sub(-5) == 'Title' then cardTitles = cardTitles + 1 end
  end
  ok(cardTitles == #m.groups, name .. ' 卡片数=组数', cardTitles)
  ok(blocks >= 1, name .. ' 真实活动块/堆叠合并块 >=1', blocks)
  -- 用真实快照过控制器：发消息/标记/观战关注均通
  local nowT = 0
  local sent = {}
  local SS = SSM.new { view = A, now = function() return nowT end,
    send = function(evt) sent[#sent + 1] = evt; return true end }
  SS.setCanvas(1600, 900); SS.setDevice('pc')
  SS.setMatch(match, snap, { selfId = o.selfId, spectator = spectator })
  if spectator then
    local gid = nil
    for _, g in ipairs(m.groups) do if not g.isAI then gid = g.id break end end
    ok(gid and SS.toggleFollow(gid) == true and SS.model().follow == gid, name .. ' 观战关注真实组', gid)
    ok(SS.toggleNextRound() == true and sent[#sent].type == 'nextRound', name .. ' 观战申请下一局', #sent)
  else
    SS.onKey('mark')
    nowT = 5
    local okm = SS.sendMarker(3)
    ok(okm == true and sent[#sent].type == 'mark' and sent[#sent].board == m.myBoard and sent[#sent].round == 1, name .. ' 真实快照下落点发送', sent[#sent] and sent[#sent].type)
  end
  nowT = 10
  ok(SS.sendEmote('nice') == true and sent[#sent].type == 'emote', name .. ' 情绪消息', #sent)
  local sn = SS.nodes({ canvas = { 1600, 900 } })
  local i2 = A.lint(sn, { canvas = { 1600, 900 } })
  ok(#i2 == 0, name .. ' 控制器出屏 lint 0', #i2)
  AR:finish()
end
run('coop2', 0, { 1, 2 }, 10, nil, false)
run('coop8', 0, { 1, 2, 3, 4, 5, 6, 7, 8 }, 10, 2, true)
run('pvp1v1', 1, { 1, 2 }, 10, 1, true)
run('pvp3v3', 1, { 1, 2, 3, 4, 5, 6 }, 12, 2, true)
run('pvp4v4', 1, { 1, 2, 3, 4, 5, 6, 7, 8 }, 12, 3, false)
print(string.format('\narena_court: %d passed, %d failed', pass, fail))
if fail > 0 then os.exit(1) end
