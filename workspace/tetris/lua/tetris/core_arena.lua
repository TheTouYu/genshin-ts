--[[==========================================================================
 tetris/core_arena.lua —— v14 多方块双盘比赛运行时（纯逻辑：主机权威、单房单场）
 ----------------------------------------------------------------------------
 v8 注入 combat 后以生命判负，落定接触在移行前，清顶免发弹，旧版推行仅供未注入的历史用例。
 规则真源：docs/room-v14-20261214.md §4 与 docs/multiplayer-rules-v1.md v13 §3（§0/§2/§4/§7）。
本模块只负责「一场比赛」：分组/岗位、两盘活动块、重力/锁定、消行与垃圾行、共享技能、
合作 AI、离线接管、RUN 时钟与胜负。不做网络/房间/邀请/观战/界面；不 require、不碰引擎全局。
 上层（sync/server/room/lead 的 main 接线）负责房间线协议、把输入按到达顺序喂给 A:input、
 把 A:snapshot() 编码给镜像、把 result 上报 SETTLE。全房同一时刻只允许一场：
   A:begin(match) 在已有未 finish 的场时返回 false,'match-active'，当前场零改动；
   A:finish() 之后才能 begin 下一场（连续重组/重开由上层新建 match 对象）。
 旧轮次隔离：A:input(..., opts={matchId=,round=}) 不匹配当前场返回 false,'stale'；
 A:isCurrent(matchId, round) 供上层过滤旧包。

 依赖注入（M.new(spec)；不直接 require 项目模块）：
   pieces        core_pieces 实例（必需；形状/旋转/颜色）
   boardModule   core_board 模块（必需，或 boardFactory(cols,rows) / 同尺寸 board 实例）
   skill         core_mp_skill 模块（必需；共享充能/CD/时长/删行）
   rngModule     core_rng 模块（或 rngFactory(seed)->rng 实例，或 rngs[gid]；缺省内部兜底 7-bag）
   num           config.NUM（缺省内置同值兜底；SPEED/SCORE/GARBAGE/DRYNESS_N/LD_*/...）
   garbageColor  config.COL_GRAY（缺省 0x8090A0）
   rows          缺省 20；baseCols 缺省 10；colsPerExtraGroup 缺省 2
   holeRng       {rand=fn}（缺省内部整数 LCG；正式接线传 main 的 aiRand 包装）
   matchSeconds  缺省 240（RUN 时钟；<=0 关闭时钟胜负；match.matchSeconds 优先）
   aiLevel       缺省 2（1..3）；aiDelay 未指定则使用 NUM.aiPace(本局档位, 当前等级)
  ai            可选 {plan=function(ctx)->{x=,rot=}}；缺省内置 1-ply 启发式 AI
                （v6.94 起：思考期自然下落 → 逐步合法旋转/横移 → 对齐后合法硬降）
   seed          缺省 20261214；match.seed 可覆盖

 match 对象（统一上层对象；本模块读取字段）：
   id(正整数,缺省1) round(正整数,缺省1) mode(0合作/1对抗) host(玩家号,须在players)
   players={按座次玩家号...}（正整数、唯一、允许稀疏；无空洞）
   names={[玩家号]=字符串} ready={[玩家号]=bool} left=秒（原样透传，不归 arena 改）
   stage='RUN'|'PLAY'（缺省 RUN；PLAY 冻结，setStage('RUN') 开始）
   levels={[玩家号]=技能等级}（缺省1；双人组取较低者决定小草神时长）
   matchSeconds=秒（可选；缺省 spec.matchSeconds/240） aiLevel=可选
 座次/分组（v14 §4）：
   mode=0 合作：全部玩家 = 队1（盘1），对手 = 队2 AI（盘2，单 AI 组 isAI=true）。
   mode=1 对抗：前半队1（盘1）、后半队2（盘2）；#players 为奇数时 floor(n/2) 归队1、其余队2。
   元素局合作玩家盘 1 至 8 人依次为 1、2、3、3、3、3、4、4 组。对抗每盘最多 2 组。
   超出独控位的玩家按座次从前往后两人一组。前=行动手(left/right/soft/hard)，后=旋转手(rot/hold/skill)。
   技能持续期间/一人掉线后剩余者 = 全控，单人组恒全控。未启用 combat 的兼容入口仍优先两人一组。
 列宽：每盘 cols = baseCols + colsPerExtraGroup*(该盘组数-1)。1组=10，2组=12，3组=14，4组=16；
   AI 盘恒 1 组=10。元素对抗 1v1 两盘均 10，2v2 至 4v4 两盘均 12。
 输入动作（字符串或数字码，M.ACT）：left/right/soft/hard/rot/hold/skill
   （别名 rotate/skill1/skill2；leftUp/rightUp 接受为无副作用清理）。不内置 DAS/连发。
 同拍仲裁：按到达 host 的顺序逐条执行（后到动作在前一动作结果上生效），不加输入锁。
 技能（core_mp_skill）：满 40 可放、冷却 18s、删最底 2 个有内容行、持续期间全控；
   充能只记本组落块/消行；技能期本组消行额外 +1 垃圾（送对方盘）；等待出块可放技能。
 消行/垃圾：2/3/4 消送对方盘 1/2/4 行（B2B 四消再 +1；技能期再 +1）；干燥垃圾按盘共享
   （任一对方块消行即清零；阈值 config.NUM.DRYNESS_N[段]×该盘组数）；R6 活动块被顶起嵌入即锁。
 胜负与时钟（A:result / snapshot.result）：
   topout：spawn 位被堆叠占 → 该盘输（reason='topout', board=输盘）；
   offline：某盘无活跃组 → 该盘输（双方都无 → draw）；time：RUN 时钟到 0 → 比队总分
   （平则比队总消行，仍平 draw，reason='time'）。

 主机逐帧用法：
   A:begin(match) -> ok[, snap]
   A:input(player, action, arg, opts)  -- 入队（opts={matchId=,round=,seq=}；第三参传 seq 也兼容）
   A:step(dt)                    -- 按序处理队列 → 技能/时钟/AI/重力/锁定延迟 → 结果
   A:snapshot()                  -- 独立副本（字段见 .scratch/v14-arena/API.md）
   A:events() / A:drainEvents()  -- 事件（不清 / 取并清）
   A:setOffline(player, true|false) / A:disconnect / A:reconnect
   A:setStage('RUN'|'SETTLE') / A:setLeft(sec) / A:setHost(player) / A:setClock(left[,limit])
   A:finish()                    -- 释放当前场（之后才能 begin 下一场）
 ⚠ 不做：多场并行、场次选择、观战/社交、落点标记、联网、宿主机迁移/状态导入、
   带踢墙旋转/T-spin、甘雨冻结（多人 v13 §4 只定小草神共享技能）、重连回归（v13 §7：v1 不允许）。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-arena'

M.ACT = { LEFT = 1, RIGHT = 2, SOFT = 3, HARD = 4, ROTATE = 5, HOLD = 6, SKILL = 7, HOLD2 = 8 }
M.ACT_NAME = { [1] = 'left', [2] = 'right', [3] = 'soft', [4] = 'hard', [5] = 'rot', [6] = 'hold', [7] = 'skill', [8] = 'hold2' }
M.ACT_INDEX = {
  left = 1, right = 2, soft = 3, hard = 4, rot = 5, rotate = 5,
  hold = 6, skill = 7, skill1 = 7, skill2 = 7, hold2 = 8,
}
M.STAGE = { PLAY = 'PLAY', RUN = 'RUN', SETTLE = 'SETTLE' }
M.ROLE = { ACTION = 'action', ROTATE = 'rotate', DOUBLE = 'double', SINGLE = 'single' }
M.STATE = { CHARGING = 'charging', READY = 'ready', TAKE = 'take', CD = 'cd', OFFLINE = 'offline' }
M.GROUP_STATE = { ACTIVE = 'active', WAIT = 'wait', OFFLINE = 'offline' }
M.REASON = { HEALTH = 'health', TOPOUT = 'topout', TIME = 'time', OFFLINE = 'offline', DRAW = 'draw' }

local DEFAULT_NUM = {
  SPEED = { 30, 26, 23, 20, 18, 15, 14, 12, 10, 9, 8, 7 },
  LEVEL_UP_LINES = 10, LEVEL_CAP = 12,
  SCORE = { 100, 300, 500, 800 },
  SOFT = 1, HARD = 2, COMBO = 50, B2B_NUM = 3, B2B_DEN = 2,
  GARBAGE = { [2] = 1, [3] = 2, [4] = 4 },
  DRYNESS_N = { 14, 10, 7 },
  LD_DELAY = 0.5, LD_RESETS = 15,
}
local AI_DELAY_BY_LEVEL = { [1] = 1.0, [2] = 0.65, [3] = 0.35 }
local AI_LEVELS = { 1, 2, 3 }

local function numOr(v, d)
  local n = tonumber(v)
  if n == nil or n ~= n then return d end
  return n
end

local function isInt(v)
  return type(v) == 'number' and v == v and v == math.floor(v)
end

local function copyArray(t)
  local out = {}
  if type(t) == 'table' then
    for i = 1, #t do out[i] = t[i] end
  end
  return out
end

local function copyMap(t)
  local out = {}
  if type(t) == 'table' then
    for k, v in pairs(t) do out[k] = v end
  end
  return out
end

local function copyBox(cells)
  local out = {}
  for i = 1, #cells do out[i] = { cells[i][1], cells[i][2] } end
  return out
end

local function resolveNum(src)
  local out = {}
  for k, v in pairs(DEFAULT_NUM) do out[k] = v end
  if type(src) == 'table' then
    for k, v in pairs(src) do
      if k ~= 'GARBAGE' and k ~= 'DRYNESS_N' and k ~= 'SCORE' and k ~= 'SPEED' then out[k] = v end
    end
    if type(src.GARBAGE) == 'table' then
      out.GARBAGE = {}
      for k, v in pairs(src.GARBAGE) do out.GARBAGE[k] = v end
    end
    if type(src.DRYNESS_N) == 'table' then out.DRYNESS_N = copyArray(src.DRYNESS_N) end
    if type(src.SCORE) == 'table' then out.SCORE = copyArray(src.SCORE) end
    if type(src.SPEED) == 'table' then out.SPEED = copyArray(src.SPEED) end
  end
  return out
end

-- 兜底 7-bag：与 core_rng 同式（浮点 LCG、首袋排除 S/Z 开局）。
-- 正式接线建议注入 core_rng（rngModule/rngFactory）以与单机/日志完全同序。
local function makeFallbackBag(seed)
  local s = numOr(seed, 20261214) + 0.0
  local bag = { 'I', 'O', 'T', 'S', 'Z', 'J', 'L' }
  local R = { bagSeq = 0 }
  local function rand(n)
    s = (s * 1103515245 + 12345) % 2147483648
    return math.floor(s / 65536) % n + 1
  end
  function R.take(queue)
    if #queue == 0 then
      local t = copyArray(bag)
      for i = #t, 2, -1 do local j = rand(i); t[i], t[j] = t[j], t[i] end
      if R.bagSeq == 0 and (t[1] == 'S' or t[1] == 'Z') then
        for i = 2, #t do
          if t[i] ~= 'S' and t[i] ~= 'Z' then t[1], t[i] = t[i], t[1]; break end
        end
      end
      R.bagSeq = R.bagSeq + 1
      for i = 1, #t do queue[#queue + 1] = { name = t[i], bag = R.bagSeq } end
    end
    local e = table.remove(queue, 1)
    return e.name, e.bag
  end
  return R
end

local function normalizeAction(action)
  if type(action) == 'number' then
    local n = M.ACT_NAME[action]
    if not n then return nil end
    return n, n
  end
  if type(action) ~= 'string' then return nil end
  local k = action:lower()
  if k == 'leftup' or k == 'rightup' or k == 'left_up' or k == 'right_up' then
    return 'noop', action
  end
  local n = M.ACT_INDEX[k]
  if not n then return nil end
  return M.ACT_NAME[n], action
end

local function tagFor(players, isAI)
  if isAI then return 'AI' end
  local sorted = copyArray(players)
  table.sort(sorted)
  local s = 'P'
  for i = 1, #sorted do s = s .. tostring(sorted[i]) end
  return s
end

local function splitPairs(plist,cap)
  local out = {}
  local doubles=cap and math.max(0,#plist-cap) or math.floor(#plist/2)
  local i = 1
  while i <= #plist do
    local p1, p2 = plist[i], i<=2*doubles and plist[i+1] or nil
    if p2 ~= nil then
      out[#out + 1] = { role = M.ROLE.DOUBLE, players = { p1, p2 },
        actionPlayer = p1, rotationPlayer = p2 }
      i = i + 2
    else
      out[#out + 1] = { role = M.ROLE.SINGLE, players = { p1 },
        actionPlayer = p1, rotationPlayer = p1 }
      i = i + 1
    end
  end
  return out
end

local function validateMatch(match, self)
  if type(match) ~= 'table' then return nil, 'match 必须为表' end
  local players = match.players
  if type(players) ~= 'table' or #players < 1 then return nil, 'players 不能为空' end
  local seen = {}
  local plist = {}
  for i = 1, #players do
    local p = players[i]
    if not isInt(p) or p < 1 then return nil, 'players 必须是正整数玩家号' end
    if seen[p] then return nil, 'players 玩家号重复: ' .. tostring(p) end
    seen[p] = true
    plist[i] = p
  end
  local mode = numOr(match.mode, 0)
  if mode ~= 0 and mode ~= 1 then return nil, 'mode 只能是 0(合作) 或 1(对抗)' end
  if mode == 1 and #plist < 2 then return nil, '对抗模式至少需要 2 名玩家' end
  local host = match.host
  if host == nil then host = plist[1] end
  if not isInt(host) or not seen[host] then return nil, 'host 必须是 players 中的玩家号' end
  local id = match.id
  if id == nil then id = 1 end
  if not isInt(id) or id < 1 then return nil, 'match.id 必须是正整数' end
  local round = match.round
  if round == nil then round = 1 end
  if not isInt(round) or round < 1 then return nil, 'match.round 必须是正整数' end
  local stage = match.stage
  if stage == nil then stage = M.STAGE.RUN end
  stage = tostring(stage):upper()
  if stage ~= M.STAGE.PLAY and stage ~= M.STAGE.RUN then
    return nil, 'match.stage 只能是 RUN 或 PLAY（SETTLE 由结算产生）'
  end
  local levels = {}
  if type(match.levels) == 'table' then
    for _, p in ipairs(plist) do
      local lv = math.floor(numOr(match.levels[p], 1))
      if lv < 1 then lv = 1 end
      levels[p] = lv
    end
  else
    for _, p in ipairs(plist) do levels[p] = 1 end
  end
  local aiLevel = math.floor(numOr(match.aiLevel, self._aiLevel))
  if aiLevel < 1 then aiLevel = 1 elseif aiLevel > 3 then aiLevel = 3 end
  -- 未显式指定 aiDelay 时留 nil → tickAI 按 NUM.aiPace 动态现算；显式值仍原样透传
  local aiDelay = match.aiDelay
  if aiDelay == nil and not self._aiPace then aiDelay = self._aiDelay end
  if aiDelay ~= nil and aiDelay < 0 then aiDelay = 0 end
  local limit = match.matchSeconds
  if limit == nil then limit = self._matchSeconds end
  limit = numOr(limit, 240)
  if limit < 0 then limit = 0 end
  return {
    id = id, round = round, mode = mode, host = host, players = plist, levels = levels,
    names = copyMap(match.names), ready = copyMap(match.ready), left = match.left,
    stage = stage, matchSeconds = limit, aiLevel = aiLevel, goal = match.goal,
    aiDelay = aiDelay, seed = match.seed,
  }
end

----------------------------------------------------------------------------
-- 内部小工具（需要 self._active / 模块级注入）
----------------------------------------------------------------------------

local function emit(self, ev)
  local st = self._active
  if not st then return end
  st.eventSeq = (st.eventSeq or 0) + 1
  ev.seq = st.eventSeq
  self._events[#self._events + 1] = ev
end

local function drawNext(g)
  -- v6.91：两格预览（nextName + next2Name）。只做「本地 2-deep 预读」：同一 rng 的取块顺序
  -- 与旧实现逐块一致（每个组只在这一处消耗 rng），不改 RNG 算法/种子。next2Name 随
  -- GROUP.g 高位 20..22 顺带同步（低位 PID 语义不变、不增包；旧包高位 0 → nil）。
  -- 抢跑一次 take 的时机不影响任何随机序列。
  if not (g.rng and g.rng.take) then return end
  if g.nextName == nil then
    g.nextName,g.nextBag=g.rng.take(g.bagQ)
    if g.elements then g.nextAura=g.elements.draw(g,g.nextName) end
  end
  if g.next2Name == nil then
    g.next2Name,g.next2Bag=g.rng.take(g.bagQ)
    if g.elements then g.next2Aura=g.elements.draw(g,g.next2Name) end
  end
end

-- 正常出块后：next2 顶替 next，再补一格 next2（序列不变：旧代码是 next=nil 后重抽一块）。
local function shiftNext(g)
  g.nextName, g.nextBag = g.next2Name, g.next2Bag or 0
  g.next2Name, g.next2Bag = nil, 0
  g.nextAura,g.next2Aura=g.next2Aura,nil
  drawNext(g)
end

local function offlineCount(g)
  local n = 0
  for i = 1, #g.players do
    if g.offlineSet[g.players[i]] then n = n + 1 end
  end
  return n
end

local function isFullControl(g)
  if not g or not g.active or g.offline then return false end
  if g.isAI or g.role == M.ROLE.SINGLE then return true end
  if g.skill and (g.skill.left or 0) > 0 then return true end
  return offlineCount(g) == 1 and #g.players == 2
end

local function skillStateOf(self, g)
  if g.isAI or not g.active or g.offline then return M.STATE.OFFLINE end
  local s = g.skill
  local maxCharge = (self._skillModule.NUM and self._skillModule.NUM.CHARGE_MAX) or 40
  if s and (s.left or 0) > 0 then return M.STATE.TAKE end
  if s and (s.cd or 0) > 0 then return M.STATE.CD end
  if s and (s.charge or 0) >= maxCharge - 1e-9 then return M.STATE.READY end
  return M.STATE.CHARGING
end

local function teamTotals(st)
  local scores = { [1] = 0, [2] = 0 }
  local lines = { [1] = 0, [2] = 0 }
  for i = 1, #st.groups do
    local g = st.groups[i]
    scores[g.team] = scores[g.team] + (g.score or 0)
    lines[g.team] = lines[g.team] + (g.lines or 0)
  end
  return scores, lines
end

local function copyResult(res)
  if not res then return nil end
  local out = {
    winner = res.winner, reason = res.reason, draw = res.draw and true or false,
    board = res.board, loserTeam = res.loserTeam, group = res.group,
    at = res.at, clockLeft = res.clockLeft,
  }
  out.goal,out.deathmatch=res.goal,res.deathmatch
  if res.tally then out.tally={copyArray(res.tally[1]),copyArray(res.tally[2])} end
  out.scores = { [1] = res.scores and res.scores[1] or 0, [2] = res.scores and res.scores[2] or 0 }
  out.lines = { [1] = res.lines and res.lines[1] or 0, [2] = res.lines and res.lines[2] or 0 }
  return out
end

-- 前向声明（互递归：锁定 ↔ 垃圾行 ↔ 出块/结算）
local lockGroup, raiseGarbage, trySpawnBoard, settle, settleTopout, settleByTime, checkBoardEmpty

-- v6.94 合作 AI 代打状态机（详见“合作 AI”节）：think=观察/思考（自然重力）；
-- act=选择已定，按动作间隔逐格旋转/横移，对齐后合法硬降。无 piece 时状态清空。
local function resetAIState(g)
  g.aiPhase = 'think'
  g.aiT = 0
  g.aiActT = 0
  g.aiInterval = nil
  g.aiWork = nil
  g.aiStats = nil
end

settle = function(self, res)
  local st = self._active
  if not st or st.result then return end
  local scores, lines = teamTotals(st)
  if st.combat then
    st.combat.finished=true
    res.goal,res.deathmatch=st.combat.goal,st.combat.deathmatch
    res.tally=self._combat.stats(st.combat,lines)
  end
  res.scores = scores
  res.lines = lines
  res.at = st.elapsed or 0
  res.clockLeft = st.clock.left
  res.draw = (res.winner == nil)
  if res.reason == nil then res.reason = res.draw and M.REASON.DRAW or M.REASON.TOPOUT end
  if res.winner ~= nil and res.loserTeam == nil then res.loserTeam = 3 - res.winner end
  st.result = res
  st.stage = M.STAGE.SETTLE
  self._lastResult = copyResult(res)
  emit(self, { type = 'result', result = copyResult(res) })
end

local function checkHealth(self)
  local st = self._active
  local loser = st.combat and self._combat.loser(st.combat)
  if not loser or st.result then return false end
  if st.combat.deathmatch then
    local _,lines=teamTotals(st)
    if loser==0 then st.boards[1].over,st.boards[2].over=true,true
    else st.boards[loser].over=true end
    -- 死亡只是死斗终局信号。先阵亡的一方也有可能凭所选指标获胜。
    settle(self,{winner=self._combat.winner(st.combat,lines),reason=M.REASON.HEALTH,board=loser>0 and loser or nil})
    return true
  end
  if loser==0 then
    st.boards[1].over, st.boards[2].over = true, true
    settle(self, {reason=M.REASON.DRAW})
    return true
  end
  st.boards[loser].over = true
  settle(self, { winner = 3-loser, loserTeam = loser, reason = M.REASON.HEALTH, board = loser })
  return true
end

settleTopout = function(self, bi, gid)
  local st = self._active
  if not st or st.result then return end
  local loserTeam = st.boards[bi] and st.boards[bi].team or bi
  local g = st.groups[gid]
  emit(self, { type = 'topout', board = bi, group = gid, team = loserTeam,
    player = g and g.actionPlayer or nil })
  settle(self, { winner = loserTeam == 1 and 2 or 1, reason = M.REASON.TOPOUT,
    board = bi, loserTeam = loserTeam, group = gid })
end

settleByTime = function(self)
  local st = self._active
  if not st or st.result then return end
  local scores, lines = teamTotals(st)
  local winner
  if st.combat then winner=self._combat.winner(st.combat,lines)
  elseif scores[1] > scores[2] then winner = 1
  elseif scores[2] > scores[1] then winner = 2
  elseif lines[1] > lines[2] then winner = 1
  elseif lines[2] > lines[1] then winner = 2
  else winner = nil end
  settle(self, { winner = winner, reason = M.REASON.TIME, board = nil,
    loserTeam = winner and (3 - winner) or nil, draw = (winner == nil) })
end

checkBoardEmpty = function(self, bi, reason)
  local st = self._active
  if not st or st.result then return end
  local board = st.boards[bi]
  if not board then return end
  local activeCount = 0
  for _, gid in ipairs(board.groupIds) do
    local g = st.groups[gid]
    if g and g.active then activeCount = activeCount + 1 end
  end
  if activeCount > 0 then return end
  local otherBi = 3 - bi
  local otherActive = 0
  local other = st.boards[otherBi]
  if other then
    for _, gid in ipairs(other.groupIds) do
      local g = st.groups[gid]
      if g and g.active then otherActive = otherActive + 1 end
    end
  end
  local loserTeam = board.team
  if otherActive == 0 then
    settle(self, { winner = nil, reason = reason or M.REASON.OFFLINE, board = nil,
      loserTeam = nil, draw = true })
  else
    settle(self, { winner = loserTeam == 1 and 2 or 1, reason = reason or M.REASON.OFFLINE,
      board = bi, loserTeam = loserTeam })
  end
end

-- 冻结按棋盘判定，含共操、独控和 AI。技能/心跳及对局时间仍走。
local function iced(st,bi)
  return st.combat and (st.combat.boards[bi].chill or 0)>0
end
local function pieceDt(st,bi,dt)
  if not st.combat then return dt end
  local b=st.combat.boards[bi]
  if (b.chill or 0)>0 then return 0 end
  return math.max(0,dt-(b.paused or 0))
end

trySpawnBoard = function(self, bi)
  local st = self._active
  local AB = self._board
  if not st or st.result then return false end
  local board = st.boards[bi]
  if not board or board.over then return false end
  if iced(st,bi) then return true end
  for _, gid in ipairs(board.groupIds) do
    local g = st.groups[gid]
    if g and g.active and not g.offline and not g.piece and not g.entry then
      if not g.pendingSpawn then drawNext(g) end
      local override = g.pendingSpawn
      local name = override and override.name or g.nextName
      if name ~= nil then
        local spawnBag = override and (override.bag or 0) or (g.nextBag or 0)
        local saved = override and override.saved
        local piece, why = AB.spawn(board, gid, name, saved)
        if why == 'stack' and st.combat then
          self._combat.rescue(st.combat, bi)
          if checkHealth(self) then return false end
          piece, why = AB.spawn(board, gid, name, saved)
        end
        if why == 'ok' then
          local wasWaiting = g.waitingSpawn
          g.piece = piece
          g.pieceBag = spawnBag
          if st.combat then
            piece.aura=g.nextAura
            self._combat.open(st.combat,bi,piece,gid,override and override.saved)
          end
          -- 每手只抽一次追击。存取不重抽，飞行中的追击仍跟随本组。
          if self._burst and g.canHold then self._burst.chase(st.combat,g,st.abyssSeed) end
          g.waitingSpawn = false
          g.ldT, g.ldResets, g.gravityAcc = -1, 0, 0
          if g.isAI then resetAIState(g) else g.aiT = 0 end
          if override then
            if override.dropOne and AB.canMove(board, gid, 0, 1) then
              g.piece.y = g.piece.y + 1
            end
            g.pendingSpawn = nil
            if g.nextName == nil then drawNext(g) end
          else
            shiftNext(g)
          end
          if st.combat then
            self._combat.air(st.combat,bi,piece,gid)
            if checkHealth(self) then return false end
          end
          emit(self, { type = 'spawn', board = bi, group = gid, name = name,
            x = g.piece.x, y = g.piece.y, waiting = wasWaiting and true or false })
        elseif why == 'stack' then
          board.over = true
          g.topout = true
          emit(self, { type = 'spawn-fail', board = bi, group = gid, name = name, cause = 'stack' })
          settleTopout(self, bi, gid)
          return false
        else
          if not g.waitingSpawn then
            g.waitingSpawn = true
            emit(self, { type = 'spawn-wait', board = bi, group = gid })
          end
        end
      end
    end
  end
  return true
end

raiseGarbage = function(self, bi, n, info)
  local st = self._active
  local AB = self._board
  if not st or st.result then return end
  local board = st.boards[bi]
  if not board or board.over then return end
  local res = AB.raiseGarbage(board, n, self._holeRng)
  if (res.n or 0) < 1 then return end
  emit(self, { type = 'garbage', board = bi, n = res.n, holes = res.holes,
    kind = (info and info.kind) or 'recv', from = info and info.from, group = info and info.group })
  for _, gid in ipairs(res.embedded or {}) do
    if st.result then return end
    local g = st.groups[gid]
    if g and g.piece then lockGroup(self, gid, { embedded = true }) end
  end
  if st.result then return end
  trySpawnBoard(self, bi)
end

local function lockGroupInner(self, gid, opts)
  local st = self._active
  local AB = self._board
  if not st or st.result then return end
  local g = st.groups[gid]
  if not g or not g.piece then return end
  if not g.active or g.offline then return end
  local board = st.boards[g.board]
  if g.tracker and not self._burst.attach(st.combat,g,AB) then
    -- 共盘出现完全封闭的洞时，在被追的块上就地污染一格，不吞邻块、不改追下一块。
    self._burst.seal(st.combat,g)
  end
  local function afterPlace(p)
    local first = p.cells[1]
    self._combat.land(st.combat, g.board, p.y+first[1]-1, p.x+first[2]-1, self._combat.ELEMENT[p.name],p,opts and opts.hard and not opts.soft,g.id)
  end
  local res = AB.settleLock(board, gid, st.combat and afterPlace)
  if not res then return end
  g.piece = nil
  if st.combat then g.entry = self._num.TACTIC.ENTRY end
  if g.isAI then
    g.aiPhase, g.aiWork, g.aiStats, g.aiActT, g.aiInterval = nil, nil, nil, 0, nil
  end
  g.waitingSpawn = false
  g.ldT, g.ldResets, g.gravityAcc = -1, 0, 0
  g.canHold = true
  g.pieceCount = (g.pieceCount or 0) + 1
  local NUM = self._num
  local cleared = res.cleared or 0
  local gain, b2bApplied = 0, false
  if cleared > 0 then
    local SCORE = NUM.SCORE or { 100, 300, 500, 800 }
    local base = SCORE[cleared] or (800 + 300 * (cleared - 4))
    b2bApplied = (cleared == 4 and g.b2b == true)
    if b2bApplied then base = base * (NUM.B2B_NUM or 3) // (NUM.B2B_DEN or 2) end
    g.combo = (g.combo or 0) + 1
    if g.combo > (g.maxCombo or 0) then g.maxCombo = g.combo end
    local comboBonus = 0
    if g.combo >= 2 then comboBonus = (NUM.COMBO or 50) * (g.combo - 1) * g.level end
    gain = base * g.level + comboBonus
    g.score = (g.score or 0) + gain
    g.lines = (g.lines or 0) + cleared
    local up = NUM.LEVEL_UP_LINES or 10
    local cap = NUM.LEVEL_CAP or 12
    g.level = math.min(cap, g.lines // up + 1)
    g.b2b = (cleared == 4)
  else
    g.combo = 0
    g.b2b = false
  end
  local extra = 0
  if g.skill and self._skillModule then
    extra = self._skillModule.lock(g.skill, cleared, #board.groupIds) or 0
  end
  if g.isAI or st.combat then extra = 0 end
  emit(self, { type = 'lock', board = g.board, group = gid, name = res.piece and res.piece.name,
    cells = (res.piece and AB.pieceCells(res.piece)) or {}, cleared = cleared,
    hard = (opts and opts.hard) and true or false, embedded = (opts and opts.embedded) and true or false,
    ai = (opts and opts.ai) and true or false })
  if cleared > 0 then
    emit(self, { type = 'clear', board = g.board, group = gid, n = cleared, rows = res.rows,
      score = gain, lines = g.lines, level = g.level, combo = g.combo,
      b2b = b2bApplied, skillExtra = extra })
  end
  -- 干燥垃圾：按盘共享；阈值 = DRYNESS_N[段] × 该盘组数（R6）
  if st.combat then
    self._combat.clear(st.combat, g.board, res.rows)
    if not checkHealth(self) then trySpawnBoard(self, g.board) end
    return
  end
  local groupCount = math.max(1, #board.groupIds)
  local boardLevel = 1
  for _, ogid in ipairs(board.groupIds) do
    local og = st.groups[ogid]
    if og and (og.level or 1) > boardLevel then boardLevel = og.level end
  end
  local DRY = NUM.DRYNESS_N or { 14, 10, 7 }
  local seg = boardLevel >= 9 and 3 or ((boardLevel >= 5 and 2) or 1)
  local threshold = (DRY[seg] or 14) * groupCount
  local dryDue = false
  if cleared > 0 then
    board.dry = 0
  else
    board.dry = (board.dry or 0) + 1
    if board.dry >= threshold then
      board.dry = 0
      dryDue = true
    end
  end
  -- 送出垃圾：2/3/4 消 → GARBAGE 表；B2B 四消 +1；技能期 +1（仅玩家组）
  local sendN = 0
  if cleared >= 2 then
    sendN = ((NUM.GARBAGE or {})[cleared] or 0) + (b2bApplied and 1 or 0) + extra
  elseif cleared >= 1 and extra > 0 then
    sendN = extra
  end
  -- 1) 本盘干燥垃圾（与单机一致：落盘后、出块前）
  if dryDue and not st.result then
    raiseGarbage(self, g.board, 1, { kind = 'dry', from = gid, group = gid })
    if st.result then return end
  end
  -- 2) 送对方盘（合作 → AI 盘；对抗 → 另一队盘）
  if sendN > 0 and not st.result then
    raiseGarbage(self, 3 - g.board, sendN, { kind = 'send', from = gid, group = gid })
    if st.result then return end
  end
  -- 3) 本盘等待/下一块出块（R4）
  if not st.result then trySpawnBoard(self, g.board) end
end

lockGroup = function(self, gid, opts)
  if not self._active or self._active.result then return end
  local depth = self._lockDepth or 0
  if depth >= 64 then return end
  self._lockDepth = depth + 1
  local ok, err = pcall(lockGroupInner, self, gid, opts)
  self._lockDepth = depth
  if not ok then error(err, 0) end
end

local function bumpLockDelay(self, g)
  if not g.ldT or g.ldT < 0 then return end
  local maxR = self._num.LD_RESETS or 15
  if g.ldResets < maxR then
    g.ldResets = g.ldResets + 1
    g.ldT = 0
  else
    lockGroup(self, g.id, { forced = true })
  end
end

local function castSkill(self, g)
  local st = self._active
  local AB = self._board
  if not g or not g.active or g.offline then return false, 'offline' end
  if g.isAI then return false, 'ai' end
  local SM = self._skillModule
  local skill = g.skill
  if not SM.canCast(skill) then
    if (skill.left or 0) > 0 then return false, 'active' end
    if (skill.cd or 0) > 0 then return false, 'cd' end
    local maxCharge = (SM.NUM and SM.NUM.CHARGE_MAX) or 40
    if (skill.charge or 0) < maxCharge - 1e-9 then return false, 'charge' end
    return false, 'not-ready'
  end
  local board = st.boards[g.board]
  if st.combat then
    if not SM.cast(skill) then return false, 'not-ready' end
    if self._burst then self._burst.cast(st.combat,g) end
    emit(self, { type='skill', board=g.board, group=g.id, cast=true, removed=0,
      duration=skill.left, left=skill.left, cd=skill.cd, shifted={} })
    return true
  end
  local content = AB.contentRows(board)
  local want = (SM.NUM and SM.NUM.DELETE_ROWS) or 2
  local removed = math.min(#content, want)
  local ok = SM.cast(skill, { board = board.cells, piece = nil })
  if not ok then return false, 'not-ready' end
  local shifted = AB.shiftPiecesDown(board, removed)
  emit(self, { type = 'skill', board = g.board, group = g.id, cast = true,
    removed = removed, duration = skill.left, left = skill.left, cd = skill.cd,
    shifted = shifted })
  return true
end

local function doHold(self, g, second)
  local st = self._active
  local AB = self._board
  local board = st.boards[g.board]
  local gid = g.id
  if not g.piece then return false, 'no-piece' end
  if not g.canHold then return false, 'hold-used' end
  local piece = g.piece
  local curName = piece.name
  local curBag = g.pieceBag or 0
  -- F 按顺序填满两个槽，满后只交换左槽。G 仅交换右槽，两键共用本手额度。
  if second and (not g.hold2Name or not g.holdName) then return false, 'hold-empty' end
  local slot2 = second or (st.combat and g.holdName and not g.hold2Name)
  local outName, outBag, saved = g.holdName, g.holdBag or 0, g.heldPiece
  if slot2 then outName, outBag, saved = g.hold2Name, g.hold2Bag or 0, g.heldPiece2 end
  if outName and not AB.canMove(board, gid, 0, 1) then
    if not AB.canLock(board, gid) then return false, 'supported' end
    emit(self, { type = 'hold', board = g.board, group = gid, inName = curName,
      outName = nil, forced = true })
    lockGroup(self, gid, { hold = true, hard = true })
    return true
  end
  if outName then piece.y = piece.y + 1 end
  -- 换出的是污染块时，两次追击不能占用同一组第五、第六格。
  -- 在途追击提前贴上即将存入的块，两边都保留原来的数量和相对位置。
  if g.tracker and saved and saved.cells[5] and not self._burst.attach(st.combat,g,AB) then
    piece.y = piece.y - 1
    return false, 'supported'
  end
  if slot2 then g.hold2Name, g.hold2Bag, g.heldPiece2 = curName, curBag, piece
  else g.holdName, g.holdBag, g.heldPiece = curName, curBag, piece end
  AB.removePiece(board, gid)
  g.piece = nil
  g.canHold = false
  g.ldT, g.ldResets, g.gravityAcc = -1, 0, 0
  if outName then g.pendingSpawn = { name = outName, bag = outBag, dropOne = true, saved = saved } end
  emit(self, { type = 'hold', board = g.board, group = gid, inName = curName, outName = outName })
  trySpawnBoard(self, g.board)
  return true
end

local function applyAction(self, g, act, player, arg)
  local st = self._active
  local AB = self._board
  if not g.active or g.offline then return false, 'offline' end
  local board = st.boards[g.board]
  local gid = g.id
  local full = isFullControl(g)
  local moveAct = (act == 'left' or act == 'right' or act == 'soft' or act == 'hard')
  local rotAct = (act == 'rot' or act == 'hold' or act == 'hold2' or act == 'skill')
  if not moveAct and not rotAct then return false, 'bad-action' end
  if moveAct then
    if not (full or g.actionPlayer == player) then return false, 'role' end
  else
    if not (full or g.rotationPlayer == player) then return false, 'role' end
  end
  if act == 'skill' then
    local ok, why = castSkill(self, g)
    if ok and not st.result then trySpawnBoard(self, g.board) end
    return ok, why
  end
  if iced(st,g.board) then return false,'iced' end
  if act == 'hold' or act == 'hold2' then
    local ok, why = doHold(self, g, act == 'hold2')
    return ok, why
  end
  if not g.piece then return false, 'no-piece' end
  if act == 'left' or act == 'right' then
    local dx = (act == 'left') and -1 or 1
    if not AB.move(board, gid, dx) then return false, 'blocked' end
    if st.combat then self._combat.air(st.combat,g.board,g.piece,gid); checkHealth(self) end
    bumpLockDelay(self, g)
    if not st.result then trySpawnBoard(self, g.board) end
    return true
  elseif act == 'rot' then
    local dir = (arg == -1) and -1 or 1
    if not AB.rotate(board, gid, dir) then return false, 'blocked' end
    if st.combat then self._combat.air(st.combat,g.board,g.piece,gid); checkHealth(self) end
    bumpLockDelay(self, g)
    if not st.result then trySpawnBoard(self, g.board) end
    return true
  elseif act == 'soft' then
    if AB.canMove(board, gid, 0, 1) then
      g.piece.y = g.piece.y + 1
      if st.combat then self._combat.air(st.combat,g.board,g.piece,gid); checkHealth(self) end
      g.score = (g.score or 0) + (self._num.SOFT or 1)
      g.ldT, g.ldResets, g.gravityAcc = -1, 0, 0
      if not st.result then trySpawnBoard(self, g.board) end
      return true
    end
    if AB.canLock(board, gid) then
      lockGroup(self, gid, { soft = true, hard = true })
      return true
    end
    return false, 'supported'
  elseif act == 'hard' then
    if g.tracker then self._burst.attach(st.combat,g,AB) end
    local dropped = AB.hardDrop(board, gid)
    if st.combat then self._combat.air(st.combat,g.board,g.piece,gid) end
    if dropped > 0 then g.score = (g.score or 0) + dropped * (self._num.HARD or 2) end
    if AB.canLock(board, gid) then
      lockGroup(self, gid, { hard = true })
      return true
    end
    -- R2：被队友活动块托住 → 悬停等待，不锁
    -- v6.91：ok 仍为 true（动作被接受、方块已落到支撑面顶端），reason='supported' 只用于
    -- 表现层碰撞反馈（不改变任何玩法/线协议；host 本地读 engine 事件即可）。
    return true, 'supported'
  end
  return false, 'bad-action'
end

local function processInput(self, entry)
  local st = self._active
  if not st or st.result then return end
  local AB = self._board
  local gid = st.playerGroup[entry.player]
  local g = gid and st.groups[gid]
  if not g then
    emit(self, { type = 'input', player = entry.player, action = entry.actName,
      act = entry.act, ok = false, reason = 'not-in-match', seq = entry.seq })
    return
  end
  local ok, why
  if entry.act == 'noop' then
    ok, why = true, nil
  elseif g.offlineSet[entry.player] then
    ok, why = false, 'offline'
  else
    ok, why = applyAction(self, g, entry.act, entry.player, entry.arg)
  end
  -- hard 落点被队友活动块托住（R2 悬停）：ok=true（动作被接受）但 supported=true 供表现层做
  -- 接触反馈；不把 reason 填成失败原因，保持「ok=true ⇒ reason=nil」的既有事件契约。
  local supported = (ok and why == 'supported') and true or false
  local ev = { type = 'input', player = entry.player, action = entry.actName, act = entry.act,
    ok = ok and true or false, reason = (not ok) and why or nil, group = gid, board = g.board,
    seq = entry.seq }
  if supported then ev.supported = true end
  -- 接触格（1 基 col/row）只给碰撞反馈用：被挡/被托的动作发生时取当时活动块；纯表现字段，
  -- 不进线包（EVENT_FORWARD 不含 input）。
  if g.piece and ((not ok and (why == 'blocked' or why == 'supported'))
      or supported) then
    ev.cells = AB.pieceCells(g.piece)
  end
  emit(self, ev)
end

----------------------------------------------------------------------------
-- 计时：重力 / 锁定延迟
----------------------------------------------------------------------------

local function tickGravity(self, dt)
  local st = self._active
  local AB = self._board
  if not st or st.result then return end
  local NUM = self._num
  -- v6.93：AI 块思考期也走自然重力（不在出生行悬停），AI 不参与下方锁定延迟。
  -- v6.94：AI 进入行动期（g.aiPhase == 'act'）后暂停重力——旋转/横移期间只做自己的
  -- 合法动作，不叠加自然下落；落底由行动期最后的合法硬降完成。
  for _, g in ipairs(st.groups) do
    if st.result then return end
    local falling=pieceDt(st,g.board,dt)
    if falling>0 and g.active and not g.offline and g.piece and not (g.isAI and g.aiPhase == 'act') then
      local board = st.boards[g.board]
      local speed = (st.combat and NUM.TACTIC.SPEED or NUM.SPEED)[g.level] or 30
      local interval = speed / 60
      if st.combat and st.combat.deathmatch then interval=interval*.72 end
      if interval <= 0 then interval = 1 / 60 end
      g.gravityAcc = (g.gravityAcc or 0) + falling
      local guard = 0
      while g.gravityAcc + (st.combat and 1e-8 or 0) >= interval and guard < 8 and g.piece do
        g.gravityAcc = g.gravityAcc - interval
        guard = guard + 1
        if AB.canMove(board, g.id, 0, 1) then
          g.piece.y = g.piece.y + 1
          if st.combat then self._combat.air(st.combat,g.board,g.piece,g.id); if checkHealth(self) then return end end
          g.ldT = -1
        else
          if (g.ldT or -1) < 0 then g.ldT = 0 end
        end
      end
    end
  end
  -- 锁定延迟（触底计时，移动/旋转可重置；被队友托住不累计、不锁）
  for _, g in ipairs(st.groups) do
    if st.result then return end
    if not iced(st,g.board) and g.active and not g.offline and g.piece and not g.isAI and (g.ldT or -1) >= 0 then
      local board = st.boards[g.board]
      if AB.canMove(board, g.id, 0, 1) then
        g.ldT = -1
      elseif not AB.canLock(board, g.id) then
        g.ldT = -1
      else
        g.ldT = g.ldT + pieceDt(st,g.board,dt)
        if g.ldT >= (st.combat and NUM.TACTIC.LOCK or NUM.LD_DELAY or 0.5) then
          lockGroup(self, g.id, { gravity = true })
        end
      end
    end
  end
end

----------------------------------------------------------------------------
-- 合作 AI（默认内置 BCTS 1-ply 评估；可注入 spec.ai.plan；思考期走自然重力；不参与重力锁定）
-- v6.91：旧内置启发式（高度/洞/相邻差）只看当前盘面，实测 seed 20261214 无操作
-- 29.25s 顶死只消 4 行，且不会补最左空列。现改为：
--   ① 精确可达枚举：出生位逐次顺时针旋转 → 在出生行逐格横移 → 直落，碰撞口径与
--      实际逐步执行走同一 AB.collidesStack / AB.rotate / AB.move，避免"算得出但走不到"的候选；
--   ② BCTS 8 特征评估（权重真源 NUM.BW / 简易档 NUM.BW_SIMPLE，经 spec.num 注入；
--      缺省用同值兜底）：landing height、eroded piece cells×消行、row/col transitions、
--      holes、hole depth、rows with holes、cumulative wells；
--   ③ 档位只改评估与节奏：1 档=简化评估（弱），2/3 档=BCTS；节奏由 tickAI 用
--      NUM.aiPace(档位, g.level) 现算（显式 aiDelay 优先，测试/回放可锁死）。
-- v6.94（修“合作 AI 瞬移作弊”）：v6.93 及以前到点后在单帧内循环旋转+横移到底再硬降，
-- 玩家只看到方块在出生行停约 2 秒然后一帧瞬移到落点。现在分成三段，全部使用玩家同款
-- 合法原子动作：
--   ① 思考（aiPhase='think'）：g.aiT 累加，方块照 v6.93 自然下落（tickGravity 生效），
--      在人看到起手和下落之后（约 45% aiDelay）才做决定；
--   ② 行动（aiPhase='act'）：决策后进入行动期，重力暂停（不叠加下落，不穿越）。每个
--      动作间隔只执行一个合法动作：顺时针旋转一次，或左/右横移一格；碰撞走 AB.rotate
--      / AB.move。动作间隔 = 剩余节奏预算 / 剩余动作数（至少 1 帧），所以旋转/走格肉
--      眼可见，整块仍约在原 aiDelay 到点收束，思考不会无限悬空；
--   ③ 落点：旋转与横移都对齐计划后，再停顿一个动作间隔，执行一次合法硬降 AB.hardDrop
--      （与玩家 hardDrop 同规则），按真实计分加 dropped*HARD 并锁定。不再逐格软降——
--      软降每下一格都会改 PIECE 差分、增加发包，硬降只产生一次最终位移。
-- 鲁棒性：行动中某一步若被盘面阻挡（如垃圾行上抬/注入的 plan 不可达），重新规划；连续
-- 受阻超过 AI_REPLAN_LIMIT 次则兜底“原地对齐后硬降”（仍逐步执行，不瞬移）。
----------------------------------------------------------------------------

local AI_BW_FALLBACK = { LH = -12.63, ER = 6.60, RT = -9.22, CT = -19.77,
  HO = -13.08, CW = -10.49, HD = -1.61, RH = -24.04 }
local AI_BW_SIMPLE = { LH = -1.00, ER = 1.00, RT = 0, CT = 0, HO = -0.35, CW = 0, HD = 0, RH = 0 }

local function aiEvalPlacement(stack, rows, cols, cells, x, y, bw)
  local sim = {}
  for r = 1, rows do
    local src = stack[r]
    local row = {}
    for c = 1, cols do row[c] = src[c] end
    sim[r] = row
  end
  local lhSum = 0
  for i = 1, #cells do
    local br = y + cells[i][1] - 1
    local bc = x + cells[i][2] - 1
    sim[br][bc] = 2
    lhSum = lhSum + (rows - br + 1)
  end
  local lh = lhSum / #cells
  local eroded, complete = 0, 0
  local r = rows
  while r >= 1 do
    local row = sim[r]
    local full = true
    for c = 1, cols do if row[c] == 0 then full = false break end end
    if full then
      for c = 1, cols do if row[c] == 2 then eroded = eroded + 1 end end
      table.remove(sim, r)
      local nr = {}
      for c = 1, cols do nr[c] = 0 end
      table.insert(sim, 1, nr)
      complete = complete + 1
    else
      r = r - 1
    end
  end
  local epc = eroded * complete
  local rt = 0
  for rr = 1, rows do
    local row = sim[rr]
    local prev = true
    for c = 1, cols do
      local cur = row[c] ~= 0
      if cur ~= prev then rt = rt + 1 end
      prev = cur
    end
    if not prev then rt = rt + 1 end
  end
  local ct, holes, hdepth, rowsWithHoles = 0, 0, 0, 0
  local heights = {}
  local rowHasHole = {}
  for c = 1, cols do
    local prev = false
    local seen = false
    local filledAbove = 0
    local colH = 0
    for rr = 1, rows do
      local cur = sim[rr][c] ~= 0
      if cur ~= prev then ct = ct + 1 end
      prev = cur
      if cur then
        if not seen then colH = rows - rr + 1; seen = true end
        filledAbove = filledAbove + 1
      elseif seen then
        holes = holes + 1
        hdepth = hdepth + filledAbove
        rowHasHole[rr] = true
      end
    end
    if not prev then ct = ct + 1 end
    heights[c] = colH
  end
  for rr = 1, rows do if rowHasHole[rr] then rowsWithHoles = rowsWithHoles + 1 end end
  local cw = 0
  for c = 1, cols do
    local left = rows + 1
    if c > 1 then left = heights[c - 1] end
    local right = rows + 1
    if c < cols then right = heights[c + 1] end
    local nb = left
    if right < nb then nb = right end
    local d = nb - heights[c]
    if d > 0 then cw = cw + d * (d + 1) / 2 end
  end
  return bw.LH * lh + bw.ER * epc + bw.RT * rt + bw.CT * ct
    + bw.HO * holes + bw.CW * cw + bw.HD * hdepth + bw.RH * rowsWithHoles
end

-- 同一个候选只计一次战术收益，避免为多枚标记牺牲地形。按真实朝向和格号查共边，
-- 不写棋盘、不消耗元素，也不在每个候选上完整执行扩散和地形结算。
local function aiTactics(self,g,p)
  local c,E = self._active.combat, self._combat
  if not c or not p.aura or p.aura==0 or #c.boards[g.board].marks==0 then return end
  local targets={}
  local foe=c.boards[3-g.board]
  for i=1,4 do
    local el=E.rune(p.aura,i,p.name)
    if el and el<=7 then
      local choices={}
      targets[i]=choices
      for _,m in ipairs(c.boards[g.board].marks) do
        local r=E.match(el,m)
        if r and m.left>0 then
          local value=16
          if r.kind=='freeze' then value=foe.chill>0 and 6 or (c.goal==3 and 28 or 22)
          elseif r.kind=='overload' then value=8
          elseif r.kind=='crystal' and c.boards[g.board].shield>0 then value=9 end
          local k=m.row*32+m.col
          for _,d in ipairs({-32,32,-1,1}) do
            choices[k+d]=math.max(choices[k+d] or 0,value)
          end
        end
      end
    end
  end
  return targets
end

local function defaultAIPlan(self, g, board, piece)
  local AB = self._board
  local P = self._pieces
  local p = piece or g.piece
  local targets=aiTactics(self,g,p)
  local rows, cols = board.rows, board.cols
  local NUM = self._num
  local bw = AI_BW_FALLBACK
  if self._active.aiLevel == 1 then
    bw = (NUM and NUM.BW_SIMPLE) or AI_BW_SIMPLE
  elseif NUM and NUM.BW then
    bw = NUM.BW
  end
  local stack = board.cells
  local x0, y0 = p.x, p.y
  local cells = p.cells
  local best = nil
  local ok = not AB.collidesStack(board, cells, x0, y0)
  for t = 0, 3 do
    if not ok then break end
    local wmin, wmax = 4, 1
    for i = 1, #cells do
      if cells[i][2] < wmin then wmin = cells[i][2] end
      if cells[i][2] > wmax then wmax = cells[i][2] end
    end
    local xs = { x0 }
    -- 包围盒内的前导空列允许锚点为 0 / -1；不要漏掉可达的最左列。
    for x = x0 - 1, 2 - wmin, -1 do
      if AB.collidesStack(board, cells, x, y0) then break end
      xs[#xs + 1] = x
    end
    for x = x0 + 1, cols - wmax + 1 do
      if AB.collidesStack(board, cells, x, y0) then break end
      xs[#xs + 1] = x
    end
    for _, x in ipairs(xs) do
      local y = y0
      while y < rows and not AB.collidesStack(board, cells, x, y + 1) do y = y + 1 end
      local score = aiEvalPlacement(stack, rows, cols, cells, x, y, bw)
      if targets and y>5 then
        local gain=0
        for i=1,4 do
          local v=cells[i]
          local k=(y+v[1]-1)*32+x+v[2]-1
          if targets[i] then gain=math.max(gain,targets[i][k] or 0) end
        end
        score=score+gain
      end
      if (not best) or score > best.score + 1e-9
        or (math.abs(score - best.score) <= 1e-9 and (x < best.x or (x == best.x and t < best.rot))) then
        best = { x = x, y = y, rot = t, score = score }
      end
    end
    cells = P.rotateCells(cells, p.n, 1)
    ok = not AB.collidesStack(board, cells, x0, y0)
  end
  return best
end

-- 污染块、危险高位或已经存满两槽时比较换块。只读取界面公开的下一块与存取槽。
-- 需要至少抵过一个洞和部分落高的代价，才值得动用这一手的存取机会。
local function aiSwap(self,g,board,plan)
  local AB=self._board
  if not self._active.combat or not g.canHold or not plan or g.tracker or
      self._active.aiLevel==1 or not AB.canMove(board,g.id,0,1) then return false end
  if not g.piece.cells[5] and not g.hold2Name and plan.y>10 then return false end
  local score=plan.score+24
  local chosen
  for i=1,g.hold2Name and 2 or 1 do
    local saved
    if g.hold2Name then saved=i==1 and g.heldPiece or g.heldPiece2 end
    local name=saved and saved.name or g.nextName
    if name then
      local p=AB.spawnShape(board,g.id,name,saved)
      p.aura=saved and saved.aura or g.nextAura
      if not AB.collides(board,g.id,p.cells,p.x,p.y) then
        if saved and not AB.collides(board,g.id,p.cells,p.x,p.y+1) then p.y=p.y+1 end
        local alt=defaultAIPlan(self,g,board,p)
        if alt and alt.score>score then chosen,score=i,alt.score end
      end
    end
  end
  if not chosen then return false end
  local elapsed=g.aiT
  if not doHold(self,g,chosen==2) then return false end
  -- 当前帧只执行存取。下个时步重读实际形状及空中反应，用剩余时间完成动作。
  g.aiT=elapsed
  return true
end

local function planAI(self, g, board)
  if not self._ai or type(self._ai.plan) ~= 'function' then
    return defaultAIPlan(self, g, board)
  end
  local AB = self._board
  local ctx = {
    board = g.board, cols = board.cols, rows = board.rows,
    cells = AB.copyCells(board),
    piece = { name = g.piece.name, n = g.piece.n, rot = g.piece.rot,
      x = g.piece.x, y = g.piece.y, cells = copyBox(g.piece.cells) },
    nextName = g.nextName, holdName = g.holdName, hold2Name = g.hold2Name, canHold = g.canHold,
    level = g.level, aiLevel = self._active.aiLevel,
  }
  return self._ai.plan(ctx)
end

local AI_THINK_SHARE = 0.45   -- 思考期占 aiDelay 比例；其余 55% 留给可见的逐步动作与落点停顿
local AI_MIN_STEP = .10      -- 联机 AI 每一步都留出可见的决策间隔
local AI_REPLAN_LIMIT = 2     -- 连续受阻重规划上限；超过后兜底原地硬降

local function aiDelayFor(self, g)
  local st = self._active
  local delay = g.aiDelay
  if delay == nil then
    -- 未显式给 aiDelay → 按 NUM.aiPace(档位, 当前等级) 现算（与单机 AI 同一节奏真源）
    local pace = self._num and self._num.aiPace
    if type(pace) == 'function' then delay = pace(st.aiLevel or self._aiLevel, g.level or 1) end
    if delay == nil then delay = AI_DELAY_BY_LEVEL[st.aiLevel] or self._aiDelay end
    if st.combat then delay=delay*self._num.TACTIC.AI end
  end
  return delay or 0
end

-- 决策：只定目标（不动方块）。目标表 {x=锚点列, rot=顺时针步数}；nil/越界/不可达由执行面兜底。
local function aiSurface(board,previous)
  local heights=previous or {}
  for x=1,board.cols do
    local top=board.rows+1
    for y=1,board.rows do
      if board.cells[y][x]~=0 then top=y;break end
    end
    if previous and top~=previous[x] then return false end
    heights[x]=top
  end
  return heights
end

local function aiBeginPlan(self, g, board, forceFallback)
  local p = g.piece
  local plan = nil
  if not forceFallback then plan = planAI(self, g, board) end
  if not g.aiStats and not self._ai and aiSwap(self,g,board,plan) then return end
  local fallback = forceFallback or type(plan) ~= 'table'
  local tx = type(plan) == 'table' and tonumber(plan.x) or nil
  if tx == nil then tx = p.x; fallback = true end
  tx = math.floor(tx)
  if tx < -3 or tx > board.cols + 3 then tx = p.x; fallback = true end
  local rot = 0
  if not fallback then rot = math.floor(numOr(plan.rot, 0)) % 4 end
  g.aiWork = { x = tx, rot = rot, size=#p.cells,
    surface = self._active.combat and aiSurface(board) or nil }
  local stt = g.aiStats
  if not stt then
    stt = { rot = 0, move = 0, hardDropped = 0, plans = 0, replans = 0,
      think = g.aiT or 0, interval = 0 }
    g.aiStats = stt
  end
  stt.plans = stt.plans + 1
  if fallback then stt.fallback = true end
  -- 剩余动作数：旋转步数 + 横移格数 + 最后硬降（对齐后还要等一个间隔=落点停顿）
  local n = rot + math.abs(tx - p.x) + 1
  if n < 1 then n = 1 end
  local remain = aiDelayFor(self, g) - (g.aiT or 0)
  local iv = remain / n
  if iv < AI_MIN_STEP then iv = AI_MIN_STEP end
  g.aiInterval = iv
  stt.interval = iv
  stt.think = stt.think or (g.aiT or 0)
  if g.aiPhase ~= 'act' then
    stt.think = g.aiT or 0
    g.aiPhase = 'act'
    g.aiActT = 0
  end
end

-- 执行一个合法原子动作。返回 'moved' | 'replan' | 'locked' | 'wait'。
local function aiDoAction(self, g)
  local st = self._active
  local AB = self._board
  local board = st.boards[g.board]
  local p = g.piece
  local w = g.aiWork
  local stt = g.aiStats
  if w.surface and stt.replans<AI_REPLAN_LIMIT and
     (#p.cells~=w.size or not aiSurface(board,w.surface)) then return 'replan' end
  if w.rot > 0 then
    if not AB.rotate(board, g.id, 1) then return 'replan' end
    w.rot = w.rot - 1
    stt.rot = stt.rot + 1
    return 'moved'
  end
  if p.x ~= w.x then
    local dx = w.x > p.x and 1 or -1
    if not AB.move(board, g.id, dx) then return 'replan' end
    stt.move = stt.move + 1
    return 'moved'
  end
  -- 已对齐：一次合法硬降（玩家同规则），按真实硬降距离计分
  if g.tracker then self._burst.attach(self._active.combat,g,AB) end
  local dropped = AB.hardDrop(board, g.id)
  if dropped > 0 then
    stt.hardDropped = stt.hardDropped + dropped
    g.score = (g.score or 0) + dropped * (self._num.HARD or 2)
  end
  if AB.canLock(board, g.id) then
    emit(self, { type = 'ai', board = g.board, group = g.id, name = p.name,
      x = p.x, rot = p.rot, y = p.y, dropped = stt.hardDropped, hard = true,
      rotations = stt.rot, moves = stt.move, replans = stt.replans, plans = stt.plans,
      think = stt.think, interval = stt.interval,
      plan = stt.fallback and 'fallback' or 'step' })
    lockGroup(self, g.id, { ai = true, hard = true })
    return 'locked'
  end
  -- 被其他活动块托住：等支撑移开的那次动作再硬降/锁定（不重复计分）
  return 'wait'
end

local function tickAI(self, dt)
  local st = self._active
  if not st or st.result then return end
  for _, g in ipairs(st.groups) do
    if st.result then return end
    local thinking=pieceDt(st,g.board,dt)
    if g.isAI and g.active and g.piece and not iced(st,g.board) then
      g.aiT = (g.aiT or 0) + thinking
      local delay = aiDelayFor(self, g)
      if g.aiPhase ~= 'act' then
        -- 思考期：只观察与累积（重力由 tickGravity 自然施加），到点才做决定
        -- 已知追击存在时让实格先粘住，期间照常受重力影响。封闭格不能无限等待。
        if g.aiT >= delay * AI_THINK_SHARE and (not g.tracker or g.tracker.t>=g.tracker.dur) then
          g.aiPhase = 'act'
          g.aiActT = 0
          aiBeginPlan(self, g, st.boards[g.board], false)
        end
      else
        g.aiActT = (g.aiActT or 0) + thinking
        -- 一个时步至多执行一个原子动作：即使 dt 偶发偏大也不允许同帧连走多步/瞬移。
        if g.aiPhase == 'act' and g.piece and g.aiWork and g.aiStats
          and g.aiActT + 1e-9 >= g.aiInterval and not st.result then
          -- 卡顿时丢弃积压时间，不能在下一帧连走。
          g.aiActT = math.min(math.max(0, g.aiInterval - AI_MIN_STEP),
            math.max(0, g.aiActT - g.aiInterval))
          local r = aiDoAction(self, g)
          if r == 'replan' then
            local stt = g.aiStats
            stt.replans = stt.replans + 1
            aiBeginPlan(self, g, st.boards[g.board], stt.replans > AI_REPLAN_LIMIT)
          end
        end
      end
    end
  end
end

----------------------------------------------------------------------------
-- 构造
----------------------------------------------------------------------------

function M.new(spec)
  spec = spec or {}
  local P = spec.pieces
  if not P and spec.piecesModule and spec.piecesModule.new then
    P = spec.piecesModule.new({ shapes = assert(spec.shapes, 'core_arena: piecesModule 需要 spec.shapes'),
      cols = numOr(spec.baseCols, 10) })
  end
  assert(P, 'core_arena: 需要 spec.pieces（core_pieces 实例）或 piecesModule+shapes')
  local skillModule = assert(spec.skill, 'core_arena: 需要 spec.skill（core_mp_skill 模块）')
  assert(type(skillModule.canCast) == 'function' and type(skillModule.cast) == 'function'
    and type(skillModule.lock) == 'function' and type(skillModule.tick) == 'function',
    'core_arena: spec.skill 不符合 core_mp_skill 接口')
  local boardKit = assert(spec.arenaBoard,
    'core_arena: 需要 spec.arenaBoard（core_arena_board 模块；请与 pieces/boardModule 一起注入）')
  assert(type(boardKit.new) == 'function', 'core_arena: spec.arenaBoard 应为 core_arena_board 模块')
  local holeRng = spec.holeRng or (spec.holeRand and { rand = spec.holeRand }) or nil
  if not holeRng then holeRng = boardKit.makeFallbackRng(math.floor(numOr(spec.seed, 20261214)) + 99991) end
  local AB = boardKit.new({
    pieces = P, boardModule = spec.boardModule, boardFactory = spec.boardFactory,
    board = spec.board, rows = numOr(spec.rows, 20),
    garbageColor = spec.garbageColor, holeRng = holeRng, seed = spec.seed,
  })
  local rngModule = spec.rngModule
  local rngFactory = spec.rngFactory
  if not rngFactory and rngModule and rngModule.new then
    local bag = spec.bag
    rngFactory = function(seed) return rngModule.new({ bag = bag, seed = seed }) end
  end
  if not rngFactory and not spec.rngs then
    rngFactory = function(seed) return makeFallbackBag(seed) end
  end
  local aiLevel = math.floor(numOr(spec.aiLevel, 2))
  if aiLevel < 1 then aiLevel = 1 elseif aiLevel > 3 then aiLevel = 3 end
  local A = {}
  A._pieces = P
  A._board = AB
  A._skillModule = skillModule
  A._combat = spec.combat
  A._burst = spec.combat and spec.burst
  A._num = resolveNum(spec.num)
  A._rngFactory = rngFactory
  A._rngs = spec.rngs
  A._ai = spec.ai
  A._aiLevel = aiLevel
  A._aiDelay = numOr(spec.aiDelay, AI_DELAY_BY_LEVEL[aiLevel] or 0.65)
  A._aiPace = (spec.aiDelay == nil)
  A._matchSeconds = numOr(spec.matchSeconds, 240)
  A._seed = math.floor(numOr(spec.seed, 20261214))
  A._baseCols = math.floor(numOr(spec.baseCols, 10))
  A._colsPerExtraGroup = math.floor(numOr(spec.colsPerExtraGroup, 2))
  A._rows = math.floor(numOr(spec.rows, 20))
  A._holeRng = holeRng
  A._active = nil
  A._lastResult = nil
  A._inputQueue = {}
  A._events = {}
  A._lockDepth = 0
  setmetatable(A, { __index = M })
  return A
end

----------------------------------------------------------------------------
-- 开始 / 结束 / 阶段
----------------------------------------------------------------------------

function M:begin(match)
  if self._active then
    return false, 'match-active', self._active.id
  end
  local norm, err = validateMatch(match, self)
  if not norm then return false, 'bad-match', err end
  local AB = self._board
  local mode = norm.mode
  local players = norm.players
  local seedBase = math.floor(numOr(norm.seed, self._seed))

  -- 分队列（前半队1、后半队2；合作全队1 + AI 队2）
  local teamPlists = { [1] = {}, [2] = {} }
  local specsByBoard = { [1] = {}, [2] = {} }
  if mode == 0 then
    for i = 1, #players do teamPlists[1][i] = players[i] end
    specsByBoard[1] = splitPairs(teamPlists[1],self._combat and (#players>=7 and 4 or 3))
    specsByBoard[2] = { { role = M.ROLE.SINGLE, players = {}, isAI = true } }
  else
    local split = math.floor(#players / 2)
    for i = 1, #players do
      if i <= split then teamPlists[1][#teamPlists[1] + 1] = players[i]
      else teamPlists[2][#teamPlists[2] + 1] = players[i] end
    end
    specsByBoard[1] = splitPairs(teamPlists[1],self._combat and 2)
    specsByBoard[2] = splitPairs(teamPlists[2],self._combat and 2)
  end

  local colsByBoard = { [1] = 0, [2] = 0 }
  for bi = 1, 2 do
    local n = #specsByBoard[bi]
    colsByBoard[bi] = self._baseCols + self._colsPerExtraGroup * (n - 1)
  end

  -- 全局组顺序：先 board1，再 board2；group.id = 下标 1..N
  local groups = {}
  local boardGroupIds = { [1] = {}, [2] = {} }
  local playerGroup = {}
  local gid = 0
  for bi = 1, 2 do
    local specs = specsByBoard[bi]
    for idx = 1, #specs do
      local s = specs[idx]
      gid = gid + 1
      boardGroupIds[bi][#boardGroupIds[bi] + 1] = gid
      local skillLevel = norm.aiLevel
      if not s.isAI then
        skillLevel = nil
        for _, p in ipairs(s.players) do
          local lv = norm.levels[p] or 1
          if skillLevel == nil or lv < skillLevel then skillLevel = lv end
        end
        if skillLevel == nil then skillLevel = 1 end
      end
      local gseed = seedBase + (gid - 1) * 7919
      local rng = nil
      if self._rngs and self._rngs[gid] then rng = self._rngs[gid]
      elseif self._rngFactory then rng = self._rngFactory(gseed) end
      assert(rng and rng.take, 'core_arena: rng 不可用（需要 rngModule/rngFactory/rngs）')
      local g = {
        id = gid, team = bi, board = bi, colorIdx = idx,
        role = s.role, players = s.players, actionPlayer = s.actionPlayer,
        rotationPlayer = s.rotationPlayer, isAI = s.isAI and true or false,
        tag = tagFor(s.players, s.isAI),
        active = true, offline = false, offlineSet = {}, offlinePlayers = {},
        waitingSpawn = false, topout = false,
        piece = nil, pieceBag = 0, nextName = nil, nextBag = 0,
        elements=self._combat,auraSeed=(gseed+norm.id*1723+norm.round*3719)%2147483646+1,
        next2Name = nil, next2Bag = 0, bagQ = {},
        holdName = nil, holdBag = 0, canHold = true, pendingSpawn = nil,
        rng = rng, seed = gseed,
        skillLevel = skillLevel,
        skill = self._skillModule.new(skillLevel, false, self._combat~=nil),
        level = 1, score = 0, lines = 0, combo = 0, maxCombo = 0, b2b = false,
        pieceCount = 0, gravityAcc = 0, ldT = -1, ldResets = 0,
        aiT = 0, aiDelay = norm.aiDelay, aiPlanDone = false,
      }
      groups[gid] = g
      if not s.isAI then
        for _, p in ipairs(s.players) do playerGroup[p] = gid end
      end
    end
  end

  local boards = {}
  for bi = 1, 2 do
    local kind
    if mode == 0 then
      kind = (bi == 2) and 'ai' or 'players'
    else
      kind = 'team'
    end
    local board = AB.newBoard({
      index = bi, team = bi, kind = kind, cols = colsByBoard[bi],
      rows = self._rows, groupIds = boardGroupIds[bi],
    })
    boards[bi] = board
    board.team = bi
  end

  local limit = norm.matchSeconds
  if limit < 0 then limit = 0 end
  local st = {
    id = norm.id, round = norm.round, mode = mode, host = norm.host,
    players = players, names = norm.names, ready = norm.ready, left = norm.left,
    stage = norm.stage, levels = norm.levels, aiLevel = norm.aiLevel,
    boards = boards, groups = groups, playerGroup = playerGroup,
    boardGroups = boardGroupIds,
    clock = { left = limit > 0 and limit or 0, limit = limit > 0 and limit or 0 },
    elapsed = 0, seq = 0, eventSeq = 0,
    result = nil, seed = seedBase, abyssSeed = seedBase + norm.id*1697 + norm.round*4877,
  }
  if self._combat then st.combat = self._combat.new(boards, {deathmatch=limit==0,goal=norm.goal}) end
  self._active = st
  self._inputQueue = {}
  self._events = {}
  self._lockDepth = 0
  self._lastResult = nil

  for i = 1, #groups do drawNext(groups[i]) end
  trySpawnBoard(self, 1)
  if not st.result then trySpawnBoard(self, 2) end
  if st.result then
    -- 理论不可能（空盘）；保险：清空并报错
    self._active = nil
    return false, 'bad-match', '开局出块失败'
  end
  return true, self:snapshot()
end

function M:finish()
  if not self._active then return false, 'no-match' end
  self._active = nil
  self._inputQueue = {}
  self._events = {}
  self._lockDepth = 0
  return true
end

function M:isActive()
  return self._active ~= nil
end

function M:activeMatchId()
  local st = self._active
  if not st then return nil end
  return st.id, st.round
end

function M:lastResult()
  return self._lastResult and copyResult(self._lastResult) or nil
end

function M:isCurrent(matchId, round)
  local st = self._active
  if not st then return false end
  if matchId ~= nil and tonumber(matchId) ~= st.id then return false end
  if round ~= nil and tonumber(round) ~= st.round then return false end
  return true
end

function M:setStage(stage)
  local st = self._active
  if not st then return false, 'no-match' end
  local s = tostring(stage or ''):upper()
  if s ~= M.STAGE.PLAY and s ~= M.STAGE.RUN and s ~= M.STAGE.SETTLE then
    return false, 'bad-stage'
  end
  if st.result then
    if s == M.STAGE.SETTLE then return true end
    return false, 'settled'
  end
  if s == st.stage then return true end
  if s == M.STAGE.PLAY then
    if st.stage == M.STAGE.RUN then return false, 'bad-transition' end
    st.stage = M.STAGE.PLAY
    return true
  elseif s == M.STAGE.RUN then
    if st.stage ~= M.STAGE.PLAY then return false, 'bad-transition' end
    st.stage = M.STAGE.RUN
    trySpawnBoard(self, 1)
    if not st.result then trySpawnBoard(self, 2) end
    if st.result then return false, 'settled' end
    return true
  else -- SETTLE（外部提前结束；不伪造 result，stage 冻结）
    st.stage = M.STAGE.SETTLE
    return true
  end
end

function M:setLeft(sec)
  local st = self._active
  if not st then return false, 'no-match' end
  st.left = tonumber(sec)
  return true
end

function M:setHost(player)
  local st = self._active
  if not st then return false, 'no-match' end
  player = tonumber(player)
  if not player or not st.playerGroup[player] then return false, 'not-in-match' end
  st.host = player
  return true
end

function M:setClock(left, limit)
  local st = self._active
  if not st then return false, 'no-match' end
  if limit ~= nil then
    limit = numOr(limit, 0)
    if limit < 0 then limit = 0 end
    st.clock.limit = limit
  end
  if left ~= nil then
    left = numOr(left, 0)
    if left < 0 then left = 0 end
    st.clock.left = left
  else
    st.clock.left = st.clock.limit
  end
  return true
end

function M:setBoardCells(boardIdx, cells)
  local st = self._active
  if not st then return false, 'no-match' end
  local board = st.boards[tonumber(boardIdx) or 0]
  if not board then return false, 'bad-board' end
  if type(cells) ~= 'table' then return false, 'bad-cells' end
  for r = 1, board.rows do
    local src = cells[r]
    if type(src) ~= 'table' then return false, 'bad-cells' end
    for c = 1, board.cols do board.cells[r][c] = src[c] or 0 end
  end
  if st.combat then
    local b=st.combat.boards[board.index]
    b.marks,b.body,b.rev={},{},b.rev+1
  end
  return true
end

function M:setCharge(groupId, charge)
  local st = self._active
  if not st then return false, 'no-match' end
  local g = st.groups[tonumber(groupId) or 0]
  if not g or not g.skill then return false, 'bad-group' end
  local SM = self._skillModule
  local maxCharge = (SM.NUM and SM.NUM.CHARGE_MAX) or 40
  local v = numOr(charge, 0)
  if v < 0 then v = 0 elseif v > maxCharge then v = maxCharge end
  g.skill.charge = v
  return true
end

----------------------------------------------------------------------------
-- 输入 / 离线接管
----------------------------------------------------------------------------

function M:input(player, action, arg, opts, round5)
  local st = self._active
  if not st then return false, 'no-match' end
  local matchId, round, seq = nil, nil, nil
  if type(opts) == 'table' then
    matchId, round, seq = opts.matchId, opts.round, opts.seq
  elseif opts ~= nil then
    -- 兼容 A:input(player, action, arg, matchId[, round]) 五参写法
    matchId = tonumber(opts)
    if round5 ~= nil then round = tonumber(round5) end
  end
  local norm, raw = normalizeAction(action)
  if not norm then return false, 'bad-action' end
  -- 兼容 A:input(player, action, seq) 的第三参写法
  if opts == nil and type(arg) == 'number' then
    if not (norm == 'rot' and arg == -1) then
      seq = arg
      arg = nil
    end
  end
  if matchId ~= nil and tonumber(matchId) ~= st.id then return false, 'stale' end
  if round ~= nil and tonumber(round) ~= st.round then return false, 'stale' end
  player = tonumber(player)
  if not player or not st.playerGroup[player] then return false, 'not-in-match' end
  if st.result then return false, 'settled' end
  if st.stage ~= M.STAGE.RUN then return false, 'not-running' end
  if st.combat and st.combat.stop>0 then return false, 'freeze' end
  local g = st.groups[st.playerGroup[player]]
  if g and g.offlineSet[player] then return false, 'offline' end
  if g and norm~='skill' and iced(st,g.board) then return false,'iced' end
  self._inputQueue[#self._inputQueue + 1] = {
    player = player, act = norm, actName = raw or tostring(action),
    arg = arg, seq = seq,
  }
  return true
end

-- 技能填洞不重置连消，不从自己补出的行回充。行数、伤害与跨盘飞弹照常生效。
local function tickBurst(self,st,dt)
  local c,ab=self._combat,self._board
  self._burst.pursue(st.combat,dt,st.groups,ab)
  self._burst.seeds(st.combat,dt,ab,c,self._pieces.colorOf('S'),function(gid,res,fromCore)
    local g=st.groups[gid]
    local n=res.cleared
    local gain=(self._num.SCORE[n] or 100*n)*g.level
    g.score,g.lines=g.score+gain,g.lines+n
    g.level=math.min(self._num.LEVEL_CAP,g.lines//self._num.LEVEL_UP_LINES+1)
    c.clear(st.combat,g.board,res.rows)
    emit(self,{type='clear',board=g.board,group=gid,n=n,rows=res.rows,score=gain,
      lines=g.lines,level=g.level,combo=g.combo,b2b=false,skillExtra=0,seed=true,sprout=fromCore})
  end)
end

function M:step(dt, inputs)
  local st = self._active
  if not st then return false, 'no-match' end
  if st.result then return false, 'settled' end
  if st.stage ~= M.STAGE.RUN then return false, 'not-running' end
  dt = tonumber(dt) or 0
  if dt ~= dt or dt < 0 then dt = 0 end
  if st.combat and st.combat.stop>0 then
    local skip=math.min(dt,st.combat.stop)
    st.combat.stop=math.max(0,st.combat.stop-skip)
    if st.combat.stop<1e-7 then st.combat.stop=0 end
    self._inputQueue={}
    dt=dt-skip
    if dt<=1e-7 then return true end
    inputs=nil
  end
  if type(inputs) == 'table' then
    for i = 1, #inputs do
      local e = inputs[i]
      if type(e) == 'table' then
        self:input(e.player, e.action, e.arg, e)
      end
    end
  end
  st.seq = (st.seq or 0) + 1
  if st.combat and st.clock.limit>0 then dt=math.min(dt,st.clock.left) end
  st.elapsed = (st.elapsed or 0) + dt
  local timedOut = false
  if (st.clock.limit or 0) > 0 then
    st.clock.left = st.clock.left - dt
    if st.clock.left <= 0 then
      st.clock.left = 0
      timedOut = true
    end
  end
  if st.combat then
    self._combat.tick(st.combat,dt)
    for _,g in ipairs(st.groups) do
      if g.entry then
        g.entry=g.entry-pieceDt(st,g.board,dt)
        if g.entry<=1e-7 then g.entry=nil end
      end
    end
    if self._burst and not self._combat.loser(st.combat) then tickBurst(self,st,dt) end
    if checkHealth(self) then self._inputQueue = {}; return true end
  end
  local q = self._inputQueue
  self._inputQueue = {}
  for i = 1, #q do
    processInput(self, q[i])
    if st.result then break end
    if st.combat and st.combat.stop>0 and not timedOut then return true end
  end
  if not st.result then
    for i = 1, #st.groups do
      local g = st.groups[i]
      if g.skill then
        local before = g.skill.left or 0
        self._skillModule.tick(g.skill, dt)
        local after = g.skill.left or 0
        if before > 0 and after <= 0 then
          emit(self, { type = 'skill-end', board = g.board, group = g.id })
        end
      end
    end
  end
  if not st.result then tickAI(self, dt) end
  if not st.result then tickGravity(self, dt) end
  if not st.result and st.combat then
    for bi=1,2 do
      local n=self._combat.drainEnergy(st.combat,bi)
      if n>0 then
        for _,gid in ipairs(st.boards[bi].groupIds) do
          local g=st.groups[gid]
          if g.active and not g.offline and not g.isAI then
            self:setCharge(gid,(g.skill.charge or 0)+n)
          end
        end
      end
    end
  end
  if not st.result and timedOut then
    if st.combat then self._combat.flush(st.combat) end
    if not checkHealth(self) then settleByTime(self) end
  end
  if not st.result then
    trySpawnBoard(self, 1)
    if not st.result then trySpawnBoard(self, 2) end
  end
  return true
end

function M:setOffline(player, offline)
  local st = self._active
  local AB = self._board
  if not st then return false, 'no-match' end
  player = tonumber(player)
  local gid = player and st.playerGroup[player]
  if not gid then return false, 'not-in-match' end
  local g = st.groups[gid]
  if offline == nil then offline = true end
  if offline then
    if g.offlineSet[player] then return true end
    g.offlineSet[player] = true
    local off = {}
    for _, p in ipairs(g.players) do
      if g.offlineSet[p] then off[#off + 1] = p end
    end
    table.sort(off)
    g.offlinePlayers = off
    local offCount = #off
    if offCount >= #g.players then
      g.active = false
      g.offline = true
      if self._burst then self._burst.detach(st.combat,g) end
      if g.piece then
        AB.removePiece(st.boards[g.board], gid)
        g.piece = nil
      end
      g.waitingSpawn = false
      g.pendingSpawn = nil
      emit(self, { type = 'offline', player = player, group = gid, board = g.board,
        takeover = false, all = true })
      if not st.result then checkBoardEmpty(self, g.board, M.REASON.OFFLINE) end
    else
      emit(self, { type = 'offline', player = player, group = gid, board = g.board,
        takeover = true, all = false })
      -- 剩余玩家获得全控由 isFullControl 动态判定；技能计时继续
    end
    return true
  else
    if not g.offlineSet[player] then return true end
    if g.offline then
      -- 整组已退役：本局不接受回归（v13 §7 重连 v1 不允许）
      return false, 'no-rejoin'
    end
    g.offlineSet[player] = nil
    local off = {}
    for _, p in ipairs(g.players) do
      if g.offlineSet[p] then off[#off + 1] = p end
    end
    table.sort(off)
    g.offlinePlayers = off
    emit(self, { type = 'online', player = player, group = gid, board = g.board })
    return true
  end
end

function M:disconnect(player)
  return self:setOffline(player, true)
end

function M:reconnect(player)
  return self:setOffline(player, false)
end

----------------------------------------------------------------------------
-- 事件 / 快照
----------------------------------------------------------------------------

function M:events()
  local out = {}
  for i = 1, #self._events do out[i] = self._events[i] end
  return out
end

function M:drainEvents()
  local out = self._events
  self._events = {}
  return out
end

function M:snapshot()
  local st = self._active
  if not st then return nil, 'no-match' end
  local ABb = self._board
  local SM = self._skillModule
  local maxCharge = (SM.NUM and SM.NUM.CHARGE_MAX) or 40
  local out = {
    combat = st.combat and self._combat.snapshot(st.combat,st.groups) or nil,
    version = 1, seq = st.seq or 0, matchId = st.id, round = st.round,
    mode = st.mode, stage = st.stage, host = st.host,
    players = copyArray(st.players), names = copyMap(st.names), ready = copyMap(st.ready),
    left = st.left,
    clock = {
      left = st.clock.left, limit = st.clock.limit,
      running = (st.stage == M.STAGE.RUN and not st.result and (st.clock.limit or 0) > 0) and true or false,
    },
    groups = {}, boards = {}, teams = {},
    result = copyResult(st.result),
    eventSeq = st.eventSeq or 0,
  }
  -- groups
  for i = 1, #st.groups do
    local g = st.groups[i]
    local board = st.boards[g.board]
    local pieceOut, ghostOut = nil, nil
    if g.piece then
      local p = g.piece
      pieceOut = {
        name = p.name, n = p.n, rot = p.rot, x = p.x, y = p.y, color = p.color,
        cells = ABb.pieceCells(p), boxCells = copyBox(p.cells), aura=p.aura,
      }
      local gh = ABb.ghost(board, g.id)
      if gh then ghostOut = gh end
    end
    local offList = {}
    for _, p in ipairs(g.players) do
      if g.offlineSet[p] then offList[#offList + 1] = p end
    end
    table.sort(offList)
    local state
    if g.offline or not g.active or board.over then state = M.GROUP_STATE.OFFLINE
    elseif g.waitingSpawn or not g.piece then state = M.GROUP_STATE.WAIT
    else state = M.GROUP_STATE.ACTIVE end
    local full = isFullControl(g)
    local sState = skillStateOf(self, g)
    local canSkill = false
    if not g.isAI and g.active and not g.offline and g.skill and SM.canCast(g.skill) then
      canSkill = true
    end
    out.groups[i] = {
      id = g.id, tag = g.tag, team = g.team, board = g.board, colorIdx = g.colorIdx,
      role = g.role, players = copyArray(g.players),
      actionPlayer = g.actionPlayer, rotationPlayer = g.rotationPlayer,
      isAI = g.isAI and true or false,
      state = state, active = g.active and true or false, offline = g.offline and true or false,
      offlinePlayers = offList,
      fullControl = full, takeover = (g.role == M.ROLE.DOUBLE and #offList == 1 and g.active and not g.offline) and true or false,
      waitingSpawn = g.waitingSpawn and true or false, topout = g.topout and true or false,
      piece = pieceOut, ghost = ghostOut,
      nextName = g.nextName, next2Name = g.next2Name, holdName = g.holdName, hold2Name = g.hold2Name,
      nextAura=g.nextAura, holdAura=g.heldPiece and g.heldPiece.aura, hold2Aura=g.heldPiece2 and g.heldPiece2.aura,
      holdPollution=g.heldPiece and (#g.heldPiece.cells-4) or 0,
      hold2Pollution=g.heldPiece2 and (#g.heldPiece2.cells-4) or 0,
      canHold = g.canHold and true or false,
      score = g.score or 0, lines = g.lines or 0, level = g.level or 1,
      skillLevel = g.skillLevel or 1,
      combo = g.combo or 0, b2b = g.b2b and true or false,
      charge = g.skill and g.skill.charge or 0, chargeMax = maxCharge,
      cd = g.skill and g.skill.cd or 0,
      cdMax = (st.combat and SM.NUM and SM.NUM.COMBAT_CD) or (SM.NUM and SM.NUM.CD) or 18,
      skillLeft = g.skill and g.skill.left or 0,
      skillDuration = g.skillLevel and SM.durationOf(g.skillLevel) or 0,
      skillState = sState, canSkill = canSkill,
    }
  end
  -- boards
  for bi = 1, 2 do
    local b = st.boards[bi]
    out.boards[bi] = {
      index = bi, team = b.team, kind = b.kind, cols = b.cols, rows = b.rows,
      cells = ABb.copyCells(b), over = b.over and true or false,
      garbage = b.garbage or 0, dry = b.dry or 0,
      groupIds = copyArray(b.groupIds),
    }
  end
  -- teams
  for team = 1, 2 do
    local board = st.boards[team]
    local score, lines, online = 0, 0, false
    local gids = {}
    for _, gid in ipairs(board.groupIds) do
      local g = st.groups[gid]
      score = score + (g.score or 0)
      lines = lines + (g.lines or 0)
      if g.active then online = true end
      gids[#gids + 1] = gid
    end
    out.teams[team] = { team = team, board = team, score = score, lines = lines,
      online = online, groupIds = gids }
  end
  return out
end

-- 调试/测试辅助：导出模块常量（不参与运行）
M.DEFAULT_NUM = DEFAULT_NUM
M.AI_DELAY_BY_LEVEL = AI_DELAY_BY_LEVEL

return M
