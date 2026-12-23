-- Direct-play screens use a single 1600 x 900 coordinate system (origin at top left).
-- Fitted actors only move paint. Hit targets and labels keep their layout.
local M={}
-- The same clock drives foreground light, moving air, and the hand animation.
-- Keep the layout in the source painting's coordinates. A nil pose is a
-- deterministic comparison frame, including the rotation of drifting leaves.
local air={sun=true,bokeh=true,logoStars=true,auraL=true,auraR=true}
local rings={{'glintL0','glintL1',1,0},{'glintR0','glintR1',-1,1.9}}
for _,pair in ipairs(rings) do air[pair[1]],air[pair[2]]=true,true end
local breeze={}
for i=0,5 do breeze[i+1]='petal'..i;air[breeze[i+1]]=true end
local function wallpaper(layer,s)
  local cast=layer.pose
  local x,y=s*1600/1672,s*900/941
  local sin,cos=math.sin,math.cos
  function layer.pose(t,move)
    local lx,ly,rx,ry=cast(t,move)
    if not t then
      for id in pairs(air) do move(id,0,0) end
      return
    end
    local wind=sin(.86*t)+.27*sin(1.72*t+.6)
    move('sun',x*17*sin(t*.48),0)
    move('bokeh',x*6*sin(t*.72),y*10*sin(t*.53))
    local flash=.91+.19*sin(t*3.15)
    move('logoStars',0,0,0,flash,flash)
    for j,key in ipairs(breeze) do
      local a=.73*t+j*2.13
      local width=.45+.55*math.abs(cos(1.7*a))
      move(key,x*(36*sin(a)+9*wind),y*(26*cos(a)+11*sin(2*a)),27*sin(a*1.7),width,1)
    end
    -- Counter-rotating sparks, each with a separate rise and fall. The
    -- highlights run around the crystal, clear of the eyes and fingers.
    for i,pair in ipairs(rings) do
      local a=t*2.1+pair[4]
      local hx,hy=i==1 and lx or rx,i==1 and ly or ry
      local k=1+.09*cos(a*2)
      move(i==1 and 'auraL' or 'auraR',hx,hy,0,k,k)
      local dx=x*54*(cos(a)-1)
      local dy=41*sin(a)*pair[3]+13*cos(a)
      local scale=.73+.26*sin(a)
      move(pair[1],hx+dx,hy+y*dy,a*57.29578*pair[3]%360,scale,scale)
      move(pair[2],hx-dx,hy-y*dy,a*57.29578*pair[3]%360,1.46-scale,1.46-scale)
    end
  end
