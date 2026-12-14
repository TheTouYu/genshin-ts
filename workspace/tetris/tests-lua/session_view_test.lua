-- Real render + mocked platform. Reused hits must dispatch the CURRENT row.
local function module(id) return dofile('lua/tetris/' .. id .. '.lua') end
local p = module('platform').new { mock = true }
local r = module('render').new { platform=p, layers=module('view_layers') }
local calls, count = {}, 0
local view = module('session_view').new { render=r, suspend=function() count=count+1 end,
  resume=function() count=count-1 end, log=print }
local function draw(name, who, modal)
  view.draw(name, {{key='test', layer='touch', tpl='hit', hitId=who,
    size={100,48}, pos={0,0}, cursor={"CursorClick"},
    on={CursorClick=function() calls[#calls+1]=who end}}}, modal)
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
print('session_view: notice, reused hit, stale hit and modal switch PASS')
