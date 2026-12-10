--[[==========================================================================
 .scratch/mp-proto/render/mp_flow.lua —— v1.3 大厅流程出图（VOTE → 位置/准备 → 倒计时）
 ----------------------------------------------------------------------------
 设计真源 = 用户 2026-12-10 五张批注图（见 docs/HANDOFF-20261210-mp-playtest-fails.md 上一轮）：
   · 选择位置/准备合并成同一屏：合作 = 两张角色卡（★旋转手/▲行动手，圆角高亮、只写 P 号）；
     1v1 = 服务端自动分座，屏上只画「蓝队 P1 VS 红队 P2 + 准备」；多队 = 两列队伍 + 顶部 X/Y 队已准备。
   · 所有高亮都是圆角胶囊填充，不画方形选中框。
 本场景只决定「哪一帧 + 谁是谁」；几何/文案/三态全部来自真模块 view_lobby.lua。
 SPEC（= shot-flow.mjs 的 matrix 第一列）见下方 CASE。
 自检行 MP_FLOW_AUDIT：节点数 / 阶段 / 已准备计数 / me.seatLabel（图好看但场景没跑对时能当场发现）。
==========================================================================]]
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__

local W, H, R = 1600, 900, nil
local PT, RD, C, LB

local function mkFrame(t)
  t = t or {}
  local slots = t.slots or { 0, 0, 0, 0, 0, 0, 0, 0 }
  local stage = t.stage or 1
  local ver = t.version or 0
  local rs = t.readySlots or 0
  local sint = SEAT.packState {
    stage = stage, mode = t.mode or 0, coopVotes = t.coop or 0, pvpVotes = t.pvp or 0,
    players = t.players or 0, readyMask = t.ready or 0, secondsLeft = t.left or 0, version = ver,
  }
  local lo = SEAT.packSeat { slot0 = slots[1] or 0, slot1 = slots[2] or 0, slot2 = slots[3] or 0,
    slot3 = slots[4] or 0, stage = stage, version = ver, half = 0, ready = rs & 0xF }
  local hi = SEAT.packSeat { slot0 = slots[5] or 0, slot1 = slots[6] or 0, slot2 = slots[7] or 0,
    slot3 = slots[8] or 0, stage = stage, version = ver, half = 1, ready = (rs >> 4) & 0xF }
  return SEAT.decode(sint, lo, hi)
end

local CASE = {
  -- ① 投票（2 人：1v1 可投；合作/对抗各 1 票）
  ['vote-2p'] = {
    frame = { stage = 1, players = 2, coop = 1, pvp = 1, left = 14, version = 3 },
    o = { playerNo = 1, activePairs = 1, myVote = 1 },
  },
  -- ② 合作 2 人：自己（P1）已认领 ★旋转手，另一张角色卡还空着 ⇒ 按钮是「等待队友入座」
  ['seat-coop-2p'] = {
    frame = { stage = 2, mode = 0, players = 2, slots = { 1, 0 }, left = 24, version = 8, coop = 2 },
    o = { playerNo = 1, activePairs = 1 },
  },
  -- ③ 合作 2 人：两人已入座、队友已准备（★ P1 未准备 / ▲ P2 已准备）⇒ 按钮「我准备好了」
  ['seat-coop-ready'] = {
    frame = { stage = 3, mode = 0, players = 2, slots = { 1, 2 }, readySlots = 0x2,
      left = 52, version = 10, coop = 2 },
    o = { playerNo = 1, activePairs = 1 },
  },
  -- ④ 1v1 对抗 2 人：服务端自动分座（蓝队 P1 / 红队 P2），本屏不出现选座
  ['seat-pvp-1v1'] = {
    frame = { stage = 3, mode = 1, players = 2, slots = { 1, 1, 2, 2 }, left = 50,
      version = 12, pvp = 2 },
    o = { playerNo = 1, activePairs = 2 },
  },
  -- ⑤ 多队 4 人（2v2 假设图）：两列队伍 + 顶部「X/Y 队已准备」
  ['seat-teams-4p'] = {
    frame = { stage = 3, mode = 1, players = 4, slots = { 1, 2, 3, 4 }, readySlots = 0x3,
      left = 30, version = 14, pvp = 4 },
    o = { playerNo = 1, activePairs = 2, teamOfPair = { 0, 1, 0, 0 } },
  },
  -- ⑥ 倒计时（合作 2 人，全员就绪）
  ['count-2p'] = {
    frame = { stage = 4, mode = 0, players = 2, slots = { 1, 2 }, readySlots = 0x3,
      ready = 1, left = 3, version = 16, coop = 2 },
    o = { playerNo = 1, activePairs = 1 },
  },
}

local function build()
  local cs = CASE[SPEC]
  if not cs then error('mp_flow: 未知 SPEC ' .. tostring(SPEC)) end
  PT = PLT.new { game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } }
  RD = RND.new { platform = PT, layers = LAY, log = function() end }
  C = COMMON.new { W = W, H = H, mode = 'coop', render = RD }
  LB = LOBBY.new { config = CFG, layers = LAY, kit = KIT.new { layers = LAY }, copy = CFG.COPY }
  local frame = mkFrame(cs.frame)
  local model = LB.model(frame, cs.o)
  local nodes = LB.screen(model, {
    canvas = { W, H }, device = cs.device or 'pc', myVote = cs.o.myVote,
    focus = cs.o.focus, hover = cs.o.hover, press = cs.o.press,
  })
  print(string.format('MP_FLOW_AUDIT :: spec=%s stage=%s mode=%d nodes=%d teams=%d/%d persons=%d/%d label=%s',
    SPEC, tostring(model.stageName), model.mode, #nodes,
    model.readyTeams or 0, model.activePairs or 0,
    model.readyPersons or 0, model.activePersons or 0,
    tostring(model.me and model.me.seatLabel)))
  C.background()
  C.push(nodes)
  return C.commit()
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_flow: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('MP_FLOW_ERR :: build 失败 ' .. tostring(errB)) end
end

function OnUpdate(dt) end
function OnDestroy() end
