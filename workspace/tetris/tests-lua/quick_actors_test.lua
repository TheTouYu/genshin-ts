-- Exercise actual sheet release, off-screen parking and pose reset, not just descriptions.
local function load(name) return require('lua.tetris.'..name) end
local cfg=load('config')
local P=load('platform').new{mock=true,templates={cell={kind='image'}}}
local r=load('render').new{platform=P,layers=load('view_layers')}
local render=load('view_quick').new{config=cfg,load=load,artRender=r,kit={text=function(n)return n end}}
local home=render({page='home'},{W=1280,H=720},nil,nil,'home')
local cover=load('view_quick_art').cover
local count=#home
local sheet=r.sheet(home)
assert(not sheet.step(900))
assert(sheet.step(count))
local root=P.root.__children[1]
local items,base,parents,joints={},{},{},{}
local function collect(node)
  for _,child in ipairs(node.__children) do
    items[#items+1]=child
    collect(child)
  end
end
collect(root)
assert(count==#cover+38 and #items==count)
local index,lids,anchors=0,0,0
for i,n in ipairs(home) do
  local c=items[i]
  assert(n.key==c.name,'paint order at '..i)
  local x,y=c.anchoredPositionX,c.anchoredPositionY
  base[c]={x,y,c.rotZ or 0,c.localScaleX or 1,c.localScaleY or 1}
  local parent=n.mount and items[n.mount] or root
  assert(parent==c.__parent)
  if n.mount then
    assert(n.mount<i and parent.__parent==root)
    assert(math.abs(x+parent.anchoredPositionX-n.pos[1])<1e-6)
    assert(math.abs(y+parent.anchoredPositionY-n.pos[2])<1e-6)
  end
  if n.joint then joints[c]=true end
  if n.key:match('^actor%.') then
    assert(n.joint and not parents[n.joint])
    parents[n.joint]=c
    anchors=anchors+1
  elseif n.key:match('^lid') then
    assert(n.mount and n.size[2]<=10 and n.pos[2]<-720)
    lids=lids+1
  else
    index=index+1
    local part=cover[index][8]
    if not part then
      assert(not n.joint and not n.mount,'title paint must stay still')
    elseif n.mount then
      assert(parent==parents[part] and not n.joint)
    end
  end
end
assert(lids==16 and anchors==22 and index==#cover)
for _,name in ipairs{'square','hook'} do assert(#parents[name].__children==16) end
-- Separate measurements on actors.png and keqing-side.png, independent of the art rows.
local function reference(side,x,y)
  local u,v
  if side=='L' then u,v=x*.72-15,y*.72+96
  else u,v=1258+x*.51,123+y*.51 end
  return u/1672*1280-640,360-v/941*720
end
local function registered(part,x,y)
  local origin=base[parents[part]]
  assert(math.abs(origin[1]-x)<1e-6 and math.abs(origin[2]-y)<1e-6,part..' pivot')
end
for part,point in pairs{body={586,1280},head={501,620},tail={546,277},lock={349,191},
    flower={656,233},hand={312,1210},lash={404,462},look={404,462},smile={438,563}} do
  registered(part..'R',reference('R',point[1],point[2]))
end
registered('hook',1316/1672*1280-640,360-459/941*720)
local function rotate(angle,x,y)
  local sn,cs=math.sin(math.rad(angle)),math.cos(math.rad(angle))
  return cs*x-sn*y,sn*x+cs*y
end
local function attached(control,x,y)
  local u,v=rotate(control.rotZ or 0,x-base[control][1],y-base[control][2])
  return u+control.anchoredPositionX,v+control.anchoredPositionY
end
-- Each closed eye has two strokes straddling its centre. The two lids must
-- keep their individual inclinations after the side-on head turns.
local function lid(index,x,y,width,slope)
  local pivot=parents.blinkR
  local a,b=pivot.__children[index+1],pivot.__children[index+2]
  local cx=(a.anchoredPositionX+b.anchoredPositionX)/2
  local cy=(a.anchoredPositionY+b.anchoredPositionY)/2
  local u,v=rotate(pivot.rotZ or 0,cx,cy)
  local targetX,targetY=attached(parents.headR,reference('R',x,y))
  assert(math.abs(u+pivot.anchoredPositionX-targetX)<1e-6)
  assert(math.abs(v+pivot.anchoredPositionY-targetY)<1e-6)
  assert(math.abs(a.sizeDeltaX-.59*width*.51*1280/1672)<1e-6)
  assert((a.rotZ+b.rotZ)/2==slope)
end
local function weld(part,parent,limit)
  local u,v=attached(parent,base[part][1],base[part][2])
  assert(math.abs(u-part.anchoredPositionX)<1e-6 and math.abs(v-part.anchoredPositionY)<1e-6,part.name)
  assert(math.abs((part.rotZ or 0)-(parent.rotZ or 0))<=limit,part.name)
  assert((part.localScaleX or 1)==1 and (part.localScaleY or 1)==1,part.name)
end
-- Project every tile corner onto the moving tangent of the jaw or fingers.
-- The first stroke in each four-stroke tile is its outer ivory square.
local function clearance(gem,parent,x,y,nx,ny)
  local u,v=attached(parent,x,y)
  local a,b=rotate(parent.rotZ or 0,nx,ny)
  local min=math.huge
  for i=1,16,4 do
    local tile=gem.__children[i]
    local dx,dy=rotate(gem.rotZ or 0,tile.anchoredPositionX,tile.anchoredPositionY)
    local h,k=rotate(-(gem.rotZ or 0)-(tile.rotZ or 0),a,b)
    local radius=.5*(math.abs(h)*tile.sizeDeltaX+math.abs(k)*tile.sizeDeltaY)
    local gap=a*(gem.anchoredPositionX+dx-u)+b*(gem.anchoredPositionY+dy-v)-radius
    min=math.min(min,gap)
  end
  return min
end
-- Borrowed details are painted above the crystal, unlike the base hair.
-- Project every left detail ellipse onto both axes of the white tile rim.
-- A positive gap on either axis certifies separation even on a tilted frame.
local overlays={}
for _,loan in ipairs(home.loans) do
  if loan.joint:sub(-1)=='L' then
    local joint=parents[loan.joint]
    for _,stroke in ipairs(loan.nodes) do
      local ux,uy=rotate(stroke.rot or 0,stroke.size[1]/2,0)
      local vx,vy=rotate(stroke.rot or 0,0,stroke.size[2]/2)
      overlays[#overlays+1]={key=stroke.key,joint=joint,
        x=stroke.pos[1]-base[joint][1],y=stroke.pos[2]-base[joint][2],
        ux=ux,uy=uy,vx=vx,vy=vy}
    end
  end
end
assert(#overlays>0,'no foreground details checked')
local detailGap=math.huge
local function checkDetails(gem,frame)
  for i=1,16,4 do
    local tile=gem.__children[i]
    local dx,dy=rotate(gem.rotZ or 0,tile.anchoredPositionX,tile.anchoredPositionY)
    local tx,ty=gem.anchoredPositionX+dx,gem.anchoredPositionY+dy
    local angle=(gem.rotZ or 0)+(tile.rotZ or 0)
    local last,ox,oy,xx,xy,yx,yy
    for _,s in ipairs(overlays) do
      local j=s.joint
      if j~=last then
        last=j
        ox,oy=rotate(-angle,j.anchoredPositionX-tx,j.anchoredPositionY-ty)
        xx,yx=rotate((j.rotZ or 0)-angle,j.localScaleX or 1,0)
        xy,yy=rotate((j.rotZ or 0)-angle,0,j.localScaleY or 1)
      end
      local x=math.abs(ox+xx*s.x+xy*s.y)-tile.sizeDeltaX/2
      local y=math.abs(oy+yx*s.x+yy*s.y)-tile.sizeDeltaY/2
      local gap=math.max(x-math.sqrt((xx*s.ux+xy*s.uy)^2+(xx*s.vx+xy*s.vy)^2),
                         y-math.sqrt((yx*s.ux+yy*s.uy)^2+(yx*s.vx+yy*s.vy)^2))
      if gap<=0 then error(s.key..' overlaps square rim '..i..' at frame '..frame) end
      detailGap=math.min(detailGap,gap)
    end
  end
end
local function delta(c)
  return c.anchoredPositionX-base[c][1],c.anchoredPositionY-base[c][2]
end
sheet.release()
assert(#home==0)
sheet.show(true)
local calls,positions,actors=0,0,0
local call=P.call
P.call=function(ctl,key,...)
  if key=='SetAnchoredPosition' or key=='SetLocalRotation' or key=='SetLocalScale' then
    if base[ctl] then assert(joints[ctl],'static stroke rewritten '..ctl.name) end
    calls=calls+1
    if key=='SetAnchoredPosition' then positions=positions+1 end
    if ctl.name:match('^actor%.') then actors=actors+1 end
  end
  return call(ctl,key,...)
end
local writes,poseWrites,peak=0,0,0
local function animate(t)
  local p,a,c=positions,actors,calls
  sheet.animate(t)
  writes=math.max(writes,positions-p)
  poseWrites=math.max(poseWrites,actors-a)
  peak=math.max(peak,calls-c)
end
local function blink(side,closed)
  local blink=parents['blink'..side]
  local lash,look=parents['lash'..side],parents['look'..side]
  assert((blink.anchoredPositionY> -720)==closed)
  assert((look.anchoredPositionY< -720)==closed and (lash.anchoredPositionY< -720)==closed)
  if not closed then
    assert(look.rotZ==lash.rotZ and lash.rotZ==parents['head'..side].rotZ)
    assert(math.abs(look.anchoredPositionX-lash.anchoredPositionX)<2)
    assert(math.abs(look.anchoredPositionY-lash.anchoredPositionY)<2)
  end
end
animate(1.29)
blink('L',true)
blink('R',false)
local before=calls
animate(1.29)
assert(calls==before and before>0)
animate(2.6)
blink('L',false)
blink('R',true)
lid(1,322,493,80,-16)
lid(5,486,432,97,23)
-- Cover both players' performances and every phase of the two blink cycles.
local low,high={},{}
local function track(key,v)
  low[key]=math.min(low[key] or v,v)
  high[key]=math.max(high[key] or v,v)
end
local jawGap,handGap=math.huge,math.huge
for i=0,504 do
  if i==0 then animate(nil) else animate(i/15) end
  checkDetails(parents.square,i)
  for _,side in ipairs{'L','R'} do
    local head,body=parents['head'..side],parents['body'..side]
    local hand=parents['hand'..side]
    weld(head,body,1.55)
    weld(hand,body,1.12)
    weld(parents['smile'..side],head,0)
    weld(parents['tail'..side],head,.7)
    weld(parents['lock'..side],head,.46)
    weld(parents['flower'..side],head,.4)
    assert(math.abs(body.rotZ or 0)<.21)
    local eye=parents['blink'..side].anchoredPositionY> -720
    blink(side,eye)
    track(head,(head.rotZ or 0)-(body.rotZ or 0))
    for _,key in ipairs{'tail','lock','flower','hand'} do
      local c=parents[key..side]
      local p=key=='hand' and body or head
      track(c,(c.rotZ or 0)-(p.rotZ or 0))
    end
    local l=side=='L'
    local gem=parents[l and 'square' or 'hook']
    track(gem,gem.anchoredPositionY)
    local jx,jy=reference(side,l and 480 or 347,l and 522 or 588)
    local fx,fy=reference(side,l and 493 or 62,l and 645 or 780)
    jawGap=math.min(jawGap,clearance(gem,head,jx,jy,(l and 1 or -1)/math.sqrt(2),-1/math.sqrt(2)))
    handGap=math.min(handGap,clearance(gem,hand,fx,fy,0,1))
  end
end
print('minimum projected clearances in pixels, jaw and fingers',jawGap,handGap)
print('left foreground ellipses, minimum projected tile gap in pixels',#overlays,detailGap)
assert(jawGap>1 and handGap>0)
for c,v in pairs(high) do
  local span=v-low[c]
  local min=(c==parents.square or c==parents.hook) and 10 or .4
  assert(span>min,c.name..' range '..span)
end
animate(nil)
assert(writes<=80 and poseWrites<=22*3,'peak writes '..writes..' / '..poseWrites)
for _,c in ipairs(items) do
  local x,y=delta(c)
  assert(x==0 and y==0 and (c.rotZ or 0)==base[c][3]
    and (c.localScaleX or 1)==base[c][4] and (c.localScaleY or 1)==base[c][5],c.name)
end
sheet.show(false)
local n=calls
sheet.animate(.2)
assert(calls==n and r.stats().created==count)
sheet.dispose()
assert(P.liveCount()==0)
P.call=call
print('wallpaper peak writes, positions, actor transforms',peak,writes,poseWrites)

local face=r.sheet{kind='avatar1',w=1280,h=720,unit=48}
local anchor=P.root.__children[#P.root.__children]
local pose={key='portrait',pos={5,12},scale=.5,idle=1}
face.place(pose)
face.animate(.1)
assert(anchor.anchoredPositionY~=12)
face.animate(nil)
assert(anchor.anchoredPositionY==12)
face.animate(.1)
pose.idle=nil
face.place(pose)
assert(anchor.anchoredPositionY==12,'switching to a still pose resets the anchor')
face.dispose()
assert(P.liveCount()==0)

local react=load('view_quick_trim').react
local group={skillLeft=0,skillDuration=12}
local q={arena={myGroup=group,combat={fx={}}}}
local function sample(kind,side,age,amount)
  q.arena.combat.fx={{kind=kind,board=side,age=age,amount=amount}}
  return react(q,1,group,0,0,39)
end
local x,y,size,angle=sample('hit',1,.05,14)
assert(x~=0 and y>0 and size<39 and angle~=0)
assert(sample('hit',2,.05,14)==0 and sample('hit',1,.05,0)==0 and sample('hit',1,1,14)==0)
for _,kind in ipairs{'reaction','heal'} do
  x,y,size=sample(kind,1,.21,4)
  assert(y<0 and size>39)
end
q.arena.effects={{board=1,kind='clear',t=.15,dur=.30}}
x,y,size,angle=sample('hit',1,.21,14)
assert(x==0 and y<0 and angle==9)
group.skillLeft=11.71
x,y,size,angle=sample('reaction',1,.05)
assert(y< -9 and size>44 and y-size*1.05> -64)
q.arena.effects=nil
group.skillLeft=7
x,y,size=sample('reaction',2,.05)
assert(size==39 and y==0,'late snapshots must not replay a cast')
print('actor poses, rest, event priority, board ownership and peak writes',writes)
