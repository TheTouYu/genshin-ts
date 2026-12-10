--[[==========================================================================
 .scratch/mp-proto/render/mp_vote.lua —— L2 出图场景：回大厅双方确认面板（view_mpvote v1.0）
 ----------------------------------------------------------------------------
 SPEC：vote-ask = 对方发起（[拒绝][同意]）；vote-wait = 我方发起（[取消请求]）。
 只验证「面板浮在对局屏之上、文案/按钮/热区位置正确」，不验交互（L0 已覆盖）。
 自检 MP_VOTE_AUDIT：节点数 / 热区数 / lint 零问题。
==========================================================================]]
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__

local W, H, R = 1600, 900, nil
local PT, RD, C, MV

local CASE = {
  ['vote-ask'] = { model = { mode = 'ask' } },
  ['vote-wait'] = { model = { mode = 'wait' } },
  -- v2.3：16 人局的「同意/拒绝实时人数」——同意 7 · 拒绝 3 / 共 16
  ['vote-ask-16'] = { model = { mode = 'ask', progress = { agree = 7, reject = 3, total = 16 } } },
}

local function build()
  local cs = CASE[SPEC]
  if not cs then error('mp_vote: 未知 SPEC ' .. tostring(SPEC)) end
  PT = PLT.new { game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } }
  RD = RND.new { platform = PT, layers = LAY, log = function() end }
  C = COMMON.new { W = W, H = H, mode = 'coop', render = RD }
  -- 注意：局部变量不能叫 VOTE —— 会遮蔽注入的全局模块 VOTE，导致 VOTE.new 取到 nil。
  MV = VOTE.new { config = CFG, layers = LAY, copy = CFG.COPY }

  -- 背景：一屏对局态（两盘 + 顶栏），让「面板压在最上层」这件事可被肉眼核验
  C.background()
  local L = C.layout { playerCols = 10 }
  C.board(L.ax0, L.plCols, C.theme.frame, L)
  C.board(L.bx0, L.aiCols, CFG.MODE_THEME['ai-battle'].frame, L)
  C.topBar(L, { mp = true, clock = '对局中 · 1:23' })

  local nodes = MV.panel(cs.model, {
    canvas = { W, H }, device = (W >= 1500) and 'pc' or 'mobile',
  })
  local issues = MV.lint(nodes, { canvas = { W, H } })
  local hits = 0
  for i = 1, #nodes do if nodes[i].tpl == 'hit' then hits = hits + 1 end end
  print(string.format('MP_VOTE_AUDIT :: spec=%s n=%d hits=%d issues=%d %s', SPEC, #nodes,
    hits, #issues, (#issues > 0) and (issues[1].code .. ':' .. tostring(issues[1].key)) or ''))
  -- 调试锚：条/标题/hint 的真实坐标（排查「条比文字低一截」用）
  for i = 1, #nodes do
    local n = nodes[i]
    if n.key == 'mpVoteBarB' or n.key == 'mpVoteTitle' or n.key == 'mpVoteHint'
      or n.key == 'mpVoteBtnYesB' then
      print(string.format('MP_VOTE_NODE %s pos=%.1f,%.1f size=%.1f,%.1f layer=%s',
        n.key, n.pos[1], n.pos[2], n.size[1], n.size[2], tostring(n.layer)))
    end
  end
  C.push(nodes)
  return C.commit()
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_vote: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('MP_VOTE_ERR :: build 失败 ' .. tostring(errB)) end
end

function OnUpdate(dt) end
function OnDestroy() end
