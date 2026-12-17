-- 棋盘常态只加一枚原生贴图。颜色底不跟着元素量变化。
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
  if el then native(rect,k,x,y,d,103007+el,opacity) end
end
function M.marks(rect,k,pos,d,bd,b,el)
  for _,m in ipairs(b.marks) do
    local r,x=m.row,m.col
    if bd.cells[r] and (bd.cells[r][x] or 0)~=0 then
      local u,v=pos(x,r)
      local id=k..'mark'..x..'_'..r
      local mark=products[m.state] or m.quick and 103025
      local opacity=alpha(m,el.life(m))
      if mark then
        native(rect,id,u,v,d*.98,mark,opacity)
      else
        M.icon(rect,id,u,v,d*.88,m.el,opacity)
      end
    end
  end
end
-- 空档只点亮少量能从上面接近的附着。预告组合，精确落点仍看投影。
function M.plan(rect,k,pos,d,bd,b,name,el)
  local element=el.ELEMENT[name]
  if not element then return end
  local shown=0
  for x=1,bd.cols do
    for y,row in ipairs(bd.cells) do
      if row[x]~=0 then
        local m=el.at(b,y,x)
        if y>1 and m and m.left>.8 and el.match(element,m) then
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
-- 统一队伍面板，盾、减抗仅在有效时出现。
function M.hp(v,k,x,y,tag,score,b,col)
  local T,text,pill,rect=v.T,v.text,v.pill,v.rect
  T.panel(k,x,y,264,76,18)
  text(k..'tag',x-77,y-14,82,tag,22,col)
  local chill=(b.chill or 0)>0
  if chill then
    native(rect,k..'frozen',x-12,y-14,31,103010)
    text(k..'iced',x+56,y-14,113,'冻结 '..math.ceil(b.chill)..'秒',22,0xff086a98)
  else text(k..'score',x+46,y-14,138,score,min(25,210/#score),col) end
  local fraction=max(0,min(1,b.hp/max(1,b.max)))
  local bar=fraction>.5 and 0xff13b579 or fraction>.25 and 0xffea991d or 0xffe45346
  local shield=b.shield>0
  local under=b.superconduct>0
  local protected=(b.ward or 0)>0
  local w=193-(under and 31 or 0)-(protected and 31 or 0)
  local u=x-82+w/2
  local h=y+15
  local sh=v.C.shields[b.shieldEl]
  native(rect,k..'heart',x-101,h,28,shield and sh or 103102)
  pill(k..'track',u,h,w+1,16,0xffd9e8e4)
  if fraction>0 then
    local width=max(14,w*fraction)
    pill(k..'hp',u+(width-w)/2,h,width,14,bar)
    if width>20 then rect(k..'shine',u+(width-w)/2,h-3,width-11,3,0x55ffffff) end
  end
  if shield then
    local sw=max(5,w*min(1,b.shield/v.el.NUM.shield))
    rect(k..'shield',u+(sw-w)/2,h+11,sw,5,v.C.shieldTints[b.shieldEl] or 0xff4f9ced)
  end
  if protected then native(rect,k..'ward',x+(under and 70 or 101),h,29,103070) end
  if under then native(rect,k..'crack',x+101,h,29,103085) end
end
return M
