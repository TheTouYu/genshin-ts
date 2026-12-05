--[[==========================================================================
 .scratch/mp-proto/render/mp_final.lua —— 正式运行态出图
 拼装现网模块（config / view_layers / view_kit / view_skill / platform / render），
 棋盘与文字按现网配色现画，**技能区直接调用 view_skill 的 zone()**（官方 Q 图标拟合 + 三态 + CD）。
 本文件只回答一件事：多对玩家时这些东西怎么摆。
 SPEC: "coop-4-P1" / "coop-4-P3" / "pvp-8-P1"
==========================================================================]]
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__

local CFG = (function()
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
  -- 客户端：不满 60 秒按 Q / 点结算键只提示「还剩 m:ss」；服务端图用同一个数起「逃跑合法性」定时器
  -- （examples/tetris-settle/src/graph.ts 的 GRACE_SEC = 55：客户端 60 − 服务端 3 秒起步 − 2 秒余量）。
  SETTLE_MIN_T = 60,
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
local COL_CYAN   = C(255, 60, 220, 240)
local COL_YELLOW = C(255, 245, 210, 60)
local COL_PURPLE = C(255, 170, 80, 240)
local COL_GREEN  = C(255, 90, 220, 110)
local COL_RED    = C(255, 240, 80, 90)
local COL_BLUE   = C(255, 70, 130, 240)
local COL_ORANGE = C(255, 245, 160, 60)
local COL_BG     = C(255, 232, 241, 250)
local COL_GRAY   = C(255, 146, 158, 178)  -- T7 垃圾行方块色（石板灰，浅底上仍可辨）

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
    { key = '4', name = '双人合作', desc = '旋转手+行动手 · 共盘抗 AI', color = C(255, 92, 190, 214), colorDeep = C(255, 38, 122, 148) },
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
    { key = '4', name = '双人合作', desc = '旋转手+行动手 · 共盘抗 AI', color = C(255, 96, 186, 146), colorDeep = C(255, 40, 120, 92) },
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
    { key = '4', name = '双人合作', desc = '旋转手+行动手 · 共盘抗 AI', color = C(255, 150, 168, 236), colorDeep = C(255, 78, 96, 176) },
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
local D_LEAF = C(255, 127, 207, 106)          -- 纳西妲 草绿
local D_BOLT = C(255, 179, 155, 234)          -- 刻晴 雷紫
local D_PETAL = C(255, 255, 168, 200)         -- 少女 樱粉
local D_ICE = C(255, 143, 216, 240)           -- 甘雨 冰蓝
local STYLE_D = {
  name = '四元素天空',
  chrome = {
    wall = C(255, 247, 252, 255), wallAlt = C(255, 236, 247, 254),
    sky = C(255, 242, 249, 255), cloud = C(140, 255, 255, 255),
    petal = C(150, 255, 186, 216), mote = C(130, 255, 240, 186),
    panel = C(255, 255, 253, 248), card = C(255, 255, 255, 255), cardEdge = C(255, 231, 213, 174),
    textMain = C(255, 62, 74, 99), textSub = C(255, 74, 84, 100), textDim = C(255, 86, 95, 108),
    gold = C(255, 232, 200, 138), goldDeep = C(255, 185, 138, 60),
    bezel = C(255, 226, 213, 184), tick = C(210, 215, 190, 130),
    btnBg = C(230, 234, 245, 252), scrim = C(234, 246, 251, 255), helpBg = C(255, 249, 253, 255),
    shadow = C(26, 110, 140, 176), hint = C(255, 70, 94, 126),
  },
  modes = {
    { key = '1', name = '休 闲', desc = 'AI 代打陪练 · 随时接管', color = D_LEAF, colorDeep = C(255, 63, 139, 60) },
    { key = '2', name = 'AI 对抗', desc = '与 hard 档 AI 决战', color = D_BOLT, colorDeep = C(255, 95, 76, 168) },
    { key = '3', name = '双人对战', desc = '同屏 PK · 互送垃圾行', color = D_PETAL, colorDeep = C(255, 192, 78, 124) },
    { key = '4', name = '双人合作', desc = '旋转手+行动手 · 共盘抗 AI', color = D_ICE, colorDeep = C(255, 47, 126, 158) },
  },
  modeTheme = {
    casual = { bg = C(255, 242, 250, 238), plate = C(255, 224, 241, 214), frame = C(255, 95, 168, 79), accent = D_LEAF },
    ['ai-battle'] = { bg = C(255, 245, 242, 255), plate = C(255, 232, 226, 251), frame = C(255, 124, 99, 201), accent = D_BOLT },
    pvp = { bg = C(255, 255, 244, 249), plate = C(255, 252, 228, 238), frame = C(255, 222, 115, 151), accent = D_PETAL },
    coop = { bg = C(255, 238, 249, 255), plate = C(255, 223, 241, 252), frame = C(255, 78, 157, 190), accent = D_ICE },
  },
  deco = mkDeco({
    -- 云只放四角（卡片区 y∈[-154,154] 必须留空，否则花瓣/星芒会压到字上）
    cloud(-540, 268, 300, C(170, 255, 255, 255)),
    cloud(540, -268, 300, C(170, 255, 255, 255)),
    Star(-470, 0, 48, A(150, D_LEAF)),            -- 两列卡片之间的空带上点缀
    Star(470, 0, 40, A(140, D_PETAL)),
    R(-424, 66, 30, 15, A(150, D_PETAL), 24),     -- 花瓣
    R(424, 74, 26, 13, A(140, D_PETAL), -30),
    Dot(-516, -186, 14, A(150, D_ICE)),
    Dot(516, 186, 12, A(130, D_LEAF)),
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
  casual = bgD(STYLE_D.modeTheme.casual.bg, D_LEAF, C(255, 63, 139, 60), 'leaf'),
  ['ai-battle'] = bgD(STYLE_D.modeTheme['ai-battle'].bg, D_BOLT, C(255, 95, 76, 168), 'bolt'),
  pvp = bgD(STYLE_D.modeTheme.pvp.bg, D_PETAL, C(255, 192, 78, 124), 'petal'),
  coop = bgD(STYLE_D.modeTheme.coop.bg, D_ICE, C(255, 47, 126, 158), 'snow'),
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
    -- 双人同屏（对战 / 合作）时 P2 用键盘右半边——方向键 + 右Shift 直落 + 右Ctrl 暂存 + / 技能，
    -- 不再用左半边的 X / F（那是 P1 的手所在的位置）。括号里只在双人模式生效。
    { caps = { '←', '→' }, label = '移动' },
    { caps = { '↑' }, label = '旋转' },
    { caps = { '↓' }, label = '软降' },
    { caps = { '空格' }, label = '直落（P2 右Shift）' },
    { caps = { 'G' }, label = '暂存（P2 右Ctrl）' },
    { caps = { 'R', 'V' }, label = '重开 / 回标题' },
    { caps = { 'H' }, label = '说明 · 局内暂停' },
    -- v5.1（用户 2026-10-29：「帮助页没有告诉玩家怎么用技能」）：技能键进通用键表
    -- v6.37（用户 2026-11-27）：本版只有纳西妲可上场 ⇒ 只留 Z；U / 换台前不再出现在任何提示里。
    { caps = { 'Z' }, label = '纳西妲技能（P2 /）' },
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
      lines = { 'P1：A D 移动 · W 旋转', 'P2：← → 移动 · ↑ 旋转', '互送垃圾行 · 同屏 PK' }, win = '先顶满的一方失败' },
    { key = '4', name = '双人合作', color = D_ICE, deep = C(255, 47, 126, 158), tint = C(255, 231, 246, 252),
      lines = { 'P1 = 旋转手（W / G）', 'P2 = 行动手（←→ / ↓）', '共守左盘 · 抗右盘 AI' }, win = '左盘顶满 = 失败' },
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
2) 移动端操作控件：9 键 = 左簇 3（◀ ▶ 旋转）/ 右簇 3（锁定 缓降 暂存）/ 中下 3（技能1 技能2 换人）。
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
    { id = 'hard',   label = '锁定', act = 'hard',   slot = 'R1' },
    { id = 'soft',   label = '缓降', act = 'soft',   slot = 'R2', rep = true },
    { id = 'hold',   label = '暂存', act = 'hold',   slot = 'R3' },
    -- v5.32（用户：移动端左右都要有旋转和暂存，方便单手操作）：冗余键，act 与主键相同
    { id = 'rot2',   label = '旋转', act = 'rot',    slot = 'L3b' },
    { id = 'hold2',  label = '暂存', act = 'hold',   slot = 'R3b' },
    { id = 'skill1', label = '技能1', act = 'skill1', slot = 'M1' },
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
    pc = '← → 移动 · ↑ 旋转 · ↓ 软降 · 空格 直落 · G 暂存',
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
    pc = 'Z 纳西妲技能 · H 说明',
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
    p1 = 'P1：A D 移动 · W 旋转 · S 软降 · 空格 直落 · G 暂存 · Z 技能',
    p2 = 'P2：← → 移动 · ↑ 旋转 · ↓ 软降 · 右Shift 直落 · 右Ctrl 暂存 · / 技能',
  },
  coop = {
    p1 = 'P1：A D 移动 · W 旋转 · S 软降 · 空格 直落 · G 暂存 · Z 技能',
    p2 = 'P2：← → 移动 · ↓ 软降 · 右Shift 直落 · / 技能',
  },
  ['ai-battle'] = {
    p1 = 'P1：← → 移动 · ↑ 旋转 · ↓ 软降 · 空格 直落 · G 暂存 · Z 技能',
    p2 = 'AI 已就绪 · 与你同规则对战',
  },
}

return M

end)()

local LAY = (function()
--[[==========================================================================
 tetris/view_layers.lua —— 语义层序（单源）
 ----------------------------------------------------------------------------
  **官方层序公式（2026-11-02 校正，此前记错过）**
  `docs/ui-tutorial/official-ui-tutorial.md:1019`：
    层级越大越靠上；**同层级的会按照创建时序排列，后创建的在上**。
  两种渲染模式（同文件 :1005-1023）：
    · 【时序渲染(旧)】只看创建时序，**层级参数不生效**（月之六前存档默认）；
    · 【层级渲染(新)】按层级配置渲染，同层回落到创建时序（月之六后新建存档默认）。
  **用户 2026-11-02 确认本图用的是「层级渲染(新)」** ⇒ 层级值生效。
  ⚠ 但 Lua 侧**没有设置层级值的 API**（`Lua客户端UI脚本API` 的 ClientUIBaseControl 字段表
  无 layer/层级；唯一能用的是 sibling 家族：`SetSiblingIndex/SetAsFirstSibling/SetAsLastSibling`，
  官方 `:4803`「数值越大通常越靠后、显示越靠上」、`:4821-4829` 置末）。
  ⇒ 本文件的层号**只能**用来决定 render 的**创建顺序**（后建 = 更靠上），
    这是 Lua 侧唯一能控制的那一维；想压过「控件库激活组」得按官方 :1023 改容器结构。
  ⚠ 旧结论「SetAsLastSibling 在模拟器里不准 / 是空操作」**已作废**——真因是
  `platform.lua` 曾把这两个方法写成空函数（已修为真实实现并返回 boolean）。

  层号留出间隔，新增层不必改别人的号。数字只在这里出现一次。
========================================================================]]

local M = {}

M.L = {
  wash   = 10,   -- 整屏底色（bgPool[1] 复用）
  bg     = 20,   -- 背景图元/装饰（深空墙、标题展台）
  plate  = 25,   -- 棋盘背板（格缝里的网格线来源）
  board  = 30,   -- 200 格
  frame  = 35,   -- 棋盘外框
  hud    = 40,   -- 常驻 HUD / 预览槽 / 键位卡（服务端 textbox 例外，见下）
  panel  = 50,   -- 面板底板（结算卡、说明页底）
  card   = 60,   -- 面板上的内容（文字、色块、条目）
  touch  = 70,   -- 触控按钮/pad（必须在面板之上，否则等于隐形）
  toast  = 80,   -- 飘字/横幅
  modal  = 90,   -- 模态遮罩与模态内容
  debug  = 99,   -- 探针/调试
}

-- 服务端 textbox 永远在运行时实例之下（引擎事实）⇒ 它们的层号只用于
-- 「同属服务端控件之间」的排序，不能用来压运行时实例。
M.SERVER_TEXT_CEILING = 0

function M.order(name)
  local v = M.L[name]
  if not v then error('view_layers: 未知层 ' .. tostring(name)) end
  return v
end

-- 返回 true 表示 a 应该排在 b 之前（a 在下面）
function M.before(a, b)
  return M.order(a) < M.order(b)
end

return M

end)()

