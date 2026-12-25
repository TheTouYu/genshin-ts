-- Native client for the same Lua game as the local HTML edition. This client
-- intentionally offers solo and two-seat pass-and-play, without server signals.
BUILD_TAG = 'v1.0'
MODULE_FP = 'dev'
MODULE_N = '0'
local function module(name)
  local failures={}
  for _,prefix in ipairs({'lua/','default_import_file/lua/',''}) do
    local ok,value=pcall(require,prefix..name)
    if ok and type(value)=='table' then return value end
    failures[#failures+1]=tostring(value)
  end
  error('Missing module '..name..' '..table.concat(failures,'/'))
end
local Theme,Rules,Room=module('game/theme'),module('game/rules'),module('game/room')
local View,App=module('game/view'),module('game/app')
local Platform,Render,Layers=module('ui/platform'),module('ui/render'),module('ui/view_layers')
local P,bg,ui,app,scale
local last={}
local function newRenderer()
  -- Both renderers share the platform counter. Enforce this template's actual
  -- ceiling and record measured peak separately, including HUDs and modals.
  return Render.new{platform=P,layers=Layers,maxInstances=3600,warnAt=1}
end
local function native(j,kind,x,y,w,h,color,a,txt,size)
  local text,hit=kind=='text',kind=='hit'
  local n={key='v'..j,layer='hud',seq=j,tpl=text and 'stext' or hit and 'hit' or 'cell',
    pos={(x-800)*scale,(450-y)*scale},size={w*scale,h*scale}}
  if color<0 then color=color+4294967296.0 end
  if hit then
    n.name='action.'..txt
    n.cursor={'CursorClick'}
    n.on={CursorClick=function() app.input(txt) end}
  elseif text then
    n.font=math.max(10,math.floor(size*scale+.5))
    n.text,n.fcolor,n.bg=txt,color,0
    n.size[2]=math.max(n.size[2],n.font*1.55+6)
  else
    n.image,n.color=kind,color
    -- The shared adapter elides zero. A full turn also resets a previously tilted tile.
    n.rot=a==0 and 360 or -a
  end
  return n
end
local function draw()
  local nextList={}
  local reset=false
  local count,dirty=app.visit(function(j,...)
    local n=native(j,...)
    nextList[#nextList+1]=n
    local prior=last[j]
    if prior and (prior.tpl~=n.tpl or prior.name~=n.name) then reset=true end
  end)
  if dirty then
    if reset then ui.clear() end
    ui.apply(nextList)
    last=nextList
    assert(#ui.issues()==0 and #P.failures()==0 and P.liveCount()<3600,'native UI failure')
    local r=app.r
    print('lantern '..r.phase..' '..r.mode..' lv='..r.level..' turn='..r.turn..
      ' used='..r.boards[1].used..' score='..r.boards[1].score..' nodes='..count..' live='..P.liveCount()..
      ' status='..r.boards[1].status..' medal='..(app.u.medals[r.level] or 0)..
      ' hint='..(app.u.hint or 0)..' fx='..(app.u.pulse or 0))
  else
    ui.spawn(nextList)
  end
end

function OnStart()
  local root=assert(script.object)
  root.showCursor=true
  script:EnableUpdate(true)
  P=Platform.new{game=game,root=root,templates={cell={__GUID_CELL__},stext={__GUID_TEXT__},hit={__GUID_HIT__}}}
  local w,h=P.canvas()
  scale=math.min(w/1600,h/900)
  bg,ui=newRenderer(),newRenderer()
  app=App.new(Theme,Rules,Room,View,{cue=module('ui/cues').new(game)})
  local art=View.landscape(module('game/art'))
  local nodes={}
  for j,n in ipairs(art) do
    nodes[j]=native(j,table.unpack(n))
    nodes[j].key='sky'..j
  end
  bg.apply(nodes)
  assert(#bg.issues()==0,'background controls failed')
  print('lantern boot '..BUILD_TAG..' fp='..MODULE_FP..' modules='..MODULE_N..' art='..#art)
  for k,op in pairs({MoveLeftKeyDown='left',MoveRightKeyDown='right',
    MoveForwardKeyDown='up',MoveBackwardKeyDown='down',JumpKey='enter'}) do
    P.bindKey('Keyboard'..k,function() app.key(op) end)
  end
  draw()
end

function OnUpdate(dt)
  if not app then return end
  app.step(dt or 1/30)
  draw()
end
