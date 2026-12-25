local U=require('lua/tetris/ad_ui')
local C=require('lua/tetris/ad_chapter')
local Actions=require('lua/tetris/ad_actions')
local V={}
local gold,paper,ink,mint=U.gold,U.paper,U.ink,U.mint
local chars={
 {'草','法器','连结共鸣','所闻遍计','心景幻成'},
 {'水','法器','后台治疗','万古潮汐','她的乡愁'},
 {'冰','弓','远程蓄力','山泽麟迹','降众天华'},
 {'雷','单手剑','速切追击','星斗归位','天街巡游'}
}
local draw,companions,o
local function mod(n) return require('lua/tetris/'..n) end
function V.init(w,h,A,D)
 local layers=mod('view_layers')
 local env={config=mod('config'),kit=mod('view_kit').new{layers=layers},load=mod,artRender=A}
 draw=mod('view_quick').new(env)
 companions=mod('view_companions').new(env)
 o={W=w,H=h,mobile=false,now=0,adGems={}}
 local screen=mod('session_view').new{render=D,artRender=A,log=print}
 local function warm(k) return draw({page='soloPlay',self=1},o,nil,nil,k) end
 for i=1,8 do if screen.prime(w,h,warm)>=1 then return screen end end
 error('scene setup incomplete')
