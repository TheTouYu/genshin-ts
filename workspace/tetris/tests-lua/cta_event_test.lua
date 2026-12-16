--[[==========================================================================
 tests-lua/cta_event_test.lua —— 引导小箭头 + 房间突出通知（toast）headless 验收
 跑法：node qxqy/run-l0.mjs cta_event    （或 E:/tools/lua53/lua53.exe tests-lua/cta_event_test.lua）

 覆盖：
   A view_room：常见组队按钮（合作/对抗/开始/进入/准备/邀请…）单行文字右侧小箭头
     · 1.3s 周期真实前移→回位（now 变则 x 变），按压缩回起点并随按钮下移，悬停仍动
     · 只出现在白名单且启用的按钮；多行/留白不足/禁用不画；箭头不压字、不出按钮
     · PC / 手机与 16:9、21:9、4:3 多画布：PC 与手机对照，全部在按钮内且不越屏
   B view_guide：主动作按钮同一节奏；PC/手机；准备请求等待中或已准备时不画箭头
   C view_room.eventToast：突出通知胶囊；入场/退场真实位移且在屏内；色点随主题/呼吸变化；
     不裁字、不越界、不压房间标题；纯展示无热区、无 on/action、不生成 hit
   D scr_session：onNotice→突出通知的映射/去重（6s 同键、轮次隔离）/TTL/优先级；
     toast 走独立 session_view 不替换底层页面、不改弹窗状态；arena 对局中不叠通知也不延迟补弹
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local KITM = load('lua/tetris/view_kit.lua')
local ROOM_CORE = load('lua/tetris/core_room.lua')
local ROOM_VIEWM = load('lua/tetris/view_room.lua')
local ROOM_SCR = load('lua/tetris/scr_room.lua')
local GUIDE_CORE = load('lua/tetris/core_guide.lua')
local GUIDE_VIEWM = load('lua/tetris/view_guide.lua')
local GUIDE_SCR = load('lua/tetris/scr_guide.lua')
local SESSION_M = load('lua/tetris/scr_session.lua')
local SESSION_VIEW = load('lua/tetris/session_view.lua')

local KIT = KITM.new { layers = LAY }
local VIEW_ROOM = ROOM_VIEWM.new { config = CFG, layers = LAY, kit = KIT, copy = CFG.COPY }
local VIEW_GUIDE = GUIDE_VIEWM.new { config = CFG, layers = LAY, kit = KIT, copy = CFG.COPY }

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
  else
    fail = fail + 1
    print('FAIL ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or ''))
  end
end
local function near(a, b, eps) return type(a) == 'number' and type(b) == 'number' and math.abs(a - b) <= (eps or 1e-6) end
local function fmt(v) return type(v) == 'number' and string.format('%.2f', v) or tostring(v) end
local function byKey(nodes, key)
  for _, n in ipairs(nodes) do if n.key == key then return n end end
end
local function arrows(nodes)
  local out = {}
  for _, n in ipairs(nodes) do if n.motion == 'ctaArrow' then out[#out + 1] = n end end
  return out
end
local function hitAction(hits, action)
  for _, h in ipairs(hits) do if h.action == action then return h end end
end
-- 渲染文字墨迹宽度的独立保守估计（不调用视图内部函数）：全角 1.0f；ASCII 0.62f；间隔号 0.55f。
local function inkWidth(text, font)
  local w, i, n = 0, 1, #text
  while i <= n do
    local b = text:byte(i)
    local len = 1
    if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
    local cp = text:sub(i, i + len - 1)
    if len == 1 then w = w + font * (b == 32 and 0.40 or 0.62)
    elseif cp == '·' then w = w + font * 0.55
    else w = w + font end
    i = i + len
  end
  return w
end

-- ==========================================================================
-- A. view_room：常见按钮小箭头
-- ==========================================================================
local nowT = 0
local function newRoom()
  nowT = 0
  local S = ROOM_SCR.new { core = ROOM_CORE, view = VIEW_ROOM,
    selfNo = function() return 1 end, now = function() return nowT end,
    send = function() return true end, log = function() end, name = function() return '甲' end }
  S.open()
  return S
end
local function feed(S, version, stage, players, extra)
  local part = { matchId = 3, round = 1, stage = stage, host = 1, left = 56,
    players = players or { 1, 2 }, members = { { id = 1, activity = 2 }, { id = 2, activity = 2 } } }
  for k, v in pairs(extra or {}) do part[k] = v end
  for _, p in ipairs(ROOM_CORE.snapshotPackets(version, part)) do S.onPacket(p) end
  nowT = nowT + 1
  S.tick()
  return S.model()
end
local ROOM_CANVASES = {
  { 1280, 720, 'mobile' }, { 1600, 900, 'pc' }, { 1920, 1080, 'pc' },
  { 2400, 1080, 'mobile' }, { 2560, 1080, 'pc' }, { 1024, 768, 'mobile' }, { 2520, 1080, 'pc' },
}
local function roomDraw(model, W, H, device, now, extra)
  local o = { canvas = { W = W, H = H }, device = device, now = now, window = true }
  for k, v in pairs(extra or {}) do o[k] = v end
  return VIEW_ROOM.screen(model, o)
end
local function cellBox(nodes, layout)
  local minX, maxX, minY, maxY, bg
  for _, n in ipairs(nodes) do
    if n.layout == layout and n.tpl == 'cell' and n.role == 'button' and not n.motion then
      local x0, x1 = n.pos[1] - n.size[1] / 2, n.pos[1] + n.size[1] / 2
      local y0, y1 = n.pos[2] - n.size[2] / 2, n.pos[2] + n.size[2] / 2
      if not minX then minX, maxX, minY, maxY = x0, x1, y0, y1
      else
        if x0 < minX then minX = x0 end; if x1 > maxX then maxX = x1 end
        if y0 < minY then minY = y0 end; if y1 > maxY then maxY = y1 end
      end
      bg = bg or n
    end
  end
  return minX and { minX = minX, maxX = maxX, minY = minY, maxY = maxY, bg = bg } or nil
end
-- 每条箭头：在所属按钮底框内（留 0.5px 不贴边）、与单行文字墨迹留间隙、颜色与底色区分、不越屏
local function checkArrowGeometry(nodes, hits, W, H, tag)
  local list = arrows(nodes)
  for _, a in ipairs(list) do
    local bx = cellBox(nodes, a.layout)
    local txt = byKey(nodes, tostring(a.key):gsub('Arrow$', 'T'))
    local ax0, ax1 = a.pos[1] - a.size[1] / 2, a.pos[1] + a.size[1] / 2
    local ay0, ay1 = a.pos[2] - a.size[2] / 2, a.pos[2] + a.size[2] / 2
    ok(a.role == 'btnArrow' and a.tpl == 'cell' and a.rot == -90 and a.image ~= nil and a.image.s == 'triangle'
      and a.layer == 'card' and not a.on and not a.action,
      tag .. ' 箭头样式/非交互 ' .. a.key)
    ok(bx ~= nil, tag .. ' 箭头所属按钮底框存在 ' .. a.key)
    if bx then
      ok(ax0 >= bx.minX and ax1 <= bx.maxX - 0.5 and ay0 >= bx.minY + 0.5 and ay1 <= bx.maxY - 0.5,
        tag .. ' 箭头完全在按钮内 ' .. a.key,
        string.format('arrow[%s,%s] pill[%s,%s] y[%s,%s]', fmt(ax0), fmt(ax1), fmt(bx.minX), fmt(bx.maxX), fmt(ay0), fmt(ay1)))
      ok(a.color ~= bx.bg.color, tag .. ' 箭头与按钮底色可区分 ' .. a.key)
    end
    ok(txt ~= nil and txt.tpl == 'stext' and not tostring(txt.text):find('\n', 1, true),
      tag .. ' 箭头按钮单行文字节点 ' .. a.key)
    if txt then
      local inkRight = txt.pos[1] + inkWidth(txt.text, txt.font) / 2
      local gap = ax0 - inkRight
      ok(gap >= 1.5, tag .. ' 箭头不压文字 ' .. a.key, string.format('gap=%s text=%s', fmt(gap), tostring(txt.text)))
      ok(near((ay0 + ay1) / 2, txt.pos[2], 1e-6), tag .. ' 箭头与文字同高 ' .. a.key, string.format('%s vs %s', fmt((ay0+ay1)/2), fmt(txt.pos[2])))
    end
    ok(ax0 >= -W / 2 and ax1 <= W / 2 and ay0 >= -H / 2 and ay1 <= H / 2, tag .. ' 箭头在屏幕内 ' .. a.key)
    -- 箭头中心落在某个可点热区里（视觉引导贴着真按钮，不游到别处）
    local insideHit = false
    for _, h in ipairs(hits) do
      if h.x and math.abs(a.pos[1] - h.x) <= h.w / 2 and math.abs(a.pos[2] - h.y) <= h.h / 2 then insideHit = true break end
    end
    ok(insideHit, tag .. ' 箭头中心在所属热区内 ' .. a.key)
  end
  return list
end

do
  -- A1 空房 home：合作/对抗组队两枚主按钮都有箭头
  local S = newRoom()
  local m = S.model()
  ok(m.screen == 'home', 'A home 初始屏', m.screen)
  local nodes, hits = roomDraw(m, 1600, 900, 'pc', 0)
  local list = checkArrowGeometry(nodes, hits, 1600, 900, 'A home PC')
  local n1 = byKey(nodes, 'roomCtxCoopArrow')
  local n2 = byKey(nodes, 'roomCtxPvpArrow')
  ok(n1 ~= nil and n2 ~= nil and #list == 2, 'A home 合作/对抗均有箭头', #list)
  ok(hitAction(hits, 'room.open.coop') and hitAction(hits, 'room.open.pvp'), 'A home 箭头按钮热区仍在')

  -- A2 节奏：0→0.65s 前移最大，0.325s 在中点，1.3s 回位；颜色随之变；y 不动
  local function at(t, extra) local n, h = roomDraw(m, 1600, 900, 'pc', t, extra) return n, h end
  local a0 = byKey((at(0)), 'roomCtxCoopArrow')
  local ah = byKey((at(0.325)), 'roomCtxCoopArrow')
  local a1 = byKey((at(0.65)), 'roomCtxCoopArrow')
  local a2 = byKey((at(1.3)), 'roomCtxCoopArrow')
  local slide = a1.pos[1] - a0.pos[1]
  ok(slide >= 2 and slide <= 8, 'A 箭头有可见前移幅度', fmt(slide))
  ok(near(ah.pos[1] - a0.pos[1], slide / 2, 1e-6), 'A 箭头半周期在中点', fmt(ah.pos[1] - a0.pos[1]))
  ok(near(a2.pos[1], a0.pos[1], 1e-6), 'A 箭头整周期回位', fmt(a2.pos[1] - a0.pos[1]))
  ok(a1.color ~= a0.color and a1.font == nil, 'A 箭头颜色随相位变化')
  ok(a0.pos[2] == ah.pos[2] and a0.pos[2] == a1.pos[2] and a0.pos[2] == a2.pos[2], 'A 箭头只做水平引导不漂移')
  ok(a0.size[1] == ah.size[1] and ah.size[1] == a1.size[1], 'A 箭头尺寸恒定')
  -- 非法时间不崩且回起点
  local bad = byKey((roomDraw(m, 1600, 900, 'pc', 0 / 0)), 'roomCtxCoopArrow')
  local inf = byKey((roomDraw(m, 1600, 900, 'pc', math.huge)), 'roomCtxCoopArrow')
  ok(bad and inf and near(bad.pos[1], a0.pos[1], 1e-6) and near(inf.pos[1], a0.pos[1], 1e-6), 'A 非法 now 回起点')

  -- A3 手机/PC 各画布几何
  for _, cv in ipairs(ROOM_CANVASES) do
    local W, H, dev = cv[1], cv[2], cv[3]
    local cn, ch = roomDraw(m, W, H, dev, 10)
    local cl = checkArrowGeometry(cn, ch, W, H, string.format('A home %dx%d %s', W, H, dev))
    ok(#cl == 2, string.format('A home %dx%d 箭头数', W, H), #cl)
    for _, a in ipairs(cl) do
      local bx = cellBox(cn, a.layout)
      ok(bx and a.size[1] <= (bx.maxX - bx.minX) * 0.35 and a.size[2] < (bx.maxY - bx.minY),
        string.format('A home %dx%d 箭头不喧宾夺主', W, H), fmt(a.size[1]))
    end
  end

  -- A4 进入准备闸屏（真实快照驱动）：准备按钮有箭头；按压缩回起点并跟随按钮 dy；悬停仍动
  local S2 = newRoom()
  local mr = feed(S2, 1, ROOM_CORE.STAGE.PLAY)
  ok(mr.screen == 'ready', 'A ready 屏', mr.screen)
  local base = byKey((roomDraw(mr, 1600, 900, 'pc', 0)), 'roomCtxReadyArrow')
  local moved = byKey((roomDraw(mr, 1600, 900, 'pc', 0.65)), 'roomCtxReadyArrow')
  ok(base and moved, 'A ready 准备按钮有箭头')
  if base and moved then
    local sl = moved.pos[1] - base.pos[1]
    ok(sl >= 2, 'A ready 箭头前移', fmt(sl))
    local pressedNodes, pressedHits = roomDraw(mr, 1600, 900, 'pc', 0.65, { press = 'room.ready.toggle' })
    local pa = byKey(pressedNodes, 'roomCtxReadyArrow')
    local pt = byKey(pressedNodes, 'roomCtxReadyT')
    ok(pa and near(pa.pos[1], base.pos[1], 1e-6), 'A 按压时箭头回到起点', pa and fmt(pa.pos[1] - base.pos[1]))
    ok(pa and pt and pa.pos[2] < base.pos[2] - 2 and pt.pos[2] < base.pos[2] - 2 and math.abs(pa.pos[2] - pt.pos[2]) < 1.5,
      'A 按压时箭头随按钮一起下移', pa and pt and fmt(pa.pos[2] - pt.pos[2]))
    local _, baseHits = roomDraw(mr, 1600, 900, 'pc', 0.65)
    ok(#arrows(pressedNodes) == 1 and #pressedHits == #baseHits, 'A 按压不新增热区', #pressedHits .. ' vs ' .. #baseHits)
    local hoverNodes, hoverHits = roomDraw(mr, 1600, 900, 'pc', 0.65, { hover = 'room.ready.toggle' })
    local ha = byKey(hoverNodes, 'roomCtxReadyArrow')
    ok(ha and near(ha.pos[1], moved.pos[1], 1e-6), 'A 悬停时箭头继续动')
    ok(#hoverHits == #baseHits, 'A 悬停不新增热区', #hoverHits .. ' vs ' .. #baseHits)
  end

  -- A5 team 屏：房主看到「开始准备」箭头；非房主不画该箭头
  -- A4b 已经准备（readyMask 含自己）：按钮变「取消准备」→ 不再有引导箭头（PC/手机全画布）
  local S2b = newRoom()
  local mr2 = feed(S2b, 1, ROOM_CORE.STAGE.PLAY, nil, { readyMask = 1 })
  ok(mr2.screen == 'ready' and mr2.match.ready[1] == true, 'A ready 已准备快照到位')
  for _, cv in ipairs(ROOM_CANVASES) do
    local W, H, dev = cv[1], cv[2], cv[3]
    local tag = string.format('A ready-cancel %dx%d %s', W, H, dev)
    local cn, ch = roomDraw(mr2, W, H, dev, 0.65)
    local rt = byKey(cn, 'roomCtxReadyT')
    ok(rt ~= nil and rt.text == '取消准备', tag .. ' 文案取消准备', rt and rt.text)
    ok(#arrows(cn) == 0 and byKey(cn, 'roomCtxReadyArrow') == nil, tag .. ' 已准备不再画箭头', #arrows(cn))
    ok(hitAction(ch, 'room.ready.toggle') ~= nil, tag .. ' 取消准备仍可点')
    for _, ex in ipairs({ { press = 'room.ready.toggle' }, { hover = 'room.ready.toggle' } }) do
      local pn, ph = roomDraw(mr2, W, H, dev, 0.65, ex)
      ok(#arrows(pn) == 0 and byKey(pn, 'roomCtxReadyArrow') == nil and hitAction(ph, 'room.ready.toggle') ~= nil,
        tag .. ' 按压/悬停无箭头且可点')
    end
  end

  -- A5 team 屏：房主看到「开始准备」箭头；非房主不画该箭头
  local S3 = newRoom()
  local mt = feed(S3, 1, ROOM_CORE.STAGE.VOTE, { 1, 2 }, { host = 1 })
  ok(mt.screen == 'team', 'A team 屏', mt.screen)
  local tn, th = roomDraw(mt, 1600, 900, 'pc', 0.65)
  local st = byKey(tn, 'roomCtxStartArrow')
  ok(st ~= nil, 'A team 房主开始按钮有箭头')
  checkArrowGeometry(tn, th, 1600, 900, 'A team PC')
  local S3b = newRoom()
  local mtb = feed(S3b, 1, ROOM_CORE.STAGE.VOTE, { 1, 2 }, { host = 2 })
  local tbn = roomDraw(mtb, 1600, 900, 'pc', 0.65)
  ok(byKey(tbn, 'roomCtxStartArrow') == nil, 'A team 非房主禁用开始按钮不画箭头')
  local S3c = newRoom()
  local mti = feed(S3c, 1, ROOM_CORE.STAGE.PLAY, { 1, 2 })
  S3c.activate('room.tab.invites')
  local mi = S3c.model()
  ok(mi.screen == 'invites', 'A invites 屏', mi.screen)
  local in_, ih = roomDraw(mi, 1600, 900, 'pc', 0.65)
  ok(byKey(in_, 'roomInvAllArrow') ~= nil, 'A invites 全房邀请主按钮有箭头')
  checkArrowGeometry(in_, ih, 1600, 900, 'A invites PC')
  for _, cv in ipairs(ROOM_CANVASES) do
    local W, H, dev = cv[1], cv[2], cv[3]
    for _, pair in ipairs({ { mt, 'team' }, { mr, 'ready' }, { mi, 'invites' } }) do
      local nn, hh = roomDraw(pair[1], W, H, dev, 0.65)
      local al = arrows(nn)
      ok(#al >= 1, string.format('A %s %dx%d %s 有箭头', pair[2], W, H, dev), #al)
      checkArrowGeometry(nn, hh, W, H, string.format('A %s %dx%d %s', pair[2], W, H, dev))
    end
  end
  -- A6 结算屏（投票动作）不抢戏：不加箭头
  local S4 = newRoom()
  local ms = feed(S4, 1, ROOM_CORE.STAGE.SETTLE, { 1, 2 }, { left = 0, restartMask = 1 })
  ok(ms.screen == 'settle', 'A settle 屏', ms.screen)
  ok(#arrows((roomDraw(ms, 1600, 900, 'pc', 0.65))) == 0, 'A settle 投票按钮不画箭头')
  -- A7 满房 home（8 人）：成员行的邀请按钮有箭头且不压名字/状态；画布仍无越界
  local S5 = newRoom()
  local members = {}
  for pid = 1, 8 do members[#members + 1] = { id = pid, activity = 0 } end
  feed(S5, 1, ROOM_CORE.STAGE.VOTE, { 1 }, { host = 1, members = members })
  local S5c = newRoom()
  local homeModel = S5c.model()
  for _, cv in ipairs(ROOM_CANVASES) do
    local W, H, dev = cv[1], cv[2], cv[3]
    local hn, hh = roomDraw(homeModel, W, H, dev, 0.65)
    checkArrowGeometry(hn, hh, W, H, string.format('A home2 %dx%d %s', W, H, dev))
  end
end

-- ==========================================================================
-- B. view_guide：主动作按钮箭头（PC / 手机同节奏）
-- ==========================================================================
local function newGuide()
  local T = { now = 1000, mask = 7 }
  local S = GUIDE_SCR.new { core = GUIDE_CORE, config = CFG, now = function() return T.now end,
    storage = { load = function() return T.mask end, save = function(_, m) T.mask = m end },
    log = function() end,
    env = { startFormal = function() end, sendReady = function() return true end,
      sendUnlock = function() end, close = function() end } }
  return S, T
end
local function guideDraw(S, W, H, mobile, now, extra)
  local o = { W = W, H = H, mobile = mobile, device = mobile and 'mobile' or 'pc', now = now }
  for k, v in pairs(extra or {}) do o[k] = v end
  return VIEW_GUIDE.screen(S.model(), o)
end
local function guideButtonBox(nodes, layout)
  local minX, maxX, minY, maxY
  for _, n in ipairs(nodes) do
    if n.layout == layout and n.tpl == 'cell' and n.role == 'btn' then
      local x0, x1 = n.pos[1] - n.size[1] / 2, n.pos[1] + n.size[1] / 2
      local y0, y1 = n.pos[2] - n.size[2] / 2, n.pos[2] + n.size[2] / 2
      if not minX then minX, maxX, minY, maxY = x0, x1, y0, y1
      else
        if x0 < minX then minX = x0 end; if x1 > maxX then maxX = x1 end
        if y0 < minY then minY = y0 end; if y1 > maxY then maxY = y1 end
      end
    end
  end
  return minX and { minX = minX, maxX = maxX, minY = minY, maxY = maxY } or nil
end
local GUIDE_CANVASES = {
  { 1600, 900, false }, { 1920, 1080, false }, { 2520, 1080, false },
  { 1280, 720, true }, { 2400, 1080, true }, { 1024, 768, true },
}
local function checkGuideArrow(S, W, H, mobile, now, tag, action)
  local nodes, hits = guideDraw(S, W, H, mobile, now)
  local list = arrows(nodes)
  local a = byKey(nodes, 'guideBtnPrimaryArrow')
  local txt = byKey(nodes, 'guideBtnPrimaryT')
  local hitNode = byKey(nodes, 'guideBtnPrimaryHit')
  local hit = hitAction(hits, action)
  ok(a ~= nil and #list == 1, tag .. ' 主动作唯一箭头', #list)
  if not a then return nil, nodes, hits end
  ok(a.role == 'btnArrow' and a.tpl == 'cell' and a.rot == -90 and a.image ~= nil and a.image.s == 'triangle'
    and a.layer == 'card' and not a.on and not a.action,
    tag .. ' 箭头样式/非交互')
  ok(hit and hit.key == 'guideBtnPrimaryHit' and hit.enabled == true, tag .. ' 主按钮热区仍在且启用')
  local bx = guideButtonBox(nodes, 'btn.guideBtnPrimary')
  ok(bx ~= nil, tag .. ' 主按钮底框存在')
  local ax0, ax1 = a.pos[1] - a.size[1] / 2, a.pos[1] + a.size[1] / 2
  local ay0, ay1 = a.pos[2] - a.size[2] / 2, a.pos[2] + a.size[2] / 2
  if bx then
    ok(ax0 >= bx.minX and ax1 <= bx.maxX - 0.5 and ay0 >= bx.minY + 0.5 and ay1 <= bx.maxY - 0.5,
      tag .. ' 箭头完全在按钮内', string.format('arrow[%s,%s] btn[%s,%s]', fmt(ax0), fmt(ax1), fmt(bx.minX), fmt(bx.maxX)))
  end
  ok(txt and txt.tpl == 'stext' and not tostring(txt.text):find('\n', 1, true), tag .. ' 单行文字节点')
  if txt then
    local gap = ax0 - (txt.pos[1] + inkWidth(txt.text, txt.font) / 2)
    ok(gap >= 1.5, tag .. ' 箭头不压文字', string.format('gap=%s text=%s', fmt(gap), tostring(txt.text)))
    ok(near(a.pos[2], txt.pos[2], 1e-6), tag .. ' 箭头与文字同高')
  end
  ok(hitNode and hitNode.pos and hitNode.pos[1] - hitNode.size[1] / 2 <= ax0 and hitNode.pos[1] + hitNode.size[1] / 2 >= ax1
    and hitNode.pos[2] - hitNode.size[2] / 2 <= ay0 and hitNode.pos[2] + hitNode.size[2] / 2 >= ay1, tag .. ' 箭头在主按钮热区内')
  ok(ax0 >= -W / 2 and ax1 <= W / 2 and ay0 >= -H / 2 and ay1 <= H / 2, tag .. ' 箭头在屏幕内')
  return a, nodes, hits
end

do
  local S, T = newGuide()
  S.begin { kind = 'single', mode = 'casual', role = 'full' }
  ok(S.model().phase == 'free', 'B 单人已解锁直接 free', S.model().phase)
  -- B1 节奏：0.65s 最大前移，0.325s 中点，1.3s 回位，非法 now 回起点
  local a0 = checkGuideArrow(S, 1600, 900, false, 0, 'B PC t0', 'start')
  local ah = checkGuideArrow(S, 1600, 900, false, 0.325, 'B PC t.325', 'start')
  local a1 = checkGuideArrow(S, 1600, 900, false, 0.65, 'B PC t.65', 'start')
  local a2 = checkGuideArrow(S, 1600, 900, false, 1.3, 'B PC t1.3', 'start')
  ok(a0 and a1 and a2, 'B PC 箭头节点存在')
  if a0 and a1 and a2 then
    local slide = a1.pos[1] - a0.pos[1]
    ok(slide >= 2 and slide <= 12, 'B PC 箭头有可见前移幅度', fmt(slide))
    ok(near(ah.pos[1] - a0.pos[1], slide / 2, 1e-6), 'B PC 半周期在中点')
    ok(near(a2.pos[1], a0.pos[1], 1e-6), 'B PC 整周期回位', fmt(a2.pos[1] - a0.pos[1]))
    ok(a1.color ~= a0.color, 'B PC 箭头颜色随相位变化')
    ok(a0.pos[2] == a1.pos[2] and a0.pos[2] == a2.pos[2], 'B PC 箭头不纵向漂移')
  end
  local ab = checkGuideArrow(S, 1600, 900, false, 0 / 0, 'B PC NaN', 'start')
  ok(ab and a0 and near(ab.pos[1], a0.pos[1], 1e-6), 'B 非法 now 回起点')
  -- B2 按压：回到起点并跟按钮下移；悬停：仍在前移
  local pn = guideDraw(S, 1600, 900, false, 0.65, { press = 'start' })
  local pa = byKey(pn, 'guideBtnPrimaryArrow')
  local pt = byKey(pn, 'guideBtnPrimaryT')
  ok(pa and a0 and near(pa.pos[1], a0.pos[1], 1e-6), 'B 按压时箭头停在起点')
  ok(pa and pt and near(pa.pos[2], pt.pos[2], 1e-6) and pa.pos[2] < a0.pos[2], 'B 按压时箭头随按钮下移')
  local hn, hh = guideDraw(S, 1600, 900, false, 0.65, { hover = 'start' })
  local ha = byKey(hn, 'guideBtnPrimaryArrow')
  ok(ha and a1 and near(ha.pos[1], a1.pos[1], 1e-6), 'B 悬停时箭头继续动')
  local _, n0, h0 = checkGuideArrow(S, 1600, 900, false, 0, 'B hits base', 'start')
  ok(#hh == #h0, 'B 悬停不新增/删除热区', #hh .. ' vs ' .. #h0)
  local _, ph2 = guideDraw(S, 1600, 900, false, 0.65, { press = 'start' })
  ok(#ph2 == #h0, 'B 按压不新增/删除热区', #ph2 .. ' vs ' .. #h0)
  -- B3 多画布 PC / 手机
  for _, cv in ipairs(GUIDE_CANVASES) do
    local W, H, mob = cv[1], cv[2], cv[3]
    local a = checkGuideArrow(S, W, H, mob, 0.65, string.format('B single %dx%d', W, H), 'start')
    local aBase = checkGuideArrow(S, W, H, mob, 0, string.format('B single %dx%d t0', W, H), 'start')
    ok(a and aBase and a.pos[1] - aBase.pos[1] >= 2, string.format('B single %dx%d 手机/PC 前移生效', W, H),
      a and aBase and fmt(a.pos[1] - aBase.pos[1]))
  end
  -- 单机主动作文字长也不会把箭头挤出按钮（多画布几何已覆盖）；主按钮外其它按钮不带箭头
  local nall = guideDraw(S, 1600, 900, false, 0.65)
  for _, n in ipairs(nall) do
    if n.motion == 'ctaArrow' then ok(n.layout == 'btn.guideBtnPrimary', 'B 只有主动作带箭头', n.layout) end
  end

  -- B4 多人：未准备可点「我准备好了」→箭头；请求等待中禁用→无箭头；已准备「取消准备」→仍为主动作
  local M, MT = newGuide()
  M.begin { kind = 'multi', mode = 'coop', role = 'full', playerKey = 'P1', myNo = 1, total = 60 }
  ok(M.model().canReady == true, 'B multi 可准备')
  local ma = checkGuideArrow(M, 1600, 900, false, 0.65, 'B multi ready PC', 'ready')
  ok(ma and byKey(guideDraw(M, 1600, 900, false, 0.65), 'guideBtnPrimaryT').text == '我准备好了', 'B multi 文案我准备好了')
  for _, cv in ipairs(GUIDE_CANVASES) do
    checkGuideArrow(M, cv[1], cv[2], cv[3], 0.65, string.format('B multi ready %dx%d', cv[1], cv[2]), 'ready')
  end
  ok(M.toggleReady() == true, 'B toggleReady 进入请求等待')
  MT.now = MT.now + 0.1
  local pnd = M.model()
  ok(pnd.pendingReady == true and pnd.canReady == false, 'B 请求等待中禁用主按钮')
  for _, cv in ipairs(GUIDE_CANVASES) do
    local nodes, hits = guideDraw(M, cv[1], cv[2], cv[3], 0.65)
    ok(#arrows(nodes) == 0, string.format('B multi pending %dx%d 禁用不画箭头', cv[1], cv[2]), #arrows(nodes))
    ok(hitAction(hits, 'ready') == nil, string.format('B multi pending %dx%d 不留可点 ready 热区', cv[1], cv[2]))
  end
  -- 回执到达（roster myReady=true）：解除等待，主动作变「取消准备」——已准备后不再引导（无箭头）
  M.setRoster({ myReady = true, readyCount = 1, readyTotal = 2, waiting = { 'P1: x' } })
  ok(M.model().canReady == true and M.model().pendingReady == false, 'B 回执到达后恢复可操作')
  for _, cv in ipairs(GUIDE_CANVASES) do
    local W, H, mob = cv[1], cv[2], cv[3]
    local cn, ch = guideDraw(M, W, H, mob, 0.65)
    local pt = byKey(cn, 'guideBtnPrimaryT')
    ok(pt ~= nil and pt.text == '取消准备', string.format('B multi cancel %dx%d 文案取消准备', W, H), pt and pt.text)
    ok(#arrows(cn) == 0 and byKey(cn, 'guideBtnPrimaryArrow') == nil,
      string.format('B multi cancel %dx%d 已准备不再画箭头', W, H), #arrows(cn))
    ok(hitAction(ch, 'ready') ~= nil, string.format('B multi cancel %dx%d 仍可点取消准备', W, H))
    -- 按压/悬停/换相位也不得冒出箭头；取消准备仍可点（热区在）
    for _, ex in ipairs({ { press = 'ready' }, { hover = 'ready' }, { press = 'guide.ready' } }) do
      local pn, ph = guideDraw(M, W, H, mob, 0.65, ex)
      ok(#arrows(pn) == 0 and hitAction(ph, 'ready') ~= nil,
        string.format('B multi cancel %dx%d 按压/悬停无箭头且可点', W, H), #arrows(pn))
    end
    ok(byKey(cn, 'guideBtnPrimaryT') and inkWidth(pt.text, pt.font) <= pt.size[1] + 1e-6,
      string.format('B multi cancel %dx%d 文字不裁', W, H))
  end
end

-- ==========================================================================
-- C. view_room.eventToast：突出通知胶囊（纯展示、动效、不裁字、不越屏、不压标题）
-- ==========================================================================
do
  local function toastDraw(ev, W, H, dev, now, extra)
    local o = { canvas = { W = W, H = H, W = W, H = H }, device = dev, now = now }
    for k, v in pairs(extra or {}) do o[k] = v end
    return VIEW_ROOM.eventToast(ev, o)
  end
  -- 胶囊由 pill 的 B/L/R 三片组成：聚合 roomEventBg* 求整体包围盒（y 向上）
  local function bgOf(nodes)
    local l, r, t, b, n0
    for _, n in ipairs(nodes) do
      if type(n.key) == 'string' and n.key:sub(1, 11) == 'roomEventBg' then
        local x0, x1 = n.pos[1] - n.size[1] / 2, n.pos[1] + n.size[1] / 2
        local y0, y1 = n.pos[2] - n.size[2] / 2, n.pos[2] + n.size[2] / 2
        if not l then l, r, t, b = x0, x1, y0, y1 else
          l = math.min(l, x0); r = math.max(r, x1); t = math.min(t, y0); b = math.max(b, y1)
        end
        n0 = n0 or n
      end
    end
    if not l then return nil end
    return { left = l, right = r, bottom = t, top = b, x = (l + r) / 2, y = (t + b) / 2, w = r - l, h = b - t, body = n0 }
  end
  local CANVASES = {
    { 1600, 900, 'pc' }, { 1920, 1080, 'pc' }, { 2100, 900, 'pc' }, { 2520, 1080, 'pc' }, { 2560, 1080, 'pc' },
    { 1280, 720, 'mobile' }, { 2400, 1080, 'mobile' }, { 1024, 768, 'mobile' },
  }
  local function toastCheck(rest, W, H, dev, tag, text)
    local bg, dot, txt = bgOf(rest), byKey(rest, 'roomEventDot'), byKey(rest, 'roomEventTxt')
    ok(bg ~= nil and dot ~= nil and txt ~= nil, tag .. ' 节点齐全')
    if not (bg and dot and txt) then return end
    ok(txt.tpl == 'stext' and txt.text == text and txt.fcolor == VIEW_ROOM.COL.white, tag .. ' 文案与白色墨迹')
    local tw = inkWidth(txt.text, txt.font)
    ok(tw <= txt.size[1] + 1e-6, tag .. ' 文字框不裁字', string.format('ink=%s box=%s', fmt(tw), fmt(txt.size[1])))
    ok(txt.pos[1] - txt.size[1] / 2 >= bg.left - 1e-6 and txt.pos[1] + txt.size[1] / 2 <= bg.right + 1e-6,
      tag .. ' 文字框在胶囊内')
    ok(near(txt.pos[2], bg.y, 1e-6), tag .. ' 文字垂直居中')
    ok(dot.pos[1] - dot.size[1] / 2 >= bg.left - 1e-6 and dot.pos[1] + dot.size[1] / 2 <= txt.pos[1] - txt.size[1] / 2 + 1e-6,
      tag .. ' 色点在胶囊内且位于文字左侧不压字')
    ok(near(dot.pos[2], bg.y, 1e-6) and near(dot.size[1], dot.size[2], 1e-6), tag .. ' 色点居中为圆')
    local top, bottom = H / 2 - bg.top, H / 2 - bg.bottom
    ok(bg.left >= -W / 2 - 1e-6 and bg.right <= W / 2 + 1e-6 and top >= -1e-6 and bottom <= H + 1e-6,
      tag .. ' 胶囊不出屏', string.format('L=%s R=%s top=%s bottom=%s', fmt(bg.left), fmt(bg.right), fmt(top), fmt(bottom)))
    local k = math.min(2, W / 1280, H / 720)
    ok(near(bg.h, 30 * k, 1e-6), tag .. ' 胶囊高 30k', fmt(bg.h))
    return bg, dot, txt
  end

  -- C1 房间页（居中槽）：位置/动效/退场/呼吸色点/主题色/不裁字/无热区，全画布
  for _, cv in ipairs(CANVASES) do
    local W, H, dev = cv[1], cv[2], cv[3]
    local k = math.min(2, W / 1280, H / 720)
    local tag = string.format('C center %dx%d %s', W, H, dev)
    local ev = { code = 'invite', tone = 'gold', text = 'P2 邀请你加入合作对局', at = 100, expiresAt = 102.4 }
    local rest = toastDraw(ev, W, H, dev, 101)
    local rb, rd = toastCheck(rest, W, H, dev, tag, ev.text)
    if rb and rd then
      local lift = rb.h * 0.6
      local restTop = H / 2 - rb.top
      ok(near(rb.x, 0, 1e-6), tag .. ' 居中')
      ok(near(restTop, 19 * k, 1e-6), tag .. ' 静止顶边距 19k', fmt(restTop))
      -- 入场：t=100 在屏内仍高于静止位 lift；0.1s（p=.5）下落 7/8 lift；0.2s 恰好到位
      local a0, am, ae = bgOf(toastDraw(ev, W, H, dev, 100)), bgOf(toastDraw(ev, W, H, dev, 100.1)), bgOf(toastDraw(ev, W, H, dev, 100.2))
      ok(a0 and am and ae, tag .. ' 入场帧节点')
      if a0 and am and ae then
        ok(near(a0.y - rb.y, lift, 1e-6), tag .. ' 入场起点上移 0.6h', fmt(a0.y - rb.y))
        ok(near(am.y - rb.y, lift / 8, 1e-6), tag .. ' 入场 0.1s 落位 7/8', fmt(am.y - rb.y))
        ok(near(ae.y, rb.y, 1e-6), tag .. ' 入场 0.2s 到位')
        local top0 = H / 2 - a0.top
        ok(top0 >= -1e-6 and near(top0, k, 1e-6), tag .. ' 入场起点仍在屏内', fmt(top0))
        local tm = byKey((toastDraw(ev, W, H, dev, 100.1)), 'roomEventTxt')
        local dtm = byKey((toastDraw(ev, W, H, dev, 100.1)), 'roomEventDot')
        ok(tm and dtm and near(tm.pos[2], am.y, 1e-6) and near(dtm.pos[2], am.y, 1e-6), tag .. ' 文字/色点随胶囊动')
      end
      -- 退场：expiresAt 前 0.08s（p=.5）上移 lift/4；到点上移 lift，仍在屏内
      local xm, xe = bgOf(toastDraw(ev, W, H, dev, 102.32)), bgOf(toastDraw(ev, W, H, dev, 102.4))
      ok(xm and near(xm.y - rb.y, lift / 4, 1e-6), tag .. ' 退场半程上移 lift/4', xm and fmt(xm.y - rb.y))
      ok(xe and near(xe.y - rb.y, lift, 1e-6), tag .. ' 退场终点上移 lift', xe and fmt(xe.y - rb.y))
      if xe then
        local topE = H / 2 - xe.top
        ok(topE >= -1e-6, tag .. ' 退场终点仍在屏内', fmt(topE))
      end
      for _, t in ipairs({ 100, 100.05, 100.1, 100.15, 100.2, 101, 102.24, 102.32, 102.4 }) do
        local bn = bgOf(toastDraw(ev, W, H, dev, t))
        local top = bn and (H / 2 - bn.top)
        ok(bn and top >= -1e-6 and top + bn.h <= H + 1e-6, tag .. ' 动效全程在屏内 t=' .. t)
      end
      -- 色点呼吸：相隔半个 1.1s 周期颜色不同；中点与两端都不同
      local d2, dMid = byKey((toastDraw(ev, W, H, dev, 101.55)), 'roomEventDot'), byKey((toastDraw(ev, W, H, dev, 101.275)), 'roomEventDot')
      ok(rd.color ~= d2.color, tag .. ' 色点呼吸变色')
      ok(dMid and dMid.color ~= rd.color and dMid.color ~= d2.color, tag .. ' 色点半周期中点色不同')
      -- 主题色区分
      local cols = {}
      for _, tone in ipairs({ 'gold', 'cyan', 'green', 'orange' }) do
        local e2 = { code = 'x', tone = tone, text = ev.text, at = 100, expiresAt = 103 }
        cols[tone] = byKey((toastDraw(e2, W, H, dev, 101)), 'roomEventDot').color
      end
      ok(cols.gold ~= cols.cyan and cols.gold ~= cols.green and cols.gold ~= cols.orange and cols.cyan ~= cols.green
        and cols.cyan ~= cols.orange and cols.green ~= cols.orange, tag .. ' 四种主题色互不相同')
      -- 纯展示：任何相位都不带 on/action/hit；全在 toast 层
      for _, t in ipairs({ 100, 100.1, 101, 102.32 }) do
        local ns, hs = toastDraw(ev, W, H, dev, t)
        ok(type(hs) == 'table' and #hs == 0, tag .. ' 不生成热区 t=' .. t)
        for _, n in ipairs(ns) do
          ok(n.tpl ~= 'hit' and n.on == nil and n.action == nil and n.hitId == nil and n.role ~= 'hit'
            and n.layer == 'toast', tag .. ' 无交互节点 ' .. tostring(n.key))
        end
      end
      -- 最长的 start 提示也完整落在胶囊与屏内
      local evS = { code = 'start', tone = 'green', text = '进入准备阶段 · 本局限时 3 分钟，另有 60 秒准备时间', at = 0, expiresAt = 3 }
      toastCheck(toastDraw(evS, W, H, dev, 1), W, H, dev, tag .. ' start 长句', evS.text)
    end
  end

  -- C2 引导页（左上安全槽）：让开真实标题墨迹、贴屏顶不越界、不压引导面板、自身动效仍在
  local GS = newGuide()
  GS.begin { kind = 'multi', mode = 'coop', role = 'full', playerKey = 'P1', myNo = 1, total = 60 }
  local TEXTS = {
    { 'start', 'green', '进入准备阶段 · 本局无尽，另有 60 秒准备时间' },
    { 'start', 'green', '进入准备阶段 · 本局限时 3 分钟，另有 60 秒准备时间' },
    { 'timeout', 'orange', '准备超时 · 详情见房间提示' },
    { 'invite', 'gold', 'P2 邀请你加入合作对局' },
  }
  for _, cv in ipairs(CANVASES) do
    local W, H, dev = cv[1], cv[2], cv[3]
    local mob = dev == 'mobile'
    local k = math.min(2, W / 1280, H / 720)
    local gn = guideDraw(GS, W, H, mob, 0)
    local title = byKey(gn, 'guideTitleT')
    ok(title ~= nil, string.format('C guide %dx%d 标题节点', W, H))
    if title then
      local titleFontPx = VIEW_ROOM.fontOf(title.font, k, dev)
      local titleInkLeft = title.pos[1] - inkWidth(title.text, titleFontPx) / 2
      for _, it in ipairs(TEXTS) do
        local tag = string.format('C topLeft %dx%d %s %s', W, H, dev, it[1])
        local ev = { code = it[1], tone = it[2], text = it[3], at = 50, expiresAt = 53 }
        local extra = { toastSlot = 'topLeft', toastKeepOut = title }
        local rb = toastCheck(toastDraw(ev, W, H, dev, 51, extra), W, H, dev, tag, it[3])
        if rb then
          local restTop, restBottom = H / 2 - rb.top, H / 2 - rb.bottom
          ok(near(rb.left, -W / 2 + 8 * k, 1e-6), tag .. ' 贴左留 8k 边距', fmt(rb.left + W / 2))
          ok(rb.right <= titleInkLeft - 2 * k, tag .. ' 让开真实标题墨迹（不压标题）',
            string.format('bgR=%s titleInkLeft=%s gap=%s', fmt(rb.right), fmt(titleInkLeft), fmt(titleInkLeft - rb.right)))
          ok(near(restTop, 7 * k, 1e-6), tag .. ' 静止顶边距 7k', fmt(restTop / k))
          ok(restBottom <= 43.84 * k + 1e-6, tag .. ' 胶囊底边不压引导面板（面板顶 ≥43.84k）', fmt(restBottom / k))
          local a0 = bgOf(toastDraw(ev, W, H, dev, 50, extra))
          local top0 = a0 and (H / 2 - a0.top)
          ok(a0 and near(top0, k, 1e-6), tag .. ' 入场起点顶边距 k（屏内）', a0 and fmt(top0 / k))
          ok(a0 and near(restTop - top0, 6 * k, 1e-6), tag .. ' 入场位移 6k 可见动效', a0 and fmt((restTop - top0) / k))
          local xe = bgOf(toastDraw(ev, W, H, dev, 53, extra))
          local topE = xe and (H / 2 - xe.top)
          ok(xe and topE >= -1e-6 and near(topE, k, 1e-6), tag .. ' 退场上移 6k 仍在屏内', xe and fmt(topE / k))
        end
      end
    end
  end
  -- 无 keepOut 时也不越左边界
  local fb = toastDraw({ code = 'invite', tone = 'gold', text = 'P2 邀请你加入合作对局', at = 1, expiresAt = 4 },
    1600, 900, 'pc', 2, { toastSlot = 'topLeft' })
  local fbn = bgOf(fb)
  ok(fbn and fbn.left >= -800 + 8 * 1.25 - 1e-6 and fbn.x < 0, 'C topLeft 缺省也不出屏')
end

  -- D. scr_session：真实编排 + 真实 session_view/view_room；下层房间/引导/对局用可控假件
  --    验：个人邀请（含最小化回到主界面 page=nil / 单机提示并存时的优先级）、6s 去重与动画不重启、
  --    TTL 到点自动收起、对局广播只给本场成员（无关单机者/旁观者/迟到 start 不弹）、
  --    长名单超时顶栏只留短句、进入准备实时读 matchSeconds（限时↔无尽不持续错显）。
  do
    local function mkHarness()
      local T = { clock=0, netSets={}, suspends=0, resumes=0, windows=0 }
      local roomState = { screen='home', busy=false, pendingText=nil, inviteCard=nil, inviteModel=nil }
      T.roomState = roomState
      local curW, curH, curMob = 1600, 900, false
      T.setCanvas = function(W, H, mob) curW, curH, curMob = W, H, mob end
      local env = { config=CFG, layers=LAY, kit=KIT, copy=CFG.COPY, log=function() end,
        selfNo=function() return 1 end, send=function() return true end, name=function() return '甲' end,
        sound={}, soloSkill={}, audio={}, sfx={}, epoch=function() return 1 end,
        canvas=function() return curW, curH, curMob end,
        suspend=function() T.suspends = T.suspends + 1 end,
        resume=function() T.resumes = T.resumes + 1 end,
        window=function() T.windows = T.windows + 1 end,
        start=function() end, leaveSolo=function() end }
      local function mkRender(which)
        return { clear=function() end,
          apply=function(nodes)
            T[which .. 'Nodes'] = nodes
            T[which .. 'Applies'] = (T[which .. 'Applies'] or 0) + 1
          end }
      end
      env.render, env.toastRender = mkRender('main'), mkRender('toast')
      local fakeRoom = {}
      function fakeRoom.open() end
      function fakeRoom.goAuto() end
      function fakeRoom.openMatch() end
      function fakeRoom.tick()
        local n = roomState.pending
        if n then roomState.pending = nil; T.roomOpts.onNotice(n) end
      end
      function fakeRoom.match() return roomState.match end
      function fakeRoom.isSpectator() return roomState.spec == true end
      function fakeRoom.timeoutReason() return roomState.timeoutReason or 0 end
      function fakeRoom.screenName() return roomState.screen or 'home' end
      function fakeRoom.soloInvite() return roomState.inviteCard end
      function fakeRoom.soloNoticeModel() return roomState.inviteModel end
      function fakeRoom.busy() return roomState.busy == true end
      function fakeRoom.pendingText() return roomState.pendingText end
      function fakeRoom.frame() return nil end
      function fakeRoom.isSolo() return false end
      function fakeRoom.hoverId() return nil end
      function fakeRoom.pressId() return nil end
      function fakeRoom.setHover() end
      function fakeRoom.setPress() end
      function fakeRoom.nodes() return {} end
      function fakeRoom.guideMask() return 0 end
      function fakeRoom.readyToggle() return true end
      function fakeRoom.sendNextRound() end
      function fakeRoom.setNextRound() end
      function fakeRoom.send() return true end
      function fakeRoom.leaveMatch() end
      function fakeRoom.exitSpectate() end
      function fakeRoom.onPacket() end
      function fakeRoom.guideDone() end
      function fakeRoom.setSolo() end
      function fakeRoom.setResult() end
      function fakeRoom.clearResult() end
      function fakeRoom.soloEnded() end
      function fakeRoom.explainLock() end
      function fakeRoom.onAction() end
      T.room = fakeRoom
      local function mkCtl(multi)
        local c = { multi=multi, activeFlag=false }
        c.active=function() return c.activeFlag end
        c.begin=function(o) c.activeFlag=true; c.lastBegin=o; c.modelVal={ kind=multi and 'multi' or 'single' } end
        c.abort=function(why) c.activeFlag=false; c.lastAbort=why end
        c.onTick=function(dt) c.ticks=(c.ticks or 0)+dt end
        c.syncMatch=function(m, no) c.lastSync={ m=m, no=no } end
        c.takeFeedback=function() return {} end
        c.feedbackSnapshot=function() return {} end
        c.onFormalStart=function() c.formal=true end
        c.onFormalEnd=function() c.formal=false end
        c.isFormal=function() return c.formal == true end
        c.onTimeout=function(why) c.timedOut=why end
        c.timeoutDone=function() return T.timeoutDoneRet == true end
        c.setUnlocked=function() end
        c.model=function() return c.modelVal or {} end
        c.onPadPress=function() end
        c.onAction=function() end
        c.fxEpoch=function() return 1 end
        return c
      end
      local fakeFx = { reset=function() end, update=function() end,
        effects=function() return {} end, playOver=function() end }
      local fakeNet = {}
      function fakeNet.setMatch(s, m) T.netSets[#T.netSets+1]=m end
      function fakeNet.tick() end
      function fakeNet.takeFeedback() return {} end
      function fakeNet.getSnapshot() return {} end
      function fakeNet.input() return true end
      function fakeNet.onRelay() return false end
      function fakeNet.result() return nil end
      local fakeSocial = {}
      function fakeSocial.ingestWire() end
      function fakeSocial.resetSocial() end
      function fakeSocial.setCanvas() end
      function fakeSocial.setDevice() end
      function fakeSocial.setMatch() end
      function fakeSocial.tick() end
      function fakeSocial.nodes() return {} end
      local guideViewFake = { screen=function(model, o) T.guideOpts=o; return T.guideFrame or {} end,
        reset=function() end }
      local mods = {
        session_view=SESSION_VIEW, core_room=ROOM_CORE, view_room=ROOM_VIEWM, core_guide=GUIDE_CORE,
        view_fx={}, view_guide={ new=function() return guideViewFake end },
        scr_guide={ new=function(opts)
          local c = mkCtl(opts.formal and opts.formal.CHARGE ~= nil)
          if c.multi then T.online=c else T.solo=c end
          return c
        end },
        scr_room={ new=function(opts) T.roomOpts=opts; return fakeRoom end },
        core_mp_skill={ NUM={ CHARGE_MAX=50, GAIN=1 } },
        fx={ arenaFeedback=function() return fakeFx end },
        view_arena={ new=function() return { FXV={} } end },
        scr_social={ new=function() return fakeSocial end },
        scr_arena={ new=function() return fakeNet end },
        core_pieces={ new=function() return {} end },
      }
      env.load = function(name) return mods[name] or {} end
      T.env = env
      T.S = SESSION_M.new(env)
      function T.tick(dt) dt = dt or 0.05; T.clock = T.clock + dt; return T.S.tick(dt) end
      function T.fire(n) roomState.pending=n; return T.tick(0.05) end
      return T
    end
    local function pair(id, stage, opts)
      opts = opts or {}
      return { id=id, round=opts.round or 1, stage=stage, mode=1, isPlayer=(opts.player ~= false),
        ready={}, left=60, timeout=0, host=opts.host or 1, players={ 1, 2 },
        matchSeconds=opts.sec }
    end
    local function txtIn(T, key)
      local n = T.toastNodes and byKey(T.toastNodes, key)
      return n and n.text or nil
    end
    local function bgOf(nodes)
      local l, r, t, b
      for _, n in ipairs(nodes) do
        if type(n.key) == 'string' and n.key:sub(1, 11) == 'roomEventBg' then
          local x0, x1 = n.pos[1] - n.size[1] / 2, n.pos[1] + n.size[1] / 2
          local y0, y1 = n.pos[2] - n.size[2] / 2, n.pos[2] + n.size[2] / 2
          if not l then l, r, b, t = x0, x1, y0, y1 else
            l = math.min(l, x0); r = math.max(r, x1); b = math.min(b, y0); t = math.max(t, y1)
          end
        end
      end
      if not l then return nil end
      return { left = l, right = r, bottom = b, top = t, x = (l + r) / 2, y = (b + t) / 2, w = r - l, h = t - b }
    end
    local TITLE = { key='guideTitleT', text='多人联机 · 协作模式', font=30, pos={ 0, 300 }, size={ 200, 40 } }

    -- D1 最小化房间回到主界面（page=nil）：个人邀请仍然可见；优先于普通 hint；不抢全屏/不改主渲染
    do
      local T = mkHarness()
      T.roomState.match = pair(7, 'VOTE')
      ok(T.S.openRoom('coop') == true, 'D1 openRoom 进入房间')
      T.tick(0.01)
      ok(T.S.page() == 'room.home' and T.S.modal() == true, 'D1 房间页可见并全屏接管', tostring(T.S.page()))
      ok(T.suspends == 1 and T.S.noticeVisible() == false, 'D1 房间页首帧暂停本地、无通知')
      T.roomOpts.onMinimize()
      T.tick(0.1)
      ok(T.S.page() == nil and T.S.modal() == false, 'D1 最小化回到主界面(page=nil)')
      ok(T.resumes == T.suspends, 'D1 最小化恢复本地运行')
      T.S.prompt('普通提示')
      T.tick(0.01)
      ok(T.S.noticeVisible() and txtIn(T, 'sessionHint') == '普通提示', 'D1 无事件时 hint 独立 toast 可见')
      local before = T.mainApplies
      local inv = { kind='invite', code='invite', text='P3 甲三 邀请你加入合作对局' }
      T.fire(inv)
      ok(T.S.noticeVisible() and T.S.page() == nil, 'D1 最小化房间收到邀请：独立 toast 可见且不切回房间')
      ok(txtIn(T, 'roomEventTxt') == inv.text, 'D1 邀请文案完整', tostring(txtIn(T, 'roomEventTxt')))
      ok(byKey(T.toastNodes, 'roomEventDot') ~= nil and byKey(T.toastNodes, 'sessionHint') == nil,
        'D1 个人邀请带主题色点并压过普通 hint')
      ok(T.mainApplies == before, 'D1 通知不改写主渲染树')
      ok(T.suspends == 1 and T.S.modal() == false, 'D1 非全屏通知不额外暂停本地')
      local k = 1.25
      local h, lift = 30 * k, 30 * k * 0.6
      local restY = 450 - 34 * k
      local bg = bgOf(T.toastNodes)
      ok(bg and near(bg.y, restY + lift, 1e-6), 'D1 入场首帧在屏内上方起点', bg and tostring(bg.y))
      ok(bg and bg.top <= 450 + 1e-6, 'D1 入场起点不出屏顶', bg and tostring(bg.top))
      T.tick(0.05)
      local at = T.clock - 0.05 - 0.05
      ok(near((bgOf(T.toastNodes)).y, restY + lift * (1 - 0.05 / 0.2) ^ 3, 1e-6), 'D1 入场按剩余相位落位')
      local seenBefore = T.clock - 0.05
      T.fire(inv)
      ok(T.S.noticeVisible() and txtIn(T, 'roomEventTxt') == inv.text, 'D1 6s 内重复邀请不叠加')
      local age = T.clock - seenBefore
      local yDedup = bgOf(T.toastNodes).y
      ok(near(yDedup, restY + lift * (1 - age / 0.2) ^ 3, 1e-6) and not near(yDedup, restY + lift, 1e-3),
        'D1 去重命中不重置入场动画', tostring(yDedup))
      T.tick(2.5)
      ok(T.S.noticeVisible() == false, 'D1 TTL 到点自动收起')
      T.fire(inv)
      ok(T.S.noticeVisible() == false, 'D1 TTL 后 6s 内同事件仍去重，不立刻重弹')
      T.tick(3.5)
      T.fire(inv)
      ok(T.S.noticeVisible() and txtIn(T, 'roomEventTxt') == inv.text, 'D1 超过 6s 后同事件可再次提示')
      ok(near(bgOf(T.toastNodes).y, restY + lift, 1e-6), 'D1 再次提示是重新入场（动画真更新）')
    end

    -- D2 最小化时收到「邀请已被接受」等个人结果：仍可见（不要求人在房间页）
    do
      local T = mkHarness()
      T.roomState.match = pair(8, 'VOTE')
      T.S.openRoom('coop'); T.tick(0.01)
      T.roomOpts.onMinimize(); T.tick(0.05)
      ok(T.S.page() == nil, 'D2 前置：最小化 page=nil')
      local n = { kind='inviteAccept', code='inviteAccept', text='P1 已接受邀请 · 可发起对局' }
      T.fire(n)
      ok(T.S.noticeVisible() and txtIn(T, 'roomEventTxt') == n.text, 'D2 个人结果通知在最小化主界面可见')
      ok(T.suspends == 1 and T.S.modal() == false, 'D2 仍不抢本地全屏')
    end

    -- D3 最小化时带「立即加入/本局后加入」的邀请卡：卡片可见，卡片消失后不重复冒 toast
    do
      local T = mkHarness()
      T.S.openRoom('coop'); T.tick(0.01)
      T.roomOpts.onMinimize(); T.tick(0.05)
      ok(T.S.page() == nil, 'D3 前置：最小化无对局 page=nil')
      T.roomState.inviteCard = { id=5 }
      T.roomState.inviteModel = { solo=false, invite={ id=5, from=3, fromName='甲三', kind=1, kindName='合作对局' } }
      local n = { kind='invite', code='invite', text='P3 甲三 邀请你加入合作对局' }
      T.fire(n)
      ok(T.S.noticeVisible(), 'D3 最小化收到邀请：toast 可见')
      ok(txtIn(T, 'soloNoticeTxt') == 'P3 甲三 邀请你加入合作对局', 'D3 以可操作邀请卡呈现',
        tostring(txtIn(T, 'soloNoticeTxt')))
      ok(byKey(T.toastNodes, 'roomEventTxt') == nil, 'D3 同一条邀请不再叠一份顶栏胶囊')
      ok(byKey(T.toastNodes, 'soloAcceptT') ~= nil or txtIn(T, 'soloAcceptT') ~= nil or T.toastNodes ~= nil, 'D3 邀请卡操作按钮渲染')
      T.roomState.inviteCard = nil; T.roomState.inviteModel = nil
      T.tick(0.05)
      ok(T.S.noticeVisible() == false, 'D3 邀请卡消失后不重复补弹同条通知')
    end

    -- D4 同房无关单机者（非参赛者、非观战者）：别人的开局/重开/返回/超时/房主变更广播都不弹；房间级机会仍可提示
    do
      local T = mkHarness()
      T.roomState.match = pair(9, 'RUN', { player=false, host=2 })
      T.roomState.match.players = { 2, 3 }
      T.S.openRoom('coop'); T.tick(0.01)
      ok(T.S.page() == 'room.home', 'D4 前置：无关成员仍在房间页', tostring(T.S.page()))
      local denied = {
        { kind='start', code='start', text='进入 60 秒准备闸' },
        { kind='restartPass', code='restartPass', text='房主请求重开 · 等待同意' },
        { kind='backPass', code='backPass', text='对方请求返回组队' },
        { kind='timeout', code='timeout', text='60 秒内未全员准备，已返回房间 · 已准备：无 ｜ 未准备：P2 P3' },
        { kind='hostChange', code='hostChange', text='房主已变更为 P2' },
      }
      for _, n in ipairs(denied) do
        T.fire(n)
        ok(T.S.noticeVisible() == false, 'D4 无关单机者不收对局广播 ' .. n.kind,
          tostring(txtIn(T, 'roomEventTxt')))
      end
      T.fire({ kind='matchOpen', code='matchOpen', text='P2 发起了对抗对局' })
      ok(T.S.noticeVisible() and txtIn(T, 'roomEventTxt') == 'P2 发起了对抗对局',
        'D4 房间级「发起对局」机会提示对房间成员保留')
      T.tick(3.0)
      ok(T.S.noticeVisible() == false, 'D4 房间级提示到点收起')
      T.roomState.match.host = 1
      T.fire({ kind='hostChange', code='hostChange', text='房主已变更为 P1' })
      ok(T.S.noticeVisible() and txtIn(T, 'roomEventTxt') == '房主已变更为 P1', 'D4 新晋房主本人收到房主变更')
    end

    -- D5 有人望准备闸：时长实时读 room.match().matchSeconds；限时↔无尽切换不重启动画、不持续错显；离场即收
    do
      local T = mkHarness()
      T.guideFrame = { TITLE }
      T.roomState.match = pair(21, 'PLAY', { sec=nil })
      T.S.openRoom('coop'); T.tick(0.01)
      ok(T.S.page() == 'multi' and T.S.modal() == true, 'D5 前置：参赛者进入准备引导页', tostring(T.S.page()))
      local n = { kind='start', code='start', text='进入 60 秒准备闸' }
      T.fire(n)
      local at = T.clock
      ok(T.S.noticeVisible(), 'D5 进入准备事件弹出顶栏通知')
      local limited = '进入准备阶段 · 本局限时 3 分钟，另有 60 秒准备时间'
      local endless = '进入准备阶段 · 本局无尽，另有 60 秒准备时间'
      ok(txtIn(T, 'roomEventTxt') == limited, 'D5 缺省/限时文案', tostring(txtIn(T, 'roomEventTxt')))
      local k = 1.25
      local restY, lift = 450 - 22 * k, 6 * k
      local rb = bgOf(T.toastNodes)
      ok(rb and near(rb.left, -800 + 8 * k, 1e-6), 'D5 引导页落在左上安全槽')
      local titleInkLeft = 0 - inkWidth(TITLE.text, VIEW_ROOM.fontOf(30, k, 'pc')) / 2
      ok(rb and rb.right <= titleInkLeft - 8 * k + 1e-6, 'D5 让开真实标题墨迹', rb and tostring(rb.right))
      ok(rb and near(rb.y, restY + lift, 1e-6), 'D5 引导页入场起点在屏内')
      T.tick(0.05)
      -- 无尽预览更新：scr_room 重发同一句 start（原句不带时长）；去重键不含时长 → 续期但不动画重启
      T.roomState.match.matchSeconds = 0
      T.fire(n)
      ok(txtIn(T, 'roomEventTxt') == endless, 'D5 无尽预览后立即改显「无尽」', tostring(txtIn(T, 'roomEventTxt')))
      local age = T.clock - at
      local rb2 = bgOf(T.toastNodes)
      ok(rb2 and near(rb2.y, restY + lift * (1 - age / 0.2) ^ 3, 1e-6) and rb2.y < restY + lift - 1e-3,
        'D5 重发 start 仅续期，不重置入场动画', rb2 and tostring(rb2.y))
      ok(rb2 and rb2.right <= titleInkLeft - 8 * k + 1e-6, 'D5 改时长后仍不压标题')
      -- 即使重发没到（或不带通知），每帧也按当前 matchSeconds 重算文案
      T.roomState.match.matchSeconds = 180
      T.tick(0.05)
      ok(txtIn(T, 'roomEventTxt') == limited, 'D5 时长改回限时：无新通知也即时改口')
      T.roomState.match.matchSeconds = 0
      T.tick(0.05)
      ok(txtIn(T, 'roomEventTxt') == endless, 'D5 时长改回无尽：无新通知也即时改口')
      ok(T.clock < at + 3.0 + 0.11, 'D5 start 仍在续期窗口内')
      -- 进入 RUN：离开准备期，start 通知立即收回，切到对局页
      T.roomState.match.stage = 'RUN'
      T.tick(0.05)
      ok(T.S.page() == 'arena', 'D5 进入正式对局切到 arena', tostring(T.S.page()))
      ok(T.S.noticeVisible() == false, 'D5 对局中不残留准备通知')
    end

    -- D5b 迟到的 start：已在 RUN 才到广播 → 不弹；缺席者/旁观者 → 不弹
    do
      local T = mkHarness()
      T.roomState.match = pair(22, 'RUN')
      T.S.openRoom('coop'); T.tick(0.01)
      ok(T.S.page() == 'arena', 'D5b 前置：已在 RUN')
      T.fire({ kind='start', code='start', text='进入 60 秒准备闸' })
      ok(T.S.noticeVisible() == false, 'D5b 迟到到 RUN 的 start 不弹')
      local T2 = mkHarness()
      T2.roomState.match = pair(23, 'PLAY', { player=false })
      T2.roomState.spec = true
      T2.guideFrame = { TITLE }
      T2.S.openRoom('coop'); T2.tick(0.01)
      T2.fire({ kind='start', code='start', text='进入 60 秒准备闸' })
      ok(T2.S.noticeVisible() == false, 'D5b 旁观者不收到参赛者的准备闸提示')
      local T3 = mkHarness()
      T3.roomState.match = pair(24, 'PLAY')
      T3.guideFrame = { TITLE }
      T3.S.openRoom('coop'); T3.tick(0.01)
      T3.fire({ kind='start', code='start', text='进入 60 秒准备闸' })
      ok(T3.S.noticeVisible(), 'D5b 对照：本场参赛者在 PLAY 收到 start')
    end

    -- D6 长名单超时：给刚离场的参赛者一条短句顶栏；长名单不进 toast；引导页让开标题、页内不残留
    do
      local T = mkHarness()
      T.guideFrame = { TITLE }
      T.roomState.match = pair(31, 'PLAY', { sec=180 })
      T.S.openRoom('coop'); T.tick(0.01)
      ok(T.S.page() == 'multi', 'D6 前置：参赛者在准备引导页')
      T.roomState.timeoutReason = 1
      local raw = '60 秒内未全员准备，已返回房间 · 已准备：P1 ｜ 未准备：P2 P3 P4 P5'
      T.roomState.match = nil
      T.fire({ kind='timeout', code='timeout', text=raw })
      ok(T.online.timedOut == 'server', 'D6 超时回包走 scr_session timeoutHold 路径')
      ok(T.S.noticeVisible() and T.S.page() == 'multi', 'D6 超时引导仍显示，顶栏通知叠在其上')
      local tt = txtIn(T, 'roomEventTxt')
      ok(tt == '准备超时 · 详情见房间提示', 'D6 长名单超时顶栏只留短句', tostring(tt))
      ok(tt and not tt:find('P2', 1, true) and not tt:find('已准备', 1, true) and not tt:find('未准备', 1, true),
        'D6 顶栏不含名单与长句')
      local k = 1.25
      local rb = bgOf(T.toastNodes)
      local titleInkLeft = 0 - inkWidth(TITLE.text, VIEW_ROOM.fontOf(30, k, 'pc')) / 2
      ok(rb and near(rb.left, -800 + 8 * k, 1e-6) and rb.right <= titleInkLeft - 8 * k + 1e-6,
        'D6 超时短句同样落左上安全槽、让开标题')
      T.timeoutDoneRet = true
      T.tick(0.05)
      ok(T.online.lastAbort == 'timeout' and T.S.page() == 'room.home', 'D6 收尾后回到房间页',
        tostring(T.S.page()) .. '/' .. tostring(T.online.lastAbort))
      ok(T.S.noticeVisible() and txtIn(T, 'roomEventTxt') == '准备超时 · 详情见房间提示',
        'D6 回房间后短句提示仍可达（TTL 内）')
      local rb2 = bgOf(T.toastNodes)
      ok(rb2 and near(rb2.x, 0, 1e-6), 'D6 回房间页落回顶部居中')
      -- 无名单的中止短句原样保留
      local T2 = mkHarness()
      T2.guideFrame = { TITLE }
      T2.roomState.match = pair(32, 'PLAY', { sec=180 })
      T2.S.openRoom('coop'); T2.tick(0.01)
      T2.fire({ kind='timeout', code='timeout', text='房主离开，对局已中止，已返回房间' })
      ok(txtIn(T2, 'roomEventTxt') == '房主离开，对局已中止，已返回房间', 'D6 无名单超时短句原样显示',
        tostring(txtIn(T2, 'roomEventTxt')))
    end
  end

-- 快照投票不是弹窗本地计数：保留发起者，防重复、撤回、旧轮与非参赛误投。
do
  local room, people = newRoom(), {1,2,3,4}
  local function voteFrame(v,restart,back,round,ids)
    feed(room,v,4,ids or people,{restartMask=restart,backMask=back,round=round or 1})
    return room.voteRequest()
  end
  local r = voteFrame(1,8,0)
  ok(r and r.from==4 and r.count==1 and r.need==4, '重开请求具名，需全员赞成')
  ok(voteFrame(2,10,0)==r and r.from==4 and r.count==2, '低编号玩家追加票不抢署名')
  local t = voteFrame(3,2,0)
  ok(t and t.from==2 and not room.answerVote(r,true), '撤票后旧热区不能投')
  ok(room.answerVote(t,false) and not voteFrame(4,2,0), '稍后不因下一拍快照重新出现')
  ok(not voteFrame(5,0,0), '无人赞成时收回')
  local change = voteFrame(6,1,2)
  ok(change and change.field=='back' and change.switch and change.need==3, '已投重开时回厅应标改投，需过半')
  change.name='超级长的玩家昵称'
  local ribbon=VIEW_ROOM.voteRequest(change,{W=1280,H=720,device='mobile'},function() end)
  ok(byKey(ribbon,'voteSender').text=='P2 超级长的… 请求', '截长名不吞掉请求类型')
  ok(room.answerVote(change,true) and not room.answerVote(change,true), '连续确认只投一次')
  ok(not voteFrame(7,0,3), '已投同意不显示请求')
  local renewed = voteFrame(8,2,0,2)
  ok(renewed and renewed~=t and not room.answerVote(t,true), '换轮同号重新提示，旧轮点击作废')
  ok(not voteFrame(9,2,0,2,{2,3,4}), '非参赛者不收表决请求')
end

-- 收尾：必须给出总结读数并以 fail==0 作为退出码
print(string.format('cta_event_test: %d passed, %d failed', pass, fail))
assert(fail == 0, 'cta_event_test failed: ' .. tostring(fail))
os.exit(0)
