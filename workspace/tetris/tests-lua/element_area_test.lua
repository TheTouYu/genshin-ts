-- 四个实格共享同一份印。每次从落块建状态，不能直接给测试盘塞四枚单格印。
local function mod(n) return dofile('lua/tetris/'..n..'.lua') end
local cfg,E,Wire=mod('config'),mod('core_element'),mod('core_element_wire')
local P=mod('core_pieces').new{shapes=cfg.SHAPES,cols=16}
local AB=mod('core_arena_board').new{pieces=P,boardModule=mod('core_board'),garbageColor=cfg.COL_GRAY,rows=20}
local function board()
  return E.new({AB.newBoard{index=1,cols=16,rows=20},AB.newBoard{index=2,cols=16,rows=20}})
end
local function write(c,p)
  local cells,last={},1
  for i,pt in ipairs(p.cells) do
    local r,x=p.y+pt[1]-1,p.x+pt[2]-1
    cells[i]={r,x}
    if r>cells[last][1] then last=i end
    c.fields[1].cells[r][x]=p.color
  end
  return cells,last
end
local function drop(c,core,name,rot,x,y)
  local p=AB.makePiece(name or 'O',x or 13,y or 18,rot or 0)
  local cells,i=write(c,p)
  local r,j=table.unpack(cells[i])
  p.aura=4<<((i-1)*4)
  c.fields[1].cells[r+1][j]=p.color
  E.put(c,1,r+1,j,core and 6 or 1)
  assert(E.land(c,1,r,j,4,p)==1)
  local id
  for _,pt in ipairs(cells) do
    local m=E.at(c.boards[1],pt[1],pt[2],core and 9 or 8)
    assert(m and m.area and m.left==(core and 18 or 20))
    id=id or m.area
    assert(m.area==id)
  end
  return cells,id
end
local function count(b,id)
  local n=0
  for _,m in ipairs(b.marks) do if m.area and (not id or m.area==id) then n=n+1 end end
  return n
end
local trials=0
for _,name in ipairs{'I','J','L','O','S','T','Z'} do
  for rot=0,3 do for i=1,4 do
    for _,branch in ipairs{{false,1,64,0},{false,4,52,0},{true,1,96,1},{true,2,92,3}} do
      local core,el,hit,shots=table.unpack(branch)
      local c=board()
      local cells,id=drop(c,core,name,rot,5,15)
      local r,x=table.unpack(cells[i])
      local b,enemy=c.boards[1],c.boards[2]
      local hp=enemy.hp
      assert(count(b,id)==4 and E.apply(c,1,r,x,{el=el,units=.25})==1)
      assert(count(b,id)==(core and 0 or 4) and #c.shots==shots)
      E.flush(c)
      assert(hp-enemy.hp==hit and #c.sprouts==(el==4 and 1 or 0))
      trials=trials+1
    end
  end end
end
for _,core in ipairs{true,false} do
  local c=board()
  local cells,id=drop(c,core)
  -- 旁边再落一块已有空中产物的 O，避免新的草印先打出蔓激化。
  local p=AB.makePiece('O',15,18,0)
  write(c,p)
  p.aura=0
  p.details={{{el=4,quick=not core,state=core and 'core' or nil,left=core and 18 or 20}}}
  E.land(c,1,18,15,4,p)
  local other=E.at(c.boards[1],18,15,core and 9 or 8).area
  local mirror,base={},{}
  local function sync()
    Wire.encode(c,base,function(...)
      for _,w in ipairs{...} do assert(w>=0 and w<1<<30) end
      Wire.apply(mirror,E,...)
    end)
    local b=mirror.combat.boards[1]
    for _,m in ipairs(c.boards[1].marks) do
      local a=E.at(b,m.row,m.col,E.slot(m))
      assert(a and math.abs(a.left-m.left)<.051)
      if m.area then assert(count(b,a.area)==count(c.boards[1],m.area)) end
    end
    assert(count(b)==count(c.boards[1]))
  end
  sync()
  -- 移走第一个坐标，剩余三格仍与旁边的同色印分开。
  local r,x=table.unpack(cells[1])
  E.remove(c.boards[1],r,x,core and 9 or 8)
  c.fields[1].cells[r][x]=0
  sync()
  assert(count(c.boards[1],id)==3 and count(c.boards[1],other)==4)
  for j=1,16 do c.fields[1].cells[19][j]=1 end
  E.clear(c,1,AB.collapse(c.fields[1]).rows)
  sync()
  assert(count(c.boards[1])==(core and 0 or 3))
  assert(#c.sprouts==(core and 2 or 0))
  assert(c.boards[1].body[19*32+16]==other//2)
  local a=board()
  drop(a,core)
  E.tick(a,20)
  assert(count(a.boards[1])==0 and #a.sprouts==(core and 1 or 0))
end
-- 两个打点碰到同一份印，一手只吃一次奖励，下一手可以继续激化。
local c=board()
drop(c,false)
local p=AB.makePiece('O',13,16,0)
write(c,p)
p.aura=0x1111
E.land(c,1,17,13,1,p)
assert(c.metrics[1].r_aggravate==1)
E.apply(c,1,19,14,{el=1})
assert(c.metrics[1].r_aggravate==2)
-- 受赠在被击中块上挂印，不占邻块，也不增加受赠链的伤害。
local a=board()
local raw=AB.makePiece('O',1,1,0)
write(a,raw)
raw.aura=4
E.land(a,1,1,1,4,raw)
E.impact(a,1,1,6,20,nil,nil,nil,true)
assert(count(a.boards[1])==4 and a.boards[1].damage==0)
E.impact(a,1,2,2,20,nil,nil,nil,true)
E.flush(a)
assert(count(a.boards[1])==0 and a.boards[1].damage==0)
print('four-cell marks: '..trials..' contacts, two zones, line shift, timer, gift and wire OK')
