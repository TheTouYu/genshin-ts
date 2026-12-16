--[[==========================================================================
 tests-lua/view_pair_test.lua —— 对单元面板 / 名字牌 / 观战徽章（view_pair.lua）的 headless 验收
 跑法：cd E:/h/genshin-ts/workspace/tetris && node qxqy/run-l0.mjs view_pair
 判据：输出全 PASS、退出码 0。

 这份测试钉住七件事（对应 task-2 的五条验收判据）：
   ① 预算：4 对时本模块产出的节点总数 < 430，单 plate ≤ 8、单 nameTag ≤ 14（真机实例上限）
   ② 几何：row 由**传入的棋盘矩形**反解（不写死坐标）、不压棋盘、同一行内互不重叠
   ③ 互斥 + 文案单源：四类徽章互斥（离线>全控中>被托住>等待出块），文案全部经 config.COPY
      ⇒ 把注入的 copy 整段换成 ASCII 后，输出里**一个汉字都不剩**（= draw 路径没有第二份文案）
   ④ 名字牌两名玩家的角色标记必须不同（★ 旋转手 / ▲ 行动手）
   ⑤ 对色 4 套互不相同，且逐个等于 config 的方块色板（青/橙/紫/绿），不是自造色
   ⑥ 观战者：右上角徽章 + 底部提示，且**不出现任何键位提示**（设计 v7 §5.4）
   ⑦ 结构：层名合法、每个节点带 role、文字框高 ≥ font×1.45+4、V.lint 0 issue
 ========================================================================]]

local ROOT = os.getenv('TETRIS_ROOT') or '.'
local function load(path) return assert(loadfile(ROOT .. '/' .. path))() end

local CFG = load('lua/tetris/config.lua')
local LAY = load('lua/tetris/view_layers.lua')
local VNODE = load('lua/tetris/view_node.lua')
local VKIT = load('lua/tetris/view_kit.lua')
local PAIR = load('lua/tetris/view_pair.lua')

local V = VNODE.new { layers = LAY }
local PR = PAIR.new { config = CFG, layers = LAY, copy = CFG.COPY }
local PRK = PAIR.new { config = CFG, layers = LAY, copy = CFG.COPY,
  kit = VKIT.new { layers = LAY } }

local pass, fail = 0, 0
local function ok(cond, name, extra)
  if cond then
    pass = pass + 1
    print('PASS  ' .. name)
  else
    fail = fail + 1
    print('FAIL  ' .. name .. (extra ~= nil and (' :: ' .. tostring(extra)) or ''))
  end
end
local function near(a, b, eps) return math.abs((a or 0) - (b or 0)) <= (eps or 0.01) end
local function chans(c)
  local v = c or 0
  if v < 0 then v = v + 4294967296 end
  return v // 16777216 % 256, v // 65536 % 256, v // 256 % 256, v % 256
end
local function alpha(c) return (chans(c)) end
local function textOf(list, key)
  local n = V.get(list, key)
  return n and n.text or nil
end
local function nodesWithRole(list, role)
  local out = {}
  for i = 1, #list do if list[i].role == role then out[#out + 1] = list[i] end end
  return out
end
local function hasCJK(s)
  return type(s) == 'string' and s:find('[\228-\233]') ~= nil
end
local function minHDemand(font) return font * 1.45 + 4 end

-- 现役 pc-16-9 玩家盘（12 列）：viewScale=1.25 ⇒ CELL=31 / PITCH=34（被 band 夹过），20 行 ⇒ 盘底 -340
local BOARD = { cx = -213, cols = 12, pitch = 34, rows = 20, cy = 0 }

-- 四对（含自己那一对 P12）—— 用于预算与几何
local function fourPairs()
  return {
    { tag = 'P12', pair = 1, own = true, charge = 30, max = 40 },
    { tag = 'P34', pair = 2, charge = 12, max = 40 },
    { tag = 'P56', pair = 3, state = 'ready', charge = 40, max = 40 },
    { tag = 'P78', pair = 4, charge = 4, max = 40 },
  }
end

