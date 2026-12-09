--[[==========================================================================
 .scratch/mp-proto/render/mp_lobby4.lua —— T14 大厅出图：P2/P3/P5/P6/P7/P8 修复前后对比
 ----------------------------------------------------------------------------
 SPEC（= shot-lobby4.mjs 的 matrix 第一列）：
   vote-2p          VOTE 2 人局：对抗卡禁用（players<4 ⇒ 灰掉 + 「需 4 人」）
   seat-pvp-2p-own  SEAT 对抗 2 人局：玩家 2 在槽 2（蓝队第 1 行 ▲）——**两阶段 apply**
                    （阶段1 = 座位表已有 slot2=2 但客户端还不知道自己是谁 ⇒ 无自己高亮；
                      阶段2 = 读到 selfNo=2 ⇒ 自己高亮节点**后创建**。真机 P5 就是这个时序）
   seat-coop-2p-closed  SEAT 合作 2 人局：第 2–4 对「本局不开放」灰行
   ready-2p         READY 2 人局：逐人就绪（★1号 × / ▲2号 √）+ 自己的徽章第一人称
   count-2p         COUNT 2 人局：模式说明（平票 → 按合作）

 相对 mp_lobby3 的差别（也是本场景存在的理由）：
   1) 一个 SPEC 可以有**多阶段**（phases）：按顺序对**同一个 render 实例**做 apply，
      复现真机的「增量创建」时序。单帧全新创建永远看不到 P5（条件节点后建会压住老朋友）。
   2) 场景自检（audit）扫的是**自己高亮件 vs 槽文字**的几何关系（P5 的可执行判据）：
      高亮件与槽文字零重叠 ⇒ 不管 z 序怎么叠，字都露得出来。

 几何 / 文案全部来自真模块 view_lobby；本场景只决定「哪几帧 + 每帧谁是谁」，不手画几何。
==========================================================================]]
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__

local W, H, R = 1600, 900, nil
local PT, RD, C, LB

-- 只读数节点（描述层）：中心原点 + size = 矩形。不依赖 view_node（少一个内联依赖）。
local function rect(n)
  local x, y = (n.pos and n.pos[1]) or 0, (n.pos and n.pos[2]) or 0
  local w, h = (n.size and n.size[1]) or 0, (n.size and n.size[2]) or 0
  return x - w / 2, y - h / 2, x + w / 2, y + h / 2
end
local function overlapArea(a, b)
  local ax0, ay0, ax1, ay1 = rect(a)
  local bx0, by0, bx1, by1 = rect(b)
  local w = math.max(0, math.min(ax1, bx1) - math.max(ax0, bx0))
  local h = math.max(0, math.min(ay1, by1) - math.max(ay0, by0))
  return w * h
end
local function getNode(nodes, key)
  for i = 1, #nodes do if nodes[i].key == key then return nodes[i] end end
  return nil
end

-- 造帧：真走 core_seatwire 打包 → decode（出图与 L0 测试同一条数据链）
--  t.readySlots = 8 位掩码（bit i-1 = 槽 i 的玩家已准备），t.ready = 对级 readyMask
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

-- 每个 SPEC = 一组阶段（按顺序 apply 到同一个 render 实例）
local CASE = {
  ['vote-2p'] = {
    phases = {
      { frame = { stage = 1, players = 2, coop = 1, pvp = 1, left = 12, version = 3 },
        o = { playerNo = 1, activePairs = 1, myVote = 0 } },
    },
  },
  -- P5：两阶段 apply（真机时序）。
  -- ⚠ 这是**旧版 v1.0 图**的形状：2 人局也可能判成对抗（两人都投对抗）。v1.1 服务端对 players<4 强制合作，
  --   真机不会再出现这个帧；保留它是为了复现用户图一那个 P5 渲染 bug（渲染层与时序才是被测对象）。
  ['seat-pvp-2p-own'] = {
    phases = {
      -- 阶段 1：服务端座位表已有 slot2 = 2（自己就是 2 号），但客户端 selfNo 还没读到
      --（tetris_seat 由结算图 10s 补盖，P1 里就是这条链断了）⇒ 模型判观战 ⇒ 无自己高亮
      { frame = { stage = 2, mode = 1, players = 2, slots = { 0, 2, 0, 0, 0, 0, 0, 0 },
          coop = 0, pvp = 2, left = 24, version = 8 },
        o = { playerNo = nil, activePairs = 1 } },
      -- 阶段 2：selfNo = 2 读到 ⇒ 自己高亮节点在**这一帧才创建**（真机 P5 的爆点）
      { frame = { stage = 2, mode = 1, players = 2, slots = { 0, 2, 0, 0, 0, 0, 0, 0 },
          coop = 0, pvp = 2, left = 24, version = 8 },
        o = { playerNo = 2, activePairs = 1 } },
    },
  },
  ['seat-coop-2p-closed'] = {
    phases = {
      { frame = { stage = 2, mode = 0, players = 2, slots = { 1, 2, 0, 0, 0, 0, 0, 0 },
          left = 22, version = 9, coop = 2 },
        o = { playerNo = 1, activePairs = 1 } },
    },
  },
  ['ready-2p'] = {
    phases = {
      -- 玩家1（自己）还没准备、玩家2（队友）已准备 ⇒ 左列 × / 右列 √；自己徽章「我准备好了」
      { frame = { stage = 3, mode = 0, players = 2, slots = { 1, 2, 0, 0, 0, 0, 0, 0 },
          readySlots = 0x2, ready = 0, left = 52, version = 10, coop = 1, pvp = 1 },
        o = { playerNo = 1, activePairs = 1 } },
    },
  },
  ['count-2p'] = {
    phases = {
      { frame = { stage = 4, mode = 0, players = 2, slots = { 1, 2, 0, 0, 0, 0, 0, 0 },
          readySlots = 0x3, ready = 0x1, left = 3, version = 11, coop = 1, pvp = 1 },
        o = { playerNo = 1, activePairs = 1 } },
    },
  },
}

