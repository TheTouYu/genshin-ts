--[[==========================================================================
 lua/tetris/shell.lua —— 「真桌面」窗口管理层（桌面 API）
 ----------------------------------------------------------------------------
 设计真源：docs/multiplayer-rules-v1.md §14.13.6（2026-12-11 用户裁决）。
 一句话：满屏层 = 一个窗口；窗框/顶部条/最小化键/两档透明度/置顶/底部 dock 全在这里，
 view_* 只负责产出「内容节点」。新屏接入 = register + open，不再复制窗口代码。

 契约（注入式，不 require、不碰 game.*）：
   local Shell = loadModule('shell')
   local Sh = Shell.new{
     platform = PT, render = RENDER, layers = VIEW_LAYERS, config = CFG,
     dock = DOCKV_INSTANCE,            -- view_dock 实例（可选；给画 dock）
     canvas = function() return W, H, device end,
     dockVisible = function() return bool end,
     dockActive = function() return 'home'|'roster'|'help' end,
     dockAction = function(id) ... end, -- 非窗口项的点击（home/roster/help）
   }
   Sh.register('lobby', {
     title = '大厅',
     size = { w = 960, h = 560 },      -- 窗口设计尺寸（内容坐标系仍以窗口中心为原点）
     build = function(ctx) return nodes end,  -- 纯描述；ctx 提供 hover/press/onHover/onPress/onActivate
     sig = function() return string end,      -- 内容签名（变了才重放）
     badge = function() return n end,         -- dock 角标（0/nil = 不显示）
     alpha = { hot = 0.9, idle = 0.7 },
     hitIds = { window = 'win', minimize = 'win.min' },
     restoreWhen = function() return bool end, -- 关键阶段自动还原（COUNT 起）
     onOpen = fn, onClose = fn,
   })
   Sh.open('lobby') / Sh.close / Sh.minimize / Sh.restore / Sh.toggle
   Sh.isOpen(id) / Sh.isMinimized(id) / Sh.active()
   Sh.tick(dt)  -- hover 聚合 / 关键阶段自动还原 / 窗口 + dock 一起 apply

 窗口节点统一前缀 win.<id>.（内容 key 与 chrome key 都是）；dock key 保持 dock*。
 层序：窗口 body(panel) → 内容(card/touch) → chrome(toast) → 热区(modal)；dock 最上。
 置顶：apply 之后对窗口全部 key + dock 全部 key 调 SetAsLastSibling（引擎同层按创建序，
 标题页重建会把控件重新建在窗口之后，必须显式提回最上）。平台不实现时 pcall 静默跳过。

 透明度：指针在窗口矩形内 = alpha.hot，出界 = alpha.idle；chrome 恒 0.95（边界仍可辨）。
 只改颜色（A 通道），不增删控件 ⇒ render 走字段级 diff。
 窗口 hover = 整窗热区 Enter/Exit ∪ 任一内容热区 Enter/Exit（探针：重叠 hit 上层独占，
 整窗热区必须建在内容热区之下，只负责空白区的进入/离开）。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-shell'

M.LAYER = { body = 'panel', content = 'card', chrome = 'toast', hit = 'modal', dock = 'toast' }
M.ROLE = { body = 'winBody', chrome = 'winChrome', min = 'winMin', hit = 'winHit',
  dock = 'dock', dockHit = 'hit' }
-- 两档透明度（统一可调）：指针在窗内 = hot，出界 = idle（2026-12-11 用户：出界统一 0.8）。
M.ALPHA = { hot = 0.9, idle = 0.7, chrome = 0.95 }
M.CHROME = {
  rim = 3, topBarW = 840, topBarH = 2, topGap = 14,
  minW = 42, minH = 26, minInsetX = 28, minInsetY = 30, minFont = 18,
  cornerR = 26,
}

-- ===== 颜色工具（与 view_lobby/view_dock 同口径；不 require）=====
local function parts(c)
  local v = tonumber(c) or 0
  if v < 0 then v = v + 4294967296 end
  return (v // 16777216) % 256, (v // 65536) % 256, (v // 256) % 256, v % 256
end
M.parts = parts
M.mix = function(a, b, t)
  local aa, ar, ag, ab = parts(a)
  local _, br, bg, bb = parts(b)
  local function ch(x, y) return math.floor(x + (y - x) * (t or 0.5) + 0.5) end
  return aa * 16777216 + ch(ar, br) * 65536 + ch(ag, bg) * 256 + ch(ab, bb)
end
M.withAlpha = function(c, f)
  if c == nil then return nil end
  local a, r, g, b = parts(c)
  local na = math.floor(a * (tonumber(f) or 1) + 0.5)
  if na < 0 then na = 0 elseif na > 255 then na = 255 end
  return na * 16777216 + r * 65536 + g * 256 + b
end
local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
M.C = C

M.resolve = function(root, path)
  local cur = root
  for key in string.gmatch(tostring(path or ''), '[^.]+') do
    if type(cur) ~= 'table' then return nil end
    cur = cur[key]
  end
  return cur
end

M.new = function(spec)
  spec = spec or {}
  local P = spec.platform
  local R = spec.render
  local L = spec.layers
  local CFG = spec.config or {}
  if not R then error('shell: 需要 spec.render') end
  if L and L.order then
    for _, name in pairs(M.LAYER) do L.order(name) end
  end

  local S = {}
  S.windows, S.order = {}, {}
  S.isOpenMap, S.minMap, S.sigMap = {}, {}, {}
  S.hoverMap, S.pressMap, S.winHoverMap = {}, {}, {}
  S.dockHover, S.dockPress = nil, nil
  S.activeId = nil
  S.lastSig = nil
  S.zLog = 0

  local function cfgGet(path)
    local v = M.resolve(CFG, path)
    if v == nil then
      v = M.resolve({ dock = { home = '主页', lobby = '大厅', roster = '角色', help = '说明' } }, path)
    end
    return v
  end

  local function canvasInfo()
    local W, H, dev = 1600, 900, 'pc'
    if spec.canvas then
      local ok, w, h, d = pcall(spec.canvas)
      if ok then
        W, H = tonumber(w) or W, tonumber(h) or H
        if d == 'mobile' then dev = 'mobile' end
      end
    end
    local k = math.min(W / 1280, H / 720)
    if k < 1 then k = 1 elseif k > 2 then k = 2 end
    return W, H, dev, k
  end

  local function shape(key, x, y, w, h, color, shp, layer, role, layout, container)
    local n = { key = key, name = key, layer = layer or M.LAYER.body, tpl = 'cell',
      pos = { x, y }, size = { w, h }, color = color, role = role, layout = layout }
    if shp then n.image = { s = shp } end
    if container then n.container = true end
    return n
  end
  local function label(key, x, y, w, str, font, color, layer, role, layout)
    local th = math.ceil(font * 1.45 + 6)
    return { key = key, name = key, layer = layer or M.LAYER.chrome, tpl = 'stext',
      pos = { x, y }, size = { w, th }, text = str, font = font,
      fcolor = color, bg = 0, align = 'Middle', valign = 'Middle', role = role, layout = layout }
  end

  local function dockVisible()
    if spec.dockVisible then
      local ok, v = pcall(spec.dockVisible)
      return ok and v and true or false
    end
    return false
  end

  -- ===== 注册 =====
  function S.register(id, def)
    if not id or type(def) ~= 'table' then error('shell.register: 需要 id + def') end
    if not S.windows[id] then S.order[#S.order + 1] = id end
    S.windows[id] = def
    def.alpha = def.alpha or M.ALPHA
    def.hitIds = def.hitIds or { window = 'win.' .. tostring(id),
      minimize = 'win.' .. tostring(id) .. '.min' }
    S.sigMap[id] = nil
    return S
  end

  function S.isOpen(id) return S.isOpenMap[id] == true end
  function S.isMinimized(id) return S.minMap[id] == true end
  function S.active() return S.activeId end
  function S.alphaOf(id)
    local def = S.windows[id]
    if def and def.dim == false then return 1 end
    local a = (def and def.alpha) or M.ALPHA
    local inside = S.winHoverMap[id] == true
    if not inside then
      for _, v in pairs(S.hoverMap) do if v then inside = true break end end
    end
    return inside and (a.hot or M.ALPHA.hot) or (a.idle or M.ALPHA.idle)
  end

  function S.open(id)
    local def = S.windows[id]
    if not def then return false end
    local was = S.isOpenMap[id]
    S.isOpenMap[id], S.minMap[id] = true, false
    S.activeId = id
    S.sigMap[id] = nil
    S.hoverMap, S.pressMap, S.winHoverMap = {}, {}, {}
    if not was and def.onOpen then pcall(def.onOpen) end
    if was and def.onRestore then pcall(def.onRestore) end
    return true
  end
  function S.close(id)
    local def = S.windows[id]
    if not def or not S.isOpenMap[id] then return false end
    S.isOpenMap[id], S.minMap[id] = false, false
    S.sigMap[id] = nil
    if S.activeId == id then S.activeId = nil end
    S.hoverMap, S.pressMap, S.winHoverMap = {}, {}, {}
    if def.onClose then pcall(def.onClose) end
    return true
  end
  function S.minimize(id)
    local def = S.windows[id]
    if not def or not S.isOpenMap[id] then return false end
    S.minMap[id] = true
    S.sigMap[id] = nil
    S.hoverMap, S.pressMap, S.winHoverMap = {}, {}, {}
    if def.onMinimize then pcall(def.onMinimize) end
    return true
  end
  function S.restore(id)
    local def = S.windows[id]
    if not def then return false end
    if not S.isOpenMap[id] then return S.open(id) end
    S.minMap[id] = false
    S.activeId = id
    S.sigMap[id] = nil
    if def.onRestore then pcall(def.onRestore) end
    return true
  end
  function S.toggle(id)
    if not S.isOpenMap[id] then return S.open(id) end
    if S.minMap[id] then return S.restore(id) end
    return S.minimize(id)
  end

  -- ===== hover / press 聚合（窗口级）=====
  function S.setHover(id, hitId, on)
    local def = S.windows[id]
    local winId = def and def.hitIds.window or nil
    if hitId == winId then
      S.winHoverMap[id] = on and true or false
    elseif hitId ~= nil then
      S.hoverMap[hitId] = on and true or false
    end
    S.sigMap[id] = nil
  end
  function S.setPress(id, hitId, on)
    S.pressMap[hitId] = on and true or false
    S.sigMap[id] = nil
  end
  function S.hoverId()
    for k, v in pairs(S.hoverMap) do if v then return k end end
    return nil
  end
  function S.pressId()
    for k, v in pairs(S.pressMap) do if v then return k end end
    return nil
  end
  function S.setDockHover(id, on)
    if on then S.dockHover = id elseif S.dockHover == id then S.dockHover = nil end
    S.lastSig = nil
  end
  function S.setDockPress(id, on)
    if on then S.dockPress = id elseif S.dockPress == id then S.dockPress = nil end
    S.lastSig = nil
  end

  -- ===== 窗口节点 =====
  local function buildWindow(id, def, W, H, k, alpha)
    local out = {}
    local sz = def.size or { w = 960, h = 560 }
    local w, h = sz.w * k, sz.h * k
    local card = CFG.THEME and CFG.THEME.card or C(255, 255, 255, 255)
    local dim = CFG.THEME and CFG.THEME.textDim or C(255, 86, 95, 108)
    local bezel = M.mix(card, dim, 0.28)
    local ink = CFG.THEME and CFG.THEME.textMain or C(255, 62, 74, 99)
    -- 四个角裁为外侧四分之一圆，与中条/侧条零面积重叠，保留透明桌面。
    -- chrome=false 的「覆盖层窗口」（准备闸等按 v2.0 明确不要大卡片的层）不画 body/frame，
    -- 只由 shell 管 open/minimize/restore/dock。
    local chromeOn = def.chrome ~= false
    local dimOn = def.dim ~= false
    local bodyColor = M.withAlpha(M.mix(card, dim, 0.04), alpha)
    local rr = M.CHROME.cornerR * k
    local bodyW = w - 2 * rr
    local barH = h - 2 * rr
    if chromeOn then
      out[#out + 1] = shape('win.' .. id .. '.body', 0, 0, bodyW, h, bodyColor, nil,
        M.LAYER.body, M.ROLE.body, 'win.body', true)
    end
    if chromeOn and barH > 0 then
      out[#out + 1] = shape('win.' .. id .. '.bodyL', -bodyW / 2 - rr / 2, 0, rr, barH,
        bodyColor, nil, M.LAYER.body, M.ROLE.body, 'win.body', true)
      out[#out + 1] = shape('win.' .. id .. '.bodyR', bodyW / 2 + rr / 2, 0, rr, barH,
        bodyColor, nil, M.LAYER.body, M.ROLE.body, 'win.body', true)
    end
    if chromeOn and rr > 0 then
      local cy = h / 2 - rr
      out[#out + 1] = shape('win.' .. id .. '.cTL', -(w / 2 - rr), cy, 2 * rr, 2 * rr,
        bodyColor, 'circle', M.LAYER.body, M.ROLE.body, 'win.body', true)
      out[#out].fill = { mode = 'r360', type = 'Left', amount = 0.25 }
      out[#out + 1] = shape('win.' .. id .. '.cTR', (w / 2 - rr), cy, 2 * rr, 2 * rr,
        bodyColor, 'circle', M.LAYER.body, M.ROLE.body, 'win.body', true)
      out[#out].fill = { mode = 'r360', type = 'Top', amount = 0.25 }
      out[#out + 1] = shape('win.' .. id .. '.cBL', -(w / 2 - rr), -cy, 2 * rr, 2 * rr,
        bodyColor, 'circle', M.LAYER.body, M.ROLE.body, 'win.body', true)
      out[#out].fill = { mode = 'r360', type = 'Bottom', amount = 0.25 }
      out[#out + 1] = shape('win.' .. id .. '.cBR', (w / 2 - rr), -cy, 2 * rr, 2 * rr,
        bodyColor, 'circle', M.LAYER.body, M.ROLE.body, 'win.body', true)
      out[#out].fill = { mode = 'r360', type = 'Right', amount = 0.25 }
    end
    -- 内容（build 的节点；统一前缀 + 透明度；只改颜色，不重建）
    local nodes = {}
    if def.build then
      local ok, res = pcall(def.build, {
        canvas = { W, H }, k = k, hover = S.hoverId(), press = S.pressId(),
        onHover = function(hitId, on) S.setHover(id, hitId, on) end,
        onPress = function(hitId, on) S.setPress(id, hitId, on) end,
        onActivate = function(hitId) if def.onActivate then pcall(def.onActivate, hitId) end end,
      })
      if ok and type(res) == 'table' then nodes = res
      else print('shell build fail ' .. tostring(id) .. ' :: ' .. tostring(res)) end
    end
    for i = 1, #nodes do
      local n = nodes[i]
      n.key = 'win.' .. id .. '.' .. tostring(n.key or n.name or ('n' .. i))
      n.name = n.key
      if dimOn and not n.noDim then
        if n.color ~= nil then n.color = M.withAlpha(n.color, alpha) end
        if n.fcolor ~= nil then n.fcolor = M.withAlpha(n.fcolor, alpha) end
      end
      out[#out + 1] = n
    end
    -- chrome（恒实心 0.95）
    local ca = M.ALPHA.chrome
    local rim = M.CHROME.rim * k
    local halfW, halfH = w / 2, h / 2
    local function chrome(key, x, y, cw, ch, color, shp, role)
      local n = shape('win.' .. id .. '.' .. key, x, y, cw, ch, M.withAlpha(color, ca), shp,
        M.LAYER.chrome, role or M.ROLE.chrome, 'win.' .. key)
      n.chrome = true
      out[#out + 1] = n
    end
    local minX = halfW - M.CHROME.minInsetX * k
    local minY = halfH - M.CHROME.minInsetY * k
    local minW, minH = M.CHROME.minW * k, M.CHROME.minH * k
    if chromeOn then
      chrome('rimT', 0, halfH + rim / 2, w - 2 * rr, rim, bezel)
      chrome('rimB', 0, -halfH - rim / 2, w - 2 * rr, rim, bezel)
      chrome('rimL', -halfW - rim / 2, 0, rim, h - 2 * rr, bezel)
      chrome('rimR', halfW + rim / 2, 0, rim, h - 2 * rr, bezel)
      for _, corner in ipairs({
        { 'TL', -1, 1, 'Left' }, { 'TR', 1, 1, 'Top' },
        { 'BL', -1, -1, 'Bottom' }, { 'BR', 1, -1, 'Right' },
      }) do
        chrome('rim' .. corner[1], corner[2] * (halfW - rr), corner[3] * (halfH - rr),
          2 * (rr + rim), 2 * (rr + rim), bezel, 'ring')
        out[#out].fill = { mode = 'r360', type = corner[4], amount = 0.25 }
      end
      chrome('topBar', 0, halfH - M.CHROME.topGap * k, M.CHROME.topBarW * k,
        M.CHROME.topBarH * k, M.mix(card, dim, 0.12))
      chrome('minB', minX, minY, minW, minH, bezel)
      local minT = label('win.' .. id .. '.minT', minX, minY, minW, '—',
        math.max(12, math.floor(M.CHROME.minFont * k + 0.5)), M.withAlpha(ink, ca),
        M.LAYER.chrome, M.ROLE.min, 'win.min')
      minT.chrome = true
      out[#out + 1] = minT
    end
    -- 热区：整窗热区先（位于内容热区之下，只负责空白区）；最小化键最后
    local function hitNode(key, hitId, x, y, hw, hh)
      return { key = 'win.' .. id .. '.' .. key, name = 'win.' .. id .. '.' .. key,
        role = M.ROLE.hit, layer = M.LAYER.hit, tpl = 'hit', pos = { x, y }, size = { hw, hh },
        hitId = hitId, container = true, layout = 'win.' .. key,
        cursor = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' },
        on = {
          CursorEnter = function() S.setHover(id, hitId, true) end,
          CursorExit = function() S.setHover(id, hitId, false) end,
          CursorDown = function() S.setPress(id, hitId, true) end,
          CursorUp = function() S.setPress(id, hitId, false) end,
          CursorClick = function()
            if hitId == def.hitIds.minimize then S.minimize(id) end
          end,
        } }
    end
    if def.hit ~= false then
      table.insert(out, 3, hitNode('hit', def.hitIds.window, 0, 0, w, h))
    end
    if chromeOn then
      out[#out + 1] = hitNode('minHit', def.hitIds.minimize, minX, minY, minW, minH)
    end
    return out
  end

  -- ===== dock =====
  local function buildDock()
    local view = spec.dock
    if not (view and view.screen) or not dockVisible() then return {} end
    local W, H, dev = canvasInfo()
    local items = { { id = 'home', label = cfgGet('dock.home') } }
    for _, id in ipairs(S.order) do
      local d = S.windows[id]
      -- §14.13.5：dock 显示**当前打开的窗口**；alwaysDock 的常驻入口（大厅）例外。
      if d and d.dock ~= false and (d.alwaysDock == true or S.isOpen(id)) then
        local badge = nil
        if d.badge then
          local ok, v = pcall(d.badge)
          if ok and v ~= nil and tostring(v) ~= '' and tostring(v) ~= '0' then
            badge = tostring(v)
          end
        end
        items[#items + 1] = { id = id, label = d.title or cfgGet('dock.' .. tostring(id)) or id,
          badge = badge, minimized = S.isMinimized(id) }
      end
    end
    items[#items + 1] = { id = 'roster', label = cfgGet('dock.roster') }
    items[#items + 1] = { id = 'help', label = cfgGet('dock.help') }
    local active = S.activeId
    if not active and spec.dockActive then
      local ok, v = pcall(spec.dockActive)
      if ok then active = v end
    end
    local nodes = view.screen({
      canvas = { W, H }, device = dev, items = items, active = active,
      hover = S.dockHover, press = S.dockPress,
      onHover = function(id, on) S.setDockHover(id, on) end,
      onPress = function(id, on) S.setDockPress(id, on) end,
      onActivate = function(id)
        local raw = tostring(id):match('^dock%.(.+)$') or id
        if S.windows[raw] then
          S.toggle(raw)
        elseif spec.dockAction then
          pcall(spec.dockAction, id)   -- main 的 dockAct 认 dock.home / dock.roster / dock.help
        end
      end,
    })
    return nodes or {}
  end

  -- ===== 置顶 =====
  local function promote(keys)
    if not (P and P.call and R.get) then return end
    for i = 1, #keys do
      local ctl = R.get(keys[i])
      if ctl then pcall(P.call, ctl, 'SetAsLastSibling') end
    end
    S.zLog = S.zLog + 1
  end

  -- ===== 每帧 =====
  function S.tick(dt)
    -- 引擎只按创建顺序叠放。背景重建时，普通 apply 不会重建同名底栏。
    local epoch = spec.epoch and spec.epoch()
    if epoch ~= S.epoch then
      S.epoch, S.lastSig = epoch, nil
      R.clear()
    end
    local id = S.activeId
    if id then
      local def = S.windows[id]
      if def and S.isMinimized(id) and def.restoreWhen then
        local ok, v = pcall(def.restoreWhen)
        if ok and v then S.restore(id) end
      end
    end
    local W, H, dev = canvasInfo()
    local _, _, _, k = canvasInfo()
    local nodes = {}
    local sigParts = { tostring(W), tostring(H), tostring(dev), tostring(id),
      tostring(id and S.isMinimized(id) or false), tostring(dockVisible()) }
    local winKeys, dockKeys = {}, {}
    if id and not S.isMinimized(id) then
      local def = S.windows[id]
      local alpha = S.alphaOf(id)
      if def.dim ~= false then sigParts[#sigParts + 1] = string.format('%.2f', alpha) end
      if def.sig then
        local ok, v = pcall(def.sig)
        sigParts[#sigParts + 1] = ok and tostring(v) or 'sigErr'
      end
      nodes = buildWindow(id, def, W, H, k, alpha)
      for i = 1, #nodes do winKeys[#winKeys + 1] = nodes[i].key end
    end
    local dockNodes = buildDock()
    for i = 1, #dockNodes do
      nodes[#nodes + 1] = dockNodes[i]
      dockKeys[#dockKeys + 1] = dockNodes[i].key
    end
    sigParts[#sigParts + 1] = tostring(S.dockHover) .. '|' .. tostring(S.dockPress)
    local sig = table.concat(sigParts, '|')
    if sig ~= S.lastSig then
      S.lastSig = sig
      local ok, err = pcall(R.apply, nodes)
      if not ok then print('shell apply fail :: ' .. tostring(err)) end
      if spec.onApply then pcall(spec.onApply, nodes) end
      promote(winKeys)
      promote(dockKeys)
    end
  end

  S.orderOf = function() return S.order end
  S.get = function(key) return R.get and R.get(key) or nil end
  S.applyNow = function() S.lastSig = nil S.tick(0) end
  return S
end

return M
