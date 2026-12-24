-- All keyboard, pointer and repeat paths acknowledge the engine's actual result.
local C=require('lua/tetris/ad_chapter')
local A={}
local moves={left='左移',right='右移',soft='加速',rot='旋转',hard='直落',hold='暂存一',hold2='暂存二'}
local function receipt(g,k,ok,text,tier,ms)
 local sk=g.skills
 local r={text=text,expires=g.time+(ok and 1.75 or 2.7),ok=ok,key=k}
 if not ok then
  g.denial=r
  g.misses=(g.misses or 0)+1
  g.lastMiss=text
 elseif not moves[k] or k=='hard' or k=='hold' or k=='hold2' then
  g.receipt=r
  if g.denial and (g.denial.key==k or k=='hard') then g.denial=nil end
 else g.move=r end
 print(('bud/input lv=%d n=%d hero=%d key=%s ok=%d target=%s tier=%d ms=%d sp=%d uses=%d progress=%d msg=%s'):format(
  g.lesson.id,g.count,g.hero,k,ok and 1 or 0,tostring(g:aim() or '-'),tier or 0,ms or 0,sk.stamina,sk.uses,g.progress,text))
 return ok,text
end
local function bad(g,k,why,tier,ms) return receipt(g,k,false,why,tier,ms) end
local function onChange(g,prev)
 C.advance(g)
 local sk=g.skills
 if g.progress>prev then
  g.denial=nil
  return ({'绽放成功，长出草原核','连结成功，岩层破开','接住了浮星','切人绽放成功','后台潮雨已落下','二段霜华箭命中','碎冰成功','超绽放击穿岩层','元素爆发已释放','星星已获救','星星已获救'})[g.lesson.id]
 end
end
function A.sync(g)
 local result=onChange(g,g.progress)
 if g.interrupted then
  bad(g,'attack',g.interrupted);g.interrupted=nil
 end
 if g.wave~=(g.lastWave or 0) then
  g.lastWave=g.wave
  local msg=g.averted and '救星护住井口' or g.surge and '触顶，顶部四行已清除' or g.safeAtTide and '救星成功，本潮免伤' or '未救星，潮伤 120'
  g.tideMsg={text=msg,good=g.safeAtTide,expires=g.time+3}
  print('bud/tide wave='..g.wave..' hp='..g.hp..' '..msg)
 end
 for _,e in ipairs(g.c.fx) do
  if e.kind=='rescue' and e.board==1 and e.id>(g.rescueId or 0) then
   g.rescueId=e.id
   g.tideMsg={text='堆到顶了  ·  生命减 '..e.amount,good=false,expires=g.time+3}
   g.hurt=.8
   if g.hp<=0 then g.reason='堆到顶端，生命耗尽' end
   print('bud/rescue hp='..g.hp..' cost='..e.amount)
  end
 end
 if result then receipt(g,'auto',true,result) end
end
local function outcome(g,k,prev,ok,text,tier,ms)
 local success=onChange(g,prev)
 local a,b=receipt(g,k,ok,ok and success or text,tier,ms)
 A.sync(g)
 return a,b
