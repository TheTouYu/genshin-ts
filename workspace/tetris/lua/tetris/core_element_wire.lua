-- v10 元素战斗只占用既有 32/33 通道。c..g 每个字均小于 2^30。
-- 9 生命/时停/种子，10 同格附着增删，11 瞬时事件，12 追踪，13 统计与目标，14 活动块与预览、存取槽附着。
-- 镜像只推视觉时间；胜负、伤害、命中和粘附归房主。
local M={}
local floor,min,max=math.floor,math.min,math.max
local function q(n,k) return floor(n*k+.5) end
local function hp(b)
  return b.hp | (b.shield << 12) | (b.shieldEl << 19) | (min(255,q(b.superconduct,10)) << 22)
end
local function readHp(b,w)
  b.hp,b.shield,b.shieldEl,b.superconduct=w&4095,(w>>12)&127,(w>>19)&7,((w>>22)&255)/10
end
-- 每包四条。普通印记保留原格式。形态 6/7 固定为草，用原元素位和高六位
-- 传同一方块的首格坐标，8 位余时足够覆盖 20 秒。单格移除也能在镜像重组。
-- 余时 0 精确撤销一个槽位。切换普通/扩散只变样式，不产生第二条同种元素。
local states={[3]='frozen',[4]='core',[5]='burn'}
local styles={frozen=3,core=4,burn=5}
local function slot(el,style)
  if style==1 or style==6 then return 8 end
  if style==3 then return 10 end
  if style==4 or style==7 then return 9 end
  if style==5 then return 11 end
  return el
