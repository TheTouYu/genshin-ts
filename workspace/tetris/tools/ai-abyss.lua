-- lua53 tools/ai-abyss.lua
-- 31 deterministic deathmatch seeds, human idle. Inspect the first 30 AI locks
-- before long-term survivor bias. A hole is any empty cell below solid terrain.
local function mod(n) return require("lua.tetris."..n) end
local cfg,E=mod('config'),mod('core_element')
local B=mod("core_burst")
local S={pieces=mod('core_pieces').new{shapes=cfg.SHAPES,cols=cfg.COLS},boardModule=mod('core_board'),
    arenaBoard=mod('core_arena_board'),rngModule=mod('core_rng'),skill=mod('core_mp_skill'),
    num=cfg.NUM,bag=cfg.BAG,garbageColor=cfg.COL_GRAY,combat=E,burst=B}
local function start(id,limit,players)
 local a=mod("core_arena").new(S)
 assert(a:begin{id=id,round=1,host=1,mode=0,stage="RUN",players=players or {1},levels={[1]=1},matchSeconds=limit,goal=1})
 return a,a._active,a._active.combat
end
local rows,high,holes,reached,count,shapeHits,plan,arrivals,top,globmax,act,hold =0,0,0,0,0,0,0,0,0,0,0,0
for id=1,31 do
 local a,s,c=start(id,0)
 local g=s.groups[2]
 local firstHit,aiHands=0,0
 for j=1,60*160 do
  if s.result then break end
  local q=g.piece;local cnt=q and #q.cells or 0
  local before=g.aiWork
  local hp0=c.boards[2].hp
  a:step(1/60)
  if g.aiWork and not before and q then plan=plan+1 end
  if q and before and #q.cells>cnt then shapeHits=shapeHits+1 end
  if hp0-c.boards[2].hp>=300 then firstHit=1 end
  for _,ev in ipairs(a:drainEvents()) do
   if ev.type=="ai" then aiHands=aiHands+1
     if #q.cells>4 then arrivals=arrivals+1 end
   elseif ev.type=="hold" and ev.board==2 then hold=hold+1 end
  end
  if aiHands==30 then
   local b=s.boards[2];local peak,h=0,0
   for i=1,b.cols do
    local flag=false
    for j=1,b.rows do
     if b.cells[j][i]~=0 then flag=true;peak=math.max(peak,b.rows-j+1)
     elseif flag then h=h+1 end
    end
   end
   rows=rows+g.lines;high=high+peak;holes=holes+h;reached=reached+1
   globmax=math.max(globmax,peak)
   top=top+firstHit
   for k,v in pairs(c.metrics[2]) do if k:sub(1,2)=='r_' then act=act+v end end
   break
  end
 end
 count=count+aiHands
end
print("id/hands",reached,count,"mean rows,height,holes, max",rows/reached,high/reached,holes/reached,globmax,"changes after plan",shapeHits,"polluted",arrivals,"plans",plan,"hitEarly",top,"act",act,"hold",hold)
assert(reached==31 and count==930, "AI failed to survive the first 30 hands")
assert(shapeHits==0 and plan>0, "Abyss changed shape during an active plan")
assert(hold>0 and arrivals>0 and act>0, "missing hold, abyss, or elemental reaction coverage")
assert(high/reached<10 and holes/reached<10 and rows/reached>6, "early stacking regression")
