-- Local actions, transport events and visual clock. No engine globals.
local App={}
function App.new(theme,Rules,Room,V,options)
  local opts=options or {}
  local A={r=Room.localGame(theme,Rules,'solo',1),t=0,dirty=true}
  local u={focus=1,me=1,online=opts.online,best=opts.best or {},medals={},idle=0,sound=true}
  A.u=u
  local heard=-1
  local function cue(event)
    if not (u.sound and opts.cue) or heard==A.t then return end
    heard=A.t
    local ok,why=pcall(opts.cue,event)
    if not ok and not u.cueError then u.cueError=tostring(why) end
  end
  local function clear()
    u.watch,u.hint,u.note,u.dialog,u.pulse,u.keyboard=nil,nil,nil,nil,nil,false
    u.idle,u.lit,u.coach=A.t,nil,nil
    u.focus=1
    A.dirty=true
  end
  function A.notify(text)
    u.note=text
    u.untilTime=A.t+2
    A.dirty=true
  end
  function A.localGame(mode,level)
    A.r=Room.localGame(theme,Rules,mode,level)
    u.me,u.assisted=1,false
    clear()
  end
  function A.network(seat)
    A.r=Room.new(theme,Rules)
    u.me,u.assisted=seat,false
    clear()
  end
  local function acknowledge(p,op,before,power)
    local r=A.r
    local inspecting=u.watch
    clear()
    if r.phase=='play' and not r.offline then u.watch=inspecting end
    local i=tonumber(op:match('^tile(%d+)$'))
    if not i then
      if op=='again' or op=='next' then u.assisted=false end
      if op=='undo' then cue('back') end
      return
    end
    local s=r.side[p]
    local b=r.boards[s]
    local visible=u.watch or r.side[u.me] or r.side[r.turn]
    if r.offline or visible==s then
      if r.phase=='end' then
        cue(r.winner==0 and 'dim' or 'finish')
      elseif b.link[i] then cue('pair')
      elseif b.score>before then cue('lit')
      elseif b.score<before then cue('dim')
      else cue('move') end
      if r.offline and r.mode=='race' and r.phase=='play' then
        A.notify('换手，轮到 P'..r.turn)
      else
        u.pulse,u.focus,u.born=i,i,A.t
        u.lit={}
        for j in ipairs(b.tiles) do
          if b.power[j] and not power[j] then u.lit[j]=b.depth[j] or (i==j and 0 or 1) end
        end
        if b.score>before then A.notify('点亮  +'..(b.score-before))
        elseif b.score<before then A.notify('熄灭  '..(before-b.score)) end
      end
    end
    if r.offline and r.mode=='solo' and b.status=='win' then
      local stars=Rules.stars(b,u.assisted)
      local old=u.medals[r.level] or 0
      if stars>old or (stars==old and b.used<(u.best[r.level] or 100)) then
        u.best[r.level],u.medals[r.level]=b.used,stars
        if opts.record then opts.record(r.level,b.used,stars) end
      end
    end
  end
  -- One accepted event increases the revision exactly once.
  function A.event(what,p,op,rev)
    local r=A.r
    local b=r.boards[r.side[p]]
    local before,power=b and b.score or 0,b and b.power
    local ok,why
    if what=='join' then ok=Room.join(r,p)
    elseif what=='leave' then ok=Room.leave(r,p)
    elseif what=='act' then ok,why=Room.act(r,p,op,rev)
    else return false,'事件不存在' end
    if ok then
      if what=='act' and op:match('^mark') then
        cue('mark')
        u.note,u.hint=nil,nil
        A.dirty=true
      elseif what=='act' then acknowledge(p,op,before,power)
      else
        if r.phase~='play' then clear() end
        A.dirty=true
      end
    end
    return ok,why
  end
  function A.input(op)
    u.coach,u.idle=nil,A.t
    A.dirty=true
    local r=A.r
    if op=='sound' then
      u.sound=not u.sound
      if u.sound then cue('lit') end
      return
    end
    local p=r.offline and r.turn or u.me
    local s=r.side[p] or r.side[r.turn] or 1
    local b=r.boards[u.watch or s]
    if op=='back' then
      if u.dialog then op='close' elseif r.offline then op=r.phase=='end' and 'home' or 'menu'
      else op='help' end
    end
    if op=='close' then u.dialog=nil;A.dirty=true;return end
    if op=='menu' or op=='help' then u.dialog=op;u.pulse=nil;u.lit=nil;return end
    if op=='home' or op=='menuEnd' then
      A.localGame('solo',r.level);u.dialog='menu';return
    end
    if r.offline then
      if op=='retry' then return A.localGame(r.mode,r.level) end
      if op=='solo' or op=='coop' or op=='race' then return A.localGame(op,r.level) end
      local level=tonumber(op:match('^level(%d+)$'))
      if level and level>=1 and level<=Rules.levels then return A.localGame(r.mode,level) end
    end
    if op=='host' or op=='share' or op=='leave' then
      if opts.service then opts.service(op) end
      return
    end
    if u.dialog then return end
    if op=='switch' and r.mode=='race' then
      u.watch,u.hint,u.pulse,u.lit=3-(u.watch or s),nil,nil,nil
      A.dirty=true
      return
    end
    if op=='hint' and b and r.phase=='play' then
      if not r.offline and r.turn~=p then return A.notify('轮到 P'..r.turn..' 行动') end
      if u.watch and u.watch~=s then return A.notify('切回自己一队再操作') end
      if r.mode=='race' then return A.notify('对决中不提供提示') end
      u.hint,u.note=Rules.hint(b),nil
      cue('mark')
      if r.mode=='solo' and u.hint then u.assisted=true end
      A.dirty=true
      return
    end
    if op:match('^tile') and u.watch and u.watch~=s then return A.notify('请先切回本队棋盘') end
    if not r.offline then
      if opts.send then opts.send(op,r.rev) end
      return
    end
    local ok,why=A.event('act',p,op,r.rev)
    if not ok then A.notify(why) end
  end
  function A.key(key)
    if key=='escape' then return A.input('back') end
    local r=A.r
    if r.phase~='play' or u.dialog then return end
    if key=='hint' or key=='undo' then return A.input(key) end
    local n=r.boards[1].n
    local i=u.focus
    if key=='left' and (i-1)%n>0 then i=i-1 end
    if key=='right' and i%n~=0 then i=i+1 end
    if key=='up' and i>n then i=i-n end
    if key=='down' and i<=n*(n-1) then i=i+n end
    if key=='enter' then
      local help=not r.offline and r.mode=='coop' and r.turn~=u.me and r.side[u.me]
      A.input((help and 'mark' or 'tile')..i)
    end
    u.focus=i
    u.keyboard=true
    A.dirty=true
  end
  function A.step(dt)
    A.t=A.t+math.min(.1,dt)
    if u.note and A.t>=u.untilTime then u.note=nil;A.dirty=true end
    if u.pulse and A.t-u.born>=.60 then u.pulse=nil;u.lit=nil;A.dirty=true end
    local r=A.r
    if not u.dialog and r.offline and r.mode=='solo' and r.level==1 and r.phase=='play'
       and not u.hint and not u.coach and not u.keyboard and not u.best[1]
       and r.boards[1].used==0 and A.t-u.idle>=3 then
      u.coach=Rules.hint(r.boards[1]);A.dirty=true
    end
  end
  local function animated(n)
    return n[10]~='' or (u.pulse and (n[11]==u.pulse or n[11]==A.r.boards[1].link[u.pulse]))
  end
  -- One time function for both renderers. Moving strokes stay inside their tile.
  local function pose(n)
    local fx,t=n[10],A.t
    local k,x,y,w,h,color,a,txt,size=table.unpack(n)
    local i=u.pulse
    if i and (n[11]==i or n[11]==A.r.boards[1].link[i]) then
      local b=A.r.boards[1]
      i=n[11]
      local pitch=576/b.n
      local cx=800+((i-1)%b.n-(b.n-1)/2)*pitch
      local cy=451+(math.floor((i-1)/b.n)-(b.n-1)/2)*pitch
      local d=math.max(0,1-(A.t-u.born)/.26)
      local ang=(b.kind=='route' and -90 or -36)*d*d*d
      local rad=ang*math.pi/180
      local c,s=math.cos(rad),math.sin(rad)
      local zoom=1-.16*math.sin(math.pi*d)
      x,y=cx+((x-cx)*c-(y-cy)*s)*zoom,cy+((y-cy)*c+(x-cx)*s)*zoom
      a,w,h=a+ang,w*zoom,h*zoom
    end
    if fx=='firefly' then
      local scale=.72+.32*math.sin(t*2.3+x)
      x,y,w,h=x+7*math.sin(t*.9+x),y+18*math.cos(t*.78+x),w*scale,h*scale
    elseif fx=='water' then x=x+11*math.cos(x+t*.8);w=w*(1+.35*math.cos(t*1.8+y))
    elseif fx=='guide' or fx=='light' then
      local scale=1+.11*math.cos(t*4+y)
      w,h=w*scale,h*scale
    elseif i and fx:sub(1,4)=='wave' then
      local delay=math.min(10,tonumber(fx:sub(5)))*.025
      local v=math.max(0,math.min(1,(t-u.born-delay)/.33))
      local scale=.01+math.sin(math.pi*v)
      w,h,a=w*scale,h*scale,v*110
    elseif i and fx:sub(1,5)=='burst' then
      local j=tonumber(fx:sub(6))
      local v=(t-u.born)/.6
      local r0=j*2.4
      local dist=(65+j*4)*(1-(1-v)^3)
      x,y=x+math.cos(r0)*dist,y+math.sin(r0)*dist+v*v*34
      w,h,a=w*(1-v),h*(1-v),260*v+j*11
    end
    return k,x,y,w,h,color,a,txt,size
  end
  function A.visit(draw)
    local changed=A.dirty
    if changed then
      A.list=V.draw(A.r,u,Room)
      A.animated={}
      for j,n in ipairs(A.list) do if animated(n) then A.animated[#A.animated+1]=j end end
      A.dirty=false
    end
    if changed then
      for j,n in ipairs(A.list) do draw(j,pose(n)) end
    else
      for _,j in ipairs(A.animated) do draw(j,pose(A.list[j])) end
    end
    return #A.list,changed
  end
  return A
end
return App
