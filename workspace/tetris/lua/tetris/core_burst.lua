-- 元素对战的战场变化。仍由房主推进，镜像只画在途目标和附着后的真实形状。
local M = {}
local min,max=math.min,math.max
local edges={{0,-1},{0,1},{-1,0},{1,0}}
local one={{1,1}}
local function free(f,ab,r,x)
  return r>=1 and r<=f.rows and x>=1 and x<=f.cols and f.cells[r][x]==0
     and not ab.collidesPieces(f,one,x,r,nil)
end
local function eject(t,v)
  for k,u in ipairs(t) do if u==v then table.remove(t,k); return end end
end
-- 三行最多需要 3*(宽-1) 颗。先抢救最满的行，同满度取低行，不制造新行。
-- 同盘多组放大时预留各自的目的地，不能站进活动块。
local function reserved(c,s,r,x)
  for _,o in ipairs(c.sprouts) do
    if o~=s and o.board==s.board and o.row==r and o.col==x then return true end
  end
  for _,o in ipairs(c.seeds) do
    if o~=s and o.board==s.board and o.row==r and o.col==x then return true end
  end
end
-- 被冻结的活动块不跟随压行。补最后一格前，检查掉下来的一行是否会穿过它。
-- 追上后粘住的第五格也占空间。未补满的行仍然可以正常收球。
local function safeClear(c,bi,row)
  if c.boards[bi].chill<=0 then return true end
  local f=c.fields[bi]
  for _,p in pairs(f.pieces) do
    for _,v in ipairs(p.cells) do
      local r,x=p.y+v[1]-1,p.x+v[2]-1
      if r>1 and r<row and f.cells[r-1][x]~=0 then return false end
    end
  end
  return true
end
local function canFill(c,s,ab,r,x)
  local f=c.fields[s.board]
  if not free(f,ab,r,x) or reserved(c,s,r,x) then return false end
  if c.boards[s.board].chill<=0 then return true end
  for j=1,f.cols do if j~=x and f.cells[r][j]==0 then return true end end
  return safeClear(c,s.board,r)
end
local function aim(c,s,ab)
  local f=c.fields[s.board]
  local holes,row,col=f.cols
  for y=f.rows,1,-1 do
    local n,goal=0,nil
    for x=1,f.cols do
      if f.cells[y][x]==0 then
        n=n+1
        if not goal and free(f,ab,y,x) and not reserved(c,s,y,x) then goal=x end
      end
    end
    if goal and n<holes and (not s.remaining or n<=s.remaining) and (n>1 or safeClear(c,s.board,y)) then
      holes,row,col=n,y,goal
      if holes==1 then break end
    end
  end
  return row,col
