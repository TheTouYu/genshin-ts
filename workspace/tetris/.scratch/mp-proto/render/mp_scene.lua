--[[==========================================================================
 .scratch/mp-proto/render/mp_scene.lua —— T1 本地渲染原型（1 盘 2 活动块）
 ----------------------------------------------------------------------------
 视觉基准 = 现网 docs/shots/dual-audit/pc-16-9-ai.png（AI 在右）/ pc-16-9-coop.png：
   浅底 + 白棋面 + 浅蓝网格 + 青色外框 + 左上计分区 + 右侧「下一个」列 + 顶部标题 + 底部键位行。
   颜色/几何全部抄 config.lua + view_board.lua（出处见下方 PAL 注释），不自己调色。
 相对现网只加本轮要验的三样：玩家盘 12 列、同盘 2 个活动块、盘下一排对单元面板。
 技能图标**复用现网图元词汇**：ring(100006) 环 + fourstar(100004) 四角星 + 20 颗进度圆点
 （view_skill.lua M.DOTS=20 / view_charge_guide 的四角星），不自造色块。
==========================================================================]]

local SCEN = '__SCEN__'
local TPL_CELL  = __GUID_CELL__
local TPL_STEXT = __GUID_STEXT__
local IMG_RING, IMG_STAR, IMG_CIRCLE = 100006, 100004, 100002

local function C(a, r, g, b) return a * 16777216 + r * 65536 + g * 256 + b end
local COL_EMPTY = C(255, 252, 253, 255)   -- config.lua:193
local COL_CYAN  = C(255, 60, 220, 240)    -- :194
local COL_YELLOW= C(255, 245, 210, 60)    -- :195
local COL_PURPLE= C(255, 170, 80, 240)    -- :196
local COL_GREEN = C(255, 90, 220, 110)    -- :197
local COL_RED   = C(255, 240, 80, 90)     -- :198
local COL_BLUE  = C(255, 70, 130, 240)    -- :199
local COL_ORANGE= C(255, 245, 160, 60)    -- :200
local COL_GRAY  = C(255, 146, 158, 178)   -- :202
local TH = { bg = C(255, 232, 249, 255), plate = C(255, 210, 241, 252), frame = C(255, 62, 146, 176) } -- modeTheme.coop
local AI_FRAME = C(255, 108, 142, 206)                                -- modeTheme['ai-battle'].frame
local TEXT   = C(255, 58, 74, 92)
local TEXT_D = C(255, 120, 136, 152)
local CARD   = C(255, 255, 255, 255)
local CARD_E = C(255, 206, 233, 244)
local HILITE = C(255, 255, 92, 78)        -- 碰撞高亮（红）
local HILITE_S = C(90, 255, 92, 78)       -- 高亮半透明底

local PIECE_COL = { I = COL_CYAN, O = COL_YELLOW, T = COL_PURPLE, S = COL_GREEN,
                    Z = COL_RED, J = COL_BLUE, L = COL_ORANGE }
local PAIR_COL  = { C(255, 88, 100, 224), C(255, 226, 108, 60) }   -- P12 / P35（只用在文字，不用线）
local PAIR_NAME = { 'P12', 'P35' }

local W, H = 1600, 900
local R, DUO = nil, nil
local CELL, PITCH = 30, 33

local function mk(tpl, w, h, ax, ay, color, text, font)
  local ctl = game.InstantiateClientUIControl(tpl, R)
  if not ctl then return nil end
  if text ~= nil then
    local fs0 = font or 16
    h = math.max(h, math.floor(fs0 * 1.45 + 4) + 4)
  end
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(ax - W / 2, H / 2 - ay) end)
  if color ~= nil then pcall(function() ctl.imageColor = color end) end
  if text ~= nil then
    pcall(function() ctl.text = text end)
    pcall(function() ctl.fontSize = font or 16 end)
    pcall(function() ctl.fontColor = TEXT end)
    pcall(function() ctl.horizontalAlignment = 'Middle' end)
  end
  return ctl
end

-- 图元：复用 ui.lua 的 BG_IMG（100001 rect / 100002 circle / 100004 fourstar / 100006 ring）
local function img(kind, w, h, ax, ay, color)
  local ctl = game.InstantiateClientUIControl(TPL_CELL, R)
  if not ctl then return nil end
  pcall(function() ctl:SetSizeDelta(w, h) end)
  pcall(function() ctl:SetAnchoredPosition(ax - W / 2, H / 2 - ay) end)
  local id = ({ ring = IMG_RING, fourstar = IMG_STAR, circle = IMG_CIRCLE })[kind] or nil
  if id then
    local enumT = (type(Enum) == 'table' and Enum.ImageSource) or nil
    local ok = false
    if enumT and enumT.StaticReference ~= nil then
      ok = pcall(function() ctl:SetImage(enumT.StaticReference, id) end)
    end
    if not ok then pcall(function() ctl:SetImage('StaticReference', id) end) end
  end
  if color ~= nil then pcall(function() ctl.imageColor = color end) end
  return ctl
