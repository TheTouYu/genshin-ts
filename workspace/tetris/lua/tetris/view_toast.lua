--[[==========================================================================
  tetris/view_toast.lua —— 成就通知卡（顶部居中横幅）的**纯描述**（v6.49）
  ----------------------------------------------------------------------------
  为什么要它：成就现在由服务端记账（`changeAchievementProgressTally`），玩家在局内
  完全看不到任何反馈——点开说明页、消掉 10 行、让纳西妲接管，屏幕上什么都不发生。
  用户 2026-11-29 的要求：「把通知系统做好，然后做好对应优化，最后接入成就」。

  分工（**谁能判定「达成」谁就负责发**）：
    · 服务端 = 真相：它才知道这次 tally 有没有把进度推过线（客户端不知道「是不是第一次」）。
      所以记账成功后由服务端 `sendSignalToClientScript('tetris_ach_toast', 玩家, id)` 定向推送；
    · 客户端 = 只负责画：收到推送就排队播一张卡，**从不自己判定完成**（否则失败/重开都会弹）。
    · 文案（名称/描述/稀有度）在 copy.lua 的 M.ACH 里，信号只带 id（不从服务器搬字符串）。

  两条真机限制（照抄 view_skill 的教训，别再踩）：
    ① 引擎的 imageColor A 通道不可靠 ⇒ 卡面/强调条一律**不透明预混色**，不叠半透明；
    ② textbox 高度低于 K.textMinH(font, lines) 会 fits=false 整条不画 ⇒ 高度走 K.textMinH。

  动效：下滑 0.25s（三次缓出）→ 停 2.2s → 上滑 0.35s → 间隔 0.3s 再播下一张。
  帧驱动（不依赖 Tween）：每帧只改 y，节点数恒定（7 个）⇒ render.apply 走增量不重建。

  契约：Lua 5.3；不 require 任何 tetris 模块；不 print；不调引擎；文案只从 opts / 注入的 copy 读。
  验证：node scripts/py.mjs tests-lua/run_l0_win.py --only view_toast
=========================================================================]]

local M = {}

M.VERSION = 'v6.49-toast'

M.LAYER = { card = 'toast' }         -- 语义层号来自 view_layers（toast=80，压在 touch 之上）

local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
M.C = C

-- 稀有度三档：编辑器里普通成就的 f7 字段（**缺省 = 耀金**、1 = 星银、2 = 辉铜）。
-- 卡面用不透明预混色（白底向强调色混 8%），强调条用纯强调色。
M.RARITY = {
  gold = { key = 'gold', label = '耀金', accent = C(255, 214, 168, 74),
    fill = C(255, 255, 250, 240), ink = C(255, 92, 66, 30), sub = C(255, 150, 118, 62) },
  silver = { key = 'silver', label = '星银', accent = C(255, 150, 166, 186),
    fill = C(255, 250, 252, 253), ink = C(255, 58, 74, 90), sub = C(255, 120, 136, 152) },
  bronze = { key = 'bronze', label = '辉铜', accent = C(255, 178, 124, 86),
    fill = C(255, 253, 247, 240), ink = C(255, 100, 64, 40), sub = C(255, 154, 116, 84) },
}

-- 编辑器稀有度码 → 调色板（2 = 辉铜、1 = 星银、其它 = 耀金；缺省即耀金是官方口径）
function M.rarityOf(code)
  code = tonumber(code) or 0
  if code == 1 then return M.RARITY.silver end
  if code == 2 then return M.RARITY.bronze end
  return M.RARITY.gold
end

-- 几何（设计单位；手机上整体乘 k = cfg.viewScale）
-- 几何（设计单位；手机上整体乘 k = cfg.viewScale）。
-- edge=26：卡顶离画布上缘要留得能"看出来"——14 在出图上跟画布边糊成一片（v6.49 实测）；
-- topClear=60：顶栏「结算」键占 16..50（高 34），卡顶必须在 56 以外，否则窄画布上盖住它。
M.GEO = { w = 560, h = 92, edge = 26, topClear = 60, padX = 28, accentW = 6, accentGap = 22,
  titleDy = 22, nameDy = -14, rarInset = 34, radius = 18 }

-- 动效时长（秒）；gap 是两张卡之间的空档
M.TIME = { inT = 0.25, holdT = 2.2, outT = 0.35, gapT = 0.3 }

