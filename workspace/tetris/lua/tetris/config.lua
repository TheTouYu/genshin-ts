--[[==========================================================================
tetris/config.lua —— 纯数据模块（数值表 / 色板 / 方块形状 / 模式表 / 规则页文案）
----------------------------------------------------------------------------
契约（官方文档 + 模拟器源码实证，见 docs/research/lua-module-contract.md）：
  * 本文件在真机/模拟器里**未挂载（只建映射不挂控件）**，由 main.lua 用 require 加载；
  * 模块 chunk 在 OnInit 阶段执行 ⇒ **顶层不许实例化控件**（本文件只有表与常量，符合）；
  * require 必须 return **恰好 1 个值** ⇒ 这里 return M（表）；
  * 模拟器 require key = 注册路径归一化（'lua/tetris/config'），另有 'default_import_file/' 别名；
    真机编辑器会给 script.path 补 'default_import_file/' 前缀 ⇒ main.lua 的加载器按
    「带前缀优先、裸路径兜底」逐个 try。
  * 调平衡只改本文件：NUM 是唯一数值来源（出处 docs/数值策划.md）。
=========================================================================]]

local M = {}

local COLS, ROWS    = 10, 20
local CELL, GAP     = 28, 2
local PITCH         = CELL + GAP
-- 模板 guid 候选表：`__GUID_*__` 由 qxqy/build.mjs 注入本工程的实际值（模拟器恒命中）；
-- 真机导入后编辑器会重新编号，所以把真机已知值也列进来。探测按「能力」判类型，不靠名字：
--   cell = image（无光标事件方法） / hit = cursor（有 AddCursorEventListener）。
-- 真机首次导入 hit 后若仍点不动，跑 `node qxqy/deploy.mjs --calibrate` 自动把新 guid 写进这里。
local TPL_GUIDS = {
  -- 候选表顺序：模拟器导出的 guid（注入）→ 地图 1073741834 实测值 → 历史值。
  -- 真机若又重编号：probeTemplate 会走能力探测 + GUID 兜底扫描（日志 probe cell/hit scan ok guid=…）。
  pulse = { __GUID_PULSE__, 1073742501 }, -- 1073741834 独立界面动效模板
  cell = { __GUID_CELL__, 1073741849, 1073741854, 1073741883 },
  hit  = { __GUID_HIT__, 1073741884, 1073741865, 1073741866, 1073741867 },
  -- 结算层**容器模板**候选：真机地图里的两个容器组 + 它们的容器节点 + 模拟器模板。
  -- 2026-10-24 真机日志实证：容器组 1073741865 在真机 `InstantiateClientUIControl` 返回 nil
  -- ⇒ 容器整棵实例化在真机不支持（要么容器不在可实例化表里，要么引擎只认叶子控件），
  -- 所以下面还有一组 settleText（单控件模板）退路，并把每条候选的探测结果打进日志。
  -- 2026-10-25 两个实验：容器模板 2210（整棵复用）/ 文字模板 2202（逐个数实例化）
  settle = { 1073742210, 1073741865, 1073741921, 1073742107 },
  -- 结算层**单控件（textbox）模板**候选：模拟器 stext + 真机模板区里的 textbox 记录（逐个试）
  -- 1073742200 = 2026-10-24 用 `gsts assets:ui template clone 1073741935 --id 1073742200 --top-level`
  -- 新建的**顶层 textbox 模板**（真机容器模板实例化不了，这个才是真机能用的那条）
  settleText = { 1073742202, 1073742200, 1073741935, 1073741923, 1073741937, 1073741934,
                 1073741933, 1073741922, __GUID_STEXT__ },
}
-- 🔴 v6.22 真机文字全灭的真因（真机日志 2026-11-16_17-28-33_3477 rec50）：
-- `platform fail inst:stext :: all candidates rejected`，而同一次启动里 rec45
-- `tpl stext=1073742202 cand=8` **探测是成功的**。
-- 根因是**键名不匹配**：配置里这张候选表叫 `settleText`，而平台层/渲染层查询用的 tplKey 是
-- `stext` ⇒ `templates['stext']` 得到 nil ⇒ 候选循环 0 次 ⇒ 兜底扫描区间又只到 1073742180，
-- 而真实模板是 **1073742202**（在区间外）⇒ 必然全灭。
-- `templates.lua` 自己知道这个别名（它写的是 `guids[name=='stext' and 'settleText' or name]`），
-- 平台层不知道——这是「同一条规则两份实现」的第四例。这里把别名收敛成**单源**：
-- 两个键指向同一张表，任何一层用哪个名字都能查到，且永远不会各自漂移。
TPL_GUIDS.stext = TPL_GUIDS.settleText
local STEP          = 1 / 60

-- ===== 数值表：唯一来源 docs/数值策划.md §2/§3/§5 —— 调平衡只改这一段 =====
-- 单表而不是 13 个 local：Lua 的 main chunk 有 200 个 local 硬上限，本文件已经贴着上限（实测）。
local NUM = {
  LEVEL_UP_LINES = 10,      -- 每 10 行升一级（docs §4.5）
  LEVEL_CAP      = 12,      -- 等级上限（110 行）：到顶不再加速（docs §3.3）
  -- 各级"每格下落拍数"（60 拍 = 1 秒）。L1=30 拍 = 0.5s/格，与旧版 GRAVITY_TICKS 一致。
  -- 节奏：0.500 0.433 0.383 0.333 0.300 0.250 0.233 0.200 0.167 0.150 0.133 0.117 s/格
  SPEED          = { 30, 26, 23, 20, 18, 15, 14, 12, 10, 9, 8, 7 },
  -- 元素战单盘 / 双盘 / 多人共用。SPEED 仍以 60Hz 为单位。
  TACTIC         = { SPEED={84,76,69,62,56,50,45,40,36,32,28,25},
                     ENTRY=.8, LOCK=.65, AI=1.25, ASSIST_STEP=.10, DROP=.10, HARD_GAP=.12 },
  SCORE          = { 100, 300, 500, 800 },   -- 1/2/3/4 行基础分（Tetris Guideline 表，docs §2.1）
  SOFT           = 1,       -- 软降（↓ / S / 手机↓）每格加分（docs §2.2）
  HARD           = 2,       -- 硬降（空格）每格加分（docs §2.2）
  COMBO          = 50,      -- 连击加成：COMBO × (combo-1) × level（docs §2.3）
  B2B_NUM        = 3,       -- Back-to-Back：连续两次四消，基础分 ×1.5（整数化 3/2）
  B2B_DEN        = 2,
  FLASH          = { 0.10, 0.13, 0.17, 0.22 },  -- 消行闪白时长（1/2/3/4 行；恒 < 抖屏时长，docs §5.1）
  LEVEL_TIP      = 1.2,     -- 升级提示持续秒数（docs §5.3）
  COMBO_TIP      = 0.8,     -- 连击提示持续秒数（docs §5.4）
  HOLD_KEY       = 'KeyboardCraftspersonKey14Down',  -- T3 Hold 键=G（工匠槽 14；模拟器键池无字母 C，
                    -- 见 studio/play/key-bindings.js craftCodes[14]='KeyG'；双屏 P1 侧 Hold 同用 G）
  -- T3 Hold 槽状态（子表挂 NUM——main 函数 200 个 local 已满，实测加 1 个 local 即爆
  -- `too many local variables (limit is 200)`）：
  --   name = 槽内块名（nil=空槽）；bag = 入槽时块所属袋序（换出块日志沿用原袋序）
  --   can  = 本次落子是否还可换块（Guideline：每次落子仅可 Hold 一次，锁定即恢复）
  -- T7 垃圾行对照表（v2-plan §三）：2/3/4 消 → 1/2/4 行 + 1 洞；B2B 四消再 +1（clearLines 触发）。
  -- 每盘状态已搬 g.st/g.ld/g.das（T6c）；本表是全局常量。
  GARBAGE = { [2] = 1, [3] = 2, [4] = 4 },

  -- ===== T5 AI 难度档（docs/v2-ai-design.md §四；数值依据标注见该文档）=====
  -- lv: 1=轻松(demo-easy) 2=标准(demo-normal) 3=高难(demo-hard)；默认 2（casual 演出观感不变）。
  -- 调试切档键 = SwitchToWalkOrRun（具名键不在工匠 1-43 池，不会被 anyKeyStart 抢走）。
  -- 字段：ply=搜索层数；hold=是否考虑 Hold 换块；pMistake=失误注入概率（%）；
  --   topK=失误采样池大小；pieceMin/Max=单块时长带（s）；moveMin/Max=横移间隔带（s）；
  --   obsMin=观察下限（高难档 0.55 覆盖 2-ply+hold 的 ~29 帧搜索）；targetLo/Hi=单块目标时长带。
  AI_LEVEL = 3,   -- v2.5：默认 hard（演示即最强——用户第 N 次追问 AI 水平后 lead 裁决；normal 的 8% 失误曾让标题页自演像不会打）
  -- BCTS 权重【论文】Thiery & Scherrer 2009 §4（交叉熵优化原值，照抄不手调）
  BW = { LH = -12.63, ER = 6.60, RT = -9.22, CT = -19.77,
         HO = -13.08, CW = -10.49, HD = -1.61, RH = -24.04 },
  nxFull = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },   -- T5 性能修复：evalNext scratch（1-4 满行行号；11-20 各列高度）
  -- v4.0 ④：三档 = 难度分层的**唯一真源**（用户 2026-10-29：「玩家可以用的 AI 太蠢，而且还有明显的
  -- 故意制造错误来达到降智商，这个更蠢」）。三条设计原则：
  --   ① **不装傻**：pMistake / nudgePct 全档归零（旧实现 easy 25% 故意摆次优位 + 30% 软降横调，
  --      玩家一眼看出来"AI 在送"。弱档要弱在"想得少"——simple=true 走简化评估，错得自然）。
  --   ② **不跟不上**：每块用时不再写死，由 NUM.aiPace(档位, 当前等级) 按**当前重力速度**现算
  --      （等级越高速度越快 ⇒ AI 每块用时越短；旧实现是常数 1.0~2.2s/块，高速档反被自己的节奏拖死）。
  --   ③ **会用暂存**：hold 全档开启（旧实现只有 hard 有），阈值按档位给（NUM.AI_TUNE.holdMargin）。
  AI_LEVELS = {
    { name = 'easy',   tier = 1, ply = 1, hold = 1, pMistake = 0, topK = 1, nudgePct = 0,
      pieceMin = 1.20, pieceMax = 3.00, moveMin = 0.10, moveMax = 0.30,
      obsMin = 0.30, targetLo = 2.00, targetHi = 2.60, simple = true },
    { name = 'normal', tier = 2, ply = 1, hold = 1, pMistake = 0, topK = 1, nudgePct = 0,
      pieceMin = 0.80, pieceMax = 2.40, moveMin = 0.08, moveMax = 0.25,
      obsMin = 0.30, targetLo = 1.40, targetHi = 2.00 },
    { name = 'hard',   tier = 3, ply = 2, hold = 1, pMistake = 0, topK = 1, nudgePct = 0,
      -- v5.0：hard 的手速/每块预算全面收紧（实测改前每块 1.72s、其中动作执行段 1.33s）：
      --   pieceMin/Max 单块时长带、moveMin/Max 横移间隔带、obsMin 观察下限。
      pieceMin = 0.28, pieceMax = 0.95, moveMin = 0.03, moveMax = 0.08,
      obsMin = 0.20, targetLo = 0.80, targetHi = 0.95 },
  },
  -- 简化评估权重（easy 档用）：只看"别堆太高 / 能消行 / 少留洞"，没有 transition/well 那些精修项。
  -- 这不是随机化，是"想得少"——比"故意摆错"诚实，也比随机强得多。
  BW_SIMPLE = { LH = -1.00, ER = 1.00, RT = 0, CT = 0, HO = -0.35, CW = 0, HD = 0, RH = 0 },
  -- T5 评估特征补强（Dellacherie；与 El-Tetris 四权重同表共存，docs/v2-ai-design.md §三）：
  -- rowtrans/coltrans = 行/列内 空实 边界数；wellsum = 井深累加 d*(d-1)/2（浅井轻罚）。
  -- 【T5 校准定论】Dellacherie 补充特征在 El-Tetris 权重系内为负贡献（对照实验 A/B/D，
  -- docs/v2-ai-design.md §三）：A=全 0 基线 ρ0.24 > B=landing(-0.30) 0.22 ≈ D=小系数 0.22。
  -- 特征计算代码保留（rowtrans/coltrans/wellsum/landing），权重 0=等效 El-Tetris 四项。
  W_ROWTRANS = 0.0, W_COLTRANS = 0.0, W_WELLSUM = 0.0, W_LANDING = 0.0,

  -- 运行时钩子（aiTickCore 每块写一次；evalBoard 读）：
  --   AI_ATK  >0 ⇒ 对抗模式多消行加成系数（消 n 行 +AI_ATK×n²）
  --   AI_WELL >0 ⇒ 留井奖励（靠墙 1 列宽、深 ≥3 的井给 I 块四消）
  --   AI_SIMPLE  ⇒ easy 档走 BW_SIMPLE（简化评估）
  AI_ATK = 0, AI_WELL = 0, AI_SIMPLE = false,

  -- ===== T8 进阶操作（数值出处 v2-plan §三 T8；只作用于玩家输入路径——
  -- AI 的 aiDrop 即时锁定、AI 横移走自身节奏，不受下面任何参数影响）=====
  LD_DELAY   = 0.5,    -- 锁定延迟：重力触底后的缓冲秒数
  LD_RESETS  = 15,     -- 锁定延迟重置上限（移动/旋转成功各计一次，超限强制锁定）
  DAS_DELAY  = 0.25,   -- DAS：按住 ←/→ 多少秒后开始自动连移
  ARR_RATE   = 0.05,   -- ARR：DAS 触发后自动连移的间隔秒数
  -- v3.1 二-1 非速度难度（用户定版，lead 批准 A+B）：与速度轴正交，玩家/AI 同规则，不增帧内计算。
  DRYNESS_N = { 14, 10, 7 },  -- 机制A 垃圾行侵蚀：连续 N 块无消行顶起 1 行带洞垃圾（按等级段取值 Lv1-4/5-8/9+，到阈值清零重计）
  OBSTACLE  = { 0, 1, 2, 3 }, -- 机制B 开局障碍行数（Lv1-4 无/Lv5-7 一行/Lv8-10 两行/Lv11+ 三行）；每行洞数=行序号（第1行2洞/第2行2洞/第3行1洞，见 main.lua 障碍生成）
  -- v5.38（用户 2026-10-30 定版）：「玩家不操作就自动接管」这条机制**废除**——
  -- 接管权只属于纳西妲的 E 技能（所闻遍计）。两个常量保留但置空语义：TK_PLAY_S = nil ⇒ 状态机
  -- 永不自动进入 'hint'/'ai'，玩家停手只是停手。要恢复旧行为把这里改回 3/3 即可（一行）。
  TK_PLAY_S  = nil,
  TK_HINT_S  = nil,
  NADA_GREEN = nil,    -- 占位注释：纳西妲草绿主色 #7FCF6A 在 main.lua THEME 侧定义（C() 在那里）
  DAS_HOLD   = 0.35,   -- v2.8：DAS 持续上限秒数（ARR 激活后超过即强制停）——单击语义硬化：
                        -- 真机日志定谳（2026-10-28 09:12 场）：v2.7 起 Up 正常到达、单击=恰 1 格、零 ARR 残留；
                        -- 旧构建（10-27 20:18 场）Up 丢失致 12 格连走 182 次 das cap。0.6→0.35 收紧安全网：
                        -- 即使 Up 再丢，单击最多多滑 ~4 格（0.25 DAS_DELAY + 0.35 HOLD），绝不「高速连走」
  TSPIN_BONUS = 400,   -- T-spin 加成：bonus = TSPIN_BONUS × 消行数 × level（0 行无分只提示）
  -- v6.38（用户 2026-11-28 试玩反馈⑦⑧）：主动「胜利结算」的游玩时长门槛（秒）。
  -- v6.45（用户 2026-11-29）：「不要固定写 2 分钟让玩家自己算」⇒ 120 → 60 秒；文案改成直接报剩余秒数。
  -- 包含第 60 秒，下一整秒才允许主动结算。强退资格另由服务端按个人进场时间判断。
  SETTLE_MIN_T = 61,
  -- T8 运行态（挂表，200-local 约束）：
  --   LD  = { t = -1|秒, resets = 0 }   锁定延迟计时（t<0 未激活；重力触底启动，玩家移动/旋转重置）
  --   DAS = { dir = -1|0|1, t = 0, arr = 0 }   方向键按住状态（dir=0 松开）
  --   lastRot = true|false    最后一次成功动作是否为旋转（T-spin 判定前置；移动置 false）
  -- T8 键位表（表化 listen 区，T6 双屏输入路由留口：条目加 player 字段即可分区路由）：
  --   key = Down 枚举名；up = 对应 Up 枚举名（DAS 需要松开事件）；action 见 dispatchPlayer
  KEYMAP = {
    { key = 'KeyboardCraftspersonKey38Down',  up = 'KeyboardCraftspersonKey38Up',   action = 'left'  },
    { key = 'KeyboardCraftspersonKey39Down',  up = 'KeyboardCraftspersonKey39Up',   action = 'right' },
    { key = 'KeyboardCraftspersonKey36Down',  action = 'rot'  },
    { key = 'KeyboardCraftspersonKey37Down',  action = 'soft' },
    { key = 'KeyboardMoveLeftKeyDown',        up = 'KeyboardMoveLeftKeyUp',         action = 'left'  },
    { key = 'KeyboardMoveRightKeyDown',       up = 'KeyboardMoveRightKeyUp',        action = 'right' },
    { key = 'KeyboardMoveForwardKeyDown',     action = 'rot'  },
    { key = 'KeyboardMoveBackwardKeyDown',    action = 'soft' },
    { key = 'KeyboardJumpKeyDown',            action = 'hard' },
    { key = 'KeyboardCraftspersonKey14Down',  action = 'hold' },   -- G（与 HOLD_KEY 同键）
  },
}

