-- Direct-play subpages. Units match the 1600 x 900 parent; no second scaling pass.
local M={}
local function native(rect,k,x,y,d,id)
  rect(k,x,y,d,d,0xffffffff).image={s=id,source='StaticReference'}
end
function M.badge(rect,k,x,y)
  rect(k..'Rim',x,y,26,26,0xfffffcf5,true)
  rect(k,x,y,20,20,0xffd63b35,true)
  rect(k..'Glint',x-3,y-4,6,5,0xffffb39b,true)
end
function M.opening(C,T,rect,text)
  -- The two marks shown here are the ones on the teaching piece and its landing site.
  T.panel('practiceElements',1349,259,409,282,28)
  native(rect,'practiceIce',1236,173,66,103010)
  text('practicePlus',1290,173,36,'+',32,C.gold)
  native(rect,'practiceFire',1349,173,66,103009)
  T.arrow('practiceContact',1408,173,1,29,C.gold)
  native(rect,'practiceMelt',1464,173,68,103024)
  text('practiceReaction',1349,231,378,'冰与火相碰，触发融化',30,C.teal)
  rect('practiceRule',1349,262,331,2,C.gold)
  text('practiceAttach',1349,293,383,'有些方块会带上元素能量',25)
  text('practiceTransfer',1349,333,383,'消行时，元素可能转给对方',25)
  text('practiceContactTip',1349,373,383,'不同元素相碰，可能发生反应',25)
end
local function countdown(q)
  local left=q.m and q.m.left
  return left and left>0 and '还剩 '..math.ceil(left)..' 秒' or '即将开局'
end
function M.joining(q,C,T,text,button)
  T.cardFrame('waitingRoom',800,440,829,457,C.paper,C.teal)
  for i=-1,1,2 do T.flourish('waitLeaf'..i,800+201*i,287,i,1.1) end
  text('waitLabel',800,284,342,'等待其他玩家',48)
  T.timer('waitClock',695,365,21)
  text('waitTime',834,365,225,countdown(q),38,C.teal)
  text('waitHint',800,452,768,'趁大家还在准备，先看看完整的玩法说明吧',30)
  text('waitResume',800,507,662,'开局时会自动回到棋盘',25,C.teal)
  button('help',800,591,358,78,'查看玩法说明',true,33)
end

