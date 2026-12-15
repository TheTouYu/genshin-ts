-- Real render + mocked platform. Reused hits must dispatch the CURRENT row.
local function module(id) return dofile('lua/tetris/' .. id .. '.lua') end
local p = module('platform').new { mock = true }
local r = module('render').new { platform=p, layers=module('view_layers') }
local calls, count, epoch, moves = {}, 0, 0, {}
local view = module('session_view').new { render=r, suspend=function() count=count+1 end,
  resume=function() count=count-1 end, log=print, epoch=function() return epoch end,
  window=function(on,x) moves[#moves+1]=on and x or 'off' end }
local function draw(name, who, modal, window)
  view.draw(name, {{key='test', layer='touch', tpl='hit', hitId=who,
    size={100,48}, pos={0,0}, cursor={"CursorClick"},
    on={CursorClick=function() calls[#calls+1]=who end}}}, modal, window)
end
draw('notice',1,false)
assert(count==0 and r.live()==1)
draw('room',2,true)
local h=r.ctl('test')
h.__cursors.CursorClick()
draw('room',3,true)
assert(h==r.ctl('test'))
h.__cursors.CursorClick()
assert(calls[1]==2 and calls[2]==3 and #calls==2)
draw('guide',4,true)
h.__cursors.CursorClick()
assert(#calls==2 and count==1)
view.draw(nil,{},false)
assert(count==0 and r.live()==0)
draw('invite',5,false)
local stale = r.ctl('test')
epoch=1
draw('invite',6,false)
assert(stale ~= r.ctl('test') and count==0)
stale.__cursors.CursorClick()
assert(#calls==2)
r.ctl('test').__cursors.CursorClick()
assert(calls[3]==6)
draw('room.home',7,true,-460)
draw('room.team',8,true,-460)
draw('room.team',8,true,-510)
assert(count==1 and view.windowed() and #moves==2 and moves[1]==-460 and moves[2]==-510)
draw('guide',9,true)
assert(count==1 and not view.windowed() and moves[3]=='off')
view.draw(nil,{},false)
assert(count==0 and r.live()==0 and #moves==3)
print('session_view: notice, reused hit, stale hit and modal switch PASS')
