-- Whole rectangles and actual keycap extensions, in scaled native coordinates.
local function loadMod(name) return require('lua.tetris.'..name) end
local cfg=loadMod('config')
local kit={text=function(v) return v end}
local render=loadMod('view_quick').new{config=cfg,kit=kit,load=loadMod}
local count=0
local all={'left','right','hold','rot','soft','hard','skill'}
local cases={
  {'solo',10,0,all},{'challenge',10,10,all},
  {'duo move',15,10,{'left','right','soft','hard'},'action'},
  {'duo rotate',15,10,{'rot','hold','skill'},'rotate'},
  {'pvp full',12,12,all},{'pvp pair',12,12,{'rot','hold','skill'},'rotate'},
  {'pvp move',12,12,{'left','right','soft','hard'},'action'},
  {'coop full',16,10,all,'rotate'},{'coop takeover',16,10,all,'action'},
  {'watch',14,14,{}}
}
for _,canvas in ipairs{{1280,720},{1920,1080},{2400,1080},{1024,768}} do
 for _,mobile in ipairs{true,false} do
  for _,case in ipairs(cases) do
    local title,cols,other,actions,role=table.unpack(case)
    local solo=title=='solo' or title=='challenge'
    local g={id=1,board=1,charge=8,holdName='T',nextName='O'}
    local a={single=solo,myBoard=1,spectator=title=='watch',mode=cols==other and 1 or 0,
      myGroup=g,groups={g},teams={{score=123},{score=456}},
      boards={{cols=cols,cells={}}},padActions=actions}
    if other>0 then a.boards[2]={cols=other,cells={}} end
    local q={page=solo and 'soloPlay' or 'arena',arena=a,self=1,
      m={me={mate=role and 2 or 0,role=role},players={},mode=a.mode},
      faces={1,2},name=function() return '小青' end}
    local W,H=canvas[1],canvas[2]
    local nodes=render(q,{W=W,H=H,mobile=mobile})
    local byKey,boxes={},{}
    for _,n in ipairs(nodes) do
      assert(not byKey[n.key],title..' duplicate '..n.key)
      byKey[n.key]=n
    end
    local function add(k,x,y,w,h)
      local b={k,x-w/2,y-h/2,x+w/2,y+h/2}
      assert(b[2]>=-W/2 and b[4]<=W/2 and b[3]>=-H/2 and b[5]<=H/2,k..' offscreen')
      for _,r in ipairs(boxes) do
        assert(math.max(b[2],r[2])>=math.min(b[4],r[4]) or math.max(b[3],r[3])>=math.min(b[5],r[5]),
          title..' '..k..' overlaps '..r[1])
      end
      boxes[#boxes+1]=b
    end
    local function frame(k)
      local x,y=byKey[k..'outb'],byKey[k..'outa']
      assert(x and y,title..' '..k)
      add(k,x.pos[1],y.pos[2],x.size[1],y.size[2])
    end
    frame('b1')
    if other>0 then frame('b2') end
    if not a.spectator then frame('preview') end
    if byKey['quick.hold'] then frame('save') end
    for action,key in pairs(cfg.QUICK.keys) do
      local hit=byKey['quick.'..action]
      local cap=byKey['key_'..action..'Letter']
      assert((cap~=nil)==(not mobile and hit~=nil),title..' binding '..action)
      if hit then
        local x,y=hit.pos[1],hit.pos[2]
        local lo,hi=y-hit.size[2]/2,y+hit.size[2]/2
        if cap then
          assert(cap.text==key)
          local n=byKey['key_'..action..'outa']
          lo=math.min(lo,n.pos[2]-n.size[2]/2)
        end
        add(action,x,(lo+hi)/2,hit.size[1],hi-lo)
      end
    end
    count=count+1
  end
 end
end
-- A full meter, a rejected cast or another player's takeover must not start the effect.
local bloom=loadMod('view_quick_bloom')
local g={id=1,charge=40,skillDuration=10,skillLeft=0}
local q={arena={myGroup=g}}
bloom.tick(q,'arena',.03)
assert(not q.bloom)
g.skillLeft=10
bloom.tick(q,'arena',.03)
assert(q.bloom and q.bloom.left==10)
g.skillLeft=0
bloom.tick(q,'arena',.03)
assert(not q.bloom)
q.arena.spectator,g.skillLeft=true,10
bloom.tick(q,'arena',.03)
assert(not q.bloom)
print('quick layout '..count..' views, keycaps, collisions and cast transitions PASS')
