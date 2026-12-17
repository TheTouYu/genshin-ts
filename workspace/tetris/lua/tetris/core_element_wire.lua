-- v8 元素战斗只占用既有 32/33 通道。c..g 每个字均小于 2^30。
-- 9 生命/时停/种子，10 附着增删（每包五格），11 瞬时事件（每包四个），12 追踪。
-- 镜像只推视觉时间；胜负、伤害、命中和粘附归房主。
local M={}
local floor,min,max=math.floor,math.min,math.max
local function q(n,k) return floor(n*k+.5) end
local function hp(b)
  return b.hp | (b.shield << 10) | (b.shieldEl << 17) | (q(b.superconduct,10) << 20)
end
local function readHp(b,w)
  b.hp,b.shield,b.shieldEl,b.superconduct=w&1023,(w>>10)&127,(w>>17)&7,((w>>20)&127)/10
end
local function markWords(c,bi,base,send)
  local b=c.boards[bi]
  if b.rev==base.rev then return end
  local changed,prev,nextMap={},base.marks or {},{}
  for _,m in ipairs(b.marks) do
    local key=(m.row-1)*16+m.col-1
    local value=(m.el<<9) | (m.quick and 1<<12 or 0) | (m.weak and 1<<13 or 0)
    local sig=value | (q(c.clock+m.left,10)<<14)
    nextMap[key]=sig
    if prev[key]~=sig then
      changed[#changed+1]=key | value | (max(1,q(m.left,10))<<14)
    end
  end
  for key in pairs(prev) do if not nextMap[key] then changed[#changed+1]=key end end
  for j=1,#changed,5 do
    local n=min(#changed-j+1,5)
    send(10 | ((bi-1)<<4) | (n<<5) | (changed[j]<<8),
      changed[j+1],changed[j+2],changed[j+3],changed[j+4])
  end
  base.rev,base.marks=b.rev,nextMap
end
local kinds={'shot','reaction','hit','heal','rescue','seed'}
local kindsByName={}
for i,k in ipairs(kinds) do kindsByName[k]=i end
local function encodeFx(x)
  local v=kindsByName[x.kind] | ((x.board-1)<<3) | ((x.el or 0)<<4)
  if x.kind=='hit' or x.kind=='heal' or x.kind=='rescue' then
    return v | ((x.amount or 0)<<7)
  end
  v=v | ((x.col-1)<<7) | ((x.row-1)<<11)
  if x.kind=='shot' then
    return v | ((x.fromCol-1)<<16) | ((x.fromRow-1)<<20)
  elseif x.kind=='seed' then
    return v | (x.group<<16) | (q(x.dur,100)<<19)
  else
    local variant=x.label=='超激化' and 1 or x.label=='蔓激化' and 2 or 0
    return v | ((x.icon-103016)<<16) | (variant<<21) | ((x.owner-1)<<23)
      | (x.secondary and 1<<24 or 0)
  end
end
local function packEffects(c,base,send)
  local latest=base.serial or 0
  if c.serial<=latest then return end
  local words,first={},nil
  local function flush()
    if #words>0 then
      send(11 | (#words<<4) | ((first&0x7fffff)<<7),words[1],words[2],words[3],words[4])
      words={}
    end
  end
  for _,x in ipairs(c.fx) do
    if x.id>latest and kindsByName[x.kind] then
      if #words>0 and (x.id~=first+#words or #words>=4) then flush() end
      if #words==0 then first=x.id end
      words[#words+1]=encodeFx(x)
    end
  end
  flush()
  base.serial=c.serial
end
local function packPursuit(c,base,send)
  local mask=0
  for _,t in ipairs(c.pursuit) do mask=mask | (1<<(t.group-1)) end
  if (base.pursuit or 0)==mask then return end
  local words={}
  for i,t in ipairs(c.pursuit) do
    -- 5 组上限，第一组进 c 高 22 位。
    words[i]=t.group | ((t.board-1)<<3) | ((q(t.col,1)-1)<<4) | ((q(t.row,1)-1)<<8)
      | (min(30,q(max(.05,t.dur-t.t),20)) << 13)
  end
  send(12 | (#words<<4) | ((words[1] or 0)<<7),words[2],words[3],words[4],words[5])
  base.pursuit=mask
end
function M.encode(c,base,send)
  if not c then return end
  local a,b=c.boards[1],c.boards[2]
  local flags=9 | (c.caster<<11) | (c.deathmatch and 1<<14 or 0)
  local remain,side=0,0
  for _,s in ipairs(c.seeds) do
    flags=flags | (1<<(14+s.group))
    remain=remain | (s.remaining<<(6*(s.group-1)))
    side=side | ((s.board-1)<<(s.group-1))
  end
  local function stable(h)
    return (hp(h)&0xfffff) | ((h.superconduct>0 and q(c.clock+h.superconduct,10) or 0)<<20)
  end
  local ha,hb=stable(a),stable(b)
  local key=flags | (c.stop>0 and 1<<4 or 0)
  if base.key~=key or base.a~=ha or base.b~=hb then
    send(flags | (q(c.stop,100)<<4),hp(a),hp(b),remain,side)
    base.a,base.b,base.key=ha,hb,key
  end
  for bi=1,2 do
    base[bi]=base[bi] or {}
    markWords(c,bi,base[bi],send)
  end
  packPursuit(c,base,send)
  packEffects(c,base,send)
end
local function readFx(c,el,v,id)
  local k=kinds[v&7]
  if not k then return end
  local bi=((v>>3)&1)+1
  local e={id=id,kind=k,age=0,board=bi,el=(v>>4)&7,dur=.62}
  if k=='hit' or k=='heal' or k=='rescue' then
    e.amount=v>>7
    if k=='rescue' then e.rows,e.dur=el.NUM.rows,1.1 end
  else
    e.col,e.row=((v>>7)&15)+1,((v>>11)&31)+1
    if k=='shot' then
      e.fromBoard,e.fromCol,e.fromRow,e.dur=3-bi,((v>>16)&15)+1,((v>>20)&31)+1,el.NUM.flight
    elseif k=='seed' then
      e.group,e.dur=(v>>16)&7,(v>>19)/100
      for _,s in ipairs(c.seeds) do
        if s.group==e.group then s.remaining=max(1,s.remaining-1) end
      end
    else
      e.icon,e.owner,e.secondary,e.dur=103016+((v>>16)&31),((v>>23)&1)+1,((v>>24)&1)==1,.82
      local variant=(v>>21)&3
      for _,p in ipairs(el.REACTIONS) do if p.icon==e.icon then e.label=p.label; break end end
      if variant==1 then e.label='超激化' elseif variant==2 then e.label='蔓激化' end
    end
  end
  if #c.fx>=32 then table.remove(c.fx,1) end
  c.fx[#c.fx+1]=e
  c.serial=max(id,c.serial)
end
function M.apply(m,el,w,d,e,f,g)
  if not m.combat then m.combat=el.new({}) end
  local c=m.combat
  local sub=w&15
  if sub==9 then
    c.stop,c.caster,c.deathmatch=((w>>4)&127)/100,(w>>11)&7,((w>>14)&1)==1
    readHp(c.boards[1],d); readHp(c.boards[2],e)
    c.seeds={}
    for i=1,5 do
      if ((w>>(14+i))&1)==1 then
        c.seeds[#c.seeds+1]={group=i,board=((g>>(i-1))&1)+1,remaining=(f>>((i-1)*6))&63}
      end
    end
  elseif sub==10 then
    local bi=((w>>4)&1)+1
    local b=c.boards[bi]
    local words={w>>8,d,e,f,g}
    for i=1,min(5,(w>>5)&7) do
      local v=words[i]
      local x,r,element=(v&15)+1,((v>>4)&31)+1,(v>>9)&7
      if element==0 then
        local _,idx=el.at(b,r,x)
        if idx then table.remove(b.marks,idx) end
      else el.put(c,bi,r,x,element,((v>>14)&127)/10,((v>>12)&1)==1,((v>>13)&1)==1) end
    end
  elseif sub==11 then
    local words={d,e,f,g}
    for i=1,min(4,(w>>4)&7) do readFx(c,el,words[i],(w>>7)+i-1) end
  elseif sub==12 then
    local words={w>>7,d,e,f,g}
    c.pursuit={}
    for i=1,min(5,(w>>4)&7) do
      local v=words[i]
      c.pursuit[i]={group=v&7,board=((v>>3)&1)+1,col=((v>>4)&15)+1,
        row=((v>>8)&31)+1,left=((v>>13)&31)/20}
    end
  end
end
function M.tick(m,el,dt)
  local c=m and m.combat
  if not c or dt<=0 then return end
  if c.stop>0 then
    local t=min(c.stop,dt)
    c.stop=c.stop-t
    dt=dt-t
  end
  if dt<=0 then return end
  el.tick(c,dt)
  for _,o in ipairs(c.pursuit) do
    local g=m.groups[o.group]
    local p=g and m.pieces[o.board][g.slot]
    local z=p and p.cells[1]
    if z then
      local k=min(1,dt/max(.01,o.left))
      o.row=o.row+(z.row-o.row)*k
      o.col=o.col+(z.col-o.col)*k
      o.left=o.left-dt
    end
  end
end
return M
