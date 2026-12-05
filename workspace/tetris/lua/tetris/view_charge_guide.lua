--[[==========================================================================
 tetris/view_charge_guide.lua —— 「第一次满充能」引导浮层的**纯描述**（v6.65）
 ----------------------------------------------------------------------------
 用户 2026-12-05：小草神的技能增加引导，玩家第一次满充能时暂停游戏、弹出指示，
 用简短文案说明大招效果、如何充能、如何释放。

 为什么单独一个文件：引导是**一次性模态**，和说明页（常驻手册）不是同一种东西。
 这里只产出 node 数组，不建控件、不读全局；main 负责「何时开、暂停、关闭」。

 三条结构约束（与 view_help 同一套，本模块靠它们避免重蹈覆辙）：
   C1 层序：遮罩/面板/文字/热区全部落在 'modal'（90）——引导必须压在
      技能区（hud/card/touch）与用时胶囊之上；同层内按创建顺序，热区最后加。
   C2 设备互斥：PC 写「按 Z」，手机写「点右下角技能键」——同一句只出现一次。
   C3 fit 缩放：s = min(W/1600, H/900)，几何/字号全乘 s（字号下限 12）。
      文案里的数字来自 main 注入（满格阈值 / 冷却 / 接管时长），本文件不抄配置。

 文案口径（数字真源在 skills.lua）：
   效果 = 纳西妲接手棋盘 takeMin~takeMax 秒，自动消行、替你攒分；
   充能 = 消行 +12/行（多消更多）、落块 +1，攒满 max 点；
   释放 = 按 Z / 点技能键，放完清零并冷却 cd 秒。

 契约：Lua 5.3；不 require、不 print、不调引擎；chunk 顶层只有表与函数。
 验证：lua5.3 tests-lua/view_charge_guide_test.lua
==========================================================================]]

local M = {}

M.VERSION = 'v6.65-charge-guide'
M.DESIGN = { W = 1600, H = 900 }
M.PANEL = { W = 1000, H = 560, R = 28, INNER = 6 }
M.LAYER = { scrim = 'modal', panel = 'modal', text = 'modal', hit = 'modal' }
M.ROLE = {
  scrim = 'scrim', shell = 'shell', paper = 'paper', deco = 'deco',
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
  local INK = THEME.textMain or C(255, 62, 74, 99)
  local SUB = THEME.textSub or INK
  local WALL = THEME.wall or C(255, 247, 252, 255)
  local CREAM = C(255, 255, 253, 246)
  local GREEN = C(255, 127, 207, 106)
  local GREEN_D = C(255, 78, 154, 60)
  local WHITE = C(255, 255, 255, 255)

  local S = {}

  -- opts = { canvas = {W,H}, device = 'pc'|'mobile', seat = 1, keyLabel = 'Z',
  --          max = 60, cd = 18, takeMin = 10, takeMax = 20, onClose = fn }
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

    local maxV = math.floor(tonumber(opts.max) or 60)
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
    local function shape(key, role, x, y, w, h, color, sh)
      return add {
        key = key, name = key, role = role, layer = M.LAYER.panel, tpl = 'cell',
        pos = { u(x), u(y) }, size = { u(w), u(h) }, color = color,
        image = { s = sh or 'rect' },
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
    local function pill(key, role, x, y, w, h, color)
      local nodes = K.pill { key = key, x = u(x), y = u(y), w = u(w), h = u(h),
        color = color, layer = M.LAYER.panel, capShape = 'circle' }
      for i = 1, #nodes do
        nodes[i].role = role
        add(nodes[i])
      end
      return nodes
    end

    -- ===== ① 遮罩 + 外框 + 纸面 =====
    -- 深墨绿遮罩：暂停感明确；真机 A 通道不可靠时退化成实色，也不影响纸面可读性。
    scrim('chargeScrim', M.ROLE.scrim, W + 20, H + 20, C(205, 14, 24, 32))
    rrect('chargeFrame', M.ROLE.shell, 0, 0, M.PANEL.W, M.PANEL.H, M.PANEL.R, GOLD)
    rrect('chargePaper', M.ROLE.paper, 0, 0, M.PANEL.W - M.PANEL.INNER * 2,
      M.PANEL.H - M.PANEL.INNER * 2, M.PANEL.R - 4, CREAM)

    -- ===== ② 页眉 =====
    shape('chargeStar', M.ROLE.deco, -460, 226, 26, 26, GOLD, 'fourstar')
    -- 左对齐文字的 pos.x 是**框心**（不是左沿）：想让字从 -430 起，pos.x = -430 + w/2。
    -- v6.65 出图实测：原来 pos.x=-400/w=640 ⇒ 字从左沿 -720 起，整段跑出面板外压到棋盘。
    txt('chargeEyebrow', M.ROLE.heading, '纳西妲 · 所闻遍计', 0, 226, 860, 17, GOLDD, 'Left')
    txt('chargeTitle', M.ROLE.heading, '满充能了！', 0, 176, 900, 44, GREEN_D, 'Left')
    txt('chargeSub', M.ROLE.heading, '游戏已暂停 · 第一次攒满大招能量', 0, 132, 900, 17, SUB, 'Left')
    shape('chargeRule', M.ROLE.deco, 0, 104, 860, 2, GOLD, 'rect')

    -- ===== ③ 三条正文（效果 / 充能 / 释放）=====
    local rows = {
      { y = 48, label = '效果',
        body = string.format('纳西妲接手棋盘 %d~%d 秒，自动消行、替你攒分。', takeMin, takeMax) },
      { y = -32, label = '充能',
        body = string.format('消行 +12/行（多消更多）、落块 +1，攒满 %d 点。', maxV) },
      { y = -112, label = '释放',
        body = device == 'pc'
          and string.format('按 %s 释放，放完清零并冷却 %d 秒。', keyLabel, cdV)
          or string.format('点右下角技能键释放，放完清零并冷却 %d 秒。', cdV) },
    }
    for i = 1, #rows do
      local r = rows[i]
      pill('chargeLabel' .. i, M.ROLE.label, -400, r.y, 96, 40, K.over(CREAM, GREEN, 0.35))
      txt('chargeLabelT' .. i, M.ROLE.label, r.label, -400, r.y, 88, 18, GREEN_D, 'Middle')
      txt('chargeBody' .. i, M.ROLE.body, r.body, 30, r.y, 660, 20, INK, 'Left')
    end

    -- ===== ④ 接管中的退路（一行，次色）=====
    txt('chargeHint', M.ROLE.hint, '接管中按任意操作键，可以随时收回控制。',
      0, -156, 760, 16, SUB, 'Middle')

    -- ===== ⑤ 主行动：胶囊 + 文字 + 热区 =====
    local CTA_Y = -210
    pill('chargeCta', M.ROLE.cta, 0, CTA_Y, 300, 64, GREEN)
    txt('chargeCtaT', M.ROLE.cta, '知道了 · 继续', 0, CTA_Y, 280, 22, WHITE, 'Middle')
    txt('chargeTap', M.ROLE.hint, '任意键或点击继续', 0, -258, 420, 15, SUB, 'Middle')
    local hit = add {
      key = 'chargeDismissHit', name = 'chargeDismissHit', role = M.ROLE.hit,
      layer = M.LAYER.hit, tpl = 'hit', pos = { u(0), u(CTA_Y) },
      size = { u(340), u(84) }, cursor = { 'CursorClick' },
      on = opts.onClose and { CursorClick = opts.onClose } or nil,
    }
    hit.role = M.ROLE.hit
    return out
  end

  S.count = function(opts) return #S.guide(opts or {}) end
  return S
end

return M
