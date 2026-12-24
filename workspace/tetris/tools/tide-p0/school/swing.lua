-- Local adventure entry. Uses the same platform, control templates, arena and element rules.
local CFG=require('lua/tetris/config')
local PT=require('lua/tetris/platform')
local Render=require('lua/tetris/render')
local Layers=require('lua/tetris/view_layers')
local R=require('lua/tetris/ad_rules')
local U=require('lua/tetris/ad_ui')
local M=require('lua/tetris/ad_strike')
local g,weapon,screen,P,D,stamp
local s={events={}}
local draw,companions,o
local function mod(n) return require('lua/tetris/'..n) end
local function init(w,h,A,D)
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

-- R / G load the same surface at two heights. Gravity is held for a controlled comparison.
local function pose(w,miss,terrain)
 weapon=w
 local line=terrain or (w==5 and '...#w#....' or '...###....')
 g=R.new(1,{1},{id=11,still=true,rows={line,'##.#####.#','.#.####.##','##.###.###','##.#.#####','##.######.'}})
 local x=miss and w==5 and 3 or 5
 local y=(miss and {10,10,10,7,7} or {13,12,12,9,7})[w]
 local p,q=g:aim()
 for i=1,math.abs(x-p) do assert(g:input(x>p and 'right' or 'left')) end
 for i=1,y-q do assert(g:input('soft')) end
 local col,row=g:aim()
 assert(col==x and row==y,'invalid fixture')
 g.sp=100;g.wear={};g.time=0;g.msg='点击普攻    长按重击'
 s.finger=nil;stamp=nil
