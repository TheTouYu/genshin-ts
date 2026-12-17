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
  assert(#got.fx==29)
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
local function lab(seconds)
  local match={id=3,round=1,mode=1,host=1,players={1,2},stage='RUN',matchSeconds=seconds}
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
  for i=1,2 do assert(l.host:input('hard')); l.run(14) end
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
print('element_wire: 30-bit deltas, complete rejoin, missing packet, 3-way freeze, chase and result OK')
