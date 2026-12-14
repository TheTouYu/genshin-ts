--[[==========================================================================
 tetris/view_social.lua —— 比赛屏社交层：快捷情绪消息 / 落点标记 / 观战申请下一局（纯描述）
 ----------------------------------------------------------------------------
 职责：只回答「这一帧在哪些矩形里画什么颜色、写哪几个字、热区在哪」。
 不创建控件、不读引擎时间、不 require 任何 tetris 模块（config / layers / kit / copy 由 spec 注入）。
 契约：Lua 5.3；不 print；不调用引擎 API；chunk 顶层只有表与函数；return M。

 内容（v14 §4 互动范围）：
   · 情绪快捷消息：鼓励 / 称赞 / 感谢 / 安慰 / 庆祝（6 条：稳住/加油/漂亮/谢谢救场/没关系/太棒了）
     → 底部一排 6 颗胶囊（PC 数字键 1-6 同义）；短时 toast 显示在盘下专用条，**不压棋盘、教学与按钮**。
   · 落点标记：比赛屏在盘面上画来源（P 号小签）+ 组色轮廓，**短时显示 / 可替换 / 自动消失**。
     本模块只画 overlay（不写 board cells、不代为操作）；自动落点行由 M.landingRow 从盘面算。
   · 观战申请下一局：仅观战者出现按钮（arena.nextRound），状态 pending/applied 由控制器给。
 限频与过期（唯一真值 M.LIMIT；控制器 scr_social 执行、本模块只用于过滤与几何）：
   mark  : TTL 3.5s，每人 1 个（新替旧），全场 ≤4 个，发送间隔 1.5s
   emote : TTL 4.0s，每人 2s 内 ≤1 条、10s 内 ≤4 条，最多显示 5 条（底部条只同时展示最新 2 条，避免刷屏）
  对局范围：观战者只读（不能 mark/操作），可发情绪消息、可申请下一局；对抗 MARK 只到己方队伍（服务端/同步侧过滤）。

 层号约定（view_layers 单源）：视觉体 = touch(70)，toast 文本/标记轮廓 = toast(80)，热区 = toast(80) 且排在最后。
 节点预算：6 胶囊 ×4 + 命中 6 + toast ≤2×4 + marker ≤4×6 + 下一步按钮 ≤5 ≈ 60，远低于 430 告警线。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-social'

-- ===== 情绪消息目录（msgCode / kindCode 是线协议码，唯一真源；文案走 config.COPY 覆盖）=====
M.CATALOG = {
  { id = 'steady',  code = 1, kind = 'encourage', kindCode = 1, text = '稳住' },
  { id = 'cheer',   code = 2, kind = 'encourage', kindCode = 1, text = '加油' },
  { id = 'nice',    code = 3, kind = 'praise',    kindCode = 2, text = '漂亮' },
  { id = 'thanks',  code = 4, kind = 'thanks',    kindCode = 3, text = '谢谢救场' },
  { id = 'comfort', code = 5, kind = 'comfort',   kindCode = 4, text = '没关系' },
  { id = 'great',   code = 6, kind = 'celebrate', kindCode = 5, text = '太棒了' },
}
M.KIND_CODE = { encourage = 1, praise = 2, thanks = 3, comfort = 4, celebrate = 5 }
M.KIND_BY_CODE = { [1] = 'encourage', [2] = 'praise', [3] = 'thanks', [4] = 'comfort', [5] = 'celebrate' }
M.KIND_NAME = { encourage = 'encourage', praise = 'praise', thanks = 'thanks',
  comfort = 'comfort', celebrate = 'celebrate' }
M.KIND_LABEL = { encourage = '鼓励', praise = '称赞', thanks = '感谢',
  comfort = '安慰', celebrate = '庆祝' }
M.BY_ID, M.BY_CODE = {}, {}
for i = 1, #M.CATALOG do
  local m = M.CATALOG[i]
  M.BY_ID[m.id] = m
  M.BY_CODE[m.code] = m
end

-- ===== 限频/过期（秒；唯一真值）=====
M.LIMIT = {
  markLife = 3.5,          -- 落点标记存活秒
  emoteLife = 4.0,         -- 情绪消息 toast 存活秒
  markGap = 1.5,           -- 同一玩家两次落点最小间隔（秒）
  emoteGap = 2.0,          -- 同一玩家两条消息最小间隔（秒）
  emoteBurst = 4,          -- 滑动窗口内最多条数
  emoteBurstWindow = 10.0, -- 滑动窗口（秒）
  maxMarkers = 4,          -- 全场同时最多标记数
  maxToasts = 5,           -- 状态里最多保留条数（显示只取最新 maxDisplayToasts 条）
  maxDisplayToasts = 2,
}

-- ===== 语义层/角色/文案键 =====
M.LAYER = { shape = 'touch', text = 'touch', overlay = 'toast', hit = 'toast' }
M.ROLE = {
  emote = 'emote', emoteHit = 'emoteHit', toast = 'toast', marker = 'marker',
  markerTag = 'markerTag', nextRound = 'nextRound', nextRoundHit = 'nextRoundHit', hint = 'hint',
}
M.HIT = {
  EMOTE_PREFIX = 'arena.emote.',
  NEXT = 'arena.nextRound',
  MARK = 'arena.mark',
  MARKCOL_PREFIX = 'arena.mark.c',
  FOLLOW_PREFIX = 'arena.follow.g',
}
M.COPY_KEY = {
  msg = {
    steady = 'mp.social.steady', cheer = 'mp.social.cheer', nice = 'mp.social.nice',
    thanks = 'mp.social.thanks', comfort = 'mp.social.comfort', great = 'mp.social.great',
  },
  nextRound = 'mp.social.nextRound', nextApplied = 'mp.social.nextApplied',
  nextPending = 'mp.social.nextPending',
  hintPlayerPc = 'mp.social.hintPlayerPc', hintPlayerM = 'mp.social.hintPlayerM',
  hintMarkPc = 'mp.social.hintMarkPc', hintMarkM = 'mp.social.hintMarkM',
  hintSpecPc = 'mp.social.hintSpecPc', hintSpecM = 'mp.social.hintSpecM',
  toastFmt = 'mp.social.toastFmt',
}
M.TEXT = {
  mp = {
    social = {
      steady = '稳住', cheer = '加油', nice = '漂亮', thanks = '谢谢救场',
      comfort = '没关系', great = '太棒了',
      nextRound = '申请下一局', nextApplied = '已申请下一局 · 点取消',
      nextPending = '申请中…',
      -- PC 键位与真实 main（scr_session.S.key：help→mark、restart→confirm、settle→nextRound、
      -- CraftspersonKey1..6→emote1..6、back→回厅/退出观战）逐键对齐；不写未接线的 M/Enter/Esc/N。
      hintPlayerPc = '落点：点自己盘面一列，或按 H 后 ←→ 选列、再按 H/R 发送 · 快捷消息：数字键 1-6',
      hintPlayerM = '点自己盘面一列或点「标记」选列后再点一次发送 · 点下方快捷消息鼓励队友',
      hintMarkPc = '标记模式：← → 选列（第 %d 列）· 按 H 或 R 发送（也可点「标记」按钮）',
      hintMarkM = '标记模式：用左/右按钮选列（第 %d 列）· 再点一次「标记」发送',
      hintSpecPc = '观战中 · 点卡片或 ←→ 切关注 · 数字键 1-6 发快捷消息 · Q 申请下一局',
      hintSpecM = '观战中 · 点分组卡片关注 · 点快捷消息鼓励 · 点「申请下一局」',
      toastFmt = 'P%d %s：%s',
      toastNoName = 'P%d：%s',
    },
  },
}

-- ===== 几何：底部快捷消息条（设计单位 1280×720，中心原点、y 向上；全部乘 k）=====
M.BASE = { W = 1280, H = 720, KMIN = 1, KMAX = 2 }
M.BAR = {
  chipW = 96, chipH = 56, chipGap = 8, chipY = -300, chipFont = 15,
  hintY = -345, hintW = 640, hintFont = 12,
  toastY = -248, toastH = 30, toastFont = 13, toastGap = 12, toastPad = 14,
  nextW = 200, nextH = 56, nextY = -100, nextFont = 15,
  markerThick = 2.4, tagFont = 11, tagH = 19, tagPad = 7,
}
M.FONT_MIN = { pc = 12, mobile = 13 }
M.STATE = { PRESS = 'press', HOVER = 'hover', FOCUS = 'focus', NORMAL = 'normal' }

-- ===== 纯工具（与 view_* 同一口径）=====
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
M.resolve = function(copy, path)
  local cur = copy
  if type(path) ~= 'string' then return nil end
  for part in string.gmatch(path, '[^.]+') do
    if type(cur) ~= 'table' then return nil end
    cur = cur[part]
  end
  return cur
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
  if ox <= 1e-6 or oy <= 1e-6 then return 0 end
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
  local needH = lines * (font * 1.45 + 6)
  if maxW and maxW > 0 and best > maxW then
    local total = 0
    for line in (text .. '\n'):gmatch('([^\n]*)\n') do
      local w, kk = 0, 1
      while kk <= #line do
        local bb = string.byte(line, kk)
        local len = 1
        if bb >= 0xF0 then len = 4 elseif bb >= 0xE0 then len = 3 elseif bb >= 0xC0 then len = 2 end
        w = w + glyphWidth(string.sub(line, kk, kk + len - 1), font)
        kk = kk + len
      end
      total = total + w
    end
    local wrapped = math.max(lines, math.ceil(total / math.max(1, maxW)))
    needH = wrapped * (font * 1.45 + 6)
  end
  return needH, best
end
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

-- 按 UTF-8 字符数截短昵称（默认 4 字，超长加 …）
M.shortName = function(name, maxChars)
  name = tostring(name or '')
  if name == '' then return '' end
  maxChars = maxChars or 4
  local chars = {}
  local i, n = 1, #name
  while i <= n do
    local b = string.byte(name, i)
    local len = 1
    if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
    chars[#chars + 1] = string.sub(name, i, i + len - 1)
    i = i + len
  end
  if #chars <= maxChars then return name end
  return table.concat(chars, '', 1, maxChars) .. '…'
end

-- 落点行：从盘面（cells[行][列] = 颜色/0）算某列直落到底的目标行（1..rows，1=顶行）。
-- 该列最高（最靠上）的已填行 r ⇒ 目标行 = r-1（贴在其上方）；空列 ⇒ rows（盘底）。
M.landingRow = function(cells, cols, rows, col)
  col = math.floor(tonumber(col) or 0)
  rows = math.floor(tonumber(rows) or 20)
  cols = math.floor(tonumber(cols) or 10)
  if col < 1 then col = 1 elseif col > cols then col = cols end
  if type(cells) == 'table' then
    for r = 1, rows do
      local row = cells[r]
      local v = nil
      if type(row) == 'table' then v = row[col] end
      if v ~= nil and v ~= 0 and v ~= false then
        local target = r - 1
        if target < 1 then target = 1 end
        return target
      end
    end
  end
  return rows
end

-- 消息文案（config.COPY 优先，缺键回落 M.TEXT / catalog）；msgId 或 code 均可
M.msgOf = function(msgIdOrCode, copy)
  local m = nil
  if type(msgIdOrCode) == 'number' then m = M.BY_CODE[msgIdOrCode] end
  if not m then m = M.BY_ID[tostring(msgIdOrCode or '')] end
  if not m then return nil end
  local path = M.COPY_KEY.msg[m.id]
  local v = path and M.resolve(copy, path) or nil
  return v or m.text, m
end

M.kindNameOf = function(kind, copy)
  local label = M.KIND_LABEL[kind] or tostring(kind or '')
  return label
end

-- hitId 反解：'arena.emote.<id>' / 'arena.nextRound' / 'arena.mark' / 'arena.mark.c<N>' / 'arena.follow.g<N>'
M.parseId = function(id)
  local s = tostring(id or '')
  local em = s:match('^arena%.emote%.(.+)$')
  if em then
    if M.BY_ID[em] then return 'emote', em end
    local code = tonumber(em)
    if code and M.BY_CODE[code] then return 'emote', M.BY_CODE[code].id end
    return nil
  end
  if s == M.HIT.NEXT then return 'nextRound', nil end
  if s == M.HIT.MARK then return 'mark', nil end
  local c = s:match('^arena%.mark%.c(%d+)$')
  if c then return 'markCol', math.floor(tonumber(c)) end
  local g = s:match('^arena%.follow%.g(%d+)$')
  if g then return 'follow', math.floor(tonumber(g)) end
  return nil
end

-- ===== 实例 =====
M.new = function(spec)
  spec = spec or {}
  local cfg = spec.config or {}
  local L = spec.layers
  local K = spec.kit
  local COPY = spec.copy or (cfg.COPY) or {}

  local function layerOf(name)
    if L and L.order then return L.order(name) end
    return 50
  end
  local S = {}
  S.order = layerOf

  local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
  local TH = cfg.THEME or {}
  local KIT = (cfg.NUM and cfg.NUM.UI_KIT) or {}
  local KITC = (cfg.NUM and cfg.NUM.UI_COL) or {}
  local COL = {
    card = TH.card or C(255, 255, 255, 255),
    ink = TH.textMain or C(255, 62, 74, 99),
    sub = TH.textSub or C(255, 74, 84, 100),
    dim = TH.textDim or C(255, 86, 95, 108),
    white = C(255, 255, 255, 255),
    green = cfg.COL_GREEN or C(255, 90, 220, 110),
    gold = TH.gold or C(255, 232, 200, 138),
    gray = cfg.COL_GRAY or C(255, 146, 158, 178),
    pair = { cfg.COL_CYAN, cfg.COL_ORANGE, cfg.COL_PURPLE, cfg.COL_GREEN },
  }
  COL.track = M.mix(COL.card, COL.dim, 0.22)
  S.COLOR = COL
  local KITV = {
    bg = KITC.btnBg or C(255, 250, 243, 253),
    text = KITC.btnText or COL.ink,
    minW = tonumber(KIT.MIN_W) or 96,
    minH = tonumber(KIT.MIN_H) or 56,
    pressDy = tonumber(KIT.PRESS_DY) or 4,
  }
  S.KIT = KITV

  S.copy = function(path)
    local v = M.resolve(COPY, path)
    if v == nil then v = M.resolve(M.TEXT, path) end
    return v
  end
  S.hasCopy = function(path) return M.resolve(COPY, path) ~= nil end
  S.pairColor = function(i)
    local t = COL.pair
    if not t or #t == 0 then return COL.gray end
    i = math.floor(tonumber(i) or 1)
    if i < 1 then i = 1 end
    return t[(i - 1) % #t + 1] or COL.gray
  end
  S.fontOf = function(design, k, device)
    local minF = M.FONT_MIN[device or 'pc'] or M.FONT_MIN.pc
    local r = math.floor((tonumber(design) or 16) * (k or 1) + 0.5)
    if r < minF then r = minF end
    return r
  end
  S.btnColor = function(st, accent)
    accent = accent or COL.gold
    if st == M.STATE.PRESS then return M.mix(KITV.bg, accent, 0.58) end
    if st == M.STATE.HOVER then return M.mix(KITV.bg, accent, 0.42) end
    if st == M.STATE.FOCUS then return M.mix(KITV.bg, accent, 0.36) end
    return M.mix(KITV.bg, accent, 0.24)
  end

  -- 节点工厂（真实 px）
  local function shape(key, x, y, w, h, color, s, layer, role, layout)
    local n = { key = key, name = key, layer = layer or M.LAYER.shape, tpl = 'cell',
      pos = { x, y }, size = { w, h }, color = color, role = role, layout = layout }
    if s then n.image = { s = s } end
    return n
  end
  local function label(key, x, y, w, str, font, color, layer, role, layout)
    local node
    if K and K.text then
      node = K.text { key = key, x = x, y = y, w = w, text = str, font = font,
        color = color, layer = layer or M.LAYER.text, align = 'Middle' }
      node.role = role
      node.layout = layout
    else
      local lines = select(2, tostring(str or ''):gsub('\n', '')) + 1
      local h = math.ceil(font * 1.45 + 6) * lines
      node = { key = key, name = key, layer = layer or M.LAYER.text, tpl = 'stext',
        pos = { x, y }, size = { w, h }, text = str, font = font, fcolor = color,
        bg = 0, align = 'Middle', valign = 'Middle', role = role, layout = layout }
    end
    return node
  end
  local function pill(key, x, y, w, h, color, layer, role, layout)
    local d = math.min(w, h)
    local body = math.max(2, w - d)
    local out = { shape(key .. 'B', x, y, body, h, color, 'rect', layer, role, layout) }
    out[#out + 1] = shape(key .. 'L', x - body / 2, y, d, d, color, 'circle', layer, role, layout)
    out[#out + 1] = shape(key .. 'R', x + body / 2, y, d, d, color, 'circle', layer, role, layout)
    return out
  end
  S.pill = pill
  S.shape = shape
  S.label = label

  -- 快捷消息胶囊几何（设计单位 → 真实 px）：6 颗居中
  S.chipRects = function(k)
    local n = #M.CATALOG
    local B = M.BAR
    local total = n * B.chipW + (n - 1) * B.chipGap
    local x0 = -total / 2 + B.chipW / 2
    local out = {}
    for i = 1, n do
      local m = M.CATALOG[i]
      out[i] = {
        id = m.id, code = m.code, kind = m.kind, kindCode = m.kindCode,
        text = S.copy(M.COPY_KEY.msg[m.id]) or m.text,
        x = (x0 + (i - 1) * (B.chipW + B.chipGap)) * k,
        y = B.chipY * k, w = B.chipW * k, h = B.chipH * k,
      }
    end
    return out
  end

  -- 默认提示文案
  S.defaultHint = function(ctx, k, device)
    local mobile = (device == 'mobile')
    local B = M.BAR
    if ctx.spectator then
      return S.copy(mobile and M.COPY_KEY.hintSpecM or M.COPY_KEY.hintSpecPc) or ''
    end
    if ctx.markMode then
      local fmt = S.copy(mobile and M.COPY_KEY.hintMarkM or M.COPY_KEY.hintMarkPc) or ''
      local ok, s = pcall(string.format, fmt, tonumber(ctx.aimCol) or 0)
      return ok and s or fmt
    end
    return S.copy(mobile and M.COPY_KEY.hintPlayerM or M.COPY_KEY.hintPlayerPc) or ''
  end

  -- ===== 主入口：ctx → nodes, hits =====
  -- ctx = {
  --   canvas = {W,H} 或 W,H；device='pc'|'mobile'；k=真实px/设计单位
  --   boardRects = {[1]={cx,cy,cols,rows,pitch,left,right,top,bottom}, [2]=...}（真实 px；由 view_arena 给）
  --   spectator = bool；myBoard = 1|2|nil
  --   markers = { {from,name,board,col,row,color,colorIdx,at}, ... }（已过滤过期）
  --   toasts  = { {from,name,text,color,at}, ... }（已过滤过期）
  --   emoteReady = bool；markReady = bool；markMode = bool；aimCol = n
  --   next = nil | {applied=bool, pending=bool, rect={x,y,w,h}}
  --   hint = nil|string（覆盖默认提示）
  --   hover/press/focus（hitId）；onHover/onPress/onActivate
  -- }
  S.nodes = function(ctx, o)
    o = o or ctx or {}
    ctx = ctx or {}
    local canvas = ctx.canvas or o.canvas or {}
    local W = tonumber(ctx.W or canvas.W or canvas[1]) or 1600
    local H = tonumber(ctx.H or canvas.H or canvas[2]) or 900
    local device = (ctx.device == 'mobile') and 'mobile' or 'pc'
    local k = tonumber(ctx.k) or math.min(W / M.BASE.W, H / M.BASE.H)
    if k < M.BASE.KMIN then k = M.BASE.KMIN elseif k > M.BASE.KMAX then k = M.BASE.KMAX end
    ctx.k = k
    ctx.device = device
    local hover = ctx.hover or o.hover
    local press = ctx.press or o.press
    local focus = ctx.focus or o.focus
    local onHover = ctx.onHover or o.onHover
    local onPress = ctx.onPress or o.onPress
    local onActivate = ctx.onActivate or o.onActivate
    local out, hits = {}, {}
    local B = M.BAR

    local function stateOf(hitId)
      if press ~= nil and press == hitId then return M.STATE.PRESS end
      if hover ~= nil and hover == hitId then return M.STATE.HOVER end
      if focus ~= nil and focus == hitId then return M.STATE.FOCUS end
      return M.STATE.NORMAL
    end

    -- ① 落点标记 overlay：组色轮廓 + 来源 P 号小签（只画在盘内，不写盘面）
    local markers = ctx.markers or {}
    local bRects = ctx.boardRects or {}
    for mi = 1, #markers do
      local mk = markers[mi]
      local bd = bRects[tonumber(mk.board) or 0]
      if bd and bd.cx and bd.cy and bd.cols and bd.rows then
        local col = math.floor(tonumber(mk.col) or 0)
        local row = math.floor(tonumber(mk.row) or 0)
        if col >= 1 and col <= bd.cols and row >= 1 and row <= bd.rows then
          local pitch = bd.pitch
          local cell = bd.cell or pitch * 0.9
          local cx = bd.cx + (col - 1 - (bd.cols - 1) / 2) * pitch
          local cy = bd.cy + ((bd.rows - 1) / 2 - (row - 1)) * pitch
          local color = mk.color or S.pairColor(mk.colorIdx or 1)
          local t = math.max(2, B.markerThick * k)
          local key = 'socMark' .. tostring(mk.from or mi) .. '_' .. tostring(mk.board) .. '_' .. col .. '_' .. row
          local half = cell / 2
          -- 四边轮廓（空心中框）；往墨色压一档，浅底上比纯亮组色更醒目（2026-12-14 L2 实测）
          local oc = M.mix(color, COL.ink, 0.16)
          out[#out + 1] = shape(key .. 'T', cx, cy + half + t / 2, cell + 2 * t, t, oc, 'rect', M.LAYER.overlay, M.ROLE.marker, 'marker')
          out[#out + 1] = shape(key .. 'B', cx, cy - half - t / 2, cell + 2 * t, t, oc, 'rect', M.LAYER.overlay, M.ROLE.marker, 'marker')
          out[#out + 1] = shape(key .. 'L', cx - half - t / 2, cy, t, cell, oc, 'rect', M.LAYER.overlay, M.ROLE.marker, 'marker')
          out[#out + 1] = shape(key .. 'R', cx + half + t / 2, cy, t, cell, oc, 'rect', M.LAYER.overlay, M.ROLE.marker, 'marker')
          -- 来源小签：'P2'（来源）+ 组色底 + 白字；贴目标格上方，顶行时贴下方
          local tagFont = S.fontOf(B.tagFont, k, device)
          local tagText = 'P' .. tostring(math.floor(tonumber(mk.from) or 0))
          local _, needW = M.textNeed(tagText, tagFont)
          local tagW = math.max(30 * k, needW + 2 * B.tagPad * k)
          local tagH = math.max(18 * k, tagFont * 1.45 + 4)
          local tx = math.max(bd.left + tagW / 2 + 1, math.min(bd.right - tagW / 2 - 1, cx))
          local ty = cy + half + t + tagH / 2 + 2 * k
          if ty + tagH / 2 > bd.top - 1 then
            ty = cy - half - t - tagH / 2 - 2 * k
          end
          if ty - tagH / 2 < bd.bottom + 1 then ty = bd.bottom + tagH / 2 + 1 end
          if ty + tagH / 2 > bd.top - 1 then ty = bd.top - tagH / 2 - 1 end
          local pn = pill(key .. 'Tag', tx, ty, tagW, tagH, M.mix(color, COL.ink, 0.12), M.LAYER.overlay, M.ROLE.markerTag, 'markerTag')
          for i = 1, #pn do out[#out + 1] = pn[i] end
          local tagNode = label(key .. 'TagT', tx, ty, tagW - 2, tagText, tagFont, COL.white,
            M.LAYER.overlay, M.ROLE.markerTag, 'markerTag')
          out[#out + 1] = tagNode
        end
      end
    end

    -- ② 情绪消息 toast：盘下专用条（y=-248 设计），只显示最新 maxDisplayToasts 条；不压棋盘/按钮
    local toasts = ctx.toasts or {}
    local show = {}
    local maxDisp = M.LIMIT.maxDisplayToasts or 2
    for i = math.max(1, #toasts - maxDisp + 1), #toasts do
      if toasts[i] then show[#show + 1] = toasts[i] end
    end
    if #show > 0 then
      local tf = S.fontOf(B.toastFont, k, device)
      local widths, total = {}, 0
      for i = 1, #show do
        local t = show[i]
        local str = t.text or ''
        local _, needW = M.textNeed(str, tf)
        local w = math.max(120 * k, math.min(420 * k, needW + 2 * B.toastPad * k + 14 * k))
        widths[i] = w
        total = total + w
      end
      total = total + (#show - 1) * B.toastGap * k
      local x = -total / 2
      for i = 1, #show do
        local t = show[i]
        local w = widths[i]
        local cx = x + w / 2
        local cy = B.toastY * k
        local bg = M.mix(t.color or COL.gold, COL.card, 0.66)
        local pn = pill('socToast' .. i, cx, cy, w, B.toastH * k, bg, M.LAYER.overlay, M.ROLE.toast, 'toast' .. i)
        for j = 1, #pn do out[#out + 1] = pn[j] end
        out[#out + 1] = label('socToast' .. i .. 'T', cx, cy, w - 10, t.text or '', tf, COL.ink,
          M.LAYER.overlay, M.ROLE.toast, 'toast' .. i)
        x = x + w + B.toastGap * k
      end
    end

    -- ③ 快捷情绪消息胶囊（6 颗；所有角色可见——观战者可发鼓励）
    local emoteReady = ctx.emoteReady ~= false
    local chips = S.chipRects(k)
    for i = 1, #chips do
      local c = chips[i]
      local hid = M.HIT.EMOTE_PREFIX .. c.id
      local st = stateOf(hid)
      local base
      if emoteReady then
        base = S.btnColor(st, COL.gold)
      else
        base = M.mix(COL.card, COL.gray, 0.28)
      end
      local dy = (st == M.STATE.PRESS) and -KITV.pressDy * k or 0
      local pn = pill('socChip' .. i, c.x, c.y + dy, c.w, c.h, base, M.LAYER.shape, M.ROLE.emote, 'chip')
      for j = 1, #pn do out[#out + 1] = pn[j] end
      out[#out + 1] = label('socChip' .. i .. 'T', c.x, c.y + dy, c.w - 8, c.text,
        S.fontOf(B.chipFont, k, device), emoteReady and COL.ink or COL.dim,
        M.LAYER.text, M.ROLE.emote, 'chip')
      local hw, hh = math.max(c.w, KITV.minW * k), math.max(c.h, KITV.minH * k)
      local node = {
        key = 'socChipHit' .. i, name = 'socChipHit' .. i, role = M.ROLE.emoteHit,
        layer = M.LAYER.hit, tpl = 'hit', pos = { c.x, c.y }, size = { hw, hh },
        hitId = hid, hitEnabled = true, container = true, layout = 'hit.' .. hid,
        cursor = {}, on = {},
      }
      if onHover then
        node.on.CursorEnter = function() onHover(hid, true) end
        node.on.CursorExit = function() onHover(hid, false) end
      end
      if onPress then
        node.on.CursorDown = function() onPress(hid, true) end
        node.on.CursorUp = function() onPress(hid, false) end
      end
      if onActivate then node.on.CursorClick = function() onActivate(hid) end end
      local kinds = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
      for j = 1, #kinds do if node.on[kinds[j]] then node.cursor[#node.cursor + 1] = kinds[j] end end
      out[#out + 1] = node
      hits[#hits + 1] = { id = hid, key = node.key, x = c.x, y = c.y, w = hw, h = hh, enabled = true, action = 'emote', msgId = c.id }
    end

    -- ④ 观战者「申请下一局」按钮（仅观战；位置由 view_arena 给 next.rect 真实 px）
    local nx = ctx.next
    if ctx.spectator and nx then
      local rect = nx.rect or { x = 0, y = B.nextY * k, w = B.nextW * k, h = B.nextH * k }
      local hid = M.HIT.NEXT
      local st = stateOf(hid)
      local applied = nx.applied == true
      local pending = nx.pending == true
      local txt
      if pending then txt = S.copy(M.COPY_KEY.nextPending) or '申请中…'
      elseif applied then txt = S.copy(M.COPY_KEY.nextApplied) or '已申请下一局 · 点取消'
      else txt = S.copy(M.COPY_KEY.nextRound) or '申请下一局' end
      local base
      if applied then base = M.mix(COL.card, COL.green, 0.45)
      elseif pending then base = M.mix(COL.card, COL.gray, 0.30)
      else base = S.btnColor(st, COL.gold) end
      local dy = (st == M.STATE.PRESS) and -KITV.pressDy * k or 0
      local pn = pill('socNextBtn', rect.x, rect.y + dy, rect.w, rect.h, base, M.LAYER.shape, M.ROLE.nextRound, 'nextRound')
      for j = 1, #pn do out[#out + 1] = pn[j] end
      out[#out + 1] = label('socNextBtnT', rect.x, rect.y + dy, rect.w - 14, txt,
        S.fontOf(B.nextFont, k, device), COL.ink, M.LAYER.text, M.ROLE.nextRound, 'nextRound')
      local hw, hh = math.max(rect.w, KITV.minW * k), math.max(rect.h, KITV.minH * k)
      local node = {
        key = 'socNextHit', name = 'socNextHit', role = M.ROLE.nextRoundHit,
        layer = M.LAYER.hit, tpl = 'hit', pos = { rect.x, rect.y }, size = { hw, hh },
        hitId = hid, hitEnabled = true, container = true, layout = 'hit.' .. hid,
        cursor = {}, on = {},
      }
      if onHover then
        node.on.CursorEnter = function() onHover(hid, true) end
        node.on.CursorExit = function() onHover(hid, false) end
      end
      if onPress then
        node.on.CursorDown = function() onPress(hid, true) end
        node.on.CursorUp = function() onPress(hid, false) end
      end
      if onActivate then node.on.CursorClick = function() onActivate(hid) end end
      local kinds = { 'CursorEnter', 'CursorExit', 'CursorDown', 'CursorUp', 'CursorClick' }
      for j = 1, #kinds do if node.on[kinds[j]] then node.cursor[#node.cursor + 1] = kinds[j] end end
      out[#out + 1] = node
      hits[#hits + 1] = { id = hid, key = node.key, x = rect.x, y = rect.y, w = hw, h = hh, enabled = true, action = 'nextRound' }
    end

    -- ⑤ 底部提示行（一行；PC/移动端/标记态/观战各自文案）
    local hint = ctx.hint or S.defaultHint(ctx, k, device)
    if hint and hint ~= '' then
      local hf = S.fontOf(B.hintFont, k, device)
      local txt = M.wrapText(hint, hf, B.hintW * k)
      out[#out + 1] = label('socHintT', 0, B.hintY * k, B.hintW * k, txt, hf, COL.sub,
        M.LAYER.hud, M.ROLE.hint, 'hint')
    end

    return out, hits
  end

  -- ===== 自检（社交层；预算 120）=====
  S.lint = function(nodes, o)
    o = o or {}
    local cv = o.canvas or {}
    local W = tonumber(cv.W or cv[1]) or 1600
    local H = tonumber(cv.H or cv[2]) or 900
    local k = math.min(W / M.BASE.W, H / M.BASE.H)
    if k < M.BASE.KMIN then k = M.BASE.KMIN elseif k > M.BASE.KMAX then k = M.BASE.KMAX end
    local minW, minH = KITV.minW * k, KITV.minH * k
    local issues = {}
    local list = nodes or {}
    local function add(code, key, msg) issues[#issues + 1] = { code = code, key = key, msg = msg } end
    if #list > (o.budget or 120) then add('S_BUDGET', '-', string.format('节点数 %d > 预算 %d', #list, o.budget or 120)) end
    local hits = {}
    for i = 1, #list do
      local n = list[i]
      local key = tostring(n.key or ('#' .. i))
      if n.text and n.text ~= '' then
        local font = n.font or 16
        local w = (n.size and n.size[1]) or 0
        local h = (n.size and n.size[2]) or 0
        local needH, best = M.textNeed(n.text, font, w)
        if w > 0 and best > w + 0.01 then add('S_TEXT_W', key, string.format('单行超宽：需 %.1f > 框宽 %.1f', best, w)) end
        if h > 0 and needH > h + 0.01 then add('S_TEXT_H', key, string.format('文字框高不够：需 %.1f > %.1f', needH, h)) end
        if n.fcolor ~= nil and M.isRed(n.fcolor) then add('S_RED', key, '红字') end
      end
      if n.tpl == 'hit' then
        hits[#hits + 1] = n
        if n.hitId == nil or n.hitId == '' then add('S_HIT_ID', key, '热区缺 hitId') end
        local sz = n.size or {}
        if (sz[1] or 0) + 0.01 < minW or (sz[2] or 0) + 0.01 < minH then
          add('S_HIT_SIZE', key, string.format('热区 %.1fx%.1f < 下限 %.1fx%.1f', sz[1] or 0, sz[2] or 0, minW, minH))
        end
      end
    end
    for i = 1, #hits do for j = i + 1, #hits do
      if M.overlap(hits[i], hits[j]) > 0 then add('S_HIT_OVERLAP', hits[i].key .. ' x ' .. hits[j].key, '热区重叠') end
    end end
    return issues
  end

  return S
end

return M
