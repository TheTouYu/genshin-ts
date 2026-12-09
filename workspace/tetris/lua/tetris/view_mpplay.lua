--[[==========================================================================
 tetris/view_mpplay.lua —— 多人对局屏「准备闸」的**纯描述**（model → node 数组）
 ----------------------------------------------------------------------------
 只回答一个问题：「服务端 stage=PLAY（对局屏准备闸）这一帧，在居中的奶油卡里
 画什么颜色、写哪几个字、按钮现在是什么样子」。不创建控件、不读引擎时间、
 不 require 任何模块（config / layers / kit / copy 由 spec 注入）。

 契约（与 view_lobby / view_settle / view_pair 同一套）：
   · chunk 顶层只有表与函数，return M；
   · 不 print、不调 game.*、不 require、不持有运行时状态；
   · 输出 = node 数组（render.apply 消费），每个节点带 layer / role / layout；
   · 交互 = 唯一一颗 tpl='hit' 热区（hitId = M.HIT.READY）。三态（press>hover>focus）
     只读 o.focus / o.hover / o.press，视图自己不记任何状态；
   · 回调只转交 hitId，动作（发 PLAY_READY 信号）由控制器 scr_mp 决定。

 ----------------------------------------------------------------------------
 为什么单独一层（不塞进 view_lobby 的第五个分支）：
   · 生命周期不同：大厅四屏 = VOTE/SEAT/READY/COUNT（stage 1..4），本屏 = PLAY(5)。
     服务端阶段机扩到 7 段后 view_lobby.screen 对 stage>=PLAY 显式返回空表（大厅收起）；
     本屏是另一条分支，混进去会让「一个函数画五个阶段」继续膨胀。
   · 数据不同：大厅吃 core_seatwire.decode 的整帧（票数/座位表/倒计时）；本屏只吃
     scr_mp 派生的很小一把纯数据，其中 myReady/mateReady 是**逐人就绪位**（P3 修复后
     的口径：一个人按了就算一个人），不是「按对」。
   · 复用面不同：本屏**叠在已经渲染出来的两屏棋盘上**（不画背景、不画盘）；大厅是整屏
     唯一内容。两层混写迟早出现「准备闸把棋盘盖掉」这类排版事故。

 ----------------------------------------------------------------------------
 数据（model；缺字段一律安全缺省，绝不编造服务端没给的数据）：
   role = 0|1        0=旋转手（W/G/Z）· 1=行动手（←→/↓/X）
   pairTag = 'P12'   对标签；缺省按 pairIdx 反推（pairIdx=0 → 'P12'）
   myReady / mateReady = boolean（逐人就绪位）
   mateNo = 玩家号   0/nil = 队友还没补位 ⇒ 画「待补位」而不是编一个 P0
   players = n       本屏**不画**人数不足提示（那是大厅屏的职责，见设计 §14）
   mode = 0|1        本屏不画模式（保留字段：将来要在闸上标合作/对抗时用）
   pairIdx = 0       对下标 0..3，决定对色 accent（青/橙/紫/绿，取 config 方块色板）

 交互入参（o）：
   canvas = { W, H } | { W=, H= }，device = 'pc' | 'mobile'
   focus / hover / press = hitId 字符串（三态优先级 press > hover > focus）
   onActivate(id) / onHover(id,on) / onPress(id,on)：**只转交 hitId**

 几何：设计单位 1280×720 板，卡 760×300，k = clamp(min(W/1280, H/720), 1, 2)
   （照 view_lobby 的 px() 手法：本文件里所有设计坐标只经 px() 乘同一个 k）。
   节点预算 ≤ 60；实测 28（未准备）/ 29（已准备）/ 33（focus 描边 +4）。
 颜色：只取注入 config 的 THEME / NUM.UI_KIT / NUM.UI_COL / COL_*，不新造颜色；
   奶油卡底 = THEME.card 向 THEME.gold 预混 20%（不透明，真机 A 通道不可靠）；
   按钮三态沿用 view_lobby 的公式（常态 UI_COL.btnBg、悬停向对色加饱和、按下变深），
   对比度门槛在 L0 测试里按 |Δlum| 钉住（浅底上「看不出来」是本项目踩过的坑）。
 文案：单一来源 = 注入 copy（config.COPY.mp.play）优先、模块 M.TEXT 兜底，键名集中 M.COPY_KEY。
   v1.2 起 config.COPY.mp.play 是唯一文案源（含 1v1 SOLO 的 soloSelf/oppFmt 等键）；
   模块内 M.TEXT 只作"注入缺失"时的兜底。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-mpplay'

-- ===== 语义层（数字只在 view_layers 里出现一次，构造时用 L.order 校验层名）=====
M.LAYER = { card = 'panel', shape = 'card', text = 'card', hit = 'touch' }

-- ===== 节点角色（接线/测试按 role 找节点，不靠 key 命名约定）=====
M.ROLE = {
  card = 'card', rim = 'rim', title = 'title', subtitle = 'subtitle', rule = 'rule',
  roleBand = 'roleBand', roleBar = 'roleBar', roleText = 'roleText',
  mate = 'mate', status = 'status', progress = 'progress',
  button = 'button', buttonText = 'buttonText', hint = 'hint',
  hit = 'hit', hitRim = 'hitRim',
}

-- ===== 卡与版面（**设计单位**；改版面只改这两张表）=====
-- 画布基准 1280×720，k = clamp(min(W/1280, H/720), 1, 2)，所有设计坐标乘同一个 k。
-- 卡 760×300：两屏棋盘已经渲染出来，本屏只盖中间一块（不铺满、不挡盘边信息）。
M.CARD = { W = 760, H = 300, R = 24, BASE_W = 1280, BASE_H = 720, KMIN = 1, KMAX = 2 }

M.LAYOUT = {
  topBarY = 143, topBarW = 700, topBarH = 6,          -- 卡顶描金条
  rimT = 148, rimB = -148, rimL = -378, rimR = 378,  -- 卡描边（在卡内 2px）
  rimW = 754, rimH = 294,
  titleY = 110, titleW = 700,
  subtitleY = 66, subtitleW = 700,
  ruleY = 46, ruleW = 660,                           -- 标题下描金线
  roleBandY = 20, roleBandW = 640, roleBandH = 32,   -- 我的角色行（对色淡底 + 左色条）
  roleBarInset = 11, roleBarW = 6, roleBarH = 22,
  roleTextW = 600,
  mateY = -11, mateW = 640,                          -- 队友行
  statusY = -39, statusW = 420,                      -- 已准备 X/2 人
  progY = -60, progW = 300, progH = 8,               -- 两格准备进度条
  btnY = -96, btnW = 240, btnH = 46,                 -- 主按钮胶囊
  hintY = -134, hintW = 520,                         -- 底部一句提示
}

-- 字号（设计单位）。按钮字号取 config.NUM.UI_KIT.FS —— 触摸目标与正文同一套字号体系。
M.FONT = { title = 30, subtitle = 14, line = 14, status = 14, hint = 13 }
-- 引擎小字号会静默回落的下限（view_skill/view_pair 的教训）：pc 12 / mobile 13。
M.FONT_MIN = { pc = 12, mobile = 13 }

-- ===== 交互：hitId 词表 + 命中区口径（照 config.NUM.UI_KIT 的 96×56 / PRESS_DY=4）=====
M.HIT = {
  READY = 'mp.ready',
  MIN_W = 96, MIN_H = 56,   -- 命中区下限（设计单位；config 给了就用 config 的）
  PAD_MAX = 12,             -- 热区相对视觉的最大外扩（设计单位）
  PRESS_DY = 4,             -- 按下态下沉（照 NUM.UI_KIT.PRESS_DY）
}

-- 三态优先级：按下 > 悬停 > 选中（键盘/手柄焦点）> 常态。
-- 选中与悬停分开的理由同 view_lobby：PC 上两者可以同时存在，合成一个会让焦点被鼠标抢走。
M.STATE = { PRESS = 'press', HOVER = 'hover', FOCUS = 'focus', NORMAL = 'normal' }

-- ===== 文案键名契约（语义位 → 点路径）=====
M.COPY_KEY = {
  title = 'mp.play.title',
  subtitle = 'mp.play.subtitle',
  roleRot = 'mp.play.roleRot',
  roleAct = 'mp.play.roleAct',
  roleNameRot = 'mp.play.roleNameRot',
  roleNameAct = 'mp.play.roleNameAct',
  mateFmt = 'mp.play.mateFmt',
  mateEmpty = 'mp.play.mateEmpty',
  yes = 'mp.play.yes',
  no = 'mp.play.no',
  statusFmt = 'mp.play.statusFmt',
  btnReady = 'mp.play.btnReady',
  btnCancel = 'mp.play.btnCancel',
  hint = 'mp.play.hint',
  -- v1.2 1v1 SOLO：同一张卡换成「你 / 对手」两行（没有旋转手/行动手分工）
  soloSelf = 'mp.play.soloSelf',
  soloRoleName = 'mp.play.soloRoleName',
  oppFmt = 'mp.play.oppFmt',
  oppEmpty = 'mp.play.oppEmpty',
}

-- ===== 缺省文案（**只在注入 copy 缺键时兜底**；改文案只改 config.COPY.mp.play）=====
M.TEXT = {
  mp = {
    play = {
      title = '准备开始',
      subtitle = '两屏已就绪 · 全员准备好后正式开始',
      roleRot = '你是 旋转手 %s · W 旋转 / G 暂存 / Z 技能',
      roleAct = '你是 行动手 %s · ←→ 移动 / ↓ 软降 / X 直落',
      roleNameRot = '旋转手',
      roleNameAct = '行动手',
      mateFmt = '队友 P%d（%s）· %s',
      mateEmpty = '队友 待补位 · %s',
      yes = '已准备',
      no = '未准备',
      statusFmt = '已准备 %d/%d 人',
      btnReady = '我准备好了',
      btnCancel = '取消准备',
      hint = '点按钮或按回车',
      soloSelf = '你是 %s · 全操作：移动/旋转/软降/硬降/Hold/技能',
      soloRoleName = '全操作',
      oppFmt = '对手 %s · %s',
      oppEmpty = '对手 待接入 · %s',
    },
  },
}

-- ===== 颜色/几何工具（ARGB 有符号 32 位；与 view_lobby / view_node 同口径）=====
M.parts = function(c)
  local v = c or 0
  if v < 0 then v = v + 4294967296 end
  return (v // 16777216) % 256, (v // 65536) % 256, (v // 256) % 256, v % 256
end

-- 两色混合（k=0 → c1，k=1 → c2）；产物 alpha 恒 255（真机半透明不可靠，一律预混不透明）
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

-- 「饱和红」判据（= view_lobby.isRed 的逐行同口径）：r 高且明显压过 g/b。
-- 刻意排除橙 COL_ORANGE(245,160,60)（r-g=85）与樱粉（r-g=87）——它们是语义色不是红框。
M.isRed = function(c)
  local _, r, g, b = M.parts(c)
  return r >= 180 and (r - g) >= 100 and (r - b) >= 80
end

-- 相对亮度（0..255 加权）。只服务一条判据：「三态两两可辨」要有可执行口径。
M.lum = function(c)
  local _, r, g, b = M.parts(c)
  return 0.299 * r + 0.587 * g + 0.114 * b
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

-- 矩形 / 重叠（lint 用；与 view_node.rect/overlap 同口径：pos/size 为中心 + 尺寸、y 向上）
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
  if ox <= 0 or oy <= 0 then return 0 end
  return ox * oy
end

-- 文字量算（与 view_node.textNeed 同口径：行高 = 1.45×字号+4；CJK 首字节 0xE4–0xE9 按 1 字宽）
-- 返回 needH, bestW（单行最宽）。lint 只用它估「会不会被裁字」，不替代真机 fits。
local function glyphWidth(ch, font)
  local b = string.byte(ch)
  if b and b >= 0xE4 and b <= 0xE9 then return font end
  if ch == ' ' then return font * 0.32 end
  return font * 0.55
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
  local needH = lines * (font * 1.45 + 4)
  if maxW and maxW > 0 and best > maxW then
    -- 粗估折行后的行数（与 view_node 同一算法）
    local total = 0
    for line in (text .. '\n'):gmatch('([^\n]*)\n') do
      local w = 0
      local k = 1
      while k <= #line do
        local b = string.byte(line, k)
        local len = 1
        if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
        w = w + glyphWidth(string.sub(line, k, k + len - 1), font)
        k = k + len
      end
      total = total + w
    end
    local wrapped = math.max(lines, math.ceil(total / math.max(1, maxW)))
    needH = wrapped * (font * 1.45 + 4)
  end
  return needH, best
end

-- ===== 描述层自检（与 V.lint 并列的专用判据；不 require view_node）=====
-- opts = { card = { x, y, w, h }（设备 px，中心原点）, minW, minH（设备 px）, budget }
-- 返回 issues[]，每项 { code, key, msg }。
-- 判据：节点预算 / 文本不超框宽 / 文字框高够 / 卡内节点不出卡 / 热区不重叠且够大 /
--       无红色（文字与形状两条通道）/ 不同 layout 的非容器节点零重叠。
M.lint = function(nodes, opts)
  opts = opts or {}
  local issues = {}
  local list = nodes or {}
  local function add(code, key, msg)
    issues[#issues + 1] = { code = code, key = key, msg = msg }
  end

  local budget = opts.budget or 60
  if #list > budget then
    add('N_BUDGET', '-', string.format('节点数 %d > 预算 %d', #list, budget))
  end

  local card = opts.card
  local minW = opts.minW or M.HIT.MIN_W
  local minH = opts.minH or M.HIT.MIN_H
  local hits = {}

  for i = 1, #list do
    local n = list[i]
    local key = tostring(n.key or ('#' .. i))
    if n.text and n.text ~= '' then
      local font = n.font or 16
      local w = (n.size and n.size[1]) or 0
      local h = (n.size and n.size[2]) or 0
      local needH, best = M.textNeed(n.text, font, w)
      if w > 0 and best > w + 0.01 then
        add('N_TEXT_W', key, string.format('单行超宽：需 %.1f > 框宽 %.1f', best, w))
      end
      if h > 0 and needH > h + 0.01 then
        add('N_TEXT_H', key, string.format('文字框高不够：需 %.1f > %.1f（整条不会画）', needH, h))
      end
      if n.fcolor ~= nil and M.isRed(n.fcolor) then
        add('N_RED', key, '红字（用户 2026-12-07 裁决：不许用红当反馈）')
      end
    end
    if n.color ~= nil and M.isRed(n.color) then
      add('N_RED', key, '红色形状（用户 2026-12-07 裁决：不许用红框/红描边）')
    end
    if card and not n.container then
      local x0, y0, x1, y1 = M.rect(n)
      local cx0, cy0 = card.x - card.w / 2, card.y - card.h / 2
      local cx1, cy1 = card.x + card.w / 2, card.y + card.h / 2
      if x0 < cx0 - 0.5 or x1 > cx1 + 0.5 or y0 < cy0 - 0.5 or y1 > cy1 + 0.5 then
        add('N_CARD_OUT', key, string.format('出卡：%.1f,%.1f ~ %.1f,%.1f 不在卡内', x0, y0, x1, y1))
      end
    end
    if n.tpl == 'hit' then
      hits[#hits + 1] = n
      if n.hitId == nil or n.hitId == '' then
        add('N_HIT_ID', key, '热区缺 hitId（控制器无法分发）')
      end
      local sz = n.size or {}
      if (sz[1] or 0) + 0.01 < minW or (sz[2] or 0) + 0.01 < minH then
        add('N_HIT_SIZE', key, string.format('热区 %.1fx%.1f < 下限 %.1fx%.1f',
          sz[1] or 0, sz[2] or 0, minW, minH))
      end
    end
  end

  for i = 1, #hits do
    for j = i + 1, #hits do
      if M.overlap(hits[i], hits[j]) > 0 then
        add('N_HIT_OVERLAP', tostring(hits[i].key) .. ' x ' .. tostring(hits[j].key),
          '两个热区重叠（同一像素两个动作）')
      end
    end
  end

  -- 不同版面单元的两个非容器节点必须零重叠（同单元内 pill 与字允许叠，这是本工程的判据）
  for i = 1, #list do
    local a = list[i]
    for j = i + 1, #list do
      local b = list[j]
      if not a.container and not b.container and a.layout ~= b.layout
        and a.layout ~= nil and b.layout ~= nil then
        if M.overlap(a, b) > 0 then
          add('N_LAYOUT_OVERLAP', tostring(a.key) .. ' x ' .. tostring(b.key),
            '不同 layout 的非容器节点重叠')
        end
      end
    end
  end

  return issues
end

-- ===== 实例 =====
M.new = function(spec)
  spec = spec or {}
  local cfg = spec.config or {}
  local L = spec.layers
  local K = spec.kit                 -- view_kit 实例（可选；给了就复用它造文字节点）
  local COPY = spec.copy or (cfg.COPY) or {}

  -- 层名校验：view_layers 是单源，写错名字在构造期就报错（不要等到出图才发现）
  if L and L.order then
    for _, name in pairs(M.LAYER) do L.order(name) end
  end
  local function layerOf(name)
    if L and L.order then return L.order(name) end
    return 50
  end

  local S = {}
  S.order = layerOf
  S.resolve = M.resolve
  S.leaves = M.leaves
  S.mix = M.mix
  S.lum = M.lum
  S.isRed = M.isRed

  local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
  S.C = C
  local function clamp01(x)
    x = tonumber(x) or 0
    if x < 0 then return 0 elseif x > 1 then return 1 end
    return x
  end
  S.clamp01 = clamp01

  -- ===== 配色（全部来自注入的 config；缺项给同语汇兜底，不新造颜色）=====
  local TH = cfg.THEME or {}
  local KIT = (cfg.NUM and cfg.NUM.UI_KIT) or {}
  local KITC = (cfg.NUM and cfg.NUM.UI_COL) or {}
  local COL = {
    card = TH.card or C(255, 255, 255, 255),
    bezel = TH.bezel or C(255, 226, 213, 184),
    gold = TH.gold or C(255, 232, 200, 138),
    goldDeep = TH.goldDeep or C(255, 185, 138, 60),
    edge = TH.cardEdge or C(255, 231, 213, 174),
    ink = TH.textMain or C(255, 62, 74, 99),
    sub = TH.textSub or C(255, 74, 84, 100),
    dim = TH.textDim or C(255, 86, 95, 108),
    white = C(255, 255, 255, 255),
    green = cfg.COL_GREEN or C(255, 90, 220, 110),
    gray = cfg.COL_GRAY or C(255, 146, 158, 178),
    -- 对色 4 套 = config 的方块色板（唯一来源；不造第二份青/橙/紫/绿）
    pair = { cfg.COL_CYAN, cfg.COL_ORANGE, cfg.COL_PURPLE, cfg.COL_GREEN },
  }
  -- 奶油卡底：THEME.card 向 THEME.gold 预混（不透明）。半透明在真机上不可靠（config v5.42）。
  COL.cream = M.mix(COL.card, COL.gold, 0.20)
  COL.band = M.mix(COL.card, COL.gold, 0.12)          -- 角色行淡底
  COL.track = M.mix(COL.cream, COL.dim, 0.30)         -- 进度条轨道（中性灰蓝，不与对色同相）
  S.COLOR = COL

  -- ===== 交互口径（config.NUM.UI_KIT / UI_COL 优先）=====
  S.KIT = {
    bg = KITC.btnBg or C(255, 250, 243, 253),
    hover = KITC.btnHover or C(255, 253, 248, 253),
    press = KITC.btnPress or C(255, 243, 230, 253),
    text = KITC.btnText or COL.ink,
    fs = tonumber(KIT.FS) or 22,
    pressDy = tonumber(KIT.PRESS_DY) or M.HIT.PRESS_DY,
    minW = tonumber(KIT.MIN_W) or M.HIT.MIN_W,
    minH = tonumber(KIT.MIN_H) or M.HIT.MIN_H,
    padMax = M.HIT.PAD_MAX,
  }
  local KITV = S.KIT

  -- 按钮三态：常态 UI_COL.btnBg；悬停向该项自己的对色加饱和（浅底上 btnHover 只差 3~5 个通道，
  -- 肉眼不可辨——view_lobby 2026-12-08 实测结论）；按下取 btnPress 再向墨色压深。
  S.btnColor = function(st, accent)
    accent = accent or COL.gold
    if st == M.STATE.PRESS then return M.mix(KITV.press, COL.ink, 0.10) end
    if st == M.STATE.HOVER then return M.mix(KITV.bg, accent, 0.22) end
    if st == M.STATE.FOCUS then return M.mix(KITV.bg, accent, 0.16) end
    return KITV.bg
  end

  S.pairColor = function(i)
    local t = COL.pair
    if not t or #t == 0 then return COL.gray end
    i = math.floor(tonumber(i) or 1)
    if i < 1 then i = 1 end
    return t[(i - 1) % #t + 1] or COL.gray
  end

  -- ===== 文案解析（注入 copy 优先，缺键回落 M.TEXT）=====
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
  local function shape(key, x, y, w, h, color, s, role, layout, container)
    local n = { key = key, name = key, layer = M.LAYER.shape, tpl = 'cell',
      pos = { x, y }, size = { w, h }, color = color, role = role, layout = layout }
    if s then n.image = { s = s } end
    if container then n.container = true end
    return n
  end
  S.shape = shape

  -- 文字节点：注入 view_kit 时走 K.text（单一 node 形状来源），否则用同一公式自建。
  -- 框高口径 = ceil(font×1.45+6) ≥ 引擎判据 font×1.45+4（不会踩边被判 fits=false）。
  local function label(key, x, y, w, str, font, color, role, layout, align)
    local node
    if K and K.text then
      node = K.text { key = key, x = x, y = y, w = w, text = str, font = font,
        color = color, layer = M.LAYER.text, align = align or 'Middle' }
      node.role = role
      node.layout = layout
    else
      local h = math.ceil(font * 1.45 + 6)
      node = { key = key, name = key, layer = M.LAYER.text, tpl = 'stext',
        pos = { x, y }, size = { w, h }, text = str, font = font, fcolor = color,
        bg = 0,   -- 透明（模板 stext 缺省白底会挡住背后内容）
        align = align or 'Middle', valign = 'Middle', role = role, layout = layout }
    end
    return node
  end
  S.label = label

  -- 胶囊 = 中段矩形 + 两端整圆（引擎没有圆角矩形图元；view_settle/view_pair 已闭合）
  local function pill(key, x, y, w, h, color, role, layout)
    local body = math.max(2, w - h)
    return {
      shape(key .. 'B', x, y, body, h, color, nil, role, layout),
      shape(key .. 'L', x - body / 2, y, h, h, color, 'circle', role, layout),
      shape(key .. 'R', x + body / 2, y, h, h, color, 'circle', role, layout),
    }
  end
  S.pill = pill

  -- 圆角矩形 = 中段 + 左右竖条 + 四角圆（共 7 节点；K.rrect 同款几何）
  local function rrect(key, x, y, w, h, r, color, role, layout, container)
    r = math.max(0, math.min(r or 18, math.min(w, h) / 2))
    local gap = 0.5
    local bodyW = math.max(0, w - 2 * r)
    local barH = math.max(0, h - 2 * r)
    local cy = math.max(0, h / 2 - r)
    local out = { shape(key .. 'B', x, y, bodyW, h, color, nil, role, layout, container) }
    if barH > 0 then
      out[#out + 1] = shape(key .. 'LB', x - bodyW / 2 - r / 2 + gap / 2, y, r + gap, barH,
        color, nil, role, layout, container)
      out[#out + 1] = shape(key .. 'RB', x + bodyW / 2 + r / 2 - gap / 2, y, r + gap, barH,
        color, nil, role, layout, container)
    end
    if r > 0 then
      local d = 2 * r + gap
      out[#out + 1] = shape(key .. 'CTL', x - (w / 2 - r), y + cy, d, d, color, 'circle',
        role, layout, container)
      out[#out + 1] = shape(key .. 'CTR', x + (w / 2 - r), y + cy, d, d, color, 'circle',
        role, layout, container)
      out[#out + 1] = shape(key .. 'CBL', x - (w / 2 - r), y - cy, d, d, color, 'circle',
        role, layout, container)
      out[#out + 1] = shape(key .. 'CBR', x + (w / 2 - r), y - cy, d, d, color, 'circle',
        role, layout, container)
    end
    return out
  end
  S.rrect = rrect

  -- 热区外扩：命中区下限 96×56（设计单位），只补不足、不多补；返回设计单位下的 (w, h, gx, gy)
  S.hitBox = function(w, h, padMaxX, padMaxY)
    local gx = math.min(padMaxX or M.HIT.PAD_MAX, math.max(0, (KITV.minW - w) / 2))
    local gy = math.min(padMaxY or M.HIT.PAD_MAX, math.max(0, (KITV.minH - h) / 2))
    return w + 2 * gx, h + 2 * gy, gx, gy
  end

  -- ===== 屏：model + 画布 + 三态 → node 数组 =====
  S.gate = function(model, o)
    o = o or {}
    model = model or {}
    local out = {}

    -- 画布缩放：与 view_lobby 完全同一公式（设计单位 1280×720 板、k 夹在 [1,2]）
    local cv = o.canvas or {}
    local W = tonumber(cv.W or cv[1]) or 1600
    local H = tonumber(cv.H or cv[2]) or 900
    local device = (o.device == 'mobile') and 'mobile' or 'pc'
    local k = math.min(W / M.CARD.BASE_W, H / M.CARD.BASE_H)
    if k < M.CARD.KMIN then k = M.CARD.KMIN elseif k > M.CARD.KMAX then k = M.CARD.KMAX end
    local function px(v) return v * k end
    local function sh(key, x, y, w, h, color, s, role, layout, container)
      return shape(key, px(x), px(y), px(w), px(h), color, s, role, layout, container)
    end
    local function lbl(key, x, y, w, str, fontDesign, color, role, layout, align)
      return label(key, px(x), px(y), px(w), str, S.fontOf(fontDesign, k, device), color, role, layout, align)
    end
    local function pil(key, x, y, w, h, color, role, layout)
      return pill(key, px(x), px(y), px(w), px(h), color, role, layout)
    end
    local function push(list)
      for i = 1, #list do out[#out + 1] = list[i] end
    end

    -- ===== model → 屏上纯数据（缺字段安全缺省）=====
    local function truthy(v) return v == true or tonumber(v) == 1 end
    local role = (tonumber(model.role) == 1) and 1 or 0
    local pairIdx = math.floor(tonumber(model.pairIdx) or 0)
    if pairIdx < 0 then pairIdx = 0 elseif pairIdx > 3 then pairIdx = 3 end
    local pairTag = model.pairTag
    if pairTag == nil or pairTag == '' then
      local a, b = pairIdx * 2 + 1, pairIdx * 2 + 2
      pairTag = 'P' .. a .. b
    else
      pairTag = tostring(pairTag)
    end
    -- v1.2 SOLO（1v1）：同一张卡换成「你 / 对手」两行；队友/角色分工字段不使用。
    local solo = truthy(model.solo)
    local myReady, mateReady = truthy(model.myReady), truthy(model.mateReady)
    local mateNo = math.floor(tonumber(model.mateNo) or 0)
    local accent = S.pairColor(pairIdx + 1)
    local yes, no = S.copy(M.COPY_KEY.yes) or '已准备', S.copy(M.COPY_KEY.no) or '未准备'
    local mateStatus = mateReady and yes or no
    local roleText, mateText
    if solo then
      local myNo = math.floor(tonumber(model.myNo) or 0)
      local oppNo = math.floor(tonumber(model.oppNo) or 0)
      local myTag = (myNo > 0) and ('P' .. myNo) or '你'
      local oppTag = (oppNo > 0) and ('P' .. oppNo) or ''
      roleText = string.format(S.copy(M.COPY_KEY.soloSelf) or '你是 %s · 全操作', myTag)
      if oppNo > 0 then
        mateText = string.format(S.copy(M.COPY_KEY.oppFmt) or '对手 %s · %s', oppTag, mateStatus)
      else
        mateText = string.format(S.copy(M.COPY_KEY.oppEmpty) or '对手 待接入 · %s', mateStatus)
      end
    else
      local roleKey = (role == 0) and M.COPY_KEY.roleRot or M.COPY_KEY.roleAct
      local mateRoleKey = (role == 0) and M.COPY_KEY.roleNameAct or M.COPY_KEY.roleNameRot
      roleText = string.format(S.copy(roleKey) or '%s', pairTag)
      local mateRoleName = S.copy(mateRoleKey) or ''
      if mateNo > 0 then
        mateText = string.format(S.copy(M.COPY_KEY.mateFmt) or '队友 P%d（%s）· %s',
          mateNo, mateRoleName, mateStatus)
      else
        mateText = string.format(S.copy(M.COPY_KEY.mateEmpty) or '队友 待补位 · %s', mateStatus)
      end
    end
    local readyCount = (myReady and 1 or 0) + (mateReady and 1 or 0)
    local statusText = string.format(S.copy(M.COPY_KEY.statusFmt) or '已准备 %d/%d 人',
      readyCount, 2)
    local btnText = myReady and (S.copy(M.COPY_KEY.btnCancel) or '取消准备')
      or (S.copy(M.COPY_KEY.btnReady) or '我准备好了')

    -- ===== 三态（press > hover > focus）=====
    local st = M.STATE.NORMAL
    if o.press ~= nil and o.press == M.HIT.READY then
      st = M.STATE.PRESS
    elseif o.hover ~= nil and o.hover == M.HIT.READY then
      st = M.STATE.HOVER
    elseif o.focus ~= nil and o.focus == M.HIT.READY then
      st = M.STATE.FOCUS
    end
    local dy = (st == M.STATE.PRESS) and -KITV.pressDy or 0

    -- ===== 卡骨架（奶油卡 + 描边 + 顶部描金条）=====
    local LAY = M.LAYOUT
    push(rrect('mpPlayCard', 0, 0, px(M.CARD.W), px(M.CARD.H), px(M.CARD.R), COL.cream,
      M.ROLE.card, 'card', true))
    out[#out + 1] = sh('mpPlayRimT', 0, LAY.rimT, LAY.rimW, 3, COL.bezel, nil,
      M.ROLE.rim, 'rim', true)
    out[#out + 1] = sh('mpPlayRimB', 0, LAY.rimB, LAY.rimW, 3, COL.bezel, nil,
      M.ROLE.rim, 'rim', true)
    out[#out + 1] = sh('mpPlayRimL', LAY.rimL, 0, 3, LAY.rimH, COL.bezel, nil,
      M.ROLE.rim, 'rim', true)
    out[#out + 1] = sh('mpPlayRimR', LAY.rimR, 0, 3, LAY.rimH, COL.bezel, nil,
      M.ROLE.rim, 'rim', true)
    out[#out + 1] = sh('mpPlayTopBar', 0, LAY.topBarY, LAY.topBarW, LAY.topBarH, COL.gold,
      nil, M.ROLE.rim, 'rim', true)

    -- ===== 标题 / 副标题 / 描金线 =====
    out[#out + 1] = lbl('mpPlayTitleT', 0, LAY.titleY, LAY.titleW,
      S.copy(M.COPY_KEY.title) or '', M.FONT.title, COL.ink, M.ROLE.title, 'title')
    out[#out + 1] = lbl('mpPlaySubT', 0, LAY.subtitleY, LAY.subtitleW,
      S.copy(M.COPY_KEY.subtitle) or '', M.FONT.subtitle, COL.sub, M.ROLE.subtitle, 'subtitle')
    out[#out + 1] = sh('mpPlayRule', 0, LAY.ruleY, LAY.ruleW, 2, COL.goldDeep, nil,
      M.ROLE.rule, 'rule', true)

    -- ===== 我的角色行：对色淡底 + 左色条 + 第一人称文案 =====
    out[#out + 1] = sh('mpPlayRoleBand', 0, LAY.roleBandY, LAY.roleBandW, LAY.roleBandH,
      COL.band, nil, M.ROLE.roleBand, 'roleBand', true)
    out[#out + 1] = sh('mpPlayRoleBar', -LAY.roleBandW / 2 + LAY.roleBarInset, LAY.roleBandY,
      LAY.roleBarW, LAY.roleBarH, accent, nil, M.ROLE.roleBar, 'roleBand')
    out[#out + 1] = lbl('mpPlayRoleT', 0, LAY.roleBandY, LAY.roleTextW, roleText,
      M.FONT.line, COL.ink, M.ROLE.roleText, 'roleText')

    -- ===== 队友行（已准备 / 未准备；没补位就不编玩家号）=====
    out[#out + 1] = lbl('mpPlayMateT', 0, LAY.mateY, LAY.mateW, mateText,
      M.FONT.line, mateReady and COL.ink or COL.sub, M.ROLE.mate, 'mate')

    -- ===== 状态行 + 两格进度条（myReady + mateReady 计数）=====
    out[#out + 1] = lbl('mpPlayStatusT', 0, LAY.statusY, LAY.statusW,
      statusText, M.FONT.status, COL.ink, M.ROLE.status, 'status')
    out[#out + 1] = sh('mpPlayProgTrack', 0, LAY.progY, LAY.progW, LAY.progH, COL.track,
      nil, M.ROLE.progress, 'progress')
    if readyCount > 0 then
      local fw = LAY.progW * clamp01(readyCount / 2)
      if fw < 2 then fw = 2 end
      out[#out + 1] = sh('mpPlayProgFill', -LAY.progW / 2 + fw / 2, LAY.progY, fw, LAY.progH,
        (readyCount >= 2) and COL.green or COL.goldDeep, nil, M.ROLE.progress, 'progress')
    end

    -- ===== 主按钮胶囊（三态 + 按下下沉）=====
    push(pil('mpPlayBtn', 0, LAY.btnY + dy, LAY.btnW, LAY.btnH,
      S.btnColor(st, accent), M.ROLE.button, 'button'))
    out[#out + 1] = lbl('mpPlayBtnT', 0, LAY.btnY + dy, LAY.btnW - 24, btnText,
      KITV.fs, KITV.text, M.ROLE.buttonText, 'button')

    -- ===== 底部一句提示 =====
    out[#out + 1] = lbl('mpPlayHintT', 0, LAY.hintY, LAY.hintW,
      S.copy(M.COPY_KEY.hint) or '', M.FONT.hint, COL.dim, M.ROLE.hint, 'hint')

    -- ===== 选中描边（仅 focus 且只画在可操作项上）=====
    if st == M.STATE.FOCUS then
      local pad, tk = 3, 3
      local hw = LAY.btnW / 2 + pad + tk / 2
      local hh = LAY.btnH / 2 + pad + tk / 2
      local bw = LAY.btnW + 2 * pad + 2 * tk
      push({
        sh('mpPlayFocusRimT', 0, LAY.btnY + hh, bw, tk, accent, nil, M.ROLE.hitRim, 'hitRim', true),
        sh('mpPlayFocusRimB', 0, LAY.btnY - hh, bw, tk, accent, nil, M.ROLE.hitRim, 'hitRim', true),
        sh('mpPlayFocusRimL', 0 - hw, LAY.btnY, tk, LAY.btnH + 2 * pad, accent, nil,
          M.ROLE.hitRim, 'hitRim', true),
        sh('mpPlayFocusRimR', hw, LAY.btnY, tk, LAY.btnH + 2 * pad, accent, nil,
          M.ROLE.hitRim, 'hitRim', true),
      })
    end

    -- ===== 唯一热区（tpl='hit'，层 touch）=====
    -- 每个可交互项都出热区，不论当下是否可操作（render 只在创建那一刻读 cursor/on，
    -- 按状态增删会让「先禁用、后启用」的项永远绑不上监听）。准备闸按钮恒可点。
    local hw, hh = S.hitBox(LAY.btnW, LAY.btnH)
    local on, cursor = {}, {}
    if o.onHover then
      on.CursorEnter = function() o.onHover(M.HIT.READY, true) end
      on.CursorExit = function() o.onHover(M.HIT.READY, false) end
    end
    if o.onPress then
      on.CursorDown = function() o.onPress(M.HIT.READY, true) end
      on.CursorUp = function() o.onPress(M.HIT.READY, false) end
    end
    if o.onActivate then
      on.CursorClick = function() o.onActivate(M.HIT.READY) end
    end
    local kinds = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
    for i = 1, #kinds do
      if on[kinds[i]] then cursor[#cursor + 1] = kinds[i] end
    end
    out[#out + 1] = {
      key = 'mpPlayHit', name = 'mpPlayHit', role = M.ROLE.hit, layer = M.LAYER.hit,
      tpl = 'hit', pos = { px(0), px(LAY.btnY) }, size = { px(hw), px(hh) },
      hitId = M.HIT.READY, hitEnabled = true, container = true,
      layout = 'hit.' .. M.HIT.READY, cursor = cursor, on = on,
    }

    return out
  end

  -- 自检（带本实例的画布口径）：o 与 gate 同形，只读 o.canvas。
  S.lint = function(nodes, o)
    o = o or {}
    local cv = o.canvas or {}
    local W = tonumber(cv.W or cv[1]) or 1600
    local H = tonumber(cv.H or cv[2]) or 900
    local k = math.min(W / M.CARD.BASE_W, H / M.CARD.BASE_H)
    if k < M.CARD.KMIN then k = M.CARD.KMIN elseif k > M.CARD.KMAX then k = M.CARD.KMAX end
    return M.lint(nodes, {
      card = { x = 0, y = 0, w = M.CARD.W * k, h = M.CARD.H * k },
      minW = KITV.minW * k, minH = KITV.minH * k,
      budget = 60,
    })
  end

  return S
end

return M
