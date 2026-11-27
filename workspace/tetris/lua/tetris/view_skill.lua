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
M.TICKS = 12                                                -- 外圈刻度环的格数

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

-- 三态键面色：normal / hover（升温）/ press（压深），按技能状态分三套
M.BTN = {
  ready = { normal = C(255, 150, 226, 104), hover = C(255, 172, 240, 122), press = C(255, 118, 190, 80) },
  take = { normal = C(255, 78, 154, 60), hover = C(255, 98, 176, 76), press = C(255, 58, 122, 44) },
  cd = { normal = C(255, 34, 46, 60), hover = C(255, 78, 98, 120), press = C(255, 44, 56, 72) },
}

-- 几何（设计单位）。PC 用画布坐标（右下角锚定）；手机用 1280×720 设计空间再整体乘缩放 S。
M.GEO = {
  pc = { d = 104, rowY = -150, btnY = -272, badgeDy = 76, cxInset = 188, badge = true },
  mobile = { d = 100, rowY = -112, btnY = -250, badgeDy = 74, badge = false },
}
M.PARK = { 0, -4000 }        -- 运行时实例的 SetVisible 在真机不可靠 ⇒ 「藏」唯一可靠的做法是挪出画布

-- 布局：返回 { cx, rowY, btnY, d, badgeDy, badge, k, f = 字号换算 }
--   device='pc'：cx = W/2 - 188，rowY/btnY 以画布下沿锚定（900 高时正好是 -150 / -272）
--   device='mobile'：设计坐标 × scale（cfg.viewScale(W,H,true)，同 ui.lua 的设计空间缩放）
M.layout = function(device, W, H, scale)
  W, H = W or 1600, H or 900
  local dev = (device == 'mobile') and 'mobile' or 'pc'
  local G = M.GEO[dev]
  local k = 1
  local cx, rowY, btnY
  if dev == 'mobile' then
    k = scale or 1
    cx, rowY, btnY = 520 * k, G.rowY * k, G.btnY * k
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
  return { cx = cx, rowY = rowY, btnY = btnY, d = G.d * k, badgeDy = G.badgeDy * k,
    badge = G.badge, k = k, f = f, device = dev }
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
    local LY = M.layout(o.device, W, H, o.scale)
    local st = (o.state == 'take' or o.state == 'cd') and o.state or 'ready'
    local k = LY.k
    local out = {}
    local function push(list) for i = 1, #list do out[#out + 1] = list[i] end end
    local function shape(key, x, y, w, h, color, s, hide)
      return { key = key, name = key, layer = M.LAYER.shape, tpl = 'cell',
        pos = hide and M.PARK or { x, y }, size = { w, h }, color = color, image = { s = s or 'rect' } }
    end
    local function text(key, x, y, w, str, font, color, align)
      return K.text { key = key, x = x, y = y, w = w, text = tostring(str or ''), font = font,
        color = color, layer = M.LAYER.text, align = align or 'Middle' }
    end
    local cx = LY.cx

    -- ===== ① 展示行（头像 + 名字 + 等级 + 状态条 + 状态行）=====
    local ax, ay, ry = cx - 66 * k, LY.rowY + 10 * k, LY.rowY
    out[#out + 1] = shape('skAvaDisc', ax, ay, 44 * k, 44 * k, COL.green, 'circle')
    local leaf = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }
    for i = 1, 4 do
      out[#out + 1] = shape('skAvaLeaf' .. i, ax + leaf[i][1] * 10 * k, ay + leaf[i][2] * 10 * k,
        9 * k, 9 * k, COL.cream)
    end
    -- 名字框 80 宽：三个字 × 19 号 = 57，引擎两侧还要留白（60 宽时第三个字「妲」被裁掉——出图实测）
    out[#out + 1] = text('skName', cx - 4 * k, ry + 20 * k, 80 * k,
      o.name or role.name or '纳西妲', LY.f(19), COL.text)
    -- 等级小胶囊：高 22（引擎文字合同：12 号字需 1.2×12 + 0.25×12 + 4 = 21.4）
    push(K.keycap { key = 'skLv', x = cx + 60 * k, y = ry + 20 * k, w = 40 * k, h = 22 * k,
      label = 'Lv' .. tostring(o.lv or 1), font = LY.f(12), color = COL.chip, ink = COL.ink,
      layer = M.LAYER.text })
    -- 状态条：就绪满格；代打 = 剩余；冷却 = 已回复
    local ratio, barCol = 1, COL.green
    if st == 'take' then ratio = frac(o.takeLeft, o.takeTotal)
    elseif st == 'cd' then ratio, barCol = 1 - frac(o.cdLeft, o.cdTotal), C(255, 168, 216, 150) end
    local barW, barH = 116 * k, 8 * k
    out[#out + 1] = shape('skBarTrack', cx + 22 * k, ry - 2 * k, barW, barH, COL.track)
    out[#out + 1] = shape('skBarFill', cx - 36 * k + barW * ratio / 2, ry - 2 * k,
      math.max(1, barW * ratio), barH, barCol, nil, ratio <= 0.02)
    -- 状态行
    local T = M.TEXT
    local mobile = (LY.device == 'mobile')
    local status, statusCol
    if st == 'take' then
      status = string.format(mobile and T.takeFmtMobile or T.takeFmtPC, o.tierName or T.tierDefault, o.takeLeft or 0)
      statusCol = COL.ink
    elseif st == 'cd' then
      status = string.format(mobile and T.cdFmtMobile or T.cdFmtPC, o.cdLeft or 0)
      statusCol = COL.dim
    else
      status = mobile and T.readyMobile or T.readyPC
      statusCol = COL.ink
    end
    out[#out + 1] = text('skStatus', cx + 22 * k, ry - 24 * k, (mobile and 136 or 210) * k,
      status, LY.f(mobile and 13 or 14), statusCol)

    -- ===== ② 圆形技能键（官方 E/Q 样式）=====
    local ui = o.ui or {}
    local uist = ui.down and 'press' or (ui.hover and 'hover' or 'normal')
    local lift = (uist == 'hover') and 4 * k or ((uist == 'press') and (-2 * k) or 0)
    local bx, by, d = cx, LY.btnY + lift, LY.d
    -- 发光：三圈不透明预混色（仅就绪）
    for i = 1, 3 do
      local gd = d + (44 - 14 * (i - 1)) * k
      out[#out + 1] = shape('skGlow' .. i, bx, by, gd, gd, mix(COL.greenL, COL.bg, 0.14 * i), 'circle', st ~= 'ready')
    end
    -- 外圈：就绪白边 / 代打亮绿 / 冷却浅灰
    local ringD, ringCol
    if st == 'ready' then ringD, ringCol = d + 8 * k, COL.white
    elseif st == 'take' then ringD, ringCol = d + 14 * k, C(255, 196, 255, 150)
    else ringD, ringCol = d + 6 * k, C(255, 214, 222, 224) end
    out[#out + 1] = shape('skRing', bx, by, ringD, ringD, ringCol, 'ring')
    -- 键本体走工厂：胶囊（宽=高 ⇒ 正圆）+ 文字 + 热区（Enter/Exit/Down/Up/Click）
    local cols = M.BTN[st]
    local label, font = '', LY.f(34)
    if st == 'take' then label, font = one(o.takeLeft), LY.f(36)
    elseif st == 'cd' then label, font = one(o.cdLeft), LY.f(36) end
    push(K.button { key = 'skBtn', x = bx, y = by, w = d, h = d, label = label, font = font,
      fill = cols[uist], ink = COL.white, layer = M.LAYER.shape, hitLayer = M.LAYER.hit,
      pad = 4, hitPadW = 28 * k, hitPadH = 28 * k, on = o.on })
    -- 就绪：四角星图标
    out[#out + 1] = shape('skStar', bx, by, d * 0.62, d * 0.62, COL.cream, 'fourstar', st ~= 'ready')
    -- 外圈 12 格刻度：代打亮「剩余」、冷却亮「已回复」，从 12 点顺时针
    local lit
    if st == 'take' then lit = math.floor(M.TICKS * frac(o.takeLeft, o.takeTotal) + 0.5)
    elseif st == 'cd' then lit = math.floor(M.TICKS * (1 - frac(o.cdLeft, o.cdTotal)) + 0.5)
    else lit = 0 end
    local r = d / 2 + 9 * k
    for i = 1, M.TICKS do
      local ang = math.pi / 2 - (i - 1) * (2 * math.pi / M.TICKS)
      local on = i <= lit
      local col
      if st == 'take' then col = on and C(255, 196, 255, 150) or C(255, 112, 150, 102)
      else col = on and C(255, 150, 226, 104) or C(255, 205, 214, 208) end
      out[#out + 1] = shape('skTick' .. i, bx + r * math.cos(ang), by + r * math.sin(ang),
        7 * k, 7 * k, col, nil, st == 'ready')
    end
    -- ===== ③ 键位徽标（PC 才有键盘）=====
    if LY.badge then
      push(K.keycap { key = 'skKey', x = bx, y = LY.btnY - LY.badgeDy, w = 30 * k, h = 28 * k,
        label = o.keyLabel or 'Z', font = LY.f(16), color = COL.badge, ink = COL.white,
        layer = M.LAYER.text })
    end
    S.lastLayout = LY
    return out
  end

  -- 热区尺寸（给 UI4.regAdd 用）：键直径 + 两侧外扩
  S.hitSize = function(LY) return LY.d + 28 * LY.k, LY.d + 28 * LY.k end

  return S
end

return M