end
function M.new(env)
  local cfg,kit=env.config,env.kit
  local C=cfg.QUICK
  local trim=env.load('view_quick_trim')
  local guide=env.load('view_quick_guide')
  local musicView=env.load('view_quick_music')
  local roles=env.load('copy').ROLES
  local wallpaperView=env.load('view_quick_wallpaper')
  local bloom=env.load('view_quick_bloom')
  local art=env.load('view_quick_art')
  local EV=env.load('view_element')
  local EFX=env.load('view_element_fx')
  local EL=env.load('core_element')
  local ink,paper,gold,teal,purple=C.ink,C.paper,C.gold,C.teal,C.violet
  local white=0xffffffff
  local map={}
  for i,k in ipairs{'g','v','b','c','o','y','r'} do map[C.colors[i]]=art.colors[k] end
  if cfg.COL_GRAY then map[cfg.COL_GRAY]=C.stone end
  local pastel={}
  for color,palette in pairs(map) do
    local p={}
    local function tint(v) return v+math.floor((255-v)*C.pastel+.5) end
    for i,v in ipairs(palette) do
      p[i]=0xff000000 | (tint((v>>16)&255)<<16) | (tint((v>>8)&255)<<8) | tint(v&255)
    end
    pastel[color]=p
  end
  pastel[cfg.COL_GRAY]=C.abyss
  local scenes,canvas={}
  local function render(q,o,action,press,warm)
    local page,sel,me,m=q.panel or q.page,q.choice,q.self,q.m
    local w,h=o.W,o.H
    local s=math.min(w/1600,h/900)
    -- Keep gameplay hits away from the native chat controls. The landscape is full bleed.
    local base,dy=s,0
    local cx,cy=800-w/(2*s)+C.chat.w,450+h/(2*s)-C.chat.h
    local function fit(bottom)
      local k=cx>0 and math.min(1,(cy-10)/bottom) or 1
      s,dy=base*k,450*base*(1-k)
    end
    local function place(x,y)
      return (x-800)*s,(450-y)*s+dy
    end
    local selected=q.wallpaper and q.wallpaper.selected
    local custom=selected and selected~='default'
    local signature=w..'/'..h..(custom and '/panorama' or '')
    if signature~=canvas then scenes,canvas={},signature end
    local function sheet(kind)
      local layer={canvas=canvas,kind=kind,w=w,h=h}
      scenes[kind]=layer
      return layer
    end
    local out={}
    local motion={hits={},lines={}}
    out.motion=motion
    local function anchor(x,y,span)
      local u,v=place(x,y)
      return {u,v,span*s}
    end
    local function add(n) out[#out+1]=n end
    local origin
    local function rect(key,x,y,b,d,color,circle,layer,angle)
      local u,v=place(x,y)
      if origin then
        -- 平移时只更新父节点。抹去浮点抵消误差，防止局部坐标产生无意义的微小变化。
        u=math.floor((u-origin.pos[1])*1e6+.5)/1e6
        v=math.floor((v-origin.pos[2])*1e6+.5)/1e6
      end
      add{key=key,name=key,tpl='cell',layer=layer or 'card',pos={u,v},parentKey=origin and origin.key,
        size={b*s,d*s},color=color,image={s=circle and 'circle' or 'rect'},rot=angle}
      return out[#out]
    end
    local function text(k,x,y,b,str,font,col,layer,align)
      local u,v=place(x,y)
      add(kit.text{key=k,x=u,y=v,w=b*s,text=tostring(str),
        font=math.max(11,math.floor(s*font)),color=col or ink,layer=layer or 'touch',align=align or 'Middle'})
    end
    local function pill(k,x,y,b,d,col)
      local a=(b-d)/2
      if a>0 then rect(k..'C',x,y,b-d+1,d,col) end
      rect(k..'L',x-a,y,d,d,col,true)
      if a>0 then rect(k..'R',x+a,y,d,d,col,true) end
    end
    local T=trim.new(C,rect,pill)
    local pc=o.mobile==false and not o.pad
    -- Every interaction uses the same states, including cards and portraits.
    local function halo(k,x,y,b,d,on)
      local first=#out+1
      local edge=b/2
      for j=1,4 do
        local pad=(5-j)*13
        if b==d then rect(k..'aura'..j,x,y,b+pad,d+pad,0x50fff071,true)
        else pill(k..'aura'..j,x,y,b+pad,d+pad,0x28fff071) end
      end
      T.star(k..'hintTop',x,y-d/2-17,30,0xfffff6ad)
      T.star(k..'hintRight',x+edge+6,y-d*.4,34,white)
      T.star(k..'hintLeft',x-edge-6,y+d*.4,24,white)
      if not on then for i=first,#out do out[i].color=0 end end
    end
    local ice
    local function hit(k,x,y,b,d,hold)
      motion.hits[k]=anchor(x,y,math.max(58,math.min(108,d*.9,b*.9)))
      local held=q.pressed==k
      if not ice and (held or (pc and q.hover==k)) then
        local id='react_'..k
        local tint=held and 0x55935615 or 0x44fff398
        local c=held and 0xffffc143 or 0xffffec91
        local ww,hh=b-9,d-9
        if b<=d*1.5 or k=='help' or k=='roster' then
          rect(id,x,y,ww,hh,tint,math.abs(b-d)<24)
        end
        local edge=math.min(ww*.23,40)
        for j=-1,1,2 do
          T.star(id..'star'..j,x+j*(ww*.5+(held and -10 or 3)),y,held and 14 or 22,c)
          rect(id..'light'..j,x+j*edge*.43,y-hh*.45,edge,3,c)
        end
      end
      add{key='quick.'..k,name='quick.'..k,tpl='hit',layer='modal',
        pos={place(x,y)},size={b*s,d*s},
        on={CursorClick=not hold and function() action(k) end or nil,
          CursorEnter=function()
            if pc and q.hover~=k then
              q.hover=k
              if env.sound and not hold then env.sound('hover') end
            end
          end,
          CursorDown=function() press(k,true,hold) end,CursorUp=function() press(k,false) end,
          CursorExit=function()
            if q.hover==k then q.hover=nil end
            press(k,false)
          end}}
    end
    local function keycap(k,x,y)
      local label=pc and C.keys[k]
      if not label then return end
      local id='key_'..k
      T.panel(id,x,y,77,41,12,ice and 0xff236697 or q.pressed==k and 0xff318864 or 0xff09574c)
      text(id..'Letter',x,y,69,label,30,white)
    end
    local function button(k,x,y,b,d,label,on,font,hold)
      local held=not ice and q.pressed==k
      local accent=not ice and (on or held or (pc and q.hover==k))
      -- Reserve under the face before first press. A late-created halo would cover the label.
      halo(k,x,y,b,d,held or (on and (page=='single' or page=='multi')))
      if held then y=y+3 end
      T.rim(k,x,y,b,d)
      if b>d then
        for i=1,18 do
          local yy=(i-9.5)*.049
          local width=b-d+math.sqrt(1-yy*yy*4)*(d-9)
          local color=accent and (0xffff0000+math.floor(253-5*i)*256+math.floor(203-10.5*i))
            or 0xffff0000+(255-i//2)*256+255-i
          if ice then color=EFX.iceTint(i)
          elseif held then color=0xffe00000+(233-6*i)*256+math.max(0,164-10*i)
          elseif pc and q.hover==k then color=0xffff0000+(255-4*i)*256+214-9*i end
          rect(k..'shade'..i,x,y+yy*d,width,d*.049+1,color)
        end
        for i=-1,1,2 do T.diamond(k..'tip'..i,x+i*b/2,y,16,accent and white or teal) end
      else
        rect(k..'circle',x,y,b-7,d-7,ice and 0xffb3edff or accent and 0xffffd86a or 0xfffffbef,true)
        for i=1,12 do
          local yy=(i-6.5)/13
          local tint=0xffff0000+(250-i*6)*256+183-i*14
          rect(k..'tint'..i,x,y+yy*(d-10),math.sqrt(1-4*yy*yy)*(d-14),(d-11)/13+1,tint)
          if ice then out[#out].color=EFX.iceTint(i*1.5)
          elseif not accent then out[#out].color=0 end
        end
        for i=-1,1,2 do T.diamond(k..'tip'..i,x,y+i*d/2,11,teal) end
      end
      local color=ice and 0xff174f7a or accent and 0xff74400b or ink
      local tx=x
      if k=='left' or k=='right' or k=='previous' or k=='forward' then
        T.arrow(k..'arrow',x,y,(k=='left' or k=='previous') and -1 or 1,d*.38,color)
      else
        if k=='cheer' then T.heart('cheerHeart',x-39,y,27) tx=x+19 end
        if k=='watch' then T.eye('eye',x-62,y,45) tx=x+29 end
        if k=='hard' and (page=='single' or page=='multi') then
          tx=x+28
          for i=1,2 do for j=-1,1,2 do
            rect(k..i..j,x-72+10*j,y+(i-1.5)*14,29,7,color,false,nil,j*45)
          end end
        end
        if k=='deathmatch' and page=='home' then
          local cool=q.aiUnlocked and purple or 0xff506470
          local ax,ay=x-90,y-14
          if q.aiUnlocked then
            rect('duelVoid',ax,ay,24,24,purple,false,nil,45)
            rect('duelStar',ax,ay,11,11,0xffd7adfa,false,nil,45)
          else
            rect('lockHandle',ax,ay-6,20,20,cool,true)
            rect('lockInner',ax,ay-6,11,11,paper,true)
            rect('lockPlate',ax,ay+5,25,17,cool)
            rect('keyhole',ax,ay+4,6,6,paper,true)
          end
          text(k..'Label',tx+16,y-15,b-65,label,font,cool)
          local tip=q.aiUnlocked and '深渊追击 · 不限时' or q.lockHint and '先去休闲模式落一块吧' or '休闲模式落下首块后解锁'
          text('duelHint',x,y+21,b-26,tip,23,cool)
        else text(k..'Label',tx,y,b-8,label,font or 31,color) end
      end
      if ice then EFX.iceKey(ice,k,x,y,b,d) end
      keycap(k,x,y+d/2+6)
      hit(k,x,y-(held and 3 or 0),b+8,d+8,hold)
      if k=='help' and (q.unread or 0)>0 then
        guide.badge(rect,k..'Unread',x+b/2-12,y-d*.37)
      end
    end
    local function paint(k,faces,x,y,scale,limit,first)
      for i=first or 1,math.min(#faces,limit or #faces) do
        local a=faces[i]
        rect(k..i,x+a[1]*scale,y+a[2]*scale,a[3]*scale,a[4]*scale,a[6],not a[7],nil,a[5])
      end
    end
    local function sprite(k,kind,x,y,scale)
      add{key=k,layer='card',sprite=kind,scale=scale*s/base,pos={place(x,y)}}
    end
    local cached=env.artRender and env.artRender.sheet
    if cached then
      T.emblem=function(k,x,y,r) sprite(k..'emblem','emblem',x,y,(r-4)/60) end
    end
    local portraits={}
    local function portrait(k,id,x,y,r,limit,side,group)
      local live=C.actors.portraits and not q.stillActors and side
      local tilt
      if live then
        x,y,r,tilt=trim.react(q,side,group,x,y,r)
      end
      -- Two players may own the same portrait. A native sheet has one parent,
      -- so draw an additional copy in place instead of moving the first one.
      local asset='avatar'..id
      if cached and k~='hero' and not portraits[asset] then
        portraits[asset]=true
        sprite(k..'Portrait',asset,x,y,r/60)
        if live then out[#out].idle,out[#out].tilt=id,tilt end
        if id<=4 then
          sprite(k..'Detail','detail'..id,x,y,r/60)
          if live then out[#out].idle,out[#out].tilt=id,tilt end
        end
        return
      end
      local face=assert(art.faces[id],'missing portrait '..tostring(id))
      rect(k..'outer',x,y,2*r+6,2*r+6,gold,true)
      rect(k..'inner',x,y,r*2,r*2,paper,true)
      paint(k..'p',face,x-r*1.09,y-r*1.09,r*2.18/960,k=='hero' and #face or math.min(limit or 82,82))
    end
    local function card(kind)
      if scenes[kind] then return scenes[kind] end
      local fg=out
      out=sheet(kind)
      if kind=='more' then
        T.cardFrame('more',800,460,948,620,paper,teal)
        T.panel('duel',800,394,850,256,20)
        if not cached then paint('challengePic',art.versus,377,269,418/3000) end
      elseif kind=='duelArt' then
        paint('versusphoto',art.versus,534,290.4,532/3000)
      elseif kind=='folio' then
        T.cardFrame('folio',800,450,1300,770,0xfffffcf5,C.teal)
        paint('profileArt',art.profile,205,183,416/2220)
      elseif kind=='emblem' then
        T.insignia(kind,800,450,132/960,art)
      else
        local id=tonumber(kind:match('%d+$'))
        out.unit=60*base
        -- The two sheets still lend 42 controls each to the home illustration.
        if kind:match('^detail') then
          paint(kind..'p',art.faces[id],800-65.4,450-65.4,130.8/960,82,41)
        else
          rect(kind..'outer',800,450,126,126,gold,true)
          rect(kind..'inner',800,450,124,124,paper,true)
          paint(kind..'p',art.faces[id],800-65.4,450-65.4,130.8/960,40)
        end
      end
      out=fg
      return scenes[kind]
    end
    -- Size the backing and its overlays together, in canvas units. Do this
    -- before fit() so a compact panel can never shrink the full-screen wash.
    local pad=h*C.backdropBleed
    local bgW,bgH=(w+2*pad)/base,(h+2*pad)/base
    local function veil(k,color,layer)
      rect(k,800,450,bgW,bgH,color,false,layer)
    end
    local function backdrop(k,faces,x,y,scale)
      local last
      for i,a in ipairs(faces) do
        if k~='vista' or i~=1 then
          local id=a[8]
          local key=id and id~=last and 'art_'..id or k..i
          local n=rect(key,x+a[1]*scale,y+a[2]*scale,a[3]*scale,a[4]*scale,a[6],(a[7] or 0)==0,nil,a[5])
          if a[7]==2 then n.image.s='triangle' elseif a[7]==3 then n.image.s='fourstar' end
          if air[id] then n.joint=id end
          last=id
        end
      end
    end
    local function voteScale(active)
      if not custom then return end
      s=active and base*.79 or base
      dy=(450-355)*(base-s)
    end
    local function landscape()
      if custom and (warm=='panorama' or not warm) then
        local panorama=scenes.panorama
        if not panorama or panorama.subject~=selected then
          panorama=sheet('panorama')
          panorama.subject=selected
          env.load('view_panorama').build(panorama,env,selected)
        end
        panorama.frame(page,q.arena)
        out.background=panorama
        if page=='vote' and not warm then out.poster=scenes.vote end
        return
      end
      local home=warm=='home' or not warm and (page=='home' or page=='wallpaper')
      local kind=warm or home and 'home' or page=='vote' and 'vote'
        or (page=='single' or page=='multi') and 'opening' or (cached and 'mist' or 'scene')
      if not scenes[kind] then
        local foreground=out
        out=sheet(kind)
        local B=trim.new(C,rect,pill)
        if kind=='scene' or (not cached and kind=='opening') then veil('wash',art.soft[1][6],'wash') end
        local width=math.max(bgW,bgH*16/9)
        if kind=='scene' or kind=='opening' then
          -- Keep the skyline and architecture in the shared scene so the
          -- landscape stays legible when the opening overlay is hidden.
          if kind=='scene' or not cached then
            backdrop('vista',art.soft,800-width/2,450-width*9/32,width/4000)
          end
          if kind=='opening' then
            backdrop('vistaDetail',art.vista,800-width/2,450-width*9/32,width/4000)
            veil('mist',0x0affffff)
          elseif not cached then veil('mist',C.sceneVeil) end
        elseif kind=='mist' then
          veil('mist',C.sceneVeil)
        end
        if home then
          backdrop('cover',art.cover,0,0,.2)
          if cached and C.actors.home then
            trim.cast(out,rect,base,art.cover)
            wallpaper(out,base)
            -- Reuse the already instantiated, mutually exclusive menu and
            -- portrait sheets for ink and reflected light over the base art.
            local homeLayer=out
            homeLayer.loans={}
            for _,detail in ipairs(art.loans or {}) do
              out={}
              backdrop('ink_'..detail.kind..'_',detail.paint,0,0,.2)
              homeLayer.loans[#homeLayer.loans+1]={kind=detail.kind,joint=detail.joint,nodes=out}
            end
            out=homeLayer
          end
        elseif kind=='vote' then
          voteScale(true)
          for i,k in ipairs{'coop','versus'} do
            local x=i==1 and 507 or 1093
            B.cardFrame(k..'art',x,355,540,414,paper,i==1 and teal or purple,true)
            if i==1 or not cached then paint(k..'photo',art[k],x-266,151,532/3000) end
          end
          voteScale(false)
          -- Ink from the design. Share a single ivory ground under the fitted strokes.
          pill('parchment',800,75,510,92,0xfffffbf2)
          paint('title2_',art.heading,398/.7,20/.7,1/7)
          for i=-1,1,2 do B.flourish('flourish'..i,800+295*i,77,i,1.08) end
        end
        out=foreground
      end
      if cached and not warm then out.underlay=scenes.scene end
      if (kind=='vote' or home) and not warm and scenes.opening then
        out.background,out.poster=scenes.opening,scenes[kind]
      else out.background=scenes[kind] end
    end
    local combat=(page=='arena' or page=='soloPlay') and q.arena and q.arena.combat
    local function gem(k,x,y,d,col,rich)
      local tone=((combat or q.demo or (page=='multi' or page=='single') or q.panel=='help' and q.panelIndex>3) and pastel or map)[col]
      if not tone then rect(k,x,y,d,d,col) return end
      -- Facets use the same sampled colors for falling, stored and locked pieces.
      rect(k,x,y,d,d,tone[3])
      rect(k..'top',x,y-d*.07,d*.97,d*.83,tone[6])
      rect(k..'facet',x,y-d*.29,d*.94,d*.35,tone[2])
      rect(k..'cut',x,y-d*.04,d*.72,d*.68,tone[4])
      rect(k..'f',x,y+d*.045,d*.69,d*.53,tone[1])
      rect(k..'foot',x,y+d*.275,d*.65,d*.10,tone[5])
      rect(k..'h',x,y-d*.424,d*.84,d*.056,white)
      if d>=21 then
        for a=-1,1,2 do
          rect(k..'bevel'..a,x+d*.39*a,y-d*.365,d*.23,d*.06,0xcbffffff,false,nil,a*45)
          rect(k..'low'..a,x+d*.405*a,y+d*.385,d*.207,d*.094,tone[3],false,nil,-a*45)
        end
      end
      if tone==C.stone or tone==C.abyss then
        rect(k..'seal',x,y,d*.455,d*.455,tone.seal,false,nil,45)
        T.star(k..'rune',x,y,d*.42,tone.rune)
        if not rich and d>=21 then T.star(k..'glint',x-d*.32,y-d*.335,d*.24,white) end
      end
      if rich then T.star(k..'glint',x-d*.305,y-d*.31,d*.3,white) end
    end
    local function shape(k,name,x,y,d,aura)
      local p=cfg.SHAPES[name]
      if not p then return end
      local mx,my=0,0
      for _,a in ipairs(p.cells) do mx=math.max(mx,a[2]) my=math.max(my,a[1]) end
      for i,a in ipairs(p.cells) do
        local u,v=x+(a[2]-(1+mx)/2)*d,y+(a[1]-(1+my)/2)*d
        gem(k..i,u,v,d-2,p.color,true)
        if combat then EV.icon(rect,k..'el'..(i==1 and '' or i),u,v,d*.88,EL.rune(aura,i,name)) end
      end
    end
    -- The two exhibition boards and all playable boards share these four cues.
    local function trail(k,x,y,d,steps,color)
      if steps<=0 then return end
      rect(k,x,y-.46*d*steps,.83*d,.95*d*steps,(color&0xffffff)|0x4f000000)
    end
    local function impact(k,x,y,d)
      rect(k,x,y,d+1,d+1,0x99ffffc0)
    end
    local function sweep(B,k,x,y,w,d,dir,t)
      local line=anchor(x,y,w)
      line[4]=k
      motion.lines[#motion.lines+1]=line
      rect(k,x,y,w-3,d*.89*(1-t)+3,0xfaffffbc)
      B.star(k..'twinkle',x+dir*(t-.5)*(w-25),y,d*1.35,white)
    end
    local function flight(B,k,x1,y1,x2,y2,t,color)
      for j=0,3 do
        local p=math.max(0,t-j*.055)
        local u=x1+(x2-x1)*p
        local v=y1+(y2-y1)*p-math.min(362,math.min(y1,y2)-155)*4*p*(1-p)
        rect(k..j,u,v,42-8*j,42-8*j,color,true)
        B.star(k..'shine'..j,u,v,36-7*j,white)
      end
    end
    local function title()
      if custom then paint('panTitle',art.cover,0,0,.2,260) end
      local demo=q.demo
      if demo then
        local controls=out
        out={}
        local B=trim.new(C,rect,pill)
        for side=1,2 do
          local game=demo[side]
          local k='demo'..side
          local x=side==1 and 596 or 1004
          local dir=side==1 and 1 or -1
          B.frame(k,x,504,343,651,C.board,side==1 and teal or purple)
          for i=1,9 do rect(k..'v'..i,x-171.5+i*34.3,504,1.8,651,C.grid) end
          for i=1,19 do rect(k..'h'..i,x,178.5+i*32.55,343,1.8,C.grid) end
          local function pos(c,r) return x+(c-5.5)*34.3,504+(r-10.5)*32.55 end
          for r,row in ipairs(game.flash or game.cells) do
            for c,col in ipairs(row) do
              if col~=0 then
                local u,v=pos(c,r)
                gem(k..'s'..c..'_'..r,u,v,32.5,col,false)
              end
            end
          end
          if demo.combat and not game.flash then
            EV.marks(rect,k,pos,32.55,game,demo.combat.boards[side],EL)
          end
          local p=game.piece or game.landed
          if p then
            for i,a in ipairs(p.cells) do
              local u,v=pos(p.x+a[2]-1,p.y+a[1]-1)
              if game.landed then
                impact(k..'land'..i,u,v,32)
              else
                if game.trail then trail(k..'trail'..i,u,v,32.55,game.trail,p.color) end
                gem(k..'active'..i,u,v,32,p.color,true)
                if demo.combat then
                  if demo.combat.boards[side].chill>0 then EV.ice(rect,k..'cold'..i,u,v,32) end
                  EV.icon(rect,k..'rune'..i,u,v,29,EL.rune(p.aura,i,p.name))
                end
              end
            end
          end
          if game.stage=='flash' then
            for i,r in ipairs(game.rows) do
              local _,y=pos(1,r)
              local progress=1-math.max(0,game.delay)/.24
              sweep(B,k..'clear'..i,x,y,343,32.55,dir,progress)
            end
          end
          if game.lost then rect(k..'lost',x,504,343,651,0x88ffffff) end
        end
        -- One legible reaction per side. These are the same events the AI produced,
        -- drawn outside the central menu with a bounded trail for each volley.
        if demo.combat then
          local shown,shots={},0
          local events=demo.combat.fx
          for i=#events,1,-1 do
            local e=events[i]
            local dir=e.board==1 and -1 or 1
            local u=math.min(1,e.age/e.dur)
            if e.kind=='reaction' and e.age<.9 and not shown[e.board] then
              shown[e.board]=true
              local k='demo'..e.board..'react'
              local x,y=800+dir*294,338-34*u
              local p=demo[e.board].piece
              if p and p.y<9 and dir*(p.x-5)<=0 then x=800+dir*275
              elseif p and p.y<9 then x=800+dir*114 end
              local a=math.min(1,(.90-e.age)*7)
              local alpha=math.floor(255*a)<<24
              local d=88+11*math.sin(u*3.14)
              rect(k..'halo',x,y,d+18,d+18,alpha|0xfff7d9,true)
              B.star(k..'star',x-42,y-32,28,alpha|0xffcb33)
              B.star(k..'glint',x+41,y+22,19,alpha|0x77deac)
              rect(k..'icon',x,y,d,d,alpha|0xffffff).image={s=e.icon,source='StaticReference'}
              pill(k..'plate',x,y+65,127,45,alpha|0xfffdf4)
              text(k..'name',x,y+65,119,e.label,30,alpha|0x12594e)
            elseif e.kind=='shot' and shots<4 then
              shots=shots+1
              local k='demoFlight'..shots
              local x1=800-dir*204+(e.fromCol-5.5)*34.3
              local x2=800+dir*204+(e.col-5.5)*34.3
              for j=2,0,-1 do
                local t=math.max(0,u-.05*j)
                local x=x1+(x2-x1)*t
                local y=638-(352+23*shots)*4*t*(1-t)
                local d=(j==0 and 49 or 25-j*5)
                rect(k..'glow'..j,x,y,d,d,0xcffff4bb,true)
                if j==0 then EV.icon(rect,k..'element',x,y,42,e.el) end
              end
            end
          end
        end
        controls.demo=out
        out=controls
      end
      if q.depart then pill('leaving',800,620,331,85,paper) text('departing',800,620,301,'正在退出',36) return end
      button('start',800,523,427,102,'休闲模式',true,45)
      button('deathmatch',800,654,427,102,'AI 对决',false,36)
      button('help',602,776,176,66,'玩法说明',false,27)
      button('roster',800,776,176,66,'角色技能',false,27)
      button('more',998,776,176,66,'更多',false,27)
      if q.count>=2 or m then button('online',1360,789,288,71,'多人游戏',false,30) end
    end
    local function more()
      out.poster=card('more')
      if cached then sprite('challengePic','duelArt',586,394.4,418/532) end
      for i=-1,1,2 do T.flourish('moreTip'..i,800+i*109,205,i,1) end
      text('moreTitle',800,204,240,'更多',46)
      button('music',495,204,202,54,pc and '音乐  ·  D' or '音乐',false,26)
      button('close',1213,198,52,52,'×',false,34)
      button('motion',576,753,334,58,q.stillActors and '角色动画　关' or '角色动画　开',false,26)
      button('wallpaper',1024,753,334,58,pc and '角色壁纸　·　4' or '角色壁纸',false,26)
      text('challenge',1013,299,345,'挑战 AI',33)
      button('goal',1013,355,302,44,'目标 · 比'..EL.GOALS[q.soloGoal or 1],false,24)
      T.arrow('goalTip',1121,355,1,17,gold)
      button('ai',1013,418,302,54,'限时 4 分钟',true,27)
      button('deathmatch',1013,482,302,49,q.aiUnlocked and '深渊死斗 · 不限时'
        or q.lockHint and '休闲落一块后解锁' or '深渊死斗 · 未解锁',false,24)
      for i,k in ipairs{'roster','help'} do
        local x=i==1 and 576 or 1024
        T.panel(k,x,642,400,134,19)
        if i==1 then T.skill('symbol',x-125,642,41,1,art) else T.book('book',x-132,642) end
        text(k..'Label',x+26,642,240,i==1 and '角色技能' or '玩法说明',29)
        T.arrow(k..'Tip',x+161,642,1,24,gold)
        hit(k,x,642,402,138)
        if k=='help' and (q.unread or 0)>0 then guide.badge(rect,'helpUnread',x+184,588) end
      end
    end
    local function vote()
      if cached then
        voteScale(true)
        sprite('versusPic','duelArt',1093,310.6,1)
        voteScale(false)
      end
      local n=math.min(8,#q.members)
      if q.loneVoter then button('leaveVote',130,75,172,64,'回主页',false,26)
      elseif q.waiting then button('exit',130,75,172,64,'退出',false,26) end
      if q.myRule and not q.waiting then
        local mine=q.myRule
        -- Keep the vote between the return button and the left title ornament.
        local x,width=q.loneVoter and 340 or 270,q.loneVoter and 206 or 340
        T.rim('myPick',x,80,width,54)
        text('myRule',x,80,width-12,'已投 '..(mine>5 and '死斗' or '限时')..' · 比'..EL.GOALS[(mine-1)%5+1],q.loneVoter and 21 or 25,ink)
      end
      T.rim('timer',1290,81,154,53)
      T.timer('timeIcon',1253,81,15)
      for i=-1,1,2 do T.diamond('timerCap'..i,1290+i*78,81,14,teal) end
      text('timerText',1310,81,107,q.waiting and '等人加入' or q.left>0 and (q.left..' 秒') or '投票中',q.waiting and 23 or 28)
      voteScale(true)
      for i=0,1 do
        local k=i==0 and 'coop' or 'versus'
        local x=i==0 and 507 or 1093
        local votes=m and (i==0 and m.votes.coop or m.votes.pvp) or 0
        T.panel(k..'band',x,514,532,82,31,sel==i and 0xffffedb5 or paper)
        rect(k..'line',x+74,514,2,40,gold)
        text(k..'label',x-71,514,276,i==0 and '合作打 AI' or '分队对抗',41,ink)
        text(k..'votes',x+148,514,124,votes..' 票',30,ink)
        for j=-1,1,2 do
          T.flourish(k..'tendril'..j,x+j*237,540,j,.56)
          if sel==i then rect(k..'lit'..j,x+269*j,352,6,370,0xffffc144) end
        end
        if sel==i then T.check(k..'chosen',x-216,512,42) end
        T.diamond(k..'tip',x,557,23,teal)
        hit(k,x,355,540,414)
      end
      voteScale(false)
      local winner=(q.goal or 1)+(q.deathmatch and 5 or 0)
      local votes=m and m.ruleCounts and m.ruleCounts[winner] or (q.myRule==winner and 1 or 0)
      local label=(q.deathmatch and '死斗' or '4 分钟')..' · 比'..EL.GOALS[q.goal or 1]
      button('rules',636,626,638,67,'玩法投票  ·  '..label,true,30)
      T.arrow('rulesTip',902,626,1,22,teal)
      if votes>0 then
        text('rulesCount',394,626,114,votes..' 票',22,ink)
      end
      button('roster',164,626,214,65,'角色与壁纸',false,26)
      button('watch',1139,626,274,67,'仅观战',sel==2,31)
      for i=1,n do
        local v=q.members[i]
        local start=math.max(108,cx+101)
        local gap=math.min(188,(1492-start)/math.max(1,n-1))
        local x=math.max(800-(n-1)*gap/2,start)+(i-1)*gap
        local k='member'..v.id
        rect(k..'ring',x,754,137,137,white,true)
        if v.id==me then rect(k..'me',x,754,134,134,teal,true) end
        portrait(k,q.faces[v.id] or 8,x,754,60)
        if v.activity==3 then
          rect(k..'badge',x+47,795,43,43,paper,true)
          T.eye(k..'spectator',x+47,795,31)
        elseif v.activity>=2 then T.check(k..'ready',x+47,795,44) end
        if custom then pill(k..'nameplate',x,854,math.min(178,gap-2),45,paper) end
        text(k..'name',x,854,math.min(168,gap-2),q.name(v.id),29)
      end
    end
    local function rules()
      T.frame('ballot',800,442,1060,792,paper,teal,true)
      for i=-1,1,2 do T.flourish('votePetal'..i,800+i*158,116,i,.92) end
      text('chooseRules',800,111,280,'玩法投票',47,teal)
      button('dismiss',1247,114,57,57,'×',false,36)
      local winner=(q.goal or 1)+(q.deathmatch and 5 or 0)
      for side=0,1 do
        local x=548+504*side
        local c=side==0 and teal or purple
        local tag=side==0 and 'timed' or 'endless'
        text(tag..'Title',x,205,408,side==0 and '限时 4 分钟' or '深渊死斗',37,c)
        text(tag..'Rule',x,252,466,side==0 and '生命耗尽先输，时间到比目标' or '追击更密，一方倒下时比目标',25,ink)
        for goal,name in ipairs(EL.GOALS) do
          local i=side*5+goal
          local k='rule'..i
          local y=329+81*(goal-1)
          local mine=q.myRule==i
          local focus=pc and (q.hover==k or not q.hover and q.panelIndex==i)
          local count=m and m.ruleCounts and m.ruleCounts[i] or (mine and 1 or 0)
          T.panel(k..'row',x,y,438,67,17,mine and 0xffffe5a1 or focus and 0xfffff2cc or side==0 and 0xffe2f4ed or 0xfff0edfa)
          if mine then T.check(k..'mine',x-172,y,34)
          elseif i==winner then T.diamond(k..'win',x-172,y,19,gold) end
          text(k..'name',x-74,y,159,'比'..name,29,c)
          if i==winner then text(k..'top',x+56,y,105,count>0 and '领先' or '默认',22,teal) end
          text(k..'count',x+151,y,94,count..' 票',26,ink)
          hit(k,x,y,438,67)
        end
      end
      text('voteChoice',800,732,868,'选一个玩法投票，可改选。票数相同优先左列，再按从上到下。',23,ink)
      text('voteClock',800,782,760,(q.left or 0)>0 and '投票剩余 '..q.left..' 秒  ·  全员选好可提前开局' or '等待队友加入',24,teal)
    end
    local function pair(mate,role,x,y,large)
      if not mate or mate==0 then return end
      local z=large and 1 or .54
      T.rim('pair',x,y,585*z,large and 67 or 64)
      for i=-1,1,2 do
        if large then T.flourish('pairEnd'..i,x+280*i,y,i,.84) end
        local u=x+8*i*z
        pill('chain'..i,u,y,25*z,16*z,gold)
        pill('hole'..i,u,y,18*z,9*z,paper)
      end
      rect('link',x,y,16*z,4*z,gold)
      local function hand(k,u,rot)
        if rot then T.turn(k,u,y,32*z+3,purple)
        else T.arrow(k,u,y,1,37*z+2,teal,true) end
      end
      local r=large and 43 or 27
      local side=not large and q.arena and q.arena.myBoard
      portrait('self',q.faces[me] or 1,x-211*z,y,r,325,side,side and q.arena.myGroup)
      text('mine',x-125*z,y,65*z,'我',large and 29 or 20)
      hand('selfRole',x-62*z,role=='rotate')
      portrait('mate',q.faces[mate] or 2,x+75*z,y,r,325,side,side and q.arena.myGroup)
      local nick=q.name(mate)
      text('other',x+166*z,y,97*z,nick,math.min(large and 29 or 20,math.floor(96*z/math.max(1,(select(2,nick:gsub('[^\128-\191]','')))))))
      hand('mateRole',x+242*z,role~='rotate')
    end
    local function amount(v)
      if not v then return '—' end
      local digits=tostring(math.floor(v)):reverse():gsub('(%d%d%d)','%1,')
      return (digits:reverse():gsub('^,',''))
    end
    local function board(k,cx,top,pitch,rows,cols,cells,edge,rich)
      local width,height=pitch*cols,pitch*rows
      T.frame(k,cx,top+height/2,width,height,C.board,edge,rich)
      local x0=cx-width/2
      for x=1,cols-1 do rect(k..'v'..x,x0+x*pitch,top+height/2,1.55,height,C.grid) end
      for y=1,rows-1 do rect(k..'h'..y,cx,top+y*pitch,width,1.55,C.grid) end
      local function pos(x,y) return x0+(x-.5)*pitch,top+(y-.5)*pitch end
      for y,row in ipairs(cells) do
        for x,col in ipairs(row) do
          if col and col~=0 then
            local u,v=pos(x,y)
            gem(k..'c'..x..'_'..y,u,v,pitch-2,col,rich)
          end
        end
      end
      return pos
    end
    local function opening()
      local p=q.piece
      local pos=board('first',800,119,61,12,10,p.grid,teal,true)
      pair(p.mate,p.role,800,55,true)
      if not p.mate or p.mate==0 then
        T.rim('practiceTitle',800,60,273,62)
        for i=-1,1,2 do T.diamond('goal'..i,800+i*103,60,17,teal) end
        text('practiceTitleText',800,60,181,page=='single' and '新手练习' or '赛前练习',34,teal)
      end
      if p.cleared then
        local age=p.age-p.cleared
        if age<.36 then
          for j=1,4 do
            local x,y=pos(6,8+j)
            if age<.12 then
              trail('firstTrail'..j,x,y,61,5*(1-age/.12),C.colors[1])
              impact('firstImpact'..j,x,y,60)
            else sweep(T,'firstSweep'..j,800,y,610,61,1,(age-.12)/.24) end
          end
        end
        if p.reaction then
          rect('firstMelt',800,280,128,128,white).image={s=p.reaction.icon,source='StaticReference'}
          text('firstReaction',800,375,366,'冰碰到火，触发'..p.reaction.label,31,0xffbc4e18)
        end
        T.rim('clear',800,456,334,104)
        for i=-1,1,2 do T.star('win'..i,800+i*124,456,45,gold) end
        text('four',800,456,310,p.combo and '默契四消！' or '四消！',p.combo and 40 or 59)
        return
      end
      if p.paired then
        -- A lit crest follows the hand that can finish the next move.
        local mine=(p.role=='rotate')~=p.vertical
        local x=mine and 589 or 875
        T.star('passTurn',x+36,83,29,0xffffbc27)
        if p.vertical then T.check('turnDone',p.role=='rotate' and 552 or 838,80,30) end
        if p.x==6 then T.check('alignDone',p.role=='action' and 552 or 838,80,30) end
      end
      local duel=page=='multi' or q.mode=='ai-battle' or q.mode=='deathmatch'
      local goal=page=='multi' and m and m.goal or q.soloGoal or 1
      local death=page=='multi' and m and m.matchSeconds==0 or page=='single' and q.mode=='deathmatch'
      local label=duel and ((death and '死斗' or '4 分钟')..' · 比'..EL.GOALS[goal]) or '休闲 · 试试四消'
      local hand=p.paired and (p.role=='rotate' and '你来旋转，队友负责移动' or '你来移动和直落，队友旋转')
        or page=='multi' and m and m.mode==0 and '各控一块，一起填满横行' or '转竖长条，填满四行即过关'
      local tip
      if not p.vertical then tip=p.can('rot') and '先把长条转竖' or '等队友把长条转竖'
      elseif not p.can('hard') then tip='转好了，等队友直落'
      elseif p.x<6 then tip='向右移，对准金色空格'
      elseif p.x>6 then tip='向左移，对准金色空格'
      else tip='对准了，按直落' end
      T.panel('intro',242,308,411,220,30)
      text('practiceGoal',242,247,383,label,33,teal)
      text('practiceHands',242,302,386,hand,26,ink)
      rect('introLine',242,332,328,2,gold)
      text('practiceTip',242,372,380,tip,28,0xff936115)
      if p.combat then guide.opening(C,T,rect,text) end
      if page=='single' then button('exit',137,65,173,64,'回主页',false,28) end
      if not p.paired then button('skip',1349,461,203,58,'跳过练习',false,26) end
      local y=p.landing()
      local hint=p.hint()
      local u,b=pos(6,9)
      local mid=b+91.5
      rect('gap',u,mid,57,242,0x4fffcc37)
      for i=-1,1,2 do
        for j=1,14 do rect('side'..i..'_'..j,u+29*i,mid+(j-7.5)*17,3,11,0xffffbc27) end
        for j=-1,1 do rect('end'..i..'_'..j,u+j*18,mid+120*i,12,3,0xffffbc27) end
      end
      T.star('guideLight',u,mid,49,white)
      T.star('guideStar',u,mid,37,0xffffbf22)
      if p.combat then EV.marks(rect,'lesson',pos,61,{cells=p.grid},p.combat.boards[1],EL) end
      for i,a in ipairs(p.cells()) do
        local col=p.left()+a[2]-1
        local x,v=pos(col,a[1]+2)
        local _,gy=pos(col,y+a[1]-1)
        local yy=p.miss and p.age<p.miss and gy or v
        gem('moving'..i,x,yy,59,p.color or C.colors[1],true)
        if p.combat and i==1 then EV.icon(rect,'firstIce',x,yy,52,3) end
      end
      if p.can('left') then
        -- Pre-create under both arrows. Late creation would hide their ink.
        button('left',150,627,121,121,'',hint=='left',nil,true)
        button('right',313,627,121,121,'',hint=='right',nil,true)
        button('hard',1325,752,305,96,'直落',hint=='hard',40)
      end
      if p.can('rot') then button('rot',1325,p.can('hard') and 586 or 752,305,96,'旋转',hint=='rot',40) end
    end
    local function arena(a)
      local spec=a.spectator
      local own=spec and 1 or a.myBoard
      local solo=a.single and not a.boards[2]
      local team=not a.single and m and m.me or {}
      local fields={}
      local vfx={a=a,fields=fields,headers={},own=own,rect=rect,text=text,T=T,now=o.now,s=s,pill=pill,C=C,el=EL,viewportW=w/s,viewportH=h/s}
      local cold=not spec and combat and (combat.boards[own].chill or 0)>0
      if not spec and combat then EFX.polar(vfx) end
      -- The roster is authoritative even while GROUP packets arrive out of order.
      local sides={{},{}}
      if spec then
        for i,group in ipairs(m.groups or {}) do
          local list=sides[group.team]
          list[#list+1]={id=i,ids=group.players,roles=group.roles,letter=string.char(65+#list)}
        end
        for _,group in ipairs(a.groups) do
          local slot=not group.isAI and sides[group.board][group.slot or 1]
          if slot then slot.live=group end
        end
      end
      local function flourish(k,u,v,w,h)
        local t=(o.now or 0)*3
        for sign=-1,1,2 do
          local x,y=u+sign*(w/2+6),v+sign*(h/2-9+6*math.sin(t))
          T.leaf(k..'bud'..sign,x,y,26,sign*32)
          T.star(k..'flash'..sign,x-sign*21,y+sign*14,15+4*math.sin(t),0xffffd93b)
          rect(k..'glow'..sign,x,v,12,h,0x50c0ff30,true)
        end
      end
      local function watching(k,g,d,x0,x1,y0,y1,tags,top)
        local side=sides[g.board]
        local slot=not g.isAI and side[g.slot or 1]
        if not slot then return end
        local u,v=(x0+x1)/2,(y0+y1)/2
        local w,h=x1-x0+d,y1-y0+d
        if (g.skillLeft or 0)>0 then flourish(k,u,v,w,h) end
        if #side>1 then
          local cy=y0-d/2-26
          for _,tag in ipairs(tags) do
            if math.abs(u-tag[1])<54 and math.abs(cy-tag[2])<39 then cy=tag[2]-42 end
          end
          cy=math.max(top-43,cy)
          tags[#tags+1]={u,cy}
          local c=g.board==1 and teal or purple
          T.round(k..'selected',u,cy,49,39,10,q.focus==slot.id and 0xffffc53e or 0)
          T.round(k..'pin',u,cy,40,31,7,c)
          rect(k..'pointer',u,cy+15,15,15,c,false,nil,45)
          text(k..'letter',u,cy,36,slot.letter,22,white)
        end
        hit('follow'..slot.id,u,v,math.max(w,64),math.max(h,60))
      end
      local function supporters(b)
        local side=sides[b]
        local lit=false
        for _,slot in ipairs(side) do
          if slot.live and (slot.live.skillLeft or 0)>0 then lit=true break end
        end
        if lit then
          local f=fields[b]
          local t=o.now or 0
          for sign=-1,1,2 do
            local k='canopy'..b..'_'..sign
            local x=f.x+sign*(f.w*.5+13)
            rect(k..'halo',x,f.y+10*f.d,14,20*f.d,0x53b5ff30)
            rect(k..'line',x,f.y+10*f.d,3,20*f.d,0xfffff68a)
            for j=1,4 do
              local y=f.y+((j-.5-t*.42)%4)*5*f.d
              T.leaf(k..'leaf'..j,x,y,22,sign*32)
              T.star(k..'star'..j,x+10*sign,y+28,19,0xffffd846)
            end
            T.star(k..'burst',x,f.y,37,0xffffff85)
          end
        end
        local n=#side
        if n==0 then return end
        local x,c=b==1 and 115 or 1485,b==1 and teal or purple
        local stride=math.min(292,702/n)
        for j,slot in ipairs(side) do
          local y=471+(j-(n+1)/2)*stride
          local k='fan'..slot.id
          local pair=#slot.ids>1
          local h=pair and math.min(175,stride-88) or 90
          local focus=q.focus==slot.id
          local live=slot.live or {}
          local active=math.ceil(live.skillLeft or 0)
          local cd=math.ceil(live.cd or 0)
          local role=pair and not live.fullControl and active<=0
          -- Native creation order is fixed. Reserve both backplates before
          -- the portrait/text and only change their tint on focus or cast.
          local edge=active>0 and 0xffaeeb37 or focus and 0xffffbd36 or 0
          T.round(k..'edge',x,y,202,h+7,30,edge)
          T.panel(k,x,y,196,h,25)
          if n>1 then
            T.round(k..'tab',x-61,y-h/2,38,31,7,c)
            text(k..'letter',x-61,y-h/2,36,slot.letter,22,white)
          end
          for i,id in ipairs(slot.ids) do
            local py=y+(i-(#slot.ids+1)*.5)*h*.44
            local r=math.min(32,h*(pair and .19 or .34))
            portrait('viewer'..id,q.faces[id] or 8,x-55,py,r,332,b,live)
            text('pname'..id,x+(role and 16 or 32),py,role and 76 or 105,q.name(id),22)
            if role then
              if slot.roles[id]=='rotate' then T.turn(k..'role'..i,x+73,py,23,c)
              else T.arrow(k..'role'..i,x+73,py,1,25,c,true) end
            end
          end
          if active>0 then flourish(k,x,y,194,h) end
          local base=y+h/2
          if active>0 or (focus and cd>0) then
            pill(k..'trim',x,base,127,33,0xffffdc67)
            pill(k..'status',x,base,122,29,active>0 and 0xff365a07 or 0xff294c44)
            text(k..'time',x,base,116,(active>0 and '生效 '..active or '冷却 '..cd)..'s',19,white)
          elseif focus then
            local fraction=math.min(1,math.max(0,(live.charge or 0)/(live.chargeMax or 40)))
            pill(k..'base',x,base,124,10,0xff205749)
            if fraction>0 then pill(k..'level',x-57*(1-fraction),base,10+114*fraction,8,0xffbff53d) end
          end
          hit('focus'..slot.id,x,y,197,h)
          if focus then
            local wait=q.cheerWait or 0
            local at=base+(n==4 and 42 or 51)
            button('cheer',x,at,155,50,wait>0 and wait..'s' or '加油',false,24)
          end
        end
      end
      local function field(b,cx,top,d)
        local tags={}
        local bd=a.boards[b]
        local color=b==own and teal or purple
        local pos=board('b'..b,cx,top,d,20,bd.cols,bd.cells,color,false)
        fields[b]={pos=pos,x=cx,y=top,d=d,w=d*bd.cols}
        local health=combat and combat.boards[b]
        local icy=health and (health.chill or 0)>0
        if health then
          EV.marks(rect,'b'..b,pos,d,bd,health,EL)
          if not spec and not icy and b==own and a.myGroup and not a.myGroup.piece then
            EV.plan(rect,'b'..b,pos,d,bd,health,a.myGroup.nextName,EL,a.myGroup.nextAura)
          end
        end
        for _,g in ipairs(a.groups) do
          if g.board==b and g.piece and g.piece.cells then
            local mine=g==a.myGroup and not spec
            local k='g'..g.id..'_'
            local aura=g.piece.aura
            if mine and g.ghost and not q.hideGhost then
              for i,c in ipairs(g.ghost.cells or {}) do
                local r=c.row or c[2]
                if r>=1 and r<=20 then
                  local x,y=pos(c.col or c[1],r)
                  if not origin then origin=rect(k..'shiftGhost',x,y,1,1,0) end
                  T.projection(k..'ghost'..i,x,y,d-1)
                  local el=health and EL.rune(aura,i,g.piece.name)
                  if el then
                    local aim=k..'aim'..(i==1 and '' or i)
                    EV.icon(rect,aim,x,y,d*.82,el,168)
                    if el<=7 then
                      local mark,kind=EV.target(rect,aim,pos,d,health,c.col or c[1],r,el,EL)
                      if mark and (mark.quick or mark.state=='core') and kind.variant>0 and not vfx.target then
                        vfx.target,vfx.follow=mark,kind
                      end
                    end
                  end
                end
              end
            end
            -- 本体下落时投影不一定移动，分别锚定在各自第一个可见格子上。
            origin=nil
            local x0,x1,y0,y1=1e4,-1,1e4,-1
            for i,c in ipairs(g.piece.cells) do
              local r=c.row or c[2]
              if r>=1 and r<=20 then
                local x,y=pos(c.col or c[1],r)
                x0,x1,y0,y1=math.min(x0,x),math.max(x1,x),math.min(y0,y),math.max(y1,y)
                if not origin then origin=rect(k..'shiftPiece',x,y,1,1,0) end
                if mine or icy then rect(k..'rim'..i,x,y,d+1,d+1,icy and 0xff25c8ee or 0xffffcb56) end
                local color=i>=5 and cfg.COL_GRAY or a.colorOf(g.piece.color or g.piece.name)
                gem(k..'piece'..i,x,y,d-2,color or teal,true)
                if icy then EV.ice(rect,k..i,x,y,d-1) end
                local el=health and EL.rune(aura,i,g.piece.name)
                if el then EV.icon(rect,k..'el'..(i==1 and '' or i),x,y,d*.88,el) end
              end
            end
            origin=nil
            if spec and x1>=0 then watching(k,g,d,x0,x1,y0,y1,tags,top) end
            if mine and not a.single and x1>=0 then
              local u,v=(x0+x1)/2,y0-d/2-23
              T.marker(u,v)
              text('myPiece',u,v,55,'我',23,white,'toast')
            end
          end
        end
      end
      local coop=a.mode==0
      local g=a.myGroup or {}
      local actions={}
      for _,k in ipairs(a.padActions or {}) do actions[k]=true end
      local all=actions.rot and actions.left
      local split=not solo and all
      local cx,top,d=800,79,38
      if not solo and not spec then
        cx=split and 607 or (coop and 715 or 626)
        top=145
        local cols=a.boards[own].cols
        d=math.min(35,(split and 510 or 527)/cols)
        -- Reserve the entire left control column even for 16-column takeover.
        if split then cx=math.max(cx,391+d*cols/2) end
      end
      if spec then
        field(1,473,154,math.min(34.5,492/a.boards[1].cols))
        field(2,1127,154,math.min(34.5,492/a.boards[2].cols))
      else
        field(own,cx,top,d)
        if not solo then
          local ox=split and 1083 or (coop and 1221 or 1117)
          field(3-own,ox,split and 192 or 161,
            math.min(split and 21 or coop and 22 or 26,(split and 296 or 375)/a.boards[3-own].cols))
        end
      end
      for _,e in ipairs(a.effects or {}) do
        local f=fields[e.board]
        if f then
          local d,key=f.d,e.key
          local t=math.max(0,math.min(1,e.t/e.dur))
          if e.kind=='impact' or e.kind=='collide' then
            for j,v in ipairs(e.cells) do
              if v.row>=1 and v.row<=20 then
                local x,y=f.pos(v.col,v.row)
                local shape=cfg.SHAPES[e.name]
                local row=a.boards[e.board].cells[v.row]
                local color=shape and shape.color or row and row[v.col]
                if not color or color==0 then color=teal end
                if e.drop then
                  trail('trail'..key..j,x,y,d,math.min(v.row-1,5,e.drop)*(1-t),color)
                end
                if e.t>=0 then impact('impact'..key..j,x,y,d) end
              end
            end
          elseif e.t>=0 and e.kind=='clear' then
            for j,r in ipairs(e.rows) do
              local _,y=f.pos(1,r)
              sweep(T,'sweep'..key..j,f.x,y,f.w,d,e.board==1 and 1 or -1,t)
            end
          elseif e.t>=0 and e.kind=='flight' then
            local src=fields[3-e.board]
            if src then
              flight(T,'flight'..key,src.x,src.y+src.d*15,f.x,f.y+d*15,t,
                e.board==2 and 0xff61d876 or 0xffad76ef)
            end
          elseif e.t>=0 and e.kind=='receive' then
            local size=math.min(20,e.n or 1)*d
            rect('receive'..key,f.x,f.y+d*20-size/2,f.w,size,(math.floor(160*(1-t))<<24)|0xffeda6)
          end
        end
      end
      local activeGoal=combat and not solo and EL.goal(combat.goal)
      local tally=activeGoal and EL.stats(combat)
      local function score(k,x,tag,b)
        local col=b==own and ink or purple
        local value=tally and EL.format(activeGoal,tally[b][activeGoal]) or amount(a.teams[b].score or 0)
        if combat and combat.boards[b] then
          local hx,hy=solo and 155 or x,solo and 157 or 64
          vfx.headers[b]={x=hx,y=hy}
          EV.hp(vfx,k,hx,hy,tag,value,combat.boards[b],col,activeGoal,q.hpBars and q.hpBars[b])
        elseif solo then
          T.panel(k,207,176,249,128,20)
          text(k..'tag',207,142,210,tag,23)
          text(k..'score',207,199,240,value,math.min(54,385/#value))
        else
          T.panel(k,x,65,264,54,16)
          text(k..'tag',x-79,65,87,tag,26,col)
          text(k..'score',x+50,65,152,value,math.min(30,239/#value),col)
        end
      end
      score('us',spec and 457 or 264,solo and '得分' or spec and '青队' or '我方',own)
      -- A paired player's two faces already live in the role strip.
      if page=='arena' and not spec then
        if team.mate and team.mate~=0 then
          button('roster',65,65,104,58,'角色',false,24)
        else
          T.rim('roleEntry',65,64,112,62)
          portrait('pilot',q.faces[me] or 1,38,64,24,82,own,a.myGroup)
          text('roleLabel',90,64,52,'角色',21,teal)
          hit('roster',65,64,112,62)
        end
      elseif not spec and (not team.mate or team.mate==0) then
        local id=q.faces and q.faces[me] or 1
        portrait('pilot',id,solo and 67 or 65,64,39,82,own,a.myGroup)
      end
      if not solo then score('them',spec and 1140 or 1295,coop and 'AI' or spec and '紫队' or '对方',3-own) end
      if q.unlockUntil and solo then
        T.rim('newMode',207,266,265,50)
        T.diamond('unlockGem',107,266,20,purple)
        text('duelOpen',219,266,216,'已解锁 AI 对决',24,purple)
      end
      if not a.single or (a.clock and not solo) then
        local t=math.max(0,math.ceil(a.clock and a.clock.left or 0))
        local goal=activeGoal
        T.rim('clock',800,65,goal and 273 or 183,60)
        if goal then
          text('currentGoal',740,65,117,'比'..EL.GOALS[activeGoal],27,teal)
          rect('goalBar',801,65,2,29,gold)
        end
        text('remaining',goal and 860 or 800,65,goal and 108 or 164,combat and combat.deathmatch and '死斗' or string.format('%d:%02d',t//60,t%60),32)
      end
      if spec then
        T.rim('view',149,65,187,58)
        T.eye('watchIcon',102,65,34)
        text('watching',175,65,127,'观战中',25)
        button('exit',1440,65,212,61,'退出观战',false,25)
        button('roster',800,270,160,58,'角色与壁纸',false,23)
        supporters(1)
        supporters(2)
        text('vs',800,438,131,'VS',61,0xffb77914)
        button('next',800,773,151,58,q.next and '已预约' or '下局加入',q.next,23)
        if combat then EFX.draw(vfx) end
        return
      end
      button('back',1515,65,110,62,a.single and '暂停' or q.confirmLeave and '取消' or '退局',false,27)
      local left=split and 207 or (coop and 241 or 191)
      local fan=not a.single and q.encourage
      if not (fan and split) then pair(team.mate,team.role,left,split and 145 or 247) end
      if fan then
        local x,y=195,145
        local pop=math.max(0,1-(C.cheer.life-fan.left)*2.5)
        T.rim('cheerNote',x,y,311,62)
        T.heart('receivedHeart',x-118,y,38+10*pop)
        T.star('receivedSpark',x-146,y+10,18+6*pop,0xffffcc42)
        T.star('receivedFlash',x+130,y-25,24+9*pop,0xffffd63a)
        text('encouragement',x+19,y,242,fan.label,26,ink,'toast')
      end
      -- Keep all three pieces together over the left portrait, on the
      -- player's side of the board, including both touch targets.
      local strip=custom and split and (selected=='ganyu' or selected=='nahida')
      local stripY=(fan or team.mate and team.mate~=0) and 241 or 193
      local function preview(k,x,y,label,name,aura)
        T.panel(k,x,y,strip and 114 or split and 206 or 153,112,17)
        local pending=k=='preview' and combat and name and not g.piece
        local icy=pending and (combat.boards[own].chill or 0)>0
        if pending then
          local color=icy and 0xff47cbe6 or 0xffffbb35
          for i=-1,1,2 do T.diamond(k..'cue'..i,x+(strip and 42 or 54)*i,y-33,11,color) end
          rect(k..'shine',x,y+51,strip and 97 or 108,4,color,true)
        end
        text(k..'tag',x,y-33,strip and 112 or 149,icy and '冻结中' or label,21,icy and 0xff086a98 or ink)
        shape(k..'tet',name,x,y+16,strip and 20 or 24,aura)
      end
      -- Full control gets two previews ABOVE the two rows of input. A pair's
      -- role strip and one-row controls can use the taller gap between them.
      local crowded=cx>48 and cy<866
      local compact=crowded and split
      -- 只覆盖当前分工的摆块操作。技能、退出、聊天不受冻结限制。
      ice=cold and vfx or nil
      if actions.hold then
        local x,y=solo and 455 or left,solo and 168 or compact and 232 or split and 260 or crowded and 345 or 392
        if strip then x,y=146,stripY end
        local width=strip and 114 or 141
        for i=1,2 do
          local k=i==1 and 'save' or 'save2'
          local xx=x+(i==1 and -1 or 1)*(strip and 61 or 75)
          local tag=i==1 and '存取一' or '存取二'
          local name=g[i==1 and 'holdName' or 'hold2Name']
          local dirt=g[i==1 and 'holdPollution' or 'hold2Pollution'] or 0
          local selectable=g.canHold~=false and (i==1 or g.hold2Name)
          T.panel(k,xx,y,width,109,16,ice and selectable and 0xffd6f5ff or nil)
          text(k..'tag',xx,y-32,width-11,tag,21,selectable and teal or 0xff829693)
          if name then
            shape(k..'tet',name,xx,y+13,strip and 20 or 23,g[i==1 and 'holdAura' or 'hold2Aura'])
            for j=1,dirt do gem(k..'pollute'..j,xx+(strip and 45 or 52),y-12+(j-1)*20,17,cfg.COL_GRAY,true) end
          else text(k..'empty',xx,y+14,strip and 112 or 118,'—',26,0xffa6b9b6) end
          if selectable then
            local slot=i==1 and 'slot1' or 'slot2'
            if ice then EFX.iceKey(ice,slot,xx,y,width,109,true) end
            hit(slot,xx,y,width-2,106)
          end
        end
      end
      preview('preview',strip and 329 or solo and 1145 or left,strip and stripY or solo and 168 or compact and 361 or split and 401 or actions.hold and (crowded and 476 or 531) or 392,'下一块',g.nextName,g.nextAura)
      local row=pc and 751 or 765
      local upper=split and 553 or pc and 576 or 610
      local leftY=crowded and (pc and 635 or 657) or row
      local saveY=crowded and (all and (pc and 491 or 504) or leftY) or (all and upper or row)
      if strip and compact then saveY=519 end
      local pad=C.touch
      local size=o.mobile and pad.side or 118
      if actions.left then button('left',o.mobile and pad.left or 118,leftY,size,size,'',false,nil,true) end
      if actions.right then button('right',o.mobile and pad.right or 275,leftY,size,size,'',false,nil,true) end
      if actions.hold then
        local x=split and left or 194
        button('hold',x-71,saveY,132,82,g.hold2Name and '换一' or '存入',false,27)
        if g.hold2Name then button('hold2',x+71,saveY,132,82,'换二',false,27)
        else
          T.panel('hold2wait',x+71,saveY,124,67,25,0xffe6ede8)
          text('holdWait',x+71,saveY,121,'存满可换',21,0xff607977)
        end
      end
      if actions.rot then button('rot',split and 1366 or 1401,all and upper-(o.mobile and not split and pad.rotLift or 0) or row,218,92,'旋转') end
      if actions.soft then button('soft',1251,row,157,96,'加速',false,30,true) end
      if actions.hard then button('hard',o.mobile and pad.hard or 1452,row,157,96,'直落') end
      ice=nil
      local sx=split and 1366 or 1496
      local sy=split and 311 or all and (pc and 383 or 440) or 563
      if custom and split and not strip then sx,sy=1324,378 end
      local passive=not actions.skill and not a.single and team.mate and team.mate~=0
      if actions.skill or passive then
        local value=(g.charge or 0)/math.max(1,g.chargeMax or 40)
        local visible=q.energy and q.energy.shown/q.energy.max or value
        local r=passive and 46 or split and 74 or 61
        if passive then sx,sy=left,actions.hold and (crowded and 556 or 648) or 524 end
        vfx.skill={x=sx,y=sy,r=r}
        local duration,cd=g.skillLeft or 0,g.cd or 0
        if value>=1 and cd<=0 and duration<=0 and not q.bloom then
          motion.ready=anchor(sx,sy,2*r)
          if visible>=1 then bloom.ready(rect,T,sx,sy,r,o.now or 0) end
        end
        if not passive then halo('skill',sx,sy,2*r,2*r,q.pressed=='skill') end
        T.skill('activeSkill',sx,sy,r,visible,art)
        if duration>0 then
          T.arc('activeArc',sx,sy,r+6,duration/math.max(duration,g.skillDuration or 0),0xffffd557)
          for i=-1,1,2 do T.leaf('activeBud'..i,sx+i*r*.79,sy+i*r*.68,r*.52,i*38) end
          local yy=sy+r*.65
          pill('activeTrim',sx,yy,1.38*r,32,0xffffdc72)
          pill('activeFace',sx,yy,1.38*r-4,28,0xff235907)
          text('activeTimer',sx,yy,r*1.36,'生效 '..math.ceil(duration)..'s',math.min(20,r*.3),white,'toast')
        elseif cd>0 then
          rect('skillDim',sx,sy,2*r-7,2*r-7,0x9e093a39,true)
          T.arc('coolArc',sx,sy,r+4,cd/(g.cdMax or 18),white)
          text('coolTimer',sx,sy,1.9*r,math.ceil(cd)..'s',r*.61,white,'toast')
        end
        if not passive then
          keycap('skill',sx,sy+r+29)
          hit('skill',sx,sy,2*r+12,2*r+12)
        end
        bloom.collect(q.energy,rect,text,T,fields[own],sx,sy,r,not solo and fields[3-own])
      end
      if q.bloom then
        bloom.draw(q.bloom,{rect=rect,text=text,pill=pill,T=T,portrait=portrait},
          {x=cx,top=top,width=d*a.boards[own].cols,height=20*d,sx=sx,sy=sy,
            button=actions.skill,solo=solo,split=split,chatX=800-w/(2*base)+C.chat.w,chatY=cy})
      end
      if combat then
        EFX.draw(vfx)
        if q.reactionHint then
          pill('lesson',800,871,756,46,paper)
          text('lessonText',800,871,713,q.reactionHint,22,ink,'toast')
          if a.single then
            T.arrow('lessonTip',1152,871,1,17,teal)
            hit('lesson',800,871,756,54)
          end
        elseif not q.bloom then
          EV.nextStep(vfx,vfx.target,vfx.follow)
        end
      end
      if not a.single and q.confirmLeave then
        button('quit',1477,160,187,64,'确认退局',true,25)
      end
    end
    local function pause()
      T.cardFrame('pauseCard',800,450,780,600,paper,teal)
      for i=-1,1,2 do T.flourish('pauseLeaf'..i,800+i*159,230,i,1) end
      text('pauseTitle',800,230,218,'已暂停',49,teal)
      text('pauseHint',800,300,702,'回主页会放弃本局。结束关卡请点右上角的结算。',28)
      button('resume',800,406,410,99,'继续游戏',true,41)
      button('ghost',800,530,365,70,q.hideGhost and '落点虚影　关' or '落点虚影　开',false,29)
      button('help',643,635,240,72,'玩法说明',false,29)
      button('quit',957,635,240,72,'回主页',false,29)
      if pc then text('pauseKeys',800,709,682,'V 继续　　H 说明　　2 切换虚影　　1 回主页',23,teal) end
    end
    local function result()
      local localEnd=q.localEnd
      local res=localEnd or q.result or {}
      local mine=(localEnd or q.spectator) and 1 or m and m.me and m.me.team or 1
      local scores=res.scores or {}
      local title=res.title or res.draw and '平局' or (not res.winner and '本局结束' or res.winner==0 and '平局'
        or q.spectator and (res.winner==1 and '青队获胜' or '紫队获胜')
        or res.winner==mine and '我们赢了！' or '对方获胜')
      local tableView=res.tally and res.health
      local ty=tableView and 157 or 235
      T.frame('prize',800,tableView and 392 or 409,990,tableView and 634 or 504,paper,teal,true)
      for i=-1,1,2 do
        T.flourish('outcomeTip'..i,800+i*236,ty,i,1)
        for j,v in ipairs{{469,86,27},{425,129,16},{366,111,17},{291,99,29},{567,196,23}} do
          T.star('confetti'..i..'_'..j,800+i*v[1],v[2],v[3],0xfffff7ac)
        end
      end
      text('outcome',800,ty,429,title,tableView and 54 or 61,teal)
      local sep=tableView and 241 or 307
      rect('sep',800,sep,730,2,gold)
      T.diamond('separator',800,sep,14,teal)
      if tableView then
        local goal=EL.goal(res.goal)
        local label=(res.deathmatch and '死斗比' or '本局比')..EL.GOALS[goal]
        if res.reason=='health' then label=label..' · 生命耗尽'
        elseif res.reason=='offline' then label=label..' · 离线结束'
        elseif res.reason=='time' then label=label..' · 时间到' end
        text('winRule',800,209,596,label,24,ink)
        for j,name in ipairs(EL.GOALS) do
          local ry=352+(j-1)*48
          local lit=j==goal
          if lit then
            pill('goalRow',800,ry,768,46,0xffffe5a1)
            T.diamond('winMark',470,ry,16,gold)
            T.diamond('winMarkR',1130,ry,16,gold)
          elseif j%2==0 then pill('statRow'..j,800,ry,768,44,0xffe6f3eb) end
          text('metric'..j,800,ry,184,({ '剩余生命','消除行数','控制时长','造成伤害','恢复生命' })[j],24,lit and 0xff88440a or ink)
        end
      end
      if localEnd and not res.health then
        text('points',800,408,564,amount(scores[1]),81)
        text('lines',800,525,544,'消除 '..res.lines..' 行',33)
      else
        for i=1,2 do
          local t=i==1 and mine or 3-mine
          local x=i==1 and 570 or 1030
          local list={}
          if not localEnd then
            for _,id in ipairs(m.players) do if m.assignments[id].team==t then list[#list+1]=id end end
          end
          local side=(localEnd or m.mode==0) and t==2 and 'AI'
            or q.spectator and (i==1 and '青队' or '紫队') or (i==1 and '我方' or '对方')
          local col=i==1 and ink or purple
          if tableView then
            text('team'..i,x,272,290,side,28,col)
            text('total'..i,x,306,300,'得分 '..amount(scores[t]),20,0xff486b68)
            local goal=EL.goal(res.goal)
            for j,value in ipairs(res.tally[t]) do
              local label=EL.format(j,value)
              local ry=352+(j-1)*48
              text(j==1 and 'life'..i or 'stat'..j..'_'..i,x,ry,191,label,j==goal and 31 or 26,col)
            end
          else
            text('team'..i,x,354,290,side,27,col)
            if res.health then
              local heart=rect('finalHeart'..i,x-91,416,57,57,white)
              heart.image={s=103102,source='StaticReference'}
              text('life'..i,x+39,414,188,tostring(res.health[t]),55,col)
              text('total'..i,x,478,362,'得分 '..amount(scores[t]),26,col)
            else text('total'..i,x,433,362,amount(scores[t]),63,col) end
          end
          for j,id in ipairs(list) do
            local u=(#list>4 and 800 or x)+(j-(#list+1)/2)*107
            portrait('result'..id,q.faces[id] or 8,u,tableView and 613 or 549,tableView and 36 or 39,352)
            text('resultName'..id,u,tableView and 669 or 615,106,q.name(id),21)
          end
        end
        text('vs',800,tableView and 287 or res.health and 416 or 433,96,'VS',tableView and 34 or 42,gold)
        if localEnd and not tableView then text('lines',800,565,544,'消除 '..res.lines..' 行',30) end
      end
      local controlsY=tableView and 789 or 758
      if q.lessons and #q.lessons>0 then button('help',433,controlsY,204,77,'玩法说明') end
      button('again',800,controlsY,380,102,q.spectator and not localEnd and '返回房间' or '再来一局',true,42)
      button('exit',1167,controlsY,204,77,'退出')
    end
    if warm=='loading' then
      veil('dawn',0xffe0f4ee,'wash')
      for i=1,4 do
        gem('bud'..i,800+(i-2.5)*55,409,50,C.colors[i],true)
      end
      text('loadingTitle',800,330,500,'方块大战',54)
      T.rim('progress',800,495,492,26)
      local done=math.max(12,479*q.loadRatio)
      pill('progressFill',800-(479-done)/2,495,done,12,teal)
      return out
    end
    if warm and warm~='home' and warm~='opening' and warm~='scene' and warm~='panorama' and warm~='mist' and warm~='vote' then
      if warm=='folio' then fit(858) elseif warm=='more' then fit(789) end
      return card(warm)
    end
    landscape()
    if warm then return out.background end
    if (q.panel and page~='pause') or page=='result' then fit(858)
    elseif page=='more' then fit(789)
    elseif page=='arena' and q.arena.spectator then fit(882) end
    if page=='home' then title()
    elseif page=='rules' then rules()
    elseif page=='pause' then pause()
    elseif page=='music' then
      musicView.draw(q,env,{T=T,button=button,rect=rect,pill=pill,text=text,hit=hit,pc=pc})
    elseif page=='wallpaper' then
      wallpaperView.draw(q,env,{T=T,button=button,rect=rect,pill=pill,text=text,hit=hit,pc=pc})
    elseif q.panel then
      if q.panel=='roster' and q.panelIndex==1 then out.poster=card('folio') end
      guide.draw(q,env,{T=T,paint=paint,portrait=portrait,button=button,rect=rect,pill=pill,text=text,hit=hit,
        gem=gem,shape=shape,art=art,pc=pc,roles=roles,element=EL})
    elseif page=='more' then more()
    elseif page=='vote' then vote()
    elseif page=='single' or page=='multi' then opening()
    elseif page=='arena' or page=='soloPlay' then arena(q.arena)
    elseif page=='result' then result()
    elseif page=='joining' then guide.joining(q,C,T,text,button)
    else
      pill('wait',800,444,456,97,paper)
      text('waitLabel',800,444,432,'等待开局',38)
      button('exit',800,600,204,68,'退出')
    end
    if page=='multi' or page=='joining' or page=='waiting' or (page=='result' and not q.localEnd) then
      button('roster',165,141,214,65,'角色与壁纸',false,26)
    end
    s,dy=base,0
    if q.music and page~='music' then
      musicView.mini(q,env,{rect=rect,pill=pill,text=text,hit=hit},page)
    end
    -- Only the native control receives input. The editor image is under the
    -- landscape; draw one visual at the native button, independent of fit/bleed.
    local chat=C.chat
    local ref=o.mobile and chat.mobile or chat.pc
    local unit=900/ref.height
    local x,y=800-w/(2*base)+ref.x*unit,450+h/(2*base)-ref.y*unit
    local disk,side=chat.plate*unit,chat.side*unit
    rect('chatPlate',x,y,disk,disk,chat.tint,true,'touch')
    rect('chatIcon',x,y,side,side,white,false,'touch').image={s=chat.asset,source='StaticReference'}
    if q.settleText then
      local active=page=='arena' or page=='soloPlay'
      local watch=active and q.arena.spectator
      local battle=active and q.arena.boards[2]
      local x=watch and 800 or battle and 1042 or active and 1352 or page=='vote' and 1480 or 1460
      local y=watch and 183 or page=='vote' and 81 or 65
      local k='settle'
      local warn=q.settleText:find('确认') or q.settleText:find('同意') or q.settleText:find('撤回')
      T.rim('stageExit',x,y,181,56)
      -- Always reserve the fill below the text. A new sibling would hide the label.
      pill('voteAmber',x,y,170,46,(warn or q.hover==k or q.pressed==k) and 0xffffe5a1 or 0)
      -- 锁只表示整房结算尚未开放。局内常驻倒计时仅保留比赛时间。
      local locked=q.settleText=='结算未开放'
      if locked then
        local cool=0xff506470
        rect('stageLockHandle',x-39,y-5,18,18,cool,true)
        rect('stageLockInner',x-39,y-5,10,10,paper,true)
        rect('stageLockPlate',x-39,y+5,22,15,cool)
      end
      text('stageLabel',x+(locked and 17 or 0),y,locked and 98 or 167,locked and '结算' or q.settleText,
        (locked or q.settleText=='结算') and 27 or 22,locked and 0xff506470 or warn and 0xff874605 or teal)
      hit(k,x,y,180,62)
    end
    return out
  end
  return render
end
-- Translate a read-only solo board into the same view contract as the network arena.
function M.single(games,board,skill,fb)
  local a={single=true,mode=0,myBoard=1,placed=games[1].pieceCount or 0,boards={},teams={},groups={},
    padActions={'left','right','rot','soft','hard','hold','skill'},colorOf=function(c) return c end}
  for i,game in ipairs(games) do
    a.boards[i]={cells=game.board,cols=#game.board[1]}
    a.teams[i]={score=game.score or 0,lines=game.lines or 0}
    local g={id=i,board=i,nextName=game.nextName,holdName=game.st and game.st.name,hold2Name=game.st and game.st.name2,
      hold2Aura=game.heldPiece2 and game.heldPiece2.aura,canHold=game.st and game.st.can,
      nextAura=game.nextAura,holdAura=game.heldPiece and game.heldPiece.aura}
    if game.piece then
      local p=game.piece
      local dy=board.dropRows(game.board,p.cells,p.x,p.y)
      g.piece={name=p.name,color=p.color,cells={},aura=p.aura}
      g.ghost={cells={}}
      for j,c in ipairs(p.cells) do
        local x,y=p.x+c[2]-1,p.y+c[1]-1
        g.piece.cells[j]={col=x,row=y}
        g.ghost.cells[j]={col=x,row=y+dy}
      end
    end
    a.groups[i]=g
  end
  local g=a.groups[1]
  a.myGroup=g
  local role=skill and skill.party and skill.party[skill.active or 1] or 'nahida'
  g.charge=skill and skill.energy and skill.energy[role] or 0
  g.cd=skill and skill.cd and skill.cd[role] or 0
  g.skillLeft=fb and fb.take and fb.take.t or 0
  g.skillDuration=fb and fb.take and fb.take.total or 0
  return a
end
return M