end
function A.press(g,k)
 if g.status~='play' then return end
 local sk,prev=g.skills,g.progress
 local ix=tonumber(k:match('^hero(%d)$'))
 if ix then
  if not g.team[ix] then return bad(g,k,C.names[ix]..'第 '..({1,4,6,8})[ix]..' 关加入') end
  if g.hero==ix then return receipt(g,k,true,C.names[ix]..'已在场') end
  local from,charging=g.hero,sk.charging
  sk:press(k);g.partner=from;g.changed=true
  if charging then bad(g,'attack','切人中断蓄力，未扣体力') end
  return receipt(g,k,true,'已切换至'..C.names[g.hero])
 end
 if not g.p then return bad(g,k,'等下一块出现后再操作') end
 if moves[k] then
  if k=='left' or k=='right' then sk.dir=k=='left' and -1 or 1 end
  local locked=g.count
  local beforeCaught=g.caught
  local prevRain=sk.rain
  local ok=g:input(k)
  local text=moves[k]
  if not ok then
   text=(k=='hold' or k=='hold2') and '暂存受限，先落定一块' or k=='rot' and '没有旋转空间，横移再试' or k=='soft' and '已触底，可按 X 落定' or '已被挡住，换方向或旋转'
  elseif g.count>locked then
   text='落定成功，恢复出手'
   if g.lesson.id==3 and g.caught==beforeCaught then text='没接住，虚影变绿再直落'
   elseif prevRain>0 and g.hero==2 then text='潮雨已落，换人才算后台'
   elseif g.lesson.id==7 and g.progress==prev then text='落定成功，先冻住水格' end
  end
  if (k=='hold' or k=='hold2') and ok and sk.charging then
   sk:cancel();g.interrupted='暂存中断蓄力，未扣体力'
  end
  return outcome(g,k,prev,ok==true,text)
 end
 if k=='attack' then
  if sk.uses<=0 then return bad(g,k,'本块已出手两次，按 X 恢复') end
  sk:press(k);return sk.charging
 end
 if k=='dash' then
  if sk.stamina<15 then return bad(g,k,'冲刺需 15 体力，落定恢复') end
  local before=sk.stamina
  sk:press(k)
  return outcome(g,k,prev,before>sk.stamina,before>sk.stamina and '冲刺成功，消耗 15 体力' or '冲刺受阻，换方向再试')
 end
 if sk.charging then return bad(g,k,'蓄力中，先松开鼠标左键') end
 if k=='skill' then
  if g.lesson.id==1 then return bad(g,k,'第 2 关学习战技，先点射') end
  if sk.cd[g.hero]>0 and not (g.hero==4 and sk.wedge) then
   return bad(g,k,'战技冷却，再落 '..sk.cd[g.hero]..' 块')
  end
  local casts,wedge=sk.casts,g.hero==4 and sk.wedge
  sk:press(k)
  local ok=sk.casts>casts or wedge and g:aim()==wedge.x
  local text=({'蕴种印连结三块','潮雨持续三块','冰莲追射两块',wedge and '雷楔追击成功' or '再按 E 追击雷楔'})[g.hero]
  if g.lesson.id==2 and sk.echoes==nil then text='已连结，需要水格触发反应' end
  return outcome(g,k,prev,not not ok,ok and text or g.note)
 elseif k=='burst' then
  local n=sk.energy[g.hero]
  if n<40 then return bad(g,k,'能量还差 '..(40-n)..'，落定充能') end
  sk:press(k)
  return outcome(g,k,prev,true,({'草殿持续四块','月域抵挡下一潮','冰雨持续三块','全场雷击破岩'})[g.hero])
 end
 return bad(g,k,'请按 H 查看操作')
end
function A.release(g,k,cancel)
 local sk=g.skills
 if k~='attack' or not sk.charging or g.status~='play' then return end
 local tier,ms=sk.tier,math.floor(sk.held*1000+.5)
 local prev,n,reactions=g.progress,sk.shots,sk.reactions
 if cancel then
  sk:cancel();return bad(g,k,'蓄力已取消，未扣体力',tier,ms)
 end
 local blooms=sk.types.bloom or 0
 sk:release(k)
 g.handBloom=(g.handBloom or 0)+(sk.types.bloom or 0)-blooms
 if sk.shots==n then
  local reason=tier>0 and sk.stamina<40 and '重击需 40 体力，按 X 恢复' or g.note
  return bad(g,k,reason or '未出手，移动准星再试',tier,ms)
 end
 local text=tier==2 and '二段贯穿 '..sk.lastTargets..' 格' or tier==1 and '重击命中 '..sk.lastTargets..' 格' or
  ({'已附草','已挂水','冰箭命中','已附雷'})[g.hero]
 if sk.reactions>reactions then
  text=g.note
  if (sk.types.bloom or 0)>blooms then text='绽放成功，长出草原核' end
 elseif g.lesson.id==1 then text='已附草，找蓝色水纹绽放'
 elseif g.lesson.id==6 and tier<2 then text=tier==0 and '点射命中，长按至二段' or '一段命中，未达二段' end
 return outcome(g,k,prev,true,text,tier,ms)
end
function A.charge(g)
 local sk=g.skills
 if sk.stamina<40 then return '体力 '..sk.stamina..'/40  ·  可点射，X 回体',false end
 if #sk:preview(sk.tier>0)==0 then return '准星下方没有岩层，先移动',false end
 if g.hero==3 then
  if g.ab.dropRows(g.f,1)<5 then return '高度不足  ·  最多一段',false end
  if sk.tier==2 then return '二段已满  ·  松开射击',true end
  return sk.tier==1 and '一段  ·  继续按住至二段' or '正在拉弓  ·  继续按住',true
 end
 return sk.tier>0 and '重击就绪  ·  松开出手' or '长按重击  ·  轻点普攻',true
end
return A
