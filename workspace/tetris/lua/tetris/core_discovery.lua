-- 只认结算过的战斗事件。以稳定编号保存，旁观和落点预览不记。
local M={}
local N={'雷','火','冰','草','岩','水','风'}
local rules={
  vapor={'增幅伤害','水打火 36，火打水 27，余水还能反应','水火相遇，蒸发让这次攻击更强',103103},
  melt={'增幅伤害','火打冰 40，冰打火 30，余火还能反应','火冰相遇，融化让这次攻击更强',103103},
  swirl={'传播元素','吹向周围八格，浅印可再反应 22 秒，消行时不发射','浅印也能反应，再接一块试试',103007},
  conduct={'降低物抗','接下来 18 秒，消行和碎冰的物理伤害提高一半','趁现在消行或碎冰，物理伤害更高',103085},
  crystal={'获得护盾','护盾挡伤害与飞来碎块，2 秒后每秒减少 4 点','护盾能挡伤害，也能拦住超载碎块',103065},
  quicken={'继续激化','整块亮紫 20 秒。接雷增伤补能，接草回血补格','紫色四格共用印记，接雷补能，接草回血',103025},
  overload={'炸飞实格','火伤 24，额外削盾 16。先消行，再炸飞 3×3 内的实格','炸飞九格范围的方块，碎块可能飞回自己这边',103103},
  freeze={'冻结敌盘','冻结 5 秒。解冻后 5 秒内再次冻结，持续 3 秒','对手停住了，趁现在抢下一手',103010},
  charged={'放电充能','主动雷伤 28 并充能。水雷共存 6 秒再打 16，可接火','雷微粒能充能，水雷还在时试试火',103046},
  burn={'火势蔓延','主动点火 20 伤害。第 4 秒和第 8 秒沿行传火，可发射','沿行传火，空格能截断火路',103009},
  bloom={'留下草原核','整块亮绿，18 秒后或消行补格。雷追击，火打三列','绿色四格共用原核，接雷追击，接火打三列',103011},
  aggravate={'追加充能','雷碰紫格，额外伤害 50，补能 10，可再次触发','补能 10，激化印还能再接雷或草',103046,'雷 + 激化印'},
  spread={'回复生命','草碰紫格，额外伤害 38，最多回 40 血并尝试补格','回血并尝试补格，激化印还能再用',103105,'草 + 激化印'},
  shatter={'砸碎冰晶','岩碰冰晶或直落砸中它，粉碎 3×3 实格，物伤 56','九格范围直接粉碎，先超导可打 84',103103,'岩 + 冰晶'},
  hyper={'追踪目标','雷碰绿格，发射威力 82 的草弹，优先追击能反应的列','单发威力 82，优先追击能反应的列',103011,'雷 + 草原核'},
  burgeon={'分列攻击','火碰绿格，朝相邻三列各射一枚威力 26 的草弹','三列齐射，每发威力 26',103009,'火 + 草原核'},
}
-- 稳定编号只追加。首次发现顺序不参与存档身份，最后五条按五位一组存入 order。
local ids={'move','hold','coop','attach','transfer','charge','chain','gauge','abyss','gift','air',
  'vapor','melt','swirl','conduct','crystal','quicken','overload','freeze','charged','burn','bloom',
  'aggravate','spread','shatter','hyper','burgeon','shot','rescue'}
local index={}
for i,k in ipairs(ids) do index[k]=i end
local basics={
  {'移动与四消','旋转长条，填满整行',103001},
  {'双槽存取','先存两块，再选一块交换',103046},
  {'联机合作','看头像，确认自己能做什么',103102},
}
local library={
  {'找到图标','转动方块','贴边反应','有些方块会获得元素能量，图标会跟着方块旋转。','把两枚不同图标贴在一起试试。落稳时共边才算接触，斜角不算。',103002,'元素附着'},
  {'消除横行','同列飞出','附着实格','元素能量会转移。消行时，剩余的附着飞向对面。','同列没有方块时会寻找附近的实格。浅色的扩散印记不会飞出。',103006,'元素转移'},
  {'落块消行','收集微粒','释放技能','落块和消行会充能。雷元素微粒也能补充能量。','能量满且冷却结束时，点亮起的技能键。冻结期间先观察下一手。',103046,'充能与技能'},
  {'雷格相连','冰碰到雷','两格留雷','同种附着连成一片时，会合并计算元素量。','两份新鲜的雷连在一起，碰一份冰后，两格都能留下雷。',103001,'连片反应'},
  {'新鲜水格','碰火蒸发','余水再用','普通附着持续 36 秒，越淡代表剩余元素越少。','在新鲜的水旁落火，蒸发后余水还能接冰。水落在火旁则伤害更高。',103027,'元素量和顺序'},
  {'深渊追击','移动旋转','粘住入槽','追击时移动或旋转，可以改变深渊块粘住的位置。','已经粘住的部分会一起存入槽。还在飞行的追击会继续追踪。',103004,'深渊污染'},
  {'对面有水','消行送冰','自己冻结','消行本身有伤害，送达的元素只触发特殊效果。','受赠反应由接收方获得。对面有水时，试着先用掉自己的冰。',103022,'受赠反应'},
  {'各控一块','空中贴边','直接反应','合作时，两位队友可以在空中让两枚图标相碰。','看准图标再旋转，给队友留好位置。已经消耗的元素不会因存取恢复。',103007,'空中配合'},
}
local function valid(n,max)
  return type(n)=='number' and n>=0 and n<=max and n%1==0