end
local ids={1,3,4,2}
local symbols=mod('ad_marks')
local hues={0xff65ad23,0xff2384d5,0xff269eb7,0xff8951d3}
local lights={0x3ddfff59,0x4448a8ff,0x4451e9ff,0x449e47ff}
local function paintIcon(rect,text,k,x,y,r,id,slot)
 local name=chars[id][slot=='E' and 4 or 5]
 local fig=symbols[name]
 if not fig then
  -- Use the verified talent name while the fitted drawing is absent.
  local half=math.floor(#name/2)
  text(k..'TitleA',x,y-15,80,name:sub(1,half),26,0xfffffdeb,'card')
  text(k..'TitleB',x,y+14,80,name:sub(half+1),26,0xfffffdeb,'card')
  return
 end
 local m=r*1.39/960
 for ix,p in ipairs(fig) do
  rect(k..'line'..ix,x+(p[1]-480)*m,y+(p[2]-480)*m,p[3]*m,p[4]*m,0xfffffdeb,not p[7],nil,p[5])
 end
end
local function pt(x,y)return 591+38*x,60+38*y end
local function ray(u,k,x,y,X,Y,d,id,col)
 local dx,dy=X-x,Y-y
 local w=math.sqrt(dx*dx+dy*dy)
 if w<1 then return end
 local deg=-math.deg(math.atan(dy,dx))
 local n
 if id then n=u.im(k,id,(x+X)/2,(y+Y)/2,w,d,col)
 else n=u.box(k,(x+X)/2,(y+Y)/2,w,d,col) end
 n.rot=deg~=0 and deg or .0001
end
local function marksOnBoard(s,u)
 local g=s.g;local sk=g.skills
 local wave=math.sin(g.time*3)
 local ex,ey=pt(g.entrance,20)
 if g.lesson.beat then u.box('riseGlow',ex,ey+17,36,5,0xffffbc31) end
 for i,p in ipairs(g.stars) do
  local x,y=pt(p.x,p.y)
  local t=g:top(p.x)
  local n=g:roof(p)
  if t and n>0 then
   local _,b=pt(p.x,t)
   u.box('ribbon'..i,x-17,(b+y)/2,3,y-b+28,0xd2f8ad2b)
   u.box('cap'..i,x,b-17,37,4,0xffffb427)
   u.box('well'..i,x,y,35,35,0xffffbc31,true)
  end
  u.im('star'..i,90,x,y,44+wave*3,44+wave*3)
 end
 if g.sky then
  local x,y=pt(g.sky.x,g.sky.y)
  local caught=g:catches(g.ab.ghost(g.f,1))
  local r=33+wave*3
  u.box('floatwhite',x,y,r+4,r+4,0xfcfffffb,true)
  u.box('floatrim',x,y,r,r,caught and 0xff0ea673 or 0xff1d79c9,true)
  u.box('floatcenter',x,y,r-5,r-5,caught and 0xff61d294 or 0xff68d9fa,true)
  u.im('floating',90,x,y,26,26)
  if caught then u.im('readycatch',86,x,y,48,48) end
 end
 if g.p then
  local x,y=g:aim();local ax,ay=pt(x,y)
  local t=g:top(x)
  u.im('reticle',84,ax,ay,40,40,0xffffffff)
  if sk.charging then
   local x1=math.min(914,math.max(686,ax))
   local y1=ay<175 and ay+62 or ay-45
   local enough=sk.stamina>=40
   u.box('bowbg',x1,y1,140,17,0xf0084548)
   u.gauge('bow',x1-65,y1,130,9,enough and sk.charge or sk.stamina/40,
     not enough and 0xfff47c51 or sk.tier==2 and gold or mint)
   if g.hero==3 and g.ab.dropRows(g.f,1)>=5 and enough then
    u.box('bowcut',x1-13,y1,3,14,0xff08474f)
   end
  end
  if t and sk.uses>0 then
   local cx,cy=pt(x,t)
   if cy-ay>40 then
    u.box('guide',cx,(ay+cy)/2,sk.charging and 3 or 2,cy-ay-37,sk.charging and hues[g.hero] or 0x66308692)
   end
  end
  if sk.uses>0 and not (sk.charging and sk.tier>0 and sk.stamina<40) then
   for i,z in ipairs(sk:preview(sk.charging and sk.tier>0)) do
    local a,b=pt(z.x,z.y)
    u.im('scope'..i,g.hero==1 and 86 or g.hero==4 and 87 or 85,a,b,43,43,sk.charging and 0xffffffff or 0xa0ffffff)
   end
  end
 end
 for _,name in ipairs({'vines','rain'}) do
  if sk[name]>0 then
   local last
   for i,col in ipairs(name=='vines' and sk.links or sk.cloud) do
    local a,b=pt(col,g:top(col) or 21)
    if name=='vines' then
     if last then ray(u,'link'..i,last[1],last[2]-19,a,b-19,4,nil,0xff73c243) end
     u.im('leaf'..i,103011,a-11,b-17,23,23)
    else
     u.im('rain'..i,103013,a+10,b-17,23,23)
    end
    last={a,b}
   end
  end
 end
 if sk.wedge then local a,b=pt(sk.wedge.x,sk.wedge.y);u.im('wedgerim',87,a,b,44,44);u.im('wedgeicon',135,a,b-32,34,34) end
 if sk.lotus>0 then local a,b=pt(sk.flower,g:top(sk.flower) or 21);u.im('iceflower',134,a,b-30,37,37) end
 for i,f in ipairs(g.fx) do
  local x,y=pt(f.x,f.y)
  local a,b=pt(f.ox,f.oy)
  local t=f.t/f.d;local alpha=math.floor(215*(1-t))*16777216
  local k='cast'..i
  if f.k=='star' then
   local Y=math.max(45,y-(y-45)*t*t*1.6)
   u.box(k..'trail',x,(Y+y)/2,5,math.max(2,y-Y),alpha+0xffb343)
   u.im(k..'sun',90,x,Y,66,66,alpha+0xffffff)
  elseif f.k=='pop' then
   u.box(k,x,y,36*(1-t)+1,36*(1-t)+1,alpha+0xffedb2,true)
  else
   local id=type(f.k)=='number' and f.k or ({rain=2,bolt=4,vine=1,ice=3,line=2})[f.k] or 3
   if f.k=='rain' then b=math.max(90,b-186) end
   if t<.74 then ray(u,k..'ray',a,b,x,y,id==4 and 22 or 4,id==4 and 93 or nil,alpha+(id==4 and 0xffffff or hues[id]%16777216)) end
   local d=45+52*t
   u.im(k..'flash',24+id,x,y,d,d,alpha+0xffffff)
  end
 end
 if g.hurt>0 or g.flash>0 or g.pulse>0 then
  local c=g.hurt>0 and 0xf2f2674a or g.flash>0 and 0xfaffc837 or 0xff45d5ef
  for j=1,2 do u.box('rim'..j,j==1 and 606 or 994,460,5,758,c) end
 end
end
local function battle(s,u)
 local g=s.g;local sk=g.skills;local id=g.hero
 local d=g.lesson
 local a=g.arena:snapshot()
 a.single,a.myBoard,a.myGroup=true,1,a.groups[1]
 a.boards[2],a.groups[2],a.teams[2]=nil,nil,nil
 a.placed,a.mode=g.count,0
 for j=#a.combat.fx,1,-1 do
  local f=a.combat.fx[j]
  if f.kind=='score' or f.kind=='hit' and f.board==2 or s.page=='result' then table.remove(a.combat.fx,j) end
 end
 a.padActions={'left','right','rot','soft','hard','hold','skill'}
 local guided=s.lesson and not s.lesson.skipped
 if guided then a.padActions={'left','right'} end
 a.colorOf=function(t) return t end
 a.myGroup.charge=sk.energy[id];a.myGroup.chargeMax=40
 a.myGroup.cd=0;a.myGroup.skillLeft=0
 o.now=g.time
 local q={page='soloPlay',arena=a,self=1,faces={[1]=ids[id]}}
 q.pressed=({burst='skill',skill='talent',pause='back',help='guideHelp'})[s.finger] or s.finger
 q.icon=function(rect,text,k,x,y,r)paintIcon(rect,text,k,x,y,r,id,'Q')end
 local function decorate(T,rect,pill,text,hit,keycap,portrait,out,button,halo)
  for i,h in ipairs(g.team) do
   local k='mate'..i;local active=h==id;local x=65+91*(i-1)
   rect(k..'sel',x,59,86,86,active and 0xfff4b934 or 0x00ffffff,true)
   portrait(k,ids[h],x,59,active and 37 or 31,82)
   rect(k..'dot',x+29,81,30,30,0xffffebbd,true)
   rect(k..'num',x+29,81,26,26,active and 0xffbd7921 or 0xff0b534d,true)
   text(k..'n',x+29,81,27,i,18,paper)
   if sk.energy[h]>=40 then rect(k..'ready',x-26,84,16,16,0xfffede57,true) end
   hit('hero'..i,x,59,85,85)
  end
  T.rim('adStage',488,63,191,53)
  text('adStageNo',430,63,43,string.format('%02d',s.level),22,0xffa26921)
  rect('adStageSep',454,63,1.7,23,0xffdda950)
  text('adStageLabel',514,63,120,d.title,21,ink)
  T.rim('mission',800,40,379,49)
  if guided and s.page=='battle' then text('missionName',732,40,182,d.task,22,ink)
  else text('missionName',800,40,357,d.task..'     '..g.progress..' / '..d.total,22,ink) end
  if d.beat then
   T.rim('progress',1352,65,181,56)
   text('progressText',1352,65,168,g.beat..' 块后涨潮',22,(g.safe or g.ward) and ink or g.beat==1 and 0xffcf4c32 or ink)
  else
   button('guideHelp',1338,65,153,56,'教程  H',false,23)
   if guided then button('skipStudy',1144,65,166,56,'收起引导',false,21) end
  end
  text('usesLabel',70,203,88,'出手',20,ink)
  for j=1,2 do
   local x=110+23*(j-1)
   local active=sk.uses>=j
   rect('useBack'..j,x,203,15,15,active and 0xffc4811c or 0xffb6c4bf,false,nil,45)
   rect('useFill'..j,x,203,12,12,active and 0xffffcd44 or 0xfff8f5e9,false,nil,45)
   if active then T.star('useLight'..j,x,203,14,paper) end
  end
  if not guided then
   rect('useSep',157,203,1,19,0xffe6cfa5)
   text('teamQ',214,203,110,'Q  '..sk.energy[id]..'/40',20,ink)
  end
  if C.owned then button('chooseSkin',1145,266,162,51,C.look and '换回金星' or '佩戴露珠',false,20) end
  if d.id==1 then return end
  local x,y,r=1146,589,55
  halo('adTalent',x,y,2*r,2*r,q.pressed=='talent')
  T.rim('adERim',x,y,2*r,2*r)
  rect('adEInner',x,y,2*r-5,2*r-5,hues[id],true)
  rect('adEColor',x,y,2*r-11,2*r-11,0x37032636,true)
  local cd=sk.cd[id]
  if cd<=.01 then paintIcon(rect,text,'adE',x,y,r,id,'E') end
  rect('adWait',x,y,2*r-5,2*r-5,cd>.01 and 0xc410343e or 0x00ffffff,true)
  text('adCd',x,y,93,cd>.01 and cd..' 块' or '',23,paper)
  keycap('talent',x,y+66)
  hit('talent',x,y+6,119,129,true)
 end
 q.adv=decorate
 q.who=id
 local r=draw(q,o,function()end,function()end)
 r.companions=companions('soloPlay',a,o)
 local alias={guideHelp='help',back='pause',slot1='slot1',slot2='slot2',skill='burst',talent='skill'}
 for _,v in ipairs(r) do
  if v.text=='接雷或火' then v.text=s.level>=8 and '接雷引爆' or '长出草原核' end
  if v.text=='追击 '..g.E.NUM.hyperPower then v.text='向下穿岩' end
  if v.tpl=='hit' then
   local raw=v.key:sub(7);local k=alias[raw] or raw
   v.key,v.name=k,k
   local a1=({slot1='hold',slot2='hold2'})[k] or k
   v.on={CursorDown=function()u.emit(a1,true)end,CursorUp=function()u.emit(a1,false)end,
   CursorExit=function()if s.finger==a1 then u.emit(a1,false,true)end end}
   if s.page~='battle' then v.on={} end
  elseif v.key=='activeSkillwater' and id~=1 then v.color=hues[id]
  elseif v.key and v.key:find('^readyLight') then v.color=lights[id]
  elseif v.key=='activeSkillsurface' or v.key=='activeSkilllight' then v.color=0xd5ffffff
  elseif v.key=='ustag' then v.text='体力'
  elseif v.key=='usscore' then v.text=math.floor(sk.stamina)..' / 100';v.font=math.floor(21*s.scale) end
 end
 u.nodes.background=r.background;u.nodes.companions=r.companions;u.nodes.underlay=r.underlay
 if s.page=='battle' then
  u.nodes.motion=r.motion
  -- Native hits win by layer. No visible attack button, hotkey or manual overlap table.
  u.hit('attack',800,418,1600,836)
  u.nodes[#u.nodes].layer='plate'
 end
 for _,n in ipairs(r) do u.nodes[#u.nodes+1]=n end
 marksOnBoard(s,u)
 if guided then return end
 local hint,col=C.hint(g)
 if col and col~=g:aim() and g:top(col) then
  local x,y=pt(col,g:top(col))
  u.im('teachmark',84,x,y,44,44)
  u.box('teachbar',x,y-24,34,5,0xffffae24)
 end
 local out=sk.uses==0 and s.level~=2 and s.level~=3 and s.level~=5 and s.level~=9
 if out and s.level~=7 and g.status=='play' and g.p then hint='X  落定换块，恢复两次出手' end
 local good=true
 if sk.charging then hint,good=Actions.charge(g) end
 local show=s.fresh and s.page=='battle'
 if show then
  local intro=({'点一下左键，给水格附草','左移一格，让水格在横条下','右移一格，让蓝圈变绿',
    '点一下左键，先给岩石挂水','按 E，留下三次潮雨','长按左键，等到二段再松开',
    '点射蓝色水格，冻结水面','点射原核，沿这列破岩','按 E，救出金星回能','按 E，提前救星抵挡潮伤','每四块涨潮，救星保命'})[d.id]
  if d.cue and (d.cue.recall or d.cue.action=='mix') then intro=d.task end
  u.im('lessonBand',139,800,317,357,65)
  u.t('lessonNow',intro,800,315,319,20,ink)
  u.avatar('coach',id,800,252,58,true)
  hint=({'金框是准星  ·  A / D 移动方块','横条覆盖的列，按 E 可以一起连结','A / D 移动    W 旋转    X 直落',
    '2 哥伦比娅挂水    1 纳西妲附草','离场后每落一块，潮雨触发一次','高空长按约一秒，重击消耗 40 体力',
    '落点贴住冰面，按 X 就能砸碎它','草加水生成原核，雷击能引爆','能量满 40 点，按 Q 释放爆发',
    '挖开金星上方的岩层，用落点接蓝圈','每消一行，所有星井少一层岩石'})[d.id]
  if d.cue and (d.cue.recall or d.cue.action=='mix') then hint=C.hint(g) end
 end
 local fields={}
 for _,p in ipairs({{'rain','潮雨'},{'lotus','冰莲'},{'garden','草殿'},{'vines','蕴种'},{'storm','冰雨'}}) do
  if sk[p[1]]>0 then fields[#fields+1]=p[2]..sk[p[1]] end
 end
 if g.ward then fields[#fields+1]='月域' end
 if d.beat then
  u.im('tideFrame',139,1406,153,337,49)
  local tide=(g.safe or g.ward) and '本潮免伤' or '未救星扣 120'
  u.t('tideRule',tide..'    来星 '..g.entrance..' 列',1406,151,304,20,ink)
 end
 if #fields>0 then
  local y=d.beat and 206 or 166
  u.im('fieldpanel',139,1406,y,337,49)
  u.t('fieldinfo',table.concat(fields,'  '),1406,y-2,306,#fields>4 and 16 or 19,ink)
 end
 local function live(v) return v and v.expires>g.time and v end
 local action=live(g.receipt)
 local error=live(g.denial)
 local warning=g.p and g.ab.ghost(g.f,1).y<=4
 if sk.charging then
  if sk.stamina>=40 and good then hint=hint..'    体力 −40' end
 elseif error then
  hint=error.text;good=false
  if g.p then
   local x,y=pt(g:aim())
   for j=-1,1,2 do u.box('miss'..j,x,y+20*j,39,3,0xffdc5c31) end
  end
 elseif live(g.tideMsg) then
  hint=g.tideMsg.text;good=g.tideMsg.good
 elseif warning then hint='快触顶了，移到低处再落';good=false
 elseif action and action.expires-g.time>.45 and action.key~='auto' then
  -- The reaction animation is its own receipt. Keep the next instruction readable.
  local reacting=false
  for _,f in ipairs(g.c.fx) do if f.kind=='reaction' and f.age<1 then reacting=true end end
  if not reacting or action.key=='skill' or action.key=='burst' then hint=action.text end
 end
 if g.status~='play' then hint=g.status=='win' and '目标达成  ·  '..d.task or g.reason;good=g.status=='win' end
 u.im('tipbg',139,800,873,468,51)
 u.t('tip',hint,800,871,441,utf8.len(hint)>21 and 18 or 20,good and ink or 0xffb8381f)
end
local map,overlay=mod('ad_menu')(U,chars,battle)
function V.draw(s,e)
 local u=U.begin(s,e);u.emit=e
 if s.page=='map' then map(s,u)
 elseif s.page=='battle' then battle(s,u) else overlay(s,u) end
 local top=false
 for _,n in ipairs(u.nodes)do
  if n.key=='veilMenu' then top=true end
  if top then n.layer='modal' elseif n.layer=='hud' then n.layer='touch' end
 end
 return u.nodes
end
return V
