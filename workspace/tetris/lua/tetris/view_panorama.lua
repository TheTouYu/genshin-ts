-- One selected painting, all ink in the original 1672 x 941 space. Only
-- the root camera, eyelids and small articulated groups move between frames.
local M={}
local sin,cos,min,max=math.sin,math.cos,math.min,math.max
local beats={
  columbina={{3.15,3.30},{9.65,9.77}},
  keqing={{1.73,1.81},{6.15,6.23},{6.49,6.55},{10.5,10.58}},
  ganyu={{2.37,2.50},{5.12,6.52},{9.8,9.92}},
  nahida={{1.15,1.25},{4.92,5.01},{8.27,8.38},{8.64,8.72}}
}
local shapes={circle={s='circle'},rect={s='rect'},triangle={s='triangle'},fourstar={s='fourstar'}}
local function focus(page,a,right)
  if page=='vote' then return right and 1422 or 178,335 end
  if page=='more' then return right and 1418 or 177,350 end
  if page=='wallpaper' then return right and 1204 or 441,351 end
  if page=='single' or page=='multi' then return right and 1366 or 217,350 end
  if (page=='soloPlay' or page=='arena') and a then
    if a.single and not a.boards[2] then return right and 1210 or 419,337 end
    if a.spectator then return right and 1458 or 135,358 end
    local all,rotate
    for _,v in ipairs(a.padActions or {}) do
      if v=='left' then all=true elseif v=='rot' then rotate=true end
    end
    if all and rotate then return right and 1420 or 207,right and 188 or 335 end
    return right and 1464 or 165,right and 378 or 163
  end
  -- Home keeps the original wide composition and the full environment.
end

function M.build(sheet,env,key)
  local art=assert(env.load('landscape_'..key))
  local w,h=sheet.w,sheet.h
  local base=min(w/1600,h/900)
  local scale=max(w/1672,h/941)
  local fx,fy=art.x+160,art.y+96
  local targetX,targetY,zoom,live
  local mark={}
  local function draw(id,x,y,b,d,color,angle,shape)
    local index=#sheet+1
    local name='sceneInk'..index
    local mount=id and mark[id]
    if id and not mount then
      -- Use a clear pivot. A rotated or scaled first stroke must not rotate
      -- the local coordinates of every feather or sparkle drawn after it.
      name='scene_'..id
      mark[id]=index
      sheet[index]={key=name,name=name,tpl='cell',joint=id,pos={(x-836)*scale,(470.5-y)*scale},
        size={1,1},color=0,image=shapes.rect}
      if color==0 then return end
      index,mount=index+1,index
      name='sceneInk'..index
    end
    sheet[index]={key=name,name=name,tpl='cell',mount=mount,pos={(x-836)*scale,(470.5-y)*scale},
      size={b*scale,d*scale},color=color,rot=-(angle or 0),image=assert(shapes[shape or 'circle'])}
  end
  draw(nil,836,470.5,2600,1550,art.ground,0,'rect')
  sheet[1].key,sheet[1].name='panorama_'..key,'panorama_'..key
  local function paint(rows,id,x,y,k)
    for _,v in ipairs(rows) do
      draw(id,x+v[1]*k,y+v[2]*k,v[3]*k,v[4]*k,v[6],-v[5],v[7] and 'rect' or 'circle')
    end
  end
  paint(art,nil,0,0,1672/6400)
  paint(art.fine,nil,art.x,art.y,.1)
  sheet.staticCount=#sheet
  draw('lid',fx,fy,1,1,0)
  paint(art.lid,'lid',art.x,art.y,.1)
  local breeze=env.load('view_panorama_fx').build(key,draw)
  function sheet.frame(page,a)
    local u,v=focus(page,a,fx>836)
    live=page=='arena' or page=='soloPlay'
    if not u then targetX,targetY,zoom=0,0,1;return end
    targetX,targetY=(u-800)*base,(450-v)*base
    -- Cover without stretching. Move the eye line into the free space,
    -- growing only as far as needed to keep all four edges painted.
    zoom=max(scale,(w/2+targetX)/fx,(w/2-targetX)/(1672-fx),
      (h/2-targetY)/fy,(h/2+targetY)/(941-fy))/scale
  end
  local function shift(id,x,y,angle,sx,sy)
    -- Filled in by pose, where the renderer supplies the live joint writer.
    sheet.write(id,x*scale,-y*scale,-(angle or 0),sx,sy)
  end
  function sheet.pose(time,move,camera)
    local t=(time or 0)%12
    local p=t*math.pi/6
    -- During play the entire scene stays steady. Wind and articulated
    -- subjects still move, without transforming thousands of background cells.
    local drift=time and not live and 1 or 0
    local z=zoom*(1.013+.008*drift*sin(p-.6))
    local x,y=targetX,targetY
    if targetX~=0 or targetY~=0 then
      x=x-(fx-836)*scale*z
      y=y-(470.5-fy)*scale*z
    end
    camera(x+drift*base*3*cos(p),y+drift*base*2*sin(p*2),z)
    local closed=false
    for _,span in ipairs(beats[key]) do
      if t>=span[1] and t<span[2] then closed=true;break end
    end
    move('lid',0,closed and 0 or -6*h)
    sheet.write=move
    breeze(t,shift)
    sheet.write=nil
  end
end
return M
