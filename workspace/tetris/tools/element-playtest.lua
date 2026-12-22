-- 本地整局试算。只给玩家发合法操作，AI 的搜索与动作来自正式 core_arena。
-- lua53 tools/element-playtest.lua [每组盘数] [限时样本初始血量] [两人组额外思考分秒]。
-- lua53 tools/element-playtest.lua --abyss 起始局号 局数　交替测试八人合作和对抗，检查深渊附块和补格时的碰撞。
-- lua53 tools/element-playtest.lua --duel 局数　同一组种子左右换位，对照主动对印与只整地。
-- lua53 tools/element-playtest.lua --solo 局数　单人比生命死斗，逐局输出双方账目。可在两个版本复用同一组种子。
-- 可选参数只用于对照数值，不改生产规则。输出均值，不能推断真人操作水平。
local function mod(k) return require('lua.tetris.'..k) end
local C,E,SM=mod('config'),mod('core_element'),mod('core_mp_skill')
local P=mod('core_pieces').new{shapes=C.SHAPES,cols=10}
local spec={pieces=P,arenaBoard=mod('core_arena_board'),boardModule=mod('core_board'),
  rngModule=mod('core_rng'),skill=SM,combat=E,burst=mod('core_burst'),num=C.NUM,
  bag=C.BAG,garbageColor=C.COL_GRAY}
local A=mod('core_arena')
local reactions={}
local function tally(reaction)
  reactions[reaction]=(reactions[reaction] or 0)+1
end
local count,compareHP,wait,first
local duel,solo=arg[1]=='--duel',arg[1]=='--solo'
if duel or solo then count,wait=tonumber(arg[2]) or 40,0
elseif arg[1]=='--abyss' then
  first,count,wait=tonumber(arg[2]),tonumber(arg[3]),0
  assert(first and first>=1 and first%1==0,'--abyss requires a positive first index')
else
  count,compareHP,wait=tonumber(arg[1] or 8),tonumber(arg[2]),tonumber(arg[3]) or 0
end
assert(count and count>0 and count%1==0,'expected a positive count')
if compareHP then assert(compareHP>0 and compareHP%1==0) end
-- 浅搜索。仅看这一块能填多少行、产生几处洞、能否贴上带图标的格子。
local function plan(a,g,bonus,lane)
  local s,ab,p=a._active,a._board,g.piece
  local b=s.boards[g.board]
  local c=s.combat.boards[g.board]
  local _,slot,total=ab.slotX(b,g.id,p.n)
  local lo,hi=(slot-1)*b.cols/total,slot*b.cols/total
  local best,bestScore={x=p.x,rot=0},-math.huge
  local cells=p.cells
  for rot=0,3 do
    for x=-2,b.cols do
      if not ab.collides(b,g.id,cells,x,p.y) then
        local y=ab.landingY(b,g.id,cells,x,p.y)
        local marked=false
        if bonus>0 then
          for i,v in ipairs(cells) do
            local el=E.rune(p.aura,i,p.name)
            if el and el<=7 and E.adjacent(c,y+v[1]-1,x+v[2]-1,el) then marked=true;break end
          end
        end
        local value=(marked and bonus or 0) - (math.abs(x-p.x)+rot)*.1
        local filled={}
        for _,v in ipairs(cells) do
          local r,j=y+v[1]-1,x+v[2]-1
          if lane and (j<=lo or j>hi) then value=value-9 end
          if r>=1 then
            b.cells[r][j]=p.color
            filled[r]=true
            value=value-(b.rows-r)*.65
          end
        end
        for r in pairs(filled) do
          local full=true
          for j=1,b.cols do if b.cells[r][j]==0 then full=false;break end end
          if full then value=value+8 end
        end
        for _,v in ipairs(cells) do
          local r,j=y+v[1]-1,x+v[2]-1
          if b.cells[r+1] and b.cells[r+1][j]==0 then value=value-7 end
        end
        for _,v in ipairs(cells) do
          local r,j=y+v[1]-1,x+v[2]-1
          if r>=1 then b.cells[r][j]=0 end
        end
        if value>bestScore then best,bestScore={x=x,rot=rot},value end
      end
    end
    cells=P.rotateCells(cells,p.n,1)
  end
  return best
