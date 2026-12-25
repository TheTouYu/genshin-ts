-- Single-player rules experiment. Replays deliver only player commands.
-- m = tap, M = charged release, 1-4 = party slots. Other letters are keyboard keys.
local d='tools/tide-p0/'
local t=dofile(d..'probe.lua')
local function play(str) return t.replay(str,nil,1) end
local raw,ice,burst,rev=play('X'),play('mX'),play('3m4m'),play('4m3m')
assert(raw.saved==0 and raw:top(4)==14)
assert(ice.saved==1 and ice:top(4)==19 and ice.skills.types.shatter==1)
assert(burst.saved==1 and burst.count==0 and not burst:top(4) and burst.skills.types.hyper==1)
assert(rev.saved==0 and rev.count==0 and rev:top(4)==16)
print('opening raw ice grass-first thunder-first',raw.saved,ice.saved,burst.saved,rev.saved)
local i,ii=play(''),play('WW')
local a,b=i.ab.ghost(i.f,1),ii.ab.ghost(ii.f,1)
local function mask(p)
 local m={}
 for _,v in ipairs(p.cells) do m[#m+1]=32*v.row+v.col end
 table.sort(m);return table.concat(m,'-')
end
assert(mask(a)==mask(b) and i:aim()==4 and ii:aim()==7)
assert(play('WWmX').saved==0)
print('same landing footprint, different aim',i:aim(),(ii:aim()))
for _,delay in ipairs{0,6.6} do
 local v=play('D')
 v:step(delay);v.skills:press('attack');v:step(1.01)
 local n=#v.skills:preview(true)
 local tier=v.skills.tier
 v.skills:release('attack')
 print('archer height',delay,tier,n,v.broken,v:top(5))
 if delay==0 then assert(tier==2 and n==6 and v.broken==5)
 else assert(tier==1 and n==4 and v.broken==3) end
end
local t1,t2=play('2E3E4M'),play('3E2E4M')
assert(t1.saved==0 and t2.saved==1 and t2.broken>t1.broken)
print('reverse fields',t1.saved,t1.broken,t2.saved,t2.broken)
local path='3m4mWAAXDDD3m4mWWWAAXAAA3m4mWDDDD'
local hit,miss=play(path..'DX'),play(path..'X')
assert(hit.saved==3 and miss.saved==2 and hit.caught==1 and miss.caught==0)
print('shift right vs stay',hit.caught,miss.caught)
local v=play('2E3X')
assert(v.hero==1 and v.skills.rain==2)
local field=v.skills.cloud[2]
assert(v.E.at(v.b,v:top(field),field,6))
local q=play('4EDDE')
assert(q:aim()==4 and not q.skills.wedge)
local g=play('F')
assert(g.g.heldPiece and g.p.name=='T')
g:step(15);assert(g.count>0)
print('persistent rain, wedge return, reserve and gravity passed')
local keys='3m4mWAAXDDD3m4mWWWAAXAAA3m4mWDDDDDXA4mWXAA2E3m4mDX4QAAA3E2m4mDDDXDDDDD1M4EE1EWAAAAAAAAXDDD1MWX3Q1QD2E3m4mXD3E2m4mWWWDDDX2QDD4mWAAAAAX4QDD1M4EE1EWDX3m4mWDXAA2E3m4mWAAXDD3E2m4mWAAAAXDD4mAAAAXDDD4mWAAX4QDDD2E3m4mWDX3Q1QD4mWAAXDDD4mWAAAAXDDD4mWAAXDD2E3m4mAX2Q4QD3E2m4m'
local w=play(keys)
assert(w.status=='win' and w.count==22 and w.saved==14 and w.caught==6 and w.skills.bursts==10)
local gone=t.replay(keys,{m=true,M=true,E=true,Q=true},1)
assert(gone.status=='loss' and gone.count==6)
print('reference route',w.status,w.saved,w.count,w.skills.reactions,w.skills.bursts)
for slot=1,4 do
 local v=t.new(1);local active=1
 for k in keys:gmatch('.') do
  if k:match('%d') then active=tonumber(k) end
  t.execute(v,k,active==slot and k:match('[mMEQ]'))
  if v.status~='play' then break end
 end
 print('mute kit in slot',slot,v.status,v.saved,v.count,v.hp)
end
local alt='WDDDDXWDDDDXDDXDDXAAAAXWWAXWXWWWAXAAXWDDXWAAAAAXAAXDDDDXWAAXWWWDDDDDXAAAAXWDDDXWDDDXWWAAA2QXWDXWDDD4QXDDXWAA2EXWWD1mXDXWWWDDDD2QXWWDDDDEXXA4QXWDDDD1mXWWWAAAXAAA2EXWAAAQXAX'
local other=play(alt)
assert(other.status=='win' and other.saved==14 and other.count==34 and other.lines==9 and other.caught==10)
local slow,_,_,slowInputs=t.play(1,'team',3.5)
assert(slow.status=='win' and slow.count==24 and slow.saved==14 and math.floor(slow.time)==117)
local function same(g,inputs,seed)
 local clone=t.replay(inputs,nil,seed,true)
 for _,k in ipairs{'status','time','count','saved','hp','caught','lines','hero'} do
  assert(clone[k]==g[k],'replay differs at '..seed..' '..k)
 end
end
same(slow,slowInputs,1)
print('relay and deliberate',other.count,other.lines,slow.count,slow.time)
if arg[1]=='--sweep' then
 for seed=1,12 do
  for _,mode in ipairs({'plain','ice','roots','team'}) do
   local g,seq,empty,inputs=t.play(seed,mode)
   same(g,inputs,seed)
   print(seed,mode,g.status,g.count,g.saved,g.lines,g.hp,g.caught,g.skills.bursts,empty)
   if mode=='team' then
    local v=t.replay(seq,{m=true,M=true,E=true,Q=true},seed)
    print(seed,'stripped',v.status,v.count,v.saved,v.lines,v.hp,v.caught,v.skills.bursts)
    local z=t.replay(inputs,{m=true,M=true,E=true,Q=true},seed,true)
    print(seed,'timed',z.status,z.count,z.saved,z.lines,z.hp,z.caught,z.skills.bursts)
    if g.status=='win' then assert(z.status~='win','check kit dependency at seed '..seed) end
   end
  end
 end
end
print('all assertions passed')
