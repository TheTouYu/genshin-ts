--[[==========================================================================
 tetris/view_settle.lua —— 结算页的**纯描述**（opts → node 数组，零引擎调用）
 ----------------------------------------------------------------------------
 为什么要有这个文件：结算页是「用例全绿、用户看得见错」的典型。出图实测的三条缺陷
 全都不在数值上出错，而在**结构**上出错：

   ① 手机端三颗触控键的底板与 wash 几乎同色 ⇒ 视觉隐形。
      实测（.scratch/lead/shots/v6-p2/mobile-16-9/settle.frame.json）：
      pbaagainb imageColor=0xFFFAF3FD（近白、alpha 已是 0xFF），而底是
      THEME.scrim C(236,246,253,255) / THEME.wall C(255,246,251,255)。
      任务书记作「底板 alpha=0x3D 压近白 wash」——两种说法指向同一件事：
      **底在浅 wash 上没有可辨差异**。所以只测 alpha 不够（现网 alpha 本来就是 255），
      必须同时钉住「与 wash 的亮度差」。
   ② 三颗触控键与结算卡重叠 12px，且按键先建、卡懒创建 ⇒ 引擎层序=创建序 ⇒ 按键
      顶边那 12px 连热区一起被卡吃掉（帧 json 实测 ptaagain ty=-220 h=64 ⇒ 顶边 -188，
      卡底 -200；ptaagain z=87 落在 settleText z=50 之下）。
   ③ 卡内那排三选项（`[R] 再来一局` 胶囊）与卡下三颗触控胶囊**是同一组动作**，
      移动端一次看到两遍（同一屏里 5 个可点动作入口，用户读作"重复"）。

 本模块把这三条变成三条**结构约束**，让缺陷在结构上不可能再出现：
   C1 不透明度：胶囊/描边一律过 opaque() 预混成 alpha=255（view_kit.over 同款算法）
      ⇒ 半透明底在这条通道里根本表达不出来。
   C2 层序 + 几何：选项带只允许出现在 layer='touch'（高于 panel/card）；**行位置由卡的
      矩形反解**（rowY = 卡底 - ROW_GAP - 行内最高节点(含热区)/2）⇒ 与卡重叠恒为 0，
      不靠人记住"先建卡"，也不靠人记住"别压 12px"。
   C3 变体互斥：PC 只出键位提示文字（无胶囊），mobile 只出触控胶囊（无键位提示），
      分支由 device 决定，同一次调用只能走一条 ⇒ 同一动作不会出现两遍。

 布局取舍（任务书要求"择一写进注释"）：选的是**选项带整体落在卡底之下**（净距 ≥8px），
 不是"压卡但层更高"。理由：② 的代价不只是"被盖住"，还有"按键只露一半"和
 "热区被卡吃掉的那 12px"；层序修好了后两样仍在，几何零重叠能一次全修掉。
 ⚠️ 观感代价（如实记录，交接线方裁决）：卡内容最下一行（旁白 y=-64，框高 40 ⇒ 底 -84）
 到卡底（-200）之间会空出 116px。消除它有两条路，都不在本轮边界内：
   a) 卡高 400→312 且五行整体下移 44（内容贴合卡，属于重新设计）；
   b) 换成另一支取舍（选项压卡、layer 更高），保住现网卡内观感，但热区仍被吃掉 12px。

 数值/文案出处（写死的都标锚；改数值只改本文件顶部常量或注入的 config）：
   · 卡/遮罩/三条装饰带/六槽 y/字号      ← main.lua layoutSettle
     （锚 'layoutSettle = function'：cw=min(W-240,780)、ch=400、bars 197/104/-104、
       六槽 y=140/66/16/-26/-64/-136、字 44/34/24/20/20/26、文字框 cw-60）
   · 六行字色与 alpha 系数                ← main.lua settleSetColors
     （锚 'settleSetColors = function'：C(a,185,138,60)、C(a,214,126,46)、C(a,62,74,99)、
       C(⌊0.82a⌋,124,140,168)、C(⌊0.88a⌋,noteRGB)、noteRGB 缺省 {96,112,132}）
   · 结算文案（标题/本局/最高/消行/旁白）   ← main.lua showGameOver + config.COPY.settle
     （锚 'showGameOver = function'；旁白三条锚 config.lua 'settle = {' 第 ⑥ 段）
   · 三选项几何/配色/字号/热区 +12/键位前缀 ← main.lua MS.opts（锚 'MS.opts = function'）
     variant P：geoms {-184,252,64}{56,174,52}{250,176,44}、字号 25/20/18、
     主=模式色实心+描金、次=白底+描金、三=奶油底+淡金、热区 rec.w+12、label='[R] 再来一局'、
     热区名 'hotSettle'..key、服务端 settleOpts 那句 '[R] 再来一局　[V] 回主页　[Q] 结算明细'
   · 手机三键尺寸/标签/主键 ×1.15        ← config.NUM.PHONE（ACT_W/ACT_H/actions）
     + ui.lua planScreen('settle')（aw*1.15 / ∓aw*0.62 / 行距 90）
   · 三态色板（以 state 里的 k 系数带出，render.lua 目前不读）← MS.opts paint()
     （fill：悬停 mix(-0.13)/按下 mix(-0.26) 并下沉 3px；line：悬停 mix(accent,0.78)/
       按下 mix(accent,0.60)；flat：悬停 mix(+0.04)/按下 mix(-0.10)；
       rim：悬停 mix(+0.10)/按下 mix(-0.34)）

 与现网的**已知不一致**（每条都有理由，见交付报告）：
   · 卡内那排选项搬到卡下（见"布局取舍"）；PC 因此从"三颗胶囊"变成"三行键位提示"。
   · PC 提示字色：现网主按钮是**白字压实心**（没有实心就看不见）⇒ 改墨阶
     textMain / textDim / hint，字号沿用 25/20/18。
   · 手机端标签沿用 NUM.PHONE.actions 原文（第 3 颗是"明细"，现网卡内写"结算明细"）。
   · 胶囊形状（已闭合）：render.lua 现在认节点字段 image={s='rect'|'circle'|…}，view_kit.pill
     给中段 image={s='rect'}、两端 image={s='circle'} ⇒ 圆角胶囊的观感与现网一致。
     本模块在两颗 pill 上都**显式**传 capShape='circle'（不依赖 view_kit 的缺省值），
     测试断言端点 circle / 中段 rect，防止将来有人把圆角改回方角。
     ⚠️ 形状与尺寸是**耦合**的：circle 图元贴的是「以短边为直径的内切圆」，所以端点节点必须
     是 h×h 正方形（view_kit.pill 正是这么给的）；描边 pill 也必须 circle——只圆填充会让方角
     从描边外面露出来。两端描边按 (w+7, h+7)/(w+5, h+5) 外扩、与填充同心，所见即「圆角描边
     + 圆角填充」；改尺寸时两张 pill 一起改，否则内外两张圆的直径对不上、边缘会出现台阶。

 形态开关：opts.style = 'text'（PC 缺省，键位提示三行）| 'pill'（PC 也出三颗胶囊，
 几何照 MS.opts variant P 三档 252×64/174×52/176×44、字号 25/20/18，行位置同样按卡底反解）。
 device='mobile' 恒走胶囊（触摸屏没有键盘）。两种形态共用同一套零重叠几何与热区命名。

 多人结算增量（task-3，2026-12-07）：本文件另有入口 S.settleMP(opts)，**单机 S.settle 一字节不动**。
 ⚠ 回调语义（2026-12-07 用户明确）：多人版的 opts.onHome 是「**回本局大厅的投票屏**」
   （LOBBY_VOTE，同房间重新投票开下一局），**不是**单机标题屏——接线轮别接错路由。
   设计出处：multiplayer-rules-v1.md v7 §5.2 / §5.3 / §7 / §13 G6 G7 G13。
   为什么另开入口：S.settle 是「单机换屏」（不透明 wash 铺满、卡居中、选项带在卡下）；多人结算是
   「叠在对局屏上的浮层」（下面两队的盘还在），遮罩半透明、且必须压在对局屏 hud(40) 之上 ⇒ 层号与
   遮罩口径都不同。两者只共用卡几何（M.CARD / M.Y.title / M.BARS）。
   两套版式（交用户二选一）：layout='rank'（A 四行排行榜，含蓝/红队分段）/ 'winner'（B 胜方大字
   + 胶囊）。常量与判据见下方 M.MP；逐条断言见 tests-lua/view_settle_mp_test.lua。

 操作带（2026-12-07 用户裁决「要」，交接 §4.2）：S.settleMP 自带两颗「再来一局 / 回主页」。
   为什么放在卡底之下而不是卡内：单机结算当年真机踩过「按键顶边 12px 连热区被卡吃掉」，
   修法是选项带整体落在卡下、行位置由卡矩形**反解**（结构约束 C2）；多人沿用同一条几何，
   不重新发明。两点不同：① 只两颗（多人没有「结算明细」）；② 文案走 config.COPY.mp.settle
   （M.MP.COPY_KEY 是唯一契约，测试逐条断言 config 里有这 3 个键 + 改 config 出图跟着变）。
   多人是浮层（下面盘还在），PC 也需要**看得见的按钮**（用户原话「没地方点 = 卡死」）⇒
   两设备都出胶囊；device 只决定尺寸档与键位前缀（pc: 252×64/[R] 前缀；mobile: 208×64 无前缀）。
   主键填充色取 MODE_THEME[mode].frame，不取 accent：accents 是浅色（合作 D_ICE 亮度 202），
   白字压上去看不见；frame 是模式深色（合作 78,157,190），白字才立得住。

 契约：Lua 5.3；不 require 任何 tetris 模块（config/layers/kit 由 spec 注入）；不 print；
       不调用引擎 API；chunk 顶层只有表与函数。
 验证：cd /home/h/genshin-ts/workspace/tetris && lua5.3 tests-lua/view_settle_test.lua
 ========================================================================]]

