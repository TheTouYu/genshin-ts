-- Exercise the production paint and joints at the same rate as S.animate.
local function load(name) return require('lua.tetris.'..name) end
local cfg=load('config')
local fetches=0
local actors={home=true}
local choose=load('view_companions').new{config={QUICK={actors=actors}},load=function(name)
  assert(name=='view_companion_art')
  fetches=fetches+1
  return load(name)
end}
local first={W=1280,H=720,mobile=true}
local full={'rot','left','right','hard'}
local function game(mode,pad)
  return {mode=mode,myBoard=1,padActions=pad,boards={{cols=10},{cols=16}}}
end
local duel=game(1,full)
for _,page in ipairs{'home','more','joining','single','multi','help','roster','rules','pause','result','waiting'} do
  assert(not choose(page,duel,first),page)
end
duel.spectator=true
assert(not choose('arena',duel,first))
duel.spectator=false
actors.home=false
assert(not choose('vote',nil,first))
actors.home=true
assert(fetches==0,'unrelated panels loaded companion ink')

-- Measure every mount from the current home hierarchy before it is released.
local view=load('view_quick').new{config=cfg,load=load,artRender={sheet=true},kit={text=function(n) return n end}}
local home=view({page='home',count=1},first,nil,nil,'home')
local cap={}
for _,n in ipairs(home) do
  if n.mount then
    local name=assert(home[n.mount].joint)
    cap[name]=(cap[name] or 0)+1
  end
end
local ink=choose('vote',nil,first).paint
local total,names=0,{}
for name,rows in pairs(ink) do
  assert(cap[name] and #rows>0 and #rows<=cap[name],name)
  for _,n in ipairs(rows) do
    assert(not names[n.name] and n.size[1]>0 and n.size[2]>0 and n.image.s,n.name)
    names[n.name]=true
    total=total+1
  end
end
for name in pairs(cap) do assert(ink[name],name) end
local function pose(scene,t)
  local parts={}
  scene.pose(t,function(name,x,y,angle,sx,sy)
    assert(ink[name] and not parts[name] and sx>0 and sy>0,name)
    parts[name]={x,y,angle,sx,sy}
  end)
  return parts
end
local function same(a,b)
  for name in pairs(ink) do
    local p,q=a[name],b[name]
    assert((p~=nil)==(q~=nil),name)
    if p then for i=1,5 do assert(math.abs(p[i]-q[i])<1e-6,name) end end
  end
end
-- Safe ranges for the eye lines in design units. Stay outside vote cards,
-- preview/skill columns, or below the small board when both hands are active.
local limits={
  vote={45,174,1420,1555,150,653},solo={300,525,1160,1385,260,575},
  duel={805,975,1000,1160,640},wide={920,1040,1040,1160,640},
  pair={10,143,1380,1540,285,650},versus={10,103,1380,1540,285,650},
}
local fps=cfg.QUICK.actors.fps
local frames=0
-- The lid replaces both open-eye layers. Track the pupil in source pixels so
-- wide-board miniatures and the large vote portraits obey the same limits.
local function eye(p,side,stats)
  local lid,lash,look=p['blink'..side],p['lash'..side],p['look'..side]
  local closed=lid~=nil
  assert(closed==(lash==nil) and closed==(look==nil),side..' eye layers')
  if closed then
    if not stats.closed then stats[#stats+1]=0 end
    stats[#stats]=stats[#stats]+1
  else
    for j=3,5 do assert(lash[j]==look[j],side..' pupil angle or scale') end
    local dx,dy=(look[1]-lash[1])/lash[4],(look[2]-lash[2])/lash[5]
    assert(dx*dx+dy*dy<100,side..' pupil drift')
    if not stats.x then stats.x,stats.y=dx,dy end
    if math.abs(dx-stats.x)+math.abs(dy-stats.y)>.05 then stats.moved=true end
  end
  stats.closed=closed
  return lid or lash
end
local function check(key,scene,o)
  assert(scene.paint==ink)
  local scale=math.min(o.W/1600,o.H/900)
  local region=limits[key]
  local pair=key=='pair' or key=='versus'
  local rest=pose(scene,nil)
  local start=pose(scene,0)
  for _,p in ipairs{rest,start} do
    assert(p.lashL and p.lookL and not p.blinkL)
    assert(p.lashR and p.lookR and not p.blinkR)
  end
  local left,right={},{}
  for i=0,8*fps-1 do
    local t=i/fps
    local p=pose(scene,t)
    same(p,pose(scene,t+8))
    -- Paired roles omit the lotus and moon with its ripples, never the lids.
    for _,name in ipairs{'hook','square'} do assert((p[name]==nil)==pair,key..name) end
    local l,r=eye(p,'L',left),eye(p,'R',right)
    local x,y=800+l[1]/scale,450-l[2]/scale
    local u,v=800+r[1]/scale,450-r[2]/scale
    local bottom=region[6] or 450+o.H/(2*scale)-35
    assert(x>region[1] and x<region[2] and u>region[3] and u<region[4],key..' lateral clearance')
    assert(math.min(y,v)>region[5] and math.max(y,v)<bottom,key..' vertical clearance')
    frames=frames+1
  end
  assert(left.moved and #left==2 and pose(scene,2).blinkL and pose(scene,5.7).blinkL,key..' left blink')
  local beat=pose(scene,4.6)
  assert(right.moved and #right==2 and pose(scene,1).blinkR and beat.blinkR,key..' right blink')
  assert(right[1]<right[2] and (right[1]+right[2])/fps<=.7,key..' right eye closure duration')
  assert(beat.tailL[3]~=beat.headL[3] and beat.handR[3]~=beat.bodyR[3])
  same(rest,pose(scene,nil)) -- disabling motion resets from any point in the loop
end
local previous
for _,o in ipairs{first,{W=1024,H=768,mobile=true},{W=2100,H=900}} do
  local vote=choose('vote',nil,o)
  assert(vote~=previous and vote==choose('vote',nil,o))
  previous=vote
  check('vote',vote,o)
  check('solo',choose('soloPlay',{single=true,boards={{cols=10}}},o),o)
  duel.myBoard=1
  local both=choose('arena',duel,o)
  duel.single=true
  assert(both==choose('soloPlay',duel,o))
  duel.single=false
  check('duel',both,o)
  duel.myBoard=2
  check('wide',choose('arena',duel,o),o)
  for mode=0,1 do
    local rotation=choose('arena',game(mode,{'rot','skill'}),o)
    assert(rotation==choose('arena',game(mode,{'left','right','hard'}),o))
    check(mode==0 and 'pair' or 'versus',rotation,o)
  end
end
assert(fetches==1)
print('companion strokes / frames checked / layouts',total,frames,6)
