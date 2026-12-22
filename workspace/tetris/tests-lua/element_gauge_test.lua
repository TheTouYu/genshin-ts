-- v9.00：所有断言均走落地/施加/消行/时间推进入口，不手填反应产物。
local function mod(n) return dofile('lua/tetris/'..n..'.lua') end
local cfg,E,WIRE=mod('config'),mod('core_element'),mod('core_element_wire')
local P=mod('core_pieces').new{shapes=cfg.SHAPES,cols=10}
local AB=mod('core_arena_board').new{pieces=P,boardModule=mod('core_board'),garbageColor=cfg.COL_GRAY,rows=20}
local function board()
  local c=E.new({AB.newBoard{index=1,cols=10,rows=20},AB.newBoard{index=2,cols=10,rows=20}})
  return c,c.boards[1],c.boards[2]
end
local function tile(c,r,x,el,units)
  c.fields[1].cells[r][x]=cfg.SHAPES.S.color
  if el then return E.put(c,1,r,x,el,nil,false,false,nil,units) end
end
local function names(c)
  local o={}
  for _,e in ipairs(c.fx) do if e.kind=='reaction' then o[#o+1]=e.label end end
  return table.concat(o,'/')
end
local function close(a,b) assert(math.abs(a-b)<.00001,tostring(a)..' vs '..b) end
local T,F,I,D,G,W,A=1,2,3,4,5,6,7
-- 四块完全相同的位置，O 的亮格转到下角后，普通水既能冻又能绽放。
for _,rot in ipairs{0,3} do
  local c,b,enemy=board()
  local f=c.fields[1]
  local function place(n,x,t,yy,rr,cc)
    local p=AB.makePiece(n,P.spawnX(n),1,0)
    f.pieces[1]=p
    for _=1,t do assert(AB.rotate(f,1,1)) end
    while p.x~=x do assert(AB.move(f,1,p.x>x and -1 or 1)) end
    p.y=AB.landingY(f,1,p.cells,p.x,p.y)
    assert(p.y==yy)
    local a=AB.pieceCells(p)
    assert(a[1].row==rr and a[1].col==cc)
    for _,v in ipairs(a) do f.cells[v.row][v.col]=p.color end
    f.pieces[1]=nil
    E.land(c,1,rr,cc,E.ELEMENT[n],p,true)
  end
  place('S',4,0,19,19,5)
  place('I',5,0,17,18,5)
  place('O',5,rot,16,rot==0 and 16 or 17,5)
  place('J',2,2,17,19,4)
  assert(names(c)==(rot==0 and '冻结' or '结晶/冻结/绽放'),names(c))
  assert(b.shield==(rot==0 and 0 or 76) and enemy.chill==5)
  close(E.units(E.at(b,19,5,D)),rot==0 and 1 or .75)
end
-- 同格、两端、同次共边三种几何，冰草存入先后和来水量分别变化。
for _,kind in ipairs{'same','grass','ice','both'} do
  for _,rev in ipairs{true,false} do
    for _,amount in ipairs{1,1.5,2} do
      local c,b,enemy=board()
      local ix,iy=5,20
      local dx,dy=kind=='same' and 5 or 4,kind=='both' and 19 or 20
      local r,x=kind=='same' and 20 or 19,kind=='grass' and 4 or 5
      tile(c,r,x);tile(c,iy,ix);tile(c,dy,dx)
      local function apply(el,y,j) E.apply(c,1,y,j,{el=el}) end
      if rev then apply(I,iy,ix);apply(D,dy,dx) else apply(D,dy,dx);apply(I,iy,ix) end
      assert(#b.marks==2 and names(c)=='')
      E.apply(c,1,r,x,{el=W,units=amount,near=kind~='same'})
      assert(names(c)==(amount==1 and '冻结' or '冻结/绽放'),names(c))
      assert(enemy.chill==5)
      close(E.units(E.at(b,dy,dx,D)),1-(amount-1)/2)
    end
  end
end
-- 小于一手的间隔不白送双反应，过 9 秒出现第一次消耗差异。
for _,t in ipairs{0,.8,8.99,9,27,35.99,36} do
  local c,b=board()
  tile(c,20,5,I)
  E.tick(c,t);tile(c,20,4,D);tile(c,19,4)
  E.land(c,1,19,4,W)
  assert(names(c)==(t<9 and '冻结' or t<36 and '冻结/绽放' or '绽放'),t..names(c))
end
-- 两种来向，两种施加位置，普通等量、强弱、第三者插入和打断。
for _,new in ipairs{T,W} do for _,near in ipairs{false,true} do
  for _,nextHit in ipairs{false,true} do
    local c,b,enemy=board()
    local old=new==T and W or T
    tile(c,20,3,old)
    if near then tile(c,19,3) end
    E.apply(c,1,near and 19 or 20,3,{el=new,near=near})
    assert(names(c)=='感电' and enemy.hp==972 and b.energy==8)
    close(E.units(E.at(b,20,3,W)),.5);close(E.units(E.at(b,20,3,T)),.5)
    E.tick(c,5.99)
    assert(enemy.hp==972 and b.energy==8)
    if nextHit then
      E.apply(c,1,20,3,{el=F})
      assert(names(c)=='超载/蒸发' and enemy.hp==935,names(c))
      assert(not E.at(b,20,3) and c.fields[1].cells[20][3]==0)
      E.tick(c,.01)
      assert(enemy.hp==935 and b.energy==8 and not E.at(b,20,3,T))
    else
      E.tick(c,.01)
      assert(enemy.hp==956 and b.energy==12 and #b.marks==0)
      E.tick(c,20);assert(enemy.hp==956)
    end
  end
end end
for _,strong in ipairs{T,W} do
  local c,b=board()
  tile(c,20,5,T,strong==T and 2 or 1)
  E.apply(c,1,20,5,{el=W,units=strong==W and 2 or 1})
  E.tick(c,6)
  assert(#b.marks==1 and E.units(E.at(b,20,5,strong))==1)
end
do
  local c,b=board()
  tile(c,20,3,T,2)
  E.apply(c,1,20,3,{el=W,units=2})
  E.tick(c,18)
  assert(#b.marks==0 and b.damage==76 and b.energy==20)
end
-- 激化、雷、冰草等有独立槽位，可以单独跟随压行、消耗、发射和删除。
do
  local c,b=board()
  tile(c,17,2,T,2);E.apply(c,1,17,2,{el=D})
  assert(#b.marks==2 and E.at(b,17,2).quick and E.units(E.at(b,17,2,T))==1)
  E.apply(c,1,17,2,{el=T});assert(names(c)=='激化/超激化')
  tile(c,17,7,I);E.apply(c,1,17,7,{el=D})
  for x=1,10 do tile(c,18,x) end
  E.clear(c,1,AB.collapse(c.fields[1]).rows)
  assert(E.at(b,18,7,I) and E.at(b,18,7,D))
  E.clear(c,1,{18});assert(#b.marks==0 and #c.shots==3)
end
-- 扩散一次打多个实格。两份风能先扩雷再扩水，前一轮产生的状态可被下一轮利用。
do
  local c,b=board()
  tile(c,19,4,T);tile(c,19,5);tile(c,20,3,I);tile(c,20,5,D)
  E.apply(c,1,19,4,{el=A})
  assert(names(c)=='扩散/激化/超导',names(c))
  assert(E.at(b,19,5,T).weak and E.at(b,19,5,T).left==22)
  close(E.units(E.at(b,19,4,T)),.5)
  c,b=board()
  tile(c,20,4,T);E.apply(c,1,20,4,{el=W})
  tile(c,20,5)
  E.apply(c,1,20,4,{el=A,units=2})
  assert(names(c)=='感电/扩散/扩散/感电',names(c))
  assert(E.at(b,20,5,T) and E.at(b,20,5,W))
end
-- 水雷被当前落块盖住时导到同一可接触格，计时和余量不能复制或刷新。
for _,el in ipairs{T,W} do
  local c,b,enemy=board()
  tile(c,20,4,el)
  E.tick(c,3)
  tile(c,19,4);tile(c,18,4);tile(c,18,5);tile(c,18,6)
  local p={x=4,y=18,cells={{2,1},{1,1},{1,2},{1,3}}}
  E.land(c,1,19,4,el==T and W or T,p,true)
  assert(#b.marks==2 and not E.at(b,20,4))
  local water,thunder=E.at(b,18,4,W),E.at(b,18,4,T)
  assert(E.units(water)==.5 and E.units(thunder)==.5 and water.pulseAt==9)
  close(E.at(b,18,4,el).left,16.5)
  E.tick(c,1)
  tile(c,17,4)
  E.land(c,1,17,4,F)
  assert(names(c)=='感电/超载/蒸发' and E.units(water)==.25 and not water.pulseAt)
  assert(not E.at(b,18,4) and c.fields[1].cells[18][4]==0)
  local hp=enemy.hp
  E.tick(c,5.5)
  assert(enemy.hp==hp)
end
-- 九格爆破与中心共边或共角，同列飞石落点不同，远处不受影响。
for _,kind in ipairs{'row','diag','col','gap'} do
  local c,b=board()
  tile(c,19,5,T);tile(c,18,5)
  if kind=='row' then tile(c,18,6)
  elseif kind=='diag' then tile(c,19,6)
  elseif kind=='col' then tile(c,20,5)
  else tile(c,18,7) end
  E.land(c,1,18,5,F)
  local p,q=c.shots[1],c.shots[kind=='row' and 2 or 3]
  local center=c.shots[kind=='row' and 3 or 2]
  assert(center.fromRow==19 and center.fromCol==5 and center.board==1)
  if kind=='gap' then assert(p and not q and c.fields[1].cells[18][7]~=0)
  else
    assert(p and q and #c.shots==3)
    if kind=='row' then assert(p.fromRow==q.fromRow)
    elseif kind=='diag' then assert(p.fromCol~=q.fromCol and p.fromRow~=q.fromRow)
    else
      assert(p.fromCol==q.fromCol and p.board==2 and q.board==1)
      E.tick(c,E.NUM.debris/2)
      assert(p.row==20 and center.row==20 and q.row==19)
      E.tick(c,E.NUM.debris/2)
      assert(c.fields[2].cells[20][p.col]~=0 and c.fields[1].cells[20][q.col]~=0)
    end
  end
end
-- 满量同格与产物的差分编码，清除一项不能擦掉另一项。
do
  local c,b=board()
  local m,base={},{}
  local function write(...)
    local a={...}
    for _,v in ipairs(a) do assert(v>=0 and v<2^30 and v%1==0) end
    WIRE.apply(m,E,...)
  end
  tile(c,20,4,I,2);E.apply(c,1,20,4,{el=D})
  WIRE.encode(c,base,write)
  local z=m.combat.boards[1]
  assert(#z.marks==2 and E.at(z,20,4,I).left==72)
  E.apply(c,1,20,4,{el=W,units=2.5})
  WIRE.encode(c,base,write)
  assert(not E.at(z,20,4,I) and E.at(z,20,4,D).left==27 and #z.marks==3)
  E.tick(c,18);WIRE.encode(c,base,write);assert(#z.marks==2)
  E.tick(c,9);WIRE.encode(c,base,write);assert(#z.marks==0)
end
print('element_gauge: O rotation, 24 mixed contacts, 7 age limits, multi-swirl, interrupted pulses, terrain and stacked wire OK')
