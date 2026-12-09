--[[==========================================================================
 tetris/view_lobby.lua —— 多人开局大厅四屏的**纯描述**（frame → node 数组）
 ----------------------------------------------------------------------------
 只回答一个问题：「大厅当前这一帧，在哪个矩形/圆里画什么颜色、写哪几个字」。
 不创建控件、不读引擎时间、不 require 任何 tetris 模块（config / layers / kit 由 spec 注入）。
 契约：Lua 5.3；不 print；不调用引擎 API；chunk 顶层只有表与函数；return M。

 ----------------------------------------------------------------------------
 一、四个阶段屏（设计真源 = docs/multiplayer-rules-v1.md §14；数据真源 = core_seatwire）
   VOTE(1) → SEAT(2) → READY(3) → COUNT(4) → PLAY(5)
   · VOTE   两张模式卡（合作 vs AI / 分组对抗）+ 实时票数(5/8) + 剩余秒（15s）
   · SEAT   4 对 × 2 槽（★旋转手 / ▲行动手）；合作 = 四条对行，对抗 = 蓝红两列各两对；
            空格显示「★ 空」；自己那一槽多一圈对色高亮框；底部一条「观战席」
   · READY  按对列「★ 3号 · 旋转手 √　▲ 4号 · 行动手 ×」（逐人就绪位）+ 三态徽章；本局对数行
   · COUNT  大数字 3/2/1 + 环形进度 + 模式/分组摘要
   PLAY 或 stage=0（未开局）⇒ **返回空表**（不进大厅就不画大厅）。

   **四屏共用同一张奶油卡**（M.FRAME + S.cardFrame 一次实现）：卡底 THEME.card、
   描边 THEME.bezel、顶部描金条 + 标题下描金线 THEME.gold/goldDeep。四屏只换「卡内正文」
   与标题/眉标文案；不是四份手抄布局（这是本卡最容易走偏的地方）。

 ----------------------------------------------------------------------------
 二、数据：只吃 core_seatwire.decode(frame) 的结果，不自己解位域
   本模块**不能 require** core_seatwire（assemble.mjs 的 A3 判据：内联模块里出现 require 调用直接报错），
   所以两份东西在这里本地复刻，并且都要在 L0 测试里与真模块对拍：
     · 阶段号 M.STAGE（= seatwire.M.STAGE 的逐值副本）
     · 槽序 → 座位分配（= seatwire.M.assignFor 的逐行同口径：slot1=对1旋转手、slot2=对1行动手…）
   槽序是项目踩过四次「同一条规则两份实现」的地方 ⇒ 测试用 assignFor 对拍 8 名玩家 × 多帧，
   任何一次漂移都会报红。me 的 team **原样透传**调用方给的 teamOfPair（与 assignFor 完全一致）；
   pairs[i].team 才是「画版式用的队伍归属」，对抗模式缺省按设计 §14.2 ② 前两对蓝 / 后两对红。

   left（剩余秒）按本地时间校正：left - max(0, now - recvAt)，clamp >= 0；
   服务端倒计时 1Hz 且**不进 version**（multiplayer-server-data §4.3）⇒ 屏上必须自己走表。

 ----------------------------------------------------------------------------
 三、文案：单一来源 config.COPY.lobby（58 条键），模块 M.TEXT 只做缺键兜底
   所有字符串走 S.copy('lobby…')：先查注入的 config.COPY，缺键才用 M.TEXT。
   M.COPY_KEY 把语义位映射到点路径；测试逐条断言 ① config 覆盖全部 58 条、② M.TEXT 也覆盖、
   ③ deepCopy(config) 改文案后重建实例 ⇒ 输出逐字跟着变、④ 注入全 ASCII 后一个汉字都不剩。

 ----------------------------------------------------------------------------
 四、颜色红线（用户 2026-12-07 裁决）
   不许用红框/红描边当反馈。大厅里**没有**离线/顶死数据 ⇒ **一条红字都不画**；
   红**形状**只允许出现在队伍身份标识上：对抗座位屏的「队伍小标题底」与「8px 色条」
   （颜色取 config.COL_RED / COL_BLUE，不另造色）。M.redAudit(nodes, whitelist) 是这条红线的
   可执行判据：扫 text/fcolor 与 rect/fill **两条通道**（只扫一条等于没设防，见 view_settle 的教训），
   白名单只给 mpSeatTeamBar*；测试既断言真实四屏 0 违规，也断言「种一个红框进去必被抓到」。

 ----------------------------------------------------------------------------
 五、v1.1（2026-12-09 真机打回：P2/P3/P5/P6/P7/P8）改了什么
   · P5 自己槽高亮由「更大一颗实心胶囊」改成 4 条**对色描边条**，几何完全落在槽胶囊外侧。
     根因：高亮是**条件节点**（玩家坐进槽那一帧才出现），render 只增量创建、不重排已存在控件，
     引擎 z 序按创建时间 ⇒ 后创建的高亮胶囊压住早建好的槽底/槽文字，整颗盖住（真机图一）。
     描边条与槽底/文字**零重叠** ⇒ 与 z 序无关（L0 有 mock 平台两阶段 apply 回归）。
   · P3 逐人就绪：READY 每对一行、左右两列分别是旋转手/行动手的「玩家号 + √/×」；
     徽章三态（未准备/一人已备/已准备），自己那一行改第一人称（我准备好了/取消准备）；
     观战者不画可点徽章。model 增 me.slot / me.ready / readyPersons / pairs[i].rotReady 等。
   · P6 可操作性视觉：本局对数外的对行整行灰掉 + 槽内「本局不开放」；已占槽=对色淡底+号码、
     空槽=灰底+「空」；无可分配空槽时「随机分配」灰掉并写「无空槽」；
     **禁用项一律不响应 hover/press、不画选中框**（state 走 NORMAL）。
   · P2/P7/P8 说明：SEAT 底部一条键位帮助（★旋转手 W/G/Z ｜ ▲行动手 ←→/↓/X），
     底注改「点空槽认领位置 · 自己的槽不能改 · 随机分配兜底」；
     规则结果 modeNote（平票→合作 / 人数不足 4 人→合作 / 多数决）追加在 SEAT/READY/COUNT 眉标，
     COUNT 还追加在模式摘要行。VOTE 屏 players<4 时对抗卡灰掉 + 「需 4 人」（model.pvpEnabled）。

 六、几何：设计单位 1280×720 板，卡 960×560，k = clamp(min(W/1280, H/720), 1, 2)
   1600×900 / 1280×720 / 2100×900 三画布都装得下（k=1.25 / 1 / 1.25）。
   节点带两个测试用字段（render 不读，纯判据）：
     layout    最小版面单元 id —— 同一 layout 内 pill 与字**允许重叠**（字压在胶囊上）；
               不同 layout 的两个非容器节点**必须零重叠**（V.overlap == 0）。
     container 卡底/行底/队头底这类「底」节点，是容器，不参与两两重叠判据。
   节点预算：每屏 ≤ 130（实测 VOTE 45–49 / SEAT 合作 73、对抗 89 / READY ~63 / COUNT 22）。

 坐标口径：**画布中心原点、y 向上**（与 view_* / mp_common 一致）。
 层：卡骨架 panel(50) → 卡内内容 card(60)。**不用 wash**（wash=10 在 hud 之下；
 view_settle 踩过「遮罩用 wash 罩不住对局屏」，大厅虽然是整屏唯一层，也统一走 panel 当底）。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.2-lobby'

-- ===== 阶段号（= core_seatwire.M.STAGE 的逐值副本；测试对拍，别在这里改单边）=====
-- v1.1：seatwire 扩到 7 段（PLAY=对局屏准备闸、RUN=正式开打、SETTLE=结算）。大厅只画 1–4；
-- 5 以上 screen() 返回空表（大厅屏收起，交给对局屏/结算屏）。
M.STAGE = { NONE = 0, VOTE = 1, SEAT = 2, READY = 3, COUNT = 4, PLAY = 5, RUN = 6, SETTLE = 7 }
M.STAGE_NAME = { [0] = 'NONE', 'VOTE', 'SEAT', 'READY', 'COUNT', 'PLAY', 'RUN', 'SETTLE' }
-- v1.2（2026-12-09 用户裁决「1v1 是最自然形态」）：对抗 2 人即可（1v1）；3 人凑不齐两队仍强制合作。
-- = core_seatwire.M.MIN_PVP_PLAYERS / M.FORCED_COOP_ODD 的逐值副本，测试对拍。
M.MIN_PVP_PLAYERS = 2
M.FORCED_COOP_ODD = 3
-- 阶段 → 文案槽名（COPY_KEY 的二级键）
M.STAGE_KEY = { [1] = 'vote', [2] = 'seat', [3] = 'ready', [4] = 'count' }
M.STAGE_ORDER = { 'vote', 'seat', 'ready', 'count' }

-- ===== 语义层（数字只在 view_layers 里出现一次）=====
M.LAYER = { card = 'panel', shape = 'card', text = 'card', hit = 'touch' }

-- ===== 节点角色（将来接热区/交互时按 role 找，不靠 key 命名约定）=====
M.ROLE = {
  card = 'card', title = 'title', eyebrow = 'eyebrow', rule = 'rule', hint = 'hint',
  modeCard = 'modeCard', modeName = 'modeName', modeDesc = 'modeDesc', votes = 'votes',
  voteBar = 'voteBar', mine = 'mine', time = 'time',
  seatRow = 'seatRow', seatChip = 'seatChip', seatSlot = 'seatSlot', seatStatus = 'seatStatus',
  seatTeam = 'seatTeam', seatSpec = 'seatSpec', seatFill = 'seatFill',
  readyRow = 'readyRow', readyChip = 'readyChip', readyRole = 'readyRole', readyBadge = 'readyBadge',
  countRing = 'countRing', countDigit = 'countDigit', countSub = 'countSub', countSum = 'countSum',
  -- T10c 交互层：热区 / 选中描边 / 随机分配按钮
  hit = 'hit', hitRim = 'hitRim', randomBtn = 'randomBtn',
}

-- ===== 卡与字号（**设计单位**；改版面只改这几张表）=====
M.CARD = { W = 960, H = 560, R = 26, BASE_W = 1280, BASE_H = 720, KMIN = 1, KMAX = 2 }
-- 字号下限：引擎小字号会静默回落（view_skill/view_pair 的教训）。pc 12 / mobile 13。
M.FONT_MIN = { pc = 12, mobile = 13 }
M.FONT = {
  title = 38, eyebrow = 15, hint = 18,
  modeName = 30, modeDesc = 15, votes = 26, time = 22,
  chip = 16, slot = 15, stat = 15, team = 16, fill = 16, spec = 15, rand = 17,
  role = 16, badge = 14, help = 14,
  digit = 120, sub = 20, sum = 17,
}

-- 卡骨架（共用卡的所有 y 只在这里出现一次）
M.FRAME = {
  topBarY = 271, topBarW = 880, topBarH = 8,
  rimT = 278.5, rimB = -278.5, rimL = -478.5, rimR = 478.5, rimW = 954, rimH = 554, rimT2 = 3,
  titleY = 226, eyebrowY = 176, ruleY = 146, ruleW = 820,
  footY = -232,
}

-- VOTE 屏（两张模式卡 + 倒计时胶囊）
M.VOTE = {
  cardX = { -210, 210 }, cardY = 18, cardW = 396, cardH = 248, cardR = 20,
  accentY = 126, accentW = 300, accentH = 8,
  nameY = 90, nameW = 340, descY = 48, countY = 4,
  barY = -36, barW = 300, barH = 10,
  mineY = -78, mineW = 168, mineH = 30,
  timeY = -148, timeW = 220, timeH = 40,
}

-- SEAT 屏（合作四条对行 / 对抗蓝红两列；槽序 0=旋转手 1=行动手）
-- v1.1：行高 62→58、pitch 76→70 —— 为底部键位帮助行（helpY）腾出 37 设计 px 的空带
--（合作 4 行原来压到 -155，观战条顶 -166，中间没有能放一条 14 号字的带）。
M.SEAT = {
  rowY = { 110, 40, -30, -100 }, rowH = 58, rowW = 830,
  helpY = -147,          -- 键位帮助行（P2/P8：「告诉玩家用什么键位」）；观战者不画
  chipW = 88, chipH = 38, slotW = 240, slotH = 38, ownPad = 16, ownH = 12,
  chipX = -346, chipW = 88, chipH = 38,
  slotX = { -170, 82 }, slotW = 240, slotH = 38, ownPad = 16, ownH = 12,
  statX = 302, statW = 176,
  colX = { -215, 215 }, colHeadY = 118, colHeadH = 34, colRowW = 420,
  colRowY = { 64, -14 }, colChipX = -167, colChipW = 76,
  colSlotX = { -44, 116 }, colSlotW = 150,
  fillY = -110, specY = -186, specH = 40,
  -- T10c 随机分配：**底部提示行右侧**（不是观战条里）——合作座位屏 row4 底 = -155、
  -- 观战条顶 = -166，中间没有能放按钮的空带（2026-12-08 实测 77 节点几何）。
  -- 提示行 y=-232（-249..-215），按钮 230×34 ⇒ 与 row4（-155）净距 60。
  randX = 295, randY = -232, randW = 230, randH = 34,
}

-- READY 屏（按对列角色 + 就绪徽章）
M.READY = {
  rowY = { 104, 28, -48, -124 }, rowH = 62, rowW = 830,
  chipX = -346, chipW = 88, chipH = 38,
  roleX = { -167, 97 }, roleW = 250,
  badgeX = 315, badgeW = 150, badgeH = 32,
}

-- COUNT 屏（大数字 + 环形进度 + 摘要）
M.COUNT = { ringY = 10, ringD = 250, digitY = 10, subY = -142, sumY = -182 }

-- 观战者：不显示操作提示（设计 v7 §5.4）。调用方据此可整行不画键位提示。
M.SPECTATOR = { hideHints = true }

-- ===== T10c 交互层：hitId 词表 + 三态 =====
-- hitId 是**唯一**的交互寻址口径：view 出热区时打它，调用方（scr_lobby）拿它分发动作。
-- 规则：只由「语义 + 下标」组成，**不含版本/时间/反制计数** —— 控件只在首次创建时注册监听
-- （render.create 只在建的当下读 n.cursor/n.on），带版本会让同一个语义项换 key ⇒ 监听丢失。
M.HIT = {
  VOTE = 'vote',        -- vote.coop / vote.pvp
  SEAT = 'seat',        -- seat.<1..8>（槽序，奇数=旋转手）
  READY = 'ready',      -- ready.<1..4>（对号）
  RANDOM = 'seat.random',
  MIN_W = 96, MIN_H = 56,   -- 命中区下限（照 config.NUM.UI_KIT 的口径；config 给了就用 config 的）
  PAD_MAX = 12,             -- 热区相对视觉的最大外扩（设计 px）；实际还会被邻居间隙夹住
  PRESS_DY = 4,             -- 按下态下沉（照 NUM.UI_KIT.PRESS_DY）
}

M.ID = {
  vote = function(i) return 'vote.' .. ((tonumber(i) == 2) and 'pvp' or 'coop') end,
  seat = function(i) return 'seat.' .. math.floor(tonumber(i) or 0) end,
  ready = function(i) return 'ready.' .. math.floor(tonumber(i) or 0) end,
  random = 'seat.random',
}

-- 反向解析：'seat.3' → 'seat', 3；'vote.pvp' → 'vote', 1（0=合作 1=对抗）；认不出返回 nil
M.parseId = function(id)
  local s = tostring(id or '')
  local a, b = s:match('^(%a+)%.(.+)$')
  if a == 'vote' then
    if b == 'coop' then return 'vote', 0 end
    if b == 'pvp' then return 'vote', 1 end
    return nil
  end
  if a == 'seat' then
    if b == 'random' then return 'random', 0 end
    local n = tonumber(b)
    if n then return 'seat', math.floor(n) end
  end
  if a == 'ready' then
    local n = tonumber(b)
    if n then return 'ready', math.floor(n) end
  end
  return nil
end

-- 三态优先级：按下 > 悬停 > 选中（键盘/手柄焦点）> 常态。
-- 为什么选中与悬停分开：PC 用鼠标时两者都在，手指上没有悬停只有按下 —— 合成一个会
-- 让「键盘选了 A、鼠标扫过 B」时 B 抢走 A 的高亮。
M.STATE = { PRESS = 'press', HOVER = 'hover', FOCUS = 'focus', NORMAL = 'normal' }

-- ===== 文案键名契约（语义位 → config.COPY 的点路径）=====
M.COPY_KEY = {
  title = {
    vote = 'lobby.title.vote', seat = 'lobby.title.seat',
    ready = 'lobby.title.ready', count = 'lobby.title.count',
  },
  eyebrow = {
    vote = 'lobby.eyebrow.vote', seat = 'lobby.eyebrow.seat',
    ready = 'lobby.eyebrow.ready', count = 'lobby.eyebrow.count',
  },
  mode = {
    coop = 'lobby.mode.coop', coopDesc = 'lobby.mode.coopDesc',
    pvp = 'lobby.mode.pvp', pvpDesc = 'lobby.mode.pvpDesc',
  },
  vote = {
    countFmt = 'lobby.vote.countFmt', leftFmt = 'lobby.vote.leftFmt',
    hint = 'lobby.vote.hint', mine = 'lobby.vote.mine',
    need4 = 'lobby.vote.need4',              -- players<4 时对抗卡上的「需 4 人」
  },
  seat = {
    hint = 'lobby.seat.hint', specHint = 'lobby.seat.specHint',
    specSeat = 'lobby.seat.specSeat',
    rotFmt = 'lobby.seat.rotFmt', actFmt = 'lobby.seat.actFmt',
    emptyRot = 'lobby.seat.emptyRot', emptyAct = 'lobby.seat.emptyAct',
    fillFmt = 'lobby.seat.fillFmt',
    randomBtn = 'lobby.seat.randomBtn', randomNone = 'lobby.seat.randomNone',
    help = 'lobby.seat.help',                -- 底部键位帮助（★旋转手/▲行动手）
    closed = 'lobby.seat.closed',            -- 本局对数外的对槽：「本局不开放」
    roleRot = 'lobby.seat.roleRot', roleAct = 'lobby.seat.roleAct',
    pairFull = 'lobby.seat.pairFull', pairWait = 'lobby.seat.pairWait',
  },
  ready = {
    allFmt = 'lobby.ready.allFmt', hint = 'lobby.ready.hint',
    rotFmt = 'lobby.ready.rotFmt', actFmt = 'lobby.ready.actFmt',
    empty = 'lobby.ready.empty', yes = 'lobby.ready.yes', no = 'lobby.ready.no',
    oneReady = 'lobby.ready.oneReady',       -- 徽章三态：只有一人已备
    selfReady = 'lobby.ready.selfReady',     -- 自己那一行：我准备好了
    selfCancel = 'lobby.ready.selfCancel',   -- 自己那一行：取消准备
    markOk = 'lobby.ready.markOk',           -- 逐人状态勾（√）
    markNo = 'lobby.ready.markNo',           -- 逐人状态叉（×）
  },
  modeNote = {
    tie = 'lobby.modeNote.tie',              -- 平票 · 按合作开局
    forcedCoop = 'lobby.modeNote.forcedCoop',-- 人数不足 4 人 · 本局按合作
    majorityCoop = 'lobby.modeNote.majorityCoop',
    majorityPvp = 'lobby.modeNote.majorityPvp',
  },
  count = {
    subFmt = 'lobby.count.subFmt', hint = 'lobby.count.hint',
    summaryCoop = 'lobby.count.summaryCoop', summaryPvp = 'lobby.count.summaryPvp',
  },
  team = { blue = 'lobby.team.blue', red = 'lobby.team.red' },
  spectator = 'lobby.spectator',
  meFmt = 'lobby.meFmt',
  seatFmt = 'lobby.seatFmt',
}

-- ===== 缺省文案（**只在 config.COPY.lobby 缺键时兜底**；改文案只改 config）=====
-- 新增一条文案的正确做法：先在 config.COPY.lobby 加，再来这里补一条同路径兜底，
-- 然后 M.COPY_KEY 里挂上点路径（测试 ①② 会逐条检查三方对齐）。
M.TEXT = {
  lobby = {
    title = { vote = '选择玩法', seat = '选择位置', ready = '等待准备', count = '即将开始' },
    eyebrow = {
      vote = '大厅 · 第 1 步 / 4', seat = '大厅 · 第 2 步 / 4',
      ready = '大厅 · 第 3 步 / 4', count = '大厅 · 第 4 步 / 4',
    },
    mode = {
      coop = '合作 vs AI', coopDesc = '玩家共守一塔 · 落单者观战',
      pvp = '分组对抗', pvpDesc = '蓝红两队各一块盘 · 队伍人数须为偶数',
    },
    vote = {
      countFmt = '%d/%d 票', leftFmt = '还剩 %d 秒',
      hint = '点模式卡投票 · 20 秒后按多数决开局', mine = '你的选择',
      need4 = '需 4 人',
    },
    seat = {
      hint = '点空槽认领位置 · 自己的槽不能改 · 随机分配兜底',
      specHint = '观战席 · 观战者不占对槽', specSeat = '观战席',
      rotFmt = '★ %d号', actFmt = '▲ %d号',
      emptyRot = '★ 空', emptyAct = '▲ 空',
      fillFmt = '已就位 %d/%d 对',
      randomBtn = '随机分配', randomNone = '无空槽',
      help = '★=旋转手：W 旋转 · G 暂存 · Z 技能 ｜ ▲=行动手：←→ 移动 · ↓ 软降 · X 直落',
      closed = '本局不开放',
      roleRot = '旋转手', roleAct = '行动手',
      pairFull = '两人齐', pairWait = '待补位',
    },
    ready = {
      allFmt = '%d/%d 对已准备',
      hint = '点「我准备好了」· 一对两人都准备才算该对就绪 · 全员就绪后 3 秒开局',
      rotFmt = '★ %d号 · 旋转手', actFmt = '▲ %d号 · 行动手',
      empty = '等待补位', yes = '已准备', no = '未准备',
      oneReady = '一人已备',
      selfReady = '我准备好了', selfCancel = '取消准备',
      markOk = '√', markNo = '×',
    },
    modeNote = {
      tie = '平票 · 按合作开局',
      forcedCoop = '人数不足 4 人 · 本局按合作',
      majorityCoop = '多数决 · 合作',
      majorityPvp = '多数决 · 对抗',
    },
    count = {
      subFmt = '%d 秒后开局', hint = '倒计时结束 · 自动进入对局',
      summaryCoop = '合作 vs AI · %d 对 %d 人', summaryPvp = '分组对抗 · 蓝队 %d 对 / 红队 %d 对',
    },
    team = { blue = '蓝队', red = '红队' },
    spectator = '观战中 · 只能看，不能操作',
    meFmt = '你的位置：%s',
    seatFmt = '对 %d · %s',
  },
}

-- ===== 颜色通道工具（ARGB 有符号 32 位；与 view_node.unpack / view_settle.parts 同口径）=====
M.parts = function(c)
  local v = c or 0
  if v < 0 then v = v + 4294967296 end
  return (v // 16777216) % 256, (v // 65536) % 256, (v // 256) % 256, v % 256
end

-- 两色混合（k=0 → c1，k=1 → c2）；产物 alpha 恒 255（真机半透明不可靠，见 config v5.42）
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

-- 「饱和红」判据（颜色红线的**唯一**定义）：r 高且明显压过 g/b。
-- 刻意排除樱粉 D_PETAL(255,168,200)（r-g=87）与橙 COL_ORANGE(245,160,60)（r-g=85）——
-- 它们是模式色/对色，不是用户在 2026-12-07 否掉的「红框」。实测 COL_RED(240,80,90) 命中。
M.isRed = function(c)
  local _, r, g, b = M.parts(c)
  return r >= 180 and (r - g) >= 100 and (r - b) >= 80
end

-- 相对亮度（0..255 加权）。只服务一条判据：「三态两两可辨」要有可执行口径，不做色彩科学。
M.lum = function(c)
  local _, r, g, b = M.parts(c)
  return 0.299 * r + 0.587 * g + 0.114 * b
end

-- 红色守卫：扫**两条通道**（红字 + 红形状）。shapeAllow 是前缀白名单（队伍身份标识）。
M.redAudit = function(nodes, shapeAllow)
  local bad = {}
  local allow = shapeAllow or {}
  local function allowed(key)
    for i = 1, #allow do
      if tostring(key):sub(1, #allow[i]) == allow[i] then return true end
    end
    return false
  end
  for i = 1, #(nodes or {}) do
    local n = nodes[i]
    if n.text and n.text ~= '' and n.fcolor ~= nil and M.isRed(n.fcolor) then
      bad[#bad + 1] = { key = n.key, kind = 'text' }
    end
    if n.color ~= nil and M.isRed(n.color) and not allowed(n.key) then
      bad[#bad + 1] = { key = n.key, kind = 'shape' }
    end
  end
  return bad
end

-- ===== 点路径工具（纯函数，测试直接调）=====
M.resolve = function(copy, path)
  local cur = copy
  if type(path) ~= 'string' then return nil end
  for part in string.gmatch(path, '[^.]+') do
    if type(cur) ~= 'table' then return nil end
    cur = cur[part]
  end
  return cur
end

-- 收集一张表的全部字符串叶子 → { ['a.b.c'] = value }（测试核对契约覆盖）
M.leaves = function(tbl, prefix, out)
  out = out or {}
  if type(tbl) ~= 'table' then return out end
  for k, v in pairs(tbl) do
    local key = (prefix and (prefix .. '.') or '') .. tostring(k)
    if type(v) == 'table' then
      M.leaves(v, key, out)
    else
      out[key] = v
    end
  end
  return out
end

-- ===== 版式签名（按 key 前缀归并，用来断言四屏**节点集合**不同，不是比文案）=====
M.SIG_KEYS = {
  'mpLobbyCard', 'mpLobbyRim', 'mpLobbyTopBar', 'mpLobbyTitle', 'mpLobbyEyebrow',
  'mpLobbyRule', 'mpLobbyFoot',
  'mpVoteCard', 'mpVoteAccent', 'mpVoteName', 'mpVoteDesc', 'mpVoteCount',
  'mpVoteTrack', 'mpVoteFill', 'mpVoteMine', 'mpVoteTime',
  'mpSeatRow', 'mpSeatChip', 'mpSeatOwnRim', 'mpSeatOwn', 'mpSeatS', 'mpSeatStat', 'mpSeatHelp',
  'mpSeatTeamHead', 'mpSeatTeamBar', 'mpSeatTeamName', 'mpSeatColRow', 'mpSeatFill', 'mpSeatSpec',
  'mpReadyRow', 'mpReadyChip', 'mpReadyRoleA', 'mpReadyRoleB', 'mpReadyBadge',
  'mpCountRing', 'mpCountDigit', 'mpCountSub', 'mpCountSum',
  'mpHit', 'mpHitRim', 'mpSeatRand',
}

M.signature = function(nodes)
  local seen, list = {}, {}
  for i = 1, #(nodes or {}) do
    local k = tostring(nodes[i].key or '')
    local hit
    for j = 1, #M.SIG_KEYS do
      local pre = M.SIG_KEYS[j]
      if k:sub(1, #pre) == pre and (hit == nil or #pre > #hit) then hit = pre end
    end
    if hit == nil then hit = (k:gsub('%d+$', '')) end
    if not seen[hit] then seen[hit] = true list[#list + 1] = hit end
  end
  table.sort(list)
  return list
end

M.new = function(spec)
  spec = spec or {}
  local cfg = spec.config or {}
  local L = spec.layers
  local K = spec.kit              -- view_kit 实例（可选；给了就复用它造文字节点）
  local COPY = spec.copy or (cfg.COPY) or {}

  if L and L.order then
    for _, name in pairs(M.LAYER) do L.order(name) end
  end
  local function layerOf(name)
    if L and L.order then return L.order(name) end
    return 50
  end

  local S = {}
  S.order = function(name) return layerOf(name or M.LAYER.shape) end
  S.resolve = M.resolve
  S.leaves = M.leaves

  local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
  S.C = C
  local function clamp01(x)
    x = tonumber(x) or 0
    if x < 0 then return 0 elseif x > 1 then return 1 end
    return x
  end
  S.clamp01 = clamp01
  S.mix = M.mix

  -- ===== 配色（全部来自注入的 config；缺项给同语汇兜底）=====
  local TH = cfg.THEME or {}
  local MT = cfg.MODE_THEME or {}
  local coopAccent = (MT.coop and MT.coop.accent) or C(255, 143, 216, 240)
  local pvpAccent = (MT.pvp and MT.pvp.accent) or C(255, 255, 168, 200)
  S.COLOR = {
    card = TH.card or C(255, 255, 255, 255),
    bezel = TH.bezel or C(255, 226, 213, 184),
    gold = TH.gold or C(255, 232, 200, 138),
    goldDeep = TH.goldDeep or C(255, 185, 138, 60),
    edge = TH.cardEdge or C(255, 231, 213, 174),
    ink = TH.textMain or C(255, 62, 74, 99),
    sub = TH.textSub or C(255, 74, 84, 100),
    dim = TH.textDim or C(255, 86, 95, 108),
    white = C(255, 255, 255, 255),
    gray = cfg.COL_GRAY or C(255, 146, 158, 178),
    green = cfg.COL_GREEN or C(255, 90, 220, 110),
    blue = cfg.COL_BLUE or C(255, 70, 130, 240),
    red = cfg.COL_RED or C(255, 240, 80, 90),
    coopAccent = coopAccent,
    pvpAccent = pvpAccent,
    -- 对色 4 套 = config 的方块色板（唯一来源；不造第二份青/橙/紫/绿）
    pair = { cfg.COL_CYAN, cfg.COL_ORANGE, cfg.COL_PURPLE, cfg.COL_GREEN },
  }
  local COL = S.COLOR
  -- 奶油淡底 / 行底：用卡色往描金里混（不引入 config 之外的颜色）
  COL.cream = M.mix(COL.card, COL.gold, 0.20)
  COL.band = M.mix(COL.card, COL.gold, 0.12)
  S.colorOf = function(mode)
    return (tonumber(mode) == 1) and COL.pvpAccent or COL.coopAccent
  end

  -- ===== T10c 三态色板（复用 config.NUM.UI_KIT / NUM.UI_COL，基色相不变）=====
  -- 为什么不是「整块换 btnBg/btnHover/btnPress」：模式卡/座位槽的底色是**模式色与对色**，
  -- 直接换掉会把 §14.6 第 2 条「前景/背景要一眼分清」抹平。所以两条通道分开：
  --   · 纯按钮族（随机分配）→ 三态 = UI_COL 的三个 token 原值（按钮就该长成按钮）；
  --   · 带语义底色的项（模式卡/座位槽/准备徽章）→ 用这三个 token 当**混色目标**，只调明度。
  local KIT = (cfg.NUM and cfg.NUM.UI_KIT) or {}
  local KITC = (cfg.NUM and cfg.NUM.UI_COL) or {}
  S.KIT = {
    bg = KITC.btnBg or C(255, 250, 243, 253),
    hover = KITC.btnHover or C(255, 253, 248, 253),
    press = KITC.btnPress or C(255, 243, 230, 253),
    text = KITC.btnText or COL.ink,
    pressDy = tonumber(KIT.PRESS_DY) or M.HIT.PRESS_DY,
    minW = tonumber(KIT.MIN_W) or M.HIT.MIN_W,
    minH = tonumber(KIT.MIN_H) or M.HIT.MIN_H,
    padMax = M.HIT.PAD_MAX,
  }
  -- ⚠ 三态**不能**只拿 btnHover/btnPress 当混色目标（2026-12-08 实测打回）：
  --   btnBg(250,243,253) 与 btnHover(253,248,253) 只差 3/5 个通道，压在近白底（空槽 F4F5F7、
  --   按钮底 FAF3FD）上余量为零 —— 座位槽悬停 Δlum 只有 **2.2**、随机按钮 **3.9**，肉眼不可辨
  --   （出图 Agent 放大 3×/4× 复核 + 全图像素 diff 定量）。所以悬停改为**向该项自己的语义色加饱和**：
  --   语义色（模式色/对色/描金）与近白底的距离有 100+，加 22% 就能过 |Δlum|≥8 的门槛。
  --   UI_KIT 仍然被复用：按钮常态取 btnBg、按下取 btnPress、下沉取 PRESS_DY、热区下限取 MIN_W/MIN_H。
  S.btnColor = function(st, accent)
    accent = accent or COL.gold
    if st == M.STATE.PRESS then return M.mix(S.KIT.press, COL.ink, 0.10) end
    if st == M.STATE.HOVER then return M.mix(S.KIT.bg, accent, 0.22) end
    if st == M.STATE.FOCUS then return M.mix(S.KIT.bg, accent, 0.12) end
    return S.KIT.bg
  end
  S.tintColor = function(base, st, accent)
    accent = accent or COL.gray
    if st == M.STATE.PRESS then return M.mix(M.mix(base, accent, 0.30), COL.ink, 0.10) end
    if st == M.STATE.HOVER then return M.mix(base, accent, 0.22) end
    if st == M.STATE.FOCUS then return M.mix(base, accent, 0.12) end
    return base
  end
  -- 热区外扩：**非对称**——合作槽横向间隙只有 12（对 1 槽右沿 -50 / 对 2 槽左沿 -38），
  -- 一刀切 pad=12 会让相邻两个槽的热区相接，被「不同 layout 零重叠」判据当场抓到。
  -- 返回设计单位下的 (w, h)；调用方负责 px。
  S.hitBox = function(w, h, padMaxX, padMaxY)
    local gx = math.min(padMaxX or M.HIT.PAD_MAX, math.max(0, (S.KIT.minW - w) / 2))
    local gy = math.min(padMaxY or M.HIT.PAD_MAX, math.max(0, (S.KIT.minH - h) / 2))
    return w + 2 * gx, h + 2 * gy, gx, gy
  end

  S.pairColor = function(i)
    local t = COL.pair
    if #t == 0 then return COL.gray end
    i = math.floor(tonumber(i) or 1)
    if i < 1 then i = 1 end
    return t[(i - 1) % #t + 1]
  end
  S.teamColor = function(t) return (tonumber(t) == 1) and COL.red or COL.blue end

  -- ===== 文案解析（config.COPY 优先，缺键回落 M.TEXT）=====
  S.copy = function(path)
    local v = M.resolve(COPY, path)
    if v == nil then v = M.resolve(M.TEXT, path) end
    return v
  end
  S.hasCopy = function(path) return M.resolve(COPY, path) ~= nil end

  -- ===== 字号（设计 → 设备；下限按设备）=====
  S.fontOf = function(design, k, device)
    local minF = M.FONT_MIN[device or 'pc'] or M.FONT_MIN.pc
    local r = math.floor((tonumber(design) or 16) * (k or 1) + 0.5)
    if r < minF then r = minF end
    return r
  end

  -- ===== 节点工厂 =====
  local function shape(key, x, y, w, h, color, s, layer, role, layout, container)
    local n = { key = key, name = key, layer = layer or M.LAYER.shape, tpl = 'cell',
      pos = { x, y }, size = { w, h }, color = color, role = role, layout = layout }
    if s then n.image = { s = s } end
    if container then n.container = true end
    return n
  end
  S.shape = shape

  -- 文字节点：注入 view_kit 时走 K.text（单一 node 形状来源），否则用同一公式自建。
  -- 框高口径 = ceil(font×1.45+6) ≥ 引擎判据 font×1.45+4（L4 不会踩边）。
  local function label(key, x, y, w, str, font, color, layer, role, layout, align)
    local node
    if K and K.text then
      node = K.text { key = key, x = x, y = y, w = w, text = str, font = font,
        color = color, layer = layer or M.LAYER.text, align = align or 'Middle' }
      node.role = role
      node.layout = layout
    else
      local h = math.ceil(font * 1.45 + 6)
      node = { key = key, name = key, layer = layer or M.LAYER.text, tpl = 'stext',
        pos = { x, y }, size = { w, h }, text = str, font = font, fcolor = color,
        bg = 0,   -- 透明（模板 stext 缺省白底会挡住背后内容）
        align = align or 'Middle', valign = 'Middle', role = role, layout = layout }
    end
    return node
  end
  S.label = label

  -- 胶囊 = 中段矩形 + 两端整圆（引擎没有圆角矩形图元；view_settle/view_pair 已闭合）
  local function pill(key, x, y, w, h, color, layer, role, layout)
    local body = math.max(2, w - h)
    return {
      shape(key .. 'B', x, y, body, h, color, nil, layer, role, layout),
      shape(key .. 'L', x - body / 2, y, h, h, color, 'circle', layer, role, layout),
      shape(key .. 'R', x + body / 2, y, h, h, color, 'circle', layer, role, layout),
    }
  end
  S.pill = pill

  -- 圆角矩形 = 中段 + 左右竖条 + 四角圆（共 7 节点；K.rrect 同款几何）
  local function rrect(key, x, y, w, h, r, color, layer, role, layout, container)
    r = math.max(0, math.min(r or 18, math.min(w, h) / 2))
    local gap = 0.5
    local bodyW = math.max(0, w - 2 * r)
    local barH = math.max(0, h - 2 * r)
    local cy = math.max(0, h / 2 - r)
    local out = { shape(key .. 'B', x, y, bodyW, h, color, nil, layer, role, layout, container) }
    if barH > 0 then
      out[#out + 1] = shape(key .. 'LB', x - bodyW / 2 - r / 2 + gap / 2, y, r + gap, barH,
        color, nil, layer, role, layout, container)
      out[#out + 1] = shape(key .. 'RB', x + bodyW / 2 + r / 2 - gap / 2, y, r + gap, barH,
        color, nil, layer, role, layout, container)
    end
    if r > 0 then
      local d = 2 * r + gap
      out[#out + 1] = shape(key .. 'CTL', x - (w / 2 - r), y + cy, d, d, color, 'circle',
        layer, role, layout, container)
      out[#out + 1] = shape(key .. 'CTR', x + (w / 2 - r), y + cy, d, d, color, 'circle',
        layer, role, layout, container)
      out[#out + 1] = shape(key .. 'CBL', x - (w / 2 - r), y - cy, d, d, color, 'circle',
        layer, role, layout, container)
      out[#out + 1] = shape(key .. 'CBR', x + (w / 2 - r), y - cy, d, d, color, 'circle',
        layer, role, layout, container)
    end
    return out
  end
  S.rrect = rrect

  -- ===== ① model：frame(decode 输出) + 调用方上下文 → 屏上要用的纯数据 =====
  -- o = { playerNo, teamOfPair = {0,0,0,0}, now, recvAt, activePairs, myVote }
  S.model = function(frame, o)
    o = o or {}
    frame = frame or {}
    local stage = math.floor(tonumber(frame.stage) or 0)
    if stage < 0 or stage > 7 then stage = 0 end
    local mode = (tonumber(frame.mode) == 1) and 1 or 0
    local votes = frame.votes or {}
    local players = math.max(0, math.floor(tonumber(frame.players) or 0))
    local readyMask = frame.ready or {}
    local slots = frame.slots or {}
    -- 逐人就绪位（v1.1）：decode().readySlots[1..8]，槽序奇数=旋转手、偶数=行动手
    local readySlots = frame.readySlots or {}

    -- 倒计时：服务端 1Hz 快照 + 本地走表（source §4.3：倒计时不进 version）
    local left = tonumber(frame.left) or 0
    local now, recvAt = tonumber(o.now), tonumber(o.recvAt)
    if now and recvAt then
      local el = now - recvAt
      if el > 0 then left = left - el end
    end
    if left < 0 then left = 0 end
    left = math.floor(left * 10 + 0.5) / 10     -- 0.1s 量化（只是去浮点噪声，不做显示取整）

    -- 本局实际对数：调用方给了就用；否则按「两人齐」的对数推，空房按 4 对排（不缩成 1 对）。
    -- ⚠ 必须在"队伍缺省"之前算：缺省队伍要按 active 分摊（2026-12-07 复核 I6：原来写死
    -- 前两对蓝/后两对红，4 人 2v2 时会把空对 P56/P78 也算进蓝/红，屏上显示「蓝 2 对/红 2 对」）。
    local active = tonumber(o.activePairs)
    if not active then
      local nfull = 0
      for i = 1, 4 do
        local p = (frame.pairs and frame.pairs[i]) or {}
        local rot = tonumber(p.rotation) or tonumber(slots[i * 2 - 1]) or 0
        local act = tonumber(p.action) or tonumber(slots[i * 2]) or 0
        if rot > 0 and act > 0 then nfull = nfull + 1 end
      end
      active = (nfull > 0) and nfull or 4
    end
    active = math.floor(active + 0.5)
    if active < 1 then active = 1 elseif active > 4 then active = 4 end

    -- 队伍归属：pairs[i].team 是**画版式用**的归属。
    -- 对抗模式缺省（teamOfPair 没给或全 0）把本局 active 对平分成蓝/红（前 ceil(active/2) 对蓝）。
    local teams = { 0, 0, 0, 0 }
    if mode == 1 then
      local tp = o.teamOfPair
      local anyRed = false
      if type(tp) == 'table' then
        for i = 1, 4 do if tonumber(tp[i]) == 1 then anyRed = true end end
        for i = 1, 4 do teams[i] = (tonumber(tp[i]) == 1) and 1 or 0 end
      end
      if not anyRed then
        local half = math.ceil(active / 2)
        for i = 1, 4 do teams[i] = (i <= half) and 0 or 1 end
      end
    end

    local pairsOut = {}
    for i = 1, 4 do
      local p = (frame.pairs and frame.pairs[i]) or {}
      local rot = tonumber(p.rotation) or tonumber(slots[i * 2 - 1]) or 0
      local act = tonumber(p.action) or tonumber(slots[i * 2]) or 0
      -- 逐人就绪（v1.1）：以 decode 的 readySlots 为主源，旧帧一律 false。
      -- bothReady = 一对里两人都按了准备（= 服务端 readyMask 的逐人来源）。
      local rotReady = (readySlots[i * 2 - 1] == true) or (p.rotReady == true)
      local actReady = (readySlots[i * 2] == true) or (p.actReady == true)
      pairsOut[i] = {
        idx = i, tag = p.tag,
        rot = rot, act = act,
        filled = (rot > 0 and act > 0),
        ready = readyMask[i] == true,
        rotReady = rotReady, actReady = actReady,
        bothReady = (rotReady and actReady),
        team = teams[i],
      }
    end

    local readyCount, filledCount, bluePairs, redPairs = 0, 0, 0, 0
    for i = 1, 4 do
      if pairsOut[i].ready and i <= active then readyCount = readyCount + 1 end
      if pairsOut[i].filled and i <= active then filledCount = filledCount + 1 end
      -- 队伍对数只统计本局真实对数（复核 I6：空对不算队伍人数）
      if i <= active then
        if pairsOut[i].team == 1 then redPairs = redPairs + 1 else bluePairs = bluePairs + 1 end
      end
    end

    -- 座位分配（= core_seatwire.assignFor 的逐行同口径；测试对拍）
    -- v1.1：me.slot（1..8，槽序）/ me.ready（自己在自己那一槽上是否已准备）供逐人就绪 UI。
    local me = { stage = stage, version = tonumber(frame.version) or 0,
      pair = 0, role = 0, team = 0, mate = 0, spectator = 1, slot = nil, ready = false }
    local playerNo = tonumber(o.playerNo)
    local seatFound = false
    if playerNo then
      for i = 1, 8 do
        if slots[i] == playerNo then
          local pairIdx = (i - 1) // 2
          me.pair = pairIdx
          me.role = (i - 1) % 2
          me.slot = i
          me.mate = slots[(i % 2 == 1) and (i + 1) or (i - 1)] or 0
          me.team = (o.teamOfPair and o.teamOfPair[pairIdx + 1]) or 0
          me.spectator = 0
          seatFound = true
          break
        end
      end
    end
    -- 观战者判定（2026-12-07 复核 I5 修）：不能"没找到槽位就算观战"——VOTE 第一拍座位表全 0，
    -- 会把全员判成观战、藏掉投票/认领提示。规则：
    --   ① 调用方显式给 o.spectator 时优先（服务端下发了 ASSIGN 就用它）；
    --   ② 否则只有【stage ≥ SEAT（2）且座位表至少一人】时，没槽位才算观战（那才是真的落单者）；
    --   ③ VOTE 阶段 / 座位表全 0 一律不判观战（空房或开局第一拍）。
    local specOpt = o.spectator
    if specOpt ~= nil then
      me.spectator = (specOpt == true or tonumber(specOpt) == 1) and 1 or 0
    elseif not seatFound then
      local anySlot = false
      for i = 1, 8 do
        if (tonumber(slots[i]) or 0) > 0 then anySlot = true break end
      end
      me.spectator = (stage >= 2 and anySlot) and 1 or 0
    end
    -- 观战者不占槽：清掉 me.slot / me.ready（显式 ASSIGN 判观战时槽位字段可能是脏的）
    if me.spectator == 1 then
      me.slot = nil
      me.ready = false
    else
      me.ready = (me.slot ~= nil) and (readySlots[me.slot] == true) or false
    end

    -- ===== v1.1 新增的派生量（逐人就绪 / 可操作性 / 规则结果说明）=====
    -- 已准备人数（按人，不按对）：只数本局真实槽位里的在座玩家。
    local readyPersons = 0
    for i = 1, 8 do
      if i <= active * 2 and (tonumber(slots[i]) or 0) > 0 and readySlots[i] == true then
        readyPersons = readyPersons + 1
      end
    end
    -- 本局可分配空槽数：随机分配按钮的可操作性判据（0 ⇒ 灰掉写「无空槽」）
    local emptySlots = 0
    for i = 1, 8 do
      if i <= active * 2 and (tonumber(slots[i]) or 0) == 0 then emptySlots = emptySlots + 1 end
    end
    -- 规则结果说明（P2）：平票→合作 / 人数不足 4 人→合作 / 多数决。
    -- 与 core_seatwire.M.next 的 why 同口径：平票优先（更具体），其次人数不足强制合作。
    local totalVotes = (tonumber(votes.coop) or 0) + (tonumber(votes.pvp) or 0)
    local modeNoteKey
    if totalVotes > 0 and (tonumber(votes.coop) or 0) == (tonumber(votes.pvp) or 0) then
      modeNoteKey = M.COPY_KEY.modeNote.tie
    elseif (players < M.MIN_PVP_PLAYERS or players == M.FORCED_COOP_ODD)
      and (tonumber(votes.pvp) or 0) > (tonumber(votes.coop) or 0) then
      modeNoteKey = M.COPY_KEY.modeNote.forcedCoop
    elseif mode == 1 then
      modeNoteKey = M.COPY_KEY.modeNote.majorityPvp
    else
      modeNoteKey = M.COPY_KEY.modeNote.majorityCoop
    end
    local modeNote = S.copy(modeNoteKey) or ''

    local modeKey = (mode == 1) and 'pvp' or 'coop'
    local roleName = (me.role == 0)
      and (S.copy(M.COPY_KEY.seat.roleRot) or '旋转手')
      or (S.copy(M.COPY_KEY.seat.roleAct) or '行动手')
    local seatLabel
    if me.spectator == 1 then
      seatLabel = S.copy(M.COPY_KEY.seat.specSeat) or '观战席'
    else
      seatLabel = string.format(S.copy(M.COPY_KEY.seatFmt) or '对 %d · %s', me.pair + 1, roleName)
    end
    local pairTag = nil
    if me.spectator == 0 then
      pairTag = pairsOut[me.pair + 1] and pairsOut[me.pair + 1].tag or nil
      if not pairTag then
        local a, b = me.pair * 2 + 1, me.pair * 2 + 2
        pairTag = 'P' .. math.min(a, b) .. math.max(a, b)
      end
    end
    me.pairTag = pairTag
    me.seatLabel = seatLabel
    me.roleName = roleName

    return {
      stage = stage,
      stageName = M.STAGE_NAME[stage] or 'NONE',
      stageKey = M.STAGE_KEY[stage],
      mode = mode,
      modeKey = modeKey,
      modeName = (mode == 1) and (S.copy(M.COPY_KEY.mode.pvp) or '') or (S.copy(M.COPY_KEY.mode.coop) or ''),
      votes = { coop = tonumber(votes.coop) or 0, pvp = tonumber(votes.pvp) or 0 },
      players = players,
      left = left,
      version = tonumber(frame.version) or 0,
      activePairs = active,
      pairs = pairsOut,
      readyCount = readyCount,
      readyPersons = readyPersons,
      emptySlots = emptySlots,
      filledCount = filledCount,
      bluePairs = bluePairs,
      redPairs = redPairs,
      -- v1.2：2 人（1v1）与 >=4 人可投对抗；1 人/3 人凑不齐两队 ⇒ 对抗卡禁用。
      pvpEnabled = (players == M.MIN_PVP_PLAYERS) or (players >= 4),
      modeNote = modeNote,
      modeNoteKey = modeNoteKey,
      me = me,
      spectator = (me.spectator == 1),
      countdown = (stage == M.STAGE.COUNT)
        and math.max(1, math.min(3, math.ceil(left - 0.001))) or 0,
    }
  end

  -- myVote 解析：允许 0/1 或 'coop'/'pvp'；nil = 调用方没给（**不画「你的选择」**）
  local function myVoteOf(o)
    local v = o and o.myVote
    if v == nil then return nil end
    if v == 'coop' then return 0 end
    if v == 'pvp' then return 1 end
    v = tonumber(v)
    if v == 0 or v == 1 then return v end
    return nil
  end
  S.myVoteOf = myVoteOf

  -- ===== ② screen：model + 画布 → node 数组 =====
  -- o = { canvas = {W,H}, device = 'pc'|'mobile', hints?, myVote? }
  S.screen = function(model, o)
    o = o or {}
    model = model or {}
    local out = {}
    local stage = math.floor(tonumber(model.stage) or 0)
    if stage <= 0 or stage >= M.STAGE.PLAY or stage > 4 then return out end
    local stageKey = M.STAGE_KEY[stage]
    local cv = o.canvas or {}
    local W = tonumber(cv.W or cv[1]) or 1600
    local H = tonumber(cv.H or cv[2]) or 900
    local device = (o.device == 'mobile') and 'mobile' or 'pc'
    local k = math.min(W / M.CARD.BASE_W, H / M.CARD.BASE_H)
    if k < M.CARD.KMIN then k = M.CARD.KMIN elseif k > M.CARD.KMAX then k = M.CARD.KMAX end
    local m = model
    local me = m.me or { spectator = 1, pair = 0, role = 0 }
    local spec = (me.spectator == 1)
    local myVote = myVoteOf(o)

    -- ===== T10c 交互层：三态解析 + 热区几何收集（节点在本函数末尾统一出）=====
    local sPress, sHover, sFocus = o.press, o.hover, o.focus
    local function stateOf(id)
      if id == nil then return M.STATE.NORMAL end
      if sPress ~= nil and sPress == id then return M.STATE.PRESS end
      if sHover ~= nil and sHover == id then return M.STATE.HOVER end
      if sFocus ~= nil and sFocus == id then return M.STATE.FOCUS end
      return M.STATE.NORMAL
    end
    local function dyOf(id)
      return (stateOf(id) == M.STATE.PRESS) and -S.KIT.pressDy or 0
    end
    -- 禁用项 = 只读态：**不响应 hover / press**（P6 的另一半——灰掉的项连高亮都不能给，
    -- 否则看起来还是可点的）。热区仍然出（render 只在创建那一刻绑监听），可操作性交给控制器。
    local function stateOn(id, enabled)
      if enabled == false then return M.STATE.NORMAL end
      return stateOf(id)
    end
    local function dyOn(id, enabled)
      return (stateOn(id, enabled) == M.STATE.PRESS) and -S.KIT.pressDy or 0
    end
    local hits, rims = {}, {}
    -- y/w/h 都是**设计单位**（本函数里只有 px() 一个缩放入口）；hx/hy = 邻居间隙允许的最大外扩。
    -- enabled 只影响「选中描边画不画」和审计，**不影响 cursor 绑定**（见末尾热区节点的注释）。
    local function addHit(id, key, x, y, w, h, enabled, accent, padMaxX, padMaxY)
      local hw, hh = S.hitBox(w, h, padMaxX or M.HIT.PAD_MAX, padMaxY or M.HIT.PAD_MAX)
      hits[#hits + 1] = { id = id, key = key, x = x, y = y, w = hw, h = hh,
        enabled = enabled ~= false }
      rims[#rims + 1] = { id = id, x = x, y = y, w = w, h = h, accent = accent,
        enabled = enabled ~= false }
    end

    local function px(v) return v * k end
    local function sh(key, x, y, w, h, color, shp, role, layout, container)
      return shape(key, px(x), px(y), px(w), px(h), color, shp, M.LAYER.shape, role, layout, container)
    end
    local function lbl(key, x, y, w, str, fontDesign, color, role, layout, align)
      return label(key, px(x), px(y), px(w), str, S.fontOf(fontDesign, k, device),
        color, M.LAYER.text, role, layout, align)
    end
    local function pil(key, x, y, w, h, color, role, layout)
      return pill(key, px(x), px(y), px(w), px(h), color, M.LAYER.shape, role, layout)
    end
    local function push(list)
      for i = 1, #list do out[#out + 1] = list[i] end
    end

    -- ===== 共用奶油卡 + 标题（四屏同一张；不是四份手抄布局）=====
    push(rrect('mpLobbyCard', 0, 0, px(M.CARD.W), px(M.CARD.H), px(M.CARD.R), COL.card,
      M.LAYER.card, M.ROLE.card, 'card', true))
    local F = M.FRAME
    out[#out + 1] = sh('mpLobbyRimT', 0, F.rimT, F.rimW, 3, COL.bezel, nil, M.ROLE.card, 'card', true)
    out[#out + 1] = sh('mpLobbyRimB', 0, F.rimB, F.rimW, 3, COL.bezel, nil, M.ROLE.card, 'card', true)
    out[#out + 1] = sh('mpLobbyRimL', F.rimL, 0, 3, F.rimH, COL.bezel, nil, M.ROLE.card, 'card', true)
    out[#out + 1] = sh('mpLobbyRimR', F.rimR, 0, 3, F.rimH, COL.bezel, nil, M.ROLE.card, 'card', true)
    out[#out + 1] = sh('mpLobbyTopBar', 0, F.topBarY, F.topBarW, F.topBarH, COL.gold, nil,
      M.ROLE.card, 'card', true)
    out[#out + 1] = sh('mpLobbyRule', 0, F.ruleY, F.ruleW, 2, COL.goldDeep, nil,
      M.ROLE.rule, 'rule', true)
    out[#out + 1] = lbl('mpLobbyTitleT', 0, F.titleY, 840,
      S.copy(M.COPY_KEY.title[stageKey]) or '', M.FONT.title, COL.ink, M.ROLE.title, 'title')
    -- 眉标：阶段步数 ·（准备屏：X/Y 对已准备）·（非投票屏：你的位置）
    local eyebrow = S.copy(M.COPY_KEY.eyebrow[stageKey]) or ''
    if stage == M.STAGE.READY then
      eyebrow = eyebrow .. ' · ' .. string.format(
        S.copy(M.COPY_KEY.ready.allFmt) or '%d/%d', m.readyCount or 0, m.activePairs or 1)
    end
    if stage ~= M.STAGE.VOTE then
      eyebrow = eyebrow .. ' · ' .. string.format(S.copy(M.COPY_KEY.meFmt) or '%s',
        me.seatLabel or '')
    end
    -- P2：规则结果说明（SEAT/READY/COUNT 三屏在眉标末尾追加；VOTE 阶段还没裁决，不画）
    if stage >= M.STAGE.SEAT and stage <= M.STAGE.COUNT
      and m.modeNote and m.modeNote ~= '' then
      eyebrow = eyebrow .. ' · ' .. m.modeNote
    end
    out[#out + 1] = lbl('mpLobbyEyebrow', 0, F.eyebrowY, 940, eyebrow, M.FONT.eyebrow,
      COL.dim, M.ROLE.eyebrow, 'eyebrow')

    -- ===== 卡内正文（四屏各自的结构；共用卡不在这里重复）=====

    -- ① 投票：两张模式卡 + 票数条 + 倒计时胶囊
    local function voteScreen()
      local V = M.VOTE
      -- P6：players<4 时对抗卡禁用（凑不出两队），模型用 pvpEnabled 表达；禁用卡灰掉 + 「需 4 人」
      local list = {
        { key = 'coop', vote = m.votes.coop, accent = COL.coopAccent, enabled = true },
        { key = 'pvp', vote = m.votes.pvp, accent = COL.pvpAccent, enabled = (m.pvpEnabled == true) },
      }
      for i = 1, 2 do
        local d = list[i]
        local x = V.cardX[i]
        local vid = M.ID.vote(i)
        local vst = stateOn(vid, d.enabled)
        local vdy = dyOn(vid, d.enabled)
        local accent = d.enabled and d.accent or COL.gray
        -- 两张卡中心距 420、卡宽 396 ⇒ 横向净隙 24，热区每侧最多外扩 8（留 8 给邻居）
        addHit(vid, 'mpHitVote' .. i, x, V.cardY, V.cardW, V.cardH, d.enabled, d.accent, 8, 8)
        -- ⚠ 2026-12-07 用户出图反馈修复：这张模式卡原来**漏了 px()**（其余节点都过 px ⇒ 卡是
        -- 1×、内容是 1.25×），于是卡顶强调条/票数条/文字全部溢出卡外，读作"多余线条"。
        -- 判据已补进测试（⑥-11/⑫-5：卡内节点必须落在卡矩形里、内容中线 = 卡中线）。
        push(rrect('mpVoteCard' .. i, px(x), px(V.cardY + vdy), px(V.cardW), px(V.cardH), px(V.cardR),
          S.tintColor(M.mix(COL.card, accent, d.enabled and 0.30 or 0.18), vst, accent),
          M.LAYER.shape, M.ROLE.modeCard, 'voteCard' .. i, true))
        out[#out + 1] = sh('mpVoteAccent' .. i, x, V.accentY + vdy, V.accentW, V.accentH,
          accent, nil, M.ROLE.modeCard, 'voteAccent' .. i)
        local nameKey = (i == 1) and M.COPY_KEY.mode.coop or M.COPY_KEY.mode.pvp
        local descKey = (i == 1) and M.COPY_KEY.mode.coopDesc or M.COPY_KEY.mode.pvpDesc
        local desc = S.copy(descKey) or ''
        if not d.enabled then
          desc = desc .. ' · ' .. (S.copy(M.COPY_KEY.vote.need4) or '需 4 人')
        end
        local ink = d.enabled and COL.ink or COL.dim
        out[#out + 1] = lbl('mpVoteName' .. i, x, V.nameY + vdy, V.nameW,
          S.copy(nameKey) or '', M.FONT.modeName, ink, M.ROLE.modeName, 'voteName' .. i)
        out[#out + 1] = lbl('mpVoteDesc' .. i, x, V.descY + vdy, V.nameW,
          desc, M.FONT.modeDesc, d.enabled and COL.sub or COL.dim, M.ROLE.modeDesc, 'voteDesc' .. i)
        out[#out + 1] = lbl('mpVoteCount' .. i, x, V.countY + vdy, V.nameW,
          string.format(S.copy(M.COPY_KEY.vote.countFmt) or '%d/%d', d.vote or 0, m.players or 0),
          M.FONT.votes, ink, M.ROLE.votes, 'voteCount' .. i)
        -- 票数条：轨道 + 按比例填充（同一 layout —— 填充压在轨道上是本意）
        -- 对比度（用户 2026-12-07）：轨道原来是"卡色混对色 0.22"，和填充同一个色相、只差明度，
        -- 远看像一条；改成中性灰蓝轨道（卡色混 dim 0.30），对色/樱粉填充压上去边界清楚。
        out[#out + 1] = sh('mpVoteTrack' .. i, x, V.barY + vdy, V.barW, V.barH,
          M.mix(COL.card, COL.dim, 0.30), nil, M.ROLE.voteBar, 'voteBar' .. i)
        local pl = math.max(1, tonumber(m.players) or 0)
        local r = clamp01((tonumber(d.vote) or 0) / pl)
        local fw = V.barW * r
        if fw >= 1 then
          out[#out + 1] = sh('mpVoteFill' .. i, x - V.barW / 2 + fw / 2, V.barY + vdy, fw, V.barH,
            accent, nil, M.ROLE.voteBar, 'voteBar' .. i)
        end
        if myVote ~= nil and myVote == (i - 1) then
          push(pil('mpVoteMine' .. i, x, V.mineY + vdy, V.mineW, V.mineH, COL.gold,
            M.ROLE.mine, 'voteMine' .. i))
          out[#out + 1] = lbl('mpVoteMineT' .. i, x, V.mineY + vdy, V.mineW - 8,
            S.copy(M.COPY_KEY.vote.mine) or '', M.FONT.chip, COL.ink, M.ROLE.mine,
            'voteMine' .. i)
        end
      end
      push(pil('mpVoteTime', 0, V.timeY, V.timeW, V.timeH, COL.gold, M.ROLE.time, 'voteTime'))
      out[#out + 1] = lbl('mpVoteTimeT', 0, V.timeY, V.timeW - 8,
        string.format(S.copy(M.COPY_KEY.vote.leftFmt) or '%d', math.max(0, math.ceil((m.left or 0) - 0.001))),
        M.FONT.time, COL.ink, M.ROLE.time, 'voteTime')
    end

    -- 槽位文字：占位显示「★ 3号」，空位显示「★ 空」，不开放的对显示「本局不开放」
    local function slotText(i, roleIdx, fmtKey, emptyKey, closed)
      if closed then return S.copy(M.COPY_KEY.seat.closed) or '本局不开放' end
      local p = m.pairs[i] or {}
      local n = (roleIdx == 0) and p.rot or p.act
      if n and n > 0 then return string.format(S.copy(fmtKey) or '%d', n) end
      return S.copy(emptyKey) or ''
    end
    local function chipText(i, wide)
      local p = m.pairs[i] or {}
      local t = p.tag
      if not t and wide then t = 'P' .. (i * 2 - 1) .. (i * 2) end
      return t or ''
    end
    -- 槽占用号（0 = 空）；slotFill / 热区可操作判定 / 三态都读这一个口径
    local function slotOcc(i, roleIdx)
      local p = m.pairs[i] or {}
      local n = (roleIdx == 0) and p.rot or p.act
      return (n and n > 0) and n or 0
    end
    -- 槽底色（P6：「已占 = 对色淡底 + 玩家号；空槽 = 灰底 + 空；不开放 = 更深的灰」）。
    -- 三档明度差 ≥ 0.10 的对色/灰混比，肉眼一眼能分（旧值 0.16/0.10 在奶油底上几乎同色）。
    local function slotFillEx(i, roleIdx, closed)
      if closed then return M.mix(COL.card, COL.gray, 0.36), COL.dim end
      if slotOcc(i, roleIdx) > 0 then return M.mix(COL.card, S.pairColor(i), 0.24), COL.ink end
      return M.mix(COL.card, COL.gray, 0.22), COL.dim
    end

    -- ② 分配位置：合作 = 四条对行；对抗 = 蓝红两列各两对
    local function seatScreen()
      local SE = M.SEAT
      local isPvp = (m.mode == 1)
      local active = m.activePairs or 1
      local ownPair = (not spec) and (tonumber(me.pair) or -1) or -1
      -- 自己槽高亮（P5 修复，2026-12-09 真机图一）：4 条**对色描边条**，几何全部落在
      -- 槽胶囊**外侧**。为什么不是"更大一颗实心胶囊"：高亮是条件节点（玩家坐进槽那一帧才
      -- 第一次创建），render 只增量创建、不重排已存在控件，引擎 z 序按创建时间 ⇒ 后建的
      -- 高亮胶囊会压在早建好的槽底/槽文字上面，整颗盖住字（真机症状：实心青色胶囊、文字不见）。
      -- 描边条与槽底/文字**零重叠** ⇒ 与 z 序无关。L0 用 mock 平台两阶段 apply 钉住（⑪）。
      local function ownRim(i, r, sx, y, slotW, slotH, lay)
        local tw, th = SE.ownPad / 2, SE.ownH / 2
        local color = M.mix(COL.card, S.pairColor(i), 0.75)
        local key = 'mpSeatOwnRim' .. i .. ((r == 0) and 'a' or 'b')
        out[#out + 1] = sh(key .. 'T', sx, y + slotH / 2 + th / 2, slotW + SE.ownPad, th,
          color, nil, M.ROLE.seatSlot, lay)
        out[#out + 1] = sh(key .. 'B', sx, y - slotH / 2 - th / 2, slotW + SE.ownPad, th,
          color, nil, M.ROLE.seatSlot, lay)
        out[#out + 1] = sh(key .. 'L', sx - slotW / 2 - tw / 2, y, tw, slotH,
          color, nil, M.ROLE.seatSlot, lay)
        out[#out + 1] = sh(key .. 'R', sx + slotW / 2 + tw / 2, y, tw, slotH,
          color, nil, M.ROLE.seatSlot, lay)
      end
      -- 一个槽的正文（热区 / 自己高亮 / 槽底 / 槽文字）——合作与对抗两种版式共用。
      -- 可操作 = 非观战 且 空槽 且 在本局对数内；不开放的对行整行灰掉并写「本局不开放」。
      local function seatSlot(i, r, sx, y, slotW, lay, closed)
        local sf, sInk = slotFillEx(i, r, closed)
        local sSlot = (i - 1) * 2 + r + 1
        local sId = M.ID.seat(sSlot)
        local canClaim = (not spec) and (not closed) and slotOcc(i, r) == 0
          and sSlot <= active * 2
        local sSt = stateOn(sId, canClaim)
        local sDy = dyOn(sId, canClaim)
        -- 热区外扩受邻居夹住：合作同一对两槽横隙 12（每侧 ≤5）、对抗横隙 10（每侧 ≤4）
        addHit(sId, 'mpHitSeat' .. sSlot, sx, y, slotW, SE.slotH, canClaim, S.pairColor(i),
          (isPvp and 4 or 5), 9)
        if (not spec) and (not closed) and ownPair == (i - 1) and (me.role or -1) == r then
          ownRim(i, r, sx, y, slotW, SE.slotH, lay)
        end
        push(pil('mpSeatS' .. i .. ((r == 0) and 'a' or 'b'), sx, y + sDy,
          slotW, SE.slotH, S.tintColor(sf, sSt, S.pairColor(i)), M.ROLE.seatSlot, lay))
        out[#out + 1] = lbl('mpSeatS' .. i .. ((r == 0) and 'a' or 'b') .. 'T', sx,
          y + sDy, slotW - 12,
          slotText(i, r, (r == 0) and M.COPY_KEY.seat.rotFmt or M.COPY_KEY.seat.actFmt,
            (r == 0) and M.COPY_KEY.seat.emptyRot or M.COPY_KEY.seat.emptyAct, closed),
          M.FONT.slot, sInk, M.ROLE.seatSlot, lay)
      end
      -- 一行对（合作 4 条行 / 对抗蓝红各 2 行）；超本局对数的行整行灰掉（P6）
      local function seatRow(i, x, y, w, chipX, chipW, slotXs, slotW, rowLay, chipLay)
        local closed = i > active
        local own = (not spec) and (not closed) and ownPair == (i - 1)
        local rowBase = closed and M.mix(COL.card, COL.gray, 0.30)
          or (own and M.mix(COL.band, S.pairColor(i), 0.16) or COL.band)
        out[#out + 1] = sh('mpSeat' .. ((isPvp and 'ColRow') or 'Row') .. i, x, y, w, SE.rowH,
          rowBase, nil, M.ROLE.seatRow, rowLay, true)
        local chipColor = closed and M.mix(COL.card, COL.gray, 0.55) or S.pairColor(i)
        push(pil('mpSeatChip' .. i, x + chipX, y, chipW, SE.chipH, chipColor,
          M.ROLE.seatChip, chipLay))
        out[#out + 1] = lbl('mpSeatChipT' .. i, x + chipX, y, chipW - 10,
          chipText(i, true), M.FONT.chip, closed and COL.dim or COL.white,
          M.ROLE.seatChip, chipLay)
        for r = 0, 1 do
          seatSlot(i, r, x + slotXs[r + 1], y, slotW,
            'seatSlot' .. i .. ((r == 0) and 'a' or 'b'), closed)
        end
        return closed
      end
      if isPvp then
        -- v1.2 1v1（mode=1 且 2 人）：对 = 队（同一玩家双填一对两槽）⇒ 每队只画 1 行
        -- （蓝 = 对 1、红 = 对 2），不是旧 2v2 的每队 2 行。行位置用两行带的中点，视觉居中。
        local solo = (active == 2) and ((tonumber(m.players) or 0) == 2)
        local rowY = (SE.colRowY[1] + SE.colRowY[2]) / 2
        for t = 0, 1 do
          local cx = SE.colX[t + 1]
          local headLay = 'seatTeam' .. (t + 1)
          out[#out + 1] = sh('mpSeatTeamHead' .. (t + 1), cx, SE.colHeadY, SE.colRowW,
            SE.colHeadH, M.mix(COL.card, S.teamColor(t), 0.5), nil, M.ROLE.seatTeam, headLay, true)
          out[#out + 1] = sh('mpSeatTeamBar' .. (t + 1), cx - SE.colRowW / 2 + 4, SE.colHeadY,
            8, SE.colHeadH, S.teamColor(t), nil, M.ROLE.seatTeam, headLay)
          out[#out + 1] = lbl('mpSeatTeamName' .. (t + 1), cx, SE.colHeadY, SE.colRowW - 40,
            S.copy((t == 0) and M.COPY_KEY.team.blue or M.COPY_KEY.team.red) or '',
            M.FONT.team, COL.ink, M.ROLE.seatTeam, headLay)
          if solo then
            -- 找该队实际那一对（缺省蓝=对1、红=对2），避免把红队的 solo 对画到蓝队列
            local rowI = t + 1
            for i = 1, 4 do
              local pi = m.pairs[i]
              if pi and pi.team == t then rowI = i break end
            end
            seatRow(rowI, cx, rowY, SE.colRowW, SE.colChipX, SE.colChipW,
              SE.colSlotX, SE.colSlotW, 'seatColRow' .. rowI, 'seatChip' .. rowI)
          else
            for j = 1, 2 do
              local i = t * 2 + j
              seatRow(i, cx, SE.colRowY[j], SE.colRowW, SE.colChipX, SE.colChipW,
                SE.colSlotX, SE.colSlotW, 'seatColRow' .. i, 'seatChip' .. i)
            end
          end
        end
        out[#out + 1] = lbl('mpSeatFill', 0, SE.fillY, 500,
          string.format(S.copy(M.COPY_KEY.seat.fillFmt) or '%d/%d',
            m.filledCount or 0, active),
          M.FONT.fill, COL.dim, M.ROLE.seatFill, 'seatFill')
      else
        for i = 1, 4 do
          local closed = seatRow(i, 0, SE.rowY[i], SE.rowW, SE.chipX, SE.chipW,
            SE.slotX, SE.slotW, 'seatRow' .. i, 'seatChip' .. i)
          out[#out + 1] = lbl('mpSeatStat' .. i, SE.statX, SE.rowY[i], SE.statW,
            closed and '' or (S.copy((m.pairs[i] or {}).filled
              and M.COPY_KEY.seat.pairFull or M.COPY_KEY.seat.pairWait) or ''),
            M.FONT.stat, COL.dim, M.ROLE.seatStatus, 'seatStat' .. i)
        end
      end
      -- P2/P8 键位帮助（用户 2026-12-09：「下面增加帮助说明——告诉玩家用什么键位」）。
      -- 观战者不画（M.SPECTATOR.hideHints）。位置 = 最后一对行与观战条之间的空带
      -- （v1.1 行组压到 -129 才腾出来：旧 4 行到 -155，中间只有 11 设计 px）。
      if not spec then
        out[#out + 1] = lbl('mpSeatHelp', 0, SE.helpY, 900,
          S.copy(M.COPY_KEY.seat.help) or '', M.FONT.help, COL.sub, M.ROLE.hint, 'seatHelp')
      end
      -- 观战席（§14 N5：观战者不占对槽）
      out[#out + 1] = sh('mpSeatSpec', 0, SE.specY, SE.rowW, SE.specH,
        M.mix(COL.card, COL.gray, 0.10), nil, M.ROLE.seatSpec, 'seatSpec', true)
      out[#out + 1] = lbl('mpSeatSpecT', 0, SE.specY, SE.rowW - 40,
        S.copy(M.COPY_KEY.seat.specHint) or '', M.FONT.spec, COL.dim, M.ROLE.seatSpec, 'seatSpec')
      -- 【T10c】随机分配（设计 §14 N3「自选 + 随机按钮兜底」）：
      -- 位置只由实测几何决定——合作座位屏最后一对行底 = -129、观战条顶 = -166；
      -- 底部提示行（-232）右侧是既够高（56 热区）又不压行/不压观战条的地方。
      -- v1.1（P6）：无可分配空槽（或观战者）⇒ 灰掉 + 「无空槽」+ 不可点。
      local canRand = (not spec) and (m.emptySlots or 0) > 0
      local rst = stateOn(M.HIT.RANDOM, canRand)
      local rdy = dyOn(M.HIT.RANDOM, canRand)
      local randLabel = ((m.emptySlots or 0) > 0)
        and (S.copy(M.COPY_KEY.seat.randomBtn) or '随机分配')
        or (S.copy(M.COPY_KEY.seat.randomNone) or '无空槽')
      local randBase = canRand and S.btnColor(rst, COL.gold)
        or S.tintColor(M.mix(COL.card, COL.gray, 0.34), rst, COL.gray)
      push(pil('mpSeatRand', SE.randX, SE.randY + rdy, SE.randW, SE.randH,
        randBase, M.ROLE.randomBtn, 'seatRandom'))
      out[#out + 1] = lbl('mpSeatRandT', SE.randX, SE.randY + rdy, SE.randW - 12,
        randLabel, M.FONT.rand, canRand and S.KIT.text or COL.dim,
        M.ROLE.randomBtn, 'seatRandom')
      addHit(M.HIT.RANDOM, 'mpHitSeatRand', SE.randX, SE.randY, SE.randW, SE.randH, canRand,
        COL.gold, 12, 12)
    end

    -- ③ 准备：按对列角色 + 就绪徽章
    local function readyScreen()
      local RD = M.READY
      local n = math.max(1, math.min(4, m.activePairs or 4))
      -- 行组按**本局对数**垂直居中（2026-12-07 补）：
      --   4 对时与旧 rowY 逐值一致（104/28/-48/-124 = 中心 -10、步距 76），2 人局不再只有顶部一行、
      --   卡身空一大块（T10 真机前出图看到「0/1 对已准备 + 一行 + 大片空白」）。
      local pitch = RD.rowY[1] - RD.rowY[2]        -- 76（由常量表反解，改表即跟着改）
      local centerY = RD.rowY[1] - (4 - 1) / 2 * pitch   -- -10（4 对时的组中心）
      local markOk = S.copy(M.COPY_KEY.ready.markOk) or '√'
      local markNo = S.copy(M.COPY_KEY.ready.markNo) or '×'
      -- 列文字：玩家号 + 角色 + 逐人勾/叉（P3 的界面面：一对里两个人各自确认，不按对糊一个）
      local function roleText(n2, fmtKey, isReady)
        if not (n2 and n2 > 0) then return S.copy(M.COPY_KEY.ready.empty) or '' end
        return string.format(S.copy(fmtKey) or '%d', n2) .. ' ' .. (isReady and markOk or markNo)
      end
      for i = 1, n do
        local p = m.pairs[i] or {}
        -- v1.2 1v1：solo 对两槽是同一玩家 ⇒ 只画一次玩家号+勾/叉（另一列留空，避免「5 √ | 5 √」）
        local soloDup = (m.mode == 1) and ((tonumber(p.rot) or 0) > 0) and p.rot == p.act
        local y = centerY + ((n + 1) / 2 - i) * pitch
        local mineRow = (not spec) and ((tonumber(me.pair) or -1) == (i - 1))
        out[#out + 1] = sh('mpReadyRow' .. i, 0, y, RD.rowW, RD.rowH,
          mineRow and M.mix(COL.band, S.pairColor(i), 0.16) or COL.band,
          nil, M.ROLE.readyRow, 'readyRow' .. i, true)
        push(pil('mpReadyChip' .. i, RD.chipX, y, RD.chipW, RD.chipH, S.pairColor(i),
          M.ROLE.readyChip, 'readyChip' .. i))
        out[#out + 1] = lbl('mpReadyChipT' .. i, RD.chipX, y, RD.chipW - 10,
          chipText(i, true), M.FONT.chip, COL.white, M.ROLE.readyChip, 'readyChip' .. i)
        out[#out + 1] = lbl('mpReadyRoleA' .. i, RD.roleX[1], y, RD.roleW,
          roleText(p.rot, M.COPY_KEY.ready.rotFmt, p.rotReady),
          M.FONT.role, COL.ink, M.ROLE.readyRole, 'readyRoleA' .. i)
        out[#out + 1] = lbl('mpReadyRoleB' .. i, RD.roleX[2], y, RD.roleW,
          soloDup and '' or roleText(p.act, M.COPY_KEY.ready.actFmt, p.actReady),
          M.FONT.role, COL.ink, M.ROLE.readyRole, 'readyRoleB' .. i)
        local rId = M.ID.ready(i)
        -- 可操作 = 「自己那一对」（与键盘路径同口径：scr_lobby.onAction 的 confirm 也是 me.pair+1）。
        -- 观战者（spec）没有自己的对 ⇒ 四行都不可操作，且**不画可点徽章**（P3）。
        local actionable = mineRow
        local rSt = stateOn(rId, actionable)
        local rDy = dyOn(rId, actionable)
        addHit(rId, 'mpHitReady' .. i, RD.badgeX, y, RD.badgeW, RD.badgeH, actionable,
          S.pairColor(i), 9, 12)
        if not spec then
          -- 徽章三态（P3）：自己那一行用第一人称；别人的行按该对人数给三态。
          local label, bg
          if actionable then
            if me.ready then
              label = S.copy(M.COPY_KEY.ready.selfCancel) or '取消准备'
              bg = M.mix(COL.card, COL.green, 0.34)
            else
              label = S.copy(M.COPY_KEY.ready.selfReady) or '我准备好了'
              bg = M.mix(COL.card, COL.gold, 0.26)
            end
          elseif p.bothReady or p.ready then
            label = S.copy(M.COPY_KEY.ready.yes) or '已准备'
            bg = M.mix(COL.card, COL.green, 0.34)
          elseif p.rotReady or p.actReady then
            label = S.copy(M.COPY_KEY.ready.oneReady) or '一人已备'
            bg = M.mix(COL.card, COL.gold, 0.20)
          else
            label = S.copy(M.COPY_KEY.ready.no) or '未准备'
            bg = M.mix(COL.card, COL.gray, 0.20)
          end
          push(pil('mpReadyBadge' .. i, RD.badgeX, y + rDy, RD.badgeW, RD.badgeH,
            S.tintColor(bg, rSt, COL.green), M.ROLE.readyBadge, 'readyBadge' .. i))
          out[#out + 1] = lbl('mpReadyBadgeT' .. i, RD.badgeX, y + rDy, RD.badgeW - 8,
            label, M.FONT.badge, COL.ink, M.ROLE.readyBadge, 'readyBadge' .. i)
        end
      end
    end

    -- ④ 倒计时：大数字 + 环形进度 + 模式/分组摘要
    local function countScreen()
      local CT = M.COUNT
      local accent = S.colorOf(m.mode)
      local lay = 'countDial'
      out[#out + 1] = sh('mpCountRingTrack', 0, CT.ringY, CT.ringD, CT.ringD,
        M.mix(COL.card, accent, 0.16), 'ring', M.ROLE.countRing, lay)
      local ringFill = sh('mpCountRingFill', 0, CT.ringY, CT.ringD, CT.ringD, accent, 'ring',
        M.ROLE.countRing, lay)
      ringFill.fill = { mode = 'r360', type = 'Top', amount = clamp01((m.left or 0) / 3) }
      out[#out + 1] = ringFill
      out[#out + 1] = lbl('mpCountDigit', 0, CT.digitY, 300,
        string.format('%d', m.countdown or 1), M.FONT.digit, COL.ink, M.ROLE.countDigit, lay)
      out[#out + 1] = lbl('mpCountSub', 0, CT.subY, 600,
        string.format(S.copy(M.COPY_KEY.count.subFmt) or '%d', m.countdown or 1),
        M.FONT.sub, COL.sub, M.ROLE.countSub, 'countSub')
      local sum
      if m.mode == 1 then
        sum = string.format(S.copy(M.COPY_KEY.count.summaryPvp) or '%d/%d',
          m.bluePairs or 0, m.redPairs or 0)
      else
        sum = string.format(S.copy(M.COPY_KEY.count.summaryCoop) or '%d/%d',
          m.activePairs or 1, m.players or 0)
      end
      -- P2：规则结果也要在倒计时屏说清楚（平票→合作 / 人数不足→合作 / 多数决）
      if m.modeNote and m.modeNote ~= '' then sum = sum .. ' · ' .. m.modeNote end
      out[#out + 1] = lbl('mpCountSum', 0, CT.sumY, 820, sum, M.FONT.sum, COL.dim,
        M.ROLE.countSum, 'countSum')
    end

    if stage == M.STAGE.VOTE then voteScreen()
    elseif stage == M.STAGE.SEAT then seatScreen()
    elseif stage == M.STAGE.READY then readyScreen()
    elseif stage == M.STAGE.COUNT then countScreen() end

    -- ===== 底部提示：观战者不显示操作提示，改「观战中 · 只能看，不能操作」=====
    local foot
    if spec then
      foot = S.copy(M.COPY_KEY.spectator) or ''
    else
      local hints = o.hints
      if type(hints) == 'table' then
        local parts = {}
        for i = 1, #hints do if hints[i] and hints[i] ~= '' then parts[#parts + 1] = tostring(hints[i]) end end
        foot = table.concat(parts, ' · ')
      elseif type(hints) == 'string' and hints ~= '' then
        foot = hints
      else
        local key = M.COPY_KEY[stageKey] and M.COPY_KEY[stageKey].hint
        foot = (key and S.copy(key)) or ''
      end
    end
    -- SEAT 屏底部右侧要让给「随机分配」按钮（T10c）：提示文字收窄 + 左移，其余三屏不动。
    local footX, footW = 0, 960
    if stage == M.STAGE.SEAT then footX, footW = -150, 640 end
    out[#out + 1] = lbl('mpLobbyFoot', footX, F.footY, footW, foot, M.FONT.hint,
      spec and COL.dim or COL.sub, M.ROLE.hint, 'foot')

    -- ===== 选中描边（键盘/手柄焦点）=====
    -- 只给**可操作**的那一项画：禁用的项（别人的槽 / 别人的准备键）不给圈——
    -- 「看起来选中了、点下去没反应」比没有圈更糟。
    for i = 1, #rims do
      local r = rims[i]
      if r.enabled and sFocus ~= nil and r.id == sFocus and r.accent then
        local pad, tk = 3, 3
        local hw = r.w / 2 + pad + tk / 2
        local hh = r.h / 2 + pad + tk / 2
        push({
          sh('mpHitRimT', r.x, r.y + hh, r.w + 2 * pad + 2 * tk, tk, r.accent, nil,
            M.ROLE.hitRim, 'hitRim', true),
          sh('mpHitRimB', r.x, r.y - hh, r.w + 2 * pad + 2 * tk, tk, r.accent, nil,
            M.ROLE.hitRim, 'hitRim', true),
          sh('mpHitRimL', r.x - hw, r.y, tk, r.h + 2 * pad, r.accent, nil,
            M.ROLE.hitRim, 'hitRim', true),
          sh('mpHitRimR', r.x + hw, r.y, tk, r.h + 2 * pad, r.accent, nil,
            M.ROLE.hitRim, 'hitRim', true),
        })
        break
      end
    end

    -- ===== 热区（tpl='hit'，层 'touch'）=====
    -- 每个可交互项**都出热区节点，不论当下是否可操作**。原因：render 只在**创建那一刻**
    -- 读 n.cursor / n.on（render.lua 的 create 分支），若按可操作性增删 cursor，
    -- 「先禁用、后启用」的项永远绑不上监听 —— 那是静默失效，日志一片绿。
    -- 所以统一带回调，**由控制器校验**（scr_lobby.activate：非自己那一对 / 已占槽一律不发信号）。
    local CUR_KINDS = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
    for i = 1, #hits do
      local h = hits[i]
      local on, cursor = {}, {}
      if o.onHover then
        on.CursorEnter = function() o.onHover(h.id, true) end
        on.CursorExit = function() o.onHover(h.id, false) end
      end
      if o.onPress then
        on.CursorDown = function() o.onPress(h.id, true) end
        on.CursorUp = function() o.onPress(h.id, false) end
      end
      if o.onActivate then
        on.CursorClick = function() o.onActivate(h.id) end
      end
      for k = 1, #CUR_KINDS do
        if on[CUR_KINDS[k]] then cursor[#cursor + 1] = CUR_KINDS[k] end
      end
      out[#out + 1] = {
        key = h.key, name = h.key, role = M.ROLE.hit, layer = M.LAYER.hit, tpl = 'hit',
        pos = { px(h.x), px(h.y) }, size = { px(h.w), px(h.h) },
        hitId = h.id, hitEnabled = h.enabled, container = true, layout = 'hit.' .. h.id,
        cursor = cursor, on = on,
      }
    end

    return out
  end

  S.parseId = M.parseId          -- hitId 反解（控制器用它分发动作；避免第二份词表）
  S.ID = M.ID
  S.signature = function(nodes) return M.signature(nodes) end
  S.redAudit = function(nodes, allow) return M.redAudit(nodes, allow) end
  S.isRed = function(c) return M.isRed(c) end

  return S
end

return M