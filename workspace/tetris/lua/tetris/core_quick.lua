-- The UI expresses intent; 60..63 remain authoritative for participation and the match.
-- No buttons for OPEN/JOIN/START/READY, no simulated local transition to RUN.
local M={}
local TAG=15108
local FACE=15110
local function key(m) return m and m.id*32+m.round end
-- Graph 1073741825 ends the level for the whole room. Even people practising
-- locally are affected. One sender, never a match END/LEAVE or an automatic exit.
local END_TAG=0x40000000
function M.settlement(env,room,now,pid)
  local S={}
  local base,members,count,leader,armed,early,selfId
  local votes={}
  local serial,flash,failed,retry=0,0,0,0
  local pending,submission
  local function sync()
    local f=room.frame()
    if f==base and members and selfId==pid() then return end
    base,selfId=f,pid()
    local mask,first,n=0,17,0
    local function include(id)
      if not id or id<1 or id>16 or id%1~=0 then return end
      local bit=1<<(id-1)
      if mask&bit~=0 then return end
      mask,first,n=mask|bit,math.min(first,id),n+1
    end
    for _,v in ipairs(f and f.members or {}) do include(v.id) end
    -- 服务端结算作用于整房。快照缺席、人数不符或本人还没到座时不能推断成单人。
    if not f or not f.members or n~=(f.nMembers or #f.members) or type(selfId)~='number'
        or selfId%1~=0 or selfId<1 or selfId>16
        or mask&(1<<(selfId-1))==0 then
      members,leader,count,armed,S.unanimous=0,nil,0,nil,nil
      votes={}
      return
    end
    if not members or members==0 then flash=0 end
    local stamp=END_TAG | mask | ((f and f.matchId or 0)<<16)
      | ((f and f.round or 0)<<21) | ((f and f.stage or 0)<<26)
    if stamp~=members then
      members,leader,count=stamp,first,n
      votes={}
      armed,S.unanimous=nil,nil
    end
  end
  local function has(id)
    return type(id)=='number' and id>=1 and id<=16 and id%1==0 and members&(1<<(id-1))~=0
  end
  local function publish(yes)
    serial=serial+1
    local rev=(serial<<1)|(yes and 1 or 0)
    votes[pid()]={value=rev,expires=yes and now()+30 or 0,again=now()+1.5,retries=2}
    room.send(54,members,rev)
  end
  function S.packet(p)
    if p.kind~=70 or type(p.b)~='number' or p.b<END_TAG or p.b>=END_TAG+(1<<29) then return false end
    sync()
    local id,v=p.from,p.c
    if p.b~=members or id==pid() or id~=p.a or not has(id)
      or type(v)~='number' or v%1~=0 or v<2 or v>=END_TAG then return true end
    local prior=votes[id]
    if not prior or prior.value<v then
      votes[id]={value=v,expires=v&1==1 and now()+30 or 0}
      S.unanimous=nil
    end
    return true
  end
  -- 发出信号只代表本机交给网络。服务端提前拒绝或信号丢失时没有回执。
  -- 到时只撤回本人旧同意，须重新确认才可再发，绝不自动结束整房。
  local function waiting(t)
    if not pending then return false end
    if t<pending then return true end
    if members==submission and count>1 and has(pid()) then publish(false) end
    pending,submission,S.unanimous=nil,nil,nil
    retry=t+3
    return false
  end
  local function finish()
    if pending then return end
    if env.finishStage()==true then
      pending,submission=now()+5,members
    else
      failed=now()+3
      if count>1 then publish(false) end
    end
  end
  function S.tap(page)
    sync()
    local t=now()
    if waiting(t) then return end
    if env.settleLeft()>0 then early=t+2.5;return end
    if not has(pid()) then flash=t+2;return end
    retry,failed=0,0
    local v=votes[pid()]
    if v and v.expires>t then publish(false);return end
    if armed and armed.page==page and t<armed.expires then
      armed=nil
      if count==1 then finish() else publish(true) end
    else
      armed={page=page,expires=t+3}
    end
  end
  function S.tick(page)
    sync()
    local t=now()
    if waiting(t) then return '已提交结算' end
    if armed and (armed.page~=page or armed.expires<=t) then armed=nil end
    local mine=votes[pid()]
    if mine and mine.again and t>=mine.again and (t<mine.expires or mine.retries>0) then
      room.send(54,members,mine.value)
      mine.again,mine.retries=t+2,mine.retries-1
    end
    local n=0
    for _,v in pairs(votes) do if v.expires>t then n=n+1 end end
    if n==count and n>1 and pid()==leader and env.settleLeft()<=0 then
      S.unanimous=S.unanimous or t+.8
      if t>=S.unanimous then finish() end
      if pending then return '已提交结算' end
    else S.unanimous=nil end
    if failed>t then return '结算失败' end
    if flash>t then return '同步座位中' end
    local left=math.ceil(env.settleLeft())
    if left>0 then
      if early and early>t then return '还需 '..left..' 秒' end
      return '结算未开放'
    end
    if armed then return count==1 and '确认结算' or '同意全房结算' end
    if retry>t then return '结算可重试' end
    if n>0 then
      return (mine and mine.expires>t and '撤回 ' or '结算 ')..n..'/'..count
    end
    return '结算'
  end
  return S
end

function M.new(env,room,now,pid)
  local Q={page='home',faces={},seed=1,seen={},count=0,soloGoal=1,goal=1,aiUnlocked=false}
  local cfg=env.config
  if env.settleLeft and env.finishStage then Q.settle=M.settlement(env,room,now,pid) end
  local puzzle=env.load('core_opening')
  local lastRoster,leader,nextSeed
  local pinned,expires,published,nextFace,tryFace={},{},0,0,0
  local function identities(f)
    local ids,members={},f and f.members or {}
    local me,here=pid(),{}
    for _,v in ipairs(members) do ids[#ids+1]=v.id;here[v.id]=true end
    table.sort(ids)
    local hash=table.concat(ids,',')
    if hash~=lastRoster then
      if not leader and #ids>=2 and ids[1]==pid() then
        Q.seed=1+math.floor((now()*1009+(f.version or 0)*29)%65534)
      end
      leader=#ids>=2 and ids[1] or nil
      lastRoster,nextSeed,nextFace,tryFace=hash,0,0,0
      for id in pairs(pinned) do if not here[id] then pinned[id],expires[id]=nil,nil end end
      if #ids<2 then published=0 end
    end
    if leader and leader==pid() and now()>=nextSeed then
      room.send(54,TAG,Q.seed)
      nextSeed=now()+8
    end
    -- The pin is cosmetic. Keep the random seed for everybody else, even
    -- when multiple members prefer the same face. Reannounce to late joins.
    local mine=Q.wallpaper and Q.wallpaper.face() or 0
    if me and me>0 then pinned[me]=mine>0 and mine or nil end
    local t=now()
    if leader and here[me] and t>=tryFace and (mine~=published or mine>0 and t>=nextFace) then
      if room.send(54,FACE,mine)~=false then published,nextFace=mine,t+8
      else tryFace=t+1 end
    end
    local signature=hash..'/'..Q.seed..'/'..mine
    for _,id in ipairs(ids) do
      if id~=me and expires[id] and t>=expires[id] then pinned[id],expires[id]=nil,nil end
      if pinned[id] then signature=signature..'/'..id..'='..pinned[id] end
    end
    if Q.signature~=signature then
      Q.signature,Q.faces=signature,{}
      local taken={}
      for id,face in pairs(pinned) do taken[face],Q.faces[id]=true,face end
      for _,id in ipairs(ids) do
        if not pinned[id] then
          local face=((id-1)*(Q.seed%4*2+1)+(Q.seed//4))%8+1
          for k=1,8 do if not taken[face] then break end face=face%8+1 end
          taken[face],Q.faces[id]=true,face
        end
      end
    end
  end
  -- 54 → 70 has two payload words. A separate tag keeps cheers out of
  -- the avatar seed, pace negotiation, emotes and private tactical channel.
  local cheer=cfg.QUICK.cheer
  local lastFrom={}
  local function cheerWord(m,group) return key(m)*8+group end
  local function includes(list,no)
    for _,v in ipairs(list or {}) do if v==no then return true end end
    return false
  end
  function Q.focusGroup(id)
    local m=room.match()
    if not m or m.stage~='RUN' or not room.isSpectator() or not m.groups[id] then return end
    Q.focus=id
  end
  function Q.cheer()
    local m=room.match()
    if not m or m.stage~='RUN' or key(m)~=Q.watchRound or not room.isSpectator()
      or not Q.focus or not m.groups[Q.focus] or now()<(Q.sentUntil or 0) then return false end
    if not room.send(54,cheer.tag,cheerWord(m,Q.focus)) then return false end
    Q.sentUntil=now()+cheer.gap
    return true
  end
  local function cheerTick(m)
    local round=m and m.stage=='RUN' and key(m) or nil
    if Q.watchRound~=round then
      Q.watchRound,Q.focus,Q.sentUntil,Q.cheers,Q.encourage=round,nil,nil,nil,nil
      lastFrom={}
    end
    Q.cheerWait=math.max(0,math.ceil((Q.sentUntil or 0)-now()))
    local active=Q.cheers
    if not active then return end
    local n,from,latest=0,nil,0
    for id,untilTime in pairs(active) do
      if now()>=untilTime then active[id]=nil
      else n=n+1 from=id latest=math.max(latest,untilTime) end
    end
    if n==0 then Q.encourage,Q.cheers=nil,nil return end
    Q.encourage={label=n==1 and Q.name(from)..'为你加油' or n..' 人为你加油',left=latest-now()}
  end
  function Q.packet(p)
    if Q.settle and Q.settle.packet(p) then return true end
    if p.kind==70 and p.b==FACE then
      local f=room.frame()
      if p.from~=pid() and p.from==p.a and type(p.c)=='number' and p.c%1==0 and p.c>=0 and p.c<=4 then
        for _,v in ipairs(f and f.members or {}) do
          if v.id==p.from then
            pinned[v.id]=p.c>0 and p.c or nil
            expires[v.id]=p.c>0 and now()+25 or nil
            break
          end
        end
      end
      return true
    end
    if p.kind==70 and p.b==cheer.tag then
      local m=room.match()
      local own=m and m.assignments and m.assignments[pid()]
      if m and m.stage=='RUN' and m.isPlayer and own and p.a==p.from
          and includes(m.spectators,p.from) and p.c==cheerWord(m,own.group)
          and now()>=(lastFrom[p.from] or 0) then
        cheerTick(m)
        Q.cheers=Q.cheers or {}
        Q.cheers[p.from]=now()+cheer.life
        lastFrom[p.from]=now()+cheer.gap
      end
      return true
    end
    if p.kind==70 and p.b==TAG then
      if p.from==leader and p.a==leader and p.c and p.c>=1 and p.c<=65535 then Q.seed=p.c end
      return true
    end
    if p.kind==69 and p.b==puzzle.TAG then
      if Q.piece then Q.piece.receive(p) end
      return true
    end
  end
  local function shortName(no)
    local name=room.nameOf(no)
    if not name or name=='' then return 'P'..no end
    local short=name:match('^([%z\1-\127\194-\244][\128-\191]*[%z\1-\127\194-\244][\128-\191]*[%z\1-\127\194-\244][\128-\191]*)')
    return short or name
  end
  function Q.name(no)
    if no==pid() and not Q.spectator then return '我' end
    local nick=shortName(no)
    for _,v in ipairs(Q.members or {}) do
      if v.id~=no and shortName(v.id)==nick then
        local first=nick:match('^[%z\1-\127\194-\244][\128-\191]*')
        return (first or '')..no
      end
    end
    return nick
  end
  local function reset()
    Q.choice,Q.id,Q.deadline,Q.last,Q.stable,Q.piece,Q.round=nil,nil,nil,nil,nil,nil,nil
    Q.sent,Q.pending,Q.readyAt,Q.waiting=nil,nil,nil,nil
    Q.myRule,Q.pendingRule,Q.ruleKey,Q.deathmatch,Q.goal=nil,nil,'',false,1
    if Q.panel=='rules' then Q.panel=nil end
  end
  -- An intent can arrive before the first player has opened a match.
  local function submitRule()
    if Q.pendingRule and room.match() and room.voteRule(Q.myRule or 0,Q.panel=='rules') then
      Q.pendingRule=nil
    end
  end
  function Q.rules(editing,option)
    if Q.page~='vote' then return end
    if editing then
      Q.panel,Q.panelIndex='rules',Q.myRule or Q.goal+(Q.deathmatch and 5 or 0)
    else
      if option then
        if option<1 or option>10 or option%1~=0 then return end
        Q.myRule=option
      end
      Q.panel=nil
    end
    Q.pressed,Q.hover,Q.stable=nil,nil,nil
    Q.pendingRule=true
    submitRule()
  end
  function Q.pickGoal()
    if Q.page=='more' then Q.soloGoal=Q.soloGoal%5+1 end
  end
  function Q.select(v)
    if Q.page~='vote' or v==Q.choice then return end
    Q.choice,Q.sent,Q.last,Q.stable=v,nil,nil,nil
  end
  function Q.exit(again)
    local m=room.match()
    if m and (m.isPlayer or room.isSpectator()) then
      if m.stage=='SETTLE' and again and m.isPlayer then room.voteBack()
      else room.send(44,m.id) end
      Q.depart,Q.retry=key(m),now()+2
    end
    reset()
    Q.next=nil
    Q.optOut=not again
    Q.page=again and 'vote' or 'home'
  end
  function Q.returnRoom()
    Q.optOut=false
    Q.page='vote'
  end
  function Q.opening(m)
    local me=m and m.me or {}
    local role=me.role or 'solo'
    Q.piece=puzzle.new{match=m and m.id,round=m and m.round,mate=me.mate,self=pid(),role=role,
      board=env.load('core_board'),colors=cfg.QUICK.colors,send=room.send,sound=env.sound,
      combat=env.load('core_element'),ice=cfg.SHAPES.I.color,fire=cfg.SHAPES.Z.color,
      success=function()
        Q.seen[m and ('online'..role) or role]=true
        if env.sound then env.sound('drop') end
      end}
  end
  function Q.recordCasual(count)
    if Q.mode=='casual' and (count or 0)>0 and not Q.aiUnlocked then
      Q.aiUnlocked,Q.lockHint=true,nil
      return true
    end
  end
  function Q.localGame(mode)
    if mode=='deathmatch' and not Q.aiUnlocked then
      Q.lockHint=now()+2
      return false
    end
    Q.mode=mode
    if not Q.seen.solo then Q.opening() end
    Q.page='single'
  end
  -- Stage requests are idempotent. A simultaneous OPEN may lose; retry JOIN on the
  -- winning snapshot. Do not keep resetting the ballot deadline when people join.
  function Q.update(dt,m,watch,localBusy)
    local f=room.frame()
    identities(f)
    Q.self,Q.members,Q.count=pid(),{},0
    for _,v in ipairs(f and f.members or {}) do
      if v.activity~=1 then Q.members[#Q.members+1]=v end
    end
    Q.count=#Q.members
    Q.m,Q.spectator=m,watch
    cheerTick(m)
    if Q.depart and key(m)~=Q.depart then Q.depart=nil end
    if localBusy then return end
    if Q.depart then
      if not (m.isPlayer or watch) then Q.depart=nil
      elseif Q.retry and now()>=Q.retry then
        -- Leaving a finished match must never remove a seat in a newer round.
        room.send(44,m.id)
        Q.retry=now()+2
      end
      if Q.depart then return Q.optOut and 'home' or 'waiting' end
    end
    Q.retry=nil
    if not m and Q.count<2 then
      if Q.id or Q.deadline then reset() end
      Q.optOut=false
      return Q.page=='more' and 'more' or 'home'
    end
    if Q.optOut and not (m and (m.isPlayer or watch)) then
      return Q.page=='more' and 'more' or 'home'
    end
    if not m and Q.id then reset() end
    if m and m.stage~='VOTE' then
      Q.id=key(m)
      if not m.isPlayer and not watch then
        if m.stage=='SETTLE' then return 'waiting' end
        if now()>=(Q.last or 0) then room.send(43,m.id,1) Q.last=now()+1.4 end
        return 'waiting'
      end
      if m.stage=='SETTLE' then
        if watch and Q.next then Q.next=nil Q.exit(true) return 'waiting' end
        return 'result'
      end
      if m.stage=='RUN' then Q.piece=nil return 'arena' end
      if watch then return 'waiting' end
      if Q.round~=key(m) or Q.mate~=m.me.mate then
        Q.round,Q.mate,Q.readyAt=key(m),m.me.mate,nil
        Q.opening(m)
      end
      -- Both partners enter together. Local completion history must never strand a new mate.
      if Q.piece.tick(dt) or (not Q.piece.paired and Q.seen['online'..Q.piece.role] and not Q.piece.cleared)
          or (m.left or 60)<=1 then
        if not m.ready[pid()] and now()>=(Q.readyAt or 0) then
          room.send(48,m.id,1,m.round)
          Q.readyAt=now()+1.6
        end
        return 'joining'
      end
      return 'multi'
    end
    if m and Q.id and Q.id~=key(m) then reset() end
    -- An acknowledged transition can advance immediately. Only retries wait.
    local state=m and (m.isPlayer and 'player' or watch and 'watch' or 'join') or 'idle'
    if state~=Q.ack then Q.ack,Q.last,Q.sent=state,nil,nil end
    if m then
      Q.id=key(m)
      submitRule()
      local mine=m.ballots and m.ballots[pid()]
      if mine and not Q.pendingRule then Q.myRule=mine.option>0 and mine.option or nil end
      Q.deathmatch,Q.goal=m.matchSeconds==0,m.goal or 1
      Q.ruleKey=m.ruleKey or ''
    else
      local option=Q.myRule or 1
      Q.deathmatch,Q.goal=option>5,(option-1)%5+1
      Q.ruleKey=''
    end
    Q.deadline=Q.deadline or now()+30
    Q.left=math.max(0,math.ceil(Q.deadline-now()))
    local n=m and #m.players or 0
    if Q.choice==nil and Q.left==0 then Q.choice=2 end
    if Q.choice and Q.choice<2 and n>=8 and not m.isPlayer then Q.choice=2 end
    if Q.choice~=nil and now()>=(Q.last or 0) then
      Q.last=now()+1.3
      if not m then
        if Q.choice<2 then room.send(42,Q.choice) end
      elseif Q.choice==2 then
        if m.isPlayer then room.send(44,m.id)
        elseif not watch then room.send(43,m.id,1) end
      elseif not m.isPlayer then
        room.send(43,m.id,0)
        Q.sent=nil
      elseif (Q.sent or 0)<2 then
        if room.send(47,m.id,Q.choice,0,0,m.round) then Q.sent=(Q.sent or 0)+1 end
      end
    end
    Q.waiting=Q.left==0 and n<2
    if m and m.host==pid() and m.isPlayer and n>=2 and Q.choice and Q.choice<2 then
      local a,b=m.votes.coop,m.votes.pvp
      local quorum=n+#m.spectators>=math.min(Q.count,8) or Q.left==0
      local sig=a..'/'..b..'/'..n..'/'..Q.count..'/'..Q.choice..'/'..tostring(m.matchSeconds)..'/'..Q.goal..'/'..Q.ruleKey
      local reading=Q.left>0 and (m.ruleWait or 0)>now()
      if reading or a+b<n or not quorum or m.mode~=(b>a and 1 or 0) then Q.stable=nil
      elseif Q.stable~=sig then Q.stable,Q.since=sig,now()
      elseif now()-Q.since>=1.15 then
        room.start()
        Q.since=now()+.6
      end
    end
    return 'vote'
  end
  return Q
end
return M
