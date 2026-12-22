-- 随机分布、空中接触、产物落地、存取防刷、镜像差分。
local function mod(n) return dofile('lua/tetris/'..n..'.lua') end
local C,E,EW=mod('config'),mod('core_element'),mod('core_element_wire')
local P=mod('core_pieces').new{shapes=C.SHAPES,cols=10}
local AB=mod('core_arena_board').new{pieces=P,boardModule=mod('core_board'),garbageColor=C.COL_GRAY,rows=20}
local function board()
  local c=E.new({AB.newBoard{index=1,cols=10,rows=20,groupIds={1,2}},AB.newBoard{index=2,cols=10,rows=20}})
  return c,c.boards[1],c.boards[2]
end
local function piece(c,id,x,y,word)
  local p=AB.makePiece('O',x,y,0)
  c.fields[1].pieces[id]=p
  p.aura=word
  E.open(c,1,p,id)
  return p
end
local function lock(c,p)
  local f=c.fields[1]
  local id=f.pieces[1]==p and 1 or 2
  local res=AB.settleLock(f,id,function()
    E.land(c,1,p.y,p.x,5,p,false,id)
  end)
  E.clear(c,1,res.rows)
end
local T,F,I,D,G,W,A=1,2,3,4,5,6,7
local draws,counts,triggered=70000,{0,0,0,0},0
do
  local rng={auraSeed=1522749}
  local c=board()
  local mixed,special=0,0
  for i=1,draws do
    local name=C.BAG[(i-1)%7+1]
    local word=E.draw(rng,name)
    local n=0
    local hetero=false
    for j=1,4 do
      local id=E.rune(word,j)
      if id then
        assert(id>0 and id<=7)
        n=n+1
        if id~=E.ELEMENT[name] then hetero=true end
      end
    end
    if n>1 then special=special+1 end
    if i%7==0 then assert(special==1); special=0 end
    counts[n]=counts[n]+1
    if hetero then
      mixed=mixed+1
      local p=AB.makePiece(name,3,1,0);p.aura=word
      if E.open(c,1,p,1)>0 then triggered=triggered+1 end
      assert(#c.boards[1].marks==0 and not c.air)
      c.boards[2].hp=1000
    end
  end
  for i,ratio in ipairs{6/7,21/189,5/189,1/189} do assert(math.abs(counts[i]/draws-ratio)<.006) end
  assert(mixed/draws>.035 and mixed/draws<.06 and triggered/draws>.015 and triggered/draws<.035)
end
-- 新块内部只在共边处反应。反复换出不再次触发，不把已经花掉的印补回来。
do
  local c,b,enemy=board()
  local p=piece(c,1,4,1,I|(F<<4))
  assert(b.damage==30 and enemy.hp==970 and p.aura==0 and not next(p.details))
  assert(c.metrics[1].spawn==1 and c.fx[1].air)
  local r=AB.makePiece('O',4,1,0);E.open(c,1,r,1,p)
  assert(r.aura==0 and b.damage==30 and c.metrics[1].draw2==1)
  p.y=19;lock(c,p)
  assert(#b.marks==0 and b.damage==30)
end
-- 空中两股相遇：有距离、接触、持续贴着、分开、再接触、存取、落地。
for _,mode in ipairs{'freeze','charged','quicken','overload'} do
  local c,b,other=board()
  local old=mode=='freeze' and I or T
  local new=mode=='quicken' and D or mode=='overload' and F or W
  local a=piece(c,1,2,3,old<<4)
  local p=piece(c,2,5,3,new)
  assert(E.air(c,1,p,2)==0)
  assert(AB.move(c.fields[1],2,-1) and E.air(c,1,p,2)==1)
  assert(#b.marks==0 and b.damage>0 and c.metrics[1].team==1 and c.fx[1].air)
  if mode=='quicken' then assert(a.aura==0x8888) end
  local hp=other.hp
  assert(E.air(c,1,a,1)==0 and E.air(c,1,p,2)==0)
  p.x=5;E.air(c,1,p,2);p.x=4;E.air(c,1,p,2)
  assert(other.hp==hp and c.metrics[1].team==1)
  local q=AB.makePiece('O',4,3,0);E.open(c,1,q,2,p)
  assert(q.aura==p.aura and q.birth==p.birth)
  a.y=19;lock(c,a)
  assert(other.hp==hp)
  if mode=='freeze' then assert(other.chill==5 and E.at(b,19,3,10))
  elseif mode=='charged' then
    assert(E.at(b,19,3,W) and E.at(b,19,3,T))
    E.tick(c,6);assert(other.hp==hp-12 and #b.marks==0)
  elseif mode=='quicken' then assert(E.at(b,19,3,8).area and #b.marks==4)
  else assert(#c.shots==4 and b.cleared==0) end
end
-- 新鲜两格雷触到一份冰，两个格都有雷余量，仅一次超导。
do
  local c,b,enemy=board()
  local p=piece(c,1,2,18,T<<8|T<<12)
  c.fields[1].cells[20][2]=C.SHAPES.S.color
  E.put(c,1,20,2,I)
  lock(c,p)
  assert(b.damage==15 and enemy.superconduct==18 and #b.marks==2)
  for i=2,3 do assert(E.units(E.at(b,19,i,T))==1) end
end
do
  local c=board()
  local base,mirror,n={},{},0
  local function send(...)
    for _,v in ipairs{...} do assert(v>=0 and v<2^30) end
    if (...)&15==14 then n=n+1 end
    EW.apply(mirror,E,...)
  end
  c.runes={}
  for i=1,5 do c.runes[i]={cur=0x8421+i,next=0x7762+i,hold=0x4441+i} end
  local p=piece(c,1,3,1,I|(F<<4))
  EW.encode(c,base,send);EW.encode(c,base,send)
  assert(n==5 and mirror.combat.fx[1].air)
  c.runes[3].cur=0;EW.encode(c,base,send);assert(n==6 and mirror.combat.runes[3].cur==0)
  for i=1,5 do
    local r=mirror.combat.runes[i]
    assert(r.hold==0x4441+i and r.next==0x7762+i)
  end
end
print(string.format('element_air: %d draws %d/%d/%d/%d, %d immediate (%.2f%%), 4 cooperative, held, linked, delta OK',
  draws,counts[1],counts[2],counts[3],counts[4],triggered,triggered/draws*100))
