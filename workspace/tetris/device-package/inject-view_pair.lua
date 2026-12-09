--[[==========================================================================
 tetris/view_pair.lua —— 对单元面板 / 名字牌 / 观战徽章的**纯描述**（opts → node 数组）
 ----------------------------------------------------------------------------
 只回答一个问题：「这一帧在哪个矩形/圆里画什么颜色、写哪几个字」。
 不创建控件、不读引擎时间、不 require 任何 tetris 模块（config / layers / kit 由 spec 注入）。
 契约：Lua 5.3；不 print；不调用引擎 API；chunk 顶层只有表与函数；return M。

 ----------------------------------------------------------------------------
 一、为什么是"板 + 行 + 牌"三个入口（设计 v7 §5.2 / §5.3 / §5.4 / §13 G3 G5 G8 G9）
   ① **对单元（plate）**：充能/技能/状态挂在一个**虚拟合作单元** P12 上，不挂会消失的方块
      （v5 的翻案结论）。所以它是常驻 HUD，不是一个跟随方块飘的标签。
   ② **一行（row）**：4 个对单元沿玩家盘下缘排一条。位置**由调用方传入的棋盘矩形反解**，
      本模块不写死任何绝对坐标 —— 盘宽随对数从 10 列变到 16 列，写死必错（G9/G10）。
   ③ **名字牌（nameTag）**：P12 + 两名玩家（★旋转手 / ▲行动手）+ 角色名 + 编号，
      状态徽章挂在牌上（G5/G8 的落点）。观战者用 spectator()，**不显示操作键位**（§5.4）。

 ----------------------------------------------------------------------------
 二、盘下 110px 的算术（本卡最容易被忽略的硬约束，出图前先算）
   现役 pc-16-9：viewScale(1600,900)=1.25 ⇒ CELL=31、PITCH=34（被 (H-top-band)/20 夹过），
   20 行 ⇒ 盘高 680 ⇒ **盘上、盘下各只剩 110 屏px**（不是设计稿上看着那么宽）。
   于是：
     · 4 个对单元必须落在 150–190 设计px 里（§5.2）⇒ **每对只有 40px 宽**
       （d=30 图标 + gap=10）。40px 宽装不下 4 个汉字：font 11 时 4×11=44 > 40，
       相邻面板的两行字会**逐字相撞**。所以 plate 上只用 **2–3 字短形**
       （充能中 / 可释放 / 释放中 / 等待 / 托住 / 全控 / 离线），
       全称（等待出块 / 等队友让位 / 全控中 / 已离线）放**名字牌徽章**——
       这正是 §5.2"状态行"与 §5.3"名字牌旁徽章"两个位置的分工，不是二选一。
     · plate 总高 = 环 34 + 状态 22 ≈ 58 设计px（≈73 屏px）⇒ 盘下 110px 装得下"对单元行 +
       键位行"（出图场景只把棋盘上抬 16px）。本模块只吃传入的盘底，不猜画布高度。
     · 磁铁效应：名字牌塞不进盘下（v7 G5 未决点）⇒ 本轮把名字牌放**左侧空带竖排**，
       plate 守"盘下缘"。layout 取舍写在这里，改动时请连着 §5.2 的位置口径一起改。

 ----------------------------------------------------------------------------
 三、颜色：对色 4 套的唯一来源是 config 的方块色板
   config.COL_CYAN / COL_ORANGE / COL_PURPLE / COL_GREEN = 青 / 橙 / 紫 / 绿。
   为什么不用 mp_final 里那份手写 PAIRC（88,100,224 等）：那是原型自造色，config 里没有，
   于是"方块上的 P12 小字"与"面板上的 P12 标签"会漂成两种青（同一事实两处表达）。
   为什么不用 MODE_THEME.coop.accent：那是**双人合作模式色**（冰蓝），不是对色（见 view_fx 同款教训）。
   所有颜色都按**不透明预混**给出（alpha 恒 255）：真机 imageColor 的 A 通道不可靠
   （config v5.42 实测），半透明要靠"往底色里混"表达，见 mix()。

 ----------------------------------------------------------------------------
 四、文案：单一来源（config.COPY），本文件只有一张**缺省表**与一份**键名契约**
   所有字符串走 S.copy('mp.pair.…')：**先查注入的 config.COPY，缺键才用 M.TEXT 缺省**。
   M.COPY_KEY 把语义位映射到点路径 —— 接线上游只要在 config.COPY 里补 mp.pair 段
   （17 条），本模块**零改动**就会改用；测试用"给 config.COPY 塞 mp 段 → 输出逐字跟着变"
   证明这条通道，另有一条源码扫描断言：每个状态词在整份文件里只出现一次（M.TEXT 那行），
   draw 路径里没有第二份文案。
   为什么缺省暂时放这里：config.lua 不在 task-2 的写域（多人并行），迁走只需补一段数据。

 ----------------------------------------------------------------------------
 五、状态互斥（§5.3 / §13 G8）
   一个对同一时刻只能挂一个徽章：离线 > 全控中 > 被托住 > 等待出块（优先级写死在一处：
   S.badgeOf）。四者之外的充能/满/释放是**技能态**（S.stateOf），与徽章正交：
   "被托住且充能中" 是合法组合（徽章=等队友让位，环=充能进度）。
   掉线灰 = 全盘灰（COL_GRAY），不再用彩色 —— 灰色在浅底上仍然可读，且不与任何对色撞。

 ----------------------------------------------------------------------------
 六、节点预算（真机实例上限约 430，见 view_fx 头注释）
   单个 plate ≤ 6 个节点（环轨 / 亮弧 / 倒计时 / P12 / 状态行，自己那一对多一圈高亮环），
   nameTag ≤ 14，spectator = 7。4 对满员：4×6 + 4×14 + 7 = 87 —— 远低于 430，
   剩下的留给棋盘/字/特效（出图实测整屏 443 节点，大头是 view_skill 的官方图标拟合 ≈100）。
   （判据写在测试里：4 对时本模块产出的节点总数 < 430，且单 plate ≤ 8。）

 坐标口径：**画布中心原点、y 向上**（与 view_* / view_skill / mp_common 一致）。
 层名只取 view_layers 的 L.*；文字框高按引擎判据 h = ceil(font×1.45+6) 反推。
========================================================================]]

