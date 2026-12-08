--[[==========================================================================
 .scratch/mp-proto/render/mp_lobby3.lua —— T10c 出图场景：大厅「交互三态 + 选中态」
 ----------------------------------------------------------------------------
 SPEC（= shot-lobby3.mjs 的 matrix 第一列）＝ 一帧数据 + 一组交互入参：
   vote-normal / vote-hover / vote-press / vote-focus
     投票屏：hover 与 press 打**同一张**模式卡（vote.pvp），focus 打另一张（vote.coop）
   seat-normal / seat-hover / seat-press / seat-focus
     座位屏：三态都打 P78 的**空槽**（seat.7）——focus 打在空槽才画选中描边（T10c 判据之一；
     打在已占槽上按设计**不画**，那本身也是一条判据）
   seat-randhover
     座位屏：悬停底部「随机分配」（seat.random）
   ready-focus
     准备屏：focus 打在该玩家**自己那一对**的可操作徽章上（playerNo=3 → 对 2 → ready.2）

 相对 mp_lobby2.lua 的唯一差别：screen 的入参多传 o.focus / o.hover / o.press（值 = hitId 字符串）。
 几何 / 文案仍然全部来自真模块 view_lobby.screen；本场景只决定「哪一帧 + 哪个交互态」，
 不手画任何几何（手画 = 图上对了、代码里没接）。

 本场景自带**描述层自检**（audit）：同一帧出两份节点表（不带状态 / 带状态）逐 key 比较，断言
   ① focus 只多 4 件 mpHitRim*（选中描边），别的不许多；
   ② press 只让被按的那一项下沉 PRESS_DY × k，其余节点一律不动（用真模块的 PRESS_DY 常量）；
   ③ hover 只改该项颜色（不动位置、不加节点）；
   ④ 传入的 hitId 必须真的在该屏热区表里 —— 传错就是静默失效（参数给了、图上什么都没有）。
 通过 → print('MP_LOBBY3_AUDIT :: …')；不通过 → print('MP_LOBBY3_ERR :: …')。
 探针（shot-lobby3.mjs 的 matrix 第 5 列）把 AUDIT 行和**快照层**的描边件数一起打到控制台。
==========================================================================]]
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__

local W, H, R = 1600, 900, nil
local PT, RD, C, LB

local PRESS_DY_FALLBACK = 4   -- 设计 px；真值取 config.NUM.UI_KIT.PRESS_DY（单一来源）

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
-- 座位屏：6 人就位（P12/P34/P56 两槽齐），P78 两槽全空 ⇒ seat.7 / seat.8 是可点的空槽。
-- 玩家 3 坐在 P34 的旋转手槽（槽序 3）⇒ 屏上「你的位置：对 2 · 旋转手」+ 自己那一槽的对色圈。
local SEAT_SLOTS = { 1, 2, 3, 4, 5, 6, 0, 0 }

