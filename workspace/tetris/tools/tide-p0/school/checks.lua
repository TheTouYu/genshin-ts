local d='tools/tide-p0/'
for _,name in ipairs{'skills','rules','chapter','actions'} do
 package.preload['lua/tetris/ad_'..name]=function()
  return dofile(d..((name=='skills' or name=='rules') and '' or 'school/')..name..'.lua')
 end
end
local C=require('lua/tetris/ad_chapter')
local A=require('lua/tetris/ad_actions')
local report=print
print=function()end -- Exercise the same entry as the game without printing each action.
local keys={X='hard',A='left',D='right',S='soft',W='rot',F='hold',G='hold2',E='skill',Q='burst',K='dash'}
local function send(g,ch,muted)
 if ch=='m' or ch=='M' then
  if not muted then A.press(g,'attack') end
  g:step(ch=='M' and 1.12 or .05)
  if not muted then A.release(g,'attack') end
 elseif not muted then A.press(g,keys[ch] or 'hero'..ch) end
 g:step(ch=='X' and .55 or .07)
 A.sync(g)
end
local function play(lv,seq,mask)
 local g=C.create(lv)
 for ch in seq:gmatch('.') do send(g,ch,mask and ch:match(mask)) end
 return g
end
local routes={}
for line in io.lines(d..'school/routes.txt') do
 local seq=line:gsub('\r$','')
 assert(seq:match('^[mM1234XADSWFGEQK]+$'),'invalid teaching route')
 routes[#routes+1]=seq
end
assert(#routes==10)
-- Preserve each hold, settle and sync even when the command is silenced.
local masks={'[mM]','[EQ]','[1234]','[mMEQ1234]','[ADX]'}
-- Explicit negative control per lesson. Level 3 teaches placement alone.
local expected={{0,2,2,0,1},{1,0,1,0,0},{2,2,2,2,0},{0,1,0,0,1},{2,0,0,0,0},
 {0,2,2,0,2},{0,2,2,0,1},{0,2,1,0,1},{1,0,1,0,1},{3,1,3,1,3}}
report('lesson','title','baseline','goal','pieces','noAttack','noEQ','noSwitch','noKit','noMove')

for i,seq in ipairs(routes) do
 local g=C.create(i)
 assert(#g.team==({1,1,1,2,2,3,3,4,4,4})[i])
 assert(g.progress==0 and g.status=='play')
 local prefix=play(i,seq:sub(1,-2))
 assert(prefix.status=='play','finished before final input '..i)
 for ch in seq:gmatch('.') do
  local x,y=g:aim()
  assert(#C.hint(g)>0)
  local xx,yy=g:aim()
  assert(x==xx and y==yy,'guide moved the piece')
  send(g,ch)
 end
 assert(g.status=='win' and g.progress==g.lesson.total,i)
 assert(not g.misses,'unexpected failed input '..i)
 assert(i==10 and g.wave==1 or i<10 and g.wave==0)
 local comparisons={}
 for j,mask in ipairs(masks) do
  local variant=play(i,seq,mask)
  comparisons[j]=variant.status..'/'..variant.progress
  local goal=expected[i][j]
  assert(variant.progress==goal and variant.status==(goal==g.progress and 'win' or 'play'),
   'lesson '..i..' mute '..mask..' got '..comparisons[j]..' expected progress '..goal)
 end
 report(i,g.lesson.title,g.status,g.progress,g.count,table.unpack(comparisons))
end
for i=1,4 do
 local g=C.create(i);local y=g.p.y
 g:step(25);assert(g.p.y==y and g.count==0)
end
local first=play(1,'mm')
assert(first.progress==1 and first.skills.uses==0)
assert(not A.press(first,'attack') and first.lastMiss:match('两次'))
assert(not A.press(first,'skill') and first.lastMiss:match('第 2 关'))
assert(not A.press(first,'hero3') and first.lastMiss:match('第 6 关'))
assert(not A.press(first,'burst') and first.lastMiss:match('能量'))
assert(first.hero==1 and first.skills.shots==2)
send(first,'X');assert(first.skills.uses==2 and first.hp==1000)
assert(play(2,'E').progress==0)
assert(play(3,'X').progress==0)
assert(play(4,'mm').progress==0)
assert(play(5,'EXX').progress==0)
assert(play(6,'mm').progress==0)
assert(play(7,'mXDDDmX').progress==1)
local frozen=play(7,'mXDDDm')
assert(C.hint(frozen):find('再射'))
assert(play(8,'m').progress==1)
assert(play(9,'Q').progress==0)
local ice=play(11,'3MMXM')
local sp,uses=ice.skills.stamina,ice.skills.uses
assert(sp==32 and uses==1)
assert(A.press(ice,'attack'));ice:step(1.1)
local cue,valid=A.charge(ice)
assert(not valid and cue:match('32/40'))
assert(not A.release(ice,'attack') and ice.lastMiss:match('40'))
assert(ice.skills.stamina==sp and ice.skills.uses==uses)
send(ice,'X');assert(ice.skills.stamina>=72 and ice.skills.uses==2)
local cancelled=play(6,'')
A.press(cancelled,'attack');cancelled:step(.55);A.release(cancelled,'attack',true)
assert(not cancelled.skills.charging and cancelled.skills.uses==2 and cancelled.lastMiss:match('取消'))
A.press(cancelled,'attack');send(cancelled,'X')
assert(cancelled.lastMiss:match('中断') and cancelled.skills.shots==0)
local wall=play(1,'AAAA')
assert(wall.lastMiss:match('挡住'))
assert(play(1,'FF').lastMiss:match('暂存'))
assert(play(6,'EE').lastMiss:match('冷却'))
local lost=play(1,('X'):rep(14))
assert(lost.status=='loss' and lost.reason:match('堆到顶端') and lost.hp==0)
local noTide=play(10,'E4mAX')
assert(noTide.saved==4 and noTide.wave==0 and noTide.beat==4 and noTide.safe)
local long=play(11,'1m4mWAAXDDD1m4mWWWAAXAAA2E1m4mWAXA4mWWWXAA4mDDDDX4QAAA1E2m4mWWWDDDDDDDDXDDDDD2E1m4mWAAAAAXDDDWWAAAXDDDD1m4mAAAAX3QDDDD1m4mWAX4Q1QDD2E1m4mWDX2Q1QDD4mWWWDDX1QDD1m4mWAX1Q1m4mWDDDDX1QD4mWWWDDDDX1QD4mAAX4Q1QDD2E1m4mWAAAX1QAAA1E2m4mWWWDX1QAAAAAWX1QAAA4mWX1QAAA4mWX1QAAAA1m4mX3QAAA2E1m4mWDDDDDX2Q4Q3QAAAA1E2m4mWWWDDDDDDX3QD1m4mDDDX3QD4mWWWDDX3QDDD2E1m4mWAAAAX3QDDD4mWAAAX4Q3QDD1E2m4mAAAX')
assert(long.status=='win' and long.saved>=14 and long.count==29)
print=report
report('PASS: 10 lessons, 14-star challenge, invalid actions, timing, top-out and recovery')
