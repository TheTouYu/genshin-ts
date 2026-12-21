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
-- Cover both players' performances and every phase of the two blink cycles.
local low,high={},{}
local function track(key,v)
  low[key]=math.min(low[key] or v,v)
  high[key]=math.max(high[key] or v,v)
end
for i=1,504 do
  animate(i/15)
  for _,side in ipairs{'L','R'} do
    local head,body=parents['head'..side],parents['body'..side]
    local eye=parents['blink'..side].anchoredPositionY> -720
    blink(side,eye)
    track(head,head.rotZ-body.rotZ)
    for _,key in ipairs{'tail','lock','flower','hand'} do
      local c=parents[key..side]
      track(c,c.rotZ-(key=='hand' and body.rotZ or head.rotZ))
    end
    local gem=parents[side=='L' and 'square' or 'hook']
    track(gem,gem.anchoredPositionY)
  end
end
for c,v in pairs(high) do
  local span=v-low[c]
  local min=(c==parents.square or c==parents.hook) and 10 or 1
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
