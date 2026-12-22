local A=require('lua.tetris.core_affinity')
local W=require('lua.tetris.core_wallpaper')
local E=require('lua.tetris.core_element')
local Q=require('lua.tetris.core_quick')
local cfg=require('lua.tetris.config')
local function trial()
  local w=W.new()
  local progress=A.new(w,E)
  local a={combat=E.new({}),myBoard=1,myGroup={id=3}}
  local function tick(n)
    for i=1,n or 1 do progress.tick(a,.25) end
  end
  tick()
  return w,progress,a,tick
end
local w,progress,a,tick=trial()
local c=a.combat
local function reaction(kind,owner,extra)
  local r
  for _,v in ipairs(E.REACTIONS) do if v.kind==kind then r=v end end
  local args=extra or {}
  args.icon,args.owner=assert(r).icon,owner
  E.fx(c,'reaction',owner,.8,args)
end
-- No points for idle boards, the other player's events, lingering effects,
-- the automatic pulse of charged, gifted events, spectators or a pause.
tick(300)
for i=1,12 do reaction('bloom',1) end
tick()
progress.input('hard')
for i=1,12 do
  reaction('freeze',2)
  reaction('freeze',1,{gift=true})
  reaction('charged',1,{pulse=true})
end
tick(4)
a.paused=true
c.boards[1].damage=4000
tick(4)
a.paused=false
tick()
a.spectator=true
c.boards[1].cleared=99
tick(4)
a.spectator=false
tick()
for _,id in ipairs(cfg.QUICK.skillRoles) do assert(w.heart(id)==0) end
progress.input('hard')
for i=1,10 do reaction('freeze',1) end
tick()
assert(w.heart('columbina')>=4 and w.heart('ganyu')>=4 and w.heart('nahida')==0)
local ice=w.heart('ganyu')
tick(7)
assert(w.heart('ganyu')==ice)
local function gain(key,n,favorite)
  local s,p,m,t=trial()
  p.input('hard')
  m.combat.boards[1][key]=n
  t()
  for _,id in ipairs(cfg.QUICK.skillRoles) do
    if id~=favorite then assert(s.heart(favorite)>s.heart(id),key..'/'..id) end
  end
end
gain('cleared',20,'ganyu')
gain('damage',2000,'keqing')
gain('healing',800,'nahida')
local s,p,m,t=trial()
for i=1,6 do p.input('rot');t(40) end
assert(s.heart('columbina')==1 and s.heart('ganyu')==0)
t(500)
assert(s.heart('columbina')==1)
s,p,m,t=trial()
for i=1,4 do
  p.input('skill')
  m.combat.caster,m.combat.stop=2,1
  t()
  m.combat.stop=0;t()
end
assert(s.heart('nahida')==0)
for i=1,2 do
  p.input('skill')
  m.combat.caster,m.combat.stop=3,1
  t(5)
  m.combat.stop=0;t()
end
assert(s.heart('nahida')==1 and s.heart('keqing')==0)

-- Same portrait on both seats, reset and late join. Do not allow a third
-- seat, forged sender or incoming seed to change an equipped local portrait.
local clock,f,out=1,{members={{id=1},{id=5}}},{}
local room={frame=function() return f end,send=function(kind,b,c)
  if b==15110 then out[#out+1]=c end
  return true
end}
local q=Q.new({config=cfg,load=function(k) return require('lua.tetris.'..k) end},room,
  function()return clock end,function()return 1 end)
q.wallpaper=s
local function frame() q.update(.1,nil,false,true) end
local function face(from,value,claimed)
  q.packet{kind=70,from=from,a=claimed or from,b=15110,c=value}
  frame()
end
frame()
assert(#out==0 and q.faces[1]~=q.faces[5])
assert(s.add('keqing',100) and s.unlock('keqing') and s.chooseAvatar('keqing'))
frame()
assert(out[1]==2 and q.faces[1]==2 and q.faces[5]~=2)
face(3,2,5);face(5,6);face(5,2.5);face(1,1)
assert(q.faces[1]==2 and q.faces[5]~=2 and #out==1)
face(5,2)
assert(q.faces[1]==2 and q.faces[5]==2)
clock=10;frame()
assert(out[2]==2)
f.members[2]=nil;frame()
f.members[2]={id=5};frame()
assert(q.faces[5]~=2 and #out==3)
assert(s.chooseAvatar('default'))
frame()
assert(#out==4 and out[4]==0 and q.faces[1]~=q.faces[5])
clock=25;frame()
assert(#out==4)
print('affinity: active time, local cast, live reactions, damage, healing, lines, idle guard and portrait relay PASS')
