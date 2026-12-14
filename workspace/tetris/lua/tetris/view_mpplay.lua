--[[==========================================================================
 tetris/view_mpplay.lua —— 多人对局屏「准备闸」（stage=PLAY）的**纯描述**（model → node 数组）
 ----------------------------------------------------------------------------
  v3.0（2026-12-14 验证式引导）：按角色列出练习步骤（大字 + 逐项打勾），展示技能实际效果，
  全部步骤完成后解锁「我准备好了」；60 秒准备倒计时与超时原因提示。文本仍只描述、不碰引擎。
  v2.0（2026-12-10 用户 5 张批注图裁决）：**不再用大奶油卡盖住棋盘**。用户原话：
   「这里不需要这个大页面挡住玩家屏幕，两个按钮设计到别的地方」「我们提供的东西只有两个：
     1. 简短的文字说明 2. 我已经熟悉的操作的按钮」「把方块全部渲染好…全部是可以直接操作的！
     只是不是自动下落」「对于客户端，就请只渲染对于的操作文案和按钮」。
 ⇒ 本视图只画三件东西（棋盘由 main/对局屏负责，本层不画背景、不画盘）：
   ① 顶部中央：已就绪计数胶囊 + 「我准备好了」按钮（不再有卡片/标题/队友行/进度条）；
   ② 操作说明旁显示当前步骤提示，观战者不显示；
   ③ 按设备显示完整操作说明，合作双方均可全操作，nextAction 决定当前引导步骤。
 交互：唯一热区 hitId = M.HIT.READY（回车/按钮都走 scr_mp.toggleReady）。
 三态只读 o.focus/o.hover/o.press；**焦点不再画方形描边**（用户：「又是方框，不要再出现了」），
 只改按钮胶囊填充色（view_lobby v1.3 同一口径）。

 契约：Lua 5.3；不 print；不 require；不调 game.*；chunk 顶层只有表与函数；return M。
 ========================================================================]]

local M = {}

M.VERSION = 'v3.1-mpplay'

-- ===== 语义层（数字只在 view_layers 里出现一次）=====
M.LAYER = { shape = 'card', text = 'card', hit = 'touch' }
M.ROLE = {
  statusPill = 'statusPill', statusText = 'statusText', button = 'button',
  buttonText = 'buttonText', tip = 'tip', hint = 'hint', hit = 'hit',
  stepsTitle = 'stepsTitle', step = 'step', skill = 'skill', time = 'time',
}

-- ===== 版面（设计单位 1280×720 板，中心原点、y 向上；所有坐标只经 px() 乘 k）=====
-- 顶部中央放在顶栏同一行（角色 / 请求回大厅 / 说明 之间空着的那块）；底部一行贴屏幕底，
-- 与单机对局屏的操作提示同一位置（避免闸期切换时文字跳动）。
M.BASE = { W = 1280, H = 720, KMIN = 1, KMAX = 2 }
-- 顶部中央那一行贴在顶栏下方、棋盘上沿（不压顶栏按钮、不压盘内方块）；
-- 操作说明 PC 放屏幕底部（与单机底栏同一位置，闸→对局切换时文字不跳），
-- 移动端底部被拇指簇与技能键占着 ⇒ 放到顶部按钮下方一行。
M.LAYOUT = {
  pillX = -170, pillY = 328, pillW = 214, pillH = 40,
  btnX = 120, btnY = 328, btnW = 250, btnH = 48,
  hintY = -334, hintYPc = -334, hintYMb = 267, hintW = 1060,
  -- v3.0 左列 = 倒计时/超时；右列 = 角色练习清单 + 技能效果。
  -- 列区在双盘外沿（±388）之外（合作场景有左右两盘，不能压盘）、
  -- 移动端顶部两行提示（y≈206..276）之下。
  colX = 508, colW = 240, titleY = 170, itemY = 118, itemStep = 46,
  timeX = -508, timeY = 170,
}
M.FONT = { status = 18, btn = 22, tip = 20, hint = 18,
  title = 20, step = 22, skill = 17, time = 20 }
M.FONT_MIN = { pc = 12, mobile = 13 }

