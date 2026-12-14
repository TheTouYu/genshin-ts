--[[==========================================================================
 tetris/view_guide.lua —— v14 §2 教学/练习整屏的纯描述（model → nodes, hits）
 ----------------------------------------------------------------------------
 一份视图同时服务单人（休闲/AI 对抗）与新多人（合作/1v1）的准备闸：
   · 视图自己画**完整练习棋盘**（10×20 格 + 当前块 + 存取/下一块预览 + 能量/冷却）
     与**触屏按钮**（移动端 7 键：左移/右移/旋转/加速/直落/存取/技能；PC 显示键位提示）；
   · 右侧教学清单逐项打勾（当前步胶囊高亮）、当前提示、技能效果、胜负规则、解锁说明；
   · 顶部/信息列：准备倒计时 20s 橙 / 10s 红放大 / 末 5 秒逐秒大数字；超时显示原因；
   · 按钮：我准备好了/开始正式对局、跳过教学（首次禁用「首次不可跳过」）、重新学习、
     重置练习、返回；多人显示「已就绪 x/y」+「还在等：P3: 名字…」；
   · 观战/空闲/正式局阶段不画（返回空表）。

 契约：Lua 5.3；不 require；不 print；不碰 game.*；chunk 顶层只有表与函数；return M。
 调用：S = M.new{ config=CFG, layers=VIEW_LAYERS, kit=view_kit, copy=CFG.COPY }
       nodes, hits = S.screen(model, { W=, H=, mobile=, onAction=fn(action),
                                      onHover=, onPress=, onActivate=, hover=, press= })
   · nodes：现役节点描述（含 tpl='hit' 热区；hit 带 hitId + action 字符串）；
   · hits：同一批热区的纯几何清单 { key, hitId, action, pos={x,y}, size={w,h}, enabled }，
     给外部点击路由用（坐标=画布像素，中心原点，y 向上）。
   · 层：整屏底/面板=panel(50)，棋盘/文字=card(60)，热区=touch(70)——独立 render 实例
     或与旧盘共用 render 都压得住旧盘（旧盘 board=30/frame=35 在 50 之下）。
 控件约定照 view_mpplay/view_lobby：文字框高 ≥ ceil(font×1.45+6)×行数；
 热区 ≥ 96×56 且互不重叠；红字只用于低时限/超时/警告（M.lint 允许 warn 角色红）。
 ========================================================================]]

local M = {}

M.VERSION = 'v14.1-guide'

M.BASE = { W = 1600, H = 900, KMIN = 0.5, KMAX = 2.0 }
M.LAYER = { bg = 'panel', board = 'card', text = 'card', hit = 'touch' }
M.HIT = { MIN_W = 96, MIN_H = 56, PAD_W = 16, PAD_H = 10 }
M.STATE = { PRESS = 'press', HOVER = 'hover', NORMAL = 'normal' }
M.FONT_MIN = { pc = 12, mobile = 13 }
M.FONT = {
  title = 30, sub = 16, stepsTitle = 22, step = 20, prompt = 21,
  timer = 28, timerOrange = 30, timerRed = 32, timerLast = 44, timeout = 40, timeoutBody = 18,
  info = 16, infoLabel = 17, note = 15, pill = 17, btn = 21, btn2 = 18, btn3 = 17,
  pad = 19, keyHint = 17, boardTag = 18, energy = 15, mini = 14, empty = 18,
}
M.LAYOUT = {
  boardX = -430, boardY = 15,
  leftX = -700, leftW = 190,
  stepsX = 20, stepsW = 500,
  infoX = 565, infoW = 420,
  titleY = 405, titleW = 900, subY = 365, subW = 1100,
  stepsPanelY = 125, stepsPanelW = 540, stepsPanelH = 510,
  infoPanelY = 30, infoPanelW = 440, infoPanelH = 730,
  stepsTitleY = 325, stepTopY = 278, stepGap = 40,
  infoTopY = 335,
  leftTitleY = 320, energyTextY = 280, energyBarY = 252, skillTextY = 215,
  holdLabelY = 182, holdBoxY = 105, nextLabelY = 25, nextBoxY = -52, noteY = -150,
  padY = -400, padH = 54, padGap = 18,
  btnPrimaryY = -155, btnPrimaryW = 340, btnPrimaryH = 58,
  btnRow2Y = -228, btnRow2W = 240, btnRow2H = 50,
  btnRow3Y = -292, btnRow3W = 160, btnRow3H = 48, btnRow3Dx = 90,
}
M.PAD = {
  order = { 'left', 'right', 'rot', 'soft', 'hard', 'hold', 'skill1' },
  w = { left = 104, right = 104, rot = 104, soft = 104, hard = 104, hold = 104, skill1 = 124 },
}
M.ROLE = {
  bg = 'bg', panel = 'panel', board = 'board', cell = 'cell', frame = 'frame',
  title = 'title', subtitle = 'subtitle', stepsTitle = 'stepsTitle', step = 'step',
  stepBand = 'stepBand', prompt = 'prompt', timer = 'timer', pill = 'pill',
  info = 'info', infoLabel = 'infoLabel', skill = 'skill', rules = 'rules', unlock = 'unlock',
  leftTitle = 'leftTitle', energy = 'energy', energyBar = 'energyBar', skillState = 'skillState',
  hold = 'hold', next = 'next', mini = 'mini', note = 'note', keyHint = 'keyHint',
  btn = 'btn', btnText = 'btnText', hit = 'hit', pad = 'pad', padText = 'padText',
}

