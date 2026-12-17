--[[==========================================================================
 tetris/view_arena.lua —— v14 新比赛全屏双盘界面（纯描述：model → nodes, hits）
 ----------------------------------------------------------------------------
 单房唯一一场（用户 2026-12-14 修订）：不做场次选择/多场；观战只看这一场并「关注某一组」。
 画面（1280×720 设计单位，中心原点 y 向上；全部乘 k = clamp(min(W/1280,H/720),1,2)）：
   · 顶栏：模式/轮次（观战加「观战中 ·」前缀）+ 倒计时 + 回厅/退出观战按钮（arena.leave / arena.exitSpectate）
   · v2.0（v691 第3项）**真正复用单人美术**：背景=cfg.MODE_BG 单人构图（cover）+ MODE_THEME 配色；
     两块盘由注入的 view_board.arenaBoard 出——与单机同格心公式/同 cell 尺寸（cell = pitch-gap）/
     同底板（+6）/同外框（2px、frameX/frameY）；逐格方块（同色不跨格合并），格缝网格只铺在
     pitch-cell 的缝里、**不覆盖任何方块格**（保方块高光与边缘）；ghost 逐格淡色投影（与方块重合
     或贴底时跳过）；活动块 groups[].piece.cells 绝对格逐格叠画（多活动块）。
   · 预览/暂存走注入的 view_preview（下一个×1~2 横排 + 暂存；取焦点组；观战跟随关注组）；
     技能区走注入的 view_skill（纳西妲头像/等级/充能水位/圆钮，平移后 hitId 重绑 arena.skill；
     双人行动手灰键只喊搭档，观战/离线只读无热区）；HUD 走注入的 view_hud（单人同款「得分 N　消行 N　等级 N　已填 N」）；
     动态反馈走注入的 view_fx（o.effects：clear/collide/aura 1-based + shake/boardShake 盘组抖动）。
   · 两侧分组卡（观战分组姓名/技能/关注）：组色条 + 第N组·P标签 + 玩家姓名（▲行动手/★旋转手/◎全控）
     + 技能状态与进度条（充能/可释放/释放中/冷却/离线/等待出块/全控/接管）+ 分数/消行；
     观战者点卡片关注（arena.follow.g<id>），关注组卡片金色高亮 + 盘上该组活动块外框。
   · 移动端/鼠标操作：按本机玩家在本组的职责显示 pad（行动手：左移/右移/加速/直落；旋转手：旋转/存取/技能；
     单人或技能期全控：7 键）；PC 标签带键位（← → ↑ ↓ 空格 G Z），键盘由 main 走现役输入链路，不强制触屏。
   · 落点标记：参与者可点自己盘面一列（arena.mark.c<N>）或点「标记」（arena.mark，进入瞄准态后
     ←→ 选列、再按 H/R 或再点「标记」发送；真实 main 映射：help(H)→mark、restart(R)→confirm、
     settle(Q)→nextRound、数字键 1-6→emote）；轮廓 + 来源 P 号 + 组色由 view_social overlay 画；
     观战者没有标记/没有 pad。真实昵称缺失时 names[pid]='P<号>'（core_room 占位）不重复显示。
   · 情绪消息与「申请下一局」由 view_social 画（view_arena 注入 social 模块后自动合流；不注入时只出主屏）。

 契约（v14 草案）：纯模块 return M + M.new(spec)；不 require / 不 print / 不碰 game.*；chunk 顶层只有表与函数。
 spec = { config, layers, kit, copy?, social?=view_social 模块 }；视图调用 S.model(match, snap, o)。
 snap 直接吃 core_arena 最终快照（或 sync 镜像重建的同构表）：
   { matchId, round, mode(0合作/1对抗), stage, host, players, names, left,
     clock={left,limit}, boards={[1]={cols,rows,cells=行/列ARGB,team,kind,over,groupIds},[2]=...},
     groups={ {id,tag,team,board,colorIdx,role,players,isPlayer...,isAI,state,active,offline,fullControl,
                takeover,waitingSpawn,topout,piece={color,cells={{col,row}}},ghost,score,lines,level,
                combo,b2b,charge,chargeMax,cd,skillLeft,skillDuration,skillState,canSkill}, ... },
     teams={[1]={score,lines,online,board},[2]=...}, result=nil|{winner,reason,board,...} }
 另可读 match.back / snap.back = RUN 回厅投票 {count,need,mine,passed,remaining}（room 51；顶栏回厅按钮显示
 「回大厅投票 X/Y」/「已同意回厅 X/Y · 取消」）；match.stage / snap.stage 为 PLAY/RUN/SETTLE。
 缺 snap.groups / snap.boards 时按 match.players 与 v14 座次规则推导（前半队1、每2人1组、奇数尾单人全控、
 合作全队1且 board2=AI；3v3 方案 A 每队双人+单人/12列）。
 model 读 o = { canvas={W,H} 或 W,H, device='pc'|'mobile', selfId=玩家号（或 me）, spectator=bool,
   social={ markers, toasts, follow, markMode, aimCol, nextApplied, nextPending, emoteReady, markReady, now },
   now=秒, hover/press/focus=hitId, onHover/onPress/onActivate 回调, socialHint 覆盖底部提示 }。

 返回：nodes, hits。nodes 为现役节点数组（cell/stext/hit 三种 tpl，层名只取 view_layers.L）；
 hits 为热区摘要 {id,key,x,y,w,h,enabled,action,release,hold,group,msgId,col}（屏幕真实 px，中心原点）。
 热区层 = toast(80) 且在节点表末尾（压在视觉体之上）；按钮视觉体 = touch(70)；卡片 = card(60)；HUD = hud(40)。

 实例预算（v2.0 实测，见 tests-lua/court_v14_test.lua ⑫ 与 .scratch/v691-art/shots/audit.json）：
   固定成本 = 单人 view_skill.zone 246（徽记 207 块）+ 预览/暂存 ~15 + MODE_BG 构图 ~10
   + 两盘底板/格缝/外框 ~76 + 卡片/操作/社交 ~95；
   空盘 + 社交层：pvp10 441 / coop16 456；半盘 641/716；满盘 833/972；垃圾行 711/816；
   棋盘格最坏（每格异色）833/972。M.BUDGET.screen=1000（430 是 render 软告警；旧双盘真机
   live=721 已跑通）；真机实例数（含本屏 + 常驻层）在集成验收单列。
 交互 action 词表（与 arena/sync 对齐，见 M.actionOf）：left/right/soft/hard/rot/hold/skill；松手 leftUp/rightUp。
========================================================================]]

local M = {}

M.VERSION = 'v2.0-arena-single-art'

-- ===== 语义层（数字只在 view_layers 里出现一次）=====
M.LAYER = {
  bg = 'wash', boardBg = 'plate', board = 'board', frame = 'frame', hud = 'hud',
  card = 'card', button = 'touch', hit = 'toast', overlay = 'toast',
}
M.ROLE = {
  bg = 'arenaBg', boardBg = 'boardBg', board = 'boardCell', block = 'block', grid = 'grid', frame = 'boardFrame',
  team = 'teamLabel', mode = 'modeText', timer = 'timer', timerText = 'timerText',
  leave = 'leaveBtn', leaveText = 'leaveText', card = 'card', cardStrip = 'cardStrip',
  cardTitle = 'cardTitle', cardNames = 'cardNames', cardSkill = 'cardSkill', cardBar = 'cardBar',
  cardBadge = 'cardBadge', cardHit = 'cardHit', cardAI = 'cardAI',
  pad = 'pad', padHit = 'padHit', mark = 'markBtn', markHit = 'markHit', markCol = 'markCol',
  follow = 'followOutline', aim = 'aim',
}

-- ===== 版面（设计单位 1280×720；中心原点、y 向上）=====
M.BASE = { W = 1280, H = 720, KMIN = 1, KMAX = 2 }
M.PITCH = 24            -- 盘格步距（设计单位；格 22 + 缝 2）
M.CELL = 22
M.GAP = 40              -- 两盘内沿间距
M.BOARD_CY = 12         -- 盘中心 y（盘高 20×24=480 ⇒ y∈[-228,252]）
M.CARD = { h = 68, step = 72, top = 244, wMax = 240 }
M.PAD = { w = 96, h = 56, step = 60, firstY = -80 }
M.NEXT = { y = -100, h = 56 }
-- v691：侧栏分区（design 单位 1280×720，全部 ×k）。单人组件（预览/暂存/技能区/HUD）与多人操作
-- 共用侧栏——卡片压到 h=68/step=72 后，把左栏留成「暂存 + 动作键 2×2 + 标记」、右栏留成
-- 「旋转/存取一排 + 下一个横排 + 技能区」。底部社交条固定 toast -248 / chips -300 / hint -345，
-- 10 列时侧栏内沿 272 与 chips 横向重叠 272..308，所以 y<-272 的控件只放 x>308 的区段
-- （技能按钮 x=560、技能行心 420、标记居中 392 都安全；技能区由 view_skill 按 place='right' 平移）。
M.SIDE = {
  leftPad = { { -50, -172 }, { 50, -172 }, { -50, -230 }, { 50, -230 } }, -- 左/右/加速/直落（2×2）
  rightRowY = -38,            -- 右栏旋转/存取一排（旋转在左、存取在右）
  markY = -288,               -- 左栏第 3 行（无动作键时上移到 -172）
  markYAlone = -172,
  holdCy = -112,              -- 暂存 4 格中心
  nextY = -142, nextLabelY = -88, nextStepX = 72, nextLabelXOff = -26,
  nextSpecY = -154, nextSpecLabelY = -100,   -- 观战多一颗「申请下一局」时整体下移
  nextExtraY = 0,
  skillRowX = 420, skillBtnX = 560, skillRowY = -246, skillBtnY = -258,
  previewScale = 0.85,
  hudX = 235, hudW = 310, hudFont = 14,
}
M.TOP = { y = 320, modeX = -400, modeW = 460, modeH = 44, timerW = 132, timerH = 40,
  leaveX = 536, leaveW = 190, leaveH = 44, leaveHitH = 56, labelY = 270 }
M.SOCIAL_HINT_W = 640
M.FONT = { mode = 17, timer = 22, team = 15, cardTitle = 13, cardNames = 11, cardSkill = 11,
  cardAI = 12, badge = 10, pad = 16, padPc = 14, mark = 14, leave = 15 }
M.FONT_MIN = { pc = 12, mobile = 13 }
-- v691 节点账（实测，tests-lua/court_v14_test.lua ⑫ 打印）：复用单人组件后的固定成本
--   技能区 view_skill.zone 246（其中徽记 207 块）+ 预览/暂存 ~15 + 背景构图 ~10 + 逐盘
--   底板1+格缝网格28~34+外框4 + 每占用格 1。空盘 441~456；半盘 641~716；满盘 833~972
--   （最坏棋盘格 972）。430 是 render 的软告警（旧双盘真机 live=721 已跑通）；质量优先
--   「拒绝删减 → 逐格方块」，预算按最坏实测留 30 余量设 1000，真机实例数在集成验收单列。
M.BUDGET = { default = 1000, screen = 1000 }

-- ===== 热区 id 词表（字符串 action）=====
M.HIT = {
  ACTION_PREFIX = 'arena.',
  LEFT = 'arena.left', RIGHT = 'arena.right', ROT = 'arena.rot', SOFT = 'arena.soft',
  HARD = 'arena.hard', HOLD = 'arena.hold', SKILL = 'arena.skill',
  LEAVE = 'arena.leave', EXIT = 'arena.exitSpectate',
  MARK = 'arena.mark', MARKCOL_PREFIX = 'arena.mark.c',
  FOLLOW_PREFIX = 'arena.follow.g',
}

-- pad 动作定义（id=arena 动作词；hold=按住/松手语义；release=松手动作）
M.PAD_ACTION = {
  left  = { id = 'left',  label = '左移 ←', labelM = '左移', key = '←',   hold = true,  release = 'leftUp',  side = 'left' },
  right = { id = 'right', label = '右移 →', labelM = '右移', key = '→',   hold = true,  release = 'rightUp', side = 'left' },
  soft  = { id = 'soft',  label = '加速 ↓', labelM = '加速', key = '↓', hold = true,  release = nil, side = 'left' },
  hard  = { id = 'hard',  label = '直落 空格', labelM = '直落', key = '空格', hold = false, release = nil, side = 'left' },
  rot   = { id = 'rot',   label = '旋转 ↑', labelM = '旋转', key = '↑', hold = false, release = nil, side = 'right' },
  hold  = { id = 'hold',  label = '存取 G', labelM = '存取', key = 'G', hold = false, release = nil, side = 'right' },
  skill = { id = 'skill', label = '技能 Z', labelM = '技能', key = 'Z', hold = false, release = nil, side = 'right' },
  -- v6.92：镜像拇指键（与单机 config.NUM.PHONE.items 的 rot2/hold2 同义）。id 独立，
  -- 规范动作由 action 字段归一，避免两个热区共用同一 hitId。
  rot2  = { id = 'rot2',  action = 'rot',  label = '旋转 ↑', labelM = '旋转', key = '↑', hold = false, release = nil, side = 'right' },
  hold2 = { id = 'hold2', action = 'hold', label = '存取 G', labelM = '存取', key = 'G', hold = false, release = nil, side = 'left' },
}
M.PAD_LEFT = { 'left', 'right', 'soft', 'hard' }
M.PAD_RIGHT = { 'rot', 'hold', 'skill' }
M.PAD_ALL = { 'left', 'right', 'soft', 'hard', 'rot', 'hold', 'skill' }
M.STATE = { PRESS = 'press', HOVER = 'hover', FOCUS = 'focus', NORMAL = 'normal' }
M.STAGE = { PLAY = 'PLAY', RUN = 'RUN', SETTLE = 'SETTLE' }