end

function OnStart()
  local ok, w, h = pcall(function() return game.GetUICanvasSize() end)
  if ok and tonumber(w) and tonumber(h) and w > 100 then W, H = w, h end
  R = script and script.object or R
  if not R then error('mp_scene: script.object is nil') end
  pcall(function() script:EnableUpdate(true) end)
  DUO = __DUO__
  local S = 1.10
  CELL  = math.floor(28 * S + 0.5)
  PITCH = CELL + math.floor(2 * S + 0.5)
  local okB, errB = pcall(build)
  if not okB then print('MP_SCENE_ERR :: ' .. tostring(errB)) end
end
function OnUpdate(dt) end
function OnDestroy() end

local function board(cx, top, cols, rows, toned, frameCol, filled)
  local bw, bh = cols * PITCH, rows * PITCH
  mk(TPL_CELL, bw, bh, cx, top + bh / 2, COL_EMPTY)
  for c = 1, cols - 1 do mk(TPL_CELL, 2, bh, cx - bw / 2 + c * PITCH, top + bh / 2, TH.plate) end
  for r = 1, rows - 1 do mk(TPL_CELL, bw, 2, cx, top + r * PITCH, TH.plate) end
  mk(TPL_CELL, bw + 4, 2, cx, top, frameCol)
  mk(TPL_CELL, bw + 4, 2, cx, top + bh, frameCol)
  mk(TPL_CELL, 2, bh + 4, cx - bw / 2 - 1, top + bh / 2, frameCol)
  mk(TPL_CELL, 2, bh + 4, cx + bw / 2 + 1, top + bh / 2, frameCol)
  for r = 1, rows do
    for c = 1, cols do
      local v = filled(r, c)
      if v then mk(TPL_CELL, CELL, CELL, cx - bw / 2 + (c - 0.5) * PITCH, top + (r - 0.5) * PITCH, v) end
    end
  end
end

