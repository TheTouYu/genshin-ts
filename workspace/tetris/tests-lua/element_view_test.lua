local function mod(n) return dofile('lua/tetris/'..n..'.lua') end
local cfg,E=mod('config'),mod('core_element')
local function spec()
  return {pieces=mod('core_pieces').new{shapes=cfg.SHAPES,cols=10},boardModule=mod('core_board'),
    arenaBoard=mod('core_arena_board'),rngModule=mod('core_rng'),skill=mod('core_mp_skill'),
    num=cfg.NUM,bag=cfg.BAG,garbageColor=cfg.COL_GRAY,combat=E,seed=347}
end
local function start(opts)
  local a=mod('core_arena').new(spec())
  assert(a:begin(opts or {id=1,round=1,mode=1,host=1,players={1,2},stage='RUN'}))
  return a,a._active,a._active.combat
end
local function piece(a,gid,name,x,y,rot)
  local s=a._active
  local p=a._board.makePiece(name,x,y,rot)
  s.groups[gid].piece=p
  s.boards[s.groups[gid].board].pieces[gid]=p
  return p
end
local function put(c,bi,r,x,el,t)
  c.fields[bi].cells[r][x]=cfg.SHAPES.S.color
  if el then return E.put(c,bi,r,x,el,t) end
end
local function fx(c,k)
  local o={}
  for _,e in ipairs(c.fx) do if e.kind==k then o[#o+1]=e end end
  return o
end
local p=mod('platform').new{mock=true,canvas={1280,720},templates={cell={kind='image'}}}
local r=mod('render').new{platform=p,layers=mod('view_layers')}
local function draw(id,source)
  r.apply{{key='el',name='el',tpl='cell',layer='card',pos={0,0},size={24,24},image={s=id,source=source}}}
  return r.ctl('el')
end
for id=103001,103032 do
  local v=draw(id,'StaticReference')
  assert(v.imageId==id and v.imageSource=='StaticReference')
end
assert(draw(103009,'Prefab').imageSource=='Prefab')
assert(draw(103009,'StaticReference').imageSource=='StaticReference')
assert(draw('rect').imageId==100001)
local render=mod('view_quick').new{config=cfg,kit={text=function(o)return o end},load=mod}
for name,el in pairs(E.ELEMENT) do
  local a,s,c=start()
  piece(a,1,name,4,1,0)
  put(c,1,20,2,el,12);put(c,1,20,3,el,6);put(c,1,20,4,el,.1);put(c,1,20,5)
  local z=a:snapshot()
  z.single,z.myBoard,z.myGroup=true,1,z.groups[1]
  z.padActions={'hard','left','rot','soft','right','hold','skill'}
  z.colorOf=function(t)return t end
  z.groups[1].nextName,z.groups[1].holdName=name,name
  z.groups[1].nextAura,z.groups[1].holdAura=el,el
  local nodes=render({page='soloPlay',arena=z},{W=1280,H=720,mobile=true})
  local t={}
  for _,n in ipairs(nodes) do assert(not t[n.key],n.key);t[n.key]=n end
  for _,key in ipairs{'g1_el','g1_aim','savetetel','previewtetel','b1mark2_20','b1mark3_20','b1mark4_20'} do
    assert(t[key] and t[key].image.s==103007+el,key)
  end
  assert(t.g1_el.parentKey=='g1_shiftPiece' and t.g1_aim.parentKey=='g1_shiftGhost')
  assert(t.b1c2_20.color==t.b1c5_20.color and not t.b1mark5_20)
  assert(t.b1mark2_20.color>t.b1mark3_20.color and t.b1mark3_20.color>t.b1mark4_20.color)
  assert(t.usheart.image.s==103102 and t.themheart.image.s==103102)
  local runes=el | (2<<4) | (12<<12)
  z.myGroup.piece.aura,z.myGroup.nextAura,z.myGroup.holdAura=runes,runes,runes
  local marks={}
  for _,v in ipairs(render({page='soloPlay',arena=z},{W=1280,H=720,mobile=true})) do marks[v.key]=v end
  for _,k in ipairs{'g1_el','g1_aim','savetetel','previewtetel'} do
    assert(marks[k..'2'].image.s==103009 and not marks[k..'3'] and marks[k..'4'].image.s==103020)
  end
end
do
  local a,s,c=start()
  for x=1,8 do put(c,1,20,x) end
  E.put(c,1,20,1,4,18,false,false,'core')
  E.put(c,1,20,2,3,20,false,false,'frozen')
  E.put(c,1,20,3,2,20,false,false,'burn')
  E.put(c,1,20,4,4,20,true)
  E.put(c,1,20,5,6,22,false,true)
  E.put(c,1,20,6,6,2,false,true)
  local z=a:snapshot()
  z.single,z.myBoard,z.myGroup=true,1,z.groups[1]
  z.padActions={'hard','left','rot','soft','right','hold','skill'}
  z.colorOf=function(t)return t end
  z.myGroup.nextName='T'
  local b=z.combat.boards[1]
  local function painted(width,height,mobile)
    local t={}
    for _,n in ipairs(render({page='soloPlay',arena=z},{W=width or 1280,H=height or 720,mobile=mobile~=false})) do
      assert(not t[n.key],n.key);t[n.key]=n
    end
    return t
  end
  b.chill=3;local t=painted()
  for _,k in ipairs{'left','right','hard','soft','rot','hold','slot1'} do
    assert(t['quick.'..k] and t['efx_key_'..k..'_crystal'].image.s==103010,k)
  end
  assert(t['quick.skill'] and not t.efx_key_skill_crystal and not t.efx_key_back_crystal)
  assert(not t.efx_key_hold2_crystal and not t.efx_key_slot2_crystal)
  z.myGroup.hold2Name='O'
  for _,size in ipairs{{2400,1080},{1024,768},{1280,720}} do
    local w,h=table.unpack(size)
    local pc=painted(w,h,false)
    assert(pc.efx_key_hold2_crystal and pc.efx_key_slot2_crystal and pc.key_hardLetter)
    assert(pc.polarSky.layer=='frame' and pc.polarSky.size[1]>w and pc.polarSky.size[2]>h)
    assert(pc.polarSky.color>>24>0 and pc.polarSky.color>>24<=40)
    -- 色调与边缘渐变贯穿全屏，不能为聊天区挖出一块不同颜色的矩形。
    for j=1,7 do
      assert(pc['polarX-1'..j].size[2]>h and pc['polarY1'..j].size[1]>w)
    end
    local scale=math.min(w/1600,h/900)
    for k,n in pairs(pc) do
      if k:match('^efx_ice1_') and n.pos and n.size then
        assert(n.pos[1]-n.size[1]/2>=-w/2+360*scale or n.pos[2]-n.size[2]/2>=-h/2+154*scale,k)
      end
    end
  end
  z.padActions={'rot','hold','skill'}
  local pair=painted()
  assert(pair.efx_key_rot_crystal and not pair.efx_key_left_crystal and not pair.efx_key_hard_crystal)
  z.padActions={'hard','left','rot','soft','right','hold','skill'}
  assert(t.usiced and t.usfrozen and not t.usscore and t.g1_1frost and t.g1_piece1)
  assert(t.b1mark1_20.image.s==103026 and t.b1mark2_20.image.s==103022)
  assert(t.b1mark3_20.image.s==103015 and t.b1mark4_20.image.s==103025)
  assert(t.b1mark5_20.color>t.b1mark6_20.color)
  z.myGroup.piece=nil;t=painted()
  assert(t.efx_key_left_crystal and t.polarSky.color>>24>0)
  assert(t.previewshine and t.usiced and not t.g1_piece1 and not t.b1clue1_1)
  b.chill,b.ward=0,4;t=painted()
  assert(t.polarSky.color>>24==0 and t.polarX11.color>>24==0)
  for k in pairs(t) do assert(not k:match('^efx_key_') and not k:match('^efx_ice1_'),k) end
  assert(t.usward and t.usscore and t.previewshine and not t.usiced)
  b.superconduct=5;t=painted()
  assert(t.uswardText.text=='减冻 4秒' and t.uscrackText.text=='物伤+50%')
  assert(t.uscrackText.x-t.uscrackText.w/2>t.uswardText.x+t.uswardText.w/2)
  b.ward=0;t=painted()
  assert(not t.usward and t.uscrackText.text=='物理易伤50%' and t.uscrackText.w>=99)
  local clues=0;for name in pairs(t) do if name:match('^b1clue') then clues=clues+1 end end
  assert(clues==6 and t.b1clue1_1)
end
print('element_view: native 32 ID readback, source cache, 7 marks, active and preview anchors, fixed pastel OK')