end
-- The server owns a one-entry archive on the individual player. Never issue a
-- write until that seat has returned a valid read. Retry dropped requests with
-- a bounded cadence and coalesce simultaneous discoveries into a single packet.
function M.storage(send,pid,now,log,validateProfile,music)
  local ack,incoming,nextTry,tries,seat=nil,nil,0,0,0
  local function equal(a,b)
    return a and b and a.flags==b.flags and a.found==b.found and a.read==b.read and a.order==b.order
  end
  local function receive(pkt)
    if pkt.kind~=71 then return false end
    if seat<=0 or pkt.e~=seat or pid()~=seat or (pkt.f~=55 and pkt.f~=56) then return true end
    if (pkt.f==55 and ack) or (pkt.f==56 and not ack) then return true end
    local data={flags=pkt.a,found=pkt.b,read=pkt.c,order=pkt.d}
    if validateProfile then
      if not validateProfile(data) then return true end
    elseif not valid(pkt.a,31) or not valid(pkt.b,0x1fffffff) or not valid(pkt.c,0x1fffffff)
        or not valid(pkt.d,0x1ffffff) then return true end
    -- Only the five tutorial flags are monotone. Upper bits are balances.
    local foundMask=music and 0x1ffff81f or 0x1fffffff
    if ack and ((data.flags&ack.flags&31)~=(ack.flags&31) or (data.found&ack.found&foundMask)~=(ack.found&foundMask)
        or (data.read&ack.read&0x1fffffff)~=(ack.read&0x1fffffff)) then return true end
    if not ack or not equal(ack,data) then incoming=data end
    if log then log(('guide-save %s seat=%d flags=%d found=%d read=%d'):format(
      pkt.f==55 and 'load' or 'ack',seat,pkt.a&31,pkt.b&0x1ffff800,pkt.c)) end
    ack,tries,nextTry=data,0,now()+.35
    return true
  end
  local function sync(value)
    local p=pid()
    if not p or p<1 or p>16 then return end
    if seat==0 then seat=p end
    if p~=seat then return end
    if incoming then local v=incoming; incoming=nil; return v end
    if now()<nextTry or equal(value,ack) then return end
    tries=tries+1
    nextTry=now()+math.min(24,1.5*2^math.min(tries-1,4))
    if not ack then send(55,0,0,0,0)
    else send(56,value.flags,value.found,value.read,value.order) end
    if log and tries==3 then log('guide-save retry seat='..seat) end
  end
  return sync,receive
