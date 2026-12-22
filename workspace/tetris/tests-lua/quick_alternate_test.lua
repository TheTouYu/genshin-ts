-- Repaint two mounts on the real warm sheet. No fixture depends on the
-- companion artwork; this tests the renderer and the page switch itself.
local function load(name) return require('lua.tetris.'..name) end
local P=load('platform').new{mock=true,templates={cell={kind='image'}}}
local function renderer() return load('render').new{platform=P,layers=load('view_layers')} end
local art,front=renderer(),renderer()
local view=load('view_quick').new{config=load('config'),kit={text=function(n) return n end},artRender=art,load=load}
local s=load('session_view').new{artRender=art,render=front,log=function() end}
local sheets={}
local function build(kind)
  local layer=view({page='home',count=1},{W=1280,H=720,mobile=true},nil,nil,kind)
  sheets[kind]=layer
  return layer
end
while s.prime(1280,720,build)<1 do end
local function root(k) return assert(P.root:GetChild('sheet.'..k),k) end
local home,vote,duel=root('home'),root('vote'),root('duelArt')
local body,head=home:GetChild('actor.bodyL'),home:GetChild('actor.headL')
local count=P.liveCount()
assert(count==3000)
local function draw(layout,poster,foreground)
  local nodes={underlay=sheets.scene,background=poster and sheets.opening or sheets.mist,
    poster=sheets[poster],companions=layout}
  if foreground then
    nodes[1]={sprite='duelArt',key='example',layer='card',pos={80,0},scale=.7}
    nodes[2]={key='front',tpl='cell',layer='card',pos={0,2},size={12,12}}
  end
  -- The layout may change under one page key and an unchanged mist layer.
  s.draw('direct',nodes,false)
end
local function state(c)
  return table.concat({c.name,c.anchoredPositionX,c.anchoredPositionY,c.rotZ or 0,
    c.localScaleX or 1,c.localScaleY or 1,c.imageId,c.imageColor,c.sizeDeltaX,c.sizeDeltaY},'/')
end
local original={}
local function verify(group)
  for _,c in ipairs(group.__children) do
    if original[c] then assert(original[c]==state(c),c.name) else original[c]=state(c) end
    verify(c)
  end
end
draw(nil,'home')
verify(home)
s.animate(1.3,15,false)
assert(vote.name=='loan.vote' and duel.name=='loan.duelArt')
local calls,writes=0,0
for _,key in ipairs{'call','set','setImage','setRotation'} do
  local f=P[key]
  P[key]=function(c,...)
    calls=calls+1
    if c.__parent and c.__parent.__parent==home then writes=writes+1 end
    return f(c,...)
  end
end
local paint={bodyL={{name='sleeve',pos={1,2},size={3,4},color=0xff222222,image={s='rect'}}},
  headL={{name='hat',pos={3,4},size={4,7},color=0xff111111,image={s='circle'},rot=-35}}}
local function layout(x)
  return {paint=paint,pose=function(t,place)
    place('bodyL',x,23+(t or 0),4,.6,.8)
    if not t or t<1 then place('headL',x,43,8,.7,.9) end
  end}
end
local left,right=layout(-400),layout(400)
draw(left,'vote',true)
assert(home.active and home.visible and vote.name=='sheet.vote' and duel.name=='example@duelArt')
local above=-1
for _,c in ipairs{root('scene'),root('opening'),home,vote,duel,front.ctl('front')} do
  assert(c:GetSiblingIndex()>above,c.name)
  above=c:GetSiblingIndex()
end
local sleeve=body:GetChild('sleeve')
assert(sleeve.anchoredPositionX==1 and sleeve.anchoredPositionY==2 and (sleeve.rotZ or 0)==0)
assert(sleeve.sizeDeltaX==3 and sleeve.imageId==100001 and sleeve.imageColor==0xff222222)
assert(head:GetChild('hat').rotZ==-35 and body.__children[2].anchoredPositionY< -5000)
assert(body.anchoredPositionX==-400 and body.anchoredPositionY==23 and body.rotZ==4)
assert(body.localScaleX==.6 and body.localScaleY==.8)
for _,c in ipairs(home.__children) do
  if c~=body and c~=head then assert(c.anchoredPositionY< -5000,c.name) end
end
local before=writes
s.animate(3,15,false)
assert(body.anchoredPositionY==26 and head.anchoredPositionY< -5000)
assert(vote.anchoredPositionX==0 and vote.anchoredPositionY==0)
s.animate(3,15,true)
assert(body.anchoredPositionY==23 and head.anchoredPositionY==43)
draw(left)
assert(home:GetSiblingIndex()>root('mist'):GetSiblingIndex())
draw(right)
assert(body.anchoredPositionX==400)
local idle=calls
draw(right)
assert(calls==idle)
s.animate(5,15,false)
draw(nil)
assert(not home.active and not home.visible)
idle=calls
s.animate(6,15,false)
assert(calls==idle)
draw(right)
assert(body.anchoredPositionY==23 and head.anchoredPositionY==43 and before==writes)
-- Reject an oversized painting before modifying any brush.
local tooMany={}
for i=1,#head.__children+1 do tooMany[i]=paint.headL[1] end
draw({paint={headL=tooMany},pose=function() error('oversize') end})
assert(not home.active and root('mist').active)
draw(nil,'home')
verify(home)
s.animate(1.3,15,false)
assert(vote.name=='loan.vote' and vote.anchoredPositionX==home:GetChild('actor.bodyR').anchoredPositionX)
assert(P.liveCount()==count and art.stats().created==count-21 and art.stats().destroyed==0)
-- A backend with only one child level retains the static home. The second
-- cast cannot move safely on it, so the caller must get a clean refusal.
local inst=P.inst
P.inst=function(t,parent)
  if parent and parent.__parent~=P.root then return nil end
  return inst(t,parent)
end
local flat=art.sheet{kind='home',w=1600,h=900,pose=function() error('flat pose') end,
  {key='body',joint='bodyL',pos={8,9},size={1,1}},
  {key='shape',mount=1,pos={4,2},size={5,4},color=0xff111111,image={s='rect'}}}
assert(flat.step(2))
flat.release()
assert(not flat.show(true,left))
assert(flat.show(true))
flat.animate(2)
flat.dispose()
assert(P.liveCount()==count)
assert(next(P.failures())==nil)
print('alternate sheets: 3000 controls, static and moving poses, loan restoration, no frame brush writes')
