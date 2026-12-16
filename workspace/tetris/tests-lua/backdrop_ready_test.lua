-- 真实 main 闭包的开始键回归；独立窗口尺寸验证底色（不拿父画布冒充 viewport）。
local P = dofile('lua/tetris/platform.lua').new{mock=true,
  templates={cell={kind='image'}}}
local c = P.inst('cell', P.root)
for _, dims in ipairs{{3080,900,3200,900},{2030,900,2150,900},
  {1600,900,1600,900},{1280,960,1280,960}} do
  local w,h,vw,vh = table.unpack(dims)
  assert(w*1.02 < vw or w == vw, '旧 1% 出血必须重现超宽屏缺口')
  assert(P.fillBackdrop(c,w,h))
  assert(c.sizeDeltaX >= vw and c.sizeDeltaY >= vh, '底色四边覆盖独立窗口')
end
local bad = setmetatable({}, {__index=c})
bad.SetPivot=function() end
bad.pivotX=0
assert(not P.fillBackdrop(bad,3080,900), 'pivot 写入失败不得假绿')
local json=assert(loadfile('tests-lua/json.lua'))('module')
local f=assert(io.open('tetris.save.json','r')); local save=json.decode(f:read('*a')); f:close()
local shim=dofile('tests-lua/engine_shim.lua')
-- A solo client opens More, enters the AI challenge, then plays the first piece.
-- Team readiness is tested with real pair clicks by v14-entry --quick.
local function ready(key)
  local e=shim.new{save=save,project_root='.',source_mode=os.getenv('TETRIS_TEST_SOURCE') or 'repo'}
  e.canvas.w,e.canvas.h=3080,900
  assert(not e:load_main())
  local function step(n) for i=1,n do e:step(1/60) end end
  local function tap(k)
    e:key('KeyboardCraftspersonKey'..k..'Down') step(2)
    e:key('KeyboardCraftspersonKey'..k..'Up') step(2)
  end
  local function seen(s) return table.concat(e.log_texts,'\n'):find(s,1,true) end
  step(100)
  assert(seen('wash=bleed:112.50'), '生产接线必须保留出血量返回值')
  tap(2)
  assert(seen('session screen=direct.more'),'More')
  tap(41)
  e:key(key) step(4)
  assert(seen('session screen=direct.single') and not seen('p2 inst ai-battle'),'单键不能略过首块')
  -- Reset x at left edge before solving so each initial input gets the same exercise.
  if key~='KeyboardMoveForwardKeyDown' then tap(36) end
  for i=1,6 do tap(38) end
  for i=1,5 do tap(39) end
  tap(41)
  assert(seen('session screen=direct.single.clear'),'必须先消行')
  step(50)
  assert(seen('session screen=direct.soloPlay') and seen('p2 inst ai-battle'),'正式 AI 局')
  assert(#e.errors==0,'AI 开局无错误')
end
for _,key in ipairs{'KeyboardCraftspersonKey38Down','KeyboardMoveForwardKeyDown','KeyboardJumpKeyDown'} do
  ready(key)
end
print('PASS backdrop geometry + AI three key groups + first-piece clearance')