end
function M.new(element,clock)
  local D={pages={},seen={},pending={},items={},unread=0,revision=0}
  local found,read,order,flags,seq=0,0,0,0,0
  local function register(key,title,subtitle,icon,idx,initial)
    local id=assert(index[key])
    local v={id=id,index=idx,title=title,subtitle=subtitle,icon=icon,unread=true,seq=0}
    D.items[key]=v
    if not initial then
      found=found | (1<<(id-1))
      seq=seq+1; v.seq=seq; v.at=clock and clock() or 0
      order=((order<<5)|id)&0x1ffffff
    end
    D.unread=D.unread+1
    D.revision=D.revision+1
  end
  if clock then
    for i,t in ipairs(basics) do register(ids[i],t[1],t[2],t[3],i,true) end
    for i,t in ipairs(library) do
      local key=ids[i+3]
      D.pages[i]={t[1],t[2],t[3],t[4],detail=t[5],art=t[6],key=key}
      register(key,t[7],t[4],t[6],i+3,true)
    end
  end
  function D.list()
    local arr={}
    for _,v in pairs(D.items) do
      local age=v.at and math.max(0,math.floor((clock and clock() or 0)-v.at))
      v.time=age and (age<60 and '刚刚' or age<3600 and math.floor(age/60)..' 分钟前' or math.floor(age/3600)..' 小时前')
        or v.id<=11 and (v.id<=6 and '基础' or '进阶') or '此前发现'
      arr[#arr+1]=v
    end
    table.sort(arr,function(a,b)
      if a.unread~=b.unread then return a.unread end
      if a.seq~=b.seq then return a.seq>b.seq end
      if (a.id>11)~=(b.id>11) then return a.id>11 end
      return a.id<b.id
    end)
    return arr
  end
  function D.read(idx)
    for k,v in pairs(D.items) do
      if v.index==idx and v.unread then
        read=read|(1<<(v.id-1));v.unread=false
        D.unread=D.unread-1;D.revision=D.revision+1
        return true
      end
    end
    return false
  end
  function D.pack(q)
    local s=q.seen or {}
    flags=flags | (q.aiUnlocked and 1 or 0) | (s.solo and 2 or 0) | (s.onlinesingle and 4 or 0)
      | (s.onlinerotate and 8 or 0) | (s.onlineaction and 16 or 0)
    return {flags=flags,found=found,read=read,order=order}
  end
  local function add(key,info)
    info.key=key
    register(key,info[2],info[4],info.pair and info.pair.icon or info.art,4+#D.pages)
    D.seen[key]=true
    D.pages[#D.pages+1]=info
    D.pending[#D.pending+1]=#D.pages
  end
  local function learn(e,bi,solo)
    if e.kind=='reaction' and e.owner==bi then
      local p=element.byIcon(e.icon,e.variant)
      if not p or D.seen[p.kind] then return end
      local r=rules[p.kind]
      local tip=e.gift and '收到消行送来的元素，只触发效果，不扣血'
        or e.air and '在空中也能反应，试着和队友对齐图标'
        or solo and (p.kind=='conduct' and '对战中，超导能提升消行伤害' or
        p.kind=='crystal' and '对战中，结晶护盾能抵挡攻击' or
        p.kind=='freeze' and '对战中冻住对方，练习时可试着碎冰' or
        p.kind=='overload' and '试试炸掉顶上突出的实格' or
        (p.kind=='hyper' or p.kind=='burgeon') and '练习中，草弹会转化为分数')
      add(p.kind,{r[5] or N[p.a]..' + '..N[p.b],p.label,r[1],r[2],brief=tip or r[3],pair=p,
        art=r[4]})
    elseif e.kind=='shot' and not e.power and e.fromBoard==bi and not D.seen.shot then
      add('shot',{'填满一行','同列飞出','对方获得','消行送出的元素不会伤人。对方还能借它反应',
        brief=solo and '对战时，先让图标相碰，再考虑消行' or '残留附着会送给对方，先碰出反应更划算',
        el=e.el,art=103102})
    elseif e.kind=='rescue' and e.board==bi and not D.seen.rescue then
      add('rescue',{'触顶','消耗生命','腾出空间','触顶清掉顶部 '..element.NUM.rows..' 行。生命耗尽时，死斗按本局目标判胜',
        brief='触顶会消耗生命，趁现在整理盘面',art=103102})
    end
  end
  function D.restore(q,data)
    if type(data)~='table' or not valid(data.flags,31) or not valid(data.found,0x1fffffff)
      or not valid(data.read,0x1fffffff) or not valid(data.order,0x1ffffff) then return false end
    flags=flags|data.flags
    if flags&1~=0 then q.aiUnlocked=true end
    for i,k in ipairs{'solo','onlinesingle','onlinerotate','onlineaction'} do
      if flags&(1<<i)~=0 then q.seen[k]=true end
    end
    local prev,queue=order,D.pending
    D.pending={}
    for id=12,#ids do
      local key=ids[id]
      if not D.seen[key] and data.found&(1<<(id-1))~=0 then
        if key=='shot' then learn({kind='shot',fromBoard=1,el=3},1)
        elseif key=='rescue' then learn({kind='rescue',board=1},1)
        else
          for _,group in ipairs{element.REACTIONS,element.EXTRAS} do
            for _,p in ipairs(group) do
              if p.kind==key then learn({kind='reaction',owner=1,icon=p.icon,variant=p.variant},1) end
            end
          end
        end
        local v=D.items[key]
        if v then v.at,v.seq=nil,0 end
      end
    end
    D.pending=queue
    -- A first discovery may precede a delayed load. Merge by stable ID, keeping
    -- this session first and filling the remaining places from the archive.
    local used,n={},0
    order=0
    for _,packed in ipairs{prev,data.order} do
      for j=0,4 do
        local id=(packed>>(5*j))&31
        local v=D.items[ids[id]]
        if v and id>11 and not used[id] and n<5 then
          used[id]=true
          v.seq=5-n
          order=order|(id<<(5*n)); n=n+1
        end
      end
    end
    seq=math.max(seq,5)
    for _,v in pairs(D.items) do
      if data.read&(1<<(v.id-1))~=0 then D.read(v.index) end
    end
    return true
  end
  function D.tick(a,dt)
    local c=a and not a.spectator and a.combat
    if not c or not a.myBoard then
      D.delay,D.current,D.remaining,D.pending=nil,nil,nil,{}
      return
    end
    for _,e in ipairs(c.fx) do learn(e,a.myBoard,c.practice) end
    if c.stop>0 then return end
    if D.current then
      D.remaining=D.remaining-dt
      if D.remaining<=0 then D.current=nil end
    end
    if not D.current and #D.pending>0 then
      D.delay=(D.delay or .78)-dt
      if D.delay<=0 then
        D.current,D.remaining,D.delay=table.remove(D.pending,1),3.6,nil
      end
    end
    if D.current then
      local card=D.pages[D.current]
      return '已解锁「'..card[2]..'」  '..card.brief
    end
  end
  return D
end
return M
