-- 只认结算过的战斗事件。同一次进图内跨局保留发现，旁观和落点预览不记。
local M={}
local N={'雷','火','冰','草','岩','水','风'}
local rules={
  vapor={'增幅伤害','水打火是 2 倍，火打水是 1.5 倍，余水还能反应','水火相遇，蒸发让这次攻击更强',103103},
  melt={'增幅伤害','火打冰是 2 倍，冰打火是 1.5 倍，余火还能反应','火冰相遇，融化让这次攻击更强',103103},
  swirl={'传播元素','吹向周围八格，浅印可再反应 22 秒，消行时不发射','浅印也能反应，再接一块试试',103007},
  conduct={'降低物抗','接下来 18 秒，消行和碎冰的物理伤害提高一半','趁现在消行或碎冰，物理伤害更高',103085},
  crystal={'获得护盾','护盾挡伤害与飞来碎块，2 秒后每秒减少 4 点','护盾能挡伤害，也能拦住超载碎块',103065},
  quicken={'继续激化','印记保留 20 秒，接雷补能，接草回血，可多次触发','再接雷补能，接草回血',103025},
  overload={'炸飞实格','先消行，再炸飞周围一圈。碎块可能落在任一盘','小心，炸飞的格子也可能落回自己这边',103103},
  freeze={'冻结敌盘','冻结 5 秒。解冻后 5 秒内再次冻结，持续 3 秒','对手停住了，趁现在抢下一手',103010},
  charged={'放电充能','雷伤并充能，水雷共存 6 秒后再放电。中途可接火','雷微粒能充能，水雷还在时试试火',103046},
  burn={'火势蔓延','第 4 秒和第 8 秒，火沿同一行各传一格。消行可发射','沿行传火，空格能截断火路',103009},
  bloom={'留下草原核','18 秒后或消行时补一格。接雷追击，接火分打三列','等它补洞，或用雷和火提前引爆',103011},
  aggravate={'追加充能','雷碰激化印，补 10 点能量，还能继续接雷','激化印还在，还能再接雷',103046,'雷 + 激化印'},
  spread={'回复生命','草碰激化印，回复 40 点生命，还能自动补一格','激化印还在，还能再接草',103105,'草 + 激化印'},
  shatter={'砸碎冰晶','岩碰冰晶或直落砸中它，震碎中心和上下左右的实格','冰晶能被直落砸碎，试试先超导',103103,'岩 + 冰晶'},
  hyper={'追踪目标','用雷触碰草原核，草弹优先追击对面能继续反应的列','一枚草弹优先追击能反应的列',103011,'雷 + 草原核'},
  burgeon={'分列攻击','用火触碰草原核，打出三枚草弹，分别落在相邻三列','三枚草弹飞向相邻三列',103009,'火 + 草原核'},
}
function M.new(element)
  local D={pages={},seen={},pending={}}
  local function add(key,info)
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