-- 阶段推进：输入当前阶段与已过时间，返回 { phase, t, done }
function M.advance(phase, t, d)
  d = tonumber(d) or 0
  t = (tonumber(t) or 0) + d
  if phase == 'in' then
    if t >= M.TIME.inT then return { phase = 'hold', t = t - M.TIME.inT } end
    return { phase = 'in', t = t }
  elseif phase == 'hold' then
    if t >= M.TIME.holdT then return { phase = 'out', t = t - M.TIME.holdT } end
    return { phase = 'hold', t = t }
  elseif phase == 'out' then
    if t >= M.TIME.outT then return { phase = 'gap', t = t - M.TIME.outT } end
    return { phase = 'out', t = t }
  elseif phase == 'gap' then
    if t >= M.TIME.gapT then return { phase = 'next', t = 0 } end
    return { phase = 'gap', t = t }
  end
  return { phase = 'idle', t = 0 }
end

-- 滑动位移（画布 y 向上为正）：入场从画布上方压下来，退场上滑出去
function M.slide(phase, t, h)
  local H = (tonumber(h) or 0) * 1.25
  if phase == 'in' then
    local p = math.min(1, math.max(0, (tonumber(t) or 0) / M.TIME.inT))
    local ease = 1 - (1 - p) * (1 - p) * (1 - p)          -- 三次缓出
    return (1 - ease) * H
  elseif phase == 'out' then
    local p = math.min(1, math.max(0, (tonumber(t) or 0) / M.TIME.outT))
    return p * p * H                                      -- 二次缓入（越走越快）
  end
  -- 🔴 v6.50（用户 2026-11-29 试玩反馈①「悬停一会然后上移之后，本应该消失，但是又卡住停一会」）：
  -- 这里原来一律 return 0 ⇒ `out` 结束进入 `gap`（0.3s 空档）时，位移从 H **跳回 0**，
  -- 也就是卡片上滑出场后又整张回到静止位停 0.3s，然后才被 clear —— 用户看到的「卡住」。
  -- gap 与 idle 都属于「本帧不该看见」，必须停在画布外。
  if phase == 'gap' or phase == 'idle' then return H end
  return 0
end