local M = {}

-- 客户端结算状态共用文案，主链路只刷新这些文字，不重复播放开屏动画。
M.mpStatus = function(model)
  local pending = model.readyPending == true
  local label = model.cancelPending and '取消中'
    or (pending and '等待同意' or (model.againPending and '同意重开' or '再来一局'))
  local mode = model.mode == 'pvp' and '对抗' or '合作'
  return { restart = label, home = '回大厅',
    note = mode .. ' · 座位 ' .. tostring(model.seat or '—') .. ' · 重开同意 '
      .. tostring(model.agree or 0) .. '/' .. tostring(model.total or 0) }
end

-- ===== 结构常量（唯一数值源；测试逐条钉住）=====
M.CARD = { W = 780, H = 400, PADX = 240 }        -- layoutSettle: cw=min(W-240,780), ch=400
M.ROW_GAP = 8                                    -- 选项带（含热区）与卡底的最小净距 [C2]
M.HITPAD = 12                                    -- MS.opts: SetSizeDelta(rec.w+12, rec.h+12)
M.TXT_INSET = 60                                 -- layoutSettle: 文字框宽 = cw-60
M.Y = { title = 140, score = 66, best = 16, info = -26, note = -64 }   -- layoutSettle 六槽
M.FONT = { title = 44, score = 34, best = 24, info = 20, note = 20 }
M.H = { title = 80, score = 56, best = 44, info = 40, note = 40 }
M.BARS = {                                        -- 三条装饰带（layoutSettle）
  { y = 197, h = 6, inset = 0, color = 'frame' }, -- 顶部模式色强调条（ch/2-3）
  { y = 104, h = 2, inset = 150, color = 'gold' },-- 标题下细带（cw-150）
  { y = -104, h = 2, inset = 150, color = 'gold' },-- 旁白下细带
}
M.OPT_W = { 252, 174, 176 }                      -- MS.opts variant P geoms（按 rank）
M.OPT_H = { 64, 52, 44 }
M.OPT_FONT = { 25, 20, 18 }                      -- MS.opts variant P 字号
M.OPT_GAP = 50                                   -- 手机三键 home/detail 实测水平净距
M.ACT = { W = 208, H = 64, PRIMARY = 1.15, FONT = 22 }   -- NUM.PHONE.ACT_* + ui.lua
M.LAYER = { wash = 'wash', panel = 'panel', card = 'card', touch = 'touch' }   -- [C2]
M.ROLE = {
  scrim = 'scrim', shell = 'shell', card = 'card', rule = 'rule', cardText = 'cardText',
  capRim = 'capRim', capFill = 'capFill', capLabel = 'capLabel', hint = 'hint', hit = 'hit',
}
M.OPT_IDS = { 'restart', 'home', 'detail' }
M.CB = { restart = 'onRestart', home = 'onHome', backHome = 'onHome', detail = 'onDetail' }
M.WIN_TITLE = { pvp = 'P1 胜！', coop = '合作成功！' }     -- showGameOver 的胜负文案
M.TITLE = '游戏结束'                                       -- showGameOver 缺省标题
M.OPT_HINT_FMT = '[%s] %s'                                 -- MS.opts: '['..key..'] '..label
M.NOTE_RGB_FALLBACK = { 96, 112, 132 }                     -- settleSetColors 缺省 noteRGB

-- config 缺项时的兜底（与 config.lua / ui.lua 现网值逐字相同）
M.FALLBACK_OPT = {
  { key = 'R', label = '再来一局', rank = 1 },
  { key = 'V', label = '回主页', rank = 2 },
  { key = 'Q', label = '结算明细', rank = 3 },
}
M.FALLBACK_PAD = {
  { id = 'again', label = '再来一局', act = 'restart', key = 'R', rank = 1 },
  { id = 'home', label = '回主页', act = 'home', key = 'V', rank = 2 },
  { id = 'detail', label = '明细', act = 'detail', key = 'Q', rank = 3 },
}
M.FALLBACK_NOTE = {
  { text = '旅行暂歇——提瓦特还有七国等你。' },
  { text = '凯瑟琳记下了这一程：消行 {lines} 行。' },
  { text = '派蒙：再来一局吧，这次一定行！' },
}

-- ===== 多人结算（task-3）：同一份数据、两套版式 =====
-- 设计出处：v7 §5.2（一对 = 一个单元）/ §5.3（顶死要显示最后落块的一对，避免背锅争议）/
--           §7（掉线）/ §13 G6（每对独立计分）G7（顶死提示）G13（多人结算版式）。
--
-- 两套版式（交用户二选一）：
--   rank   A 四行排行榜：对色条 + P12 + 两名玩家 + 分值 + 消行数；分数降序（并列按 P 编号升序），
--         第 1 名描金；顶死那一行末尾红字「顶死」（用户口径：**只有文字允许红**，碰撞表现仍不许红）。
--         合作 = 标题「合作结算」+ 底栏 AI 盘一行；对抗 = 蓝队/红队两段小标题（各 2 对）+ 胜方。
--   winner B 胜方大字：50 号大字（合作「合作成功！」/ 对抗「P12 胜！」「蓝队 胜！」）+ 一行副标
--         （胜方/总分/消行/结束原因）+ 下方小胶囊平铺各对成绩 + 顶死备注。
--
-- 两版式都必须有的「顶死背锅」信息（§5.3）：顶死的是哪一对 + 最后落块是谁
-- （opts.blame 优先，其次 pair.lastPlayer）；没有顶死时写「无顶死 · 全员存活」，不编造。
--
-- 卡几何**复用** M.CARD / M.Y.title / M.BARS（780×400）——不另造第二张卡。
--
-- 2026-12-07 用户裁决（风格口径，改版式前先读）：
--   ① 结算页风格**与全局保持一致 + 灵动可爱简洁**：卡面奶油底/描金线/墨字，不出现满色块贴纸感；
--      所以 B 的大字收到 44 号（= 单机结算标题字号）、统一描金，胶囊改**奶油淡底 + 对色墨字**。
--   ② **不要红框**：队伍色只留"小标题底色 + 8px 色条"，行内不再用队伍色描边
--      （红队描边在浅底上读作警报，与"可爱简洁"相反）。顶死的**红字**保留（用户已批准）。
-- 层号：遮罩与卡骨架走 panel(50)，卡内内容走 card(60)。
--   ⚠ 遮罩**不能**用 S.settle 的 wash(10)：wash 在 hud(40) 之下，罩不住对局屏，
--     出图会看到「结算卡浮在最上面、盘和 HUD 还亮着」。这是本模块最容易被抄错的一处。
--   遮罩色仍取 THEME.scrim，但注入的主题 scrim 是不透明的（STYLE_D 234,246,251,255）
--   ⇒ 显式降到 M.MP.SCRIM_ALPHA（0.84）才透得出下面的对局屏。

