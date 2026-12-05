--[[==========================================================================
 tetris/view_charge_guide.lua —— 「第一次满充能」引导浮层的**纯描述**（v6.66 轻透版）
 ----------------------------------------------------------------------------
 用户 2026-12-05：小草神第一次满充能时暂停并弹引导；充能是 40 点（不是 60）；
 样式要「有点透明、整体轻盈灵动」，形状自定。

 设计语汇（为什么长这样）：
   · 一块**半透明磨砂叶露板**：白 85% + 薄荷/描金细边，背后的棋盘仍然看得见 → 轻、不压人。
   · 板外三圈**低透明度光环** + 四角浮叶/星屑：像草神的元素微粒在飘，而不是一块实心告示牌。
   · 形状不是标准圆角矩形：r=72 的宽卵石（1024×566），右上抽出一枝三叶草茎，左下再点两粒露。
   · 文案三行仍是「效果 / 充能 / 释放」，但字号收小、行距拉开，读起来不拥挤。

 三条结构约束（与 view_help 同一套）：
   C1 层序：遮罩/面板/文字/热区全部落在 'modal'（90）——压住技能区、用时胶囊；
      同层按创建顺序，热区最后加。
   C2 设备互斥：PC 写「按 Z」，手机写「点右下角技能键」——同一句只出现一次。
   C3 fit 缩放：s = min(W/1600, H/900)，几何/字号全乘 s（字号下限 12）。
      文案数字由 main 注入（满格阈值 / 冷却 / 接管时长），本文件不抄配置。

 透明度的真机风险（与 view_skill 头注同一事实）：真机 imageColor 的 A 通道不总是可靠。
 所以本设计**不靠透明表达信息**：即使 A 被忽略，面板仍是浅色实底、文字仍是深墨，
 只是「轻盈感」会打一点折扣；不会出现字看不清。

 契约：Lua 5.3；不 require、不 print、不调引擎；chunk 顶层只有表与函数。
 验证：lua5.3 tests-lua/view_charge_guide_test.lua
==========================================================================]]

local M = {}

M.VERSION = 'v6.66-charge-guide-air'
M.DESIGN = { W = 1600, H = 900 }
M.PANEL = { W = 900, H = 540, R = 72, INNER = 14 }
M.LAYER = { scrim = 'modal', panel = 'modal', text = 'modal', hit = 'modal' }
M.ROLE = {
  scrim = 'scrim', glow = 'glow', shell = 'shell', paper = 'paper', deco = 'deco',
  heading = 'heading', label = 'label', body = 'body', hint = 'hint',
  cta = 'cta', hit = 'hit',
}

local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
M.C = C

