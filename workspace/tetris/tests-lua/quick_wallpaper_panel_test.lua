-- Render through the real scaled parent, including native chat and stage exit.
local function mod(name) return require('lua.tetris.'..name) end
local cfg=mod('config')
local draw=mod('view_quick').new{
  config=cfg,load=mod,artRender={sheet=true},kit=mod('view_kit').new{layers=mod('view_layers')}
}
local function wardrobe(mask)
  local guide=mod('core_discovery').new(mod('core_element'),function() return 0 end)
  local book=mod('core_wallpaper').new(guide)
  for i,id in ipairs(cfg.QUICK.skillRoles) do
    if mask & (1<<(i-1))~=0 then
      book.add(id,100)
      assert(book.unlock(id))
    else
      -- Include a full meter without an actual purchase.
      book.add(id,i*25)
    end
  end
  return book
end
local book=wardrobe(0)
assert(#book.entries==5 and book.entries[1].id=='default')
for i,id in ipairs(cfg.QUICK.skillRoles) do assert(book.entries[i+1].id==id) end
local q={page='more',panel='wallpaper',panelIndex=1,wallpaper=book,settleText='结算未开放'}
local count,peak,builds,previous=0,0,0,nil
local function preview(bg,side)
  if book.selected=='default' then assert(bg.kind~='panorama') return end
  assert(bg.kind=='panorama' and bg[1].key=='panorama_'..book.selected)
  if bg==previous then return end
  previous,builds=bg,builds+1
  local eye
  for _,n in ipairs(bg) do if n.joint=='lid' then eye=n.pos[1] end end
  assert(eye,'missing eye anchor')
  -- Require the entire 320-pixel eye detail plate to stay on the free side
  -- throughout a loop, including camera scale and lateral drift.
  local half=160*math.max(bg.w/1672,bg.h/941)
  local frames=12*cfg.QUICK.actors.fps
  local calls=0
  for i=0,frames-1 do
    bg.pose(i*12/frames,function() end,function(x,_,zoom)
      assert(-side*(x+eye*zoom)>half*zoom,book.selected..' eyes behind panel')
      calls=calls+1
    end)
  end
  assert(calls==frames)
end
local function inspect(o)
  local action
  local side=(book.selected=='keqing' or book.selected=='columbina') and -1 or 1
  local scale=math.min(o.W/1600,o.H/900)
  local chat=cfg.QUICK.chat
  local function unobstructed(n)
    local x,y=n.pos[1],n.pos[2]
    local hw,hh=n.size[1]/2,n.size[2]/2
    if book.selected=='default' then
      assert(math.abs(x)+hw<330*scale,n.key..' covers a default portrait')
    else
      assert(x*side>hw,n.key..' covers preview for '..book.selected)
    end
    assert(x-hw+o.W/2>=chat.w*scale or y-hh+o.H/2>=chat.h*scale,n.key..' overlaps reserved chat')
  end
  local nodes=draw(q,o,function(k) action=k end,function() end)
  preview(nodes.background,side)
  local byKey,hits={},{}
  local function add(n)
    local x,y=n.pos[1],n.pos[2]
    local w,h=n.size[1],n.size[2]
    assert(math.abs(x)+w/2<=o.W/2 and math.abs(y)+h/2<=o.H/2,n.key..' off screen')
    for _,m in ipairs(hits) do
      assert(math.abs(m.pos[1]-x)*2>=m.size[1]+w or math.abs(m.pos[2]-y)*2>=m.size[2]+h,
        n.key..' overlaps '..m.key)
    end
    hits[#hits+1]=n
  end
  for _,n in ipairs(nodes) do
    assert(not byKey[n.key],'duplicate '..n.key)
    byKey[n.key]=n
    if n.on or n.key=='chatPlate' then add(n) end
    if n.key:match('^wall') then unobstructed(n) end
    if n.key:match('^wall') and n.text then
      local _,ascii=n.text:gsub('[%z\1-\127]','')
      local units=(#n.text-ascii)/3+ascii*.63
      assert(n.font*units+4<=n.size[1] and n.size[2]>=n.font*1.45+4,n.text..' clipped')
    end
  end
  assert(#hits==8 and byKey['quick.settle'] and byKey.chatPlate)
  local function click(key)
    local h=assert(byKey['quick.'..key],key)
    unobstructed(h)
    action=nil
    h.on.CursorClick()
    assert(action==key,'wrong action '..key)
  end
  click('dismiss')
  local equipped=0
  for i,e in ipairs(book.entries) do
    local k='wall'..(i-1)
    click(k)
    local title=byKey[k..'Title'].text
    assert(title:find(e.name,1,true) and title:find(e.title,1,true))
    local hint=byKey[k..'Hint'].text
    if i==1 then assert(hint==e.hint)
    elseif book.unlocked(e.id) then assert(hint=='已永久解锁')
    else
      assert(hint:find('心动值 '..book.heart(e.id)..'/100',1,true) and hint:find('角色页',1,true))
    end
    local expected=book.selected==e.id and '使用中' or book.unlocked(e.id) and '使用' or '未解锁'
    assert(byKey[k..'State'].text==expected,e.id)
    if expected=='使用中' then equipped=equipped+1 end
    local focused=q.hover==k or (not q.hover and q.panelIndex==i)
    assert((byKey[k..'Rima'].color==cfg.QUICK.gold)==focused,k..' focus')
  end
  local keyboard=not o.mobile and not o.pad
  assert(equipped==1 and (byKey.wallControls.text:find('W/S',1,true)~=nil)==keyboard)
  count,peak=count+1,math.max(peak,#nodes)
end

for _,o in ipairs{
  {W=1280,H=720,mobile=true},{W=1024,H=768,mobile=true},
  {W=1600,H=900,mobile=false},{W=2013.33,H=900,mobile=false},{W=1920,H=1080,mobile=false,pad=true}
} do
  -- Batch by painting so every phone, tablet and PC builds each only once.
  for i,e in ipairs(book.entries) do
    for mask=0,15 do
      book=wardrobe(mask)
      q.wallpaper=book
      local unlocked=i==1 or (mask & (1<<(i-2)))~=0
      assert(book.choose(e.id)==unlocked)
      if unlocked then
        q.panelIndex=i%5+1
        inspect(o)
      end
    end
    if e.id=='ganyu' or e.id=='keqing' then
      q.hover=e.id=='ganyu' and 'wall2' or 'wall4'
      q.pressed=q.hover
      inspect(o)
      q.hover,q.pressed=nil,nil
    end
  end
end
assert(builds==20,'panoramas rebuilt '..builds)

-- Exercise the actual router. A late profile reply gives Keqing 100 points,
-- leaving purchase, navigation and equipment changes to the input handlers.
local function mixedInput()
  local time,page,shown=0,'direct.home',{}
  local function off() return false end
  local function empty() return nil end
  local env={config=cfg,load=mod,artRender={sheet=true},overlay=off,
    skillProfile=function(id) return {soon=id~='nahida',cd=18,dur=10,lv=1,cnt={}} end,
    kit=mod('view_kit').new{layers=mod('view_layers')}}
  local room={match=empty,isSpectator=off,frame=empty,send=empty}
  local view={modal=function() return true end,page=function() return page end,
    draw=function(id,nodes)
      page,shown=id,{}
      for _,n in ipairs(nodes) do shown[n.key]=n end
    end}
  local screen=mod('scr_quick').new(env,room,view,{},{},function() return time end,function() return 1 end)
  local function tick()
    time=time+.15
    screen.tick(.15,{W=1280,H=720,mobile=false},nil,false,empty)
  end
  local function key(action)
    screen.key(action,nil,'down')
    screen.key(action,nil,'up')
    tick()
  end
  local function hover(k)
    shown['quick.'..k].on.CursorEnter()
    tick()
    assert(shown[k..'Rima'].color==cfg.QUICK.gold)
  end
  key('mode2')
  assert(shown['quick.wallpaper'] and shown['quick.motion'])
  key('mode4')
  assert(shown.wall2State.text=='未解锁')
  local profile=wardrobe(0)
  assert(profile.add('keqing',50))
  local saved=profile.pack({})
  screen.packet({kind=71,e=1,f=55,a=saved.flags,b=saved.found,c=saved.read,d=saved.order})
  tick()
  assert(shown.wall2Hint.text:find('100/100',1,true) and shown.wall2State.text=='未解锁')
  hover('wall2')
  key('hard')
  assert(shown.identityname.text=='刻晴' and shown['quick.unlockLook'])
  key('mode1')
  assert(shown['quick.equipWall'] and shown['quick.equipAvatar'])
  assert(shown.lookOwned and not shown['quick.unlockLook'])
  key('mode1')
  assert(shown.equipWallLabel.text:find('恢复默认壁纸',1,true))
  key('mode1')
  assert(shown.equipWallLabel.text:find('使用动态壁纸',1,true))
  key('mode2')
  assert(shown.equipAvatarLabel.text:find('恢复随机头像',1,true))
  key('right')
  assert(shown.identityname.text=='少女' and not shown['quick.equipAvatar'])
  assert(shown['quick.favor'] and shown.lookSource.text=='青睐中 · 纳西妲')
  key('mode1')
  assert(shown.favorLabel.text=='正在青睐' and not shown['quick.favor'])
  key('left')
  key('hard')
  assert(shown.roleQuote and shown.equipAvatarLabel.text:find('恢复随机头像',1,true))
  key('mode2')
  assert(shown.equipAvatarLabel.text:find('设为头像',1,true))
  key('back')
  assert(not shown.roleQuote and shown.identityname.text=='刻晴')
  key('back')
  assert(shown.wall2State.text=='使用' and shown.wall0Rima.color==cfg.QUICK.gold)
  hover('wall2')
  key('hard')
  assert(shown.wall2State.text=='使用中','X ignored highlighted row')
  hover('wall0')
  key('soft')
  assert(shown.wall1Rima.color==cfg.QUICK.gold,'S ignored highlighted row')
  key('confirm')
  assert(shown.identityname.text:find('纳西妲',1,true) and not shown['quick.unlockLook'])
  assert(shown.lookSource.text=='青睐中 · 少女')
  key('mode1')
  assert(not shown['quick.equipWall'] and shown.lookScore.text:find('25/100',1,true) and shown.favorLabel.text=='正在青睐')
  key('back')
  assert(shown.wall1State.text=='未解锁' and shown.wall2State.text=='使用中' and shown.wall2Rima.color==cfg.QUICK.gold)
  key('back')
  assert(shown['quick.wallpaper'])
  key('soft')
  assert(shown.wall2Rima.color==cfg.QUICK.gold,'reopening lost selection')
  key('help')
  assert(shown['quick.wallpaper'] and not shown['quick.wall0'])
end
mixedInput()
print('wallpaper panel: '..count..' layouts, '..builds..' panoramas, 16 unlock combinations, peak '..peak..' nodes')
