--[[==========================================================================
 .scratch/mp-proto/render/mp_lobby2.lua —— task-A 出图场景：多人开局大厅四屏
 SPEC: 'vote'（投票：两张模式卡 + 5/8 票 + 还剩 12 秒）
       'seat'（分配位置·对抗：蓝红两列各两对，P56 两人齐 / P78 空位 + 自己那一槽高亮 + 观战席）
       'ready'（准备·合作：4 对按对列角色，前 3 对已准备）
       'count'（倒计时·对抗：大字 3 + 环形进度 + 分组摘要）
 依赖（assemble.mjs 内联）：CFG / LAY / KIT / SEAT / LOBBY / COMMON / PLT / RND
 坐标：中心原点、y 向上（mp_common 口径）。卡几何/文案全部来自真模块 view_lobby（不手画）。

 场景职责边界（别把这些搬进 view_lobby）：
   · 背景（浅底 + 角落柔云）—— 走 mp_common.background（与 task-1/2/3 同一块底）
   · 数据帧 —— 用 **core_seatwire 的 packState/packSeat 真打包**再 decode，和真机同一条链
   · 大厅四屏的节点 —— 全部由 view_lobby.screen 产出；这里只决定「哪一帧 + 什么上下文」
 SPEC 切换只改数据与上下文，不改任何几何。
==========================================================================]]
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__

local W, H, R = 1600, 900, nil
local PT, RD, C, LB

-- 造帧：真走 core_seatwire 打包 → decode（出图与 L0 测试同一条数据链）
local function mkFrame(t)
  t = t or {}
  local slots = t.slots or { 0, 0, 0, 0, 0, 0, 0, 0 }
  local stage = t.stage or 1
  local ver = t.version or 0
  local sint = SEAT.packState {
    stage = stage, mode = t.mode or 0, coopVotes = t.coop or 0, pvpVotes = t.pvp or 0,
    players = t.players or 0, readyMask = t.ready or 0, secondsLeft = t.left or 0, version = ver,
  }
  local lo = SEAT.packSeat { slot0 = slots[1] or 0, slot1 = slots[2] or 0, slot2 = slots[3] or 0,
    slot3 = slots[4] or 0, stage = stage, version = ver, half = 0 }
  local hi = SEAT.packSeat { slot0 = slots[5] or 0, slot1 = slots[6] or 0, slot2 = slots[7] or 0,
    slot3 = slots[8] or 0, stage = stage, version = ver, half = 1 }
  return SEAT.decode(sint, lo, hi)
end

local FULL = { 1, 2, 3, 4, 5, 6, 7, 8 }
-- 四种 SPEC 的数据与上下文（几何不随 SPEC 改）
local CASE = {
  vote = {
    mode = 'coop',
    frame = { stage = 1, slots = FULL, players = 8, coop = 5, pvp = 3, left = 12, version = 7 },
    -- 调用方显式传 myVote（本地已投合作）⇒ 合作卡上出现「你的选择」；不传就整块不画（判据见测试 ⑥-1）
    o = { playerNo = 3, activePairs = 4, myVote = 0 },
  },
  seat = {
    mode = 'pvp',
    frame = { stage = 2, mode = 1, slots = { 1, 2, 3, 4, 5, 6, 0, 0 }, players = 6,
      coop = 2, pvp = 5, left = 22, version = 8 },
    o = { playerNo = 3, teamOfPair = { 0, 0, 1, 1 }, activePairs = 4, hints = nil },
  },
  ready = {
    mode = 'coop',
    frame = { stage = 3, slots = FULL, players = 8, ready = 7, left = 45, version = 9,
      coop = 6, pvp = 2 },
    o = { playerNo = 3, activePairs = 4 },
  },
  count = {
    mode = 'pvp',
    frame = { stage = 4, mode = 1, slots = FULL, players = 8, ready = 15, left = 3,
      version = 10, coop = 3, pvp = 5 },
    o = { playerNo = 3, teamOfPair = { 0, 0, 1, 1 }, activePairs = 4 },
  },
}

local function build()
  local cs = CASE[SPEC]
  if not cs then error('mp_lobby2: 未知 SPEC ' .. tostring(SPEC)) end
  PT = PLT.new { game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } }
  RD = RND.new { platform = PT, layers = LAY, log = function() end }
  C = COMMON.new { W = W, H = H, mode = cs.mode, render = RD }
  LB = LOBBY.new { config = CFG, layers = LAY, kit = KIT.new { layers = LAY }, copy = CFG.COPY }

  C.background()                        -- 浅底 + 两颗角落柔云（与 task-1/2/3 同一块底）
  local model = LB.model(mkFrame(cs.frame), cs.o)
  C.push(LB.screen(model, { canvas = { W, H }, device = 'pc', myVote = cs.o.myVote }))
  return C.commit()
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_lobby2: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('MP_LOBBY2_ERR :: ' .. tostring(errB)) end
end

function OnUpdate(dt) end
function OnDestroy() end
