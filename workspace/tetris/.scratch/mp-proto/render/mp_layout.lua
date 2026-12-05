--[[==========================================================================
 .scratch/mp-proto/render/mp_layout.lua —— 2–8 人 × 合作/对抗 的**版面矩阵**出图
 ----------------------------------------------------------------------------
 目的：先回答「几对玩家塞得下吗」，不是先做美术。所以：
   · 颜色/网格/外框仍抄 config.lua（COL_EMPTY / modeTheme），与现网同族；
   · 技能按钮用**结构占位**（橄榄圆盘 + 绿环 + 名字 + Lv + Z 键帽）：本体等接 view_skill
     （它是 M.new{...}:zone(opts) 出节点，正式版直接换掉本文件的 btn() 即可）；
   · 别人的技能按钮按用户 2026-12-06 裁决**简化并与名字牌合并**（小环 + 名字）。
 版面口径：玩家盘列数 = 10 + 2×(对数-1)；AI 盘固定 10 列；两盘按列数比例分宽。
==========================================================================]]

local SPEC = '__SCEN__'      -- 形如 "coop-4" / "pvp-8" / "coop-8-mobile" / "pvp-2-mobile"
local TPL_CELL = __GUID_CELL__
local TPL_STEXT = __GUID_STEXT__
local IMG_RING, IMG_CIRCLE = 100006, 100002

local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
local COL_EMPTY = C(255, 252, 253, 255)
local COL_GRAY  = C(255, 146, 158, 178)
local THEME = {
  coop = { bg = C(255, 232, 249, 255), plate = C(255, 210, 241, 252), frame = C(255, 62, 146, 176),
           accent = C(255, 40, 160, 120) },
  pvp  = { bg = C(255, 241, 242, 255), plate = C(255, 226, 226, 250), frame = C(255, 132, 118, 198),
           accent = C(255, 150, 90, 190) },
}
local CARD, CARD_E = C(255, 255, 255, 255), C(255, 206, 233, 244)
local TEXT, TEXT_D = C(255, 58, 74, 92), C(255, 120, 136, 152)
local TEAM = { C(255, 88, 132, 220), C(255, 232, 96, 96) }        -- 蓝队 / 红队
local PAIRC = { C(255, 88, 100, 224), C(255, 226, 108, 60), C(255, 150, 96, 220), C(255, 72, 186, 130) }
local PIECE = { I = C(255, 60, 220, 240), O = C(255, 245, 210, 60), T = C(255, 170, 80, 240),
                S = C(255, 90, 220, 110), Z = C(255, 240, 80, 90), J = C(255, 70, 130, 240),
                L = C(255, 245, 160, 60) }

local W, H, R = 1600, 900, nil
local CELL, PITCH = 30, 33

local function mk(tpl, w, h, ax, ay, color, text, font, fc)
  local ctl = game.InstantiateClientUIControl(tpl, R)
  if not ctl then return nil end
  if text ~= nil then h = math.max(h, math.floor((font or 16) * 1.45 + 4) + 4) end
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(ax - W / 2, H / 2 - ay) end)
  if color ~= nil then pcall(function() ctl.imageColor = color end) end
  if text ~= nil then
    pcall(function() ctl.text = text end)
    pcall(function() ctl.fontSize = font or 16 end)
    pcall(function() ctl.fontColor = fc or TEXT end)
    pcall(function() ctl.horizontalAlignment = 'Middle' end)
  end
  return ctl
end
local function img(kind, w, h, ax, ay, color)
  local ctl = game.InstantiateClientUIControl(TPL_CELL, R)
  if not ctl then return nil end
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(ax - W / 2, H / 2 - ay) end)
  local id = (kind == 'ring') and IMG_RING or IMG_CIRCLE
  local enumT = (type(Enum) == 'table' and Enum.ImageSource) or nil
  local ok = false
  if enumT and enumT.StaticReference ~= nil then ok = pcall(function() ctl:SetImage(enumT.StaticReference, id) end) end
  if not ok then pcall(function() ctl:SetImage('StaticReference', id) end) end
  if color ~= nil then pcall(function() ctl.imageColor = color end) end
  return ctl
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_layout: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  local okB, errB = pcall(build)
  if not okB then print('MP_LAYOUT_ERR :: ' .. tostring(errB)) end
end
function OnUpdate(dt) end
function OnDestroy() end