M.new = function(spec)
  spec = spec or {}
  local K = assert(spec.kit, 'view_toast: 需要 spec.kit（view_kit）')
  local L = assert(spec.layers, 'view_toast: 需要 spec.layers（view_layers）')
  for _, name in pairs(M.LAYER) do L.order(name) end       -- 层名写错当场报错
  local COPY = spec.copy or {}
  local ACH = COPY.ACH or {}
  local TXT = ACH.toast or {}
  local S = {}

  -- 布局：卡片宽 = min(560, 画布宽 × 76%)（手机上 76% 是用户定的：别贴边、也给两侧留视线）
  -- 顶距 = `M.GEO.edge`，但**必须让开顶栏那颗「结算」键**（它占 16..50，键高 34）——
  -- 手机 4:3 上卡片原本压在结算键上（v6.49 出图实锤：卡片右端盖住「结算 · 剩 0:28」）。
  S.layout = function(W, H, scale, device)
    W, H = tonumber(W) or 1600, tonumber(H) or 900
    local k = (device == 'mobile') and (tonumber(scale) or 1) or 1
    local w = math.min(M.GEO.w, (W * 0.76) / k) * k
    local h = M.GEO.h * k
    local edge = math.max(M.GEO.edge, M.GEO.topClear) * k
    local y = H / 2 - edge - h / 2
    local function f(d)
      local r = math.floor(d * k + 0.5)
      if r < 12 then r = 12 end
      return r
    end
    return { x = 0, y = y, w = w, h = h, k = k, f = f, device = (device == 'mobile') and 'mobile' or 'pc' }
  end

  -- 条目解析：id → { id, name, desc, rarity, extreme }；未知 id 也要出卡（宁可名字降级，不能静默不弹）
  S.item = function(id)
    id = tonumber(id) or 0
    local e = ACH[id]
    if type(e) ~= 'table' then
      return { id = id, name = TXT.unknown or '成就达成', desc = '', rarity = M.RARITY.gold,
        extreme = false }
    end
    return { id = id, name = e.name or TXT.unknown or '成就达成', desc = e.desc or '',
      rarity = M.rarityOf(e.rarity), extreme = e.extreme == true }
  end

  -- 主入口：opts = { canvas={W,H}, device, scale, id, phase, t, queue }
  --   返回恒定 7 个节点（胶囊 3 + 强调条 1 + 三行字 3），行内容随条目变、位置随 phase 变。
  S.toast = function(o)
    o = o or {}
    local W, H = (o.canvas or { 1600, 900 })[1] or 1600, (o.canvas or { 1600, 900 })[2] or 900
    local LY = S.layout(W, H, o.scale, o.device)
    local k = LY.k
    local it = S.item(o.id)
    local R = it.rarity
    local phase = o.phase or 'hold'
    local dy = M.slide(phase, o.t, LY.h)
    local x, y = LY.x, LY.y + dy
    local out = {}
    local function push(list) for i = 1, #list do out[#out + 1] = list[i] end end

    -- 卡面（圆角矩形：中段横条 + 左右竖条 + 四角圆，共 7 节点）。
    -- 早先用 K.pill（两端半圆）⇒ 卡是"药丸"形；用户反馈「圆角好看一点」后改成 rrect，
    -- 圆角半径 18（缩放后 18k），视觉上是卡片而不是胶囊。
    push(K.rrect { key = 'achCard', x = x, y = y, w = LY.w, h = LY.h, r = M.GEO.radius * k,
      color = R.fill, layer = M.LAYER.card })

    -- 左强调条（稀有度色；纯色不透明）。两条踩过的坑都记在这：
    --   ① 别带 image 字段 —— 纯色块只写 tpl='cell' + color（同 `view_board.lua:61-64`），
    --      多写 image={s='rect'} 渲染器不认；
    --   ② **pos 必须是数组** `{x, y}` —— 写成 `{x=…, y=…}` 渲染器读 pos[1]/pos[2] 得到 nil→0，
    --      条子会跑到屏幕正中（v6.49 第一版出图就有一条 6×66 的竖线落在棋盘中间）。
    local aw = M.GEO.accentW * k
    out[#out + 1] = { key = 'achAccent', name = 'achAccent', layer = M.LAYER.card, tpl = 'cell',
      pos = { x - LY.w / 2 + M.GEO.accentGap * k, y },
      size = { aw, LY.h - 26 * k }, color = R.accent }

    -- 第一行：标题（普通 = 「成就达成」，极致 = 「极致成就达成」）
    -- 注意 K.text 的 pos 是**框中心**（`align` 只决定框内文字怎么对齐），所以左对齐的框要
    -- 用「左缘 + 框宽/2」算中心 —— 直接把左缘当中心传，文字会跑到卡片外面去（v6.49 首图踩过）。
    local title = it.extreme and (TXT.extreme or '极致成就达成') or (TXT.title or '成就达成')
    local padL = x - LY.w / 2 + M.GEO.padX * k + 12 * k      -- 内容左缘
    local tw = LY.w - 150 * k
    out[#out + 1] = K.text { key = 'achTitle', x = padL + tw / 2, y = y + M.GEO.titleDy * k,
      w = tw, text = title, font = LY.f(14), color = R.accent,
      align = 'Left', layer = M.LAYER.card }

    -- 第二行：成就名（主信息，最大字号）
    local nw = LY.w - 160 * k
    out[#out + 1] = K.text { key = 'achName', x = padL + nw / 2, y = y + M.GEO.nameDy * k,
      w = nw, text = it.name, font = LY.f(23), color = R.ink,
      align = 'Left', layer = M.LAYER.card }

    -- 右端：稀有度标签（＋排队数，多于一张时提示「还有 N 个」）
    local qn = tonumber(o.queue) or 0
    local rar = R.label
    if qn > 0 then rar = rar .. ' +' .. tostring(qn) end
    local rw = 150 * k
    local rarRight = x + LY.w / 2 - M.GEO.rarInset * k
    out[#out + 1] = K.text { key = 'achRar', x = rarRight - rw / 2,
      y = y, w = rw, text = rar, font = LY.f(13), color = R.accent,
      align = 'Right', layer = M.LAYER.card }

    return out
  end

  -- 卡片外接矩形（给审计/单测；dy 由 phase 决定）
  S.bounds = function(o)
    local W, H = (o.canvas or { 1600, 900 })[1] or 1600, (o.canvas or { 1600, 900 })[2] or 900
    local LY = S.layout(W, H, o.scale, o.device)
    local y = LY.y + M.slide(o.phase, o.t, LY.h)
    return { x1 = LY.x - LY.w / 2, x2 = LY.x + LY.w / 2,
      y1 = y - LY.h / 2, y2 = y + LY.h / 2, w = LY.w, h = LY.h }
  end

  return S
end

return M
