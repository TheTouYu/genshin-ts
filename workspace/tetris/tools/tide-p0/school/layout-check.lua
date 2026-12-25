local d='tools/tide-p0/'
for _,name in ipairs{'skills','rules','chapter','actions'} do
 package.preload['lua/tetris/ad_'..name]=function()
  return dofile(d..((name=='skills' or name=='rules') and '' or 'school/')..name..'.lua')
 end
end
local C=require('lua/tetris/ad_chapter')
local A=require('lua/tetris/ad_actions')
local edit=dofile(d..'school/layout.lua')
local choice=dofile('../../frameworks/qxqy-ui/lua/qxqy_ui/choice.lua')
local report=print;print=function()end
local function assess(line)
 if line then edit(C,line) end
 local routes={}
 local counts=choice.measure({1,2,3,4,5,6,7},function(x)
  local g=C.create(2)
  local move=x<4 and 'left' or 'right'
  for _=1,math.abs(x-4)do A.press(g,move);g:step(.07);A.sync(g)end
  local col=C.target(g,6)
  assert(col and g:aim()==x,'invalid entry')
  local predicted=C.linkReward(g,col)
  A.press(g,'skill');g:step(.1);A.sync(g)
  if g.status=='win' then
   assert(g.lesson.cue.score(g)==g.saved)
   local input=(x<4 and 'A' or 'D'):rep(math.abs(x-4))..'E'
   routes[#routes+1]=input..'='..g.saved
  else assert(g.status=='play' and g.progress==0) end
  return predicted and #predicted,g.status=='win' and g.saved or nil
 end,2)
 report(line or 'base',table.concat(routes,'  '))
 return counts
end
if arg[1] then assess(arg[1])
else
 local a=assess()
 local b=assess('**w.......')
 assert(choice.reversal(a,b))
 assert(a[1]==0 and a[2]==1 and a[3]==2)
 assert(b[1]==2 and b[2]==1 and b[3]==0)
 for _,bad in ipairs{'fw**......','..........','ww**......','w....**...','w**.......','..w.*....','***w......'}do
  assert(not pcall(assess,bad),'accepted invalid or degenerate arrangement '..bad)
 end
 report('PASS: solution reversed, seven malformed or choice-free arrangements rejected')
end