-- v4.0 ④：**速度自适应的每块用时**（纯函数，tests-lua/ai_pace_test.lua 直接单测）
-- 为什么放在表外：写在 `NUM = { ... }` 构造器里时，函数体内的 `NUM` 还不是 local（构造未完成）
-- ⇒ 解析成全局 → 调用时报 `attempt to index a nil value (global 'NUM')`（2026-10-29 实测）。
-- 自然坠落时长 natural = 每行秒数 × ROWS；目标用时 = natural × 档位系数，夹到 [paceMin, paceMax]。
-- 实测曲线（hard）：Lv1 1.20s → Lv5 1.00s → Lv9 0.78s → Lv12 0.61s（等级越高越紧凑）。
NUM.aiPace = function(tier, level)
  local T = NUM.AI_TUNE or {}
  local t = tier or 2
  local spd = NUM.SPEED[level] or NUM.SPEED[NUM.LEVEL_CAP] or 30
  local perRow = spd / 60          -- 每下落一行所需秒数（SPEED 单位=帧@60fps）
  local natural = perRow * 20      -- ROWS=20（模块 local，这里写常量并保留注释）
  local k = (T.paceK and T.paceK[t]) or 0.40
  local lo = (T.paceMin and T.paceMin[t]) or 0.40
  local hi = (T.paceMax and T.paceMax[t]) or 2.00
  local target = natural * k
  if target < lo then target = lo end
  if target > hi then target = hi end
  return target, natural, perRow
end

local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
-- v3.0 浅底：空格=近白纸面（棋盘缝隙由「背板色」露出来当网格线），预览槽底=浅雾蓝，垃圾行=石板灰
local COL_EMPTY  = C(255, 252, 253, 255)
local COL_CYAN   = C(255, 58, 210, 226)
local COL_YELLOW = C(255, 250, 200, 86)
local COL_PURPLE = C(255, 143, 111, 210)
local COL_GREEN  = C(255, 78, 205, 126)
local COL_RED    = C(255, 225, 112, 125)
local COL_BLUE   = C(255, 75, 127, 191)
local COL_ORANGE = C(255, 22, 195, 153)
local COL_BG     = C(255, 232, 241, 250)
local COL_GRAY   = C(255, 130, 153, 160)  -- T7 垃圾行方块色（灰青石，浅底上仍可辨）

-- 七种方块：n = 包围盒边长，cells = 盒内 1-based {row, col}
local SHAPES = {
  I = { n = 4, color = COL_CYAN,   cells = {{2,1},{2,2},{2,3},{2,4}} },
  O = { n = 2, color = COL_YELLOW, cells = {{1,1},{1,2},{2,1},{2,2}} },
  T = { n = 3, color = COL_PURPLE, cells = {{1,2},{2,1},{2,2},{2,3}} },
  S = { n = 3, color = COL_GREEN,  cells = {{1,2},{1,3},{2,1},{2,2}} },
  Z = { n = 3, color = COL_RED,    cells = {{1,1},{1,2},{2,2},{2,3}} },
  J = { n = 3, color = COL_BLUE,   cells = {{1,1},{2,1},{2,2},{2,3}} },
  L = { n = 3, color = COL_ORANGE, cells = {{1,3},{2,1},{2,2},{2,3}} },
}
local BAG = { 'I', 'O', 'T', 'S', 'Z', 'J', 'L' }

-- ===== 美术风格 v3.0（2026-10-28 全面改版）=====
-- 用户关键词：可爱 / 清新 / 原神 / 卡通 / 甘雨 / 刻晴 / 小草神 / 少女。
-- 上一版「深空霓虹」（深蓝黑底 + 霓虹色标）被连否两次（太丑 / 太冷）⇒ 整体换成**清透浅色**：
--   · 明部为主：近白天空底 + 奶油面板 + 描金细边（原神 UI 的奶油/描金语汇，比纯白更有体温）；
--   · 圆润语汇：胶囊（矩形+两圆）、圆点、圆环、星芒、花瓣——全部由六类内置图元拼，零新图片资产；
--   · 四模式各挂一位角色的意象色（D = 融合定稿）：休闲=纳西妲(草绿) · AI 对抗=刻晴(雷紫) ·
--     双人对战=少女(樱粉) · 双人合作=甘雨(冰蓝)。A/B/C = 同一套语汇的三种整体取向（出图对照）。
-- 切换变体只改下面一行（A 冰蓝雪山 / B 草木晨光 / C 紫雷柔光 / D 融合定稿）。
local STYLE_VARIANT = 'D'

