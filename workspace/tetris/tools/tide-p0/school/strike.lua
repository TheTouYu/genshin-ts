-- Preview only. Distances use empty grid cells. FX use logical pc-canvas pixels.
local M={}
local names={'双手剑','单手剑','长柄武器','法器','弓'}
M.names=names
local max,min,abs=math.max,math.min,math.abs
local sqrt,pi,cos,sin=math.sqrt,math.pi,math.cos,math.sin
local floor=math.floor
local function pt(x,y) return 591+38*x,60+38*y end
local function clamp(t) return min(1,max(0,t)) end
local function rgb(c,a) return floor(255*clamp(a)+.5)*16777216+c end
local function cell(g,x,y) return g.f.cells[y] and (g.f.cells[y][x] or 0)~=0 end
-- Each ray stops at the surface. Only spear rays continue through contiguous material.
function M.plan(g,w,chain,heavy)
 local x,y=g:aim()
 if not x then return end
 while g:aim() and y<20 do
  local inside=false
  for _,c in ipairs(g.ab.pieceCells(g.p)) do if c.col==x and c.row==y+1 then inside=true end end
  if not inside then break end
  y=y+1
 end
 local wide=w==1 and (chain==2 or heavy)
 local reach=({wide and 2 or 1,2,2,5,20})[w]
 local span=(wide or w==2) and 1 or 0
 local stop=min(20,y+reach+1)
 local a={x=x,y=y,w=w,reach=reach,chain=chain,heavy=heavy,wide=wide,stop=stop,
  force=({100,35,35,10,5})[w],t=0,hits={},rays={},el=w==4 and 4 or w==5 and heavy and 3 or nil}
 if heavy and w<=3 then a.force=a.force*2 end
 local cols={}
 if heavy and w==4 then cols=g:profile()
 else for col=max(1,x-span),min(10,x+span) do cols[#cols+1]=col end end
 local need=99
 for _,col in ipairs(cols) do
  local surface=g:top(col)
  local can=surface and surface<=stop and surface>y
  if surface then need=min(need,surface-stop) end
  local ray={x=col,y=can and surface or stop,ok=can}
  a.rays[#a.rays+1]=ray
  for k=0,(w==3 and 2 or 0) do
   if not can or not cell(g,col,surface+k) then break end
   a.hits[#a.hits+1]={x=col,y=surface+k}
  end
 end
 local row=a.rays[1].y
 for _,ray in ipairs(a.rays) do
  if ray.x==x then row=ray.y end
 end
 a.endRow=row
 a.need=need
 a.contact=({wide and .30 or .24,.17,.19,.14+.045*(row-y),.025+.026*(row-y)})[w]
 a.life=a.contact+.31
 return a
end
local function impact(g,a)
 a.done=true
 local hits,removed,shatter=0,0,0
 for _,p in ipairs(a.hits) do
  if cell(g,p.x,p.y) then
   hits=hits+1
   local index=p.y*32+p.x
   if a.el then
    g.E.apply(g.c,1,p.y,p.x,{el=a.el,units=1,source=1})
   end
   local icy=g.E.at(g.b,p.y,p.x,10)
   g.wear[index]=(g.wear[index] or 0)+a.force
   if icy and g.wear[index]>=60 then
    g.E.apply(g.c,1,p.y,p.x,{el=5,units=1,source=1})
    shatter=shatter+1;g.wear[index]=nil
   elseif not icy and g.wear[index]>=100 then
    if g:erase(p.x,p.y,true) then removed=removed+1 end
    g.wear[index]=nil
   end
  end
 end
 local msg
 if hits==0 then msg=a.need==99 and (a.w==5 and '空列  ·  箭矢飞出棋盘' or '未命中  ·  下方没有目标') or '未命中  ·  还差 '..max(1,a.need)..' 格'
 elseif shatter>0 then msg='碎冰  ·  '..shatter..' 格'
 elseif removed>0 then msg='命中 '..hits..' 格  ·  击碎 '..removed..' 格'
 elseif a.el then
  local p=a.hits[1]
  local mark=g.E.at(g.b,p.y,p.x,10)
  local core=g.E.at(g.b,p.y,p.x,9)
  msg=mark and '命中水格  ·  冻结' or core and '命中水格  ·  绽放' or (a.el==3 and '附冰' or '附草')..'  ·  '..hits..' 格'
 else msg='命中 '..hits..' 格  ·  每格削韧 '..a.force end
 a.count=hits;a.removed=removed;a.shatter=shatter
 g.msg=msg;g.bad=hits==0
 print(('blade/hit w=%d chain=%d charged=%d origin=%d,%d stop=%d hits=%d break=%d ice=%d sp=%d %s'):format(
 a.w,a.chain,a.heavy and 1 or 0,a.x,a.y,a.endRow,hits,removed,shatter,floor(g.sp),msg))
end
function M.tick(g,dt)
 g.time=g.time+dt
 if g.tired and g.time>g.tired then g.sp=min(100,g.sp+dt*6) end
 if g.held then g.held=g.held+dt end
 if g.a then
  local a=g.a
  a.t=a.t+dt
  if not a.done and a.t+1e-6>=a.contact then impact(g,a) end
  if a.t>=a.life then g.a=nil end
 end
end
function M.start(g,w)
 local heavy=(g.held or 0)>=(w==5 and .6 or .38)
 g.held=nil
 if g.a and g.a.t<g.a.contact+.08 then g.bad=true;g.msg='上一击还未收势';return end
 if heavy and g.sp<40 then g.bad=true;g.msg='重击需 40 体力';return end
 local chain=g.prev==w and g.nextChain and g.nextChain>g.time and 2 or 1
 g.a=M.plan(g,w,chain,heavy)
 if not g.a then return end
 if heavy then g.tired=g.time+1;g.sp=g.sp-40 end
 g.prev=w;g.nextChain=(chain==1 and not heavy) and g.time+1.45 or nil
 g.msg=heavy and '重击' or '普攻  ·  第 '..chain..' 段';g.bad=false
end
-- Render as short strokes and dots in the existing renderer. No bitmap or sprite sheet for attacks.
function M.paint(g,w,u)
 local count=0
 local function shape(x,y,b,h,c,angle,dot)
  if b<=.15 or h<=.15 then return end
  count=count+1
  local n=u.box('weaponFX'..count,x,y,b,h,c,dot)
  n.rot=angle or 0
 end
 local function line(x,y,X,Y,d,c)
  local dx,dy=X-x,Y-y
  shape((x+X)/2,(y+Y)/2,sqrt(dx*dx+dy*dy)+.8,d,c,-math.deg(math.atan(dy,dx)))
 end
 local function dot(x,y,d,c)shape(x,y,d,d,c,0,true)end
 local function flare(x,y,k,c,a)
  dot(x,y,47*k,rgb(c,.29*a))
  shape(x,y,27*k,27*k,rgb(c,.85*a),45)
  shape(x,y,15*k,15*k,rgb(0xfffdec,a),45)
  shape(x,y,4*k,58*k,rgb(c,.96*a),-25)
  shape(x,y,67*k,3*k,rgb(0xfffcda,a),-25)
 end
 local function broken(a,t)
  if a.count==0 then return end
  local h=1-t
  local col=a.el==4 and 0x60c419 or a.el==3 and 0x0fcaff or 0xff990d
  for i,p in ipairs(a.hits)do
   local x,y=pt(p.x,p.y)
   local size=1.1-.6*t
   if #a.hits==1 then
    flare(x,y,size,col,h)
    for j=1,5 do
     local theta=j*2*pi/5+.36
     local r=15+t*44
     local dx,dy=cos(theta),sin(theta)
     line(x+r*dx,y+r*dy,x+(r+14*h)*dx,y+(r+14*h)*dy,4*h,rgb(col,h))
    end
   else
    if t>.36 then dot(x,y,44*size,rgb(col,.3*h)) end
    shape(x,y,22*size,22*size,rgb(col,h),45)
    shape(x,y,12*size,12*size,rgb(0xfffde1,h),45)
    shape(x,y,41*size,3.5*size,rgb(col,h),23)
   end
  end
 end
 -- Two short cuts stay on a weakened cell, even after the impact has faded.
 if not g.a or g.a.t>g.a.contact+.2 then
 for key,force in pairs(g.wear) do
  local x,y=pt(key%32,key//32)
  if force>=35 then
   line(x+5,y-16,x-5,y,2.6,0xe7543033)
   line(x-5,y,x+4,y+6,2.6,0xe7543033)
   if force>=70 then line(x+4,y+6,x-3,y+16,2.6,0xe7543033) end
  elseif force==5 then line(x+6,y-12,x-2,y-4,2.5,0xea5d4523) end
 end
 end
 local a=g.a
 if not a then
  if g.held and g.p then
   local x,y=pt(g:aim())
   local k=clamp(g.held/(w==5 and .6 or .38))
   local tint=w==4 and 0x74c921 or w==5 and 0x06b7ee or 0xffaf18
   dot(x,y,58,rgb(tint,.14+.17*k))
   for i=1,8 do
    local q=i*pi*.25+g.held*3;local r=38-14*k
    shape(x+r*cos(q),y+r*sin(q),4,10,rgb(tint,.85),-math.deg(q))
   end
   if k==1 then flare(x,y,.61,tint,1) end
  end
  return count
 end
 local x,y=pt(a.x,a.y)
 local _,Y=pt(a.x,a.endRow)
 local t=clamp(a.t/a.contact)
 local age=max(0,a.t-a.contact)
 local fade=1-clamp(age/.21)
 local gold=0xfba319
 w=a.w
 if fade>0 and not (a.done and age>.105 and a.count>0) then
  if w<=2 then
   -- Rotate a tapered blade about the source. At contact the middle of the arc is at Y.
   local heavy=w==1
   local radius=heavy and (a.wide and 73 or 42) or 66
   local n=heavy and 9 or 8
   local cut=(a.chain==2 and -1 or 1)
   local angle=1.17
   local function sweep(z)
    local q=cut*angle*(2*z-1)
    return x+radius*sin(q),Y-(Y-y)*.72*(1-cos(q))
   end
   local front=min(1,t*1.24)
   for layer=1,2 do
   for i=1,n do
    local z=i*front/n
    local ax,ay=sweep((i-1)*front/n)
    local bx,by=sweep(z)
    local thickness=(heavy and 18 or 10)*(.16+.84*sin((i-.5)*pi/n))
    if layer==1 then
     local dx,dy=(bx-ax)*.125,(by-ay)*.125
     line(ax-dx,ay-dy,bx+dx,by+dy,thickness,rgb(i<=2 and 0xffc82b or 0xf18b08,fade*(.65+.35*i/n)))
    elseif not a.done then
     line(ax,ay-2,bx,by-2,thickness*.52,rgb(0xfff378,fade))
    end
    end
   end
   if not a.done then
    local ax,ay=sweep(front)
    line(ax,ay,ax+cut*5,ay-12,3,0xffffd432)
    dot(ax,ay,heavy and 11 or 7,0xffffed84)
   end
  elseif w==3 and (not a.done or a.count==0) then
   local _,dest=pt(a.x,a.hits[#a.hits] and a.hits[#a.hits].y or a.endRow)
   local p=y+(dest-y)*t
   local bottom=p-22
   if bottom>y then
    line(x,y,x,bottom,14,rgb(0xffb425,.31*fade))
    line(x,y,x,bottom,7,rgb(0xe9900a,fade))
    line(x,y,x,bottom,3,rgb(0xfffee0,fade))
    for i=-1,1,2 do
     line(x+12*i,y+10,x+12*i,p-35,2,rgb(gold,.78*fade))
    end
   end
   for i=-1,1,2 do
    line(x+10*i,p-27,x,p,5,rgb(0xf28909,fade))
    line(x+10*i,p-27,x,p-20,4,rgb(gold,fade))
   end
   shape(x,p-19,11,11,rgb(0xffcc26,fade),45)
   line(x,p-20,x,p-5,3,rgb(0xffffda,fade))
  elseif w==4 then
   local p=y+(Y-y)*clamp((a.t-.14)/(a.contact-.14))
   local tint=0x7dbf13
   if not a.done and (not a.heavy or t<.4) then
    local spin=t*5
    local k=13+16*min(1,t*4)
    for i=0,5 do
     local q=spin+pi*i/3
     shape(x+k*cos(q),y+k*sin(q),8,8,rgb(0x70bb18,.93),45)
    end
    if p>y+15 then
     line(x,y,x,p,11,rgb(0x9fd92d,.33))
     line(x,y,x,p,3,rgb(0x6fb807,.95))
    end
   end
   if a.heavy and t>=.4 and not a.done then
    for _,r in ipairs(a.rays) do
     if r.x~=a.x then
      local ex,ey=pt(r.x,r.y)
      local k=clamp((a.t-.14)/(a.contact-.14))
      local X,L=x+(ex-x)*k,y+(ey-y)*k
      line(x,y,X,L,4,rgb(tint,fade*.74))
      shape(X,L,16,16,rgb(tint,fade),45)
      shape(X,L,7,7,rgb(0xffffbf,fade),45)
     end
    end
   end
   if not a.done or a.count==0 then
   dot(x,p,51,rgb(0xa3e832,.26*fade))
   for i=0,3 do
    local q=pi*.5*i+3*t
    local cx,cy=x+cos(q)*10,p+sin(q)*10
    shape(cx,cy,14,14,rgb(0x459815,fade),45-math.deg(q))
    shape(cx,cy,9,9,rgb(0xc2ef39,fade),45-math.deg(q))
   end
   shape(x,p,11,11,rgb(0xfffee5,fade),45)
   end
  elseif w==5 and (not a.done or a.count==0) then
   local p=y+(Y-y)*t
   local ice=a.heavy
   local c=ice and 0x099fdc or 0xae6920
   if a.done then fade=fade*fade end
   if p>y+40 then
    line(x,y+10,x,p-15,ice and 16 or 7,rgb(ice and 0x25defb or 0xffb719,.28*fade))
    line(x,y+10,x,p-15,3,rgb(ice and 0x47d7fa or 0xffc83e,.83*fade))
   end
   line(x,p-59,x,p-5,5,rgb(c,fade))
   for i=-1,1,2 do
    line(x+i*10,p-23,x,p,5,rgb(c,fade))
    line(x+i*10,p-23,x,p-16,4,rgb(c,fade))
    line(x+i*7,p-61,x,p-50,4,rgb(c,fade))
    line(x+i*7,p-53,x,p-42,4,rgb(c,fade))
    if ice then
     line(x+i*12,p-32,x+i*12,p-83,2,rgb(0x0bb6f9,fade*.82))
     shape(x+i*16,p-35+i*11,7,7,rgb(0x01aee0,fade),45)
    end
   end
   line(x,p-17,x,p-5,3,rgb(ice and 0xcdffff or 0xffdc59,fade))
  end
 end
 if a.done then broken(a,clamp(age/.31)) end
 return count
end
return M