M.TEXT = {
  singleMode = '单人全操作', pvpMode = '1v1 对抗', actionRole = '行动手', rotateRole = '旋转手', fullRole = '全操作',
  teachSuffix = '逐步教学', freeSuffix = '自由练习', timeoutSuffix = '准备超时',
  subtitle = '按提示完成操作，真实生效才打勾 · 练习盘独立，不计入正式局',
  stepsTitle = '教学清单',
  doneSingle = '可自由练习；点「开始正式对局」',
  doneMulti = '可自由练习；点「我准备好了」',
  markDone = '√', markTodo = '○',
  step = {
    clear = { pc = '按空格直接落下，消掉这一行', mobile = '点「直落」消掉这一行' },
    left = { pc = '按 ← 左移', mobile = '点「左移」' },
    right = { pc = '按 → 右移', mobile = '点「右移」' },
    rot = { pc = '按 ↑ 旋转方块', mobile = '点「旋转」' },
    soft = { pc = '按 ↓ 加速下落', mobile = '点「加速」' },
    hard = { pc = '按空格直接落下', mobile = '点「直落」' },
    hold = { pc = '按 G 存取方块', mobile = '点「存取」' },
    skill1 = { pc = '按 Z 使用技能', mobile = '点「技能」' },
  },
  skillLabel = '技能效果', rulesLabel = '胜负规则',
  skill = {
    single = '能量满时释放：清除底部 2 行有方块的行，随后 10 秒全控；练习初始满能量，消耗与冷却照常。',
    pvp = '能量满时按 Z 释放：清除底部 2 行有方块的行，随后全控 10 秒；练习初始满能量。',
    coopAction = '技能由旋转手释放：共享 40 点能量，冷却 18 秒；技能持续期间双方全控并可做全部操作。',
    coop = '共享 40 点能量，冷却 18 秒。清除底部 2 行有方块的行，随后 10–20 秒双方全控；练习初始满能量。',
  },
  rules = {
    casual = '把方块堆到顶就结束本局；消行得分。',
    aiBattle = '任一方堆到顶即结束，堆到顶的一方落败；消行得分。',
    pvp = '任一方堆到顶即结束，顶死的一方落败。',
    coop = '任一盘堆到顶即结束；合作消行、得分。',
  },
  unlockLocked = '首次学习：完成一局正式对局后长期解锁；练习、超时、观战、异常离局不计。',
  unlockUnlocked = '已长期解锁：可跳过教学直接自由练习；随时可点「重新学习」。',
  unlockShared = '1v1 与单人共用全操作解锁记录：完成一局正式对局后长期解锁。',
  timer = '准备倒计时 %d / %d 秒', last = '还剩 %d 秒',
  timeoutTitle = '准备超时', timeoutBody = '%d 秒内未全员准备，即将返回多人大厅',
  singleTimer = '无倒计时 · 按自己的节奏练习',
  ready = '我准备好了', cancelReady = '取消准备', pendingReady = '等待服务器确认',
  lockedReady = '完成练习后解锁准备',
  start = '开始正式对局', lockedStart = '完成教学后开始',
  skip = '跳过教学', skipLocked = '首次不可跳过', relearn = '重新学习', reset = '重置练习',
  backSingle = '返回主页', backMulti = '返回大厅',
  status = '已就绪 %d/%d', unlockedPill = '已长期解锁', lockedPill = '首次学习',
  leftTitle = '练习盘', energy = '能量 %d / %d', skillReady = '技能就绪',
  skillCd = '冷却 %d 秒', skillActive = '全控 %d 秒', skillNoEnergy = '能量不足',
  hold = '存取', next = '下一块', empty = '空', note = '练习不计分\n不自动下落',
  pad = { left = '左移', right = '右移', rot = '旋转', soft = '加速', hard = '直落', hold = '存取', skill1 = '技能' },
  keyHint = {
    full = '键盘：← → 左移/右移 · ↑ 旋转 · ↓ 加速下落 · 空格 直接落下 · G 存取方块 · Z 技能',
    action = '键盘：← → 左移/右移 · ↓ 加速下落 · 空格 直接落下（技能由旋转手释放）',
    rotate = '键盘：↑ 旋转 · G 存取方块 · Z 技能（技能持续期间双方全控）',
  },
}

local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
M.C = C

