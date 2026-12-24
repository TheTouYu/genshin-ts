-- Client controls share the production renderer, center anchor, 1600x900 design canvas.
local U={}
local links={103011,103013,103010,103008}
local names={'纳西妲','哥伦比娅','甘雨','刻晴'}
local accents={0xffc0f78e,0xff8aeaff,0xffb6f1ff,0xffe2c4ff}
U.names,U.accents=names,accents
U.paper,U.gold,U.ink,U.mint=0xfffffcf1,0xffffdf98,0xff124f48,0xffaff3de
function U.begin(s,emit)
 local u={nodes={},n=0}
 local scale=s.scale or 1
 local nodes=u.nodes
 local function add(k,t,x,y,w,h)
  local n={key=k,name=k,tpl=t,layer='hud',pos={(x-800)*scale,(450-y)*scale},size={w*scale,h*scale}}
  nodes[#nodes+1]=n
  return n
 end
 function u.im(k,id,x,y,w,h,col)
  local n=add(k,'cell',x,y,w,h)
  n.image={s=id>100000 and id or id+107100,source='StaticReference'}
  n.color=col or 0xffffffff
  return n
 end
 function u.box(k,x,y,w,h,col,round)
  local n=add(k,'cell',x,y,w,h)
  n.image=round and 'circle' or 'rect'
  n.color=col
  return n
 end
 function u.t(k,text,x,y,w,z,col,align)
  local n=add(k,'stext',x,y,w,z*1.55+8)
  n.font=math.max(10,math.floor(z*scale+.25))
  n.text=tostring(text)
  n.fcolor=col or U.paper
  n.bg=0
  n.align=align or 'Middle'; n.valign='Middle'
  return n
 end
 function u.left(k,text,x,y,w,z,col) return u.t(k,text,x+w/2,y,w,z,col,'Left') end
 function u.hit(key,x,y,w,h)
  local n=add(key,'hit',x,y,w,h)
  n.color=nil
  n.cursor={'CursorDown','CursorUp','CursorExit'}
  n.on={CursorDown=function()emit(key,true)end,CursorUp=function()emit(key,false)end,
    CursorExit=function() if s.finger==key then emit(key,false,true) end end}
 end
 function u.key(k,x,y,text,w)
  w=w or 42
  u.im(k..'key',40,x,y,w,30)
  u.t(k..'kbd',text,x,y-1,w-3,17,0xfffffcef)
 end
 function u.btn(k,str,x,y,w,light)
  local down=s.finger==k
  u.im(k..'panel',down and 45 or light and 38 or 39,x,y,w,68)
  u.t(k..'label',str,x,y-2,w-20,24,(light or down) and U.ink or U.paper)
  u.hit(k,x,y,w,64)
 end
 function u.avatar(k,id,x,y,w,active)
  u.im(k..'frame',24+id,x,y,w*1.32,w*1.32,active and 0xffffffff or 0x00ffffff)
  u.im(k..'av',20+id,x,y,w,w)
  u.box(k..'disk',x+w*.36,y+w*.32,28,28,U.paper,true)
  u.im(k..'el',links[id],x+w*.36,y+w*.32,26,26)
 end
 function u.el(k,id,x,y,size) u.im(k,links[id],x,y,size,size) end
 function u.gauge(k,x,y,w,h,f,col)
  u.box(k..'track',x+w*.5,y,w,h,0xff9abcb5)
  local a=math.max(.01,math.min(1,f))*w
  u.box(k..'value',x+a*.5,y,a,h,col)
 end
 function u.close(k,x,y)
  u.im(k..'disc',51,x,y,62,62)
  u.im(k..'back',95,x,y,31,31)
  u.hit(k,x,y,68,68)
 end
 return u
end
return U