local function MC(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end

-- 颜色通道（ARGB 有符号 32 位 → a/r/g/b；与 view_node.unpack 同口径）
M.parts = function(c)
  local v = c or 0
  if v < 0 then v = v + 4294967296 end
  return (v // 16777216) % 256, (v // 65536) % 256, (v // 256) % 256, v % 256
end

-- 两色混合：k=0 → c1，k=1 → c2；产物 alpha 恒 255（真机半透明不可靠，一律预混再上）
M.blend = function(c1, c2, k)
  k = k or 0.5
  local _, r1, g1, b1 = M.parts(c1)
  local _, r2, g2, b2 = M.parts(c2)
  local function ch(a, b)
    local v = math.floor(a + (b - a) * k + 0.5)
    if v < 0 then return 0 elseif v > 255 then return 255 end
    return v
  end
  return MC(255, ch(r1, r2), ch(g1, g2), ch(b1, b2))
end

M.MP = {
  version = 'v1.0-mpsettle',
  LAYOUTS = { rank = true, winner = true },
  MAX_PAIRS = 4,                 -- 设计 §1：最多 4 对 = 8 人；超出按分数截断
  SCRIM_ALPHA = 200,             -- 0.78：看得出下面还在一局里（单机换屏口径见 S.settle）
  ROW_INSET = 80,                -- 行宽 = cw - 80（1600 画布 = 700）
  BARH = 14,                     -- 对色条比行高少 14
  TITLE = { coop = '合作结算', pvp = '对抗结算' },
  WIN_BIG = { coop = '合作成功！' },   -- 多对合作的主字；单对点名（D4）；对抗用 WIN_FMT
  WIN_FMT = '%s 胜！',
  REASON = { topped = '顶死结束', clear = '清屏结束', time = '时间到' },
  REASON_DEFAULT = '结算',
  TEAM = {
    blue = { name = '蓝队', color = MC(255, 74, 128, 214) },
    red = { name = '红队', color = MC(255, 214, 84, 84) },
  },
  DEAD_RGB = { 211, 62, 62 },    -- 顶死红字（用户允许的唯一红：文字标注）
  DEAD_W = 90,
  -- A 排行榜（合作）：4 行，y0 由卡内正文上界 104 往下排
  RANK = { h = 44, gap = 6, y0 = 70,
    font = { tag = 22, who = 15, score = 22, lines = 17, dead = 17 },
    th = { tag = 36, who = 30, score = 36, lines = 30, dead = 30 } },
  -- A 排行榜（对抗）：两个队伍小标题 + 每队 2 行（行高压到 32 才塞得下）
  PVP = { headH = 26, headY = { 88, -9 }, rowH = 32, rowY = { { 57, 23 }, { -41, -75 } },
    font = { tag = 18, who = 13, score = 18, lines = 15, dead = 15, head = 14 },
    th = { tag = 32, who = 26, score = 32, lines = 26, dead = 26, head = 26 } },
  -- 行内分栏（x 为行内坐标，行以 0 为心；行宽 700 ⇒ ±350）
  COL = { bar = -338, tag = -290, who = -186, score = 55, lines = 190, dead = 300 },
  COLW = { bar = 8, tag = 90, who = 190, score = 150, lines = 110, dead = 90 },
  -- B 胜方大字
  -- 2026-12-07 用户裁决「结算页风格保持一致、可爱简洁」：B 的大字从 50 号收到 **44 号**
  -- （= 单机结算标题字号 M.FONT.title），字色统一描金（不用队伍色当大字色）。
  WIN = { bigY = 58, bigFont = 44, bigH = 80, subY = 6, subFont = 18, subH = 34,
    pillY = -50, pillW = 166, pillH = 34, pillGap = 12, pillFont = 16, pillTextH = 30,
    deadY = -81, deadH = 24, deadFont = 13 },
  EYEBROW_H = 40,                -- B 的小标题（22 号）框高
  -- 底栏两行：A 的补充行在 -130、背锅行在 -168；B 反过来（大字更靠下）
  FOOT = { rankInfoY = -130, rankBlameY = -168, winBlameY = -132, winInfoY = -172,
    bandH = 30, th = 30, font = 17 },
  -- ===== 操作带（2026-12-07 用户裁决「要」；做法照单机 S.settle 的三条结构约束）=====
  -- 只两颗：ID 顺序= 排名顺序（1 主 2 次）；键位照 config.SETTLE_OPT 同一套（R / V）。
  -- 几何档：pc = MS.opts variant P 的 252×64 / 174×52；mobile = NUM.PHONE.ACT_*（主键 ×1.15）。
  -- HITPAD 与单机同源（12）：热区 ≥ 视觉 +12，鼠标/触摸都留余量。
  OPT = {
    IDS = { 'restart', 'home' },
    KEYS = { restart = 'R', home = 'V' },
    ROW_GAP = 8,                     -- 与卡底净距（结构约束 C2；= M.ROW_GAP）
    W = { 252, 174 }, H = { 64, 52 }, FONT = { 25, 20 },
    GAP = 50,                        -- 两组水平净距（= M.OPT_GAP，手机三键实测）
    PHONE_PRIMARY = 1.15, PHONE_FONT = 22, PHONE_ACT_W = 208, PHONE_ACT_H = 64,
    HITPAD = 12,                     -- 热区 = 视觉 +12（= M.HITPAD）
  },
}

-- 操作带文案的**唯一契约**：这三条点路径必须能在 config.COPY 里解析到（测试 ⑫-6 逐条断言）。
-- 改文案只改 config.COPY.mp.settle；下面 FALLBACK 只在 config 缺键时兜底（保证缺键也出得了图）。
M.MP.COPY_KEY = {
  opt = { restart = 'mp.settle.restart', home = 'mp.settle.home' },
  hintFmt = 'mp.settle.hintFmt',
}
M.MP.OPT_FALLBACK = { restart = '再来一局', home = '回主页', hintFmt = '[%s] %s' }
M.MP.CB = { restart = 'onRestart', home = 'onHome' }

-- 分数降序；并列按 P 编号升序（P12 < P34）；再并列按输入顺序（稳定，不依赖 table.sort 的稳定性）。
-- 返回**新表**，不改输入数组——出图场景与测试都拿原表做对照。
M.sortPairs = function(list)
  local items = {}
  for i = 1, #(list or {}) do items[#items + 1] = { p = list[i], i = i } end
  table.sort(items, function(a, b)
    local sa = tonumber(a.p.score) or 0
    local sb = tonumber(b.p.score) or 0
    if sa ~= sb then return sa > sb end
    local ta, tb = tostring(a.p.tag or ''), tostring(b.p.tag or '')
    if ta ~= tb then return ta < tb end
    return a.i < b.i
  end)
  local out = {}
  for i = 1, #items do out[i] = items[i].p end
  return out
end

-- 版式签名：把节点 key 归到「结构前缀」，用来断言 A/B 两版式的**节点集合**不同（不是文案不同）。
-- 匹配规则：命中最长的声明前缀；都不命中时去掉尾部序号（mpFoo3 → mpFoo）。
M.SIG_KEYS = {
  'mpSettleScrim', 'mpSettleBorder', 'mpSettleCard', 'mpSettleBar',
  'mpRankTitle', 'mpRankRim', 'mpRankRow', 'mpRankBar', 'mpRankTag', 'mpRankWho',
  'mpRankScore', 'mpRankLines', 'mpRankHeadBand', 'mpRankHeadBar', 'mpRankHead',
  'mpWinTitle', 'mpWinBig', 'mpWinSub', 'mpWinCap', 'mpWinTag',
  'mpDead', 'mpInfoBand', 'mpInfo', 'mpBlame',
  'mpOptRim', 'mpOptCap', 'mpOptLabel', 'mpOptHit',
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
  local cfg = assert(spec.config, 'view_settle: 需要 spec.config')
  local L = assert(spec.layers, 'view_settle: 需要 spec.layers（view_layers）')
  local K = assert(spec.kit, 'view_settle: 需要 spec.kit（view_kit）')
  local THEME = assert(cfg.THEME, 'view_settle: config.THEME 必须是 THEME（= STYLE.chrome）')
  local MODE_THEME = cfg.MODE_THEME or {}
  local NUM = cfg.NUM or {}
  local PHONE = NUM.PHONE or {}
  local COPY = cfg.COPY or {}
  local SETTLE_OPT = cfg.SETTLE_OPT or {}

  -- 层名先过一遍 view_layers（层名写错当场报错，而不是渲染时静默按 hud 处理）
  for _, name in pairs(M.LAYER) do L.order(name) end

  local S = {}

  -- ===== 颜色工具（ARGB ↔ 通道；与 view_node.unpack / view_kit.C 同口径）=====
  local function parts(c)
    local v = c or 0
    if v < 0 then v = v + 4294967296 end
    return (v // 16777216) % 256, (v // 65536) % 256, (v // 256) % 256, v % 256
  end
  -- 任何颜色 → alpha=255 的不透明版（观感 = 压在 base 上的结果）。这是结构约束 C1。
  local function opaque(base, c)
    local a, r, g, b = parts(c)
    if a == 255 then return c end
    return K.over(base, K.C(255, r, g, b), a / 255)
  end

  -- MS.opts 的 mix：k>0 向白(255)靠，k<0 向墨(16)靠（第三档字色与三态色板用）
  local function mix(c, k)
    if not k or k == 0 then return c end
    local a, r0, g0, b0 = parts(c)
    local tt = (k > 0) and 255 or 16
    local kk = (k < 0) and -k or k
    local function ch(v)
      local n = math.floor(v + (tt - v) * kk + 0.5)
      if n < 0 then n = 0 end
      if n > 255 then n = 255 end
      return n
    end
    return K.C(a, ch(r0), ch(g0), ch(b0))
  end

  -- 文字框高：MS.opts 用 ⌊字号×1.5+6⌋（≥ view_kit.textMinH 的 1.45×+6 ⇒ 引擎不会 fits=false）
  local function textH(font) return math.floor(font * 1.5 + 6) end
  local function tagOf(id) return id:sub(1, 1):upper() .. id:sub(2) end

  -- ===== 选项声明（config 优先，缺项用兜底；两条分支 = 结构约束 C3）=====
  local function optionsOf(device)
    local decls = {}
    if device == 'mobile' then
      local acts = PHONE.actions
      if type(acts) ~= 'table' or #acts < 1 then acts = M.FALLBACK_PAD end
      for i = 1, #acts do
        local a = acts[i]
        local rank = a.rank or i
        decls[#decls + 1] = {
          id = a.act or M.OPT_IDS[rank] or M.OPT_IDS[i] or ('opt' .. i),
          key = a.key or 'R',
          label = a.label or '',
          rank = rank,
          prefix = false,             -- 手机端标签照抄 NUM.PHONE.actions（无 [R] 前缀）
        }
      end
    else
      local items = SETTLE_OPT.items
      if type(items) ~= 'table' or #items < 1 then items = M.FALLBACK_OPT end
      for i = 1, #items do
        local it = items[i]
        local rank = it.rank or i
        decls[#decls + 1] = {
          id = M.OPT_IDS[rank] or M.OPT_IDS[i] or ('opt' .. i),
          key = it.key or 'R',
          label = it.label or '',
          rank = rank,
          prefix = true,              -- MS.opts: '['..key..'] '..label
        }
      end
    end
    return decls
  end

  -- ===== 主入口：opts → node 数组 =====
  S.settle = function(opts)
    opts = opts or {}
    local device = opts.device or 'pc'
    if device ~= 'pc' and device ~= 'mobile' then
      error("view_settle: opts.device 只认 'pc' / 'mobile'，收到 " .. tostring(device))
    end
    -- opts.style：选项的表现形态。'text' = 键位提示文字（PC 默认）；'pill' = 胶囊。
    -- 手机没有键盘 ⇒ 『只给文字』在触摸屏上不成立，device='mobile' 一律走胶囊（兜底，不随 style 变）。
    local style = opts.style
    if style ~= nil and style ~= 'auto' and style ~= 'pill' and style ~= 'text' then
      error("view_settle: opts.style 只认 'auto' / 'pill' / 'text'，收到 " .. tostring(style))
    end
    local variant = (device == 'mobile' or style == 'pill') and 'pill' or 'text'
    local mode = (opts.mp and opts.mp.mode) or opts.mode or 'casual'
    local mt = MODE_THEME[mode] or MODE_THEME.casual or {}
    local accent = mt.accent or THEME.textMain
    local frame = mt.frame or THEME.gold
    local a = opts.alpha or 255                  -- 与 settleSetColors(a) 同口径（0..255 淡入）
    a = math.max(0, math.min(255, math.floor(a)))
    local canvas = opts.canvas or { 1600, 900 }
    local W, H = canvas[1] or 1600, canvas[2] or 900

    local cw = math.min(W - M.CARD.PADX, M.CARD.W)      -- layoutSettle
    local ch = opts.cardH or M.CARD.H                   -- 缺省 400（照抄现网）
    local cdy = (ch - M.CARD.H) / 2                     -- 卡高变了 ⇒ 卡内东西整体居中
    local cardBottom = -ch / 2
    local txtW = cw - M.TXT_INSET
    local wash = THEME.scrim or THEME.wall              -- 观感基准（C1 的预混底）

    local out = {}
    local function add(n) out[#out + 1] = n return n end

    -- ===== ① 遮罩（wash 层：只压暗，不参与选项）=====
    add {
      key = 'settleWash', name = 'settleWash', role = M.ROLE.scrim,
      layer = M.LAYER.wash, tpl = 'cell',
      pos = { 0, 0 }, size = { W + 60, H + 60 }, color = wash,
    }
    -- ===== ② 描边 + 面板 + 三条装饰带（panel 层）=====
    add {
      key = 'settleBorder', name = 'settleBorder', role = M.ROLE.shell,
      layer = M.LAYER.panel, tpl = 'cell',
      pos = { 0, 0 }, size = { cw + 8, ch + 8 }, color = opaque(wash, THEME.bezel),
    }
    add {
      key = 'settleCard', name = 'settleCard', role = M.ROLE.card,
      layer = M.LAYER.panel, tpl = 'cell',
      pos = { 0, 0 }, size = { cw, ch }, color = opaque(wash, THEME.panel),
    }
    for i = 1, #M.BARS do
      local b = M.BARS[i]
      local col = (b.color == 'frame') and frame or THEME.gold
      local by = (i == 1) and (ch / 2 - 3) or (b.y + cdy)   -- 顶条跟着卡顶，细带跟着内容
      add {
        key = 'settleBar' .. i, name = 'settleBar' .. i, role = M.ROLE.rule,
        layer = M.LAYER.panel, tpl = 'cell',
        pos = { 0, by }, size = { cw - b.inset, b.h }, color = opaque(wash, col),
      }
    end

    -- ===== ③ 五行卡内文字（card 层）——字号/框高/字色照 settleSetColors =====
    local noteText, noteColor
    if type(opts.note) == 'string' then
      noteText, noteColor = opts.note, opts.noteColor
    else
      local recs = COPY.settle
      if type(recs) ~= 'table' or #recs < 1 then recs = M.FALLBACK_NOTE end
      local idx = opts.noteIdx or 1
      local rec = recs[idx] or recs[1]
      if type(rec) == 'table' then
        noteText = (tostring(rec.text or ''):gsub('{lines}', tostring(opts.lines or 0)))
        noteColor = rec.color
      end
    end
    if opts.mp then noteText = M.mpStatus(opts.mp).note end
    if type(noteText) ~= 'string' then noteText = '' end
    local noteRGB = M.NOTE_RGB_FALLBACK
    if noteColor ~= nil then
      local _, r0, g0, b0 = parts(noteColor)
      noteRGB = { r0, g0, b0 }
    end
    local function dk(k) return math.floor(a * k) end        -- settleSetColors 的三档 alpha
    local titleText = opts.title
    if type(titleText) ~= 'string' then
      if opts.win then
        titleText = M.WIN_TITLE[mode] or '你赢了！'
      else
        titleText = M.TITLE
      end
    end
    local texts = {
      { key = 'settleTitle', y = M.Y.title, font = M.FONT.title, h = M.H.title,
        text = titleText, color = K.C(dk(1), 185, 138, 60) },               -- 深金
      { key = 'settleScore', y = M.Y.score, font = M.FONT.score, h = M.H.score,
        text = '本局 ' .. tostring(opts.score or 0) .. ' 分',
        color = K.C(dk(1), 214, 126, 46) },                                 -- 暖橙
      { key = 'settleBest', y = M.Y.best, font = M.FONT.best, h = M.H.best,
        text = '最高 ' .. tostring(opts.best or 0), color = K.C(dk(1), 62, 74, 99) },
      { key = 'settleInfo', y = M.Y.info, font = M.FONT.info, h = M.H.info,
        text = '消行 ' .. tostring(opts.lines or 0) .. ' 行\u{3000}\u{3000}落块 '
          .. tostring(opts.pieceCount or 0) .. '\u{3000}\u{3000}等级 '
          .. tostring(opts.level or 1),
        color = K.C(dk(0.82), 124, 140, 168) },
      { key = 'settleNote', y = M.Y.note, font = M.FONT.note, h = M.H.note,
        text = noteText, color = K.C(dk(0.88), noteRGB[1], noteRGB[2], noteRGB[3]) },
    }
    for i = 1, #texts do
      local t = texts[i]
      local n = K.text {
        key = t.key, name = t.key, x = 0, y = t.y + cdy, w = txtW, h = t.h,
        text = t.text, font = t.font, color = t.color, layer = M.LAYER.card,
      }
      n.role = M.ROLE.cardText
      add(n)
    end

    -- ===== ④ 选项带（touch 层；行位置由卡矩形反解 = 结构约束 C2）=====
    local decls = optionsOf(device)
    local keys = opts.keyLabels or {}
    local row = {}
    local function push(n, id, group)
      n.opt, n.optId, n.optGroup = true, id, group
      row[#row + 1] = n
    end
    for i = 1, #decls do
      local d = decls[i]
      local cb = opts[M.CB[d.id] or '']
      local key = keys[d.id] or d.key
      local label = d.label
      if opts.mp then
        local status = M.mpStatus(opts.mp)
        if d.id == 'restart' then label = status.restart
        elseif d.id == 'home' or d.id == 'backHome' then label = status.home end
      end
      if d.prefix then label = string.format(M.OPT_HINT_FMT, key, label) end
      local rank = d.rank
      local group = 'opt' .. i
      local t = tagOf(d.id)

      if variant == 'pill' then
        -- 胶囊：几何按设备取（手机 = NUM.PHONE，主键 ×1.15；PC = MS.opts variant P 三档），
        -- 配色两处共用 MS.opts 三档（全部不透明）；两端必须 circle 图元才是圆角。
        local w, h, font
        if device == 'mobile' then
          w = (rank == 1) and ((PHONE.ACT_W or M.ACT.W) * M.ACT.PRIMARY)
            or (PHONE.ACT_W or M.ACT.W)
          h = PHONE.ACT_H or M.ACT.H
          font = M.ACT.FONT
        else
          w = M.OPT_W[rank] or M.OPT_W[#M.OPT_W]
          h = M.OPT_H[rank] or M.OPT_H[#M.OPT_H]
          font = M.OPT_FONT[rank] or M.OPT_FONT[#M.OPT_FONT]
        end
        local pad = (rank == 3) and 5 or 7
        local rimColor = (rank == 3) and K.C(255, 214, 196, 158) or THEME.gold
        local fill, ink, kind
        if rank == 1 then
          fill, ink, kind = accent, K.C(255, 255, 255, 255), 'fill'
        elseif rank == 2 then
          fill, ink, kind = THEME.card, THEME.textMain, 'line'
        else
          fill, ink, kind = K.C(255, 250, 245, 238), mix(THEME.textMain, 0.30), 'flat'
        end
        local rimCol, fillCol = opaque(wash, rimColor), opaque(wash, fill)
        -- 标签控件名：PC 用 tests/37 契约 optT1..3；手机用 settleLabel*
        -- （刻意避开现网 pad 的 pta*/pba*/pea* 家族 ⇒ 见测试 F1「pad 通道复发」守卫）
        local labelKey = (device == 'mobile') and ('settleLabel' .. t) or ('optT' .. i)
        local nodes = K.pill {
          key = 'settleRim' .. t, x = 0, y = 0, w = w + pad, h = h + pad,
          color = rimCol, layer = M.LAYER.touch, capShape = 'circle',
        }
        for k = 1, #nodes do
          nodes[k].role = M.ROLE.capRim
          push(nodes[k], d.id, group)
        end
        nodes = K.pill {
          key = 'settleCap' .. t, x = 0, y = 0, w = w, h = h,
          color = fillCol, layer = M.LAYER.touch, capShape = 'circle',
        }
        for k = 1, #nodes do
          local n = nodes[k]
          n.role = M.ROLE.capFill
          -- 三态色板：照 MS.opts paint() 的 mix 系数（接线方可用；render.lua 目前不读）
          n.state = {
            kind = kind,
            hoverK = (kind == 'fill') and -0.13 or (kind == 'line') and 0.78 or 0.04,
            pressK = (kind == 'fill') and -0.26 or (kind == 'line') and 0.60 or -0.10,
            rimHoverK = 0.10, rimPressK = -0.34, dy = -3,
          }
          push(n, d.id, group)
        end
        local lb = K.text {
          key = labelKey, name = labelKey, x = 0, y = -1, w = w - 8, h = textH(font),
          text = label, font = font, color = ink, layer = M.LAYER.touch,
        }
        lb.role = M.ROLE.capLabel
        push(lb, d.id, group)
        local hit = K.hit {
          key = 'hit' .. t, name = 'hotSettle' .. key, x = 0, y = 0,
          w = w + M.HITPAD, h = h + M.HITPAD, layer = M.LAYER.touch,
          on = cb and { CursorClick = cb } or nil,
        }
        hit.role = M.ROLE.hit
        hit.hitKey = key
        push(hit, d.id, group)
      else
        -- PC：只出键位提示文字（无胶囊 = 结构约束 C3）+ 透明热区（鼠标仍可点）
        local w = M.OPT_W[rank] or M.OPT_W[#M.OPT_W]
        local font = M.OPT_FONT[rank] or M.OPT_FONT[#M.OPT_FONT]
        local ink = (rank == 1) and K.C(255, 62, 74, 99)
          or (rank == 2) and (THEME.textDim or K.C(255, 82, 97, 107))
          or (THEME.hint or K.C(255, 96, 126, 152))
        local h = textH(font)
        local tn = K.text {
          key = 'optT' .. i, name = 'optT' .. i, x = 0, y = 0, w = w, h = h,
          text = label, font = font, color = ink, layer = M.LAYER.card,
        }
        tn.role = M.ROLE.hint
        push(tn, d.id, group)
        local hit = K.hit {
          key = 'hit' .. t, name = 'hotSettle' .. key, x = 0, y = 0,
          w = w + M.HITPAD, h = h + M.HITPAD, layer = M.LAYER.touch,
          on = cb and { CursorClick = cb } or nil,
        }
        hit.role = M.ROLE.hit
        hit.hitKey = key
        push(hit, d.id, group)
      end
    end

    -- 水平：按 optGroup 聚合（组宽取该组最宽节点 = 热区），居中排一行，净距 OPT_GAP
    local groups, groupW = {}, {}
    for i = 1, #row do
      local n = row[i]
      local g = n.optGroup
      if groupW[g] == nil then
        groups[#groups + 1] = g
        groupW[g] = 0
      end
      local w = (n.size and n.size[1]) or 0
      if w > groupW[g] then groupW[g] = w end
    end
    local total = 0
    for g = 1, #groups do total = total + groupW[groups[g]] end
    total = total + M.OPT_GAP * (#groups - 1)
    local cursor = -total / 2
    local cx = {}
    for g = 1, #groups do
      local gw = groupW[groups[g]]
      cx[groups[g]] = cursor + gw / 2
      cursor = cursor + gw + M.OPT_GAP
    end
    -- 垂直：行内最高节点（含热区）的顶边贴到「卡底 - ROW_GAP」
    local rowTop = 0
    for i = 1, #row do
      local n = row[i]
      local top = (n.pos[2] or 0) + ((n.size and n.size[2]) or 0) / 2
      if top > rowTop then rowTop = top end
    end
    local rowY = cardBottom - M.ROW_GAP - rowTop
    for i = 1, #row do
      local n = row[i]
      n.pos[1] = (n.pos[1] or 0) + (cx[n.optGroup] or 0)
      n.pos[2] = (n.pos[2] or 0) + rowY
      add(n)
    end

    return out
  end

  -- ===== 多人结算（task-3）：opts → node 数组（两套版式共用一张卡）=====
  -- opts = { layout='rank'|'winner', mode='coop'|'pvp', pairs={…}, winner={tag,team},
  --          reason='topped'|'clear'|'time', ai={score,lines,level}, blame={tag,player,note},
  --          canvas={W,H}, cardH=, alpha=0..255 }
  -- pairs 每项 = { tag='P12', color=对色, players={'P1','P2'}, score=320, lines=9, level=2,
  --               toppedOut=false, online=true, team='blue'|'red', lastPlayer='P4' }
  -- 返回 node 数组（与 S.settle 同契约：纯描述，不建控件）。
  S.settleMP = function(opts)
    opts = opts or {}
    local layout = opts.layout or 'rank'
    if not M.MP.LAYOUTS[layout] then
      error("view_settle.settleMP: opts.layout 只认 'rank' / 'winner'，收到 " .. tostring(layout))
    end
    local mode = opts.mode or 'coop'
    if mode ~= 'coop' and mode ~= 'pvp' then
      error("view_settle.settleMP: opts.mode 只认 'coop' / 'pvp'，收到 " .. tostring(mode))
    end
    local src = opts.pairs
    if type(src) ~= 'table' or #src < 1 then
      error('view_settle.settleMP: 需要 opts.pairs（至少一对）')
    end

    local canvas = opts.canvas or { 1600, 900 }
    local W, H = canvas[1] or 1600, canvas[2] or 900
    local cw = math.min(W - M.CARD.PADX, M.CARD.W)      -- 与 S.settle 同一套卡宽
    -- 卡高：内容按 400 板排（六槽/排行榜/胶囊都是固定 y 偏移），**不允许比 400 更矮**——
    -- 2026-12-07 复核实测 cardH=360 时内容溢出卡底 23px、与操作带热区相交 3960px²；
    -- 320 时 16896px²。需要更矮的卡等于重新排版式，另一张卡的事，这里直接夹到底。
    local ch = math.max(M.CARD.H, tonumber(opts.cardH) or M.CARD.H)
    local cdy = (ch - M.CARD.H) / 2
    local txtW = cw - M.TXT_INSET
    local rowW = cw - M.MP.ROW_INSET
    local a = opts.alpha or 255
    a = math.max(0, math.min(255, math.floor(a)))
    local function dk(k) return math.floor(a * k) end

    local wash = THEME.scrim or THEME.wall
    local cardBg = opaque(wash, THEME.panel)
    local ruleGold = opaque(wash, THEME.gold)
    local goldDeep = opaque(wash, THEME.goldDeep or THEME.gold)
    local inkC = THEME.textMain
    local subC = THEME.textSub or THEME.textMain
    local dimC = THEME.textDim or THEME.textSub or THEME.textMain
    local mt = MODE_THEME[mode] or {}
    local frame = mt.frame or THEME.gold
    local DEAD = K.C(255, M.MP.DEAD_RGB[1], M.MP.DEAD_RGB[2], M.MP.DEAD_RGB[3])

    local out = {}
    local function add(n) out[#out + 1] = n return n end
    local function rect(key, x, y, w, h, color, layer)
      return add { key = key, name = key, tpl = 'cell', layer = layer or 'card',
        pos = { x, y }, size = { w, h }, color = color }
    end
    local function txt(key, s, x, y, w, h, font, color, layer)
      return add(K.text { key = key, name = key, x = x, y = y, w = w, h = h,
        text = s, font = font, color = color, layer = layer or 'card' })
    end

    -- ===== 数据：排序 → 截到 4 对 =====
    local sorted = M.sortPairs(src)
    local nShow = math.min(#sorted, M.MP.MAX_PAIRS)
    local shown = {}
    for i = 1, nShow do shown[i] = sorted[i] end

    local function ptag(p) return tostring(p.tag or 'P??') end
    local function pwho(p)
      local ps = p.players
      if type(ps) ~= 'table' then return '' end
      local list = {}
      for i = 1, #ps do list[#list + 1] = tostring(ps[i]) end
      return table.concat(list, ' · ')
    end
    local function pcol(p) return opaque(wash, p.color or THEME.tick or goldDeep) end
    local function ptagInk(p) return M.blend(pcol(p), inkC, 0.35) end
    local function pscore(p) return tostring(tonumber(p.score) or 0) end
    local function plines(p) return tostring(tonumber(p.lines) or 0) end
    local function poff(p) return (p.online == false) and '（离线）' or '' end
    -- （胶囊字色自 2026-12-07 起不用"亮色判白/墨字"那套：底改成奶油淡底后，字统一用
    --  「对色往墨里混 45%」，深浅对色在奶油底上都够对比度，也不必再按亮度分支。）

    -- 队伍：pvp 用 pair.team；缺省按顺序对半分（服务端该下发 team，这只是出图兜底）
    local function teamOf(p, idx)
      if p.team and M.MP.TEAM[p.team] then return p.team end
      if mode ~= 'pvp' then return nil end
      return (idx <= math.ceil(nShow / 2)) and 'blue' or 'red'
    end
    local teamScore = { blue = 0, red = 0 }
    local totalScore, totalLines = 0, 0
    for i = 1, nShow do
      local p = shown[i]
      totalScore = totalScore + (tonumber(p.score) or 0)
      totalLines = totalLines + (tonumber(p.lines) or 0)
      local t = teamOf(p, i)
      if t then teamScore[t] = teamScore[t] + (tonumber(p.score) or 0) end
    end

    -- ===== 胜方 / 结束原因 =====
    local win = (type(opts.winner) == 'table') and opts.winner or {}
    local winTeam = (win.team and M.MP.TEAM[win.team]) and win.team or nil
    if mode == 'pvp' and not winTeam then
      if teamScore.blue > teamScore.red then winTeam = 'blue'
      elseif teamScore.red > teamScore.blue then winTeam = 'red' end
    end
    local winName
    if win.tag ~= nil then
      winName = tostring(win.tag)
    elseif mode == 'pvp' and winTeam then
      winName = M.MP.TEAM[winTeam].name
    end
    local reasonText = M.MP.REASON[opts.reason or ''] or M.MP.REASON_DEFAULT

    -- ===== 顶死背锅（§5.3）：哪一对顶死 + 最后落块是谁 =====
    local blame = (type(opts.blame) == 'table' and opts.blame.tag ~= nil) and opts.blame or nil
    if not blame then
      for i = 1, nShow do
        local p = shown[i]
        if p.toppedOut then
          blame = { tag = ptag(p), player = p.lastPlayer }
          break
        end
      end
    end
    local blameText
    if blame then
      local who = blame.player and tostring(blame.player) or nil
      blameText = '顶死：' .. tostring(blame.tag) .. ' —— '
        .. (who and ('最后一手由 ' .. who .. ' 落下') or '最后一手未记录')
      if blame.note ~= nil then blameText = blameText .. '（' .. tostring(blame.note) .. '）' end
    else
      blameText = '无顶死 · 全员存活'
    end

    -- ⚠ opts.alpha（多人结算）当前只接到**卡内标题/大字**的颜色（dk() 那几处），不是整层淡入：
    -- 卡/行/带/胶囊仍是 alpha=255。2026-12-07 复核点名过这点；要整层淡入请在图外做（把
    -- settleMP 的返回表统一乘 alpha 再交给 render），不要依赖这个参数。
    -- ===== ① 遮罩（panel：必须压在对局屏 hud 之上；wash 只有 10 罩不住）=====
    local _, scr, scg, scb = M.parts(wash)
    add { key = 'mpSettleScrim', name = 'mpSettleScrim', role = M.ROLE.scrim, layer = 'panel',
      tpl = 'cell', pos = { 0, 0 }, size = { W + 60, H + 60 },
      color = K.C(M.MP.SCRIM_ALPHA, scr, scg, scb) }

    -- ===== ② 卡骨架（与 S.settle 同一套几何：780×400 + 三条装饰带）=====
    add { key = 'mpSettleBorder', name = 'mpSettleBorder', role = M.ROLE.shell, layer = 'panel',
      tpl = 'cell', pos = { 0, 0 }, size = { cw + 8, ch + 8 },
      color = opaque(wash, THEME.bezel) }
    add { key = 'mpSettleCard', name = 'mpSettleCard', role = M.ROLE.card, layer = 'panel',
      tpl = 'cell', pos = { 0, 0 }, size = { cw, ch }, color = cardBg }
    for i = 1, #M.BARS do
      local b = M.BARS[i]
      local col = (b.color == 'frame') and frame or THEME.gold
      local by = (i == 1) and (ch / 2 - 3) or (b.y + cdy)
      rect('mpSettleBar' .. i, 0, by, cw - b.inset, b.h, opaque(wash, col), 'panel')
    end

    -- ===== ③ 版式 =====
    local RANK, PVP, COL, COLW, W2 = M.MP.RANK, M.MP.PVP, M.MP.COL, M.MP.COLW, M.MP.WIN

    -- 一行（对色条 + P12 + 两名玩家 + 分值 + 消行 + 顶死标注）；emph = { rim=, bg= }
    local function rankRow(idx, p, y, hh, fonts, ths, emph)
      local yc = y + cdy
      if emph and emph.rim then rect('mpRankRim' .. idx, 0, yc, rowW + 8, hh + 8, emph.rim) end
      rect('mpRankRow' .. idx, 0, yc, rowW, hh, emph and emph.bg or cardBg)
      rect('mpRankBar' .. idx, COL.bar, yc, COLW.bar, hh - M.MP.BARH, pcol(p))
      local tagInk = (p.online == false) and dimC or ptagInk(p)
      txt('mpRankTag' .. idx, ptag(p), COL.tag, yc, COLW.tag, ths.tag, fonts.tag, tagInk)
      txt('mpRankWho' .. idx, pwho(p) .. poff(p), COL.who, yc, COLW.who, ths.who,
        fonts.who, dimC)
      txt('mpRankScore' .. idx, pscore(p) .. ' 分', COL.score, yc, COLW.score, ths.score,
        fonts.score, inkC)
      txt('mpRankLines' .. idx, plines(p) .. ' 行', COL.lines, yc, COLW.lines, ths.lines,
        fonts.lines, subC)
      if p.toppedOut then
        txt('mpDead' .. idx, '顶死', COL.dead, yc, COLW.dead, ths.dead, fonts.dead, DEAD)
      end
    end

    if layout == 'rank' then
      -- 标题（A 用 44 号大字，落在 M.Y.title 槽 = 与单机结算同一条基线）
      txt('mpRankTitle', M.MP.TITLE[mode], 0, M.Y.title + cdy, txtW, M.H.title, M.FONT.title,
        K.C(dk(1), 185, 138, 60))
      if mode == 'coop' then
        -- 行组在正文区（两条金线之间）垂直居中：4 对时 y0=75（几乎贴顶，仍是排行榜），
        -- 2 对时 y0=25（居中，不留"卡中间空一大块"）。y0 有常量兜底，改动先看 RANK.y0。
        local bodyTop, bodyBottom = M.BARS[2].y, M.BARS[3].y
        local groupH = nShow * RANK.h + math.max(0, nShow - 1) * RANK.gap
        local y0 = (bodyTop + bodyBottom) / 2 + (groupH - RANK.h) / 2
        if nShow >= M.MP.MAX_PAIRS then y0 = RANK.y0 end
        for i = 1, nShow do
          local y = y0 - (i - 1) * (RANK.h + RANK.gap)
          local emph = (i == 1)
            and { rim = ruleGold, bg = M.blend(THEME.gold, THEME.card, 0.70) } or nil
          rankRow(i, shown[i], y, RANK.h, RANK.font, RANK.th, emph)
        end
      else
        -- 对抗：蓝队 / 红队两段（每队最多 2 对），段内同样按分数降序
        local secs = {
          { key = 'blue', list = {}, headY = PVP.headY[1], rows = PVP.rowY[1] },
          { key = 'red', list = {}, headY = PVP.headY[2], rows = PVP.rowY[2] },
        }
        for i = 1, nShow do
          local t = teamOf(shown[i], i)
          local sec = (t == 'red') and secs[2] or secs[1]
          sec.list[#sec.list + 1] = shown[i]
        end
        local idx = 0
        for s = 1, #secs do
          local sec = secs[s]
          local TEAM = M.MP.TEAM[sec.key]
          local tc = TEAM.color
          local head = TEAM.name .. ((winTeam == sec.key) and ' · 胜' or '')
            .. ' · 总分 ' .. teamScore[sec.key]
          rect('mpRankHeadBand' .. s, 0, sec.headY + cdy, rowW, PVP.headH,
            M.blend(tc, THEME.card, 0.82))
          rect('mpRankHeadBar' .. s, COL.bar, sec.headY + cdy, COLW.bar, PVP.headH - 8,
            opaque(wash, tc))
          txt('mpRankHead' .. s, head, 0, sec.headY + cdy, rowW - 30, PVP.th.head,
            PVP.font.head, M.blend(tc, inkC, 0.45))
          for i = 1, #sec.list do
            idx = idx + 1
            local ry = sec.rows[i]
            if not ry then ry = sec.rows[#sec.rows] - (i - #sec.rows) * (PVP.rowH + 4) end
            -- 用户 2026-12-07 裁决：**不要红框**。队伍色只留"小标题底色 + 8px 色条"，行内只给一层
            -- 极淡底色——红队的描边在浅底上读作"警报/报错"，与结算页要的灵动可爱简洁相反。
            local emph = (i == 1) and { bg = M.blend(tc, THEME.card, 0.86) } or nil
            rankRow(idx, sec.list[i], ry, PVP.rowH, PVP.font, PVP.th, emph)
          end
        end
      end
    else
      -- B：胜方大字 + 一行副标 + 小胶囊平铺 + 顶死标注
      txt('mpWinTitle', M.MP.TITLE[mode], 0, M.Y.title + cdy, txtW, M.MP.EYEBROW_H, 22,
        K.C(dk(1), 185, 138, 60))
      local bigText, bigColor
      if mode == 'coop' then
        -- 用户 2026-12-07 裁决（D4）：单对合作时主字点名该对（P12 胜！）；
        -- 多对合作仍用团队口径「合作成功！」——只点名一对会读成「别人输了」。
        local one = (nShow == 1) and (winName or (shown[1] and shown[1].tag)) or nil
        bigText = one and string.format(M.MP.WIN_FMT, one) or M.MP.WIN_BIG.coop
        bigColor = goldDeep
      else
        bigText = winName and string.format(M.MP.WIN_FMT, winName) or '平局'
        bigColor = goldDeep                          -- 统一描金（队伍色留给底栏信息带）
      end
      local subText
      if mode == 'coop' then
        subText = (winName and (winName .. ' 胜 · ') or '') .. '总分 ' .. totalScore
          .. ' · 消行 ' .. totalLines .. ' · ' .. reasonText
      else
        subText = (winName and (winName .. ' 胜') or '平局') .. ' · 总分 '
          .. teamScore.blue .. ' : ' .. teamScore.red .. ' · ' .. reasonText
      end
      txt('mpWinBig', bigText, 0, W2.bigY + cdy, txtW, W2.bigH, W2.bigFont, bigColor)
      txt('mpWinSub', subText, 0, W2.subY + cdy, txtW, W2.subH, W2.subFont, subC)
      for i = 1, nShow do
        local p = shown[i]
        local x = (i - (nShow + 1) / 2) * (W2.pillW + W2.pillGap)
        -- 胶囊：奶油底 + 对色墨字（原来是实心对色 + 白/墨字）。用户 2026-12-07「可爱简洁」：
        -- 满色块在奶油卡上像标签贴纸，浅底 + 同色系的字才是这套 UI 的语汇（单机结算的按钮也是这么做的）。
        local pill = K.pill { key = 'mpWinCap' .. i, x = x, y = W2.pillY + cdy,
          w = W2.pillW, h = W2.pillH, color = M.blend(pcol(p), THEME.card, 0.70),
          layer = 'card', capShape = 'circle' }
        for j = 1, #pill do add(pill[j]) end
        txt('mpWinTag' .. i, ptag(p) .. ' ' .. pscore(p), x, W2.pillY + cdy,
          W2.pillW - 10, W2.pillTextH, W2.pillFont, M.blend(pcol(p), inkC, 0.45))
        if p.toppedOut then
          txt('mpDead' .. i, '顶死', x, W2.deadY + cdy, M.MP.DEAD_W, W2.deadH, W2.deadFont, DEAD)
        end
      end
    end

    -- ===== ④ 底栏：模式补充行 + 顶死背锅行（两版式都有，位置按版式错开）=====
    local infoY = (layout == 'rank') and M.MP.FOOT.rankInfoY or M.MP.FOOT.winInfoY
    local blameY = (layout == 'rank') and M.MP.FOOT.rankBlameY or M.MP.FOOT.winBlameY
    local infoText, bandCol
    if mode == 'coop' then
      local ai = (type(opts.ai) == 'table') and opts.ai or {}
      infoText = 'AI 盘 · 得分 ' .. tostring(ai.score or 0) .. ' · 消行 '
        .. tostring(ai.lines or 0) .. ' · 等级 ' .. tostring(ai.level or 1)
      bandCol = M.blend(THEME.gold, THEME.card, 0.62)
    else
      if layout == 'rank' then
        infoText = (winName and (winName .. ' 胜 · ') or '') .. '总分 '
          .. teamScore.blue .. ' : ' .. teamScore.red
      else
        infoText = '蓝队 总分 ' .. teamScore.blue .. ' · 红队 总分 ' .. teamScore.red
      end
      bandCol = winTeam and M.blend(M.MP.TEAM[winTeam].color, THEME.card, 0.82)
        or M.blend(THEME.gold, THEME.card, 0.62)
    end
    rect('mpInfoBand', 0, infoY + cdy, rowW, M.MP.FOOT.bandH, bandCol)
    txt('mpInfo', infoText, 0, infoY + cdy, rowW - 20, M.MP.FOOT.th, M.MP.FOOT.font, inkC)
    txt('mpBlame', blameText, 0, blameY + cdy, txtW, M.MP.FOOT.th, M.MP.FOOT.font, subC)

    -- ===== ⑤ 操作带（2026-12-07 用户裁决「要」，交接 §4.2）=====
    -- 结构约束 C2：行位置由卡矩形**反解**（rowY = 卡底 - ROW_GAP - 行内最高节点/2）⇒ 与卡重叠恒为 0，
    -- 不靠人记住"先建卡 / 别压 12px"。热区恒在 touch 层（高于 card/panel），尺寸 = 视觉 +12。
    -- ⚠ 净距口径（2026-12-07 复核）：ROW_GAP=8 是到**卡面**（cw×ch）；卡外还有一层描边面板
    -- （cw+8/ch+8），所以到描边外沿的实际净距是 8-4=4px。看"会不会压卡"看的是卡面，别拿描边量。
    -- 两设备都出胶囊（浮层下面还有盘，PC 也不能只给文字）——device 只决定尺寸档与键位前缀。
    local device = opts.device or 'pc'
    if device ~= 'pc' and device ~= 'mobile' then
      error("view_settle.settleMP: opts.device 只认 'pc' / 'mobile'，收到 " .. tostring(device))
    end
    local hs = M.MP.OPT
    local function copyAt(path)
      local cur = COPY
      for seg in tostring(path):gmatch('[^.]+') do
        if type(cur) ~= 'table' then return nil end
        cur = cur[seg]
      end
      return cur
    end
    local hintFmt = copyAt(M.MP.COPY_KEY.hintFmt)
    if type(hintFmt) ~= 'string' then hintFmt = M.MP.OPT_FALLBACK.hintFmt end
    local optNodes = {}
    local function pushOpt(n, group)
      n.opt, n.optGroup = true, group
      optNodes[#optNodes + 1] = n
    end
    for i = 1, #hs.IDS do
      local id, rank = hs.IDS[i], i
      local label = copyAt(M.MP.COPY_KEY.opt[id])
      if type(label) ~= 'string' then label = M.MP.OPT_FALLBACK[id] or '' end
      local key = hs.KEYS[id] or 'R'
      local w, h, font
      if device == 'mobile' then
        -- 触摸屏没有键盘 ⇒ 手机胶囊标签不带键位前缀（同 NUM.PHONE.actions 口径）
        w = (rank == 1) and ((PHONE.ACT_W or hs.PHONE_ACT_W) * hs.PHONE_PRIMARY)
          or (PHONE.ACT_W or hs.PHONE_ACT_W)
        h = PHONE.ACT_H or hs.PHONE_ACT_H
        font = hs.PHONE_FONT
      else
        w = hs.W[rank] or hs.W[#hs.W]
        h = hs.H[rank] or hs.H[#hs.H]
        font = hs.FONT[rank] or hs.FONT[#hs.FONT]
        label = string.format(hintFmt, key, label)      -- MS.opts: '['..key..'] '..label
      end
      local pad = 7
      local fill, ink, kind
      if rank == 1 then
        -- 主键 = 模式**深色**（MODE_THEME[mode].frame）实心 + 白字。
        -- 不用 accent：合作 accent=D_ICE 亮度 202，白字压上去看不见（单机结算的主键是深色模式色）。
        fill, ink, kind = frame, K.C(255, 255, 255, 255), 'fill'
      else
        fill, ink, kind = THEME.card, THEME.textMain, 'line'
      end
      local rimCol, fillCol = opaque(wash, THEME.gold), opaque(wash, fill)
      local pill = K.pill { key = 'mpOptRim' .. i, x = 0, y = 0, w = w + pad, h = h + pad,
        color = rimCol, layer = 'touch', capShape = 'circle' }
      for k = 1, #pill do
        pill[k].role = M.ROLE.capRim
        pushOpt(pill[k], i)
      end
      pill = K.pill { key = 'mpOptCap' .. i, x = 0, y = 0, w = w, h = h, color = fillCol,
        layer = 'touch', capShape = 'circle' }
      for k = 1, #pill do
        local n = pill[k]
        n.role = M.ROLE.capFill
        -- 三态色板与单机 MS.opts paint() 同系数（接线方可用；render.lua 目前不读）
        n.state = {
          kind = kind,
          hoverK = (kind == 'fill') and -0.13 or 0.78,
          pressK = (kind == 'fill') and -0.26 or 0.60,
          rimHoverK = 0.10, rimPressK = -0.34, dy = -3,
        }
        pushOpt(n, i)
      end
      local lb = K.text { key = 'mpOptLabel' .. i, name = 'mpOptLabel' .. i, x = 0, y = -1,
        w = w - 8, h = textH(font), text = label, font = font, color = ink, layer = 'touch' }
      lb.role = M.ROLE.capLabel
      pushOpt(lb, i)
      local cb = opts[M.MP.CB[id]]
      local hit = K.hit { key = 'mpOptHit' .. i, name = 'hotMPSettle' .. key, x = 0, y = 0,
        w = w + hs.HITPAD, h = h + hs.HITPAD, layer = 'touch',
        on = cb and { CursorClick = cb } or nil }
      hit.role = M.ROLE.hit
      hit.hitKey = key
      pushOpt(hit, i)
    end
    -- 水平：按 optGroup 聚合（组宽 = 该组最宽节点 = 热区），居中排一行，净距 OPT.GAP
    local groups, groupW = {}, {}
    for i = 1, #optNodes do
      local n = optNodes[i]
      local g = n.optGroup
      if groupW[g] == nil then groups[#groups + 1] = g groupW[g] = 0 end
      local w = (n.size and n.size[1]) or 0
      if w > groupW[g] then groupW[g] = w end
    end
    local totalW = 0
    for g = 1, #groups do totalW = totalW + groupW[groups[g]] end
    totalW = totalW + hs.GAP * (#groups - 1)
    local cursor = -totalW / 2
    local cx = {}
    for g = 1, #groups do
      local gw = groupW[groups[g]]
      cx[groups[g]] = cursor + gw / 2
      cursor = cursor + gw + hs.GAP
    end
    -- 垂直：行内最高节点（含热区）的顶边贴到「卡底 - ROW_GAP」
    local rowTop = 0
    for i = 1, #optNodes do
      local n = optNodes[i]
      local top = (n.pos[2] or 0) + ((n.size and n.size[2]) or 0) / 2
      if top > rowTop then rowTop = top end
    end
    local rowY = (-ch / 2) - hs.ROW_GAP - rowTop
    for i = 1, #optNodes do
      local n = optNodes[i]
      n.pos[1] = (n.pos[1] or 0) + (cx[n.optGroup] or 0)
      n.pos[2] = (n.pos[2] or 0) + rowY
      add(n)
    end

    return out
  end

  return S
end

return M
