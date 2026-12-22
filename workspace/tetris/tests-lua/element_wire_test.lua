local function mod(n) return dofile('lua/tetris/'..n..'.lua') end
local cfg,E=mod('config'),mod('core_element')
local function spec()
  return {pieces=mod('core_pieces').new{shapes=cfg.SHAPES,cols=10},boardModule=mod('core_board'),
    arenaBoard=mod('core_arena_board'),rngModule=mod('core_rng'),skill=mod('core_mp_skill'),
    num=cfg.NUM,bag=cfg.BAG,garbageColor=cfg.COL_GRAY,combat=E,burst=mod('core_burst'),seed=347}
end
do
  local W=mod('core_arena_wire').new{config=cfg}
  for _,f in ipairs{'End','Settle'} do
    local pack,read=W['pack'..f],W['unpack'..f]
    for i=0,1000 do
      local c,d,e,g,h=pack{winner=2,reason='time',board=1,at=240,health={i,1000-i}}
      assert(c<2^30)
      local res=read(c,d,e,g,h)
      assert(res.health[1]==i and res.health[2]==1000-i and res.reason=='time' and res.winner==2 and res.board==1)
    end
    for i=0,4095 do
      local j=(i*733+4079)%4096
      local c,d,e,g,h=pack({winner=1,reason='time',board=2,at=239.7,health={i,j}},{score1=8192,score2=999})
      for _,v in ipairs{c,d,e,g,h} do assert(v<2^30 and v>=0) end
      local t=read(c,d,e,g,h)
      assert(t.health[1]==i and t.health[2]==j and t.winner==1 and t.board==2 and t.reason=='time')
      assert(t.at==239.7 and t.score1==8192 and t.score2==999)
    end
    assert(read(pack{winner=1,reason='health'}).health==nil)
  end
end
local EW=mod('core_element_wire')
local C=mod('scr_arena')
local function bounded(...)
  for _,v in ipairs{...} do
    assert(type(v)=='number' and v%1==0 and v>=0 and v<2^30,'signed transport '..tostring(v))
  end
