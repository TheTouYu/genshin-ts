--[[==========================================================================
 tetris/view_lobby.lua —— 多人开局大厅四屏的**纯描述**（frame → node 数组）
 ----------------------------------------------------------------------------
 只回答一个问题：「大厅当前这一帧，在哪个矩形/圆里画什么颜色、写哪几个字」。
 不创建控件、不读引擎时间、不 require 任何 tetris 模块（config / layers / kit 由 spec 注入）。
 契约：Lua 5.3；不 print；不调用引擎 API；chunk 顶层只有表与函数；return M。

 ----------------------------------------------------------------------------
 一、三步屏（v1.3，设计真源 = docs/multiplayer-rules-v1.md §14.10；数据真源 = core_seatwire）
   VOTE(1) → SEAT(2)/READY(3) 合并同一屏 → COUNT(4) → PLAY(5)
   · 2026-12-10 用户裁决：SEAT 与 READY 合并成一屏（「这个页面完全可以不要，再加个准备不就行了」）；
     1v1 对抗由服务端自动分座，屏上只画对阵；合作/多队画角色卡（★/▲ 图标徽章 + P 号胶囊）；
     2026-12-14 起双人合作职责卡用文字写明职责/键位/队友职责 + 整卡点击「点击选择」与认领反馈；
     所有高亮一律圆角胶囊填充，删除了旧版的 4 条直线选中描边（用户：「又是方框，不要再出现了」）。
   以下为 v1.2 及更早的说明（四屏结构已由上面替代；COUNT/VOTE 仍适用）：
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
   任何一次漂移都会报红。me 的 team：显式给 teamOfPair 时**原样透传**（与 assignFor 完全一致），
   **不给时取 pairs[pair].team**（画版式的同一份队伍归属）——真实调用方 scr_lobby 不传 teamOfPair，
   旧实现缺省 0 ⇒ 1v1 全员都命中 team0，移动端「你」落在 P5 卡上（2026-12-10 修）；
   pairs[i].team 才是「画版式用的队伍归属」，对抗模式缺省按设计 §14.2 ② 前两对蓝 / 后两对红。

   left（剩余秒）按本地时间校正：left - max(0, now - recvAt)，clamp >= 0；
   服务端倒计时 1Hz 且**不进 version**（multiplayer-server-data §4.3）⇒ 屏上必须自己走表。

 ----------------------------------------------------------------------------
 三、文案：单一来源 config.COPY.lobby（63 条键，v1.4 起），模块 M.TEXT 只做缺键兜底
   所有字符串走 S.copy('lobby…')：先查注入的 config.COPY，缺键才用 M.TEXT。
   M.COPY_KEY 把语义位映射到点路径；测试逐条断言 ① config 覆盖全部 63 条、② M.TEXT 也覆盖、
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

 六、v1.4（2026-12-10，服务端图 v1.4 契约；客户端只显示、不裁决）
   · waiting（seatwire 的 seatHi bit29）：服务端还在等在场玩家客户端载入 ⇒ **投票倒计时不开始**。
     屏上：倒计时胶囊改「等待队友进入房间…」（不显示秒数）+ 下方一行小字「队友进入后开始 20 秒投票」；
     两张模式卡仍可点（服务端允许等待期投票/改票），等待文案优先于秒数。
   · 平票（coopVotes == pvpVotes > 0）：服务端**不再自动按合作开局**，20s 到点重置、票保留、可改票。
     屏上：模式卡下方一行金色提示 —— 2 人局写明「你=… / 对方=…」让双方点同一张卡；人数 >2 用泛化文案。
   · 文案键 6 条：lobby.vote.{waiting,waitHint,tieFmt,tieGeneric,modeShortCoop,modeShortPvp}。

 七、几何：设计单位 1280×720 板，卡 960×560，k = clamp(min(W/1280, H/720), 1, 2)
   1600×900 / 1280×720 / 2100×900 三画布都装得下（k=1.25 / 1 / 1.25）。
   节点带两个测试用字段（render 不读，纯判据）：
     layout    最小版面单元 id —— 同一 layout 内 pill 与字**允许重叠**（字压在胶囊上）；
               不同 layout 的两个非容器节点**必须零重叠**（V.overlap == 0）。
     container 卡底/行底/队头底这类「底」节点，是容器，不参与两两重叠判据。
   节点预算：每屏 ≤ 130（实测 VOTE 45–53（含 v1.4 等待/平票提示）/ SEAT 合作 73、对抗 89 / READY ~63 / COUNT 22）。

 坐标口径：**画布中心原点、y 向上**（与 view_* / mp_common 一致）。
 层：卡骨架 panel(50) → 卡内内容 card(60)。**不用 wash**（wash=10 在 hud 之下；
 view_settle 踩过「遮罩用 wash 罩不住对局屏」，大厅虽然是整屏唯一层，也统一走 panel 当底）。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.5-window'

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
  -- v1.3 合并屏（选择位置 + 准备同屏）
  readyPill = 'readyPill', seatCard = 'seatCard', seatIcon = 'seatIcon',
  seatMark = 'seatMark', teamCard = 'teamCard', vs = 'vs', meTag = 'meTag',
  readyBtn = 'readyBtn',
  -- v1.4 VOTE 提示带（等待载入 / 平票统一模式；只出文字，不出方形描边）
  notice = 'notice',
}

-- ===== 卡与字号（**设计单位**；改版面只改这几张表）=====
M.CARD = { W = 960, H = 560, R = 26, BASE_W = 1280, BASE_H = 720, KMIN = 1, KMAX = 2 }
-- 字号下限：引擎小字号会静默回落（view_skill/view_pair 的教训）。pc 12 / mobile 13。
M.FONT_MIN = { pc = 12, mobile = 13 }
M.FONT = {
  title = 38, eyebrow = 15, hint = 18,
  modeName = 30, modeDesc = 15, votes = 26, time = 22,
  chip = 16, slot = 15, stat = 15, team = 22, fill = 16, spec = 15, rand = 17,
  role = 16, badge = 14, help = 14,
  chipBig = 32, vs = 42, readyBtn = 20,
  digit = 120, sub = 20, sum = 17,
}

-- 卡骨架（共用卡的所有 y 只在这里出现一次）
M.FRAME = {
  topBarY = 271, topBarW = 880, topBarH = 8,
  rimT = 278.5, rimB = -278.5, rimL = -478.5, rimR = 478.5, rimW = 954, rimH = 554, rimT2 = 3,
  titleY = 226, eyebrowY = 176, ruleY = 146, ruleW = 820,
  footY = -232,
}

-- v11：窗口 chrome / 两档透明度 / 最小化 / 置顶全部上移到 lua/tetris/shell.lua（§14.13.6）。
-- 本模块只产出**窗口内容**（卡内文字/卡片/热区），不再画窗框、不再处理 alpha/minimized。

-- VOTE 屏（两张模式卡 + 倒计时胶囊）
M.VOTE = {
  cardX = { -210, 210 }, cardY = 18, cardW = 396, cardH = 248, cardR = 26,
  accentY = 126, accentW = 300, accentH = 8,
  nameY = 90, nameW = 340, descY = 48, countY = 4,
  barY = -36, barW = 300, barH = 10,
  mineY = -78, mineCheckDX = -60, mineTextDX = 12, mineTextW = 124,
  timeY = -148, timeW = 300, timeH = 44,
  -- v1.4 提示带：模式卡底（18-124=-106）与倒计时胶囊（-148±20）之下、底注（-232）之上的空档。
  -- 只放**一行**：等待小字或平票提示二选一（平票优先；两者互斥场景：平票 = 都已经投过票）。
  noticeY = -190, noticeW = 880, noticeFont = 16, waitFont = 14,
}

-- 第二步屏（SEAT + READY 合并成同一屏：「选位置 + 准备」不再分两页，用户 2026-12-10 裁决）
-- 三种版式由 model 决定：solo1v1（1v1 两队对阵） / coop 单人队（两张角色卡） / 多队（两列队伍）。
M.SEAT = {
  readyPillY = 116, readyPillW = 340, readyPillH = 36,
  -- 合作单人队：两张角色卡（★旋转手 / ▲行动手）
  cardW = 330, cardH = 150, cardR = 26, cardY = 14,
  cardX = { -180, 180 },
  iconDX = -104, iconY = 18, iconFont = 46,
  chipDX = 46, chipY = 16, chipW = 172, chipH = 58,
  markDX = 128, markY = 56, markFont = 20,
  -- 1v1：两张队伍卡（蓝队/红队各 1 人）
  teamW = 360, teamH = 172, teamR = 28, teamY = 8,
  teamX = { -218, 218 },
  teamNameY = 58, teamChipY = 0, teamChipW = 220, teamChipH = 66,
  meTagY = 62,
  -- 多队（4 人起 2v2，2026-12-10 用户「图二的 UI 没组好」后按图一卡面语言重排）：
  --   两行（一队一行：队头胶囊 + 两张 320×104 角色卡），顶部一行三件（已准备 / 随机 / 就绪）。
  --   4 人 = 每队 1 对（2 张卡）；8 人（每队 2 对）不在 v1 范围（需要另排 2×2，别在这里硬堆）。
  mtRowY = { 38, -90 },
  mtHeadX = -332, mtHeadW = 138, mtHeadH = 40,
  mtCardX = { -90, 242 }, mtCardW = 320, mtCardH = 104,
  mtRandX = -330, mtRandW = 180, mtRandH = 48,
  mtBtnX = 330, mtBtnW = 240, mtBtnH = 48,
  -- 底部（单人队 / 多队共用 help/spec 位置；多队卡片多一行，所以整体下移）
  helpY = -96, specY = -138,
  mtHelpY = -160, mtSpecY = -196,
  randX = -320, randY = -188, randW = 200, randH = 44,
  readyX = 300, readyY = -188, readyW = 260, readyH = 52,
  readyYSolo = -152,
  -- 2026-12-14 双人合作职责卡（330×150）：标题行 + 职责/键位/队友三行 + 整卡点击提示。
  -- 全部是卡心相对坐标；行高按字号 12/14 的引擎框高口径（ceil(font×1.45+6)）排，卡内不溢出。
  detail = {
    headerY = 53, iconDX = -140, iconD = 36, iconFont = 24,
    nameDX = -68, nameW = 100, nameFont = 18,
    chipDX = 102, chipW = 96, chipH = 40, chipFont = 22,
    meX = 18, meW = 46, meH = 24, meFont = 12,
    dutyY = 17, keysY = -8, mateY = -33, promptY = -57,
    lineFont = 12, promptFont = 14, promptW = 300, promptH = 28,
    lineW = 306,
  },
}

-- 兼容：旧版 READY 屏的行版式常量（合并屏不再使用；保留防外部引用 nil）
M.READY = { rowH = 62, rowW = 830, chipW = 88, chipH = 38, badgeW = 150, badgeH = 32 }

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
  -- v11 窗口壳：win = 整窗（hover 聚合用，不产生动作；无后缀，先于正则分支）；
  -- win.min = 右上「—」
  if s == 'win' then return 'win', 0 end
  if a == 'win' then
    if b == 'min' then return 'min', 0 end
    return 'win', 0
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
    -- v1.4（服务端图 v1.4）：等待客户端载入 / 平票不自动开局
    waiting = 'lobby.vote.waiting',          -- 倒计时胶囊里的等待文案（不显示秒数）
    waitHint = 'lobby.vote.waitHint',        -- 胶囊下一行小字（载入后开始 20 秒投票）
    tieFmt = 'lobby.vote.tieFmt',            -- 2 人局平票：你=%s · 对方=%s（短模式名）
    tieGeneric = 'lobby.vote.tieGeneric',    -- 多人/方向未知时的泛化平票提示
    modeShortCoop = 'lobby.vote.modeShortCoop',   -- 短模式名「合作」
    modeShortPvp = 'lobby.vote.modeShortPvp',     -- 短模式名「1v1」
  },
  seat = {
    hint = 'lobby.seat.hint', specHint = 'lobby.seat.specHint', specSeat = 'lobby.seat.specSeat',
    roleRot = 'lobby.seat.roleRot', roleAct = 'lobby.seat.roleAct',
    empty = 'lobby.seat.empty', unclaimed = 'lobby.seat.unclaimed',
    pFmt = 'lobby.seat.pFmt', vs = 'lobby.seat.vs', meTag = 'lobby.seat.meTag',
    autoAssign = 'lobby.seat.autoAssign',
    randomBtn = 'lobby.seat.randomBtn', randomNone = 'lobby.seat.randomNone',
    help = 'lobby.seat.help', helpSolo = 'lobby.seat.helpSolo',
    -- v2.1（2026-12-10 真机「移动端的文案是错误的」）：触屏端图例写 pad 按钮名，不写 W/G/Z/空格。
    helpM = 'lobby.seat.helpMobile', helpSoloM = 'lobby.seat.helpSoloMobile',
    closed = 'lobby.seat.closed',
    pairFull = 'lobby.seat.pairFull', pairWait = 'lobby.seat.pairWait',
    -- 2026-12-14 职责卡：职责 / 键位 / 队友职责 / 整卡点击与认领反馈
    dutyRot = 'lobby.seat.dutyRot', dutyAct = 'lobby.seat.dutyAct',
    dutyRotM = 'lobby.seat.dutyRotMobile', dutyActM = 'lobby.seat.dutyActMobile',
    keysRot = 'lobby.seat.keysRot', keysAct = 'lobby.seat.keysAct',
    keysRotM = 'lobby.seat.keysRotMobile', keysActM = 'lobby.seat.keysActMobile',
    mateRot = 'lobby.seat.mateRot', mateAct = 'lobby.seat.mateAct',
    mateRotM = 'lobby.seat.mateRotMobile', mateActM = 'lobby.seat.mateActMobile',
    pick = 'lobby.seat.pick', claimPending = 'lobby.seat.claimPending',
    mySeat = 'lobby.seat.mySeat', mateClaimed = 'lobby.seat.mateClaimed',
    waitMate = 'lobby.seat.waitMate', waitFill = 'lobby.seat.waitFill',
    readyDone = 'lobby.seat.readyDone',
  },
  ready = {
    personFmt = 'lobby.ready.personFmt', teamFmt = 'lobby.ready.teamFmt',
    btnReady = 'lobby.ready.btnReady', btnCancel = 'lobby.ready.btnCancel',
    btnWait = 'lobby.ready.btnWait', waitHint = 'lobby.ready.waitHint',
    markOk = 'lobby.ready.markOk', markNo = 'lobby.ready.markNo',
    hint = 'lobby.ready.hint',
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
    title = { vote = '选择玩法', seat = '选择位置', ready = '准备开始', count = '即将开始' },
    eyebrow = {
      vote = '大厅 · 第 1 步 / 3', seat = '大厅 · 第 2 步 / 3',
      ready = '大厅 · 第 2 步 / 3', count = '大厅 · 第 3 步 / 3',
    },
    mode = {
      coop = '合作 vs AI', coopDesc = '两人共控一块盘 · 行动手/旋转手分工',
      pvp = '1v1 对抗', pvpDesc = '两人各控一块盘 · 谁顶死谁输',
    },
    vote = {
      countFmt = '%d/%d 票', leftFmt = '还剩 %d 秒',
      hint = '点卡片投票，可改选 · 倒计时结束按多数票开局', mine = '你的选择',
      need4 = '当前人数无法组队',
      waiting = '等待队友进入房间…', waitHint = '队友进入后开始 20 秒投票',
      tieFmt = '你们选了不同模式：你=%s · 对方=%s · 请点同一张卡统一（不会自动开局）',
      tieGeneric = '票数相同 · 请统一模式后再开局（不会自动开局）',
      modeShortCoop = '合作', modeShortPvp = '1v1',
    },
    seat = {
      hint = '点击角色卡选择职责 · 自己的位置不能改 · 随机分配兜底',
      specHint = '观战席 · 观战者不占位置', specSeat = '观战席',
      roleRot = '旋转手', roleAct = '行动手',
      empty = '空', unclaimed = '未选择',
      pFmt = 'P%d',
      vs = 'VS', meTag = '你',
      autoAssign = '队伍已自动分配 · 两人各控一块盘',
      randomBtn = '随机分配', randomNone = '无空槽',
      help = '▲行动手：左移/右移/加速下落/直接落下 ｜ ★旋转手：旋转/存取方块/技能',
      helpSolo = '全操作：← → 左移/右移 · ↑ 旋转 · ↓ 加速下落 · 空格 直接落下 · G 存取方块 · Z 技能',
      -- v2.1：移动端图例缺省（触屏端不写键盘键名；config.COPY.lobby.seat.helpMobile 同文）
      helpMobile = '▲行动手：左移/右移/加速/直落 ｜ ★旋转手：旋转/存取/技能',
      helpSoloMobile = '全操作：左移 · 右移 · 旋转 · 加速 · 直落 · 存取 · 技能',
      closed = '本局不开放',
      pairFull = '两人齐', pairWait = '待补位',
      dutyRot = '职责：旋转 · 存取方块 · 技能',
      dutyAct = '职责：左移 · 右移 · 加速下落 · 直接落下',
      dutyRotMobile = '职责：旋转 · 存取 · 技能',
      dutyActMobile = '职责：左移 · 右移 · 加速 · 直落',
      keysRot = '↑ 旋转 · G 存取方块 · Z 技能',
      keysAct = '← → 左移/右移 · ↓ 加速下落 · 空格 直接落下',
      keysRotMobile = '旋转 · 存取 · 技能',
      keysActMobile = '左移 · 右移 · 加速 · 直落',
      mateRot = '队友 旋转手：旋转/存取方块/技能',
      mateAct = '队友 行动手：左移/右移/加速下落/直接落下',
      mateRotMobile = '队友 旋转手：旋转/存取/技能',
      mateActMobile = '队友 行动手：左移/右移/加速/直落',
      pick = '点击选择',
      claimPending = '认领中…',
      mySeat = '你的位置',
      mateClaimed = '队友已认领',
      waitMate = '等待队友认领',
      waitFill = '待补位',
      readyDone = '已准备',
    },
    ready = {
      personFmt = '%d/%d 人已准备',
      teamFmt = '%d/%d 队已准备',
      btnReady = '我准备好了', btnCancel = '取消准备', btnWait = '等待就位',
      waitHint = '两人入座后开始准备',
      markOk = '√', markNo = '○',
      hint = '各自确认 · 全员就绪后 3 秒开局',
    },
    modeNote = {
      tie = '平票 · 按合作开局',
      forcedCoop = '人数不够组队 · 本局按合作',
      majorityCoop = '多数决 · 合作',
      majorityPvp = '多数决 · 对抗',
    },
    count = {
      subFmt = '%d 秒后开局', hint = '倒计时结束 · 自动进入对局',
      summaryCoop = '合作 vs AI · %d 人共守一盘', summaryPvp = '1v1 对抗 · 蓝队 %d / 红队 %d',
    },
    team = { blue = '蓝队', red = '红队' },
    spectator = '观战中 · 只能看，不能操作',
    meFmt = '你的位置：%s',
    seatFmt = '%s · %s',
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

  -- 半圆的直径边贴着中段，实际填充没有交叠，也不会在接缝处缺角。
  local function pill(key, x, y, w, h, color, layer, role, layout)
    if w == h then
      return { shape(key .. 'B', x, y, w, h, color, 'circle', layer, role, layout) }
    end
    local horizontal = w > h
    local d = math.min(w, h)
    local mid = math.abs(w - h)
    local dx, dy = horizontal and mid / 2 or 0, horizontal and 0 or mid / 2
    local body = shape(key .. 'B', x, y, horizontal and mid or w, horizontal and h or mid, color, nil, layer, role, layout)
    local first = shape(key .. 'L', x - dx, y - dy, d, d, color, 'circle', layer, role, layout)
    local last = shape(key .. 'R', x + dx, y + dy, d, d, color, 'circle', layer, role, layout)
    -- r360 从指定边顺时针扫过 180°。
    first.fill = { mode = 'r360', type = horizontal and 'Bottom' or 'Right', amount = 0.5 }
    last.fill = { mode = 'r360', type = horizontal and 'Top' or 'Left', amount = 0.5 }
    return { body, first, last }
  end
  S.pill = pill

  -- 圆角矩形 = 中段 + 左右侧条 + 四个四分之一圆。
  -- 面、边条与裁角仅在切线上相接，半透明时不会在接缝叠色。
  local function rrect(key, x, y, w, h, r, color, layer, role, layout, container)
    r = math.max(0, math.min(r or 18, math.min(w, h) / 2))
    local bodyW, bodyH = math.max(0, w - 2 * r), math.max(0, h - 2 * r)
    local out = { shape(key .. 'B', x, y, bodyW, h, color, nil, layer, role, layout, container) }
    if r > 0 then
      out[#out + 1] = shape(key .. 'LB', x - w / 2 + r / 2, y, r, bodyH, color, nil,
        layer, role, layout, container)
      out[#out + 1] = shape(key .. 'RB', x + w / 2 - r / 2, y, r, bodyH, color, nil,
        layer, role, layout, container)
      for _, sy in ipairs({ -1, 1 }) do
        for _, sx in ipairs({ -1, 1 }) do
          out[#out + 1] = shape(key .. 'C' .. sy .. sx,
            x + sx * (w / 2 - r), y + sy * (h / 2 - r), 2 * r, 2 * r, color,
            'circle', layer, role, layout, container)
          local start = sy > 0 and (sx < 0 and 'Left' or 'Top')
            or (sx < 0 and 'Bottom' or 'Right')
          out[#out].fill = { mode = 'r360', type = start, amount = 0.25 }
        end
      end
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
          -- v1.4 修（2026-12-10 移动端「你」落 P5）：me.team 必须与画版式的 pairsOut 同源。
          -- 真实调用方 scr_lobby.S.model 只传 frame，不传 teamOfPair ⇒ 旧写法恒 0，
          -- 1v1 里所有玩家（包括 P1）都被画到 team0（P5 的蓝队卡）上。
          -- 显式 teamOfPair 仍优先（tests-lua 的 assignFor 逐字段对拍依赖这条约定）。
          me.team = (o.teamOfPair and o.teamOfPair[pairIdx + 1])
            or (pairsOut[pairIdx + 1] and pairsOut[pairIdx + 1].team) or 0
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
      -- 2026-12-14：SEAT 阶段有人已入座但本局还有空槽时，未入座玩家不是观战者
      -- （否则先手认领后，后手会被判成观战、职责卡失去可点提示与认领入口）。
      -- 只有「本局有效槽位已坐满且自己不在表内」才判观战（真落单者 / N5）。
      local anySlot, anyFree = false, false
      for i = 1, 8 do
        if (tonumber(slots[i]) or 0) > 0 then anySlot = true break end
      end
      for i = 1, active * 2 do
        if (tonumber(slots[i]) or 0) == 0 then anyFree = true break end
      end
      me.spectator = (stage >= 2 and anySlot and not anyFree) and 1 or 0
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

    -- ===== v1.3（2026-12-10 用户裁决）第二步屏的新派生量 =====
    -- 1v1：2 人对抗 = 两个 solo 对（同一玩家双填一对两槽），服务端自动分座 ⇒ 屏上只画对阵。
    local solo1v1 = (mode == 1 and players == 2)
    local activePersons = 0
    for i = 1, 8 do
      if i <= active * 2 and (tonumber(slots[i]) or 0) > 0 then activePersons = activePersons + 1 end
    end
    -- 分母 = 本局应该坐满的人数（2 人合作 = 2；1 人 = 1；3 人合作 = 2 在座 + 1 观战）
    local expectPersons = active * 2
    if players > 0 and players < expectPersons then expectPersons = players end
    if expectPersons < activePersons then expectPersons = activePersons end
    local activePersonsTotal = expectPersons
    local readyTeams = 0
    for i = 1, 4 do
      if i <= active and pairsOut[i].bothReady then readyTeams = readyTeams + 1 end
    end
    local myNo = tonumber(playerNo) or 0
    local modeKey = (mode == 1) and 'pvp' or 'coop'
    local roleName = (me.role == 0)
      and (S.copy(M.COPY_KEY.seat.roleRot) or '旋转手')
      or (S.copy(M.COPY_KEY.seat.roleAct) or '行动手')
    local function pTag(n)
      return string.format(S.copy(M.COPY_KEY.seat.pFmt) or 'P%d', n)
    end
    local unclaimed = S.copy(M.COPY_KEY.seat.unclaimed) or '未选择'
    -- me.seatLabel（眉标「你的位置：…」）：1v1 = 队伍 · P 号；合作 = 角色 · P 号；没坐下 = 未选择
    local seatLabel
    local seatedNow = (tonumber(me.slot) or 0) > 0
    if me.spectator == 1 then
      seatLabel = S.copy(M.COPY_KEY.seat.specSeat) or '观战席'
    elseif seatedNow and myNo > 0 and solo1v1 then
      local teamName = S.copy((me.team == 1) and M.COPY_KEY.team.red or M.COPY_KEY.team.blue) or ''
      seatLabel = string.format(S.copy(M.COPY_KEY.seatFmt) or '%s · %s', teamName, pTag(myNo))
    elseif seatedNow and myNo > 0 then
      seatLabel = string.format(S.copy(M.COPY_KEY.seatFmt) or '%s · %s', roleName, pTag(myNo))
    else
      seatLabel = unclaimed
    end
    me.playerNo = myNo
    me.solo1v1 = solo1v1
    local pairTag = nil
    if me.spectator == 0 and seatedNow then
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
      -- v1.4：服务端在等在场玩家客户端载入（seatHi bit29）⇒ 投票倒计时不开始，屏上改等待文案。
      waiting = (tonumber(frame.waiting) == 1),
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
      solo1v1 = solo1v1,
      activePersons = activePersonsTotal,
      readyTeams = readyTeams,
      myNo = myNo,
      spectator = (me.spectator == 1),
      -- 卡死兜底（2026-12-11 复核）：left <= 0 时**如实给 0**，不再 clamp 成 1。
      -- 服务端 COUNT 在 left <= 1 就转 PLAY ⇒ 正常不会出现 0；一旦出现就是 A→B 交接卡住/掉线，
      -- 屏上若还写「1 秒后开局」会永久自相矛盾（环已空、数字仍是 1，见 .scratch/mp-shell/probe-count.mjs）。
      countdown = (stage == M.STAGE.COUNT)
        and (left <= 0 and 0 or math.max(1, math.min(3, math.ceil(left - 0.001)))) or 0,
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
      if m.preview then return end
      if m.pending and (stage ~= M.STAGE.VOTE
        or id == M.ID.vote(m.pending.arg + 1)) then enabled = false end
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

    -- ===== 卡内内容 + 标题（窗框/chrome/最小化键由 lua/tetris/shell.lua 画）=====
    local F = M.FRAME
    local ruleColor = stage == M.STAGE.VOTE and M.mix(COL.card, COL.dim, 0.18) or COL.goldDeep
    out[#out + 1] = sh('mpLobbyRule', 0, F.ruleY, F.ruleW, 2, ruleColor, nil,
      M.ROLE.rule, 'rule', true)
    out[#out + 1] = lbl('mpLobbyTitleT', 0, F.titleY, 840,
      S.copy(M.COPY_KEY.title[stageKey]) or '', M.FONT.title, COL.ink, M.ROLE.title, 'title')
    -- 眉标：阶段步数 ·（非投票屏：你的位置）·（规则结果）
    -- 已准备计数不在这里——它是第二步屏顶部的圆角高亮胶囊（用户 2026-12-10 第 1 条）。
    local eyebrow = S.copy(M.COPY_KEY.eyebrow[stageKey]) or ''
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
      -- 1 人/3 人无法组成两队，禁用卡使用灰底和人数说明。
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
          desc = S.copy(M.COPY_KEY.vote.need4) or '当前人数无法组队'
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
          out[#out + 1] = lbl('mpVoteMine' .. i .. 'Check', x + V.mineCheckDX, V.mineY + vdy, 28,
            '√', M.FONT.chip, COL.ink, M.ROLE.mine, 'voteMine' .. i)
          out[#out + 1] = lbl('mpVoteMineT' .. i, x + V.mineTextDX, V.mineY + vdy, V.mineTextW,
            S.copy(M.COPY_KEY.vote.mine) or '', M.FONT.chip, COL.ink, M.ROLE.mine,
            'voteMine' .. i)
        end
      end
      push(rrect('mpVoteTime', 0, px(V.timeY), px(V.timeW), px(V.timeH), px(14),
        M.mix(COL.card, COL.dim, 0.08), M.LAYER.shape, M.ROLE.time, 'voteTime', true))
      -- v1.4：waiting=1 ⇒ 倒计时还没开始，胶囊写等待文案、**不显示秒数**（服务端 v1.4 开倒计时条件）
      local pillText
      if m.waiting then
        pillText = S.copy(M.COPY_KEY.vote.waiting) or ''
      else
        pillText = string.format(S.copy(M.COPY_KEY.vote.leftFmt) or '%d',
          math.max(0, math.ceil((m.left or 0) - 0.001)))
      end
      out[#out + 1] = lbl('mpVoteTimeT', 0, V.timeY, V.timeW - 8, pillText,
        M.FONT.time, COL.ink, M.ROLE.time, 'voteTime')

      -- v1.4 提示带：模式卡/倒计时胶囊下方一行字（不压卡片；无方形描边，只出文字）。
      --   · 平票（双方都有票且相等）：服务端不推进、20s 重置、票保留 ⇒ 必须让玩家知道要统一模式。
      --     2 人局且知道自己投了哪边 ⇒ 写方向（你=… · 对方=…）；否则（多人/方向未知）写泛化文案。
      --   · 等待载入：只写「队友进入后开始 20 秒投票」小字。
      --   · 两者同时出现时平票优先（平票意味着票都投过了，等待小字让位给更重要的行动提示）。
      local coopN, pvpN = tonumber(m.votes.coop) or 0, tonumber(m.votes.pvp) or 0
      local tie = (coopN > 0 and pvpN > 0 and coopN == pvpN)
      local noticeText, noticeColor, noticeKey
      if tie then
        local shortCoop = S.copy(M.COPY_KEY.vote.modeShortCoop) or '合作'
        local shortPvp = S.copy(M.COPY_KEY.vote.modeShortPvp) or '1v1'
        if m.players == 2 and myVote ~= nil then
          local mineVote = (myVote == 0) and shortCoop or shortPvp
          local theirVote = (myVote == 0) and shortPvp or shortCoop
          noticeText = string.format(S.copy(M.COPY_KEY.vote.tieFmt) or '你=%s · 对方=%s',
            mineVote, theirVote)
        else
          noticeText = S.copy(M.COPY_KEY.vote.tieGeneric) or ''
        end
        noticeColor, noticeKey = COL.goldDeep, 'mpVoteTieHint'
      elseif m.preview then
        noticeText = S.copy('lobby.needPlayersPreview')
          or S.copy(M.COPY_KEY.vote.waitHint) or '等待其他玩家加入后开始'
        noticeColor, noticeKey = COL.dim, 'mpVoteWaitHint'
      elseif m.waiting then
        noticeText = S.copy(M.COPY_KEY.vote.waitHint) or ''
        noticeColor, noticeKey = COL.dim, 'mpVoteWaitHint'
      end
      if noticeText ~= nil and noticeText ~= '' then
        out[#out + 1] = lbl(noticeKey, 0, V.noticeY, V.noticeW, noticeText,
          tie and V.noticeFont or V.waitFont, noticeColor, M.ROLE.notice, 'voteNotice')
      end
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

    -- ② 第二步：选位置 + 准备（同一屏；v1.3 用户 2026-12-10 裁决）
    --   · 1v1（solo1v1）：服务端自动分座 ⇒ 只画「蓝队 P1 VS 红队 P2」+ 准备按钮（不再让玩家选座）。
    --   · 合作单人队：两张角色卡（★旋转手/▲行动手），认领位置后同一屏就绪。
    --   · 多队（activePairs>=2）：两列队伍，每队角色卡；顶部高亮「X/Y 队已准备」。
    -- 视觉：所有高亮一律**圆角胶囊填充**（用户 2026-12-10：「又是方框，不要再出现了」——
    -- 本函数不再画方形选中框；焦点态也只改填充色）。
    local function seatScreen()
      local SE = M.SEAT
      local active = m.activePairs or 1
      local solo = m.solo1v1 == true
      local teamsMode = solo or active > 1
      local markOk = S.copy(M.COPY_KEY.ready.markOk) or '√'
      local markNo = S.copy(M.COPY_KEY.ready.markNo) or '○'
      local emptyTag = S.copy(M.COPY_KEY.seat.empty) or '空'
      local function pTag(no) return string.format(S.copy(M.COPY_KEY.seat.pFmt) or 'P%d', no) end

      -- 顶部「已准备」胶囊：多队伍按「队」计、单人队按「人」计
      -- （用户 2026-12-10 第 1 条：多支队伍要全部准备好，最上面高亮「0/4 对已准备」）
      local allReady, pillText
      if teamsMode then
        allReady = (m.readyTeams or 0) >= active
        pillText = string.format(S.copy(M.COPY_KEY.ready.teamFmt) or '%d/%d 队已准备',
          m.readyTeams or 0, active)
      else
        allReady = (m.readyPersons or 0) >= math.max(1, m.activePersons or 2)
        pillText = string.format(S.copy(M.COPY_KEY.ready.personFmt) or '%d/%d 人已准备',
          m.readyPersons or 0, m.activePersons or 2)
      end
      local pillAccent = S.colorOf(m.mode)
      push(pil('mpSeatReadyPill', 0, SE.readyPillY, SE.readyPillW, SE.readyPillH,
        allReady and M.mix(COL.card, COL.green, 0.50) or M.mix(COL.card, pillAccent, 0.42),
        M.ROLE.readyPill, 'seatReadyPill'))
      out[#out + 1] = lbl('mpSeatReadyPillT', 0, SE.readyPillY, SE.readyPillW - 16,
        pillText, M.FONT.fill, COL.ink, M.ROLE.readyPill, 'seatReadyPill')

      -- 一张角色卡（合作/多队共用）：圆角卡底 + 角色图标徽章（★/▲）+ 玩家号胶囊 + 就绪勾
      -- 颜色按**角色**区分（★ = 对色 1 / ▲ = 对色 2），不是按对——用户 2026-12-10 要让分工一眼看得出。
      local function roleCard(pairIdx, roleIdx, x, y, w, h, opts)
        opts = opts or {}
        local p = m.pairs[pairIdx] or {}
        local no, ready
        if roleIdx == 0 then
          no, ready = (tonumber(p.rot) or 0), (p.rotReady == true)
        else
          no, ready = (tonumber(p.act) or 0), (p.actReady == true)
        end
        local mine = (not spec) and (me.slot ~= nil) and (tonumber(me.pair) == pairIdx - 1)
          and (tonumber(me.role) == roleIdx)
        -- 合作单人队：★/▲ 用不同对色区分分工；多队：同一队两张卡用**队伍色**（队伍身份优先）
        local accent = opts.accent or S.pairColor(pairIdx + roleIdx)
        local lay = 'seatCard' .. pairIdx .. ((roleIdx == 0) and 'a' or 'b')
        local key = 'mpSeatCard' .. pairIdx .. ((roleIdx == 0) and 'a' or 'b')
        -- 三态（T10c 口径）：可认领的卡 hover/press 只通过**圆角填充色 + 按下下沉**表达；
        -- 已占/不可点/1v1 自动分座 ⇒ 恒常态（不给"看着能点"的反馈）。
        local slot = (pairIdx - 1) * 2 + roleIdx + 1
        local canClaim = (not spec) and (not solo) and (stage == M.STAGE.SEAT)
          and no == 0 and pairIdx <= active and me.slot == nil
        local sid = M.ID.seat(slot)
        local st = stateOn(sid, canClaim)
        local sdy = dyOn(sid, canClaim)
        local detail = opts.detail == true
        local baseTint
        if no > 0 then baseTint = mine and 0.30 or 0.20
        elseif canClaim then baseTint = 0.16
        else baseTint = 0.06 end
        y = y + sdy
        -- ⚠ rrect 是**设备 px 工厂**（不是 px() 包装）：这里必须显式 px()，否则卡片按 1/k 缩小、
        -- 而图标/胶囊按设计单位放大 ⇒ 卡面与内容错位（2026-12-10 用户「图二的 UI 没组好」根因）。
        push(rrect(key, px(x), px(y), px(w), px(h), px(opts.r or 22),
          S.tintColor(M.mix(COL.band, accent, baseTint), st, accent),
          M.LAYER.shape, M.ROLE.seatCard, lay, true))
        if detail then
          -- 2026-12-14 双人合作职责卡：整张卡是热区，卡面写清职责 / 键位 / 队友职责 +
          -- 高亮「点击选择」胶囊；认领中 / 已认领 / 已准备都在同一行给可见反馈。
          local D = SE.detail
          local eyed = (no > 0) or canClaim
          out[#out + 1] = sh(key .. 'IB', x + D.iconDX, y + D.headerY, D.iconD, D.iconD,
            no > 0 and accent or (canClaim and M.mix(accent, COL.card, 0.35)
              or M.mix(COL.gray, COL.band, 0.55)), 'circle', M.ROLE.seatIcon, lay)
          out[#out + 1] = lbl(key .. 'I', x + D.iconDX, y + D.headerY, D.iconD,
            (roleIdx == 0) and '★' or '▲', D.iconFont,
            eyed and COL.white or COL.dim, M.ROLE.seatIcon, lay)
          local roleKey = (roleIdx == 0) and M.COPY_KEY.seat.roleRot or M.COPY_KEY.seat.roleAct
          out[#out + 1] = lbl(key .. 'RoleT', x + D.nameDX, y + D.headerY, D.nameW,
            S.copy(roleKey) or '', D.nameFont, COL.ink, M.ROLE.seatStatus, lay)
          push(pil(key .. 'P', x + D.chipDX, y + D.headerY, D.chipW, D.chipH,
            S.tintColor(no > 0 and (mine and accent or M.mix(accent, COL.card, 0.22))
              or M.mix(COL.band, COL.gray, 0.22), st, accent), M.ROLE.seatChip, lay))
          local chipText = no > 0 and pTag(no) or emptyTag
          if no > 0 and ready then chipText = chipText .. ' ' .. markOk end
          out[#out + 1] = lbl(key .. 'PT', x + D.chipDX, y + D.headerY, D.chipW - 10, chipText,
            D.chipFont, no > 0 and COL.white or COL.dim, M.ROLE.seatChip, lay)
          if mine then
            local tagX, tagY = x + D.meX, y + D.headerY
            push(pil(key .. 'Me', tagX, tagY, D.meW, D.meH,
              M.mix(COL.band, COL.gold, 0.55), M.ROLE.meTag, lay .. 'me'))
            out[#out + 1] = lbl(key .. 'MeT', tagX, tagY, D.meW - 6,
              S.copy(M.COPY_KEY.seat.meTag) or '你', D.meFont, COL.ink, M.ROLE.meTag, lay .. 'me')
          end
          local isAct = (roleIdx == 1)
          local dutyK
          if device == 'mobile' then
            dutyK = isAct and M.COPY_KEY.seat.dutyActM or M.COPY_KEY.seat.dutyRotM
          else
            dutyK = isAct and M.COPY_KEY.seat.dutyAct or M.COPY_KEY.seat.dutyRot
          end
          local duty = S.copy(dutyK) or ''
          local keysK
          if device == 'mobile' then
            keysK = isAct and M.COPY_KEY.seat.keysActM or M.COPY_KEY.seat.keysRotM
          else
            keysK = isAct and M.COPY_KEY.seat.keysAct or M.COPY_KEY.seat.keysRot
          end
          local keys = S.copy(keysK) or ''
          local mateK
          if device == 'mobile' then
            mateK = isAct and M.COPY_KEY.seat.mateRotM or M.COPY_KEY.seat.mateActM
          else
            mateK = isAct and M.COPY_KEY.seat.mateRot or M.COPY_KEY.seat.mateAct
          end
          local mate = S.copy(mateK) or ''
          out[#out + 1] = lbl(key .. 'DutyT', x, y + D.dutyY, D.lineW, duty,
            D.lineFont, COL.ink, M.ROLE.seatStatus, lay)
          out[#out + 1] = lbl(key .. 'KeysT', x, y + D.keysY, D.lineW, keys,
            D.lineFont, COL.sub, M.ROLE.seatStatus, lay)
          out[#out + 1] = lbl(key .. 'MateT', x, y + D.mateY, D.lineW, mate,
            D.lineFont, COL.sub, M.ROLE.seatStatus, lay)
          local pendingClaim = m.pending and tonumber(m.pending.kind) == 2
            and tonumber(m.pending.arg) == slot
          local prompt, pcol, pillBase = '', COL.dim, nil
          if pendingClaim then
            prompt = S.copy(M.COPY_KEY.seat.claimPending) or ''
          elseif no > 0 then
            local base = mine and (S.copy(M.COPY_KEY.seat.mySeat) or '')
              or (S.copy(M.COPY_KEY.seat.mateClaimed) or '')
            local rd = S.copy(M.COPY_KEY.seat.readyDone) or ''
            prompt = base
            if ready and rd ~= '' then prompt = base .. ' · ' .. rd end
            pcol = (mine or ready) and COL.ink or COL.dim
          elseif spec then
            prompt = ''
          elseif canClaim then
            prompt = S.copy(M.COPY_KEY.seat.pick) or ''
            pcol = COL.ink
            pillBase = S.tintColor(M.mix(COL.band, accent, 0.55), st, accent)
          elseif stage == M.STAGE.SEAT then
            local seated = (tonumber(me.slot) or 0) > 0
            prompt = seated and (S.copy(M.COPY_KEY.seat.waitMate) or '')
              or (S.copy(M.COPY_KEY.seat.waitFill) or '')
          end
          if pillBase then
            push(pil(key .. 'Pick', x, y + D.promptY, D.promptW, D.promptH,
              pillBase, M.ROLE.seatChip, lay))
          end
          if prompt ~= '' then
            out[#out + 1] = lbl(key .. 'PromptT', x, y + D.promptY, D.promptW - 12, prompt,
              D.promptFont, pcol, M.ROLE.seatStatus, lay)
          end
        else
          -- 图标徽章：圆（引擎只有整圆）垫在 ★/▲ 底下 = 圆角高亮（用户 2026-12-10 要的「圆角+高亮」）
          local ib = opts.iconD or 64
          out[#out + 1] = sh(key .. 'IB', x + (opts.iconDX or -100), y + (opts.iconY or 0),
            ib, ib, no > 0 and accent or M.mix(COL.gray, COL.band, 0.55), 'circle',
            M.ROLE.seatIcon, lay)
          out[#out + 1] = lbl(key .. 'I', x + (opts.iconDX or -100), y + (opts.iconY or 0),
            ib, (roleIdx == 0) and '★' or '▲', opts.iconFont or 34,
            no > 0 and COL.white or COL.dim, M.ROLE.seatIcon, lay)
          push(pil(key .. 'P', x + (opts.chipDX or 40), y + (opts.chipY or 0),
            opts.chipW or 168, opts.chipH or 56,
            S.tintColor(no > 0 and (mine and accent or M.mix(accent, COL.card, 0.22))
              or M.mix(COL.band, COL.gray, 0.22), st, accent), M.ROLE.seatChip, lay))
          -- 像素号 + 就绪勾放在同一颗胶囊里（不画悬空的勾/圈：用户 2026-12-10 嫌杂乱）
          local chipText = no > 0 and pTag(no) or emptyTag
          if no > 0 and ready then chipText = chipText .. ' ' .. markOk end
          out[#out + 1] = lbl(key .. 'PT', x + (opts.chipDX or 40), y + (opts.chipY or 0),
            (opts.chipW or 168) - 12, chipText,
            opts.chipFont or 30, no > 0 and COL.white or COL.dim, M.ROLE.seatChip, lay)
          if mine then
            -- 卡内右上角的「你」标记（不用方形/不用描边：金色小胶囊）。坐标可被 opts 微调
            -- （4 队 320×104 的卡更矮，标签要贴得更高，否则会压到玩家号胶囊的右上角）。
            local tagX = x + w / 2 - (opts.meTagDX or 34)
            local tagY = y + h / 2 - (opts.meTagTop or 26)
            push(pil(key .. 'Me', tagX, tagY, 46, 24,
              M.mix(COL.band, COL.gold, 0.55), M.ROLE.meTag, lay .. 'me'))
            out[#out + 1] = lbl(key .. 'MeT', tagX, tagY, 40,
              S.copy(M.COPY_KEY.seat.meTag) or '你', M.FONT.badge, COL.ink,
              M.ROLE.meTag, lay .. 'me')
          end
        end
        -- 认领热区：只在合作/多队的座位阶段、空位、本局对数内；1v1 自动分座 ⇒ 不出座位热区
        addHit(sid,
          'mpHitSeat' .. pairIdx .. ((roleIdx == 0) and 'a' or 'b'),
          x, y, w, h, canClaim, accent, 4, 6)
      end

      -- 1v1 的一支队伍卡（队名 + 玩家号胶囊 + 就绪勾 + 自己那队的「你」标记）
      local function teamCard(t)
        local cx = SE.teamX[t + 1]
        local accent = S.teamColor(t)
        local pairIdx = 0
        for i = 1, active do
          local pi = m.pairs[i]
          if pi and pi.team == t then pairIdx = i break end
        end
        if pairIdx == 0 then pairIdx = t + 1 end
        local p = m.pairs[pairIdx] or {}
        local no = tonumber(p.rot) or 0
        local ready = p.bothReady == true
        local mine = (not spec) and (me.slot ~= nil) and (tonumber(me.team) == t) and (me.spectator == 0)
        local lay = 'seatTeam' .. (t + 1)
        push(rrect('mpSeatTeamCard' .. (t + 1), px(cx), px(SE.teamY), px(SE.teamW), px(SE.teamH),
          px(SE.teamR), M.mix(COL.card, accent, mine and 0.22 or 0.10),
          M.LAYER.shape, M.ROLE.teamCard, lay, true))
        out[#out + 1] = lbl('mpSeatTeamName' .. (t + 1), cx - 40, SE.teamNameY, SE.teamW - 150,
          S.copy((t == 1) and M.COPY_KEY.team.red or M.COPY_KEY.team.blue) or '',
          M.FONT.team, COL.ink, M.ROLE.seatTeam, lay)
        push(pil('mpSeatTeamChip' .. (t + 1), cx, SE.teamChipY, SE.teamChipW, SE.teamChipH,
          no > 0 and accent or M.mix(COL.card, COL.gray, 0.20), M.ROLE.seatChip, lay))
        local chipText = no > 0 and pTag(no) or emptyTag
        if no > 0 and ready then chipText = chipText .. ' ' .. markOk end
        out[#out + 1] = lbl('mpSeatTeamChipT' .. (t + 1), cx, SE.teamChipY, SE.teamChipW - 10,
          chipText, M.FONT.chipBig or 32,
          no > 0 and COL.white or COL.dim, M.ROLE.seatChip, lay)
        if mine then
          push(pil('mpSeatMeTag', cx + SE.teamW / 2 - 44, SE.meTagY, 62, 30,
            M.mix(COL.card, COL.gold, 0.55), M.ROLE.meTag, lay .. 'me'))
          out[#out + 1] = lbl('mpSeatMeTagT', cx + SE.teamW / 2 - 44, SE.meTagY, 54,
            S.copy(M.COPY_KEY.seat.meTag) or '你', M.FONT.badge, COL.ink, M.ROLE.meTag, lay .. 'me')
        end
      end

      local function infoLines(helpKey, hy, sy)
        hy = hy or SE.helpY
        sy = sy or SE.specY
        if not spec then
          -- v2.1：图例按设备分叉 —— 触屏端取 helpMobile（按钮名），PC 端才是键盘键位。
          local hk = helpKey
          if not hk then
            hk = (device == 'mobile' and M.COPY_KEY.seat.helpM) or M.COPY_KEY.seat.help
          elseif device == 'mobile' and hk == M.COPY_KEY.seat.help then
            hk = M.COPY_KEY.seat.helpM
          end
          out[#out + 1] = lbl('mpSeatHelp', 0, hy, 900,
            S.copy(hk) or '', M.FONT.help, COL.sub,
            M.ROLE.hint, 'seatHelp')
        end
        out[#out + 1] = sh('mpSeatSpec', 0, sy, 780, 30,
          M.mix(COL.card, COL.gray, 0.10), nil, M.ROLE.seatSpec, 'seatSpec', true)
        out[#out + 1] = lbl('mpSeatSpecT', 0, sy, 740,
          S.copy(M.COPY_KEY.seat.specHint) or '', M.FONT.spec, COL.dim,
          M.ROLE.seatSpec, 'seatSpec')
      end

      local function randomBtn(bx, by, bw, bh)
        bx = bx or SE.randX
        by = by or SE.randY
        bw = bw or SE.randW
        bh = bh or SE.randH
        local canRand = (not spec) and (stage == M.STAGE.SEAT) and me.slot == nil
          and (m.emptySlots or 0) > 0
        local label = ((m.emptySlots or 0) > 0)
          and (S.copy(M.COPY_KEY.seat.randomBtn) or '随机分配')
          or (S.copy(M.COPY_KEY.seat.randomNone) or '无空槽')
        local st = stateOn(M.HIT.RANDOM, canRand)
        local dy = dyOn(M.HIT.RANDOM, canRand)
        local base = canRand and S.btnColor(st, COL.gold)
          or S.tintColor(M.mix(COL.card, COL.gray, 0.34), st, COL.gray)
        push(pil('mpSeatRand', bx, by + dy, bw, bh, base,
          M.ROLE.randomBtn, 'seatRandom'))
        out[#out + 1] = lbl('mpSeatRandT', bx, by + dy, bw - 12, label,
          M.FONT.rand, canRand and S.KIT.text or COL.dim, M.ROLE.randomBtn, 'seatRandom')
        addHit(M.HIT.RANDOM, 'mpHitSeatRand', bx, by, bw, bh,
          canRand, COL.gold, 12, 12)
      end

      local function readyBtn(bx, by, bw, bh)
        local seated = (not spec) and (me.spectator == 0) and (me.slot ~= nil)
        local readyStage = (stage == M.STAGE.READY)
        local canReady = seated and readyStage and not m.pending
        local myReady = (me.ready == true)
        local label
        if m.pending and m.pending.kind == 3 then
          label = '同步中…'
        elseif myReady then
          label = S.copy(M.COPY_KEY.ready.btnCancel) or '取消准备'
        elseif readyStage then
          label = S.copy(M.COPY_KEY.ready.btnReady) or '我准备好了'
        else
          label = S.copy(M.COPY_KEY.ready.btnWait) or '等待队友入座'
        end
        local rid = M.ID.ready((tonumber(me.pair) or 0) + 1)
        local st = stateOn(rid, canReady)
        local dy = dyOn(rid, canReady)
        local accent = S.colorOf(m.mode)
        local base
        if myReady then
          base = M.mix(COL.card, COL.green, 0.34)
        elseif canReady then
          base = S.btnColor(st, accent)
        else
          base = S.tintColor(M.mix(COL.card, COL.gray, 0.34), st, COL.gray)
        end
        bx = bx or (solo and 0 or SE.readyX)
        by = by or (solo and SE.readyYSolo or SE.readyY)
        bw = bw or SE.readyW
        bh = bh or SE.readyH
        push(pil('mpSeatReadyBtn', bx, by + dy, bw, bh, base,
          M.ROLE.readyBtn, 'seatReadyBtn'))
        out[#out + 1] = lbl('mpSeatReadyBtnT', bx, by + dy, bw - 16, label,
          M.FONT.readyBtn, canReady and COL.ink or COL.dim, M.ROLE.readyBtn, 'seatReadyBtn')
        addHit(rid, 'mpHitSeatReady', bx, by, bw, bh, canReady,
          accent, 12, 12)
      end

      if solo then
        -- 1v1：两队对阵（每队 1 人，各控一块盘），玩家不需要选位置
        teamCard(0)
        teamCard(1)
        out[#out + 1] = lbl('mpSeatVs', 0, SE.teamY + 6, 60,
          S.copy(M.COPY_KEY.seat.vs) or 'VS', M.FONT.vs, COL.dim, M.ROLE.vs, 'seatVs')
        out[#out + 1] = lbl('mpSeatAuto', 0, SE.helpY, 820,
          S.copy(M.COPY_KEY.seat.autoAssign) or '', M.FONT.help, COL.sub,
          M.ROLE.hint, 'seatAuto')
        readyBtn()
      elseif active <= 1 then
        -- 合作单人队：两张角色卡（★旋转手 / ▲行动手）
        roleCard(1, 0, SE.cardX[1], SE.cardY, SE.cardW, SE.cardH, { detail = true })
        roleCard(1, 1, SE.cardX[2], SE.cardY, SE.cardW, SE.cardH, { detail = true })
        infoLines(M.COPY_KEY.seat.help)
        if stage == M.STAGE.SEAT then randomBtn() end
        readyBtn()
      else
        -- 多队（4 人起 2v2）：**两行（一队一行）**，行 = 队头胶囊 + 两张角色卡；
        -- 顶部一行三件（已准备胶囊 / 随机分配 / 我准备好了）。
        -- 2026-12-10 用户「图二的 UI 没组好」：不再两列窄卡硬塞，改成与单人队同一套卡面语言
        -- （圆角卡底 + 圆形图标徽章 + 玩家号胶囊），卡 320×104，一行两队对称。
        -- v1 范围：4 人 = 每队 1 对（2 张卡）；8 人每队 2 对需要另排 2×2，不在这里硬堆。
        local rows = { {}, {} }
        for i = 1, active do
          local pi = m.pairs[i]
          if pi then
            local t = (tonumber(pi.team) == 1) and 1 or 0
            rows[t + 1][#rows[t + 1] + 1] = i
          end
        end
        -- 顶部右两颗：随机分配（左）与我准备好了（右）；已准备胶囊仍在正中（seatScreen 顶部已画）
        -- y 比顶部胶囊低 2：胶囊 36 高、按钮 48 高，视觉上同一行；按钮热区（±4）刚好贴住
        -- 第一行角色卡热区上沿（y=90）而不重叠（⑩-5 判据）。
        if stage == M.STAGE.SEAT then
          randomBtn(SE.mtRandX, SE.readyPillY + 2, SE.mtRandW, SE.mtRandH)
        end
        readyBtn(SE.mtBtnX, SE.readyPillY + 2, SE.mtBtnW, SE.mtBtnH)
        for t = 0, 1 do
          local y = SE.mtRowY[t + 1]
          local accent = S.teamColor(t)
          local lay = 'seatTeam' .. (t + 1)
          -- 队头胶囊：左端对齐（不在每张卡上重复写队名）
          push(pil('mpSeatTeamHead' .. (t + 1), SE.mtHeadX, y, SE.mtHeadW, SE.mtHeadH,
            M.mix(COL.band, accent, 0.55), M.ROLE.seatTeam, lay))
          out[#out + 1] = lbl('mpSeatTeamName' .. (t + 1), SE.mtHeadX, y, SE.mtHeadW - 12,
            S.copy((t == 1) and M.COPY_KEY.team.red or M.COPY_KEY.team.blue) or '',
            M.FONT.team, COL.ink, M.ROLE.seatTeam, lay)
          local pairIdx = rows[t + 1][1]
          if pairIdx then
            local opts = { accent = accent, r = 22, iconDX = -105, iconD = 52,
              iconFont = 30, chipDX = 35, chipW = 140, chipH = 52, chipFont = 26,
              meTagDX = 30, meTagTop = 14 }
            for r = 0, 1 do
              roleCard(pairIdx, r, SE.mtCardX[r + 1], y, SE.mtCardW, SE.mtCardH, opts)
            end
          end
        end
        infoLines(M.COPY_KEY.seat.help, SE.mtHelpY, SE.mtSpecY)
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
        sum = string.format(S.copy(M.COPY_KEY.count.summaryCoop) or '%d',
          m.players or 0)
      end
      -- P2：规则结果也要在倒计时屏说清楚（平票→合作 / 人数不足→合作 / 多数决）
      if m.modeNote and m.modeNote ~= '' then sum = sum .. ' · ' .. m.modeNote end
      out[#out + 1] = lbl('mpCountSum', 0, CT.sumY, 820, sum, M.FONT.sum, COL.dim,
        M.ROLE.countSum, 'countSum')
    end

    if stage == M.STAGE.VOTE then voteScreen()
    -- v1.3：SEAT 与 READY 合并成同一屏（选位置 + 准备），用户 2026-12-10 裁决
    elseif stage == M.STAGE.SEAT or stage == M.STAGE.READY then seatScreen()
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
    if m.feedback then foot = m.feedback end
    local footX, footW = 0, 960
    if stage == M.STAGE.SEAT then footX, footW = -150, 640 end
    local footFont = stage == M.STAGE.VOTE and M.FONT.modeDesc or M.FONT.hint
    out[#out + 1] = lbl('mpLobbyFoot', footX, F.footY, footW, foot, footFont,
      spec and COL.dim or COL.sub, M.ROLE.hint, 'foot')

    -- 选中态不画方形描边（用户 2026-12-10：「又是方框，不要再出现了」）：
    -- 焦点只通过**圆角胶囊/卡面的填充色**表达（stateOn/dyOn 已经在各控件上做过三态换色），
    -- 这里不再额外产出 4 条直线描边件。

    -- 引导使用既有热区几何，避免布局变化后箭头指错位置。
    local target
    if not m.preview and not m.pending then
      for i = 1, #hits do
        local h = hits[i]
        local wanted = stage == M.STAGE.VOTE and myVote == nil and h.id:match('^vote%.')
          or stage == M.STAGE.SEAT and h.id:match('^seat%.%d+$')
          or stage == M.STAGE.READY and not me.ready and h.id:match('^ready%.')
        if wanted and h.enabled and (not target or h.id == o.focus) then target = h end
      end
    end
    if target then
      local dx = (tonumber(m.guidePhase) or 0) * 6
      local arrow = lbl('mpLobbyGuideArrow', target.x - target.w / 2 - 22 - dx,
        target.y, 80, '→', M.FONT.title, COL.ink, M.ROLE.hint, 'guide')
      arrow.container = true
      arrow.guideTarget = target.id
      out[#out + 1] = arrow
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
