--[[==========================================================================
 tetris/view_fx.lua —— 多人对局屏的**表现层特效**（纯描述：事件 + 时间 → node 数组）
 ----------------------------------------------------------------------------
 只回答一个问题：「这一帧该在哪个矩形/圆里画什么颜色、透明度多少」。
 不创建控件、不读引擎时间、不 require 任何 tetris 模块（config/layers 由 spec 注入）。

 为什么单独一层（task-1 的三条设计依据）：
   ① **几何必须与棋盘同源**。特效是"第 3、4 行整行闪白"，行心 y 若自己再算一遍，
      只要 pitch/行数 一变就跟棋子错位 1~2px，肉眼读作"闪白歪了"。本模块只吃
      view_board 那套格心公式（x=(col+0.5-半宽)·pitch，y 从顶行往下），由调用方传
      board={cx,cy,cols,rows,pitch,cell}，不复制任何数值。
   ② **红线：不许红**。用户 2026-12-07 明确否掉"红色块 / 红描边"当碰撞反馈
      （多人设计 v7 §13 G14：改闪白 + 轻抖 + 音效）。所以本模块的颜色表里
      **没有红**：闪白 = 纯白，技能光环 = 注入的主题色（纳西妲草绿）。
      测试里有一条硬断言：任何节点的 RGB 都不允许落在"红区"。
   ③ **时长/透明度是单一数值源**。M.DUR / M.PEAK / M.SHAKE 三张表是全部时序与强度的
      唯一出处；三个场景（消行 / 碰撞 / 技能）只选表项，不再各自写 0.24/0.18。

 三个效果（对应 task-1 判据的 fx-clear / fx-collide / fx-skill）：
   clear   消行闪白：每条被消的整行一条白带（格高）+ 上下两条**描金亮边**。
           快起（0.12 段）→ 平台 → 陡收，观感是"啪一下亮、立刻退"。
           为什么是金边不是外发光：本工程底是浅色、盘面近白，纯白带**没有边**，静态一帧
           读作"这几行褪色了"；白管"亮"、金管"边"（2026-12-07 出图两版对比后定的）。
   collide 碰撞闪白 + 轻抖：每个接触**方块**格一块白 + 一圈白环 + 接触面中点一枚冲击星，
           外加 shake() 给出的位移序列 —— 只抖棋盘组，不抖全屏（全屏抖会让人晕）。
           ⚠ 传进来的必须是**方块格**：空格底色近白，白闪压上去 = 没有（出图实测）。
   aura    技能释放光环：一圈主题色环由内向外扩 + 四片绕行的叶子 + 一层压在格子下的淡底光。
           中心与基准半径 R 由调用方给（默认围绕该对活动块的中心）。

 单次特效的节点数上限（M.CAP）：clear ≤ 12（= 4 行 × 3 节点）、collide ≤ 14、aura = 8。
 理由：真机实例上限约 430，对局屏常驻约 240，留给瞬态特效的预算只有几十个；
 4 对同时消行时 clear 是 4×12=48 —— 仍在上限内，但不能再随手加节点。

 对外 API（S = view_fx.new{ config, layers, audio? , skillColor? }）
   S.clear{o}       消行闪白   o = { board, rows={0基行号}, t, dur?, peak?, color?, rimColor? }
   S.collide{o}     碰撞闪白   o = { board, cells={{col,row}}（**方块格**）, t, dur? }
   S.aura{o}        技能光环   o = { x, y, R, t, dur?, color? }
   S.shake{o}       轻抖位移   o = { t, amp?, dur?, freq? } → dx, dy（加到棋盘组）
   S.env(t,dur,peak,shape)    时间包络（'clear'|'hit'|'ring'），单独可断言
   S.cellCenter(board,col,row) 格心（与 view_board 同一公式）
   S.sfxFor(kind, lines)      该播哪条音（id 来自注入的 audio 表；没注入返回 nil）
   S.isRed(color)             红区判据（红线守卫）
   board = { cx, cy, cols, rows, pitch, cell }（画布中心原点、y 向上）

 接触反馈口径（2026-12-07 用户裁决）：**被托住/被挡不画常驻描边或光圈**（「这个圆圈好土好丑」）。
   接触那一帧调 S.collide{o}（方块格闪白 + 白环 + 冲击星）+ S.shake{o}（3px 轻抖），
   音效取 S.sfxFor('collide')（audio 表注入；0.151s 轻击）。静态帧不保留任何环。

 接线配方（下一轮接 main.lua 时照这条走，不要再给 fx.lua 加一套池）：
   触发（消行 / 碰撞 / 技能）→ S.xxx{o} 拿到节点表 → R.spawn(nodes)
   每帧：t = t + dt；env 还 >0 就再 spawn 一次（render 按 key 增量改位置/颜色）；
        env 归零 → R.despawn(keys)。
   为什么不走 fx.lua 的对象池：fx.lua 是**单机**的全局池（59+4 个控件），多人盘要按盘各一套，
   而 render.spawn/despawn 本来就是为"临时贴片"设计的（见 render.lua 里那段注释）——
   两套池并存只会让人不知道该用哪套。**也不要**用 R.apply 整屏重排：那会把棋盘 200 格颜色重置。

 契约：Lua 5.3；不 print；不调用引擎 API；chunk 顶层只有表与函数。
 ========================================================================]]

