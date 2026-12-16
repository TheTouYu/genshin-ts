local function loadMod(name) return require('lua.tetris.'..name) end
local P=loadMod('platform').new{mock=true,templates={cell={kind='image'}}}
local old=P.destroy
P.destroy=function(o)
  assert(#o.__children==0,'parent destroyed before child')
  return old(o)
end
local r=loadMod('render').new{platform=P,layers=loadMod('view_layers')}
local sheet=r.sheet{kind='scene',w=1600,h=900,{key='leaf',pos={21,11},size={5,7}}}
local parent=P.root.__children[1]
assert(not parent.active and not parent.visible)
assert(sheet.step(1))
local leaf=parent.__children[1]
sheet.release()
for i=1,3 do
  sheet.show(true)
  assert(parent.visible and parent.active and parent.anchoredPositionY==0)
  sheet.show(false)
  assert(not parent.visible and not parent.active and parent.anchoredPositionY < -900)
  sheet.place{key='reuse',pos={100,50},scale=.8}
  assert(parent.active and parent.visible and parent.anchoredPositionX==100)
  assert(parent.__children[1]==leaf and leaf.anchoredPositionX==21)
  sheet.show(false)
end
sheet.dispose()
assert(P.liveCount()==0)

-- The first visible cell changes when a new piece crosses the upper boundary.
local cfg=loadMod('config')
local view=loadMod('view_quick').new{config=cfg,kit={text=function(v) return v end},load=loadMod}
local g={id=1,board=1,piece={color=cfg.SHAPES.I.color,cells={}},ghost={cells={}}}
local a={single=true,myGroup=g,myBoard=1,groups={g},boards={{cols=10,cells={}}},
  teams={{score=0}},colorOf=function(c) return c end}
local function draw(col,row,vertical)
  for i=1,4 do
    local x=col+(vertical and 0 or i-1)
    g.piece.cells[i]={col=x,row=row+(vertical and i-1 or 0)}
    g.ghost.cells[i]={col=x,row=vertical and 16+i or 20}
  end
  local nodes={}
  for _,n in ipairs(view({page='soloPlay',arena=a},{W=1600,H=900,mobile=true})) do
    if n.key:match('^g1_') then nodes[#nodes+1]=n end
  end
  nodes.motion={}
  r.apply(nodes)
  for i=1,4 do
    local c=g.piece.cells[i]
    local p=r.ctl('g1_piece'..i)
    if c.row<1 then assert(not p)
    else
      assert(p.__parent==r.ctl('g1_shiftPiece'))
      assert(math.abs(p.anchoredPositionX+p.__parent.anchoredPositionX-(c.col-5.5)*38)<.0001)
      assert(math.abs(p.anchoredPositionY+p.__parent.anchoredPositionY-(450-79-(c.row-.5)*38))<.0001)
    end
  end
end
draw(3,0,true)
draw(4,1,true)
local before=r.stats().updated
draw(5,2,true)
assert(r.stats().updated-before==2,'only parent positions should change')
draw(5,2,false)
draw(5,3,false)
r.apply({})
draw(4,3,true)
r.clear()
assert(P.liveCount()==0)