M.parts = function(c)
  local v = c or 0
  if v < 0 then v = v + 4294967296 end
  return (v // 16777216) % 256, (v // 65536) % 256, (v // 256) % 256, v % 256
end

M.mix = function(c1, c2, t)
  t = t or 0.5
  local _, r1, g1, b1 = M.parts(c1)
  local _, r2, g2, b2 = M.parts(c2)
  local function ch(a, b)
    local v = math.floor(a + (b - a) * t + 0.5)
    if v < 0 then return 0 elseif v > 255 then return 255 end
    return v
  end
  return C(255, ch(r1, r2), ch(g1, g2), ch(b1, b2))
end

M.isRed = function(c)
  local _, r, g, b = M.parts(c)
  return r >= 180 and (r - g) >= 100 and (r - b) >= 80
end

local function glyphWidth(ch, font)
  local b = string.byte(ch)
  if b and b >= 0x80 then return font end
  if ch == ' ' then return font * 0.55 end
  return font * 0.65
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
    local total = 0
    for line in (text .. '\n'):gmatch('([^\n]*)\n') do
      local w, k = 0, 1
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

-- 折行：只插入换行符，不截断/不改写文字（按实际字体与像素宽折，保证 lint 单行不超宽）
M.wrapText = function(text, font, maxW)
  font = font or 16
  text = tostring(text or '')
  local limit = math.max(1, (maxW or 200) - 4)
  local lines, cur, w = {}, {}, 0
  local i, n = 1, #text
  while i <= n do
    local b = string.byte(text, i)
    local len = 1
    if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
    local ch = string.sub(text, i, i + len - 1)
    i = i + len
    if ch == '\n' then
      lines[#lines + 1] = table.concat(cur)
      cur, w = {}, 0
    else
      local cw = glyphWidth(ch, font)
      if #cur > 0 and w + cw > limit then
        lines[#lines + 1] = table.concat(cur)
        cur, w = {}, 0
      end
      cur[#cur + 1] = ch
      w = w + cw
    end
  end
  lines[#lines + 1] = table.concat(cur)
  return table.concat(lines, '\n')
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

M.new = function(spec)
  spec = spec or {}
  local cfg = spec.config or {}
  local L = spec.layers
  local K = spec.kit
  if L and L.order then
    for _, name in pairs(M.LAYER) do L.order(name) end
  end
  local T = M.TEXT
  if type(spec.text) == 'table' then
    T = {}
    for k2, v in pairs(M.TEXT) do T[k2] = v end
    for k2, v in pairs(spec.text) do T[k2] = v end
  end
  local TH = cfg.THEME or {}
  local COL = {
    wall = TH.wall or C(255, 247, 252, 255),
    card = TH.card or C(255, 255, 255, 255),
    panel = TH.panel or C(255, 255, 253, 248),
    ink = TH.textMain or C(255, 62, 74, 99),
    sub = TH.textSub or C(255, 74, 84, 100),
    dim = TH.textDim or C(255, 86, 95, 108),
    gold = TH.gold or C(255, 232, 200, 138),
    goldDeep = TH.goldDeep or C(255, 185, 138, 60),
    green = cfg.COL_GREEN or C(255, 90, 220, 110),
    gray = cfg.COL_GRAY or C(255, 146, 158, 178),
    orange = C(255, 230, 140, 40),
    red = cfg.COL_RED or C(255, 240, 80, 90),
    empty = cfg.COL_EMPTY or C(255, 252, 253, 255),
    white = C(255, 255, 255, 255),
  }
  local COLS = math.floor(tonumber(cfg.COLS) or 10)
  local ROWS = math.floor(tonumber(cfg.ROWS) or 20)
  local CELL = tonumber(cfg.CELL) or 28
  local PITCH = tonumber(cfg.PITCH) or 30

  local S = {}
  S.order = function(name) if L and L.order then return L.order(name) end return 50 end
  S.COLOR = COL
  S.C = C
  S.mix = M.mix
  S.isRed = M.isRed

  local function readCanvas(o)
    o = o or {}
    local cv = o.canvas or {}
    local W = tonumber(o.W or (cv.W or cv[1])) or 1600
    local H = tonumber(o.H or (cv.H or cv[2])) or 900
    local mobile = false
    if o.mobile ~= nil then mobile = o.mobile == true
    elseif o.device ~= nil then mobile = o.device == 'mobile' end
    local k = math.min(W / M.BASE.W, H / M.BASE.H)
    if k < M.BASE.KMIN then k = M.BASE.KMIN elseif k > M.BASE.KMAX then k = M.BASE.KMAX end
    return W, H, mobile, k
  end

  -- ===== 主屏：model + 画布 + 交互回调 → nodes, hits =====
  S.screen = function(model, o)
    o = o or {}
    model = model or {}
    local phase = model.phase or 'idle'
    if phase ~= 'teach' and phase ~= 'free' and phase ~= 'timeout' then return {}, {} end
    local W, H, mobile, k = readCanvas(o)
    local device = mobile and 'mobile' or 'pc'
    local nodes, hits = {}, {}
    local LAY = M.LAYOUT
    local pv = model.practice or {}
    local steps = model.steps or {}
    local current = math.floor(tonumber(model.current) or 1)
    local completed = math.floor(tonumber(model.completed) or 0)
    local isTimeout = phase == 'timeout'
    local MT = (cfg.MODE_THEME and cfg.MODE_THEME[model.mode]) or {}
    local accent = MT.accent or COL.goldDeep
    local plate = MT.plate or COL.panel
    local frameC = MT.frame or COL.goldDeep
    local wall = MT.bg or COL.wall

    local function px(v) return v * k end
    local function fontOf(design)
      local minF = M.FONT_MIN[device] or M.FONT_MIN.pc
      local r = math.floor((tonumber(design) or 16) * k + 0.5)
      if r < minF then r = minF end
      return r
    end
    local function mkShape(key, x, y, w, h, color, s, role, layout, container)
      local n = { key = key, name = key, layer = M.LAYER.board, tpl = 'cell',
        pos = { x, y }, size = { w, h }, color = color, role = role, layout = layout }
      if s then n.image = { s = s } end
      if container then n.container = true end
      return n
    end
    local function sh(key, dx, dy, dw, dh, color, s, role, layout, container)
      return mkShape(key, px(dx), px(dy), px(dw), px(dh), color, s, role, layout, container)
    end
    local function mkText(key, x, y, w, str, font, color, role, layout, align)
      local lines = select(2, tostring(str or ''):gsub('\n', '')) + 1
      local h = math.ceil(font * 1.45 + 6) * lines + 2
      local node
      if K and K.text then
        node = K.text { key = key, x = x, y = y, w = w, text = str, font = font,
          color = color, layer = M.LAYER.text, align = align or 'Middle' }
        node.role = role
        node.layout = layout
        node.size = { w, h }
      else
        node = { key = key, name = key, layer = M.LAYER.text, tpl = 'stext',
          pos = { x, y }, size = { w, h }, text = str, font = font, fcolor = color,
          bg = 0, align = align or 'Middle', valign = 'Middle', role = role, layout = layout }
      end
      return node
    end
    local function push(list) for i = 1, #list do nodes[#nodes + 1] = list[i] end end
    local function pill(key, dx, dy, dw, dh, color, role, layout)
      local x, y, w, h = px(dx), px(dy), px(dw), px(dh)
      local bodyW = math.max(2, w - h)
      return {
        mkShape(key .. 'B', x, y, bodyW, h, color, 'rect', role, layout),
        mkShape(key .. 'L', x - bodyW / 2, y, h, h, color, 'circle', role, layout),
        mkShape(key .. 'R', x + bodyW / 2, y, h, h, color, 'circle', role, layout),
      }
    end
    local function rrect(key, dx, dy, dw, dh, color, role, layout)
      local x, y, w, h = px(dx), px(dy), px(dw), px(dh)
      local r = math.min(18 * k, math.min(w, h) / 2)
      local bodyW = math.max(0, w - 2 * r)
      local barH = math.max(0, h - 2 * r)
      local cy = math.max(0, h / 2 - r)
      local gap = 0.5
      local out = { mkShape(key .. 'B', x, y, bodyW, h, color, 'rect', role, layout, true) }
      if barH > 0 then
        out[#out + 1] = mkShape(key .. 'LB', x - bodyW / 2 - r / 2 + gap / 2, y, r + gap, barH, color, 'rect', role, layout, true)
        out[#out + 1] = mkShape(key .. 'RB', x + bodyW / 2 + r / 2 - gap / 2, y, r + gap, barH, color, 'rect', role, layout, true)
      end
      if r > 0 then
        local d = 2 * r + gap
        local tags = { { -1, -1, 'TL' }, { 1, -1, 'TR' }, { -1, 1, 'BL' }, { 1, 1, 'BR' } }
        for i = 1, 4 do
          local sx, sy, tag = tags[i][1], tags[i][2], tags[i][3]
          out[#out + 1] = mkShape(key .. 'C' .. tag, x + sx * (w / 2 - r), y + sy * cy, d, d, color, 'circle', role, layout, true)
        end
      end
      return out
    end

    local function addHit(hitKey, hitId, action, x, y, w, h)
      local node = { key = hitKey, name = hitKey, layer = M.LAYER.hit, tpl = 'hit',
        pos = { x, y }, size = { w, h }, hitId = hitId, action = action, hitEnabled = true,
        container = true, layout = 'hit.' .. tostring(hitId) }
      local on = {}
      if o.onHover then
        on.CursorEnter = function() o.onHover(hitId, true) end
        on.CursorExit = function() o.onHover(hitId, false) end
      end
      if o.onPress then
        on.CursorDown = function() o.onPress(hitId, true) end
        on.CursorUp = function() o.onPress(hitId, false) end
      end
      if o.onAction or o.onActivate then
        on.CursorClick = function()
          if o.onAction then o.onAction(action)
          elseif o.onActivate then o.onActivate(hitId, action) end
        end
      end
      local kinds = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
      local cursor = {}
      for i = 1, #kinds do if on[kinds[i]] then cursor[#cursor + 1] = kinds[i] end end
      if #cursor > 0 then node.cursor = cursor node.on = on end
      nodes[#nodes + 1] = node
      hits[#hits + 1] = { key = hitKey, hitId = hitId, action = action,
        pos = { x, y }, size = { w, h }, enabled = true }
    end

    -- ===== ① 整屏底 + 面板 =====（panel 层压住旧盘，card 层承载全部内容）=====
    nodes[#nodes + 1] = { key = 'guideBg', name = 'guideBg', layer = M.LAYER.bg, tpl = 'cell',
      pos = { 0, 0 }, size = { W, H }, color = wall, image = { s = 'rect' },
      role = M.ROLE.bg, layout = 'bg', container = true }
    push(rrect('guideStepsPanel', LAY.stepsX, LAY.stepsPanelY, LAY.stepsPanelW, LAY.stepsPanelH,
      M.mix(COL.card, accent, 0.06), 'panel', 'panel'))
    push(rrect('guideInfoPanel', LAY.infoX, LAY.infoPanelY, LAY.infoPanelW, LAY.infoPanelH,
      M.mix(COL.card, accent, 0.06), 'panel', 'panel'))

    -- ===== ② 标题 / 副标 =====（居中跨列；放在面板之上由 y 错开）=====
    local modeLabel
    if model.kind == 'single' then modeLabel = T.singleMode
    elseif model.pvp then modeLabel = T.pvpMode
    elseif model.role == 'action' then modeLabel = T.actionRole
    elseif model.role == 'rotate' then modeLabel = T.rotateRole
    else modeLabel = T.fullRole end
    local phaseLabel = (phase == 'teach') and T.teachSuffix or ((phase == 'timeout') and T.timeoutSuffix or T.freeSuffix)
    local titleStr = modeLabel .. ' · ' .. phaseLabel
    local titleFont = fontOf(M.FONT.title)
    local titleWrapped = M.wrapText(titleStr, titleFont, px(LAY.titleW))
    local titleH = math.ceil(titleFont * 1.45 + 6) * (select(2, titleWrapped:gsub('\n', '')) + 1) + 2
    nodes[#nodes + 1] = mkText('guideTitleT', 0, px(LAY.titleY), px(LAY.titleW), titleWrapped,
      titleFont, COL.ink, M.ROLE.title, 'title')
    local subFont = fontOf(M.FONT.sub)
    local subStr = isTimeout and '' or T.subtitle
    if subStr ~= '' then
      local subWrapped = M.wrapText(subStr, subFont, px(LAY.subW))
      local subH = math.ceil(subFont * 1.45 + 6) * (select(2, subWrapped:gsub('\n', '')) + 1) + 2
      nodes[#nodes + 1] = mkText('guideSubT', 0, px(LAY.subY), px(LAY.subW), subWrapped,
        subFont, COL.sub, M.ROLE.subtitle, 'subtitle')
    end

    -- ===== ③ 棋盘（完整 10×20 + 当前块 + 边框）=====
    local bx, by = LAY.boardX, LAY.boardY
    nodes[#nodes + 1] = sh('guideBoardPlate', bx, by, COLS * PITCH + 8, ROWS * PITCH + 8,
      plate, 'rect', M.ROLE.panel, 'boardPlate', true)
    local pieceCells = {}
    local piece = pv.piece
    if piece and piece.cells then
      for i = 1, #piece.cells do
        local br = (piece.y or 1) + piece.cells[i][1] - 1
        local bc = (piece.x or 1) + piece.cells[i][2] - 1
        if br >= 1 and br <= ROWS and bc >= 1 and bc <= COLS then
          pieceCells[(br - 1) * COLS + bc] = piece.color
        end
      end
    end
    local board = pv.board or {}
    for r = 1, ROWS do
      local row = board[r] or {}
      for c = 1, COLS do
        local idx = (r - 1) * COLS + c
        local color = pieceCells[idx] or row[c] or 0
        if color == 0 then color = COL.empty end
        local dx = bx + (c - (COLS + 1) / 2) * PITCH
        local dy = by + ((ROWS + 1) / 2 - r) * PITCH
        nodes[#nodes + 1] = sh('guideCell' .. idx, dx, dy, CELL, CELL, color, 'rect', M.ROLE.cell, 'board')
      end
    end
    local halfBW = COLS * PITCH / 2 + 2
    local halfBH = ROWS * PITCH / 2 + 2
    nodes[#nodes + 1] = sh('guideFrame1', bx - halfBW, by, 3, ROWS * PITCH + 8, frameC, 'rect', M.ROLE.frame, 'frame', true)
    nodes[#nodes + 1] = sh('guideFrame2', bx + halfBW, by, 3, ROWS * PITCH + 8, frameC, 'rect', M.ROLE.frame, 'frame', true)
    nodes[#nodes + 1] = sh('guideFrame3', bx, by + halfBH, COLS * PITCH + 8, 3, frameC, 'rect', M.ROLE.frame, 'frame', true)
    nodes[#nodes + 1] = sh('guideFrame4', bx, by - halfBH, COLS * PITCH + 8, 3, frameC, 'rect', M.ROLE.frame, 'frame', true)

    -- ===== ④ 左列：练习盘标签 / 能量 / 技能状态 / 存取 / 下一块 =====（板外左侧）=====
    local lx, lw = LAY.leftX, LAY.leftW
    local function leftText(key, dy, str, designFont, color, role, layout, align)
      local font = fontOf(designFont)
      local wrapped = M.wrapText(str, font, px(lw))
      local lines = select(2, wrapped:gsub('\n', '')) + 1
      local h = math.ceil(font * 1.45 + 6) * lines + 2
      nodes[#nodes + 1] = mkText(key, px(lx), px(dy), px(lw), wrapped, font, color, role, layout, align or 'Middle')
    end
    leftText('guideLeftTitleT', LAY.leftTitleY, T.leftTitle, M.FONT.boardTag, COL.ink, M.ROLE.leftTitle, 'leftTitle')
    local energy = math.floor(tonumber(model.skill and model.skill.energy) or 0)
    local energyMax = math.floor(tonumber(model.skill and model.skill.max) or 40)
    local cost = tonumber(model.skill and model.skill.cost) or 40
    leftText('guideEnergyT', LAY.energyTextY, string.format(T.energy, energy, energyMax), M.FONT.energy, COL.sub, M.ROLE.energy, 'energy')
    nodes[#nodes + 1] = sh('guideEnergyBg', lx, LAY.energyBarY, 170, 14, M.mix(COL.panel, COL.dim, 0.25), 'rect', M.ROLE.energyBar, 'energyBar', true)
    local ratio = (energyMax > 0) and (energy / energyMax) or 0
    if ratio < 0 then ratio = 0 elseif ratio > 1 then ratio = 1 end
    if ratio > 0.001 then
      local fw = math.max(2, 170 * ratio)
      local eColor = (energy >= cost) and COL.green or COL.gold
      nodes[#nodes + 1] = sh('guideEnergyFill', lx - 85 + fw / 2, LAY.energyBarY, fw, 14, eColor, 'rect', M.ROLE.energyBar, 'energyBar', true)
    end
    local sk = model.skill or {}
    local skillStr, skillColor
    if sk.active then
      skillStr = string.format(T.skillActive, math.max(0, math.ceil(tonumber(sk.left) or 0)))
      skillColor = COL.goldDeep
    elseif (tonumber(sk.cdCeil) or 0) > 0 then
      skillStr = string.format(T.skillCd, math.floor(tonumber(sk.cdCeil) or 0))
      skillColor = COL.sub
    elseif energy >= cost then
      skillStr = T.skillReady
      skillColor = COL.goldDeep
    else
      skillStr = T.skillNoEnergy
      skillColor = COL.sub
    end
    leftText('guideSkillStateT', LAY.skillTextY, skillStr, M.FONT.energy, skillColor, M.ROLE.skillState, 'skillState')
    leftText('guideHoldLabelT', LAY.holdLabelY, T.hold, M.FONT.mini, COL.sub, M.ROLE.hold, 'hold')
    local function drawMini(prefix, dy, cells, n, color, emptyKey)
      local boxKey = prefix .. 'Box'
      nodes[#nodes + 1] = sh(boxKey, lx, dy, 120, 120, M.mix(COL.panel, COL.card, 0.55), 'rect', M.ROLE.mini, 'mini.' .. boxKey, true)
      if not cells or #cells == 0 then
        local f = fontOf(M.FONT.empty)
        nodes[#nodes + 1] = mkText(emptyKey, px(lx), px(dy), px(100), T.empty, f, COL.dim, M.ROLE.mini, 'mini.' .. boxKey)
        return
      end
      local cs, cp = 20, 22
      for i = 1, #cells do
        local rr, cc = cells[i][1], cells[i][2]
        local dx = (cc - (n + 1) / 2) * cp
        local dyy = ((n + 1) / 2 - rr) * cp
        nodes[#nodes + 1] = sh(prefix .. 'C' .. i, lx + dx, dy + dyy, cs, cs, color or COL.gray, 'rect', M.ROLE.mini, 'mini.' .. boxKey)
      end
    end
    drawMini('guideHold', LAY.holdBoxY, pv.holdCells, pv.holdN or 0, pv.holdColor, 'guideHoldEmptyT')
    leftText('guideNextLabelT', LAY.nextLabelY, T.next, M.FONT.mini, COL.sub, M.ROLE.next, 'next')
    drawMini('guideNext', LAY.nextBoxY, pv.nextCells, pv.nextN or 0, pv.nextColor, 'guideNextEmptyT')
    local noteFont = fontOf(M.FONT.mini)
    local noteWrapped = M.wrapText(T.note, noteFont, px(lw))
    nodes[#nodes + 1] = mkText('guideNoteT', px(lx), px(LAY.noteY), px(lw), noteWrapped, noteFont,
      COL.dim, M.ROLE.note, 'note')

    -- ===== ⑤ 中列：教学清单 + 当前提示 =====（或超时提示）=====
    local sx, sw = LAY.stepsX, LAY.stepsW
    local function putBlock(cursor, key, str, designFont, designW, color, role, align, gap, xc)
      xc = xc or LAY.infoX
      local font = fontOf(designFont)
      local wrapped = M.wrapText(str, font, px(designW))
      local lines = select(2, wrapped:gsub('\n', '')) + 1
      local h = math.ceil(font * 1.45 + 6) * lines + 2
      local y = px(cursor) - h / 2
      local node = mkText(key, px(xc), y, px(designW), wrapped, font, color, role, 'info', align or 'Middle')
      node.size = { px(designW), h }
      nodes[#nodes + 1] = node
      return cursor - h / k - (gap or 6), h
    end

    if not isTimeout then
      local stFont = fontOf(M.FONT.stepsTitle)
      local stWrapped = M.wrapText(T.stepsTitle, stFont, px(sw))
      local stNode = mkText('guideStepsTitleT', px(sx), px(LAY.stepsTitleY), px(sw), stWrapped,
        stFont, COL.ink, M.ROLE.stepsTitle, 'stepsTitle')
      nodes[#nodes + 1] = stNode
      for i = 1, #steps do
        local y = LAY.stepTopY - (i - 1) * LAY.stepGap
        local done = i <= completed
        local cur = (phase == 'teach') and (i == current)
        if cur then
          nodes[#nodes + 1] = sh('guideStepBand' .. i, sx, y, sw - 8, 34, M.mix(COL.card, accent, 0.20), 'rect', M.ROLE.stepBand, 'stepBand', true)
        end
        local a = steps[i]
        local t = T.step[a]
        local label = t and (device == 'mobile' and t.mobile or t.pc) or tostring(a)
        local str = (done and T.markDone or T.markTodo) .. ' ' .. label
        local f = fontOf(M.FONT.step)
        local color = done and COL.ink or (cur and COL.ink or COL.sub)
        nodes[#nodes + 1] = mkText('guideStep' .. i .. 'T', px(sx), px(y), px(sw - 24), str,
          f, color, M.ROLE.step, 'stepRow', 'Left')
      end
      local cursor = LAY.stepTopY - #steps * LAY.stepGap - 12
      local promptStr, promptColor
      if model.stepsDone then
        promptStr = (model.kind == 'multi') and T.doneMulti or T.doneSingle
        promptColor = COL.ink
      elseif model.nextAction and T.step[model.nextAction] then
        local t = T.step[model.nextAction]
        promptStr = (device == 'mobile' and t.mobile or t.pc) or tostring(model.nextAction)
        promptColor = COL.ink
      else
        promptStr = ''
        promptColor = COL.ink
      end
      if promptStr ~= '' then
        local promptFont = fontOf(M.FONT.prompt)
        local pw = M.wrapText(promptStr, promptFont, px(sw))
        local ph = math.ceil(promptFont * 1.45 + 6) * (select(2, pw:gsub('\n', '')) + 1) + 2
        local py = px(cursor) - ph / 2
        local pn = mkText('guidePromptT', px(sx), py, px(sw), pw, promptFont, promptColor, M.ROLE.prompt, 'prompt')
        pn.size = { px(sw), ph }
        nodes[#nodes + 1] = pn
      end
    else
      local stFont = fontOf(M.FONT.stepsTitle)
      nodes[#nodes + 1] = mkText('guideStepsTitleT', px(sx), px(LAY.stepsTitleY), px(sw), T.timeoutTitle,
        stFont, COL.red, M.ROLE.stepsTitle, 'stepsTitle')
      local body = '本次准备已超时，未完成练习与准备不计入解锁；即将返回多人大厅。'
      local f = fontOf(M.FONT.prompt)
      local wrapped = M.wrapText(body, f, px(sw))
      local h = math.ceil(f * 1.45 + 6) * (select(2, wrapped:gsub('\n', '')) + 1) + 2
      local node = mkText('guidePromptT', px(sx), px(250), px(sw), wrapped, f, COL.ink, M.ROLE.prompt, 'prompt')
      node.size = { px(sw), h }
      nodes[#nodes + 1] = node
    end

    -- ===== ⑥ 信息列：倒计时/超时 + 就绪 + 等待 + 技能/规则/解锁 =====（动态堆叠不重叠）=====
    local ix, iw = LAY.infoX, LAY.infoW
    local cursor = LAY.infoTopY
    local warn = model.warnLevel or 'normal'
    if isTimeout then
      cursor = putBlock(cursor, 'guideTimerT', T.timeoutTitle, M.FONT.timeout, iw, COL.red, M.ROLE.timer, 'Middle', 4)
      local total = math.floor(tonumber(model.totalSeconds) or 60)
      local body = string.format(T.timeoutBody, total)
      cursor = putBlock(cursor, 'guideTimerSubT', body, M.FONT.timeoutBody, iw, COL.red, M.ROLE.timer, 'Middle', 10)
    elseif model.kind == 'multi' and (tonumber(model.totalSeconds) or 0) > 0 and warn ~= 'normal' or warn == 'normal' and model.kind == 'multi' and (tonumber(model.totalSeconds) or 0) > 0 then
      local left = math.floor(tonumber(model.countdown) or 0)
      local total = math.floor(tonumber(model.totalSeconds) or 60)
      if warn == 'last' then
        cursor = putBlock(cursor, 'guideTimerT', string.format(T.last, left), M.FONT.timerLast, iw, COL.red, M.ROLE.timer, 'Middle', 6)
      else
        local fdesign = (warn == 'red') and M.FONT.timerRed or ((warn == 'orange') and M.FONT.timerOrange or M.FONT.timer)
        local color = (warn == 'red') and COL.red or ((warn == 'orange') and COL.orange or COL.ink)
        cursor = putBlock(cursor, 'guideTimerT', string.format(T.timer, left, total), fdesign, iw, color, M.ROLE.timer, 'Middle', 6)
      end
    else
      cursor = putBlock(cursor, 'guideTimerT', T.singleTimer, 22, iw, COL.ink, M.ROLE.timer, 'Middle', 6)
    end

    if not isTimeout then
      local pillText, pillColor
      if model.kind == 'multi' then
        pillText = string.format(T.status, math.floor(tonumber(model.readyCount) or 0), math.floor(tonumber(model.readyTotal) or 0))
        local allReady = (tonumber(model.readyTotal) or 0) > 0 and (tonumber(model.readyCount) or 0) >= (tonumber(model.readyTotal) or 0)
        pillColor = allReady and M.mix(COL.card, COL.green, 0.42) or M.mix(COL.card, accent, 0.26)
      elseif model.unlocked then
        pillText = T.unlockedPill
        pillColor = M.mix(COL.card, COL.green, 0.38)
      else
        pillText = T.lockedPill
        pillColor = M.mix(COL.card, COL.gold, 0.40)
      end
      local ph = 36
      local py = cursor - ph / 2
      push(pill('guideStatusPill', ix, py, 230, ph, pillColor, M.ROLE.pill, 'pill.status'))
      local pf = fontOf(M.FONT.pill)
      nodes[#nodes + 1] = mkText('guideStatusT', px(ix), px(py), px(230 - 16), pillText, pf, COL.ink,
        M.ROLE.pill, 'pill.status')
      cursor = cursor - ph - 8
      if model.kind == 'multi' and model.waitingText and model.waitingText ~= '' then
        cursor = putBlock(cursor, 'guideWaitingT', model.waitingText, M.FONT.info, iw, COL.sub, M.ROLE.info, 'Middle', 6)
      end
      cursor = putBlock(cursor, 'guideSkillLabelT', T.skillLabel, M.FONT.infoLabel, iw, COL.goldDeep, M.ROLE.infoLabel, 'Left', 0)
      local skillText
      if model.kind == 'single' then skillText = T.skill.single
      elseif model.pvp then skillText = T.skill.pvp
      elseif model.role == 'action' then skillText = T.skill.coopAction
      else skillText = T.skill.coop end
      cursor = putBlock(cursor, 'guideSkillT', skillText, M.FONT.info, iw, COL.sub, M.ROLE.skill, 'Left', 8)
      cursor = putBlock(cursor, 'guideRulesLabelT', T.rulesLabel, M.FONT.infoLabel, iw, COL.goldDeep, M.ROLE.infoLabel, 'Left', 0)
      local ruleText
      if model.kind == 'single' then
        ruleText = (model.mode == 'ai-battle') and T.rules.aiBattle or T.rules.casual
      elseif model.pvp then ruleText = T.rules.pvp
      else ruleText = T.rules.coop end
      cursor = putBlock(cursor, 'guideRulesT', ruleText, M.FONT.info, iw, COL.sub, M.ROLE.rules, 'Left', 8)
      local unlockText
      if model.unlocked then
        unlockText = T.unlockUnlocked
      elseif model.pvp then
        unlockText = T.unlockShared
      else
        unlockText = T.unlockLocked
      end
      cursor = putBlock(cursor, 'guideUnlockT', unlockText, M.FONT.note, iw, COL.sub, M.ROLE.unlock, 'Left', 6)
    end

    -- ===== ⑦ 按钮（信息列底部固定锚点；三态只改填充/位移）=====
    local function hoverOrPress(id, action)
      local hit = false
      if o.focus ~= nil and (o.focus == id or o.focus == action) then hit = 'hover' end
      if o.hover ~= nil and (o.hover == id or o.hover == action) then hit = 'hover' end
      if o.press ~= nil and (o.press == id or o.press == action) then hit = 'press' end
      return hit
    end
    local function addButton(key, action, hitId, xc, yc, bw, bh, label, enabled, primary)
      local st = hoverOrPress(hitId, action)
      local dy = 0
      if enabled then
        if st == 'press' then dy = -3
        elseif st == 'hover' then dy = 2 end
      end
      local fill
      if primary then
        if not enabled then fill = M.mix(COL.card, COL.gray, 0.28)
        elseif st == 'press' then fill = M.mix(M.mix(COL.card, accent, 0.42), COL.ink, 0.14)
        elseif st == 'hover' then fill = M.mix(COL.card, accent, 0.56)
        else fill = M.mix(COL.card, accent, 0.42) end
      else
        if not enabled then fill = M.mix(COL.card, COL.gray, 0.18)
        elseif st == 'press' then fill = M.mix(COL.card, accent, 0.34)
        elseif st == 'hover' then fill = M.mix(COL.card, accent, 0.30)
        else fill = M.mix(COL.card, accent, 0.16) end
      end
      push(pill(key, xc, yc + dy, bw, bh, fill, M.ROLE.btn, 'btn.' .. key))
      local fs = primary and M.FONT.btn or (bh <= 48 and M.FONT.btn3 or M.FONT.btn2)
      local f = fontOf(fs)
      local wrapped = M.wrapText(label, f, px(bw - 20))
      local lines = select(2, wrapped:gsub('\n', '')) + 1
      local th = math.ceil(f * 1.45 + 6) * lines + 2
      local tn = mkText(key .. 'T', px(xc), px(yc + dy), px(bw - 16), wrapped, f,
        enabled and COL.ink or COL.dim, M.ROLE.btnText, 'btn.' .. key)
      tn.size = { px(bw - 16), th }
      nodes[#nodes + 1] = tn
      if enabled then
        local hw = math.max(M.HIT.MIN_W, bw + M.HIT.PAD_W)
        local hh = math.max(M.HIT.MIN_H, bh + M.HIT.PAD_H)
        addHit(key .. 'Hit', hitId, action, px(xc), px(yc), px(hw), px(hh))
      end
    end

    if isTimeout then
      addButton('guideBtnBack', 'back', 'guide.back', ix, LAY.btnPrimaryY, LAY.btnPrimaryW,
        LAY.btnPrimaryH, (model.kind == 'multi') and T.backMulti or T.backSingle, true, true)
    else
      local primaryLabel, primaryEnabled
      if model.kind == 'multi' then
        if model.pendingReady then
          primaryLabel, primaryEnabled = T.pendingReady, false
        elseif model.myReady then
          primaryLabel, primaryEnabled = T.cancelReady, model.canReady == true
        elseif not model.stepsDone then
          primaryLabel, primaryEnabled = T.lockedReady, false
        else
          primaryLabel, primaryEnabled = T.ready, model.canReady == true
        end
      else
        if model.stepsDone then
          primaryLabel, primaryEnabled = T.start, model.phase == 'free'
        else
          primaryLabel, primaryEnabled = T.lockedStart, false
        end
      end
      addButton('guideBtnPrimary', (model.kind == 'multi') and 'ready' or 'start',
        (model.kind == 'multi') and 'guide.ready' or 'guide.start',
        ix, LAY.btnPrimaryY, LAY.btnPrimaryW, LAY.btnPrimaryH, primaryLabel, primaryEnabled, true)
      -- row2：teach → 跳过教学（首次禁用「首次不可跳过」）；free → 重新学习
      if model.phase == 'teach' then
        local canSkip = model.canSkip == true
        addButton('guideBtnRow2', 'skip', 'guide.skip', ix, LAY.btnRow2Y, LAY.btnRow2W,
          LAY.btnRow2H, canSkip and T.skip or T.skipLocked, canSkip, false)
      else
        local canRelearn = model.canRelearn == true
        addButton('guideBtnRow2', 'relearn', 'guide.relearn', ix, LAY.btnRow2Y, LAY.btnRow2W,
          LAY.btnRow2H, T.relearn, canRelearn, false)
      end
      -- row3：重置练习 + 返回
      addButton('guideBtnReset', 'reset', 'guide.reset', ix - LAY.btnRow3Dx, LAY.btnRow3Y,
        LAY.btnRow3W, LAY.btnRow3H, T.reset, model.phase ~= 'timeout', false)
      addButton('guideBtnBack', 'back', 'guide.back', ix + LAY.btnRow3Dx, LAY.btnRow3Y,
        LAY.btnRow3W, LAY.btnRow3H, (model.kind == 'multi') and T.backMulti or T.backSingle, true, false)
    end

    -- ===== ⑧ 触屏按钮（移动端 / opts.pad）或 PC 键位提示 =====
    local padOn = (mobile or o.pad == true) and o.noPad ~= true
    if padOn then
      local order = M.PAD.order
      local totalW = 0
      for i = 1, #order do totalW = totalW + (M.PAD.w[order[i]] or 104) end
      totalW = totalW + LAY.padGap * (#order - 1)
      local cursorX = -totalW / 2
      local enabledMap = pv.enabled or {}
      for i = 1, #order do
        local a = order[i]
        local bw = M.PAD.w[a] or 104
        local xc = cursorX + bw / 2
        cursorX = cursorX + bw + LAY.padGap
        local enabled = (not isTimeout) and enabledMap[a] == true
        local st = enabled and hoverOrPress('guide.' .. a, a) or nil
        local fill
        if enabled then
          if st == 'press' then fill = M.mix(M.mix(COL.card, accent, 0.30), COL.ink, 0.14)
          elseif st == 'hover' then fill = M.mix(COL.card, accent, 0.40)
          else fill = M.mix(COL.card, accent, 0.26) end
        else
          fill = M.mix(COL.card, COL.gray, 0.24)
        end
        push(pill('guidePad' .. a, xc, LAY.padY, bw, LAY.padH, fill, M.ROLE.pad, 'pad.' .. a))
        local f = fontOf(M.FONT.pad)
        nodes[#nodes + 1] = mkText('guidePad' .. a .. 'T', px(xc), px(LAY.padY), px(bw - 12),
          T.pad[a] or a, f, enabled and COL.ink or COL.dim, M.ROLE.padText, 'pad.' .. a)
        if enabled then
          addHit('guideHitPad' .. a, 'guide.' .. a, a, px(xc), px(LAY.padY), px(bw + 8), px(LAY.padH + 10))
        end
      end
    else
      local keyStr
      if model.kind == 'single' then keyStr = T.keyHint.full
      elseif model.role == 'action' then keyStr = T.keyHint.action
      else keyStr = T.keyHint.rotate end
      local f = fontOf(M.FONT.keyHint)
      local wrapped = M.wrapText(keyStr, f, px(1100))
      local lines = select(2, wrapped:gsub('\n', '')) + 1
      local h = math.ceil(f * 1.45 + 6) * lines + 2
      local node = mkText('guideKeyHintT', 0, px(-400), px(1100), wrapped, f, COL.sub, M.ROLE.keyHint, 'keyHint')
      node.size = { px(1100), h }
      nodes[#nodes + 1] = node
    end

    return nodes, hits
  end

  -- 兼容别名：有些接线用 S.gate(model, o)
  S.gate = function(model, o) return S.screen(model, o) end

  -- ===== 静态检查 =====（预算 400；文字溢出 / 热区尺寸与重叠 / 重复 key / 红字白名单）=====
  S.lint = function(nodes, o)
    o = o or {}
    local W, H, mobile, k = readCanvas(o)
    local issues = {}
    local list = nodes or {}
    local function add(code, key, msg) issues[#issues + 1] = { code = code, key = key, msg = msg } end
    if #list > (o.budget or 400) then
      add('N_BUDGET', '-', string.format('节点数 %d > 预算 %d', #list, o.budget or 400))
    end
    local minW, minH = M.HIT.MIN_W * k, M.HIT.MIN_H * k
    local seen = {}
    local hits = {}
    for i = 1, #list do
      local n = list[i]
      local key = tostring(n.key or ('#' .. i))
      if seen[key] then add('N_DUP_KEY', key, 'key 重复') end
      seen[key] = true
      if n.text and n.text ~= '' then
        local font = n.font or 16
        local w = (n.size and n.size[1]) or 0
        local h = (n.size and n.size[2]) or 0
        local needH, best = M.textNeed(n.text, font, w)
        if w > 0 and best > w + 0.51 then
          add('N_TEXT_W', key, string.format('单行超宽：需 %.1f > 框宽 %.1f', best, w))
        end
        if h > 0 and needH > h + 0.01 then
          add('N_TEXT_H', key, string.format('文字框高不够：需 %.1f > %.1f', needH, h))
        end
      end
      if n.tpl == 'hit' then
        hits[#hits + 1] = n
        if n.hitId == nil or n.hitId == '' then add('N_HIT_ID', key, '热区缺 hitId') end
        if n.action == nil or n.action == '' then add('N_HIT_ACTION', key, '热区缺 action 字符串') end
        local sz = n.size or {}
        if (sz[1] or 0) + 0.01 < minW or (sz[2] or 0) + 0.01 < minH then
          add('N_HIT_SIZE', key, string.format('热区 %.1fx%.1f < 下限 %.1fx%.1f', sz[1] or 0, sz[2] or 0, minW, minH))
        end
      end
    end
    for i = 1, #hits do for j = i + 1, #hits do
      if M.overlap(hits[i], hits[j]) > 0 then
        add('N_HIT_OVERLAP', tostring(hits[i].key) .. ' x ' .. tostring(hits[j].key), '热区重叠')
      end
    end end
    return issues
  end

  return S
end

return M