function build()
  local rows, aiCols, plCols = 20, 10, 12
  local st = DUO.new({ cols = plCols, rows = rows, pairs = 2, queues = { { 'O', 'T' }, { 'L', 'S' } } })
  local note, pairState = '', { '就绪', '就绪' }
  local hitPair, hitCells, hitLabel = nil, nil, '挡住·碰撞'
  local sfx = ''

  if SCEN == 'col' then
    DUO.setPiece(st, 1, 'I', 3, 9, 0)
    DUO.setPiece(st, 2, 'I', 8, 9, 0)
    local moved = 0
    while DUO.canMove(st, 2, -1, 0) and moved < 10 do DUO.move(st, 2, -1); moved = moved + 1 end
    hitPair = 2; hitCells = { st.pairs[2].x - 1, st.pairs[2].y }
    note = '互撞：P35 左移 ' .. moved .. ' 格后被 P12 挡住（canMove=false），两块体积不可重叠'
    sfx = 'SFX 20004 受击 0.459s + 碰撞帧高亮 0.15s'
  elseif SCEN == 'stand' then
    DUO.setPiece(st, 1, 'I', 3, 13, 0)
    DUO.setPiece(st, 2, 'O', 5, 8, 0)
    local n = 0
    while DUO.canMove(st, 2, 0, 1) and n < 20 do DUO.stepDown(st, 2); n = n + 1 end
    pairState[2] = '等队友让位'
    hitPair = 2; hitCells = { st.pairs[2].x, st.pairs[2].y + 2 }; hitLabel = '踩住·等让位'
    note = '垫脚石：P35 向下 ' .. n .. ' 格后停在 P12 的 I 条上（canLock=false），悬停等待'
    sfx = 'SFX 50883 落停 0.151s + 「等队友让位」描边呼吸'
  elseif SCEN == 'clear' then
    for r = 19, 20 do for c = 1, 10 do st.stack[r][c] = COL_GRAY end end
    DUO.setPiece(st, 1, 'O', 11, 19, 0)
    DUO.setPiece(st, 2, 'O', 4, 10, 0)
    local y0 = st.pairs[2].y
    DUO.lock(st, 1)
    note = '消行下移：P12 补满底部 2 行 → 消 2 行；P35 从 y=' .. y0 .. ' 下移到 y=' .. st.pairs[2].y
    sfx = 'SFX 50872 锁定 1.024s + 消行闪白（现网 sfx(SFX_CLEAR[2])）'
  elseif SCEN == 'skill' then
    for r = 17, 20 do for c = 1, 12 do if (r + c) % 5 ~= 0 then st.stack[r][c] = COL_GRAY end end end
    DUO.setPiece(st, 1, 'T', 4, 10, 0)
    DUO.setPiece(st, 2, 'O', 8, 12, 0)
    st.pairs[1].charge = DUO.CHARGE_MAX
    st.pairs[2].charge = 23
    DUO.castSkill(st, 1, DUO.pairSkillDuration(3, 3))
    pairState[1] = '全控中'
    note = '技能（小草神）：P12 消耗 40 充能 → 删最底部 2 个有内容行、上方与两块整体下移；P12 全控 15 秒'
    sfx = 'SFX 40441 纳西妲技能 + 草绿徽章'
  elseif SCEN == 'w-i' then
    DUO.setPiece(st, 1, 'I', 1, 8, 0)
    DUO.setPiece(st, 2, 'I', 6, 8, 0)
    note = '宽度样例（I，4 格宽）：12 列里放两条横 I 只占 8 列，中间剩 4 列；竖 I 只占 1 列'
  elseif SCEN == 'w-o' then
    DUO.setPiece(st, 1, 'O', 2, 8, 0)
    DUO.setPiece(st, 2, 'O', 9, 8, 0)
    note = '宽度样例（O，2 格宽）：12 列里两个 O 分居两侧，中间剩 8 列'
  elseif SCEN == 'w-t' then
    DUO.setPiece(st, 1, 'T', 2, 8, 0)
    DUO.setPiece(st, 2, 'L', 8, 8, 0)
    note = '宽度样例（T/L，3 格宽）：12 列里两块 3 宽并排后，中间只剩 2 列可互穿'
  end

  -- ===== 版面：玩家盘左、AI 盘右（与现网 AI 对抗同序）=====
  mk(TPL_CELL, W, H, W / 2, H / 2, TH.bg)
  mk(TPL_STEXT, W - 240, 36, W / 2, 34, nil, '方块大战 · 合作（2 对）', 26)
  mk(TPL_STEXT, W - 200, 24, W / 2, 68, nil, note, 14)
  if sfx ~= '' then mk(TPL_STEXT, 700, 22, W / 2, 96, nil, sfx, 12) end

  local boardTop, gap = 136, 96
  local bh = rows * PITCH
  local totalW = plCols * PITCH + gap + aiCols * PITCH
  local left = (W - totalW) / 2 + 60
  local plCX = left + plCols * PITCH / 2
  local aiCX = left + plCols * PITCH + gap + aiCols * PITCH / 2

  board(plCX, boardTop, plCols, rows, false, TH.frame, function(r, c)
    local v = st.stack[r][c]
    if v and v ~= 0 then return v end
  end)
  board(aiCX, boardTop, aiCols, rows, false, AI_FRAME, function() return nil end)

  -- 计分区（左上，与现网同序：得分/消行/等级/已填 + 最高）
  local sx = left - 240
  mk(TPL_STEXT, 340, 24, sx, boardTop + 26, nil, '得分 0　消行 0　等级 1　已填 0', 15)
  mk(TPL_STEXT, 220, 24, sx, boardTop + 58, nil, '最高 0', 15)
  mk(TPL_STEXT, 220, 24, sx, boardTop + 92, nil, '下一个', 15)
  for pr = 0, 1 do
    for pc = 0, 1 do
      mk(TPL_CELL, 14, 14, sx - 8 + pc * 16, boardTop + 122 + pr * 16, COL_YELLOW)
    end
  end

  -- 右侧：盘名（AI 在右，与现网一致）
  mk(TPL_STEXT, 200, 24, plCX, boardTop - 20, nil, '玩家 · 12 列（2 对）', 14)
  mk(TPL_STEXT, 200, 24, aiCX, boardTop - 20, nil, 'AI · 10 列 · 固定难度', 14)

  local function cx(c) return plCX - plCols * PITCH / 2 + (c - 0.5) * PITCH end
  local function cy(r) return boardTop + (r - 0.5) * PITCH end

  -- ===== 活动块：方块本色，无描边线；标签用对色文字放在块外（上下择空位）=====
  local function piece(i)
    local p = st.pairs[i]
    if not p or not p.name then return end
    local cells = DUO.cellsOf(p.name, p.rot or 0)
    local col = PIECE_COL[p.name] or COL_PURPLE
    local minc, maxc, minr, maxr = 99, -99, 99, -99
    for _, cc in ipairs(cells) do
      local c, r = p.x + cc[2] - 1, p.y + cc[1] - 1   -- duo.lua: cells = {row, col}
      minc, maxc = math.min(minc, c), math.max(maxc, c)
      minr, maxr = math.min(minr, r), math.max(maxr, r)
      mk(TPL_CELL, CELL, CELL, cx(c), cy(r), col)
    end
    local lx = (cx(minc) + cx(maxc)) / 2
    local lyUp = cy(minr) - PITCH / 2 - 12
    local lyDn = cy(maxr) + PITCH / 2 + 12
    -- 别家的活动块挡住上方就用下方（stand 场景实证：P12 标签会被踩上来的 O 盖住）
    local blockedUp = false
    for j = 1, 2 do
      local q = st.pairs[j]
      if j ~= i and q and q.name then
        for _, bb in ipairs(DUO.cellsOf(q.name, q.rot or 0)) do
          local cc2, rr2 = q.x + bb[2] - 1, q.y + bb[1] - 1
          if rr2 == minr - 1 and cc2 >= minc and cc2 <= maxc then blockedUp = true end
        end
      end
    end
    local ly = ((lyUp > boardTop + 4) and not blockedUp) and lyUp or lyDn
    local lab = mk(TPL_STEXT, 64, 18, lx, ly, nil, PAIR_NAME[i], 14)
    if lab then pcall(function() lab.fontColor = PAIR_COL[i] end) end
  end
  piece(1); piece(2)

  -- ===== 碰撞高亮：被挡那一侧画一条亮线 + 半透明底 + 「碰撞」标签 =====
  if hitPair and hitCells then
    local c, r = hitCells[1], hitCells[2]
    local px, py = cx(c), cy(r)
    mk(TPL_CELL, CELL + 6, CELL + 6, px, py, HILITE_S)            -- 半透明红底
    mk(TPL_CELL, 5, CELL + 10, px - CELL / 2 - 2, py, HILITE)      -- 被挡侧亮线
    mk(TPL_CELL, CELL + 6, 3, px, py - CELL / 2 - 2, HILITE)       -- 上下各一条，闪一下能看见「顶住」
    mk(TPL_CELL, CELL + 6, 3, px, py + CELL / 2 + 2, HILITE)
    -- 状态徽章放盘内左上空白处（跟着接触点走会和 P12/P35 标签打架，实测两次）
    local tag = mk(TPL_STEXT, 200, 20, plCX, boardTop + 26, nil, '● ' .. hitLabel, 14)
    if tag then pcall(function() tag.fontColor = HILITE end) end
  end

  -- ===== 对单元面板（复用现网技能图标词汇：ring + fourstar + 20 点进度）=====
  local panelY = boardTop + bh + 42
  local pw, ph = 220, 48
  local rowW = pw * 2 + 14
  for i = 1, 2 do
    local px = plCX - rowW / 2 + pw / 2 + (i - 1) * (pw + 14)
    mk(TPL_CELL, pw, ph, px, panelY, CARD)
    mk(TPL_CELL, pw, 2, px, panelY - ph / 2, CARD_E)
    mk(TPL_CELL, pw, 2, px, panelY + ph / 2, CARD_E)
    local ix = px - pw / 2 + 28
    local charge = st.pairs[i].charge or 0
    local ratio = math.min(1, charge / DUO.CHARGE_MAX)
    img('ring', 44, 44, ix, panelY, C(150, 150, 190, 200))          -- 环底轨
    local lit = math.floor(ratio * 20 + 0.5)
    for k = 0, 19 do                                              -- 20 颗进度点（view_skill M.DOTS）
      local a = (k / 20) * math.pi * 2 - math.pi / 2
      img('circle', 4, 4, ix + math.cos(a) * 20, panelY + math.sin(a) * 20,
        (k < lit) and C(255, 74, 186, 110) or C(255, 226, 232, 240))
    end
    img('fourstar', 20, 20, ix, panelY, PAIR_COL[i])                -- 四角星 = 技能图标本体
    mk(TPL_STEXT, 60, 20, px - pw / 2 + 104, panelY - 11, nil, PAIR_NAME[i], 15)
    mk(TPL_STEXT, 70, 18, px - pw / 2 + 104, panelY + 11, nil, charge .. '/40', 13)
    mk(TPL_STEXT, 100, 18, px + pw / 2 - 52, panelY, nil, pairState[i], 13)
  end
  mk(TPL_STEXT, W - 120, 22, W / 2, 878, nil,
    'P1 ← → 移动 · ↑ 旋转 · ↓ 软降 · 空格 直落 · G 暂存 · Z 技能　|　P2 方向键 · 右Shift 直落 · 右Ctrl 暂存 · / 技能', 13)
end
