local V=require('lua.tetris.view_element')
local EL=require('lua.tetris.core_element')
local C=require('lua.tetris.config').QUICK
local q,c,round={},EL.new({}),1
local a,b=c.boards[1],c.boards[2]
local function step(dt)
  V.tickHealth(q,{combat=EL.snapshot(c)},dt,{id=5,round=round},C.hpTrail)
  return q.hpBars[1],q.hpBars[2]
end
local function draw(i,goal)
  local nodes,order={},0
  local function add(k,x,y,w,h,color)
    order=order+1
    nodes[k]={left=x-w/2,right=x+w/2,y=y,w=w,h=h,color=color,order=order}
    return nodes[k]
  end
  local v={rect=add,pill=add,text=function(k,x,y,w,t) nodes[k]=t end,
    T={panel=function() end},C=C,el=EL}
  V.hp(v,'',200,100,'我方','0',c.boards[i],0,goal or 1,q.hpBars[i])
  return nodes
end
local function near(x,y) return math.abs(x-y)<1e-6 end
step(0)
assert(not q.hpMoving and draw(1).loss.color==0)
a.shield=30
step(.1)
a.shield=0
step(.1)
assert(not q.hpMoving,'shield alone must not trigger a trail')
a.hp,b.hp=972,650
local light,heavy=step(.033)
local l,r=draw(1),draw(2)
assert(q.hpMoving and l.score=='972 / 1000' and near(l.hp.w,196*.972))
assert(l.loss.w==196 and l.loss.order>l.track.order and l.loss.order<l.hp.order)
assert(l.loss.color==C.hpTrail.light and r.loss.color==C.hpTrail.heavyTint)
assert(light.hold<heavy.hold and light.slide<heavy.slide)
step(.1)
assert(light.edge==1000 and heavy.edge==1000)
step(.1)
assert(light.edge<1000 and light.edge>972 and heavy.edge==1000)
local prev=light.edge
a.hp=901
step(.02)
assert(light.edge==prev and light.start==prev and light.hp==901)
a.chill,a.shield=3,20
step(.01)
local short=draw(1)
assert(near(short.hp.w,75*.901) and near(short.loss.w,75*prev/1000))
assert(short.guardValue==20 and short.life==901)
a.hp=917
step(.1)
assert(light.edge==917 and draw(1).loss.color==0 and heavy.edge>650)
for _=1,90 do
  local old=heavy.edge
  step(1/60)
  assert(heavy.edge<=old and heavy.edge>=650)
end
assert(heavy.edge==650 and not q.hpMoving)
b.hp=22
step(0)
step(2)
b.hp=12
step(.02)
local low=draw(2,2)
assert(low.loss.w>low.hp.w and low.loss.color==C.hpTrail.low)
b.hp=0
step(.01)
assert(not draw(2).hp and draw(2).loss.w>0)
step(2)
assert(not q.hpMoving and draw(2).loss.color==0)
round=2
a.hp=600
step(.02)
assert(not q.hpMoving,'new round')
a.max=2000
a.hp=500
step(.02)
assert(not q.hpMoving,'max HP changed')
a.hp=400
step(.02)
assert(q.hpMoving)
V.tickHealth(q,nil)
a.hp=300
step(.02)
assert(not q.hpMoving and q.hpBars[1].edge==300,'joined late or returned from panel')
print('HP trail: immediate value, hold, pursuit, healing, repeat hits, shields, low HP and reset OK')