end
local function check(a)
  local s=a._active
  for i,b in ipairs(s.boards) do
    local seen={}
    for _,m in ipairs(s.combat.boards[i].marks) do
      local k=(m.row*64+m.col)*16+E.slot(m)
      assert(not seen[k] and m.left>0 and b.cells[m.row] and (b.cells[m.row][m.col] or 0)~=0,
        ('floating mark seed=%d t=%.2f b%d [%d,%d]'):format(s.seed,s.elapsed,i,m.row,m.col))
      assert(E.units(m)>0,'empty aura')
      if m.pulseAt then
        assert(m.el==6 and E.at(s.combat.boards[i],m.row,m.col,1),'stranded pulse')
      end
      seen[k]=true
    end
    for gid,p in pairs(b.pieces) do
      assert(not a._board.collides(b,gid,p.cells,p.x,p.y),
        ('overlap seed=%d t=%.2f b%d g%d %s'):format(s.seed,s.elapsed,i,gid,p.name))
      assert(#p.cells>=4 and #p.cells<=6)
    end
  end
end
local function match(o,n)
  local a=A.new(spec)
  local players={}
  for i=1,o.n do players[i]=i end
  assert(a:begin{id=n%30+1,round=1,players=players,mode=o.mode,host=1,stage='RUN',seed=n*3571+831,matchSeconds=o.seconds,goal=o.goal or (n-1)%#E.GOALS+1})
  local s=a._active
  local c=s.combat
  if compareHP and o.seconds>0 then
    for _,b in ipairs(c.boards) do b.max,b.hp=compareHP,compareHP end
  end
  local acts,last={},0
  local stats={chill=0,sproutRows=0,shards=0,reaction=0,shots=0,rescue=0,q=0,seedRows=0,fifth=0,early=0,
    gift=0,active=0,air=0,repeatPulse=0,duo=0,activeHp=0,physicalHp=0}
  for frame=1,6000 do
    if c.stop==0 and frame%2==0 then
      for j,g in ipairs(s.groups) do if not g.isAI and g.piece and c.boards[g.board].chill==0 then
        local h=acts[j]
        if not h or h.piece~=g.piece then
          h=plan(a,g,g.board==(o.side or 1) and o.bonus or 0,o.lane)
          h.piece,h.next,h.count=g.piece,frame+o.delay+(o.n==2 and wait or 0),0
          acts[j]=h
        end
        if SM.canCast(g.skill) then a:input(g.rotationPlayer,'skill')
        elseif frame>=h.next then
          h.count=h.count+1
          if h.rot>0 then
            a:input(g.rotationPlayer,'rot'); h.rot=h.rot-1
          elseif h.x~=g.piece.x and h.count<9 then
            a:input(g.actionPlayer,g.piece.x<h.x and 'right' or 'left')
          else a:input(g.actionPlayer,'hard') end
        end
      end end
    end
    if c.stop==0 and c.boards[1].chill>0 then stats.chill=stats.chill+.1 end
    a:step(.1)
    for _,e in ipairs(c.fx) do
      if e.id>last and ((e.kind=='reaction' and e.owner==1) or e.fromBoard==1 or e.kind=='rescue' and e.board==1) then
        if e.kind=='reaction' then
          stats.reaction=stats.reaction+1
          local src=e.gift and 'gift' or e.air and 'air' or 'active'
          stats[src]=stats[src]+1
          if e.gift then assert((e.amount or 0)==0,'gift dealt damage') end
          if e.pulse then stats.repeatPulse=stats.repeatPulse+1 end
          tally(e.label)
          if not stats.first then stats.first=s.elapsed end
          if s.elapsed<=30 then stats.early=1 end
        elseif e.kind=='shard' then stats.shards=stats.shards+1
        elseif e.kind=='shot' then stats.shots=stats.shots+1
        elseif e.kind=='rescue' then stats.rescue=stats.rescue+1 end
      end
    end
    last=c.serial
    for _,e in ipairs(a:drainEvents()) do if e.board==1 then
      if e.type=='clear' and e.seed then
        if e.sprout then stats.sproutRows=stats.sproutRows+e.n
        else stats.seedRows=stats.seedRows+e.n end
      end
      if e.type=='skill' and e.cast then stats.q=stats.q+1 end
      if e.type=='lock' and #e.cells>=5 then stats.fifth=stats.fifth+1 end
    end end
    check(a)
    if s.result then break end
  end
  assert(s.result,'no settlement '..n)
  assert(stats.seedRows<=stats.q*3)
  if s.result.reason=='health' then assert(c.boards[1].hp==0 or c.boards[2].hp==0) end
  assert(o.seconds~=0 or s.result.reason=='health','deathmatch must end on knockout')
  stats.time=s.elapsed
  stats.full=s.result.reason=='time' and 1 or 0
  stats.win=s.result.winner==1 and 1 or 0
  stats.first=stats.first or s.elapsed
  stats.lines=s.result.lines[1]
  local metrics=c.metrics[1]
  stats.duo=metrics.team or 0
  stats.activeHp,stats.physicalHp=metrics.activeHp or 0,metrics.lineHp or 0
  assert(stats.activeHp+stats.physicalHp==c.boards[1].damage,'unattributed damage')
  local both=E.stats(c)
  for b=1,2 do
    assert(both[b][2]==s.result.lines[b],'scoreboard lines disagree')
    assert(both[b][3]<=math.ceil(s.elapsed*10)+1)
    assert(both[b][4]>=0 and both[b][5]>=0)
  end
  if stats.full==1 or o.seconds==0 then
    local life
    for j=1,#E.GOALS do
      local v=both[1][j]-both[2][j]
      local team=v>0 and 1 or v<0 and 2 or 0
      if j==1 then life=team end
      if j==c.goal then assert(team==(s.result.winner or 0),'wrong end goal') end
      stats['tie'..j]=team==0 and 1 or 0
      stats['flip'..j]=team~=0 and life~=0 and team~=life and 1 or 0
    end
  end
  stats.hp=c.boards[1].hp
  stats.foe=c.boards[2].hp
  return stats,c,s.result
end
if solo then
  local keys={'activeHp','lineHp','hp_shatter','hp_aggravate','hp_spread','hp_hyper','hp_burgeon',
    'r_shatter','r_aggravate','r_spread','r_hyper','r_burgeon','hyperHp','burgeonHp',
    'draw1','draw2','draw3','draw4','crystals','guard'}
  for _,kind in ipairs{'swirl','crystal','overload','conduct','vapor','melt','freeze','charged','pulse','burn','quicken','bloom'} do
    for _,prefix in ipairs{'r_','a_','g_','hp_'} do keys[#keys+1]=prefix..kind end
  end
  print('seed,side,seconds,winner,hp,healed,rows,'..table.concat(keys,','))
  for n=1,count do
    local st,c,res=match({n=1,mode=0,seconds=0,delay=28,goal=1,bonus=6},n)
    for i,b in ipairs(c.boards) do
      local row={n*3571+831,i,('%.1f'):format(st.time),res.winner or 0,b.hp,b.healing,b.cleared}
      for _,key in ipairs(keys) do row[#row+1]=c.metrics[i][key] or 0 end
      assert(row[8]+row[9]==b.damage)
      print(table.concat(row,','))
    end
  end
  return
end
if duel then
  -- 仅比较默认比生命。每个种子做两次，改变对印的一方，其余控制器完全相同。
  local wins,draws=0,0
  local function init() return {hp=0,active=0,physical=0,lines=0,control=0,recovery=0,guard=0,sent=0,received=0} end
  local planner,builder=init(),init()
  local function add(t,c,i)
    local b,m=c.boards[i],c.metrics[i]
    t.hp=t.hp+b.hp
    t.active=t.active+(m.activeHp or 0)
    t.physical=t.physical+(m.lineHp or 0)
    t.lines=t.lines+b.cleared
    t.control=t.control+b.control
    t.recovery=t.recovery+b.healing
    for _,k in ipairs{'guard','sent','received'}do t[k]=t[k]+(m[k] or 0) end
  end
  for n=1,count do for side=1,2 do
    local _,c,res=match({n=2,mode=1,seconds=240,delay=8,goal=1,side=side,bonus=6},n)
    add(planner,c,side)
    add(builder,c,3-side)
    if res.winner==side then wins=wins+1 elseif (res.winner or 0)==0 then draws=draws+1 end
  end end
  print('duel',count*2,'planner wins',wins,'draws',draws)
  for i,o in ipairs{planner,builder}do
    local arr={}
    for k,v in pairs(o)do arr[#arr+1]=('%s=%.2f'):format(k,v/(count*2)) end
    table.sort(arr);print(i==1 and 'planner' or 'builder',table.concat(arr,' '))
  end
  return
end
if first then
  for n=first,first+count-1 do
    local st=match({n=8,mode=(n//2)%2,seconds=0,delay=4+2*(n%6),bonus=n%8,lane=n%2==1},n)
    if n%16==0 then print(n,st.time,st.fifth,st.shards) end
  end
  print('PASS '..count..' abyss seeds',first,first+count-1)
  return
end
local function series(label,n,mode,seconds,delay,bonus,lane)
  local sum={}
  for i=1,count do
    local stats=match({n=n,mode=mode,seconds=seconds,delay=delay,bonus=bonus,lane=lane},i)
    for k,v in pairs(stats) do sum[k]=(sum[k] or 0)+v end
  end
  local line={label..' n='..count}
  for _,k in ipairs{'time','full','win','lines','hp','foe','early','first','reaction','active','air','duo','gift','repeatPulse','activeHp','physicalHp','shots','rescue','q','fifth','shards','chill','sproutRows'} do
    line[#line+1]=('%s=%.2f'):format(k,sum[k]/count)
  end
  line[#line+1]=('rows/Q=%.2f'):format(sum.seedRows/math.max(1,sum.q))
  print(table.concat(line,' '))
  if sum.full>0 or seconds==0 then
    local metric={label..(seconds==0 and ' knockout n='..count or ' timed n='..sum.full)..' flip vs HP/tie'}
    for j,name in ipairs(E.GOALS) do
      metric[#metric+1]=name..'='..sum['flip'..j]..'/'..sum['tie'..j]
    end
    print(table.concat(metric,' '))
  end
end
series('coop-align',2,0,240,8,0)
series('coop-match',2,0,240,8,6)
series('coop-slow ',2,0,240,16,2)
series('pvp-basic ',2,1,240,8,0)
series('pvp-match ',2,1,240,8,6)
series('pvp-8p    ',8,1,240,8,4)
series('coop-8p   ',8,0,240,8,4)
series('coop-zones',8,0,240,8,4,true)
series('pvp-zones ',8,1,240,8,4,true)
series('abyss-coop',2,0,0,8,6)
series('abyss-8p  ',8,1,0,8,4)
local groups={}
for _,set in ipairs{E.REACTIONS,E.EXTRAS} do
  for _,p in ipairs(set) do
    if not groups[p.kind] then
      groups[p.kind]=true
      print(('reaction %-10s %d'):format(p.kind,reactions[p.label] or 0))
    end
  end
end
