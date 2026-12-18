--[[==========================================================================
 tetris/scr_social.lua —— 比赛屏社交与操作控制器（纯逻辑，不碰引擎）
 ----------------------------------------------------------------------------
 这一层把「比赛屏的交互」变成状态与语义事件：
   · 落点标记：参与者点自己盘面一列 / 标记按钮（PC: M → ←→ → Enter）→ 限频后发 MARK；
     收到的 MARK 仅本队本盘可见、每人只留 1 个（新替旧）、TTL 3.5s、全场 ≤4；观战者不显示/不能发标记。
   · 情绪快捷消息：6 条（稳住/加油/漂亮/谢谢救场/没关系/太棒了，覆盖鼓励/称赞/感谢/安慰/庆祝），
     每人 2s 内 ≤1 条、10s 内 ≤4 条、TTL 4s、最多保留 5 条；超限/太快要给可见提示（onHint）。
   · 关注方块组：仅观战者；点分组卡片或 ←→ 切换；本地状态，不占网络。
   · 申请下一局：仅观战者；走 room C2S 52（{a=1/0,b=matchId,c=round}）；本地乐观 applied + pending。
   · pad 输入转发：arena.left/right/rot/soft/hard/hold/skill → onInput(action)；松手 leftUp/rightUp；
     按本机职责裁剪（行动手 4 键 / 旋转手 3 键 / 单人或技能期全控 7 键 / 观战无键）。
   · 回厅/退出观战：arena.leave / arena.exitSpectate → onLeave('leave'|'exitSpectate')。

 线协议（与 sync/room 2026-12-14 对齐，唯一真源 = M.WIRE/M.encode/M.decode）：
   C2S 53 MARK  {a=board(1/2), b=col, c=row(0=自动), d=group}
   C2S 54 EMOTE {a=kindCode(1..5), b=msgCode(1..6)}
   S2C 69 MARK  {a=from, b=board, c=col, d=row, e=group, f=colorIdx}
   S2C 70 EMOTE {a=from, b=kindCode, c=msgCode}
   msgCode 1..6 = steady稳住 / cheer加油 / nice漂亮 / thanks谢谢救场 / comfort没关系 / great太棒了
   kindCode 1..5 = encourage鼓励 / praise称赞 / thanks感谢 / comfort安慰 / celebrate庆祝
   nextRound 不走 social 号段，走 room 52。

 注入（spec，全部由 main 接线；本模块不 require、不 print）：
   view          = view_arena 实例（必需；S.model/actionOf）
   now           = function() -> 秒（浮点）
   send          = function(evt) -> bool      -- 语义出站；lead/sync 用 M.encode(evt) 编码
   sendWire      = function(kind,a,b,c,d,e,f,g) -- 可选：无 send 时的直发通道（内部用 M.encode）
   sendNextRound = function(on, matchId, round) -- 可选：room 52；缺省走 send({type='nextRound',...})
   onInput       = function(action)           -- arena/sync 输入（left/right/rot/soft/hard/hold/skill/leftUp/rightUp）
   onLeave       = function(kind)             -- 'leave'=请求回大厅 / 'exitSpectate'=退出观战
   onHint        = function(msg)              -- 被限频/拒绝时的可见提示
   onFollow / onHover / onPress / onActivate / onNextRound / onSocialWire（可选转发钩子）
   limits        = 覆盖 M.LIMIT（秒）；selfId / spectator / canvas / device 可选初值
   socialView    = view_social 实例（可选；仅用于取 catalog 文案，不必须）

 方法：S.setMatch(match, snap, o) / S.update(match, snap) / S.setSnap(snap) / S.setSelf(no) /
       S.setSpectator(b) / S.setCanvas(w,h) / S.setDevice(d) / S.model(o) / S.nodes(o) /
       S.tick() / S.sigKey() / S.state() / S.activate(id) / S.press(id, down) / S.hover(id, on) /
       S.onKey(norm) / S.ingest(evt) / S.ingestWire(kind,a..g) / S.sendEmote(id) / S.sendMarker(col) /
       S.toggleMark() / S.moveAim(d) / S.toggleFollow(gid) / S.toggleNextRound() / S.cancelMark() / S.resetSocial()
 真实 main（scr_session.S.key）键映射：help(H/E)→'mark'、restart(R)→'confirm'、settle(Q)→'nextRound'、
 CraftspersonKey1..6→'emote1..6'、back(V)→参与者交 main room.leaveMatch()/观战 'exitSpectate'；
 标记态 ←→ 被本控制器消费（瞄准），↑↓/其它键返回 false 交 main→arena（不抢玩法键）。
 旧轮隔离：match.id 或 match.round 变化时清空 markers/toasts/follow/markMode/next 与限频窗口；
            ingest 带 round/matchId 且与当前不符时丢弃。
 契约：Lua 5.3；chunk 顶层只有表与函数；return M + M.new(spec)。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-scr-social'

-- 线协议常量（与 sync/room 对齐；room 已把 53/54 让给 court/social）
M.WIRE = {
  C2S = { MARK = 53, EMOTE = 54 },
  S2C = { MARK = 69, EMOTE = 70 },
  NEXT_ROUND = 52,
  CS2 = { MARK = 69, EMOTE = 70 },
}

-- 情绪目录（与 view_social.M.CATALOG 同码表；码值即线协议）
M.CATALOG = {
  { id = 'steady',  code = 1, kind = 'encourage', kindCode = 1, text = '稳住' },
  { id = 'cheer',   code = 2, kind = 'encourage', kindCode = 1, text = '加油' },
  { id = 'nice',    code = 3, kind = 'praise',    kindCode = 2, text = '漂亮' },
  { id = 'thanks',  code = 4, kind = 'thanks',    kindCode = 3, text = '谢谢救场' },
  { id = 'comfort', code = 5, kind = 'comfort',   kindCode = 4, text = '没关系' },
  { id = 'great',   code = 6, kind = 'celebrate', kindCode = 5, text = '太棒了' },
}
M.BY_ID, M.BY_CODE, M.KIND_CODE, M.KIND_BY_CODE = {}, {}, {}, {
  [1] = 'encourage', [2] = 'praise', [3] = 'thanks', [4] = 'comfort', [5] = 'celebrate',
}
for i = 1, #M.CATALOG do
  local c = M.CATALOG[i]
  M.BY_ID[c.id] = c
  M.BY_CODE[c.code] = c
  M.KIND_CODE[c.kind] = c.kindCode
end

-- 限频/过期（秒；与 view_social.M.LIMIT 数值一致）
M.LIMIT = {
  markLife = 3.5,
  emoteLife = 4.0,
  markGap = 1.5,
  emoteGap = 2.0,
  emoteBurst = 4,
  emoteBurstWindow = 10.0,
  maxMarkers = 4,
  maxToasts = 5,
  nextPendingTimeout = 3.0,
}

-- v6.92：触屏按住连发。正式接线由 scr_session 注入单机 UI_KIT 的节拍。
-- 只对 left/right/soft 生效；core_arena/scr_arena 每次 input 只走一格，不内置 DAS，
-- 所以由本控制器在 tick 里按 st.pressed 重发。每次重发前重新过 actionAllowed：
-- 松手、观战、结算、死亡、职责切换/技能结束导致失权，当拍立即停发并补 release。
M.REPEAT = { DELAY = 0.26, RATE = 0.075, ACTIONS = { left = true, right = true, soft = true } }

-- 53 的第 0 列不是棋盘坐标。服务端验证 e=round、仅转同队，d 槽复带场次供接收端拒旧包。
local pings = { left=1, right=2, soft=3, hard=4, rot=5, hold=6, skill=7 }
local pingText = { '往左移', '往右移', '加速下落', '直接落下', '转一下', '暂存一下', '放技能' }

-- 语义事件 → 线协议载荷 {kind,a,b,c,d,e,f,g}（sync sendWire / room 均可直接发）
M.encode = function(evt)
  if type(evt) ~= 'table' then return nil end
  local t = evt.type
  if t == 'ping' then
    return {kind=M.WIRE.C2S.MARK, a=evt.board, b=0, c=evt.code,
      d=evt.matchId*32+evt.round, e=evt.round, f=0, g=0}
  elseif t == 'mark' then
    -- server 2026-12-14：C2S 53 = {a=board,b=col,c=row,d=group,e=round}（e=当前 match.round；0/缺省会被丢弃）
    return { kind = M.WIRE.C2S.MARK,
      a = math.floor(tonumber(evt.board) or 0),
      b = math.floor(tonumber(evt.col) or 0),
      c = math.floor(tonumber(evt.row) or 0),
      d = math.floor(tonumber(evt.group) or 0),
      e = math.floor(tonumber(evt.round) or 0), f = 0, g = 0 }
  elseif t == 'emote' then
    local m = M.BY_ID[tostring(evt.msgId or '')] or M.BY_CODE[tonumber(evt.code) or -1]
    local kindCode = evt.kindCode or (m and m.kindCode) or M.KIND_CODE[tostring(evt.kind or '')] or 0
    local code = evt.code or (m and m.code) or 0
    return { kind = M.WIRE.C2S.EMOTE,
      a = math.floor(tonumber(kindCode) or 0), b = math.floor(tonumber(code) or 0),
      c = 0, d = 0, e = 0, f = 0, g = 0 }
  elseif t == 'nextRound' then
    -- 也可被 room 52 使用：a=on, b=matchId, c=round
    return { kind = M.WIRE.NEXT_ROUND, a = evt.on and 1 or 0,
      b = math.floor(tonumber(evt.matchId) or 0), c = math.floor(tonumber(evt.round) or 0),
      d = 0, e = 0, f = 0, g = 0 }
  end
  return nil
end

-- 线协议载荷 → 语义事件（kind=69/70；a=from）
M.decode = function(kind, a, b, c, d, e, f, g)
  kind = tonumber(kind)
  if kind == M.WIRE.S2C.MARK then
    -- server 2026-12-14：S2C 69 = {a=from,b=board,c=col,d=row,e=group,f=0}（f 保留；组色按 from 所在组查）
    if tonumber(c) == 0 then
      local stamp = tonumber(e) or 0
      return {type='ping',from=tonumber(a),board=tonumber(b),code=tonumber(d),
        matchId=math.floor(stamp/32),round=stamp%32}
    end
    local ci = math.floor(tonumber(f) or 0)
    return { type = 'mark', from = math.floor(tonumber(a) or 0),
      board = math.floor(tonumber(b) or 0), col = math.floor(tonumber(c) or 0),
      row = math.floor(tonumber(d) or 0), group = math.floor(tonumber(e) or 0),
      colorIdx = (ci > 0) and ci or nil }
  elseif kind == M.WIRE.S2C.EMOTE then
    local kindCode = math.floor(tonumber(b) or 0)
    local code = math.floor(tonumber(c) or 0)
    local m = M.BY_CODE[code]
    return { type = 'emote', from = math.floor(tonumber(a) or 0),
      kindCode = kindCode, kind = M.KIND_BY_CODE[kindCode] or (m and m.kind),
      msgId = m and m.id or nil, code = code }
  end
  return nil
end

-- 语义事件 → 线协议名（测试/接线自检用）
M.evtForWire = function(kind, a, b, c, d, e, f, g) return M.decode(kind, a, b, c, d, e, f, g) end

M.new = function(spec)
  spec = spec or {}
  local V = spec.view
  local log = spec.log or function() end
  local nowFn = spec.now or function() return 0 end
  local onInput = spec.onInput
  local onLeave = spec.onLeave
  local onHint = spec.onHint
  local REPEAT_DELAY = tonumber(spec.repeatDelay) or M.REPEAT.DELAY
  local REPEAT_RATE = tonumber(spec.repeatRate) or M.REPEAT.RATE
  if REPEAT_RATE <= 0 then REPEAT_RATE = M.REPEAT.RATE end
  local LIM = {}
  for k, v in pairs(M.LIMIT) do LIM[k] = v end
  if type(spec.limits) == 'table' then
    for k, v in pairs(spec.limits) do if tonumber(v) ~= nil then LIM[k] = tonumber(v) end end
  end

  local function now()
    local ok, v = pcall(nowFn)
    if ok and type(v) == 'number' then return v end
    return 0
  end
  local function clampInt(v, lo, hi)
    v = math.floor(tonumber(v) or lo)
    if v < lo then v = lo elseif v > hi then v = hi end
    return v
  end

  local S = {}
  S.view = V
  S.LIMIT = LIM

  local st = {
    match = nil, snap = nil, selfNo = nil, spectator = nil,
    markers = {}, toasts = {}, follow = nil,
    markMode = false, aimCol = nil,
    nextApplied = false, nextPending = false, nextTarget = nil, nextAt = -1e9, nextAcked = false,
    emoteTimes = {}, lastEmoteAt = -1e9, lastMarkAt = -1e9,
    hover = nil, press = nil, focus = nil, pressed = {}, repeatAt = {},
    springAt = {},
    lastHint = nil, lastHintAt = -1e9, hintCount = 0,
  }
  local canvas = spec.canvas or { W = 1600, H = 900 }
  local device = (spec.device == 'mobile') and 'mobile' or 'pc'
  local selfFn = spec.selfId
  local specSpectator = spec.spectator

  local function hint(msg)
    if msg == nil or msg == '' then return end
    st.lastHint = msg
    st.lastHintAt = now()
    st.hintCount = st.hintCount + 1
    log('social hint: ' .. tostring(msg))
    if onHint then pcall(onHint, msg) end
  end

  local function selfNoOf()
    local v = st.selfNo
    if v == nil and type(selfFn) == 'function' then
      local ok, r = pcall(selfFn)
      if ok then v = r end
    elseif v == nil then v = selfFn end
    v = tonumber(v)
    if v then v = math.floor(v) end
    return v
  end
  local function matchIdOf()
    local mt = st.match
    if mt then
      local v = mt.id or mt.matchId
      if v ~= nil then return math.floor(tonumber(v) or 0) end
    end
    if st.snap then return math.floor(tonumber(st.snap.matchId) or 0) end
    return 0
  end
  local function roundOf()
    local mt = st.match
    if mt and mt.round ~= nil then return math.floor(tonumber(mt.round) or 0) end
    if st.snap then return math.floor(tonumber(st.snap.round) or 0) end
    return 0
  end

  local function socialState()
    local t = now()
    return {
      markers = st.markers, toasts = st.toasts, follow = st.follow,
      markMode = st.markMode, aimCol = st.aimCol,
      nextApplied = st.nextApplied, nextPending = st.nextPending,
      emoteReady = (t - st.lastEmoteAt) >= LIM.emoteGap,
      markReady = (t - st.lastMarkAt) >= LIM.markGap,
      now = t,
    }
  end

  -- 当前视图模型（需要 view；无 view 时用最小推断兜底：仅用于无视图控制器测试）
  local function model(o)
    o = o or {}
    local sno = selfNoOf()
    local specv = st.spectator
    if specv == nil then specv = specSpectator end
    local ctx = {
      canvas = o.canvas or canvas, device = o.device or device,
      selfId = sno, spectator = specv,
      social = socialState(), now = now(),
      hover = (o.hover ~= nil) and o.hover or st.hover,
      press = (o.press ~= nil) and o.press or st.press,
      focus = (o.focus ~= nil) and o.focus or st.focus,
      socialHint = o.socialHint,
    }
    if V and V.model then return V.model(st.match, st.snap, ctx) end
    return nil
  end

  local function spectatorNow()
    local m = model()
    if m then return m.spectator == true end
    if st.spectator ~= nil then return st.spectator == true end
    if specSpectator ~= nil then return specSpectator == true end
    return false
  end

  local function dispatchSend(evt)
    local sent = false
    if spec.send then
      local ok, r = pcall(spec.send, evt)
      sent = ok and (r ~= false)
    end
    if not sent and spec.sendWire then
      local w = M.encode(evt)
      if w then
        local ok, res = pcall(spec.sendWire, w.kind, w.a, w.b, w.c, w.d, w.e, w.f, w.g)
        sent = ok and res ~= false
      end
    end
    if not sent then log('social send NO-TRANSPORT type=' .. tostring(evt.type)) end
    return sent
  end

  local function emitInput(action)
    if not action then return false end
    if type(onInput) ~= 'function' then
      log('social input NO-SINK ' .. tostring(action))
      return false
    end
    local ok, r = pcall(onInput, action)
    log('social input ' .. tostring(action) .. ' ok=' .. tostring(ok and r ~= false))
    return ok and (r ~= false)
  end

  local function trimToasts()
    while #st.toasts > LIM.maxToasts do table.remove(st.toasts, 1) end
  end
  local function trimMarkers()
    while #st.markers > LIM.maxMarkers do table.remove(st.markers, 1) end
  end

  local function addMarker(mk)
    -- 每人只留 1 个（新替旧）
    for i = #st.markers, 1, -1 do
      if st.markers[i].from == mk.from then table.remove(st.markers, i) end
    end
    st.markers[#st.markers + 1] = mk
    trimMarkers()
  end

  local function resetSocial()
    st.pingSent, st.pingReceived = nil, nil
    st.markers, st.toasts = {}, {}
    st.follow = nil
    st.markMode = false
    st.aimCol = nil
    st.nextApplied, st.nextPending, st.nextTarget, st.nextAt = false, false, nil, -1e9
    st.nextAcked = false
    st.emoteTimes = {}
    st.lastEmoteAt, st.lastMarkAt = -1e9, -1e9
    S.clearHeld(false) -- 离开旧局不向新局补发上一局的按键
    st.hover = nil
    st.springAt = {}
    log('social reset (new match/round)')
  end

  local function syncNextFromSnap()
    local snap = st.snap
    if type(snap) ~= 'table' then return end
    local sno = selfNoOf()
    local serverNext = nil
    local mask = tonumber(snap.nextRoundMask)
    if mask and sno and sno >= 1 and sno <= 16 then
      local bitv = math.floor(mask / (2 ^ (sno - 1))) % 2
      serverNext = (bitv == 1)
    end
    if serverNext == nil and type(snap.nextRound) == 'table' and sno then
      serverNext = snap.nextRound[sno] == true or snap.nextRound[tostring(sno)] == true
    end
    if serverNext == nil then return end
    if st.nextPending then
      if st.nextTarget == serverNext then
        st.nextPending = false
        st.nextTarget = nil
        st.nextAcked = true
        log('social nextRound acked on=' .. tostring(serverNext))
        if spec.onNextRound then pcall(spec.onNextRound, serverNext) end
      end
    else
      if st.nextApplied ~= serverNext then
        st.nextApplied = serverNext
        st.nextAcked = true
        if spec.onNextRound then pcall(spec.onNextRound, serverNext) end
      end
    end
  end

  -- ===== 生命周期 =====

  function S.setCanvas(w, h) if w and h then canvas = { W = w, H = h } end end
  function S.setDevice(d) device = (d == 'mobile') and 'mobile' or 'pc' end
  function S.setSelf(no) st.selfNo = tonumber(no) end
  function S.setSpectator(b) st.spectator = (b == true) end
  function S.setMatch(match, snap, o)
    o = o or {}
    local newMatch = match or (type(snap) == 'table' and snap.match) or st.match
    local prevId, prevRound = matchIdOf(), roundOf()
    local newId = 0
    local newRound = 0
    if type(newMatch) == 'table' then
      newId = math.floor(tonumber(newMatch.id or newMatch.matchId) or 0)
      newRound = math.floor(tonumber(newMatch.round) or 0)
    end
    local had = (st.match ~= nil) or (st.snap ~= nil)
    if had and (prevId ~= newId or prevRound ~= newRound) then resetSocial() end
    if newMatch then st.match = newMatch end
    if snap then st.snap = snap end
    if o.selfId ~= nil then st.selfNo = math.floor(tonumber(o.selfId) or 0) end
    if o.spectator ~= nil then st.spectator = (o.spectator == true) end
    syncNextFromSnap()
    return true
  end
  function S.update(match, snap) return S.setMatch(match, snap) end
  function S.setSnap(snap)
    if type(snap) ~= 'table' then return end
    local prevId, prevRound = matchIdOf(), roundOf()
    local newId = math.floor(tonumber(snap.matchId) or 0)
    local newRound = math.floor(tonumber(snap.round) or 0)
    if st.match and (prevId ~= newId or prevRound ~= newRound) then resetSocial() end
    st.snap = snap
    if st.match then
      -- 快照可能比 match 新：id/round 以 match 为准（match 由上层统一对象提供）
    end
    syncNextFromSnap()
  end
  function S.resetSocial() resetSocial() end

  function S.model(o) return model(o) end
  function S.match() return st.match end
  function S.snapshot() return st.snap end
  function S.selfNo() return selfNoOf() end
  function S.isSpectator() return spectatorNow() end
  function S.follow() return st.follow end
  function S.markMode() return st.markMode == true end
  function S.aimCol() return st.aimCol end

  local actionAllowed
  local function suspended(m)
    local c=st.snap and st.snap.combat
    local b=c and m and c.boards[m.myBoard]
    local grp=b and m.myGroupId and st.snap.groups[m.myGroupId]
    return b and (c.stop>0 or (b.chill or 0)>0 or (grp and not grp.piece))
  end

  -- ===== 三态 =====

  function S.hover(id, on)
    if on then st.hover = id elseif st.hover == id then st.hover = nil end
    if spec.onHover then pcall(spec.onHover, id, on) end
  end
  function S.setHover(id, on) S.hover(id, on) end
  function S.press(id, down)
    local act = (V and V.actionOf) and V.actionOf(id) or nil
    if not act then return false end
    if not down and (st.press == id or st.pressed[id]) then
      local t = now()
      for k, at in pairs(st.springAt) do
        if t - at >= 0.48 then st.springAt[k] = nil end
      end
      st.springAt[id] = t
    end
    if act.type == 'input' then
      if down then
        if st.press == id then return true end
        st.press = id
        if act.hold then
          local m = model()
          if suspended(m) then st.press=nil; return false end
          if not actionAllowed(m, act.action) then
            if m and m.spectator then hint('观战中不能操作') else hint('当前职责不能操作该键') end
            st.press = nil
            return false
          end
          if st.pressed[id] then return true end
          st.pressed[id] = true
          st.repeatAt[id] = now() + REPEAT_DELAY
          emitInput(act.action)
        end
      else
        if st.press == id then st.press = nil end
        if act.hold and st.pressed[id] then
          st.pressed[id] = nil
          st.repeatAt[id] = nil
          if act.release then emitInput(act.release) end
        end
      end
      if spec.onPress then pcall(spec.onPress, id, down) end
      return true
    end
    if down then st.press = id elseif st.press == id then st.press = nil end
    if spec.onPress then pcall(spec.onPress, id, down) end
    return true
  end
  function S.setPress(id, down) return S.press(id, down) end

  -- 切场景/换轮/失权时由接线方或 tick 调用：清空按住集合，可选补发方向松手。
  function S.clearHeld(sendRelease)
    local ids = {}
    for id in pairs(st.pressed) do ids[#ids + 1] = id end
    for i = 1, #ids do
      local id = ids[i]
      st.pressed[id] = nil
      st.repeatAt[id] = nil
      local act = (V and V.actionOf) and V.actionOf(id) or nil
      if sendRelease and act and act.release then emitInput(act.release) end
    end
    st.press = nil
  end

  actionAllowed = function(m, action)
    if not m then return true end
    if m.spectator then return false end
    if m.stage == 'SETTLE' or m.over then return false end
    for i = 1, #(m.padActions or {}) do
      if m.padActions[i] == action then return true end
    end
    return false
  end

  -- ===== 落点标记 =====

  function S.toggleMark()
    local m = model()
    if m and m.spectator then hint('观战者不能标记落点'); return false end
    if m and (not m.canMark or m.stage == 'SETTLE' or m.over) then return false end
    if st.markMode then return S.sendMarker(st.aimCol) end
    st.markMode = true
    local cols = 10
    if m and m.boards and m.boards[m.myBoard or 1] then cols = m.boards[m.myBoard or 1].cols end
    st.aimCol = clampInt(st.aimCol or math.floor((cols + 1) / 2), 1, cols)
    log('social mark-mode on col=' .. tostring(st.aimCol))
    return true
  end
  function S.cancelMark()
    if st.markMode then st.markMode = false; log('social mark-mode off'); return true end
    return false
  end
  function S.moveAim(delta)
    if not st.markMode then return false end
    local m = model()
    local cols = 10
    if m and m.boards and m.boards[m.myBoard or 1] then cols = m.boards[m.myBoard or 1].cols end
    st.aimCol = clampInt((st.aimCol or math.floor((cols + 1) / 2)) + (tonumber(delta) or 0), 1, cols)
    return true
  end
  function S.sendMarker(col)
    local m = model()
    if not m then return false end
    if m.spectator then hint('观战者不能标记落点'); return false end
    if m.stage == 'SETTLE' or m.over or not m.canMark or not m.myGroupId then
      hint('当前不能标记落点'); return false
    end
    local bd = m.boards[m.myBoard or 1]
    if not bd then return false end
    local t = now()
    if t - st.lastMarkAt < LIM.markGap then
      local wait = LIM.markGap - (t - st.lastMarkAt)
      hint(string.format('标记太频繁，%.1f 秒后再试', wait))
      return false
    end
    local target = math.floor(tonumber(col) or st.aimCol or m.social.aimCol or math.floor((bd.cols + 1) / 2))
    target = clampInt(target, 1, bd.cols)
    st.lastMarkAt = t
    local g = m.myGroup
    local evt = { type = 'mark', board = m.myBoard, col = target, row = 0, group = m.myGroupId,
      colorIdx = (g and g.colorIdx) or 1, round = roundOf(), at = t }
    -- 乐观本地显示（来源=自己；服务端回显若 echo 到本端会按 from 替换，不重复）
    addMarker({ from = m.selfNo or 0, board = m.myBoard, col = target, row = 0,
      group = m.myGroupId, colorIdx = evt.colorIdx, at = t, self = true })
    log('social mark board=' .. tostring(evt.board) .. ' col=' .. tostring(target) .. ' group=' .. tostring(evt.group))
    dispatchSend(evt)
    if st.markMode then st.markMode = false end
    return true
  end

  -- ===== 情绪快捷消息 =====

  function S.sendEmote(msgIdOrCode)
    local msg = M.BY_ID[tostring(msgIdOrCode or '')] or M.BY_CODE[tonumber(msgIdOrCode) or -1]
    if not msg then return false end
    local t = now()
    local gap = LIM.emoteGap
    if t - st.lastEmoteAt < gap then
      local wait = gap - (t - st.lastEmoteAt)
      hint(string.format('发得太快了，%.1f 秒后再发', wait))
      return false
    end
    local keep = {}
    for i = 1, #st.emoteTimes do
      local at = st.emoteTimes[i]
      if t - at < LIM.emoteBurstWindow then keep[#keep + 1] = at end
    end
    st.emoteTimes = keep
    if #st.emoteTimes >= LIM.emoteBurst then
      hint('发送太频繁，稍等片刻再鼓励队友')
      return false
    end
    st.lastEmoteAt = t
    st.emoteTimes[#st.emoteTimes + 1] = t
    local m = model()
    local sno = m and m.selfNo or selfNoOf() or 0
    local evt = { type = 'emote', msgId = msg.id, code = msg.code, kind = msg.kind,
      kindCode = msg.kindCode, at = t }
    st.toasts[#st.toasts + 1] = { from = sno, msgId = msg.id, code = msg.code,
      kind = msg.kind, kindCode = msg.kindCode, at = t, self = true }
    trimToasts()
    log('social emote ' .. msg.id .. ' code=' .. tostring(msg.code))
    dispatchSend(evt)
    return true
  end

  -- ===== 关注 / 申请下一局 =====

  function S.toggleFollow(gid)
    local m = model()
    if not m or not m.spectator then return false end
    gid = tonumber(gid)
    if not gid then return false end
    local ok = false
    for _, g in ipairs(m.groups) do
      if g.id == gid and not g.isAI then ok = true break end
    end
    if not ok then return false end
    if st.follow == gid then st.follow = nil else st.follow = gid end
    log('social follow ' .. tostring(st.follow))
    if spec.onFollow then pcall(spec.onFollow, st.follow) end
    return true
  end
  function S.cycleFollow(delta)
    local m = model()
    if not m or not m.spectator then return false end
    local ids = {}
    for _, g in ipairs(m.groups) do if not g.isAI then ids[#ids + 1] = g.id end end
    if #ids == 0 then return false end
    delta = (tonumber(delta) or 1) >= 0 and 1 or -1
    local idx = nil
    for i = 1, #ids do if ids[i] == st.follow then idx = i break end end
    local nxt
    if idx == nil then nxt = (delta > 0) and 1 or #ids
    else nxt = ((idx - 1 + delta) % #ids) + 1 end
    st.follow = ids[nxt]
    log('social follow ' .. tostring(st.follow))
    if spec.onFollow then pcall(spec.onFollow, st.follow) end
    return true
  end
  function S.toggleNextRound()
    local m = model()
    if not m or not m.spectator then return false end
    if st.nextPending then hint('申请已发送，等待服务器确认'); return false end
    local target = not (st.nextApplied == true)
    local t = now()
    st.nextApplied = target
    st.nextPending = true
    st.nextTarget = target
    st.nextAt = t
    local mid = matchIdOf()
    local round = roundOf()
    log('social nextRound on=' .. tostring(target) .. ' match=' .. tostring(mid) .. ' round=' .. tostring(round))
    if spec.sendNextRound then
      pcall(spec.sendNextRound, target, mid, round)
    else
      dispatchSend({ type = 'nextRound', on = target, matchId = mid, round = round, at = t })
    end
    return true
  end

  local function showPing(evt, mine)
    local t = now()
    st.toasts[#st.toasts+1] = {from=evt.from, at=t, kind='ping',
      text=(mine and '已提醒搭档' or '请') .. pingText[evt.code]}
    trimToasts()
    if spec.cue then spec.cue(mine and 'chat' or 'partner', 0.8) end
  end

  local function pingPartner(action)
    local m, t, code = model(), now(), pings[action]
    if not code or not m or not m.partner or actionAllowed(m,action) then return false end
    if t - (st.pingSent or -1e9) < 1.2 then return false end
    local evt = {type='ping', from=m.selfNo, board=m.myBoard, code=code,
      matchId=matchIdOf(), round=roundOf()}
    if not dispatchSend(evt) then return false end
    st.pingSent = t
    showPing(evt,true)
    return true
  end

  -- ===== 入站语义事件 =====

  function S.ingest(evt)
    if type(evt) ~= 'table' then return false end
    local t = now()
    local ty = evt.type
    -- 旧轮/旧场丢弃
    if evt.matchId ~= nil then
      local mid = math.floor(tonumber(evt.matchId) or 0)
      if mid ~= 0 and matchIdOf() ~= 0 and mid ~= matchIdOf() then return false end
    end
    if evt.round ~= nil then
      local rd = math.floor(tonumber(evt.round) or 0)
      if rd ~= 0 and roundOf() ~= 0 and rd ~= roundOf() then return false end
    end
    if ty == 'ping' then
      local m = model()
      if not m or not m.partner or evt.from ~= m.partner or evt.board ~= m.myBoard
        or evt.round ~= roundOf() or evt.matchId ~= matchIdOf() or not pingText[evt.code]
        or t - (st.pingReceived or -1e9) < 0.8 then return false end
      local allowed = false
      for _, a in ipairs(m.padActions) do if pings[a] == evt.code then allowed = true end end
      if not allowed then return false end
      st.pingReceived = t
      showPing(evt,false)
      return true
    elseif ty == 'mark' then
      local m = model()
      if not m or m.spectator then return false end -- 观战者不看/不收战术标记
      local from = math.floor(tonumber(evt.from) or 0)
      if from <= 0 then return false end
      local board = math.floor(tonumber(evt.board) or 0)
      if board ~= 1 and board ~= 2 then return false end
      local bd = m.boards[board]
      if not bd then return false end
      local col = clampInt(evt.col or 1, 1, bd.cols)
      local row = math.floor(tonumber(evt.row) or 0)
      if row < 1 or row > bd.rows then row = 0 end
      -- 只收本队/本盘标记：对抗只向己方队伍传递；同队才能看到（纵深防御，服务端已过滤）
      if m.selfNo ~= nil and m.myBoard ~= nil and board ~= m.myBoard then return false end
      -- 同队校验（即使 board 相同，也防跨队伪造）
      local sg = nil
      for _, g in ipairs(m.groups) do
        for _, p in ipairs(g.players or {}) do if tonumber(p) == from then sg = g break end end
        if sg then break end
      end
      if sg and m.myGroup and sg.team ~= m.myGroup.team then return false end
      if from == m.selfNo then
        -- 自己乐观条目的回显：刷新 at / 补 row（不重复）
        local found = false
        for i = 1, #st.markers do
          if st.markers[i].from == from then
            st.markers[i].at = t
            st.markers[i].board = board
            st.markers[i].col = col
            st.markers[i].row = row
            st.markers[i].group = tonumber(evt.group) or st.markers[i].group
            st.markers[i].colorIdx = tonumber(evt.colorIdx) or st.markers[i].colorIdx
            found = true
            break
          end
        end
        if found then return true end
      end
      addMarker({ from = from, board = board, col = col, row = row,
        group = tonumber(evt.group) or (sg and sg.id),
        colorIdx = tonumber(evt.colorIdx) or (sg and sg.colorIdx), at = t })
      if spec.cue and from ~= m.selfNo then spec.cue('chat',1) end
      log('social ingest mark from=' .. tostring(from) .. ' board=' .. tostring(board) .. ' col=' .. tostring(col))
      return true
    elseif ty == 'emote' then
      local from = math.floor(tonumber(evt.from) or 0)
      if from <= 0 then return false end
      local msg = M.BY_ID[tostring(evt.msgId or '')] or M.BY_CODE[tonumber(evt.code) or -1]
      local code = tonumber(evt.code) or (msg and msg.code) or 0
      local msgId = (msg and msg.id) or evt.msgId
      if msgId == nil and code == 0 then return false end
      local kindCode = tonumber(evt.kindCode) or (msg and msg.kindCode) or 0
      local m = model()
      local mysno = m and m.selfNo or selfNoOf()
      if mysno ~= nil and from == mysno then
        -- 自己的乐观 toast：刷新 at，不重复
        local found = false
        for i = #st.toasts, 1, -1 do
          local tt = st.toasts[i]
          if tt.from == from and tt.self and (tt.msgId == msgId or tt.code == code) then
            tt.at = t
            found = true
            break
          end
        end
        if found then return true end
      end
      st.toasts[#st.toasts + 1] = { from = from, msgId = msgId, code = code,
        kind = evt.kind or (msg and msg.kind) or M.KIND_BY_CODE[kindCode],
        kindCode = kindCode, at = t }
      trimToasts()
      if spec.cue and from ~= mysno then spec.cue('chat',1) end
      log('social ingest emote from=' .. tostring(from) .. ' msg=' .. tostring(msgId))
      return true
    elseif ty == 'nextRoundAck' then
      local from = evt.from and math.floor(tonumber(evt.from) or 0) or nil
      local mysno = selfNoOf()
      if from ~= nil and mysno ~= nil and from ~= mysno then return false end
      st.nextApplied = (evt.on == true)
      st.nextPending = false
      st.nextTarget = nil
      st.nextAcked = true
      if spec.onNextRound then pcall(spec.onNextRound, st.nextApplied) end
      return true
    end
    return false
  end
  function S.ingestWire(kind, a, b, c, d, e, f, g)
    local evt = M.decode(kind, a, b, c, d, e, f, g)
    if not evt then return false end
    return S.ingest(evt)
  end

  -- ===== 统一动作分发（hitId 字符串 action）=====

  function S.activate(id)
    local act = (V and V.actionOf) and V.actionOf(id) or nil
    if not act then return false end
    log('social act id=' .. tostring(id))
    if act.type == 'ping' then return pingPartner(act.action) end
    if act.type == 'input' then
      local m = model()
      if not actionAllowed(m, act.action) then
        if m and m.spectator then hint('观战中不能操作') else hint('当前职责不能操作该键') end
        return false
      end
      if act.hold then
        -- 设备若只送 Click：补一次按下+松手（真实设备 Down/Up 已处理，pressed 防重）
        if not st.pressed[id] then
          local ok = emitInput(act.action)
          if act.release then emitInput(act.release) end
          return ok
        end
        return true
      end
      return emitInput(act.action)
    elseif act.type == 'leave' then
      log('social leave ' .. tostring(act.kind))
      if onLeave then pcall(onLeave, act.kind) end
      return true
    elseif act.type == 'emote' then
      return S.sendEmote(act.msgId)
    elseif act.type == 'mark' then
      if spectatorNow() then hint('观战者不能标记落点'); return false end
      S.toggleMark()
      return true
    elseif act.type == 'markCol' then
      return S.sendMarker(act.col)
    elseif act.type == 'follow' then
      return S.toggleFollow(act.group)
    elseif act.type == 'nextRound' then
      if not spectatorNow() then return false end
      return S.toggleNextRound()
    end
    return false
  end

  -- ===== 键盘（PC；main 把键归一成这些动作后调 S.onKey，返回 true=已消费）=====

  function S.onKey(key)
    key = tostring(key or '')
    local m = model()
    local spectator = (m and m.spectator) or spectatorNow()
    if key == 'back' then
      if spectator then
        if onLeave then pcall(onLeave, 'exitSpectate') end
        return true
      end
      return false -- 参与者回厅走 main 的请求流程（本控制器不抢）
    end
    if key == 'mark' then
      if spectator then hint('观战者不能标记落点'); return true end
      S.toggleMark()
      return true
    end
    if key == 'cancel' then
      return S.cancelMark()
    end
    if key == 'confirm' then
      if st.markMode then return S.sendMarker(st.aimCol) end
      return false
    end
    if key == 'left' or key == 'right' then
      local d = (key == 'left') and -1 or 1
      if st.markMode then return S.moveAim(d) end
      if spectator then return S.cycleFollow(d) end
      return false -- 非标记态交 main → arena 输入
    end
    if key == 'up' or key == 'down' then
      if st.markMode then return true end -- 落点行自动取直落位，不响应上下
      return false
    end
    if key == 'followPrev' then return S.cycleFollow(-1) end
    if key == 'followNext' then return S.cycleFollow(1) end
    if key == 'nextRound' then
      if spectator then return S.toggleNextRound() end
      return false
    end
    local n = tonumber(key:match('^emote(%d+)$') or '')
    if n then
      local msg = M.BY_CODE[n]
      if msg then S.sendEmote(msg.id) end
      return true
    end
    local eid = key:match('^emote%.(.+)$')
    if eid then S.sendEmote(eid); return true end
    return false
  end

  -- ===== 过期/待确认超时（main 每帧可调；返回是否有状态变化）=====

  function S.tick()
    local t = now()
    local changed = false
    -- 按住 left/right/soft：到点重发；每次先复核权限，失权/死亡/结算/观战立即停发并清键。
    local heldIds = {}
    for id in pairs(st.pressed) do heldIds[#heldIds + 1] = id end
    for i = 1, #heldIds do
      local id = heldIds[i]
      local act = (V and V.actionOf) and V.actionOf(id) or nil
      local m=model()
      if not (act and act.type == 'input' and act.hold and M.REPEAT.ACTIONS[act.action]) then
        st.pressed[id], st.repeatAt[id] = nil, nil
      elseif suspended(m) or not actionAllowed(m, act.action) then
        S.press(id, false)
      elseif t >= st.repeatAt[id] then
        emitInput(act.action)
        -- 保留正常帧的零头；卡顿回来不追发一整串输入。
        local rate=act.action=='soft' and spec.softRate or REPEAT_RATE
        local nextAt = st.repeatAt[id] + rate
        st.repeatAt[id] = nextAt > t and nextAt or t + rate
      end
    end
    for i = #st.markers, 1, -1 do
      local mk = st.markers[i]
      if t - (tonumber(mk.at) or 0) >= LIM.markLife then table.remove(st.markers, i); changed = true end
    end
    for i = #st.toasts, 1, -1 do
      local tt = st.toasts[i]
      if t - (tonumber(tt.at) or 0) >= LIM.emoteLife then table.remove(st.toasts, i); changed = true end
    end
    for id, at in pairs(st.springAt) do
      if t - at >= 0.48 then st.springAt[id] = nil else changed = true end
    end
    if st.nextPending and (t - st.nextAt) >= LIM.nextPendingTimeout then
      st.nextPending = false
      st.nextTarget = nil
      changed = true
      log('social nextRound pending timeout')
    end
    syncNextFromSnap()
    return changed
  end

  -- ===== 视图输出（直接给 render.apply；命中用内部三态/回调）=====

  function S.nodes(o)
    o = o or {}
    if not (V and V.nodes) then return {}, {} end
    local m = model()
    if not m then return {}, {} end
    local opts = {}
    for k, v in pairs(o) do opts[k] = v end
    opts.canvas = o.canvas or canvas
    opts.device = o.device or device
    opts.hover = (o.hover ~= nil) and o.hover or st.hover
    opts.press = (o.press ~= nil) and o.press or st.press
    opts.focus = (o.focus ~= nil) and o.focus or st.focus
    opts.motion = st.springAt
    opts.motionNow = now()
    if not opts.onHover then opts.onHover = function(id, on) S.hover(id, on) end end
    if not opts.onPress then opts.onPress = function(id, down) S.press(id, down) end end
    if not opts.onActivate then opts.onActivate = function(id) S.activate(id) end end
    local lay = V.layout(m, opts)
    opts._layout = lay
    return V.nodes(m, opts)
  end

  -- 内容签名：状态/过期/冷却/三态变化时驱动重放（main 轮询比较）
  function S.sigKey()
    local m = model()
    local parts = {
      tostring(matchIdOf()), tostring(roundOf()),
      tostring(m and m.stage or ''),
      m and tostring(m.selfRole or '') or '',
      tostring(st.selfNo), tostring(st.spectator),
      tostring(st.follow), tostring(st.markMode), tostring(st.aimCol),
      tostring(st.nextApplied), tostring(st.nextPending),
      tostring(st.hover), tostring(st.press), tostring(st.focus),
    }
    if st.snap then parts[#parts + 1] = tostring(st.snap.version) .. ':' .. tostring(st.snap.seq) end
    if m then
      parts[#parts + 1] = string.format('%.1f', tonumber(m.clock.left) or 0)
      for i = 1, #(m.markers or {}) do
        local mk = m.markers[i]
        parts[#parts + 1] = string.format('M%d/%d/%d/%d/%.2f', mk.from or 0, mk.board or 0, mk.col or 0, mk.row or 0, mk.at or 0)
      end
      for i = 1, #(m.toasts or {}) do
        local tt = m.toasts[i]
        parts[#parts + 1] = string.format('T%d/%s/%.2f', tt.from or 0, tostring(tt.msgId), tt.at or 0)
      end
    end
    local t = now()
    parts[#parts + 1] = ((t - st.lastEmoteAt) >= LIM.emoteGap) and 'E1' or 'E0'
    parts[#parts + 1] = ((t - st.lastMarkAt) >= LIM.markGap) and 'K1' or 'K0'
    local motionKeys = {}
    for id, at in pairs(st.springAt) do
      motionKeys[#motionKeys + 1] = id
    end
    table.sort(motionKeys)
    for i = 1, #motionKeys do
      local id, at = motionKeys[i], st.springAt[motionKeys[i]]
      local age = t - at
      if age >= 0 and age < 0.48 then parts[#parts + 1] = id .. '@' .. string.format('%.2f', age) end
    end
    return table.concat(parts, '|')
  end

  function S.state()
    local ms = {}
    for i = 1, #st.markers do local mk = st.markers[i]; ms[i] = { from = mk.from, board = mk.board, col = mk.col, row = mk.row, group = mk.group, colorIdx = mk.colorIdx, at = mk.at, self = mk.self } end
    local ts = {}
    for i = 1, #st.toasts do local tt = st.toasts[i]; ts[i] = { from = tt.from, msgId = tt.msgId, code = tt.code, kind = tt.kind, at = tt.at, self = tt.self } end
    local t = now()
    return {
      matchId = matchIdOf(), round = roundOf(), selfNo = selfNoOf(), spectator = spectatorNow(),
      markers = ms, toasts = ts, follow = st.follow, markMode = st.markMode == true, aimCol = st.aimCol,
      nextApplied = st.nextApplied == true, nextPending = st.nextPending == true,
      emoteReady = (t - st.lastEmoteAt) >= LIM.emoteGap,
      markReady = (t - st.lastMarkAt) >= LIM.markGap,
      hover = st.hover, press = st.press, focus = st.focus,
      hint = st.lastHint, hintCount = st.hintCount,
      pressed = st.pressed,
    }
  end

  return S
end

return M
