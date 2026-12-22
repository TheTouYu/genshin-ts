-- The four slots keep stable hit keys across pages. Only the player resolves
-- each slot to a catalog entry. No sound or progress state is owned by a view.
local M={}
local function clock(t)
  t=math.floor(t)
  return ('%d:%02d'):format(t//60,t%60)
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
