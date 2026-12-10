--[[==========================================================================
 tetris/view_mpvote.lua —— 「回大厅」双方确认面板（纯描述；对局任意阶段浮层）
 ----------------------------------------------------------------------------
 为什么要有这个文件（2026-12-10 真机第四条反馈，用户原话）：
   「回到主页重新开始选模式或者直接结算退出，都是需要全体玩家同意的。这个没有。」
 服务端 v1.3 已有投票协议（KIND_LEAVE=10 申请，第二位不同玩家同意才回 VOTE），v2.1 又补了
 KIND_LEAVE_CANCEL=11（撤回/拒绝）与 seatHi.bit30（leavePending）。但客户端当时只在 topBanner
 写一行「队友请求回大厅 · 按 V 同意」——**触屏端没有 V 键**，面板也不会自己出现，于是对方永远
 无法同意，房间卡在半截请求上（f22 里 run-leave-ignored 刷屏 20+ 次就是这条）。
 ⇒ 本视图只画一件事：居中确认面板 + 两颗按钮 + 热区。状态由服务端每拍的 leavePending 位单一驱动。

 两种模式（model.mode）：
   · 'ask'  = 对方发起：标题「队友请求回大厅」+ [拒绝] [同意]
   · 'wait' = 我方发起：标题「已请求回大厅」+ 说明「等待队友同意…」+ [取消请求]

 布局：设计单位 1280×720、中心原点、y 向上；所有坐标只经 px() 乘 k。
 层：全部 modal（90）—— 要压在对局屏的棋盘(30)/HUD(40)/触屏按钮(70) 之上；热区节点**最后创建**
 ⇒ 同层按创建时序，后建在上（官方层序规则见 view_layers.lua）。

 契约：Lua 5.3；不 print；不 require；不调 game.*；chunk 顶层只有表与函数；return M。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-mpvote'

-- ===== 语义层（数字只在 view_layers 出现一次）=====
M.LAYER = { scrim = 'modal', card = 'modal', text = 'modal', hit = 'modal' }
M.ROLE = {
  scrim = 'scrim', card = 'card', title = 'title', desc = 'desc',
  button = 'button', buttonText = 'buttonText', hit = 'hit',
}

-- ===== 版面（设计单位 1280×720）=====
M.BASE = { W = 1280, H = 720, KMIN = 1, KMAX = 2 }
M.LAYOUT = {
  cardW = 470, cardH = 220, cardR = 20,
  titleY = 66, descY = 16,
  btnW = 168, btnH = 54, btnGap = 34, btnY = -66,
  hintY = -136,
}
M.FONT = { title = 24, desc = 16, btn = 20, hint = 13 }
M.FONT_MIN = { pc = 12, mobile = 13 }

-- ===== 交互 =====（命中区下限照 config.NUM.UI_KIT 的口径）
M.HIT = { YES = 'mpvote.yes', NO = 'mpvote.no', MIN_W = 96, MIN_H = 56, PAD_MAX = 12, PRESS_DY = 4 }
M.STATE = { PRESS = 'press', HOVER = 'hover', FOCUS = 'focus', NORMAL = 'normal' }
M.MODE = { ASK = 'ask', WAIT = 'wait' }

-- ===== 文案键名契约（语义位 → config.COPY.mp.vote 的点路径）=====
M.COPY_KEY = {
  titleAsk = 'mp.vote.titleAsk', descAsk = 'mp.vote.descAsk',
  titleWait = 'mp.vote.titleWait', descWait = 'mp.vote.descWait',
  yes = 'mp.vote.yes', no = 'mp.vote.no', cancel = 'mp.vote.cancel',
  hint = 'mp.vote.hint',
}

-- ===== 缺省文案（只在注入 copy 缺键时兜底；改文案只改 config.COPY.mp.vote）=====
M.TEXT = {
  mp = {
    vote = {
      titleAsk = '队友请求回大厅', descAsk = '同意后全房间回到大厅，重新选模式',
      titleWait = '已请求回大厅', descWait = '等待队友同意…（对方同意后回到大厅）',
      yes = '同意', no = '拒绝', cancel = '取消请求',
      hint = '双方都同意才会回到大厅',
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
    return 90
  end

  local S = {}
  S.order = layerOf
  S.resolve = M.resolve
  S.leaves = M.leaves
  S.mix = M.mix

  local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
  S.C = C

  local TH = cfg.THEME or {}
  local COL = {
    card = TH.card or C(255, 255, 255, 255),
    gold = TH.gold or C(255, 232, 200, 138),
    ink = TH.textMain or C(255, 62, 74, 99),
    sub = TH.textSub or C(255, 74, 84, 100),
    dim = TH.textDim or C(255, 86, 95, 108),
    white = C(255, 255, 255, 255),
    green = cfg.COL_GREEN or C(255, 90, 220, 110),
    gray = cfg.COL_GRAY or C(255, 146, 158, 178),
  }
  COL.band = M.mix(COL.card, COL.gold, 0.14)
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

  -- ===== 节点工厂（tpl 与 view_mpplay/view_lobby 同口径）=====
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

  -- 按钮三态：常态主按钮=卡色向绿混；次按钮=卡色向灰混；hover 再向金/绿加饱和；press 压深。
  local function btnColor(st, accent)
    local base = M.mix(COL.card, accent, 0.45)
    if st == M.STATE.PRESS then return M.mix(base, COL.ink, 0.14) end
    if st == M.STATE.HOVER then return M.mix(base, accent, 0.30) end
    return base
  end

  local function hitBox(w, h)
    local gx = math.min(M.HIT.PAD_MAX, math.max(0, (M.HIT.MIN_W - w) / 2))
    local gy = math.min(M.HIT.PAD_MAX, math.max(0, (M.HIT.MIN_H - h) / 2))
    return w + 2 * gx, h + 2 * gy
  end

  -- ===== 屏：model + 画布 + 三态 → node 数组 =====
  S.panel = function(model, o)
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
      -- layer 存**语义名字符串**（render 内部再查层号）：与 view_mpplay/view_lobby 同口径。
    -- 写成 layerOf(...) 数字会让 render 报「view_layers: 未知层 90」。
    return shape(key, px(x), px(y), px(w), px(h), color, s, M.LAYER.card, role, layout, container)
    end
    local function lbl(key, x, y, w, str, fontDesign, color, role, layout)
      return label(key, px(x), px(y), px(w), str, fontOf(fontDesign, k, device), color,
        M.LAYER.text, role, layout)
    end
    local function push(list) for i = 1, #list do out[#out + 1] = list[i] end end

    local mode = (model.mode == M.MODE.WAIT) and M.MODE.WAIT or M.MODE.ASK
    local ask = (mode == M.MODE.ASK)
    local LAY = M.LAYOUT

    -- ① 遮罩（整屏压暗；真机 A 通道不可靠 ⇒ 用不透明深色还不够盖住棋盘，取 0xD0 让背景可见但不可点）
    out[#out + 1] = { key = 'mpVoteScrim', name = 'mpVoteScrim', layer = M.LAYER.scrim,
      tpl = 'cell', pos = { 0, 0 }, size = { px(M.BASE.W) + 240, px(M.BASE.H) + 240 },
      color = 0xD0000000, seq = -1 }

    -- ② 面板卡
    push(rrect('mpVoteCard', 0, 0, px(LAY.cardW), px(LAY.cardH), px(LAY.cardR), COL.card,
      M.LAYER.card, M.ROLE.card, 'card', true))
    -- ③ 标题 + 说明
    local title = copy(ask and M.COPY_KEY.titleAsk or M.COPY_KEY.titleWait) or ''
    local desc = copy(ask and M.COPY_KEY.descAsk or M.COPY_KEY.descWait) or ''
    out[#out + 1] = lbl('mpVoteTitle', 0, LAY.titleY, LAY.cardW - 44, title, M.FONT.title,
      COL.ink, M.ROLE.title, 'title')
    out[#out + 1] = lbl('mpVoteDesc', 0, LAY.descY, LAY.cardW - 56, desc, M.FONT.desc,
      COL.sub, M.ROLE.desc, 'desc')
    -- ④ 底部小字：双方同意才会回大厅
    local hint = copy(M.COPY_KEY.hint) or ''
    out[#out + 1] = lbl('mpVoteHint', 0, LAY.hintY, LAY.cardW - 60, hint, M.FONT.hint,
      COL.dim, M.ROLE.desc, 'hint')

    -- ⑤ 按钮（ask：拒绝/同意两颗；wait：取消请求一颗居中）
    local function button(key, hitId, x, label, accent, role)
      local st = M.STATE.NORMAL
      if o.press ~= nil and o.press == hitId then st = M.STATE.PRESS
      elseif o.hover ~= nil and o.hover == hitId then st = M.STATE.HOVER end
      local dy = (st == M.STATE.PRESS) and -M.HIT.PRESS_DY or 0
      -- ⚠ pill() 是原始几何工厂（不 px），尺寸/位置都要调用方先 px：只 px 尺寸不 px 坐标，
      -- 1600×900 下两颗按钮会向中心各缩 25 设计单位并贴在一起（出图实测过）。
      push(pill('mpVoteBtn' .. key, px(x), px(LAY.btnY + dy), px(LAY.btnW), px(LAY.btnH),
        btnColor(st, accent), M.LAYER.card, M.ROLE.button, 'btn' .. key))
      out[#out + 1] = lbl('mpVoteBtnT' .. key, x, LAY.btnY + dy, LAY.btnW - 20, label,
        M.FONT.btn, COL.ink, M.ROLE.buttonText, 'btn' .. key)
      -- ⚠ 与 view_mpplay 同一口径：hitBox 吃**设计单位**、输出设计单位，最后统一 px()。
      -- 之前写成 hitBox(px(w), px(h)) 会把「设计单位下限 96×56」拿去和 px 后尺寸比 ⇒
      -- 1600 宽下热区高 67.5 < 70，测试判 N_HIT_SIZE。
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
      if o.onActivate then
        on.CursorClick = function() o.onActivate(hitId) end
      end
      local kinds = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
      for i = 1, #kinds do if on[kinds[i]] then cursor[#cursor + 1] = kinds[i] end end
      out[#out + 1] = {
        key = 'mpVoteHit' .. key, name = 'mpVoteHit' .. key, role = M.ROLE.hit,
        layer = M.LAYER.hit, tpl = 'hit',
        pos = { px(x), px(LAY.btnY + dy) }, size = { px(hw), px(hh) },
        hitId = hitId, hitEnabled = true, container = true,
        layout = 'hit.' .. hitId, cursor = cursor, on = on,
      }
    end

    if ask then
      local yesLbl = copy(M.COPY_KEY.yes) or '同意'
      local noLbl = copy(M.COPY_KEY.no) or '拒绝'
      local dx = (LAY.btnW + LAY.btnGap) / 2
      button('No', M.HIT.NO, -dx, noLbl, COL.gray)
      button('Yes', M.HIT.YES, dx, yesLbl, COL.green)
    else
      local cancelLbl = copy(M.COPY_KEY.cancel) or '取消请求'
      button('Yes', M.HIT.YES, 0, cancelLbl, COL.gray)
    end

    return out
  end

  -- 自检（预算 40；热区下限/重叠两条判据）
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
    return issues
  end

  return S
end

return M
