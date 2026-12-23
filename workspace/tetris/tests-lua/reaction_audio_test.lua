local el=require('lua.tetris.core_element')
local audio=require('lua.tetris.audio')
-- Confirmed tetris-reactions snapshot. The web profile may subsequently contain a draft.
local ids={vapor=10033,melt=50039,freeze=50011,shatter=40165,overload=40140,
  conduct=40262,charged=40386,swirl=40422,crystal=30108,burn=10057,
  quicken=40441,aggravate=40122,spread=40257,bloom=40450,hyper=30130,burgeon=40248}
local frame,out=1,{}
local engine=audio.new{frameOf=function() return frame end,
  game={PlayAudio2D=function(id) out[#out+1]=id end}}
local sample=audio.reactionCues(el,engine.play)
local a={combat=el.new({})}
local function tick(dt)
  frame=frame+1
  sample(a,dt or .02)
end
local seen,types,n={},{},0
local function emit(p)
  return el.fx(a.combat,'reaction',1,1.18,{icon=p.icon,variant=p.variant,owner=1})
end
tick()
for _,group in ipairs({el.REACTIONS,el.EXTRAS}) do
  for _,p in ipairs(group) do
    tick(1.1)
    types[p.kind]=p
    assert(ids[p.kind])
    emit(p)
    tick()
    tick()
    n=n+1
    assert(#out==n and out[n]==ids[p.kind],p.label)
    seen[p.kind]=true
  end
end
local used={}
for kind,id in pairs(ids) do
  assert(seen[kind] and not used[id],kind)
  used[id]=kind
end
assert(n==22)

-- A busy frame delays the first cue. A shared clip plays once for both cells.
tick(1)
emit(types.overload)
emit(types.overload)
emit(types.vapor)
assert(engine.play(audio.SFX.lock))
sample(a,.01)
assert(#out==n+1 and out[#out]==audio.SFX.lock)
tick()
assert(out[#out]==ids.overload)
tick(.12)
assert(#out==n+2)
tick(.05)
assert(#out==n+3 and out[#out]==ids.vapor)
tick(1)
emit(types.charged).pulse=true
emit(types.freeze).age=.6
el.fx(a.combat,'hit',1,.6,{amount=30})
tick()
assert(#out==n+3)
-- Pause drops pending cues. A spectator hears only events after the first snapshot.
emit(types.freeze)
emit(types.shatter)
tick()
assert(#out==n+4 and out[#out]==ids.freeze)
sample(nil)
tick(.2)
tick(.2)
a={combat=el.new({}),spectator=true}
emit(types.melt)
tick()
tick(.5)
assert(#out==n+4)
emit(types.swirl).air=true
emit(types.spread)
tick()
tick(.5)
assert(#out==n+5 and out[#out]==ids.swirl)
-- The room host supplies a freshly copied combat snapshot on every tick.
local host=el.new({})
local function hostTick(round)
  frame=frame+1
  sample({combat=el.snapshot(host)},.2,{id=11,round=round})
end
hostTick(1)
el.fx(host,'reaction',1,1.18,{icon=types.charged.icon,owner=2})
hostTick(1)
hostTick(1)
assert(#out==n+6 and out[#out]==ids.charged)
el.fx(host,'reaction',1,1.18,{icon=types.vapor.icon,owner=2})
hostTick(2)
hostTick(2)
assert(#out==n+6)
print('reaction audio: 17 pairs + 5 follow-ups, frame gate, chain, expiry and re-entry OK')
