-- First-piece collision and room controller, using v14 packet fields, without a game engine.
local function loadMod(name) return dofile('lua/tetris/'..name..'.lua') end
local cfg=loadMod('config')
local opening=loadMod('core_opening')
local count=0
local function check(ok,why)
  count=count+1
  assert(ok,why or ('check '..count))
end
local queue,clears={},0
local function piece(id,mate,role,round)
  return opening.new{self=id,mate=mate,role=role,match=7,round=round or 3,
    colors=cfg.QUICK.colors,board=loadMod('core_board'),combat=loadMod('core_element'),success=function() clears=clears+1 end,
    send=function(k,a,b,c,d,e)
      check(k==53 and e==(round or 3))
      queue[#queue+1]={from=id,kind=69,a=id,b=a,c=b,d=c,e=d}
    end}
end
local p=piece(1,0,'solo')
check(p.hint()==nil and not p.action('hard') and not p.cleared)
p.tick(1.1)
check(p.hint()=='rot' and p.action('rot') and p.landing()==5)
check(not p.action('hard') and clears==0)
p.tick(1.1)
check(p.hint()=='right' and p.action('right') and p.landing()==9)
p.tick(1.1)
check(p.hint()=='hard' and p.action('hard') and clears==1)
check(p.reaction and p.reaction.label=='融化' and p.combat.boards[1].cleared==4)
check(not p.tick(.3) and p.tick(.4) and not p.action('hard'))
for _,r in ipairs(p.grid) do for _,v in ipairs(r) do check(v==0) end end
local a,b=piece(1,5,'action'),piece(5,1,'rotate')
check(not a.can('rot') and not b.can('left') and not b.can('hard'))
check(b.action('rot') and a.action('right'))
local stale=piece(1,5,'action',4)
stale.receive(queue[1])
check(not stale.vertical,'delayed round')
local wrong=piece(3,5,'action')
wrong.receive(queue[1])
check(not wrong.vertical,'same team, another pair')
a.receive(queue[1])
b.receive(queue[2])
check(a.vertical and b.vertical and a.x==6 and b.x==6,'crossed inputs')
check(a.action('hard'))
b.receive(queue[3])
b.receive(queue[2])
check(a.cleared and b.cleared and clears==3)
local idle=piece(4,7,'rotate')
check(not idle.tick(5) and not idle.can('left'))
check(not idle.tick(24.99) and not idle.tick(.01) and not idle.cleared and clears==3)
check(a.combo and b.combo)
local missed=piece(5,1,'rotate')
missed.receive(queue[3])
missed.receive(queue[2])
check(missed.cleared and clears==4,'the final pose survives a missed move and a late packet')
check(not a.tick(.7) and a.tick(.36))
local late=piece(1,5,'action')
check(not late.tick(29.9))
late.cleared=late.age
check(not late.tick(.1) and late.tick(1.3),'completion, not local age, ends practice')
local t,packets,start=0,{},0
local ids={1,2,3,4,5,6,7,8}
local f={members={}}
for _,id in ipairs(ids) do f.members[id]={id=id,activity=0} end
local m
local room={send=function(...) packets[#packets+1]={...} return true end,
  frame=function() return f end,match=function() return m end,
  nameOf=function(id) return id==3 and '青山不改' or 'P'..id end,
  start=function() start=start+1 end,isSpectator=function() return false end}
local function client(id)
  return loadMod('core_quick').new({load=loadMod,config=cfg},room,function() return t end,function() return id end)
end
local q=client(1)
local function stage(dt,watch)
  t=t+dt
  q.page=q.update(dt,m,watch,false)
  return q.page
end
check(stage(0)=='vote')
local other=client(8)
other.update(0,nil,false,false)
other.packet{kind=70,a=1,from=1,b=15108,c=q.seed}
other.update(0,nil,false,false)
local used={}
for _,id in ipairs(ids) do
  check(q.faces[id]==other.faces[id] and not used[q.faces[id]],'unique shared avatar')
  used[q.faces[id]]=true
end
check(q.name(1)=='我' and q.name(3)=='青山不')
local function last(k,v)
  local pkt=packets[#packets]
  check(pkt[1]==k and (v==nil or pkt[3]==v),'expected '..k)
end
q.select(1)
stage(.01)
last(42)
m={id=7,round=3,stage='VOTE',mode=1,host=1,players={1,5},spectators={},isPlayer=true,votes={coop=0,pvp=2}}
stage(.01)
last(47,1)
stage(2)
check(start==0,'wait for the rest of the room')
m.spectators={2,3,4,6,7,8}
stage(.1)
stage(1.2)
check(start==1)
q.select(2)
stage(.01)
last(44)
m.isPlayer=false
m.players={5}
stage(.01)
last(43,1)
q.select(0)
stage(.01,true)
last(43,0)
m.isPlayer=true
m.players={1,5}
m.stage='PLAY'
m.ready={}
m.me={mate=5,role='action'}
q.seen.action=true
check(stage(.01)=='multi')
check(stage(29)=='multi')
check(stage(1)=='multi' and not q.piece.cleared)
m.left=1
check(stage(0)=='joining' and not q.piece.cleared)
last(48,1)
m.stage='RUN'
check(stage(.1)=='arena' and q.piece==nil)
q.exit(false)
last(44)
check(stage(.1)=='home')
m.isPlayer=false
check(stage(.1)=='home' and q.depart==nil)
q.returnRoom()
check(stage(.1)=='waiting')
last(43,1)
check(stage(.1,true)=='arena')
local z=client(7)
z.page=z.update(0,nil,false,false)
check(z.left==30)
t=t+29
check(z.update(29,nil,false,false)=='vote' and z.left==1 and z.choice==nil)
t=t+1
check(z.update(1,nil,false,false)=='vote' and z.choice==2 and z.waiting)
print('quick play: '..count..' passed')