-- 每个 SPEC = 一帧数据 + 一组交互入参 + 该图要满足的自检期望
local CASE = {
  ['vote-normal'] = {
    mode = 'coop',
    frame = { stage = 1, slots = FULL, players = 8, coop = 5, pvp = 3, left = 12, version = 7 },
    o = { playerNo = 3, activePairs = 4, myVote = 0 },
    expect = { rim = 0 },
  },
  ['vote-hover'] = {
    mode = 'coop',
    frame = { stage = 1, slots = FULL, players = 8, coop = 5, pvp = 3, left = 12, version = 7 },
    o = { playerNo = 3, activePairs = 4, myVote = 0, hover = 'vote.pvp' },
    expect = { rim = 0, tint = true },
  },
  ['vote-press'] = {
    mode = 'coop',
    frame = { stage = 1, slots = FULL, players = 8, coop = 5, pvp = 3, left = 12, version = 7 },
    o = { playerNo = 3, activePairs = 4, myVote = 0, press = 'vote.pvp' },
    expect = { rim = 0, sink = true },
  },
  ['vote-focus'] = {
    mode = 'coop',
    frame = { stage = 1, slots = FULL, players = 8, coop = 5, pvp = 3, left = 12, version = 7 },
    o = { playerNo = 3, activePairs = 4, myVote = 0, focus = 'vote.coop' },
    expect = { rim = 4 },
  },
  ['seat-normal'] = {
    mode = 'pvp',
    frame = { stage = 2, mode = 1, slots = SEAT_SLOTS, players = 6, coop = 2, pvp = 5,
      left = 22, version = 8 },
    o = { playerNo = 3, teamOfPair = { 0, 0, 1, 1 }, activePairs = 4 },
    expect = { rim = 0 },
  },
  ['seat-hover'] = {
    mode = 'pvp',
    frame = { stage = 2, mode = 1, slots = SEAT_SLOTS, players = 6, coop = 2, pvp = 5,
      left = 22, version = 8 },
    o = { playerNo = 3, teamOfPair = { 0, 0, 1, 1 }, activePairs = 4, hover = 'seat.7' },
    expect = { rim = 0, tint = true },
  },
  ['seat-press'] = {
    mode = 'pvp',
    frame = { stage = 2, mode = 1, slots = SEAT_SLOTS, players = 6, coop = 2, pvp = 5,
      left = 22, version = 8 },
    o = { playerNo = 3, teamOfPair = { 0, 0, 1, 1 }, activePairs = 4, press = 'seat.7' },
    expect = { rim = 0, sink = true },
  },
  ['seat-focus'] = {
    mode = 'pvp',
    frame = { stage = 2, mode = 1, slots = SEAT_SLOTS, players = 6, coop = 2, pvp = 5,
      left = 22, version = 8 },
    o = { playerNo = 3, teamOfPair = { 0, 0, 1, 1 }, activePairs = 4, focus = 'seat.7' },
    expect = { rim = 4 },
  },
  ['seat-randhover'] = {
    mode = 'pvp',
    frame = { stage = 2, mode = 1, slots = SEAT_SLOTS, players = 6, coop = 2, pvp = 5,
      left = 22, version = 8 },
    o = { playerNo = 3, teamOfPair = { 0, 0, 1, 1 }, activePairs = 4, hover = 'seat.random' },
    expect = { rim = 0, tint = true },
  },
  ['ready-focus'] = {
    mode = 'coop',
    frame = { stage = 3, slots = FULL, players = 8, ready = 7, left = 45, version = 9,
      coop = 6, pvp = 2 },
    o = { playerNo = 3, activePairs = 4, focus = 'ready.2' },
    expect = { rim = 4 },
  },
}

