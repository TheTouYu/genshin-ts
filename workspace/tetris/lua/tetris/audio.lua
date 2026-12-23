--[[==========================================================================
tetris/audio.lua —— 音效引擎（id 表 + 同帧帧闸 + 全 pcall）
----------------------------------------------------------------------------
纪律（2026-10-25 定，别改）：
  ① 只在「动作真的发生」时播（移动/旋转成功、锁定、消行、结束），不在每帧播；
  ② 同一帧最多播一条（真机一帧内可能连来两个动作）；force=true 的节点性反馈可破例；
  ③ 全走 pcall —— 真机缺 PlayAudio2D 时一处抛错会中断整段 OnStart（2026-10-24 踩过）。
契约：未挂载模块、只被 require；顶层不碰控件（docs/research/lua-module-contract.md）。
  spec = { game, frameOf = function() -> frameSeq }
=========================================================================]]

local M = {}

-- sfx-web • tetris-v704 • 2026-12-17 03:12:02，保留其他角色和搭档消息的原配置。
local SFX = {
  move        = 50949, -- 切换_轻_取消标记_01 (687ms)
  rotate      = 50883, -- 按钮点击_轻_卡通_02 (151ms)
  lock        = 30119, -- 人物动作_脚步声_金属_C_02 (482ms)
  over        = 50929, -- 提示性UI_轻_整理背包 (978ms)
  level       = 40001, -- 战斗_治疗_回复_01 (1.653s)
  drop        = 50941, -- 切换_轻_下降_01 (691ms)
  garbageSend = 40017, -- 战斗_远程攻击_投掷_飞刀_01 (1.161s)
  garbageRecv = 20004, -- 动物叫声_鬼兜虫_重受击_01 (459ms)
  tspin       = 50924, -- 拍照分享 (1.418s)
  hover       = 50942, -- 切换_轻_选择_01 (404ms)
  press       = 50879, -- 按钮点击_重_通用_08 (216ms)
  chargeFull  = 50416, -- 未命名_物件_50416 (1.675s)
  skillNahida = 50072, -- 场景物件_常用元素_卡通_18 (2.475s)
  skillFail   = 50931, -- 提示性UI_轻_失败 (285ms)
  skillReady  = 50939, -- 切换_重_取消隐藏 (459ms)
  achievement = 50298, -- 未命名_物件_50298 (1.655s)
  request     = 50946, -- 切换_轻_展开_02 (412ms)
  consent     = 50915, -- 确认按钮_重 (347ms)
  notice      = 50942, -- 切换_轻_选择_01 (404ms)
  partner     = 50897, -- 搭档提醒（占位，未试听）
  chat        = 50902, -- 快捷消息（占位，未试听）
}
SFX.skill = { nahida = SFX.skillNahida, keqing = 40391, ganyu = 50017, columbina = 40425 }
local SFX_CLEAR = { 50928, 50938, 40022, 40054 } -- 1 至 4 行

-- sfx-web / tetris-reactions，2026-12-23 14:02:51 定稿。按反应种类选声，
-- 同图标的后续反应由 core_element.byIcon 区分，四种扩散/结晶各共用一槽。
local REACTION_SFX = {
  vapor=10033, melt=50039, freeze=50011, shatter=40165,
  overload=40248, conduct=40262, charged=40386, swirl=40422,
  crystal=30108, burn=50039, quicken=40441, aggravate=40122,
  spread=40257, bloom=40441, hyper=40386, burgeon=40248,
}

-- 只听可见对局的新事件。入场、重开、从弹窗返回时略过已存在的特效。
-- 连锁按发生顺序错开，给当帧操作音让路。丢弃过期项，避免卡顿后补一串旧声。
function M.reactionCues(el,play)
  local matchId,round,last,now,nextAt
  local queue,recent
  return function(arena,dt,match)
    local c=arena and arena.combat
    if not c or not play then last,queue,recent=nil,nil,nil return end
    local serial=c.serial or 0
    -- 房主每拍复制 combat。对局标识和事件序号跨快照稳定，表地址会变。
    local id,turn=match and match.id,match and match.round
    if not last or id~=matchId or turn~=round or serial<last then
      matchId,round,last,now,nextAt,queue,recent=id,turn,serial,0,0,{},{}
      return
    end
    now=now+(dt or 0)
    while queue[1] and now>queue[1].expires do table.remove(queue,1) end
    if serial>last then
      for _,e in ipairs(c.fx) do
        if #queue>=3 then break end
        if e.id>last and e.kind=='reaction' and e.icon and not e.pulse and e.age<.45 then
          local p=el.byIcon(e.icon,e.variant)
          local id=p and REACTION_SFX[p.kind]
          if id and now>=(recent[id] or 0) then
            queue[#queue+1]={id=id,expires=now+.45-e.age}
            recent[id]=now+.45
          end
        end
      end
      last=serial
    end
    if queue[1] and now>=nextAt and play(queue[1].id) then
      local id=table.remove(queue,1).id
      recent[id]=now+(id==REACTION_SFX.freeze and 1 or .45)
      nextAt=now+.16
    end
  end
end

-- 只跟踪当前客户端可以操作的技能。首次看到已满的同步快照、观战、换局均不补播。
function M.skillCues(play)
  local previous, group
  return function(model)
    local g = model and not model.spectator and model.myGroup
    local enabled = false
    if g then
      for _,key in ipairs(model.padActions or {}) do
        if key == 'skill' then enabled = true break end
      end
    end
    if not enabled then previous, group = nil, nil return end
    local full = (g.charge or 0) >= (g.chargeMax or 40)
    local state = not full and 'charging' or ((g.cd or 0)>0 or (g.skillLeft or 0)>0) and 'cooling' or 'ready'
    if previous and group == g.id and play then
      if previous == 'charging' and full then play('chargeFull')
      elseif previous == 'cooling' and state == 'ready' then play('skillReady') end
    end
    previous, group = state, g.id
  end
end

local SFX_MUTE = false      -- 调试开关：true 全静音
local sfxFrame = -1         -- 上一次播声的帧号（同一帧最多一条）

-- 引擎状态（本模块私有）：只保留「同帧最多一条」所需的 sfxFrame 与计数。
-- frameSeq 属于 main（按键回调与 OnUpdate 共用同一个帧号），由 spec.frameOf 注入。
local sfxCount = 0          -- 本会话已播条数（探针读数）

M.new = function(spec)
  local game = spec.game
  local frameOf = spec.frameOf or function() return 0 end
  local function noteFail(tag, err) print('audio fail ' .. tag .. ' :: ' .. tostring(err)) end
  local function play(id, force)
    if SFX_MUTE or not id then return false end
    local f = frameOf()
    -- f == 0 表示 OnUpdate 还一次没跑（真机上若不派发就别把音全吞了）⇒ 此时不做帧闸
    if not force and f > 0 and sfxFrame == f then return false end
    sfxFrame = f
    local ok, err = pcall(function() game.PlayAudio2D(id) end)
    if not ok then noteFail('PlayAudio2D', err) return false end
    sfxCount = sfxCount + 1
    return true
  end
  return { play = play, ids = SFX, clear = SFX_CLEAR, count = function() return sfxCount end }
end

-- 音效 id 表对外导出（2026-12-07）：多人表现层（view_fx）只"选哪一条"，id 必须只有这一份。
-- 以前这张表是 file-local，任何新消费方都得抄一遍 id——抄一次漂一次是必然的。
M.SFX = SFX
M.SFX_CLEAR = SFX_CLEAR

return M