-- ===== 文案键名契约（语义位 → config.COPY 点路径；缺键回落 M.TEXT）=====
M.COPY_KEY = {
  modeCoop = 'mp.arena.modeCoop', modePvp = 'mp.arena.modePvp', specPrefix = 'mp.arena.specPrefix',
  backVote = 'mp.arena.backVote', backMine = 'mp.arena.backMine',
  teamRed = 'mp.arena.teamRed', teamBlue = 'mp.arena.teamBlue',
  teamCoop = 'mp.arena.teamCoop', teamAI = 'mp.arena.teamAI',
  leave = 'mp.arena.leave', leaveSpec = 'mp.arena.leaveSpec',
  scoreFmt = 'mp.arena.scoreFmt', teamScoreFmt = 'mp.arena.teamScoreFmt', youTag = 'mp.arena.youTag',
  cardTitleFmt = 'mp.arena.cardTitleFmt', cardSingleTag = 'mp.arena.cardSingleTag',
  cardAITitle = 'mp.arena.cardAITitle', cardAISubFmt = 'mp.arena.cardAISubFmt',
  followBadge = 'mp.arena.followBadge',
  skillChargingFmt = 'mp.arena.skillChargingFmt', skillReady = 'mp.arena.skillReady',
  skillTakeFmt = 'mp.arena.skillTakeFmt', skillCdFmt = 'mp.arena.skillCdFmt',
  skillOffline = 'mp.arena.skillOffline', skillTopout = 'mp.arena.skillTopout',
  skillWait = 'mp.arena.skillWait', skillAllctl = 'mp.arena.skillAllctl',
  markBtn = 'mp.arena.markBtn', markBtnSend = 'mp.arena.markBtnSend',
  hintWait = 'mp.arena.hintWait',
}
M.TEXT = {
  mp = {
    arena = {
      modeCoop = '合作 vs AI · 第 %d 轮',
      modePvp = '对抗 · 第 %d 轮',
      specPrefix = '观战中 · ',
      teamRed = '红队', teamBlue = '蓝队', teamCoop = '合作方', teamAI = 'AI 对手',
      leave = '请求回大厅', leaveSpec = '退出观战',
      backVote = '回大厅投票 %d/%d', backMine = '已同意回厅 %d/%d · 取消',
      scoreFmt = '%d 分', teamScoreFmt = '%s · %d 分', youTag = '（你）',
      cardTitleFmt = '第%d组 · %s', cardSingleTag = '全控',
      cardAITitle = 'AI 对手', cardAISubFmt = '%d 分 · %d 行',
      followBadge = '关注',
      skillChargingFmt = '充能 %d/%d', skillReady = '可释放',
      skillTakeFmt = '释放中 %d s', skillCdFmt = '冷却 %d s',
      skillOffline = '离线', skillTopout = '已顶死', skillWait = '等待出块', skillAllctl = '全控',
      markBtn = '标记', markBtnSend = '发送落点',
      hintWait = '等待比赛数据…',
    },
  },
}

