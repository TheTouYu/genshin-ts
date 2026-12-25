-- A board is completely reproducible from a brief, level and ordered actions.
-- Ports are N=1, E=2, S=4, W=8. A pipe only conducts through reciprocal ports.
local R={levels=6}
local dir={{0,-1,1,4},{1,0,2,8},{0,1,4,1},{-1,0,8,2}}
local function rotate(v) return (v*2)%16+math.floor(v/8) end
-- Linked tiles are introduced after two unassisted boards. The route partners
-- each have three ports. Flower centres are spaced so their crosses do not overlap.
local twins={
  route={[3]={6,11},[4]={12,9},[5]={17,8},[6]={13,14}},
  flip={[3]={1,16},[4]={7,19},[5]={3,23},[6]={7,20}},
}
local function adjacent(b,i,visit)
  local x,y=(i-1)%b.n,math.floor((i-1)/b.n)
  for _,d in ipairs(dir) do
    local a,c=x+d[1],y+d[2]
    if a>=0 and c>=0 and a<b.n and c<b.n then visit(c*b.n+a+1,d[3],d[4]) end
  end
end
local function flip(b,i)
  b.tiles[i]=1-b.tiles[i]
  adjacent(b,i,function(j) b.tiles[j]=1-b.tiles[j] end)
  b.parity[i]=not b.parity[i]
end
local function change(b,i,back)
  local function single(j)
    if b.kind=='flip' then flip(b,j)
    else
      for _=1,back and 3 or 1 do b.tiles[j]=rotate(b.tiles[j]) end
    end
  end
  single(i)
  if b.link[i] then single(b.link[i]) end
