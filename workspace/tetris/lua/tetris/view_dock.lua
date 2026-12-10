--[[==========================================================================
 tetris/view_dock.lua —— 桌面壳底部 dock 的**纯描述**（opts → node 数组）
 ----------------------------------------------------------------------------
 只回答一个问题：「这一帧 dock 在哪、画四个什么按钮、大厅角标写几」。
 不创建控件、不读引擎时间、不 require 任何 tetris 模块（config / layers / kit 由 spec 注入）。
 契约：Lua 5.3；不 print；不调用引擎 API；chunk 顶层只有表与函数；return M。

 设计真源：docs/multiplayer-rules-v1.md §14.13.2（2026-12-11 用户裁决）
   · dock 常驻底部：主页 / 大厅 / 角色 / 说明；大厅带角标（房间人数 / 未读）。
   · 2026-12-11 用户裁决：底注文案不再需要（「这个碍事就干脆不要了」）⇒ 本模块不画任何 hint。
   · 四个按钮用**单件椭圆**做圆角（dock 不透明 ⇒ 无 alpha 接缝，也不额外吃实例节点）。
   · 最小化的大厅窗口「收进底部 dock」⇒ dock 的「大厅」项就是还原入口（opts.minimized
     时给该字段加一个小圆点，与角标分开：角标=人数，圆点=窗口已收起）。

 几何口径（设备像素，不是设计单位）：
   · 条宽随入口数量计算，右沿与中央棋盘保持 config.HOME_LAYOUT.dock.boardGap；y 贴底，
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
-- 2026-12-11 用户裁决：四个按钮做成**圆形**（椭圆不好看）。圆内放两字标签（15 号设计）。
M.ITEM = { D = 52 }
M.BAR = { PAD = 8, GAP = 14, BOTTOM = 8,
  H = M.ITEM.D + 2 * 8 }           -- 条高 = 圆径 + 上下留白（贴底，不压窗口下沿）
M.FONT = { label = 15, badge = 12 }
M.BADGE = { D = 20 }
M.DOT = { D = 8 }

M.ITEMS = { 'home', 'lobby', 'roster', 'help' }

-- 文案点路径（单一来源 = config.COPY.dock）
M.COPY_KEY = {
  home = 'dock.home', lobby = 'dock.lobby', roster = 'dock.roster', help = 'dock.help',
}
M.TEXT = {
  home = '主页', lobby = '大厅', roster = '角色', help = '说明',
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
    local itemD = math.floor(IT.D * k + 0.5)
    local itemH, itemW = itemD, itemD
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
    local layout = cfg.HOME_LAYOUT.dock
    local boardHalfWidth = (cfg.COLS * cfg.PITCH + 6) / 2
    local barX = -(boardHalfWidth + layout.boardGap) * k - barW / 2
    local startX = barX - barW / 2 + pad + itemW / 2
    local step = itemW + gap
    local fLabel = S.fontOf(M.FONT.label, k)
    local fBadge = S.fontOf(M.FONT.badge, k)
    local active = o.active

    -- 底条 = 中段矩形 + 两端整圆（胶囊）。dock 是**不透明**常驻件，圆与中段的重叠
    -- 在实心上不会露缝（半透明才叠出端帽深色斑，见 view_lobby 的 pill 注释）。
    local bodyW = math.max(2, barW - barH)
    out[#out + 1] = shape('dockBarB', barX, barY, bodyW, barH, COL.bar, nil,
      M.LAYER.bar, M.ROLE.bar, 'dockBar', true)
    out[#out + 1] = shape('dockBarL', barX - bodyW / 2, barY, barH, barH, COL.bar, 'circle',
      M.LAYER.bar, M.ROLE.bar, 'dockBar', true)
    out[#out + 1] = shape('dockBarR', barX + bodyW / 2, barY, barH, barH, COL.bar, 'circle',
      M.LAYER.bar, M.ROLE.bar, 'dockBar', true)
    -- 顶部细边（桌面壳收口）
    out[#out + 1] = shape('dockEdge', barX, barY + barH / 2 - 1.5 * k, barW - 8 * k, 2 * k,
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
      -- 圆形按钮（用户 2026-12-11）：单件 circle，直径 = 圆径；dock 不透明 ⇒ 无 alpha 接缝、不额外吃节点。
      out[#out + 1] = shape('dockItem' .. i .. 'B', x, itemY, itemD, itemD, bg,
        'circle', M.LAYER.bar, M.ROLE.item, lay, true)
      out[#out + 1] = label('dockLabel' .. i, x, itemY, itemD - 10 * k,
        it.label or S.copy(M.COPY_KEY[id] or '') or '', fLabel, on and COL.bar or COL.ink,
        M.LAYER.text, M.ROLE.label, lay)
      if it.badge ~= nil and tostring(it.badge) ~= '' then
        local bx = x + itemD / 2 - 6 * k
        local by = itemY + itemD / 2 - 2 * k
        local d = math.floor(M.BADGE.D * k + 0.5)
        out[#out + 1] = shape('dockBadge' .. i, bx, by, d, d, COL.goldDeep, 'circle',
          M.LAYER.bar, M.ROLE.badge, lay)
        out[#out + 1] = label('dockBadgeT' .. i, bx, by, d + 8 * k, tostring(it.badge), fBadge,
          COL.bar, M.LAYER.text, M.ROLE.badge, lay)
      end
      if it.minimized then
        local d = math.floor(M.DOT.D * k + 0.5)
        out[#out + 1] = shape('dockRestore' .. i, x - itemD / 2 + 10 * k,
          itemY + itemD / 2 - 10 * k, d, d, COL.accent, 'circle',
          M.LAYER.bar, M.ROLE.dot, lay)
      end
      hits[#hits + 1] = { id = id, key = 'dockHit' .. i, x = x, y = itemY,
        w = itemW, h = itemH }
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
