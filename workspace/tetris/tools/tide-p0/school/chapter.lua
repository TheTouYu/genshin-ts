-- Single-player teaching sequence. Only real board events advance an objective.
local R=require('lua/tetris/ad_rules')
local S=require('lua/tetris/ad_skills')
local C={}
local names={'纳西妲','哥伦比娅','甘雨','刻晴'}
C.names=names
local function room(title,task,total,team,lead,rows,extra,lesson,advice,fail)
 local d=extra or {}
 d.title,d.task,d.total,d.size,d.lead,d.rows=title,task,total,team,lead,rows
 d.lesson,d.advice,d.fail=lesson,advice,fail
 if d.goal then assert(d.goal==total) end
 return d
end
local bank={'...#..#...','.#####.#..','##.####.##','####.###.#'}
local pool={'...w...w..','.#.##.###.','##.###..##','###.#.####'}
local cliff={'...#...#..','...##.###.','##.###.###','####..###.','#####.###.'}
local function rain(g,col)
 local y=g:top(col)
 if y then g.E.put(g.c,1,y,col,6,300,false,false,nil,1);g:effect('rain',col,y) end
end
local function replenish(g)
 local lv=g.lesson.id
 if lv==1 then
  for _,x in ipairs({2,4,7}) do rain(g,x) end
 elseif lv==2 then rain(g,3);g.skills.cd[1]=0
 elseif lv==3 then
  if g.caught>=2 then return end
  local x=g.caught==0 and 8 or 3
  g.sky={x=x,y=(g:top(x) or 21)-1}
 elseif lv==4 or lv==5 then
  if g.skills.rain==0 then g.skills.cd[2]=0 end
 elseif lv==7 then rain(g,4);rain(g,8)
 elseif lv==8 then rain(g,4);rain(g,8) end
end
C.list={
 room('初见绽放','让水格绽放',2,1,1,{'.w.w......','.#.##.###.','###.#.####','####.###.#'},{still=true,
  cue={action='attack',aim='对准水格',fire='轻点棋盘，让水格开花',again='用 A / D 瞄准另一滴水',won='两朵花都开了！',
   score=function(g)return g.progress end,unit='绽放',badge='双生之花',next='用一滴水，同时救出两颗星'}},
  '金框格是准星。用纳西妲给蓝色水格附草，长出草原核。',
  '用 A、D 移动方块来瞄准。鼠标在棋盘上点一下就能出手。',
  '先找蓝色水纹，瞄准它再点左键。落一块会补水。'),
 room('叶脉相连','触发连结共鸣',1,1,1,{'..w.##....','.#.#.##.#.','##.###.###','####...###'},{still=true,stars={{5,18},{6,18}},
  cue={action='skill',aim='盖住水格',fire='按 E，连结水格和岩石',won='岩层破开了！',
   score=function(g)return math.min(2,g.saved) end,unit='救星',badge='一击双星',next='让落点的虚影接住浮星'}},
  '战技会连接方块覆盖的列。一列发生反应，其他列就会破岩。',
  '让横条同时盖住水格和金星上方，再按 E。打通上方就能救星。',
  '让水格留在方块下方，没有反应时按 X 落定再试。'),
 room('接住星光','接住蓝圈浮星',2,1,1,{'..#....#..','..##..##..','####..####','##..####.#'},{still=true,sky={8,16}},
  '落点虚影碰到蓝圈会变绿。让方块真正落在这个格子里。',
  '用 A、D 找落点，W 改变形状，X 直落。落空仍可以继续。',
  '蓝圈靠方块接住。先移动或旋转到绿圈，再按 X。'),
 room('雨后的芽','在干岩上绽放',1,2,2,bank,{still=true},
  '哥伦比娅加入。现在能自己造水，方块在空中也能换人。',
  '用水角色点射，再按 1 切纳西妲，在同一列再点一次。',
  '两次点射要瞄准同一格。按 2 挂水，按 1 施草。'),
 room('离场留雨','让后台潮雨落下',2,2,2,bank,{speed=108},
  '哥伦比娅按 E，在方块下方留三次潮雨。离场后它仍会落下。',
  '切到纳西妲，选两处落点。每次落定都能看到新的蓝色水纹。',
  '先按 2 和 E，再按 1 切人，让方块在潮雨期间落定两次。'),
 room('远空霜华','射出二段蓄力',2,3,3,cliff,{speed=108,stars={{4,19},{8,19}}},
  '甘雨离落点至少五格时，长按左键约一秒可多穿两层。',
  '看准星列的高亮范围。每次重击花 40 体力，落定恢复 40。',
  '方块太低时先落定。下一块刚出现就长按，等二段提示再松开。'),
 room('冰下的光','击碎冰晶',2,3,3,pool,{speed=96,stars={{4,18},{8,18}}},
  '甘雨点射水格会冻结。让方块直落砸冰，或再射冰晶触发碎冰。',
  '先冻结一侧，再选另一侧。错过水格时下一块会补水。',
  '瞄准水纹点射，看到冰晶再按 X。'),
 room('雷鸣破土','引爆草原核',2,4,4,{'...o...w..','..###.###.','####..####','##.##.####','###.####.#'},{speed=90,stars={{4,20},{8,20}}},
  '刻晴加入。雷击草原核，超绽放会沿着这一列穿透岩层。',
  '先引爆现成的核。再让纳西妲点射水格，切回刻晴接雷。',
  '草加水会留下原核。剑够不到时，旋转贴近或用重击。'),
 room('借星回能','释放元素爆发',1,4,1,{'...w.##...','.#.#.##.#.','##.###.###','####...###'},{energy=32,stars={{6,18},{7,18}},speed=82},
  '每位角色有各自的能量。落块、反应、救星都能充能。',
  '从 32 点能量开始。用 E 连结救星，能量满 40 后按 Q。',
  '观察头像边缘的金点，切到满能角色再按 Q。'),
 room('第一道潮','救出金星或浮星',5,4,1,{'...w.##w..','.#.#.##.#.','##.###.###','####...###','###.####.#'},{goal=5,beat=5,speed=84,stars={{6,17},{7,17},{4,19}},sky={3,17}},
  '每五块潮水涨两行。本潮救过星就免潮伤，新星随潮而来。',
  '金星要开井，蓝圈靠落点。盯住顶部两行，及时削掉高处。',
  '先接浮星保住生命，再开金星所在列。水系爆发能挡一次涨潮。'),
 room('潮汐星井','救出金星或浮星',14,4,1,{'...w#..ww.','##.####.#.','##.###o.#.','###.##.#.#','#.####.###','########..'},{goal=14,beat=4,speed=62,stars={{4,17},{8,19}}},
  '每四块涨潮。提前救完可利用剩余时间整地，下一潮带来新星。',
  '本潮救出一星可免潮伤。若涨潮会触顶，救星还能阻止这次抬升。',
  '先用草水雷开井，保留浮星的支撑。高处可以用冰箭削低。')
}
for i,d in ipairs(C.list) do d.id=i;if i<=8 then d.afterLock=replenish end end
function C.create(lv,seed)
 local d=assert(C.list[lv])
 local team={}
 for id=1,d.size do team[id]=id end
 local g=R.new(seed or 1,team,d)
 g.hero=d.lead
 g.skills=S.new(g)
 if d.energy then for i=1,d.size do g.skills.energy[i]=d.energy end end
 if lv<=8 then
  for _,m in ipairs(g.b.marks) do m.left=300;m.amount=1 end
 end
 g.playerLevel=lv;g.progress=0
 return g