local M = {}

M.VERSION = 'v1.0-mpfx'

-- ===== 时序与强度（唯一数值源；改观感只改这里）=====
-- clear：0.28s。为什么是 0.28：现网单机消行闪白 FLASH={0.10,0.13,0.17,0.22}（1/2/3/4 行），
-- 多人盘更宽、行更多，统一取 0.28 让"整行亮"能被看见，同时短于一次重力拍（Lv1 0.5s），
-- 不会跟下一次落块混在一起。峰值见 M.PEAK（0.80：留 20% 块色，读作"被点亮"而不是"空了"）。
M.DUR = { clear = 0.28, hit = 0.18, aura = 0.55 }
-- 峰值 0.80（不是 0.90）：0.90 时块色只剩 10% ⇒ 静态一帧读作"这两行是空的"，
-- 0.80 留 20% 块色，读作"这两行被点亮"。0.90 出过图，用户视角看不出底下还有块。
M.PEAK = { clear = 0.80, hit = 0.82, aura = 0.85 }

-- 轻抖：振幅 3px、0.16s、38Hz。判据来自现网 startShake（用户 2026-11-30 反馈"抖得太狠"之后
-- 收敛到个位数像素）——多人盘比单盘宽，同样的振幅在视觉上更明显，所以取现网下限。
M.SHAKE = { amp = 3, dur = 0.16, freq = 38 }

-- 光环几何比例（相对半径 R）：
--   R0/R1 = 环的起止半径倍率；glow = 底光直径倍率；leaf = 四片叶子的绕行半径与直径倍率
-- 为什么只有一圈环（原设计两圈）：两圈环在 t=0 时直径差不到一倍，叠在活动块上会读成"靶心"，
-- 内圈还正好压在块上。改成"一圈外扩 + 四片叶子 + 底光"，观感是"往外荡开"。
M.AURA = { R0 = 0.62, R1 = 1.00, glow = 1.55, leaf = 0.86, leafD = 0.10, leaves = 4 }

-- 节点数上限（每次特效；保护 430 实例上限，见头注释）
M.CAP = { clear = 12, hit = 14, aura = 8 }

-- 消行闪白的"亮边"厚度（px）。为什么需要它：本工程的底是浅色（#EEF9FF）、棋盘面近白、
-- 格子缝也是浅蓝 —— **纯白闪在浅底上没有边**，静态一帧读起来像"这几行褪色了"，
-- 用户第一眼会问"闪白在哪"。解决方式不是把 alpha 拉满（那会把块色洗掉），而是给每条
-- 被消的行加两条**描金细边**（THEME.gold）：白是"亮"，金是"边"，浅底上两者都成立的组合。
M.CLEAR_RIM = 3

-- 层号键（语义层名，来自 view_layers；写错当场报错）
-- 闪光/白带/环压在所有棋盘内容之上（hud=40 > board=30）——它们本来就是"盖在画面上的光"。
M.LAYER = 'hud'
-- 底光**必须压在格子之下**（plate=25 < board=30）：压在格子上会把活动块的颜色洗掉，
-- 压在格子下就只剩"块周围的辉光"，2026-12-07 出图对比后定的。
M.LAYER_GLOW = 'plate'

-- 形状：白带用矩形，环用 ring 图元（引擎六类代理图元之一，同 main.lua:79 BG_IMG）
M.SHAPE = { band = 'rect', ring = 'ring', disc = 'circle' }

