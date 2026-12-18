-- Opening move. One real I piece, one gap. Board and collision code are shared with play.
-- 53 -> 69 is the existing team-only relay. Only the mate may affect this pair.
local M = { TAG=15107 }
local H,V={{1,1},{1,2},{1,3},{1,4}},{{1,1},{2,1},{3,1},{4,1}}

function M.new(spec)
  local B=spec.board.new{cols=10,rows=12}
  local P={grid=B.newBoard(),x=5,vertical=false,age=0,idle=0,role=spec.role or 'solo',
    mate=spec.mate or 0,rev=0,remoteRev=0,match=spec.match or 0,round=spec.round or 0}
  local palette=spec.colors
  P.paired=P.mate>0 and P.role~='solo'
  -- Each side owns one axis. Re-send the last state, never a relative command.
  local repeatAt,retries
  -- Match the four illustrated rows. The empty column is the actual solution.
  local rows={{1,1,3,3,3,0,3,3,7,7},{1,1,2,3,3,0,3,7,7,1},
    {2,2,2,1,1,0,3,3,1,1},{7,7,7,7,3,0,3,3,3,1}}
  for i,row in ipairs(rows) do
    for x,index in ipairs(row) do P.grid[i+8][x]=palette[index] or 0 end
  end
  local E=spec.combat
  P.color=spec.ice or palette[1]
  if E then
    P.grid[9][5]=spec.fire or palette[7]
    P.combat=E.new({{rows=12,cols=10,cells=P.grid,groupIds={1},pieces={}}},{practice=true})
    E.put(P.combat,1,9,5,2,E.NUM.life)
  end
  local function send(repeatOnly)
    if P.mate==0 or not spec.send then return end
    if not repeatOnly then
      P.rev=P.rev+1
      retries,repeatAt=2,P.age+.22
    end
    local word=P.x | (P.vertical and 16 or 0) | (P.cleared and 32 or 0) | (P.rev << 6) | ((P.round & 31) << 22)
    spec.send(53,M.TAG,P.match,word,P.mate,P.round)
  end
  function P.cells() return P.vertical and V or H end
  function P.left() return P.vertical and P.x or math.min(7,math.max(1,P.x-1)) end
  function P.landing() return 3+B.dropRows(P.grid,P.cells(),P.left(),3) end
  function P.can(a)
    if P.cleared then return false end
    if not P.paired then return true end
    return (a=='rot' and P.role=='rotate') or (a~='rot' and P.role=='action')
  end
  local function drop()
    -- A missed placement stays recoverable. Never award a clear on a missed input.
    if not P.vertical or P.x~=6 then P.miss=P.age+0.24 return false end
    local y=P.landing()
    B.lock(P.grid,V,P.x,y,P.color)
    if E then
      -- 演练也用正式落块结算，但这两格属于独立练习盘，不计入战斗和成就。
      E.land(P.combat,1,y,P.x,3,{name='I',cells=V,x=P.x,y=y,aura=3},true,1)
      for _,e in ipairs(P.combat.fx) do if e.kind=='reaction' then P.reaction=e;break end end
    end
    if B.clearRows(P.grid)==4 then
      if E then E.clear(P.combat,1,{9,10,11,12}) end
      P.cleared=P.age
      P.combo=P.paired and P.remoteRev>0
      if spec.success then spec.success() end
      return true
    end
  end
  function P.action(a)
    if not P.can(a) then return false end
    if a=='rot' then P.vertical=not P.vertical
    elseif a=='left' or a=='right' then
      P.x=math.min(P.vertical and 10 or 8,math.max(P.vertical and 1 or 2,P.x+(a=='left' and -1 or 1)))
    elseif a=='hard' then
      if not drop() then return false end
    else return false end
    P.idle=0
    send()
    return true
  end
  function P.receive(pkt)
    if P.cleared or P.mate==0 or pkt.from~=P.mate or pkt.a~=P.mate or pkt.b~=M.TAG
      or pkt.c~=P.match or pkt.e~=spec.self or pkt.kind~=69 then return end
    local w=pkt.d or 0
    if (w>>22)~=(P.round&31) then return end
    local rev,x=(w>>6)&65535,w&15
    if rev<=P.remoteRev or x<1 or x>10 then return end
    P.remoteRev=rev
    if (w&32)~=0 and x==6 and (w&16)~=0 then P.vertical,P.x=true,x drop() return end
    if P.role=='action' then
      if P.vertical~=((w&16)~=0) and spec.sound then spec.sound('rotate') end
      P.vertical=(w&16)~=0
    elseif P.role=='rotate' then
      if P.x~=x and spec.sound then spec.sound('move') end
      P.x=x
    end
    P.idle=0
  end
  function P.hint()
    if P.cleared or P.idle<1.05 then return end
    local a=not P.vertical and 'rot' or P.x<6 and 'right' or P.x>6 and 'left' or 'hard'
    if P.can(a) then return a end
  end
  function P.tick(dt)
    P.age,P.idle=P.age+dt,P.idle+dt
    if retries and retries>0 and P.age>=repeatAt then
      send(true)
      retries,repeatAt=retries-1,P.age+.28
    end
    -- A late joint clear still cannot extend the shared deadline.
    if P.paired and P.age>=30 then return true end
    if P.cleared then return P.age-P.cleared>=(P.paired and 1.05 or .68) end
    return not P.paired and P.age>=10
  end
  return P
end
return M
