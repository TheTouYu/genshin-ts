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
      status = string.format(short and T.cdFmtMobile or T.cdFmtPC, o.cdLeft or 0)
      statusCol = COL.dim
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
    local C_DISC0, C_DISC1 = C(255, 233, 244, 233), C(255, 193, 230, 203)
    local C_LIQ0, C_LIQ1 = C(255, 158, 219, 176), C(255, 96, 196, 122)
    local C_GLY0, C_GLY1 = C(255, 138, 176, 152), C(255, 30, 92, 62)
    local discCol, glyphCol, liqCol, lineCol
    if chg and st == 'ready' then
      if full then
        discCol, glyphCol = C(255, 103, 210, 59), C(255, 255, 250, 214)
        liqCol, lineCol = C(255, 96, 196, 74), C(255, 240, 255, 224)
      else
        discCol = mix(C_DISC0, C_DISC1, enRatio)
        glyphCol = mix(C_GLY0, C_GLY1, enRatio)
        liqCol = mix(C_LIQ0, C_LIQ1, enRatio)
        lineCol = C(255, 250, 255, 250)
      end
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
    local breathe = (chg and full and st == 'ready') and (1 + 0.10 * pulse) or 1
    for i = 1, 3 do
      local gd = d + (44 - 14 * (i - 1)) * k
      if i == 1 then gd = gd * breathe end
      out[#out + 1] = shape('skGlow' .. i, bx, by, gd, gd, mix(COL.greenL, COL.bg, 0.14 * i), 'circle', not glowOn)
    end
    -- 「拿到能量微粒」的那一下（图④）：**亮绿环 + 亮绿内盘 + 三颗小四角星**，只在 flash 窗口内出现。
    -- ⚠ 直径必须 < 2×(状态行到键心的距离 64k)，否则亮绿会吃掉上一行的「可释放 · 按 Z」文字（出图实测）。
    local flashOn = (chg and st == 'ready' and (flash > 0 or (full and enRatio > 0.001)))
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
    -- 顺序：壳（盘面+label+hit）→ 自绘水罐 → 水位 → 徽记 → 圆点环；label 只在非就绪态出现，不会被盖。
    local label, font = '', LY.f(34)
    if st == 'take' then label, font = one(o.takeLeft), LY.f(36)
    elseif st == 'cd' then label, font = one(o.cdLeft), LY.f(36) end
    push(K.button { key = 'skBtn', x = bx, y = by, w = d, h = d, label = label, font = font,
      fill = cols[uist], ink = COL.white, layer = M.LAYER.shape, hitLayer = M.LAYER.hit,
      pad = 4, hitPadW = 28 * k, hitPadH = 28 * k, on = o.on })
    -- ===== 水罐盘面（充能型就绪态；盖住按钮底）=====
    if chg and st == 'ready' then
      out[#out + 1] = shape('skDisc', bx, by, d, d, discCol, 'circle')
      -- 水位：14 条按圆弦裁宽的横条，从盘底往上灌（图⑦的物理直觉）。满格时全部盖满。
      local rows = 14
      local step = (d * 0.96) / rows
      local y0 = by - d * 0.48
      local level = y0 + (d * 0.96) * enRatio
      for i = 1, rows do
        local yy = y0 + (i - 0.5) * step
        local dy = yy - by
        local half = math.sqrt(math.max(0, rad * rad - dy * dy)) * 0.985
        local on = (yy <= level + 0.001) and (half > 0.6 * k)
        out[#out + 1] = shape('skWater' .. i, bx, yy, math.max(1, half * 2), step * 1.04,
          on and liqCol or discCol, 'rect', not on)
      end
      -- 水位亮线（满格时收到盘顶、并让位给亮环；空能量不画）
      local dyL = level - by
      local halfL = math.sqrt(math.max(0, rad * rad - dyL * dyL)) * 1.9
      local bob = (full and 0) or (math.sin(pulse * 2 * math.pi) * 1.2 * k)
      out[#out + 1] = shape('skWaterTop', bx, level + bob, math.max(2, halfL), 3 * k, lineCol, 'rect',
        enRatio <= 0.001)
    end
    -- 就绪：**原版徽记**（18×15 像素拟合 + 两处图元补件）。
    local hid = (st ~= 'ready')
    -- 盘内亮环（原版那圈细白边，图⑤明显）：满格转白，其余时候跟着能量发绿
    out[#out + 1] = shape('skEmbRing', bx, by, d * 0.94, d * 0.94,
      (chg and full) and COL.white or mix(COL.greenL, COL.white, 0.25 + 0.5 * enRatio), 'ring',
      hid or not chg)
    -- ===== 原版徽记（v6.53：圆拱 + 双窗 + 中矛 + 地枋）=====
    -- 迭代史（都留在这里，免得下次又走回头路）：
    --   v4 门拱线稿（圆环挖空）→ 读作"钥匙孔"；v5 三角描边双瓣拱 → 读作"帐篷"；
    --   v6 18×15 / 24×19 像素拟合 → 88px 上单格 2.7px，糊成一片；v6.52 三角+镂空 → 读作"山/帽"。
    -- 结论：**单靠尖三角表达不了拱**——素材的拱肩是圆肩收尖（ogee）。这里用「圆盘肩 + 顶尖 +
    -- 两道圆头窗 + 中矛」四件拼出哥特窗的骨架：远看是"一座发光的窗"，不是尖帽子。
    local embCol = glyphCol
    local cutCol = mix(liqCol, C(255, 0, 0, 0), 0.30)      -- 窗洞：液体压暗，读作凹进去
    local relCol = mix(glyphCol, liqCol, 0.40)             -- 浮雕（中矛/珠）：比窗面深一档
    -- ① 拱身：**直身 + 顶尖**（哥特窗的正确轮廓；只用三角会读成帽子，只用圆会读成钟）
    out[#out + 1] = shape('skEmbStem', bx, by - 0.115 * d, 0.500 * d, 0.420 * d, embCol, 'rect', hid)
    out[#out + 1] = shape('skEmbArch', bx, by + 0.255 * d, 0.500 * d, 0.320 * d, embCol, 'triangle', hid)
    -- ② 两扇圆头窗（上圆 + 下方，合成"拱窗"轮廓）
    for s = -1, 1, 2 do
      out[#out + 1] = shape('skEmbWinC' .. (s > 0 and 'R' or 'L'), bx + s * 0.105 * d, by + 0.055 * d,
        0.150 * d, 0.150 * d, cutCol, 'circle', hid)
      out[#out + 1] = shape('skEmbWinS' .. (s > 0 and 'R' or 'L'), bx + s * 0.105 * d, by - 0.115 * d,
        0.130 * d, 0.200 * d, cutCol, 'rect', hid)
    end
    -- ③ 中矛（窗棂）+ 拱心珠
    out[#out + 1] = shape('skEmbSpear', bx, by - 0.055 * d, 0.055 * d, 0.470 * d, relCol, 'rect', hid)
    out[#out + 1] = shape('skEmbPearl', bx, by + 0.145 * d, 0.080 * d, 0.080 * d, relCol, 'circle', hid)
    -- ④ 地枋 + 两侧四角花
    out[#out + 1] = shape('skEmbBase', bx, by - 0.318 * d, 0.620 * d, 0.048 * d, embCol, 'rect', hid)
    out[#out + 1] = shape('skEmbRosL', bx - 0.320 * d, by - 0.300 * d, 0.110 * d, 0.110 * d,
      embCol, 'fourstar', hid)
    out[#out + 1] = shape('skEmbRosR', bx + 0.320 * d, by - 0.300 * d, 0.110 * d, 0.110 * d,
      embCol, 'fourstar', hid)
    for i = 1, 3 do
      local sp = (chg and full and st == 'ready')
      local a = pulse * 2 * math.pi + (i - 1) * (2 * math.pi / 3)
      local rr = d * 0.45
      out[#out + 1] = shape('skSpark' .. i, bx + rr * math.cos(a), by + rr * math.sin(a),
        d * 0.11, d * 0.11, COL.white, 'fourstar', not sp)
    end
    -- 外圈进度：**20 颗圆点**（图⑥ 的圆环），从 12 点顺时针。
    --   充能就绪 = 已攒能量 / 代打 = 剩余时间 / 冷却 = **剩余冷却**（环随冷却消退）。
    local lit
    if st == 'take' then lit = math.floor(M.DOTS * frac(o.takeLeft, o.takeTotal) + 0.5)
    elseif st == 'cd' then lit = math.floor(M.DOTS * frac(o.cdLeft, o.cdTotal) + 0.5)
    elseif chg then lit = math.floor(M.DOTS * enRatio + 0.5)
    else lit = M.DOTS end
    local r = rad + 9 * k
    -- 什么时候不画圆点环：① 非充能角色的就绪态（原版图标里没有刻度环，旧 skRing 同理会让键显脏）；
    -- ② 充能角色满格（让位给亮环 + 四角星绕圈 + 白闪光，图⑤ 的"满"不该被刻度切碎）。
    local dotHid = (st == 'ready' and not chg) or (chg and full and st == 'ready')
    -- v6.51 配色：盘面变浅之后，未点亮的点要用中绿才看得见（旧浅灰在浅盘上几乎消失）。
    local C_DOT_OFF = (chg and not full) and C(255, 122, 178, 140) or C(255, 150, 172, 152)
    for i = 1, M.DOTS do
      local ang = math.pi / 2 - (i - 1) * (2 * math.pi / M.DOTS)
      local on = i <= lit
      local col
      if st == 'take' then col = on and C(255, 236, 186, 232) or C(255, 152, 170, 150)
      elseif st == 'cd' then col = on and C(255, 126, 226, 176) or C(255, 28, 62, 46)
      elseif chg then col = on and C(255, 74, 178, 104) or C_DOT_OFF
      else col = on and COL.white or C(255, 186, 202, 178) end
      out[#out + 1] = shape('skDot' .. i, bx + r * math.cos(ang), by + r * math.sin(ang),
        5 * k, 5 * k, col, 'circle', dotHid)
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
