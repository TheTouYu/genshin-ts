-- Score a player's live board. The view sees only whole hearts and ownership.
-- Idle time, exhibition boards, spectators and repeated network FX carry no credit.
local M={}
local roles={'nahida','keqing','columbina','ganyu'}
local element={4,1,6,3} -- dendro, electro, hydro, cryo
-- active seconds, rows, damage, healing, related reactions, specialities
local weights={
  {1.7, 9,.05,.42,23,{bloom=16,spread=25,quicken=15}},
  {1.6, 8,.20,.03,24,{charged=12,overload=20,aggravate=24}},
  {2.0, 8,.08,.26,26,{vapor=14,freeze=14,bloom=10}},
  {1.6,15,.07,.05,25,{melt=16,conduct=16,freeze=12,shatter=20}},
}
local function delta(v,old) return math.max(0,v-(old or v)) end
function M.new(walls,el)
  local A,carry={}, {0,0,0,0}
  local combat,side,lines,damage,heal,casting,last,active,request
  local function award(i,amount)
    if amount<=0 or walls.unlocked(roles[i]) or walls.heart(roles[i])>=100 then return end
    carry[i]=carry[i]+amount
    local gain=math.floor(carry[i]/100)
    if gain>0 then
      carry[i]=carry[i]%100
      walls.add(roles[i],math.min(gain,100))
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
    if live then
      local seconds=math.min(active,dt,.25)
      for i,w in ipairs(weights) do
        award(i,seconds*w[1]+delta(rows,lines)*w[2]+delta(dealt,damage)*w[3]+delta(restored,heal)*w[4])
      end
      -- Confirm the local skill input against a real cast. Only Nahida is
      -- playable today; equipping someone else's portrait never changes this.
      if cast and not casting and (request or 0)>0 then
        award(1,75)
        request=0
      end
    end
    for _,e in ipairs(c.fx or {}) do
      if (e.id or 0)>last then
        last=e.id
        if live and e.kind=='reaction' and e.owner==bi and e.icon and not e.pulse and not e.gift then
          local p=el.byIcon(e.icon,e.variant)
          if p then
            for i,w in ipairs(weights) do
              local related=p.a==element[i] or p.b==element[i]
              award(i,3+(related and w[5] or 0)+(w[6][p.kind] or 0))
            end
          end
        end
      end
    end
    lines,damage,heal,casting=rows,dealt,restored,cast
    active=math.max(0,(active or 0)-dt)
    request=math.max(0,(request or 0)-dt)
  end
  return A
end
return M
