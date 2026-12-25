-- Two terminal decisions in the original 14-star experiment. This script sends
-- player inputs and time only. No state mutation, lesson shortcuts or device saves.
local t=dofile('tools/tide-p0/probe.lua')
local cases={
 {seed=5,turn=16,phase='aim',key='Q',stars=13,hp=1000,reason='潮水把岩层推到了顶端',finish=17,life=650},
 {seed=6,turn=33,phase='drop',key='D',stars=11,hp=0,reason='堆到顶端，生命耗尽',finish=38,life=724},
}
local function same(a,b)
 for _,k in ipairs{'status','reason','count','time','saved','hp','lines','caught','wave','hero'} do
  assert(a[k]==b[k],k)
 end
end
local function run(c,wait,normal,key)
 local d={turn=c.turn,phase=c.phase,key=key or c.key,wait=wait}
 local g,_,_,timeline=t.play(c.seed,'team',nil,d)
 assert(d.before and d.before.piece==c.turn-1)
 assert(d.index and timeline[d.index]==(wait and .1 or d.key))
 for i=1,d.index-1 do assert(normal[i]==timeline[i],'prefix changed') end
 same(g,t.replay(timeline,nil,c.seed,true))
 -- Preserve even the original suffix up to the terminal drop. Only after
 -- checking that drop use the policy's adaptive continuation for the win.
 local strict={table.unpack(normal)}
 table.insert(strict,d.index,timeline[d.index])
 local state=t.replay(strict,nil,c.seed,true)
 assert(state.count==c.turn)
 if wait then
  assert(state.status=='loss' and state.reason==c.reason)
  same(g,state)
 elseif d.key==c.key then
  assert(state.status=='play' and g.status=='win' and g.count==c.finish and g.saved==14 and g.hp==c.life)
 else
  assert(state.status=='loss' and state.reason==c.reason and g.status=='loss')
 end
 return d,g,state
end
-- The review page offers only these matched inputs. Snapshot immediately
-- after the inserted command, before playing the unchanged suffix.
local function choices(c,normal)
 local index,clock
 for _,k in ipairs{'wait','Q','D','W'} do
  local skip=k=='wait'
  local d,policy,fixed=run(c,skip,normal,skip and c.key or k)
  index=index or d.index;clock=clock or d.after.time
  assert(d.index==index and d.after.time==clock)
  local input={table.unpack(normal,1,d.index-1)}
  input[#input+1]=skip and .1 or k
  local at=t.replay(input,nil,c.seed,true)
  assert(at.time==clock and at:aim()==d.after.aim and at.status=='play')
  local room={}
  for x=1,10 do room[x]=(at:top(x) or 21)-1 end
  local drop=at.ab.dropRows(at.f,1)
  local cols=at:profile()
  if c.seed==6 then
   assert(normal[d.index]=='X' and d.index==#normal)
   assert(at.wave==11 and fixed.wave==11 and at.losses==fixed.losses)
   if k=='W' or k=='D' then assert(at:aim()==6) end
   if k=='D' then
    assert(drop==5 and fixed.hp==330 and not fixed.fatal)
   else
    assert(drop==0 and fixed.fatal.source=='spawn' and fixed.fatal.cost==330)
   end
  else
   assert(table.concat(normal,'',d.index)=='AAAAX')
   assert(room[7]==(k=='Q' and 7 or 0) and room[8]==(k=='Q' and 2 or 1))
  end
  print('CHOICE',c.seed,c.turn,k,d.index,string.format('%.1f',d.before.time),d.before.hp,d.before.stars,
   d.before.energy,d.after.energy,d.before.aim,d.after.aim,drop,table.concat(room,','),table.concat(cols,','),
   table.concat(normal,'',d.index),fixed.status,fixed.hp,fixed.reason or '-',fixed.fatal and fixed.fatal.source or '-',
   policy.status,policy.count,policy.hp,policy.saved)
 end
end
for _,c in ipairs(cases) do
 local base,_,_,normal=t.play(c.seed,'team')
 if arg[1]=='--choices' then choices(c,normal) end
 assert(base.status=='loss' and base.count==c.turn and base.reason==c.reason and base.saved==c.stars and base.hp==c.hp)
 local p,won,after=run(c,false,normal)
 local z,wait=run(c,true,normal)
 assert(p.index==z.index and p.after.time==z.after.time)
 for k,v in pairs(p.before) do assert(z.before[k]==v,k) end
 if c.key=='Q' then
  assert(p.before.energy==40 and p.after.energy==0 and p.after.bursts==z.after.bursts+1)
 else assert(p.before.aim==5 and p.after.aim==6 and z.after.aim==5) end
 print(string.format('seed=%d turn=%d index=%d at=%.1fs original=%s wait=%.1fs/%s key=%s fixed=%s/%dHP policy=%s/%dpieces/%dstars/%dHP',
    c.seed,c.turn,p.index,p.before.time,base.reason,z.after.time-z.before.time,wait.reason,
    c.key,after.status,after.hp,won.status,won.count,won.saved,won.hp))
end
if arg[1]=='--scan' then
 -- Fixed, explicit search space. 5 + 9 + 9 variants per turn, no claim of optimality.
 for _,c in ipairs(cases) do
  for turn=c.turn,c.turn-3,-1 do
   local won,scanned={},0
   for _,phase in ipairs{'drop','start','aim'} do
    for key in (phase=='drop' and 'WADFG' or 'WADFGmMEQ'):gmatch('.') do
     local d={turn=turn,phase=phase,key=key}
     local g=t.play(c.seed,'team',nil,d)
     assert(d.index)
     if g.status=='win' then won[#won+1]=phase..'/'..key end
     scanned=scanned+1
    end
   end
   assert(scanned==23)
   print(c.seed,turn,#won,scanned,table.concat(won,' '))
  end
 end
end
print('PASS terminal decisions, matched waits, strict suffix and adaptive continuation')
