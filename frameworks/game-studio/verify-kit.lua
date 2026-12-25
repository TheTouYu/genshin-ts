-- @status: active (2026-12-25; contracts run against the actual extracted sources)
-- No real player, engine calls, audio data or map writes.
local function module(name) return dofile('kit/reuse/'..name..'.lua') end
local tests={}
function tests.music()
  local P=module('core_music')
  assert(module('view_quick_music'))
  local now,events=0,{}
  local function player(seat)
    return P.new({{id=10161,ms=40000},{id=10122,ms=40000}},
      function(k,id,ms,step)
        assert(k==57)
        events[seat]={id,ms,step}
        return true
      end,function()return seat end,function()return now end)
  end
  local a,b=player(1),player(2)
  a.tick() b.tick() b.next()
  now=11
  local data=a.pack({flags=0,found=0,read=0,order=0})
  local _,id,step=P.split(data)
  assert(id==10161 and step==2 and events[2][1]==10122)
  player(1).restore(id,step)
  assert(events[1][3]==2 and events[2][3]==0)
end
function tests.save()
  local sent,t={},0
  local sync,receive=module('core_discovery').storage(function(k)sent[#sent+1]=k end,
    function()return 2 end,function()return t end)
  local data={flags=1,found=0,read=0,order=0}
  sync(data)
  assert(sent[1]==55)
  local pkt={kind=71,e=1,f=55,a=0,b=0,c=0,d=0}
  receive(pkt)
  assert(not sync(data))
  pkt.e=2
  receive(pkt)
  assert(sync(data).flags==0)
  t=1
  sync(data)
  assert(sent[2]==56)
  pkt.f=56 pkt.a=1
  receive(pkt)
  t=5
  sync(data) sync(data)
  assert(#sent==2)
end
function tests.sfx()
  local n,t=0,1
  local s=module('audio').new{game={PlayAudio2D=function()n=n+1 end},frameOf=function()return t end}
  assert(s.play(1) and not s.play(1))
  t=2
  assert(s.play(1) and n==2)
end
function tests.collection()
  local w=module('core_wallpaper').new({})
  assert(module('core_affinity').new)
  local key=w.entries[2].id
  assert(not w.choose(key) and w.add(key,100) and w.unlock(key) and w.choose(key))
  assert(not w.unlock(key))
end
function tests.wall()
  local n,m,ids=0,0,{}
  local step=module('view_panorama_fx').build('keqing',function(id)ids[id]=true n=n+1 end)
  local count=n
  for frame=1,30 do step(frame/30,function(id)assert(ids[id]) m=m+1 end) end
  assert(count>0 and m>0 and n==count)
end
local here=arg[0]:match('^(.*[/\\])') or ''
local battle=assert(loadfile(here..'battle.lua'))(arg[1]=='--icons' and arg[2] or nil)
if arg[1]=='--icons' then battle.index(true);return end
for id,test in pairs(battle.tests) do assert(not tests[id]);tests[id]=test end
for _,id in ipairs(arg)do assert(tests[id],id)() print('PASS',id) end
