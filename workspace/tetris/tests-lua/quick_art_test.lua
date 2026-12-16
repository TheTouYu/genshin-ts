-- Count actual warm sheets rather than the number of rows in the asset file.
-- The four large portraits have to coexist with their small copies.
local function loadMod(name) return require('lua.tetris.'..name) end
local art=loadMod('view_quick_art')
local view=loadMod('view_quick').new{
  config=loadMod('config'),load=loadMod,artRender={sheet=true},kit={text=function(n)return n end}
}
local plan={'scene','opening','home','mist','more','folio','vote','duelArt','emblem'}
for i=1,8 do plan[#plan+1]='avatar'..i end
for i=1,4 do plan[#plan+1]='detail'..i end
local samples=0
for _,dim in ipairs{{1280,720},{2100,900},{1024,768}} do
  local o={W=dim[1],H=dim[2],mobile=true}
  local q={page='home',count=1}
  local sheets,total={},#plan
  for _,kind in ipairs(plan) do
    local layer=view(q,o,nil,nil,kind)
    assert(layer.kind==kind and #layer>0,kind)
    sheets[kind]=layer
    total=total+#layer
    for _,n in ipairs(layer) do
      assert(n.size[1]>0 and n.size[2]>0 and n.tpl=='cell',n.key)
      samples=samples+1
    end
  end
  assert(total==4994 and total<=5000,'preload cost '..total)
  local home=view(q,o)
  assert(home.underlay==sheets.scene and home.background==sheets.opening and home.poster==sheets.home)
  q.page='more'
  local more=view(q,o)
  assert(more.underlay==home.underlay and more.background==sheets.mist and more.poster==sheets.more)
  assert(#sheets.scene==#art.soft+1 and #sheets.opening==#art.vista+1 and #sheets.mist==1)
  for i=1,8 do
    assert(#art.faces[i]==78 and #sheets['avatar'..i]==#art.faces[i]+2)
    if i<=4 then assert(#sheets['detail'..i]==#sheets['avatar'..i]) end
  end
end
-- A diagonal that clips the word during fitting can escape it at runtime.
-- Native controls have no implicit crop, so check the rotated extents.
local function bounded(list,w,h)
  for _,v in ipairs(list) do
    local a,b=v[3]/20,v[4]/20
    local sn,cs=math.abs(math.sin(math.rad(v[5]))),math.abs(math.cos(math.rad(v[5])))
    local function extent(u,t) return v[7] and u+t or math.sqrt(u*u+t*t) end
    local dx,dy=extent(cs*a,sn*b),extent(sn*a,cs*b)
    local x,y=v[1]/10,v[2]/10
    assert(x-dx>=-.151 and y-dy>=-.151 and x+dx<=w+.151 and y+dy<=h+.151)
  end
end
bounded(art.heading,329,66)
bounded(art.cover,800,450)
bounded(art.coop,300,180)
bounded(art.versus,300,180)
bounded(art.profile,222,166)
bounded(art.skill,96,96)
for _,face in ipairs(art.faces) do bounded(face,96,96) end
print('quick fitted controls: 21 warm sheets, 3 canvases, '..samples..' primitives checked')