-- ===== 交互 =====（命中区下限照 config.NUM.UI_KIT 的口径）
M.HIT = { READY = 'mp.ready', MIN_W = 96, MIN_H = 56, PAD_MAX = 12, PRESS_DY = 4 }
M.STATE = { PRESS = 'press', HOVER = 'hover', FOCUS = 'focus', NORMAL = 'normal' }

-- ===== 文案键名契约（语义位 → config.COPY.mp.play 的点路径）=====
M.COPY_KEY = {
  done = 'mp.play.done', doneM = 'mp.play.doneMobile',
  step_left = 'mp.play.step_left', stepM_left = 'mp.play.stepMobile_left',
  step_right = 'mp.play.step_right', stepM_right = 'mp.play.stepMobile_right',
  step_rot = 'mp.play.step_rot', stepM_rot = 'mp.play.stepMobile_rot',
  step_soft = 'mp.play.step_soft', stepM_soft = 'mp.play.stepMobile_soft',
  step_hard = 'mp.play.step_hard', stepM_hard = 'mp.play.stepMobile_hard',
  step_hold = 'mp.play.step_hold', stepM_hold = 'mp.play.stepMobile_hold',
  step_skill1 = 'mp.play.step_skill1', stepM_skill1 = 'mp.play.stepMobile_skill1',

  subtitle = 'mp.play.subtitle',
  hintHost = 'mp.play.hintHost', hintMirror = 'mp.play.hintMirror',
  hintSolo = 'mp.play.hintSolo', spectator = 'mp.play.spectator',
  statusFmt = 'mp.play.statusFmt',
  btnReady = 'mp.play.btnReady', btnCancel = 'mp.play.btnCancel',
  pending = 'mp.play.pending',
  tip = 'mp.play.hint',
  -- v2.1（2026-12-10 真机「移动端的文案是错误的」）：键位说明必须按设备分叉 ——
  -- 触屏玩家看到「↑ 旋转 · G 存取 · Z 技能 · 空格 直落」是完全错误的信息（他没有键盘）。
  -- 新键缺失时回落 PC 键（copy 缺键不报错，但真机文案会错，所以 config 两套都要写）。
  hintHostM = 'mp.play.hintHostMobile', hintMirrorM = 'mp.play.hintMirrorMobile',
  hintSoloM = 'mp.play.hintSoloMobile', tipM = 'mp.play.hintMobile',
  -- v3.0 验证式引导 / 技能效果 / 准备解锁 / 60 秒倒计时
  titleAct = 'mp.play.titleAct', titleRot = 'mp.play.titleRot', titleSolo = 'mp.play.titleSolo',
  markDone = 'mp.play.markDone', markTodo = 'mp.play.markTodo',
  skillEffect = 'mp.play.skillEffect', skillSolo = 'mp.play.skillSolo',
  btnLocked = 'mp.play.btnLocked',
  timeFmt = 'mp.play.timeFmt', timeout = 'mp.play.timeout',
}

-- ===== 缺省文案（只在注入 copy 缺键时兜底；改文案只改 config.COPY.mp.play）=====
M.TEXT = {
  mp = {
    play = {
      pending = '等待服务器确认',
      done = '可自由练习，点「我准备好了」',
      doneMobile = '操作已完成，点「我准备好了」',
      step_left = '按 ← 左移', stepMobile_left = '点「左移」',
      step_right = '按 → 右移', stepMobile_right = '点「右移」',
      step_rot = '按 ↑ 旋转方块', stepMobile_rot = '点「旋转」',
      step_soft = '按 ↓ 加速下落', stepMobile_soft = '按住「加速」',
      step_hard = '按空格直接落下', stepMobile_hard = '点「直落」',
      step_hold = '按 G 存取方块', stepMobile_hold = '点「存取」',
      step_skill1 = '按 Z 使用技能', stepMobile_skill1 = '点「技能」',
      subtitle = '试玩操作 · 不会自动下落 · 全员准备好后开始',
      hintHost = '你是 %s · ← → 左移/右移 · ↓ 加速下落 · 空格 直接落下',
      hintMirror = '你是 %s · ↑ 旋转 · G 存取方块 · Z 技能',
      hintSolo = '你是 %s（1v1 对抗）· ← → 左移/右移 · ↑ 旋转 · ↓ 加速下落 · 空格 直接落下 · G 存取方块 · Z 技能',
      -- 移动端（触屏）：屏幕上只有 UI4 的 pad 按钮（左/右/旋转/缓降/锁定/暂存/技能），
      -- 文案按**按钮上的字**写，不写键盘键名。
      hintHostMobile = '你是 %s · 屏幕按钮：左移 · 右移 · 加速 · 直落',
      hintMirrorMobile = '你是 %s · 屏幕按钮：旋转 · 存取 · 技能',
      hintSoloMobile = '你是 %s（1v1 对抗）· 屏幕按钮：左移 · 右移 · 旋转 · 加速 · 直落 · 存取 · 技能',
      spectator = '观战中 · 只能看，不能操作',
      statusFmt = '已就绪 %d/%d',
      btnReady = '我准备好了', btnCancel = '取消准备',
      hint = '先完成自己的分工操作，再点「我准备好了」',
      hintMobile = '先完成屏幕上的分工操作，再点「我准备好了」',
      titleAct = '行动手 · 逐项完成', titleRot = '旋转手 · 逐项完成',
      titleSolo = '1v1 对抗 · 逐项完成',
      markDone = '√', markTodo = '○',
      skillEffect = '共享 40 点能量，冷却 18 秒。清除底部两行有方块的行，双方全控 10–20 秒。期间消行，给 AI 多送一行。',
      skillSolo = '能量满时释放，AI 会暂时代你操作自己的棋盘。',
      btnLocked = '完成练习后解锁准备',
      timeFmt = '准备倒计时 %d / %d 秒',
      timeout = '%d 秒内未全员准备，即将返回多人大厅',
    },
  },
}

