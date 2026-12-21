-- Drive the live 21-sheet plan. Use deterministic detail strokes so this also
-- covers partial sheets, a nonzero-to-zero turn, and two loans on one pivot.
local function load(name) return require('lua.tetris.'..name) end
local P=load('platform').new{mock=true,templates={cell={kind='image'}}}
local r=load('render').new{platform=P,layers=load('view_layers')}
local view=load('view_quick').new{config=load('config'),load=load,artRender=r,kit={text=function(n)return n end}}
local s=load('session_view').new{artRender=r,render=r,log=function() end}
local o={W=1280,H=720,mobile=true}
local layers,original,byKind,loans={},{},{},{}
local function group(kind,joint)
  local loan={kind=kind,joint=joint,nodes={}}
  byKind[kind]=loan
  loans[#loans+1]=loan
end
group('vote','bodyL')
group('duelArt','lookR')
group('more','bodyL')
group('folio','lookL')
for i=8,1,-1 do group('avatar'..i,i%2==0 and 'headL' or 'headR') end
for i=1,4 do group('detail'..i,i%2==0 and 'handR' or 'handL') end
local total=0
local function build(kind)
  local layer=view({page='home',count=1},o,nil,nil,kind)
  total=total+#layer+1
  layers[kind]=layer
  if kind=='home' then layer.loans=loans end
  local loan=byKind[kind]
  if loan then
    original[kind]={}
    for i,n in ipairs(layer) do
      original[kind][i]=n
      if kind~='more' or i<=2 then
        local key='ink_'..kind..i
        loan.nodes[i]={key=key,name=key,pos={i-245,13},size={i+4,3},color=0xffff7582,
          rot=(n.rot or 0)==0 and 17 or 0,image={s=n.image.s=='circle' and 'rect' or 'circle'}}
      end
    end
  end
  return layer
end
while s.prime(o.W,o.H,build)<1 do end
assert(total==P.liveCount() and r.stats().created==total-21)
local home=P.root:GetChild('sheet.home')
local roots={}
for kind in pairs(original) do roots[kind]=P.root:GetChild('sheet.'..kind) end
local calls,writes=0,0
for _,method in ipairs{'call','set','setImage','setRotation'} do
  local f=P[method]
  P[method]=function(c,...)
    calls=calls+1
    if c.__parent and c.__parent.__parent==P.root and c.__parent~=home then writes=writes+1 end
    return f(c,...)
  end
end
local shapes={rect=100001,circle=100002,triangle=100003,fourstar=100004}
local function check(c,n,x,y)
  assert(c.active and c.visible and c.name==(n.name or n.key),n.key)
  assert(c.anchoredPositionX==n.pos[1]-x and c.anchoredPositionY==n.pos[2]-y,n.key)
  assert(c.sizeDeltaX==n.size[1] and c.sizeDeltaY==n.size[2] and c.imageColor==n.color)
  assert(c.imageId==shapes[n.image.s] and (c.rotZ or 0)==(n.rot or 0),n.key)
end
local function matches(a,b)
  assert(a.anchoredPositionX==b.anchoredPositionX and a.anchoredPositionY==b.anchoredPositionY,a.name)
  assert((a.rotZ or 0)==(b.rotZ or 0) and (a.localScaleX or 1)==(b.localScaleX or 1)
    and (a.localScaleY or 1)==(b.localScaleY or 1),a.name)
end
local function draw(poster,icons,page)
  local v={underlay=layers.scene,background=(poster=='home' or poster=='vote') and layers.opening or layers.mist,
    poster=layers[poster]}
  for _,kind in ipairs(icons or {}) do
    v[#v+1]={sprite=kind,key='test'..kind,layer='card',pos={-23,86},scale=.61,tilt=7,idle=1}
  end
  s.draw(page or poster,v,false)
end
local function originals(kind,icon)
  local c=roots[kind]
  assert(c.active and c.visible)
  assert(c.name==(icon and 'test'..kind..'@'..kind or 'sheet.'..kind))
  assert(c.anchoredPositionX==(icon and -23 or 0) and c.anchoredPositionY==(icon and 86 or 0))
  assert(c.localScaleX==(icon and .61 or 1) and c.localScaleY==c.localScaleX)
  assert(c.rotZ==(icon and 7 or 0))
  for i,n in ipairs(original[kind]) do check(c.__children[i],n,0,0) end
end
local function detail()
  draw('home')
  s.animate(0,15,true)
  local order=home:GetSiblingIndex()
  for _,loan in ipairs(loans) do
    local a=roots[loan.kind]
    local pivot=home:GetChild('actor.'..loan.joint)
    assert(a.active and a.visible and a.name=='loan.'..loan.kind)
    assert(a:GetSiblingIndex()>order)
    order=a:GetSiblingIndex()
    matches(a,pivot)
    for i,c in ipairs(a.__children) do
      local n=loan.nodes[i]
      if n then check(c,n,pivot.anchoredPositionX,pivot.anchoredPositionY)
      else assert(not c.active and not c.visible and c.anchoredPositionY< -5000) end
    end
  end
  local start=writes
  for _,t in ipairs{.4,1.14,1.29,1.4,2.6,3.9,8.1} do
    s.animate(t,15,false)
    for _,loan in ipairs(loans) do
      matches(roots[loan.kind],home:GetChild('actor.'..loan.joint))
    end
    if t==1.29 then assert(roots.folio.anchoredPositionY< -720) end
    if t==2.6 then assert(roots.duelArt.anchoredPositionY< -720) end
  end
  assert(start==writes,'borrowed child changed during animation')
  local before=calls
  draw('home')
  s.animate(8.1,15,false)
  assert(before==calls,'unchanged frame must not repaint')
end
detail()
local before=writes
draw('help')
assert(writes==before,'hiding the home page must not restore unused strokes')
for kind,c in pairs(roots) do
  assert(not c.active and not c.visible and c.name=='sheet.'..kind and c.anchoredPositionY < -5000)
end
detail()
assert(writes==before,'suspended detail must stay resident')
draw('more',{'duelArt'})
originals('more')
originals('duelArt',true)
assert(roots.vote.__children[1].name=='ink_vote1','unused vote group restored early')
draw('vote',{'duelArt'})
originals('vote')
originals('duelArt',true)
local portraits={}
for i=5,#loans do portraits[#portraits+1]=loans[i].kind end
draw('folio',portraits,'home') -- Same view key when this panel closes.
originals('folio')
for _,kind in ipairs(portraits) do originals(kind,true) end
s.animate(3.5,15,false)
detail()
assert(total==P.liveCount() and r.stats().created==total-21 and r.stats().destroyed==0)
-- A masked donor or a missing joint must keep its original artwork. The
-- source tilts, size and fill survive attempts to use it as a detail layer.
local function fallback(ink,part,fill)
  local node={key='medal',pos={11,23},size={4,7},image={s='ring'},color=0xff112233,rot=21,fill=fill}
  local donor=r.sheet({kind='test',w=1280,h=720,node},ink,part)
  assert(donor.step(1))
  donor.release()
  assert(not donor.borrow())
  donor.show(true)
  local c=P.root:GetChild('sheet.test').__children[1]
  assert(c.name=='medal' and c.rotZ==21 and c.imageId==100006 and c.imageColor==node.color)
  assert(c.anchoredPositionX==11 and c.anchoredPositionY==23 and c.sizeDeltaX==4 and c.sizeDeltaY==7)
  if fill then assert(c.fillAmount==fill.amount) end
  donor.dispose()
  assert(P.liveCount()==total)
end
local line=loans[1].nodes[1]
local joint={{x=0,y=0,angle=0}}
fallback({line},nil)
fallback({line,line},joint)
local instantiate=P.inst
P.inst=function(...)
  local c=instantiate(...)
  function c:SetFillVertical(_,amount) self.fillAmount=amount end
  return c
end
fallback({line},joint,{mode='v',type='Bottom',amount=.6})
assert(next(P.failures())==nil)
print('home detail reuse',#loans,'sheets',total,'controls, no per-frame child writes')