M.new = function(spec)
  spec = spec or {}
  local K = assert(spec.kit, 'view_charge_guide: 需要 spec.kit（view_kit）')
  local L = assert(spec.layers, 'view_charge_guide: 需要 spec.layers（view_layers）')
  local cfg = assert(spec.config, 'view_charge_guide: 需要 spec.config（config）')
  for _, name in pairs(M.LAYER) do L.order(name) end

  local THEME = cfg.THEME or {}
  local GOLD = THEME.gold or C(255, 232, 200, 138)
  local GOLDD = THEME.goldDeep or GOLD
  local INK = C(255, 40, 68, 52)
  local SUB = C(210, 58, 82, 70)

  -- 轻透配色（A 通道是设计的一部分；真机忽略 A 时仍保证对比度）
  local MINT = C(255, 127, 207, 106)
  local MINT_D = C(255, 42, 112, 66)
  local MINT_SOFT = C(150, 127, 207, 106)
  local MINT_FAINT = C(64, 127, 207, 106)
  local PAPER = C(238, 255, 253, 246)
  local PAPER_HI = C(96, 255, 255, 255)
  local SHELL = C(235, 238, 250, 244)
  local SHELL_HI = C(110, 255, 255, 255)
  local SHADOW = C(46, 8, 30, 24)
  local SCRIM = C(205, 8, 24, 20)
  local CTA = C(238, 96, 184, 96)
  local CTA_GLOW = C(86, 127, 207, 106)
  local WHITE = C(255, 255, 255, 255)

  local S = {}

  -- opts = { canvas = {W,H}, device = 'pc'|'mobile', seat = 1, keyLabel = 'Z',
  --          max = 40, cd = 18, takeMin = 10, takeMax = 20, onClose = fn }
  S.guide = function(opts)
    opts = opts or {}
    local device = opts.device or 'pc'
    if device ~= 'pc' and device ~= 'mobile' then
      error("view_charge_guide: opts.device 只认 'pc' / 'mobile'，收到 " .. tostring(device))
    end
    local canvas = opts.canvas or { M.DESIGN.W, M.DESIGN.H }
    local W, H = canvas[1] or M.DESIGN.W, canvas[2] or M.DESIGN.H
    local s = math.min(W / M.DESIGN.W, H / M.DESIGN.H)
    if s <= 0 then s = 1 end
    local function u(v) return v * s end
    local function fs(v)
      local r = math.floor(v * s + 0.5)
      if r < 12 then r = 12 end
      return r
    end
    local function hOf(font)
      local a = math.ceil(font * 1.45 + 6)
      local b = math.floor(font * 1.5 + 6)
      return (b > a) and b or a
    end

    local maxV = math.floor(tonumber(opts.max) or 40)
    local cdV = math.floor(tonumber(opts.cd) or 18)
    local takeMin = math.floor(tonumber(opts.takeMin) or 10)
    local takeMax = math.floor(tonumber(opts.takeMax) or 20)
    local keyLabel = tostring(opts.keyLabel or 'Z')

    local out = {}
    local function add(n)
      n.seq = #out + 1
      out[#out + 1] = n
      return n
    end
    local function shape(key, role, x, y, w, h, color, sh, rot)
      return add {
        key = key, name = key, role = role, layer = M.LAYER.panel, tpl = 'cell',
        pos = { u(x), u(y) }, size = { u(w), u(h) }, color = color,
        image = { s = sh or 'rect' }, rot = rot,
      }
    end
    -- 整屏遮罩不乘 s：必须正好盖住画布
    local function scrim(key, role, w, h, color)
      return add {
        key = key, name = key, role = role, layer = M.LAYER.scrim, tpl = 'cell',
        pos = { 0, 0 }, size = { w, h }, color = color, image = { s = 'rect' },
      }
    end
    -- 圆角矩形 = 2 矩形 + 4 角圆（引擎没有圆角矩形图元）
    local function rrect(tag, role, x, y, w, h, r, color)
      if r > h / 2 then r = h / 2 end
      if r > w / 2 then r = w / 2 end
      local ix, iy = math.max(1, w - 2 * r), math.max(1, h - 2 * r)
      local dx, dy = w / 2 - r, h / 2 - r
      shape(tag .. 'A', role, x, y, ix, h, color, 'rect')
      shape(tag .. 'B', role, x, y, w, iy, color, 'rect')
      shape(tag .. 'C1', role, x - dx, y - dy, 2 * r, 2 * r, color, 'circle')
      shape(tag .. 'C2', role, x + dx, y - dy, 2 * r, 2 * r, color, 'circle')
      shape(tag .. 'C3', role, x - dx, y + dy, 2 * r, 2 * r, color, 'circle')
      shape(tag .. 'C4', role, x + dx, y + dy, 2 * r, 2 * r, color, 'circle')
    end
    local function txt(key, role, str, x, y, w, font, color, align)
      local f = fs(font)
      return add {
        key = key, name = key, role = role, layer = M.LAYER.text, tpl = 'stext',
        pos = { u(x), u(y) }, size = { u(w), hOf(f) },
        text = str or '', font = f, fcolor = color, bg = 0,
        align = align or 'Middle', valign = 'Middle',
      }
    end
    local function pill(key, role, x, y, w, h, color, layer)
      local nodes = K.pill { key = key, x = u(x), y = u(y), w = u(w), h = u(h),
        color = color, layer = layer or M.LAYER.panel, capShape = 'circle' }
      for i = 1, #nodes do
        nodes[i].role = role
        add(nodes[i])
      end
      return nodes
    end

    -- ===== ① 遮罩 + 软光晕（先建=在下）=====
    scrim('chargeScrim', M.ROLE.scrim, W + 20, H + 20, SCRIM)
    -- 单张椭圆柔光：一块低 alpha 的实心淡绿，不叠第二张（叠两张会加深成硬边）。
    shape('chargeGlow', M.ROLE.glow, 0, 10, 1040, 640, C(16, 127, 207, 106), 'circle')
    -- 浮叶/星屑：避开板面，只在外沿
    shape('chargeStemC', M.ROLE.deco, -470, -212, 70, 2, C(130, 127, 207, 106), 'rect', 28)
    shape('chargeLeaf5', M.ROLE.deco, -490, -226, 8, 8, C(150, 127, 207, 106), 'circle')
    shape('chargeLeaf6', M.ROLE.deco, -438, -200, 6, 6, C(120, 127, 207, 106), 'circle')
    shape('chargeSpark1', M.ROLE.deco, -480, 215, 16, 16, C(190, 232, 214, 170), 'fourstar')
    shape('chargeSpark3', M.ROLE.deco, -465, -205, 9, 9, C(140, 232, 214, 170), 'fourstar')
    shape('chargeSpark4', M.ROLE.deco, 470, -220, 8, 8, C(120, 232, 214, 170), 'fourstar')
    -- 小圆环当「露珠」，不铺满背景
    shape('chargeDew1', M.ROLE.deco, -465, 120, 30, 30, C(150, 150, 226, 130), 'ring')
    shape('chargeDew2', M.ROLE.deco, 465, -130, 22, 22, C(130, 150, 226, 130), 'ring')

    -- ===== ② 单片椭圆磨砂板：一张填充 + 一圈描边（多块拼圆角会因 alpha 叠加出白斑）=====
    -- 上一版用 2 矩形 + 4 角圆拼圆角矩形，半透明叠加处出现四个亮白团（出图实测）。
    -- 现在主体就是**一张椭圆**（circle 图元按 w≠h 拉成椭圆），天然无接缝；
    -- 描边用同尺寸 ring：环心透明，能露出下面的磨砂面，不会盖成实心。
    -- 不画整圈描边：ring 的笔画随尺寸变粗（1200 宽时约 40px），会变成一圈厚白边。
    -- 透明椭圆本身的边缘已经足够清楚；轻盈感来自「没有框」。
    shape('chargePaper', M.ROLE.paper, 0, 0, M.PANEL.W, M.PANEL.H, C(214, 255, 253, 246), 'circle')
    -- 内层近实心椭圆：只留 10px 透明边（能看见暂停的棋盘，又不是一圈厚灰带）。
    -- 两片同色椭圆叠在一起不会像「2 矩形 + 4 角圆」那样出现白斑。
    shape('chargePaperCore', M.ROLE.paper, 0, 0, M.PANEL.W - 20, M.PANEL.H - 20, PAPER, 'circle')
    -- 右侧留白处的一枚「草神纹章」：大环 + 四角星 + 两粒小叶，避免右半张空成一块白。
    shape('chargeEmblemStar', M.ROLE.deco, 300, 10, 54, 54, C(210, 127, 207, 106), 'fourstar')
    -- 轨道微粒：8 颗小圆点绕四角星，替代「厚圆环」（ring 的笔画随尺寸变粗，像靶心）。
    for i = 1, 8 do
      local ang = (i - 1) * math.pi / 4
      local r = 88
      shape('chargeOrbit' .. i, M.ROLE.deco, 300 + r * math.cos(ang), 10 + r * math.sin(ang),
        (i % 2 == 0) and 6 or 9, (i % 2 == 0) and 6 or 9,
        C((i % 2 == 0) and 150 or 190, 127, 207, 106), 'circle')
    end
    shape('chargeEmblemLeaf1', M.ROLE.deco, 410, -62, 10, 10, C(170, 127, 207, 106), 'circle')
    shape('chargeEmblemLeaf2', M.ROLE.deco, 215, 100, 8, 8, C(150, 127, 207, 106), 'circle')

    -- ===== ③ 页眉 =====
    local HEAD_Y = 180
    shape('chargeStar', M.ROLE.deco, -310, HEAD_Y, 16, 16, GOLDD, 'fourstar')
    -- 左对齐文字的 pos.x 是框心：想让字从 -290 起，pos.x = -290 + w/2
    txt('chargeEyebrow', M.ROLE.heading, '纳西妲 · 所闻遍计', 20, HEAD_Y, 620, 15,
      GOLDD, 'Left')
    txt('chargeTitle', M.ROLE.heading, '满充能了！', 20, 138, 680, 40, MINT_D, 'Left')
    txt('chargeSub', M.ROLE.heading, '游戏已暂停 · 第一次攒满大招能量', 20, 102, 680, 15, SUB,
      'Left')
    -- 分段细线：三段不等长，留白比整条线更轻
    shape('chargeRule1', M.ROLE.deco, -190, 76, 260, 1, C(255, 196, 232, 206), 'rect')
    shape('chargeRule2', M.ROLE.deco, 75, 76, 100, 1, C(255, 214, 240, 222), 'rect')
    shape('chargeRule3', M.ROLE.deco, 275, 76, 50, 1, C(255, 228, 246, 236), 'rect')

    -- ===== ④ 三条正文（效果 / 充能 / 释放）=====
    local rows = {
      { y = 16, label = '效果',
        body = string.format('纳西妲接手棋盘 %d~%d 秒，自动消行、替你攒分。', takeMin, takeMax) },
      { y = -52, label = '充能',
        body = string.format('消行 +12/行（多消更多）、落块 +1，攒满 %d 点。', maxV) },
      { y = -120, label = '释放',
        body = device == 'pc'
          and string.format('按 %s 释放，放完清零并冷却 %d 秒。', keyLabel, cdV)
          or string.format('点右下角技能键释放，放完清零并冷却 %d 秒。', cdV) },
    }
    for i = 1, #rows do
      local r = rows[i]
      pill('chargeLabel' .. i, M.ROLE.label, -360, r.y, 86, 34, MINT_SOFT)
      txt('chargeLabelT' .. i, M.ROLE.label, r.label, -360, r.y, 80, 16, MINT_D, 'Middle')
      txt('chargeBody' .. i, M.ROLE.body, r.body, -10, r.y, 580, 18, INK, 'Left')
    end

    -- ===== ⑤ 退路提示 + 主行动 =====
    txt('chargeHint', M.ROLE.hint, '接管中按任意操作键，可以随时收回控制。', 0, -158, 600, 14, SUB,
      'Middle')
    local CTA_Y = -196
    pill('chargeCta', M.ROLE.cta, 0, CTA_Y, 270, 54, CTA)
    txt('chargeCtaT', M.ROLE.cta, '知道了 · 继续', 0, CTA_Y, 256, 20, WHITE, 'Middle')
    txt('chargeTap', M.ROLE.hint, '任意键或点击继续', 0, -232, 320, 13, SUB, 'Middle')
    local hit = add {
      key = 'chargeDismissHit', name = 'chargeDismissHit', role = M.ROLE.hit,
      layer = M.LAYER.hit, tpl = 'hit', pos = { u(0), u(CTA_Y) },
      size = { u(300), u(72) }, cursor = { 'CursorClick' },
      on = opts.onClose and { CursorClick = opts.onClose } or nil,
    }
    hit.role = M.ROLE.hit
    return out
  end

  S.count = function(opts) return #S.guide(opts or {}) end
  return S
end

return M
