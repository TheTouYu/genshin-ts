local ROOT='.'; local function load(p) return assert(loadfile(ROOT..'/'..p))() end
local CFG=load('lua/tetris/config.lua'); local LAY=load('lua/tetris/view_layers.lua')
local KIT=load('lua/tetris/view_kit.lua'); local MP=load('lua/tetris/view_mpplay.lua')
local S=MP.new{config=CFG,layers=LAY,kit=KIT.new{layers=LAY},copy=CFG.COPY}
local cases={
 {'host',{role=1,solo=false,myNo=1,myReady=false,readyCount=0,total=2},{} },
 {'mirror-ready',{role=0,myNo=2,myReady=true,readyCount=1,total=2},{}},
 {'solo',{role=0,solo=true,myNo=1,myReady=false,readyCount=0,total=2},{}},
 {'focus',{role=1,myNo=1,myReady=false,readyCount=0,total=2},{focus='mp.ready'}},
 {'spec',{role=0,spectator=true,myReady=false,readyCount=0,total=2},{}},
}
for _,cs in ipairs(cases) do
 for _,cv in ipairs({{1600,900},{1280,720},{2100,900}}) do
  for _,dev in ipairs({'pc','mobile'}) do
   local nodes=S.gate(cs[2],{canvas={cv[1],cv[2]},device=dev})
   local iss=S.lint(nodes,{canvas={cv[1],cv[2]}})
   if #iss>0 then print('LINT '..cs[1]..' '..cv[1]..'x'..cv[2]..' '..dev..' '..iss[1].code..' '..tostring(iss[1].key)..' '..tostring(iss[1].msg)) end
   if #nodes>40 then print('BUDGET '..cs[1]..' '..#nodes) end
  end
 end
 print('CASE '..cs[1]..' nodes='..#S.gate(cs[2],{canvas={1600,900},device='pc'}))
end
print('GATE LINT DONE')