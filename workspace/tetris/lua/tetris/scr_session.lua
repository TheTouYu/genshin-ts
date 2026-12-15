-- One client, one local game and at most one room match. The local game stays in
-- main while an independent practice or network screen temporarily owns input.
local M = {}

function M.new(env)
  local load, cfg, log = env.load, env.config, env.log
  local S, clock, visible, localMode, localRunning = {}, 0, false, nil, false
  local currentRound, activeRound, localStart, timeoutHold, lastMatch
  local hover, press, mask = nil, nil, 0
  local room, net, social, online, solo
  local arenaKey, arenaFx
  local function now() return clock end
  local function pid() return env.selfNo() or 0 end
  local function send(pkt)
    return env.send(pkt.seq, pkt.kind, pkt.a, pkt.b, pkt.c, pkt.d, pkt.e, pkt.f, pkt.g)
  end
  local view = load('session_view').new(env)
  local guide = load('core_guide')
  local guideView = load('view_guide').new(env)
  local wire = load('core_room')

  local function closeRoom()
    visible = false
    if localRunning then room.setSolo(true) end
  end
  local roomView = load('view_room').new(env)
  room = load('scr_room').new { core=wire, view=roomView,
    selfNo=pid, now=now, send=send, log=log, name=env.name,
    onExit=closeRoom, onReturnSolo=closeRoom, onSoloStart=closeRoom,
    onLeaveSolo=function() visible=true end, onHint=env.hint,
  }
  local function makeGuide(multi)
    return load('scr_guide').new { core=guide, config=cfg, log=log, now=now,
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
  local viewFxM = load('view_fx')
  arenaFx = load('fx').arenaFeedback { audio = arenaAudio, sfx = env.sfx,
    viewFx = viewFxM, log = log }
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
    sendWire=room.send, sendNextRound=room.setNextRound, onHint=env.hint,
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
      rngModule=load('core_rng'), skill=load('core_mp_skill'), num=cfg.NUM,
      bag=cfg.BAG, garbageColor=cfg.COL_GRAY },
  }
  room.open()

  function S.onPacket(pkt)
    if pkt.kind == 69 or pkt.kind == 70 then
      if activeRound then net:onRelay(pkt) end
    elseif pkt.kind >= 60 then room.onPacket(pkt)
    elseif activeRound then net:onRelay(pkt) end
  end
  function S.openRoom()
    visible = true
    room.goAuto()
    return true
  end
  function S.beginSolo(mode)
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
      if room.soloEnded() then visible = true end
    else room.setSolo(false) end
  end
  function S.modal() return view.modal() end
  function S.page() return view.page() end
  function S.people() return #(room.frame() and room.frame().members or {}) end

  local function guideScreen(controller, dt, o)
    controller.onTick(dt)
    o.hover, o.press = hover, press
    o.onHover=function(id,on) hover=on and id or nil end
    o.onPress=function(id,on) press=on and id or nil end
    o.onAction=function(action) controller.onAction(action) end
    local key = controller == solo and 'single' or 'multi'
    view.draw(key, guideView.screen(controller.model(), o), true)
  end

  local function syncStage(m, playing, spectator)
    local id = m and (m.id .. "/" .. m.round)
    local member = playing or spectator
    local run = member and m.stage == 'RUN'
    if activeRound and (not run or id ~= activeRound) then
      -- 离场前把尚未取走的反馈（如终局同批消行/垃圾行）消费掉再释放队列，避免静默丢失
      if net and type(net.takeFeedback) == 'function' then
        local rest = net:takeFeedback()
        if #rest > 0 then arenaFx.update(0, rest, net:getSnapshot()) end
      end
      local completed = playing and m.stage == 'SETTLE' and id == activeRound
        and m.timeout == 0
      if online.isFormal() then online.onFormalEnd {completed=completed, aborted=not completed} end
      if completed then room.setResult(net:result()) else room.clearResult() end
      net:setMatch(nil)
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
    elseif currentRound then
      if not m and room.timeoutReason() == 1 and online.active() then
        online.onTimeout('server')
        timeoutHold = true
      else online.abort('return-room') end
      currentRound = nil
    end
    if member then visible = true end
    return run
  end

  function S.tick(dt)
    clock = clock + dt
    room.tick()
    local frame = room.frame()
    if frame and (mask | room.guideMask()) ~= mask then
      mask = mask | room.guideMask()
      if solo.active() then solo.setUnlocked(mask) end
      if online.active() then online.setUnlocked(mask) end
    end
    if localStart then
      local mode = localStart
      localStart, localMode = nil, nil
      view.draw(nil,{},false)
      env.start(mode)
      S.soloStarted()
      return true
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
      local nodes = room.nodes(o)
      view.draw('room.' .. room.screenName(),nodes,true)
    elseif localMode and solo.active() then
      guideScreen(solo,dt,o)
    elseif room.soloInvite() and not env.overlay() then
      local notice = room.soloNoticeModel()
      o.onActivate = room.activate
      o.onHover, o.onPress = room.setHover, room.setPress
      view.draw('invite',roomView.soloNotice(notice,o),false)
    else view.draw(nil,{},false) end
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
