-- Two alternate paintings of the home rig. Source coordinates have Y down.
-- Flip the right portrait in the paint data, never with a negative native scale.
local M={}
local sin,cos=math.sin,math.cos
local pivots={
  tailL={308,274},bodyL={552,927},headL={541,566},blinkL={580,420},
  lashL={580,420},lookL={580,420},smileL={626,518},lockL={484,194},
  flowerL={230,405},handL={820,904},square={940,578},
  tailR={444,205},bodyR={535,971},headR={501,551},blinkR={510,373},
  lashR={510,373},lookR={510,373},smileR={580,473},lockR={401,134},
  flowerR={700,223},handR={273,994},hook={810,614},
}
local images={{s='circle'},{s='rect'},{s='triangle'},{s='fourstar'}}
local function painting(art)
  local paint={}
  for name,p in pairs(pivots) do
    local rows={}
    paint[name]=rows
    local d=(name:sub(-1)=='R' or name=='hook') and -1 or 1
    for i,a in ipairs(art[name] or {}) do
      rows[i]={name='companion.'..name..i,pos={d*(a[1]-p[1]),p[2]-a[2]},
        size={a[3],a[4]},rot=-d*a[5],color=a[6],image=images[a[7]+1]}
    end
  end
  local function mark(name,x,y,w,h,c,a,k)
    local list=paint[name]
    list[#list+1]={name='companion.'..name..#list,pos={x,y},size={w,h},
      color=c,rot=a or 0,image=images[k or 1]}
  end
  -- Resting eyelids use the same oblique eye line as the source.
  local function eye(x,y,k)
    mark('blinkL',x,y,108*k,22,0x4ae99592,15)
    mark('blinkL',x-23*k,y-4,68*k,10,0xff43202c,-2)
    mark('blinkL',x+23*k,y+7,66*k,10,0xff43202c,29)
    mark('blinkL',x-48*k,y,30*k,7,0xff43202c,-26)
  end
  eye(-84,-32,1)
  eye(88,16,.79)
  -- The right painting faces inward. Its nearer lid sits lower on screen.
  local function lid(x,y,k,outer)
    mark('blinkR',x,y,109*k,21,0x4aec98a7,-22)
    mark('blinkR',x-23*k,y+7*k,64*k,10,0xff361933,-32)
    mark('blinkR',x+22*k,y-9*k,66*k,11,0xff361933,-7)
    mark('blinkR',x+outer*48*k,y+(outer==1 and -8 or 22)*k,29*k,7,0xff361933,outer==1 and 13 or -48)
  end
  lid(70,-31,1,1)
  lid(-81,30,.75,-1)
  -- A six-petal ice lotus held above the glove.
  mark('square',0,0,172,172,0x443debff)
  for i=0,5 do
    local a=math.rad(60*i)
    local x,y=cos(a),sin(a)
    mark('square',x*34,y*34,71,30,0xff3287be,60*i)
    mark('square',x*36,y*36,63,22,0xffcdfcff,60*i)
  end
  mark('square',0,0,48,48,0xff5ad8fa,0,4)
  mark('square',0,0,33,41,0xffffffff,0,4)
  mark('square',48,58,21,35,0xffffffff,0,4)
  -- The crescent and its ripples share the hook so blinkR is free for the lids.
  mark('hook',0,0,147,147,0x4843ead8)
  mark('hook',0,0,92,92,0xff298fa9)
  mark('hook',0,0,84,84,0xfffff9e5)
  mark('hook',-10,10,68,68,0xff65cfd0)
  mark('hook',-18,18,26,40,0xffffffff,8,4)
  mark('hook',39,52,20,29,0xfffffade,0,4)
  mark('hook',-61,-8,14,25,0xffd2fffc,0,4)
  for _,y in ipairs{0,-19} do
    for i=-1,1,2 do
      mark('hook',i*50,y-55,112,9,0xe6a2f5f6,i*10)
      mark('hook',i*50,y-52,104,4,0xfff7ffff,i*10)
    end
  end
  return paint
end

-- Origin, scale (source pixels to 1600x900 design units) for each side.
-- The full-control duel leaves a pocket below the small opposing board.
-- A shared board has only one row of keys and leaves the outside edges open.
local layouts={
  vote={{-137,378,.431},{1683,357,.428}},
  solo={{128,268,.443},{1519,243,.455}},
  duel={{783,635,.199},{1188,637,.194}},
  wide={{883,664,.171},{1191,656,.166}},
  pair={{-130,343,.393},{1664,234,.453}},
  versus={{-152,388,.365},{1664,234,.453}},
}
local function selectScene(page,a)
  if page=='vote' then return 'vote' end
  if not a or a.spectator or (page~='soloPlay' and page~='arena') then return end
  if a.single and not a.boards[2] then return 'solo' end
  local rot,left
  for _,name in ipairs(a.padActions or {}) do
    if name=='rot' then rot=true elseif name=='left' then left=true end
  end
  if not (rot and left) then return a.mode==0 and 'pair' or 'versus' end
  return a.boards[a.myBoard or 1].cols>12 and 'wide' or 'duel'
end

local function swell(t,at,rise,hold,fall)
  local z=t-at
  if z<0 or z>=rise+hold+fall then return 0 end
  local u=math.min(1,z/rise,(rise+hold+fall-z)/fall)
  return u*u*(3-2*u)