-- A(alpha, color)：给一个已定义色加透明度（配色表里大量「同色不同透明度」的写法）
local function A(a, c) return C(a, (c // 65536) % 256, (c // 256) % 256, c % 256) end
-- 图元助手：spec = { s=图元, x, y, w, h, c, rot }（main.lua 的皮肤函数按同一字段名消费）
local function R(x, y, w, h, c, rot) return { s = 'rect', x = x, y = y, w = w, h = h, c = c, rot = rot } end
local function Dot(x, y, d, c) return { s = 'circle', x = x, y = y, w = d, h = d, c = c } end
local function Ring(x, y, d, c) return { s = 'ring', x = x, y = y, w = d, h = d, c = c } end
local function Star(x, y, d, c, rot) return { s = 'fourstar', x = x, y = y, w = d, h = d, c = c, rot = rot } end
local function Tri(x, y, w, h, c, rot) return { s = 'triangle', x = x, y = y, w = w, h = h, c = c, rot = rot } end
-- 预混：把半透明色盖在底面上算成不透明色（多件重叠拼图形时必须用，否则叠色出接缝）
local function blend(base, c, k)
  local br, bgc, bb = (base // 65536) % 256, (base // 256) % 256, base % 256
  local r, g, b = (c // 65536) % 256, (c // 256) % 256, c % 256
  return C(255, math.floor(br + (r - br) * k + 0.5), math.floor(bgc + (g - bgc) * k + 0.5),
    math.floor(bb + (b - bb) * k + 0.5))
end
-- 一朵云 = 一条扁矩形 + 两个错位圆（3 图元；云是「清新」最省预算的语汇）
local function cloud(cx, cy, w, c)
  local h = math.max(14, math.floor(w * 0.24))
  -- 矩形比两圆窄（0.62w）：两端被圆盖住 ⇒ 轮廓是云，不是「一根横条 + 两个圆」
  return { R(cx, cy - h * 0.55, w * 0.62, h, c), Dot(cx - w * 0.26, cy + h * 0.18, h * 1.6, c),
           Dot(cx + w * 0.16, cy + h * 0.36, h * 2.1, c) }
end
local function put(dst, list)
  for i = 1, #list do dst[#dst + 1] = list[i] end
  return dst
end
local CW = C(255, 255, 255, 255)

-- ── 进局背景：公共天空骨架（四角云 + 棋盘后的元素环 + 上下云带）+ 每模式母题 ──────────────
-- 13~14 条图元/模式；云与光斑用**不透明预混色**（多件重叠拼形状，半透明会叠出接缝）。
local function skyBase(t, base, accent)
  local cl = blend(base, CW, 0.74)
  -- v6.28（用户真机图二「白色的方块是多余设计」）：**整朵左上云删掉**。
  -- 它的矩形块是 320*0.62 × 76 = 198×76 的**74% 白实心色**，压在左上导航区（角色胶囊右侧），
  -- 真机上就是那块多余的白方块；只删矩形改留两团圆云实测**更糟**（覆盖 41.6% → 94.5%，
  -- 因为两圆直径 122/160 比矩形还大）⇒ 三件一并删，右下的对称云保留。
  put(t, cloud(488, -296, 320, cl))            -- 右下云
  t[#t + 1] = Ring(0, 0, 520, A(42, accent))   -- 棋盘后的元素环（只露四边）
  t[#t + 1] = Ring(0, 0, 700, A(18, accent))
  t[#t + 1] = R(0, 344, 1760, 44, A(120, CW))  -- 上下云带
  t[#t + 1] = R(0, -344, 1760, 44, A(120, CW))
  return t
end
-- D（定稿）：清透天空 + 每模式角色母题（叶 / 雷 / 樱瓣 / 雪山），母题只放四角，不压字
local function bgD(base, accent, deep, kind)
  local t = skyBase({}, base, accent)
  if kind == 'leaf' then                       -- 纳西妲：林间光点（三角在浅底上像箭头，改用星芒）
    -- 同上：装饰避开左侧 HUD 列（x≈-780..-500, y≈+260..+30）
    t[#t + 1] = Star(-620, -420, 46, A(180, accent))
    t[#t + 1] = Star(-560, -470, 28, A(140, accent))
    t[#t + 1] = Dot(-580, -200, 18, A(200, deep))
    t[#t + 1] = Star(566, 206, 26, A(180, deep))
  elseif kind == 'bolt' then                   -- 刻晴：雷纹 + 星芒
    -- ⚠ 装饰图元是实例层，**永远盖在服务端 textbox（得分/消行 HUD）之上** ⇒ 原来放 (-556,196)
    -- 的两道斜条会横穿「得分 0」（2026-10-29 出图实测）。挪到左下/右下的空带。
    t[#t + 1] = R(-600, -430, 96, 8, A(150, deep), 38)
    t[#t + 1] = R(-560, -470, 96, 8, A(120, deep), -34)
    t[#t + 1] = Star(566, 202, 34, A(200, accent))
    t[#t + 1] = Star(600, 150, 20, A(160, accent))
  elseif kind == 'petal' then                  -- 少女：樱瓣
    t[#t + 1] = R(-600, -430, 30, 15, A(170, accent), 28)
    t[#t + 1] = R(-548, -470, 24, 12, A(140, accent), -36)
    t[#t + 1] = Star(566, 202, 28, A(190, deep))
    t[#t + 1] = Dot(600, 150, 14, A(180, accent))
  else                                         -- 甘雨：雪山 + 冰晶
    t[#t + 1] = Tri(-620, -430, 92, 84, A(190, CW), 0)
    t[#t + 1] = Tri(-560, -450, 62, 56, A(170, accent), 0)
    t[#t + 1] = Star(566, 202, 34, A(200, accent))
    t[#t + 1] = Star(600, 150, 20, A(160, accent))
  end
  return t
end
-- A（冰蓝雪山）：远山 + 雪花，四模式同族换深浅
local function bgA(base, accent)
  local t = skyBase({}, base, accent)
  t[#t + 1] = Tri(-560, 186, 240, 160, A(215, C(255, 236, 248, 255)), 0)   -- 远山
  t[#t + 1] = Tri(-560, 150, 150, 104, A(230, C(255, 205, 232, 248)), 0)   -- 近山
  t[#t + 1] = Star(560, 200, 42, A(210, CW))                                -- 雪花
  t[#t + 1] = Star(600, 148, 24, A(170, CW))
  return t
end
-- B（草木晨光）：晨光圆 + 叶簇 + 草浪
local function bgB(base, accent)
  local t = skyBase({}, base, accent)
  t[#t + 1] = Dot(-556, 206, 132, blend(base, C(255, 246, 208, 96), 0.92))  -- 晨光
  t[#t + 1] = Tri(-560, 148, 58, 58, A(190, accent), 40)
  t[#t + 1] = Tri(-500, 200, 38, 38, A(150, accent), -30)
  t[#t + 1] = R(560, 200, 220, 10, A(150, accent), 14)                     -- 草浪
  t[#t + 1] = R(560, 150, 200, 10, A(120, accent), -12)
  return t
end
-- C（紫雷柔光）：星芒 + 雷纹
local function bgC(base, accent, gold)
  local t = skyBase({}, base, accent)
  t[#t + 1] = Star(-556, 200, 44, A(220, gold))
  t[#t + 1] = Star(-500, 152, 26, A(180, gold))
  t[#t + 1] = R(556, 196, 100, 8, A(190, accent), 36)
  t[#t + 1] = R(514, 148, 100, 8, A(150, accent), -34)
  return t
end

-- 标题页装饰：deco 列表里允许嵌入云（3 图元列表），这里展平成一条 spec 流
local function mkDeco(items)
  local out = {}
  for i = 1, #items do
    local it = items[i]
    if it.s then out[#out + 1] = it else put(out, it) end
  end
  return out
end
-- ── 变体 A：冰蓝雪山 · 甘雨（清爽白蓝；snowflake / ice crystal 母题）────────────────────
local A_ICE = C(255, 108, 186, 218)          -- #6CBADA 冰蓝
local A_DEEP = C(255, 47, 110, 143)          -- #2F6E8F 深海蓝（文字/描边）
local STYLE_A = {
  name = '冰蓝雪山',
  chrome = {
    wall = C(255, 246, 251, 255), wallAlt = C(255, 232, 243, 252),
    sky = C(255, 240, 248, 255), cloud = C(150, 255, 255, 255),
    petal = C(150, 200, 233, 248), mote = C(140, 255, 255, 255),
    panel = C(255, 252, 254, 255), card = C(255, 255, 255, 255), cardEdge = C(255, 205, 231, 242),
    textMain = C(255, 46, 78, 99), textSub = C(255, 65, 85, 97), textDim = C(255, 82, 97, 107),
    gold = C(255, 168, 216, 238), goldDeep = C(255, 47, 110, 143),
    bezel = C(255, 191, 224, 238), tick = C(200, 120, 176, 204),
    btnBg = C(226, 232, 246, 253), scrim = C(236, 246, 253, 255), helpBg = C(255, 246, 251, 255),
    shadow = C(30, 40, 96, 128), hint = C(255, 72, 96, 128),
  },
  modes = {
    { key = '1', name = '休 闲', desc = 'AI 代打陪练 · 随时接管', color = A_ICE, colorDeep = A_DEEP },
    { key = '2', name = 'AI 对抗', desc = '与 hard 档 AI 决战', color = C(255, 126, 160, 226), colorDeep = C(255, 66, 92, 152) },
    { key = '3', name = '双人对战', desc = '同屏 PK · 互送垃圾行', color = C(255, 155, 150, 220), colorDeep = C(255, 92, 82, 154) },
    { key = '4', name = '双人合作', desc = '行动手/旋转手分工 · 共盘抗 AI', color = C(255, 92, 190, 214), colorDeep = C(255, 38, 122, 148) },
  },
  modeTheme = {
    casual = { bg = C(255, 234, 246, 255), plate = C(255, 216, 238, 250), frame = C(255, 96, 170, 202), accent = A_ICE },
    ['ai-battle'] = { bg = C(255, 236, 244, 255), plate = C(255, 219, 233, 250), frame = C(255, 108, 142, 206), accent = C(255, 126, 160, 226) },
    pvp = { bg = C(255, 241, 242, 255), plate = C(255, 226, 226, 250), frame = C(255, 132, 118, 198), accent = C(255, 155, 150, 220) },
    coop = { bg = C(255, 232, 249, 255), plate = C(255, 210, 241, 252), frame = C(255, 62, 146, 176), accent = C(255, 92, 190, 214) },
  },
  deco = mkDeco({
    put({}, cloud(-470, 232, 360, C(160, 255, 255, 255))),
    put({}, cloud(470, 232, 360, C(160, 255, 255, 255))),
    Tri(-470, -250, 300, 190, C(150, 236, 248, 255), 0),
    Tri(470, -250, 320, 200, C(150, 226, 242, 252), 0),
    Star(-430, 158, 56, C(170, 255, 255, 255)),
    Star(430, 158, 42, C(160, 255, 255, 255)),
    Star(-500, 60, 32, C(150, 255, 255, 255)),
    Star(500, 60, 26, C(140, 255, 255, 255)),
  }),
}

-- ── 变体 B：草木晨光 · 纳西妲（嫩绿 + 奶白；叶片 / 光点 / 晨光）──────────────────────────
local B_GREEN = C(255, 124, 190, 90)          -- #7CBE5A 嫩绿
local B_DEEP = C(255, 62, 122, 52)            -- #3E7A34 深草绿
local STYLE_B = {
  name = '草木晨光',
  chrome = {
    wall = C(255, 249, 252, 244), wallAlt = C(255, 240, 248, 230),
    sky = C(255, 246, 251, 240), cloud = C(150, 255, 255, 255),
    petal = C(150, 214, 236, 168), mote = C(150, 255, 246, 208),
    panel = C(255, 255, 253, 246), card = C(255, 255, 255, 255), cardEdge = C(255, 226, 229, 196),
    textMain = C(255, 58, 74, 62), textSub = C(255, 70, 82, 69), textDim = C(255, 85, 94, 82),
    gold = C(255, 246, 226, 150), goldDeep = C(255, 176, 130, 46),
    bezel = C(255, 214, 226, 190), tick = C(200, 150, 190, 132),
    btnBg = C(226, 240, 250, 235), scrim = C(238, 249, 253, 242), helpBg = C(255, 250, 253, 245),
    shadow = C(30, 62, 98, 66), hint = C(255, 82, 108, 88),
  },
  modes = {
    { key = '1', name = '休 闲', desc = 'AI 代打陪练 · 随时接管', color = B_GREEN, colorDeep = B_DEEP },
    { key = '2', name = 'AI 对抗', desc = '与 hard 档 AI 决战', color = C(255, 168, 198, 72), colorDeep = C(255, 106, 138, 40) },
    { key = '3', name = '双人对战', desc = '同屏 PK · 互送垃圾行', color = C(255, 196, 176, 96), colorDeep = C(255, 138, 110, 48) },
    { key = '4', name = '双人合作', desc = '行动手/旋转手分工 · 共盘抗 AI', color = C(255, 96, 186, 146), colorDeep = C(255, 40, 120, 92) },
  },
  modeTheme = {
    casual = { bg = C(255, 246, 252, 236), plate = C(255, 228, 243, 214), frame = C(255, 110, 174, 78), accent = B_GREEN },
    ['ai-battle'] = { bg = C(255, 250, 253, 234), plate = C(255, 238, 245, 210), frame = C(255, 130, 164, 56), accent = C(255, 168, 198, 72) },
    pvp = { bg = C(255, 253, 250, 234), plate = C(255, 244, 236, 212), frame = C(255, 170, 146, 62), accent = C(255, 196, 176, 96) },
    coop = { bg = C(255, 240, 252, 246), plate = C(255, 218, 240, 224), frame = C(255, 56, 148, 118), accent = C(255, 96, 186, 146) },
  },
  deco = mkDeco({
    Dot(-450, 236, 160, C(120, 255, 246, 200)),        -- 晨光（左上角）
    put({}, cloud(470, 250, 360, C(170, 255, 255, 255))),
    Star(-470, 0, 46, A(170, B_GREEN)),                -- 两列卡片之间的空带
    Star(470, 0, 38, A(150, B_GREEN)),
    Tri(-560, -206, 56, 56, A(150, B_GREEN), 40),      -- 叶（左下角，避开胶囊与底栏）
    Tri(-500, -262, 38, 38, A(110, B_GREEN), -30),
    Dot(540, -206, 16, A(170, B_GREEN)),
    R(-600, -300, 300, 10, A(80, B_GREEN), -6),        -- 草浪（贴画布左下角）
    R(600, -300, 300, 10, A(80, B_GREEN), 6),
  }),
}

-- ── 变体 C：紫雷柔光 · 刻晴（soft 紫 + 白金；星芒 / 雷纹 / 环）───────────────────────────
local C_PURPLE = C(255, 154, 132, 230)        -- #9A84E6 柔紫
local C_DEEP = C(255, 92, 74, 168)            -- #5C4AA8 深紫
local C_GOLD = C(255, 226, 198, 122)          -- #E2C67A 浅金
local STYLE_C = {
  name = '紫雷柔光',
  chrome = {
    wall = C(255, 248, 246, 255), wallAlt = C(255, 240, 236, 255),
    sky = C(255, 244, 241, 255), cloud = C(140, 255, 255, 255),
    petal = C(160, 214, 196, 246), mote = C(150, 246, 226, 168),
    panel = C(255, 253, 251, 255), card = C(255, 255, 255, 255), cardEdge = C(255, 226, 214, 244),
    textMain = C(255, 62, 54, 104), textSub = C(255, 76, 70, 100), textDim = C(255, 90, 85, 107),
    gold = C(255, 226, 198, 122), goldDeep = C(255, 176, 138, 60),
    bezel = C(255, 222, 210, 240), tick = C(200, 160, 146, 208),
    btnBg = C(230, 238, 233, 252), scrim = C(240, 243, 247, 255), helpBg = C(255, 249, 247, 255),
    shadow = C(30, 60, 50, 120), hint = C(255, 86, 80, 128),
  },
  modes = {
    { key = '1', name = '休 闲', desc = 'AI 代打陪练 · 随时接管', color = C(255, 140, 190, 214), colorDeep = C(255, 52, 118, 146) },
    { key = '2', name = 'AI 对抗', desc = '与 hard 档 AI 决战', color = C(255, 176, 146, 240), colorDeep = C(255, 104, 74, 178) },
    { key = '3', name = '双人对战', desc = '同屏 PK · 互送垃圾行', color = C(255, 200, 160, 236), colorDeep = C(255, 138, 92, 176) },
    { key = '4', name = '双人合作', desc = '行动手/旋转手分工 · 共盘抗 AI', color = C(255, 150, 168, 236), colorDeep = C(255, 78, 96, 176) },
  },
  modeTheme = {
    casual = { bg = C(255, 244, 250, 253), plate = C(255, 226, 240, 248), frame = C(255, 108, 170, 198), accent = C(255, 140, 190, 214) },
    ['ai-battle'] = { bg = C(255, 246, 242, 255), plate = C(255, 232, 222, 250), frame = C(255, 132, 100, 200), accent = C(255, 176, 146, 240) },
    pvp = { bg = C(255, 250, 245, 255), plate = C(255, 240, 228, 250), frame = C(255, 162, 118, 198), accent = C(255, 200, 160, 236) },
    coop = { bg = C(255, 243, 244, 255), plate = C(255, 228, 226, 250), frame = C(255, 110, 120, 200), accent = C(255, 150, 168, 236) },
  },
  deco = mkDeco({
    put({}, cloud(-470, 234, 340, C(140, 255, 255, 255))),
    put({}, cloud(470, 234, 340, C(140, 255, 255, 255))),
    Star(-430, 150, 60, A(175, C_GOLD)),
    Star(430, 150, 44, A(160, C_GOLD)),
    Star(-470, 0, 44, A(175, C_GOLD)),                 -- 两列卡片之间的空带（原来压到卡片上）
    Star(470, 0, 36, A(150, C_GOLD)),
    R(-556, -232, 96, 8, A(150, C_PURPLE), 34),       -- 雷纹挪到左下角
    R(-516, -278, 96, 8, A(120, C_PURPLE), -32),
    R(556, -232, 96, 8, A(150, C_PURPLE), 34),
  }),
}

-- ── 变体 D（定稿）：融合 · 四角色四模式（全局清透天空 + 每模式角色意象色）──────────────────
local D_LEAF = C(255, 92, 171, 122)           -- 萌芽绿
local D_BOLT = C(255, 136, 116, 203)          -- 藤紫
local D_PETAL = C(255, 216, 127, 164)         -- 樱粉
local D_ICE = C(255, 78, 169, 190)            -- 露蓝
-- 两颗看向棋盘的种子精灵：两片叶、种壳、眼睛和一颗星。只占卡片之间的留白。
local function seedling(dir, shell, sparkle)
  local x, eye = 414 * dir, C(255, 41, 86, 71)
  return {
    {s='circle', x=x-11*dir, y=20, w=34, h=16, c=D_LEAF, rot=32*dir},
    {s='circle', x=x+11*dir, y=25, w=30, h=15, c=C(255, 132, 201, 111), rot=-44*dir},
    Dot(x, -8, 54, shell),
    {s='circle',x=x-13*dir,y=-6,w=5,h=10,c=eye},
    {s='circle',x=x+3*dir,y=-6,w=5,h=10,c=eye},
    Star(x-47*dir, 10, 18, sparkle),
  }
end
local STYLE_D = {
  name = '萌芽秘境',
  chrome = {
    -- 每株六个图元共用一条起伏曲线。末端星光反向漂，眼睛朝悬停卡片看。
    budPose = function(i, t, hover)
      local side = i <= 6 and 0 or 1
      local part = (i-1)%6 + 1
      local wave = math.sin(t*2.8 + side*2.2)
      local dy = math.floor(4*wave + 0.5)
      if part == 6 then return 0, -dy end
      if part <= 2 then dy = dy + math.floor(1.8*math.sin(t*2.8 + side*2.2 - 1) + 0.5) end
      if (part == 4 or part == 5) and hover then
        return hover <= 2 and -3 or 3, dy + (hover%2 == 1 and 4 or -4)
      end
      return 0, dy
    end,
    wall = C(255, 245, 250, 242), wallAlt = C(255, 229, 243, 228),
    sky = C(255, 236, 247, 237), cloud = C(165, 255, 255, 245),
    petal = C(160, 224, 184, 158), mote = C(150, 250, 221, 143),
    panel = C(255, 255, 254, 248), card = C(255, 255, 255, 255), cardEdge = C(255, 203, 222, 202),
    textMain = C(255, 39, 62, 57), textSub = C(255, 61, 83, 76), textDim = C(255, 79, 101, 93),
    gold = C(255, 213, 174, 110), goldDeep = C(255, 153, 105, 45),
    bezel = C(255, 218, 224, 193), tick = C(210, 165, 187, 146),
    btnBg = C(235, 231, 243, 233), scrim = C(244, 250, 242, 255), helpBg = C(255, 249, 252, 244),
    shadow = C(26, 47, 78, 63), hint = C(255, 65, 93, 81),
  },
  modes = {
    { key = '1', name = '休 闲', desc = 'AI 代打陪练 · 随时接管', color = D_LEAF, colorDeep = C(255, 43, 121, 86) },
    { key = '2', name = 'AI 对抗', desc = '与 hard 档 AI 决战', color = D_BOLT, colorDeep = C(255, 83, 67, 151) },
    { key = '3', name = '双人对战', desc = '同屏 PK · 互送垃圾行', color = D_PETAL, colorDeep = C(255, 157, 72, 107) },
    { key = '4', name = '双人合作', desc = '行动手/旋转手分工 · 共盘抗 AI', color = D_ICE, colorDeep = C(255, 38, 117, 136) },
  },
  modeTheme = {
    casual = { bg = C(255, 238, 248, 234), plate = C(255, 218, 238, 209), frame = C(255, 73, 151, 104), accent = D_LEAF },
    ['ai-battle'] = { bg = C(255, 242, 240, 252), plate = C(255, 226, 223, 247), frame = C(255, 108, 93, 170), accent = D_BOLT },
    pvp = { bg = C(255, 253, 239, 243), plate = C(255, 248, 224, 232), frame = C(255, 193, 104, 137), accent = D_PETAL },
    coop = { bg = C(255, 234, 247, 250), plate = C(255, 213, 236, 242), frame = C(255, 51, 137, 155), accent = D_ICE },
  },
  deco = mkDeco({
    seedling(-1, C(255, 197, 232, 152), D_PETAL),
    seedling(1, C(255, 255, 220, 150), D_ICE),
  }),
}
-- 注意 deco 里 `put({}, cloud(...))` 返回 3 条云图元（列表展开在 deco 里是多条 spec）。

STYLE_A.bg = {
  casual = bgA(STYLE_A.modeTheme.casual.bg, A_ICE),
  ['ai-battle'] = bgA(STYLE_A.modeTheme['ai-battle'].bg, C(255, 126, 160, 226)),
  pvp = bgA(STYLE_A.modeTheme.pvp.bg, C(255, 155, 150, 220)),
  coop = bgA(STYLE_A.modeTheme.coop.bg, C(255, 92, 190, 214)),
}
STYLE_B.bg = {
  casual = bgB(STYLE_B.modeTheme.casual.bg, B_GREEN),
  ['ai-battle'] = bgB(STYLE_B.modeTheme['ai-battle'].bg, C(255, 168, 198, 72)),
  pvp = bgB(STYLE_B.modeTheme.pvp.bg, C(255, 196, 176, 96)),
  coop = bgB(STYLE_B.modeTheme.coop.bg, C(255, 96, 186, 146)),
}
STYLE_C.bg = {
  casual = bgC(STYLE_C.modeTheme.casual.bg, C(255, 140, 190, 214), C_GOLD),
  ['ai-battle'] = bgC(STYLE_C.modeTheme['ai-battle'].bg, C(255, 176, 146, 240), C_GOLD),
  pvp = bgC(STYLE_C.modeTheme.pvp.bg, C(255, 200, 160, 236), C_GOLD),
  coop = bgC(STYLE_C.modeTheme.coop.bg, C(255, 150, 168, 236), C_GOLD),
}
STYLE_D.bg = {
  casual = bgD(STYLE_D.modeTheme.casual.bg, D_LEAF, C(255, 43, 121, 86), 'leaf'),
  ['ai-battle'] = bgD(STYLE_D.modeTheme['ai-battle'].bg, D_BOLT, C(255, 83, 67, 151), 'bolt'),
  pvp = bgD(STYLE_D.modeTheme.pvp.bg, D_PETAL, C(255, 157, 72, 107), 'petal'),
  coop = bgD(STYLE_D.modeTheme.coop.bg, D_ICE, C(255, 38, 117, 136), 'snow'),
}

local STYLES = { A = STYLE_A, B = STYLE_B, C = STYLE_C, D = STYLE_D }
local STYLE = STYLES[STYLE_VARIANT] or STYLE_D
local THEME = STYLE.chrome
THEME.deco = STYLE.deco or {}
local MODE_INFO = STYLE.modes
local MODE_TITLE = { casual = '休 闲', ['ai-battle'] = 'AI 对抗', pvp = '双人对战', coop = '双人合作' }
local MODE_THEME = STYLE.modeTheme


-- ===== v3.3 帮助页数据（重做；三版式共用同一份文案）=================================
-- 为什么不再用 HELP_COLS 那种「三栏等宽文字墙」：玩家在浅底上读 43 行同字号灰字没有落点，
-- 模式信息横跨两栏（键位在左栏、规则在右栏），且开发用 T 调试键混进了玩家帮助页。
-- 本表按**玩家的问题顺序**组织：我先按什么键 → 我得多少分 → 我玩的那一局有什么不同。
-- 版式只切 variant（A 委托板 / B 旅行手记 / C 四张委托卡），文案与配色同源，避免三套文案漂移。
-- 文案三处硬修（旧 HELP_COLS 的病）：
--   ① 「停手 5s / 提示 2s」→ v3.1 一-2 定版的 3s/3s（旧页面的数字已经错了）
--   ② 补 v3.1 二-1 两条难度机制（垃圾侵蚀 14/10/7 块；Lv5 起开局障碍）——玩家感知最强却没写
--   ③ 删掉开发用「T 调试填底两行」
local HELP = {
  variant = 'A',                        -- A 委托板（落地）/ B 旅行手记 / C 四张委托卡
  eyebrow = '冒险家协会 · 委托板',
  title = '旅行者手册',
  sub = '四种玩法 · 全部规则 · 一页读完',
  hint = 'H / E 合上手册 · 首页「角色」看技能',
  paimon = '派蒙：左下是通用按键，Z 是纳西妲的技能',
  keysTitle = '操作 · 须知',
  keys = {
    -- v6.38（用户 2026-11-28 试玩反馈⑤「两套键位没有结合实际的键盘按键来分配」）：
    -- 双人同屏（对战 / 合作）时 P2 用键盘右半边——方向键 + 右Shift 直接落下 + 右Ctrl 存取方块 + / 技能，
    -- 不再用左半边的 X / F（那是 P1 的手所在的位置）。括号里只在双人模式生效。
    { caps = { '←', '→' }, label = '左移 / 右移' },
    { caps = { '↑' }, label = '旋转' },
    { caps = { '↓' }, label = '加速下落' },
    { caps = { '空格' }, label = '直接落下' },
    { caps = { 'G' }, label = '存取方块' },
    { caps = { 'R', 'V' }, label = '重开 / 回标题' },
    { caps = { 'H' }, label = '说明 · 局内暂停' },
    -- v5.1（用户 2026-10-29：「帮助页没有告诉玩家怎么用技能」）：技能键进通用键表
    -- v6.37（用户 2026-11-27）：本版只有纳西妲可上场 ⇒ 只留 Z；U / 换台前不再出现在任何提示里。
    { caps = { 'Z' }, label = '技能' },
  },
  scoreTitle = '怎么算分',
  score = {
    { '消 1 行 = 100 分', '消 2 行 = 300 分', '消 3 行 = 500 分', '消 4 行 = 800 分' },
    { '× 等级：每 10 行 +1，上限 12', '连击 +50×链×等级',
      '垃圾行 2/3/4 消 → 1/2/4 行', '触底 0.5 秒内还能救' },
  },
  foot1 = '技能：Z 请纳西妲代打 10~20 秒（等级越高越久），冷却 18 秒（更多角色敬请期待，见首页「角色」）',
  foot2 = '难度侵蚀：连续 14/10/7 块不消行 → 顶起一行垃圾　·　Lv5 起开局预置 1~3 行带洞障碍',
  -- 四模式委托卡：color/deep 复用 STYLE.modes 的同源色，tint 是本页新增的浅底（白卡上的色块底）
  modes = {
    { key = '1', name = '休闲', color = D_LEAF, deep = C(255, 63, 139, 60), tint = C(255, 236, 247, 227),
      lines = { 'AI 先替你打，随时接手', '纳西妲技能可请她代打', '停手不会自动接管' }, win = '分数照记' },
    { key = '2', name = 'AI 对抗', color = D_BOLT, deep = C(255, 95, 76, 168), tint = C(255, 238, 233, 251),
      lines = { '双屏 · 镜像出块', 'hard 档 AI 对战', '消 2/3/4 送它垃圾行' }, win = '任一方顶满 = 分胜负' },
    { key = '3', name = '双人对战', color = D_PETAL, deep = C(255, 192, 78, 124), tint = C(255, 255, 236, 245),
      lines = { 'P1：WASD 或方向键', '空格 直接落下 · Z 技能', '互送垃圾行 · 同屏 PK' }, win = '先顶满的一方失败' },
    { key = '4', name = '双人合作', color = D_ICE, deep = C(255, 47, 126, 158), tint = C(255, 231, 246, 252),
      lines = { '行动手：移动与下落', '旋转手：旋转与存取方块', '共守左盘 · 抗右盘 AI' }, win = '左盘顶满 = 失败' },
  },
}
-- 结算三选项：主次层级（① 再来一局最容易点的路 ② 回主页 ③ 明细是信息不是行动）+ 三态。
-- variant 只切版式：P = 主按钮大 + 两个小（落地）/ E = 等宽三胶囊（对比稿）。
local SETTLE_OPT = {
  variant = 'P',
  items = {
    { key = 'R', label = '再来一局', rank = 1 },
    { key = 'V', label = '回主页', rank = 2 },
    { key = 'Q', label = '结算明细', rank = 3 },
  },
}

-- ===== v3.0 四模式主题背景（用户 2026-10-28：「四种模式要设计四种主题的背景」）=====
-- 构图全部由本文件顶部的构图生成器产出（bgD / bgA / bgB / bgC），每模式一套**图形构图**而不是换色：
--   休闲 casual「叶簇光点」 · AI 对抗「雷纹星芒」 · 双人对战「樱瓣小星」 · 双人合作「雪山冰晶」
-- 字段：s=图元 x,y=中心 w,h=尺寸 c=ARGB rot=Z 旋转角度（度）；由 main.lua 的 bg 池换肤（不新建实例，
-- 因为背景必须在棋盘**之下**，运行中新建的实例会盖住棋盘）。
local MODE_BG = STYLE.bg
-- 背景池容量 = **最大条目数 + 1**（第 1 件是整屏底色；本版各模式 ≤15 条 ⇒ 池 18 有余量）
local MODE_BG_POOL = 18
-- 背景池容量 = **最大条目数 + 1**（第 1 件是整屏底色；2026-10-28 实测 ai-battle 17 条 ⇒ 池 18）。
-- 池在 OnStart 一次性建好（必须早于棋盘 ⇒ 压在棋盘之下），换模式只换肤不新建实例。
local MODE_BG_POOL = 18
M.MODE_BG, M.MODE_BG_POOL = MODE_BG, MODE_BG_POOL

-- ===== v3.2 原神世界观文案表（40 条；玩家身份 = 周游提瓦特的旅行者）====================
-- 设计文档 = docs/genshin-copy-design.md（联网查证 + 40 条全表 + 分批计划 + 出处 URL）。
-- 本表**只放数据**，触发点/时机由 main.lua 决定。字段：
--   id 编号 · text 文案 · color 主色（ARGB）· kind 类型（旁白/场景/提示/成就/彩蛋）
--   anim 动画 · cond 触发条件（人读）· live 是否已接线
--   （true=本轮已接；false=留表待接，接线 = 改 live + 在 main.lua 挂对应槽位）
-- 占位符：{n}=等级/连击数 · {分}=本次得分 · {lines}=本局消行数（main 用 string.gsub 填）。
-- 为什么数字必须留在文案里：玩家在局内看的是数值反馈，风味只做前缀/后缀，不替换数值。
-- 配色口径（v3.0 定稿 D）：gold/goldDeep=描金 · textSub/textDim=墨色次字 ·
--   四模式角色色 D_LEAF 纳西妲草绿 #7FCF6A / D_BOLT 刻晴雷紫 #B39BEA /
--   D_PETAL 少女樱粉 #FFA8C8 / D_ICE 甘雨冰蓝 #8FD8F0
local DEEP_BOLT = C(255, 124, 99, 201)      -- 雷紫深档（同 ai-battle 模式 frame 色，用于 3 行）
local COPY = {
  entryNotice = {
    room = {
      title = '多人玩法请在大厅选择',
      body1 = '当前房间有多位玩家。',
      body2 = '请在大厅投票，一起选择本局玩法。',
      body3 = '想单人游玩，请另开一个房间。',
      btn = '知道了',
    },
    solo = {
      title = '大厅至少需要 2 人',
      body1 = '当前只有你一人。',
      body2 = '邀请一位好友进入同一房间，即可联机。',
      body3 = '队友加入后，就可以一起投票选择玩法。',
      btn = '知道了',
    },
  },
  -- ① 标题屏「旅行者手记」轮播（实例文字；位置=左栏两张模式卡之间的下方空带）
  title = {
    { id = 'T01', text = '旅行者，提瓦特的风一直在等你。', color = THEME.gold, kind = '旁白',
      anim = '淡入0.5s→停5s→淡出0.6s+上浮2px', cond = '标题屏常驻轮播（每 6.1s 一条）', live = true },
    { id = 'T02', text = '向着星辰与深渊——冒险家协会全天为你营业。', color = THEME.textSub,
      kind = '旁白', anim = '同 T01', cond = '标题屏轮播第 2 条', live = true },
    { id = 'T03', text = '世界树记得每一次尝试；消掉的行不会白消。', color = D_LEAF,
      kind = '旁白', anim = '同 T01', cond = '标题屏轮播第 3 条（须弥/草绿）', live = true },
    { id = 'T04', text = '雷光落下之前，先看清那四行在哪里。', color = D_BOLT,
      kind = '旁白', anim = '同 T01', cond = '标题屏轮播第 4 条（稻妻/雷紫）', live = true },
    { id = 'T05', text = '雪山的夜很静，适合慢慢往上堆。', color = D_ICE,
      kind = '旁白', anim = '同 T01', cond = '标题屏轮播第 5 条（龙脊雪山/冰蓝）', live = true },
    { id = 'T06', text = '先随便按一个键，派蒙给你带路！', color = D_PETAL,
      kind = '提示', anim = '同 T01', cond = '标题屏轮播第 6 条（派蒙·新手引导）', live = true },
  },
  -- ② 开局：进局第一句话（底部横幅 2.8s，到点自动落回常驻键位提示）
  start = {
    casual = { id = 'S01', text = '踏入须弥的雨林 · 时间属于你', color = D_LEAF,
      kind = '场景', anim = '静态 2.8s→落回常驻键位提示',
      cond = 'casual 进局（startIfWaiting 尾部）· 待接：会占 botBanner，用例 29 在 t=1.4s 断言常驻键位提示',
      live = false },
    ['ai-battle'] = { id = 'S02', text = '雷光的对峙 · 三、二、一', color = D_BOLT,
      kind = '场景', anim = '静态（写进准备态 topBanner）', cond = 'ai-battle 准备段', live = false },
    pvp = { id = 'S03', text = '花见坂的樱瓣 · 各落一边', color = D_PETAL,
      kind = '场景', anim = '静态', cond = 'pvp 准备段', live = false },
    coop = { id = 'S04', text = '雪原上的两双手 · 共守一塔', color = D_ICE,
      kind = '场景', anim = '静态', cond = 'coop 准备段', live = false },
  },
  -- ③ 消行 1–4 行（底部横幅；下标 = 消行数）：0.8s（四消 1.2s）
  clear = {
    [1] = { id = 'C1', text = '一行消散 · 地脉轻响　+{分}', color = THEME.hint, kind = '场景',
      anim = '静态 0.8s 后自动清', cond = 'cleared==1 且无升级/连击', live = true },
    [2] = { id = 'C2', text = '两行相叠 · 剑光掠过　+{分}', color = D_BOLT, kind = '场景',
      anim = '同 C1', cond = 'cleared==2 且无升级/连击', live = true },
    [3] = { id = 'C3', text = '三行俱碎 · 雷罚落下　+{分}', color = DEEP_BOLT, kind = '场景',
      anim = '同 C1', cond = 'cleared==3 且无升级/连击', live = true },
    [4] = { id = 'C4', text = '四行归元 · 元素爆发！　+{分}', color = THEME.goldDeep,
      kind = '场景', anim = '静态 1.2s（优先于连击）', cond = 'cleared==4', live = true },
  },
  -- ④ 连击（下标 = 档位：1 → combo==2 / 2 → 3–4 / 3 → ≥5），0.8s
  combo = {
    [1] = { id = 'K2', text = '连击 ×{n} · 元素反应开始', color = THEME.hint, kind = '场景',
      anim = '静态短横幅', cond = 'combo==2', live = true },
    [2] = { id = 'K3', text = '连击 ×{n} · 元素共鸣', color = D_LEAF, kind = '场景',
      anim = '同 K2', cond = 'combo 3–4', live = true },
    [3] = { id = 'K5', text = '连击 ×{n} · 神之眼回应愿望', color = THEME.goldDeep, kind = '成就',
      anim = '同 K2', cond = 'combo>=5（「愿望强烈→神之眼」原句意象）', live = true },
  },
  -- ⑤ 升级（下标 1 = 升级中 / 2 = 满级），1.2s，优先于消行与连击
  level = {
    [1] = { id = 'L1', text = '冒险等阶 {n} · 风带你更快', color = THEME.goldDeep, kind = '提示',
      anim = '静态 1.2s', cond = 'g.level 上升且 <LEVEL_CAP', live = true },
    [2] = { id = 'LC', text = '等阶 12 · 已抵满速', color = THEME.goldDeep, kind = '提示',
      anim = '同 L1', cond = 'g.level>=LEVEL_CAP（12）', live = true },
  },
  -- ⑥ 结算明细行（轮播 3 条，带本局数据；颜色由 settleSetColors 按 g.settleNoteRGB 上色）
  settle = {
    [1] = { id = 'E1', text = '旅行暂歇——提瓦特还有七国等你。', color = THEME.textSub,
      kind = '旁白', anim = '随结算四段动画淡入（0→0.9s）', cond = '每局结算轮播第 1 条', live = true },
    [2] = { id = 'E2', text = '凯瑟琳记下了这一程：消行 {lines} 行。', color = THEME.textSub,
      kind = '旁白', anim = '同 E1', cond = '结算轮播第 2 条', live = true },
    [3] = { id = 'E3', text = '派蒙：再来一局吧，这次一定行！', color = D_PETAL, kind = '提示',
      anim = '同 E1', cond = '结算轮播第 3 条', live = true },
  },
  -- ⑦ 接管（casual 无操作链）：hint/ai 两条 v3.1 已落地（此处只登记），back 为本轮新接
  takeover = {
    hint = { id = 'H1', text = '小草神纳西妲正看着你的盘面…再不动手她就要来帮忙啦',
      color = D_LEAF, kind = '提示', anim = '静态，草绿主色（v3.1 已接）',
      cond = 'casual 停手 TK_PLAY_S=3s', live = true },
    ai = { id = 'H2', text = '纳西妲：交给我吧，旅行者！· 按任意键接手', color = D_LEAF,
      kind = '提示', anim = '静态常驻至交还（v3.1 已接）', cond = '提示期 TK_HINT_S=3s 后', live = true },
    back = { id = 'H3', text = '旅行者归位！', color = D_LEAF, kind = '提示',
      anim = '静态 0.8s→落回常驻键位提示', cond = '接管中按任一游戏键（takeover back）', live = true },
  },
  -- ⑦.5 多人对局：对单元 / 名字牌 / 观战（2026-12-07 用户裁决「文案要走单一来源」后搬进来）
  -- 形态说明：本段是**键值词典**（不是上面那种 id/text/kind 旁白行），因为它是 UI 词汇表，
  -- 由 view_pair.lua 通过 M.COPY_KEY 的点路径按需取用（缺键才回落到模块内的缺省表）。
  -- 判据：tests-lua/view_pair_test.lua 会逐条断言「config.COPY 里有这 17 个键」，
  -- 少一个就报红 —— 这样"改文案"只改这里一处，模块零改动。
  -- 短形（status.*）用于盘下 40px 宽的对单元；全称（badge.*）挂在名字牌徽章上（设计 v7 §5.2/§5.3）。
  mp = {
    pair = {
      tagFmt = 'P%d%d',
      line = { rot = '★ %d号 · %s · 旋转手', act = '▲ %d号 · %s · 行动手' },
      cdFmt = '%.0f',
      status = {
        charge = '充能中', ready = '可释放', take = '释放中',
        wait = '等待', held = '托住', allctl = '全控', offline = '离线',
      },
      badge = {
        wait = '等待出块', held = '等队友让位', allctl = '全控中', offline = '已离线',
      },
      spectate = { fmt = '观战中 · %d 人', hint = '观战中 · 只能看，不能操作（1/2/3 发快捷文案）' },
    },
    -- ⑦.6 多人结算页操作带（2026-12-07 用户裁决「要」：真机打到结算没地方点 = 卡死；交接 §4.2）
    -- 只有两颗：多人没有「结算明细」。热区缺省名 hotMPSettleR / hotMPSettleV，
    -- 键位照 SETTLE_OPT 同一套（R 再来一局 / V 回主页），键由 view_settle.M.MP.OPT.KEYS 提供。
    -- 判据：tests-lua/view_settle_mp_test.lua 的 ⑫ 段逐条断言这 3 个键存在且出图逐字一致。
    settle = {
      restart = '再来一局',
      home = '回主页',
      hintFmt = '[%s] %s',        -- PC 胶囊标签 = 键位前缀 + 文案（手机端不加前缀）
    },
    -- ⑦.6b 联机对局结算标题（v1.2）：scr_mp SOLO 的 result 语义 = 1 胜 / 2 负；
    -- 合作沿用 v1.1 的「合作成功 / 游戏结束」。单一来源，main.lua 只取键。
    endTitle = {
      pvpWin = '你赢了！', pvpLose = '你输了', coopWin = '合作成功！', over = '游戏结束',
    },
    -- ⑦.6c 对局中底栏键位提示（v1.3：只写**本角色**的操作，不再列队友的键；硬降=空格）。
    -- ⚠ 2026-12-10 真机「移动端的文案是错误的」：键位提示必须按设备分叉。
    -- PC 端写键盘键名；移动端写 **UI4 pad 按钮上的字**（左移/右移·旋转·加速·直落·存取·技能），
    -- 不写 W/G/Z/空格/回车 —— 触屏玩家没有键盘，看到键名只会困惑。
    hints = {
      host = '你是 行动手 %s · ← → 左移/右移 · ↓ 加速下落 · 空格 直接落下',
      mirror = '你是 旋转手 %s · ↑ 旋转 · G 存取方块 · Z 技能',
      -- 1v1 solo：每名玩家全操作自己的盘（单机同一套键位，直接落下=空格）
      solo = '你是 %s（1v1 对抗）· ← → 左移/右移 · ↑ 旋转 · ↓ 加速下落 · 空格 直接落下 · G 存取方块 · Z 技能',
      soloNoOpp = '你是 %s（1v1 对抗）· 等待对手接入',
      hostMobile = '你是 行动手 %s · 屏幕按钮：左移 · 右移 · 加速 · 直落',
      mirrorMobile = '你是 旋转手 %s · 屏幕按钮：旋转 · 存取 · 技能',
      soloMobile = '你是 %s（1v1 对抗）· 屏幕按钮：左移 · 右移 · 旋转 · 加速 · 直落 · 存取 · 技能',
      soloNoOppMobile = '你是 %s（1v1 对抗）· 等待对手接入',
    },
    -- ⑦.6d 对局屏准备闸（stage=PLAY；view_mpplay v2.0 的 COPY_KEY 全部落这里，
    -- 2026-12-10 用户裁决：不再用大卡片挡棋盘，只给「已就绪胶囊 + 就绪按钮 + 一行角色裁剪操作说明」）。
    play = {
      done = '可自由练习，点「我准备好了」',
      doneMobile = '可自由练习，点准备',
      step_left = '按 ← 左移', stepMobile_left = '点「左移」',
      step_right = '按 → 右移', stepMobile_right = '点「右移」',
      step_rot = '按 ↑ 旋转方块', stepMobile_rot = '点「旋转」',
      step_soft = '按 ↓ 加速下落', stepMobile_soft = '按住「加速」',
      step_hard = '按空格直接落下', stepMobile_hard = '点「直落」',
      step_hold = '按 G 存取方块', stepMobile_hold = '点「存取」',
      step_skill1 = '按 Z 使用技能', stepMobile_skill1 = '点绿色技能图标',
      -- v3（2026-12-14 验证式引导）：逐项清单 / 技能效果 / 准备解锁 / 60 秒倒计时。
      -- 键名由 view_mpplay.COPY_KEY 引用；M.TEXT 与 view_mpplay_test 同步覆盖。
      titleAct = '行动手 · 逐项完成',
      titleRot = '旋转手 · 逐项完成',
      titleSolo = '1v1 对抗 · 逐项完成',
      markDone = '√',
      markTodo = '○',
      skillEffect = '共享 40 点能量，冷却 18 秒。清除底部两行有方块的行，双方全控 10–20 秒。期间消行，给 AI 多送一行。',
      skillSolo = '能量满时释放，AI 会暂时代你操作自己的棋盘。',
      btnLocked = '完成练习后解锁准备',
      timeFmt = '准备倒计时 %d / %d 秒',
      timeout = '%d 秒内未全员准备，即将返回多人大厅',

      title = '准备开始',
      subtitle = '试玩操作 · 不会自动下落 · 全员准备好后开始',
      hintHost = '你是 %s · ← → 左移/右移 · ↓ 加速下落 · 空格 直接落下',
      hintMirror = '你是 %s · ↑ 旋转 · G 存取方块 · Z 技能',
      hintSolo = '你是 %s（1v1 对抗）· ← → 左移/右移 · ↑ 旋转 · ↓ 加速下落 · 空格 直接落下 · G 存取方块 · Z 技能',
      -- v2.1：移动端文案（触屏；view_mpplay 按 device 选 *Mobile 键）
      hintHostMobile = '行动手 %s',
      hintMirrorMobile = '旋转手 %s',
      hintSoloMobile = '%s 加速/直落/存取',
      spectator = '观战中 · 只能看，不能操作',
      statusFmt = '已就绪 %d/%d',
      btnReady = '我准备好了',
      btnCancel = '取消准备',
      hint = '先完成自己的分工操作，再点「我准备好了」',
      hintMobile = '请按顺序练习',
      pending = '等待服务器确认',
    },
    -- v2.1（2026-12-10 用户「回主页重开/直接结算退出都要全体玩家同意」）：回大厅双方确认面板。
    -- 文案由 view_mpvote 的 COPY_KEY 取；面板出现/收起由服务端每拍写的 seatHi.bit30（leavePending）驱动。
    vote = {
      titleAsk = '队友请求回大厅', descAsk = '超过半数同意即返回大厅',
      titleWait = '已请求回大厅', descWait = '等待其他人投票…',
      yes = '同意', no = '拒绝', cancel = '取消请求',
      hint = '超过半数同意才会回到大厅（少数服从多数）',
      -- v2.3（16 人局）：顶部通知条要看到**同意和拒绝的实时人数**（少数服从多数，过半通过/作废）。
      -- 服务端把两个计数放在 state 的 coop/pvp 4 位字段（对局阶段该字段无意义），客户端 decode 成
      -- frame.votes.coop（同意）/ votes.pvp（拒绝）；total = 在场玩家数。
      progFmt = '同意 %d · 拒绝 %d',
    },
  },
  -- ⑦.7 多人开局大厅（2026-12-07 四屏 → 2026-12-10 v1.3 三步合并）
  -- 用户 2026-12-10 裁决后的流程：① 投票 → ② 位置/准备（同一屏）→ ③ 倒计时。
  --   · 1v1 对抗（2 人）：服务端自动分座（每队 1 人），本屏只画「蓝队 P1 vs 红队 P2 + 准备」。
  --   · 合作（单人队）：认领 ★旋转手 / ▲行动手 两个角色卡，就绪按钮在同一屏（不再单独一屏）。
  --   · 多队（4 人起）：两列队伍 + 每队角色卡，顶部高亮「X/Y 队已准备」。
  -- 形态：**键值词典**——它是 UI 词汇表，由 lua/tetris/view_lobby.lua 通过 M.COPY_KEY 的
  -- 点路径按需取用（缺键才回落到模块内的缺省表）。改文案只改这一段，模块零改动。
  lobby = {
    title = { vote = '选择玩法', seat = '选择位置', ready = '准备开始', count = '即将开始' },
    eyebrow = {
      vote = '大厅 · 第 1 步 / 3', seat = '大厅 · 第 2 步 / 3',
      ready = '大厅 · 第 2 步 / 3', count = '大厅 · 第 3 步 / 3',
    },
    mode = {
      coop = '合作 vs AI',
      coopDesc = '两人共控一块盘 · 行动手/旋转手分工',
      pvp = '1v1 对抗',
      pvpDesc = '两人各控一块盘 · 谁顶死谁输',
    },
    vote = {
      countFmt = '%d/%d 票', leftFmt = '还剩 %d 秒',
      hint = '点卡片投票，可改选 · 倒计时结束按多数票开局', mine = '你的选择',
      -- 对抗不可用时（1 人或 3 人凑不齐两队）对抗卡上的角标文字。
      need4 = '当前人数无法组队',
      -- v1.4（服务端图 v1.4 契约；客户端只显示、不裁决）
      -- waiting（seatHi bit29=1）：服务端在等在场玩家客户端载入，投票倒计时不开始。
      waiting = '等待队友进入房间…',
      waitHint = '队友进入后开始 20 秒投票',
      -- 平票（双方都有票且相等）：服务端不推进、20s 重置、票保留、可改票 ⇒ 屏上提示统一模式。
      tieFmt = '你们选了不同模式：你=%s · 对方=%s · 请点同一张卡统一（不会自动开局）',
      tieGeneric = '票数相同 · 请统一模式后再开局（不会自动开局）',
      modeShortCoop = '合作', modeShortPvp = '1v1',
    },
    seat = {
      hint = '点击角色卡选择职责 · 自己的位置不能改 · 随机分配兜底',
      randomBtn = '随机分配', randomNone = '无空槽',
      specHint = '观战席 · 观战者不占位置', specSeat = '观战席',
      -- 角色只用图标 ★/▲ + 圆角高亮区分（用户 2026-12-10：「分工不要用文字」）。
      roleRot = '旋转手', roleAct = '行动手',
      empty = '空', unclaimed = '未选择',
      pFmt = 'P%d',
      vs = 'VS', meTag = '你',
      autoAssign = '队伍已自动分配 · 两人各控一块盘',
      -- 2026-12-14 职责卡：明确各自职责 / 键位 / 队友职责，整卡可点并提示「点击选择」。
      dutyRot = '职责：旋转 · 存取方块 · 技能',
      dutyAct = '职责：左移 · 右移 · 加速下落 · 直接落下',
      dutyRotMobile = '职责：旋转 · 存取 · 技能',
      dutyActMobile = '职责：左移 · 右移 · 加速 · 直落',
      keysRot = '↑ 旋转 · G 存取方块 · Z 技能',
      keysAct = '← → 左移/右移 · ↓ 加速下落 · 空格 直接落下',
      keysRotMobile = '点旋转或存取，点绿色图标放技能',
      keysActMobile = '左侧箭头移动，右侧控制下落',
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
      -- 底部图例：按职责列键位（PC 键盘键名 / 触屏按钮短名）。
      help = '▲行动手：左移/右移/加速下落/直接落下 ｜ ★旋转手：旋转/存取方块/技能',
      helpSolo = '全操作：← → 左移/右移 · ↑ 旋转 · ↓ 加速下落 · 空格 直接落下 · G 存取方块 · Z 技能',
      -- v2.1：移动端大厅第二步屏的键位图例（按钮名，不是键盘键名）
      helpMobile = '▲行动手：左移/右移/加速/直落 ｜ ★旋转手：旋转/存取/技能',
      helpSoloMobile = '全操作：左移 · 右移 · 旋转 · 加速 · 直落 · 存取 · 技能',
      closed = '本局不开放',
      pairFull = '两人齐', pairWait = '待补位',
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
    spectator = '观战中 · 只能看，不能操作',   -- 观战者替代操作提示的那一行（§5.4）
    meFmt = '你的位置：%s',                    -- 第二步屏眉标里追加的一段
    seatFmt = '%s · %s',                       -- me.seatLabel：角色/队伍 + 玩家号
  },
  -- ⑦.8 桌面壳底部 dock（§14.13.2，2026-12-11）：常驻 主页/大厅/角色/说明；
  -- 原底注「1-4 选模式 · 任意键 = 休闲 · H 游戏说明」收进 dock 上方一行小字。
  dock = {
    home = '主页', lobby = '大厅', roster = '角色', help = '说明',
  },
  -- ⑧ 留表待接（live=false）：接线只需改 live + 在 main.lua 挂对应槽位，文案不用重写。
  -- S02–S04 在 ② 的 start 槽里（同 live=false），此处不重复登记。
  pending = {
    { id = 'E4', text = '你赢了！蒙德的风把消息吹遍了七国。', color = THEME.goldDeep,
      kind = '场景', anim = '静态（替换结算标题）', cond = '双屏模式胜局 overTitle', live = false },
    { id = 'E5', text = '你倒下了——但提瓦特的星空里永远有你的位置。', color = THEME.textSub,
      kind = '旁白', anim = '淡入', cond = '玩家盘顶满（引用命之座原句）', live = false },
    { id = 'G1', text = '四行俱灭 = 元素爆发 · +800', color = THEME.textSub, kind = '提示',
      anim = '静态 4s', cond = '首次消行（!g.taughtClear）', live = false },
    { id = 'G2', text = '把一行填满，地脉就会回应你', color = THEME.textSub, kind = '提示',
      anim = '静态 2.5s', cond = '首次锁定（!g.taughtLock）', live = false },
    { id = 'G3', text = 'T-SPIN · 三角落定，重击！', color = D_BOLT, kind = '场景',
      anim = '静态 0.8s', cond = 'T-spin 判定成立', live = false },
    { id = 'G4', text = '连续元素爆发 · ×1.5', color = THEME.goldDeep, kind = '成就',
      anim = '静态 0.8s', cond = '连续两次四消（b2bApplied）', live = false },
    { id = 'G5', text = '等阶 12 · 天顶之上', color = THEME.goldDeep, kind = '成就',
      anim = '静态 1.2s', cond = '首次到达 LEVEL_CAP', live = false },
    { id = 'G6', text = '新纪录 · 七天神像为你亮起', color = THEME.gold, kind = '成就',
      anim = '静态 1.5s', cond = 'score 首次超过 bestScore', live = false },
    { id = 'G7', text = '新的旅程，从风起地开始', color = D_LEAF, kind = '场景',
      anim = '静态 1.2s', cond = 'R 重开', live = false },
    { id = 'G8', text = '回到提瓦特的路口', color = THEME.textSub, kind = '场景',
      anim = '静态', cond = 'V 回主页（标题屏手记行）', live = false },
    { id = 'G9', text = '时间静止——只有风还在吹', color = THEME.hint, kind = '旁白',
      anim = '静态常驻至继续', cond = 'H 说明页（局内=暂停）', live = false },
    { id = 'G10', text = '旅行者手册 · 提瓦特生存指南', color = THEME.hint, kind = '旁白',
      anim = '静态', cond = '说明页页眉', live = false },
    { id = 'G11', text = '元素与方块，都有相生相克', color = THEME.textDim, kind = '旁白',
      anim = '静态', cond = '说明页左栏导语', live = false },
    { id = 'G12', text = '契约与计分，都写在纸上', color = THEME.textDim, kind = '旁白',
      anim = '静态', cond = '说明页中栏导语', live = false },
    { id = 'G13', text = '七国各有规矩，选一种上路', color = THEME.textDim, kind = '旁白',
      anim = '静态', cond = '说明页右栏导语', live = false },
  },
}
M.COPY = COPY

--[[==========================================================================
v5.0 设备适配数据（2026-10-29 用户试玩打回五条反馈的唯一数据源）
1) 背景满幅：构图按 1280×720 设计板摆放，换到更宽/更高的画布（pc-21-9 / mobile-19.5-9 /
   mobile-4-3）两侧就只剩底色 ⇒ 按 **cover 缩放**（max(W/1280,H/720)）把构图放大，
   并在**标题/游戏/帮助/结算/名册五屏**都走同一条 applyModeTheme 路径（此前标题页从不调用）。
2) 移动端操作控件：9 键 = 左簇 3（◀ ▶ 旋转）/ 右簇 3（直落 加速 存取）/ 中下 3（技能 技能2 换人）。
   **逐屏重排**：标题页不出游戏键，帮助/结算/名册只出本屏要用的键（几何在 lua/tetris/ui.lua）。
3) 移动端多人玩法引导：手机端只拦**真正的双人**（双人对战/双人合作），AI 对抗（单人 vs AI）直接开打。
4) 手柄：键位映射表 + 焦点导航（真机键名以日志 `pad ev` 实测为准，改这张表即可换绑）。
========================================================================]]

-- 背景设计基准（cover 缩放的分子；改构图尺寸时同步改这里）
NUM.BG_BASE_W, NUM.BG_BASE_H = 1280, 720

-- ── UI 套件常量（五屏一致：命中区下限 / 字号下限 / 圆角 / 按下态）──────────────
-- 命中区判据：单键 ≥96×56 @1280 宽；字号 ≥20（真机 18 号一屏读不清，用户 2026-10-29 打回）。
NUM.UI_KIT = {
  MIN_W = 96, MIN_H = 56,     -- 命中区下限（1280 宽基准；ui.lua 会按 min(W/1280,1) 收缩前先夹住）
  FS = 22, FS_MIN = 20,       -- 按钮字号 / 全 UI 最小字号
  PRESS_DY = 4,               -- 按下态下沉像素（三态统一的唯一定义）
  EDGE = 2,                   -- 描边细边宽度（v5.34：3→2，配合淡描边更轻盈）
  GAP = 14, MARGIN = 18,      -- 簇内间距 / 距画布边距
  HOLD_DELAY = 0.26, HOLD_RATE = 0.075,   -- 触屏连发：按下 0.26s 后每 0.075s 一次
}

-- ── UI 配色（按钮/能量条/引导浮层；与 THEME 同源，改风格变体时自动跟随）──────
NUM.UI_COL = {
  -- v5.34（用户：边框颜色要跟主题适配，'好看和舒适'优先）：原来 btnEdge = 深金 + 3px 描边，
  -- 在浅色纸面上像旧时代的高亮边框；改成**淡暖描边 2px + 暖奶油底**，默认不抢眼，
  -- 悬停才稍微提亮、按下略微沉一点（不再用整块金色当按下态）。
  btnBg = C(255, 250, 243, 253), btnHover = C(255, 253, 248, 253), btnPress = C(255, 243, 230, 253),
  -- v5.42（真机差异，D581/D722 实测）：**真机对 imageColor 的 A 通道不可靠**，
  -- 半透明描边在真机上会画成不透明色 —— C(188,200,176,150) 实际渲染成 #C8B096 暖棕，
  -- 盖在按键边上就成了"棕色按钮"。这里改成**在底胶囊上手工混好的不透明色**：
  -- 200,176,150 @59% 叠 250,243,253 ⇒ 220,203,192，两种宿主都画成同一个淡暖灰。
  btnEdge = C(255, 220, 203, 192), btnText = THEME.textMain,
  barBg = C(255, 226, 234, 244), barFill = THEME.hint,
  panel = THEME.panel, dim = C(160, 30, 46, 66),
}

-- ── 技能 UI 开关（用户 2026-11-02：「这两块是技能部分，先移走，我会指导你重新设计 ui 和逻辑」）──
-- false = 把「角色名卡 + 能量条 + 技能1/技能2/换人」整组挪出画布（PC 与移动端一起）：
--   描述层 uilua planScreen 会清掉 p.skill 与 skill1/skill2/switch 槽位 ⇒ 全部 parked。
-- **游戏逻辑不删**：键盘 Z/U/Y 施放、技能状态机、音效文案都照常跑（tests/63 仍断言技能施放）。
-- 重新设计时改回 true 再改 plan 里的几何即可，不用去翻一堆调用点。
NUM.SKILL_UI = false
-- v6.33：帧率探针（真机排查「卡」时打开；日志每 5 秒一行 fps=/n=/worst=ms，关闭即零开销）
-- v6.37（用户 2026-11-27）：上线版关闭——v6.36 取读数时临时打开后没收。
NUM.FPS_PROBE = false

-- ── 移动端操作控件（9 键；slot = 语义位，几何由 ui.lua 按屏现算）────────────────
-- slot：L1..L3 左手簇（离拇指最近的先 L1）· R1..R3 右手簇 · M1..M3 中下技能行
-- 为什么不再写 col/row：同一套 slot 在 11 种屏/画布组合里要落到完全不同的簇形（标题页不出键、
-- 双屏模式的侧栏只有 206px 宽放不下横排），几何必须由布局层算，数据只声明**语义与动作**。
NUM.PHONE = {
  SIDE_W = 120, SIDE_H = 72,      -- 左右簇键（≥96×56）
  SKILL_W = 100, SKILL_H = 58,    -- 中下技能行（≥96×56）
  NAV_W = 116, NAV_H = 56,        -- 说明/名册/合上/回标题
  ACT_W = 208, ACT_H = 64,        -- 结算三键（再来一局/回主页/明细）
  -- 2026-11-20（真机截图：左簇下排两颗空胶囊）：`◀`/`▶` 是 U+25C0/U+25B6，**真机字体没有这两个字形**
  -- ⇒ 文本控件一个 glyph 都画不出来（模拟器有回退字体，所以出图与 `textLayout.fits` 一直是对的）。
  -- 现在箭头走**内置图元**：100003=triangle（顶点朝上），SetLocalRotation 正角逆时针 ⇒ +90 指左、−90 指右。
  -- label 保留为语义名（日志/测试/文档读它）；fallback 是图元建不出来时的中文单字退路——绝不留空白胶囊。
  items = {
    { id = 'left',   label = '◀',    act = 'left',   slot = 'L1', rep = true,
      icon = 100003, rot = 90,  iw = 20, ih = 24, fallback = '左' },
    { id = 'right',  label = '▶',    act = 'right',  slot = 'L2', rep = true,
      icon = 100003, rot = -90, iw = 20, ih = 24, fallback = '右' },
    { id = 'rot',    label = '旋转', act = 'rot',    slot = 'L3' },
    { id = 'hard',   label = '直落', act = 'hard',   slot = 'R1' },
    { id = 'soft',   label = '加速', act = 'soft',   slot = 'R2', rep = true },
    { id = 'hold',   label = '存取', act = 'hold',   slot = 'R3' },
    -- v5.32（用户：移动端左右都要有旋转和暂存，方便单手操作）：冗余键，act 与主键相同
    { id = 'rot2',   label = '旋转', act = 'rot',    slot = 'L3b' },
    { id = 'hold2',  label = '存取', act = 'hold',   slot = 'R3b' },
    { id = 'skill1', label = '技能', act = 'skill1', slot = 'M1' },
    { id = 'skill2', label = '技能2', act = 'skill2', slot = 'M2' },
    { id = 'switch', label = '换人', act = 'switch', slot = 'M3' },
  },
  -- 导航键（说明/名册/合上/回标题）：id → label/act；放哪一屏、哪个角由 ui.lua 决定
  nav = {
    { id = 'help',   label = '说明',   act = 'help' },
    { id = 'roster', label = '角色',   act = 'roster' },   -- v5.1: 名册 -> 角色图鉴（用户要求角色成为看得见的入口）
    { id = 'close',  label = '合上',   act = 'closeHelp' },
    -- v6.38（用户 2026-11-28 试玩反馈⑥）：对局屏右上角常驻这颗键，二段确认防误触（main 的 FN.homeRequest）
    { id = 'home',   label = '回主页', act = 'home' },
  },
  -- 结算三键（与 SETTLE_OPT 同源：rank 1=主按钮 ×1.35 尺寸）
  actions = {
    { id = 'again', label = '再来一局', act = 'restart', key = 'R', rank = 1 },
    { id = 'home',  label = '回主页',   act = 'home',    key = 'V', rank = 2 },
    -- v6.11（用户 2026-11-02 图二「这个的文字应该是结算」）：手机端第三颗键从「明细」改为「结算」。
    -- 注意 PC 端键位提示仍是 `[Q] 结算明细`（config.SETTLE_OPT.items + tests/37 逐字契约），
    -- 两者是**不同通道**：PC 是键位提示文字，手机是胶囊上的按钮标签，不要一起改。
    { id = 'detail', label = '结算',    act = 'detail',  key = 'Q', rank = 3 },
  },
}

-- ── 移动端「双人玩法请回 PC」引导（原神风；点卡片触发，不静默吞点击）──────
-- ⚠ 2026-10-29 用户打回：「移动端没法体验核心玩法：和 AI 对抗，错误判定为双人玩法了」。
-- **AI 对抗是单人 vs AI（手机完全能做）**，只有真正的双人（同屏两个人手）才需要更宽的桌面。
-- 所以本页文案只提「双人对战 / 双人合作」，一个「AI」字都不许出现在"请回 PC"的句子里。
NUM.PAD_NOTE = {
  title = '这里的手，太小了',
  body1 = '两个人要同时落子，得有一块更宽的桌面。',
  body2 = '「双人对战 / 双人合作」请回到 PC 端——那块屏幕上才有两份手感。',
  body3 = '「休闲」与「AI 对抗」都是单人玩法，手机上直接开打。',
  btn = '知道了',
  toastTitle = '双人玩法需要更大的屏幕',
  -- 主页模式卡在移动端上的角标（4 张卡按模式顺序：casual/ai-battle 无角标，pvp/coop 带）
  cardTag = '仅 PC',
  noTag = { [1] = true, [2] = true },
}

-- ── 手柄（Controller / MobileController）──────────────────────────────────
-- 键名都用枚举全名（`ControllerXxxKeyDown`）：模拟器/真机都按字符串注册，真机不认会打 ui fail。
-- ⚠ 真机键位与下表不一致时**不要猜**：手柄任意键都会打 `pad ev <name>` 与 `pad key <name>`
--   ⇒ 让玩家按一遍，从日志读出实际键名，再改本表（表驱动，不改逻辑）。
NUM.PAD = {
  DEADZONE = 0.55,          -- 左摇杆死区（0..1）
  REPEAT_DELAY = 0.30,      -- 摇杆连发：首次触发后 0.30s 起连日Repeat
  REPEAT_RATE = 0.10,
  FOCUS_REPEAT = 0.22,      -- 菜单焦点移动的连发间隔
  KEYS = {
    left  = { 'ControllerCraftspersonKey1Down', 'ControllerMoveLeftKeyDown' },
    right = { 'ControllerCraftspersonKey2Down', 'ControllerMoveRightKeyDown' },
    rot   = { 'ControllerJumpKeyDown', 'ControllerCraftspersonKey5Down' },
    hard  = { 'ControllerNormalAttackKeyDown', 'ControllerCraftspersonKey6Down' },
    soft  = { 'ControllerCharacterSkill1KeyDown', 'ControllerCraftspersonKey7Down' },
    hold  = { 'ControllerCharacterSkill2KeyDown', 'ControllerCraftspersonKey8Down' },
    help  = { 'ControllerMenuBackKeyDown', 'ControllerCharacterSkill3KeyDown' },
    ok    = { 'ControllerMenuConfirmKeyDown', 'ControllerCraftspersonKey9Down' },
  },
  -- 探针只登记 keydown 与手势无关的那批（keyup 只在左/右/软降需要，见 main 侧生成规则）
  PROBE_NAMED = { 'SprintKey', 'JumpKey', 'InteractKey', 'NormalAttackKey',
    'CharacterSkill1Key', 'CharacterSkill2Key', 'CharacterSkill3Key', 'CharacterSkill4Key',
    'MenuConfirmKey', 'MenuBackKey' },
}

-- ── AI 节奏与策略（v4.0；用户 2026-10-29 第 4 点）──────────────────────────
-- ① 操作间隔随「当前重力速度」收紧：paceK × 一块从顶落到底的时长，再夹到 [paceMin, targetHi]。
--    旧实现是档位常数（1.0~2.2s/块），等级越高重力越快 ⇒ AI 反被自己的节奏拖死。
-- ② 玩家可用的 AI 不注入失误（pMistake 字段保留但全 0；弱档改走**简化评估**，错得自然不装傻）。
-- ③ 永久开启 hold（不再只有 hard 档），并把「留 I 块打多消行」写成显式策略。
-- ④ 对抗模式：对手堆高时进入 attack 模式，多消行给额外分（垃圾行按 GARBAGE 表送出）。
NUM.AI_TUNE = {
  -- paceK 越小 ⇒ 同一速度下 AI 越紧凑。定值依据：让 hard 在 Lv5 起就开始收紧（而非只在满级前），
  -- 且 Lv12 仍 ≥ 0.24s（低于此值观感像"瞬移"，人手做不到）。
  -- v5.0：hard 曲线 1.20s→0.95s（Lv1）/ 0.42s→0.30s（Lv12）；easy/normal 不动（弱档本来就该慢）。
  -- v5.1（用户 2026-10-29 真机反馈「AI 一上来就逆天，玩家一个块还没落完它转了好几次」）：
  -- 旧值 hard paceK=0.13 + paceMax=0.95 ⇒ **Lv1 起就恒为 0.95s/块**，全程一个速度，观感像开挂。
  -- 新口径：**低等级慢、随等级收紧**（循序渐进）。实测曲线：
  --   Lv1 1.60s → Lv5 1.28s → Lv9 0.85s → Lv12 0.64s（自然坠落 10s→4s 的 16%）。
  paceK   = { 0.45, 0.30, 0.16 },   -- easy / normal / hard：一块的用时占「自然坠落时长」的比例
  paceMin = { 0.55, 0.36, 0.30 },   -- 每块最短用时（秒）：再快就不像人了
  paceMax = { 2.80, 2.00, 2.20 },   -- 每块最长用时（秒）：hard 早期必须给人"能跟上"的余地
  holdMargin = { 2.4, 1.2, 0.5 },   -- 换块收益阈值（简化评估档给大一点，免得来回换块）
  saveI      = { false, false, true },  -- 留 I 块等四消（hard 专属策略，弱档不做）
  attackBonus = 9.0,                -- 对手危险时，每多消 1 行的额外分（消 2 行 +9、4 行 +27）
  attackHeight = 8,                 -- 对手最高列 ≥ 8 格 ⇒ 判定「对手快死了」，进入 burst 模式
  -- v5.0 ③：**基线进攻态**——只要有对手就开（不再等对手快死）。旧实现的攻击权重只在
  -- oppH≥8 才上线，实测前 90% 对局从不攒多消行（多消行 5%、garbage 0.55 行/分）。
  attackBaseline = 0.60,            -- 基线攻击权重 = attackBonus × 该系数 × tier/3；burst 再 ×1.6
  -- v5.0 ②：动作队列节奏系数（buildQueue 的 rot/move 等待 × 该值，下限 0.03s/步）。
  -- 实测改前动作执行段 1.33s（每块 1.72s 的 77%）——这是"手速"而不是"思考"。
  -- v5.1：单动作 0.06s 让旋转/横移在屏幕上"一闪而过"，用户看到的就是"它一次转了好几下"。
  -- 现在 hard 保留 0.10~0.16s/动作（人手可见），每块预算由上面的 pace 曲线给（1.60s@Lv1 → 0.64s@Lv12）。
  queueK  = { 1.00, 1.00, 0.70 },    -- 只有 hard 压节奏（easy/normal 的"慢"是设计，用例 21 契约）
  queueCap = { 9.90, 9.90, 0.16 },   -- 单动作等待上限：弱档=不设限；hard 0.16s（旋转原始 0.15~0.45s）
  wellDepth  = 4,                   -- 留 I 块的井深阈值（1 列宽、深度 ≥ 4）
  -- 井纪律（"指定井列不许填"）：**默认关**。实测两轮（2026-10-29）：1-ply 看不到"攒 4 行再放 I"
  -- 的收益；只开纪律 ⇒ 预留列仍被填到 6 行（base 2→6、depth 恒 0），ρ 还掉。硬约束需要"连续 4 步
  -- 不碰同一列"的规划力 ⇒ 开关留着给 2-ply。
  wellPlan   = false,
  simpleEval = { true, false, false },  -- 简化评估（只看聚合高度+消行）：弱档"想得少"，不是"故意错"
}

-- ===== 导出（main.lua 按名取用；新增字段记得同步导出）=====
M.COLS, M.ROWS, M.CELL, M.GAP, M.PITCH, M.STEP = COLS, ROWS, CELL, GAP, PITCH, STEP

-- v6.28 设计空间缩放（用户真机图六「2400×1080 明明空间足够」的框架式解）：
-- 手机端把**整套内容**（棋盘格 / 拇指簇 / 侧栏文字）按 S 放大，PC 恒 1。
-- **唯一真源**：main.lua（棋盘 CELL/PITCH）与 ui.lua（布局矩形）都调这一个函数——
-- 两处各写一份公式就是"同一事实两处表达"，迟早漂移。
function M.viewScale(W, H, isMobile)  -- isMobile 保留形参（调用处已传），PC 与手机同一条公式
  local s = math.min((W or 1280) / (M.NUM.BG_BASE_W or 1280), (H or 720) / (M.NUM.BG_BASE_H or 720))
  if s < 1 then return 1 elseif s > 2 then return 2 end
  return s
end

-- 单机原有八键也是联机练习/实战的基准。传 1 得到设计坐标（ui.scalePlan 统一缩放）；
-- 直接绘制的视图传实际画布。左右两套旋转/存取保留独立热区，按同一 act 判权限。
function M.mobileThumbSlots(W, H, scale)
  local s = scale or M.viewScale(W, H, true)
  local phone = NUM.PHONE
  local w, h = phone.SIDE_W, phone.SIDE_H
  local fs = math.max(12, math.floor(NUM.UI_KIT.FS * s + 0.5))
  local inner = 4.5 * (CELL + GAP) + CELL / 2 + 1 + 18 + w / 2
  local outer, low = inner + w + 16, 60 - H / s / 2
  local high = low + 92
  local at = {
    left={-outer,low}, right={-inner,low}, rot={-inner,high}, hold2={-outer,high},
    hard={outer,low}, soft={inner,low}, hold={inner,high}, rot2={outer,high},
  }
  local slots = {}
  for _, it in ipairs(phone.items) do
    local p = at[it.id]
    if p then
      slots[#slots+1] = {id=it.id, action=it.act, label=it.label, rep=it.rep,
        x=p[1]*s, y=p[2]*s, w=w*s, h=h*s, fs=fs, icon=it.icon, rot=it.rot,
        iw=it.iw and it.iw*s, ih=it.ih and it.ih*s}
    end
  end
  return slots, s
end
-- 主页标题与桌面导航共用设计单位，视图只负责按各自入口缩放一次。
M.HOME_LAYOUT = {
  title = { width = 260, font = 30, height = 54, topInset = 30, ruleWidth = 112 },
  dock = { boardGap = 24 },
}
M.TPL_GUIDS, M.NUM, M.C = TPL_GUIDS, NUM, C
M.SHAPES, M.BAG = SHAPES, BAG
M.THEME, M.MODE_INFO, M.MODE_TITLE, M.MODE_THEME = THEME, MODE_INFO, MODE_TITLE, MODE_THEME
M.HELP, M.SETTLE_OPT = HELP, SETTLE_OPT
-- 注意：COL_* 是**本文件的 local**，不能用 _G[name] 取（_G 里没有 → 全 nil → 格子没颜色，
-- 2026-10-28 实测：用例 01/05 的 imageColor 断言读到 null 才暴露）。逐个显式导出。
M.COL_EMPTY, M.COL_CYAN, M.COL_YELLOW, M.COL_PURPLE, M.COL_GREEN =
  COL_EMPTY, COL_CYAN, COL_YELLOW, COL_PURPLE, COL_GREEN
M.COL_RED, M.COL_BLUE, M.COL_ORANGE, M.COL_BG, M.COL_GRAY =
  COL_RED, COL_BLUE, COL_ORANGE, COL_BG, COL_GRAY
-- 真机日志瘦身（2026-10-31）：`demo act` / `fall y=` 属高频路径（25433 行里占 9465 行），
-- 默认不打；需要复现 AI 节奏或下落轨迹时置 true。
M.VERBOSE = true   -- 先保回归绿（用例断言依赖这些行）；真机需要瘦身时再关

-- ── 设备文案单源（v6.16）────────────────────────────────────────────────────
-- 用户 2026-11-02 图三：「PC 有提示、移动端没有，逻辑和文字设计代码应该共享」。
-- 以前同一句文案写成 `IS_MOBILE and '手机版' or 'PC 版'` 三元表达式散在各处，
-- 每次只有一端被试到，另一端就悄悄漂移（或干脆像双盘 hint 那样被布局藏掉）。
-- 规矩：**文案只写在这张表里**（键 = 语义位，不是控件名），调用点一律查表不写三元。
-- 缺省回落 pc（PC 是本工程的完整形态）。
M.COPY_DEV = {
  -- 标题页底栏提示（stage0）
  title = {
    pc = '按 1-4 选模式 · 任意键=休闲 · H 游戏说明',
    mobile = '点卡片选模式 · 右上角：角色 · 说明',
  },
  -- 双盘准备期：底部横幅（手机在这里承接「准备开始」，因为两盘净空放不下长句）
  ready = {
    pc = '',
    mobile = '准备开始 · 按任意键',
  },
  -- 双盘准备期的 keyA / keyB（玩家键位说明 / 对家状态）
  readyKeys = {
    pc = '← → 左移/右移 · ↑ 旋转 · ↓ 加速下落 · 空格 直接落下 · G 存取方块',
    mobile = '点击盘面开始',
  },
  readyPeer = {
    pc = 'AI 已就绪 · 与你同规则对战',
    mobile = 'AI 已就绪',
  },
  -- 准备期中缝提示（手机没有键盘，「H 帮助」在手机上是指不到的键）
  readyHintAI = {
    pc = '按任意键开始 · H 帮助',
    mobile = '点屏幕开始 · 右上角：说明',
  },
  readyHintDual = {
    pc = '双方按任意键准备 · H 帮助',
    mobile = '点屏幕开始 · 右上角：说明',
  },
  -- 准备期底栏技能键位（手机是触屏施放，不列键盘键）
  -- v6.37：本版只有纳西妲可上场 ⇒ 只留 Z（U / 换台前 不再出现）
  readySkillBar = {
    pc = 'Z 技能 · H 说明',
    mobile = '',
  },
}
M.copyOf = function(key, mobile)
  local row = M.COPY_DEV[key]
  if not row then return '' end
  return (mobile and row.mobile) or row.pc or ''
end

-- ── 双盘准备期键位卡（v6.64，用户 2026-12-01 图一/图二）─────────────────────
-- 旧写法把 P1/P2 键位串**内联在 main.lua 的 mode 三元里**，两份内容没有单一真源：
-- 真机反馈「缺少 P1、P2 释放技能的按键」时，改文案要同时记得布局宽度（460px 只能装
-- 33 字），于是补技能键就必然溢出。这里把**文案**收进 config，宽度判据交给
-- ui_plan_test S5（行必须落在棋盘下沿之外、宽度 ≥700），两边一起改才可能同时成立。
-- 文案按语义位分 p1/p2，由 main 按 mode 取用；手机仍走 COPY_DEV（触屏没有键盘）。
M.READY_KEYS = {
  pvp = {
    p1 = 'P1：A D 左移/右移·W 旋转·S 加速下落·空格 直接落下·G 存取方块·Z 技能',
    p2 = 'P2：←→左移/右移·↑旋转·↓加速下落·右Shift直接落下·右Ctrl存取方块·/ 技能',
  },
  -- 2026-12-14：合作常态分工（旋转手=旋转/存取方块/技能，行动手=移动/下落）；旧兼容键仍由 input_map 保留。
  coop = {
    p1 = 'P1：W 旋转 · G 存取方块 · Z 技能',
    p2 = 'P2：← → 左移/右移 · ↓ 加速下落 · 空格 直接落下',
  },
  ['ai-battle'] = {
    p1 = 'P1：← → 左移/右移·↑ 旋转·↓ 加速下落·空格 直接落下·G 存取方块·Z 技能',
    p2 = 'AI 已就绪 · 与你同规则对战',
  },
}

-- v15. Keep the piece / wire indices intact. The L slot is Anemo.
M.QUICK = {
  -- 可分别关闭实验动作。关掉主页动作后不预热眼睑笔画。
  actors={home=true,portraits=true,fps=15},
  touch={left=138,right=297,side=134,rotLift=22,hard=1440},
  volt={0xab64ff,0x7026e0,0xf7cfff},
  -- 七色晶石沿用拟合高光，统一提亮底色；原生元素图不染色。
  pastel=0.46,
  abyss={0xff483369,0xffd9c7ff,0xff251740,0xff7952a7,0xff8554bd,0xff9d80cb,seal=0xff291742,rune=0xffefdbff},
  shields={[1]=103067,[2]=103068,[3]=103070,[6]=103065},
  shieldTints={[1]=0xffad70ea,[2]=0xffff8b4b,[3]=0xff63dbe5,[6]=0xff4f9ced},
  hpTrail={hold=.13,slide=.42,extraHold=.12,extraSlide=.46,heavy=.15,
    light=0xffffb34c,medium=0xffff8651,heavyTint=0xffff5845,low=0xffffce58},
  hardGap=NUM.TACTIC.HARD_GAP,
  motion={
    ready={id=10001012,count=1,span=100},
    click={id=10001050,count=5,span=100,life=.733},
    line={id=10001148,count=8,span=360,life=1.233},
  },
  stone={0xff94a8e0,0xffd3dfff,0xff374e78,0xffb1c4f0,0xff8394d0,0xff617caf,seal=0xff30486b,rune=0xfff1f7ff},
  keys={left='A',right='D',rot='W',soft='S',hold='F',hold2='G',hard='X',skill='Z'},
  skillRoles={'nahida','keqing','columbina','ganyu'},
  colors={COL_GREEN,COL_PURPLE,COL_BLUE,COL_CYAN,COL_ORANGE,COL_YELLOW,COL_RED},
  symbols={'草','雷','水','冰','风','岩','火','星'},
  -- The visible window can extend beyond the UI canvas. Match platform.fillBackdrop.
  backdropBleed=1/8,
  sceneVeil=0x14fcfff6,
  -- Reserve in game units. Icon centres measured from the UI canvas bottom left,
  -- separately for the PC (1600×900) and touch (1280×720) native layouts.
  chat={w=360,h=154,asset=100160,side=32,plate=42,tint=0xd0164f46,
    pc={x=49,y=34,height=900},mobile={x=49,y=60,height=720}},
  cheer={tag=15109,life=5,gap=5},
  ink=0xff164f46, violet=0xff6b3a9a, gold=0xffc6903b, paper=0xfffffbef,
  teal=0xff16806b, board=0xfffdfdff, grid=0xffd1d2ee, sky=0xff87d5fa,
}
return M
