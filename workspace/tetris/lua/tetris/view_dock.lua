--[[==========================================================================
 tetris/view_dock.lua —— 桌面壳底部 dock 的**纯描述**（opts → node 数组）
 ----------------------------------------------------------------------------
 只回答一个问题：「这一帧 dock 在哪、画四个什么按钮、大厅角标写几」。
 不创建控件、不读引擎时间、不 require 任何 tetris 模块（config / layers / kit 由 spec 注入）。
 契约：Lua 5.3；不 print；不调用引擎 API；chunk 顶层只有表与函数；return M。

 设计真源：docs/multiplayer-rules-v1.md §14.13.2（2026-12-11 用户裁决）
   · dock 常驻底部：主页 / 大厅 / 角色 / 说明；大厅带角标（房间人数 / 未读）。
   · 原底注「1-4 选模式 · 任意键 = 休闲 · H 游戏说明」收进 dock 或挪到 dock 上方
     ⇒ 本模块把它画在 dock 条**上方**一行小字（opts.hint）。
   · 最小化的大厅窗口「收进底部 dock」⇒ dock 的「大厅」项就是还原入口（opts.minimized
     时给该字段加一个小圆点，与角标分开：角标=人数，圆点=窗口已收起）。

 几何口径（设备像素，不是设计单位）：
   · 条宽 = 4×itemW + 3×gap + 2×pad，水平居中；y = -H/2 + barH/2 + 10k —— 贴着画布下沿，
     换画布/设备只跟着 k 缩放（k = clamp(min(W/1280, H/720), 1, 2)，与 view_lobby 同一条公式）。
   · 为什么不用设计单位再乘 k 摆位：dock 的价值就是「永远贴边」，贴边量必须由画布高决定，
     不能由 1280×720 的板心决定。

 层（数字只在 view_layers 里出现一次）：
   底条 / 单项底 / 文字 → toast(80)；热区 → modal(90)。
   dock 必须压在大厅窗口（panel/card/touch ≤ 70）之上：窗口最小化后只剩 dock 能点回来。

 与大厅的耦合只有三个入参（都由 scr_lobby/main 注入，本模块不自己判断）：
   opts.active     'home' | 'lobby' | 'roster' | 'help' —— 当前高亮项
   opts.badge      nil | string（大厅角标：房间人数；nil = 不画）
   opts.minimized  true = 大厅窗口收起了（「大厅」项加一个回收圆点）

 文案单一来源：config.COPY.dock（M.COPY_KEY 给出点路径；缺键回落 M.TEXT）。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-dock'

-- ===== 语义层 / 角色（测试按 role 找，不靠 key 命名约定）=====
M.LAYER = { bar = 'toast', text = 'toast', hit = 'modal' }
M.ROLE = {
  bar = 'dockBar', item = 'dockItem', label = 'dockLabel', badge = 'dockBadge',
  dot = 'dockDot', hint = 'dockHint', hit = 'hit',
}

-- ===== 版面（设备像素；k 缩放）=====
M.BAR = { H = 50, PAD = 12, ITEM_H = 36, GAP = 10, BOTTOM = 10, HINT_GAP = 12, R = 18 }
M.ITEM = { W = 132 }
M.FONT = { label = 16, hint = 13, badge = 12 }
M.BADGE = { D = 20 }
M.DOT = { D = 8 }

M.ITEMS = { 'home', 'lobby', 'roster', 'help' }

-- 文案点路径（单一来源 = config.COPY.dock）
M.COPY_KEY = {
  home = 'dock.home', lobby = 'dock.lobby', roster = 'dock.roster', help = 'dock.help',
  hint = 'dock.hint',
}
M.TEXT = {
  home = '主页', lobby = '大厅', roster = '角色', help = '说明',
  hint = '1-4 选模式 · 任意键 = 休闲 · H 游戏说明',
}

-- hitId（与 scr_lobby/main 的动作分发同一份词表；测试逐值断言）
M.ID = {
  home = 'dock.home', lobby = 'dock.lobby', roster = 'dock.roster', help = 'dock.help',
}

-- 点路径解析（COPY 是嵌套表；缺键返回 nil）
M.resolve = function(root, path)
  local cur = root
  for key in string.gmatch(tostring(path or ''), '[^.]+') do
    if type(cur) ~= 'table' then return nil end
    cur = cur[key]
  end
  return cur
end

M.mix = function(a, b, t)
  local function ch(c) local v = c or 0 if v < 0 then v = v + 4294967296 end return v end
  local function comp(v, sh) return math.floor(v / sh) % 256 end
  local av, bv = ch(a), ch(b)
  local function blend(sh) return math.floor(comp(av, sh) * (1 - t) + comp(bv, sh) * t + 0.5) end
  local aa = blend(16777216)
  -- 不透明底：dock 是桌面常驻件，不做半透明（半透明会与标题页文字叠色）
  return 4278190080 + blend(65536) * 65536 + blend(256) * 256 + blend(1)
end

M.new = function(spec)
  spec = spec or {}
  local cfg = spec.config or {}
  local L = spec.layers
  local K = spec.kit
  local COPY = spec.copy or (cfg.COPY) or {}
  if L and L.order then
    for _, name in pairs(M.LAYER) do L.order(name) end
  end
  local function layerOf(name)
    if L and L.order then return L.order(name) end
    return 80
  end
  local S = {}
  S.order = function(name) return layerOf(name or M.LAYER.bar) end
  local TH = cfg.THEME or {}
  local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
  S.C = C
  S.COLOR = {
    bar = TH.card or C(255, 255, 255, 255),
    edge = TH.bezel or C(255, 226, 213, 184),
    ink = TH.textMain or C(255, 62, 74, 99),
    dim = TH.textDim or C(255, 102, 112, 128),
    gold = TH.gold or C(255, 232, 200, 138),
    goldDeep = TH.goldDeep or C(255, 185, 138, 60),
    item = TH.band or C(255, 246, 238, 224),
    accent = (cfg.MODE_THEME and cfg.MODE_THEME.coop and cfg.MODE_THEME.coop.accent)
      or C(255, 143, 216, 240),
  }
  local COL = S.COLOR
  S.copy = function(path)
    local v = M.resolve(COPY, path)
    if v == nil then v = M.resolve(M.TEXT, path) end
    return v
  end
  S.fontOf = function(design, k)
    local r = math.floor((tonumber(design) or 14) * (k or 1) + 0.5)
    return r < 12 and 12 or r
  end
  -- 单件形状（不做重叠拼装：dock 是实心件，但保持与大厅同一套「单件优先」纪律）
  local function shape(key, x, y, w, h, color, shp, layer, role, layout, container)
    local n = { key = key, name = key, layer = layer or M.LAYER.bar, tpl = 'cell',
      pos = { x, y }, size = { w, h }, color = color, role = role, layout = layout }
    if shp then n.image = { s = shp } end
    if container then n.container = true end
    return n
  end
  local function label(key, x, y, w, str, font, color, layer, role, layout)
    local node
    if K and K.text then
      node = K.text { key = key, x = x, y = y, w = w, text = str, font = font,
        color = color, layer = layer or M.LAYER.text }
      node.role = role
      node.layout = layout
    else
      local h = math.ceil(font * 1.45 + 6)
      node = { key = key, name = key, layer = layer or M.LAYER.text, tpl = 'stext',
        pos = { x, y }, size = { w, h }, text = str, font = font, fcolor = color,
        bg = 0, align = 'Middle', valign = 'Middle', role = role, layout = layout }
    end
    return node
  end

  -- ===== 一屏 dock =====
  -- opts = { canvas = {W,H} | {w,h}, device, active, badge, minimized, hover, press,
  --          onHover, onPress, onActivate, hint }
  S.screen = function(o)
    o = o or {}
    -- dock id 规则：固定四项沿用 dock.<id>（与既有 UI4/测试一致）；注册窗口 id 直接 dock.<id>
    local function DOCK_ID(id) return (id:match('^[%w_]+$') and ('dock.' .. id)) or id end
    local out = {}
    local cv = o.canvas or {}
    local W = tonumber(cv.W or cv.w or cv[1]) or 1600
    local H = tonumber(cv.H or cv.h or cv[2]) or 900
    local k = math.min(W / 1280, H / 720)
    if k < 1 then k = 1 elseif k > 2 then k = 2 end
    local B, IT = M.BAR, M.ITEM
    local barH = math.floor(B.H * k + 0.5)
    local itemH = math.floor(B.ITEM_H * k + 0.5)
    local itemW = math.floor(IT.W * k + 0.5)
    local gap = math.floor(B.GAP * k + 0.5)
    local pad = math.floor(B.PAD * k + 0.5)
    -- items 由 shell 注入（桌面 API：条目来自注册表 + badge）；缺省 = 固定四项（纯描述测试走这条）
    local items = o.items
    if type(items) ~= 'table' or #items == 0 then
      items = {
        { id = 'home', label = S.copy(M.COPY_KEY.home) },
        { id = 'lobby', label = S.copy(M.COPY_KEY.lobby), badge = o.badge,
          minimized = o.minimized },
        { id = 'roster', label = S.copy(M.COPY_KEY.roster) },
        { id = 'help', label = S.copy(M.COPY_KEY.help) },
      }
    end
    local barW = itemW * #items + gap * (#items - 1) + pad * 2
    local barY = math.floor(-H / 2 + barH / 2 + B.BOTTOM * k + 0.5)
    local itemY = barY
    local startX = -barW / 2 + pad + itemW / 2
    local step = itemW + gap
    local fLabel = S.fontOf(M.FONT.label, k)
    local fHint = S.fontOf(M.FONT.hint, k)
    local fBadge = S.fontOf(M.FONT.badge, k)
    local active = o.active

    -- 底条 = 中段矩形 + 两端整圆（胶囊）。dock 是**不透明**常驻件，圆与中段的重叠
    -- 在实心上不会露缝（半透明才叠出端帽深色斑，见 view_lobby 的 pill 注释）。
    local bodyW = math.max(2, barW - barH)
    out[#out + 1] = shape('dockBarB', 0, barY, bodyW, barH, COL.bar, nil,
      M.LAYER.bar, M.ROLE.bar, 'dockBar', true)
    out[#out + 1] = shape('dockBarL', -bodyW / 2, barY, barH, barH, COL.bar, 'circle',
      M.LAYER.bar, M.ROLE.bar, 'dockBar', true)
    out[#out + 1] = shape('dockBarR', bodyW / 2, barY, barH, barH, COL.bar, 'circle',
      M.LAYER.bar, M.ROLE.bar, 'dockBar', true)
    -- 顶部细边（桌面壳收口）
    out[#out + 1] = shape('dockEdge', 0, barY + barH / 2 - 1.5 * k, barW - 8 * k, 2 * k,
      COL.edge, nil, M.LAYER.bar, M.ROLE.bar, 'dockBar', true)

    local hits = {}
    for i = 1, #items do
      local it = items[i]
      local id = it.id or ('item' .. i)
      local x = startX + (i - 1) * step
      local on = (active == id)
      local bg = on and M.mix(COL.item, COL.accent, 0.55) or COL.item
      if o.press == DOCK_ID(id) then
        bg = M.mix(bg, COL.ink, 0.10)
      elseif o.hover == DOCK_ID(id) then
        bg = M.mix(bg, COL.accent, 0.28)
      end
      local lay = 'dock.' .. id
      out[#out + 1] = shape('dockItem' .. i .. 'B', x, itemY, itemW - 6 * k, itemH, bg,
        nil, M.LAYER.bar, M.ROLE.item, lay, true)
      out[#out + 1] = label('dockLabel' .. i, x, itemY, itemW - 20 * k,
        it.label or S.copy(M.COPY_KEY[id] or '') or '', fLabel, on and COL.bar or COL.ink,
        M.LAYER.text, M.ROLE.label, lay)
      if it.badge ~= nil and tostring(it.badge) ~= '' then
        local bx = x + itemW / 2 - 8 * k
        local by = itemY + itemH / 2 + 2 * k
        local d = math.floor(M.BADGE.D * k + 0.5)
        out[#out + 1] = shape('dockBadge' .. i, bx, by, d, d, COL.goldDeep, 'circle',
          M.LAYER.bar, M.ROLE.badge, lay)
        out[#out + 1] = label('dockBadgeT' .. i, bx, by, d + 8 * k, tostring(it.badge), fBadge,
          COL.bar, M.LAYER.text, M.ROLE.badge, lay)
      end
      if it.minimized then
        local d = math.floor(M.DOT.D * k + 0.5)
        out[#out + 1] = shape('dockRestore' .. i, x - itemW / 2 + 12 * k,
          itemY + itemH / 2 - 10 * k, d, d, COL.accent, 'circle',
          M.LAYER.bar, M.ROLE.dot, lay)
      end
      hits[#hits + 1] = { id = id, key = 'dockHit' .. i, x = x, y = itemY,
        w = itemW, h = itemH }
    end

    -- 底注挪到 dock 上方（§14.13.2）：hint 为空就不画
    local hint = o.hint
    if hint == nil then hint = S.copy(M.COPY_KEY.hint) end
    if hint and hint ~= '' then
      -- 底注画在 dock 条上方，底下可能压着标题页的棋盘格 / 方块（1920 高画布上棋盘几乎到边）。
      -- 加一枚**不透明**胶囊底，保证任何桌面背景下都可读（不靠"棋子刚好不在"）。
      local hy = barY + barH / 2 + M.BAR.HINT_GAP * k + fHint / 2
      local hw = math.min(barW - 16 * k, math.max(320 * k, 40 * k + #tostring(hint) * fHint * 0.62))
      out[#out + 1] = shape('dockHintBg', 0, hy, hw, fHint + 10 * k, COL.bar, 'circle',
        M.LAYER.bar, M.ROLE.bar, 'dockHint')
      out[#out + 1] = label('dockHintT', 0, hy, hw - 18 * k, hint, fHint, COL.dim,
        M.LAYER.text, M.ROLE.hint, 'dockHint')
    end

    -- 热区：tpl='hit'，最后出（同层按创建序 ⇒ 压在文字之上不影响点击；文字无 raycast）
    local CUR = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
    for i = 1, #hits do
      local h = hits[i]
      local on, cursor = {}, {}
      if o.onHover then
        on.CursorEnter = function() o.onHover(DOCK_ID(h.id), true) end
        on.CursorExit = function() o.onHover(DOCK_ID(h.id), false) end
      end
      if o.onPress then
        on.CursorDown = function() o.onPress(DOCK_ID(h.id), true) end
        on.CursorUp = function() o.onPress(DOCK_ID(h.id), false) end
      end
      if o.onActivate then
        on.CursorClick = function() o.onActivate(DOCK_ID(h.id)) end
      end
      for kk = 1, #CUR do if on[CUR[kk]] then cursor[#cursor + 1] = CUR[kk] end end
      out[#out + 1] = {
        key = h.key, name = h.key, role = M.ROLE.hit, layer = M.LAYER.hit, tpl = 'hit',
        pos = { h.x, h.y }, size = { h.w, h.h }, hitId = DOCK_ID(h.id), container = true,
        layout = 'dock.' .. h.id, cursor = cursor, on = on,
      }
    end
    return out
  end

  S.ID = M.ID
  return S
end

return M
