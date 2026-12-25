-- Local adventure entry. Uses the same platform, control templates, arena and element rules.
local CFG=require('lua/tetris/config')
local PT=require('lua/tetris/platform')
local Render=require('lua/tetris/render')
local Layers=require('lua/tetris/view_layers')
local firstLevel=1
local study=false
local Study=study and require('lua/tetris/ad_director')
local cue,cover
local C=require('lua/tetris/ad_chapter')
local Actions=require('lua/tetris/ad_actions')
local View=require('lua/tetris/ad_view')
local s={page='battle',level=firstLevel,unlocked=firstLevel,score={},time=0,held={},events={},age=0}
local P,D,dirty,old,elapsed,screen
local readyPools={}
local highlight,untilTime=nil,0
local readyIds={10001003,10001006,10001004,10001001}
local keys={
 KeyboardMoveLeftKey='left',KeyboardMoveRightKey='right',KeyboardMoveForwardKey='rot',KeyboardMoveBackwardKey='soft',
 KeyboardCraftspersonKey38='left',KeyboardCraftspersonKey39='right',KeyboardCraftspersonKey36='rot',KeyboardCraftspersonKey37='soft',
 KeyboardCraftspersonKey12='burst',KeyboardInteractKey='hold',KeyboardCraftspersonKey14='hold2',KeyboardDropKey='hard',KeyboardJumpKey='hard',
 KeyboardCraftspersonKey20='dash',KeyboardCharacterSkill1Key='skill',KeyboardCharacterSkill2Key='burst',
 KeyboardCharacterSkill3Key='restart',KeyboardCraftspersonKey15='help',KeyboardCraftspersonKey22='back',
 KeyboardCraftspersonKey1='hero1',KeyboardCraftspersonKey2='hero2',KeyboardCraftspersonKey3='hero3',KeyboardCraftspersonKey4='hero4'}
