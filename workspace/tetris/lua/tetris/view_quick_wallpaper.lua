-- All coordinates are in view_quick's 1600 × 900 space. The parent applies
-- the same chat-safe fit to the frame, its labels and its hit targets.
local M={}
local icon={nahida=103011,keqing=103008,columbina=103013,ganyu=103010}

function M.draw(q,env,v)
  local C,T,book=env.config.QUICK,v.T,q.wallpaper
  local rect,text=v.rect,v.text
  -- Switch sides only after an equipped painting changes. Moving the pointer
  -- or reading a locked row must never move the controls under the cursor.
  local faceRight=book.selected=='keqing' or book.selected=='columbina'
  -- The classic pair flank the title. Keep both faces visible and leave
  -- the lettering above the card when returning to the original painting.
  local pair=book.selected=='default'
  local x=pair and 800 or faceRight and 465 or 1135
  local dy=pair and 54 or 0
  T.cardFrame('wallFrame',x,466+dy,610,660,C.paper,C.teal)
  for side=-1,1,2 do T.flourish('wallLeaf'..side,x+side*154,184+dy,side,1) end
  text('wallHeading',x,184+dy,226,'角色壁纸',40,C.ink)
  v.button('dismiss',x+246,185+dy,60,60,'×',false,36)

  for i,e in ipairs(book.entries) do
    local k='wall'..(i-1)
    local current=book.selected==e.id
    local ready=book.unlocked(e.id)
    local pressed=q.pressed==k
    local focus=q.hover==k or (not q.hover and q.panelIndex==i)
    local y=282+dy+(i-1)*102
    local cy=y+(pressed and 3 or 0)
    local band=pressed and 0xffffdb8c or focus and 0xffffedbd
      or current and 0xffdbf4e9 or ready and 0xffeef6ed or 0xffefefed
    -- Only focus follows navigation. The green badge always marks the
    -- equipped painting, even while reading another painting's unlock hint.
    T.round(k..'Rim',x,cy,562,94,19,focus and C.gold or band)
    T.round(k..'Band',x,cy,556,88,16,band)
    rect(k..'Seal',x-237,cy,64,64,0xfffffcf6,true)
    if icon[e.id] then
      rect(k..'Icon',x-237,cy,56,56,0xffffffff).image={s=icon[e.id],source='StaticReference'}
    else
      T.diamond(k..'Mark',x-237,cy,29,C.teal)
    end
    text(k..'Title',x-32,cy-18,318,e.name..' · '..e.title,28,C.ink,nil,'Left')
    local hint=e.id=='default' and e.hint or ready and '已永久解锁'
      or '心动值 '..book.heart(e.id)..'/100 · 去角色页'
    text(k..'Hint',x-32,cy+20,318,hint,ready and 23 or 21,0xff415f5a,nil,'Left')
    local fill=current and C.ink or ready and 0xffffd676 or 0xffdce2e3
    local label=current and '使用中' or ready and '使用' or '未解锁'
    v.pill(k..'Badge',x+198,cy,122,49,fill)
    text(k..'State',x+198,cy,110,label,25,current and C.paper or ready and 0xff693904 or 0xff455765)
    v.hit(k,x,y,564,98)
  end
  text('wallControls',x,762+dy,560,v.pc and 'W/S 选择    X 确认    V 返回'
    or '点选壁纸使用，未解锁可前往角色页',23,C.ink)
end

return M
