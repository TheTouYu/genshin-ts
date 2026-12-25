-- Design space 1600 x 900, positive y points down. The same ordered primitives and
-- actions are used for the native controls, the browser and headless geometry checks.
local V={}
local round,pi=math.floor,math.pi
local gold,cream,white,ink=0xffffcf79,0xfffff3d6,0xfffffcf3,0xff142e4c
local sea={night=0xff0b2141,face=0xff163660,tile=0xff224c74,active=0xff136885,
  gem=0xff68f4f4,edge=0xff6aacc6,pale=0xffb5deed,shadow=0xff091f43,glow=0x5558eeff}
local grove={night=0xff231e3c,face=0xff412e57,tile=0xff513d64,active=0xff21685f,
  gem=0xff9dffce,edge=0xff9777a5,pale=0xfff4d7f4,shadow=0xff201832,glow=0x5affc981}
local names={sea={'初航','逐浪','双星','夜潮','海雾','归港'},
  forest={'初萤','风蕊','林语','暮色','鹿鸣','春醒'}}
local modes={solo='单人',coop='合作',race='对决',watch='观战'}
local function push(t,k,x,y,w,h,c,a,s,font,fx,group)
  t[#t+1]={k,x,y,w,h,c,a or 0,s or '',font or 0,fx or '',group or 0}
end
function V.landscape(art)
  local t={}
  push(t,'rect',800,450,1600,900,0xff10355d)
  for _,v in ipairs(art) do
    push(t,v[7] and 'rect' or 'circle',v[1]/3,v[2]/3,v[3]/3,v[4]/3,v[6],-v[5])
  end
  return t
end
function V.draw(r,u,Room)
  local forest=r.theme.world=='forest'
  local P=forest and grove or sea
  local list,group={},0
  local play=r.phase=='play' and not u.dialog
  local function put(k,x,y,w,h,c,a,fx)
    push(list,k,x,y,w,h,c,a,nil,nil,fx,group)
  end
  local function rect(x,y,w,h,c,a,fx) put('rect',x,y,w,h,c,a,fx) end
  local function dot(x,y,d,c,fx) put('circle',x,y,d,d,c,0,fx) end
  local function star(x,y,d,c,fx) put('fourstar',x,y,d,d,c,0,fx) end
  local function text(t,x,y,size,c,w)
    push(list,'text',x,y,w or 440,math.ceil(size*1.62+6),c or white,0,tostring(t),size)
  end
  local function hit(key,x,y,w,h) push(list,'hit',x,y,w,h,0,0,key) end
  local function cap(x,y,w,h,c)
    rect(x,y,w-h+1,h,c)
    dot(x-(w-h)/2,y,h,c)
    dot(x+(w-h)/2,y,h,c)
  end
  local function bevel(x,y,w,h,c,cut)
    cut=cut or 14
    rect(x,y,w-2*cut,h,c)
    rect(x,y,w,h-2*cut,c)
    for i=-1,1,2 do for j=-1,1,2 do
      rect(x+i*(w/2-cut),y+j*(h/2-cut),cut*1.4142,cut*1.4142,c,45)
    end end
  end
  local function frame(x,y,w,h)
    bevel(x,y+7,w+3,h+3,P.shadow)
    bevel(x,y,w,h,gold)
    bevel(x,y,w-5,h-5,P.night)
    bevel(x,y,w-16,h-16,P.edge)
    bevel(x,y,w-18,h-18,P.night)
    for i=-1,1,2 do for j=-1,1,2 do
      local a,d=x+i*(w/2-12),y+j*(h/2-12)
      rect(a,d,17,17,gold,45)
      rect(a,d,11,11,P.night,45)
      star(a,d,8,cream)
    end end
  end
  local function button(label,op,x,y,w,accent,enabled)
    local fg=accent and ink or cream
    cap(x,y+5,w,67,P.shadow)
    cap(x,y,w,67,accent and gold or P.edge)
    cap(x,y,w-4,63,accent and cream or P.night)
    if accent then
      cap(x,y,w-14,53,gold)
      cap(x,y,w-17,50,cream)
    end
    star(x-w/2+25,y,13,accent and 0xffba7d31 or gold)
    star(x+w/2-25,y,13,accent and 0xffba7d31 or gold)
    text(label,x,y,26,enabled==false and 0xff8998ae or fg,w-46)
    if op and enabled~=false then hit(op,x,y,w,70) end
  end

  -- Only moving light sources are redrawn above the immutable illustration.
  for i=1,20 do
    local x=(i%2==0 and 0 or 1158)+(i*127)%429
    local y=40+(i*197)%810
    star(x,y,6+(i*7)%13,i%3==0 and gold or white,'firefly')
  end
  if not forest then
    for i=1,9 do
      local x=52+i*43
      put('circle',x,719+(i*87)%153,25+i*4,2.5,0xa3bbfff3,0,'water')
    end
    dot(194,205,100,0x26ffbd58,'light')
    dot(194,205,42,0x53ffec92,'light')
    star(194,205,39,white,'light')
  end

  local function banner(title)
    cap(800,64,430,87,P.shadow)
    cap(800,60,428,84,gold)
    cap(800,60,423,79,P.night)
    for sign=-1,1,2 do
      rect(800+sign*202,60,43,43,gold,45)
      rect(800+sign*202,60,38,38,P.night,45)
      star(800+sign*202,60,29,P.gem,'light')
      rect(800+sign*246,60,49,2,gold)
      star(800+sign*274,60,12,cream)
    end
    text(title,800,57,42,cream,348)
  end
  local function sound(x,y)
    button(u.sound and '音效开' or '音效关','sound',x,y,172,false)
  end
  if r.phase=='lobby' then
    banner(r.theme.title)
    frame(800,453,714,634)
    text('好友房间   ·   第 '..r.level..' 关',800,199,40,cream)
    local a,b=Room.tally(r)
    text('合作 '..a..' 票     对决 '..b..' 票    ·    平票可改选',800,264,23,P.pale,620)
    for p=1,r.theme.capacity do
      local x,y=572+((p-1)%4)*152,340+math.floor((p-1)/4)*91
      local here,me=r.members[p],p==u.me
      dot(x-30,y,61,here and (me and gold or P.edge) or P.face)
      text(here and 'P'..p or '–',x-30,y,24,here and P.night or P.pale,64)
      text(me and '你' or (here and (r.host==p and '房主' or '队友') or '空位'),x+36,y-15,19,me and gold or cream,76)
      text(here and (modes[r.votes[p]] or '待选') or '',x+36,y+13,19,P.gem,76)
    end
    for k,op in ipairs({'coop','race','watch'}) do
      button(modes[op],op,800+202*(k-2),536,176,r.votes[u.me]==op)
    end
    text(r.host==u.me and '你是房主，至少两人投票参赛' or '选择玩法后，等待房主开局',800,618,24,cream,590)
    if u.me==r.host then button('开始游戏','start',800,695,268,true)
    else star(800,691,41,gold,'light') end
    button('加开一席','share',305,707,230,false)
    button('离开房间','leave',1301,707,230,false)
    sound(1301,613)
    cap(800,827,690,62,P.night)
    text(u.note or '点「加开一席」在本机开启另一个窗口',800,826,25,cream,660)
    return list
  end

  local who=r.offline and r.turn or u.me
  local side=u.watch or r.side[who] or (r.side[r.turn] or 1)
  local board=r.boards[side] or r.boards[1]
  local route=board.kind=='route'
  local coupled=next(board.link)~=nil
  local rose=0xffff96cf
  local title=names[r.theme.world][r.level]
  local turn=r.mode=='solo' and '单人' or (r.offline and '同屏' or ('你是 P'..u.me))..'  ·  '..modes[r.mode]
  local myTurn=r.offline or r.turn==u.me
  local suggest=not myTurn and r.mode=='coop' and r.side[who] and not r.mark
  banner(r.theme.title)
  if r.mode~='solo' then
    turn=turn..'   '..(r.side[who] and ('P'..r.turn..' 行动') or '观战')
  end
  local cx,cy=800,451
  local pitch=576/board.n
  local function point(i)
    return cx+((i-1)%board.n-(board.n-1)/2)*pitch,
      cy+(round((i-1)/board.n)-(board.n-1)/2)*pitch
  end
  frame(cx,cy,624,624)
  rect(cx,cy,578,578,P.night)
  for i,v in ipairs(board.tiles) do
    local x,y=point(i)
    local active=board.power[i]
    local base=active and P.active or P.tile
    local h=pitch-8
    rect(x,y,h+2,h+2,active and P.gem or P.edge)
    rect(x,y,h,h,base)
    rect(x,y-h/2+4,h-5,5,0x16ffffff)
    rect(x,y+h/2-4,h-5,5,0x30000000)
    if route then
      group=i
      local a=active and gold or 0xff82a6c0
      for d=0,3 do
        if v & (1<<d)~=0 then
          local dx,dy=({0,1,0,-1})[d+1],({-1,0,1,0})[d+1]
          local xx,yy=x+dx*pitch/4,y+dy*pitch/4
          rect(xx,yy,pitch*.50,pitch*.202,P.night,d*90+90)
          rect(xx,yy,pitch*.51,pitch*.127,a,d*90+90)
          rect(xx,yy,pitch*.51,pitch*.043,active and white or 0xffc6e3ec,d*90+90)
        end
      end
      group=0
      dot(x,y,pitch*.265,P.night)
      dot(x,y,pitch*.196,a)
      if board.start==i or board.targets[i] then
        local source=i==board.start
        dot(x,y,pitch*.68,active and 0x445ffdf9 or 0x2233516b,'light')
        dot(x,y,pitch*.564,source and P.gem or gold)
        dot(x,y,pitch*.52,P.night)
        dot(x,y,pitch*.427,active and (source and P.active or 0xffff992e) or P.face)
        if source then
          -- The power source is a compass rose, distinct from destination stars.
          star(x,y,pitch*.382,white,'light')
          star(x,y,pitch*.234,P.gem)
          dot(x,y,pitch*.072,white)
        else
          put('fivestar',x,y,pitch*.362,pitch*.362,active and white or gold,0,active and 'light' or '')
        end
      else
        dot(x,y,pitch*.123,active and white or P.face)
      end
    else
      group=i
      dot(x,y,pitch*.645,active and 0x46fbffbc or P.face)
      for j=0,4 do
        local rad=2*pi*j/5
        put('circle',x+math.sin(rad)*pitch*.198,y-math.cos(rad)*pitch*.198,
          pitch*.214,pitch*.36,active and 0xffffdf87 or P.edge,72*j)
      end
      dot(x,y,pitch*.246,active and cream or P.night)
      star(x,y,pitch*.19,active and 0xffff9637 or P.edge,active and 'light' or '')
      group=0
    end
    if board.link[i] then
      local a,d=x-h/2+21,y-h/2+21
      rect(a,d,26,26,P.night,45)
      rect(a,d,21,21,rose,45)
      put('fourstar',a,d,18,18,P.night,0,'light')
    end
    if u.hint==i or u.coach==i or (u.focus==i and u.keyboard) then
      local tint=(u.hint==i or u.coach==i) and gold or white
      for s=-1,1,2 do
        rect(x,y+s*(h/2-4),h,8,tint,0,'guide')
        rect(x+s*(h/2-4),y,8,h,tint,0,'guide')
      end
    end
    if r.mark and r.mark.i==i then
      for dx=-1,1,2 do for dy=-1,1,2 do
        local a,d=x+dx*(h/2-12),y+dy*(h/2-12)
        dot(a,d,21,P.night)
        star(a,d,20,P.gem,'guide')
      end end
    end
    if play and myTurn and (r.mode~='race' or r.side[who]==side) then hit('tile'..i,x,y,h,h)
    elseif play and suggest then hit('mark'..i,x,y,h,h) end
  end
  -- Compact objective panel below the illustration, out of the left thumb corner.
  local x=243
  frame(x,666,354,202)
  text(string.format('%02d  ·  %s',r.level,title),x,607,29,cream,300)
  rect(x,638,268,1,P.edge)
  star(x,638,13,gold)
  text(route and '灯塔' or '花灯',x-73,672,22,P.pale,134)
  text('剩余步数',x+71,672,22,P.pale,145)
  text(board.score..' / '..board.total,x-73,717,37,P.gem,140)
  text(board.limit-board.used,x+71,717,37,gold,120)
  if play then
    button(r.offline and (r.mode=='solo' and '玩法与组队' or '换模式') or '离开房间',
      r.offline and 'menu' or 'leave',1388,69,257,false)
    if #r.boards==2 then
      local inspecting=r.side[who] and r.side[who]~=side
      button(inspecting and '回到本队' or '查看另队','switch',1346,576,238,true)
      button('玩法','help',1346,667,238,false)
    elseif myTurn then button('提示','hint',1346,576,238,false) end
    if r.mode=='solo' then
      cap(1346,491,245,54,P.night)
      star(1257,490,22,gold)
      text(u.assisted and '指引中  ·  一星' or (board.par..' 步内独立三星'),1360,489,20,cream,202)
      button('撤一步','undo',1346,667,238,false)
      button('重新开始','retry',1346,758,238,false)
    elseif #r.boards==1 then button('玩法','help',1346,667,238,false) end
    if not r.offline then sound(1346,758) end
  end
  local status=turn
  if #r.boards==2 then
    status=(side==1 and '蓝队盘' or '金队盘')..'    蓝 '..r.boards[1].score..'  :  '..r.boards[2].score..' 金    '..turn
  end
  cap(800,137,math.max(252,r.mode=='solo' and 252 or 590),48,P.night)
  text(status,800,135,r.mode=='solo' and 23 or 22,cream,580)
  local hint=route and '点按航道旋转，让光从罗盘流向星星' or '点花翻转十字范围，点亮所有花灯'
  if coupled then hint=route and '粉钻相连，转动一格，另一格也会转' or '点任一粉钻，两处十字一起翻转' end
  if r.mode~='solo' and not myTurn then hint='轮到 P'..r.turn..' 操作' end
  if suggest then hint='点一格给 P'..r.turn..' 提建议，不消耗步数' end
  if r.mark then hint='P'..r.mark.p..' 建议点亮青色四角标记的格子' end
  if myTurn and r.side[who]~=side then hint='观察中，切回本队棋盘即可行动' end
  if u.coach then hint=route and '试试金框里的航道，让光流向星星' or '试试金框里的花，邻花也会跟着翻转' end
  if u.hint then hint=route and '旋转金框中的航道' or '试试金框里的花灯' end
  cap(800,833,728,68,P.shadow)
  cap(800,830,726,66,gold)
  cap(800,830,722,62,P.night)
  star(470,830,21,P.gem,'light')
  star(1130,830,21,P.gem,'light')
  text(u.note or hint,800,828,26,cream,640)

  if not play then
    rect(800,450,1600,900,0x98061129)
    frame(800,450,660,538)
    if r.phase=='end' then
      local won=board.status=='win' and not r.reason
      if #r.boards==2 then won=r.winner==side and not r.reason end
      local result=(r.winner==1 and '蓝队获胜' or r.winner==2 and '金队获胜' or '旗鼓相当')
      if #r.boards==1 then result=won and (route and '灯塔已点亮' or '繁花盛开') or '步数用尽' end
      local stars=r.mode=='solo' and r.rules.stars(board,u.assisted) or (won and 3 or 0)
      for j=-1,1 do
        put('fivestar',800+103*j,283+math.abs(j)*23,80,80,
          j+2<=stars and gold or P.edge,15*j,j+2<=stars and 'light' or '')
      end
      text(r.reason or result,800,396,42,cream,598)
      local record=r.reason and '重新集结后再出发' or string.format('第 %d 关    ·    %d 步    ·    点亮 %d / %d',r.level,board.used,board.score,board.total)
      if #r.boards==2 and not r.reason then record='蓝队  '..r.boards[1].score..'     ·     金队  '..r.boards[2].score end
      if r.mode=='solo' and won then
        record=string.format('第 %d 关   ·   %d 步   ·   ',r.level,board.used)..
          (stars==3 and '独立三星' or ('不用提示，'..board.par..' 步内三星'))
      end
      text(record,800,464,25,P.pale,560)
      if r.offline then
        button('再来一次','again',657,562,236,not won)
        if won or #r.boards==2 then button(r.level==r.rules.levels and '从头挑战' or '下一关','next',943,562,236,true)
        else button('换模式','menuEnd',943,562,236,false) end
        button('返回选关','home',800,653,236,false)
      else
        if r.host==u.me then
          if not r.reason and (#r.boards==2 or won) then
            button('返回房间','again',657,562,236,false)
            button('下一关','next',943,562,236,true)
          else button('返回房间','again',800,562,250,true) end
        else text('等待房主返回房间',800,563,24,gold) end
        button('退出房间','leave',800,653,250,false)
      end
    elseif u.dialog=='help' then
      text('玩法',800,264,38,cream)
      text(route and '金色航道已通电，银色航道待连接。' or '花瓣发亮时，再碰一次就会熄灭。',800,353,26,P.pale,570)
      text(route and '罗盘和星星固定。点按其他格顺时针转。' or '重复点同一格，可以还原这次变化。',800,407,26,P.pale,588)
      text(r.offline and '合作轮流走，对决双方的步数机会相同。' or
        '合作时等待方可标记一格，行动方决定走哪格。',800,461,25,P.pale,588)
      text('第 3 关起粉钻联动。单人使用提示得一星。',800,515,24,P.pale,588)
      button('继续','close',800,626,276,true)
    else
      text('选择旅程',800,249,42,cream)
      for j=1,r.rules.levels do
        local a=800+(j-3.5)*88
        dot(a,341,68,r.level==j and gold or P.edge)
        dot(a,341,63,r.level==j and cream or P.face)
        text(j,a,340,27,r.level==j and ink or white,66)
        if u.best[j] then
          for k=1,3 do put('fivestar',a+(k-2)*17,388,16,16,k<=u.medals[j] and gold or P.edge) end
        end
        hit('level'..j,a,341,73,73)
      end
      button('同屏合作','coop',663,444,242,false)
      button('同屏对决','race',937,444,242,false)
      button('玩法说明','help',663,537,242,false)
      button('单人出发','solo',937,537,242,true)
      if u.online then button('创建房间','host',800,635,300,true)
      else text('同屏时，请轮流操作',800,634,23,P.pale) end
      button('继续','close',1239,689,164,false)
      sound(1239,594)
    end
  elseif u.pulse then
    local x,y=point(u.pulse)
    for j=1,12 do star(x,y,15,j%3==0 and white or gold,'burst'..j) end
    if board.link[u.pulse] then
      x,y=point(board.link[u.pulse])
      for j=1,9 do star(x,y,19,rose,'burst'..j) end
    end
    for j=1,#board.tiles do
      if u.lit[j] then
        local xx,yy=point(j)
        star(xx,yy,pitch*.45,white,'wave'..u.lit[j])
      end
    end
  end
  return list
end
return V