local function post(id,down,cancel)
 s.events[#s.events+1]={id,down,cancel}
end
local function go(page)
 s.page=page;s.age=0;s.finger=nil;s.held={};dirty=true
 print('adv/page '..page..' lv='..s.level)
end
local function enter(n)
 n=n or s.level
 if n>s.unlocked or not C.list[n] then return end
 s.level=n;s.g=C.create(n);s.team=s.g.team
 if study then s.study=true;Study.start(s) end
 s.fresh=true;s.last=nil;s.newLevel=nil;s.message=nil
 go('battle')
end
local function release(k,cancel)
 local was=s.held[k]
 s.held[k]=nil
 if s.finger==k then s.finger=nil end
 if was and s.page=='battle' then Actions.release(s.g,k,cancel or study and Study.cancel(s,k)) end
end
local function press(k)
 if s.cross then return end
 if s.held[k] then return end
 local g,page=s.g,s.page
 s.finger=k;s.held[k]={t=0,next=.245}
 if page=='map' then
  local pick=tonumber(k:match('^stage(%d+)$'))
  if pick then
   if pick<=s.unlocked then enter(pick)
   else s.message='先完成第 '..(pick-1)..' 关，再来挑战「'..C.list[pick].title..'」' end
  elseif k=='back' or k=='help' then go(g.status=='play' and 'pause' or 'result') end
 elseif page=='pause' or page=='result' then
  if k=='restart' then enter()
  elseif k=='home' then enter(1)
  elseif (k=='back' or k=='resume' or k=='help') and page=='pause' then go('battle')
  elseif k=='teach' then enter();go('pause')
  elseif k=='map' then s.message=nil;go('map')
  elseif k=='next' or k=='hard' and page=='result' and s.age>.35 then
   local n=s.level+(g.status=='win' and s.level<#C.list and 1 or 0)
   if s.lesson and not s.lesson.skipped and n~=s.level then Study.bridge(s,n) else enter(n) end
  end
 elseif page=='battle' and g.status=='play' then
  if k=='pause' or k=='help' or k=='back' then
   if g.skills.charging then Actions.release(g,'attack',true) end
   go('pause');return
  end
  if k=='restart' then enter();return end
  if k=='chooseSkin' and C.owned then
   C.look=not C.look;print('garden/look '..tostring(C.look));return
  end
  if study and Study.block(s,k) then return end
  s.fresh=false
  Actions.press(g,k)
 end
end
local function bind(name,k)
 P.bindKey(name..'Down',function()post(k,true)end)
 P.bindKey(name..'Up',function()post(k,false)end)
end
function OnStart()
 local root=script.object;root.showCursor=true;script:EnableUpdate(true)
 P=PT.new{game=game,root=root,templates=CFG.TPL_GUIDS}
 D=Render.new{platform=P,layers=Layers,log=print}
 if study then cue=Render.new{platform=P,layers=Layers,log=print} end
 if study then cover=Render.new{platform=P,layers=Layers,log=print} end
 local w,h=P.canvas()
 s.scale=math.min(w/1600,h/900);dirty=true;elapsed=0
 local A=Render.new{platform=P,layers=Layers,log=print}
 screen=View.init(w,h,A,D)
 for i,id in ipairs(readyIds) do
  readyPools[i]=Render.pulses(P,{ready={id=id,count=1,span=100},click={count=0},line={count=0}})
 end
 for name,k in pairs(keys) do bind(name,k) end
 enter(); print('adv/ready '..w..' '..h)
end
local function settle(g)
 if g.status=='win' then
  if g.lesson.daily then C.award() end
  if s.lesson then
   s.awards=s.awards or {}
   s.earned=g.lesson.cue.score(g)
   s.awards[s.level]=math.max(s.earned,s.awards[s.level] or 0)
   print('study/award '..s.level..' earned='..s.earned..' best='..s.awards[s.level])
   if g.lesson.cue.recall then
    print('garden/recall '..s.level..' hint='..tostring(s.lesson.hinted or false)..' skip='..tostring(s.lesson.skipped or false)..' retries='..s.lesson.misses)
   end
  end
  s.score[s.level]=math.min(s.score[s.level] or g.count,g.count)
  if s.level==s.unlocked and s.level<#C.list then
   s.unlocked=s.level+1;s.newLevel=s.unlocked
   print('bud/unlocked '..s.unlocked)
  end
 end
 print('bud/result lv='..s.level..' goal='..g.progress..'/'..g.lesson.total..' rejects='..(g.misses or 0)..' reason='..g.reason)
 print('adv/end '..g.status..' n='..g.count..' saved='..g.saved..' hp='..g.hp..' lines='..g.lines..' sky='..g.caught..' forecast='..g.entrance..' Q='..g.skills.bursts)
 go('result')
end
function OnUpdate(dt)
 dt=math.min(.12,dt)
 s.time=s.time+dt;s.age=s.age+dt;elapsed=elapsed+dt
 local ev=s.events;s.events={}
 if study then Study.origin(s) end
 for _,e in ipairs(ev) do dirty=true;if e[2] then press(e[1]) else release(e[1],e[3]) end end
 if study then Study.transition(s,dt,enter) end
 local g=s.g
 if s.page=='battle' then
  for k,h in pairs(s.held) do
   h.t=h.t+dt
   if (k=='soft' or k=='left' or k=='right') and h.t>=h.next then
    h.next=h.next+(k=='soft' and .067 or .121)
    Actions.press(g,k);dirty=true
   end
  end
  local py=g.p and g.p.y
  local version=g.b.rev
  local hadFx=#g.fx>0 or #g.c.fx>0
  local wasNote=g.notes>0 or g.flash>0 or g.hurt>0 or g.pulse>0
  if not s.fresh then g:step(dt);Actions.sync(g) end
  if study then Study.update(s,dt) end
  if py~=(g.p and g.p.y) or g.b.rev~=version or wasNote~=(g.notes>0 or g.flash>0 or g.hurt>0 or g.pulse>0) then dirty=true end
  if s.last~=g.count then
   s.last=g.count
   print('adv/lock '..g.count..' stars='..g.saved..' hp='..g.hp..' wave='..g.wave..' hero='..g.hero..' lines='..g.lines..' sky='..g.caught..' forecast='..g.entrance..' Q='..g.skills.bursts)
  end
  if g.status~='play' then
   g.finish=(g.finish or 0)+dt
   for _,f in ipairs(g.fx) do f.t=math.min(f.d,f.t+dt) end
   if g.finish>=1.25 then settle(g) end
   dirty=true
  elseif not s.fresh and (elapsed>.22 or elapsed>.088 and (g.skills.charging or hadFx or #g.fx>0 or #g.c.fx>0)) then dirty=true end
 end
 if study and s.page~='battle' and s.age-dt<(s.page=='result' and s.lesson and .59 or .19) then dirty=true end
 local rebuilt=dirty
 local nodes
 if dirty then
  nodes=View.draw(s,post)
  if study then Study.panel(s,nodes) end
  screen.draw('adv/'..s.page,nodes,false)
  if s.page=='battle' and s.controls~=D.stats().created then
   s.controls=D.stats().created
   for i=1,#g.stars do D.raise('ribbon'..i);D.raise('cap'..i);D.raise('star'..i) end
   if g.sky then D.raiseAll({'floatwhite','floatrim','floatcenter','floating','readycatch'}) end
   D.raise('reticle')
  end
  -- The engine draws these effects above all controls. Let the native halo continue after the initial pulse.
  local live=s.page=='battle' and nodes.motion and nodes.motion.ready and g.hero or nil
  if highlight~=live then highlight=live;untilTime=s.time+1.10 end
  for i,pool in ipairs(readyPools) do
   pool.show(s.page,i==live and s.time<untilTime and nodes.motion or nil)
  end
  if s.report~=s.page then s.report=s.page;print('adv/draw '..s.page..' nodes='..#nodes..' live='..D.live()) end
  dirty=false;elapsed=0
 end
 if study then Study.glide(s,D,nodes);Study.paint(s,cue,rebuilt);Study.curtain(s,cover) end
 screen.animate(s.time,CFG.QUICK.actors.fps,false)
end
function OnDestroy()
 if cue then cue.clear() end
 if cover then cover.clear() end
 for _,pool in ipairs(readyPools) do pool.show('off',nil) end
 if D then D.clear() end
end
