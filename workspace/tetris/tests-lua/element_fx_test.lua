-- Exercise the live trim and text factories. view_quick applies the canvas scale once.
local fx=require('lua.tetris.view_element_fx')
local kit=require('lua.tetris.view_kit').new{layers=require('lua.tetris.view_layers')}
local trim=require('lua.tetris.view_quick_trim')
local theme=require('lua.tetris.config').QUICK
local function field(x,y,d,n)
  return {x=x,y=y,d=d,w=n*d,pos=function(col,row)
    return x+(col-.5-n/2)*d,y+(row-.5)*d
  end}
end
local function group(id,b,x,y)
  return {id=id,board=b,skillLeft=0,piece={cells={{row=y,col=x}}}}
end
local function setup(watch,own)
  local me,other=group(1,own,5,6),group(2,3-own,4,4)
  local a={groups={me,other},myGroup=not watch and me or nil,spectator=watch}
  local fields={}
  if watch then
    fields[1],fields[2]=field(473,154,34.5,14),field(1127,154,34.5,14)
  else
    fields[own],fields[3-own]=field(646,145,31.875,16),field(1083,192,21,10)
  end
  return {a=a,own=own,fields=fields,skill=not watch and {x=1366,y=311,r=74} or nil,
    now=1.25,s=watch and 1 or .8}
