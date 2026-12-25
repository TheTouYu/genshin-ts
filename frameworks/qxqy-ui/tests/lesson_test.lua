local root=os.getenv('QxqyUiRoot') or '.'
local M=dofile(root..'/lua/qxqy_ui/lesson.lua')
local function make()
 local g={score=0}
 return M.new({read=function(v)return v.score end,goal=2,life=.85,release=.72,recover=1.1,rescue=3.8},g),g
end
local function near(a,b)assert(math.abs(a-b)<1e-6)end
for _,fps in ipairs{15,30,60,120} do
 local l,g=make()
 for i=1,5*fps do l:step(1/fps) end
 assert(l:phase()=='show' and not l:observe(g) and l.events==0)
 l:deny()
 assert(l:phase()=='retry' and l.misses==1 and l.value==0)
 g.score=1
 assert(l:observe(g,5,6) and not l:observe(g))
 assert(l:phase()=='confirm' and l.signals[1].x==5)
 for i=1,fps*3/5 do l:step(1/fps) end
 assert(l:landed(.61)==0)
 near(M.out(M.span(l.age,.1,1)),.875)
 for i=1,fps*2/5 do l:step(1/fps) end
 assert(l:phase()=='try' and l:landed(.61)==1 and #l.signals==0)
 l:attempt()
 l:step(3.79);assert(l:phase()=='try')
 l:step(.02);assert(l:phase()=='hint')
 l:attempt();assert(l:phase()=='try')
 l:deny();l:step(1.2);assert(l:phase()=='hint')
 g.score=2;assert(l:observe(g,2,3) and l:phase()=='done')
 g.score=0;assert(not pcall(function() l:observe(g) end))
end
-- A second harvest before the first has arrived must not skip a digit.
local l,g=make()
g.score=1;l:observe(g);l:step(.1)
g.score=2;l:observe(g);assert(l:landed(.61)==0)
l:step(.55);assert(l:landed(.61)==1)
l:step(.1);assert(l:landed(.61)==2)
l:step(10);assert(#l.signals==0 and l:phase()=='done')
assert(M.span(0,.2,.4)==0 and M.span(1,.2,.4)==1)
local x,y=M.arc(.5,0,10,20,20,4)
near(x,14);near(y,15);near(M.pop(0),0);near(M.pop(1),1)
print('lesson: pass real progress, error recovery, two rapid awards, 15/30/60/120 Hz')