----------------------------------------------------------------------------
-- ⑤ 对色 4 套：唯一来源 = config 的方块色板（青/橙/紫/绿），且互不相同
----------------------------------------------------------------------------
local PC = PR.COLOR.pair
ok(#PC == 4, '⑤-1 对色 4 套（同屏最多 4 对，v7 §13 Q4）', #PC)
ok(PC[1] == CFG.COL_CYAN and PC[2] == CFG.COL_ORANGE and PC[3] == CFG.COL_PURPLE
  and PC[4] == CFG.COL_GREEN, '⑤-2 四套对色逐个等于 config.COL_CYAN/ORANGE/PURPLE/GREEN（不新造颜色）')
local distinct, dup = {}, nil
for i = 1, 4 do
  if distinct[PC[i]] then dup = i end
  distinct[PC[i]] = true
end
local nDistinct = 0
for _ in pairs(distinct) do nDistinct = nDistinct + 1 end
ok(nDistinct == 4 and dup == nil, '⑤-3 四套互不相同', 'distinct=' .. nDistinct .. ' dup=' .. tostring(dup))
-- 色相语义（青/橙/紫/绿）：用通道关系判，不靠人眼
local function ch(c) local _, r, g, b = chans(c); return r, g, b end
local c1r, c1g, c1b = ch(PC[1]); local c2r, c2g, c2b = ch(PC[2])
local c3r, c3g, c3b = ch(PC[3]); local c4r, c4g, c4b = ch(PC[4])
ok(c1r < 110 and c1g > 200 and c1b > 200, '⑤-4a 第 1 套是青（R 低、G/B 高）', c1r .. ',' .. c1g .. ',' .. c1b)
ok(c2r < 60 and c2g > 175 and c2b > 120, '⑤-4b 第 2 套是风（薄荷青绿）', c2r .. ',' .. c2g .. ',' .. c2b)
ok(c3b > 200 and c3g < 140, '⑤-4c 第 3 套是紫（B 高、G 低）', c3r .. ',' .. c3g .. ',' .. c3b)
ok(c4g > 200 and c4r < 140 and c4b < 160, '⑤-4d 第 4 套是绿（G 高、R/B 低）', c4r .. ',' .. c4g .. ',' .. c4b)
ok(PR.pairColor(5) == PC[1] and PR.pairColor(0) == PC[1],
  '⑤-5 越界回绕（防御：同屏最多 4 对，回绕只是别崩）')

----------------------------------------------------------------------------
-- ① 单块面板：节点数 / 三态 / 掉线 / 自己那一对高亮
----------------------------------------------------------------------------
local pl = PR.plate { x = 0, y = 0, k = 1, pair = 1, tag = 'P12', charge = 20, max = 40 }
ok(#pl == 5, '①-1 普通面板 5 个节点（环轨/亮弧/倒计时/P12/状态，环心文字二选一）', #pl)
ok(V.get(pl, 'pair1RingFill').fill.amount == 0.5, '①-2 充能 20/40 ⇒ 亮弧 50%',
  V.get(pl, 'pair1RingFill').fill.amount)
ok(V.get(pl, 'pair1RingFill').fill.mode == 'r360', '①-3 环用官方 360° 径向裁剪（view_skill 同款，不是切薄片）')
ok(textOf(pl, 'pair1Status') == '充能中', '①-4 充能态状态行（config.COPY 缺键时用 M.TEXT 缺省）',
  textOf(pl, 'pair1Status'))
ok(textOf(pl, 'pair1Tag') == 'P12', '①-5 P12 标签（对色字）')
ok(V.get(pl, 'pair1Tag').fcolor == PC[1], '①-6 标签字色 = 该对的对色', V.get(pl, 'pair1Tag').fcolor)
ok(V.get(pl, 'pair1Halo') == nil, '①-7 别人的面板没有高亮圈')
local own = PR.plate { x = 0, y = 0, k = 1, pair = 1, tag = 'P12', own = true, charge = 20, max = 40 }
-- 用户明确否掉"手绘圆盘 + 四角星"：别人的技能键只许环 + 充能；真身那颗在 view_skill.zone()
local badShape = 0
for i = 1, #own do
  local n = own[i]
  if n.image and n.image.s ~= 'ring' then badShape = badShape + 1 end
end
ok(badShape == 0, '①-7b 面板图形只用 ring（不手绘圆盘/四角星，只做"环 + 充能"降级形态）', badShape)
ok(#own == 6 and V.get(own, 'pair1Halo') ~= nil and V.get(own, 'pair1Halo').image.s == 'ring',
  '①-8 自己那一对多一圈高亮环（v7 §5.2"面板外加高亮圈"）', #own)
ok(V.get(own, 'pair1Halo').color == PC[1], '①-9 高亮圈用对色')

local rd = PR.plate { x = 0, y = 0, k = 1, pair = 2, state = 'ready', charge = 40, max = 40 }
ok(textOf(rd, 'pair2Status') == '可释放' and V.get(rd, 'pair2RingFill').fill.amount == 1,
  '①-10 满充能：状态"可释放" + 满环')
ok(V.get(rd, 'pair2RingFill').color == PR.COLOR.skill,
  '①-11 满充能环换草绿（技能色；不沿用对色，避免与"充能中"撞语义）')

local tk = PR.plate { x = 0, y = 0, k = 1, pair = 1, state = 'take',
  takeLeft = 12.4, takeTotal = 20 }
ok(textOf(tk, 'pair1Status') == '释放中', '①-12 释放中状态行')
ok(textOf(tk, 'pair1Cd') == '12' and textOf(tk, 'pair1Tag') == '',
  '①-13 释放中：环心换成倒计时数字（copy 的 cdFmt，%.0f ⇒ 12），P12 标签让位、绝不叠字',
  tostring(textOf(tk, 'pair1Cd')) .. '/' .. tostring(textOf(tk, 'pair1Tag')))
ok(near(V.get(tk, 'pair1RingFill').fill.amount, 0.62), '①-14 环改为倒计时比例（12.4/20 = 62%）',
  V.get(tk, 'pair1RingFill').fill.amount)
ok(V.get(tk, 'pair1RingFill').color == PR.COLOR.gold,
  '①-15 释放中环换描金色（与"充能中"的对色环一眼可分）')

local off = PR.plate { x = 0, y = 0, k = 1, pair = 3, state = 'offline', charge = 33, max = 40 }
ok(textOf(off, 'pair3Status') == '离线' and V.get(off, 'pair3RingFill').fill.amount == 0,
  '①-16 掉线：灰 + 环清零（不再显示充能，避免"他还在攒"的误读）')
ok(V.get(off, 'pair3RingFill').color == PR.COLOR.gray and V.get(off, 'pair3Tag').fcolor == PR.COLOR.gray,
  '①-17 掉线整盘转灰（COL_GRAY；不是红色，用户红线）')

-- 人话：文字框高必须满足引擎判据（不足整条不画）
local minFail = 0
for i = 1, #pl do
  local n = pl[i]
  if n.text and n.text ~= '' and n.size[2] + 0.01 < minHDemand(n.font) then minFail = minFail + 1 end
end
ok(minFail == 0, '①-18 文字框高 ≥ font×1.45+4（引擎判据，灯下不裁字）', minFail)

----------------------------------------------------------------------------
-- ③ 互斥：离线 > 全控中 > 被托住 > 等待出块（一个对同时只能挂一个徽章）
----------------------------------------------------------------------------
local order = { offline = 4, allctl = 3, held = 2, wait = 1 }
local combos, badgeOK, priorityOK = 0, 0, 0
local KEY = { 'offline', 'allctl', 'held', 'wait' }
for mask = 0, 15 do
  local o = { pair = 1 }
  local best, bestRank = nil, 0
  for bit = 1, 4 do
    if ((mask >> (bit - 1)) & 1) == 1 then
      o[KEY[bit]] = true
      if order[KEY[bit]] > bestRank then best, bestRank = KEY[bit], order[KEY[bit]] end
    end
  end
  combos = combos + 1
  local got = PR.badgeOf(o)
  if (best == nil and got == nil) or (best ~= nil and got == best) then priorityOK = priorityOK + 1 end
  local nt = PR.nameTag { x = 0, y = 0, k = 1, pair = 1, tag = 'P12',
    players = { { no = 1, name = '甲' }, { no = 2, name = '乙' } },
    offline = o.offline, allctl = o.allctl, held = o.held, wait = o.wait }
  local badges = nodesWithRole(nt, 'badge')
  -- 徽章 = 胶囊 3 + 文字 1；「最多一个徽章」⇒ 文字节点数 ≤ 1
  local badgeTexts = {}
  for i = 1, #badges do if badges[i].text then badgeTexts[#badgeTexts + 1] = badges[i] end end
  if #badgeTexts <= 1 then badgeOK = badgeOK + 1 end
end
ok(combos == 16 and priorityOK == 16,
  '③-1 四类徽章互斥且优先级正确（16 种组合：离线>全控中>被托住>等待出块）',
  priorityOK .. '/' .. combos)
ok(badgeOK == 16, '③-2 名字牌最多挂 1 枚徽章（不会三态同时出现）', badgeOK .. '/16')

local badgeTexts = {}
for _, k in ipairs({ 'wait', 'held', 'allctl', 'offline' }) do
  local nt = PR.nameTag { x = 0, y = 0, k = 1, pair = 1, tag = 'P12',
    players = { { no = 1, name = '甲' }, { no = 2, name = '乙' } }, [k] = true }
  badgeTexts[k] = textOf(nt, 'name1BadgeT')
end
ok(badgeTexts.wait == '等待出块' and badgeTexts.held == '等队友让位'
  and badgeTexts.allctl == '全控中' and badgeTexts.offline == '已离线',
  '③-3 四枚徽章文案（v7 §5.3 的原话）',
  table.concat({ tostring(badgeTexts.wait), tostring(badgeTexts.held),
    tostring(badgeTexts.allctl), tostring(badgeTexts.offline) }, '/'))
local uniq = {}
local nUniq = 0
for _, v in pairs(badgeTexts) do if not uniq[v] then uniq[v] = true; nUniq = nUniq + 1 end end
ok(nUniq == 4, '③-4 四枚徽章文案互不相同（不会把三态写成同一句话）', nUniq)

----------------------------------------------------------------------------
-- ③ 文案单一来源：全部经注入的 copy 取（config.COPY 优先，缺键落 M.TEXT）
----------------------------------------------------------------------------
-- ③-5 契约覆盖：M.COPY_KEY 的每个点路径在 M.TEXT 里都有一条缺省
local keyLeaves = PAIR.leaves(PAIR.COPY_KEY)
local textLeaves = PAIR.leaves(PAIR.TEXT)
local missing, nKeys = {}, 0
for _, path in pairs(keyLeaves) do
  nKeys = nKeys + 1
  if type(textLeaves[path]) ~= 'string' then missing[#missing + 1] = path end
end
local nTexts = 0
for _ in pairs(textLeaves) do nTexts = nTexts + 1 end
ok(nKeys == nTexts and #missing == 0,
  '③-5 M.COPY_KEY 的每条点路径在 M.TEXT 里都有且只有一条缺省（契约不漂）',
  nKeys .. '/' .. nTexts .. ' missing=' .. table.concat(missing, ','))

-- ③-5b 迁移落地（用户 2026-12-07 裁决 A「文案要走单一来源」）：真的 config.COPY.mp.pair
--      必须把 17 条键全覆盖 —— 少一条就会在运行期静默回落到模块缺省（两份文案重新分叉）。
local notInCfg = {}
for _, path in pairs(keyLeaves) do
  if PAIR.resolve(CFG.COPY, path) == nil then notInCfg[#notInCfg + 1] = path end
end
ok(#notInCfg == 0,
  '③-5b config.COPY.mp.pair 已覆盖全部 17 条键（用户裁决 A：文案单一来源，模块零改动即切换）',
  table.concat(notInCfg, ','))

-- ③-6 把 mp.pair 段换成探针文案（保存/还原真的那段）：
--      输出逐字换成它 ⇒ 证明文案确实来自 config.COPY，而不是模块自己那套
local promised = CFG.COPY.mp
CFG.COPY.mp = { pair = {
  tagFmt = 'P%d%d', cdFmt = '%.0f',
  line = { rot = '★ %d号 · %s · 旋转手', act = '▲ %d号 · %s · 行动手' },
  status = { charge = '充能中｜cfg', ready = '可释放｜cfg', take = '释放中｜cfg',
    wait = '等待｜cfg', held = '托住｜cfg', allctl = '全控｜cfg', offline = '离线｜cfg' },
  badge = { wait = '等待出块｜cfg', held = '等队友让位｜cfg',
    allctl = '全控中｜cfg', offline = '已离线｜cfg' },
  spectate = { fmt = '观战中｜cfg · %d 人', hint = '观战中｜cfg · 不能操作' },
} }
local PRC = PAIR.new { config = CFG, layers = LAY, copy = CFG.COPY }
local cpPlate = PRC.plate { x = 0, y = 0, k = 1, pair = 1, tag = 'P12', charge = 4, max = 40 }
ok(textOf(cpPlate, 'pair1Status') == '充能中｜cfg',
  '③-6 注入 config.COPY.mp.pair ⇒ 面板状态行逐字换成它（文案来自 config.COPY）',
  textOf(cpPlate, 'pair1Status'))
local cpName = PRC.nameTag { x = 0, y = 0, k = 1, pair = 1, tag = 'P12', held = true,
  players = { { no = 3, name = '丙' }, { no = 4, name = '丁' } } }
ok(textOf(cpName, 'name1BadgeT') == '等队友让位｜cfg'
  and textOf(cpName, 'name1P1') == '★ 3号 · 丙 · 旋转手',
  '③-7 名字牌徽章/玩家行同样来自 config.COPY（含 ★/▲ 行模板）',
  tostring(textOf(cpName, 'name1BadgeT')) .. ' | ' .. tostring(textOf(cpName, 'name1P1')))
local cpSpec = PRC.spectator { canvas = { 1600, 900 }, k = 1, count = 2 }
ok(textOf(cpSpec, 'specBadgeT') == '观战中｜cfg · 2 人',
  '③-8 观战徽章文案来自 config.COPY', textOf(cpSpec, 'specBadgeT'))
CFG.COPY.mp = promised                 -- 立刻还原（后面还要用缺省那套）

-- ③-9 反向证明"draw 路径没有第二份文案"：把 copy 整段换成 ASCII
--      ⇒ 输出里必须**一个汉字都不剩**（有汉字就说明哪里硬编码了）
local ASCII = { mp = { pair = {
  tagFmt = 'P%d%d', cdFmt = '%.1f',
  line = { rot = '* %dP %s ROT', act = '^ %dP %s ACT' },
  status = { charge = 'CHG', ready = 'RDY', take = 'TAK', wait = 'WAI', held = 'HLD',
    allctl = 'ALL', offline = 'OFF' },
  badge = { wait = 'WAITBLK', held = 'HOLDON', allctl = 'ALLCTL', offline = 'OFFLINE' },
  spectate = { fmt = 'SPECTATE %d', hint = 'SPECTATE ONLY' },
} } }
local PRA = PAIR.new { config = CFG, layers = LAY, copy = ASCII }
local asciiSet = {}
local function addSet(list) for i = 1, #list do asciiSet[#asciiSet + 1] = list[i] end end
addSet(PRA.plate { x = 0, y = 0, k = 1, pair = 1, tag = 'P12', own = true, state = 'take',
  takeLeft = 12.4, takeTotal = 20 })
addSet(PRA.plate { x = 0, y = 0, k = 1, pair = 2, tag = 'P34', wait = true })
addSet(PRA.nameTag { x = 0, y = 0, k = 1, pair = 2, tag = 'P34', held = true,
  players = { { no = 5, name = 'Nahida' }, { no = 6, name = 'Nahida' } } })
addSet(PRA.spectator { canvas = { 1600, 900 }, k = 1, count = 3 })
local cjkLeft = 0
for i = 1, #asciiSet do if hasCJK(asciiSet[i].text) then cjkLeft = cjkLeft + 1 end end
ok(cjkLeft == 0, '③-9 注入全 ASCII 文案后输出无任何汉字 ⇒ 文案只来自注入的 copy（draw 路径无第二份）',
  cjkLeft)
-- ③-10 局部 copy：只给一条，其余回落 M.TEXT（迁移期可分批补文案，不会整屏空白）
local PRP = PAIR.new { config = CFG, layers = LAY,
  copy = { mp = { pair = { status = { charge = 'X' } } } } }
local pp = PRP.plate { x = 0, y = 0, k = 1, pair = 1, tag = 'P12', charge = 0, max = 40 }
local pr = PRP.plate { x = 0, y = 0, k = 1, pair = 1, tag = 'P12', state = 'ready' }
ok(textOf(pp, 'pair1Status') == 'X' and textOf(pr, 'pair1Status') == '可释放',
  '③-10 局部注入：给了用给的、没给回落缺省（不会因为缺一条就整屏没字）',
  tostring(textOf(pp, 'pair1Status')) .. '/' .. tostring(textOf(pr, 'pair1Status')))

----------------------------------------------------------------------------
-- ④ 名字牌：P12 + 两名玩家（★ 旋转手 / ▲ 行动手）+ 角色名 + 编号
----------------------------------------------------------------------------
local nt = PR.nameTag { x = 0, y = 0, k = 1, pair = 1, tag = 'P12',
  players = { { no = 1, name = '纳西妲' }, { no = 2, name = '纳西妲' } } }
ok(#nt == 10, '④-1 名字牌 = 10 个节点（卡 3 + 描金线 1 + 芯片 4 + 两行玩家）', #nt)
local l1, l2 = textOf(nt, 'name1P1'), textOf(nt, 'name1P2')
ok(l1 == '★ 1号 · 纳西妲 · 旋转手', '④-2 第 1 行 = ★ 旋转手（号 + 角色名 + 角色）', l1)
ok(l2 == '▲ 2号 · 纳西妲 · 行动手', '④-3 第 2 行 = ▲ 行动手', l2)
ok(l1:sub(1, 3) ~= l2:sub(1, 3) and l1:find('★') and l2:find('▲') and not l1:find('▲'),
  '④-4 两人的角色标记必须不同（★ vs ▲，且不串）', l1:sub(1, 3) .. '/' .. l2:sub(1, 3))
ok(textOf(nt, 'name1ChipT') == 'P12', '④-5 P12 芯片（对色底 + 白字）')
ok(V.get(nt, 'name1ChipT').fcolor == PR.COLOR.inkOnDark
  and V.get(nt, 'name1ChipB').color == PC[1], '④-6 芯片底色 = 对色、字 = 白')
ok(V.get(nt, 'name1Rule') ~= nil, '④-7 卡底一条描金线（现网卡片语汇）')
-- ④-8 出图实测过一次「芯片/徽章行压在玩家行上」⇒ 用几何断言钉住（不只靠偏移数字）
local clashA = V.overlap(V.get(nt, 'name1P1'), V.get(nt, 'name1ChipB'))
local clashB = V.overlap(V.get(nt, 'name1P2'), V.get(nt, 'name1ChipB'))
local ntBadge = PR.nameTag { x = 0, y = 0, k = 1, pair = 1, tag = 'P12', held = true,
  players = { { no = 1, name = '纳西妲' }, { no = 2, name = '纳西妲' } } }
local clashC = V.overlap(V.get(ntBadge, 'name1P1'), V.get(ntBadge, 'name1BadgeB'))
ok(clashA == 0 and clashB == 0 and clashC == 0,
  '④-8 芯片行 / 徽章行与两行玩家零重叠（版面判据，不靠偏移数字自证）',
  clashA .. '/' .. clashB .. '/' .. clashC)

----------------------------------------------------------------------------
-- ② 一行：位置由棋盘矩形反解、不压棋盘、互不重叠、宽度落在 150–190
----------------------------------------------------------------------------
ok(PR.pitch(1) == 40 and near(PR.rowW(4, 1), 150) and near(PR.rowW(2, 1), 70),
  '②-1 每对占 40（d30+gap10）：4 对 = 150、2 对 = 70', PR.rowW(4, 1))
ok(PR.rowW(4, 1) >= 150 and PR.rowW(4, 1) <= 190,
  '②-2 4 对行宽落在 v7 §5.2 的 150–190（不挤）', PR.rowW(4, 1))
ok(near(PR.rowW(4, 1.25) / 1.25, 150), '②-3 缩放后行宽同比例（187.5 屏px @k=1.25）', PR.rowW(4, 1.25))

local row4 = PR.row { board = BOARD, k = 1, pairs = fourPairs() }
ok(#row4 == 21, '①-19 4 对 = 21 个节点（4×5 + 自己那一对的高亮环 1）', #row4)
ok(near(PR.lastRow.w, 150) and PR.lastRow.n == 4, '②-4 row 记录行宽 150 / 4 对')
-- 盘底之下：任何节点的顶沿都不能进棋盘
local boardTop, boardBottom = 0 + 20 * 34 / 2, -340
local board = { key = 'board', pos = { BOARD.cx, (boardTop + boardBottom) / 2 },
  size = { 12 * 34, boardTop - boardBottom } }
local intrude = 0
for i = 1, #row4 do
  local _, _, oy = V.overlap(row4[i], board)
  if oy > 0 then intrude = intrude + 1 end
end
ok(intrude == 0, '②-5 row 的每个节点都不压棋盘（结构上：y 全部由盘底反解）', intrude)
local topMost = -1e9
for i = 1, #row4 do
  local _, y0, _, y1 = V.rect(row4[i])
  if y1 > topMost then topMost = y1 end
end
ok(topMost <= boardBottom - 4, '②-6 面板顶沿至少低于盘底 4px（不会贴边/压线）',
  string.format('top=%.1f bottom=%.0f', topMost, boardBottom))
-- 行内互不重叠（相邻 40 的槽宽装下 30 的图标 + 36 的文字框 + 39 的高亮圈）
local overlapBad = 0
for i = 1, 4 do
  for j = i + 1, 4 do
    for a = 1, #row4 do
      if row4[a].key:sub(1, 4) == ('pair' .. i) then
        for b = 1, #row4 do
          if row4[b].key:sub(1, 4) == ('pair' .. j) then
            if (V.overlap(row4[a], row4[b])) > 0 then overlapBad = overlapBad + 1 end
          end
        end
      end
    end
  end
end
ok(overlapBad == 0, '②-7 同一行内四个面板两两不重叠（含自己的高亮圈）', overlapBad)
-- 反解而不是写死：换盘心 / 换盘底 ⇒ 排布跟着走
local moved = PR.row { board = { cx = BOARD.cx + 100, cols = 12, pitch = 34, rows = 20, cy = 0 },
  k = 1, pairs = fourPairs() }
ok(near(V.get(moved, 'pair1RingFill').pos[1] - V.get(row4, 'pair1RingFill').pos[1], 100),
  '②-8 盘心 +100 ⇒ 面板 +100（位置由棋盘矩形反解，不是写死坐标）')
local lower = PR.row { board = { cx = BOARD.cx, cols = 12, pitch = 34, rows = 20, cy = -24 },
  k = 1, pairs = fourPairs() }
ok(near(V.get(lower, 'pair1RingFill').pos[2] - V.get(row4, 'pair1RingFill').pos[2], -24),
  '②-9 盘底下移 24 ⇒ 面板下移 24（同上）')
local boxForm = PR.row { board = { x0 = BOARD.cx - 204, x1 = BOARD.cx + 204, bottom = -340 },
  k = 1, pairs = fourPairs() }
ok(near(V.get(boxForm, 'pair1RingFill').pos[1], V.get(row4, 'pair1RingFill').pos[1])
  and near(V.get(boxForm, 'pair1RingFill').pos[2], V.get(row4, 'pair1RingFill').pos[2]),
  '②-10 也吃 {x0,x1,bottom} 形态的盘矩形（两种口径同源）')
-- 2 / 3 / 4 对：行宽单调、且永远窄于盘宽（12 列 = 408）
ok(PR.rowW(2, 1) < PR.rowW(3, 1) and PR.rowW(3, 1) < PR.rowW(4, 1)
  and PR.rowW(4, 1) < 12 * 34, '②-11 2≤n≤4 行宽单调且 < 盘宽 408（12 列）',
  PR.rowW(2, 1) .. '/' .. PR.rowW(3, 1) .. '/' .. PR.rowW(4, 1))

----------------------------------------------------------------------------
-- ① 预算：4 对满员时本模块的节点总数 < 430
----------------------------------------------------------------------------
local names = {}
for i = 1, 4 do
  names[#names + 1] = { i, PR.nameTag { x = -560, y = 120 - (i - 1) * 96, k = 1, pair = i,
    tag = 'P' .. (i * 2 - 1) .. (i * 2),
    players = { { no = i * 2 - 1, name = '纳西妲' }, { no = i * 2, name = '纳西妲' } },
    [({ 'wait', 'held', 'allctl', 'offline' })[i]] = true } }
end
local spec4 = PR.spectator { canvas = { 1600, 900 }, k = 1, count = 3 }
local total = #row4 + #spec4
for i = 1, 4 do total = total + #names[i][2] end
ok(total < 430, '①-20 4 对满员（plate 21 + 名字牌 4×14 + 观战 7）节点总数 < 430', total)
ok(#row4 / 4 <= 6, '①-21 单块面板 ≤ 6 个节点（含高亮圈与环心文字）', #row4 / 4)
ok(#names[1][2] <= 14, '①-22 单个名字牌 ≤ 14 个节点（含徽章）', #names[1][2])

----------------------------------------------------------------------------
-- ⑥ 观战者：右上角徽章 + 底部提示 + 不显示操作键位
----------------------------------------------------------------------------
ok(#spec4 == 7, '⑥-1 观战 = 7 个节点（胶囊 3 + 眼睛 2 + 徽章字 1 + 底部提示 1）', #spec4)
ok(textOf(spec4, 'specBadgeT') == '观战中 · 3 人', '⑥-2 徽章文案「观战中 · N 人」',
  textOf(spec4, 'specBadgeT'))
local bx, by = V.get(spec4, 'specBadgeB').pos[1], V.get(spec4, 'specBadgeB').pos[2]
ok(bx > 1600 / 2 - 300 and by > 900 / 2 - 300, '⑥-3 徽章在右上角（v7 §13 Q1 的落点）', bx .. ',' .. by)
local hint = V.get(spec4, 'specHint')
ok(hint and hint.text == '观战中 · 只能看，不能操作（1/2/3 发快捷文案）',
  '⑥-4 底部一行说明"观战不能操作"（替代键位行）', hint and hint.text)
ok(hint.pos[2] < -900 / 2 + 60, '⑥-5 提示贴在画布底部（就是键位行的位置）', hint.pos[2])
-- §5.4 硬判据：观战者界面里不许出现任何键位提示
local keyMarks = { '←', '→', '↑', '↓', '空格', 'Z 技能', 'G 暂存', 'Keyboard' }
local keyLeak = 0
for i = 1, #spec4 do
  local t = spec4[i].text
  if t then
    for _, m in ipairs(keyMarks) do
      if t:find(m, 1, true) then keyLeak = keyLeak + 1 end
    end
  end
end
-- ⑥-7 徽章文字必须与胶囊同层且在创建顺序之后（否则被自己的底盖掉——出图实测过一次）
local pillN, textN = V.get(spec4, 'specBadgeB'), V.get(spec4, 'specBadgeT')
local pillIdx, textIdx = nil, nil
for i = 1, #spec4 do
  if spec4[i] == pillN then pillIdx = i end
  if spec4[i] == textN then textIdx = i end
end
ok(textN.layer == pillN.layer and textIdx > pillIdx,
  '⑥-7 徽章文字与胶囊同层且创建在后（不会被自己的底盖住）',
  tostring(textN.layer) .. '/' .. tostring(pillN.layer) .. ' idx ' .. tostring(textIdx) .. '>' .. tostring(pillIdx))
ok(keyLeak == 0 and PAIR.SPECTATOR.hideKeys == true,
  '⑥-6 观战界面不含任何键位提示（§5.4：不显示操作键位）', keyLeak)

----------------------------------------------------------------------------
-- ⑤b 方块上的同色小字（§5.1 同一套编码）
-- 2026-12-07 用户裁决：**不要"拖住时的常驻圆圈"**（原话「这个圆圈设计感觉好土好丑，不用常驻特效，
-- 给碰到的方块轻抖 + 碰撞音效就可以了」）⇒ pieceTag 恒 1 个文字节点；接触反馈归 view_fx.collide。
----------------------------------------------------------------------------
local pt = PR.pieceTag { x = 10, y = 20, k = 1, pair = 2, tag = 'P34' }
ok(#pt == 1 and textOf(pt, 'pcTagT') == 'P34' and V.get(pt, 'pcTagT').fcolor == PC[2],
  '⑤b-1 方块上的 P34 小字用该对的对色（与面板同一套编码）')
-- 旧接口的 halo 参数即使被传进来也不得再产生描边节点（防回流）
local ph = PR.pieceTag { x = 10, y = 20, k = 1, pair = 2, tag = 'P34', halo = { 120, 60 } }
ok(#ph == 1 and V.get(ph, 'pcTagT') ~= nil,
  '⑤b-2 被托住**不再画常驻描边**（用户 2026-12-07 否决；halo 参数保留兼容但被忽略）', #ph)
ok(V.get(ph, 'pcTagHalo') == nil, '⑤b-3 旧 key pcTagHalo 不再出现（不留死节点）')
local ptNode = V.get(pt, 'pcTagT')
ok(ptNode.bg == 0, '⑤b-4 方块小字**背景透明**（模板 stext 缺省白底会挡住背后方块；bg=0）')

-- ⑤b-5 标签放在**方块上方**且不重叠（2026-12-07 用户：不要压在方块里面、不要叠住方块）
local boxA = { x = 120, y = 300, w = 90, h = 60 }
local above = PR.pieceTagAbove { box = boxA, k = 1, pair = 1, tag = 'P12', key = 'pa' }
local boxNode = { pos = { boxA.x, boxA.y }, size = { boxA.w, boxA.h } }
local ovArea, ovRatio = V.overlap(V.get(above, 'paT'), boxNode)
ok(#above == 1 and V.get(above, 'paT') ~= nil,
  '⑤b-5 方块标签向上方只出一个文字节点（无白底胶囊、无描边）', #above)
ok(ovArea == 0 and ovRatio == 0,
  '⑤b-6 标签与方块包围盒零重叠（底边 = 盒顶 + gap）',
  string.format('area=%.1f ratio=%.3f', ovArea, ovRatio))
local _, tb, _, tt = V.rect(V.get(above, 'paT'))
ok(tb >= boxA.y + boxA.h / 2 and tt <= boxA.y + boxA.h / 2 + 60,
  '⑤b-7 标签底边在盒顶之上、且离开盒顶不超过 60px（贴着方块上方，不飘走）',
  string.format('tagBottom=%.1f boxTop=%.1f', tb, boxA.y + boxA.h / 2))

----------------------------------------------------------------------------
-- ⑦ 结构：层名 / role / 文字框 / lint / 无 require·print
----------------------------------------------------------------------------
local all = {}
local function addAll(list) for i = 1, #list do all[#all + 1] = list[i] end end
addAll(row4)
addAll(PR.spectator { canvas = { 1600, 900 }, k = 1, count = 1 })
for i = 1, 4 do addAll(names[i][2]) end
addAll(ph)
local layerNames = {}
for k in pairs(LAY.L) do layerNames[k] = true end
local badLayer, badRole = 0, 0
local roles = {}
for _, v in pairs(PAIR.ROLE) do roles[v] = true end
for i = 1, #all do
  if not layerNames[all[i].layer] then badLayer = badLayer + 1 end
  if not all[i].role or not roles[all[i].role] then badRole = badRole + 1 end
end
ok(badLayer == 0, '⑦-1 层名全部取自 view_layers.L（hud/toast…）', badLayer)
ok(badRole == 0, '⑦-2 每个节点都带合法 role（按钮形态标 skill，将来好接热区）', badRole)
local issues = V.lint(all, { minAlpha = 0 })
ok(#issues == 0, '⑦-3 V.lint 0 issue（名字唯一/尺寸齐/文字放得下）', #issues > 0 and issues[1].msg or nil)
ok(#PAIR.new { config = CFG, layers = LAY, copy = CFG.COPY,
  kit = VKIT.new { layers = LAY } }.plate { pair = 1, charge = 1, max = 40 } == #PR.plate {
  pair = 1, charge = 1, max = 40 }, '⑦-4 注入 view_kit 与自建文字节点同形（同一条 node 契约）')
ok(PR.order() == LAY.order('hud'), '⑦-5 order() 取 view_layers.hud', PR.order())
local src = assert(io.open(ROOT .. '/lua/tetris/view_pair.lua', 'r')):read('a')
ok(src:find('return%s+M%s*$') ~= nil, '⑦-6 模块以 return M 结尾（assemble.mjs 的 A2 判据）')
ok(src:find('require%s*%(') == nil, '⑦-7 模块里没有 require(（纯描述、不依赖 tetris 模块）')
ok(src:find('[^%w_]print%s*%(') == nil, '⑦-8 模块里没有 print(（不往日志写东西）')
local alphaBad = 0
for i = 1, #all do
  if all[i].color ~= nil then
    local a = chans(all[i].color)
    if a ~= 255 then alphaBad = alphaBad + 1 end
  end
end
ok(alphaBad == 0, '⑦-9 所有色块 alpha 恒 255（不透明预混；真机 A 通道不可靠）', alphaBad)

----------------------------------------------------------------------------
print(string.format('\n== view_pair_test: %d passed, %d failed ==', pass, fail))
os.exit(fail == 0 and 0 or 1)
