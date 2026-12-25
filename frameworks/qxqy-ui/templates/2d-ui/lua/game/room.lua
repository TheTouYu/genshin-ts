-- Only the authority accepts moves. Joining mid-round never changes the turn queue.
-- Local play and independent browser clients use the same reducer.
local M={}
local function nextSeat(r,after,active,side)
  for step=1,r.theme.capacity do
    local p=(after+step-1)%r.theme.capacity+1
    if r.members[p] and (not active or r.side[p]) and (not side or side==r.side[p]) then return p end
  end
end
local function open(r)
  r.phase,r.votes,r.side,r.boards,r.turn='lobby',{},{},{},nil
  r.winner,r.reason,r.last,r.mark=0,nil,nil,nil
  r.mode=nil
end
function M.new(theme,rules)
  local r={theme=theme,rules=rules,rev=0,members={},round=0,level=1}
  open(r)
  return r
end
local function accept(r)
  r.rev=r.rev+1
  return true
end
function M.join(r,p)
  if type(p)~='number' or p%1~=0 or p<1 or p>r.theme.capacity or r.members[p] then return false end
  r.members[p]=true
  r.host=r.host or p
  return accept(r)
end
function M.leave(r,p)
  if not r.members[p] then return false end
  local active=r.side[p]
  r.members[p],r.side[p],r.votes[p]=nil,nil,nil
  if r.mark and (p==r.mark.p or r.turn==p) then r.mark=nil end
  if p==r.host then r.host=nextSeat(r,p) end
  if not r.host then open(r)
  elseif active and r.phase=='play' then
    local sides={}
    for _,s in pairs(r.side) do sides[s]=true end
    if not sides[1] or (r.mode=='race' and not sides[2]) then
      r.phase,r.reason='end','参赛方离开，本局未完成'
    elseif r.turn==p then r.turn=nextSeat(r,p,true,active) end
  end
  return accept(r)
end
function M.tally(r)
  local a,b=0,0
  for _,v in pairs(r.votes) do
    if v=='coop' then a=a+1 elseif v=='race' then b=b+1 end
  end
  return a,b
end
local function start(r,mode,level)
  r.boards={r.rules.board(r.theme,level)}
  if mode=='race' then r.boards[2]=r.rules.board(r.theme,level) end
  r.round,r.mode,r.phase,r.side,r.level,r.past=r.round+1,mode,'play',{},level,{}
  r.winner,r.reason,r.last,r.mark=0,nil,nil,nil
  local n=0
  for i=1,r.theme.capacity do
    if r.members[i] and r.votes[i] and r.votes[i]~='watch' then
      r.side[i]=(mode=='race' and n%2 or 0)+1
      n=n+1
    end
  end
  r.turn=nextSeat(r,0,true)
end
function M.localGame(theme,rules,mode,level)
  local r=M.new(theme,rules)
  r.offline=true
  for i=1,(mode=='solo' and 1 or 2) do M.join(r,i);r.votes[i]=mode end
  start(r,mode,level)
  return r
end
-- Race teams alternate equal opportunities. A winning move by blue gives gold
-- its reply. With an odd player count, seats rotate independently inside each team.
local function advance(r,p)
  local s=r.side[p]
  local a,b=r.boards[1],r.boards[2]
  if not b then
    if a.status~='play' then
      r.phase='end'
      r.winner=a.status=='win' and 1 or 0
    else r.turn=nextSeat(r,p,true) end
    return
  end
  if s==2 and (a.status~='play' or b.status~='play') then
    r.phase='end'
    r.winner=a.score==b.score and 0 or (a.score>b.score and 1 or 2)
    return
  end
  r.past[s]=p
  local other=3-s
  r.turn=assert(nextSeat(r,r.past[other] or 0,true,other),'race without opposing seat')
end
function M.act(r,p,op,revision)
  if not r.members[p] then return false,'尚未加入' end
  if revision~=r.rev then return false,'局面已更新，请重试' end
  if r.phase=='lobby' then
    if op=='coop' or op=='race' or op=='watch' then
      if r.votes[p]==op then return false,'已选择' end
      r.votes[p]=op
    elseif op=='start' then
      if p~=r.host then return false,'等待房主开始' end
      local a,b=M.tally(r)
      if a+b<2 then return false,'还需两人选择参赛' end
      if a==b then return false,'票数相同，商量后可以改票' end
      start(r,b>a and 'race' or 'coop',r.level)
    else return false,'请先选择玩法' end
  elseif r.phase=='end' then
    if p~=r.host then return false,'等待房主开启下一局' end
    if op~='again' and op~='next' then return false,'本局已结束' end
    if op=='next' then
      if r.reason or (r.winner==0 and not r.boards[2]) then return false,'先完成本关' end
      r.level=r.level%r.rules.levels+1
    end
    if r.offline then start(r,r.mode,r.level) else open(r) end
  else
    if not r.side[p] then return false,'观战中，可在下一局加入' end
    local suggestion=tonumber(tostring(op):match('^mark(%d+)$'))
    if suggestion then
      if r.mode~='coop' or r.offline or p==r.turn or r.mark then return false,'这一手已有安排' end
      local b=r.boards[1]
      if not b.tiles[suggestion] or (b.kind=='route' and (b.targets[suggestion] or suggestion==b.start)) then
        return false,'请标记可转动的航道'
      end
      r.mark={p=p,i=suggestion}
      return accept(r)
    end
    if p~=r.turn then return false,'等待队友或对手行动' end
    local b=r.boards[r.side[p]]
    if op=='undo' and r.mode~='solo' then return false,'联机不撤步' end
    local i=op=='undo' and op or tonumber(tostring(op):match('^tile(%d+)$'))
    local ok,why=r.rules.action(b,i)
    if not ok then return false,why end
    r.last={p=p,i=i,side=r.side[p]}
    r.mark=nil
    advance(r,p)
  end
  return accept(r)
end
return M