end
function M.cast(c,g)
  c.stop,c.caster=c.stopTotal,g.id
  local f=c.fields[g.board]
  local s={board=g.board,group=g.id,remaining=3*(f.cols-1),lines=0,t=0,wait=0}
  c.seeds[#c.seeds+1]=s
  return s
end

-- 仅成功命中的一颗消耗预算。旧目标若已经被玩家占用，重新瞄准，不隔空改格。
-- 原核优先补最接近消行的缺口。落地时重查活动块，失效就重选。
local function grow(c,dt,ab,element,color,complete)
  for i=#c.sprouts,1,-1 do
    local s=c.sprouts[i]
    local f=c.fields[s.board]
    s.t=s.t+dt
    if s.wait then s.wait=s.wait-dt end
    if s.row and s.wait<=1e-7 then
      if canFill(c,s,ab,s.row,s.col) then
        f.cells[s.row][s.col]=color
        s.done=true
        local res=ab.collapse(f,nil,c.boards[s.board].chill>0)
        if res.cleared>0 then
          local muted=c.muted
          c.muted=s.gift or muted
          complete(f.groupIds[1] or s.board,res,true)
          c.muted=muted
        end
      else s.row=nil end
    end
    if s.done or s.t>=4 then table.remove(c.sprouts,i)
    elseif not s.row then
      s.row,s.col=aim(c,s,ab)
      if s.row then
        s.wait=element.NUM.sprout
        element.fx(c,'sprout',s.board,s.wait,{fromBoard=s.board,fromRow=s.fromRow,fromCol=s.fromCol,
          row=s.row,col=s.col,el=4})
      end
    end
  end
end
function M.seeds(c,dt,ab,element,color,complete)
  grow(c,dt,ab,element,color,complete)
  for i=#c.seeds,1,-1 do
    local s=c.seeds[i]
    local f=c.fields[s.board]
    s.t=s.t+dt
    s.wait=s.wait-dt
    if s.wait<=1e-7 and s.row then
      local r,x=s.row,s.col
      s.row,s.col=nil,nil
      if canFill(c,s,ab,r,x) then
        f.cells[r][x]=color
        s.remaining=s.remaining-1
        local res=ab.collapse(f,nil,c.boards[s.board].chill>0)
        if res.cleared>0 then
          s.lines=s.lines+res.cleared
          complete(s.group,res)
        end
      end
    end
    if s.lines>=3 or s.t>=7 or s.remaining<=0 then
      table.remove(c.seeds,i)
    elseif s.wait<=1e-7 then
      s.row,s.col=aim(c,s,ab)
      if s.row then
        s.wait=min(.24,2.3/f.cols)
        element.fx(c,'seed',s.board,s.wait,{group=s.group,row=s.row,col=s.col,el=4})
      else s.wait=.12 end
    end
  end
end

-- 普通局给足开场空间，死斗第三块开始保证追击，之后可能成对。换块继承追击。
M.PURSUIT={timed={after=4,every=12,at=5,percent=9},deep={after=2,every=4,at=2,percent=25,duo=24}}
function M.chase(c,g,seed)
  if not c or c.practice or not g.piece or g.tracker then return end
  local n=g.pieceCount or 0
  local odds=c.deathmatch and M.PURSUIT.deep or M.PURSUIT.timed
  local hash=((seed%65536)*193+(g.id*1597)+n*8219)%65521
  hash=math.floor((hash*1.0*hash+7907)%65521)
  if not g.carry and (n<odds.after or (hash%100>=odds.percent and n%odds.every~=odds.at)) then return end
  local pair=not not (g.carry==2 or (not g.carry and odds.duo and (hash//100)%100<odds.duo))
  local f=c.fields[g.board]
  local o={board=g.board,group=g.id,col=hash%2==0 and 1 or f.cols,row=8+(hash%6),
    t=0,dur=g.carry and .18 or 1.45,pair=pair}
  g.carry=nil
  g.tracker=o
  c.pursuit[#c.pursuit+1]=o
end
function M.hold(g)
  if g.piece and g.piece.cells[5] then g.carry=g.piece.cells[6] and 2 or 1 end
end
function M.detach(c,g)
  if g.tracker then eject(c.pursuit,g.tracker); g.tracker=nil end
end

-- 按追踪块实际来向，找距离它最近且与本块共边的空格。
local function contact(f,ab,p,o)
  local br,bc,best
  for i=1,4 do
    local v=p.cells[i]
    for _,d in ipairs(edges) do
      local r,x=p.y+v[1]+d[1]-1,p.x+v[2]+d[2]-1
      if free(f,ab,r,x) then
        local w=(o.row-r)^2+(o.col-x)^2
        if not best or w<best then br,bc,best=r,x,w end
      end
    end
  end
  return br,bc
end
function M.attach(c,g,ab)
  local o,p=g.tracker,g.piece
  if not o or not p then return true end
  local f=c.fields[g.board]
  local r,x=contact(f,ab,p,o)
  -- 封闭洞口由最后一步进入，沿原路径退到最近可接触处。绝不覆盖已有格子。
  while not r and p.y>1 and ab.canMove(f,g.id,0,-1) do
    p.y=p.y-1
    r,x=contact(f,ab,p,o)
  end
  if not r then return false end
  p.cells[5]={r-p.y+1,x-p.x+1}
  if o.pair then
    local best
    for _,d in ipairs(edges) do
      local y,j=r+d[1],x+d[2]
      if free(f,ab,y,j) then
        local score=(y-o.row)^2+(j-o.col)^2
        if not best or score<best then best=score; p.cells[6]={y-p.y+1,j-p.x+1} end
      end
    end
  end
  M.detach(c,g)
  return true
end
function M.seal(c,g)
  local o,p=g.tracker,g.piece
  local best
  -- 只在落锁、上下左右全封死时合并。保留第一格的元素，优先贴住来向一侧。
  for i=2,4 do
    local v=p.cells[i]
    local w=(o.row-p.y-v[1]+1)^2+(o.col-p.x-v[2]+1)^2
    if not best or w<best then best,p.corrupt=w,i end
  end
  M.detach(c,g)
end
function M.pursue(c,dt,groups,ab)
  for _,g in ipairs(groups) do
    local o,p=g.tracker,g.piece
    if o and p and (c.boards[g.board].chill or 0)<=0 then
      local r,x=contact(c.fields[g.board],ab,p,o)
      o.t=o.t+dt
      if o.t>=o.dur then M.attach(c,g,ab)
      elseif r then
        local m=min(1,dt/(o.dur-o.t+dt))
        o.row=o.row+(r-o.row)*m
        o.col=o.col+(x-o.col)*m
      end
    end
  end
end
return M
