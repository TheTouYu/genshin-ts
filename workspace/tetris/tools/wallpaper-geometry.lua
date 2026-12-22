-- Run from an isolated study folder via wallpaper-stage.mjs --geometry-only.
-- Keep the production tests for visibility, cache ownership, mount capacity,
-- transforms, safe ranges and reset. Only the study's blink schedule differs.
local file=assert(io.open(assert(arg[1]),'r'))
local test=file:read('*a'):gsub('\r\n','\n')
file:close()
local function adapt(old,new)
  local i,j=test:find(old,1,true)
  assert(i and not test:find(old,j+1,true),'review production companion test: '..old)
  test=test:sub(1,i-1)..new..test:sub(j+1)
end
adapt('8*fps','12*fps')
adapt('pose(scene,t+8)','pose(scene,t+12)')
adapt('#left==2 and pose(scene,2).blinkL','#left==3 and pose(scene,2.44).blinkL and pose(scene,9.86).blinkL')
adapt('local beat=pose(scene,4.6)','local beat=pose(scene,9.7)')
adapt('pose(scene,1).blinkR','pose(scene,3.2).blinkR')
adapt('right[1]<right[2]','math.max(right[1],right[2])<=math.ceil(.16*fps)')

-- Traverse the actual painted ellipses, not just the midpoint between eyes.
-- Matrix order follows the control hierarchy: local rotation then mount scale,
-- rotation and translation. Convert the result to 1600 x 900 design units.
local function bounds(p,node,s)
  local a=math.rad(p[3])
  local c,d=math.cos(a),math.sin(a)
  local u,v=node.pos[1]*p[4],node.pos[2]*p[5]
  local x=800+(p[1]+u*c-v*d)/s
  local y=450-(p[2]+u*d+v*c)/s
  local b=math.rad(node.rot)
  local f,g=math.cos(b),math.sin(b)
  local w,h=node.size[1]/(2*s),node.size[2]/(2*s)
  local rx=math.sqrt((w*(c*p[4]*f-d*p[5]*g))^2+(h*(c*p[4]*g+d*p[5]*f))^2)
  local ry=math.sqrt((w*(d*p[4]*f+c*p[5]*g))^2+(h*(c*p[5]*f-d*p[4]*g))^2)
  return x,y,rx,ry
end

local failures,stats={},{}
local function checkEyes(key,o,t,parts,ink,s,region,bottom,left,right)
  local ref=key..' '..o.W..'x'..o.H
  local report=stats[ref]
  if not report then report={count=0};stats[ref]=report end
  report.count=report.count+1
  for i,side in ipairs{'L','R'} do
    local p=i==1 and left or right
    local x,y=800+p[1]/s,450-p[2]/s
    local range=report[side] or {x,x,y,y}
    report[side]=range
    range[1],range[2]=math.min(range[1],x),math.max(range[2],x)
    range[3],range[4]=math.min(range[3],y),math.max(range[4],y)
    local function verify(ok,what,u,v)
      if ok then return end
      local label=ref..' '..side..' '..what
      if not failures[label] then
        failures[label]=string.format('%s at %.2fs (%.2f,%.2f)',label,t,u or x,v or y)
      end
    end
    verify(x>region[i*2-1] and x<region[i*2],'lateral clearance')
    verify(y>region[5] and y<bottom,'vertical clearance')
    local edge=800-o.W/(2*s)
    local top=450-o.H/(2*s)
    for _,group in ipairs{'lash','look','blink'} do
      local name=group..side
      if parts[name] then
        local strokes=ink[name]
        local split=#strokes/2
        assert(split%1==0 and split>0,name..' paired strokes')
        local firstX=bounds(parts[name],strokes[1],s)
        local lastX=bounds(parts[name],strokes[1+split],s)
        verify(firstX<lastX,'eye order '..name,firstX,lastX)
        for _,node in ipairs(strokes) do
          local u,v,rx,ry=bounds(parts[name],node,s)
          local l,r,a,b=u-rx,u+rx,v-ry,v+ry
          verify(l>edge and r<1600-edge and a>top and b<900-top,'viewport '..name,u,v)
          if key=='pair' or key=='versus' then
            local cx=key=='pair' and 241 or 191
            local ox=key=='pair' and 1221 or 1117
            local boardHalf=key=='pair' and 176 or 187.5
            verify(r<cx-80 or l>cx+80 or a>451 or b<333,'preview '..name,u,v)
            for _,pt in ipairs{{cx,524,48},{1496,563,63}} do
              local dx=math.max(0,math.abs(u-pt[1])-rx)
              local dy=math.max(0,math.abs(v-pt[2])-ry)
              verify(dx*dx+dy*dy>pt[3]^2,'skill '..name,u,v)
            end
            verify(r<ox-boardHalf-4 or l>ox+boardHalf+4,'opposing board '..name,u,v)
            local compact=top==0
            local button=o.mobile and (compact and 657 or 765)-67 or (compact and 635 or 751)-59
            verify(l>370 or b<button,'input row '..name,u,v)
          elseif key=='vote' then
            verify(r<233 or l>1367 or a>572,'vote card '..name,u,v)
          elseif key=='solo' then
            verify(r<603 or l>997,'solo board '..name,u,v)
          else
            verify(a>623,'small board '..name,u,v)
          end
        end
      end
    end
  end
end

-- Collect every failing layout before raising, without widening either axis.
adapt([[    assert(x>region[1] and x<region[2] and u>region[3] and u<region[4],key..' lateral clearance')
    assert(math.min(y,v)>region[5] and math.max(y,v)<bottom,key..' vertical clearance')]],
  '    checkEyes(key,o,t,p,ink,scale,region,bottom,l,r)')
local env=setmetatable({checkEyes=checkEyes},{__index=_G})
assert(load(test,'@wallpaper companion geometry','t',env))()
local keys={}
for key in pairs(stats) do keys[#keys+1]=key end
table.sort(keys)
assert(#keys==18)
local fps=require('lua.tetris.config').QUICK.actors.fps
local function summary(q)
  return string.format('x %.1f..%.1f  y %.1f..%.1f',q[1],q[2],q[3],q[4])
end
for _,key in ipairs(keys) do
  local q=stats[key]
  assert(q.count==12*fps)
  print(key,'L '..summary(q.L),'R '..summary(q.R))
end
local errors={}
for _,msg in pairs(failures) do errors[#errors+1]=msg end
table.sort(errors)
assert(#errors==0,table.concat(errors,'\n'))
