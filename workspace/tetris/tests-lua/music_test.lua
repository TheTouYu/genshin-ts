-- Per-client playlist clock and dispatch. No engine or audio backend needed.
local M=dofile('lua/tetris/core_music.lua')
local tracks=dofile('lua/tetris/music_catalog.lua')
local view=dofile('lua/tetris/view_quick_music.lua')
local t,pid,events,result=0,0,{},true
local function send(kind,id,ms,step)
  assert(kind==57)
  events[#events+1]={id,ms,step}
  if result=='error' then error('network unavailable') end
  return result
end
local function player(list)
  return M.new(list,send,function() return pid end,function() return t end)
end
local function last(k,e)
  assert(#events==k,'expected '..k..' packets, got '..#events)
  assert(events[k][1]==(e and e.id or 0))
  assert(events[k][2]==(e and e.ms or 0))
end
local ids={}
for _,e in ipairs(tracks) do
  assert(e.id>0 and not ids[e.id] and #e.title>0 and e.ms>0)
  ids[e.id]=true
end
assert(#tracks>0)
local p=player(tracks)
local q={panel='music',page='more',music=p}
local function action(k) p.action(q,k) end
local function key(a) p.key(q,a,a=='ok',action) end
for _,bad in ipairs({0,-1,17}) do pid=bad; p.tick() end
assert(#events==0 and p.status=='waiting')
pid=3
p.tick()
last(1,tracks[1])
assert(p.current==1 and p.status=='playing')
local s=p.stamp()
t=1
p.tick()
assert(s~=p.stamp() and p.elapsed()==1)
for i,e in ipairs(tracks) do
  local finish=0
  for j=1,i do finish=finish+tracks[j].ms/1000 end
  t=finish-0.01
  p.tick()
  last(i,e)
  t=finish
  p.tick()
  last(i+1,tracks[i%#tracks+1])
end
t=t+10000
p.tick()
p.tick()
last(#tracks+2,tracks[1%#tracks+1])

-- Six synthetic tracks exercise partial pages without depending on the
-- current provisional catalog size or order.
local list={}
for i=1,6 do list[i]={id=10000+i,ms=10000+i*1000,title='音轨'..i} end
events,p={},player(list)
q.music=p
p.tick()
p.open(q)
action('music3')
last(2,list[3])
action('music3') -- active row is idempotent
last(2,list[3])
t=t+12
p.tick()
last(2,list[3])
key('right')
last(3,list[4])
key('soft')
assert(p.page==2 and q.panelIndex==1)
key('ok')
last(4,list[5])
action('music4') -- no such row on the last page
last(4,list[5])
action('musicNext')
last(5,list[6])
action('musicNext')
last(6,list[1])
key('rot')
assert(p.page==2 and q.panelIndex==2)
action('musicPrevPage')
assert(p.page==1 and q.panelIndex==1)
action('musicNextPage')
assert(p.page==2 and q.panelIndex==1)
q.hover='music2'
key('ok')
last(7,list[6])
key('hold')
last(8,nil)
t=t+999
p.tick()
assert(p.status=='stopped' and p.elapsed()==0)
last(8,nil)
action('musicStop')
last(9,list[6])
key('back')
assert(not q.panel and not q.hover and q.page=='more')
t=t+16
p.tick()
last(10,list[1])

-- A rejected or throwing send does not advance the selected track.
result=false
action('musicNext')
last(11,list[2])
assert(p.status=='retry' and p.current==1)
result='error'
p.tick()
last(11,list[2])
t=t+1
p.tick()
last(12,list[2])
result=true
t=t+1
p.tick()
last(12,list[2])
t=t+1
p.tick()
last(13,list[2])
assert(p.status=='playing' and p.current==2)
-- A stop while waiting for the seat supersedes an automatic start.
pid=0
action('musicStop')
last(13,list[2])
pid=4
p.tick()
last(14,nil)
assert(p.status=='stopped')

local noop=function() end
local buttons,labels={},{}
local v={T={cardFrame=noop,flourish=noop,round=noop,diamond=noop},rect=noop,pill=noop,
  text=function(k,x,y,w,value) labels[k]=value end,
  hit=function(k) buttons[k]=true end,
  button=function(k,x,y,w,h,label) buttons[k]=label end}
local env={config={QUICK={teal=1,gold=2,paper=3,ink=4}}}
p.open(q)
view.draw(q,env,v)
assert(buttons.musicStop=='重新播放' and labels.musicModeText=='已停止')
assert(buttons.musicNext and buttons.music4 and buttons.dismiss)
action('musicStop')
action('musicNextPage')
v.pc=true
buttons,labels={},{}
view.draw(q,env,v)
assert(buttons.musicStop=='停止' and labels.musicModeText=='顺序播放')
assert(labels.musicPage=='2 / 2' and buttons.musicPrevPage and buttons.musicNextPage)
assert(buttons.music2 and not buttons.music3 and not buttons.music4)
assert(labels.musicCurrent==list[2].title and labels.musicClock=='0:00 / 0:12')

-- Exercise the actual room envelope, preserving every non-music bit. A new
-- track needs an archive key even if its place in the playlist changes.
local room=dofile('lua/tetris/core_room.lua')
local function full()
  return {flags=0x3fffffff,found=0x1ffff81f,read=0x1fffffff,order=0x3fffffff}
end
local function boot()
  return M.new(tracks,send,function() return pid end,function() return t end,nil,true)
end
local function decode(d)
  local z=room.pkt(pid,1,71,d.flags,d.found,d.read,d.order,pid,55,0)
  local profile,id,step=M.split{flags=z.a,found=z.b,read=z.c,order=z.d}
  for k,value in pairs(full()) do assert(profile[k]==value,k) end
  return id,step
end
local cases=0
assert(decode(full())==nil)
for i,track in ipairs(tracks) do
  assert(track.ms<=63*5000)
  for step=0,63 do
    if step==63 or step*5000<track.ms then
      events={}
      local player=boot()
      player.tick()
      assert(#events==0)
      local id,saved=decode(M.join(full(),track.id,step))
      assert(id==track.id and saved==step)
      player.restore(id,saved)
      assert(player.current==i and #events==1)
      if step==63 then
        assert(player.status=='stopped' and events[1][1]==0)
      else
        last(1,track)
        assert(events[1][3]==step and player.elapsed()==step*5)
      end
      local again,pos=decode(player.pack(full()))
      assert(again==id and pos==step)
      player.restore(tracks[1].id,0)
      assert(#events==1)
      cases=cases+1
    end
  end
end
events,p={},boot()
p.restore(tracks[#tracks].id,(tracks[#tracks].ms-1)//5000)
t=t+5
p.tick()
last(2,tracks[1])
events,p={},boot()
p.tick()
t=t+5
p.tick()
last(1,tracks[1])
p.restore(tracks[2].id,2)
last(2,tracks[2])
assert(p.elapsed()==10)
events,p={},boot()
p.theme('keqing')
p.restore(tracks[1].id,0)
p.theme('keqing')
assert(#events==1 and events[1][1]==10167)
p.action(q,'musicStop')
p.theme('keqing')
assert(#events==3 and events[3][1]==10167)
-- The narrow roster rail must accommodate every name, even with the mobile
-- minimum font and the host's four-pixel text inset.
v.text=function(k,x,y,w,name,font)
  if k~='nowPlaying' then return end
  for _,scale in ipairs{.8,1,1.2} do
    local px=math.max(11,math.floor(font*scale))
    assert(px*utf8.len(name)<=math.floor(w*scale)-4,name)
  end
end
q.music,q.arena=p,{boards={{},{}}}
for i in ipairs(tracks) do
  p.current=i
  for _,page in ipairs{'home','roster','arena','vote'} do view.mini(q,env,v,page) end
end
print('music: clock, controls, retry, themes, archive round trips',cases)
