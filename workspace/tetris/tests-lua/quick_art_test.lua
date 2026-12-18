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
  -- The part reserved for native chat is empty on each superimposed sheet.
  local scale=math.min(o.W/1600,o.H/900)
  for _,kind in ipairs{'scene','opening','home','mist','more','folio','vote'} do
    for _,n in ipairs(sheets[kind]) do
      local a,b=n.size[1]/2,n.size[2]/2
      local sn,cs=math.abs(math.sin(math.rad(n.rot or 0))),math.abs(math.cos(math.rad(n.rot or 0)))
      local function extent(u,t) return n.image.s=='rect' and u+t or math.sqrt(u*u+t*t) end
      local x=n.pos[1]+o.W/2-extent(cs*a,sn*b)
      local y=n.pos[2]+o.H/2-extent(sn*a,cs*b)
      assert(x>=360*scale-1e-4 or y>=154*scale-1e-4,kind..' covers system chat: '..n.key)
    end
  end
  assert(total<=3000 and total>=2900,'preload cost '..total)
  assert(#sheets.scene+#sheets.mist+#sheets.emblem+3<=228,'visible solo artwork')
  assert(#sheets.home>=#art.cover-60 and #sheets.home<=#art.cover and #sheets.duelArt==#art.versus)
  assert(#sheets.vote==#art.coop+#art.heading+67,'two frames, title and leaves')
  local home=view(q,o)
  assert(home.underlay==sheets.scene and home.background==sheets.opening and home.poster==sheets.home)
  q.page='more'
  local more=view(q,o)
  assert(more.underlay==home.underlay and more.background==sheets.mist and more.poster==sheets.more)
  assert(#sheets.scene>=#art.soft-14 and #sheets.opening>=#art.vista-15 and #sheets.mist==2)
  for i=1,8 do
    assert(#art.faces[i]==46 and #sheets['avatar'..i]==#art.faces[i]+2)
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
-- A short stroke in the wrong column can fuse the voting title into a blob.
local glyphs={0,0,0,0,0,0}
for _,v in ipairs(art.heading) do
  local angle=math.rad(v[5])
  local x=v[1]/10
  local a,b=math.abs(v[3]*math.cos(angle))/20,math.abs(v[4]*math.sin(angle))/20
  local dx=v[7] and a+b or math.sqrt(a*a+b*b)
  local glyph=1
  for _,gap in ipairs{59,118,176,230,294} do
    assert(math.abs(x-gap)>dx,'vote lettering crosses a gutter')
    if x>gap then glyph=glyph+1 end
  end
  glyphs[glyph]=glyphs[glyph]+1
end
for _,n in ipairs(glyphs) do assert(n>=6,'missing voting title stroke group') end
local function gems(list,n)
  for j=0,n-1 do
    local i=#list-4*j
    local edge,shade,tone,shine=list[i-3],list[i-2],list[i-1],list[i]
    assert(edge[7] and edge[3]==edge[4] and shade[3]==shade[4] and edge[3]>shade[3])
    assert(edge[5]==tone[5] and tone[5]==shine[5] and tone[4]>shine[4])
  end
end
gems(art.cover,8)
gems(art.coop,4)
gems(art.versus,8)
bounded(art.cover,800,450)
bounded(art.coop,300,180)
bounded(art.versus,300,180)
bounded(art.profile,222,166)
bounded(art.skill,96,96)
for _,face in ipairs(art.faces) do bounded(face,96,96) end
print('quick fitted controls: 21 warm sheets, 3 canvases, '..samples..' primitives checked')