local function split(s, sep)
  local out, cur = {}, ''
  for i = 1, #s do
    local ch = s:sub(i, i)
    if ch == sep then out[#out + 1] = cur; cur = '' else cur = cur .. ch end
  end
  out[#out + 1] = cur
  return out
end

function build()
  local parts = split(SPEC, '-')
  local mode = parts[1]
  local players = tonumber(parts[2]) or 4
  local device = parts[3] or 'pc'
  local TH = THEME[mode] or THEME.coop

  -- 视图缩放：按画布算，再夹一次保证 20 行 + 头尾塞得下
  local S = math.min(W / 1280, H / 720)
  if S < 1 then S = 1 end
  if S > 1.6 then S = 1.6 end
  CELL  = math.floor(28 * S + 0.5)
  PITCH = CELL + math.max(2, math.floor(2 * S + 0.5))
  local top, footer = 96, 120
  local maxPitch = math.floor((H - top - footer) / 20)
  if PITCH > maxPitch then
    PITCH = maxPitch
    CELL = PITCH - 2
  end
  local bh = 20 * PITCH
  print(string.format('GEOM %s canvas=%dx%d S=%.2f pitch=%d cell=%d bh=%d', SPEC, W, H, S, PITCH, CELL, bh))

  -- 队伍/对数
  local pairsN, perTeam, spectators = 0, 0, 0
  local teamPairs = { 0, 0 }
  if mode == 'coop' then
    pairsN = math.floor(players / 2)
    if pairsN < 1 then pairsN = 1 end
    spectators = players - pairsN * 2
  else
    perTeam = math.floor(players / 2)
    spectators = players - perTeam * 2
    if perTeam <= 2 then
      teamPairs = { 1, 1 }                       -- 1v1 / 2v2：每队 1 对
    else
      teamPairs = { math.floor(perTeam / 2), math.floor(perTeam / 2) }
    end
  end
  local colsOf = function(npairs) return 10 + 2 * (npairs - 1) end

  local note
  if mode == 'coop' then
    note = string.format('合作 · %d 人 → %d 对（P12/P34/P56/P78）vs AI；玩家盘 %d 列，AI 盘固定 10 列',
      players, pairsN, colsOf(pairsN))
  else
    local cols = colsOf(teamPairs[1])
    note = string.format('对抗 · %d 人（每队 %d 人）→ 各队 %d 对；两队各 %d 列，无 AI 盘',
      players, perTeam, teamPairs[1], cols)
  end
  if spectators > 0 then note = note .. '；落单 ' .. spectators .. ' 人观战' end

  -- ===== 版面 =====
  mk(TPL_CELL, W, H, W / 2, H / 2, TH.bg)
  mk(TPL_STEXT, W - 200, 34, W / 2, 34, nil,
    '方块大战 · ' .. (mode == 'coop' and '合作' or '对抗') .. ' · ' .. players .. ' 人' .. (device ~= 'pc' and '（手机）' or ''), 24)
  mk(TPL_STEXT, W - 160, 22, W / 2, 62, nil, note, 13)
  if spectators > 0 then
    mk(TPL_STEXT, 200, 20, W - 130, 30, nil, '观战中 · ' .. spectators .. ' 人', 12, TEXT_D)
  end

  local function boardAt(cx, cols, frameCol)
    local bw = cols * PITCH
    mk(TPL_CELL, bw, bh, cx, top + bh / 2, COL_EMPTY)
    for c = 1, cols - 1 do mk(TPL_CELL, 2, bh, cx - bw / 2 + c * PITCH, top + bh / 2, TH.plate) end
    for r = 1, 19 do mk(TPL_CELL, bw, 2, cx, top + r * PITCH, TH.plate) end
    mk(TPL_CELL, bw + 4, 2, cx, top, frameCol)
    mk(TPL_CELL, bw + 4, 2, cx, top + bh, frameCol)
    mk(TPL_CELL, 2, bh + 4, cx - bw / 2 - 1, top + bh / 2, frameCol)
    mk(TPL_CELL, 2, bh + 4, cx + bw / 2 + 1, top + bh / 2, frameCol)
    return cx - bw / 2
  end

  -- 技能按钮（结构占位）：self = 大圆盘 + 环 + 名字 + Lv + Z；other = 小环 + 名字
  local function btn(cx, cy, d, label, sub, self, color)
    img('circle', d, d, cx, cy, self and C(255, 40, 62, 40) or C(255, 210, 220, 232))
    img('ring', d + 10, d + 10, cx, cy, self and C(255, 120, 210, 120) or C(255, 200, 214, 228))
    -- 名字放按钮**下方**：放上面会压在棋盘下边框上（首轮实证）
    local t = mk(TPL_STEXT, d + 40, 16, cx, cy + d / 2 + 12, nil, label, 12, color)
    if sub and self and (cy + d / 2 + 28) < H - 6 then
      mk(TPL_STEXT, 90, 16, cx, cy + d / 2 + 26, nil, sub, 11, TEXT_D)
    end
    if self then
      mk(TPL_CELL, 18, 18, cx + d / 2 - 4, cy + d / 2 - 4, C(255, 40, 62, 40))
      mk(TPL_STEXT, 18, 16, cx + d / 2 - 4, cy + d / 2 - 4, nil, 'Z', 11, C(255, 255, 255, 255))
    end
    return t
  end

  local SH = {                       -- {row, col}，与 duo.lua / config.lua 同口径
    T = { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 2, 2 } },
    O = { { 1, 1 }, { 1, 2 }, { 2, 1 }, { 2, 2 } },
    S = { { 1, 2 }, { 1, 3 }, { 2, 1 }, { 2, 2 } },
    L = { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 2, 1 } },
    I = { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 1, 4 } },
  }
  -- 画一整个方块：r/c 是形状左上角所在格
  local function piece(cx, top2, cols, r, c, name, color)
    local bw = cols * PITCH
    local cells = SH[name] or SH.O
    for _, cc in ipairs(cells) do
      mk(TPL_CELL, CELL, CELL,
        cx - bw / 2 + (c + cc[2] - 1 - 0.5) * PITCH,
        top2 + (r + cc[1] - 1 - 0.5) * PITCH, color)
    end
  end

  if mode == 'coop' then
    local plCols, aiCols = colsOf(pairsN), 10
    local gap = math.floor(60 * S)
    local total = plCols * PITCH + gap + aiCols * PITCH
    local left = (W - total) / 2
    local plCX = left + plCols * PITCH / 2
    local aiCX = left + plCols * PITCH + gap + aiCols * PITCH / 2
    boardAt(plCX, plCols, TH.frame)
    boardAt(aiCX, aiCols, C(255, 108, 142, 206))
    mk(TPL_STEXT, 220, 18, plCX, top - 13, nil, '玩家 · ' .. plCols .. ' 列', 11)
    mk(TPL_STEXT, 200, 18, aiCX, top - 13, nil, 'AI · 10 列', 11)
    -- 每对一块活动块，均匀分布在不同列
    for i = 1, pairsN do
      local c = math.floor((i - 0.5) * plCols / pairsN) + 1
      local rr = 6 + (i % 2) * 3
      piece(plCX, top, plCols, rr, c, nil, PIECE[(i == 1) and 'T' or 'O'], nil)
      local bw = plCols * PITCH
      local lab = mk(TPL_STEXT, 60, 16, plCX - bw / 2 + (c - 0.5) * PITCH, top + (rr - 0.5) * PITCH - 26,
        nil, string.format('P%d%d', i * 2 - 1, i * 2), 12, PAIRC[i])
    end
    -- 技能按钮：自己那颗在下排左侧，其余简化并排
    local by = math.min(top + bh + 40, H - 52)
    local bx = plCX - (pairsN - 1) * 60
    for i = 1, pairsN do
      btn(bx + (i - 1) * 118, by, (i == 1) and 46 or 28,
        string.format('P%d%d', i * 2 - 1, i * 2), (i == 1) and 'Lv1 · 0%' or nil, i == 1, PAIRC[i])
    end
  else
    local cols = colsOf(teamPairs[1])
    local gap = math.floor(70 * S)
    local total = cols * PITCH * 2 + gap
    local left = (W - total) / 2
    local aCX = left + cols * PITCH / 2
    local bCX = left + cols * PITCH + gap + cols * PITCH / 2
    boardAt(aCX, cols, TEAM[1])
    boardAt(bCX, cols, TEAM[2])
    mk(TPL_STEXT, 220, 18, aCX, top - 13, nil, '蓝队 · ' .. teamPairs[1] .. ' 对 · ' .. cols .. ' 列', 11, TEAM[1])
    mk(TPL_STEXT, 220, 18, bCX, top - 13, nil, '红队 · ' .. teamPairs[2] .. ' 对 · ' .. cols .. ' 列', 11, TEAM[2])
    local n1 = teamPairs[1]
    for i = 1, n1 do
      local cA = math.floor((i - 0.5) * cols / n1) + 1
      local cB = cols - cA + 1
      local rr = 7 + (i % 2) * 2
      piece(aCX, top, cols, rr, cA, nil, PIECE[(i == 1) and 'T' or 'S'], nil)
      piece(bCX, top, cols, rr, cB, nil, PIECE[(i == 1) and 'T' or 'S'], nil)
      local bw = cols * PITCH
      mk(TPL_STEXT, 60, 16, aCX - bw / 2 + (cA - 0.5) * PITCH, top + (rr - 0.5) * PITCH - 26, nil,
        string.format('P%d%d', i * 2 - 1, i * 2), 12, PAIRC[i])
      mk(TPL_STEXT, 60, 16, bCX - bw / 2 + (cB - 0.5) * PITCH, top + (rr - 0.5) * PITCH - 26, nil,
        string.format('P%d%d', n1 * 2 + i * 2 - 1, n1 * 2 + i * 2), 12, PAIRC[i])
    end
    local by = math.min(top + bh + 40, H - 52)
    btn(aCX, by, 46, string.format('P%d%d', 1, 2), 'Lv1 · 0%', true, TEAM[1])
    -- 红队是另一支队伍的另一对：4v4 时是 P56/P78，1v1 时是 P2
    local rlabel = (teamPairs[2] >= 1) and 'P12' or 'P2'
    if players >= 4 then rlabel = string.format('P%d%d', n1 * 2 + 1, n1 * 2 + 2) end
    if players == 2 then rlabel = 'P2' end
    btn(bCX, by, (players == 2) and 46 or 30, rlabel, nil, players == 2, TEAM[2])
  end

  mk(TPL_STEXT, 360, 18, 150, H - 22, nil, '技能按钮：自己那颗大、别人的简化（与名字牌合并）', 11, TEXT_D)
end
