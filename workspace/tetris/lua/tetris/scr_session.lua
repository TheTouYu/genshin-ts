-- One client, one local game and at most one room match. The local game stays in
-- main while an independent practice or network screen temporarily owns input.
local M = {}

function M.new(env)
  local load, cfg, log = env.load, env.config, env.log
  local S, clock, visible, localMode, localRunning = {}, 0, false, nil, false
  -- 在房间、窗口可见、参加本局是三个不同状态。在线人数不等于已经入房。
  local inside, minimized, wasMember = false, false, false
  local currentRound, activeRound, closingRound, localStart, timeoutHold, lastMatch
  local early = {}
  local hover, press, mask = nil, nil, 0
  local room, net, social, online, solo
  local arenaKey, arenaFx
  local function now() return clock end
  local function pid() return env.selfNo() or 0 end
  local function send(pkt)
    return env.send(pkt.seq, pkt.kind, pkt.a, pkt.b, pkt.c, pkt.d, pkt.e, pkt.f, pkt.g)
  end
  local view = load('session_view').new(env)
  -- 实例按创建顺序叠放。通知单独协调，不能让它重建或替换下面的练习 / 结算。
  local toast = load('session_view').new {
    render=env.toastRender, log=log, epoch=function()
      return (view.page() or 'local') .. ':' .. tostring(env.epoch())
    end,
  }
  local message, expires = nil, 0
  function S.prompt(text, duration)
    if not text or text == '' then return end
    message, expires = text, clock + (tonumber(duration) or 2.2)
  end
  function S.noticeVisible() return toast.page() ~= nil end
  local guide = load('core_guide')
  local viewFxM = load('view_fx')
  local guideView = load('view_guide').new(env)
  local wire = load('core_room')

  local function closeRoom()
    visible, inside, minimized = false, false, false
  end
  local roomModule = load('view_room')
  local roomView = roomModule.new(env)
  room = load('scr_room').new { core=wire, view=roomView,
    selfNo=pid, now=now, send=send, log=log, name=env.name,
    onExit=closeRoom, onReturnSolo=closeRoom, onSoloStart=closeRoom,
    blocksSolo=true, onMinimize=function() minimized, visible = true, false end,
    -- 发送「立即加入」还没有得到确认，暂不拆掉单机盘/结算。
    onLeaveSolo=function() minimized=false end, onHint=S.prompt,
    onNotice=function(n)
      if n.kind == 'joinTimeout' or n.kind == 'inviteAccept' or n.kind == 'inviteDecline'
        or n.kind == 'inviteCancel' or n.kind == 'hostChange' or n.kind == 'nextRound' then
        S.prompt(n.text)
      end
    end,
  }
  -- 单机正式技能是代打，多人正式技能是共控。说明分别读各自的实际数值表。
  local mpSkill = load('core_mp_skill')
  local mpNum = mpSkill.NUM
  local mpFormal = mpNum and {
    CHARGE={ MAX=mpNum.CHARGE_MAX, GAIN=mpNum.GAIN }, NAHIDA=mpNum,
  }
  local function makeGuide(multi)
    return load('scr_guide').new { core=guide, config=cfg, log=log, now=now,
      formal=multi and mpFormal or env.soloSkill,
      storage={ load=function() return mask end, save=function(_, m) mask=mask | m end },
      env={
        startFormal=function(info) localStart=info.mode end,
        sendReady=function() return room.readyToggle() end,
        sendUnlock=function(_, bit)
          local m = room.match()
          room.guideDone(bit, 0, multi and m and m.round or 0)
        end,
        close=function(why)
          if why ~= 'back' then return end
          if multi then room.leaveMatch() else localMode=nil end
        end,
        sfx=env.sound,
      },
    }
  end
  solo, online = makeGuide(false), makeGuide(true)

  local socialModule = load('view_social')
  -- v6.91：音效 id 表与反馈调度（复用单机 audio.lua / view_fx 数值；不建控件）
  local arenaAudio = env.audio or load('audio')
  local function feedback()
    return load('fx').arenaFeedback { audio=arenaAudio, sfx=env.sfx, viewFx=viewFxM, log=log }
  end
  arenaFx = feedback()
  local guideFx = { [online]=feedback(), [solo]=feedback() }
  local guideEpoch = {}
  local function roundKeyOf()
    local mm = room.match()
    if not mm then return nil end
    return tostring(mm.id) .. '/' .. tostring(mm.round)
  end
  local court = load('view_arena').new { config=cfg, layers=env.layers, kit=env.kit,
    copy=cfg.COPY, social=socialModule, board=load('view_board'),
    preview=load('view_preview'), skill=load('view_skill'), fx=viewFxM,
    audio=arenaAudio, hud=load('view_hud') }
  social = load('scr_social').new { view=court, now=now, log=log, selfId=pid,
    repeatDelay=cfg.NUM.UI_KIT.HOLD_DELAY, repeatRate=cfg.NUM.UI_KIT.HOLD_RATE,
    sendWire=room.send, sendNextRound=room.setNextRound, onHint=S.prompt,
    onInput=function(action) return net:input(action) end,
    onLeave=function(kind)
      if kind == 'exitSpectate' then room.exitSpectate() else room.leaveMatch() end
    end,
  }
  net = load('scr_arena').new { arena=load('core_arena'), wire=load('core_arena_wire'),
    selfId=pid, isSpectator=room.isSpectator, now=now, log=log, send=env.send, config=cfg,
    onSocialWire=social.ingestWire,
    onEnd=function() arenaFx.playOver(arenaKey or roundKeyOf()) end,
    arenaSpec={ arenaBoard=load('core_arena_board'), boardModule=load('core_board'),
      pieces=load('core_pieces').new{shapes=cfg.SHAPES,cols=cfg.COLS},
      rngModule=load('core_rng'), skill=mpSkill, num=cfg.NUM,
      bag=cfg.BAG, garbageColor=cfg.COL_GRAY },
  }
  room.open()

  function S.onPacket(pkt)
    if pkt.kind == 69 or pkt.kind == 70 then
      if activeRound then net:onRelay(pkt) end
    elseif pkt.kind >= 60 then room.onPacket(pkt)
    elseif activeRound then net:onRelay(pkt)
    elseif pkt.kind == 32 or pkt.kind == 33 or pkt.kind == 36 or pkt.kind == 20 then
      local m = room.match()
      if not m or m.id ~= pkt.a or m.round ~= pkt.b then return end
      if m.host ~= pkt.from and not (pkt.kind == 20 and pkt.from == 0) then return end
      if closingRound and closingRound == roundKeyOf() and m.stage == 'SETTLE' then
        -- 房间快照可能先于主机的 END 到达。只补本轮已确认的正常结算。
        local ok = net:onRelay(pkt)
        if ok and (pkt.kind == 36 or pkt.kind == 20) and net:result() then
          room.setResult(net:result())
        end
      elseif m.stage == 'RUN' and (m.isPlayer or room.isSpectator()) and #early < 32 then
        -- 四包刚收齐、下一个界面帧尚未建镜像，保留同一批次先来的首屏。
        early[#early+1] = pkt
      end
    end
  end
  function S.inRoom()
    local m = room.match()
    return inside or room.busy() or (m and (m.isPlayer or room.isSpectator())) or false
  end
  function S.windowed() return view.windowed() end
  function S.homeStatus()
    local m = room.match()
    if minimized then
      if m and m.isPlayer and m.host == pid() then
        return #m.players < 2 and '你是房主 · 邀请队友' or '你是房主 · 开始准备'
      end
      if room.isSpectator() then return '正在观战 · 返回房间' end
      return m and m.isPlayer and '等待房主 · 返回组队' or '房间已最小化 · 点击还原'
    end
    if m then return m.stage == 'VOTE' and '队伍招募中 · 加入组队' or '正在比赛 · 进入观战'
    end
    return S.people() > 1 and (S.people() .. ' 人在线 · 邀请队友') or '创建房间 · 邀请队友'
  end
  function S.openRoom(mode)
    if localRunning or localMode then return false end
    local wasInside = S.inRoom()
    inside, visible, minimized = true, true, false
    room.goAuto()
    if not wasInside and mode ~= nil and not room.match() then room.openMatch(mode) end
    return true
  end
  function S.explainLock()
    if S.openRoom() then room.explainLock() end
  end
  function S.beginSolo(mode)
    if S.inRoom() then S.explainLock() return false end
    if not localMode then
      localMode = mode
      solo.begin { kind='single', role='full', mode=mode, myNo=pid() }
    end
  end
  function S.soloStarted()
    localRunning = true
    room.setSolo(true)
  end
  function S.soloEnded(completed)
    if not localRunning then return end
    localRunning = false
    solo.onFormalEnd { completed=completed, aborted=not completed }
    if completed then
      -- 仅预约或手动接受才能转换身份；有别人正在组队不应盖掉本地结算。
      room.soloEnded()
    else room.setSolo(false) end
  end
  function S.modal() return view.modal() end
  function S.page() return view.page() end
  function S.people() return #(room.frame() and room.frame().members or {}) end

  local function guideScreen(controller, dt, o)
    controller.onTick(dt)
    -- 反馈调度读模块常量，实际绘制需要已绑定画布层与配色的实例。
    o.viewFx = court.FXV
    o.onPadPress=function(action, down) controller.onPadPress(action, down) end
    o.hover, o.press = hover, press
    o.onHover=function(id,on) if on then hover=id elseif hover==id then hover=nil end end
    o.onPress=function(id,on) if on then press=id elseif press==id then press=nil end end
    o.onAction=function(action) controller.onAction(action) end
    local key = controller == solo and 'single' or 'multi'
    local fx = guideFx[controller]
    local seq = controller.fxEpoch and controller.fxEpoch() or 0
    if view.page() ~= key or guideEpoch[controller] ~= seq then
      guideEpoch[controller] = seq
      fx.reset(key)
      hover, press = nil, nil
    end
    if controller.takeFeedback then
      fx.update(dt, controller.takeFeedback(), controller.feedbackSnapshot())
      o.effects = fx.effects()
    end
    view.draw(key, guideView.screen(controller.model(), o), true)
  end

  local function syncStage(m, playing, spectator)
    local id = m and (m.id .. "/" .. m.round)
    local member = playing or spectator
    local run = member and m.stage == 'RUN'
    if closingRound and (not member or id ~= closingRound or m.stage ~= 'SETTLE' or m.timeout ~= 0) then
      closingRound = nil
      net:setMatch(nil)
    end
    if member and not wasMember then
      if localRunning then
        localRunning = false
        solo.onFormalEnd { completed=false, aborted=true }
      end
      if localMode then solo.abort('room') localMode, localStart = nil, nil end
      if env.leaveSolo then env.leaveSolo() end
      inside = true
      visible = not minimized
    elseif not member and localRunning and not room.busy() and not room.isSolo() then
      room.setSolo(true)
    end
    wasMember = member or false
    -- 只在进入正式阶段时收起最小化；VOTE 的每秒快照不得自行恢复窗口。
    if member and (run or (playing and m.stage ~= 'VOTE')) then
      minimized, visible = false, true
    end
    if activeRound and (not run or id ~= activeRound) then
      -- 离场前把尚未取走的反馈（如终局同批消行/垃圾行）消费掉再释放队列，避免静默丢失
      if net and type(net.takeFeedback) == 'function' then
        local rest = net:takeFeedback()
        if #rest > 0 then arenaFx.update(0, rest, net:getSnapshot()) end
      end
      local completed = playing and m.stage == 'SETTLE' and id == activeRound
        and m.timeout == 0
      if online.isFormal() then online.onFormalEnd {completed=completed, aborted=not completed} end
      if completed then
        closingRound = id
        room.setResult(net:result())
        net:setMatch(m)
      else
        room.clearResult()
        net:setMatch(nil)
      end
      social.resetSocial()
      activeRound, lastMatch = nil, nil
    end
    if playing and m.stage == 'PLAY' then
      if currentRound ~= id then
        room.clearResult()
        timeoutHold = nil
        currentRound, visible = id, true
        local role = m.me and m.me.role or 'full'
        online.begin { kind='multi', mode=m.mode == 0 and 'coop' or 'pvp', myNo=pid(),
          role=role == 'solo' and 'full' or role, total=60,
          timeoutAt=clock+(m.left or 60), myReady=m.ready[pid()] }
      end
      online.syncMatch(m,pid())
    elseif run then
      if activeRound ~= id then
        activeRound, visible = id, true
        if playing and id == currentRound then online.onFormalStart() end
      end
      if lastMatch ~= m then
        net:setMatch(m)
        lastMatch = m
      end
      for _,pkt in ipairs(early) do
        if m.id == pkt.a and m.round == pkt.b
          and (m.host == pkt.from or (pkt.kind == 20 and pkt.from == 0)) then net:onRelay(pkt) end
      end
    elseif currentRound then
      if not m and room.timeoutReason() == 1 and online.active() then
        online.onTimeout('server')
        timeoutHold = true
      else online.abort('return-room') end
      currentRound = nil
    end
    if #early > 0 then early = {} end
    return run
  end

  local function drawNotice(o)
    local page = view.page()
    local hint = room.pendingText() or message
    if (not page or page == 'single') and not room.busy() and room.soloInvite() then
      local notice = room.soloNoticeModel()
      o.onActivate = function(id)
        if room.activate(id) and id:match('^room%.invite%.accept%.') then minimized=false end
      end
      o.hover, o.press = room.hoverId(), room.pressId()
      o.onHover, o.onPress = room.setHover, room.setPress
      toast.draw('invite',roomView.soloNotice(notice,o),false)
    elseif hint and not (page and page:match('^room%.')) then
      toast.draw('hint', roomView.hint(hint,o),false)
    else toast.draw(nil,{},false) end
  end

  function S.tick(dt)
    clock = clock + dt
    if clock >= expires then message = nil end
    room.tick()
    local frame = room.frame()
    if frame and (mask | room.guideMask()) ~= mask then
      mask = mask | room.guideMask()
      if solo.active() then solo.setUnlocked(mask) end
      if online.active() then online.setUnlocked(mask) end
    end
    if localStart and not room.busy() then
      if S.inRoom() then
        solo.abort('room')
        localStart, localMode = nil, nil
      else
        local mode = localStart
        localStart, localMode = nil, nil
        view.draw(nil,{},false)
        env.start(mode)
        S.soloStarted()
        return true
      end
    end
    local m = room.match()
    local playing = m and m.isPlayer
    local spectator = m and room.isSpectator()
    local run = syncStage(m, playing, spectator)
    if not run and arenaKey then
      arenaKey = nil
      arenaFx.reset()
    end
    local W,H,mobile = env.canvas()
    local o = {W=W,H=H,mobile=mobile,canvas={W= W,H=H,W,H},
      device=mobile and 'mobile' or 'pc', now=clock}
    if run then
      local key = m and (tostring(m.id) .. '/' .. tostring(m.round)) or nil
      if key ~= arenaKey then arenaKey = key; arenaFx.reset(key) end
      net:tick(dt)
      local fb = net:takeFeedback()
      local snap = net:getSnapshot()
      arenaFx.update(dt, fb, snap)
      social.setCanvas(W,H)
      social.setDevice(o.device)
      social.setMatch(m,snap,{selfId=pid(),spectator=spectator})
      social.tick()
      o.effects = arenaFx.effects()
      view.draw('arena',social.nodes(o),true)
    elseif timeoutHold and not online.timeoutDone() then
      guideScreen(online,dt,o)
    elseif playing and m.stage == 'PLAY' and online.active() then
      guideScreen(online,dt,o)
    elseif visible then
      if timeoutHold then timeoutHold=nil online.abort('timeout') end
      o.window = room.screenName() ~= 'settle'
      o.message = message
      local nodes = room.nodes(o)
      view.draw('room.' .. room.screenName(),nodes,true,o.window and roomModule.windowLayout(W,H).boardX)
    elseif localMode and solo.active() then
      guideScreen(solo,dt,o)
    else view.draw(nil,{},false) end
    drawNotice(o)
    return view.modal()
  end

  function S.key(action, key, phase)
    if not view.modal() then return false end
    local page = view.page()
    if phase == 'up' then
      if page == 'arena' and (action == 'left' or action == 'right') then
        net:input(action .. 'Up')
      end
      return true
    end
    if page == 'single' or page == 'multi' then
      local ctl = page == 'single' and solo or online
      if action == 'restart' then action='confirm' end
      ctl.onAction(action)
    elseif page == 'arena' then
      local digit=tonumber(tostring(key):match('^KeyboardCraftspersonKey([1-6])Down$'))
      local alias={help='mark',restart='confirm',settle='nextRound'}
      local cmd = digit and ('emote' .. digit) or alias[action] or action
      if not social.onKey(cmd) and not room.isSpectator() then
        if action == 'back' then room.leaveMatch()
        elseif guide.isGameAction(action) then
          local a=guide.canonical(action)
          net:input(a=='skill1' and 'skill' or a)
        end
      end
    else room.onAction(action, key, phase) end
    return true
  end
  return S
end

return M
