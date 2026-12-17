-- Shared motifs in 1600 × 900 design coordinates. The parent performs the one scale.
local M={}
local ok,bottom=pcall(function() return Enum.ImageFillVerticalType.Bottom end)
local origin=ok and bottom or 'Bottom'
local radial,top=pcall(function() return Enum.ImageFillRadialType.Top end)
function M.new(C,rect,pill)
  local T={}
  local dark,teal,gold,white=C.ink,C.teal,0xffc68725,0xffffffff
  local ivory,sun=0xfffffcf4,0xffffe298
  function T.star(k,x,y,d,col)
    local node=rect(k,x,y,d,d*1.24,col)
    node.image.s='fourstar'
  end
  local function line(k,x,y,w,d,c,degrees)
    rect(k,x,y,w,d,c,false,nil,degrees)
  end
  function T.round(k,x,y,w,h,r,c)
    r=math.min(r,h/2,w/2)
    rect(k..'a',x,y,w-2*r+1,h,c)
    rect(k..'b',x,y,w,h-2*r+1,c)
    for i=-1,1,2 do for j=-1,1,2 do
      rect(k..i..'_'..j,x+(w/2-r)*i,y+(h/2-r)*j,r*2,r*2,c,true)
    end end
  end
  function T.panel(k,x,y,w,h,r,c)
    r=r or 18
    T.round(k..'out',x,y,w+6,h+6,r+3,0xfffffff7)
    T.round(k..'line',x,y,w+2,h+2,r+1,0xffd6a048)
    T.round(k..'base',x,y,w-2,h-2,r-1,c or ivory)
  end
  function T.diamond(k,x,y,r,c)
    line(k..'o',x,y,r,r,gold,45)
    line(k..'l',x,y,r*.77,r*.77,sun,45)
    line(k..'i',x,y,r*.55,r*.55,c or teal,45)
    T.star(k..'s',x,y-r*.09,r*.35,white)
  end
  function T.flourish(k,x,y,dir,f)
    local l=f or 1
    line(k..'wire',x,y,l*93,2,gold)
    for i=-1,1,2 do
      rect(k..'e'..i,x+dir*i*10*l,y+i*3*l,32*l,13*l,gold,true,nil,dir*26)
      rect(k..'j'..i,x+dir*i*10*l,y+i*3*l,27*l,9*l,teal,true,nil,dir*26)
    end
    line(k..'vein',x,y,75*l,2,sun)
    T.star(k..'p',x+dir*32*l,y,14*l,gold)
  end
  -- Large stationary cards sit behind their contents. Five nested fills
  -- preserve the original border widths. The corner leaves meet at the tip.
  function T.cardFrame(k,x,y,w,h,fill,edge,hasTip)
    local colors={gold,sun,white,edge,fill}
    for n,pad in ipairs{16,13,9,5,0} do
      rect(k..'band'..n,x,y,w+pad,h+pad,colors[n])
    end
    for i=-1,1,2 do for j=-1,1,2 do
      local id=k..i..':'..j
      local u,v=x+i*w/2,y+j*h/2
      for a=0,1 do
        local cx,cy=u-i*(5+18*a),v-j*(23-18*a)
        local rot=-i*j*(65-40*a)
        rect(id..'leafG'..a,cx,cy,39,14,gold,true,nil,rot)
        rect(id..'leaf'..a,cx,cy,32,8,edge,true,nil,rot)
      end
      line(id..'jewel',u,v,17,17,gold,45)
    end end
    if hasTip then return end -- the ballot already puts its jewel here
    line(k..'base',x,y+h/2+4,20,20,gold,45)
    line(k..'inset',x,y+h/2+4,12,12,edge,45)
  end
  function T.frame(k,x,y,w,h,fill,edge,ornate)
    local r=ornate and 34 or 16
    T.round(k..'out',x,y,w+16,h+16,r+6,gold)
    T.round(k..'shine',x,y,w+13,h+13,r+5,sun)
    T.round(k..'trim',x,y,w+9,h+9,r+3,white)
    T.round(k..'color',x,y,w+5,h+5,r,edge or teal)
    T.round(k..'body',x,y,w,h,r-2,fill)
    for i=-1,1,2 do for j=-1,1,2 do
      local id=k..i..':'..j
      local u,v=x+i*(w/2-2),y+j*(h/2-2)
      local s=ornate and 1.3 or .76
      for a=0,1 do
        local dx,dy=(a*15+3)*s,((1-a)*15+3)*s
        local rot=a==0 and -i*j*65 or -i*j*25
        rect(id..'leafG'..a,u-i*dx,v-j*dy,30*s,11*s,gold,true,nil,rot)
        rect(id..'leaf'..a,u-i*dx,v-j*dy,26*s,7*s,sun,true,nil,rot)
        rect(id..'vein'..a,u-i*dx,v-j*dy,21*s,3*s,edge or teal,true,nil,rot)
      end
      T.diamond(id,u,v,13*s,edge)
    end end
    T.diamond(k..'bottom',x,y+h/2+4,ornate and 20 or 14,edge)
  end
  function T.arrow(k,x,y,dir,d,c,double)
    local t=d*.19
    line(k..'stem',x,y,d,t,c,0)
    for i=-1,1,2 do
      if i==dir or double then
        for a=-1,1,2 do
          local tag=k..i..'_'..a
          line(tag,x+i*.321*d,y+a*.173*d,.53*d,t,c,45*i*a)
          rect(tag..'cap',x+i*.145*d,y+a*.35*d,t,t,c,true)
        end
      end
      rect(k..'end'..i,x+i*d*.49,y,t,t,c,true)
    end
  end
  function T.turn(k,x,y,d,c)
    local r=d*.39
    for i=0,18 do
      local a=(i+1)*math.pi*.087
      rect(k..'p'..i,x+r*math.cos(a),y+r*math.sin(a),d*.21,d*.21,c,true)
    end
    line(k..'h',x+.3*d,y-.18*d,.43*d,d*.16,c,-18)
    line(k..'v',x+.48*d,y-.31*d,.16*d,.43*d,c,-18)
  end
  function T.eye(k,x,y,d)
    rect(k..'lens',x,y,d,d*.65,dark,true)
    rect(k..'white',x,y,d*.84,d*.51,white,true)
    rect(k..'dot',x,y,d*.39,d*.39,dark,true)
    rect(k..'glint',x+d*.05,y-d*.08,d*.1,d*.1,white,true)
    for side=-1,1,2 do line(k..side,x+side*d*.44,y,d*.2,d*.2,dark,45) end
  end
  function T.check(k,x,y,d)
    rect(k..'rim',x,y,d,d,ivory,true)
    rect(k..'bg',x,y,d-5,d-5,0xff06783f,true)
    line(k..'l',x-d*.14,y+d*.04,d*.29,d*.104,white,-46)
    line(k..'r',x+d*.083,y,d*.45,d*.104,white,48)
  end
  function T.book(k,x,y)
    for i=-1,1,2 do
      local id=k..i
      local u=x+i*18
      T.round(id..'rim',u,y,39,55,5,dark)
      T.round(id..'paper',u,y,34,50,4,0xfffff2c2)
      for n=1,3 do line(id..n,u,y-20+n*10,21,2,gold,i*10) end
      line(id..'page',u,y+26,36,3,dark,12*i)
    end
  end
  function T.timer(k,x,y,r)
    rect(k..'rim',x,y,r*2,r*2,dark,true)
    rect(k..'face',x,y,r*1.65,r*1.65,ivory,true)
    line(k..'hand',x,y-r*.34,r*.14,r*.78,dark,0)
    line(k..'short',x+r*.22,y+r*.14,r*.65,r*.14,dark,-33)
  end
  -- Reserve light and dark passes for a fine gold lip around every key.
  function T.rim(k,x,y,w,h)
    pill(k..'border',x,y,w+10,h+10,white)
    pill(k..'edge',x,y,w+7,h+7,gold)
    pill(k..'paper',x,y,w+4,h+4,ivory)
    pill(k..'wire',x,y,w-2,h-2,sun)
    pill(k..'in',x,y,w-5,h-5,ivory)
  end
  function T.projection(k,x,y,d)
    local edge=0xff48d892
    rect(k..'fill',x,y,d-3,d-3,0x4834e486)
    for i=-1,1,2 do
      for j=-1,1 do
        line(k..'x'..i..'_'..j,x+j*d*.29,y+i*(d-2)/2,d*.232,1.75,edge,0)
        line(k..'y'..i..'_'..j,x+i*(d-2)/2,y+j*d*.29,1.75,d*.232,edge,0)
      end
    end
  end
  function T.marker(x,y)
    pill('ownFlag',x,y,55,35,0xff007150)
    line('ownPointer',x,y+16,15,15,0xff007150,45)
    T.star('ownStar',x-30,y+33,15,0xffffcf26)
    T.star('ownGlint',x+29,y+25,11,0xffffeb50)
  end
  function T.skill(k,x,y,r,charge,art)
    local frac=math.min(1,math.max(0,charge))
    for i=1,4 do
      local d=2*r+4-i*3
      rect(k..'outer'..i,x,y,d,d,({white,gold,sun,teal})[i],true)
    end
    local scale=(r-4)*2.2/960
    -- Only the reservoir gets a vertical clip. Large fitted ellipses would
    -- otherwise turn green in a single jump when the level reaches the center.
    local diameter=(r-5)*2
    rect(k..'empty',x,y,diameter,diameter,0xff144438,true)
    local water=rect(k..'water',x,y,diameter,diameter,0xff60b519,true)
    water.fill={mode='v',type=origin,amount=frac}
    if frac>0 and frac<1 then
      local w=diameter*math.sqrt(4*frac*(1-frac))
      local level=y+diameter*(.5-frac)
      rect(k..'surface',x,level,w,7,0x9bedff4f,true)
      rect(k..'light',x,level,w,2,0xfffffe9b,true)
    end
    if T.emblem then T.emblem(k,x,y,r)
    else T.insignia(k,x,y,scale,art) end
    T.diamond(k..'shoe',x,y+r-1,r*.24,teal)
    T.star(k..'spark',x+r*.8,y-r*.58,r*.32,white)
  end
  function T.arc(k,x,y,r,value,color)
    local node=rect(k,x,y,2*r,2*r,color,true)
    node.image.s='ring'
    node.fill={mode='r360',type=radial and top or 'Top',amount=math.min(1,math.max(0,value))}
  end
  function T.leaf(k,x,y,d,angle)
    rect(k..'edge',x,y,d+3,d*.54,0xfffff9a2,true,nil,angle)
    rect(k,x,y,d,d*.42,0xff8fce18,true,nil,angle)
    rect(k..'stem',x,y,d,2,0xfff6ff91,true,nil,angle)
  end
  function T.heart(k,x,y,d)
    for j=-1,1,2 do
      rect(k..'lobe'..j,x+j*d*.215,y-d*.15,d*.58,d*.58,0xffff8530,true)
    end
    line(k..'tip',x,y+d*.045,d*.60,d*.60,0xffff8530,45)
    rect(k..'shine',x-d*.25,y-d*.26,d*.24,d*.11,white,true,nil,36)
  end
  function T.insignia(k,x,y,scale,art)
    for i,a in ipairs(art.skill) do
      local color=a[6]
      local lum=(((color>>16)&255)*2+((color>>8)&255)*5+(color&255))//8
      local alpha=math.max(0,math.min(255,(lum-111)*2))
      if lum<112 then alpha=math.min(136,(112-lum)*3) color=0x0c3e19 end
      local tint=(alpha<<24)|(color&0xffffff)
      rect(k..'m'..i,x+(a[1]-480)*scale,y+(a[2]-480)*scale,a[3]*scale,a[4]*scale,tint,not a[7],nil,a[5])
    end
  end
  return T
end
return M
