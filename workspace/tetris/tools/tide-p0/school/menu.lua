local C=require('lua/tetris/ad_chapter')
return function(U,chars,battle)
local ink,paper,gold,mint=U.ink,U.paper,U.gold,U.mint
local umber,teal=0xff945b15,0xff347167
local function modal(s,u,crest)
 battle(s,u)
 u.box('veilMenu',800,450,1600,900,0xad042729)
 u.im('modal',43,800,450,927,660)
 if crest then u.im('modalcrest',crest,800,199,82,82) end
end
local function map(s,u)
 modal(s,u)
 u.t('title','萌芽之旅',800,200,600,37,ink)
 u.t('sub',s.message or '选择已开启的关卡重玩，按 H 返回',800,250,780,22,umber)
 for i,d in ipairs(C.list) do
  local done=i<s.unlocked
  local open=i<=s.unlocked
  local x=(i==#C.list and i%2==1) and 800 or (i%2==0 and 992 or 608)
  local y=303+math.floor((i-1)/2)*65
  local key='stage'..i
  u.im(key..'panel',open and 39 or 38,x,y,361,59)
  u.t(key..'name',string.format('%02d    %s',i,d.title),x-36,y-2,218,21,open and paper or teal)
  local stars=s.awards and s.awards[i]
  u.t(key..'state',stars and stars..' / 2' or done and '重温' or open and '挑战' or '未开启',x+104,y-2,93,18,open and gold or umber)
  if stars then u.im(key..'gem',90,x+150,y,26,26) end
  u.hit(key,x,y,350,58)
 end
 u.btn('back','返 回',800,702,201,false)
end
local function prize(s,u)
 local g=s.g;local d=g.lesson;local book=d.cue
 local full=s.earned==2
 local nextRoom=C.list[s.level+1]
 battle(s,u)
 u.box('veilMenu',800,450,1600,900,0xad042729)
 u.im('modal',43,800,462,708,573)
 u.im('modalcrest',136,800,179,124,124)
 u.t('notice',full and book.badge or d.daily and '花圃完成' or '连结成功',800,277,483,39,ink)
 u.t('summary',string.format('第 %d 关   ·   %s',s.level,d.title),800,329,481,22,umber)
 for i=1,2 do
  local x=800+(i-1.5)*117
  u.box('medalrim'..i,x,415,91,91,0xffefd49e,true)
  u.box('medalbase'..i,x,415,87,87,i<=s.earned and 0xfffff1cf or 0xffe9edeb,true)
  u.im('medal'..i,C.look and 136 or 90,x,415,85,85,i<=s.earned and 0xffffffff or 0x4483a3a2)
 end
 u.t('tally',book.unit..'   '..s.earned..' / 2',800,496,460,24,ink)
 u.box('divider',800,531,521,2,0x66d1a55b)
 local why=book.action=='mix' and '把靠近两颗星的水留给 E' or '横条同时盖住水格和两颗星，再按 E'
 u.t('nextUp',d.daily and '露珠星徽   ·   已集章 '..C.stamps..' 天' or full and '下一关   ·   '..nextRoom.title or '再试一次   ·   一击双星',800,567,545,22,umber)
 u.t('learned',not full and why or d.daily and '星徽已解锁，可在棋盘右侧切换' or book.next,800,607,617,23,ink)
 u.btn('map','选 关',594,683,151,true)
 if d.daily then u.btn('home','回到开篇',779,683,187,true)
 else u.btn('restart',full and '再玩一次' or '再试一次',779,683,187,full) end
 u.btn('next',d.daily and '再挑战   X' or '下一关   X',993,683,198,not full)
end
local function overlay(s,u)
 local g=s.g
 local win=g.status=='win'
 local pause=s.page=='pause'
 if s.lesson and win and not pause then return prize(s,u) end
 local d=g.lesson
 local nextRoom=C.list[s.level+1]
 local recruit=win and nextRoom and nextRoom.size>d.size and nextRoom.size
 modal(s,u,not recruit and (pause and 90 or win and 136 or 131) or nil)
 if recruit then u.avatar('recruit',recruit,800,201,74,true) end
 local title=pause and d.title or win and (recruit and C.names[recruit]..(s.newLevel and '加入队伍' or '已在队中') or s.level==10 and '萌芽之旅完成' or '挑战成功') or g.reason
 u.t('notice',title,800,267,769,37,ink)
 u.t('summary',string.format('%02d    %s      %s    %d / %d',s.level,pause and '本关目标' or d.title,d.task,g.progress,d.total),800,321,770,23,umber)
 u.box('modalbar',800,353,715,2,0x66d1a55b)
 local sk=g.skills
 if pause then
  local tip=C.hint(g)
  local body={d.lesson,d.advice,'现在可以做     '..tip,
   s.level==1 and '鼠标在棋盘内点一下。每块有两次机会，按 X 落定后恢复。'
    or '左键点射或长按重击，每块两次。重击消耗 40 体力，落定回 40。',
   s.level<=3 and 'E 战技从第 2 关开启    F / G 暂存     R 重新开始'
    or '数字切人    E 战技    Q 爆发    K 冲刺    F / G 暂存    R 重试',
   'A / D 移动    W 旋转    S 加速    X 直落    H 继续'}
  for i,str in ipairs(body) do u.t('ln'..i,str,800,350+i*45,811,22,i==3 and umber or i<3 and ink or teal) end
 else
  local line1=win and d.lesson or d.fail
  if not win and g.reason:find('顶') then line1='出块口被堵住了。用 A、D 把方块分到两边，留出中间。' end
  local line2=win and nextRoom and (recruit and nextRoom.lesson or '下一关    '..nextRoom.title..'    ·    '..nextRoom.task)
   or win and '再来一局，试试用更少的方块救出全部星星。'
   or g.lastMiss and '上次未生效    '..g.lastMiss or (line1~=d.fail and d.fail or '按 R 重试，初始地形和来块顺序不变。')
  u.t('review',line1,800,408,819,23,ink)
  u.t('totals','落定 '..g.count..' 块       普攻与重击 '..sk.shots..' 次       反应 '..sk.reactions..' 次       救星 '..g.saved..' 颗',800,467,800,23,teal)
  u.t('best',win and (s.level>=10 and '最少落块纪录    '..s.score[s.level]..' 块' or '已掌握    '..d.task)
    or '还差 '..(d.total-g.progress)..' 次完成目标    ·    再来一次',800,516,800,22,teal)
  u.t('nextUp',line2,800,589,810,22,umber)
 end
 u.btn('map','选 关',554,687,204,true)
 if pause or win then u.btn('restart','重新开始',800,687,206,true)
 else u.btn('teach','查看教程',800,687,206,true) end
 u.btn(pause and 'resume' or 'next',pause and '继续   H' or win and nextRoom and '下一关   X' or '再来一次   X',1046,687,217,false)
end
return map,overlay
end
