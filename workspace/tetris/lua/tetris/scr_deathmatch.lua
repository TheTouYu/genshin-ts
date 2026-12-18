-- 本地死斗复用联机房主的输入、AI、战斗与反馈。内部对手不占房间座位。
local M={}
local held={left=true,right=true,soft=true}
function M.new(env,arenaSpec,now,onEnd,goal)
  local load,cfg=env.load,env.config
  local s=load('scr_arena').new{
    selfId=1,arena=load('core_arena'),arenaSpec=arenaSpec,elementWire=load('core_element_wire'),
    wire=load('core_arena_wire'),config=cfg,now=now,send=function() return true end,log=env.log,
  }
  local fx=load('fx').arenaFeedback{audio=env.audio,sfx=env.sfx,direct=true,log=env.log}
  local lv=env.skillProfile('nahida').lv
  assert(s:setMatch{id=math.floor(now()*1000)%31+1,round=1,host=1,mode=0,stage='RUN',players={1},levels={[1]=lv},matchSeconds=0,goal=goal})
  local D={}
  local key,age=nil,0
  function D.press(k,down)
    if not down then
      if key==k then key=nil end
      return
    end
    local ok=s:input(k)
    if ok and held[k] then key,age=k,.27 end
    if k=='skill' then key=nil end
    return ok
  end
  function D.exit() key=nil; s:release('practice'); onEnd(false) end
  function D.model(dt)
    if key then
      age=age-dt
      if age<=0 then s:input(key); age=key=='soft' and cfg.NUM.TACTIC.DROP or .2 end
    end
    s:tick(dt)
    local a=s:getSnapshot()
    fx.update(dt,s:takeFeedback(),a)
    a.single,a.myBoard,a.myGroup,a.effects=true,1,a.groups[1],fx.effects()
    a.padActions={'left','right','rot','soft','hard','hold','skill'}
    a.colorOf=function(v) return v end
    if a.combat and (a.combat.stop>0 or a.combat.boards[1].chill>0 or not a.myGroup.piece) then key=nil end
    local r=a.result
    if r then
      fx.playOver('duel')
      onEnd(true)
      return a,{title=r.draw and '平局' or r.winner==1 and '你赢了！' or '挑战结束',
        scores={a.teams[1].score,a.teams[2].score},lines=a.teams[1].lines,reason=r.reason,
        tally=r.tally,goal=r.goal,deathmatch=true,health={a.combat.boards[1].hp,a.combat.boards[2].hp}}
    end
    return a
  end
  return D
end
return M