-- ===== 纯工具（与 view_* 同一口径）=====
M.parts = function(c)
  local v = c or 0
  if v < 0 then v = v + 4294967296 end
  return (v // 16777216) % 256, (v // 65536) % 256, (v // 256) % 256, v % 256
end
M.mix = function(c1, c2, k)
  k = k or 0.5
  local _, r1, g1, b1 = M.parts(c1)
  local _, r2, g2, b2 = M.parts(c2)
  local function ch(a, b)
    local v = math.floor(a + (b - a) * k + 0.5)
    if v < 0 then return 0 elseif v > 255 then return 255 end
    return v
  end
  return 255 * 16777216 + ch(r1, r2) * 65536 + ch(g1, g2) * 256 + ch(b1, b2)
end
M.isRed = function(c)
  local _, r, g, b = M.parts(c)
  return r >= 180 and (r - g) >= 100 and (r - b) >= 80
end
M.resolve = function(copy, path)
  local cur = copy
  if type(path) ~= 'string' then return nil end
  for part in string.gmatch(path, '[^.]+') do
    if type(cur) ~= 'table' then return nil end
    cur = cur[part]
  end
  return cur
end
M.rect = function(n)
  local x, y, w, h = 0, 0, 0, 0
  if n.pos then x, y = n.pos[1] or 0, n.pos[2] or 0 end
  if n.size then w, h = n.size[1] or 0, n.size[2] or 0 end
  return x - w / 2, y - h / 2, x + w / 2, y + h / 2
end
M.overlap = function(a, b)
  local ax0, ay0, ax1, ay1 = M.rect(a)
  local bx0, by0, bx1, by1 = M.rect(b)
  local ox = math.min(ax1, bx1) - math.max(ax0, bx0)
  local oy = math.min(ay1, by1) - math.max(ay0, by0)
  if ox <= 1e-6 or oy <= 1e-6 then return 0 end
  return ox * oy
end
local function glyphWidth(ch, font)
  local b = string.byte(ch)
  if b and b >= 0x80 then return font end
  if ch == ' ' then return font * 0.55 end
  return font * 0.65
end
M.textNeed = function(text, font, maxW)
  font = font or 16
  text = text or ''
  local lines, best, cur = 1, 0, 0
  local i, n = 1, #text
  while i <= n do
    local b = string.byte(text, i)
    local len = 1
    if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
    local ch = string.sub(text, i, i + len - 1)
    if ch == '\n' then
      if cur > best then best = cur end
      cur = 0
      lines = lines + 1
    else
      cur = cur + glyphWidth(ch, font)
    end
    i = i + len
  end
  if cur > best then best = cur end
  -- 引擎判据 requiredHeight = 1.2×字号×行数 + (0.25×字号+4) = 1.45×字号+4（单行）。
  -- K.text 的 textMinH 用 +6 留余量；复用 view_skill 的键帽文字（12 号/22 高 → 需 21.4）合法，
  -- 这里用引擎口径 +4，避免把合法复用节点误报成 A_TEXT_H（仍严格于引擎：小于 21.4 必报）。
  local needH = lines * (font * 1.45 + 4)
  if maxW and maxW > 0 and best > maxW then
    local total = 0
    for line in (text .. '\n'):gmatch('([^\n]*)\n') do
      local w, kk = 0, 1
      while kk <= #line do
        local bb = string.byte(line, kk)
        local len = 1
        if bb >= 0xF0 then len = 4 elseif bb >= 0xE0 then len = 3 elseif bb >= 0xC0 then len = 2 end
        w = w + glyphWidth(string.sub(line, kk, kk + len - 1), font)
        kk = kk + len
      end
      total = total + w
    end
    local wrapped = math.max(lines, math.ceil(total / math.max(1, maxW)))
    needH = wrapped * (font * 1.45 + 4)
  end
  return needH, best
end
M.wrapText = function(text, font, maxW)
  font = font or 16
  text = tostring(text or '')
  local limit = math.max(1, (maxW or 200) - 4)
  local lines, cur, w = {}, {}, 0
  local i, n = 1, #text
  while i <= n do
    local b = string.byte(text, i)
    local len = 1
    if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
    local ch = string.sub(text, i, i + len - 1)
    i = i + len
    if ch == '\n' then
      lines[#lines + 1] = table.concat(cur)
      cur, w = {}, 0
    else
      local cw = glyphWidth(ch, font)
      if #cur > 0 and w + cw > limit then
        lines[#lines + 1] = table.concat(cur)
        cur, w = {}, 0
      end
      cur[#cur + 1] = ch
      w = w + cw
    end
  end
  lines[#lines + 1] = table.concat(cur)
  return table.concat(lines, '\n')
end
M.shortName = function(name, maxChars)
  name = tostring(name or '')
  if name == '' then return '' end
  maxChars = maxChars or 4
  local chars = {}
  local i, n = 1, #name
  while i <= n do
    local b = string.byte(name, i)
    local len = 1
    if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
    chars[#chars + 1] = string.sub(name, i, i + len - 1)
    i = i + len
  end
  if #chars <= maxChars then return name end
  return table.concat(chars, '', 1, maxChars) .. '…'
end

-- 真实昵称显示（2026-12-14 真实图 social-mobile-16-9 反馈修复）：
-- room.buildMatch 在无真实昵称时把 names[pid] 填成占位 'P<号>'（core_room.M.PLACEHOLDER_NAME），
-- 卡面/消息本身已有 'P<号>' 前缀 ⇒ 直接拼会出现 '▲P3 P3' / 'P2 P2：稳住'。
-- displayName：去首尾空白；空串或等于占位 'P<号>' 时返回 ''（调用方只画 P 号）；有真实昵称则原样返回。
M.displayName = function(names, pid)
  if type(names) ~= 'table' then return '' end
  local n = names[pid]
  if n == nil then n = names[tostring(pid)] end
  if type(n) ~= 'string' then return '' end
  n = n:match('^%s*(.-)%s*$') or ''
  if n == '' then return '' end
  local pidn = tonumber(pid)
  if pidn and n == ('P' .. tostring(math.floor(pidn))) then return '' end
  return n
end

-- 组标签：arena 给 tag（P12/P3/AI）；缺省按玩家号拼
M.tagOf = function(g)
  if g.tag and g.tag ~= '' then return tostring(g.tag) end
  local ps = g.players or {}
  if #ps == 0 then return 'AI' end
  local parts = {}
  for i = 1, #ps do parts[#parts + 1] = tostring(ps[i]) end
  return 'P' .. table.concat(parts)
end

-- ===== 实例 =====
M.new = function(spec)
  spec = spec or {}
  local cfg = spec.config or {}
  local L = spec.layers
  local K = spec.kit
  local COPY = spec.copy or (cfg.COPY) or {}

  local function layerOf(name)
    if L and L.order then return L.order(name) end
    return 50
  end
  local S = {}
  S.order = layerOf

  local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
  local TH = cfg.THEME or {}
  local KIT = (cfg.NUM and cfg.NUM.UI_KIT) or {}
  local KITC = (cfg.NUM and cfg.NUM.UI_COL) or {}
  local COL = {
    card = TH.card or C(255, 255, 255, 255),
    ink = TH.textMain or C(255, 62, 74, 99),
    sub = TH.textSub or C(255, 74, 84, 100),
    dim = TH.textDim or C(255, 86, 95, 108),
    white = C(255, 255, 255, 255),
    green = cfg.COL_GREEN or C(255, 90, 220, 110),
    red = cfg.COL_RED or C(255, 240, 80, 90),
    blue = cfg.COL_BLUE or C(255, 70, 130, 240),
    cyan = cfg.COL_CYAN or C(255, 60, 220, 240),
    yellow = cfg.COL_YELLOW or C(255, 245, 210, 60),
    purple = cfg.COL_PURPLE or C(255, 170, 80, 240),
    orange = cfg.COL_ORANGE or C(255, 245, 160, 60),
    gold = TH.gold or C(255, 232, 200, 138),
    gray = cfg.COL_GRAY or C(255, 146, 158, 178),
    pair = { cfg.COL_CYAN, cfg.COL_ORANGE, cfg.COL_PURPLE, cfg.COL_GREEN },
  }
  COL.empty = cfg.COL_EMPTY or C(255, 252, 253, 255)
  S.COLOR = COL
  local KITV = {
    bg = KITC.btnBg or C(255, 250, 243, 253),
    text = KITC.btnText or COL.ink,
    minW = tonumber(KIT.MIN_W) or 96,
    minH = tonumber(KIT.MIN_H) or 56,
    pressDy = tonumber(KIT.PRESS_DY) or 4,
  }
  S.KIT = KITV

  -- ===== v691：注入的单人视图模块（真正复用单人棋盘 / 预览 / 技能区 / 特效 / HUD）=====
  -- 契约：{ board=view_board, preview=view_preview, skill=view_skill, fx=view_fx, hud=view_hud }
  -- board 必需（盘面几何/格子/网格/外框/ghost 全由它出）；其余缺省时优雅降级：
  --   preview 缺 → 不出预览；skill 缺 → 保留旧「技能 Z」药丸；fx 缺 → 只应用 o.boardShake；
  --   hud 缺 → 用同一全角空格格式本地拼 HUD 文案。
  local BOARD_MOD, PREVIEW_MOD, SKILL_MOD, FX_MOD, HUD_MOD =
    spec.board, spec.preview, spec.skill, spec.fx, spec.hud
  local VB, PV, SKV, FXV, HUDI
  if BOARD_MOD and BOARD_MOD.new then VB = BOARD_MOD.new { config = cfg } end
  if PREVIEW_MOD and PREVIEW_MOD.new then
    local ok, inst = pcall(PREVIEW_MOD.new, { config = cfg, layers = L })
    if ok then PV = inst end
  end
  if SKILL_MOD and SKILL_MOD.new and K and L then
    local ok, inst = pcall(SKILL_MOD.new, { config = cfg, layers = L, kit = K, copy = COPY })
    if ok then SKV = inst end
  end
  if FX_MOD and FX_MOD.new and L then
    local ok, inst = pcall(FX_MOD.new, { config = cfg, layers = L,
      skillColor = (SKILL_MOD and SKILL_MOD.COLOR and SKILL_MOD.COLOR.green) or nil })
    if ok then FXV = inst end
  end
  if HUD_MOD and HUD_MOD.new then
    local ok, inst = pcall(HUD_MOD.new, { config = cfg })
    if ok then HUDI = inst end
  end
  S.MODULES = { board = VB ~= nil, preview = PV ~= nil, skill = SKV ~= nil,
    fx = FXV ~= nil, hud = HUDI ~= nil }
  S.VB, S.PV, S.SKV, S.FXV, S.HUDI = VB, PV, SKV, FXV, HUDI

  -- 社交视图模块（注入后 S.nodes 自动合流；也可后设 S.setSocial）
  local SOCIAL = spec.social
  local SVIEW = nil
  S.setSocial = function(mod)
    SOCIAL = mod
    SVIEW = nil
  end

  S.copy = function(path)
    local v = M.resolve(COPY, path)
    if v == nil then v = M.resolve(M.TEXT, path) end
    return v
  end
  S.hasCopy = function(path) return M.resolve(COPY, path) ~= nil end
  S.pairColor = function(i)
    local t = COL.pair
    if not t or #t == 0 then return COL.gray end
    i = math.floor(tonumber(i) or 1)
    if i < 1 then i = 1 end
    return t[(i - 1) % #t + 1] or COL.gray
  end
  S.teamColor = function(team)
    return (tonumber(team) == 1) and COL.red or COL.blue
  end
  S.fontOf = function(design, k, device)
    local minF = M.FONT_MIN[device or 'pc'] or M.FONT_MIN.pc
    local r = math.floor((tonumber(design) or 16) * (k or 1) + 0.5)
    if r < minF then r = minF end
    return r
  end
  S.btnColor = function(st, accent)
    accent = accent or COL.gold
    -- 实战仍沿用奶白/叶色体系，但把按键从近白抬成可辨认的果皮色；按下更深以承接 Q 弹。
    if st == M.STATE.PRESS then return M.mix(KITV.bg, accent, 0.70) end
    if st == M.STATE.HOVER then return M.mix(KITV.bg, accent, 0.52) end
    if st == M.STATE.FOCUS then return M.mix(KITV.bg, accent, 0.44) end
    return M.mix(KITV.bg, accent, 0.34)
  end

  -- 颜色归一：arena cells 是 ARGB（0=空）；兼容 1..7 索引与 I/O/T/S/Z/J/L 字母
  S.colorOf = function(v)
    if v == nil or v == 0 or v == false then return nil end
    if type(v) == 'number' then
      if v >= 0x1000000 or v < 0 then return v end
      local pal = { COL.cyan, COL.yellow, COL.purple, COL.green, COL.red, COL.blue, COL.orange }
      local i = math.floor(v)
      if i >= 1 and i <= #pal then return pal[i] end
      return nil
    end
    if type(v) == 'string' then
      local map = { I = COL.cyan, O = COL.yellow, T = COL.purple, S = COL.green,
        Z = COL.red, J = COL.blue, L = COL.orange }
      return map[v]
    end
    return nil
  end

  -- ===== 由 match 推导分组/盘列数（snap 缺字段时的兜底；与 arena v14 规则同式）=====
  local function deriveFromMatch(match)
    local players = (match and match.players) or {}
    local mode = (tonumber(match and match.mode) == 1) and 1 or 0
    local groups = {}
    local function addTeam(team, list, board, colIdxStart)
      local i = 1
      local ci = colIdxStart or 1
      while i <= #list do
        local ps = {}
        if i + 1 <= #list then ps = { list[i], list[i + 1] } else ps = { list[i] } end
        local role = (#ps == 2) and 'double' or 'single'
        groups[#groups + 1] = {
          id = #groups + 1, tag = 'P' .. table.concat(ps), team = team, board = board,
          colorIdx = ci, role = role, players = ps,
          actionPlayer = ps[1], rotationPlayer = ps[#ps],
          isAI = false, state = 'active', active = true, offline = false, fullControl = (role == 'single'),
          charge = 0, chargeMax = 40, cd = 0, skillLeft = 0, skillDuration = 10,
          score = 0, lines = 0, level = 1, combo = 0, b2b = 0,
        }
        ci = ci + 1
        i = i + 2
      end
      return ci - (colIdxStart or 1)
    end
    local g1, g2 = 0, 0
    if mode == 0 then
      g1 = addTeam(1, players, 1, 1)
      groups[#groups + 1] = {
        id = #groups + 1, tag = 'AI', team = 2, board = 2, colorIdx = 1, role = 'single',
        players = {}, isAI = true, state = 'active', active = true, offline = false,
        fullControl = true, charge = 0, chargeMax = 40, cd = 0, skillLeft = 0,
        score = 0, lines = 0, level = 1,
      }
      g2 = 1
    else
      local half = math.floor(#players / 2)
      local t1, t2 = {}, {}
      for i = 1, #players do
        if i <= half then t1[#t1 + 1] = players[i] else t2[#t2 + 1] = players[i] end
      end
      g1 = addTeam(1, t1, 1, 1)
      g2 = addTeam(2, t2, 2, 1)
    end
    local cols1, cols2
    if mode == 0 then
      cols1 = 10 + 2 * math.max(0, g1 - 1)
      cols2 = 10
    else
      cols1 = 10 + 2 * math.max(0, g1 - 1)
      cols2 = 10 + 2 * math.max(0, g2 - 1)
    end
    return groups, cols1, cols2
  end

  local function normCells(raw, cols, rows)
    local out = {}
    for r = 1, rows do
      out[r] = {}
      for c = 1, cols do out[r][c] = 0 end
    end
    if type(raw) ~= 'table' then return out end
    if type(raw[1]) == 'table' then
      for r = 1, math.min(rows, #raw) do
        local src = raw[r]
        if type(src) == 'table' then
          for c = 1, math.min(cols, #src) do
            local v = S.colorOf(src[c])
            out[r][c] = v or 0
          end
        end
      end
    else
      for i = 1, math.min(#raw, cols * rows) do
        local r = (i - 1) // cols + 1
        local c = (i - 1) % cols + 1
        local v = S.colorOf(raw[i])
        out[r][c] = v or 0
      end
    end
    return out
  end

  -- ===== 模型归一：match + arena snapshot → 视图模型 =====

  S.model = function(match, snap, o)
    o = o or {}
    snap = snap or {}
    local mm = snap.match or {}
    match = match or mm
    local function mfield(k) if match[k] ~= nil then return match[k] end return snap[k] end
    local mode = (tonumber(mfield('mode')) == 1) and 1 or 0
    local players = mfield('players') or {}
    local rawNames = {}
    if type(snap.names) == 'table' then for kk, vv in pairs(snap.names) do rawNames[kk] = vv end end
    if type(match.names) == 'table' then for kk, vv in pairs(match.names) do if vv ~= nil then rawNames[kk] = vv end end end
    -- 去掉占位名 'P<号>'（无真实昵称）与空白，统一成「只在有真实昵称时才有值」；见 M.displayName
    local names = {}
    for kk, vv in pairs(rawNames) do
      local clean = M.displayName(rawNames, kk)
      if clean ~= '' then names[kk] = clean end
    end
    local stage = tostring(mfield('stage') or 'RUN')
    local round = math.floor(tonumber(mfield('round')) or 1)
    local id = math.floor(tonumber(mfield('id') or mfield('matchId') or snap.matchId or 1))
    local host = mfield('host')
    local selfNo = o.selfId or o.selfNo or o.me or snap.me
    selfNo = tonumber(selfNo)
    if selfNo then selfNo = math.floor(selfNo) end
    local inPlayers = false
    if selfNo then
      for i = 1, #players do
        if tonumber(players[i]) == selfNo then inPlayers = true break end
      end
    end
    local spectator
    if o.spectator ~= nil then spectator = (o.spectator == true)
    elseif selfNo ~= nil then spectator = not inPlayers
    else spectator = false end

    -- groups
    local rawGroups = snap.groups
    local derivedGroups, dCols1, dCols2 = deriveFromMatch(match)
    local groups = {}
    local useDerived = (type(rawGroups) ~= 'table') or (#rawGroups == 0)
    if useDerived then
      for i = 1, #derivedGroups do groups[i] = derivedGroups[i] end
    else
      local teamCount = {}
      for i = 1, #rawGroups do
        local rg = rawGroups[i] or {}
        local g = {}
        for kk, vv in pairs(rg) do g[kk] = vv end
        g.id = math.floor(tonumber(g.id) or i)
        g.team = (tonumber(g.team) == 2) and 2 or 1
        g.board = math.floor(tonumber(g.board) or ((g.team == 2) and 2 or 1))
        if g.board ~= 1 and g.board ~= 2 then g.board = (g.team == 2) and 2 or 1 end
        g.players = g.players or {}
        g.isAI = g.isAI == true
        g.role = (tonumber(#g.players) <= 1 or g.role == 'single') and 'single' or 'double'
        if g.isAI then g.role = 'single' end
        g.colorIdx = math.floor(tonumber(g.colorIdx) or 1)
        if g.actionPlayer == nil then g.actionPlayer = g.players[1] end
        if g.rotationPlayer == nil then g.rotationPlayer = g.players[#g.players] end
        g.tag = g.tag or M.tagOf(g)
        g.state = g.state or ((g.offline or g.offline == true) and 'offline' or (g.active == false and 'wait' or 'active'))
        g.offline = (g.offline == true) or (g.state == 'offline')
        g.fullControl = (g.fullControl == true) or (g.role == 'single') or g.isAI
        g.takeover = g.takeover == true
        g.waitingSpawn = g.waitingSpawn == true
        g.topout = g.topout == true
        g.charge = tonumber(g.charge) or 0
        g.chargeMax = tonumber(g.chargeMax) or 40
        g.cd = tonumber(g.cd) or 0
        g.skillLeft = tonumber(g.skillLeft) or 0
        g.skillDuration = tonumber(g.skillDuration) or 10
        g.score = tonumber(g.score) or 0
        g.lines = tonumber(g.lines) or 0
        g.level = tonumber(g.level) or 1
        -- skillState 推导（arena 若已给则用）
        if not g.skillState then
          if g.offline then g.skillState = 'offline'
          elseif g.skillLeft > 0 then g.skillState = 'take'
          elseif g.cd > 0 then g.skillState = 'cd'
          elseif g.charge >= g.chargeMax then g.skillState = 'ready'
          else g.skillState = 'charging' end
        end
        -- tag 若 arena 未给且是双人组：按玩家号拼
        if g.tag == nil or g.tag == '' then g.tag = M.tagOf(g) end
        groups[#groups + 1] = g
        teamCount[g.team] = (teamCount[g.team] or 0) + 1
      end
      table.sort(groups, function(a, b) return a.id < b.id end)
    end

    -- boards
    local rawBoards = snap.boards or {}
    local boards = {}
    for b = 1, 2 do
      local rb = rawBoards[b] or {}
      local kind = rb.kind or ((mode == 0 and b == 2) and 'ai' or ((mode == 0) and 'players' or 'team'))
      local team = tonumber(rb.team) or ((mode == 0 and b == 2) and 2 or b)
      local cols = math.floor(tonumber(rb.cols) or 0)
      if cols <= 0 then
        if mode == 0 then cols = (b == 1) and dCols1 or 10
        else cols = math.floor(tonumber(rb.cols) or ((b == 1) and dCols1 or dCols2)) end
      end
      if cols < 10 or cols > 16 then cols = 10 end
      local rows = math.floor(tonumber(rb.rows) or 20)
      if rows ~= 20 then rows = 20 end
      local cells = normCells(rb.cells, cols, rows)
      local gids = rb.groupIds or {}
      local gcols = {}
      for _, g in ipairs(groups) do if g.board == b then gcols[#gcols + 1] = g.id end end
      boards[b] = { index = b, team = team, kind = kind, cols = cols, rows = rows,
        cells = cells, over = rb.over == true, groupIds = (#gids > 0) and gids or gcols,
        garbage = tonumber(rb.garbage) or 0 }
    end

    -- teams
    local teams = {}
    for t = 1, 2 do
      local rt = (snap.teams and snap.teams[t]) or {}
      local score, lines, online, gids, board = rt.score, rt.lines, rt.online, rt.groupIds, rt.board
      if score == nil or lines == nil then
        local sc, ln, on = 0, 0, false
        local gi = {}
        for _, g in ipairs(groups) do
          if g.team == t and not g.isAI then
            sc = sc + (g.score or 0)
            ln = ln + (g.lines or 0)
            if g.state ~= 'offline' and not g.offline then on = true end
            gi[#gi + 1] = g.id
          end
        end
        if score == nil then score = sc end
        if lines == nil then lines = ln end
        if online == nil then online = on end
        if not gids then gids = gi end
      end
      teams[t] = { team = t, score = tonumber(score) or 0, lines = tonumber(lines) or 0,
        online = online ~= false, board = tonumber(board) or t, groupIds = gids or {} }
    end

    -- clock / result
    local rawClock = snap.clock or {}
    local left = tonumber(rawClock.left)
    if left == nil then left = tonumber(mfield('left')) or 0 end
    local limit = tonumber(rawClock.limit) or 180
    local clock = { left = left, limit = limit, running = rawClock.running, pending = rawClock.pending }
    local result = snap.result
    if result == nil and stage == 'SETTLE' then result = { at = 0 } end
    -- RUN 回厅投票（room 51 BACK_VOTE）：match.back / snap.back {count,need,mine,passed,remaining,list,names}
    local rawBack = nil
    if type(match) == 'table' and match.back ~= nil then rawBack = match.back
    elseif type(snap) == 'table' and snap.back ~= nil then rawBack = snap.back end
    local backNeed = math.floor(#players / 2) + 1
    local back
    if type(rawBack) == 'table' then
      local cnt = math.floor(tonumber(rawBack.count) or 0)
      local need = math.floor(tonumber(rawBack.need) or 0)
      if need <= 0 then need = backNeed end
      back = { active = cnt > 0, count = cnt, need = need,
        mine = (rawBack.mine == true or tonumber(rawBack.mine) == 1),
        passed = rawBack.passed == true,
        remaining = tonumber(rawBack.remaining) or math.max(0, need - cnt) }
    elseif type(rawBack) == 'number' then
      local cnt = math.floor(tonumber(rawBack) or 0)
      back = { active = cnt > 0, count = cnt, need = backNeed, mine = false,
        passed = cnt >= backNeed, remaining = math.max(0, backNeed - cnt) }
    else
      back = { active = false, count = 0, need = backNeed, mine = false, passed = false, remaining = backNeed }
    end

    -- 本机身份/权限
    local myGroup = nil
    if selfNo then
      for _, g in ipairs(groups) do
        for _, p in ipairs(g.players or {}) do
          if tonumber(p) == selfNo then myGroup = g break end
        end
        if myGroup then break end
      end
    end
    local myRole = nil
    if myGroup then
      if myGroup.role == 'single' or myGroup.isAI then myRole = 'single'
      elseif myGroup.actionPlayer == selfNo and myGroup.rotationPlayer == selfNo then myRole = 'single'
      elseif myGroup.actionPlayer == selfNo then myRole = 'actor'
      elseif myGroup.rotationPlayer == selfNo then myRole = 'rotator'
      else myRole = 'single' end
    end
    local over = result ~= nil
    local padActions = {}
    if (not spectator) and stage ~= M.STAGE.SETTLE and not over then
      if myGroup and not myGroup.isAI then
        if myGroup.fullControl or myGroup.takeover or myRole == 'single' then
          for i = 1, #M.PAD_ALL do padActions[i] = M.PAD_ALL[i] end
        elseif myRole == 'actor' then
          padActions = { 'left', 'right', 'soft', 'hard' }
        elseif myRole == 'rotator' then
          padActions = { 'rot', 'hold', 'skill' }
        else
          for i = 1, #M.PAD_ALL do padActions[i] = M.PAD_ALL[i] end
        end
      else
        for i = 1, #M.PAD_ALL do padActions[i] = M.PAD_ALL[i] end
      end
    end
    local partner
    if stage == 'RUN' and not over and not spectator and myGroup and not myGroup.isAI
      and myGroup.role == 'double' and not myGroup.takeover and not myGroup.fullControl
      and not myGroup.offline and not myGroup.topout and myGroup.active ~= false then
      if myRole == 'actor' then partner = myGroup.rotationPlayer
      elseif myRole == 'rotator' then partner = myGroup.actionPlayer end
    end
    local myBoard = myGroup and myGroup.board or 1
    if myBoard ~= 1 and myBoard ~= 2 then myBoard = 1 end
    local canMark = (not spectator) and stage ~= M.STAGE.SETTLE and (not over) and (myGroup == nil or not myGroup.isAI)

    -- 社交状态（来自 scr_social；视图只读并 enrich 颜色/名字/文案）
    local social = o.social or {}
    local now = tonumber(o.now or social.now) or 0
    local LIMIT = (SOCIAL and SOCIAL.LIMIT) or { markLife = 3.5, emoteLife = 4.0, maxMarkers = 4, maxToasts = 5 }
    local function groupOf(pid)
      local pn = tonumber(pid)
      if not pn then return nil end
      for _, g in ipairs(groups) do
        for _, p in ipairs(g.players or {}) do
          if tonumber(p) == pn then return g end
        end
      end
      return nil
    end
    local function nameOf(pid)
      local n = names[pid]
      if n == nil then n = names[tostring(pid)] end
      return n and tostring(n) or ''
    end
    local follow = o.follow or social.follow
    if follow ~= nil then follow = tonumber(follow) end
    if not spectator then follow = nil end
    if follow ~= nil then
      local exists = false
      for _, g in ipairs(groups) do if g.id == follow and not g.isAI then exists = true break end end
      if not exists then follow = nil end
    end

    -- markers：过期/去重（每人 1 个，新替旧）/最多 maxMarkers/解析落点行与颜色
    local rawMarkers = social.markers or o.markers or {}
    local byFrom, order = {}, {}
    for i = 1, #rawMarkers do
      local rm = rawMarkers[i]
      local at = tonumber(rm.at or rm.atMs) or now
      if now - at < LIMIT.markLife then
        local key = tostring(rm.from or ('#' .. i))
        if not byFrom[key] then order[#order + 1] = key end
        byFrom[key] = { rm = rm, at = at, seq = i }
      end
    end
    local markerList = {}
    for i = 1, #order do
      local ent = byFrom[order[i]]
      local rm = ent.rm
      local board = math.floor(tonumber(rm.board) or 0)
      local bd = (board == 1 or board == 2) and boards[board] or nil
      if bd then
        local col = math.floor(tonumber(rm.col) or 1)
        if col < 1 then col = 1 elseif col > bd.cols then col = bd.cols end
        local row = math.floor(tonumber(rm.row) or 0)
        if row < 1 or row > bd.rows then
          row = (SOCIAL and SOCIAL.landingRow) and SOCIAL.landingRow(bd.cells, bd.cols, bd.rows, col) or bd.rows
        end
        local from = tonumber(rm.from)
        local g = groupOf(from)
        local color = S.colorOf(rm.color)
        if not color then
          local ci = tonumber(rm.colorIdx) or (g and g.colorIdx) or 1
          color = S.pairColor(ci)
        end
        markerList[#markerList + 1] = { from = from, name = nameOf(from), board = board,
          col = col, row = row, group = tonumber(rm.group) or (g and g.id),
          colorIdx = tonumber(rm.colorIdx) or (g and g.colorIdx), color = color,
          at = ent.at, seq = ent.seq, autoRow = (tonumber(rm.row) or 0) < 1 }
      end
    end
    table.sort(markerList, function(a, b)
      if a.at ~= b.at then return a.at < b.at end
      return a.seq < b.seq
    end)
    while #markerList > LIMIT.maxMarkers do table.remove(markerList, 1) end
    if spectator then markerList = {} end -- 观战者不看战术标记（v14 §3 禁止查看私密战术）

    -- toasts：过期/最多 maxToasts/补文案与颜色
    local rawToasts = social.toasts or o.toasts or {}
    local toastList = {}
    for i = 1, #rawToasts do
      local rt = rawToasts[i]
      local at = tonumber(rt.at or rt.atMs) or now
      if now - at < LIMIT.emoteLife then
        local msgId = rt.msgId or rt.id or rt.code
        local msgText = rt.text
        if not msgText and SOCIAL and SOCIAL.msgOf then
          msgText = SOCIAL.msgOf(msgId, COPY)
        end
        if not msgText then
          local fallback = { steady = '稳住', cheer = '加油', nice = '漂亮', thanks = '谢谢救场', comfort = '没关系', great = '太棒了' }
          msgText = fallback[tostring(msgId)] or tostring(msgId or '')
        end
        local from = tonumber(rt.from)
        local nm = M.shortName(nameOf(from), 4)
        local fmt = S.copy(M.COPY_KEY.teamScoreFmt) -- placeholder not used
        local text
        if nm ~= '' and nm ~= 'P' .. tostring(from) then
          text = string.format('P%d %s：%s', from or 0, nm, msgText)
        else
          text = string.format('P%d：%s', from or 0, msgText)
        end
        local g = groupOf(from)
        local color = S.colorOf(rt.color)
        if not color then
          if g then color = S.pairColor(g.colorIdx) else color = COL.gold end
        end
        toastList[#toastList + 1] = { from = from, name = nm, msgId = msgId, kind = rt.kind,
          text = text, color = color, at = at, seq = i }
      end
    end
    table.sort(toastList, function(a, b)
      if a.at ~= b.at then return a.at < b.at end
      return a.seq < b.seq
    end)
    local maxToasts = LIMIT.maxToasts or 5
    while #toastList > maxToasts do table.remove(toastList, 1) end

    -- 申请下一局：视图信任控制器状态；无控制器状态时回落快照掩码
    local serverNext = nil
    local mask = tonumber(snap.nextRoundMask)
    if mask and selfNo and selfNo >= 1 then
      local bitv = math.floor(mask / (2 ^ (selfNo - 1))) % 2
      serverNext = (bitv == 1)
    end
    if serverNext == nil and type(snap.nextRound) == 'table' and selfNo then
      serverNext = snap.nextRound[selfNo] == true or snap.nextRound[tostring(selfNo)] == true
    end
    local nextApplied, nextPending
    if social.nextApplied ~= nil then nextApplied = social.nextApplied == true
    elseif serverNext ~= nil then nextApplied = serverNext
    else nextApplied = false end
    nextPending = (social.nextPending == true)

    local aimCol = math.floor(tonumber(social.aimCol) or 0)
    local aimCols = boards[myBoard].cols
    if aimCol < 1 or aimCol > aimCols then aimCol = math.floor((aimCols + 1) / 2) end

    -- v691：预览/暂存/技能区/HUD 跟谁走——
    --   参与者 = 自己的组；观战者 = 关注组（follow）→ 无关注时首个非 AI 组 → 第一组。
    --   这样观战不用先点卡片也能看到一份完整的单人式 HUD，点卡片/←→ 只切换焦点组。
    local focusGroup, focusSource
    if not spectator then focusGroup, focusSource = myGroup, 'self' end
    if not focusGroup and follow ~= nil then
      for _, g in ipairs(groups) do
        if g.id == follow and not g.isAI then focusGroup, focusSource = g, 'follow' break end
      end
    end
    if not focusGroup then
      for _, g in ipairs(groups) do
        if not g.isAI then focusGroup, focusSource = g, 'auto' break end
      end
    end
    if not focusGroup and groups[1] then focusGroup, focusSource = groups[1], 'auto' end
    local focusBoard = focusGroup and focusGroup.board or myBoard
    if focusBoard ~= 1 and focusBoard ~= 2 then focusBoard = 1 end
    local focusFilled = 0
    do
      local bd = boards[focusBoard]
      if bd then
        for r = 1, bd.rows do
          local row = bd.cells[r]
          if row then for c = 1, bd.cols do if row[c] and row[c] ~= 0 then focusFilled = focusFilled + 1 end end end
        end
      end
    end

    local m = {
      id = id, round = round, mode = mode, stage = stage, host = host,
      players = players, names = names, selfNo = selfNo, spectator = spectator,
      boards = boards, groups = groups, teams = teams, clock = clock, result = result, over = over, back = back,
      left = clock.left, follow = follow, myGroupId = myGroup and myGroup.id or nil,
      myGroup = myGroup, myRole = myRole, myBoard = myBoard, canMark = canMark, partner = partner,
      padActions = padActions, markers = markerList, toasts = toastList,
      focusGroup = focusGroup, focusGroupId = focusGroup and focusGroup.id or nil,
      focusSource = focusSource, focusBoard = focusBoard, focusFilled = focusFilled,
      effects = o.effects or mfield('effects'), boardShake = o.boardShake or mfield('boardShake'),
      social = { emoteReady = social.emoteReady ~= false, markReady = social.markReady ~= false,
        markMode = social.markMode == true, aimCol = aimCol,
        nextApplied = nextApplied, nextPending = nextPending },
    }
    return m
  end

  -- ===== 版面（真实 px：中心原点、y 向上）=====
  S.layout = function(m, o)
    o = o or {}
    local canvas = o.canvas or {}
    local W = tonumber(o.W or canvas.W or canvas[1]) or 1600
    local H = tonumber(o.H or canvas.H or canvas[2]) or 900
    local k = math.min(W / M.BASE.W, H / M.BASE.H)
    if k < M.BASE.KMIN then k = M.BASE.KMIN elseif k > M.BASE.KMAX then k = M.BASE.KMAX end
    local device = (o.device == 'mobile') and 'mobile' or 'pc'
    local b1, b2 = m.boards[1], m.boards[2]
    local rows = math.max(b1.rows, b2.rows)
    -- v6.92 手机：盘缩到设计 0.75（长边 180→135 设计单位），把左下/右下让给单机同款
    -- 双拇指键簇；下方居中留给 6 颗快捷消息与一行提示。PC 几何完全不动。
    local mobile = (device == 'mobile')
    local ms = mobile and 0.75 or 1
    local pitch = M.PITCH * ms * k
    local cell = M.CELL * ms * k
    local w1, w2 = b1.cols * pitch, b2.cols * pitch
    local gap = M.GAP * ms * k
    local total = w1 + gap + w2
    local cx1 = -total / 2 + w1 / 2
    local cx2 = total / 2 - w2 / 2
    local cy = (mobile and 42 or M.BOARD_CY) * k
    local halfH = rows * pitch / 2
    local top, bottom = cy + halfH, cy - halfH
    local halfTotalD = total / 2 / k
    local marginD = M.BASE.W / 2 - halfTotalD
    local panelWD = math.min(M.CARD.wMax, marginD - 24)
    if panelWD < 96 then panelWD = math.max(80, marginD - 12) end
    local panelXD = halfTotalD + 12 + panelWD / 2
    local lay = {
      W = W, H = H, k = k, device = device, pitch = pitch, cell = cell,
      mobile = mobile,
      rows = rows, cy = cy, top = top, bottom = bottom,
      panelW = panelWD * k, panelX = panelXD * k,
      panelWD = panelWD, panelXD = panelXD,
      boardRects = {},
    }
    local function makeRect(b, cx)
      local bd = m.boards[b]
      return { board = b, cx = cx, cy = cy, cols = bd.cols, rows = bd.rows,
        pitch = pitch, cell = cell,
        left = cx - bd.cols * pitch / 2, right = cx + bd.cols * pitch / 2,
        top = top, bottom = bottom, width = bd.cols * pitch, height = rows * pitch,
        cells = bd.cells }
    end
    lay.boardRects[1] = makeRect(1, cx1)
    lay.boardRects[2] = makeRect(2, cx2)
    lay.cardTop = (mobile and 232 or M.CARD.top) * k
    lay.cardStep = M.CARD.step * k
    lay.cardH = M.CARD.h * k
    -- 观战「申请下一局」：右栏卡片正下方（h=56 设计单位），不与卡片热区/预览标签相压
    lay.nextRect = { x = panelXD * k, y = -48 * k, w = panelWD * k, h = M.NEXT.h * k }
    local pvScale = mobile and 0.65 or M.SIDE.previewScale
    lay.side = {
      previewScale = pvScale,
      nextY = M.SIDE.nextY * k, nextLabelY = M.SIDE.nextLabelY * k,
      nextSpecY = M.SIDE.nextSpecY * k, nextSpecLabelY = M.SIDE.nextSpecLabelY * k,
      nextStepX = M.SIDE.nextStepX * k, nextX = panelXD * k + M.SIDE.nextLabelXOff * k,
      holdCy = M.SIDE.holdCy * k,
      skillRowX = M.SIDE.skillRowX * k, skillBtnX = M.SIDE.skillBtnX * k,
      skillRowY = M.SIDE.skillRowY * k, skillBtnY = M.SIDE.skillBtnY * k,
      hudX = M.SIDE.hudX * k, hudW = M.SIDE.hudW * k,
    }
    if mobile then
      -- 左栏：暂存贴左（label 仍在同一 x 轴，稍后平移节点）；右栏：下一块缩到 0.65 后
      -- 落在卡片下方、技能键上方。坐标全为真实 px，不改变 view_preview/view_skill 本体。
      lay.side.nextY = 38 * k
      lay.side.nextLabelY = (38 + (255 - 150) * pvScale) * k
      lay.side.nextSpecY = 38 * k
      lay.side.nextSpecLabelY = (38 + (255 - 150) * pvScale) * k
      lay.side.nextStepX = 48 * k
      lay.side.nextX = lay.panelX
      lay.side.holdCy = -110 * k
      lay.side.skillBtnX = 552 * k
      lay.side.skillBtnY = -254 * k
      lay.side.skillRowX = 520 * k
      lay.side.skillRowY = -232 * k
    end
    return lay
  end

  S.boardRects = function(m, o) return S.layout(m, o).boardRects end

  -- hitId 反解（字符串 action；控制器与测试共用）
  S.actionOf = function(id)
    local s = tostring(id or '')
    if s == M.HIT.LEAVE then return { type = 'leave', kind = 'leave' } end
    if s == M.HIT.EXIT then return { type = 'leave', kind = 'exitSpectate' } end
    if s == M.HIT.MARK then return { type = 'mark', mode = true } end
    local c = s:match('^arena%.mark%.c(%d+)$')
    if c then return { type = 'markCol', col = math.floor(tonumber(c)) } end
    local g = s:match('^arena%.follow%.g(%d+)$')
    if g then return { type = 'follow', group = math.floor(tonumber(g)) } end
    local e = s:match('^arena%.emote%.(.+)$')
    if e then return { type = 'emote', msgId = e } end
    if s == 'arena.nextRound' then return { type = 'nextRound' } end
    local ping = s:match('^arena%.ping%.([%w]+)$')
    if ping and M.PAD_ACTION[ping] then
      return { type = 'ping', action = M.PAD_ACTION[ping].action or ping }
    end
    local a = s:match('^arena%.([%w]+)$')
    if a and M.PAD_ACTION[a] then
      local d = M.PAD_ACTION[a]
      return { type = 'input', action = d.action or a, release = d.release, hold = d.hold == true }
    end
    return nil
  end
  M.parseId = S.actionOf

  -- ===== 节点工厂（真实 px）=====
  local function shape(key, x, y, w, h, color, s, layer, role, layout, container)
    local n = { key = key, name = key, layer = layer or M.LAYER.hud, tpl = 'cell',
      pos = { x, y }, size = { w, h }, color = color, role = role, layout = layout }
    if s then n.image = { s = s } end
    if container then n.container = true end
    return n
  end
  local function label(key, x, y, w, str, font, color, layer, role, layout)
    local node
    if K and K.text then
      node = K.text { key = key, x = x, y = y, w = w, text = str, font = font,
        color = color, layer = layer or M.LAYER.hud, align = 'Middle' }
      node.role = role
      node.layout = layout
    else
      local lines = select(2, tostring(str or ''):gsub('\n', '')) + 1
      local h = math.ceil(font * 1.45 + 6) * lines
      node = { key = key, name = key, layer = layer or M.LAYER.hud, tpl = 'stext',
        pos = { x, y }, size = { w, h }, text = str, font = font, fcolor = color,
        bg = 0, align = 'Middle', valign = 'Middle', role = role, layout = layout }
    end
    return node
  end
  local function pill(key, x, y, w, h, color, layer, role, layout)
    local d = math.min(w, h)
    local body = math.max(2, w - d)
    local out = { shape(key .. 'B', x, y, body, h, color, 'rect', layer, role, layout) }
    out[#out + 1] = shape(key .. 'L', x - body / 2, y, d, d, color, 'circle', layer, role, layout)
    out[#out + 1] = shape(key .. 'R', x + body / 2, y, d, d, color, 'circle', layer, role, layout)
    return out
  end
  S.shape, S.label, S.pill = shape, label, pill

  local function push(list, nodes)
    for i = 1, #nodes do list[#list + 1] = nodes[i] end
  end

  -- ===== 主入口：model + opts → nodes, hits =====
  S.nodes = function(m, o)
    o = o or {}
    local lay = o._layout or S.layout(m, o)
    local k, W, H, device = lay.k, lay.W, lay.H, lay.device
    local hover, press, focus = o.hover, o.press, o.focus
    local onHover, onPress, onActivate = o.onHover, o.onPress, o.onActivate
    local out, hits = {}, {}
    local function stateOf(hitId)
      if press ~= nil and press == hitId then return M.STATE.PRESS end
      if hover ~= nil and hover == hitId then return M.STATE.HOVER end
      if focus ~= nil and focus == hitId then return M.STATE.FOCUS end
      return M.STATE.NORMAL
    end
    local function addHit(node, meta)
      out[#out + 1] = node
      local h = { id = node.hitId, key = node.key, x = node.pos[1], y = node.pos[2],
        w = node.size[1], h = node.size[2], enabled = node.hitEnabled ~= false }
      if meta then for kk, vv in pairs(meta) do h[kk] = vv end end
      hits[#hits + 1] = h
      return h
    end
    local function bindHit(node, hitId, opts)
      opts = opts or {}
      node.hitId = hitId
      node.hitEnabled = opts.enabled ~= false
      node.container = true
      node.layout = 'hit.' .. hitId
      node.cursor = {}
      node.on = {}
      if onHover then
        node.on.CursorEnter = function() onHover(hitId, true) end
        node.on.CursorExit = function() onHover(hitId, false) end
      end
      if onPress then
        node.on.CursorDown = function() onPress(hitId, true) end
        node.on.CursorUp = function() onPress(hitId, false) end
        if opts.hold then
          node.on.CursorExit = function()
            if onHover then onHover(hitId, false) end
            onPress(hitId, false)
          end
        end
      end
      if onActivate and opts.click ~= false then
        node.on.CursorClick = function() onActivate(hitId) end
      end
      local kinds = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
      for i = 1, #kinds do if node.on[kinds[i]] then node.cursor[#node.cursor + 1] = kinds[i] end end
      return node
    end

    -- ① 背景（单人 MODE_BG 构图 + 模式底色）+ 双盘（view_board：逐格方块 / 格缝网格 / ghost / 外框）
    -- v691：视觉与单机一致——底板/格子/格心/外框全部由 view_board 出；网格线只占 pitch-cell 的
    -- 格缝、不覆盖任何方块格（方块高光与边缘保留）；同色不再跨格合并（恢复单机逐格观感）。
    local modeKey = (m.mode == 1) and 'pvp' or 'coop'
    local modeTheme = (cfg.MODE_THEME and cfg.MODE_THEME[modeKey]) or {}
    local bgColor = modeTheme.bg or TH.bg or C(255, 244, 250, 253)
    local plateColor = modeTheme.plate or TH.plate or C(255, 226, 240, 248)
    local emptyColor = COL.empty
    -- 对局也换成暖雾底：保留双模式辨识（合作青芽/对抗樱粉），不再像旧版高饱和冷色直播盘。
    bgColor = M.mix(bgColor, COL.card, 0.28)
    out[#out + 1] = shape('arenaBg', 0, 0, W, H, bgColor, 'rect', M.LAYER.bg, M.ROLE.bg, 'bg', true)
    -- 单人背景构图（cfg.MODE_BG，coop=冰蓝雪山 / pvp=樱粉）：cover 缩放 bs=max(W/1280,H/720)，
    -- 与 ui.lua 的 bgApply 同一口径；容器节点只作底图，不参与重叠审计。
    do
      local specs = cfg.MODE_BG and (cfg.MODE_BG[modeKey] or cfg.MODE_BG.casual)
      local bs = math.max(W / 1280, H / 720)
      if type(specs) == 'table' then
        for i = 1, #specs do
          local sp = specs[i]
          -- 四角旧装饰与下缘云带让位给回弹/灰键提醒；右下云、双光环、上缘云带和底色保留，净省 5 节点。
          if type(sp) == 'table' and sp.c ~= nil and i <= 6 then
            out[#out + 1] = {
              key = 'arenaBgArt' .. i, name = 'arenaBgArt' .. i, role = 'bgArt',
              layer = 'bg', tpl = 'cell', container = true, layout = 'bg',
              pos = { (sp.x or 0) * bs, (sp.y or 0) * bs },
              size = { (sp.w or 0) * bs, (sp.h or 0) * bs },
              color = sp.c, image = { s = sp.s or 'rect' }, rot = sp.rot,
            }
          end
        end
      end
    end
    if not VB then error('view_arena: 需要注入 spec.board（view_board）') end

    -- 活动块叠画：groups[].piece.cells 绝对格 [row][col] = piece.color（多活动块逐格叠加）
    local pieceAt = {}
    for _, g in ipairs(m.groups) do
      local pc = g.piece
      local b = g.board
      local bd = m.boards[b]
      if pc and type(pc.cells) == 'table' and bd then
        pieceAt[b] = pieceAt[b] or {}
        local pcCol = S.colorOf(pc.color) or S.pairColor(g.colorIdx or g.id or 1)
        for j = 1, #pc.cells do
          local cc = pc.cells[j]
          local c2 = tonumber(cc.col or cc[1])
          local r2 = tonumber(cc.row or cc[2])
          if c2 and r2 and c2 >= 1 and c2 <= bd.cols and r2 >= 1 and r2 <= bd.rows then
            pieceAt[b][r2] = pieceAt[b][r2] or {}
            pieceAt[b][r2][c2] = pcCol
          end
        end
      end
    end

    -- 盘组轻抖：o.boardShake 直接给位移；o.effects 的 shake 条目用 view_fx.S.shake 计算（两者叠加）。
    local shake = { [1] = { dx = 0, dy = 0 }, [2] = { dx = 0, dy = 0 } }
    local function addShake(b, dx, dy)
      b = (tonumber(b) == 2) and 2 or 1
      shake[b].dx = shake[b].dx + (tonumber(dx) or 0)
      shake[b].dy = shake[b].dy + (tonumber(dy) or 0)
    end
    do
      local bs = o.boardShake or m.boardShake
      if type(bs) == 'table' then
        if type(bs[1]) == 'table' or type(bs[2]) == 'table' then
          for b = 1, 2 do
            local s = bs[b]
            if type(s) == 'table' then addShake(b, s.dx or s[1], s.dy or s[2]) end
          end
        elseif bs.dx ~= nil or bs.dy ~= nil or bs[1] ~= nil then
          addShake(1, bs.dx or bs[1], bs.dy or bs[2])
        end
      end
    end
    local effList = o.effects or m.effects or {}
    if FXV and type(effList) == 'table' then
      for i = 1, #effList do
        local e = effList[i]
        if type(e) == 'table' and e.kind == 'shake' then
          local dx, dy = FXV.shake { t = tonumber(e.t) or 0, amp = e.amp, dur = e.dur }
          addShake(e.board, dx, dy)
        end
      end
    end

    -- 每盘外框色：合作 board1=合作主题色 / board2 AI=灰；对抗 team1 红 / team2 蓝。
    local fcolByBoard = {}
    for b = 1, 2 do
      if m.mode == 0 then
        fcolByBoard[b] = (b == 2) and COL.gray or (modeTheme.frame or COL.blue)
      else
        fcolByBoard[b] = S.teamColor(m.boards[b].team or b)
      end
    end
    for b = 1, 2 do
      local bd = m.boards[b]
      local br = lay.boardRects[b]
      local grid = {}
      for r = 1, bd.rows do
        local row = bd.cells[r] or {}
        local prow = pieceAt[b] and pieceAt[b][r] or nil
        local line = {}
        for c = 1, bd.cols do
          local v = row[c] or 0
          line[c] = (prow and prow[c]) or ((v ~= 0) and v or nil)
        end
        grid[r] = line
      end
      -- 本盘 ghost：同组 piece.color 淡化；与堆叠/活动块同位（贴底）的投影格跳过，避免盖住实体块。
      local ghosts = {}
      local seenGhost = {}
      for _, g in ipairs(m.groups) do
        if g.board == b and type(g.ghost) == 'table' and type(g.ghost.cells) == 'table' then
          local gc = S.colorOf(g.piece and g.piece.color) or S.pairColor(g.colorIdx or g.id or 1)
          local cells = {}
          for j = 1, #g.ghost.cells do
            local cc = g.ghost.cells[j]
            local c2 = tonumber(cc.col or cc[1])
            local r2 = tonumber(cc.row or cc[2])
            if c2 and r2 and c2 >= 1 and c2 <= bd.cols and r2 >= 1 and r2 <= bd.rows then
              if not (grid[r2] and grid[r2][c2]) then
                local gk = r2 .. '_' .. c2
                if not seenGhost[gk] then
                  seenGhost[gk] = true
                  cells[#cells + 1] = { col = c2, row = r2 }
                end
              end
            end
          end
          if #cells > 0 then ghosts[#ghosts + 1] = { cells = cells, color = gc } end
        end
      end
      local bn = VB.arenaBoard {
        cx = br.cx, cy = br.cy, cols = bd.cols, rows = bd.rows,
        cell = br.cell, pitch = br.pitch, frameW = 2,
        grid = grid, ghosts = ghosts,
        plateColor = emptyColor, gridColor = plateColor, frameColor = fcolByBoard[b],
        ghostKeep = 0.55, keyPrefix = 'arena', boardIndex = b,
        dx = shake[b].dx, dy = shake[b].dy,
      }
      for i = 1, #bn do out[#out + 1] = bn[i] end
    end

    -- ② 队标（分数 + 你）
    local function teamLabel(b)
      local base
      if m.mode == 0 then
        base = (b == 2) and (S.copy(M.COPY_KEY.teamAI) or 'AI 对手')
          or (S.copy(M.COPY_KEY.teamCoop) or '合作方')
      else
        base = (b == 1) and (S.copy(M.COPY_KEY.teamRed) or '红队')
          or (S.copy(M.COPY_KEY.teamBlue) or '蓝队')
      end
      local s = base
      local team = m.teams[b]
      if team then
        local fmt = S.copy(M.COPY_KEY.teamScoreFmt) or '%s · %d 分'
        local ok, txt = pcall(string.format, fmt, base, math.floor(tonumber(team.score) or 0))
        if ok then s = txt end
      end
      if (not m.spectator) and m.myBoard == b then
        s = s .. (S.copy(M.COPY_KEY.youTag) or '（你）')
      end
      return s
    end
    for b = 1, 2 do
      local br = lay.boardRects[b]
      local teamW = br.width
      if lay.mobile then teamW = math.max(br.width, 200 * k) end
      out[#out + 1] = label('arenaTeam' .. b .. 'T', br.cx, M.TOP.labelY * k, teamW, teamLabel(b),
        S.fontOf(M.FONT.team, k, device), COL.ink, M.LAYER.hud, M.ROLE.team, 'team' .. b)
    end

    -- ③ 顶栏：模式/轮次 + 倒计时 + 回厅/退出观战
    local modeBase
    if m.mode == 0 then
      modeBase = string.format(S.copy(M.COPY_KEY.modeCoop) or '合作 vs AI · 第 %d 轮', m.round)
    else
      modeBase = string.format(S.copy(M.COPY_KEY.modePvp) or '对抗 · 第 %d 轮', m.round)
    end
    local modeText = modeBase
    if m.spectator then modeText = (S.copy(M.COPY_KEY.specPrefix) or '观战中 · ') .. modeBase end
    out[#out + 1] = label('arenaModeT', M.TOP.modeX * k, M.TOP.y * k, M.TOP.modeW * k, modeText,
      S.fontOf(M.FONT.mode, k, device), COL.ink, M.LAYER.hud, M.ROLE.mode, 'topbar')
    local sec = math.max(0, math.floor((tonumber(m.clock.left) or 0) + 1e-6))
    local timerText = m.clock.pending and '同步中' or (m.clock.limit == 0 and '死斗'
      or string.format('%d:%02d', sec // 60, sec % 60))
    push(out, pill('arenaTimerP', 0, M.TOP.y * k, M.TOP.timerW * k, M.TOP.timerH * k,
      M.mix(COL.card, COL.gold, 0.35), M.LAYER.hud, M.ROLE.timer, 'timer'))
    out[#out + 1] = label('arenaTimerT', 0, M.TOP.y * k, M.TOP.timerW * k - 10, timerText,
      S.fontOf(M.FONT.timer, k, device), COL.ink, M.LAYER.hud, M.ROLE.timerText, 'timer')
    -- 单人同款 HUD（view_hud 注入时直接复用 H.hudText；缺省用同一全角空格格式）：
    -- 焦点组（自己 / 观战关注组）的 得分·消行·等级 + 焦点盘已填格数，放 timer 与回厅按钮之间。
    local fg = m.focusGroup
    local hudFilled = math.floor(tonumber(m.focusFilled) or 0)
    local fgScore = fg and math.floor(tonumber(fg.score) or 0) or 0
    local fgLines = fg and math.floor(tonumber(fg.lines) or 0) or 0
    local fgLevel = fg and math.floor(tonumber(fg.level) or 1) or 1
    local hudStr
    if HUDI and HUDI.hudText then
      hudStr = HUDI.hudText { score = fgScore, lines = fgLines, level = fgLevel, filled = hudFilled }
    else
      local SEP = (HUDI and HUDI.SEP) or '\227\128\128'
      hudStr = '得分 ' .. fgScore .. SEP .. '消行 ' .. fgLines .. SEP .. '等级 ' .. fgLevel
        .. SEP .. '已填 ' .. hudFilled
    end
    out[#out + 1] = label('arenaHudT', M.SIDE.hudX * k, M.TOP.y * k, M.SIDE.hudW * k, hudStr,
      S.fontOf(M.SIDE.hudFont, k, device), COL.ink, M.LAYER.hud, 'hudText', 'hud')
    -- 回厅 / 退出观战
    local leaveId = m.spectator and M.HIT.EXIT or M.HIT.LEAVE
    local leaveLabel
    if m.spectator then
      leaveLabel = S.copy(M.COPY_KEY.leaveSpec) or '退出观战'
    elseif m.back and m.back.active then
      -- 回厅投票进行中：按钮=票数进度 + 我的票态（点击 = 投票/撤票，由 scr_social → onLeave('leave') → room 51）
      local bk = m.back
      local fmt = bk.mine and (S.copy(M.COPY_KEY.backMine) or '已同意回厅 %d/%d · 取消')
        or (S.copy(M.COPY_KEY.backVote) or '回大厅投票 %d/%d')
      local okv, txt = pcall(string.format, fmt, bk.count, bk.need)
      leaveLabel = okv and txt or fmt
    else
      leaveLabel = S.copy(M.COPY_KEY.leave) or '请求回大厅'
    end
    local lst = stateOf(leaveId)
    local ldy = (lst == M.STATE.PRESS) and -KITV.pressDy * k or 0
    local leaveAccent = m.spectator and COL.gray or COL.gold
    push(out, pill('arenaLeaveB', M.TOP.leaveX * k, M.TOP.y * k + ldy, M.TOP.leaveW * k, M.TOP.leaveH * k,
      S.btnColor(lst, leaveAccent), M.LAYER.button, M.ROLE.leave, 'leave'))
    out[#out + 1] = label('arenaLeaveT', M.TOP.leaveX * k, M.TOP.y * k + ldy, M.TOP.leaveW * k - 12, leaveLabel,
      S.fontOf(M.FONT.leave, k, device), COL.ink, M.LAYER.button, M.ROLE.leaveText, 'leave')
    local leaveHit = bindHit({
      key = 'arenaLeaveHit', name = 'arenaLeaveHit', role = M.ROLE.leave,
      layer = M.LAYER.hit, tpl = 'hit', pos = { M.TOP.leaveX * k, M.TOP.y * k },
      size = { M.TOP.leaveW * k, M.TOP.leaveHitH * k },
    }, leaveId, { click = true })
    -- 先登记在 hits，节点稍后随命中一起出（见下）
    local pendingHits = { leaveHit }
    local leaveMeta = { action = m.spectator and 'exitSpectate' or 'leave' }
    leaveHit.__meta = leaveMeta

    -- ④ 分组卡（左=队1，右=队2/AI）
    local leftGroups, rightGroups = {}, {}
    for _, g in ipairs(m.groups) do
      local t = tonumber(g.team) or ((g.board == 2) and 2 or 1)
      if t == 1 then leftGroups[#leftGroups + 1] = g else rightGroups[#rightGroups + 1] = g end
    end
    table.sort(leftGroups, function(a, b) return a.id < b.id end)
    table.sort(rightGroups, function(a, b) return a.id < b.id end)
    local cardHits = {}
    local function cardState(g)
      local hid = M.HIT.FOLLOW_PREFIX .. g.id
      return hid, stateOf(hid)
    end
    local function addCard(g, side, idx)
      local x = (side == 1) and -lay.panelX or lay.panelX
      local y = lay.cardTop - (idx - 1) * lay.cardStep
      local w, h = lay.panelW, lay.cardH
      local gId = g.id
      local gcolor = S.pairColor(g.colorIdx or gId)
      local hid, st = cardState(g)
      local clickable = m.spectator and (not g.isAI)
      local follow = clickable and m.follow == gId
      local bg = M.mix(COL.card, gcolor, 0.19)
      if follow then bg = M.mix(COL.card, COL.gold, 0.30) end
      if clickable and st ~= M.STATE.NORMAL then bg = M.mix(bg, COL.gold, 0.16) end
      local base = 'arenaCard' .. gId
      local layKey = 'card' .. gId
      out[#out + 1] = shape(base .. 'Bg', x, y, w, h, bg, 'rect', M.LAYER.card, M.ROLE.card, layKey, true)
      out[#out + 1] = shape(base .. 'Strip', x - w / 2 + 7 * k, y, 5 * k, h - 16 * k, gcolor, 'rect',
        M.LAYER.card, M.ROLE.cardStrip, layKey)
      local tx = x + 4 * k
      local tw = w - 26 * k
      if g.isAI then
        out[#out + 1] = label(base .. 'Title', tx, y + 13 * k, tw,
          S.copy(M.COPY_KEY.cardAITitle) or 'AI 对手', S.fontOf(M.FONT.cardAI, k, device),
          COL.ink, M.LAYER.card, M.ROLE.cardAI, layKey)
        out[#out + 1] = label(base .. 'Sub', tx, y - 10 * k, tw,
          string.format(S.copy(M.COPY_KEY.cardAISubFmt) or '%d 分 · %d 行',
            math.floor(tonumber(g.score) or 0), math.floor(tonumber(g.lines) or 0)),
          S.fontOf(M.FONT.cardSkill, k, device), COL.sub, M.LAYER.card, M.ROLE.cardAI, layKey)
      else
        local title = string.format(S.copy(M.COPY_KEY.cardTitleFmt) or '第%d组 · %s', gId, M.tagOf(g))
        if g.role == 'single' then
          title = title .. ' · ' .. (S.copy(M.COPY_KEY.cardSingleTag) or '全控')
        end
        out[#out + 1] = label(base .. 'Title', tx, y + 20 * k, tw, title,
          S.fontOf(M.FONT.cardTitle, k, device), COL.ink, M.LAYER.card, M.ROLE.cardTitle, layKey)
        -- 姓名行：▲行动手 / ★旋转手 / ◎全控；拿到名字显示 'P1 名字'，否则 'P1'
        local nameParts = {}
        local ps = g.players or {}
        local function pname(pid)
          local n = m.names[pid]
          if n == nil then n = m.names[tostring(pid)] end
          n = n and M.shortName(tostring(n), 4) or ''
          return (n ~= '' and (' ' .. n)) or ''
        end
        if #ps == 1 then
          nameParts[#nameParts + 1] = '◎P' .. tostring(ps[1]) .. pname(ps[1])
        else
          for i = 1, math.min(2, #ps) do
            local icon = (i == 1) and '▲' or '★'
            nameParts[#nameParts + 1] = icon .. 'P' .. tostring(ps[i]) .. pname(ps[i])
          end
        end
        local namesText = table.concat(nameParts, ' ')
        if namesText == '' then namesText = M.tagOf(g) end
        out[#out + 1] = label(base .. 'Names', tx, y + 3 * k, tw, namesText,
          S.fontOf(M.FONT.cardNames, k, device), COL.ink, M.LAYER.card, M.ROLE.cardNames, layKey)
        -- 技能状态 + 进度条
        local maxc = math.max(1, tonumber(g.chargeMax) or 40)
        local charge = math.max(0, math.min(maxc, tonumber(g.charge) or 0))
        local stt = g.skillState or 'charging'
        local sText, sColor, ratio
        if g.topout then
          -- arena 定稿：顶死背锅组 state='offline' 且 topout=true ⇒ 优先显示「已顶死」而非「离线」
          sText = S.copy(M.COPY_KEY.skillTopout) or '已顶死'
          sColor, ratio = COL.dim, 0
        elseif g.offline or g.state == 'offline' then
          sText = S.copy(M.COPY_KEY.skillOffline) or '离线'
          sColor, ratio = COL.dim, 0
        elseif stt == 'take' then
          local sl = math.max(0, tonumber(g.skillLeft) or 0)
          sText = string.format(S.copy(M.COPY_KEY.skillTakeFmt) or '释放中 %d s', math.ceil(sl))
          local dur = math.max(0.01, tonumber(g.skillDuration) or 10)
          sColor, ratio = COL.gold, math.max(0, math.min(1, sl / dur))
        elseif stt == 'cd' then
          sText = string.format(S.copy(M.COPY_KEY.skillCdFmt) or '冷却 %d s', math.ceil(math.max(0, tonumber(g.cd) or 0)))
          sColor, ratio = COL.sub, 0
        elseif stt == 'ready' then
          sText = S.copy(M.COPY_KEY.skillReady) or '可释放'
          sColor, ratio = COL.green, 1
        else
          sText = string.format(S.copy(M.COPY_KEY.skillChargingFmt) or '充能 %d/%d', math.floor(charge), maxc)
          sColor, ratio = COL.sub, charge / maxc
          -- arena 定稿：等待出块用 state='wait'，但此时仍可能 skillState=ready/take（不覆盖可释放/释放中）
          if g.waitingSpawn or g.state == 'wait' or g.piece == nil then
            sText = S.copy(M.COPY_KEY.skillWait) or '等待出块'
          end
        end
        if g.role == 'double' and (g.fullControl or g.takeover) and stt ~= 'take' and not g.offline then
          sText = sText .. ' · ' .. (S.copy(M.COPY_KEY.skillAllctl) or '全控')
        end
        out[#out + 1] = label(base .. 'Skill', tx, y - 12 * k, tw, sText,
          S.fontOf(M.FONT.cardSkill, k, device), sColor, M.LAYER.card, M.ROLE.cardSkill, layKey)
        local barW = w - 30 * k
        local barY = y - 28 * k
        out[#out + 1] = shape(base .. 'BarT', x + 4 * k, barY, barW, 5 * k,
          M.mix(COL.card, COL.dim, 0.25), 'rect', M.LAYER.card, M.ROLE.cardBar, layKey)
        if ratio and ratio > 0.02 then
          local fw = barW * ratio
          out[#out + 1] = shape(base .. 'BarF', x + 4 * k - barW / 2 + fw / 2, barY, fw, 5 * k,
            (stt == 'ready') and COL.green or ((stt == 'take') and COL.gold or gcolor),
            'rect', M.LAYER.card, M.ROLE.cardBar, layKey)
        end
      end
      if follow then
        out[#out + 1] = shape(base .. 'FollB', x + w / 2 - 28 * k, y + h / 2 - 13 * k, 42 * k, 18 * k,
          COL.gold, 'rect', M.LAYER.card, M.ROLE.cardBadge, layKey)
        out[#out + 1] = label(base .. 'FollT', x + w / 2 - 28 * k, y + h / 2 - 13 * k, 40 * k,
          S.copy(M.COPY_KEY.followBadge) or '关注', S.fontOf(M.FONT.badge, k, device),
          COL.ink, M.LAYER.card, M.ROLE.cardBadge, layKey)
      end
      if clickable then
        local node = bindHit({
          key = 'arenaCardHit' .. gId, name = 'arenaCardHit' .. gId, role = M.ROLE.cardHit,
          layer = M.LAYER.hit, tpl = 'hit', pos = { x, y }, size = { w, h },
        }, hid, { click = true })
        node.__meta = { action = 'follow', group = gId }
        cardHits[#cardHits + 1] = node
      end
    end
    for i = 1, #leftGroups do addCard(leftGroups[i], 1, i) end
    for i = 1, #rightGroups do addCard(rightGroups[i], 2, i) end

    -- ⑤ 单人预览/暂存 + 技能区（view_preview / view_skill 复用）+ pad（按职责裁剪）+ 标记
    local allowed = {}
    for _, a in ipairs(m.padActions or {}) do allowed[a] = true end
    local padNodes, padHitList, padIds = {}, {}, {}
    local myG = m.myGroup
    local myAccent = (myG and not myG.isAI) and S.pairColor(myG.colorIdx or 1)
      or ((m.mode == 1) and S.teamColor(m.myBoard) or (modeTheme.accent or COL.gold))
    local function addPad(def, x, y, enabled, layoutKey, slot)
      enabled = enabled ~= false
      local ping = not enabled and m.partner ~= nil
      local hid = (ping and 'arena.ping.' or M.HIT.ACTION_PREFIX) .. def.id
      padIds['arenaPad_' .. def.id] = hid
      local st = stateOf(hid)
      local accent = (def.side == 'left') and myAccent or COL.gold
      local base
      if enabled then base = S.btnColor(st, accent)
      else base = M.mix(COL.card, COL.gray, 0.42) end
      local dy = ((enabled or ping) and st == M.STATE.PRESS) and -KITV.pressDy * k or 0
      local w, h = slot and slot.w or M.PAD.w * k, slot and slot.h or M.PAD.h * k
      local key = 'arenaPad_' .. def.id
      layoutKey = layoutKey or ('pad.' .. def.id)
      push(padNodes, pill(key, x, y + dy, w, h, base, M.LAYER.button, M.ROLE.pad, layoutKey))
      -- 灰键无操作权只降亮，不伪装成可点动作；可喊搭档的键保留较清楚的字。
      local ink = enabled and COL.ink or (ping and COL.sub or COL.dim)
      if slot and slot.icon then
        local arrow = shape(key .. 'Icon', x, y + dy, slot.iw, slot.ih, ink,
          'triangle', M.LAYER.button, M.ROLE.pad, layoutKey)
        arrow.rot = slot.rot
        padNodes[#padNodes + 1] = arrow
      else
        local txt = slot and slot.label or (device == 'mobile' and def.labelM or def.label)
        padNodes[#padNodes + 1] = label(key .. 'T', x, y + dy, w - 10, txt,
          slot and slot.fs or S.fontOf(device == 'mobile' and M.FONT.pad or M.FONT.padPc, k, device),
          ink, M.LAYER.button, M.ROLE.pad, layoutKey)
      end
      if not enabled and not ping then return end
      local hit = (ping and 'arenaPingHit_' or 'arenaPadHit_') .. def.id
      local node = bindHit({
        key = hit, name = hit, role = ping and 'pingHit' or M.ROLE.padHit,
        layer = M.LAYER.hit, tpl = 'hit', pos = { x, y }, size = { w, h },
      }, hid, { click = ping or not def.hold, hold = enabled and def.hold })
      node.__meta = ping and {action='ping'} or { action = def.action or def.id, release = def.release, hold = def.hold == true }
      padHitList[#padHitList + 1] = node
    end
    local leftN = 0
    local zoneSkill = (SKV ~= nil) and (K ~= nil) and (m.focusGroup ~= nil)
    if device ~= 'mobile' then
      -- PC：保留旧侧栏按钮（鼠标仍可点、键位提示含方向键/字母；键鼠主路径不依赖屏幕键）。
      for _, id in ipairs(M.PAD_LEFT) do
        if allowed[id] or m.partner then
          local off = M.SIDE.leftPad[leftN + 1] or { 0, M.SIDE.markY }
          addPad(M.PAD_ACTION[id], -lay.panelX + off[1] * k, off[2] * k, allowed[id] == true, 'pad')
          leftN = leftN + 1
        end
      end
      local rightSlots = {}
      for _, id in ipairs(M.PAD_RIGHT) do
        if (allowed[id] or m.partner) and not (id == 'skill' and zoneSkill) then rightSlots[#rightSlots + 1] = id end
      end
      for i = 1, #rightSlots do
        local offX = (#rightSlots == 1) and 0 or ((i == 1) and -50 or 50)
        if rightSlots[i] == 'skill' then
          addPad(M.PAD_ACTION[rightSlots[i]], lay.panelX + 50 * k, -100 * k, allowed.skill == true, 'pad')
        else
          addPad(M.PAD_ACTION[rightSlots[i]], lay.panelX + offX * k, M.SIDE.rightRowY * k, allowed[rightSlots[i]] == true, 'pad')
        end
      end
    else
      -- v6.92 手机：迁移单机 8 键拇指簇（同坐标/尺寸/文字，左右各一套旋转/存取）。
      -- 灰键仅同组有搭档时生成独立消息热区，绝不绑定长按或输入。观战/结算只读。
      local slots = cfg.mobileThumbSlots(W, H)
      for i = 1, #slots do
        local s = slots[i]
        local def = M.PAD_ACTION[s.id]
        if def then
          local on = allowed[s.action] == true
          addPad(def, s.x, s.y, on, 'pad.' .. def.id, s)
          if on then leftN = leftN + 1 end
        end
      end
      -- 技能由单人 view_skill 圆钮承担；未注入 skill 模块时保留药丸兜底（仅授权时可点）。
      if not zoneSkill then
        local on = allowed.skill == true
        local skDef = M.PAD_ACTION.skill
        local skX = lay.side.skillBtnX
        local skY = lay.side.skillBtnY
        addPad(skDef, skX, skY, on, 'pad.' .. skDef.id)
        if on then leftN = leftN + 1 end
      end
    end
    -- 松手由社交层保留一个短暂的视觉时钟；只做控件形变，不改热区、按住连发或权限。
    if type(o.motion) == 'table' and o.motionNow then
      for i = 1, #padNodes do
        local n = padNodes[i]
        -- 圆角按钮由 B/L/R 三块组成，标签是 T、方向图元是 Icon；形状随整枚按钮同步缩放。
        local baseKey = ''
        if n.key then baseKey = n.key:match('^(arenaPad_[%w]+)[BLRT]$') or n.key:gsub('Icon$', '') end
        local hid = padIds[baseKey]
        local at = hid and o.motion[hid]
        local age = at and (o.motionNow - at) or -1
        if age >= 0 and age < 0.48 and n.pos and n.size then
          local sc = 1 - 0.085 * math.exp(-7 * age) * math.cos(24 * age)
          n.size[1], n.size[2] = n.size[1] * sc, n.size[2] * sc
        end
      end
    end
    -- 标记按钮（参与者；标记态下文案变「发送落点」）
    local markBtnNode = nil
    if m.canMark then
      local markMode = m.social.markMode == true
      local hid = M.HIT.MARK
      local st = stateOf(hid)
      local x = lay.mobile and (-540 * k) or (-lay.panelX)
      local y = lay.mobile and (-290 * k) or (((leftN == 0) and M.SIDE.markYAlone or M.SIDE.markY) * k)
      local w, h = M.PAD.w * k, M.PAD.h * k
      local base = markMode and M.mix(COL.gold, COL.card, 0.35) or S.btnColor(st, COL.gold)
      if st ~= M.STATE.NORMAL and not markMode then base = M.mix(base, COL.gold, 0.12) end
      local dy = (st == M.STATE.PRESS) and -KITV.pressDy * k or 0
      push(out, pill('arenaMarkBtn', x, y + dy, w, h, base, M.LAYER.button, M.ROLE.mark, 'mark'))
      local mLbl = markMode and (S.copy(M.COPY_KEY.markBtnSend) or '发送落点')
        or (S.copy(M.COPY_KEY.markBtn) or '标记')
      out[#out + 1] = label('arenaMarkBtnT', x, y + dy, w - 10, mLbl,
        S.fontOf(M.FONT.mark, k, device), COL.ink, M.LAYER.button, M.ROLE.mark, 'mark')
      markBtnNode = bindHit({
        key = 'arenaMarkHit', name = 'arenaMarkHit', role = M.ROLE.markHit,
        layer = M.LAYER.hit, tpl = 'hit', pos = { x, y }, size = { w, h },
      }, hid, { click = true })
      markBtnNode.__meta = { action = 'mark' }
    end

    -- ⑥ 单人预览 / 暂存（view_preview）：焦点组的 next（host 带 next2Name 时横排两块）+ hold。
    local previewNodes = {}
    if PV and fg then
      local sc = lay.side.previewScale
      local isSpec = m.spectator == true
      local settled = (m.stage == M.STAGE.SETTLE) or m.over
      local nq = {}
      if not settled then
        if fg.nextName ~= nil then nq[#nq + 1] = fg.nextName end
        if fg.next2Name ~= nil then nq[#nq + 1] = fg.next2Name end
      end
      local pvNextOpts = {
        cx = lay.side.nextX, labelX = lay.panelX,
        y = isSpec and lay.side.nextSpecY or lay.side.nextY,
        labelY = isSpec and lay.side.nextSpecLabelY or lay.side.nextLabelY,
        rowStep = lay.side.nextStepX, scale = sc, slots = #nq, queue = nq,
        noLabel = false, accent = COL.sub,
      }
      if not lay.mobile then pvNextOpts.labelFont, pvNextOpts.labelH = 22, 44 end
      local pvNext = PV.next(pvNextOpts)
      for i = 1, #pvNext do previewNodes[#previewNodes + 1] = pvNext[i] end
      -- 暂存位置随左栏卡片数下移：1 张卡时贴卡片下方（像单机左栏），4 张卡时落在 -122 设计位。
      local nLeftCards = math.max(1, #leftGroups)
      local lastCardBottom = (M.CARD.top - (nLeftCards - 1) * M.CARD.step) - M.CARD.h / 2
      local holdCyPx = (lastCardBottom - 116) * k
      local pvHoldOpts = {
        cx = lay.mobile and -lay.panelX or lay.panelX,
        holdCy = lay.mobile and lay.side.holdCy or holdCyPx, scale = sc,
        holdName = (not settled) and fg.holdName or nil,
        canHold = (not settled) and (fg.canHold ~= false) or false,
        noLabel = false, accent = COL.ink,
      }
      if not lay.mobile then pvHoldOpts.labelFont, pvHoldOpts.labelH = 22, 44 end
      local pvHold = PV.hold(pvHoldOpts)
      if lay.mobile then
        -- view_preview.hold 的标题恒在 -cx；手机改成左侧暂存后把标题拉回左侧同列。
        for i = 1, #pvHold do
          local n = pvHold[i]
          if n.key == 'pvHoldLabel' and type(n.pos) == 'table' then
            n.pos[1] = -lay.panelX
          end
        end
      end
      for i = 1, #pvHold do previewNodes[#previewNodes + 1] = pvHold[i] end
    end

    -- ⑦ 单人技能区（view_skill.zone）：焦点组的共享小草神技能（头像/等级/充能条/圆形 Q 键）。
    --    热区仍绑 hitId='arena.skill'（职责门/观战门在 scr_social.actionAllowed，不在这里放松）。
    local skillNodes = {}
    if zoneSkill and fg then
      local skillHitId = M.HIT.ACTION_PREFIX .. 'skill'
      local offline = (fg.offline == true) or (fg.state == 'offline') or (fg.topout == true)
      local canPress = (allowed.skill == true) and (not offline) and (not m.over)
        and (m.stage ~= M.STAGE.SETTLE)
      local ping = not canPress and m.partner ~= nil and not offline
      if ping then skillHitId = 'arena.ping.skill' end
      if offline then
        local txt = fg.topout and (S.copy(M.COPY_KEY.skillTopout) or '已顶死')
          or (S.copy(M.COPY_KEY.skillOffline) or '离线')
        skillNodes[#skillNodes + 1] = label('arenaSkillOffT', lay.side.skillRowX, lay.side.skillRowY,
          200 * k, '技能 · ' .. txt, S.fontOf(14, k, device), COL.dim, M.LAYER.hud, 'skillText', 'skill')
      else
        local stt = fg.skillState or 'charging'
        local zst = (stt == 'take') and 'take' or ((stt == 'cd') and 'cd' or 'ready')
        local charge = math.max(0, tonumber(fg.charge) or 0)
        local cmax = math.max(1, tonumber(fg.chargeMax) or 40)
        local full = charge >= cmax - 1e-6
        local cdLeft = math.max(0, tonumber(fg.cd) or 0)
        local cdTotal = tonumber(fg.cdMax) or 18
        if cdTotal < cdLeft then cdTotal = cdLeft end
        if cdTotal <= 0 then cdTotal = 18 end
        local takeLeft = math.max(0, tonumber(fg.skillLeft) or 0)
        local takeTotal = math.max(0.01, tonumber(fg.skillDuration) or 10)
        local zui = { hover = (hover == skillHitId), down = (press == skillHitId) }
        local zon = {
          CursorEnter = function() if onHover then onHover(skillHitId, true) end end,
          CursorExit = function() if onHover then onHover(skillHitId, false) end end,
          CursorDown = function() if onPress then onPress(skillHitId, true) end end,
          CursorUp = function() if onPress then onPress(skillHitId, false) end end,
          CursorClick = function() if onActivate then onActivate(skillHitId) end end,
        }
        local zn = SKV.zone {
          canvas = { W, H }, device = device, place = 'right', scale = 1,
          state = zst, cdLeft = cdLeft, cdTotal = cdTotal, takeLeft = takeLeft,
          takeTotal = takeTotal, pair = true, tierName = nil,
          lv = math.floor(tonumber(fg.skillLevel) or 1),
          -- 手机没有 Z 键：键帽写「点」（轻点图标释放）；PC 写 Z（与 main 的 Z→skill 一致）。
          ui = zui, on = zon, keyLabel = ping and '喊' or (not canPress and '看' or ((device == 'mobile') and '点' or 'Z')),
          energy = charge, energyMax = cmax, charge = true, full = full,
          flash = 0, pulse = 0,
        }
        -- view_skill 的 PC 侧栏位是画布边锚定；平移到设计坐标（570? 不：技能键 560*k、行心 420*k、
        -- 行 y=-246*k、键 y=-258*k），保证 1280/1600/2013/2560/3080 画布上都不压 chips（x≤308）。
        -- 注意：layout 是 view_skill **模块**的导出（M.layout），不是实例 S 的方法。
        local LYS = SKILL_MOD and SKILL_MOD.layout and SKILL_MOD.layout(device, W, H, 1, 'right')
        local curX = (LYS and LYS.cx) or (W / 2 - 82)
        local curBtnY = (LYS and LYS.btnY) or (-H / 2 + 150)
        local ddx = lay.side.skillBtnX - curX
        local ddy = lay.side.skillBtnY - curBtnY
        for i = 1, #zn do
          local n = zn[i]
          if type(n.pos) == 'table' then
            n.pos = { (tonumber(n.pos[1]) or 0) + ddx, (tonumber(n.pos[2]) or 0) + ddy }
          end
          if n.tpl == 'hit' then
            if canPress or ping then
              n.hitId = skillHitId
              n.hitEnabled = true
              n.key = ping and 'arenaPingHit_skill' or n.key
              n.name = ping and 'arenaPingHit_skill' or 'skBtnHit'
              n.role = ping and 'pingHit' or M.ROLE.padHit
              n.layer = M.LAYER.hit
              n.container = true
              n.layout = 'hit.' .. skillHitId
              n.cursor = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
              n.on = zon
              n.__meta = { action = ping and 'ping' or 'skill' }
              local needW, needH = KITV.minW * k, KITV.minH * k
              n.size = { math.max(n.size[1] or 0, needW), math.max(n.size[2] or 0, needH) }
              skillNodes[#skillNodes + 1] = n
            end
          else
            n.role = (n.tpl == 'stext' or n.text ~= nil) and 'skillText' or 'skillShape'
            n.layout = n.layout or 'skillSkin'
            -- 共享能量仍可读；无操作权时不能亮着绿色按钮并提示「点 / 可放」。
            if not canPress then
              if n.key == 'skStatus' and stt == 'ready' then n.text = m.spectator and '已就绪' or '队友可放' end
              if n.role == 'skillShape' and type(n.color) == 'number' then
                local alpha = M.parts(n.color)
                n.color = alpha * 16777216 + M.mix(n.color, COL.gray, 0.46) % 16777216
              end
            end
            skillNodes[#skillNodes + 1] = n
          end
        end
      end
    end

    -- ⑧ 表现层特效（view_fx：clear / collide / aura）：scr_* 传事件描述（1-based），view 层建节点。
    local fxNodes = {}
    if FXV and type(effList) == 'table' then
      for i = 1, #effList do
        local e = effList[i]
        if type(e) == 'table' then
          local bdIdx = (tonumber(e.board) == 2) and 2 or 1
          local br = lay.boardRects[bdIdx]
          local board = { cx = br.cx + shake[bdIdx].dx, cy = br.cy + shake[bdIdx].dy,
            cols = br.cols, rows = br.rows, pitch = br.pitch, cell = br.cell }
          local key = tostring(e.key or ('e' .. i)):gsub('[^%w_]', '_')
          local kp = 'fx_' .. key .. '_'
          local nodesE = nil
          if e.kind == 'clear' then
            local rows0 = {}
            for j = 1, #(e.rows or {}) do
              local r1 = math.floor(tonumber(e.rows[j]) or 0)
              if r1 >= 1 then rows0[#rows0 + 1] = r1 - 1 end
            end
            nodesE = FXV.clear { board = board, rows = rows0, t = tonumber(e.t) or 0,
              dur = e.dur, peak = e.peak, keyPrefix = kp }
          elseif e.kind == 'collide' then
            local cells0 = {}
            for j = 1, #(e.cells or {}) do
              local c = e.cells[j]
              local c1 = tonumber(c.col or c[1]) or 0
              local r1 = tonumber(c.row or c[2]) or 0
              if c1 >= 1 and r1 >= 1 then cells0[#cells0 + 1] = { c1 - 1, r1 - 1 } end
            end
            nodesE = FXV.collide { board = board, cells = cells0, t = tonumber(e.t) or 0,
              dur = e.dur, peak = e.peak, keyPrefix = kp }
          elseif e.kind == 'aura' then
            local x, y, R = tonumber(e.x), tonumber(e.y), tonumber(e.R)
            if x == nil or y == nil then
              local tg = nil
              for _, g in ipairs(m.groups) do
                if (e.group == nil or g.id == e.group) and g.board == bdIdx and g.piece then tg = g break end
              end
              if tg then
                local sx, sy, cnt = 0, 0, 0
                for j = 1, #(tg.piece.cells or {}) do
                  local cc = tg.piece.cells[j]
                  local c2 = tonumber(cc.col or cc[1])
                  local r2 = tonumber(cc.row or cc[2])
                  if c2 and r2 then
                    sx = sx + board.cx + (c2 - 1 - (br.cols - 1) / 2) * br.pitch
                    sy = sy + board.cy + ((br.rows - 1) / 2 - (r2 - 1)) * br.pitch
                    cnt = cnt + 1
                  end
                end
                if cnt > 0 then x, y = sx / cnt, sy / cnt end
              end
              if x == nil then x, y = board.cx, board.cy end
            end
            if R == nil then R = math.max(64 * k, math.min(110 * k, 0.36 * br.width)) end
            nodesE = FXV.aura { x = x, y = y, R = R, t = tonumber(e.t) or 0,
              dur = e.dur, peak = e.peak, keyPrefix = kp }
          end
          if nodesE then
            for j = 1, #nodesE do
              local n = nodesE[j]
              n.role = 'fx'
              n.layout = 'fx'
              fxNodes[#fxNodes + 1] = n
            end
          end
        end
      end
    end

    -- ⑨ 盘面 overlay：关注组活动块外框 / 标记瞄准列（层 toast，压在盘格之上）
    local overlayNodes = {}
    if m.follow then
      local g = nil
      for _, gg in ipairs(m.groups) do if gg.id == m.follow then g = gg break end end
      local br0 = g and lay.boardRects[g.board]
      local shk = g and shake[g.board or 1] or { dx = 0, dy = 0 }
      local br = br0 and { cx = br0.cx + shk.dx, cy = br0.cy + shk.dy, cols = br0.cols,
        rows = br0.rows, pitch = br0.pitch, cell = br0.cell } or nil
      local pc = g and g.piece
      if g and br and pc and type(pc.cells) == 'table' and #pc.cells > 0 then
        local cmin, cmax, rmin, rmax
        for j = 1, #pc.cells do
          local cc = pc.cells[j]
          local c2 = tonumber(cc.col or cc[1])
          local r2 = tonumber(cc.row or cc[2])
          if c2 and r2 then
            cmin = math.min(cmin or c2, c2); cmax = math.max(cmax or c2, c2)
            rmin = math.min(rmin or r2, r2); rmax = math.max(rmax or r2, r2)
          end
        end
        if cmin then
          local function cellX(c) return br.cx + (c - 1 - (br.cols - 1) / 2) * br.pitch end
          local function cellY(r) return br.cy + ((br.rows - 1) / 2 - (r - 1)) * br.pitch end
          local x0 = cellX(cmin) - br.cell / 2
          local x1 = cellX(cmax) + br.cell / 2
          local y0 = cellY(rmax) - br.cell / 2
          local y1 = cellY(rmin) + br.cell / 2
          local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
          local ww, hh = x1 - x0, y1 - y0
          local t = math.max(2, 3.0 * k)
          local ocol = M.mix(S.pairColor(g.colorIdx or g.id), COL.ink, 0.14)
          overlayNodes[#overlayNodes + 1] = shape('arenaFollowT', cx, y1 + t / 2, ww + 2 * t, t, ocol, 'rect', M.LAYER.overlay, M.ROLE.follow, 'follow')
          overlayNodes[#overlayNodes + 1] = shape('arenaFollowB', cx, y0 - t / 2, ww + 2 * t, t, ocol, 'rect', M.LAYER.overlay, M.ROLE.follow, 'follow')
          overlayNodes[#overlayNodes + 1] = shape('arenaFollowL', x0 - t / 2, cy, t, hh, ocol, 'rect', M.LAYER.overlay, M.ROLE.follow, 'follow')
          overlayNodes[#overlayNodes + 1] = shape('arenaFollowR', x1 + t / 2, cy, t, hh, ocol, 'rect', M.LAYER.overlay, M.ROLE.follow, 'follow')
        end
      end
    end
    if m.canMark and m.social.markMode then
      local br0 = lay.boardRects[m.myBoard]
      local shk = shake[m.myBoard] or { dx = 0, dy = 0 }
      local br = br0 and { cx = br0.cx + shk.dx, cy = br0.cy + shk.dy, cols = br0.cols,
        rows = br0.rows, pitch = br0.pitch, cell = br0.cell, height = br0.height,
        cells = br0.cells } or nil
      local col = m.social.aimCol
      if br and col >= 1 and col <= br.cols then
        local function cellX(c) return br.cx + (c - 1 - (br.cols - 1) / 2) * br.pitch end
        local x0 = cellX(col) - br.cell / 2
        local x1 = cellX(col) + br.cell / 2
        local t = math.max(2, 2.6 * k)
        local acol = COL.gold
        overlayNodes[#overlayNodes + 1] = shape('arenaAimL', x0 - t / 2, br.cy, t, br.height, acol, 'rect', M.LAYER.overlay, M.ROLE.aim, 'aim')
        overlayNodes[#overlayNodes + 1] = shape('arenaAimR', x1 + t / 2, br.cy, t, br.height, acol, 'rect', M.LAYER.overlay, M.ROLE.aim, 'aim')
        -- 目标落点格轮廓（按盘面算直落行）
        local row = (SOCIAL and SOCIAL.landingRow) and SOCIAL.landingRow(br.cells, br.cols, br.rows, col) or br.rows
        local cy = br.cy + ((br.rows - 1) / 2 - (row - 1)) * br.pitch
        local cx = cellX(col)
        local half = br.cell / 2
        local ac2 = M.mix((myG and S.pairColor(myG.colorIdx or 1)) or COL.gold, COL.white, 0.10)
        overlayNodes[#overlayNodes + 1] = shape('arenaAimT', cx, cy + half + t / 2, br.cell + 2 * t, t, ac2, 'rect', M.LAYER.overlay, M.ROLE.aim, 'aim')
        overlayNodes[#overlayNodes + 1] = shape('arenaAimB', cx, cy - half - t / 2, br.cell + 2 * t, t, ac2, 'rect', M.LAYER.overlay, M.ROLE.aim, 'aim')
        -- 手机 8 键同屏且盘面缩到 0.75 时节点预算只剩 2 个余量：目标格左右已经由
        -- arenaAimL/R 两条整列线标出，短边省略（仍保留整列 + 落点上下括号，PC 原样不动）。
        if not lay.mobile then
          overlayNodes[#overlayNodes + 1] = shape('arenaAimCL', cx - half - t / 2, cy, t, br.cell, ac2, 'rect', M.LAYER.overlay, M.ROLE.aim, 'aim')
          overlayNodes[#overlayNodes + 1] = shape('arenaAimCR', cx + half + t / 2, cy, t, br.cell, ac2, 'rect', M.LAYER.overlay, M.ROLE.aim, 'aim')
        end
      end
    end

    -- ⑦ 社交层（view_social：落点轮廓/来源签 + 情绪 toast + 快捷消息 + 申请下一局 + 提示）
    local socialNodes, socialHits = {}, {}
    if SOCIAL and not SVIEW then
      SVIEW = SOCIAL.new { config = cfg, layers = L, kit = K, copy = COPY }
    end
    if SVIEW then
      local sctx = {
        W = W, H = H, device = device, k = k,
        boardRects = lay.boardRects, myBoard = m.myBoard,
        spectator = m.spectator, markers = m.markers, toasts = m.toasts,
        emoteReady = m.social.emoteReady, markReady = m.social.markReady,
        markMode = m.social.markMode, aimCol = m.social.aimCol,
        next = m.spectator and { applied = m.social.nextApplied, pending = m.social.nextPending, rect = lay.nextRect } or nil,
        hint = o.socialHint or (m.partner and not m.social.markMode and
          (device == 'mobile' and '点灰键提醒搭档 · 点棋盘标记落点 · 按住加速连续下落'
            or '点灰键提醒搭档 · 点棋盘标记落点 · 按住 ↓ 加速 · 数字 1–6 发消息') or nil),
        hover = hover, press = press, focus = focus,
        onHover = onHover, onPress = onPress, onActivate = onActivate,
      }
      socialNodes, socialHits = SVIEW.nodes(sctx)
      if lay.mobile and #socialNodes > 0 then
        -- v6.92 手机社交层重排（不改 view_social 本体）：
        -- 6 颗快捷消息从横排 616 宽收成中央走廊 3×2（左右避开双拇指键簇）；
        -- 提示行从 -345 提到 -155（落在拇指簇上沿与盘底之间的横向空带）；
        -- toast 从 -248 提到 240（盘顶上方，位于队标之下的窄带）。所有坐标都随 k 缩放。
        local chips = SVIEW.chipRects and SVIEW.chipRects(k) or {}
        for i = 1, #chips do
          local col = (i - 1) % 3 + 1
          local row = math.floor((i - 1) / 3) + 1
          local tx = (-104 + (col - 1) * 104) * k
          local ty = ((row == 1) and -300 or -228) * k
          local dx, dy = tx - chips[i].x, ty - chips[i].y
          local pfx = 'socChip' .. i
          for j = 1, #socialNodes do
            local n = socialNodes[j]
            local key = tostring(n.key or '')
            if key == pfx .. 'B' or key == pfx .. 'L' or key == pfx .. 'R'
              or key == pfx .. 'T' or key == 'socChipHit' .. i then
              n.pos = { n.pos[1] + dx, n.pos[2] + dy }
            end
          end
          for j = 1, #socialHits do
            local sh = socialHits[j]
            if sh and sh.key == 'socChipHit' .. i then
              sh.x, sh.y = sh.x + dx, sh.y + dy
            end
          end
        end
        for j = 1, #socialNodes do
          local n = socialNodes[j]
          local key = tostring(n.key or '')
          if key == 'socHintT' then
            n.pos = { n.pos[1], -155 * k }
          elseif key:match('^socToast%d') then
            n.pos = { n.pos[1], n.pos[2] + (240 - (-248)) * k }
          end
        end
      end
    end

    -- ⑩ 合并：先视觉体，再单人预览/技能/特效/overlay，再 pad，再社交，最后所有 hit
    --    （层序最终由 layer 语义排序；这里保持「hit 在节点表尾部」的既有契约）
    for i = 1, #previewNodes do out[#out + 1] = previewNodes[i] end
    for i = 1, #skillNodes do out[#out + 1] = skillNodes[i] end
    for i = 1, #fxNodes do out[#out + 1] = fxNodes[i] end
    for i = 1, #overlayNodes do out[#out + 1] = overlayNodes[i] end
    for i = 1, #padNodes do out[#out + 1] = padNodes[i] end
    for i = 1, #cardHits do out[#out + 1] = cardHits[i] end
    for i = 1, #padHitList do out[#out + 1] = padHitList[i] end
    if markBtnNode then out[#out + 1] = markBtnNode end
    out[#out + 1] = leaveHit

    -- 盘面列热区（仅参与者自己的盘；标记落点用；列宽=格距 < MIN_W 属板列特例，lint 豁免）
    local markColHits = {}
    if m.canMark then
      local br = lay.boardRects[m.myBoard]
      if br then
        for col = 1, br.cols do
          local cx = br.cx + (col - 1 - (br.cols - 1) / 2) * br.pitch
          local hid = M.HIT.MARKCOL_PREFIX .. col
          local node = bindHit({
            key = 'arenaMarkHitC' .. col, name = 'arenaMarkHitC' .. col, role = M.ROLE.markCol,
            layer = M.LAYER.hit, tpl = 'hit', pos = { cx, br.cy }, size = { br.pitch, br.height },
          }, hid, { click = true })
          node.__meta = { action = 'markCol', col = col }
          markColHits[#markColHits + 1] = node
        end
      end
    end
    for i = 1, #socialNodes do out[#out + 1] = socialNodes[i] end
    for i = 1, #markColHits do out[#out + 1] = markColHits[i] end

    -- ⑨ 热区摘要（按节点序）
    local function metaOf(node, base)
      local h = { id = node.hitId, key = node.key, x = node.pos[1], y = node.pos[2],
        w = node.size[1], h = node.size[2], enabled = node.hitEnabled ~= false, role = node.role }
      if node.__meta then for kk, vv in pairs(node.__meta) do h[kk] = vv end end
      return h
    end
    -- 把视觉节点也收集 hits 顺序与节点序一致：直接扫描 out 收集 hit 节点更稳
    hits = {}
    for i = 1, #out do
      local n = out[i]
      if n.tpl == 'hit' and n.hitId then
        hits[#hits + 1] = metaOf(n)
      end
    end
    -- 社交层自带的 hits 摘要（若 SVIEW 返回了命中元数据）合并（按 hitId 去重、保持节点序）
    local seen = {}
    for i = 1, #hits do seen[hits[i].id] = true end
    for i = 1, #socialHits do
      local sh = socialHits[i]
      if sh and sh.id and not seen[sh.id] then
        seen[sh.id] = true
        hits[#hits + 1] = sh
      end
    end
    return out, hits
  end

  -- ===== 自检（屏级；预算 900）=====
  S.lint = function(nodes, o)
    o = o or {}
    local cv = o.canvas or {}
    local W = tonumber(o.W or cv.W or cv[1]) or 1600
    local H = tonumber(o.H or cv.H or cv[2]) or 900
    local k = math.min(W / M.BASE.W, H / M.BASE.H)
    if k < M.BASE.KMIN then k = M.BASE.KMIN elseif k > M.BASE.KMAX then k = M.BASE.KMAX end
    local minW, minH = KITV.minW * k, KITV.minH * k
    local issues = {}
    local list = nodes or {}
    local function add(code, key, msg) issues[#issues + 1] = { code = code, key = key, msg = msg } end
    local budget = o.budget or M.BUDGET.screen or 760
    if #list > budget then add('A_BUDGET', '-', string.format('节点数 %d > 预算 %d', #list, budget)) end
    local hits, seenKeys, seenHits = {}, {}, {}
    -- fx（消行闪白/碰撞/光环）与 ghost 等压盘节点允许覆盖盘面；棋盘格/网格/投影之间仍互相审计。
    local overlayRoles = { marker = true, markerTag = true, followOutline = true, aim = true, fx = true }
    -- 红色只允许出现在「游戏语义色」：队色外框/组色条/方块（含预览里的 Z 块与投影）。
    local redAllow = { boardFrame = true, cardStrip = true, block = true,
      nextCell = true, holdCell = true, ghost = true }
    local layerSet = (L and L.L) or {}
    for i = 1, #list do
      local n = list[i]
      local key = tostring(n.key or ('#' .. i))
      if seenKeys[key] then add('A_DUP_KEY', key, 'key 重复') end
      seenKeys[key] = true
      if n.layer == nil or (layerSet[n.layer] == nil and (not L or L.order)) then
        -- 层名必须存在（L.order 会 error；用 pcall 判）
        if L and L.order then
          local ok = pcall(L.order, n.layer or '')
          if not ok then add('A_LAYER', key, '未知层 ' .. tostring(n.layer)) end
        end
      end
      if n.role == nil then add('A_ROLE', key, '缺 role') end
      if n.tpl == 'hit' then
        hits[#hits + 1] = n
        if n.hitId == nil or n.hitId == '' then add('A_HIT_ID', key, '热区缺 hitId') end
        if seenHits[n.hitId] then add('A_HIT_DUP', key, 'hitId 重复 ' .. tostring(n.hitId)) end
        seenHits[n.hitId] = true
        local sz = n.size or {}
        local w, h = sz[1] or 0, sz[2] or 0
        local isMarkCol = (n.role == M.ROLE.markCol)
        if h + 0.01 < minH then add('A_HIT_SIZE', key, string.format('热区高 %.1f < 下限 %.1f', h, minH)) end
        if not isMarkCol and w + 0.01 < minW then add('A_HIT_SIZE', key, string.format('热区宽 %.1f < 下限 %.1f', w, minW)) end
        local rx0, ry0, rx1, ry1 = M.rect(n)
        if rx0 < -W / 2 - 0.5 or rx1 > W / 2 + 0.5 or ry0 < -H / 2 - 0.5 or ry1 > H / 2 + 0.5 then
          add('A_HIT_BOUNDS', key, '热区超出画布')
        end
      elseif n.text and n.text ~= '' then
        local font = n.font or 16
        local w = (n.size and n.size[1]) or 0
        local h = (n.size and n.size[2]) or 0
        local needH, best = M.textNeed(n.text, font, w)
        if w > 0 and best > w + 0.01 then add('A_TEXT_W', key, string.format('单行超宽：需 %.1f > 框宽 %.1f', best, w)) end
        if h > 0 and needH > h + 0.01 then add('A_TEXT_H', key, string.format('文字框高不够：需 %.1f > %.1f', needH, h)) end
        if n.fcolor ~= nil and M.isRed(n.fcolor) then add('A_RED', key, '红字') end
      end
      if n.color ~= nil and M.isRed(n.color) and not redAllow[n.role or ''] then
        -- 允许团队色外框/组色条；其余红色形状报红（用户：不要红色块）
        add('A_RED', key, '红色形状 role=' .. tostring(n.role))
      end
    end
    for i = 1, #hits do for j = i + 1, #hits do
      if M.overlap(hits[i], hits[j]) > 0 then
        add('A_HIT_OVERLAP', hits[i].key .. ' x ' .. hits[j].key, '热区重叠')
      end
    end end
    -- 非容器、非热区、不同 layout 的可见节点不得重叠（overlay 允许压在盘格上）
    local vis = {}
    for i = 1, #list do
      local n = list[i]
      if n.tpl ~= 'hit' and not n.container and n.layout ~= nil then vis[#vis + 1] = n end
    end
    for i = 1, #vis do
      for j = i + 1, #vis do
        local a, b = vis[i], vis[j]
        if a.layout ~= b.layout and not overlayRoles[a.role or ''] and not overlayRoles[b.role or ''] then
          if M.overlap(a, b) > 0 then
            add('A_LAYOUT_OVERLAP', tostring(a.key) .. ' x ' .. tostring(b.key), '不同 layout 的非容器节点重叠')
          end
        end
      end
    end
    return issues
  end

  return S
end

return M
