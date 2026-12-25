-- A working template can be temporarily rejected during a large screen change.
-- The client must not scan unrelated template IDs or attach children to the root.
local dir=(os.getenv('QxqyUiRoot') or '.')..'/lua/qxqy_ui/'
local P,R,layers=dofile(dir..'platform.lua'),dofile(dir..'render.lua'),dofile(dir..'view_layers.lua')
local K=dofile(dir..'view_kit.lua').new{layers=layers}
assert(K.text{key='default'}.bg==0 and K.text{key='plate',bg=0xFFDDEEFF}.bg==0xFFDDEEFF)
local root,calls,count,peak={},0,0,0
local deny,capacity=false,96
local api={}
function api.InstantiateClientUIControl(guid,parent)
  calls=calls+1
  assert(guid==267 or guid==273,'unexpected template scan '..guid)
  if deny or count>=capacity then return nil end
  count=count+1
  peak=math.max(peak,count)
  return {imageColor=0,parent=parent}
end
function api.DestroyClientUIControl(v)
  assert(not v.dead)
  v.dead=true
  count=count-1
end
local p=P.new{game=api,root=root,templates={cell={267},decor={273}},logSink=function()end}
local r=R.new{platform=p,layers=layers,maxInstances=256}
local function sheet(s)
  local items={motion={}}
  for i=1,capacity do items[i]={tpl='cell',key=s..i} end
  return items
end
for i=1,12 do
  r.apply(sheet('frame'..i..'_'))
  assert(count==capacity and p.liveCount()==capacity and r.live()==capacity and not r.stats().incomplete)
end
assert(peak==capacity and p.stats().scanned==0)
-- Warm a second template, so a failed parent cannot leak children of a different type.
r.clear()
local child=p.inst('decor');p.destroy(child)
local nextFrame=sheet('new')
nextFrame[2].tpl='decor'
nextFrame[2].parentKey='new1'
local before=calls
deny=true
r.apply(nextFrame)
assert(calls==before+1 and count==0 and r.stats().incomplete)
assert(p.stats().scanned==0 and p.stats().deferred==1)
deny=false
r.apply(nextFrame)
assert(r.ctl('new2').parent==r.ctl('new1') and not r.stats().incomplete)
assert(calls==before+capacity+1)
r.clear()
assert(count==0 and p.liveCount()==0)
print('render recovery: 12 swaps at capacity, 1 transient failure, 0 scans, correct parent on retry')
