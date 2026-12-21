-- The engine's UI canvas can be smaller than the visible window. Measure the
-- backdrop and native chat anchor independently, including after panel fitting.
local function loadMod(name) return require('lua.tetris.'..name) end
local draw=loadMod('view_quick').new{
  config=loadMod('config'),load=loadMod,artRender={sheet=true},kit={text=function(n)return n end}
}
local function near(x,y) assert(math.abs(x-y)<.001,x..' vs '..y) end
local cases={
  -- canvas W/H, window W/H, touch, expected chat centre and size on canvas
  {2013.3332519531,899.99975585938,2560,1080,false,49,34,32}, -- f23 3769-3774
  {3080,900,3200,900,false,49,34,32},
  {1600,900,1600,900,false,49,34,32},
  {1280,720,1280,720,true,49,60,32},
  {1560,720,1560,720,true,49,60,32},
  {1280,960,1280,960,true,49,60,32},
  {2400,1080,2400,1080,true,73.5,90,48}
}
for _,v in ipairs(cases) do
  local w,h,ww,wh,mobile,x,y,side=table.unpack(v)
  local q,o={page='home',count=1,loadRatio=.6},{W=w,H=h,mobile=mobile}
  local function cover(n,key,opaque)
    assert(n.key==key and not n.on,key)
    if opaque then assert(n.color>>24==255,key) end
    for axis,span in ipairs{ww,wh} do
      local reach=n.size[axis]/2-math.abs(n.pos[axis])
      assert(reach*wh/h>span/2,key..' exposes an edge at '..w..' x '..h)
    end
  end
  cover(draw(q,o,nil,nil,'loading')[1],'dawn',true)
  cover(draw(q,o,nil,nil,'scene')[1],'wash',true)
  local opening=draw(q,o,nil,nil,'opening')
  cover(opening[#opening],'mist')
  cover(draw(q,o,nil,nil,'mist')[1],'mist')
  for _,page in ipairs{'home','more'} do
    q.page=page
    local plate,icon
    for i,n in ipairs(draw(q,o)) do
      assert(n.key~='chatCue')
      if n.key=='chatPlate' or n.key=='chatIcon' then
        assert(n.layer=='touch' and n.tpl=='cell' and not n.on and not n.parentKey)
        near(n.pos[1]+w/2,x)
        near(n.pos[2]+h/2,y)
        near(n.size[1],n.size[2])
        if n.key=='chatPlate' then
          assert(not plate and n.size[1]>side)
          plate=i
        else
          assert(plate and i>plate and not icon and n.image.s==100160)
          near(n.size[1],side)
          icon=i
        end
      end
    end
    assert(plate and icon)
  end
end
print('viewport: '..#cases..' canvases, loading, landscape, veils, native chat anchors')