local PHASES_DONE = 0
local LAST_MODEL, LAST_NODES = nil, nil

local function applyPhase(cs, idx)
  local ph = cs.phases[idx]
  local frame = mkFrame(ph.frame)
  local model = LB.model(frame, ph.o)
  local nodes = LB.screen(model, {
    canvas = { W, H }, device = 'pc', myVote = ph.o.myVote,
    focus = ph.o.focus, hover = ph.o.hover, press = ph.o.press,
  })
  LAST_MODEL, LAST_NODES = model, nodes
  -- 同一个 render 实例上重新 apply（= 真机的增量：已存在 key 更新，新 key 追加在顶层）
  C.list = {}
  C.background()
  C.push(nodes)
  C.commit()
  PHASES_DONE = idx
end

-- 自检：自己高亮件 vs 自己槽文字的几何关系 + 节点规模
--   ownTextOverlap == 0 是 P5 的**可执行判据**：高亮件与槽文字不重叠 ⇒ 后创建也盖不住字。
local function audit()
  local m, nodes = LAST_MODEL, LAST_NODES
  local own = {}
  local ownArea, slotArea = 0, 1
  for i = 1, #nodes do
    local k = tostring(nodes[i].key or '')
    if k:sub(1, 9) == 'mpSeatOwn' then
      own[#own + 1] = nodes[i]
      local x0, y0, x1, y1 = rect(nodes[i])
      ownArea = math.max(ownArea, (x1 - x0) * (y1 - y0))
    end
  end
  local textKey = nil
  local me = (m and m.me) or {}
  if (me.spectator or 1) == 0 and me.pair then
    textKey = 'mpSeatS' .. (me.pair + 1) .. ((me.role == 0) and 'a' or 'b') .. 'T'
  end
  local txt = textKey and getNode(nodes, textKey) or nil
  local slotBody = textKey and getNode(nodes, textKey:sub(1, -2) .. 'B') or nil
  local ovText, ovBody = 0, 0
  for i = 1, #own do
    if txt then ovText = ovText + overlapArea(own[i], txt) end
    if slotBody then ovBody = ovBody + overlapArea(own[i], slotBody) end
  end
  if slotBody then
    local x0, y0, x1, y1 = rect(slotBody)
    slotArea = math.max(1, (x1 - x0) * (y1 - y0))
  end
  local hasText = txt ~= nil and tostring(txt.text or '') ~= ''
  print(string.format(
    'MP_LOBBY4_AUDIT :: spec=%s phases=%d stage=%s mode=%d nodes=%d own=%d ownTextOverlap=%.0f '
      .. 'ownBodyOverlap=%.0f ownMaxAreaRatio=%.2f textExists=%s',
    tostring(SPEC), PHASES_DONE, tostring((m or {}).stageName), (m or {}).mode or 0, #nodes,
    #own, ovText, ovBody, ownArea / slotArea, tostring(hasText)))
end

local function build()
  local cs = CASE[SPEC]
  if not cs then error('mp_lobby4: 未知 SPEC ' .. tostring(SPEC)) end
  PT = PLT.new { game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } }
  RD = RND.new { platform = PT, layers = LAY, log = function() end }
  C = COMMON.new { W = W, H = H, mode = 'coop', render = RD }
  LB = LOBBY.new { config = CFG, layers = LAY, kit = KIT.new { layers = LAY }, copy = CFG.COPY }
  for i = 1, #cs.phases do applyPhase(cs, i) end
  audit()
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_lobby4: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('MP_LOBBY4_ERR :: build 失败 ' .. tostring(errB)) end
end

function OnUpdate(dt) end
function OnDestroy() end