local M = {}

M.VERSION = 'v1.0-mppair'

-- ===== 语义层（写错当场报错；数字只在 view_layers 里出现一次）=====
M.LAYER = { shape = 'hud', text = 'hud', badge = 'hud', spec = 'toast' }

-- ===== 节点角色（将来接热区/交互时按 role 找，不靠 key 命名约定）=====
-- 按钮形态的节点（技能图标盘/高亮环）标 role='skill'：目前只做视觉描述，不建热区。
M.ROLE = {
  skill = 'skill',       -- 技能图标位（按钮形态；将来热区挂这里）
  tag = 'tag',           -- P12 标签文字 / 芯片
  status = 'status',     -- 面板状态行
  nameTag = 'nameTag',   -- 名字牌卡底/描金线
  player = 'player',     -- 名字牌上的玩家行
  badge = 'badge',       -- 状态徽章
  spectator = 'spectator',        -- 观战徽章
  spectatorHint = 'spectatorHint', -- 观战提示（替代键位行）
  pieceTag = 'pieceTag', -- 方块上的同色 P12 小字（§5.1 同一套编码）
}

-- ===== 几何（**设计单位**，全部乘 k；改版面只改这三张表）=====
-- plate：图标直径 30（v7 §5.2 的 26–30）、间距 10 ⇒ 每对占 40，4 对 = 150（落在 150–190 内）。
M.PLATE = {
  d = 30,            -- 技能图标直径
  gap = 10,          -- 相邻对单元的间距（4 对 ⇒ 4×40-10 = 150）
  ring = 1.14,       -- 外圈充能环直径 / d（26–30 的图标位 + 外圈环）
  halo = 1.30,       -- 自己那一对的高亮圈直径 / d（要大于 ring；上限由 40px 槽宽夹住，>1.33 会与邻面板相撞）
  drop = 6,          -- 面板顶沿距盘底的距离（不许压棋盘）
  gapY = 2,          -- 图标与上下两行文字的间距
  pad = 2,           -- 文字框两侧留白（框宽 = 40 - 2×2 = 36）
  font = 10,         -- 标签/状态行设计字号
  minFont = 11,      -- 引擎小字号会静默回落 ⇒ 给下限（view_skill 同款教训）
}

-- nameTag：176 设计宽 × 76 高。宽度的来源：左侧 P12 芯片 50 + 右端徽章 92 + 一行玩家字
-- （"★ 1号 · 纳西妲 · 旋转手" 在 font 11 时约 119px）⇒ 176 刚好，再窄就必须砍角色名。
M.NAME = {
  w = 176, h = 76, pad = 8,
  chipW = 50, chipH = 24, chipFont = 11,
  badgeW = 92, badgeH = 22, badgeFont = 11,
  font = 11, chipDy = 26, line1Dy = -2, line2Dy = -24,  -- 芯片/徽章行在上，两行玩家在下
  -- ⚠ 这三个偏移是**版面判据**：芯片(高 24)底沿 = 26-12 = +14，第一行文字(高 22)顶沿 = -2+11 = +9
  --   ⇒ 留 5px 净空。出图实测过一次「芯片与第一行字叠在一起」（偏移取 25/20 时），别再靠近。
}

-- spectator：右上角一枚 + 底部一行提示（不显示键位）。
M.SPEC = {
  w = 188, h = 34, font = 12, marginX = 112, marginY = 76,
  hintW = 520, hintH = 26, hintFont = 12, hintMargin = 14,
}