-- ===== 颜色/几何工具（ARGB 有符号 32 位；与 view_lobby / view_node 同口径）=====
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

M.isRed = function(c)
  local _, r, g, b = M.parts(c)
  return r >= 180 and (r - g) >= 100 and (r - b) >= 80
end

M.lum = function(c)
  local _, r, g, b = M.parts(c)
  return 0.299 * r + 0.587 * g + 0.114 * b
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
      local w = 0
      local k = 1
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

-- 折行：只插入换行符，不截断/不改写文字（估算口径与 textNeed 一致）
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

-- ===== 描述层自检（无卡片；预算 40；热区/文字/红色/重叠四条判据）=====
M.lint = function(nodes, opts)
  opts = opts or {}
  local issues = {}
  local list = nodes or {}
  local function add(code, key, msg) issues[#issues + 1] = { code = code, key = key, msg = msg } end
  if #list > (opts.budget or 40) then
    add('N_BUDGET', '-', string.format('节点数 %d > 预算 %d', #list, opts.budget or 40))
  end
  local minW, minH = opts.minW or M.HIT.MIN_W, opts.minH or M.HIT.MIN_H
  local hits = {}
  for i = 1, #list do
    local n = list[i]
    local key = tostring(n.key or ('#' .. i))
    if n.text and n.text ~= '' then
      local font = n.font or 16
      local w = (n.size and n.size[1]) or 0
      local h = (n.size and n.size[2]) or 0
      local needH, best = M.textNeed(n.text, font, w)
      if w > 0 and best > w + 0.01 then
        add('N_TEXT_W', key, string.format('单行超宽：需 %.1f > 框宽 %.1f', best, w))
      end
      if h > 0 and needH > h + 0.01 then
        add('N_TEXT_H', key, string.format('文字框高不够：需 %.1f > %.1f', needH, h))
      end
      if n.fcolor ~= nil and M.isRed(n.fcolor) then add('N_RED', key, '红字') end
    end
    if n.color ~= nil and M.isRed(n.color) then add('N_RED', key, '红色形状') end
    if n.tpl == 'hit' then
      hits[#hits + 1] = n
      if n.hitId == nil or n.hitId == '' then add('N_HIT_ID', key, '热区缺 hitId') end
      local sz = n.size or {}
      if (sz[1] or 0) + 0.01 < minW or (sz[2] or 0) + 0.01 < minH then
        add('N_HIT_SIZE', key, string.format('热区 %.1fx%.1f < 下限 %.1fx%.1f', sz[1] or 0, sz[2] or 0, minW, minH))
      end
    end
  end
  for i = 1, #hits do for j = i + 1, #hits do
    if M.overlap(hits[i], hits[j]) > 0 then add('N_HIT_OVERLAP', hits[i].key .. ' x ' .. hits[j].key, '热区重叠') end
  end end
  for i = 1, #list do for j = i + 1, #list do
    local a, b = list[i], list[j]
    if not a.container and not b.container and a.layout ~= b.layout
      and a.layout ~= nil and b.layout ~= nil and M.overlap(a, b) > 0 then
      add('N_LAYOUT_OVERLAP', tostring(a.key) .. ' x ' .. tostring(b.key), '不同 layout 的非容器节点重叠')
    end
  end end
  return issues
end
-- ===== 实例 =====
M.new = function(spec)
  spec = spec or {}
  -- v14 §2（2026-12-14）：教学/练习已升级为 view_guide 整屏（自带完整棋盘与触屏按钮）。
  -- 保留本文件 v3 的多人准备闸描述（旧 main/scr_mp 路径与回归不动）；v14 接线两种都行：
  --   ① 直接用 view_guide.screen(model, opts)；
  --   ② 仍经本模块：MP.new{ ..., guideView = <view_guide 实例> } → S.gate 委托给整屏视图。
  if spec.guideView then
    local S = {}
    S.order = function() return 50 end
    S.screen = function(model, o) return spec.guideView.screen(model, o) end
    S.gate = function(model, o) return spec.guideView.screen(model, o) end
    S.lint = function(nodes, o) return spec.guideView.lint(nodes, o) end
    return S
  end
  local cfg = spec.config or {}
  local L = spec.layers
  local K = spec.kit
  local COPY = spec.copy or (cfg.COPY) or {}

  if L and L.order then
    for _, name in pairs(M.LAYER) do L.order(name) end
  end
  local function layerOf(name)
    if L and L.order then return L.order(name) end
    return 50
  end

  local S = {}
  S.order = layerOf
  S.resolve = M.resolve
  S.leaves = M.leaves
  S.mix = M.mix
  S.lum = M.lum
  S.isRed = M.isRed

  local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
  S.C = C
  local function clamp01(x)
    x = tonumber(x) or 0
    if x < 0 then return 0 elseif x > 1 then return 1 end
    return x
  end
  S.clamp01 = clamp01

  -- ===== 配色（全部来自注入 config；缺项同语汇兜底）=====
  local TH = cfg.THEME or {}
  local KIT = (cfg.NUM and cfg.NUM.UI_KIT) or {}
  local KITC = (cfg.NUM and cfg.NUM.UI_COL) or {}
  local COL = {
    card = TH.card or C(255, 255, 255, 255),
    gold = TH.gold or C(255, 232, 200, 138),
    ink = TH.textMain or C(255, 62, 74, 99),
    sub = TH.textSub or C(255, 74, 84, 100),
    dim = TH.textDim or C(255, 86, 95, 108),
    white = C(255, 255, 255, 255),
    green = cfg.COL_GREEN or C(255, 90, 220, 110),
    gray = cfg.COL_GRAY or C(255, 146, 158, 178),
    pair = { cfg.COL_CYAN, cfg.COL_ORANGE, cfg.COL_PURPLE, cfg.COL_GREEN },
  }
  -- 奶油淡底/行底：卡色往描金混（不透明；真机 A 通道不可靠，config v5.42）
  COL.band = M.mix(COL.card, COL.gold, 0.14)
  COL.track = M.mix(COL.card, COL.dim, 0.22)
  S.COLOR = COL

  S.KIT = {
    bg = KITC.btnBg or C(255, 250, 243, 253),
    hover = KITC.btnHover or C(255, 253, 248, 253),
    press = KITC.btnPress or C(255, 243, 230, 253),
    text = KITC.btnText or COL.ink,
    fs = tonumber(KIT.FS) or 22,
    pressDy = tonumber(KIT.PRESS_DY) or M.HIT.PRESS_DY,
    minW = tonumber(KIT.MIN_W) or M.HIT.MIN_W,
    minH = tonumber(KIT.MIN_H) or M.HIT.MIN_H,
    padMax = M.HIT.PAD_MAX,
  }
  local KITV = S.KIT

  -- 按钮三态：常态 UI_COL.btnBg；悬停向对色加饱和；按下压深（焦点也只改填充，不画方框）
  -- 常态就给模式色淡底（闸里的主按钮要明显可点；纯 btnBg 在浅底上像一块白）
  S.btnColor = function(st, accent)
    accent = accent or COL.gold
    if st == M.STATE.PRESS then return M.mix(KITV.press, COL.ink, 0.10) end
    if st == M.STATE.HOVER then return M.mix(KITV.bg, accent, 0.40) end
    if st == M.STATE.FOCUS then return M.mix(KITV.bg, accent, 0.34) end
    return M.mix(KITV.bg, accent, 0.24)
  end

  S.pairColor = function(i)
    local t = COL.pair
    if not t or #t == 0 then return COL.gray end
    i = math.floor(tonumber(i) or 1)
    if i < 1 then i = 1 end
    return t[(i - 1) % #t + 1] or COL.gray
  end

  S.copy = function(path)
    local v = M.resolve(COPY, path)
    if v == nil then v = M.resolve(M.TEXT, path) end
    return v
  end
  S.hasCopy = function(path) return M.resolve(COPY, path) ~= nil end

  S.fontOf = function(design, k, device)
    local minF = M.FONT_MIN[device or 'pc'] or M.FONT_MIN.pc
    local r = math.floor((tonumber(design) or 16) * (k or 1) + 0.5)
    if r < minF then r = minF end
    return r
  end

  -- ===== 节点工厂 =====
  local function shape(key, x, y, w, h, color, s, role, layout, container)
    local n = { key = key, name = key, layer = M.LAYER.shape, tpl = 'cell',
      pos = { x, y }, size = { w, h }, color = color, role = role, layout = layout }
    if s then n.image = { s = s } end
    if container then n.container = true end
    return n
  end
  S.shape = shape

  local function label(key, x, y, w, str, font, color, role, layout, align)
    local node
    if K and K.text then
      node = K.text { key = key, x = x, y = y, w = w, text = str, font = font,
        color = color, layer = M.LAYER.text, align = align or 'Middle' }
      node.role = role
      node.layout = layout
    else
      local lines = select(2, tostring(str or ''):gsub('\n', '')) + 1
      local h = math.ceil(font * 1.45 + 6) * lines
      node = { key = key, name = key, layer = M.LAYER.text, tpl = 'stext',
        pos = { x, y }, size = { w, h }, text = str, font = font, fcolor = color,
        bg = 0, align = align or 'Middle', valign = 'Middle', role = role, layout = layout }
    end
    return node
  end
  S.label = label

  local function pill(key, x, y, w, h, color, role, layout)
    local body = math.max(2, w - h)
    return {
      shape(key .. 'B', x, y, body, h, color, nil, role, layout),
      shape(key .. 'L', x - body / 2, y, h, h, color, 'circle', role, layout),
      shape(key .. 'R', x + body / 2, y, h, h, color, 'circle', role, layout),
    }
  end
  S.pill = pill

  S.hitBox = function(w, h, padMaxX, padMaxY)
    local gx = math.min(padMaxX or M.HIT.PAD_MAX, math.max(0, (KITV.minW - w) / 2))
    local gy = math.min(padMaxY or M.HIT.PAD_MAX, math.max(0, (KITV.minH - h) / 2))
    return w + 2 * gx, h + 2 * gy, gx, gy
  end

  -- ===== 屏：model + 画布 + 三态 → node 数组 =====
  S.gate = function(model, o)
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
    local function sh(key, x, y, w, h, color, s, role, layout)
      return shape(key, px(x), px(y), px(w), px(h), color, s, role, layout)
    end
    local function lbl(key, x, y, w, str, fontDesign, color, role, layout)
      return label(key, px(x), px(y), px(w), str, S.fontOf(fontDesign, k, device), color, role, layout)
    end
    local function pil(key, x, y, w, h, color, role, layout)
      return pill(key, px(x), px(y), px(w), px(h), color, role, layout)
    end
    local function push(list) for i = 1, #list do out[#out + 1] = list[i] end end

    local function truthy(v) return v == true or tonumber(v) == 1 end
    local role = (tonumber(model.role) == 1) and 1 or 0
    local solo = truthy(model.solo)
    local spec = truthy(model.spectator)
    local myNo = math.floor(tonumber(model.myNo) or 0)
    local myReady = truthy(model.myReady)
    local total = math.floor(tonumber(model.total) or 2)
    if total < 1 then total = 1 end
    local readyCount = math.floor(tonumber(model.readyCount) or (myReady and 1 or 0))
    if readyCount < 0 then readyCount = 0 elseif readyCount > total then readyCount = total end
    local pairIdx = math.floor(tonumber(model.pairIdx) or 0)
    if pairIdx < 0 then pairIdx = 0 elseif pairIdx > 3 then pairIdx = 3 end
    local accent = S.pairColor(pairIdx + 1)
    local pTag = (myNo > 0) and ('P' .. tostring(myNo)) or '你'

    -- 按职责和设备显示操作。
    -- v2.1：再做**设备裁剪** —— 触屏端取 *Mobile 文案（屏幕按钮），PC 端取键盘键位。
    local mobileDev = (device == 'mobile')
    local hint
    if spec then
      hint = S.copy(M.COPY_KEY.spectator) or ''
    elseif solo then
      local k = mobileDev and M.COPY_KEY.hintSoloM or M.COPY_KEY.hintSolo
      hint = string.format(S.copy(k) or '你是 %s', pTag)
    elseif role == 1 then
      local k = mobileDev and M.COPY_KEY.hintHostM or M.COPY_KEY.hintHost
      hint = string.format(S.copy(k) or '你是 行动手 %s', pTag)
    else
      local k = mobileDev and M.COPY_KEY.hintMirrorM or M.COPY_KEY.hintMirror
      hint = string.format(S.copy(k) or '你是 旋转手 %s', pTag)
    end

    -- ===== 练习清单（按角色/设备）：model.steps 动作名数组 =====
    local function stepLabel(action)
      local path = M.COPY_KEY[(mobileDev and 'stepM_' or 'step_') .. tostring(action)]
      if not path then return nil end
      return S.copy(path)
    end
    local steps = {}
    if type(model.steps) == 'table' then
      for i = 1, #model.steps do
        local a = model.steps[i]
        if type(a) == 'string' and a ~= '' and stepLabel(a) then
          steps[#steps + 1] = a
        end
      end
    elseif not solo then
      local fallback = (role == 1) and { 'left', 'right', 'soft', 'hard' }
        or { 'rot', 'hold', 'skill1' }
      for i = 1, #fallback do
        if stepLabel(fallback[i]) then steps[#steps + 1] = fallback[i] end
      end
    end
    local nSteps = #steps
    local completed = 0
    if tonumber(model.completed) ~= nil then
      completed = math.floor(tonumber(model.completed))
    elseif model.nextAction == 'done' then
      completed = nSteps
    elseif type(model.nextAction) == 'string' then
      for i = 1, nSteps do
        if steps[i] == model.nextAction then completed = i - 1 break end
      end
    end
    if completed < 0 then completed = 0 elseif completed > nSteps then completed = nSteps end
    local practiceDone
    if model.practiceDone ~= nil then
      practiceDone = truthy(model.practiceDone)
    else
      practiceDone = (completed >= nSteps)
    end
    local nextAction = model.nextAction
    if nextAction == nil then
      if nSteps > 0 then nextAction = steps[completed + 1] or 'done' else nextAction = 'done' end
    end
    local fullSeconds = math.floor(tonumber(model.fullSeconds) or 60)
    if fullSeconds < 1 then fullSeconds = 1 end
    local secondsLeft = tonumber(model.secondsLeft)
    if secondsLeft == nil then secondsLeft = fullSeconds end
    if secondsLeft < 0 then secondsLeft = 0
    elseif secondsLeft > fullSeconds then secondsLeft = fullSeconds end
    local timedOut = truthy(model.timeout)

    local allReady = readyCount >= total
    local statusText = string.format(S.copy(M.COPY_KEY.statusFmt) or '已就绪 %d/%d', readyCount, total)
    local pending = truthy(model.pendingReady)
    local unlocked = practiceDone or myReady
    local canAct = not timedOut and secondsLeft > 0 and (not pending) and unlocked
    local btnLabel
    if pending then
      btnLabel = S.copy(M.COPY_KEY.pending) or '等待服务器确认'
    elseif myReady then
      btnLabel = S.copy(M.COPY_KEY.btnCancel) or '取消准备'
    elseif not practiceDone then
      btnLabel = S.copy(M.COPY_KEY.btnLocked) or '完成练习后解锁准备'
    else
      btnLabel = S.copy(M.COPY_KEY.btnReady) or '我准备好了'
    end

    -- 三态（press > hover > focus）；未解锁/等待确认时保持常态、无下沉
    local st = M.STATE.NORMAL
    if canAct then
      if o.press ~= nil and o.press == M.HIT.READY then
        st = M.STATE.PRESS
      elseif o.hover ~= nil and o.hover == M.HIT.READY then
        st = M.STATE.HOVER
      elseif o.focus ~= nil and o.focus == M.HIT.READY then
        st = M.STATE.FOCUS
      end
    end
    local dy = (st == M.STATE.PRESS) and -KITV.pressDy or 0

    local LAY = M.LAYOUT
    -- ① 已就绪胶囊（顶部中央偏左）
    push(pil('mpPlayStatusPill', LAY.pillX, LAY.pillY, LAY.pillW, LAY.pillH,
      allReady and M.mix(COL.band, COL.green, 0.45) or M.mix(COL.band, accent, 0.30),
      M.ROLE.statusPill, 'statusPill'))
    out[#out + 1] = lbl('mpPlayStatusT', LAY.pillX, LAY.pillY, LAY.pillW - 16, statusText,
      M.FONT.status, COL.ink, M.ROLE.statusText, 'statusPill')

    -- ② 「我准备好了」按钮（顶部中央偏右；观战者不画）
    if not spec then
      local base
      if pending then
        base = COL.track
      elseif myReady then
        base = M.mix(COL.band, COL.green, 0.45)
      elseif not practiceDone then
        base = M.mix(KITV.bg, COL.gray, 0.30)
      else
        base = S.btnColor(st, accent)
      end
      push(pil('mpPlayBtn', LAY.btnX, LAY.btnY + dy, LAY.btnW, LAY.btnH, base,
        M.ROLE.button, 'button'))
      out[#out + 1] = lbl('mpPlayBtnT', LAY.btnX, LAY.btnY + dy, LAY.btnW - 20, btnLabel,
        M.FONT.btn, KITV.text, M.ROLE.buttonText, 'button')
      -- 保留唯一热区几何；等待确认或练习未完成时禁用命中和回调。
      local hw, hh = S.hitBox(LAY.btnW, LAY.btnH)
      local on, cursor = {}, {}
      if o.onHover and canAct then
        on.CursorEnter = function() o.onHover(M.HIT.READY, true) end
        on.CursorExit = function() o.onHover(M.HIT.READY, false) end
      end
      if o.onPress and canAct then
        on.CursorDown = function() o.onPress(M.HIT.READY, true) end
        on.CursorUp = function() o.onPress(M.HIT.READY, false) end
      end
      if o.onActivate and canAct then
        on.CursorClick = function() o.onActivate(M.HIT.READY) end
      end
      local kinds = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
      for i = 1, #kinds do if on[kinds[i]] then cursor[#cursor + 1] = kinds[i] end end
      out[#out + 1] = {
        key = 'mpPlayHit', name = 'mpPlayHit', role = M.ROLE.hit, layer = M.LAYER.hit,
        tpl = 'hit', pos = { px(LAY.btnX), px(LAY.btnY) }, size = { px(hw), px(hh) },
        hitId = M.HIT.READY, hitEnabled = canAct, container = true,
        layout = 'hit.' .. M.HIT.READY, cursor = cursor, on = on,
      }
    end

    -- ③ 引导只显示给参与者，步骤由控制器提供。
    if not spec then
      local legacy = (nSteps == 0 and model.nextAction == nil and model.practiceDone == nil)
      local tip = S.copy(mobileDev and M.COPY_KEY.tipM or M.COPY_KEY.tip) or ''
      if not legacy then
        if practiceDone or nextAction == 'done' then
          tip = S.copy(mobileDev and M.COPY_KEY.doneM or M.COPY_KEY.done) or tip
        else
          local l = stepLabel(nextAction)
          if l then tip = l end
        end
      end
      local tipY = mobileDev and 225 or (LAY.hintYPc + 45)
      if mobileDev then tip = M.wrapText(tip, S.fontOf(M.FONT.tip, k, device), LAY.colW * k) end
      out[#out + 1] = lbl('mpPlayTipT', mobileDev and LAY.timeX or 0, tipY, mobileDev and LAY.colW or LAY.hintW, tip,
        M.FONT.tip, COL.ink, M.ROLE.tip, 'tip')
    end

    -- ④ 左列：60 秒准备倒计时 / 超时原因；右列：角色大字清单 + 技能实际效果（观战不画）
    if not spec then
      local timeText
      if timedOut then
        timeText = string.format(S.copy(M.COPY_KEY.timeout) or '%d 秒内未全员准备，即将返回多人大厅',
          fullSeconds)
      else
        timeText = string.format(S.copy(M.COPY_KEY.timeFmt) or '准备倒计时 %d / %d 秒',
          math.floor(secondsLeft), fullSeconds)
      end
      local timeFont = S.fontOf(M.FONT.time, k, device)
      timeText = M.wrapText(timeText, timeFont, LAY.colW * k)
      out[#out + 1] = lbl('mpPlayTimeT', LAY.timeX, LAY.timeY, LAY.colW, timeText,
        M.FONT.time, COL.ink, M.ROLE.time, 'time')

      local titleY = nSteps > 4 and 250 or LAY.titleY
      local itemY = nSteps > 4 and 208 or LAY.itemY
      local itemStep = nSteps > 4 and 39 or LAY.itemStep
      local titleKey = solo and M.COPY_KEY.titleSolo
        or (role == 1 and M.COPY_KEY.titleAct or M.COPY_KEY.titleRot)
      out[#out + 1] = lbl('mpPlayTitleT', LAY.colX, titleY, LAY.colW,
        S.copy(titleKey) or '', M.FONT.title, COL.ink, M.ROLE.stepsTitle, 'stepsTitle')
      local markDone = S.copy(M.COPY_KEY.markDone) or '√'
      local markTodo = S.copy(M.COPY_KEY.markTodo) or '○'
      for i = 1, nSteps do
        local done = i <= completed
        local mark = done and markDone or markTodo
        local labelText = stepLabel(steps[i]) or tostring(steps[i])
        local y = itemY - (i - 1) * itemStep
        out[#out + 1] = lbl('mpPlayStep' .. i .. 'T', LAY.colX, y, LAY.colW,
          mark .. ' ' .. labelText, M.FONT.step, done and COL.ink or COL.sub,
          M.ROLE.step, 'steps')
      end
      local skillFont = S.fontOf(M.FONT.skill, k, device)
      local skillText = M.wrapText(S.copy(solo and M.COPY_KEY.skillSolo or M.COPY_KEY.skillEffect) or '', skillFont, LAY.colW * k)
      local skillLines = select(2, skillText:gsub('\n', '')) + 1
      local function boxH(design)
        return math.ceil(S.fontOf(design, k, device) * 1.45 + 6)
      end
      local anchorDesign = (nSteps > 0) and (itemY - (nSteps - 1) * itemStep) or titleY
      local anchorH = (nSteps > 0) and boxH(M.FONT.step) or boxH(M.FONT.title)
      local skillH = boxH(M.FONT.skill) * skillLines
      local skillY = ((px(anchorDesign) - anchorH / 2 - px(10)) - skillH / 2) / k
      out[#out + 1] = lbl('mpPlaySkillT', LAY.colX, skillY, LAY.colW,
        skillText, M.FONT.skill, COL.sub, M.ROLE.skill, 'skill')
    end

    -- ④ 完整操作说明：PC 底部/移动端顶部按钮下方
    local hintY = (device == 'mobile') and LAY.hintYMb or LAY.hintYPc
    out[#out + 1] = lbl('mpPlayHintT', mobileDev and not spec and LAY.timeX or 0, hintY, mobileDev and not spec and LAY.colW or LAY.hintW, hint,
      M.FONT.hint, COL.sub, M.ROLE.hint, 'hint')

    return out
  end

  -- 自检（无卡片；预算 40）
  S.lint = function(nodes, o)
    o = o or {}
    local cv = o.canvas or {}
    local W = tonumber(cv.W or cv[1]) or 1600
    local H = tonumber(cv.H or cv[2]) or 900
    local k = math.min(W / M.BASE.W, H / M.BASE.H)
    if k < M.BASE.KMIN then k = M.BASE.KMIN elseif k > M.BASE.KMAX then k = M.BASE.KMAX end
    return M.lint(nodes, { minW = KITV.minW * k, minH = KITV.minH * k, budget = 40 })
  end

  return S
end

return M
