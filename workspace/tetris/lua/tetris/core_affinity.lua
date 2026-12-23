-- Score a player's live board. The view sees only whole hearts and ownership.
-- Idle time, exhibition boards, spectators and repeated network FX carry no credit.
local M={}
-- Hundredths of a point. The same play earns the same progress whichever
-- portrait is selected. The only playable skill today belongs to Nahida.
local weight={seconds=5,rows=35,damage=.3,healing=.5,reaction=4,skill=25}
local function delta(v,old) return math.max(0,v-(old or v)) end
function M.new(walls,el,log)
  local A,carry={},{}
  local combat,side,lines,damage,heal,casting,last,active,request
  local function award(amount)
    if amount<=0 then return end
    local id=walls.favorite()
    if not id then return end
    carry[id]=(carry[id] or 0)+amount
    local gain=math.floor(carry[id]/100)
    if gain>0 then
      carry[id]=carry[id]%100
      walls.add(id,math.min(gain,100))
      if log then log('affinity '..id..' score='..walls.heart(id)..' target='..(walls.favorite() or 'done')) end
    end
  end
  function A.input(k)
    active=12
    if k=='skill' then request=1.5 end
  end
  function A.tick(a,dt)
    local c=a and not a.spectator and a.combat
    local bi=a and a.myBoard
    local b=c and c.boards and c.boards[bi]
    if not b then
      combat,side,active,request=nil,nil,0,0
      return
    end
    local g=a.myGroup or {}
    local team=a.teams and a.teams[bi]
    local rows=math.max(b.cleared or 0,team and team.lines or 0)
    local dealt,restored=b.damage or 0,b.healing or 0
    local cast=(c.stop or 0)>0 and c.caster==(g.id or bi) or (g.skillLeft or 0)>0
    if combat~=c or side~=bi then
      combat,side,lines,damage,heal,casting,last=c,bi,rows,dealt,restored,cast,c.serial or 0
    end
    local live=not a.paused and not a.result and (active or 0)>0 and dt>0
    local amount=0
    if live then
      local seconds=math.min(active,dt,.25)
      amount=seconds*weight.seconds+delta(rows,lines)*weight.rows+
        delta(dealt,damage)*weight.damage+delta(restored,heal)*weight.healing
      -- Confirm the local skill input against a real cast. Only Nahida is
      -- playable today; equipping someone else's portrait never changes this.
      if cast and not casting and (request or 0)>0 then
        amount=amount+weight.skill
        request=0
      end
    end
    for _,e in ipairs(c.fx or {}) do
      if (e.id or 0)>last then
        last=e.id
        if live and e.kind=='reaction' and e.owner==bi and e.icon and not e.pulse and not e.gift then
          if el.byIcon(e.icon,e.variant) then amount=amount+weight.reaction end
        end
      end
    end
    award(amount)
    lines,damage,heal,casting=rows,dealt,restored,cast
    active=math.max(0,(active or 0)-dt)
    request=math.max(0,(request or 0)-dt)
  end
  return A
end
return M