-- pieceTag：方块上的同色 P12 小字 + 可选半透明描边（被托住时）
-- pieceTag 只有一行同色小字：**不画常驻光环/白底**（用户 2026-12-07：「拖住时这个圆圈好土，
-- 不用常驻特效，给碰到的方块轻抖 + 碰撞音效就行」）。接触反馈走 view_fx.collide（闪白+轻抖）
-- + view_fx.sfxFor('hit')，本模块不承担。)
M.PIECE = { w = 64, font = 10, gap = 2 }   -- gap = 标签底边与方块顶边的净距（设计单位）

-- ===== 文案键名契约（语义位 → config.COPY 的点路径）=====
M.COPY_KEY = {
  tagFmt = 'mp.pair.tagFmt',
  lineRot = 'mp.pair.line.rot',
  lineAct = 'mp.pair.line.act',
  cdFmt = 'mp.pair.cdFmt',
  status = {
    charge = 'mp.pair.status.charge', ready = 'mp.pair.status.ready',
    take = 'mp.pair.status.take', wait = 'mp.pair.status.wait',
    held = 'mp.pair.status.held', allctl = 'mp.pair.status.allctl',
    offline = 'mp.pair.status.offline',
  },
  badge = {
    wait = 'mp.pair.badge.wait', held = 'mp.pair.badge.held',
    allctl = 'mp.pair.badge.allctl', offline = 'mp.pair.badge.offline',
  },
  specFmt = 'mp.pair.spectate.fmt',
  specHint = 'mp.pair.spectate.hint',
}

-- ===== 缺省文案（**只在 config.COPY.mp.pair 缺键时兜底**）=====
-- 2026-12-07 用户裁决「文案要走单一来源」：17 条已搬进 lua/tetris/config.lua 的 COPY.mp.pair
-- （改文案只改那儿）。本表保留只为三件事：① 契约自检（M.COPY_KEY 的每条路径都有一条缺省，
-- 测试 ③-5）；② 迁移期分批补文案时不会整屏空白（测试 ③-10）；③ 单测不依赖 config 的当前内容。
-- **新增状态词的正确做法**：先在 config.COPY.mp.pair 加，再来这里补一条同路径兜底。
-- 短形来自 v7 §5.2 的状态行（面板只有 40px 宽），全称来自 §5.3 的名字牌徽章。
M.TEXT = {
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
  },
}

-- 观战者没有键位：调用方据此**整行不画**键位提示（§5.4）。写在家这里，避免各处各判。
M.SPECTATOR = { hideKeys = true }

-- 点路径解析（纯函数，测试直接调；copy 为 nil 时返回 nil）
M.resolve = function(copy, path)
  local cur = copy
  if type(path) ~= 'string' then return nil end
  for part in string.gmatch(path, '[^.]+') do
    if type(cur) ~= 'table' then return nil end
    cur = cur[part]
  end
  return cur
end

-- 收集一张表的全部字符串叶子 → { ['a.b.c'] = value }（测试用来核对契约覆盖）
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

