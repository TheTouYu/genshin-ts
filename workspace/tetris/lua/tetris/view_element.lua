-- 图标表述附着和产物。实体保留浅色底，透明度随剩余量变化。
local M={}
local min,max,floor=math.min,math.max,math.floor
local function native(rect,k,x,y,d,id,a)
  local n=rect(k,x,y,d,d,((a or 255)<<24)|0xffffff)
  n.image={s=id,source='StaticReference'}
end
local products={frozen=103022,core=103026,burn=103015}
local function alpha(m,life)
  if m.left<=0 then return 0 end
  local steps=floor(min(1,m.left/life)*15+.5)
  return m.weak and (78+steps*5) or (90+steps*11)
end
function M.icon(rect,k,x,y,d,el,opacity)
  if el then
    local icon=el==8 and 103025 or el==9 and 103026 or el==10 and 103022 or el==11 and 103015 or el==12 and 103020
    native(rect,k,x,y,d,icon or 103007+el,opacity)
  end
end
-- 同一块只画一个徽记，尽量靠近重心。镜像和主端按坐标取舍，不依赖登记次序。
local function areas(rect,k,pos,d,zones,cells)
  local taken={}
  for _,z in ipairs(zones) do
    local quick=z[1].quick
    local dark=quick and 0xff7923b5 or 0xff459811
    local lit=quick and 0xfff8bbff or 0xffefff62
    local x0,y0=0,0
    for _,m in ipairs(z) do x0=x0+m.col;y0=y0+m.row end
    local anchor,score
    for _,m in ipairs(z) do
      local j=m.row*32+m.col
      local cost=(m.col-x0/#z)^2+(m.row-y0/#z)^2+(taken[j] and 20 or 0)+(cells[j] and 4 or 0)
      if not score or cost<score or cost==score and j<anchor then anchor,score=j,cost end
    end
    z.anchor=anchor
    taken[anchor]=true
    local id=k..(quick and 'zoneQ' or 'zoneB')..anchor
    z.key=id
    for _,m in ipairs(z) do
      local x,y=pos(m.col,m.row)
      local j=m.row*32+m.col
      local p=id..'_'..j
      local pulse=math.sin(m.left*4)
      rect(p..'glow',x,y,d-1,d-1,(dark&0xffffff)|((185+floor(24*pulse))<<24))
      rect(p..'line',x,y+(quick and -.4 or .4)*d,d-2,3,lit)
      if anchor~=j and not cells[j] then
        rect(p..'gem',x,y,d*.23,d*.23,lit,false,nil,45)
      end
    end
  end
  for _,z in ipairs(zones) do
    local m,key=z[1],z.key
    local u,v=pos(z.anchor%32,z.anchor//32)
    local size=d*(#z==1 and 1.12 or 1.39)
    local life=math.min(1,m.left/3)
    rect(key..'rim',u,v,size+3,size+3,0xffffeeac,true)
    rect(key..'base',u,v,size,size,m.quick and 0xff4c216c or 0xff234b29,true)
    native(rect,key..'icon',u,v,size,m.quick and 103025 or 103026,178+floor(life*77))
  end
end
function M.marks(rect,k,pos,d,bd,b,el)
  -- 空位不绘制。单附着仍只用一个控件，共存才按固定槽位排列，避免重连后互换。
  local groups,cells,zones,byId={},{},{},{}
  for _,m in ipairs(b.marks) do
    local r,x=m.row,m.col
    if bd.cells[r] and (bd.cells[r][x] or 0)~=0 then
      local key=r*32+x
      if m.area then
        if not byId[m.area] then byId[m.area]={};zones[#zones+1]=byId[m.area] end
        local z=byId[m.area]
        z[#z+1]=m
      else
        if not groups[key] then groups[key]={};cells[#cells+1]=groups[key] end
        local list=groups[key]
        list[#list+1]=m
      end
    end
  end
  if #zones>0 then
    table.sort(zones,function(a,b)
      if a[1].quick~=b[1].quick then return a[1].quick end
      return a[1].row*32+a[1].col<b[1].row*32+b[1].col
    end)
    areas(rect,k,pos,d,zones,groups)
  end
  for _,list in ipairs(cells) do
    local n=#list
    if n>1 then table.sort(list,function(a,b) return el.slot(a)>el.slot(b) end) end
    for i,m in ipairs(list) do
      local r,x=m.row,m.col
      local u,v=pos(x,r)
      local id=k..'mark'..x..'_'..r..(i==1 and '' or '_'..i)
      local mark=products[m.state] or m.quick and 103025
      local size=mark and .98 or .88
      if n==2 then
        local offset=i==1 and -.195 or .195
        u,v=u+offset*d,v+offset*d
        size=.64
      elseif n>2 then
        local cols=n<=4 and 2 or 3
        local rows=math.ceil(n/cols)
        u=u+((i-1)%cols-(cols-1)/2)*d/cols
        v=v+((i-1)//cols-(rows-1)/2)*d/rows
        size=1.06/max(cols,rows)
      end
      local opacity=alpha(m,el.life(m))
      if mark then native(rect,id,u,v,d*size,mark,opacity)
      else M.icon(rect,id,u,v,d*size,m.el,opacity) end
    end
  end
end
-- 空档只点亮少量能从上面接近的附着。预告组合，精确落点仍看投影。
function M.plan(rect,k,pos,d,bd,b,name,el,aura)
  local element=el.ELEMENT[name]
  if aura then
    element=nil
    for i=1,4 do local t=el.rune(aura,i); if t and t<=7 then element=t;break end end
  end
  if not element then return end
  local shown=0
  for x=1,bd.cols do
    for y,row in ipairs(bd.cells) do
      if row[x]~=0 then
        local m=el.adjacent(b,y-1,x,element)
        if y>1 and m and m.left>.8 then
          local u,v=pos(x,y)
          for side=-1,1,2 do
            rect(k..'clue'..x..'_'..side,u+side*.12*d,v-.72*d,.38*d,3.5,0xfff49d11,false,nil,side*38)
          end
          shown=shown+1
          if shown>=3 then return end
        end
        break
      end
    end
  end
end
function M.ice(rect,k,x,y,d)
  rect(k..'frost',x,y,d,d,0x786ce5ff)
  rect(k..'glare',x,y-d*.31,d*.88,d*.14,0xd1f1ffff)
  rect(k..'shard',x+d*.33,y+d*.30,d*.22,d*.22,0xffe4ffff,false,nil,45)
end
function M.target(rect,k,pos,d,bd,x,y,element,el)
  if not element then return end
  local m=el.adjacent(bd,y,x,element)
  if m then
    local u,v=pos(m.col,m.row)
    if m.area then
      -- 四角指向命中格。多枚落点同时瞄准时，金线不横穿中央徽记。
      for side=-1,1,2 do
        for _,axis in ipairs{'X','Y'} do
          local s=axis=='X' and 1 or -1
          local key=k..'edge'..axis..side
          rect(key,u+side*.4*d,v+s*.5*d,.32*d,3,0xffffb32f)
          rect(key..'v',u+side*.5*d,v+s*.4*d,3,.32*d,0xffffb32f)
        end
      end
    else
      for side=-1,1,2 do
        rect(k..'edgeY'..side,u,v+side*(d-2)*.5,d,2.5,0xffffb32f)
        rect(k..'edgeX'..side,u+side*(d-2)*.5,v,2.5,d,0xffffb32f)
      end
    end
    return m,el.match(element,m)
  end
end
-- 复用首见提示的下沿。优先指明落点将接触的产物，空档再给可接续的手法。
function M.nextStep(v,target,reaction)
  local b=v.a.combat.boards[v.own]
  if not b or (b.chill or 0)>0 or (v.a.combat.stop or 0)>0 then return end
  local m=target
  if not m then
    for _,item in ipairs(b.marks) do
      if (item.quick or item.state=='core') and (not m or item.left>m.left or
          item.left==m.left and item.col<m.col) then m=item end
    end
  end
  if not m then return end
  local label,tip,color,asset
  if m.quick then
    label,tip,color,asset='激化印','接雷回能　接草回血补格',0xff522578,103025
  elseif m.state=='core' then
    label,tip,color,asset='草原核','接雷追击　接火打三列　等它补洞',0xff21562b,103026
  else return end
  if reaction and reaction.variant>0 then
    local tips={aggravate='额外伤害 '..v.el.NUM.aggravateBonus..'　充能 +10',
      spread='额外伤害 '..v.el.NUM.spreadBonus..'　回血至多 40　补格',
      hyper='一发草弹追击　威力 '..v.el.NUM.hyperPower,burgeon='三列齐射　每发威力 '..v.el.NUM.burgeonPower}
    label,tip=reaction.label,tips[reaction.kind]
  end
  local y=872
  v.pill('route',800,y,714,46,color)
  native(v.rect,'routeIcon',479,y,39,asset)
  v.text('routeName',580,y,160,label..' 剩'..math.ceil(m.left)..'秒',21,0xffffea95,'toast')
  v.rect('routeRule',663,y,2,24,0x88fff1ce)
  v.text('routeTip',902,y,454,tip,24,0xffffffff,'toast')
end
-- 只看实际生命变化。按棋盘编号跟踪，房主每拍会换快照，双方视角也可能互换。
-- 连击从残影当前末端接续，回复、换局及新接收的初始血量直接对齐。
function M.tickHealth(q,arena,dt,match,cfg)
  local c=arena and arena.combat
  local bars=q.hpBars
  q.hpMoving=false
  if not c then q.hpBars=nil return end
  local id,round=match and match.id,match and match.round
  if not bars or bars.id~=id or bars.round~=round then
    bars={id=id,round=round}
    q.hpBars=bars
  end
  for i,b in ipairs(c.boards) do
    local t=bars[i]
    if not t or t.max~=b.max then
      t={max=b.max}
      bars[i]=t
    end
    local hp=b.hp
    if not t.hp or hp>t.hp then
      t.edge=hp
    elseif hp<t.hp then
      t.start,t.age=t.edge,0
      t.strength=min(1,(t.start-hp)/max(1,b.max*cfg.heavy))
      t.hold=cfg.hold+cfg.extraHold*t.strength
      t.slide=cfg.slide+cfg.extraSlide*t.strength
    elseif t.edge>hp then
      t.age=t.age+dt
      local left=1-min(1,max(0,(t.age-t.hold)/t.slide))
      t.edge=hp+(t.start-hp)*left*left*(3-2*left)
    end
    t.hp=hp
    if t.edge>hp then q.hpMoving=true end
  end
end

-- 极低血量时缩小圆头，避免两条都卡在 14 像素而看不见末段扣血。
local function hpFill(pill,key,left,y,width,color)
  width=max(1,width)
  pill(key,left+width/2,y,width,min(14,width),color)
end

-- 生命和本局目标不互相遮挡。盾值只在还有盾时显示，短时状态单独一层。
function M.hp(v,k,x,y,tag,score,b,col,goal,trail)
  local T,text,pill,rect=v.T,v.text,v.pill,v.rect
  T.panel(k,x,y,270,80,18)
  text(k..'tag',x-86,y-16,82,tag,22,col)
  local chill=(b.chill or 0)>0
  local shield=b.shield>0
  local showHP=goal==1 and not chill
  if chill then
    native(rect,k..'frozen',x-7,y-16,30,103010)
    text(k..'iced',x+62,y-16,113,'冻结 '..math.ceil(b.chill)..'秒',22,0xff086a98)
  else
    local value=showHP and (b.hp..' / '..b.max) or score
    text(k..'score',x+41,y-16,160,value,min(25,242/max(1,#value)),col)
  end
  local fraction=max(0,min(1,b.hp/max(1,b.max)))
  local bar=fraction>.5 and 0xff13b579 or fraction>.25 and 0xffea991d or 0xffe45346
  local left=x-(showHP and 85 or 25)
  local right=x+(shield and 50 or 111)
  local u,w,h=(left+right)/2,right-left,y+15
  native(rect,k..'heart',x-105,h,29,103102)
  if not showHP then text(k..'life',x-59,h,62,b.hp,21,0xff164941) end
  pill(k..'track',u,h,w+1,16,0xffd9e8e4)
  -- 同层由控件创建顺序决定。首帧就把残影放在实血下面，避免首次受伤时盖住整条。
  local edge,tint=w,0
  if trail and trail.edge>b.hp then
    local cfg=v.C.hpTrail
    edge=min(w,w*trail.edge/max(1,b.max))
    tint=fraction<=.5 and cfg.low or trail.strength>=.8 and cfg.heavyTint
      or trail.strength>=.3 and cfg.medium or cfg.light
  end
  hpFill(pill,k..'loss',left,h,edge,tint)
  if fraction>0 then
    local width=w*fraction
    hpFill(pill,k..'hp',left,h,width,bar)
    if width>20 then rect(k..'shine',u+(width-w)/2,h-3,width-11,3,0x55ffffff) end
  end
  if shield then
    local sw=max(4,w*min(1,b.shield/v.el.NUM.shield))
    rect(k..'shield',u+(sw-w)/2,h+11,sw,5,v.C.shieldTints[b.shieldEl] or 0xff4f9ced)
    native(rect,k..'guard',x+70,h,31,v.C.shields[b.shieldEl] or 103065)
    text(k..'guardValue',x+99,h,43,b.shield,21,0xff125682)
  end
  local under,protected=b.superconduct>0,(b.ward or 0)>0
  if under or protected then
    local both=under and protected
    local function status(id,cx,image,label,color)
      local width=both and 129 or 158
      pill(k..id..'Badge',cx,y+61,width,32,0xfafffcf2)
      native(rect,k..id,cx-width/2+17,y+61,26,image)
      text(k..id..'Text',cx+14,y+61,width-33,label,both and 16 or 18,color)
    end
    if protected then status('ward',x+(both and -67 or 0),103070,'减冻 '..math.ceil(b.ward)..'秒',0xff146d94) end
    if under then status('crack',x+(both and 67 or 0),103085,both and '物伤+50%' or '物理易伤50%',0xffa53624) end
  end
end
return M
