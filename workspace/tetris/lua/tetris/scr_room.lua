--[[==========================================================================
 tetris/scr_room.lua —— v14 房间客户端控制器（纯逻辑，不碰引擎）
 ----------------------------------------------------------------------------
 职责：把 server 广播的 60/61/62/63 四包快照 + 64..68 事件，变成「当前该画哪一屏、
 点击/按键该发什么包、给主入口/教学/比赛层的纯数据」。不创建控件（view_room 出描述）、
 不调 game.*（poll/send/selfNo/name/now 全部注入）⇒ headless 可测。

 接线（main）：
   local S = ROOM.new { core=CORE, view=VIEW, poll=读 tetris_mp_msg 队列,
     send=function(pkt) 把 pkt.from/seq/kind/a..g 写进 tetris_mp_msg end,
     selfNo=function() return FN.lobbySelf() end, name=function() return 玩家名 end,
     now=function() return os.clock()/tick 秒 end,
     onHint=..., onNotice=..., onInvite=..., onExit=..., onReturnSolo=...,
     onLeaveSolo=..., onSoloStart=..., log=... }
   S.open()                          -- 进房间（标题→房间）时
   S.tick()                          -- 每帧：poll 包、到期、心跳、RESYNC
   local nodes, hits = S.nodes { canvas={W,H}, device='pc'|'mobile',
      onHover=..., onPress=..., onActivate=... }   -- 交给现役 render.apply
   S.activate(hitId) / S.onAction(action, key, phase) / S.setHover / S.setPress
   S.match()                         -- 统一 match 对象（给 sync/arena/教学）；RUN 时 room 返回空屏
   S.setSolo(true) / S.soloEnded()   -- 单机进度由 main 管；本层只发 ACTIVITY 并保留邀请/选择加入
   S.isSpectator() / S.nameOf(pid) / S.readyInfo() / S.send(kind,a..g)

 单场不变式：全房唯一场。第二场 OPEN 被 server 用 66 REJECT(b=1) 拒绝时，本层**不改
 match/场景/本地选择**，只提示「已有进行中的对局：第二场已拒绝，当前局不受影响」。
 旧轮次隔离：本地 myPick/readyPending/focus 只在 matchId/round 变化时重置；动作包带 round。

 单机：S.setSolo(true) 发 ACTIVITY 1（房间成员可见「单机中」）；期间收到 64 邀请不改屏、
 不改单机状态，由 main 用 S.soloInvite()/S.nodes() 叠小通知；立即加入才回调 onLeaveSolo；
 本局结束后加入只回 46 b=2 并继续单机；单机结束 S.soloEnded() 回房并给「加入」入口。

 契约：Lua 5.3；不 print（日志走注入 log）；不 require；chunk 顶层只有表与函数；return M。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-scr-room'

-- hitId 反解兜底（正常走注入的 view.parseId；测试对拍两份词表）
M.parseId = function(id)
  local s = tostring(id or '')
  if s:sub(1, 5) ~= 'room.' then return nil, nil end
  local rest = s:sub(6)
  if rest == 'tab.home' then return 'tab', 'home' end
  if rest == 'tab.invites' then return 'tab', 'invites' end
  if rest == 'tab.spectate' then return 'tab', 'spectate' end
  if rest == 'close' then return 'close', nil end
  if rest == 'minimize' then return 'minimize', nil end
  if rest == 'switchWatch' then return 'switchWatch', nil end
  if rest == 'solo.start' then return 'soloStart', nil end
  local pid = rest:match('^member%.invite%.(%d+)$')
  if pid then return 'memberInvite', tonumber(pid) end
  if rest == 'invite.all' then return 'inviteAll', nil end
  if rest == 'invite.last' then return 'inviteLast', nil end
  if rest == 'invite.spec' then return 'inviteSpec', nil end
  if rest == 'open.coop' then return 'open', 0 end
  if rest == 'open.pvp' then return 'open', 1 end
  if rest == 'match.join' then return 'matchJoin', nil end
  if rest == 'match.spectate' then return 'matchSpectate', nil end
  if rest == 'match.enter' then return 'matchEnter', nil end
  local fn = rest:match('^spectate%.focus%.(%d+)$')
  if fn then return 'spectateFocus', tonumber(fn) end
  if rest == 'spectate.next' then return 'spectateNext', nil end
  if rest == 'spectate.enter' then return 'spectateEnter', nil end
  if rest == 'spectate.exit' then return 'spectateExit', nil end
  local mn = rest:match('^pick%.mode%.(%d+)$')
  if mn then return 'pickMode', tonumber(mn) end
  local tn = rest:match('^pick%.team%.(%d+)$')
  if tn then return 'pickTeam', tonumber(tn) end
  local rn = rest:match('^pick%.role%.(%d+)$')
  if rn then return 'pickRole', tonumber(rn) end
  if rest == 'pace' then return 'pace', nil end
  if rest == 'start' then return 'start', nil end
  if rest == 'leave' then return 'leave', nil end
  if rest == 'ready.toggle' then return 'readyToggle', nil end
  if rest == 'vote.restart' then return 'voteRestart', nil end
  if rest == 'vote.back' then return 'voteBack', nil end
  if rest == 'vote.cancel' then return 'voteCancel', nil end
  local a = rest:match('^invite%.accept%.(%d+)$')
  if a then return 'inviteAccept', tonumber(a) end
  local l = rest:match('^invite%.later%.(%d+)$')
  if l then return 'inviteLater', tonumber(l) end
  local d = rest:match('^invite%.decline%.(%d+)$')
  if d then return 'inviteDecline', tonumber(d) end
  local c = rest:match('^invite%.cancel%.(%d+)$')
  if c then return 'inviteCancel', tonumber(c) end
  if rest == 'invite.close' then return 'inviteClose', nil end
  if rest == 'solo.join' then return 'soloJoin', nil end
  if rest == 'solo.stay' then return 'soloStay', nil end
  return nil, nil
end

M.new = function(spec)
  spec = spec or {}
  local C = assert(spec.core or spec.room_core, 'scr_room: 需要 spec.core（core_room）')
  local V = spec.view
  local poll = spec.poll
  local sendFn = spec.send
  local selfNo = spec.selfNo or function() return 0 end
  local nameFn = spec.name or function() return '' end
  local nowFn = spec.now or function() return 0 end
  local log = spec.log or function() end
  local onHint = spec.onHint
  local onNotice = spec.onNotice
  local onInvite = spec.onInvite
  local onExit = spec.onExit
  local onReturnSolo = spec.onReturnSolo
  local onLeaveSolo = spec.onLeaveSolo
  local onSoloStart = spec.onSoloStart
  local onSoloEnd = spec.onSoloEnd
  local onChange = spec.onChange

  local T = C.TIME
  local KC, KS = C.KC, C.KS
  local ST = C.STAGE
  local S = {}

  local live = false
  local seq = 0
  local selfPid = 0
  local lastName = nil
  local names = {}
  local frame = nil
  local match = nil
  -- 从已集齐的四包推导，不另发请求包。票数增长只更新进度，不重新抢注意力。
  local requests = {}
  local function syncRequests(prior, now)
    if not match or not match.isPlayer or not prior or prior.id ~= match.id
      or prior.round ~= match.round or prior.stage ~= match.stage then requests = {} end
    if not match or not match.isPlayer then return end
    for _, field in ipairs({'restart', 'back'}) do
      local info, old = match[field], requests[field]
      local eligible = match.stage == 'SETTLE' or (field == 'back' and
        (match.stage == 'PLAY' or match.stage == 'RUN'))
      if not eligible or info.mine or info.passed or info.count == 0 then
        requests[field] = nil
      else
        -- 同拍出现多人只署一位实际赞成者，不推断真实点击顺序。
        if not old or not info.agree[old.from] then
          old = { field=field, from=info.list[1], at=now }
          requests[field] = old
        end
        old.name = match.names[old.from]
        old.count, old.need = info.count, info.need
        old.switch = (field == 'back' and match.restart.mine) or (field == 'restart' and match.back.mine)
      end
    end
  end
  local members = {}          -- sorted [{id, activity}]
  local memberById = {}
  local partsByVer = {}
  local partOrder = {}
  local curVersion = -1
  local lastAckVersion = -1
  local lastFrameAt = nil
  local lastResyncAt = -100
  local lastHelloAt = -100
  local nameReqAt = {}
  local recvAt = 0
  local leftVal = 0
  local leftAt = 0
  -- 44 只登记离场；下一帧完整快照确认已不在名单后，才允许换观战或解锁主页。
  local transition, joiningAt, openingMode, joiningText, joiningAs
  local function clearJoin()
    joiningAt, openingMode, joiningText, joiningAs = nil, nil, nil, nil
  end
  local playCache = nil        -- 最近一次 PLAY 的 players/readyMask（超时原因用）
  local pendingTimeout = nil
  local pendingTimeoutReason = nil
  local matchResult = nil   -- 归一化后的本场结算结果（主控 setResult/spec.result 提供；跨轮/新场自动清）
  local invitesIn = {}
  local invitesOut = {}
  local inviteSeq = 0
  local inviteLocalSeq = 0
  local inviteOpenAt = nil
  local lastInviteLocalId = nil
  local dismissed = {}
  local notice = nil
  local timeoutInfo = nil
  local focus = 0
  local myPick = { modeVote = 2, teamPref = 0, rolePref = 0 }
  local readyPending = nil
  local solo = false
  local deferredMatch
  local roomOverride = nil
  local soloEndPrompt = false
  local soloEndedFlag = false
  local hoverId, pressId, focusId = nil, nil, nil
  local pendingHello = false
  local lastHits = nil
  local canvas = spec.canvas or { W = 1600, H = 900 }
  local device = spec.device or 'pc'
  local changed = false
  local stats = { accepts = 0, rejects = 0, acks = 0, resyncs = 0, inviters = 0,
    sent = 0, hints = 0, notices = 0, packets = 0 }
  local function emitChange()
    changed = true
    if onChange then pcall(onChange) end
  end

  local function copy(path)
    if V and V.copy then return V.copy(path) end
    return C.resolve(spec.copy, path)
  end
  local function copyOr(path, def)
    local v = copy(path)
    if type(v) == 'string' then return v end
    return def
  end
  local function hint(text)
    if not text or text == '' then return end
    stats.hints = stats.hints + 1
    if onHint then pcall(onHint, text) end
  end
  local function setNotice(code, text, opts)
    opts = opts or {}
    local now = nowFn()
    notice = { code = code, text = text or '', kind = opts.kind or code,
      ready = opts.ready, wait = opts.wait, at = now,
      expiresAt = now + (opts.ttl or T.NOTICE_TTL) }
    stats.notices = stats.notices + 1
    if onNotice then pcall(onNotice, notice) end
    emitChange()
  end
  local function reasonName(reason)
    return C.REJECT_NAME[tonumber(reason) or 0] or 'unknown'
  end
  local function reasonText(reason)
    local nm = reasonName(reason)
    return copyOr('room.notice.' .. nm, copyOr('room.notice.unknown', '操作未成功'))
  end

  -- ===== 发送 =====
  local function syncSelf()
    local p = tonumber(selfNo() or 0) or 0
    if p > 0 and p ~= selfPid then
      selfPid = p
      local nm = nameFn()
      if type(nm) == 'string' and nm ~= '' then names[p] = nm end
      pendingHello = true
      lastAckVersion = -1
    end
    return selfPid
  end

  function S.send(kind, a, b, c, d, e, f, g)
    if not kind then return false end
    if selfPid <= 0 then syncSelf() end
    if selfPid <= 0 then
      log('room send skipped (selfNo unknown) kind=' .. tostring(kind))
      return false
    end
    seq = seq + 1
    local pkt = C.pkt(selfPid, seq, kind, a, b, c, d, e, f, g)
    if not sendFn then return true end
    local ok, res = pcall(sendFn, pkt)
    if not ok then
      log('room send fail kind=' .. tostring(kind) .. ' :: ' .. tostring(res))
      return false
    end
    if res == false then return false end
    stats.sent = stats.sent + 1
    return true
  end

  -- Only accept typed server replies for current members. An empty / late
  -- previous-seat reply must never replace another player's display name.
  function S.setServerName(id,str)
    if not spec.serverNames or type(id)~='number' or not memberById[id] or type(str)~='string' then return false end
    str=str:gsub('%c',''):match('^%s*(.-)%s*$')
    if str=='' or #str>128 or names[id]==str then return false end
    names[id]=str
    if match then match.names[id]=str end
    log('room nickname pid='..id..' bytes='..#str)
    emitChange()
    return true
  end
  function S.hello()
    if spec.serverNames then
      if selfPid<=0 or #members<2 or nowFn()-lastHelloAt<3 then return false end
      lastHelloAt,pendingHello=nowFn(),false
      return S.send(KC.ROSTER_NAMES)
    end
    local nm = nameFn()
    lastHelloAt = nowFn()
    pendingHello = false
    -- NAME 只转发名字，不注册在线状态。无名字时沿用 P<id>，避免两端互发空包。
    if type(nm) ~= 'string' or nm == '' then nm = names[selfPid] end
    if not nm or nm == '' then return false end
    if selfPid > 0 then
      names[selfPid] = nm
      lastName = nm
    end
    local p = C.pktName(nm)
    return S.send(KC.HELLO, p.a, p.b, p.c, p.d, p.e, p.f, p.g)
  end

  function S.ack(version)
    if version == nil then version = curVersion end
    if version == nil or version < 0 then return false end
    if selfPid <= 0 then return false end
    local ok = S.send(KC.ACK, version)
    if ok then stats.acks = stats.acks + 1 end
    return ok
  end

  function S.resync()
    lastResyncAt = nowFn()
    stats.resyncs = stats.resyncs + 1
    log('room resync')
    return S.send(KC.RESYNC, 0)
  end

  -- SNAP_AUX.e（按收件人不同的 myGuideMask，3 位位掩码 0..7）：1 全控 / 2 行动手 / 4 旋转手；
  -- 可累积（3/5/6/7）；0=未解锁；仅「全控(1)」解锁有 38 口径，2/4/5 等按 server/guide 的 OR 语义保留。
  function S.guideMask()
    return (frame and tonumber(frame.guideMask)) or 0
  end

  -- 中止原因（粘性，本场有效）：0 无 / 1 PLAY 准备超时 / 2 房主离开 / 3 人数不足。
  -- 与 match.timeout 同步（SETTLE 期间即使 server 已把 META.timeout 归 0 仍返回 2/3）。
  function S.timeoutReason()
    local t = (frame and tonumber(frame.timeout)) or 0
    if t > 0 then return t end
    if timeoutInfo and (timeoutInfo.reason or 0) > 0 then return timeoutInfo.reason end
    return 0
  end

  -- 38 GUIDE_DONE：上报职责成就。a=roleBit(1 全控/2 行动手/4 旋转手)，b=achievementId(7/8/9，0 由 server 按 a 推)，c=round。
  -- server 验收口径：单机（solo 活动且 a=1，客户端先发 38 再发 ACTIVITY=0）；多人必须在 stage=SETTLE 且
  -- timeout=0、发送者仍在 players 且当前角色匹配 a、c==round 才记成就；RUN 中上报忽略。
  function S.guideDone(roleBit, achievementId, round)
    roleBit = tonumber(roleBit) or 0
    if roleBit ~= 1 and roleBit ~= 2 and roleBit ~= 4 then return false end
    local ach = tonumber(achievementId) or 0
    if ach == 0 then
      if roleBit == 1 then ach = 7 elseif roleBit == 2 then ach = 8 else ach = 9 end
    end
    local r = tonumber(round)
    if r == nil then
      local m = S.match()
      r = m and m.round or 0
    end
    if selfPid <= 0 then syncSelf() end
    return S.send(KC.GUIDE_DONE, roleBit, ach, r)
  end

  -- ===== 快照 =====
  local function allReadyOf(f)
    local ps = (f and f.players) or {}
    for _, pid in ipairs(ps) do
      if C.bit(f.readyMask or 0, pid - 1) == 0 then return false end
    end
    return true
  end
  local function timeoutDetail(src)
    local ready, wait = {}, {}
    if not src then return ready, wait end
    for _, pid in ipairs(src.players or {}) do
      local nm = C.displayName(names, pid)
      if C.bit(src.readyMask or 0, pid - 1) == 1 then ready[#ready + 1] = nm
      else wait[#wait + 1] = nm end
    end
    return ready, wait
  end

  -- 预览只在房主有改动后发；给迟到/丢包的队友补发，正式开局停止。
  local function publishPace(now)
    local word = match.id | (match.round << 5) | ((match.matchSeconds == 0 and 1 or 0) << 10)
      | (match.paceRev << 11) | (((match.goal or 1)-1)<<26)
    match.paceSent = now
    S.send(C.PACE.SEND, C.PACE.TAG, word)
  end
  -- 一人一票，一列一种时长。沿用 54→70 广播，70.a 由服务端写回真实发送者。
  -- 玩法顺序只处理同票，房主票权与其他成员相同。旁观者也能在投票阶段参与。
  local function eligible(id)
    for _,v in ipairs(frame and frame.members or {}) do
      if v.id==id then return v.activity~=1 end
    end
    return false
  end
  local function tallyRules(now)
    if not match or match.stageNo~=ST.VOTE then return end
    local totals,browse={},0
    for id,v in pairs(match.ballots) do
      if not eligible(id) then match.ballots[id]=nil
      else
        if v.option>0 then totals[v.option]=(totals[v.option] or 0)+1 end
        browse=math.max(browse,v.untilTime or 0)
      end
    end
    local best,votes=1,0
    local counts={}
    for i=1,10 do
      local n=totals[i] or 0
      if n>votes then best,votes=i,n end
      counts[i]=n
    end
    match.ruleCounts,match.ruleKey,match.ruleWait=counts,table.concat(counts,','),browse
    if match.host==selfPid then
      local seconds=best>5 and 0 or C.PACE.TIMED
      local goal=(best-1)%5+1
      if (match.matchSeconds~=seconds or match.goal~=goal) and match.paceRev<32767 then
        match.matchSeconds,match.goal=seconds,goal
        match.paceRev=match.paceRev+1
        publishPace(now)
      end
    end
  end
  local function record(id,option,rev,editing,now)
    if not match or match.stageNo~=ST.VOTE or not eligible(id) then return false end
    local prior=match.ballots[id]
    if not option or option%1~=0 or option<0 or option>10 or rev<1 or rev>32767 or (prior and rev<=prior.rev) then return false end
    match.ballots[id]={option=option,rev=rev,untilTime=editing and now+8 or 0}
    tallyRules(now)
    emitChange()
    return true
  end
  local function sendBallot(v,now)
    local word=match.id | (match.round<<5) | (v.option<<10) | (v.rev<<14)
      | ((v.untilTime or 0)>now and 1<<29 or 0)
    v.sent=now
    return S.send(C.PACE.SEND,C.PACE.VOTE,word)
  end
  function S.voteRule(option,editing)
    if not match or match.stageNo~=ST.VOTE then return false end
    local prior=match.ballots[selfPid]
    local now=nowFn()
    local rev=prior and prior.rev+1 or 1
    if not record(selfPid,option,rev,editing,now) then return false end
    sendBallot(match.ballots[selfPid],now)
    return true
  end


  local function applyFrame(f, version)
    local now = nowFn()
    local prev = frame
    local prevMatchId = prev and tonumber(prev.matchId) or 0
    local prevStage = prev and tonumber(prev.stage) or 0
    local prevRound = prev and tonumber(prev.round) or 0
    local idChanged = (not prev) or prevMatchId ~= f.matchId or prevRound ~= f.round
    local stageChanged = (not prev) or prevStage ~= f.stage or idChanged
    local dissolveReason = 0
    if (f.timeout or 0) > 0 then
      if (not prev) or (prev.timeout or 0) ~= f.timeout or stageChanged or idChanged then
        dissolveReason = f.timeout
      end
    elseif f.matchId == 0 and pendingTimeout ~= nil then
      dissolveReason = pendingTimeoutReason or 1
    elseif prev and prevMatchId > 0 and f.matchId == 0 and prevStage == ST.PLAY
      and not allReadyOf(prev) then
      dissolveReason = 1
    end
    local timedOut = dissolveReason > 0
    -- PLAY 缓存（node/超时原因用；在覆盖前保存）
    if f.stage == ST.PLAY then
      playCache = { players = C.copyList(f.players), readyMask = f.readyMask or 0,
        round = f.round, matchId = f.matchId }
    end
    frame = f
    if deferredMatch and deferredMatch ~= f.matchId then deferredMatch = nil end
    recvAt = now
    lastFrameAt = now
    local isNewVersion = (version ~= curVersion)
    curVersion = version
    local prior = match
    if spec.serverNames then
      local present={}
      for _,v in ipairs(f.members or {}) do present[v.id]=true end
      for id in pairs(names) do if not present[id] then names[id]=nil end end
      if #members<2 then lastHelloAt=-100 end
    end
    match = C.buildMatch(f, names)
    if match then
      C.decorateMatch(match, f, selfPid)
      -- 同场重开只换轮次。离场、换房主或新开一场均不能继承旧房主的选择。
      if prior and prior.id == match.id and prior.host == match.host then
        match.matchSeconds, match.paceRev, match.paceSent = prior.matchSeconds, prior.paceRev, prior.paceSent
        match.goal = prior.goal or 1
      else
        match.matchSeconds, match.paceRev, match.goal = C.PACE.TIMED, 0, 1
      end
      local same=prior and prior.id==match.id and prior.round==match.round
      match.ballots=same and prior.ballots or {}
      if f.stage==ST.VOTE then
        tallyRules(now)
        local mine=match.ballots[selfPid]
        if mine and ((not prior or prior.host~=match.host or #match.players~=#prior.players)
            or now-(mine.sent or 0)>=2) then sendBallot(mine,now) end
      end
      if match.host == selfPid and match.paceRev > 0 and (f.stage == ST.VOTE or f.stage == ST.PLAY)
        and (stageChanged or #match.players ~= #prior.players or now - (match.paceSent or 0) >= C.PACE.REPEAT) then
        publishPace(now)
      end
    end
    syncRequests(prior, now)
    -- members 排序
    members = {}
    memberById = {}
    for _, m in ipairs(f.members or {}) do
      members[#members + 1] = { id = m.id, activity = m.activity or 0 }
    end
    if selfPid > 0 and not memberById[selfPid] then
      local found = false
      for _, m in ipairs(members) do if m.id == selfPid then found = true end end
      if not found then
        members[#members + 1] = { id = selfPid,
          activity = solo and C.ACT.SOLO or 0 }
      end
    end
    table.sort(members, function(a, b) return a.id < b.id end)
    for _, m in ipairs(members) do memberById[m.id] = m end
    -- 本地状态重置（只在 id/round 或 stage 变化时；同轮重发不重置）
    if idChanged then
      matchResult = nil
      myPick = { modeVote = 2, teamPref = 0, rolePref = 0 }
      readyPending = nil
      focus = 0
      roomOverride = nil
      soloEndPrompt = false
      if prev then dismissed = {} end
    elseif stageChanged then
      readyPending = nil
      roomOverride = nil
    end
    -- 同一准备期只允许把截止时刻提前；迟到的整秒数不能把 55 又改回 56。
    -- 也不能按每个快照重置小数余量。是否超时、是否开赛仍由服务端决定。
    local remaining = math.max(0, f.left or 0)
    if stageChanged or f.stage ~= ST.PLAY or now + remaining < leftAt + leftVal then
      leftVal, leftAt = remaining, now
    end
    if readyPending and match and match.ready[selfPid] == readyPending.value then
      readyPending = nil
    end
    if match and focus > #(match.groups or {}) then focus = 0 end
    -- 阶段迁移提示
    if stageChanged and prev and prevMatchId > 0 then
      if f.matchId == prevMatchId and f.round == prevRound + 1 and f.stage == ST.PLAY then
        setNotice('restartPass', copyOr('room.notice.restartPassFmt', '全员同意 · 进入下一轮（保留模式与座次）'),
          { ttl = 3 })
      elseif f.matchId == 0 and prevStage >= ST.PLAY and not timedOut then
        -- 51 BACK 可在 PLAY/RUN/SETTLE 过半数通过后解散（server 不再发 67 NOTICE，由快照迁移给出提示）
        setNotice('backPass', copyOr('room.notice.backPassFmt', '已回到多人房间 · 可重新组队'),
          { ttl = 3 })
      elseif f.stage == ST.PLAY and prevStage == ST.VOTE then
        setNotice('start', copyOr('room.notice.startFmt', '进入 60 秒准备闸'), { ttl = 3 })
      end
    end
    -- 进入 SETTLE 时清掉上一阶段的临时提示（如"进入 60 秒准备闸"不应挂在结算屏；timeout 由下方重设）
    if stageChanged and f.stage == ST.SETTLE and notice and notice.kind ~= 'timeout' then
      notice = nil
    end
    -- 退出原因：1 PLAY 准备超时（保留谁已准备/谁未准备，不把已准备者当未准备）
    --           2 房主离开中止 / 3 人数不足中止（server META.timeout 2bit，可伴随 SETTLE 或解散）
    if timedOut then
      local ready, wait = {}, {}
      if dissolveReason == 1 then
        local src = nil
        if prev and prevStage == ST.PLAY and prevMatchId > 0 then src = prev
        elseif playCache then src = playCache end
        ready, wait = timeoutDetail(src)
      end
      timeoutInfo = { ready = ready, wait = wait, at = now, reason = dissolveReason }
      local txt
      if dissolveReason == 2 then
        txt = copyOr('room.notice.timeoutHost', '房主离开，对局已中止，已返回房间')
      elseif dissolveReason == 3 then
        txt = copyOr('room.notice.timeoutPlayers', '人数不足，对局已中止，已返回房间')
      else
        txt = copyOr('room.notice.timeout', '60 秒内未全员准备，已返回房间')
        if #ready > 0 or #wait > 0 then
          txt = txt .. ' · ' .. string.format(
            copyOr('room.notice.timeoutDetailFmt', '已准备：%s ｜ 未准备：%s'),
            #ready > 0 and table.concat(ready, '、') or '无',
            #wait > 0 and table.concat(wait, '、') or '无')
        end
      end
      pendingTimeout = nil
      pendingTimeoutReason = nil
      setNotice('timeout', txt, { kind = 'timeout', ready = ready, wait = wait, ttl = 15 })
    elseif f.matchId > 0 and timeoutInfo and idChanged and (f.timeout or 0) == 0 then
      timeoutInfo = nil
    end
    -- 中止原因（2 房主离开 / 3 人数不足）粘在本场 match.timeout 上：server 的 META.timeout 往往只保留一拍，
    -- 之后 SETTLE 期间为 0；main / guide 判「SETTLE 且 match.timeout==0 才算正常正式结束」时不会误判。
    if match and timeoutInfo and (timeoutInfo.reason or 0) > 0 then
      match.timeout = timeoutInfo.reason
    end
    local attached = match and (match.isPlayer or S.isSpectator())
    -- 观众改为参赛：旧身份也在房内，不能用“还在房内”充当 JOIN 成功。
    -- START 抢先到达时，服务端会把迟到的申请改成观战并排队等下一局。
    local confirmed = attached and (not joiningAt
      or (joiningAs == 'watch' and S.isSpectator())
      or (joiningAs == 'host' and match.isPlayer and match.host == selfPid)
      or (joiningAs == 'play' and (match.isPlayer or match.stageNo ~= ST.VOTE
        or C.bit(f.pendingJoinMask or 0, selfPid - 1) == 1)))
    if confirmed then
      local vote = openingMode
      clearJoin()
      soloEndPrompt = false
      if match.isPlayer then
        for i = #invitesIn, 1, -1 do
          if invitesIn[i].matchId == match.id then table.remove(invitesIn, i) end
        end
      end
      if notice and (notice.kind == 'invite' or notice.kind == 'soloEnded'
        or notice.kind == 'joinTimeout') then notice = nil end
      if prev and not idChanged and match.isPlayer and prev.host ~= match.host
        and match.stageNo == ST.VOTE then
        setNotice('hostChange', match.host == selfPid and '你已成为房主 · 由你邀请队友、开始准备'
          or ('房主已变更为 ' .. C.displayName(names, match.host)), {ttl=4})
      end
      -- OPEN 设置预览模式，不代表投过票。等四包里确认为房主后只投一次。
      if vote ~= nil and match.host == selfPid and match.stageNo == ST.VOTE then
        S.pick({modeVote=vote})
      end
    end
    if transition and (not attached or match.id ~= transition.mid) then
      local request = transition
      transition = nil
      if not attached then
        roomOverride, hoverId, pressId, focusId = nil, nil, nil, nil
        if request.to == 'home' then
          if onExit then onExit('left') end
        elseif request.to == 'watch' and match and match.id == request.mid then
          S.enterSpectate()
        end
      end
    end
    -- ACK：每版本一次；身份刚就绪时 lastAckVersion=-1 补发
    if version ~= lastAckVersion then
      lastAckVersion = version
      S.ack(version)
    end
    stats.accepts = stats.accepts + 1
    -- 空闲房间版本每拍递增；首帧、人数变化和每 30 版留样，保留对局诊断。
    if isNewVersion and (stageChanged or f.stage ~= ST.NONE or #f.members ~= #prev.members
        or version % 30 == 0) then
      local ps = {}
      for _, pid in ipairs(f.players or {}) do ps[#ps + 1] = pid end
      log(string.format('room frame v=%d stage=%d match=%d round=%d mode=%d players=%s readyMask=%d left=%d members=%d',
        tonumber(version) or 0, f.stage or 0, f.matchId or 0, f.round or 0, f.mode or 0,
        table.concat(ps, ','), f.readyMask or 0, f.left or 0, #f.members))
    end
    emitChange()
    return true
  end

  local function onSnapshotPart(pkt)
    local version = tonumber(pkt.a) or 0
    local kind = tonumber(pkt.kind)
    -- 时钟图按 1..255 循环发布。乱序补齐的旧四包不能重新打开上一阶段或撤销离场。
    -- 长时间断流则让完整新帧重新建立基线（包括重新开图的序号重置）。
    if version < 1 or version > 255 then return false end
    if curVersion > 0 and lastFrameAt and nowFn() - lastFrameAt < 5 then
      local distance = (version - curVersion) % 255
      if distance == 0 or distance > 127 then return false end
    end
    local bag = partsByVer[version]
    if not bag then
      bag = {}
      partsByVer[version] = bag
      partOrder[#partOrder + 1] = version
      while #partOrder > 4 do
        local old = table.remove(partOrder, 1)
        partsByVer[old] = nil
      end
    end
    bag[kind] = { b = pkt.b, c = pkt.c, d = pkt.d, e = pkt.e, f = pkt.f, g = pkt.g }
    local meta, play, mem, aux = bag[KS.META], bag[KS.PLAYERS], bag[KS.MEMBERS], bag[KS.AUX]
    if meta and play and mem and aux then
      partsByVer[version] = nil
      for i = #partOrder, 1, -1 do
        if partOrder[i] == version then table.remove(partOrder, i) end
      end
      local f = C.unpackSnapshot(bag)
      return applyFrame(f, version)
    end
    return false
  end

  -- ===== 邀请/事件 =====
  local function findInviteIn(id)
    for i = 1, #invitesIn do
      if invitesIn[i].id == id then return invitesIn[i], i end
    end
    return nil, nil
  end
  local function findInviteOut(id)
    for i = 1, #invitesOut do
      local it = invitesOut[i]
      if it.id ~= nil and it.id == id then return it, i end
    end
    for i = 1, #invitesOut do
      local it = invitesOut[i]
      if it.localId == id then return it, i end
    end
    return nil, nil
  end
  -- server 分配 inviteId（1..8）：收到 65 SENT(b=4,c=from) 后把最早未绑定的 outgoing 绑定到 a
  local function bindOutgoing(serverId, by)
    if by ~= selfPid then return false end
    for _, it in ipairs(invitesOut) do
      if it.id == nil then
        it.id = serverId
        log('room invite bound local=' .. tostring(it.localId) .. ' server=' .. tostring(serverId))
        emitChange()
        return true
      end
    end
    return false
  end
  local function nameOf(pid)
    pid = tonumber(pid) or 0
    if pid == selfPid and (names[pid] == nil or names[pid] == '') then
      local nm = nameFn()
      if type(nm) == 'string' and nm ~= '' then names[pid] = nm end
    end
    return C.displayName(names, pid)
  end
  S.nameOf = nameOf

  local function kindNameOf(kind)
    return copyOr('room.invites.kind.' .. tostring(kind or 0), '对局邀请')
  end
  local function scopeNameOf(scope)
    return copyOr('room.invites.target.' .. tostring(scope or 0), '成员')
  end

  local function addInvite(pkt)
    local now = nowFn()
    local id = tonumber(pkt.a) or 0
    local from = tonumber(pkt.b) or 0
    local kind = tonumber(pkt.c) or 0
    local mid = tonumber(pkt.d) or 0
    local ttl = tonumber(pkt.e) or T.INVITE_TTL
    if id <= 0 or from <= 0 or from == selfPid then return false end
    -- 已在本场 players 的玩家忽略指向本场的邀请（server scope 0 可能发给所有在线者）
    if match and match.id == mid and match.assignments and match.assignments[selfPid] then
      return false
    end
    local old, idx = findInviteIn(id)
    local it = { id = id, from = from, kind = kind, matchId = mid,
      ttl = ttl, at = now, expiresAt = now + ttl }
    if old then invitesIn[idx] = it else invitesIn[#invitesIn + 1] = it end
    dismissed[id] = nil
    stats.inviters = stats.inviters + 1
    if (not solo) or roomOverride ~= nil then
      setNotice('invite', string.format(copyOr('room.invites.inFmt', '%s 邀请你加入%s'),
        nameOf(from), kindNameOf(kind)), { ttl = 4 })
    end
    emitChange()
    if onInvite then pcall(onInvite, it) end
    log(string.format('room invite recv id=%d from=%d kind=%d match=%d ttl=%d', id, from, kind, mid, ttl))
    return true
  end

  -- 65 INVITE_END（server 定稿：定向给发起者|应答者；c=byPid；g=1 表示该邀请待回应清零/记录已清）
  --   b=1 拒绝 / b=2 接受 / b=3 取消（定向给剩余待回应者，c=发起者） / b=0 过期（不保证发）
  -- 关键：全房邀请逐人接受——别人接受/拒绝**不移除我的邀请**；只有 c==自己、取消或过期才清自己的收件。
  local function endInvite(id, status, by, g)
    local now = nowFn()
    if status == C.INVITE_END.SENT then
      return bindOutgoing(id, by)
    end
    local out, oi = findInviteOut(id)
    local inn, ii = findInviteIn(id)
    local byName = nameOf(by)
    -- 我的收件：取消/过期全体清；接受/拒绝只在「我是应答者」时清（别人应答时保留）。
    local mineGone = (status == C.INVITE_END.CANCEL or status == C.INVITE_END.EXPIRE)
      or (by == selfPid)
    if inn and mineGone then
      table.remove(invitesIn, ii)
      dismissed[id] = true
      if status == C.INVITE_END.CANCEL then
        setNotice('inviteCancel', copyOr('room.notice.inviteCancelFmt', '邀请已取消'), { ttl = 3 })
      end
    end
    -- 我发出的邀请：逐人计数；g=1 或本地估算待回应归零才收尾；取消/过期直接清。
    local outGone = false
    if out and (out.id ~= nil or id == out.localId) then
      if status == C.INVITE_END.CANCEL or status == C.INVITE_END.EXPIRE then
        outGone = true
      elseif status == C.INVITE_END.ACCEPT or status == C.INVITE_END.DECLINE then
        if by ~= nil and by > 0 and by ~= selfPid then
          out.responded = out.responded or {}
          if out.responded[by] == nil then
            out.responded[by] = status
            out.pending = math.max(0, (out.pending or 1) - 1)
          end
          if status == C.INVITE_END.ACCEPT then
            setNotice('inviteAccept', string.format(copyOr('room.notice.inviteAcceptFmt', '%s 接受了邀请'), byName),
              { ttl = 3 })
          elseif status == C.INVITE_END.DECLINE then
            setNotice('inviteDecline', string.format(copyOr('room.notice.inviteDeclineFmt', '%s 拒绝了邀请'), byName),
              { ttl = 3 })
          end
          if g == 1 or (out.pending or 0) <= 0 then outGone = true end
        elseif by == nil or by == 0 then
          -- 兼容不带 byPid 的旧包：视为整条结束
          outGone = true
        end
      end
      if outGone then table.remove(invitesOut, oi) end
    end
    emitChange()
    return inn ~= nil or out ~= nil
  end

  local function onReject(pkt)
    local reqKind = tonumber(pkt.a) or 0
    local reason = tonumber(pkt.b) or 0
    local nm = reasonName(reason)
    stats.rejects = stats.rejects + 1
    if reqKind == KC.OPEN or reqKind == KC.JOIN or reqKind == KC.INVITE_RESP then
      clearJoin()
    elseif reqKind == KC.LEAVE then transition = nil end
    -- 邀请附带 OPEN（无对局时先开合作组队）：若并发被 SECOND_MATCH 拒，不算用户的「开第二场」意图
    if reason == C.REJECT.SECOND_MATCH and inviteOpenAt and nowFn() - inviteOpenAt <= 0.5 then
      inviteOpenAt = nil
      log('room reject suppressed (invite flow) req=' .. tostring(reqKind))
      return true
    end
    -- 邀请 id 冲突或 4 槽已满：移除本地那条未发出的记录（下一次换号重试）
    local inviteConflict = false
    if reqKind == KC.INVITE and lastInviteLocalId then
      local it, idx = findInviteOut(lastInviteLocalId)
      if it and it.expiresAt > nowFn() then
        table.remove(invitesOut, idx)
        log('room invite rejected id=' .. tostring(lastInviteLocalId) .. ' reason=' .. tostring(reason))
      end
      lastInviteLocalId = nil
      if reason == C.REJECT.NOT_ALLOWED then
        inviteConflict = true
        local txt = copyOr('room.notice.inviteConflict', '邀请发送失败（编号冲突或同时邀请已满 3 条），请重试')
        setNotice('inviteConflict', txt, { kind = 'inviteConflict', ttl = 4 })
        hint(txt)
        return true
      end
    end
    -- 第二场被拒：不改 match / 场景 / 本地选择，仅提示
    setNotice(nm, reasonText(reason), { kind = nm, ttl = (reason == C.REJECT.SECOND_MATCH) and 5 or 3 })
    hint(reasonText(reason))
    log('room reject req=' .. tostring(reqKind) .. ' reason=' .. tostring(nm)
      .. ' match=' .. tostring(pkt.c or 0))
    return true
  end

  local function onNoticePkt(pkt)
    local code = tonumber(pkt.a) or 0
    local pid = tonumber(pkt.b) or 0
    local e = tonumber(pkt.e) or 0
    local nm = nameOf(pid)
    if code == C.NOTICE.TIMEOUT then
      local reason = (e >= 1 and e <= 3) and e or 1
      pendingTimeout = nowFn()
      pendingTimeoutReason = reason
      if (not match) or match.stageNo ~= ST.PLAY then
        local ready, wait = {}, {}
        if reason == 1 then ready, wait = timeoutDetail(playCache) end
        timeoutInfo = { ready = ready, wait = wait, at = nowFn(), reason = reason }
        local txt
        if reason == 2 then
          txt = copyOr('room.notice.timeoutHost', '房主离开，对局已中止，已返回房间')
        elseif reason == 3 then
          txt = copyOr('room.notice.timeoutPlayers', '人数不足，对局已中止，已返回房间')
        else
          txt = copyOr('room.notice.timeout', '60 秒内未全员准备，已返回房间')
          if #ready > 0 or #wait > 0 then
            txt = txt .. ' · ' .. string.format(
              copyOr('room.notice.timeoutDetailFmt', '已准备：%s ｜ 未准备：%s'),
              #ready > 0 and table.concat(ready, '、') or '无',
              #wait > 0 and table.concat(wait, '、') or '无')
          end
        end
        setNotice('timeout', txt, { kind = 'timeout', ready = ready, wait = wait, ttl = 15 })
      end
    elseif code == C.NOTICE.RESTART_PASS then
      setNotice('restartPass', copyOr('room.notice.restartPassFmt', '全员同意 · 进入下一轮（保留模式与座次）'), { ttl = 3 })
    elseif code == C.NOTICE.BACK_PASS then
      setNotice('backPass', copyOr('room.notice.backPassFmt', '已回到多人房间 · 可重新组队'), { ttl = 3 })
    elseif code == C.NOTICE.INVITE_ACCEPT then
      setNotice('inviteAccept', string.format(copyOr('room.notice.inviteAcceptFmt', '%s 接受了邀请'), nm), { ttl = 3 })
    elseif code == C.NOTICE.INVITE_DECLINE then
      setNotice('inviteDecline', string.format(copyOr('room.notice.inviteDeclineFmt', '%s 拒绝了邀请'), nm), { ttl = 3 })
    elseif code == C.NOTICE.NEXT_ROUND then
      setNotice('nextRound', string.format(copyOr('room.notice.nextRoundFmt', '%s 申请下一局'), nm), { ttl = 3 })
    elseif code == C.NOTICE.HOST_CHANGE then
      setNotice('hostChange', string.format(copyOr('room.notice.hostChangeFmt', '房主已变更为 %s'), nm), { ttl = 3 })
    elseif code == C.NOTICE.SECOND_MATCH_REJECT then
      setNotice('secondMatch', copyOr('room.notice.secondMatch', '已有进行中的对局：第二场已拒绝，当前局不受影响'), { ttl = 5 })
    elseif code == C.NOTICE.MATCH_OPEN then
      setNotice('matchOpen', string.format(copyOr('room.notice.matchOpenFmt', '%s 发起了对局'), nm), { ttl = 3 })
    elseif code == C.NOTICE.JOIN then
      setNotice('join', string.format(copyOr('room.notice.joinFmt', '%s 加入了对局'), nm), { ttl = 2 })
    elseif code == C.NOTICE.LEAVE then
      setNotice('leave', string.format(copyOr('room.notice.leaveFmt', '%s 离开了对局'), nm), { ttl = 2 })
    elseif code == C.NOTICE.START then
      setNotice('start', copyOr('room.notice.startFmt', '进入 60 秒准备闸'), { ttl = 3 })
    end
    log('room notice code=' .. tostring(code) .. ' pid=' .. tostring(pid) .. ' e=' .. tostring(e))
    emitChange()
    return true
  end

  function S.onPacket(pkt)
    if type(pkt) ~= 'table' then return false end
    if not live then return false end
    local kind = tonumber(pkt.kind) or 0
    local from = tonumber(pkt.from) or 0
    stats.packets = stats.packets + 1
    if from == selfPid and selfPid > 0 then return false end
    if kind==C.PACE.RECV and pkt.b==C.PACE.VOTE then
      local w=tonumber(pkt.c)
      if not match or pkt.a~=from or not w or w<=0 or w>=1073741824 or w%1~=0
        or (w&31)~=match.id or ((w>>5)&31)~=match.round then return false end
      return record(from,(w>>10)&15,(w>>14)&32767,((w>>29)&1)==1,nowFn())
    end
    if kind == C.PACE.RECV and pkt.b == C.PACE.TAG then
      local word = math.floor(tonumber(pkt.c) or 0)
      if not match or from ~= match.host or pkt.a ~= from or word <= 0 or word > 0x7fffffff
        or (match.stageNo ~= ST.VOTE and match.stageNo ~= ST.PLAY)
        or (word & 31) ~= match.id or ((word >> 5) & 31) ~= match.round
        or (word >> 26)>4 or ((word >> 11)&32767) <= match.paceRev then return false end
      local previous = match.matchSeconds
      match.paceRev = (word >> 11)&32767
      match.goal = (word >> 26)+1
      match.matchSeconds = (word & 1024) ~= 0 and 0 or C.PACE.TIMED
      if previous ~= match.matchSeconds and match.stageNo == ST.PLAY and match.isPlayer then
        setNotice('start', copyOr('room.notice.startFmt', '进入 60 秒准备闸'), { ttl = 3 })
      else
        emitChange()
      end
      return true
    end
    if kind >= KS.META and kind <= KS.AUX then
      onSnapshotPart(pkt)
      return true
    end
    if kind == KS.INVITE then return addInvite(pkt) end
    if kind == KS.INVITE_END then
      return endInvite(tonumber(pkt.a) or 0, tonumber(pkt.b) or 0, tonumber(pkt.c) or 0, tonumber(pkt.g) or 0)
    end
    if kind == KS.REJECT then return onReject(pkt) end
    if kind == KS.NOTICE then return onNoticePkt(pkt) end
    if kind == KS.NAME then
      if spec.serverNames then return false end
      local nm = C.nameFromPkt(pkt)
      if nm ~= '' and from > 0 then
        if names[from] ~= nm then
          names[from] = nm
          emitChange()
        end
        return true
      end
      return false
    end
    return false
  end

  -- ===== 生命周期 =====
  function S.open(opts)
    opts = opts or {}
    live = true
    syncSelf()
    pendingHello = true
    if opts.solo then solo = true end
    roomOverride = nil
    if selfPid > 0 then
      S.hello()
      S.resync()
    end
    emitChange()
    return true
  end

  function S.close()
    live = false
    hoverId, pressId, focusId = nil, nil, nil
    emitChange()
    return true
  end

  function S.setSolo(on)
    if on and ((match and match.assignments and match.assignments[selfPid]) or S.isSpectator()) then
      hint(reasonText(C.REJECT.NOT_ALLOWED))
      return false
    end
    solo = on == true
    deferredMatch = nil
    roomOverride = nil
    soloEndPrompt = false
    soloEndedFlag = false
    if solo then dismissed = {} end
    S.send(KC.ACTIVITY, solo and 1 or 0)
    emitChange()
    return true
  end

  function S.hasInviteNotice()
    return S.soloInvite() ~= nil
  end

  -- 非阻挡邀请小通知：任何主界面（单机/标题/房间外）都可调用
  --   local nodes, hits = VIEW.soloNotice(S.soloNoticeModel(), opts)
  -- 点击把 hitId 交给 S.activate(id)（accept/later/decline/close 同一套动作）。
  function S.soloEnded()
    if not solo then return false end
    solo = false
    soloEndedFlag = true
    S.send(KC.ACTIVITY, 0)
    local reserved = deferredMatch
    deferredMatch = nil
    if match and match.id == reserved then
      soloEndPrompt = false
      return S.joinMatch()
    end
    roomOverride = 'home'
    soloEndPrompt = (match ~= nil) or (#invitesIn > 0)
    if soloEndPrompt then
      setNotice('soloEnded', copyOr('room.notice.soloEnded', '单机已结束 · 可加入当前对局'), { ttl = 10 })
    end
    emitChange()
    if onSoloEnd then pcall(onSoloEnd, soloEndPrompt) end
    return soloEndPrompt
  end

  function S.setName(str)
    if type(str) ~= 'string' or str == '' then return end
    if selfPid > 0 then names[selfPid] = str end
    if str ~= lastName then
      lastName = str
      pendingHello = true
    end
    emitChange()
  end

  -- ===== 每帧 =====
  function S.tick()
    if not live then return false end
    local now = nowFn()
    changed = false
    if selfPid <= 0 then syncSelf() end
    if selfPid > 0 then
      local nm = nameFn()
      if type(nm) == 'string' and nm ~= '' and (names[selfPid] ~= nm) then
        names[selfPid] = nm
        if nm ~= lastName then pendingHello = true end
      end
    end
    if inviteOpenAt and now - inviteOpenAt > 0.5 then inviteOpenAt = nil end
    if transition and now - transition.at >= 5 then
      transition = nil
      hint('尚未确认离场，请重试')
    end
    if joiningAt and now - joiningAt >= 5 then
      clearJoin()
      setNotice('joinTimeout', '没有收到入队确认，请重试', { ttl=4 })
    end
    if poll then
      local ok, list = pcall(poll)
      if ok and type(list) == 'table' then
        for i = 1, #list do S.onPacket(list[i]) end
      elseif not ok then
        log('room poll fail :: ' .. tostring(list))
      end
    end
    if spec.serverNames then
      if selfPid>0 and lastFrameAt==nil and now-lastResyncAt>=T.RESYNC_EVERY then S.resync() end
    elseif selfPid > 0 and (pendingHello or now - lastHelloAt >= T.HELLO_EVERY) then
      S.hello()
      if lastFrameAt == nil then S.resync() end
    end
    if selfPid > 0 and curVersion >= 0 and lastAckVersion ~= curVersion then
      lastAckVersion = curVersion
      S.ack(curVersion)
    end
    -- Request once for all missing seats. Throttle even if a returned name is empty.
    if spec.serverNames then
      if #members>1 and now-lastHelloAt>=3 then
        for _,v in ipairs(members) do
          if not names[v.id] then S.hello() break end
        end
      end
    elseif selfPid > 0 then
      for _, m in ipairs(members) do
        if m.id ~= selfPid and names[m.id] == nil then
          if now - (nameReqAt[m.id] or -1e9) >= 3 then
            nameReqAt[m.id] = now
            S.hello()
            break
          end
        end
      end
    end
    -- 邀请到期
    for i = #invitesIn, 1, -1 do
      if invitesIn[i].expiresAt <= now then
        local it = table.remove(invitesIn, i)
        dismissed[it.id] = true
        changed = true
        log('room invite expired (in) id=' .. tostring(it.id))
      end
    end
    for i = #invitesOut, 1, -1 do
      if invitesOut[i].expiresAt <= now then
        local it = table.remove(invitesOut, i)
        changed = true
        log('room invite expired (out) id=' .. tostring(it.id))
      end
    end
    -- 通知到期（timeout 也随时间消失；不阻挡下一轮操作）
    if notice and now >= (notice.expiresAt or 0) then
      notice = nil
      changed = true
    end
    -- 准备请求等待上限（服务端没确认允许重试）
    if readyPending and now - readyPending.at >= T.READY_PENDING then
      readyPending = nil
      hint(copyOr('room.notice.readyTimeout', '同步超时，请重试'))
      changed = true
    end
    -- 缺包重同步
    if selfPid > 0 and lastFrameAt and now - lastFrameAt >= T.RESYNC_AFTER
      and now - lastResyncAt >= T.RESYNC_EVERY then
      S.resync()
    end
    return changed
  end

  -- ===== 派生 =====
  function S.left()
    local st = frame and frame.stage or 0
    if st == ST.PLAY then
      local v = leftVal - math.floor(nowFn() - leftAt)
      if v < 0 then v = 0 end
      return v
    end
    return math.max(0, math.floor(leftVal or 0))
  end

  function S.isSpectator()
    if not match then return false end
    if match.assignments and match.assignments[selfPid] then return false end
    local m = memberById[selfPid]
    if m and m.activity == C.ACT.SPECTATE then return true end
    return false
  end

  local function autoScreen()
    if not frame then return 'home' end
    if match then
      if match.assignments and match.assignments[selfPid] then
        if match.stageNo == ST.VOTE then return 'team' end
        if match.stageNo == ST.PLAY then return 'ready' end
        if match.stageNo == ST.RUN then return 'run' end
        if match.stageNo == ST.SETTLE then return 'settle' end
      elseif S.isSpectator() then
        return 'spectate'
      end
    end
    return 'home'
  end

  function S.autoScreen() return autoScreen() end
  function S.override() return roomOverride end

  function S.screenName()
    if not live then return 'none' end
    local auto = autoScreen()
    if match and match.stageNo == ST.RUN and (match.isPlayer or S.isSpectator()) then
      return 'run'
    end
    if solo and roomOverride == nil then return 'none' end
    if roomOverride then
      if roomOverride == 'home' or roomOverride == 'invites' then return roomOverride end
      if roomOverride == 'spectate' and match then return 'spectate' end
    end
    return auto
  end

  function S.isSolo() return solo end

  function S.soloInvite()
    local now = nowFn()
    local best
    for _, it in ipairs(invitesIn) do
      if it.expiresAt > now and not dismissed[it.id] then
        if not best or it.at < best.at then best = it end
      end
    end
    return best
  end

  -- 统一 match 对象（给 sync/arena/教学；未开局为 nil）。
  -- match.left 每次取本地走表值（1Hz 快照之间也平滑），ready/names/players 等服务端字段原样。
  function S.match()
    if not match then return nil end
    match.left = S.left()
    return match
  end

  -- ===== 结算结果（供结算屏显示实际胜负/分数；主控在 SETTLE 提供）=====
  -- 接受两种来源并归一化：
  --   · arena copyResult / snap.result：{winner=1|2|nil, reason='topout'|'time'|'offline'|'draw', draw, scores={[1],[2]}, lines={[1],[2]}, clockLeft, at, board, loserTeam}
  --   · sync net:result()：{winner, reason, draw, score1, score2, lines1, lines2, clockLeft, at, ...}
  -- 也接受数字 reason（1 topout / 2 time / 3 offline / 4 draw / 5 health）。
  local REASON_BY_CODE = { [1] = 'topout', [2] = 'time', [3] = 'offline', [4] = 'draw', [5] = 'health' }
  local function normalizeResult(raw)
    if type(raw) ~= 'table' then return nil end
    local function num(...)
      local n = select('#', ...)
      for i = 1, n do
        local raw = select(i, ...)
        if raw ~= nil then
          local v = tonumber(raw)
          if v then return v end
        end
      end
      return 0
    end
    local sc = type(raw.scores) == 'table' and raw.scores or {}
    local ln = type(raw.lines) == 'table' and raw.lines or {}
    local s1 = num(sc[1], sc.team1, raw.score1, raw.s1)
    local s2 = num(sc[2], sc.team2, raw.score2, raw.s2)
    local l1 = num(ln[1], ln.team1, raw.lines1, raw.l1)
    local l2 = num(ln[2], ln.team2, raw.lines2, raw.l2)
    local w = num(raw.winner, raw.winnerTeam)
    if w ~= 1 and w ~= 2 then w = 0 end
    local reason = raw.reason
    if type(reason) == 'number' then reason = REASON_BY_CODE[reason] or '' end
    if type(reason) ~= 'string' then reason = '' end
    local draw = (w == 0) or (raw.draw == true)
    return {
      winner = w, draw = draw, reason = reason, health = raw.health,
      goal=raw.goal, tally=raw.tally, deathmatch=raw.deathmatch,
      scores = { s1, s2 }, lines = { l1, l2 },
      clockLeft = num(raw.clockLeft), at = num(raw.at),
      board = num(raw.board), loserTeam = num(raw.loserTeam),
    }
  end

  -- 主控在进入 SETTLE 时调用：room.setResult(net:result())（必须在 net:setMatch(nil) 之前取）
  -- 或构造 room 时注入 spec.result = function() return net and net:result() end（自动拉取）。
  function S.setResult(raw)
    matchResult = normalizeResult(raw)
    emitChange()
    return matchResult ~= nil
  end

  function S.clearResult()
    matchResult = nil
    emitChange()
    return true
  end

  function S.result()
    if matchResult then return matchResult end
    if match and match.stageNo == ST.SETTLE and spec.result then
      local okR, rawR = pcall(spec.result)
      if okR then return normalizeResult(rawR) end
    end
    return nil
  end
  function S.frame() return frame end

  -- 已准备名单 / 等待他人 / 超时原因（给 lead、教学屏、view_room 共用）
  function S.readyInfo()
    local out = { ready = {}, waiting = {}, readyCount = 0, need = 0, allReady = false,
      left = 0, leftTotal = 60, pending = readyPending ~= nil, timeout = timeoutInfo }
    if match then
      out.readyCount = match.readyCount or 0
      out.need = #(match.players or {})
      out.allReady = out.need > 0 and out.readyCount >= out.need
      out.ready = match.readyList or {}
      out.waiting = match.waiting or {}
      out.left = S.left()
      out.leftTotal = 60
    end
    return out
  end

  function S.soloNoticeModel()
    local it = S.soloInvite()
    if not it then return nil end
    local summary = ''
    if match then
      local ms = copyOr('room.mode.pvpShort', '对抗')
      if match.mode ~= 1 then ms = copyOr('room.mode.coopShort', '合作') end
      summary = string.format(copyOr('room.solo.matchFmt', '%s %d 人'),
        ms, #(match.players or {}))
    end
    return {
      screen = 'soloNotice', solo = solo,
      invite = { id = it.id, from = it.from, fromName = nameOf(it.from), kind = it.kind,
        kindName = kindNameOf(it.kind), matchId = it.matchId, matchSummary = summary },
    }
  end

  function S.model()
    if not live then return { screen = 'none', live = false } end
    local now = nowFn()
    local selfName = nameOf(selfPid)
    -- 成员（带上名字/活动/是否本场/是否可邀请）
    local mlist = {}
    local invitedSet = {}
    for _, it in ipairs(invitesOut) do
      if it.scope == C.INVITE_TARGET.ONE and it.expiresAt > now then
        invitedSet[it.targetPid] = true
      end
    end
    for _, mem in ipairs(members) do
      local isMe = (mem.id == selfPid)
      local inMatch = match and match.assignments and match.assignments[mem.id] ~= nil
      local inSpec = (mem.activity == C.ACT.SPECTATE)
      -- 无对局也可逐成员邀请：controller.inviteTarget 会先 42 OPEN(0) 再 45 INVITE(指定)）
      local canInv = (not isMe) and (not inMatch)
      mlist[#mlist + 1] = {
        id = mem.id, name = nameOf(mem.id), activity = mem.activity,
        isMe = isMe, inMatch = inMatch == true, inSpec = inSpec,
        invitable = canInv,
        invited = invitedSet[mem.id] == true,
      }
    end
    local incoming, outgoing = {}, {}
    for _, it in ipairs(invitesIn) do
      if it.expiresAt > now then
        incoming[#incoming + 1] = { id = it.id, from = it.from, fromName = nameOf(it.from),
          kind = it.kind, kindName = kindNameOf(it.kind), matchId = it.matchId,
          ttl = math.max(0, math.ceil(it.expiresAt - now)), at = it.at }
      end
    end
    for _, it in ipairs(invitesOut) do
      if it.expiresAt > now then
        outgoing[#outgoing + 1] = { id = it.localId, serverId = it.id or 0,
          scope = it.scope, targetPid = it.targetPid,
          targetName = it.targetName, kind = it.kind, kindName = kindNameOf(it.kind),
          matchId = it.matchId, nPlayers = it.nPlayers,
          ttl = math.max(0, math.ceil(it.expiresAt - now)), at = it.at }
      end
    end
    local nAll, nLast, nSpec = false, false, false
    for _, it in ipairs(outgoing) do
      if it.scope == C.INVITE_TARGET.ALL then nAll = true
      elseif it.scope == C.INVITE_TARGET.LAST_TEAM then nLast = true
      elseif it.scope == C.INVITE_TARGET.SPECTATORS then nSpec = true end
    end
    local lastTeamTargets = {}
    if frame and frame.lastTeamMask then
      for _, pid in ipairs(C.pidList(frame.lastTeamMask)) do
        local inMatch = match and match.assignments and match.assignments[pid] ~= nil
        if pid ~= selfPid and not inMatch then lastTeamTargets[#lastTeamTargets + 1] = pid end
      end
    end
    local noticeView
    if notice and now < (notice.expiresAt or 0) then
      noticeView = { text = notice.text, code = notice.code, kind = notice.kind,
        ready = notice.ready, wait = notice.wait }
    end
    if (not noticeView) and soloEndPrompt then
      noticeView = { text = copyOr('room.notice.soloEnded', '单机已结束 · 可加入当前对局'),
        code = 'soloEnded', kind = 'soloEnded' }
    end
    local myPickCopy = { modeVote = myPick.modeVote, teamPref = myPick.teamPref,
      rolePref = myPick.rolePref }
    -- 结算结果：仅 SETTLE 展示；优先 setResult 缓存，否则拉 spec.result()（主控接 net:result()/arena result）
    local resView = nil
    if match and match.stageNo == ST.SETTLE then
      resView = matchResult
      if (not resView) and spec.result then
        local okR, rawR = pcall(spec.result)
        if okR then resView = normalizeResult(rawR) end
      end
    end
    return {
      screen = S.screenName(),
      live = true,
      solo = solo,
      leaving = transition and transition.to,
      joining = joiningAt ~= nil,
      self = selfPid,
      selfName = selfName,
      members = mlist,
      match = match,
      invites = { incoming = incoming, outgoing = outgoing },
      invitedSet = invitedSet,
      invitedAll = nAll, invitedLast = nLast, invitedSpec = nSpec,
      lastTeamCount = #lastTeamTargets,
      lastTeamTargets = lastTeamTargets,
      notice = noticeView,
      focus = focus,
      isSpectator = S.isSpectator(),
      myPick = myPickCopy,
      left = S.left(),
      leftTotal = 60,
      readyPending = readyPending ~= nil,
      guideMask = frame and frame.guideMask or 0,
      selfGuide = C.guideName(frame and frame.guideMask or 0),
      soloEnded = soloEndedFlag,
      soloEndPrompt = soloEndPrompt,
      timeout = timeoutInfo,
      result = resView,
    }
  end

  -- ===== 动作实现 =====
  local function inMatchAsPlayer()
    return match ~= nil and match.assignments ~= nil and match.assignments[selfPid] ~= nil
  end

  function S.openMatch(mode)
    if joiningAt or transition or match then return false end
    mode = (tonumber(mode) == 1) and 1 or 0
    local ok = S.send(KC.OPEN, mode)
    if ok then
      joiningAt, openingMode, joiningAs = nowFn(), mode, 'host'
      joiningText = copyOr('room.hint.opening', '正在发起对局…')
    end
    return ok
  end

  function S.joinMatch()
    if not match then hint(reasonText(C.REJECT.NO_MATCH)) return false end
    if inMatchAsPlayer() then
      roomOverride = nil
      emitChange()
      return true
    end
    if transition or joiningAt then return false end
    local ok = S.send(KC.JOIN, match.id, 0)
    if ok then
      joiningAt, roomOverride, joiningAs = nowFn(), nil, 'play'
      if solo then
        solo = false
        if onLeaveSolo then pcall(onLeaveSolo, 'join') end
      end
      joiningText = copyOr('room.hint.joining', '正在加入对局…')
    end
    emitChange()
    return ok
  end

  function S.enterSpectate()
    if not match then hint(reasonText(C.REJECT.NO_MATCH)) return false end
    if inMatchAsPlayer() then
      roomOverride = nil
      emitChange()
      return true
    end
    if transition or joiningAt then return false end
    local ok = S.send(KC.JOIN, match.id, 1)
    if ok then
      joiningAt, roomOverride, joiningAs = nowFn(), nil, 'watch'
      if solo then
        solo = false
        if onLeaveSolo then pcall(onLeaveSolo, 'spectate') end
      end
      joiningText = copyOr('room.hint.spectating', '正在进入观战…')
    end
    emitChange()
    return ok
  end

  -- 离开对局：VOTE 阶段直接离场（44 LEAVE）；PLAY/RUN/SETTLE 一律走回大厅投票（51 BACK_VOTE，过半数）
  -- —— RUN 阶段不再「按键无效」：一人也可发起，过半数通过即回房间；进度用 backVoteInfo()/match.back 给 court。
  function S.leaveMatch()
    if not match then return false end
    local st = match.stageNo
    if st == ST.VOTE then
      if not inMatchAsPlayer() then return false end
      local ok = S.send(KC.LEAVE, match.id)
      if ok then hint(copyOr('room.hint.left', '已离开对局')) end
      roomOverride = nil
      emitChange()
      return ok
    end
    return S.voteBack()
  end

  function S.exitSpectate()
    local mid = match and match.id or 0
    local ok = S.send(KC.LEAVE, mid)
    if ok then hint(copyOr('room.hint.exitSpec', '已退出观战，回到房间')) end
    roomOverride = nil
    emitChange()
    return ok
  end

  function S.setNextRound(on)
    if not match then hint(reasonText(C.REJECT.NO_MATCH)) return false end
    if not S.isSpectator() then
      hint(reasonText(C.REJECT.NOT_ALLOWED))
      return false
    end
    local ok = S.send(KC.NEXT_ROUND, on and 1 or 0, match.id, match.round)
    if ok then hint(on and copyOr('room.hint.nextOn', '已申请下一局')
      or copyOr('room.hint.nextOff', '已取消下一局申请')) end
    emitChange()
    return ok
  end

  function S.pick(fields)
    if not match then return false end
    if not inMatchAsPlayer() then hint(reasonText(C.REJECT.NOT_ALLOWED)) return false end
    if match.stageNo ~= ST.VOTE then hint(reasonText(C.REJECT.BAD_STAGE)) return false end
    fields = fields or {}
    if fields.modeVote ~= nil then myPick.modeVote = tonumber(fields.modeVote) or 2 end
    if fields.teamPref ~= nil then myPick.teamPref = tonumber(fields.teamPref) or 0 end
    if fields.rolePref ~= nil then myPick.rolePref = tonumber(fields.rolePref) or 0 end
    local ok = S.send(KC.PICK, match.id, myPick.modeVote, myPick.teamPref, myPick.rolePref, match.round)
    emitChange()
    return ok
  end

  -- 兼容旧大厅的入口，同样只投一票。
  function S.setGoal(id)
    if not match or not id or id<1 or id>5 then return false end
    return S.voteRule(id+(match.matchSeconds==0 and 5 or 0))
  end
  function S.togglePace()
    if not match then return false end
    return S.voteRule((match.goal or 1)+(match.matchSeconds==0 and 0 or 5))
  end

  function S.start()
    if not match then hint(reasonText(C.REJECT.NO_MATCH)) return false end
    if not inMatchAsPlayer() then hint(reasonText(C.REJECT.NOT_ALLOWED)) return false end
    if match.stageNo ~= ST.VOTE then hint(reasonText(C.REJECT.BAD_STAGE)) return false end
    if selfPid ~= match.host then hint(reasonText(C.REJECT.NOT_HOST)) return false end
    if #(match.players or {}) < 2 then hint(reasonText(C.REJECT.PLAYERS_MIN)) return false end
    local ok = S.send(KC.START, match.id, 1, match.round)
    if ok then hint(copyOr('room.hint.starting', '开始准备…')) end
    return ok
  end

  function S.readyToggle()
    if not match then hint(reasonText(C.REJECT.NO_MATCH)) return false end
    if match.stageNo == ST.PLAY then
      if not inMatchAsPlayer() then hint(reasonText(C.REJECT.NOT_ALLOWED)) return false end
      if readyPending then
        hint(copyOr('room.hint.readyPending', '准备请求已发送，等待同步…'))
        return false
      end
      local cur = match.ready[selfPid] == true
      local target = not cur
      local ok = S.send(KC.READY, match.id, target and 1 or 0, match.round)
      if ok then
        readyPending = { value = target, at = nowFn() }
        hint(target and copyOr('room.notice.readyDone', '已准备')
          or copyOr('room.notice.readyCancel', '已取消准备'))
        emitChange()
      end
      return ok
    elseif match.stageNo == ST.VOTE then
      return S.start()
    end
    hint(reasonText(C.REJECT.BAD_STAGE))
    return false
  end

  local function vote(kind, mineField, onText, offText, allowed)
    if not match then hint(reasonText(C.REJECT.NO_MATCH)) return false end
    if not inMatchAsPlayer() then hint(reasonText(C.REJECT.NOT_ALLOWED)) return false end
    local st = match.stageNo
    local okStage = false
    for _, s in ipairs(allowed or { ST.SETTLE }) do if st == s then okStage = true end end
    if not okStage then hint(reasonText(C.REJECT.BAD_STAGE)) return false end
    local info = match[mineField] or {}
    local target = not (info.mine == true)
    local ok = S.send(kind, match.id, target and 1 or 0, match.round)
    if ok then hint(target and onText or offText) end
    emitChange()
    return ok
  end

  -- 50 RESTART_VOTE：仅 SETTLE，全员同意才进入下一轮（保留模式/座次，回准备闸）
  function S.voteRestart()
    return vote(KC.RESTART, 'restart', copyOr('room.hint.voteRestart', '已同意同局重开'),
      copyOr('room.hint.voteRestartOff', '已取消重开同意'), { ST.SETTLE })
  end

  -- 51 BACK_VOTE：PLAY / RUN / SETTLE 均可发（仅本局玩家）；超过半数同意即回大厅
  -- （server 判据：同意人数*2 > nPlayers；need = floor(n/2)+1）。RUN 里由 court/主入口展示投票进度。
  function S.voteBack()
    return vote(KC.BACK, 'back', copyOr('room.hint.voteBack', '已同意回大厅'),
      copyOr('room.hint.voteBackOff', '已取消回厅同意'), { ST.PLAY, ST.RUN, ST.SETTLE })
  end

  function S.voteRequest()
    if transition or not live then return nil end
    for _, field in ipairs({'restart','back'}) do
      local r = requests[field]
      if r and not r.dismissed then return r end
    end
  end

  function S.answerVote(r, yes)
    -- 防止撤票/换轮的旧热区、双击把同意翻成取消；稍后不发送任何投票。
    if not r or S.voteRequest() ~= r then return false end
    if yes then
      local ok
      if r.field == 'restart' then ok = S.voteRestart() else ok = S.voteBack() end
      if not ok then return false end
    end
    r.dismissed = true
    return true
  end

  function S.voteCancel()
    if not match or not inMatchAsPlayer() then
      hint(reasonText(C.REJECT.BAD_STAGE))
      return false
    end
    local sent = false
    if match.restart and match.restart.mine and match.stageNo == ST.SETTLE then
      sent = S.send(KC.RESTART, match.id, 0, match.round) or sent
    end
    if match.back and match.back.mine then
      sent = S.send(KC.BACK, match.id, 0, match.round) or sent
    end
    if sent then hint(copyOr('room.hint.voteCancel', '已撤销投票')) end
    emitChange()
    return sent
  end

  -- RUN/PLAY 回厅投票进度（给 court 视图/主入口提示）：need=floor(n/2)+1，passed=count>=need。
  function S.backVoteInfo()
    local out = { active = false, count = 0, need = 0, mine = false, passed = false,
      list = {}, names = {}, remaining = {}, remainingNames = {}, n = 0, stage = nil }
    if not match then return out end
    local info = match.back or {}
    local names = match.names or {}
    out.n = #(match.players or {})
    out.count = info.count or 0
    out.need = info.need or (math.floor(out.n / 2) + 1)
    out.mine = info.mine == true
    out.passed = out.count >= out.need
    out.active = out.count > 0
    out.stage = match.stage
    out.list = info.list or {}
    for _, pid in ipairs(out.list) do out.names[#out.names + 1] = names[pid] or ('P' .. pid) end
    for _, pid in ipairs(info.remaining or {}) do
      out.remaining[#out.remaining + 1] = pid
      out.remainingNames[#out.remainingNames + 1] = names[pid] or ('P' .. pid)
    end
    return out
  end

  -- 邀请 id：客户端生成 1..15（45 的 e），server 直接沿用为 64/65 的 a；
  -- 并发上限 4；id 冲突/满槽 → REJECT(45,10)，客户端移除本地记录并提示重试（下一次换号）。
  local function nextLocalInviteId()
    for _ = 1, 15 do
      inviteLocalSeq = (inviteLocalSeq % 15) + 1
      local used = false
      for _, it in ipairs(invitesOut) do
        if it.localId == inviteLocalSeq or it.id == inviteLocalSeq then used = true break end
      end
      if not used then return inviteLocalSeq end
    end
    return nil
  end

  function S.inviteTarget(scope, pid, kind)
    scope = tonumber(scope) or C.INVITE_TARGET.ONE
    pid = tonumber(pid) or 0
    kind = tonumber(kind)
    if kind == nil then
      kind = (scope == C.INVITE_TARGET.LAST_TEAM) and 1
        or (scope == C.INVITE_TARGET.SPECTATORS) and 2 or 0
    end
    if selfPid <= 0 then syncSelf() end
    local now = nowFn()
    -- 三个页面共用发件箱。全房邀请还在等待时，不让连点或快捷键占满三个槽。
    if scope == C.INVITE_TARGET.ALL then
      for _, it in ipairs(invitesOut) do
        if it.scope == scope and it.expiresAt > now and (it.matchId == 0 or (match and it.matchId == match.id)) then
          hint('已邀请 · 请在「邀请」查看回应')
          return false
        end
      end
    end
    -- 解析目标（先校验，再决定是否先 OPEN）
    local targetName
    if scope == C.INVITE_TARGET.ONE then
      if pid <= 0 or pid == selfPid then hint(reasonText(C.REJECT.NO_TARGET)) return false end
      if match and match.assignments and match.assignments[pid] then
        hint(copyOr('room.hint.alreadyIn', '对方已在本场')) return false
      end
      targetName = nameOf(pid)
    elseif scope == C.INVITE_TARGET.ALL then
      -- 全房 = 除自己外所有在线且不在本场 players 的成员（含单机/观战）；发前估算待回应人数
      local cnt = 0
      for _, m in ipairs(members) do
        local inP = match and match.assignments and match.assignments[m.id]
        if m.id ~= selfPid and not inP then cnt = cnt + 1 end
      end
      if cnt == 0 then hint(reasonText(C.REJECT.NO_TARGET)) return false end
      targetName = scopeNameOf(scope)
    elseif scope == C.INVITE_TARGET.LAST_TEAM then
      local cnt = 0
      if frame and frame.lastTeamMask then
        for _, p in ipairs(C.pidList(frame.lastTeamMask)) do
          if p ~= selfPid and not (match and match.assignments and match.assignments[p]) then cnt = cnt + 1 end
        end
      end
      if cnt == 0 then hint(reasonText(C.REJECT.NO_TARGET)) return false end
      targetName = scopeNameOf(scope)
    elseif scope == C.INVITE_TARGET.SPECTATORS then
      if not match then hint(reasonText(C.REJECT.NO_MATCH)) return false end
      local cnt = 0
      for _, m in ipairs(members) do
        if m.activity == C.ACT.SPECTATE and m.id ~= selfPid then cnt = cnt + 1 end
      end
      if cnt == 0 then hint(reasonText(C.REJECT.NO_TARGET)) return false end
      targetName = scopeNameOf(scope)
    else
      hint(reasonText(C.REJECT.NO_TARGET))
      return false
    end
    if #invitesOut >= 3 then
      hint(copyOr('room.hint.inviteFull', '同时最多 3 条邀请，请先取消一条'))
      return false
    end
    local pendingCount = 1
    if scope == C.INVITE_TARGET.ALL then
      pendingCount = 0
      for _, m in ipairs(members) do
        local inP = match and match.assignments and match.assignments[m.id]
        if m.id ~= selfPid and not inP then pendingCount = pendingCount + 1 end
      end
    elseif scope == C.INVITE_TARGET.LAST_TEAM then
      pendingCount = 0
      if frame and frame.lastTeamMask then
        for _, p in ipairs(C.pidList(frame.lastTeamMask)) do
          if p ~= selfPid and not (match and match.assignments and match.assignments[p]) then
            pendingCount = pendingCount + 1
          end
        end
      end
    elseif scope == C.INVITE_TARGET.SPECTATORS then
      pendingCount = 0
      for _, m in ipairs(members) do
        if m.activity == C.ACT.SPECTATE and m.id ~= selfPid then pendingCount = pendingCount + 1 end
      end
    end
    local localId = nextLocalInviteId()
    if not localId then hint(reasonText(C.REJECT.NO_TARGET)) return false end
    local hadMatch = match ~= nil
    local mid = match and match.id or 0
    local nPlayers = match and #(match.players or {}) or 1
    if not hadMatch then
      -- 无对局：先发起合作组队（server 顺序处理 OPEN → INVITE(c=0)）
      inviteOpenAt = now
      if not joiningAt then
        if not S.send(KC.OPEN, 0) then return false end
        joiningAt, joiningAs = now, 'host'
        joiningText = copyOr('room.hint.opening', '正在发起对局…')
      end
      mid = 0
      nPlayers = 1
      targetName = targetName or scopeNameOf(scope)
    end
    -- id 即 server 的 inviteId（1..15），取消时直接 46 a=id b=3
    local entry = { localId = localId, id = localId, scope = scope, targetPid = pid,
      targetName = targetName, kind = kind, matchId = mid, nPlayers = nPlayers,
      pending = pendingCount, responded = {}, at = now, expiresAt = now + T.INVITE_TTL }
    invitesOut[#invitesOut + 1] = entry
    lastInviteLocalId = localId
    local ok = S.send(KC.INVITE, scope, (scope == C.INVITE_TARGET.ONE) and pid or 0,
      mid, kind, localId)
    if ok then
      hint(copyOr('room.notice.inviteSent', '邀请已发出'))
    else
      table.remove(invitesOut)
    end
    emitChange()
    return ok
  end

  function S.cancelInvite(id)
    id = tonumber(id) or 0
    local it, idx = findInviteOut(id)
    if not it then
      hint(reasonText(C.REJECT.INVITE_NOT_FOUND))
      return false
    end
    if it.id == nil then
      hint(copyOr('room.hint.inviteSending', '邀请正在发送，请稍后再取消'))
      return false
    end
    local serverId = it.id
    local mid = match and match.id or it.matchId or 0
    table.remove(invitesOut, idx)
    local ok = S.send(KC.INVITE_RESP, serverId, C.INVITE_RESP.CANCEL, mid)
    hint(copyOr('room.notice.inviteCancelled', '邀请已取消'))
    emitChange()
    return ok
  end

  function S.acceptInvite(id, later)
    if transition or joiningAt then return false end
    id = tonumber(id) or 0
    local it, idx = findInviteIn(id)
    if not it then
      hint(reasonText(C.REJECT.INVITE_NOT_FOUND))
      return false
    end
    local mid = it.matchId or (match and match.id or 0)
    local resp = later and C.INVITE_RESP.LATER or C.INVITE_RESP.NOW
    local ok = S.send(KC.INVITE_RESP, id, resp, mid)
    if not ok then return false end
    table.remove(invitesIn, idx)
    dismissed[id] = true
    if ok and solo then deferredMatch = later and mid or nil end
    if later then
      hint(copyOr('room.notice.inviteLater', '已预约本局结束后加入'))
      emitChange()
      return ok
    end
    joiningText = '正在加入 · 等待房间确认'
    joiningAt, joiningAs = nowFn(), 'play'
    roomOverride = nil
    if solo then
      solo = false
      soloEndPrompt = false
      if onLeaveSolo then pcall(onLeaveSolo, 'join') end
    end
    emitChange()
    return ok
  end

  function S.declineInvite(id)
    id = tonumber(id) or 0
    local it, idx = findInviteIn(id)
    if not it then
      hint(reasonText(C.REJECT.INVITE_NOT_FOUND))
      return false
    end
    table.remove(invitesIn, idx)
    dismissed[id] = true
    local mid = it.matchId or (match and match.id or 0)
    local ok = S.send(KC.INVITE_RESP, id, C.INVITE_RESP.DECLINE, mid)
    hint(copyOr('room.notice.inviteDeclined', '已拒绝邀请'))
    emitChange()
    return ok
  end

  function S.dismissInvite(id)
    id = tonumber(id) or 0
    if id > 0 then dismissed[id] = true end
    emitChange()
    return true
  end

  function S.inviteClose()
    local it = S.soloInvite()
    if it then dismissed[it.id] = true end
    emitChange()
    return true
  end

  function S.startSolo()
    if spec.blocksSolo or inMatchAsPlayer() or S.isSpectator() then
      hint(reasonText(C.REJECT.NOT_ALLOWED))
      return false
    end
    solo = true
    roomOverride = nil
    soloEndPrompt = false
    soloEndedFlag = false
    dismissed = {}
    S.send(KC.ACTIVITY, 1)
    emitChange()
    if onSoloStart then pcall(onSoloStart) end
    return true
  end

  local function doClose()
    if joiningAt then hint('正在同步入队信息，请稍候') return false end
    if solo then
      roomOverride = nil
      soloEndPrompt = false
      emitChange()
      if onReturnSolo then pcall(onReturnSolo) end
      return true
    end
    if inMatchAsPlayer() or S.isSpectator() then
      if transition then return false end
      local mid = match.id
      if not S.send(KC.LEAVE, mid) then return false end
      transition = { to='home', mid=mid, at=nowFn() }
      emitChange()
      return true
    end
    emitChange()
    if onExit then pcall(onExit, 'close') end
    return true
  end

  function S.closeRoom()
    return doClose()
  end

  function S.busy() return transition ~= nil or joiningAt ~= nil end
  function S.pendingText() return joiningAt and joiningText or nil end

  function S.explainLock()
    setNotice('locked', '你还在多人房间 · 请先点「退出房间 · 回主页」再玩单机', {ttl=5})
  end

  function S.switchToWatch()
    if transition or not inMatchAsPlayer() or match.stageNo ~= ST.VOTE
      or match.host == selfPid then return false end
    local mid = match.id
    if not S.send(KC.LEAVE, mid) then return false end
    transition = { to='watch', mid=mid, at=nowFn() }
    emitChange()
    return true
  end

  function S.minimize()
    if solo or not spec.onMinimize or (inMatchAsPlayer() and match.stageNo ~= ST.VOTE) then
      return false
    end
    hoverId, pressId, focusId = nil, nil, nil
    spec.onMinimize()
    return true
  end

  function S.openRoom(tab)
    if tab then
      local k, arg = (V and V.parseId or M.parseId)(tab)
      if k == 'tab' then
        if arg == 'spectate' and not match then hint(reasonText(C.REJECT.NO_MATCH)) return false end
        roomOverride = arg
        emitChange()
        return true
      end
    end
    roomOverride = tab or 'home'
    emitChange()
    return true
  end

  function S.goAuto()
    roomOverride = nil
    emitChange()
    return true
  end

  function S.soloJoin()
    soloEndPrompt = false
    roomOverride = nil
    if match and not inMatchAsPlayer() and not S.isSpectator() then
      if match.stageNo == ST.VOTE then return S.joinMatch() end
      return S.enterSpectate()
    end
    local it = S.soloInvite()
    if it then return S.acceptInvite(it.id, false) end
    -- 没有可加入的：回房间
    emitChange()
    return true
  end

  function S.soloStay()
    soloEndPrompt = false
    roomOverride = nil
    emitChange()
    if onExit then pcall(onExit, 'soloStay') end
    return true
  end

  -- ===== 点击入口 =====
  function S.setHover(id, on)
    if on then hoverId = id elseif hoverId == id then hoverId = nil end
    if not on and pressId == id then S.setPress(id, false) end
    emitChange()
  end
  function S.setPress(id, on)
    if on then pressId, S.rebound = id, nil
    elseif pressId == id then
      pressId, S.rebound = nil, {id=id, at=nowFn(), page=S.screenName()}
    end
    emitChange()
  end
  function S.hoverId() return hoverId end
  function S.pressId() return pressId end
  function S.focusId() return focusId end
  function S.setFocus(id) focusId = id emitChange() end

  function S.activate(hitId)
    if not live or hitId == nil then return false end
    if transition then return false end
    local parser = (V and V.parseId) or M.parseId
    local kind, arg = parser(hitId)
    if not kind then
      log('room act unknown id=' .. tostring(hitId))
      return false
    end
    log('room act id=' .. tostring(hitId))
    if kind == 'tab' then
      if arg == 'spectate' and not match then
        hint(reasonText(C.REJECT.NO_MATCH))
        return false
      end
      roomOverride = arg
      hoverId, pressId = nil, nil
      emitChange()
      return true
    end
    if kind == 'close' then return doClose() end
    if kind == 'minimize' then return S.minimize() end
    if kind == 'switchWatch' then return S.switchToWatch() end
    if kind == 'soloStart' then return S.startSolo() end
    if kind == 'memberInvite' then return S.inviteTarget(C.INVITE_TARGET.ONE, arg, 0) end
    if kind == 'inviteAll' then return S.inviteTarget(C.INVITE_TARGET.ALL, 0, 0) end
    if kind == 'inviteLast' then return S.inviteTarget(C.INVITE_TARGET.LAST_TEAM, 0, 1) end
    if kind == 'inviteSpec' then return S.inviteTarget(C.INVITE_TARGET.SPECTATORS, 0, 2) end
    if kind == 'open' then return S.openMatch(arg) end
    if kind == 'matchJoin' then return S.joinMatch() end
    if kind == 'matchSpectate' then return S.enterSpectate() end
    if kind == 'matchEnter' then
      roomOverride = nil
      emitChange()
      return true
    end
    if kind == 'spectateFocus' then
      local n = tonumber(arg) or 0
      local maxG = match and #(match.groups or {}) or 0
      if n < 0 then n = 0 elseif n > maxG then n = maxG end
      focus = n
      emitChange()
      return true
    end
    if kind == 'spectateNext' then
      if not match then hint(reasonText(C.REJECT.NO_MATCH)) return false end
      local mine = match.nextRound and match.nextRound.mine == true
      return S.setNextRound(not mine)
    end
    if kind == 'spectateEnter' then return S.enterSpectate() end
    if kind == 'spectateExit' then return S.exitSpectate() end
    if kind == 'pickMode' then return S.pick({ modeVote = arg }) end
    if kind == 'pickTeam' then return S.pick({ teamPref = arg }) end
    if kind == 'pickRole' then return S.pick({ rolePref = arg }) end
    if kind == 'pace' then return S.togglePace() end
    if kind == 'start' then return S.start() end
    if kind == 'leave' then return S.leaveMatch() end
    if kind == 'readyToggle' then return S.readyToggle() end
    if kind == 'voteRestart' then return S.voteRestart() end
    if kind == 'voteBack' then return S.voteBack() end
    if kind == 'voteCancel' then return S.voteCancel() end
    if kind == 'inviteAccept' then return S.acceptInvite(arg, false) end
    if kind == 'inviteLater' then return S.acceptInvite(arg, true) end
    if kind == 'inviteDecline' then return S.declineInvite(arg) end
    if kind == 'inviteCancel' then return S.cancelInvite(arg) end
    if kind == 'inviteClose' then return S.inviteClose() end
    if kind == 'soloJoin' then return S.soloJoin() end
    if kind == 'soloStay' then return S.soloStay() end
    log('room act unhandled kind=' .. tostring(kind))
    return false
  end

  -- ===== 键盘/手柄 =====
  function S.nodes(opts)
    if not live then return {}, {} end
    opts = opts or {}
    local o = {}
    for k, v in pairs(opts) do o[k] = v end
    o.canvas = o.canvas or canvas
    o.device = o.device or device
    if not o.onHover then o.onHover = function(id, on) S.setHover(id, on) end end
    if not o.onPress then o.onPress = function(id, on) S.setPress(id, on) end end
    if not o.onActivate then o.onActivate = function(id) S.activate(id) end end
    if o.hover == nil then o.hover = hoverId end
    if o.press == nil then o.press = pressId end
    local screen = S.screenName()
    if S.rebound then
      local age = nowFn() - S.rebound.at
      if age >= 0 and age < 0.32 and screen == S.rebound.page then
        o.rebound, o.reboundAge = S.rebound.id, age
      else S.rebound = nil end
    end
    if screen == 'none' then
      local inv = S.soloInvite()
      if solo and inv then
        local nodes, hits = V.soloNotice(S.soloNoticeModel(), o)
        lastHits = hits
        return nodes, hits
      end
      return {}, {}
    end
    if screen == 'run' then return {}, {} end
    if o.focus == nil then o.focus = focusId end
    local model = S.model()
    if S.pendingText() then
      model.notice = {text = S.pendingText(), kind = 'joining'}
    elseif o.message and not model.notice and not model.leaving then
      model.notice = {text = o.message, kind = 'hint'}
    end
    local nodes, hits = V.screen(model, o)
    lastHits = hits
    return nodes, hits
  end

  local function hitsNow()
    local _, hits = S.nodes({})
    return hits or {}
  end

  local function pickDir(dx, dy)
    local hits = hitsNow()
    local en = {}
    for _, h in ipairs(hits) do if h.enabled then en[#en + 1] = h end end
    if #en == 0 then return false end
    local curIdx
    for i, h in ipairs(en) do if h.id == focusId then curIdx = i break end end
    if not curIdx then
      -- 初次导航优先落在一个「动作按钮」上（跳过底部页签/关闭，避免 confirm 又切回页签）
      local pick
      for _, h in ipairs(en) do
        if not tostring(h.id):match('^room%.tab%.') and h.id ~= 'room.close'
          and h.id ~= 'room.minimize' then pick = h break end
      end
      focusId = (pick or en[1]).id
      emitChange()
      return true
    end
    local cur = en[curIdx]
    local best, bestHit
    for i, h in ipairs(en) do
      if i ~= curIdx then
        local ddx, ddy = h.x - cur.x, h.y - cur.y
        local ok = (dx > 0 and ddx > 6) or (dx < 0 and ddx < -6)
          or (dy > 0 and ddy > 6) or (dy < 0 and ddy < -6)
        if ok then
          local main = (dx ~= 0) and math.abs(ddx) or math.abs(ddy)
          local cross = (dx ~= 0) and math.abs(ddy) or math.abs(ddx)
          local score = main + cross * 3
          if not best or score < best then best = score bestHit = h end
        end
      end
    end
    if bestHit then
      focusId = bestHit.id
      emitChange()
      return true
    end
    return false
  end

  function S.onAction(action, keyName, phase)
    if not live then return false end
    if transition then return true end
    if phase == 'up' then return true end
    local screen = S.screenName()
    if screen == 'none' then
      -- 单机小通知不抢玩法键；back 仅关闭通知
      if action == 'back' and S.soloInvite() then
        S.inviteClose()
        return true
      end
      return false
    end
    if screen == 'run' then return false end
    if action == 'left' then return pickDir(-1, 0) end
    if action == 'right' then return pickDir(1, 0) end
    if action == 'up' then return pickDir(0, 1) end
    if action == 'down' then return pickDir(0, -1) end
    if action == 'back' then
      if roomOverride ~= nil then
        roomOverride = nil
        hoverId, pressId = nil, nil
        emitChange()
        return true
      end
      local auto = autoScreen()
      if screen == 'home' and auto ~= 'home' then
        emitChange()
        return true
      end
      if spec.onMinimize and not solo then return S.minimize() end
      return doClose()
    end
    if action == 'confirm' then
      if focusId then
        local hits = hitsNow()
        for _, h in ipairs(hits) do
          if h.id == focusId and h.enabled then
            return S.activate(focusId)
          end
        end
      end
      if screen == 'home' then
        if match then
          if inMatchAsPlayer() or S.isSpectator() then
            roomOverride = nil emitChange() return true
          end
          return S.joinMatch()
        end
        return S.openMatch(0)
      elseif screen == 'team' then
        return S.start()
      elseif screen == 'ready' then
        return S.readyToggle()
      elseif screen == 'settle' then
        return S.voteRestart()
      elseif screen == 'spectate' then
        if S.isSpectator() then
          local mine = match and match.nextRound and match.nextRound.mine == true
          return S.setNextRound(not mine)
        end
        return S.enterSpectate()
      end
      return false
    end
    if action == 'mode1' then return S.openMatch(0) end
    if action == 'mode2' then return S.openMatch(1) end
    return false
  end

  function S.setCanvas(w, h) if w and h then canvas = { W = w, H = h } end end
  function S.setDevice(d) device = (d == 'mobile') and 'mobile' or 'pc' end
  function S.setView(v) V = v end

  function S.stats()
    return { accepts = stats.accepts, rejects = stats.rejects, acks = stats.acks,
      resyncs = stats.resyncs, inviters = stats.inviters, sent = stats.sent,
      notices = stats.notices, packets = stats.packets,
      version = curVersion, self = selfPid, screen = S.screenName(), live = live,
      seq = seq, invitesIn = #invitesIn, invitesOut = #invitesOut }
  end

  function S.sigKey()
    local parts = { tostring(S.screenName()), tostring(solo), tostring(selfPid),
      tostring(curVersion), tostring(notice and notice.code or ''),
      tostring(notice and notice.text or ''), tostring(roomOverride), tostring(soloEndPrompt),
      tostring(focus), tostring(readyPending and readyPending.value or ''),
      tostring(myPick.modeVote) .. tostring(myPick.teamPref) .. tostring(myPick.rolePref),
      tostring(hoverId), tostring(pressId), tostring(focusId),
      tostring(S.left()), tostring(match and match.matchSeconds) }
    if frame then
      parts[#parts + 1] = table.concat({ tostring(frame.matchId), tostring(frame.round),
        tostring(frame.stage), tostring(frame.mode), tostring(frame.host),
        tostring(frame.readyMask), tostring(frame.restartMask), tostring(frame.backMask),
        tostring(frame.nextRoundMask), tostring(frame.coopVotes), tostring(frame.pvpVotes),
        tostring(frame.pendingJoinMask or 0) }, ',')
      parts[#parts + 1] = table.concat(frame.players or {}, ',')
    end
    for _, m in ipairs(members) do parts[#parts + 1] = tostring(m.id) .. ':' .. tostring(m.activity) end
    for _, it in ipairs(invitesIn) do
      parts[#parts + 1] = 'i' .. tostring(it.id) .. ':' .. tostring(it.from) .. ':' .. tostring(it.expiresAt)
    end
    for _, it in ipairs(invitesOut) do
      parts[#parts + 1] = 'o' .. tostring(it.id) .. ':' .. tostring(it.scope) .. ':' .. tostring(it.expiresAt)
    end
    local nk = {}
    for pid, nm in pairs(names) do nk[#nk + 1] = tostring(pid) .. '=' .. nm end
    table.sort(nk)
    parts[#parts + 1] = table.concat(nk, ';')
    return table.concat(parts, '|')
  end

  function S.reset()
    requests = {}
    live = false
    seq = 0
    selfPid = 0
    lastName = nil
    names = {}
    frame = nil
    match = nil
    members = {}
    memberById = {}
    partsByVer = {}
    partOrder = {}
    curVersion = -1
    lastAckVersion = -1
    clearJoin()
    transition, deferredMatch = nil, nil
    lastFrameAt = nil
    lastResyncAt = -100
    lastHelloAt = -100
    nameReqAt = {}
    recvAt = 0
    leftVal = 0
    leftAt = 0
    playCache = nil
    pendingTimeout = nil
    invitesIn = {}
    invitesOut = {}
    inviteSeq = 0
    inviteLocalSeq = 0
    inviteOpenAt = nil
    lastInviteLocalId = nil
    pendingTimeoutReason = nil
    matchResult = nil
    dismissed = {}
    notice = nil
    timeoutInfo = nil
    focus = 0
    myPick = { modeVote = 2, teamPref = 0, rolePref = 0 }
    readyPending = nil
    solo = false
    roomOverride = nil
    soloEndPrompt = false
    soloEndedFlag = false
    hoverId, pressId, focusId = nil, nil, nil
    pendingHello = false
    lastHits = nil
    changed = false
    stats = { accepts = 0, rejects = 0, acks = 0, resyncs = 0, inviters = 0,
      sent = 0, hints = 0, notices = 0, packets = 0 }
  end

  S._peek = function()
    return { frame = frame, match = match, members = members,
      invitesIn = invitesIn, invitesOut = invitesOut, notice = notice,
      timeoutInfo = timeoutInfo, solo = solo, roomOverride = roomOverride }
  end

  return S
end

return M