M.new = function(spec)
  spec = spec or {}
  local cfg = spec.config or {}
  local L = spec.layers
  local K = spec.kit              -- view_kit 实例（可选；给了就复用它造文字节点）
  local COPY = spec.copy or {}    -- config.COPY（**唯一文案来源**）
  local S = {}

  -- 层名写错当场报错（与 view_fx 同款守卫）
  if L and L.order then
    for _, name in pairs(M.LAYER) do L.order(name) end
  end
  local function layerOf(name)
    if L and L.order then return L.order(name) end
    return 40
  end
  S.order = function(name) return layerOf(name or M.LAYER.shape) end

  local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
  S.C = C
  local function parts(c)
    local v = c or 0
    if v < 0 then v = v + 4294967296 end
    return math.floor(v // 16777216) % 256, (v // 65536) % 256, (v // 256) % 256, v % 256
  end
  local function clamp01(x)
    x = tonumber(x) or 0
    if x < 0 then return 0 elseif x > 1 then return 1 end
    return x
  end
  S.clamp01 = clamp01

  -- 不透明预混：c1 向 c2 混 k（真机半透明不可靠 ⇒ 一切"淡色"都算成不透明色）
  local function mix(c1, c2, k)
    local _, r1, g1, b1 = parts(c1)
    local _, r2, g2, b2 = parts(c2)
    return C(255, math.floor(r1 + (r2 - r1) * k + 0.5),
      math.floor(g1 + (g2 - g1) * k + 0.5), math.floor(b1 + (b2 - b1) * k + 0.5))
  end
  S.mix = mix

  local TH = cfg.THEME or {}
  local MT = (cfg.MODE_THEME and cfg.MODE_THEME.coop) or {}
  S.COLOR = {
    -- 对色 4 套（唯一来源 = config 的方块色板；缺省给 null 时仍能跑，测试会断言必须有）
    pair = { cfg.COL_CYAN, cfg.COL_ORANGE, cfg.COL_PURPLE, cfg.COL_GREEN },
    -- 技能色（小草神绿）：优先注入 view_skill.COLOR.green，缺省写同一个值（避免又冒出别的绿）
    skill = spec.skillColor or C(255, 127, 207, 106),
    gold = TH.gold or C(255, 232, 200, 138),
    goldDeep = TH.goldDeep or C(255, 185, 138, 60),
    gray = cfg.COL_GRAY or C(255, 146, 158, 178),
    card = TH.card or C(255, 255, 255, 255),
    wall = TH.wall or C(255, 247, 252, 255),
    edge = TH.cardEdge or C(255, 231, 213, 174),
    ink = TH.textMain or C(255, 62, 74, 99),
    sub = TH.textSub or C(255, 74, 84, 100),
    dim = TH.textDim or C(255, 86, 95, 108),
    bg = spec.bg or MT.bg or TH.scrim or C(255, 238, 249, 255),
  }
  S.COLOR.skillDark = mix(S.COLOR.skill, S.COLOR.ink, 0.42)
  S.COLOR.inkOnDark = C(255, 255, 255, 255)

  -- 对色取值（1 基；>4 回绕 —— 同屏最多 4 对，回绕只是防御）
  S.pairColor = function(i)
    local t = S.COLOR.pair
    local n = #t
    if n == 0 then return S.COLOR.gray end
    i = math.floor(tonumber(i) or 1)
    if i < 1 then i = 1 end
    return t[(i - 1) % n + 1]
  end

  -- ===== 文案解析（config.COPY 优先，缺键回落 M.TEXT）=====
  S.copy = function(path)
    local v = M.resolve(COPY, path)
    if v == nil then v = M.resolve(M.TEXT, path) end
    return v
  end
  S.hasCopy = function(path) return M.resolve(COPY, path) ~= nil end

  -- ===== 字号（设计 → 设备；下限 11）=====
  local function fontOf(design, k)
    local r = math.floor((tonumber(design) or 10) * (k or 1) + 0.5)
    if r < M.PLATE.minFont then r = M.PLATE.minFont end
    return r
  end
  S.fontOf = fontOf

  -- ===== 节点工厂 =====
  local function shape(key, x, y, w, h, color, s, layer, role)
    local n = { key = key, name = key, layer = layer or M.LAYER.shape, tpl = 'cell',
      pos = { x, y }, size = { w, h }, color = color, role = role }
    if s then n.image = { s = s } end
    return n
  end
  S.shape = shape

  -- 文字节点：注入 view_kit 时走 K.text（单一 node 形状来源），否则用同一公式自建。
  -- 框高口径 = view_kit.textMinH = ceil(font×1.45+6) ≥ 引擎判据 font×1.45+4。
  local function label(key, x, y, w, str, font, color, layer, role, align)
    local node
    if K and K.text then
      node = K.text { key = key, x = x, y = y, w = w, text = str, font = font,
        color = color, layer = layer or M.LAYER.text, align = align or 'Middle' }
      node.role = role
    else
      local h = math.ceil(font * 1.45 + 6)
      node = { key = key, name = key, layer = layer or M.LAYER.text, tpl = 'stext',
        pos = { x, y }, size = { w, h }, text = str, font = font, fcolor = color,
        bg = 0,   -- 透明：模板 stext 缺省白底会挡住背后内容（与 K.text 缺省一致）
        align = align or 'Middle', valign = 'Middle', role = role }
    end
    return node
  end
  S.label = label

  -- 胶囊 = 中段矩形 + 两端整圆（引擎没有圆角矩形；只给矩形会看到方角 —— view_settle 已闭合）
  local function pill(key, x, y, w, h, color, layer, role)
    local body = math.max(2, w - h)
    return {
      shape(key .. 'B', x, y, body, h, color, 'rect', layer, role),
      shape(key .. 'L', x - body / 2, y, h, h, color, 'circle', layer, role),
      shape(key .. 'R', x + body / 2, y, h, h, color, 'circle', layer, role),
    }
  end
  local function push(out, list) for i = 1, #list do out[#out + 1] = list[i] end end

  -- ===== 状态归一（互斥的唯一实现）=====
  -- 优先级：离线 > 全控中 > 被托住 > 等待出块。四者是**徽章**；充能/满/释放是**技能态**。
  S.badgeOf = function(o)
    o = o or {}
    local st = o.state
    if o.offline or st == 'offline' then return 'offline' end
    if o.allctl or st == 'allctl' then return 'allctl' end
    if o.held or st == 'held' then return 'held' end
    if o.wait or st == 'wait' then return 'wait' end
    return nil
  end

  -- 面板/环的视觉种类（徽章优先，其余归三态）
  S.stateOf = function(o)
    o = o or {}
    local b = S.badgeOf(o)
    if b then return b end
    local st = o.state
    if st == 'ready' or st == 'take' then return st end
    return 'charge'
  end

  -- 环的充能/倒计时比例（0..1）。释放中/全控中取倒计时；掉线恒 0。
  S.ratioOf = function(o)
    o = o or {}
    local st = S.stateOf(o)
    if st == 'offline' then return 0 end
    if st == 'ready' then return 1 end
    if st == 'take' or st == 'allctl' then
      local left = tonumber(o.takeLeft or o.left) or 0
      local total = tonumber(o.takeTotal or o.total) or 1
      if total <= 0 then return 0 end
      return clamp01(left / total)
    end
    local r = tonumber(o.ratio)
    if r then return clamp01(r) end
    local c = tonumber(o.charge) or 0
    -- 缺省上限 40 = skills.lua 的 CHARGE.MAX；本模块不 require 它 ⇒ 调用方应传 max。
    local mx = tonumber(o.max or o.chargeMax) or 40
    if mx <= 0 then return 0 end
    return clamp01(c / mx)
  end

  -- 该状态下的环色（单一来源：一处决定"哪个状态什么色"）
  S.ringColor = function(o)
    o = o or {}
    local st = S.stateOf(o)
    local COL = S.COLOR
    if st == 'ready' then return COL.skill end
    if st == 'take' or st == 'allctl' then return COL.gold end
    if st == 'offline' then return COL.gray end
    if st == 'wait' then return mix(S.pairColor(o.pair or 1), COL.gray, 0.42) end
    return S.pairColor(o.pair or 1)
  end

  -- ===== ① 对单元面板 =====
  -- o = { x, y, k, key, pair=1..4, tag='P12', own=true, state='charge'|'ready'|'take',
  --       charge, max, chargeMax, ratio, takeLeft, takeTotal,
  --       wait/held/allctl/offline（互斥；也可写进 state）}
  -- 锚点 = **图标环中心**（y 上下各挂一行字，所以面板关于图标中心对称）。
  -- 返回 7 个节点（自己那一对多 1 圈高亮环 = 8）。
  S.plate = function(o)
    o = o or {}
    local k = tonumber(o.k) or 1
    local x, y = o.x or 0, o.y or 0
    local kp = o.key or ('pair' .. tostring(o.pair or 1))
    local COL = S.COLOR
    local st = S.stateOf(o)
    local ratio = S.ratioOf(o)
    local pc = S.pairColor(o.pair or 1)
    local d = M.PLATE.d * k
    local ringD = d * M.PLATE.ring
    local gapY = M.PLATE.gapY * k
    local tagF, stF = fontOf(M.PLATE.font, k), fontOf(M.PLATE.font, k)
    local stH = math.ceil(stF * 1.45 + 6)
    local textW = (M.PLATE.d + M.PLATE.gap - 2 * M.PLATE.pad) * k
    local stY = y - (ringD / 2 + gapY + stH / 2)
    local out = {}

    local ringCol = S.ringColor(o)
    local dead = (st == 'offline')
    local tagCol = dead and COL.gray or pc
    local trackCol = mix(COL.bg, ringCol, 0.16)

    -- 自己那一对的标记：一圈明显更大的对色环（v7 §5.2"面板外加高亮圈"）
    if o.own then
      out[#out + 1] = shape(kp .. 'Halo', x, y, d * M.PLATE.halo, d * M.PLATE.halo,
        pc, 'ring', M.LAYER.shape, M.ROLE.skill)
    end
    -- 充能环：轨道 + 按比例裁剪的亮弧（官方 SetFillRadial360，view_skill 已跑通同款）
    out[#out + 1] = shape(kp .. 'RingTrack', x, y, ringD, ringD,
      trackCol, 'ring', M.LAYER.shape, M.ROLE.skill)
    local ringFill = shape(kp .. 'RingFill', x, y, ringD, ringD,
      ringCol, 'ring', M.LAYER.shape, M.ROLE.skill)
    ringFill.fill = { mode = 'r360', type = 'Top', amount = ratio }
    out[#out + 1] = ringFill
    -- 环内**不手绘**圆盘+四角星（用户明确否掉：别人的技能按钮只许"环 + 充能"这种降级形态，
    -- 真身那颗在 view_skill.zone() 里）。图标位（26–30）就由充能环的内圈表示，环心放 P12 标签。
    -- 环心内容：默认 P12 标签；释放中/全控中**换成倒计时数字**（v7 §5.2"环改为倒计时"）。
    -- 两条文字节点恒在、只换内容 ⇒ 节点数恒定（render 可走增量），且两者永不叠字。
    local taking = (st == 'take' or st == 'allctl')
    local cdTxt = ''
    if taking then
      local fmt = S.copy(M.COPY_KEY.cdFmt) or '%.0f'
      cdTxt = string.format(fmt, tonumber(o.takeLeft or o.left) or 0)
    end
    out[#out + 1] = label(kp .. 'Cd', x, y, d * 0.9, cdTxt, fontOf(9, k),
      COL.ink, M.LAYER.text, M.ROLE.status)
    -- P12 标签（对色，环心）+ 状态行（短形，环下；全称在名字牌徽章上）
    out[#out + 1] = label(kp .. 'Tag', x, y, d * 0.95, taking and '' or (o.tag or 'P12'),
      tagF, tagCol, M.LAYER.text, M.ROLE.tag)
    local stTxt = S.copy(M.COPY_KEY.status[st]) or ''
    local stCol = COL.ink
    if st == 'ready' then stCol = COL.skillDark
    elseif st == 'take' or st == 'allctl' then stCol = COL.goldDeep
    elseif st == 'offline' then stCol = COL.gray end
    out[#out + 1] = label(kp .. 'Status', x, stY, textW, stTxt, stF,
      stCol, M.LAYER.text, M.ROLE.status)
    return out
  end

  -- 面板占位（row 与场景都要知道它有多高；k 缺省 1）
  S.plateMetrics = function(k)
    k = tonumber(k) or 1
    local d = M.PLATE.d * k
    local ringD = d * M.PLATE.ring
    local gapY = M.PLATE.gapY * k
    local stH = math.ceil(fontOf(M.PLATE.font, k) * 1.45 + 6)
    return { d = d, ringD = ringD, stH = stH,
      top = ringD / 2, bottom = ringD / 2 + gapY + stH,
      h = ringD + gapY + stH,
      w = (M.PLATE.d + M.PLATE.gap - 2 * M.PLATE.pad) * k }
  end

  -- 一行对单元的目标宽度（4 对 = 150；测试断言落在 150–190）
  S.rowW = function(n, k)
    k = tonumber(k) or 1
    n = math.max(0, math.floor(tonumber(n) or 0))
    if n <= 0 then return 0 end
    return n * (M.PLATE.d + M.PLATE.gap) * k - M.PLATE.gap * k
  end
  S.pitch = function(k) return (M.PLATE.d + M.PLATE.gap) * (tonumber(k) or 1) end

  -- 棋盘矩形 → { cx, w, bottom }。接受两种口径（都别写死绝对坐标）：
  --   { x0, x1, bottom }               —— 显式盘矩形（内部左沿/右沿/下沿）
  --   { cx, cols, pitch, cy/rows }     —— view_board 口径（与 view_fx 的 board 同源）
  local function boardBox(b)
    b = b or {}
    local cx, w = b.cx or 0, nil
    local pitch = b.pitch or 34
    local cols = b.cols or 12
    if b.x0 ~= nil and b.x1 ~= nil then
      cx = (b.x0 + b.x1) / 2
      w = b.x1 - b.x0
    else
      w = b.w or cols * pitch
    end
    local bottom = b.bottom
    if bottom == nil then
      local cy = b.cy or 0
      local rows = b.rows or 20
      bottom = cy - (rows * pitch) / 2
    end
    return cx, w, bottom
  end
  S.boardBox = boardBox

  -- ===== ② 沿盘下缘排一行 =====
  -- o = { board={...}, k, pairs = { {tag=,pair=,state=,own=,charge=,max=,takeLeft=,takeTotal=,...}, … } }
  -- 位置全部反解：x 由盘心±行宽，y 由**盘底**往下 drop ⇒ 结构上不可能压棋盘。
  S.row = function(o)
    o = o or {}
    local k = tonumber(o.k) or 1
    local cx, bw, bottom = boardBox(o.board)
    local list = o.pairs or {}
    local n = #list
    local out = {}
    if n == 0 then
      S.lastRow = { n = 0, w = 0, pitch = S.pitch(k), cx = cx, bw = bw, bottom = bottom }
      return out
    end
    local pitch = S.pitch(k)
    local rowW = S.rowW(n, k)
    local m = S.plateMetrics(k)
    -- 行高按**最大外廓**预留：自己那一对的高亮环比充能环大，只按 ringD 算会让它顶进盘底 2px
    local ext = m.ringD / 2
    for i = 1, n do
      if list[i].own then ext = math.max(ext, m.d * M.PLATE.halo / 2) end
    end
    local iconY = bottom - M.PLATE.drop * k - ext
    local x0 = cx - rowW / 2 + pitch / 2
    for i = 1, n do
      local p = {}
      for kk, vv in pairs(list[i]) do p[kk] = vv end
      p.k = k
      p.x = x0 + (i - 1) * pitch
      p.y = iconY
      p.key = list[i].key or ('pair' .. i)
      p.pair = list[i].pair or i
      local nodes = S.plate(p)
      for j = 1, #nodes do out[#out + 1] = nodes[j] end
    end
    S.lastRow = { n = n, w = rowW, pitch = pitch, cx = cx, bw = bw, bottom = bottom,
      iconY = iconY, plateTop = iconY + ext, plateBottom = iconY - m.bottom,
      left = x0 - pitch / 2, right = x0 + (n - 1) * pitch + pitch / 2 }
    return out
  end

  -- ===== ③ 名字牌 =====
  -- o = { x, y, k, key, pair=1..4, tag='P12',
  --       players = { {no=1, name='纳西妲'}, {no=2, name='纳西妲'} },   -- 1=旋转手 2=行动手
  --       wait/held/allctl/offline / state=, own }                       -- 徽章（互斥）
  -- 布局（自左至右）：P12 芯片 → 两行玩家（★/▲ + 号 + 角色名 + 角色） → 右端状态徽章
  S.nameTag = function(o)
    o = o or {}
    local k = tonumber(o.k) or 1
    local x, y = o.x or 0, o.y or 0
    local kp = o.key or ('name' .. tostring(o.pair or 1))
    local COL = S.COLOR
    local N = M.NAME
    local w, h = N.w * k, N.h * k
    local pad = N.pad * k
    local chipDy = N.chipDy * k
    local pc = S.pairColor(o.pair or 1)
    local badge = S.badgeOf(o)
    local tag = o.tag or 'P12'
    local out = {}

    -- 卡底（胶囊：中段 + 两端圆）+ 一条描金底线（现网卡片的语汇）
    push(out, pill(kp .. 'Card', x, y, w, h, COL.card, M.LAYER.shape, M.ROLE.nameTag))
    out[#out + 1] = shape(kp .. 'Rule', x, y - h / 2 + 1.5 * k, w - 10 * k, 2 * k,
      COL.edge, 'rect', M.LAYER.shape, M.ROLE.nameTag)
    -- P12 芯片（对色底 + 白字）
    local chipW, chipH = N.chipW * k, N.chipH * k
    local chipX = x - w / 2 + pad + chipW / 2
    push(out, pill(kp .. 'Chip', chipX, y + chipDy, chipW, chipH, pc,
      M.LAYER.badge, M.ROLE.tag))
    out[#out + 1] = label(kp .. 'ChipT', chipX, y + chipDy, chipW - 6 * k, tag,
      fontOf(N.chipFont, k), COL.inkOnDark, M.LAYER.text, M.ROLE.tag)
    -- 两名玩家：第 1 行恒为旋转手（★）、第 2 行行动手（▲）—— 标记不同是硬要求
    local fmtRot = S.copy(M.COPY_KEY.lineRot) or '%d'
    local fmtAct = S.copy(M.COPY_KEY.lineAct) or '%d'
    for i = 1, 2 do
      local p = (o.players or {})[i] or {}
      local fmt = (i == 1) and fmtRot or fmtAct
      local no = math.floor(tonumber(p.no) or i)
      local nm = tostring(p.name or '')
      local line = string.format(fmt, no, nm)
      local ly = y + (((i == 1) and N.line1Dy or N.line2Dy) * k)
      local lw = w - 2 * pad   -- 徽章在芯片那一行，玩家行整宽用（两行不重叠，见 ④-8）
      out[#out + 1] = label(kp .. 'P' .. i, x, ly, lw, line, fontOf(N.font, k),
        (p.offline and COL.gray) or COL.ink, M.LAYER.text, M.ROLE.player, 'Left')
    end
    -- 状态徽章（互斥；没有徽章就整块不画 ⇒ 节点数按状态变，最多 1 个）
    if badge then
      local bw, bh = N.badgeW * k, N.badgeH * k
      local bx = x + w / 2 - pad - bw / 2
      local bg, ink = COL.gold, COL.ink
      if badge == 'offline' then bg, ink = COL.gray, COL.inkOnDark
      elseif badge == 'allctl' then bg, ink = S.COLOR.skill, COL.inkOnDark
      elseif badge == 'wait' then bg, ink = pc, COL.inkOnDark end
      push(out, pill(kp .. 'Badge', bx, y + chipDy, bw, bh, bg,
        M.LAYER.badge, M.ROLE.badge))
      out[#out + 1] = label(kp .. 'BadgeT', bx, y + chipDy, bw - 6 * k,
        S.copy(M.COPY_KEY.badge[badge]) or '', fontOf(N.badgeFont, k), ink,
        M.LAYER.text, M.ROLE.badge)
    end
    return out
  end

  -- ===== ④ 观战徽章 + 观战提示 =====
  -- o = { canvas={W,H}, k, count=1, x, y（徽章中心，缺省右上角）, hintY, key }
  -- 返回 6 个节点：徽章（胶囊 3 + 环 1 + 字 1）+ 底部提示 1。
  -- §5.4：观战者**不显示操作键位** ⇒ 调用方拿 M.SPECTATOR.hideKeys 把键位行整行去掉。
  S.spectator = function(o)
    o = o or {}
    local k = tonumber(o.k) or 1
    local canvas = o.canvas or { 1600, 900 }
    local W, H = canvas[1] or 1600, canvas[2] or 900
    local kp = o.key or 'spec'
    local COL = S.COLOR
    local x = o.x or (W / 2 - M.SPEC.marginX * k)
    local y = o.y or (H / 2 - M.SPEC.marginY * k)
    local w, h = M.SPEC.w * k, M.SPEC.h * k
    local out = {}
    push(out, pill(kp .. 'Badge', x, y, w, h, COL.gray, M.LAYER.spec, M.ROLE.spectator))
    -- 一只"眼睛"：小环 + 中心点（六类图元里最省节点又能读出"看"的形状）
    out[#out + 1] = shape(kp .. 'Eye', x - w / 2 + 18 * k, y, 16 * k, 16 * k,
      COL.inkOnDark, 'ring', M.LAYER.spec, M.ROLE.spectator)
    out[#out + 1] = shape(kp .. 'EyeDot', x - w / 2 + 18 * k, y, 5 * k, 5 * k,
      COL.inkOnDark, 'circle', M.LAYER.spec, M.ROLE.spectator)
    local fmt = S.copy(M.COPY_KEY.specFmt) or '%d'
    -- ⚠ 层必须与胶囊**同层**：胶囊在 toast(80)、文字若留在 hud(40) 会被自己的底盖掉
    -- （2026-12-07 出图实测：徽章只剩一只眼睛，文字整条不见）。同层 + 创建顺序在后即可。
    out[#out + 1] = label(kp .. 'BadgeT', x + 10 * k, y, w - 36 * k,
      string.format(fmt, math.floor(tonumber(o.count) or 0)), fontOf(M.SPEC.font, k),
      COL.inkOnDark, M.LAYER.spec, M.ROLE.spectator)
    -- 底部提示：替代键位行（说得清"你不能操作"），文案同样来自 copy
    local hy = o.hintY or (-H / 2 + M.SPEC.hintMargin * k + M.SPEC.hintH * k / 2)
    out[#out + 1] = label(kp .. 'Hint', 0, hy, M.SPEC.hintW * k,
      S.copy(M.COPY_KEY.specHint) or '', fontOf(M.SPEC.hintFont, k),
      COL.sub, M.LAYER.text, M.ROLE.spectatorHint)
    S.lastSpectator = { x = x, y = y, w = w, h = h, hintY = hy, hideKeys = true }
    return out
  end

  -- ===== ⑤ 方块上的同色小字（§5.1 的同一套编码）=====
  -- o = { x, y, k, key, tag='P12', pair=1..4, color= }
  -- **恒 1 个文字节点**：不再有可选的 halo 描边（2026-12-07 用户否决常驻圆圈）。
  -- 文字 bg 由 view_kit.text 缺省成透明（模板 stext 缺省白底会挡住背后的方块）。
  S.pieceTag = function(o)
    o = o or {}
    local k = tonumber(o.k) or 1
    local x, y = o.x or 0, o.y or 0
    local kp = o.key or 'pcTag'
    local out = {}
    local pc = o.color or S.pairColor(o.pair or 1)
    out[#out + 1] = label(kp .. 'T', x, y, M.PIECE.w * k, o.tag or 'P12',
      fontOf(M.PIECE.font, k), pc, M.LAYER.text, M.ROLE.pieceTag)
    return out
  end

  -- ===== ⑤b 把方块标签放在**方块上方**（2026-12-07 用户裁决）=====
  -- 用户原话：「这两个应该仅文字，不要有这个白色背景，会挡住方块，而且不应该在方块里面，
  -- 位置放在方块上面，不要和方块重叠了。」
  -- ⇒ 只出 1 个文字节点（无底、无环），y 由**方块包围盒**反解：
  --    标签底边 = 盒顶 + gap，绝不与方块重叠。
  -- o.box = { x, y, w, h }（画布中心原点、y 向上，与 view_board 同口径）
  -- 其余参数同 pieceTag。
  S.pieceTagAbove = function(o)
    o = o or {}
    local box = o.box
    if type(box) ~= 'table' then
      error('view_pair.pieceTagAbove: 需要 o.box = { x, y, w, h }（方块包围盒）')
    end
    local k = tonumber(o.k) or 1
    local font = fontOf(M.PIECE.font, k)
    local tagH = math.ceil(font * 1.45 + 6)
    local bx, by = tonumber(box.x) or 0, tonumber(box.y) or 0
    local bh = tonumber(box.h) or 0
    local y = by + bh / 2 + M.PIECE.gap * k + tagH / 2
    return S.pieceTag { x = (tonumber(box.x) or 0), y = y, k = o.k, key = o.key,
      tag = o.tag, pair = o.pair, color = o.color }
  end

  -- 自检：本模块产出的节点是否都带 role / 合法层名（lint 之外的一道结构断言）
  S.auditRoles = function(list)
    local bad = {}
    local roles = {}
    for _, v in pairs(M.ROLE) do roles[v] = true end
    for i = 1, #list do
      local n = list[i]
      if not n.role or not roles[n.role] then
        bad[#bad + 1] = tostring(n.key) .. '(role=' .. tostring(n.role) .. ')'
      end
    end
    return bad
  end

  return S
end

return M
