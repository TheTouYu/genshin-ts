-- 大厅流程出图：投票 / 分配位置 / 准备（SPEC = vote|seat|ready）
local SPEC = '__SCEN__'
local G_CELL, G_STEXT = __GUID_CELL__, __GUID_STEXT__
local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
local W, H, R = 1600, 900, nil
local BG   = C(255, 236, 247, 255)
local CARD = C(255, 255, 255, 255)
local EDGE = C(255, 214, 232, 244)
local TXT  = C(255, 62, 78, 96)
local SUB  = C(255, 128, 144, 160)
local ACC  = C(255, 92, 190, 214)
local GOLD = C(255, 236, 158, 60)
local OK   = C(255, 74, 186, 110)
local BLUE = C(255, 88, 132, 220)
local RED  = C(255, 224, 92, 92)

local function block(w, h, ax, ay, color)
  local ctl = game.InstantiateClientUIControl(G_CELL, R)
  if not ctl then return nil end
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(ax - W / 2, H / 2 - ay) end)
  if color then pcall(function() ctl.imageColor = color end) end
  return ctl
end
local function text(w, h, ax, ay, s, font, color, align)
  local ctl = game.InstantiateClientUIControl(G_STEXT, R)
  if not ctl then return nil end
  h = math.max(h, math.floor((font or 16) * 1.45 + 4) + 4)
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(ax - W / 2, H / 2 - ay) end)
  pcall(function() ctl.text = s end)
  pcall(function() ctl.fontSize = font or 16 end)
  pcall(function() ctl.fontColor = color or TXT end)
  pcall(function() ctl.horizontalAlignment = align or 'Middle' end)
  return ctl
end
-- 胶囊（引擎没有圆角矩形图元：中段矩形 + 左右两个圆）
local function capsule(w, h, ax, ay, color)
  block(w - h, h, ax, ay, color)
  block(h, h, ax - (w - h) / 2, ay, color)
  block(h, h, ax + (w - h) / 2, ay, color)
end
local function card(w, h, ax, ay, color)
  capsule(w, h, ax, ay, color or CARD)
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_lobby: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('MP_LOBBY_ERR :: ' .. tostring(errB)) end
end
function OnUpdate(dt) end
function OnDestroy() end

function build()
  block(W, H, W / 2, H / 2, BG)

  if SPEC == 'vote' then
    text(600, 40, W / 2, 96, '选 择 玩 法', 28, TXT)
    text(700, 22, W / 2, 132, '全员投票 · 多数决 · 15 秒', 14, SUB)
    local cards = {
      { x = W / 2 - 230, name = '合作 · 一起打 AI', desc = '两人一对共控一块盘', votes = 5 },
      { x = W / 2 + 230, name = '分组对抗 · 蓝队 vs 红队', desc = '每队各一块盘，互送垃圾', votes = 3 },
    }
    for i, cdef in ipairs(cards) do
      local mine = (i == 1)
      card(420, 260, cdef.x, 330, CARD)
      if mine then capsule(420, 260, cdef.x, 330, C(255, 226, 244, 252)) end
      text(380, 30, cdef.x, 250, cdef.name, 20, TXT)
      text(360, 22, cdef.x, 288, cdef.desc, 14, SUB)
      -- 票数条
      block(320, 14, cdef.x, 356, EDGE)
      block(math.floor(320 * cdef.votes / 8), 14, cdef.x - 160 + math.floor(320 * cdef.votes / 8) / 2, 356,
        mine and ACC or RED)
      text(200, 24, cdef.x, 388, cdef.votes .. '/8 票', 15, TXT)
      if mine then text(160, 22, cdef.x, 420, '你的选择', 13, ACC) end
    end
    text(400, 26, W / 2, 560, '还剩 12 秒', 18, SUB)
    capsule(180, 48, W / 2, 620, C(255, 214, 232, 244))
    text(160, 22, W / 2, 620, '跳过投票', 15, SUB)
  elseif SPEC == 'seat' then
    text(600, 40, W / 2, 88, '选 择 位 置', 28, TXT)
    text(860, 22, W / 2, 124, '每对两个槽：★ 旋转手（旋转/技能/收纳）　▲ 行动手（移动/软降/硬降）', 13, SUB)
    local occupied = { { 'P1', 'P2' }, { 'P3', 'P4' }, { nil, nil }, { nil, nil } }
    local mySlot = { 3, 1 }
    for pi = 1, 4 do
      local cx = W / 2 + (pi - 2.5) * 330
      card(300, 200, cx, 300, CARD)
      text(240, 24, cx, 218, string.format('%d 号方块（一对）', pi), 17, TXT)
      for si = 1, 2 do
        local sx = cx + (si == 1 and -72 or 72)
        local who = occupied[pi][si]
        local isMe = (pi == mySlot[1] and si == mySlot[2])
        capsule(120, 54, sx, 285, isMe and C(255, 226, 244, 252) or EDGE)
        text(40, 22, sx - 38, 285, si == 1 and '★' or '▲', 16, si == 1 and ACC or GOLD)
        text(80, 24, sx + 12, 285, who or '空', 16, who and TXT or SUB)
      end
      text(240, 20, cx, 340, pi <= 2 and '已就位' or '等你来', 13, pi <= 2 and OK or SUB)
    end
    capsule(200, 52, W / 2 - 130, 470, C(255, 214, 232, 244))
    text(180, 22, W / 2 - 130, 470, '随机分配', 16, SUB)
    capsule(200, 52, W / 2 + 130, 470, ACC)
    text(180, 22, W / 2 + 130, 470, '确认 P5 的位置', 16, C(255, 255, 255, 255))
    text(700, 22, W / 2, 540, '你点了「3 号方块 · 旋转手」（高亮）· 点另一个槽可改选', 13, SUB)
  elseif SPEC == 'ready' then
    text(600, 40, W / 2, 88, '等 待 准 备', 28, TXT)
    text(760, 22, W / 2, 124, '全员就绪后 3 秒开局 · 房主可提前开始', 13, SUB)
    local rows = {
      { 'P12', '玩家 1（旋转手）· 玩家 2（行动手）', true },
      { 'P34', '玩家 3（旋转手）· 玩家 4（行动手）', true },
      { 'P56', '玩家 5（旋转手）· 玩家 6（行动手）', false },
      { 'P78', '玩家 7（旋转手）· 玩家 8（行动手）', true },
    }
    for i, r in ipairs(rows) do
      local cy = 200 + (i - 1) * 96
      card(760, 76, W / 2, cy, CARD)
      text(70, 26, W / 2 - 330, cy, r[1], 18, TXT)
      text(420, 22, W / 2 - 60, cy, r[2], 14, SUB)
      if r[3] then
        capsule(120, 44, W / 2 + 300, cy, C(255, 226, 244, 252))
        text(90, 22, W / 2 + 300, cy, '已准备', 15, OK)
      else
        capsule(120, 44, W / 2 + 300, cy, GOLD)
        text(90, 22, W / 2 + 300, cy, '未准备', 15, C(255, 255, 255, 255))
      end
    end
    text(600, 26, W / 2, 620, '3/4 对已准备 · 等待 P56', 17, SUB)
  end
end
