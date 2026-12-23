-- Adapter for scr_session. Reuses the authoritative room and arena plus the single
-- player simulation in main. UI choices enqueue transitions; never clear inside a hit.
local M={}

-- 对局仍逐帧推进。只在单机画面完全相同时跳过出图，棋盘会原地修改，不能比较引用。
-- 满充光点、消行、落地与技能演出都需要连续帧。
local function soloStamp(q,o)
  local a=q.arena
  if q.hpMoving then return nil end
  if q.unlockUntil or (a.combat and (#a.combat.fx>0 or #a.combat.seeds>0 or a.combat.stop>0 or q.reactionHint)) or q.bloom or (q.energy and q.energy.age) or (a.effects and next(a.effects)) then return nil end
  local g=a.myGroup
  if (g.charge or 0)>=(g.chargeMax or 40) and (g.cd or 0)<=0 then return nil end
  local parts={'solo',o.W,o.H,o.mobile and 1 or 0,o.pad and 1 or 0,
    q.pressed or '',q.hover or '',q.settleText or '',q.confirmLeave and 1 or 0,g.charge or 0,
    math.ceil((g.cd or 0)*10),g.chargeMax or 40,g.holdName or '',g.hold2Name or '',g.hold2Aura or 0,g.nextName or '',g.holdAura or 0,g.nextAura or 0}
  if a.combat then
    if a.clock then parts[#parts+1]=math.ceil(a.clock.left) end
    for _,b in ipairs(a.combat.boards) do
      parts[#parts+1]=b.hp
      parts[#parts+1]=b.rev
      parts[#parts+1]=math.ceil(b.chill or 0)
      parts[#parts+1]=math.ceil(b.ward or 0)
      if a.combat.goal==3 then parts[#parts+1]=math.floor((b.control or 0)*10+.5) end
      for _,m in ipairs(b.marks) do parts[#parts+1]=math.floor(m.left*2) end
    end
  end
  for i,bd in ipairs(a.boards) do
    parts[#parts+1]=a.teams[i].score
    for _,row in ipairs(bd.cells) do parts[#parts+1]=table.concat(row,',') end
    local group=a.groups[i]
    if group.piece then
      parts[#parts+1]=group.piece.color
      parts[#parts+1]=group.piece.aura or 0
      for j,c in ipairs(group.piece.cells) do
        parts[#parts+1]=c.col
        parts[#parts+1]=c.row
        parts[#parts+1]=group.ghost.cells[j].row
      end
    end
  end
  return table.concat(parts,'/')
end

-- dt 是客户端收到的更新间隔，不能当作 GPU 帧耗时。每五秒汇总一次，不逐帧打印。
local function sample(frames,dt,mode,held,skipped,log)
  if not log or frames.mode~=mode then
    frames.mode,frames.elapsed,frames.slow,frames.held,frames.skips,frames.ms=mode,0,0,0,0,{}
    return
  end
  local ms=frames.ms
  ms[#ms+1]=dt*1000
  frames.elapsed=frames.elapsed+dt
  if dt>.05 then frames.slow=frames.slow+1 end
  if held then frames.held=frames.held+1 end
  if skipped then frames.skips=frames.skips+1 end
  if frames.elapsed>=5 then
    table.sort(ms)
    log(string.format('play-dt %s n=%d p50=%.1f p95=%.1f max=%.1f over50=%d side=%d skip=%d',
      mode,#ms,ms[math.ceil(#ms*.5)],ms[math.ceil(#ms*.95)],ms[#ms],frames.slow,frames.held,frames.skips))
    frames.elapsed,frames.slow,frames.held,frames.skips,frames.ms=0,0,0,0,{}
  end
end

function M.new(env,room,view,social,court,now,pid,arenaSpec,onEnd)
  local frames={}
  local q=env.load('core_quick').new(env,room,now,pid)
  local book=env.load('core_discovery').new(env.load('core_element'),now)
  local wallpaper=env.load('core_wallpaper')
  local walls=wallpaper.new(book)
  local affinity=env.load('core_affinity').new(walls,env.load('core_element'),env.log)
  q.wallpaper=walls
  local music=env.load('core_music')
  q.music=music.new(env.load('music_catalog'),room.send,pid,now,env.log,true)
  q.lessons,q.unread=book.pages,book.unread
  local function catalog(page,focus)
    q.helpItems,q.helpList=book.list(),true
    local n=#q.helpItems
    q.helpPage=((page or 1)-1)%math.ceil(n/6)+1
    q.helpFocus=math.min(n,focus or (q.helpPage-1)*6+1)
    q.panelIndex=1
  end
  local function detail(i)
    if not i or i<1 or i>#q.lessons+3 then return end
    q.panelIndex,q.helpList=i,false
    book.read(i)
    q.unread=book.unread
    -- Only player actions reach detail. Restoring read flags and opening the list do not qualify.
    if env.onReadHelp then env.onReadHelp() end
  end
  local render=env.load('view_quick').new(env)
  local elementView=env.load('view_element')
  local companions=env.load('view_companions').new(env)
  local controls={left=true,right=true,soft=true,hard=true,rot=true,hold=true,hold2=true,skill=true}
  local held={left=true,right=true,soft=true}
  local bloom=env.load('view_quick_bloom')
  local audio=env.audio or env.load('audio')
  local skillCues=audio.skillCues(env.sound)
  local reactionCues=audio.reactionCues(env.load('core_element'),env.sfx)
  local pulses=env.pulses
  local duel
  local function play(k,down)
    if duel then return duel.press(k,down) end
    return env.play(k,down)
  end
  local function localModel(dt)
    -- Freeze both boards, including the local deathmatch host. Even a zero
    -- delta can drain queued effects. The room and stage clocks still run.
    if q.panel and q.page=='soloPlay' and q.arena then return q.arena end
    if not duel then
      local model=env.localModel(dt)
      if q.recordCasual(model.placed) then
        q.unlockUntil=now()+2.4
        if env.log then env.log('quick unlock abyss after casual lock') end
      end
      return model
    end
    local model,result=duel.model(dt)
    if result then q.localEnd=result end
    return model
  end
  local function draw(page,nodes)
    view.draw(page,nodes,true)
    if nodes.background and nodes.background.frame and view.animate then
      view.animate(now(),env.config.QUICK.actors.fps,q.stillActors)
    end
    -- A rejected creation is not a fully painted static page. Retry on the next update.
    if (env.render and env.render.stats and env.render.stats().incomplete) or
      (nodes.demo and env.demoRender and env.demoRender.stats and env.demoRender.stats().incomplete) then q.stamp=nil end
    if pulses then pulses.show(page,nodes.motion) end
  end
  local function pageStep(delta)
    if q.panel=='help' and q.helpList then catalog(q.helpPage+delta);return end
    local size=q.panel=='rules' and 10 or q.panel=='help' and 3+#q.lessons or #env.config.QUICK.skillRoles
    q.panelIndex=(q.panelIndex-1+delta)%size+1
    if q.panel=='help' then detail(q.panelIndex) end
    if q.panel=='roster' then q.music.theme(env.config.QUICK.skillRoles[q.panelIndex]) end
    q.profileDetails=false
  end
  local practiceHold
  local function openPanel(k,roleIndex)
    if q.panel=='pause' then q.fromPause=true end
    q.panel,q.panelIndex,q.profileDetails=k,1,false
    if k=='help' then catalog() end
    if k=='music' then q.music.open(q) end
    if k=='roster' then
      q.panelIndex=roleIndex or 1
      q.music.theme(env.config.QUICK.skillRoles[q.panelIndex])
    end
    if k=='wallpaper' then
      for i,e in ipairs(walls.entries) do if e.id==walls.selected then q.panelIndex=i end end
    end
    q.pressed,q.hover,q.confirmLeave=nil,nil,nil
    if q.page=='soloPlay' then
      for key in pairs(held) do play(key,false) end
    elseif q.page=='arena' then
      social.clearHeld(true)
      affinity.tick(nil,0)
    elseif q.page=='multi' then
      practiceHold=nil
    end
  end
  local function valid(data)
    local guide=music.split(data)
    return guide and wallpaper.valid(guide)
  end
  local persist,receive=env.load('core_discovery').storage(room.send,pid,now,env.log,valid,true)
  local S={packet=function(pkt) return receive(pkt) or q.packet(pkt) end}
  -- Q.members excludes people playing solo. Require the complete room snapshot:
  -- removing the last entrant also dissolves the match for any spectators.
  local function aloneInVote()
    local m,f=room.match(),room.frame()
    return m and m.stage=='VOTE' and m.isPlayer and #m.players==1 and m.players[1]==pid()
      and f and #f.members==1 and f.members[1].id==pid()
  end
  -- Share the guard between touch, mouse, controller and both PC bindings.
  local dropAt=-1
  local function acceptDrop()
    if now()<dropAt then return false end
    dropAt=now()+env.config.QUICK.hardGap
    return true
  end
  local function practiceAction(k)
    if q.piece.action(k) and k~='hard' and env.sound then env.sound(k=='rot' and 'rotate' or 'move') end
  end
  -- Bind repeat to one practice piece. A missed Up must never move the first
  -- live piece or a partner's replacement puzzle on the next room snapshot.
  local function repeatPractice(dt)
    local r=practiceHold
    if not r then return end
    if q.piece~=r.piece or r.piece.cleared or r.piece.skipped or (q.page~='single' and q.page~='multi') then
      practiceHold=nil
      return
    end
    local num=env.config.NUM
    r.elapsed=r.elapsed+dt
    if r.elapsed<num.DAS_DELAY then return end
    r.held=r.held+dt
    r.arr=r.arr+dt
    while r.arr>=num.ARR_RATE do
      r.arr=r.arr-num.ARR_RATE
      local x=r.piece.x
      practiceAction(r.key)
      if r.piece.x==x then practiceHold=nil break end
    end
    if r.held>=num.DAS_HOLD then practiceHold=nil end
    if not practiceHold and q.pressed==r.key then q.keyLight=.12 end
  end
  local function action(k)
    if k=='slot1' then k='hold' elseif k=='slot2' then k='hold2' end
    if pulses then pulses.tap(k) end
    if k=='hard' and not acceptDrop() then return end
    q.hover=nil
    if env.sound and not controls[k] then env.sound('press') end
    if k=='settle' and q.settle then q.settle.tap(q.panel or q.page);return end
    if k=='trackNext' then q.music.next(); q.checkSave=nil; return end
    if q.panel then
      if q.panel=='pause' then
        if k=='resume' then q.panel=nil
        elseif k=='quit' then q.panel=nil q.finish='exit'
        elseif k=='ghost' then q.hideGhost=not q.hideGhost
        elseif k=='help' then openPanel('help') end
      elseif q.panel=='music' then q.music.action(q,k)
      elseif q.panel=='roster' and (k=='favor' or k=='unlockLook' or k=='equipAvatar' or k=='equipWall') then
        local role=env.config.QUICK.skillRoles[q.panelIndex]
        local changed
        if k=='favor' then changed=walls.prefer(role)
        elseif k=='unlockLook' then changed=walls.unlock(role)
        elseif k=='equipAvatar' then changed=walls.chooseAvatar(walls.avatar==role and 'default' or role)
        else changed=walls.choose(walls.selected==role and 'default' or role) end
        if changed then
          if k=='equipAvatar' or k=='equipWall' then q.music.theme(role) end
          q.checkSave,q.panelStamp,q.stamp=nil,nil,nil
          if env.log then env.log('appearance '..k..' '..role..' wall='..walls.selected..' avatar='..walls.avatar) end
        end
      elseif q.panel=='roster' and k=='dismiss' and q.fromWall then
        q.fromWall=nil
        openPanel('wallpaper')
      elseif q.panel=='wallpaper' then
        if k=='dismiss' then q.panel=nil
        else
          local n=tonumber(k:match('^wall(%d+)$'))
          local entry=n and walls.entries[n+1]
          if entry then
            q.panelIndex,q.pressed=n+1,nil
            local applied=walls.choose(entry.id)
            if not applied then
              openPanel('roster',n)
              q.fromWall=true
            else
              q.music.theme(entry.id)
              q.checkSave=nil
            end
            if env.log then env.log('wallpaper '..(applied and 'use ' or 'locked ')..entry.id) end
          end
        end
      elseif q.panel=='rules' then
        if k=='dismiss' then q.rules(false)
        elseif k:match('^rule%d+$') then q.rules(false,tonumber(k:sub(5))) end
      elseif k=='dismiss' then
        if q.fromPause then q.fromPause=nil openPanel('pause') else q.panel=nil end
      elseif q.panel=='help' and k=='catalog' then catalog(q.helpPage)
      elseif q.panel=='help' and k:match('^read%d+$') then detail(tonumber(k:sub(5)))
      elseif q.panel=='help' and k:match('^pick%d+$') then detail(tonumber(k:sub(5)))
      elseif k=='details' then
        q.profileDetails=not q.profileDetails
        if q.profileDetails and q.panel=='roster' then q.music.theme(env.config.QUICK.skillRoles[q.panelIndex]) end
      elseif k=='previous' or k=='forward' then pageStep(k=='previous' and -1 or 1)
      elseif k:match('^pick%d+$') then
        q.panelIndex=tonumber(k:sub(5)) q.profileDetails=false
        if q.panel=='roster' then q.music.theme(env.config.QUICK.skillRoles[q.panelIndex]) end
      end
      return
    end
    if controls[k] and (q.page=='soloPlay' or q.page=='arena') then affinity.input(k) end
    if k=='skip' and (q.page=='multi' or q.page=='single') and q.piece and not q.piece.paired then q.piece.skipped=true
    elseif k=='start' or k=='ai' then q.begin=k=='ai' and 'ai-battle' or 'casual'
    elseif k=='deathmatch' then q.begin='deathmatch'
    elseif k=='rules' then q.rules(true)
    elseif k=='goal' then q.pickGoal()
    elseif k=='lesson' and q.page=='soloPlay' and book.current then
      openPanel('help')
      detail(3+book.current)
    elseif k=='more' then q.page='more'
    elseif k=='music' and q.page=='more' then openPanel(k)
    elseif k=='wallpaper' and q.page=='more' then openPanel(k)
    elseif k=='motion' and q.page=='more' then q.stillActors=not q.stillActors q.stamp=nil
    elseif k=='close' then q.page='home'
    elseif k=='online' then q.returnRoom()
    elseif k=='help' or k=='roster' then openPanel(k)
    elseif k=='coop' or k=='versus' or k=='watch' then
      q.select(k=='coop' and 0 or k=='versus' and 1 or 2)
    elseif k=='cheer' then q.cheer()
    elseif k:match('^focus%d+$') or k:match('^follow%d+$') then q.focusGroup(tonumber(k:match('%d+$')))
    elseif k=='next' then
      if room.setNextRound(not q.next) then q.next=not q.next end
    elseif k=='leaveVote' then
      if q.page=='vote' and aloneInVote() then q.exit(false) end
    elseif k=='exit' and q.page=='single' then
      -- No game or room seat was started. Leaving practice is not a clear.
      q.piece,q.pressed,q.page=nil,nil,'home'
    elseif k=='exit' or k=='again' then
      if q.localEnd then q.finish=k else q.exit(k=='again') end
    elseif k=='back' and q.page=='soloPlay' then openPanel('pause')
    elseif k=='back' then q.confirmLeave=not q.confirmLeave
    elseif k=='quit' then
      if q.page=='arena' then q.confirmLeave=nil q.exit(false) else q.finish='exit' end
    elseif controls[k] then
      if q.page=='single' or q.page=='multi' then
        practiceAction(k)
      elseif q.page=='arena' then
        if k=='hold2' and env.swapSecond then env.swapSecond() else social.activate('arena.'..k) end
      elseif q.page=='soloPlay' then play(k,true) end
    end
  end
  local function press(k,down,hold)
    if down then
      if not q.panel and controls[k] and (q.page=='soloPlay' or q.page=='arena') then affinity.input(k) end
      q.keyLight=nil
      q.pressed=k
      if hold and pulses then pulses.tap(k) end
      if k=='soft' and env.sound then env.sound('drop') end
    elseif q.pressed==k then q.keyLight=.12 end
    if held[k] and not q.panel then
      if q.page=='arena' then social.press('arena.'..k,down)
      elseif q.page=='soloPlay' then play(k,down)
      elseif (q.page=='single' or q.page=='multi') and k~='soft' then
        if down and q.piece.can(k) then
          practiceAction(k)
          practiceHold={piece=q.piece,key=k,elapsed=0,held=0,arr=0}
        elseif practiceHold and practiceHold.key==k then practiceHold=nil end
      end
    end
  end
  function S.key(a,key,phase)
    if not view.modal() then return false end
    if view.page()=='direct.loading' then return true end
    local p=q.page
    if a=='hold' and key=='KeyboardCraftspersonKey14Down' and (p=='arena' or p=='soloPlay') then
      if phase~='up' and not q.panel and q.arena and not q.arena.spectator and (not q.arena.combat or q.arena.combat.stop<=0) then action('hold2') end
      return true
    end
    if a=='settle' and q.settle then
      if phase~='up' then action('settle') end
      return true
    end
    local ok=a=='confirm' or a=='restart' or a=='hard'
    if q.panel then
      if phase~='up' then
        if q.panel=='pause' then
          if a=='back' or a=='confirm' then action('resume')
          elseif a=='help' then action('help')
          elseif a=='mode2' then action('ghost')
          elseif a=='mode1' then action('quit') end
        elseif q.panel=='music' then q.music.key(q,a,ok,action)
        elseif q.panel=='roster' and (a=='mode1' or a=='mode2') then
          local role=env.config.QUICK.skillRoles[q.panelIndex]
          if walls.unlocked(role) then action(a=='mode1' and 'equipWall' or 'equipAvatar')
          elseif a=='mode1' then
            if walls.heart(role)==100 then action('unlockLook')
            elseif walls.favorite()~=role then action('favor') end
          end
        elseif q.panel=='wallpaper' then
          local hovered=q.hover and tonumber(q.hover:match('^wall([0-4])$'))
          local index=hovered or q.panelIndex-1
          if a=='back' or a=='help' or a=='mode4' then action('dismiss')
          elseif ok then action('wall'..index)
          elseif a=='left' or a=='right' or a=='rot' or a=='soft' or a=='down' then
            local d=(a=='left' or a=='rot') and -1 or 1
            q.hover,q.panelIndex=nil,(index+d)%#walls.entries+1
          end
        elseif q.panel=='help' and a=='back' and not q.helpList then catalog(q.helpPage)
        elseif q.panel=='help' and q.helpList and (a=='rot' or a=='soft' or a=='down') then
          local n=(q.helpFocus-1+(a=='rot' and -1 or 1))%#q.helpItems+1
          catalog(math.ceil(n/6),n)
        elseif q.panel=='help' and q.helpList and ok then detail(q.helpItems[q.helpFocus].index)
        elseif a=='back' or a==q.panel then action(q.profileDetails and 'details' or 'dismiss')
        elseif q.panel=='rules' then
          if ok then action('rule'..q.panelIndex)
          elseif a=='rot' or a=='soft' or a=='down' then pageStep(a=='rot' and -1 or 1)
          elseif a=='left' or a=='right' then pageStep(5) end
        elseif a=='left' or a=='right' then action(a=='left' and 'previous' or 'forward')
        elseif a=='help' or a=='roster' then openPanel(a)
        elseif ok and q.panel=='roster' then action('details')
        elseif ok then action('forward') end
      end
      return true
    end
    if a=='roster' and (p=='vote' or p=='joining' or p=='arena' or p=='multi' or p=='waiting' or p=='result') then
      if phase~='up' then action(a) end
      return true
    end
    if (p=='soloPlay' or p=='arena') and q.arena and q.arena.combat and q.arena.combat.stop>0
        and phase~='up' and (controls[a] or a=='skill1' or a=='skill2') then return true end
    if (p=='single' or p=='multi') and (a=='left' or a=='right') then
      press(a,phase~='up',true)
      return true
    end
    if p=='soloPlay' or p=='arena' or p=='single' or p=='multi' then
      local cmd=a=='skill1' and 'skill' or a
      if controls[cmd] and phase~='up' and (p=='arena' or p=='soloPlay') then
        affinity.input(cmd)
        if pulses then pulses.tap(cmd) end
        if cmd=='hard' and not acceptDrop() then return true end
        if cmd=='soft' and env.sound then env.sound('drop') end
      end
      if controls[cmd] then
        if phase~='up' then q.pressed,q.keyLight=cmd,.12
        elseif q.pressed==cmd then q.keyLight=math.min(.08,q.keyLight or 0) end
      end
    end
    if p=='soloPlay' then
      if a=='help' or a=='roster' then
        if phase~='up' then action(a) end
        return true
      end
      if a=='back' and phase~='up' then action('back') end
      if duel then
        local cmd=a=='skill1' and 'skill' or a
        if controls[cmd] then play(cmd,phase~='up') end
        return true
      end
      return not (controls[a] or a=='skill1' or a=='skill2' or a=='skillSwitch' or a=='debugEnergy' or a=='debugFill')
    end
    if p=='arena' then
      if q.spectator then
        if phase~='up' then
          if a=='back' then action('exit')
          elseif (a=='left' or a=='right') and q.m and #q.m.groups>0 then
            local n=#q.m.groups
            action('focus'..(((q.focus or (a=='right' and 0 or 1))-1+(a=='right' and 1 or -1))%n+1))
          elseif (a=='skill1' or a=='skill') and q.focus then action('cheer')
          elseif ok then action('next') end
        end
        return true
      end
      -- Leave all play key release / held handling to the existing session dispatch.
      if a=='back' and phase~='up' then action(q.confirmLeave and 'quit' or 'back') end
      return not (controls[a] or a=='skill1')
    end
    if phase=='up' then return true end
    if (p=='joining' or p=='result') and a=='help' then action('help')
    elseif p=='home' then
      if q.depart then return true end
      if a=='roster' then action(a) elseif ok or a=='mode1' then action('start') elseif a=='mode2' or a=='help' then action('more') elseif a=='mode3' then action('deathmatch') end
    elseif p=='more' then
      if a=='back' then action('close')
      elseif a=='right' then action('music')
      elseif a=='hold' then action('motion')
      elseif a=='mode4' or a=='soft' then action('wallpaper')
      elseif a=='help' or a=='roster' then action(a) elseif ok or a=='mode1' then action('ai')
      elseif a=='mode2' then action('deathmatch') elseif a=='rot' or a=='mode3' then action('goal') end
    elseif p=='vote' then
      if a=='back' and q.loneVoter then action('leaveVote')
      elseif a=='left' or a=='mode1' then action('coop') elseif a=='right' or a=='mode2' then action('versus')
      elseif a=='mode3' then action('watch') elseif a=='rot' or a=='hold' then action('rules') end
    elseif p=='multi' or p=='single' then
      if a=='back' and p=='single' then action('exit') end
      if a=='confirm' then a='hard' end
      if controls[a] then action(a) end
    elseif p=='result' then
      if ok then action('again') elseif a=='back' then action('exit') end
    elseif p=='waiting' and a=='back' then action('exit') end
    return true
  end
  function S.begin(mode)
    q.begin=mode
  end
  function S.done(result) q.localEnd=result end
  function S.prepare(o)
    if not view.prime then return true end
    q.loadRatio=view.prime(o.W,o.H,function(kind) return render(q,o,nil,nil,kind) end,walls.selected)
    if q.loadRatio>=1 then return true end
    view.draw('direct.loading',render(q,o,nil,nil,'loading'),true)
    return false
  end
  function S.tick(dt,o,mode,running,launch)
    q.music.tick()
    if pulses then pulses.tick(dt) end
    if q.finish then
      local again=q.finish=='again'
      q.localEnd,q.finish,q.confirmLeave=nil,nil,nil
      -- Direct screens never relinquish the foreground to the legacy menu.
      if duel then duel.exit(); duel=nil else env.leaveSolo() end
      q.page,q.pressed,q.hover,q.bloom='home',nil,nil,nil
      running=false
      if again then q.begin=q.mode end
    end
    if duel and not running and not q.localEnd then duel.exit(); duel=nil end
    o.pad=env.isPad and env.isPad()
    -- A restored wallpaper changes the sheets that must be warmed. Process the
    -- reply before prepare(), even if the current page can skip its next draw.
    if now()>=(q.checkSave or 0) then
      q.checkSave=now()+.12
      local previous=walls.selected
      local data=persist(q.music.pack(walls.pack(q)))
      local guide,id,step
      if data then guide,id,step=music.split(data) end
      if guide and walls.restore(q,guide) then
        q.music.restore(id,step)
        q.unread,q.stamp,q.panelStamp=book.unread,nil,nil
        if q.panel=='wallpaper' and previous~=walls.selected and walls.entries[q.panelIndex].id==previous then
          openPanel('wallpaper')
        end
        if q.panel=='help' and q.helpList then catalog(q.helpPage) end
      end
    end
    -- Only a track/status change invalidates static screens. The full player
    -- owns its per-second clock, never rebuild the home or board for that.
    if q.track~=q.music.current or q.trackState~=q.music.status then
      q.track,q.trackState=q.music.current,q.music.status
      q.panelStamp,q.stamp=nil,nil
    end
    if not S.prepare(o) then return true end
    if q.keyLight then
      q.keyLight=q.keyLight-dt
      if q.keyLight<=0 then q.keyLight,q.pressed=nil,nil end
    end
    if env.overlay() then
      reactionCues(nil)
      elementView.tickHealth(q,nil)
      frames.mode=nil
      if pulses then pulses.show(nil) end
      return false
    end
    if q.lockHint and now()>=q.lockHint then q.lockHint=nil end
    if q.unlockUntil and (now()>=q.unlockUntil or not running) then q.unlockUntil=nil end
    if q.begin then
      q.localGame(q.begin)
      q.begin=nil
    end
    repeatPractice(dt)
    local opening=q.page=='single'
    local p=q.update(dt,room.match(),room.isSpectator(),running or opening or q.localEnd)
    if q.localEnd then p='result'
    elseif running then p='soloPlay' q.arena=localModel(dt)
    elseif opening then
      if not q.piece or q.piece.tick(dt) then
        q.piece=nil
        if q.mode=='deathmatch' then
          duel=env.load('scr_deathmatch').new(env,arenaSpec,now,onEnd,q.soloGoal)
        end
        launch(q.mode,q.soloGoal)
        p='soloPlay'
        q.arena=localModel(dt)
      else p='single' end
    elseif p=='arena' then
      q.arena=social.model()
      q.arena.colorOf=court.colorOf
      q.arena.effects=o.effects
      q.arena.combat=o.combat
      q.lastScore={match=q.m.id,round=q.m.round,scores={q.arena.teams[1].score,q.arena.teams[2].score},
        title='本局结束'}
    elseif p=='result' then
      q.result=room.result()
      -- END can arrive after the room has already entered SETTLE. Only show
      -- scores from this round. A late official result always takes precedence.
      local last=q.lastScore
      if not q.result and last and last.match==q.m.id and last.round==q.m.round then q.result=last end
    end
    if q.piece and q.piece.cleared and not q.piece.chimed and q.piece.age-q.piece.cleared>=.12 then
      q.piece.chimed=true
      if env.sound then env.sound('clear') end
    end
    if q.page~=p then q.pressed,q.hover,q.confirmLeave,q.panel,q.fromPause,q.fromWall=nil,nil,nil,nil,nil,nil end
    q.settleText=q.settle and q.settle.tick(q.panel or p)
    if q.panel then
      reactionCues(nil)
      elementView.tickHealth(q,nil)
      frames.mode=nil
      if q.panel=='help' and q.helpList and q.timeBucket~=math.floor(now()/10) then
        q.timeBucket=math.floor(now()/10); q.helpItems=book.list()
      end
      local id=table.concat({'direct',q.panel,q.panel=='wallpaper' and 0 or q.panelIndex,tostring(q.profileDetails),o.W,o.H},'.')
      local state=id..tostring(q.pressed)..'/'..tostring(q.hover)..'/'..(q.settleText or '')
      if q.panel=='pause' then state=state..tostring(q.hideGhost)..'/'..q.unread end
      if q.panel=='music' then state=state..q.music.stamp() end
      if q.panel=='wallpaper' or q.panel=='roster' then
        state=state..walls.selected..'/'..walls.avatar..'/'..q.panelIndex..'/'..(walls.favorite() or '')
        for _,id in ipairs(env.config.QUICK.skillRoles) do
          state=state..'/'..(walls.unlocked(id) and 'Y' or walls.heart(id))
        end
      end
      if q.panel=='help' then state=table.concat({state,tostring(q.helpList),q.helpPage or 0,q.helpFocus or 0,book.revision,q.timeBucket or 0,q.m and q.m.left or 0},'/') end
      if q.panel=='rules' then
        state=table.concat({state,q.ruleKey or '',q.myRule or 0,q.goal,tostring(q.deathmatch),q.left or 0},'/')
      end
      if view.page()~=id or q.panelStamp~=state then
        q.panelStamp=state
        draw(id,render(q,o,action,press))
      end
      -- The panel can stay cached for minutes. Advance the visible wallpaper
      -- independently, using the same deduplicated pose clock as home.
      if view.animate and (walls.selected~='default' or q.panel=='wallpaper') then
        view.animate(now(),env.config.QUICK.actors.fps,q.stillActors)
      end
      return true
    end
    local arena=(p=='soloPlay' or p=='arena') and q.arena
    affinity.tick(arena,dt)
    q.reactionHint=book.tick(arena,dt)
    q.unread=book.unread
    skillCues(arena or nil)
    reactionCues(arena,dt,p=='arena' and q.m or nil)
    elementView.tickHealth(q,arena,dt,p=='arena' and q.m or nil,env.config.QUICK.hpTrail)
    bloom.tick(q,p,dt)
    q.page=p
    if p=='home' and not q.depart and walls.selected=='default' then
      q.demo=q.demo or env.load('core_exhibition').new(env.load,env.config,env.demoSound)
      q.demo.tick(dt)
    else q.demo=nil end
    if view.animate and (walls.selected~='default' or p=='home' or p=='vote' or p=='arena' or p=='soloPlay') and not q.confirmLeave then
      view.animate(now(),env.config.QUICK.actors.fps,q.stillActors)
    end
    local page='direct.'..p
    -- The opening success and role expansion change the stacking order and hit set.
    if p=='multi' or p=='single' then
      page=page..(q.piece.cleared and '.clear' or '')
    end
    if p=='vote' then
      q.loneVoter=aloneInVote()
      page=page..'.'..(q.signature or '')
    end
    -- Static pages have no per-frame Lua allocation / sorting cost.
    local stamp
    if p=='soloPlay' or p=='arena' then
      if p=='soloPlay' and not duel then stamp=soloStamp(q,o) end
      local skip=stamp~=nil and stamp==q.stamp and view.page()==page
      sample(frames,dt,p,q.pressed=='left' or q.pressed=='right',skip,env.log)
      if skip then return false end
    else frames.mode=nil end
    if p=='home' or p=='vote' or p=='more' or p=='result' or p=='waiting' or p=='joining' then
      stamp=table.concat({page,o.W,o.H,q.unread,q.m and q.m.left or 0,q.settleText or '',tostring(q.pressed),tostring(q.hover),tostring(q.choice),q.left or 0,tostring(q.depart),q.demo and q.demo.revision or 0,
        tostring(room.frame()),tostring(q.deathmatch),q.ruleKey or '',q.myRule or 0,q.goal,q.soloGoal,tostring(q.aiUnlocked),tostring(q.lockHint),tostring(q.result),tostring(q.localEnd)},':')
      if p=='vote' or p=='result' then
        if p=='result' then stamp=stamp..(q.signature or '') end
        for _,v in ipairs(q.members) do stamp=stamp..'/'..q.name(v.id) end
      end
      if stamp==q.stamp and view.page()==page then return true end
    end
    q.stamp=stamp
    local nodes=render(q,o,action,press)
    if walls.selected=='default' then nodes.companions=companions(p,arena,o) end
    draw(page,nodes)
    return p~='soloPlay' or duel~=nil or q.arena.paused==true or q.localEnd~=nil
  end
  return S
end
return M