M.new = function(spec)
  spec = spec or {}
  local cfg = spec.config or {}
  local L = spec.layers
  local S = {}

  local function order()
    if L and L.order then return L.order(M.LAYER) end
    return 40
  end
  if L and L.order then L.order(M.LAYER) end     -- 层名写错当场报错
  if L and L.order then L.order(M.LAYER_GLOW) end

  local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
  local function parts(c)
    local v = c or 0
    if v < 0 then v = v + 4294967296 end
    return math.floor(v // 16777216) % 256, (v // 65536) % 256, (v // 256) % 256, v % 256
  end
  local function clamp01(x) if x < 0 then return 0 elseif x > 1 then return 1 end return x end

  -- ===== 颜色（**没有红**）=====
  -- 闪白 = 纯白。为什么不复用 CFG.COL_EMPTY(252,253,255)：它带一点点蓝，压在棋盘白面上
  -- 几乎看不出来（白压白）。纯白 + 高 alpha 才有"亮"的观感。
  S.COL_FLASH = C(255, 255, 255, 255)
  -- 技能环色 = 小草神绿。**不能用 MODE_THEME.coop.accent**：那是冰蓝（D_ICE 143,216,240，
  -- 双人合作模式的模式色），2026-12-07 出图实测环是青的 —— 与"草绿徽章"的设计口径不符。
  -- 单一来源是 view_skill.COLOR.green（(127,207,106)，官方 Q 图标那套绿），由 spec.skillColor 注入；
  -- 缺省写同一个值，保证没有注入时也不会冒出别的颜色。
  S.COL_LEAF = spec.skillColor or C(255, 127, 207, 106)
  -- 描金边色：THEME.gold（原神 UI 的奶油金）。缺省同值。
  S.COL_RIM = (cfg.THEME and cfg.THEME.gold) or C(255, 232, 200, 138)
  S.COL_WHITE = C(255, 255, 255, 255)

  -- ===== 时间包络（纯函数，测试逐点断言）=====
  -- shape: 'clear' 快起-平台-陡收 | 'hit' 快起-线性收 | 'ring' 缓出
  -- 返回 0..peak。t<0 或 t>=dur ⇒ 0（不画/已结束），调用方据此判断"这帧还有没有它"。
  S.env = function(t, dur, peak, shape)
    t = tonumber(t) or 0
    dur = tonumber(dur) or 0
    peak = tonumber(peak) or 0
    if dur <= 0 or peak <= 0 then return 0 end
    if t < 0 or t >= dur then return 0 end
    local p = t / dur
    if shape == 'clear' then
      local atk = 0.12
      if p < atk then return peak * (p / atk) ^ 0.6 end
      if p < 0.60 then return peak end
      return peak * (1 - (p - 0.60) / 0.40) ^ 1.4
    elseif shape == 'hit' then
      local atk = 0.18
      if p < atk then return peak * (p / atk) end
      return peak * (1 - (p - atk) / (1 - atk)) ^ 1.2
    end
    return peak * (1 - p) ^ 1.2                     -- 'ring'（缓出，越扩越淡）
  end

  -- ===== 棋盘几何（与 view_board 同一套格心公式）=====
  -- board = { cx, cy, cols, rows, pitch, cell }，坐标是**画布中心原点、y 向上**
  -- （与 view_skill / view_settle 同口径；控件层 SetAnchoredPosition 直接吃这组数）。
  -- col/row 均为 0 基：col 0 = 最左列，row 0 = 顶行。
  S.cellCenter = function(board, col, row)
    local b = board or {}
    local pitch = b.pitch or 30
    local cols = b.cols or 10
    local rows = b.rows or 20
    local cx = b.cx or 0
    local cy = b.cy or 0
    return cx - (cols * pitch) / 2 + (col + 0.5) * pitch,
      cy + (rows * pitch) / 2 - (row + 0.5) * pitch
  end
  S.boardW = function(board) return (board.cols or 10) * (board.pitch or 30) end
  S.boardH = function(board) return (board.rows or 20) * (board.pitch or 30) end

  local function node(key, x, y, w, h, color, shape, extra)
    local n = { key = key, name = key, layer = M.LAYER, tpl = 'cell',
      pos = { x, y }, size = { w, h }, color = color }
    if shape then n.image = { s = shape } end
    if extra then for k, v in pairs(extra) do n[k] = v end end
    return n
  end

  -- 带 alpha 的纯白 / 主题色
  local function withA(base, a)
    local _, r, g, b = parts(base)
    return C(math.floor(clamp01(a) * 255 + 0.5), r, g, b)
  end
  S.withA = withA

  -- ===== ① 消行闪白 =====
  -- o = { board=, rows={0基行号,…}, t=, dur=(可选), peak=(可选), keyPrefix=, color=, rimColor= }
  -- 每条行 3 个节点：主带（格高，alpha=env）+ 上下两条描金亮边（alpha=env*0.95）。
  -- 行数超过 M.CAP.clear/3 时截断（防御：4 行以上本来就看不见差别，节点预算也不够）。
  S.clear = function(o)
    o = o or {}
    local board = assert(o.board, 'view_fx.clear: 需要 o.board')
    local rows = o.rows or {}
    local dur = o.dur or M.DUR.clear
    local peak = o.peak or M.PEAK.clear
    local a = S.env(o.t or 0, dur, peak, 'clear')
    local out = {}
    if a <= 0.004 then return out end
    local pitch = board.pitch or 30
    local cell = board.cell or (pitch - 2)
    local bw = S.boardW(board)
    local kp = o.keyPrefix or 'fxClear'
    local maxRows = math.floor(M.CAP.clear / 3)
    local rim = o.rimColor or S.COL_RIM
    local edge = cell / 2 + 1
    for i = 1, math.min(#rows, maxRows) do
      local r = rows[i]
      local _, y = S.cellCenter(board, 0, r)
      out[#out + 1] = node(kp .. 'Band' .. i, board.cx or 0, y, bw + 6, cell,
        withA(o.color or S.COL_FLASH, a), M.SHAPE.band)
      out[#out + 1] = node(kp .. 'RimT' .. i, board.cx or 0, y + edge, bw + 10, M.CLEAR_RIM,
        withA(rim, a * 0.95), M.SHAPE.band)
      out[#out + 1] = node(kp .. 'RimB' .. i, board.cx or 0, y - edge, bw + 10, M.CLEAR_RIM,
        withA(rim, a * 0.95), M.SHAPE.band)
    end
    return out
  end

  -- ===== ② 碰撞闪白（+ 抖动序列由 S.shake 提供）=====
  -- o = { board=, cells={{col,row},…}（0 基）, t=, dur=, peak=, keyPrefix= }
  -- 每个接触格：1 块白（格 + 4px，压住格缝）+ 1 圈白环（直径 = 格 × 0.92，alpha × 0.55）。
  -- 为什么不给整块画描边：多人盘上同时有 4 个活动块，描边会跟"对色"编码抢辨识度；
  -- 闪白只在**接触点**出现，读作"这里碰上去了"。
  S.collide = function(o)
    o = o or {}
    local board = assert(o.board, 'view_fx.collide: 需要 o.board')
    local cells = o.cells or {}
    local dur = o.dur or M.DUR.hit
    local peak = o.peak or M.PEAK.hit
    local a = S.env(o.t or 0, dur, peak, 'hit')
    local out = {}
    if a <= 0.004 then return out end
    local pitch = board.pitch or 30
    local cell = board.cell or (pitch - 2)
    local kp = o.keyPrefix or 'fxHit'
    local n = math.min(#cells, math.floor((M.CAP.hit - 1) / 2))
    for i = 1, n do
      local c = cells[i]
      local x, y = S.cellCenter(board, c[1], c[2])
      out[#out + 1] = node(kp .. 'Cell' .. i, x, y, cell + 4, cell + 4,
        withA(o.color or S.COL_FLASH, a), M.SHAPE.band)
      out[#out + 1] = node(kp .. 'Ring' .. i, x, y, cell * 0.92, cell * 0.92,
        withA(o.color or S.COL_FLASH, a * 0.55), M.SHAPE.ring)
    end
    -- 冲击星：落在接触面的中点（= 传入格子的重心）。静态一帧里它是唯一能读出"这里撞上了"
    -- 的东西（抖动是运动效果，截图里看不见）——四角星是这套 UI 的既有语汇（BG_IMG fourstar）。
    if n >= 2 then
      local sx, sy = 0, 0
      for i = 1, n do
        local cx, cy = S.cellCenter(board, cells[i][1], cells[i][2])
        sx, sy = sx + cx, sy + cy
      end
      sx, sy = sx / n, sy / n
      local d = cell * 0.92
      out[#out + 1] = node(kp .. 'Star', sx, sy, d, d,
        withA(o.color or S.COL_FLASH, a * 0.95), 'fourstar')
    end
    return out
  end

  -- ===== ③ 技能释放光环 =====
  -- o = { x=, y=（中心，画布中心原点）, R=（基准半径，像素）, t=, dur=, keyPrefix=, color= }
  -- 三件（共 1+1+4 = 6 个节点）：
  --   ① 底光：固定直径的大圆，alpha 很淡，**压在格子下面**（见 M.LAYER_GLOW 的理由）
  --   ② 主环：一圈由 R0 扩到 R1 的 ring，alpha 缓出
  --   ③ 四片叶：沿 45°/135°/225°/315° 排开的小圆点（纳西妲＝草神，叶子是她的语汇），
  --      随光环一起向外推一点，alpha 比主环淡（它是陪衬，不是主体）
  S.aura = function(o)
    o = o or {}
    local x, y = o.x or 0, o.y or 0
    local R = o.R or 120
    local dur = o.dur or M.DUR.aura
    local peak = o.peak or M.PEAK.aura
    local p = clamp01((o.t or 0) / dur)
    local a = S.env(o.t or 0, dur, peak, 'ring')
    local out = {}
    if a <= 0.004 then return out end
    local col = o.color or S.COL_LEAF
    local kp = o.keyPrefix or 'fxAura'
    local A = M.AURA
    local g = node(kp .. 'Glow', x, y, 2 * R * A.glow, 2 * R * A.glow,
      withA(col, a * 0.14), M.SHAPE.disc)
    g.layer = M.LAYER_GLOW
    out[#out + 1] = g
    local dRing = 2 * R * (A.R0 + (A.R1 - A.R0) * p)
    out[#out + 1] = node(kp .. 'Ring', x, y, dRing, dRing, withA(col, a * 0.90), M.SHAPE.ring)
    local orbit = R * (A.leaf + 0.10 * p)
    local dLeaf = R * A.leafD
    for i = 1, A.leaves do
      local ang = math.rad(45 + 90 * (i - 1))
      out[#out + 1] = node(kp .. 'Leaf' .. i, x + math.cos(ang) * orbit, y + math.sin(ang) * orbit,
        dLeaf, dLeaf, withA(col, a * 0.75), M.SHAPE.disc)
    end
    return out
  end

  -- ===== 轻抖（纯函数：t → dx, dy）=====
  -- 衰减线性，x/y 用不同频率（避免整块斜着平移的"幻灯片感"）。
  -- 调用方把 (dx,dy) 加到**棋盘组**的位置上；不要加到全屏（会连 HUD 一起晃）。
  S.shake = function(o)
    o = o or {}
    local t = tonumber(o.t) or 0
    local dur = tonumber(o.dur) or M.SHAKE.dur
    local amp = tonumber(o.amp) or M.SHAKE.amp
    local freq = tonumber(o.freq) or M.SHAKE.freq
    if t < 0 or t >= dur or amp <= 0 then return 0, 0 end
    local k = 1 - t / dur
    return math.sin(t * freq) * amp * k, math.cos(t * freq * 0.8) * amp * k * 0.8
  end

  -- 一次碰撞的"整套"：闪白节点 + 抖动参数（调用方按同一 t 取位移）
  S.hitBurst = function(o)
    o = o or {}
    local nodes = S.collide(o)
    return nodes, { t = o.t or 0, dur = o.dur or M.DUR.hit,
      amp = o.amp or M.SHAKE.amp }
  end

  -- ===== 音效（只选"哪一条"，不播放）=====
  -- 用户口径（2026-12-07 task-1 红线②）：碰撞反馈 = 闪白 + 轻抖 + **音效**，不许用红块。
  -- 这里只回答"该播哪一条"，id 全部来自 audio.lua 的单源表（spec.audio 注入）——
  -- 本模块**不写任何数字 id**，否则就是第五例"同一条规则两份实现"。
  --   clear   → SFX_CLEAR[行数]（1/2/3/4 行四档不同音，听得出四消）
  --   collide → SFX.rotate（50883，0.151s 轻击，即交接里说的"落停"）
  --   skill   → SFX.skill.nahida（40441，法阵单次）
  S.sfxFor = function(kind, lines)
    local A = spec.audio
    if type(A) ~= 'table' then return nil end
    local t = A.SFX or {}
    if kind == 'clear' then
      local list = A.SFX_CLEAR or {}
      if #list == 0 then return nil end
      local i = tonumber(lines) or 1
      if i < 1 then i = 1 elseif i > #list then i = #list end
      return list[i]
    elseif kind == 'collide' then
      return t.rotate
    elseif kind == 'skill' then
      return type(t.skill) == 'table' and t.skill.nahida or nil
    end
    return nil
  end

  -- 任意节点是否在"红区"（测试与守卫共用；红区 = R 高且明显压过 G/B）
  S.isRed = function(color)
    local _, r, g, b = parts(color)
    return r >= 180 and r - math.max(g, b) >= 60
  end

  S.order = order
  return S
end

return M
