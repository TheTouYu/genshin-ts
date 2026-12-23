-- Check the real scaled roster, both sides of the 100-point purchase, and
-- both independent toggles. A purchased portrait must not enable its skill.
local function mod(name) return require('lua.tetris.'..name) end
local config=mod('config')
local draw=mod('view_quick').new{
  config=config,load=mod,artRender={sheet=true},kit=mod('view_kit').new{layers=mod('view_layers')},
  skillProfile=function(id) return {soon=id~='nahida',cd=18,dur=10,lv=1,cnt={games=9}} end,
}
local q={page='home',panel='roster',settleText='结算未开放'}
local count,peak=0,0
local function inspect(o,id,score,purchased)
  local book,action=q.wallpaper
  local info=mod('copy').ROLES[id]
  local pc=not o.mobile and not o.pad
  local list=draw(q,o,function(key) action=key end,function() end)
  local byKey,hits={},{}
  for _,n in ipairs(list) do
    assert(not byKey[n.key],n.key)
    byKey[n.key]=n
    if n.on or n.key=='chatPlate' then
      local x,y=n.pos[1],n.pos[2]
      local w,h=n.size[1],n.size[2]
      assert(math.abs(x)+w/2<=o.W/2 and math.abs(y)+h/2<=o.H/2,n.key..' off screen')
      for _,other in ipairs(hits) do
        assert(math.abs(x-other.pos[1])*2>=w+other.size[1] or math.abs(y-other.pos[2])*2>=h+other.size[2],
          n.key..' overlaps '..other.key)
      end
      hits[#hits+1]=n
    end
    if n.text and (n.key:match('^role') or n.key:match('^look') or n.key:match('Label$')) then
      local w,h=n.size[1],n.size[2]
      local _,ascii=n.text:gsub('[%z\1-\127]','')
      local units=(#n.text-ascii)/3+ascii*.63
      assert(n.font*units+4<=w and h>=n.font*1.45+4,n.text..' clipped')
    end
  end
  local function click(k,enabled)
    local hit=byKey['quick.'..k]
    if not enabled then assert(not hit,k..' active early') return end
    action=nil
    assert(hit,k).on.CursorClick()
    assert(action==k,k)
  end
  for i=1,4 do click('pick'..i,true) end
  click('details',true)
  click('dismiss',true)
  assert(byKey.identityname.text:find(info.name,1,true) and byKey.skillName.text==info.skill)
  assert((byKey.roleHint.text:find('A/D',1,true)~=nil)==pc)
  if q.profileDetails then
    assert(byKey.roleQuote.text:find(info.title,1,true) and byKey.roleQuote.text:find(info.quotes[1].b,1,true))
    assert(byKey.progress.text:find('累计 9 局',1,true))
    assert((byKey.idea3.text:find('敬请期待',1,true)~=nil)==(id~='nahida'))
  elseif id=='nahida' then
    assert(byKey.stat1text.text=='接管 10 秒' and byKey.stat2text.text=='冷却 18 秒')
  else
    assert(byKey.availability.text=='敬请期待' and not byKey.stat1text)
  end
  local entry=book.entries[q.panelIndex+1]
  assert(byKey.lookTitle.text:find(entry.title,1,true))
  click('unlockLook',not purchased and score==100)
  local target=book.favorite()
  click('favor',not purchased and score<100 and target~=id)
  assert((byKey.favoriteRing~=nil)==(target~=nil))
  click('equipWall',purchased)
  click('equipAvatar',purchased)
  if purchased then
    assert(not byKey.unlockLookLabel and not byKey.lookScore and not byKey.lookTrackL)
    assert(byKey.lookOwned.text=='壁纸与头像已解锁' and book.heart(id)==0)
    local wall,avatar=byKey.equipWallLabel.text,byKey.equipAvatarLabel.text
    assert((wall:find('恢复默认壁纸',1,true)~=nil)==(book.selected==id))
    assert((avatar:find('恢复随机头像',1,true)~=nil)==(book.avatar==id))
    assert((wall:sub(1,1)=='1')==pc and (avatar:sub(1,1)=='2')==pc)
  else
    assert(byKey.lookScore.text=='心动值 '..score..'/100')
    assert((byKey.lookMeterL~=nil)==(score>0))
    assert(byKey.lookAvatar.text:find('壁纸与头像',1,true))
    if score==100 then
      assert(byKey.unlockLookLabel.text:find('消耗 100 心动值解锁',1,true))
      assert((byKey.unlockLookLabel.text:sub(1,1)=='1')==pc)
    else
      assert(byKey.favorLabel.text:find(target==id and '正在青睐' or '设为青睐',1,true))
      assert((byKey.favorLabel.text:sub(1,1)=='1')==(pc and target~=id))
    end
  end
  count,peak=count+1,math.max(peak,#list)
end

for _,o in ipairs{
  {W=1280,H=720,mobile=true},{W=1024,H=768,mobile=true},{W=1920,H=1080,pad=true},
  {W=1600,H=900,mobile=false},{W=2013.33,H=900,mobile=false}
} do
  for i,id in ipairs(config.QUICK.skillRoles) do
    local guide=mod('core_discovery').new(mod('core_element'),function() return 0 end)
    local book=mod('core_wallpaper').new(guide)
    q.wallpaper,q.panelIndex=book,i
    local function both(score,purchased)
      for _,details in ipairs{false,true} do
        q.profileDetails=details
        inspect(o,id,score,purchased)
      end
    end
    both(0,false)
    book.add(id,99)
    both(99,false)
    book.add(id,1)
    both(100,false)
    assert(book.unlock(id))
    both(0,true)
    assert(book.chooseAvatar(id))
    both(0,true)
    assert(book.choose(id))
    both(0,true)
    assert(book.chooseAvatar('default'))
    both(0,true)
  end
end
assert(count==280)
print('roster: '..count..' layouts, four characters, seven states, peak '..peak..' nodes')
