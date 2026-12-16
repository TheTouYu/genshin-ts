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
