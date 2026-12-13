--[[==========================================================================
 tetris/view_mpvote.lua —— **通用**多人通知/确认条（顶部横条；当前唯一调用方：回大厅投票）
 ----------------------------------------------------------------------------
 为什么是「通用」而不是「回大厅专用」（2026-12-10 用户原话）：
   「这个面板多人游戏通用的呀。到时候16个人游玩，你不做有多少人确认了嘛？
     而且你这个设计，要通用一点。可以修改样式和位置和形状。」
   「这一个版本的形状，做成顶部的长条形通知。注意圆角，注意风格。
     之后10s中，可以复用这个多人通知确认套件。」
 ⇒ 本模块只认一个**纯数据 model**，不认业务：
      model = { mode='ask'|'wait', title, desc, yes, no, hint,
                progress={ cur, total }, showProgress }
    任何「全体玩家同意」类操作（回大厅/开始游戏/改模式/踢人…）传自己的 title/desc/按钮文案即可复用；
    10 秒级短通知也走同一套（mode='wait' 只画一颗按钮）。
 ⇒ 必须显示确认进度：progress.cur / progress.total（16 人局一眼看到「已确认 7/16」）。

 形态：**顶部通栏横条**（不是居中大卡，不遮罩——通知不打断游戏）：
   左：标题 + 说明两行；中：已确认 X/Y + 细进度条；右：按钮（ask 两颗「拒绝/同意」，wait 一颗「取消请求」）。
   圆角 26（条高 104）；底色卡白，左侧一条 3px 高光条标识态；全部走 modal→toast 语义层。
 两种交互态：
   · 'ask'  = 别人发起，等我表态
   · 'wait' = 我发起/已表态，等别人（进度条也会跟着涨）

 布局（设计单位 1280×720、中心原点、y 向上；坐标只经 px() 乘 k）。
 层：toast（80）—— 压在棋盘(30)/HUD(40)/触屏按钮(70) 之上；热区节点**最后创建**（同层后建在上）。

 契约：Lua 5.3；不 print；不 require；不调 game.*；chunk 顶层只有表与函数；return M。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.2-mpvote'

-- ===== 语义层（数字只在 view_layers 出现一次）=====
M.LAYER = { bar = 'toast', text = 'toast', hit = 'toast' }
M.ROLE = {
  bar = 'bar', accent = 'accent', title = 'title', desc = 'desc',
  progress = 'progress', progressBar = 'progressBar',
  button = 'button', buttonText = 'buttonText', hit = 'hit',
}

-- ===== 版面（设计单位 1280×720）=====
M.BASE = { W = 1280, H = 720, KMIN = 1, KMAX = 2 }
-- ⚠ 所有 y 都是「相对条中心 barY 的偏移」：条与内容永远同步。
-- 上一版把条的 y 写成了未 px 的 LAY.barY、内容却 px 了 ⇒ 条整体比文字低 45px（用户截图指出）。
M.LAYOUT = {
  -- A 稿（队友模板 A.png）：**全宽贴边通栏**、直角；圆角只出现在按钮/进度胶囊/徽章上。
  -- 条位于游戏顶栏（角色/对局中/说明）下方：条顶 ~55px、高 74 设计（92px）。
  barW = 1280, barH = 74, barR = 0, barY = 279,
  badgeDX = -586, badgeD = 34,
  titleX = -470, titleDY = 17, titleW = 300,
  descX = -470, descDY = -15, descW = 300,
  sepX = -318, sepW = 2, sepH = 38,
  progX = 0, progBoxW = 332, progBoxH = 58, progBoxR = 18,
  progTextDY = 12, progW = 300, progH = 8, progBarDY = -13,
  btnW = 92, btnH = 56, btnGap = 20, btnEdge = 556,
}
M.FONT = { title = 17, desc = 11, btn = 15, hint = 12, prog = 13, badge = 20 }
M.FONT_MIN = { pc = 12, mobile = 13 }

-- ===== 交互 =====（命中区下限照 config.NUM.UI_KIT 的口径）
M.HIT = { YES = 'mpvote.yes', NO = 'mpvote.no', MIN_W = 96, MIN_H = 56, PAD_MAX = 12, PRESS_DY = 4 }
M.STATE = { PRESS = 'press', HOVER = 'hover', FOCUS = 'focus', NORMAL = 'normal' }
M.MODE = { ASK = 'ask', WAIT = 'wait' }

-- ===== 文案键名契约（回大厅场景 → config.COPY.mp.vote 的点路径）=====
M.COPY_KEY = {
  titleAsk = 'mp.vote.titleAsk', descAsk = 'mp.vote.descAsk',
  titleWait = 'mp.vote.titleWait', descWait = 'mp.vote.descWait',
  yes = 'mp.vote.yes', no = 'mp.vote.no', cancel = 'mp.vote.cancel',
  hint = 'mp.vote.hint', progFmt = 'mp.vote.progFmt',
}

-- ===== 缺省文案（只在注入 copy 缺键时兜底；改文案只改 config.COPY.mp.vote）=====
M.TEXT = {
  mp = {
    vote = {
      titleAsk = '队友请求回大厅', descAsk = '超过半数同意即返回大厅',
      titleWait = '已请求回大厅', descWait = '等待其他人投票…',
      yes = '同意', no = '拒绝', cancel = '取消请求',
      hint = '超过半数同意才会回到大厅（少数服从多数）',
      progFmt = '已确认 %d/%d',
    },
  },
}

-- ===== 颜色/几何工具（ARGB 有符号 32 位；与 view_lobby / view_mpplay 同口径）=====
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

M.resolve = function(copy, path)
  local cur = copy
  if type(path) ~= 'string' then return nil end
  for part in string.gmatch(path, '[^.]+') do
    if type(cur) ~= 'table' then return nil end
    cur = cur[part]
  end
  return cur
end

M.leaves = function(tbl, prefix, out)
  out = out or {}
  if type(tbl) ~= 'table' then return out end
  for k, v in pairs(tbl) do
    local key = (prefix and (prefix .. '.') or '') .. tostring(k)
    if type(v) == 'table' then M.leaves(v, key, out) else out[key] = v end
  end
  return out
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
  if ox <= 0 or oy <= 0 then return 0 end
  return ox * oy
end

-- ===== 实例 =====
M.new = function(spec)
  spec = spec or {}
  local cfg = spec.config or {}
  local L = spec.layers
  local COPY = spec.copy or (cfg.COPY) or {}

  if L and L.order then
    for _, name in pairs(M.LAYER) do L.order(name) end
  end
  local function layerOf(name)
    if L and L.order then return L.order(name) end
    return 80
  end

  local S = {}
  S.order = layerOf
  S.resolve = M.resolve
  S.leaves = M.leaves
  S.mix = M.mix

  local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
  S.C = C

  local TH = cfg.THEME or {}
  local UCOL = (cfg.NUM and cfg.NUM.UI_COL) or {}
  local COL = {
    card = TH.card or C(255, 255, 255, 255),
    panel = TH.panel or C(255, 253, 251, 255),
    gold = TH.gold or C(255, 232, 200, 138),
    goldDeep = TH.goldDeep or C(255, 185, 138, 60),
    bezel = TH.bezel or C(255, 226, 213, 184),
    edge = TH.cardEdge or C(255, 231, 213, 174),
    ink = TH.textMain or C(255, 62, 74, 99),
    sub = TH.textSub or C(255, 74, 84, 100),
    dim = TH.textDim or C(255, 86, 95, 108),
    white = C(255, 255, 255, 255),
    green = cfg.COL_GREEN or C(255, 90, 220, 110),
    red = cfg.COL_RED or C(255, 240, 80, 90),
    gray = cfg.COL_GRAY or C(255, 146, 158, 178),
    btnBg = UCOL.btnBg or C(255, 234, 245, 252),
  }
  -- v2.5（用户「不要这个金色和黄色」）：**彻底去金/黄**。强调色改用对局屏外框的青蓝
  -- （MODE_THEME.coop.frame = 78,157,190）——通知条与对局盘同源；绿/红只留给投票进度与"同意"。
  local MODE_TH = cfg.MODE_THEME or {}
  COL.accent = (MODE_TH.coop and MODE_TH.coop.frame) or C(255, 78, 157, 190)  -- 青蓝
  COL.accentSoft = M.mix(COL.card, COL.accent, 0.20)        -- 淡青：进度胶囊/竖线底（太淡会看不出胶囊边界）
  COL.accentDeep = M.mix(COL.accent, COL.ink, 0.30)         -- 深青：徽章底
  COL.band = COL.accentSoft                                 -- 进度胶囊底（去米金）
  COL.track = M.mix(COL.card, COL.dim, 0.22)                -- 进度底：淡灰蓝
  COL.accentBg = COL.accent                                 -- 徽章底：实心青蓝
  COL.accentBgWait = COL.accentSoft                         -- wait 态徽章：淡青
  COL.accentInk = COL.white                                 -- 徽章字：白
  COL.fillYes = M.mix(COL.green, COL.ink, 0.35)             -- 同意条：深草绿
  COL.fillNo = M.mix(COL.red, COL.ink, 0.30)                -- 拒绝条：深玫红
  COL.btnYes = M.mix(COL.btnBg, COL.green, 0.58)            -- 同意按钮：淡草绿
  COL.btnNo = COL.btnBg                                     -- 拒绝按钮：淡蓝（主题控件底）
  S.COLOR = COL

  local function copy(path)
    local v = M.resolve(COPY, path)
    if v == nil then v = M.resolve(M.TEXT, path) end
    return v
  end
  S.copy = copy

  local function fontOf(design, k, device)
    local minF = M.FONT_MIN[device or 'pc'] or M.FONT_MIN.pc
    local r = math.floor((tonumber(design) or 16) * (k or 1) + 0.5)
    if r < minF then r = minF end
    return r
  end
  S.fontOf = fontOf

  -- ===== 节点工厂（tpl 与 view_mpplay/view_lobby 同口径；layer 存语义名字符串）=====
  local function shape(key, x, y, w, h, color, s, layer, role, layout, container)
    local n = { key = key, name = key, layer = layer, tpl = 'cell',
      pos = { x, y }, size = { w, h }, color = color, role = role, layout = layout }
    if s then n.image = { s = s } end
    if container then n.container = true end
    return n
  end

  local function label(key, x, y, w, str, font, color, layer, role, layout, align)
    return { key = key, name = key, layer = layer, tpl = 'stext',
      pos = { x, y }, size = { w, math.ceil(font * 1.45 + 6) }, text = str, font = font,
      fcolor = color, bg = 0, align = align or 'Middle', valign = 'Middle',
      role = role, layout = layout }
  end

  local function pill(key, x, y, w, h, color, layer, role, layout)
    local body = math.max(2, w - h)
    return {
      shape(key .. 'B', x, y, body, h, color, nil, layer, role, layout),
      shape(key .. 'L', x - body / 2, y, h, h, color, 'circle', layer, role, layout),
      shape(key .. 'R', x + body / 2, y, h, h, color, 'circle', layer, role, layout),
    }
  end

  -- 圆角矩形 = 中段 + 左右竖条 + 四角圆（7 节点；与 view_lobby.rrect 同款几何）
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
      out[#out + 1] = shape(key .. 'CTL', x - (w / 2 - r), y + cy, d, d, color, 'circle', layer, role, layout, container)
      out[#out + 1] = shape(key .. 'CTR', x + (w / 2 - r), y + cy, d, d, color, 'circle', layer, role, layout, container)
      out[#out + 1] = shape(key .. 'CBL', x - (w / 2 - r), y - cy, d, d, color, 'circle', layer, role, layout, container)
      out[#out + 1] = shape(key .. 'CBR', x + (w / 2 - r), y - cy, d, d, color, 'circle', layer, role, layout, container)
    end
    return out
  end

  -- 按钮三态：底色是主题派生的淡底（btnYes/btnNo），悬停向模式色微提亮、按下压深
  local function btnColor(st, base, accent)
    if st == M.STATE.PRESS then return M.mix(base, COL.ink, 0.14) end
    if st == M.STATE.HOVER then return M.mix(base, accent, 0.18) end
    return base
  end

  local function hitBox(w, h)
    local gx = math.min(M.HIT.PAD_MAX, math.max(0, (M.HIT.MIN_W - w) / 2))
    local gy = math.min(M.HIT.PAD_MAX, math.max(0, (M.HIT.MIN_H - h) / 2))
    return w + 2 * gx, h + 2 * gy
  end

  -- ===== 通用屏：纯 model → node 数组 =====
  -- model 字段：
  --   mode        'ask' | 'wait'（缺省 ask）
  --   title/desc/hint  字符串（缺省取回大厅文案，保证旧调用不破）
  --   yes/no     按钮文案（ask 用 yes+no；wait 只用 yes 画「取消请求」）
  --   progress   { cur, total }（可选；有 total>0 就画进度条 + 「已确认 X/Y」）
  S.confirm = function(model, o)
    o = o or {}
    model = model or {}
    local out = {}
    local cv = o.canvas or {}
    local W = tonumber(cv.W or cv[1]) or 1600
    local H = tonumber(cv.H or cv[2]) or 900
    local device = (o.device == 'mobile') and 'mobile' or 'pc'
    local k = math.min(W / M.BASE.W, H / M.BASE.H)
    if k < M.BASE.KMIN then k = M.BASE.KMIN elseif k > M.BASE.KMAX then k = M.BASE.KMAX end
    local function px(v) return v * k end
    local function sh(key, x, y, w, h, color, s, role, layout, container)
      return shape(key, px(x), px(y), px(w), px(h), color, s, M.LAYER.bar, role, layout, container)
    end
    local function lbl(key, x, y, w, str, fontDesign, color, role, layout, align)
      return label(key, px(x), px(y), px(w), str, fontOf(fontDesign, k, device), color,
        M.LAYER.text, role, layout, align)
    end
    local function push(list) for i = 1, #list do out[#out + 1] = list[i] end end

    local mode = (model.mode == M.MODE.WAIT) and M.MODE.WAIT or M.MODE.ASK
    local ask = (mode == M.MODE.ASK)
    local LAY = M.LAYOUT
    local title = model.title or copy(ask and M.COPY_KEY.titleAsk or M.COPY_KEY.titleWait) or ''
    local desc = model.desc or copy(ask and M.COPY_KEY.descAsk or M.COPY_KEY.descWait) or ''
    local hint = model.hint or copy(M.COPY_KEY.hint) or ''
    -- v2.3（用户「看到同意和拒绝的实时人数，超过半数认为同意，少数服从多数」）：
    -- progress = { agree, reject, total }，两个数都显示；旧调用方的 progress.cur 当作 agree 兼容。
    local prog = model.progress or {}
    local agree = math.max(0, math.floor(tonumber(prog.agree or prog.cur) or 0))
    local reject = math.max(0, math.floor(tonumber(prog.reject) or 0))
    local total = math.max(0, math.floor(tonumber(prog.total) or 0))
    local showProg = (model.showProgress ~= false) and total > 0

    -- ① 通栏条（A 稿）：全宽贴边、直角 —— 系统级通知形态
    push(rrect('mpVoteBar', 0, px(LAY.barY), px(LAY.barW), px(LAY.barH), px(LAY.barR), COL.card,
      M.LAYER.bar, M.ROLE.bar, 'bar', false))
    -- 条底描边：对局屏青蓝（去金），让这条通知看起来是游戏里的卡片而不是系统弹窗
    out[#out + 1] = sh('mpVoteBarEdge', 0, LAY.barY - LAY.barH / 2, LAY.barW, 2, COL.accent,
      nil, M.ROLE.bar, 'barEdge')
    -- ② 左：金色圆形徽章（!）+ 标题 + 副标题 + 竖分隔线
    local accentCol = ask and COL.accent or COL.accentSoft
    out[#out + 1] = sh('mpVoteBadge', LAY.badgeDX, LAY.barY, LAY.badgeD, LAY.badgeD,
      (ask and COL.accentBg or COL.accentBgWait), 'circle', M.ROLE.accent, 'badge', true)
    out[#out + 1] = lbl('mpVoteBadgeT', LAY.badgeDX, LAY.barY, LAY.badgeD, '!',
      M.FONT.badge, COL.accentInk, M.ROLE.accent, 'badge')
    out[#out + 1] = lbl('mpVoteTitle', LAY.titleX, LAY.barY + LAY.titleDY, LAY.titleW, title,
      M.FONT.title, COL.ink, M.ROLE.title, 'title')
    out[#out + 1] = lbl('mpVoteDesc', LAY.descX, LAY.barY + LAY.descDY, LAY.descW, desc,
      M.FONT.desc, COL.sub, M.ROLE.desc, 'desc')
    out[#out + 1] = sh('mpVoteSep', LAY.sepX, LAY.barY, LAY.sepW, LAY.sepH, COL.accentSoft,
      nil, M.ROLE.desc, 'sep')
    -- ③ 中：米色进度胶囊（同意/拒绝 + 双色条 + 50% 白色刻线）
    if showProg then
      push(rrect('mpVoteProgBox', px(LAY.progX), px(LAY.barY), px(LAY.progBoxW),
        px(LAY.progBoxH), px(LAY.progBoxR), COL.band, M.LAYER.bar, M.ROLE.progressBar,
        'progressBox', true))
      local fmt = copy(M.COPY_KEY.progFmt) or '同意 %d · 拒绝 %d'
      out[#out + 1] = lbl('mpVoteProgT', LAY.progX, LAY.barY + LAY.progTextDY, LAY.progW,
        string.format(fmt, agree, reject), M.FONT.prog, COL.ink, M.ROLE.progress, 'progress')
      out[#out + 1] = sh('mpVoteProgBar', LAY.progX, LAY.barY + LAY.progBarDY, LAY.progW,
        LAY.progH, COL.track, nil, M.ROLE.progressBar, 'progressBar', true)
      if total > 0 then
        local aFrac = math.min(1, agree / total)
        local rFrac = math.min(1, reject / total)
        if aFrac > 0 then
          local fw = math.max(2, LAY.progW * aFrac)
          local fx = LAY.progX - LAY.progW / 2 + fw / 2
          out[#out + 1] = sh('mpVoteProgFill', fx, LAY.barY + LAY.progBarDY, fw, LAY.progH,
            COL.fillYes, nil, M.ROLE.progressBar, 'progressBar')
        end
        if rFrac > 0 then
          local fw = math.max(2, LAY.progW * rFrac)
          local fx = LAY.progX + LAY.progW / 2 - fw / 2
          out[#out + 1] = sh('mpVoteProgRej', fx, LAY.barY + LAY.progBarDY, fw, LAY.progH,
            COL.fillNo, nil, M.ROLE.progressBar, 'progressBar')
        end
        -- 50% 刻线（A 稿细节：白色细线标出"过半"位置，一眼看出还差几票）
        out[#out + 1] = sh('mpVoteProgHalf', LAY.progX, LAY.barY + LAY.progBarDY, 3, 12,
          COL.white, nil, M.ROLE.progressBar, 'progressBar')
      end
    end

    -- ④ 按钮（右对齐；ask 两颗「拒绝/同意」，wait 一颗「取消请求」）
    local function button(key, hitId, x, label, base, accent)
      local st = M.STATE.NORMAL
      if o.press ~= nil and o.press == hitId then st = M.STATE.PRESS
      elseif o.hover ~= nil and o.hover == hitId then st = M.STATE.HOVER end
      local dy = (st == M.STATE.PRESS) and -M.HIT.PRESS_DY or 0
      -- ⚠ pill() 是原始几何工厂（不 px）：尺寸/位置都要调用方先 px，否则按钮会向中心缩并贴在一起。
      push(pill('mpVoteBtn' .. key, px(x), px(LAY.barY + dy), px(LAY.btnW), px(LAY.btnH),
        btnColor(st, base, accent), M.LAYER.bar, M.ROLE.button, 'btn' .. key))
      out[#out + 1] = lbl('mpVoteBtnT' .. key, x, LAY.barY + dy, LAY.btnW - 14, label,
        M.FONT.btn, COL.ink, M.ROLE.buttonText, 'btn' .. key)
      local hw, hh = hitBox(LAY.btnW, LAY.btnH)
      local on, cursor = {}, {}
      if o.onHover then
        on.CursorEnter = function() o.onHover(hitId, true) end
        on.CursorExit = function() o.onHover(hitId, false) end
      end
      if o.onPress then
        on.CursorDown = function() o.onPress(hitId, true) end
        on.CursorUp = function() o.onPress(hitId, false) end
      end
      if o.onActivate then on.CursorClick = function() o.onActivate(hitId) end end
      local kinds = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
      for i = 1, #kinds do if on[kinds[i]] then cursor[#cursor + 1] = kinds[i] end end
      out[#out + 1] = {
        key = 'mpVoteHit' .. key, name = 'mpVoteHit' .. key, role = M.ROLE.hit,
        layer = M.LAYER.hit, tpl = 'hit',
        pos = { px(x), px(LAY.barY + dy) }, size = { px(hw), px(hh) },
        hitId = hitId, hitEnabled = true, container = true,
        layout = 'hit.' .. hitId, cursor = cursor, on = on,
      }
    end

    -- noButtons（v2.3）：我已经投过票 —— 面板保留但只显示进度，让玩家看到同意/拒绝人数在涨，
    -- 直到过半通过/作废或对方撤回（否则一点就收起来，等于看不到"实时人数"）。
    if not model.noButtons then
      if ask then
        local yesX = LAY.btnEdge - LAY.btnW / 2
        local noX = yesX - LAY.btnW - LAY.btnGap
        button('No', M.HIT.NO, noX, model.no or copy(M.COPY_KEY.no) or '拒绝', COL.btnNo, COL.gray)
        button('Yes', M.HIT.YES, yesX, model.yes or copy(M.COPY_KEY.yes) or '同意', COL.btnYes, COL.green)
      else
        button('Yes', M.HIT.YES, LAY.btnEdge - LAY.btnW / 2,
          model.yes or copy(M.COPY_KEY.cancel) or '取消请求', COL.btnNo, COL.gray)
      end
    end

    -- hint 不再单独画（用户：「中间文字没有容器包裹，丑」）——"超过半数"的规则写进 desc 文案。
    return out
  end

  -- 回大厅场景的便捷包装（旧调用方/测试兼容）：mode + progress，文案走 config.COPY.mp.vote
  S.panel = function(model, o)
    model = model or {}
    local ask = (model.mode ~= M.MODE.WAIT)
    local p = model.progress or {}
    return S.confirm({
      mode = model.mode,
      title = model.title or copy(ask and M.COPY_KEY.titleAsk or M.COPY_KEY.titleWait),
      desc = model.desc or copy(ask and M.COPY_KEY.descAsk or M.COPY_KEY.descWait),
      yes = model.yes, no = model.no, hint = model.hint,
      noButtons = model.noButtons,
      progress = { agree = p.agree or p.cur, reject = p.reject, total = p.total },
    }, o)
  end

  -- 自检（预算 48；热区下限/重叠两条判据；横向通栏必须不出画布）
  S.lint = function(nodes, o)
    o = o or {}
    local issues = {}
    local list = nodes or {}
    local hits = {}
    for i = 1, #list do
      if list[i].tpl == 'hit' then hits[#hits + 1] = list[i] end
    end
    local cv = o.canvas or {}
    local W = tonumber(cv.W or cv[1]) or 1600
    local H = tonumber(cv.H or cv[2]) or 900
    local k = math.min(W / M.BASE.W, H / M.BASE.H)
    if k < M.BASE.KMIN then k = M.BASE.KMIN elseif k > M.BASE.KMAX then k = M.BASE.KMAX end
    for i = 1, #hits do
      local sz = hits[i].size or {}
      if (sz[1] or 0) + 0.01 < M.HIT.MIN_W * k or (sz[2] or 0) + 0.01 < M.HIT.MIN_H * k then
        issues[#issues + 1] = { code = 'N_HIT_SIZE', key = hits[i].key, msg = '热区小于下限' }
      end
    end
    for i = 1, #hits do for j = i + 1, #hits do
      if M.overlap(hits[i], hits[j]) > 0 then
        issues[#issues + 1] = { code = 'N_HIT_OVERLAP', key = hits[i].key, msg = '热区重叠' }
      end
    end end
    for i = 1, #list do
      local n = list[i]
      if n.size then
        local x0, _, x1 = M.rect(n)
        if x0 < -W / 2 - 1 or x1 > W / 2 + 1 then
          issues[#issues + 1] = { code = 'N_OUT_OF_CANVAS', key = n.key, msg = '横向出画布' }
        end
      end
    end
    return issues
  end

  return S
end

return M