end
local function markWords(c,bi,base,send)
  local b=c.boards[bi]
  if b.rev==base.rev then return end
  local changed,prev,nextMap={},base.marks or {},{}
  local roots={}
  for _,m in ipairs(b.marks) do
    if m.area then
      local k=(m.row-1)*16+m.col-1
      roots[m.area]=min(roots[m.area] or k,k)
    end
  end
  for _,m in ipairs(b.marks) do
    local loc=(m.row-1)*16+m.col-1
    local style=m.area and (m.quick and 6 or 7) or styles[m.state] or (m.quick and 1 or m.weak and 2 or 0)
    local key=loc*16+slot(m.el,style)
    local root=roots[m.area]
    local word=loc | (((root or m.el)&7)<<9) | (style<<12) | (root and (root>>3)<<23 or 0)
    local expiry=q(c.clock+m.left,10)
    nextMap[key]={word=word,expiry=expiry}
    if not prev[key] or prev[key].word~=word or prev[key].expiry~=expiry then
      changed[#changed+1]=word | (min(root and 255 or 4095,max(1,q(m.left,10)))<<15)
    end
  end
  for key,sig in pairs(prev) do
    if not nextMap[key] then changed[#changed+1]=sig.word&32767 end
  end
  for j=1,#changed,4 do
    local n=min(#changed-j+1,4)
    send(10 | ((bi-1)<<4) | (n<<5),changed[j],changed[j+1],changed[j+2],changed[j+3])
  end
  base.rev,base.marks=b.rev,nextMap
end
local kinds={'shot','reaction','hit','heal','rescue','seed'}
local paths={'shard','arc','ember','sprout'}
local pathIndex={}
local kindsByName={}
for i,k in ipairs(paths) do pathIndex[k]=i-1; kindsByName[k]=7 end
for i,k in ipairs(kinds) do kindsByName[k]=i end
local function encodeFx(x)
  local v=kindsByName[x.kind] | ((x.board-1)<<3) | ((x.el or 0)<<4)
  -- 瞬时类型 0 是有反应来源的命中。低 9 位装实际入血，另 6 位回指本队列事件。
  -- 来源已被挤出队列时回到普通命中，绝不能错归给另一枚原核。
  if x.kind=='hit' and x.origin and x.amount<=511 and x.id>x.origin and x.id-x.origin<32 then
    return (v&(~7)) | (x.amount<<7) | ((x.id-x.origin)<<16) | ((x.blocked or 0)<<22)
      | (x.batch and x.batch~=x.id and 1<<29 or 0)
  end
  if x.kind=='hit' or x.kind=='heal' or x.kind=='rescue' then
    return v | (min(32767,x.amount or 0)<<7) | (min(127,x.blocked or 0)<<22)
      | (x.batch and x.batch~=x.id and 1<<29 or 0)
  end
  v=v | ((x.col-1)<<7) | ((x.row-1)<<11)
  if x.kind=='shot' or pathIndex[x.kind] then
    return v | ((x.fromCol-1)<<16) | ((x.fromRow-1)<<20) | ((x.fromBoard==x.board and 1 or 0)<<25)
      | ((pathIndex[x.kind] or (x.lane and x.lane+2) or 0)<<26) | (x.power and 1<<28 or 0) | (x.kind=='shot' and x.gift and 1<<29 or 0)
      | (x.kind=='shard' and x.lane and (x.lane<0 and 1<<29 or 1<<28) or 0)
  elseif x.kind=='seed' then
    return v | (x.group<<16) | (q(x.dur,100)<<19)
  else
    local variant=x.variant or (x.label=='超激化' and 1 or x.label=='蔓激化' and 2 or 0)
    if x.icon==103020 and x.pulse then variant=1
    elseif x.air and variant==0 then variant=3 end
    return v | (((x.icon-103016)&31)<<16) | (variant<<21) | ((x.owner-1)<<23)
      | (x.secondary and 1<<24 or 0) | (min(15,x.benefit or 0)<<25) | (x.gift and 1<<29 or 0)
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
    words[i]=t.group | (t.pair and 1<<18 or 0) | ((t.board-1)<<3) | ((q(t.col,1)-1)<<4) | ((q(t.row,1)-1)<<8)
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
    -- 镜像本地推进自然流失。仅受击、刷新、清空需要重新对时。
    local shield=h.shield>0 and h.shield+(h.faded or 0) or 0
    return h.hp | (shield<<12) | (h.shieldEl<<19)
      | ((h.superconduct>0 and q(c.clock+h.superconduct,10) or 0)<<22)
  end
  -- 每盘一个时间段，1..50 为冻结，51..100 为再冻减免，单位 0.1 秒。只在状态切换时补发。
  local function ice(h)
    if h.chill>0 then return min(50,max(1,q(h.chill,10))),1 end
    if h.ward>0 then return 50+min(50,max(1,q(h.ward,10))),2 end
    return 0,0
  end
  local at,ap=ice(a)
  local bt,bp=ice(b)
  -- 生命 12、盾 7、盾色 3、超导十分秒 8。另携带两盘共同的生命上限，不增加消息。
  side=side | (at<<5) | (bt<<12) | ((a.max&2047)<<19)
  flags=flags | ((a.max>>11)<<20)
  local ha,hb=stable(a),stable(b)
  local key=flags | (c.stop>0 and 1<<4 or 0) | (ap<<21) | (bp<<23)
  if base.key~=key or base.a~=ha or base.b~=hb or base.max~=a.max or base.ra~=a.shieldRev or base.rb~=b.shieldRev then
    base.ra,base.rb=a.shieldRev,b.shieldRev
    local function grace(h)
      return h.shield>0 and min(15,max(0,q((c.shieldGrace or 2)-(h.shieldAge or 0),4))) or 0
    end
    send(flags | (q(c.stop,100)<<4) | (grace(a)<<21) | (grace(b)<<25),hp(a),hp(b),remain,side)
    base.a,base.b,base.key,base.max=ha,hb,key,a.max
  end
  -- 13 只在数值改变、冻住/解冻、终局或 FULL 发出。期间控制时长由镜像随动画推进。
  local function stats(b)
    return min(32767,b.healing or 0) | (min(32767,q(b.control or 0,10))<<15)
  end
  local tag=13 | ((c.goal or 1)<<4) | (min(2047,a.cleared or 0)<<7) | (min(2047,b.cleared or 0)<<18)
  local stamp=tag | (c.finished and 1<<29 or 0)
  local sum=table.concat({stamp,ap,bp,a.damage,b.damage,a.healing,b.healing},':')
  if sum~=base.totals then
    send(tag,a.damage,b.damage,stats(a),stats(b))
    base.totals=sum
  end
  for bi=1,2 do
    base[bi]=base[bi] or {}
    markWords(c,bi,base[bi],send)
  end
  if c.runes then
    base.runes=base.runes or {}
    for i,r in ipairs(c.runes) do
      local last=base.runes[i]
      if not last or r.cur~=last.cur or r.next~=last.next or r.hold~=last.hold or r.hold2~=last.hold2 then
        send(14 | (i<<4) | (r.cur<<7),r.next,r.hold,r.hold2 or 0,0)
        base.runes[i]={cur=r.cur,next=r.next,hold=r.hold,hold2=r.hold2}
      end
    end
  end
  packPursuit(c,base,send)
  packEffects(c,base,send)
end
local function readFx(c,el,v,id)
  local tagged=(v&7)==0 and ((v>>16)&63)>0
  local k=tagged and 'hit' or (v&7)==7 and paths[((v>>26)&3)+1] or kinds[v&7]
  if not k then return end
  local bi=((v>>3)&1)+1
  local e={id=id,kind=k,age=0,board=bi,el=(v>>4)&7,dur=.62}
  if k=='hit' or k=='heal' or k=='rescue' then
    e.amount,e.blocked,e.dur=(v>>7)&32767,(v>>22)&127,.92
    if tagged then e.origin,e.amount=id-((v>>16)&63),e.amount&511 end
    if k=='rescue' then e.rows,e.dur=el.NUM.rows,1.1
    else
      e.batch=id
      if ((v>>29)&1)==1 then
        for j=#c.fx,1,-1 do
          local prev=c.fx[j]
          if prev.board==bi and prev.kind==k then e.batch=prev.batch or prev.id; break end
        end
      end
    end
  else
    e.col,e.row=((v>>7)&15)+1,((v>>11)&31)+1
    if k=='shot' or pathIndex[k] then
      e.fromBoard,e.fromCol,e.fromRow=((v>>25)&1)==1 and bi or 3-bi,((v>>16)&15)+1,((v>>20)&31)+1
      if k=='shot' then e.gift=((v>>29)&1)==1 end
      if k=='shard' then e.lane=v>>29==1 and -1 or v>>28==1 and 1 or nil
      elseif ((v>>28)&1)==1 then
        e.power=true
        local lane=(v>>26)&3
        if lane>0 then e.lane=lane-2 end
      end
      e.dur=k=='shot' and el.NUM.flight or k=='shard' and el.NUM.debris or k=='sprout' and el.NUM.sprout or .46
    elseif k=='seed' then
      e.group,e.dur=(v>>16)&7,(v>>19)/100
      for _,s in ipairs(c.seeds) do
        if s.group==e.group then s.remaining=max(1,s.remaining-1) end
      end
    else
      local off=(v>>16)&31
      e.icon,e.owner,e.secondary,e.dur=off==31 and 103015 or 103016+off,((v>>23)&1)+1,((v>>24)&1)==1,el.NUM.reactionTime
      e.benefit,e.gift=(v>>25)&15,((v>>29)&1)==1
      e.variant=(v>>21)&3
      if e.icon==103020 and e.variant==1 then e.variant,e.pulse=0,true
      elseif e.variant==3 then e.variant,e.air=0,true end
      local p=el.byIcon(e.icon,e.variant)
      e.label=p and p.label
      if e.variant>0 then e.dur=max(e.dur,1.68) end
    end
  end
  if #c.fx>=32 then table.remove(c.fx,1) end
  c.fx[#c.fx+1]=e
  c.serial=max(id,c.serial)
end
function M.apply(m,el,w,d,e,f,g)
  if not m.combat then m.combat=el.new({}); m.combat.remote=true end
  local c=m.combat
  local sub=w&15
  if sub==9 then
    c.stop,c.caster,c.deathmatch=((w>>4)&127)/100,(w>>11)&7,((w>>14)&1)==1
    readHp(c.boards[1],d); readHp(c.boards[2],e)
    for i=1,2 do
      local n=(g>>(5+7*(i-1)))&127
      local b=c.boards[i]
      b.max=(g>>19) | (((w>>20)&1)<<11)
      b.shieldAge,b.leak=el.NUM.shieldGrace-((w>>(21+4*(i-1)))&15)/4,0
      if b.max==0 then b.max=el.NUM.hp end
      b.chill,b.ward=n<=50 and n/10 or 0,max(0,n-50)/10
    end
    c.seeds={}
    for i=1,5 do
      if ((w>>(14+i))&1)==1 then
        c.seeds[#c.seeds+1]={group=i,board=((g>>(i-1))&1)+1,remaining=(f>>((i-1)*6))&63}
      end
    end
  elseif sub==10 then
    local bi=((w>>4)&1)+1
    local b=c.boards[bi]
    local words={d,e,f,g}
    for i=1,min(4,(w>>5)&7) do
      local v=words[i]
      local x,r,element=(v&15)+1,((v>>4)&31)+1,(v>>9)&7
      local style,t=(v>>12)&7,(v>>15)&4095
      if style>=6 then t=t&255 end
      if t==0 then el.remove(b,r,x,slot(element,style))
      elseif style>=6 then
        local a=el.put(c,bi,r,x,4,t/10,style==6,false,style==7 and 'core' or nil)
        a.area=(((v>>23)<<3)|element)*2+(style-6)
      else el.put(c,bi,r,x,element,t/10,style==1,style==2,states[style]) end
    end
  elseif sub==14 then
    c.runes=c.runes or {}
    c.runes[(w>>4)&7]={cur=(w>>7)&65535,next=d&65535,hold=e&65535,hold2=f&65535}
  elseif sub==13 then
    c.goal=el.goal((w>>4)&7)
    local a,b=c.boards[1],c.boards[2]
    a.cleared,b.cleared=(w>>7)&2047,(w>>18)&2047
    a.damage,b.damage=d,e
    a.healing,b.healing=f&32767,g&32767
    a.control,b.control=(f>>15)/10,(g>>15)/10
  elseif sub==11 then
    local words={d,e,f,g}
    for i=1,min(4,(w>>4)&7) do readFx(c,el,words[i],(w>>7)+i-1) end
  elseif sub==12 then
    local words={w>>7,d,e,f,g}
    c.pursuit={}
    for i=1,min(5,(w>>4)&7) do
      local v=words[i]
      c.pursuit[i]={group=v&7,board=((v>>3)&1)+1,col=((v>>4)&15)+1,
        row=((v>>8)&31)+1,left=((v>>13)&31)/20,pair=((v>>18)&1)==1}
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
    if z and c.boards[o.board].chill<=0 then
      local k=min(1,dt/max(.01,o.left))
      o.row=o.row+(z.row-o.row)*k
      o.col=o.col+(z.col-o.col)*k
      o.left=o.left-dt
    end
  end
end
return M