end
local function resolve(b)
  b.power,b.depth,b.score={},{},0
  if b.kind=='route' then
    local q={b.start}
    b.power[b.start],b.depth[b.start]=true,0
    local k=1
    while k<=#q do
      local i=q[k]
      adjacent(b,i,function(j,a,c)
        if not b.power[j] and b.tiles[i]&a~=0 and b.tiles[j]&c~=0 then
          b.power[j],b.depth[j]=true,b.depth[i]+1
          q[#q+1]=j
        end
      end)
      k=k+1
    end
  else
    for i,v in ipairs(b.tiles) do b.power[i]=v==1 end
  end
  for i in pairs(b.targets) do if b.power[i] then b.score=b.score+1 end end
  b.status=b.score==b.total and 'win' or (b.used>=b.limit and 'loss' or 'play')
end

-- Adjacent branches in the solved drawing. Unused tiles deliberately offer detours.
local maps={
  {4,{5,6,7,8},{6,10,14,15,16}},
  {4,{13,9,10,6,7,3,4},{10,11,12},{6,5,1}},
  {4,{1,5,6,10,11,7,8,4},{6,2,3},{11,15,14,13}},
  {5,{11,12,7,8,9,14,15},{7,6,1},{9,4,5},{12,17,18,23,24,25}},
  {5,{21,16,17,12,13,8,9,4,5},{8,7,2,1},{13,14,19,20},{17,22,23,24,25}},
  {5,{3,8,13,12,17,16,21},{12,7,6,1},{13,14,9,10,5},{14,19,18,23,24,25}},
}
local function connect(b,i,j)
  adjacent(b,i,function(t,a,c)
    if t==j then b.solution[i]=b.solution[i]|a; b.solution[j]=b.solution[j]|c end
  end)
end
function R.board(theme,lv)
  local m=assert(maps[lv])
  local b={kind=theme.kind,lv=lv,n=m[1],tiles={},targets={},total=0,used=0,
    parity={},solution={},path={},status='play',history={},link={}}
  local pair=twins[theme.kind][lv]
  if pair then
    b.link[pair[1]]=pair[2]
    b.link[pair[2]]=pair[1]
  end
  local seed=(theme.seed+lv*71)%65521
  local function rand(n) seed=(seed*251+17)%65521;return seed%n+1 end
  local n=b.n*b.n
  if b.kind=='route' then
    b.start=m[2][1]
    for i=1,n do b.solution[i]=0 end
    for k=2,#m do
      local branch=m[k]
      for j=2,#branch do connect(b,branch[j-1],branch[j]) end
      b.targets[branch[#branch]]=true
      b.total=b.total+1
    end
    for i=1,n do
      local port=b.solution[i]
      if port==0 then
        b.tiles[i]=({3,6,9,12,5,10})[rand(6)]
      else
        b.tiles[i]=port
        if not (i==b.start or b.targets[i] or port==15 or b.link[i]) then b.path[#b.path+1]=i end
      end
    end
    for j=#b.path,2,-1 do
      local k=rand(j)
      b.path[k],b.path[j]=b.path[j],b.path[k]
    end
    if pair then
      for _,id in ipairs(pair) do assert(({[7]=true,[11]=true,[13]=true,[14]=true})[b.tiles[id]]) end
      table.insert(b.path,1,pair[1])
    end
    local cost=0
    for j=1,math.min(lv+2,#b.path) do
      local i=b.path[j]
      local steps=(lv<3 or b.tiles[i]==5 or b.tiles[i]==10) and 1 or rand(3)
      for _=1,steps do change(b,i,true) end
      cost=cost+steps
    end
    b.par=cost
  else
    b.total=n
    for i=1,n do b.targets[i]=true;b.tiles[i]=1 end
    local indices={}
    for i=1,n do if not b.link[i] then indices[#indices+1]=i end end
    b.par=lv+1
    if pair then change(b,pair[1]) end
    for _=pair and 2 or 1,b.par do change(b,table.remove(indices,rand(#indices))) end
  end
  b.limit=b.par+math.max(2,5-lv)
  resolve(b)
  -- Some combinations can already open a detour. Keep every start playable.
  if b.status=='win' then
    if b.kind=='route' then
      local i=b.path[1]
      for _=1,3 do change(b,i,true);b.par=b.par+1;resolve(b);if b.status~='win' then break end end
      if b.status=='win' then
        for j,v in ipairs(b.solution) do if v~=0 then b.tiles[j]=v end end
        for _,j in ipairs(b.path) do change(b,j,true) end
        b.par=#b.path
      end
    else change(b,1);b.par=b.par+1 end
    b.limit=b.par+math.max(2,5-lv)
    resolve(b)
  end
  assert(b.status=='play','already solved')
  return b
end
function R.hint(b)
  if b.status~='play' then return end
  if b.kind=='flip' then
    for i=1,#b.tiles do if b.parity[i] then return i end end
  else
    local best,rank
    for _,i in ipairs(b.path) do
      if b.tiles[i]~=b.solution[i] then
        local r=0
        adjacent(b,i,function(j,a,c)
          if b.power[j] and b.tiles[j]&c~=0 and b.solution[i]&a~=0 then r=1 end
        end)
        if not rank or r>rank then best,rank=i,r end
      end
    end
    return best
  end
end
function R.action(b,i)
  if b.status~='play' then return false,'本局已经结束' end
  if i=='undo' then
    if #b.history==0 then return false,'还没有可以撤回的操作' end
    i=table.remove(b.history)
    change(b,i,true)
    b.used=b.used-1
  else
    if type(i)~='number' or i%1~=0 or not b.tiles[i] then return false,'请点选盘内的一格' end
    if b.kind=='route' and (b.targets[i] or b.start==i) then return false,'灯塔固定，转动相邻航道' end
    b.history[#b.history+1]=i
    change(b,i)
    b.used=b.used+1
  end
  resolve(b)
  return true
end
-- Local medals are an optional goal. Hints remain unlimited and never cost a move.
function R.stars(b,assisted)
  if b.status~='win' then return 0 end
  if assisted then return 1 end
  return b.used<=b.par and 3 or 2
end
return R
