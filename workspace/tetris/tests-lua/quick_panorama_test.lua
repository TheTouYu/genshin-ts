-- Count native operations across a full 12s loop, including all parked layers.
local function load(name) return require('lua.tetris.'..name) end
local P=load('platform').new{mock=true,templates={cell={kind='image'}}}
local function renderer() return load('render').new{platform=P,layers=load('view_layers')} end
local art=renderer()
local view=load('view_quick').new{config=load('config'),kit={text=function(n) return n end},artRender=art,load=load}
local s=load('session_view').new{artRender=art,render=renderer(),log=function() end}
local watch,writes,static=false,0,{}
for _,method in ipairs{'call','set','setImage','setRotation'} do
  local f=P[method]
  P[method]=function(c,...)
    if watch then
      assert(not static[c],'steady play wrote to '..tostring(c.name))
      writes=writes+1
    end
    return f(c,...)
  end
end
local previous,original={}
local function show(key)
  local layers={}
  local function build(kind)
    local layer=view({page='home',count=1,wallpaper={selected=key}},{W=1280,H=720,mobile=true},nil,nil,kind)
    layers[kind]=layer
    return layer
  end
  local before=art.stats().created
  while s.prime(1280,720,build,key)<1 do end
  if key=='default' then
    s.draw(key,{underlay=layers.scene,background=layers.opening,poster=layers.home},false)
    assert(P.liveCount()==3000 and not P.root:GetChild('sheet.panorama'))
    s.animate(1,15,false)
    return
  end
  local layer=layers.panorama
  assert(layer.staticCount==2779)
  local root=assert(P.root:GetChild('sheet.panorama'))
  local made=art.stats().created-before
  assert(P.liveCount()<=4500)
  if original then assert(root==original and made<310) end
  original=root
  static[root]=true
  for i=1,layer.staticCount do
    local c=root.__children[i]
    if previous[i] then assert(previous[i]==c) end
    previous[i],static[c]=c,true
  end
  assert(root:GetChild('panorama_'..key))
  layer.frame('soloPlay',{single=true,boards={{}}})
  s.draw(key,{background=layer},false)
  s.animate(0,15,false)
  local lid=assert(root:GetChild('scene_lid'))
  local resting=lid.anchoredPositionY
  local max,closed=0,0
  before=art.stats().created
  watch=true
  for i=1,180 do
    writes=0
    s.animate(i/15,15,false)
    if lid.anchoredPositionY>resting+720 then closed=closed+1 end
    max=math.max(max,writes)
    assert(writes<=156,writes)
  end
  assert(max>10 and closed>0 and closed<60 and lid.anchoredPositionY==resting)
  s.animate(13,15,true)
  writes=0
  s.animate(14,15,true)
  watch=false
  assert(writes==0 and art.stats().created==before)
  print(key,'live',P.liveCount(),'created on switch',made,'peak writes',max,'closed frames',closed)
end
for _,key in ipairs{'default','nahida','keqing','columbina','ganyu','default'} do show(key) end
