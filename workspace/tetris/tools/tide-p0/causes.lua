-- Match each narration to the terminal event, not to the most recent input.
-- Real engine calls only. Observers forward each call exactly once.
local t=dofile('tools/tide-p0/probe.lua')
local function terminal(seed,mode)
 local direct,_,_,keys=t.play(seed,mode)
 local g=t.new(seed)
 local api=g.arena._combat
 local spawn,rescue=g.ab.spawn,api.rescue
 local prior,seen
 g.ab.spawn=function(...)
  local piece,why=spawn(...)
  prior=why
  return piece,why
 end
 api.rescue=function(c,i)
  local hp=c.boards[i].hp
  local ok=rescue(c,i)
  if i==1 then
   assert(prior=='stack')
   seen={wave=g.wave,before=hp,after=c.boards[i].hp,time=g.time}
  end
  return ok
 end
 for _,k in ipairs(keys) do
  if type(k)=='number' then g:step(k) else t.execute(g,k) end
 end
 for _,k in ipairs{'reason','status','saved','hp','wave','losses','count','time'} do assert(g[k]==direct[k],k) end
 return g,seen
end
local g,last=terminal(6,'team')
assert(g.status=='loss' and g.count==33 and g.wave==11 and g.hp==0)
assert(last.time==g.time and last.before==330 and last.after==0 and last.wave==g.wave)
assert(g.reason=='堆到顶端，生命耗尽',g.reason)
assert(g.fatal and g.fatal.source=='spawn' and g.fatal.cost==330)
local dry=terminal(5,'team')
assert(dry.reason=='潮水把岩层推到了顶端' and dry.hp==1000 and not dry.fatal)
local wet,earlier=terminal(23,'plain')
assert(earlier.after==65 and earlier.wave==6 and earlier.time<wet.time)
assert(wet.wave==7 and wet.hp==0 and wet.reason=='潮水耗尽了生命')
assert(wet.fatal.source=='tide' and wet.fatal.cost==65)
local both=terminal(2,'plain')
assert(both.wave==8 and both.hp==0 and both.reason=='潮水把岩层推到了顶端')
assert(both.fatal.source=='tide' and both.fatal.cost==65)
print('PASS causes: fatal spawn 330, full-health rise, later tide 65, concurrent rise + tide')
