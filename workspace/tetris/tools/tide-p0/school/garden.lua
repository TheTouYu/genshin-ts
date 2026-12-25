-- Seven short rooms, including a daily revisit. Room position is separate from the underlying rule.
-- Installed only in the isolated garden preview. No game services or account data.
return function(C,bank,day,claimed,stamps)
 local original=C.list
 local function copy(src)
  local out={}
  for k,v in pairs(src)do out[k]=v end
  return out
 end
 local function room(n,title)
  local d=copy(original[n]);d.cue=copy(d.cue);d.title=title
  return d
 end
 local recall=room(1,'雨过新芽')
 recall.rows={'....w.w...','.#.##.###.','###.#.####','####.###.#'}
 recall.cue.recall=true;recall.cue.badge='春雨重逢'
 recall.cue.next='水还在原处，星星搬家了'
 local flip=room(2,'星落左岸')
 flip.rows={'##w.......','##.#.##.#.','##.###.###','####...###'}
 flip.stars={{1,18},{2,18}};flip.cue.recall=true
 flip.cue.next='两滴水，一次点射，一次战技'
 local function mixed(line,title)
  local d=room(2,title)
  d.cue.action='mix';d.cue.won='一花一叶，配合成功'
  d.cue.badge='花叶相逢'
  d.cue.next='换一片水域，再试一次'
  d.task='绽放与共鸣';d.total=2
  d.lesson='两滴水分别用于左键点射和 E 共鸣。顺序由你决定。'
  d.advice='金框决定点射的列，横条决定 E 的范围。把靠近星星的水留给 E。'
  d.fail='把一滴水单独留给点射，别让横条同时用掉两滴。'
  bank.deal(line,d)
  return d
 end
 local rows=bank.catalog()
 local ix=(day*53)%#rows+1
 local daily=mixed(rows[ix].line,'今日花圃')
 daily.daily=true
 local finale=mixed('w..w**....','双滴之谜')
 C.list={original[1],original[2],original[3],recall,flip,finale,daily}
 C.day=day;C.claimed=claimed;C.stamps=stamps or 0
 C.owned=claimed or C.stamps>0;C.look=C.owned
 C.daily=rows[ix]
 C.award=function()
  if C.claimed then return end
  if not C.owned then C.look=true end
  C.claimed=true;C.owned=true;C.stamps=C.stamps+1
  print('garden/reward '..day)
 end
 local baseAdvance=C.advance
 function C.advance(g)
  if not g.lesson.cue or g.lesson.cue.action~='mix' then return baseAdvance(g) end
  g.progress=math.min(1,g.handBloom or 0)+math.min(1,g.skills.echoes or 0)
  if g.progress==2 then g.status='win';g.reason='花叶相逢' end
 end
 local hint=C.hint
 function C.hint(g)
  if not g.lesson.cue or g.lesson.cue.action~='mix' then return hint(g) end
  if g.status~='play' then return g.reason end
  if not C.target(g,6) then return '水用完了，按 R 再试' end
  if (g.handBloom or 0)>0 then return '让横条盖住另一滴水，按 E' end
  if (g.skills.echoes or 0)>0 then return '金框对准另一滴水，点射' end
  return '点射和 E 各用一滴水'
 end
 print('garden/deal '..ix..' '..daily.pattern..' stamps='..C.stamps..' today='..tostring(C.claimed))
end
