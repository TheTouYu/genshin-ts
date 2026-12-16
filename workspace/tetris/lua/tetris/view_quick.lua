-- Direct-play screens use a single 1600 x 900 coordinate system (origin at top left).
-- Shapes remain native controls. Fitted art is static; taps and text never enter the fit.
local M={}
function M.new(env)
  local cfg,kit=env.config,env.kit
  local C=cfg.QUICK
  local art=env.load('view_quick_art')
  local ink,paper,gold,teal,purple=C.ink,C.paper,C.gold,C.teal,C.violet
  local white=0xffffffff
  local map={}
  for i,k in ipairs{'g','v','b','c','o','y','r'} do map[C.colors[i]]=art.colors[k] end
  local sceneKey,scenery
  local function render(q,o,action,press)
    local page,sel,me,m=q.page,q.choice,q.self,q.m
    local w,h=o.W,o.H
    local s=math.min(w/1600,h/900)
    local out={}
    local function add(n) out[#out+1]=n end
    local function rect(key,x,y,b,d,color,circle,layer,angle)
      add{key=key,name=key,tpl='cell',layer=layer or 'card',pos={(x-800)*s,(450-y)*s},
        size={b*s,d*s},color=color,image={s=circle and 'circle' or 'rect'},rot=angle}
    end
    local function text(k,x,y,b,str,font,col,layer)
      add(kit.text{key=k,x=(x-800)*s,y=(450-y)*s,w=b*s,text=tostring(str),
        font=math.max(11,math.floor(s*font)),color=col or ink,layer=layer or 'touch',align='Middle'})
    end
    local function pill(k,x,y,b,d,col)
      local a=(b-d)/2
      if a>0 then rect(k..'C',x,y,b-d+1,d,col) end
      rect(k..'L',x-a,y,d,d,col,true)
      if a>0 then rect(k..'R',x+a,y,d,d,col,true) end
    end
    local function hit(k,x,y,b,d,hold)
      local function down(v) press(k,v) end
      add{key='quick.'..k,name='quick.'..k,tpl='hit',layer='modal',
        pos={(x-800)*s,(450-y)*s},size={b*s,d*s},
        on={CursorClick=not hold and function() action(k) end or nil,
          CursorDown=function() down(true) end,CursorUp=function() down(false) end,
          CursorExit=function() down(false) end}}
    end
    local function button(k,x,y,b,d,label,on,font,hold)
      local accent=on or q.pressed==k
      local fill=accent and art.colors.start[1] or art.colors.key[1]
      pill(k..'rim',x,y,b+8,d+8,accent and 0xffd3831a or gold)
      pill(k..'light',x,y,b+3,d+3,white)
      pill(k..'key',x,y,b-4,d-4,q.pressed==k and 0xffffb540 or fill)
      -- A newly created gradient would cover the existing caption on highlight.
      if b>d then
        for i=1,18 do
          local yy=(i-9.5)*.049
          local width=b-d+math.sqrt(1-yy*yy*4)*(d-9)
          rect(k..'shade'..i,x,y+yy*d,width,d*.049+1,0xffff0000+math.floor(253-5*i)*256+math.floor(203-10.5*i))
          out[#out].visible=accent and true or false
        end
      end
      if b>d then
        for i=-1,1,2 do
          rect(k..'tip'..i,x+i*b/2,y,14,14,gold,false,nil,45)
          rect(k..'jade'..i,x+i*b/2,y,8,8,accent and white or teal,false,nil,45)
        end
      end
      text(k..'Label',x,y,b-8,label,font or 31,accent and 0xff78440b or ink)
      hit(k,x,y,b+8,d+8,hold)
    end
    local function paint(k,faces,x,y,scale,limit)
      for i=1,math.min(#faces,limit or #faces) do
        local a=faces[i]
        rect(k..i,x+a[1]*scale,y+a[2]*scale,a[3]*scale,a[4]*scale,a[6],true,nil,a[5])
      end
    end
    local function portrait(k,id,x,y,r,limit)
      local face=art.faces[id]
      rect(k..'outer',x,y,2*r+6,2*r+6,gold,true)
      rect(k..'inner',x,y,r*2,r*2,paper,true)
      if face then
        paint(k..'p',face,x-r*1.09,y-r*1.09,r*2.18/960,limit)
      else
        local tone=map[C.colors[id]] or art.colors.y
        rect(k..'disk',x,y,r*1.88,r*1.88,tone[3],true)
        rect(k..'center',x,y,r*1.18,r*1.18,tone[1],false,nil,45)
        text(k..'sigil',x,y,1.7*r,C.symbols[id],r,white)
      end
    end
    local function frame(k,x,y,b,d,fill,edge)
      rect(k..'outer',x,y,b+14,d+14,gold)
      rect(k..'ivory',x,y,b+9,d+9,paper)
      rect(k..'edge',x,y,b+4,d+4,edge or teal)
      rect(k..'base',x,y,b,d,fill)
      for i=-1,1,2 do for j=-1,1,2 do
        local id=k..i..':'..j
        local u,v=x+i*b/2,y+j*d/2
        rect(id..'gold',u,v,17,17,gold,false,nil,45)
        rect(id..'gem',u,v,10,10,edge or teal,false,nil,45)
      end end
    end
    local function landscape()
      local home=page=='home'
      local signature=table.concat({home and 'home' or page=='vote' and 'vote' or 'scene',w,h},'/')
      if signature~=sceneKey then
        local foreground=out
        out={}
        rect('wash',800,450,w/s+6,h/s+6,C.sky,false,'wash')
        if home then
          paint('cover',art.cover,0,0,.2)
        else
          local width=math.max(w/s,h/s*16/9)
          paint('vista',art.vista,800-width/2,450-width*9/32,width/4000)
          rect('mist',800,450,w/s+8,h/s+8,0x48fcfff6)
        end
        if page=='vote' then
          for i,k in ipairs{'coop','versus'} do
            local x=i==1 and 492 or 1108
            frame(k..'art',x,360,565,406,paper,i==1 and teal or purple)
            paint(k..'photo',art[k],x-278,161,556/3000)
          end
        end
        scenery,sceneKey=out,signature
        out=foreground
      end
      out.background=scenery
    end
    local function gem(k,x,y,d,col,rich)
      local tone=map[col]
      if not tone then rect(k,x,y,d,d,col) return end
      -- Cut stone: base, lit bevel, center, shade, and specular edge.
      rect(k,x,y,d,d,tone[3])
      rect(k..'top',x,y-d*.085,d*.97,d*.81,tone[6])
      rect(k..'cut',x+d*.08,y-d*.07,d*.78,d*.78,tone[4])
      rect(k..'f',x,y+d*.045,d*.65,d*.56,tone[1])
      rect(k..'h',x,y-d*.39,d*.88,d*.103,tone[2])
      if rich then
        rect(k..'foot',x,y+d*.26,d*.62,d*.10,tone[5])
        rect(k..'glint',x-d*.315,y-d*.36,d*.08,d*.26,white)
      end
    end
    local function shape(k,name,x,y,d)
      local p=cfg.SHAPES[name]
      if not p then return end
      local mx,my=0,0
      for _,a in ipairs(p.cells) do mx=math.max(mx,a[2]) my=math.max(my,a[1]) end
      for i,a in ipairs(p.cells) do gem(k..i,x+(a[2]-(1+mx)/2)*d,y+(a[1]-(1+my)/2)*d,d-2,p.color,true) end
    end
    local function title()
      -- Original cover carries the lettering. The playfield and both targets stay live.
      for side=1,2 do
        local x=side==1 and 600 or 1000
        local colors=side==1 and {3,3,6,6,6,1,7,7,1,1} or {2,2,6,6,3,3,7,7,1,1}
        local height=side==1 and {4,3,5,6,6,1,4,5,3,2} or {3,3,4,4,3,4,4,5,4,5}
        local k='home'..side
        frame(k,x,504,333,642,C.board,side==1 and teal or purple)
        for i=1,9 do rect(k..'v'..i,x-166.5+i*33.3,504,1.8,642,C.grid) end
        for i=1,19 do rect(k..'h'..i,x,183+i*32.1,333,1.8,C.grid) end
        for i=1,10 do
          for j=1,height[i] do
            gem(k..'s'..i..'_'..j,x+(i-5.5)*33.3,825-(j-.5)*32.1,31.7,C.colors[j<2 and 2 or colors[i]],false)
          end
        end
        if side==1 then
          for j=1,4 do gem('bar'..j,617,327+33*j,32,C.colors[1],true) end
        else shape('tee','T',1017,405,33) end
      end
      if q.depart then pill('leaving',800,620,331,85,paper) text('departing',800,620,301,'正在退出',36) return end
      button('start',800,620,433,110,'开始游戏',true,47)
      button('more',800,756,239,70,'更多',false,32)
      if not q.depart and (q.count>=2 or m) then button('online',1360,789,288,71,'多人游戏',false,30) end
    end
    local function more()
      frame('more',800,450,955,628,paper)
      text('moreTitle',800,204,444,'更多',46)
      button('close',1200,209,70,70,'×')
      portrait('dream',1,485,402,116,410)
      portrait('storm',2,762,402,116,410)
      text('vs',624,398,82,'VS',44,ink)
      text('challenge',1060,347,345,'挑战 AI',42)
      button('ai',1060,452,244,78,'开始对战',true)
      button('roster',578,641,354,92,'角色技能')
      button('help',1023,641,354,92,'玩法说明')
    end
    local function vote()
      local n=math.min(8,#q.members)
      local watch=sel==2
      if q.waiting then button('exit',130,75,172,64,'退出',false,26) end
      pill('top',800,74,515,94,paper)
      text('question',800,74,480,'这局怎么玩？',52)
      pill('timer',1443,78,222,64,paper)
      text('timerText',1443,78,215,q.waiting and '等人加入' or q.left>0 and (q.left..' 秒') or '投票中',28)
      for i=0,1 do
        local k=i==0 and 'coop' or 'versus'
        local x=i==0 and 492 or 1108
        local col=i==0 and teal or purple
        if sel==i then
          for j=-1,1,2 do
            rect(k..'lit'..j,x+284*j,360,9,410,0xffffbf32)
            rect(k..'edge'..j,x,360+203*j,575,9,0xffffbf32)
          end
        end
        local votes=m and (i==0 and m.votes.coop or m.votes.pvp) or 0
        pill(k..'band',x,514,547,91,sel==i and art.colors.start[1] or paper)
        text(k..'label',x,514,538,(sel==i and '已选  ' or '')..(i==0 and '合作打 AI' or '分队对抗')..'    '..votes..' 票',34,col)
        hit(k,x,360,565,406)
      end
      button('watch',800,640,284,69,watch and '已选观战' or '仅观战',watch)
      for i=1,n do
        local v=q.members[i]
        local x=800+(i-(n+1)/2)*(n>6 and 176 or 196)
        local k='member'..v.id
        if v.id==me then rect(k..'me',x,765,134,134,teal,true) end
        portrait(k,q.faces[v.id],x,765,58,176)
        if v.activity>=2 then
          rect(k..'badge',x+44,807,40,40,v.activity==3 and purple or teal,true)
          text(k..'state',x+44,807,40,v.activity==3 and '观' or '战',23,white)
        end
        text(k..'name',x,862,168,q.name(v.id),30)
      end
    end
    local function pair(mate,role,x,y)
      if not mate or mate==0 then return end
      pill('pair',x,y,355,77,paper)
      portrait('self',q.faces[me] or 1,x-136,y,30,130)
      text('mine',x-68,y,79,role=='rotate' and '我 转' or '我 移',25)
      portrait('mate',q.faces[mate] or 2,x-3,y,30,130)
      text('other',x+97,y,133,q.name(mate)..(role=='rotate' and ' 移' or ' 转'),23,purple)
    end
    local function board(k,cx,top,pitch,rows,cols,cells,edge,rich)
      local width,height=pitch*cols,pitch*rows
      frame(k,cx,top+height/2,width,height,C.board,edge)
      local x0=cx-width/2
      for x=1,cols-1 do rect(k..'v'..x,x0+x*pitch,top+height/2,1.55,height,C.grid) end
      for y=1,rows-1 do rect(k..'h'..y,cx,top+y*pitch,width,1.55,C.grid) end
      local function pos(x,y) return x0+(x-.5)*pitch,top+(y-.5)*pitch end
      for y,row in ipairs(cells) do
        for x,col in ipairs(row) do
          if col and col~=0 then
            local u,v=pos(x,y)
            gem(k..'c'..x..'_'..y,u,v,pitch-2,col,rich)
          end
        end
      end
      return pos
    end
    local function opening()
      local p=q.piece
      local pos=board('first',800,124,60,12,10,p.grid,teal,true)
      pair(p.mate,p.role,800,58)
      if not p.mate or p.mate==0 then
        for i=1,3 do rect('goal'..i,724+38*i,63,19,19,i==2 and gold or teal,false,nil,45) end
      end
      if p.cleared then
        pill('clear',800,456,334,104,art.colors.start[1])
        text('four',800,456,310,'四消！',59)
        return
      end
      local y=p.landing()
      for i,a in ipairs(p.cells()) do
        local x,v=pos(p.left()+a[2]-1,a[1]+2)
        local _,gy=pos(p.left()+a[2]-1,y+a[1]-1)
        rect('shadow'..i,x,gy,55,55,0x6c73eea4)
        gem('moving'..i,x,p.miss and p.age<p.miss and gy or v,58,C.colors[1],true)
      end
      local hint=p.hint()
      for i=1,4 do
        local x,v=pos(6,i+8)
        rect('gap'..i,x,v,54,54,0x4fffcc37)
      end
      if p.can('left') then
        button('left',131,745,138,138,'←',hint=='left',58)
        button('right',315,745,138,138,'→',hint=='right',58)
        button('hard',1364,745,282,106,'直落',hint=='hard',38)
      end
      if p.can('rot') then button('rot',1364,p.can('hard') and 586 or 745,282,106,'旋转',hint=='rot',38) end
    end
    local function arena(a)
      local spec=a.spectator
      local own=spec and 1 or a.myBoard
      local solo=a.single and not a.boards[2]
      local team=not a.single and m and m.me or {}
      local function field(b,cx,top,d)
        local bd=a.boards[b]
        local color=b==own and teal or purple
        local pos=board('b'..b,cx,top,d,20,bd.cols,bd.cells,color,false)
        for _,g in ipairs(a.groups) do
          if g.board==b and g.piece and g.piece.cells then
            local mine=g==a.myGroup and not spec
            local k='g'..g.id..'_'
            if mine and g.ghost then
              for i,c in ipairs(g.ghost.cells or {}) do
                local r=c.row or c[2]
                if r>=1 and r<=20 then
                  local x,y=pos(c.col or c[1],r)
                  rect(k..'ghost'..i,x,y,d-4,d-4,0x6333d492)
                end
              end
            end
            local x0,x1,y0=1e4,-1,1e4
            for i,c in ipairs(g.piece.cells) do
              local r=c.row or c[2]
              if r>=1 and r<=20 then
                local x,y=pos(c.col or c[1],r)
                x0,x1,y0=math.min(x0,x),math.max(x1,x),math.min(y0,y)
                if mine then rect(k..'rim'..i,x,y,d+1,d+1,0xffffcb56) end
                gem(k..'piece'..i,x,y,d-2,a.colorOf(g.piece.color or g.piece.name) or teal,true)
              end
            end
            if mine and not a.single and x1>=0 then
              text('myPiece',(x0+x1)/2,y0-d/2-20,62,'我',24,white,'toast')
              out[#out].bg=teal
            end
          end
        end
      end
      if solo then field(1,800,62,39)
      elseif spec then
        field(1,463,160,math.min(34,492/a.boards[1].cols))
        field(2,1137,160,math.min(34,492/a.boards[2].cols))
      else
        local other=3-own
        local coop=a.mode==0
        local pitch=math.min(35,527/a.boards[own].cols)
        field(own,coop and 697 or 672,148,pitch)
        field(other,coop and 1195 or 1155,156,math.min(coop and 22 or 26,375/a.boards[other].cols))
      end
      local function score(k,x,tag,b)
        pill(k,x,65,266,62,paper)
        text(k..'score',x,65,252,tag..'   '..(a.teams[b].score or 0),28,b==own and ink or purple)
      end
      score('us',spec and 460 or 223,solo and '得分' or spec and '青队' or '我方',own)
      if not solo then score('them',spec and 1140 or 1295,a.mode==0 and 'AI' or spec and '紫队' or '对方',3-own) end
      if not a.single then
        local t=math.max(0,math.ceil(a.clock and a.clock.left or 0))
        pill('clock',800,65,171,62,paper)
        text('remaining',800,65,164,string.format('%d:%02d',t//60,t%60),31)
      end
      if spec then
        pill('view',149,65,180,59,paper)
        text('watching',149,65,177,'观战中',27)
        button('exit',1440,65,212,61,'退出观战',false,24)
        local counts={0,0}
        for _,id in ipairs(m.players) do
          local t=m.assignments[id].team
          counts[t]=counts[t]+1
          local x,y=t==1 and 116 or 1484,m.mode==0 and 104+counts[t]*88 or 179+counts[t]*124
          portrait('viewer'..id,q.faces[id] or 8,x,y,m.mode==0 and 28 or 35,138)
          text('pname'..id,x,y+(m.mode==0 and 43 or 57),157,q.name(id),23)
        end
        text('vs',800,452,134,'VS',54,ink)
        button('next',800,782,145,62,q.next and '已预约' or '下局加入',q.next,23)
        return
      end
      button('back',1505,65,114,62,'退出',false,25)
      pair(team.mate,team.role,205,196)
      local g=a.myGroup or {}
      local actions={}
      for _,k in ipairs(a.padActions or {}) do actions[k]=true end
      local function preview(k,x,y,label,name)
        frame(k,x,y,153,112,paper)
        text(k..'tag',x,y-32,149,label,21)
        shape(k..'tet',name,x,y+16,23)
      end
      if actions.hold then preview('save',solo and 457 or 192,solo and 152 or 330,'存取',g.holdName) end
      preview('preview',solo and 1143 or 192,solo and 152 or actions.hold and 468 or 350,'下一块',g.nextName)
      local all=actions.rot and actions.left
      if actions.left then button('left',111,771,125,125,'←',false,56,true) end
      if actions.right then button('right',274,771,125,125,'→',false,56,true) end
      if actions.hold then button('hold',192,all and 607 or 772,206,92,'存取') end
      if actions.rot then button('rot',1417,all and 607 or 772,218,92,'旋转') end
      if actions.soft then button('soft',1251,772,157,96,'加速',false,30,true) end
      if actions.hard then button('hard',1452,772,157,96,'直落') end
      if actions.skill then
        local y=all and 431 or 566
        local v=math.floor(math.min(100,(g.charge or 0)*100/math.max(1,g.chargeMax or 40)))
        local label=(g.skillLeft or 0)>0 and tostring(math.ceil(g.skillLeft)) or (g.cd or 0)>0 and tostring(math.ceil(g.cd)) or v>=100 and '技能' or v..'%'
        rect('skillRim',1480,y,126,126,gold,true)
        rect('skillWhite',1480,y,121,121,paper,true)
        paint('skillDrop',art.skill,1414,y-66,132/960,130)
        pill('energy',1480,y+64,92,35,v>=100 and gold or teal)
        text('energyValue',1480,y+64,90,label,22,white)
        hit('skill',1480,y,135,146)
      end
      if q.confirmLeave then button('quit',1487,160,187,64,'确认退出',true,24) end
    end
    local function result()
      local localEnd=q.localEnd
      local res=localEnd or q.result or {}
      local mine=m and m.me and m.me.team or 1
      local scores=res.scores or {}
      local title=res.title or res.draw and '平局' or (not res.winner and '本局结束' or res.winner==0 and '平局'
        or q.spectator and (res.winner==1 and '青队获胜' or '紫队获胜')
        or res.winner==mine and '我们赢了！' or '对方获胜')
      frame('prize',800,391,1010,514,paper)
      text('outcome',800,220,922,title,61)
      rect('sep',800,294,730,2,gold)
      if localEnd then
        text('points',800,408,564,scores[1],81)
        text('lines',800,525,544,'消除 '..res.lines..' 行',33)
      else
        for i=1,2 do
          local t=i==1 and mine or 3-mine
          local x=i==1 and 570 or 1030
          local list={}
          for _,id in ipairs(m.players) do if m.assignments[id].team==t then list[#list+1]=id end end
          text('team'..i,x,346,290,(m.mode==0 and t==2) and 'AI' or q.spectator and (i==1 and '青队' or '紫队') or (i==1 and '我方' or '对方'),26)
          text('total'..i,x,418,362,scores[t] or '—',63,i==1 and ink or purple)
          for j,id in ipairs(list) do
            local u=(#list>4 and 800 or x)+(j-(#list+1)/2)*107
            portrait('result'..id,q.faces[id] or 8,u,529,39,160)
            text('resultName'..id,u,596,106,q.name(id),21)
          end
        end
        text('vs',800,419,96,'VS',42,gold)
      end
      button('again',800,758,380,102,'再来一局',true,42)
      button('exit',1167,758,204,77,'退出')
    end
    landscape()
    if page=='home' then title()
    elseif page=='more' then more()
    elseif page=='vote' then vote()
    elseif page=='single' or page=='multi' then opening()
    elseif page=='arena' or page=='soloPlay' then arena(q.arena)
    elseif page=='result' then result()
    else
      pill('wait',800,444,456,97,paper)
      text('waitLabel',800,444,432,page=='joining' and '即将开局' or '等待开局',38)
      if page~='joining' then button('exit',800,600,204,68,'退出') end
    end
    return out
  end
  return render
end
-- Translate a read-only solo board into the same view contract as the network arena.
function M.single(games,board,skill,fb)
  local a={single=true,mode=0,myBoard=1,boards={},teams={},groups={},
    padActions={'left','right','rot','soft','hard','hold','skill'},colorOf=function(c) return c end}
  for i,game in ipairs(games) do
    a.boards[i]={cells=game.board,cols=#game.board[1]}
    a.teams[i]={score=game.score or 0}
    local g={id=i,board=i,nextName=game.nextName,holdName=game.st and game.st.name}
    if game.piece then
      local p=game.piece
      local dy=board.dropRows(game.board,p.cells,p.x,p.y)
      g.piece={color=p.color,cells={}}
      g.ghost={cells={}}
      for j,c in ipairs(p.cells) do
        local x,y=p.x+c[2]-1,p.y+c[1]-1
        g.piece.cells[j]={col=x,row=y}
        g.ghost.cells[j]={col=x,row=y+dy}
      end
    end
    a.groups[i]=g
  end
  local g=a.groups[1]
  a.myGroup=g
  local role=skill and skill.party and skill.party[skill.active or 1] or 'nahida'
  g.charge=skill and skill.energy and skill.energy[role] or 0
  g.cd=skill and skill.cd and skill.cd[role] or 0
  g.skillLeft=fb and fb.take and fb.take.t or 0
  return a
end
return M
