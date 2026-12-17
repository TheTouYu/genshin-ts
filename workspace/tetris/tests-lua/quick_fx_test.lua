-- Shared exhibition cues on playable boards. Never delay a game-state update.
local function loadMod(k) return require('lua.tetris.'..k) end
local cfg=loadMod('config')
local audio=loadMod('audio')
-- tetris-v704 export. All 23 slots, including names adapted by the game.
local ids={move=50949,rotate=50883,lock=30119,over=50929,level=40001,drop=50941,
  garbageSend=40017,garbageRecv=20004,tspin=50924,hover=50942,press=50879,
  chargeFull=50416,skillNahida=50072,skillFail=50931,skillReady=50939,
  achievement=50298,request=50946,consent=50915,notice=50942}
for key,id in pairs(ids) do assert(audio.SFX[key]==id,key) end
assert(audio.SFX.skill.nahida==ids.skillNahida)
assert(table.concat(audio.SFX_CLEAR,',')=='50928,50938,40022,40054')

local cues={}
local sample=audio.skillCues(function(k) cues[#cues+1]=ids[k] end)
local g={charge=0,chargeMax=40,id=3}
local a={myGroup=g,padActions={'left','skill'}}
sample(a)
g.charge=40
sample(a) sample(a)
g.charge,g.cd=0,5
sample(a)
g.charge=40
sample(a) sample(a)
g.cd=0
sample(a) sample(a)
-- Already-full snapshots and clients without the skill key must stay silent.
sample(nil) sample(a)
a.spectator=true
g.charge=0
sample(a)
g.charge=40
sample(a)
a.spectator=false
a.padActions={'left'}
g.charge=0
sample(a)
g.charge=40
sample(a)
assert(table.concat(cues,',')=='50416,50416,50939')
local render=loadMod('view_quick').new{config=cfg,kit={text=function(o) return o end},load=loadMod}
local sounds={}
local fx=loadMod('fx').arenaFeedback{audio=audio,direct=true,sfx=function(id)
  sounds[#sounds+1]=id
end}
local a={single=true,myBoard=1,groups={},teams={{score=400},{score=30}},
  boards={{cols=10,cells={}},{cols=10,cells={}}},padActions={'left','hard','rot'}}
local function frame(dt)
  fx.update(dt)
  a.effects=fx.effects()
  local nodes=render({page='soloPlay',arena=a,pressed='left'}, {W=1600,H=900,mobile=true})
  local seen={}
  for _,n in ipairs(nodes) do
    assert(not seen[n.key],n.key)
    seen[n.key]=n
  end
  assert(seen.lefthintRight and seen.leftaura1.color~=0)
  return seen
end
fx.localEvents({
  {kind='harddrop',rows=12},
  {kind='lock',name='I',hard=true,cells={166,176,186,196}},
  {kind='clear',n=4,rows={20,20,20,20}},
},1,10)
fx.update(0,{{type='garbage',kind='send',board=2,n=4}})
assert(frame(.02).trailaef11 and sounds[1]==audio.SFX.drop)
local landed=frame(.04)
assert(landed.impactaef14 and not landed.sweepaef21 and sounds[2]==audio.SFX.lock)
local swept=frame(.11)
assert(swept.sweepaef21.pos[2]==landed.impactaef14.pos[2])
assert(swept.sweepaef24.pos[2]==landed.impactaef11.pos[2])
assert(swept.sweepaef24twinkle and sounds[3]==audio.SFX_CLEAR[4])
assert(frame(.23).flightaef30 and sounds[4]==audio.SFX.garbageSend)
assert(frame(.42).receiveaef4 and sounds[5]==audio.SFX.garbageRecv)
frame(.25)
assert(#sounds==5 and fx.active()==0)
fx.update(0,{{type='clear',source='mirror',board=2,rows={18},n=1,
  landing={name='O',cells={{row=18,col=1}}}}})
assert(frame(.04).impactaef51 and sounds[6]==audio.SFX.lock)
assert(frame(.13).sweepaef61 and sounds[7]==audio.SFX_CLEAR[1])
fx.reset()
assert(fx.active()==0)
print('quick feedback: actual rows, impact, sweep, attack, receive and mirror audio PASS')

-- Receiver timestamps are independent of the spectator clock and of each other.
do
  local clock,id,packet=10,8
  local m={id=31,round=11,stage='RUN',spectators={7,8},groups={{},{}},
    assignments={[1]={group=1},[5]={group=1},[3]={group=2}}}
  local mock={match=function() return m end,isSpectator=function() return id==8 end,
    nameOf=function(p) return ({[7]='流星',[8]='小鹿'})[p] end,
    frame=function() return {members={}} end,
    send=function(kind,a,b) packet={kind=70,a=id,from=id,b=a,c=b} return kind==54 end}
  local q=loadMod('core_quick').new({config=cfg,load=loadMod},mock,function() return clock end,function() return id end)
  local function tick(t) clock=t q.update(0,m,id==8,true) end
  tick(10)
  assert(not q.cheer())
  q.focusGroup(1)
  assert(q.cheer() and packet.b==15109 and not q.cheer())
  id,m.isPlayer=3,true
  q.packet(packet) tick(10)
  assert(not q.encourage,'other group')
  id=1
  q.packet(packet) tick(10)
  assert(q.encourage.label=='小鹿为你加油' and q.encourage.left==5)
  tick(11) q.packet(packet)
  tick(12) assert(q.encourage.left==3,'duplicate extended the window')
  packet.a,packet.from=7,7
  q.packet(packet) tick(14.999)
  assert(q.encourage.label=='2 人为你加油')
  tick(15) assert(q.encourage.label=='流星为你加油')
  tick(16.999) assert(q.encourage)
  tick(17) assert(not q.encourage)
  q.packet(packet) tick(17) assert(q.encourage)
  m.round=12 tick(17) q.packet(packet) tick(17.1)
  assert(not q.encourage and not q.focus,'prior round leaked')
  packet.c,packet.a,packet.from=packet.c+8,3,3
  q.packet(packet) tick(18) assert(not q.encourage,'player posing as spectator')
end
do
  local fx=loadMod('view_quick_bloom')
  local group={id=1,board=1,charge=35,chargeMax=40}
  local state={m={id=1,round=1},arena={myGroup=group,effects={{kind='clear',rows={15},board=1}}}}
  local function tick(dt) fx.tick(state,'arena',dt) return state.energy end
  assert(not tick(.1).delta,'first snapshot')
  group.charge=40
  local e=tick(.1)
  assert(e.delta==5 and e.shown==35 and e.row==15)
  tick(.15) assert(e.shown==35)
  group.charge,group.cd,group.skillLeft=0,18,9
  assert(not tick(.01).delta and state.bloom,'accepted cast while flying')
  group.skillLeft,group.cd,group.charge=0,5,1
  assert(not tick(.1).delta,'ordinary lock')
  tick(.1) assert(e.shown==35 and state.energy.shown>0)
  group.charge=14 tick(.1)
  assert(state.energy.delta==13,'gain during cooldown')
  state.m.round=2 group.charge=36
  assert(not tick(.1).delta and state.energy.shown==36,'round reset')
  group.id,group.charge=2,40
  assert(not tick(.1).delta,'new group')
  state.arena.spectator=true
  assert(not tick(.1))
end
print('charge attribution, cap, cast, spectator isolation and independent 5 second receipts PASS')
