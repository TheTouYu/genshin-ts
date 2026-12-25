local dir='tools/tide-p0/'
local R=dofile(dir..'rules.lua')
local S=dofile(dir..'skills.lua')
local P=require('lua/tetris/core_pieces').new{shapes=require('lua/tetris/config').SHAPES,cols=10}
local function new(seed)
 local g=R.new(seed)
 g.skills=S.new(g)
 return g
end
local function execute(g,command,muted)
 local s=g.skills
 if g.status~='play' then return end
 if command=='m' or command=='M' then
  if not muted then s:press('attack') end
  g:step(command=='m' and 2/30 or 32/30)
  if not muted then s:release('attack') end
 elseif muted then -- keep the original post-input delay below
 elseif command:match('%d') then s:press('hero'..command)
 elseif command=='E' or command=='Q' then s:press(command=='E' and 'skill' or 'burst')
 else g:input(({W='rot',X='hard',D='right',A='left',F='hold',G='hold2'})[command]) end
 g:step(command=='X' and .7 or (command=='m' or command=='M') and 1/30 or .1)
end
local function score(g,cells,x,y)
 local add,rows={},{}
 for _,v in ipairs(cells) do
  local r=y+v[1]-1;local col=x+v[2]-1
  if r<1 then return -100000 end
  add[32*r+col]=true;rows[r]=true
 end
 local grid=g.f.cells
 local n=0
 for r in pairs(rows) do
  local full=true
  for col=1,10 do if not add[32*r+col] and grid[r][col]==0 then full=false;break end end
  if full then n=n+1 end
  rows[r]=full
 end
 local flat,holes,risk,ht,prev=0,0,0,0,nil
 for col=1,10 do
  local h=0
  for r=1,20 do
   if not rows[r] then
    if add[32*r+col] or grid[r][col]~=0 then
     if h==0 then h=21-r end
     if add[32*r+col] then
      if g.entrance==col then risk=risk+1.2 end
      if g:findStar(col) then risk=risk+2.1 end
      if g.E.at(g.b,r+1,col,10) then risk=risk-8 end
     end
    elseif h>0 then holes=holes+1 end
   end
  end
  if prev then flat=flat+math.abs(h-prev) end
  prev=h;ht=ht+h+.6*math.max(0,h-12)^2
 end
 local catch=g.sky and add[g.sky.y*32+g.sky.x] and 55 or 0
 return catch+n*9-holes*2.35-ht*.64-flat*.52-risk
end
local function placement(g)
 local p=g.g.piece
 if not p then return '' end
 local best,v='',-math.huge
 local cells,nx,ny=p.cells,p.x,p.y
 for rot=0,3 do
  if rot>0 then
   cells,nx,ny=P.rotateWithKicks(cells,p.n,1,nx,ny,function(c,x,y)return g.ab.collides(g.f,1,c,x,y) end,nil)
   if not cells then break end
  end
  for dx=-9,9 do
   local x=nx+dx
   if not g.ab.collides(g.f,1,cells,x,ny) then
    local y=g.ab.landingY(g.f,1,cells,x,ny)
    local q=score(g,cells,x,y)-.02*math.abs(dx)-.05*rot
    if q>v then v,best=q,string.rep('W',rot)..string.rep(dx<0 and 'A' or 'D',math.abs(dx)) end
   end
  end
 end
 return best
end
local function play(seed,mode,pause,decision)
 local g=new(seed)
 local sk=g.skills
 local record,timeline={},{}
 local function run(a)
  for k in a:gmatch('.') do
   if g.status~='play' then return end
   execute(g,k)
   record[#record+1]=k
   timeline[#timeline+1]=k
  end
 end
 local function to(x)
  if not g:aim() then return end
  local dx=x-g:aim()
  run(string.rep(dx>0 and 'D' or 'A',math.abs(dx)))
 end
 -- Optional diagnostics only. Any continuation still uses the same placement policy.
 -- The wait twin preserves the exact step boundaries of the omitted command.
 local function intervene(turn,phase)
  if not decision or decision.turn~=turn or decision.phase~=phase or g.status~='play' then return end
  local key=decision.key
  assert(key:match('^[WADFGmMEQ]$'))
  local function sample()
   return {piece=g.count,aim=g:aim(),hp=g.hp,stars=g.saved,time=g.time,hero=g.hero,
     energy=sk.energy[g.hero],bursts=sk.bursts,sky=g.sky and g.sky.x,beat=g.beat}
  end
  decision.before=sample()
  decision.index=#timeline+1
  if decision.wait then
   local function wait(seconds)
    timeline[#timeline+1]=seconds
    g:step(seconds)
   end
   if key=='m' or key=='M' then wait(key=='m' and 2/30 or 32/30);wait(1/30)
   else wait(.1) end
  else run(key) end
  decision.after=sample()
 end
 local empty=0
 for turn=1,48 do
  if g.status~='play' then break end
  if pause then g:step(pause);timeline[#timeline+1]=pause end
  if g.status~='play' then break end
  local p=g.p
  for i=1,68 do
   if p or g.status~='play' then break end
   g:step(.1);p=g.p;timeline[#timeline+1]=.1
  end
  if g.status~='play' then break end
  assert(p,'No playable piece')

  if #g.stars==0 and not g.sky then empty=empty+1 end
  local target,low=g.entrance,100
  for _,z in ipairs(g.stars) do if g:roof(z)<low then low=g:roof(z);target=z.x end end
  intervene(turn,'start')
  if mode=='team' or mode=='roots' then
   if sk.energy[2]>=40 and g.beat==1 then run('2Q') end
   if sk.energy[4]>=40 then run('4Q') end
   if sk.energy[1]>=40 and #g.stars>=1 then run('3Q') end
   if sk.energy[3]>=40 then run('1Q') end
   to(target)
   if g:aim() then
    local x=g:aim()
    local function has(e)return g:top(x) and g.E.at(g.b,g:top(x),x,e)end
    if has(10) then run('1m')
    elseif has(9) then run('4m')
    elseif has(6) then run('3m4m')
    elseif has(4) then run('2m4m')
    elseif sk.cd[2]==0 then run('2E3m4m')
    elseif sk.cd[1]==0 then run('3E2m4m')
    elseif mode=='team' then
     if sk.stamina>=40 then run('1M') end
     if sk.cd[4]==0 then run('4EE') end
     if sk.cd[3]==0 then run('1E') end
    end
   end
  elseif mode=='ice' then
   to(target)
   if sk.energy[3]==40 then run('1Q') end
   if sk.cd[3]==0 then run('E') end
   run(sk.stamina>=40 and 'M' or 'm')
  end
  intervene(turn,'aim')
  if g.status=='play' then
   run(placement(g))
   intervene(turn,'drop')
   run('X')
  end
 end
 local out=table.concat(record)
 return g,out,empty,timeline
end
local function replay(inputs,mask,seed,keepTime)
 local g=new(seed)
 if type(inputs)=='string' then
  local list={}
  for k in inputs:gmatch('.') do list[#list+1]=k end
  inputs=list
 end
 for _,k in ipairs(inputs) do
  if type(k)=='number' then g:step(k)
  else
   local muted=not k:match('[XADWFG]') and mask and mask[k]
   if not muted or keepTime then execute(g,k,muted) end
  end
  if g.status~='play' then break end
 end
 return g
end
return {new=new,execute=execute,play=play,replay=replay}