-- 「同一帧的两份节点表」逐 key 对比：这是本场景唯一的自检入口
local function audit(base, nodes, cs, k, dyDesign)
  local byKey = {}
  for i = 1, #base do byKey[tostring(base[i].key)] = base[i] end
  local rims, extra, seen = 0, 0, {}
  local moved, tinted = {}, {}
  for i = 1, #nodes do
    local n = nodes[i]
    local key = tostring(n.key or '')
    if key:sub(1, 8) == 'mpHitRim' then rims = rims + 1 end
    if n.hitId then seen[n.hitId] = true end
    local b = byKey[key]
    if not b then
      extra = extra + 1
    else
      local by = (b.pos and b.pos[2]) or 0
      local ny = (n.pos and n.pos[2]) or 0
      if math.abs(ny - by) > 0.01 then moved[#moved + 1] = { key = key, dy = ny - by } end
      if b.color ~= nil and n.color ~= nil and b.color ~= n.color then
        tinted[#tinted + 1] = { key = key, from = b.color, to = n.color }
      end
    end
  end

  local wantRim = (cs.expect and cs.expect.rim) or 0
  local expectSink = (cs.expect and cs.expect.sink) == true
  local expectTint = (cs.expect and cs.expect.tint) == true
  local bad = {}
  if rims ~= wantRim then bad[#bad + 1] = string.format('rims=%d(期望 %d)', rims, wantRim) end
  if extra ~= rims then
    bad[#bad + 1] = string.format('新增节点=%d(应只有描边 %d 件)', extra, rims)
  end
  if expectSink then
    local wantDy = -dyDesign * k
    if #moved == 0 then
      bad[#bad + 1] = 'press 没让任何节点下沉'
    else
      for i = 1, #moved do
        if math.abs(moved[i].dy - wantDy) > 0.01 then
          bad[#bad + 1] = string.format('下沉 %s=%.2f(期望 %.2f)', moved[i].key, moved[i].dy, wantDy)
          break
        end
      end
    end
  elseif #moved > 0 then
    bad[#bad + 1] = string.format('不该有位移，却动了 %d 件(%s)', #moved, moved[1].key)
  end
  if expectTint and #tinted == 0 then bad[#bad + 1] = 'hover 没改任何颜色' end
  if (not expectTint) and (not expectSink) and wantRim == 0 and #tinted > 0 then
    bad[#bad + 1] = string.format('不该变色，却变了 %d 件(%s)', #tinted, tinted[1].key)
  end
  local ids = { cs.o.focus, cs.o.hover, cs.o.press }
  for i = 1, 3 do
    if ids[i] ~= nil and not seen[ids[i]] then
      bad[#bad + 1] = 'hitId 不在该屏热区表: ' .. tostring(ids[i])
    end
  end

  -- 亮度/通道差：hover「是否肉眼可辨」要用这个数说话（只报告，不做阈值断言；
  -- 阈值属于观感裁决，不该由出图脚本替用户定）
  local dLum, dR, dG, dB = 0, 0, 0, 0
  if #tinted > 0 then
    local _, r1, g1, b1 = LOBBY.parts(tinted[1].from)
    local _, r2, g2, b2 = LOBBY.parts(tinted[1].to)
    dR, dG, dB = r2 - r1, g2 - g1, b2 - b1
    for i = 1, #tinted do
      local d = LOBBY.lum(tinted[i].to) - LOBBY.lum(tinted[i].from)
      if math.abs(d) > math.abs(dLum) then dLum = d end
    end
  end
  -- sink/tint 后面带**首个被改动的 key**：光有"改了 7 件"证明不了改的是该改的那一项，
  -- 带上节点名（mpVoteCard2B = 分组对抗卡的底色块）才能一眼核对"入参落到了正确的对象上"。
  local head = string.format(
    'spec=%s focus=%s hover=%s press=%s n=%d rims=%d extra=%d moved=%d sink=%s tint=%s '
      .. 'dLum=%+.1f dRGB=%+d/%+d/%+d',
    tostring(SPEC), tostring(cs.o.focus), tostring(cs.o.hover), tostring(cs.o.press),
    #nodes, rims, extra, #moved,
    (#moved > 0) and string.format('%.2f@%s', moved[1].dy, moved[1].key) or '-',
    (#tinted > 0) and string.format('%d@%s', #tinted, tinted[1].key) or '0',
    dLum, dR, dG, dB)
  if #bad > 0 then
    print('MP_LOBBY3_ERR :: ' .. head .. ' || ' .. table.concat(bad, ' ; '))
  else
    print('MP_LOBBY3_AUDIT :: ' .. head)
  end
  return #bad == 0
end

local function build()
  local cs = CASE[SPEC]
  if not cs then error('mp_lobby3: 未知 SPEC ' .. tostring(SPEC)) end
  PT = PLT.new { game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } }
  RD = RND.new { platform = PT, layers = LAY, log = function() end }
  C = COMMON.new { W = W, H = H, mode = cs.mode, render = RD }
  LB = LOBBY.new { config = CFG, layers = LAY, kit = KIT.new { layers = LAY }, copy = CFG.COPY }

  local k = math.min(W / 1280, H / 720)
  if k < 1 then k = 1 elseif k > 2 then k = 2 end
  local dyDesign = (CFG.NUM and CFG.NUM.UI_KIT and CFG.NUM.UI_KIT.PRESS_DY) or PRESS_DY_FALLBACK

  C.background()
  local model = LB.model(mkFrame(cs.frame), cs.o)
  local plain = { canvas = { W, H }, device = 'pc', myVote = cs.o.myVote }
  local base = LB.screen(model, plain)
  local nodes = LB.screen(model, {
    canvas = { W, H }, device = 'pc', myVote = cs.o.myVote,
    focus = cs.o.focus, hover = cs.o.hover, press = cs.o.press,
  })
  audit(base, nodes, cs, k, dyDesign)
  C.push(nodes)
  return C.commit()
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_lobby3: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('MP_LOBBY3_ERR :: build 失败 ' .. tostring(errB)) end
end

function OnUpdate(dt) end
function OnDestroy() end