end
function C.advance(g)
 local sk=g.skills;local t=sk.types
 local d=g.lesson
 local n=({g.handBloom,sk.echoes,g.caught,g.changed and g.handBloom or 0,sk.offRain,sk.fullShots,t.shatter,t.hyper,sk.bursts,g.saved,g.saved})[d.id] or 0
 g.progress=math.min(n,d.total)
 if n>=d.total then g.status='win';g.reason='教学完成' end
end
function C.target(g,slot)
 if not g.p then return end
 local x=g:aim();local nearest,dist
 for j=1,10 do
  local y=g:top(j)
  if y and g.E.at(g.b,y,j,slot) and (not dist or math.abs(x-j)<dist) then nearest=j;dist=math.abs(x-j) end
 end
 return nearest
end
-- One layer breaks in every OTHER linked column. Predict only visible, directly exposed stars.
function C.linkReward(g,col)
 local stars={}
 if g.lesson.id~=2 or g.count>0 then return end
 local covered={}
 for _,j in ipairs(g:profile())do covered[j]=true end
 if not covered[col] then return end
 for _,p in ipairs(g.stars) do
  if p.x~=col and covered[p.x] and g:roof(p)==1 then stars[#stars+1]=p end
 end
 return stars
end
-- Search only legal moves on a copy of the current piece. Never advance the real field.
-- A tip that aims at a column without testing the full footprint can point at a blocked star.
local function landingRoute(g)
 local b={}
 for k,v in pairs(g.f) do b[k]=v end
 b.pieces={}
 local open,seen={},{}
 local function push(p,path)
  local k=p.x..':'..p.y..':'..p.rot
  if not seen[k] then
   seen[k]=true;open[#open+1]={p,path}
  end
 end
 push(g.p,'')
 local i=1
 while open[i] do
  local p,path=table.unpack(open[i]);i=i+1
  b.pieces[1]=p
  if g:catches(g.ab.ghost(b,1)) then return path end
  for _,action in ipairs({'A','D','W'}) do
   local q={}
   for k,v in pairs(p) do q[k]=v end
   b.pieces[1]=q
   local ok
   if action=='W' then ok=g.ab.rotate(b,1,1)
   else ok=g.ab.move(b,1,action=='A' and -1 or 1) end
   if ok then push(q,path..action) end
  end
 end
end
local function starTip(g)
 local sky=g.sky
 if not sky then return '等待下一颗浮星' end
 local route=landingRoute(g)
 if not route then return '这块接不到，按 X 换块或 F 暂存' end
 if route=='' then return '已对准浮星  ·  X 直落接住' end
 local k=route:sub(1,1)
 local n=1
 while route:sub(n+1,n+1)==k do n=n+1 end
 if k=='W' then return 'W  旋转，让虚影靠近蓝圈' end
 return k..(k=='A' and '  左移 ' or '  右移 ')..n..' 格，让虚影碰到蓝圈'
end
local function guide(g,col,action)
 local x=g:aim()
 if col and x~=col then
  local a=g:profile()
  if a[1]+col-x<1 or a[#a]+col-x>10 then return 'W  旋转方块，让准星靠近目标' end
 end
 if not col then return 'X  落定换一块，再找目标' end
 if x==col then return action end
 local n=math.abs(col-x)
 return (col<x and 'A  左移 ' or 'D  右移 ')..n..' 格，对准第 '..col..' 列'
end
function C.hint(g)
 local d,sk=g.lesson,g.skills
 local lv=d.id
 if g.status~='play' then return g.status=='win' and '目标达成' or g.reason end
 if not g.p then return '下一块即将入场' end
 local x=g:aim()
 local function marked(slot) local y=g:top(x);return y and g.E.at(g.b,y,x,slot) end
 local water=C.target(g,6)
 local ready=g:catches(g.ab.ghost(g.f,1))
 if lv==1 then
  if sk.uses==0 then return 'X  直落，恢复两次出手并补水' end
  return guide(g,water,'左键点一下  ·  草遇水会绽放'),water
 elseif lv==2 then
  if sk.cd[1]>0 then return 'X  落定，补水并刷新战技' end
  for _,c in ipairs(g:profile()) do if water==c then return 'E  连结水格与旁边的岩层',water end end
  return guide(g,water,'E  施放所闻遍计'),water
 elseif lv==3 then
  return starTip(g)
 elseif lv==4 then
  if sk.uses==0 then return 'X  落定后可以继续出手' end
  if water then
   if g.hero==2 then return '1  切到纳西妲，保留这块水',water end
   return guide(g,water,'左键点射水格，触发绽放'),water
  end
  return g.hero==1 and '2  切到哥伦比娅' or '左键点射  ·  给岩石挂水'
 elseif lv==5 then
  if sk.rain==0 then return g.hero==2 and 'E  留下持续三块的潮雨' or '2  切回哥伦比娅布雨' end
  if g.hero==2 then return '1  换纳西妲，让潮雨留在场上' end
  return 'X  落定，观察后台潮雨再次挂水'
 elseif lv==6 then
  if g.hero~=3 then return '3  切换甘雨' end
  if sk.uses==0 or sk.stamina<40 or g.ab.dropRows(g.f,1)<5 then return 'X  落定回体力，在高处重新拉弓' end
  return '长按左键，等二段亮起再松开'
 elseif lv==7 then
  if g.hero~=3 then return '3  切到甘雨' end
  if marked(10) then
   for _,v in ipairs(g.ab.ghost(g.f,1).cells) do
    if v.col==x and v.row==g:top(x)-1 then return 'X  直落砸冰，或再射一次冰晶' end
   end
   if sk.uses>0 then return '虚影没贴到冰，左键再射一次' end
   return 'W  旋转，让落点贴到冰面'
  end
  if sk.uses==0 then return 'X  直落，再试另一处水面' end
  return guide(g,water,'左键点射蓝色水格，使其冻结'),water
 elseif lv==8 then
  local core=C.target(g,9)
  if sk.uses==0 then return 'X  落定恢复出手，记住原核位置' end
  if core then
   if g.hero~=4 then return '4  切到刻晴引爆草原核',core end
   return guide(g,core,'左键斩雷  ·  够不到时长按重击'),core
  end
  if g.hero~=1 then return '1  切纳西妲，水格可以生核',water end
  return guide(g,water,'左键点射水格，再换刻晴'),water
 elseif lv==9 then
  if sk.energy[g.hero]>=40 then return 'Q  能量已满，释放元素爆发' end
  if sk.cd[1]==0 and g.hero==1 then return 'E  用连结触发反应，救星回能' end
  return 'X  落定充能，还差 '..(40-sk.energy[g.hero])..' 点'
 elseif lv==10 and g.wave==0 and g.saved==0 and g.hero==1 and sk.cd[1]==0 then return 'E  先连结水格，救星抵挡潮伤'
 elseif lv==10 and g.wave==0 and g.saved>=2 and C.target(g,9)==x then
  return g.hero==4 and '点射原核，向下击穿金星井' or '4  切刻晴，击穿原核下方的金星井'
 elseif ready then return '已对准蓝圈  ·  X 接住浮星'
 elseif g.beat==1 then return g.safe and '下一块涨潮  ·  已获得保护' or '下一块涨潮  ·  救一颗星免伤'
 elseif g.sky then return starTip(g)
 elseif #g.stars==0 then return '提前完成  ·  整理地形，准备下一潮'
 elseif sk.energy[g.hero]>=40 then return 'Q  爆发就绪，留意井口高度' end
 return '金星上方留空，每消一行都能开井'
end
return C
