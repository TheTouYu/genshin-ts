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
function M.marks(rect,k,pos,d,bd,b,el)
  -- 空位不绘制。单附着仍只用一个控件，共存才按固定槽位排列，避免重连后互换。
  local groups,cells={},{}
  for _,m in ipairs(b.marks) do
    local r,x=m.row,m.col
    if bd.cells[r] and (bd.cells[r][x] or 0)~=0 then
      local key=r*32+x
      if not groups[key] then groups[key]={};cells[#cells+1]=groups[key] end
      local list=groups[key]
      list[#list+1]=m
    end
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
    for side=-1,1,2 do
      rect(k..'edgeY'..side,u,v+side*(d-2)*.5,d,2.5,0xffffb32f)
      rect(k..'edgeX'..side,u+side*(d-2)*.5,v,2.5,d,0xffffb32f)
    end
  end
end
-- 生命和本局目标不互相遮挡。盾值只在还有盾时显示，短时状态单独一层。
function M.hp(v,k,x,y,tag,score,b,col,goal)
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
  if fraction>0 then
    local width=max(14,w*fraction)
    pill(k..'hp',u+(width-w)/2,h,width,14,bar)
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
