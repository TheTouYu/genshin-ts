-- A short, opt-in playable study. Progress comes from chapter.advance, never a tutorial counter.
local M=require('lua/tetris/ad_lesson')
local U=require('lua/tetris/ad_ui')
local C=require('lua/tetris/ad_chapter')
local D={}
local function cell(col,row) return 591+38*col,60+38*row end
local function tint(rgb,f) return math.floor(255*math.min(1,math.max(0,f))+.5)*16777216+rgb end
local function status(g)
 local col=C.target(g,6)
 if not col or not g.p then return nil end
 local x,y=cell(col,g:top(col))
 local aim=g:aim()
 if not aim then return nil end
 local cols=g:profile()
 local linked=g.lesson.cue.action=='skill' or g.lesson.cue.action=='mix' and (g.handBloom or 0)>0
 local diff=col-aim
 if linked then diff=col-math.min(cols[#cols],math.max(cols[1],col)) end
 return {col=col,x=x,y=y,aim=aim,diff=diff,ready=diff==0,turn=cols[1]+diff<1 or cols[#cols]+diff>10}
end

function D.start(s)
 s.lesson=nil
 local book=s.g.lesson.cue
 if s.study and book then
  local cfg={goal=s.g.lesson.total,read=function(g)return g.progress end,
   life=.85,recover=1.1,release=.72,rescue=3.8}
  s.lesson=M.new(cfg,s.g)
  s.lesson.land=.61
  s.lesson.book=book
  print('study/start '..s.level..' '..book.action)
 end
end
function D.active(s) return s.lesson and s.page=='battle' end
function D.block(s,k)
 local lesson,g=s.lesson,s.g
 if not D.active(s) or lesson.skipped or g.status~='play' then return false end
 if k=='skipStudy' then
  lesson.skipped=true;print('study/skip progress='..g.progress);return true
 end
 local q=status(g)
 if lesson.book.action=='mix' then
  local why
  if k=='attack' then
   if (g.handBloom or 0)>0 then why='已开花，把另一滴水留给 E'
   elseif not q or q.col~=q.aim then why='金框对准蓝色水格再点' end
  elseif k=='skill' then
   local covered=0
   for _,col in ipairs(g:profile())do
    local row=g:top(col)
    if row and g.E.at(g.b,row,col,6) then covered=covered+1 end
   end
   if g.skills.echoes then why='连结成功，再瞄准另一滴水'
   elseif covered==0 then why='横条盖住一滴水才能共鸣'
   elseif covered>1 then why='盖住两滴了，给点射留一滴' end
  end
  if why then lesson:deny();lesson.reason=why;return true end
 end
 -- An exploratory input cannot spend the only practice charge. Moves are always real.
 if k=='attack' and lesson.book.action=='skill' or k==lesson.book.action and (not q or not q.ready) then
  lesson:deny()
  print('study/retry '..k..' aim='..(q and q.aim or '-')..' target='..(q and q.col or '-')..' progress='..g.progress..' left='..g.skills.uses)
  return true
 end
 if k=='left' or k=='right' or k=='rot' then lesson:attempt() end
 return false
end
function D.cancel(s,k)
 if k=='attack' and D.active(s) and not s.lesson.skipped and s.g.skills.charging then
  local q=status(s.g)
  if not q or not q.ready then s.lesson:deny();return true end
 end
 return false
end
function D.origin(s)
 if D.active(s) then s.lesson.origin=status(s.g) end
end
function D.update(s,dt)
 if not D.active(s) then return end
 local lesson=s.lesson
 lesson:step(dt)
 local prev=lesson.origin
 local now=s.g:aim()
 if prev and now and math.abs(now-prev.aim)==1 and s.g.count==lesson.locks then
  lesson.slide={from=(prev.aim-now)*38*s.scale+(lesson.dx or 0),start=lesson.clock}
 end
 lesson.locks=s.g.count
 if lesson:observe(s.g,prev and prev.x or 800,prev and prev.y or 680) then
  print('study/verified '..s.level..' progress='..lesson.value..' left='..s.g.skills.uses)
 end
end
-- Move the two existing parent anchors and the reticle. Children never leave their parent.
function D.glide(s,r,nodes)
 local l=s.lesson
 if not l or l.skipped then return end
 if s.page~='battle' then l.slide=nil;l.dx=0;return end
 if nodes then
  l.track={}
  for _,n in ipairs(nodes) do
   local k=n.key
   if k and (k:match('^g%d+_shiftPiece$') or k:match('^g%d+_shiftGhost$') or k=='reticle' or k=='guide' or k:match('^scope%d+$')) then
    l.track[k]=n.pos
   end
  end
 end
 if not l.slide then return end
 local t=M.span(l.clock-l.slide.start+.019,0,.119)
 l.dx=l.slide.from*(1-M.smooth(t))
 for k,p in pairs(l.track) do r.writePos(k,p[1]+l.dx,p[2]) end
 if t==1 then l.slide=nil end
end
local function pulse(u,k,x,y,r,f)
 local a=1-f
 for j=1,4 do
  local dx,dy=j%2==0 and 1 or -1,j>2 and 1 or -1
  u.box(k..'h'..j,x+dx*(r-5),y+dy*r,12,3,tint(0x087765,a))
  u.box(k..'v'..j,x+dx*r,y+dy*(r-5),3,13,tint(0x087765,a))
 end
end
local function response(u,l,e)
 local t=l.clock-e.when
 local k='feedback'..e.id
 local p=M.span(t,.0,.46)
 if p<1 then
  for j=1,7 do
   local angle=j*2*math.pi/7
   local radius=16+M.out(p)*(24+5*(j%3))
   local x=e.x+radius*math.cos(angle)
   local y=e.y+radius*math.sin(angle)+32*p*p-31*p
   local leaf=u.box(k..'bud'..j,x,y,11-8*p,18-12*p,tint(j%2==0 and 0x1e9d69 or 0xffb320,1-p*p),true)
   leaf.rot=j*51.43+90*p
  end
 end
 local f=M.span(t,.12,l.land-.12)
 if f<1 then
  for j=1,5 do
   local x,y=M.arc(M.smooth(math.max(0,f-j*.033)),e.x,e.y,845,41,158)
   u.box(k..'spark'..j,x,y,16-j*2,16-j*2,tint(0xffbf30,.87-j*.1),true)
  end
  local x,y=M.arc(M.smooth(f),e.x,e.y,845,41,158)
  u.im(k..'seed',C.look and 136 or 90,x,y,40,40)
 else
  local r=M.span(t,l.land,.24)
  u.im(k..'flash',C.look and 136 or 90,845,41,34+36*r,34+36*r,tint(0xffffff,1-r))
 end
end
-- Fast path: only this very small foreground changes every tick.
function D.paint(s,renderer,rebuilt)
 local l=s.lesson
 if not D.active(s) or l.skipped then
  if renderer.live()>0 then renderer.clear() end
  return
 end
 local u=U.begin(s);local g=s.g;local phase=l:phase()
 local book=l.book;local q=status(g)
 local help=phase=='show' or phase=='retry' or phase=='hint'
 local moving=q and not q.ready
 local instruction
 local count=l:landed(l.land)
 u.im('goalStar',C.look and 136 or 90,845,41,32,32)
 u.t('goalCount',count..' / '..g.lesson.total,903,40,79,22,U.ink)
 if phase=='done' then instruction=book.won
 elseif phase=='confirm' then instruction=nil
 elseif phase=='try' and moving then instruction=book.again
 elseif not q or g.skills.uses==0 or g.lesson.id==2 and g.skills.cd[1]>0 then
  instruction=C.hint(g);help=false
 elseif moving then
  local diff=q.diff
  instruction=(diff<0 and 'A  左移 ' or 'D  右移 ')..math.abs(diff)..' 格，'..book.aim
  if phase=='retry' then instruction='还差 '..math.abs(diff)..' 格，'..(diff<0 and '按 A 左移' or '按 D 右移') end
  if q.turn then instruction='按 W 旋转，腾出移动空间' end
 else instruction=book.fire end
 if g.skills.charging then instruction='松开左键，让水格绽放' end
 if book.action=='skill' and q and q.ready and phase=='retry' then instruction='试试右侧的 E 战技' end
 if book.action=='skill' and q and q.ready and g.status=='play' and phase~='retry' then
  local stars=C.linkReward(g,q.col)
  if stars then
   instruction=#stars>0 and '按 E 共鸣，可救 '..#stars..' 颗星' or '按 E 能过关，但救不到星'
   for i,p in ipairs(stars)do
    local x,y=cell(p.x,p.y)
    local edge=17+2*math.sin(l.clock*7)
    pulse(u,'starHint'..i,x,y,edge,0)
    local t=(l.clock*1.6-i*.2)%1
    local xx,yy=M.arc(t,q.x,q.y,x,y-38,0)
    u.im('hop'..i,90,xx,yy-31*4*t*(1-t),23,23)
   end
  end
 end
 if book.recall and g.status=='play' then
  if l.idle<3.8 and phase~='retry' then
   help=false
   if moving or book.action=='skill' then instruction=nil end
  else l.hinted=true end
 end
 if book.action=='mix' and g.status=='play' then
  help=false
  instruction=phase=='retry' and l.reason or phase~='confirm' and C.hint(g) or nil
  if not q and g.p then instruction='水用完了，按 R 重新开始' end
 end
 if help and q and not q.turn then
  local wave=(1+math.sin(l.clock*5.2))*.5
  local a=10*wave
  local x,y=q.x,q.y
  pulse(u,'focus',x,y,21+3*wave,0)
  if not moving then
   if book.action=='attack' then
    -- A travelling, tapering trail shows which column is controlled by the gold square.
    local _,row=g:aim()
    local _,top=cell(q.aim,row)
    local length=y-top-62
    if length>60 then
     u.box('axis',x,top+30+length/2,2,length,0x6931a46c)
     for j=1,4 do
      local frac=(l.clock*1.03-j*.033)%1
      local d=11-1.8*j
      u.box('dash'..j,x,top+30+frac*length,d,d,tint(0x11965e,math.sin(math.pi*frac)),true)
     end
    end
   else
    u.im('skillRing',90,1146,499-a,45,45)
    pulse(u,'skillFocus',1146,589,61+a*.45,0)
   end
  else
   u.im('keyHint',90,q.diff<0 and 118 or 275,534-a,49,49)
  end
  local tip=math.min(581,y-67)-a
  if tip>413 then
   u.box('pointerHi',x,tip,19,19,0xff017765,false).rot=45
   u.box('pointerLo',x,tip-6,17,17,0xffffe89c,false).rot=45
  end
 end
 if instruction and (phase~='done' or l.age>=.61) then
 local f=M.span(l.age,phase=='try' and .72 or phase=='done' and .61 or 0,.22)
 local shake=phase=='retry' and M.span(l.clock-l.errorAt,0,.23) or 1
 local msgX=800+math.sin(shake*math.pi*4)*7*(1-shake)
 local cy=318+(1-M.pop(f))*20
 local width=343
 u.im('focusPlate',139,msgX,cy,width,63)
 u.t('focusWords',instruction,msgX,cy-1,width-21,utf8.len(instruction)>14 and 18 or 21,phase=='retry' and 0xffac4b26 or U.ink)
 if phase=='done' then u.im('stamp',90,800,cy-51,44,44)
 else u.avatar('tutor',g.hero,800,cy-69,64,true) end
 end
 for _,e in ipairs(l.signals)do response(u,l,e) end
 renderer.apply(u.nodes)
 if rebuilt then
  local keys={}
  for _,n in ipairs(u.nodes)do keys[#keys+1]=n.key end
  renderer.raiseAll(keys)
 end
end

-- Move the true modal and its buttons together. Reset from the page clock on every entry.
function D.panel(s,nodes)
 if not s.study or s.page=='battle' then return end
 local t=M.span(s.age,0,.19)
 if s.age>=.59 then return end
 local top=false
 for _,n in ipairs(nodes)do
  if n.key=='veilMenu' then
   top=true;n.color=tint(0x042729,.68*M.out(t))
  elseif top then
   local d=n.key=='modalcrest' and .045 or 0
   n.pos[2]=n.pos[2]-(1-M.pop(M.span(s.age,d,.19-d)))*56*s.scale
   local i=tonumber(n.key:match('^medal(%d+)$'))
   if i or n.key=='modalcrest' then
    local a=math.max(.005,M.pop(M.span(s.age,i and .12+.105*i or .036,.24)))
    n.size={n.size[1]*a,n.size[2]*a}
   end
  end
 end
end

-- A short shutter between distinct boards. Enter/retry on the same board stays instant.
function D.bridge(s,n)
 s.cross={t=0,level=n}
end
function D.transition(s,dt,enter)
 local c=s.cross
 if not c then return end
 c.t=c.t+dt
 if not c.swapped and c.t>=.29 then
  c.swapped=true;enter(c.level)
 end
 if c.t>=.69 then s.cross=nil end
end
function D.curtain(s,r)
 local c=s.cross
 if not c then
  if r.live()>0 then r.clear() end
  return
 end
 local u=U.begin(s)
 local t=c.t
 for j=1,16 do
  local dx=math.abs(j-8.5)
  local p=M.smooth(M.span(t,.011*dx,.19))-M.smooth(M.span(t,.35+.013*(7.5-dx),.24))
  if p>0 then
   local x=100*j-50;local y=954*p
   local k='shutter'..j
   u.box(k,x,y-487,101,973,j%2==0 and 0xff0a5c5d or 0xff0d6362)
   u.box(k..'edge',x,y-14,101,4,0xffffd382)
   u.im(k..'drop',90,x,y-13,29,29)
   for i=1,3 do
    local a=41+(i+j)%3*11
    u.box(k..'glow'..i,x,y-128-i*214+(j%2)*103,a,a,0x1829e9bb).rot=45
   end
  end
 end
 if t>=.145 and t<.515 then
  local k=1-M.out(M.span(t,.145,.115))+M.smooth(M.span(t,.395,.12))
  local x=800+1190*(t<.29 and k or -k)
  u.im('chapterPlate',139,x,469,470,92)
  u.t('chapterName',string.format('第 %d 关    ·    %s',c.level,C.list[c.level].title),x,467,412,31,U.ink)
  u.im('chapterPrize',136,x,367,109,109)
  for a=-1,1,2 do
   for i=1,3 do
    local d=36-i*6
    u.im('gem'..a..i,90,x+a*(224+42*i),469,d,d)
   end
  end
 end
 r.apply(u.nodes)
 if c.swapped and not c.raised then
  for _,n in ipairs(u.nodes)do r.raise(n.key) end
  c.raised=true
 end
end
return D
