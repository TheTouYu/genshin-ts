--[[==========================================================================
  tetris/view_toast.lua —— 成就通知卡（顶部居中横幅）的**纯描述**（v7.04）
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
    ① 引擎的 imageColor A 通道不可靠 ⇒ 卡面/徽章一律**不透明预混色**，不叠半透明；
    ② textbox 高度低于 K.textMinH(font, lines) 会 fits=false 整条不画 ⇒ 高度走 K.textMinH。

  动效：下滑 0.25s（三次缓出）→ 停 2.2s → 上滑 0.35s → 间隔 0.3s 再播下一张。
  帧驱动（不依赖 Tween）：每帧只改 y，节点数恒定⇒ render.apply 走增量不重建。

  契约：Lua 5.3；不 require 任何 tetris 模块；不 print；不调引擎；文案只从 opts / 注入的 copy 读。
  验证：node scripts/py.mjs tests-lua/run_l0_win.py --only view_toast
=========================================================================]]

local M = {}

M.VERSION = 'v7.04-toast'

M.LAYER = { card = 'toast' }         -- 语义层号来自 view_layers（toast=80，压在 touch 之上）

local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
M.C = C

-- 稀有度三档：编辑器里普通成就的 f7 字段（**缺省 = 耀金**、1 = 星银、2 = 辉铜）。
-- 勋章与金边共用同一套底色，稀有度只给右侧字与星上色。
M.RARITY = {
  gold   = { key = 'gold',   label = '耀金', accent = 0xffa16908, trim = 0xffe1a329 },
  silver = { key = 'silver', label = '星银', accent = 0xff536988, trim = 0xff9daeca },
  bronze = { key = 'bronze', label = '辉铜', accent = 0xff9d4d26, trim = 0xffc97d46 },
}

-- 编辑器稀有度码 → 调色板（2 = 辉铜、1 = 星银、其它 = 耀金；缺省即耀金是官方口径）
function M.rarityOf(code)
  code = tonumber(code) or 0
  if code == 1 then return M.RARITY.silver end
  if code == 2 then return M.RARITY.bronze end
  return M.RARITY.gold
end

-- Match art/quick/rewards.png. The compact banner stays inside the top rail.
M.GEO = { w = 560, h = 110, edge = 8 }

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
  -- 直接开局用棋盘上方的空白，旧布局仍给结算键留出 60。
  S.layout = function(W, H, scale, device, compact)
    W, H = tonumber(W) or 1600, tonumber(H) or 900
    local k = (device == 'mobile') and (tonumber(scale) or 1) or 1
    if compact then k = .60 * math.min(W/1600, H/900) end
    k = math.min(k, W * .76 / M.GEO.w)
    local w, h, edge = M.GEO.w*k, M.GEO.h*k, (compact and M.GEO.edge or 60)*k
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
  --   返回恒定节点数，避免动效中重建，行内容随条目变、位置随 phase 变。
  S.toast = function(o)
    o = o or {}
    local W, H = (o.canvas or { 1600, 900 })[1] or 1600, (o.canvas or { 1600, 900 })[2] or 900
    local LY = S.layout(W, H, o.scale, o.device, o.compact)
    local k = LY.k
    local it = S.item(o.id)
    local R = it.rarity
    local phase = o.phase or 'hold'
    local dy = M.slide(phase, o.t, LY.h)
    local x, y = LY.x, LY.y + dy
    local out = {}
    local gold, light, paper, ink = 0xffce8c15, 0xffffe891, 0xfffffbef, 0xff075952
    local function mark(key, u, v, w, h, color, shape, rot)
      out[#out+1] = {key=key,name=key,tpl='cell',layer=M.LAYER.card,
        pos={x+u*k,y+v*k},size={w*k,h*k},image={s=shape or 'rect'},rot=rot,color=color}
    end
    local function pill(key, h, color)
      mark(key..'B',0,0,451,h,color)
      for side=-1,1,2 do mark(key..side,225*side,0,h,h,color,'circle') end
    end
    local function jewel(key, u, v, size, center)
      mark(key,u,v,size,size,gold,'rect',45)
      mark(key..'rim',u,v,size*.81,size*.81,paper,'rect',45)
      mark(key..'core',u,v,size*.55,size*.55,center,'rect',45)
    end
    pill('achCard',110,gold)
    pill('achRim',105,0xffffffff)
    pill('achThread',100,0xffedc362)
    pill('achIvory',97,paper)
    for side=-1,1,2 do
      local tag='achLeaf'..side
      mark(tag,293*side,4,31,11,0xff269863,'circle',side*46)
      mark(tag..'bud',296*side,-4,33,11,0xff95c647,'circle',side*14)
      jewel(tag..'gem',271*side,0,23,0xff029171)
      mark(tag..'spark',282*side,-22,11,15,light,'fourstar')
      for j=1,3 do
        mark(tag..j,-182+side*(66-6*j),16-15*j,24,10,gold,'circle',side*(80-j*21))
        mark(tag..'lit'..j,-182+side*(66-6*j),18-15*j,21,7,0xffffdb68,'circle',side*(80-j*21))
      end
    end
    for j,c in ipairs{gold,light,0xff046449,0xff028755,0xff15b964} do
      local d=({97,92,85,77,67})[j]
      mark('achMedal'..j,-182,math.max(0,j-3)*2,d,d,c,'circle')
    end
    mark('achStar',-182,0,66,71,light,'fourstar')
    mark('achShine',-182,2,53,59,0xfffffff9,'fourstar')
    for side=-1,1,2 do jewel('achPin'..side,-182,side*45,15,0xffffbc29) end
    mark('achTwinkle',-141,37,22,26,0xffffffff,'fourstar')

    local function label(key,u,v,width,str,size,color,align)
      out[#out+1]=K.text{key=key,x=x+u*k,y=y+v*k,w=width*k,text=str,
        font=LY.f(size),color=color,align=align or 'Middle',layer=M.LAYER.card}
    end
    local title = it.extreme and (TXT.extreme or '极致成就达成') or (TXT.title or '成就达成')
    local start = it.extreme and 56 or 3
    mark('achLine',(start+126)/2,26,126-start,2,0xffe9bc58)
    mark('achPoint',start,26,13,16,0xffecb236,'fourstar')
    label('achTitle',-30,25,184,title,22,0xff9a6506,'Left')
    label('achName',10,-15,264,it.name,37,ink,'Left')
    local qn = tonumber(o.queue) or 0
    local rar = R.label .. (qn > 0 and ' +' .. tostring(qn) or '')
    for side=-1,1,2 do
      mark('achRank'..side,193+side*(qn>0 and 60 or 38),0,13,16,R.trim,'fourstar')
    end
    label('achRar',193,0,120,rar,22,R.accent)
    return out
  end

  -- 卡片外接矩形（给审计/单测；dy 由 phase 决定）
  S.bounds = function(o)
    local W, H = (o.canvas or { 1600, 900 })[1] or 1600, (o.canvas or { 1600, 900 })[2] or 900
    local LY = S.layout(W, H, o.scale, o.device, o.compact)
    local y = LY.y + M.slide(o.phase, o.t, LY.h)
    return { x1 = LY.x - LY.w / 2, x2 = LY.x + LY.w / 2,
      y1 = y - LY.h / 2, y2 = y + LY.h / 2, w = LY.w, h = LY.h }
  end

  return S
end

return M
