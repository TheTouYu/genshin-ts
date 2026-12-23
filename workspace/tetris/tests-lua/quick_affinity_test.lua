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
assert(w.favorite()=='nahida')
assert(w.prefer('ganyu') and not w.prefer('invalid'))
progress.input('hard')
for i=1,25 do reaction('freeze',1) end
tick()
assert(w.heart('columbina')==0 and w.heart('ganyu')==1 and w.heart('nahida')==0)
local ice=w.heart('ganyu')
tick(7)
assert(w.heart('ganyu')==ice)
local function gain(key,n,favorite)
  local s,p,m,t=trial()
  assert(s.prefer(favorite))
  p.input('hard')
  m.combat.boards[1][key]=n
  t()
  for _,id in ipairs(cfg.QUICK.skillRoles) do
    if id~=favorite then assert(s.heart(id)==0,key..'/'..id) end
  end
  assert(s.heart(favorite)>0)
end
gain('cleared',20,'ganyu')
gain('damage',2000,'keqing')
gain('healing',800,'nahida')
local s,p,m,t=trial()
for i=1,6 do p.input('rot');t(40) end
assert(s.heart('nahida')==3 and s.heart('ganyu')==0)
t(500)
assert(s.heart('nahida')==3)
s,p,m,t=trial()
for i=1,4 do
  p.input('skill')
  m.combat.caster,m.combat.stop=2,1
  t()
  m.combat.stop=0;t()
end
assert(s.heart('nahida')==0)
for i=1,4 do
  p.input('skill')
  m.combat.caster,m.combat.stop=3,1
  t(5)
  m.combat.stop=0;t()
end
assert(s.heart('nahida')==1 and s.heart('keqing')==0)

-- End-of-board totals for local side 1 from 3784, rounds 25 and 31.
-- Model continuous manual input, no extra skill bonus, non-pulse reactions.
for _,target in ipairs(cfg.QUICK.skillRoles) do
  local account,engine,model,step=trial()
  assert(account.prefer(target))
  for _,totals in ipairs{{353,24,883,180,43},{312,22,1032,116,43}} do
    local secs,rows,damage,healing,events=table.unpack(totals)
    local board=model.combat.boards[1]
    for second=1,secs do
      if second%10==1 then engine.input('rot') end
      if second==secs then
        board.cleared=(board.cleared or 0)+rows
        board.damage=(board.damage or 0)+damage
        board.healing=(board.healing or 0)+healing
      end
      if second<=events then
        E.fx(model.combat,'reaction',1,.8,{owner=1,icon=E.REACTIONS[1].icon})
      end
      step(4)
    end
  end
  assert(account.heart(target)==60,target..' '..account.heart(target))
  for _,id in ipairs(cfg.QUICK.skillRoles) do
    if id~=target then assert(account.heart(id)==0) end
  end
end

local chain,earn,game,step=trial()
assert(chain.add('keqing',100) and chain.unlock('keqing') and not chain.prefer('keqing'))
assert(chain.add('nahida',99) and chain.add('columbina',100) and not chain.prefer('columbina'))
earn.input('rot')
game.combat.boards[1].cleared=5
step()
assert(chain.heart('nahida')==100 and chain.favorite()=='ganyu' and chain.heart('ganyu')==0)
game.combat.boards[1].cleared=10
step()
assert(chain.heart('ganyu')==1 and chain.add('ganyu',99) and not chain.favorite())
assert(chain.unlock('nahida') and not chain.favorite())
assert(w.add('ganyu',99) and w.favorite()=='nahida')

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
