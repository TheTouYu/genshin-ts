-- Two terminal decisions in the original 14-star experiment. This script sends
-- player inputs and time only. No state mutation, lesson shortcuts or device saves.
local t=dofile('tools/tide-p0/probe.lua')
local cases={
 {seed=5,turn=16,phase='aim',key='Q',stars=13,hp=1000,reason='潮水把岩层推到了顶端',finish=17,life=650},
 {seed=6,turn=33,phase='drop',key='D',stars=11,hp=0,reason='潮水耗尽了生命',finish=38,life=724},
}
local function same(a,b)
 for _,k in ipairs{'status','reason','count','time','saved','hp','lines','caught','wave','hero'} do
  assert(a[k]==b[k],k)
 end
end
local function run(c,wait,normal)
 local d={turn=c.turn,phase=c.phase,key=c.key,wait=wait}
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
 else
  assert(state.status=='play' and g.status=='win' and g.count==c.finish and g.saved==14 and g.hp==c.life)
 end
 return d,g,state
end
for _,c in ipairs(cases) do
 local base,_,_,normal=t.play(c.seed,'team')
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
