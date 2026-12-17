-- 只认结算过的战斗事件。同一次进图内跨局保留发现，旁观和落点预览不记。
local M={}
local N={'雷','火','冰','草','岩','水','风'}
local rules={
  vapor={'增幅伤害','水打火是 2 倍，火打水是 1.5 倍，余下半份水','水火相遇，蒸发让这次攻击更强',103103},
  melt={'增幅伤害','火打冰是 2 倍，冰打火是 1.5 倍，余下半份火','火冰相遇，融化让这次攻击更强',103103},
  swirl={'向外传播','风把元素带到周围八格，还能再触发一轮反应','风把元素带到周围，试试让它连起来',103007},
  conduct={'降低物抗','接下来 12 秒，消行造成的物理伤害提高一半','现在消行，对手会受到更多物理伤害',103085},
  crystal={'获得护盾','护盾替你挡下伤害，对同种元素格外有效','结晶给你护盾，能抵挡伤害',103065},
  quicken={'继续激化','6 秒内，再让草或雷碰到印记，能追加伤害','让草或雷再碰一次发亮的印记',103025},
  overload={'引爆附着','引爆周围强附着，削弱护盾，方块还留在原位','引爆周围的附着，超载威力更大',103103},
}
function M.new(element)
  local D={pages={},seen={},icons={},pending={}}
  for _,p in ipairs(element.REACTIONS) do D.icons[p.icon]=p end
  local function add(key,info)
    D.seen[key]=true
    D.pages[#D.pages+1]=info
    D.pending[#D.pending+1]=#D.pages
  end
  local function learn(e,bi,solo)
    if e.kind=='reaction' and e.owner==bi then
      local p=D.icons[e.icon]
      if not p or D.seen[p.kind] then return end
      local r=rules[p.kind]
      local tip=solo and (p.kind=='conduct' and '对战中，超导能提升消行伤害' or
        p.kind=='crystal' and '对战中，结晶护盾能抵挡攻击')
      add(p.kind,{N[p.a]..' + '..N[p.b],p.label,r[1],r[2],brief=tip or r[3],pair=p,
        art=r[4]})
    elseif e.kind=='shot' and e.fromBoard==bi and not D.seen.shot then
      add('shot',{'填满一行','同列飞出','命中对方','消掉图标还亮着的方块，元素会飞向对方同一列',
        brief=solo and '练习中，飞出的元素会转化为分数' or '消行把元素送到对面，瞄准同一列',
        el=e.el,art=103102})
    elseif e.kind=='rescue' and e.board==bi and not D.seen.rescue then
      add('rescue',{'触顶','消耗生命','腾出空间','触顶消耗 '..element.NUM.top..' 点生命，清掉顶部 '..element.NUM.rows..' 行。生命耗尽就落败',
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