end
local function frame(v)
  local nodes,n={},0
  local function add(k,node)
    assert(k:match('^efx_') and not nodes[k],k)
    assert(node.w>0 and node.h>0 and node.x>=0 and node.x<=1600 and node.y>=0 and node.y<=900,k)
    assert(node.color>=0 and node.color<=0xffffffff,k)
    n=n+1
    nodes[k]=node
    return node
  end
  function v.rect(k,x,y,w,h,c,circle,layer,rot)
    return add(k,{x=x,y=y,w=w,h=h,color=c,image={s=circle and 'circle' or 'rect'},rot=rot})
  end
  function v.text(k,x,y,w,label,font,c,layer)
    local p=kit.text{key=k,w=w*v.s,font=math.max(11,math.floor(font*v.s)),
      text=label,color=c,layer=layer,align='Middle'}
    assert(layer=='toast' and p.valign=='Middle' and p.size[2]>=p.font*1.45+4,k)
    local _,wide=label:gsub('[\194-\244]','')
    assert(p.size[1]>=p.font*(wide+(#label-3*wide)*.6)+4,k..' too narrow '..label)
    return add(k,{x=x,y=y,w=w,h=font*1.5,color=c,text=label})
  end
  v.T=trim.new(theme,v.rect)
  fx.draw(v)
  for k,p in pairs(nodes) do
    if p.image and type(p.image.s)=='number' then
      assert(p.image.source=='StaticReference' and (p.color&0xffffff)==0xffffff,k)
    end
  end
  return nodes,n
end
local function event(id,b,kind,t)
  return {kind=kind,id=id,board=b,col=7,row=14,el=2,age=t or .25,dur=1,
    fromBoard=3-b,fromCol=7,fromRow=18,amount=1234,icon=103021,label='超载',group=1}
end
local function near(n,x,y)
  return math.abs(n.x-x)<.001 and math.abs(n.y-y)<.001
end
local peak=0
for _,watch in ipairs{true,false} do
  for own=1,2 do
    local v=setup(watch,own)
    local me,foe=table.unpack(v.a.groups)
    local field=v.fields[own]
    assert(select(2,frame(v))==0)
    local c={fx={},seeds={},pursuit={},stop=0}
    v.a.combat=c
    assert(select(2,frame(v))==0)
    v.el=require('lua.tetris.core_element')
    for _,p in ipairs(v.el.EXTRAS) do
      local e=event(1,own,'reaction')
      e.owner,e.icon,e.variant,e.label,e.benefit=own,p.icon,p.variant,p.label,10
      c.fx={e}
      local nodes=frame(v)
      assert(nodes.efx_1_trigger and nodes.efx_1_halo and nodes.efx_1_effect,p.kind)
      assert(nodes.efx_1_name.text==p.label and nodes.efx_1_name.color==0xffffffff)
      local burst=false
      for k in pairs(nodes) do if k:match('^efx_1_burst_') then burst=true end end
      assert(burst,p.kind)
    end
    c.fx={}
    c.boards={{chill=0},{chill=0}}
    c.boards[own].chill=4.2
    local cold,count=frame(v)
    local k='efx_ice'..own..'_'
    assert(cold[k..'veil'] and not cold['efx_ice'..(3-own)..'_veil'] and count<=(watch and 36 or 116),count)
    assert(cold[k..'1c1glint'] and cold[k..'-1c-1b'].image.s=='triangle')
    if watch then assert(not cold[k..'count'])
    else
      assert(cold[k..'count'].text=='冻结 5 秒')
      assert(cold[k..'timer'].fill.amount==4.2/5)
      c.boards[own].chill=.15
      local melting=frame(v)
      assert(melting[k..'1c1b'].h<cold[k..'1c1b'].h and melting[k..'count'].text=='冻结 1 秒')
      c.boards[own].chill=4.2
      for _,v in pairs(cold) do
        assert(v.x-v.w/2>=360 or v.y+v.h/2<=746,'frost over chat')
      end
    end
    c.boards=nil
    c.caster,c.stop,c.stopTotal=2,.62,.65
    local a=frame(v)
    local cast=a.efx_cast
    assert(cast.image.s==103011 and near(cast,v.fields[foe.board].pos(4,4)))
    c.stop=.21
    assert(frame(v).efx_cast.w~=cast.w,'cast must animate even during a stopped clock')
    c.stop=0
    me.skillLeft,foe.skillLeft=9,.001
    local b=frame(v)
    assert(b.efx_v1_stem1 and b.efx_v2_stem1 and not b.efx_cast)
    assert((b.efx_v1_link1~=nil)==not watch and not b.efx_v2_link1)
    me.piece,foe.skillLeft=nil,0
    v.now=v.now+8.9
    b=frame(v)
    assert(b.efx_v1_stem1 and not b.efx_v2_stem1,'between pieces')
    me.skillLeft=0
    assert(select(2,frame(v))==0)
    c.seeds={{board=own,group=1,remaining=9}}
    local seeds,total=frame(v)
    assert(total<=18 and seeds.efx_s1_6 and not seeds.efx_s1_7)
    for i=1,6 do
      local p=seeds['efx_s1_'..i]
      assert(p.image.s=='circle' and p.w==p.h)
    end
    c.seeds[1].remaining=1
    assert(select(2,frame(v))==3)
    c.seeds[1].remaining=0
    c.pursuit={{board=own,group=1,col=3.6,row=7.1}}
    local p=frame(v).efx_dark1
    assert(p.image.s=='rect' and p.w==p.h and near(p,field.pos(3.6,7.1)))
    c.pursuit={}
    for el=1,7 do
      local shot=event(el,own,'shot',0)
      shot.el=el
      c.fx={shot}
      local key='efx_'..el..'_head'
      local launch=frame(v)
      local start=launch[key]
      assert(not launch['efx_'..el..'_tail1'],'zero-length launch trail')
      assert(start.image.s==103007+el and near(start,v.fields[3-own].pos(7,18)))
      shot.age=.5
      local mid=frame(v)
      local half=mid[key]
      local x,y=field.pos(7,14)
      assert(math.abs(half.x-(start.x+x)/2)<.001 and half.y<(start.y+y)/2)
      shot.age=.415
      local before=frame(v)[key]
      assert(near(mid['efx_'..el..'_tail1'],(before.x+half.x)/2,(before.y+half.y)/2),'detached trail')
      shot.age=.9999999
      assert(near(frame(v)[key],x,y))
      assert(frame(v)['efx_'..el..'_tail1'].color>>24==0,'trail lingers after impact')
      shot.age=shot.dur
      assert(select(2,frame(v))==0)
    end
    c.fx={event(9,own,'seed',.9999999)}
    c.fx[1].fromCol,c.fx[1].fromRow=nil,nil
    local seed=frame(v).efx_9_head
    assert(seed.image.s=='circle' and near(seed,field.pos(7,14)))
    for i,id in ipairs{103027,103024,103028,103025,103021,103029,103030,103031,103032,
                        103016,103017,103018,103019,103015,103020,103022,103026} do
      local e=event(8,own,'reaction')
      e.icon,e.label=id,'蔓激化'
      e.col,e.row=i%2==0 and 1 or 10,i%3==1 and 1 or 20
      c.fx={e}
      local reaction=frame(v)
      assert(reaction.efx_8_icon.image.s==id and reaction.efx_8_name.text==e.label)
      assert(near(reaction.efx_8_flash,field.pos(e.col,e.row)))
      local label=reaction.efx_8_name
      assert(math.abs(label.x-field.x)+label.w/2<=field.w/2 and label.y>field.y)
    end
    local impact=event(1,own,'reaction',0)
    impact.icon,impact.label=103022,'冻结'
    c.fx={impact}
    local cold=frame(v)
    impact.age=.14
    local ring=frame(v)
    assert(ring.efx_1_glow.w>cold.efx_1_glow.w and ring.efx_1_glow.color<cold.efx_1_glow.color)
    assert(ring.efx_1_icon.w>cold.efx_1_icon.w)
    impact.icon,impact.label=103021,'超载'
    assert((frame(v).efx_1_flash.color&0xffffff)~=(ring.efx_1_flash.color&0xffffff))
    impact.age=.5
    assert(not frame(v).efx_1_glow and frame(v).efx_1_name.text=='超载')
    -- 触发点只收回指本次反应的实扣；受击盘仍显示所有同拍同属性的总和。
    local start=event(1,own,'reaction',.48)
    start.icon,start.label,start.variant=103026,'烈绽放',2
    local contact,clear=event(2,3-own,'hit',.48),event(3,3-own,'hit',.48)
    contact.origin,contact.amount,clear.amount=1,14,10
    c.fx={start,contact,clear}
    assert(frame(v).efx_1_localValue.text=='-14')
    for i=4,6 do
      local shot=event(i,3-own,'hit',.12)
      shot.origin,shot.amount=1,26
      c.fx[i]=shot
    end
    local post=frame(v)
    local val=post.efx_1_localValue
    assert(val.text=='-92' and val.h>post.efx_6_value.h)
    assert(math.abs(val.x-field.x)+val.w/2<=field.w/2 and val.y>=field.y)
    local x,y=field.pos(start.col,start.row)
    assert(math.abs(val.x-x)<3*field.d and math.abs(val.y-y)<2*field.d)
    start.variant=1
    assert(frame(v).efx_1_localValue.color~=val.color)
    c.fx={start,contact}
    contact.amount,contact.blocked=0,7
    assert(frame(v).efx_1_localValue.text=='盾 -7')
    contact.amount,contact.blocked=8,3
    assert(frame(v).efx_1_localValue.text=='-8')
    contact.kind,contact.board='score',own
    assert(frame(v).efx_1_localValue.text=='+8')
    start.gift=true
    assert(not frame(v).efx_1_localValue)
    c.fx={contact}
    assert(not frame(v).efx_1_localValue)
    c.fx={event(1,own,'hit'),event(2,own,'heal'),event(3,own,'rescue'),event(4,own,'reaction')}
    c.fx[4].row=1
    local feedback=frame(v)
    assert(feedback.efx_1_value.text=='-1234' and feedback.efx_2_value.text=='+1234')
    assert(feedback.efx_3_save.text:match('触顶'))
    local a,b,d=feedback.efx_1_value,feedback.efx_3_save,feedback.efx_4_name
    assert(b.y-a.y>=(a.h+b.h)/2 and d.y-b.y>=(b.h+d.h)/2,'overlapping feedback rows')
    c.boards={{hp=1000},{hp=1000}}
    c.fx[3].rows,c.fx[3].amount=4,350
    local saved=frame(v)
    assert(saved.efx_3_save.text=='触顶 -350' and saved.efx_3_sweep)
    assert(saved.efx_3_sweep.y==field.y+3.5*.75*field.d)
    c.boards[own].hp=0
    local lost=frame(v)
    assert(lost.efx_3_save and not lost.efx_3_sweep)
    c.fx={event(1,own,'hit'),event(2,own,'hit'),event(3,own,'hit'),event(4,own,'hit',.1)}
    c.fx[1].amount,c.fx[2].amount,c.fx[3].amount,c.fx[4].amount=12,21,0,0
    local hit=frame(v)
    assert(hit.efx_2_value.text=='-33' and not hit.efx_1_value and c.fx[2].amount==21)
    c.fx[3].age,c.fx[3].amount=.1,9
    assert(frame(v).efx_3_value.text=='-9','different frames must not accumulate')
    local swirl,extra=event(1,own,'reaction'),event(2,own,'reaction')
    swirl.icon,swirl.label=103029,'扩散'
    extra.icon,extra.label,extra.secondary,extra.col=103025,'激化',true,8
    c.fx={swirl,extra}
    local chain=frame(v)
    assert(chain.efx_1_name.text=='扩散' and chain.efx_2_name.text=='激化' and chain.efx_2_icon.image.s==103025)
    assert(chain.efx_1_icon.x<chain.efx_2_icon.x and chain.efx_2_then)
    -- A marked end cell alone cannot predict where the horizontal piece ends.
    me.piece={cells={{col=4,row=12},{col=5,row=12},{col=6,row=12},{col=7,row=12}}}
    local mark=frame(v).efx_1_icon
    for _,cell in ipairs(me.piece.cells) do
      local x,y=field.pos(cell.col,cell.row)
      assert(math.abs(mark.x-x)>(mark.w+field.d)/2 or math.abs(mark.y-y)>(mark.h+field.d)/2)
    end
    local charge=event(5,own,'reaction')
    charge.icon,charge.el,charge.owner,charge.label,charge.benefit=103020,1,own,'感电',6
    v.headers={[1]={x=437,y=61},[2]={x=1180,y=61}}
    c.fx={charge}
    for _,dt in ipairs{0,.21,.35,.41,.50} do
      charge.age=dt
      local evt=frame(v)
      assert(evt.efx_5_volt1spark.image.s==103008 and evt.efx_5_volt3gem)
      if not watch then
        local other=v.fields[3-own]
        for z=1,3 do
          local node=evt['efx_5_volt'..z..'gem']
          if math.abs(node.x-other.x)<other.w*.5 then
            assert(node.y>other.y+20*other.d,'particles over moving piece')
          end
        end
      end
    end
    charge.age=.73
    assert(frame(v).efx_5_voltland and not frame(v).efx_5_volt1spark)
    local fire,electro=event(1,own,'hit'),event(2,own,'hit')
    fire.amount,electro.amount,electro.el=12,22,1
    electro.blocked=65
    c.fx={fire,electro}
    local numbers=frame(v)
    assert(numbers.efx_1_value.text=='-12' and numbers.efx_2_value.text=='-22')
    assert(numbers.efx_1_value.color~=numbers.efx_2_value.color and numbers.efx_2_guardvalue.text=='盾 -65')
    assert(numbers.efx_1_value.y~=numbers.efx_2_value.y)
    c.fx={event(8,3-own,'reaction'),event(9,3-own,'reaction'),event(10,3-own,'reaction')}
    for i,name in ipairs{'扩散','蔓激化','超绽放'} do c.fx[i].label=name end
    local many=frame(v)
    for i=8,10 do
      local n=many['efx_'..i..'_name']
      local f=v.fields[3-own]
      assert(n and math.abs(n.x-f.x)+n.w/2<=f.w/2+.001,'three reactions on mirror')
    end
    c.fx={event(1,own,'hit',-1),event(2,3-own,'seed',2),event(3,own,'unknown')}
    assert(select(2,frame(v))==0)
    -- Force all eight groups active and more feedback than one frame can read.
    c.boards[own].hp=650
    for i=1,8 do
      local b=i%2==1 and own or 3-own
      local g=group(i,b,i,4)
      g.skillLeft=1
      v.a.groups[i]=g
      if i==1 and not watch then v.a.myGroup=g end
      c.seeds[i]={board=b,group=i,remaining=10}
      c.pursuit[i]={board=b,group=i,col=i,row=12.25}
    end
    c.stop,c.caster=.32,1
    c.fx={}
    for i=1,40 do
      for _,kind in ipairs{'shot','seed','reaction','heal','hit','rescue'} do
        c.fx[#c.fx+1]=event(#c.fx+1,1+i%2,kind)
      end
    end
    local busy,count=frame(v)
    peak=math.max(peak,count)
    assert(count<=300 and busy.efx_cast and busy.efx_v8_stem1 and busy.efx_dark8,count)
    -- A burst of all seeds costs more than a mix of shots and seeds.
    for _,e in ipairs(c.fx) do if e.kind=='shot' then e.kind='seed' end end
    local _,worst=frame(v)
    peak=math.max(peak,worst)
    assert(worst<=300,worst)
    for _,kind in ipairs{'shard','arc','ember','sprout','shot'} do
      for _,e in ipairs(c.fx) do
        if e.kind=='seed' or e.lane then e.kind=kind;e.lane=0 end
      end
      local _,busy=frame(v)
      peak=math.max(peak,busy)
      assert(busy<=300,kind..' peak '..busy)
    end
  end
end
local volley=setup(true,1)
local events={}
volley.a.combat={fx=events}
for i=1,2 do
  volley.fields[i]=field(i==1 and 473 or 1127,154,30.75,16)
  for col=1,16 do
    local shot=event(#events+1,i,'shot',.9999999)
    shot.col,shot.fromCol=col,col
    events[#events+1]=shot
  end
end
local volleyNodes=frame(volley)
for _,shot in ipairs(events) do
  local p=volleyNodes['efx_'..shot.id..'_head']
  assert(p.image.s==103009 and near(p,volley.fields[shot.board].pos(shot.col,shot.row)))
  assert(p.w<volley.fields[shot.board].d,'neighboring shots overlap')
  shot.age=.5
end
local crossing=frame(volley)
assert(math.abs(crossing.efx_1_head.y-crossing.efx_17_head.y)>crossing.efx_1_head.h)
print('element FX: player / mirrored / spectator, 7 shots, 17 reaction icons + growth/debris/arc, idle 0, stress peak '..peak..' PASS')
