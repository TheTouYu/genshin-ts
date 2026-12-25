-- @status: active (2026-12-25; exercise the exported game sources, never a device)
-- Run from a game folder. No SDK, player, map, or original game configuration needed.
local root=... or 'kit/reuse/'
local function module(name) return dofile(root..name..'.lua') end
local function sink()
  local nodes={}
  return nodes,function(key,x,y,w,h,color)
    local n={x=x,y=y,w=w,h=h,color=color}
    nodes[key]=n
    return n
  end
end
local function reactions(E)
  local result={}
  for _,group in ipairs{E.REACTIONS,E.EXTRAS} do
    for _,p in ipairs(group) do result[#result+1]=p end
  end
  return result
end
local function index(emit)
  local E,V=module('core_element'),module('view_element')
  local names={'雷','火','冰','草','岩','水','风'}
  local nodes,rect=sink()
  for i,label in ipairs(names) do
    V.icon(rect,i,0,0,24,i)
    local im=nodes[i].image
    assert(im.source=='StaticReference' and im.s==103007+i)
    if emit then print('mark',label,im.s) end
  end
  local all=reactions(E)
  assert(#E.REACTIONS==17 and #E.EXTRAS==5)
  local kinds={}
  for _,p in ipairs(all) do
    assert(E.byIcon(p.icon,p.variant)==p)
    kinds[p.kind]=true
    if emit then
      local pair=names[p.a]..'+'..names[p.b]
      -- A derived reaction depends on the state already present, not a fresh pair.
      local derived={aggravate='激化+雷',spread='激化+草',shatter='冻结+岩',hyper='草原核+雷',burgeon='草原核+火'}
      print(p.kind,p.label,p.icon,p.variant,derived[p.kind] or pair)
    end
  end
  local count=0
  for _ in pairs(kinds) do count=count+1 end
  assert(count==16)
end
local tests={}
function tests.coop()
  local R=module('core_room')
  local order={8,2,6,5,1,4,3,7}
  for n=2,8 do
    local players={table.unpack(order,1,n)}
    for mode=0,1 do
      local a=R.assignments(players,mode)
      local size=mode==1 and math.min(2,n//2)+math.min(2,n-n//2) or math.min(n,n>=7 and 4 or 3)
      assert(#a.groups==size and not a.byPlayer[9])
      for _,pid in ipairs(players) do
        local me=a.byPlayer[pid]
        if me.mate==0 then assert(me.role=='solo')
        else
          local mate=a.byPlayer[me.mate]
          assert(mate.mate==pid and mate.team==me.team and mate.group==me.group and mate.role~=me.role)
        end
      end
    end
  end
  local ab=module('core_arena_board').new{pieces={},boardModule=module('core_board')}
  local board=ab.newBoard{groupIds={1,2}}
  local cells={{1,1},{1,2}}
  board.pieces[1]={x=3,y=4,cells=cells}
  assert(not ab.collides(board,1,cells,3,4) and ab.collides(board,2,cells,4,4))
  assert(not ab.collides(board,2,cells,5,4))
end
function tests.signal()
  local R,Wire,A=module('core_room'),module('core_arena_wire'),module('scr_arena')
  local W=Wire.new{}
  local parts=R.snapshotPackets(17,{players={8,2},members={{id=8,activity=2},{id=2,activity=2},{id=5,activity=3}}})
  local bag={}
  for i=4,1,-1 do
    local p=parts[i]
    assert(p.kind==59+i and p.a==17)
    bag[p.kind]=p
  end
  local frame=R.unpackSnapshot(bag)
  assert(frame.players[1]==8 and frame.players[2]==2 and #frame.members==3)
  local function client(pid)
    local sent={}
    local s=A.new{wire=W,selfId=pid,send=function(...)
      sent[#sent+1]=R.pkt(pid,...)
      return true
    end}
    assert(s:setMatch{id=7,round=3,stage='RUN',host=8,mode=0,players=frame.players})
    return s,sent
  end
  local peer,packets=client(2)
  local watcher,ro=client(5)
  assert(peer:isMirror() and watcher:isSpectator())
  assert(packets[1].kind==31 and ro[1].kind==31)
  assert(not watcher:input('rot') and #ro==1)
  assert(peer:input('rot'))
  local p=packets[#packets]
  assert(p.from==2 and p.kind==30 and p.a==7 and p.b==3 and W.unpackInput(p.c,p.d).action=='rot')
  for _,key in ipairs{'from','seq','kind','a','b','c','d','e','f','g'}do assert(Wire.validInt(p[key])) end
  local mark={type='mark',col=4,row=7}
  assert(not watcher:sendSocial(mark) and peer:sendSocial(mark))
  local m=packets[#packets]
  assert(m.kind==53 and m.e==3 and not peer:sendSocial(mark))
  local team=W.unpackSocialS2C(69,m.from,m.a,m.b,m.c,m.d,0)
  assert(team.from==2 and team.col==4 and team.row==7 and team.board==1)
  assert(peer:sendSocial{type='emote',kind='praise',msgId='nice'})
  local e=packets[#packets]
  assert(e.kind==54 and W.unpackSocialS2C(70,e.from,e.a,e.b,0,0,0).msgId=='nice')
  assert(not peer:onRelay(R.pkt(8,1,32,7,2)))
  assert(not peer:onRelay(R.pkt(5,2,32,7,3)))
  assert(not peer:onRelay(R.pkt(8,3,32,6,3)))
  assert(not peer:setMatch{id=9,round=1,host=8,players={8,2},stage='RUN'})
end
function tests.sync()
  local E,EW=module('core_element'),module('core_element_wire')
  local c,base,m=E.new({}),{},{}
  local function send(w,d,e,f,g)
    for _,v in ipairs{w,d or 0,e or 0,f or 0,g or 0} do assert(v%1==0 and v>=0 and v<2^30) end
    EW.apply(m,E,w,d or 0,e or 0,f or 0,g or 0)
  end
  for _,p in ipairs(reactions(E)) do
    E.fx(c,'reaction',1,1.18,{el=p.a,row=4,col=5,owner=1,icon=p.icon,variant=p.variant})
    EW.encode(c,base,send)
    local e=m.combat.fx[#m.combat.fx]
    assert(E.byIcon(e.icon,e.variant)==p and e.label==p.label,p.kind)
  end
  EW.encode(c,base,send)
  assert(#m.combat.fx==22)
end
function tests.icons()
  index(false)
  local E,V=module('core_element'),module('view_element')
  local function draw(marks)
    local nodes,rect=sink()
    V.marks(rect,'',function(x,y)return x*24,y*24 end,24,{cells={{1,1},{1,1}}},{marks=marks},E)
    return nodes
  end
  local m={el=2,left=36,row=1,col=1}
  local strong=draw({m}).mark1_1
  m.left=5
  local weak=draw({m}).mark1_1
  assert(strong.color>>24>weak.color>>24 and strong.image.s==weak.image.s)
  local second={el=6,left=10,row=1,col=1}
  local a,b=draw{m,second},draw{second,m}
  for _,k in ipairs{'mark1_1','mark1_1_2'} do assert(a[k].image.s==b[k].image.s and a[k].x==b[k].x) end
  local area={}
  for i=0,3 do area[i+1]={area=42,quick=true,col=1+i%2,row=1+i//2,left=4} end
  local badges=0
  for _,n in pairs(draw(area)) do if n.image then assert(n.image.s==103025);badges=badges+1 end end
  assert(badges==1)
  assert(type(module('view_element_fx').draw)=='function')
end
function tests.reaction()
  local E=module('core_element')
  for _,p in ipairs(E.REACTIONS) do
    assert(E.reaction(p.a,p.b)==p and E.reaction(p.b,p.a)==p)
  end
  assert(E.reaction(1,4,true).kind=='aggravate')
  assert(E.reaction(4,4,true).kind=='spread')
  assert(E.reaction(5,3,false,'frozen').kind=='shatter')
  assert(E.reaction(1,4,false,'core').kind=='hyper')
  assert(E.reaction(2,4,false,'core').kind=='burgeon')
  assert(E.reaction(2,4).kind=='burn')
end
function tests.opening()
  local R,O,E=module('core_room'),module('core_opening'),module('core_element')
  local group=R.assignments({8,2,6,5},0).byPlayer
  local queue,clears={},0
  local function make(id,round)
    local me=group[id]
    return O.new{self=id,role=me.role,mate=me.mate,match=7,round=round or 3,
      board=module('core_board'),colors={1,2,3,4,5,6,7},combat=E,
      success=function()clears=clears+1 end,
      send=function(kind,a,b,c,d,e)
        assert(kind==53 and e==(round or 3))
        queue[#queue+1]=R.pkt(id,#queue+1,69,id,a,b,c,d)
      end}
  end
  local a,b=make(8),make(2)
  assert(not a.action('rot') and not b.action('hard') and not a.action('hard') and clears==0)
  a.tick(1.1) b.tick(1.1)
  assert(not a.hint() and b.hint()=='rot')
  assert(b.action('rot') and a.action('right'))
  local stale=make(8,4)
  stale.receive(queue[1])
  assert(not stale.vertical)
  local fake=R.pkt(6,1,69,6,O.TAG,7,queue[1].d,8)
  a.receive(fake)
  assert(not a.vertical)
  -- Drop first rotate; the retry carries the absolute pose. Deliver duplicates out of order.
  b.receive(queue[2])
  b.tick(.23)
  a.receive(queue[3]) a.receive(queue[1])
  assert(a.vertical and a.x==6 and a.action('hard'))
  b.receive(queue[4]) b.receive(queue[4]) b.receive(queue[2])
  assert(a.combo and b.combo and clears==2 and a.cleared and b.cleared)
  assert(a.reaction and a.reaction.label=='融化' and a.combat.boards[1].cleared==4)
  local nodes,rect=sink()
  local function noop() end
  module('view_quick_guide').opening({},{panel=noop,arrow=noop},rect,noop)
  assert(nodes.practiceIce.image.s==103010 and nodes.practiceFire.image.s==103009)
  assert(nodes.practiceMelt.image.s==a.reaction.icon)
end
function tests.discovery()
  local E,D=module('core_element'),module('core_discovery')
  local book,c=D.new(E),E.new({})
  local game={combat=c,myBoard=2}
  for _,p in ipairs(reactions(E)) do E.fx(c,'reaction',1,.82,{owner=1,icon=p.icon,variant=p.variant}) end
  book.tick(game,.1)
  game.myBoard=1;game.spectator=true
  book.tick(game,.1)
  assert(#book.pages==0)
  game.spectator=false;c.stop=.5
  assert(not book.tick(game,1) and #book.pages==16 and not book.current)
  c.stop=0
  assert(book.tick(game,.8) and #book.pages==16)
  local key=book.pages[1].key
  assert(book.read(book.items[key].index) and not book.items[key].unread)
  local saved=book.pack({seen={}})
  local copy=D.new(E)
  copy.restore({seen={}},saved)
  assert(copy.seen[key] and not copy.items[key].unread)
  copy.tick(game,1)
  assert(#copy.pages==16 and #copy.pending==0)
  assert(module('view_quick_guide').draw)
end
function tests.charge()
  local L=module('view_layers')
  local K=module('view_kit').new{layers=L}
  local V=module('view_charge_guide').new{kit=K,layers=L,config={}}
  for _,device in ipairs{'pc','mobile'} do
    local count=0
    local ns=V.guide{canvas={1280,720},device=device,seat=1,keyLabel='Z',max=40,cd=18,takeMin=10,takeMax=20,
      onClose=function() count=count+1 end}
    local last=ns[#ns]
    local keyboard=false
    for _,n in ipairs(ns) do
      if n.tpl=='stext' and n.text:find('按 Z',1,true) then keyboard=true end
    end
    assert(keyboard==(device=='pc'))
    assert(last.key=='chargeDismissHit' and last.layer=='modal')
    last.on.CursorClick()
    assert(count==1)
  end
end
return {tests=tests,index=index}