local KIT = (function()
--[[==========================================================================
 tetris/view_kit.lua —— 控件工厂（纯描述版）：胶囊 / 文字 / 键帽 / 按钮 / 文字面板
 ----------------------------------------------------------------------------
 为什么收这一层：这一个工程里「一个按钮」被手写过四遍（模式卡 / 入口卡 / 结算三键 /
 手机拇指键），每遍漏掉的东西不同 —— 最惨的一次是漏了命中注册：卡面画得漂亮，
 鼠标/触屏完全点不到。把「合格按钮」的六件套固化成纯函数以后，
 新按钮 = 一次调用，且能被 headless lint 检查（层号/文字高度/热区覆盖）。

 六件套（数值全部来自 controls.lua 的实战结论，不许重新设计）：
   ① 形状：胶囊 = 中段矩形 + 左右半圆（引擎没有圆角矩形图元）
   ② 文字：框高 ≥ ⌊fontSize×1.45+6⌋（矮了引擎 fits=false 会整条不画）
   ③ 键帽：34×34，收进胶囊内；左侧内边距 16 + 键帽 34 + 间隙 10 → 文字区
   ④ 热区：比视觉外扩 +40/+24（手感），**y 与视觉同号**（取负会把热区镜像到画布另一侧，
           表现为「看得见、点不到」—— 2026-10-30 实测定谳）
   ⑤ 注册：热区必须在 layer='touch'（高于面板/卡片），否则被上层节点挡住
   ⑥ 三态：hover/press 用预置色板（不透明色，半透明会出叠印缝）

 本文件不碰引擎（返回 node 数组），渲染交给 render.lua。
========================================================================]]

local M = {}

-- ===== 三态派生比例（模块顶部常量；判据：hover 必须比 normal 亮、pressed 必须比 normal 暗）=====
-- 为什么是「往白/往黑混」而不是「乘一个亮度系数」：乘系数在深色底上会把 RGB 压到 0（三态撞车），
-- 往白/往黑混对任意底色都单调可分，且与 K.over 的线性混合口径一致（alpha 保留原值）。
M.STATE_MIX = { hover = 0.12, press = 0.20 }
-- 三态与 normal 的最小**感知**亮度差（2026-11-17 真机教训）：底色 0xFFF5F0F1（近白卡片）
-- 往白混 12% 只加 +1/+7/+2 ⇒ 用户原话「没有悬浮高亮」。方向服从可感知性：
-- hover 在浅底上改为**往黑混**（视觉上"压暗一点"），保证差值 ≥ MIN_DELTA。
-- pressed 永远是"更暗"，不参与翻转（它的语义就是按下变深，深色底上差值小是可接受的）。
M.STATE_MIN_DELTA = 12
M.STATE_NAMES = { 'normal', 'hover', 'pressed' }
local STATE_WHITE, STATE_BLACK = 16777215, 0

M.new = function(spec)
  spec = spec or {}
  local L = assert(spec.layers, 'view_kit: 需要 spec.layers')
  local cols = spec.colors or {}
  local K = {}

  -- ===== 颜色（与 main.lua 的 MS.over 同一算法：RGB 线性混合，alpha 恒 255）=====
  function K.C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end

  function K.over(base, tint, k)
    local br, bg, bb = (base // 65536) % 256, (base // 256) % 256, base % 256
    local r, g, b = (tint // 65536) % 256, (tint // 256) % 256, tint % 256
    return K.C(255,
      math.floor(br + (r - br) * k + 0.5),
      math.floor(bg + (g - bg) * k + 0.5),
      math.floor(bb + (b - bb) * k + 0.5))
  end

  -- ===== 三态颜色（纯函数，headless 可断言）=====
  local mix = spec.stateMix or {}

  function K.stateMix()
    return {
      hover = mix.hover or M.STATE_MIX.hover,
      press = mix.press or M.STATE_MIX.press,
    }
  end

  -- 0..255 的感知亮度（只用于判据与测试：断言 hover 亮、pressed 暗）
  function K.lum(color)
    local r, g, b = (color // 65536) % 256, (color // 256) % 256, color % 256
    return 0.299 * r + 0.587 * g + 0.114 * b
  end

  -- 三态色：'normal' 原样；'hover' 往白混；'pressed' 往黑混；未知状态名**回落到 normal**并回报
  -- 返回 (color, ok, why)：ok=false 时调用方应当把状态名当错误处理（但颜色仍可用）
  function K.stateColor(base, state)
    state = state or 'normal'
    if type(state) ~= 'string' or base == nil then return base, false, 'bad-args' end
    if state == 'normal' then return base, true end
    local k = nil
    if state == 'hover' then k = K.stateMix().hover
    elseif state == 'pressed' then k = K.stateMix().press
    else return base, false, 'unknown-state:' .. state end
    local a = base // 16777216                     -- 保留原 alpha（K.over 恒返回 255）
    local target = (state == 'hover') and STATE_WHITE or STATE_BLACK
    local mixed = K.over(base, target, k)
    local color = (mixed % 16777216) + a * 16777216
    -- hover 的可感知性兜底：浅底往白混看不出来 ⇒ 换方向（往黑）并保证差值 ≥ STATE_MIN_DELTA
    if state == 'hover' then
      local lum = K.lum(base)
      if math.abs(K.lum(color) - lum) < M.STATE_MIN_DELTA then
        local other = (target == STATE_WHITE) and STATE_BLACK or STATE_WHITE
        local reach = (other == STATE_WHITE) and (255 - lum) or lum
        if reach > 0 then
          local kk = math.max(k, math.min(1, M.STATE_MIN_DELTA / reach))
          local mixed2 = K.over(base, other, kk)
          color = (mixed2 % 16777216) + a * 16777216
        end
      end
    end
    return color, true
  end

  -- 三色表：给 base 就派生，给了 hover/press 就用死值（项目侧可覆盖个别状态）
  function K.stateColors(o)
    o = o or {}
    local base = o.base or K.C(255, 240, 240, 240)
    return {
      normal = base,
      hover = o.hover or K.stateColor(base, 'hover'),
      pressed = o.press or o.pressed or K.stateColor(base, 'pressed'),
    }
  end

  -- 把 render 实例包成 onChange：项目侧一行接上（onChange = K.repainter(R)）
  -- R 只需有 write(key, field, value)；没给 R 时安全空转（headless 里常这样用）
  function K.repainter(R, field)
    field = field or 'imageColor'
    return function(state, color, keys)
      if not (R and R.write) then return 0 end
      for i = 1, #keys do R.write(keys[i], field, color) end
      return #keys
    end
  end

  -- ===== 状态机（框架持有；项目侧只提供 onChange）=====
  -- 两个布尔位（inside / down）+ 一个派生状态，转移表：
  --   enter: inside=1 → down? pressed : hover      leave: inside=0 → down? pressed : normal
  --   down : down=1  → pressed                     up   : down=0  → inside? hover : normal
  --   click: 不改状态（点击的语义是"动作"，不是"外观"）
  -- 幂等：同状态重复事件不触发 onChange（鼠标扫过一排按钮不会闪）
  function K.states(o)
    o = o or {}
    local cols = K.stateColors(o)
    local keys = {}
    for i = 1, #(o.keys or {}) do keys[i] = o.keys[i] end
    -- 注意：按下位叫 held，不能叫 down —— 方法 S:down 会把它覆盖成函数（踩过：enter 直接进 pressed）
    local S = {
      state = 'normal', inside = false, held = false,
      keys = keys, colors = cols, onChange = o.onChange,
      changes = 0, last = nil, name = o.key,
    }
    local function fire(why)
      S.changes = S.changes + 1
      S.last = why
      if S.onChange then S.onChange(S.state, cols[S.state], keys) end
    end
    function S:current() return self.state end
    function S:color() return cols[self.state] end
    local function set(st, why)
      if S.state == st then return false end
      S.state = st
      fire(why)
      return true
    end
    function S:enter()
      S.inside = true
      return set(S.held and 'pressed' or 'hover', 'enter')
    end
    function S:leave()
      S.inside = false
      return set(S.held and 'pressed' or 'normal', 'leave')
    end
    function S:down()
      S.held = true
      return set('pressed', 'down')
    end
    function S:up()
      S.held = false
      return set(S.inside and 'hover' or 'normal', 'up')
    end
    function S:click() return false end
    function S:reset()
      S.inside, S.held, S.state = false, false, 'normal'
      return self
    end
    -- 一次性重涂：把当前色写给 keys 里的每个控件（项目侧一行接上 render.write）
    function S:apply(writeFn, field)
      if not writeFn then return 0 end
      field = field or 'imageColor'
      local c = cols[self.state]
      for i = 1, #keys do writeFn(keys[i], field, c) end
      return #keys
    end
    return S
  end

  -- 三套预置语汇：静止底 / 悬停 / 按下 / 墨色（都是不透明色）
  function K.presets(wall, ink, gold, cyan)
    wall = wall or cols.wall or K.C(255, 247, 250, 255)
    ink = ink or cols.ink or K.C(255, 24, 32, 44)
    gold = gold or cols.gold or K.C(255, 186, 148, 74)
    cyan = cyan or cols.cyan or K.C(255, 70, 150, 220)
    return {
      gold = { base = K.over(wall, gold, 0.12), hover = K.over(wall, gold, 0.28),
        press = K.over(wall, gold, 0.38), ink = cols.goldDeep or gold },
      cyan = { base = K.over(wall, cyan, 0.12), hover = K.over(wall, cyan, 0.28),
        press = K.over(wall, cyan, 0.38), ink = cols.cyanDeep or cyan },
      plain = { base = K.over(wall, ink, 0.06), hover = K.over(wall, ink, 0.16),
        press = K.over(wall, ink, 0.24), ink = ink },
    }
  end

  -- 文字内容宽度预留宿主两侧内边距；ASCII 保守按 0.65em，避免再次自动折行。
  local function glyphW(ch, font)
    local b = string.byte(ch, 1)
    if b and b < 0x80 then
      if ch == ' ' then return font * 0.55 end
      return font * 0.65
    end
    return font
  end

  -- CJK 折行（引擎的单行 textbox 不自动换行，多行必须自己给 '\n'）
  function K.wrapText(text, font, maxW)
    maxW = math.max(1, (maxW or 200) - 4)
    local out, line, w = {}, {}, 0
    local function flush(force)
      if force or #line > 0 then out[#out + 1] = table.concat(line) end
      line, w = {}, 0
    end
    local str = tostring(text or '')
    local i, n = 1, #str
    while i <= n do
      local b = string.byte(str, i)
      local len = 1
      if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
      local ch = str:sub(i, i + len - 1)
      i = i + len
      if ch == '\n' then
        flush(true)
      else
        local cw = glyphW(ch, font)
        if w + cw > maxW and #line > 0 then
          -- 断行禁则：行尾的 ASCII 词整体挪到下一行（'skills' 不许断成 'ski'/'lls'）
          local tail, back = {}, 0
          while #line - back > 0 do
            local c = line[#line - back]
            if c:match('[%w%%%.]') then back = back + 1 else break end
          end
          if back > 0 and back < #line then
            for k = #line - back + 1, #line do tail[#tail + 1] = line[k] end
            for k = #line, #line - back + 1, -1 do line[k] = nil end
          end
          flush()
          line, w = tail, 0
          for k = 1, #tail do w = w + glyphW(tail[k], font) end
        end
        line[#line + 1] = ch
        w = w + cw
      end
    end
    flush(str:sub(-1) == '\n')
    if #out == 0 then out[1] = '' end
    return out
  end



  -- 文字框最小高度（引擎判据）：低于它 textbox 会 fits=false 整条不画
  function K.textMinH(font, lines)
    return math.ceil((font or 16) * 1.45 + 6) * (lines or 1)
  end

  K.METRIC = {
    keycap = 34, pad = 16, gap = 10, hitPadW = 40, hitPadH = 24,
    minTextW = 40, lift = 4,
  }

  -- ===== ① 胶囊：中段矩形 + 左右半圆 =====
  function K.pill(o)
    local key = assert(o.key, 'pill: 需要 key')
    local x, y = o.x or 0, o.y or 0
    local w, h = o.w or 200, o.h or 64
    local body = math.max(2, w - h)
    local layer = o.layer or 'card'
    local color = o.color
    local tpl = o.tpl or 'cell'
    -- 左右两端用 circle 图元才是圆角（引擎没有圆角矩形；只给矩形会看到方角）
    local capShape = o.capShape or 'circle'
    return {
      { key = key .. 'B', layer = layer, tpl = tpl, name = key .. 'B', parentKey = o.parentKey,
        pos = { x, y }, size = { body, h }, color = color, image = { s = 'rect' } },
      { key = key .. 'L', layer = layer, tpl = tpl, name = key .. 'L', parentKey = o.parentKey,
        pos = { x - body / 2, y }, size = { h, h }, color = color, image = { s = capShape } },
      { key = key .. 'R', layer = layer, tpl = tpl, name = key .. 'R', parentKey = o.parentKey,
        pos = { x + body / 2, y }, size = { h, h }, color = color, image = { s = capShape } },
    }
  end

  -- ===== ①b 圆角矩形：中段横条 + 左右竖条 + 四角圆 =====
  -- 与 pill 的区别：pill 两端是**半圆**（r 恒等于 h/2，永远是胶囊/药丸形），
  -- rrect 的圆角半径 r 可调（默认 18），看起来是"卡片"而不是"药丸"。
  -- 引擎没有圆角矩形图元，只能用「1 横条 + 2 竖条 + 4 圆」拼（共 7 节点）；
  -- 每条/每圆都外扩 gap/2 半像素，避免接缝处露出背景色（真机缩放下会看见一条细缝）。
  function K.rrect(o)
    local key = assert(o.key, 'rrect: 需要 key')
    local x, y = o.x or 0, o.y or 0
    local w, h = o.w or 200, o.h or 64
    local r = math.max(0, math.min(o.r or 18, math.min(w, h) / 2))
    local layer = o.layer or 'card'
    local tpl = o.tpl or 'cell'
    local color = o.color
    local gap = o.gap or 0.5
    local bodyW = math.max(0, w - 2 * r)
    local barH = math.max(0, h - 2 * r)
    local cy = math.max(0, h / 2 - r)
    local nodes = {
      { key = key .. 'B', layer = layer, tpl = tpl, name = key .. 'B', parentKey = o.parentKey,
        pos = { x, y }, size = { bodyW, h }, color = color, image = { s = 'rect' } },
    }
    if barH > 0 then
      nodes[#nodes + 1] = { key = key .. 'LB', layer = layer, tpl = tpl, name = key .. 'LB',
        parentKey = o.parentKey, pos = { x - bodyW / 2 - r / 2 + gap / 2, y },
        size = { r + gap, barH }, color = color, image = { s = 'rect' } }
      nodes[#nodes + 1] = { key = key .. 'RB', layer = layer, tpl = tpl, name = key .. 'RB',
        parentKey = o.parentKey, pos = { x + bodyW / 2 + r / 2 - gap / 2, y },
        size = { r + gap, barH }, color = color, image = { s = 'rect' } }
    end
    if r > 0 then
      local d = 2 * r + gap
      for _, sy in ipairs({ -1, 1 }) do
        for _, sx in ipairs({ -1, 1 }) do
          local tag = (sy < 0 and 'T' or 'B') .. (sx < 0 and 'L' or 'R')
          nodes[#nodes + 1] = { key = key .. 'C' .. tag, layer = layer, tpl = tpl,
            name = key .. 'C' .. tag, parentKey = o.parentKey,
            pos = { x + sx * (w / 2 - r), y + sy * cy }, size = { d, d }, color = color,
            image = { s = 'circle' } }
        end
      end
    end
    return nodes
  end

  -- ===== ② 文字 =====
  function K.text(o)
    local key = assert(o.key, 'text: 需要 key')
    local font = o.font or 22
    local lines = select(2, tostring(o.text or ''):gsub('\n', '')) + 1
    local h = o.h or K.textMinH(font, lines)
    return {
      key = key, layer = o.layer or 'card', tpl = o.tpl or 'stext', name = o.name or key,
      parentKey = o.parentKey, pos = { o.x or 0, o.y or 0 }, size = { o.w or 200, h },
      text = o.text or '', font = font, fcolor = o.color, bg = o.bg,
      align = o.align or 'Middle', valign = o.valign or 'Middle',
      visible = o.visible,
    }
  end

  -- ===== ③ 键帽：小胶囊 + 字母 =====
  function K.keycap(o)
    local key = assert(o.key, 'keycap: 需要 key')
    local cw = o.w or K.METRIC.keycap
    local ch = o.h or K.METRIC.keycap
    local out = K.pill { key = key .. 'K', x = o.x, y = o.y, w = cw, h = ch,
      color = o.color, layer = o.layer or 'card', parentKey = o.parentKey, tpl = o.tpl }
    out[#out + 1] = K.text { key = key .. 'KT', x = o.x, y = o.y, w = cw, h = ch,
      text = tostring(o.label or ''), font = o.font or 16, color = o.ink,
      layer = o.layer or 'card', parentKey = o.parentKey, align = 'Middle' }
    return out
  end

  -- ===== ④⑤⑥ 按钮：胶囊 + 标题(+副标) + 键帽 + 热区 =====
  -- o = { key, x, y, w, h, label, sub, keyLabel, preset, fill, ink, subInk, font, subFont,
  --       on = { CursorClick = fn, CursorEnter = ... }, layer, hitLayer, pad, dx, titleDy, subDy }
  function K.button(o)
    local key = assert(o.key, 'button: 需要 key')
    local w, h = o.w or 240, o.h or 64
    local x, y = o.x or 0, o.y or 0
    local layer = o.layer or 'card'
    local presets = o.presets or K.presets()
    local p = presets[o.preset or 'gold'] or presets.gold
    local fill = o.fill or p.base
    local ink = o.ink or p.ink
    local pad = o.pad or K.METRIC.pad
    local out = K.pill { key = key, x = x, y = y, w = w, h = h, color = fill,
      layer = layer, parentKey = o.parentKey }

    local hasKey = o.keyLabel ~= nil
    local chipW = hasKey and K.METRIC.keycap or 0
    local textW = math.max(K.METRIC.minTextW, w - pad * 2 - (hasKey and (chipW + K.METRIC.gap) or 0))
    local textLeft = x - w / 2 + pad + (hasKey and (chipW + K.METRIC.gap) or 0) + (o.dx or 0)
    local tx = textLeft + textW / 2
    local fs = o.font or 22
    local titleDy = o.titleDy or (o.sub and 16 or 0)
    out[#out + 1] = K.text { key = key .. 'T', x = tx, y = y + titleDy, w = textW,
      text = o.label or '', font = fs, color = ink, layer = layer, parentKey = o.parentKey }
    if o.sub then
      out[#out + 1] = K.text { key = key .. 'S', x = tx, y = y - (o.subDy or 18), w = w - pad * 2,
        text = o.sub, font = o.subFont or math.max(12, fs - 9),
        color = o.subInk or cols.subInk or ink, layer = layer, parentKey = o.parentKey }
    end
    if hasKey then
      local cx = x - w / 2 + pad + K.METRIC.keycap / 2
      local cap = K.keycap { key = key .. 'K', x = cx, y = y, w = chipW, h = chipW,
        label = o.keyLabel, ink = ink, color = K.over(fill, ink, 0.10), layer = layer,
        parentKey = o.parentKey }
      for i = 1, #cap do out[#out + 1] = cap[i] end
    end
    -- 热区：y 与视觉同号（取负=镜像到画布另一侧，实测「看得见点不到」的真因）
    local hitOn = o.on
    local st = nil
    if o.states then
      -- 三态：状态机由框架建并持有；项目侧只给 onChange（重涂），自己的 CursorXxx 照样回调
      local spec = o.states
      local vkeys = spec.keys or { key .. 'B', key .. 'L', key .. 'R' }
      st = K.states {
        key = key, keys = vkeys, base = spec.base or fill,
        hover = spec.hover, press = spec.press, onChange = spec.onChange,
      }
      local user = o.on or {}
      hitOn = {
        CursorClick = user.CursorClick,
        CursorEnter = function(...) if user.CursorEnter then user.CursorEnter(...) end st:enter() end,
        CursorExit = function(...) if user.CursorExit then user.CursorExit(...) end st:leave() end,
        CursorDown = function(...) if user.CursorDown then user.CursorDown(...) end st:down() end,
        CursorUp = function(...) if user.CursorUp then user.CursorUp(...) end st:up() end,
      }
    end
    out[#out + 1] = {
      key = key .. 'Hit', layer = o.hitLayer or 'touch', tpl = o.hitTpl or 'hit',
      name = key .. 'Hit', parentKey = o.parentKey, pos = { x, y },
      size = { w + (o.hitPadW or K.METRIC.hitPadW), h + (o.hitPadH or K.METRIC.hitPadH) },
      cursor = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' },
      on = hitOn,
    }
    if st then out.state = st end     -- 数组附带的状态机（#out 不受影响）
    return out
  end

  -- ===== 文字面板：卡片三块 + 标题/副标 + 分隔线 + 多行正文 + 页脚 =====
  function K.panel(o)
    local key = assert(o.key, 'panel: 需要 key')
    local x, y = o.x or 0, o.y or 0
    local w, h = o.w or 380, o.h or 420
    local layer = o.layer or 'card'
    local presets = o.presets or K.presets()
    local accent = o.accent or presets.gold.ink
    local out = K.pill { key = key, x = x, y = y, w = w, h = h,
      color = o.fill or presets.gold.base, layer = layer, parentKey = o.parentKey }
    local top = y + h / 2
    if o.title then
      out[#out + 1] = K.text { key = key .. 'T', x = x, y = top - (o.titleDy or 46), w = w - 40,
        text = o.title, font = o.titleFont or 38, color = o.titleColor or accent,
        layer = layer, parentKey = o.parentKey, align = 'Middle' }
    end
    if o.subtitle then
      out[#out + 1] = K.text { key = key .. 'S', x = x, y = top - ((o.titleDy or 46) + 40),
        w = w - 40, text = o.subtitle, font = o.subFont or 16,
        color = o.subColor or (cols.subInk or accent), layer = layer, parentKey = o.parentKey }
    end
    out[#out + 1] = {
      key = key .. 'Rule', layer = layer, tpl = 'cell', name = key .. 'Rule',
      parentKey = o.parentKey, pos = { x, top - ((o.titleDy or 46) + 64) },
      size = { w - 56, 2 }, color = accent,
    }
    local base = top - ((o.titleDy or 46) + 100)
    for i = 1, #(o.lines or {}) do
      local ty = base - (i - 1) * (o.lineGap or 34)
      out[#out + 1] = K.text { key = key .. 'L' .. i, x = x, y = ty, w = w - 48,
        text = o.lines[i], font = o.font or 18, color = o.ink or (cols.ink or accent),
        layer = layer, parentKey = o.parentKey, align = 'Left' }
    end
    if o.footer then
      out[#out + 1] = K.text { key = key .. 'F', x = x, y = y - h / 2 + 26, w = w - 40,
        text = o.footer, font = o.footFont or 15, color = accent,
        layer = layer, parentKey = o.parentKey }
    end
    return out
  end

  -- 纯热区（只要可点、不要可见件时用）
  -- o.states 给了就把三态挂上（画面由别处画，keys 指出要重涂的控件键）
  function K.hit(o)
    local key = assert(o.key, 'hit: 需要 key')
    local on = o.on
    local st = nil
    if o.states then
      local spec = o.states
      st = K.states {
        key = key, keys = spec.keys or { key }, base = spec.base,
        hover = spec.hover, press = spec.press, onChange = spec.onChange,
      }
      local user = o.on or {}
      on = {
        CursorClick = user.CursorClick,
        CursorEnter = function(...) if user.CursorEnter then user.CursorEnter(...) end st:enter() end,
        CursorExit = function(...) if user.CursorExit then user.CursorExit(...) end st:leave() end,
        CursorDown = function(...) if user.CursorDown then user.CursorDown(...) end st:down() end,
        CursorUp = function(...) if user.CursorUp then user.CursorUp(...) end st:up() end,
      }
    end
    return {
      key = key, layer = o.layer or 'touch', tpl = o.tpl or 'hit', name = o.name or key,
      parentKey = o.parentKey, pos = { o.x or 0, o.y or 0 },
      size = { o.w or 100, o.h or 100 },
      cursor = st and { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
        or { 'CursorClick' },
      on = on, state = st,
    }
  end

  return K
end

return M

end)()

local SKV = (function()
--[[==========================================================================
  tetris/view_skill.lua —— 纳西妲技能区（展示行 + 圆形技能键）的**纯描述**（v6.37）
  ----------------------------------------------------------------------------
  为什么有它（用户 2026-11-27 裁决，上线版）：
    · 对局屏原来没有纳西妲的常驻展示，也没有放技能的入口——PC 只有键盘 Z（底部键位提示里还没写），
      手机屏幕上**没有任何放技能的按钮**（v5 的「技能1/技能2/换人」三颗键 11-02 起停在画布外）。
    · 样式照官方原版 E/Q：右下角圆形技能键，就绪发光 / 冷却暗圆 + 数字 / 释放中外圈倒计时；
      上方一行是她的展示行（对应官方右侧队伍列表的一行）。
    · 接管名条（fx.banner，棋盘下沿）在手机上会压住「缓降/锁定」⇒ 状态改进展示行，名卡不再出。

  两条真机限制决定了画法（不是效果图能看出来的）：
    ① 真机对 imageColor 的 A 通道不可靠（config.lua v5.42 实测）⇒ 发光不能叠半透明圆，
       用几圈**不透明预混色**的同心圆拼（颜色对着奶油底手工混，同 COL.btnEdge 的做法）。
    ② 图元只有圆 / 矩形 / 三角 / 四角星 / 五角星 / 圆环，填充只有直线方向 ⇒ 画不了时钟扇形，
       冷却改**外圈 12 格刻度环**：亮起的格数 = 已回复（冷却）或剩余（代打）的比例。

  契约：Lua 5.3；不 require 任何 tetris 模块；不 print；不调引擎；文案只从 opts / 注入的 copy 读。
  验证：lua5.3 tests-lua/view_skill_test.lua
==========================================================================]]

local M = {}

M.VERSION = 'v6.37-skill'

M.LAYER = { shape = 'hud', text = 'hud', hit = 'touch' }   -- 语义层号来自 view_layers

-- v6.58 徽记拟合表（.scratch/tetris/fit_runs2.py 生成，52×46 等宽格 + 纵向合并）
-- 每条 { 归一化中心x, 归一化中心y(+y 向上), 宽, 高 }，相对键心、键径 d
M.EMBR = {
  { -0.0288, 0.4891, 0.0192, 0.0217 },
  { 0.0288, 0.4891, 0.0192, 0.0217 },
  { -0.0385, 0.4674, 0.0385, 0.0217 },
  { 0.0385, 0.4674, 0.0385, 0.0217 },
  { -0.1250, 0.4457, 0.0192, 0.0217 },
  { -0.0481, 0.4457, 0.0577, 0.0217 },
  { 0.0481, 0.4457, 0.0577, 0.0217 },
  { 0.1154, 0.4457, 0.0385, 0.0217 },
  { -0.1442, 0.4239, 0.0577, 0.0217 },
  { -0.0385, 0.4130, 0.0385, 0.0435 },
  { 0.0481, 0.4239, 0.0962, 0.0217 },
  { 0.1346, 0.4239, 0.0385, 0.0217 },
  { -0.1635, 0.4022, 0.0577, 0.0217 },
  { -0.0962, 0.4022, 0.0385, 0.0217 },
  { 0.0192, 0.4022, 0.0385, 0.0217 },
  { 0.0962, 0.4022, 0.0385, 0.0217 },
  { 0.1538, 0.4022, 0.0385, 0.0217 },
  { -0.1731, 0.3804, 0.0769, 0.0217 },
  { -0.0865, 0.3804, 0.0577, 0.0217 },
  { 0.0000, 0.3804, 0.0769, 0.0217 },
  { 0.1250, 0.3804, 0.1346, 0.0217 },
  { -0.1346, 0.3587, 0.1538, 0.0217 },
  { -0.0096, 0.3587, 0.0577, 0.0217 },
  { 0.1250, 0.3587, 0.1731, 0.0217 },
  { -0.1346, 0.3370, 0.1923, 0.0217 },
  { 0.0000, 0.3370, 0.0385, 0.0217 },
  { 0.1346, 0.3370, 0.1923, 0.0217 },
  { -0.2115, 0.3152, 0.0769, 0.0217 },
  { 0.0481, 0.3152, 0.4038, 0.0217 },
  { -0.2308, 0.2935, 0.0769, 0.0217 },
  { -0.0865, 0.2935, 0.1731, 0.0217 },
  { 0.1442, 0.2935, 0.2500, 0.0217 },
  { -0.1538, 0.2717, 0.2692, 0.0217 },
  { 0.1442, 0.2717, 0.2885, 0.0217 },
  { -0.1635, 0.2500, 0.2885, 0.0217 },
  { 0.1058, 0.2500, 0.1731, 0.0217 },
  { 0.2596, 0.2500, 0.0962, 0.0217 },
  { -0.2788, 0.2283, 0.0962, 0.0217 },
  { -0.1154, 0.2283, 0.1923, 0.0217 },
  { 0.1538, 0.2283, 0.3077, 0.0217 },
  { -0.1827, 0.2065, 0.3269, 0.0217 },
  { 0.1731, 0.2065, 0.3462, 0.0217 },
  { -0.3077, 0.1848, 0.1154, 0.0217 },
  { -0.1250, 0.1848, 0.2115, 0.0217 },
  { 0.1154, 0.1848, 0.2308, 0.0217 },
  { 0.3077, 0.1739, 0.1154, 0.0435 },
  { -0.1923, 0.1630, 0.3462, 0.0217 },
  { 0.1250, 0.1630, 0.2115, 0.0217 },
  { -0.3269, 0.1413, 0.1154, 0.0217 },
  { -0.1250, 0.1413, 0.2500, 0.0217 },
  { 0.1346, 0.1413, 0.2308, 0.0217 },
  { 0.3269, 0.1304, 0.1154, 0.0435 },
  { -0.3462, 0.1087, 0.1154, 0.0435 },
  { -0.1538, 0.1196, 0.2308, 0.0217 },
  { 0.0000, 0.1196, 0.0385, 0.0217 },
  { 0.1442, 0.1196, 0.2115, 0.0217 },
  { -0.1442, 0.0978, 0.2500, 0.0217 },
  { 0.1442, 0.0978, 0.2500, 0.0217 },
  { 0.3462, 0.0978, 0.1154, 0.0217 },
  { -0.3942, 0.0761, 0.0577, 0.0217 },
  { -0.3269, 0.0761, 0.0385, 0.0217 },
  { -0.2500, 0.0761, 0.0769, 0.0217 },
  { -0.1346, 0.0761, 0.1154, 0.0217 },
  { -0.0481, 0.0761, 0.0192, 0.0217 },
  { 0.0288, 0.0652, 0.0192, 0.0435 },
  { 0.1154, 0.0761, 0.1154, 0.0217 },
  { 0.2404, 0.0761, 0.0577, 0.0217 },
  { 0.3173, 0.0761, 0.0577, 0.0217 },
  { 0.3846, 0.0761, 0.0385, 0.0217 },
  { -0.3654, 0.0543, 0.1154, 0.0217 },
  { -0.2692, 0.0543, 0.0385, 0.0217 },
  { -0.1442, 0.0543, 0.1346, 0.0217 },
  { -0.0385, 0.0543, 0.0385, 0.0217 },
  { 0.1154, 0.0543, 0.0769, 0.0217 },
  { 0.1923, 0.0543, 0.0385, 0.0217 },
  { 0.2692, 0.0543, 0.0385, 0.0217 },
  { 0.3173, 0.0543, 0.0192, 0.0217 },
  { 0.3558, 0.0543, 0.0192, 0.0217 },
  { 0.4038, 0.0543, 0.0385, 0.0217 },
  { -0.3750, 0.0326, 0.0577, 0.0217 },
  { -0.1731, 0.0326, 0.1538, 0.0217 },
  { -0.0673, 0.0326, 0.0192, 0.0217 },
  { -0.0288, 0.0217, 0.0192, 0.0435 },
  { 0.0673, 0.0326, 0.1346, 0.0217 },
  { 0.2019, 0.0326, 0.0962, 0.0217 },
  { 0.3654, 0.0326, 0.0769, 0.0217 },
  { -0.3846, 0.0109, 0.0385, 0.0217 },
  { -0.2981, 0.0109, 0.0192, 0.0217 },
  { -0.1923, 0.0109, 0.1154, 0.0217 },
  { -0.0769, 0.0109, 0.0385, 0.0217 },
  { 0.0481, 0.0000, 0.0962, 0.0435 },
  { 0.1923, 0.0109, 0.1154, 0.0217 },
  { 0.3365, 0.0109, 0.0192, 0.0217 },
  { 0.3846, 0.0109, 0.0385, 0.0217 },
  { -0.4327, -0.0109, 0.0192, 0.0217 },
  { -0.3942, -0.0109, 0.0192, 0.0217 },
  { -0.3558, -0.0109, 0.0192, 0.0217 },
  { -0.2788, -0.0109, 0.0577, 0.0217 },
  { -0.1923, -0.0109, 0.0769, 0.0217 },
  { -0.0865, -0.0109, 0.0192, 0.0217 },
  { -0.0385, -0.0109, 0.0385, 0.0217 },
  { 0.1923, -0.0109, 0.0769, 0.0217 },
  { 0.2692, -0.0109, 0.0385, 0.0217 },
  { 0.3846, -0.0109, 0.1154, 0.0217 },
  { -0.4231, -0.0326, 0.0385, 0.0217 },
  { -0.3654, -0.0326, 0.0385, 0.0217 },
  { -0.2500, -0.0326, 0.0769, 0.0217 },
  { -0.1538, -0.0326, 0.0385, 0.0217 },
  { -0.0481, -0.0326, 0.0577, 0.0217 },
  { 0.0481, -0.0326, 0.0577, 0.0217 },
  { 0.1538, -0.0326, 0.0385, 0.0217 },
  { 0.2500, -0.0326, 0.0769, 0.0217 },
  { 0.3558, -0.0326, 0.0192, 0.0217 },
  { 0.4231, -0.0435, 0.0385, 0.0435 },
  { -0.4038, -0.0652, 0.0769, 0.0435 },
  { -0.2212, -0.0543, 0.1346, 0.0217 },
  { -0.0673, -0.0761, 0.0577, 0.0652 },
  { 0.0673, -0.0761, 0.0577, 0.0652 },
  { 0.2115, -0.0543, 0.1154, 0.0217 },
  { 0.3654, -0.0543, 0.0385, 0.0217 },
  { -0.3173, -0.0761, 0.0577, 0.0217 },
  { -0.2115, -0.0761, 0.1154, 0.0217 },
  { 0.2019, -0.0761, 0.0962, 0.0217 },
  { 0.4038, -0.0870, 0.0769, 0.0435 },
  { -0.3365, -0.0978, 0.2115, 0.0217 },
  { -0.1635, -0.0978, 0.0577, 0.0217 },
  { 0.1538, -0.0978, 0.0385, 0.0217 },
  { 0.2885, -0.0978, 0.1154, 0.0217 },
  { -0.4327, -0.1304, 0.0192, 0.0435 },
  { -0.3269, -0.1196, 0.1538, 0.0217 },
  { -0.1154, -0.1196, 0.1538, 0.0217 },
  { 0.0769, -0.1196, 0.1923, 0.0217 },
  { 0.3077, -0.1196, 0.1538, 0.0217 },
  { 0.4231, -0.1196, 0.0385, 0.0217 },
  { -0.3750, -0.1413, 0.0577, 0.0217 },
  { -0.2596, -0.1413, 0.0577, 0.0217 },
  { 0.0000, -0.1413, 0.3846, 0.0217 },
  { 0.2500, -0.1413, 0.0769, 0.0217 },
  { 0.3846, -0.1413, 0.1154, 0.0217 },
  { -0.4038, -0.1630, 0.0769, 0.0217 },
  { -0.3269, -0.1630, 0.0385, 0.0217 },
  { -0.2115, -0.1630, 0.1154, 0.0217 },
  { -0.0096, -0.1630, 0.1346, 0.0217 },
  { 0.2019, -0.1630, 0.0962, 0.0217 },
  { 0.3077, -0.1630, 0.0385, 0.0217 },
  { 0.4038, -0.1630, 0.0769, 0.0217 },
  { -0.4135, -0.1848, 0.0577, 0.0217 },
  { -0.3077, -0.1848, 0.0769, 0.0217 },
  { -0.2115, -0.1848, 0.0769, 0.0217 },
  { 0.0000, -0.1848, 0.0769, 0.0217 },
  { 0.2115, -0.1848, 0.0769, 0.0217 },
  { 0.3077, -0.1848, 0.0769, 0.0217 },
  { 0.4038, -0.1848, 0.0385, 0.0217 },
  { -0.4135, -0.2065, 0.0192, 0.0217 },
  { -0.3558, -0.2065, 0.0192, 0.0217 },
  { -0.2788, -0.2065, 0.0192, 0.0217 },
  { -0.2115, -0.2065, 0.0385, 0.0217 },
  { 0.2115, -0.2065, 0.0385, 0.0217 },
  { 0.2596, -0.2065, 0.0192, 0.0217 },
  { 0.4135, -0.2065, 0.0192, 0.0217 },
  { -0.3942, -0.2717, 0.0192, 0.0217 },
  { 0.3942, -0.2717, 0.0192, 0.0217 },
  { -0.3942, -0.3152, 0.0577, 0.0652 },
  { 0.3942, -0.3152, 0.0577, 0.0652 },
  { -0.3846, -0.3587, 0.1538, 0.0217 },
  { 0.3942, -0.3587, 0.1346, 0.0217 },
  { -0.3942, -0.3804, 0.2115, 0.0217 },
  { 0.3942, -0.3804, 0.2115, 0.0217 },
  { -0.3942, -0.4022, 0.1731, 0.0217 },
  { 0.3942, -0.4022, 0.1731, 0.0217 },
  { -0.3942, -0.4457, 0.0577, 0.0652 },
  { 0.3942, -0.4457, 0.0577, 0.0652 },
  { -0.3942, -0.4891, 0.0192, 0.0217 },
  { 0.3942, -0.4891, 0.0192, 0.0217 },
}
M.EMBH = {
  { -0.1196, 0.4024, 0.0217, 0.0488 },
  { -0.0761, 0.4146, 0.0217, 0.0244 },
  { -0.0543, 0.3780, 0.0217, 0.0488 },
  { 0.0543, 0.3902, 0.0217, 0.0244 },
  { 0.1196, 0.3902, 0.0217, 0.0244 },
  { -0.1413, 0.3537, 0.0217, 0.0488 },
  { 0.0435, 0.3659, 0.0435, 0.0244 },
  { 0.1304, 0.3659, 0.0435, 0.0244 },
  { -0.0326, 0.3171, 0.0217, 0.0732 },
  { 0.0326, 0.3415, 0.0217, 0.0244 },
  { 0.1413, 0.3415, 0.0217, 0.0244 },
  { -0.1630, 0.3171, 0.0217, 0.0244 },
  { 0.1630, 0.3171, 0.0217, 0.0244 },
  { -0.1848, 0.2927, 0.0217, 0.0244 },
  { 0.1848, 0.2683, 0.0217, 0.0244 },
  { -0.2065, 0.2439, 0.0217, 0.0244 },
  { 0.2065, 0.2439, 0.0217, 0.0244 },
  { -0.2283, 0.2073, 0.0217, 0.0488 },
  { 0.2283, 0.2073, 0.0217, 0.0488 },
  { -0.2500, 0.1585, 0.0217, 0.0488 },
  { 0.2500, 0.1585, 0.0217, 0.0488 },
  { -0.2717, 0.1098, 0.0217, 0.0488 },
  { 0.2717, 0.0976, 0.0217, 0.0732 },
  { 0.1848, 0.0976, 0.0217, 0.0244 },
  { -0.3696, 0.0732, 0.0435, 0.0244 },
  { -0.2935, 0.0732, 0.0217, 0.0244 },
  { -0.1957, 0.0732, 0.0435, 0.0244 },
  { 0.1957, 0.0732, 0.0435, 0.0244 },
  { 0.3587, 0.0732, 0.0217, 0.0244 },
  { -0.2391, 0.0488, 0.0435, 0.0244 },
  { -0.1739, 0.0488, 0.0435, 0.0244 },
  { -0.0652, 0.0488, 0.0435, 0.0244 },
  { 0.0652, 0.0366, 0.0435, 0.0488 },
  { 0.1630, 0.0488, 0.0217, 0.0244 },
  { 0.2283, 0.0488, 0.0652, 0.0244 },
  { -0.1630, 0.0244, 0.0217, 0.0244 },
  { -0.3587, 0.0000, 0.0217, 0.0244 },
  { -0.2500, 0.0000, 0.0217, 0.0244 },
  { 0.2391, 0.0000, 0.0435, 0.0244 },
  { -0.3804, -0.0244, 0.0217, 0.0244 },
  { -0.0978, -0.0244, 0.0217, 0.0244 },
  { 0.0109, -0.0610, 0.0217, 0.0488 },
  { 0.0326, -0.1220, 0.0217, 0.0244 },
}

-- v6.58 徽记拟合表（.scratch/tetris/fit_runs2.py 生成，52×46 等宽格 + 纵向合并）
-- 每条 { 归一化中心x, 归一化中心y(+y 向上), 宽, 高 }，相对键心、键径 d
M.EMBR = {
  { -0.0517, 0.4706, 0.0345, 0.0196 },
  { 0.0345, 0.4706, 0.0345, 0.0196 },
  { -0.1207, 0.4510, 0.0345, 0.0196 },
  { -0.0603, 0.4510, 0.0517, 0.0196 },
  { 0.0431, 0.4510, 0.0517, 0.0196 },
  { 0.1207, 0.4510, 0.0345, 0.0196 },
  { -0.1379, 0.4314, 0.0345, 0.0196 },
  { -0.0517, 0.4314, 0.0690, 0.0196 },
  { 0.0517, 0.4314, 0.0690, 0.0196 },
  { 0.1293, 0.4314, 0.0517, 0.0196 },
  { -0.1466, 0.4118, 0.0517, 0.0196 },
  { -0.0345, 0.4020, 0.0345, 0.0392 },
  { 0.0259, 0.4118, 0.0517, 0.0196 },
  { 0.0862, 0.4118, 0.0345, 0.0196 },
  { 0.1379, 0.4118, 0.0345, 0.0196 },
  { -0.1638, 0.3922, 0.0517, 0.0196 },
  { -0.0948, 0.3922, 0.0517, 0.0196 },
  { 0.0172, 0.3922, 0.0345, 0.0196 },
  { 0.0862, 0.3922, 0.0690, 0.0196 },
  { 0.1638, 0.3922, 0.0517, 0.0196 },
  { -0.1724, 0.3725, 0.0690, 0.0196 },
  { -0.0862, 0.3725, 0.0690, 0.0196 },
  { 0.0000, 0.3627, 0.0690, 0.0392 },
  { 0.1293, 0.3725, 0.1552, 0.0196 },
  { -0.1379, 0.3529, 0.1724, 0.0196 },
  { 0.1379, 0.3529, 0.1724, 0.0196 },
  { -0.1121, 0.3333, 0.2586, 0.0196 },
  { 0.1379, 0.3333, 0.2069, 0.0196 },
  { -0.2155, 0.3137, 0.0862, 0.0196 },
  { -0.0690, 0.3137, 0.1724, 0.0196 },
  { 0.1466, 0.3137, 0.2241, 0.0196 },
  { -0.2328, 0.2941, 0.0862, 0.0196 },
  { -0.1034, 0.2941, 0.1379, 0.0196 },
  { -0.0086, 0.2843, 0.0172, 0.0392 },
  { 0.1552, 0.2941, 0.2414, 0.0196 },
  { -0.1638, 0.2745, 0.2586, 0.0196 },
  { 0.0948, 0.2745, 0.1552, 0.0196 },
  { 0.2414, 0.2745, 0.1034, 0.0196 },
  { -0.2672, 0.2549, 0.0862, 0.0196 },
  { -0.1121, 0.2451, 0.1897, 0.0392 },
  { 0.1034, 0.2549, 0.1724, 0.0196 },
  { 0.2500, 0.2549, 0.0862, 0.0196 },
  { -0.2759, 0.2353, 0.1034, 0.0196 },
  { 0.1034, 0.2255, 0.2069, 0.0392 },
  { 0.2672, 0.2353, 0.0862, 0.0196 },
  { -0.2845, 0.2157, 0.0862, 0.0196 },
  { -0.1207, 0.2059, 0.2069, 0.0392 },
  { 0.2759, 0.2157, 0.1034, 0.0196 },
  { -0.2931, 0.1961, 0.1034, 0.0196 },
  { 0.1121, 0.1961, 0.2241, 0.0196 },
  { 0.2931, 0.1961, 0.1034, 0.0196 },
  { -0.3103, 0.1765, 0.1034, 0.0196 },
  { -0.1293, 0.1765, 0.2241, 0.0196 },
  { 0.1897, 0.1765, 0.3448, 0.0196 },
  { -0.3190, 0.1569, 0.1207, 0.0196 },
  { -0.1379, 0.1569, 0.2069, 0.0196 },
  { 0.1293, 0.1569, 0.2241, 0.0196 },
  { 0.3103, 0.1569, 0.1034, 0.0196 },
  { -0.3362, 0.1373, 0.1207, 0.0196 },
  { -0.1466, 0.1373, 0.2241, 0.0196 },
  { 0.0000, 0.1373, 0.0345, 0.0196 },
  { 0.2069, 0.1373, 0.3448, 0.0196 },
  { -0.2069, 0.1176, 0.3793, 0.0196 },
  { 0.0086, 0.1176, 0.0172, 0.0196 },
  { 0.1466, 0.1176, 0.2241, 0.0196 },
  { 0.3362, 0.1176, 0.1207, 0.0196 },
  { -0.3534, 0.0980, 0.1207, 0.0196 },
  { -0.1638, 0.0980, 0.2241, 0.0196 },
  { 0.0259, 0.0980, 0.0172, 0.0196 },
  { 0.2241, 0.0980, 0.3448, 0.0196 },
  { -0.3879, 0.0784, 0.0517, 0.0196 },
  { -0.3190, 0.0784, 0.0517, 0.0196 },
  { -0.2414, 0.0784, 0.0690, 0.0196 },
  { -0.1293, 0.0784, 0.1207, 0.0196 },
  { -0.0431, 0.0686, 0.0172, 0.0392 },
  { 0.0948, 0.0784, 0.1552, 0.0196 },
  { 0.2414, 0.0784, 0.0690, 0.0196 },
  { 0.3190, 0.0784, 0.0517, 0.0196 },
  { 0.3879, 0.0784, 0.0517, 0.0196 },
  { -0.4052, 0.0588, 0.0172, 0.0196 },
  { -0.3448, 0.0588, 0.0690, 0.0196 },
  { -0.2759, 0.0588, 0.0345, 0.0196 },
  { -0.2069, 0.0588, 0.0345, 0.0196 },
  { -0.1293, 0.0588, 0.0862, 0.0196 },
  { 0.0345, 0.0588, 0.0345, 0.0196 },
  { 0.1121, 0.0588, 0.0862, 0.0196 },
  { 0.1983, 0.0588, 0.0172, 0.0196 },
  { 0.2586, 0.0588, 0.0345, 0.0196 },
  { 0.3103, 0.0588, 0.0345, 0.0196 },
  { 0.3534, 0.0588, 0.0172, 0.0196 },
  { 0.4052, 0.0588, 0.0172, 0.0196 },
  { -0.4224, 0.0392, 0.0172, 0.0196 },
  { -0.3707, 0.0392, 0.0517, 0.0196 },
  { -0.1983, 0.0392, 0.0517, 0.0196 },
  { -0.1207, 0.0392, 0.0690, 0.0196 },
  { -0.0345, 0.0392, 0.0345, 0.0196 },
  { 0.0259, 0.0392, 0.0172, 0.0196 },
  { 0.1034, 0.0392, 0.0690, 0.0196 },
  { 0.1983, 0.0392, 0.0517, 0.0196 },
  { 0.3190, 0.0392, 0.0172, 0.0196 },
  { 0.3621, 0.0392, 0.0345, 0.0196 },
  { -0.3793, 0.0196, 0.0690, 0.0196 },
  { -0.2069, 0.0196, 0.1034, 0.0196 },
  { -0.1207, 0.0196, 0.0345, 0.0196 },
  { -0.0517, 0.0196, 0.0690, 0.0196 },
  { 0.0172, 0.0196, 0.0345, 0.0196 },
  { 0.0862, 0.0196, 0.0690, 0.0196 },
  { 0.1983, 0.0196, 0.1207, 0.0196 },
  { 0.3793, 0.0196, 0.0690, 0.0196 },
  { -0.4052, 0.0000, 0.0517, 0.0196 },
  { -0.3534, 0.0000, 0.0172, 0.0196 },
  { -0.2759, 0.0000, 0.0345, 0.0196 },
  { -0.1983, 0.0000, 0.0862, 0.0196 },
  { -0.0603, 0.0000, 0.0862, 0.0196 },
  { 0.0431, 0.0000, 0.0862, 0.0196 },
  { 0.1897, 0.0000, 0.0690, 0.0196 },
  { 0.2672, 0.0000, 0.0517, 0.0196 },
  { 0.3362, 0.0000, 0.0172, 0.0196 },
  { 0.3793, 0.0000, 0.0345, 0.0196 },
  { 0.4224, -0.0196, 0.0172, 0.0588 },
  { -0.4224, -0.0294, 0.0172, 0.0392 },
  { -0.3621, -0.0294, 0.0345, 0.0392 },
  { -0.2672, -0.0196, 0.0517, 0.0196 },
  { -0.2069, -0.0196, 0.0345, 0.0196 },
  { -0.1466, -0.0196, 0.0172, 0.0196 },
  { -0.0517, -0.0196, 0.0345, 0.0196 },
  { 0.0517, -0.0294, 0.0690, 0.0392 },
  { 0.1466, -0.0196, 0.0172, 0.0196 },
  { 0.2414, -0.0196, 0.1034, 0.0196 },
  { 0.3534, -0.0196, 0.0172, 0.0196 },
  { 0.3879, -0.0196, 0.0172, 0.0196 },
  { -0.2500, -0.0392, 0.0862, 0.0196 },
  { -0.1724, -0.0392, 0.0345, 0.0196 },
  { -0.0603, -0.0392, 0.0517, 0.0196 },
  { 0.2069, -0.0392, 0.1379, 0.0196 },
  { 0.3621, -0.0490, 0.0345, 0.0392 },
  { -0.4310, -0.0588, 0.0345, 0.0196 },
  { -0.3793, -0.0588, 0.0345, 0.0196 },
  { -0.2155, -0.0686, 0.1207, 0.0392 },
  { -0.0776, -0.0784, 0.0517, 0.0588 },
  { 0.0603, -0.0588, 0.0517, 0.0196 },
  { 0.2155, -0.0588, 0.1207, 0.0196 },
  { 0.4138, -0.0588, 0.0345, 0.0196 },
  { -0.4138, -0.0882, 0.0690, 0.0392 },
  { -0.3190, -0.0784, 0.0517, 0.0196 },
  { 0.0776, -0.0882, 0.0517, 0.0392 },
  { 0.2069, -0.0784, 0.1034, 0.0196 },
  { 0.3966, -0.0882, 0.0690, 0.0392 },
  { -0.2931, -0.0980, 0.1379, 0.0196 },
  { -0.1638, -0.0980, 0.0517, 0.0196 },
  { 0.1552, -0.0980, 0.0345, 0.0196 },
  { 0.2845, -0.0980, 0.1207, 0.0196 },
  { -0.4310, -0.1275, 0.0345, 0.0392 },
  { -0.3190, -0.1176, 0.1552, 0.0196 },
  { -0.1034, -0.1176, 0.1379, 0.0196 },
  { 0.0000, -0.1176, 0.0345, 0.0196 },
  { 0.1034, -0.1176, 0.1379, 0.0196 },
  { 0.3103, -0.1176, 0.1379, 0.0196 },
  { 0.4224, -0.1275, 0.0172, 0.0392 },
  { -0.3707, -0.1373, 0.0517, 0.0196 },
  { -0.2586, -0.1373, 0.0690, 0.0196 },
  { 0.0000, -0.1373, 0.3793, 0.0196 },
  { 0.2586, -0.1373, 0.0690, 0.0196 },
  { 0.3621, -0.1373, 0.0690, 0.0196 },
  { -0.4052, -0.1569, 0.0862, 0.0196 },
  { -0.3190, -0.1569, 0.0172, 0.0196 },
  { -0.2500, -0.1569, 0.0517, 0.0196 },
  { -0.1810, -0.1569, 0.0517, 0.0196 },
  { 0.0000, -0.1569, 0.1379, 0.0196 },
  { 0.2069, -0.1569, 0.1034, 0.0196 },
  { 0.3103, -0.1569, 0.0345, 0.0196 },
  { 0.3966, -0.1569, 0.0690, 0.0196 },
  { -0.4052, -0.1765, 0.0517, 0.0196 },
  { -0.3103, -0.1765, 0.0690, 0.0196 },
  { -0.2069, -0.1765, 0.1034, 0.0196 },
  { 0.0000, -0.1765, 0.1034, 0.0196 },
  { 0.1983, -0.1765, 0.0862, 0.0196 },
  { 0.3103, -0.1765, 0.0690, 0.0196 },
  { 0.4052, -0.1765, 0.0517, 0.0196 },
  { -0.4138, -0.1961, 0.0345, 0.0196 },
  { -0.3534, -0.1961, 0.0172, 0.0196 },
  { -0.2845, -0.1961, 0.0172, 0.0196 },
  { -0.2155, -0.1961, 0.0517, 0.0196 },
  { 0.0000, -0.1961, 0.0345, 0.0196 },
  { 0.1983, -0.1961, 0.0517, 0.0196 },
  { 0.2759, -0.1961, 0.0345, 0.0196 },
  { 0.4052, -0.2059, 0.0172, 0.0392 },
  { -0.3621, -0.2157, 0.0345, 0.0196 },
  { -0.2155, -0.2157, 0.0172, 0.0196 },
  { 0.2155, -0.2157, 0.0172, 0.0196 },
  { 0.2672, -0.2157, 0.0172, 0.0196 },
  { 0.3534, -0.2157, 0.0172, 0.0196 },
  { -0.3707, -0.2451, 0.0172, 0.0392 },
  { -0.3966, -0.3039, 0.0345, 0.0784 },
  { 0.3966, -0.2843, 0.0345, 0.0392 },
  { 0.3879, -0.3333, 0.0517, 0.0588 },
  { -0.3879, -0.3529, 0.0517, 0.0196 },
  { -0.3879, -0.3725, 0.1897, 0.0196 },
  { 0.3879, -0.3725, 0.1897, 0.0196 },
  { -0.3966, -0.3922, 0.2069, 0.0196 },
  { 0.3966, -0.3922, 0.2069, 0.0196 },
  { -0.4483, -0.4118, 0.0345, 0.0196 },
  { -0.3966, -0.4118, 0.0345, 0.0196 },
  { 0.3879, -0.4118, 0.0517, 0.0196 },
  { -0.3879, -0.4510, 0.0517, 0.0588 },
  { 0.3966, -0.4608, 0.0345, 0.0784 },
  { -0.3879, -0.4902, 0.0172, 0.0196 },
}
M.EMBH = {
  { -0.1121, 0.4314, 0.0172, 0.0196 },
  { -0.0776, 0.4118, 0.0172, 0.0196 },
  { 0.0603, 0.4118, 0.0172, 0.0196 },
  { 0.1121, 0.4118, 0.0172, 0.0196 },
  { -0.1293, 0.3824, 0.0172, 0.0392 },
  { -0.0603, 0.3922, 0.0172, 0.0196 },
  { 0.0431, 0.3725, 0.0172, 0.0588 },
  { 0.1293, 0.3922, 0.0172, 0.0196 },
  { -0.0431, 0.3627, 0.0172, 0.0392 },
  { 0.0259, 0.3235, 0.0172, 0.0392 },
  { -0.1638, 0.3137, 0.0172, 0.0196 },
  { -0.1810, 0.2941, 0.0172, 0.0196 },
  { -0.0259, 0.2843, 0.0172, 0.0392 },
  { 0.0172, 0.2941, 0.0345, 0.0196 },
  { 0.0086, 0.2647, 0.0172, 0.0392 },
  { 0.1810, 0.2745, 0.0172, 0.0196 },
  { -0.2155, 0.2451, 0.0172, 0.0392 },
  { 0.1983, 0.2549, 0.0172, 0.0196 },
  { 0.2155, 0.2255, 0.0172, 0.0392 },
  { -0.2328, 0.2059, 0.0172, 0.0392 },
  { 0.2328, 0.1961, 0.0172, 0.0196 },
  { -0.2500, 0.1667, 0.0172, 0.0392 },
  { 0.0086, 0.1667, 0.0172, 0.0392 },
  { -0.0259, 0.1471, 0.0172, 0.0392 },
  { 0.2500, 0.1569, 0.0172, 0.0196 },
  { -0.2672, 0.1373, 0.0172, 0.0196 },
  { 0.0259, 0.1275, 0.0172, 0.0392 },
  { 0.2672, 0.1176, 0.0172, 0.0196 },
  { -0.2845, 0.0882, 0.0172, 0.0392 },
  { -0.0259, 0.0784, 0.0172, 0.0588 },
  { 0.0431, 0.0980, 0.0172, 0.0196 },
  { -0.3534, 0.0784, 0.0172, 0.0196 },
  { -0.1983, 0.0784, 0.0172, 0.0196 },
  { -0.0603, 0.0784, 0.0172, 0.0196 },
  { 0.0086, 0.0686, 0.0172, 0.0392 },
  { 0.1897, 0.0784, 0.0345, 0.0196 },
  { 0.3534, 0.0784, 0.0172, 0.0196 },
  { -0.3879, 0.0588, 0.0172, 0.0196 },
  { -0.2414, 0.0588, 0.0345, 0.0196 },
  { -0.1810, 0.0588, 0.0172, 0.0196 },
  { -0.0690, 0.0490, 0.0345, 0.0392 },
  { 0.0603, 0.0588, 0.0172, 0.0196 },
  { 0.1724, 0.0588, 0.0345, 0.0196 },
  { 0.2241, 0.0588, 0.0345, 0.0196 },
  { 0.2845, 0.0588, 0.0172, 0.0196 },
  { 0.3362, 0.0490, 0.0172, 0.0392 },
  { 0.3793, 0.0588, 0.0345, 0.0196 },
  { -0.4052, 0.0392, 0.0172, 0.0196 },
  { -0.1638, 0.0392, 0.0172, 0.0196 },
  { 0.0517, 0.0392, 0.0345, 0.0196 },
  { 0.1552, 0.0392, 0.0345, 0.0196 },
  { 0.2672, 0.0392, 0.0172, 0.0196 },
  { -0.1466, 0.0098, 0.0172, 0.0392 },
  { -0.0948, 0.0196, 0.0172, 0.0196 },
  { 0.0431, 0.0196, 0.0172, 0.0196 },
  { -0.3707, 0.0000, 0.0172, 0.0196 },
  { -0.2500, 0.0000, 0.0172, 0.0196 },
  { 0.2328, 0.0000, 0.0172, 0.0196 },
  { 0.3534, 0.0000, 0.0172, 0.0196 },
  { 0.4052, -0.0098, 0.0172, 0.0392 },
  { -0.3966, -0.0294, 0.0345, 0.0392 },
  { -0.2328, -0.0196, 0.0172, 0.0196 },
  { -0.1724, -0.0196, 0.0345, 0.0196 },
  { -0.0948, -0.0196, 0.0172, 0.0196 },
  { 0.0948, -0.0294, 0.0172, 0.0392 },
  { 0.1724, -0.0196, 0.0345, 0.0196 },
  { 0.3707, -0.0196, 0.0172, 0.0196 },
  { -0.1983, -0.0392, 0.0172, 0.0196 },
  { 0.3966, -0.0392, 0.0345, 0.0196 },
  { -0.4052, -0.0588, 0.0172, 0.0196 },
  { -0.1466, -0.0686, 0.0172, 0.0392 },
  { 0.3879, -0.0588, 0.0172, 0.0196 },
  { -0.3621, -0.0784, 0.0345, 0.0196 },
  { -0.2845, -0.0784, 0.0172, 0.0196 },
  { 0.1466, -0.0784, 0.0172, 0.0196 },
  { -0.3707, -0.0980, 0.0172, 0.0196 },
  { -0.1983, -0.0980, 0.0172, 0.0196 },
  { 0.1983, -0.0980, 0.0517, 0.0196 },
  { 0.3534, -0.0980, 0.0172, 0.0196 },
  { -0.4052, -0.1275, 0.0172, 0.0392 },
  { -0.2069, -0.1275, 0.0345, 0.0392 },
  { 0.2069, -0.1275, 0.0345, 0.0392 },
  { 0.3966, -0.1176, 0.0345, 0.0196 },
  { -0.3190, -0.1373, 0.0517, 0.0196 },
  { 0.3103, -0.1373, 0.0345, 0.0196 },
  { 0.4052, -0.1373, 0.0172, 0.0196 },
  { -0.3448, -0.1569, 0.0345, 0.0196 },
  { -0.2931, -0.1569, 0.0345, 0.0196 },
  { 0.2759, -0.1569, 0.0345, 0.0196 },
  { 0.3448, -0.1569, 0.0345, 0.0196 },
  { -0.3621, -0.1765, 0.0345, 0.0196 },
  { 0.2672, -0.1765, 0.0172, 0.0196 },
  { 0.3534, -0.1765, 0.0172, 0.0196 },
  { -0.3707, -0.1961, 0.0172, 0.0196 },
  { 0.3879, -0.2157, 0.0172, 0.0196 },
}
M.TICKS = 16                                                -- 保留：旧刻度格数（v6.50 三轮起外圈改用 M.DOTS 圆点）
M.DOTS = 20                                                 -- 外圈进度圆点颗数（照素材 图⑥ 的圆环；实测 20 颗 ⌀5k 在 ⌀88 键上刚好连成环）

local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
M.C = C

-- 不透明预混：c1 向 c2 混 k（真机半透明不可靠 ⇒ 发光/蒙层一律用它算出不透明色）
local function mix(c1, c2, k)
  local function ch(sh) return math.floor((c1 // sh) % 256 + ((c2 // sh) % 256 - (c1 // sh) % 256) * k + 0.5) end
  return C(255, ch(65536), ch(256), ch(1))
end
M.mix = mix

-- 配色：草绿三档取自 copy.ROLES.nahida（color / color2），其余为本模块自己的界面色
M.COLOR = {
  green = C(255, 127, 207, 106), greenL = C(255, 150, 226, 104), greenD = C(255, 78, 154, 60),
  ink = C(255, 62, 126, 47),
  dark = C(255, 34, 46, 60),                                      -- 官方冷却态的暗底
  white = C(255, 255, 255, 255), cream = C(255, 255, 253, 246),
  bg = C(255, 250, 252, 250),                                     -- 右下角背景近似色（发光预混的底）
  text = C(255, 46, 78, 99), sub = C(255, 65, 85, 97), dim = C(255, 82, 97, 107),
  track = C(255, 44, 56, 72), chip = C(255, 226, 250, 180), badge = C(255, 40, 50, 66),
}
-- v6.57（用户 2026-11-30 反馈①）：外圈颜色提成模块常量，轨道/亮弧成对。
-- 旧值 take 轨道 (226,214,208) 与亮弧 (236,186,232) 几乎同色 ⇒ 0% 和 100% 看起来一样，
-- 用户说的"进度条没动"有一半是这个：环只剩一团粉。轨道压暗后，能量涨了才一眼可见。
M.RING_ON = {
  take = C(255, 236, 186, 232), cd = C(255, 150, 236, 150),
  chg = C(255, 92, 196, 112), ready = C(255, 255, 255, 255),
}
M.RING_OFF = {
  take = C(255, 120, 96, 140), cd = C(255, 30, 48, 18),
  chg = C(255, 58, 74, 44), ready = C(255, 210, 224, 214),
}

-- 三态键面色：normal / hover（升温）/ press（压深），按技能状态分三套


-- v6.50：原版 Q 徽记的**图元拟合数据**（.scratch/tetris/icon5-4x.png 官方图标 4x → 18x15 网格 → 横向合并）
-- 每行 {x, y, w}：x/y 为徽记框内归一化坐标（-0.5..0.5 / 0.5..-0.5），w 为宽度占比；行高 = 1/15。
M.EMB = {
  { -0.1458, 0.2368, 0.0417, 0.4211 },
  { 0.0000, 0.2895, 0.1667, 0.3158 },
  { 0.1458, 0.2368, 0.0417, 0.4211 },
  { -0.1875, 0.1579, 0.0417, 0.4737 },
  { -0.1042, 0.2105, 0.0417, 0.3684 },
  { 0.1042, 0.2105, 0.0417, 0.3684 },
  { 0.1875, 0.1579, 0.0417, 0.4737 },
  { -0.2292, 0.1316, 0.0417, 0.4211 },
  { 0.2292, 0.1316, 0.0417, 0.4211 },
  { -0.2708, 0.0526, 0.0417, 0.4737 },
  { 0.2708, 0.1842, 0.0417, 0.2105 },
  { -0.3125, 0.1579, 0.0417, 0.1579 },
  { 0.3125, 0.1579, 0.0417, 0.1579 },
  { -0.3542, 0.1316, 0.0417, 0.1053 },
  { 0.3542, 0.1316, 0.0417, 0.1053 },
  { -0.3958, -0.0263, 0.0417, 0.3158 },
  { -0.0625, 0.1053, 0.0417, 0.0526 },
  { 0.0625, 0.1053, 0.0417, 0.0526 },
  { 0.3958, -0.0263, 0.0417, 0.3158 },
  { 0.0208, 0.0263, 0.0417, 0.1053 },
  { -0.3542, 0.0000, 0.0417, 0.0526 },
  { -0.0417, 0.0000, 0.0833, 0.0526 },
  { 0.0625, -0.0789, 0.0417, 0.2105 },
  { 0.2708, -0.0789, 0.0417, 0.2105 },
  { 0.3542, -0.0789, 0.0417, 0.2105 },
  { -0.4375, -0.1053, 0.0417, 0.1579 },
  { -0.0625, -0.1053, 0.0417, 0.1579 },
  { 0.4375, -0.0789, 0.0417, 0.1053 },
  { -0.3333, -0.1053, 0.0833, 0.0526 },
  { -0.1250, -0.1053, 0.0833, 0.0526 },
  { 0.1250, -0.1053, 0.0833, 0.0526 },
  { 0.3125, -0.1053, 0.0417, 0.0526 },
  { -0.1875, -0.1579, 0.1250, 0.0526 },
  { 0.0000, -0.1579, 0.0833, 0.0526 },
  { 0.1875, -0.1579, 0.1250, 0.0526 },
  { -0.3958, -0.3947, 0.0417, 0.2105 },
  { 0.3958, -0.3947, 0.0417, 0.2105 },
  { -0.4583, -0.3684, 0.0833, 0.0526 },
  { -0.3333, -0.3684, 0.0833, 0.0526 },
  { 0.3333, -0.3684, 0.0833, 0.0526 },
  { 0.4583, -0.3684, 0.0833, 0.0526 },
}
M.EMB_COLS, M.EMB_ROWS = 24, 19

-- 原版拱窗/门洞的取色（比盘面更亮的绿）：同样来自 18x15 网格，只取「夹在奶油之间」的格子
M.EMB_WIN = {}

-- 官方 Q 图标（icon5-4x.png）的**四叉树拟合**：128×113 采样、自适应分块、最小块 8 格，
-- 共 101 块。坐标是归一化值：x∈[-0.5,0.5]（键心为 0，+y 向上）、w/h 为占比。
-- 生成脚本 .scratch/tetris/fit_quad.py；要改精度就改那里的 N / MIN 再重跑。

-- 官方 Q 图标（icon5-4x.png）的**四叉树拟合**：128×113 采样、自适应分块、最小块 8 格，
-- 共 610 块。坐标是归一化值：x∈[-0.5,0.5]（键心为 0，+y 向上）、w/h 为占比。
-- 生成脚本 .scratch/tetris/fit_quad.py；要改精度就改那里的 N / MIN 再重跑。

-- 官方 Q 图标（icon5-4x.png）的**四叉树拟合**：128×113 采样、自适应分块、最小块 8 格，
-- 共 101 块。坐标是归一化值：x∈[-0.5,0.5]（键心为 0，+y 向上）、w/h 为占比。
-- 生成脚本 .scratch/tetris/fit_quad.py；要改精度就改那里的 N / MIN 再重跑。
M.EMBQ = {
  { -0.1562, 0.4071, 0.0625, 0.0619 },
  { -0.0312, 0.4071, 0.0625, 0.0619 },
  { -0.2188, 0.3451, 0.0625, 0.0619 },
  { -0.1562, 0.3451, 0.0625, 0.0619 },
  { -0.2188, 0.2832, 0.0625, 0.0619 },
  { -0.1562, 0.2832, 0.0625, 0.0619 },
  { -0.0938, 0.3451, 0.0625, 0.0619 },
  { -0.0312, 0.3451, 0.0625, 0.0619 },
  { -0.0938, 0.2832, 0.0625, 0.0619 },
  { -0.0312, 0.2832, 0.0625, 0.0619 },
  { -0.2812, 0.2212, 0.0625, 0.0619 },
  { -0.3438, 0.1593, 0.0625, 0.0619 },
  { -0.2812, 0.1593, 0.0625, 0.0619 },
  { -0.3438, 0.0973, 0.0625, 0.0619 },
  { -0.2812, 0.0973, 0.0625, 0.0619 },
  { -0.2188, 0.2212, 0.0625, 0.0619 },
  { -0.1562, 0.2212, 0.0625, 0.0619 },
  { -0.2188, 0.1593, 0.0625, 0.0619 },
  { -0.1562, 0.1593, 0.0625, 0.0619 },
  { -0.0938, 0.2212, 0.0625, 0.0619 },
  { -0.0312, 0.2212, 0.0625, 0.0619 },
  { -0.0938, 0.1593, 0.0625, 0.0619 },
  { -0.0312, 0.1593, 0.0625, 0.0619 },
  { -0.2188, 0.0973, 0.0625, 0.0619 },
  { -0.1562, 0.0973, 0.0625, 0.0619 },
  { -0.2188, 0.0354, 0.0625, 0.0619 },
  { -0.1562, 0.0354, 0.0625, 0.0619 },
  { -0.0938, 0.0973, 0.0625, 0.0619 },
  { -0.0938, 0.0354, 0.0625, 0.0619 },
  { -0.0312, 0.0354, 0.0625, 0.0619 },
  { 0.0312, 0.4690, 0.0625, 0.0619 },
  { 0.0312, 0.4071, 0.0625, 0.0619 },
  { 0.0938, 0.4071, 0.0625, 0.0619 },
  { 0.1562, 0.4071, 0.0625, 0.0619 },
  { 0.0312, 0.3451, 0.0625, 0.0619 },
  { 0.0938, 0.3451, 0.0625, 0.0619 },
  { 0.0312, 0.2832, 0.0625, 0.0619 },
  { 0.0938, 0.2832, 0.0625, 0.0619 },
  { 0.1562, 0.3451, 0.0625, 0.0619 },
  { 0.2188, 0.3451, 0.0625, 0.0619 },
  { 0.1562, 0.2832, 0.0625, 0.0619 },
  { 0.2188, 0.2832, 0.0625, 0.0619 },
  { 0.0312, 0.2212, 0.0625, 0.0619 },
  { 0.0938, 0.2212, 0.0625, 0.0619 },
  { 0.0312, 0.1593, 0.0625, 0.0619 },
  { 0.0938, 0.1593, 0.0625, 0.0619 },
  { 0.1562, 0.2212, 0.0625, 0.0619 },
  { 0.2188, 0.2212, 0.0625, 0.0619 },
  { 0.1562, 0.1593, 0.0625, 0.0619 },
  { 0.2188, 0.1593, 0.0625, 0.0619 },
  { 0.0938, 0.0973, 0.0625, 0.0619 },
  { 0.0312, 0.0354, 0.0625, 0.0619 },
  { 0.0938, 0.0354, 0.0625, 0.0619 },
  { 0.1562, 0.0973, 0.0625, 0.0619 },
  { 0.2188, 0.0973, 0.0625, 0.0619 },
  { 0.1562, 0.0354, 0.0625, 0.0619 },
  { 0.2188, 0.0354, 0.0625, 0.0619 },
  { 0.2812, 0.2212, 0.0625, 0.0619 },
  { 0.2812, 0.1593, 0.0625, 0.0619 },
  { 0.3438, 0.1593, 0.0625, 0.0619 },
  { 0.2812, 0.0973, 0.0625, 0.0619 },
  { 0.3438, 0.0973, 0.0625, 0.0619 },
  { -0.4062, -0.0265, 0.0625, 0.0619 },
  { -0.4062, -0.0885, 0.0625, 0.0619 },
  { -0.2812, -0.0265, 0.0625, 0.0619 },
  { -0.3438, -0.0885, 0.0625, 0.0619 },
  { -0.2812, -0.0885, 0.0625, 0.0619 },
  { -0.4062, -0.1504, 0.0625, 0.0619 },
  { -0.2812, -0.1504, 0.0625, 0.0619 },
  { -0.2188, -0.0265, 0.0625, 0.0619 },
  { -0.2188, -0.0885, 0.0625, 0.0619 },
  { -0.1562, -0.0885, 0.0625, 0.0619 },
  { -0.0312, -0.0265, 0.0625, 0.0619 },
  { -0.0938, -0.0885, 0.0625, 0.0619 },
  { -0.2188, -0.1504, 0.0625, 0.0619 },
  { -0.1562, -0.1504, 0.0625, 0.0619 },
  { -0.0312, -0.1504, 0.0625, 0.0619 },
  { -0.4062, -0.3363, 0.0625, 0.0619 },
  { -0.4688, -0.3982, 0.0625, 0.0619 },
  { -0.4062, -0.3982, 0.0625, 0.0619 },
  { -0.4062, -0.4646, 0.0625, 0.0708 },
  { -0.3438, -0.3982, 0.0625, 0.0619 },
  { 0.0312, -0.0265, 0.0625, 0.0619 },
  { 0.0938, -0.0885, 0.0625, 0.0619 },
  { 0.2188, -0.0265, 0.0625, 0.0619 },
  { 0.1562, -0.0885, 0.0625, 0.0619 },
  { 0.2188, -0.0885, 0.0625, 0.0619 },
  { 0.0312, -0.1504, 0.0625, 0.0619 },
  { 0.1562, -0.1504, 0.0625, 0.0619 },
  { 0.2188, -0.1504, 0.0625, 0.0619 },
  { 0.2812, -0.0885, 0.0625, 0.0619 },
  { 0.3438, -0.0885, 0.0625, 0.0619 },
  { 0.4062, -0.0265, 0.0625, 0.0619 },
  { 0.4062, -0.0885, 0.0625, 0.0619 },
  { 0.2812, -0.1504, 0.0625, 0.0619 },
  { 0.3438, -0.1504, 0.0625, 0.0619 },
  { 0.4062, -0.1504, 0.0625, 0.0619 },
  { 0.4062, -0.3363, 0.0625, 0.0619 },
  { 0.3438, -0.3982, 0.0625, 0.0619 },
  { 0.4062, -0.3982, 0.0625, 0.0619 },
  { 0.4062, -0.4646, 0.0625, 0.0708 },
}

M.BTN = {
  -- v6.50：就绪态底色比原来深一档（原 150,226,104 太嫩，奶油白徽记压不住），徽记用奶油白/纯白提对比
  ready = { normal = C(255, 128, 205, 96), hover = C(255, 150, 222, 112), press = C(255, 100, 176, 76) },
  take = { normal = C(255, 78, 154, 60), hover = C(255, 98, 176, 76), press = C(255, 58, 122, 44) },
  -- v6.50 三轮：冷却盘面改成素材 图⑥ 的**近黑绿**（#06251A 系），配亮色圆环 + 白字；
  -- 旧 54,96,58 的中深绿用户判「明显不好看」。
  cd = { normal = C(255, 6, 37, 26), hover = C(255, 12, 52, 36), press = C(255, 4, 28, 20) },
}

-- 几何（设计单位）。PC 用画布坐标（右下角锚定）；手机用 1280×720 设计空间再整体乘缩放 S。
M.GEO = {
  pc = { d = 104, rowY = -150, btnY = -272, badgeDy = 76, cxInset = 188, badge = true },
  mobile = { d = 100, rowY = -112, btnY = -250, badgeDy = 74, badge = false },
  -- v6.38 手机双盘：两盘中缝底部。双盘的两个下角都是拇指簇（1280×720 实测右簇 x∈[1032,1272]），
  -- 右栏「下一个」到拇指簇之间只有约 135px，放不下键 + 展示行；中缝宽 172、下半段是空的。
  mobileMid = { d = 88, rowY = -138, btnY = -232 },
  -- v6.38 PC 双盘：侧栏只有**底部一条带**是空的（900 高时 y∈[-398,-215]：上面是战况 / 暂存预览 /
  -- 右栏的「P2 盘 · 得分 · 等级」三行，下面是底部横幅）。键缩到 ⌀88 贴画布外侧放，
  -- 展示行放在键的旁边（side：左席位在键右侧、右席位在键左侧）。
  -- pcSide 的三个横向数（1600 宽实测：侧栏 = 盘沿 ±486 到画布边 ±800，共 314 宽）：
  --   inset  键心离画布边的距离（发光 ⌀132 ⇒ 离边 82-66 = 16px）
  --   rowDx  展示行中心到键心的距离（状态行文字框 128 宽 ⇒ 右沿离盘沿约 28px）
  pcSide = { d = 88, inset = 82, rowDx = 140, btnUp = 150, rowDy = 10, statusW = 128 },
}
M.PARK = { 0, -4000 }        -- 运行时实例的 SetVisible 在真机不可靠 ⇒ 「藏」唯一可靠的做法是挪出画布

-- 布局：返回 { cx, rowX, rowY, btnY, d, badgeDy, badge, k, f = 字号换算, place, compact, side }
--   device='pc'：cx = W/2 - 188，rowY/btnY 以画布下沿锚定（900 高时正好是 -150 / -272）
--   device='mobile'：设计坐标 × scale（cfg.viewScale(W,H,true)，同 ui.lua 的设计空间缩放）
--   place（v6.38，位置由「设备 × 单盘/双盘 × 席位」给，不再是一个常量）：
--     'single' 单盘：PC 右下角 / 手机拇指簇右侧空带
--     'left'   PC 双盘的左席位：左栏底部，键贴外沿、展示行在键右侧（side）
--     'right'  PC 双盘的右席位：右栏底部，镜像
--     'mid'    手机双盘：两盘中缝底部，键缩到 ⌀88、展示行收紧成一行（compact，在键上方）
M.layout = function(device, W, H, scale, place)
  W, H = W or 1600, H or 900
  local dev = (device == 'mobile') and 'mobile' or 'pc'
  place = place or 'single'
  local G = M.GEO[dev]
  local k = 1
  local cx, rowX, rowY, btnY, d = 0, nil, 0, 0, G.d
  if dev == 'mobile' then
    k = scale or 1
    if place == 'mid' then
      local Gm = M.GEO.mobileMid
      cx, rowY, btnY, d = 0, Gm.rowY * k, Gm.btnY * k, Gm.d * k
    else
      cx, rowY, btnY, d = 520 * k, G.rowY * k, G.btnY * k, G.d * k
    end
  elseif place == 'left' or place == 'right' then
    local Gs = M.GEO.pcSide
    local kx = W / 2 - Gs.inset
    cx = (place == 'left') and -kx or kx
    rowX = (place == 'left') and (cx + Gs.rowDx) or (cx - Gs.rowDx)
    btnY = -H / 2 + Gs.btnUp
    rowY = btnY + Gs.rowDy
    d = Gs.d
  else
    cx = W / 2 - G.cxInset
    rowY = -H / 2 + 300          -- = G.rowY when H = 900
    btnY = -H / 2 + 178          -- = G.btnY when H = 900
  end
  local function f(design)
    local r = math.floor(design * k + 0.5)
    if r < 12 then r = 12 end    -- 引擎小字号会静默回落，给个下限
    return r
  end
  local side = (place == 'left' or place == 'right') and place or nil
  return { cx = cx, rowX = rowX, rowY = rowY, btnY = btnY, d = d, badgeDy = G.badgeDy * k,
    badge = G.badge and place == 'single', k = k, f = f, device = dev, place = place,
    compact = (place == 'mid') or (side ~= nil), side = side }
end

-- 技能区的外接矩形（设计坐标 × k；给 main 的审计与单测用）
--   x1/x2 = 整个区的左右沿（含键的发光），y1 = 最上一行文字的顶，y2 = 键底 + 发光
M.bounds = function(LY)
  local k, cx, d = LY.k, LY.cx, LY.d
  local half = d / 2 + 22 * k
  local xs = { cx - half, cx + half }
  local y1
  if LY.side then
    local rx = LY.rowX or cx
    xs[#xs + 1] = rx - 84 * k
    xs[#xs + 1] = rx + 84 * k
    y1 = LY.rowY + 32 * k
  elseif LY.compact then
    xs[#xs + 1] = cx - 84 * k
    xs[#xs + 1] = cx + 84 * k
    y1 = LY.rowY + 32 * k
  else
    xs[#xs + 1] = cx - 88 * k
    xs[#xs + 1] = cx + (LY.device == 'mobile' and 90 or 127) * k   -- 状态行文字框的右沿最远
    y1 = LY.rowY + 32 * k
  end
  local x1, x2 = math.huge, -math.huge
  for i = 1, #xs do
    if xs[i] < x1 then x1 = xs[i] end
    if xs[i] > x2 then x2 = xs[i] end
  end
  return { x1 = x1, x2 = x2, y1 = y1, y2 = LY.btnY - half }
end

-- 状态行文案（短句从 opts 取，缺省写在这里；手机文案更短——状态框只有 136 设计宽）
M.TEXT = {
  readyPC = '所闻遍计 · 就绪', readyMobile = '所闻遍计 · 就绪',
  takeFmtPC = '%s代打 · 还剩 %.1f 秒', takeFmtMobile = '%s代打 %.1f 秒',
  cdFmtPC = '所闻遍计 · 冷却 %.1f 秒', cdFmtMobile = '冷却 %.1f 秒',
  tierDefault = '标准',
}

M.new = function(spec)
  spec = spec or {}
  local K = assert(spec.kit, 'view_skill: 需要 spec.kit（view_kit）')
  local L = assert(spec.layers, 'view_layers: 需要 spec.layers（view_layers）')
  for _, name in pairs(M.LAYER) do L.order(name) end     -- 层名写错当场报错
  local COPY = spec.copy or {}
  local role = (COPY.ROLES and COPY.ROLES.nahida) or {}
  local COL = M.COLOR
  local S = {}

  local function one(v) return string.format('%.1f', tonumber(v) or 0) end
  local function frac(v, total)
    v, total = tonumber(v) or 0, tonumber(total) or 0
    if total <= 0 then return 0 end
    if v < 0 then v = 0 elseif v > total then v = total end
    return v / total
  end
  S.frac = frac

  -- ===== 主入口：opts → node 数组 =====
  -- opts = { canvas={W,H}, device='pc'|'mobile', scale,
  --           state='ready'|'take'|'cd', cdLeft, cdTotal, takeLeft, takeTotal, tierName,
  --           lv, ui={hover,down}, on={CursorEnter/Exit/Down/Up/Click}, keyLabel='Z' }
  -- 节点数恒定（三态 / 两端之间只换颜色、文字、位置）⇒ render.apply 走增量，不销毁重建。
  S.zone = function(o)
    o = o or {}
    local W, H = (o.canvas or { 1600, 900 })[1] or 1600, (o.canvas or { 1600, 900 })[2] or 900
    local LY = M.layout(o.device, W, H, o.scale, o.place)
    local st = (o.state == 'take' or o.state == 'cd') and o.state or 'ready'
    local k = LY.k
    local out = {}
    local function push(list) for i = 1, #list do out[#out + 1] = list[i] end end
    local function shape(key, x, y, w, h, color, s, hide, rot)
      local n = { key = key, name = key, layer = M.LAYER.shape, tpl = 'cell',
        pos = hide and M.PARK or { x, y }, size = { w, h }, color = color, image = { s = s or 'rect' } }
      if rot ~= nil then n.rot = rot end
      return n
    end
    -- v6.56：官方控件自带**填充/遮罩**（fillAmount + SetFillVertical / SetFillRadial360），
    -- 水位与圆环进度直接用一条图元按比例裁出来，不再切横条/拼圆点。fill = { mode, type, amount }
    local function filled(key, x, y, w, h, color, s, fill, hide)
      local n = shape(key, x, y, w, h, color, s, hide)
      n.fill = fill
      return n
    end
    -- 枚举取值：真机有全局 Enum（成员是数字）；模拟器/无头没有 ⇒ 回落**枚举名字符串**
    -- （模拟器的控件属性就是按名字存的：fillVerticalType='Bottom' / fillRadialType='Top'）；
    -- 传数字时模拟器认不出起点，径向填充会退化成"整圈"，实测踩过。
    -- v6.57：判据从 `type(Enum)=='table'` 改成 pcall 取值 —— 真机若把 Enum 暴露成 userdata，
    -- 旧判据会**静默退回字符串**，SetFill* 收字符串就失败（图元不裁剪）；pcall 对表/userdata 都成立。
    local function enumOf(tbl, member)
      local ok, v = pcall(function() return Enum[tbl][member] end)
      if ok then return v end
      return nil
    end
    local FV_BOTTOM = enumOf('ImageFillVerticalType', 'Bottom') or 'Bottom'
    local FR_TOP = enumOf('ImageFillRadialType', 'Top') or 'Top'
    local function text(key, x, y, w, str, font, color, align)
      return K.text { key = key, x = x, y = y, w = w, text = tostring(str or ''), font = font,
        color = color, layer = M.LAYER.text, align = align or 'Middle' }
    end
    local cx = LY.cx

    -- ===== ① 展示行（头像 + 名字 + 等级 + 状态条 + 状态行）=====
    -- v6.38 三种排法（节点数与常规布局相同 ⇒ 同一席位换布局时 render 仍走增量，不销毁重建）：
    --   常规（单盘）：头像 / 名字 / 等级 / 状态条 / 状态行
    --   compact（手机双盘的中缝，净宽只有 172）：头像 / 名字 / 等级排成一行，状态条不出，状态行收窄到 136
    --   side（PC 双盘的侧栏底部）：头像与状态条不出；名字 + 键位胶囊一行（胶囊显示 Z 或 /），等级写进状态行
    local cp, side = LY.compact, LY.side
    local rx = LY.rowX or cx                 -- 展示行的中心 x（side 时在键的旁边）
    local ry = LY.rowY
    local sgn = (side == 'left') and 1 or -1 -- 左席位：展示行在键右侧；右席位：镜像
    local ax = rx - (cp and 62 or 66) * k
    local ay = ry + 10 * k
    local hideAva = (side ~= nil)
    out[#out + 1] = shape('skAvaDisc', ax, ay, 44 * k, 44 * k, COL.green, 'circle', hideAva)
    local leaf = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }
    for i = 1, 4 do
      out[#out + 1] = shape('skAvaLeaf' .. i, ax + leaf[i][1] * 10 * k, ay + leaf[i][2] * 10 * k,
        9 * k, 9 * k, COL.cream, nil, hideAva)
    end
    -- 名字框 80 宽：三个字 × 19 号 = 57，引擎两侧还要留白（60 宽时第三个字「妲」被裁掉——出图实测）
    local nameX = side and (rx - 34 * k * sgn) or (rx - (cp and 2 or 4) * k)
    out[#out + 1] = text('skName', nameX, ry + 20 * k, 80 * k,
      o.name or role.name or '纳西妲', LY.f(19), COL.text)
    -- 小胶囊：高 22（引擎文字合同：12 号字需 1.2×12 + 0.25×12 + 4 = 21.4）
    --   常规 / compact = 等级；side = 键位（Z / /），等级挪到状态行——侧栏底部只有一条带，省一行
    local lvTxt = 'Lv' .. tostring(o.lv or 1)
    local chipX = side and (rx + 46 * k * sgn) or (rx + 60 * k)
    push(K.keycap { key = 'skLv', x = chipX, y = ry + 20 * k, w = 40 * k, h = 22 * k,
      label = side and (o.keyLabel or 'Z') or lvTxt, font = LY.f(12), color = COL.chip, ink = COL.ink,
      layer = M.LAYER.text })
    -- 状态条：充能型 = 能量百分比（v6.50 用户 2026-11-29 反馈⑥）；就绪满格；代打 = 剩余；冷却 = 已回复
    local chg = (o.charge == true)
    local en = tonumber(o.energy) or 0
    local enMax = math.max(1, tonumber(o.energyMax) or 100)
    local enRatio = math.max(0, math.min(1, en / enMax))
    local full = chg and enRatio >= 0.999
    local flash = tonumber(o.flash) or 0
    local pulse = tonumber(o.pulse) or 0
    local ratio, barCol = 1, COL.green
    if chg then
      ratio = enRatio
      barCol = full and COL.greenL or COL.green
    elseif st == 'take' then ratio = frac(o.takeLeft, o.takeTotal)
    elseif st == 'cd' then ratio, barCol = 1 - frac(o.cdLeft, o.cdTotal), C(255, 168, 216, 150) end
    local barW, barH = 116 * k, 8 * k
    out[#out + 1] = shape('skBarTrack', rx + 22 * k, ry - 2 * k, barW, barH, COL.track, nil, cp)
    out[#out + 1] = shape('skBarFill', rx - 36 * k + barW * ratio / 2, ry - 2 * k,
      math.max(1, barW * ratio), barH, barCol, nil, cp or ratio <= 0.02)
    -- 状态行
    local T = M.TEXT
    local mobile = (LY.device == 'mobile')
    local status, statusCol
    -- v6.38 升级提示（用户：「没有任何提示告诉我技能升级了」）：2.6 秒内状态行直接写这次升级多了什么。
    -- kind 由 main 判：dur = 代打更久（升档的那级）/ ai = AI 档位提升 / lv = 只是等级（冷却用户定死不动）。
    local lvUp = o.lvUp
    local short = mobile or side                   -- 短文案（状态框只有 136 宽）
    if type(lvUp) == 'table' then
      local nn = tostring(lvUp.lv or o.lv or 1)
      local durS = math.floor((tonumber(lvUp.dur) or 0) + 0.5)
      if lvUp.kind == 'dur' then
        status = string.format(short and 'Lv%s · 代打 %d 秒' or '升级 Lv%s · 代打 %d 秒', nn, durS)
      elseif lvUp.kind == 'ai' then
        status = string.format(short and 'Lv%s · 代打更强' or '升级 Lv%s · 代打 AI 更强', nn)
      else
        status = string.format(short and 'Lv%s' or '升级 Lv%s', nn)
      end
      statusCol = COL.ink
    elseif st == 'take' then
      status = string.format(short and T.takeFmtMobile or T.takeFmtPC, o.tierName or T.tierDefault, o.takeLeft or 0)
      statusCol = COL.ink
    elseif st == 'cd' then
      -- 冷却里还在攒能量（用户 2026-11-30）：状态行既报倒计时也报蓄能。
      -- v6.57：满格**不能再报「可释放」**——还在冷却就放不出来，那样写等于骗用户去按键（图二"又变回去了"）。
      if chg and full then
        status = short and '冷却 %.0f · 蓄能已满' or string.format('冷却 %.1f 秒 · 能量已满', o.cdLeft or 0)
        statusCol = COL.ink
      elseif chg then
        status = short
          and string.format('冷却 %.0f · 蓄能 %d%%', o.cdLeft or 0, math.floor(enRatio * 100 + 0.5))
          or string.format(T.cdFmtPC .. ' · 蓄能 %d%%', o.cdLeft or 0, math.floor(enRatio * 100 + 0.5))
        statusCol = COL.dim
      else
        status = string.format(short and T.cdFmtMobile or T.cdFmtPC, o.cdLeft or 0)
        statusCol = COL.dim
      end
    else
      -- v6.50 反馈⑥：充能型就绪态改报能量——空/半满报百分比，满格改「可释放」，暗示按 Q/Z。
      if chg then
        if full then
          status = short and '可释放 · 按 Z' or '能量已满 · 按 Z 释放'
          statusCol = COL.ink
        else
          local pct = math.floor(enRatio * 100 + 0.5)
          status = short and string.format('蓄能 %d%%', pct)
            or string.format('蓄能 %d%% · 消行攒得更快', pct)
          statusCol = COL.dim
        end
      else
        status = short and T.readyMobile or T.readyPC
        statusCol = COL.ink
      end
    end
    if side and type(lvUp) ~= 'table' then
      -- side：胶囊位给了键位，等级写进状态行开头（框宽 136：不带档位名才放得下）
      if st == 'take' then status = string.format('%s · 代打 %.1f 秒', lvTxt, o.takeLeft or 0)
      elseif st == 'cd' then status = string.format('%s · 冷却 %.1f 秒', lvTxt, o.cdLeft or 0)
      elseif chg then
        -- v6.50：侧栏只有 136 宽，充能读数压成「Lv1 · 68%」/「Lv1 · 可放」
        status = lvTxt .. ' · ' .. (full and '可放' or string.format('%d%%', math.floor(enRatio * 100 + 0.5)))
      else status = lvTxt .. ' · 就绪' end
    end
    -- 状态行框宽：side 128（侧栏窄）/ 手机与 compact 136 / 常规 PC 210
    local sw = side and (M.GEO.pcSide.statusW or 128) or ((cp or mobile) and 136 or 210)
    out[#out + 1] = text('skStatus', (cp or side) and rx or (rx + 22 * k), ry - 24 * k,
      sw * k, status, LY.f((mobile or side) and 13 or 14), statusCol)

    -- ===== ② 圆形技能键（官方 E/Q 样式）=====
    -- v6.50 三轮重做（用户口径「照素材做」）：盘面自绘 + **水位从下往上灌**（图⑦的实证特征）
    -- + 外圈进度改成 **20 颗圆点**（图⑥的圆环，不要径向细条）+ 配色全部取自官方素材采样：
    --   空(图③)#3F4A22 / 充能底(图⑦)#1A7450 / 液面#47AF55 / 满(图⑤)#67D23B + 奶油#FFFFD8 / 冷却(图⑥)#06251A
    local ui = o.ui or {}
    local uist = ui.down and 'press' or (ui.hover and 'hover' or 'normal')
    local lift = (uist == 'hover') and 4 * k or ((uist == 'press') and (-2 * k) or 0)
    local bx, by, d = cx, LY.btnY + lift, LY.d
    local rad = d / 2
    local cols = M.BTN[st]
    -- 三色：盘面 / 徽记 / 液体（+ 液面亮线）。
    -- v6.51 用户口径（2026-11-30）：「满充能之前，颜色是很浅很淡的」——所以 0~99% 走**浅色盘**
    -- （空：几乎白绿的玻璃；中段：淡薄荷），只有满格才跳到素材图⑤ 的鲜黄绿 + 奶油徽记。
    -- 液体比盘面深一档，水位线用近白，保证"水位在涨"一眼可见。
    local C_DISC0, C_DISC1 = C(255, 60, 76, 30), C(255, 103, 210, 59)
    local C_LIQ0, C_LIQ1 = C(255, 79, 122, 46), C(255, 96, 196, 74)
    local C_GLY0, C_GLY1 = C(255, 92, 103, 64), C(255, 255, 250, 214)
    local C_LINE0, C_LINE1 = C(255, 120, 176, 120), C(255, 236, 255, 214)
    local discCol, glyphCol, liqCol, lineCol
    -- 倒计时 = 代打/冷却两态（用户 2026-11-30 夜间口径：和满能量外观只差两件事——透明度调低 + 额外倒计时数字）
    local countdown = chg and (st == 'take' or st == 'cd')
    if chg and st == 'ready' then
      if full then
        discCol, glyphCol = C(255, 103, 210, 59), C(255, 255, 250, 214)
        liqCol, lineCol = C(255, 96, 196, 74), C(255, 240, 255, 224)
      else
        discCol = mix(C_DISC0, C_DISC1, enRatio)
        glyphCol = mix(C_GLY0, C_GLY1, enRatio * math.sqrt(enRatio))
        liqCol = mix(C_LIQ0, C_LIQ1, enRatio)
        lineCol = mix(C_LINE0, C_LINE1, enRatio)
      end
    elseif countdown then
      -- 满能量配色 + alpha 调低：盘面/水位/水位线同一档半透明，透出背景；
      -- 能量仍按比例灌水位（enRatio），获得能量的闪光/外环效果与就绪态完全一致。
      discCol, glyphCol = C(160, 103, 210, 59), C(215, 255, 250, 214)
      liqCol, lineCol = C(205, 96, 196, 74), C(225, 240, 255, 224)
    elseif st == 'cd' then
      -- 图⑥ 的冷却态：**盘面仍是原来的暗橄榄图标**（不是黑块），密码全在圆环 + 大数字上。
      discCol, glyphCol = C(255, 50, 62, 26), C(255, 86, 96, 60)
      -- 2026-11-30 用户补要求：冷却期间**照样能攒能量**，所以要看得见水位在涨 ——
      -- 液体压成暗一档的青绿（在暗盘上仍可辨），水位线用亮青白，不加亮盘面（不然盖住倒计时数字）。
      liqCol, lineCol = C(255, 82, 156, 96), C(255, 196, 255, 226)
    elseif st == 'take' then
      -- v6.57：代打期间水位也要可见（AI 正在消行攒能量），所以盘面用按键底色、水用更深一档的绿。
      discCol, glyphCol = cols[uist], COL.cream
      liqCol, lineCol = C(255, 44, 132, 66), C(255, 236, 255, 214)
    else
      discCol, glyphCol = cols[uist], COL.cream
      liqCol, lineCol = discCol, discCol
    end
    -- 发光：三圈不透明预混色（就绪；v6.38 升级提示的 2.6 秒里也亮，当作「升级了」的视觉提示）
    -- v6.50 反馈⑥：充能型按能量分档——空能量不亮（图③的暗态）、有能量微亮、满格呼吸（图⑤）。
    local glowOn = (st == 'ready') or (type(o.lvUp) == 'table')
    if chg and st == 'ready' and type(o.lvUp) ~= 'table' then
      glowOn = (enRatio > 0.001) or (flash > 0)
    end
    local glowK = 0.14
    local breathe = (chg and full and st == 'ready') and (1 + 0.10 * pulse) or 1
    for i = 1, 3 do
      local gd = d + (44 - 14 * (i - 1)) * k
      if i == 1 then gd = gd * breathe end
      out[#out + 1] = shape('skGlow' .. i, bx, by, gd, gd, mix(COL.greenL, COL.bg, glowK * i), 'circle', not glowOn)
    end
    -- 「拿到能量微粒」的那一下（图④）：**亮绿环 + 亮绿内盘 + 三颗小四角星**，只在 flash 窗口内出现。
    -- ⚠ 直径必须 < 2×(状态行到键心的距离 64k)，否则亮绿会吃掉上一行的「可释放 · 按 Z」文字（出图实测）。
    -- 冷却里也照样攒能量（用户 2026-11-30 补要求）：水位/闪光/满格提示在 ready 与 cd 两态都生效
    local chargeShown = chg
    local flashOn = (chargeShown and (flash > 0 or (full and enRatio > 0.001)))
    local flashK = (chg and flash > 0) and math.min(1, flash / 0.45) or 0
    out[#out + 1] = shape('skFlash', bx, by, d + 20 * k, d + 20 * k,
      mix(COL.greenL, COL.white, 0.35), 'circle', not flashOn)
    out[#out + 1] = shape('skFlashRing', bx, by, d + (10 + 6 * flashK) * k, d + (10 + 6 * flashK) * k,
      (flashK > 0) and COL.white or COL.greenL, 'ring', not flashOn)
    for i = 1, 3 do
      local a = (i - 1) * (2 * math.pi / 3) + (flashK > 0 and flashK * 0.6 or 0)
      local rr = d * 0.56
      out[#out + 1] = shape('skFlashStar' .. i, bx + rr * math.cos(a), by + rr * math.sin(a),
        d * 0.085, d * 0.085, (flashK > 0) and COL.white or COL.greenL, 'fourstar', not flashOn)
    end
    -- 键本体走工厂：胶囊（宽=高 ⇒ 正圆）+ 文字 + 热区（Enter/Exit/Down/Up/Click）。
    -- ⚠ 层序：盘面必须在**按钮之前**画，否则 cd 态会把键面倒计时数字盖住（2026-11-30 实测「3.7 不见了」）。
    --   盘面自己铺色时按钮 fill 置全透明（pill 只留形状、文字和热区照旧），这样数字压在盘面上。
    -- v6.57 用户反馈①：**水位必须在按钮文字之下**。旧顺序（按钮 → 水位）在能量满时
    -- 把倒计时数字整块盖掉 —— 图二「没有数字」就是这么来的（水位 100% 铺满）。
    local discOn = chg or st == 'cd'
    out[#out + 1] = shape('skDisc', bx, by, d, d, discCol, 'circle', not discOn)
    -- 水位：**一条整圆按比例垂直填充**（官方 SetFillVertical(Bottom, ratio)）——
    -- 图元被裁成"下半部分是水"，边界是一条水平弦，正是图⑦ 的水位线。
    -- v6.57：代打态也显示（AI 消行会攒能量，这正是用户要看的"按能量比例"）；
    -- 只有非充能角色才藏起来。
    local waterOn = chg
    local level = by - d * 0.48 + d * 0.96 * enRatio
    out[#out + 1] = filled('skWater', bx, by, d, d, liqCol, 'circle',
      { mode = 'v', type = FV_BOTTOM, amount = enRatio }, not waterOn)
    -- 水位亮线（满格时收到盘顶；空能量不画）
    local dyL = level - by
    local halfL = math.sqrt(math.max(0, rad * rad - dyL * dyL)) * 1.9
    local bob = (full and 0) or (math.sin(pulse * 2 * math.pi) * 1.2 * k)
    out[#out + 1] = shape('skWaterTop', bx, level + bob, math.max(2, halfL), 3 * k, lineCol, 'rect',
      (not waterOn) or enRatio <= 0.001)
    local label, font = '', LY.f(34)
    if st == 'take' then label, font = one(o.takeLeft), LY.f(28)
    elseif st == 'cd' then label, font = one(o.cdLeft), LY.f(28) end
    push(K.button { key = 'skBtn', x = bx, y = by, w = d, h = d, label = label, font = font,
      fill = discOn and C(0, 0, 0, 0) or cols[uist], ink = countdown and C(215, 255, 255, 255) or COL.white,
      layer = M.LAYER.shape, hitLayer = M.LAYER.hit,
      pad = 4, hitPadW = 28 * k, hitPadH = 28 * k, on = o.on })
    -- 就绪：**原版徽记**（18×15 像素拟合 + 两处图元补件）。
    local hid = (st ~= 'ready')
    -- 盘内亮环（原版那圈细白边，图⑤明显）：满格转白，其余时候跟着能量发绿。
    -- v6.58：倒计时态也保留（它属于"满能量外观"的一部分，只随盘面一起变淡）。
    out[#out + 1] = shape('skEmbRing', bx, by, d * 0.94, d * 0.94,
      (chg and full) and COL.white or mix(COL.greenL, COL.white, 0.25 + 0.5 * enRatio), 'ring',
      not chg)
    -- ===== 原版徽记（v6.59：行游程拟合，等宽格 + 纵向合并，只画奶油实块）=====
    -- 为什么不是手摆线稿：88px 的键上，"门框 + 竖杠"读不出纳西妲的窗花；
    -- 为什么不是四叉树：块大小不一会成"斑点"。等宽格 + 每行连续格合并 ⇒ 边缘是整齐阶梯（像素画观感）。
    -- 为什么不再挖"内部暗窗"：挖完奶油被切碎，88px 上是迷彩噪点（2026-11-30 实测）；
    -- 素材的暗部本来就是透出盘面的，只画奶油实块，留白自然成窗。
    -- 对比度：徽记始终比盘面亮一档（下限 0.62），否则中低蓄能糊成一片。
    local embCol = mix(glyphCol, COL.white, 0.35 + 0.35 * enRatio)
    local gw, gh = d * 0.66, d * 0.60
    local cellW, cellH = gw / 58, gh / 51
    local gcY = by + 0.005 * d
    for i = 1, #M.EMBR do
      local r = M.EMBR[i]
      out[#out + 1] = shape('skEmb' .. i, bx + r[1] * gw, gcY + r[2] * gh,
        r[3] * gw + cellW * 0.12, r[4] * gh + cellH * 0.10, embCol, 'rect', hid)
    end
    -- 两扇窗洞（素材里最抓眼的一对绿玻璃）：拟合影不出来（它们贴到底、不是"被奶油包住"的封闭格），
    -- 所以显式挖两个"圆头 + 直身"的洞，用盘面色 —— 这一步决定了它读起来是"窗"还是"一团奶油"。
    local winDy, winDx = -0.045 * d, 0.105 * d
    local winW, winH = 0.115 * d, 0.235 * d
    for s = -1, 1, 2 do
      out[#out + 1] = shape('skEmbWinH' .. (s > 0 and 'R' or 'L'), bx + s * winDx, gcY + winDy,
        winW, winH, discCol, 'rect', hid)
      out[#out + 1] = shape('skEmbWinA' .. (s > 0 and 'R' or 'L'), bx + s * winDx,
        gcY + winDy + winH / 2, winW, winW, discCol, 'circle', hid)
    end
    for i = 1, 3 do
      local sp = (chg and full and st == 'ready')
      local a = pulse * 2 * math.pi + (i - 1) * (2 * math.pi / 3)
      local rr = d * 0.45
      out[#out + 1] = shape('skSpark' .. i, bx + rr * math.cos(a), by + rr * math.sin(a),
        d * 0.11, d * 0.11, COL.white, 'fourstar', not sp)
    end
    -- 外圈口径（v6.58，用户 2026-11-30 夜间）：
    --   充能角色**任何状态**都按能量比例（倒计时/冷却里也照常涨），和满能量态同一套；
    --   非充能角色沿用旧口径（代打 = 剩余时间、冷却 = 剩余冷却、就绪 = 满圈）。
    -- 用户上一轮反馈①的"进度条没动"由两件事叠加：① 真机 fillType 停在 Unused ⇒ 环恒满圈
    -- （v6.57 由 platform.P.fill 补 fillType 属性解决）；② 代打期间能量水位被关掉。
    local lit
    if chg then lit = enRatio
    elseif st == 'take' then lit = frac(o.takeLeft, o.takeTotal)
    elseif st == 'cd' then lit = frac(o.cdLeft, o.cdTotal)
    else lit = 1 end
    -- 什么时候不画圆环：① 非充能角色的就绪态（原版图标里没有刻度环）；
    -- ② 充能角色满格且就绪（让位给亮环 + 四角星绕圈 + 白闪光）。
    local ringHid = (st == 'ready' and not chg) or (chg and full and st == 'ready')
    local rd = d * 1.02
    local ringOff, C_RING_ON
    if chg then
      ringOff, C_RING_ON = M.RING_OFF.chg, M.RING_ON.chg
      if countdown then
        -- 和盘面一起降透明度
        ringOff, C_RING_ON = C(150, 58, 74, 44), C(190, 92, 196, 112)
      end
    elseif st == 'take' then
      ringOff, C_RING_ON = M.RING_OFF.take, M.RING_ON.take
    elseif st == 'cd' then
      ringOff, C_RING_ON = M.RING_OFF.cd, M.RING_ON.cd
    else
      ringOff, C_RING_ON = M.RING_OFF.ready, M.RING_ON.ready
    end
    out[#out + 1] = shape('skRingTrack', bx, by, rd, rd, ringOff, 'ring', ringHid)
    -- 官方 360° 环绕填充（`SetFillRadial360(Top, ratio)`）：一条 ring + 比例 = 真圆弧。
    -- 2026-11-30 模拟器已支持（`studio/play/image-fill.js` 的 `imageFillClip` 会返回扇形 polygon，
    -- 提交 `3ef51f3`）⇒ 分段薄片（`skRingSeg1..24`）全部删除，不再"用图元模拟遮罩"。
    local litAmt = lit
    out[#out + 1] = filled('skRingFill', bx, by, rd, rd, C_RING_ON, 'ring',
      { mode = 'r360', type = FR_TOP, amount = litAmt }, ringHid)
    -- ===== ③ 键位徽标（PC 才有键盘）=====
    if LY.badge then
      push(K.keycap { key = 'skKey', x = bx, y = LY.btnY - LY.badgeDy, w = 30 * k, h = 28 * k,
        label = o.keyLabel or 'Z', font = LY.f(16), color = COL.badge, ink = COL.white,
        layer = M.LAYER.text })
    end
    S.lastLayout = LY
    return out
  end

  -- 热区尺寸（给 UI4.regAdd 用）：键直径 + 两侧外扩（v6.38：按布局的实际键径算，中缝里是 ⌀88）
  S.hitSize = function(LY) return LY.d + 28 * LY.k, LY.d + 28 * LY.k end

  -- ===== v6.38 用时区 → v6.46 只读用时胶囊 =====
  -- v6.38 时它是「可点的结算入口」（wait/ready/armed/early 四态、K.button 五个节点）。
  -- v6.46 起**它不再是入口**：结算统一收到全局结算键 `S.settleBtn`（下一节），
  -- v6.48 再把**读数本身**也删了（用户 2026-11-29：结算键已经报「剩 m:ss」，这颗「进关 0:07」是多出来的）。
  -- 用户原话（2026-11-29）：「我要你做一个很小的修改，修改 ui，结果你原来的没有移除，
  -- 测试直接出现了多个结算」——加新入口而不下架旧入口，等于把一颗按钮变成两颗。
  M.TIME = { minT = 60 }
  -- 全局结算键（v6.45）：常驻在右上角导航键下方，任何屏都在、都能点。
  M.SETTLE_KEY = { w = 170, h = 34, font = 15 }
  M.fmtClock = function(sec)
    sec = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
    return string.format('%d:%02d', sec // 60, sec % 60)
  end

  -- ===== v6.45 全局结算键 =====
  -- 用户 2026-11-29：「结算这块逻辑应该全局可点，设计新的位置，文案改成还剩多少秒」。
  -- 与上面那颗用时胶囊的分工：胶囊 = 对局屏内的对局用时（局内可见、可点）；
  -- 本键 = **任何屏都在**的结算入口（主菜单/说明页/角色页都能发起），位置挂在右上角导航键下方。
  -- 层号两道约束（v6.45 实测 lint 抓过一次）：
  --   · 键体要比面板高：`hud`(40) 会被说明页底板 `panel`(50) 与结算卡 `card`(60) 盖住 ⇒ 用 `touch`(70)；
  --   · 热区必须**在键体之上**：反过来（体 80 / 热区 70）lint 直接报
  --     `交互节点被上层 sbBtnB 覆盖 58%` ⇒ 点不到，所以热区提到 `toast`(80)。
  S.settleBtnLayout = function(device, scale, anchor)
    local k = (device == 'mobile') and (scale or 1) or 1
    local a = anchor or { x = 0, y = 0 }
    local function f(d)
      local r = math.floor(d * k + 0.5)
      if r < 12 then r = 12 end
      return r
    end
    return { x = a.x, y = a.y, w = M.SETTLE_KEY.w * k, h = M.SETTLE_KEY.h * k, k = k, f = f }
  end
  S.settleBtn = function(o)
    o = o or {}
    local dev = (o.device == 'mobile') and 'mobile' or 'pc'
    local LY = S.settleBtnLayout(dev, o.scale, o.anchor)
    local st = (o.state == 'ready' or o.state == 'armed' or o.state == 'early') and o.state or 'wait'
    local playT = tonumber(o.playT) or 0
    local minT = tonumber(o.minT) or M.TIME.minT
    local left = math.max(0, minT - playT)
    local label
    if st == 'armed' then
      label = '再点一次 · 结算'
    elseif st == 'early' then
      label = '还剩 ' .. M.fmtClock(left)
    elseif st == 'ready' then
      label = '结算 · 可结算'
    else
      label = '结算 · 剩 ' .. M.fmtClock(left)
    end
    local pal = {
      wait = { fill = COL.chip, ink = COL.ink },
      ready = { fill = COL.greenL, ink = COL.ink },
      armed = { fill = COL.green, ink = COL.white },
      early = { fill = C(255, 250, 214, 176), ink = C(255, 150, 92, 40) },
    }
    local c = pal[st]
    local ui = o.ui or {}
    local uist = ui.down and 'press' or (ui.hover and 'hover' or 'normal')
    local fill = c.fill
    if uist == 'hover' then fill = mix(c.fill, COL.white, 0.25)
    elseif uist == 'press' then fill = mix(c.fill, COL.ink, 0.12) end
    local lift = (uist == 'hover') and 2 * LY.k or ((uist == 'press') and (-2 * LY.k) or 0)
    local out = {}
    local btn = K.button { key = 'sbBtn', x = LY.x, y = LY.y + lift, w = LY.w, h = LY.h, label = label,
      font = LY.f(M.SETTLE_KEY.font), fill = fill, ink = c.ink, layer = 'touch', hitLayer = 'toast',
      pad = 6, hitPadW = 10 * LY.k, hitPadH = 10 * LY.k, on = o.on }
    for i = 1, #btn do out[#out + 1] = btn[i] end
    S.lastSettleBtnLayout = LY
    return out
  end
  -- 热区尺寸（给 UI4.regAdd 用）
  S.settleBtnHitSize = function(LY) return LY.w + 10 * LY.k, LY.h + 10 * LY.k end

  return S
end

return M

end)()

local PLT = (function()
--[[==========================================================================
 tetris/platform.lua —— 引擎适配层（全工程**唯一**允许直接调用 game.* / ctl.* 的地方）
 ----------------------------------------------------------------------------
 为什么要有这一层（v6 重构第一性）：
   历史版本里 35 处直接 InstantiateClientUIControl、22 处手写 pcall 样板、颜色/字号/对齐
   运算散落各处 ⇒ 一个「手机端结算页按键看不见」的 bug 只能靠开模拟器出图 + 人眼才发现，
   复现成本 15s 模拟器 + 人工判读。把引擎调用收进一层、并支持**假后端**之后，
   同一件事在 lua5.3 上 50ms 跑完（tests-lua/*），人眼只用来做最后一道视觉确认。

 两个后端：
   real：spec = { game = game, root = root, templates = CFG.TPL_GUIDS }
   mock：spec = { mock = true, canvas = { w, h }, templates = { cell = { kind = 'image' } } }
 mock 节点与真机字段名同构（sizeDeltaX / anchoredPositionX / imageColor / text / visible …），
 这样 tests/*.json 里 `kind="control"` 的断言口径可以直接在 headless 里复用。

 契约：本文件未挂载、只被 require；chunk 顶层不做任何实例化。
========================================================================]]

local M = {}

-- 每个模板需要什么能力才接受（其余探测到即销毁）。缺省 'any'。
local DEFAULT_ACCEPTS = { cell = 'image', hit = 'cursor', stext = 'text' }

-- 文字拟合（引擎语义）：requiredHeight = 1.2f×行数 + (0.25f+4)；放不下时 fits=false、
-- visibleLineCount=0 —— 真机表现是**整条一个字都不画**（本项目踩过：移动端字号未缩放而
-- 框宽缩放了 ⇒ 折行 2 行 ⇒ 糊里糊涂"文字消失"）。mock 复刻这条，才能把"字被裁"
-- 从"结构估算"升级成"引擎行为断言"。
local function textMetrics(t)
  local text = tostring(t.text or '')
  local font = tonumber(t.fontSize) or 16
  local w = tonumber(t.sizeDeltaX) or 0
  local h = tonumber(t.sizeDeltaY) or 0
  -- 保守折行：每个多字节字符按 1 em，ASCII 按 0.55 em
  local function em(ch) return (#ch > 1) and 1 or 0.55 end
  local lines, cur = 1, 0
  local i = 1
  while i <= #text do
    local b = string.byte(text, i)
    local len = 1
    if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
    local ch = string.sub(text, i, i + len - 1)
    if ch == '\n' then
      lines = lines + 1
      cur = 0
    else
      local adv = em(ch) * font
      if w > 0 and cur > 0 and cur + adv > w then
        lines = lines + 1
        cur = adv
      else
        cur = cur + adv
      end
    end
    i = i + len
  end
  local required = 1.2 * font * lines + (0.25 * font + 4)
  local fits = (w > 0) and (h >= required)
  return { fits = fits, requiredHeight = required, lines = lines,
    visibleLineCount = fits and lines or 0,
    text = text, font = font, width = w, height = h }
end

local function mockNode(spec, kind, parent, seq)
  local n = {
    __kind = kind, __seq = seq, __children = {}, __cursors = {}, __keys = {},
    sizeDeltaX = 0, sizeDeltaY = 0,
    anchoredPositionX = 0, anchoredPositionY = 0,
    visible = true, name = nil,
  }
  if kind == 'image' then n.imageColor = 0 end
  if kind == 'text' then n.text = '' n.fontSize = 16 n.fontColor = 0 end
  setmetatable(n, { __index = function(t, k)
    if k == 'textLayout' and t.__kind == 'text' then return textMetrics(t) end
    return nil
  end })
  function n.SetSizeDelta(self, w, h) self.sizeDeltaX, self.sizeDeltaY = w, h end
  function n.SetAnchoredPosition(self, x, y) self.anchoredPositionX, self.anchoredPositionY = x, y end
  function n.SetAnchorMin(self, x, y) self.anchorMinX, self.anchorMinY = x, y end
  function n.SetAnchorMax(self, x, y) self.anchorMaxX, self.anchorMaxY = x, y end
  function n.SetPivot(self, x, y) self.pivotX, self.pivotY = x, y end
  function n.SetVisible(self, v) self.visible = v end
  -- ===== 同级排序（2026-11-02 修：此前这四个是**空函数**）=====
  -- 事故：这两个方法原本写成 `function n.SetAsLastSibling() end`（空函数、无返回值），
  -- 于是「调了没反应」被记成「本引擎 SetAsLastSibling 是空操作」，并写进了
  -- view_layers.lua:5 / render.lua:9 / view_title.lua:12 / main.lua:1881 四处注释。
  -- 真因是我们自己的 mock 把它实现成了 no-op。官方 rev223 声明：
  --   GetSiblingIndex(): integer（0..子数-1）
  --   SetSiblingIndex(index): boolean（数值越大通常越靠后、显示越靠上）
  --   SetAsFirstSibling() / SetAsLastSibling(): boolean（后者置顶）
  -- 且官方教程：月之六起「层级渲染(新)」按层级配置渲染、同级按创建时序（后创建在上）。
  -- 本 mock 的 __children 数组**末尾 = 最上层**（与真机 SetAsLastSibling 置顶一致）。
  function n.GetSiblingIndex(self)
    local p = self.__parent
    if not p then return 0 end
    for i = 1, #p.__children do
      if p.__children[i] == self then return i - 1 end
    end
    return 0
  end
  function n.SetSiblingIndex(self, index)
    local p = self.__parent
    if not p then return false end
    local kids = p.__children
    local n_ = #kids
    local idx = tonumber(index)
    -- 与官方一致：越界/非整数 ⇒ false（不静默夹取）
    if not idx or idx ~= math.floor(idx) or idx < 0 or idx > n_ - 1 then return false end
    local from = nil
    for i = 1, n_ do if kids[i] == self then from = i break end end
    if not from then return false end
    table.remove(kids, from)
    table.insert(kids, idx + 1, self)
    return true
  end
  function n.SetAsLastSibling(self)
    local p = self.__parent
    if not p then return false end
    return n.SetSiblingIndex(self, #p.__children - 1)
  end
  function n.SetAsFirstSibling(self)
    return n.SetSiblingIndex(self, 0)
  end
  function n.GetChild(self, name)
    for i = 1, #self.__children do
      if self.__children[i].name == name then return self.__children[i] end
    end
    return nil
  end
  function n.AddCursorEventListener(self, ev, fn) self.__cursors[tostring(ev)] = fn return true end
  -- 图元贴图：mock 也要能记录，否则 image 通道在 headless 里既不可断言也不会被 pcall 拦下报错
  -- （2026-10-31 实测：缺这一行时 P.failures() 会多出 setImage:rect/circle 两条假失败）
  function n.SetImage(self, src, id) self.imageSource = src self.imageId = id return true end
  function n.SetLocalRotation(self, x, y, z) self.rotX = x self.rotY = y self.rotZ = z return true end
  function n.AddKeyEventListener(self, ev, fn) self.__keys[tostring(ev)] = fn return true end
  if parent then
    parent.__children[#parent.__children + 1] = n
    n.__parent = parent
  end
  return n
end

M.new = function(spec)
  spec = spec or {}
  local mock = spec.mock == true
  local game = spec.game
  local root = spec.root
  local templates = spec.templates or {}
  local accepts = {}
  for k, v in pairs(DEFAULT_ACCEPTS) do accepts[k] = v end
  for k, v in pairs(spec.accepts or {}) do accepts[k] = v end

  local S = {
    seq = 0,
    guidOf = {},          -- tplKey -> 探测成功的 guid
    seqOf = {},           -- ctl -> 创建序号（真机对象不能挂字段，用侧表）
    failures = {},
    failSeen = {},
    logs = {},
    stats = { inst = 0, fails = 0, scanned = 0 },
  }
  local logSink = spec.logSink

  if mock then
    root = mockNode(spec, 'root', nil, 0)
  elseif not (game and root) then
    error('platform: 需要 { game, root } 或 { mock = true }')
  end

  local P = { mock = mock, root = root }

  -- 非交互底色与内容布局分开：父画布可能窄于可见窗口，stretch 不能证明全屏。
  -- 每侧出血 H/8（可配置），覆盖窗口相对父中心每侧最多该距离的偏差。
  -- 未读取物理 viewport；返回值只证明控件几何写入并完整读回，不证明真机像素。
  function P.fillBackdrop(ctl, w, h, bleed)
    if not ctl or not w or not h or w <= 0 or h <= 0 then return false end
    local pad = bleed or h / 8
    if pad < 0 then return false end
    local fields = { anchorMinX=.5, anchorMinY=.5, anchorMaxX=.5, anchorMaxY=.5,
      pivotX=.5, pivotY=.5, anchoredPositionX=0, anchoredPositionY=0,
      sizeDeltaX=w+2*pad, sizeDeltaY=h+2*pad }
    local wrote = pcall(function()
      ctl:SetAnchorMin(.5, .5)
      ctl:SetAnchorMax(.5, .5)
      ctl:SetPivot(.5, .5)
      ctl:SetSizeDelta(w+2*pad, h+2*pad)
      ctl:SetAnchoredPosition(0, 0)
    end)
    if not wrote then return false end
    for k, expected in pairs(fields) do
      local ok, actual = pcall(function() return ctl[k] end)
      if not ok or type(actual) ~= 'number' or math.abs(actual-expected) > .01 then
        return false
      end
    end
    return true, pad
  end

  -- ===== 全局实例台账 =====
  -- 引擎的实例上限（约 430）是**整个脚本**的总量，不是单个 render 实例的量。
  -- 只让 render 守自己那份是不够的：常驻 240 + 说明页 277 = 517 早已越界，
  -- 而每个 render 都觉得自己"才 277，没问题"。台账放在 platform——它是唯一
  -- 知道"到底建了几个控件"的地方。
  local liveCount = 0
  function P.liveCount() return liveCount end

  local function record(tag, err)
    local key = tostring(tag) .. '|' .. tostring(err)
    if S.failSeen[key] then return end
    S.failSeen[key] = true
    S.stats.fails = S.stats.fails + 1
    S.failures[#S.failures + 1] = { tag = tostring(tag), err = tostring(err) }
    P.log('platform fail ' .. tostring(tag) .. ' :: ' .. tostring(err))
  end

  function P.log(msg)
    msg = tostring(msg)
    S.logs[#S.logs + 1] = msg
    if logSink then logSink(msg) else print(msg) end
  end

  function P.logs() return S.logs end
  function P.failures() return S.failures end
  function P.stats() return S.stats end
  function P.seqOf(ctl) return ctl and S.seqOf[ctl] end

  function P.cap(ctl)
    if not ctl then return false, false, false end
    if ctl.__kind then
      return ctl.__kind == 'image', ctl.__kind == 'cursor', ctl.__kind == 'text'
    end
    local image, cursor, text = false, false, false
    pcall(function() if ctl.imageColor ~= nil then image = true end end)
    pcall(function() if type(ctl.AddCursorEventListener) == 'function' then cursor = true end end)
    pcall(function() if ctl.text ~= nil then text = true end end)
    -- 🔴 v6.20（2026-11-14 真机日志 22-19-07_3472 铁证）：真机上 textbox 的 `text` 字段**读不出来**
    -- （访问即抛错，pcall 静默吞掉）⇒ 上面的 text 恒 false。
    -- 后果链：rec45 探测 `tpl stext=1073742202` 通过（probeTextRaw 只要求"能实例化"），
    -- 而 rec50 `platform fail inst:stext :: all candidates rejected`（accept 要求 text）。
    -- **同一份代码两个判据**，真机上字面全灭：文字控件一个都建不出来、`bg pool n=0`（背景也没了）、
    -- 结算页无字、开局面板无字——用户截图里的"全是 bug"就是这个。
    -- 修法：text 判据加**结构特征兜底**。textbox 独有的可读字段（fontSize / textLayout /
    -- SetText 之类）只要有一个在，就是文字控件；只有全读不到才认定"不是文字"。
    if not text then
      pcall(function() if ctl.fontSize ~= nil then text = true end end)
      if not text then pcall(function() if ctl.textLayout ~= nil then text = true end end) end
      if not text then pcall(function() if ctl.fontColor ~= nil then text = true end end) end
    end
    return image, cursor, text
  end

  local function accept(tplKey, ctl)
    local need = accepts[tplKey] or 'any'
    if need == 'any' then return true end
    local image, cursor, text = P.cap(ctl)
    if need == 'image' then return image end
    if need == 'cursor' then return cursor and not image end
    if need == 'text' then return text end
    return true
  end
  -- 测试缝：把 accept 的判据暴露给契约测试（P7：真机 text 不可读时不得判死）
  P.acceptForTest = accept

  -- 所有实例化路径（mock / 真机缓存 / 真机候选扫描）都收口到这里 ⇒ 台账不会漏计
  local function register(ctl)
    S.seqOf[ctl] = S.seq
    S.seq = S.seq + 1
    S.stats.inst = S.stats.inst + 1
    liveCount = liveCount + 1
    return ctl
  end

  -- 按候选 guid 实例化；全灭时扫一段 GUID（真机导入后模板会重编号，写死的候选会过期）
  function P.inst(tplKey, parent)
    parent = parent or root
    if mock then
      local t = templates[tplKey] or { kind = 'image' }
      local n = mockNode(spec, t.kind or 'image', parent, S.seq)
      n.__tpl = tplKey
      register(n)
      return n, t.guid
    end
    local cached = S.guidOf[tplKey]
    if cached then
      local ok, ctl = pcall(function() return game.InstantiateClientUIControl(cached, parent) end)
      if ok and ctl then return register(ctl), cached end
      S.guidOf[tplKey] = nil
    end
    local cands = templates[tplKey] or {}
    -- 🔴 v6.22 诊断（真机文字全灭第二次返工的产物）：**候选表为空**和**候选被试完**是两回事，
    -- 前者是配置/键名问题（本次真因：config 叫 settleText、这里查 stext），后者才可能是能力判据问题。
    -- 旧代码两者最终都只打一句 `all candidates rejected`，于是上一轮我按能力判据去修，白改一轮。
    if #cands == 0 then
      P.log('tpl ' .. tplKey .. ' cands=0 :: templates 里没有这个键（键名不匹配？已定义: '
        .. (function()
             local ks = {}
             for k in pairs(templates) do ks[#ks + 1] = tostring(k) end
             table.sort(ks)
             return table.concat(ks, ',')
           end)() .. '）')
    end
    for i = 1, #cands do
      local g = cands[i]
      if type(g) == 'number' then
        local ok, ctl = pcall(function() return game.InstantiateClientUIControl(g, parent) end)
        if ok and ctl then
          if accept(tplKey, ctl) then
            S.guidOf[tplKey] = g
            P.log('tpl ' .. tplKey .. ' ok guid=' .. g)
            return register(ctl), g
          end
          local image, cursor, text = P.cap(ctl)
          P.log('tpl ' .. tplKey .. ' reject guid=' .. g .. ' image=' .. tostring(image)
            .. ' cursor=' .. tostring(cursor) .. ' text=' .. tostring(text))
          pcall(function() game.DestroyClientUIControl(ctl) end)
        end
      end
    end
    -- 兜底扫描（只在候选全灭时发生一次；结果缓存）
    -- ⚠ v6.22：上限必须覆盖**真机实际模板区**。原区间只到 1073742180，而实测
    -- 文字模板是 1073742202、容器模板 1073742210（真机日志 rec45/rec44）⇒ 探测失败时
    -- 兜底扫描永远扫不到它们。这类"区间写死"的兜底只能当最后保险，主路径必须靠候选表命中。
    local ranges = { { 1073741825, 1073741999 }, { 1073742100, 1073742299 } }
    for r = 1, #ranges do
      local rg = ranges[r]
      for g = rg[1], rg[2] do
        local ok, ctl = pcall(function() return game.InstantiateClientUIControl(g, parent) end)
        S.stats.scanned = S.stats.scanned + 1
        if ok and ctl then
          if accept(tplKey, ctl) then
            S.guidOf[tplKey] = g
            P.log('tpl ' .. tplKey .. ' scan ok guid=' .. g .. ' tried=' .. S.stats.scanned)
            return register(ctl), g
          end
          pcall(function() game.DestroyClientUIControl(ctl) end)
        end
      end
    end
    record('inst:' .. tplKey, 'all candidates rejected')
    return nil, nil
  end

  function P.destroy(ctl)
    if not ctl then return false end
    liveCount = math.max(0, liveCount - 1)
    if ctl.__kind then
      local p = ctl.__parent
      if p then
        for i = #p.__children, 1, -1 do
          if p.__children[i] == ctl then table.remove(p.__children, i) end
        end
      end
      ctl.__parent = nil
      return true
    end
    local ok, err = pcall(function() game.DestroyClientUIControl(ctl) end)
    if not ok then record('destroy', err) end
    S.seqOf[ctl] = nil
    return ok
  end

  function P.set(ctl, field, value)
    if not ctl then return false end
    -- 真机：对齐字段要枚举值不收字符串（模拟器两形态都收）
    if (field == 'horizontalAlignment' or field == 'verticalAlignment') and type(value) == 'string' then
      local e = (type(Enum) == 'table')
        and ((field == 'horizontalAlignment' and Enum.TextHorizontalAlignment) or Enum.TextVerticalAlignment)
        or nil
      if e and e[value] ~= nil then value = e[value] end
    end
    local ok, err = pcall(function() ctl[field] = value end)
    if not ok then record('set:' .. tostring(field), err) return false end
    return true
  end

  function P.get(ctl, field)
    if not ctl then return nil end
    local ok, v = pcall(function() return ctl[field] end)
    if not ok then return nil end
    return v
  end

  -- 真机方法签名严格：SetVisible 收 2 个实参会报 bad argument（尾 nil 也算一个）⇒ 按实参个数分发
  function P.call(ctl, method, a, b)
    if not ctl then return false end
    local ok, err
    if b ~= nil then
      ok, err = pcall(function() ctl[method](ctl, a, b) end)
    elseif a ~= nil then
      ok, err = pcall(function() ctl[method](ctl, a) end)
    else
      ok, err = pcall(function() ctl[method](ctl) end)
    end
    if not ok then record('call:' .. tostring(method), err) end
    return ok
  end

  -- ===== 官方控件填充（fillType + 方向 + 比例）=====
  -- 2026-11-30 用户两图铁证：真机上外圈永远满圈、水位 16% 却铺满整圆。渲染层只调了
  -- `SetFillRadial360(Top, amt)` / `SetFillVertical(Bottom, amt)`，而官方文档里
  -- **`fillType` 是独立的读写字段**（Enum.ImageFillType: Unused/Horizontal/Vertical/Radial90/180/360）。
  -- 模拟器 `scene.js` 的方法会顺手写 `fillType`，真机若不写就停在 Unused ⇒ 整图不裁。
  -- 修法：属性通道（fillType + 方向 + fillAmount）+ 方法通道，双保险；并回读一次写日志。
  local FILL_MODE = {
    v    = { typeName = 'Vertical',   enumName = 'ImageFillVerticalType',   attr = 'fillVerticalType',   method = 'SetFillVertical' },
    h    = { typeName = 'Horizontal', enumName = 'ImageFillHorizontalType', attr = 'fillHorizontalType', method = 'SetFillHorizontal' },
    r90  = { typeName = 'Radial90',   enumName = 'ImageFillRadial90Type',   attr = 'fillRadial90Type',   method = 'SetFillRadial90' },
    r180 = { typeName = 'Radial180',  enumName = 'ImageFillRadialType',     attr = 'fillRadialType',     method = 'SetFillRadial180' },
    r360 = { typeName = 'Radial360',  enumName = 'ImageFillRadialType',     attr = 'fillRadialType',     method = 'SetFillRadial360' },
  }
  -- 文档里 Enum.ImageFillType 的声明顺序（Unused 起算）——Enum 不存在时按数值兜底
  local FILL_TYPE_NUM = { Horizontal = 1, Vertical = 2, Radial90 = 3, Radial180 = 4, Radial360 = 5 }
  local fillSaid = {}

  local function enumTry(tblName, member)
    local ok, v = pcall(function() return Enum[tblName][member] end)
    if ok then return v end
    return nil
  end

  function P.fill(ctl, mode, fillType, amt)
    if not ctl then return false end
    local spec = FILL_MODE[mode] or FILL_MODE.v
    amt = tonumber(amt) or 0
    if amt < 0 then amt = 0 elseif amt > 1 then amt = 1 end
    -- ① 起点：字符串 → 枚举（真机方法严格收枚举；模拟器两种都收）
    if type(fillType) == 'string' then
      local ev = enumTry(spec.enumName, fillType)
      if ev ~= nil then fillType = ev end
    end
    -- ② 先切 fillType（关键：真机 SetFill* 只设"起点 + 比例"，不把图元切到 Filled）
    local ft = enumTry('ImageFillType', spec.typeName)
    P.set(ctl, 'fillType', (ft ~= nil) and ft or FILL_TYPE_NUM[spec.typeName])
    -- ③ 起点与比例（属性通道：方法失败也有救）
    P.set(ctl, spec.attr, fillType)
    P.set(ctl, 'fillAmount', amt)
    -- ④ 方法通道（官方文档主用法；模拟器只认这个）
    P.call(ctl, spec.method, fillType, amt)
    -- ⑤ 回读自证：每种 mode 只打一次 —— 真机日志里直接看 fill 是否吃进去
    if not fillSaid[mode] then
      fillSaid[mode] = true
      P.log(string.format('fill %s type=%s ft=%s amt=%s', tostring(mode), tostring(fillType),
        tostring(P.get(ctl, 'fillType')), tostring(P.get(ctl, 'fillAmount'))))
    end
    return true
  end

  -- 图元贴图（引擎内置六类）：MS.addShape 走的就是这条路。
  -- 胶囊的左右半圆靠 circle 图元，不做这一步就只能拿到矩形（圆角丢失）。
  local IMAGE_PRIMITIVES = { rect = 100001, circle = 100002, triangle = 100003,
    fourstar = 100004, fivestar = 100005, ring = 100006 }
  -- 旋转（花瓣/雷纹等斜装饰要用）：引擎接 SetLocalRotation(x, y, z)，单位度
  function P.setRotation(ctl, deg)
    if not ctl or not deg or deg == 0 then return false end
    local ok, err = pcall(function() ctl:SetLocalRotation(0, 0, deg) end)
    if not ok then record('setRotation', err) end
    return ok
  end

  function P.setImage(ctl, kindName, sourceName)
    if not ctl then return false end
    local id = IMAGE_PRIMITIVES[kindName] or IMAGE_PRIMITIVES.rect
    local src = sourceName or 'StaticReference'
    local enumT = (type(Enum) == 'table' and Enum.ImageSource) or nil
    local ok, err
    if enumT and enumT[src] ~= nil then
      ok, err = pcall(function() ctl:SetImage(enumT[src], id) end)
    end
    if not ok then
      ok, err = pcall(function() ctl:SetImage(src, id) end)
    end
    if not ok then record('setImage:' .. tostring(kindName), err) end
    return ok
  end

  function P.find(name)
    local r = root
    if not r then return nil end
    local ok, ctl = pcall(function() return r:GetChild(name) end)
    if ok then return ctl end
    return nil
  end

  function P.findIn(node, names)
    if not node then return nil end
    for i = 1, #names do
      local ok, child = pcall(function() return node:GetChild(names[i]) end)
      if ok and child then return child end
    end
    return nil
  end

  function P.onCursor(ctl, kindName, fn)
    if not ctl then return false end
    local enumT = (type(Enum) == 'table' and Enum.CursorEventType) or nil
    local ev = enumT and enumT[kindName] or nil
    local ok, err
    if ev ~= nil then
      ok, err = pcall(function() ctl:AddCursorEventListener(ev, fn) end)
    end
    if not ok then
      ok, err = pcall(function() ctl:AddCursorEventListener(kindName, fn) end)
    end
    if not ok then record('cursor:' .. tostring(kindName), err) return false end
    return true
  end

  -- 键位注册：真机要枚举值、模拟器收字符串 ⇒ 双形态回退。
  -- **诊断日志字面量是契约**（真机上它是唯一线索）：`listen ok <name> via enum|string` /
  -- `listen fail <name> :: <err>`。全工程只有这一份实现（input_map 直接注入 P）。
  local keyHandlers = {}
  function P.bindKey(name, fn)
    local enumKeys = (type(Enum) == 'table' and Enum.KeyEventType) or nil
    local ok, err, how
    if enumKeys and enumKeys[name] ~= nil then
      ok, err = pcall(function() root:AddKeyEventListener(enumKeys[name], fn) end)
      how = 'enum'
    end
    if not ok then
      ok, err = pcall(function() root:AddKeyEventListener(name, fn) end)
      how = 'string'
    end
    keyHandlers[name] = fn
    if ok then
      P.log('listen ok ' .. tostring(name) .. ' via ' .. tostring(how))
    else
      P.log('listen fail ' .. tostring(name) .. ' :: ' .. tostring(err))
      record('bindKey:' .. tostring(name), err)
    end
    return ok and true or false
  end

  -- 只在 mock 下有意义：模拟按下一个具名键（headless 复现输入类 bug 的入口）
  function P.pressKey(name)
    local fn = keyHandlers[name]
    if not fn then return false end
    fn()
    return true
  end

  function P.keys() return keyHandlers end

  function P.canvas()
    if mock then return spec.canvas and spec.canvas[1] or 1280, spec.canvas and spec.canvas[2] or 720 end
    local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
    if ok and w and h then return w, h end
    return 1280, 720
  end

  -- 浮层遮挡 = **把文字层移走**，不是把文字清空。
  -- 旧实现（v6.60/v6.61）拿影子账本记住"最后一次写进去的字符串"，关页后回放。那是补丁：
  --   ①构建期直写实例的常量（holdLab 的「暂存」）不进账本，空账本一回放就被抹掉；
  --   ②会复活**过期**的瞬时文案（局内关说明后把「四消 +800」重新贴回底栏，而状态早已不是它）；
  --   ③每个新的直写点都要记得补账本，同类问题必然复发。
  -- 本质是：浮层只是遮挡，文本值从头到尾不该被改写。所以只挪位置（官方属性可读可写），
  -- 关页后按原坐标挪回——内容、定时器、直写常量都不受影响，也就不需要账本。
  -- items[i] = { key=..., get=function()->x,y, set=function(x,y) }（get/set 同一坐标系）。
  function P.positionPark(parkY)
    local saved, hidden, lastItems = {}, false, {}
    local S = {}
    -- 每帧调用：第一次抓到原坐标就记住，之后只挪位（幂等，不覆盖已记的坐标）。
    -- 传 force=true 用于「画布变了 / HUD 重建了」：节点被重建后必须重新挪一次。
    function S.park(items, force)
      if hidden and not force then return 0 end
      lastItems = items or lastItems
      local n = 0
      for i = 1, #lastItems do
        local it = lastItems[i]
        local s = saved[it.key]
        if not s then
          local x, y = it.get()
          if type(x) == 'number' and type(y) == 'number' then
            s = { x, y }
            saved[it.key] = s
          end
        end
        if s then it.set(s[1], parkY) n = n + 1 end
      end
      hidden = true
      return n
    end
    -- 关页后原样挪回；返回真正归位的节点数（0 = 根本没藏过）。
    function S.restore()
      if not hidden then return 0 end
      local n = 0
      for i = 1, #lastItems do
        local it = lastItems[i]
        local s = saved[it.key]
        if s then it.set(s[1], s[2]) saved[it.key] = nil n = n + 1 end
      end
      hidden = false
      return n
    end
    -- 画布变化 / HUD 重建：旧坐标失效，清账重新抓（此时节点已在当前画布的新位置上）。
    function S.reset()
      saved, hidden = {}, false
      return S
    end
    -- 只丢指定前缀的账（例如横幅被 layout 重新摆过，要用新坐标作为归位点）。
    function S.forget(prefix)
      if not prefix then return S.reset() end
      for k in pairs(saved) do
        if tostring(k):sub(1, #prefix) == prefix then saved[k] = nil end
      end
      return S
    end
    function S.parked() return hidden end
    function S.count() local n = 0 for _ in pairs(saved) do n = n + 1 end return n end
    return S
  end

  return P
end

M.textMetrics = textMetrics

return M

end)()

local RND = (function()
--[[==========================================================================
 tetris/render.lua —— 描述 → 控件 的协调器（唯一把 node 变成引擎控件的地方）
 ----------------------------------------------------------------------------
 职责（只有这三件）：
   1) 按 layer 顺序**创建**新节点 ⇒ 层序不再依赖调用点顺序
   2) 按字段**增量更新**（值没变就不写控件 —— 60fps 下写 200 格会很贵）
   3) **销毁**本帧不再需要的节点（场景切换/收起）

 层序（2026-11-02 校正，见 view_layers.lua 头注释的官方出处）：
   官方：层级越大越靠上；同层级按创建时序、**后创建的在上**。
   本模块用**创建顺序**实现层号（Lua 侧没有设层级的 API）⇒ 建完才发现该「下沉」的节点
   无法原地重排；此时记 issue 并把节点建在当前层（可见但不合层序）——让 bug 暴露而不是静默。
   ⚠ 旧结论「SetAsLastSibling 在模拟器不准/是空操作」已作废：真因是 platform.lua 曾把
   SetAsLastSibling/SetAsFirstSibling 写成空函数。现在它们是真实现（SetSiblingIndex 家族，
   返回 boolean），**需要运行时重排可以直接用**，不必重建整棵树。
========================================================================]]

local M = {}

M.new = function(spec)
  spec = spec or {}
  local P = spec.platform
  local L = spec.layers
  if not P then error('render: 需要 spec.platform') end
  if not L then error('render: 需要 spec.layers（view_layers）') end
  local logger = spec.log or function() end

  -- 引擎实例上限（真机实测约 430，常驻约 240）：render 自己记账并在逼近时告警。
  -- 为什么放在这一层：一个屏的节点数从 20 涨到 290 是描述层的事，撞上限却是引擎层的事；
  -- 只有同时看到"当前在场实例数"的地方才能提前喊（否则表现为"某个控件凭空消失"）。
  local maxInstances = spec.maxInstances or 430
  local warnAt = spec.warnAt or 0.85
  local live = 0
  local warned = false

  local prev = {}        -- key -> { ctl = ctl, applied = {field=value}, node = node }
  local issues = {}
  local stats = { created = 0, updated = 0, destroyed = 0 }

  local R = {}

  local function layerOf(n)
    return L.order(n.layer or 'hud')
  end

  local function sorted(list)
    local arr = {}
    for i = 1, #list do arr[i] = list[i] end
    for i = 1, #arr do if arr[i].seq == nil then arr[i].seq = i end end
    table.sort(arr, function(a, b)
      local la, lb = layerOf(a), layerOf(b)
      if la ~= lb then return la < lb end
      if a.seq ~= b.seq then return a.seq < b.seq end
      return tostring(a.key) < tostring(b.key)
    end)
    return arr
  end

  local function parentCtlOf(n)
    if not n.parentKey then return P.root end
    local p = prev[n.parentKey]
    return p and p.ctl or P.root
  end

  -- 只写真正变化的字段（值比较；表用小序列化避免误判）
  local function setIfChanged(ctl, applied, field, value, writer)
    if applied[field] == value then return false end
    applied[field] = value
    if writer then writer() else P.set(ctl, field, value) end
    return true
  end

  local function applyFields(ctl, n, applied)
    local touched = false
    if n.size then
      local w, h = n.size[1] or 0, n.size[2] or 0
      local key = 'size:' .. w .. 'x' .. h
      if applied.__size ~= key then
        applied.__size = key
        P.call(ctl, 'SetSizeDelta', w, h)
        touched = true
      end
    end
    if n.pos then
      local x, y = n.pos[1] or 0, n.pos[2] or 0
      local key = x .. ',' .. y
      if applied.__pos ~= key then
        applied.__pos = key
        P.call(ctl, 'SetAnchoredPosition', x, y)
        touched = true
      end
    end
    if n.color ~= nil and setIfChanged(ctl, applied, 'imageColor', n.color) then touched = true end
    -- 图元形状（rect/circle/…）：胶囊两端要靠 circle 才是圆角；值变才重贴
    if n.image ~= nil then
      local shape = type(n.image) == 'table' and n.image.s or n.image
      if applied.__image ~= shape then
        applied.__image = shape
        if P.setImage then P.setImage(ctl, shape, type(n.image) == 'table' and n.image.source or nil) end
        touched = true
      end
    end
    if n.rot ~= nil and applied.__rot ~= n.rot then
      applied.__rot = n.rot
      if P.setRotation then P.setRotation(ctl, n.rot) end
      touched = true
    end
    -- 官方控件的**填充/遮罩**（文档：ClientUIControl.fillAmount + SetFillVertical / SetFillRadial360）：
    --   n.fill = { mode = 'v' | 'h' | 'r90' | 'r180' | 'r360', type = <Enum.ImageFill*Type 成员>, amount = 0..1 }
    -- 这是"水位"和"圆环进度"的正解：不用切条/拼点，直接把图元按比例裁出来（实机与模拟器同 API）。
    -- `r90`/`r180` 是**画弧线段**的手段：一条 ring + 四分之一扇形 = 一段圆弧描边（拱券就用它拼）。
    if n.fill ~= nil then
      local mode = n.fill.mode or 'v'
      local amt = tonumber(n.fill.amount) or 0
      if amt < 0 then amt = 0 elseif amt > 1 then amt = 1 end
      local key = mode .. ':' .. tostring(n.fill.type) .. ':' .. string.format('%.3f', amt)
      if applied.__fill ~= key then
        applied.__fill = key
        -- v6.57：走 P.fill 的双通道（fillType 属性 + SetFill* 方法），不再只调方法。
        -- 真机方法不会顺手写 fillType，只调方法的话图元停在 Unused ⇒ 整图不裁剪
        -- （用户 2026-11-30 两图：外圈永远满、水位铺满整圆）。
        P.fill(ctl, mode, n.fill.type, amt)
        touched = true
      end
    end
    if n.text ~= nil and setIfChanged(ctl, applied, 'text', n.text) then touched = true end
    if n.font ~= nil and setIfChanged(ctl, applied, 'fontSize', n.font) then touched = true end
    if n.fcolor ~= nil and setIfChanged(ctl, applied, 'fontColor', n.fcolor) then touched = true end
    if n.bg ~= nil and setIfChanged(ctl, applied, 'bgColor', n.bg) then touched = true end
    if n.align ~= nil and setIfChanged(ctl, applied, 'horizontalAlignment', n.align) then touched = true end
    if n.valign ~= nil and setIfChanged(ctl, applied, 'verticalAlignment', n.valign) then touched = true end
    if n.visible ~= nil and applied.__visible ~= n.visible then
      applied.__visible = n.visible
      P.call(ctl, 'SetVisible', n.visible)
      touched = true
    end
    return touched
  end

  local function create(n)
    local ctl = P.inst(n.tpl, parentCtlOf(n))
    if not ctl then
      issues[#issues + 1] = { code = 'R0', key = n.key, msg = '实例化失败 tpl=' .. tostring(n.tpl) }
      return nil
    end
    P.set(ctl, 'name', n.name or n.key)
    local applied = {}
    applyFields(ctl, n, applied)
    if n.cursor then
      for i = 1, #n.cursor do
        local kind = n.cursor[i]
        local fn = n.on and n.on[kind] or nil
        if fn then P.onCursor(ctl, kind, fn) end
      end
    end
    stats.created = stats.created + 1
    live = live + 1
    -- 上限是**全工程总量**：多个 render 实例（棋盘 / 覆盖屏 / 预览）各建各的，
    -- 只守自己那份会漏掉"240 常驻 + 277 手册 = 517"这种情况。platform 记总账。
    local total = (P.liveCount and P.liveCount()) or live
    if not warned and total >= maxInstances * warnAt then
      warned = true
      issues[#issues + 1] = { code = 'R2', key = n.key,
        msg = string.format('实例数逼近引擎上限：全工程在场 %d（本屏 %d）/ 上限 %d'
          .. '（场景切换应先 clear；上限约 430 是全脚本总量，不是单实例量）',
          total, live, maxInstances) }
    end
    return ctl, applied
  end

  -- 检查「新节点是否必须下沉到某个已存在节点之下」——引擎做不到，暴露出来
  local function checkOrder(n, builtMaxLayer, builtMinLayer)
    local la = layerOf(n)
    if la < builtMaxLayer then
      issues[#issues + 1] = { code = 'R1', key = n.key,
        msg = string.format('层序冲突：%s(层%d) 需建在已有节点(最高层%d)之下，引擎无法重排',
          tostring(n.key), la, builtMaxLayer) }
      return true
    end
    return false
  end

  function R.apply(list)
    local arr = sorted(list)
    local builtMax, prevMax = 0, 0
    for i = 1, #arr do
      local n = arr[i]
      local key = n.key or n.name
      local ent = prev[key]
      if ent then
        local touched = applyFields(ent.ctl, n, ent.applied)
        ent.node = n
        if touched then stats.updated = stats.updated + 1 end
        if ent.applied.__layer and ent.applied.__layer > layerOf(n) then
          checkOrder(n, ent.applied.__layer, 0)
        end
      else
        local ctl, applied = create(n)
        if ctl then
          checkOrder(n, builtMax, 0)
          if layerOf(n) > builtMax then builtMax = layerOf(n) end
          prev[key] = { ctl = ctl, applied = applied, node = n }
        end
      end
    end
    -- 销毁本帧不再需要的节点（浅层优先：父后于子销毁，这里简单倒序）
    local keep = {}
    for i = 1, #arr do keep[arr[i].key or arr[i].name] = true end
    local dead = {}
    for key in pairs(prev) do
      if not keep[key] then dead[#dead + 1] = key end
    end
    table.sort(dead)
    for i = 1, #dead do
      local ent = prev[dead[i]]
      if ent and ent.ctl then
        P.destroy(ent.ctl)
        stats.destroyed = stats.destroyed + 1
        live = live - 1
      end
      prev[dead[i]] = nil
    end
    return R
  end

  -- ===== 单节点按需增删（懒创建）=====
  -- 场景：双屏中缝装饰、结算浮层里的临时贴片——它们不该常驻（真机 SetVisible(false) 对
  -- 运行时实例不生效，常驻隐藏会露出来），也不能靠"重 apply 整屏"（那会把棋盘 200 格
  -- 颜色重置成底色，因为描述里不带当前棋盘内容）。
  -- 语义：spawn 只处理列表里这些 key（建或更新），**不做销毁扫描**；despawn 只销毁给定 key。
  function R.spawn(list)
    local arr = sorted(list)
    for i = 1, #arr do
      local n = arr[i]
      local key = n.key or n.name
      local ent = prev[key]
      if ent then
        applyFields(ent.ctl, n, ent.applied)
        ent.node = n
        stats.updated = stats.updated + 1
      else
        local ctl, applied = create(n)
        if ctl then prev[key] = { ctl = ctl, applied = applied, node = n } end
      end
    end
    return R
  end

  function R.despawn(keys)
    if type(keys) == 'string' then keys = { keys } end
    for i = 1, #keys do
      local ent = prev[keys[i]]
      if ent then
        if ent.ctl then
          P.destroy(ent.ctl)
          stats.destroyed = stats.destroyed + 1
          live = math.max(0, live - 1)
        end
        prev[keys[i]] = nil
      end
    end
    return R
  end

  function R.rebuild(list)
    for key, ent in pairs(prev) do
      if ent.ctl then P.destroy(ent.ctl) end
      prev[key] = nil
    end
    live = 0
    stats.destroyed = stats.destroyed + 1
    return R.apply(list)
  end

  function R.controls()
    local map = {}
    for key, ent in pairs(prev) do map[key] = ent.ctl end
    return map
  end

  function R.get(key)
    local ent = prev[key]
    return ent and ent.ctl or nil
  end

  -- 外部写入通道：老代码里散落的 paint/抖屏等直接写控件，走这里才能让缓存保持诚实
  -- （否则下一帧 apply 会因为「缓存说没变」而跳过本该生效的写入）
  function R.write(key, field, value)
    local ent = prev[key]
    if not ent then return false end
    ent.applied[field] = value
    return P.set(ent.ctl, field, value)
  end

  function R.writePos(key, x, y)
    local ent = prev[key]
    if not ent then return false end
    ent.applied.__pos = x .. ',' .. y
    return P.call(ent.ctl, 'SetAnchoredPosition', x, y)
  end

  -- 只读拿控件（给既有的 ui.lua/fx.lua 之类还按 ctl 句柄工作的代码用）
  function R.ctl(key)
    local ent = prev[key]
    return ent and ent.ctl or nil
  end

  function R.issues() return issues end

  function R.stats() return stats end

  -- 清空全部控件：重场景（帮助页 271–289 节点）进入前必须先调它，否则 240+280 撞 430 上限
  function R.clear()
    for key, ent in pairs(prev) do
      if ent.ctl then P.destroy(ent.ctl) end
      prev[key] = nil
    end
    live = 0
    warned = false
  end

  function R.live() return live end

  -- ===== 运行时提层（官方 sibling API；2026-11-02 新增）=====
  -- 场景：同一屏里「底板/胶囊」先建、「标签/文字」后建，但业务上要求标签压在底板上。
  -- 官方 :4803「SetSiblingIndex(index)……数值越大通常越靠后、显示越靠上」、
  --      :4821-4829 SetAsFirstSibling/SetAsLastSibling。
  -- 本函数的语义 = 「把 key 这个节点在同级里提到最上（= 最后绘制）」。
  -- 返回 true=真的调成功（可断言）；false=节点不存在或无父级。
  -- ⚠ 只在**同一父级**内有效（跨父级要由构造层保证，见 view_settle 的 capLabel 注释）。
  function R.raise(key)
    local ent = prev[key]
    if not ent or not ent.ctl then return false end
    return P.call(ent.ctl, 'SetAsLastSibling') == true
  end

  -- 按给定顺序把一串 key 依次提到最上（后面的最后提 ⇒ 最终最上）
  function R.raiseAll(keys)
    local okAll = true
    for i = 1, #keys do
      if not R.raise(keys[i]) then okAll = false end
    end
    return okAll
  end

  return R
end

return M

end)()

local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
local W, H, R = 1600, 900, nil

local function split(s, sep)
  local out, cur = {}, ''
  for i = 1, #s do
    local ch = s:sub(i, i)
    if ch == sep then out[#out + 1] = cur; cur = '' else cur = cur .. ch end
  end
  out[#out + 1] = cur
  return out
end
local function text(w, h, ax, ay, s, font, color, align)
  local ctl = game.InstantiateClientUIControl(G_STEXT, R)
  if not ctl then return nil end
  h = math.max(h, math.floor((font or 16) * 1.45 + 4) + 4)
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(ax - W / 2, H / 2 - ay) end)
  pcall(function() ctl.text = s end)
  pcall(function() ctl.fontSize = font or 16 end)
  pcall(function() ctl.fontColor = color end)
  pcall(function() ctl.horizontalAlignment = align or 'Middle' end)
  return ctl
end
local function block(w, h, ax, ay, color)
  local ctl = game.InstantiateClientUIControl(G_CELL, R)
  if not ctl then return nil end
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(ax - W / 2, H / 2 - ay) end)
  if color then pcall(function() ctl.imageColor = color end) end
  return ctl
end
function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_final: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('MP_FINAL_ERR :: ' .. tostring(errB)) end
end
function OnUpdate(dt) end
function OnDestroy() end

function build()
  local p = split(SPEC, '-')
  local mode, players, viewer = p[1], tonumber(p[2]) or 4, p[3] or 'P1'
  local isPvp = (mode == 'pvp')
  -- platform 的 templates 要**候选表（数组）**，不是单个 guid（platform.lua 会取 #cands）
  local PT = PLT.new({ game = game, root = R, templates = { cell = { G_CELL }, stext = { G_STEXT } } })
  local CH = CFG.THEME
  local TXT, SUB, CARD = CH.textMain, CH.textSub, CH.card

  local theme = CFG.MODE_THEME[isPvp and 'pvp' or 'coop']
  local S = CFG.viewScale(W, H, false)
  local CELL = math.floor(CFG.CELL * S + 0.5)
  local GAP = math.max(2, math.floor(CFG.GAP * S + 0.5))
  local PITCH = CELL + GAP
  local top, band = 44, 132
  local maxPitch = math.floor((H - top - band) / 20)
  if PITCH > maxPitch then PITCH = maxPitch; CELL = PITCH - GAP end

  local np = isPvp and (math.floor(players / 2) <= 2 and 1 or math.floor(math.floor(players / 2) / 2)) or math.floor(players / 2)
  if np < 1 then np = 1 end
  local plCols = CFG.COLS + 2 * (np - 1)
  local aiCols = isPvp and plCols or CFG.COLS
  local bh = 20 * PITCH
  local topY = top + (H - top - band - bh) / 2

  -- 底
  block(W, H, W / 2, H / 2, theme.bg)

  -- 两盘
  local gapX = math.floor(70 * S)
  local totalW = (plCols + aiCols) * PITCH + gapX
  local left = (W - totalW) / 2
  local ax0 = left + plCols * PITCH / 2
  local bx0 = left + plCols * PITCH + gapX + aiCols * PITCH / 2
  local TEAM_B, TEAM_R = C(255, 88, 132, 220), C(255, 224, 92, 92)
  local frameA = isPvp and TEAM_B or theme.frame
  local frameB = isPvp and TEAM_R or CFG.MODE_THEME['ai-battle'].frame

  local function board(cx, cols, frame)
    local bw = cols * PITCH
    block(bw, bh, cx, topY + bh / 2, CFG.COL_EMPTY)
    for c = 1, cols - 1 do block(2, bh, cx - bw / 2 + c * PITCH, topY + bh / 2, theme.plate) end
    for r = 1, 19 do block(bw, 2, cx, topY + r * PITCH, theme.plate) end
    block(bw + 4, 2, cx, topY, frame)
    block(bw + 4, 2, cx, topY + bh, frame)
    block(2, bh + 4, cx - bw / 2 - 1, topY + bh / 2, frame)
    block(2, bh + 4, cx + bw / 2 + 1, topY + bh / 2, frame)
  end
  board(ax0, plCols, frameA)
  board(bx0, aiCols, frameB)

  -- 活动块：每对一块
  local PAIRC = { C(255, 88, 100, 224), C(255, 226, 108, 60), C(255, 150, 96, 220), C(255, 72, 186, 130) }
  local SH = { T = { {1,1},{1,2},{1,3},{2,2} }, O = { {1,1},{1,2},{2,1},{2,2} },
               S = { {1,2},{1,3},{2,1},{2,2} }, L = { {1,1},{1,2},{1,3},{2,1} } }
  local PC = { T = CFG.COL_PURPLE, O = CFG.COL_YELLOW, S = CFG.COL_GREEN, L = CFG.COL_ORANGE }
  local ord = { 'T', 'O', 'S', 'L' }
  local function drawPiece(cx, cols, r, c, name)
    local bw = cols * PITCH
    for _, cc in ipairs(SH[name]) do
      block(CELL, CELL, cx - bw / 2 + (c + cc[2] - 1 - 0.5) * PITCH,
        topY + (r + cc[1] - 1 - 0.5) * PITCH, PC[name])
    end
  end
  for i = 1, np do
    local c = math.floor((i - 0.5) * plCols / np) + 1
    local r = 6 + (i % 2) * 3
    local nm = ord[(i - 1) % 4 + 1]
    drawPiece(ax0, plCols, r, c, nm)
    local bw = plCols * PITCH
    text(80, 18, ax0 - bw / 2 + (c - 0.5) * PITCH, topY + (r - 0.5) * PITCH - 24,
      'P' .. (i * 2 - 1) .. (i * 2), 12, PAIRC[i])
    if isPvp then                                   -- 红队同位置镜像一块
      local cB = plCols - c + 1
      drawPiece(bx0, aiCols, r, cB, nm)
      local bwB = aiCols * PITCH
      text(80, 18, bx0 - bwB / 2 + (cB - 0.5) * PITCH, topY + (r - 0.5) * PITCH - 24,
        'P' .. (np * 2 + i * 2 - 1) .. (np * 2 + i * 2), 12, PAIRC[i])
    end
  end

  -- HUD（现网口径）
  local hudX = left - 160
  text(340, 24, hudX, topY + 22, '得分 1240　消行 9　等级 2　已填 37', 15, TXT)
  text(240, 24, hudX, topY + 54, '最高 4820', 15, TXT)
  -- 每对一个「下一个」：竖排在右侧（最多 4 对，8 人）
  local pvX = W - 78
  text(150, 18, pvX, 152, '下一个（每对）', 11, SUB)
  for i = 1, np do
    local py = 182 + (i - 1) * 74
    text(70, 16, pvX - 52, py, 'P' .. (i * 2 - 1) .. (i * 2), 10, PAIRC[i])
    local nm = ord[i % 4 + 1]
    for _, cc in ipairs(SH[nm]) do
      block(math.floor(CELL * 0.62), math.floor(CELL * 0.62),
        pvX - 10 + (cc[2] - 1) * (CELL * 0.64), py + (cc[1] - 1) * (CELL * 0.64), PC[nm])
    end
  end
  text(200, 20, bx0, topY - 14, isPvp and '红队' or 'AI · 固定难度', 13, isPvp and TEAM_R or SUB)
  text(200, 20, ax0, topY - 14, isPvp and '蓝队' or ('玩家 · ' .. plCols .. ' 列'), 13, isPvp and TEAM_B or SUB)

  -- AI 自己的得分面板（现网 dual 右侧那组）
  text(200, 20, bx0, topY + bh + 26, isPvp and '红队战况' or 'AI 盘', 13, isPvp and TEAM_R or SUB)
  text(240, 20, bx0, topY + bh + 52, '得分 0　消行 0', 12, SUB)
  text(240, 20, bx0, topY + bh + 76, '等级 1　落块 1', 12, SUB)

  -- 顶部按钮（现网同款位置）
  text(110, 28, 80, 30, '角色', 14, TXT)
  text(260, 24, W - 400, 30, '结算 · 剩 0:51', 13, TXT)
  text(110, 28, W - 240, 30, '回主页', 14, TXT)
  text(90, 28, W - 110, 30, '说明', 14, TXT)

  -- ===== 技能区：自己那一对 → view_skill 原样画；别人 → 名字 + 小环 =====
  local KITI = KIT.new({ layers = LAY })     -- view_kit 要给**实例**（main.lua:6054 同口径）
  local suite = SKV.new({ config = CFG, layers = LAY, kit = KITI, copy = CFG.COPY })
  local brS = RND.new({ platform = PT, layers = LAY, log = function() end })
  local okZ, zon = pcall(function()
    return suite.zone { canvas = { W, H }, device = 'pc', scale = S, state = 'ready', lv = 1, keyLabel = 'Z', place = 'left' }
  end)
  if okZ and type(zon) == 'table' then
    local okA, errA = pcall(function() brS.apply(zon) end)
    print('SKZONE nodes=' .. #zon .. ' apply=' .. tostring(okA) .. (okA and '' or (' :: ' .. tostring(errA))))
  else
    print('SKZONE FAILED :: ' .. tostring(zon))
  end
  -- 别人：小环 + 名字（用户裁决：简化、与名字牌合并）
  local chipY, cx0 = H - 84, W - 250
  local k = 0
  for i = 1, np do
    local lab = 'P' .. (i * 2 - 1) .. (i * 2)
    local mine = ('P' .. (viewer:gsub('P', '')) .. '1')
    mine = (viewer == 'P1') and 'P12' or (viewer == 'P3' and 'P34' or (viewer == 'P5' and 'P56' or 'P78'))
    if lab ~= mine then
      k = k + 1
      local cxx = cx0 + (k - 1) * 78
      -- 同款小圆盘：外环 + 深底 + 名字；不再用白方块（用户：太敷衍）
      block(40, 40, cxx, chipY, C(255, 190, 214, 200))
      block(32, 32, cxx, chipY, C(255, 34, 58, 38))
      text(56, 16, cxx, chipY + 26, lab, 11, PAIRC[i])
      text(46, 14, cxx, chipY + 40, 'Lv1', 9, SUB)
    end
  end
  text(1100, 20, W / 2, H - 14, '← → 移动 · ↑ 旋转 · ↓ 软降 · 空格 直落 · G 暂存 · Z 技能 · H 说明', 12, SUB)
end