local function fitted(label,w,font)
  -- Allow for mixed CJK, numbers and key names, including labels from the reaction table.
  local _,ascii=label:gsub('[%z\1-\127]','')
  local units=(#label-ascii)/3+ascii*.63
  return math.min(font,math.floor((w-15)/math.max(1,units)))
end

-- The same strip is available under the skill summary and the expanded
-- profile. Cosmetics are independent of whether this skill is playable.
local function appearance(q,C,v,role)
  local book,T,text=q.wallpaper,v.T,v.text
  local entry=book.entries[q.panelIndex+1]
  T.heart('lookHeart',292,601,38)
  local function control(k,x,key,label,on)
    local down=q.pressed==k
    local hot=down or v.pc and q.hover==k
    local y=607+(down and 3 or 0)
    local bg=hot and 0xffffdb8c or on and C.ink or 0xffffebbd
    local fg=on and not hot and C.paper or C.ink
    v.pill(k..'Edge',x,y,320,67,on and not hot and C.teal or C.gold)
    v.pill(k..'Face',x,y,314,61,bg)
    if v.pc and key then label=key..'　'..label end
    text(k..'Label',x,y,300,label,fitted(label,300,28),fg)
    if key then v.hit(k,x,607,324,78) end
  end
  if book.unlocked(role) then
    local wall,avatar=book.selected==role,book.avatar==role
    text('lookTitle',440,588,245,'「'..entry.title..'」',28)
    text('lookOwned',440,625,245,'壁纸与头像已解锁',24,C.teal)
    control('equipWall',856,'1',wall and '恢复默认壁纸' or '使用动态壁纸',wall)
    control('equipAvatar',1196,'2',avatar and '恢复随机头像' or '设为头像',avatar)
  else
    local score=book.heart(role)
    local target=book.favorite()
    local hint='全部已满'
    for _,e in ipairs(book.entries) do
      if e.id==target then hint='青睐中 · '..(target=='columbina' and '少女' or e.name) end
    end
    text('lookScore',440,586,245,'心动值 '..score..'/100',27)
    text('lookSource',440,618,245,target==role and '满点自动换人' or hint,22,C.teal)
    v.pill('lookTrack',413,642,288,8,0xfff1ddc3)
    if score>0 then
      local length=8+280*score/100
      v.pill('lookMeter',269+length/2,642,length,8,0xffff8530)
    end
    text('lookTitle',845,588,350,'动态壁纸「'..entry.title..'」',27)
    text('lookAvatar',845,624,350,'满 100 解锁壁纸与头像',24,C.teal)
    if score==100 then control('unlockLook',1196,'1','消耗 100 心动值解锁',false)
    elseif target==role then control('favor',1196,nil,'正在青睐',true)
    else control('favor',1196,'1','设为青睐',false) end
  end
end

local function catalog(q,C,v)
  local T,rect,text,pill=v.T,v.rect,v.text,v.pill
  local entries=q.helpItems or {}
  local pages=math.max(1,math.ceil(#entries/6))
  local page=math.min(pages,math.max(1,q.helpPage or 1))
  local unread=q.unread or 0
  pill('readStatus',351,134,210,51,0xffe1f3eb)
  if unread>0 then M.badge(rect,'unreadDot',275,134) end
  text('unreadCount',unread>0 and 368 or 351,134,164,unread>0 and unread..' 条未读' or '全部已读',26)
  local hint=v.pc and '最近遇到的未读内容优先    W / S 选择    A / D 翻页    X 打开' or
    '红点表示未读，最近遇到的内容排在前面'
  text('catalogHint',800,198,1070,hint,26,C.teal)
  for i=1,6 do
    local position=(page-1)*6+i
    local item=entries[position]
    if not item then break end
    local k='read'..item.index
    local y=267+84*(i-1)
    local down=q.pressed==k
    local active=q.hover==k or not q.hover and q.helpFocus==position
    local cy=y+(down and 3 or active and -2 or 0)
    local tint=down and 0xffffd680 or active and 0xffffebbd or item.unread and 0xffe3f4ed or 0xfff2eee4
    T.round(k..'Band',800,cy,1156,75,18,tint)
    rect(k..'Seal',275,cy,63,63,0xfffffcf5,true)
    if item.icon then native(rect,k..'Icon',275,cy,55,item.icon)
    else T.diamond(k..'Mark',275,cy,28,C.teal) end
    if item.unread then M.badge(rect,k..'Unread',300,cy-21) end
    text(k..'Title',471,cy,278,item.title,fitted(item.title,278,30),C.ink,nil,'Left')
    local sub=item.subtitle or ''
    text(k..'Sub',874,cy,526,sub,fitted(sub,526,24),0xff3b625a,nil,'Left')
    text(k..'Time',1225,cy,164,item.time or '',23,0xff486b68)
    T.arrow(k..'Tip',1336,cy,1,25,active and C.ink or C.gold)
    v.hit(k,800,y,1156,78)
  end
  if pages>1 then
    v.button('previous',625,771,72,72,'←',false,39)
    v.button('forward',975,771,72,72,'→',false,39)
  end
  text('pageCount',800,771,240,page..' / '..pages,30,C.teal)
end

function M.draw(q,env,v)
  local T,rect,text,pill=v.T,v.rect,v.text,v.pill
  local C=env.config.QUICK
  local gold,ink,paper=C.gold,C.ink,C.paper
  local roster=q.panel=='roster'
  local index=q.panelIndex
  if not roster or index~=1 then T.cardFrame('folio',800,450,1300,770,0xfffffcf5,C.teal) end
  for i=-1,1,2 do T.flourish('heading'..i,800+206*i,132,i,1.28) end
  local title=roster and '角色技能' or '玩法说明'
  if not roster and not q.helpList then
    -- The list is sorted independently of the illustrations, including after a read.
    for _,item in ipairs(q.helpItems or {}) do
      if item.index==index then title=item.title break end
    end
  end
  text('folioTitle',800,129,302,title,fitted(title,302,52))
  v.button('dismiss',1360,137,62,62,'×',false,40)
  if q.page=='joining' then text('waitTime',1193,135,224,countdown(q),27,C.teal) end
  if roster and (q.page=='arena' or q.page=='multi' or q.page=='vote') then
    text('liveMatch',1193,135,222,q.page=='vote' and '投票仍在继续' or '联机对局继续中',24,C.teal)
  end
  for i=-1,1,2 do for j=-1,1,2 do
    local k='corner'..i..'_'..j
    for a=0,2 do
      local x=800+i*(650-12-23*a)
      local y=450+j*(385-58+23*a)
      local angle=-i*j*(76-a*31)
      rect(k..'edge'..a,x,y,66,26,gold,true,nil,angle)
      rect(k..'bud'..a,x,y,61,21,0xfffff3bd,true,nil,angle)
      rect(k..'leaf'..a,x,y,54,14,C.teal,true,nil,angle)
      rect(k..'shine'..a,x,y,48,3,0xffffe89c,true,nil,angle)
    end
    T.diamond(k,800+i*647,450+j*382,20,C.teal)
  end end
  local function line(y,str,width)
    for i=-1,1,2 do
      local lo,hi=width/2+74,550
      rect('rule'..i,800+i*(lo+hi)/2,y,hi-lo,2,0x88d3af60)
      T.flourish('leaf'..i,800+i*(lo-35),y,i,.85)
    end
    text('folioTip',800,y,width+20,str,fitted(str,width+20,31))
  end
  local function star(k,x,y,d)
    T.star(k..'light',x,y,d+9,0xcaffffee)
    T.star(k,x,y,d,0xffffcb3c)
  end
  local function nameplate(k,x,y,w,label)
    T.rim(k,x,y,w,63)
    for j=-1,1,2 do T.diamond(k..'cap'..j,x+j*w/2,y,13,gold) end
    text(k..'name',x,y,w-12,label,math.min(34,math.floor((w-16)*3/#label)))
  end
  local function flower(k,x,y,a)
    for i=1,5 do
      local theta=a+i*math.pi*.4
      rect(k..i,x+math.cos(theta)*14,y+math.sin(theta)*14,32,16,0xfffffff9,true,nil,-theta*180/math.pi)
    end
    rect(k..'sun',x,y,16,16,0xffffbd35,true)
  end
  if roster then
    local role=C.skillRoles[index]
    local info=v.roles[role]
    local data=env.skillProfile(role)
    local soon=data.soon
    local function seconds(n)
      return (n%1==0 and tostring(math.floor(n)) or string.format('%.1f',n))..' 秒'
    end
    rect('divider',635,377,2,316,gold)
    for i=-1,1,2 do T.diamond('pivot'..i,635,377+i*156,10,gold) end
    if index~=1 then
      rect('aureole',413,353,340,340,0x70fff09a,true)
      v.portrait('hero',index,413,353,159)
      for i=-1,1,2 do
        local x,y=413+134*i,353+99*i
        for j=-1,1,2 do
          rect('petal'..i..j,x+j*36,y-j*28,67,27,C.teal,true,nil,57)
          rect('stem'..i..j,x+j*36,y-j*28,68,3,0xffffe27a,false,nil,57)
        end
        flower('blossom'..i,x,y,.4)
        star('tiny'..i,x+26*i,y-33*i,15)
      end
    end
    nameplate('identity',413,530,323,info.name..(soon and '' or '   Lv.'..data.lv))
    text('roleHint',375,133,306,v.pc and 'A/D 换人　X 详情' or '点头像切换角色',24,C.teal)
    if q.profileDetails then
      text('skillName',1026,215,528,info.skill,44)
      local quote=info.title..' · '..info.quotes[1].b
      text('roleQuote',998,277,576,quote,fitted(quote,576,25),C.teal)
      local tips=index==1 and {
        '草元素球寻找空格，最多帮你消三行。',
        '单人可接管落子，操作方块就能收回。',
        '双人共操时开放全部按键，联机冷却 12 秒。',
      } or info.tips
      for i,tip in ipairs(tips) do
        local y=272+i*58
        T.diamond('tipMark'..i,711,y,12,info.color2)
        text('idea'..i,1040,y,622,soon and i==3 and '技能尚未开放，敬请期待。' or tip,26)
      end
      local c=data.cnt
      text('progress',1026,520,668,'累计 '..(c.games or 0)..' 局    消行 '..(c.lines or 0)..'    四消 '..(c.tetris or 0),27,C.teal)
    else
      local x,y=811,320
      for i=1,4 do rect('halo'..i,x,y,263-13*i,263-13*i,0x21d4fa46,true) end
      if index==1 then
        T.skill('crest',x,y,96,1,v.art)
      else
        T.rim('stone',x,y,165,165)
        v.gem('element',x,y,98,C.colors[index],true)
      end
      T.flourish('eLeaf',755,410,1,1.15)
      star('eGlint',901,237,28)
      text('skillName',1140,278,421,info.skill,55,0xff17563d)
      text('ability',1140,355,451,index==1 and '草元素球自动补齐空格' or info.skillDesc,index==3 and 22 or 30)
      if soon then
        T.panel('soon',1028,483,353,74,15)
        text('availability',1028,483,322,'敬请期待',30)
      else
        for i=1,2 do
          local tag='stat'..i
          local u=881+(i-1)*321
          T.panel(tag,u,483,284,74,15)
          if i==1 then
            for j=-1,1,2 do rect('glass'..j,u-96,483+j*20,35,4,gold) end
            for j=-1,1,2 do rect('hour'..j,u-96,483,47,4,gold,false,nil,55*j) end
          else T.turn('time',u-96,483,38,gold) end
          text(tag..'text',u+24,483,219,i==1 and '接管 '..seconds(data.dur) or '冷却 '..seconds(data.cd),29)
        end
      end
    end
    T.rim('details',1330,274,43,43)
    text('info',1330,274,42,q.profileDetails and '×' or 'i',29)
    v.hit('details',1330,274,74,74)
    appearance(q,C,v,role)
    pill('row',800,741,1010,145,0xfff8eedb)
    for i=-1,1,2 do T.diamond('rowcap'..i,800+i*462,741,12,gold) end
    for i=1,#C.skillRoles do
      local u=800+(i-2.5)*214
      if i==index then
        for j=1,3 do rect('lit'..j,u,741,185-9*j,185-9*j,0x50bcef45,true) end
        rect('rim',u,741,156,156,0xff90cf28,true)
      end
      v.portrait('icon'..i,i,u,741,69)
      if q.wallpaper.favorite()==C.skillRoles[i] then
        rect('favoriteRing',u+78,690,46,46,0xfffffff9,true)
        T.heart('favorite',u+78,690,32)
      end
      v.hit('pick'..i,u,741,170,156)
    end
    return
  end
  if q.helpList then return catalog(q,C,v) end
  v.button('catalog',348,134,204,62,'返回目录',false,28)
  local steps={
    {'旋转','对准','消行','填满一整行，就能消除'},
    {'存取','加速','直落','每手存取一次，存满两槽才能换出。直落会立即锁定',
      detail=v.pc and '按 F 依次存满。存满后，按 F 换第一槽，按 G 换第二槽。' or
        '先依次存满两槽，再点想取出的槽位，换入手中的方块。'},
    {'移动','旋转','配合','合作各控一块，连着头像时两人分工'},
  }
  local learned=q.lessons or {}
  local row=steps[index] or learned[index-3]
  local function grid(k,x,w,h,pitch)
    local d=pitch or 39
    for i=0,h do rect(k..'h'..i,x,363+(i-h*.5)*d,w*d,1.8,C.grid) end
    for i=0,w do rect(k..'v'..i,x+(i-w*.5)*d,363,1.8,h*d,C.grid) end
  end
  for i=1,3 do
    local x,k=800+(i-2)*385,'step'..i
    if i<3 then
      for j=-1,1,2 do rect(k..'next'..j,x+192,371+j*11,39,10,gold,false,nil,j*48) end
    end
    nameplate(k,x,539,220,row[i])
  end
  if index==1 then
    -- A tapered path leaves the teaching piece clear. The three swooshes
    -- have matching tangents; the small gold tip makes rotation unambiguous.
    for j=1,3 do
      local start=j*2*math.pi/3-2.16
      for i=1,27 do
        local a=start+i*.057
        local col=(math.floor(40+210*i/27)<<24)|0x71be49
        rect('spin'..j..'_'..i,415+113*math.cos(a),357+113*math.sin(a),
          16,3+i*.49,col,true,nil,-90-math.deg(a))
      end
      local a=start+1.55
      for i=1,10 do
        local u=a+.021*i
        rect('tip'..j..'_'..i,415+113*math.cos(u),357+113*math.sin(u),
          45-i*4,4,0xff65b944,false,nil,-math.deg(u))
      end
    end
    for i,c in ipairs{{-1,0},{0,0},{1,0},{0,1}} do
      v.gem('tee'..i,415+c[1]*54,332+c[2]*54,52,C.colors[1],true)
    end
    grid('drop',800,7,7)
    for i=1,4 do v.gem('drop'..i,800,206+39*(i-1),37,C.colors[1],true) end
    for i=1,3 do T.projection('ghost'..i,800,323+39*i,38) end
    for i,x in ipairs{-3,-2,-1,1,2,3} do
      for j=1,({1,2,3,3,2,2})[i] do
        v.gem('wall'..i..j,800+x*39,518-j*39,37,C.colors[({7,3,3,2,2,6})[i]],true)
      end
    end
    grid('line',1185,7,6)
    for i=-3,3 do
      if i%3~=0 then v.gem('rest'..i,1185+i*39,376,37,C.colors[i<0 and 3 or 2],true) end
      v.gem('win'..i,1185+i*39,415,37,C.colors[6],true)
    end
    for i=1,5 do rect('light'..i,1185,415,361,50/i,0x37fff888) end
    rect('beam',1185,415,325,3,0xffffffff)
    for j=-1,1,2 do star('glint'..j,1185+150*j,415,45) end
  elseif index==2 then
    for i=1,2 do
      local x=415+(i-1.5)*154
      T.panel('slot'..i,x,301,139,148,19,i==1 and 0xffffedb5 or paper)
      v.shape('store'..i,i==1 and 'O' or 'S',x,280,36)
      text('slotKey'..i,x,346,124,v.pc and (i==1 and 'F' or 'G') or '槽位 '..i,26)
    end
    T.arrow('swap',415,435,1,72,gold,true)
    v.shape('swapIn','T',520,435,37)
    v.shape('swapOut','O',320,435,37)
    for i=1,2 do
      local x=415+385*i
      grid('fall'..i,x,6,6)
      for n=1,4 do rect('tail'..i..n,x,304,99-15*n,128,0x28a1def7) end
      v.shape('falling'..i,i==1 and 'J' or 'T',x,i==1 and 343 or 435,45)
      if i==2 then rect('bottom',x,483,222,6,gold) end
      for k=1,i do for j=-1,1,2 do
        rect('arrow'..i..k..j,x+j*19,(i==1 and 410 or 311)+26*k,54,12,C.teal,false,nil,j*42)
      end end
    end
  elseif index==3 then
    v.portrait('player',1,415,314,76,360)
    v.portrait('partner',2,800,314,76,360)
    T.arrow('move',415,438,1,106,C.teal,true)
    T.turn('turn',800,438,72,C.violet)
    grid('team',1185,6,6)
    v.shape('shared','T',1185,370,64)
    star('joint',1185,274,44)
    T.check('done',1263,447,62)
  else
    local function icon(k,x,y,d,id) native(rect,k,x,y,d,id) end
    local function gem(k,x,y,d,el,product)
      local name=({'T','Z','I','S','O','J','L'})[el]
      v.gem(k,x,y,d,env.config.SHAPES[name].color,true)
      icon(k..'Icon',x,y,math.min(80,d*.88),product or 103007+el)
    end
    local p=row.pair
    if p then
      gem('upper',415,286,89,p.a)
      local product=(p.variant or 0)>0 and p.icon or nil
      gem('lower',415,440,89,p.b,product)
      for i=-1,1,2 do rect('down'..i,415+i*8,362,26,7,gold,false,nil,i*38) end
      grid('meet',800,6,6)
      gem('above',800,319,85,p.a)
      gem('below',800,407,85,p.b,product)
      rect('outshine',1185,356,223,223,0x2bffd565,true)
      local function output()
        -- 右幅画的是操作后盘面，产物、来弹和护盾各有不同去向。
        local kind=p.kind
        local col=env.config.SHAPES
        local function tile(k,x,y,shape,d)
          v.gem('result'..k,x,y,d or 50,col[shape].color,true)
        end
        if kind=='overload' then
          for sign=-1,1,2 do
            for j=1,3 do rect('ember'..sign..j,1185+sign*(18+j*14),388-j*21,16,16,0xb4ff9d30,true) end
            tile('launch'..sign,1185+sign*89,291,sign==1 and 'Z' or 'T',47)
          end
          icon('reaction',1185,384,80,p.icon)
          star('burst',1185,439,27)
        elseif kind=='shatter' then
          for i=-1,1 do for j=-1,1 do
            local x,y=1185+65*i,358+65*j
            if i~=0 and j~=0 then tile(i..'_'..j,x,y,'I',58)
            elseif i==0 and j==0 then icon('reaction',x,y,69,p.icon)
            else star('chip'..i..'_'..j,x,y,29) end
          end end
        elseif kind=='freeze' then
          for i=1,4 do
            local x=1185+(i-2.5)*52
            tile(i,x,374,'I')
            rect('shine'..i,x,356,43,6,0xaaffffff)
          end
          icon('reaction',1185,301,80,p.icon)
          star('dust',1099,359,20)
          text('duration',1185,435,190,'冻结 5 秒',28,0xff116998)
        elseif kind=='burn' or kind=='charged' or kind=='burgeon' or kind=='hyper' then
          local volley=kind=='burgeon' or kind=='hyper'
          local el=kind=='charged' and 1 or kind=='burn' and 2 or 4
          for i=-1,1 do
            local x=1185+i*73
            tile(i,x,416,i==0 and 'J' or 'T',65)
            if kind~='hyper' or i==0 then
              local y=volley and 328 or 416
              if volley then
                rect('trail'..i,x,361,9,58,0x8fc1e55a,true)
              elseif i~=0 then
                rect('trace'..i,x-35*i,416,37,9,kind=='charged' and 0xffb563e4 or 0xffff832e,true)
              end
              icon('shot'..i,x,y,55,103007+el)
            end
          end
          if not volley then icon('reaction',1185,307,80,p.icon)
          elseif kind=='hyper' then icon('target',1185,416,56,103008) end
          star('dust',1234,289,21)
        elseif kind=='bloom' or kind=='quicken' then
          tile('bud',1185,366,'S',99)
          icon('reaction',1185,366,80,p.icon)
          icon('first',1094,289,61,103008)
          icon('second',1276,289,61,kind=='bloom' and 103009 or 103011)
          star('burst',1131,422,32)
        else
          star('burst',1109,313,29)
          star('dust',1253,425,19)
          icon('reaction',1160,342,80,p.icon)
          local mark=p.kind=='crystal' and C.shields[p.b] or row.art
          icon('reward',1249,402,76,mark)
        end
      end
      output()
    elseif row.el or row.key=='transfer' then
      local el=row.el or 2
      for i=-2,2 do
        if i==0 then gem('fire',415,361,48,el)
        else v.gem('side'..i,415+50*i,361,48,C.colors[2+i+2],true) end
      end
      for i=1,4 do rect('ray'..i,800,317+i*26,45-i*8,56,0x38f1b63a,true) end
      icon('aim',800,298,80,103007+el)
      gem('received',1185,361,99,el)
      star('hit',1231,322,41)
    elseif row.key=='attach' then
      for i=0,3 do
        v.gem('iceBar'..i,325+i*60,360,58,C.colors[4],true)
        v.gem('iceTurn'..i,800,272+i*60,58,C.colors[4],true)
      end
      icon('iceMark',325,360,54,103010)
      icon('rotatedMark',800,272,54,103010)
      T.turn('iceSpin',895,310,65,C.teal)
      gem('contactIce',1144,382,80,3)
      gem('contactFire',1226,382,80,2)
      icon('contactResult',1185,280,85,103024)
      star('spark',1185,342,26)
    elseif row.key=='charge' then
      grid('chargeBoard',415,5,5,48)
      for i=-2,2 do
        v.gem('chargeRow'..i,415+48*i,459,46,C.colors[3],true)
      end
      rect('lineFlash',415,459,260,5,0xfffff1ad)
      star('clearHit',526,457,36)
      for i=-1,1,2 do rect('falling'..i,415+i*16,369,47,12,C.teal,false,nil,i*42) end
      icon('particle',800,346,85,103008)
      for i=-2,2 do
        local u,y=800+i*49,430-math.abs(i)*28
        rect('chargeAura'..i,u,y,35,35,0x44b775fe,true)
        rect('chargeOrb'..i,u,y,18,18,0xff9852da,true)
        star('chargeGlint'..i,u-6,y-6,10)
      end
      T.skill('castReady',1185,360,93,1,v.art)
      T.leaf('castLeaf',1271,279,49,39)
    elseif row.key=='chain' then
      for i=1,3 do
        local x=800+(i-2)*385
        for j=-1,1,2 do gem('volt'..i..'_'..j,x+j*42,391,82,1) end
        if i==2 then gem('newIce',x-42,307,82,3)
        elseif i==3 then icon('conduct',x,281,78,103028) end
      end
    elseif row.key=='gauge' then
      gem('freshWater',415,357,118,6)
      T.arc('full',415,357,96,1,C.teal)
      gem('freshFire',758,390,82,2)
      gem('oldWater',842,390,82,6)
      icon('vapor',800,279,83,103027)
      gem('leftWater',1185,357,118,6)
      T.arc('rest',1185,357,96,.5,C.teal)
    elseif row.key=='abyss' then
      v.shape('target','T',418,302,48)
      v.gem('chaser',336,437,46,env.config.COL_GRAY,true)
      for i=1,3 do rect('path'..i,336+13*i,437-22*i,8,8,C.violet,true) end
      T.turn('escape',800,268,60,C.teal)
      v.shape('evade','T',800,355,48)
      T.arrow('dodge',800,450,1,66,C.teal,true)
      T.panel('corruptSlot',1185,361,253,193,24)
      v.shape('tainted','T',1209,361,48)
      v.gem('taint',1113,385,46,env.config.COL_GRAY,true)
    elseif row.key=='gift' then
      gem('water',415,360,106,6)
      for j=-2,2 do
        if j~=0 then v.gem('giftLine'..j,800+j*51,416,49,C.colors[j+3],true) end
      end
      gem('ice',800,416,49,3)
      for j=1,4 do rect('giftWake'..j,800,298+18*j,29-5*j,21,0x6684c7ff,true) end
      icon('flyingIce',800,280,70,103010)
      for j=-1,1 do v.gem('frost'..j,1185+j*65,404,63,C.colors[4],true) end
      icon('frozen',1185,311,94,103022)
      star('frostStar',1092,370,29)
    elseif row.key=='air' then
      for i=1,2 do
        local x=415+(i-1)*385
        local gap=i==1 and 25 or 0
        v.shape('skyThunder'..i,'T',x-gap,316-gap,46)
        icon('skyThunderMark'..i,x-gap,339-gap,41,103008)
        v.shape('skyRock'..i,'O',x+23+gap,408+gap,46)
        icon('skyRockMark'..i,x+gap,385+gap,41,103012)
      end
      icon('skyCrystal',1185,325,100,103016)
      icon('skyShield',1185,426,75,C.shields[1])
      star('crystalFlash',1244,366,28)
    else
      local num=v.element.NUM
      local rows=num.rows+3
      local d=256/rows
      grid('before',415,6,rows,d)
      grid('after',1185,6,rows,d)
      for j=1,rows do for i=0,5 do
        if j>({4,6,0,2,1,8})[i+1] then
          local col=C.colors[1+(i+j)%7]
          local dx,y=d*(i-2.5),363+(j-.5-rows/2)*d
          v.gem('stack'..i..j,415+dx,y,d-2,col,true)
          if j>num.rows then v.gem('rest'..i..j,1185+dx,y,d-2,col,true) end
        end
      end end
      icon('cost',800,333,98,row.art)
      text('loss',800,420,225,'−'..num.top,45,0xffcf4d36)
    end
  end
  line(row.detail and 613 or 647,row[4],index==1 and 408 or index==3 and 634 or 868)
  if row.detail then
    text('folioDetail',800,668,1130,row.detail,fitted(row.detail,1130,26),C.teal)
  end
  local count=3+#learned
  local window=math.min(12,count)
  local first=math.max(1,math.min(index-5,count-window+1))
  local spread=math.max(238,76+(window-1)*36)
  text('pageCount',800,802,152,index..' / '..count,20,C.teal)
  v.button('previous',800-spread,752,74,74,'←',false,39)
  v.button('forward',800+spread,752,74,74,'→',false,39)
  for i=first,first+window-1 do
    local x=800+(i-first-(window-1)*.5)*72
    T.diamond('page'..i,x,752,i==index and 31 or 23,i==index and C.teal or paper)
    v.hit('pick'..i,x,752,64,70)
  end
end
return M
