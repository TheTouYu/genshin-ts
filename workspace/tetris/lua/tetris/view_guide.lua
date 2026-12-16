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
  helpTitle = 33, helpHead = 24, helpStatus = 21, helpBody = 20, helpNote = 18, helpBtn = 24,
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
    left = { pc = '按 ← 左移', mobile = '点左三角，向左移动' },
    right = { pc = '按 → 右移', mobile = '点右三角，向右移动' },
    rot = { pc = '按 ↑ 旋转方块', mobile = '点「旋转」' },
    soft = { pc = '按 ↓ 加速下落', mobile = '点「加速」' },
    hard = { pc = '按空格直接落下', mobile = '点「直落」' },
    hold = { pc = '按 G 存取方块', mobile = '点「存取」' },
    skill1 = { pc = '按 Z 使用技能', mobile = '点「技能」' },
  },
  skillLabel = '技能效果', rulesLabel = '胜负规则',
  skill = {
    single = '练习满能量开局，可清底部 2 行。正式局按角色切换技能，纳西妲可让 AI 代打。',
    pvp = '满 40 点能量可清除底部 2 行，冷却 18 秒。练习初始满能量。',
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

-- 主动作按钮的小箭头：1.3s 一个「轻轻前移再回位」的周期；非法/非有限时间回到起点。
-- 只是视觉引导：不建热区、不改按钮与文字的几何，按压时箭头停在起点。
local ARROW_PERIOD = 1.3
M.arrowPhase = function(now)
  local t = tonumber(now)
  if not t or t ~= t or t == math.huge or t == -math.huge then return 0 end
  return 0.5 + 0.5 * math.sin((t / ARROW_PERIOD) * 2 * math.pi - math.pi / 2)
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
    -- 模式和职责正交：对抗也有多人共操，不能给行动手展示 1v1 / 按 Z。
    local duel = model.pvp and model.role == 'full' and (tonumber(model.readyTotal) or 0) <= 2
    local actionOnly = model.kind == 'multi' and model.role == 'action'
    local roleTitle = actionOnly and T.actionRole or (model.role == 'rotate' and T.rotateRole or T.fullRole)
    local modeLabel = model.kind == 'single' and T.singleMode or (duel and T.pvpMode
      or ((model.pvp and '对抗 · ' or '') .. roleTitle))
    local skillText = model.kind == 'single' and T.skill.single or (actionOnly and T.skill.coopAction
      or (model.role == 'full' and T.skill.pvp or T.skill.coop))
    local unlockText = model.unlocked and T.unlockUnlocked or (duel and T.unlockShared or T.unlockLocked)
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

    local function addHit(hitKey, hitId, action, x, y, w, h, padMode)
      local node = { key = hitKey, name = hitKey, layer = M.LAYER.hit, tpl = 'hit',
        pos = { x, y }, size = { w, h }, hitId = hitId, action = action, hitEnabled = true,
        container = true, layout = 'hit.' .. tostring(hitId) }
      local on = {}
      if o.onHover then
        on.CursorEnter = function() o.onHover(hitId, true) end
        on.CursorExit = function() o.onHover(hitId, false) end
      end
      if padMode then
        -- 触屏游戏键走按下/抬起协议（与长按连发一致）；有 onPadPress 时不再由 click 二次派发。
        on.CursorDown = function()
          if o.onPress then o.onPress(hitId, true) end
          if o.onPadPress then o.onPadPress(action, true) end
        end
        on.CursorUp = function()
          if o.onPress then o.onPress(hitId, false) end
          if o.onPadPress then o.onPadPress(action, false) end
        end
        on.CursorExit = function()
          if o.onHover then o.onHover(hitId, false) end
          on.CursorUp()
        end
        if not o.onPadPress and (o.onAction or o.onActivate) then
          on.CursorClick = function()
            if o.onAction then o.onAction(action)
            elseif o.onActivate then o.onActivate(hitId, action) end
          end
        end
      else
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
      end
      local kinds = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
      local cursor = {}
      for i = 1, #kinds do if on[kinds[i]] then cursor[#cursor + 1] = kinds[i] end end
      if #cursor > 0 then node.cursor = cursor node.on = on end
      nodes[#nodes + 1] = node
      hits[#hits + 1] = { key = hitKey, hitId = hitId, action = action,
        pos = { x, y }, size = { w, h }, enabled = true }
    end

    -- ===== 练习特效（与正式局共用 view_fx）：棋盘组轻抖 + clear/collide/aura =====
    local function appendFx(baseCx, baseCy, pitch, cellPx, shakeX, shakeY)
      local FXV = o.viewFx
      local effList = type(o.effects) == 'table' and o.effects or {}
      if not FXV or #effList == 0 then return end
      local bx0, by0 = baseCx + shakeX, baseCy + shakeY
      local board = { cx = bx0, cy = by0, cols = COLS, rows = ROWS, pitch = pitch, cell = cellPx }
      for i = 1, #effList do
        local e = effList[i]
        if type(e) == 'table' and e.kind ~= 'shake' then
          local key = tostring(e.key or ('guide' .. i)):gsub('[^%w_]', '_')
          local kp = 'fx_' .. key .. '_' .. i .. '_'
          local nodesE = nil
          if e.kind == 'clear' then
            local rows0 = {}
            for j = 1, #(e.rows or {}) do
              local r1 = math.floor(tonumber(e.rows[j]) or 0)
              if r1 >= 1 then rows0[#rows0 + 1] = r1 - 1 end
            end
            nodesE = FXV.clear { board = board, rows = rows0, t = tonumber(e.t) or 0,
              dur = e.dur, peak = e.peak, keyPrefix = kp }
          elseif e.kind == 'collide' then
            local cells0 = {}
            for j = 1, #(e.cells or {}) do
              local c = e.cells[j]
              local c1 = tonumber(c.col or c[1]) or 0
              local r1 = tonumber(c.row or c[2]) or 0
              if c1 >= 1 and r1 >= 1 then cells0[#cells0 + 1] = { c1 - 1, r1 - 1 } end
            end
            nodesE = FXV.collide { board = board, cells = cells0, t = tonumber(e.t) or 0,
              dur = e.dur, peak = e.peak, keyPrefix = kp }
          elseif e.kind == 'aura' then
            local x, y, R = tonumber(e.x), tonumber(e.y), tonumber(e.R)
            if x == nil or y == nil then
              local pc = pv.piece
              if pc and pc.cells and #pc.cells > 0 then
                local sx2, sy2, n2 = 0, 0, 0
                for j = 1, #pc.cells do
                  local cc = pc.cells[j]
                  local c2 = (tonumber(pc.x) or 1) + cc[2] - 1
                  local r2 = (tonumber(pc.y) or 1) + cc[1] - 1
                  sx2 = sx2 + bx0 + (c2 - 1 - (COLS - 1) / 2) * pitch
                  sy2 = sy2 + by0 + ((ROWS - 1) / 2 - (r2 - 1)) * pitch
                  n2 = n2 + 1
                end
                if n2 > 0 then x, y = sx2 / n2, sy2 / n2 end
              end
              if x == nil or y == nil then x, y = bx0, by0 end
            end
            if R == nil then R = math.max(54 * k, math.min(110 * k, 0.36 * COLS * pitch)) end
            nodesE = FXV.aura { x = x, y = y, R = R, t = tonumber(e.t) or 0,
              dur = e.dur, peak = e.peak, keyPrefix = kp }
          end
          if nodesE then
            for j = 1, #nodesE do
              local n = nodesE[j]
              n.role = 'fx'
              n.layout = 'fx'
              nodes[#nodes + 1] = n
            end
          end
        end
      end
    end

    -- ===== 技能详情（帮助浮层）：完整说明由模型中的真实数值生成 =====
    if model.helpOpen then
      local Wd, Hd = W / k, H / k
      local cw = math.min(1180, Wd - 32)
      local ch = math.min(760, Hd - 28)
      nodes[#nodes + 1] = { key = 'guideBg', name = 'guideBg', layer = M.LAYER.bg, tpl = 'cell',
        pos = { 0, 0 }, size = { W, H }, color = wall, image = { s = 'rect' },
        role = M.ROLE.bg, layout = 'bg', container = true }
      push(rrect('guideHelpPanel', 0, 0, cw, ch, M.mix(COL.card, accent, 0.05), 'panel', 'panel'))
      local sk = model.skill or {}
      local maxE = math.floor(tonumber(sk.energyMax or sk.max) or 40)
      local energy = math.floor(tonumber(sk.energy) or 0)
      local cost = math.floor(tonumber(sk.cost) or 40)
      local cdTotal = tonumber(sk.cdTotal) or 18
      local cdNow = tonumber(sk.cd) or 0
      local dur = tonumber(sk.dur) or 10
      local rem = math.floor(tonumber(sk.removeRows) or 2)
      local gainLock = math.floor(tonumber(sk.lock) or 1)
      local gainLine = math.floor(tonumber(sk.line) or 12)
      local gainExtra = math.floor(tonumber(sk.extra) or 10)
      local roleTxt = (model.kind == 'multi') and (T[model.role == 'action' and 'actionRole' or (model.role == 'rotate' and 'rotateRole' or 'fullRole')] or T.fullRole) or T.fullRole
      local tf = fontOf(M.FONT.helpTitle)
      local cursor = ch / 2 - 80
      local function putHelp(key, str, designFont, color, role, gap)
        local f = fontOf(designFont)
        local w = px(cw - 100)
        local wrapped = M.wrapText(str, f, w)
        local lines = select(2, wrapped:gsub('\n', '')) + 1
        -- 紧凑但仍留约 1.5 倍行距；详情新增“练习/正式”两套充能口径后，
        -- 原 +6 的额外留白会让 16:9 底行压到返回练习按钮。
        local h = math.ceil(f * 1.38 + 4) * lines + 2
        nodes[#nodes + 1] = mkText(key, 0, px(cursor) - h / 2, w, wrapped, f, color, role, 'help.body', 'Left')
        cursor = cursor - h / k - (gap or 6)
      end
      -- 帮助只讲玩家能直接感知的结果；练习与正式局的充能口径不同，
      -- 分别取 model.skill（core_guide.SKILL）与 formal（skills.NUM）的真实数值。
      local F = sk.formal
      local pLine, pExtra, pLock = gainLine, gainExtra, gainLock
      local fmax, fl, fp, flk, ftet = maxE, pLine, pExtra, pLock, 0
      if type(F) == 'table' and type(F.CHARGE) == 'table' and type(F.CHARGE.GAIN) == 'table' then
        local fg = F.CHARGE.GAIN
        fmax = math.floor(tonumber(F.CHARGE.MAX) or fmax)
        fl = math.floor(tonumber(fg.line) or fl)
        fp = math.floor(tonumber(fg.perExtra) or fp)
        flk = math.floor(tonumber(fg.lock) or flk)
        ftet = math.floor(tonumber(fg.tetris) or 0)
      end
      local durMax = tonumber(F and F.NAHIDA and F.NAHIDA.TAKE_DUR and F.NAHIDA.TAKE_DUR[#F.NAHIDA.TAKE_DUR]) or dur
      if durMax < dur then durMax = dur end
      local durMin = tonumber(F and F.NAHIDA and F.NAHIDA.TAKE_DUR and F.NAHIDA.TAKE_DUR[1]) or dur
      if durMin > durMax then durMin = durMax end
      local perLv = 0
      if model.kind == 'multi' then
        perLv = tonumber(F and F.NAHIDA and F.NAHIDA.DUR_PER_LV) or 0
      else
        perLv = tonumber(F and F.META and F.META.AI_DUR_PER_LV) or 0
      end
      local function numStr(v)
        v = tonumber(v) or 0
        local r = math.floor(v + 0.5)
        if math.abs(v - r) < 0.005 then return tostring(r) end
        local s = string.format('%.2f', v)
        s = s:gsub('0+$', '')
        s = s:gsub('%.$', '')
        return s
      end
      local perLvTxt = (perLv > 0) and ('，每级额外 +' .. numStr(perLv) .. ' 秒') or ''
      local durRangeTxt = (durMin == durMax) and numStr(durMax) or (numStr(durMin) .. '–' .. numStr(durMax))
      local roleWord = (model.kind == 'single') and '单机练习' or tostring(roleTxt)
      local titleText = '技能详情 · 纳西妲 Q · ' .. tostring(roleWord)
      nodes[#nodes + 1] = mkText('guideHelpTitleT', 0, px(ch / 2 - 38), px(cw - 60), titleText, tf,
        COL.ink, M.ROLE.title, 'help.title')
      local releaseTxt
      if model.spectator then
        releaseTxt = '你正在观战：不能操作，也不能释放技能。'
      elseif model.kind == 'single' then
        releaseTxt = string.format('练习盘全部按键可用；能量满 %d 点且冷却结束时，点「技能」（PC 按 Z）模拟清底。单机正式局可选不同角色；纳西妲的 Q 由 AI「智慧代打」，并非由你全控。', maxE)
      elseif model.role == 'action' then
        releaseTxt = '你是行动手：常态可以用移动、加速、直落，不能旋转、存取或释放技能；技能由旋转手发动。技能期间双方全控，你也能使用全部操作。'
      elseif model.role == 'rotate' then
        releaseTxt = string.format('你是旋转手：常态可以用旋转、存取和技能。能量满 %d 点且冷却结束时，点「技能」（PC 按 Z）释放。技能期间双方全控，你也能移动、加速、直落。', maxE)
      else
        releaseTxt = string.format('你们这一组由你全控：移动、旋转、加速、直落、存取和技能都可以用。能量满 %d 点且冷却结束时，点「技能」（PC 按 Z）释放。', maxE)
      end
      local roleLead = (model.kind == 'single') and '当前是单机练习' or ('你现在是' .. tostring(roleWord))
      putHelp('guideHelpRoleT', roleLead .. ' · 能量 ' .. energy .. ' / ' .. maxE ..
        ' · 冷却 ' .. string.format('%.1f', math.max(0, cdNow)) .. ' 秒',
        M.FONT.helpStatus, COL.goldDeep, M.ROLE.infoLabel, 3)
      putHelp('guideHelpChargeHeadT', '怎么充能', M.FONT.helpHead, COL.goldDeep, M.ROLE.infoLabel, 2)
      -- 练习盘与正式局读各自真实表；单机正式局是纳西妲 AI 代打，不是多人共享能量。
      local p2Raw = pLock + pLine * 2 + pExtra
      local p3Raw = pLock + pLine * 3 + pExtra
      local p4Raw = pLock + pLine * 4 + pExtra
      local pDoubleTxt, pHi
      if p2Raw >= maxE then
        pDoubleTxt = string.format('双消直接充满 %d', maxE)
        pHi = nil
      else
        pDoubleTxt = string.format('双消额外 +%d（共 %d）', pExtra, p2Raw)
        if p3Raw >= maxE then
          pHi = string.format('三消及以上直接充满 %d', maxE)
        else
          pHi = string.format('三消 +%d、四消 +%d；单次最多 %d 点',
            math.min(maxE, p3Raw), math.min(maxE, p4Raw), maxE)
        end
      end
      local practiceChargeTxt = string.format('练习盘：落块 +%d、每行 +%d；%s%s。',
        pLock, pLine, pDoubleTxt, pHi and ('；' .. pHi) or '')
      local f2Raw = flk + fl * 2 + fp
      local f3Raw = flk + fl * 3 + fp * 2
      local f4Raw = flk + fl * 4 + fp * 3 + ftet
      local fDoubleTxt, fHi
      if f2Raw >= fmax then
        fDoubleTxt = string.format('双消直接充满 %d', fmax)
        fHi = nil
      else
        fDoubleTxt = string.format('双消 +%d', f2Raw)
        if f3Raw >= fmax then
          fHi = string.format('三消及以上直接充满 %d', fmax)
        elseif f4Raw >= fmax then
          fHi = string.format('三消 +%d、四消直接充满 %d', f3Raw, fmax)
        else
          fHi = string.format('三消 +%d、四消 +%d；单次最多 %d 点', f3Raw, f4Raw, fmax)
        end
      end
      local formalPrefix = (model.kind == 'single') and '单机正式局（纳西妲）' or '多人正式局'
      local formalChargeTxt = string.format('%s：落块 +%d、每行 +%d；同次第 2 行起每多一行额外 +%d，四消再 +%d；\n%s%s。',
        formalPrefix, flk, fl, fp, ftet, fDoubleTxt, fHi and ('；' .. fHi) or '')
      local energyTail
      if model.kind == 'single' then
        energyTail = string.format('纳西妲能量最高 %d 点；其他角色各有独立技能和充能。', fmax)
      else
        energyTail = string.format('共享能量最高 %d 点；本组落块和消行充能，别组不计。', fmax)
      end
      putHelp('guideHelpChargeT', practiceChargeTxt .. '\n' .. formalChargeTxt .. '\n' .. energyTail,
        M.FONT.helpBody, COL.sub, M.ROLE.skill, 4)
      putHelp('guideHelpEffectHeadT', '技能效果', M.FONT.helpHead, COL.goldDeep, M.ROLE.infoLabel, 2)
      local effectTxt
      if model.kind == 'single' then
        effectTxt = string.format('练习盘：点技能会模拟清除底部 %d 行有方块的行，并进入 %s 秒技能演示，不送行。\n单机正式局：纳西妲 Q 是「智慧代打」，由 AI 接手约 %s 秒%s，不是直接清底，也不是由你全控；按任意键可提前交还。',
          rem, numStr(dur), durRangeTxt, perLvTxt)
      else
        effectTxt = string.format('多人正式局：双方全控基础约 %s 秒%s；释放立刻清除底部 %d 行有方块的行（不足 %d 行则清实际行数）。全控时移动、旋转、加速、直落、存取全部按键可用。全控期间本组每次消行额外送对手 1 行垃圾（合作给AI、对抗给对方）；练习盘同样清底 %d 行、全控 %s 秒，但不送行。',
          durRangeTxt, perLvTxt, rem, rem, rem, numStr(dur))
      end
      putHelp('guideHelpEffectT', effectTxt, M.FONT.helpBody, COL.sub, M.ROLE.skill, 5)
      putHelp('guideHelpReleaseHeadT', '使用权限', M.FONT.helpHead, COL.goldDeep, M.ROLE.infoLabel, 2)
      putHelp('guideHelpReleaseT', releaseTxt, M.FONT.helpBody, COL.sub, M.ROLE.skill, 5)
      putHelp('guideHelpCostHeadT', '消耗与冷却', M.FONT.helpHead, COL.goldDeep, M.ROLE.infoLabel, 2)
      putHelp('guideHelpCostT', string.format('你每次释放消耗 %d 点能量，随后进入 %d 秒冷却；再次释放需要冷却结束，并重新充满 %d 点。',
        cost, cdTotal, cost), M.FONT.helpBody, COL.sub, M.ROLE.skill, 2)
      putHelp('guideHelpPracticeT', string.format('练习盘初始就是 %d 点满能量，不自动回复，也不随准备倒计时流失；不计分、不自动下落，也不计入正式解锁。',
        maxE), M.FONT.helpNote, COL.dim, M.ROLE.unlock, 0)
      local by = -ch / 2 + 38
      push(pill('guideBtnHelpClose', 0, by, 300, 56, M.mix(COL.card, accent, 0.42), M.ROLE.btn, 'btn.helpClose'))
      nodes[#nodes + 1] = mkText('guideBtnHelpCloseT', 0, px(by), px(284), '返回练习', fontOf(M.FONT.helpBtn),
        COL.ink, M.ROLE.btnText, 'btn.helpClose')
      addHit('guideBtnHelpCloseHit', 'guide.helpClose', 'helpClose', px(0), px(by),
        px(math.max(M.HIT.MIN_W, 300 + M.HIT.PAD_W)), px(math.max(M.HIT.MIN_H, 56 + M.HIT.PAD_H)))
      return nodes, hits
    end

    -- ===== 练习手机屏：与单机和实战共享拇指簇（8 槽 + 技能键）=====
    local padOn = (mobile or o.pad == true) and o.noPad ~= true
    if padOn then
      local function mhover(id, action)
        local hit = false
        if o.focus ~= nil and (o.focus == id or o.focus == action) then hit = 'hover' end
        if o.hover ~= nil and (o.hover == id or o.hover == action) then hit = 'hover' end
        if o.press ~= nil and (o.press == id or o.press == action) then hit = 'press' end
        return hit
      end
      local slots, ps = cfg.mobileThumbSlots(W, H)
      local halfW, halfH = W / 2, H / 2
      local allowed = pv.enabled or {}
      local padTop = -1e9
      for i = 1, #slots do
        local sl = slots[i]
        if sl.y + sl.h / 2 > padTop then padTop = sl.y + sl.h / 2 end
      end
      local titleFont = fontOf(M.FONT.title)
      local titleY = halfH - math.max(28 * ps, 42 * k)
      local subFont = fontOf(M.FONT.sub)
      local subY = titleY - math.max(24 * ps, 32 * k)
      local phaseLabel = (phase == 'teach') and T.teachSuffix or ((phase == 'timeout') and T.timeoutSuffix or T.freeSuffix)
      local titleStr = modeLabel .. ' · ' .. phaseLabel
      nodes[#nodes + 1] = { key = 'guideBg', name = 'guideBg', layer = M.LAYER.bg, tpl = 'cell',
        pos = { 0, 0 }, size = { W, H }, color = wall, image = { s = 'rect' },
        role = M.ROLE.bg, layout = 'bg', container = true }
      nodes[#nodes + 1] = mkText('guideTitleT', 0, titleY, W - 24 * k, titleStr, titleFont,
        COL.ink, M.ROLE.title, 'title')
      if not isTimeout then
        nodes[#nodes + 1] = mkText('guideSubT', 0, subY, W - 24 * k, T.subtitle, subFont,
          COL.sub, M.ROLE.subtitle, 'subtitle')
      end
      -- 棋盘：夹在标题与触屏簇之间；左右信息卡止于簇顶，不压游戏键。
      local boardTop = subY - subFont * 1.45 - 8 * k
      local boardBottom = padTop + math.max(8 * k, 10 * ps)
      local boardAvail = math.max(120 * ps, boardTop - boardBottom)
      local pitch = math.min(26 * k, boardAvail / ROWS)
      local cellPx = math.max(6, pitch - 1.7)
      local bx, by = 0, (boardTop + boardBottom) / 2
      local halfBW, halfBH = COLS * pitch / 2, ROWS * pitch / 2
      local sdx, sdy = 0, 0
      if type(o.viewFx) == 'table' and type(o.effects) == 'table' then
        for i = 1, #o.effects do
          local e = o.effects[i]
          if type(e) == 'table' and e.kind == 'shake' then
            local dx, dy = o.viewFx.shake { t = tonumber(e.t) or 0, amp = e.amp, dur = e.dur }
            sdx, sdy = sdx + (tonumber(dx) or 0), sdy + (tonumber(dy) or 0)
          end
        end
      end
      bx, by = bx + sdx, by + sdy
      nodes[#nodes + 1] = mkShape('guideBoardPlate', bx, by, COLS * pitch + 8, ROWS * pitch + 8,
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
          local dx = bx + (c - (COLS + 1) / 2) * pitch
          local dy = by + ((ROWS + 1) / 2 - r) * pitch
          nodes[#nodes + 1] = mkShape('guideCell' .. idx, dx, dy, cellPx, cellPx, color, 'rect', M.ROLE.cell, 'board')
        end
      end
      nodes[#nodes + 1] = mkShape('guideFrame1', bx - halfBW - 1, by, 3 * k, ROWS * pitch + 8, frameC, 'rect', M.ROLE.frame, 'frame', true)
      nodes[#nodes + 1] = mkShape('guideFrame2', bx + halfBW + 1, by, 3 * k, ROWS * pitch + 8, frameC, 'rect', M.ROLE.frame, 'frame', true)
      nodes[#nodes + 1] = mkShape('guideFrame3', bx, by + halfBH + 1, COLS * pitch + 8, 3 * k, frameC, 'rect', M.ROLE.frame, 'frame', true)
      nodes[#nodes + 1] = mkShape('guideFrame4', bx, by - halfBH - 1, COLS * pitch + 8, 3 * k, frameC, 'rect', M.ROLE.frame, 'frame', true)

      local panelW = math.min(halfW - halfBW - 24 * k, 520 * k)
      local panelGap = 12 * k
      local panelTop, panelBottom = boardTop, boardBottom
      local lcx = -(halfBW + panelGap + panelW / 2)
      local rcx = halfBW + panelGap + panelW / 2
      local function panel(key, cx)
        push(rrect(key, cx / k, (panelTop + panelBottom) / 2 / k, panelW / k, (panelTop - panelBottom) / k,
          M.mix(COL.card, accent, 0.06), 'panel', 'panel'))
      end
      if not isTimeout then panel('guideStepsPanel', lcx) end
      panel('guideInfoPanel', rcx)

      -- 左列（教学中）：清单 + 当前提示；底部保留存取/下一块预览
      local lbot = panelBottom + 8 * k
      if not isTimeout then
        local lc = lcx
        local stFont = fontOf(M.FONT.stepsTitle)
        nodes[#nodes + 1] = mkText('guideStepsTitleT', lc, panelTop - 26 * k, panelW - 20 * k, T.stepsTitle,
          stFont, COL.ink, M.ROLE.stepsTitle, 'stepsTitle')
        local rowTop = panelTop - 62 * k
        local rowGap = math.min(30 * k, (panelTop - panelBottom - 170 * k) / 7)
        if rowGap < 19 * k then rowGap = 19 * k end
        for i = 1, #steps do
          local y = rowTop - (i - 1) * rowGap
          local done = i <= completed
          local cur = (phase == 'teach') and (i == current)
          if cur then
            nodes[#nodes + 1] = mkShape('guideStepBand' .. i, lc, y, panelW - 18 * k, rowGap + 2 * k,
              M.mix(COL.card, accent, 0.20), 'rect', M.ROLE.stepBand, 'stepBand', true)
          end
          local a = steps[i]
          local t = T.step[a]
          local label = t and (device == 'mobile' and t.mobile or t.pc) or tostring(a)
          local f = fontOf(M.FONT.step)
          local color = (done or cur) and COL.ink or COL.sub
          nodes[#nodes + 1] = mkText('guideStep' .. i .. 'T', lc, y, panelW - 22 * k,
            (done and T.markDone or T.markTodo) .. ' ' .. label, f, color, M.ROLE.step, 'stepRow', 'Left')
        end
        local pcY = rowTop - #steps * rowGap + rowGap * 0.1
        local promptStr
        if model.stepsDone then promptStr = (model.kind == 'multi') and T.doneMulti or T.doneSingle
        elseif model.nextAction and T.step[model.nextAction] then
          local t = T.step[model.nextAction]
          promptStr = (device == 'mobile' and t.mobile or t.pc) or tostring(model.nextAction)
        else promptStr = '' end
        if promptStr ~= '' then
          local pf = fontOf(M.FONT.prompt)
          local pw = M.wrapText(promptStr, pf, panelW - 28 * k)
          local pl = select(2, pw:gsub('\n', '')) + 1
          local ph = math.ceil(pf * 1.45 + 6) * pl + 2
          if pcY - ph / 2 < lbot + 78 * k then pcY = lbot + 78 * k + ph / 2 end
          nodes[#nodes + 1] = mkText('guidePromptT', lc, pcY, panelW - 22 * k, pw, pf,
            COL.ink, M.ROLE.prompt, 'prompt')
        end
        -- hold / next 小预览：同一行并排，标签在上，格子在盒内。
        local function mini(prefix, labelStr, mx, my, cells, n, color, emptyKey)
          nodes[#nodes + 1] = mkText(prefix .. 'LabelT', mx, my + 42 * k, 94 * k, labelStr,
            fontOf(M.FONT.mini), COL.sub, M.ROLE.hold, 'mini.' .. prefix)
          nodes[#nodes + 1] = mkShape(prefix .. 'Box', mx, my, 68 * k, 68 * k,
            M.mix(COL.panel, COL.card, 0.55), 'rect', M.ROLE.mini, 'mini.' .. prefix, true)
          if not cells or #cells == 0 then
            nodes[#nodes + 1] = mkText(emptyKey, mx, my, 58 * k, T.empty, fontOf(M.FONT.mini), COL.dim,
              M.ROLE.mini, 'mini.' .. prefix)
            return
          end
          local cs, cp = 10 * k, 11 * k
          for i = 1, #cells do
            local rr, cc = cells[i][1], cells[i][2]
            nodes[#nodes + 1] = mkShape(prefix .. 'C' .. i, mx + (cc - (n + 1) / 2) * cp,
              my + ((n + 1) / 2 - rr) * cp, cs, cs, color or COL.gray, 'rect', M.ROLE.mini, 'mini.' .. prefix)
          end
        end
        mini('guideHold', T.hold, lc - 62 * k, lbot + 34 * k, pv.holdCells, pv.holdN or 0, pv.holdColor, 'guideHoldEmptyT')
        mini('guideNext', T.next, lc + 62 * k, lbot + 34 * k, pv.nextCells, pv.nextN or 0, pv.nextColor, 'guideNextEmptyT')
      end

      -- 右列：倒计时/状态/能量/技能短说明/规则/解锁（动态堆叠不重叠）
      local rw = panelW - 28 * k
      local rc = panelTop - 16 * k
      local function putM(key, str, designFont, color, role, gap, wOver, align, fontAbs)
        local f = fontAbs or fontOf(designFont)
        local w = wOver or rw
        local wrapped = M.wrapText(str, f, w)
        local lines = select(2, wrapped:gsub('\n', '')) + 1
        local h = math.ceil(f * 1.45 + 6) * lines + 2
        nodes[#nodes + 1] = mkText(key, rcx, rc - h / 2, w, wrapped, f, color, role, 'info', align or 'Middle')
        rc = rc - h - (gap or 5 * k)
        return h
      end
      local warn = model.warnLevel or 'normal'
      if isTimeout then
        putM('guideTimerT', T.timeoutTitle, M.FONT.timeout, COL.red, M.ROLE.timer, 4 * k)
        local total = math.floor(tonumber(model.totalSeconds) or 60)
        putM('guideTimerSubT', string.format(T.timeoutBody, total), M.FONT.timeoutBody, COL.red, M.ROLE.timer, 8 * k)
      elseif model.kind == 'multi' and (tonumber(model.totalSeconds) or 0) > 0 then
        local left = math.floor(tonumber(model.countdown) or 0)
        local total = math.floor(tonumber(model.totalSeconds) or 60)
        if warn == 'last' then
          putM('guideTimerT', string.format(T.last, left), M.FONT.timerLast, COL.red, M.ROLE.timer, 5 * k)
        else
          local fdesign = (warn == 'red') and M.FONT.timerRed or ((warn == 'orange') and M.FONT.timerOrange or M.FONT.timer)
          local color = (warn == 'red') and COL.red or ((warn == 'orange') and COL.orange or COL.ink)
          putM('guideTimerT', string.format(T.timer, left, total), fdesign, color, M.ROLE.timer, 5 * k)
        end
      else
        putM('guideTimerT', T.singleTimer, 21, COL.ink, M.ROLE.timer, 5 * k)
      end
      if not isTimeout then
        local pillText, pillColor
        if model.kind == 'multi' then
          pillText = string.format(T.status, math.floor(tonumber(model.readyCount) or 0), math.floor(tonumber(model.readyTotal) or 0))
          local allReady = (tonumber(model.readyTotal) or 0) > 0 and (tonumber(model.readyCount) or 0) >= (tonumber(model.readyTotal) or 0)
          pillColor = allReady and M.mix(COL.card, COL.green, 0.42) or M.mix(COL.card, accent, 0.26)
        elseif model.unlocked then
          pillText, pillColor = T.unlockedPill, M.mix(COL.card, COL.green, 0.38)
        else
          pillText, pillColor = T.lockedPill, M.mix(COL.card, COL.gold, 0.40)
        end
        local pgh = 32 * k
        local pgy = rc - pgh / 2
        push(pill('guideStatusPill', rcx / k, pgy / k, math.min(230 * k, rw) / k, pgh / k, pillColor, M.ROLE.pill, 'pill.status'))
        nodes[#nodes + 1] = mkText('guideStatusT', rcx, pgy, math.min(230 * k, rw) - 14 * k, pillText,
          fontOf(M.FONT.pill), COL.ink, M.ROLE.pill, 'pill.status')
        rc = rc - pgh - 7 * k
        if model.kind == 'multi' and model.waitingText and model.waitingText ~= '' then
          putM('guideWaitingT', model.waitingText, M.FONT.info, COL.sub, M.ROLE.info, 4 * k)
        end
        local energy = math.floor(tonumber(model.skill and model.skill.energy) or 0)
        local energyMax = math.floor(tonumber(model.skill and model.skill.energyMax) or tonumber(model.skill and model.skill.max) or 40)
        local cost = math.floor(tonumber(model.skill and model.skill.cost) or 40)
        local barW = math.min(rw, 260 * k)
        local barH = math.max(6, 10 * k)
        nodes[#nodes + 1] = mkText('guideEnergyT', rcx - (rw - barW) / 2, rc - 9 * k, barW, string.format(T.energy, energy, energyMax),
          fontOf(M.FONT.energy), COL.sub, M.ROLE.energy, 'energy', 'Left')
        rc = rc - 22 * k
        nodes[#nodes + 1] = mkShape('guideEnergyBg', rcx, rc, barW, barH, M.mix(COL.panel, COL.dim, 0.25), 'rect', M.ROLE.energyBar, 'energyBar', true)
        local ratio = energyMax > 0 and energy / energyMax or 0
        if ratio < 0 then ratio = 0 elseif ratio > 1 then ratio = 1 end
        if ratio > 0.001 then
          local fw = math.max(2, barW * ratio)
          nodes[#nodes + 1] = mkShape('guideEnergyFill', rcx - barW / 2 + fw / 2, rc, fw, barH,
            (energy >= cost) and COL.green or COL.gold, 'rect', M.ROLE.energyBar, 'energyBar', true)
        end
        rc = rc - barH / 2 - 7 * k
        local sk = model.skill or {}
        local skillStr, skillColor
        if sk.active then
          skillStr = string.format(T.skillActive, math.max(0, math.ceil(tonumber(sk.left) or 0)))
          skillColor = COL.goldDeep
        elseif (tonumber(sk.cdCeil) or 0) > 0 then
          skillStr = string.format(T.skillCd, math.floor(tonumber(sk.cdCeil) or 0))
          skillColor = COL.sub
        elseif energy >= cost then
          skillStr, skillColor = T.skillReady, COL.goldDeep
        else
          skillStr, skillColor = T.skillNoEnergy, COL.sub
        end
        if actionOnly then skillStr, skillColor = '由旋转手释放', COL.sub end
        putM('guideSkillStateT', skillStr, M.FONT.energy, skillColor, M.ROLE.skillState, 4 * k)
        putM('guideSkillT', skillText, M.FONT.info, COL.sub, M.ROLE.skill, 6 * k)
        putM('guideRulesLabelT', T.rulesLabel, M.FONT.infoLabel, COL.goldDeep, M.ROLE.infoLabel, 1 * k, rw, 'Left')
        local ruleText
        if model.kind == 'single' then ruleText = (model.mode == 'ai-battle') and T.rules.aiBattle or T.rules.casual
        elseif model.pvp then ruleText = T.rules.pvp else ruleText = T.rules.coop end
        putM('guideRulesT', ruleText, M.FONT.info, COL.sub, M.ROLE.rules, 5 * k, rw, 'Left')
        -- 小屏优先保留可读性；必要时压缩解锁说明到剩余空间。
        if rc - lbot < 46 * k then unlockText = model.unlocked and '已长期解锁，可跳过教学。' or '完成一局正式对局后长期解锁。' end
        putM('guideUnlockT', unlockText, M.FONT.note, COL.sub, M.ROLE.unlock, 0, rw, 'Left')
      end

      -- 中下按钮：成品/练习键位于双手拇指簇之间，不遮挡棋盘与技能键。
      local negR, posL = -halfW, halfW
      for i = 1, #slots do
        local sl = slots[i]
        if sl.x < 0 then negR = math.max(negR, sl.x + sl.w / 2)
        elseif sl.x > 0 and sl.x - sl.w / 2 < posL then posL = sl.x - sl.w / 2 end
      end
      local gapW = posL - negR
      local areaTop = boardBottom - 5 * k
      local areaBot = -halfH + 8 * k
      local function mbutton(key, action, hitId, xc, yc, bw, bh, label, enabled, primary, hitMaxW, noArrow)
        local st = (enabled and mhover(hitId, action)) or nil
        local dy = 0
        if enabled then if st == 'press' then dy = -2 * k elseif st == 'hover' then dy = 1.5 * k end end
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
        push(pill(key, xc / k, (yc + dy) / k, bw / k, bh / k, fill, M.ROLE.btn, 'btn.' .. key))
        local f = math.max(13, math.floor((primary and M.FONT.btn or M.FONT.btn3) * k + 0.5))
        nodes[#nodes + 1] = mkText(key .. 'T', xc, yc + dy, bw - 10 * k, label, f,
          enabled and COL.ink or COL.dim, M.ROLE.btnText, 'btn.' .. key)
        -- 主动作小箭头（像素坐标）：与 PC 同一节奏；仅启用中的主按钮，留白不足不画。
        if enabled and primary and not noArrow then
          local p = M.arrowPhase(o.now)
          if st == 'press' then p = 0 end
          local _, tw = M.textNeed(label, f, bw - 10 * k)
          local aw = math.floor(f * 0.52 + 0.5)
          if aw < 5 then aw = 5 end
          local ah = math.floor(aw * 1.15 + 0.5)
          local rr = math.floor(f * 0.45 + 0.5)
          if rr < 7 then rr = 7 end
          local right = xc + bw / 2 - rr
          local left = right - aw
          local textRight = xc + tw / 2
          local gapMin = math.max(4, math.floor(f * 0.28 + 0.5))
          if left >= textRight + gapMin then
            local slide = math.max(2, aw * 0.45)
            local an = mkShape(key .. 'Arrow', left + aw / 2 + p * slide, yc + dy, aw, ah,
              M.mix(COL.ink, COL.goldDeep, 0.10 + 0.30 * p), 'triangle', 'btnArrow', 'btn.' .. key)
            an.rot = -90
            an.motion = 'ctaArrow'
            nodes[#nodes + 1] = an
          end
        end
        if enabled then
          local hw = math.max(M.HIT.MIN_W * k, bw + M.HIT.PAD_W * k)
          if hitMaxW and hw > hitMaxW then hw = hitMaxW end
          local hh = math.max(M.HIT.MIN_H * k, bh + M.HIT.PAD_H * k)
          addHit(key .. 'Hit', hitId, action, xc, yc, hw, hh)
        end
      end
      if isTimeout then
        mbutton('guideBtnBack', 'back', 'guide.back', 0, areaTop - 38 * k, math.min(250 * k, gapW - 24 * k),
          58 * k, (model.kind == 'multi') and T.backMulti or T.backSingle, true, true)
      else
        local primaryLabel, primaryEnabled
        if model.kind == 'multi' then
          if model.pendingReady then primaryLabel, primaryEnabled = T.pendingReady, false
          elseif model.myReady then primaryLabel, primaryEnabled = T.cancelReady, model.canReady == true
          elseif not model.stepsDone then primaryLabel, primaryEnabled = T.lockedReady, false
          else primaryLabel, primaryEnabled = T.ready, model.canReady == true end
        else
          if model.stepsDone then primaryLabel, primaryEnabled = T.start, model.phase == 'free'
          else primaryLabel, primaryEnabled = T.lockedStart, false end
        end
        mbutton('guideBtnPrimary', (model.kind == 'multi') and 'ready' or 'start',
          (model.kind == 'multi') and 'guide.ready' or 'guide.start', 0, areaTop - 38 * k,
          math.min(250 * k, gapW - 24 * k), 58 * k, primaryLabel, primaryEnabled, true, nil,
          model.kind == 'multi' and model.myReady == true)
        local colDx = gapW / 4
        local bh2 = 48 * k
        local bw2 = math.max(104 * k, gapW / 2 - 10 * k)
        local row2Y = areaTop - 98 * k
        local row3Y = row2Y - 64 * k
        local r2Action, r2Label, r2Enabled
        if model.phase == 'teach' then
          r2Action, r2Enabled = 'skip', model.canSkip == true
          r2Label = r2Enabled and T.skip or T.skipLocked
        else
          r2Action, r2Enabled, r2Label = 'relearn', model.canRelearn == true, T.relearn
        end
        mbutton('guideBtnRow2', r2Action, 'guide.' .. r2Action, -colDx, row2Y, bw2, bh2, r2Label, r2Enabled, false,
          2 * (colDx - 2))
        mbutton('guideBtnHelp', 'help', 'guide.help', colDx, row2Y, bw2, bh2, '技能详情', true, false, 2 * (colDx - 2))
        mbutton('guideBtnReset', 'reset', 'guide.reset', -colDx, row3Y, bw2, bh2, T.reset, true, false, 2 * (colDx - 2))
        mbutton('guideBtnBack', 'back', 'guide.back', colDx, row3Y, bw2, bh2,
          (model.kind == 'multi') and T.backMulti or T.backSingle, true, false, 2 * (colDx - 2))
      end

      -- 固定键位，只有当前可操作的键亮起且有热区。方向沿用单机图元，不依赖箭头字形。
      for i = 1, #slots do
        local sl = slots[i]
        local a = sl.action
        local enabled = (not isTimeout) and allowed[a] == true
        local hitId = 'guide.' .. tostring(sl.id)
        local st = enabled and mhover(hitId, a) or nil
        local fill, dy = M.mix(COL.card, COL.gray, 0.24), 0
        if enabled then
          if st == 'press' then fill = M.mix(M.mix(COL.card, accent, 0.30), COL.ink, 0.14); dy = -2 * ps
          elseif st == 'hover' then fill = M.mix(COL.card, accent, 0.40)
          else fill = M.mix(COL.card, accent, 0.26) end
        end
        push(pill('guidePad' .. sl.id, sl.x / k, (sl.y + dy) / k, sl.w / k, sl.h / k, fill, M.ROLE.pad, 'pad.' .. sl.id))
        local ink = enabled and COL.ink or COL.dim
        if sl.icon then
          local arrow = mkShape('guidePad' .. sl.id .. 'Icon', sl.x, sl.y + dy, sl.iw, sl.ih,
            ink, 'triangle', M.ROLE.padText, 'pad.' .. sl.id)
          arrow.rot = sl.rot
          nodes[#nodes + 1] = arrow
        else
          nodes[#nodes + 1] = mkText('guidePad' .. sl.id .. 'T', sl.x, sl.y + dy, sl.w - 10 * k,
            sl.label, sl.fs, ink, M.ROLE.padText, 'pad.' .. sl.id)
        end
        if enabled then
          addHit('guideHitPad' .. sl.id, hitId, a, sl.x, sl.y, sl.w, sl.h, true)
        end
      end
      -- 技能键：放在盘外右侧最外列、与下排两键同高（不压右栏、不占上半屏远角）；
      -- 间距由共享外列几何推出，留 10*ps 间隙防与直落/旋转热区相碰。
      do
        local outerX, outerY, outerW, outerH, outerFs = 364 * ps, -300 * ps, 120 * ps, 72 * ps, 19 * ps
        local anyR = false
        for i = 1, #slots do
          local sl = slots[i]
          if sl.x > 0 then
            if (not anyR) or sl.x > outerX then outerX, outerW, outerH, outerFs = sl.x, sl.w, sl.h, sl.fs or outerFs end
            if (not anyR) or sl.y < outerY then outerY = sl.y end
            anyR = true
          end
        end
        local sw, sh = outerW, outerH
        local sx0 = outerX + outerW / 2 + 10 * ps + sw / 2
        local sy0 = outerY
        local enabled = (not isTimeout) and allowed.skill1 == true
        local st = enabled and mhover('guide.skill1', 'skill1') or nil
        local fill, dy = M.mix(COL.card, COL.gray, 0.24), 0
        if enabled then
          if st == 'press' then fill = M.mix(M.mix(COL.card, COL.gold, 0.50), COL.ink, 0.14); dy = -2 * ps
          elseif st == 'hover' then fill = M.mix(COL.card, COL.gold, 0.55)
          else fill = M.mix(COL.card, COL.gold, 0.42) end
        end
        push(pill('guidePadSkill', sx0 / k, (sy0 + dy) / k, sw / k, sh / k, fill, M.ROLE.pad, 'pad.skill1'))
        nodes[#nodes + 1] = mkText('guidePadSkillT', sx0, sy0 + dy, sw - 10 * k, T.pad.skill1,
          outerFs or math.max(13, math.floor(19 * ps + 0.5)), enabled and COL.ink or COL.dim, M.ROLE.padText, 'pad.skill1')
        if enabled then
          addHit('guideHitPadSkill', 'guide.skill1', 'skill1', sx0, sy0, sw, sh, true)
        end
      end
      appendFx(bx - sdx, by - sdy, pitch, cellPx, sdx, sdy)
      return nodes, hits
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
    local baseBx, baseBy = LAY.boardX, LAY.boardY
    local pcShakeX, pcShakeY = 0, 0
    if type(o.viewFx) == 'table' and type(o.effects) == 'table' then
      for i = 1, #o.effects do
        local e = o.effects[i]
        if type(e) == 'table' and e.kind == 'shake' then
          local dx, dy = o.viewFx.shake { t = tonumber(e.t) or 0, amp = e.amp, dur = e.dur }
          pcShakeX, pcShakeY = pcShakeX + (tonumber(dx) or 0), pcShakeY + (tonumber(dy) or 0)
        end
      end
    end
    local bx, by = baseBx + pcShakeX / k, baseBy + pcShakeY / k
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
    if actionOnly then skillStr, skillColor = '由旋转手释放', COL.sub end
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
      cursor = putBlock(cursor, 'guideSkillT', skillText, M.FONT.info, iw, COL.sub, M.ROLE.skill, 'Left', 8)
      cursor = putBlock(cursor, 'guideRulesLabelT', T.rulesLabel, M.FONT.infoLabel, iw, COL.goldDeep, M.ROLE.infoLabel, 'Left', 0)
      local ruleText
      if model.kind == 'single' then
        ruleText = (model.mode == 'ai-battle') and T.rules.aiBattle or T.rules.casual
      elseif model.pvp then ruleText = T.rules.pvp
      else ruleText = T.rules.coop end
      cursor = putBlock(cursor, 'guideRulesT', ruleText, M.FONT.info, iw, COL.sub, M.ROLE.rules, 'Left', 8)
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
    local function addButton(key, action, hitId, xc, yc, bw, bh, label, enabled, primary, noArrow)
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
      -- 主动作小箭头：只在启用且单行的主按钮右留白里；多行/空间不够就不画，绝不压字。
      if enabled and primary and not noArrow and not wrapped:find('\n', 1, true) then
        local p = M.arrowPhase(o.now)
        if st == 'press' then p = 0 end
        local _, tw = M.textNeed(label, f, px(bw - 20))
        local aw = math.floor(f * 0.52 + 0.5)
        if aw < 5 then aw = 5 end
        local ah = math.floor(aw * 1.15 + 0.5)
        local rr = math.floor(f * 0.45 + 0.5)
        if rr < 7 then rr = 7 end
        local right = px(xc) + px(bw) / 2 - rr
        local left = right - aw
        local textRight = px(xc) + tw / 2
        local gapMin = math.max(4, math.floor(f * 0.28 + 0.5))
        if left >= textRight + gapMin then
          local slide = math.max(2, aw * 0.45)
          local an = mkShape(key .. 'Arrow', left + aw / 2 + p * slide, px(yc + dy), aw, ah,
            M.mix(COL.ink, COL.goldDeep, 0.10 + 0.30 * p), 'triangle', 'btnArrow', 'btn.' .. key)
          an.rot = -90
          an.motion = 'ctaArrow'
          nodes[#nodes + 1] = an
        end
      end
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
        ix, LAY.btnPrimaryY, LAY.btnPrimaryW, LAY.btnPrimaryH, primaryLabel, primaryEnabled, true,
        model.kind == 'multi' and model.myReady == true)
      -- row2：左=跳过教学/重新学习，右=技能详情（PC 也可点开完整说明）
      local btn2Dx, btn2W = 100, 150
      if model.phase == 'teach' then
        local canSkip = model.canSkip == true
        addButton('guideBtnRow2', 'skip', 'guide.skip', ix - btn2Dx, LAY.btnRow2Y, btn2W,
          LAY.btnRow2H, canSkip and T.skip or T.skipLocked, canSkip, false)
      else
        local canRelearn = model.canRelearn == true
        addButton('guideBtnRow2', 'relearn', 'guide.relearn', ix - btn2Dx, LAY.btnRow2Y, btn2W,
          LAY.btnRow2H, T.relearn, canRelearn, false)
      end
      addButton('guideBtnHelp', 'help', 'guide.help', ix + btn2Dx, LAY.btnRow2Y, btn2W,
        LAY.btnRow2H, '技能详情', model.phase ~= 'timeout', false)
      -- row3：重置练习 + 返回
      addButton('guideBtnReset', 'reset', 'guide.reset', ix - LAY.btnRow3Dx, LAY.btnRow3Y,
        LAY.btnRow3W, LAY.btnRow3H, T.reset, model.phase ~= 'timeout', false)
      addButton('guideBtnBack', 'back', 'guide.back', ix + LAY.btnRow3Dx, LAY.btnRow3Y,
        LAY.btnRow3W, LAY.btnRow3H, (model.kind == 'multi') and T.backMulti or T.backSingle, true, false)
    end

    -- ===== ⑧ PC 键位提示（移动端已在上方独立分支提前返回）=====
    do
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

    appendFx(px(baseBx), px(baseBy), px(PITCH), px(CELL), pcShakeX, pcShakeY)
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