end

local function compose(ink,key,s,bottom)
  local vote=key=='vote'
  local pair=key=='pair' or key=='versus'
  local amp=vote and 1 or .61
  local function actor(which)
    local left=which==1
    local side=left and 'L' or 'R'
    local d=left and 1 or -1
    local spec=layouts[key][which]
    -- Anchor the cut edge of each painting below the viewport on tablets.
    -- Preserve the side of the face nearest the preview or the smaller board.
    local sourceHeight=left and 1448 or 1536
    local margin=math.max(0,bottom+13-spec[2]-spec[3]*sourceHeight)
    local grow=margin*(pair and left and .58 or (key=='duel' or key=='wide') and 0 or .95)
    local delta=grow/sourceHeight
    local k=s*(spec[3]+delta)
    local pivot=pivots['body'..side]
    local edge=pair and 680 or 550
    local x=(spec[1]-800-d*edge*delta)*s+d*pivot[1]*k
    local y=(450-spec[2]-margin+grow)*s-pivot[2]*k
    return function(t,place)
      local time=t or 0
      local phase=time%8
      local breath=t and sin(time*math.pi/2+(left and 0 or 2.36)) or 0
      local wind=t and sin(time*math.pi/4+(left and .42 or 2.1)) or 0
      local trail=t and sin(time*math.pi/4+(left and -.26 or 1.68)) or 0
      local rest=left and swell(phase,1.18,.65,.26,.81) or 0
      local hum=not left and (swell(phase,3.8,.78,.14,.95)+.69*swell(phase,5.68,.45,.18,.85)) or 0
      local focus=left and swell(phase,3.06,.62,.34,1.09) or 0
      local tilt=d*amp*(.42*wind-1.87*rest+.73*focus+1.22*hum)
      local a=math.rad(tilt)
      local sn,cs=sin(a),cos(a)
      local bx=x+k*amp*4*wind
      local by=y+k*amp*(9*breath-14*rest+5*hum)
      -- Child offsets are recomputed from the rest pose. No integration or
      -- additional timers, even when a foreground frame has been skipped.
      local function part(id,angle,dx,dy,sx,sy)
        local p=pivots[id]
        local u=(d*(p[1]-pivot[1])+(dx or 0))*k
        local v=(pivot[2]-p[2]+(dy or 0))*k
        place(id,bx+cs*u-sn*v,by+sn*u+cs*v,tilt+(angle or 0),k*(sx or 1),k*(sy or sx or 1))
      end
      part('body'..side)
      part('head'..side)
      part('tail'..side,amp*(1.26*trail-.19*breath))
      part('lock'..side,amp*(.44*wind+.1*breath))
      part('flower'..side,amp*(1.3*trail+.4*wind))
      if left then
        local asleep=phase>=1.72 and phase<2.23
        local blink=phase>=5.6 and phase<5.77
        if asleep or blink then
          part('blinkL')
        else
          part('lashL')
          part('lookL',0,3.2*focus+1.1*wind,-4*rest-2.3*focus)
        end
        part('smileL',0,0,0,1,1-.28*rest+.12*focus)
        local lift=amp*(1.54*breath+3.25*focus-1.36*rest)
        part('handL',lift,0,0,key=='solo' and .91 or 1)
        local drift=t and sin(math.pi*time*.75) or 0
        -- In the paired layout the next-piece card sits directly above the
        -- passive skill. Keep the lotus off that column.
        if not pair then
          part('square',14*drift,6*wind-5*lift,21*amp*drift+23*focus+2*lift,1+.08*drift)
        end
      else
        -- Follow the board, briefly close both eyes on the sustained note,
        -- then look back to the moon. The resting pose has open eyes.
        local blink=swell(phase,.86,.09,.11,.12)
        local listen=swell(phase,4.18,.11,.36,.13)
        local lid=math.max(blink,listen)
        if lid==1 then
          part('blinkR')
        else
          local gaze=swell(phase,1.06,.33,1.1,.88)-swell(phase,4.9,.39,.69,1.09)
          local wide=1-.26*lid
          part('lashR',0,0,0,1,wide)
          part('lookR',0,2.6*gaze+.8*wind,1.3*gaze-1.1*hum,1,wide)
        end
        part('smileR',0,0,0,1,1+.7*hum)
        part('handR',amp*(.8*breath+1.55*hum),0,4*hum)
        if not pair then
          local gap=vote and 27 or 0
          part('hook',-5*wind,gap+3*wind,14*amp*breath+22*hum,1+.08*breath+.09*hum,1+.08*breath)
        end
      end
    end
  end
  local ganyu,columbina=actor(1),actor(2)
  return {paint=ink,pose=function(t,place)
    ganyu(t,place)
    columbina(t,place)
  end}
end

function M.new(env)
  local ink,cache,w,h
  return function(page,a,o)
    local key=selectScene(page,a)
    if not key or not env.config.QUICK.actors.home then return end
    if not ink then ink=painting(env.load('view_companion_art')) end
    if w~=o.W or h~=o.H then w,h,cache=o.W,o.H,{} end
    if not cache[key] then
      local s=math.min(w/1600,h/900)
      cache[key]=compose(ink,key,s,450+h/(2*s))
    end
    return cache[key]
  end
end
return M
