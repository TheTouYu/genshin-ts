-- 棋盘常态只加一枚原生贴图。颜色底不跟着元素量变化。
local M={}
local min,max,floor=math.min,math.max,math.floor
local function native(rect,k,x,y,d,id,a)
  local n=rect(k,x,y,d,d,((a or 255)<<24)|0xffffff)
  n.image={s=id,source='StaticReference'}
end
local function alpha(m,life)
  if m.weak then return 65 end
  if m.left<=0 then return 0 end
  -- 只量化图标 alpha，保留末段下限，避免每帧重设所有图像。
  return 90+floor(min(1,m.left/life)*15+.5)*11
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
      if m.quick then
        native(rect,id,u,v,d*.94,103025,alpha(m,el.NUM.quick))
      else
        M.icon(rect,id,u,v,d*.88,m.el,alpha(m,el.NUM.life))
      end
    end
  end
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
  text(k..'score',x+46,y-14,138,score,min(25,210/#score),col)
  local fraction=max(0,min(1,b.hp/max(1,b.max)))
  local bar=fraction>.5 and 0xff13b579 or fraction>.25 and 0xffea991d or 0xffe45346
  local shield=b.shield>0
  local under=b.superconduct>0
  local w=under and 162 or 193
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
  if under then native(rect,k..'crack',x+101,h,29,103085) end
end
return M