end
local function post(id,down,cancel)
 s.events[#s.events+1]={id,down,cancel}
end
local function bind(name,k)
 P.bindKey(name..'Down',function()post(k,true)end)
 P.bindKey(name..'Up',function()post(k,false)end)
end

function OnStart()
 local root=script.object;root.showCursor=true;script:EnableUpdate(true)
 P=PT.new{game=game,root=root,templates=CFG.TPL_GUIDS}
 D=Render.new{platform=P,layers=Layers,log=print}
 local w,h=P.canvas()
 s.scale=math.min(w/1600,h/900)
 screen=init(w,h,Render.new{platform=P,layers=Layers,log=print},D)
 for i=1,4 do bind('KeyboardCraftspersonKey'..i,i) end
 bind('KeyboardCraftspersonKey5',5)
 bind('KeyboardMoveLeftKey','left')
 bind('KeyboardMoveRightKey','right')
 bind('KeyboardMoveForwardKey','rot')
 bind('KeyboardMoveBackwardKey','soft')
 bind('KeyboardInteractKey','hold')
 bind('KeyboardCraftspersonKey20','change')
 bind('KeyboardCraftspersonKey14','far')
 bind('KeyboardCharacterSkill3Key','near')
 bind('KeyboardCraftspersonKey15','ice')
 bind('KeyboardCharacterSkill1Key','water')
 pose(1,false)
end
local function drop(hard)
 if g.sp<15 then g.msg='位移需 15 体力';g.bad=true;return end
 local moved=0
 if hard then
  if g:input('hard') then moved=1;g.wear={};g:step(.4) end
 else
  for i=1,3 do
   if not g.p or g.ab.ghost(g.f,1).y==g.p.y or not g:input('soft') then break end
   moved=moved+1
  end
 end
 g.bad=moved==0
 if moved==0 then g.msg='已抵达表面';return end
 g.sp=g.sp-15;g.tired=g.time+1
 g.msg=hard and '直接落定' or '下移 '..moved..' 格'
 print('blade/drop '..g.msg..' sp='..math.floor(g.sp)..' locks='..g.count)
end
local function action(k,down,cancel)
 if k=='attack' then
  if down then g.held=0;s.finger=k
  elseif g.held then
   s.finger=nil
   if cancel then g.held=nil else M.start(g,weapon) end
  end
 elseif k=='change' and down then
  if g.time<(g.nextSwap or 0) then g.msg='切换冷却中';g.bad=true
  elseif not g.a and not g.held then
   weapon=weapon%5+1;g.prev=nil;g.nextSwap=g.time+.7;g.msg='切换至'..M.names[weapon];g.bad=false
  end
  print('blade/swap '..g.msg..' sp='..math.floor(g.sp))
 elseif k=='soft' then
  if down then g.move=g.time
  elseif g.move and not cancel and not g.a then drop(g.time-g.move>=.36) end
  if not down then g.move=nil end
 elseif down then
  if k=='left' or k=='right' or k=='rot' or k=='hold' or k=='hold2' then
   if not g.a then g:input(k) end
  elseif k=='far' then pose(weapon,true)
  elseif k=='near' then pose(weapon,false)
  elseif k=='ice' then pose(weapon,false,'...#i#....')
  elseif k=='water' then pose(weapon,false,'...#w#....')
  else pose(k,false) end
 end
end
function OnUpdate(dt)
 local ev=s.events;s.events={}
 for _,e in ipairs(ev) do action(e[1],e[2],e[3]) end
 M.tick(g,math.min(.1,dt))
 local u=U.begin(s,post)
 local a=g.arena:snapshot()
 a.single,a.myBoard,a.myGroup=true,1,a.groups[1]
 a.boards[2],a.groups[2],a.teams[2]=nil,nil,nil
 a.placed,a.mode=g.count,0
 a.combat.fx={}
 a.padActions={'left','right','rot','hold'}
 a.colorOf=function(t) return t end
 a.myGroup.charge=0;a.myGroup.chargeMax=40
 a.myGroup.cd=0;a.myGroup.skillLeft=0
 o.now=g.time
 local q={page='soloPlay',arena=a,self=1,faces={[1]=1},who=1}
 q.adv=function(T,rect,pill,text,hit,keycap,portrait,out,button)
  button('soft',1401,751,218,92,'下移',false,30,true)
  T.rim('mission',800,40,379,49)
  local mode=g.held and '蓄力' or g.a and (g.a.heavy and '重击' or '普攻  '..g.a.chain) or '普攻'
  text('missionName',800,40,357,M.names[weapon]..'    ·    '..mode,22,U.ink)
  T.rim('stage',235,63,233,50)
  text('stageName',235,63,213,'武器试演场',22,U.ink)
 end
 local r=draw(q,o,function()end,function()end)
 u.nodes.background=r.background;u.nodes.companions=companions('soloPlay',a,o)
 u.nodes.underlay=r.underlay;u.nodes.motion=r.motion
 u.hit('attack',800,425,1600,848);u.nodes[#u.nodes].layer='plate'
 for _,v in ipairs(r) do
  if v.tpl=='hit' then
   local k=v.key:sub(7)
   if k=='slot1' then k='hold' elseif k=='slot2' then k='hold2' end
   if k~='back' then
    v.on={CursorDown=function()post(k,true)end,CursorUp=function()post(k,false)end,CursorExit=function()post(k,false,true)end}
   else v.on={} end
  else
   if v.key=='ustag' then v.text='体力'
   elseif v.key=='usscore' then v.text=math.floor(g.sp)..' / 100';v.font=21 end
  end
  u.nodes[#u.nodes+1]=v
 end
 local x,y=g:aim()
 if x then u.im('reticle',84,591+38*x,60+38*y,40,40) end
 local n=M.paint(g,weapon,u)
 if n~=stamp then print('blade/fx '..n);stamp=n end
 u.im('tipbg',139,800,873,468,51)
 u.t('tip',g.msg,800,871,440,20,g.bad and 0xffb8381f or U.ink)
 for _,v in ipairs(u.nodes)do if v.layer=='hud' then v.layer='touch' end end
 screen.draw('adv/battle',u.nodes,false)
 screen.animate(g.time,CFG.QUICK.actors.fps,false)
end
function OnDestroy() if D then D.clear() end end