end
do
  -- 反应、消行与三发延迟命中分包到达。同拍的总损失和单个来源都要能还原。
  local c,m,base=E.new({}),{},{}
  local function send(w,d,e,f,g)
    bounded(w,d or 0,e or 0,f or 0,g or 0)
    EW.apply(m,E,w,d,e,f,g)
  end
  local first=E.fx(c,'reaction',1,1.68,{el=2,col=16,row=20,owner=1,icon=103026,variant=2})
  E.fx(c,'hit',2,.92,{origin=first.id,amount=0,blocked=14,el=2})
  E.fx(c,'hit',2,.92,{amount=10,el=0})
  EW.encode(c,base,send)
  E.tick(c,.36);EW.tick(m,E,.36)
  for i=1,3 do E.fx(c,'hit',2,.92,{origin=first.id,amount=26,el=4}) end
  EW.encode(c,base,send)
  local a=m.combat.fx
  assert(#a==6 and a[2].blocked==14 and a[2].amount==0 and a[2].origin==a[1].id)
  assert(a[3].batch==a[2].batch and not a[3].origin)
  for i=4,6 do assert(a[i].origin==a[1].id and a[i].batch==a[4].id and a[i].amount==26) end
end
do
  -- 同拍 22+7 隔五个碎块，第三包晚到一帧。再隔一拍的伤害即使同帧送达也单独计。
  local c,m,base=E.new({}),{},{}
  E.fx(c,'hit',1,.92,{el=2,amount=22})
  for i=1,7 do E.fx(c,'shard',1,.52,{col=i,row=12,el=1,fromBoard=2,fromCol=2,fromRow=18}) end
  E.fx(c,'hit',1,.92,{el=2,amount=7})
  E.tick(c,.04)
  E.fx(c,'hit',1,.92,{el=2,amount=31})
  E.fx(c,'reaction',2,1,{el=1,row=12,col=3,owner=2,icon=103020,pulse=true,benefit=9})
  local packets=0
  EW.encode(c,base,function(w,d,e,f,g)
    bounded(w,d or 0,e or 0,f or 0,g or 0)
    if w&15==11 then
      packets=packets+1
      if packets==3 then EW.tick(m,E,.06) end
    end
    EW.apply(m,E,w,d or 0,e or 0,f or 0,g or 0)
  end)
  local x=m.combat.fx
  assert(packets==3 and x[1].age>x[9].age and x[1].batch==x[9].batch)
  assert(x[10].age==x[9].age and x[10].batch~=x[9].batch)
  assert(x[11].pulse and x[11].label=='感电' and x[11].variant==0 and x[11].benefit==9)
end
do
  for count=1,4 do for goal=1,5 do
    local g={}
    for i=1,count do g[i]=i end
    local fields={{groupIds=g},{groupIds={5}}}
    local c=E.new(fields,{goal=goal})
    local cap=goal==1 and 1000 or ({2000,3200,3600,4000})[count]
    assert(E.new(fields,{deathmatch=true,goal=goal}).boards[1].max==1000)
    assert(c.boards[1].max==cap and c.boards[2].hp==cap)
    c.boards[1].hp=cap-1
    c.boards[1].shield,c.boards[1].shieldEl,c.boards[1].superconduct=65,6,18
    c.boards[2].chill,c.boards[1].ward=5,4.5
    local m={}
    EW.encode(c,{},function(w,d,e,f,g)
      bounded(w,d or 0,e or 0,f or 0,g or 0)
      EW.apply(m,E,w,d or 0,e or 0,f or 0,g or 0)
    end)
    local a,b=table.unpack(m.combat.boards)
    assert(m.combat.goal==goal and a.max==cap and a.hp==cap-1 and b.max==cap and b.hp==cap)
    assert(a.ward==4.5 and b.chill==5 and a.shield==65 and a.shieldEl==6 and a.superconduct==18)
  end end
end
do
  -- 全宽，强弱/激化同在，第五组，满量附着，旧标删除、同格刷新与稀疏差量。
  local c=E.new({},{deathmatch=true})
  local m,base,count={}, {}, 0
  local function apply(w,d,e,f,g)
    bounded(w,d or 0,e or 0,f or 0,g or 0)
    count=count+1
    EW.apply(m,E,w,d or 0,e or 0,f or 0,g or 0)
  end
  c.stop,c.caster=.65,5
  for j=1,5 do
    c.seeds[j]={group=j,board=2,remaining=45}
    c.pursuit[j]={group=j,board=2,t=0,dur=1.45,col=16,row=20}
  end
  c.boards[2].shield,c.boards[2].shieldEl,c.boards[2].superconduct=65,6,12
  for j=1,16 do
    E.put(c,2,20,j,(j%7)+1,12,j==1,j==2)
    E.fx(c,'shot',2,.36,{fromBoard=1,fromRow=20,fromCol=j,row=20,col=j,el=7})
  end
  for _,p in ipairs(E.REACTIONS) do
    E.fx(c,'reaction',2,.82,{row=19,col=16,icon=p.icon,owner=1,el=p.b,label=p.label})
  end
  EW.encode(c,base,apply)
  local got=m.combat
  assert(#got.pursuit==5 and got.pursuit[5].col==16 and got.seeds[5].remaining==45)
  assert(got.stop==.65 and got.caster==5 and got.deathmatch)
  assert(got.boards[2].shield==65 and got.boards[2].superconduct==12 and got.boards[2].shieldEl==6)
  assert(#got.boards[2].marks==16 and got.boards[2].marks[1].quick and got.boards[2].marks[2].weak)
  assert(#got.fx==32 and got.fx[1].id==2)
  for i,e in ipairs(got.fx) do
    local v=c.fx[i]
    assert(e.el==v.el and e.label==v.label and e.icon==v.icon and e.row==v.row and e.col==v.col)
    assert(e.id==v.id and e.fromCol==v.fromCol and e.fromRow==v.fromRow)
  end
  local before=count
  for j=1,10 do EW.encode(c,base,apply) end
  assert(count==before,'no frame spam')
  c.stop=0; E.tick(c,1.7); EW.encode(c,base,apply)
  before=count
  E.tick(c,.2);EW.encode(c,base,apply)
  assert(count==before,'decay is local')
  E.put(c,2,20,5,6,10.5);EW.encode(c,base,apply)
  assert(count==before+1 and E.at(got.boards[2],20,5).left==10.5)
  E.tick(c,12);EW.encode(c,base,apply);assert(#got.boards[2].marks==0)
end
-- 实际房主/镜像协议，中继故意丢一包，后入场观战者一并恢复。
local function lab(seconds,players,mode,goal)
  local match={id=3,round=1,goal=goal,mode=mode or 1,host=1,players=players or {1,2},stage='RUN',matchSeconds=seconds}
  local L={now=0,nodes={},packets=0,queue={},drop=false,logs={}}
  function L.add(id)
    local node=C.new{selfId=id,config=cfg,arena=mod('core_arena'),arenaSpec=spec(),
      wire=mod('core_arena_wire'),elementWire=EW,
      now=function() return L.now end,log=function(s) L.logs[#L.logs+1]=s end,
      send=function(seq,k,a,b,c,d,e,f,g)
        bounded(c,d,e,f,g)
        L.packets=L.packets+1
        L.queue[#L.queue+1]={from=id,seq=seq,kind=k,a=a,b=b,c=c,d=d,e=e,f=f,g=g}
        return true
      end}
    L.nodes[id]=node
    assert(node:setMatch(match))
    return node
  end
  function L.pump()
    local guard=0
    while #L.queue>0 do
      local p=table.remove(L.queue,1)
      guard=guard+1; assert(guard<500)
      if p.from==1 then
        for i=2,#L.nodes do
          if L.drop and i==2 and p.kind==32 and p.c&15==10 then L.drop=false
          else L.nodes[i]:onRelay(p) end
        end
      else L.nodes[1]:onRelay(p) end
    end
  end
  function L.run(n)
    for _=1,n do
      L.now=L.now+1/60
      L.pump()
      for i=1,#L.nodes do L.nodes[i]:tick(1/60) end
      L.pump()
    end
    for _,line in ipairs(L.logs) do assert(not line:find('error') and not line:find('fail'),line) end
  end
  L.host=L.add(1);L.peer=L.add(2)
  for i=3,#match.players do L.add(i) end
  L.run(40)
  assert(L.peer.synced and L.peer:getSnapshot().combat)
  return L
end
do
  local l=lab(240)
  local a=l.host.engine
  local c=a._active.combat
  assert(l.host:input('hard')); l.run(10)
  assert(#l.peer:getSnapshot().combat.boards[1].marks==1)
  local watch=l.add(3);l.run(30)
  assert(watch:isSpectator() and watch.synced)
  local m=c.boards[1].marks[1]
  local u=E.at(watch:getSnapshot().combat.boards[1],m.row,m.col)
  assert(u and u.el==m.el and math.abs(u.left-m.left)<.35)
  assert(not a._active.groups[1].piece)
  l.run(10);assert(a._active.groups[1].piece)
  l.drop=true
  assert(l.host:input('hard'));l.run(45)
  assert(not l.drop and l.peer.stats.gap==1 and l.peer.synced and watch.synced)
  assert(#l.peer:getSnapshot().combat.boards[1].marks==#c.boards[1].marks)
  a:setCharge(1,40)
  l.run(10)
  assert(l.host:input('skill'));l.run(1)
  local left=a._active.clock.left
  for _,node in ipairs(l.nodes) do
    local snap=node:getSnapshot()
    assert(snap.combat.stop>.6 and snap.combat.caster==1 and #snap.combat.seeds==1)
  end
  local ok,why=l.peer:input('rot');assert(not ok and why=='freeze')
  l.run(38); assert(left==a._active.clock.left)
  l.run(5); assert(l.peer:input('rot'))
  l.run(170)
  for _,node in ipairs(l.nodes) do
    local got=node:getSnapshot().combat
    assert(got.stop==0 and got.boards[2].hp==c.boards[2].hp)
    assert(got.boards[2].hp<1000)
  end
  c.boards[2].hp=1
  E.impact(c,2,1,1,12); l.run(10)
  for _,node in ipairs(l.nodes) do
    assert(node:getSnapshot().combat.boards[2].hp==0)
    assert(node:result().reason=='health' and node:result().winner==1)
    assert(node:result().health[1]==c.boards[1].hp and node:result().health[2]==0)
  end
end
do
  local l=lab(0)
  for i=1,2 do assert(l.host:input('hard')); l.run(50) end
  local watch=l.add(3)
  l.run(18)
  for _,node in ipairs(l.nodes) do
    local z=node:getSnapshot()
    assert(z.combat.deathmatch and z.clock.limit==0 and #z.combat.pursuit>0)
  end
  l.run(75)
  for _,node in ipairs(l.nodes) do
    local z=node:getSnapshot()
    assert(#z.groups[1].piece.cells==5 and #z.groups[1].ghost.cells==5 and #z.combat.pursuit==0)
  end
end
-- 八人合作基线：房主和七个独立镜像，按 200ms 轮转输入。
-- 连开 4 个 Q 时以每段时停结束为下一起点，确保 4 组草球同时存在。
do
  local l=lab(240,{1,2,3,4,5,6,7,8},0)
  local a=l.host.engine
  local function check(casts)
    local actual=a._active.combat
    for i=2,8 do
      local z=l.nodes[i]:getSnapshot()
      assert(l.nodes[i].synced and z and z.combat and #z.groups==5)
      local c=z.combat
      if casts then assert(#c.seeds==casts and c.stop>.60 and c.caster==casts) end
      for b=1,2 do
        local r,t=c.boards[b],actual.boards[b]
        assert(r.hp==t.hp and r.shield==t.shield and r.shieldEl==t.shieldEl)
        assert(#r.marks==#t.marks, 'different aura count '..i)
        for _,m in ipairs(t.marks) do
          local n=E.at(r,m.row,m.col,E.slot(m))
          assert(n and n.el==m.el and n.weak==m.weak and n.quick==m.quick and n.state==m.state)
        end
      end
    end
  end
  local function drive(frames,cap,total)
    local h0,out0=l.host.stats.packetsSent,l.packets
    for j=1,frames do
      for i,node in ipairs(l.nodes) do
        local op=i%2==0 and 'rot' or j%6==0 and 'hard' or j%2==1 and 'left' or 'right'
        node:input(op)
      end
      l.run(12)
    end
    local host=l.host.stats.packetsSent-h0
    local t=frames/5
    local forward=host*7+l.packets-out0-host
    print(('element_wire coop8 %.1fs host %.2f pkt/s  relay %.2f pkt/s'):format(t,host/t,forward/t))
    assert(host/t<=cap and forward/t<=total)
    check()
  end
  drive(15,65,520)
  for i=1,4 do a:setCharge(i,40) end
  l.run(10)
  for i=1,4 do
    assert(l.nodes[2*i]:input('skill'))
    l.run(1)
    check(i)
    l.run(42)
  end
  drive(10,130,1000)
  l.run(330)
  check()
  for _,node in ipairs(l.nodes) do
    assert(#node:getSnapshot().combat.seeds==0)
    assert(node.stats.sendErrors==0 and node.stats.gap==0)
  end
end

-- 同一冻结覆盖房主、镜像和中途加入的观众。对战时间前进，解冻不重放输入。
for _,waiting in ipairs{false,true} do
  local l=lab(240)
  local st=l.host.engine._active
  local c=st.combat
  local g=st.groups[2]
  if waiting then
    assert(l.peer:input('hard'));l.run(12)
    assert(g.entry and not g.piece)
  end
  local p=g.piece
  local before=p and p.y or g.entry
  local count=g.pieceCount
  c.fields[2].cells[20][7]=cfg.SHAPES.I.color
  E.put(c,2,20,7,3)
  E.impact(c,2,7,6,32)
  l.run(12)
  local sent=l.peer.stats.inputsSent
  for _,key in ipairs{'left','right','rot','soft','hard','hold'} do
    local ok,why=l.peer:input(key);assert(not ok and why=='iced')
  end
  assert(sent==l.peer.stats.inputsSent)
  assert(l.host:input('right'))
  local watch=l.add(3)
  l.run(60)
  for _,node in ipairs(l.nodes) do
    local snap=node:getSnapshot()
    local b=snap.combat.boards[2]
    assert(b.chill>3.65 and b.chill<3.95 and E.at(b,20,7).state=='frozen')
    assert((snap.groups[2].piece==nil)==waiting)
    if not waiting then assert(snap.groups[2].piece.y==before) end
  end
  l.run(228)
  assert(g.pieceCount==count and g.piece==p and watch.synced)
  assert(math.abs((p and p.y or g.entry)-before)<.02)
  l.run(42)
  for _,node in ipairs(l.nodes) do
    local snap=node:getSnapshot()
    assert(snap.groups[2].piece and snap.combat.boards[2].chill==0 and snap.combat.boards[2].ward>3)
  end
  assert(l.peer:input('hard'));l.run(6);assert(g.pieceCount==count+1)
end
-- 三种产物、五个分支和所有飞行动画，含对方盘内转向的草弹。
do
  local c=E.new({});local m={}
  local base,n={},0
  local function push(a,b,d,e,f)
    bounded(a,b or 0,d or 0,e or 0,f or 0)
    EW.apply(m,E,a,b or 0,d or 0,e or 0,f or 0)
    n=n+1
  end
  for j,k in ipairs({'core','frozen','burn'}) do E.put(c,2,20,j,4,18,false,false,k) end
  E.put(c,1,20,16,6,36)
  for _,p in ipairs(E.EXTRAS) do
    E.fx(c,'reaction',2,.86,{row=20,col=16,icon=p.icon,owner=1,el=p.a,label=p.label,variant=p.variant})
  end
  for _,k in ipairs{'shot','shard','ember','arc','sprout'} do
    E.fx(c,k,2,.46,{row=20,col=16,fromRow=1,fromCol=1,fromBoard=k=='shard' and 1 or 2,el=4})
  end
  for _,dir in ipairs{-1,1} do E.fx(c,'shard',2,.52,{row=20,col=1,fromRow=10,fromCol=1,fromBoard=1,lane=dir}) end
  c.boards[1].superconduct=18
  c.boards[1].chill=3;c.boards[2].ward=4
  EW.encode(c,base,push)
  local r=m.combat
  assert(r.boards[1].superconduct==18 and r.boards[1].chill==3 and r.boards[2].ward==4)
  assert(E.at(r.boards[1],20,16).left==36)
  for i,k in ipairs({'core','frozen','burn'}) do assert(E.at(r.boards[2],20,i).state==k) end
  for i,f in ipairs(c.fx) do
    local g=r.fx[i]
    assert(g.kind==f.kind and g.label==f.label and g.fromBoard==f.fromBoard and g.variant==f.variant)
    if g.kind=='shard' then assert(g.lane==f.lane) end
  end
  local before=n
  for j=1,120 do E.tick(c,1/60);EW.encode(c,base,push) end
  assert(n==before)
  EW.tick(m,E,20);assert(#r.sprouts==0 and #r.boards[2].marks==0 and #r.fx==0)
end
-- 房主 / 对手 / 只看比赛的第三人，以各自镜像收到的终局结果对照同一份统计。
for id=1,5 do
  local l=lab(240,nil,nil,id)
  local watch=l.add(3);l.run(28)
  assert(watch:isSpectator() and watch.synced)
  local a=l.host.engine
  local s=a._active
  local A,B=s.combat.boards[1],s.combat.boards[2]
  local cap=id==1 and 1000 or 2000
  for _,node in ipairs(l.nodes) do
    local hp=node:getSnapshot().combat.boards[1]
    assert(hp.hp==cap and hp.max==cap,'live capacity')
  end
  A.hp,B.hp=420,680
  A.control,B.control=4.5,2
  A.damage,B.damage=320,580
  A.healing,B.healing=87,62
  A.cleared,B.cleared=24,15
  s.groups[1].score,s.groups[2].score=0,99999
  s.groups[1].lines,s.groups[2].lines=24,15
  a:setClock(.1,240)
  l.run(16)
  for i,node in ipairs(l.nodes) do
    local res=node:result()
    assert(res and res.tally and res.goal==id,'missing final goal '..i)
    assert(res.winner==({2,1,1,2,1})[id] and res.reason=='time')
    assert(table.concat(res.tally[1],',')=='420,24,45,320,87',table.concat(res.tally[1],','))
    assert(table.concat(res.tally[2],',')=='680,15,20,580,62')
  end
end
-- 同格双附着丢包恢复、迟到观众、第二跳归属与充能，以房主实际消息为准。
do
  local l=lab(240)
  local a=l.host.engine
  local c=a._active.combat
  c.fields[1].cells[20][4]=cfg.SHAPES.S.color
  E.put(c,1,20,4,6)
  E.apply(c,1,20,4,{el=1,owner=1})
  l.drop=true
  l.run(50)
  assert(l.peer.stats.gap==1 and l.peer.synced)
  local watch=l.add(3);l.run(30)
  for _,node in ipairs(l.nodes) do
    local z=node:getSnapshot().combat
    local b=z.boards[1]
    assert(E.at(b,20,4,6) and E.at(b,20,4,1))
    assert(b.damage==28 and z.boards[2].hp==972)
  end
  l.run(290)
  for _,node in ipairs(l.nodes) do
    local snap=node:getSnapshot()
    local z=snap.combat
    assert(z.boards[1].damage==44 and z.boards[2].hp==956 and #z.boards[1].marks==0)
    local pulse
    for _,ev in ipairs(z.fx) do if ev.kind=='reaction' then pulse=ev end end
    assert(pulse and pulse.label=='感电' and pulse.benefit==4)
    assert(snap.groups[1].charge==12)
  end
end
print('element_wire: 30-bit deltas, full rejoin, packet loss, burst, active + pending freeze, 5 variants, 5 paths, chase and result OK')
