-- The four slots keep stable hit keys across pages. Only the player resolves
-- each slot to a catalog entry. No sound or progress state is owned by a view.
local M={}
local function clock(t)
  t=math.floor(t)
  return ('%d:%02d'):format(t//60,t%60)
end

-- Use the free space beside the player's health bar on dual boards. A
-- spectator has two centered health bars, so the control sits below "join".
function M.mini(q,env,v,page)
  local p,C=q.music,env.config.QUICK
  local x,y,w=185,57,314
  if page=='arena' or page=='soloPlay' then
    if q.arena.spectator then x,y=800,854
    elseif q.arena.boards[2] then x,y,w=531,65,238
    else x,y=291,63 end
  elseif page=='vote' then x,y,w=1435,626,266
  elseif page=='roster' or page=='help' or page=='rules' then x,y,w=120,57,224
  elseif page=='single' then x,y=407,65 end
  local key='trackNext'
  local active=p.status=='playing'
  local name=active and p.tracks[p.current].title or
    (p.status=='stopped' and '已停止' or p.status=='retry' and '重试中' or '读取歌单')
  local down=q.pressed==key
  local buttonX=x+w/2-43
  v.pill('nowRail',x,y,w,52,0xff174f4b)
  local compact=w<240
  if not compact then
    for i,h in ipairs{12,26,18} do
      v.rect('nowBar'..i,x-w/2+14+i*6,y,4,active and h or 5,C.gold)
    end
  end
  local width=w-(compact and 100 or 128)
  local length=0
  for i=1,#name do if name:byte(i)<128 or name:byte(i)>=192 then length=length+1 end end
  -- Leave room for the textbox inset after rounding to the mobile canvas.
  v.text('nowPlaying',x-(compact and 39 or 22),y,width,name,math.min(23,math.floor((width-12)/length)),C.paper)
  local cy=y+(down and 3 or 0)
  v.pill('nowNext',buttonX,cy,78,42,down and 0xffe8b658 or q.hover==key and 0xffffe5a1 or C.paper)
  v.text('nowNextLabel',buttonX,cy,72,'下一曲',20,C.teal)
  v.hit(key,buttonX,y,84,60)
end

function M.draw(q,env,v)
  local C,T,p=env.config.QUICK,v.T,q.music
  local text,rect,button=v.text,v.rect,v.button
  local selected=q.wallpaper and q.wallpaper.selected or 'default'
  local right=selected=='keqing' or selected=='columbina'
  local x=selected=='default' and 800 or right and 452 or 1148
  local track=p.tracks[p.current]
  local playing=p.status=='playing'
  local elapsed=math.min(p.elapsed(),track.ms/1000)
  T.cardFrame('musicFrame',x,468,678,668,C.paper,C.teal)
  for side=-1,1,2 do T.flourish('musicLeaf'..side,x+side*157,184,side,1) end
  text('musicHeading',x,184,240,'背景音乐',40,C.ink)
  button('dismiss',x+281,185,60,60,'×',false,36)

  local status=({playing='顺序播放',stopped='已停止',waiting='等待连接',retry='重试中'})[p.status]
  v.pill('musicMode',x-229,248,140,44,playing and C.teal or 0xff647876)
  text('musicModeText',x-229,248,132,status,23,C.paper)
  text('musicCurrent',x-17,248,274,track.title,28,C.ink,nil,'Left')
  text('musicClock',x+213,248,184,clock(elapsed)..' / '..clock(track.ms/1000),24,C.ink)
  v.pill('musicRail',x,292,592,8,0xffd4e3dc)
  local w=math.max(8,592*elapsed*1000/track.ms)
  v.pill('musicFill',x-296+w/2,292,w,8,C.teal)
  T.diamond('musicHead',x-296+w,292,14,C.gold)

  for row=1,p.pageSize do
    local i=(p.page-1)*p.pageSize+row
    local e=p.tracks[i]
    if e then
      local k='music'..row
      local active=playing and i==p.current
      local focus=q.hover==k or (not q.hover and q.panelIndex==row)
      local y=351+(row-1)*75
      local cy=y+(q.pressed==k and 3 or 0)
      local fill=q.pressed==k and 0xffffdb8c or active and 0xffd7f1e6 or 0xffeff4ed
      T.round(k..'Rim',x,cy,606,65,18,focus and C.gold or fill)
      T.round(k..'Band',x,cy,600,59,15,fill)
      if active then
        for j=1,4 do
          local h=10+((j*3+p.elapsed())%4)*6
          rect(k..'Beat'..j,x-285+j*8,cy+14-h/2,5,h,C.teal)
        end
      else
        text(k..'Number',x-265,cy,58,('%02d'):format(i),23,0xff587371)
      end
      text(k..'Title',x-53,cy,340,e.title,28,C.ink,nil,'Left')
      text(k..'Time',x+151,cy,82,clock(e.ms/1000),23,0xff415f5a)
      text(k..'State',x+245,cy,104,active and '播放中' or '播放',23,C.teal)
      v.hit(k,x,y,608,69)
    end
  end
  if p.pages>1 then
    button('musicPrevPage',x-193,645,156,49,'上一页',false,23)
    text('musicPage',x,645,152,p.page..' / '..p.pages,24,C.ink)
    button('musicNextPage',x+193,645,156,49,'下一页',false,23)
  end
  local cy=p.pages>1 and 714 or 683
  button('musicStop',x-151,cy,244,64,p.status=='stopped' and '重新播放' or '停止',false,28)
  button('musicNext',x+151,cy,244,64,'下一曲',true,28)
  text('musicControls',x,764,620,v.pc and 'W/S 选曲   X 播放   D 下一曲   F 启停   V 返回'
    or '点选曲目播放，播放结束后自动切换',22,C.ink)
end

return M
