local d='tools/tide-p0/'
for _,name in ipairs{'skills','rules','chapter','actions'} do
 package.preload['lua/tetris/ad_'..name]=function()
  return dofile(d..((name=='skills' or name=='rules') and '' or 'school/')..name..'.lua')
 end
end
local C=require('lua/tetris/ad_chapter')
local A=require('lua/tetris/ad_actions')
local report=print;print=function()end
local B=dofile(d..'school/garden-bank.lua')
local install=dofile(d..'school/garden.lua')
install(C,B,0,false)
local function play(n,seq)
 local g=C.create(n)
 for c in seq:gmatch('.') do
  assert(g.status=='play','early win '..seq)
  if c=='m' then A.press(g,'attack');g:step(.05);A.release(g,'attack')
  else A.press(g,({A='left',D='right',E='skill',X='hard'})[c]) end
  g:step(c=='X' and .55 or .08);A.sync(g)
 end
 return g
end
for i,path in ipairs{'mAAm','AE','DXAAX','DmDDm','AAAE','EAAAm'} do
 local g=play(i,path)
 assert(g.status=='win',i..' '..g.status..' '..g.progress)
 report(i,g.lesson.title,path,g.progress,g.saved)
end
assert(play(6,'mAAAE').saved==0 and play(6,'AAAmDDDE').saved==2)
assert(play(6,'E').progress==1 and play(6,'m').progress==1)
local tested,seen,days,profile=0,{},{},{}
local rows=B.catalog()
for i,r in ipairs(rows)do
 assert(not seen[r.line]);seen[r.line]=true
 local j=(i*53)%#rows+1;assert(not days[j]);days[j]=true
 B.deal(r.line,C.list[7])
 local a,b=r.best,r.other
 profile[table.concat({a.shot-a.skill,b.shot-b.skill,b.score},'/')]=true
 for _,route in ipairs{a,b}do
  for _,seq in ipairs{route.first,route.reverse} do
   local g=play(7,seq)
   assert(g.status=='win' and g.progress==2 and g.saved==route.score,
    r.line..' '..seq..' got '..g.status..' '..g.progress..' '..g.saved..' expected '..route.score)
   tested=tested+1
  end
 end
 if arg[1]=='--list' then report(i,r.line,a.first,a.reverse,a.score,b.first,b.reverse,b.score) end
end
local n=0;for _ in pairs(profile)do n=n+1 end
assert(#rows==134 and tested==4*#rows)
local awards=0;print=function(s)if s:find('garden/reward')then awards=awards+1 end end
C.award();C.award();assert(awards==1 and C.look)
report('PASS',#rows,'patterns',tested,'real paths',n,'relative movement signatures',C.daily.line,C.daily.best.first)
